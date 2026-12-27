///|
/// Coverage and lag statistics. Percentiles are nearest-rank over accepted
/// rows only. No observations means None, distinct from an exact zero lag.
#derive(Eq, Debug)
pub(all) struct Summary {
  total : Int32
  matched : Int32
  exact : Int32
  past : Int32
  future : Int32
  unknown_group : Int32
  no_candidate : Int32
  too_far : Int32
  p50 : UInt64?
  p95 : UInt64?
  worst : UInt64?
}

///|
/// Fraction of all left rows with a usable match.
pub fn Summary::coverage(self : Summary) -> Double? {
  if self.total == 0 {
    None
  } else {
    Some(self.matched.to_double() / self.total.to_double())
  }
}

///|
/// Summaries follow first appearance order of the left groups.
#derive(Eq, Debug)
pub(all) struct Report {
  overall : Summary
  groups : Array[(String, Summary)]
}

///|
priv struct Counter {
  mut past : Int32
  mut future : Int32
  mut exact : Int32
  mut unknown : Int32
  mut missing : Int32
  mut rejected : Int32
  gaps : Array[UInt64]
}

///|
fn counter() -> Counter {
  {
    past: 0,
    future: 0,
    exact: 0,
    unknown: 0,
    missing: 0,
    rejected: 0,
    gaps: [],
  }
}

///|
fn Counter::observe(self : Counter, k : Key, result : Decision) -> Unit {
  match result {
    Matched(h) => {
      self.gaps.push(h.distance)
      if h.time == k.time {
        self.exact += 1
      } else if h.time < k.time {
        self.past += 1
      } else {
        self.future += 1
      }
    }
    TooFar(_) => self.rejected += 1
    NoCandidate => self.missing += 1
    UnknownGroup => self.unknown += 1
  }
}

///|
fn rank(values : Array[UInt64], percentile : Int64) -> UInt64? {
  if values.is_empty() {
    return None
  }
  let n = values.length().to_int64()
  let index = (n * percentile - 1L) / 100L
  Some(values[index.to_int()])
}

///|
fn Counter::finish(self : Counter) -> Summary {
  self.gaps.sort()
  let matched = self.gaps.length()
  {
    total: matched + self.unknown + self.missing + self.rejected,
    matched,
    exact: self.exact,
    past: self.past,
    future: self.future,
    unknown_group: self.unknown,
    no_candidate: self.missing,
    too_far: self.rejected,
    p50: rank(self.gaps, 50),
    p95: rank(self.gaps, 95),
    worst: rank(self.gaps, 100),
  }
}

///|
/// Supply the exact left keys used for the join, in the same order.
pub fn audit(
  left : Array[Key],
  results : Array[Decision],
) -> Result[Report, Problem] {
  if left.length() != results.length() {
    return Err(LengthMismatch(left.length(), results.length()))
  }
  let overall = counter()
  let by_group : Map[String, Counter] = Map([])
  let order = []
  for i, k in left {
    overall.observe(k, results[i])
    let group = by_group.get_or_init(k.group, fn() {
      order.push(k.group)
      counter()
    })
    group.observe(k, results[i])
  }
  let groups = order.map(fn(name) { (name, by_group[name].finish()) })
  Ok({ overall: overall.finish(), groups, })
}

///|
/// Gather arbitrary payloads. A rejected candidate never leaks into output.
/// For Stream decisions pass the history covering the global row numbers.
pub fn[T] project(
  results : Array[Decision],
  values : Array[T],
) -> Result[Array[T?], Problem] {
  let out = []
  for i, result in results {
    match result.row() {
      Some(j) => {
        if j < 0 || j >= values.length() {
          return Err(InvalidRow(i, j))
        }
        out.push(Some(values[j]))
      }
      None => out.push(None)
    }
  }
  Ok(out)
}
