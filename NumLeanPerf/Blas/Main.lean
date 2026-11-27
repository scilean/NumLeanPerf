import NumLeanPerf.Blas.Cli
import NumLeanPerf.Blas.NumLean

/-!
# `blasbench`: every tier, host and device

Registers the NumLean tiers next to the host tiers of `Cli.hostImpls`.
-/

namespace NumLeanPerf.Blas

open NumLean NumLean.Tensor NumLean.KernelLang

def cpu32 : NL.Env Float32 (Buffer Float32) where
  make N seed := Tensor.ofFn fun i : Fin N => (value i.val seed).toFloat32
  ofFloat := Float.toFloat32
  toFloat := Float32.toFloat

def cpu64 : NL.Env Float64 (Buffer Float64) where
  make N seed := Tensor.ofFn fun i : Fin N => value i.val seed
  ofFloat := id
  toFloat := id

def cl32 : NL.Env (CL Float32) (CLBuffer Float32) where
  make N seed := Tensor.ofHost (Tensor.ofFn fun i : Fin N => (value i.val seed).toFloat32 : Float32^[N])
  ofFloat x := OpenCLType.toDevice x.toFloat32
  toFloat s := Float32.toFloat (OpenCLType.toHost s : Float32)

def cl64 : NL.Env (CL Float64) (CLBuffer Float64) where
  make N seed := Tensor.ofHost (Tensor.ofFn fun i : Fin N => value i.val seed : Float64^[N])
  ofFloat x := OpenCLType.toDevice x
  toFloat s := (OpenCLType.toHost s : Float64)

/-- Why the device is unusable for `prec`, `none` if it can run it. -/
def openclUnavailable (prec : Prec) : IO (Option String) := do
  try
    OpenCL.init
    if prec == .f64 then
      let info ← OpenCL.deviceInfo
      unless (info.splitOn "double precision): yes").length > 1 do
        return some s!"the OpenCL device has no double precision (fp64): {← OpenCL.selectedDeviceName}"
    return none
  catch e => return some s!"no usable OpenCL device: {e}"

def nlSources (names : Kernel → String) : List (Kernel × Source) :=
  Kernel.all.map fun k => (k, { file := "NumLeanPerf/Blas/NumLean.lean", symbol := names k })

def nlImpls : List Impl :=
  [ { id := "numlean-cpu", name := "NumLean (CPU)", language := "lean", tier := "numlean-cpu"
      description := "NumLean's host tensor algebra (TensorRingOps instance for Float32/Float64: generic loops for small sizes, compiled kernels above, by the tuned host table), one thread."
      sources := nlSources fun k => match k with
        | .axpy | .dot => "vecCase" | .gemv | .ger => "matVecCase" | _ => "gemmCase"
      unavailable := fun _ => pure none
      make := fun k l p n => match p with
        | .f32 => NL.mkCase (inst := Host.tensorRingOpsAuto32) cpu32 k l n
        | .f64 => NL.mkCase (inst := Host.tensorRingOpsAuto64) cpu64 k l n },
    { id := "numlean-cpu-mt", name := "NumLean (CPU, all cores)", language := "lean", tier := "numlean-cpu"
      description := "The same code as numlean-cpu, the process not pinned and NUMLEAN_THREADS unset: the compiled kernels whose groups are independent run on NumLean's pool of threads (the performance cores), by the schedules of the tuned host table; the same bits as one thread."
      sources := nlSources fun k => match k with
        | .axpy | .dot => "vecCase" | .gemv | .ger => "matVecCase" | _ => "gemmCase"
      unavailable := fun _ => pure none
      make := fun k l p n => match p with
        | .f32 => NL.mkCase (inst := Host.tensorRingOpsAuto32) cpu32 k l n
        | .f64 => NL.mkCase (inst := Host.tensorRingOpsAuto64) cpu64 k l n },
    { id := "numlean-cpu-compiled", name := "NumLean (CPU, always compiled)", language := "lean", tier := "numlean-cpu"
      description := "Diagnostic: NumLean's compiled host kernels for every call, bypassing the size dispatch (what the dispatch would give if it never chose the generic loop)."
      sources := nlSources fun k => match k with
        | .axpy | .dot => "vecCase" | .gemv | .ger => "matVecCase" | _ => "gemmCase"
      unavailable := fun _ => pure none
      make := fun k l p n => match p with
        | .f32 => NL.mkCase (inst := Host.tensorRingOps32) cpu32 k l n
        | .f64 => NL.mkCase (inst := Host.tensorRingOps64) cpu64 k l n },
    { id := "numlean-opencl", name := "NumLeanOpenCL (GPU)", language := "lean", tier := "numlean-opencl"
      description := "NumLeanOpenCL's device tensor algebra (hand-written OpenCL kernels), data resident on the device; a result is awaited by a one-entry read."
      sources := nlSources fun k => match k with
        | .axpy | .dot => "vecCase" | .gemv | .ger => "matVecCase" | _ => "gemmCase"
      unavailable := openclUnavailable
      make := fun k l p n => match p with
        | .f32 => NL.mkCase cl32 k l n
        | .f64 => NL.mkCase cl64 k l n },
    { id := "numlean-opencl-gen", name := "NumLeanOpenCL (generated kernels)", language := "lean", tier := "numlean-opencl-gen"
      description := "NumLean's generated device kernels (deviceRingOps32/64), tuned by the device tuner."
      sources := nlSources fun k => match k with
        | .axpy | .dot => "vecCase" | .gemv | .ger => "matVecCase" | _ => "gemmCase"
      unavailable := openclUnavailable
      make := fun k l p n => match p with
        | .f32 => NL.mkCase (inst := deviceRingOps32) cl32 k l n
        | .f64 => NL.mkCase (inst := deviceRingOps64) cl64 k l n } ]

def environment : IO String := do
  let cl ← try
      OpenCL.init
      let name ← OpenCL.selectedDeviceName
      let info ← OpenCL.deviceInfo
      let fp64 : Bool := decide ((info.splitOn "double precision): yes").length > 1)
      pure s!"\{\"device\":{jstr name},\"fp64\":{fp64},\"driver\":null,\"info\":{jstr info}}"
    catch _ => pure "null"
  return environmentJson cl

end NumLeanPerf.Blas

open NumLeanPerf.Blas in
def main (args : List String) : IO UInt32 := do
  let impls := hostImpls ++ nlImpls
  match args with
  | ["--list"] => IO.println (← listJson impls environment); return 0
  | "check" :: rest => checkCase impls rest
  | "run" :: rest => runCase impls rest
  | _ => IO.eprintln "usage: blasbench --list | check <kernel> <layout> <prec> <impl> <n> | run <kernel> <layout> <prec> <impl> <n> <samples> <min-ms>"; return 2
