import NumLeanPerf.Benchmark.Common
import NumLeanPerf.FloatArrayStatsRank2.Implementations

def floatArrayStatsRank2BenchmarkId := "float-array-stats-rank2"
def floatArrayStatsRank2BenchmarkName := "FloatArray stats rank 2"
def floatArrayStatsRank2BenchmarkDescription :=
  "Computes sum, squared norm, maximum, and minimum for a rank-2 FloatArray tensor. Sizes are the per-axis dimension n."

def statsRank2Implementations : List (BenchmarkImplementation (Nat → FloatArray → Float)) := [
  { id := "lean.floatArrayStatsRank2.direct", language := "lean", name := "Lean direct nested", sourceFile := "NumLeanPerf/FloatArrayStatsRank2/Implementations.lean", symbol := "floatArrayStatsRank2.direct", run := floatArrayStatsRank2.direct },
  { id := "lean.floatArrayStatsRank2.htuple_range", language := "lean", name := "Lean HTuple range", sourceFile := "NumLeanPerf/FloatArrayStatsRank2/Implementations.lean", symbol := "floatArrayStatsRank2.htuple_range", run := floatArrayStatsRank2.htuple_range },
  { id := "lean.floatArrayStatsRank2.for_all", language := "lean", name := "Lean for_all", sourceFile := "NumLeanPerf/FloatArrayStatsRank2/Implementations.lean", symbol := "floatArrayStatsRank2.for_all", run := floatArrayStatsRank2.for_all },
  { id := "lean.floatArrayStatsRank2.uint64_loop", language := "lean", name := "Lean UInt64 nested", sourceFile := "NumLeanPerf/FloatArrayStatsRank2/Implementations.lean", symbol := "floatArrayStatsRank2.uint64_loop", run := floatArrayStatsRank2.uint64_loop },
  { id := "lean.floatArrayStatsRank2.uint64_for_all", language := "lean", name := "Lean UInt64 for_all", sourceFile := "NumLeanPerf/FloatArrayStatsRank2/Implementations.lean", symbol := "floatArrayStatsRank2.uint64_for_all", run := floatArrayStatsRank2.uint64_for_all },
  { id := "c.floatArrayStatsRank2.loop", language := "c", name := "C loop", sourceFile := "NumLeanPerf/FloatArrayStatsRank2/float_array_stats_rank2.c", symbol := "lean_float_array_stats_rank2", run := floatArrayStatsRank2.c_loop }
]

def statsRank2Implementation? (name : String) : Option (Nat → FloatArray → Float) :=
  (statsRank2Implementations.find? (fun e => e.id == name)).map (·.run)

def main (args : List String) : IO UInt32 := do
  if args[0]? == some "--metadata" then
    IO.println (renderBenchmarkMetadata floatArrayStatsRank2BenchmarkId floatArrayStatsRank2BenchmarkName floatArrayStatsRank2BenchmarkDescription statsRank2Implementations [16, 32, 64, 128, 256] 2)
    return 0
  let some implName := args[0]? | IO.eprintln "usage: float-array-stats-rank2-bench <implementation> <n> <samples> <warmups> <batch-size>"; return 2
  let some n := parseNatArg? args 1 | IO.eprintln "invalid n"; return 2
  let some samples := parseNatArg? args 2 | IO.eprintln "invalid samples"; return 2
  let some warmups := parseNatArg? args 3 | IO.eprintln "invalid warmups"; return 2
  let some batchSize := parseNatArg? args 4 | IO.eprintln "invalid batch-size"; return 2
  let some impl := statsRank2Implementation? implName | IO.eprintln s!"unknown implementation: {implName}"; return 2
  let elems := n * n
  let poolSize := inputPoolSize samples warmups
  let inputs := mkFloatArrayInputs poolSize elems
  printTimingLines samples warmups batchSize (fun i => pure (impl n inputs[i % poolSize]!))
  return 0
