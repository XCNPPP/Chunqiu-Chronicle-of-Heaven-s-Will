# W4-01 赋役 · T3 证据摘要

- 生成时间（UTC）：2026-12-28T19:36:12
- 引擎：4.7.2-stable (official)
- 采集脚本：`tests/capture_w4_01_evidence.gd`（Godot headless 真实重跑，只采集事实）
- 机器可读证据：`w4_01_evidence.json`
- 门禁脚本：`tests/run_w4_01_tests.gd`；最近一次门禁输出见 `w4_01_gate_output.txt`
- 采集耗时：10447 ms

## 1. 创建与 genesis（-770/01/01）

- create_w4 ok=true，w4_schema_version=1，w3_schema_version=8
- w4_extra 7 键：["base_w3_hash", "containers", "day_closed", "idempotency", "journal", "rng", "tables_hash"]
- fiscal 16 键：["cash_fee_sink_qian", "corvee", "defense_points_by_region", "deferrals", "distress", "external_sector_cash_qian", "ledger", "monthly_poll", "policy", "private_cash_qian_by_region", "rent_settled", "seq", "tax_arrears_cash", "treasury_cash_qian", "treasury_grain_he", "waivers"]
- treasury_cash_qian=200000，private 合计=800000，all_cash=1000000
- ledger seq=1，ledger[0].kind=corvee_lock_year，locked 八城={ "chu_jianghan": 0, "chu_yunmeng": 0, "jin_fenghui": 0, "jin_jinbeiyuan": 0, "qi_haibin": 0, "qi_linzi": 0, "qin_qixi": 1030, "qin_weibei": 804 }
- tables_hash=22cc5b79a015a564f0403abcb04fc3fa3275aeaae562e33ed3655c094ee059f7；重算一致=true
- base_w3_hash=d832338b3185bb85f81b24c4ab3abe8d59349dcbb43f64bed6426bfd0158cb88；重算一致=true

## 2. 八城 projections（W4Bridge.projections）

| region | regular_total | adult_count | adult_males_16_59 |
|---|---|---|---|
| chu_jianghan | 0 | 0 | 0 |
| chu_yunmeng | 0 | 0 | 0 |
| jin_fenghui | 0 | 0 | 0 |
| jin_jinbeiyuan | 0 | 0 | 0 |
| qi_haibin | 0 | 0 | 0 |
| qi_linzi | 0 | 0 | 0 |
| qin_qixi | 5178 | 2017 | 1030 |
| qin_weibei | 4067 | 1576 | 804 |

## 3. 赋税 1/15–4/15（默认政策；30 天月历真实推进）

| 时点 | 行数 | base | waived | collectible | gross | fee | net | unpaid | treasury_cash | sink | private qixi | private weibei | all_cash | 守恒 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| -770-01-15 | 8 | 12843 | 0 | 12843 | 12843 | 257 | 12586 | 0 | 212586 | 257 | 92803 | 94354 | 1000000 | true |
| -770-02-15 | 8 | 12843 | 0 | 12843 | 12843 | 257 | 12586 | 0 | 225172 | 514 | 85606 | 88708 | 1000000 | true |
| -770-03-15 | 8 | 12843 | 0 | 12843 | 12843 | 257 | 12586 | 0 | 237758 | 771 | 78409 | 83062 | 1000000 | true |
| -770-04-15 | 8 | 12843 | 0 | 12843 | 12843 | 257 | 12586 | 0 | 250344 | 1028 | 71212 | 77416 | 1000000 | true |

- -770-01-15 行（qin_qixi）：`{"adult_count":2017,"assessed_at_clock":"-770-01-15","base_due_qian":7197,"collectible_due_qian":7197,"deferred_qian":0,"due_deferred_today_qian":0,"fee_qian":144,"gross_paid_qian":7197,"household_count":1036,"net_treasury_qian":7053,"own_due_qian":7197,"unpaid_qian":0,"waive_bp":0,"waived_qian":0}`
- -770-02-15 行（qin_qixi）：`{"adult_count":2017,"assessed_at_clock":"-770-02-15","base_due_qian":7197,"collectible_due_qian":7197,"deferred_qian":0,"due_deferred_today_qian":0,"fee_qian":144,"gross_paid_qian":7197,"household_count":1036,"net_treasury_qian":7053,"own_due_qian":7197,"unpaid_qian":0,"waive_bp":0,"waived_qian":0}`
- -770-03-15 行（qin_qixi）：`{"adult_count":2017,"assessed_at_clock":"-770-03-15","base_due_qian":7197,"collectible_due_qian":7197,"deferred_qian":0,"due_deferred_today_qian":0,"fee_qian":144,"gross_paid_qian":7197,"household_count":1036,"net_treasury_qian":7053,"own_due_qian":7197,"unpaid_qian":0,"waive_bp":0,"waived_qian":0}`
- -770-04-15 行（qin_qixi）：`{"adult_count":2017,"assessed_at_clock":"-770-04-15","base_due_qian":7197,"collectible_due_qian":7197,"deferred_qian":0,"due_deferred_today_qian":0,"fee_qian":144,"gross_paid_qian":7197,"household_count":1036,"net_treasury_qian":7053,"own_due_qian":7197,"unpaid_qian":0,"waive_bp":0,"waived_qian":0}`

