# W2-04 · 证据目录（复轮 QA PASS，已提交 `3812b1e`，用户抽检通过并关闭）

> **状态（2026-12-26）**：用户已确认 D-W2-04 全部按建议并开工；W2-04-01～08 已实现/取证/复核；首轮 `qa-w2-04` FAIL 的 P1（`boot_screen.gd` 的 `C_WARN` 作用域）与 P2 已修复并补回归，**复轮 PASS（无 P0/P1/P2 未处理项）；已提交 `3812b1e`；用户 2026-12-26 抽检通过并关闭 W2-04**。本目录所有截图来自最终代码。

## 1. 自动测试（本机自测）

Godot 4.7.2 stable；工程根 `N1_灰盒`，分支 `n1-greybox`，基线 `902d85a`（W2-04 文档提交）。

| 测试 | 结果（2026-12-26） |
|---|---|
| `run_w1_tests.gd` | **223 通过 / 0 失败**，退出码 0 |
| `run_w2_01_tests.gd` | **60 / 0**，退出码 0（仅场景路径改为 `map_preview.tscn`） |
| `run_w2_02_tests.gd` | **99 / 0**，退出码 0（仅场景路径改为 `map_preview.tscn`） |
| `run_w2_03_tests.gd` | **103 / 0**，退出码 0（仅场景路径改为 `map_preview.tscn`） |
| `run_w2_04_tests.gd` | **102 / 0**，退出码 0（新增；首轮 QA 后补真实 `w1_boot.tscn` 加载/挂载回归 2 项） |
| `capture_w2_04.gd`（非 headless，1280×720） | **18 检查 / 0 失败**，退出码 0，12 张页面截图（见 §3） |
| `w1_boot.tscn` 独立启动 / `capture_w1_boot.gd` | headless 退出码 0、0 个 ERROR；重采 `docs/evidence/w1_boot.png` 1280×720 成功（脚本挂载/诊断文本断言通过） |

运行方式：
```powershell
$godot = 'D:\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe'
$n1 = 'D:\AI做游戏\春秋战略游戏\N1_灰盒'
foreach ($t in 'run_w1_tests.gd','run_w2_01_tests.gd','run_w2_02_tests.gd','run_w2_03_tests.gd','run_w2_04_tests.gd') {
  & $godot --headless --path $n1 --script "res://tests/$t"
}
& $godot --path $n1 --script res://tests/capture_w2_04.gd
```

`run_w2_04_tests.gd` 覆盖（摘要）：
- 入口 `project.godot` → `main.tscn` → `GameShell`、默认页 `map`、8 页 8 导航、标题逐页对应夹具、唯一可见页。
- 布局：TopBar 66px、Sidebar 208px、StatusBar 30px，8 个导航首屏内不重叠，主题字体 `Microsoft YaHei` 回退；外壳自有标签字号 ≥14。
- 8 页内容合同关键词/占位标记；非地图页零按钮/零可编辑控件；地图页仅 W2-03 的 11 个图例 CheckBox（清除按钮选中后才出现）；按钮文案无治理动词；设置页逐行渲染诊断且无输入/下拉/数值控件。
- 真实点击信号走 8 个导航顺序、高亮唯一、`page_changed` 仅在切换时发一次；Tab 把焦点移到另一导航按钮、Enter/Space 实际激活页面；Esc 在非地图页不清地图选中、在地图页沿用 W2-03 清除。
- 仅一个 MapPreview/MapView（嵌入模式）、切页保留 zoom/center/层开关/选中/详情卡、离开清 hover/tooltip、拖动中切页取消拖动且切回释放不误选；重载 stress 后回默认 map、状态重置、地图拿到 236 实体。
- 错误态：坏结果（fixture=false、缺 data、缺 entities、pages 缺页、loader 返回非字典）均被拒绝且不残留旧数字/旧页面；重试按钮恢复默认 map/8 页/导航/错误覆盖层隐藏；空态（空实体、空指标、空页面文案）不崩。
- `BootDiagnostics.collect()` 纯数据（W1 14/14、全量 15/15、360 日、7 个 RNG 域）；`boot_screen.gd` 只依赖 BootDiagnostics；真实 load/instantiate `w1_boot.tscn` 并断言脚本挂载与就绪/14/14/15/15/360 日/7 分域文本；页面/GameShell 静态扫描无规则写/存档/网络/编辑器；夹具 SHA-256 未变。

