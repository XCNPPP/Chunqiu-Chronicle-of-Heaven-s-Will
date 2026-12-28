# W2-03 · 证据目录

> **状态：实现、自测与真实页面取证完成；`qa-w2-03` 首轮 FAIL 的 1 项 P1 与 2 项 P2 已修复，复轮 **PASS（无 P0/P1）**；已单独提交 `249a743` / `49def44`，2026-12-26 经用户抽检通过关闭；不自动开始 W2-04。** 2026-12-26。
> 本目录只收 W2-03（点选/悬停/只读详情）的证据；不把计划或 W2-02 旧证据算作本步通过。实现范围见 [`00_W2-03任务清单.md`](../00_W2-03任务清单.md)，验收基线见 [`03_W2-03验收标准.md`](../03_W2-03验收标准.md)。

## 1. 自动测试（2026-12-26，本机 Godot 4.7.2）

统一命令（在 PowerShell 中）：

```powershell
$godot = 'D:\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe'
$n1 = 'D:\AI做游戏\春秋战略游戏\N1_灰盒'
& $godot --headless --path $n1 --script res://tests/run_w1_tests.gd
& $godot --headless --path $n1 --script res://tests/run_w2_01_tests.gd
& $godot --headless --path $n1 --script res://tests/run_w2_02_tests.gd
& $godot --headless --path $n1 --script res://tests/run_w2_03_tests.gd
```

| 套件 | 结果 | 退出码 |
|---|---|---|
| `run_w1_tests.gd` | **223 通过 / 0 失败** | 0 |
| `run_w2_01_tests.gd` | **60 通过 / 0 失败** | 0 |
| `run_w2_02_tests.gd` | **99 通过 / 0 失败** | 0 |
| `run_w2_03_tests.gd` | **103 通过 / 0 失败** | 0 |

> 说明：`run_w2_03_tests.gd` 的 103 项含：`MapPicker` 的 12 种 kind、半径边界/候选优先级、平移/边界/缩放/图层关闭/输入不变性；`MapView` 的悬停/点击/拖拽阈值/Esc 两段/空白清除/叠层拦截/选层隐藏语义；详情卡 12 类字段映射与回退、页面 1280×720 布局、切换夹具清空；tooltip 避让详情卡/图例并退化隐藏的 P1 回归；只读数据/夹具不变性与静态红线扫描。
>
> 最后一条命令的非零退出码会从 PowerShell `$LASTEXITCODE` 读取；本报告结果来自修复后实际运行，不是预期值。复核时若改代码必须重新实际运行。

## 2. 页面截图（`capture_w2_03.gd`，非 headless，1280×720，7 张）

命令：

```powershell
& $godot --path $n1 --script res://tests/capture_w2_03.gd
# 退出码 0；== W2-03 截图巡检：20 通过，0 失败 ==
```

| 文件 | 画面内容 | 对应验收 |
|---|---|---|
| [`w2_03_hover_tooltip.png`](w2_03_hover_tooltip.png) | 悬停「绛邑（占位）·城邑·占位」→ 仅高亮 + tooltip（不选中、无详情卡） | AC-W2-03-02 |
| [`w2_03_detail_normal.png`](w2_03_detail_normal.png) | 点击绛邑 → 详情卡显示类别/所属/锚点/rows/recent/占位声明/来源，地图高亮 | AC-W2-03-04/05 |
| [`w2_03_detail_owner_fallback.png`](w2_03_detail_owner_fallback.png) | 官吏「司徒·占位乙」无 `owner_id` → 由 `anchor_id`（绛邑）推导所属晋、锚点绛邑 | AC-W2-03-04 |
| [`w2_03_selected_layer_hidden.png`](w2_03_selected_layer_hidden.png) | 已选绛邑后关闭「聚落」层 → 详情卡保留、提示“该实体所在图层已隐藏”，地图高亮收起 | AC-W2-03-05/D-W2-03-06 |
| [`w2_03_detail_stress.png`](w2_03_detail_stress.png) | 切换 stress 夹具并选中「聚落01（压力占位）」→ 详情卡、无残留 normal 选中 | AC-W2-03-05/06 |
| [`w2_03_cleared_then_hover.png`](w2_03_cleared_then_hover.png) | 清除后再悬停雍邑 → 只显示 tooltip，无卡片/无选中 | AC-W2-03-03 |
| [`w2_03_bad_fixture_error.png`](w2_03_bad_fixture_error.png) | 坏夹具错误态（演示空结果）：图例区提示加载失败、无残留卡片/tooltip/选中、不崩 | AC-W2-03-03/06/07 |

