import NumLean
import NumLean.Kernel.Ring.TensorRingOps
import NumLeanOpenCL
import NumLeanPerf.Blas.Spec
import NumLeanPerf.Blas.Cpu

/-!
# NumLean tiers: `numlean-cpu`, `numlean-opencl`, `numlean-opencl-gen`

The same six kernels through NumLean's tensor algebra, `TensorRingOps Rs R`, with the layouts of `Spec`
(`rowMajor`, `colMajor`, every second entry, an `n × n` sub-matrix of an `n × 2n` matrix, a batch axis in front):

* `numlean-cpu`: the instance the compiler finds for `Float32` / `Float64` (`Host.tensorRingOpsAuto32/64`: NumLean's
  generic loops below a size, compiled kernels above, by the host tuning table);
* `numlean-opencl`: the instance of NumLeanOpenCL (the hand-written kernels), `CL Float32` / `CL Float64`;
* `numlean-opencl-gen`: NumLean's generated kernels (`deviceRingOps32/64`, device tuning table).

`axpy`, `ger` update in place (threaded through an `IO.Ref`); `dot`, `gemv`, `gemm` produce a fresh result (`tensorDot`,
`tensorGemvNew`, `tensorGemmNew`). A device result stays pending; `sync` reads one entry back, which waits for the queue.
-/

namespace NumLeanPerf.Blas.NL

open NumLean NumLean.Tensor NumLean.KernelLang

/-! ### Layouts -/

/-- Every second entry of a tensor of `2 * n` entries: `i ↦ 2 * i`. -/
def stride2 (n : Nat) : Tensor.Layout h(n) h(2 * n) := FinHTupleMap.strided1D 0 2 (by omega)

/-- An `n × n` sub-matrix of an `n × 2n` row-major matrix: the first `n` columns of every row. -/
def subMatrix (n : Nat) : Tensor.Layout (h(n).prod h(n)) h((h(n).prod h(2 * n)).numel) :=
  (FinHTupleMap.rowMajorMap (h(n).prod h(2 * n))).comp
    ((FinHTupleMap.id h(n)).pair (FinHTupleMap.contiguous1D 0 (by omega)))

/-- `subMatrix n` is injective. -/
theorem subMatrix_injective (n : Nat) : (subMatrix n).Injective :=
  FinHTupleMap.Lemmas.injective_comp _ _ (FinHTupleMap.Lemmas.injective_rowMajorMap _)
    (FinHTupleMap.Lemmas.injective_of_pair (FinHTupleMap.Lemmas.injective_id _)
      (FinHTupleMap.Lemmas.injective_contiguous1D 0 (by omega)))

/-- A matrix layout `inner` repeated for `b` matrices stored one after the other. -/
def batched (b n : Nat) {M : Nat} (inner : Tensor.Layout (h(n).prod h(n)) h(M)) :
    Tensor.Layout (h(b).prod (h(n).prod h(n))) h((h(b).prod h(M)).numel) :=
  (FinHTupleMap.rowMajorMap (h(b).prod h(M))).comp ((FinHTupleMap.id h(b)).pair inner)

/-! ### The data of an implementation -/

/-- What a scalar type must provide: data from the host, a read of one entry (which synchronises). -/
structure Env (R Rs : Type) [ROps R] {Rt : {r : Rank} → Shape r → Type} [SmallTensorOps R Rt]
    [HasDefaultFlatRepr R Rs] [ArrayType Rs R] where
  make : (len seed : Nat) → R^[len]
  ofFloat : Float → R
  toFloat : R → Float

/-- `f a` evaluated when the action runs, with `a` held by nothing else: the compiler can neither hoist a result out
of the timed loop nor share it between calls. -/
@[noinline] def inside {α β : Type} (f : α → β) (a : α) : IO β := do
  let r ← IO.mkRef (some a)
  let b ← r.modifyGet fun o => (o.map f, none)
  match b with
  | some b => return b
  | none => throw (IO.userError "blasbench: lost")

section

variable {R Rs : Type} [ROps R] {Rt : {r : Rank} → Shape r → Type} [SmallTensorOps R Rt] [HasDefaultFlatRepr R Rs]
  [ArrayType Rs R] [inst : TensorRingOps Rs R]

def peek (E : Env R Rs) {N : Nat} (x : R^[N]) (i : Nat) : Float :=
  if h : i < N then E.toFloat x[(⟨i, h⟩ : Fin N)] else 0.0

/-- First, middle and last entry: the checksum of a result. -/
def check (E : Env R Rs) {N : Nat} (x : R^[N]) : Float :=
  peek E x 0 + peek E x (N / 2) + peek E x (N - 1)

