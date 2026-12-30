# N1 灰盒 · 可玩核心

> **当前状态（2026-12-29）：W1、W2、W3 全部由用户验收通过并关闭；W3 v8 受控桥（`4cf1fa9`，323/0）、W3 agronomy replay 修复（`42efb1e`，44/0）与 W4-01 赋役（`9776e89`，门禁 621/621，独立复核 PASS，待用户抽检）已实现；W4-02～06 未实现。以下为 W3 验收记录。** W3-01～09 九步均已实现、通过独立复审/QA 并由用户验收；W3 整体验收通过，轻量标签 `n1-w3` 已创建并合并到 `main`（不推送）。最终回归 **W1 223 / W2-01 60 / W2-02 99 / W2-03 103 / W2-04 102 / W2-05 150 / W2-06 64 / W3-01 352 / W3-02 613 / W3-03 449 / W3-04 334 / W3-05 106 / W3-06 126 / W3-07 209 / W3-08 257 / W3-09 84 = 3331 通过 / 0 失败**；四国×8种子×1080日矩阵 32/32。W3 仍是规则/测试/报表核心，无新 UI、无 AI 调用，不是可玩 Demo。**W4「经济核心 B：财政、工料、工程、市场」设计 v0.9 已确认（2026-12-28），W4-01 赋役已实现并通过独立复核（621/621，证据在 W4 evidence），W4-02～06 未实现。** 详见 [`W3 README`](docs/W3_经济核心A_人地粮畜/README.md)、[`W4 README`](docs/W4_经济核心B_财政工料工程市场/README.md)、[`经济系统小白说明`](docs/经济系统小白说明.md)。
> 完整计划见 [`docs/00_本轮任务清单.md`](docs/00_本轮任务清单.md)；文档总索引见 [`docs/README.md`](docs/README.md)；W1 契约与验收见 [`docs/04_W1_工程与数据契约.md`](docs/04_W1_工程与数据契约.md)；W2 文档包见 [`docs/W2_2D灰盒地图与只读界面/README.md`](docs/W2_2D灰盒地图与只读界面/README.md)；决策留痕见 [`docs/决策记录/`](docs/决策记录/)。
>
> **开发前先查资料库**：`D:\AI做游戏\资料库\`（参考项目本体固定在 `E:\参考项目\`）。按工作包反查应读哪篇总结： [`01_按开发环节查询.md`](../../资料库/01_按开发环节查询.md)；台账：[`00_参考项目台账.md`](../../资料库/00_参考项目台账.md)。参考项目只借思路/反例，冲突时以本项目已确认文档为准。
>
> **收口执行版计划（2026-12-29 已生效）**：从 W4-01 之后按 [`docs/中期自检调整/01_调整后开发计划.md`](docs/中期自检调整/01_调整后开发计划.md) 执行 S01–S11（步骤细则见 [`docs/N1_收口_降本增效/README.md`](docs/N1_收口_降本增效/README.md)，已校正路径/链接）；先建 `n1-lean`，不直接改 `main`。W4-03/W4-06 延后，W4-02/W4-04/W4-05 仅按 `03_W4最小范围变更单.md` 缩裁；旧 37 步全量清单让位给本计划。**S01 已完成（2026-12-29，`n1-lean` 分支）：快测 `tests/run_lean_smoke.gd` 26/0（1.15s）；全量 `tools/run_lean_baseline.ps1 -All` 实测 20 个脚本 / 断言 4345 过 / 0 失败（全部 pass，281.77s；修复 W2 夹具哈希期望后复测，修复前 4342/3 留档于 `evidence/M0/S01/pre_fix_baseline_manifest.json`）；证据 `docs/N1_收口_降本增效/evidence/M0/S01_report.md`；**S02 已完成**（统一门面 + 最小 adapter，独立契约门禁 `tests/run_n1_contract_tests.gd` 89/89，报告 `docs/N1_收口_降本增效/evidence/M0/S02_report.md`）；**S03 已完成**（`9ff1e53`，三页真实只读投影，UI 门禁 `tests/run_lean_m1_ui_tests.gd` 122/0，截图 22 张，报告 `docs/N1_收口_降本增效/evidence/M1/S03_report.md`）、**S04 已完成**（`0143347`，离线规则脑真实一年 + 摘要/时间线，门禁 `tests/run_n1_offline_year_tests.gd` 112/0，报告 `docs/N1_收口_降本增效/evidence/M1/S04_report.md`）；M1 用户门已于 2026-12-29 通过（用户「M1验收通过，进入M2」，标签 n1-lean-m1→890bba4，记录 evidence/M1/user_acceptance.md）；M2 批 S05–S08 已全部完成并通过 M2 用户门验收（2026-12-30，记录 docs/N1_收口_降本增效/evidence/M2/user_acceptance.md）：S05（0952de9，最小官员+执行力效果，tests/run_n1_officials_tests.gd 83/0，模块宿主契约 tests/run_n1_module_host_tests.gd 41/0）、S08（0458aec，最小预算+欠项+预备费，tests/run_n1_budget_tests.gd 88/0）、S06（aeacce9，最小 AI 国君+回执/纪要/离线兜底，tests/run_n1_ai_tests.gd 79/0，mock/脚本化）、S07（a0b0e5b，最小天意闭环+因果时间线，tests/run_n1_destiny_tests.gd 142/0）；M2 全量接线门禁 tests/run_n1_m2_full_wiring_tests.gd 40/0、M2 集成门禁 tests/run_n1_m2_integration_tests.gd 79/0（证据 evidence/M2/integration_m2_full.md、evidence/M2/S07_report.md）；真实 LM Studio 2026-12-30 返修后实测通过 12/12（qwen3vl-4b-instruct，证据 docs/N1_收口_降本增效/evidence/M2/live_lmstudio_2026-12-30.md）；M2 用户门通过（标签 n1-lean-m2 已打）；用户确定先做 M3（S09 ∥ S10 → S11，步骤卡见 docs/N1_收口_降本增效/steps/）。**

> **M3 收口状态（2026-12-30，用户门已通过：接受现状不优化、真实 LM Studio 12/12；已提交 `6900663`、轻量标签 `n1-lean-m3`→`6900663`、合并 `main`、推送 origin）**：M3 三项开发与测试已完成，**技术门禁全过**——S09 最小仓廪工程（`godot/scripts/w4/w4_works_min.gd`，`tests/run_n1_works_tests.gd` 429/0）、S10 最小粮价与官市（`godot/scripts/w4/w4_market_min.gd`，`tests/run_n1_market_tests.gd` 495/0）、S11 三年集成与收口（`tests/run_n1_three_year_tests.gd`：`N1-THREE-YEAR RESULT passed=180 failed=0 total=180`、`N1-S11 RESULT passed=180 failed=0 total=180`，exit 0，墙钟约 1186s）。**A3 总验收（lead）已完成**：独立复跑三年门禁（180/0/180 exit 0，run_day 累计 194811ms，wall_ms=1185500）与 works 429/0、market 495/0、W4-01 621/0、lean_smoke 26/0，diff 无越界；S11 报告已定稿。**M3 用户门已于 2026-12-30 通过**（用户原话：「接受现状，不进行性能优化运行真实LM STUDIO，合并，发布」）；用户已裁决接受现状不做优化、真实 LM Studio 12/12、已发布。
>
> **M3 未达项与披露（用户已裁决接受现状、不做性能优化）**：① 性能未达 S11 卡建议目标 30s：实测 `run_day` 累计 194811ms（avg 180.38ms/日，max 6274ms @-768/12/29），两条性能断言经 lead 按 S11 卡 §6「实测/记录」口径裁定为记录项（断言计数 180 不变），**用户已裁决接受现状、不进行性能优化（BL-01/BL-02 留 backlog 记录，BL-03 已完成）**；总墙钟约 1186s 仅记录。② 初始夹具两处 `initial_treasury_grain_he=3000`（合法夹具，不改 data）。③ 回归矩阵 32/33 exit 0：`run_n1_offline_year_tests` 在采集器内超时 exit -1，单独重跑 112/0/112、exit 0（约 57s）。④ 读档续跑切点 720 日（建议 540）。⑤ headless 环境无页面截图（S11 卡建议 ≥6 页 1280×720）与人工目视。⑥ 真实 LM Studio 已于 M3 用户门时点验证：`tests/run_n1_ai_live_lmstudio.gd` 12/12（`qwen3vl-4b-instruct`，elapsed_ms=4833，日志 `evidence/M3/live_lmstudio_2026-12-30.log`）；离线/mock 测试仍保留。⑦ 范围外未做：W2-03/W4-03/W4-06、完整 W5/W6/W7、地图新层、正式美术、生产链、外交/军事/礼制深度。
>
> **M3 证据与后续**：汇总 [`evidence/M3/S11_report.md`](docs/N1_收口_降本增效/evidence/M3/S11_report.md)、机器结果汇编 [`evidence/M3/S11/RESULTS.md`](docs/N1_收口_降本增效/evidence/M3/S11/RESULTS.md)，S09/S10 验收见 [`S09_report.md`](docs/N1_收口_降本增效/evidence/M3/S09_report.md) / [`S10_report.md`](docs/N1_收口_降本增效/evidence/M3/S10_report.md)；候选项见 [`backlog_after_lean.md`](docs/N1_收口_降本增效/backlog_after_lean.md)。

## N1 要验证什么

依据 [`06_定案修订`](../正式版规划/06_定案修订_AI时代放置大战略.md)：N1 不是完整 Demo，更不是正式版；它是一版**全占位美术的灰盒可玩核心**，先验证一件事：

> **玩家只占卜、托梦、批注；一位有脾气、会算账、会犯错的 AI 国君，能不能把国家经营得让我想继续看下一年？**

N1 出口是「3 个游戏年可看、规则不崩、经济与官员确实在互相牵动、每季能听到国君讲清楚自己在想什么」。它不要求国家一定撑到十年，也不要求美术达到成品标准。

## 范围（已按 D1–D10 冻结）

- 做：2D 俯视可平移/缩放活地图的灰盒；经济与官员核心机制；国君年度国策包 + 季度执行/祭祀/《议政纪要》；占卜、托梦、批注；军事/外交/礼制等只做少量真实牵引接口；全部占位美术。
- 不做：3D、镜头旋转；玩家直接建造/征兵/调税/任免等操作按钮；玩家化身、降神；完整 10 年 Demo 与成品美术（在 N2/N3）；164 项国策全部深做；防读档设计。
- 固定：独立 Godot 工程、独立存档；玩家界面只读；规则层唯一写状态，模型只提交合法意愿。

## 目录现状

| 目录 | 用途 | 当前状态（W1 后） |
|---|---|---|
| [`docs/`](docs/) | 任务清单、确认表、验收标准、W1/W2/W3 文档包与验收记录、W4 设计文档包与 W4-01 实现记录、收口/中期调整计划、决策记录 | W1、W2、W3 全部验收关闭；W3 标签 `n1-w3` 已合并 `main`；W3 v8 桥与 W4-01 赋役已实现并提交（W4-01 待用户抽检）；**W4-02～06 未实现；收口按 `docs/中期自检调整/` 执行，S01–S04 已完成，M1/M2 用户门已通过，M3（S09–S11）已验收（S11 门禁 180/0/180），commit `6900663` + 标签 `n1-lean-m3` 已合并 main 并推送** |
| `project.godot` + `godot/` | N1 独立 Godot 工程与场景/脚本；工程根是 `N1_灰盒/`（让 `res://` 覆盖 data/ 与 art/） | W1 核心；`godot/main.tscn` 为 W2-04 GameShell 只读入口（默认地图页）；W2-03 独立预览保留；W1 启动页归档；**W3-01 新增 `economy_{core,loader,session}.gd`；W3-02 新增 `economy_agronomy.gd` 并扩展 core/loader/session（规则层无 UI 接入）** |
| [`data/`](data/) | `config/`、`schema/`、`fixtures/`、`w3/`（W3 数据） | 配置 2 份、schema 20 份 + `manifest.json`（W1 14 + W2 只读视图 1 + W3-01 参数/地区 2 + W3-02 作物/土壤/初始地块 3）、W2 占位夹具 2 份；W3 新增 `w3_population_params.json`、`w3_regions.json`（旧两表未改）及 `w3_crops.json`、`w3_soil_params.json`、`w3_initial_lands.json` |
| [`art/source/aseprite/`](art/source/aseprite/) | Aseprite 母版 `.aseprite`，由 MCP 读写 | 仍空；W2-01 的占位图是代码绘制的，不是正式素材；正式占位像素包留 W8 |
| [`art/export/`](art/export/) | Godot 使用的导出 PNG/JSON（maps/sprites/ui/fx） | 仍空（占位） |
| [`art/reference/`](art/reference/) | 风格参考、考订图、试稿（不入运行时） | 仍空 |
| [`audio/sfx/`](audio/sfx/)、[`audio/bgm/`](audio/bgm/) | 占位提示音与后续音乐 | 仍空（N1 可不用音频） |
| [`tests/`](tests/) | 自动测试、固定种子回放、验收输出 | W1 223 + W2 301 + W3 2807 = 全 16 套 **3331/0**；W3-01 352、W3-02 613、W3-03 449、W3-04 334、W3-05 106、W3-06 126、W3-07 209、W3-08 257、W3-09 84；W3-09 三年矩阵 32/32；只读守卫与 W2 工具保留 |
| [`tools/`](tools/) | 仅服务于 N1 的导入/校验工具 | 空（占位） |
| `build/` | 构建输出（不纳入 Git） | 空 |

