///|
priv struct Rng {
  mut state : Int64
}

///|
fn Rng::next(self : Rng) -> Int32 {
  self.state = (self.state * 1103515245L + 12345L) % 2147483648L
  (self.state / 65536L).to_int()
}

///|
fn group_name(r : Int32, count : Int32) -> String {
  "g" + (r % count).to_string()
}

///|
fn generate(scenario : Int32, n : Int32) -> (Array[@ma.Key], Array[@ma.Key]) {
  let rng = { state: 526L + scenario.to_int64() * 97L, }
  let left = []
  let right = []
  for i = 0; i < n; i = i + 1 {
    let r = rng.next()
    match scenario {
      0 => {
        right.push(@ma.key(i.to_int64() * 2L))
        left.push(@ma.key(i.to_int64() * 2L + 1L))
      }
      1 | 5 => {
        right.push(@ma.key(i.to_int64() * 2L, group=group_name(r, 32)))
        left.push(
          @ma.key(i.to_int64() * 2L + 1L, group=group_name(rng.next(), 32)),
        )
      }
      2 => {
        let group = group_name(i / 2, 32)
        right.push(@ma.key((i / 2).to_int64() * 4L, group~))
        left.push(@ma.key((i / 2).to_int64() * 4L + (i % 2).to_int64(), group~))
      }
      3 => {
        right.push(@ma.key(i.to_int64() * 2L, group=group_name(r, 32)))
        left.push(
          @ma.key(i.to_int64() * 2L + 1L, group=group_name(rng.next(), 40)),
        )
      }
      _ => {
        let right_group = if r % 10 < 8 { "hot" } else { group_name(r, 15) }
        let lr = rng.next()
        let left_group = if lr % 10 < 8 { "hot" } else { group_name(lr, 15) }
        right.push(@ma.key(i.to_int64() * 2L, group=right_group))
        left.push(@ma.key(i.to_int64() * 2L + 1L, group=left_group))
      }
    }
  }
  if scenario == 5 {
    let mut i = 0
    while i + 1 < right.length() {
      let tmp = right[i]
      right[i] = right[i + 1]
      right[i + 1] = tmp
      i += 2
    }
  }
  (left, right)
}

///|
fn median_ms(f : () -> Int32) -> (Double, Double) {
  let expected = f()
  let elapsed = []
  for _ in 0..<7 {
    let start = @timer.monotonic_clock_start()
    let actual = f()
    elapsed.push(@timer.monotonic_clock_end(start))
    guard actual == expected else { abort("unstable checksum") }
  }
  elapsed.sort_by(fn(a, b) { a.compare(b) })
  (elapsed[3] / 1000.0, (elapsed[6] - elapsed[0]) / 1000.0)
}

///|
fn checksum(rows : Array[@ma.Decision]) -> Int32 {
  let mut sum = 0
  for d in rows {
    sum += d.row().unwrap_or(-1) % 997
  }
  sum
}

///|
fn keys_checksum(left : Array[@ma.Key], right : Array[@ma.Key]) -> Int32 {
  let mut sum = 0
  for k in left {
    sum += (k.time % 997L).to_int() + k.group.length()
  }
  for k in right {
    sum += (k.time % 997L).to_int() + k.group.length()
  }
  sum
}

///|
fn history_data(n : Int32) -> (Array[@ma.Revision], Array[@ma.Key]) {
  let rng = { state: 526L + 900L * 97L, }
  let span = n.to_int64() * 3L + 1L
  let revisions : Array[@ma.Revision] = []
  for i = 0; i < n; i = i + 1 {
    let high = rng.next().to_int64()
    let low = rng.next().to_int64()
    let event = (high * 32768L + low) % span
    let delay = (rng.next() % 500).to_int64()
    revisions.push({
      event: @ma.key(event, group=group_name(i, 32)),
      published: event + delay,
    })
  }
  let queries : Array[@ma.Key] = []
  for i = 0; i < n / 2 + 1; i = i + 1 {
    let high = rng.next().to_int64()
    let low = rng.next().to_int64()
    let tick = (high * 32768L + low) % span
    queries.push(@ma.key(tick, group=group_name(rng.next(), 40)))
  }
  (revisions, queries)
}

///|
fn brute_history_row(revisions : Array[@ma.Revision], k : @ma.Key) -> Int32 {
  let mut best = -1
  for i, r in revisions {
    if r.event.group != k.group || r.event.time > k.time || r.published > k.time {
      continue
    }
    if best < 0 ||
      r.event.time > revisions[best].event.time ||
      (
        r.event.time == revisions[best].event.time &&
        r.published >= revisions[best].published
      ) {
      best = i
    }
  }
  best
}

///|
fn stream_batches(
  left : Array[@ma.Key],
  right : Array[@ma.Key],
) -> Array[(Array[@ma.Key], Array[@ma.Key], Int64)] {
  let chunks = 5
  let size = (left.length() + chunks - 1) / chunks
  let batches : Array[(Array[@ma.Key], Array[@ma.Key], Int64)] = []
  let mut start = 0
  while start < left.length() {
    let end = if start + size < left.length() {
      start + size
    } else {
      left.length()
    }
    let l = []
    let r = []
    for i = start; i < end; i = i + 1 {
      l.push(left[i])
      r.push(right[i])
    }
    batches.push((l, r, l[l.length() - 1].time))
    start = end
  }
  batches
}

