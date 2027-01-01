///|
test "stable duplicate and equidistant policies" {
  let ix = @moonalign.index([
    @moonalign.key(4),
    @moonalign.key(2),
    @moonalign.key(2),
    @moonalign.key(0),
  ])
  assert_true(ix.lookup(@moonalign.key(2)).row() == Some(2))
  assert_true(
    ix
    .lookup(@moonalign.key(2), rule=@moonalign.policy(direction=Forward))
    .row() ==
    Some(1),
  )
  assert_true(
    ix
    .lookup(
      @moonalign.key(2),
      rule=@moonalign.policy(direction=Nearest, exact=false),
    )
    .row() ==
    Some(3),
  )
  assert_true(
    ix
    .lookup(@moonalign.key(3), rule=@moonalign.policy(direction=Nearest))
    .row() ==
    Some(2),
  )
}

///|
test "candidate rejection reasons" {
  let ix = @moonalign.index([@moonalign.key(3)])
  assert_true(ix.lookup(@moonalign.key(2)) == NoCandidate)
  assert_true(ix.lookup(@moonalign.key(3, group="other")) == UnknownGroup)
  assert_true(
    ix.lookup(@moonalign.key(4), rule=@moonalign.policy(tolerance=0))
    is TooFar(_),
  )
  assert_true(
    ix.lookup(@moonalign.key(4), rule=@moonalign.policy(tolerance=1)).row() ==
    Some(0),
  )
}

///|
test "sorted index fast path matches duplicate nearest semantics" {
  let sorted = [@moonalign.key(1), @moonalign.key(1), @moonalign.key(2)]
  let ix = @moonalign.index(sorted)
  let at = @moonalign.key(1)
  assert_true(
    ix.lookup(at, rule=@moonalign.policy(direction=Nearest)).row() == Some(1),
  )
  assert_true(
    ix.lookup(at, rule=@moonalign.policy(direction=Nearest, exact=false)).row() ==
    Some(2),
  )
  assert_true(
    ix.lookup(at, rule=@moonalign.policy(direction=Backward)).row() == Some(1),
  )
  assert_true(
    ix.lookup(at, rule=@moonalign.policy(direction=Forward)).row() == Some(0),
  )
}
