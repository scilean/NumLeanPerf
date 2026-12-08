import Lake
open Lake DSL System

package «NumLeanPerf» where
  version := v!"0.2.0"
  leanOptions := #[⟨`backward.do.legacy, false⟩]
  -- NumLean's generic code specialised here calls `fma` (as in NumLeanOpenCL)
  moreLeancArgs := #["-mfma", "-ffp-contract=off"]

-- NumLean main 0c393a97 (host fast paths: batched gemm by tiles, operands read through strides, strided ger);
-- required directly so that it overrides NumLeanOpenCL's pin (cf444e91)
require NumLean from git "git@github.com:scilean/NumLean.git" @ "0c393a97947734daae74506dd0dd6fcb00cbee32"

-- NumLeanOpenCL main fbd6aef (its own pin: NumLean main cf444e91)
require NumLeanOpenCL from git "git@github.com:scilean/NumLeanOpenCL.git" @ "fbd6aefae9abd8158422af843df61a522ba5c069"

/-! ## Optional native libraries

OpenBLAS (`-lopenblas`, no headers needed: the C backend declares its own prototypes) and cuBLAS (`CUDA_HOME`,
default `/usr/local/cuda`, with `include/cublas_v2.h`) are detected when the lakefile is read. Force with
`NUMLEANPERF_OPENBLAS=0|1`, `NUMLEANPERF_CUBLAS=0|1`. -/

unsafe def probeUnsafe (cmd : String) (args : Array String) : Bool :=
  match unsafeIO (do
    let out ← IO.Process.output { cmd, args }
    return out.exitCode == 0) with
  | .ok b => b
  | .error _ => false

@[implemented_by probeUnsafe] opaque probe (cmd : String) (args : Array String) : Bool

unsafe def envUnsafe (name : String) : Option String := unsafeBaseIO (IO.getEnv name)
@[implemented_by envUnsafe] opaque env? (name : String) : Option String

def force (name : String) (auto : Bool) : Bool :=
  match env? name with
  | some "0" => false
  | some "1" => true
  | _ => auto

unsafe def captureUnsafe (cmd : String) (args : Array String) : String :=
  match unsafeIO (do
    let out ← IO.Process.output { cmd, args }
    return out.stdout.trimAscii.toString) with
  | .ok s => s
  | .error _ => ""

@[implemented_by captureUnsafe] opaque capture (cmd : String) (args : Array String) : String

/-- Full path of the OpenBLAS shared library (Lean's bundled linker does not search the system directories). -/
def openblasPath : String :=
  capture "sh" #["-c", "ldconfig -p | grep 'libopenblas.so ' | head -1 | sed 's/.*=> //'"]

def hasOpenBLAS : Bool :=
  force "NUMLEANPERF_OPENBLAS" (openblasPath != "")

def cudaHome : String := (env? "CUDA_HOME").getD "/usr/local/cuda"

def hasCuBLAS : Bool :=
  force "NUMLEANPERF_CUBLAS" (probe "sh" #["-c", s!"test -f {cudaHome}/include/cublas_v2.h && ldconfig -p | grep -q libcublas.so || test -f {cudaHome}/lib64/libcublas.so"])

def cDefines : Array String :=
  (if hasOpenBLAS then #["-DHAVE_OPENBLAS"] else #[]) ++
  (if hasCuBLAS then #["-DHAVE_CUBLAS", "-I", s!"{cudaHome}/include"] else #[])

def blasLinkArgs : Array String :=
  (if hasOpenBLAS then #[openblasPath, s!"-Wl,-rpath,{(System.FilePath.mk openblasPath).parent.getD "/usr/lib"}"] else #[]) ++
  (if hasCuBLAS then #[s!"-L{cudaHome}/lib64", s!"-Wl,-rpath,{cudaHome}/lib64", "-lcublas", "-lcudart"] else #[])

def sanitizeObjectName (path : FilePath) : String :=
  path.toString.map fun c => if c.isAlphanum then c else '_'

def isCSource (path : FilePath) : Bool := path.extension == some "c"

/-- Every `.c` file under `NumLeanPerf/`: the naive C, the OpenBLAS and cuBLAS shims, FloatArray helpers.
Compiled `-O3 -march=native -ffp-contract=off`: the C is "the same program" as the Lean one, so no fused
multiply-add and no fast-math. -/
extern_lib leanffi pkg := do
  let srcJob ← inputDir (pkg.dir / "NumLeanPerf") true isCSource
  srcJob.bindM fun srcs => do
    let mut objJobs := #[]
    for src in srcs do
      let srcFileJob ← inputFile src true
      let objFile := pkg.buildDir / "c" / s!"{sanitizeObjectName src}.o"
      let lean ← getLeanInstall
      let objJob ← buildO objFile srcFileJob
        (#["-I", lean.includeDir.toString, "-I", pkg.dir.toString] ++ cDefines)
        #["-O3", "-march=native", "-ffp-contract=off", "-fPIC"]
      objJobs := objJobs.push objJob
    buildStaticLib (pkg.staticLibDir / nameToStaticLib "leanffi") objJobs

/-- Native libraries of the OpenCL backend and of NumLean, built in `.lake/packages`. -/
def depLinkArgs : Array String :=
  let opencl := (__dir__ / ".lake" / "packages" / "NumLeanOpenCL" / ".lake" / "build" / "lib").toString
  #[s!"-L{opencl}", "-lNumLeanOpenCLNative", s!"-Wl,-rpath,{opencl}"]

@[default_target]
lean_lib «NumLeanPerf» where
  globs := #[.andSubmodules `NumLeanPerf]

/-- The benchmark executable: `blasbench --list`, `blasbench run <kernel> <layout> <prec> <impl> <n> <samples> <min-ms>`. -/
lean_exe blasbench where
  root := `NumLeanPerf.Blas.Main
  moreLinkArgs := depLinkArgs ++ blasLinkArgs

/-- The host tiers only (no NumLean, no OpenCL): quick to build, for developing the Lean/C tiers. -/
lean_exe blasbenchHost where
  root := `NumLeanPerf.Blas.MainHost
  moreLinkArgs := blasLinkArgs
