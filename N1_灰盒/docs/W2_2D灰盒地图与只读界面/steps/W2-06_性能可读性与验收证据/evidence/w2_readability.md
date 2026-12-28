# W2-06 · 可读性审计与修复（S1 修改 + S3 最终复验）

> 状态：**S1 修改已落地，S3 在最终代码上重拍 26 张 1280×720 截图并逐项目检；独立 QA（`qa-w2-06`）已复核，AC-W2-06-02 可读性 PASS（无 P0/P1），S4 收口完成**（2026-12-26）。本文件不预填用户验收结论；QA 报告见 [`w2_qa.md`](w2_qa.md)。所属步骤：[`../README.md`](../README.md)；验收：[`../03_W2-06验收标准.md`](../03_W2-06验收标准.md)。

## 1. 口径与已知欠账

- 1280×720 真实窗口、非 headless；中文字体走 SystemFont 回退。基线：正文/图例/地图标签 ≥14px；页面/图例标题 ≥20px。
- 修复前对照（历史证据，保留不覆盖）：[`W2-04 w2_shell_map.png`](../../W2-04_只读主界面骨架/evidence/w2_shell_map.png)。旧版图例标题 15px、图例正文/项/来源 11–12px；地图季候徽标 13px、地图标签 12px（2×/3× 仅 14/16px），720p 下并排图例阅读吃力。

## 2. S1 修改摘要（当时复验）

### 2.1 图例列（`godot/scripts/ui/map_preview_screen.gd`）

- 新增 `LEGEND_TITLE_FONT_PX=20`、`LEGEND_BODY_FONT_PX=14`；提示、分组标题、11 个图层开关、四季图例、12 类标记图例、来源说明与页脚统一 ≥14px；swatch 10→12px；来源说明允许自然换行。
- `LegendOverlay` 改为铺满地图右侧（top 14 / bottom -14）；内部新增 `LegendScroll`（横向禁用、纵向自动）包住 `LegendContent`；11 层、四季、12 类与来源全部保留，不删项、不缩字。
- 只读：`LegendScroll.set_meta("n1_readonly_action","scroll_view")`，复用 W2-05 既有白名单；不新增动作类型/写操作/输入控件。
- 夹具错误态：从树上摘除 `LegendScroll`，只挂普通 `LegendErrorContent` VBox（标题 20px、正文 14px）；错误态 scroll/scrollbar/scroll_view 仍全 0。

### 2.2 自绘季候徽标与地图标签（`godot/scripts/ui/map/map_layer_renderer.gd`）

- `SEASON_BADGE_FONT_PX=14`（13→14px）。
- `LABEL_FONT_BY_ZOOM=[14,16,18]` + `label_font_px(zoom)`，1×/2×/3× 标签分别 ≥14/16/18px；修复旧 `_draw_labels` 中 region 分支改写局部 `fs` 导致后续实体字号串用的问题。

### 2.3 必要测试同步

- `tests/run_w2_05_tests.gd`：同步合法新增的 `LegendScroll`：成功态 scroll 8→9、scrollbar 16→18、scroll_view 8→9（初始/清选后/重试恢复）；动作控件 20/21/9 不变；新增 `LegendScroll` 存在与元数据断言。详见 [`w2_readonly.md`](w2_readonly.md)。
- `tests/run_w2_03_tests.gd`：仅把“右下角夹紧”合成光标从已被全高图例占用的点移到图例左缘外、贴地图底边的自由区，并加“不压图例”断言；语义不变。
- `tests/run_w2_06_tests.gd` 内置 18 项可读性静态断言 + 9 项图例滚动运行期断言（实际数值/常量/滚动配置，不只看注释）。

## 3. S3 最终逐项可读性审计（全部在最终代码上实拍并目检）

最终采集：`tests/capture_w2_06.gd`（非 headless，根视口 1280×720 原样抓图）退出 0、stderr 空、`SHOTS_TOTAL=26`、**59 通过 / 0 失败**、每图 `err=0`。图像全部位于本目录；逐项观察如下：

