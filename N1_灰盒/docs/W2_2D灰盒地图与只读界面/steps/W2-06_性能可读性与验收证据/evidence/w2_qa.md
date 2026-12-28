# W2-06 · 独立 QA 复核报告（`qa-w2-06`）

> 本报告由独立只读子代理 `qa-w2-06` 返回，主代理整理落盘；未改动 QA 结论。QA 全程只读仓库、未写文件、未提交、未开始 W3。复核对象：`D:\AI做游戏\春秋战略游戏\N1_灰盒`，分支 `n1-greybox`，HEAD `508fd8358036c268be2609015a36722ab5506a28`（S3 提交 `508fd83`，2026-12-26）。

**最终结论：PASS**（无 P0、无 P1；P2 共 3 项，均非阻断，须在最终验收汇报中显著披露并由后续收口消化）。

## 1. 只读声明与独立执行记录

- 全程未修改、创建、删除任何仓库文件；未执行 `git add/commit/checkout/tag/merge/push/restore`；未改夹具、用户存档、`v0.2` 根工程；未开始 W3。
- 仅向系统 `%TEMP%` 写了两个只读复算脚本与截图复跑日志，均在仓库外。复拍 `capture_w2_06.gd` 前工作树 clean；复拍后 26 张 PNG 字节完全一致，无 diff、无需恢复。

| # | 实际执行命令 / 动作 | 退出码 | 关键输出 |
|---|---|---|---|
| 1 | `git status --short`（开始前） | 0 | 空（clean） |
| 2 | `pwsh -NoProfile -File N1_灰盒/tests/tools/run_w2_all.ps1`（cwd=Git 根） | 0 | `RUNNER_EXIT=0`；W1 223/0、W2-01 60/0、W2-02 99/0、W2-03 103/0、W2-04 102/0、W2-05 150/0、W2-06 64/0；各步 `errors=0`；总判定 PASS；summary 位于 `%TEMP%\n1_w2_06_tests\summary.md`（2026-12-26 19:11:27）；W2-05/W2-06 stderr 均 0 字节 |
| 3 | `D:\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe --path N1_灰盒 --script res://tests/capture_w2_06.gd`（非 headless） | 0 | 13.3s；`SHOTS_TOTAL=26`；`== W2-06 截图巡检：59 通过，0 失败 ==`；26 条 `SHOT ... size=(1280, 720) err=0`；stderr 0 字节，无 `FAIL` 测试行 |
| 4 | 复拍后 `git status --short`、`git diff --stat` | 0 | 均空（26 张 PNG 字节相同，未产生 diff） |
| 5 | 独立 Python 复算可见实体数（读 `data/fixtures/w2_stress_view.json`，`tile_px=32`，236 实体，中心 896,512，zoom 1） | 0 | 1214×556→236；1026×517→196；1028×544→208；1112×565→227；1186×697→236；1346×697→236（与 JSON 一致） |
| 6 | 逐张核对 26 终稿尺寸、SHA256、HEAD LFS 指针；核对 `.gitattributes`、`git lfs ls-files` | 0 | 26/26 为 1280×720；26/26 在 HEAD 为 LFS 指针；HEAD 无任何非 LFS PNG；磁盘 31 张 = 26 终稿 + 5 张 S1 过程图 |
| 7 | 文档/代码交叉核对 & 目检 13 张关键 PNG | 0 | `w2_readability.md` 截图映射覆盖 26/26；`w2_perf.md` 与 JSON 数值逐项一致 |
| 8 | 范围与卫生：`git diff --name-status 27bf1ee..508fd83`、核心/夹具/场景/工程文件 diff、`git log --merges`、`git remote -v`、`git stash list`、标签/分支、`git diff --check 27bf1ee..HEAD` | 0 | 见 §2.4；`diff --check` 无输出 |

