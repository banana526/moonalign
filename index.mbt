///|
/// Snapshot of right keys, sorted within each group. Payloads stay with the caller.
pub struct Index {
  priv groups : Map[String, Array[Record]]
  size : Int32
}

///|
/// Accept unordered input and resolve duplicates by original row order.
pub fn index(right : Array[Key]) -> Index {
  let groups : Map[String, Array[Record]] = Map([])
  for row, k in right {
    let bucket = groups.get_or_init(k.group, fn() { [] })
    bucket.push({ row, time: k.time, })
  }
  for _, bucket in groups {
    bucket.sort_by(fn(a, b) {
      if a.time == b.time {
        a.row.compare(b.row)
      } else {
        a.time.compare(b.time)
      }
    })
  }
  { groups, size: right.length(), }
}

///|
/// Return the first index >= time, or > time when strict.
fn bound(rows : Array[Record], time : Int64, strict~ : Bool) -> Int32 {
  let mut lo = 0
  let mut hi = rows.length()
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
