import NumLeanPerf.Benchmark.Common
import NumLeanPerf.FloatArrayStatsRank3.Implementations

def floatArrayStatsRank3BenchmarkId := "float-array-stats-rank3"
def floatArrayStatsRank3BenchmarkName := "FloatArray stats rank 3"
def floatArrayStatsRank3BenchmarkDescription :=
  "Computes sum, squared norm, maximum, and minimum for a rank-3 FloatArray tensor. Sizes are the per-axis dimension n."

def statsRank3Implementations : List (BenchmarkImplementation (Nat → FloatArray → Float)) := [
  { id := "lean.floatArrayStatsRank3.direct", language := "lean", name := "Lean direct nested", sourceFile := "NumLeanPerf/FloatArrayStatsRank3/Implementations.lean", symbol := "floatArrayStatsRank3.direct", run := floatArrayStatsRank3.direct },
  { id := "lean.floatArrayStatsRank3.htuple_range", language := "lean", name := "Lean HTuple range", sourceFile := "NumLeanPerf/FloatArrayStatsRank3/Implementations.lean", symbol := "floatArrayStatsRank3.htuple_range", run := floatArrayStatsRank3.htuple_range },
  { id := "lean.floatArrayStatsRank3.for_all", language := "lean", name := "Lean for_all", sourceFile := "NumLeanPerf/FloatArrayStatsRank3/Implementations.lean", symbol := "floatArrayStatsRank3.for_all", run := floatArrayStatsRank3.for_all },
  { id := "lean.floatArrayStatsRank3.uint64_loop", language := "lean", name := "Lean UInt64 nested", sourceFile := "NumLeanPerf/FloatArrayStatsRank3/Implementations.lean", symbol := "floatArrayStatsRank3.uint64_loop", run := floatArrayStatsRank3.uint64_loop },
  { id := "lean.floatArrayStatsRank3.uint64_for_all", language := "lean", name := "Lean UInt64 for_all", sourceFile := "NumLeanPerf/FloatArrayStatsRank3/Implementations.lean", symbol := "floatArrayStatsRank3.uint64_for_all", run := floatArrayStatsRank3.uint64_for_all },
  { id := "c.floatArrayStatsRank3.loop", language := "c", name := "C loop", sourceFile := "NumLeanPerf/FloatArrayStatsRank3/float_array_stats_rank3.c", symbol := "lean_float_array_stats_rank3", run := floatArrayStatsRank3.c_loop }
]

def statsRank3Implementation? (name : String) : Option (Nat → FloatArray → Float) :=
  (statsRank3Implementations.find? (fun e => e.id == name)).map (·.run)

def main (args : List String) : IO UInt32 := do
  if args[0]? == some "--metadata" then
    IO.println (renderBenchmarkMetadata floatArrayStatsRank3BenchmarkId floatArrayStatsRank3BenchmarkName floatArrayStatsRank3BenchmarkDescription statsRank3Implementations [4, 8, 16, 32, 64] 3)
    return 0
  let some implName := args[0]? | IO.eprintln "usage: float-array-stats-rank3-bench <implementation> <n> <samples> <warmups> <batch-size>"; return 2
  let some n := parseNatArg? args 1 | IO.eprintln "invalid n"; return 2
  let some samples := parseNatArg? args 2 | IO.eprintln "invalid samples"; return 2
  let some warmups := parseNatArg? args 3 | IO.eprintln "invalid warmups"; return 2
  let some batchSize := parseNatArg? args 4 | IO.eprintln "invalid batch-size"; return 2
  let some impl := statsRank3Implementation? implName | IO.eprintln s!"unknown implementation: {implName}"; return 2
  let elems := n * n * n
  let poolSize := inputPoolSize samples warmups
  let inputs := mkFloatArrayInputs poolSize elems
  printTimingLines samples warmups batchSize (fun i => pure (impl n inputs[i % poolSize]!))
  return 0
