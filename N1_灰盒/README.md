# N1 灰盒 · 可玩核心

> **当前状态（2026-12-26）：D1–D10、D-W2-01～08 已确认；W1「工程底座与数据契约」已完成（223 项自动测试）；W2-01「2D 地图与镜头」已实现并通过 W1 223 + W2-01 60 项测试与真实桌面操作实测，等待独立验收/用户抽检。W2-02 尚未开工。**
> 完整计划见 [`docs/00_本轮任务清单.md`](docs/00_本轮任务清单.md)；文档总索引见 [`docs/README.md`](docs/README.md)；W1 契约与验收见 [`docs/04_W1_工程与数据契约.md`](docs/04_W1_工程与数据契约.md)；W2 文档包见 [`docs/W2_2D灰盒地图与只读界面/README.md`](docs/W2_2D灰盒地图与只读界面/README.md)；决策留痕见 [`docs/决策记录/`](docs/决策记录/)。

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
| [`docs/`](docs/) | 任务清单、确认表、验收标准、命名约定、W1 契约、W2 文档包/步骤卡、决策记录 | 已写；W1 验收、W2-01 结果已记录 |
| `project.godot` + `godot/` | N1 独立 Godot 工程与场景/脚本；工程根是 `N1_灰盒/`（让 `res://` 覆盖 data/ 与 art/） | W1 核心；`godot/main.tscn` 为 W2-01 只读地图预览入口；W1 启动页归档在 `godot/scenes/w1_boot.tscn` |
| [`data/`](data/) | `config/` 与 `schema/` 已建；数据表后续再填 | 配置 2 份、schema 14 份 |
| [`art/source/aseprite/`](art/source/aseprite/) | Aseprite 母版 `.aseprite`，由 MCP 读写 | 仍空；W2-01 的占位图是代码绘制的，不是正式素材；正式占位像素包留 W8 |
| [`art/export/`](art/export/) | Godot 使用的导出 PNG/JSON（maps/sprites/ui/fx） | 仍空（占位） |
| [`art/reference/`](art/reference/) | 风格参考、考订图、试稿（不入运行时） | 仍空 |
| [`audio/sfx/`](audio/sfx/)、[`audio/bgm/`](audio/bgm/) | 占位提示音与后续音乐 | 仍空（N1 可不用音频） |
| [`tests/`](tests/) | 自动测试、固定种子回放、验收输出 | W1 223 项 + W2-01 60 项；`tests/tools/windows_mcp_driver.py` 为真实桌面操作取证脚本 |
| [`tools/`](tools/) | 仅服务于 N1 的导入/校验工具 | 空（占位） |
| `build/` | 构建输出（不纳入 Git） | 空 |

## 怎么启动 / 怎么验证（当前入口是 W2-01 预览）

```powershell
$godot = 'D:\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe'
$n1 = 'D:\AI做游戏\春秋战略游戏\N1_灰盒'

# 1) 启动 W2-01 只读地图预览（仍不是可玩 Demo；W2-01 预览页）
& $godot --path $n1

# 2) W1 回归测试（预期：223 通过，0 失败；退出码 0）
& $godot --headless --path $n1 --script res://tests/run_w1_tests.gd

# 3) W2-01 相机/输入测试（预期：60 通过，0 失败；退出码 0）
& $godot --headless --path $n1 --script res://tests/run_w2_01_tests.gd

# 4) 重新生成 W2-01 三档缩放截图（非 headless）
& $godot --path $n1 --script res://tests/capture_w2_01.gd

# 5) 若要重看归档的 W1 启动页（截图脚本；不影响当前入口）
& $godot --path $n1 --script res://tests/capture_w1_boot.gd
```

W2-01 证据：[`docs/W2_2D灰盒地图与只读界面/evidence/`](docs/W2_2D灰盒地图与只读界面/evidence/README.md)；任务结果：[`steps/W2-01_2D地图与镜头.md`](docs/W2_2D灰盒地图与只读界面/steps/W2-01_2D地图与镜头.md)。W1 启动页证据仍在 [`docs/evidence/w1_boot.png`](docs/evidence/w1_boot.png)。N1 存档目录是 `user://n1_greybox/`（W1 起；W2-01 本身不读写游戏档），与 v0.2 的 `user://meow_chunqiu_save.json` 隔离。

## 与 v0.2 原型的关系

- 根目录的 v0.2 原型（`src/`、`main.tscn`、`tests/`）保持可运行，W1 未修改其玩法逻辑。
- N1 是独立 Godot 工程（`--path N1_灰盒`），使用独立 `user://n1_greybox/` 存档，不覆盖 v0.2 的存档与模型配置。
- N1 后续可以借鉴 v0.2 已跑通的：规则权威、模型适配、托梦/封存/批注、离线兜底、取证测试思路；不沿用“一年点几项”的玩法骨架。

## 版本与协作

- 基线版本：`v0.2.0`（`main`）。
- 当前开发分支：`n1-greybox`；W1 已单独提交（`W1: engineering foundation and data contracts`，标签 `n1-w1`）；W2-01 实现与结果记录完成后单独提交（提交信息以 `W2-01:` 开头），**尚未验收、未打 `n1-w2` 标签**。
- 工作包提交：一个包一个可回滚提交；W2-02～W8 尚未开工，不自动推进。
- 提交前看 [`docs/02_验收标准.md`](docs/02_验收标准.md)；命名看 [`docs/03_目录与命名约定.md`](docs/03_目录与命名约定.md)。
- Aseprite MCP 已安装并实测（在仓库外工作区工具目录 + DSH bundle），W1 未生成任何正式素材。

## 下一步

**停在 W2-01 验收门；W2-02 尚未开工。** D-W2-01～08 已确认，用户已指定先完成 W2-01 并做子代理测试与页面实测。W2 采用“一个工作包一个文件夹、一步一个文件”的归档方式：先读 [`docs/W2_2D灰盒地图与只读界面/README.md`](docs/W2_2D灰盒地图与只读界面/README.md)；W2-01 结果看 [`steps/W2-01_2D地图与镜头.md`](docs/W2_2D灰盒地图与只读界面/steps/W2-01_2D地图与镜头.md)，等用户确认后再进入 [`steps/W2-02_地图图层占位.md`](docs/W2_2D灰盒地图与只读界面/steps/W2-02_地图图层占位.md)。
