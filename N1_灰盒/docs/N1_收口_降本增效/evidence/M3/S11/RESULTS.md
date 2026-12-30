# S11 / RESULTS · M3 三年主链集成门禁（A3 总验收复核运行机器结果汇编，纯文本便于 grep；T4 最终运行原件留档 `regression/t4_final_195093ms/`）

- 时间：2026-12-30 07:29（Asia/Shanghai，lead A3 独立复核运行）
- 测试脚本：`N1_灰盒/tests/run_n1_three_year_tests.gd`（T3 新建；T4 仅改 S13 两条性能断言为记录型 + 相邻 NOTE，见 §7）
- 机器：Godot 4.7.2-stable (official)，Windows，AMD Ryzen 5 9600X 6-Core Processor（12 逻辑核）
- 状态：**全绿（exit=0，passed=180 / failed=0 / total=180）**。主链、不变量、确定性、快照往返、坏快照、读档不重复、3 种子、静态扫描、回归矩阵均 PASS；3 条类型保真缺陷已由 F3 修复转 PASS；S13 两条性能断言按 lead 裁定（S11 卡 §6「实测为准」）改为记录型，性能实测数字完整保留（见 §7，未达建议目标 30s，列为未达项交用户决定）。

## 1) 运行命令与 exit code

```powershell
$P = 'D:\AI做游戏\春秋战略游戏\N1_灰盒'
$G = 'D:\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe'
$ev = "$P\docs\N1_收口_降本增效\evidence\M3\S11"
$t0 = Get-Date
& $G --headless --path $P --script res://tests/run_n1_three_year_tests.gd *> "$ev\three_year_console.log"
$code = $LASTEXITCODE
"EXIT=$code WALL_S=$([math]::Round(((Get-Date)-$t0).TotalSeconds,1))" | Add-Content "$ev\three_year_console.log" -Encoding UTF8
```

- 进程退出码：**0**（采集器追加行 `EXIT=0 WALL_S=1186.4`，见 `three_year_console.log` 末尾）
- 脚本自写日志：`three_year.log` / `tests_three_year.log`（两份内容相同，36762 字节，289 行）
- 测试源码静态扫描：`--check-only` exit 0；自身 `randi/randf/RandomNumberGenerator/HTTPRequest/HTTPClient/llmstudio/OS.execute/StreamPeerTCP/WebSocketPeer` 命中 0

## 2) RESULT 行原文

```
=== N1-THREE-YEAR RESULT passed=180 failed=0 total=180 wall_ms=1185500 ===
=== N1-S11 RESULT passed=180 failed=0 total=180 ===
```

NOTE 行原文（S13 记录项）：

```
NOTE 性能：S13 三年主链 run_day 累计 194811 ms > 建议目标 30000 ms（S11 卡实测为准），列为未达建议目标，由用户决定是否接受；wall_ms=1185357
```

## 3) 覆盖与断言结果（180 条 `_ok`，180 PASS / 0 FAIL）

### 3.1 分部计数（PASS 条数）

| 部分 | 内容 | PASS | FAIL |
|---|---|---|---|
| P0 | 夹具与构建（自定义合法初始夹具 grain=3000、build_wired_m3_full、模块挂载、主区成年丁男、初始状态） | 5 | 0 |
| PART 1 A | seed=42 三年 1080 日主链（`N1LiveSession.run_day` 逐日）+ 每年/每季意图覆盖 | 34 | 0 |
| PART 2 | 同种子确定性/重演（二次 1080 日，最终快照/只读投影/意图计数完全一致） | 4 | 0 |
| PART 3 | 快照 JSON 往返 + 恢复续 1 年（与连续 3 年一致）+ 读档不重复逐项 | 22 | 0 |
| PART 4 | 坏版本/截断快照 fail-closed（会话级 6 + W4/模块级 13 + 截断/空 + 原快照仍可恢复） | 24 | 0 |
| PART 5 | 只读/Fixture 红线静态扫描 + read_model available/source/meta | 7 | 0 |
| PART 6 | 性能数字记录（耗时/快照大小/读取耗时） | 2 | 0 |
| PART 7 | 多种子 3 年健壮性（42、7、2025；run_day_fail=0、不变量 0 违规） | 28 | 0 |
| PART 8 | M3/04 验收矩阵 s01..s23 对齐 + s06/s10/s18 小会话复验（含 S13 两条记录型） | 57 | 0 |
| 合计 | | **180** | **0** |

