import NumLeanPerf.Benchmark.Common
import NumLeanPerf.FloatArrayStatsRank4.Implementations

def floatArrayStatsRank4BenchmarkId := "float-array-stats-rank4"
def floatArrayStatsRank4BenchmarkName := "FloatArray stats rank 4"
def floatArrayStatsRank4BenchmarkDescription :=
  "Computes sum, squared norm, maximum, and minimum for a rank-4 FloatArray tensor. Sizes are the per-axis dimension n."

def statsRank4Implementations : List (BenchmarkImplementation (Nat → FloatArray → Float)) := [
  { id := "lean.floatArrayStatsRank4.direct", language := "lean", name := "Lean direct nested", sourceFile := "NumLeanPerf/FloatArrayStatsRank4/Implementations.lean", symbol := "floatArrayStatsRank4.direct", run := floatArrayStatsRank4.direct },
  { id := "lean.floatArrayStatsRank4.htuple_range", language := "lean", name := "Lean HTuple range", sourceFile := "NumLeanPerf/FloatArrayStatsRank4/Implementations.lean", symbol := "floatArrayStatsRank4.htuple_range", run := floatArrayStatsRank4.htuple_range },
  { id := "lean.floatArrayStatsRank4.for_all", language := "lean", name := "Lean for_all", sourceFile := "NumLeanPerf/FloatArrayStatsRank4/Implementations.lean", symbol := "floatArrayStatsRank4.for_all", run := floatArrayStatsRank4.for_all },
  { id := "lean.floatArrayStatsRank4.uint64_loop", language := "lean", name := "Lean UInt64 nested", sourceFile := "NumLeanPerf/FloatArrayStatsRank4/Implementations.lean", symbol := "floatArrayStatsRank4.uint64_loop", run := floatArrayStatsRank4.uint64_loop },
  { id := "lean.floatArrayStatsRank4.uint64_for_all", language := "lean", name := "Lean UInt64 for_all", sourceFile := "NumLeanPerf/FloatArrayStatsRank4/Implementations.lean", symbol := "floatArrayStatsRank4.uint64_for_all", run := floatArrayStatsRank4.uint64_for_all },
  { id := "c.floatArrayStatsRank4.loop", language := "c", name := "C loop", sourceFile := "NumLeanPerf/FloatArrayStatsRank4/float_array_stats_rank4.c", symbol := "lean_float_array_stats_rank4", run := floatArrayStatsRank4.c_loop }
]

def statsRank4Implementation? (name : String) : Option (Nat → FloatArray → Float) :=
  (statsRank4Implementations.find? (fun e => e.id == name)).map (·.run)

def main (args : List String) : IO UInt32 := do
  if args[0]? == some "--metadata" then
    IO.println (renderBenchmarkMetadata floatArrayStatsRank4BenchmarkId floatArrayStatsRank4BenchmarkName floatArrayStatsRank4BenchmarkDescription statsRank4Implementations [4, 8, 16, 24, 32] 4)
    return 0
  let some implName := args[0]? | IO.eprintln "usage: float-array-stats-rank4-bench <implementation> <n> <samples> <warmups> <batch-size>"; return 2
  let some n := parseNatArg? args 1 | IO.eprintln "invalid n"; return 2
  let some samples := parseNatArg? args 2 | IO.eprintln "invalid samples"; return 2
  let some warmups := parseNatArg? args 3 | IO.eprintln "invalid warmups"; return 2
  let some batchSize := parseNatArg? args 4 | IO.eprintln "invalid batch-size"; return 2
  let some impl := statsRank4Implementation? implName | IO.eprintln s!"unknown implementation: {implName}"; return 2
  let elems := n * n * n * n
  let poolSize := inputPoolSize samples warmups
  let inputs := mkFloatArrayInputs poolSize elems
  printTimingLines samples warmups batchSize (fun i => pure (impl n inputs[i % poolSize]!))
  return 0
