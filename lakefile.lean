import Lake
open Lake DSL System

package «NumLeanPerf» where
  version := v!"0.1.0"
  moreLeancArgs := #["-march=native"]

require "lecopivo" / NumLean from git "https://github.com/lecopivo/NumLean"

lean_lib «NumLeanPerf»

def sanitizeObjectName (path : FilePath) : String :=
  path.toString.map fun c =>
    if c.isAlphanum then c else '_'

def isCSource (path : FilePath) : Bool :=
  path.extension == some "c"

extern_lib leanffi pkg := do
  let srcJob ← inputDir (pkg.dir / "NumLeanPerf") true isCSource
  srcJob.bindM fun srcs => do
    let mut objJobs := #[]
    for src in srcs do
      let srcFileJob ← inputFile src true
      let objFile := pkg.buildDir / "c" / s!"{sanitizeObjectName src}.o"
      let lean ← getLeanInstall
      let objJob ← buildO objFile srcFileJob
        #["-I", lean.includeDir.toString, "-I", pkg.dir.toString]
        #["-O3", "-march=native"]
      objJobs := objJobs.push objJob
    buildStaticLib (pkg.staticLibDir / nameToStaticLib "leanffi") objJobs

lean_exe «numleanperf» where
  root := `Main

lean_exe «float-array-sum-bench» where
  root := `NumLeanPerf.FloatArraySum.Bench

lean_exe «float-array-add-bench» where
  root := `NumLeanPerf.FloatArrayAdd.Bench

lean_exe «float-array-axpy-bench» where
  root := `NumLeanPerf.FloatArrayAxpy.Bench

lean_exe «float-array-dot-bench» where
  root := `NumLeanPerf.FloatArrayDot.Bench

lean_exe «float-array-swap-bench» where
  root := `NumLeanPerf.FloatArraySwap.Bench

lean_exe «float-array-nrm2-bench» where
  root := `NumLeanPerf.FloatArrayNrm2.Bench

lean_exe «float-array-gemv-bench» where
  root := `NumLeanPerf.FloatArrayGemv.Bench

lean_exe «float-array-ger-bench» where
  root := `NumLeanPerf.FloatArrayGer.Bench

lean_exe «float-array-gemm-bench» where
  root := `NumLeanPerf.FloatArrayGemm.Bench

lean_exe «float-array-sin-bench» where
  root := `NumLeanPerf.FloatArraySin.Bench

lean_exe «float-array-inner-product-rank1-bench» where
  root := `NumLeanPerf.FloatArrayInnerProductRank1.Bench

lean_exe «float-array-inner-product-rank2-bench» where
  root := `NumLeanPerf.FloatArrayInnerProductRank2.Bench

lean_exe «float-array-inner-product-rank3-bench» where
  root := `NumLeanPerf.FloatArrayInnerProductRank3.Bench

lean_exe «float-array-inner-product-rank4-bench» where
  root := `NumLeanPerf.FloatArrayInnerProductRank4.Bench

lean_exe «float-array-stats-rank1-bench» where
  root := `NumLeanPerf.FloatArrayStatsRank1.Bench

lean_exe «float-array-stats-rank2-bench» where
  root := `NumLeanPerf.FloatArrayStatsRank2.Bench

lean_exe «float-array-stats-rank3-bench» where
  root := `NumLeanPerf.FloatArrayStatsRank3.Bench

lean_exe «float-array-stats-rank4-bench» where
  root := `NumLeanPerf.FloatArrayStatsRank4.Bench

lean_exe «tensor-float64-add-bench» where
  root := `NumLeanPerf.TensorFloat64Add.Bench

lean_exe «tensor-float64-sub-bench» where
  root := `NumLeanPerf.TensorFloat64Sub.Bench

lean_exe «tensor-float64-mul-bench» where
  root := `NumLeanPerf.TensorFloat64Mul.Bench

lean_exe «tensor-float64-dot-bench» where
  root := `NumLeanPerf.TensorFloat64Dot.Bench

lean_exe «tensor-float64-mat-vec-bench» where
  root := `NumLeanPerf.TensorFloat64MatVec.Bench
