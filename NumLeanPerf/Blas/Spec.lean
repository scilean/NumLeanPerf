/-!
# The specification of the BLAS benchmark: kernels, layouts, sizes, geometry

Everything the implementations and the harness agree on. The geometry (`Geo`) turns a `(kernel, layout, n)` into
strides, so that every implementation below (Lean, C, OpenBLAS, cuBLAS) reads the same elements.

Kernels (all `n × n`, alpha = 1 unless stated, fresh outputs are contiguous):

| id | operation |
|---|---|
| `axpy` | `y ← 0.001·x + y`, in place |
| `dot` | `out[0] ← x·y` |
| `gemv` | `y ← A·x` (`beta = 0`) |
| `ger` | `A ← A + 0.001·x yᵀ`, in place |
| `gemm` | `C ← A·B` (`beta = 0`), `C` row-major |
| `gemm-batched` | `C_k ← A_k·B_k` for `k < batchCount` |

Layouts: `contig` (inc 1, row-major `lda = n`), `strided` (vector inc 2, matrices are `n × n` sub-matrices of `n × 2n`
row-major arrays, `lda = 2n`), `colmajor` (matrices column-major, `lda = n`; vectors contiguous).
-/

namespace NumLeanPerf.Blas

inductive Kernel | axpy | dot | gemv | ger | gemm | gemmBatched
  deriving BEq, Repr, Inhabited

def Kernel.id : Kernel → String
  | .axpy => "axpy" | .dot => "dot" | .gemv => "gemv" | .ger => "ger" | .gemm => "gemm"
  | .gemmBatched => "gemm-batched"

def Kernel.ofId? : String → Option Kernel
  | "axpy" => some .axpy | "dot" => some .dot | "gemv" => some .gemv | "ger" => some .ger
  | "gemm" => some .gemm | "gemm-batched" => some .gemmBatched | _ => none

/-- The number used by the C backends. -/
def Kernel.code : Kernel → UInt8
  | .axpy => 0 | .dot => 1 | .gemv => 2 | .ger => 3 | .gemm => 4 | .gemmBatched => 5

def Kernel.all : List Kernel := [.axpy, .dot, .gemv, .ger, .gemm, .gemmBatched]

inductive Layout | contig | strided | colmajor
  deriving BEq, Repr, Inhabited

def Layout.id : Layout → String
  | .contig => "contig" | .strided => "strided" | .colmajor => "colmajor"

def Layout.ofId? : String → Option Layout
  | "contig" => some .contig | "strided" => some .strided | "colmajor" => some .colmajor | _ => none

def Layout.code : Layout → UInt8
  | .contig => 0 | .strided => 1 | .colmajor => 2

inductive Prec | f32 | f64
  deriving BEq, Repr, Inhabited

def Prec.id : Prec → String | .f32 => "f32" | .f64 => "f64"
def Prec.ofId? : String → Option Prec | "f32" => some .f32 | "f64" => some .f64 | _ => none
def Prec.code : Prec → UInt8 | .f32 => 0 | .f64 => 1
def Prec.bytes : Prec → Nat | .f32 => 4 | .f64 => 8

def Kernel.isVector : Kernel → Bool | .axpy | .dot => true | _ => false

def Kernel.layouts (k : Kernel) : List Layout :=
  if k.isVector then [.contig, .strided] else [.contig, .strided, .colmajor]

def Kernel.name : Kernel → String
  | .axpy => "axpy: y ← αx + y" | .dot => "dot: x·y" | .gemv => "gemv: y ← A x" | .ger => "ger: A ← A + α x yᵀ"
  | .gemm => "gemm: C ← A B" | .gemmBatched => "batched gemm: C_k ← A_k B_k"

def Kernel.description : Kernel → String
  | .axpy => "Vector update y ← 0.001·x + y, in place. Sizes are the vector length n."
  | .dot => "Dot product x·y returned as a scalar. Sizes are the vector length n."
  | .gemv => "Matrix-vector product y ← A x for an n×n matrix A into a contiguous y. Sizes are n."
  | .ger => "Rank-1 update A ← A + 0.001·x yᵀ of an n×n matrix, in place. Sizes are n."
  | .gemm => "Matrix product C ← A B of n×n matrices into a contiguous row-major C. Sizes are n."
  | .gemmBatched => "Eight independent n×n matrix products C_k ← A_k B_k. Sizes are n (the matrix dimension)."

/-- The number of products of the batched kernel. -/
def batchCount : Nat := 8

def Kernel.sizes : Kernel → List Nat
  | .axpy | .dot => [100, 1000, 10000, 100000, 1000000, 10000000]
  | .gemv | .ger => [16, 64, 256, 1024, 2048, 4096]
  | .gemm => [16, 32, 64, 128, 256, 512, 1024, 2048]
  | .gemmBatched => [8, 16, 32, 64, 128, 256, 512]

/-- `2·flops` formula id, for the runner and the site. -/
def Kernel.flopsFormula : Kernel → String
  | .axpy | .dot => "2n" | .gemv | .ger => "2n^2" | .gemm => "2n^3" | .gemmBatched => "16n^3"

/-- Strides of one case. An element `(i, j)` of a matrix with offset `o` is at `o + i*rs + j*cs`. -/
structure Geo where
  n : Nat
  batch : Nat
  incX : Nat
  incY : Nat
  /-- Row and column stride of the input matrices `A`, `B` (and of `A` of `ger`). -/
  rsA : Nat
  csA : Nat
  /-- Distance between the matrices of a batch, for inputs and for the output. -/
  strideIn : Nat
  strideOut : Nat
  /-- Number of entries in the arrays. -/
  lenX : Nat
  lenMat : Nat
  lenC : Nat

def Geo.mk' (k : Kernel) (l : Layout) (n : Nat) : Geo :=
  let batch := if k == .gemmBatched then batchCount else 1
  let inc := if l == .strided then 2 else 1
  let (rs, cs, per) :=
    match l with
    | .contig => (n, 1, n * n)
    | .strided => (2 * n, 1, 2 * n * n)
    | .colmajor => (1, n, n * n)
  { n, batch, incX := inc, incY := inc, rsA := rs, csA := cs, strideIn := per, strideOut := n * n,
    lenX := inc * n, lenMat := batch * per, lenC := batch * n * n }

/-- Number of array entries of the three operands `(a, b, c)` of a case, as the C backends expect them. -/
def Geo.lengths (k : Kernel) (g : Geo) : Nat × Nat × Nat :=
  match k with
  | .axpy => (g.lenX, 1, g.lenX)
  | .dot => (g.lenX, g.lenX, 1)
  | .gemv => (g.lenMat, g.lenX, g.n)
  | .ger => (g.lenX, g.lenX, g.lenMat)
  | .gemm | .gemmBatched => (g.lenMat, g.lenMat, g.lenC)

/-- The scalar used by `axpy` and `ger`. -/
def alpha : Float := 0.001

/-- Deterministic data in `[-1, 1)`. -/
def value (i seed : Nat) : Float := (((i * 17 + seed * 31 + 13) % 1024).toUInt64.toFloat) / 512.0 - 1.0

end NumLeanPerf.Blas