## 怎么启动 / 怎么验证（当前入口是 W2-04 只读主界面骨架，默认地图页）

```powershell
$godot = 'D:\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe'
$n1 = 'D:\AI做游戏\春秋战略游戏\N1_灰盒'

# 1) 启动 W2-04 只读主界面骨架（GameShell + 8 页，默认地图页；仍不是可玩 Demo；夹具数据）
& $godot --path $n1

# 2) W1 回归测试（预期：223 通过，0 失败；退出码 0）
& $godot --headless --path $n1 --script res://tests/run_w1_tests.gd

# 3) W2-01 相机/输入测试（预期：60 通过，0 失败；退出码 0）
& $godot --headless --path $n1 --script res://tests/run_w2_01_tests.gd

# 4) W2-02 图层/夹具/只读 provider 测试（预期：99 通过，0 失败；退出码 0）
& $godot --headless --path $n1 --script res://tests/run_w2_02_tests.gd

# 5) W2-03 点选/悬停/详情测试（预期：103 通过，0 失败；退出码 0）
& $godot --headless --path $n1 --script res://tests/run_w2_03_tests.gd

# 6) W2-04 GameShell/8 页/导航/错误态/只读诊断测试（预期：102 通过，0 失败；退出码 0）
& $godot --headless --path $n1 --script res://tests/run_w2_04_tests.gd

# 7) W2-05 只读红线守卫/元数据/静态扫描/负向反例/不变量测试（预期：150 通过，0 失败；退出码 0；W2-06 合法新增 LegendScroll 后 +1）
& $godot --headless --path $n1 --script res://tests/run_w2_05_tests.gd

# 8) 全量 headless 回归（W1+W2-01～06，预期全绿、退出码 0；结果写 %TEMP%\n1_w2_06_tests\）
& pwsh -NoProfile -File "$n1/tests/tools/run_w2_all.ps1"

# 9) W2-06 真实窗口 60s 性能采集（约 65s，非 headless；写 evidence/w2_perf_stress.json/.md）
# & pwsh -NoProfile -File "$n1/tests/tools/run_w2_perf.ps1"

# 10) W2-06 最终 26 张 1280×720 截图采集（非 headless；约 10s；不改夹具/用户存档）
# & $godot --path $n1 --script res://tests/capture_w2_06.gd

# 11) 重新生成 W2-04 页面截图（非 headless；不改夹具源文件）
# & $godot --path $n1 --script res://tests/capture_w2_04.gd

# 12) 可选：W2-03 独立预览/归档 W1 启动页仍可单独打开或截图
# & $godot --path $n1 --script res://tests/capture_w2_03.gd
# & $godot --path $n1 --script res://tests/capture_w1_boot.gd

# 13) W3-01 人口与劳力（当前最新自测 352/0、退出码 0；无 UI/存档/模型调用）
& $godot --headless --path $n1 --script res://tests/run_w3_01_tests.gd

# 14) 重新生成 W3-01 证据（非 headless；只重写 evidence/ 的 W3-01 JSON 与日志，不改夹具）
# & $godot --path $n1 --script res://tests/capture_w3_01_evidence.gd

# 15) N1 收口 M3 门禁：S09 仓廪工程（预期 429 通过 / 0 失败；退出码 0）
& $godot --headless --path $n1 --script res://tests/run_n1_works_tests.gd

# 16) N1 收口 M3 门禁：S10 粮价官市（预期 495 通过 / 0 失败；退出码 0）
& $godot --headless --path $n1 --script res://tests/run_n1_market_tests.gd

# 17) N1 收口 M3 门禁：S11 三年主链集成（预期 180 通过 / 0 失败；exit 0；墙钟约 20 分钟）
& $godot --headless --path $n1 --script res://tests/run_n1_three_year_tests.gd
```

