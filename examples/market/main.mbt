///|
fn require(ok : Bool, message : String) -> Unit {
  guard ok else { abort(message) }
}

///|
/// Synthetic revision replay for data-association testing only; not trading
/// advice. Event time and publication time jointly gate what a query may see.
fn main {
  let revisions : Array[@ma.Revision] = [
    { event: @ma.key(5, group="AAA"), published: 6, },
    { event: @ma.key(5, group="AAA"), published: 9, },
    { event: @ma.key(5, group="AAA"), published: 11, },
    { event: @ma.key(8, group="AAA"), published: 12, },
    { event: @ma.key(2, group="AAA"), published: 13, },
    { event: @ma.key(7, group="BBB"), published: 7, },
    { event: @ma.key(7, group="BBB"), published: 7, },
    { event: @ma.key(9, group="BBB"), published: 10, },
  ]
  let values = [
    "AAA@5 v1 pub6", "AAA@5 v2 pub9", "AAA@5 v3 pub11", "AAA@8 v1 pub12", "AAA@2 late pub13",
    "BBB@7 v1 pub7", "BBB@7 v2 pub7", "BBB@9 v1 pub10",
  ]
  let event_keys = revisions.map(fn(r) { r.event })
  let ix = @ma.index(event_keys)
  let query = @ma.key(7, group="AAA")
  let normal_backward = ix.lookup(query, rule=@ma.policy(direction=Backward))
  let normal_nearest = ix.lookup(query, rule=@ma.policy(direction=Nearest))
  require(
    normal_backward.row() == Some(2) && normal_nearest.row() == Some(3),
    "expected normal lookups to expose future versions",
  )
  let history = @ma.history(revisions)
  let at7 = history.as_of(query)
  let at9 = history.as_of(@ma.key(9, group="AAA"))
  let strict9 = history.as_of(@ma.key(9, group="AAA"), inclusive=false)
  let at12 = history.as_of(@ma.key(12, group="AAA"))
  let at13 = history.as_of(@ma.key(13, group="AAA"))
  let bbb7 = history.as_of(@ma.key(7, group="BBB"))
  require(
    [at7, at9, strict9, at12, at13, bbb7].map(fn(d) { d.row().unwrap() }) ==
    [0, 1, 0, 3, 3, 6],
    "history selection mismatch",
  )
  for
    (tick, decision) in [
      (7L, at7),
      (9L, at9),
      (9L, strict9),
      (12L, at12),
      (13L, at13),
      (7L, bbb7),
    ] {
    match decision.row() {
      Some(row) => {
        let r = revisions[row]
        require(
          r.event.time <= tick && r.published <= tick,
          "history exposed unpublished data",
        )
      }
      None => abort("unexpected missing history match")
    }
  }
  let payload = @ma.project([at7, at9, strict9, at12, at13, bbb7], values).unwrap()
  println("B  Historical quotes and event replay (synthetic)")
  println(
    "   t=7 AAA: normal Backward=\{(normal_backward.row().unwrap())} normal Nearest=\{(normal_nearest.row().unwrap())} -> history row \{(at7.row().unwrap())} (\{payload[0].unwrap()})",
  )
  println(
    "   t=9 inclusive row \{(at9.row().unwrap())} (\{payload[1].unwrap()}) | strict row \{(strict9.row().unwrap())} (\{payload[2].unwrap()})",
  )
  println(
    "   t=12/13 -> newer event row \{(at12.row().unwrap())} (\{payload[3].unwrap()}) | BBB tie row \{(bbb7.row().unwrap())} (\{payload[5].unwrap()})",
  )
  println("   future publication leak prevented: true")
}
