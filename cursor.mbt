///|
/// Stateful probing of a fixed index with nondecreasing times per group.
/// Different groups may advance independently. Unlike Stream, future rows
/// are known, so all three policies are supported.
struct Cursor {
  source : Index
  positions : Map[String, Position]
  rule : Policy
}

///|
priv struct Position {
  time : Int64
  first_equal_or_after : Int32
  first_after : Int32
}

///|
/// Start an independent traversal. The source index may be shared.
///
/// Within one group, batch query times must be nondecreasing; different
/// groups may advance independently. Successful batches scan each right row
/// at most once per group across calls (amortized O(L+R)); space is O(groups).
/// Call `rewind(group)` to replay one partition from its beginning.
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
priv struct Slot {
  rows : Array[Record]?
  mut has : Bool
  mut time : Int64
  mut first_equal_or_after : Int32
  mut first_after : Int32
}

///|
fn Slot::new(rows : Array[Record]?, old : Position?) -> Slot {
  match old {
    Some(p) =>
      {
        rows,
        has: true,
        time: p.time,
        first_equal_or_after: p.first_equal_or_after,
        first_after: p.first_after,
      }
    None =>
      { rows, has: false, time: 0L, first_equal_or_after: 0, first_after: 0, }
  }
}

///|
fn advance_slot(slot : Slot, rows : Array[Record], t : Int64) -> Unit {
  if slot.has && t == slot.time {
    return
  }
  let mut first = if slot.has { slot.first_after } else { 0 }
  while first < rows.length() && rows[first].time < t {
    first += 1
  }
  let mut end = first
  while end < rows.length() && rows[end].time == t {
    end += 1
  }
  slot.has = true
  slot.time = t
  slot.first_equal_or_after = first
  slot.first_after = end
}

///|
fn probe_slot(rows : Array[Record], slot : Slot, rule : Policy) -> Decision {
  let lo = slot.first_equal_or_after
  let hi = slot.first_after
  let prev = if rule.exact { hi - 1 } else { lo - 1 }
  let next = if rule.exact { lo } else { hi }
  decide(slot.time, at(rows, prev), at(rows, next), rule)
}

///|
/// A failed batch changes no group positions. Error row is batch-local.
/// Across successful calls each group scans every right record at most once.
pub fn Cursor::batch(
  self : Cursor,
  left : Array[Key],
) -> Result[Array[Decision], Problem] {
  let staged : Map[String, Slot] = Map([])
  let output = []
  for i, k in left {
    let slot = match staged.get(k.group) {
      Some(s) => s
      None => {
        let s = Slot::new(
          self.source.groups.get(k.group),
          self.positions.get(k.group),
        )
        staged[k.group] = s
        s
      }
    }
    if slot.has && k.time < slot.time {
      return Err(Unsorted("cursor", i, slot.time, k.time))
    }
    match slot.rows {
      Some(rows) => {
        advance_slot(slot, rows, k.time)
        output.push(probe_slot(rows, slot, self.rule))
      }
      None => {
        slot.has = true
        slot.time = k.time
        slot.first_equal_or_after = 0
        slot.first_after = 0
        output.push(UnknownGroup)
      }
    }
  }
  for group, slot in staged {
    self.positions[group] = {
      time: slot.time,
      first_equal_or_after: slot.first_equal_or_after,
      first_after: slot.first_after,
    }
  }
  Ok(output)
}
