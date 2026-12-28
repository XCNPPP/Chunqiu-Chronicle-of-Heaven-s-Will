# W2-05 · 只读红线实测证据摘要

> 日期：2026-12-26（Asia/Shanghai）。本文件只记录已真实执行的测试/扫描/哈希；QA 与提交结论在回传后补。原始日志不进仓库，位于 `%TEMP%\n1_all_*.log`、`%TEMP%\n1_w2_05_tests.log`。

## 1. 环境与基线

- 工程：`D:\AI做游戏\春秋战略游戏\N1_灰盒`（`res://` 根）；分支 `n1-greybox`。
- Godot 可执行文件：`D:\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe`；版本 `4.7.2.stable.official.ed1daf0bf`。
- 文档与提交：W2-05 文档 `72c839d`；`run_w2_04_tests.gd.uid` `6151b67`；实现基线/计划前三步的起点 HEAD 为 `d080ced`（`W2-05: tag read-only UI actions`）。S1 搬家 `4f3eb98`、S2 元数据 `d080ced` 已在基线内；S3 守卫/测试/别名收尾/证据/文档已提交 `3deda5d`，并记入 `../06_QA与验收记录.md` 与 CHANGELOG。
- 未修改：`data/fixtures/*`、`data/schema/*`、`godot/scripts/core/*`、W2-01/02/03 代码与测试、v0.2 根目录代码；`tests/run_w2_04_tests.gd` 仅随诊断搬家同步 preload 路径（断言数未变）。

## 2. 命令与结果

统一命令（每个套件一次，`%TEMP%` 保存原始日志）：

```powershell
& $godot --headless --path $root --script res://tests/<suite>.gd *> $log
```

| 套件 | 退出码 | 通过 | 失败 | 关键错误行 |
|---|---:|---:|---:|---|
| `run_w1_tests.gd` | 0 | 223 | 0 | 无 `SCRIPT ERROR|Parse Error|ERROR:` |
| `run_w2_01_tests.gd` | 0 | 60 | 0 | 无 |
| `run_w2_02_tests.gd` | 0 | 99 | 0 | 无 |
| `run_w2_03_tests.gd` | 0 | 103 | 0 | 无 |
| `run_w2_04_tests.gd` | 0 | 102 | 0 | 无 |
| `run_w2_05_tests.gd` | 0 | **149** | 0 | 无（末行 `== W2-05 合计：149 通过，0 失败 ==`） |

- W2-05 自测记录：初版 102/0 → 校正词表和原因码 → 121→130→131→135/0；独立 QA 首轮 FAIL（P1×2、P2×9）后修复并新增 12 个回归检查 → 147/0；QA 第二轮 PASS（147/0）后修复其 P2-A～F 并新增 2 项回归 → **149/0**（详见 06）。最终 QA 确认与提交尚待完成。
- 非 headless 启动冒烟：`Godot_..._console.exe --path 'D:\AI做游戏\春秋战略游戏\N1_灰盒' --quit-after 120`，退出码 **0**；日志只有 `Godot Engine v4.7.2...` 与 `OpenGL API ... Compatibility` 两行，无 `SCRIPT ERROR|Parse Error|ERROR:`。
- Godot 编辑器导入（生成新脚本 `.uid`）：`--headless --editor --path ... --quit` 退出码 0；新增 UID：`tests/helpers/readonly_guard.gd.uid`、`tests/run_w2_05_tests.gd.uid`。

## 3. 控件动作清单（真实 GameShell，1280×720，正常夹具）

扫描含隐藏节点；路径是 `Guard.scan_tree(shell, root)` 输出的相对路径摘要。`interactive_count` 只计动作按钮（含隐藏重试/清除），不计纯 ScrollContainer/ScrollBar；`scroll_count` 计全部 ScrollContainer；`scrollbar_count` 只计合法 `scroll_view` 子树拥有的原生滚动条。

| 状态 | interactive_count | action_counts（非零项） | scroll_count | scrollbar_count | violations |
|---|---:|---|---:|---:|---|
| 默认（地图页 + 隐藏错误层） | 20 | nav_page 8、layer_toggle 11、retry_fixture_load 1、scroll_view 8 | 8 | 16 | 0 |
| 选中 `town_jin` 打开详情 | 21 | nav_page 8、layer_toggle 11、retry_fixture_load 1、clear_selection 1、scroll_view 8 | 8 | 16 | 0 |
| 夹具读取错误态 | 9 | nav_page 8（全禁用）、retry_fixture_load 1 | 0 | 0 | 0 |
| 错误态点击重试恢复（stress） | 20 | nav_page 8、layer_toggle 11、retry_fixture_load 1、scroll_view 8 | 8 | 16 | 0 |

