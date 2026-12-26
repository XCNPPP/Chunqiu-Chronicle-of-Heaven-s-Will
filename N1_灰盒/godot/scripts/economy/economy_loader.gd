extends RefCounted
## W3-01 经济数据表加载、JSON Schema 校验、跨表约束校验与规范哈希。
## 纯静态工具；不写文件、不碰存档、不依赖 UI/W2 夹具。

const ValueUtils = preload("res://godot/scripts/core/value_utils.gd")
const SchemaValidator = preload("res://godot/scripts/core/schema_validator.gd")

const PARAMS_PATH := "res://data/w3/w3_population_params.json"
const REGIONS_PATH := "res://data/w3/w3_regions.json"
const PARAMS_SCHEMA_PATH := "res://data/schema/w3_population_params.schema.json"
const REGIONS_SCHEMA_PATH := "res://data/schema/w3_regions.schema.json"

const CLASS_IDS := ["farmers", "crafts", "shi", "merchants", "officials", "bonded", "refugees"]
const STATUS_IDS := ["regular", "hidden", "refugee"]
const NATION_IDS := ["QIN", "JIN", "QI", "CHU"]
const QUOTA_CLASS_KEYS := ["crafts", "merchants", "shi", "officials", "military"]
const USE_KEYS := ["domestic", "farm_core", "water_corvee", "pasture_herding", "farm_fertility", "water_construction"]
const MAX_AGE_INDEX := 60


static func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"ok": false, "error": "文件不存在：%s" % path}
	var f: FileAccess = FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {"ok": false, "error": "无法读取：%s" % path}
	var parser: JSON = JSON.new()
	var err: int = parser.parse(f.get_as_text())
	if err != OK:
		return {"ok": false, "error": "JSON 解析失败：%s（第 %d 行：%s）" % [path, parser.get_error_line(), parser.get_error_message()]}
	return {"ok": true, "value": parser.data}


static func _normalize_integral(value: Variant) -> Variant:
	if typeof(value) == TYPE_FLOAT and ValueUtils.is_integral(value):
		return int(value)
	if typeof(value) == TYPE_DICTIONARY:
		var out: Dictionary = {}
		for k in value.keys():
			out[k] = _normalize_integral(value[k])
		return out
	if typeof(value) == TYPE_ARRAY:
		var arr: Array = []
		for item in value:
			arr.append(_normalize_integral(item))
		return arr
	return value


static func canonical_text(value: Variant) -> String:
	match typeof(value):
		TYPE_DICTIONARY:
			var keys: Array = value.keys()
			keys.sort()
			var parts: PackedStringArray = PackedStringArray()
			for k in keys:
				parts.append(JSON.stringify(str(k)) + ":" + canonical_text(value[k]))
			return "{" + ",".join(parts) + "}"
		TYPE_ARRAY:
			var parts: PackedStringArray = PackedStringArray()
			for item in value:
				parts.append(canonical_text(item))
			return "[" + ",".join(parts) + "]"
		_:
			return JSON.stringify(value)


static func _sha256(text: String) -> String:
	var ctx: HashingContext = HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(text.to_utf8_buffer())
	return ctx.finish().hex_encode()


static func hash_tables(tables: Dictionary) -> String:
	return _sha256(canonical_text({"population_params": tables.get("population_params", {}), "regions": tables.get("regions", {})}))


static func _schema_validate(doc: Variant, schema_path: String) -> String:
	var sr: Dictionary = _read_json(schema_path)
	if not bool(sr.get("ok", false)):
		return str(sr.get("error", "schema 不可读"))
	var validator: RefCounted = SchemaValidator.new()
	var errors: Array = validator.validate(sr["value"], doc)
	if errors.is_empty():
		return ""
	var parts: PackedStringArray = PackedStringArray()
	for i in range(mini(errors.size(), 4)):
		parts.append(str(errors[i]))
	if errors.size() > 4:
		parts.append("…另有 %d 条" % (errors.size() - 4))
	return "schema 错误（%s）：%s" % [schema_path.get_file(), "；".join(parts)]


static func load_tables() -> Dictionary:
	var pr: Dictionary = _read_json(PARAMS_PATH)
	if not bool(pr.get("ok", false)):
		return {"ok": false, "error": str(pr.get("error", "参数表不可读"))}
	var rr: Dictionary = _read_json(REGIONS_PATH)
	if not bool(rr.get("ok", false)):
		return {"ok": false, "error": str(rr.get("error", "地区表不可读"))}
	return validate_tables({"population_params": pr["value"], "regions": rr["value"]})


