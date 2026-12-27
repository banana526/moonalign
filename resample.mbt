///|
/// A resampling decision records provenance instead of filling gaps silently.
#derive(Debug, Eq)
pub(all) enum Estimate {
  Observed(Int32, Double)
  Linear(Int32, Int32, Double)
  MissingValue
  WideGap(UInt64)
  Outside
  AbsentGroup
}

///|
/// Only finite observations and estimates yield a numeric result.
pub fn Estimate::value(self : Estimate) -> Double? {
  match self {
    Observed(_, x) | Linear(_, _, x) => Some(x)
    _ => None
  }
}

///|
/// Regular inclusive grid with a mandatory output ceiling. No allocation
/// is attempted if the requested number of points exceeds the budget.
pub fn grid(
  start~ : Int64,
  end~ : Int64,
  step~ : UInt64,
  limit~ : Int32,
  group~ : String = "",
) -> Result[Array[Key], Problem] {
  if step == 0 || start > end || limit < 0 {
    return Err(InvalidGrid)
  }
  let intervals = distance(end, start) / step
  if intervals >= limit.to_int64().reinterpret_as_uint64() {
    return Err(RowLimit)
  }
  let base = start.reinterpret_as_uint64()
  Ok(
    Array::makei(intervals.to_int() + 1, fn(i) {
      let tick = base + i.to_int64().reinterpret_as_uint64() * step
      key(tick.reinterpret_as_int64(), group~)
    }),
  )
}

///|
fn finite_value(values : Array[Double?], row : Int32) -> Double? {
  match values[row] {
    Some(x) if x.is_finite() => Some(x)
    _ => None
  }
}

///|
/// Anchor on the closer endpoint to preserve small offsets. Avoid subtracting
/// opposite-sign extreme values, whose difference may overflow.
fn blend(a : Double, b : Double, weight : Double) -> Double {
  if (a < 0.0) != (b < 0.0) {
    a * (1.0 - weight) + b * weight
  } else {
    a + (b - a) * weight
  }
}

///|
fn estimate(
  rows : Array[Record],
  t : Int64,
  values : Array[Double?],
  max_gap : UInt64?,
) -> Estimate {
  let next = bound(rows, t, strict=true)
  guard next > 0 else { return Outside }
  let a = rows[next - 1]
  if a.time == t {
    return match finite_value(values, a.row) {
      Some(x) => Observed(a.row, x)
      None => MissingValue
    }
  }
  if next == rows.length() {
    return Outside
  }
  let b = rows[next]
  let gap = distance(b.time, a.time)
  if max_gap is Some(limit) && gap > limit {
    return WideGap(gap)
  }
  guard finite_value(values, a.row) is Some(x) else { return MissingValue }
  guard finite_value(values, b.row) is Some(y) else { return MissingValue }
  let dx = distance(t, a.time)
  let dy = distance(b.time, t)
  let value = if dx <= dy {
    blend(x, y, dx.to_double() / gap.to_double())
  } else {
    blend(y, x, dy.to_double() / gap.to_double())
  }
  Linear(a.row, b.row, value)
}

///|
/// Interpolate within each group, never extrapolate. A missing endpoint
/// blocks the interval. max_gap limits the entire bracket, not either half.
pub fn Index::resample(
  self : Index,
  left : Array[Key],
  values : Array[Double?],
  max_gap? : UInt64,
) -> Result[Array[Estimate], Problem] {
  if self.size != values.length() {
    return Err(LengthMismatch(self.size, values.length()))
  }
  Ok(
    left.map(fn(k) {
      match self.groups.get(k.group) {
        None => AbsentGroup
        Some(rows) => estimate(rows, k.time, values, max_gap)
      }
    }),
  )
}
