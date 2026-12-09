import NumLeanPerf.Blas.Spec
import NumLeanPerf.Blas.Timing
import NumLeanPerf.Blas.Cpu

/-!
# Command line of `blasbench`

* `blasbench --list`: JSON description of kernels, implementations and the environment (see `benchmarks/run.py`).
* `blasbench run <kernel> <layout> <prec> <impl> <n> <samples> <min-ms>`: prints `sample <ns per call>` lines
  and `checksum <x>`. Exit code 0 ok, 2 usage, 3 implementation unavailable here.
-/

namespace NumLeanPerf.Blas

structure Source where
  file : String
  symbol : String

structure Impl where
  id : String
  name : String
  /-- `lean`, `c` or `lib`. -/
  language : String
  tier : String
  description : String
  sources : List (Kernel × Source)
  /-- `none` if the implementation can run `prec` here, else why not. -/
  unavailable : Prec → IO (Option String)
  make : Kernel → Layout → Prec → Nat → IO Case

def jstr (s : String) : String :=
  let esc := s.foldl (fun acc c => acc ++ match c with
    | '"' => "\\\"" | '\\' => "\\\\" | '\n' => "\\n" | '\r' => "\\r" | '\t' => "\\t" | c => c.toString) ""
  "\"" ++ esc ++ "\""

def jopt : Option String → String
  | some s => jstr s
  | none => "null"

def jlist (xs : List String) : String := "[" ++ ",".intercalate xs ++ "]"

def Impl.json (i : Impl) : IO String := do
  let reasons ← [Prec.f32, .f64].mapM fun p => do return (p, ← i.unavailable p)
  let precs := reasons.filter (·.2.isNone) |>.map (·.1.id)
  let reason := if precs.isEmpty then (reasons.head?.bind (·.2)) else none
  let note := reasons.filterMap (·.2) |>.head?
  let srcs := i.sources.map fun (k, s) =>
    s!"{jstr k.id}:\{\"file\":{jstr s.file},\"symbol\":{jstr s.symbol}}"
  return s!"\{\"id\":{jstr i.id},\"name\":{jstr i.name},\"language\":{jstr i.language},\"tier\":{jstr i.tier}," ++
    s!"\"description\":{jstr i.description},\"available\":{precs.isEmpty |> not},\"reason\":{jopt (reason <|> note)}," ++
    s!"\"precisions\":{jlist (precs.map jstr)},\"sources\":\{{",".intercalate srcs}}}"

def kernelJson (k : Kernel) : String :=
  s!"\{\"id\":{jstr k.id},\"name\":{jstr k.name},\"description\":{jstr k.description}," ++
  s!"\"layouts\":{jlist (k.layouts.map (jstr ·.id))},\"sizes\":{jlist (k.sizes.map toString)}," ++
  s!"\"precisions\":[\"f32\",\"f64\"],\"vectorLayouts\":{k.isVector},\"flops\":{jstr k.flopsFormula}," ++
  s!"\"batch\":{if k == .gemmBatched then batchCount else 1}}"

def listJson (impls : List Impl) (environment : IO String) : IO String := do
  let is ← impls.mapM (·.json)
  return s!"\{\"implementations\":{jlist is},\"kernels\":{jlist (Kernel.all.map kernelJson)}," ++
    s!"\"environment\":{← environment}}"

/-- `check <kernel> <layout> <prec> <impl> <n>`: one call on fresh data, prints `checksum <x>` (for comparing tiers). -/
def checkCase (impls : List Impl) (args : List String) : IO UInt32 := do
  let [kid, lid, pid, iid, ns] := args
    | IO.eprintln "usage: blasbench check <kernel> <layout> <prec> <impl> <n>"; return 2
  let some k := Kernel.ofId? kid | IO.eprintln s!"unknown kernel {kid}"; return 2
  let some l := Layout.ofId? lid | IO.eprintln s!"unknown layout {lid}"; return 2
  let some p := Prec.ofId? pid | IO.eprintln s!"unknown precision {pid}"; return 2
  let some n := ns.toNat? | IO.eprintln "bad n"; return 2
  let some impl := impls.find? (·.id == iid) | IO.eprintln s!"unknown implementation {iid}"; return 2
  if let some why ← impl.unavailable p then
    IO.eprintln s!"{iid} unavailable ({pid}): {why}"; return 3
  let c ← impl.make k l p n
  c.step
  IO.println s!"checksum {← c.sync}"
  return 0

