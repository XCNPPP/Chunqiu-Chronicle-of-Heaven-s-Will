extends RefCounted
## W3-02 纯农艺/历法/定点工具。只做整数运算，不持有状态、不读写文件。

const CROP_IDS: Array[String] = ["millet", "broomcorn", "soybean", "wheat", "rice", "hemp"]
const REGION_IDS: Array[String] = [
	"chu_jianghan", "chu_yunmeng", "jin_fenghui", "jin_jinbeiyuan",
	"qi_haibin", "qi_linzi", "qin_qixi", "qin_weibei",
]
const NATION_BY_REGION: Dictionary = {
	"qin_qixi": "QIN", "qin_weibei": "QIN",
	"jin_fenghui": "JIN", "jin_jinbeiyuan": "JIN",
	"qi_linzi": "QI", "qi_haibin": "QI",
	"chu_jianghan": "CHU", "chu_yunmeng": "CHU",
}
const SEED_KEYS: Array[String] = ["millet", "broomcorn", "soybean", "wheat", "rice", "hemp"]
const STAGE_KEYS: Array[String] = ["emergence", "vegetative", "reproductive", "filling", "mature"]
const CULTIVABLE_KINDS: Array[String] = ["dryland", "paddy"]
const NON_CULTIVABLE_KINDS: Array[String] = ["pasture", "marsh", "woodland", "hillside"]
const MIN_ABS_DAY: int = -36000000
const MAX_ABS_DAY: int = 36000359
const BP_DENOM: int = 10000
const MAX_FERTILITY: int = 100


static func floor_div(value: int, denom: int) -> int:
	var q: int = value / denom
	var r: int = value % denom
	if r != 0 and value < 0:
		q -= 1
	return q


static func ceil_div(value: int, denom: int) -> int:
	return -floor_div(-value, denom)


static func mul_bp(value: int, bp: int) -> int:
	return floor_div(value * bp, BP_DENOM)


static func abs_day(year: int, month: int, day: int) -> int:
	return year * 360 + (month - 1) * 30 + (day - 1)


static func date_of_abs(abs_value: int) -> Dictionary:
	var year: int = floor_div(abs_value, 360)
	var doy: int = abs_value - year * 360
	return {"year": year, "month": doy / 30 + 1, "day": doy % 30 + 1}


static func is_valid_abs(abs_value: Variant) -> bool:
	if typeof(abs_value) != TYPE_INT:
		return false
	var a: int = int(abs_value)
	if a < MIN_ABS_DAY or a > MAX_ABS_DAY:
		return false
	var d: Dictionary = date_of_abs(a)
	return int(d["year"]) >= -100000 and int(d["year"]) <= 100000 and int(d["month"]) >= 1 and int(d["month"]) <= 12 and int(d["day"]) >= 1 and int(d["day"]) <= 30


static func is_valid_md(md_value: Variant) -> bool:
	if typeof(md_value) != TYPE_INT:
		return false
	var md: int = int(md_value)
	if md < 101 or md > 1230:
		return false
	var month: int = md / 100
	var day: int = md % 100
	return month >= 1 and month <= 12 and day >= 1 and day <= 30


static func md_of_abs(abs_value: int) -> int:
	var d: Dictionary = date_of_abs(abs_value)
	return int(d["month"]) * 100 + int(d["day"])


static func all_mds_in_window(start_md: int, end_md: int) -> Array:
	var out: Array = []
	for month in range(1, 13):
		for day in range(1, 31):
			var md: int = month * 100 + day
			if md >= start_md and md <= end_md:
				out.append(md)
	return out


static func crop_by_id(tables: Dictionary, crop_id: String) -> Dictionary:
	if not tables.has("crops"):
		return {}
	for crop in tables["crops"].get("crops", []):
		if str(crop["id"]) == crop_id:
			return crop
	return {}


static func soil_params(tables: Dictionary) -> Dictionary:
	return tables.get("soil_params", {})


static func initial_region_entry(tables: Dictionary, region_id: String) -> Dictionary:
	if not tables.has("initial_lands"):
		return {}
	for entry in tables["initial_lands"].get("regions", []):
		if str(entry["region_id"]) == region_id:
			return entry
	return {}


static func initial_plot_entry(tables: Dictionary, plot_id: String) -> Dictionary:
	if not tables.has("initial_lands"):
		return {}
	for entry in tables["initial_lands"].get("regions", []):
		for plot in entry["plots"]:
			if str(plot["id"]) == plot_id:
				return plot
	return {}


static func is_planting_date_allowed(crop: Dictionary, month: int, day: int) -> bool:
	var md: int = month * 100 + day
	return md >= int(crop["plant_start_md"]) and md <= int(crop["plant_end_md"])


