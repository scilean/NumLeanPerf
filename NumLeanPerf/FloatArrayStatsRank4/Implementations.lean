import NumLean.Data.HTuple.RangeIterator
import NumLean.Data.Tensor.Shape
import NumLean.Meta.ForAll

open NumLean Tensor Meta.ForAll

structure FloatArrayStatsRank4.Stats where
  sum : Float
  norm2 : Float
  max : Float
  min : Float
deriving Inhabited

def FloatArrayStatsRank4.Stats.checksum (s : FloatArrayStatsRank4.Stats) : Float :=
  s.sum + s.norm2 + s.max + s.min

def floatArrayStatsRank4.direct (n : Nat) (xs : FloatArray) : Float := Id.run do
  let mut sum := 0.0
  let mut norm2 := 0.0
  let mut max := -1.0
  let mut min := 1.0e100
  for i in 0...n do
    for j in 0...n do
      for k in 0...n do
        for l in 0...n do
          let flat := ((i * n + j) * n + k) * n + l
          have hxs : flat < xs.size := sorry
          let x := xs[flat]
          sum := sum + x
          norm2 := norm2 + x * x
          max := if max < x then x else max
          min := if x < min then x else min
  return { sum, norm2, max, min : FloatArrayStatsRank4.Stats }.checksum

def floatArrayStatsRank4.htuple_range (n : Nat) (xs : FloatArray) : Float := Id.run do
  let shape : Shape _ := h(n, n, n, n)
  let mut sum := 0.0
  let mut norm2 := 0.0
  let mut max := -1.0
  let mut min := 1.0e100
  for h(i, j, k, l) in 0...shape do
    let flat := ((i * n + j) * n + k) * n + l
    have hxs : flat < xs.size := sorry
    let x := xs[flat]
    sum := sum + x
    norm2 := norm2 + x * x
    max := if max < x then x else max
    min := if x < min then x else min
  return { sum, norm2, max, min : FloatArrayStatsRank4.Stats }.checksum

def floatArrayStatsRank4.uint64_loop (n : Nat) (xs : FloatArray) : Float := Id.run do
  let n64 := UInt64.ofNat n
  let mut sum := 0.0
  let mut norm2 := 0.0
  let mut max := -1.0
  let mut min := 1.0e100
  for i in (0 : UInt64)...n64 do
    for j in (0 : UInt64)...n64 do
      for k in (0 : UInt64)...n64 do
        for l in (0 : UInt64)...n64 do
          let flat := ((i * n64 + j) * n64 + k) * n64 + l
          have hxs : flat.toNat < xs.size := sorry
          let x := xs[flat.toNat]
          sum := sum + x
          norm2 := norm2 + x * x
          max := if max < x then x else max
          min := if x < min then x else min
  return { sum, norm2, max, min : FloatArrayStatsRank4.Stats }.checksum

set_option backward.do.legacy false in
def floatArrayStatsRank4.for_all (n : Nat) (xs : FloatArray) : Float := Id.run do
  let shape : Shape _ := h(n, n, n, n)
  let mut sum := 0.0
  let mut norm2 := 0.0
  let mut max := -1.0
  let mut min := 1.0e100
  for_all h(i, j, k, l) in 0...shape do
    let flat := ((i * n + j) * n + k) * n + l
    have hxs : flat < xs.size := sorry
    let x := xs[flat]
    sum := sum + x
    norm2 := norm2 + x * x
    max := if max < x then x else max
    min := if x < min then x else min
  return { sum, norm2, max, min : FloatArrayStatsRank4.Stats }.checksum

set_option backward.do.legacy false in
def floatArrayStatsRank4.uint64_for_all (n : Nat) (xs : FloatArray) : Float := Id.run do
  let shape : HTuple UInt64 _ := h(UInt64.ofNat n, UInt64.ofNat n, UInt64.ofNat n, UInt64.ofNat n)
  let h(n64, _, _, _) := shape
  let mut sum := 0.0
  let mut norm2 := 0.0
  let mut max := -1.0
  let mut min := 1.0e100
  for_all h(i, j, k, l) in 0...shape do
    let flat := ((i * n64 + j) * n64 + k) * n64 + l
    have hxs : flat.toNat < xs.size := sorry
    let x := xs[flat.toNat]
    sum := sum + x
    norm2 := norm2 + x * x
    max := if max < x then x else max
    min := if x < min then x else min
  return { sum, norm2, max, min : FloatArrayStatsRank4.Stats }.checksum

@[extern "lean_float_array_stats_rank4"]
opaque floatArrayStatsRank4.c_loop_raw (n : USize) (xs : @& FloatArray) : Float

def floatArrayStatsRank4.c_loop (n : Nat) (xs : FloatArray) : Float :=
  floatArrayStatsRank4.c_loop_raw n.toUSize xs
