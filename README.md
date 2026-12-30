# MoonAlign · 让不同步的记录按时间关联

**当事件发生时，哪些信息已经可用？** MoonAlign 是纯 MoonBit 的分组时间关联库。它返回原始行号、时间差和拒绝原因，调用方可以保留自己的业务类型。无需 Python、数据库或外部服务即可使用核心库。

例如湿度探头在第 0、2、4 秒分别上报 60%、62%、63%。温度探头在奇数秒采样。给每条温度记录匹配同设备最近的历史湿度，并设定有效期 2 秒。

| 温度采样 | 选中湿度的原始行号（从 0 开始） | 时间差 | 可用湿度 |
| ---: | ---: | ---: | --- |
| 1 s | 0 | 1 s | 60% |
| 3 s | 1 | 1 s | 62% |
| 5 s | 2 | 1 s | 63% |
| 9 s | 2（候选已过期） | 5 s | 缺失 |

## 从源码运行

安装 [MoonBit 工具链](https://docs.moonbitlang.com/en/latest/tutorial/tour.html)，使用 `moonc 1.0.0-rc3` 或更新版本。在含有 `moon.mod` 的目录执行以下命令。使用 JS 后端还需 Node.js。版本与实测见 [验证记录](docs/verification.md)。

```sh
moon version --all
moon check --deny-warn
moon build
moon test
moon run examples/demo
moon run examples/bench --release
```

[七组可执行示例](examples/demo/main.mbt) 涵盖传感器关联、成交前行情、故障前 CPU 窗口、实验数据插值、设备覆盖率、跨批次流水线和设备时钟校正。所有输入均为合成数据。

### 校时后才发现的迟到记录

设备 A 上报 1 秒，校正 −20 毫秒后是 980 毫秒。系统处理完截至 1000 毫秒的记录后，设备 B 送来 1080 和 1120 毫秒两条数据。B 的时钟快了 80 毫秒，第一条校正后恰好落在已关闭的 1000 毫秒边界。直接按原始时间处理会漏掉这次迟到。

第七个示例先用 `normalize_groups` 校时，整批被 `ClosedThrough(1000)` 拒绝。调用方隔离 B1，重试 B2 和原来的查询，得到 `late B1 at 1000 ms | retry=A1,B2`。迟到行不占用已提交行号。[端到端测试](alignment_pipeline_test.mbt) 还检查了校时导致跨组顺序反转、容差边界和重试结果与离线回放一致。

## 用自己的 CSV 验证

在源码目录运行 `python tools/offline.py`，打开生成的 `_build/MoonAlign.html`。构建需要 Python 3、MoonBit 及配套 Core，网页运行只需支持 BigInt 的现代浏览器，无需启动服务器。每次生成时都会嵌入本机所用 Core 的许可与 NOTICE，可展开页脚查看。

1. 选择“温湿度传感器”，点击第 9 秒的事件。读数表最近一条历史数据在第 4 秒，差值为 5，默认容差为 2，结果被拒绝。
2. 将最大时间差改成 5 并重新计算。边界包含在容差内，此时可用读数为 63%。切换至最近时间会选择第 10 秒的读数，说明最近邻可能看到未来信息。
3. 粘贴或导入两张表，点击任意结果查看同组时间轴。切换到“仅未匹配”可定位原因。导出 JSON 保留全部输入与事件，时间和差值为十进制字符串，`candidate` 为从 0 开始的读数位置，只有 `status=ok` 才能用作已接受的业务值。

事件表为 `time,group`，读数表为 `time,group,value`，固定表头可省略。时间需统一单位，组名保留空格，读数为文本。支持 UTF-8 BOM、双引号字段和双引号转义。忽略空行，禁止跨行字段。每表限 1 MiB、10000 条数据，单行限 4096 个 UTF-16 单元。图上同像素标记可能重叠，精确数值见明细。

## 在自己的程序中使用

若 [Mooncakes](https://mooncakes.io/docs/banana526/moonalign) 已收录 0.2.0，在独立应用目录执行 `moon add banana526/moonalign@0.2.0`，然后使用下方的包配置和示例。使用 CSV 输入时可额外导入 `"banana526/moonalign/csv"`。从本仓库执行 `python tools/verify.py --registry` 可以在独立目录验证注册表安装和两种后端调用。

从源码包直接试用时，参照 [示例包配置](examples/demo/moon.pkg) 在本模块下建立子包。独立工程的接入方式已在 `tools/verify.py` 的 `downstream` 中实测。将本库与应用放在同一空目录的 `lib` 和 `consumer` 两个子目录内，在应用的 `moon.mod` 中声明 `import { "banana526/moonalign@0.2.0" }`。在共同父目录运行 `moon work init lib consumer`，进入应用目录执行 `moon run .`。可参考 [MoonBit 工作区说明](https://docs.moonbitlang.com/en/latest/toolchain/moon/module.html#dependency-management)。以下为应用的 `moon.pkg` 和 `main.mbt`。

```moonbit
import {
  "banana526/moonalign" @ma,
}

pkgtype(kind: "executable")
```

```moonbit
fn main {
  let left = [@ma.key(1), @ma.key(3), @ma.key(5), @ma.key(9)]
  let right = [@ma.key(0), @ma.key(2), @ma.key(4)]
  let rule = @ma.policy(tolerance=2)
  let decisions = @ma.scan(left, right, rule~).unwrap()
  let humidity = @ma.project(decisions, [60, 62, 63]).unwrap()
  println(humidity[0].unwrap()) // 60
  println(humidity[3] == None) // true
}
```

示例只对已知输入使用 `unwrap`。生产代码应处理 `Err` 与 `None`。用 `@ma.key(1, group="station-A")` 隔离站点。同组才会匹配，每个左侧事件独立选择，右侧读数可重复使用。

## 如何选择算法

设左侧有 L 条记录，右侧有 R 条，查询所在组有 G 条。哈希表操作按平均常数时间计。

| 输入特点 | API | 成本与行为 |
| --- | --- | --- |
| 两边时间均全局非降 | `scan` | O(L+R)，拒绝乱序并返回出错行号 |
| 乱序右表或反复查询 | `index` → `lookup/query` | 建表 O(R log R)，单次 O(log G)，原始行号不变 |
| 每个设备按时间推进 | `Index::cursor` → `batch` | 建表后累计 O(L+R)，分组独立推进，支持单组回放 |
| 两侧分批到达，只允许回看 | `stream` → `advance` | 每组常驻一条记录。调用方需保证封闭区间内数据到齐 |
| 观测数据可能事后更正 | `history` → `as_of` | 建表 O(R log R)，按事件时间和公布时间同时过滤 |
| 频繁查看重叠窗口 | `Index::metrics` → `measure/rolling` | 索引外再用 O(R) 空间，每次 O(log G) |

## 语义约定

- 时间为有符号 64 位整数，差值和容差用无符号 64 位整数。用 `normalize` 或 `normalize_groups` 统一秒、毫秒、微秒、纳秒。默认拒绝精度损失，偏移以目标单位计。跨设备偏移可能改变顺序，用 `profile` 查看乱序、重复与最大空档。
- 默认 Backward 选不晚于查询的最后一条。Forward 选不早于查询的第一条。Nearest 等距时偏向过去。`exact=false` 排除全部同刻记录。容差包含边界。
- `Matched` 可取值。`TooFar` 保留过期候选供诊断，`NoCandidate` 表示组内没有符合方向的记录，`UnknownGroup` 表示找不到该组。后三种情况的 `row()` 均为空。
- `Stream` 每批覆盖 (上一水位, 本次水位]。首批无下界。迟到数据和跨界输入会拒绝整批。按已收到的组判断缺组，未来批次不影响当前判断。右表行号累计到 Int32 上限后应重建。若组数无限增长，状态也会随之增长。
- `history` 在事件发生和版本公开后才能使用该版本。按事件时间、公布时间、原始行号依次取最大。`inclusive=false` 对两个时间都使用严格小于。容差从事件发生时起算。
- `count_in/hits_in/fold_in` 支持左右独立开闭。数值窗口忽略缺失及非有限值，返回忽略数、均值、总体方差及极值行号。方差中间量溢出时返回空。
- `grid` 要求给出点数上限。`resample` 精确同刻取最后一条，否则用左侧最后一条与右侧第一条线性插值。拒绝外推、缺失端点和过宽区间。插值和最近邻可能使用未来数据，不适合严格历史回放。
- `audit` 按组报告覆盖率及已接受时间差的 P50/P95。`calibrate` 可用历史样本估计达到目标覆盖率所需的最小容差。目标以万分数表示，缺组记录也计入分母。阈值应另在留出集上验证。

[完整接口](pkg.generated.mbti) · [实现与取舍](docs/design.md) · [验证记录](docs/verification.md) · [版本变化](CHANGELOG.md) · [许可与参考来源](THIRD_PARTY.md)

独立实现，项目代码采用 [MIT](LICENSE)。借鉴 pandas 的 as-of 匹配语义，未移植 pandas 源码。仅发布源文件，不随包提供构建产物。
