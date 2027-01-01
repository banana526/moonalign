///|
/// A backward-only join for event sources with a shared inclusive watermark.
/// Retains one right record per observed group, regardless of stream duration.
struct Stream {
  latest : Map[String, Record]
  rule : Policy
  mut closed : Int64?
  mut count : Int32
}

///|
/// Create a causal stream; future and nearest lookups require a complete index.
///
/// A stream is backward-only and retains one latest committed right record
/// per observed group, so space is O(groups) regardless of duration. Each
/// `advance` covers `(previous watermark, through]`; batches must be globally
/// sorted and cannot add records at or below the closed watermark. Right row
/// numbers accumulate over accepted right rows and must be rebuilt before
/// exceeding Int32.
pub fn stream(exact~ : Bool = true, tolerance? : UInt64) -> Stream {
  { latest: Map([]), rule: policy(exact~, tolerance?), closed: None, count: 0, }
}

///|
/// Last committed watermark. No events at or before this time may be added.
pub fn Stream::watermark(self : Stream) -> Int64? {
  self.closed
}

///|
/// Total committed right rows. Accepted positions refer to this global sequence.
pub fn Stream::right_size(self : Stream) -> Int32 {
  self.count
}

///|
/// Number of retained records, one per distinct source.
pub fn Stream::retained(self : Stream) -> Int32 {
  self.latest.length()
}

///|
fn Stream::validate(
  self : Stream,
  keys : Array[Key],
  side : String,
  through : Int64,
) -> Problem? {
  if keys.is_empty() {
    return None
  }
  if self.closed is Some(t) && keys[0].time <= t {
    return Some(ClosedThrough(t))
  }
  if validate_order(keys, side, None) is Some(e) {
    return Some(e)
  }
  let last = keys[keys.length() - 1].time
  if last > through {
    return Some(NotReady(last))
  }
  None
}

///|
fn Stream::consume(
  self : Stream,
  right : Array[Key],
  start : Int32,
  time : Int64,
  inclusive : Bool,
) -> Int32 {
  let mut pos = start
  while pos < right.length() {
    let r = right[pos]
    if r.time > time || (!inclusive && r.time == time) {
      break
    }
    self.latest[r.group] = { time: r.time, row: self.count + pos, }
    pos += 1
  }
  pos
}

///|
/// Atomically commit both sorted inputs for (previous watermark, through].
/// UnknownGroup means unseen through this batch. No look-ahead into later calls.
pub fn Stream::advance(
  self : Stream,
  left : Array[Key],
  right : Array[Key],
  through~ : Int64,
) -> Result[Array[Decision], Problem] {
  if self.closed is Some(t) && through <= t {
    return Err(ClosedThrough(t))
  }
  if self.validate(left, "left", through) is Some(e) {
    return Err(e)
  }
  if self.validate(right, "right", through) is Some(e) {
    return Err(e)
  }
  if right.length() > 2147483647 - self.count {
    return Err(RowLimit)
  }
  let mut pos = 0
  let output : Array[Decision] = []
  for q in left {
    pos = self.consume(right, pos, q.time, self.rule.exact)
    output.push(decide(q.time, self.latest.get(q.group), None, self.rule))
  }
  ignore(self.consume(right, pos, through, true))
  for i, d in output {
    if d == NoCandidate && !self.latest.contains(left[i].group) {
      output[i] = UnknownGroup
    }
  }
  self.count += right.length()
  self.closed = Some(through)
  Ok(output)
}
