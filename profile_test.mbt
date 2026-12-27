///|
test "profile distinguishes cross-group skew from in-group disorder" {
  assert_true(@moonalign.profile([]).order() == Global)
  let keys = [
    @moonalign.key(3),
    @moonalign.key(1, group="a"),
    @moonalign.key(3),
    @moonalign.key(9),
  ]
  let p = @moonalign.profile(keys)
  assert_true(p.order() == Partitioned && p.first_regression == Some(1))
  assert_true(p.groups[1].max_gap == None)
  let group = p.groups[0]
  assert_true(
    group.distinct == 2 && group.max_run == 2 && group.duplicate_rows == 1,
  )
  assert_true(group.max_gap == Some(6) && group.gap_ends_at_row == Some(3))
  keys.push(@moonalign.key(-10))
  assert_true(@moonalign.profile(keys).order() == Arbitrary)
}
