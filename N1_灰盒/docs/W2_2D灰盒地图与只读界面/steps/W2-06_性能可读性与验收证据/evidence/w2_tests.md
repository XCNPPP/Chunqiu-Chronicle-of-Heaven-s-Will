# W2-06 · 全量回归与实测记录

> 状态：**S3 自测完成；独立 `qa-w2-06` 已只读复核并 PASS（无 P0/P1；全量回归、非 headless 复拍 26 张字节一致、可见实体独立复算），S4 收口完成**（2026-12-26）。本文件记录真实跑过的命令与输出/W2-06 套件构成；QA 报告见 [`w2_qa.md`](w2_qa.md)，不预填用户验收结论。所属步骤：[`../README.md`](../README.md)。

## 1. 环境与基线

| 项 | 值 |
|---|---|
| 工程 | `N1_灰盒/project.godot`（Godot 4.7.2-stable official `ed1daf0bf001b61586d9930840f2f1394092c079`） |
| 系统 / GPU / 渲染器 | Windows 10.0.26300 · AMD Ryzen 5 9600X · NVIDIA GeForce RTX 5060 Ti · `gl_compatibility` / OpenGL 3.3.0 |
| 分支 | `n1-greybox`（未合并、未推送） |
| 已验证提交 | S1 `ebf24ac`（可读性）、S2 `10719d9`（性能与 W2-06 测试）、S3 `508fd83`（最终截图与证据）；独立 QA 复核 HEAD=`508fd83`；S4 收口提交与哈希补记见 CHANGELOG |
| 基准窗口 | 1280×720（真实窗口，非 headless） |

## 2. Headless 全量回归（W1 + W2-01～06）

执行时间 2026-12-26 19:08:13；命令：

```powershell
pwsh -NoProfile -File N1_灰盒/tests/tools/run_w2_all.ps1
```

runner 退出码 **0**，总判定 **PASS**：

| 套件 | 通过 | 失败 | 退出码 | ERROR/SCRIPT/Parse 行 | 结论 |
|---|---:|---:|---:|---:|---|
| W1 | 223 | 0 | 0 | 0 | PASS |
| W2-01 | 60 | 0 | 0 | 0 | PASS |
| W2-02 | 99 | 0 | 0 | 0 | PASS |
| W2-03 | 103 | 0 | 0 | 0 | PASS |
| W2-04 | 102 | 0 | 0 | 0 | PASS |
| W2-05 | 150 | 0 | 0 | 0 | PASS |
| W2-06 | 64 | 0 | 0 | 0 | PASS |

原始 stdout/stderr 仅在 `%TEMP%\n1_w2_06_tests\`，按仓库约定不提交长日志。

### 2.1 W2-06 套件构成（64 通过 / 0 失败）

- **性能统计 helper 29 项**：nearest-rank P50/P95/P99（含乱序、空集、NaN/负数清洗）；200ms 尖峰与 300ms 长帧分界；1 秒桶最低 FPS 与零桶；内存预热后增长 5% / 2MiB 双门槛、四点非连续单调、缺失点不判过；avg/p95/长帧/脚本错误/内存/NaN 的判定边界（30 FPS、33.3ms 边界）。
- **W1 空年冒烟 8 项**：在内存 `RulesCore.create`（不写档）→ `run_years(3)` 返回 ok → 真实推进 **1080 日**；`finished=true`、`years_completed=3`，终局时钟 `-767-01-01`；不伪造资源/标记/效果；不创建、不写入、不改动 `user://n1_greybox`。
- **可读性静态断言 18 项**：`N1Theme` 正文/小字 ≥14px、标题 ≥20px，源码实际常量 BODY=16 / SMALL=14；中文字体 SystemFont 回退链；渲染器季候徽标 14px、三档标签 `[14,16,18]`；预览图例正文 14 / 标题 20；图例内容在带 `scroll_view` 元数据的 `LegendScroll` 内而非靠裁剪；11 层固定顺序未变；GameShell 统一主题与占位/只读说明持续存在。
- **图例滚动运行期 9 项**：1280×720 GameShell stress 下 `LegendScroll` 存在、带 `scroll_view` 白名单元数据、纵向可滚动；`vbar.max > page` 证明受压进入滚动；能滚到底（末项/来源可达）；在预览矩形内不越界、无横向溢出。

## 3. 非 headless 实测

### 3.1 性能压测（60 秒真实渲染窗口）

