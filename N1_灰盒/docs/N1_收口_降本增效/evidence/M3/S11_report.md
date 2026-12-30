# S11 报告 · 三年集成与收口（定稿 · lead A3 总验收）

> 状态：**定稿 FINAL**（T3 草拟 → F3 修复 → T4 按 lead 裁定把 S13 两条性能断言改记录型并重跑全绿 → D2 文档收口 → lead A3 总验收定稿：独立复跑三年门禁 + 快测 + diff 审计，数字已对齐 A3 复核运行）。当前门禁结果 **全绿 exit=0（180/0/180）**。
> 日期：2026-12-30；机器：Godot 4.7.2-stable，Windows，AMD Ryzen 5 9600X 6-Core（12 逻辑核）。
> 证据目录：`docs/N1_收口_降本增效/evidence/M3/S11/`（下称 `S11/`）；机器结果汇编见 `S11/RESULTS.md`。

## 1. 一页结论

三年主链集成门禁 `tests/run_n1_three_year_tests.gd`：**passed=180 failed=0 total=180，exit=0，wall 1186.4s（wall_ms=1185500，A3 独立复核运行）——技术门禁全过**。

- **技术门禁全过（180 条断言）**：
  - 3 个完整游戏年 1080 日主链（逐日 `N1LiveSession.run_day`、每年/每季合法 intent 覆盖、离线脑）；
  - 逐日/每月不变量与守恒（0 违规）；
  - 同种子确定性/重演（快照/投影/意图计数一致）；
  - 多 seed（42/7/2025）3 年健壮；
  - 快照 JSON 往返 + 恢复续 1 年：**数值等价 + 严格类型深比较均 PASS**（F3 已修 3 条类型保真缺陷）；
  - 坏版本/截断快照 fail-closed（24 条）、读档不重复月结/月更/完工/占卜/封存/季纪要；
  - 只读/Fixture 红线静态扫描、性能数字记录（S13 两条为记录型，见下）。
- **F3 修复纳入**：`receipts[i].after.policy.collection_cost_bp` 与 `officials[].age` 的 int/float 类型漂移（3 条严格断言）已由 F3 最小修复转 PASS；详见 `S11/F3_fix_summary.md`。针对性回归全绿：w4_01 621/0、officials 83/0、budget 88/0、works 429/0、market 495/0、m2_integration 79/0、m2_full_wiring 40/0、contract 89/0、module_host 41/0、lean_smoke 26/0。
- **测试口径修正（仅 S13 两条，按 lead 裁定）**：S11 卡 §6 明写性能是「记录 3 年逐日…耗时…给预算建议（例如 3 年 headless <30s 目标，实测为准）」——记录项而非硬门。T3 自设的 `total_ms <= 120000`、`wall_ms <= 600000` 两条硬断言已改为记录型（只断言耗时已计量/数值有效，并 emit NOTE），断言总数仍 180，未删/未放宽任何正确性或守恒断言（其余 178 项逐项不变）。
- **未达项 / 需用户确认（显式列出，不伪造完成）**：
  1. **3 年 headless 性能未达建议目标 30s**：本次实测 run_day 累计 **194811 ms**（avg 180.38 ms/日，max 6274 ms @ -768/12/29），约 195s，为建议目标的 ~6.5 倍；四次实测 T3 197043ms / F3 207968ms / T4 195093ms / A3 复核 194811ms。按卡「实测为准」与 lead 裁定转记录项，**列为未达建议目标，由用户在 M3 门禁决定是否接受**（或另开性能优化任务）。
  2. 测试总墙钟 1185500 ms（~19.8 分钟）>600s：仅记录，非硬门（整套测试含 4 次 3 年会话 + 1 次 720 日重演 + 20+ 次小恢复）。
  3. **页面截图/人工目视未做**：headless 测试环境无法截图；需主控/UI 代理用真实 session 跑完 1 年后补做 ≥6 页 1280×720 并归档 `S11/screenshots/`。
  4. **真实 LM Studio 只读展示未验证**：本机无该环境，仅验证离线/mock（`model_source=offline`、`llm_calls=0`）。
  5. **范围外未做**：完整 W2-03/W4-03/W4-06、完整 W5/W6/W7、地图新层、正式美术等范围外项未做（见 §12）；文档收口（README/04_执行任务板/CHANGELOG/backlog_after_lean.md）已由 D2 完成。