W2-04 证据（28 张 PNG = 12 张 1280×720 + 16 张 960×540、自测/真实桌面路径、QA 状态）见 [`W2-04 evidence/README.md`](docs/W2_2D灰盒地图与只读界面/steps/W2-04_只读主界面骨架/evidence/README.md) 与 [`06_QA与验收记录.md`](docs/W2_2D灰盒地图与只读界面/steps/W2-04_只读主界面骨架/06_QA与验收记录.md)。W2-06 证据（26 张最终 1280×720 PNG 全部 Git LFS、性能 JSON/MD、可读性/全量测试/只读红线/最终验证、独立 QA 报告）见 [`W2-06 evidence/README.md`](docs/W2_2D灰盒地图与只读界面/steps/W2-06_性能可读性与验收证据/evidence/README.md) 与 [`w2_qa.md`](docs/W2_2D灰盒地图与只读界面/steps/W2-06_性能可读性与验收证据/evidence/w2_qa.md)。W2-03 证据（25 张 PNG、两轮 QA）与 W2-01/W2-02 证据保留在原 W2 目录；W1 启动页证据仍在 [`docs/evidence/w1_boot.png`](docs/evidence/w1_boot.png)。N1 存档目录是 `user://n1_greybox/`（W1 起；W2 只读壳不读写游戏档），与 v0.2 的 `user://meow_chunqiu_save.json` 隔离。**W2-06 性能/可见口径提示**：平均 60.001 FPS、P95 16.759ms、长帧 0、内存 +0.681%；≥220 为 W2-02 参考视口 1214×556 的 236，GameShell 1280×720 实际地图视口 1026×517 实显 196（真实外壳压测，未改夹具/窗口/图层），独立 QA 列为 P2-1 口径须用户验收时知情确认。

