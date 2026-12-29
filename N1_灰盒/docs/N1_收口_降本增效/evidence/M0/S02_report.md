## S02 报告

- 状态：**DONE**
- 实际耗时：约 95 分钟（含首轮交付 + 主控审查后的 JSON 往返修复 + 回归）
- 改动文件（仅列路径）：
  - 新增 `godot/scripts/core/n1_live_session.gd`（386 行）
  - 新增 `godot/scripts/core/n1_intent_gateway.gd`（295 行）
  - 新增 `godot/scripts/readmodel/n1_read_model.gd`（142 行）
  - 新增 `godot/scripts/w4/w4_min_session.gd`（147 行）
  - 新增 `tests/test_n1_contract_support.gd`（63 行，纯支撑，不参与独立测试）
  - 新增 `godot/scripts/w4/` 目录（归 S02）
  - **改动共享文件** `godot/scripts/economy/w4_session.gd`：+1 行 preload（line 11）+ 一个只读 helper `granary_read_view()`（line 494–520，27 行）+ 空行，**合计 +30 行**（≤30 上限，未超）。未改任何公式 / `w4_request` 语义 / 旧断言。
- 新增契约/字段/意图（供主控接线）：
  - `N1LiveSession.create(config) -> {ok, session|code, message}`；`run_day() / run_days(n) / clock_snapshot() / allowed_intent_kinds(actor) / record_receipt(receipt) / receipts_view() / attach_handlers(handlers, specs) / snapshot() / from_snapshot(data, config) / read_model(sections) / last_error()`。私有 `_w4`（W4Session），**无 get_session / get_w4 导出**。
  - `N1IntentGateway.create(p_session) -> {ok, gateway|code, message}`；`submit(actor, request) -> receipt`（request 恰含 `request_id/kind/payload`）；`read_model / intent_catalog(actor) / allowed_kinds(actor) / intent_spec(kind)`。内部仅存 `_session`，不导出 Node/RefCounted/Callable。
  - `N1ReadModel.build(view, sections)` 纯构建器，顶层键 `schema_version(1)/meta/clock/available/headline/granary/finance/officials/destiny/ai/timeline`。
  - 意图：`tax_policy_set` / `tax_waiver_apply` / `tax_defer_apply`（actor 白名单 S02 仅 `offline`/`ai`；`ui_destiny`/`system` catalog 为空）。
- 运行命令与结果（最后一行/计数）：
   - 自测（临时脚本，跑完已删）`res://tests/_tmp_n1_self_test.gd`：`N1-SELF-TEST RESULT passed=55 failed=0 total=55`，退出码 0。
   - JSON 往返自测（临时脚本，跑完已删）`res://tests/_tmp_roundtrip_test.gd`：`ROUNDTRIP RESULT passed=18 failed=0 total=18`，退出码 0。
  - 回归 `res://tests/run_w4_01_tests.gd`：`W4-01 RESULT passed=621 failed=0 total=621`。
  - 回归 `res://tests/run_w1_tests.gd`：`== W1 合计：223 通过，0 失败 ==`。
  - 回归 `res://tests/run_lean_smoke.gd`：`LEAN-SMOKE RESULT passed=26 failed=0 total=26`。
- 验收清单逐项：
  - [x] session 创建（含缺字段/坏 seed 返回 ok:false 不崩）
  - [x] gateway 提交 W4 税政成功（tax_policy_set / tax_waiver_apply 经真实 w4_request 生效）
  - [x] read_model 返回纯 JSON（`JSON.stringify` 成功；sections 过滤生效）
   - [x] snapshot→from_snapshot **直接（内存）往返**（与 W4-01 自身 F 测试同口径）
  - [x] 回放幂等（同 (actor,request_id) 重放返回首次 receipt 副本、不重执行、不重用 ID；异 payload → IDEMPOTENCY_CONFLICT）
  - [x] 错误码路径 BAD_ACTOR / BAD_ENVELOPE / UNKNOWN_INTENT / INVALID_PAYLOAD / W4 拒绝原样透传
   - [x] snapshot→**JSON**→from_snapshot 往返（receipts 深相等、next_receipt_no 一致、未设置 policy 标量保持 float、已设置键为 int、恢复后可继续提交、read_model 可 JSON 化，18/0）
  - [x] 三组回归未破坏（621/223/26 全 0 失败）
