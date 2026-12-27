///|
test "group audit preserves distinct failure modes and accepted lag percentiles" {
  let left = [
    @moonalign.key(6, group="x"),
    @moonalign.key(0),
    @moonalign.key(1),
    @moonalign.key(2),
    @moonalign.key(4),
    @moonalign.key(9),
  ]
  let results = @moonalign.index([@moonalign.key(1)]).query(
    left,
    rule=@moonalign.policy(tolerance=3),
  )
  let report = @moonalign.audit(left, results).unwrap()
  let a = report.overall
  assert_true(a.total == 6 && a.coverage() == Some(0.5))
  assert_true(a.exact == 1 && a.past == 2 && a.future == 0)
  assert_true(a.unknown_group == 1 && a.no_candidate == 1 && a.too_far == 1)
  assert_true(a.p50 == Some(1) && a.p95 == Some(3) && a.worst == Some(3))
  let (name, first) = report.groups[0]
  assert_true(name == "x" && first.worst == None)
  assert_true(@moonalign.audit([], []).unwrap().overall.coverage() == None)
  assert_true(@moonalign.audit([], results) == Err(LengthMismatch(0, 6)))
}

///|
test "projection validates accepted positions only" {
  let q = [@moonalign.key(0), @moonalign.key(1), @moonalign.key(2)]
  let results = @moonalign.index([@moonalign.key(1)]).query(
    q,
    rule=@moonalign.policy(tolerance=0),
  )
  assert_true(
    @moonalign.project(results, ["ok"]) == Ok([None, Some("ok"), None]),
  )
  let empty : Array[Int32] = []
  assert_true(@moonalign.project(results, empty) == Err(InvalidRow(1, 0)))
}
