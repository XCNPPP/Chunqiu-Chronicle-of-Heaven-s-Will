# N1 灰盒 · 可玩核心

> **当前状态（2026-12-27）：D1–D10、D-W2-01～08、修订后 D-W3-01～12 及 D-W3-02-01～07 已确认；W1 与 W2-01～06 全部通过独立复核与用户验收并关闭，W2 总验收通过；已创建轻量标签 `n1-w2` → `01ddefc`（未合并/推送）。** 最终 W2 回归 **W1 223 / W2-01 60 / W2-02 99 / W2-03 103 / W2-04 102 / W2-05 150 / W2-06 64 全绿**；W2-06 实现 S1 `ebf24ac` / S2 `10719d9` / S3 `508fd83`、S4 收口 `1394c1c`、哈希补记 `01ddefc`。**W3-01「人口与劳力」已实现、自测 352/0、W1/W2 回归全绿、证据已重跑并核对一致；前六轮独立只读 QA 的 P0/P1/P2 均已修，第七轮独立只读复核 PASS（无 P0/P1/P2），实现/证据/文档已提交 `12276d3` 并补记哈希 `75b511e`，用户于 2026-12-27 验收通过并关闭。W3-02「土地与作物」用户已确认并开工实现：规则层/3 张新表+3 schema/v2 loader-core-session/纯农艺模块/播种·收获·休耕事务与只读查询已落盘，自测 613/0、证据采集自检 103/0、全套回归 1766/0；独立运行态 QA 已 PASS（无 P0/P1；1×P2 已闭合）；用户 2026-12-27 明确“W3-02没有问题，验收通过”，W3-02 已验收通过并关闭；实现/数据/schema/测试/证据/文档已提交 `ab01c89`（`feat(W3-02): implement land and crop rules`）；W3 整体尚未完成，W3-03～09 由子代理开始/进行中，W4～W8 未开始；W3 无新 UI/截图，不是可玩 Demo。** 详见 [`W3 README`](docs/W3_经济核心A_人地粮畜/README.md)、[`W3-02 实现记录`](docs/W3_经济核心A_人地粮畜/steps/W3-02_土地与作物.md) 与 [`W3-01 人口与劳力`](docs/W3_经济核心A_人地粮畜/steps/W3-01_人口与劳力.md)。
> 完整计划见 [`docs/00_本轮任务清单.md`](docs/00_本轮任务清单.md)；文档总索引见 [`docs/README.md`](docs/README.md)；W1 契约与验收见 [`docs/04_W1_工程与数据契约.md`](docs/04_W1_工程与数据契约.md)；W2 文档包见 [`docs/W2_2D灰盒地图与只读界面/README.md`](docs/W2_2D灰盒地图与只读界面/README.md)；决策留痕见 [`docs/决策记录/`](docs/决策记录/)。
>
> **开发前先查资料库**：`D:\AI做游戏\资料库\`（参考项目本体固定在 `E:\参考项目\`）。按工作包反查应读哪篇总结： [`01_按开发环节查询.md`](../../资料库/01_按开发环节查询.md)；台账：[`00_参考项目台账.md`](../../资料库/00_参考项目台账.md)。参考项目只借思路/反例，冲突时以本项目已确认文档为准。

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
| [`docs/`](docs/) | 任务清单、确认表、验收标准、命名约定、W1 契约、W2 文档包/步骤卡/证据、W3 设计文档包与 W3-01/W3-02 实现记录、决策记录 | W1、W2-01～06 已验收关闭；修订后 D-W3 已确认；**W3-01 已实现、自测 352/0、第七轮独立复核 PASS，用户于 2026-12-27 验收通过并关闭；W3-02 已确认并实现规则层/数据/测试/证据（自测 613/0、采集 103/0、全量回归 1766/0），独立运行态 QA 已 PASS（无 P0/P1；1×P2 已闭合），已由用户 2026-12-27 验收通过并关闭，实现/证据提交 `ab01c89`；W3 整体尚未完成，W3-03～09 由子代理开始/进行中** |
| `project.godot` + `godot/` | N1 独立 Godot 工程与场景/脚本；工程根是 `N1_灰盒/`（让 `res://` 覆盖 data/ 与 art/） | W1 核心；`godot/main.tscn` 为 W2-04 GameShell 只读入口（默认地图页）；W2-03 独立预览保留；W1 启动页归档；**W3-01 新增 `economy_{core,loader,session}.gd`；W3-02 新增 `economy_agronomy.gd` 并扩展 core/loader/session（规则层无 UI 接入）** |
| [`data/`](data/) | `config/`、`schema/`、`fixtures/`、`w3/`（W3 数据） | 配置 2 份、schema 20 份 + `manifest.json`（W1 14 + W2 只读视图 1 + W3-01 参数/地区 2 + W3-02 作物/土壤/初始地块 3）、W2 占位夹具 2 份；W3 新增 `w3_population_params.json`、`w3_regions.json`（旧两表未改）及 `w3_crops.json`、`w3_soil_params.json`、`w3_initial_lands.json` |
| [`art/source/aseprite/`](art/source/aseprite/) | Aseprite 母版 `.aseprite`，由 MCP 读写 | 仍空；W2-01 的占位图是代码绘制的，不是正式素材；正式占位像素包留 W8 |
| [`art/export/`](art/export/) | Godot 使用的导出 PNG/JSON（maps/sprites/ui/fx） | 仍空（占位） |
| [`art/reference/`](art/reference/) | 风格参考、考订图、试稿（不入运行时） | 仍空 |
| [`audio/sfx/`](audio/sfx/)、[`audio/bgm/`](audio/bgm/) | 占位提示音与后续音乐 | 仍空（N1 可不用音频） |
| [`tests/`](tests/) | 自动测试、固定种子回放、验收输出 | W1 223 + W2-01 60 + W2-02 99 + W2-03 103 + W2-04 102 + W2-05 **150** + W2-06 **64** + **W3-01 352（第七轮独立只读复核 PASS，无 P0/P1/P2）** + **W3-02 613/0（独立运行态 QA 已 PASS）**，全量回归 1766/0；`tests/helpers/readonly_guard.gd` 只读守卫；`tests/tools/run_w2_all.ps1` W1/W2 全量回归、`run_w2_perf.ps1` 真实窗口 60s 性能；`tests/run_w3_01_tests.gd`、`tests/capture_w3_01_evidence.gd`、`tests/run_w3_02_tests.gd`、`tests/capture_w3_02_evidence.gd`；W2 截图/性能/Windows-MCP 取证脚本保留 |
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
```

W2-04 证据（28 张 PNG = 12 张 1280×720 + 16 张 960×540、自测/真实桌面路径、QA 状态）见 [`W2-04 evidence/README.md`](docs/W2_2D灰盒地图与只读界面/steps/W2-04_只读主界面骨架/evidence/README.md) 与 [`06_QA与验收记录.md`](docs/W2_2D灰盒地图与只读界面/steps/W2-04_只读主界面骨架/06_QA与验收记录.md)。W2-06 证据（26 张最终 1280×720 PNG 全部 Git LFS、性能 JSON/MD、可读性/全量测试/只读红线/最终验证、独立 QA 报告）见 [`W2-06 evidence/README.md`](docs/W2_2D灰盒地图与只读界面/steps/W2-06_性能可读性与验收证据/evidence/README.md) 与 [`w2_qa.md`](docs/W2_2D灰盒地图与只读界面/steps/W2-06_性能可读性与验收证据/evidence/w2_qa.md)。W2-03 证据（25 张 PNG、两轮 QA）与 W2-01/W2-02 证据保留在原 W2 目录；W1 启动页证据仍在 [`docs/evidence/w1_boot.png`](docs/evidence/w1_boot.png)。N1 存档目录是 `user://n1_greybox/`（W1 起；W2 只读壳不读写游戏档），与 v0.2 的 `user://meow_chunqiu_save.json` 隔离。**W2-06 性能/可见口径提示**：平均 60.001 FPS、P95 16.759ms、长帧 0、内存 +0.681%；≥220 为 W2-02 参考视口 1214×556 的 236，GameShell 1280×720 实际地图视口 1026×517 实显 196（真实外壳压测，未改夹具/窗口/图层），独立 QA 列为 P2-1 口径须用户验收时知情确认。

