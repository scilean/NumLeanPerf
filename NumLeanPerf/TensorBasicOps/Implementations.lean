import NumLean.Data.Scalars.Float64.RealModel
import NumLean.Data.Tensor.Algebra
import NumLean.Data.Tensor.Notation
import NumLean.Interfaces.Algebra.MatrixOps

open NumLean
open NumLean.Tensor
open NumLean.TensorRingOps
open scoped NumLean

namespace tensorFloat64Basic

abbrev Tensor64 (n : Nat) := Tensor Float64 (Fin n)
abbrev Matrix64 (n : Nat) := Tensor Float64 (Fin n × Fin n)

def mkVector (n : Nat) (offset : Float := 0.0) : Tensor64 n :=
  Tensor.ofFn fun i : Fin n => Float.ofNat (i.1 % 1024) + offset

def mkVectorInputs (count n : Nat) (baseOffset : Float := 0.0) : Array (Tensor64 n) := Id.run do
  let mut inputs := #[]
  for k in [0:count] do
    inputs := inputs.push (mkVector n (baseOffset + Float.ofNat (k % 251)))
  return inputs

def mkMatrix (n : Nat) (offset : Float := 0.0) : Matrix64 n :=
  Tensor.ofFn fun ij : Fin n × Fin n =>
    Float.ofNat ((ij.1.1 * 131 + ij.2.1) % 1024) + offset

def mkMatrixInputs (count n : Nat) (baseOffset : Float := 0.0) : Array (Matrix64 n) := Id.run do
  let mut inputs := #[]
  for k in [0:count] do
    inputs := inputs.push (mkMatrix n (baseOffset + Float.ofNat (k % 251)))
  return inputs

def fingerprintVector {n : Nat} (xs : Tensor64 n) : Float :=
  if h : 0 < xs.data.data.size then
    let last := xs.data.data.size - 1
    let mid := xs.data.data.size / 2
    xs.data.data[0] + xs.data.data[mid]! + xs.data.data[last]!
  else
    0.0

def add.standard {n : Nat} (xs ys : Tensor64 n) : Tensor64 n :=
  xs + ys

set_option backward.do.legacy false

def add.loop {n : Nat} (xs ys : Tensor64 n) : Tensor64 n := Id.run do
  let mut xs := xs
  for_all i in 0...n do
    xs[i] := xs[i] + ys[i]
  return xs

def sub.standard {n : Nat} (xs ys : Tensor64 n) : Tensor64 n :=
  xs - ys

def sub.loop {n : Nat} (xs ys : Tensor64 n) : Tensor64 n := Id.run do
  let mut xs := xs
  for_all i in 0...n do
    xs[i] := xs[i] - ys[i]
  return xs

def mul.standard {n : Nat} (xs ys : Tensor64 n) : Tensor64 n :=
  let map : Layout h(n * 1) h(n * 1) := Layout.id h(n * 1)
  let hmap : map.Injective := by simpa [map] using FinHTupleMap.injective_id h(n * 1)
  { data := TensorRingOps.tensorMul (Ks := Float64Vector) (K := Float) xs.data map ys.data map hmap }

def mul.loop {n : Nat} (xs ys : Tensor64 n) : Tensor64 n := Id.run do
  let mut xs := xs
  for_all i in 0...n do
    xs[i] := xs[i] * ys[i]
  return xs

def dot.standard {n : Nat} (xs ys : Tensor64 n) : Float :=
  xs.dot ys

def dot.loop {n : Nat} (xs ys : Tensor64 n) : Float := Id.run do
  let mut acc := 0.0
  for i in [0:n] do
    acc := acc + xs.data.data[i]! * ys.data.data[i]!
  return acc

def matVec.standard {n : Nat} (a : Matrix64 n) (x : Tensor64 n) : Tensor64 n :=
  a *ᵥ x

def matVec.loop {n : Nat} (a : Matrix64 n) (x : Tensor64 n) : Tensor64 n :=
  Tensor.ofFn fun i : Fin n => Id.run do
    let mut acc := 0.0
    for h : j in 0...n do
      let jj : Fin n := ⟨j, by simpa [Std.Rco.mem_iff] using h⟩
      acc := acc + a[(i, jj)] * x[jj]
    return acc

@[extern "lean_tensor_float64_add"]
opaque cAddRaw (xs : @& FloatArray) (ys : @& FloatArray) : FloatArray

@[extern "lean_tensor_float64_sub"]
opaque cSubRaw (xs : @& FloatArray) (ys : @& FloatArray) : FloatArray

@[extern "lean_tensor_float64_mul"]
opaque cMulRaw (xs : @& FloatArray) (ys : @& FloatArray) : FloatArray

@[extern "lean_tensor_float64_dot"]
opaque cDotRaw (xs : @& FloatArray) (ys : @& FloatArray) : Float

@[extern "lean_tensor_float64_matvec"]
opaque cMatVecRaw (n : USize) (a : @& FloatArray) (x : @& FloatArray) : FloatArray

def vectorFromRaw {n : Nat} (raw : FloatArray) (fallback : Tensor64 n) : Tensor64 n :=
  if h : raw.size = n then
    { data := { data := raw, size_data := by simpa using h } }
  else
    fallback

def add.c_loop {n : Nat} (xs ys : Tensor64 n) : Tensor64 n :=
  vectorFromRaw (cAddRaw xs.data.data ys.data.data) xs

def sub.c_loop {n : Nat} (xs ys : Tensor64 n) : Tensor64 n :=
  vectorFromRaw (cSubRaw xs.data.data ys.data.data) xs

def mul.c_loop {n : Nat} (xs ys : Tensor64 n) : Tensor64 n :=
  vectorFromRaw (cMulRaw xs.data.data ys.data.data) xs

def dot.c_loop {n : Nat} (xs ys : Tensor64 n) : Float :=
  cDotRaw xs.data.data ys.data.data

def matVec.c_loop {n : Nat} (a : Matrix64 n) (x : Tensor64 n) : Tensor64 n :=
  vectorFromRaw (cMatVecRaw n.toUSize a.data.data x.data.data) x

end tensorFloat64Basic
