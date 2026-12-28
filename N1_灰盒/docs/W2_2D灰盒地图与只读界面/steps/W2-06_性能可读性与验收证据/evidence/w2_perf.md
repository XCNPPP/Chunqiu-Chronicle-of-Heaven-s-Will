# W2-06 · S2 性能实测摘要（真实窗口，非 headless）

> 数据源：`evidence/w2_perf_stress.json`（最终代码所跑 60.015s 采样）。本文件只复述 JSON 与包装日志，不手改数值。独立 QA（`qa-w2-06`）已复核 JSON/摘要/采集代码并独立复算可见实体：性能实测数据与门槛逐项一致，AC-W2-06-01 判 **PASS 附 P2-1 口径披露**（非阻断）；W2 整体验收仍待用户明确确认。报告见 [`w2_qa.md`](w2_qa.md)。

## 1. 复跑命令与产物

```powershell
# 从 N1_灰盒 或任意目录均可；脚本用自身位置定位工程
pwsh -NoProfile -File N1_灰盒/tests/tools/run_w2_perf.ps1
```

- 真实窗口约 65 秒（建壳+预热 2.0s，再采样 60s）；必须非 headless，使用 `res://godot/main.tscn`（GameShell 默认地图页）。
- 过程日志仅写 `%TEMP%\n1_w2_06_perf\perf_stdout.log`、`perf_stderr.log`，不提交原始长日志；汇总只写本目录的 `w2_perf_stress.json`。
- 包装脚本退出码 0；扫描 `ERROR:` / `SCRIPT ERROR` / `Parse Error` 命中 0、WARNING 行 0、脚本错误 0；`gates.wrapper_exit_zero=true`、`gates.script_errors_zero=true`、`gates.overall_ok=true`。

## 2. 环境与载体

| 项 | 实测值 |
|---|---|
| 时间 | 2026-12-26（Asia/Shanghai） |
| OS / CPU / GPU | Windows 10.0.26300 · AMD Ryzen 5 9600X 6-Core Processor · NVIDIA GeForce RTX 5060 Ti（NVIDIA） |
| Godot / 渲染器 | 4.7.2-stable (official) `ed1daf0bf001b61586d9930840f2f1394092c079` · `gl_compatibility` / OpenGL 3.3.0 |
| 窗口 | requested/display/root 均 1280×720；`window_visible_during_sampling=true`；`rendering_enabled=true`（非 headless） |
| 载体 | `res://godot/main.tscn`（GameShell），默认地图页嵌入 W2-02 `MapView`；`set_fixture_loader(func(): return W2ViewProvider.load_stress())`，生产 API 未改，无外部自动化/鼠标参与采样 |
| 夹具 | `data/fixtures/w2_stress_view.json`：236 实体、12 类；11 层初始全显；未删减夹具、未改小窗口、未隐藏图层；坐标只在内存 |
| 采样 | 预热 2.0s；采样 60.015s；`Time.get_ticks_usec()` 每 `process_frame` 帧间隔；FPS=采样总帧/实际秒数；1 秒桶按采样内秒统计帧数；P95 用 nearest-rank（升序第 ceil(0.95N) 个） |
| 动作 | 12s 周期 ×5：缩放 1→2→3→2→1（20 次）；water/settlements/labels 关开各 15 次（共 30 次切换，保持 0.75s）；选/清 6 类实体 town/field/project/army/official/convoy（各 5 次，共 30 选 30 清）；每 2.5s 切 left/right/up/down 平移（被相机夹紧拒绝的请求也计入尝试，改变帧数 left 291 / right 318 / up 182 / down 197）；`actions.all_ok=true` |

### 2.1 可见实体双口径（必须如实读）

| 口径 | 视口 / 镜头 | 地图世界可见非地形标记 | 门槛 |
|---|---|---|---|
| W2-02 参考口径（夹具基准） | 1214×556，中心 (896,512)，1× | **236** | 验收文字“≥220”：达标（`gates.fixture_reference_visibility_ok=true` 仅指这一口径） |
| GameShell 实际压测口径 | 1026×517（顶栏/左导航占用后），中心 (896,512)，1× | **196** | 低于文字 220；未改夹具/窗口/图层去凑数 |

