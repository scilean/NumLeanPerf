import NumLeanPerf.Data.UIntRange
import NumLean.Meta.ForAll

open NumLean Meta.ForAll

structure FloatArrayStatsRank1.Stats where
  sum : Float
  norm2 : Float
  max : Float
  min : Float
deriving Inhabited

def FloatArrayStatsRank1.Stats.checksum (s : FloatArrayStatsRank1.Stats) : Float :=
  s.sum + s.norm2 + s.max + s.min

def floatArrayStatsRank1.direct (n : Nat) (xs : FloatArray) : Float := Id.run do
  let mut sum := 0.0
  let mut norm2 := 0.0
  let mut max := -1.0
  let mut min := 1.0e100
  for i in 0...n do
    have hxs : i < xs.size := sorry
    let x := xs[i]
    sum := sum + x
    norm2 := norm2 + x * x
    max := if max < x then x else max
    min := if x < min then x else min
  return { sum, norm2, max, min : FloatArrayStatsRank1.Stats }.checksum

def floatArrayStatsRank1.usize_range (n : Nat) (xs : FloatArray) : Float := Id.run do
  let mut sum := 0.0
  let mut norm2 := 0.0
  let mut max := -1.0
  let mut min := 1.0e100
  for i in NumLeanPerf.uSizeRange 0 n.toUSize do
    have hxs : i.toNat < xs.size := sorry
    let x := xs[i.toNat]
    sum := sum + x
    norm2 := norm2 + x * x
    max := if max < x then x else max
    min := if x < min then x else min
  return { sum, norm2, max, min : FloatArrayStatsRank1.Stats }.checksum

def floatArrayStatsRank1.uint64_loop (n : Nat) (xs : FloatArray) : Float := Id.run do
  let n64 := UInt64.ofNat n
  let mut sum := 0.0
  let mut norm2 := 0.0
  let mut max := -1.0
  let mut min := 1.0e100
  for i in (0 : UInt64)...n64 do
    have hxs : i.toNat < xs.size := sorry
    let x := xs[i.toNat]
    sum := sum + x
    norm2 := norm2 + x * x
    max := if max < x then x else max
    min := if x < min then x else min
  return { sum, norm2, max, min : FloatArrayStatsRank1.Stats }.checksum

set_option backward.do.legacy false in
def floatArrayStatsRank1.for_all (n : Nat) (xs : FloatArray) : Float := Id.run do
  let mut sum := 0.0
  let mut norm2 := 0.0
  let mut max := -1.0
  let mut min := 1.0e100
  for_all _h : i in 0...n do
    have hxs : i < xs.size := sorry
    let x := xs[i]
    sum := sum + x
    norm2 := norm2 + x * x
    max := if max < x then x else max
    min := if x < min then x else min
  return { sum, norm2, max, min : FloatArrayStatsRank1.Stats }.checksum

set_option backward.do.legacy false in
def floatArrayStatsRank1.uint64_for_all (n : Nat) (xs : FloatArray) : Float := Id.run do
  let n64 := UInt64.ofNat n
  let mut sum := 0.0
  let mut norm2 := 0.0
  let mut max := -1.0
  let mut min := 1.0e100
  for_all _h : i in (0 : UInt64)...n64 do
    have hxs : i.toNat < xs.size := sorry
    let x := xs[i.toNat]
    sum := sum + x
    norm2 := norm2 + x * x
    max := if max < x then x else max
    min := if x < min then x else min
  return { sum, norm2, max, min : FloatArrayStatsRank1.Stats }.checksum

@[extern "lean_float_array_stats_rank1"]
opaque floatArrayStatsRank1.c_loop_raw (n : USize) (xs : @& FloatArray) : Float

def floatArrayStatsRank1.c_loop (n : Nat) (xs : FloatArray) : Float :=
  floatArrayStatsRank1.c_loop_raw n.toUSize xs
