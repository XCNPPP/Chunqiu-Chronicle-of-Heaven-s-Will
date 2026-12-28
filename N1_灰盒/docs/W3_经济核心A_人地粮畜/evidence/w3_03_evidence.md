# W3-03 实测证据（由 capture_w3_03_evidence.gd 真实运行生成）

- 生成方式：Godot 4.7.2 headless，`res://tests/capture_w3_03_evidence.gd`；数值不手填。
- 装载：`EconomyLoader.load_tables_v3()`；共有表：population_params, regions, crops, soil_params, initial_lands, weather_params, operation_params, disaster_params, warm_winter_params。
- **v3 table_hash**：`ef784f509cb8874aca7b3e398813120cba752001520c32a4da39d57f6e6e8d20`
- v2 table_hash（旧路径，只读校验）：`4581e115337e95ad6390c11b589a2e0b02b858ccf18a1152a015df147de8161f`
- 种子 42 / 国 QIN；对照与处理各是独立新会话，仅处理组在播后第 11 日加一次小麦 `fertilize_apply`。

## 1. 对照（无追肥）YieldBreakdown（完整事实见 JSON）

```json
{
	"audited_gap_he": 0,
	"base_value_per_mu": 1600,
	"base_yield_he_per_mu": 1600,
	"basis": "W3-03_yield_breakdown_v1",
	"crop_id": "wheat",
	"date": {
		"day": 6,
		"month": 1,
		"year": -769
	},
	"disaster_bp_remain": 6280,
	"factor_loss_total_he": 192209,
	"fertility_before": 72,
	"fertility_factor_bp": 8040,
	"field_harvest_loss_he": 31500,
	"field_harvest_loss_units": 31500,
	"fodder_basis": "W3-02_prefix_base_x_suit_x_fert",
	"fodder_units": 107940,
	"gross_candidate_he": 63000,
	"gross_candidate_units": 63000,
	"harvest_labor_ready": false,
	"harvest_loss_bp": 5000,
	"harvest_overdue_days": 236,
	"injury_bp_by_disaster": {
		"drought": 0,
		"frost": 0,
		"pest": 1470,
		"waterlog": 2250
	},
	"injury_bp_total": 3720,
	"late_harvest_loss_bp": 2500,
	"late_sow_days": 9,
	"late_sow_penalty_bp": 1080,
	"loss_audit_steps": [
		{
			"actual_after_total_he": 179200,
			"actual_per_mu_after_he": 1280,
			"before_total_he": 224000,
			"factor_bp": 8000,
			"factor_loss_he": 44800,
			"ideal_after_total_he": 179200,
			"rounding_tail_he": 0,
			"step": "suitability"
		},
		{
			"actual_after_total_he": 144060,
			"actual_per_mu_after_he": 1029,
			"before_total_he": 179200,
			"factor_bp": 8040,
			"factor_loss_he": 35124,
			"ideal_after_total_he": 144076,
			"rounding_tail_he": 16,
			"step": "fertility"
		},
		{
			"actual_after_total_he": 112840,
			"actual_per_mu_after_he": 806,
			"before_total_he": 144060,
			"factor_bp": 7834,
			"factor_loss_he": 31204,
			"ideal_after_total_he": 112856,
			"rounding_tail_he": 16,
			"step": "water"
		},
		{
			"actual_after_total_he": 100520,
			"actual_per_mu_after_he": 718,
			"before_total_he": 112840,
			"factor_bp": 8920,
			"factor_loss_he": 12187,
			"ideal_after_total_he": 100653,
			"rounding_tail_he": 133,
			"step": "management"
		},
		{
			"actual_after_total_he": 63000,
			"actual_per_mu_after_he": 450,
			"before_total_he": 100520,
			"factor_bp": 6280,
			"factor_loss_he": 37394,
			"ideal_after_total_he": 63126,
			"rounding_tail_he": 126,
			"step": "disaster_acute"
		},
		{
			"actual_after_total_he": 31500,
			"actual_per_mu_after_he": -1,
			"before_total_he": 63000,
			"factor_bp": 5000,
			"factor_loss_he": 31500,
			"ideal_after_total_he": 31500,
			"rounding_tail_he": 0,
			"step": "harvest_loss"
		}
	],
	"management_bp": 8920,
	"missed_harvest_labor_penalty_bp": 2200,
	"missed_hoe_weed_penalty_bp": 0,
	"missed_plough_penalty_bp": 0,
	"net_harvest_he": 31500,
	"net_output_per_mu": 225,
	"output_kind": "grain",
	"plot_id": "qin_qixi_p02",
	"potential_after_fertility": 1029,
	"potential_after_management": 718,
	"potential_after_suitability": 1280,
	"potential_after_water": 806,
	"potential_he_per_mu": 450,
	"potential_output_per_mu": 450,
	"rounding_tail_total_he": 291,
	"sown_area_mu": 140,
	"suitability_bp": 8000,
	"theoretical_max_he": 224000,
	"water_bp": 7834,
	"water_months": 11,
	"water_stress_sum": 23835
}
```

- run_days(365) ok=true；harvest ok=true；快照恢复并逐规范文本相等=true。

## 2. 追肥单变量对照

| 字段 | 对照（无追肥） | 处理（追肥一次） |
|---|---:|---:|
| fertility_factor_bp | 8040 | 8320 |
| water_bp | 7834 | 7834 |
| management_bp | 8920 | 8920 |
| disaster_bp_remain | 6280 | 6280 |
| potential_output_per_mu | 450 | 466 |
| gross_candidate_he | 63000 | 65240 |
| field_harvest_loss_he | 31500 | 32620 |
| net_harvest_he | 31500 | 32620 |
| net_output_per_mu | 225 | 233 |

- 处理组追肥请求 ok=true（code=OK）；推进到第 365 日 ok=true；harvest ok=true。
- 实测判定（由上面两次真实运行的字段自动比较）：两次完整运行和追肥均成功；处理组仅 fertility_factor_bp 提高，water_bp / management_bp / disaster_bp_remain 均与对照相同，随后的单产差可由该链复算。

## 3. 对照会话事实计数

- `weather_month`: 26
- `fallow_recovery`: 12
- `disaster`: 4
- `management_shortfall`: 1
- `birth`: 21
- `death`: 30
- `age_move`: 1234
- `harvest_yield`: 1

> 全量自动测试与回归结果见 `w3_03_test_output.txt` / `w3_03_regression_summary.txt`；本文件只记上面这一组真实运行的可重放数值。