## 与 v0.2 原型的关系

- 根目录的 v0.2 原型（`src/`、`main.tscn`、`tests/`）保持可运行，W1 未修改其玩法逻辑。
- N1 是独立 Godot 工程（`--path N1_灰盒`），使用独立 `user://n1_greybox/` 存档，不覆盖 v0.2 的存档与模型配置。
- N1 后续可以借鉴 v0.2 已跑通的：规则权威、模型适配、托梦/封存/批注、离线兜底、取证测试思路；不沿用“一年点几项”的玩法骨架。

## 版本与协作

- 基线版本：`v0.2.0`（`main`）。
- 基线版本：`v0.2.0`（`main` 历史基线）。当前开发分支 `n1-greybox` 已完成 W1、W2、W3 并经用户验收关闭；**W3 总验收通过，轻量标签 `n1-w3` 已创建，`n1-greybox` 已合并到 `main`（不推送）**。W4 仅在 `main` 上编写设计文档，尚未实现。
- 工作包提交：一个包一个可回滚提交；W2-04 实现 `3812b1e`；W2-05 `3deda5d`/`27bf1ee`；W2-06 S1 `ebf24ac`/S2 `10719d9`/S3 `508fd83`、S4 `1394c1c`、哈希补记 `01ddefc`；**W3 设计文档初版 `74c1b3c`/`33c6631`、独立审查修订 `3cc3d10`/回填 `e781cd5`；W3-01 实现/证据/测试/文档提交 `12276d3`（`feat(W3-01): implement population and labor core`），哈希补记 `75b511e`；W3-02 实现/数据/schema/测试/证据/文档提交 `ab01c89`（`feat(W3-02): implement land and crop rules`）**。
- 提交前看 [`docs/02_验收标准.md`](docs/02_验收标准.md)；命名看 [`docs/03_目录与命名约定.md`](docs/03_目录与命名约定.md)。
- Aseprite MCP 已安装并实测（在仓库外工作区工具目录 + DSH bundle），W1 未生成任何正式素材。

