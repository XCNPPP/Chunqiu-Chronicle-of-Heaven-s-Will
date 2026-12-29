# S05 最小官员系统 — 交付报告

- 任务：S05（最小官员系统）实现子代理
- 日期：2026-12-29
- 分支：n1-lean（无任何 git 写操作）
- 权威任务卡：`docs/N1_收口_降本增效/steps/S05_最小官员系统.md`
- 规则权威：`docs/N1_收口_降本增效/03_W4最小范围变更单.md` §3

---

## 1. 目标与范围

让「人」开始影响规则：6–8 名官员、6 官职、2 派系；AI 国君经 Gateway 任免；
税赋「执行落地」受主官执行系数影响（仅降不升、守恒），经手主官廉洁低时确定性贪墨。
不做完整 W5 原规划（无真实 LLM 博弈 / 党争 / 细化 KPI）。

只新建/修改 5 个文件（其余一律未动，含 `n1_live_session.gd`、`w4_session.gd`、
`w4_min_session.gd`、`n1_read_model.gd`、`n1_session_factory.gd`、`n1_intent_gateway.gd`、其他测试、UI、其他 docs）。

## 2. 变更文件清单（含行数）

| 文件 | 性质 | 行数 | 说明 |
|---|---|---|---|
| `godot/scripts/w5/w5_min_session.gd` | 新建 | 593 | 模块主体（`class_name W5MinSession`） |
| `godot/scripts/w4/w4_official_effect.gd` | 新建 | 114 | ext 机械改动脚本（`apply_ext`，`extends RefCounted`，无参 `_init`） |
| `data/w5/w5_officials_v1.json` | 新建 | 123 | 6 官职、2 派系、8 官员初始数据表 |
| `tests/run_n1_officials_tests.gd` | 新建 | 486 | 83 条断言测试 |
| `docs/N1_收口_降本增效/evidence/M2/S05_report.md` | 新建 | — | 本报告 |

> 测试直接复用现有 `tests/test_n1_contract_support.gd`（load_fixtures / make_config），未新建 support 文件。

## 3. 关键设计

### 3.1 模块 API（遵循 module_host_interface.md §1）

- `static create(p_session) -> {ok, module}`：校验 `p_session.has_method("w4_ext")`，加载数据表，派生 `_region_ids`（从 `fiscal_view().private_cash_qian_by_region`，兜底 8 区常量）。
- `handlers()` / `intent_specs()`：两种意图 `official_appoint` / `official_dismiss`，actor 仅 `["ai","offline"]`。
- `on_day(session) -> {ok}`：每月征收日之后（`fiscal_view()["monthly_poll"]` 非空）触发一次 `_monthly_settle`，用 `_last_monthly_ym` 去重。
- `snapshot_state()`：`{schema_version, officials, offices, factions, appointments, change_count_by_year, idempotency, ledger, last_monthly_ym}`，全部 `duplicate(true)`。
- `restore_state(state) -> {ok, code, message}`：schema_version 与必要键校验；空 `{}` → `MISSING_OFFICIALS_STATE`；`_deep_intify` 把 JSON 整值 float 归一为 int（用 `ValueUtils.is_integral`）。
- `read_model_fragment(sections) -> {officials:{...}, headline_extra:{officials_dynamic}}`（见 §3.6）。

### 3.2 执行系数（整数 bp，避免浮点误差）

```
exec_bp = clampi(8500 + finance*30 + diligence*10 + integrity*10
                 - (ambition>70 ? 500 : 0), 7500, 12500)
```
- 文档口径 0.75–1.25 → bp 7500..12500；缺员 8000（0.80）。
- 地区主官解析（`_region_lead`）：`region_governor`（郡守）管其 `regions`（qin_qixi / qin_weibei，即卡中「岐西 / 渭北」）；其余地区由 `finance_minister`（治粟内史）直辖；皆缺 → 缺员 0.80。
- 系数投影：`execution_modifiers`（read_model_fragment）按地区给出 `bp / multiplier(float) / source_official_id / reason`。

### 3.3 ext kind 列表及 args 形状（`w4_official_effect.gd`）

| kind | args | 语义 |
|---|---|---|
| `tax_exec_adjust` | `{year, month, adjustments:[{region_id, target_gross_qian}]}` | 把各 region 本期实征降到 target_gross（仅降不升） |
| `misappropriate` | `{siphon_qian, official_id, year, month}` | 国库 → external_sector_cash_qian（官囊/吏弊损失），实截取 min(请求额, 国库现金) |

ext 只做纯机械划转（策略数值全部由调用方在 args 给全），不读模块状态、不做策略判断；
经 `session.w4_ext("officials", kind, args)` 调用，W4Session 写入 journal 以便 `from_snapshot_w4` 逐条重演。

### 3.4 税赋执行落地调整的守恒等式（`tax_exec_adjust`，per region，delta = gross − target > 0）

