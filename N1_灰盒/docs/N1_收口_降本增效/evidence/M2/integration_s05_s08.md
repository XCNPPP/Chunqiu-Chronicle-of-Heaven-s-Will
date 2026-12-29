# M2 批（S05 官员 + S08 预算）主控集成记录

- 分支：`n1-lean`；集成时间：2026-12-29；执行：lead（S05 由 dev-s05、S08 由 dev-s08 交付，见各自报告）
- 集成门禁：`tests/run_n1_m2_integration_tests.gd` → `N1-M2 INTEGRATION RESULT passed=79 failed=0 total=79`，exit 0

## 1. 宿主接线（lead 落，不改 W4-01 规则文件）

| 文件 | 改动 | 作用 |
|---|---|---|
| `godot/scripts/economy/w4_session.gd` | `W4_EXT_MODULES`（officials/budget）+ `w4_ext(module,kind,args)` + `_ext_call` + `from_snapshot_w4` 重演 `w4_ext` journal 条目 | 模块对 W4 财政容器的自动机械改动一律经 `w4_ext`：成功写 journal（op=w4_ext）并刷新 hashes；失败按检查点回滚；成功但 `FiscalV1.validate_container` 不过也回滚并返回 `W4_EXT_INVARIANT`。重演时按 journal 逐条重放，保证快照一致性校验不误报。 |
| `godot/scripts/core/n1_live_session.gd` | 模块宿主：`attach_module(name, module)`、模块状态进入快照 `modules`、恢复时把快照 `modules[name]` 传给 `restore_state`、`run_day` 在 W4 `run_day` 之后依次调用各模块 `on_day(self)`、`read_model` 收集各模块 `read_model_fragment([])` 传入 view.modules | 官员/预算作为可选模块挂在会话上，核心会话（M1 路径）不挂模块时行为不变。模块 `on_day` 失败不静默：汇总进 `module_errors` 返回。 |
| `godot/scripts/readmodel/n1_read_model.gd` | `build` 合入 `modules`：`officials` 取模块 section；`finance.budget` 取 budget 模块 section；`headline` 合并各模块 `headline_extra`（不覆盖核心字段）；`available`/`rule_versions` 反映已接入模块 | 只读投影由模块提供纯数据，读模型统一装配；`sections` 切片只返回请求的顶层 section（外加 schema_version）。`w5=1`（官员已接）；`w6=0`（AI 未接）；`w7=0`（天意未接）。 |
| `godot/scripts/readmodel/n1_session_factory.gd` | `_wire_m2`/`build_wired_m2`/`build_wired_m2_default`/`restore_wired_m2`/`restore_wired_m2_default` | M2 批统一装配：`N1LiveSession` + `W4MinSession` + `officials`(w5_min_session) + `budget`(w4_budget_min) + `N1IntentGateway`；恢复路径由 `attach_module` 触发各模块 `restore_state`。M1 的 `build_wired`/`restore_wired_default` 保持不挂模块。 |

## 2. 集成测试覆盖（79 断言）

