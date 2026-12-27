///|
/// Extremes identify original payload rows. Ties choose the earliest
/// timestamp, then the first occurrence in the original input.
#derive(Debug, Eq)
pub(all) struct Sample {
  row : Int32
  time : Int64
  value : Double
}

///|
/// Population variance is absent when squaring differences overflows.
/// Min, max and mean remain available for all nonempty finite selections.
#derive(Debug, Eq)
pub(all) struct Metrics {
  count : Int32
  skipped : Int32
  minimum : Sample?
  maximum : Sample?
  mean : Double?
  variance : Double?
}

///|
priv struct Moments {
  count : Int32
  minimum : Sample
  maximum : Sample
  mean : Double
  m2 : Double
}

///|
/// Read-only segment trees, one per group, over a snapshot of numeric samples.
pub struct MetricIndex {
  priv source : Index
  priv trees : Map[String, Array[Moments?]]
}

///|
fn singleton(row : Record, value : Double) -> Moments {
  let point : Sample = { row: row.row, time: row.time, value, }
  { count: 1, minimum: point, maximum: point, mean: value, m2: 0.0, }
}

///|
/// Combine independent partial populations using the parallel variance
/// recurrence. Merge left first to preserve stable extremum provenance.
fn combine(left : Moments?, right : Moments?) -> Moments? {
  guard left is Some(a) else { return right }
  guard right is Some(b) else { return left }
  let n = a.count + b.count
  let ratio = b.count.to_double() / n.to_double()
  let mean = if a.count >= b.count {
    blend(a.mean, b.mean, ratio)
  } else {
    blend(b.mean, a.mean, a.count.to_double() / n.to_double())
  }
  let delta = b.mean - a.mean
  let correction = delta * ratio * delta * a.count.to_double()
  Some({
    count: n,
    minimum: if a.minimum.value <= b.minimum.value {
      a.minimum
    } else {
      b.minimum
    },
    maximum: if a.maximum.value >= b.maximum.value {
      a.maximum
    } else {
      b.maximum
    },
    mean,
    m2: a.m2 + b.m2 + correction,
  })
}

///|
fn tree_for(rows : Array[Record], values : Array[Double?]) -> Array[Moments?] {
  let n = rows.length()
  let tree : Array[Moments?] = Array::make(2 * n, None)
  for i, r in rows {
    if finite_value(values, r.row) is Some(value) {
      tree[n + i] = Some(singleton(r, value))
    }
  }
  for i = n - 1; i > 0; i = i - 1 {
    tree[i] = combine(tree[2 * i], tree[2 * i + 1])
  }
  tree
}

///|
/// Values must be in original right input order. Missing and nonfinite
/// samples contribute to skipped, never to a numeric statistic.
pub fn Index::metrics(
  self : Index,
  values : Array[Double?],
) -> Result[MetricIndex, Problem] {
  if values.length() != self.size {
    return Err(LengthMismatch(self.size, values.length()))
  }
  let trees : Map[String, Array[Moments?]] = Map([])
  for name, rows in self.groups {
    if rows.length() > 1073741823 {
      return Err(RowLimit)
    }
    trees[name] = tree_for(rows, values)
  }
  Ok({ source: self, trees, })
}

///|
/// Half-open query. A separate accumulator on the right is necessary:
/// the last subtree encountered on that side precedes its neighbors.
fn query_tree(tree : Array[Moments?], start : Int32, end : Int32) -> Moments? {
  let n = tree.length() / 2
  let mut l = n + start
  let mut r = n + end
  let mut prefix = None
  let mut suffix = None
  while l < r {
    if l % 2 == 1 {
      prefix = combine(prefix, tree[l])
      l += 1
    }
    if r % 2 == 1 {
      r -= 1
      suffix = combine(tree[r], suffix)
    }
    l = l / 2
    r = r / 2
  }
  combine(prefix, suffix)
}

///|
fn metrics_for(moments : Moments?, size : Int32) -> Metrics {
  guard moments is Some(m) else {
    return {
      count: 0,
      skipped: size,
      minimum: None,
      maximum: None,
      mean: None,
      variance: None,
    }
  }
  let variance = if m.m2.is_finite() {
    Some(m.m2 / m.count.to_double())
  } else {
    None
  }
  {
    count: m.count,
    skipped: size - m.count,
    minimum: Some(m.minimum),
    maximum: Some(m.maximum),
    mean: Some(m.mean),
    variance,
  }
}

///|
/// Logarithmic in group size even for heavily overlapping windows.
pub fn MetricIndex::measure(self : MetricIndex, k : Key, w : Window) -> Metrics {
  guard self.source.groups.get(k.group) is Some(rows) else {
    return metrics_for(None, 0)
  }
  let lo = start_position(rows, k.time, w)
  let hi = end_position(rows, k.time, w)
  if hi <= lo {
    return metrics_for(None, 0)
  }
  metrics_for(query_tree(self.trees[k.group], lo, hi), hi - lo)
}

///|
/// Preserve arbitrary left order, including repeated probes.
pub fn MetricIndex::rolling(
  self : MetricIndex,
  left : Array[Key],
  w : Window,
) -> Array[Metrics] {
  left.map(fn(k) { self.measure(k, w) })
}
