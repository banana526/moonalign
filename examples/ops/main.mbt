///|
fn require(ok : Bool, message : String) -> Unit {
  guard ok else { abort(message) }
}

///|
priv struct Monitor {
  cpu : Double?
  mem : Double?
  resp : Double?
}

///|
/// Synthetic server diagnostics: pre-incident snapshots, missing samples,
/// rolling windows, stale tolerance checks and stream/batch consistency.
fn main {
  let keys = [
    @ma.key(0, group="A"),
    @ma.key(1, group="B"),
    @ma.key(2, group="A"),
    @ma.key(3, group="C"),
    @ma.key(4, group="A"),
    @ma.key(5, group="B"),
    @ma.key(6, group="A"),
    @ma.key(7, group="C"),
    @ma.key(9, group="B"),
    @ma.key(10, group="A"),
  ]
  let samples : Array[Monitor] = [
    { cpu: Some(30.0), mem: Some(40.0), resp: Some(100.0), },
    { cpu: Some(20.0), mem: Some(30.0), resp: Some(90.0), },
    { cpu: Some(50.0), mem: Some(45.0), resp: Some(120.0), },
    { cpu: Some(35.0), mem: Some(42.0), resp: Some(105.0), },
    { cpu: None, mem: Some(50.0), resp: Some(130.0), },
    { cpu: Some(40.0), mem: None, resp: Some(110.0), },
    { cpu: Some(90.0), mem: Some(70.0), resp: None, },
    { cpu: Some(70.0), mem: Some(60.0), resp: Some(180.0), },
    { cpu: Some(60.0), mem: Some(55.0), resp: Some(150.0), },
    { cpu: Some(95.0), mem: Some(80.0), resp: Some(200.0), },
  ]
  let events = [
    @ma.key(0, group="B"),
    @ma.key(4, group="C"),
    @ma.key(4, group="D"),
    @ma.key(8, group="A"),
    @ma.key(12, group="B"),
    @ma.key(20, group="B"),
  ]
  let rule = @ma.policy(tolerance=3)
  let ix = @ma.index(keys)
  let indexed = ix.query(events, rule~)
  let scanned = @ma.scan(events, keys, rule~).unwrap()
  require(indexed == scanned, "index and scan disagree")
  require(
    indexed ==
    [
      NoCandidate,
      Matched({ row: 3, time: 3, distance: 1, }),
      UnknownGroup,
      Matched({ row: 6, time: 6, distance: 2, }),
      Matched({ row: 8, time: 9, distance: 3, }),
      TooFar({ row: 8, time: 9, distance: 11, }),
    ],
    "diagnostic decisions mismatch",
  )
  let s = @ma.stream(tolerance=3)
  let streamed = []
  for
    b in [
      (
        [events[0], events[1], events[2]],
        [keys[0], keys[1], keys[2], keys[3], keys[4]],
        4L,
      ),
      (
        [events[3], events[4]],
        [keys[5], keys[6], keys[7], keys[8], keys[9]],
        12L,
      ),
      ([events[5]], [], 20L),
    ] {
    let (left, right, through) = b
    let out = s.advance(left, right, through~).unwrap()
    for d in out {
      streamed.push(d)
    }
  }
  require(streamed == indexed, "stream and batch disagree")
  let cpu_values = samples.map(fn(m) { m.cpu })
  let metrics = ix.metrics(cpu_values).unwrap()
  let stats = metrics.measure(
    @ma.key(8, group="A"),
    @ma.window(before=6, include_end=false),
  )
  require(
    stats.count == 2 &&
    stats.skipped == 1 &&
    stats.mean == Some(70.0) &&
    stats.variance == Some(400.0) &&
    stats.minimum.unwrap().row == 2 &&
    stats.maximum.unwrap().row == 6,
    "rolling metrics mismatch",
  )
  let report = @ma.audit(events, indexed).unwrap().overall
  let missing_cpu = samples.filter(fn(m) { m.cpu == None }).length()
  let missing_mem = samples.filter(fn(m) { m.mem == None }).length()
  let missing_resp = samples.filter(fn(m) { m.resp == None }).length()
  require(
    missing_cpu == 1 && missing_mem == 1 && missing_resp == 1,
    "missing sample count",
  )
  println("C  Server fault diagnostics and monitoring (synthetic)")
  println(
    "   fault t=8 A -> row 6 (t=6, gap 2 ms) | fault t=12 B boundary -> row 8 (gap 3 ms)",
  )
  println(
    "   rolling [2,8) CPU: count=\{stats.count} skipped=\{stats.skipped} mean=\{stats.mean.unwrap()} variance=\{stats.variance.unwrap()}",
  )
  println(
    "   stale t=20 B -> TooFar gap 11 ms | coverage \{report.matched}/\{report.total} | stream == scan == index: true",
  )
  println(
    "   quality: missing CPU=\{missing_cpu}, memory=\{missing_mem}, response=\{missing_resp}, unknown groups=\{report.unknown_group}",
  )
}
