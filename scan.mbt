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
/// Expected O(L+R) time. Both inputs must be globally sorted by time.
/// Store row numbers, not candidate objects. -1 denotes an observed group
/// with no eligible row yet. A missing map entry denotes an unknown group.
///
/// Returns `Err(Unsorted(side, row, previous, current))` before producing any
/// partial result when either side regresses. Space is O(L) for the result
/// (and one predecessor row array for `Nearest`). Use `index` when the right
/// table is unordered or queries repeat arbitrarily.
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
  if left.is_empty() {
    return Ok([])
  }
  let positions : Map[String, Int32] = Map([])
  for k in right {
    positions[k.group] = -1
  }
  let result : Array[Decision] = Array::make(left.length(), UnknownGroup)
  let exact = rule.exact
  let nearest = rule.direction == Nearest
  let past = if nearest { Array::make(left.length(), -1) } else { [] }
  if rule.direction != Forward {
    let mut j = 0
    for i, k in left {
      while j < right.length() {
        let r = right[j]
        if r.time > k.time || (!exact && r.time == k.time) {
          break
        }
        positions[r.group] = j
        j += 1
      }
      if positions.get(k.group) is Some(pos) {
        if nearest {
          past[i] = pos
        } else {
          result[i] = select_row(right, k.time, pos, rule)
        }
      }
    }
    if !nearest {
      return Ok(result)
    }
    // Do not let a predecessor masquerade as a successor.
    for group, _ in positions {
      positions[group] = -1
    }
  }
  let mut j = right.length() - 1
  for i = left.length() - 1; i >= 0; i = i - 1 {
    let k = left[i]
    while j >= 0 {
      let r = right[j]
      if r.time < k.time || (!exact && r.time == k.time) {
        break
      }
      positions[r.group] = j
      j -= 1
    }
    if positions.get(k.group) is Some(pos) {
      let prior = if nearest { past[i] } else { -1 }
      let chosen = if prior >= 0 &&
        (
          pos < 0 ||
          distance(k.time, right[prior].time) <=
          distance(k.time, right[pos].time)
        ) {
        prior
      } else {
        pos
      }
      result[i] = select_row(right, k.time, chosen, rule)
    }
  }
  Ok(result)
}

///|
fn select_row(
  right : Array[Key],
  time : Int64,
  pos : Int32,
  rule : Policy,
) -> Decision {
  if pos < 0 {
    return NoCandidate
  }
  let t = right[pos].time
  let hit : Hit = { row: pos, time: t, distance: distance(time, t), }
  classify(hit, rule)
}
