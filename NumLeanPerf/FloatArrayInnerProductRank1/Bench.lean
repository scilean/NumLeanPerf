import NumLeanPerf.Benchmark.Common
import NumLeanPerf.FloatArrayInnerProductRank1.Implementations

def floatArrayInnerProductRank1BenchmarkId := "float-array-inner-product-rank1"
def floatArrayInnerProductRank1BenchmarkName := "FloatArray inner product rank 1"
def floatArrayInnerProductRank1BenchmarkDescription :=
  "Dense inner product of two rank-1 FloatArray tensors. Sizes are the dimension n."

def innerProductRank1Implementations : List (BenchmarkImplementation (Nat → FloatArray → FloatArray → Float)) := [
  { id := "lean.floatArrayInnerProductRank1.direct", language := "lean", name := "Lean direct", sourceFile := "NumLeanPerf/FloatArrayInnerProductRank1/Implementations.lean", symbol := "floatArrayInnerProductRank1.direct", run := floatArrayInnerProductRank1.direct },
  { id := "lean.floatArrayInnerProductRank1.usize_range", language := "lean", name := "Lean usize range", sourceFile := "NumLeanPerf/FloatArrayInnerProductRank1/Implementations.lean", symbol := "floatArrayInnerProductRank1.usize_range", run := floatArrayInnerProductRank1.usize_range },
  { id := "lean.floatArrayInnerProductRank1.uint64_loop", language := "lean", name := "Lean UInt64 loop", sourceFile := "NumLeanPerf/FloatArrayInnerProductRank1/Implementations.lean", symbol := "floatArrayInnerProductRank1.uint64_loop", run := floatArrayInnerProductRank1.uint64_loop },
  { id := "lean.floatArrayInnerProductRank1.for_all", language := "lean", name := "Lean for_all", sourceFile := "NumLeanPerf/FloatArrayInnerProductRank1/Implementations.lean", symbol := "floatArrayInnerProductRank1.for_all", run := floatArrayInnerProductRank1.for_all },
  { id := "lean.floatArrayInnerProductRank1.uint64_for_all", language := "lean", name := "Lean UInt64 for_all", sourceFile := "NumLeanPerf/FloatArrayInnerProductRank1/Implementations.lean", symbol := "floatArrayInnerProductRank1.uint64_for_all", run := floatArrayInnerProductRank1.uint64_for_all },
  { id := "c.floatArrayInnerProductRank1.loop", language := "c", name := "C loop", sourceFile := "NumLeanPerf/FloatArrayInnerProductRank1/float_array_inner_product_rank1.c", symbol := "lean_float_array_inner_product_rank1", run := floatArrayInnerProductRank1.c_loop }
]

def innerProductRank1Implementation? (name : String) : Option (Nat → FloatArray → FloatArray → Float) :=
  (innerProductRank1Implementations.find? (fun e => e.id == name)).map (·.run)

def main (args : List String) : IO UInt32 := do
  if args[0]? == some "--metadata" then
    IO.println (renderBenchmarkMetadata floatArrayInnerProductRank1BenchmarkId floatArrayInnerProductRank1BenchmarkName floatArrayInnerProductRank1BenchmarkDescription innerProductRank1Implementations)
    return 0
  let some implName := args[0]? | IO.eprintln "usage: float-array-inner-product-rank1-bench <implementation> <n> <samples> <warmups> <batch-size>"; return 2
  let some n := parseNatArg? args 1 | IO.eprintln "invalid n"; return 2
  let some samples := parseNatArg? args 2 | IO.eprintln "invalid samples"; return 2
  let some warmups := parseNatArg? args 3 | IO.eprintln "invalid warmups"; return 2
  let some batchSize := parseNatArg? args 4 | IO.eprintln "invalid batch-size"; return 2
  let some impl := innerProductRank1Implementation? implName | IO.eprintln s!"unknown implementation: {implName}"; return 2
  let poolSize := inputPoolSize samples warmups
  let xInputs := mkFloatArrayInputs poolSize n
  let yInputs := mkFloatArrayInputs poolSize n 1.0
  printTimingLines samples warmups batchSize (fun i =>
    let p := i % poolSize
    pure (impl n xInputs[p]! yInputs[p]!))
  return 0
