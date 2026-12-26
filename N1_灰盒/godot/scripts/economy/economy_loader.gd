extends RefCounted
## W3-01 经济数据表加载、JSON Schema 校验、跨表约束校验与规范哈希。
## 纯静态工具；不写文件、不碰存档、不依赖 UI/W2 夹具。

const ValueUtils = preload("res://godot/scripts/core/value_utils.gd")
const SchemaValidator = preload("res://godot/scripts/core/schema_validator.gd")
const Agronomy = preload("res://godot/scripts/economy/economy_agronomy.gd")

const PARAMS_PATH := "res://data/w3/w3_population_params.json"
const REGIONS_PATH := "res://data/w3/w3_regions.json"
const PARAMS_SCHEMA_PATH := "res://data/schema/w3_population_params.schema.json"
const REGIONS_SCHEMA_PATH := "res://data/schema/w3_regions.schema.json"
const CROPS_PATH := "res://data/w3/w3_crops.json"
const SOIL_PATH := "res://data/w3/w3_soil_params.json"
const INITIAL_LANDS_PATH := "res://data/w3/w3_initial_lands.json"
const CROPS_SCHEMA_PATH := "res://data/schema/w3_crops.schema.json"
const SOIL_SCHEMA_PATH := "res://data/schema/w3_soil_params.schema.json"
const INITIAL_LANDS_SCHEMA_PATH := "res://data/schema/w3_initial_lands.schema.json"
const V2_TABLE_KEYS := ["population_params", "regions", "crops", "soil_params", "initial_lands"]
const MAX_FACT_VALUE := 1000000000
const PLOT_KEYS := [
	"id", "region_id", "area_mu", "kind", "cultivable", "status", "crop_id",
	"sown_abs_day", "expected_harvest_abs_day", "sown_area_mu", "last_crop_id",
	"same_crop_streak", "fallow_since_abs_day", "fertility",
]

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


static func hash_tables_v2(tables: Dictionary) -> String:
	var payload: Dictionary = {}
	for key in V2_TABLE_KEYS:
		payload[key] = tables.get(key, {})
	return _sha256(canonical_text(payload))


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


static func load_tables_v2() -> Dictionary:
	var docs: Dictionary = {}
	var paths: Dictionary = {
		"population_params": PARAMS_PATH, "regions": REGIONS_PATH,
		"crops": CROPS_PATH, "soil_params": SOIL_PATH, "initial_lands": INITIAL_LANDS_PATH,
	}
	for key in V2_TABLE_KEYS:
		var r: Dictionary = _read_json(str(paths[key]))
		if not bool(r.get("ok", false)):
			return _fail("%s 表不可读：%s" % [key, str(r.get("error", ""))])
		docs[key] = r["value"]
	return validate_tables_v2(docs)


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


static func _crop_less(a: Dictionary, b: Dictionary) -> bool:
	return Agronomy.CROP_IDS.find(str(a.get("id", ""))) < Agronomy.CROP_IDS.find(str(b.get("id", "")))


static func _initial_region_less(a: Dictionary, b: Dictionary) -> bool:
	return Agronomy.REGION_IDS.find(str(a.get("region_id", ""))) < Agronomy.REGION_IDS.find(str(b.get("region_id", "")))


static func _expected_output_kind(crop_id: String) -> String:
	return "fiber" if crop_id == "hemp" else "grain"


static func _expected_kinds(crop_id: String) -> Array:
	return ["paddy"] if crop_id == "rice" else ["dryland"]


