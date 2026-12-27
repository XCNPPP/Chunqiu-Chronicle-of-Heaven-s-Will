# W3-09 不变量与回归测试实测证据摘要

- 生成日期：2026-12-27
- 权威来源：`tests/capture_w3_09_evidence.gd` 实际运行四国×8种子 1080日矩阵、`from_snapshot_v6` 年度边界重演/续跑/独立重跑、`ReportBuilder.build` 终态报告、AC-11 A 只读链与 B/C/D Runner，并通过 `OS.execute` 实际运行全部 16 套 `tests/run_*_tests.gd` 后写入 `w3_09_evidence.json`；本摘要与 `w3_09_test_output.txt` 由脚本/捕获真实输出落盘。
- 性质：**开发自测证据**，待独立复审/独立 QA 复跑与用户验收；不宣称独立 QA PASS 或用户验收。
- 表哈希：v4 `68fadf5f7feed3085f3da19045cbfd963492c657fd9398cf3a89779d424e221e`；v6 `01230fd9fcd3624affeed62d3b7f4157556ccd76df8db0268cbff21946580c5c`；v7 完整 `7134788bdb7c4c805a1b8b025c7eb7d7b7fba389580742da01cd46bb22eb0d84`；v7 waterworks `9b86678c8d3e4a668de943f74a890d9fb816a5d2816ad2973e49cc0dd6c78488`；v7 冻结 v6 子集 `01230fd9fcd3624affeed62d3b7f4157556ccd76df8db0268cbff21946580c5c`。

## 1. 矩阵、重演与确定性
- 固定策略与阈值见 `w3_09_evidence.json.frozen_policy / ac11_thresholds`；校准种子 [42,101,202,303]、验证种子 [404,505,606,707]。
- 32 组中完成且全部自检通过：**32/32**；矩阵总耗时 249811 ms（基线单次 min/max 742/817 ms；单项含重演/续跑/重跑/报告 min/max 7610/8280 ms）；阈值：基线≤5000 ms、单项≤15000 ms、矩阵≤300000 ms → `thresholds_ok=true`。
- 年度边界重演：`replay_all_ok=true`、`replay_all_same=true`；首年末快照续跑720日与不中断终态一致 `resume_all_same=true`；同输入独立重跑终态哈希一致 `rerun_all_same=true`。
- 终态报告：全部 `ok` 且 R1–R6/R8 `ok`、R7 `not_applicable` → `true`；所有报告无禁用旧键 `true`；R2 `relief_refill_label=岁末未保护补粮` 全部通过 `true`。

## 2. AC-11 非平凡性与多样性（实际观测）
- 膳食：跨全部运行 satiety [0,100]、diet_health [27,68]；satiety 下降/回升运行数 32/8，diet_health 下降/回升运行数 32/30；低于阈值 4378（satiety<80 月数 2074、diet_health<80 月数 2304）；缺粮月数合计 2071、缺口合计 25016566 he。
- 六畜：正产肉运行数 32、总产肉 2130988 he；肉池溢出运行数 32、月数 51、合计 20062 he；冬季羊毛短缺运行数 32、短缺 1420360 units；劳力不足运行数 0、月数 0；正入库牛粮事实 8 条、零值牛粮 0 条、牛粮入库合计 7257 he。
- 六畜头数/肉产差异：`,heads_sha256` distinct=4、final_heads distinct=4、meat_production_sum distinct=32；运行签名 distinct=32、国家聚合签名 distinct=4、验证种子聚合签名 distinct=4、校准种子聚合签名 distinct=4；报告 JSON distinct=32。
- 粮仓：月损耗运行数 32、事件 2304、合计 645211 he；收获溢出运行数 0、事件 0、合计 0 he；岁末未保护补粮运行数 8、事件 8、合计 9600 he；补粮缺口运行数 32、缺口合计 220800 he。
- 判据：`diet_nontrivial_diversity=true`、`livestock_positive_evidence=true`、`livestock_shortfall_and_overflow_or_zero_bonus=true`、`livestock_variation=true`、`granary_nontrivial=true`、`cross_country_seed_variation=true`；**全部 AC-11 开发判据为真 = true**。

