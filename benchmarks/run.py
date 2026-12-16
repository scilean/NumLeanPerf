#!/usr/bin/env python3
"""Run the BLAS benchmark suite (`blasbench`) and write a versioned JSON result.

Tuning comes first: the host and OpenCL autotuners run, then `blasbench` is rebuilt with
NUMLEAN_TUNING=native so the tuned tables are baked in.  Results measured without tuning are marked
"untuned" and must not be submitted (see README.md).
"""
import argparse
import hashlib
import json
import math
import os
import platform
import re
import shlex
import statistics
import subprocess
import sys
import time
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
RESULTS_DIR = ROOT / "benchmarks" / "results"
SCHEMA_VERSION = 2
BATCH = 8  # constant batch of gemm-batched

# --- TUNING (fill in / adjust) -------------------------------------------------------------------
# Autotuner commands, run in order from ROOT before any measurement.  They write
# ~/.cache/numlean/{host,opencl}/<device>/tuning-v<N>.txt (`tuning_file_of`).  An OpenCL tuner is skipped when the
# machine has no OpenCL device (blasbench --list reports environment.opencl == null).
# The host tuner pins its serial phase to the core NUMLEAN_TUNE_CORE itself and measures the schedules of several
# threads on the whole machine, so it runs unpinned ("pin": False); the OpenCL tuner is pinned with taskset.
TUNE_COMMANDS = [
    {"name": "host", "cmd": ["lake", "exe", "numleanTune", "host"], "needs": None, "pin": False},
    {"name": "opencl", "cmd": ["lake", "exe", "tuneOpenCL"], "needs": "opencl", "pin": True},
]
# Tiers that run on several threads: unpinned, NumLean with its default team (NUMLEAN_THREADS unset: the
# performance cores), OpenBLAS with one thread per physical core. Every other tier runs pinned to --core on one
# thread (NUMLEAN_THREADS=1, OPENBLAS_NUM_THREADS=1).
MT_IMPLS = {"numlean-cpu-mt", "openblas-mt"}
# After tuning, rebuild so the tables are baked in (they are fixed at build time).
REBUILD_COMMAND = ["lake", "build", "blasbench"]
REBUILD_ENV = {"NUMLEAN_TUNING": "native"}
TUNING_CACHE = Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache") / "numlean"
# --------------------------------------------------------------------------------------------------

FLOPS = {
    "axpy": lambda n: 2 * n,
    "dot": lambda n: 2 * n,
    "gemv": lambda n: 2 * n * n,
    "ger": lambda n: 2 * n * n,
    "gemm": lambda n: 2 * n ** 3,
    "gemm-batched": lambda n: 2 * BATCH * n ** 3,
}
FLOPS_FORMULA = {
    "axpy": "2n", "dot": "2n", "gemv": "2n^2", "ger": "2n^2", "gemm": "2n^3",
    "gemm-batched": f"2*{BATCH}*n^3",
}
# exponent of the cost in n, used to predict the next size's time
COMPLEXITY = {"axpy": 1, "dot": 1, "gemv": 2, "ger": 2, "gemm": 3, "gemm-batched": 3}


def run(cmd, *, check=True, env=None, cwd=ROOT):
    p = subprocess.run(cmd, cwd=cwd, check=False, text=True, stdout=subprocess.PIPE,
                       stderr=subprocess.PIPE, env=env)
    if check and p.returncode != 0:
        raise RuntimeError(f"{shlex.join(cmd)} failed ({p.returncode}):\n{p.stderr[-2000:]}")
    return p


def run_optional(cmd):
    try:
        p = run(cmd, check=False)
        return p.stdout.strip() if p.returncode == 0 else None
    except Exception:
        return None


def first_line(text):
    return text.splitlines()[0] if text else None


def bench_command(*args):
    exe = os.environ.get("BLASBENCH")
    if exe:
        return [*shlex.split(exe), *args]
    return ["lake", "env", str(ROOT / ".lake" / "build" / "bin" / "blasbench"), *args]


def cpu_model():
    p = Path("/proc/cpuinfo")
    if p.exists():
        for line in p.read_text(errors="replace").splitlines():
            if line.lower().startswith("model name"):
                return line.split(":", 1)[1].strip()
    return platform.processor() or "unknown-cpu"