static func _validate_crop_cross(crop_doc: Dictionary) -> String:
	if not _same_string_array(crop_doc["crop_ids"], Agronomy.CROP_IDS):
		return "crops.crop_ids 必须按固定六作物顺序"
	if not _same_string_array(crop_doc["region_ids"], Agronomy.REGION_IDS):
		return "crops.region_ids 必须按固定八地区顺序"
	var seen: Dictionary = {}
	for crop in crop_doc["crops"]:
		var cid: String = str(crop["id"])
		if seen.has(cid):
			return "crops 重复 id：%s" % cid
		seen[cid] = true
		if not Agronomy.CROP_IDS.has(cid):
			return "crops 含未知 id：%s" % cid
		if str(crop["name"]).strip_edges() == "":
			return "crop %s name 不能为空" % cid
		if str(crop["output_kind"]) != _expected_output_kind(cid):
			return "crop %s output_kind 必须为 %s" % [cid, _expected_output_kind(cid)]
		var kinds: Array = crop["kind_allowed"]
		var exp_kinds: Array = _expected_kinds(cid)
		if kinds.size() != exp_kinds.size():
			return "crop %s kind_allowed 不符合固定地类约束" % cid
		for k in exp_kinds:
			if not kinds.has(k):
				return "crop %s kind_allowed 必须只含 %s" % [cid, str(exp_kinds)]
		var ps: int = int(crop["plant_start_md"])
		var pe: int = int(crop["plant_end_md"])
		var hs: int = int(crop["harvest_start_md"])
		var he: int = int(crop["harvest_end_md"])
		if not Agronomy.is_valid_md(ps) or not Agronomy.is_valid_md(pe) or ps > pe:
			return "crop %s 播种窗非法" % cid
		if not Agronomy.is_valid_md(hs) or not Agronomy.is_valid_md(he) or hs > he:
			return "crop %s 收获窗非法" % cid
		var grow: int = int(crop["grow_days"])
		var stages: Array = crop["stage_end_days"]
		if grow < 1 or grow > 360 or stages.size() != 3:
			return "crop %s grow_days/stage_end_days 非法" % cid
		for si in range(3):
			if int(stages[si]) < 1 or int(stages[si]) >= grow:
				return "crop %s stage_end_days[%d] 必须落在 1..grow_days-1" % [cid, si]
			if si > 0 and int(stages[si]) <= int(stages[si - 1]):
				return "crop %s stage_end_days 必须严格递增" % cid
		if int(crop["base_grain_he_per_mu"]) < 0 or int(crop["base_fiber_units_per_mu"]) < 0 or int(crop["base_fodder_units_per_mu"]) < 0:
			return "crop %s 产出基数不得为负" % cid
		if str(crop["output_kind"]) == "grain":
			if int(crop["base_grain_he_per_mu"]) <= 0 or int(crop["base_fiber_units_per_mu"]) != 0:
				return "crop %s 粮食主产必须 base_grain>0 且 base_fiber=0" % cid
		else:
			if int(crop["base_fiber_units_per_mu"]) <= 0 or int(crop["base_grain_he_per_mu"]) != 0:
				return "crop %s 纤维主产必须 base_fiber>0 且 base_grain=0" % cid
		if int(crop["seed_rate_he_per_mu"]) < 1:
			return "crop %s seed_rate_he_per_mu 必须 ≥ 1" % cid
		if int(crop["soil_cost_points"]) < 0 or int(crop["soil_cost_points"]) > 100:
			return "crop %s soil_cost_points 超出 0..100" % cid
		if int(crop["legume_gain_points"]) < 0 or int(crop["legume_gain_points"]) > 100:
			return "crop %s legume_gain_points 超出 0..100" % cid
		if int(crop["cont_step_points"]) < 0 or int(crop["cont_cap_points"]) < int(crop["cont_step_points"]) or int(crop["cont_cap_points"]) > 100:
			return "crop %s cont_step/cont_cap 非法" % cid
		var suit: Dictionary = crop["suitability_by_region_bp"]
		if not _has_exact_keys(suit, Agronomy.REGION_IDS):
			return "crop %s suitability_by_region_bp 必须覆盖八地区" % cid
		for rid in Agronomy.REGION_IDS:
			var sbp: int = int(suit[rid])
			if sbp < 0 or sbp > 10000:
				return "crop %s 对 %s 适宜度越界" % [cid, rid]
			if cid == "rice" and str(Agronomy.NATION_BY_REGION[rid]) == "CHU" and sbp <= 0:
				return "稻对楚两地区适宜度必须 > 0"
			if cid == "rice" and str(Agronomy.NATION_BY_REGION[rid]) != "CHU" and sbp != 0:
				return "稻对非楚地区适宜度必须为 0"
			if cid != "rice" and sbp <= 0:
				return "旱作/麻 %s 对 %s 适宜度必须 > 0" % [cid, rid]
		# 播种窗内每一个合法日期都必须恰好在其成熟年的收获窗内。
		var plant_dates: Array = Agronomy.all_mds_in_window(ps, pe)
		if plant_dates.is_empty():
			return "crop %s 播种窗内无合法日期" % cid
		for md in plant_dates:
			var sown_abs: int = Agronomy.abs_day(0, int(md) / 100, int(md) % 100)
			var expected_abs: int = sown_abs + grow
			var win: Dictionary = Agronomy.harvest_window_abs(crop, expected_abs)
			if expected_abs < int(win["start"]) or expected_abs > int(win["end"]):
				return "crop %s 在播种日 %d 的成熟日 %d 不在收获窗 %d..%d" % [cid, int(md), expected_abs, int(win["start"]), int(win["end"])]
	for cid in Agronomy.CROP_IDS:
		if not seen.has(cid):
			return "crops 缺少作物：%s" % cid
	return ""


