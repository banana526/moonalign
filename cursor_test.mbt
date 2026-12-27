///|
test "partition cursors allow independent clocks and reject partial updates" {
  let a = @moonalign.key(9)
  let b = @moonalign.key(-3, group="b")
  let ix = @moonalign.index([a, b, a, @moonalign.key(8), @moonalign.key(10)])
  let c = ix.cursor()
  assert_true(c.batch([a, b]) == Ok(ix.query([a, b])))
  let bad = [@moonalign.key(4, group="b"), @moonalign.key(8)]
  assert_true(c.batch(bad) == Err(Unsorted("cursor", 1, 9, 8)))
  assert_true(c.last_time("b") == Some(-3))
  c.rewind("")
  assert_true(c.batch(bad) == Ok(ix.query(bad)))
  assert_true(ix.cursor().last_time("") == None)
}

///|
test "cursor duplicates crossing chunk boundaries agree for every mode" {
  let q = @moonalign.key(1)
  let ix = @moonalign.index([q, @moonalign.key(0), q, @moonalign.key(2)])
  for dir in [@moonalign.Backward, Forward, Nearest] {
    for exact in [true, false] {
      let p = @moonalign.policy(direction=dir, exact~)
      let c = ix.cursor(rule=p)
      for
        left in [
          [q],
          [q, q],
          [@moonalign.key(3)],
          [@moonalign.key(4, group="a")],
        ] {
        assert_true(c.batch(left) == Ok(ix.query(left, rule=p)))
      }
    }
  }
}
