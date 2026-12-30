///|
/// Normalization changes the order across sources. Preserve the raw row IDs
/// by indexing instead of sorting only the timestamps.
test "mixed clocks reorder groups but preserve original payload positions" {
  let clocks : Map[String, @moonalign.Clock] = Map([])
  clocks["A"] = { unit: Seconds, offset: 120, }
  clocks["B"] = { unit: Milliseconds, offset: -80, }
  let raw = [
    @moonalign.key(1, group="A"),
    @moonalign.key(1080, group="B"),
    @moonalign.key(2, group="A"),
  ]
  let keys = @moonalign.normalize_groups(raw, clocks, target=Milliseconds).unwrap()
  assert_true(keys.map(fn(k) { k.time }) == [1120L, 1000L, 2120L])
  assert_true(@moonalign.profile(keys).order() == Partitioned)
  let events = [
    @moonalign.key(1050, group="B"),
    @moonalign.key(1119, group="A"),
    @moonalign.key(1170, group="A"),
    @moonalign.key(1171, group="A"),
    @moonalign.key(2120, group="A"),
  ]
  let rule = @moonalign.policy(tolerance=50)
  assert_true(
    @moonalign.scan(events, keys, rule~) ==
    Err(Unsorted("right", 1, 1120, 1000)),
  )
  let result = @moonalign.index(keys).query(events, rule~)
  assert_true(result[1] == NoCandidate)
  assert_true(result[3] == TooFar({ row: 0, time: 1120, distance: 51, }))
  let payload = @moonalign.project(result, ["A1", "B1", "A2"]).unwrap()
  assert_true(payload == [Some("B1"), None, Some("A1"), None, Some("A2")])
}

///|
/// Raw B looks on time (1080 > 1000). Subtracting its clock bias puts
/// it exactly on the closed watermark, so retry only with new observations.
test "clock-adjusted late input cannot advance the watermark or consume row IDs" {
  let clocks : Map[String, @moonalign.Clock] = Map([])
  clocks["A"] = { unit: Seconds, offset: -20, }
  clocks["B"] = { unit: Milliseconds, offset: -80, }
  let s = @moonalign.stream(tolerance=100)
  let initial = @moonalign.normalize_groups(
    [@moonalign.key(1, group="A")],
    clocks,
    target=Milliseconds,
  ).unwrap()
  ignore(s.advance([], initial, through=1000).unwrap())
  let batch = @moonalign.normalize_groups(
    [@moonalign.key(1080, group="B"), @moonalign.key(1120, group="B")],
    clocks,
    target=Milliseconds,
  ).unwrap()
  let events = [
    @moonalign.key(1020, group="B"),
    @moonalign.key(1080, group="A"),
    @moonalign.key(1080, group="B"),
  ]
  assert_true(
    s.advance(events, batch, through=1100) == Err(ClosedThrough(1000)),
  )
  assert_true(
    s.watermark() == Some(1000) && s.right_size() == 1 && s.retained() == 1,
  )
  let retry = s.advance(events, [batch[1]], through=1100).unwrap()
  assert_true(
    retry ==
    [
      NoCandidate,
      Matched({ row: 0, time: 980, distance: 100, }),
      Matched({ row: 1, time: 1040, distance: 40, }),
    ],
  )
  assert_true(s.watermark() == Some(1100) && s.right_size() == 2)
  let replay = @moonalign.scan(
    events,
    initial + [batch[1]],
    rule=@moonalign.policy(tolerance=100),
  ).unwrap()
  assert_true(retry == replay)
}
