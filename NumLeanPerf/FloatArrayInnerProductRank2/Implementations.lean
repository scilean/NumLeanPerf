import NumLean.Data.HTuple.RangeIterator
import NumLean.Data.HTuple.GetElemTactic
import NumLean.Data.Tensor.Shape
import NumLean.Meta.ForAll

open NumLean Tensor Meta.ForAll

def floatArrayInnerProductRank2.direct (n : Nat) (x y : FloatArray) : Float := Id.run do
  let mut acc := 0.0
  for i in 0...n do
    for j in 0...n do
      let flat := i * n + j
      have hx : flat < x.size := sorry
      have hy : flat < y.size := sorry
      acc := acc + x[flat] * y[flat]
  return acc

set_option backward.do.legacy false in
def floatArrayInnerProductRank2.for_all (n : Nat) (x y : FloatArray) : Float := Id.run do
  if hn : ¬(x.size = n * n ∧ y.size = n * n) then
    return 0
  let mut acc := 0.0
  for_all h : h(i, j) in 0...h(n,n) do
    let flat := i * n + j
    have : flat < y.size := sorry
    have : flat < x.size := sorry
    acc := acc + x[flat] * y[flat]
  return acc

def floatArrayInnerProductRank2.htuple_range (n : Nat) (x y : FloatArray) : Float := Id.run do
  let shape : Shape _ := h(n, n)
  let mut acc := 0.0
  for h(i, j) in 0...shape do
    let flat := i * n + j
    have hx : flat < x.size := sorry
    have hy : flat < y.size := sorry
    acc := acc + x[flat] * y[flat]
  return acc

def floatArrayInnerProductRank2.uint64_loop (n : Nat) (x y : FloatArray) : Float := Id.run do
  let n64 := UInt64.ofNat n
  let mut acc := 0.0
  for i in (0 : UInt64)...n64 do
    for j in (0 : UInt64)...n64 do
      let flat := i * n64 + j
      have hx : flat.toNat < x.size := sorry
      have hy : flat.toNat < y.size := sorry
      acc := acc + x[flat.toNat] * y[flat.toNat]
  return acc

set_option backward.do.legacy false in
def floatArrayInnerProductRank2.uint64_for_all (n : Nat) (x y : FloatArray) : Float := Id.run do
  let shape : HTuple UInt64 _ := h(UInt64.ofNat n, UInt64.ofNat n)
  let h(n64, _) := shape
  let mut acc := 0.0
  for_all h(i, j) in 0...shape do
    let flat := i * n64 + j
    have hx : flat.toNat < x.size := sorry
    have hy : flat.toNat < y.size := sorry
    acc := acc + x[flat.toNat] * y[flat.toNat]
  return acc

@[extern "lean_float_array_inner_product_rank2"]
opaque floatArrayInnerProductRank2.c_loop_raw (n : USize) (x : @& FloatArray) (y : @& FloatArray) : Float

def floatArrayInnerProductRank2.c_loop (n : Nat) (x y : FloatArray) : Float :=
  floatArrayInnerProductRank2.c_loop_raw n.toUSize x y
