#!/usr/bin/env python3
"""Mock of the `blasbench` CLI with fake (model-based) timings, for testing run.py and the site.
Select with BLASBENCH="python3 benchmarks/mock_blasbench.py"; MOCK_MACHINE=a|b varies the fake machine."""
import json
import math
import os
import random
import sys

M = os.environ.get("MOCK_MACHINE", "a")
K = [
    ("axpy", "axpy", "y := a*x + y", ["contig", "strided"], [1000, 10000, 100000, 1000000, 10000000], 1),
    ("dot", "dot", "x . y", ["contig", "strided"], [1000, 10000, 100000, 1000000, 10000000], 1),
    ("gemv", "gemv", "y := A x", ["contig", "strided", "colmajor"], [16, 64, 256, 1024, 4096], 2),
    ("ger", "ger", "A += x y^T", ["contig", "strided", "colmajor"], [16, 64, 256, 1024, 4096], 2),
    ("gemm", "gemm", "C := A B", ["contig", "strided", "colmajor"], [16, 64, 256, 512, 1024, 2048], 3),
    ("gemm-batched", "batched gemm", "8 independent products", ["contig", "colmajor"], [16, 64, 128, 256, 512], 3),
]
# (id, name, tier, language, gflops-ish peak, startup ns, precisions)
I = [
    ("lean-native", "Lean native", "lean", "lean", 0.4, 300, ["f64"]),
    ("lean-fast", "Lean optimized", "lean", "lean", 1.2, 250, ["f64"]),
    ("c-naive", "C naive", "c", "c", 1.5, 150, ["f32", "f64"]),
    ("numlean-cpu", "NumLean CPU", "numlean", "lean", 25, 900, ["f32", "f64"]),
    ("numlean-opencl-gen", "NumLean OpenCL", "numlean", "lean", 180, 40000, ["f32"]),
    ("openblas", "OpenBLAS", "lib", "lib", 45, 400, ["f32", "f64"]),
    ("cublas", "cuBLAS", "lib", "lib", 4000, 12000, ["f32", "f64"]),
]
FL = {"axpy": lambda n: 2 * n, "dot": lambda n: 2 * n, "gemv": lambda n: 2 * n * n, "ger": lambda n: 2 * n * n,
      "gemm": lambda n: 2 * n ** 3, "gemm-batched": lambda n: 16 * n ** 3}


def avail(i):
    if i[0] == "cublas":
        return False, "no CUDA toolkit at build time"
    if i[0] == "numlean-opencl-gen" and M == "b":
        return False, "no OpenCL device"
    return True, None


def listing():
    impls = []
    for i in I:
        a, r = avail(i)
        impls.append({"id": i[0], "name": i[1], "tier": i[2], "language": i[3], "description": f"{i[1]} (mock)", "available": a,
                      "reason": r, "precisions": i[6],
                      "sources": {k[0]: {"file": "NumLeanPerf/Blas/Native.lean" if i[0].startswith("lean") else "NumLeanPerf/Blas/naive.c",
                                         "symbol": f"blas.{k[0]}"} for k in K} if i[3] in ("lean", "c") and i[2] != "numlean" else {}})
    return {"implementations": impls,
            "kernels": [{"id": k[0], "name": k[1], "description": k[2], "layouts": k[3], "sizes": k[4], "precisions": ["f32", "f64"],
                         "vectorLayouts": k[0] in ("axpy", "dot")} for k in K],
            "environment": {"opencl": None if M == "b" else {"device": "Mock iGPU", "fp64": False, "driver": "mock"},
                            "openblas": "OpenBLAS 0.3 (mock)", "cublas": None,
                            "tuning": {"host": "default", "opencl": "default"}, "leanVersion": "mock"}}


def run(argv):
    kernel, layout, prec, impl, n, samples, min_ms = argv[:3] + argv[3:4] + [int(x) for x in argv[4:7]] if False else (
        argv[0], argv[1], argv[2], argv[3], int(argv[4]), int(argv[5]), int(argv[6]))
    i = next((x for x in I if x[0] == impl), None)
    if i is None or not avail(i)[0] or prec not in i[6]:
        sys.exit(3)
    rnd = random.Random(hash((kernel, layout, prec, impl, n, M)) & 0xFFFF)
    peak = i[4] * (1.0 if M == "a" else 0.6) * (1.4 if prec == "f32" else 1.0)
    pen = {"contig": 1.0, "strided": 1.5, "colmajor": 1.8}[layout]
    fl = FL[kernel](n)
    ramp = 1 / (1 + (2e5 / max(fl, 1)) ** 0.5) if i[0] == "numlean-opencl-gen" else 1.0
    t = (i[5] + fl / (peak * ramp) * pen) * 1e-9
    for _ in range(samples):
        print("sample", t * 1e9 * (1 + rnd.gauss(0, 0.02)))
    print("checksum", float(n))


if __name__ == "__main__":
    a = sys.argv[1:]
    if a[:1] == ["--list"]:
        print(json.dumps(listing()))
    elif a[:1] == ["run"] and len(a) == 8:
        run(a[1:])
    else:
        sys.exit(2)