- 回归矩阵：33 脚本中 32 个 exit=0；`run_n1_offline_year_tests` 在矩阵采集器内 exit=-1（55.9s 被采集器超时中断，无 RESULT），**单独重跑 exit=0、112/0/112**（57s），归类采集器耗时上限/环境，非断言失败。

## 2. 运行配置

- 装配：`Factory.build_wired_m3_full(fx, seed, "QIN")`；模块顺序 `officials, budget, works, market, destiny, ai`（`module_names()` 实测一致）。
- 种子：主链 seed=42；多种子 42、7、2025；nation=QIN；初始 clock `-770/01/01`，结束 clock `-767/01/01`（1080 日）。
- 离线脑：`N1AIBrain.new(null, "")`（S06 季纪要/离线，`model_source=offline`，无网络/无真实 LLM）；不提交 AI 意图（按 M3/04 §2.3 驱动规则）。
- 驱动脚本：每季/每年经 `gateway.submit(actor, {...})` 提交合法 intent，只读 `read_model()/clock_snapshot()/snapshot()` 决策，无随机、无私有字段：
  - 每年：`tax_policy_set`（W4-01 税政）、`official_dismiss` + `official_appoint`（S05 任免）、`budget_amend`（S08）、`works_start`（S09，主区 qin_qixi 逐年 0→3 完工）、`destiny_divine` + `destiny_dream_send` + `destiny_dream_seal`（S07）、`market_sell`（平粜 ≥11500，实际第 1 年及之后）与 `market_buy`（≤9000，实际第 2 年起）各 1 次成功。
  - 季纪要由 `run_day` 在季度末自动生成（每年 4 次）；月结/月更/完工日进度按 A0 裁决顺序由 `run_day` 驱动。
- **初始夹具披露（合法自定义初始状态）**：默认 `data/w4/w4_fiscal_params.json` 的 `initial_treasury_grain_he=0`，且 M3 `run_day` 不触发 W3 harvest → 默认夹具 day1 `works_start` 会按真实规则返回 `INSUFFICIENT_GOODS`。本测试不改 `data/`，在内存中把 `w4_fiscal_params` 与 `w4_initial_treasury` 两处 `initial_treasury_grain_he` 同设为 3000（其余全部真实默认规则常量）。合法性：合法整数初始国库粮；力役桥月度额度=成年男×4、年度=成年男×30，仓廪每级 60 工日仅由 granted_days 支付（不白送，农忙月不扣力役），完工容量 +600/级、成本预算 200/级、成本粮 120/级均走真实规则。种子/证据不依赖改 data。
- 命令：`& $G --headless --path $P --script res://tests/run_n1_three_year_tests.gd`（完整命令见 `S11/RESULTS.md` §1）。
- 测试矩阵（命令 / 数字 / 退出码 / 耗时）：

| 命令 | 数字 | 退出码 | 耗时 |
|---|---|---|---|
| `--check-only` 语法校验 | — | 0 | <5s |
| 完整三年门禁（A3 复核，最终） | passed=180 failed=0 total=180 | 0 | wall_ms=1185500（采集器 WALL_S=1186.4） |
| 完整三年门禁（T4） | passed=180 failed=0 total=180 | 0 | wall_ms=1187652（采集器 WALL_S=1188.5；留档 `regression/t4_final_195093ms/`） |
| 完整三年门禁（F3 修复后） | passed=178 failed=2 total=180（2 条 S13 性能硬门） | 1 | wall_ms=1218554 |
| 完整三年门禁（T3 初始） | passed=175 failed=5 total=180（3 类型 + 2 性能） | 1 | wall_ms=1194929（1195.7s） |
| 历史日志 | `regression/t3_three_year_175_5.log`、`regression/f3_three_year_178_2.log`、`regression/f3_three_year.log` | — | — |

## 3. 结果数字（seed=42，1080 日，全 PASS）

