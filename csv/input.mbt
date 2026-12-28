///|
/// Query rows contain time,group. Reading rows add a text value.
/// Field order follows input order, with an optional fixed header.
#derive(Debug, Eq)
pub(all) struct Table {
  keys : Array[@ma.Key]
  values : Array[String]
}

///|
/// Line numbers count physical input lines from one, including headers.
#derive(Debug, Eq)
pub(all) struct Issue {
  line : Int32
  reason : String
}

///|
priv enum Mode {
  Start
  Plain
  Quoted
  Closed
}

///|
/// Strict single-line CSV with escaped double quotes. In particular, do
/// not silently repair malformed closing quotes or merge physical lines.
fn fields(line : StringView, width : Int32) -> Result[Array[String], String] {
  let row = []
  let buf = StringBuilder()
  let mut mode = Start
  for ch in line {
    if ch == '\r' || ch == '\u0000' {
      return Err("字段含非法控制符")
    }
    match mode {
      Quoted => if ch == '"' { mode = Closed } else { buf.write_char(ch) }
      _ =>
        if ch == ',' {
          row.push(buf.to_string())
          if row.length() >= width {
            return Err("列数过多，含逗号的字段请用双引号包围")
          }
          buf.reset()
          mode = Start
        } else if ch == '"' {
          match mode {
            Start => mode = Quoted
            Closed => {
              buf.write_char('"')
              mode = Quoted
            }
            _ => return Err("未加引号的字段中出现双引号")
          }
        } else {
          if mode is Closed {
            return Err("引号结束后应为逗号或行尾")
          }
          buf.write_char(ch)
          mode = Plain
        }
    }
  }
  if mode is Quoted {
    return Err("双引号未闭合，不支持跨行字段")
  }
  row.push(buf.to_string())
  if row.length() != width {
    return Err("应有 \{width} 列，实际 \{row.length()} 列")
  }
  Ok(row)
}

///|
fn decimal(s : StringView, signed~ : Bool) -> Bool {
  let mut digits = 0
  for i, c in s {
    if c >= '0' && c <= '9' {
      digits += 1
    } else if !(signed && i == 0 && c == '-') {
      return false
    }
  }
  digits > 0
}

///|
/// Parse a bounded UTF-8-decoded table. Empty group is the default timeline.
/// Time supports signed decimal Int64 ticks. Labels retain all spaces.
pub fn parse(
  text : String,
  readings~ : Bool,
  limit~ : Int32 = 10000,
) -> Result[Table, Issue] {
  let keys = []
  let values = []
  let header = if readings {
    ["time", "group", "value"]
  } else {
    ["time", "group"]
  }
  let mut line = 0
  let mut first = true
  for raw in text.trim_start(chars="\uFEFF").split("\n") {
    line += 1
    let content = raw.trim_end(chars="\r")
    if content.is_empty() {
      continue
    }
    if content.length() > 4096 {
      return Err({ line, reason: "单行超过 4096 个 UTF-16 单元", })
    }
    let row = match fields(content, header.length()) {
      Ok(r) => r
      Err(reason) => return Err({ line, reason, })
    }
    if first && row == header {
      first = false
      continue
    }
    first = false
    if keys.length() >= limit {
      return Err({ line, reason: "超过 \{limit} 行限制", })
    }
    let stamp = row[0].trim()
    if !decimal(stamp, signed=true) {
      return Err({ line, reason: "时间须为十进制整数", })
    }
    let time = @string.parse_int64(stamp, radix=10) catch {
      _ => return Err({ line, reason: "时间超出 Int64 范围", })
    }
    keys.push(@ma.key(time, group=row[1]))
    if readings {
      values.push(row[2])
    }
  }
  Ok({ keys, values, })
}

///|
/// Blank tolerance means unlimited. Zero is an actual limit.
pub fn tolerance(text : String) -> Result[UInt64?, String] {
  let s = text.trim()
  if s.is_empty() {
    return Ok(None)
  }
  if !decimal(s, signed=false) {
    return Err("容差须为非负整数，留空表示不限")
  }
  let value = @string.parse_uint64(s, radix=10) catch {
    _ => return Err("容差超出 UInt64 范围")
  }
  Ok(Some(value))
}