```
gross_paid_qian   −= delta      （本月实征降低）
unpaid_qian       += delta      （→ tax_arrears_cash[rid] += delta，欠项为应收非现金）
net_treasury_qian −= delta      （fee 不变，作为已固化征收成本不回退）
private_cash[rid] += delta      （差额退民户现金）
treasury_cash_qian −= delta
```
- 现金守恒：`treasury(−delta) + private_cash(+delta) = 0`，总现金不变。
- 行不变量：`gross + unpaid == collectible` 不变；`fee + net == gross` 同步降 delta；`gross+unpaid=collectible`、`fee+net=gross`、`own_due=base_due−waived` 等全部保持，`validate_container` 通过。
- delta 被 `mini(delta, net_treasury_qian)` 封顶，避免净入库转负。
- 幂等/无副作用：系数 bp ≥ 10000（无效果基准）时 `_monthly_settle` 不产生任何调整，与不装配模块的 W4-01 自动征收结果一致。

### 3.5 贪墨检定（确定性，每月结算一次）

- 经手主官 = `finance_minister`；`integrity < 50` 才检定。
- `chance_bp = (50 − integrity) * 50 * (6000 + 40*diligence) / 10000`（每万）。
- `roll = fnv1a32(official_id|year|month|integrity|diligence) % 10000`；`roll < chance_bp` 则发生。
  种子来自稳定模块状态，禁止无种子 RNG 与墙钟；同种子同参数重放一致。
- 截留 `siphon = min(floor(本期应收总计 collectible_total * 500 / 10000), 国库现金)`（≤ 该期应收 5%，且 ≤ 可用现金）。
- 去向明确：`treasury_cash_qian → external_sector_cash_qian`（官囊/吏弊损失），
  写模块账本（`official_misappropriate`）+ 事件 + `session.record_rule_receipt(...)`（source="official_mistake"）。
- `_last_monthly_ym` 去重，读档后不重复触发。

### 3.6 读模型片段

`read_model_fragment()` 返回：
```
{
  "officials": {
    "available": true, "source": "real_rules", "schema_version": 1,
    "officials": [...],            // capability/traits/office_id/faction_id/health/initial_trust/salary_grade
    "appointments": {office_id: official_id},
    "offices": [...],              // 含 holder_official_id / vacant（缺员）
    "factions": [...],             // 含 member_count
    "execution_modifiers": {region: {bp, multiplier, source_official_id, reason}},
    "recent_events": [...]         // 最近 6 条模块账本（考绩/事件）
  },
  "headline_extra": {"officials_dynamic": "..."}  // 1 条
}
```
深拷贝（`duplicate(true)`），改返回片段不影响内部状态。

### 3.7 意图与错误码

- `official_appoint` payload `{official_id, office_id, client_key}`；
  `official_dismiss` payload `{official_id, reason, client_key}`。
- client_key 非空且 ≤64；业务幂等：同 client_key 同内容回放上次 result（不重复变更），不同内容拒绝。
- 每年任免（appoint+dismiss）合计 ≤3 次（按 `_current_year()` 分年计数）。

错误码表：

| code | 场景 |
|---|---|
| `OFFICIAL_BAD_CLIENT_KEY` | client_key 空或 >64 |
| `OFFICIAL_IDEMPOTENCY_CONFLICT` | 同 client_key 但内容与首次成功不一致 |
| `OFFICIAL_NOT_FOUND` | 未知 official_id |
| `OFFICE_NOT_FOUND` | 未知 office_id |
| `OFFICIAL_ALREADY_APPOINTED` | 官员已在任 |
| `OFFICIAL_NOT_APPOINTED` | 未任职即罢免 |
| `OFFICIAL_CHANGE_LIMIT` | 本年任免超 3 次上限 |
| `W5_INVALID_PAYLOAD` / `W5_INVALID_KIND` | payload 非 dict / 未知 kind |
| `BAD_SESSION` | create 时 session 非法 |
| `DATA_LOAD_FAILED` / `DATA_SCHEMA_MISMATCH` | 数据表缺失/解析失败 / schema_version 非 1 |
| `BAD_OFFICIALS_STATE` / `MISSING_OFFICIALS_STATE` / `OFFICIALS_SCHEMA_VERSION_MISMATCH` / `MISSING_OFFICIALS_STATE_FIELD` | restore_state 校验失败 |
| `W5_EXT_BAD_ARGS` / `W5_EXT_UNKNOWN_KIND` / `W5_EXT_NO_POLL` | ext 参数/kind/月税行校验 |

## 4. 实测命令与输出摘要

运行命令：
```
& 'D:\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe' --headless --path 'D:\AI做游戏\春秋战略游戏\N1_灰盒' --script res://tests/run_n1_officials_tests.gd
```

- S05 自测：`N1-OFFICIALS RESULT passed=83 failed=0 total=83`（无 SCRIPT ERROR / Parse Error）。
- 回归：
  - `run_w4_01_tests.gd`：`W4-01 RESULT passed=621 failed=0 total=621`
  - `run_n1_contract_tests.gd`：`N1-CONTRACT RESULT passed=89 failed=0 total=89`
  - `run_lean_smoke.gd`：`LEAN-SMOKE RESULT passed=26 failed=0 total=26`

## 5. DoD 对照表