- 意图成功（拒绝 0）：tax_policy_set 3、official_dismiss 3、official_appoint 3、budget_amend 3、works_start 3、destiny_divine 3、destiny_dream_send 3、destiny_dream_seal 3、market_sell 3、market_buy 3。
- S09 仓廪：works_start 3 次、works_completed 3 次（seq 1..3、年份 -770/-769/-768）；主区 `qin_qixi` levels 0→3、capacity_bonus=1800（=3×600）；其余 7 区 0；终态 active 为空。预算认领（`budget.ledger` 的 `claim_public_works`）3×200=600；成本粮 120×3=360（`works_grain_deduct` 3 笔累计 360）；`budget.claimed` 按 S08 规则年末作废，终态（跨年日）为 0（已断言）。
- S10 官市：成功买 3 / 卖 3（共 6 笔），全 `status=effective`；终态 8 区价格均 8900bp（区间 [5000,20000]，月步 ≤2000）；月历史窗口 96 条、无重复 (region,ym)、last_ym=-768/12；`fee_memo_qian=27`（==Σfee=27）；库存≥0、月净额≤200、预算 `monthly_op` 账重置不变量全 0 违规。手续费方向：留存国库（`treasury_retained_implicit`），不动 sink/external（S06 断言 sink=257→257、external=1600→1600、ΔT=-174、ΔP=+174）。
- S07 天意：divine/dream_send/dream_seal 各 3；托梦国君回合每年 2 条；封存年 -768、文本为年末封存文本；`llm_calls=0`。
- S06：季纪要 12 次（每年 4），`model_source=offline`。
- S08 预算：月结 36 次（每月 1 次，dup ym=0），last_settled=-768/12。
- 终态：`treasury_cash=125200 treasury_grain=2640 private_total=812025`；回执 `budget_settle_month=36`、`works_completed=3`、`offical_tax_exec=24`、`works_start=3`、`market_buy/sell` 各 3 等（S03 回执核账 PASS）。
- 断言数：180（180 PASS / 0 FAIL）；日志原文 `=== N1-THREE-YEAR RESULT passed=180 failed=0 total=180 wall_ms=1185500 ===`、`=== N1-S11 RESULT passed=180 failed=0 total=180 ===`。

## 4. 不变量清单（全部 PASS，0 违规）

| 不变量 | 断言入口 | 结果 |
|---|---|---|
| 时钟 days_elapsed/日历每日 +1 一致 | `_std_asserts`「时钟不变量（每日）」/ `_daily_invariants` | PASS |
| 财政/力役非负（国库现金、国库粮、民间现金、力役折减 bp） | `_std_asserts`「财政/力役非负」 | PASS |
| 预算 reserve/extra/arrears/paid/claimed 非负 + 月结幂等（last_settled==上月） | `_std_asserts`「预算不变量（每月）」 | PASS |
| 仓廪等级≤3、容量=等级×600、active 进度<需求且等级<3、完工事件 seq 连续 | `_std_asserts`「仓廪不变量（每月）」 | PASS |
| 官市价格夹紧、月净额≤200、月操作账、库存≥0、月更步长≤2000、历史去重/seq | `_std_asserts`「官市不变量（每月）」 | PASS |
| 交易守恒 ΔT+ΔP=0、buy/sell 分侧、fee=floor(gross×200/10000)、触发价、effective | `_std_asserts`「官市交易守恒（逐笔）」 | PASS |
| 运行期失败零计数（run_day_fail=0、module_errors 空） | `_std_asserts`「运行期失败零计数」 | PASS |
| 预算认领/粮成本对账（claim_public_works 3×200=600；works_grain_deduct 3×120=360） | P8 S07 财政/仓廪账本账 | PASS |
| 回执核账（成功意图数==成功回执数；完工回执==事件；tick 非降序） | P8 S03 / S03/S11 | PASS |
| 官市账户总账守恒、sink/external 不变、fee_memo==Σfee | P8 S06 / S23 | PASS |
| 投影==状态（works/market 明细逐项） | P8 S22 | PASS |
| 公共工程剩余额度 == finance.budget.public_works_available 且 ≥0 | P8 S19/S22 | PASS |
| read_model available 全 true/source=real_rules/meta.fixture=false/read_only=true | PART 5、P8 S01 | PASS |
| 严格类型保真（快照往返/恢复续跑/只读投影） | PART 3（PASS 61/76/78，F3 修复后） | PASS |

## 5. 确定性（PASS）