命令与产物：`pwsh -NoProfile -File N1_灰盒/tests/tools/run_w2_perf.ps1`；原始日志仅写 `%TEMP%\n1_w2_06_perf\`，汇总写入本目录 [`w2_perf_stress.json`](w2_perf_stress.json) 与 [`w2_perf.md`](w2_perf.md)。最终采样生成于 2026-12-26 19:01:36（代码为 S2 `10719d9`；其后仅新增/调整截图采集脚本与文档，未改运行时代码）。

- 载体：`res://godot/main.tscn`（GameShell 默认地图页），`W2ViewProvider.load_stress()` 注入；stress 夹具 236 实体 / 12 类、11 层全显，未改夹具/窗口/渲染。
- 时长 60.015s / 3601 帧；动作 5 个 12s 周期（缩放 20、图层开关 30、选中/清除各 30、平移四向尝试；`actions.all_ok=true`）。
- 平均 **60.001 FPS**；最低 1 秒桶 60.0；P50 16.666ms、P95 **16.759ms**、P99 16.805ms、最大 **17.382ms**；>33.3ms 帧 0；>250ms 长帧 **0**；100–250ms 尖峰 0。
- 静态内存：开始 35,502,545 B；预热后 112,283,301 B；结束 113,047,451 B；增长 **764,150 B（0.681%）**，上限 5,614,166 B；四点（预热后/15/30/45/60s）先升后在 60s 回落，`monotonic_rising=false`；峰值 142,601,393 B 原样存 `memory_snapshots_bytes.peak`（含建壳/初始化，不用于增长判定）。
- wrapper 退出码 0、脚本错误 0、`gates.overall_ok=true`。
- **可见实体双口径（如实记录；独立 QA 已复核并裁定为 P2-1 需求口径冲突、非阻断）**：W2-02 参考视口 1214×556 下非地形可见 **236 ≥ 220**（`fixture_reference_visibility_ok=true` 仅指此口径）；GameShell 顶栏/左导航占用后实际压测视口 1026×517、中心 (896,512) 下可见非地形 **196**，低于文字 220。性能指标全部来自 GameShell 实际运行，未用参考 236 冒充外壳实测；独立 QA 独立复算一致，须用户验收时确认“≥220 绑定参考视口”的口径（详见 [`w2_qa.md`](w2_qa.md) §3 与 [`w2_verification.md`](w2_verification.md) AC-01 P2-1）。

### 3.2 最终截图采集（非 headless）

```powershell
& 'D:\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe' --path N1_灰盒 --script res://tests/capture_w2_06.gd
```

最终一次执行（2026-12-26，S1–S2 代码之上）：退出码 **0**，stderr 为空，stdout `SHOTS_TOTAL=26`、**59 通过 / 0 失败**；每张 PNG 保存 err=0 且为 1280×720。覆盖：默认地图页与 8 页、图例滚到底、1×/2×/3×、关水/聚落/标注、悬停、4 类详情（town/field/project/army）、stress、四季内存副本、错误注入与重试恢复。

采集自检同时确认：设置页在 720 高首屏完整显示（`PageScroll` 无需滚动，诊断区已含在 `w2_shell_settings.png`）；因此删除了同内容的额外 `w2_settings_diagnostics.png`。四季截图固定图例在首屏，便于对照季节徽标/配色；图例底部来源说明由 `w2_legend_scrolled.png` 与 `w2_stress_legend_scrolled.png` 取证，且季节来源也显示于底部状态栏（明确“测试内存副本 season=…”）。

### 3.3 启动冒烟

`Godot_v4.7.2-stable_win64_console.exe --path N1_灰盒 --quit-after 180`（真实窗口，非 headless）：退出码 **0**；stdout 仅有引擎版本与 OpenGL/GPU 信息；stderr 为空。

## 4. 一致性与未完成项

- S1 可读性修改仅涉及 `godot/scripts/ui/map_preview_screen.gd`、`godot/scripts/ui/map/map_layer_renderer.gd` 与必要的 W2-03/W2-05 测试同步；未改 W1 core/规则/夹具/schema/v0.2。只读证据见 [`w2_readonly.md`](w2_readonly.md)。
- S2 新增 `tests/helpers/perf_stats.gd`、`tests/capture_w2_perf.gd`、`tests/run_w2_06_tests.gd`、`tests/tools/run_w2_perf.ps1`、`tests/tools/run_w2_all.ps1`；S3 新增 `tests/capture_w2_06.gd`、截图为 LFS。
- **仍待完成**：独立 `qa-w2-06` 只读复核与 `w2_qa.md`、S4 收口/哈希回填；本文件不预填 QA PASS。
