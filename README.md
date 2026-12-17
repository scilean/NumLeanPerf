# NumLeanPerf

**This repository is the source code and the data of the [NumLean BLAS benchmarks](https://scilean.github.io/benchmarks/blas/)** on the SciLean website.

BLAS kernels in Lean, compared across seven ways of computing them, on every machine that submits results.

| tier id | what | precisions |
|---|---|---|
| `lean-native` | naive Lean: `Nat` indices, ordinary `for` loops, `FloatArray`, bounds-checked access | f64 |
| `lean-fast` | the same algorithm written for the compiler: `USize`, tail recursion, unchecked access. No tiling, no cache tricks | f64 |
| `c-naive` | the same loops in C (`-O3 -march=native -ffp-contract=off`, no fast-math): what the Lean code would cost if it were as cheap as C | f32, f64 |
| `numlean-cpu` | NumLean's host tensor algebra (`TensorRingOps`: generic loops for small sizes, compiled kernels above), one thread, **tuned** | f32, f64 |
| `numlean-cpu-mt` | the same code on all the performance cores: a launch runs on as many threads of NumLean's pool as its work is worth (NumLean's default, not tuned); the tuned table chooses how `gemm` blocks and packs for several threads. The same bits as one thread | f32, f64 |
| `numlean-opencl-gen` | NumLean's generated device kernels (`deviceRingOps32/64`), **tuned** per device | f32, f64 (device needs fp64) |
| `openblas` | `cblas_{s,d}…` from the system OpenBLAS, one thread | f32, f64 |
| `openblas-mt` | the same, one thread per physical core | f32, f64 |
| `cublas` | cuBLAS, data resident on the GPU (only when a CUDA toolkit is found at build time) | f32, f64 |

Tiers that cannot run on a machine (no GPU, no fp64, no OpenBLAS, no CUDA, `FloatArray` has no `Float32`) are
reported as unavailable with the reason, and show greyed out in the viewer.

## Kernels and layouts

All matrices are `n × n`. Fresh outputs (`gemv`'s `y`, `gemm`'s `C`) are contiguous.

| kernel | operation | sizes `n` | layouts |
|---|---|---|---|
| `axpy` | `y ← 0.001·x + y` (in place) | 10² … 10⁷ | `contig`, `strided` |
| `dot` | `x·y` | 10² … 10⁷ | `contig`, `strided` |
| `gemv` | `y ← A x` | 16 … 4096 | `contig`, `strided`, `colmajor` |
| `ger` | `A ← A + 0.001·x yᵀ` (in place) | 16 … 4096 | `contig`, `strided`, `colmajor` |
| `gemm` | `C ← A B` | 16 … 2048 | `contig`, `strided`, `colmajor` |
| `gemm-batched` | 8 independent products `C_k ← A_k B_k` | 8 … 512 | `contig`, `strided`, `colmajor` |