- 同 seed=42 两次全新构建、同脚本 1080 日：最终 `snapshot()` 深比较相等、关键只读投影（works/market/officials/destiny/ai）相等、意图计数相等。
- `hash.txt`（最终）：seed=42 两次均 `b30aa90c0b502d06f134ab86212241094ba421c86c852901d4d574efc26440fb`；seed=7 `4905559220112d282e876a2741b95c55e0a8d8f2c1d4f3da98ceead9186e6815`；seed=2025 `ffeca2f1549086101a855ba8d48715a6fdcbb8dbcd5b1842062fdae7c0396d04`（P7 仅记录，严格断言只用于同种子两次）。
- 说明：F3 修复后 `containers.fiscal_v1` 的 `tables_hash` canonical 序列化由 `200.0` 变 `200`，seed=42 快照 sha256 由 T3 的 `c35bc988…` 变为 `b30aa90c…`（预期内；连续运行与恢复两侧一致，回归全绿）。

## 6. 读档续跑（P3；22 条全 PASS，含 3 条严格类型断言）

- 切分：第 720 日（-768/01/01）快照 → `JSON.stringify` → `JSON.parse_string` → `Factory.restore_wired_m3(parsed, fx, true)` ok（restore_ms=169147，json=2687036 字节）→ 续跑 360 日。
- 不重复逐项（对照 T2 注：第 720 日切分，非 M3/04 建议的第 540 日；切分点对不重复结论无影响，如主控需 540 日可另跑）：月结 24→36（+12，36 个 ym 唯一）、月更窗口 96 条/12 个新 closed ym（-768/01..12）各 1 组、完工 2→3（+1，年份逐年各 1）、divine/dream_send/dream_seal 各 2→3、季纪要 8→12（+4 仅第 3 年）、托梦国君回合每年 1 次（llm_calls=0）；恢复后立即统计==存档前（读档未触发重复写入）。
- 严格快照/投影深比较 **全部 PASS**（PASS 61 恢复后立即快照==存档快照；PASS 76 恢复续跑 1 年终态快照==连续 3 年终态；PASS 78 恢复续跑关键只读投影==连续 3 年投影）：F3 已修 `receipts[7].after.policy.collection_cost_bp` 与 `officials[0].age` 的 int/float 类型漂移；数值等价（`_soft`）三条同样 PASS。坏快照 24 条全 PASS（会话级 6 + W4/模块级 13 + 截断/空 + 被拒后原快照可恢复）。S10 小会话复验：day30 快照恢复再跑 1 日不新增月更/不改 last_ym/last_settled；截断 JSON 解析被拒；day16 三类非法意图均被拒且除 receipts/next_receipt_no 外快照一致（回执 +3 ok=false）。

## 7. 性能（实测记录项；未达建议目标 30s 交用户决定）

- 三次实测（seed=42，1080 日 `run_day` 逐日累计）：

| 运行 | run_day 累计 total_ms | avg_day_ms | max_day_ms | 总墙钟 wall_ms | 结果 |
|---|---|---|---|---|---|
| T3 初始 | 197043 | 182.45 | 6347 | 1194929 | 175/5/180 |
| F3 修复后 | 207968 | 192.56 | 6794 | 1218554 | 178/2/180 |
| T4 | 195093 | 180.64 | 6339（@ -768/12/29） | 1187652 | 180/0/180 exit 0 |
| **A3 复核（最终）** | **194811** | **180.38** | **6274**（@ -768/12/29） | **1185500** | **180/0/180 exit 0** |

- 最终其他数字：2 年快照 JSON 2687036 字节，恢复（含 720 日重演）169147 ms；3 年 `read_model()` JSON 284052 字节（≤512KB）；seed=7 194798 ms、seed=2025 197214 ms；主链驱动 wall=199272 ms。
- **测试口径说明**：S13 两条断言已按 lead 裁定改为记录型（依据 S11 卡 §6「记录 3 年逐日…耗时…给预算建议（例如 3 年 headless <30s 目标，实测为准）」）：PASS 179 仅断言 `total_ms > 0 and days == 1080`，PASS 180 仅断言 `wall_ms > 0`；并 emit NOTE「S13 三年主链 run_day 累计 194811 ms > 建议目标 30000 ms（S11 卡实测为准），列为未达建议目标，由用户决定是否接受；wall_ms=1185357」。PART 6 原有记录与 NOTE 保留。未删除/放宽任何正确性或守恒断言，180 总数不变、其余 178 项逐项不变。
- **未达项**：实测约 195s（avg ~180.4ms/日，max 6274ms），**未达 S11 卡建议目标「3 年 headless <30s」（约 6.5 倍）**；按卡「实测为准」转记录项，**列为未达建议目标，由用户在 M3 门禁决定是否接受**（或另开性能优化任务）。总墙钟 ~19.8 分钟同属记录项（非硬门）。
- 机器为 Ryzen 5 9600X（12 逻辑核）非受限沙箱；未做逐函数热点剖析，初步判断单日成本集中在 `_stats`/`_monthly_invariants`/`read_model()` 全量深拷贝与 JSON 化（测试不变量采样开销也计入 total_ms）。如需达标由主控决定优化方向或调整门（勿改公式/不变量）。