**复核边界说明**：QA 未自行重跑 60 秒性能采集——`capture_w2_perf.gd` 会改写受版本控制的 `w2_perf_stress.json/.md`，与只读约束冲突；对 AC-01 采用“审阅现有 S2 JSON/MD + 审阅采集代码 + 独立复算可见实体数 + 全量回归复跑（含 perf_stats 断言）”的方式核对。主代理已在此前以非只读方式实跑性能采集（wrapper exit 0、script_errors 0），JSON/MD 生成时间与提交一致。

## 2. 独立复跑与实测观测

### 2.1 全量 headless 回归（独立复跑，全部实际通过）

| 步骤 | 通过 | 失败 | 进程退出码 | 备注 |
|---|---|---|---|---|
| W1 全套 | 223 | 0 | 0 | 不删弱既有契约 |
| W2-01 | 60 | 0 | 0 | — |
| W2-02 | 99 | 0 | 0 | 参考视口 236≥220 的基线用例仍全绿 |
| W2-03 | 103 | 0 | 0 | tooltip 夹紧探针改为“图例左缘外自由地图区且不压图例” |
| W2-04 | 102 | 0 | 0 | — |
| W2-05 | 150 | 0 | 0 | 由 149→150，见 2.2 |
| W2-06 | 64 | 0 | 0 | 构成：29 性能 helper + 8 W1 空年冒烟 + 18 可读性静态 + 9 图例滚动运行期 |

### 2.2 W2-05 只读守卫观测

- 初始态：`nav_page=8 / layer_toggle=11 / retry_fixture_load=1 / scroll_view=9`，`scroll_count=9`、`scrollbar_count=18`（原 8/16，增量恰为新增的 1 个 `LegendScroll`），交互控件数保持 20。
- 选中态 21 动作 / 9 滚动 / 18 滚动条；清除后回到 20/9/18；缺夹具错误态 `nav_page=8, retry=1, scroll_count=0, scrollbar_count=0`；重试恢复后 20 动作 / 9 滚动 / 18 滚动条。
- 静态扫描：`ui=19 scene=3 readmodel=2 entry=2`，合计 **26 文件、violations=0**；豁免仅 `boot_diagnostics.gd`、`w2_view_provider.gd` 两项既有白名单，本次 `guard.gd` 未改、白名单未扩大；新增的 `LegendScroll` 以 `Guard.ACTION_META_KEY` 标为 `scroll_view` 并实际可纵向滚动，因此 8→9 的白名单计数有依据。
- 动态不变量：`w2_demo_view.json`（`4e3bf97d…`）与 `w2_stress_view.json`（`18fc5d76…`）运行前后哈希一致；`INVARIANT_USER_DIR exists=false`、旧存档 `exists=false`——未写用户目录/存档。
- W2-05 测试改动仅同步滚动计数并新增 1 条 `LegendScroll` 元数据断言，交互控件数、只读红线断言均未放宽。

### 2.3 非 headless 最终截图复拍（独立复跑）

- 退出码 0、耗时约 13.3s、stderr 0 字节；`SHOTS_TOTAL=26`，名单与 `capture_w2_06.gd` 源码顺序、`w2_readability.md` 映射表 26/26 吻合；`w2_error_fixture` 后的恢复断言通过。
- 复拍后 `git status`、`git diff` 均空：提交中的 26 张 PNG 就是最终代码确定性重拍的原始字节，不存在“陈旧截图/后期改字”。
- 采集方式核对：`root.size=(1280,720)`、`root.get_texture().get_image().save_png()`，不裁剪不后期；四季为 `load_normal()` 的 `duplicate(true)` 内存副本改 `map.season`，底栏 `source_path` 明示“测试内存副本 season=…”；error/recovered 由测试 loader 首调返回失败、重试返回 `load_normal()`，有 `TEST_SOURCE` 打印；`layers_off` 走真实 CheckBox，hover/详情走 `map_view._gui_input`，四季/异常均未改磁盘夹具。

### 2.4 Git、范围、LFS、未提交文件核对

