///|
/// Time radii around the query. Endpoints refer to the mathematical interval,
/// even when the chosen radius crosses the signed timestamp domain.
#derive(Eq, Debug)
pub(all) struct Window {
  before : UInt64
  after : UInt64
  include_start : Bool
  include_end : Bool
}

///|
/// By default both endpoints are included and the window ends at the query.
pub fn window(
  before~ : UInt64,
  after~ : UInt64 = 0,
  include_start~ : Bool = true,
  include_end~ : Bool = true,
) -> Window {
  { before, after, include_start, include_end, }
}

///|
/// Binary search on distances avoids forming center +/- radius.
fn start_position(rows : Array[Record], center : Int64, w : Window) -> Int32 {
  let mut lo = 0
  let mut hi = rows.length()
  while lo < hi {
    let mid = lo + (hi - lo) / 2
    let t = rows[mid].time
    let gap = distance(t, center)
    if t <= center && (gap > w.before || (gap == w.before && !w.include_start)) {
      lo = mid + 1
    } else {
      hi = mid
    }
  }
  lo
}

///|
fn end_position(rows : Array[Record], center : Int64, w : Window) -> Int32 {
  let mut lo = 0
  let mut hi = rows.length()
  while lo < hi {
    let mid = lo + (hi - lo) / 2
    let t = rows[mid].time
    let gap = distance(t, center)
    if t >= center && (gap > w.after || (gap == w.after && !w.include_end)) {
      hi = mid
    } else {
      lo = mid + 1
    }
  }
  lo
}

///|
/// Count without enumerating records. An absent group has zero hits.
pub fn Index::count_in(self : Index, k : Key, w : Window) -> Int32 {
  guard self.groups.get(k.group) is Some(rows) else { return 0 }
  let start = start_position(rows, k.time, w)
  let end = end_position(rows, k.time, w)
  if end > start {
    end - start
  } else {
    0
  }
}

///|
/// Fold matching rows in chronological then original row order, without allocating a list.
pub fn[T] Index::fold_in(
  self : Index,
  k : Key,
  w : Window,
  init~ : T,
  f : (T, Hit) -> T,
) -> T {
  guard self.groups.get(k.group) is Some(rows) else { return init }
  let start = start_position(rows, k.time, w)
  let end = end_position(rows, k.time, w)
  let mut result = init
  for i = start; i < end; i = i + 1 {
    let r = rows[i]
    result = f(result, {
      row: r.row,
      time: r.time,
      distance: distance(k.time, r.time),
    })
  }
  result
}

///|
/// Materialize all in-window matches. Prefer fold_in for dense windows.
pub fn Index::hits_in(self : Index, k : Key, w : Window) -> Array[Hit] {
  let out : Array[Hit] = []
  self.fold_in(k, w, init=out, fn(acc, h) {
    acc.push(h)
    acc
  })
}
