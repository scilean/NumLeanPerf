#!/usr/bin/env python3
"""Validate benchmark result files (schema version 2) and index.json.

usage: check_results.py [--require-tuned] [FILE_OR_DIR ...]   (default: benchmarks/results)
"""
import json
import sys
from pathlib import Path

KERNELS = {"axpy", "dot", "gemv", "ger", "gemm", "gemm-batched"}
LAYOUTS = {"contig", "strided", "colmajor"}
PRECS = {"f32", "f64"}
RESULT_KEYS = {"kernel", "layout", "prec", "impl", "n", "samples", "median", "min", "mean", "stddev", "flops", "gflops"}


def err(errors, f, msg):
    errors.append(f"{f}: {msg}")


def check_result_file(path, require_tuned, errors):
    try:
        d = json.loads(path.read_text())
    except Exception as e:
        return err(errors, path, f"invalid JSON: {e}")
    if d.get("schemaVersion") != 2:
        err(errors, path, "schemaVersion must be 2")
    for k in ("runId", "createdAt", "machine", "tuning", "environment", "kernels", "implementations", "results", "skipped"):
        if k not in d:
            err(errors, path, f"missing key {k}")
    if errors and any(str(path) in e and "missing key" in e for e in errors):
        return
    m = d["machine"]
    for k in ("id", "cpu", "logicalCores"):
        if k not in m:
            err(errors, path, f"machine.{k} missing")
    if path.parent.name != m.get("id") and path.parent.name != "results":
        err(errors, path, "directory name must be machine.id")
    t = d["tuning"]
    if t.get("status") not in ("tuned", "untuned"):
        err(errors, path, "tuning.status must be tuned|untuned")
    if require_tuned and t.get("status") != "tuned":
        err(errors, path, "untuned results must not be submitted")
    if t.get("status") == "tuned" and not (t.get("host") or t.get("opencl")):
        err(errors, path, "tuned result without tuning file hashes")
    for kid, k in d["kernels"].items():
        if kid not in KERNELS:
            err(errors, path, f"unknown kernel {kid}")
        for key in ("name", "layouts", "sizes", "flopsFormula"):
            if key not in k:
                err(errors, path, f"kernels.{kid}.{key} missing")
    for iid, i in d["implementations"].items():
        for key in ("name", "tier", "language", "available"):
            if key not in i:
                err(errors, path, f"implementations.{iid}.{key} missing")
    for r in d["results"]:
        miss = RESULT_KEYS - r.keys()
        if miss:
            err(errors, path, f"result missing {sorted(miss)}")
            continue
        where = f"{r['kernel']}/{r['layout']}/{r['prec']}/{r['impl']}/{r['n']}"
        if r["kernel"] not in d["kernels"]:
            err(errors, path, f"{where}: kernel not declared")
        elif r["layout"] not in d["kernels"][r["kernel"]]["layouts"]:
            err(errors, path, f"{where}: layout not declared")
        if r["layout"] not in LAYOUTS or r["prec"] not in PRECS:
            err(errors, path, f"{where}: bad layout/prec")
        if r["impl"] not in d["implementations"]:
            err(errors, path, f"{where}: impl not declared")
        if not r["samples"] or any(not (isinstance(s, (int, float)) and s > 0) for s in r["samples"]):
            err(errors, path, f"{where}: samples must be positive numbers")
        if not (0 < r["min"] <= r["median"] and r["median"] > 0):
            err(errors, path, f"{where}: inconsistent min/median")
    for s in d["skipped"]:
        if not {"kernel", "layout", "prec", "impl", "n", "reason"} <= s.keys():
            err(errors, path, "skipped entry incomplete")


def main():
    argv = sys.argv[1:]
    require_tuned = "--require-tuned" in argv
    argv = [a for a in argv if a != "--require-tuned"]
    roots = [Path(a) for a in argv] or [Path(__file__).parent / "results"]
    errors, count = [], 0
    for root in roots:
        files = sorted(root.rglob("*.json")) if root.is_dir() else [root]
        for f in files:
            if f.name == "index.json":
                try:
                    idx = json.loads(f.read_text())
                    for r in idx["runs"]:
                        if not (f.parent / r["file"]).exists():
                            err(errors, f, f"index entry {r['file']} has no file")
                except Exception as e:
                    err(errors, f, f"bad index: {e}")
                continue
            count += 1
            check_result_file(f, require_tuned, errors)
    for e in errors:
        print("ERROR", e)
    print(f"checked {count} result file(s): {'FAILED' if errors else 'ok'}")
    sys.exit(1 if errors else 0)


if __name__ == "__main__":
    main()
