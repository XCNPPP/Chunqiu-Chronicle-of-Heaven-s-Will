# W1 / S09 最小仓廪工程（N1-min）实现报告

状态：完成。实现与接线已落地，自测与回归全部通过；未触碰白名单外文件。

## 1. 修改 / 新建文件

| 文件 | 变更 | 说明 |
|---|---|---|
| `godot/scripts/w4/w4_works_min.gd` | **新建**（828 行） | S09 模块全部实现：意图、每日钩子、完工、ext、快照/恢复、只读投影 |
| `data/w4/w4_works_v1.json` | **新建**（13 行） | 常量表（与 M3/01 §2.2 的 key 与默认值一致） |
| `godot/scripts/economy/w4_session.gd` | 修改（+1 行） | 仅 `W4_EXT_MODULES` 追加 `"works": "res://godot/scripts/w4/w4_works_min.gd"`（在 budget 与 destiny 之间） |
| `godot/scripts/readmodel/n1_session_factory.gd` | 修改（+68/−1 行） | 新增 M3 接线入口 6 个 + `_wire_m2(..., m3=false)` 参数；M2 旧入口语义/输出不变 |
| `godot/scripts/readmodel/n1_read_model.gd` | 修改（+23/−4 行） | works 顶层段（仅 works 模块存在时）、granary 容量加成、finance.works |
| `docs/.../evidence/M3/S09/impl_summary.md` | 新建 | 本报告 |

临时自测文件 `tests/_tmp_w1_selfcheck.gd` 与日志已删除，无残留；未写任何既有测试文件。

## 2. 关键实现

### 2.1 模块 API（`w4_works_min.gd`）
- `static func create(p_session) -> Dictionary` → `{ok, code, message, module}`；校验 session 为 N1LiveSession（含 w4_ext / clock_snapshot / fiscal_view / granary_read_view / record_rule_receipt / read_model），加载常量表；地区列表取自 `fiscal_view().private_cash_qian_by_region` 的 key（排序）。
- `func bind_deps(deps) -> Dictionary`：注入 `_budget`（`out["budget_module"]`）。缺预算时 `works_start` 报 `WORKS_BUDGET_UNAVAILABLE`。
- `func public_works_remaining(region_id) -> int`：委托 `_budget.public_works_available(region_id)`。
- `func intent_specs()`：单条 `works_start`，actor `["ai","offline"]`，payload schema `{region_id:string, project_type:enum[granary], client_key:string<=64}`，additionalProperties=false。
- `func handlers()` → `{"works_start": Callable(self,"_handle_works_start")}`；`handle_intent(actor,kind,payload,context)` 仅接受 `works_start`，否则 `WORKS_INVALID_KIND`。
- `func on_day(session) -> Dictionary`：每日钩子。
- `func apply_ext(w4_session, kind, args) -> Dictionary`：kind `grain_deduct` / `corvee_consume`。
- `func snapshot_state()` / `func restore_state(state)`：快照/恢复。
- `func read_model_fragment(sections=[]) -> Dictionary`：只读投影，返回 `{works, headline_extra}`（深拷贝）。

### 2.2 works_start 校验顺序（M3/01 §6.2）
payload 非字典 → `WORKS_INVALID_PAYLOAD`；actor 非 ai/offline → `WORKS_ACTOR_NOT_ALLOWED`；地区不存在 → `UNKNOWN_REGION`；project_type 非 granary → `INVALID_PROJECT_TYPE`；client_key 空或 >64 → `WORKS_INVALID_PAYLOAD`；**模块级幂等**（在状态相关校验之前）：同 client_key 同 digest（`"works_start|"+rid+"|"+project_type`）→ 幂等回放（`ok:true code:WORKS_STARTED status:submitted effect.idempotent_replay=true`，不重复扣款/扣粮/写状态）；同 key 不同内容 → `IDEMPOTENCY_CONFLICT`；日期窗口 day ∈ [1,15] 否则 `WORKS_WINDOW_CLOSED`；该地区有在建 → `ALREADY_ACTIVE`；level ≥ max_level(3) → `MAX_LEVEL`；`_budget == null` → `WORKS_BUDGET_UNAVAILABLE`；`public_works_available < 200` → `INSUFFICIENT_BUDGET`；`treasury_grain_he < 120` → `INSUFFICIENT_GOODS`。

