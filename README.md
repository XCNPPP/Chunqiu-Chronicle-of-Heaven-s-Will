# 春秋·天意纪

> 天意在上，国君在朝，君执其要。

这是一个“玩家定天意、AI 国君治国”的春秋题材大战略游戏项目。当前仓库里同时存放：

- **v0.2 可玩原型**：已经能运行的三年小闭环，有占卜、国君议政、托梦、批注、岁末结算与结局；默认接本机 LM Studio，也可切离线规则脑。
- **正式版规划**：`正式版规划/06`、`07` 是当前最新定案（2D 活地图、经济与官员深做、其他系统轻量牵引、玩家只读）；更早的 00–05 是历史稿。
- **N1 灰盒（待确认，尚未开工）**：`N1_灰盒/` 里目前只有空目录、任务清单、待确认项与验收/命名约定，**没有任何 N1 实现**。等用户确认 `N1_灰盒/docs/01_开工前待确认.md` 后再开工。

## 现在就能玩（v0.2）

1. 若用本地模型：打开 LM Studio 并启动本地服务器，加载模型（默认 `qwen3vl-4b-instruct`），端点一般为 `http://127.0.0.1:1234/v1`。
2. 双击 [`启动游戏.bat`](启动游戏.bat)，或运行 `Godot_v4.7.2-stable_win64.exe --path <本目录>`。
3. 游戏底部可刷新模型列表；未检测到本机模型时自动使用离线规则脑，仍可完整跑完三年。详细操作见 [`游戏说明.md`](游戏说明.md)。

## 接下来做什么

- 先看 [`N1_灰盒/README.md`](N1_灰盒/README.md) 与 [`N1_灰盒/docs/00_本轮任务清单.md`](N1_灰盒/docs/00_本轮任务清单.md)。
- 要拍板的事项集中在 [`01_开工前待确认.md`](N1_灰盒/docs/01_开工前待确认.md)（D1–D10）；确认前只准备、不开工。
- 设计依据：[`06_定案修订_AI时代放置大战略.md`](正式版规划/06_定案修订_AI时代放置大战略.md)、[`07_国策目录_初版总表.md`](正式版规划/07_国策目录_初版总表.md)。

## 版本与回滚

- 基线标签：`v0.2.0`（`main`）。
- 预留开发分支：`n1-greybox`（尚未切出/尚无提交；确认后才用）。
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

`tests/mock_ollama.py` 可启动本地 mock（端口 11439）；真实 LM Studio 回归用 `--script res://tests/test_lmstudio.gd`。N1 的测试与启动方式在确认后另行写入 `N1_灰盒/README.md`，不要用 v0.2 的 manifest 直接跑 N1。

## 边界说明

- `参考文件/` 里的 Meow AI Arena 是学习参考项目，不属于本仓库内容；Git 会忽略该目录（若它位于本仓库根目录下）。
- 不提交 API Key、本地模型权重、用户存档、归档工具日志或测试备份。
- 像素美术母版与导出图片、音频等二进制资产按 `.gitattributes` 走 Git LFS。