def memory_bytes():
    p = Path("/proc/meminfo")
    if p.exists():
        for line in p.read_text(errors="replace").splitlines():
            if line.startswith("MemTotal:"):
                return int(line.split()[1]) * 1024
    return None


def slug(text):
    return re.sub(r"[^A-Za-z0-9._-]+", "_", text).strip("_")


def machine_id(cpu, opencl):
    mid = slug(cpu)
    if opencl and opencl.get("device"):
        mid += "+" + slug(opencl["device"])
    return mid


# ------------------------------------------------------------------ code extraction (kept from v1)
def source_code(source_file):
    try:
        return (ROOT / source_file).read_text(errors="replace")
    except FileNotFoundError:
        return None


def extract_lean_definition(source, symbol):
    lines = source.splitlines()
    decl = r"(?:partial\s+|private\s+|unsafe\s+|@\[[^\]]*\]\s*)*(?:def|opaque|theorem)"
    short = symbol.split(".")[-1]
    decl_pattern = re.compile(rf"^{decl}\s+(?:{re.escape(symbol)}|{re.escape(short)})(?:\s|\(|:|\{{)")
    any_decl_pattern = re.compile(r"^(?:(?:private|protected|partial|unsafe)\s+)*(?:def|opaque|structure|theorem|instance)\s+")
    attr_pattern = re.compile(r"^@\[")
    decl_start = next((i for i, l in enumerate(lines) if decl_pattern.match(l)), None)
    if decl_start is None:
        return None
    start = decl_start
    while start > 0 and attr_pattern.match(lines[start - 1]):
        start -= 1
    # keep a doc comment right above
    if start > 0 and lines[start - 1].rstrip().endswith("-/"):
        j = start - 1
        while j > 0 and not lines[j].lstrip().startswith("/-"):
            j -= 1
        start = j
    end = len(lines)
    for idx in range(decl_start + 1, len(lines)):
        if attr_pattern.match(lines[idx]) or any_decl_pattern.match(lines[idx]) or lines[idx].startswith("/-"):
            end = idx
            break
    return "\n".join(lines[start:end]).rstrip() + "\n"


def extract_c_function(source, symbol):
    lines = source.splitlines()
    start = next((i for i, l in enumerate(lines) if re.search(rf"\b{re.escape(symbol)}\s*\(", l) and not l.rstrip().endswith(";")), None)
    if start is None:
        return None
    depth, seen, end = 0, False, len(lines)
    for idx in range(start, len(lines)):
        depth += lines[idx].count("{") - lines[idx].count("}")
        seen = seen or "{" in lines[idx]
        if seen and depth == 0:
            end = idx + 1
            break
    return "\n".join(lines[start:end]).rstrip() + "\n"


def implementation_code(impl):
    out = {}
    for kernel, src in (impl.get("sources") or {}).items():
        text = source_code(src["file"])
        if text is None:
            continue
        lang = "c" if src["file"].endswith((".c", ".h")) else "lean"
        sym = src.get("symbol")
        snippet = None
        if sym:
            snippet = extract_c_function(text, sym) if lang == "c" else extract_lean_definition(text, sym)
        out[kernel] = {"language": lang, "file": src["file"], "symbol": sym, "text": snippet if snippet is not None else text}
    return out


