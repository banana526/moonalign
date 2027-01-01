///|
/// A measurement can be corrected long after the event, or published
/// in advance. Neither clock alone determines when it is safe to use.
#derive(Eq, Debug)
pub(all) struct Revision {
  event : Key
  published : Int64
}

///|
/// Immutable history indexed by the first usable tick of each record.
pub struct History {
  priv timelines : Map[String, Array[Change]]
  size : Int32
}

///|
priv struct Change {
  visible : Int64
  event : Int64
  published : Int64
  row : Int32
}

///|
/// Later effective time wins, then later publication, then last input row.
fn better(a : Change, b : Change) -> Bool {
  if a.event != b.event {
    a.event > b.event
  } else if a.published != b.published {
    a.published > b.published
  } else {
    a.row > b.row
  }
}

///|
/// Build the running winner at each visibility boundary. Older corrections
/// cannot displace a newer fact, even when they arrived more recently.
fn changes(records : Array[Change]) -> Array[Change] {
  records.sort_by(fn(a, b) { a.visible.compare(b.visible) })
  let winners : Array[Change] = []
  let mut i = 0
  while i < records.length() {
    let tick = records[i].visible
    let mut best = records[i]
    i += 1
    while i < records.length() && records[i].visible == tick {
      if better(records[i], best) {
        best = records[i]
      }
      i += 1
    }
    if winners.is_empty() || better(best, winners[winners.length() - 1]) {
      winners.push(best)
    }
  }
  winners
}

///|
/// Build from unsorted revisions, without changing the original sequence.
///
/// A revision is usable at cutoff `t` only when both `event.time` and
/// `published` are usable (`<= t`, or `< t` when `inclusive=false`). Tie
/// breaking takes the largest event time, then publication time, then
/// original row. Build is O(R log R), query is O(log R), space is O(R).
/// The original array is not reordered; revision rows index payload arrays.
pub fn history(records : Array[Revision]) -> History {
  let buckets : Map[String, Array[Change]] = Map([])
  for i, r in records {
    let group = buckets.get_or_init(r.event.group, fn() { [] })
    let visible = if r.event.time > r.published {
      r.event.time
    } else {
      r.published
    }
    group.push({ visible, event: r.event.time, published: r.published, row: i, })
  }
  let timelines : Map[String, Array[Change]] = Map([])
  for name, rows in buckets {
    timelines[name] = changes(rows)
  }
  { timelines, size: records.length(), }
}

///|
/// At cutoff t, require BOTH event and publication <= t (both < t when
/// inclusive=false). Measure freshness from event time, never publication.
pub fn History::as_of(
  self : History,
  k : Key,
  inclusive~ : Bool = true,
  tolerance? : UInt64,
) -> Decision {
  guard self.timelines.get(k.group) is Some(rows) else { return UnknownGroup }
  let mut lo = 0
  let mut hi = rows.length()
  while lo < hi {
    let mid = lo + (hi - lo) / 2
    let visible = rows[mid].visible
    if visible < k.time || (visible == k.time && inclusive) {
      lo = mid + 1
    } else {
      hi = mid
    }
  }
  if lo == 0 {
    return NoCandidate
  }
  let chosen = rows[lo - 1]
  let hit : Hit = {
    row: chosen.row,
    time: chosen.event,
    distance: distance(k.time, chosen.event),
  }
  match tolerance {
    Some(limit) if hit.distance > limit => TooFar(hit)
    _ => Matched(hit)
  }
}

///|
/// Query a mixed set of historical cutoffs in original order.
pub fn History::query(
  self : History,
  left : Array[Key],
  inclusive~ : Bool = true,
  tolerance? : UInt64,
) -> Array[Decision] {
  left.map(fn(k) { self.as_of(k, inclusive~, tolerance?) })
}