## 2. Windows-MCP 真实页面取证

- 驱动：`tests/tools/windows_mcp_w2_04_driver.py`（Windows-MCP 0.9.1，serve 排除 App/PowerShell/FileSystem；环境 `WINDOWS_MCP_SCREENSHOT_SCALE=0.75`；需先启动 N1 工程窗口）。
- 结果：**退出码 0，16 张截图**（2026-12-26）；用真实鼠标点击 8 个导航按钮、设置页点击占位区后发送真实键盘 `a/b/c`、地图点击实体/图层复选框/滚轮、跨页往返、清除按钮、真实 `Tab`+`Space`、真实 `Tab`+`Enter`。
- 所有 16 张均为 960×540 纯游戏窗口（由 1920×1080 桌面截图按客户区原点 ×0.75 裁切，仅保留游戏画面），已逐张打开检查。
- 截图与要点：

| 文件 | 说明 |
|---|---|
| `w2_04_wmcp_01_default_map.png` | 启动默认地图页（只读壳、顶部/侧栏/底栏） |
| `w2_04_wmcp_02_overview.png` | 真实点击导航 → 国势总览 |
| `w2_04_wmcp_03_granary.png` | 粮仓/田亩占位页 |
| `w2_04_wmcp_04_finance.png` | 财政占位页 |
| `w2_04_wmcp_05_officials.png` | 官员占位页 |
| `w2_04_wmcp_06_council.png` | 国策与议政占位页 |
| `w2_04_wmcp_07_history.png` | 国史/秘录占位页 |
| `w2_04_wmcp_08_settings.png` | 设置只读占位 + 启动诊断（W1 14/14、全量 15/15 等） |
| `w2_04_wmcp_09_settings_after_typing.png` | 设置页真实点击后发送 a/b/c；与 `08` 逐字节相同，页面无输入控件 |
| `w2_04_wmcp_10_map_selected_town_qin.png` | 地图页点击“雍邑（占位）”→ 详情卡打开、选中高亮 |
| `w2_04_wmcp_11_map_zoomed2_labels_off.png` | 关闭“标注”层 + 滚轮放大 2×（中心 896,512、已选雍邑） |
| `w2_04_wmcp_12_officials_after_map.png` | 切到“官员”页：旧地图隐藏、无地图残留 |
| `w2_04_wmcp_13_map_restored_selection_zoom2.png` | 切回地图：与 `11` 逐字节相同 → 选中/详情卡/2×/图层隐藏完整保留 |
| `w2_04_wmcp_14_map_cleared.png` | 点击“清除选择”：卡片/选中消失，仍为 2×、标注层仍关；只清选择 |
| `w2_04_wmcp_15_key_tab_space_granary.png` | 真实键盘：点击地图导航获焦后 Tab→粮仓、Space 激活；高亮在“地图”和“粮仓”可辨 |
| `w2_04_wmcp_16_key_tab_enter_finance.png` | 再 Tab→财政、Enter 激活；高亮在“财政” |

- 说明：`08`/`09` 与 `11`/`13` 的逐字节相同分别证明“设置页输入无效”和“跨页状态像素级保留”；`14` 证明清除按钮只清选中，不重置相机/图层。
- 真实桌面错误态无法自然触发（真实夹具正常）；错误态/重试/空态由 `run_w2_04_tests.gd` 注入坏 loader 测试，页面截图由 `capture_w2_04.gd` 的测试注入 loader 产生（`w2_shell_error*.png`），**不声称是真实桌面自然触发**。

## 3. 页面截图（1280×720，`capture_w2_04.gd` 自动采集）

8 页 + 切页保留 + 设置诊断（同 settings 图）+ 错误/恢复，共 **12 张**：

- `w2_shell_overview.png`、`w2_shell_map.png`、`w2_shell_granary.png`、`w2_shell_finance.png`、`w2_shell_officials.png`、`w2_shell_council.png`、`w2_shell_history.png`、`w2_shell_settings.png`
- `w2_shell_settings_diagnostics.png`（诊断区，与 settings 相同，页面完整无需滚动）
- `w2_shell_map_selection_persist.png`（2×、labels 隐藏、town_jin 选中、详情卡保留）
- `w2_shell_error.png`（测试注入错误态，无旧夹具数字/页面）
- `w2_shell_error_recovered.png`（重试恢复默认地图）

