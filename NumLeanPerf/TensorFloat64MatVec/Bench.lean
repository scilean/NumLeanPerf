import NumLeanPerf.Benchmark.Common
import NumLeanPerf.TensorBasicOps.Implementations

open tensorFloat64Basic

def tensorFloat64MatVecBenchmarkId := "tensor-float64-mat-vec"
def tensorFloat64MatVecBenchmarkName := "Tensor Float64 mat-vec"
def tensorFloat64MatVecBenchmarkDescription :=
  "Matrix-vector product A *ᵥ x for A : Tensor Float64 (Fin n × Fin n) and x : Tensor Float64 (Fin n). Sizes are matrix dimensions n."

def tensorFloat64MatVecImplementations : List (BenchmarkImplementation ({n : Nat} → Matrix64 n → Tensor64 n → Tensor64 n)) := [
  { id := "lean.tensorFloat64.matVec.standard"
    language := "lean"
    name := "Lean standard *ᵥ"
    sourceFile := "NumLeanPerf/TensorBasicOps/Implementations.lean"
    symbol := "matVec.standard"
    run := matVec.standard },
  { id := "lean.tensorFloat64.matVec.loop"
    language := "lean"
    name := "Lean Tensor.ofFn loop"
    sourceFile := "NumLeanPerf/TensorBasicOps/Implementations.lean"
    symbol := "matVec.loop"
    run := matVec.loop },
  { id := "c.tensorFloat64.matVec.loop"
    language := "c"
    name := "C loop"
    sourceFile := "NumLeanPerf/TensorBasicOps/tensor_float64_basic.c"
    symbol := "lean_tensor_float64_matvec"
    run := matVec.c_loop }
]

def tensorFloat64MatVecImplementation? (name : String) : Option ({n : Nat} → Matrix64 n → Tensor64 n → Tensor64 n) :=
  (tensorFloat64MatVecImplementations.find? (fun e => e.id == name)).map (·.run)

def main (args : List String) : IO UInt32 := do
  if args[0]? == some "--metadata" then
    IO.println (renderBenchmarkMetadata tensorFloat64MatVecBenchmarkId tensorFloat64MatVecBenchmarkName
      tensorFloat64MatVecBenchmarkDescription tensorFloat64MatVecImplementations
      [64, 128, 256, 512, 1024, 2048] 2 (tags := ["tensor_basic_ops"]))
    return 0
  let some implName := args[0]?
    | IO.eprintln "usage: tensor-float64-mat-vec-bench <implementation> <matrix-dimension> <samples> <warmups> <batch-size>"; return 2
  let some n := parseNatArg? args 1
    | IO.eprintln "invalid matrix-dimension"; return 2
  let some samples := parseNatArg? args 2
    | IO.eprintln "invalid samples"; return 2
  let some warmups := parseNatArg? args 3
    | IO.eprintln "invalid warmups"; return 2
  let some batchSize := parseNatArg? args 4
    | IO.eprintln "invalid batch-size"; return 2
  let some impl := tensorFloat64MatVecImplementation? implName
    | IO.eprintln s!"unknown implementation: {implName}"; return 2

  let poolSize := inputPoolSize samples warmups
  let aInputs := mkMatrixInputs poolSize n
  let xInputs := mkVectorInputs poolSize n 1.0
  printTimingLines samples warmups batchSize (fun i =>
    let p := i % poolSize
    pure (fingerprintVector (impl aInputs[p]! xInputs[p]!)))
  return 0
