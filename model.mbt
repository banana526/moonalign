///|
/// A timestamp and equality key. Use one clock unit for all inputs.
///
/// `time` is a signed 64-bit tick count; `group` is an exact string key
/// (empty string is a valid default timeline). Matching only compares keys
/// with the same group. Time units are chosen by the caller; calendar and
/// timezone conversion belong upstream in `normalize` / `normalize_groups`.
#derive(Eq, Debug)
pub(all) struct Key {
  time : Int64
  group : String
}

///|
/// Empty group gives a single global timeline.
pub fn key(time : Int64, group~ : String = "") -> Key {
  { time, group, }
}

///|
/// Nearest resolves an equal-distance tie towards the past.
#derive(Eq, Debug)
pub(all) enum Direction {
  Backward
  Forward
  Nearest
}

///|
/// Exact=false excludes the entire run of equal timestamps.
#derive(Eq, Debug)
pub(all) struct Policy {
  direction : Direction
  exact : Bool
  tolerance : UInt64?
}

///|
/// Tolerance is inclusive and expressed in timestamp ticks.
///
/// `Backward` chooses the latest eligible record not after the query time,
/// `Forward` the earliest not before it, and `Nearest` resolves equal
/// distance toward the past. `exact=false` excludes the whole equal-time run.
/// `tolerance=None` is unlimited; `Some(limit)` classifies farther candidates
/// as `TooFar` while retaining the candidate for diagnostics.
pub fn policy(
  direction~ : Direction = Backward,
  exact~ : Bool = true,
  tolerance? : UInt64,
) -> Policy {
  { direction, exact, tolerance, }
}

///|
/// Position in the original right input. Distance is unsigned and lossless.
#derive(Eq, Debug)
pub(all) struct Hit {
  row : Int32
  time : Int64
  distance : UInt64
}

///|
/// Preserve rejected candidates for diagnosing stale or premature data.
#derive(Eq, Debug)
pub(all) enum Decision {
  Matched(Hit)
  TooFar(Hit)
  NoCandidate
  UnknownGroup
}

///|
/// Only accepted records can be used as payload indexes.
pub fn Decision::row(self : Decision) -> Int32? {
  match self {
    Matched(hit) => Some(hit.row)
    _ => None
  }
}

///|
priv struct Record {
  row : Int32
  time : Int64
}

///|
/// Unsigned subtraction modulo 2^64 is exact for ordered endpoints.
pub fn distance(a : Int64, b : Int64) -> UInt64 {
  if a >= b {
    a.reinterpret_as_uint64() - b.reinterpret_as_uint64()
  } else {
    b.reinterpret_as_uint64() - a.reinterpret_as_uint64()
  }
}

///|
fn decide(
  time : Int64,
  past : Record?,
  future : Record?,
  rule : Policy,
) -> Decision {
  let candidate = match rule.direction {
    Backward => past
    Forward => future
    Nearest =>
      match (past, future) {
        (Some(a), Some(b)) =>
          if distance(time, a.time) <= distance(time, b.time) {
            past
          } else {
            future
          }
        (Some(_), None) => past
        _ => future
      }
  }
  guard candidate is Some(r) else { return NoCandidate }
  let hit : Hit = {
    row: r.row,
    time: r.time,
    distance: distance(r.time, time),
  }
  classify(hit, rule)
}

///|
fn classify(hit : Hit, rule : Policy) -> Decision {
  match rule.tolerance {
    Some(limit) if hit.distance > limit => TooFar(hit)
    _ => Matched(hit)
  }
}
