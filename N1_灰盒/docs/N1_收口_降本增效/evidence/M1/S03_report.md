# S03 报告 · 真实投影三页（国势总览 / 粮仓 / 财政）

- 状态：**DONE**（S03 卡 DoD 全部实测通过；未 commit / 未 push / 未打标签 / 未切分支）
- 分支 / HEAD：`n1-lean` @ `2ccd672`（S01/S02 已提交），工作区 S03 改动未提交
- Godot：`D:\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe`（v4.7.2.stable）
- 工程：`N1_灰盒`；采集时间 2026-12-29 20:45–20:58（Asia/Shanghai）

## 1. 改动文件与行数

| 文件 | 类型 | 行数 | git diff（+/-） |
|---|---|---|---|
| `godot/scripts/readmodel/n1_ui_reader.gd` | 新增（纯函数只读投影，`static func unavailable(reason)` / `static func project(read_model_view) -> Dictionary`） | 624 | 新增文件 |
| `godot/scripts/ui/pages/overview_page.gd` | 修改（真实投影总览 + 未接回退） | 129 | +119 / -53 |
| `godot/scripts/ui/pages/granary_page.gd` | 修改（真实 W3 仓储投影 + 缺口字段位） | 92 | +82 / -24 |
| `godot/scripts/ui/pages/finance_page.gd` | 修改（真实 W4-01 赋役投影 + 缺口字段位） | 106 | +96 / -24 |
| `godot/scripts/ui/shell/game_shell.gd` | 修改（最薄注入：`N1SessionFactory.build_wired_default()` → 只读投影下发三页；`set_n1_session` / `refresh_n1_view` / `is_n1_ok` / `get_n1_error` / `get_n1_view` / `get_n1_session`；三页页首摘要改用 N1 投影状态） | 844（+124） | +124 / -0 |
| `tests/run_lean_m1_ui_tests.gd` | 新增（122 断言） | 389 | 新增文件 |
| `tests/capture_lean_m1.gd` | 新增（windowed 1280×720 截图，22 张；含 13 张 `PageScroll` 滚动补充图） | 129 | 新增文件 |
| `docs/N1_收口_降本增效/evidence/M1/S03/*.png` | 新增 22 张截图 | — | 新增 |
| `docs/N1_收口_降本增效/evidence/M1/S03_report.md` | 新增（本报告） | — | 新增 |

未改动：`core/n1_live_session.gd`、`core/n1_intent_gateway.gd`、`readmodel/n1_read_model.gd`、`readmodel/n1_session_factory.gd`、`w4/w4_min_session.gd`、`economy/*.gd`、`ai/*`、任何旧测试、任何 docs 索引/计划文档、`w2_view_provider.gd`、`main.tscn`、导航/壳层视觉/地图控件、默认启动入口。S04 的 `godot/scripts/ai/*`、`tests/run_lean_m1_year.gd`、`tests/_probe_s04*.gd` 未触碰。

### 注入边界（只读）

- `game_shell._ready()`：若尚未注入会话，调 `N1SessionFactory.build_wired_default()`；成功则 `session.read_model()` → `N1UiReader.project()` 生成**纯 JSON 字典**存 `_n1_view`；失败则 `N1UiReader.unavailable("N1 会话装配失败（factory）[code] message")`。
- 三页只经 `set_page_data(data, context)` 拿纯数据：`context.n1`（纯 JSON 字典）+ `context.status_strip`（W2 壳层夹具，仅总览展示并标注）。**页面不持有 session / W4 / W3 / RefCounted 规则对象**，无 `submit()`、无 `set_n1_session()`、无 `refresh_n1_view()`。
- `game_shell` 公开 `set_n1_session(session, error_message)` 供测试/宿主注入或置未接；`refresh_n1_view()` 只重读 `read_model()` 并重设页面数据，不推进时钟、不写规则。

## 2. 字段映射表（显示项 ← 读取路径 ← 真实规则源字段）

### 2.1 国势总览（overview）