static func _validate_soil_cross(soil_doc: Dictionary) -> String:
	var factors: Array = soil_doc["fertility_factor_bp_by_fertility"]
	if factors.size() != 101:
		return "soil fertility_factor_bp_by_fertility 必须恰 101 项"
	for f in range(101):
		if int(factors[f]) != 3000 + 70 * f:
			return "soil fertility_factor_bp_by_fertility[%d] 必须为 %d" % [f, 3000 + 70 * f]
	var bands: Array = soil_doc["fallow_recovery_bands"]
	if bands.size() != 4:
		return "soil fallow_recovery_bands 必须恰 4 带"
	var expected_bounds: Array = [[0, 29, 3], [30, 59, 2], [60, 79, 1], [80, 100, 0]]
	for i in range(4):
		var band: Dictionary = bands[i]
		if not _has_exact_keys(band, ["min_fertility", "max_fertility", "points_per_month"]):
			return "soil fallow_recovery_bands[%d] 字段不完整" % i
		var exp: Array = expected_bounds[i]
		if int(band["min_fertility"]) != int(exp[0]) or int(band["max_fertility"]) != int(exp[1]) or int(band["points_per_month"]) != int(exp[2]):
			return "soil fallow_recovery_bands[%d] 必须为 %d..%d→%d" % [i, int(exp[0]), int(exp[1]), int(exp[2])]
	return ""


static func _validate_initial_plot_common(plot: Dictionary, rid: String) -> String:
	if not _has_exact_keys(plot, PLOT_KEYS):
		return "initial plot %s 字段必须恰为 14 键" % plot.get("id", "?")
	if str(plot["region_id"]) != rid:
		return "initial plot %s.region_id 必须等于 %s" % [str(plot["id"]), rid]
	if int(plot["area_mu"]) < 1:
		return "initial plot %s.area_mu 必须 ≥ 1" % str(plot["id"])
	var kind: String = str(plot["kind"])
	var cultivable: bool = bool(plot["cultivable"])
	if cultivable:
		if not Agronomy.CULTIVABLE_KINDS.has(kind):
			return "initial plot %s cultivable=true 但 kind 非 dryland/paddy" % str(plot["id"])
	else:
		if not Agronomy.NON_CULTIVABLE_KINDS.has(kind):
			return "initial plot %s cultivable=false 但 kind 非非耕地地类" % str(plot["id"])
	var last: String = str(plot["last_crop_id"])
	var streak: int = int(plot["same_crop_streak"])
	if last != "" and not Agronomy.CROP_IDS.has(last):
		return "initial plot %s last_crop_id 非六作物或空" % str(plot["id"])
	if streak < 0 or streak > MAX_FACT_VALUE:
		return "initial plot %s same_crop_streak 非法" % str(plot["id"])
	if last == "" and streak != 0:
		return "initial plot %s last_crop_id 为空时 streak 必须 0" % str(plot["id"])
	if int(plot["fertility"]) < 0 or int(plot["fertility"]) > 100:
		return "initial plot %s fertility 超出 0..100" % str(plot["id"])
	return ""