> 冲突说明（写入 JSON `visibility_metrics.discrepancy_note`）：验收文字写“初始 1× 可见非地形实体 ≥220（W2-02 参考视口 1214×556 下为 236）”，同时 D-W2-06-01 指定必须在 GameShell 内压测；外壳使实际视口为 1026×517，因此可见 196。**性能指标全部来自 GameShell 实跑（196）**，参考口径 236 只作夹具统计，不冒充外壳实测。**独立 QA 裁定（2026-12-26）**：在 1280×720 GameShell 既有布局下，同时满足“不改窗口/外壳布局/已封版夹具/图层”且实显 ≥220 在数学上不可行；196 是对 236 个完整实体、11 层全开真实压力场景的活动视口诚实读数，性能结论仍成立，属需求口径冲突，列 **P2-1 残余风险，非 P0/P1、不阻断 PASS**。**验收口径须用户知情确认**：“≥220”绑定 W2-02 参考视口（实测 236）；GameShell 1280×720 实际地图视口实显 196，压测未改夹具/窗口/图层。禁止改夹具/缩窗口/隐藏图层把 196 写成 220。

## 3. 实测结果与门槛判定

| 指标 | 实测 | 门槛/口径 | 判定 |
|---|---|---|---|
| 采样时长 / 总帧 | 60.015s / 3601 帧 | ≥60s，真实渲染窗口 | 达成 |
| 平均 FPS | **60.001** | ≥30 必过；目标 60 亦达成（`target_avg_fps_60_hit=true`） | PASS |
| 每 1 秒桶 FPS | 最低 **60.0**（第 0 桶；其余 60，末桶 61；zero_buckets=0，eligible=60） | 记录最低 1s 桶 | — |
| 帧时 P95 | **16.759ms** | ≤33.3ms | PASS |
| 帧时 P50 / P99 / 最大 | 16.666ms / 16.805ms / **17.382ms** | 记录 | — |
| >33.3ms 帧数 | 0 | — | — |
| 长帧 >250ms | **0** | 必须为 0 | PASS |
| 100–250ms 尖峰帧 | 0 | 记录 | — |
| 脚本错误 / 崩溃 | 0 / 0（wrapper 退出码 0、stderr 空） | 必须为 0 | PASS |

## 4. 静态内存口径与实测

- 口径：`OS.get_static_memory_usage()`；开始=建壳前；预热后=基线；每 15s（15/30/45/60）；结束再读一次。增长=预热后→结束，上限 `max(5% × 预热后, 2MiB)`；另要求预热后、15s、30s、45s、60s 四点**不连续单调上升**（`monotonic_rising=false` 才过）。
- 实测：开始 35,502,545 B；预热后 **112,283,301 B**；t15 112,863,563 B；t30 113,396,675 B；t45 113,453,779 B；t60 113,047,403 B；结束 113,047,451 B。
- 预热后增长 **764,150 B（0.681%）**，上限 **5,614,166 B**；四点先升后在 60s 回落 → `growth_ok=true`、`quarter_points_valid=true`、`monotonic_rising=false`、`memory.ok=true`。全进程静态内存峰值 142,601,393 B 原样保留在 JSON `memory_snapshots_bytes.peak`（含预热前建壳/资源初始化，不用于增长判定）。

## 5. 判定与“是否优化”

- `gates`：`runtime_metrics_ok=true`、`actions_ok=true`、`fixture_reference_visibility_ok=true`、`script_errors_zero=true`、`wrapper_exit_zero=true`、`overall_ok=true`；`verdict.ok=true` 且 checks（avg_fps_ge_30 / p95_le_33_3ms / long_frames_zero / memory_ok / script_errors_zero）全 true。
- 这是 W2-06 在同一夹具、同一机器上的首次/最终诚实实测；达到各项性能门槛，**未做专门性能优化**，也未保留“优化前性能数据”（不存在的阶段不为凑数编造）。S1 只调整字号/图例排版并复验，非性能优化；不新增玩法、不改经济/存档/契约。
- 口径项：文字“可见非地形实体 ≥220”在 GameShell 实际口径为 196，按上节单列；**独立 QA 复核并裁定为 P2-1 验收口径冲突，不判为性能或证据缺陷，不影响 PASS**；不得把参考 236 写成外壳实测。已披露供用户验收确认。

## 6. 备注

- 首次包装暴露 PowerShell `PSCustomObject` 新属性赋值错误（`在此对象上找不到属性“wrapper_elapsed_seconds”`），已改 `Add-Member -Force`，并重新跑完完整 60s；当前 JSON 来自修复后的最终实跑。
- 夹具/用户目录未改；原始日志在 `%TEMP%`，不提交 `%TEMP%` 路径所指写的日志以外文件。
