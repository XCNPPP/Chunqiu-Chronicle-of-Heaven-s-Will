# S04 报告：离线规则脑跑完一个真实年（年度摘要 / 时间线 / 确定性 / 读档续跑）

- 日期：2026-12-29｜分支：`n1-lean`｜开工时 HEAD：`e5f91d6`（lead 提交 factory 后；S03 已先提交为 `9ff1e53`，本步骤未 commit / 未 push / 未切分支 / 未 git clean）
- 状态：**DONE**（全部 DoD 实测通过；无阻断）
- 分工说明：按 lead 指定，`timeline_view(limit)` 与年度摘要实现为 `ai/` 内只读 helper（接收 session 或 snapshot 纯字典，输出深拷贝纯 JSON），**未改任何 S02 文件**（core/readmodel/w4/economy/ui/旧测试）；未触碰 S03 并行文件；未跑 `tests/run_lean_m1_ui_tests.gd`。

## 1. 新增 / 改动文件（仅新增，无旧文件修改）

| 文件 | 行数 | 作用 |
| --- | --- | --- |
| `N1_灰盒/godot/scripts/ai/n1_offline_brain.gd` | 194 | 纯确定性离线规则脑；只读 `session.read_model(...)`，只经 `gateway.submit(actor, req)` 提交 |
| `N1_灰盒/godot/scripts/ai/n1_year_summary.gd` | 924 | 只读 helper：`key_state` / `build_year_summary` / `summary_from_snapshot` / `timeline_view` / `timeline_from_snapshot` / `canonical` |
| `N1_灰盒/tests/run_n1_offline_year_tests.gd` | 525 | S04 测试（112 断言，`RESULT n1_offline_year_tests pass=112 fail=0 total=112`，exit 0） |
| `N1_灰盒/tests/run_lean_m1_year.gd` | 164 | CLI 入口（seed 参数 / 时间线 / 摘要 JSON 输出） |
| `N1_灰盒/docs/N1_收口_降本增效/evidence/M1/S04/` | — | 证据：三种子日志 + 年末摘要 JSON + 测试日志 + 回归日志 + `README.md` |
| 本文件 `evidence/M1/S04_report.md` | — | 报告 |

临时探针 `tests/_probe_s04*.gd`（4 个）已全部删除；测试的临时快照写在系统 temp 目录并已删除。
工作区其余改动（`ui/*`、`n1_ui_reader.gd`、S03 证据、`*.uid` 等）属 S03 / lead / 引擎生成，与本步骤无关。

## 2. 离线脑（确定性规则）

- 决策时点：在每日 `session.run_day()` **之前**调用 `brain.on_day(session, gateway)`；仅当 read_model 的 `clock.day == 1` 且 `clock.month ∈ {1,4,7,10}` 时决策（`decision_days=4` 实测）。每年提交上限 `YEAR_MAX_INTENTS = 4`（策略实际最多 3 条/年）。
- 只读事实：`session.read_model(["meta","clock","headline","granary","finance"])`（只读视图）。脑内只有两个「本次运行内」保护字典 `_submitted_request_ids` / `_year_counts`（防同一运行内重放与年度上限，不写任何规则状态）。
- 策略（全部由真实事实驱动，无 seed 分支、无硬编码拒绝）：
  1. 岁首 1/1 税政：`国库现金*10 < 民间现金合计*3` 且现行税政未处于加压档 → `tax_policy_set`，`poll_per_adult_qian=2`、`household_qian=8`。
  2. 季首 4/7/10 月 1 日减免：规则层已宣告 `distress.active==true` → 对私库现金最薄的地区（并列取 region_id 升序最小者）提交 `tax_waiver_apply`：`tax_type=poll_household`、`waive_bp=3000`、`year`、`month`。
  3. 秋末 10/1 递延：`粮仓总库存*10000 < 总仓容*5180`（跌破 51.80%）→ 对同一地区提交 `tax_defer_apply`：`month=12`、`defer_months=1`（规则限定 `month+defer_months<=12`，故该边界申请由规则层裁决）。