| 显示项 | 读取路径（页面 ← helper ← ReadModel） | 真实规则源字段 |
|---|---|---|
| 日期 / 季 / 已过日数 | `n1.clock.date_label` / `season_text` / `days_elapsed` ← `N1ReadModel.clock.{year,month,day,days_elapsed}` | `N1LiveSession.clock()`（year/month/day/days_elapsed），季节由 month 派生（页面标注） |
| 国别 / 种子 | `n1.meta.nation_id` / `n1.meta.seed` ← `N1ReadModel.meta` | 装配器默认 `QIN` / `seed=42` |
| 数据来源 / 规则版本 | `meta.source` / `fixture` / `read_only` / `rule_versions` ← `N1ReadModel.meta` | `real_rules` / `false` / `true` / `{w4_schema:1,w5:0,w6:0,w7:0}` |
| 国库现金 | `headline.metrics[treasury_cash_qian]` ← `N1ReadModel.headline.treasury_cash_qian` | `fiscal_view().treasury_cash_qian`（W4-01 财政） |
| 国库粮（headline 字段） | `headline.metrics[treasury_grain_total]` ← `N1ReadModel.headline.treasury_grain_total` | `fiscal_view().treasury_grain_he`（W4-01 口径 = 0 he） |
| 国库粮（仓储实际） | `headline.metrics[granary_stock]` ← `N1ReadModel.granary.total_stock` | `granary_read_view().total_stock`（W3 仓储账本） |
| 民间现金合计 | `headline.metrics[private_cash_total]` ← `N1ReadModel.headline.private_cash_qian_total` | `fiscal_view().private_cash_qian_by_region` 汇总之和（W4-01），另在财政页逐区列出 |
| 欠税 | `headline.metrics[tax_arrears]` ← `N1ReadModel.headline.tax_arrears_qian_asof` | `fiscal_view().tax_arrears_cash`（W4-01） |
| 田租率 / 口赋 / 户赋 / 征收成本 | `fiscal_summary` ← `finance.fiscal.policy.{land_rent_bp, poll_per_adult_qian, household_qian, collection_cost_bp}` | W4-01 赋役政策参数（初始 1000bp=10.0%、1 钱、5 钱、200bp=2.0%） |
| 当月赋税评定 | `fiscal_summary` ← `finance.fiscal.monthly_poll[*].{base_due_qian, collectible_due_qian, gross_paid_qian, net_treasury_qian, fee_qian, unpaid_qian}`（页面汇总逐区相加，标注「页面汇总（非规则字段）」） | W4-01 `monthly_poll`（每月 15 日评定；在此之前为空字典 → 显示未提供） |
| 账本条数 / 田租结算条数 | `fiscal_summary` ← `finance.fiscal.ledger_count` / `rent_settled_count` | W4-01 账本计数 |
| 年初至今应征 / 实收 | `fiscal_summary` ← `headline.tax_due_qian_ytd` / `tax_collected_qian_ytd` | 当前为 `null` → 显示「未提供（null）」，不伪造 0 |
| 民心 / 支持 | `unavailable[]` ← `officials/destiny/ai` = `{available:false, not_available_reason}` | 规则层未接（S02 未接官员模块等）→ 显示「未接 / 不可用 + 原因」 |
| 最近要闻 / 账本窗口 | `recent` ← `timeline`（receipts 投影，有则优先，最多 5 条）；为空时 `finance.fiscal.last_ledger_entries` 最近 5 条（标注非治理回执） | 治理回执 `timeline`；W4-01 账本（初始 `#1 corvee_lock_year` 徭役年初锁定） |

### 2.2 粮仓 / 田亩（granary）