成功流程（原子性）：先 `_budget.claim_public_works(rid, 200, "public_works", "works_start", ...)`（不另扣现金），再 `session.w4_ext("works","grain_deduct",{region_id, amount_he:120})` 扣 `fiscal_v1.treasury_grain_he`（经 `apply_ext` 在全新实例上执行、不写模块自身状态、不碰其他容器）；任一步失败不写模块状态（预算认领失败/国库粮不足均在提交前拒绝）。成功写 active 项目（project_id `wrk-<序号>`、level_target=level+1、work_done=0、work_required=60、status="active"、started_tick）、ledger `works_start`、idem 记录；返回 `{ok:true, code:"WORKS_STARTED", status:"submitted", message, effect, before, after, result}`。effect 含 `cost_budget_qian`、`cost_grain_he`、`work_required`、`budget_claim{category:"public_works", claimed_qian, available_after}`、`grain_deduct{account:"fiscal_v1.treasury_grain_he", amount_he, treasury_grain_after, ledger_seq}`、`level_before/level_target`、`started_tick`。

### 2.3 on_day 力役推进
- 跨年：只重置年度性临时量 `_last_year`（levels/active/work_done/capacity/ledger/events/idem 跨年保留）。
- 无在建直接 `{ok:true}`。
- 仅 `fiscal_view().policy.corvee_months` 中的月份（1、2、10、11、12）请求力役；农忙月不调用 `w4_ext`、不写任何状态（`W4_WORKS_SEASON_CLOSED` 在 ext 层兜底）。
- 对每个在建地区：`session.w4_ext("works","corvee_consume",{region_id, days: remaining})` → `w4_session._corvee_consume_for_works(rid, days, "granary")` → `FiscalV1.corvee_consume_for_works`（真实规则：年度额度=成年男*30、月度额度=成年男*4，成人按真实地区数据计算）；`granted_days > 0` 才累进 `work_done += granted_days`（不白送）；`W4_WORKS_SEASON_CLOSED` / `W4_CORVEE_NOT_ELIGIBLE` 视为跳过，其余错误冒泡 `{ok:false, code}`。
- 每次推进写 ledger `works_progress`（granted_days/requested_days/work_done/work_required/w3_bridge_id/w3_request_id）。
- `work_done >= work_required` → `_complete`：level+1（上限 3）、`capacity_bonus[rid] += 600`（只存 works 状态，不改 W3 capacity_he）、清空 active、写 events `works_completed`（含 receipt_id、tick、text）、写 ledger `works_completed`、通过 `session.record_rule_receipt("works_completed","WORKS_COMPLETED",...)` 生成系统 receipt（actor="rule"→ 系统回执）。active 已清空，后续 on_day 不会重复完工。

### 2.4 apply_ext
- `grain_deduct`：args `{region_id, amount_he}`（正整数）；地区须存在于财政 `private_cash_qian_by_region`，否则 `UNKNOWN_REGION`；国库粮不足 → `INSUFFICIENT_GOODS`（不扣）；扣减 `treasury_grain_he` 并 `FiscalV1._append_ledger(state,"works_grain_deduct",...)`；返回 `{ok:true, code:"OK", treasury_grain_before/after, seq}`。参数非法 → `WORK_EXT_BAD_ARGS`。
- `corvee_consume`：args `{region_id, days}`；委托 `w4_session._corvee_consume_for_works(rid, days, "granary")`；透传 `granted_days / quota_* / shortfall_days / w3_bridge_id / w3_request_id`。
- 其他 kind → `WORK_EXT_UNKNOWN_KIND`。

### 2.5 快照 / 恢复
- 快照：`modules.works.works_v1 = {schema_version:1, region_ids, levels, capacity_bonus, active_by_region, ledger, events, next_seq, next_project_seq, idem}`（另 `modules.works` 由模块宿主统一带 `kind` 等元信息）。整数 JSON 往返后由 `_intify_all` 归一（float 整值 → int），快照文字前后一致。
- restore 校验（全部通过才一次性提交，坏数据拒绝 `ok:false` 且不改状态）：缺 `works_v1` → `MISSING_WORKS_STATE`；非字典/类型/地区缺失重复/levels 越界/capacity_bonus ≠ level*600/active 字段非法/ledger seq 不连续/events 非数组/next_seq ≠ ledger.size()+1/idem 非字典 → `WORKS_STATE_CORRUPT`；`schema_version != 1` → `WORKS_STATE_VERSION`。active 的 work_done 0..work_required、work_required 与当前常量一致。next_project_seq 取快照值与 ledger/events 中已出现 `wrk-N` 最大序号+1 的较大者。
- 读档不重扣（预算/国库粮不进 works 快照，由各自容器恢复）、不重算完工（levels/capacity 直接恢复）；可续建（active 保留 work_done）；续完（恢复后 on_day 继续推进至完工）。

