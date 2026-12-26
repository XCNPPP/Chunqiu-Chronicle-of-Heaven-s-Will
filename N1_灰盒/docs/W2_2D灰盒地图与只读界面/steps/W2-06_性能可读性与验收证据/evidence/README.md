# W2-06 · 证据目录（S1–S2 已实测，S3–S4 进行中）

> 状态：**W2-06 已开工；S1 可读性修复与 S2 性能实测已落地（阶段证据），S3–S4（正式最终截图/全量回归/只读证据复核/独立 QA/收口）尚未完成**（2026-12-26）。所属步骤：[`../README.md`](../README.md)；验收：[`../03_W2-06验收标准.md`](../03_W2-06验收标准.md)。尚未发生的独立 QA 结论不得预填。

## 1. 计划文件清单与来源

### 1.1 机器可读/摘要文档（S2 已生成性能两项；其余实现后生成）

| 文件 | 内容 | 生成方式 |
|---|---|---|
| `w2_perf_stress.json`（已生成） | 压力实测原始汇总：环境/渲染器/GPU/OS/Godot、窗口、夹具/实体统计/可见非地形数、预热/采样时长、总帧、动作计数、FPS 平均/1 秒桶最低、帧时 P50/P95/P99/最大、静态内存快照、门槛判定、脚本错误数、基线/提交、是否优化 | `tests/capture_w2_perf.gd`（非 headless，60s），由 `tests/tools/run_w2_perf.ps1` 回填退出码/日志扫描 |
| `w2_perf.md`（已生成） | 性能摘要：命令、实测值、门槛是否达标、内存/长帧口径、异常/优化前后说明、重跑方式 | 实施者由 JSON/日志整理（不得手改数值） |
| `w2_readability.md` | 可读性检查清单：8 页/地图三档/图层关闭/四季/stress/详情/悬停/设置诊断/错误态；发现的问题→修改→复验→对照截图 | 实施者实测整理 |
| `w2_tests.md` | 全量回归：W1、W2-01～06 计数/退出码、非 headless 性能/截图/冒烟命令、W1 3 年空年冒烟结果、UUID/差异 | `tests/tools/run_w2_all.ps1` 与人工复核摘要 |
| `w2_readonly.md` | W2-05 守卫复跑摘要：命令/退出码、控件与滚动计数（含若加 legend scroll 的旧/新对照）、静态扫描违规 0、负向自检/不变量摘要 | 实施者由 W2-05 测试输出整理；原始日志只在 `%TEMP%` |
| `w2_qa.md` | 独立 `qa-w2-06` 结论：只读声明、复跑命令/观测、P0/P1/P2 与关闭情况、残余风险、最终 PASS/FAIL | 独立 QA 子代理；实施者不得代写 PASS |
| `w2_verification.md` | AC-W2-01～08 逐条 PASS/FAIL/证据/命令/提交；本步最终验收汇报底稿；未用户验收前写待验收 | 实施者 QA PASS 后整理 |

### 1.2 最终截图（全部 1280×720 PNG，Git LFS，由最终代码 `tests/capture_w2_06.gd` 生成）

| 文件 | 对应需求/说明 |
|---|---|
| `w2_shell_overview.png`、`w2_shell_map.png`、`w2_shell_granary.png`、`w2_shell_finance.png`、`w2_shell_officials.png`、`w2_shell_council.png`、`w2_shell_history.png`、`w2_shell_settings.png` | 8 页只读主界面（`council`=国策与议政，对应旧骨架建议名 `w2_shell_policy.png`；`settings` 同时覆盖模型占位与关于/诊断只读） |
| `w2_map_zoom1.png`、`w2_map_zoom2.png`、`w2_map_zoom3.png` | 地图 1×/2×/3×（normal 夹具；可读性检查用） |
| `w2_layers_off.png` | 关闭若干图层后的对比（明确关闭的层，仍只读） |
| `w2_season_spring.png`、`w2_season_summer.png`、`w2_season_autumn.png`、`w2_season_winter.png` | 四季覆色（由测试内存副本改 `map.season` 驱动，来源注明测试副本） |
| `w2_stress.png` | stress 夹具 1×（236 实体/12 类，初始可见非地形实体 236≥220） |
| `w2_detail_town.png`、`w2_detail_field.png`、`w2_detail_project.png`、`w2_detail_army.png` | ≥4 类实体只读详情卡（可另补 hover/convoy 等） |
| `w2_hover_tooltip.png` | 悬停名称 tooltip（不选中的只读提示） |
| `w2_error_fixture.png`、`w2_error_recovered.png` | 夹具读取失败错误态（测试 loader 在内存注入，不改夹具）与重试恢复 |

### 1.3 历史证据（保留，不冒充最终）

- W2-02/W2-03/W2-04 各自 `steps/.../evidence/` 中的旧截图、Windows-MCP 960×540 桌面截图为各步验收时的历史记录；W2-06 最终证据以本目录重拍的 1280×720 文件为准。W2-05 只读摘要见 `../W2-05_只读红线检查/evidence/w2_readonly.md`。
- 明确不放在本目录：原始长日志、`.godot/`、用户存档、API Key、未发生结论。

### 1.4 S1 可读性阶段对照（临时探针实拍，保留作过程证据；最终以 S3 正式重拍为准）

| 文件 | 说明 |
|---|---|
| `w2_s1_gameshell_map_top.png` | GameShell 默认地图页：图例标题 20px / 正文与项 14px，右侧内部滚动条可见 |
| `w2_s1_gameshell_map_legend_scrolled.png` | 图例内部滚动到底：四季/12 类/来源全部可达 |
| `w2_s1_standalone_normal_fit.png` | 独立预览页：normal 夹具图例完整显示且自然换行 |
| `w2_s1_normal_zoom2_labels.png` | 2× 地图标签与季候徽标字号提升实拍 |
| `w2_s1_error_state.png` | 错误态紧凑提示卡（无滚动容器） |

> 阶段记录与测试结果见 [`w2_readability.md`](w2_readability.md)。这些图由临时探针生成后已移除探针脚本；S3 的 `capture_w2_06.gd` 会在最终代码上重拍全套正式证据。

## 2. S2 性能实测阶段证据

| 文件 | 说明 |
|---|---|
| `w2_perf_stress.json` | GameShell + stress 夹具、1280×720、真实渲染 60.015s 最终实测：avg 60.001 FPS、P95 16.759ms、最大 17.382ms、长帧 >250ms 为 0、预热后静态内存增长 764,150B（0.681%，判定上限 5,614,166B）、脚本错误 0；完整口径与双可见数见 JSON |
| `w2_perf.md` | 由上述 JSON 与包装日志整理的性能摘要、门槛逐项判定、双可见口径说明与重跑方式；不手改数值 |

> 命令：`pwsh -NoProfile -File N1_灰盒/tests/tools/run_w2_perf.ps1`（真实窗口约 65 秒，原始日志只写 `%TEMP%\n1_w2_06_perf`）。再次强调：`fixture_reference_visibility_ok=true` 仅指 W2-02 参考视口 1214×556 下 236≥220；GameShell 实际压测视口 1026×517 下可见非地形实体为 **196**，两项均如实记录，未用参考口径冒充外壳实测，待独立 QA 复核该口径冲突。

## 3. 当前止点

用户已于 2026-12-26 确认 D-W2-06 全部建议并开工；S1 可读性修复与 S2 性能实测/摘要已落地，后续 S3–S4（正式最终截图、全量回归/只读摘要、独立 QA、收口）继续按计划执行；独立 QA 结论与最终验收结论尚未产生，本文不预填。