static func _same_string_array(value: Variant, expected: Array) -> bool:
	if typeof(value) != TYPE_ARRAY:
		return false
	if (value as Array).size() != expected.size():
		return false
	for i in range(expected.size()):
		if typeof(value[i]) != TYPE_STRING or str(value[i]) != str(expected[i]):
			return false
	return true


static func _has_exact_keys(d: Dictionary, keys: Array) -> bool:
	if d.size() != keys.size():
		return false
	for k in keys:
		if not d.has(k):
			return false
	return true


static func _all_strings_unique(arr: Variant) -> bool:
	if typeof(arr) != TYPE_ARRAY:
		return false
	var seen: Dictionary = {}
	for item in arr:
		if typeof(item) != TYPE_STRING or str(item).strip_edges() == "" or str(item).length() > 64:
			return false
		if seen.has(item):
			return false
		seen[item] = true
	return true


static func _cohort_less(a: Dictionary, b: Dictionary) -> bool:
	var ia: int = CLASS_IDS.find(str(a.get("class_id", "")))
	var ib: int = CLASS_IDS.find(str(b.get("class_id", "")))
	if ia != ib:
		return ia < ib
	return STATUS_IDS.find(str(a.get("status", ""))) < STATUS_IDS.find(str(b.get("status", "")))


static func _region_less(a: Dictionary, b: Dictionary) -> bool:
	return str(a.get("id", "")) < str(b.get("id", ""))


static func _fail(msg: String) -> Dictionary:
	return {"ok": false, "error": msg}