| # | 范围 | 最终截图 | 观察到的事实 / 结论 |
|---|---|---|---|
| 1 | 国势总览 | [`w2_shell_overview.png`](w2_shell_overview.png) | 顶栏五项读数带标签/单位/趋势，占位徽标持续；总览卡与边界卡正文 16px，标题 20px+；全部在 720 高首屏内，无截断。 |
| 2 | 地图（GameShell 默认） | [`w2_shell_map.png`](w2_shell_map.png)、[`w2_legend_scrolled.png`](w2_legend_scrolled.png) | 图例标题 20px，提示/图层项/图例/来源 14px；11 个图层开关全部在首屏可见；图例内容高于可视区时右侧出现内部滚动条，滚到底后四季/12 类/来源完整可见（探针量化：overlay 330×489、scroll 304×469、vbar max 549 / page 469，可滚 80px）。地图仍可读，无关键控件被遮挡丢失。 |
| 3 | 粮仓/田亩 | [`w2_shell_granary.png`](w2_shell_granary.png) | 所有条目带“待 W3/W4 接入（占位）”，无编造数值；左结构卡/右边界卡齐整，正文无溢出。 |
| 4 | 财政 | [`w2_shell_finance.png`](w2_shell_finance.png) | 收入/支出等均为占位结构，注明 W4/W5 接入范围；所有数值性描述均带待接入/占位标签；无截断。 |
| 5 | 官员 | [`w2_shell_officials.png`](w2_shell_officials.png) | 花名册/官署/选才…均待 W5（部分 W6）占位；长边界说明自然换行；正文 ≥14px，无越界。 |
| 6 | 国策与议政 | [`w2_shell_council.png`](w2_shell_council.png) | W6/W7 占位结构完整；右侧禁止入口/操作边界不遮挡、不溢出。 |
| 7 | 国史/秘录 | [`w2_shell_history.png`](w2_shell_history.png) | W6/W7 占位结构；外部/内部用途区分清楚；卡片高度自适应，未裁字。 |
| 8 | 设置（含诊断） | [`w2_shell_settings.png`](w2_shell_settings.png) | 同屏完整显示模型设置只读占位（不读取/不保存/不显示 API Key）与“关于/启动诊断”只读数据；采集断言 `PageScroll` 无需滚动（vbar.max ≤ viewport）。因此无独立 `w2_settings_diagnostics.png`（其会是同字节重复）。 |
| 9 | 地图三档缩放 | [`w2_map_zoom1.png`](w2_map_zoom1.png)、[`w2_map_zoom2.png`](w2_map_zoom2.png)、[`w2_map_zoom3.png`](w2_map_zoom3.png) | 1×→2×→3× 逐级放大且像素清晰；标签字号随档 14/16/18px，季候徽标 14px；关键文字（东仓/学宫/季节）清楚，未被图例压住。 |
| 10 | 图层关闭 | [`w2_layers_off.png`](w2_layers_off.png) | 仅经本地 CheckBox 关闭水系/聚落/标注；水体、聚落及文字消失，其余层/图例/状态正常，UI 右上“W2 占位/只读”与底栏仍可见；仍只读。 |
| 11 | 四季 | [`w2_season_spring.png`](w2_season_spring.png)、[`w2_season_summer.png`](w2_season_summer.png)、[`w2_season_autumn.png`](w2_season_autumn.png)、[`w2_season_winter.png`](w2_season_winter.png) | 由 `w2_demo_view.json` 的内存副本改 `map.season` 驱动，夹具文件未改；左下角季节/天气徽标清楚（春·微雨「雨」、夏·燥热「暑」、秋·清霜「霜」、冬·细雪「雪」），配色随季变化且标签仍可读；底部状态栏明确写出“data/fixtures/w2_demo_view.json · 测试内存副本 season=… · fixture=true”。 |
| 12 | stress 夹具 | [`w2_stress.png`](w2_stress.png)、[`w2_stress_legend_scrolled.png`](w2_stress_legend_scrolled.png) | 236 实体/12 类 1× 全显；地图更密但势力压力/聚落/田块/道路等仍可区分；图例与来源可经内部滚动完整查看，未报错。 |
| 13 | 只读详情（≥4 类） | [`w2_detail_town.png`](w2_detail_town.png)、[`w2_detail_field.png`](w2_detail_field.png)、[`w2_detail_project.png`](w2_detail_project.png)、[`w2_detail_army.png`](w2_detail_army.png) | 点选 town=绛邑、field=晋北畴田13、project=东仓扩建、army=西境戍卒，均弹出左侧只读详情卡（388×414，位图左上 14,14），不压右侧图例；标题、类别、所属/锚点、占位明细字段/数值/单位、最近变化、来源与占位声明均完整可读，无截断。 |
| 14 | 悬停 | [`w2_hover_tooltip.png`](w2_hover_tooltip.png) | 悬停 `town_jin` 绛邑 仅出现名称+类别+占位的 tooltip，不打开详情卡、不形成选中；tooltip 位置避让标记/图例，无遮挡关键内容。 |
| 15 | 设置/错误态与恢复 | [`w2_error_fixture.png`](w2_error_fixture.png)、[`w2_error_recovered.png`](w2_error_recovered.png) | 注入失败后为紧凑只读错误卡：标题“占位夹具读取失败”20px+、正文/原因 14px，无溢出/无滚动容器、无旧页面读数、导航仍只读；重试后恢复默认 normal 地图/8 页，画面与 `w2_shell_map.png` 一致。 |