> 全部来自关闭-重构后的最终代码；1280×720 为标准基线窗口。截图文件只含游戏画面。

## 3. Windows-MCP 真实页面交互（`tests/tools/windows_mcp_w2_03_driver.py`，960×540，18 张）

前置：本机 `dsh-windows-mcp` 0.9.1 运行正常，驱动脚本通过其 MCP stdio `serve` 启动，客户端获取真实屏幕坐标；`dsh-windows-mcp` 设置 screenshot_scale=0.75。游戏窗口客户区由 `GetClientRect` 动态测量（本次为 origin=(640,336), size=(1280,720)），未用硬编码坐标去点。

运行方式（**先由外部启动 N1 游戏窗口**，再由驱动通过 Windows-MCP 注入真实输入并保存截图；运行结束后外部关闭该进程）：

```powershell
$proc = Start-Process -FilePath 'D:\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64.exe' -ArgumentList @('--path','D:\AI做游戏\春秋战略游戏\N1_灰盒') -PassThru
# 等窗口就绪后：
$py = 'C:\Users\tez\.dsh\dsh-windows-mcp\toolchain\0.9.1\windows-mcp\Scripts\python.exe'
& $py 'D:\AI做游戏\春秋战略游戏\N1_灰盒\tests\tools\windows_mcp_w2_03_driver.py'
# 退出码 0；截图保存到本目录 w2_03_wmcp_*.png
# 收尾：Stop-Process -Id $proc.Id -Force
```

> 证据真实性说明：驱动保存的是 Windows-MCP 的桌面截图（1920×1080，含无关桌面），交付前用 `System.Drawing` 按 `(480,252,960,540)` 裁成纯游戏窗口 960×540（0.75× 客户区）；没有修改像素内容或重绘。驱动只发送真实的移动/点击/拖拽/滚轮/按键，不调用游戏内部选中 API。