| 显示项 | 读取路径 | 真实规则源字段 |
|---|---|---|
| 总库存 | `granary.summary` ← `N1ReadModel.granary.total_stock` | `granary_read_view().total_stock`（W3） |
| 总仓容（页面汇总） | `granary.summary` ← Σ `granary.regions[*].capacity` | `granary_read_view().regions[].capacity`（逐区相加，标注「页面汇总（非规则字段）」） |
| 库存 / 仓容（页面派生） | `granary.summary` ← `total_stock ÷ Σ capacity` | 页面派生比率（标注非规则字段） |
| 区域数 | `granary.summary` ← `granary.regions` 长度 | W3 仅返回有仓储状态的区（当前岐西、渭北 2 区） |
| 本年损耗合计（页面汇总） | `granary.summary` ← Σ `regions[*].loss_ytd` | W3 `loss_ytd`（当前 0 he） |
| 本年库存净变动 | `granary.summary` ← `regions[*].stock_change_ytd` | 当前为 `null` → 显示「未提供（null）」，不推算 |
| 库存与分区合计核对 | `granary.summary` ← `total_stock` vs Σ `regions[*].stock` | 页面核对（非规则字段），标注一致/不一致 |
| 分区：库存 / 仓容 / 分账结存（一般/种子/赈济/军粮）/ 本年损耗 / 本年净变动 / 结余 | `granary.regions[]` ← `N1ReadModel.granary.regions[*].{stock,capacity,accounts.general,accounts.seed,accounts.relief,accounts.military,loss_ytd,stock_change_ytd}` | W3 `granary_read_view().regions[]`（初始岐西 120000/种子 60000/一般 59100、渭北 110000/一般 49100 等） |
| 本年变动摘要：产出入库 / 口粮支出 / 种子支出 / 军粮支出 / 赈济支出 / 结余说明 | `granary.flows` 字段位 | **W3 只读视图未提供流水字段** → 标「未提供（字段位保留）」，不凭空计算；结余以库存合计（真实 `total_stock`）呈现 |
| 人口 / 户数（仓廒口径） | `granary.people` ← `N1ReadModel.granary`（当前无此字段）→ 未提供 | 页面注明「W3 读视图未给，区域人口/劳力见财政页 `corvee_adult_males_year_start` 与 `people_per_household` 政策参数」 |
| 人均口粮 / 消费摘要 / 田亩 / 地力 | `granary.people` / `granary.gaps` 字段位 | 未提供（W3 读视图 / W4-01 范围外），保留字段位并标注原因 |

### 2.3 财政（finance）

| 显示项 | 读取路径 | 真实规则源字段 |
|---|---|---|
| 政策参数 9 项（田租率、口赋、户赋、征收成本、徭役每年每成年男、徭役月上限、每户人口、忙月、可役月） | `finance.policy` ← `finance.fiscal.policy.*` | W4-01 政策（初始 1000 bp=10.0%、1 钱/成年男、5 钱/户、200 bp=2.0%、30 日、4 日、5 人、[3..9]、[1,2,10,11,12]） |
| 国库现金 / 国库粮 | `finance.treasury` ← `finance.fiscal.{treasury_cash_qian, treasury_grain_he}` | W4-01 财政 |
| 民间现金分地区 | `finance.treasury` ← `finance.fiscal.private_cash_qian_by_region.<region>` | W4-01（初始岐西 100000 钱、渭北 100000 钱） |
| 现金费用沉没 / 外部部门现金 / 欠税 | `finance.treasury` ← `finance.fiscal.{cash_fee_sink_qian, external_sector_cash_qian, tax_arrears_cash}` | W4-01 |
| 徭役年初锁定（分地区） | `finance.treasury` ← `finance.fiscal.corvee_adult_males_year_start.<region>` | W4-01（初始岐西 1030 人、渭北 804 人） |
| 徭役使用 / 民生压力（distress）/ 评定月份 | `finance.treasury` ← `finance.fiscal.{corvee_usage, distress, current_month}` | W4-01（`corvee_usage` 为空 → 显示未记录） |
| 年初至今应征 / 实收 | `finance.ytd` 字段位 ← `headline.tax_due_qian_ytd` / `tax_collected_qian_ytd` | 当前 `null` → 未提供（null）；支出字段位保留（范围外） |
| 分地区当月赋役明细 13 字段（应征/可征/实收/入库/征收成本/欠项/减免/缓缴等 + assessed_at_clock） | `finance.regions` ← `finance.fiscal.monthly_poll.<region>.*` | W4-01 `monthly_poll` 分地区行（15 日评定后出现：岐西 应征 7197 钱/实收 7197/入库 7053/成本 144；渭北 实收 5646/入库 5533；`waived_qian`/`deferred_qian` 真实字段路径可见） |
| 本期合计（页面汇总 8 行） | `finance.totals` ← 逐区相加（标注「页面汇总（非规则字段）」） | 16 天后：应征合计 12843 钱、入库合计 12586、成本合计 257；月初 `monthly_poll` 为空时标 0 行说明，不伪造 |
| 最近账本条目（≤6 条，倒序） | `finance.ledger` ← `finance.fiscal.last_ledger_entries` | W4-01 账本（#1 `corvee_lock_year`；16 天后 #17 `monthly_poll_collect` 等；年末含次年 `corvee_lock_year`） |
| 减免 / 缓缴窗口计数 | `finance.waivers` ← 统计 `last_ledger_entries` 中 `tax_waiver_apply` / `tax_defer_apply` 条数 | W4-01 账本；**减免/缓缴逐笔流水明细字段未提供（W4-01 范围外）**，只给窗口计数并说明 |
| W4-01 报表 | `finance.report` ← `finance.w4_report` | `finance.w4_report.{step=W4-01, tables_hash, ...}` |