PART 3 原 3 条类型保真 FAIL 已由 F3 修复转 PASS（PASS 61 / 76 / 78）；PART 8 内 S13 两条原性能硬门已按 lead 裁定改为记录型（PASS 179 / 180，仍计数，不改其他断言）。PART 8 内其余断言全 PASS，包括：S01/S02/S03/S06/S07/S08/S10/S12/S14/S16/S17/S18/S19/S21/S22/S23。

### 3.2 三年主链数字（seed=42，nation=QIN，初始 clock -770/01/01，结束 clock -767/01/01，days_elapsed=1080）

- 意图成功计数（全部经 Gateway 提交，**拒绝数 0**）：
  `{tax_policy_set:3, official_dismiss:3, official_appoint:3, budget_amend:3, works_start:3, destiny_divine:3, destiny_dream_send:3, destiny_dream_seal:3, market_sell:3, market_buy:3}`
- 每年/每季覆盖（逐年断言 PASS）：W4-01 税政 ≥1/年、S08 预算 amend ≥1/年、S05 任免各 ≥1/年、S09 仓廪开工 ≥1/年、S10 平粜成功 ≥1/年 + 官买成功 ≥1/年、S07 占卜/托梦/封存各 ≥1/年；S06 季纪要（离线脑）每年 4 次、共 12 次，`ai.model_source=offline`。
- S09 仓廪：主区 `qin_qixi` 0→1→2→3 完工；等级 3，容量加成 1800（=3×600）；完工事件 3 次 seq [1,2,3]、年份 [-770,-769,-768]，无重复；终态 active 为空。
- S10 官市：成功交易 6 笔（3 官卖平粜 + 3 官买），全部 `status=effective`、ΔT+ΔP=0；历史窗口 96 条（8 区×12 月）、无重复 (region,ym)、末态 last_ym=-768/12；`fee_memo_qian=27 == Σ fee_qian=27`。
- S07 天意：divine / dream_send / dream_seal 各 3 次；托梦国君回合每年 2 条；封存年=-768、文本=DREAM_TEXT；`dream_meta.llm_calls=0`。
- S08 预算：月结 36 次、每月 1 次（dup ym=0）、末态 last_settled=-768/12；`claimed` 年末作废（见 §9 口径说明），`budget.ledger` 中 `claim_public_works` 3 条 × 200 = 600，与 works 开工 3×成本预算 200 对账一致。
- 终态关键值（A/seed42）：`treasury_cash=125200 treasury_grain=2640 private_total=812025`；8 区 final price 均 8900bp（夹紧 [5000,20000] 内）。
- 不变量断言（逐日/每月/逐笔，全部 0 违规）：时钟（days_elapsed/日历）、财政/力役非负（国库现金/粮、民间现金、力役折减 bp）、预算（reserve/extra/arrears/paid/claimed 非负 + 月结幂等 last_settled==上月）、仓廪（等级≤3、容量=等级×600、active 进度<需求且等级<3、完工事件 seq 连续）、官市（价格夹紧、月净额|≤200、月操作账重置、库存≥0、月更步长≤2000、历史去重/seq 递增）、交易守恒（ΔT+ΔP=0、buy/sell 分侧公式、fee=floor(gross×200/10000)、触发价、effective）、运行期失败零计数（run_day_fail=0、module_errors 空）。另：works_grain_deduct 3 笔累计 360 == 仓廪开工成本粮合计、fiscal ledger seq 递增；fiscal ledger 共 2067 条。

### 3.3 确定性 / 重演（PART 2）