/-- `axpy` and `dot` through the layout `L` of every operand (tensors of `N` entries). -/
def vecCase (E : Env R Rs) (k : Kernel) (n : Nat) {N : Nat} (L : Tensor.Layout h(n) h(N)) (hL : L.Injective) :
    IO Case := do
  let a : R := E.ofFloat alpha
  let x : R^[N] := E.make N 1
  match k with
  | .axpy =>
    let yr ← IO.mkRef (E.make N 3)
    return { step := yr.modify fun y => TensorRingOps.tensorAxpy a x L y L hL
             sync := do return check E (← yr.get) }
  | _ =>
    let y : R^[N] := E.make N 2
    let r ← IO.mkRef (E.ofFloat 0.0)
    return { step := do r.set (← inside (fun x => TensorRingOps.tensorDot x L y L) x)
             sync := do return E.toFloat (← r.get) }

/-- `gemv` and `ger`: matrices through `amap` (a tensor of `AN` entries), vectors through `vmap`. -/
def matVecCase (E : Env R Rs) (k : Kernel) (n : Nat) {AN XN : Nat}
    (amap : Tensor.Layout (h(n).prod h(n)) h(AN)) (hamap : amap.Injective) (vmap : Tensor.Layout h(n) h(XN)) : IO Case := do
  match k with
  | .gemv =>
    let A : R^[AN] := E.make AN 1
    let x : R^[XN] := E.make XN 2
    let rows : Shape .leaf := h(n)
    let r ← IO.mkRef (E.make rows.numel 0)
    return { step := do r.set (← inside (fun x => TensorRingOps.tensorGemvNew false (E.ofFloat 1.0) A amap x vmap) x)
             sync := do return check E (← r.get) }
  | _ =>
    let a : R := E.ofFloat alpha
    let x : R^[XN] := E.make XN 1
    let y : R^[XN] := E.make XN 2
    let Ar ← IO.mkRef (E.make AN 3)
    return { step := Ar.modify fun A => TensorRingOps.tensorGer a x vmap y vmap A amap hamap
             sync := do return check E (← Ar.get) }

/-- `gemm` (a rank-0 batch) and the batched `gemm`: the batch axis shape `bs` and the layout of the inputs. -/
def gemmCase (E : Env R Rs) {rb : Rank} {bs : Shape rb} (n : Nat) {AN : Nat}
    (amap : Tensor.Layout (bs.prod (h(n).prod h(n))) h(AN)) : IO Case := do
  let A : R^[AN] := E.make AN 1
  let B : R^[AN] := E.make AN 2
  let cn := (bs.prod (h(n).prod h(n))).numel
  let r ← IO.mkRef (E.make cn 0)
  return { step := do r.set (← inside (fun A => TensorRingOps.tensorGemmNew false false (E.ofFloat 1.0) A amap B amap) A)
           sync := do return check E (← r.get) }

/-- The case of kernel `k`, layout `l` and size `n` through the instance `inst`. -/
def mkCase (E : Env R Rs) (k : Kernel) (l : Blas.Layout) (n : Nat) : IO Case := do
  match k, l with
  | .axpy, .contig | .dot, .contig =>
    vecCase E k n (Tensor.Layout.rowMajor h(n) : Tensor.Layout h(n) h(n)) (FinHTupleMap.Lemmas.injective_rowMajorMap h(n))
  | .axpy, _ | .dot, _ => vecCase E k n (stride2 n) (FinHTupleMap.Lemmas.injective_strided1D 0 2 (by omega))
  | .gemv, .contig | .ger, .contig =>
    matVecCase E k n (Tensor.Layout.rowMajor (h(n).prod h(n))) (FinHTupleMap.Lemmas.injective_rowMajorMap _)
      (Tensor.Layout.rowMajor h(n) : Tensor.Layout h(n) h(n))
  | .gemv, .strided | .ger, .strided =>
    matVecCase E k n (subMatrix n) (subMatrix_injective n) (stride2 n)
  | .gemv, .colmajor | .ger, .colmajor =>
    matVecCase E k n (Tensor.Layout.colMajor (h(n).prod h(n))) (FinHTupleMap.Lemmas.bijective_colMajorMap _).1
      (Tensor.Layout.rowMajor h(n) : Tensor.Layout h(n) h(n))
  | .gemm, .contig => gemmCase E n (Tensor.Layout.rowMajor (h(n).prod h(n))).unitBatch
  | .gemm, .strided => gemmCase E n (subMatrix n).unitBatch
  | .gemm, .colmajor => gemmCase E n (Tensor.Layout.colMajor (h(n).prod h(n))).unitBatch
  | .gemmBatched, .contig => gemmCase E n (batched batchCount n (Tensor.Layout.rowMajor (h(n).prod h(n))))
  | .gemmBatched, .strided => gemmCase E n (batched batchCount n (subMatrix n))
  | .gemmBatched, .colmajor => gemmCase E n (batched batchCount n (Tensor.Layout.colMajor (h(n).prod h(n))))

end

end NumLeanPerf.Blas.NL