- `27bf1ee..508fd83` 变更范围：运行时仅 `godot/scripts/ui/map/map_layer_renderer.gd`、`godot/scripts/ui/map_preview_screen.gd`；测试仅改 `run_w2_03_tests.gd`、`run_w2_05_tests.gd` 并新增 W2-06 的 `perf_stats.gd`、`capture_w2_perf.gd`、`run_w2_06_tests.gd`、`capture_w2_06.gd`、`run_w2_all.ps1`、`run_w2_perf.ps1`（含 `.uid` 与 runner 相关辅助）；其余为文档/证据。
- 对 `godot/scripts/core`、`data`（夹具）、`godot/main.tscn`、`godot/project.godot`、`godot/scripts/ui/game_shell.gd` 的 diff 均为空；`guard.gd` 亦未改。**未越界改 W1 核心/夹具/W2-05 守卫**。
- 提交历史无 merge commit；无 remote（未推送）；stash 为空；分支仅 `main c5cef37`、`n1-greybox 508fd83`；标签仅 `n1-w1 31fe4a4`、`v0.2.0 9989cb2`（`v0.2` 根工程标签未动），无 `n1-w2`。
- `git diff --check 27bf1ee..HEAD` 无输出、退出 0；工作树 clean，无未提交/未跟踪临时文件。
- **LFS**：`.gitattributes` 对 `*.png` 配 `filter=lfs diff=lfs merge=lfs -text`；26 终稿在 HEAD 全为 `git-lfs.github.com/spec/v1` 指针，`git lfs ls-files` 正常。
- **重复哈希属预期**：`w2_shell_map == w2_map_zoom1 == w2_error_recovered == w2_s1_gameshell_map_top`（同一初始默认地图画面，三张终稿对应三个不同用例的状态采集）；`w2_legend_scrolled == w2_s1_gameshell_map_legend_scrolled`（S1 探索图与终稿滚到底状态一致）。均为确定性渲染结果，README 已说明，不构成陈旧/重复冒充。

## 3. AC-W2-06-01 性能核查与“可见实体口径冲突”裁定

### 3.1 性能数值、门槛与 `w2_perf.md` 一致性

JSON `w2_perf_stress.json`（`generated_at_local 2026-12-26 19:01:36`）与 `w2_perf.md` 逐项核对**一致，未发现矛盾或夸报**：

| 维度 | 门槛 / 要求 | 实测 | 判定 |
|---|---|---|---|
| 载体与环境 | D-W2-06-01：GameShell `main.tscn`、非 headless、1280×720 | Win 10.0.26300 / Ryzen 5 9600X / RTX 5060 Ti / Godot 4.7.2-stable official（`ed1daf0b…`）/ gl_compatibility / `headless=false`；`main.tscn` 实例 + `set_fixture_loader(load_stress)`；requested/root/display 均 1280×720；11 层全显 | 符合 |
| 夹具 | `w2_stress_view.json` 236 实体 / 12 类，不得改动 | 236 实体，12 类计数（army8/caravan8/convoy8/field140/mine10/official6/pasture8/project12/region4/town6/village16/workshop10）与独立读取一致；文件哈希前后不变 | 符合 |
| 时长 | 预热 2s + 连续 60s | warmup 2.0s；采样 60.015s；3601 帧；5 周期×12s | 符合 |
| 平均 FPS | ≥30，报告是否达 60 目标 | **60.001**（3601/60.015=60.0017），`target_avg_fps_60_hit=true`；1s 桶最低 60.0、末桶 61、零值桶 0/60 | 达标（≥60 目标命中） |
| 帧时 | P95 ≤33.3ms | P50 16.666 / **P95 16.759** / P99 16.805 / max 17.382 / avg 16.666 ms | 达标 |
| 长卡顿 | >250ms=0；100–250ms 尖峰报告解释 | >33.3ms 0 次；>250ms 0 次；100–250ms 尖峰 0 次 | 达标 |
| 内存 | 增长 ≤max(5%, 2MiB)，四点不单调持续上升 | start 35,502,545 → preheat 112,283,301 → t15 112,863,563 → t30 113,396,675 → t45 113,453,779 → t60 113,047,403 → end 113,047,451 B；增长 **764,150 B = 0.681%**（限值 5,614,166 B）；`quarter_valid=true`、`monotonic_rising=false`；peak 142,601,393 B | 达标 |
| 脚本/包装 | 脚本错误 0、崩溃 0 | `script_error_count=0`、`wrapper_process_exit_code=0`、`wrapper_elapsed_seconds=63.73`、`wrapper_pattern_scan` matched 0 / warning 0 | 达标 |
| 动作真实性 | 自动平移/缩放/图层开关/点选清除，计数真实 | 5 周期：zoom 20 次（1→2→3→2→1，`levels_seen=[1,2,3]`）；图层 water/settlements/labels 关 15/开 15 共 30 次，末态全开 `final_hidden=[]`；六类实体各选 5 次共 30、清除 30，`final_selected=""`；平移 4 向循环各 2.5s，位移帧 left291/right318/up182/down197，边界帧 left610/right582/up703/down718，四向均真实移动；末态 zoom 1、center [1277.79, 765.50]；`all_actions_ok=true` | 真实有效 |
| 优化声明 | 不假称已做性能优化 | `perf_optimization_done=false` | 诚实 |

