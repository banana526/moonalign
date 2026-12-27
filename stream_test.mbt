///|
test "watermarks are atomic and late records cannot rewrite history" {
  let s = @moonalign.stream()
  assert_true(
    s.advance([@moonalign.key(4)], [@moonalign.key(3)], through=3) ==
    Err(NotReady(4)),
  )
  assert_true(s.watermark() == None)
  assert_true(s.right_size() == 0)
  assert_true(
    s.advance([], [@moonalign.key(2), @moonalign.key(3)], through=3) == Ok([]),
  )
  assert_true(
    s.advance([@moonalign.key(3)], [], through=5) == Err(ClosedThrough(3)),
  )
  assert_true(
    s.advance([], [@moonalign.key(6), @moonalign.key(4)], through=6) ==
    Err(Unsorted("right", 1, 6, 4)),
  )
  assert_true(
    s.advance([], [@moonalign.key(4)], through=3) == Err(ClosedThrough(3)),
  )
  assert_true(s.watermark() == Some(3))
  assert_true(s.right_size() == 2)
  assert_true(s.retained() == 1)
  assert_true(
    s.advance([@moonalign.key(4)], [], through=4) ==
    Ok([Matched({ row: 1, time: 3, distance: 1, })]),
  )
}

///|
test "strict time consumes duplicate runs only after equal queries" {
  let s = @moonalign.stream(exact=false, tolerance=2)
  let r = [@moonalign.key(1), @moonalign.key(1)]
  assert_true(s.advance([@moonalign.key(1)], r, through=1) == Ok([NoCandidate]))
  let left = [@moonalign.key(2), @moonalign.key(3), @moonalign.key(6)]
  let right = [@moonalign.key(2), @moonalign.key(2)]
  assert_true(
    s.advance(left, right, through=6) ==
    @moonalign.scan(
      left,
      r + right,
      rule=@moonalign.policy(exact=false, tolerance=2),
    ),
  )
}

///|
test "stream cannot see later groups and keeps right-only batches" {
  let s = @moonalign.stream()
  assert_true(
    s.advance([@moonalign.key(1)], [], through=1) == Ok([UnknownGroup]),
  )
  assert_true(s.advance([], [@moonalign.key(2)], through=2) == Ok([]))
  assert_true(
    s.advance([@moonalign.key(3)], [], through=3) ==
    Ok([Matched({ row: 0, time: 2, distance: 1, })]),
  )
}