## 3. AC-11 A 只读报告链与 B/C/D Runner 案例
- **A 仅报告解释（不调用 Runner）**：`ok=true`；样例 harvest_yield#97（qin_qixi，wheat，output_units=31850，net_harvest_he=31850，water_bp=7930，disaster_bp_remain=6280，injury_bp_total=3720，field_harvest_loss_he=31850）；R3 fact_id=97；配对 store=[98]；R2 general/wheat 入账匹配=true；R4 样本月=3；R8 yield/diet finding={"fact_id":97,"field_delta":{"field_harvest_loss_he":31850,"gross_candidate_he":63700,"net_harvest_he":31850},"region_id":"qin_qixi","source_section":"yield_bridge","tag":"田间收获损失","unit":"he","value":31850}/{"fact_id":7,"field_delta":{"diet_health_after":68,"diet_health_before":100},"region_id":"qin_qixi","source_section":"diet_month","tag":"diet_health 下降","unit":"points","value":32}。
- **Runner B set_fallow**：`ok=true`，experiment_id=`w3-exp-a866317fcea6737a`，diff_sections=`["city_overview","grain_flow","diet_month","livestock_month","shortage_analysis"]`，原快照不变=true。
- **Runner C set_livestock**：`ok=true`，experiment_id=`w3-exp-18ad6137ffa251f0`，diff_sections=`["city_overview","grain_flow","diet_month","livestock_month","shortage_analysis"]`，原快照不变=true。
- **Runner D sow**：`ok=true`，experiment_id=`w3-exp-590dc502c8e9b588`，diff_sections=`["city_overview","grain_flow","diet_month","livestock_month","shortage_analysis"]`，原快照不变=true。

## 4. 全部测试套件真实结果（capture 内 OS.execute）
| 套件 | expected_passed | exit_code | passed | failed | 结果行 |
|---|---:|---:|---:|---:|---|
| `tests/run_w1_tests.gd` | 223 | 0 | 223 | 0 | `合计：223 通过，0 失败` |
| `tests/run_w2_01_tests.gd` | 60 | 0 | 60 | 0 | `合计：60 通过，0 失败` |
| `tests/run_w2_02_tests.gd` | 99 | 0 | 99 | 0 | `合计：99 通过，0 失败` |
| `tests/run_w2_03_tests.gd` | 103 | 0 | 103 | 0 | `合计：103 通过，0 失败` |
| `tests/run_w2_04_tests.gd` | 102 | 0 | 102 | 0 | `合计：102 通过，0 失败` |
| `tests/run_w2_05_tests.gd` | 150 | 0 | 150 | 0 | `合计：150 通过，0 失败` |
| `tests/run_w2_06_tests.gd` | 64 | 0 | 64 | 0 | `合计：64 通过，0 失败` |
| `tests/run_w3_01_tests.gd` | 352 | 0 | 352 | 0 | `passed=352 failed=0` |
| `tests/run_w3_02_tests.gd` | 613 | 0 | 613 | 0 | `passed=613 failed=0` |
| `tests/run_w3_03_tests.gd` | 449 | 0 | 449 | 0 | `passed=449 failed=0` |
| `tests/run_w3_04_tests.gd` | 334 | 0 | 334 | 0 | `passed=334 failed=0` |
| `tests/run_w3_05_tests.gd` | 106 | 0 | 106 | 0 | `passed=106 failed=0` |
| `tests/run_w3_06_tests.gd` | 126 | 0 | 126 | 0 | `passed=126 failed=0` |
| `tests/run_w3_07_tests.gd` | 209 | 0 | 209 | 0 | `passed=209 failed=0` |
| `tests/run_w3_08_tests.gd` | 257 | 0 | 257 | 0 | `passed=257 failed=0` |
| `tests/run_w3_09_tests.gd` | 84 | 0 | 84 | 0 | `passed=84 failed=0` |

- 合计：passed=3331、failed=0、expected_passed=3331、expected_mismatches=0；全部套件 exit_code=0、failed=0 且 passed 逐套等于预期 → `true`。

## 5. 残余与边界（不宣称事项）
- 本证据为开发自测采集，**待独立设计/测试复审与独立 QA 复跑、用户验收**；不宣称独立 QA PASS 或用户验收。
- 四国矩阵按 W3-09 稿为开发固定策略/冻结阈值下的 1080 日观测，不代表接入 W3-07 水利产量修正（旧 W3-03 生产路径尚未回接水利修正，矩阵不伪造水利接入）。
- A 仅为 ReportBuilder 只读报告解释，不调用 Runner、不注入天气/灾害/RNG；B/C/D 是真实公开请求 Runner 案例，不涵盖天气/灾害型反事实。
- 旧 W1/W2/W3-01～08 实现/数据/旧测试未在本步改动；16 套结果由本次 capture 实际执行记录，旧证据文件未重写。
- 独立 QA 需复跑 `tests/run_w3_09_tests.gd` 与 `tests/capture_w3_09_evidence.gd` 并比对 `w3_09_evidence.json` 各快照/报告哈希与计数（耗时/生成日期可变）。
