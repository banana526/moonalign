# MoonAlign · 让不同步的记录按时间关联

**当事件发生时，哪些信息已经可用？** MoonAlign 是一个纯 MoonBit 的分组时间关联与分析基础库。它返回原始行号、时间差和拒绝原因，调用方可以保留自己的业务类型；核心库无需 Python、数据库或外部服务。

例如湿度探头在第 0、2、4 秒分别上报 60%、62%、63%，温度探头在奇数秒采样。给每条温度记录匹配同设备最近的历史湿度，并设定有效期 2 秒：

| 温度采样 | 选中湿度原始行号（0 起） | 时间差 | 可用湿度 |
| ---: | ---: | ---: | --- |
| 1 s | 0 | 1 s | 60% |
| 3 s | 1 | 1 s | 62% |
| 5 s | 2 | 1 s | 63% |
| 9 s | 2（候选已过期） | 5 s | 缺失 |

## 30 秒快速体验

在源码目录执行 `python tools/offline.py`，用支持 BigInt 的现代浏览器打开生成的 `_build/MoonAlign.html`（无需服务器、CDN 或联网）。页面提供三组内置示例，可切换向前/向后/最近邻匹配、精确匹配和容差，点击结果行查看同组时间轴，并导出 JSON 或 CSV。也可以用 `python tools/pages.py` 生成同一套自包含静态站点（尚未启用自动部署）。

## 从源码运行