| # | 截图文件 | 真实动作与画面结果 |
|---|---|---|
| 01 | [`w2_03_wmcp_01_hover_field.png`](w2_03_wmcp_01_hover_field.png) | Move 到「楚南畴田01（占位）」→ 只出现 tooltip/描边，未选中 |
| 02 | [`w2_03_wmcp_02_detail_field.png`](w2_03_wmcp_02_detail_field.png) | Click → 选中田地并打开详情卡（类目/所属/锚点/行/占位声明） |
| 03 | [`w2_03_wmcp_03_card_inside_click_drag.png`](w2_03_wmcp_03_card_inside_click_drag.png) | Click+Drag 卡片内部 → 不穿透，选中、相机中心、卡片均不变（镜头仍 1×、中心 (896,512)） |
| 04 | [`w2_03_wmcp_04_blank_click_cleared.png`](w2_03_wmcp_04_blank_click_cleared.png) | Click 地图空白 → 卡片/高亮消失，“未选中” |
| 05 | [`w2_03_wmcp_05_detail_town.png`](w2_03_wmcp_05_detail_town.png) | Click 绛邑 → 城邑卡与城镇高亮 |
| 06 | [`w2_03_wmcp_06_detail_project.png`](w2_03_wmcp_06_detail_project.png) | Click 学宫营建 → 工程卡（进度/工料/工期） |
| 07 | [`w2_03_wmcp_07_detail_official.png`](w2_03_wmcp_07_detail_official.png) | Click 司徒·占位乙 → 官吏卡，所属/锚点由绛邑推导 |
| 08 | [`w2_03_wmcp_08_detail_army.png`](w2_03_wmcp_08_detail_army.png) | Click 北境斥候 → 军务卡（卒员/军粮/警讯） |
| 09 | [`w2_03_wmcp_09_detail_convoy.png`](w2_03_wmcp_09_detail_convoy.png) | Click 渭上粮车 → 粮车卡（去向/粮载/脚程） |
| 10 | [`w2_03_wmcp_10_esc_cleared.png`](w2_03_wmcp_10_esc_cleared.png) | Press Esc → 清除选中/悬停/卡片 |
| 11 | [`w2_03_wmcp_11_layer_off_click_no_selection.png`](w2_03_wmcp_11_layer_off_click_no_selection.png) | 点图例关闭“聚落” → 再点原 town 屏幕位置 → 不命中（点击坐标显示但无选中） |
| 12 | [`w2_03_wmcp_12_layer_on_select_town.png`](w2_03_wmcp_12_layer_on_select_town.png) | 重开“聚落” → 点击 town → 恢复命中/详情卡 |
| 13 | [`w2_03_wmcp_13_selected_layer_off_card_kept.png`](w2_03_wmcp_13_selected_layer_off_card_kept.png) | 已选中 town 时关闭“聚落” → 详情卡保留，卡内提示图层隐藏，地图高亮收起 |
| 14 | [`w2_03_wmcp_14_selected_layer_on_restored.png`](w2_03_wmcp_14_selected_layer_on_restored.png) | 重开“聚落” → 详情卡提示移除，地图高亮恢复 |
| 15 | [`w2_03_wmcp_15_zoom2_same_town.png`](w2_03_wmcp_15_zoom2_same_town.png) | 在 town 上滚轮 1×→2× → 点击同点仍命中 town；高亮随缩放，中心 (936,424) |
| 16 | [`w2_03_wmcp_16_zoom3_same_town.png`](w2_03_wmcp_16_zoom3_same_town.png) | 再滚轮 2×→3× → 点击同点仍命中 town；高亮随缩放，中心 (949,395) |
| 17 | [`w2_03_wmcp_17_final_cleared.png`](w2_03_wmcp_17_final_cleared.png) | 回滚到 1× 并点空白清除 → 页面干净，无选中/卡片 |
| 18 | [`w2_03_wmcp_18_p1_near_card_hover.png`](w2_03_wmcp_18_p1_near_card_hover.png) | 复现首轮 QA 的 P1：选中 town、缩放到 2×并平移后，鼠标移到卡片左缘外约 4px 命中“中牧苑” → 四个候选位都无安全空间时 tooltip 隐藏（画面中不显示），卡片标题/类别行保持完整可读、仍保持选中；另有安全位探针确认 tooltip 在安全位置正常恢复显示 |

**人为查看**：以上 18 张均实际打开查看过；tooltip/详情卡文字和图层状态与表格一致。`dsh-windows-mcp` 真实点击路径已覆盖 hover/click/卡片拦截/空白/Esc/图层开合/缩放后命中/清除，以及“卡片边缘外 4px 悬停不压卡”的 P1 回归，不只是自动合成事件。

## 4. 只读与输入不变性证据

- `godot/scripts/ui/**` 与新增 `godot/scripts/readmodel/**` 的静态扫描由 `run_w2_03_tests.gd` 执行：当前 UI/只读模块未发现 `RulesCore` / `apply_effect` / `record_decision` / `SaveStore` / `HTTPRequest` / `HTTPClient` 等写接口、存档、网络调用；详情卡/按钮只操作 `MapView` 的本地选择/相机状态。
- UI 本地副本：`MapView.get_view_data()` 返回深拷贝；悬停/选中/图层开关均不改夹具对象；`W2ViewProvider.load_normal()` 两次返回互不影响。`run_w2_03_tests.gd` 与 `run_w2_02_tests.gd` 均覆盖。
- 交互前后夹具源 SHA-256（2026-12-26，Windows-MCP 真实交互完成后）：
  - `w2_demo_view.json`：`4e3bf97d3870dd2c090307cde5b8798b0f13b5f2cc01f0badf21285790c37fca`
  - `w2_stress_view.json`：`18fc5d76fc37b036bab0371d888282e08aed8eebf2dfee1fb357c0304651d794`
- W2-03 不读写 `user://n1_greybox/` 存档；不修改 W1 核心；`run_w1_tests.gd` 仍 223/0、`run_w2_01_tests.gd` 60/0、`run_w2_02_tests.gd` 99/0。
- 只读界面：详情卡仅有「清除选择」按钮（及 Esc/空白点击同义入口）；无治理/编辑/数值修改/移动/行军/建造按钮。