### 2.6 只读投影（ReadModel）
- `works` 段（仅 works 模块片段存在时出现）：`available`(true)、`source:"real_rules"`、`schema_version`、`levels_by_region`、`capacity_bonus_by_region`、`active`（列表）、`active_by_region`、`public_works_remaining`、`granary_capacity_bonus_by_region`、`constants`、`ledger_count`、`events_count`、`last_event_seq`、`idempotency_keys`；全部 `duplicate(true)`，不暴露编辑入口。
- `granary` 段：works 可用时追加 `granary_capacity_bonus_by_region`（不改 `regions[].capacity` 原值）。
- `finance` 段：works 模块片段存在时加 `finance.works`（深拷贝；不可用时 `_unavailable`）。
- `headline`：追加 `works_capacity_bonus_total_he`、`works_public_works_remaining_qian_total`、`works_active_count`。
- M2 旧行为不变：M2 会话未接 works，ReadModel 无顶层 `works` 段、`available.works=false`、granary/finance 无新键（自测已核对）。

### 2.7 工厂接线（`n1_session_factory.gd`）
- `const WORKS_MODULE_PATH`；`_wire_m2(session, seed, nation_id, full=false, m3=false)`：m3=true 时 defs 追加 works（key `works_module`，code `WORKS_MODULE_FAILED`）→ attach 顺序 officials → budget → works（→ destiny → ai，full 时）→ gateway；works attach 成功后调用 `bind_deps({"session": session, "budget": out.get("budget_module")})`。
- 新入口：`build_wired_m3(fx, seed, nation_id, full=false)`、`build_wired_m3_default(seed, nation_id)`、`build_wired_m3_full(fx, seed, nation_id)`、`build_wired_m3_full_default(seed, nation_id)`、`restore_wired_m3(snapshot, fx, full=false)`、`restore_wired_m3_default(snapshot, full=false)`。M2 旧入口（build_wired_m2* / restore_wired_m2*）不传 m3，语义与输出键不变（无 `works_module`）。
- `_wire_m2` 返回键含 `works_module`（M3 时）；gateway 由 `attach_module` 自动发现 works 的 intent_specs/handlers。

## 3. 验证命令与结果

环境：`$P = "D:\AI做游戏\春秋战略游戏\N1_灰盒"`，`$G = "D:\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe"`（Godot v4.7.2.stable）。

**语法检查**（exit 0，全部无 SCRIPT ERROR / Parse Error）：
```
& $G --headless --path $P --check-only --script res://godot/scripts/w4/w4_works_min.gd            # exit 0
& $G --headless --path $P --check-only --script res://godot/scripts/readmodel/n1_session_factory.gd  # exit 0
& $G --headless --path $P --check-only --script res://godot/scripts/readmodel/n1_read_model.gd        # exit 0
& $G --headless --path $P --check-only --script res://godot/scripts/economy/w4_session.gd             # exit 0
```

**临时自测**（`tests/_tmp_w1_selfcheck.gd`，用 Godot headless 运行；已删除）：`TMP-W1-SELFCHECK passed=72 failed=0`，exit 0。覆盖：
- M3 工厂 build（`build_wired_m3`）ok；attach 顺序 officials→budget→works（再 destiny→ai）；`works_module` 存在且 gateway 识别 `works_start`（intent_specs 含 kind、handlers 含 `works_start`）。
- works_start 成功：`ok:true status:"submitted" code:"WORKS_STARTED"`；国库粮 −120、预算 public_works 可申领 −200；财政现金（treasury_cash / private_cash）不变；active `work_done=0, work_required=60`；receipt/effect 含扣款/扣粮/额度字段。
- 幂等回放不重复扣（`effect.idempotent_replay=true`，粮/预算/active 不变）；同 key 不同内容 `IDEMPOTENCY_CONFLICT`；非法 payload / 非 ai actor / `UNKNOWN_REGION` / `INVALID_PROJECT_TYPE` / `ALREADY_ACTIVE` 拒绝且不改状态。
- `run_day()` 当日推进（真实力役规则下首月额度可一次授予 60 工日）：完工后 level=1、capacity_bonus=600、active 清空、events 仅 1 条 `works_completed`、系统回执 1 条 code `WORKS_COMPLETED`；后续多日不再重复完工/重复回执。
- 只读投影：`read_model.works.available=true, source="real_rules"`，含 `active/levels_by_region/capacity_bonus_by_region/public_works_remaining`；`granary.granary_capacity_bonus_by_region` 600；`finance.works`；`headline.works_capacity_bonus_total_he=600`；投影为深拷贝。
- M2 旧行为：`build_wired_m2` 会话 `read_model` 无顶层 works 段、`available.works=false`、granary/finance 不含新键。
- 快照：`modules.works.works_v1` JSON 往返一致；`restore_wired_m3`（含 JSON 往返快照）成功、重建后状态相等、可续建（中途快照后 run_days 继续完工）；坏 `schema_version=99` 恢复被拒（fail-closed）。
- 拒绝码：day 16 `WORKS_WINDOW_CLOSED`；预算不足（先占 1100 后可用 100）`INSUFFICIENT_BUDGET` 且状态不变；国库粮 100 时 `INSUFFICIENT_GOODS` 且不扣粮；`w4_ext("works","grain_deduct",...)` 超额扣粮拒绝 `INSUFFICIENT_GOODS`；`run_days` 在 w4_ext 之后与快照恢复（journal 重演）均 ok。

