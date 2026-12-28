# W3-01 · 独立只读 QA 记录

> **现行状态注记（2026-12-28）：W3-01～09 全部由用户验收关闭，W3 整体验收通过，`n1-w3` 已创建并合并到 `main`（不推送）。** 本文件为历史 QA 记录，以下所有“待用户验收 / 待独立 QA / W3 整体尚未完成 / 未打 `n1-w3`”均是 2026-12-27 及之前各时点的历史状态，不因本条改写；原始记录与哈希保持不动。
>
> 状态（2026-12-27）：**W3-01：首轮 FAIL（1×P0、2×P1、1×P2）→ 修后 286/0 → 第二轮 FAIL（1×P0、2×P1、1×P2）→ 修后 304/0 → 第三轮 FAIL（1×P1、1×P2）→ 修后 319/0 → 第四轮 FAIL（无 P0；1×P1 日期未绑真实日、1×P1 历史账本脱锚、1×P2 demand 顺序）→ 修后 331/0 → 第五轮 FAIL（无 P0；1×P1 labor_archive 写入/快照容量不一致、1×P2 归档顺序未重验）→ 修后 343/0 → 第六轮 FAIL（无 P0；1×P1 直接内核写入口接受非法 day=0/31）→ 修后自测 352/0、全回归绿、证据重跑 → 第七轮独立只读复核 PASS（无 P0/P1/P2）。W3-01 实现/证据/文档提交 `12276d3`、哈希补记 `75b511e`，并已由用户于 2026-12-27 抽检验收通过、关闭。W3-02 设计三轮审查收口（第三轮定向只读复核 PASS）后用户已确认 D-W3-02-01～07 并开工；规则层已实现，自测 613/0、采集自检 103/0、全量回归 1766/0，实测证据已落盘；**独立运行态 QA 记录见 §10：PASS（无 P0/P1；1×P2 已闭合）；用户 2026-12-27 明确“W3-02没有问题，验收通过”，W3-02 已验收通过并关闭（关账记录见 §11），实现/数据/schema/测试/证据/文档提交 `ab01c89`**；W3-03「田间管理与灾害」已实现并提交 `affc7c1`（自测 449/0，独立运行态测试复审/设计复审均 PASS，无残留 P0/P1/P2；待用户验收），W3-04「粮仓与损耗」已实现并提交 `4a9e075`（自测 334/0、全 11 套 2549/0、capture exit 0，独立运行态测试复审/设计复审均 PASS，无残留 P0/P1/P2；当前停在用户抽检）；**W3 整体尚未完成，W3-05～09 尚未实现，未打 `n1-w3`、未合并/推送。**
> 本记录 §1–§9 仅验收 W3-01，§10 为 W3-02 独立运行态 QA，§11 为 W3-02 用户验收关账记录，§12 为 W3-03/W3-04 独立运行态复核与当前状态；均不代表 W3 整体通过；未打 `n1-w3`、未合并/推送。以下各轮记录保留当时状态，历史“停在用户抽检”均已被 2026-12-27 用户验收关闭（W3-01 与 W3-02 各自关闭）。

> **后续状态注记（2026-12-27 晚，不改写下文历史记录）**：用户已确认 W3-05～09 五稿并进入实现。W3-05/06 v6 规则层、W3-07 v1、W3-08 v1、W3-09 v1 已实现并分别完成独立复审（W3-05/06 独立复审 PASS、待用户验收；W3-07 v1 独立设计/运行态复审 PASS、待用户验收；W3-08 v1 与 W3-09 v1 最终独立复审 PASS、待独立 QA 与用户验收）；W3-08/09 实现、测试、原始证据与 evidence/README 提交 `e91fc92`。下文（尤其 §12/§13）中“W3-05～09 尚未实现”“待用户抽检”“工作区未提交”等均为当时 QA 记录，不是当前状态；W3 整体未打 `n1-w3`、未合并/推送。

## 1. 首轮独立复核（FAIL：1×P0、2×P1、1×P2）

- 复核：子代理 `qa-w3-01`，只读约束（不改/不建文件、不 commit、不切分支），2026-12-26。
- 实际运行（headless，Godot 4.7.2）：`run_w3_01_tests.gd` 退出码 0，**255 通过 / 0 失败**；回归全部退出码 0：W1 **223/0**、W2-01 **60/0**、W2-02 **99/0**、W2-03 **103/0**、W2-04 **102/0**、W2-05 **150/0**、W2-06 **64/0**。
- 首轮核对证据 JSON：四国人口 9648/10331/9431/9076、全表 38486、初始岐西 raw 53406/available 48065/domestic 4806/remaining 43259、秦三年人口 9811→9940→10010、账本 1285→2657→4133、合法短缺 43259+6741=50000 等与输出一致；未发现手填或夸大测试通过数。
- 首轮限制：受只读约束未落盘临时探针，P0/P1/P2 是沿真实代码路径推导；修复轮已把关键反例写成正式测试。
- **首轮结论：FAIL（不建议交用户 W3-01 抽检）。**

| 编号 | 发现 | 证据/复现 | 首轮修复（已在代码落盘） |
|---|---|---|---|
| W3-01-QA-P0-1 | 快照“同月存在人口事实即信任缓存劳力”可被伪造 | 原检查在 raw 与当前人口重算不等时，只查同月是否有涉及该地区的人口事实。QIN 合法迁移 1 名岐西 20 岁男农户到渭北后，把岐西 `raw_days/labor_raw_basis` 改为 106812、`available_days=96130`、`domestic=9613`、`remaining=86517`，保留那条真实迁移事实，`from_snapshot` 仍接受，可申请 86517 工日（真实 43259） | 不再信任“存在事实”。`from_snapshot` 校验链现在调用 `_validate_labor_basis_against_ledger()`：`_month_start_cohorts_for_basis()` 倒序撤销同月 `transfer/hidden/return/birth/death/age_move` 事实（`_reverse_cohort`/`_reverse_adjust`），重算 `_raw_labor_days_from_region()` 并与 `raw_days`/`labor_raw_basis` 比较；不符即拒（含“与同月 ledger 逆推出的月初人口 raw=53406 不符”）。正式测试覆盖迁移、隐附同月账本下伪造 raw 的拒绝；见 `tests/run_w3_01_tests.gd` 的 `_test_qa_regressions` |
| W3-01-QA-P1-1 | 隐附归还使 `households` 永久 +1；户数拆分/合并无表定规则 | 原实现迁入空目标时置 `households=1`，之后迁出源为空又加回源 cohort。真实数据 `qin_qixi/crafts/regular` 265 人/53 户/20 岁男 2 人且无 crafts/hidden；`hidden_attachment("attach")` 再 `"return"` 后人口回 265 但 regular `households` 53→54 | 参数表新增并仅保留三项 `household_transfer_rules`：`empty_destination_households=1`、`min_source_households_remaining=1`、`transfer_all_when_source_empty=true`（schema/loader 严格校验）；`_household_move_error()` 预检、`_after_move()` 按表处理：源迁空→目标户数 += 源户数、源归零；迁入空目标且源尚有人→源让出 1 户（必须留 >=1 户）、目标得 1 户；部分迁入已有目标→户数不拆；不凭空造户。正式测试覆盖 attach→return 守恒、空目标拆分/整户合并、源仅 1 户部分迁出拒绝且状态不变 |
| W3-01-QA-P1-2 | `plot_id/asset_id` 归属未校验，空资产表下被当自由标签 | 原只校验非空 1–64 字符；八地区 `plot_ids/pasture_ids/granary_ids/water_asset_ids` 实际为空，测试用不存在的 `plot_a/plot_b/asset_a/asset_b` 仍成功分配；跨地区/不存在 id 未拒 | `_setup()` 建 `_plot_owners`（plot_ids=plot、pasture_ids=pasture）与 `_asset_owners`（pasture_ids=pasture、granary_ids=granary、water_asset_ids=water）；`_ownership_error()` 校验存在性、地区归属与类别；空表拒绝非空 id；错误码 `CROSS_NATION_FORBIDDEN` 或（次轮补强）`ASSET_TYPE_MISMATCH`；loader 对四类 id 做跨地区/跨类别重复校验；申请与快照 demands 共用校验。生产地区表资产数组保持为空，未伪造归属 |
| W3-01-QA-P2-1 | schema 合法极值下整数溢出/快照不自洽 | 原 `labor_raw_basis` 上限仅 10 亿，而 schema 允许单桶 10 亿（raw=300 亿），合法表可 create 却无法快照往返；大需求 `pool*days_needed` 可能 int64 溢出 | `MAX_LABOR_DAYS=20000000000000000`、`MAX_FACT_VALUE=1000000000`；`_mul_bp()` 与 `_mul_div_floor()` 改为溢出安全的分解计算（依赖 `group_total >= days_needed`）；表上限、schema 与 loader 参数规则同步；测试含 10 亿人/20 岁男农 raw=30,000,000,000、available=27,000,000,000、remaining=24,300,000,000，25 项各 1e9 需求总和守恒，以及岁末后合法快照恢复；见 §3 的次轮 P2 补强 |

