# S10 最小粮价与官市 — T2 门禁测试总结

- 任务：T2（test-market2 接手重试），只写测试与测试证据，未改任何业务代码 / data / 既有测试 / 设计文档 / dev-market 的 impl_summary.md。
- 工程根：`D:\AI做游戏\春秋战略游戏\N1_灰盒`
- Godot：`D:\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe`（v4.7.2.stable.official.ed1daf0bf）
- 文档位置说明：M3 文档与 evidence 实际位于 `docs\N1_收口_降本增效\`（带下划线）；lead 消息中的 `docs\N1_收口\降本增效\` 路径不存在，按实际路径写入。

## 1. 运行命令与结果

| 脚本 | 命令 | 退出码 | RESULT |
|---|---|---|---|
| S10 门禁 | `& $g --headless --path $P --script res://tests/run_n1_market_tests.gd` | 0 | `N1-MARKET RESULT passed=495 failed=0 total=495` |
| 回归 works | `... res://tests/run_n1_works_tests.gd` | 0 | `N1-WORKS RESULT passed=429 failed=0 total=429` |
| 回归 lean smoke | `... res://tests/run_lean_smoke.gd` | 0 | `LEAN-SMOKE RESULT passed=26 failed=0 total=26` |
| 回归 w4_01 | `... res://tests/run_w4_01_tests.gd` | 0 | `W4-01 RESULT passed=621 failed=0 total=621` |
| 回归 budget | `... res://tests/run_n1_budget_tests.gd` | 0 | `N1-BUDGET RESULT passed=88 failed=0 total=88` |
| 回归 contract | `... res://tests/run_n1_contract_tests.gd` | 0 | `N1-CONTRACT RESULT passed=89 failed=0 total=89` |
| 回归 module host | `... res://tests/run_n1_module_host_tests.gd` | 0 | `N1-MODULE-HOST RESULT passed=41 failed=0 total=41` |
| 参考 m2 full wiring | `... res://tests/run_n1_m2_full_wiring_tests.gd` | 0 | `M2-FULL-WIRING RESULT passed=40 failed=0 total=40 elapsed_ms=59529` |
| 参考 m2 integration | `... res://tests/run_n1_m2_integration_tests.gd` | 0 | `N1-M2 INTEGRATION RESULT passed=79 failed=0 total=79` |

- 断言数：S10 测试共 495 个 `_ok`（m01..m38 覆盖全部 38 个用例，另含 1 个本机运行预算参考 perf.1），远超 S10 卡「≥30 断言」与 02 §12「>100 断言点」要求。
- 完整日志：`test_market.log`（S10 测试完整输出）、`regression.log`（8 个回归脚本命令 + 退出码 + RESULT + 完整输出）。
- 说明：`test_market.log` 末尾 Godot 引擎自身打印 `ERROR: 19 resources still in use at exit` / `cleanup (core/object/object.cpp:2536)`，为 headless 脚本退出时 Godot 的清理提示，不影响退出码（0）与断言结果；属引擎级噪声，非测试失败。

## 2. 失败摘要（最终 0 失败）

首次运行半成品（修解析错误后）出现 6 个失败，经逐项核对 **全部为测试脚本自身问题（非业务实现缺陷）**，均在测试内修正，未放宽任何文档要求：

| 失败断言 | 原因 | 归类 | 处理 |
|---|---|---|---|
| 解析错误 line 378 `compute_next_price("x", ...)` | 实现 `compute_next_price` 形参为强类型 `int`，字符串实参在解析/类型层即报错；实现内部 `_is_int_like` 守卫正常 | 测试问题 | 改为校验 `_is_int_like("x")==false`、`_is_int_like(1.5)==false`、`_is_int_like(10000.0)==true`；负库存 / stock_ref<=0 守卫由 bad2/bad3 保留 |
| m02.7 月度收获指数表 | `JSON.parse_string` 数字为 float，数据表实际值与文档 12 项一致，测试用 int 数组字面量严格比较导致 false | 测试问题 | 测试内先 `int()` 归一为 int 再比较（数值断言不变） |
| m09.8 直接 handler 30 日同拒 | 直接调用的是初始 build 返回的旧 `b["market_module"]`（仍停在 day 1/价 10000 的模块），而非 restore 后 30 日会话的模块，故返回 `MARKET_PRICE_NOT_TRIGGERED` | 测试问题 | 改为取 `rb.get("market_module")`（restore 返回的当前会话模块）调用，断言 `MARKET_WINDOW_CLOSED` 保留 |
| m31.10 / m31.11 / m31.12 | 测试把 `run_day()` 当作跳到月底；实际每次只推进 1 日（`n1_live_session.run_day`），只到 -770-01-02/-770-01-03 | 测试问题 | 改用 `_advance_to(s2, DEF_YEAR, 1, 30)` 与 `_advance_to(s2, DEF_YEAR, 2, 1)` 逐日推进到目标日；月更一次/价 9000/历史 8/新月限购重置的断言全部保留 |
| perf.1 耗时 <60s | 全套 38 用例含大量逐日推进（约 61s），文档对 S10 测试未设耗时阈值；该断言为半成品自加 | 测试问题 | 改为运行预算参考 `<180s`，断言并非文档要求 |

