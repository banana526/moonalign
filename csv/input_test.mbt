///|
test "BOM, comma, Unicode, quoting, leading zeros and empty cells survive parsing" {
  let rows = @csv.parse(
    "\uFEFFtime,group,value\r\n0009,\"舱,一\",\"x\"\"y\"\r\n-1,,\n",
    readings=true,
  ).unwrap()
  assert_true(rows.keys[0].time == 9L)
  assert_true(rows.keys[0].group == "舱,一")
  assert_true(rows.keys[1].group == "")
  assert_true(rows.values == ["x\"y", ""])
}

///|
test "partial tables never escape after a malformed row" {
  for
    bad in [
      "1,a,b", "1", "1,a\"", "2,\"A\"B", "1,\"a", "1,a\u0000", "1.5,A", "0x7,a",
      "9223372036854775808,a", "-9223372036854775809,a",
    ] {
    let result = @csv.parse("time,group\n4,b\n\n" + bad, readings=false)
    guard result is Err(e) else { fail("accepted " + bad) }
    assert_eq(e.line, 4)
  }
  assert_true(@csv.parse("0,x\n1,y", readings=false, limit=1) is Err(_))
}

///|
test "time and tolerance preserve full integer domains" {
  let t = @csv.parse(
    "-9223372036854775808,x\n9223372036854775807,x",
    readings=false,
  ).unwrap()
  assert_true(
    t.keys[0].time == -9223372036854775808L &&
    t.keys[1].time == 9223372036854775807L,
  )
  assert_true(@csv.tolerance("") == Ok(None))
  assert_true(@csv.tolerance("0") == Ok(Some(0UL)))
  assert_true(
    @csv.tolerance("18446744073709551615") == Ok(Some(18446744073709551615UL)),
  )
  for s in ["-1", "1.0", "1e2", "18446744073709551616"] {
    assert_true(@csv.tolerance(s) is Err(_))
  }
}

///|
test "csv preserves adjacent 2^53 timestamps and duplicate rows" {
  let t = @csv.parse(
    "9007199254740992,a,1\n9007199254740993,a,2\n9007199254740993,a,3",
    readings=true,
  ).unwrap()
  assert_true(
    t.keys.map(fn(k) { k.time }) ==
    [9007199254740992L, 9007199254740993L, 9007199254740993L],
  )
  assert_true(t.keys[1].group == "a" && t.keys[2].group == "a")
  assert_true(t.values == ["1", "2", "3"])
}