## 2. 首轮修复后的独立复测（FAIL：1×P0、2×P1、1×P2）

- 同一只读子代理 `qa-w3-01` 复跑并核对修复；项目外临时探针位于 `C:\Users\tez\AppData\Local\Temp\qa_w3_probe.gd`（未进仓库；项目文件只读，运行 capture 后 JSON 哈希不变）。
- 复测实跑：`run_w3_01_tests.gd` **286/0**（退出码 0）；W1 223/0、W2-01 60/0、W2-02 99/0、W2-03 103/0、W2-04 102/0、W2-05 150/0、W2-06 64/0；`capture_w3_01_evidence.gd` 退出码 0、`EVIDENCE_OK`。自测全绿仍不够，复轮结论为 **FAIL**：

| 编号 | 发现 | 证据/复现 | 本次修复（已落盘） |
|---|---|---|---|
| W3-01-QA2-P0-1 | 快照 `labor_month` 未绑定 W1 真实时钟，伪造月份可改变工日容量 | `_validate_labor_basis_against_ledger()` 只用快照自己的 `lm.year/month` 追同月事实；`EconomySession.from_snapshot()` 未把缓存与 W1 时钟对比。QIN 时钟 -770/01/01，把 `qin_qixi.labor_month.month` 改为 7（available=59814/domestic=5981/remaining=53833），Session 恢复返回成功；直接核心恢复后申请 54833 可实际分 53833，真实 1 月仅 43259；另真实 1 月迁移后把渭北缓存改为 2 月也被接受 | `EconomyCore.from_snapshot(snapshot, tables_input, expected_year, expected_month, expected_day=1)` 新增 W1 时钟参数；`EconomySession.from_snapshot()` 先校验 W1 rules，再传 `rules.clock_snapshot()` 的 year/month/day。每地区 `labor_month` 必须是当前时钟月，唯一例外：`expected_day==1` 且缓存是紧邻上一月（因 `run_day` 在 W1 八阶段之后统一进日，1 月 1 日的 production 尚未刷新上月缓存）。新增反例：仅改月份=7 被拒；真实迁移后缓存改 2 月被拒；`expected_day=2` 时紧邻上月缓存仍被拒 |
| W3-01-QA2-P1-1 | 地块/资产归属映射错误：`pasture` 被当 plot；用途与资产类别不匹配 | 首轮修复把 `reg["pasture_ids"]` 只写进 `_plot_owners`；受控表合法 loader 通过后：`asset_id=qin_pasture_qa` 被拒为“尚未绑定资产”，`plot_id=qin_pasture_qa` 却被接受，`use=water_corvee` 配 `asset_id=qin_granary_qa` 也被接受；与首轮文档声明不一致 | 明确并按用途校验：`_plot_owners`={plot_ids:kind `plot`, pasture_ids:kind `pasture`}；`_asset_owners`={pasture_ids:kind `pasture`, granary_ids:kind `granary`, water_asset_ids:kind `water`}。`PLOT_KIND_BY_USE={farm_core:plot, farm_fertility:plot, pasture_herding:pasture}`；`ASSET_KIND_BY_USE={pasture_herding:pasture, water_corvee:water, water_construction:water}`（仓廪不参与 W3-01 工日申请）。`_ownership_error()` 对不存在/跨区/空表给 `CROSS_NATION_FORBIDDEN`，对用途不接受的字段或错误类别给 `ASSET_TYPE_MISMATCH`。新增回归：合法 pasture 可经 `plot_id`（放牧）与 `asset_id`（牧业资产）双角色引用；granary 资产不可配水利/放牧用途；水役/水利新建只接受本地区 water 资产 |
| W3-01-QA2-P1-2 | QA/摘要/步骤文档含过时或与实际不符的声明 | 首轮摘要保留旧三年快照哈希 `d0e65c…/1acec3…/98a48a…`，重跑后 JSON 实为 `f25b2667…/f44dcb3b…/7ee0acf0…`；旧文档写入 6 个不存在的 `household_transfer_rules` 字段名与不存在的 `_population_before_month`/`_region_belongs_to_active`；`labor_raw_basis` 极值表述也过宽 | 本文件按真实实现重写（三项表定规则、真实函数名）；`w3_01_summary.md` 按最新证据重写（304 条断言、新哈希、三年哈希/人口/账本值）；步骤 §9 与 README/任务清单/提交说明/证据 README 同步为“首轮 FAIL、次轮 FAIL、次轮修复后 304/0，待第三轮独立复核”，不预写 PASS |
| W3-01-QA2-P2-1 | schema 合法极值岁末后仍无法 `snapshot → from_snapshot` | 探针构造合法内存表：岐西仅 `farmers/regular` 1 户，男 20..59 每个单岁桶 10 亿；`create`/`year_end_population` 成功；但 `from_snapshot` 逆推在 `age_move fact_id=104` 处失败——逆推 60→59→…→20 的中间桶可临时达 20 亿，超过 `MAX_FACT_VALUE=10 亿`；旧测试只覆盖单桶 10 亿，不足支撑“全部 schema 可推导极值” | `_reverse_adjust()` 的逆推中间桶上限改为 `MAX_REVERSE_BUCKET=2000000000`；`_month_start_cohorts_for_basis()` 完成全部逆推后，逐桶终验仍必须在 `0..MAX_FACT_VALUE`（1e9）内，最终快照约束未放宽。新增“20..59 各 1e9、岁末 360 日后 snapshot→from_snapshot 往返成功”的真实测试。边界声明：这是有界整数实现，不承诺无界；schema 单桶仍为 1e9 |

## 3. 次轮修复落盘与第三轮复核前自测

- 代码：`godot/scripts/economy/economy_core.gd`（时钟绑定的 `from_snapshot`、严格缓存月、按用途归属分类 `PLOT_KIND_BY_USE`/`ASSET_KIND_BY_USE`、逆推中间上限与终验、安全乘除）、`economy_loader.gd`（规则键/全局 id 唯一/跨类别去重）、`economy_session.gd`（传 `clock_snapshot()` 的 year/month/day）；参数表仅保留三项 `household_transfer_rules`；schema 同步；W1/W2 既有文件未改。
- 测试：`tests/run_w3_01_tests.gd` 新增“仅改 labor_month 月份被拒”“真实迁移后渭北缓存改 2 月被拒”“岁末后紧邻上月缓存仅 1 日允许 / 2 日拒绝”“合法极值岁末往返”“跨类别/错误用途资产拒绝与合法双角色引用”等回归。
- 第三轮复核时基线实跑（2026-12-26，headless Godot 4.7.2）：
  - `run_w3_01_tests.gd` → 退出码 0，**W3-01 TESTS passed=304 failed=0**；日志 `evidence/w3_01_test_output.txt`。
  - 全回归退出码 0：W1 **223/0**、W2-01 **60/0**、W2-02 **99/0**、W2-03 **103/0**、W2-04 **102/0**、W2-05 **150/0**、W2-06 **64/0**；见 `evidence/w3_01_regression_summary.txt`。
  - `capture_w3_01_evidence.gd` → 退出码 0、`EVIDENCE_OK`；证据 JSON 已重跑并与摘要对照：表哈希 `30116b82c0a31bcbc6f6d15a869dd4c93d95987ff653464625140614e55dd159`；QIN 三年人口 9811→9940→10010、账本 1285→2657→4133、逐年快照哈希 `f25b2667ed48…` / `f44dcb3b177b…` / `7ee0acf0f872…`；第 2 年初岐西 `raw=55773 / available=50195 / remaining=45176`；合法短缺、非法回滚、克隆独立与确定性均保持。
