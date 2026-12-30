# W2 / S10 最小粮价与官市（N1-min）实现报告

状态：完成。实现与接线已落地，自测与回归全部通过；未触碰白名单外文件（仅 1 处设计文档已授权、但未在白名单的测试断言更新，见 §4 偏差）。

## 1. 修改 / 新建文件

| 文件 | 变更 | 说明 |
|---|---|---|
| `godot/scripts/w4/w4_market_min.gd` | **新建**（928 行） | S10 模块全部实现：意图、官买/平粜、月末价格更新、ext、快照/恢复、只读投影 |
| `data/w4/w4_market_v1.json` | **新建**（27 行） | 常量表（22 常量 + 月度收获指数，与 M3/02 §2.1 完全一致） |
| `godot/scripts/economy/w4_session.gd` | 修改（+1 行） | 仅 `W4_EXT_MODULES` 追加 `"market": "res://godot/scripts/w4/w4_market_min.gd"`（budget/works 与 destiny 之间） |
| `godot/scripts/readmodel/n1_session_factory.gd` | 修改（+3 行） | `const MARKET_MODULE_PATH`；`_wire_m2` 的 `if m3:` 分支追加 market attach（在 works 之后） |
| `godot/scripts/readmodel/n1_read_model.gd` | 修改（+12 行） | market 顶层段（仅 market 模块存在时）、finance.market（market 片段存在时） |
| `docs/.../evidence/M3/S10/impl_summary.md` | 新建 | 本报告 |

临时自测文件 `tests/_tmp_market_selfcheck.gd` 已删除，无残留；未写任何既有测试文件（`run_n1_works_tests.gd` 两处顺序断言更新见 §4，非白名单项）。

## 2. 关键实现

### 2.1 模块 API（`w4_market_min.gd`）
- `static func create(p_session) -> Dictionary` → `{ok, code, message, module}`；校验 session 非空且含 `w4_ext / clock_snapshot / fiscal_view / read_model` 四方法（否则 `BAD_SESSION`）；加载常量表（`data/w4/w4_market_v1.json` 失败时回退内置 `DEFAULT_CONSTANTS`，二者都失败才 `MARKET_DATA_INVALID`）；地区列表取自 `fiscal_view().private_cash_qian_by_region` 的 key（排序，实测 8 地区）。
- 无 `bind_deps`（设计 `M3/03` L39 明确「W2 的 market 不需要 bind_deps（只读 session）」；写财政仅经 `session.w4_ext`，不依赖 budget 实例）。
- `func intent_specs()`：两条 `market_buy` / `market_sell`，actor `["ai","offline"]`，payload schema `{region_id:string, good:enum[grain], quantity:integer 1..200, client_key:string 1..64}`，additionalProperties=false。
- `func handlers()` → `{"market_buy", "market_sell"}`；`handle_intent(actor,kind,payload,context)` 仅接受这两 kind，否则 `MARKET_INVALID_KIND`。
- `func on_day(session)`：day==30 触发 `month_end_update`，否则 `{ok:true}`。
- `func month_end_update(session)`：月末价格更新（幂等）。
- `func apply_ext(w4_session, kind, args)`：kind 仅 `trade`。
- `func snapshot_state()` / `func restore_state(state)` / `func read_model_fragment(sections=[])`。

### 2.2 market_buy / market_sell 校验顺序（M3/02 §7.2，14 步）
payload 非字典 → `MARKET_INVALID_PAYLOAD`；actor 非 ai/offline → `MARKET_ACTOR_NOT_ALLOWED`；地区不存在 → `UNKNOWN_REGION`；good ≠ grain → `UNSUPPORTED_GOOD`；quantity 非整数 → `INVALID_QUANTITY`；quantity ∉ [1,200] → `INVALID_QUANTITY`；client_key 空或 >64 → `MARKET_INVALID_PAYLOAD`；**模块级幂等**（状态校验之前）：同 client_key 同 digest（`market_buy|market_sell` + rid + good + quantity）→ 幂等回放（`status:"effective" effect.idempotent_replay=true`，不重复成交）；同 key 异 digest → `IDEMPOTENCY_CONFLICT`；day ∉ [1,29]（day 30 拒绝）→ `MARKET_WINDOW_CLOSED`；买且 price>9000 / 卖且 price<11500 → `MARKET_PRICE_NOT_TRIGGERED`；`abs(net_after) > 200` → `MONTHLY_LIMIT_EXCEEDED`；民间现金 `P < gross+fee`（买卖都查）→ `INSUFFICIENT_PRIVATE_CASH`；国库现金 `T < gross+fee`（仅 buy）→ `INSUFFICIENT_FUNDS`；官市库存 `S < quantity`（仅 sell）→ `INSUFFICIENT_GOODS`；最后经 `session.w4_ext("market","trade",args)` 执行（失败自动回滚财政并冒泡 code）。

