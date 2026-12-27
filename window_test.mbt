///|
test "independent endpoints, original positions and visitor order" {
  let ix = @moonalign.index([
    @moonalign.key(10),
    @moonalign.key(9),
    @moonalign.key(10),
    @moonalign.key(11),
    @moonalign.key(8),
    @moonalign.key(10, group="x"),
  ])
  let k = @moonalign.key(10)
  let w = @moonalign.window(before=1, after=1, include_end=false)
  assert_true(ix.hits_in(k, w).map(fn(h) { h.row }) == [1, 0, 2])
  assert_true(ix.count_in(k, w) == 3)
  assert_true(ix.fold_in(k, w, init=0, fn(n, h) { n + h.row }) == 3)
  assert_true(
    ix.count_in(
      k,
      @moonalign.window(before=0, include_start=false, include_end=false),
    ) ==
    0,
  )
  assert_true(ix.count_in(k, @moonalign.window(before=0)) == 2)
}

///|
test "windows beyond Int64 limits keep representable endpoints" {
  let a : Int64 = -9223372036854775808L
  let b : Int64 = 9223372036854775807L
  let ix = @moonalign.index([
    @moonalign.key(a),
    @moonalign.key(0),
    @moonalign.key(b),
  ])
  let all = @moonalign.window(
    before=18446744073709551615UL,
    after=18446744073709551615UL,
    include_start=false,
    include_end=false,
  )
  assert_true(ix.count_in(@moonalign.key(0), all) == 3)
  assert_true(ix.count_in(@moonalign.key(a), all) == 2)
  assert_true(ix.count_in(@moonalign.key(b), all) == 2)
  assert_true(ix.count_in(@moonalign.key(b, group="other"), all) == 0)
}
