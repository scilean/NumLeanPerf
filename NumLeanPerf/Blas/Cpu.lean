import NumLeanPerf.Blas.Spec
import NumLeanPerf.Blas.Native
import NumLeanPerf.Blas.Fast
import NumLeanPerf.Blas.Ffi
import NumLeanPerf.Blas.Timing

/-!
# The host tiers over `FloatArray` / `ByteArray`: `lean-native`, `lean-fast`, `c-naive`, `openblas`

All four have the shape `(a, b, c) ↦ c` of `Ffi.run`: `a`, `b` are inputs, `c` the operand that is updated in
place (`axpy`: `y`; `dot`: the one-entry output; `gemv`: `y`; `ger`: `A`; `gemm`: `C`). Data is built before
the clock starts and is the same deterministic data for every tier. The state `c` lives in an `IO.Ref` and is
updated with `modify`, so it stays exclusive and is updated in place.
-/

namespace NumLeanPerf.Blas

def mkF64 (len seed : Nat) : FloatArray := Id.run do
  let mut xs := FloatArray.emptyWithCapacity len
  for i in [0:len] do
    xs := xs.push (value i seed)
  return xs

def pushF32 (b : ByteArray) (x : Float32) : ByteArray :=
  let w := x.toBits
  (((b.push w.toUInt8).push (w >>> 8).toUInt8).push (w >>> 16).toUInt8).push (w >>> 24).toUInt8

def mkF32 (len seed : Nat) : ByteArray := Id.run do
  let mut bs := ByteArray.emptyWithCapacity (4 * len)
  for i in [0:len] do
    bs := pushF32 bs (value i seed).toFloat32
  return bs

def getF32 (b : ByteArray) (i : Nat) : Float :=
  let w : UInt32 := (b.get! (4 * i)).toUInt32 ||| ((b.get! (4 * i + 1)).toUInt32 <<< 8) |||
    ((b.get! (4 * i + 2)).toUInt32 <<< 16) ||| ((b.get! (4 * i + 3)).toUInt32 <<< 24)
  (Float32.ofBits w).toFloat

def checksum64 (c : FloatArray) : Float :=
  if c.size == 0 then 0.0 else if c.size == 1 then c[0]! else c[0]! + c[c.size / 2]! + c[c.size - 1]!

def checksum32 (c : ByteArray) : Float :=
  let n := c.size / 4
  if n == 0 then 0.0 else if n == 1 then getF32 c 0 else getF32 c 0 + getF32 c (n / 2) + getF32 c (n - 1)

/-- Backend code of the C tiers. -/
def cBackend? : String → Option UInt8
  | "c-naive" => some 0 | "openblas" => some 1 | _ => none

/-- Is the host tier `impl` available for `prec` on this machine? `none` if yes, else the reason. -/
def hostUnavailable (impl : String) (prec : Prec) : Option String :=
  match impl with
  | "lean-native" | "lean-fast" =>
    if prec == .f32 then some "FloatArray is Float64 only" else none
  | "c-naive" => none
  | "openblas" => if Ffi.available 1 == 1 then none else some "built without OpenBLAS (libopenblas not found)"
  | "cublas" => if Ffi.available 2 == 1 then none else some "built without cuBLAS (no CUDA toolkit found)"
  | _ => some "not a host tier"

/-- A case ready to run: the call, and the read that synchronises and yields a checksum. -/
structure Case where
  step : IO Unit
  sync : IO Float

def hostCase (impl : String) (k : Kernel) (l : Layout) (prec : Prec) (n : Nat) : IO Case := do
  let g := Geo.mk' k l n
  let (la, lb, lc) := g.lengths k
  match prec with
  | .f64 =>
    let a := mkF64 la 1
    let b := mkF64 lb 2
    let cr ← IO.mkRef (mkF64 lc 3)
    let n' := n.toUSize
    let call : FloatArray → FloatArray :=
      match impl with
      | "lean-native" =>
        match k with
        | .axpy => fun c => Native.axpy n g.incX g.incY alpha a c
        | .dot => fun c => Native.dot n g.incX g.incY a b c
        | .gemv => fun c => Native.gemv n g.rsA g.csA g.incX a b c
        | .ger => fun c => Native.ger n g.rsA g.csA g.incX g.incY alpha a b c
        | .gemm | .gemmBatched => fun c => Native.gemm n g.batch g.rsA g.csA g.strideIn a b c
      | "lean-fast" =>
        match k with
        | .axpy => fun c => Fast.axpy n' g.incX.toUSize g.incY.toUSize alpha a c
        | .dot => fun c => Fast.dot n' g.incX.toUSize g.incY.toUSize a b c
        | .gemv => fun c => Fast.gemv n' g.rsA.toUSize g.csA.toUSize g.incX.toUSize a b c
        | .ger => fun c => Fast.ger n' g.rsA.toUSize g.csA.toUSize g.incX.toUSize g.incY.toUSize alpha a b c
        | .gemm | .gemmBatched =>
          fun c => Fast.gemm n' g.batch.toUSize g.rsA.toUSize g.csA.toUSize g.strideIn.toUSize a b c
      | _ =>
        let be := (cBackend? impl).getD 0
        fun c => Ffi.run64 be k.code l.code prec.code n.toUSize g.batch.toUSize a b c
    return { step := cr.modify call, sync := do return checksum64 (← cr.get) }
  | .f32 =>
    let a := mkF32 la 1
    let b := mkF32 lb 2
    let cr ← IO.mkRef (mkF32 lc 3)
    let be := (cBackend? impl).getD 0
    let call : ByteArray → ByteArray := fun c =>
      Ffi.run32 be k.code l.code prec.code n.toUSize g.batch.toUSize a b c
    return { step := cr.modify call, sync := do return checksum32 (← cr.get) }

/-- The cuBLAS tier: data is uploaded once in `cublasPrepare`; `step` queues one call, `sync` waits and reads back. -/
def cublasCase (k : Kernel) (l : Layout) (prec : Prec) (n : Nat) : IO Case := do
  let g := Geo.mk' k l n
  let (la, lb, lc) := g.lengths k
  let st ← match prec with
    | .f64 => Ffi.cublasPrepare64 k.code l.code prec.code n.toUSize g.batch.toUSize (mkF64 la 1) (mkF64 lb 2) (mkF64 lc 3)
    | .f32 => Ffi.cublasPrepare32 k.code l.code prec.code n.toUSize g.batch.toUSize (mkF32 la 1) (mkF32 lb 2) (mkF32 lc 3)
  if st != 0 then throw (IO.userError s!"cublasPrepare failed with status {st}")
  return { step := do
             let s ← Ffi.cublasStep
             if s != 0 then throw (IO.userError s!"cublas step failed with status {s}"),
           sync := Ffi.cublasSync }

end NumLeanPerf.Blas