最终截图之外的阶段/支线证据：

- `w2_map_zoom1.png` 与 `w2_shell_map.png` 同初始状态（同 sha256），用于 AC 要求的“三档缩放”序列起点；`w2_error_recovered.png` 同样回到该默认画面。
- 图例首屏底部个别行被内部视口截断是滚动区域的正常表现（右侧滚动条明确可见）；滚到底可达全部图例与来源，不是内容丢失或关键控件溢出。

## 4. S1 阶段探针实拍（过程证据，保留不覆盖）

| 截图 | 观测 |
|---|---|
| [`w2_s1_gameshell_map_top.png`](w2_s1_gameshell_map_top.png) | GameShell 默认地图页：图例标题 20px / 正文与项 14px，右侧内部滚动条可见 |
| [`w2_s1_gameshell_map_legend_scrolled.png`](w2_s1_gameshell_map_legend_scrolled.png) | 图例内部滚动到底：四季/12 类/来源全部可达 |
| [`w2_s1_standalone_normal_fit.png`](w2_s1_standalone_normal_fit.png) | 独立预览页：normal 夹具图例无需滚动，来源自然换行两行 |
| [`w2_s1_normal_zoom2_labels.png`](w2_s1_normal_zoom2_labels.png) | 2× 标签/季候徽标字号提升实拍 |
| [`w2_s1_error_state.png`](w2_s1_error_state.png) | 错误态紧凑提示卡，无滚动容器 |

探针实测：GameShell 1280×720 下 `LegendOverlay.size=(330,489)`、`LegendScroll.size=(304,469)`、`vbar.max_value=549.0`、`vbar.page=469.0`；设 `scroll_vertical=100` 被夹紧为 80，`get_v_scroll_bar().visible=true`，底部来源完整可见。探针脚本为临时文件已删除；最终以 S3 的 `capture_w2_06.gd` 为准。

## 5. 自动化与剩余边界

- 静态：W2-06 套件 18 项（主题常量 BODY=16/SMALL=14、标题≥20、图例字号常量 14/20、徽标 14、`[14,16,18]`、图例在带 `scroll_view` 的 `LegendScroll` 内、11 层顺序等）全过。
- 运行期：9 项（GameShell stress 1280×720 下 LegendScroll 量程/可滚到底/在预览内无横向溢出/带白名单）全过；人工目检 26 张最终 PNG 无关键文字截断、关键控件遮挡或乱码。
- 全量回归见 [`w2_tests.md`](w2_tests.md)；只读红线见 [`w2_readonly.md`](w2_readonly.md)。独立 QA 已 PASS（AC-W2-06-02 可读性；无 P0/P1；`qa-w2-06` 独立复拍 26 张与提交字节完全一致、目检 13 张关键 PNG 未见错字/关键截断/陈旧画面）；W2 整体验收仍待用户明确确认。