## 校验并规范化；返回 { ok, error, tables, table_hash }。tables 的顶层键固定为 population_params/regions。
static func validate_tables(raw_tables: Variant) -> Dictionary:
	if typeof(raw_tables) != TYPE_DICTIONARY:
		return _fail("w3_tables 必须是字典")
	var raw: Dictionary = raw_tables as Dictionary
	if not _has_exact_keys(raw, ["population_params", "regions"]):
		return _fail("w3_tables 顶层必须且只能包含 population_params 与 regions")
	var normalized: Variant = _normalize_integral(raw)
	if typeof(normalized) != TYPE_DICTIONARY:
		return _fail("w3_tables 规范化失败")
	var tables: Dictionary = normalized as Dictionary
	var params: Dictionary = tables["population_params"]
	var region_doc: Dictionary = tables["regions"]

	var err: String = _schema_validate(params, PARAMS_SCHEMA_PATH)
	if err != "":
		return _fail(err)
	err = _schema_validate(region_doc, REGIONS_SCHEMA_PATH)
	if err != "":
		return _fail(err)

	# ---------------- params cross checks ----------------
	if not _same_string_array(params["class_ids"], CLASS_IDS):
		return _fail("class_ids 必须按固定 7 类顺序")
	if not _same_string_array(params["status_ids"], STATUS_IDS):
		return _fail("status_ids 必须按 regular/hidden/refugee 顺序")
	var hh_rules: Dictionary = params["household_transfer_rules"]
	if not _has_exact_keys(hh_rules, ["empty_destination_households", "min_source_households_remaining", "transfer_all_when_source_empty"]):
		return _fail("household_transfer_rules 字段必须完整")
	if not ValueUtils.is_integral(hh_rules["empty_destination_households"]) or int(hh_rules["empty_destination_households"]) != 1:
		return _fail("household_transfer_rules.empty_destination_households 必须为 1")
	if not ValueUtils.is_integral(hh_rules["min_source_households_remaining"]) or int(hh_rules["min_source_households_remaining"]) != 1:
		return _fail("household_transfer_rules.min_source_households_remaining 必须为 1")
	if typeof(hh_rules["transfer_all_when_source_empty"]) != TYPE_BOOL or not bool(hh_rules["transfer_all_when_source_empty"]):
		return _fail("household_transfer_rules.transfer_all_when_source_empty 必须为 true")
	if int(params["workdays_per_adult_month"]) < 1:
		return _fail("workdays_per_adult_month 必须 ≥ 1")
	if int(params["labor_min_age"]) != 12:
		return _fail("labor_min_age 必须为 12")
	var age_bp: Array = params["age_labor_bp"]
	var minor_expected: Dictionary = {13: 1500, 14: 2500, 15: 3500}
	for age in range(61):
		var v: int = int(age_bp[age])
		if v < 0 or v > 10000:
			return _fail("age_labor_bp[%d] 超出 0..10000" % age)
		if age <= 12 and v != 0:
			return _fail("age_labor_bp[%d] 在 0–12 岁必须为 0" % age)
		if minor_expected.has(age) and v != int(minor_expected[age]):
			return _fail("age_labor_bp[%d] 必须为表定 %d" % [age, int(minor_expected[age])])
		if age >= 16 and age <= 59 and v != 10000:
			return _fail("age_labor_bp[%d] 16–59 岁必须为 10000" % age)
	if int(params["birth_male_bp"]) < 0 or int(params["birth_male_bp"]) > 10000:
		return _fail("birth_male_bp 超出 0..10000")
	var elig: Array = params["labor_eligible_classes"]
	if not _all_strings_unique(elig):
		return _fail("labor_eligible_classes 必须为不重复的 class id 列表")
	for c in elig:
		if not CLASS_IDS.has(str(c)):
			return _fail("labor_eligible_classes 含未知 class：%s" % str(c))
	var pri: Dictionary = params["labor_use_priority_allowed"]
	if not _has_exact_keys(pri, USE_KEYS):
		return _fail("labor_use_priority_allowed 必须且只能含 6 个 use key")
	var expect_pri: Dictionary = {"domestic": [0], "farm_core": [1, 3], "water_corvee": [2], "pasture_herding": [3], "farm_fertility": [4], "water_construction": [5]}
	for use in USE_KEYS:
		var arr: Array = pri[use]
		if arr.size() < 1:
			return _fail("labor_use_priority_allowed.%s 不能为空" % use)
		for p in arr:
			if not (expect_pri[use] as Array).has(int(p)):
				return _fail("labor_use_priority_allowed.%s 只允许 %s，实际含 %d" % [use, str(expect_pri[use]), int(p)])
	for use in USE_KEYS:
		# 允许表配置为该 use 的子集，但核心优先级底线必须存在；不允许把某 use 改到别的优先级。
		for p in expect_pri[use]:
			if not (pri[use] as Array).has(int(p)):
				return _fail("labor_use_priority_allowed.%s 必须包含优先级 %d" % [use, int(p)])
	var fert_by_class: Dictionary = params["fertility_bp_by_class"]
	var mort_by_class: Dictionary = params["mortality_class_bp"]
	if not _has_exact_keys(fert_by_class, CLASS_IDS):
		return _fail("fertility_bp_by_class 必须覆盖 7 类")
	if not _has_exact_keys(mort_by_class, CLASS_IDS):
		return _fail("mortality_class_bp 必须覆盖 7 类")
	for cls in CLASS_IDS:
		for sex in ["male", "female"]:
			var base_arr: Array = params["mortality_bp_by_sex"][sex]
			for age in range(61):
				var eff: int = (int(base_arr[age]) * int(mort_by_class[cls])) / 10000
				if eff > 10000:
					return _fail("mortality 有效死亡率超过 10000：class=%s sex=%s age=%d eff=%d" % [cls, sex, age, eff])
	if int(params["fertility_health_bp"]) > 20000 or int(params["labor_health_bp"]) > 20000:
		return _fail("health_bp 超出 0..20000")
	var quota: Dictionary = params["non_agri_quota_days_by_nation"]
	if not _has_exact_keys(quota, NATION_IDS):
		return _fail("non_agri_quota_days_by_nation 必须覆盖四国")
	for nid in NATION_IDS:
		if not _has_exact_keys(quota[nid], QUOTA_CLASS_KEYS):
			return _fail("non_agri_quota_days_by_nation.%s 配额 key 必须为 %s" % [nid, str(QUOTA_CLASS_KEYS)])

	# ---------------- regions cross checks ----------------
	var nations: Dictionary = region_doc["nations"]
	var regions: Array = region_doc["regions"]
	if not _has_exact_keys(nations, NATION_IDS):
		return _fail("regions.nations 必须覆盖四国")
	var seen_region: Dictionary = {}
	var seen_plot_ids: Dictionary = {}
	var seen_asset_ids: Dictionary = {}
	var by_nation: Dictionary = {}
	for nid in NATION_IDS:
		by_nation[nid] = []
	for i in range(regions.size()):
		var reg: Dictionary = regions[i]
		var rid: String = str(reg["id"])
		if seen_region.has(rid):
			return _fail("regions 重复 id：%s" % rid)
		seen_region[rid] = true
		var nid: String = str(reg["nation_id"])
		if not NATION_IDS.has(nid):
			return _fail("region %s 未知 nation_id：%s" % [rid, nid])
		by_nation[nid].append(rid)
		for ans_key in ["plot_ids", "pasture_ids", "granary_ids", "water_asset_ids"]:
			if not _all_strings_unique(reg[ans_key]):
				return _fail("region %s.%s 必须是字符串数组且无重复" % [rid, ans_key])
		for pid in reg["plot_ids"]:
			if seen_plot_ids.has(str(pid)) or seen_asset_ids.has(str(pid)):
				return _fail("plot_ids 跨地区/跨类别重复：%s" % str(pid))
			seen_plot_ids[str(pid)] = rid
		for pid2 in reg["pasture_ids"]:
			if seen_plot_ids.has(str(pid2)) or seen_asset_ids.has(str(pid2)):
				return _fail("plot_ids/pasture_ids 跨地区/跨类别重复：%s" % str(pid2))
			seen_plot_ids[str(pid2)] = rid
		for aid in reg["granary_ids"]:
			if seen_asset_ids.has(str(aid)) or seen_plot_ids.has(str(aid)):
				return _fail("asset ids 跨地区/跨类别重复：%s" % str(aid))
			seen_asset_ids[str(aid)] = rid
		for aid2 in reg["water_asset_ids"]:
			if seen_asset_ids.has(str(aid2)) or seen_plot_ids.has(str(aid2)):
				return _fail("asset ids 跨地区/跨类别重复：%s" % str(aid2))
			seen_asset_ids[str(aid2)] = rid
		var cohorts: Array = reg["cohorts"]
		var seen_pair: Dictionary = {}
		var seen_classes: Dictionary = {}
		for cohort in cohorts:
			var cls: String = str(cohort["class_id"])
			var st: String = str(cohort["status"])
			var pair: String = cls + "|" + st
			if seen_pair.has(pair):
				return _fail("region %s 存在重复 cohort：%s" % [rid, pair])
			seen_pair[pair] = true
			seen_classes[cls] = true
			if cls == "refugees" and st != "refugee":
				return _fail("region %s 的 refugees 类必须使用 status=refugee" % rid)
			if cls != "refugees" and st == "refugee":
				return _fail("region %s 的非难民类 %s 不得使用 status=refugee" % [rid, cls])
			var male: Array = cohort["male_age_counts"]
			var female: Array = cohort["female_age_counts"]
			var pop: int = 0
			for age in range(61):
				pop += int(male[age]) + int(female[age])
			var hh: int = int(cohort["households"])
			if pop == 0 and hh != 0:
				return _fail("region %s cohort %s 人口为 0 时 households 必须为 0" % [rid, pair])
			if pop > 0 and hh < 1:
				return _fail("region %s cohort %s 人口 > 0 时 households 必须 ≥ 1" % [rid, pair])
		for cls in CLASS_IDS:
			if not seen_classes.has(cls):
				return _fail("region %s 缺少类 %s 的 cohort" % [rid, cls])
	for nid in NATION_IDS:
		var ids_arr: Array = nations[nid]["region_ids"]
		if not _all_strings_unique(ids_arr) or ids_arr.size() != 2:
			return _fail("nations.%s.region_ids 必须是 2 个不重复 region id" % nid)
		if by_nation[nid].size() != 2:
			return _fail("nations.%s 必须恰有 2 个 region，实际 %d" % [nid, by_nation[nid].size()])
		for rid in ids_arr:
			if not by_nation[nid].has(str(rid)):
				return _fail("nations.%s.region_ids 含不属于该国的 region：%s" % [nid, str(rid)])
	# 规范化排序，确保 state/facts/遍历、校验与 table_hash 对集合输入顺序不敏感。
	for nid_s in NATION_IDS:
		(nations[nid_s]["region_ids"] as Array).sort()
	var ans_keys: Array = ["plot_ids", "pasture_ids", "granary_ids", "water_asset_ids"]
	for reg_s in regions:
		for ak in ans_keys:
			(reg_s[ak] as Array).sort()
	regions.sort_custom(_region_less)
	for reg in regions:
		(reg["cohorts"] as Array).sort_custom(_cohort_less)
	region_doc["regions"] = regions
	tables["population_params"] = params
	tables["regions"] = region_doc
	return {"ok": true, "error": "", "tables": tables, "table_hash": hash_tables(tables)}