- 第三轮独立只读复核结论见 §4；该轮仍为 FAIL，随后修复记录见 §5。

## 4. 第三轮独立复核（FAIL：1×P1、1×P2，无 P0）

- 复核：同一只读子代理 `qa-w3-01`，2026-12-26；不改/不建仓库文件、不 commit、不切删分支。项目外临时探针位于 `%TEMP%\qa_w3_round3_probe.gd`（未进仓库）。
- 实跑：`run_w3_01_tests.gd` 退出码 0，**304 通过 / 0 失败**；全回归退出码 0：W1 **223/0**、W2-01 **60/0**、W2-02 **99/0**、W2-03 **103/0**、W2-04 **102/0**、W2-05 **150/0**、W2-06 **64/0**；表哈希 `30116b82…` 与声明一致；现有测试输出、摘要、证据 JSON 与实跑一致，未发现手填或夸大。
- 上轮关闭复测：第二轮 P0（缓存 `labor_month` 须绑定 W1 真实时钟；改月 7/改渭北 2 月/非 1 日紧邻上月均拒，1 日紧邻上月允许）**已关闭**；P1-A（用途/资产类别归属矩阵）**已关闭**；P1-B（文档/证据同步）**基本关闭**，仅余下 P2 状态行；P2（极值岁末往返）**已关闭**；未见新 P0。
- **第三轮结论：FAIL（仅 W3-01，暂不可交用户抽检）。**

| 编号 | 发现 | 证据/复现 | 第三轮修复（已落盘） |
|---|---|---|---|
| W3-01-QA3-P1-1 | `from_snapshot` 未校验 `labor_allocation` 账本与 `state.labor_month.demands` 的对应关系，伪造账本可与状态分叉并被接受 | 原 `_check_fact()` 只检查每条 `labor_allocation` 自身字段及 `days_allocated+shortfall=days_needed`；`from_snapshot()` 只逐条校账本/检查游标/重算人口与劳力容量，不核对账本事实是否对应同一条 demand 或状态累计。复现：QIN 正常申请 `farm_core 100` 后，只把账本事实改为 `days_allocated=50, shortfall=50`（单条仍自洽），不动 state（demand 仍 100/0），`EconomySession.from_snapshot()` 返回 `ok=true`，形成“state=100 / ledger=50”分叉 | ① demand 永久保存提交日期（`_txn_labor_allocate` 写入 `date`，`_validate_labor_month` 要求精确键 `year/month/day` 且年月与当前 `labor_month` 一致）；② 新增 `_same_demand_fact()` 与 `_validate_labor_ledger_consistency()`，在 `from_snapshot()` 中紧随 `_validate_labor_basis_against_ledger()` 调用：同地区当前缓存月每条 demand 必须有且只有一条同月 `labor_allocation` 事实，逐字段核对 `region_id/date/request_id/use/demander/plot_id/asset_id/priority/days_needed/days_allocated/shortfall`；不能解释为历史的当前/未来账期事实、错字段、缺失、重复、多余均拒绝；历史月份事实必须严格早于该地区当前缓存月；`request_id` 全局唯一且 `ledger` 中劳动事实条数 = `next_request_id-1` 且最大 id=条数（连续占用；余额恒等式仍由 `_validate_labor_month` 重算校验）；③ 新测试 15 条（见 §5） |
| W3-01-QA3-P2-1 | 设计口径文档开头状态行过时 | `docs/W3_经济核心A_人地粮畜/00_W3数据与数值口径.md:3` 原写“仅设计口径……未创建任何数据表/代码/测试” | 已改为“**已确认的冻结设计口径**（2026-12-26 独立审查后修订并经用户确认 D-W3-01～12 全部按建议；W3-01 已按此落盘数据、代码、测试与证据，W3-02～09 尚未实现）” |

## 5. 第三轮修复落盘与第四轮独立复核

- **第三轮修复后状态：已送第四轮独立只读复核（同一子代理 `qa-w3-01`）；随后第四轮结论见 §5（历史记录）。**
- 代码：在 `godot/scripts/economy/economy_core.gd` 落盘上述 demand `date`、`_same_demand_fact()`、`_validate_labor_ledger_consistency()`；其余 W3-01 代码、参数/地区表、schema、W1/W2 既有文件未动（数据表与 schema 不需要改：demand 的 `date` 是账期内运行时字段，不进入冻结参数表；`labor_allocation` 既有 `date` 对照即可）。
- 测试（`tests/run_w3_01_tests.gd` 的 `_test_qa_regressions` 末尾新增 15 条断言，含 `_ledger_index` 辅助）：合法双需求快照可恢复；仅改账本 `days_allocated+shortfall`（单条自洽）被拒；仅改 `priority`/`demander`/`plot_id` 被拒；改 `use`（配其合法 priority）被拒；改 `asset_id` 为另一合法绑定资产被拒；改事实 `date.day`/`date.month` 或 demand `date.day` 被拒；改账本 `request_id` 造成重复被拒；缺失对应账本事实（同步 `next_fact_id` 保持事实连续）被拒；重复 `labor_allocation` 事实被拒；当前账期多余账本事实被拒；`next_request_id` 虚增/条数不闭合被拒；原会话与原输入快照逐字节未变。共 **319 条断言**（255 基线 + 首轮 31 + 次轮 18 + 第三轮 15；对应 QA3 发现 15 条）。
- 最新实跑（2026-12-26，headless Godot 4.7.2）：
  - `run_w3_01_tests.gd` → 退出码 0，**`W3-01 TESTS passed=319 failed=0`**；日志 `evidence/w3_01_test_output.txt`。
  - 全回归退出码 0：W1 **223/0**、W2-01 **60/0**、W2-02 **99/0**、W2-03 **103/0**、W2-04 **102/0**、W2-05 **150/0**、W2-06 **64/0**；见 `evidence/w3_01_regression_summary.txt`。
  - `capture_w3_01_evidence.gd` → 退出码 0、`EVIDENCE_OK`；证据 JSON SHA-256 重跑前后均为 `701e0e0cc20d586240bc4e67e7eca86b7929ced68ddec265aa4fa6cb474e6f75`（45671 字节；`date` 仅存在于运行时 demand/快照，不改变既有 JSON 摘要数值）；表哈希 `30116b82c0a31bcbc6f6d15a869dd4c93d95987ff653464625140614e55dd159`；QIN 三年人口 9811→9940→10010、账本 1285→2657→4133、逐年快照哈希 `f25b2667ed48…` / `f44dcb3b177b…` / `7ee0acf0f872…`、合法短缺 43259+6741=50000、非法回滚与克隆隔离均保持。
- **待办**：第四轮只读 QA 返回后，若 PASS 才按 [`../04_W3版本控制与提交说明.md`](../04_W3版本控制与提交说明.md) 同步最终状态/提交实现证据/回填哈希并停在用户 W3-01 抽检；若 FAIL 则继续修复，绝不预写 PASS。未打 `n1-w3`、未合并/推送、未开始 W3-02。

## 6. 第四轮独立复核（FAIL：无 P0，2×P1、1×P2；已修复待第五轮）

- 复核：同一只读子代理 `qa-w3-01`，2026-12-26；第四轮实跑 `run_w3_01_tests.gd` 319/0、全回归全绿；第三轮 P1 已关闭，但复轮发现新的快照对账缺口，结论 **FAIL（仅 W3-01，不可交用户抽检）**。只读检查现有证据 JSON/日志与摘要一致；未重跑会改写仓库证据的采集脚本。
- **实际运行自测**：W3-01 退出码 0、`passed=319 failed=0`；W1 223/0、W2-01 60/0、W2-02 99/0、W2-03 103/0、W2-04 102/0、W2-05 150/0、W2-06 64/0。
- **证据核对**（第四轮时点）：JSON 45671 字节、SHA-256 `701e0e0cc20d586240bc4e67e7eca86b7929ced68ddec265aa4fa6cb474e6f75`，末行 `passed=319 failed=0`（PASS=319、FAIL=0）；三年哈希 `f25b2667…/f44dcb3b…/7ee0acf0…`；表哈希 `30116b82…`。