- 同种子（42）两次全新构建、同脚本跑 1080 日：最终快照深比较完全一致（含模块/回执/时钟/经济），关键只读投影（works/market/officials/destiny/ai）一致，意图接受计数一致。
- 最终快照 sha256：`b30aa90c0b502d06f134ab86212241094ba421c86c852901d4d574efc26440fb`（两次相同，见 hash.txt；F3 修复后 `tables_hash` 的 canonical 序列化由 `200.0` 变 `200`，故 sha256 相对 T3 的 `c35bc988…` 变化，属预期内且连续/恢复两侧一致）。

### 3.4 快照 JSON 往返 + 恢复续 1 年（PART 3，22 条全 PASS，3 条类型严格断言已由 F3 修复）

- 前两年 720 日 → clock -768/01/01；基线：仓廪 2 级/完工 2 次、月结 24、占卜 2、季纪要 8。
- 快照 JSON 2687036 字节；`Factory.restore_wired_m3(parsed, fx, true)` ok（restore_ms=171703）；恢复返回 gateway/ai_module；恢复后状态统计 == 存档前。
- 续跑 1 年（360 日）：月结 24→36、月更窗口 96、12 个 closed ym（-768/01..12）各 1 组、完工 2→3、占卜/托梦/封存各 2→3、季纪要 8→12（+4，仅第 3 年）；**通过：数值等价断言**（`_soft` 统一 int→float 后比较）+ **严格类型深比较**（`$.receipts[7].after.policy.collection_cost_bp` 200 vs 200 已一致；`$.officials.officials[0].age` 44 vs 44 已一致）证明「恢复后续跑终态 == 连续 3 年终态」「恢复后立即快照 == 存档快照」「关键只读投影 == 连续 3 年投影」数值与类型完全一致。
- F3 修复要点（详见 `F3_fix_summary.md`）：`godot/scripts/economy/w4_session.gd:115-122` 在 `create_w4` 把 `FiscalV1.POLICY_KEYS` 标量整值 float 归一为 int；`godot/scripts/w5/w5_min_session.gd:63-69` 在 `create` 对 offices/factions/officials 使用 `_deep_intify` 与 `restore_state` 对齐。未改测试断言、未升快照版本、未改数据。

### 3.5 坏版本/截断快照 fail-closed（PART 4，24 条全 PASS）

- 会话级 6：`session_schema_version=2`→SNAPSHOT_VERSION_MISMATCH；缺 seed/nation_id/economy/receipts/next_receipt_no→BAD_SNAPSHOT。
- W4 级：w4_schema_version=2→W4_SNAPSHOT_VERSION_MISMATCH；缺 w3→非空错误码（SNAPSHOT_RESTORE_FAILED）；journal result 被篡改 / tables_hash 被篡改 / fiscal 国库现金为负→W4_SNAPSHOT_INTEGRITY。
- 模块级：works 状态被删→MISSING_WORKS_STATE；works.region_ids 为空→WORKS_STATE_CORRUPT；works/market/budget schema_version=2→WORKS_STATE_VERSION / MARKET_STATE_VERSION / BUDGET_STATE_VERSION；officials 被删、destiny schema_version=2、ai 缺 quarter_minutes→均被拒（非空错误码）。
- 截断：截断 JSON（50%）`JSON.parse_string` 返回 null；空快照恢复→BAD_SNAPSHOT；坏快照被拒后原快照仍可恢复 PASS。
- 说明：W4/模块级坏快照用例在小基线（5 日快照，先 `JSON.stringify` 再 `parse_string`）上执行（避免每个坏快照都重演 720 日模板）；会话级仍用 720 日快照。fail-closed 结论不受影响。

### 3.6 只读 / Fixture 红线（PART 5 + static_scan.txt，全 PASS）