static func is_planting_abs_allowed(crop: Dictionary, abs_value: int) -> bool:
	var d: Dictionary = date_of_abs(abs_value)
	return is_planting_date_allowed(crop, int(d["month"]), int(d["day"]))


static func harvest_window_abs(crop: Dictionary, expected_abs: int) -> Dictionary:
	var maturity: Dictionary = date_of_abs(expected_abs)
	var y: int = int(maturity["year"])
	var smd: int = int(crop["harvest_start_md"])
	var emd: int = int(crop["harvest_end_md"])
	return {
		"start": abs_day(y, smd / 100, smd % 100),
		"end": abs_day(y, emd / 100, emd % 100),
	}


static func is_timely(crop: Dictionary, expected_abs: int, harvest_abs: int) -> bool:
	var win: Dictionary = harvest_window_abs(crop, expected_abs)
	return harvest_abs >= int(win["start"]) and harvest_abs <= int(win["end"])


static func is_mature(expected_abs: int, today_abs: int) -> bool:
	return today_abs >= expected_abs


static func growth_stage(crop: Dictionary, sown_abs: int, expected_abs: int, today_abs: int) -> String:
	if today_abs < sown_abs:
		return ""
	var elapsed: int = today_abs - sown_abs
	var grow_days: int = int(crop["grow_days"])
	if elapsed >= grow_days:
		return "mature"
	var stages: Array = crop["stage_end_days"]
	if elapsed < int(stages[0]):
		return "emergence"
	if elapsed < int(stages[1]):
		return "vegetative"
	if elapsed < int(stages[2]):
		return "reproductive"
	return "filling"


static func next_streak(last_crop_id: String, old_streak: int, crop_id: String) -> int:
	if last_crop_id == crop_id and old_streak >= 1:
		return old_streak + 1
	return 1


static func output_breakdown(crop: Dictionary, suitability_bp: int, fertility_factor_bp: int, sown_area_mu: int) -> Dictionary:
	var base_value: int = int(crop["base_fiber_units_per_mu"]) if str(crop["output_kind"]) == "fiber" else int(crop["base_grain_he_per_mu"])
	var after_suit: int = mul_bp(base_value, suitability_bp)
	var potential: int = mul_bp(after_suit, fertility_factor_bp)
	var fodder_per_mu: int = mul_bp(mul_bp(int(crop["base_fodder_units_per_mu"]), suitability_bp), fertility_factor_bp)
	return {
		"base_output_per_mu": base_value,
		"suitability_bp": suitability_bp,
		"fertility_factor_bp": fertility_factor_bp,
		"potential_output_per_mu": potential,
		"output_units": potential * sown_area_mu,
		"fodder_units": fodder_per_mu * sown_area_mu,
	}


static func fertility_breakdown(before: int, plot_area_mu: int, sown_area_mu: int, crop: Dictionary, last_crop_id: String, old_streak: int) -> Dictionary:
	var new_streak_calc: int = next_streak(last_crop_id, old_streak, str(crop["id"]))
	var raw_cont: int = mini(int(crop["cont_cap_points"]), int(crop["cont_step_points"]) * maxi(0, new_streak_calc - 1))
	var cost_points: int = int(crop["soil_cost_points"])
	var legume_points: int = int(crop["legume_gain_points"])
	var cost_applied: int = ceil_div(cost_points * sown_area_mu, plot_area_mu)
	var cont_applied: int = ceil_div(raw_cont * sown_area_mu, plot_area_mu)
	var legume_applied: int = floor_div(legume_points * sown_area_mu, plot_area_mu)
	var raw_after: int = before - cost_applied - cont_applied + legume_applied
	var after: int = clampi(raw_after, 0, MAX_FERTILITY)
	return {
		"before": before,
		"soil_cost_points": cost_applied,
		"cont_penalty_points": cont_applied,
		"legume_gain_points": legume_applied,
		"raw_after": raw_after,
		"clamp_adjustment_points": after - raw_after,
		"after": after,
	}


static func recovery_points(fertility: int, bands: Array) -> int:
	for band in bands:
		if fertility >= int(band["min_fertility"]) and fertility <= int(band["max_fertility"]):
			return int(band["points_per_month"])
	return -1


static func initial_seed_expected(nation_id: String, region_id: String, crops_table: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for crop in crops_table["crops"]:
		var cid: String = str(crop["id"])
		var suit: int = int(crop["suitability_by_region_bp"][region_id])
		var amount: int = 0
		if suit > 0:
			amount = 16000 if (cid == "rice" and nation_id == "CHU") else 12000
		out[cid] = amount
	return out
