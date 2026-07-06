import NumLeanPerf.Benchmark.Common
import NumLeanPerf.TensorBasicOps.Implementations

open tensorFloat64Basic

def tensorFloat64DotBenchmarkId := "tensor-float64-dot"
def tensorFloat64DotBenchmarkName := "Tensor Float64 dot"
def tensorFloat64DotBenchmarkDescription :=
  "Dot product of two Tensor Float64 (Fin n) values."

def tensorFloat64DotImplementations : List (BenchmarkImplementation ({n : Nat} → Tensor64 n → Tensor64 n → Float)) := [
  { id := "lean.tensorFloat64.dot.standard"
    language := "lean"
    name := "Lean standard dot"
    sourceFile := "NumLeanPerf/TensorBasicOps/Implementations.lean"
    symbol := "dot.standard"
    run := dot.standard },
  { id := "lean.tensorFloat64.dot.loop"
    language := "lean"
    name := "Lean direct loop"
    sourceFile := "NumLeanPerf/TensorBasicOps/Implementations.lean"
    symbol := "dot.loop"
    run := dot.loop },
  { id := "c.tensorFloat64.dot.loop"
    language := "c"
    name := "C loop"
    sourceFile := "NumLeanPerf/TensorBasicOps/tensor_float64_basic.c"
    symbol := "lean_tensor_float64_dot"
    run := dot.c_loop }
]

def tensorFloat64DotImplementation? (name : String) : Option ({n : Nat} → Tensor64 n → Tensor64 n → Float) :=
  (tensorFloat64DotImplementations.find? (fun e => e.id == name)).map (·.run)

def main (args : List String) : IO UInt32 := do
  if args[0]? == some "--metadata" then
    IO.println (renderBenchmarkMetadata tensorFloat64DotBenchmarkId tensorFloat64DotBenchmarkName
      tensorFloat64DotBenchmarkDescription tensorFloat64DotImplementations
      [1000, 10000, 100000, 1000000] (tags := ["tensor_basic_ops"]))
    return 0
  let some implName := args[0]?
    | IO.eprintln "usage: tensor-float64-dot-bench <implementation> <array-size> <samples> <warmups> <batch-size>"; return 2
  let some n := parseNatArg? args 1
    | IO.eprintln "invalid array-size"; return 2
  let some samples := parseNatArg? args 2
    | IO.eprintln "invalid samples"; return 2
  let some warmups := parseNatArg? args 3
    | IO.eprintln "invalid warmups"; return 2
  let some batchSize := parseNatArg? args 4
    | IO.eprintln "invalid batch-size"; return 2
  let some impl := tensorFloat64DotImplementation? implName
    | IO.eprintln s!"unknown implementation: {implName}"; return 2

  let poolSize := inputPoolSize samples warmups
  let xsInputs := mkVectorInputs poolSize n
  let ysInputs := mkVectorInputs poolSize n 1.0
  printTimingLines samples warmups batchSize (fun i =>
    let p := i % poolSize
    pure (impl xsInputs[p]! ysInputs[p]!))
  return 0
