///|
test "unavailable groups count against the target; ties advance coverage in one step" {
  let ix = @moonalign.index([@moonalign.key(0)])
  let q = [
    @moonalign.key(0),
    @moonalign.key(3),
    @moonalign.key(3),
    @moonalign.key(6),
    @moonalign.key(9, group="absent"),
  ]
  let c = ix.calibrate(q)
  assert_true(c.minimum(2001) == Satisfied(3, 3))
  assert_true(c.minimum(8001) == Unattainable(4))
  assert_true(c.minimum(0) == Satisfied(0, 1))
  assert_true(c.minimum(-1) == InvalidTarget)
  assert_true(c.minimum(10001) == InvalidTarget)
  assert_true(c.frontier().length() == 3)
  for point in c.frontier() {
    let p = @moonalign.policy(tolerance=point.tolerance)
    let report = @moonalign.audit(q, ix.query(q, rule=p)).unwrap().overall
    assert_true(
      point.accepted == report.matched && point.too_far == report.too_far,
    )
    assert_true(point == c.budget(point.tolerance))
  }
}

///|
test "calibration supports full unsigned range, empty and strict inputs" {
  let ix = @moonalign.index([@moonalign.key(-9223372036854775808L)])
  assert_true(ix.calibrate([]).minimum(10000) == Satisfied(0, 0))
  assert_true(
    ix.calibrate([@moonalign.key(9223372036854775807L)]).minimum(1) ==
    Satisfied(18446744073709551615UL, 1),
  )
  assert_true(
    ix.calibrate([@moonalign.key(-9223372036854775808L)], exact=false).unavailable ==
    1,
  )
}
