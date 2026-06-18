import NumLeanPerf.Benchmark.Common
import NumLeanPerf.FloatArrayInnerProductRank2.Implementations

def floatArrayInnerProductRank2BenchmarkId := "float-array-inner-product-rank2"
def floatArrayInnerProductRank2BenchmarkName := "FloatArray inner product rank 2"
def floatArrayInnerProductRank2BenchmarkDescription :=
  "Dense inner product of two rank-2 FloatArray tensors. Sizes are the per-axis dimension n."

def innerProductRank2Implementations : List (BenchmarkImplementation (Nat → FloatArray → FloatArray → Float)) := [
  { id := "lean.floatArrayInnerProductRank2.direct", language := "lean", name := "Lean direct nested", sourceFile := "NumLeanPerf/FloatArrayInnerProductRank2/Implementations.lean", symbol := "floatArrayInnerProductRank2.direct", run := floatArrayInnerProductRank2.direct },
  { id := "lean.floatArrayInnerProductRank2.htuple_range", language := "lean", name := "Lean HTuple range", sourceFile := "NumLeanPerf/FloatArrayInnerProductRank2/Implementations.lean", symbol := "floatArrayInnerProductRank2.htuple_range", run := floatArrayInnerProductRank2.htuple_range },
  { id := "lean.floatArrayInnerProductRank2.for_all", language := "lean", name := "Lean for_all", sourceFile := "NumLeanPerf/FloatArrayInnerProductRank2/Implementations.lean", symbol := "floatArrayInnerProductRank2.for_all", run := floatArrayInnerProductRank2.for_all },
  { id := "lean.floatArrayInnerProductRank2.uint64_loop", language := "lean", name := "Lean UInt64 nested", sourceFile := "NumLeanPerf/FloatArrayInnerProductRank2/Implementations.lean", symbol := "floatArrayInnerProductRank2.uint64_loop", run := floatArrayInnerProductRank2.uint64_loop },
  { id := "lean.floatArrayInnerProductRank2.uint64_for_all", language := "lean", name := "Lean UInt64 for_all", sourceFile := "NumLeanPerf/FloatArrayInnerProductRank2/Implementations.lean", symbol := "floatArrayInnerProductRank2.uint64_for_all", run := floatArrayInnerProductRank2.uint64_for_all },
  { id := "c.floatArrayInnerProductRank2.loop", language := "c", name := "C loop", sourceFile := "NumLeanPerf/FloatArrayInnerProductRank2/float_array_inner_product_rank2.c", symbol := "lean_float_array_inner_product_rank2", run := floatArrayInnerProductRank2.c_loop }
]

def innerProductRank2Implementation? (name : String) : Option (Nat → FloatArray → FloatArray → Float) :=
  (innerProductRank2Implementations.find? (fun e => e.id == name)).map (·.run)

def main (args : List String) : IO UInt32 := do
  if args[0]? == some "--metadata" then
    IO.println (renderBenchmarkMetadata floatArrayInnerProductRank2BenchmarkId floatArrayInnerProductRank2BenchmarkName floatArrayInnerProductRank2BenchmarkDescription innerProductRank2Implementations [16, 32, 64, 128, 256] 2)
    return 0
  let some implName := args[0]? | IO.eprintln "usage: float-array-inner-product-rank2-bench <implementation> <n> <samples> <warmups> <batch-size>"; return 2
  let some n := parseNatArg? args 1 | IO.eprintln "invalid n"; return 2
  let some samples := parseNatArg? args 2 | IO.eprintln "invalid samples"; return 2
  let some warmups := parseNatArg? args 3 | IO.eprintln "invalid warmups"; return 2
  let some batchSize := parseNatArg? args 4 | IO.eprintln "invalid batch-size"; return 2
  let some impl := innerProductRank2Implementation? implName | IO.eprintln s!"unknown implementation: {implName}"; return 2
  let elems := n * n
  let poolSize := inputPoolSize samples warmups
  let xInputs := mkFloatArrayInputs poolSize elems
  let yInputs := mkFloatArrayInputs poolSize elems 1.0
  printTimingLines samples warmups batchSize (fun i =>
    let p := i % poolSize
    pure (impl n xInputs[p]! yInputs[p]!))
  return 0
