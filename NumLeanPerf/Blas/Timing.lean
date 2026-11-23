/-!
# Timing

One *sample* is the time of a batch of calls divided by the number of calls; the batch is calibrated (doubled,
then scaled) until it takes at least `minMs`. `step` enqueues one call; `sync` waits for it (a no-op on the host,
`clFinish` / `cudaDeviceSynchronize` plus a read on a device) and returns a checksum that keeps the result alive.
A batch is `reps` calls of `step` followed by one `sync`, so on a device the launch latency is amortised the way
an application that queues work would see it; on the host `sync` is a few loads.
-/

namespace NumLeanPerf.Blas

structure Measured where
  /-- Nanoseconds per call, one entry per sample. -/
  samples : Array Float
  checksum : Float

def timeBatch (reps : Nat) (step : IO Unit) (sync : IO Float) : IO (Float × Float) := do
  let t0 ← IO.monoNanosNow
  for _ in [0:reps] do step
  let c ← sync
  let t1 ← IO.monoNanosNow
  return ((t1 - t0).toFloat, c)

def measure (samples minMs : Nat) (step : IO Unit) (sync : IO Float) : IO Measured := do
  -- warm-up: first call builds kernels, populates caches, allocates pools
  step
  let _ ← sync
  let minNs := minMs.toFloat * 1.0e6
  let mut reps := 1
  let mut c := 0.0
  -- calibration
  repeat
    let (dt, c') ← timeBatch reps step sync
    c := c'
    if dt ≥ minNs || reps ≥ 1 <<< 26 then break
    let scale := if dt < minNs / 16.0 then 8.0 else minNs / dt * 1.2
    reps := max (reps + 1) (reps.toFloat * scale).toUInt64.toNat
  let mut out : Array Float := #[]
  for _ in [0:samples] do
    let (dt, c') ← timeBatch reps step sync
    c := c'
    out := out.push (dt / reps.toFloat)
  return { samples := out, checksum := c }

end NumLeanPerf.Blas