## 8. 只读 / Fixture 扫描（PASS）

- `static_scan.txt`：`ui_files_scanned=22 forbidden_hits=0 submit_files=0`、`destiny_controller_w3_w4_write_hits=0`、`new_modules_rand_net_llm_hits=0`、`three_year_test_self_hits_after_strip=0`。
- UI 目录无 `gateway.submit`/`N1IntentGateway.submit`/W3/W4 直接写口/治理提交按钮；唯一提交口为天意控制器 `ui_destiny`（仅 4 类天意 intent：destiny_divine/dream_send/dream_seal/annotation_set）。
- ReadModel：available 全 true、source=real_rules、meta.fixture=false、meta.read_only=true、seed=42、JSON 284052 字节可序列化。
- **页面截图（≥6 页、1280×720）与目视：未做**（headless 测试环境无法截图；需主控/UI 代理由真实 session 跑完 1 年后补截并归档到 `S11/screenshots/`）。列出缺项以便用户门裁决。

## 9. 回归结果

- 矩阵（`S11/regression_matrix.log`，33 脚本，均有单脚本原始日志 `S11/regression/<script>.log` 与 `S11/reg_<script>.log` 副本，矩阵为 T3/T4 阶段记录，A3 未重跑全矩阵、只做关键快测）：32 个 exit=0（含 S01 `run_lean_smoke` 26/0、W1 **223/0**、W2-01 **60/0**、W2-02 **99/0**（仓库实测 99；任务提示写 97，以仓库为准）、W2-03 103/0、W2-04 102/0、W2-05 150/0、W2-06 64/0、W3-01..09 合计 **2530/0**、W3-v8-bridge 323/0、W3-fix-agronomy-replay 44/0、W4-01 **621/0**、S02 契约 89/0、模块宿主 41/0、S05 官员 83/0、S08 预算 88/0、S06 AI 112/0、S07 天意 142/0、S01 UI 122/0、M2 集成 79/0、M2 全接线 40/0、S09 仓廪 429/0、S10 官市 495/0 等）。
- **A3 总验收快测（lead，2026-12-30，全 exit 0）**：`run_lean_smoke` 26/0（1.1s）、`run_w4_01_tests` 621/0（16.4s）、`run_n1_works_tests` 429/0（72.2s）、`run_n1_market_tests` 495/0（62.2s）、`run_n1_three_year_tests` 180/0/180（wall 1186.4s，run_day 累计 194811ms）。
- `run_n1_offline_year_tests`：矩阵中 exit=-1（55.9s，采集器超时中断，日志无 RESULT）；**单独重跑**（`S11/reg_run_n1_offline_year_tests_rerun.log`）exit=0、57s、`passed=112 failed=0 total=112` → 归类「采集器耗时上限/环境（非断言失败）」。
- **F3 修复后针对性回归（全 exit=0；`S11/F3_fix_summary.md` §4.3、`regression/f3_fast_regression.log`）**：run_w4_01 621/0、run_n1_officials 83/0、run_n1_budget 88/0、run_n1_works 429/0、run_n1_market 495/0、run_n1_m2_integration 79/0、run_n1_m2_full_wiring 40/0、run_n1_contract 89/0、run_n1_module_host 41/0、run_lean_smoke 26/0。
- 未在矩阵运行的脚本（按卡点名但仓库不存在或不在本次范围）：`run_lean_m1_year`、真实 LM Studio 类脚本；`run_n1_three_year_tests` 自身结果见 §1（180/0/180 exit 0）。

## 10. 证据清单（`S11/`）