- 信封与 ID：`request_id = client_key = offline:<seed>:<year>:m<month>_<tag>`（tag ∈ policy / waiver / defer），仅含 `[A-Za-z0-9_.:-]`，满足 `n1_intent_gateway._valid_request_id` 长度与字符集，确定性可复现；同 run 内不重复 → 无意外幂等重放（三 seed `idempotent_replays=0`）。
- actor：`"offline"`（网关白名单 + 规则 intent_specs 的 `allow_actors=["offline","ai"]` 内）。
- payload 字段以 `w4_min_session.intent_specs()` 实际 schema 为准（`client_key` 必需；税政 `poll_per_adult_qian/household_qian`；减免 `region/tax_type/year/month/waive_bp`；递延 `region/tax_type/year/month/defer_months`）。
- 提交返回的真实回执（含 rejected）由 `on_day` 返回在 `submitted` 里并深拷贝，**不抛异常、不重试**，下一日继续推进。

## 3. 年度推进与时钟语义

- 实测：`GameClock.DAYS_PER_YEAR = 360`（12 月 × 30 日）。从 `build_wired_default(seed)` 的 `-770-01-01`（days_elapsed=0）逐日 `session.run_day()` 360 次后：clock = `-769-01-01`，days_elapsed = 360，`finished = false`（end_year=-768）。
- 每次循环 = `brain.on_day` 1 次 + `session.run_day()` 1 次；`days_run = end.days_elapsed - start.days_elapsed = 360`。
- W4 的 `run_day()` 返回 `{ok,...}` **不含 `year_finished` 字段**（测试 T15 断言其不存在）；规则层无此事件，因此摘要/时间线不伪造年结事件；年界只按 days_elapsed=360 与 clock.year `-770 → -769` 判定（写进 `known_limitations`）。

## 4. 三种子实测（CLI，真实数据）

命令：`& $godot --headless --path N1_灰盒 --script res://tests/run_lean_m1_year.gd -- --seed=<N> --json-out=<evidence>/year_seed<N>.json`

| seed | days_run | clock 起→止 | submitted | accepted | rejected | replays | treasury_cash | private_total | granary(总/容量) | treasury_grain_he | arrears | fee_sink | policy(poll/household/land_rent_bp a) | exit |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 42 | 360 | -770-01-01 → -769-01-01 | 1 | 1 | 0 | 0 | 395987 | 600000 | 118550 / 230000 | 0 | 63832 | 4013 | 2 / 8 / 1000.0 | 0 |
| 7 | 360 | 同上 | 1 | 1 | 0 | 0 | 395987 | 600000 | 118550 / 230000 | 0 | 63832 | 4013 | 2 / 8 / 1000.0 | 0 |
| 2026 | 360 | 同上 | 2 | 1 | 1 | 0 | 395987 | 600000 | 118375 / 230000 | 0 | 63832 | 4013 | 2 / 8 / 1000.0 | 0 |

- 起始状态（三种子同）：treasury_cash_qian=200000、private_cash_qian_total=800000、granary total_stock=230000（regions 各 120000/110000）、policy poll=1.0 / household=5.0、distress.active=false、tax_arrears_total=0。
- 三 seed 共同变化：`tax_policy_set` rcpt-000001（-770-01-01 tick 0，status=effective，code=OK）→ policy.poll_per_adult_qian 1→2、household_qian 5→8；年末 distress active=true streak=2 last_ratio_bp=0 corvee_bp=9000 private_vitality_bp=9000、corvee_adult_males_year_start qin_qixi 1030→1085 / qin_weibei 804→848、财政账本 195 行（monthly_poll_assess 96 / monthly_poll_collect 96 / corvee_lock_year 2 + tax_policy_set 1）。
- 三 seed 均 `key_changes=18`、`causes=18`（现金类、粮仓、税政、欠税、民心等真实 diff 逐项对应）。
- 差异：seed 42 与 seed 7 年末关键字段完全一致；seed 2026 与 42/7 的真实差异 = 粮仓 total_stock 118375 vs 118550（2026 年灾害条数 6 vs 4）以及多 1 条被拒递延回执（这两项是天气/灾害与粮仓压力的真实规则结果，非人为改结果）。

