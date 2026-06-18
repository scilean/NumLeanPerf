import NumLeanPerf.Data.UIntRange
import NumLean.Meta.ForAll

open NumLean Meta.ForAll

def floatArrayInnerProductRank1.direct (n : Nat) (x y : FloatArray) : Float := Id.run do
  let mut acc := 0.0
  for i in 0...n do
    have hx : i < x.size := sorry
    have hy : i < y.size := sorry
    acc := acc + x[i] * y[i]
  return acc

def floatArrayInnerProductRank1.usize_range (n : Nat) (x y : FloatArray) : Float := Id.run do
  let mut acc := 0.0
  for i in NumLeanPerf.uSizeRange 0 n.toUSize do
    have hx : i.toNat < x.size := sorry
    have hy : i.toNat < y.size := sorry
    acc := acc + x[i.toNat] * y[i.toNat]
  return acc

def floatArrayInnerProductRank1.uint64_loop (n : Nat) (x y : FloatArray) : Float := Id.run do
  let n64 := UInt64.ofNat n
  let mut acc := 0.0
  for i in (0 : UInt64)...n64 do
    have hx : i.toNat < x.size := sorry
    have hy : i.toNat < y.size := sorry
    acc := acc + x[i.toNat] * y[i.toNat]
  return acc

set_option backward.do.legacy false in
def floatArrayInnerProductRank1.for_all (n : Nat) (x y : FloatArray) : Float := Id.run do
  let mut acc := 0.0
  for_all _h : i in 0...n do
    have hx : i < x.size := sorry
    have hy : i < y.size := sorry
    acc := acc + x[i] * y[i]
  return acc

set_option backward.do.legacy false in
def floatArrayInnerProductRank1.uint64_for_all (n : Nat) (x y : FloatArray) : Float := Id.run do
  let n64 := UInt64.ofNat n
  let mut acc := 0.0
  for_all _h : i in (0 : UInt64)...n64 do
    have hx : i.toNat < x.size := sorry
    have hy : i.toNat < y.size := sorry
    acc := acc + x[i.toNat] * y[i.toNat]
  return acc

@[extern "lean_float_array_inner_product_rank1"]
opaque floatArrayInnerProductRank1.c_loop_raw (n : USize) (x : @& FloatArray) (y : @& FloatArray) : Float

def floatArrayInnerProductRank1.c_loop (n : Nat) (x y : FloatArray) : Float :=
  floatArrayInnerProductRank1.c_loop_raw n.toUSize x y
