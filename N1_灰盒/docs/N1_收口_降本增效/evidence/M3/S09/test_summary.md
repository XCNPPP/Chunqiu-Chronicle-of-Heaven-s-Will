# S09 最小仓廪工程 门禁测试总结（test_summary）

- 日期：2026-12-30
- 编写者：测试子代理 test-works（只写测试与证据，未改任何业务代码/数据/既有测试/设计文档）
- 测试文件：`tests/run_n1_works_tests.gd`
- 证据目录：`docs/N1_收口_降本增效/evidence/M3/S09/`（impl_summary.md、test_summary.md、test_works.log、regression.log、ui_scan.txt）

## 1. 运行命令与结果

```
$g = 'D:\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe'
$P = 'D:\AI做游戏\春秋战略游戏\N1_灰盒'
& $g --headless --path $P --script res://tests/run_n1_works_tests.gd
```

- 退出码：**1**（存在 2 条失败断言，均为实现缺陷信号，见 §4）
- 结果行：`N1-WORKS RESULT passed=427 failed=2 total=429`
- 断言总数：**429** 条（覆盖设计 §12 测试矩阵 28 个用例，t01–t28，另含边角/校验顺序/对照断言）
- 测试离线运行：无网络、无真实大模型调用（t28.x / t28.y 静态检查通过）

## 2. 覆盖映射（28 用例 → 测试函数，断言名以 tXX.N 标注在 run_n1_works_tests.gd 与 test_works.log 中）

| 用例 | 测试函数 | 内容 |
|---|---|---|
| t01 | `_t01` | 夹具常量与默认常量（200/120/60/600/3/窗口 1–15） |
| t02 | `_t02` | 默认夹具(grain=0)开工 → INSUFFICIENT_GOODS 且预算/粮/works 状态不变 |
| t03 | `_t03` | 真实常量 60/200/120 成功路径 + 自定义夹具仅改初始粮（两处 3000） |
| t04 | `_t04` | 0→1→2→3 全流程 + 满级后再开工 → MAX_LEVEL |
| t05 | `_t05` | 有 active 再开工 → ALREADY_ACTIVE |
| t06 | `_t06` | 16 日窗口关闭 → WORKS_WINDOW_CLOSED |
| t07 | `_t07` | 未知地区 → UNKNOWN_REGION |
| t08 | `_t08` | 非法 project_type：网关 schema=INVALID_PAYLOAD / handler=INVALID_PROJECT_TYPE |
| t09 | `_t09` | 预算不足 INSUFFICIENT_BUDGET / 国库粮不足 INSUFFICIENT_GOODS，拒绝前后状态不变 |
| t10 | `_t10` | 成功开工后同地区再开工（新 key）→ ALREADY_ACTIVE 且不重复扣 |
| t11 | `_t11` | 校验顺序：预算/粮都不足 → 先报 INSUFFICIENT_BUDGET（§6.2 第 10 步先于第 11 步），无部分副作用 |
| t12 | `_t12` | 成功开工：预算/国库粮/财政账本/works 账本/收据/读模型一致 |
| t13 | `_t13` | 收据三时相 before/after/result 与回放形态 |
| t14 | `_t14` | 同 client_key 同 digest 幂等（网关回放 + 模块回放 idempotent_replay=true + 跨日跨等级回放），不二次扣 |
| t15 | `_t15` | 同 client_key 异 payload → IDEMPOTENCY_CONFLICT（模块层 + 网关层） |
| t16 | `_t16` | 非农忙月推进：g=granted_days，usage/账本/快照一致，60 完工 |
| t17 | `_t17` | 农忙(3–9 月)不扣不加力役（与无工程对照）；10 月非农忙按 granted_days 推进完工 |
| t18 | `_t18` | 完工容量 +600/级、等级/进度快照、granary 投影一致 |
| t19 | `_t19` | 完工系统收据/事件唯一，后续 run_day 不重复完工 |
| t20 | `_t20` | 快照 JSON 往返 → restore_wired_m3；读档不重扣预算/粮、不重复完工 |
| t21 | `_t21` | 读档续建/续完：work_done=25 中断点恢复续跑，与不中断对照一致 |
| t22 | `_t22` | 未完工跨年保留 work_done：12 月留 25 工日余量，跨年后 1 月续完 35 |
| t23 | `_t23` | 坏 schema / 坏版本快照恢复被拒，无半初始化会话 |
| t24 | `_t24` | ReadModel works 段字段、与账本/投影一致、深拷贝 |
| t25 | `_t25` | M2 旧工厂入口行为不变：无 works 模块/段/意图（available.works=false） |
| t26 | `_t26` | UI 只读静态扫描：godot/scripts/ui 23 文件 hits=0；ReadModel 只读；会话无写旁路方法 |
| t27 | `_t27` | 默认真实夹具最终确认：grain=0 拒绝无副作用，常量 60/200/120 未被替换 |
| t28 | `_t28` | 证据文件完整性与离线约束静态检查 |