### 拒绝用例（真实规则裁决）

- seed 2026：2026 真实事实驱动 10/1 决策日粮仓压力条件成立 → 提交 `tax_defer_apply`（`month=12, defer_months=1, region=最薄私库地区`），规则层 W4-01 以 `W4_DEFER_TARGET_INVALID` 拒绝，网关透传：
  - 回执 `rcpt-000002`，`request_id=offline:2026:-770:m10_defer`，tick `days_elapsed=270`，日期 `-770-10-01`，`status="rejected"`，`ok=false`，`code="W4_DEFER_TARGET_INVALID"`，`message="defer_months 必须 1..3 且 month+defer_months<=12"`，`source="gateway"`。
  - 系统继续：仍然 360 天跑完（days_run=360），年末摘要 `rejected_intents=1`、`rejected_receipt_ids=["rcpt-000002"]`、`by_status={effective:1, rejected:1}`；时间线含被拒事件（who=offline / who_label=offline_ai / status=rejected / code=W4_DEFER_TARGET_INVALID）。无异常、无卡死、无重试。
- seed 42 / 7：m10 时点粮仓未跌破 51.80% 门槛，不提交递延；m4/m7/m10 时点规则层 `distress.active` 尚未为 true（年末才 active），不减免；因此各只有 1 条税政 accepted。

## 5. 年末摘要（`schema=n1_year_summary_v1`）

- 顶层字段（实测）：`schema, ok, seed, nation_id, year(-770), days_run, span{start_days_elapsed, end_days_elapsed, starting_state_provided, start_clock, end_clock}, starting_state, ending_state, intents_submitted, first_submissions, idempotent_replays, accepted_intents, rejected_intents, accepted_receipt_ids, rejected_receipt_ids, receipts{total, first_submissions, idempotent_replays, by_status, by_kind, by_kind_summary, receipt_ids, rejected, items}, rejected_receipts, key_changes, causes, known_limitations, timeline_summary{receipt_events, note}`。
- `starting_state` / `ending_state` 字段（`key_state`）：`seed, nation_id, clock{year,month,day,days_elapsed,start_year,end_year,finished}, treasury_cash_qian, treasury_grain_he, cash_fee_sink_qian, external_sector_cash_qian, tax_arrears_total, private_cash_qian_by_region(排序), private_cash_qian_total, policy(完整税政，排序), distress{active,corvee_bp,last_ratio_bp,private_vitality_bp,streak}, corvee_adult_males_year_start(按年→地区), granary{total_stock,total_capacity,regions{rid:{stock,capacity}}}, fiscal_ledger_seq, w3_core_ledger_fact_seq, receipts_count, next_receipt_no`。
- `receipts`：`total / first_submissions / idempotent_replays / by_status / by_kind{kind:{first_submissions,replays,accepted,rejected,receipt_ids,request_ids}} / by_kind_summary(排序数组) / receipt_ids / rejected / items`；首提与幂等重放分开计数（`accepted_intents = first_submissions 且 ok==true`；`replays = idempotent_replay==true` 不计入 accepted）。
- `key_changes`：逐项 `{key, label, from, to, delta, direction, unit}`，只来自 `starting_state` vs `ending_state` 的真实 diff（无 starting_state 时为空数组，不脑补）。
- `causes`：与 `key_changes` 同序一对一，`{key, label, family, ref_type, receipt_ids, fiscal_ledger{kinds,seq_first,seq_last,count}, w3_core_ledger{kinds,fact_id_first,fact_id_last,count}, reason_field, note}`：
  - `policy.*` → `ref_type=fiscal_ledger`、`reason_field=provided`，回执 `["rcpt-000001"]`，`kinds={tax_policy_set:1}`；
  - `granary.total_stock` / 分区库存 → `ref_type=w3_core_ledger`、`reason_field=provided`，kinds 含 `spoilage_loss/withdrawal/disaster/relief_refill_shortfall`；
  - `corvee_adult_males_year_start.<rid>` → `ref_type=fiscal_ledger`、`reason_field=provided`，kinds 含 `corvee_lock_year`（锁定字段）；
  - `treasury_cash_qian` / `cash_fee_sink_qian` / `external_sector_cash_qian` / `private_cash_qian_*` / `tax_arrears_total` / `distress.*` → `ref_type=fiscal_ledger`，kinds 为 `monthly_poll_collect/monthly_poll_assess` 等，**`reason_field="字段未提供"`**（财政账本行只带 region/ym 定位字段、不带金额；未伪造原因字段）。