## 3. 缺字段 / 未实现清单（诚实列缺口）

1. **总览 民心 / 支持**：`officials/destiny/ai` 均 `available:false`（`not_available_reason`：S02 未接官员模块）→ 显示「未接 / 不可用 + 原因」。
2. **总览 本期收入/支出累计**：`headline.tax_due_qian_ytd`、`tax_collected_qian_ytd` 为 `null`（S08 范围）；支出/预算/拨款字段位保留并标「未提供（字段位保留）」。
3. **粮仓 本年变动流水**（产出入库 / 口粮 / 种子 / 军粮 / 赈济支出）：W3 `granary_read_view()` 仅输出当前 `total_stock` 与分区 `stock/capacity/accounts.{general,seed,relief,military}/loss_ytd/stock_change_ytd`，无变动物流水 → 字段位保留，不凭空算。
4. **粮仓 本年库存净变动**：`regions[*].stock_change_ytd` 当前为 `null` → 显示未提供，不推算。
5. **粮仓 人均口粮 / 消费摘要 / 田亩 / 地力 / 人口**：读视图无字段 → 未提供（人口/劳力读财政页真实 `corvee_adult_males_year_start` 与政策参数 `people_per_household`）。
6. **财政 减免/缓缴逐笔明细**：仅有 `last_ledger_entries` 的 `tax_waiver_apply` / `tax_defer_apply` 窗口计数与当月行 `waived_qian`/`deferred_qian` 字段；逐笔流水字段 W4-01 未提供。
7. **财政 年初至今累计 / 支出 / 预算 / 补贴**：headline `null` 或 W4-01 范围外 → 字段位保留。
8. **壳层顶栏 / 状态栏仍是 W2 夹具占位**（秦（占位）/ 公元前 770 年·春（占位）/ 占位夹具 fixture=true）：S03 卡要求不改壳层视觉与导航、保留 W2 旧测试兼容，故未改；三页页首已改为真实投影摘要，总览正文明确标注「顶栏与侧栏保留 W2 壳层占位，不是真实读数」。**需主控协调**是否后续把顶栏/状态栏接到 N1 投影（会涉及 W2-04 旧测试对顶栏夹具文本的断言）。

## 4. 测试与回归结果（全部实测，记录退出码）

新测试命令：

```
& $godot --headless --path "D:\AI做游戏\春秋战略游戏\N1_灰盒" --script res://tests/run_lean_m1_ui_tests.gd
→ LEAN-M1-UI RESULT passed=122 failed=0 total=122 elapsed_ms=12656  EXIT=0
```