## 4. 12/30 封账与跨年重锁

- 12/30 day_closed=true，ledger_seq=194
- 封账时 w4_request → `{"code":"W4_DAY_CLOSED","message":"12/30 封账中，W4 写请求被拒绝","ok":false}`
- 封账时 w3_request(sow) → `{"code":"W4_DAY_CLOSED","message":"12/30 封账中，仅允许 W3 harvest 请求","ok":false}`
- 封账 harvest → `{"code":"OK","message":"","ok":true}`，rent_settled=`{"103":{"bridge_id":1,"capacity_shortfall_he":0,"clock":"-770-12-30","crop_id":"wheat","general_shortfall_he":0,"general_stored_he":29808,"region_id":"qin_qixi","rent_due_he":2980,"rent_paid_he":2980,"rent_year":-770,"shortfall_he":0,"w3_general_fact_id":105}}`
- 封账后仍 day_closed=true；journal 359→360
- 下一次 run_day → clock=-769-01-01，day_closed=false，corvee_lock_year 条目数=2
- 跨年后 w4_request → `{"code":"OK","message":"","ok":true}`

## 5. 减免 + 缓征跨月到期（qin_qixi：1 月免 1000bp + 缓 3 月）

- waive → `{"code":"OK","message":"","ok":true,"target_month":"-770/01","waive_bp":1000}`
- defer → `{"code":"OK","deferral":{"amount_qian":0,"defer_months":3,"deferral_id":"d_0003","due_month":"-770/04","frozen_at_clock":"","paid_qian":0,"source_month":"-770/01","status":"scheduled"},"due_month":"-770/04","message":"","ok":true}`
- 1/15 行：`{"adult_count":2017,"assessed_at_clock":"-770-01-15","base_due_qian":7197,"collectible_due_qian":0,"deferred_qian":6478,"due_deferred_today_qian":0,"fee_qian":0,"gross_paid_qian":0,"household_count":1036,"net_treasury_qian":0,"own_due_qian":6478,"unpaid_qian":0,"waive_bp":1000,"waived_qian":719}`；deferral=`[{"amount_qian":6478,"defer_months":3,"deferral_id":"d_0003","due_month":"-770/04","frozen_at_clock":"-770-01-15","paid_qian":0,"source_month":"-770/01","status":"pending"}]`
- 4/15 行：`{"adult_count":2017,"assessed_at_clock":"-770-04-15","base_due_qian":7197,"collectible_due_qian":13675,"deferred_qian":0,"due_deferred_today_qian":6478,"fee_qian":274,"gross_paid_qian":13675,"household_count":1036,"net_treasury_qian":13401,"own_due_qian":7197,"unpaid_qian":0,"waive_bp":0,"waived_qian":0}`；deferral=`[{"amount_qian":6478,"defer_months":3,"deferral_id":"d_0003","due_month":"-770/04","frozen_at_clock":"-770-01-15","paid_qian":6478,"source_month":"-770/01","status":"settled"}]`
- 4/15 treasury_cash=249639，sink=1014，private qixi=71931，all_cash=1000000，守恒=true

## 6. 力役（qin_qixi）