## 与 v0.2 原型的关系

- 根目录的 v0.2 原型（`src/`、`main.tscn`、`tests/`）保持可运行，W1 未修改其玩法逻辑。
- N1 是独立 Godot 工程（`--path N1_灰盒`），使用独立 `user://n1_greybox/` 存档，不覆盖 v0.2 的存档与模型配置。
- N1 后续可以借鉴 v0.2 已跑通的：规则权威、模型适配、托梦/封存/批注、离线兜底、取证测试思路；不沿用“一年点几项”的玩法骨架。

## 版本与协作

- 基线版本：`v0.2.0`（`main`）。
- 当前开发分支：`n1-greybox`；W1 已单独提交（标签 `n1-w1`→`31fe4a4`）；W2-01～06 已提交并经用户验收关闭；**W2 总验收通过，轻量标签 `n1-w2`→`01ddefc`**；未合并/推送。
- 工作包提交：一个包一个可回滚提交；W2-04 实现 `3812b1e`；W2-05 `3deda5d`/`27bf1ee`；W2-06 S1 `ebf24ac`/S2 `10719d9`/S3 `508fd83`、S4 `1394c1c`、哈希补记 `01ddefc`；**W3 设计文档初版 `74c1b3c`/`33c6631`、独立审查修订 `3cc3d10`/回填 `e781cd5`；W3-01 实现/证据/测试/文档提交 `12276d3`（`feat(W3-01): implement population and labor core`），哈希补记 `75b511e`；W3-02 实现/数据/schema/测试/证据/文档提交 `ab01c89`（`feat(W3-02): implement land and crop rules`）**。
- 提交前看 [`docs/02_验收标准.md`](docs/02_验收标准.md)；命名看 [`docs/03_目录与命名约定.md`](docs/03_目录与命名约定.md)。
- Aseprite MCP 已安装并实测（在仓库外工作区工具目录 + DSH bundle），W1 未生成任何正式素材。