## 3. 失败摘要（2 条，均为同一实现缺陷）

| 断言 | 失败信息 |
|---|---|
| t17.16 | `module_errors` 非空：`[{code:W4_LABOR_BRIDGE_REJECTED, message:core:STALE_LABOR_MONTH:当月工日账未同步到 -770-10, module:works}]`（run_day 自 9/30 进入 10/1，非农忙月首日） |
| t22.14 | `module_errors` 非空：`[{code:W4_LABOR_BRIDGE_REJECTED, message:core:STALE_LABOR_MONTH:当月工日账未同步到 -769-01, module:works}]`（run_day 自 12/30 跨入 -769/1/1，新年首日） |

其余 427 条断言全部通过（含 t04 全流程、t14/t15 幂等/冲突、t20/t21 读档续跑、t23 坏快照、t24 ReadModel、t25 M2 旧入口、t26 UI 扫描、t27 默认夹具）。

## 4. 缺陷根因分析（实现缺陷，非测试问题）

- 现象：`on_day` 在 `_w4.run_day()` 之后按推进后的 clock 调用（设计 §8.2 伪代码明确如此）。每月 1 日 `clock.month==M` 且 `month ∈ corvee_months` 时，`works.on_day` 调 `w4_ext("works","corvee_consume",{days:remaining})`，但 W4/W3 的 `labor_month` 只在 `run_day` 进入当月 1 日的 production 阶段（economy_session.gd `_stage_production`，`day == 1` 时 `ensure_labor_month`）才刷新。因此 clock=M/1 当刻 labor_month 仍为上月 → 桥返回 `W4_LABOR_BRIDGE_REJECTED (core:STALE_LABOR_MONTH)` → 设计 §8.2「其它失败 → 返回失败 → module_errors」→ 当日力役不消费、进度不推进。
- 实测证据（探针，非仓库文件）：fresh(3000)、3/1 开工（农忙）→ 推进到 9/30 → `run_day()` → clock 10/1，返回 `ok:true, code:"OK", module_errors:[{code:W4_LABOR_BRIDGE_REJECTED, message:"core:STALE_LABOR_MONTH:当月工日账未同步到 -770-10", module:"works"}]`，active.work_done 仍 0、works 账本仍仅 works_start 1 条；再 `run_day()` → 10/2 时 `module_errors=[]`、一次授予 60 完工、works 账本 3 条（开工/进度/完工）、levels.qin_qixi=1、capacity_bonus=600、usage 10 月=60。同型：12/30 → 1/1 首日 `STALE_LABOR_MONTH:...-769-01`，1/2 才续完 35。
- 影响：所有非农忙月首日（1、2、10、11、12 月的 1 日）的力役推进被延迟到 2 日；`run_day` 返回的 `module_errors` 在正常推进路径上出现，与设计 T16/T17/T22「非农忙月按 granted_days 推进完工」的意图不符（非农忙推进仅从每日 2 日起生效）。
- 修复方向（供 F1 决策，测试不迁就实现）：
  - A) 桥/FiscalV1 在 `corvee_consume_for_works` 入口先 `ensure_labor_month(clock.year, clock.month)`（与 economy_session `_stage_production` 的 1 日同步对齐），则 1 日首调成功、进度落在 1 日；
  - B) `works.on_day` 在 `clock.day == 1` 的月首日跳过力役请求（不请求、不报错），则进度从 2 日起（t17.19 / t22.17 已允许 1 日或 2 日完工，两种修法均可使 t17.16 / t22.14 通过）；
  - 不建议改序列化/状态结构；修复后重跑本测试应 `failed=0`。

