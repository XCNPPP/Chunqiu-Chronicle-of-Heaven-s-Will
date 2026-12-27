# W3-01 · 人口与劳力：实测证据摘要

> 本文件只摘要已实际运行落盘的数据；原始值、逐 cohort 行与完整快照哈希以 [`w3_01_initial_population_labor.json`](w3_01_initial_population_labor.json)、[`w3_01_test_output.txt`](w3_01_test_output.txt)、[`w3_01_regression_summary.txt`](w3_01_regression_summary.txt) 为准。运行环境：Godot 4.7.2 stable，Windows headless（`--headless --path N1_灰盒 --script res://tests/...`）。

## 1. 复现命令与表哈希

- 证据采集：`Godot...console.exe --headless --path N1_灰盒 --script res://tests/capture_w3_01_evidence.gd`，退出码 0，输出 `EVIDENCE_OK`，生成/覆盖证据 JSON（不写存档）。
- 自测（第七轮独立复核实跑，同一结果）：`... --script res://tests/run_w3_01_tests.gd`，退出码 0，`W3-01 TESTS passed=352 failed=0`（包含真实 65536 条历史容量边界）；首轮到第六轮 QA 修复的回归均已并入，详见 [`w3_qa.md`](w3_qa.md)（前六轮 FAIL 问题均已修，第七轮 PASS 无 P0/P1/P2）。
- W3 数据表规范哈希（SHA-256，含两个 W3 表，新增 `household_transfer_rules` 后重新计算）：`30116b82c0a31bcbc6f6d15a869dd4c93d95987ff653464625140614e55dd159`；每国会话的 `table_hash` 与之相等。
- 四国全表为 8 个地区、38486 口；**每个 EconomySession 只激活本国 2 个地区**，其余国家的地区只存在于静态数据表中，不在会话状态里。

## 2. 四国会话初值（seed=42，公元前 770 年 1 月 1 日）

| 国 | 激活地区与人口 | 本国总人口 | 会话 W1 快照 | 异国 preview |
|---|---|---|---|---|
| QIN | 岐西 5403（regular 5178 / hidden 180 / refugee 45，8 cohort）；渭北 4245（4067 / 140 / 38，8 cohort） | 9648 | v1 九键 | `CROSS_NATION_FORBIDDEN` |
| JIN | 汾浍 5775（5520 / 200 / 55，8 cohort）；晋北原 4556（4358 / 150 / 48，8 cohort） | 10331 | v1 九键 | `CROSS_NATION_FORBIDDEN` |
| QI | 海滨 4093（3931 / 120 / 42，8 cohort）；临淄 5338（5130 / 170 / 38，8 cohort） | 9431 | v1 九键 | `CROSS_NATION_FORBIDDEN` |
| CHU | 江汉 5310（5065 / 180 / 65，8 cohort）；云梦 3766（3576 / 130 / 60，8 cohort） | 9076 | v1 九键 | `CROSS_NATION_FORBIDDEN` |

## 3. 初始月劳力账（每个地区均满足 `available = allocated总 + remaining`）

| 地区 | raw_days | available_days | domestic 预留 | remaining_days | 五项非农占位（仅备忘，不入可用/分配守恒式） |
|---|---:|---:|---:|---:|---|
| qin_qixi | 53406 | 48065 | 4806 | 43259 | crafts 160 / merchants 65 / shi 28 / officials 48 / military 130 |
| qin_weibei | 42098 | 37888 | 3788 | 34100 | 同上 |
| jin_fenghui | 55962 | 50365 | 5036 | 45329 | crafts 150 / merchants 75 / shi 32 / officials 52 / military 140 |
| jin_jinbeiyuan | 44668 | 40201 | 4020 | 36181 | 同上 |
| qi_haibin | 40358 | 36322 | 3632 | 32690 | crafts 230 / merchants 130 / shi 44 / officials 62 / military 105 |
| qi_linzi | 49140 | 44226 | 4422 | 39804 | 同上 |
| chu_jianghan | 51869 | 46682 | 4668 | 42014 | crafts 180 / merchants 90 / shi 34 / officials 48 / military 120 |
| chu_yunmeng | 37085 | 33376 | 3337 | 30039 | 同上 |

