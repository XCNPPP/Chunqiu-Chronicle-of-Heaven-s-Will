# W2-06 · 只读红线复核摘要

> 状态：**W2-05 守卫在最终可读性修改后复跑通过（150/0）；独立 QA（`qa-w2-06`）已复核，W2-05 150/0、26 文件静态扫描 0 违规、白名单未扩大、错误态 0 滚动、夹具/用户目录不变量通过，AC-W2-06-05 PASS（无 P0/P1），S4 收口完成**（2026-12-26）。数据来自 2026-12-26 19:08:13 全量 runner 内 W2-05 套件 stdout；原始日志仅在 `%TEMP%\n1_w2_06_tests\`；QA 报告见 [`w2_qa.md`](w2_qa.md)。

## 1. 命令、退出码与总数

```powershell
& 'D:\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe' --headless --path N1_灰盒 --script res://tests/run_w2_05_tests.gd
```

- W2-05：**150 通过 / 0 失败**，退出码 0，无 `ERROR/SCRIPT ERROR/Parse Error`（W2-06 S1 前为 149/0；新增图例滚动断言，不减少实质断言）。
- W2-06 套件内另有 9 项图例滚动运行期断言通过（见 [`w2_tests.md`](w2_tests.md) §2.1）。

## 2. 控件/滚动/动作计数（S1 前后）

| 场景 | W2-06 前（W2-05 完成） | S1 后（含图例内部滚动容器） | 说明 |
|---|---|---|---|
| 初始/清选后/重试恢复：scroll | 8 | **9** | 7 `PageScroll` + 隐藏 `DetailScroll` + 新增 `LegendScroll` |
| 同上：scrollbar | 16 | **18** | 9 个 `ScrollContainer` × 2 内置滚动条 |
| 同上：动作控件数 | 20 | **20** | 8 导航 + 11 图层开关 + 1 重试按钮；`LegendScroll` 为滚动容器不是动作控件 |
| 选中详情后：动作控件数 | 21 | **21** | 多 1 个 `clear_selection` |
| 选中详情后：scroll / scrollbar | 8 / 16 | **9 / 18** | `DetailScroll` 可见，`LegendScroll` 仍在树中 |
| 错误态：scroll / scrollbar / scroll_view | 0 / 0 / 0 | **0 / 0 / 0** | 错误态把 `LegendScroll` 从树中摘除，只挂普通 `LegendErrorContent` VBox |
| 初始动作分布 | nav 8 / layer 11 / retry 1 / scroll_view 8 | nav 8 / layer 11 / retry 1 / **scroll_view 9** | `LegendScroll` 带 `set_meta("n1_readonly_action","scroll_view")` |
| 选中后增加动作 | clear_selection 1 | clear_selection 1 | 其余不变 |

运行期断言确认：`LegendScroll` 存在且带 `scroll_view` 元数据；真实 GameShell 初始/切 8 页/11 层全隐/选中/清选/重试恢复/错误态的树扫描 `ok` 且 `violations` 为空；`DetailScroll` 溢出时滚动值真实增大并归零；最后再次扫描 20 动作控件仍全绿。

## 3. 静态扫描与只读不变量

- `scan_project`：`ui=19 scene=3 readmodel=2 entry=2 files=26 violations=0`；`baseline_ok`；`files_scanned` 等于四类之和；不可读文件、缺失文件、未映射 core 路径不静默放绿。
- `SCAN_EXEMPTION` 仅 `readmodel/boot_diagnostics.gd`（允许只读依赖 DataCatalog/RulesCore/GameClock/RngStreams/SaveStore.DEFAULT_DIR）与 `readmodel/w2_view_provider.gd`（允许 DataCatalog/SchemaValidator）；两者均在 W2-05 已验证的只读白名单内，UI/场景不加载 core。
- 运行期不变量：实际点击后夹具文件 SHA-256 不变；`user://n1_greybox` 目录快照不变、不生成 `.tmp/.bak`；v0.2 旧存档只读哈希、存在状态与哈希不变（不解析/不打印）。
- S1 未新增控件类型、网络、模型调用、文件写入或存档路径；`LegendScroll` 复用既有白名单 `scroll_view`，图例只切本地显示。

## 4. 结论边界

- 本摘要只复述实际测试输出，不替代独立 QA；W2-05 历史 QA 记录保持原样，本步未修改其结论。
- 更详细 W2-05 证据见 [`../../W2-05_只读红线检查/evidence/w2_readonly.md`](../../W2-05_只读红线检查/evidence/w2_readonly.md)（历史）与本文件（W2-06 最终代码复跑）。
