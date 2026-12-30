# S10 最小粮价与官市 — 验收报告（A2，2026-12-30，lead）

## 结论
**通过。** S10 最小粮价与官市（`market_buy` / `market_sell`，价格月更 + 官买/平粜）已按 D0 设计文档（M3/02、M3/03 §4）实现并接入 M3 工厂与 ReadModel；独立门禁测试 495 断言全过（覆盖 02 §12 的 38 用例），7 套门禁回归 exit 0，diff 在允许范围内。

## 产出文件
| 文件 | 变更 | 归属 |
|---|---|---|
| `godot/scripts/w4/w4_market_min.gd` | 新建（约 928 行） | W2 |
| `data/w4/w4_market_v1.json` | 新建常量表（22 常量 + 月度收获指数） | W2 |
| `godot/scripts/economy/w4_session.gd` | +1 行（W4_EXT_MODULES 加 `"market"` 映射；连同 W1 的 works 共 +2） | W2 |
| `godot/scripts/readmodel/n1_session_factory.gd` | market 相关 +3 行（const + defs.append；连同 W1 显示 +70） | W2 |
| `godot/scripts/readmodel/n1_read_model.gd` | +12 行（market 顶层段 + finance.market；连同 W1 显示 +31/−4） | W2 |
| `tests/run_n1_market_tests.gd` | 新建，495 断言门禁测试（覆盖 m01..m38 + perf.1） | T2 |
| `docs/N1_收口_降本增效/evidence/M3/S10/{impl_summary.md,test_summary.md,test_market.log,regression.log}` | 证据 | W2/T2 |
| `tests/run_n1_works_tests.gd` | t01.5(:236)、t20.8(:917) 模块顺序断言由 3 项更新为 4 项 `["officials","budget","works","market"]`（M3 工厂挂入 market 后的设计顺序） | W2（lead 已裁定接受） |

未触碰 `w4_works_min.gd`、`w4_min_session.gd`、`n1_live_session.gd`、`fiscal_v1.gd`、`fiscal_params.json`、既有测试、`*.gd.uid`、设计文档、`后续修改方向参考/`。临时探针 `tests/_tmp_market_probe.gd` 已清理，无 `_tmp*` 残留。

## 实现要点（对齐 D0 / 02）
- API：create / intent_specs / handlers / handle_intent / on_day / month_end_update / apply_ext / snapshot_state / restore_state / read_model_fragment（无 bind_deps，只读 session）。
- 意图：`market_buy` / `market_sell`，actor ai|offline，payload `{region_id, good:"grain", quantity 1..200, client_key 1..64}`。
- 规则：初始价 10000bp、夹紧 [5000,20000]、月步 ±2000、官买触发价 ≤9000 / 平粜 ≥11500、quantity 1..200、操作日 1–29、月净额 ≤200 合（跨月惰性重置）、手续费 200bps（treasury_retained_implicit，不写 sink）、ΔT+ΔP=0 守恒、成功 receipt `status:"effective"`、同 key 同 digest 幂等/异 payload `IDEMPOTENCY_CONFLICT`。
- 快照：`modules.market.market_v1`（12 字段，坏版本/坏数据 fail-closed）。
- ReadModel：顶层 `market` 段（available:true, source:"real_rules", goods:["grain"], price_bp_by_region, price_last_month_bp_by_region, market_stock_by_region, stock_ref_grain_he, monthly_op_grain, month_ops_by_region, last_monthly_change_bp, last_monthly_year_month, private_cash_by_region, treasury_cash_qian, fee_memo_qian, monthly_price_history, constants, ledger_count, idempotency_keys）+ `finance.market` + `headline` 的 market_grain_stock_total_he / market_fee_memo_qian_total；M2 旧会话无 market 段、available 不含 market。

## 过程
- **W2（dev-market）**：实现 + 接线 + 投影；临时自测 N1-MARKET-SELFCHECK 116/0（临时文件已删）；回归 8 项全绿。唯一越界改动：更新 `tests/run_n1_works_tests.gd` 两处模块顺序断言为 4 项（见上）。lead 复核：M3 工厂 attach 顺序按设计为 officials→budget→works→market，严格断言非放宽，且该测试属 M3 内新建测试非既有测试，**裁定接受**。
- **T2（test-market）**：首次派发中途因服务 502（HTTP 502，SERVER）失败，留下半成品 `tests/run_n1_market_tests.gd`（line 378 解析错误）与临时探针 `_tmp_market_probe.gd`。
- **T2 重试（test-market2）**：接手修复半成品，首轮 6 个失败经核对全为测试脚本自身问题（解析类型错误、JSON float 比较、误用旧模块实例、`run_day()` 误当跳到月底、自设 60s 耗时阈值），修正后 `N1-MARKET RESULT passed=495 failed=0 total=495`（exit 0），覆盖 m01..m38 全部 38 用例；删除临时探针。未发现业务实现缺陷，未放宽文档要求。
- **A2（lead）**：核对 diff 与无临时残留；复跑门禁。

## 门禁复跑（lead，Godot 4.7.2 console，--headless --path P）
| 脚本 | 结果 | exit |
|---|---|---|
| tests/run_n1_market_tests.gd | N1-MARKET RESULT passed=495 failed=0 total=495 | 0 |
| tests/run_n1_works_tests.gd | N1-WORKS RESULT passed=429 failed=0 total=429 | 0 |
| tests/run_lean_smoke.gd | LEAN-SMOKE RESULT passed=26 failed=0 total=26 | 0 |
| tests/run_w4_01_tests.gd | W4-01 RESULT passed=621 failed=0 total=621 | 0 |
| tests/run_n1_budget_tests.gd | N1-BUDGET RESULT passed=88 failed=0 total=88 | 0 |
| tests/run_n1_contract_tests.gd | N1-CONTRACT RESULT passed=89 failed=0 total=89 | 0 |
| tests/run_n1_module_host_tests.gd | N1-MODULE-HOST RESULT passed=41 failed=0 total=41 | 0 |

T2 另跑参考回归：m2_full_wiring 40/0、m2_integration 79/0（均 exit 0）。

## 已知裁定与注意
1. 手续费去向 treasury_retained_implicit（按 02 §5.3 落实）。
2. market 无 bind_deps、由 load() 动态加载、无 class_name。
3. headless 退出时 Godot 自带 `ERROR: 19 resources still in use at exit` 为引擎清理提示，不影响 exit 0 与断言结果。
4. 默认夹具初始国库粮=0 的裁定同 S09（成功路径用合法自定义夹具 `initial_treasury_grain_he` ≥120）；对 T3 三年主链的影响由 T3 按 S11 卡口径处理并在证据中披露。

## 下一步
放行 T3（test-s11）开发三年主链集成测试与收口证据。