一致性结论：`w2_perf.md` 所列数值、内存序列/增量、动作计数、双视口可见数、环境、gates 与 JSON 及独立复算全部吻合；`verdict.ok=true`、`gates.overall_ok=true`、`runtime_metrics_ok=true` 成立。需精确表述：`overall_ok` 中的 `fixture_reference_visibility_ok` 以参考视口的 236≥220 计算，不是以 GameShell 活动视口的 196 计算。

### 3.2 可见实体三口径（JSON + 独立复算一致）

| 口径 | 视口 | 中心 / 缩放 | 可见非地形实体 | 备注 |
|---|---|---|---|---|
| W2-02 参考视口 | 1214×556 | (896,512) / 1× | **236** | `meets_ge_220=true`；W2-02 测试同公式 |
| GameShell 实际地图视口（S2 压测） | 1026×517 | (896,512) / 1× | **196** | 窗口本身 1280×720；`preview_size_px=1028×544` 为含标题条的控件，实际绘制/裁剪区为 1026×517 |
| 若按 preview 控件尺寸（非实际） | 1028×544 | (896,512) / 1× | 208 | 仅用于确认 196 不是算错 |

JSON 的 `visibility_metrics` 分字段记录：`reference_w2_02`（236 / `meets_ge_220=true`）与 `active_gameshell_viewport`（196，无达标标记）并附 `discrepancy_note`；`w2_perf.md` 并列 236 与 **196**，未用 236 冒充外壳读数。QA 独立复算 196 与 JSON/文档一致，披露属实。

### 3.3 QA 独立裁定：属 **P2 残余风险**，不是 P0/P1，不阻断 PASS

1. **这是需求文本内部冲突，不是 W2-06 实现缺陷**：AC-W2-06-01 同时要求“1280×720 真实渲染 + 初始 1× 可见非地形 ≥220”与 D-W2-06-01“必须在 GameShell `main.tscn` 内压测”；而 1280×720 GameShell 在既有左侧 212px 导航栏、页头、卡片边框下地图实际视口只有 1026×517。独立扫描：高度 517 时即便加宽到 1298 仍到不了 220；高度 565 时宽 1056 可达 220。同时满足“不改窗口、不改外壳布局、不改 W2-02 已封版夹具、在 1280×720 GameShell 实显 ≥220”在数学上不可行。W2-06 没有改夹具/缩窗口/关图层三种造假选项，真实外壳 196 是唯一诚实答案。
2. **性能结论仍成立且有余量**：压测加载完整 236 实体、11 层全开的真实 GameShell；196 是活动地图视口内可见数（236 的 83%、220 的 89%），仍是高密度场景；平均 60.001 FPS、P99 16.805ms、max 17.382ms，距 33.3ms 门槛有余量。236 实体在参考视口由 W2-02 独立证据验证。
3. **原始红线未被削弱**：夹具 236 实体/12 类未动（哈希前后一致）；窗口未缩；图层/图例开关未为过线而改；W2-02 的 99/0 中参考视口 236≥220 基线约定未删未弱。
4. **披露充分**：JSON 与 `w2_perf.md` 均把 196 与 236 并列；设计文档 D-W2-06-01 已事先预判该冲突并规定“在 GameShell 压测、未改夹具”。缺的只是验收方对该口径的明示确认，属验收记录问题，非产品/证据缺陷。
5. **判 P1 会迫使实施者做更坏的事**：改夹具破坏 W2-02 封版证据与跨步基线；缩窗口/加宽视口或收窄侧栏属 W2-04/W2-05 界面基线变更，超出 W2-06 范围且需重拍重签多步证据。