说明：`available_days = raw_days × season_bp`（整数向下取整），`domestic = available × domestic_bp`；五项非农占位不参与 `available = Σallocated + remaining`。数据以表哈希锚定，不把灰盒数字冒充史实。

## 4. 行为证据（JSON 的 `behavior_evidence`）

### 4.1 固定种子三年连续运行（QIN，seed=42，每年 360 日）

| 年末推进 | 时钟 | 活跃国人口 | 账本条数 | 年末快照 SHA-256（前 12 位） |
|---|---|---:|---:|---|
| 第 1 年 | 公元前 769 年 1 月 1 日 | 9811 | 1285 | `bf1de046524e` |
| 第 2 年 | 公元前 768 年 1 月 1 日 | 9940 | 2657 | `64e92c620479` |
| 第 3 年 | 公元前 767 年 1 月 1 日 | 10010 | 4133 | `be4369f90259` |

- 同种子两次独立运行的各年快照哈希逐项相同（`same_seed_repeat_identical_yearly_hashes=true`）。
- `ledger_fact_counts` 显示每年出生/死亡/年龄移动事实可追（年末出生与死亡先于新生/老化，详细计数见 JSON）。年末快照后 1 月 1 日工日账已按新人口重算（如 qin_qixi 第 2 年 raw=55773、available=50195、remaining=45176）。

### 4.2 合法短缺不失败

- 请求：`qin_qixi` 申请 `water_corvee` 50000 工日（priority 2）。
- 结果：`ok=true`，分配 `43259`，缺口 `6741`，之后 `remaining_days=0`；状态与账本均写入，原因是可用工日不足而非非法请求。

### 4.3 非法请求整笔回滚

- 经 `EconomySession.economy_request`：同一请求前项合法（farm_core 100）、后项优先级非法（farm_core priority 2）→ `ok=false`，`code=INVALID_PRIORITY`，提交前后完整快照逐字节一致；下一笔合法请求拿到 `request_id=1`（没有跳号/半写）。
- 直接调 `EconomyCore.request_labor_allocation`：同样拒绝，核心快照未变，`next_request_id=1`、`next_fact_id=1`。

### 4.4 损坏快照与克隆隔离

- 伪造 `qin_qixi.labor_month.raw_days=63406` 并同步改 available/domestic/remaining 与 `labor_raw_basis`：`EconomySession.from_snapshot` 拒绝，错误包含“逆推出的月初人口 raw=53406”（按同月人口事实逆推月初人口并重算整月账，不再只判断“有无事实”）；原会话逐字节未变。迁移/隐附同月账本下伪造 raw=106812 亦被拒（见 [`w3_qa.md`](w3_qa.md)）。
- 次轮新增：恢复绑定 W1 真实时钟——`EconomySession.from_snapshot()` 将 `rules.clock_snapshot()` 的 year/month/day 传给 `EconomyCore.from_snapshot(snapshot, tables, expected_year, expected_month, expected_day=1)`；每地区 `labor_month` 必须是当前月，唯一例外为 1 日且缓存是紧邻上月。仅把月改为 7 被拒；真实迁移后渭北缓存改为 2 月被拒；岁末后紧邻上月缓存 1 日允许、2 日拒绝。
- 次轮新增：地块/资产按用途和类别归属校验——`PLOT_KIND_BY_USE`（farm→plot、pasture_herding→pasture）与 `ASSET_KIND_BY_USE`（pasture_herding→pasture、water→water）；空表拒绝非空 id，跨地区/不存在 id 给 `CROSS_NATION_FORBIDDEN`，类别或字段不适用给 `ASSET_TYPE_MISMATCH`。合法 pasture 可分别以 `plot_id`（放牧地块）与 `asset_id`（牧业资产）双角色出现；仓廪资产不适用于 W3-01 工日申请。
- 第三轮新增：账本 `labor_allocation` 与 `state.labor_month.demands` 逐字段对账（demand 永久保存 `date`）；仅改账本 `days_allocated+shortfall`（单条仍自洽）、`priority`/`demander`/`plot_id`/`use`/`asset_id`/日期，或缺失/重复/多余事实、`request_id` 重复、`next_request_id` 不连续均被 `EconomySession.from_snapshot()` 与核心 `from_snapshot()` 拒绝；原会话与原输入快照不变。
- 第四轮新增（已修）：① 事实日期绑定 W1 真实日——demand/ledger 两侧 `date` 必须对应同一真实提交日期，串行日值 `year*372 + month*31 + day` **不得晚于** `rules.clock_snapshot()` 的当前日；初始日双侧改 30 日、推进 10 日后双侧改 11/30 日均被 Session 与直接核心拒绝；② 月结时把当期 `demands` 原样封入 `region.labor_archive`，`_validate_labor_archive` / `_validate_labor_ledger_consistency` 对所有历史 `labor_allocation` 逐字段对账（结账月旧事实改 50/50、替换 123456/0、伪造追加并同步游标、仅改/清空 archive 均拒）；③ 持久化 `demands` 按 `priority→plot_id→asset_id→request_id` 全局固定排序，`from_snapshot` 重验顺序，同月两条对调被拒。边界：对账验证快照内部一致与固定顺序，安全边界是**输入完整性**；没有密码学签名，不能防御同时重写 state+ledger+archive+游标的攻击者。
- `clone()` 成功；在 clone 上申请 10 工日不改变原会话；再在原会话申请 20 工日后，先前 clone 的完整快照逐字节不变。