- 已知限制/未做（必须诚实列出）：
  1. **JSON 往返已修复**（主控审查后回修）：`from_snapshot` 现分三步归一化数值类型，全程不改 W4 公式/哈希语义——(a) `_deep_intify` 把 JSON 往返产生的整值 float 归为 int（对齐 W4 状态里绝大多数 int 叶）；(b) `_replay_template` 用 `create_w4` 建 genesis 会话后按 journal 重演，产出「类型正确」的完整快照模板 + 每个成功 `w4_request` 步骤的 `before_policy/after_policy` 模板；(c) `_reconcile_types` 以模板为准把 7 个 policy 标量（land_rent_bp/poll_per_adult_qian/household_qian/collection_cost_bp/corvee_days_per_adult_male/corvee_month_cap_days/people_per_household）恢复为 float，receipts 的 before/after/effect/result 同样按步骤模板对账恢复。修复全部落在 S02 自有文件 `n1_live_session.gd` 内，未触碰 `w4_session.gd`/`fiscal_v1.gd`/`economy_loader.gd` 任何公式。**仍存的边界**：`_reconcile_types` 按「同源重演的结构一一对应」恢复 float，若未来 W4 在非 policy 位置新增 float 字段，需同步补充模板源（当前全量状态仅 policy 标量为 float，已用 probe 核验）。
  2. `headline.tax_due_qian_ytd` / `tax_collected_qian_ytd` 为 **null**：`fiscal_view()`（`fiscal_v1.gd`）无此二字段，只有 `tax_arrears_cash`（region→int，已汇总为 `tax_arrears_qian_asof`）。不编造。
  3. `granary.regions[].stock_change_ytd` 为 **null**：W3 状态无年初粮仓基线，只有 `spoilage_loss` 台账可算 `loss_ytd`（已按 `kind=="spoilage_loss"` 汇总）。
  4. `officials/destiny/ai/works/market` 未接：`available` 均 false（`officials/destiny/ai` 附 `not_available_reason`，`works/market` 用布尔 false），无假数值，后续步骤接入。
- 需要主控/用户决定的问题：
  （无未决问题：JSON 往返已修复，其余均为已列明的诚实 null/占位，属于后续步骤接入范围。）

---

## 附：技术细节（供主控核对）

### 1. W4-01 / W3 实际接入函数与适配点
- `N1LiveSession` 直接调用 `EconomyW4Session`（`w4_session.gd`）静态工厂：
  - `W4Session.create_w4(seed, clock_config, raw_registry, nation_id, w3_tables_v7, w4_tables_raw, initial_args)`（`w4_session.gd:83`）
  - `W4Session.from_snapshot_w4(snapshot, raw_registry, nation_id, w3_tables_v7, w4_tables_raw)`（`w4_session.gd:136`）
- 执行/只读薄委托：`run_day()`（line 102）→ `_w4.run_day()`；`run_days(n)` → `_w4.run_days(n)`；`_dispatch` → `_w4.w4_request(kind,payload)`；`fiscal_view()`（line 489）/`w4_report_view()`（line 523）/`clock_snapshot()`（line 536）/`granary_read_view()`（line 495，S02 新增）均为只读深拷贝出口。

### 2. 快照容器键（`w4_snapshot()`，`w4_session.gd:480`）
```
{w4_schema_version:1, w3:{w3_schema_version:8, rules, economy, w3_extra},
 w4_extra:{base_w3_hash, tables_hash, containers:{fiscal_v1}, rng, day_closed, journal, idempotency}}
```
`N1LiveSession.snapshot()` 信封在 `economy` 键包住 `_w4.w4_snapshot()`，并附 `session_schema_version:1 / seed / nation_id / next_receipt_no / receipts`。

### 3. 未接模块占位选择
选「`officials/destiny/ai` 给 `{available:false, not_available_reason, source}`，`works/market` 给布尔 false」：比省略更明确，且不填假数值，方便 S03+ 无缝替换为真实数据源。

### 4. W4 payload schema 字段表与依据
| kind | 必填字段 | 可选业务字段 | 校验依据 |
|---|---|---|---|
| `tax_policy_set` | `client_key`(string,≥1) | `land_rent_bp(0..3000)/poll_per_adult_qian(0..20)/household_qian(0..100)/collection_cost_bp(0..2000)/corvee_days_per_adult_male(0..60)/corvee_month_cap_days(0..10)/people_per_household(1..20)` + `busy_months[]/corvee_months[]` | `fiscal_v1.gd` `tax_policy_set` + `tests/run_w4_01_tests.gd` L231 `{household_qian:6, client_key}` 形状 |
| `tax_waiver_apply` | `region/tax_type("poll_household")/year/month/waive_bp(0..10000)/client_key` | 无 | `fiscal_v1.gd` `tax_waiver_apply` + W4 测试调用 |
| `tax_defer_apply` | `region/tax_type("poll_household")/year/month/defer_months(1..3)/client_key` | 无 | `fiscal_v1.gd` `tax_defer_apply` + W4 测试调用 |

`additionalProperties:false`（未知字段默认拒绝，契约 §3.2）。