**关闭建议（P2-1，非阻断）**：
- 在最终验收汇报与 `w2_verification.md` 的 AC-01/AC-02 行**显著并列写明**：“≥220 为 W2-02 参考视口（1214×556）口径，实测 236；GameShell 1280×720 实际地图视口 1026×517，实测 196；压测全程使用真实 GameShell，未改夹具/窗口/图层。”并请用户在 W2 验收时明确认可该口径解读。
- 不要引用 `verdict.ok=true` 暗示“外壳可见 ≥220”；在 AC-07 收口文档注明：`fixture_reference_visibility_ok` 绑定参考视口，`active_gameshell_viewport.visible=196` 为外壳实显值，不参与 220 门槛；无需改 JSON 数据。
- **可选加强（非必须，不改夹具不放宽门槛）**：追加更大窗口的 GameShell 可见数参考点（按当前外壳估算 1366×768→约 1112×565 可见 227≥220；1440×900→约 1186×697 可见 236）。须实施者实际用 GameShell 复测，估算≠实测，只能作补充说明，不得替换 1280×720 正式压测。
- 仅当验收方裁定“必须在 1280×720 GameShell 实显 ≥220”为硬门槛时，才升级为需求冲突由需求方修订 AC 文字（如把 ≥220 明文绑定参考视口），或另立范围变更处理外壳布局；不是 W2-06 证据缺陷，不应记 P0/P1 打回。

## 4. AC-W2-06-02..05 审阅要点

**AC-02 可读性（PASS）**
- 静态断言全过：`N1Theme` BODY=16 / SMALL=14；标题 ≥20px（页/卡片标题 22px、图例标题 20px）；地图标签按缩放 14/16/18px（`LABEL_FONT_BY_ZOOM: Array[int] = [14, 16, 18]`）；季候徽标 `SEASON_BADGE_FONT_PX := 14`；`SystemFont` 仍为 Microsoft YaHei 回退链；图例正文/项 14px、色块 12px、来源说明自动换行；图例 11 层固定顺序与开关语义未改，未添加交互/动作（`interactive_count` 仍 20/21）。
- 图例改为 `LegendScroll`（`horizontal_scroll_mode=disabled`、`vertical=auto`，元数据 `scroll_view`）+ 内部 `LegendContent`；错误态 `_show_legend_error_layout()` 脱开滚动容器挂 `LegendErrorContent`，保证错误态 `scroll_count=0`；正常/选中/清选/恢复 9 滚动 18 滚动条，与 W2-05 同步。
- 渲染器改动仅“按缩放选择 14/16/18 并加粗 + 季候徽标 14px + 去掉 region 分支改写局部字号”；图例 overlay 全高；未改数据模型/规则/夹具/存档/provider。
- 终稿 26 张映射齐全：`w2_readability.md` 的映射表覆盖 26/26；QA 脚本核对 `shots_not_named_in_readability=` 空。
- QA 目检 13 张关键 PNG，未见错字、乱码、关键控件截断或陈旧画面：`w2_shell_map`、`w2_legend_scrolled`、`w2_stress`、`w2_map_zoom3`、`w2_layers_off`、`w2_error_fixture`、`w2_shell_settings`、`w2_detail_town`、`w2_shell_overview`、`w2_season_winter`、`w2_hover_tooltip`、`w2_shell_council`、`w2_map_zoom2`。
- 观察（非缺陷）：默认态图例最底行被滚动视口边界裁住、滚动后标题滚出属标准内部滚动，滚动条可见且内容均可达；详情卡作左浮层压住部分地图属 W2-03 既有交互；stress 密布标签是压测夹具本意；均不违反“无关键控件溢出/遮挡”。

