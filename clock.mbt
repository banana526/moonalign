///|
/// Fixed-duration units only. Calendar and time-zone conversion are upstream.
#derive(Eq, Debug)
pub(all) enum Tick {
  Seconds
  Milliseconds
  Microseconds
  Nanoseconds
}

///|
/// Reject precision loss by default. Floor and Ceiling are mathematical,
/// so a timestamp just before the epoch rounds down to -1, not 0.
#derive(Eq, Debug)
pub(all) enum Rounding {
  Reject
  Floor
  Ceiling
}

///|
/// Conversion errors refer to the original unmodified batch.
#derive(Eq, Debug)
pub(all) enum ClockError {
  PrecisionLoss(Int32, Int64)
  ScaleOverflow(Int32, Int64)
  OffsetOverflow(Int32, Int64)
  Unconfigured(Int32, String)
}

///|
/// Convert incoming ticks, then add a signed offset in destination ticks.
#derive(Eq, Debug)
pub(all) struct Clock {
  unit : Tick
  offset : Int64
}

///|
fn nanos(unit : Tick) -> Int64 {
  match unit {
    Seconds => 1000000000L
    Milliseconds => 1000000L
    Microseconds => 1000L
    Nanoseconds => 1L
  }
}

///|
fn convert_tick(
  i : Int32,
  tick : Int64,
  source : Clock,
  target : Tick,
  rounding : Rounding,
) -> Result[Int64, ClockError] {
  let src = nanos(source.unit)
  let dst = nanos(target)
  let lower = -9223372036854775808L
  let upper = 9223372036854775807L
  let mut scaled = tick
  if src > dst {
    let factor = src / dst
    if tick > upper / factor || tick < lower / factor {
      return Err(ScaleOverflow(i, tick))
    }
    scaled = tick * factor
  } else if src < dst {
    let divisor = dst / src
    let remainder = tick % divisor
    let base = tick / divisor
    scaled = if remainder == 0L {
      base
    } else {
      match rounding {
        Reject => return Err(PrecisionLoss(i, tick))
        Floor => if tick < 0L { base - 1L } else { base }
        Ceiling => if tick > 0L { base + 1L } else { base }
      }
    }
  }
  let delta = source.offset
  if (delta > 0L && scaled > upper - delta) ||
    (delta < 0L && scaled < lower - delta) {
    return Err(OffsetOverflow(i, tick))
  }
  Ok(scaled + delta)
}

///|
/// Convert one homogeneous source and preserve group and row identity.
///
/// `rounding=Reject` returns `PrecisionLoss` on lossy division; `Floor` and
/// `Ceiling` are mathematical rounding around the epoch. `offset` is added in
/// destination ticks after scaling. Errors report the original input row
/// index and leave the caller's input array unchanged. Time O(L), space O(L).
pub fn normalize(
  keys : Array[Key],
  source~ : Tick,
  target~ : Tick,
  offset~ : Int64 = 0,
  rounding~ : Rounding = Reject,
) -> Result[Array[Key], ClockError] {
  let clock : Clock = { unit: source, offset, }
  let out = []
  for i, k in keys {
    match convert_tick(i, k.time, clock, target, rounding) {
      Ok(t) => out.push(key(t, group=k.group))
      Err(e) => return Err(e)
    }
  }
  Ok(out)
}

///|
/// Convert interleaved devices with a separate source clock per group.
/// This can change global order; inspect profile or use index afterwards.
pub fn normalize_groups(
  keys : Array[Key],
  clocks : Map[String, Clock],
  target~ : Tick,
  rounding~ : Rounding = Reject,
) -> Result[Array[Key], ClockError] {
  let out = []
  for i, k in keys {
    guard clocks.get(k.group) is Some(clock) else {
      return Err(Unconfigured(i, k.group))
    }
    match convert_tick(i, k.time, clock, target, rounding) {
      Ok(t) => out.push(key(t, group=k.group))
      Err(e) => return Err(e)
    }
  }
  Ok(out)
}