## 下一步

**W2-06 与整个 W2 已获用户验收通过并关闭（`n1-w2`→`01ddefc`）；修订后的 W3 文档与 W3-02 实现建议已由用户确认；W3-01「人口与劳力」已实现、自测 352/0、回归全绿、证据已重跑并核对一致，前六轮独立只读 QA 的 P0/P1/P2 已修，第七轮独立只读复核 PASS（无 P0/P1/P2），实现/证据/文档已提交 `12276d3` 并补记哈希 `75b511e`，用户于 2026-12-27 验收通过并关闭。** W3-01 仍只属 W3 的局部验收；**W3-02「土地与作物」规则层已实现并通过本地自测 613/0、采集自检 103/0、全套回归 1766/0，独立运行态 QA 已 PASS（无 P0/P1；1×P2 已闭合）；用户 2026-12-27 明确“W3-02没有问题，验收通过”，W3-02 已验收通过并关闭，实现/证据已提交 `ab01c89`；W3 整体尚未完成，W3-03～09 由子代理开始/进行中**。W3 入口：[`W3_经济核心A_人地粮畜/README.md`](docs/W3_经济核心A_人地粮畜/README.md)，步骤与证据：[`W3-01_人口与劳力.md`](docs/W3_经济核心A_人地粮畜/steps/W3-01_人口与劳力.md)、[`W3-02_土地与作物.md`](docs/W3_经济核心A_人地粮畜/steps/W3-02_土地与作物.md)、[`evidence/w3_qa.md`](docs/W3_经济核心A_人地粮畜/evidence/w3_qa.md)、[`evidence/w3_02_summary.md`](docs/W3_经济核心A_人地粮畜/evidence/w3_02_summary.md)；W4～W8 未开始；未打 `n1-w3`、不自动合并/推送。复核 W2 见 [`W2-06 文档目录`](docs/W2_2D灰盒地图与只读界面/steps/W2-06_性能可读性与验收证据/README.md) 与 [`w2_verification.md`](docs/W2_2D灰盒地图与只读界面/steps/W2-06_性能可读性与验收证据/evidence/w2_verification.md)。