跨状态动作按钮去重合计：8 + 11 + 1(重试) + 1(清除) = **21**；滚动容器 **8** = 7 个页面 `PageScroll`（overview/granary/finance/officials/council/history/settings）+ 1 个 `DetailScroll`。

关键路径（节选实测输出）：

- 导航 8 个：`ShellRoot/ShellBody/Sidebar/.../NavButtons/Nav_overview`、`Nav_map`、`Nav_granary`、`Nav_finance`、`Nav_officials`、`Nav_council`、`Nav_history`、`Nav_settings`（`nav_page`）。
- 图层 11 个：`.../Page_map/.../MapPanel/MapHost/LegendOverlay/LegendContent/LayerToggleGrid/LayerToggle_terrain|water|roads|factions|economy|settlements|projects|flows|military|season|labels`（`layer_toggle`）。
- 滚动 8 个：`.../Page_overview|granary|finance|officials|council|history|settings/PageScroll` 与 `.../Page_map/.../MapHost/DetailCard/DetailScroll`（`scroll_view`）。
- 重试 1 个：`ShellRoot/ShellBody/PageArea/FixtureErrorOverlay/.../FixtureRetryButton`（文本“重试读取夹具”，`retry_fixture_load`）。
- 清除 1 个：`.../MapHost/DetailCard/DetailClearButton`（仅选中后出现，`clear_selection`；路径前缀与 DetailScroll 同目录）。
- 默认态 `interactive_controls=20` 的文字扫描 0 违规；选中态 21 个 0 违规；错误态 9 个（重试+禁用导航）0 违规。普通 Label 的只读声明不在扫描范围（不是交互控件）。

## 4. 静态源码扫描

命令由 W2-05 测试内调用 `Guard.scan_project(ProjectSettings.globalize_path("res://"))`（只读枚举/读文件）；结果：

| 项 | 实测 |
|---|---|
| UI 脚本 `godot/scripts/ui/**/*.gd` | 19 文件 |
| 场景 `godot/scenes/**/*.gd|*.tscn` | 3 文件 |
| readmodel `godot/scripts/readmodel/**/*.gd` | 2 文件 |
| 入口 `godot/main.tscn` + `project.godot` | 2 文件（QA 首轮 P2-5 后纳入） |
| `files_scanned` / `violations` | **26 / 0** |
| `entry_files` / `baseline_ok` / `ok` | 2 / true / true；空/不存在工程返回 ok=false、baseline_ok=false、files=0 |

允许例外（仅记录，不删命中）：

| 文件 | 允许读依赖 | 命中次数 | 说明 |
|---|---|---:|---|
| `godot/scripts/readmodel/boot_diagnostics.gd` | `DataCatalog`、`RulesCore`、`GameClock`、`RngStreams`、`SaveStore.DEFAULT_DIR` | 26 | 只读诊断：`RulesCore.create` 用独立诊断种子、只读属性投影；`SaveStore.DEFAULT_DIR` 是只读路径常量，无 save/load/写模式 |
| `godot/scripts/readmodel/w2_view_provider.gd` | `DataCatalog`、`SchemaValidator` | 6 | 夹具读取/校验既有只读用法 |

UI/场景/入口中 `RulesCore`/`SaveStore`/`GameClock`/`RngStreams`/`DataCatalog`/`StateStore`/`BootDiagnostics` 及规则写、路径加载 core、存档读写、FileAccess/DirAccess/OS 外部进程、网络/模型类均为 0 命中；旧 `godot/scripts/ui/boot_diagnostics.gd*` 不存在。扫描器自身在 `tests/helpers/readonly_guard.gd`，不进入生产扫描面。

## 5. 负向自检摘要（证明不是空绿）

运行期（临时 Node 树/测试内构造，不写仓库）：

