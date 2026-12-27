///|
/// Stateful probing of a fixed index with nondecreasing times per group.
/// Different groups may advance independently. Unlike Stream, future rows
/// are known, so all three policies are supported.
pub struct Cursor {
  priv source : Index
  priv positions : Map[String, Position]
  priv rule : Policy
}

///|
priv struct Position {
  time : Int64
  first_equal_or_after : Int32
  first_after : Int32
}

///|
/// Start an independent traversal. The source index may be shared.
pub fn Index::cursor(self : Index, rule~ : Policy = policy()) -> Cursor {
  { source: self, positions: Map([]), rule, }
}

///|
/// Rewind a single group, e.g. to replay one partition.
pub fn Cursor::rewind(self : Cursor, group : String) -> Unit {
  self.positions.remove(group)
}

///|
/// Position after the most recent accepted input, including unsuccessful lookups.
pub fn Cursor::last_time(self : Cursor, group : String) -> Int64? {
  match self.positions.get(group) {
    Some(p) => Some(p.time)
    None => None
  }
}

///|
fn advance_position(
  rows : Array[Record],
  t : Int64,
  old : Position?,
) -> Position {
  let mut first = 0
  if old is Some(p) {
    if t == p.time {
      return p
    }
    first = p.first_after
  }
  while first < rows.length() && rows[first].time < t {
    first += 1
  }
  let mut end = first
  while end < rows.length() && rows[end].time == t {
    end += 1
  }
  { time: t, first_equal_or_after: first, first_after: end, }
}

///|
fn probe_position(
  rows : Array[Record],
  pos : Position,
  rule : Policy,
) -> Decision {
  let lo = pos.first_equal_or_after
  let hi = pos.first_after
  let prev = if rule.exact { hi - 1 } else { lo - 1 }
  let next = if rule.exact { lo } else { hi }
  decide(pos.time, at(rows, prev), at(rows, next), rule)
}

///|
/// A failed batch changes no group positions. Error row is batch-local.
/// Across successful calls each group scans every right record at most once.
pub fn Cursor::batch(
  self : Cursor,
  left : Array[Key],
) -> Result[Array[Decision], Problem] {
  let staged : Map[String, Position] = Map([])
  let output = []
  for i, k in left {
    let old = match staged.get(k.group) {
      None => self.positions.get(k.group)
      p => p
    }
    if old is Some(p) && k.time < p.time {
      return Err(Unsorted("cursor", i, p.time, k.time))
    }
    match self.source.groups.get(k.group) {
      Some(rows) => {
        let pos = advance_position(rows, k.time, old)
        staged[k.group] = pos
        output.push(probe_position(rows, pos, self.rule))
      }
      None => {
        staged[k.group] = {
          time: k.time,
          first_equal_or_after: 0,
          first_after: 0,
        }
        output.push(UnknownGroup)
      }
    }
  }
  for group, p in staged {
    self.positions[group] = p
  }
  Ok(output)
}
