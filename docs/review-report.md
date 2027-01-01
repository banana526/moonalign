# MoonAlign 开发版验证报告

本轮以稳定版提交 `b139066` 为基线。性能表来自云端初测，功能验证另在 Windows 独立复跑。

## 1. 环境

- `moon 0.1.20261218 (6ec65ea 2026-12-18)`
- `moonc v1.0.0-rc3+59b6157b9 (2026-12-22)`
- `moonrun 0.1.20261218 (6ec65ea 2026-12-18)`
- 云端运行 Wasm GC，Windows 复测追加 Node、Edge、Playwright、Python 3.12、pandas 2.2.2 和 NumPy 1.26.4。

## 2. 已完成功能与验证

### 2.1 在线交互演示与静态站点

- 重写 `tools/preview.html`：三栏引导、响应式布局、六项统计（成功率、匹配/总数、过期率、缺失率、P50、P95）、历史/未来读数区分、容差区间、同刻重复聚合、候选行号列、JSON/CSV 导出与公式注入防护（文本单元格以 `= + - @ Tab CR` 开头时加前导单引号）。
- `examples/offline/main.mbt` 增加 `p50` 输出，已有 JSON 字段与匹配语义保留。
- `tools/offline.py` 保留离线单文件构建，增加缺失许可证/声明文件显式失败与可指定输出路径；新增 `tools/pages.py` 生成 `_build/site/index.html` 与 `.nojekyll`。
- 新增 `docs/github-pages.md` 部署配置草案，未启用自动部署，未发布站点。
- 扩展 `tools/browser_test.cjs`：保留既有断言，增加同组相邻 2^53 时间、重复读数选行、统计值、CSV 下载、前导公式字符转义与图例检查。

### 2.2 性能与算法工程

- 复查并保留 `index.mbt`（已排序快路径、Nearest 二分查找与重复范围边界）和 `cursor.mbt`（批内 Slot 缓存）优化。
- 新增 `reference_test.mbt`：独立穷举参考实现 `brute_lookup` 对全部方向、同刻策略、极端 Int64 时间、重复时间、全同时间、首尾元素与缺失组进行差分；新增游标跨组失败原子性、空批次、失败后重试与全新游标一致性测试；新增 README 最小示例可执行性测试。
- `examples/bench/main.mbt` 扩展为固定种子 526 的矩阵：
  - 场景：single、multi32、duplicates32、missing40、hotspot16、unsorted32。
  - 规模：快速模式 1000/10000；`--full` 增加 100000。
  - 路径：数据生成、索引构建、scan、Index.query、Cursor.batch；另测 Backward/Forward/Nearest、Stream 分批、History 修订查询。
  - 计时前核对实现结果一致（unsorted 场景 scan 不适用）；每项预热 1 次、正式 7 次，输出中位数与 min-max 波动范围。
- 真实缺陷：扩展基准中 `unsorted32` 行误在计时阶段调用不适用的 `scan` 导致运行时 abort；已改为显示 `n/a` 并在计时前跳过该场景的 scan 校验。

### 2.3 性能实测摘要（云端 Wasm GC release，ms，中位数）

完整矩阵包含 gen/build/scan/index/cursor 的波动范围；以下摘录 100000 行关键结果（同机一次性运行，主机调度波动明显）：

| 场景 | n | build | scan | Index.query | Cursor.batch |
| --- | ---: | ---: | ---: | ---: | ---: |
| single | 100000 | 11.87 | 51.79 | 57.61 | 48.85 |
| multi32 | 100000 | 19.61 | 93.39 | 52.69 | 38.88 |
| duplicates32 | 100000 | 21.13 | 73.43 | 40.22 | 32.16 |
| missing40 | 100000 | 22.34 | 77.35 | 41.97 | 35.28 |
| hotspot16 | 100000 | 15.41 | 64.19 | 42.86 | 32.33 |
| unsorted32 | 100000 | 36.14 | n/a | 48.80 | 44.32 |

方向、Stream、History 摘要（100000 行）：

- multi32：Backward index 51.32 / cursor 35.01；Forward 46.88 / 35.36；Nearest 47.74 / 37.39。
- duplicates32：Backward index 41.01 / cursor 32.01；Forward 40.47 / 33.04；Nearest 66.32 / 34.02。
- Stream 5 批累计中位数：1000 行 1.00；10000 行 7.09；100000 行 66.91。
- History：1000 行 build 1.10 / query 0.36；10000 行 build 15.86 / query 1.78；100000 行 build 99.57 / query 28.07。

注意：本轮同机复跑波动较大（部分列 min-max 跨度超过中位数），不同机器与不同后端结果不可直接比较；未测量峰值内存，只记录复杂度和数据结构空间上界。上一轮优化前后 100000 行对照保留在 `docs/verification.md`，但本轮 `single` 100000 Index.query 出现的 57.6ms 明显高于上一轮 31.6ms，说明主机环境不稳定，不能据此宣称稳定增速。

