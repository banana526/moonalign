///|
/// Irregular sensor logs. Keep a non-match visible when a reading is stale.
fn sensors() -> Unit {
  let left = [@ma.key(1), @ma.key(3), @ma.key(5), @ma.key(9)]
  let right = [@ma.key(0), @ma.key(2), @ma.key(4)]
  let rule = @ma.policy(tolerance=2)
  let result = @ma.scan(left, right, rule~).unwrap()
  let values = @ma.project(result, [60, 62, 63]).unwrap()
  println("1  Sensor fusion | humidity (max age 2 s)")
  for i, k in left {
    let value = match values[i] {
      Some(v) => "\{v}%"
      None => "stale"
    }
    println("   t=\{k.time}s   \{value}")
  }
}

///|
/// Quotes arriving at the trade tick are excluded for strict causality.
fn trades() -> Unit {
  let quotes = [
    @ma.key(8, group="A"),
    @ma.key(10, group="A"),
    @ma.key(9, group="B"),
  ]
  let trades = [@ma.key(10, group="A"), @ma.key(10, group="B")]
  let matches = @ma.index(quotes).query(trades, rule=@ma.policy(exact=false))
  let prices = @ma.project(matches, [101, 109, 205]).unwrap()
  println("2  Before trade | A=\{prices[0].unwrap()} B=\{prices[1].unwrap()}")
}

///|
/// Summarize CPU samples before an incident without using later samples.
fn incident() -> Unit {
  let ticks = [@ma.key(1), @ma.key(2), @ma.key(3), @ma.key(4)]
  let stats = @ma.index(ticks)
    .metrics([Some(20.0), Some(80.0), Some(60.0), Some(99.0)])
    .unwrap()
  let m = stats.measure(@ma.key(4), @ma.window(before=2, include_end=false))
  let peak = m.maximum.unwrap()
  println(
    "3  CPU in [2,4) | mean=\{m.mean.unwrap()}% peak=\{peak.value}% at t=\{peak.time}",
  )
}

///|
/// Interpolate small gaps only; never fabricate points inside an outage.
fn lab() -> Unit {
  let targets = @ma.grid(start=0, end=6, step=1, limit=7).unwrap()
  let lab = @ma.index([@ma.key(0), @ma.key(2), @ma.key(6)])
  let out = lab
    .resample(targets, [Some(1.0), Some(5.0), Some(9.0)], max_gap=2)
    .unwrap()
  println(
    "4  Lab | t=1 estimate=\{out[1].value().unwrap()} | t=3 missing=\{out[3].value() == None}",
  )
}

///|
/// Device A is silent. Increasing the threshold cannot recover its events.
fn service() -> Unit {
  let history = [@ma.key(0, group="B"), @ma.key(7, group="B")]
  let probes = [
    @ma.key(1, group="B"),
    @ma.key(3, group="B"),
    @ma.key(8, group="A"),
  ]
  let ix = @ma.index(history)
  let c = ix.calibrate(probes)
  let selected = ix.query(probes, rule=@ma.policy(tolerance=2))
  let report = @ma.audit(probes, selected).unwrap().overall
  println(
    "5  Telemetry | accepted=\{report.matched}/\{report.total} stale=\{report.too_far} absent=\{c.unavailable}",
  )
}

///|
/// Right-only epochs still affect the next batch.
fn conveyor() -> Unit {
  let stream = @ma.stream(tolerance=3)
  ignore(stream.advance([], [@ma.key(3), @ma.key(5)], through=5).unwrap())
  let batch = stream.advance([@ma.key(6), @ma.key(9)], [], through=9).unwrap()
  let row = batch[0].row().unwrap()
  println(
    "6  Conveyor | t=6 uses row \{row} | t=9 expired=\{batch[1].row() == None}",
  )
}

///|
/// A received timestamp may look fresh until the source clock is corrected.
fn delayed_device() -> Unit {
  let clocks : Map[String, @ma.Clock] = Map([])
  clocks["A"] = { unit: Seconds, offset: -20, }
  clocks["B"] = { unit: Milliseconds, offset: -80, }
  let raw = [
    @ma.key(1, group="A"),
    @ma.key(1080, group="B"),
    @ma.key(1120, group="B"),
  ]
  let readings = @ma.normalize_groups(raw, clocks, target=Milliseconds).unwrap()
  let events = [@ma.key(1080, group="A"), @ma.key(1080, group="B")]
  let s = @ma.stream(tolerance=100)
  ignore(s.advance([], [readings[0]], through=1000).unwrap())
  // Quarantine the late row and retry the original queries against fresh data.
  guard s.advance(events, [readings[1], readings[2]], through=1100)
    is Err(ClosedThrough(1000)) else {
    abort("expected a closed watermark")
  }
  let accepted = s.advance(events, [readings[2]], through=1100).unwrap()
  let ids = @ma.project(accepted, ["A1", "B2"]).unwrap()
  println(
    "7  Clocks | late B1 at \{readings[1].time} ms | retry=\{ids[0].unwrap()},\{ids[1].unwrap()}",
  )
}

///|
fn main {
  sensors()
  trades()
  incident()
  lab()
  service()
  conveyor()
  delayed_device()
}
