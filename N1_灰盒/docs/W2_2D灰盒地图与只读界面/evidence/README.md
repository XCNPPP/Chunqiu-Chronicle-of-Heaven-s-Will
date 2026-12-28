# W2-01 / W2-02 验收证据目录

> 对应任务卡：[`W2-01`](../steps/W2-01_2D地图与镜头.md)（已验收）与 [`W2-02`](../steps/W2-02_地图图层占位.md)（QA 最终 PASS、用户抽检通过关闭）。本目录不代表 W2-03–06 已完成；W2-03 仅有自己的 evidence 占位说明。
>
> **用户验收记录（2026-12-26）**：W2-01 用户抽检“做的很好，我点了几下，没问题，继续”；W2-02 用户抽检“检验通过”。两步均已关闭，W2-03 仅进入文档待确认阶段。

## 1. 1280×720 页面截图（`tests/capture_w2_01.gd`，非 headless）

- [`w2_map_w2-01_zoom1.png`](w2_map_w2-01_zoom1.png)：初始 1×，中心 (896,512)。
- [`w2_map_w2-01_zoom2.png`](w2_map_w2-01_zoom2.png)：以视口中心滚轮上滚一档 → 2×；同屏格子的世界锚点保持。
- [`w2_map_w2-01_zoom3.png`](w2_map_w2-01_zoom3.png)：再上滚一档 → 3×。

说明：当前地图是 W2-01 代码绘制的占位色块，**不是**正式地形、夹具或历史地图。

## 2. Windows-MCP 真实桌面操作截图（960×540，纯游戏窗口裁剪）

工具：独立 `dsh-windows-mcp` 0.9.1（stdio MCP）→ Windows 真实鼠标/键盘；驱动脚本：`tests/tools/windows_mcp_driver.py`（主流程）、`tests/tools/wmcp_key_probe.py`（键盘补测）。截图从 1920×1080 桌面裁剪为游戏客户区，不含桌面/其它窗口。

| 文件 | 操作 | 观察（取自游戏状态条/画面） |
|---|---|---|
| [`windows_mcp_01_before.png`](windows_mcp_01_before.png) | 初始 | 1×，中心 (896,512) |
| [`windows_mcp_02_overlay_hover.png`](windows_mcp_02_overlay_hover.png) | 光标移到右上图例 | 图例更新悬停区域不触发地图点击/缩放；最后地图坐标保留（图例 `MOUSE_FILTER_STOP`；单测另有 overlay 拖动/滚轮拦截断言） |
| [`windows_mcp_03_after_drag.png`](windows_mcp_03_after_drag.png) | 左键按住拖动 (+180,+110) | 1×，中心 (896,512) → (716,402)，地图内容跟手、方向正确 |
| [`windows_mcp_04_after_wheel_up1.png`](windows_mcp_04_after_wheel_up1.png) | 光标在某地图点向上滚一格 | 2×，中心 (611,393)；锚点世界坐标保持 |
| [`windows_mcp_05_after_wheel_up2.png`](windows_mcp_05_after_wheel_up2.png) | 再向上滚一格 | 3×，中心 (576,389) |
| [`windows_mcp_06_after_wheel_down1.png`](windows_mcp_06_after_wheel_down1.png) | 向下滚一格 | 回到 2×，中心 (611,393) |
| [`windows_mcp_07_after_click.png`](windows_mcp_07_after_click.png) | 真实左键单击地图 | 状态条出现 `点击：格 (17, 12) · 仅发坐标`；中心仍 (611,393)（未误判为拖动） |
| `wmcp_key_00_focus.png` | 先点击地图取得焦点 | 2×，中心 (611,393) |
| `wmcp_key_03_up.png` | Windows-MCP `Shortcut("up")` | 2×，中心 (611,393) → (611,369)，每次 24px（2× 下 48/2） |
| `wmcp_key_04_left.png` | Windows-MCP `Shortcut("left")` | 2×，中心 (611,369) → (587,369) |
| `wmcp_key_01_w.png` / `wmcp_key_02_W.png` | Windows-MCP UIA `Shortcut("w"/"W")` | **限制证据**：中心不变；当前 Windows-MCP 的 SendKeys 单字母未让 Godot 产生地图平移（加 unicode 兜底后仍如此）。这不是物理 WASD 失败：WASD/方向键逻辑及 unicode-only 兜底由 `tests/run_w2_01_tests.gd` 覆盖，方向键已通过上表真实路径验证 |

