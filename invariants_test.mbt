///|
/// Slow reference: filter rows by the interval inequalities, without binary search.
test "all short interval shapes agree with the direct numeric oracle" {
  for n = 0; n <= 15; n = n + 1 {
    let right = Array::makei(n, fn(i) {
      @moonalign.key((i * 7 % 13 - 6).to_int64())
    })
    let values = Array::makei(n, fn(i) {
      if i % 5 == 2 {
        None
      } else {
        Some((i % 4).to_double())
      }
    })
    let ix = @moonalign.index(right)
    let tree = ix.metrics(values).unwrap()
    for low = -7; low <= 7; low = low + 1 {
      for high = low; high <= 7; high = high + 1 {
        for start in [false, true] {
          for end in [false, true] {
            let q = @moonalign.key(high.to_int64())
            let w = @moonalign.window(
              before=(high - low).to_int64().reinterpret_as_uint64(),
              include_start=start,
              include_end=end,
            )
            let actual = tree.measure(q, w)
            let mut seen = 0
            let mut count = 0
            let mut sum = 0.0
            let mut squares = 0.0
            let mut min_row = -1
            let mut max_row = -1
            for i, k in right {
              let t = k.time.to_int()
              if t < low ||
                t > high ||
                (!start && t == low) ||
                (!end && t == high) {
                continue
              }
              seen += 1
              if values[i] is Some(v) {
                sum += v
                squares += v * v
                count += 1
                if min_row < 0 ||
                  v < values[min_row].unwrap() ||
                  (
                    v == values[min_row].unwrap() &&
                    t < right[min_row].time.to_int()
                  ) {
                  min_row = i
                }
                if max_row < 0 ||
                  v > values[max_row].unwrap() ||
                  (
                    v == values[max_row].unwrap() &&
                    t < right[max_row].time.to_int()
                  ) {
                  max_row = i
                }
              }
            }
            assert_true(ix.count_in(q, w) == seen)
            assert_true(actual.skipped == seen - count && actual.count == count)
            if count > 0 {
              let mean = sum / count.to_double()
              let variance = squares / count.to_double() - mean * mean
              assert_true((actual.mean.unwrap() - mean).abs() < 1.0e-10)
              assert_true((actual.variance.unwrap() - variance).abs() < 1.0e-10)
              assert_true(
                actual.minimum.unwrap().row == min_row &&
                actual.maximum.unwrap().row == max_row,
              )
            }
          }
        }
      }
    }
  }
}

///|
test "arbitrary watermarks never change causal row selection" {
  let left = Array::makei(100, fn(i) {
    @moonalign.key((i / 2).to_int64(), group=(i % 4).to_string())
  })
  let right = Array::makei(75, fn(i) {
    @moonalign.key((i / 3 * 2).to_int64(), group=(i % 3).to_string())
  })
  for exact in [true, false] {
    let p = @moonalign.policy(exact~, tolerance=2)
    let reference = @moonalign.scan(left, right, rule=p).unwrap()
    for width = 1; width <= 51; width = width + 1 {
      let s = @moonalign.stream(exact~, tolerance=2)
      let mut pos = 0
      for t = 0; t < 50; t = t + width {
        let l = left.filter(fn(k) {
          k.time >= t.to_int64() && k.time < (t + width).to_int64()
        })
        let r = right.filter(fn(k) {
          k.time >= t.to_int64() && k.time < (t + width).to_int64()
        })
        let batch = s.advance(l, r, through=(t + width - 1).to_int64()).unwrap()
        for d in batch {
          assert_true(reference[pos] == d)
          pos += 1
        }
      }
      assert_true(pos == left.length() && s.retained() == 3)
    }
  }
}

///|
test "calibration, cursors and indexed decisions agree on extreme distances" {
  let times = [-9223372036854775808L, -2L, -1L, 0L, 1L, 9223372036854775807L]
  let left = times.map(fn(t) { @moonalign.key(t) })
  for mask = 0; mask < 64; mask = mask + 1 {
    let right = []
    for i, k in left {
      if (mask & (1 << i)) != 0 {
        right.push(k)
      }
    }
    let ix = @moonalign.index(right)
    for dir in [@moonalign.Backward, Forward, Nearest] {
      for exact in [true, false] {
        let p = @moonalign.policy(direction=dir, exact~)
        let expected = ix.query(left, rule=p)
        assert_true(@moonalign.scan(left, right, rule=p) == Ok(expected))
        assert_true(ix.cursor(rule=p).batch(left) == Ok(expected))
        let c = ix.calibrate(left, direction=dir, exact~)
        for budget in c.frontier() {
          let rule = @moonalign.policy(
            direction=dir,
            exact~,
            tolerance=budget.tolerance,
          )
          let a = @moonalign.audit(left, ix.query(left, rule~)).unwrap()
          assert_true(a.overall.matched == budget.accepted)
        }
      }
    }
  }
}
