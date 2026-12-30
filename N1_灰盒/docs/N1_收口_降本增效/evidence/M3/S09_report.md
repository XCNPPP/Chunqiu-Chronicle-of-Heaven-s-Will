# S09 最小仓廪工程 — 验收报告（A1，2026-12-30，lead）

## 结论
**通过。** S09 最小仓廪工程（`granary` 0→3 级）已按 D0 设计文档（M3/01、M3/03 §3）实现并接入 M3 工厂与 ReadModel；独立门禁测试 429 断言全过，6 套回归 exit 0，diff 未越界。

## 产出文件
| 文件 | 变更 | 归属 |
|---|---|---|
| `godot/scripts/w4/w4_works_min.gd` | 新建（约 836 行） | W1 + F1 |
| `data/w4/w4_works_v1.json` | 新建常量表 | W1 |
| `godot/scripts/economy/w4_session.gd` | +1 行（W4_EXT_MODULES 加 `"works"` 映射） | W1 |
| `godot/scripts/readmodel/n1_session_factory.gd` | +68/−1（`_wire_m2(..., m3)`，works attach + bind_deps；6 个 M3 入口） | W1 |
| `godot/scripts/readmodel/n1_read_model.gd` | +23/−4（works 顶层段；granary 容量加成；finance.works；headline works_*） | W1 |
| `tests/run_n1_works_tests.gd` | 新建，429 断言门禁测试 | T1 |
| `docs/N1_收口/降本增效/evidence/M3/S09/{impl_summary.md,test_summary.md,test_works.log,regression.log,ui_scan.txt}` | 证据 | W1/T1/F1 |

未触碰 `fiscal_v1.gd`、`w4_min_session.gd`、`n1_live_session.gd`、既有测试、`*.gd.uid`、`后续修改方向参考/`。临时自测探针 `tests/_tmp_probe_works.gd` 已由 lead 清理。

## 过程
- **W1（dev-works）**：实现模块 API（create/bind_deps/public_works_remaining/intent_specs/handlers/handle_intent/on_day/apply_ext/snapshot_state/restore_state/read_model_fragment）、工厂 M3 入口、ReadModel 投影；自测 72/0，回归全 exit 0。
- **T1（test-works）**：429 断言（M3/01 §12 的 28 用例全覆盖 + ≥25 断言门槛）：`passed=427 failed=2`（exit 1）。失败为同一实现缺陷：每月 1 日 `works.on_day` 在 `_w4.run_day()` 后按推进后的 clock 请求力役，但 `labor_month` 尚未在当月 production 阶段刷新 → `W4_LABOR_BRIDGE_REJECTED / core:STALE_LABOR_MONTH`。
- **F1（fix-works=dev-works）**：`w4_works_min.gd` on_day +6/−8。lead 原定修法 B（`day==1` 一律跳过）实测会误挡 2/1（实测 2 月首日 labor_month 已同步，t21.7/t21.8/t21.15 要求 2/1 可推进）；dev-works 改为：仅当 `w4_ext("works","corvee_consume")` 返回 `W4_LABOR_BRIDGE_REJECTED` 且 message/error 含 `STALE_LABOR_MONTH` 时静默 `continue`（该失败在 w4_session.w4_ext 中整笔回滚，不写 journal/状态/module_errors/账本；次日起再请求 remaining）。**lead 裁决：接受该修法**——比硬编码 `day==1 && month!=2` 更自洽，且不改白名单外文件；已复核代码（w4_works_min.gd:369-433）。农忙月不请求、`W4_WORKS_SEASON_CLOSED`/`W4_CORVEE_NOT_ELIGIBLE` 跳过逻辑不变。
- **A1（lead）**：审阅 git diff（3 个跟踪代码文件 +2 个 D0 文档；新文件均属白名单）；复跑门禁。

## 门禁复跑（lead，Godot 4.7.2 console，--headless --path P）
| 脚本 | 结果 | exit |
|---|---|---|
| tests/run_n1_works_tests.gd | N1-WORKS RESULT passed=429 failed=0 total=429 | 0 |
| tests/run_lean_smoke.gd | LEAN-SMOKE RESULT passed=26 failed=0 total=26 | 0 |
| tests/run_w4_01_tests.gd | W4-01 RESULT passed=621 failed=0 total=621 | 0 |
| tests/run_n1_budget_tests.gd | N1-BUDGET RESULT passed=88 failed=0 total=88 | 0 |
| tests/run_n1_contract_tests.gd | N1-CONTRACT RESULT passed=89 failed=0 total=89 | 0 |
| tests/run_n1_module_host_tests.gd | N1-MODULE-HOST RESULT passed=41 failed=0 total=41 | 0 |

T1/F1 另跑参考回归：m2_full_wiring 40/0、m2_integration 79/0（均 exit 0）。

## 已知事实与裁定
1. **默认夹具国库粮=0**：`data/w4/w4_fiscal_params.json` initial_treasury_grain_he=0 且 run_day 不触发 W3 harvest → `build_wired_m3_default()` 直接开工按契约返回 `INSUFFICIENT_GOODS`（符合校验顺序）。成功路径测试使用合法自定义夹具（两处 initial_treasury_grain_he 同时设为 ≥120，如 3000），规则常量仍为默认 60/200/120；不改 data 文件。**裁定：接受**；对 S11 三年测试的影响：三年主链的 S09 开工需初始国库粮>0 的合法初始夹具（或先通过合法财政/收成路径取得库存），由 T3 按其测试卡口径处理并在证据中说明。
2. **首月可获授 60 工日当日完工**：真实 `FiscalV1.corvee_consume_for_works` 月度额度=成年男×4、年度=成年男×30；S09 只按「当前可消费工日」推进（每 1 工日=+1 进度），不可消费时不白送；S09 卡无「每日最多 1 工日」规定。**裁定：接受**。
3. **月首日 STALE 静默跳过**：见 F1；失败请求零副作用，1/2/10/11/12 月 1 日若未同步则 2 日续推，2/1 可正常推进。属对既有 W4-01 刷新时点的最小适配，不改 W4-01/W3。
4. **白名单**：本次未扩展；W2 白名单见 TASKS.md §并行约束（基于 A1 完成态）。

## 下一步
放行 W2（dev-market）开发 S10 最小粮价与官市模块。