合计证据目录 **28 张 PNG = 12 张 1280×720 + 16 张 960×540**，无其他尺寸。所有截图均为最终代码时间戳 2026-12-26 16:57–17:01 之后；最终文案/布局改动后重采。

## 4. 已记录的实现偏差 / 文档修订（待 QA 复核）

1. **工作包编号修订**：确认版 W2-04 文档里部分旧句把“官员”写成 W4、AI 写成 W5/W6；与 N1 总计划（W3/W4=经济与财政、W5=官员、W6=国君/AI、W7=天意/轻系统）不一致。页面实现按真实计划标注，并已修正 README/00/02/03 中相应编号；`原始任务骨架.md` 保留为历史归档并加说明。
2. **`boot_diagnostics.gd` 路径**：契约建议 `readmodel/boot_diagnostics.gd`，实际放在 `godot/scripts/ui/boot_diagnostics.gd`（只读纯数据边界、不接触玩家，W1 测试与旧场景保持兼容）。
3. **测试/装配 API 命名**：实际为 `get_current_page_id()`、`get_page(page_id)`、`get_pages()`、`get_nav_button(page_id)`、`get_map_page()`、`get_topbar_texts()`、`get_status_texts()`、`get_diagnostics()`、`set_fixture_loader()`、`reload_fixture()` 等（契约允许微调，已在 `06_QA与验收记录.md` 记录）。
4. **布局数值**：TopBar 66px、Sidebar 208px、StatusBar 30px；地图页与文本页统一页面左右边距 22px。确认版为“顶约 64、底约 26、侧栏 208”，实际取邻近整数值以保字号/对齐。
5. **错误文案**：`占位夹具读取失败`、`重试读取夹具`、`夹具：读取失败（只读）`（比原计划“未加载”更准确：读取/校验失败，不声称未加载）。
6. **W1 启动自检纯数据化**：新增 `boot_diagnostics.gd`；`boot_screen.gd` 不再 preload 核心对象，旧 `w1_boot.tscn` 仍可单独打开；`main.tscn` 改为 `GameShell`；W2-01/02/03 的测试与采集改为加载 `map_preview.tscn`（除路径外不改断言）。首轮 QA 发现 `boot_screen.gd` 错误分支误用 `C_WARN`（导致整个脚本解析失败），已改为 `ThemeKit.C_WARN` 并加真实加载回归。
7. **P2 类小项**：W2-02 图例仍保留 11–12px 字号（与 W2-03 相同，留 W2-06 总收口）；W2-04 新增页/顶栏/侧栏/底栏/诊断/标题均 ≥14px。
8. **首轮 QA P2 处理**：同步陈旧状态段；空态断言 `and/or` 优先级已加括号并断言缺省标题/摘要双文案；`capture_w1_boot.gd` 增加脚本挂载/诊断文本断言；移除忽略的 `tests/tools/__pycache__/`；详情卡占位文案折行保留为 W2-06 可读性观感项。

## 5. 夹具源与只读红线

- 夹具未改（SHA-256，Python/`FileAccess.get_sha256` 同值）：
  - `data/fixtures/w2_demo_view.json`：`4e3bf97d3870dd2c090307cde5b8798b0f13b5f2cc01f0badf21285790c37fca`
  - `data/fixtures/w2_stress_view.json`：`18fc5d76fc37b036bab0371d888282e08aed8eebf2dfee1fb357c0304651d794`
- UI 页面与 GameShell 不写规则、不读写存档、不连接网络/模型/API Key；`BootDiagnostics` 只在内核创建一次性自检对象并立即压成纯数据，展示层不持有对象引用。
- 本目录没有日志、API Key、存档或桌面原始截图；WMCP 原始桌面截图在裁切后未保留。

## 6. 当前止点

W2-04-01～09 实现、自测、取证、复轮 QA PASS 与提交 `3812b1e` 完成；首轮 QA 的 P1/P2 已修；**用户已于 2026-12-26 抽检通过并关闭 W2-04**。W2-05 文档待确认、未开工，不自动开始 W2-05/W2-06。