- `RESULTS.md`（机器结果汇编，T4 最终）
- `tests_three_year.log` / `three_year.log`（36762 字节、289 行，两份内容相同，完整 stdout 与全部 180 条 PASS 行；A3 复核运行覆盖）；`three_year_console.log`（327 行，含 `EXIT=0 WALL_S=1186.4`）
- `hash.txt`、`perf.txt`、`static_scan.txt`（均本次运行覆盖）
- `F3_fix_summary.md`（F3 修复记录）
- `regression/` 下历史证据副本：`t3_three_year_175_5.log`（T3 175/5 控制台日志）、`f3_three_year.log`、`f3_three_year_178_2.log`、`f3_tests_three_year_178_2.log`、`f3_fast_regression.log`、`t4_final_195093ms/`（T4 最终运行全套：RESULTS/RESULTS 旧版、hash/perf/static_scan/three_year.log/console、S11_report_T4_draft.md）
- `regression_matrix.log`、`regression/`（33 份原始日志）、`reg_*.log`（33 份副本）

## 11. 修复记录

### 11.1 F3（fix-s11）：类型保真缺陷修复
- 根因：Godot 4.7 `JSON.parse_string` 把 JSON 整数面值解析成 float；连续运行与读档路径归一化时机不一致，导致同值异型。
- 改动 1：`godot/scripts/economy/w4_session.gd:115-122`（`create_w4`）在 `s._params` 取值后、`build_initial_state` 前，对 `FiscalV1.POLICY_KEYS` 中标量（非数组）且 `ValueUtils.is_integral` 的整值 float 归一为 int（数组 `busy_months`/`corvee_months` 跳过）。
- 改动 2：`godot/scripts/w5/w5_min_session.gd:63-69`（`create`）对 `offices`/`factions`/`officials` 使用与 `restore_state` 相同的 `_deep_intify`。
- 影响与边界：不改真 float 字段、不升快照版本、不加字段、不改测试断言与数据；`tables_hash` 由 `200.0` 变 `200` 属预期内，由 w4_01 等回归覆盖。
- 验证：3 条类型断言（PASS 61/76/78）转 PASS；针对性回归全绿（§9）；详见 `F3_fix_summary.md`。

### 11.2 T4（test-s11-fix）：S13 性能断言改记录型 + 完整重跑
- 改动：`tests/run_n1_three_year_tests.gd` 仅 S13 两条 `_ok` 改记录型 + 新增 NOTE if/else；旧：`_ok(total_ms > 0 and total_ms <= 120000, "S13 三年主链 run_day 累计耗时 ≤ 120000ms（120s 回归门）", ...)`、`_ok(wall_ms <= 600000, "S13 三年主链测试总墙钟 ≤ 600s", ...)`；新：`_ok(total_ms > 0 and int(stA.get("days", 0)) == TOTAL_DAYS, "S13 性能记录：三年主链 run_day 累计耗时已计量（记录项，非硬门；S11 卡实测为准）", ...)`、`_ok(wall_ms > 0, "S13 性能记录：测试总墙钟已计量（记录项，非硬门）", ...)` + NOTE。
- 依据：S11 卡 §6「记录 3 年逐日…耗时…给预算建议（例如 3 年 headless <30s 目标，实测为准）」+ lead 裁定。
- 验证：`--check-only` exit 0；完整重跑 180/0/180 exit 0，wall_ms=1187652，total_ms=195093；证据/报告同步更新。

### 11.3 A3（lead）：总验收定稿
- 独立复跑：`run_lean_smoke` 26/0、`run_w4_01_tests` 621/0、`run_n1_works_tests` 429/0、`run_n1_market_tests` 495/0（全 exit 0）；完整重跑 `run_n1_three_year_tests` → `N1-THREE-YEAR RESULT passed=180 failed=0 total=180 wall_ms=1185500`、`N1-S11 RESULT passed=180 failed=0 total=180`，exit 0（WALL_S=1186.4）；`run_day` 累计 194811ms（avg 180.38，max 6274 @ -768/12/29），seed=7 194798ms、seed=2025 197214ms，restore_ms=169147；快照 hash 与 T4 一致（seed42 `b30aa90c…c26440fb`、seed7 `49055592…186e6815`、seed2025 `ffeca2f1…0396d04`）。
- 证据：A3 运行覆盖 `S11/{three_year.log,tests_three_year.log,three_year_console.log,hash.txt,perf.txt,static_scan.txt}`；T4 全套留档 `S11/regression/t4_final_195093ms/`。
- 清理：F3/T4 因 lead 笔误路径误建的重复目录 `docs/N1_收口/降本增效/` 已由 lead 删除，正式证据仅存于 `docs/N1_收口_降本增效/evidence/M3/S11/`。
- 文档：D2（doc-s11）更新 5 份文档并新建 `backlog_after_lean.md`，链接核对 `ALL LINKS OK`；lead 把各文档中最终性能数字对齐为 A3 复核运行值（194811ms / 180.38 / 6274 / 1185500 / WALL_S=1186.4）。

