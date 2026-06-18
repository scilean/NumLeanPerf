import NumLeanPerf.Benchmark.Common
import NumLeanPerf.FloatArrayStatsRank1.Implementations

def floatArrayStatsRank1BenchmarkId := "float-array-stats-rank1"
def floatArrayStatsRank1BenchmarkName := "FloatArray stats rank 1"
def floatArrayStatsRank1BenchmarkDescription :=
  "Computes sum, squared norm, maximum, and minimum for a rank-1 FloatArray tensor. Sizes are the dimension n."

def statsRank1Implementations : List (BenchmarkImplementation (Nat → FloatArray → Float)) := [
  { id := "lean.floatArrayStatsRank1.direct", language := "lean", name := "Lean direct", sourceFile := "NumLeanPerf/FloatArrayStatsRank1/Implementations.lean", symbol := "floatArrayStatsRank1.direct", run := floatArrayStatsRank1.direct },
  { id := "lean.floatArrayStatsRank1.usize_range", language := "lean", name := "Lean usize range", sourceFile := "NumLeanPerf/FloatArrayStatsRank1/Implementations.lean", symbol := "floatArrayStatsRank1.usize_range", run := floatArrayStatsRank1.usize_range },
  { id := "lean.floatArrayStatsRank1.uint64_loop", language := "lean", name := "Lean UInt64 loop", sourceFile := "NumLeanPerf/FloatArrayStatsRank1/Implementations.lean", symbol := "floatArrayStatsRank1.uint64_loop", run := floatArrayStatsRank1.uint64_loop },
  { id := "lean.floatArrayStatsRank1.for_all", language := "lean", name := "Lean for_all", sourceFile := "NumLeanPerf/FloatArrayStatsRank1/Implementations.lean", symbol := "floatArrayStatsRank1.for_all", run := floatArrayStatsRank1.for_all },
  { id := "lean.floatArrayStatsRank1.uint64_for_all", language := "lean", name := "Lean UInt64 for_all", sourceFile := "NumLeanPerf/FloatArrayStatsRank1/Implementations.lean", symbol := "floatArrayStatsRank1.uint64_for_all", run := floatArrayStatsRank1.uint64_for_all },
  { id := "c.floatArrayStatsRank1.loop", language := "c", name := "C loop", sourceFile := "NumLeanPerf/FloatArrayStatsRank1/float_array_stats_rank1.c", symbol := "lean_float_array_stats_rank1", run := floatArrayStatsRank1.c_loop }
]

def statsRank1Implementation? (name : String) : Option (Nat → FloatArray → Float) :=
  (statsRank1Implementations.find? (fun e => e.id == name)).map (·.run)

def main (args : List String) : IO UInt32 := do
  if args[0]? == some "--metadata" then
    IO.println (renderBenchmarkMetadata floatArrayStatsRank1BenchmarkId floatArrayStatsRank1BenchmarkName floatArrayStatsRank1BenchmarkDescription statsRank1Implementations)
    return 0
  let some implName := args[0]? | IO.eprintln "usage: float-array-stats-rank1-bench <implementation> <n> <samples> <warmups> <batch-size>"; return 2
  let some n := parseNatArg? args 1 | IO.eprintln "invalid n"; return 2
  let some samples := parseNatArg? args 2 | IO.eprintln "invalid samples"; return 2
  let some warmups := parseNatArg? args 3 | IO.eprintln "invalid warmups"; return 2
  let some batchSize := parseNatArg? args 4 | IO.eprintln "invalid batch-size"; return 2
  let some impl := statsRank1Implementation? implName | IO.eprintln s!"unknown implementation: {implName}"; return 2
  let poolSize := inputPoolSize samples warmups
  let inputs := mkFloatArrayInputs poolSize n
  printTimingLines samples warmups batchSize (fun i => pure (impl n inputs[i % poolSize]!))
  return 0