**AC-03 截图证据（PASS）**：非 headless 终稿统一重拍已独立复跑：26 张齐全、59/0、退出 0、stderr 空；全 1280×720；全部 LFS；`README.md` 有生成命令/最终提交/映射；旧证据保留；四季/错误注入在代码、底栏与 README 标注；无伪造/后期改字；重复哈希两组为确定性结果（P2-2）。

**AC-04 W1 回归与空年冒烟（PASS）**：W1 223/0；W2-06 64/0 中 8 项 W1 空年冒烟用 `RulesCore.create(20261226,…)` + `TickEngine.run_years(3)` 在内存跑到 1080 日，`days_run=1080`、`finished=true`、`years=3`、终局时钟 `-767-01-01`，空资源/标记/效果，`user://n1_greybox` 前后快照不变；`perf_stats.gd` 纯函数 29 项通过。

**AC-05 全量回归与只读证据（PASS）**：全量 7 步全绿且退出码 0；W2-05 150/0、26 文件 0 违规、错误态 0 滚动、重试恢复、`:user`/夹具不变量全过；白名单未扩大，图例滚动计数变更已同步测试与文档；非 headless 复拍 stderr 空、脚本错误 0。

## 5. AC-W2-06-01..08 独立结论汇总

| AC | 结论 | 独立依据 / 状态说明 |
|---|---|---|
| AC-W2-06-01 性能 | **PASS**（附 P2-1 显著披露条件） | GameShell 非 headless 60.015s/3601 帧、avg 60.001 FPS、P95 16.759ms、max 17.382ms、>250ms=0、尖峰 0、内存 +764,150B（0.681%，非单调上升）、脚本错误 0、动作计数真实、夹具 236/12 类未动；196 vs 220 属需求口径冲突，如实披露，列 P2-1，非阻断 |
| AC-W2-06-02 可读性 | **PASS** | 字号/图例滚动/可读性改动合规；26 张映射齐全；抽检无错字/关键截断/陈旧画面；功能与红线未削弱 |
| AC-W2-06-03 截图证据 | **PASS** | 非 headless 独立复拍 59/0、26 张、退出 0、stderr 空、字节与提交一致；全 1280×720、全 LFS；命名/命令/提交/映射齐；注入与测试源明示 |
| AC-W2-06-04 W1 回归与空年冒烟 | **PASS** | W1 223/0；W2-06 64/0（含 3 年/1080 日空年冒烟、helper、静态、运行时图例滚动）；未写用户存档 |
| AC-W2-06-05 全量回归与只读证据 | **PASS** | 全量 7 步全绿；W2-05 150/0、26 文件 0 违规、错误态 scroll=0、白名单未扩大、图例滚动白名单成立、夹具/用户目录不变量通过；非 headless 空 stderr |
| AC-W2-06-06 独立 QA | **PASS（本报告）** | 只读复核完成：未改仓库/未提交/未开始 W3；已复跑全量 headless 与 26 张非 headless 截图；逐项核对代码/红线/截图/性能/AC；最终 PASS 且无 P0/P1，P2 3 项明示非阻断并给出关闭建议 |
| AC-W2-06-07 W2 收口 | **待实施者收口（不判 FAIL）** | 现 `w2_verification.md` 为 S3 自验版；待本报告交付后由实施者落盘 `w2_qa.md`、转最终验证表、同步各层 README/CHANGELOG、提交并回填哈希、确认 status 干净与 diff --check |
| AC-W2-06-08 验收停点 | **待用户验收（不判 FAIL）** | 现状正确：未打 `n1-w2`、未合并 `main`、未推送、未开始 W3；仅用户明确验收 W2 后才由实施者创建 `n1-w2` 并回填记录 |

