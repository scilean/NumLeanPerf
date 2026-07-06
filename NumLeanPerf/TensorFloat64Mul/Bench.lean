import NumLeanPerf.Benchmark.Common
import NumLeanPerf.TensorBasicOps.Implementations

open tensorFloat64Basic

def tensorFloat64MulBenchmarkId := "tensor-float64-mul"
def tensorFloat64MulBenchmarkName := "Tensor Float64 mul"
def tensorFloat64MulBenchmarkDescription :=
  "Elementwise multiply two Tensor Float64 (Fin n) values via TensorRingOps.tensorMul."

def tensorFloat64MulImplementations : List (BenchmarkImplementation ({n : Nat} → Tensor64 n → Tensor64 n → Tensor64 n)) := [
  { id := "lean.tensorFloat64.mul.standard"
    language := "lean"
    name := "Lean TensorRingOps tensorMul"
    sourceFile := "NumLeanPerf/TensorBasicOps/Implementations.lean"
    symbol := "mul.standard"
    run := mul.standard },
  { id := "lean.tensorFloat64.mul.loop"
    language := "lean"
    name := "Lean Tensor.ofFn loop"
    sourceFile := "NumLeanPerf/TensorBasicOps/Implementations.lean"
    symbol := "mul.loop"
    run := mul.loop },
  { id := "c.tensorFloat64.mul.loop"
    language := "c"
    name := "C loop"
    sourceFile := "NumLeanPerf/TensorBasicOps/tensor_float64_basic.c"
    symbol := "lean_tensor_float64_mul"
    run := mul.c_loop }
]

def tensorFloat64MulImplementation? (name : String) : Option ({n : Nat} → Tensor64 n → Tensor64 n → Tensor64 n) :=
  (tensorFloat64MulImplementations.find? (fun e => e.id == name)).map (·.run)

def main (args : List String) : IO UInt32 := do
  if args[0]? == some "--metadata" then
    IO.println (renderBenchmarkMetadata tensorFloat64MulBenchmarkId tensorFloat64MulBenchmarkName
      tensorFloat64MulBenchmarkDescription tensorFloat64MulImplementations
      [1000, 10000, 100000, 1000000] (tags := ["tensor_basic_ops"]))
    return 0
  let some implName := args[0]?
    | IO.eprintln "usage: tensor-float64-mul-bench <implementation> <array-size> <samples> <warmups> <batch-size>"; return 2
  let some n := parseNatArg? args 1
    | IO.eprintln "invalid array-size"; return 2
  let some samples := parseNatArg? args 2
    | IO.eprintln "invalid samples"; return 2
  let some warmups := parseNatArg? args 3
    | IO.eprintln "invalid warmups"; return 2
  let some batchSize := parseNatArg? args 4
    | IO.eprintln "invalid batch-size"; return 2
  let some impl := tensorFloat64MulImplementation? implName
    | IO.eprintln s!"unknown implementation: {implName}"; return 2

  let poolSize := inputPoolSize samples warmups
  let xsInputs := mkVectorInputs poolSize n
  let ysInputs := mkVectorInputs poolSize n 1.0
  printTimingLines samples warmups batchSize (fun i =>
    let p := i % poolSize
    pure (fingerprintVector (impl xsInputs[p]! ysInputs[p]!)))
  return 0
