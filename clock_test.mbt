///|
test "lossy conversions require explicit rounding across epoch" {
  let a = [
    @moonalign.key(-1001),
    @moonalign.key(-1),
    @moonalign.key(0),
    @moonalign.key(1),
  ]
  assert_true(
    @moonalign.normalize(a, source=Milliseconds, target=Seconds) ==
    Err(PrecisionLoss(0, -1001)),
  )
  let down = @moonalign.normalize(
    a,
    source=Milliseconds,
    target=Seconds,
    rounding=Floor,
  ).unwrap()
  let up = @moonalign.normalize(
    a,
    source=Milliseconds,
    target=Seconds,
    rounding=Ceiling,
  ).unwrap()
  assert_true(down.map(fn(k) { k.time }) == [-2L, -1L, 0L, 0L])
  assert_true(up.map(fn(k) { k.time }) == [-1L, 0L, 0L, 1L])
}

///|
test "negative scaling, offset overflow and unconfigured devices" {
  let a = [@moonalign.key(1), @moonalign.key(-9223372036854776L)]
  assert_true(
    @moonalign.normalize(a, source=Seconds, target=Milliseconds) ==
    Err(ScaleOverflow(1, -9223372036854776L)),
  )
  assert_true(
    @moonalign.normalize(
      a,
      source=Seconds,
      target=Seconds,
      offset=9223372036854775807L,
    ) ==
    Err(OffsetOverflow(0, 1)),
  )
  let clocks : Map[String, @moonalign.Clock] = Map([])
  assert_true(
    @moonalign.normalize_groups(a, clocks, target=Seconds) ==
    Err(Unconfigured(0, "")),
  )
  clocks[""] = { unit: Seconds, offset: -1, }
  assert_true(
    @moonalign.normalize_groups(a, clocks, target=Seconds).unwrap()[0].time ==
    0L,
  )
}

///|
test "all integral clock conversions round-trip with no epoch drift" {
  let rows = [@moonalign.key(-1000000000), @moonalign.key(1000000000)]
  let units = [@moonalign.Seconds, Milliseconds, Microseconds, Nanoseconds]
  for a in units {
    for b in units {
      let temp = @moonalign.normalize(rows, source=a, target=b).unwrap()
      assert_true(@moonalign.normalize(temp, source=b, target=a) == Ok(rows))
    }
  }
}
