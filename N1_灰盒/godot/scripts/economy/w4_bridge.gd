## W4-01 赋役 · W4 侧静态适配层（不继承任何类，全静态函数）。
## 只读 W3；红线：绝不修改任何既有 W3 文件 / data/schema/manifest.json。

const W4_PARAMS_SCHEMA_PATH := "res://data/schema/w4_fiscal_params.schema.json"
const W4_INITIAL_SCHEMA_PATH := "res://data/schema/w4_initial_treasury.schema.json"
const PARAMS_PATH := "res://data/w4/w4_fiscal_params.json"
const INITIAL_PATH := "res://data/w4/w4_initial_treasury.json"
const REGION_IDS := ["qin_qixi", "qin_weibei", "jin_fenghui", "jin_jinbeiyuan", "qi_haibin", "qi_linzi", "chu_jianghan", "chu_yunmeng"]
const GRAIN_CROP_IDS := ["broomcorn", "millet", "rice", "soybean", "wheat"]

const ValueUtils = preload("res://godot/scripts/core/value_utils.gd")
const SchemaValidator = preload("res://godot/scripts/core/schema_validator.gd")
const GranaryV4 = preload("res://godot/scripts/economy/granary_v4.gd")


static func load_w4_tables() -> Dictionary:
	var raw: Dictionary = {}
	var p := _read_json_object(PARAMS_PATH)
	if not p.ok:
		return _tables_fail(str(p.error))
	var i := _read_json_object(INITIAL_PATH)
	if not i.ok:
		return _tables_fail(str(i.error))
	raw["w4_fiscal_params"] = p.value
	raw["w4_initial_treasury"] = i.value
	var v := validate_w4_tables(raw)
	if not v.ok:
		return {"ok": false, "code": "W4_TABLES_INVALID", "message": str(v.message), "error": str(v.error), "tables": {}}
	return {"ok": true, "code": "OK", "message": "", "error": "", "tables": raw}


static func validate_w4_tables(raw: Variant) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		return _tables_fail("raw 必须为字典")
	var rd: Dictionary = raw
	if not _exact_keys(rd, ["w4_fiscal_params", "w4_initial_treasury"]):
		return _tables_fail("顶层键必须精确为 w4_fiscal_params / w4_initial_treasury")
	var params = rd["w4_fiscal_params"]
	var initial = rd["w4_initial_treasury"]
	if typeof(params) != TYPE_DICTIONARY or typeof(initial) != TYPE_DICTIONARY:
		return _tables_fail("两表必须为字典")
	var pe := _schema_errors(params, W4_PARAMS_SCHEMA_PATH)
	if pe != "":
		return _tables_fail("w4_fiscal_params schema 校验失败: " + pe)
	var ie := _schema_errors(initial, W4_INITIAL_SCHEMA_PATH)
	if ie != "":
		return _tables_fail("w4_initial_treasury schema 校验失败: " + ie)
	# 交叉校验三个初值相等
	if not _same_int(params.get("initial_treasury_grain_he"), initial.get("initial_treasury_grain_he")):
		return _tables_fail("两表 initial_treasury_grain_he 必须相等")
	if not _same_int(params.get("initial_treasury_cash_qian"), initial.get("initial_treasury_cash_qian")):
		return _tables_fail("两表 initial_treasury_cash_qian 必须相等")
	if not _same_int(params.get("initial_private_cash_qian_per_region"), initial.get("initial_private_cash_qian_per_region")):
		return _tables_fail("两表 initial_private_cash_qian_per_region 必须相等")
	# collection_day 1..28
	var cd = params.get("collection_day")
	if not _is_int(cd) or int(cd) < 1 or int(cd) > 28:
		return _tables_fail("collection_day 必须为 1..28 整数")
	# distress 范围
	if not _in_range(params.get("distress_threshold_bp"), 1, 10000):
		return _tables_fail("distress_threshold_bp 必须 1..10000")
	if not _in_range(params.get("distress_step_bp"), 0, 10000):
		return _tables_fail("distress_step_bp 必须 0..10000")
	# 月份表：升序无重复、互不相交、并集 1..12
	if not _valid_month_partition(params.get("busy_months"), params.get("corvee_months")):
		return _tables_fail("busy_months/corvee_months 必须升序无重复、互不相交且并集 1..12")
	return {"ok": true, "code": "OK", "message": "", "error": "",
		"params": (params as Dictionary).duplicate(true),
		"initial": (initial as Dictionary).duplicate(true)}


static func region_ids_from_tables(w3_tables: Dictionary) -> Dictionary:
	if typeof(w3_tables) != TYPE_DICTIONARY:
		return _payload_fail("w3_tables 必须为字典")
	var regs = w3_tables.get("regions", null)
	if typeof(regs) != TYPE_DICTIONARY or typeof(regs.get("regions")) != TYPE_ARRAY:
		return _payload_fail("w3_tables.regions.regions 必须为数组")
	var ids: Array = []
	for r in regs["regions"]:
		if typeof(r) != TYPE_DICTIONARY or typeof(r.get("id")) != TYPE_STRING:
			return _payload_fail("region 条目缺少字符串 id")
		ids.append(r["id"])
	var a: Array = ids.duplicate()
	a.sort()
	var b: Array = REGION_IDS.duplicate()
	b.sort()
	if not (a == b):
		return _payload_fail("regions 集合必须恰等于 REGION_IDS 八城")
	return {"ok": true, "code": "OK", "message": "", "error": "", "region_ids": ids}