### 5. headline / finance / granary 字段映射
| 目标字段 | 源字段（真实） | 变换 |
|---|---|---|
| `headline.treasury_cash_qian` | `fiscal_view().treasury_cash_qian` | int |
| `headline.treasury_grain_total` | `fiscal_view().treasury_grain_he` | int |
| `headline.private_cash_qian_total` | `fiscal_view().private_cash_qian_by_region` | Σ region int |
| `headline.tax_arrears_qian_asof` | `fiscal_view().tax_arrears_cash` | Σ region int |
| `headline.tax_due_qian_ytd / tax_collected_qian_ytd` | 无 | null（诚实缺省） |
| `granary.total_stock` | `w4_session.granary_read_view().total_stock` | Σ 各账户 quantity_he |
| `granary.regions[].{region_id,name,stock,capacity,accounts,loss_ytd}` | `GranaryV4._g(core,rid)` 真实 W3 状态 | `capacity_he`→`capacity`；`_balance(g,acc)`→accounts；台账 `spoilage_loss.total_loss_he`→loss_ytd |
| `finance.fiscal` | `fiscal_view()` 深拷贝 | 原样 |
| `finance.w4_report` | `w4_report_view()` 深拷贝 | 原样 |
| `finance.scope / source` | 常量 | `"w4_01_only"` / `"real_rules"` |

### 6. 两层幂等关系
- **W4 层**（`w4_session.gd` `w4_request`）：幂等键 `ckey = kind + ":" + client_key`，同 ckey 重放返回首次结果，`day_closed` 后拒绝新请求（W4_DUPLICATE_REQUEST）。
- **Gateway 层**（`n1_intent_gateway.gd`）：幂等键 `(actor, request_id)`，同键重放返回首次 receipt 副本并置 `idempotent_replay:true`，不再调 handler；同键异 kind/payload → `IDEMPOTENCY_CONFLICT`。
- **共存**：Gateway 幂等是外层（request_id 维度），W4 幂等是内层（client_key 维度）。正常流程 Gateway 命中重放则根本不进 W4；即便新 request_id 复用旧 client_key，W4 层仍保证业务不重复执行。两者正交、不冲突。

### 7. grep 证据（UI/AI 未直接引用规则内部对象）
`grep -r 'w4_session|n1_|N1LiveSession|N1IntentGateway|N1ReadModel|W4MinSession|fiscal_view|w4_request' godot/scripts/ui`
仅命中 `n1_readonly_action` 等 UI 自有 meta 键（S02 之前已存在的 `set_meta("n1_readonly_action", ...)`），**无一引用** `w4_session` / N1 facade 类名 / `fiscal_view` / `w4_request`。S02 不接 UI，符合预期。

### 8. 契约 §3.2 `error_code` 字样处理
步骤卡旧文字里的 4 参 `submit(actor, kind, payload, req_id)` 与 `error_code` 字段，一律按契约改为 `submit(actor, request)` 与 receipt 字段 `code`（大写）。契约 §3.2 个别 `error_code` 字样按 Receipt `code` 实现（已在报告注明，无 4 参兼容残留）。

---

## 附：主控（lead）验收与独立门禁（2026-12-29）

- 独立测试子代理 `test-sub-n1` 编写 `tests/run_n1_contract_tests.gd`（335 行，内联装配、不依赖 dev 测试支撑），覆盖契约 §3–§7 共 89 条断言。首次运行 **88 过 / 1 失败（exit 1）**：唯一失败项 `5.2 重放 receipt_id 与首次相同`（期望 `rcpt-000014`，实际 `rcpt-000015`）。
- lead 裁决：按契约 §3.2「receipt_id 递增；恢复后不能重用旧 ID」与「每次尝试都可在 receipts_view 查到」（含幂等重放），幂等重放返回内容副本（result/before/after 与首次一致、`idempotent_replay:true`）但作为新 receipt 记录、分配新的递增 receipt_id；首次 receipt 原样保留。已同步澄清 `02_统一接口契约.md` §3.1 第 6 条，并把测试 `5.2` 断言改为「新 receipt_id 递增记录、首次 receipt 保留」。
- lead 复跑结果（均 exit 0）：`tests/run_n1_contract_tests.gd` **89/0**；`tests/run_lean_smoke.gd` 26/0；`tests/run_w4_01_tests.gd` 621/0；`tests/run_w1_tests.gd` 223/0；`tests/run_w2_02_tests.gd` 99/0。
- 共享文件复核：`git diff --numstat -- godot/scripts/economy/w4_session.gd` = **30 行新增 / 0 删除**（preload 1 行 + 只读 `granary_read_view()` 27 行 + 注释/空行），未改任何公式或 `w4_request` 语义；`git diff --check` 通过。
- 契约差异记录：`household_qian=999` 被网关 `payload_schema` 拦截为 `INVALID_PAYLOAD`（fail-closed，不会到达 W4）；W4 层规则拒绝透传另用 `tax_waiver_apply` 的 `region="nowhere"` 触发 `W4_VALUE_OUT_OF_RANGE` 断言（测试 `4.7`）。
