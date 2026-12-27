///|
test "numeric index snapshots payloads and reports ignored values" {
  let keys = [
    @moonalign.key(5),
    @moonalign.key(2),
    @moonalign.key(1),
    @moonalign.key(3),
    @moonalign.key(4),
  ]
  let v = [Some(3.0), Some(3.0), None, Some(1.0), Some(0.0 / 0.0)]
  let ix = @moonalign.index(keys)
  let m = ix.metrics(v).unwrap()
  v[1] = Some(-9.0)
  let out = m.measure(@moonalign.key(4), @moonalign.window(before=3))
  assert_true(out.count == 2 && out.skipped == 2)
  assert_true(out.mean == Some(2.0) && out.variance == Some(1.0))
  assert_true(out.minimum.unwrap().row == 3 && out.maximum.unwrap().row == 1)
  assert_true(
    m.measure(@moonalign.key(5), @moonalign.window(before=4)).maximum.unwrap().row ==
    1,
  )
  assert_true(
    m.measure(@moonalign.key(1), @moonalign.window(before=0)).skipped == 1,
  )
  assert_true(
    m.measure(@moonalign.key(0), @moonalign.window(before=0)).mean == None,
  )
}

///|
test "variance overflow cannot hide extrema or corrupt the mean" {
  let m = @moonalign.index([@moonalign.key(0), @moonalign.key(1)])
    .metrics([Some(1.0e308), Some(-1.0e308)])
    .unwrap()
  let result = m.measure(@moonalign.key(1), @moonalign.window(before=1))
  assert_true(result.mean == Some(0.0) && result.variance == None)
}