| 故意构造 | 期望/实际 |
|---|---|
| 未打标 `Button("征兵")` | 2 条违规：`untagged_interactive` + `banned_word`（term=征兵） |
| 给同一按钮 `set_action(...,"nav_page")` 后 | 余 1 条 `banned_word`，仍失败 |
| 文本改为合法“国势总览” | `ok=true`、violations=[]、inventory 1 条 |
| `Button("出征")` 带合法 `nav_page` | `banned_word` 命中“出征” |
| `LineEdit`（空文本） | `forbidden_node`，interactive_count 计入；其占位/文本“保存”另报 `banned_word` |
| 未标 `ScrollContainer` | `untagged_scroll_container`，内部滚动条报 `forbidden_scrollbar` |
| `ScrollContainer` 错标 `nav_page` | `forbidden_action` + 内部滚动条 `forbidden_scrollbar` |
| 合法 `ScrollContainer(scroll_view)` | 不违规，内部两条原生滚动条只计入 `scrollbar_count` |
| 合法按钮 + 合法滚动容器对照 | 通过，inventory 2 条；普通 Label 文本不误报 |
| `classify_kind` / `is_interactive_node` | 分类与对合法按钮/普通 Label/滚动子节点的判断通过 |
| `TextureButton`（合法 nav_page）tooltip="征兵"、子 Label="出兵" | 不取缺失的 text 属性、无 SCRIPT ERROR；两禁词均命中，interactive_count=2 |
| 只读 `ProgressBar`（value=50） | 归 other，不误报 forbidden_node |
| 普通 `RichTextLabel`（无 meta_clicked、文本含“征兵/存档”） | 不因内部 VScrollBar 误报 forbidden_scrollbar；ok=true、interactive=0、scrollbar=0 |
| `ColorPickerButton`/`OptionButton`/`MenuButton` 打合法 nav_page | 先判受限节点，三者均 `forbidden_node`（interactive_count=3；MenuButton 即使带 popup 项含“征兵”也仍被节点类型阻断） |

静态负向（内存源码，不落仓库）：UI 样本中的 `apply_effect`、`upsert_annotation`、`next_year`、`SAVE_PATH`、`WebSocketClient`、`RulesCore`、`HTTPRequest`、`SaveStore`、`save_snapshot`、`record_decision`、`FileAccess.WRITE`、`API_KEY` 等逐项命中；4 个**路径字符串加载 core** 样本（rules_core+advance_clock_day / rules_core+restore_checkpoint / game_clock+reset / state_store+restore_state）均命中 `core_path_load`；注释中的 core 路径不误报；数字模式 `FileAccess.open("...",2)`、`OS.execute`、`OS.shell_open`、`DirAccess.open().remove_absolute/make_dir_recursive_absolute/copy_absolute/rename_absolute`、`ResourceSaver.save`、`ConfigFile` 全部命中；仅注释/文档字符串中的词豁免且行号正确；整词边界不误报；`httprequest` 小写不误报 `HTTPRequest`；场景文件命中 `HTTPRequest`；非 UI/readmodel 路径不扫描（但 `scan_source_file` 对存在但越界文件返回单条 `<unmapped_path>`，如 `core/rules_core.gd`，不静默空绿）；合法 `boot_diagnostics` 样本无违规；`SaveStore.save_snapshot`/`FileAccess.WRITE` 在 readmodel 写样本中命中；readmodel-only `READMODEL_ONLY_WRITE_TOKENS=["reset","restore","restore_state"]` 在 boot 源码样本中实测命中 `reset@3`、`restore@3`、`restore_state@2` 且 `group=rule_write`；标识符 `reset_count/restored_data/unrestored`、UI 同名词与场景 reset/restore 不误报；`scan_source_file` 对不存在文件返回 `<read_error>`、对越界但存在文件返回 `<unmapped_path>`；`scan_project` 对空/不存在工程返回 `ok=false, baseline_ok=false, files=0`。`set_action` 拒绝非白名单并保持旧值；合法打标白名单 5 类。

## 6. 不变量与只读实跑前后对照

交互序列（真实 GameShell，真实 pressed/toggled/输入事件/ScrollContainer 属性；临时缩详情卡视口只用于制造滚动回归，随即恢复布局）：

