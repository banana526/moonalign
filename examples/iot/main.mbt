///|
fn require(ok : Bool, message : String) -> Unit {
  guard ok else { abort(message) }
}

///|
/// Synthetic multi-sensor line: mixed units and clock offsets are normalized,
/// then fused into one per-line timeline while retaining original row payloads.
/// A corrected reading that lands on a closed watermark is quarantined.
fn main {
  let clocks : Map[String, @ma.Clock] = Map([])
  clocks["L1:temp"] = { unit: Seconds, offset: -20, }
  clocks["L1:hum"] = { unit: Milliseconds, offset: 40, }
  clocks["L1:vib"] = { unit: Milliseconds, offset: -80, }
  clocks["L2:hum"] = { unit: Milliseconds, offset: 40, }
  clocks["L2:vib"] = { unit: Milliseconds, offset: -80, }
  clocks["L3:temp"] = { unit: Seconds, offset: 0, }
  let sensor_groups = [
    "L1:temp", "L1:hum", "L1:vib", "L1:vib", "L1:temp", "L2:hum", "L2:vib", "L3:temp",
  ]
  let lines = ["L1", "L1", "L1", "L1", "L1", "L2", "L2", "L3"]
  let raw = [
    @ma.key(1, group="L1:temp"),
    @ma.key(1000, group="L1:hum"),
    @ma.key(1080, group="L1:vib"),
    @ma.key(1120, group="L1:vib"),
    @ma.key(2, group="L1:temp"),
    @ma.key(500, group="L2:hum"),
    @ma.key(620, group="L2:vib"),
    @ma.key(1, group="L3:temp"),
  ]
  let raw_values = [
    "temp=72.4", "hum=54.0", "vib=0.28", "vib=0.31", "temp=73.1", "hum=61.0", "vib=0.12",
    "temp=68.0",
  ]
  let normalized = @ma.normalize_groups(raw, clocks, target=Milliseconds).unwrap()
  require(
    normalized.map(fn(k) { k.time }) ==
    [980L, 1040L, 1000L, 1040L, 1980L, 540L, 540L, 1000L],
    "clock normalization mismatch",
  )
  let fused_keys = []
  let fused_values = []
  for i, k in normalized {
    fused_keys.push(@ma.key(k.time, group=lines[i]))
    fused_values.push("row\{i}:\{sensor_groups[i]}:\{raw_values[i]}")
  }
  let events = [
    @ma.key(1050, group="L1"),
    @ma.key(1250, group="L1"),
    @ma.key(550, group="L2"),
    @ma.key(500, group="L2"),
    @ma.key(1500, group="L3"),
    @ma.key(1500, group="L4"),
  ]
  let decisions = @ma.index(fused_keys).query(
    events,
    rule=@ma.policy(tolerance=200),
  )
  require(
    decisions ==
    [
      Matched({ row: 3, time: 1040, distance: 10, }),
      TooFar({ row: 3, time: 1040, distance: 210, }),
      Matched({ row: 6, time: 540, distance: 10, }),
      NoCandidate,
      TooFar({ row: 7, time: 1000, distance: 500, }),
      UnknownGroup,
    ],
    "fusion decisions mismatch",
  )
  let payload = @ma.project(decisions, fused_values).unwrap()
  require(
    payload[0] == Some("row3:L1:vib:vib=0.31") &&
    payload[2] == Some("row6:L2:vib:vib=0.12") &&
    payload[1] == None,
    "original row mapping lost",
  )
  let report = @ma.audit(events, decisions).unwrap().overall
  require(
    report.matched == 2 &&
    report.too_far == 2 &&
    report.no_candidate == 1 &&
    report.unknown_group == 1,
    "coverage summary mismatch",
  )
  println("A  Industrial IoT multi-sensor alignment (synthetic)")
  println(
    "   normalized rows: \{normalized.length()} | duplicate t=1040 -> last raw row 3",
  )
  println(
    "   L1 t=1050 -> \{payload[0].unwrap()} (gap 10 ms) | L1 t=1250 -> stale gap 210 ms",
  )
  println(
    "   L2 t=550 -> \{payload[2].unwrap()} | L4 unknown | coverage \{report.matched}/\{report.total}",
  )
  let s = @ma.stream(tolerance=200)
  ignore(s.advance([], [@ma.key(980, group="L1")], through=1000).unwrap())
  let late = [@ma.key(1000, group="L1"), @ma.key(1040, group="L1")]
  let query = [@ma.key(1050, group="L1")]
  require(
    s.advance(query, late, through=1100) == Err(ClosedThrough(1000)),
    "late corrected row was not rejected",
  )
  require(
    s.watermark() == Some(1000) && s.right_size() == 1,
    "rejected batch changed state",
  )
  let retried = s.advance(query, [late[1]], through=1100).unwrap()
  require(
    retried == [Matched({ row: 1, time: 1040, distance: 10, })],
    "retry decisions mismatch",
  )
  let retried_payload = @ma.project(retried, [
    "row0:L1:temp:72.4", "row3:L1:vib:vib=0.31",
  ]).unwrap()
  require(
    retried_payload[0] == Some("row3:L1:vib:vib=0.31"),
    "retry payload row mismatch",
  )
  println(
    "   late corrected 1000 ms -> ClosedThrough(1000) | retry row 1 = \{retried_payload[0].unwrap()}",
  )
}
