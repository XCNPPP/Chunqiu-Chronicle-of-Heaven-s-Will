# W2-06 · 证据目录（最终版；独立 QA PASS，用户验收通过）

> 状态：**S1–S4 已落地；独立 QA PASS，无 P0/P1；用户 2026-12-26 验收通过并关闭 W2-06 与整个 W2；W2 总验收通过，轻量标签 `n1-w2`→`01ddefc`（未合并/推送）；W3 设计已确认并发起 W3-01，W3 实施进度以 [`W3 README`](../../../../W3_经济核心A_人地粮畜/README.md) 与 [`w3_qa.md`](../../../../W3_经济核心A_人地粮畜/evidence/w3_qa.md) 为准。** 所属步骤：[`../README.md`](../README.md)；验收：[`../03_W2-06验收标准.md`](../03_W2-06验收标准.md)。P2-1 双口径用户已知情（≥220 参考视口 236；GameShell 实显 196）。

## 1. 机器可读/摘要文档

| 文件 | 内容 | 状态 / 生成方式 |
|---|---|---|
| [`w2_perf_stress.json`](w2_perf_stress.json) | 60.015s 压测原始汇总（环境、载体、时长、FPS/帧时、内存、动作计数、状态门槛、可见实体双口径） | 已生成；`tests/tools/run_w2_perf.ps1` 调 `tests/capture_w2_perf.gd`（非 headless） |
| [`w2_perf.md`](w2_perf.md) | 性能摘要、门槛逐项判定、内存/长帧口径、双可见口径冲突、重跑方式 | 已生成；由 JSON/包装日志整理，不手改数值 |
| [`w2_readability.md`](w2_readability.md) | S1 字号/图例滚动修改 + S3 最终 26 张截图逐项审计、发现/复验/边界 | 已生成；独立 QA AC-02 PASS |
| [`w2_tests.md`](w2_tests.md) | 全量 headless 回归计数/退出码、W2-06 64 项构成、W1 3 年/1080 日空年冒烟、性能/截图/启动非 headless 实测 | 已生成（S3 自测记录） |
| [`w2_readonly.md`](w2_readonly.md) | W2-05 守卫复跑：150/0、旧/新计数对照、26 文件静态扫描 0 违规、夹具/存档不变量 | 已生成；独立 QA AC-05 PASS |
| [`w2_qa.md`](w2_qa.md) | 独立 `qa-w2-06` 只读复核结论、复跑命令/观测、问题与关闭情况 | **已落盘**：独立只读 `qa-w2-06` 返回报告，主代理整理；最终 PASS，无 P0/P1，P2×3 非阻断 |
| [`w2_verification.md`](w2_verification.md) | AC-W2-06-01～08 与 W2 总 AC 映射、最终证据/结论/残余口径 | 最终版（QA PASS 后；AC-07 已收口，AC-08 待用户验收） |

## 2. 最终截图（26 张，全部 1280×720 PNG，Git LFS）

由最终代码的 `tests/capture_w2_06.gd` 在非 headless 真实窗口统一重拍：退出码 0、stderr 空、`SHOTS_TOTAL=26`、**59 通过 / 0 失败**、每张 `err=0`；采集时逐张断言 1280×720 且写盘成功。仓库 `.gitattributes` 已对 `*.png` 配置 `filter=lfs diff=lfs merge=lfs -text`；提交前新 PNG 由 Git LFS 指针收录。

