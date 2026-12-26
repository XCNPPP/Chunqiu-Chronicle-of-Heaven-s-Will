# 春秋·天意纪

> 天意在上，国君在朝，君执其要。

这是一个“玩家定天意、AI 国君治国”的春秋题材大战略游戏项目。当前仓库里同时存放：

- **v0.2 可玩原型**：已经能运行的三年小闭环，有占卜、国君议政、托梦、批注、岁末结算与结局；默认接本机 LM Studio，也可切离线规则脑。
- **正式版规划**：`正式版规划/06`、`07` 是当前最新定案（2D 活地图、经济与官员深做、其他系统轻量牵引、玩家只读）；更早的 00–05 是历史稿。
- **N1 灰盒（W1、W2-01～05 已关闭；W2-06 仅文档待确认）**：`N1_灰盒/` 是新的独立 Godot 工程；D1–D10、D-W2、D-W2-05 已确认，当前入口是只读主界面骨架（GameShell + 8 页，默认地图页）；W1 223 / W2-01 60 / W2-02 99 / W2-03 103 / W2-04 102 / **W2-05 149** 自动测试全绿；W2-05 实现/测试/证据/文档已提交 `3deda5d`、收束 `27bf1ee`，已由用户抽检通过关闭；W2-06 仅写好文档包（`89bb80e`）、未开工，不是可玩 Demo。
- **开发资料库**：[`资料库/`](../资料库/README.md) 收录从参考项目提炼的经验/反例（按环节反查 [`01_按开发环节查询.md`](../资料库/01_按开发环节查询.md)）；参考项目本体在 `E:\参考项目\`。

## 现在就能玩（v0.2）

1. 若用本地模型：打开 LM Studio 并启动本地服务器，加载模型（默认 `qwen3vl-4b-instruct`），端点一般为 `http://127.0.0.1:1234/v1`。
2. 双击 [`启动游戏.bat`](启动游戏.bat)，或运行 `Godot_v4.7.2-stable_win64.exe --path <本目录>`。
3. 游戏底部可刷新模型列表；未检测到本机模型时自动使用离线规则脑，仍可完整跑完三年。详细操作见 [`游戏说明.md`](游戏说明.md)。

## 接下来做什么

- 先看 [`N1_灰盒/README.md`](N1_灰盒/README.md)、W1 验收 [`04_W1_工程与数据契约.md`](N1_灰盒/docs/04_W1_工程与数据契约.md) 与 [`N1_灰盒/docs/00_本轮任务清单.md`](N1_灰盒/docs/00_本轮任务清单.md)。
- W2-04「只读主界面骨架」已实现、自测与证据齐备，首轮 QA FAIL 的 P1/P2 已修、`qa-w2-04` 复轮 **PASS**，已提交 `3812b1e`，用户抽检通过并关闭。
- **W2-05「只读红线检查」独立 QA 第三轮最终确认 PASS（无 P0/P1；自测 149/0），已提交 `3deda5d`（收束 `27bf1ee`），已由用户抽检通过关闭**：入口见 [`W2-05 文档目录`](N1_灰盒/docs/W2_2D灰盒地图与只读界面/steps/W2-05_只读红线检查/README.md) 与 [`06_QA与验收记录.md`](N1_灰盒/docs/W2_2D灰盒地图与只读界面/steps/W2-05_只读红线检查/06_QA与验收记录.md)。
- **W2-06「性能可读性与验收证据」仅完成文档包，等待用户确认 D-W2-06，尚未开工**：见 [`W2-06 文档目录`](N1_灰盒/docs/W2_2D灰盒地图与只读界面/steps/W2-06_性能可读性与验收证据/README.md) 与 [`01_W2-06待确认事项.md`](N1_灰盒/docs/W2_2D灰盒地图与只读界面/steps/W2-06_性能可读性与验收证据/01_W2-06待确认事项.md)；未打 `n1-w2` 标签。
- 设计依据：[`06_定案修订_AI时代放置大战略.md`](正式版规划/06_定案修订_AI时代放置大战略.md)、[`07_国策目录_初版总表.md`](正式版规划/07_国策目录_初版总表.md)。

## 版本与回滚

- 基线标签：`v0.2.0`（`main`）。
- 开发分支：`n1-greybox`（W1、W2-01～05 已交付并由用户抽检通过关闭；W2-05 实现/证据 `3deda5d`、收束 `27bf1ee`；W2-06 仅文档待确认、未开工）。
- 变更见 [`CHANGELOG.md`](CHANGELOG.md)。回滚到原型：`git switch --detach v0.2.0`。

## 开发/验证（v0.2）

Godot 4.7.2 示例路径：`D:\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe`。

```powershell
# 规则单测 / 存档续玩 / 离线-在线契约测试
& $godot --headless --path . --script res://tests/run_tests.gd
& $godot --headless --path . --script res://tests/test_resume.gd
& $godot --headless --path . --script res://tests/test_online.gd
& $godot --headless --path . --script res://tests/test_dream.gd
```

`tests/mock_ollama.py` 可启动本地 mock（端口 11439）；真实 LM Studio 回归用 `--script res://tests/test_lmstudio.gd`。N1 的测试与启动方式见 `N1_灰盒/README.md`，不要用 v0.2 的 manifest 直接跑 N1。

```powershell
$n1 = 'D:\AI做游戏\春秋战略游戏\N1_灰盒'
& $godot --path $n1                                                       # W2-04 只读主界面骨架（GameShell + 8 页，非可玩 Demo）
& $godot --headless --path $n1 --script res://tests/run_w1_tests.gd      # W1：223 通过 / 0 失败
```

## 边界说明

- `参考文件/` 里的 Meow AI Arena 是学习参考项目，不属于本仓库内容；Git 会忽略该目录（若它位于本仓库根目录下）。
- 不提交 API Key、本地模型权重、用户存档、归档工具日志或测试备份。
- 像素美术母版与导出图片、音频等二进制资产按 `.gitattributes` 走 Git LFS。