| 任务卡验收项 | 状态 |
|---|---|
| 6–8 名官员，字段含 id/name/age/origin/office_id/faction_id/capability{7}/traits{5}/health/initial_trust/salary_grade | ✅ 8 名 |
| 6 官职；region_governor 管岐西(qin_qixi)/渭北(qin_weibei) | ✅ |
| 执行系数公式、0.75–1.25、缺员 0.80（整数 bp 7500..12500/8000） | ✅ |
| 系数经 `execution_modifiers` 投影；税收实征经 on_day hook + `w4_ext` 机械改动，保持 validate_container 全不变量 | ✅ |
| 贪墨：integrity<50 确定性检定、截留 ≤5%、去向有账、每月一次去重、可复现 | ✅ |
| 意图 appoint/dismiss、client_key 幂等/冲突、年度上限 3、明确拒绝码 | ✅ |
| ReadModel officials 片段（available/source/列表/offices/factions/execution_modifiers/recent）+ headline_extra + 深拷贝 | ✅ |
| restore_state 校验 schema 与必要键、空 `{}` 返回 MISSING_OFFICIALS_STATE、last markers 进 state、JSON 往返续跑一致 | ✅ |
| 测试 ≥25 断言、固定 RESULT 格式、exit 0 ⟺ failed=0 | ✅ 83 条 |
| 回归 621/89/26 | ✅ |

## 6. 已知限制 / 设计取舍

1. **「同税政不同主官 → 实征不同」落在郡守（region_governor）而非治粟内史**。原因：当前 w3 税源数据仅 qin_qixi / qin_weibei 两区有户口（其余 6 区 gross=0、own_due=0），而郡守正管辖这两区；治粟内史直辖的 6 区为空区，其执行系数在数据上无可见实征差异。故测试 t06/t09 以「替换 / 罢免郡守」演示执行差异与缺员影响。这是数据现状决定的取舍，非规则削弱——规则上 `_region_lead` 已按「郡守管其 regions、其余由治粟内史直辖」完整实现，待 W3 其余区有户口后治粟内史的系数即自然生效。
2. **贪墨经手主官固定为 finance_minister**（治粟内史 = 中央财赋经手人），截留基于本期应收总计（全境），符合卡中「经手主官」语义。
3. **贪墨目标值为 5% 上限截断、整值取整**，去向统一为 `external_sector_cash_qian`（官囊/吏弊损失）。不建模官员个人账户（卡允许此简化）。
4. 最小考绩：`recent_events` 直接取模块账本最近 6 条（任免/贪墨/执行调整），未做 KPI 评分。
5. 数据表经 `res://` 直读（FileAccess），未接入 DataCatalog 登记（见 §7 集成点）。

## 7. 给 lead 的集成点

1. **ReadModel 合并**：`n1_read_model.gd` 当前 `officials` 仍为 unavailable。需在 `N1ReadModel.build` 里把模块 `read_model_fragment()` 的 `officials` 键（available/source/schema_version/officials/appointments/offices/factions/execution_modifiers/recent_events）与 `headline_extra.officials_dynamic` 合入（替换 `_unavailable` 的 officials，`available=true`）。本模块已按 `module_host_interface.md` 约定返回完整片段，lead 只需接线。
2. **factory 接线**：`from_snapshot` 恢复后需 `W5MinSession.create(restored_session)` → `attach_module("officials", mod)` → 重新 `attach_handlers(mod.handlers(), mod.intent_specs())`（与 `module_host_interface.md` §4 一致）。旧档无 officials state 时 `attach_module` 会返回 `{ok:false, code:"MISSING_OFFICIALS_STATE"}`，由 lead factory 决定是否整体拒绝旧档（本模块只负责返回明确 code，测试 t12 已覆盖）。
3. **headline**：`headline_extra.officials_dynamic` 提供 1 条官员动态（最近任免/贪墨/执行调整）。
4. **规则版本**：`n1_read_model.gd` 的 `meta.rule_versions` 中 `w5` 应从 0 → 1（我未动该文件，请 lead 改）。
5. **W4 扩展登记**：`w4_session.gd` 的 `W4_EXT_MODULES` 已由 lead 预登记 `"officials" → res://godot/scripts/w4/w4_official_effect.gd`；我未改 `w4_session.gd`，确认无需额外改。
6. **快照归属**：模块状态存于 `session.snapshot()["modules"]["officials"]`（`n1_live_session.gd` 已有 `attach_module`/`snapshot` 逻辑，我未改）；**未**往 W4 `w4_snapshot()` 或财政容器塞模块状态。
7. **数据表打包/登记**：`data/w5/w5_officials_v1.json` 需随游戏导出（`res://data/w5/...`）。若项目有 DataCatalog/资源清单，请 lead 决定是否登记（我未改 DataCatalog，直接 FileAccess 读 res://）。
8. **测试脚本**：`tests/run_n1_officials_tests.gd` 可加入 CI 回归集；输出 `N1-OFFICIALS RESULT ...` 格式与现有 run_* 一致。

## 8. 阻塞

无阻塞。所有必读文档与现有代码均已读齐，模块、ext、数据、测试、回归全部通过。