## 12. 未做 / 范围外 / 需要主控确认

1. **性能未达建议目标（用户已裁决接受现状、不进行性能优化）**：3 年 headless 实测 194811 ms（~195s，avg 180.38ms/日，max 6274ms；A3 复核运行），未达 S11 卡建议目标 30s（~6.5 倍）；总墙钟 1185500 ms（~19.8 分钟）超 600s 仅记录。按卡「实测为准」与 lead 裁定已转记录项；用户 2026-12-30 裁决「接受现状，不进行性能优化」，BL-01/BL-02 留 backlog。
2. **页面截图/人工目视未做**：headless 无法截图；需主控/UI 代理补做 ≥6 页 1280×720 并归档。
3. **真实 LM Studio**：M3 用户门时点（2026-12-30）已在本地 `127.0.0.1:1234` 验证 `qwen3vl-4b-instruct`：`tests/run_n1_ai_live_lmstudio.gd` 12/12（elapsed_ms=4833，日志 `evidence/M3/live_lmstudio_2026-12-30.log`）；三年主链本身仍走离线/mock。
4. **范围外未做**：W2-03/W4-03/W4-06、完整 W5/W6/W7、地图新层、正式美术、生产链、外交/军事/礼制深度等；README/04_执行任务板/CHANGELOG/backlog_after_lean.md 已由 D2 更新/新建。
5. **初始夹具**：`grain=3000`（两处 `initial_treasury_grain_he`）合法自定义初始状态披露，见 §2；未改 data。
6. **回归采集器超时**：`run_n1_offline_year_tests` 矩阵 exit=-1（55.9s）但单独重跑 112/0 exit=0（57s）；采集器单脚本耗时上限导致，非断言失败。
7. **切分点**：读档续跑使用第 720 日切分（M3/04 建议第 540 日）；不重复与终态一致性结论已验证，如需 540 日可另跑。
8. **AI 不上报意图**：按 M3/04 §2.3 驱动脚本不提交 AI 意图（仅验证离线 `model_source=offline`，不干扰主链）。
9. `claimed` 口径：S08「claimed 年末作废、不跨年」（`_year_reset`），终态跨年日 claimed=0；认领事实以 `budget.ledger` 的 `claim_public_works` 3×200=600 对账（非缺陷）。
10. **白名单**：T4 仅改 `tests/run_n1_three_year_tests.gd`（仅 S13 两条断言 + 相邻 NOTE）、`docs/N1_收口_降本增效/evidence/M3/S11/*`、`docs/N1_收口_降本增效/evidence/M3/S11_report.md`；未改业务代码/数据/既有测试/设计文档/其他 evidence；未 git commit/push/clean；无 `_tmp*` 残留。
11. **路径提示**：全部正式证据位于 `docs/N1_收口_降本增效/evidence/M3/S11/`（目录名 `N1_收口_降本增效` 为下划线连接）；曾误建的 `docs/N1_收口/降本增效/` 重复目录已由 lead 删除，不再存在。

## 13. 后续候选 backlog 指针

- `backlog_after_lean.md` 已由 D2（doc-s11）新建于 `docs/N1_收口_降本增效/backlog_after_lean.md`：含 M3 未达项裁决记录（BL-01 性能 194811ms 未达 30s→用户裁决接受现状不优化；BL-02 性能优化→不执行；BL-03 M3 验收/合并/标签裁决→已完成：`6900663`、tag `n1-lean-m3`）与候选清单 BL-04～BL-19（UI 截图与人工目视、真实 LM Studio 只读验证、回归矩阵采集器超时、文档漂移治理、读档切点 540、夹具初始国库粮、W2-03、W4-03、W4-06、完整 W5/W6/W7、地图新层、正式美术、生产链、外交/军事/礼制深度、玩家入口与打包、其他五类市场）。
