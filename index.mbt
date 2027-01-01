///|
/// Snapshot of right keys, sorted within each group. Payloads stay with the caller.
pub struct Index {
  priv groups : Map[String, Array[Record]]
  size : Int32
}

///|
/// Accept unordered input and resolve duplicates by original row order.
///
/// Builds a per-group snapshot sorted by `(time, original row)`. Original
/// row numbers are preserved for `Hit.row` and payload projection. Time is
/// O(R log R) for unsorted input (already ordered groups skip sorting), space
/// is O(R); the returned `Index` is read-only and can be shared by queries
/// and cursors.
pub fn index(right : Array[Key]) -> Index {
  let groups : Map[String, Array[Record]] = Map([])
  for row, k in right {
    let bucket = groups.get_or_init(k.group, fn() { [] })
    bucket.push({ row, time: k.time, })
  }
  for _, bucket in groups {
    sort_bucket(bucket)
  }
  { groups, size: right.length(), }
}

///|
fn sort_bucket(bucket : Array[Record]) -> Unit {
  let mut ordered = true
  for i = 1; i < bucket.length(); i = i + 1 {
    if bucket[i - 1].time > bucket[i].time {
      ordered = false
      break
    }
  }
  if !ordered {
    bucket.sort_by(fn(a, b) {
      if a.time == b.time {
        a.row.compare(b.row)
      } else {
        a.time.compare(b.time)
      }
    })
  }
}

///|
/// Return the first index >= time, or > time when strict.
fn bound_range(
  rows : Array[Record],
  time : Int64,
  strict~ : Bool,
  lo~ : Int32,
  hi~ : Int32,
) -> Int32 {
  let mut lo = lo
  let mut hi = hi
  while lo < hi {
    let mid = lo + (hi - lo) / 2
    let t = rows[mid].time
    if t < time || (strict && t == time) {
      lo = mid + 1
    } else {
      hi = mid
    }
  }
  lo
}

///|
fn bound(rows : Array[Record], time : Int64, strict~ : Bool) -> Int32 {
  bound_range(rows, time, strict~, lo=0, hi=rows.length())
}

///|
fn at(rows : Array[Record], pos : Int32) -> Record? {
  if pos < 0 || pos >= rows.length() {
    None
  } else {
    Some(rows[pos])
  }
}

///|
/// Query in arbitrary order with logarithmic cost in the group size.
pub fn Index::lookup(
  self : Index,
  k : Key,
  rule~ : Policy = policy(),
) -> Decision {
  guard self.groups.get(k.group) is Some(rows) else { return UnknownGroup }
  if rule.direction == Nearest {
    let pos = bound(rows, k.time, strict=!rule.exact)
    let mut past_pos = pos - 1
    let future_pos = pos
    if rule.exact {
      if pos < rows.length() && rows[pos].time == k.time {
        past_pos = bound_range(
            rows,
            k.time,
            strict=true,
            lo=pos + 1,
            hi=rows.length(),
          ) -
          1
      }
    } else if pos > 0 && rows[pos - 1].time == k.time {
      past_pos = bound_range(rows, k.time, strict=false, lo=0, hi=pos) - 1
    }
    return decide(k.time, at(rows, past_pos), at(rows, future_pos), rule)
  }
  let past = if rule.direction == Forward {
    None
  } else {
    at(rows, bound(rows, k.time, strict=rule.exact) - 1)
  }
  let future = if rule.direction == Backward {
    None
  } else {
    at(rows, bound(rows, k.time, strict=!rule.exact))
  }
  decide(k.time, past, future, rule)
}

///|
/// One decision per query in the original order.
pub fn Index::query(
  self : Index,
  left : Array[Key],
  rule~ : Policy = policy(),
) -> Array[Decision] {
  left.map(fn(k) { self.lookup(k, rule~) })
}