| 编号 | 发现 | 复现证据 | 第四轮修复（已落盘） |
|---|---|---|---|
| W3-01-QA4-P1-1 | 当前账期事实的日期未绑 W1 真实日，可设未来日或同步篡改日期 | `economy_core.gd:1247-1250/1290-1303/1511-1530`；初始时钟 `-770-01-01` 正常申请 `farm_core 100` 后同时把 demand 与 ledger 的 `date.day` 改 `30`，`EconomySession.from_snapshot` 与直接核心 `from_snapshot(..., expected_day=1)` 均 `ok=true`；推进到 `-770-01-10` 申请后双侧同日改 `11`/`30` 同样被接受 | `_validate_labor_ledger_consistency(expected_year, expected_month, expected_day)` 对当前/归档 demand 与 labor 事实检查日期串行 `year*372+month*31+day ≤ 当前 W1 日期串行`（`from_snapshot` 的 expected 年月日来自 W1 时钟）；`EconomySession.from_snapshot()` 传 `rules.clock_snapshot()` 的 year/month/day；新增 8 条日期反例/边界回归（见 §5 未列，下） |
| W3-01-QA4-P1-2 | 月份结转后历史 `labor_allocation` 脱锚，可改写/替换/伪造追加 | `_validate_labor_ledger_consistency` 原对未匹配当前 demand 的历史事实仅要求 `fact_ym < cache_ym`。复现 A：1 月申请 `farm_core 100`，`run_days(31)` 到 `-770-02-02`（2 月缓存、`demands=[]`），把 1 月旧事实改 `50/50`，或替换为 `days_needed=123456, days_allocated=0, shortfall=123456`，`from_snapshot()` 仍 `ok=true`。复现 B：合法快照上追加 `fact_id=2,request_id=2,date=-770-01-15,region_id=qin_qixi,use=farm_core,demander="FORGED",days_needed=50,days_allocated=50,shortfall=0`，同步 `next_fact_id/next_request_id` 各 +1，恢复 `ok=true`，重载会话账本 2 条、下一请求号 3 | 每地区新增 `labor_archive`（初始 `[]`，受 `_validate_state` 校验）；`ensure_labor_month` 切到新月份前把旧 `labor_month.demands` 原样封入 `labor_archive`（不得回退月份，旧月份缓存不能再写）；`_validate_labor_archive` 逐条校验归档 demand 形状/日期早于缓存月/ID 唯一/归属/闭合；`_validate_labor_ledger_consistency` 把当前 `demands` 与 `labor_archive` 合并建索引，对全部 labor 事实逐字段 `_same_demand_fact` 对账，不再用 `fact_ym < cache_ym` 直接放行；多余/缺失/重复/改写历史均拒。安全边界见下 |
| W3-01-QA4-P2-1 | 快照加载不重验 `demands` 的固定顺序 | 把同月两条 demand 数组对调、账本不动，`from_snapshot()` 仍 `ok=true`，与文档“持久化按固定顺序”不符 | 新增 `_demand_less(a,b)`（priority↑ → plot_id↑ → asset_id↑ → request_id↑）；`_txn_labor_allocate` 把 demand 加入后对整个 `labor_month.demands` 全局排序；`_validate_labor_ledger_consistency` 先校验当前 `demands` 整数组严格升序（不得有前后逆序），并校验 archive 每项早于缓存月；新增同月两条合法 demands 对调被拒回归 |

- **第四轮修复落盘后的实跑（2026-12-26 本轮，Godot 4.7.2）**：
  - `run_w3_01_tests.gd` → 退出码 0，**`W3-01 TESTS passed=331 failed=0`**（255 基线 + 首轮 31 + 次轮 18 + 第三轮 15 + 第四轮 12 条）；新日志 `evidence/w3_01_test_output.txt`（344 行，末行 passed=331，SHA-256 `e7e2d19efea3ded990445a25d9f916482233e3b4abe14d0f59c3c467865db552`）。
  - `capture_w3_01_evidence.gd` → 退出码 0、`EVIDENCE_OK`；JSON 45671 字节、SHA-256 `3dd4c28ab40742061b4fabd1842003e24d4997a2f406d0dbcc7bb30b6ddb9387`；表哈希 `30116b82c0a31bcbc6f6d15a869dd4c93d95987ff653464625140614e55dd159`；QIN 三年人口 9811→9940→10010、账本 1285→2657→4133；新逐年快照哈希 `bf1de046524e41e7207407718a7b0034ab357ed27524ea2484b00d938827e284` / `64e92c62047906fe20e0f4b7d572b243a1f041211dbda15a51252b113515826c` / `be4369f90259183826869884b50a7c6165cf69aeef1f5e6a3027e1aeccb6694e`（含 `labor_archive`、按日 demand 日期与全局排序）。
  - 全量回归退出码 0：W1 223/0、W2-01 60/0、W2-02 99/0、W2-03 103/0、W2-04 102/0、W2-05 150/0、W2-06 64/0、W3-01 331/0；日志 `evidence/w3_01_regression_summary.txt`（SHA-256 `2158d4c8031cff8af419b443bff0963a5116a4559d13a1b5c92a07a931e1bb5d`）。
  - **第四轮 12 条新回归分项**（对应 `w3_01_test_output.txt` 第 331–342 行）：① demand 与账本双侧改 day=30（晚于 W1 真实 1 日）被 Session 拒；② 同一未来日被直接内核 `from_snapshot` 拒；③ 日期边界：day=2 在真实 day2 接受、在 day1 拒绝；④ 真实推进至 -770-01-10 申请后双侧改到 day 11/30 被拒；⑤ 1 月申请后推进 31 日至 2 月，`demands=[]`、`labor_archive` 保留 1 条；⑥ 结转后合法快照可恢复且往返一致；⑦ 归档后旧事实改 50/50 被拒；⑧ 归档后旧事实替换为 123456/0/123456 被拒；⑨ 仅篡改归档 demand 被拒；⑩ 归档后伪造追加历史事实并同步两游标被拒；⑪ 清空 archive 被拒；⑫ 同月两条合法 demands 对调被固定排序重验拒绝（各反例并断言原会话与输入快照未变）。修复**未改变**冻结数据表与 schema（`labor_archive` 是运行时 economy state 字段，不是静态表字段）。
- **安全边界如实声明**：`from_snapshot` 的对账校验证明的是“给定快照内部一致、历史事实与归档 demand 一致、日期不晚于 W1 当前日、排序 canonical”；日期检查拒绝未来日期，允许同一缓存月内不晚于当前日的较早日期（代表本月早些时候的合法申请；现有状态没有独立服务器时间戳，不能凭快照区分“当日提交”与“回填到更早同日”）。它**不是数字签名/哈希链/MAC**，没有防外部伪造输入被整体重写的能力（能同时改写 state、demand、archive、ledger 与游标且自洽的伪造不在该内部一致性检查的防护范围）。本步未新增存档、未声称存档级防篡改；这属于信任边界说明，不是新 P1。
## 7. 第五轮独立复核（FAIL：无 P0，1×P1、1×P2；修复后进入第六轮）