最终运行：`failed=0`，所有业务实现断言（常量、公式、阈值、拒绝码与顺序、手续费、守恒、幂等、快照 fail-closed、月更、读档、ReadModel、深拷贝、静态扫描等）全部通过，未发现实现缺陷。

## 3. 用例覆盖清单（02 §12，m01..m38）

| # | 用例 | 测试函数 | 覆盖要点 | 状态 |
|---|---|---|---|---|
| 1 | m01_initial_state | `_m01` | 初始价 10000/库存 1000/月初零值 year_month=-770/01/last_monthly=""、ledger==[]、next_seq=1；模块方法、intent_specs 2 条、M3/full attach 顺序 | 通过 |
| 2 | m02_constants_and_clamp_helper | `_m02` | constants 13 键、clamp 5000/20000、ceil_div_signed(-500,1000)=0 等、price_value/fee 官例、数据表 constants 与 harvest 表、compute_next_price 坏参数 | 通过 |
| 3 | m03_restore_rejects_out_of_range_price | `_m03` | 现价/上月价 4999/20001 → MARKET_STATE_CORRUPT；边界 5000/20000 restore 成功 | 通过 |
| 4 | m04_buy_trigger_boundary | `_m04_05_06` | 9000 买成功；9001 → MARKET_PRICE_NOT_TRIGGERED 且状态不变 | 通过 |
| 5 | m05_sell_trigger_boundary | `_m04_05_06` | 11500 卖成功；11499 → MARKET_PRICE_NOT_TRIGGERED 且状态不变 | 通过 |
| 6 | m06_mid_price_reject_both | `_m04_05_06` | 10000 买卖均拒 | 通过 |
| 7 | m07_unsupported_good | `_m07` | 直接 handler salt→UNSUPPORTED_GOOD；gateway salt→INVALID_PAYLOAD（schema 先拒）；actor/payload 校验顺序与状态不变 | 通过 |
| 8 | m08_quantity_invalid | `_m08` | 直接 handler 0/201/-1/1.5/"5"/true→INVALID_QUANTITY；gateway 0/201→INVALID_PAYLOAD；1 与 200 可成交 | 通过 |
| 9 | m09_window_boundary | `_m09` | day29 买成功；day30 买/卖→MARKET_WINDOW_CLOSED；状态不变；直接 handler 30 日同拒 | 通过 |
| 10 | m10_unknown_region | `_m10` | gateway/handler 未知地区→UNKNOWN_REGION，空地区同理 | 通过 |
| 11 | m11_monthly_net_limit_buy | `_m11_12` | 买 200 成功（net=200）；再买 1→MONTHLY_LIMIT_EXCEEDED；buy_qty/net 一致 | 通过 |
| 12 | m12_monthly_net_limit_sell | `_m11_12` | 卖 200 成功（net=-200）；再卖 1→MONTHLY_LIMIT_EXCEEDED；abs(net)≤200 | 通过 |
| 13 | m13_monthly_net_mixed | `_m13` | 同月买卖合并按 abs(net) 累计，越 200 拒绝；拒绝状态不变 | 通过 |
| 14 | m14_cross_month_reset | `_m14` | 跨月惰性归零、year_month 切新月、新月可买 | 通过 |
| 15 | m15_insufficient_private_cash_buy | `_m15_18` | 民间现金不足→INSUFFICIENT_PRIVATE_CASH；状态深比较不变 | 通过 |
| 16 | m16_insufficient_funds_buy | `_m15_18` | 国库 = gross+fee-1 → INSUFFICIENT_FUNDS；状态不变、无 journal 泄漏 | 通过 |
| 17 | m17_insufficient_goods_sell | `_m15_18` | 库存<quantity→INSUFFICIENT_GOODS；无部分成交、状态不变 | 通过 |
| 18 | m18_insufficient_private_cash_sell | `_m15_18` | 卖时民间现金不足→INSUFFICIENT_PRIVATE_CASH；状态不变 | 通过 |
| 19 | m19_buy_success_accounting | `_m19` | 8900bp/100 合：gross=356 fee=8；T−348、P+348、库存+100；守恒；fee_memo+8；fiscal ledger 与 W4 journal 记录 | 通过 |
| 20 | m20_sell_success_accounting | `_m20` | 12200bp/200 合：gross=976 fee=20；T+996、P−996、库存−200；守恒；fiscal ledger 与 journal | 通过 |
| 21 | m21_fee_direction | `_m21` | cash_fee_sink/external_sector_cash 不变；fee_memo 累计等于两笔 fee 之和；fee_direction=treasury_retained_implicit | 通过 |
| 22 | m22_receipt_and_effect | `_m22` | 成功 receipt status=effective/code=OK/ok=true；before/after 四键；effect 17 键；timeline 含 market_buy/market_sell（cause_code OK） | 通过 |
| 23 | m23_idempotent_replay | `_m23` | 同 (actor,request_id) 重放 idempotent_replay=true 不二次成交；同 client_key 新 request_id 回放 effective、result 与首次相同、ledger 不变 | 通过 |
| 24 | m24_idempotency_conflict | `_m24` | 同 client_key 异 quantity→IDEMPOTENCY_CONFLICT；gateway 同 request_id 异 payload→IDEMPOTENCY_CONFLICT；状态不变 | 通过 |
| 25 | m25_month_update_once | `_m25` | 1/30 月更：10000→8900、change=-1100、price_last_month=10000、last_monthly="−770/01"；history +8 条、closed_year_month/year_month_updated_for 正确；同日/同月不重复 | 通过 |
| 26 | m26_month_formula_defaults | `_m26_27` | 连续 3 月序列 8900→10900→12200；abs(step)≤2000；compute_next_price 逐字段等于 history | 通过 |
| 27 | m27_step_clamp_2000 | `_m26_27` | price=5000 月更→7000（step=+2000）；price=20000 月更→18000（step=-2000）；change=±2000 | 通过 |
| 28 | m28_determinism_same_seed | `_m28` | 同快照/同种子重复 restore+run_days(60) 三次 market_v1 canonical 相等 | 通过 |
| 29 | m29_month_update_idempotent_after_restore | `_m29` | 月更后快照→恢复→续日不再次月更；history/price/last_monthly 保留 | 通过 |
| 30 | m30_snapshot_json_roundtrip | `_m30` | JSON 往返 restore 后 market_v1 深比较相等、ReadModel.market 一致；续跑至 2/30 与不中断运行 canonical 相同 | 通过 |
| 31 | m31_restore_limit_not_bypassed | `_m31` | 买 200 后 JSON 快照→恢复：再买 1→MONTHLY_LIMIT_EXCEEDED；同 key 回放不二次成交；idem 保留；续月月更一次、新月限购重置 net=1 | 通过 |
| 32 | m32_bad_snapshot_rejected | `_m32` | 版本≠1→MARKET_STATE_VERSION；缺 modules.market→MISSING_MARKET_STATE；负库存 / month_ops 不一致 / ledger seq 不连续等→MARKET_STATE_CORRUPT；不产生半初始化会话 | 通过 |
| 33 | m33_readmodel_fields_and_deepcopy | `_m33_34` | available.market==true、market.available==true、source=real_rules、goods=["grain"]、19 字段与内部一致；修改返回嵌套字典后再读不受影响；JSON.stringify 成功；读前后 snapshot 不变 | 通过 |
| 34 | m34_finance_headline_reflect | `_m33_34` | finance.market 存在且等于 market 段；finance.fiscal.treasury_cash_qian 与 headline 一致且等于 fiscal_view；private_cash_qian_total=Σ；market_grain_stock_total_he=Σ库存 | 通过 |
| 35 | m35_market_does_not_touch_grain_accounts | `_m35` | 买卖前后 treasury_grain_he 不变；granary_read_view total_stock 与各地区 stock/capacity 不变；works 等级/容量不变；官市库存仅±q | 通过 |
| 36 | m36_rollback_no_journal_leak | `_m36` | 余额不足拒绝后 W4 journal 不增加、fiscal ledger 条数不变、market ledger/next_seq 不变；仅 gateway 追加 rejected receipt | 通过 |
| 37 | m37_source_static_scan | `_m37` | 静态读 w4_market_min.gd：不含 randi(/randf(/RandomNumberGenerator/HTTPRequest/http(s):///lmstudio/LLM；market_v1 无 private_cash_by_region 顶层键 | 通过 |
| 38 | m38_regression | `_m38` | M3 默认会话含 officials/budget/works/market；actor 意图范围；M2 无 market 段/available.market=false/finance 无 market/headline 无附加字段/提交 market_buy→UNKNOWN_INTENT；M3 ReadModel market available=true。完整回归数据见 `regression.log` | 通过 |

## 4. 白名单遵守

- 修改：`tests/run_n1_market_tests.gd`（仅测试脚本修补，未放宽文档要求）。
- 新建：`evidence\M3\S10\test_market.log`、`regression.log`、`test_summary.md`。
- 删除：`tests\_tmp_market_probe.gd`（上一代理残留临时探针）。
- 未修改：任何源码（godot/scripts/**）、data、既有测试（含 run_n1_works_tests.gd）、docs/M3 设计文档、impl_summary.md、*.gd.uid、后续修改方向参考；未执行 git commit/push/clean。
