import NumLeanPerf.Benchmark.Common
import NumLeanPerf.FloatArrayInnerProductRank4.Implementations

def floatArrayInnerProductRank4BenchmarkId := "float-array-inner-product-rank4"
def floatArrayInnerProductRank4BenchmarkName := "FloatArray inner product rank 4"
def floatArrayInnerProductRank4BenchmarkDescription :=
  "Dense inner product of two rank-4 FloatArray tensors. Sizes are the per-axis dimension n."

def innerProductRank4Implementations : List (BenchmarkImplementation (Nat → FloatArray → FloatArray → Float)) := [
  { id := "lean.floatArrayInnerProductRank4.direct", language := "lean", name := "Lean direct nested", sourceFile := "NumLeanPerf/FloatArrayInnerProductRank4/Implementations.lean", symbol := "floatArrayInnerProductRank4.direct", run := floatArrayInnerProductRank4.direct },
  { id := "lean.floatArrayInnerProductRank4.htuple_range", language := "lean", name := "Lean HTuple range", sourceFile := "NumLeanPerf/FloatArrayInnerProductRank4/Implementations.lean", symbol := "floatArrayInnerProductRank4.htuple_range", run := floatArrayInnerProductRank4.htuple_range },
  { id := "lean.floatArrayInnerProductRank4.for_all", language := "lean", name := "Lean for_all", sourceFile := "NumLeanPerf/FloatArrayInnerProductRank4/Implementations.lean", symbol := "floatArrayInnerProductRank4.for_all", run := floatArrayInnerProductRank4.for_all },
  { id := "lean.floatArrayInnerProductRank4.uint64_loop", language := "lean", name := "Lean UInt64 nested", sourceFile := "NumLeanPerf/FloatArrayInnerProductRank4/Implementations.lean", symbol := "floatArrayInnerProductRank4.uint64_loop", run := floatArrayInnerProductRank4.uint64_loop },
  { id := "lean.floatArrayInnerProductRank4.uint64_for_all", language := "lean", name := "Lean UInt64 for_all", sourceFile := "NumLeanPerf/FloatArrayInnerProductRank4/Implementations.lean", symbol := "floatArrayInnerProductRank4.uint64_for_all", run := floatArrayInnerProductRank4.uint64_for_all },
  { id := "c.floatArrayInnerProductRank4.loop", language := "c", name := "C loop", sourceFile := "NumLeanPerf/FloatArrayInnerProductRank4/float_array_inner_product_rank4.c", symbol := "lean_float_array_inner_product_rank4", run := floatArrayInnerProductRank4.c_loop }
]

def innerProductRank4Implementation? (name : String) : Option (Nat → FloatArray → FloatArray → Float) :=
  (innerProductRank4Implementations.find? (fun e => e.id == name)).map (·.run)

def main (args : List String) : IO UInt32 := do
  if args[0]? == some "--metadata" then
    IO.println (renderBenchmarkMetadata floatArrayInnerProductRank4BenchmarkId floatArrayInnerProductRank4BenchmarkName floatArrayInnerProductRank4BenchmarkDescription innerProductRank4Implementations [4, 8, 16, 24, 32] 4)
    return 0
  let some implName := args[0]? | IO.eprintln "usage: float-array-inner-product-rank4-bench <implementation> <n> <samples> <warmups> <batch-size>"; return 2
  let some n := parseNatArg? args 1 | IO.eprintln "invalid n"; return 2
  let some samples := parseNatArg? args 2 | IO.eprintln "invalid samples"; return 2
  let some warmups := parseNatArg? args 3 | IO.eprintln "invalid warmups"; return 2
  let some batchSize := parseNatArg? args 4 | IO.eprintln "invalid batch-size"; return 2
  let some impl := innerProductRank4Implementation? implName | IO.eprintln s!"unknown implementation: {implName}"; return 2
  let elems := n * n * n * n
  let poolSize := inputPoolSize samples warmups
  let xInputs := mkFloatArrayInputs poolSize elems
  let yInputs := mkFloatArrayInputs poolSize elems 1.0
  printTimingLines samples warmups batchSize (fun i =>
    let p := i % poolSize
    pure (impl n xInputs[p]! yInputs[p]!))
  return 0
