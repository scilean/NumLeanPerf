import NumLean.Data.HTuple.RangeIterator
import NumLean.Data.Tensor.Shape
import NumLean.Meta.ForAll

open NumLean Tensor Meta.ForAll

def floatArrayInnerProductRank3.direct (n : Nat) (x y : FloatArray) : Float := Id.run do
  let mut acc := 0.0
  for i in 0...n do
    for j in 0...n do
      for k in 0...n do
        let flat := (i * n + j) * n + k
        have hx : flat < x.size := sorry
        have hy : flat < y.size := sorry
        acc := acc + x[flat] * y[flat]
  return acc

set_option backward.do.legacy false in
def floatArrayInnerProductRank3.for_all (n : Nat) (x y : FloatArray) : Float := Id.run do
  let shape : Shape _ := h(n, n, n)
  let mut acc := 0.0
  for_all h(i, j, k) in 0...shape do
    let flat := (i * n + j) * n + k
    have hx : flat < x.size := sorry
    have hy : flat < y.size := sorry
    acc := acc + x[flat] * y[flat]
  return acc

def floatArrayInnerProductRank3.htuple_range (n : Nat) (x y : FloatArray) : Float := Id.run do
  let shape : Shape _ := h(n, n, n)
  let mut acc := 0.0
  for h(i, j, k) in 0...shape do
    let flat := (i * n + j) * n + k
    have hx : flat < x.size := sorry
    have hy : flat < y.size := sorry
    acc := acc + x[flat] * y[flat]
  return acc

def floatArrayInnerProductRank3.uint64_loop (n : Nat) (x y : FloatArray) : Float := Id.run do
  let n64 := UInt64.ofNat n
  let mut acc := 0.0
  for i in (0 : UInt64)...n64 do
    for j in (0 : UInt64)...n64 do
      for k in (0 : UInt64)...n64 do
        let flat := (i * n64 + j) * n64 + k
        have hx : flat.toNat < x.size := sorry
        have hy : flat.toNat < y.size := sorry
        acc := acc + x[flat.toNat] * y[flat.toNat]
  return acc

set_option backward.do.legacy false in
def floatArrayInnerProductRank3.uint64_for_all (n : Nat) (x y : FloatArray) : Float := Id.run do
  let shape : HTuple UInt64 _ := h(UInt64.ofNat n, UInt64.ofNat n, UInt64.ofNat n)
  let h(n64, _, _) := shape
  let mut acc := 0.0
  for_all h(i, j, k) in 0...shape do
    let flat := (i * n64 + j) * n64 + k
    have hx : flat.toNat < x.size := sorry
    have hy : flat.toNat < y.size := sorry
    acc := acc + x[flat.toNat] * y[flat.toNat]
  return acc

@[extern "lean_float_array_inner_product_rank3"]
opaque floatArrayInnerProductRank3.c_loop_raw (n : USize) (x : @& FloatArray) (y : @& FloatArray) : Float

def floatArrayInnerProductRank3.c_loop (n : Nat) (x y : FloatArray) : Float :=
  floatArrayInnerProductRank3.c_loop_raw n.toUSize x y
