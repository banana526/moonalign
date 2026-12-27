///|
fn median(name : String, f : () -> Int32) -> Unit {
  let expected = f()
  let elapsed = []
  for _ in 0..<7 {
    let start = @timer.monotonic_clock_start()
    let actual = f()
    elapsed.push(@timer.monotonic_clock_end(start))
    guard actual == expected else { abort("unstable checksum") }
  }
  elapsed.sort_by(fn(a, b) { a.compare(b) })
  println("\{name} | median \{elapsed[3]/1000.0} ms | checksum \{expected}")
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
fn main {
  let n = 100000
  let right = Array::makei(n, fn(i) {
    @ma.key((i * 3).to_int64(), group=(i % 32).to_string())
  })
  let left = Array::makei(n, fn(i) {
    @ma.key((i * 3 + 1).to_int64(), group=((i + 11) % 32).to_string())
  })
  let ix = @ma.index(right)
  let p = @ma.policy(direction=Nearest)
  let indexed = ix.query(left, rule=p)
  guard indexed == @ma.scan(left, right, rule=p).unwrap() &&
    indexed == ix.cursor(rule=p).batch(left).unwrap() else {
    abort("algorithms disagree")
  }
  println(
    "Nearest | 100000 probes x 100000 records | 32 groups | 1 warm-up + 7 timed",
  )
  median("build", fn() { @ma.index(right).size })
  median("scan", fn() { checksum(@ma.scan(left, right, rule=p).unwrap()) })
  median("lookup", fn() { checksum(ix.query(left, rule=p)) })
  median("cursor", fn() { checksum(ix.cursor(rule=p).batch(left).unwrap()) })
}
