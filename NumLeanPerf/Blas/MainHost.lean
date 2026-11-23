import NumLeanPerf.Blas.Cli

open NumLeanPerf.Blas in
def main (args : List String) : IO UInt32 := do
  match args with
  | ["--list"] => IO.println (← listJson hostImpls hostEnvironment); return 0
  | "check" :: rest => checkCase hostImpls rest
  | "run" :: rest => runCase hostImpls rest
  | _ => IO.eprintln "usage: blasbenchHost --list | run <kernel> <layout> <prec> <impl> <n> <samples> <min-ms>"; return 2