- 确定性：摘要中无墙钟时间戳、无 UUID、无随机数（测试用 ISO 时间戳正则扫描为 null）；全部为确定序号与规则派生数。
- 从快照重建（口径）：
  - `summary_from_snapshot(snapshot, starting_state, options)` / `build_year_summary(snapshot_dict, ...)`：只读纯字典，重建 `ending_state`、该年窗口内的 receipts 汇总、key_changes/causes；**给了 starting_state 时** key_changes 可算；不给 starting_state 时 `starting_state={}`、`key_changes=[]`、`causes=[]`（不伪造），`ending_state` 与 receipts 仍正确。实测：`summary_from_snapshot(snap42, start42, {"year":-770})` canonical == 原摘要（T95/T100）；无 starting_state 的摘要 days_run=360、accepted=1、ending_state 等值（T97–T99）。
  - `timeline_view(snapshot_dict, limit)` == `timeline_view(session, limit)`（T91）。
  - 时间窗：起始 = `starting_state.clock.days_elapsed`（无则按年界），终点 = `ending.clock.days_elapsed`；`days_run = 终点-起点`（续跑段 270→300 即 30 日，T104/T109）。

## 6. 时间线（只读 helper `YearSummary.timeline_view(source, limit=50)`）

- 事件源（不捏造）：① `receipts` 的回执事件（`source="gateway_receipt"`，`who=actor`（offline）+ `who_label="offline_ai"`，`kind` 为意图 kind，`status`/`code`/`message`，`receipt_id/receipt_no/request_id/actor/tick`，`detail=effect 等深拷贝`，摘要文本含日期[tick]、kind、actor/who_label、status、code、effect 关键字段）；② 财政账本（`fiscal_view.last_ledger_entries`）里的**系统**账本行（`source="rule_ledger"`，`who="system"`、`who_label="系统账本"`、`status="recorded"`、`code="LEDGER"`、`ledger_seq`、`detail=账本行深拷贝`、tick 由 year/month/day 换算）；不在时间线里重复列出 intent 自己产生的三种账本行（`tax_policy_set` / `tax_waiver_apply` / `tax_defer_apply`，它们由回执事件代表）。
- 排序：按 `days_elapsed` 升序；同日回执在前、系统账本在后；同类保持原始顺序；`seq` 为全局序号 1..total（截断后仍保留全局 seq）。
- 截断：`limit>0` 且 `total>limit` 时取**最新** limit 条，`truncated=true`、`truncated_count=total-limit`；`limit<=0` 不截断（返回全部）。返回 `{schema:"n1_timeline_v1", ok, total, returned, limit, limit_unlimited, truncated, truncated_count, order, truncation_policy, receipt_events, system_events, items}`。
- 深拷贝：session/snapshot 来源先深拷贝，调用方修改返回结果不影响再次读取（T90）。
- 实测规模：seed 42 total=195（1 回执 + 194 系统账本）；seed 7 = 195；seed 2026 = 196（2 回执含 1 被拒 + 194 系统账本）。系统事件 kind：`monthly_poll_collect` 96、`monthly_poll_assess` 96、`corvee_lock_year` 2。
- CLI 打印：默认取全量时间线，打印**全部回执事件** + **最近 N 条（`--timeline=N`，默认 12）系统账本事件**；完整时间线由 `timeline_view` 提供。

