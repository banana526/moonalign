///|
test "grid crosses zero and never wraps or allocates beyond limit" {
  let g = @moonalign.grid(start=-3, end=4, step=3, limit=3)
  assert_true(
    g == Ok([@moonalign.key(-3), @moonalign.key(0), @moonalign.key(3)]),
  )
  assert_true(
    @moonalign.grid(start=0, end=4, step=0, limit=10) == Err(InvalidGrid),
  )
  assert_true(
    @moonalign.grid(
      start=-9223372036854775808L,
      end=9223372036854775807L,
      step=1,
      limit=20,
    ) ==
    Err(RowLimit),
  )
}

///|
test "resampling records both anchors, duplicates and missing intervals" {
  let ix = @moonalign.index([
    @moonalign.key(2),
    @moonalign.key(0),
    @moonalign.key(2),
    @moonalign.key(4),
  ])
  let q = @moonalign.grid(start=-1, end=5, step=1, limit=7).unwrap()
  let v = [Some(6.0), Some(0.0), Some(9.0), None]
  assert_true(
    ix.resample(q, v) ==
    Ok([
      Outside,
      Observed(1, 0.0),
      Linear(1, 0, 3.0),
      Observed(2, 9.0),
      MissingValue,
      MissingValue,
      Outside,
    ]),
  )
  assert_true(ix.resample([q[2]], v, max_gap=1) == Ok([WideGap(2)]))
  assert_true(ix.resample(q, []) == Err(LengthMismatch(4, 0)))
}

///|
test "opposite extremes remain finite and nonfinite samples are rejected" {
  let ix = @moonalign.index([@moonalign.key(0), @moonalign.key(2)])
  let q = [@moonalign.key(1), @moonalign.key(1, group="a")]
  assert_true(
    ix.resample(q, [Some(-1.0e308), Some(1.0e308)]) ==
    Ok([Linear(0, 1, 0.0), AbsentGroup]),
  )
  assert_true(
    ix.resample(q, [Some(0.0 / 0.0), Some(1.0)]) ==
    Ok([MissingValue, AbsentGroup]),
  )
}
