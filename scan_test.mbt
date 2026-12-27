///|
test "interleaved groups with duplicates on both sides" {
  let left = [
    @moonalign.key(-4),
    @moonalign.key(1),
    @moonalign.key(1, group="B"),
    @moonalign.key(1),
    @moonalign.key(10),
  ]
  let right = [
    @moonalign.key(-3),
    @moonalign.key(1),
    @moonalign.key(1, group="B"),
    @moonalign.key(1),
    @moonalign.key(4),
  ]
  for dir in [@moonalign.Backward, Forward, Nearest] {
    for exact in [true, false] {
      let p = @moonalign.policy(direction=dir, exact~)
      assert_true(
        @moonalign.scan(left, right, rule=p) ==
        Ok(@moonalign.index(right).query(left, rule=p)),
      )
    }
  }
}

///|
test "sorted contract reports first bad row and side" {
  let bad = [@moonalign.key(5), @moonalign.key(4)]
  assert_true(@moonalign.scan(bad, []) == Err(Unsorted("left", 1, 5L, 4L)))
  assert_true(@moonalign.scan([], bad) == Err(Unsorted("right", 1, 5L, 4L)))
}

///|
test "empty arrays still preserve cardinality" {
  assert_true(@moonalign.scan([], []) == Ok([]))
  assert_true(@moonalign.scan([@moonalign.key(7)], []) == Ok([UnknownGroup]))
}