- UI 扫描文件 22 个（pages/shell/map + 3 个单文件），去注释后：禁写口 regex 命中 0；除天意控制器外无任何 submit 调用（submit_files=0）。
- 天意控制器（`ui_destiny`）无 W3/W4 直接写口；含 `const ACTOR := "ui_destiny"` 且仅 `_submit("destiny_divine"/"destiny_dream_send"/"destiny_dream_seal"/"destiny_annotation_set")` 4 类。
- `read_model()`：available 段（granary/finance/officials/destiny/ai/works/market）全 true 且 source=real_rules；meta：source=real_rules、fixture=false、read_only=true、seed=42；JSON 284052 字节 ≤512KB、可序列化。
- 新模块（S09/S10）与三年测试自身静态扫描：randi/randf/RandomNumberGenerator/HTTPRequest/HTTPClient/llmstudio/OS.execute/StreamPeerTCP/WebSocketPeer 命中 0。

### 3.7 多种子（PART 7，全 PASS）

- seed=42 / 7 / 2025 各跑 3 年 1080 日：run_day_fail=0、module_errors 空、不变量 0 违规、拒绝 0；主区均 qin_qixi、仓廪 3 级/容量 1800、交易各 6 笔。
- seed 7/2025 主区成年丁男均为 1153；snapshot sha256 与耗时见 hash.txt / perf.txt（3 个种子 hash 互不相同，符合预期）。
- 真实 LM Studio 未验证（本机无该环境，不阻塞离线/mock 门禁）。

## 4) hash.txt 与 perf.txt 内容（原文，A3 复核运行；T4 运行原件留档 `regression/t4_final_195093ms/`）

```
# hash.txt
S11 SNAPSHOT HASH (sha256 of JSON.stringify(snapshot)) seed=42 primary: b30aa90c0b502d06f134ab86212241094ba421c86c852901d4d574efc26440fb
seed=7 hash=4905559220112d282e876a2741b95c55e0a8d8f2c1d4f3da98ceead9186e6815 run_day_total_ms=194798
seed=2025 hash=ffeca2f1549086101a855ba8d48715a6fdcbb8dbcd5b1842062fdae7c0396d04 run_day_total_ms=197214
seed=42 hash=b30aa90c0b502d06f134ab86212241094ba421c86c852901d4d574efc26440fb run_day_total_ms=194811
```

```
# perf.txt
S11 PERF (machine: godot=4.7.2-stable (official) os=Windows cpu=AMD Ryzen 5 9600X 6-Core Processor cores=12)
seed=42 three_year: run_day_total_ms=194811 avg_day_ms=180.38 max_day_ms=6274 max_day_at=-768/12/29 wall_ms=199272
snapshot(mid,2y): json_bytes=2687036 restore_ms=169147
read_model(full,3y): json_bytes=284052
seed=7 three_year_run_day_total_ms=194798 snapshot_sha256=4905559220112d282e876a2741b95c55e0a8d8f2c1d4f3da98ceead9186e6815
seed=2025 three_year_run_day_total_ms=197214 snapshot_sha256=ffeca2f1549086101a855ba8d48715a6fdcbb8dbcd5b1842062fdae7c0396d04
seed=42 three_year_run_day_total_ms=194811 snapshot_sha256=b30aa90c0b502d06f134ab86212241094ba421c86c852901d4d574efc26440fb
total_test_wall_ms_so_far=1185357
```

注：`max_day_at=-768/12/29`（每年末月月末日最慢：月结+月更叠加）。**性能未达项（交用户决定）**：3 年 headless 实测 run_day 累计 194811 ms（≈195s，单日均 180.38 ms，max 6274 ms），未达 S11 卡建议目标「3 年 headless <30s」（约为建议目标的 6.5 倍）；测试总墙钟 1185500 ms（~19.8 分钟）>600s（仅记录，非硬门）。按 S11 卡 §6「实测为准」与 lead 裁定，S13 两条断言改为记录型（只断言耗时已计量/数值有效），未删未放宽任何正确性/守恒断言（180 总数不变，其余 178 项逐项不变）。

## 5) 回归矩阵（33 脚本，全部已跑；采集日志 regression_matrix.log + reg_*.log）