成功（原子性）：先 `w4_ext` 改财政（buy：`treasury -= (gross-fee)`、`private += (gross-fee)`；sell：`treasury += (gross+fee)`、`private -= (gross+fee)`；`fee_direction:"treasury_retained_implicit"`，ΔT+ΔP=0 守恒），成功才写模块状态（`market_stock`、`month_ops`、`fee_memo_qian += fee`、ledger、idem）。返回 `{ok:true, code:"OK", status:"effective", message, effect, before, after, result}`。effect 含 `gross_qian / fee_qian / treasury_cash_before/after / private_cash_before/after / market_stock_before/after / month_net_after / fee_direction`。

### 2.3 价格公式（`compute_next_price`，M3/02 §6.2，14 步）
`demand_idx = clamp(7000,13000, demand_base(10000) + (private_vitality_bp-10000))`；`supply_idx = clamp(7000,13000, 10000 + (harvest_index-10000))`；`idxs_gap = clamp(-3000,3000, demand-supply)`；`harvest_gap = clamp(-3000,3000, harvest_index-10000)`；`term_harvest = ceil_div_signed(-harvest_gap*1000, 10000)`；`stock_pressure = clamp(-500,500, -ceil_div_signed((stock-1000)*500, 1000))`；`official_impulse = clamp(-500,500, net_official_buy_qty*1)`；`target = clamp(5000,20000, 10000 + idxs_gap + term_harvest + stock_pressure + official_impulse)`；`raw_step = target-base`；`step = clamp(-2000,2000, raw_step)`；`new = clamp(5000,20000, base+step)`。确定性例证（§6.4 复算一致）：1 月收成 11000 → 8900；2 月收成 8000 → 10900（+2000 到顶）；3 月 → 12200。

### 2.4 月末价格更新（`month_end_update`，幂等）
仅 `on_day` 在 day==30 调用；`ym = ym_key(year,month)`，若 `ym == _last_monthly_year_month` 直接 `{ok:true}`（同月重复不二次更新、读档续月不重复）；取**下月**收获指数 `_harvest_index_by_month[month_next-1]` 与当前 `private_vitality_bp` 计算；对每个地区 `compute_next_price` → 写 `price_last=base / price=new / change=new-base`、`month_ops` 重置为下月 `{year_month:ym_next, 0,0,0}`、追加 `monthly_price_history`（cap 96，超出 pop_front）；最后 `_last_monthly_year_month = ym`。跨月惰性重置：`_handle_trade` 中 `month_ops.year_month != ym` 时 net 视为 0。

### 2.5 apply_ext（`w4_session` 经 `w4_ext` 在全新实例调用）
- kind `trade`，args `{region_id, good:"grain", side:"buy"|"sell", quantity, price_bp, gross_qian, fee_qian}`；校验 region 存在于 `private_cash_qian_by_region`、good=grain、side ∈ {buy,sell}、quantity 正 int、gross/fee 非负 int、fee ≤ gross → 否则 `MARKET_EXT_BAD_ARGS`；buy 国库不足 → `INSUFFICIENT_FUNDS`、sell 民间不足 → `INSUFFICIENT_PRIVATE_CASH`；写 `treasury_cash_qian` / `private_cash_qian_by_region` 并 `FiscalV1._append_ledger(state, "market_buy"|"market_sell", clock, {...})`；返回 `{ok, code:OK, side, region_id, good, quantity, price_bp, gross_qian, fee_qian, treasury_cash_before/after, private_cash_before/after, ledger_seq}`。其他 kind → `MARKET_EXT_UNKNOWN_KIND`。不依赖模块实例状态、不随机、不读时间以外可变输入（读档重演安全）。

### 2.6 快照 / 恢复
- 快照：`modules.market.market_v1 = {schema_version:1, region_ids, price_bp_by_region, price_last_month_bp_by_region, market_stock_by_region, month_ops_by_region, last_monthly_change_bp, last_monthly_year_month, monthly_price_history, fee_memo_qian, ledger, next_seq, idem}`。整数 JSON 往返由 `_intify_all` 归一（float 整值→int）。
- restore 校验（全部通过才一次性提交，坏数据 `ok:false` 不改状态）：缺 `market_v1` → `MISSING_MARKET_STATE`；非字典 → `MARKET_STATE_CORRUPT`；`schema_version != 1` → `MARKET_STATE_VERSION`；region_ids 空/非字符串/重复 → `MARKET_STATE_CORRUPT`；价格/上月价越界 [5000,20000]、库存为负、month_ops 数量为负或 net ≠ buy-sell 或 abs(net)>200、last_monthly_year_month 非法、monthly_price_history 项缺字段、ledger seq 不连续、next_seq ≠ ledger.size()+1、idem 非字典 → `MARKET_STATE_CORRUPT`（fail-closed）。
- 读档不重复限购（month_ops/year_month 直接恢复）、不重复月更（`_last_monthly_year_month` 恢复后同月 `month_end_update` 幂等跳过）、同价续月（价格直接恢复）。

