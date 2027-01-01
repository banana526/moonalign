# MoonAlign API 使用指南

本文件补充 `pkg.generated.mbti` 的签名索引，说明输入顺序、时间单位、行号、错误、复杂度与常见用法。完整签名以 `moon info` 生成的 [pkg.generated.mbti](../pkg.generated.mbti) 为准。

## 基础约定

- `Key` 由有符号 64 位 `time` 和 `group: String` 组成；所有输入必须使用同一时间单位（可先用 `normalize` / `normalize_groups` 转换）。
- `distance(a, b)` 返回无符号 64 位差值，覆盖 `Int64` 最小值到最大值的完整范围。
- `Hit.row` 是原始右表数组的 0 基位置。`Decision::row()` 仅对 `Matched` 返回 `Some(row)`；`TooFar` 保留候选供诊断但不可当作已接受值。
- `Policy` 的默认方向是 `Backward`，`exact=true` 允许同刻，`tolerance=None` 不限制；容差边界包含在内。
- 错误通过 `Result` 或 `Problem` / `ClockError` 返回，不静默丢弃错误行。

## 最小示例

```moonbit
let left = [@ma.key(1), @ma.key(3), @ma.key(5), @ma.key(9)]
let right = [@ma.key(0), @ma.key(2), @ma.key(4)]
let rule = @ma.policy(tolerance=2)
let decisions = @ma.scan(left, right, rule~).unwrap()
let values = @ma.project(decisions, [60, 62, 63]).unwrap()
// values[0] == Some(60), values[3] == None
```

示例只对已知输入使用 `unwrap`；生产代码应处理 `Err` 与 `None`。

## 主要 API 与复杂度

### `index(right)` / `Index::lookup(k, rule~)` / `Index::query(left, rule~)`

- **顺序要求**：右表可乱序；结果中的 `Hit.row` 始终指向原始 `right` 下标。查询可任意顺序重复调用。
- **复杂度**：建索引 O(R log R)；单次查询平均 O(log G)，其中 G 为查询所在组的记录数。空间 O(R)。
- **适用场景**：静态右表、乱序查询、最近邻与双向查找。`Index::cursor` 共享同一只读索引。

### `scan(left, right, rule~)`

- **顺序要求**：左右表都必须按 `time` 全局非降；违反时返回 `Err(Unsorted(side, row, previous, current))`，不产生部分结果。
- **复杂度**：时间 O(L+R)，空间 O(L)（最近邻保存前驱行号）；单向策略直接写入结果数组。
- **适用场景**：已经按时间排序的批处理数据。

### `Index::cursor(rule~)` / `Cursor::batch(left)` / `rewind(group)`

- **顺序要求**：同一组内每次批次的查询时间必须非降；不同组可以独立交错推进。出错时整批不提交，错误中的行号是批内位置。
- **复杂度**：建索引后，跨成功批次每组每条右表记录最多向前扫描一次，累计 O(L+R) 加 Map 开销；空间 O(组数)。
- **适用场景**：设备/服务器按时间持续到达的查询，或需要 `rewind(group)` 回放单组。

### `stream(exact~, tolerance?)` / `Stream::advance(left, right, through~)`

- **顺序要求**：每次提交的批次内左右表都必须全局非降；批次覆盖 `(上一水位, through]`，首批无下界；数据在水位或以下返回 `ClosedThrough`，越过 `through` 返回 `NotReady`，整批原子拒绝。
- **复杂度**：累计 O(L+R)；空间每组常驻一条最近右表记录。右表行号按已接受全局序列累计，达到 Int32 上限前需重建。
- **局限**：只支持回看方向；最早只能判断本批已收到的组，未来批次不参与当前 `UnknownGroup` 判断。

### `history(revisions)` / `History::as_of(k, inclusive~, tolerance?)`

- **语义**：每条 `Revision` 同时包含事件 `Key` 与公布时间 `published`。只有事件时间和公布时间都不晚于查询时刻（`inclusive=false` 时均严格小于）才可用；按事件时间、公布时间、原始行号依次取最大。
- **复杂度**：建表 O(R log R)，单次查询 O(log R)；空间 O(R)。
- **局限**：不支持撤回事件的独立时钟或任意两套查询时间；容差从事件时间起算。

### `normalize` / `normalize_groups`

- **语义**：在秒、毫秒、微秒、纳秒间换算，再按目标单位加有符号偏移；默认 `Reject` 拒绝精度损失，支持 `Floor`/`Ceiling`；溢出返回 `ScaleOverflow`/`OffsetOverflow`，缺配置返回 `Unconfigured`，错误行号指向原始批次。
- **注意**：不处理日历和时区；跨组偏移可能改变全局顺序，建议配合 `profile` 检查。

### `Window` / `count_in` / `hits_in` / `fold_in`

- **语义**：以查询时刻为中心，左右半径独立、端点独立开闭；使用无符号距离比较，不构造可能溢出的 `center ± radius`。
- **复杂度**：每次计数/二分查询 O(log G)，枚举 O(log G + 命中数)；`hits_in` 会分配结果数组，密集窗口优先 `fold_in`。

### `Index::metrics` / `MetricIndex::measure` / `rolling`

- **语义**：按原始右表顺序传入 `Array[Double?]`，缺失和非有限值计入 `skipped`；返回有效数、均值、总体方差和带原始行号的极值。方差中间量溢出时 `variance=None`。
- **复杂度**：建树 O(R)，每次查询 O(log G)，空间 O(R)。

### `grid` / `Index::resample`

- **语义**：`grid` 必须给出点数上限；`resample` 精确同刻取最后一条，否则用左侧最后一条与右侧第一条线性插值；拒绝外推、缺失端点和超过 `max_gap` 的区间。
- **局限**：最近邻与插值可能使用未来数据，不适合严格历史回放；不处理日历网格。

### `audit` / `Index::calibrate`

- **语义**：`audit` 按组汇总匹配、过期、缺失、未知组和已接受时间差的 P50/P95；`calibrate` 用历史查询距离估计达到目标覆盖率（万分数）所需的容差。缺组记录计入总分母；阈值应另在留出数据验证。

## CSV 子包

`@csv.parse(text, readings~, limit?)` 解析严格单行 CSV，支持 UTF-8 BOM、双引号与双引号转义、保留组名空格；错误返回物理行号（含表头）。每表默认最多 10000 行、单行最多 4096 个 UTF-16 单元，禁止跨行字段。`@csv.tolerance(text)` 将空白视为无限制，零是实际容差，拒绝负值和溢出。