- **复核结论（同一只读子代理 `qa-w3-01`）**：**FAIL**（仅验收 W3-01，不可交用户抽检；无 P0、1×P1、1×P2）。第四轮两项 P1/P2 已关闭；第五轮实跑 `run_w3_01_tests.gd` 331/0、W1 223/0、W2-01 60/0、W2-02 99/0、W2-03 103/0、W2-04 102/0、W2-05 150/0、W2-06 64/0，全部退出码 0。证据核对：JSON 45671 字节、SHA-256 `3dd4c28a…`（完整 `3dd4c28ab40742061b4fabd1842003e24d4997a2f406d0dbcc7bb30b6ddb9387`）；测试日志 331 条；三年人口/账本/快照哈希与摘要一致；仅 W3 文档修改与 W3 新增文件，无 W1/W2 既有改动。
- **P1（应修）`labor_archive` 写入端与快照校验上限不一致，合法会话可产生自身无法恢复的快照**：`_validate_labor_archive` 原硬限每地区 archive≤65536；`ensure_labor_month()` 切月归档和当月请求无此上限；单月请求次数无上限且资源耗尽后的需求仍以 `allocated=0、shortfall=days_needed` 合法成功。实际复现（临时探针）：`EconomySession.create("QIN")` 后 257 次申请各 256 条 `farm_core days_needed=1`（`request_labor_allocation("qin_qixi", …)`），257 次 `ok=true`，当月 demands=65792、allocated=43259、remaining=0；此时自身快照可恢复；`run_days(31)` 进入 `-770-02-02` 结转 archive=65792、demands 清空；再 `EconomySession.from_snapshot()` 失败：`ok=false，error=W3 economy 快照无效：region qin_qixi labor_archive 条数过多`。这是正式接口正常成功写入造成的自身持久化失败，不是伪造或越战役时钟。
- **P2（建议）归档顺序未重验**：`_validate_labor_archive` 只验内容不验顺序；合法 1 月 3 条不同优先级请求结转后 archive request_id 顺序 `[1,2,3]`，仅改为 `[3,1,2]`、账本/事实不动，`EconomySession.from_snapshot()` 仍 `ok=true`。建议校验月份非降序、同月内 `_demand_less`，或加载规范化。
- **第五轮修复落盘**（`godot/scripts/economy/economy_core.gd`、`tests/run_w3_01_tests.gd`）：
  - 新增 `const MAX_LABOR_HISTORY_ENTRIES := 65536`（每地区 archive + 当月 demands 合计容量，写入/归档/快照共用）：`_txn_labor_allocate` 在月账同步后、参数/发号/分配前检查 `archive.size()+demands.size()+raw_demands.size() > MAX...` → `_fail("LABOR_HISTORY_LIMIT", ...)` 且整笔未写入（状态/游标/账本不变）；`ensure_labor_month` 归档前检查旧 archive+旧 demands 超限即 `STATE_CORRUPT` 拒绝切月；`_validate_labor_month` 拒绝 demands.size()>上限；`_validate_state` 拒绝 archive+当月 demands 合计超限；`_validate_labor_archive` 用同一常量。
  - `_validate_labor_archive` 追加归档顺序重验：月份串行须非降序；同月相邻项若 `_demand_less(de, prev)` 返回 `region %s labor_archive[%d] 同月历史未按固定顺序（priority→plot_id→asset_id→request_id）`。未改数据表/schema。
  - 新增 `_test_qa5_regressions()` 共 12 条：P2 规范归档快照恢复成功、`[3,1,2]` 乱序被拒；P1 真实边界 256 批×256=65536 全成功、第 257 批（65792）写入前 `LABOR_HISTORY_LIMIT` 且状态不变、归档满额后自身快照恢复且 canonical 一致、满 archive 的新月请求被拒且状态不变。
- **第五轮修复后实跑（2026-12-26，Godot 4.7.2 headless）**：
  - `run_w3_01_tests.gd` 退出码 0、**`W3-01 TESTS passed=343 failed=0`**（约 149 秒，真实 65536 条边界测试较慢；共 255 基线 + 首轮 31 + 次轮 18 + 第三轮 15 + 第四轮 12 + 第五轮 12 = 343）。日志 `evidence/w3_01_test_output.txt`：22118 字节、SHA-256 `f44113109c5c2c3a04a51ae8e431a61183eea283697e7ac948212cabd5d3bddd`；中间一次解析错误（`q5_os` 作用域）已在实跑前修，最终无脚本错误。
  - 回归全量：W1 223/0、W2-01 60/0、W2-02 99/0、W2-03 103/0、W2-04 102/0、W2-05 150/0、W2-06 64/0，退出码均 0；`evidence/w3_01_regression_summary.txt` 502 字节、SHA-256 `fa787240121d8682cd50a957a4b30f49b2fe7cfd1a7a1b5634626411acc55b3a`。
  - `capture_w3_01_evidence.gd` 退出码 0、`EVIDENCE_OK`；JSON 45671 字节、SHA-256 `3dd4c28ab40742061b4fabd1842003e24d4997a2f406d0dbcc7bb30b6ddb9387`（数据/行为数值不变）；表哈希仍为 `30116b82c0a31bcbc6f6d15a869dd4c93d95987ff653464625140614e55dd159`。
  - 边界如实声明：每地区每会话 archive+当月需求上限 65536 条；达到上限的合法当月可结转，archive 满后新月申请被拒，因此被接受的写入状态始终可被自身快照恢复；不承诺无限历史。
- **第六轮独立只读复核**见 §8；第七轮已 PASS，见 §9；W3-01 实现/证据/文档已按版本控制说明提交并补记哈希，停在用户 W3-01 抽检。未打 `n1-w3`、未合并/推送、未开始 W3-02。


## 8. 第六轮独立复核（FAIL：无 P0，1×P1；已修复并经第七轮 PASS）

- **复核结论（同一只读子代理 `qa-w3-01`）**：**FAIL**（仅验收 W3-01，不可交用户抽检；无 P0、1×P1、无 P2）。第五轮两项已实际验证关闭；第六轮实跑 `run_w3_01_tests.gd` 343/0、W1 223/0、W2-01 60/0、W2-02 99/0、W2-03 103/0、W2-04 102/0、W2-05 150/0、W2-06 64/0，全部退出码 0。证据核对：JSON 45671 字节、SHA-256 `3dd4c28ab40742061b4fabd1842003e24d4997a2f406d0dbcc7bb30b6ddb9387`；测试日志 359 行、343/0、SHA-256 `f4411310…`，回归摘要/文档数字一致；仅 W3 文档修改与 W3 新增文件，无 W1/W2 既有改动。
- **P1（应修）直接内核写入口接受非法 `day`，返回成功并写出自身快照无法恢复的状态**：`apply_transaction` / `request_labor_allocation` / `transfer_people` / `year_end_population` 写事实/状态前无统一日期校验；`day=31` 或 `day=0` 可写入 `ok=true`。复现（子代理 `%TEMP%\qa_w3_round6_probe.gd`）：新会话 `_core.request_labor_allocation("qin_qixi", [合法需求], null, null, 31)` 返回 `ok=true, code=OK`；随后 `EconomyCore.from_snapshot(..., -770, 1, 1)` 拒绝：`region qin_qixi labor_month.demands date 非法`，传 `expected_day=31` 则报 `期望日必须在1..30`；`day=0` 同样写入成功而自身快照不可恢复。正常 `EconomySession` 路径传真实 W1 日期不受影响，但 direct-core 属 W3-01 明确验收范围。
- **第六轮修复落盘**（`godot/scripts/economy/economy_core.gd`、`tests/run_w3_01_tests.gd`）：
  - 新增 `_write_date_error(year, month, day)`：year `-100000..100000`、month `1..12`、day `1..30`（与 `_check_fact` / `from_snapshot` 持久化范围一致）；新增 `_write_period_error(year, month)`：写入必须落在所有激活地区当前 `labor_month` 账期。
  - `apply_transaction` 在任何类型/分派/游标/状态改动之前先校验日期（`INVALID_DATE`）与当前账期（`STALE_LABOR_MONTH`）；`request_labor_allocation`、`transfer_people` 与 `apply_transaction(hidden_attachment)` 均经同一门；`year_end_population` 先校验日期格式、再查岁末幂等、再校验当前账期，最后才进入任何状态改写。拒写不消耗 `next_request_id/next_fact_id`，不写账本、不动状态；原幂等重复岁末测试仍通过。
  - 新增 `_test_qa6_regressions()` 共 **9 条**：直接 `request_labor_allocation` 拒绝 day=0/31/-1/32 且快照不变；`apply_transaction` 三类写入在分派前拒 day=0/31；`transfer_people` 直接入口拒 day=0/31；`year_end_population` 拒 day=0/31；所有非法日期拒写后快照/游标/账本逐字节不变；拒写不污损会话，随后合法 day=1 申请成功且会话快照可恢复一致；直接内核四类写入用合法但非当前账期的日期均拒 `STALE_LABOR_MONTH` 且快照不变。未改数据表/schema。