1. 逐个点 8 个导航按钮，每次确认 `current_page` 与树扫描全绿；回地图。
2. 11 个 `layer_toggle` 复选框逐个关闭→全隐态扫描仍绿（`interactive_count=20`）→逐个恢复；每步 `W2ViewProvider` 源数据不变。
3. MapView 直接 `_gui_input` 拖动（>4px）使本地相机中心改变且无选中；滚轮上滚 1×→2×；`restore_state` 回到初始相机快照、拖动状态结束。
4. 选中 `town_jin`，详情卡打开、21 动作控件、扫描全绿；把真实 `DetailScroll` 所在详情卡临时压到 110px 视口，得到 `max_scroll=304`，设置 `scroll_vertical=1` 后实际值到 1，再归零并用 `_layout_detail_card()` 恢复。
5. 点击清除：`selected_id` 清空、图层保持全开、按钮移除、扫描回到 20/8/16；再点设置导航确认切页正常。
6. 夹具错误态（脚本 loader 返回失败）：扫描 9 动作控件（8 禁用导航 + 1 重试）/0 滚动/0 滚动条、全绿；把 loader 切到合法 stress 后点重试，恢复默认 map、8 页、20/8/16、扫描全绿。

前后对照表：

| 对象 | 交互前 | 交互后 | 断言 |
|---|---|---|---|
| `data/fixtures/w2_demo_view.json` SHA-256 | `4e3bf97d3870dd2c090307cde5b8798b0f13b5f2cc01f0badf21285790c37fca` | 同左 | 相等 |
| `data/fixtures/w2_stress_view.json` SHA-256 | `18fc5d76fc37b036bab0371d888282e08aed8eebf2dfee1fb357c0304651d794` | 同左 | 相等 |
| `W2ViewProvider.load_normal()["data"]` | 规范化 JSON | 与左逐字符相等 | 深度相等 |
| `W2ViewProvider.load_stress()["data"]` | 规范化 JSON | 与左逐字符相等 | 深度相等 |
| `view_data`（含 visible_layers/hover/selected） | 初始 | 交互后恢复相等（全部图层开、无选中） | `view_before == view_after` |
| `GameShell.get_diagnostics()` | 初始 | 相等 | 只读快照一致 |
| `GameShell.get_topbar_texts()` | 初始 | 相等 | 顶栏不变 |
| `user://n1_greybox` 目录快照 | `{"exists":false,"files":[]}` | 同左 | 目录仍不存在，无新建存档/.tmp/.bak |
| v0.2 旧存档 `user://meow_chunqiu_save.json` | 不存在；若存在只读哈希、不解析/不打印 | 仍不存在 | 存在性一致，无哈希内容打印 |
| 详情滚动（临时缩视口） | max=0（默认内容不溢出） | 强制后 max=304、scroll_vertical=0→1→0，布局恢复 | 可滚动且无残留 |
| 11 层开关 | 全开（false_count=0） | 全关（11）→全开（0） | 仅本地渲染副本；源数据不变 |

## 7. 残余风险与范围外

- 守卫覆盖运行期控件/输入事件与本仓源码静态 token，**不等于 OS 级沙箱/抓包/内存隔离**；不覆盖第三方节点的未来行为。
- D-W2-05-07 不要求新增页面截图/WMCP 真实桌面输入回归；W2-05 不改变可见界面（仅元数据/别名/搬家），前端证据沿用 W2-04 的 **28 张 PNG（12 张 1280×720 页面截图 + 16 张 960×540 Windows-MCP 真实桌面截图）与 W2-04 的 102 项自动测试**；W2-05 自测为 149 项。后续若新增可交互节点需先过白名单评审。
- 详情滚动是通过测试内临时缩小真实 `DetailScroll` 视口制造溢出来验证（正常夹具详情文本刚好不溢出），生产布局未改；自动恢复后再次扫描/点击清除正常。
- 静态扫描采用注释剥离+字符串保留、整词/点号精确匹配；未知第三方工具脚本不在扫描范围。W2-06 仍要做最终可读性/性能/全仓审计；W2 总标签/合并/推送未做。
- 独立 QA 与提交结果见下节（回传后填入）。

## 8. 独立 QA 与提交摘要

- 独立 QA 子代理 `qa-w2-05`：首轮 **FAIL**（无 P0；P1×2、P2×9）→ 逐条修复并补回归（135→147/0）→ **第二轮 PASS（无 P0/P1；147/0）** → P2-A～F 已修复并自测 149/0 → **第三轮最终确认 PASS（无 P0/P1；149/0）**，3 条文档同步 P2 已修正。完整记录见 [`../06_QA与验收记录.md`](../06_QA与验收记录.md)。