- I1 夹具加载；I2 `build_wired_m2` 成功且返回三模块。
- I3 意图目录：`ai` 含 7 个意图（W4 三税政 + official_appoint/official_dismiss + budget_amend/budget_release_reserve）；`ui_destiny` 无预算/官员意图。
- I4 只读投影：`officials.available=true`、8 名官员、8 区 execution_modifiers；`finance.budget.available=true` 且 `source=real_rules`；`headline` 合入 `officials_dynamic` / `budget_reserve_qian` / `budget_arrears_qian_total`；`meta.rule_versions {w4_schema:1,w5:1,w6:0,w7:0}`；`available.officials=true`；sections 切片（含 meta 时）只返回请求键。
- I5 经 Gateway 落账：先 `official_dismiss`（初始 8 官均在任，o_baiqia 在丞相职）→ 罢免后 chancellor 空缺；`official_appoint`（o_baiqia → chancellor）成功 effective；`official_appoint`（o_duzhi → chancellor，职位已被占）被拒；`ui_destiny` 提交 `official_appoint` 被拒（`UNKNOWN_INTENT`，不在其 catalog；网关对不在 catalog 的 kind 统一返回 UNKNOWN_INTENT，见 S02 契约 4.4 同类断言）；`budget_amend`（offline，qin_qixi/public_works +250）成功；期初 `budget_release_reserve` 被拒（预备费余额 0）；超额追加（999999>50000）被拒；治理后现金总额守恒（1,000,000）；任免与预算落账字段正确。
- I6 运行 359 天到 -770/12/30：12 次月结（`last_settled_year_month` 以 `/12` 结尾）；8 区四类**已付 + 欠项 = 8 × 8400 = 67200**（public_works 不月付、extra 未付作废不欠）；qin_qixi 预备费 > 0；各私仓与国库非负；**现金总额 1,000,000 守恒**；`headline.budget_reserve_qian` / `budget_arrears_qian_total` 与预算段一致；`officials_dynamic` 仍为字符串；回执含 `budget_settle_month` 与 `official_appoint`。
- I7 JSON 往返：推进 1 天进入 -769/1/1（新年 paid_this_year 归零）→ `snapshot()` → `JSON.stringify` → `JSON.parse_string` → `Factory.restore_wired_m2` 成功；恢复后意图目录含 budget_amend；恢复瞬间指纹一致且现金守恒；原会话与恢复会话各经 Gateway 释放预备费 40 钱→ritual 成功；两会话各续跑 30 天到 -769/2/1，指纹逐字段一致、现金守恒。
- I8 确定性：同种子两次装配各自提交同一组官员/预算意图并运行 60 天，指纹一致、现金守恒。

运行 390 天时点实测现金分布（守恒 1,000,000）：国库 269673 + 八区私仓合计 705537 + 外部部门 21442 + 费用沉没 3348 = 1,000,000；预算已付（年）= 每区 official_salary 200 / military 300 / ritual 100–140 / relief 100。

## 3. 回归（lead 实测，均 exit 0）

| 套件 | 结果 | 耗时 |
|---|---|---|
| `run_lean_smoke.gd` | LEAN-SMOKE 26/0 | 1.0s |
| `run_w4_01_tests.gd` | W4-01 621/0 | 15.8s |
| `run_n1_contract_tests.gd` | N1-CONTRACT 89/0 | 1.6s |
| `run_n1_module_host_tests.gd` | N1-MODULE-HOST 41/0 | 1.5s |
| `run_n1_officials_tests.gd` | N1-OFFICIALS 83/0 | 8.8s |
| `run_n1_budget_tests.gd` | N1-BUDGET 88/0 | 27.4s |
| `run_n1_m2_integration_tests.gd` | N1-M2 INTEGRATION 79/0 | 64.0s |
| `run_n1_offline_year_tests.gd` | pass=112 fail=0 | 48.6s |
| `run_lean_m1_ui_tests.gd` | LEAN-M1-UI 122/0 | 12.6s |
| `run_w1_tests.gd` | 223/0 | — |
| `run_w2_02_tests.gd` | 99/0 | 1.0s |

UI 只读静态扫描：`godot/scripts/ui` 下无 `submit(` 调用。

## 4. 已知限制 / 留给后续步骤

- 官员与预算目前只在 ReadModel 与治理意图层可用；界面页（官员/预算/国君/天意）尚未接线：S06 只读 AI 页、S07 天意/纪要与壳层接线；官员/预算的**只读界面投影与截图**需在 S06/S07 之后由 lead 补一轮只读页接线（或并入 S07 壳层改动），以满足 M2 用户门的「官员影响数据截图、预算欠项/预备费示例、仍只读红线界面截图」。界面层不得提交治理意图。
- `headline.tax_due_qian_ytd` / `tax_collected_qian_ytd` 仍为 null（按 02 契约 `03` 的 S06+ 前口径，待后续汇总字段；不伪造 0）。
- 预算预备费镜像字段为 `external_sector_cash_qian` 的一部分（S08 报告 §6 已记录），S09 仓廪工程与 S10 粮价接入时需通过 `budget.claim_public_works` 及 `w4_ext` 约定走同一现金池。
- W4 回归套件有既有 ObjectDB 泄漏警告（非本轮引入）。
