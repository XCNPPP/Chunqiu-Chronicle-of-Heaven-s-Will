# W3-07 水利工程 v1 实测证据摘要

- 生成日期：2026-12-27
- 权威来源：`tests/capture_w3_07_evidence.gd` 实际运行 `EconomySession.create_v7 / waterworks_request / run_days / from_snapshot_waterworks` 写入本摘要与 `w3_07_evidence.json`；原始测试输出另存 `w3_07_test_output.txt`、`w3_07_capture_output.txt`。
- v7 `table_hash`：7134788bdb7c4c805a1b8b025c7eb7d7b7fba389580742da01cd46bb22eb0d84
- 水利子表 `waterworks_hash`：9b86678c8d3e4a668de943f74a890d9fb816a5d2816ad2973e49cc0dd6c78488
- 冻结 v6 子集 hash：01230fd9fcd3624affeed62d3b7f4157556ccd76df8db0268cbff21946580c5c

## 关键实测
- 基线 qin_qixi_p01（渠）受益：`{"code":"OK","drainage_points":4,"drought_buffer_bp":156,"dyke_protection_bp":0,"error":"","irrigation_points":18,"month":1,"ok":true,"plot_id":"qin_qixi_p01","source_asset_ids":["ww_qin_qixi_canal"],"waterlog_drain_bp":0,"year":-770}`；qin_weibei_p01（井）受益：`{"code":"OK","drainage_points":0,"drought_buffer_bp":224,"dyke_protection_bp":0,"error":"","irrigation_points":8,"month":1,"ok":true,"plot_id":"qin_weibei_p01","source_asset_ids":["ww_qin_weibei_well"],"waterlog_drain_bp":0,"year":-770}`；无工程覆盖地块 qin_qixi_p03 为零受益：`{"code":"OK","drainage_points":0,"drought_buffer_bp":0,"dyke_protection_bp":0,"error":"","irrigation_points":0,"month":1,"ok":true,"plot_id":"qin_qixi_p03","source_asset_ids":[],"waterlog_drain_bp":0,"year":-770}`。
- 新建 well：`kind=waterwork_build`, fact_id=1, 成本 600 工日/500 粮；同 payload 幂等=true；异 payload code=WATERWORKS_IDEMPOTENCY_CONFLICT；from_snapshot=true/clone=true。
- 预算不足 shortfall：strict=true code=WATERWORKS_BUILD_INSUFFICIENT；strict=false kind=waterwork_build_shortfall，reason_codes=["GRAIN_OR_BUDGET_SHORTFALL"]，预算余=400；同 key 幂等=true，异 payload code=WATERWORKS_IDEMPOTENCY_CONFLICT。
- 缺工 shortfall：labor_drain_ok=true；kind=waterwork_build_shortfall，reason_codes=["LABOR_SHORTFALL"]，labor_needed=1100，labor_available=0。
- 岁修足额：自动 run_days(30) 后两条 waterwork_service；qin_qixi condition 86→98，silt 900→0，工 280/280，粮 260/260；qin_weibei condition 78→88。
- 公开保留 demander 守门：公开 `labor_allocate` 传入 `w3_07_waterworks/water_corvee` 返回 `V7_RESERVED_DEMANDER_FORBIDDEN`，facts 为空、整快照逐字不变。
- 决口受控夹具：build_ok=true，run_ok=true，breach_triggered=true，condition_after=28，受益查询={"code":"OK","drainage_points":5,"drought_buffer_bp":196,"dyke_protection_bp":0,"error":"","irrigation_points":23,"month":2,"ok":true,"plot_id":"qin_qixi_p01","source_asset_ids":["ww_qin_qixi_canal","ww_qin_qixi_dyke_0001"],"waterlog_drain_bp":0,"year":-770}。
- 本采集脚本失败计数：failed=0。

> 本摘要只陈述脚本实际跑出的场景，不替代完整测试矩阵；完整正反/篡改/迁移/月结嵌套断言见 `tests/run_w3_07_tests.gd` 与 `w3_07_test_output.txt`。