- **第六轮修复后实跑（2026-12-26，Godot 4.7.2 headless）**：
  - `run_w3_01_tests.gd` 退出码 0、**`W3-01 TESTS passed=352 failed=0`**（共 255 基线 + 首轮 31 + 次轮 18 + 第三轮 15 + 第四轮 12 + 第五轮 12 + 第六轮 9 = 352）。日志 `evidence/w3_01_test_output.txt`：369 行、逐行 `PASS=352`、`FAIL=0`、22957 字节、SHA-256 `11499f2644e79e96195fb5c5a2ef66c97c86b480322ad94fbcb2bb9694816eaf`；无脚本错误。
  - 回归全量：W1 223/0、W2-01 60/0、W2-02 99/0、W2-03 103/0、W2-04 102/0、W2-05 150/0、W2-06 64/0，退出码均 0；`evidence/w3_01_regression_summary.txt` 481 字节、SHA-256 `05a2751cc7929d42b28bcd0b1f360834a22a0c97c5f575e3379293f043772f57`。
  - `capture_w3_01_evidence.gd` 退出码 0、`EVIDENCE_OK`；JSON 45671 字节、SHA-256 `3dd4c28ab40742061b4fabd1842003e24d4997a2f406d0dbcc7bb30b6ddb9387`（人口/劳力/三年/哈希等数值未变）；表哈希仍为 `30116b82c0a31bcbc6f6d15a869dd4c93d95987ff653464625140614e55dd159`。
- **第七轮独立只读复核已 PASS（2026-12-26）**，见 §9；W3-01 实现/证据/文档已按版本控制说明提交 `12276d3` 并补记哈希 `75b511e`。当时停在用户 W3-01 抽检；**用户已于 2026-12-27 验收通过并关闭**，未打 `n1-w3`、未合并/推送；当时 W3-02 仅完成设计草案 v3（三轮独立设计审查收口：第三轮定向只读复核 PASS）。此后用户已确认 D-W3-02-01～07 并开工实现，当前 W3-02 运行态 QA 见 §10。

## 9. 第七轮独立只读复核（PASS：无 P0/P1/P2；W3-01 交用户抽检）

- **复核**：同一独立只读子代理 `qa-w3-01`，2026-12-26；范围仅 W3-01。**结论 PASS**：P0 无、P1 无、P2 无；可交用户作 W3-01 抽检，**不等于 W3 整体验收**。第六轮 P1 已实跑关闭：`godot/scripts/economy/economy_core.gd` `_write_date_error`/`_write_period_error` 统一校验日期范围与当前账期（源码 466–480 行），`apply_transaction` 在分派与状态修改前检查（827–848 行），`year_end_population` 入口同样在写入前检查（894–903 行）；未发现绕过或新回归。
- **实跑自测**：`run_w3_01_tests.gd` 退出码 0、**`W3-01 TESTS passed=352 failed=0`**；369 行、PASS=352、FAIL=0，SHA-256 `11499f2644e79e96195fb5c5a2ef66c97c86b480322ad94fbcb2bb9694816eaf`，与证据日志/文档一致。
- **全量回归**：全部退出码 0——W1 **223/0**、W2-01 **60/0**、W2-02 **99/0**、W2-03 **103/0**、W2-04 **102/0**、W2-05 **150/0**、W2-06 **64/0**，与回归摘要一致。
- **反例复核**：子代理临时探针 `%TEMP%\qa_w3_round6_probe.gd` 验证直接内核申请 `day=31`/`day=0` 均 `ok=false, code=INVALID_DATE`，内核自身快照以当前日恢复 `ok=true`；随后合法 `day=1` 成功且恢复一致；分派与岁末入口、错月 `STALE_LABOR_MONTH`、拒写后快照不变由新增 9 条回归覆盖并通过。历史反例未回归：65536 边界第 257 批 `LABOR_HISTORY_LIMIT` 且快照逐字节不变、满额结转/恢复/新月份复验通过；归档乱序 `[3,1,2]` 被拒；“结转后伪造历史账本事实并同步两游标”被拒（`labor_archive 缺少对应历史 demand`）。256×256 批接受为有界容量设计内的合法上限，不是缺陷。
- **证据与范围**：复核时证据 JSON 45671 字节、SHA-256 `3dd4c28ab40742061b4fabd1842003e24d4997a2f406d0dbcc7bb30b6ddb9387`；回归摘要 481 字节、SHA-256 `05a2751c…`；文档/数值/哈希与实跑一致，未见 W1/W2 既有实现或测试改动。子代理未重跑会覆写仓库证据的采集脚本（只读核对现盘证据），未验收 W3-02～09、UI、存档读取与 LLM 行为；这些不属 W3-01 验收范围。
- **收口**：W3-01 为独立可回滚提交 **`12276d3`**（`feat(W3-01): implement population and labor core`，实现/数据/schema/测试/证据/文档状态同步），随后单独 `docs(W3-01)` 补记提交哈希 `75b511e`；当时停在用户 W3-01 抽检。**用户于 2026-12-27 验收通过并关闭 W3-01**；当时只写 W3-02 设计草案 v3（首轮 7×P1+2×P2、第二轮 2×P1+2×P2 均已逐条处置，三轮独立设计审查收口（第三轮定向只读复核 PASS、无新 P0/P1））；之后用户已确认 D-W3-02-01～07 并开工实现（见 §10），未打 `n1-w3`、不合并/推送。

## 10. W3-02 · 独立运行态 QA 记录（PASS；P2 已修复；用户已于 2026-12-27 验收通过并关闭，见 §11）

