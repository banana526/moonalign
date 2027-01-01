///|
/// Strings keep 64-bit integers exact across the JSON/JavaScript boundary.
#derive(ToJson)
priv struct Line {
  time : String
  group : String
  status : String
  candidate : Int32?
  observed : String?
  gap : String?
}

///|
#derive(ToJson)
priv struct Output {
  rows : Array[Line]
  sources : Array[Array[String]]
  values : Array[String]
  matched : Int32
  expired : Int32
  missing : Int32
  p50 : String?
  p95 : String?
}

///|
fn line(k : @ma.Key, d : @ma.Decision) -> Line {
  let status = match d {
    Matched(_) => "ok"
    TooFar(_) => "stale"
    UnknownGroup => "group"
    NoCandidate => "direction"
  }
  let time = k.time.to_string()
  match d {
    Matched(h) | TooFar(h) =>
      {
        time,
        group: k.group,
        status,
        candidate: Some(h.row),
        observed: Some(h.time.to_string()),
        gap: Some(h.distance.to_string()),
      }
    _ =>
      {
        time,
        group: k.group,
        status,
        candidate: None,
        observed: None,
        gap: None,
      }
  }
}

///|
fn run(
  events : String,
  readings : String,
  mode : String,
  allow : Bool,
  limit : String,
) -> String {
  let a = match @csv.parse(events, readings=false) {
    Ok(t) => t
    Err(e) => return "事件表第 \{e.line} 行，\{e.reason}"
  }
  let b = match @csv.parse(readings, readings=true) {
    Ok(t) => t
    Err(e) => return "读数表第 \{e.line} 行，\{e.reason}"
  }
  if a.keys.is_empty() {
    return "请至少输入一个事件"
  }
  let tolerance = match @csv.tolerance(limit) {
    Ok(v) => v
    Err(e) => return e
  }
  let direction : @ma.Direction = match mode {
    "past" => Backward
    "next" => Forward
    "near" => Nearest
    _ => return "匹配方向无效"
  }
  let rule = @ma.policy(direction~, exact=allow, tolerance?)
  let decisions = @ma.index(b.keys).query(a.keys, rule~)
  let summary = @ma.audit(a.keys, decisions).unwrap().overall
  let output : Output = {
    rows: Array::makei(a.keys.length(), fn(i) { line(a.keys[i], decisions[i]) }),
    sources: b.keys.map(fn(k) { [k.group, k.time.to_string()] }),
    values: b.values,
    matched: summary.matched,
    expired: summary.too_far,
    missing: summary.no_candidate + summary.unknown_group,
    p50: summary.p50.map(fn(n) { n.to_string() }),
    p95: summary.p95.map(fn(n) { n.to_string() }),
  }
  ToJson::to_json(output).stringify()
}

///|
#cfg(target="js")
extern "js" fn register(
  f : (String, String, String, Bool, String) -> String,
) -> Unit =
  #| f => {globalThis.moonAlign = f}

///|
#cfg(not(target="js"))
fn register(f : (String, String, String, Bool, String) -> String) -> Unit {
  println(f("3,a", "2,a,5", "past", true, ""))
}

///|
fn main {
  register(run)
}