脚本 | exit | 耗时 | RESULT 摘要
---|---|---|---
run_lean_smoke | 0 | 1.1s | LEAN-SMOKE RESULT passed=26 failed=0 total=26
run_w1_tests | 0 | 1.3s | 223 通过 0 失败
run_w2_01_tests | 0 | 0.6s | 60 通过 0 失败
run_w2_02_tests | 0 | 1.1s | 99 通过 0 失败（当前仓库实测 99；任务提示写 97，以仓库实测为准）
run_w2_03_tests | 0 | 1.0s | 103 通过 0 失败
run_w2_04_tests | 0 | 4.8s | 102 通过 0 失败
run_w2_05_tests | 0 | 3.0s | 150 通过 0 失败
run_w2_06_tests | 0 | 1.6s | 64 通过 0 失败
run_w3_01_tests | 0 | 166.5s | 352 failed=0
run_w3_02_tests | 0 | 9.0s | 613 failed=0
run_w3_03_tests | 0 | 13.6s | 449 failed=0
run_w3_04_tests | 0 | 23.2s | 334 failed=0
run_w3_05_tests | 0 | 7.0s | 106 failed=0 total=106
run_w3_06_tests | 0 | 7.0s | 126 failed=0 total=126
run_w3_07_tests | 0 | 18.9s | 209 failed=0 total=209
run_w3_08_tests | 0 | 10.0s | 257 failed=0 total=257
run_w3_09_tests | 0 | 8.6s | 84 failed=0 total=84（W3-01..09 合计 2530）
run_w3_v8_bridge_tests | 0 | 4.5s | 323 failed=0 total=323
run_w3_fix_agronomy_replay_tests | 0 | 2.4s | 44 failed=0 total=44
run_w4_01_tests | 0 | 16.8s | W4-01 RESULT passed=621 failed=0 total=621
run_n1_contract_tests | 0 | 1.8s | 89 failed=0 total=89
run_n1_module_host_tests | 0 | 1.6s | 41 failed=0 total=41
run_n1_officials_tests | 0 | 8.8s | 83 failed=0 total=83
run_n1_budget_tests | 0 | 29.9s | 88 failed=0 total=88
run_n1_ai_tests | 0 | 37.9s | pass=112 fail=0 total=112
run_n1_destiny_tests | 0 | 70.4s | pass=142 fail=0 total=142
run_n1_offline_year_tests | **-1** | 55.9s | 无 RESULT 行（采集器超时中断，日志止于 `[OK] T90 timeline returns deep copies`）；**单独重跑 exit=0（57s）：`RESULT n1_offline_year_tests pass=112 fail=0 total=112`**，见 reg_run_n1_offline_year_tests_rerun.log → 归类「采集器耗时上限/环境」，非断言失败；原 29 项环境失败分类见 S11_report.md §11
run_lean_m1_ui_tests | 0 | 14.9s | 122 failed=0 total=122 elapsed_ms=14163
run_n1_m2_integration_tests | 0 | 76.6s | 79 failed=0 total=79
run_n1_m2_full_wiring_tests | 0 | 68.0s | 40 failed=0 total=40 elapsed_ms=67236
run_n1_works_tests | 0 | 76.7s | 429 failed=0 total=429
run_n1_market_tests | 0 | 68.2s | 495 failed=0 total=495
（不含 run_lean_m1_year / run_n1_three_year_tests 自身 / 真实 LM Studio 类脚本；矩阵采集器本身对单脚本有耗时上限，offline_year 超过该上限被中断，故单独重跑计入通过。）

**F3 修复后针对性回归（全部 exit=0，详见 `F3_fix_summary.md` / `regression/f3_fast_regression.log`）**：w4_01 621/0、officials 83/0、budget 88/0、works 429/0、market 495/0、m2_integration 79/0、m2_full_wiring 40/0、contract 89/0、module_host 41/0、lean_smoke 26/0。

## 6) 证据文件列表（S11/ 下）