def runCase (impls : List Impl) (args : List String) : IO UInt32 := do
  let [kid, lid, pid, iid, ns, ss, ms] := args
    | IO.eprintln "usage: blasbench run <kernel> <layout> <prec> <impl> <n> <samples> <min-ms>"; return 2
  let some k := Kernel.ofId? kid | IO.eprintln s!"unknown kernel {kid}"; return 2
  let some l := Layout.ofId? lid | IO.eprintln s!"unknown layout {lid}"; return 2
  let some p := Prec.ofId? pid | IO.eprintln s!"unknown precision {pid}"; return 2
  let some n := ns.toNat? | IO.eprintln "bad n"; return 2
  let some samples := ss.toNat? | IO.eprintln "bad samples"; return 2
  let some minMs := ms.toNat? | IO.eprintln "bad min-ms"; return 2
  let some impl := impls.find? (·.id == iid) | IO.eprintln s!"unknown implementation {iid}"; return 2
  if !(k.layouts.any (· == l)) then
    IO.eprintln s!"layout {lid} is not defined for {kid}"; return 2
  if let some why ← impl.unavailable p then
    IO.eprintln s!"{iid} unavailable ({pid}): {why}"; return 3
  let c ← impl.make k l p n
  let m ← measure samples minMs c.step c.sync
  for s in m.samples do
    IO.println s!"sample {s}"
  IO.println s!"checksum {m.checksum}"
  return 0

def hostImpls : List Impl :=
  let leanSrc (m : String) := Kernel.all.map fun k =>
    (k, ({ file := s!"NumLeanPerf/Blas/{m}.lean", symbol := (if k == .gemmBatched then .gemm else k).id } : Source))
  let cSrc := Kernel.all.map fun k =>
    (k, ({ file := "NumLeanPerf/Blas/c/naive_impl.h", symbol := s!"FN(naive_{(if k == .gemmBatched then .gemm else k).id})" } : Source))
  let host (impl : String) : Prec → IO (Option String) := fun p => pure (hostUnavailable impl p)
  [ { id := "lean-native", name := "Lean (native)", language := "lean", tier := "lean-native"
      description := "Naive Lean: Nat indices, ordinary for loops, FloatArray with bounds-checked access."
      sources := leanSrc "Native", unavailable := host "lean-native"
      make := hostCase "lean-native" },
    { id := "lean-fast", name := "Lean (optimized)", language := "lean", tier := "lean-fast"
      description := "The same algorithm in Lean the way the compiler likes it: USize indices, tail recursion, unchecked FloatArray access. Still no tiling or blocking."
      sources := leanSrc "Fast", unavailable := host "lean-fast"
      make := hostCase "lean-fast" },
    { id := "c-naive", name := "C (naive)", language := "c", tier := "c-naive"
      description := "The same loops in C (-O3 -march=native -ffp-contract=off, no fast-math), called through the Lean FFI."
      sources := cSrc, unavailable := host "c-naive"
      make := hostCase "c-naive" },
    { id := "openblas", name := "OpenBLAS (single core)", language := "lib", tier := "openblas"
      description := "cblas_{s,d}axpy/dot/gemv/ger/gemm from the system OpenBLAS, one thread."
      sources := [], unavailable := host "openblas"
      make := hostCase "openblas" },
    { id := "openblas-mt", name := "OpenBLAS (all cores)", language := "lib", tier := "openblas"
      description := "cblas_{s,d}axpy/dot/gemv/ger/gemm from the system OpenBLAS, one thread per physical core (OPENBLAS_NUM_THREADS), the process not pinned."
      sources := [], unavailable := host "openblas"
      make := hostCase "openblas" },
    { id := "cublas", name := "cuBLAS", language := "lib", tier := "cublas"
      description := "cublas{S,D}axpy/dot/gemv/ger/gemm from cuBLAS, data resident on the GPU."
      sources := [], unavailable := host "cublas"
      make := fun k l p n => cublasCase k l p n } ]

/-- The `environment` object of `--list`; `opencl` is a JSON object or `null`. -/
def environmentJson (opencl : String) : String :=
  let ob := Ffi.openblasConfig ()
  let dev := Ffi.cudaDevice ()
  s!"\{\"opencl\":{opencl},\"openblas\":{if ob.isEmpty then "null" else jstr ob}," ++
  s!"\"cublas\":{if Ffi.available 2 == 1 then jstr (if dev.isEmpty then "cuBLAS" else dev) else "null"}," ++
  s!"\"threads\":\"1, the tiers -mt: several\",\"leanVersion\":{jstr Lean.versionString}}"

def hostEnvironment : IO String := return environmentJson "null"

end NumLeanPerf.Blas