### 4.5 测试覆盖摘要

`run_w3_01_tests.gd` 的 352 条断言覆盖（详见测试输出；含 QA 六轮新增的 97 条回归：首轮 31、次轮 18、第三轮 15、第四轮 12、第五轮 12、第六轮 9）：

- 数据表/schema/跨表校验：7 类 cohort×状态、61 桶、负数/越界/缺字段拒绝、四国 2 地区、表哈希与顺序稳定。
- 人口迁移/隐附：同国两地区迁移成功、超人口/异国/同地区拒绝、隐户不入劳力、隐附方向/余量/回滚。
- 工日：最低年龄 0–12 不计劳、13/14/15 折减、16–59 满额、60+ 折减、月份季节 bp、需求校验、优先级与同优先级按固定顺序比例分配及余数 +1、合法短缺、不可申请 use/domestic 拒绝。
- 岁末：15→16、59→60、60+ 累计、出生性别余数、死亡余数与跨年龄迁移、无人口桶清除余数、年末幂等、劳力账跨年刷新。
- 快照/回滚/隔离：W1 九键 v1 未混入经济、W3 两半包装字段精确、坏 half/非法类型/负数/伪造 raw_days/伪造 allocated 均拒绝、直接核心入口原子性、会话 `run_day`/`run_days` 失败回滚与 36000 天上限、克隆隔离。
- 首轮 QA 修复回归：P0 同月迁移/隐附账本掩盖伪造 raw 被拒；P1 隐附 return 户数守恒、向空目标部分迁移按表划户（源至少留 1 户）、整户迁入已有目标户数合并、资产归属与空表拒绝（仅 `empty_destination_households=1`、`min_source_households_remaining=1`、`transfer_all_when_source_empty=true` 三项表定规则）；P2 schema 合法极值 10 亿人 × 61 桶（raw=30,000,000,000）可快照往返、25 项大需求防 int64 溢出且总和守恒、岁末 360 日后合法快照可恢复。
- 次轮 QA 修复回归：P0 `labor_month` 绑定 W1 时钟（改月 7、迁移后渭北改 2 月、非 1 日紧邻上月均拒；1 日紧邻上月允许）；P1 用途/类别归属矩阵（牧场双角色合法；倉廪/水利/牧场/田地交叉误用分别 `ASSET_TYPE_MISMATCH`；跨区/不存在/空表 `CROSS_NATION_FORBIDDEN`；快照 ledger/demands 同校验；loader 拒绝跨类别重复 id）；P2 20..59 各 1e9 合法表岁末后可快照往返（逆推中间上限 `MAX_REVERSE_BUCKET=2_000_000_000`，终验仍 ≤1e9）。
- 第三轮 QA 修复回归（15 条）：合法双需求快照可恢复；仅改账本 `days_allocated+shortfall`（单条自洽）被拒；仅改 `priority`/`demander`/`plot_id`/`use`/`asset_id` 被拒；改事实或 demand 的 `date` 被拒；`request_id` 重复、缺失对应事实、重复事实、当前账期多余事实、`next_request_id` 虚增均被拒；原会话与输入快照逐字节不变。
- 第四轮 QA 修复回归（12 条，对应测试输出第 331–342 行）：双侧改 day=30 未来日被 Session 拒；直接内核同样拒绝；日期边界 day=2 在真实 day2 接受、day1 拒绝；真实推进至 1 月 10 日后申请并双侧改到 day 11/30 被拒；1 月申请后推进 31 日至 2 月时 `demands=[]`、`labor_archive` 保留 1 条；合法结转快照可恢复且往返一致；旧历史事实改 50/50、替换 123456/0/123456、仅改归档 demand、清空 archive、伪造追加并同步两游标均被拒；同月两条合法 demands 对调被固定排序重验拒绝；原会话与原输入快照逐字节未变。
- 第五轮 QA 修复回归（12 条，对应测试输出第 347–358 行）：`labor_archive` 同月历史顺序 `[3,1,2]` 被固定顺序校验拒绝；真实 256 批×256=65536 条需求写入全成功；第 257 批（合计 65792）在写入前被拒 `LABOR_HISTORY_LIMIT`，快照/游标/账本逐字节不变，当月恰 65536 条且 `next_request_id=65537`；`run_days(31)` 满额结转 archive=65536、当月 demands 清空；自身快照 `from_snapshot()` 成功且 canonical 一致；archive 已满 65536 时新月份申请被拒且状态不变。
- 第六轮 QA 修复回归（9 条，对应测试输出第 360–368 行）：直接内核 `request_labor_allocation` 拒 day=0/31/-1/32 且快照/游标/账本不变；`apply_transaction` 的 labor/transfer/hidden 三类写入在分派前拒 day=0/31（`INVALID_DATE`）；`transfer_people` 直接入口拒 day=0/31；`year_end_population` 拒 day=0/31 且不写入；上述非法日期全部拒写后状态逐字节不变；拒写不污损会话，随后合法 day=1 申请成功且会话快照可恢复一致；四类直接内核写入传入合法但非当前账期的日期均拒 `STALE_LABOR_MONTH` 且快照不变。共 352 = 255 基线 + 31 + 18 + 15 + 12 + 12 + 9。
- 证据文件哈希（2026-12-26 第六轮修复后重跑实际计算）：JSON `3dd4c28ab40742061b4fabd1842003e24d4997a2f406d0dbcc7bb30b6ddb9387`（45671 字节，数值未变）；测试日志 `11499f2644e79e96195fb5c5a2ef66c97c86b480322ad94fbcb2bb9694816eaf`（22957 字节，369 行，PASS=352）；回归摘要 `05a2751cc7929d42b28bcd0b1f360834a22a0c97c5f575e3379293f043772f57`（481 字节）。四国人口、岐西初值、合法短缺、非法回滚与首轮一致；表哈希仍为 `30116b82c0a31bcbc6f6d15a869dd4c93d95987ff653464625140614e55dd159`。这是回归/一致性证据，不代表 W3 整体验收；容量上限是防意外失控的有界约束，不承诺无限历史。

## 5. 本轮未包含（不冒充完成）

- 本摘要只记录 W3-01 的实测；W3-01 已由用户于 2026-12-27 验收通过并关闭。W3-02 设计三轮审查收口（第三轮定向只读复核 PASS）后用户已确认 D-W3-02-01～07，规则层/数据/测试/实测证据已实现（自测 613/0、采集 103/0、全量回归 1766/0），独立运行态 QA 已 PASS（无 P0/P1；1×P2 已闭合），并已由用户于 2026-12-27 验收通过并关闭（实现/证据提交 `ab01c89`）；W3 整体尚未完成，W3-03/W3-04 已实现并提交、独立测试/设计双审均 PASS（W3-03 待用户验收；W3-04 停在用户抽检；详情见 W3-03/W3-04 步骤与 evidence/w3_qa.md §12）；W3-05～09 尚未实现；W3 整体 AC 未标通过。
- 未接 UI/存档/读盘/LLM/真实税收；`non_agri_placeholder_days` 仅表内备忘；未改任何 W1/W2 既有文件或测试。