| 文件 | 对应需求 / 说明 |
|---|---|
| [`w2_shell_overview.png`](w2_shell_overview.png) | 8 页①：国势总览（只读占位/顶栏读数带标签单位/边界说明） |
| [`w2_shell_map.png`](w2_shell_map.png) | 8 页② + GameShell 默认地图页（normal，图例首屏，右侧内部滚动条可见） |
| [`w2_shell_granary.png`](w2_shell_granary.png) | 8 页③：粮仓/田亩（待 W3/W4 占位结构） |
| [`w2_shell_finance.png`](w2_shell_finance.png) | 8 页④：财政（待 W4/W5 占位结构） |
| [`w2_shell_officials.png`](w2_shell_officials.png) | 8 页⑤：官员（待 W5/W6 占位结构） |
| [`w2_shell_council.png`](w2_shell_council.png) | 8 页⑥：国策与议政（旧骨架建议名 `w2_shell_policy.png`；待 W6/W7 占位） |
| [`w2_shell_history.png`](w2_shell_history.png) | 8 页⑦：国史/秘录（待 W6/W7 占位） |
| [`w2_shell_settings.png`](w2_shell_settings.png) | 8 页⑧：设置；同屏完整显示模型只读占位 + 关于/启动诊断只读（采集断言 PageScroll 无需滚动） |
| [`w2_map_zoom1.png`](w2_map_zoom1.png)、[`w2_map_zoom2.png`](w2_map_zoom2.png)、[`w2_map_zoom3.png`](w2_map_zoom3.png) | 地图三档缩放 1×/2×/3×（normal，中心 896,512；三档均自检通过） |
| [`w2_legend_scrolled.png`](w2_legend_scrolled.png) | 图例内部滚到底：四季图例、12 类标记与来源说明全部可达 |
| [`w2_layers_off.png`](w2_layers_off.png) | 仅经本地 CheckBox 关闭水系/聚落/标注（仍只读；地图与图例同步变化） |
| [`w2_season_spring.png`](w2_season_spring.png)、[`w2_season_summer.png`](w2_season_summer.png)、[`w2_season_autumn.png`](w2_season_autumn.png)、[`w2_season_winter.png`](w2_season_winter.png) | 四季覆色；测试 loader 用 `w2_demo_view.json` 内存副本改 `map.season`，原夹具不改；底栏来源明确标“测试内存副本 season=…” |
| [`w2_stress.png`](w2_stress.png)、[`w2_stress_legend_scrolled.png`](w2_stress_legend_scrolled.png) | stress 夹具 236 实体/12 类 1× 默认加载；图例滚到底（来源显示 stress 夹具） |
| [`w2_hover_tooltip.png`](w2_hover_tooltip.png) | 悬停 `town_jin` 绛邑：仅名称/类别/占位 tooltip，不选不弹卡 |
| [`w2_detail_town.png`](w2_detail_town.png) | 只读详情卡：town · 绛邑（占位） |
| [`w2_detail_field.png`](w2_detail_field.png) | 只读详情卡：field · 晋北畴田 13（占位） |
| [`w2_detail_project.png`](w2_detail_project.png) | 只读详情卡：project · 东仓扩建（占位） |
| [`w2_detail_army.png`](w2_detail_army.png) | 只读详情卡：army · 西境戍卒（占位） |
| [`w2_error_fixture.png`](w2_error_fixture.png) | 夹具读取失败错误态（测试 loader 首调注入失败；无页面/旧读数，错误卡只读紧凑） |
| [`w2_error_recovered.png`](w2_error_recovered.png) | 重试读取恢复 normal 默认地图/8 页；画面与 `w2_shell_map.png` 一致 |

> `w2_map_zoom1.png` 与 `w2_shell_map.png` 为同一初始画面（同 sha256），作为强制“1×/2×/3×”序列起点；`w2_error_recovered.png` 回到同一画面。没有单独的 `w2_settings_diagnostics.png`：设置页在 720 高首屏已含全部诊断，该重复采集已从脚本移除并删文件。

## 3. 历史/过程证据（保留，不冒充最终）

- W2-02/W2-03/W2-04 各自 `steps/.../evidence/` 的旧截图、Windows-MCP 960×540 桌面截图为各步验收时的历史记录；W2-06 最终证据以本目录 26 张 1280×720 为准。W2-05 只读历史摘要见 `../../W2-05_只读红线检查/evidence/w2_readonly.md`。
- 本目录另有 5 张 S1 临时探针实拍（过程证据；探针脚本已删除，最终以 S3 重拍为准）：`w2_s1_gameshell_map_top.png`、`w2_s1_gameshell_map_legend_scrolled.png`、`w2_s1_standalone_normal_fit.png`、`w2_s1_normal_zoom2_labels.png`、`w2_s1_error_state.png`；说明见 [`w2_readability.md`](w2_readability.md) §4。
- 明确不提交：原始长日志（只在 `%TEMP%\n1_w2_06_tests\`、`n1_w2_06_perf\`、`n1_w2_06_capture\`）、`.godot/`、用户存档、API Key、未发生结论。

## 4. 生成命令与环境

```powershell
# 1) 全量回归（W1 + W2-01..06，headless）
pwsh -NoProfile -File N1_灰盒/tests/tools/run_w2_all.ps1
# 2) 性能 60s（可在全量上加 -WithPerf；真实窗口约 65s，覆盖本目录 JSON/MD 数值）
pwsh -NoProfile -File N1_灰盒/tests/tools/run_w2_perf.ps1
# 3) 最终截图 26 张（真实窗口，1280×720）
& 'D:\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe' --path N1_灰盒 --script res://tests/capture_w2_06.gd
```

- 环境：Godot `v4.7.2-stable.official.ed1daf0bf001b61586d9930840f2f1394092c079`，Windows 10.0.26300，AMD Ryzen 5 9600X，NVIDIA GeForce RTX 5060 Ti，OpenGL Compatibility 3.3.0。
- 实跑时间：S2 性能 JSON `2026-12-26 19:01:36`；S3 最终截图采集与全量 headless `2026-12-26 19:08` 前后；各退出码均为 0。
- 最终代码：S1 `ebf24ac`、S2 `10719d9`、S3 `508fd83`；S4 收口提交与最终哈希补记见 [`../../../../../../CHANGELOG.md`](../../../../../../CHANGELOG.md)（本目录不伪造尚未产生的哈希）。

## 5. 当前边界

W2-06 自测/证据已完成，**独立 QA 已 PASS（无 P0/P1；P2×3 非阻断）**，`w2_qa.md` 已落盘；未宣称用户验收，未打 `n1-w2`、未合并 `main`、未推送、未开始 W3。用户验收时须确认 P2-1 口径：≥220 为 W2-02 参考视口 1214×556 的 236；GameShell 1280×720 实际地图视口 1026×517 的实显为 196。
