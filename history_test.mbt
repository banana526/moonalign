///|
test "late corrections do not leak into earlier snapshots or supersede newer events" {
  let h = @moonalign.history([
    { event: @moonalign.key(2), published: 3, },
    { event: @moonalign.key(2), published: 7, },
    { event: @moonalign.key(9), published: 1, },
    { event: @moonalign.key(2), published: 10, },
    { event: @moonalign.key(2), published: 7, },
  ])
  assert_true(h.as_of(@moonalign.key(2)) == NoCandidate)
  assert_true(h.as_of(@moonalign.key(7), inclusive=false).row() == Some(0))
  assert_true(h.as_of(@moonalign.key(7)).row() == Some(4))
  assert_true(h.as_of(@moonalign.key(8), tolerance=5) is TooFar(_))
  assert_true(h.as_of(@moonalign.key(9)).row() == Some(2))
  assert_true(h.as_of(@moonalign.key(11)).row() == Some(2))
  assert_true(h.as_of(@moonalign.key(5, group="none")) == UnknownGroup)
}

///|
test "visibility index agrees with exhaustive filter and lexicographic maximum" {
  let revisions : Array[@moonalign.Revision] = Array::makei(130, fn(i) {
    {
      event: @moonalign.key((i * 7 % 23).to_int64(), group=(i % 3).to_string()),
      published: (i * 19 % 31).to_int64(),
    }
  })
  let h = @moonalign.history(revisions)
  for inclusive in [true, false] {
    for tick = -1; tick <= 33; tick = tick + 1 {
      for name in ["0", "1", "2", "3"] {
        let k = @moonalign.key(tick.to_int64(), group=name)
        let mut expect = -1
        for i, r in revisions {
          if r.event.group != name ||
            r.event.time > k.time ||
            r.published > k.time {
            continue
          }
          if !inclusive && (r.event.time == k.time || r.published == k.time) {
            continue
          }
          if expect < 0 ||
            revisions[expect].event.time < r.event.time ||
            (
              revisions[expect].event.time == r.event.time &&
              revisions[expect].published <= r.published
            ) {
            expect = i
          }
        }
        assert_true(h.as_of(k, inclusive~).row().unwrap_or(-1) == expect)
      }
    }
  }
}