## 5. 测试自身修正记录（仅测试笔误，不涉及业务代码）

1. 新增 `_ok_receipts_of(s, kind)` 过滤 `ok==true` 的收据；t05.8 / t10.7 断言改为「成功收据 1 条 + 拒绝收据 1 条（共 2 条）」。
2. t11 按设计 §6.2 校验顺序（第 10 步预算额度 INSUFFICIENT_BUDGET 先于第 11 步国库粮 INSUFFICIENT_GOODS）改为预算/粮都不足 → INSUFFICIENT_BUDGET；新增 t11.6 / t11.7 覆盖「预算足、粮不足 → INSUFFICIENT_GOODS」。
3. t12.22 改为断言 works 账本 `budget_claimed_after==200` 且 `budget_view.claimed==200`。
4. t20.16 改为从 `snapshot_state().get("works_v1", {}).get("next_project_seq")` 取值（`snapshot_state()` 返回 `{"works_v1": {...}}` 包装）；t21.8 按历法 12 月×30 天改为 `days_after==29`；t23 直调 `restore_state` 修 bad_state 赋值。
5. t17 / t22 按设计口径（设计未钉具体推进日期）做日期稳健化：t17 断言 9/30→10/1 后 `module_errors` 为空（缺陷信号），再推进到 10/2 断言进度 60/60、等级 1 容量 600、usage 10 月=60/3 月=0、B 无工程 usage 为空、完工事件 1 条 tick 在 10 月、账本各 1 条；t22 改为 12/1→12/2 后 drain（月额度 4120−25=4095）再开工，12/3 进度 25/60，跨年 1/1 断言 `module_errors` 为空（缺陷信号）且 work_done ∈ {25,60}，1/2 续完 35 → 60/60（1/1 或 1/2 完工均接受）、等级 1 容量 600、active 清空、完工事件 tick 在 -769/1、无重复扣粮/开工/完工、新年 usage 只计 35、ReadModel 一致。
6. 清除测试脚本内所有字面量 "LLM"（注释/标签改「大模型」），满足 t28.y 离线静态检查。

## 6. 回归结果（详见 regression.log）

全部退出码 0：

| 脚本 | 结果行 |
|---|---|
| run_lean_smoke.gd | LEAN-SMOKE RESULT passed=26 failed=0 total=26 |
| run_w4_01_tests.gd | W4-01 RESULT passed=621 failed=0 total=621 |
| run_n1_budget_tests.gd | N1-BUDGET RESULT passed=88 failed=0 total=88 |
| run_n1_contract_tests.gd | N1-CONTRACT RESULT passed=89 failed=0 total=89 |
| run_n1_module_host_tests.gd | N1-MODULE-HOST RESULT passed=41 failed=0 total=41 |
| run_n1_m2_full_wiring_tests.gd（参考） | M2-FULL-WIRING RESULT passed=40 failed=0 total=40 elapsed_ms=60207 |
| run_n1_m2_integration_tests.gd（参考） | N1-M2 INTEGRATION RESULT passed=79 failed=0 total=79 |

## 7. 白名单遵守

- 新建/修改：`tests/run_n1_works_tests.gd`（新建）、`docs/N1_收口_降本增效/evidence/M3/S09/{test_summary.md,test_works.log,regression.log,ui_scan.txt}`（新建）。
- 未修改任何源码、数据（data/w4/*.json 未动）、既有测试、docs/M3 设计文档、*.gd.uid；未 git commit/push/clean。
- 探针脚本写在系统临时目录（%TEMP%），不在仓库内，未提交。
