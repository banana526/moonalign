///|
/// Simple exhaustive reference: filter every right row, choose by policy,
/// then apply tolerance. Independent of index binary search and cursor state.
fn brute_lookup(
  right : Array[@moonalign.Key],
  k : @moonalign.Key,
  rule : @moonalign.Policy,
) -> @moonalign.Decision {
  let mut seen_group = false
  let mut past : (Int64, Int32)? = None
  let mut future : (Int64, Int32)? = None
  for row, r in right {
    if r.group != k.group {
      continue
    }
    seen_group = true
    let same = rule.exact && r.time == k.time
    if rule.direction != Forward && (r.time < k.time || same) {
      match past {
        None => past = Some((r.time, row))
        Some((t, old_row)) =>
          if r.time > t || (r.time == t && row > old_row) {
            past = Some((r.time, row))
          }
      }
    }
    if rule.direction != Backward && (r.time > k.time || same) {
      match future {
        None => future = Some((r.time, row))
        Some((t, old_row)) =>
          if r.time < t || (r.time == t && row < old_row) {
            future = Some((r.time, row))
          }
      }
    }
  }
  if !seen_group {
    return UnknownGroup
  }
  let chosen = match rule.direction {
    Backward =>
      match past {
        Some((_, row)) => Some(row)
        None => None
      }
    Forward =>
      match future {
        Some((_, row)) => Some(row)
        None => None
      }
    Nearest =>
      match (past, future) {
        (Some((pt, pr)), Some((ft, fr))) =>
          if @moonalign.distance(k.time, pt) <= @moonalign.distance(k.time, ft) {
            Some(pr)
          } else {
            Some(fr)
          }
        (Some((_, pr)), None) => Some(pr)
        (None, Some((_, fr))) => Some(fr)
        _ => None
      }
  }
  match chosen {
    None => NoCandidate
    Some(row) => {
      let r = right[row]
      let hit : @moonalign.Hit = {
        row,
        time: r.time,
        distance: @moonalign.distance(k.time, r.time),
      }
      match rule.tolerance {
        Some(limit) if hit.distance > limit => TooFar(hit)
        _ => Matched(hit)
      }
    }
  }
}

///|
test "optimized index and cursor agree with exhaustive reference" {
  let lo = -9223372036854775808L
  let hi = 9223372036854775807L
  let right = [
    @moonalign.key(5, group="same"),
    @moonalign.key(5, group="same"),
    @moonalign.key(hi, group="edge"),
    @moonalign.key(lo, group="edge"),
    @moonalign.key(lo, group="edge"),
    @moonalign.key(hi, group="edge"),
    @moonalign.key(2, group="a"),
    @moonalign.key(0, group="a"),
    @moonalign.key(2, group="a"),
    @moonalign.key(-1, group="b"),
  ]
  for i = 0; i < 32; i = i + 1 {
    right.push(
      @moonalign.key((i * 37 % 11 - 5).to_int64(), group=(i % 3).to_string()),
    )
  }
  let queries = [
    @moonalign.key(5, group="same"),
    @moonalign.key(4, group="same"),
    @moonalign.key(lo, group="edge"),
    @moonalign.key(hi, group="edge"),
    @moonalign.key(0, group="edge"),
    @moonalign.key(4, group="missing"),
  ]
  for i = 0; i < 30; i = i + 1 {
    queries.push(@moonalign.key((i - 15).to_int64(), group=(i % 4).to_string()))
  }
  let ix = @moonalign.index(right)
  for dir in [@moonalign.Backward, @moonalign.Forward, @moonalign.Nearest] {
    for exact in [true, false] {
      for
        tolerance in [None, Some(0UL), Some(1UL), Some(18446744073709551615UL)] {
        let rule = @moonalign.policy(direction=dir, exact~, tolerance?)
        let sorted = queries.copy()
        sorted.sort_by(fn(a, b) {
          if a.time == b.time {
            a.group.compare(b.group)
          } else {
            a.time.compare(b.time)
          }
        })
        let expected = sorted.map(fn(q) { brute_lookup(right, q, rule) })
        let indexed = ix.query(sorted, rule~)
        let cursored = ix.cursor(rule~).batch(sorted).unwrap()
        for j, q in sorted {
          let oracle = brute_lookup(right, q, rule)
          assert_true(indexed[j] == oracle)
          assert_true(cursored[j] == oracle)
          assert_true(expected[j] == oracle)
        }
      }
    }
  }
}

///|
test "cursor failed batch is atomic across groups and retry matches fresh" {
  let ix = @moonalign.index([
    @moonalign.key(0, group="a"),
    @moonalign.key(1, group="a"),
    @moonalign.key(2, group="a"),
    @moonalign.key(0, group="b"),
    @moonalign.key(2, group="b"),
  ])
  let rule = @moonalign.policy(direction=Nearest)
  let c = ix.cursor(rule~)
  let first = [@moonalign.key(0, group="a"), @moonalign.key(1, group="a")]
  ignore(c.batch(first).unwrap())
  let bad = [
    @moonalign.key(2, group="a"),
    @moonalign.key(5, group="missing"),
    @moonalign.key(1, group="a"),
  ]
  assert_true(c.batch(bad) == Err(Unsorted("cursor", 2, 2L, 1L)))
  assert_true(c.last_time("a") == Some(1))
  assert_true(c.last_time("missing") == None)
  assert_true(c.batch([]) == Ok([]))
  assert_true(c.last_time("a") == Some(1))
  let retry = [
    @moonalign.key(2, group="a"),
    @moonalign.key(0, group="b"),
    @moonalign.key(2, group="b"),
    @moonalign.key(4, group="missing"),
  ]
  let resumed = c.batch(retry).unwrap()
  let fresh = ix.cursor(rule~)
  ignore(fresh.batch(first).unwrap())
  assert_true(resumed == fresh.batch(retry).unwrap())
  assert_true(c.last_time("a") == Some(2))
  assert_true(c.last_time("b") == Some(2))
  assert_true(c.last_time("missing") == Some(4))
}

///|
test "README minimal example remains executable" {
  let left = [
    @moonalign.key(1),
    @moonalign.key(3),
    @moonalign.key(5),
    @moonalign.key(9),
  ]
  let right = [@moonalign.key(0), @moonalign.key(2), @moonalign.key(4)]
  let rule = @moonalign.policy(tolerance=2)
  let decisions = @moonalign.scan(left, right, rule~).unwrap()
  let humidity = @moonalign.project(decisions, [60, 62, 63]).unwrap()
  assert_true(humidity[0] == Some(60))
  assert_true(humidity[3] == None)
}
