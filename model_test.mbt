///|
test "distance spans the complete timestamp domain" {
  let lo : Int64 = -9223372036854775808L
  let hi : Int64 = 9223372036854775807L
  assert_true(@moonalign.distance(lo, hi) == 18446744073709551615UL)
  assert_true(@moonalign.distance(hi, lo) == @moonalign.distance(lo, hi))
  assert_true(@moonalign.distance(-9L, -2L) == 7UL)
}

///|
test "no accidental payload access for rejected hits" {
  let stale = @moonalign.Decision::TooFar({ row: 4, time: 1L, distance: 10UL, })
  assert_true(stale.row() == None)
}