- 默认政策月份数组（genesis build_initial_state 后）：busy=[3, 4, 5, 6, 7, 8, 9]，corvee=[1, 2, 10, 11, 12]
- caps@1/1：`{"adult_males":1030,"annual_base":30900,"annual_cap":30900,"code":"OK","corvee_bp":10000,"error":"","message":"","monthly_base":4120,"monthly_cap":4120,"ok":true,"remaining_month":4120,"remaining_year":30900,"used_month":0,"used_year":0}`
- 默认政策下 1 月请 3 日 road → `{"code":"OK","granted_days":3,"message":"","ok":true,"quota_days":3,"shortfall_days":0}`
- 用 int 月份数组显式设政策 → `{"code":"OK","message":"","ok":true}`
- 设政策后 1 月请 3 日 road → `{"code":"OK","error":"","granted_days":3,"message":"","ok":true,"quota_days":3,"shortfall_days":0,"w3_bridge_id":2,"w3_request_id":2}`
- 后置 usage=`{"used_month_by_month":{"1":4120},"used_year":4120}`；caps=`{"adult_males":1030,"annual_base":30900,"annual_cap":30900,"code":"OK","corvee_bp":10000,"error":"","message":"","monthly_base":4120,"monthly_cap":4120,"ok":true,"remaining_month":4114,"remaining_year":30894,"used_month":6,"used_year":6}`
- 流水末条（_corvee_requests）=`[{"clock":"-770-01-01","granted_days":3,"month":1,"quota_days":3,"region_id":"qin_qixi","requested_days":3,"seq":2,"shortfall_days":0,"w3_bridge_id":1,"w3_request_id":1,"work_kind":"road","year":-770},{"clock":"-770-01-01","granted_days":3,"month":1,"quota_days":3,"region_id":"qin_qixi","requested_days":3,"seq":4,"shortfall_days":0,"w3_bridge_id":2,"w3_request_id":2,"work_kind":"road","year":-770},{"clock":"-770-01-01","granted_days":4114,"month":1,"quota_days":4114,"region_id":"qin_qixi","requested_days":5000,"seq":5,"shortfall_days":886,"w3_bridge_id":3,"w3_request_id":3,"work_kind":"wall","year":-770}]`
- ledger 末条=`{"clock":"-770-01-01","day":1,"granted_days":3,"kind":"corvee_consume","month":1,"quota_days":3,"region_id":"qin_qixi","requested_days":3,"seq":4,"shortfall_days":0,"w3_bridge_id":2,"w3_request_id":2,"work_kind":"road","year":-770}`
- 请求 5000 日 wall → `{"code":"OK","error":"","granted_days":4114,"message":"","ok":true,"quota_days":4114,"shortfall_days":886,"w3_bridge_id":3,"w3_request_id":3}`；usage=`{"used_month_by_month":{"1":4120},"used_year":4120}`
- 推到 -770-03-01（busy 月）再请 1 日 road → `{"code":"W4_WORKS_SEASON_CLOSED","message":"农忙月不可请力役","ok":false}`；corvee 未变=true

## 7. 田租 harvest（-770/05/10 qin_qixi_p02）

- harvest ok=true，facts 数=1
- 仓账 before：`{"general":{"millet":3744,"sum":3744},"military":{"millet":299,"sum":299},"relief":{"millet":598,"sum":598},"seed":{"broomcorn":11954,"hemp":11954,"millet":11954,"soybean":11954,"sum":59770,"wheat":11954}}`
- 仓账 after：`{"general":{"millet":744,"sum":48975,"wheat":48231},"military":{"millet":299,"sum":299},"relief":{"millet":598,"sum":598},"seed":{"broomcorn":11954,"hemp":11954,"millet":11954,"soybean":11954,"sum":62768,"wheat":14952}}`
- treasury_grain_he：3000 → 3000
- treasury_cash：250344 → 250344，sink：1028 → 1028
- all_cash：1000000 → 1000000，守恒=true
- rent_settled=`{"48":{"bridge_id":1,"capacity_shortfall_he":1698,"clock":"-770-05-10","crop_id":"wheat","general_shortfall_he":0,"general_stored_he":46982,"region_id":"qin_qixi","rent_due_he":4698,"rent_paid_he":3000,"rent_year":-770,"shortfall_he":1698,"w3_general_fact_id":50}}`
- journal：129 → 130
- ledger 末条（rent_settled）=`{"clock":"-770-05-10","crop_id":"wheat","day":10,"kind":"rent_settled","month":5,"region_id":"qin_qixi","rent_due_he":4698,"rent_paid_he":3000,"seq":66,"shortfall_he":1698,"w3_rent_fact_id":48,"year":-770}`
- harvest 后快照检查：`{"base_w3_hash_equal":true,"base_w3_hash_recomputed":"65fc396aa46cf1a74e273809668ef1a376932605a5e87c6f7defae6184e51549","base_w3_hash_stored":"65fc396aa46cf1a74e273809668ef1a376932605a5e87c6f7defae6184e51549","clone_code":"OK","clone_message":"","clone_ok":true,"from_snapshot_code":"OK","from_snapshot_message":"","from_snapshot_ok":true}`

