import NumLeanPerf.Blas.Spec

/-!
# Tier 1: native Lean

The code a Lean programmer writes first: `Nat` indices, ordinary `for` loops, `FloatArray`, bounds-checked access
(`xs[i]!`, `set!`), no thought about performance. Every kernel is generic in the strides of `Geo`, so one
definition serves every layout. `Float64` only (`FloatArray`).

Outputs are written into the array the caller passes (`c`), as BLAS does; `dot` writes into `c[0]`.
-/

namespace NumLeanPerf.Blas.Native

def axpy (n incX incY : Nat) (a : Float) (x y : FloatArray) : FloatArray := Id.run do
  let mut y := y
  for i in [0:n] do
    y := y.set! (i * incY) (y[i * incY]! + a * x[i * incX]!)
  return y

def dot (n incX incY : Nat) (x y c : FloatArray) : FloatArray := Id.run do
  let mut sum := 0.0
  for i in [0:n] do
    sum := sum + x[i * incX]! * y[i * incY]!
  return c.set! 0 sum

/-- `y = A x`, `A` read through `(rs, cs)`. -/
def gemv (n rs cs incX : Nat) (A x y : FloatArray) : FloatArray := Id.run do
  let mut y := y
  for i in [0:n] do
    let mut sum := 0.0
    for j in [0:n] do
      sum := sum + A[i * rs + j * cs]! * x[j * incX]!
    y := y.set! i sum
  return y

/-- `A += a x yᵀ` with `A` read and written through `(rs, cs)`. -/
def ger (n rs cs incX incY : Nat) (a : Float) (x y A : FloatArray) : FloatArray := Id.run do
  let mut A := A
  for i in [0:n] do
    for j in [0:n] do
      let idx := i * rs + j * cs
      A := A.set! idx (A[idx]! + a * x[i * incX]! * y[j * incY]!)
  return A

/-- `C = A B`, the matrices of the batch at `k * strideIn` (inputs) and `k * n * n` (output, row-major). -/
def gemm (n batch rs cs strideIn : Nat) (A B C : FloatArray) : FloatArray := Id.run do
  let mut C := C
  for k in [0:batch] do
    let off := k * strideIn
    let offC := k * n * n
    for i in [0:n] do
      for j in [0:n] do
        let mut sum := 0.0
        for l in [0:n] do
          sum := sum + A[off + i * rs + l * cs]! * B[off + l * rs + j * cs]!
        C := C.set! (offC + i * n + j) sum
  return C

end NumLeanPerf.Blas.Native