覆盖（122 断言）：3 页存在/实例化/非空；无治理控件；无 `submit()`/`set_n1_session()`；`shell_context.n1` 纯 JSON；初始真实值（总览现金 200000 钱、仓储 230000 he、民间 800000 钱、欠税 0 钱、真实来源 real_rules；粮仓 230000/120000/110000/种子 60000/一般 59100/49100；财政政策 1000bp=10.0%、1 钱、5 钱、200bp=2.0%、现金 200000 钱、分地区 100000×2、徭役 1030/804 人）；未评定月初 `monthly_poll` 为空显示未提供；三页页首摘要已换成真实投影说明；未注入 / factory 失败原因 / 坏对象（无 `read_model()`）/ 恢复注入；`run_days(16)`（-770-01-17）后月内评定：现金 212586 钱、应征合计 12843、入库 12586、成本 257、岐西 7197/7197/7053/144、渭北 5646/5533、`waived_qian`/`deferred_qian` 路径、账本 #17、与独立 session 核对一致；渲染幂等（重复 `show_page`/`refresh` 前后 `session.snapshot()` 逐字一致、receipts 0/0、`next_receipt_no` 0/0、时钟不变）；`run_days(344)` 累计 360 天（-769-01-01）：现金 351032 钱、粮仓 118550 he、民间 645884 钱、欠税 0 钱、岐西库存 59275 he、`distress`/`corvee_usage` 字段、年末渲染幂等。

回归（全部 exit=0）：

| 测试 | 结果 | 退出码 |
|---|---|---|
| `run_lean_smoke.gd` | passed=26 failed=0 total=26 | 0 |
| `run_n1_contract_tests.gd` | passed=89 failed=0 total=89 | 0 |
| `run_w2_01_tests.gd` | 60 通过，0 失败 | 0 |
| `run_w2_02_tests.gd` | 99 通过，0 失败 | 0 |
| `run_w2_03_tests.gd` | 103 通过，0 失败 | 0 |
| `run_w2_04_tests.gd` | 102 通过，0 失败 | 0 |
| `run_w2_05_tests.gd` | 150 通过，0 失败 | 0 |
| `run_w2_06_tests.gd` | 64 通过，0 失败 | 0 |
| `run_w4_01_tests.gd` | passed=621 failed=0 total=621 | 0 |
| `run_w1_tests.gd` | 223 通过，0 失败 | 0 |

旧 UI 测试（w2_01..06）均不受影响（`w2_view_provider.gd`、夹具未改；旧测试对 overview 页源码的静态字符串断言仍保留，三页页首摘要改为由 shell 注入的 N1 投影状态决定）。S04 的 `run_lean_m1_year.gd` 属于并行子代理，未运行/未改。

## 5. 只读扫描结果

对 `godot/scripts/readmodel/n1_ui_reader.gd` + 三页 `overview_page.gd` / `granary_page.gd` / `finance_page.gd` 做源码静态扫描（模式：`submit\(|w4_request\(|apply_effect\(|record_decision\(|\.run_days\(|N1LiveSession|W4Session|RulesCore|W4MinSession|W4Bridge|FileAccess|DirAccess|HTTPRequest|HTTPClient|user://|LineEdit|SpinBox|Button|TextEdit|OptionButton|w2_demo`）：**HITS=0**。页面无治理输入控件、无写规则 API、无会话对象、无文件/网络访问、不读 W2 夹具假值。

## 6. 截图（windowed 1280×720，真实 session，未编辑图片，共 22 张）

命令：

```
& $godot --path "D:\AI做游戏\春秋战略游戏\N1_灰盒" --resolution 1280x720 --script res://tests/capture_lean_m1.gd
→ EXIT=0（SHELL n1_ok=true page=map；每张 SHOT ... size=1280x720 err=0）
```

时点：初始 -770-01-01 → `run_days(16)` → -770-01-17（月内评定后）→ `run_days(344)` 累计 360 天 → -769-01-01（年结后）；每步 `refresh_n1_view()` 重读 `N1ReadModel`。

滚动截图（第二轮补充，无侵入）：只在已存在页面里 `find_child("PageScroll", true, false)` 后设置 `ScrollContainer.scroll_vertical` 定位到已命名卡片（`FinanceTreasury` / `FinanceRegion_qin_qixi` / `FinanceTotals` / `FinanceLedger` / `FinancePollEmpty` / `GranaryRegion_qin_qixi` / `GranaryPeople`），等 4 帧再抓图；不改页面/壳层代码与数据。每张截图打印 `SHOT_PAGE <名> ... target=<卡片名> scroll=<实际偏移>/<最大偏移>` 与 `SCROLL target=... want=... applied=... actual=... max=... page=...`；首屏图在抓图前把 `scroll_vertical` 归零。

