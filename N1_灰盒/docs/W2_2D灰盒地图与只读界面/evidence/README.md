# W2-01 验收证据目录

> 对应任务卡：[`steps/W2-01_2D地图与镜头.md`](../steps/W2-01_2D地图与镜头.md)。本目录只证明 W2-01，不代表 W2-02–06 已完成。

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