static func _validate_initial_lands_cross(initial_doc: Dictionary, region_doc: Dictionary, crop_doc: Dictionary) -> String:
	var regions_by_id: Dictionary = {}
	for reg in region_doc["regions"]:
		regions_by_id[str(reg["id"])] = reg
	var crops_by_id: Dictionary = {}
	for crop in crop_doc["crops"]:
		crops_by_id[str(crop["id"])] = crop
	var initial_abs: int = Agronomy.abs_day(-770, 1, 1)
	var entries: Array = initial_doc["regions"]
	if entries.size() != 8:
		return "initial_lands.regions 必须恰 8 地区"
	var seen_regions: Dictionary = {}
	var seen_plots: Dictionary = {}
	for entry in entries:
		if not _has_exact_keys(entry, ["region_id", "plots", "seed_store", "byproducts"]):
			return "initial_lands region 条目字段非法"
		var rid: String = str(entry["region_id"])
		if not regions_by_id.has(rid) or seen_regions.has(rid):
			return "initial_lands region_id 未知或重复：%s" % rid
		seen_regions[rid] = true
		var reg_doc: Dictionary = regions_by_id[rid]
		if not (reg_doc["plot_ids"] as Array).is_empty() or not (reg_doc["pasture_ids"] as Array).is_empty():
			return "v2 下 regions.%s.plot_ids/pasture_ids 必须为空（由 initial_lands 提供）" % rid
		var plots: Array = entry["plots"]
		if plots.size() != 3:
			return "initial_lands %s 必须恰 3 块地" % rid
		var expected_ids: Array = [rid + "_p01", rid + "_p02", rid + "_p03"]
		var cultivable_count: int = 0
		for pi in range(3):
			var plot: Dictionary = plots[pi]
			var cid: String = str(plot["id"])
			if cid != str(expected_ids[pi]) or seen_plots.has(cid):
				return "initial_lands %s plots 必须按 p01/p02/p03 排序且全局唯一" % rid
			seen_plots[cid] = true
			var err: String = _validate_initial_plot_common(plot, rid)
			if err != "":
				return err
			var cultivable: bool = bool(plot["cultivable"])
			var kind: String = str(plot["kind"])
			var status: String = str(plot["status"])
			var crop_id: String = str(plot["crop_id"])
			var sown_abs: int = int(plot["sown_abs_day"])
			var exp_abs: int = int(plot["expected_harvest_abs_day"])
			var sown_area: int = int(plot["sown_area_mu"])
			var fallow_since: int = int(plot["fallow_since_abs_day"])
			if not cultivable:
				if status != "idle" or crop_id != "" or sown_abs != -1 or exp_abs != -1 or sown_area != 0 or fallow_since != -1 or str(plot["last_crop_id"]) != "" or int(plot["same_crop_streak"]) != 0 or int(plot["fertility"]) != 0:
					return "initial_lands non-cultivable plot %s 必须全空/fertility=0" % cid
				continue
			cultivable_count += 1
			match status:
				"idle":
					if crop_id != "" or sown_abs != -1 or exp_abs != -1 or sown_area != 0 or fallow_since != -1:
						return "initial_lands idle plot %s 田间字段必须为空/-1/0" % cid
				"fallow":
					if crop_id != "" or sown_abs != -1 or exp_abs != -1 or sown_area != 0:
						return "initial_lands fallow plot %s 不得带在生作物" % cid
					if not Agronomy.is_valid_abs(fallow_since) or fallow_since > initial_abs:
						return "initial_lands fallow plot %s fallow_since 必须合法且不晚于开局日" % cid
				"growing":
					if not crops_by_id.has(crop_id):
						return "initial_lands growing plot %s crop_id 未知" % cid
					var crop: Dictionary = crops_by_id[crop_id]
					if not (crop["kind_allowed"] as Array).has(kind):
						return "initial_lands growing plot %s 作物不容于地类" % cid
					if int(crop["suitability_by_region_bp"][rid]) <= 0:
						return "initial_lands growing plot %s 所在地区不适宜该作物" % cid
					if not Agronomy.is_valid_abs(sown_abs) or sown_abs > initial_abs:
						return "initial_lands growing plot %s sown_abs_day 非法或晚于开局" % cid
					if not Agronomy.is_planting_abs_allowed(crop, sown_abs):
						return "initial_lands growing plot %s 播种日不在窗口" % cid
					if exp_abs != sown_abs + int(crop["grow_days"]):
						return "initial_lands growing plot %s expected_harvest_abs_day 不吻合" % cid
					if sown_area < 1 or sown_area > int(plot["area_mu"]):
						return "initial_lands growing plot %s sown_area_mu 越界" % cid
					if fallow_since != -1:
						return "initial_lands growing plot %s fallow_since 必须 -1" % cid
				_:
					return "initial_lands cultivable plot %s status 非法" % cid
		if cultivable_count != 2:
			return "initial_lands %s 可耕地必须恰 2 块" % rid
		var seeds: Dictionary = entry["seed_store"]
		if not _has_exact_keys(seeds, Agronomy.SEED_KEYS):
			return "initial_lands %s.seed_store 必须恰六作物键" % rid
		var expected_seed: Dictionary = Agronomy.initial_seed_expected(str(reg_doc["nation_id"]), rid, crop_doc)
		for key in Agronomy.SEED_KEYS:
			if int(seeds[key]) < 0 or int(seeds[key]) != int(expected_seed[key]):
				return "initial_lands %s.seed_store.%s 必须为表定初始库存 %d" % [rid, str(key), int(expected_seed[key])]
		if not _has_exact_keys(entry["byproducts"], ["fiber_units"]) or int(entry["byproducts"]["fiber_units"]) != 0:
			return "initial_lands %s.byproducts 必须为 {fiber_units:0}" % rid
	for rid in Agronomy.REGION_IDS:
		if not seen_regions.has(rid):
			return "initial_lands 缺少地区：%s" % rid
	return ""