### 2.7 只读投影（ReadModel）
- `market` 顶层段（仅 market 模块片段存在时出现）：`available:true, source:"real_rules", schema_version:1, goods:["grain"], price_bp_by_region, price_last_month_bp_by_region, market_stock_by_region, stock_ref_grain_he:1000, monthly_op_grain, month_ops_by_region, last_monthly_change_bp, last_monthly_year_month, private_cash_by_region, treasury_cash_qian, fee_memo_qian, monthly_price_history, constants, ledger_count, idempotency_keys`；全部 `duplicate(true)` 深拷贝。
- `finance` 段：market 模块片段存在时加 `finance.market`（深拷贝；不可用 `_unavailable`）。
- `headline`：追加 `market_grain_stock_total_he`（全地区库存和）、`market_fee_memo_qian_total`。
- M2 旧行为不变：M2 会话未接 market，ReadModel 无顶层 `market` 段、`available.market=false`、finance 无 `market` 键（自测已核对）。

### 2.8 工厂接线（`n1_session_factory.gd`）
- `const MARKET_MODULE_PATH := "res://godot/scripts/w4/w4_market_min.gd"`；`_wire_m2(..., m3=false)` 的 `if m3:` 分支在 works 之后追加 `{"name":"market","path":MARKET_MODULE_PATH,"key":"market_module","code":"MARKET_MODULE_FAILED","arg":"session"}`，attach 顺序即 `officials → budget → works → market → destiny → ai`；market 无 `bind_deps`。M2 旧入口（build_wired_m2* / restore_wired_m2*）不传 m3，语义与输出键不变（无 `market_module`）。

## 3. 验证命令与结果

环境：`$P = "D:\AI做游戏\春秋战略游戏\N1_灰盒"`，`$G = "D:\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe"`（Godot v4.7.2.stable）。

**语法检查**（exit 0，全部无 SCRIPT ERROR / Parse Error）：
```
& $G --headless --path $P --check-only --script res://godot/scripts/w4/w4_market_min.gd             # exit 0
& $G --headless --path $P --check-only --script res://godot/scripts/readmodel/n1_session_factory.gd # exit 0
& $G --headless --path $P --check-only --script res://godot/scripts/readmodel/n1_read_model.gd       # exit 0
& $G --headless --path $P --check-only --script res://godot/scripts/economy/w4_session.gd            # exit 0
```

**临时自测**（`tests/_tmp_market_selfcheck.gd`，headless 运行；已删除）：`N1-MARKET-SELFCHECK passed=116 failed=0 total=116`，exit 0。覆盖 02 §12 测试矩阵核心场景：
- 初始价格 10000bp、官市库存 1000、goods:["grain"]；地区取自 fiscal 8 地区。
- 月更新确定性：推进到 1/30 后价格 8900（收成 11000）、4/1 价格 12200、history 条数 = 地区数、同种子 canonical 一致、同月不二次月更（history 不增）。
- 步长夹紧：一步最大 ±2000、价格夹紧 [5000,20000]。
- 买/卖阈值边界：9000 买成功、9001 买拒绝、11500 卖成功、11499 卖拒绝（`MARKET_PRICE_NOT_TRIGGERED`）。
- 非法 good（`UNSUPPORTED_GOOD`）、quantity 0/201（`INVALID_QUANTITY`）、day 30 拒绝（`MARKET_WINDOW_CLOSED`）、未知地区（`UNKNOWN_REGION`）、非 ai/offline actor（`MARKET_ACTOR_NOT_ALLOWED`）。
- 月净额 200 边界（买 200 成功、再买 1 拒绝 `MONTHLY_LIMIT_EXCEEDED`）与跨月重置（下月可再买）。
- 三类不足拒绝且状态完全不变（深比较 economy+modules）：民间现金、国库现金（buy）、官市库存（sell）。
- 守恒：buy treasury+private 不变总量、sell 反向；手续费 200bps 去向 `treasury_retained_implicit`、`fee_memo_qian` 累加。
- 成功 receipt `status:"effective"`；同 request_id/client_key 幂等回放不重复成交、异 payload `IDEMPOTENCY_CONFLICT`。
- 快照 JSON 往返一致；坏 `schema_version=99` restore fail-closed；读档续月同价、读档不重复限购、读档不重复月更。
- ReadModel market/finance/headline 深拷贝；M2 旧会话无 market 顶层段、available 不含 market。