Layouts (the same ones as NumLean's own performance table):

* `contig`: vectors with increment 1, matrices row-major with `lda = n`;
* `strided`: vectors with increment 2 (every second entry of an array of `2n`), matrices are `n × n` sub-matrices of
  `n × 2n` row-major arrays (`lda = 2n`);
* `colmajor`: matrices column-major with `lda = n` (the storage of the transpose); vectors contiguous. `gemm`'s `C` is
  row-major, as the fresh output of NumLean's `tensorGemmNew`.

Every implementation reads exactly these elements: the Lean and C code take a row stride and a column stride, OpenBLAS is
called with the matching `order`/`lda`/`inc`, NumLean with the matching `Layout`. All host tiers agree on the results
(`blasbench check …` prints a checksum after one call on fresh data).

## How a time is measured

**Threads.** Every tier runs on one thread, pinned to `--core` (`NUMLEAN_THREADS=1`, `OPENBLAS_NUM_THREADS=1`), except
the tiers `…-mt`: their processes are not pinned, NumLean runs with `NUMLEAN_THREADS` unset (its default team: the
performance cores the process may use) and OpenBLAS with one thread per physical core. NumLean's results do not depend
on the threads (`numlean-cpu` and `numlean-cpu-mt` print the same checksum).

One process per (kernel, layout, precision, tier, size). Data is built before the clock starts. A *sample* is a batch of
calls divided by the number of calls; the batch is calibrated to at least `--min-ms` (default 20 ms) and ends with one
synchronisation (a no-op on the host, a one-entry read-back on a device), so a GPU is measured with its launches queued
as an application would queue them, but the result must have arrived. `--samples` samples (default 7) are reported with
median, min, mean and standard deviation. A size is skipped, with all larger ones, when the previous size predicts a call
above `--max-call-s` (default 10 s); the viewer shows where.

Fresh-output kernels: the Lean and C tiers and OpenBLAS write into the caller's buffer; NumLean uses its `…New`
methods, which allocate the output (that is how its API is used). On a device, pending results are awaited at the end of
each batch.

## Requirements

* Lean and Lake from `lean-toolchain` (via `elan`), SSH access to `github.com:scilean` (NumLeanOpenCL and NumLean are
  private), `python3`, a C compiler. Run `lake exe cache get` before the first `lake build` and after every change of
  Mathlib's version, else Lake compiles Mathlib itself. The first `lake build` compiles NumLean, Mathlib's native code
  and NumLeanOpenCL and takes a long time and about 15 GB of disk.
* **OpenBLAS** (`libopenblas.so`, e.g. `sudo apt install libopenblas-dev`; headers are not needed). Detected automatically;
  without it the `openblas` tier is unavailable.
* **An OpenCL device** with an ICD (e.g. `intel-opencl-icd`, `pocl-opencl-icd`, vendor drivers) and `libOpenCL.so`;
  `NUMLEAN_OPENCL_DEVICE=<index or substring>` selects the device (default: the first GPU, else the first CPU).
* **cuBLAS** (optional): a CUDA toolkit with `include/cublas_v2.h`; `CUDA_HOME` (default `/usr/local/cuda`). Force detection
  with `NUMLEANPERF_CUBLAS=0|1`, `NUMLEANPERF_OPENBLAS=0|1`. The cuBLAS tier is written but has not been run on a machine
  with CUDA yet; please report problems.

## Build and run

```sh
lake build blasbench                       # the benchmark executable
.lake/build/bin/blasbench --list           # kernels, tiers, what is available here (JSON)
.lake/build/bin/blasbench check gemm contig f64 openblas 64    # one call on fresh data, prints a checksum
benchmarks/run.py --quick                  # a few small sizes of everything (tunes first, see below)
benchmarks/run-full.sh --smoke             # does everything run? the smallest sizes, untuned, into .lake/smoke-results
benchmarks/run-full.sh                     # the full run, writes benchmarks/results/<machine>/<time>.json
benchmarks/run.py --kernel gemm --layout contig --prec f64 --impl lean-fast --impl openblas
```

`lake build blasbenchHost` builds only the host tiers (no NumLean, no OpenCL) and takes seconds; it is meant for developing
the Lean and C tiers.

View the results:

```sh
python3 -m http.server -d benchmarks 8000   # then open http://localhost:8000/site/
```

Choose the machine, kernel, layout and precision; the chart shows time per call, GFLOP/s or the speedup over a baseline for
every tier against `n`. The code panel shows the source of a Lean or C tier for the selected kernel (library tiers have no
source to show).

## Tuning comes first

NumLean chooses its host kernels and its device kernels (groups of a reduction, lanes of a `gemv` row, tiles of `gemm`, the
size from which a compiled kernel beats the generic loop) by a **tuning table per machine / device**. The tables are
measured by two tuners and **fixed when the program is built**. Benchmarking NumLean with the default tables (measured on
someone else's machine) says little about your machine, so `benchmarks/run.py` always does this first:

1. `lake exe numleanTune host` writes `~/.cache/numlean/host/<cpu>/tuning-v2.txt` (format 2: with the blocks and
   packing of `gemm` on several threads; it pins its serial phase to `NUMLEAN_TUNE_CORE` itself, which `run.py` sets
   from `--core`, and measures the part on several threads on the whole machine, so it runs unpinned; `run.py` stops when
   the machine was too busy for that part),
2. `lake exe tuneOpenCL` writes `~/.cache/numlean/opencl/<device>/tuning-v1.txt` (skipped without an OpenCL device),
3. `NUMLEAN_TUNING=native lake build blasbench` bakes the tables in,

and only then measures. It takes about 10 minutes (the rebuild compiles the kernels that depend on the tables again).
`--no-tune` skips it for development; such a result is marked
`"untuned"` and must not be submitted. Run the tuners on an otherwise idle machine, on mains power, ideally pinned to one core
(`--core N`; on hybrid CPUs choose a performance core, `cat /sys/devices/cpu_core/cpus`).

## Submitting benchmark data

1. Use an idle machine on mains power; close browsers and builds. Laptops: performance governor if you can, and keep
   the GPU idle otherwise.
2. `git pull`, then `lake exe cache get` and `lake build blasbench` once so that the sources are compiled.
3. Run the full benchmark:

   ```sh
   benchmarks/run-full.sh --core 3       # pick a performance core; about 70 minutes on an i7-1280P
   ```

   It builds the benchmark and the tuners, waits until the machine is quiet, runs `benchmarks/run.py` (tune, rebuild,
   measure) with the pinning and threads above, and checks the result. It stops on a battery and on a busy machine.

   The result is written to `benchmarks/results/<machine-id>/<timestamp>.json`, together with the tuning tables it used
   (`tuning/` next to it), and `benchmarks/results/index.json` is updated. The machine id is the CPU model plus the OpenCL
   device.
4. Look at it in the viewer (`python3 -m http.server -d benchmarks 8000`).
5. Commit `benchmarks/results/<machine-id>/` and `benchmarks/results/index.json` and open a pull request. CI re-checks
   the schema and rejects untuned results.

Include in the pull request description anything that is not in the file: a laptop on battery, thermal throttling, a
shared machine, a driver you know is old.

## Layout of the repository

```text
NumLeanPerf/Blas/Spec.lean        kernels, layouts, sizes, strides (the contract of every tier)
NumLeanPerf/Blas/Native.lean      tier lean-native
NumLeanPerf/Blas/Fast.lean        tier lean-fast
NumLeanPerf/Blas/c/               naive C, OpenBLAS and cuBLAS backends (core.c), the Lean FFI wrappers
NumLeanPerf/Blas/NumLean.lean     NumLean tiers (host and device) over TensorRingOps
NumLeanPerf/Blas/Cli.lean         `blasbench --list | check | run`
NumLeanPerf/Blas/Main.lean        the executable (all tiers); MainHost.lean: host tiers only
benchmarks/run-full.sh            the full suite in one command (and --smoke)
benchmarks/run.py                 tuning, measuring, writing results
benchmarks/check_results.py       schema check of a results file
benchmarks/site/                  the viewer (static; scilean.github.io publishes it with the results every night)
benchmarks/ctest/                 plain-C test of the C backends: naive C against OpenBLAS and a reference
```