## 6. 问题清单（P0 / P1 / P2）

| 级别 | 编号 | 问题 | 证据 | 关闭建议 | 阻断? |
|---|---|---|---|---|---|
| P0 | — | 无 | — | — | — |
| P1 | — | 无 | — | — | — |
| P2 | P2-1 | AC-01/02“初始 1× 可见非地形 ≥220”与 D-W2-06-01“必须在 1280×720 GameShell 压测”在现有布局下不可同时满足；外壳实显 196，参考视口 236 | JSON `visibility_metrics`：`reference_w2_02` 1214×556→236、`active_gameshell_viewport` 1026×517→196；独立复算一致；`w2_perf.md` 已披露 | 最终验收汇报与 `w2_verification.md` 显著并列 236（参考口径）与 196（外壳实显），不以 `verdict.ok=true` 暗示外壳 ≥220；请用户验收时确认“≥220 绑定参考视口”口径；可选追加实测更大窗口参考点（需实测）或由需求方澄清 AC 措辞；禁止改夹具/缩窗口/隐藏图层/把 196 写成 220 | 否 |
| P2 | P2-2 | 26 终稿内存在两组预期重复哈希（3 张同初始画面；1 张与 S1 探索图同画面） | `shell_map == map_zoom1 == error_recovered == s1_gameshell_map_top`；`legend_scrolled == s1_gameshell_map_legend_scrolled`；README 已说明，复拍字节不变 | 保持 README 现有说明即可，无需改图；被问及时按“同状态/确定性重拍”解释 | 否 |
| P2 | P2-3 | 文档仍标“独立 QA 待执行/未生成 w2_qa.md”，AC-07 收口项未执行（复核时点） | 复核时 `evidence/README.md`、`w2_verification.md` AC-06/07 行；`w2_qa.md` 尚不存在 | 由实施者按 AC-07 收口（见上表），属流程待办非缺陷；主代理已在本报告落盘后处理 | 否 |

**非问题观察（备查）**：默认态图例末行被内部滚动视口裁切、滚动后标题滚出（标准滚动行为，滚动条可见、全部内容可达）；详情卡覆盖部分地图（W2-03 既有左浮层设计）；stress 密集标签属压测夹具本意；`w2_perf_stress.json`/`w2_perf.md` 记录 `perf_optimization_done=false`，未虚假宣称已做性能优化。

## 7. 最终结论

**PASS —— 无 P0、无 P1。**

- 独立复跑全量 headless：W1 223/0、W2-01 60/0、W2-02 99/0、W2-03 103/0、W2-04 102/0、W2-05 150/0、W2-06 64/0，全部退出码 0、总判定 PASS。
- 独立非 headless 复拍：59 通过 / 0 失败 / 26 张 1280×720，退出码 0、stderr 空、复拍后工作树 clean（字节与提交一致）。
- AC-01 性能数据与门槛、JSON 与 `w2_perf.md` 逐项一致；AC-02～05 证据充分；未改 W1 核心/夹具/W2-02 基线/v0.2 根工程/W2-05 守卫；未合并、未推送、未打 `n1-w2`、未开始 W3；LFS 与工作树干净。
- 唯一需要验收方知情的是 **P2-1**：≥220 只在 W2-02 参考视口（1214×556→236）成立；真实 GameShell 1280×720 的地图视口为 1026×517，实显 196。W2-06 的做法（真实外壳测性能、如实记录 196、不改夹具/窗口/图层）是正确口径取舍，列 P2 残余风险而非 P0/P1；须在最终验收汇报中显著并列披露并请用户确认该口径，不阻断 PASS。
- 后续：**AC-W2-06-07 由实施者收口**（落盘本报告、更新 `w2_verification.md` 与各层文档/哈希、提交）；**AC-W2-06-08 待用户验收**，验收通过后才创建 `n1-w2` 标签。

*报告结束。*