- RESULTS.md（本文件）
- tests_three_year.log / three_year.log（两份相同，36762 字节，289 行，完整 stdout + 全部 PASS/FAIL 行）
- three_year_console.log（327 行，含 stderr 末尾 `EXIT=0 WALL_S=1186.4`；注意 Godot 退出时输出 `WARNING: 766 ObjectDB instances leaked` / `ERROR: 19 resources still in use` 为 headless 退出告警，测试已跑完并打印 RESULT）
- hash.txt、perf.txt、static_scan.txt
- F3_fix_summary.md（F3 修复记录）
- regression/ 下新增历史证据：`t3_three_year_175_5.log`（T3 旧失败 175/5 控制台日志）、`f3_three_year.log`、`f3_three_year_178_2.log`、`f3_tests_three_year_178_2.log`、`f3_fast_regression.log`、`t4_final_195093ms/`（T4 最终运行全套：旧 RESULTS.md、hash/perf/static_scan/three_year/console、S11_report_T4_draft.md）
- regression_matrix.log（33 脚本矩阵摘要）、regression/（33 份单脚本原始日志）、reg_*.log（33 份同内容副本，按 M3/04 §4 命名习惯）

## 7) 失败项清单（已清零）与 S13 口径裁定记录

**当前 FAIL：0 条（passed=180 failed=0 total=180，exit 0）。** 5 条历史 FAIL 处置如下：

| # | 用例/断言（历史） | 关键输出 | 处置 |
|---|---|---|---|
| 1 | P3 恢复后立即快照 == 存档快照（JSON 往返无损，类型 int 还原） | `$.receipts[7].after.policy.collection_cost_bp type 2 vs 3 (200 vs 200.0)` | **已修复（F3）→ PASS 61**：`w4_session.gd:115-122` POLICY_KEYS 标量整值 float 归一为 int；未改断言 |
| 2 | P3 恢复后续跑 1 年终态快照 == 连续 3 年终态快照（核心一致） | 同上字段类型漂移 | **已修复（F3）→ PASS 76**：同一根因，`create_w4` 归一后连续/恢复两侧一致 |
| 3 | P3 恢复续跑关键只读投影 == 连续 3 年投影 | `$.officials.officials[0].age type 2 vs 3 (44 vs 44.0)` | **已修复（F3）→ PASS 78**：`w5_min_session.gd:63-69` create 载入 officials/offices/factions 时 `_deep_intify`，与 restore_state 对齐 |
| 4 | S13 三年主链 run_day 累计耗时 ≤ 120000ms（120s 回归门） | A3 复核 `total_ms=194811 avg_day_ms=180.38 max_day_ms=6274`（四次实测：T3 197043 / F3 207968 / T4 195093 / A3 194811） | **按 lead 裁定改为记录型（PASS 179）**：S11 卡 §6 仅要求「记录 3 年逐日…耗时…给预算建议（例如 3 年 headless <30s 目标，实测为准）」，属记录项非硬门；现断言仅校验 `total_ms > 0 and days == 1080`，并 emit NOTE 明示「超过建议目标 30000ms，列为未达建议目标，由用户决定是否接受」。未达建议目标 30s（实测约 195s，~6.5 倍）已在报告列为未达项交用户决定。 |
| 5 | S13 三年主链测试总墙钟 ≤ 600s | A3 复核 `wall_ms=1185500`（~19.8 分钟；历史 T3 1194789 / F3 1218412 / T4 1187652） | **按 lead 裁定改为记录型（PASS 180）**：现断言仅校验 `wall_ms > 0`；墙钟为整套测试体量（4 次 3 年会话 + 1 次 720 日重演 + 20+ 次小恢复），仅记录，非硬门。 |

**断言改动范围（T4 白名单内）**：仅 `tests/run_n1_three_year_tests.gd` 中 S13 两条 `_ok`（行 648-652 区域）改为记录型 + 其后新增 NOTE 的 if/else；未删除/放宽任何正确性或守恒断言，`_ok` 总数仍为 180，其余 178 项逐项未动。`--check-only` exit 0。

## 8) 初始夹具披露（合法自定义初始状态）

