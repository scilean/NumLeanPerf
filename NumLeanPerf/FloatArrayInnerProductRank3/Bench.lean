import NumLeanPerf.Benchmark.Common
import NumLeanPerf.FloatArrayInnerProductRank3.Implementations

def floatArrayInnerProductRank3BenchmarkId := "float-array-inner-product-rank3"
def floatArrayInnerProductRank3BenchmarkName := "FloatArray inner product rank 3"
def floatArrayInnerProductRank3BenchmarkDescription :=
  "Dense inner product of two rank-3 FloatArray tensors. Sizes are the per-axis dimension n."

def innerProductRank3Implementations : List (BenchmarkImplementation (Nat → FloatArray → FloatArray → Float)) := [
  { id := "lean.floatArrayInnerProductRank3.direct", language := "lean", name := "Lean direct nested", sourceFile := "NumLeanPerf/FloatArrayInnerProductRank3/Implementations.lean", symbol := "floatArrayInnerProductRank3.direct", run := floatArrayInnerProductRank3.direct },
  { id := "lean.floatArrayInnerProductRank3.htuple_range", language := "lean", name := "Lean HTuple range", sourceFile := "NumLeanPerf/FloatArrayInnerProductRank3/Implementations.lean", symbol := "floatArrayInnerProductRank3.htuple_range", run := floatArrayInnerProductRank3.htuple_range },
  { id := "lean.floatArrayInnerProductRank3.for_all", language := "lean", name := "Lean for_all", sourceFile := "NumLeanPerf/FloatArrayInnerProductRank3/Implementations.lean", symbol := "floatArrayInnerProductRank3.for_all", run := floatArrayInnerProductRank3.for_all },
  { id := "lean.floatArrayInnerProductRank3.uint64_loop", language := "lean", name := "Lean UInt64 nested", sourceFile := "NumLeanPerf/FloatArrayInnerProductRank3/Implementations.lean", symbol := "floatArrayInnerProductRank3.uint64_loop", run := floatArrayInnerProductRank3.uint64_loop },
  { id := "lean.floatArrayInnerProductRank3.uint64_for_all", language := "lean", name := "Lean UInt64 for_all", sourceFile := "NumLeanPerf/FloatArrayInnerProductRank3/Implementations.lean", symbol := "floatArrayInnerProductRank3.uint64_for_all", run := floatArrayInnerProductRank3.uint64_for_all },
  { id := "c.floatArrayInnerProductRank3.loop", language := "c", name := "C loop", sourceFile := "NumLeanPerf/FloatArrayInnerProductRank3/float_array_inner_product_rank3.c", symbol := "lean_float_array_inner_product_rank3", run := floatArrayInnerProductRank3.c_loop }
]

def innerProductRank3Implementation? (name : String) : Option (Nat → FloatArray → FloatArray → Float) :=
  (innerProductRank3Implementations.find? (fun e => e.id == name)).map (·.run)

def main (args : List String) : IO UInt32 := do
  if args[0]? == some "--metadata" then
    IO.println (renderBenchmarkMetadata floatArrayInnerProductRank3BenchmarkId floatArrayInnerProductRank3BenchmarkName floatArrayInnerProductRank3BenchmarkDescription innerProductRank3Implementations [4, 8, 16, 32, 64] 3)
    return 0
  let some implName := args[0]? | IO.eprintln "usage: float-array-inner-product-rank3-bench <implementation> <n> <samples> <warmups> <batch-size>"; return 2
  let some n := parseNatArg? args 1 | IO.eprintln "invalid n"; return 2
  let some samples := parseNatArg? args 2 | IO.eprintln "invalid samples"; return 2
  let some warmups := parseNatArg? args 3 | IO.eprintln "invalid warmups"; return 2
  let some batchSize := parseNatArg? args 4 | IO.eprintln "invalid batch-size"; return 2
  let some impl := innerProductRank3Implementation? implName | IO.eprintln s!"unknown implementation: {implName}"; return 2
  let elems := n * n * n
  let poolSize := inputPoolSize samples warmups
  let xInputs := mkFloatArrayInputs poolSize elems
  let yInputs := mkFloatArrayInputs poolSize elems 1.0
  printTimingLines samples warmups batchSize (fun i =>
    let p := i % poolSize
    pure (impl n xInputs[p]! yInputs[p]!))
  return 0