## 8. 快照 / 版本 / 篡改（run_days(14) 后）

- 顶层键：["w3", "w4_extra", "w4_schema_version"]；w4_extra 键：["base_w3_hash", "containers", "day_closed", "idempotency", "journal", "rng", "tables_hash"]
- from_snapshot_w4 ok=true，code=OK，恢复逐字一致=true
- 篡改 containers 金额+1 并重算 hash → `{"code":"W4_SNAPSHOT_INTEGRITY","message":"w4_snapshot 与输入快照不一致","ok":false}`
- 篡改 w4_schema_version=0 → `{"code":"W4_SNAPSHOT_VERSION_MISMATCH","message":"w4_schema_version 必须为 1","ok":false}`
- 篡改 journal[13].result 并重算 hash → `{"code":"W4_SNAPSHOT_INTEGRITY","message":"journal 第 14 条重演结果不一致","ok":false}`
- 删除 fiscal_v1 容器并重算 hash → `{"code":"W4_SNAPSHOT_VERSION_MISMATCH","message":"containers 键必须精确为 [\"fiscal_v1\"]","ok":false}`

## 9. 实测健康检查（基于本次运行结果动态判定，无硬编码）

- [PASS] 默认政策 1 月请力役 3 日 road（genesis 初始政策） — {"code":"OK","granted_days":3,"message":"","ok":true,"quota_days":3,"shortfall_days":0}
- [PASS] 显式 int 月份政策后 1 月请力役 3 日 road — {"code":"OK","error":"","granted_days":3,"message":"","ok":true,"quota_days":3,"shortfall_days":0,"w3_bridge_id":2,"w3_request_id":2}
- [PASS] 3 月（busy 月）请力役被拒为 W4_WORKS_SEASON_CLOSED — {"code":"W4_WORKS_SEASON_CLOSED","message":"农忙月不可请力役","ok":false}
- [PASS] harvest 后 base_w3_hash 等于按当前 W3 重算值 — 65fc396aa46cf1a74e273809668ef1a376932605a5e87c6f7defae6184e51549 vs 65fc396aa46cf1a74e273809668ef1a376932605a5e87c6f7defae6184e51549
- [PASS] harvest 后 clone() 成功 — ok=true code=OK msg=
- [PASS] harvest 后 from_snapshot_w4 成功 — ok=true code=OK msg=
- [PASS] run_days(14) 后 from_snapshot_w4 成功且快照逐字相等 — code=OK
- [PASS] 篡改 containers 金额+1 并重算 hash 被拒 — {"code":"W4_SNAPSHOT_INTEGRITY","message":"w4_snapshot 与输入快照不一致","ok":false}
- [PASS] 篡改 w4_schema_version=0 被拒 — {"code":"W4_SNAPSHOT_VERSION_MISMATCH","message":"w4_schema_version 必须为 1","ok":false}
- [PASS] 篡改 journal result 并重算 hash 被拒 — {"code":"W4_SNAPSHOT_INTEGRITY","message":"journal 第 14 条重演结果不一致","ok":false}
- [PASS] 删除 fiscal_v1 容器被拒 — {"code":"W4_SNAPSHOT_VERSION_MISMATCH","message":"containers 键必须精确为 [\"fiscal_v1\"]","ok":false}
- [PASS] 12/30 封账：w4_request/sow 被拒、harvest 允许、次日 day_closed 清零 — w4=W4_DAY_CLOSED w3=W4_DAY_CLOSED harvest_ok=true next_day_closed=false
- [PASS] all_cash 守恒（每个采样点等于初始 1,000,000） — 采样 10 点，不守恒 0 点

- 健康检查汇总：PASS 13 / 13

## 10. 现状与门禁

- 守恒采样点：all_cash 应恒等于初始 1,000,000，逐点结果已在 §9 汇总（详见 JSON `conservation_samples`）。
- 门禁脚本覆盖 A–G（§8），本次采集时最近一次门禁结果见 `w4_01_gate_output.txt`。
- 本次门禁输出末行：`W4-01 RESULT passed=621 failed=0 total=621`
- 本脚本采集证据时 `health_checks` 是否全部 PASS：true

