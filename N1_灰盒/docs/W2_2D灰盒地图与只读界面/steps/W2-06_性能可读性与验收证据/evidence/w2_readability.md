# W2-06 · 可读性检查与修复（S1 阶段记录）

> 状态：**S1 可读性修复已实现并完成阶段复验；不等于 W2-06 最终可读性验收完成**。本文件先记录已知字号欠账的修改与对照；8 页全量审计、地图三档/四季/详情/悬停/诊断/错误态逐项复核与最终 1280×720 截图将在 S3 由 `capture_w2_06.gd` 统一重拍后补全，独立 QA 结论不在本文件预写。所属步骤：[`../README.md`](../README.md)；验收：[`../03_W2-06验收标准.md`](../03_W2-06验收标准.md)。

## 1. 检查口径与修复前问题

- 视口：1280×720 实际渲染；中文字体由 Godot fallback 渲染。基线可读门槛：正文/图例/地图标签 ≥14px，页面/图例标题 ≥20px。
- 修复前对照（历史证据，保留不覆盖）：[`W2-04 w2_shell_map.png`](../../W2-04_只读主界面骨架/evidence/w2_shell_map.png)。旧版图例标题 15px、图例正文/图例项/来源 11–12px；地图季候徽标 13px、地图标签 12px（2×/3× 仅 14/16）；小字号在 720p 并排图例中阅读吃力。
- 旧 W2-03 的 tooltip 14px、详情卡正文 14px 已达标；本次只提升欠账项，不改字段/文案事实。

## 2. S1 修改内容

### 2.1 图例列与可读字号（`godot/scripts/ui/map_preview_screen.gd`）

- 新增 `LEGEND_TITLE_FONT_PX=20`、`LEGEND_BODY_FONT_PX=14`；图例标题 20px；提示、分组标题、11 个图层开关、四季图例、12 类标记图例、来源说明与独立页脚统一 ≥14px；季节/类别 swatch 10→12px；来源说明允许自然换行，不再因固定宽度被截断。
- 图例列 `LegendOverlay` 改为铺满地图右侧（top 14 / bottom -14），内部新增 `LegendScroll`（`ScrollContainer`，横向禁用、纵向自动、铺满），`LegendContent` 挂在滚动容器内；11 个图层项、四季 4 项、12 类标记图例与来源说明全部保留，不删项、不缩字。
- 只读红线：`LegendScroll.set_meta("n1_readonly_action","scroll_view")`，是 W2-05 既有白名单动作；不新增动作类型/写操作/输入控件。
- 夹具错误态：把 `LegendScroll` 从树上摘除，只挂 `LegendErrorContent` 普通 VBox（标题 20px、错误正文 14px），不引入任何 ScrollContainer / 滚动条，保持 W2-05 错误态计数仍为 scroll=0 / scrollbar=0 / scroll_view=0；重试成功后恢复滚动布局与图例。

### 2.2 自绘季候徽标与地图标签（`godot/scripts/ui/map/map_layer_renderer.gd`）

- 新增 `SEASON_BADGE_FONT_PX=14`，季候徽标由 13→14px。
- 新增 `LABEL_FONT_BY_ZOOM=[14,16,18]` 与 `label_font_px(zoom)`；地图标签 1×/2×/3× 分别 ≥14/16/18px，保留描边/阴影/颜色区分。
- 修复原 `_draw_labels` 中 region 分支改写局部 `fs` 导致后续实体字号串用的问题：每个实体统一按当前缩放取字号，不再按 kind 分叉或泄漏。

### 2.3 必要测试同步（不削弱语义）

- `tests/run_w2_05_tests.gd`：因合法新增 1 个图例滚动容器，成功态计数同步为 scroll 9 / scrollbar 18 / scroll_view 9（初始、选中后、清除后、重试恢复后）；动作控件仍为 20（初始/重试恢复）、21（选中后）、9（错误态）；错误态仍 scroll 0 / scrollbar 0 / scroll_view 0。新增 `LegendScroll` 存在、带 `scroll_view` 元数据的断言。
- `tests/run_w2_03_tests.gd`：仅把“右下角夹紧”合成光标从已被全高图例列占用的点，改到图例列左缘外侧、紧贴地图底边的自由地图区右下角；断言增加“不压图例”，其余语义不变。

## 3. S1 阶段复验（实际观测）

### 3.1 1280×720 实拍对照（临时探针，S3 用正式脚本重拍）

| 截图 | 观测 |
|---|---|
| [`w2_s1_gameshell_map_top.png`](w2_s1_gameshell_map_top.png) | 默认嵌入 GameShell 地图页：图例标题 20px、正文与图层项 14px；右侧出现图例内部纵向滚动条；11 个图层开关仍全部可见 |
| [`w2_s1_gameshell_map_legend_scrolled.png`](w2_s1_gameshell_map_legend_scrolled.png) | 图例滚动后：四季、12 类标记图例、来源说明全部可达并完整显示，证明下方条目无被裁切丢失 |
| [`w2_s1_standalone_normal_fit.png`](w2_s1_standalone_normal_fit.png) | 独立预览页 1280×720：字号提升后普通夹具图例完整显示、不需要滚动、来源说明自然换行为两行 |
| [`w2_s1_normal_zoom2_labels.png`](w2_s1_normal_zoom2_labels.png) | 2× 地图：标签与季候徽标字号提升后清晰可读，未被图例压住关键文字 |
| [`w2_s1_error_state.png`](w2_s1_error_state.png) | 错误态：右上角紧凑错误盒显示“图层与图例不可用”及失败原因，布局不溢出；树中无附加滚动容器 |

临时探针实测：GameShell 1280×720 下 `LegendOverlay.size=(330,489)`、`LegendScroll.size=(304,469)`，`vbar.max_value=549.0`、`vbar.page=469.0`（可滚动范围 80px）；设置 `scroll_vertical=100` 被夹紧为 80，`get_v_scroll_bar().visible=true`，底部来源说明完整可见。探针为临时脚本、已删除，不进入提交；最终代码与证据以 S3 正式采集为准。

### 3.2 自动化回归（S1 提交前）

- Godot `v4.7.2.stable.official.ed1daf0bf` headless：
  - W1 `run_w1_tests.gd`：223 通过 / 0 失败
  - W2-01 `run_w2_01_tests.gd`：60 / 0
  - W2-02 `run_w2_02_tests.gd`：99 / 0
  - W2-03 `run_w2_03_tests.gd`：103 / 0（含自由地图右下角夹紧）
  - W2-04 `run_w2_04_tests.gd`：102 / 0
  - W2-05 `run_w2_05_tests.gd`：150 / 0（新增图例滚动断言；旧/新计数见上文）
- 非 headless 启动冒烟：`Godot_v4.7.2-stable_win64_console.exe --path <N1_灰盒> --quit-after 180` 退出码 0；stdout 仅引擎/OpenGL 信息，stderr 为空。
- 只读静态扫描：W2-05 套件内 `scan_project` 覆盖 UI 19 / scene 3 / readmodel 2 / entry 2 = 26 文件，违规 0；夹具哈希、用户目录快照、旧存档存在状态与哈希不变量全部保持（详见 W2-05 输出，S3 汇总到 `w2_readonly.md`）。

## 4. 后续待办（S2–S4）

- 8 页全量可读性审计、地图三档/图层关闭/四季/stress/≥4 类详情/悬停/设置诊断/错误与恢复最终截图，以及静态字号断言；性能实测；独立 QA；最终验收表与文档收口。