## 7. 测试与回归结果（全部实测）

| 命令 | 结果 | 退出码 | 日志 |
| --- | --- | --- | --- |
| `run_n1_offline_year_tests.gd` | `RESULT n1_offline_year_tests pass=112 fail=0 total=112` | 0 | `S04/run_n1_offline_year_tests.log` |
| `run_lean_m1_year.gd -- --seed=42` | `LEAN_M1_YEAR RESULT ok=true seed=42 days_run=360 accepted=1 rejected=0` | 0 | `S04/year_seed42.log` + `.json` |
| `run_lean_m1_year.gd -- --seed=7` | `LEAN_M1_YEAR RESULT ok=true seed=7 days_run=360 accepted=1 rejected=0` | 0 | `S04/year_seed7.log` + `.json` |
| `run_lean_m1_year.gd -- --seed=2026` | `LEAN_M1_YEAR RESULT ok=true seed=2026 days_run=360 accepted=1 rejected=1` | 0 | `S04/year_seed2026.log` + `.json` |
| `run_lean_m1_year.gd`（无参数，默认 42） | `LEAN_M1_YEAR RESULT ok=true seed=42 days_run=360 accepted=1 rejected=0` | 0 | `S04/year_default_seed42.log` |
| `run_w4_01_tests.gd` | `W4-01 RESULT passed=621 failed=0 total=621` | 0 | `S04/regression_run_w4_01_tests.gd.log` |
| `run_w1_tests.gd` | `== W1 合计：223 通过，0 失败 ==` | 0 | `S04/regression_run_w1_tests.gd.log` |
| `run_lean_smoke.gd` | `LEAN-SMOKE RESULT passed=26 failed=0 total=26` | 0 | `S04/regression_run_lean_smoke.gd.log` |
| `run_n1_contract_tests.gd` | `N1-CONTRACT RESULT passed=89 failed=0 total=89` | 0 | `S04/regression_run_n1_contract_tests.gd.log` |

未运行 `tests/run_lean_m1_ui_tests.gd`（S03 并行，按 lead 要求跳过）。

`run_n1_offline_year_tests.gd` 112 条断言覆盖（T00–T111，部分合并）：fixtures 加载；脑源码静态只读扫描（禁止 `w4_request(`/`_w4`/`run_day(`/`fiscal_v1`/`granary_v4`/`RandomNumberGenerator`/`randi(`/`randf(`/`Time.`/`OS.`/`snapshot(`/`N1LiveSession`/`record_receipt`/`attach_handlers`/`call_handler`/`w4_session`/`FileAccess`/`HTTPRequest` 等；要求出现 `gateway.submit(` 与 `session.read_model(`）；一年 360 日真实推进与 clock / days_elapsed / 无 `year_finished` 字段；4 个决策日；Gateway 路径（Spy 包装 gateway 记录 submit 调用：次数 == receipts 数，actor 全为 offline，`request_id` 正则 `^offline:[0-9]+:-?[0-9]+:m[0-9]+_(policy|waiver|defer)$`，source 全为 `gateway`，kind 属真实三类，request_id 无重复，无 replay，年度提交 ≤4、总提交 ≤12）；摘要字段齐全 / year / known_limitations / 纯 JSON / JSON 往返 / 无 ISO 时间戳；key_changes 与 causes 数量一致、数值与独立读取的 `fiscal_view()`/`granary_read_view()`/`read_model().headline` 逐项一致；policy / 欠税 / corvee / 粮仓 / 现金类 cause 的 ref_type 与真实账本 kinds 一致、reason_field=字段未提供；seed 2026 拒绝回执 rcpt-000002 / tick 270 / -770-10-01 / code / 状态 / 系统继续 360 日；三种子差异；同种子两次 snapshot 与 summary 字节级一致（42 与 2026 各两次）；时间线升序 / 字段 / who / 来源 / 含回执与系统事件 / limit=0、limit=3 截断 / 深拷贝 / snapshot 与 session 一致 / 拒绝事件在时间线；快照重建摘要与时间线；JSON 转临时文件 → `N1LiveSession.from_snapshot` → 重挂 handlers/specs + `N1IntentGateway.create` → 续跑对比连续路径（seed 42：330→360 续 30 日；seed 2026：270→300 续 30 日跨 m10 决策与拒绝）；临时文件删除。
- 注意：`from_snapshot` 恢复出的 session 需重新 `W4MinSession.create(session)` → `attach_handlers(module.handlers(), module.intent_specs())` → `N1IntentGateway.create(session)` 才能续跑（测试内已做，T101/T107）；恢复后回执编号继续（`rcpt-000002` 在续跑中产生，T110）。

