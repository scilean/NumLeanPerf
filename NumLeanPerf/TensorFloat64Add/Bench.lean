import NumLeanPerf.Benchmark.Common
import NumLeanPerf.TensorBasicOps.Implementations

open tensorFloat64Basic

def tensorFloat64AddBenchmarkId := "tensor-float64-add"
def tensorFloat64AddBenchmarkName := "Tensor Float64 add"
def tensorFloat64AddBenchmarkDescription :=
  "Elementwise add two Tensor Float64 (Fin n) values."

def tensorFloat64AddImplementations : List (BenchmarkImplementation ({n : Nat} → Tensor64 n → Tensor64 n → Tensor64 n)) := [
  { id := "lean.tensorFloat64.add.standard"
    language := "lean"
    name := "Lean standard +"
    sourceFile := "NumLeanPerf/TensorBasicOps/Implementations.lean"
    symbol := "add.standard"
    run := add.standard },
  { id := "lean.tensorFloat64.add.loop"
    language := "lean"
    name := "Lean Tensor.ofFn loop"
    sourceFile := "NumLeanPerf/TensorBasicOps/Implementations.lean"
    symbol := "add.loop"
    run := add.loop },
  { id := "c.tensorFloat64.add.loop"
    language := "c"
    name := "C loop"
    sourceFile := "NumLeanPerf/TensorBasicOps/tensor_float64_basic.c"
    symbol := "lean_tensor_float64_add"
    run := add.c_loop }
]

def tensorFloat64AddImplementation? (name : String) : Option ({n : Nat} → Tensor64 n → Tensor64 n → Tensor64 n) :=
  (tensorFloat64AddImplementations.find? (fun e => e.id == name)).map (·.run)

def main (args : List String) : IO UInt32 := do
  if args[0]? == some "--metadata" then
    IO.println (renderBenchmarkMetadata tensorFloat64AddBenchmarkId tensorFloat64AddBenchmarkName
      tensorFloat64AddBenchmarkDescription tensorFloat64AddImplementations
      [1000, 10000, 100000, 1000000] (tags := ["tensor_basic_ops"]))
    return 0
  let some implName := args[0]?
    | IO.eprintln "usage: tensor-float64-add-bench <implementation> <array-size> <samples> <warmups> <batch-size>"; return 2
  let some n := parseNatArg? args 1
    | IO.eprintln "invalid array-size"; return 2
  let some samples := parseNatArg? args 2
    | IO.eprintln "invalid samples"; return 2
  let some warmups := parseNatArg? args 3
    | IO.eprintln "invalid warmups"; return 2
  let some batchSize := parseNatArg? args 4
    | IO.eprintln "invalid batch-size"; return 2
  let some impl := tensorFloat64AddImplementation? implName
    | IO.eprintln s!"unknown implementation: {implName}"; return 2

  let poolSize := inputPoolSize samples warmups
  let xsInputs := mkVectorInputs poolSize n
  let ysInputs := mkVectorInputs poolSize n 1.0
  printTimingLines samples warmups batchSize (fun i =>
    let p := i % poolSize
    pure (fingerprintVector (impl xsInputs[p]! ysInputs[p]!)))
  return 0