- 范围仅 W3-02「土地与作物」规则层（含对 W1/W2/W3-01 回归不变量）；W3-02 无新 UI/截图。设计审查历史（非运行态）见 [`../07_W3独立设计审查与处置记录.md`](../07_W3独立设计审查与处置记录.md) §4，不替代本节运行态复核。
- 实现/证据现状：用户已确认 D-W3-02-01～07；自测 `tests/run_w3_02_tests.gd` **613/0**（日志 `w3_02_test_output.txt`）、证据采集自检 `tests/capture_w3_02_evidence.gd` **103/0**、全量回归 **1766/0**（`w3_02_regression_summary.txt`），v2 五表 hash `4581e115337e95ad6390c11b589a2e0b02b858ccf18a1152a015df147de8161f`（旧 v1 两表 hash `30116b82…dd159` 不变）。实现/数据/schema/测试/证据/文档已提交 `ab01c89`；未打 `n1-w3`、未合并/推送。
- **独立子代理 `w3-02-test-reviewer` 运行态只读复核（2026-12-27）：PASS，无 P0/P1，报 1 项 P2（QA3-P2-01，已修复，见下）。** 该代理独立实跑：W3-02 自测退出码 0、618 行输出、**613/0**，无脚本解析错误；证据采集退出码 0、**103/0**+`EVIDENCE_OK`；W1–W3 全量 9 套全部退出码 0、**1766/0**（W1 223、W2-01 60、W2-02 99、W2-03 103、W2-04 102、W2-05 150、W2-06 64、W3-01 352、W3-02 613）。
- **独立运行态探针**（评审代理仅在系统临时目录运行，不改工程代码）：秦从 `-770-01-01` 推进 601 天，逐日 `snapshot → from_snapshot_v2`，601 次往返恢复全部成功且规范化快照逐字一致；额外 10 类篡改全部被拒：种子余额、纤维余额、缺失已结算休耕键、缺失岁末键、未耕田肥力、未耕田连作值、事实归属、`next_fact_id`、当前未闭账月键、非规范幂等键。探针中 3 个自排动作因把菽成熟日排早 3 天被 `CROP_NOT_MATURE` 正常拒绝，为探针剧本错误，未作通过依据。
- **逐项核实**：①表哈希：v2 五表合并哈希 `4581e115…e8161f` 与文档一致、旧两表哈希 `30116b82…dd159` 不变；②快照回放：合法恢复见 `tests/run_w3_02_tests.gd:1122-1164、1247-1251`，删事实/重复事实/状态回退等攻击均拒，独立探针 601 次往返无失败；③v1 兼容与 v2 分派：`capture_w3_02_evidence.gd` 接口合同通过（v1 旧表可加载、旧无 `plot_id` `farm_core` 成功、旧 `sow` 仍 `UNKNOWN_TRANSACTION_KIND`），W3-01 全量 352/0；④事务原子回滚：`tests/run_w3_02_tests.gd:1210-1233` 在 12/30 休耕恢复后注入岁末失败，断言快照/时钟/账本/游标/幂等键全部还原，重试只成功一次；⑤月末休耕与幂等：渭北 p02 一月 52→54、二月 54→56，每月事实与键对应；同月“转休耕即复播”不清 streak，跨月末恢复清零后再播连作从 0→1；⑥真实日查询 `economy_session.gd:249-262`，测试 `tests/run_w3_02_tests.gd:1094-1121` 覆盖 5/9、5/10、5/12 无参查询与显式日期覆写；⑦种子：strict 报 `INSUFFICIENT_SEED` 且状态不变；缩播 133 亩、短播 27 亩、用种 798 合、余额 2 合；⑧轮作/连作/地力边界：三年连作粟粮 718080、终地力 63、streak 3；粟—菽—粟粮 629120、终地力 77、streak 1；肥力 0/1/99/100 与 80/160 亩部分收获断言 `:1165-1209` 通过；⑨冬麦跨年/双熟：冬麦→菽 283680 合、地力 72→67→70；单粟 226880、单菽 124480；六作物日历、阶段与播期端点参数化断言通过；⑩跨会话私有状态：静态全表 8 地区/24 地块，每会话仅活动国 2 地区/6 地块，确定性断言通过；⑪只读/回归：W1/W2/W3-01/W3-02 全部通过，评审未改源代码/数据/测试、未提交/打标签。
- **QA3-P2-01（P2，已修复）**：原 `tests/capture_w3_02_evidence.gd:554` 把易变的 `elapsed_ms` 写进 `w3_02_summary.md`，导致重跑采集摘要 SHA 改变、`w3_qa.md` 固定摘要哈希失效（复跑为 `2cf2c77c…54147` vs 文档旧 `1aac105f…b8c1`）。修复：摘要正文移除耗时（耗时只保留 stdout 的 `EVIDENCE_CAPTURE_TESTS … elapsed_ms=`），并加入采集日志 `w3_02_capture_output.txt`；修复后连续独立重跑采集两次（`elapsed_ms=1926`/`1832`），两次均 `103/0`+`EVIDENCE_OK`，`w3_02_summary.md` SHA-256 两次均为 `9e8dc56ad54bf17266e6498fdad2de1dbaed1288fa5eb15a3eb71ee2d98154fd`。`w3_02_summary.md` 新摘要已同步，不再固定易变哈希。
- **范围/残余风险**：仅规则层（无 UI/截图；W3-03～09 未接入，产量/用种/地力/双熟为 W3-02 阶段基线而非最终平衡）；快照验证为内部一致性回放与账本闭合，不是外部数字签名；**独立 QA PASS 不等于 W3 整体或用户验收通过**。当前停在用户 W3-02 抽检门，未提交、未打 `n1-w3`、未合并/推送。（历史停点，已关闭：用户已于 2026-12-27 验收通过并关闭，实现/证据提交 `ab01c89`，见 §11。）

## 11. W3-02 · 用户验收关账记录（2026-12-27）

- **日期**：2026-12-27。
- **用户决定**：用户明确回复“**W3-02没有问题，验收通过**”。据此 W3-02「土地与作物」由用户验收通过并关闭；本节是关账记录，不重跑、不改写任何测试或证据数字。
- **基线提交**：`ab01c89`（`feat(W3-02): implement land and crop rules`，分支 `n1-greybox`），含 W3-02 实现/数据/schema/测试/证据/文档；本次验收收口文档另行以 `docs(W3-02): record user acceptance and closure` 单独提交。
- **测试引用**（均为提交前实测，数字未改动）：
  - `tests/run_w3_02_tests.gd` → **613 通过 / 0 失败**（日志 `evidence/w3_02_test_output.txt`）；
  - `tests/capture_w3_02_evidence.gd` → **103 通过 / 0 失败** + `EVIDENCE_OK`（日志 `evidence/w3_02_capture_output.txt`）；
  - 全量回归 **1766 通过 / 0 失败**（`evidence/w3_02_regression_summary.txt`、`evidence/w3_02_regression_output.txt`：W1 223 / W2-01 60 / W2-02 99 / W2-03 103 / W2-04 102 / W2-05 150 / W2-06 64 / W3-01 352 / W3-02 613，overall_exit=0）；
  - v2 五表合并哈希 `4581e115337e95ad6390c11b589a2e0b02b858ccf18a1152a015df147de8161f`；旧 v1 两表哈希 `30116b82c0a31bcbc6f6d15a869dd4c93d95987ff653464625140614e55dd159` 不变。
- **独立运行态 QA**：见 §10，结论 PASS（无 P0/P1；1×P2 = QA3-P2-01 已修复并经同一代理定向复核闭合）。
- **关闭范围与边界**：仅 W3-02 规则层（无 UI/截图）；**不代表 W3 整体验收通过**；W3 整体尚未完成，W3-03/W3-04 已实现并提交（见 §12），W3-05～09 尚未实现；未打 `n1-w3`、未合并/推送。
- **历史措辞保留说明**：§10 中“待用户抽检/未提交”为 QA 当时状态的历史记录，已由本节关闭；`evidence/w3_02_summary.md` 由采集脚本生成且其 SHA-256（`9e8dc56ad54bf17266e6498fdad2de1dbaed1288fa5eb15a3eb71ee2d98154fd`）已在本目录与 §10 记录为固定值，故该文件不改写，其“未得到用户抽检前不得要求或宣称 W3-02 验收通过”一句按采集时点保留，验收事实以本节为准。

## 12. W3-03 / W3-04 独立运行态复核与当前状态（2026-12-27）

- **范围**：W3-03「田间管理与灾害」与 W3-04「粮仓与损耗」规则层；不含 W3-05～09、UI、存档入口或用户验收。二者均由主代理协调子代理开发、测试与设计审查，子代理未改模型。
- **W3-03 状态**：实现/数据/schema/测试/证据/文档提交 `affc7c1`（`feat(w3-03): add field management disasters and harvest`）。实现阶段经多轮运行态测试复审（首轮 FAIL→修复，后续发现 P2 并修，至第四轮 PASS）与独立设计复审 PASS；最终测试自测 **449/0**，全回归当时 **2215/0**（10 套），独立复审自建探针复测旧两条攻击路径均被 `LABOR_OPERATION_METADATA_MISMATCH`/`REPLAY_FIELD_OPERATION_REJECTED` 拒绝、公开 `create_v3/run_days/snapshot` 暖冬跨年语义独立复现。详细修复与残余边界见 `steps/W3-03_田间管理与灾害.md` 的实现/QA记录与证据 JSON；不宣称用户已验收。
- **W3-04 最终状态**：实现/数据/schema/测试/证据/文档提交 `4a9e075`（`feat(w3-04): add granary storage loss and audit replay`）。自测 **334/0**（`evidence/w3_04_test_output.txt`），capture exit=0、`table_hash=68fadf5f7feed3085f3da19045cbfd963492c657fd9398cf3a89779d424e221e`（`evidence/w3_04_granary_evidence.json` + `w3_04_capture_output.txt`），全十一套真实复跑 **2549/0**（W1 223、W2-01 60、W2-02 99、W2-03 103、W2-04 102、W2-05 150、W2-06 64、W3-01 352、W3-02 613、W3-03 449、W3-04 334）。独立 **w3-04-design-fb** 设计复审 PASS（无新 P0/P1，原 P2 文档闭合）；独立 **w3-04-test-fb** 运行态测试复审 PASS（无残留 P0/P1/P2）：独立重跑 334/0 与 2549/0、exit0/stderr0；真实 POSTED 籽粒收获 id1358（wheat，预留1890+一般29610=31500、2批）原快照逐字往返；回滚 PENDING/仅翻状态/改 POSTED_W3_02_BYPRODUCTS/未知作物/伪 hemp/五粮刷别/同步账本清零/追加重复 POSTED 全被拒；满仓 overflow（stored2633/overflow28867）对应回滚/删溢损/减量等全拒；v4 hemp fiber、旧 v3 PENDING 籽粒兼容正例通过；sow 仅认证面积×用种量/seed扣减余额/地块规范闭合，叙事四字段改写按方案b如实不认证（文档+证据一致），认证字段单改被拒；观察 I `test_injection` 仅测试注入口、当前无运行时门禁，文档已披露、未来接外部输入须加门禁/剔除，不宣称隔离；未过账籽粒回滚丢粮（缺陷A P1）已修复并独立复测 PASS。
- **残余边界（不夸大）**：W3-04 的独立重演已接入冻结 `_replay_agronomy_v3` 与可信初始 v4 粮仓链；W1 随机 seed/旧 W3-01 入口仍是锚来源；W3-01/02 旧域事实只经结构校验，W3-03 有效配工/成熟收获等旧锚与 `_replay_agronomy_v3` 未覆盖旧域字段不在本步认证闭环；无密码学签名；独立 QA PASS 不等于用户或 W3 整体验收。
- **当前停点**：W3-04 文档已同步至双审 PASS、提交 `4a9e075`、待用户抽检；W3-03/W3-04 从未声明用户验收；W3-05～09 尚未实现；未打 `n1-w3`、未合并/推送。