# ------------------------------------------------------------------------------------- tuning
def file_hash(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()[:16]


def tuning_file_of(device_dir):
    """The tuning file of a device directory: the newest format (tuning-v2.txt, with the schedules of several
    threads), else tuning-v1.txt, else None."""
    for name in ("tuning-v2.txt", "tuning-v1.txt"):
        f = device_dir / name
        if f.is_file():
            return f
    return None


def tuning_paths(kind):
    d = TUNING_CACHE / kind
    if not d.is_dir():
        return []
    return [f for f in (tuning_file_of(x) for x in sorted(d.iterdir()) if x.is_dir()) if f is not None]


def tuning_files(kind):
    return {f.parent.name: file_hash(f) for f in tuning_paths(kind)}


def physical_cores():
    """The physical cores this process may use (one per core id of the allowed CPUs), for OpenBLAS's threads."""
    seen = set()
    for cpu in os.sched_getaffinity(0):
        try:
            core = Path(f"/sys/devices/system/cpu/cpu{cpu}/topology/core_id").read_text().strip()
            pkg = Path(f"/sys/devices/system/cpu/cpu{cpu}/topology/physical_package_id").read_text().strip()
            seen.add((pkg, core))
        except OSError:
            seen.add(("?", str(cpu)))
    return max(1, len(seen))


def check_tuner(name, stderr):
    """Print the tuner's own messages and stop when it did not measure everything. On a busy machine the host tuner
    exits 0 and writes a file with the default schedules of several threads: such a table must not pass as tuned. (On a
    machine with one core there is nothing to measure.)"""
    for line in stderr.splitlines():
        if line.startswith("numleanTune:"):
            print(f"  {line}", flush=True)
        if "schedules were not measured" in line and "one core only" not in line:
            raise SystemExit(f"tune {name}: incomplete, the machine was busy; stop the other programs and run again "
                             "(the tuning file now has the default schedules)")


def tune(opencl_present, core):
    t0 = time.time()
    for t in TUNE_COMMANDS:
        if t["needs"] == "opencl" and not opencl_present:
            print(f"tune {t['name']}: skipped (no OpenCL device)")
            continue
        print(f"tune {t['name']}: {shlex.join(t['cmd'])}", flush=True)
        if t["pin"]:
            p = run(taskset(core) + t["cmd"])
        else:
            p = run(t["cmd"], env=dict(os.environ, **({"NUMLEAN_TUNE_CORE": str(core)} if core is not None else {})))
        check_tuner(t["name"], p.stderr)
    env = dict(os.environ, **REBUILD_ENV)
    print(f"rebuild with {REBUILD_ENV}: {shlex.join(REBUILD_COMMAND)}", flush=True)
    run(REBUILD_COMMAND, env=env)
    return time.time() - t0


def taskset(core):
    return ["taskset", "-c", str(core)] if core is not None else []


# ---------------------------------------------------------------------------------- measuring
def summarize(values):
    return {
        "median": statistics.median(values),
        "min": min(values),
        "mean": statistics.fmean(values),
        "stddev": statistics.stdev(values) if len(values) > 1 else 0.0,
    }


def run_case(kernel, layout, prec, impl, n, samples, min_ms, core, env, timeout):
    cmd = taskset(core) + bench_command("run", kernel, layout, prec, impl, str(n), str(samples), str(min_ms))
    p = subprocess.run(cmd, cwd=ROOT, text=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE, env=env,
                       timeout=timeout)
    if p.returncode == 3:
        return None, "unavailable", None
    if p.returncode != 0:
        return None, f"exit {p.returncode}: {p.stderr.strip()[-300:]}", None
    vals, checksum = [], None
    for line in p.stdout.splitlines():
        parts = line.split()
        if len(parts) == 2 and parts[0] == "sample":
            vals.append(float(parts[1]) / 1e9)
        elif len(parts) == 2 and parts[0] == "checksum":
            checksum = float(parts[1])
    if len(vals) != samples:
        return None, f"expected {samples} samples, got {len(vals)}", None
    return vals, None, checksum


def environment(command):
    return {
        "lean": first_line(run_optional(["lean", "--version"])),
        "lake": first_line(run_optional(["lake", "--version"])),
        "cc": first_line(run_optional(["cc", "--version"])),
        "flags": "c-naive: -O3 -march=native -ffp-contract=off; Lean: -mfma -ffp-contract=off",
        "gitCommit": run_optional(["git", "rev-parse", "HEAD"]),
        "gitDirty": (run_optional(["git", "status", "--porcelain"]) or "") != "",
        "command": command,
        "openblasNumThreads": "1 (openblas-mt: one per physical core)",
        "numleanThreads": "1 (numlean-cpu-mt: NUMLEAN_THREADS unset, the performance cores)",
    }


def main():
    ap = argparse.ArgumentParser(description="Run the NumLeanPerf BLAS benchmarks.")
    ap.add_argument("--kernel", action="append")
    ap.add_argument("--layout", action="append")
    ap.add_argument("--prec", action="append")
    ap.add_argument("--impl", action="append")
    ap.add_argument("--samples", type=int, default=7)
    ap.add_argument("--min-ms", type=int, default=20)
    ap.add_argument("--max-call-s", type=float, default=10.0,
                    help="skip a size (and larger ones) whose predicted time per call exceeds this")
    ap.add_argument("--quick", action="store_true", help="2 smallest sizes only, 3 samples, 5 ms")
    ap.add_argument("--no-tune", action="store_true", help="skip the autotuners: the result is marked untuned")
    ap.add_argument("--no-build", action="store_true")
    ap.add_argument("--core", type=int, default=None, help="pin to this core with taskset (default: unpinned)")
    ap.add_argument("--settle", type=float, default=0, metavar="S",
                    help="seconds of rest between the rebuild after tuning and the first measurement (the CPU cools down)")
    ap.add_argument("--out-dir", type=Path, default=RESULTS_DIR)
    args = ap.parse_args()
    if args.quick:
        args.samples, args.min_ms = 3, 5

    command = " ".join(["benchmarks/run.py", *sys.argv[1:]])
    if not args.no_build:
        print("lake build blasbench", flush=True)
        run(["lake", "build", "blasbench"])
    listing = json.loads(run(bench_command("--list")).stdout)
    env_info = listing.get("environment", {})
    opencl = env_info.get("opencl")

    tuning = {"status": "untuned"}
    if args.no_tune:
        print("WARNING: --no-tune: results are marked UNTUNED and must not be submitted.", file=sys.stderr)
    else:
        seconds = tune(opencl is not None, args.core)
        if args.settle:
            print(f"settle: {args.settle:g} s", flush=True)
            time.sleep(args.settle)
        listing = json.loads(run(bench_command("--list")).stdout)  # re-read: tuning ids may change
        env_info = listing.get("environment", {})
        tuning = {"status": "tuned", "seconds": round(seconds, 1),
                  "host": tuning_files("host"), "opencl": tuning_files("opencl"),
                  "reported": env_info.get("tuning")}
    if args.no_tune:
        tuning["reported"] = env_info.get("tuning")

    run_env = dict(os.environ, OPENBLAS_NUM_THREADS="1", OMP_NUM_THREADS="1", NUMLEAN_THREADS="1")
    mt_env = {k: v for k, v in os.environ.items() if k != "NUMLEAN_THREADS"}
    mt_env.update(OPENBLAS_NUM_THREADS=str(physical_cores()), OMP_NUM_THREADS=str(physical_cores()))
    cpu = cpu_model()
    machine = {
        "id": machine_id(cpu, opencl), "cpu": cpu, "logicalCores": os.cpu_count(), "memoryBytes": memory_bytes(),
        "os": platform.platform(), "kernel": platform.release(), "opencl": opencl,
        "openblas": env_info.get("openblas"), "cublas": env_info.get("cublas"), "pinnedCore": args.core,
    }

    impls = {i["id"]: i for i in listing["implementations"]}
    selected_impls = [i for i in impls.values() if i["available"] and (not args.impl or i["id"] in args.impl)]
    kernels = [k for k in listing["kernels"] if not args.kernel or k["id"] in args.kernel]
    results, skipped = [], []

    for k in kernels:
        flops = FLOPS[k["id"]]
        sizes = sorted(k["sizes"])
        if args.quick:
            sizes = sizes[:2]
        for layout in k["layouts"]:
            if args.layout and layout not in args.layout:
                continue
            for prec in k["precisions"]:
                if args.prec and prec not in args.prec:
                    continue
                for impl in selected_impls:
                    if prec not in impl["precisions"]:
                        continue
                    last = None  # (n, median)
                    stop = None
                    for n in sizes:
                        if stop:
                            skipped.append({"kernel": k["id"], "layout": layout, "prec": prec, "impl": impl["id"], "n": n, "reason": stop})
                            continue
                        if last:
                            pred = last[1] * (n / last[0]) ** COMPLEXITY[k["id"]]
                            if pred > args.max_call_s:
                                stop = f"too slow: predicted {pred:.1f} s per call > {args.max_call_s} s"
                                skipped.append({"kernel": k["id"], "layout": layout, "prec": prec, "impl": impl["id"], "n": n, "reason": stop})
                                continue
                        label = f"{k['id']} {layout} {prec} {impl['id']} n={n}"
                        try:
                            mt = impl["id"] in MT_IMPLS
                            vals, err, checksum = run_case(k["id"], layout, prec, impl["id"], n, args.samples, args.min_ms,
                                                           None if mt else args.core, mt_env if mt else run_env,
                                                           timeout=max(600, args.max_call_s * args.samples * 20))
                        except subprocess.TimeoutExpired:
                            vals, err, checksum = None, "timeout", None
                        if vals is None:
                            print(f"{label}: SKIPPED ({err})", flush=True)
                            skipped.append({"kernel": k["id"], "layout": layout, "prec": prec, "impl": impl["id"], "n": n, "reason": err})
                            if err != "unavailable":
                                stop = err
                            else:
                                stop = "unavailable"
                            continue
                        s = summarize(vals)
                        fl = flops(n)
                        results.append({"kernel": k["id"], "layout": layout, "prec": prec, "impl": impl["id"], "n": n,
                                        "samples": vals, **s, "flops": fl, "gflops": fl / s["median"] / 1e9, "checksum": checksum})
                        last = (n, s["median"])
                        print(f"{label}: median {s['median']:.4g}s  {fl / s['median'] / 1e9:.3g} GFLOP/s", flush=True)

    created = datetime.now(timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z")
    run_id = re.sub(r"[^0-9A-Za-z-]", "", created.replace(":", ""))
    doc = {
        "schemaVersion": SCHEMA_VERSION, "runId": run_id, "createdAt": created, "machine": machine, "tuning": tuning,
        "environment": environment(command),
        "kernels": {k["id"]: {"name": k["name"], "description": k["description"], "layouts": k["layouts"],
                              "sizes": k["sizes"], "precisions": k["precisions"], "flopsFormula": FLOPS_FORMULA[k["id"]],
                              **({"batch": BATCH} if k["id"] == "gemm-batched" else {})} for k in kernels},
        "implementations": {i["id"]: {"name": i["name"], "tier": i["tier"], "language": i["language"],
                                      "description": i["description"], "available": i["available"], "reason": i.get("reason"),
                                      "precisions": i["precisions"], "code": implementation_code(i)} for i in impls.values()},
        "results": results, "skipped": skipped,
    }
    out_dir = args.out_dir / machine["id"]
    out_dir.mkdir(parents=True, exist_ok=True)
    out = out_dir / f"{run_id}.json"
    out.write_text(json.dumps(doc, indent=1) + "\n")
    if tuning["status"] == "tuned":
        # keep the tables the run was built with next to it, so the numbers can be reproduced
        keep = out_dir / "tuning" / run_id
        for kind in ("host", "opencl"):
            for f in tuning_paths(kind):
                keep.mkdir(parents=True, exist_ok=True)
                (keep / f"{kind}-{f.parent.name}.txt").write_bytes(f.read_bytes())
    write_index(args.out_dir, doc, out)
    print(f"wrote {out}")
    if tuning["status"] != "tuned":
        print("NOTE: untuned results: do not submit.", file=sys.stderr)


def write_index(results_dir, doc, out):
    path = results_dir / "index.json"
    index = json.loads(path.read_text()) if path.exists() else {"schemaVersion": SCHEMA_VERSION, "runs": []}
    rel = str(out.relative_to(results_dir))
    index["schemaVersion"] = SCHEMA_VERSION
    index["runs"] = [r for r in index["runs"] if r["file"] != rel]
    index["runs"].append({
        "file": rel, "machineId": doc["machine"]["id"],
        "machine": {k: doc["machine"].get(k) for k in ("cpu", "logicalCores", "memoryBytes", "os")}
                   | {"gpu": (doc["machine"].get("opencl") or {}).get("device")},
        "createdAt": doc["createdAt"], "tuned": doc["tuning"]["status"] == "tuned",
        "kernels": sorted(doc["kernels"].keys()),
    })
    index["runs"].sort(key=lambda r: r["createdAt"], reverse=True)
    path.write_text(json.dumps(index, indent=1) + "\n")


if __name__ == "__main__":
    main()