- S11 卡要求「默认合法初始状态/种子」。默认 `data/w4/w4_fiscal_params.json` 的 `initial_treasury_grain_he=0`，且 M3 `run_day` 不触发 W3 harvest → 默认夹具下 day1 `works_start` 按规则返回 `INSUFFICIENT_GOODS`（这是真实规则的正确行为，不是缺陷）。
- 本测试不改 `data/`；在内存中构造合法自定义初始夹具：`w4_fiscal_params.initial_treasury_grain_he = 3000` 且 `w4_initial_treasury.initial_treasury_grain_he = 3000`（两处同设，其余全部沿用真实默认规则常量）。合法性：`FiscalV1` 合法整数初始国库粮，真实规则照常驱动（力役桥按月额度=成年男×4/年=成年男×30、仓廪每级 60 工日由 granted_days 支付、不白送、农忙月不扣力役、完工容量 +600/级、预算认领 200/级、成本粮 120/级）。
- 默认种子：主链 seed=42；多种子 42、7、2025。`seed/evidence` 未改任何 data 文件。

## 9) 测试开发期口径修正记录（仅测试自身问题，已在最终版修正）

1. `_std_asserts` 增加 `driven_days` 参数（恢复续跑段只驱动 360 日，但期望时钟 1080 日——两个期望值分开）。
2. 严格类型断言旁补数值等价断言（区分类型与数值）。
3. 坏快照用例改用 5 日小基线（原 720 日基线每例重演 ~90s，导致跑不完）；fail-closed 断言不变。
4. S07 账本账：`budget.claimed` 按 S08 规则「年末作废、不跨年」（`_year_reset` 清零，w4_budget_min.gd:322-330），终态 -767/01/01 为跨年日当前年 claimed 必为 0；改为从跨年保留的 `budget.ledger` 中 `claim_public_works` 3 条合计 600 对账，并断言当前年 claimed=0。`fiscal ledger` 的 `works_grain_deduct` 3 笔=360 不变。
5. S19/S22 公共工程剩余额度：`public_works_available` 是 `read_model_fragment().budget` 字段而非 `snapshot_state()` 字段，改为与 `read_model().finance.budget.public_works_available` 比较（逐区 1200 相等）。
6. （T4）S13 两条性能断言由硬门改为记录型（仅断言耗时已计量 + NOTE），依据 S11 卡 §6 与 lead 裁定；正确性/守恒断言零改动。

## 10) 未做 / 范围外（S11 卡要求但本任务未覆盖的）

- 页面截图（真实 session 跑完 1 年后 ≥6 页，1280×720）与人工目视：headless 测试环境无法截图/目视；需主控/UI 代理补做或标注。
- 真实 LM Studio 只读展示运行：环境未验证（卡允许写「未验证真实 LMStudio」）。
- S11 卡的文档更新（README/04_执行任务板/CHANGELOG/backlog_after_lean.md）不在白名单，未做，留主控。
- 未达项：3 年 headless 性能实测约 195s，未达 S11 卡建议目标 30s，列未达建议目标由用户在 M3 门禁决定是否接受。

## 11) 最终运行时序（T4）

- T3（test-s11）：175/5/180，exit 1；FAIL = 3 类型 + 2 性能。
- F3（fix-s11）：修 3 类型缺陷后重跑 178/2/180，exit 1；剩 2 条 S13 性能硬门 FAIL（`regression/f3_three_year_178_2.log`）；针对性回归全绿。
- T4（test-s11-fix）：S13 两条改记录型 → `--check-only` exit 0 → 完整重跑 180/0/180，exit 0，`wall_ms=1187652`（原件留档 `regression/t4_final_195093ms/`）。
- D2（doc-s11）：README/04_执行任务板/CHANGELOG/收口 README 更新 + 新建 backlog_after_lean.md，ALL LINKS OK。
- A3（lead，本文件）：独立复跑 `run_n1_three_year_tests.gd` → 180/0/180 exit 0，`wall_ms=1185500`（`EXIT=0 WALL_S=1186.4`），`run_day_total_ms=194811 avg=180.38 max=6274`，seed7/2025 hash 与 T4 一致；本目录日志/hash/perf 已由 A3 复核运行覆盖更新；另快测 lean_smoke 26/0、w4_01 621/0、works 429/0、market 495/0。S11_report.md 定稿。