### 2.4 三个完整案例

- `examples/iot`：混合单位/时钟校正、跨组融合、重复时间行号、过期/缺失原因、覆盖率、迟到校正读数拒收与重试 payload 对齐。
- `examples/market`：多标的、重复时间、多次更正、公布延迟、普通 Backward/Nearest 未来泄漏对照、严格历史查询与同刻边界。
- `examples/ops`：多服务器、故障前最近监控、缺失 CPU/内存/响应点、滚动窗口统计、容差边界与过期、Stream/scan/index 一致性、数据质量提示。

三个案例均为确定性合成数据，逻辑内断言预期结果，本机运行均通过。

### 2.5 文档

- 新增 `docs/ecosystem.md`：使用动机、相等连接局限、能力场景表、与 pandas.merge_asof 公开语义客观对照、MoonBit 复用价值、已实现/有限支持/暂未支持、性能与外部对照边界；明确删除无依据的生态唯一性/性能声明，标注当前离线未核实生态现状。
- 新增 `docs/api-guide.md`：顺序、单位、行号、错误、复杂度、边界与最小示例；在核心类型/函数上补充文档注释。
- 优化 `README.md`：30 秒体验、快速运行、最小示例、功能矩阵、三个案例、页面构建、性能摘要、限制、Mooncakes 与文档导航；未虚构徽章、在线链接或测试状态。
- 新增 `docs/github-pages.md`：静态站点构建与未启用的部署草案。

## 3. 2027-01-01 独立复测

从生成的源码包解压到临时目录，使用独立应用导入并调用公开接口。全量性能基准和变异测试单独运行。

| 项目 | 结果 |
| --- | --- |
| 格式、检查、构建 | Wasm GC 和 JS 均通过，启用警告即失败 |
| MoonBit 测试 | 两个后端各通过 42 项 |
| 示例 | 七组基础示例及设备、行情、监控三个独立案例在两个后端均通过 |
| 浏览器 | 离线导入、相邻大整数、重复行、JSON 与 CSV 下载、公式防护、窄屏及许可声明通过 |
| pandas 对照 | Wasm GC 6,948 行，JS 14,940 行 |
| 变异测试 | 5 种错误均被检出 |
| 完整基准 | 运行到 100,000 行，内部一致性检查通过 |

复测发现并修正两处验证问题。静态站点检查需要将临时目录名转换为 Path 后拼接路径。CSV 按事件输出匹配结果，未选中的重复读数只在 JSON 原始表保留。测试现逐行核对两种导出各自应包含的数据。

## 4. 公开 API 与许可证检查

- 重新生成接口文件后，已有接口仅文件头注释变化，公开函数/类型/错误枚举签名保持不变；新增内容均为测试、示例、文档、演示页面与内部实现优化。
- 未修改 `moon.mod`、`LICENSE`、`THIRD_PARTY.md`、`licenses/`；未引入外部依赖。
- `tools/offline.py` 现在在任何必需许可证/声明文件缺失时抛出 `ValueError`，页面生成后仍校验 `globalThis.moonAlign`、Apache/MIT 声明、NOTICE 和版本标记。

## 5. 静态页面

已验证离线页和静态站点的构建。若需上线，按 [部署说明](github-pages.md) 配置 Pages。当前未部署。

## 6. 剩余限制

1. **中**：性能测量受主机调度波动显著影响，部分中位数与上一轮差异较大；不能将本轮数字作为跨机器或跨后端结论。
2. **中**：未测量峰值内存；内存占用仅依据结构给出复杂度上界与可复现方案。查询列包含结果数组生成与校验和，未单独拆分 JSON/CSV 序列化或格式化耗时。
3. **中**：History 独立穷举参考仅对 n<=2000 在基准中执行，更大规模依赖已有历史测试与稳定校验和；仍建议后续保留更大规模抽样参考。
4. **低**：GitHub Pages 草案未经 Actions 实际运行验证；MoonBit 生态外部现状未联网核实，文档已明确标记边界。

## 7. 其他机器完整复测方法

```sh
# 1. 基础验证
moon version --all
moon fmt --check
moon check --target wasm-gc --deny-warn
moon build --target wasm-gc --deny-warn
moon test --target wasm-gc --deny-warn
moon check --target js --deny-warn
moon build --target js --deny-warn
moon test --target js --deny-warn   # 需要 Node
moon run examples/demo
moon run examples/iot
moon run examples/market
moon run examples/ops

# 2. 性能基准
moon run examples/bench --release
moon run examples/bench --release -- --full

# 3. 页面与浏览器测试（需要 Python、Node、Playwright/Chromium）
python tools/offline.py
python tools/pages.py
python tools/verify.py --browser --oracle
python tools/mutations.py
```

页面与浏览器验证需额外准备 `NODE_PATH` 指向 Playwright 安装目录，必要时设置 `CHROME_PATH`。