| 文件（`evidence/M1/S03/`） | 页面 | 时点 | 滚动目标 / 偏移 | 大小 | 说明 |
|---|---|---|---|---|---|
| `s03_overview_initial_-770-01-01.png` | 总览 | 初始 | 首屏 top/0 | 235590 B | 200000 钱 / 230000 he / 日期 -770-01-01 |
| `s03_granary_initial_-770-01-01.png` | 粮仓 | 初始 | 首屏 top/0 | 262990 B | 总库存 230000 he、仓容 230000 |
| `s03_granary_initial_-770-01-01_regions.png` | 粮仓 | 初始 | `GranaryRegion_qin_qixi` 605/1819 | 290817 B | 岐西 120000、渭北 110000，分账种子 60000、一般 59100/49100、赈济 600、军粮 300 |
| `s03_finance_initial_-770-01-01.png` | 财政 | 初始 | 首屏 top/0 | 287851 B | 政策参数（1000bp/1 钱/5 钱/200bp） |
| `s03_finance_initial_-770-01-01_treasury.png` | 财政 | 初始 | `FinanceTreasury` 565/1860 | 293360 B | **国库现金 200000 钱**、费用沉没 0、民间现金分地区 8×100000、徭役锁定 1030/804、年初至今未提供 |
| `s03_overview_-770-01-17_after_poll.png` | 总览 | 16 天后 | 首屏 top/0 | 236353 B | 日期 1 月 17 日、**现金 212586 钱**、当月评定汇总 12843/12586/257 |
| `s03_granary_-770-01-17_after_poll.png` | 粮仓 | 16 天后 | 首屏 top/0 | 262990 B | 当期库存未变，与初始图字节一致 |
| `s03_granary_-770-01-17_after_poll_regions.png` | 粮仓 | 16 天后 | `GranaryRegion_qin_qixi` 605/1819 | 290817 B | **当期库存未变**：与 initial 的 regions 图字节相同（sha256 `3bd80da2…`），两日数值一致 |
| `s03_granary_-770-01-17_after_poll_people.png` | 粮仓 | 16 天后 | `GranaryPeople` 1819/1819（滚到底） | 298924 B | 月内评定后出现真实人口：当月户数 1036/814、成年男 2017/1576；人均口粮/田亩为未提供字段位 |
| `s03_finance_-770-01-17_after_poll.png` | 财政 | 16 天后 | 首屏 top/0 | 287828 B | 政策参数首屏 |
| `s03_finance_-770-01-17_after_poll_treasury.png` | 财政 | 16 天后 | `FinanceTreasury` 565/4005 | 296459 B | **现金 212586 钱**、费用沉没 257、民间分地区 岐西 92803 / 渭北 94354、徭役锁定 1030/804 |
| `s03_finance_-770-01-17_after_poll_region_qin_qixi.png` | 财政 | 16 天后 | `FinanceRegion_qin_qixi` 1270/4005 | 264392 B | 岐西户数 1036、成年男 2017、减免率 0 bp、**应征 7197、实收 7197、入库 7053**、减免/缓缴 0 |
| `s03_finance_-770-01-17_after_poll_totals.png` | 财政 | 16 天后 | `FinanceTotals` 2925/4005 | 299080 B | **应征合计 12843、实收 12843、入库 12586、征收成本 257**，欠项/减免/缓缴合计 0；账本 #17 `monthly_poll_collect` 渭北 |
| `s03_finance_-770-01-17_after_poll_ledger.png` | 财政 | 16 天后 | `FinanceLedger` 3360/4005 | 300262 B | 最近 6 条：#17 渭北、#16 岐西、#15 临淄、#14 海滨、#13 晋北原、#12 汾（01-15 征收账本条目）+ 减免/缓缴窗口计数（0 笔） |
| `s03_overview_-769-01-01_year_end.png` | 总览 | 年结后 | 首屏 top/0 | 236891 B | 日期 -769-01-01、**现金 351032 钱**、粮仓 118550 he、民间 645884 钱 |
| `s03_granary_-769-01-01_year_end.png` | 粮仓 | 年结后 | 首屏 top/0 | 263286 B | 总库存 118550 he |
| `s03_granary_-769-01-01_year_end_regions.png` | 粮仓 | 年结后 | `GranaryRegion_qin_qixi` 605/1819 | 291901 B | **岐西库存 59275（占用 49.4%、种子 58980）、渭北 59275（53.9%、种子 58980）** |
| `s03_finance_-769-01-01_year_end.png` | 财政 | 年结后 | 首屏 top/0 | 287855 B | 政策参数首屏 |
| `s03_finance_-769-01-01_year_end_treasury.png` | 财政 | 年结后 | `FinanceTreasury` 565/2135 | 295899 B | **现金 351032 钱**、费用沉没 3084、民间分地区 岐西 13636 / 渭北 32248、徭役锁定 1085/848 |
| `s03_finance_-769-01-01_year_end_poll_empty.png` | 财政 | 年结后 | `FinancePollEmpty` 1270/2135 | 273977 B | 新年度月初 `monthly_poll` 为空 → 显示未提供（current_month=-769/01） |
| `s03_finance_-769-01-01_year_end_totals.png` | 财政 | 年结后 | `FinanceTotals` 1395/2135 | 280417 B | 当月未评定合计未提供 + 账本 #194 `corvee_lock_year`（-769-01-01） |
| `s03_finance_-769-01-01_year_end_ledger.png` | 财政 | 年结后 | `FinanceLedger` 1545/2135 | 298366 B | **#194 corvee_lock_year（-769-01-01）**、#193 `monthly_poll_collect` 渭北（-770-12-15）、#192 岐西、#191 临淄、#190 海滨、#189 晋北原 |