## 13. W3-05 / W3-06 v6 独立设计/测试复审最终记录（2026-12-27）

- **范围**：W3-05「膳食营养与缺粮后果」、W3-06「畜禽」的 v6 简化规则层（W3-07 v1 已实现并经独立双审 PASS、仍待用户验收；W3-08～09 尚未实现；本节不等同用户验收）。
- **独立复审链**：首轮设计/测试双审 FAIL → 开发两轮修复（完整单时间线重演、月结幂等/日期/阶段守卫、v6 公开旧事务显式白名单、专用结构化错误码）→ 设计复审第二轮发现真实 `stocktake` 绕过 FAIL → 修复 → 设计复审第三轮 PASS；测试复审第二轮 PASS、第三轮定向复核 PASS。最终两份复审均无残留 P0/P1/P2 阻断。
- **关键核验**：真实 `kind="stocktake"` 盘亏/盘盈/盘平与 `store/withdraw/earmark/settle_month` 等在写入前拒 `V6_EXTERNAL_OLD_TXN_FORBIDDEN`，快照/双账/库存/RNG/clock/rules 逐字不变；合法旧操作与 `set_livestock` 正常。`settle_month_block` 先校验 `d==30`/合法年月（`V6_SETTLE_DATE_INVALID`），正确已结日期才幂等空操作；部分已结回滚，状态不变。独立种子 271828 混合历史 7 时点恢复 canonical 一致、续跑一致；42 个篡改负例全拒。
- **独立实测计数（现行）**：W1 223/0；W2-01～06 60/99/103/102/150/64 均 0 失败；W3-01 352/0；W3-02 613/0；W3-03 449/0；W3-04 334/0；旧 11 套合计 **2549/0**；W3-05 **106/0**（exit 0，日志 SHA-256 `8fe45b9eddfb95691ba0d09420389a097dcb8b3c2ddebe828a64801c9e98e7ba`）；W3-06 **126/0**（exit 0，日志 SHA-256 `5d87931b7c6c0d7a8a2aa70b98c422d0b29eb0da718150a7ae022d507f2b6b2d`）；全部 13 套合计 **2781/0**（exit 0）。主代理另独立运行 W3-05 106/0、W3-06 126/0；历史快照 W3-06 曾为 119/0，已由保留 demander 修复后的 126/0 取代。
- **当前状态**：W3-05/06 实现已完成、独立设计/测试复审 PASS、**待用户抽检/验收**；工作区实现/数据/schema/测试/证据尚未提交；W3-07 已实现并经独立双审 PASS、待用户验收；W3-08～09 设计定稿已确认、尚未实现；未打 `n1-w3`、未合并/推送。

## 14. W3-07 独立设计复审与独立运行态测试复审最终记录（2026-12-27）

- **范围与结论**：W3-07「水利工程」v1 规则层；独立设计复审（`w3-04-design-fb`）第二轮 **PASS**、独立运行态测试复审（`w3-04-test-fb`）第二轮 **PASS**，无残留 P0/P1。二者均独立复跑并核对证据，不等同用户验收；W3-03 产量接入仍为只读契约/未来版本钩子，W3-08/09 尚未实现。
- **实测计数**：W3-07 自测 **209/0**；旧 13 套 **2781/0**（W1 223、W2-01～06 60/99/103/102/150/64、W3-01 352、W3-02 613、W3-03 449、W3-04 334、W3-05 106、W3-06 126）；合计 14 套 **2990/0**，均 exit 0；Capture `failed=0`、exit 0。
- **证据 SHA-256**：`w3_07_test_output.txt` `13e30411a52fd94f0d2f6302c2fd272be7d1fc004eaf397aab1ea1368cad56b0`；`w3_07_capture_output.txt` `5323a00e111ab2ada41367f7deecf89b548475ba1f610f5e3f501e00273c7789`；`w3_07_evidence.json` `21d96c742ac2cabb6f3ca78c2020103763137ae017be6b4c62545eb7110cc031`；`w3_07_summary.md` `e62798e507a1c844183fabe77404d5c5b32e9d90cfc65cbcf68cd400b1d717e8`。隔离重跑生成的 JSON/摘要与仓库文件逐字一致；`table_hash=7134788bdb7c4c805a1b8b025c7eb7d7b7fba389580742da01cd46bb22eb0d84`、`waterworks_hash=9b86678c8d3e4a668de943f74a890d9fb816a5d2816ad2973e49cc0dd6c78488`。
- **首轮 FAIL 的定向修复**：设计复审 3 P1+1 P2：① v7 公开 `withdraw(general/engineering)` 被拒并零副作用，工程粮仅受控内部岁修/新建支取并记预算；② 初值受益地块必须非空/无重复/同区/存在且可耕，否则 `WATERWORKS_INITIAL_PLOTS_INVALID`；③ 每个活动地区至少 1 项初始资产（`WATERWORKS_INITIAL_ASSETS_MISSING`），空资产/空批次返回专用错误不崩溃；④ 文档如实披露 `_general_available` 依赖 GranaryV4 内部只读 `_g/_balance`，属非公开 ABI。测试复审 1 P0：公开 `labor_allocate` 伪造保留 `demander`（`w3_07_waterworks/water_corvee`、`w3_07_waterworks/water_construction`、`w3_06_livestock/pasture_herding`）曾返回 ok=true 并写事实、随后快照无法 clone/重演；现 v7/v6 在写入前整笔拒 `V7_RESERVED_DEMANDER_FORBIDDEN`/`V6_RESERVED_DEMANDER_FORBIDDEN`、零副作用，只有受控内部上下文可生成保留工日。
- **独立复核证据**：测试复审在 `%TEMP%` 隔离项目副本重跑 capture/测试并对四份证据哈希核对一致；三类原始伪造、混入普通 demand 的混合请求、保留名 + 非内部 use、v6 侧同攻击均被拒且整快照（双账/RNG/时钟/哈希）逐字不变，拒绝后 clone 与正常岁修/岁牧/膳食继续成功；非保留名仍正常可 clone；设计复审独立探针确认公开 withdraw 拒绝、非耕地/缺资产拒载、混合 demands 整笔拒绝，内部岁修/新建正常。单时间线混合历史、迁移隔离、篡改矩阵、预算封顶与幂等、失修决口路径均经独立探针核验。
- **残余边界（不夸大）**：W3-03 生产路径尚未接入水利产量修正（本轮仅只读受益查询与契约）；W3-01 无跨调用统一排程；W3-04 需求保护/工程预算由 W3-07 自限；`_g/_balance` 非公开 ABI；W3-08/09 未实现/未运行；AC-11 三年矩阵未运行；无密码学签名；独立复审 PASS 不代表用户或 W3 整体验收。
- **当前停点**：W3-05/06、W3-07 规则层已实现并经独立双审 PASS，均待用户验收；W3-08/09 按已确认定稿尚未实现；所有工作区改动未提交、未打 `n1-w3`、未合并/推送。
