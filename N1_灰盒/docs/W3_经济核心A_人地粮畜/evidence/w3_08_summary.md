# W3-08 可解释报表 v1 实测证据摘要

- 生成日期：2026-12-27
- 权威来源：`tests/capture_w3_08_evidence.gd` 实际调用 `ReportBuilder.build`/`ScenarioRunner.run_v6` 并写 `w3_08_evidence.json` 与本摘要；自测原始输出另存 `w3_08_test_output.txt`、capture 原始输出 `w3_08_capture_output.txt`。
- 表哈希：v4 `68fadf5f7feed3085f3da19045cbfd963492c657fd9398cf3a89779d424e221e`；v6 `01230fd9fcd3624affeed62d3b7f4157556ccd76df8db0268cbff21946580c5c`；v7 完整 `7134788bdb7c4c805a1b8b025c7eb7d7b7fba389580742da01cd46bb22eb0d84`；v7 waterworks `9b86678c8d3e4a668de943f74a890d9fb816a5d2816ad2973e49cc0dd6c78488`；v7 冻结 v6 子集 `01230fd9fcd3624affeed62d3b7f4157556ccd76df8db0268cbff21946580c5c`。

## 三个真实版本
- **v4**：R1/R2/R3/R8 `ok`，R4/R5/R6/R7 `not_applicable`；R2 `relief_refill_label=岁末未保护补粮`；`general` 的 `engineering` 支取事实 `{"fact_id":1,"qty_he":100,"reason":"engineering","region_id":"qin_qixi"}` 如实进入 R2；R3 行数 1。
- **v6**：R1-R6/R8 `ok`，R7 `not_applicable`；R2 48 行、R4 22 行、R5 22 行；低分满饱示例 `{"deficit_he":0,"diet_health_after":68,"fact_id":5,"grain_crop_kinds":["millet"],"low_score_note":"低 satiety/diet_health 仅投影事实，不推导死亡、逃荒、疾病或劳力下降","month":1,"region_id":"qin_qixi","satiety_after":100,"year":-770}`；R6 opening_food 2 条、cattle_bonus_harvest 1 条（样例 `{"bonus_fact_id":47,"bonus_he":796,"bp":250,"crop_id":"wheat","harvest_fact_id":97,"overflow_he":0,"pair_status":"paired","room_before_he":28759,"store_fact_id":98,"stored_he":796,"v3_net_harvest_he":31850}`）。
- **v7**：旧域 R1-R6/R8 `ok`；R7 `{"reason":"W3_07_REPORT_SECTION_NOT_IMPLEMENTED_IN_W3_08_V1","status":"not_available"}`；`tables_hash` 使用完整 v7 哈希而非 v6 子集。

## 篡改与 Runner
- 负例：v7 改 `w3_extra.v6.tables_hash` → `E_REPORT_TABLES_HASH_MISMATCH` (`field_path=w3_extra.v6.tables_hash`)；v6 改 `diet_month.meat_eaten_he` → `E_REPORT_RECONCILE_MISMATCH`。
- 第二轮负例：opening_food 缺 after_old_fact_id → `E_REPORT_SNAPSHOT_MALFORMED` (`field_path=w3_extra.v6.ledger[1].after_old_fact_id`)；旧账伪造 store(reason=initial) → `E_REPORT_UNSUPPORTED_FACT_KIND` (`field_path=economy.ledger[99].reason`)；羊毛冬月需求篡改 → `E_REPORT_RECONCILE_MISMATCH` (`field_path=w3_extra.v6.ledger[43].winter_wool_need_units`)；Runner 去→回 21→32 → `E_SCENARIO_NO_EFFECT` (`stage=check_effect`，control_hash≠experiment_hash)。
- **Runner B set_fallow**：ok=true，experiment_id=`w3-exp-7ec40e4cbc8c122e`，`original_hash=a97e5c13f53fcbc00c6ec5fcac848cf466a28d1b542743c679a140c2b1b2e9e3`，`control_hash=f5f96a47196f062e1eeb7306a58c4da25edab876859001962452e336f2cd8e3d`，`experiment_hash=a98d9a50edc316121cf84c14d2f4ecd174426378377c180d6539e3e2ba193584`，diff_sections=`["city_overview"]`。
- **Runner C set_livestock**：ok=true，experiment_id=`w3-exp-518682bd2ef4a492`，`original_hash=a97e5c13f53fcbc00c6ec5fcac848cf466a28d1b542743c679a140c2b1b2e9e3`，`control_hash=f5f96a47196f062e1eeb7306a58c4da25edab876859001962452e336f2cd8e3d`，`experiment_hash=a481fa4b91fad0253ec2fef2eed0e93c507103273fb3e716fd59837dcdda27fe`，diff_sections=`["city_overview","diet_month","grain_flow","livestock_month","shortage_analysis"]`。
- **Runner D sow**：ok=true，experiment_id=`w3-exp-590dc502c8e9b588`，`original_hash=f5f96a47196f062e1eeb7306a58c4da25edab876859001962452e336f2cd8e3d`，`control_hash=3ab479af5eaa23ee5614ebff45394f9bf611ceb24c3d61108c92343ee7a86183`，`experiment_hash=d9d8129a47b53c97c876ba0e32b422a22afb2698446cf67b326b23e368e8a1fa`，diff_sections=`["city_overview","grain_flow"]`。

## 残余
- R7 `waterworks_summary` 在 W3-08 v1 为 `not_available`，未实现真实水利摘要投影；无假 0/假行。
- Runner 仅 v6 且仅合法公开操作白名单；不含天气/灾害/RNG 覆盖型干预（AC-11 A 只读解释）。
- `tests/run_w3_08_tests.gd` 的 257 项自测与本采集脚本通过，仅代表开发自测/证据，待独立复审与用户验收。