安装 [MoonBit 工具链](https://docs.moonbitlang.com/en/latest/tutorial/tour.html)，使用 `moonc 1.0.0-rc3` 或更新版本。在含有 `moon.mod` 的目录执行：

```sh
moon version --all
moon fmt --check
moon check --target wasm-gc --deny-warn
moon build --target wasm-gc --deny-warn
moon test --target wasm-gc --deny-warn
moon run examples/demo
moon run examples/bench --release
```

使用 JS 后端还需 Node.js。版本、后端矩阵与实测限制见 [验证记录](docs/verification.md) 和 [审查报告](docs/review-report.md)。

## 最小 MoonBit 示例

```moonbit
let left = [@ma.key(1), @ma.key(3), @ma.key(5), @ma.key(9)]
let right = [@ma.key(0), @ma.key(2), @ma.key(4)]
let rule = @ma.policy(tolerance=2)
let decisions = @ma.scan(left, right, rule~).unwrap()
let humidity = @ma.project(decisions, [60, 62, 63]).unwrap()
println(humidity[0].unwrap()) // 60
println(humidity[3] == None) // true
```

示例只对已知输入使用 `unwrap`。生产代码应处理 `Err` 与 `None`。用 `@ma.key(1, group="station-A")` 隔离站点；同组才会匹配，每个左侧事件独立选择，右侧读数可重复使用。

## 核心功能矩阵

| 输入特点 | API | 成本与行为 |
| --- | --- | --- |
| 两边时间均全局非降 | `scan` | O(L+R)，拒绝乱序并返回出错行号 |
| 乱序右表或反复查询 | `index` → `lookup/query` | 建表 O(R log R)，单次 O(log G)，原始行号不变 |
| 每个设备按时间推进 | `Index::cursor` → `batch` | 建表后累计 O(L+R)，分组独立推进，支持单组回放 |
| 两侧分批到达，只允许回看 | `stream` → `advance` | 每组常驻一条记录；迟到/跨界拒绝整批 |
| 观测数据可能事后更正 | `history` → `as_of` | 按事件时间和公布时间同时过滤，防止未来泄漏 |
| 混用时间单位/设备时钟偏差 | `normalize` / `normalize_groups` | 秒/毫秒/微秒/纳秒换算、偏移与溢出检查 |
| 重叠时间窗口 | `window` → `count_in/hits_in/fold_in` | 左右独立开闭，返回原始行号与差值 |
| 滚动数值统计 | `Index::metrics` → `measure/rolling` | 忽略缺失/非有限值，返回均值、总体方差、极值行号 |
| 规则网格重采样 | `grid` / `Index::resample` | 有限端点线性插值，拒绝外推与过宽缺口 |
| 覆盖率与容差分析 | `audit` / `Index::calibrate` | 分组覆盖率、P50/P95、目标覆盖率容差预算 |

## 三个完整应用案例

所有输入均为确定性合成数据，逻辑调用核心库，运行时会检查预期结果：

```sh
moon run examples/iot     # 工业物联网：混单位/时钟校正、多传感器融合、迟到隔离与覆盖率
moon run examples/market  # 历史行情与事件回放：多次更正、公布延迟、普通查询未来泄漏对照
moon run examples/ops     # 服务器故障诊断：故障前快照、缺失点、滚动窗口、批流一致性
```

原有 [七组短示例](examples/demo/main.mbt) 保留不变，涵盖传感器关联、成交前行情、故障前 CPU 窗口、实验室插值、设备覆盖率、跨批次流水线和校时后迟到记录。

## 交互式演示构建

- 本地离线单文件：`python tools/offline.py` → `_build/MoonAlign.html`
- 静态站点目录：`python tools/pages.py` → `_build/site/index.html`
- 浏览器端到端测试：在带 Node/Playwright/Chromium 的环境运行 `python tools/verify.py --browser`（或 `node tools/browser_test.cjs`）

页面保留项目 `LICENSE`、`THIRD_PARTY.md` 和当前 MoonBit Core 的 Apache-2.0 `LICENSE`/`NOTICE`；缺少任一许可证或必要声明时构建失败。页面不引用 CDN、远程字体或外部接口。GitHub Pages 仅提供[部署配置草案](docs/github-pages.md)，**当前没有已上线的在线演示**。

## 性能基准

`examples/bench` 使用固定种子 526，覆盖单组、多组、重复时间、高缺失、热点组、乱序输入，以及 Backward/Forward/Nearest、Stream 和 History；计时前核对 `Index.query` 和 `Cursor.batch` 的结果，有序输入另与 `scan` 对照，分别统计生成、建索引、查询并报告 1 次预热 + 7 次中位数与波动范围。默认是快速模式，`moon run examples/bench --release -- --full` 增加 100000 行完整矩阵。

云端 Wasm GC release、100000 行、最近邻优化前后摘要（ms，详见 [验证记录](docs/verification.md) 与 [审查报告](docs/review-report.md)）：

| 场景 | 建索引 | Index.query | Cursor.batch |
| --- | ---: | ---: | ---: |
| 单组 | 12.54→10.87 | 41.33→31.56 | 32.53→22.04 |
| 32 组 | 27.43→19.90 | 56.08→49.98 | 76.26→44.18 |
| 重复时间 32 组 | 20.05→18.70 | 43.12→42.30 | 47.79→33.49 |
| 高缺失 40 组 | 36.82→22.68 | 49.12→43.34 | 68.27→38.79 |

不同机器/编译目标的数据不可直接比较；峰值内存未直接测量。分析与测量边界见 [生态说明](docs/ecosystem.md)。

## 算法与复杂度

设左侧 L 条、右侧 R 条、查询组 G 条。索引按 `(time, row)` 排序并二分定位；游标跨批累计只前进；流式每组仅保留最新已提交记录；历史修订按可见时间构建单调最优时间线；数值窗口在每组上建立线段树。历史查询、游标批缓存、Nearest 二分边界查找和已排序快路径均有独立穷举参考与回归测试。

## 外部差分验证与回归测试

- `moon test` 覆盖索引/扫描/游标一致性、窗口、重采样、历史修订、校时流水线、CSV 极值、优化差分与游标失败原子性。
- `python tools/differential.py` 使用固定种子对有限小范围整数与 `pandas.merge_asof` 做外部参照比较；结果适用边界见生态文档。
- `tools/verify.py` 校验源码包、双后端、七组示例、三个完整案例、离线页面许可和静态站点构建；`--browser` 在具备 Node/Playwright 环境运行浏览器端到端测试；`--oracle` 可选 pandas 差分。
- 2027-01-01 在 Windows 独立复测，Wasm GC 与 JS 各通过 42 项测试。浏览器导出、21,888 行 pandas 对照和 5 组变异测试均通过。

## 适用范围与明确限制

- 仅支持有符号 64 位整数时间与固定时长单位；不处理日历、时区、自动单位推断。
- `Stream` 只支持回看，每组保留一条记录；`History` 仅支持同一查询时刻对事件/公布时间的双重约束，不支持撤回语义。
- 最近邻、重采样与插值可能使用未来数据，不适合严格历史回放。
- 不包含网络采集、持久化、分布式执行或多路 join 引擎。
- 完整能力边界与成熟工具对照见 [生态定位](docs/ecosystem.md)，API 细节见 [API 指南](docs/api-guide.md) 与 [设计取舍](docs/design.md)。

## 在自己的程序中使用

[Mooncakes 0.2.0](https://mooncakes.io/docs/banana526/moonalign) 对应此前发布的稳定版。要体验本次索引优化、新案例和 CSV 导出，请从本仓库源码运行。使用稳定版时，在独立应用目录执行 `moon add banana526/moonalign@0.2.0`，然后使用下方包配置。CSV 输入可额外导入 `"banana526/moonalign/csv"`。

```moonbit
// moon.pkg
import {
  "banana526/moonalign" @ma,
}
pkgtype(kind: "executable")
```

```moonbit
// main.mbt
fn main {
  let left = [@ma.key(1), @ma.key(3), @ma.key(5), @ma.key(9)]
  let right = [@ma.key(0), @ma.key(2), @ma.key(4)]
  let decisions = @ma.scan(left, right, rule=@ma.policy(tolerance=2)).unwrap()
  let humidity = @ma.project(decisions, [60, 62, 63]).unwrap()
  println(humidity[0].unwrap())
  println(humidity[3] == None)
}
```

独立工程接入方式见 [验证记录](docs/verification.md) 与 `tools/verify.py`。CSV 输入格式：事件表 `time,group`，读数表 `time,group,value`，固定表头可省略；时间需统一单位，组名保留空格，读数保留文本；支持 UTF-8 BOM、双引号转义，禁止跨行字段，每表限 1 万行、1 MiB，单行限 4096 个 UTF-16 单元。

## 许可证与第三方声明

项目代码采用 [MIT](LICENSE)，独立实现；借鉴 pandas 的 as-of 匹配语义但未移植其源码。第三方声明见 [THIRD_PARTY.md](THIRD_PARTY.md)，MoonBit Core 许可证/声明见 `licenses/`，页面构建时自动嵌入。仅发布源文件，不提交构建产物。

## 文档导航

- [完整接口](pkg.generated.mbti)
- [API 使用指南](docs/api-guide.md)
- [实现与取舍](docs/design.md)
- [生态定位与能力边界](docs/ecosystem.md)
- [验证记录](docs/verification.md)
- [独立审查报告](docs/review-report.md)
- [GitHub Pages 草案](docs/github-pages.md)
- [版本变化](CHANGELOG.md)