## 3. 自动化测试（日志在临时目录，可重跑）

```powershell
$godot = 'D:\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe'
$n1 = 'D:\AI做游戏\春秋战略游戏\N1_灰盒'
& $godot --headless --path $n1 --script res://tests/run_w1_tests.gd      # 223 通过 / 0 失败
& $godot --headless --path $n1 --script res://tests/run_w2_01_tests.gd   # 60 通过 / 0 失败
```

残余风险：真实物理键盘 WASD 未通过 Windows-MCP 验证（该工具的 UIA 单字母限制），留待 W2-05/06 用真人键盘或 raw input 路径补测；W2-01 不读写规则/存档/网络。

## 4. W2-02 页面截图（1280×720，程序渲染，`tests/capture_w2_02.gd`）

- [`w2_02_normal_1x.png`](w2_02_normal_1x.png)：normal 夹具全图层、全类别（116 实体、12 类标记、11 层），1×；图例含图层、季候色和标记图例。
- [`w2_02_normal_2x.png`](w2_02_normal_2x.png)：同一夹具放大到 2×。
- 四季（仅测试副本改 `map.season`，无玩家改季控件；季候覆盖色 + 左下季候天气徽标）：
  [`w2_02_season_spring.png`](w2_02_season_spring.png)、
  [`w2_02_season_summer.png`](w2_02_season_summer.png)、
  [`w2_02_season_autumn.png`](w2_02_season_autumn.png)、
  [`w2_02_season_winter.png`](w2_02_season_winter.png)。
- [`w2_02_stress_1x.png`](w2_02_stress_1x.png)：stress 夹具 236 实体；初始 1× 基准视口（1214×556，中心 (896,512)）内 **236** 个非地形标记全部可见（≥220 要求）。
- [`w2_02_stress_water_labels_off.png`](w2_02_stress_water_labels_off.png)：stress 夹具关闭 `water`、`labels` 后的对比（水带消失、文字/边界标注消失，其余层保留）。

统计：

| 夹具 | 实体总数 | 类型数 | 分布 |
|---|---:|---:|---|
| `w2_demo_view.json` | 116 | 12 | field 72、village 8、project 6、mine 5、workshop 5、pasture 4、region 4、town 4、army 2、caravan 2、convoy 2、official 2 |
| `w2_stress_view.json` | 236 | 12 | field 140、village 16、project 12、mine 10、workshop 10、army 8、caravan 8、convoy 8、pasture 8、official 6、town 6、region 4 |

## 5. W2-02 Windows-MCP 真实桌面操作（960×540，纯游戏窗口裁剪）

驱动：`tests/tools/windows_mcp_w2_02_driver.py`（删除旧目标文件后重新运行，适配最终版含季候色图例的页面）。真实点击由 Windows-MCP Click 注入；位置依 Win32 客户区原点计算。截图以桌面原图保存后，此处仅保留 960×540 游戏客户区裁剪图。以下四张为 2026-12-26 QA P1 修复、四季色对齐红线并重出截图后的最终一轮。

| 文件 | 操作 | 观察 |
|---|---|---|
| [`w2_02_wmcp_01_before.png`](w2_02_wmcp_01_before.png) | 初始 | 水带可见，图例 `水系`/`标注` 勾选，占位徽标/季节色图例可见 |
| [`w2_02_wmcp_02_water_off.png`](w2_02_wmcp_02_water_off.png) | 点击 `水系` 复选框 | 水带与渡口消失；其余图层/图例仍在；出现“仅切换本地显示：水系（不改规则/数据/存档）”提示 |
| [`w2_02_wmcp_03_water_labels_off.png`](w2_02_wmcp_03_water_labels_off.png) | 再点击 `标注` 复选框 | 地图文字/势力标注消失；建筑/标记等仍显示；提示说明只改本地显示 |
| [`w2_02_wmcp_04_restored.png`](w2_02_wmcp_04_restored.png) | 重新勾选 `水系`、`标注` | 水带与文字标注恢复；夹具源文件未变（测试另验证深拷贝） |