## 5. 已知限制与留给后续（W2-04/05/06，不冒充已完成）

- **切页往返保留选中**：W2-03 还没有正式多页导航，`MapPreviewScreen` 内没有“切到别页再回来”的页面控件；已通过设置/隐藏-显示 `MapView` 与 `clear_selection`/`set_active` 契约测试打底，正式导航往返待 W2-04 验证。
- **图例及页脚 11–12px 字号**：W2-02 遗留可读性欠账，记录于 W2-06 总处理；本步新增的 tooltip（14px）与详情卡标题/类别/所属/行/说明/来源（14–22px）均为 ≥14px，没有把新组件欠账留给后续。
- **实体 tooltip 与图例原生提示的区别**：实体 tooltip 已避让详情卡（卡片可见时加 6px 安全边距）与图例，找不到安全候选位置时隐藏而不是硬铺；图例 CheckBox 的原生帮助 tooltip 曾横跨图例正文（首轮 QA P2），现已禁用（图例顶部已有常驻说明“只切换本地显示，不改规则状态”），避免遮挡。
- **坏夹具错误页**：沿用 W2-02 的既有错误呈现路径，不另造整页错误 UI；本步新增测试保证坏夹具不会留下残留选中/卡片。
- **Windows-MCP 截图比例**：工具在 0.75 截图缩放下取整/缩放；驱动点击使用真实物理坐标并动态测量客户区，因此不会用截图缩放后的坐标直接点。原始桌面截图不含无关账户隐私内容且已裁剪；驱动日志/临时文件不提交。
- **未做的事**：没有 W2-04 的 8 页壳、W2-05 总红线扫描、W2-06 性能/可读性最终验收；不开始 W2-04，等本步复核与用户抽检。

## 6. 独立 QA 与提交（复核后填写）

- `qa-w2-03` **首轮复核：FAIL**（2026-12-26）。无 P0；1 个 P1：实体 tooltip 在详情卡左缘外近距离悬停时会压住标题/类别；2 个 P2：图例 CheckBox 原生帮助提示压图例、01–05 头部状态仍是历史草稿。复跑四条测试均全绿（当时 W2-03 99/0）；确认核心拾取、状态机、只读红线、证据主体通过。
- **P1 修复**：`map_preview_screen.gd::_position_tooltip` 在卡片可见时把卡片区域（grow 6px）加入避让；四个候选位均不安全时隐藏 tooltip，不硬铺。`tests/run_w2_03_tests.gd` 增补 P1 回归（103/0）；`windows_mcp_w2_03_driver.py` 增补真实场景 18 并重取 18 张 WMCP 截图；7 张页面截图重出。
- **P2 修复**：CheckBox 原生 tooltip 禁用（图例已有等价常驻说明）；01–05 状态头与当前任务状态同步。
- **复轮复核：PASS**（2026-12-26，`qa-w2-03` 只读复核）。无 P0、无 P1；首轮 1 项 P1 经独立真实输入复验通过（重走 (720,203)→2×→两次拖动→(43,131) 原失败路径，场景 18 中标题/类别完整可读、无 tooltip 压卡；另以真实安全位探针确认 tooltip 正常恢复）；2 项 P2 已处理。复跑四条测试：W1 223/0、W2-01 60/0、W2-02 99/0、W2-03 **103/0**；25 张 PNG（7×1280×720 + 18×960×540）核对一致；夹具 SHA-256 未变；仓库卫生与只读红线通过。
- 复轮仅剩 1 条非阻断文档措辞（场景 18 实际是退化隐藏而非“避让到卡片外”），本文件已按实际画面改为“无安全位时隐藏，标题/类别保持可读”。
- 当前：W2-03 已提交并停在用户抽检点；不自动开始 W2-04。

**最终提交记录**：实现与证据提交 **`249a743`** — `W2-03: add map picking, hover and read-only detail`（48 files，`n1-greybox`）；随后仅补记哈希的文档小提交不改变代码与证据。当前停在用户抽检点，不自动开始 W2-04。