## W3-02 五表入口：旧 validate_tables 原样只认两表；这里先复用旧两表全部校验，再校验三新表并规范排序。
static func validate_tables_v2(raw_tables: Variant) -> Dictionary:
	if typeof(raw_tables) != TYPE_DICTIONARY:
		return _fail("w3_tables_v2 必须是字典")
	var raw: Dictionary = raw_tables as Dictionary
	if not _has_exact_keys(raw, V2_TABLE_KEYS):
		return _fail("w3_tables_v2 顶层必须且只能包含 %s" % str(V2_TABLE_KEYS))
	var v1_res: Dictionary = validate_tables({"population_params": raw["population_params"], "regions": raw["regions"]})
	if not bool(v1_res.get("ok", false)):
		return _fail("v1 两表校验失败：%s" % str(v1_res.get("error", "")))
	var new_normalized: Variant = _normalize_integral({"crops": raw["crops"], "soil_params": raw["soil_params"], "initial_lands": raw["initial_lands"]})
	if typeof(new_normalized) != TYPE_DICTIONARY:
		return _fail("新增三表规范化失败")
	var new_docs: Dictionary = new_normalized as Dictionary
	var crop_doc: Dictionary = new_docs["crops"]
	var soil_doc: Dictionary = new_docs["soil_params"]
	var initial_doc: Dictionary = new_docs["initial_lands"]
	var err: String = _schema_validate(crop_doc, CROPS_SCHEMA_PATH)
	if err != "":
		return _fail(err)
	err = _schema_validate(soil_doc, SOIL_SCHEMA_PATH)
	if err != "":
		return _fail(err)
	err = _schema_validate(initial_doc, INITIAL_LANDS_SCHEMA_PATH)
	if err != "":
		return _fail(err)
	err = _validate_crop_cross(crop_doc)
	if err != "":
		return _fail(err)
	err = _validate_soil_cross(soil_doc)
	if err != "":
		return _fail(err)
	err = _validate_initial_lands_cross(initial_doc, v1_res["tables"]["regions"], crop_doc)
	if err != "":
		return _fail(err)
	(crop_doc["crops"] as Array).sort_custom(_crop_less)
	(initial_doc["regions"] as Array).sort_custom(_initial_region_less)
	for entry in initial_doc["regions"]:
		(entry["plots"] as Array).sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return str(a["id"]) < str(b["id"]))
	var tables: Dictionary = {
		"population_params": v1_res["tables"]["population_params"],
		"regions": v1_res["tables"]["regions"],
		"crops": crop_doc,
		"soil_params": soil_doc,
		"initial_lands": initial_doc,
	}
	return {"ok": true, "error": "", "tables": tables, "table_hash": hash_tables_v2(tables)}
