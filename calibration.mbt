///|
/// Kept separate from the decision policy: no tolerance is applied during
/// calibration. Coverage always uses the full query population.
pub struct Calibration {
  total : Int32
  unavailable : Int32
  priv distances : Array[UInt64]
}

///|
/// Explain whether a proposed coverage objective is feasible even if the
/// caller allows very stale samples. A zero-row target needs no matches.
#derive(Eq, Debug)
pub(all) enum Goal {
  Satisfied(UInt64, Int32)
  Unattainable(Int32)
  InvalidTarget
}

///|
/// Summarize a limit, including ties at the threshold.
#derive(Eq, Debug)
pub(all) struct Budget {
  tolerance : UInt64
  accepted : Int32
  too_far : Int32
  unavailable : Int32
}

///|
/// Compare policies on the same keys. Restrict the training set to earlier
/// data when choosing a threshold for prospective analysis.
pub fn Index::calibrate(
  self : Index,
  left : Array[Key],
  direction~ : Direction = Backward,
  exact~ : Bool = true,
) -> Calibration {
  let distances : Array[UInt64] = []
  let rule = policy(direction~, exact~)
  for q in left {
    if self.lookup(q, rule~) is Matched(hit) {
      distances.push(hit.distance)
    }
  }
  distances.sort()
  {
    total: left.length(),
    unavailable: left.length() - distances.length(),
    distances,
  }
}

///|
/// Evaluate any inclusive limit in logarithmic time.
pub fn Calibration::budget(self : Calibration, tolerance : UInt64) -> Budget {
  let mut lo = 0
  let mut hi = self.distances.length()
  while lo < hi {
    let mid = lo + (hi - lo) / 2
    if self.distances[mid] <= tolerance {
      lo = mid + 1
    } else {
      hi = mid
    }
  }
  {
    tolerance,
    accepted: lo,
    too_far: self.distances.length() - lo,
    unavailable: self.unavailable,
  }
}

///|
/// Minimum limit for a desired fraction in basis points (0..10000).
/// Return achieved count including ties; report the ceiling if impossible.
pub fn Calibration::minimum(self : Calibration, basis_points : Int32) -> Goal {
  if basis_points < 0 || basis_points > 10000 {
    return InvalidTarget
  }
  let needed = ((self.total.to_int64() * basis_points.to_int64() + 9999L) /
  10000L).to_int()
  if needed > self.distances.length() {
    return Unattainable(self.distances.length())
  }
  let threshold = if needed == 0 { 0UL } else { self.distances[needed - 1] }
  Satisfied(threshold, self.budget(threshold).accepted)
}

///|
/// Every distinct achievable positive match count and its first threshold.
/// Traverse one sorted sample to evaluate all breakpoints, including ties.
pub fn Calibration::frontier(self : Calibration) -> Array[Budget] {
  let out : Array[Budget] = []
  let mut i = 0
  while i < self.distances.length() {
    let limit = self.distances[i]
    i += 1
    while i < self.distances.length() && self.distances[i] == limit {
      i += 1
    }
    out.push({
      tolerance: limit,
      accepted: i,
      too_far: self.distances.length() - i,
      unavailable: self.unavailable,
    })
  }
  out
}