## 8. 已知限制（同时写入摘要 `known_limitations`）

1. M1 仅覆盖 W4-01 三类 intent：`tax_policy_set` / `tax_waiver_apply` / `tax_defer_apply`；不涉及议事、官员任免、预算、托梦、外交。
2. W4 的 `run_day()` 返回值不提供 `year_finished` 事件；年界仅按 days_elapsed 360 与 clock.year（-770 → -769）判定，不伪造系统事件；`finished=false`。
3. 财政账本 `monthly_poll_collect` / `monthly_poll_assess` 行只带 region_id/ym 等定位字段，不携带金额字段（现金类变化的 `causes.reason_field="字段未提供"`）。
4. 减免策略只在决策日（4/7/10 月 1 日）且 `distress.active==true` 时触发；三种子实测该年内 distress 到年末才 active，故真实运行未触发免税 intent（代码路径已具备）；递延仅在粮仓跌破 51.80% 的 10 月决策日触发（seed 2026 触发并真实被拒）。
5. 时间线截断策略为保留最新 limit 条（全局 seq 保留），会丢弃较早事件；CLI 另把全部回执事件单独打印。
6. `timeline_summary` 只给 receipt_events 与说明，完整时间线需调用 `timeline_view(source, limit)`；时间线系统事件只来自财政账本 `last_ledger_entries`（W3 粮仓/人口账本不在时间线内，只在摘要 causes 里被引用）。
7. 快照重建的 `causes` 只能引用当前 `fiscal_view.last_ledger_entries` 与 W3 账本里仍可读到的行；不提供 `starting_state` 时 key_changes/causes 为空（不伪造）。
8. 脑的 `_submitted_request_ids` / `_year_counts` 仅为单次运行内保护，不是规则状态；读档续跑应新建脑实例（或在同一实例上继续同一年会继承计数上限）。种子数据：三 seed 的年末国库/民间现金/税政/欠税相同，仅粮仓与递延拒绝不同（真实规则输出，非人为制造）。
9. Godot headless 退出时 `ObjectDB instances leaked` / `resources still in use` 警告为引擎清理噪声；本步骤未修改引擎/工厂。

## 9. 协调事项

- 无「需主控协调」阻断项。
- 按 lead 分工：`timeline_view` / 年度摘要落在 `godot/scripts/ai/n1_year_summary.gd`（只读 helper），未改 S02 的 `core/n1_live_session.gd`、`readmodel/n1_read_model.gd` 等文件；本步骤对 `readmodel/n1_session_factory.gd` 只读调用（未改）。
- 本步骤未 commit、未 push、未切分支、未 git clean；临时探针 4 个已删；测试临时文件在 OS temp 并已删除。
- 未触碰 S03 的 `ui/*`、`tests/run_lean_m1_ui_tests.gd`、`tests/capture_lean_m1.gd`、S03 证据。