**回归（全部 exit 0，无失败、无计数变化；日志在 %TEMP%，未入库）**：

| 测试 | 结果 | 期望 |
|---|---|---|
| `run_lean_smoke.gd` | `LEAN-SMOKE RESULT passed=26 failed=0 total=26` | 26/0 |
| `run_w4_01_tests.gd` | `W4-01 RESULT passed=621 failed=0 total=621` | 621/0 |
| `run_n1_budget_tests.gd` | `N1-BUDGET RESULT passed=88 failed=0 total=88` | 88/0 |
| `run_n1_contract_tests.gd` | `N1-CONTRACT RESULT passed=89 failed=0 total=89` | 89/0 |
| `run_n1_module_host_tests.gd` | `N1-MODULE-HOST RESULT passed=41 failed=0 total=41` | 41/0 |
| （附加）`run_n1_m2_full_wiring_tests.gd` | `M2-FULL-WIRING RESULT passed=40 failed=0 total=40` | — |
| （附加）`run_n1_m2_integration_tests.gd` | `N1-M2 INTEGRATION RESULT passed=79 failed=0 total=79` | — |
| （附加）`run_n1_officials_tests.gd` | `N1-OFFICIALS RESULT passed=83 failed=0 total=83` | — |
| （附加）`run_n1_destiny_tests.gd` | `RESULT n1_destiny_tests pass=142 fail=0 total=142` | — |
| （附加）`run_n1_ai_tests.gd` | `RESULT n1_ai_tests pass=112 fail=0 total=112` | — |
| （附加）`run_n1_offline_year_tests.gd` | `RESULT n1_offline_year_tests pass=112 fail=0 total=112` | — |

命令形如：`& $G --headless --path $P --script res://tests/run_lean_smoke.gd`。

**git 自查**：`git status --short` 跟踪修改仅 `godot/scripts/economy/w4_session.gd`(+1)、`godot/scripts/readmodel/n1_read_model.gd`、`godot/scripts/readmodel/n1_session_factory.gd`，新建未跟踪仅 `godot/scripts/w4/w4_works_min.gd`、`data/w4/w4_works_v1.json`、以及 docs 下既有 M3 目录（他人的任务板/README 改动未触碰）。`git diff --stat`：3 个代码文件 +88/−5 行 + 新增 2 文件 841 行。未触碰 `*.gd.uid`、`后续修改方向参考/`、既有设计与测试。

## 4. 偏差 / 风险 / 待注意

