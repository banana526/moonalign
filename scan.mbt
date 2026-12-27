///|
/// Invalid inputs are rejected before a partial result can escape.
#derive(Eq, Debug)
pub(all) enum Problem {
  Unsorted(String, Int32, Int64, Int64)
  LengthMismatch(Int32, Int32)
  InvalidRow(Int32, Int32)
  ClosedThrough(Int64)
  NotReady(Int64)
  InvalidGrid
  RowLimit
}

///|
fn validate_order(
  keys : Array[Key],
  side : String,
  previous : Int64?,
) -> Problem? {
  let mut last = previous
  for i, k in keys {
    if last is Some(t) && t > k.time {
      return Some(Unsorted(side, i, t, k.time))
    }
    last = Some(k.time)
  }
  None
}

///|
/// Ascending sweep retains the last eligible row per group.
fn predecessors(
  left : Array[Key],
  right : Array[Key],
  exact : Bool,
) -> Array[Record?] {
  let latest : Map[String, Record] = Map([])
  let mut j = 0
  left.map(fn(k) {
    while j < right.length() {
      let r = right[j]
      if r.time > k.time || (!exact && r.time == k.time) {
        break
      }
      latest[r.group] = { time: r.time, row: j, }
      j += 1
    }
    latest.get(k.group)
  })
}

///|
/// A reverse sweep naturally selects the first eligible duplicate.
fn successors(
  left : Array[Key],
  right : Array[Key],
  exact : Bool,
) -> Array[Record?] {
  let next : Map[String, Record] = Map([])
  let mut j = right.length() - 1
  let result = Array::make(left.length(), None)
  for i = left.length() - 1; i >= 0; i = i - 1 {
    let k = left[i]
    while j >= 0 {
      let r = right[j]
      if r.time < k.time || (!exact && r.time == k.time) {
        break
      }
      next[r.group] = { time: r.time, row: j, }
      j -= 1
    }
    result[i] = next.get(k.group)
  }
  result
}

///|
/// Expected linear time. Both arrays must be globally nondecreasing in time.
pub fn scan(
  left : Array[Key],
  right : Array[Key],
  rule~ : Policy = policy(),
) -> Result[Array[Decision], Problem] {
  if validate_order(left, "left", None) is Some(err) {
    return Err(err)
  }
  if validate_order(right, "right", None) is Some(err) {
    return Err(err)
  }
  let groups : Map[String, Bool] = Map([])
  for k in right {
    groups[k.group] = true
  }
  let past = if rule.direction != Forward {
    predecessors(left, right, rule.exact)
  } else {
    []
  }
  let future = if rule.direction != Backward {
    successors(left, right, rule.exact)
  } else {
    []
  }
  Ok(
    Array::makei(left.length(), fn(i) {
      let k = left[i]
      if !groups.contains(k.group) {
        UnknownGroup
      } else {
        let a = if past.is_empty() { None } else { past[i] }
        let b = if future.is_empty() { None } else { future[i] }
        decide(k.time, a, b, rule)
      }
    }),
  )
}
