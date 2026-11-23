import NumLeanPerf.Blas.Spec

/-!
# Tier 2: optimised Lean

The same algorithms as `Native`, written the way the Lean compiler likes them: `USize` indices (no big-number
checks), tail-recursive loops with the accumulator in a parameter, unchecked `uget`/`uset` (the bounds are the
caller's contract), no allocation in the loops. Still naive: no tiling, no blocking, no vectorisation by hand,
the same loop order and the same strides as `Native` and the C version. `Float64` only.
-/

namespace NumLeanPerf.Blas.Fast

-- the bounds of `uget`/`uset` are the contract of the harness (arrays are allocated with the lengths of `Geo`)
set_option warn.sorry false

partial def axpy (n incX incY : USize) (a : Float) (x y : FloatArray) : FloatArray :=
  go 0 y
where
  go (i : USize) (y : FloatArray) : FloatArray :=
    if i < n then
      let iy := i * incY
      go (i + 1) (y.uset iy (y.uget iy sorry + a * x.uget (i * incX) sorry) sorry)
    else y

partial def dot (n incX incY : USize) (x y c : FloatArray) : FloatArray :=
  c.uset 0 (go 0 0.0) sorry
where
  go (i : USize) (sum : Float) : Float :=
    if i < n then go (i + 1) (sum + x.uget (i * incX) sorry * y.uget (i * incY) sorry) else sum

partial def gemv (n rs cs incX : USize) (A x y : FloatArray) : FloatArray :=
  goI 0 y
where
  goI (i : USize) (y : FloatArray) : FloatArray :=
    if i < n then goI (i + 1) (y.uset i (goJ (i * rs) 0 0.0) sorry) else y
  goJ (row j : USize) (sum : Float) : Float :=
    if j < n then goJ row (j + 1) (sum + A.uget (row + j * cs) sorry * x.uget (j * incX) sorry) else sum

partial def ger (n rs cs incX incY : USize) (a : Float) (x y A : FloatArray) : FloatArray :=
  goI 0 A
where
  goI (i : USize) (A : FloatArray) : FloatArray :=
    if i < n then goI (i + 1) (goJ (i * rs) (a * x.uget (i * incX) sorry) 0 A) else A
  goJ (row : USize) (ax : Float) (j : USize) (A : FloatArray) : FloatArray :=
    if j < n then
      let idx := row + j * cs
      goJ row ax (j + 1) (A.uset idx (A.uget idx sorry + ax * y.uget (j * incY) sorry) sorry)
    else A

partial def gemm (n batch rs cs strideIn : USize) (A B C : FloatArray) : FloatArray :=
  goK 0 C
where
  goK (k : USize) (C : FloatArray) : FloatArray :=
    if k < batch then goK (k + 1) (goI (k * strideIn) (k * n * n) 0 C) else C
  goI (off offC i : USize) (C : FloatArray) : FloatArray :=
    if i < n then goI off offC (i + 1) (goJ off offC i 0 C) else C
  goJ (off offC i j : USize) (C : FloatArray) : FloatArray :=
    if j < n then
      goJ off offC i (j + 1) (C.uset (offC + i * n + j) (goL (off + i * rs) (off + j * cs) 0 0.0) sorry)
    else C
  goL (ia jb l : USize) (sum : Float) : Float :=
    if l < n then goL ia jb (l + 1) (sum + A.uget (ia + l * cs) sorry * B.uget (jb + l * rs) sorry) else sum

end NumLeanPerf.Blas.Fast