抽查（read_image，共 13 张）：财政 treasury 三张（200000 → 212586 → 351032 钱 肉眼可比，费用沉没 0 → 257 → 3084）、财政 after_poll 的 region_qin_qixi / totals / ledger、财政 year_end 的 poll_empty / totals / ledger、粮仓 initial_regions / after_poll_regions / year_end_regions / after_poll_people：上述 13 张全部 1280×720、非空、内容与真实字段一致，页首摘要为真实投影说明（年结总览图在前一轮抽查中已看过）。

**粮仓两日一致说明**：initial（-770-01-01）与 after_poll（-770-01-17）的当期库存未变（岐西 120000 he、渭北 110000 he，合计 230000 he），两张 regions 图字节相同（290817 B，sha256 `3bd80da2…`）；两日差异体现在 `GranaryPeople` 卡片（月内评定后才出现的当月户数/成年男：1036/814 户、2017/1576 人）。

## 7. 限制与需主控协调项

1. 壳层顶栏/状态栏仍走 W2 夹具占位（见 §3.8）；三页正文/页首已是真实投影并明确区分。如需顶栏接真实时钟/现金，需同步调整 W2-04 旧测试对顶栏夹具文本的断言，属主控决策。
2. 财政页/总览/粮仓的「来源字段」字符串按 `N1ReadModel.xxx` 或 `finance.fiscal.*` / `finance.w4_report` 标注（前者带前缀，后者不带）；测试按实际字符串断言。
3. factory 真实失败在本环境不易触发（工厂始终 ok），失败分支通过 `set_n1_session(null, "N1 会话装配失败（factory）[TEST_FACTORY_FAIL] …")`、坏对象（无 `read_model()`）与源码路径覆盖；未改 S02 文件。
4. `monthly_poll` 仅在每月 15 日评定后非空：月初显示「未提供（monthly_poll 为空：当日未到或未做每月 15 日评定）」，不伪造 0；15 日后 8 个区行（6 区 0 值行）也如实列出。
5. 粮仓/总览的「页面汇总（非规则字段）」比率与合计在页面标签中逐项标注，规则字段与页面派生值不混淆。