## 6. W2-02 自动化测试（2026-12-26 最终一轮）

```powershell
$godot = 'D:\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe'
$n1 = 'D:\AI做游戏\春秋战略游戏\N1_灰盒'
& $godot --headless --path $n1 --script res://tests/run_w2_02_tests.gd   # 99 通过 / 0 失败
& $godot --headless --path $n1 --script res://tests/run_w2_01_tests.gd   # 60 通过 / 0 失败
& $godot --headless --path $n1 --script res://tests/run_w1_tests.gd      # 223 通过 / 0 失败
```

说明：W1 的 manifest 测试由“恰好 14 份”更新为“W1 的 14 份必须全部在册且总数 ≥14”，以允许 W2 追加只读视图 schema；W1 其余 222 项与 W2-01 60 项语义不变。W1 的 14 份 schema 文件字段未改。

## 7. 首轮独立复核与 P1 修复（2026-12-26）

- 首轮 `qa-w2-02` 结论 FAIL（无 P0；3 个 P1）：实体缺显式 `layer`；provider 未真正校验唯一性/层序/引用；渲染层序跟随夹具顺序。
- 修复后：`w2_view_model.schema.json` 实体必填 `layer`；`generate_w2_fixtures.py` 为全部实体写出 `layer`（normal 116/116、stress 236/236）；provider 补全并测试了 kinds/pages 唯一性、实体 id 唯一、kind/layer 匹配、anchor/owner 引用与固定层序拒绝；`map_layer_renderer.gd` 使用 canonical 层序与 `entity.layer`；四季覆盖色按红线改为春青绿/夏浓绿/秋橙黄/冬浅蓝灰。
- 回归：W1 223/0、W2-01 60/0、W2-02 **97/0**（第二轮补 `generated_note` 后为 **99/0**）；§4/§5 所有截图与真实点击证据已在本轮修复后重出。
- P2 未消失项：图例部分字号 11–12px，低于最终可读性目标（正文 ≥14px），留 W2-06 统一处理；图例遮挡评估同样留 W2-06。

## 8. 第二轮复核与 `generated_note` 修复（2026-12-26）

- 第二轮 `qa-w2-02`：首轮 3 个 P1 已确认修复；新发现 P1：红线要求的夹具 `generated_note` 缺失且 schema 不允许该字段。
- 修复：`w2_view_model.schema.json` 顶层 required/properties 增加 `generated_note`（string，8–240 字）；`generate_w2_fixtures.py` 写入固定非正式说明并重生成两夹具；`run_w2_02_tests.gd` 增加“两夹具含 generated_note”正测与“缺少 generated_note 被 schema 拒绝”负测。
- 最终本地回归：W1 **223/0**、W2-01 **60/0**、W2-02 **99/0**。`generated_note` 不影响渲染，§4/§5 截图仍为相同最终代码/夹具有效视觉证据。
- 已知非阻断边界（P2，记录在案，不在 W2-02 扩修）：provider 尚未拒绝重复 faction id、锚点环或 anchor 指向错误 kind；schema/provider 未单独拒绝纯空白 label；图例字号与遮挡留 W2-06。文档不再把这些表述为“全覆盖语义校验”。
- 第三轮独立复核 `qa-w2-02`：**最终 PASS**；复跑 W1 223/0、W2-01 60/0、W2-02 99/0；无 P0/P1，上述 P2 保持记录。W2-02 已提交 `a7fc6c3`，未打 `n1-w2` 标签，等用户抽检后再关闭本步/继续 W2-03。