## 下一步

**W1、W2、W3 均已由用户验收通过并关闭；W3 九步实现、证据与说明书全部落盘，标签 `n1-w3` 已创建并合并到 `main`（不推送）。** 现状（2026-12-30）：N1 收口执行版计划已推进到 M2 验收通过（标签 `n1-lean-m2`）；**M3（S09 最小仓廪工程 → S10 最小粮价与官市 → S11 三年集成与收口）三项开发与测试已完成，S11 三年门禁 `passed=180 failed=0 total=180`（exit 0，墙钟约 1186s），M3 用户门已通过（接受现状不优化、真实 LM Studio 12/12），已提交 `6900663` + 标签 `n1-lean-m3`、合并 `main`、推送 origin**——性能未达 30s 建议目标已由用户裁决接受现状、不做性能优化，其余披露项见文首 M3 状态段，候选项见 [`backlog_after_lean.md`](docs/N1_收口_降本增效/backlog_after_lean.md)，证据入口 [`evidence/M3/S11_report.md`](docs/N1_收口_降本增效/evidence/M3/S11_report.md)。M3 用户验收通过后再做玩家入口与打包；执行计划见 [`docs/中期自检调整/01_调整后开发计划.md`](docs/中期自检调整/01_调整后开发计划.md)，进度见 [`docs/中期自检调整/README.md`](docs/中期自检调整/README.md)。W3 入口：[`W3 README`](docs/W3_经济核心A_人地粮畜/README.md)，常识讲解：[`经济系统小白说明`](docs/经济系统小白说明.md)。