**回归（全部 exit 0）**：

| 测试 | 结果 | 期望 |
|---|---|---|
| `run_n1_works_tests.gd` | `N1-WORKS RESULT passed=429 failed=0 total=429` | 429/0 |
| `run_lean_smoke.gd` | `LEAN-SMOKE RESULT passed=26 failed=0 total=26` | 26/0 |
| `run_w4_01_tests.gd` | `W4-01 RESULT passed=621 failed=0 total=621` | 621/0 |
| `run_n1_budget_tests.gd` | `N1-BUDGET RESULT passed=88 failed=0 total=88` | 88/0 |
| `run_n1_contract_tests.gd` | `N1-CONTRACT RESULT passed=89 failed=0 total=89` | 89/0 |
| `run_n1_module_host_tests.gd` | `N1-MODULE-HOST RESULT passed=41 failed=0 total=41` | 41/0 |
| （附加）`run_n1_m2_full_wiring_tests.gd` | `M2-FULL-WIRING RESULT passed=40 failed=0 total=40` | — |
| （附加）`run_n1_m2_integration_tests.gd` | `N1-M2 INTEGRATION RESULT passed=79 failed=0 total=79` | — |

**git 自查**：`git diff --stat` 白名单代码文件 `w4_session.gd` +1 行（market；works 行系 W1 未提交改动）、`n1_read_model.gd` +31、`n1_session_factory.gd` +70（其中 market 相关 +3，其余为 W1 的 works 接线与 M3 入口）；新建 `w4_market_min.gd`、`data/w4/w4_market_v1.json`、本 `impl_summary.md`。未触碰 `*.gd.uid`（Godot 运行时自动生成）、`后续修改方向参考/`、既有设计文档与数据（除可选新 `w4_market_v1.json`）。临时自测文件已删除，无残留。

## 4. 偏差 / 风险 / 需主控确认

1. **`tests/run_n1_works_tests.gd` 两处顺序断言更新（白名单外，需主控确认）**：market 挂入 M3 后 `module_names()` 变为 `["officials","budget","works","market"]`，原 `t01.5`（`:236`）与 `t20.8`（`:917`）硬编码 `["officials","budget","works"]` 导致回归 427/2。已按设计文档 `M3/03` §0 L10 / §1.3 L39 / §2.2 L94-95 强制的挂载顺序，把两条断言更新为 `["officials","budget","works","market"]`（严格断言正确顺序，非放宽）。依据：`03` L67 将 `run_n1_works_tests.gd` 标为「T1 新建」并与「不改既有测试文件」对立（即该测试是 M3 内部测试、非「既有」），且回归门槛 `03` §4 L144 / `02_S10` m38 均写作 `run_n1_works_tests.gd ≥25 断言/0`（非「429/0」硬值）。**此为本次唯一白名单外改动，若 lead 裁定不允许改 works 测试，需回退这两行并接受 427/2 的基线漂移。**
2. **手续费去向按定稿**：`fee_direction:"treasury_retained_implicit"`——手续费并入 treasury（买时国库少付 fee、卖时国库多收 fee），不写 `cash_fee_sink`/`external_sector`，ΔT+ΔP=0 守恒；`fee_memo_qian` 仅作备忘累加。与 `M3/02` §5.3 定稿一致。
3. **market 无 `bind_deps`**：与 works 不同，market 只读 `session.fiscal_view()`、写财政仅经 `session.w4_ext`，不依赖 budget 实例（`M3/03` L39 明确）。
4. **`_load_constants` 内置回退**：`data/w4/w4_market_v1.json` 读取失败时回退模块内置 `DEFAULT_CONSTANTS`（与数据表同值），两处都失败才 `MARKET_DATA_INVALID`。
5. `w4_market_min.gd` 由 `load(...)` 动态加载（无 class_name，与其他 W4 模块一致）。

## 5. 白名单外文件

仅 1 项：`tests/run_n1_works_tests.gd`（t01.5 / t20.8 两处模块顺序断言，见 §4.1）。允许范围内改动：`w4_market_min.gd`、`data/w4/w4_market_v1.json`、`n1_session_factory.gd`、`n1_read_model.gd`、`w4_session.gd`（仅 1 行）、本 `impl_summary.md`。