static func projections(core_state: Dictionary, region_ids: Array) -> Dictionary:
	var out := {}
	for rid in region_ids:
		var r: Dictionary = {"regular_total": 0, "adult_count": 0, "adult_males_16_59": 0}
		var region = (core_state.get("regions", {}) as Dictionary).get(rid, null)
		var cohorts: Array = []
		if typeof(region) == TYPE_DICTIONARY and typeof(region.get("cohorts")) == TYPE_ARRAY:
			cohorts = region["cohorts"]
		for cohort in cohorts:
			if typeof(cohort) != TYPE_DICTIONARY:
				continue
			var cls := str(cohort.get("class_id", ""))
			var st := str(cohort.get("status", ""))
			var male: Array = cohort.get("male_age_counts", [])
			var female: Array = cohort.get("female_age_counts", [])
			if st == "regular":
				for age in range(61):
					r["regular_total"] = int(r["regular_total"]) + _at(male, age) + _at(female, age)
				for age in range(16, 60):
					var m := _at(male, age)
					var f := _at(female, age)
					r["adult_count"] = int(r["adult_count"]) + m + f
					if cls != "refugees":
						r["adult_males_16_59"] = int(r["adult_males_16_59"]) + m
		out[rid] = r
	return out


static func general_available_he(core: RefCounted, region_id: String) -> int:
	var g: Dictionary = GranaryV4._g(core, region_id)
	var total := 0
	for cid in GRAIN_CROP_IDS:
		total += GranaryV4._balance(g, "general", cid)
	return total


static func effective_treasury_grain_capacity_he(_state: Dictionary, _params: Dictionary) -> int:
	return 3000


# ---- 内部工具 ----

static func _tables_fail(msg: String) -> Dictionary:
	return {"ok": false, "code": "W4_TABLES_INVALID", "message": msg, "error": msg, "params": {}, "initial": {}}


static func _payload_fail(msg: String) -> Dictionary:
	return {"ok": false, "code": "W4_INVALID_PAYLOAD", "message": msg, "error": msg}


static func _read_json_object(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"ok": false, "value": {}, "error": "文件不存在: " + path}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {"ok": false, "value": {}, "error": "无法打开: " + path}
	var text := f.get_as_text()
	f.close()
	var parsed = JSON.parse_string(text)
	if parsed == null:
		return {"ok": false, "value": {}, "error": "JSON 解析失败: " + path}
	if typeof(parsed) != TYPE_DICTIONARY:
		return {"ok": false, "value": {}, "error": "JSON 根不是对象: " + path}
	return {"ok": true, "value": parsed, "error": ""}


static func _schema_errors(doc: Variant, schema_path: String) -> String:
	var sp := _read_json_object(schema_path)
	if not sp.ok:
		return "schema 读取失败: " + str(sp.error)
	var errors: Array = SchemaValidator.new().validate(sp.value, doc)
	if errors.is_empty():
		return ""
	var msg := ""
	for i in range(mini(errors.size(), 4)):
		msg += str(errors[i]) + "; "
	return msg


static func _exact_keys(d: Variant, keys: Array) -> bool:
	if typeof(d) != TYPE_DICTIONARY:
		return false
	var dd: Dictionary = d
	if dd.size() != keys.size():
		return false
	for k in keys:
		if not dd.has(k):
			return false
	return true


static func _is_int(v: Variant) -> bool:
	return ValueUtils.is_integral(v)


static func _same_int(a: Variant, b: Variant) -> bool:
	return _is_int(a) and _is_int(b) and int(a) == int(b)


static func _in_range(v: Variant, lo: int, hi: int) -> bool:
	return _is_int(v) and int(v) >= lo and int(v) <= hi


static func _valid_months(m: Variant) -> bool:
	if typeof(m) != TYPE_ARRAY:
		return false
	var prev := 0
	for v in m:
		if not _is_int(v):
			return false
		var n := int(v)
		if n < 1 or n > 12 or n <= prev:
			return false
		prev = n
	return true


static func _valid_month_partition(busy: Variant, corvee: Variant) -> bool:
	if not _valid_months(busy) or not _valid_months(corvee):
		return false
	var seen := {}
	for v in busy:
		seen[int(v)] = true
	for v in corvee:
		if seen.has(int(v)):
			return false
		seen[int(v)] = true
	if seen.size() != 12:
		return false
	for i in range(1, 13):
		if not seen.has(i):
			return false
	return true


static func _at(arr: Variant, i: int) -> int:
	if typeof(arr) != TYPE_ARRAY or i < 0 or i >= (arr as Array).size():
		return 0
	if not _is_int((arr as Array)[i]):
		return 0
	return int((arr as Array)[i])
