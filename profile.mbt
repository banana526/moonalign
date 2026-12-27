///|
/// A group timeline with duplicates and gaps measured on distinct sorted
/// timestamps. Regressions are measured in original arrival order.
#derive(Debug, Eq)
pub(all) struct GroupProfile {
  group : String
  rows : Int32
  start : Int64
  end : Int64
  distinct : Int32
  duplicate_rows : Int32
  max_run : Int32
  regressions : Int32
  max_gap : UInt64?
  gap_ends_at_row : Int32?
}

///|
/// Global order determines whether scan is applicable. Per-group order
/// determines whether a cursor can be used without reordering queries.
#derive(Debug, Eq)
pub(all) struct Profile {
  total : Int32
  first_regression : Int32?
  groups : Array[GroupProfile]
}

///|
/// Prefer the cheapest traversal supported by the query ordering.
/// This checks the query side only; scan must also check its right side.
#derive(Debug, Eq)
pub(all) enum Order {
  Global
  Partitioned
  Arbitrary
}

///|
/// Classify order independently of the requested direction.
pub fn Profile::order(self : Profile) -> Order {
  if self.first_regression == None {
    return Global
  }
  for group in self.groups {
    if group.regressions > 0 {
      return Arbitrary
    }
  }
  Partitioned
}

///|
priv struct Arrival {
  mut last : Int64
  mut regressions : Int32
}

///|
fn describe_group(
  name : String,
  rows : Array[Record],
  regressions : Int32,
) -> GroupProfile {
  let mut distinct = 1
  let mut run = 1
  let mut max_run = 1
  let mut max_gap = None
  let mut gap_row = None
  for i = 1; i < rows.length(); i = i + 1 {
    let previous = rows[i - 1]
    let current = rows[i]
    if current.time == previous.time {
      run += 1
      if run > max_run {
        max_run = run
      }
    } else {
      distinct += 1
      run = 1
      let gap = distance(current.time, previous.time)
      if gap > max_gap.unwrap_or(0UL) {
        max_gap = Some(gap)
        gap_row = Some(current.row)
      }
    }
  }
  {
    group: name,
    rows: rows.length(),
    start: rows[0].time,
    end: rows[rows.length() - 1].time,
    distinct,
    duplicate_rows: rows.length() - distinct,
    max_run,
    regressions,
    max_gap,
    gap_ends_at_row: gap_row,
  }
}

///|
/// Inspect the input without changing it. Gap ties keep the earliest gap.
/// The group list follows first appearance, including empty-string groups.
pub fn profile(keys : Array[Key]) -> Profile {
  let arrivals : Map[String, Arrival] = Map([])
  let names = []
  let mut first = None
  for i, k in keys {
    if i > 0 && first == None && k.time < keys[i - 1].time {
      first = Some(i)
    }
    match arrivals.get(k.group) {
      Some(a) => {
        if k.time < a.last {
          a.regressions += 1
        }
        a.last = k.time
      }
      None => {
        names.push(k.group)
        arrivals[k.group] = { last: k.time, regressions: 0, }
      }
    }
  }
  let ix = index(keys)
  let groups = names.map(fn(name) {
    describe_group(name, ix.groups[name], arrivals[name].regressions)
  })
  { total: keys.length(), first_regression: first, groups, }
}