1. **默认夹具国库粮为 0**：`data/w4/w4_fiscal_params.json` 的 `initial_treasury_grain_he=0`，且 `run_day()` 不会触发 W3 `harvest` 请求（国库粮在 N1 实况会话中默认不会增长）。因此用 `build_wired_m3_default()` 直接开工会在 day 1 命中 `INSUFFICIENT_GOODS`（符合契约校验顺序，非实现缺陷）。测试若要成功开工需用自定义夹具把 `fx["w4_tables"]["w4_fiscal_params"]["initial_treasury_grain_he"]` 与 `fx["w4_tables"]["w4_initial_treasury"]["initial_treasury_grain_he"]` 同时设为 ≥120（自测用 3000，与设计文档示例 2880 对应）；或先经 `w4_ext("works","grain_deduct",...)` 外路径注入国库粮。**这是测试夹具约定问题，请 lead / T1 知悉**（不需要实现改动；若要求默认夹具也可开工，需改 `data/w4/w4_fiscal_params.json` 与 `w4_initial_treasury.json`，超出白名单）。
2. **首月可一日完工**：真实 `FiscalV1.corvee_consume_for_works` 按“年度额度=成年男×30、月度额度=成年男×4”放行，月份 1 首次请求 `days=remaining=60` 时 granted 可为 60，工程当日完工。这是“按当前可消费上限”的真实规则结果，未在 works 内人为加每日 1 日的上限（设计未授权修改财政规则）。若验收要求“每日最多 1 工日”需 lead 裁决并改设计。
3. `FiscalV1` 在 `w4_works_min.gd` 顶部 `preload`（用于 `clock_str` 拼 ledger 时间字符串）。
4. 幂等 digest 只包含 `region_id|project_type`（payload schema 仅这 3 字段且 additionalProperties=false，其他差异在 gateway/schema 层即被拒），不参与校验的额外字段不会纳入 digest。
5. `w4_works_min.gd` 由 `load(...)` 动态加载（无 class_name，与其他 W4 模块一致）。
6. works 的 `capacity_bonus` 只写自身状态并经 ReadModel 投影（`granary.granary_capacity_bonus_by_region`），不改 W3 `capacity_he`、不改 `granary.regions[].capacity` 原值（按设计）。
7. `restore_wired_m3*` 未包含 `restore_wired_m3_full*` 系列命名（M3/03 §1.3 只列了 build/restore 到 full 的 6 个入口）；若 T1 需要 `restore_wired_m3_full(fx)` 变体请告知，可补。

## 5. 白名单外文件
无。允许范围内改动：`w4_works_min.gd`、`w4_works_v1.json`、`n1_session_factory.gd`、`n1_read_model.gd`、`w4_session.gd`（仅 1 行）、本 `impl_summary.md`。

## 6. F1 修复记录（2026-12-30）

- **现象**：T1 `run_n1_works_tests.gd` → passed=427 failed=2 total=429（t17.16：9/30→10/1 进入非农忙月首日；t22.14：跨年 1/1 首日）。`works.on_day` 请求力役后 W4 桥返回 `W4_LABOR_BRIDGE_REJECTED / core:STALE_LABOR_MONTH`，module_errors 非空、当日进度未推进。
- **根因**：`works.on_day` 在 `_w4.run_day()` 之后按**推进后**的 clock 调 `w4_ext("works","corvee_consume",{region_id,days:remaining})`；而 `tick_engine.run_day` 的 stages 用推进前 clock 运行（`economy_session._stage_production` 只在 `clock.day == 1` 调 `ensure_labor_month(year,month)`），所以 clock 刚变成 M/1 当刻，labor_month 仍是上月缓存 → `w3_v8_bridge` 以 STALE_LABOR_MONTH 拒绝。临时 probe（已删）实测：跨月后 labor_month 仅在 2/1 已同步（其余 3/1…12/1、1/1 均 stale），而 t21.7/t21.8 要求 2/1 完工、t21.15 要求 2 月首日 granted=35 完工。
- **修法（在 lead 修法 B 基础上微调，仅改 `godot/scripts/w4/w4_works_min.gd` 的 `on_day`）**：
  - 不做 `day == 1` 一刀切跳过（纯修法 B 使 t17/t22 通过，但 t21.7/t21.8 失败：完工从 2/1 变 2/2，故无法自洽）；
  - 调用 `w4_ext` 失败时：若 `code == "W4_LABOR_BRIDGE_REJECTED"` 且 `message`/`error` 含 `STALE_LABOR_MONTH`，则 `continue` 静默跳过（`w4_ext` 失败已在 `w4_session.w4_ext` 整笔回滚，不写任何状态 / journal / module_errors，不重试当刻），次日起再请求剩余 remaining；
  - 农忙月不请役（先于调用的 corvee_months 判断）、`W4_WORKS_SEASON_CLOSED` / `W4_CORVEE_NOT_ELIGIBLE` 跳过逻辑不变；删除不再使用的局部变量 `day`。
- **日期语义**：仅“labor_month 已同步到当月”的月首日（实测为 2/1）会请役；其余月首日静默跳过（不写状态/module_errors，day≥2 起请求）。
- **验证**：`--headless --check-only --script res://godot/scripts/w4/w4_works_min.gd` exit 0；`run_n1_works_tests.gd` → `N1-WORKS RESULT passed=429 failed=0 total=429` exit 0；回归 `run_lean_smoke` 26/0、`run_w4_01_tests` 621/0、`run_n1_budget_tests` 88/0、`run_n1_contract_tests` 89/0、`run_n1_module_host_tests` 41/0，全部 exit 0。
- **白名单**：仅 `godot/scripts/w4/w4_works_min.gd`（on_day 段）与本 `impl_summary.md`；未触碰 fiscal_v1.gd / w4_session.gd / 测试 / 数据文件。