///|
fn run_stream(
  batches : Array[(Array[@ma.Key], Array[@ma.Key], Int64)],
) -> Array[@ma.Decision] {
  let s = @ma.stream()
  let all = []
  for b in batches {
    let (l, r, through) = b
    let out = s.advance(l, r, through~).unwrap()
    for d in out {
      all.push(d)
    }
  }
  all
}

///|
fn print_metric_row(
  label : String,
  n : Int32,
  gen : (Double, Double),
  build : (Double, Double),
  scan : (Double, Double),
  indexed : (Double, Double),
  cursor : (Double, Double),
) -> Unit {
  let scan_text = if scan.0 < 0.0 { "n/a" } else { "\{scan.0} (\{scan.1})" }
  println(
    "\{label} | \{n} | gen \{gen.0} (\{gen.1}) | build \{build.0} (\{build.1}) | scan \{scan_text} | index \{indexed.0} (\{indexed.1}) | cursor \{cursor.0} (\{cursor.1})",
  )
}

///|
fn main {
  let full = @env.args().any(fn(a) { a == "--full" })
  let sizes = if full { [1000, 10000, 100000] } else { [1000, 10000] }
  println(
    "mode=\{if full { "full" } else { "quick" }} | base seed=526 | median ms (min-max spread) | 1 warm-up + 7 runs",
  )
  println("scenario | n | gen | build | scan | index | cursor")
  let rule = @ma.policy(direction=Nearest)
  for
    (scenario, name) in [
      (0, "single"),
      (1, "multi32"),
      (2, "duplicates32"),
      (3, "missing40"),
      (4, "hotspot16"),
      (5, "unsorted32"),
    ] {
    for n in sizes {
      let (left, right) = generate(scenario, n)
      let ix = @ma.index(right)
      let expected = ix.query(left, rule~)
      guard expected == ix.cursor(rule~).batch(left).unwrap() else {
        abort("cursor disagree: \{name} \{n}")
      }
      if scenario != 5 {
        guard expected == @ma.scan(left, right, rule~).unwrap() else {
          abort("scan disagree: \{name} \{n}")
        }
      }
      let gen = median_ms(fn() {
        let (l, r) = generate(scenario, n)
        keys_checksum(l, r)
      })
      let build = median_ms(fn() { @ma.index(right).size })
      let scan = if scenario == 5 {
        (-1.0, 0.0)
      } else {
        median_ms(fn() { checksum(@ma.scan(left, right, rule~).unwrap()) })
      }
      let indexed = median_ms(fn() { checksum(ix.query(left, rule~)) })
      let cursor = median_ms(fn() {
        checksum(ix.cursor(rule~).batch(left).unwrap())
      })
      print_metric_row(name, n, gen, build, scan, indexed, cursor)
    }
  }
  println("--- directions (Index.query / Cursor.batch) ---")
  for (scenario, name) in [(1, "multi32"), (2, "duplicates32")] {
    let n = if full { 100000 } else { 10000 }
    let (left, right) = generate(scenario, n)
    let ix = @ma.index(right)
    for
      (dir, label) in [
        (@ma.Backward, "Backward"),
        (@ma.Forward, "Forward"),
        (@ma.Nearest, "Nearest"),
      ] {
      let rule = @ma.policy(direction=dir)
      let expected = ix.query(left, rule~)
      guard expected == @ma.scan(left, right, rule~).unwrap() &&
        expected == ix.cursor(rule~).batch(left).unwrap() else {
        abort("direction disagree: \{name} \{label}")
      }
      let indexed = median_ms(fn() { checksum(ix.query(left, rule~)) })
      let cursor = median_ms(fn() {
        checksum(ix.cursor(rule~).batch(left).unwrap())
      })
      println(
        "\{name} | \{n} | \{label} | index \{indexed.0} (\{indexed.1}) | cursor \{cursor.0} (\{cursor.1})",
      )
    }
  }
  println("--- stream batches ---")
  for n in sizes {
    let (left, right) = generate(1, n)
    let batches = stream_batches(left, right)
    let streamed = run_stream(batches)
    guard streamed == @ma.scan(left, right, rule=@ma.policy()).unwrap() else {
      abort("stream disagree: \{n}")
    }
    let timing = median_ms(fn() { checksum(run_stream(batches)) })
    println("stream | \{n} | median \{timing.0} ms (spread \{timing.1})")
  }
  println("--- history ---")
  for n in sizes {
    let (revisions, queries) = history_data(n)
    let h = @ma.history(revisions)
    let got = h.query(queries)
    if n <= 2000 {
      for i, q in queries {
        guard got[i].row().unwrap_or(-1) == brute_history_row(revisions, q) else {
          abort("history disagree: \{n}")
        }
      }
    }
    let build = median_ms(fn() { @ma.history(revisions).size })
    let query = median_ms(fn() { checksum(h.query(queries)) })
    println(
      "history | \{n} | build \{build.0} (\{build.1}) | query \{query.0} (\{query.1}) | checksum \{checksum(got)}",
    )
  }
}
