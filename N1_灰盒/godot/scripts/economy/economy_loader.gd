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

# ============================================================ W3-03 v3 (nine tables)
const V3_NEW_KEYS := ["weather_params", "operation_params", "disaster_params", "warm_winter_params"]
const V3_TABLE_KEYS := ["population_params", "regions", "crops", "soil_params", "initial_lands", "weather_params", "operation_params", "disaster_params", "warm_winter_params"]
const WEATHER_PATH := "res://data/w3/w3_weather_params.json"
const OPERATION_PATH := "res://data/w3/w3_operation_params.json"
const DISASTER_PATH := "res://data/w3/w3_disaster_params.json"
const WARM_WINTER_PATH := "res://data/w3/w3_warm_winter_params.json"
const WEATHER_SCHEMA_PATH := "res://data/schema/w3_weather_params.schema.json"
const OPERATION_SCHEMA_PATH := "res://data/schema/w3_operation_params.schema.json"
const DISASTER_SCHEMA_PATH := "res://data/schema/w3_disaster_params.schema.json"
const WARM_WINTER_SCHEMA_PATH := "res://data/schema/w3_warm_winter_params.schema.json"

static func hash_tables_v3(tables: Dictionary) -> String:
	var payload: Dictionary = {}
	for key in V3_TABLE_KEYS:
		payload[key] = tables.get(key, {})
	return _sha256(canonical_text(payload))

static func load_tables_v3() -> Dictionary:
	var paths: Dictionary = {"population_params": PARAMS_PATH, "regions": REGIONS_PATH, "crops": CROPS_PATH, "soil_params": SOIL_PATH, "initial_lands": INITIAL_LANDS_PATH, "weather_params": WEATHER_PATH, "operation_params": OPERATION_PATH, "disaster_params": DISASTER_PATH, "warm_winter_params": WARM_WINTER_PATH}
	var docs: Dictionary = {}
	for key in V3_TABLE_KEYS:
		var rr: Dictionary = _read_json(str(paths[key]))
		if not bool(rr.get("ok", false)):
			return _fail("%s 表不可读：%s" % [key, str(rr.get("error", ""))])
		docs[key] = rr["value"]
	return validate_tables_v3(docs)

static func _int_array_of(value: Variant, size: int, lo: int, hi: int) -> bool:
	if typeof(value) != TYPE_ARRAY or (value as Array).size() != size:
		return false
	for v in value:
		if not ValueUtils.is_integral(v) or int(v) < lo or int(v) > hi:
			return false
	return true

static func _crop_map_ok(map: Variant, crops: Array, lo: int, hi: int, size: int) -> String:
	if typeof(map) != TYPE_DICTIONARY or (map as Dictionary).size() != crops.size():
		return "作物映射键数不符"
	for cid in crops:
		if not (map as Dictionary).has(str(cid)) or not _int_array_of((map as Dictionary)[str(cid)], size, lo, hi):
			return "作物映射 %s 缺失或数值越界" % str(cid)
	return ""

static func _crop_scalar_map_ok(map: Variant, crops: Array, lo: int, hi: int) -> String:
	if typeof(map) != TYPE_DICTIONARY or (map as Dictionary).size() != crops.size():
		return "作物映射键数不符"
	for cid in crops:
		if not (map as Dictionary).has(str(cid)):
			return "作物映射 %s 缺失" % str(cid)
		var v: Variant = (map as Dictionary)[str(cid)]
		if typeof(v) == TYPE_BOOL or typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_STRING or not ValueUtils.is_integral(v) or int(v) < lo or int(v) > hi:
			return "作物映射 %s 数值非法" % str(cid)
	return ""

static func _region_map_ok(map: Variant, rids: Array, size: int, lo: int, hi: int) -> String:
	if typeof(map) != TYPE_DICTIONARY or (map as Dictionary).size() != rids.size():
		return "地区映射键数不符"
	for rid in rids:
		if not (map as Dictionary).has(str(rid)) or not _int_array_of((map as Dictionary)[str(rid)], size, lo, hi):
			return "地区映射 %s 缺失或数值越界" % str(rid)
	return ""

static func _region_scalar_map_ok(map: Variant, rids: Array, lo: int, hi: int) -> String:
	if typeof(map) != TYPE_DICTIONARY or (map as Dictionary).size() != rids.size():
		return "地区映射键数不符"
	for rid in rids:
		if not (map as Dictionary).has(str(rid)):
			return "地区映射 %s 缺失" % str(rid)
		var v: Variant = (map as Dictionary)[str(rid)]
		if typeof(v) == TYPE_BOOL or typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_STRING or not ValueUtils.is_integral(v) or int(v) < lo or int(v) > hi:
			return "地区映射 %s 数值非法" % str(rid)
	return ""

static func _validate_weather_cross(w: Dictionary, rids: Array, crops: Array) -> String:
	if not _same_string_array(w["region_ids"], rids):
		return "weather.region_ids 与主地区表不一致"
	var levels: Array = w["rain_levels"]
	var expect_ids: Array = ["severe_drought", "drought", "normal", "wet", "flood"]
	var prev_rain_bp: int = 0
	for i in range(5):
		var lv: Dictionary = levels[i]
		if str(lv["id"]) != str(expect_ids[i]) or not ValueUtils.is_integral(lv["rank"]) or int(lv["rank"]) != i - 2 or not ValueUtils.is_integral(lv["rain_bp"]) or int(lv["rain_bp"]) < 1 or int(lv["rain_bp"]) > 50000:
			return "weather.rain_levels[%d] 非法" % i
		if int(lv["rain_bp"]) <= prev_rain_bp:
			return "weather.rain_levels[%d].rain_bp 必须随档位严格递增" % i
		prev_rain_bp = int(lv["rain_bp"])
	if not _int_array_of(w["season_by_month"], 12, 0, 3):
		return "weather.season_by_month 非法"
	var err: String = _region_map_ok(w["rain_base_points_by_region"], rids, 12, 0, 1000)
	if err != "":
		return "weather.rain_base_points_by_region " + err
	err = _region_map_ok(w["evapotranspiration_points_by_region"], rids, 12, 0, 500)
	if err != "":
		return "weather.evapotranspiration_points_by_region " + err
	for map_key in ["irrigation_points_by_region", "reserved_drainage_points_by_region"]:
		err = _region_map_ok(w[map_key], rids, 12, 0, 0)
		if err != "":
			return "weather.%s 为 W3-07 预留，当前必须全 0：%s" % [map_key, err]
	var probs: Dictionary = w["rain_probabilities_bp_by_region_season"]
	if probs.size() != rids.size():
		return "weather 概率地区键数不符"
	for rid in rids:
		var rows: Variant = probs.get(str(rid), null)
		if typeof(rows) != TYPE_ARRAY or (rows as Array).size() != 4:
			return "weather 概率 %s 必须为四季×五级" % str(rid)
		for s in range(4):
			if not _int_array_of(rows[s], 5, 0, 10000):
				return "weather 概率 %s 季 %d 非法" % [str(rid), s]
			var total: int = 0
			for p in rows[s]:
				total += int(p)
			if total != 10000:
				return "weather 概率 %s 季 %d 合计 %d≠10000" % [str(rid), s, total]
	var kinds: Dictionary = w["initial_moisture_points_by_kind"]
	if not _has_exact_keys(kinds, ["dryland", "paddy"]) or not ValueUtils.is_integral(kinds["dryland"]) or not ValueUtils.is_integral(kinds["paddy"]) or int(kinds["dryland"]) < 0 or int(kinds["dryland"]) > 100 or int(kinds["paddy"]) < 0 or int(kinds["paddy"]) > 100:
		return "weather.initial_moisture_points_by_kind 非法"
	for pair in [["stage_crop_need_points", 0, 100], ["optimal_moisture_points", 0, 100], ["stage_sensitivity_bp_per_point", 1, 500]]:
		err = _crop_map_ok(w[str(pair[0])], crops, int(pair[1]), int(pair[2]), 5)
		if err != "":
			return "weather.%s %s" % [str(pair[0]), err]
	if not ValueUtils.is_integral(w["min_water_bp"]) or int(w["min_water_bp"]) < 0 or int(w["min_water_bp"]) > 10000:
		return "weather.min_water_bp 非法"
	return ""

static func _validate_operation_cross(o: Dictionary, rids: Array, crops: Array, crop_docs: Array) -> String:
	if not _same_string_array(o["region_ids"], rids):
		return "operation.region_ids 与主地区表不一致"
	if not ValueUtils.is_integral(o["plough_valid_days"]) or int(o["plough_valid_days"]) < 1 or int(o["plough_valid_days"]) > 360:
		return "operation.plough_valid_days 非法"
	var am: Dictionary = o["initial_amendments"]
	if am.size() != rids.size():
		return "operation.initial_amendments 键数不符"
	for rid in rids:
		var row: Variant = am.get(str(rid), null)
		if typeof(row) != TYPE_DICTIONARY or not _has_exact_keys(row, ["manure_units", "lime_units"]) or not ValueUtils.is_integral(row["manure_units"]) or not ValueUtils.is_integral(row["lime_units"]) or int(row["manure_units"]) < 0 or int(row["manure_units"]) > MAX_FACT_VALUE or int(row["lime_units"]) < 0 or int(row["lime_units"]) > MAX_FACT_VALUE:
			return "operation.initial_amendments.%s 非法" % str(rid)
	var at: Dictionary = o["amendment_types"]
	if not _has_exact_keys(at, ["manure", "lime"]):
		return "operation.amendment_types 必须恰为 manure/lime"
	for kind in ["manure", "lime"]:
		var a: Dictionary = at[kind]
		if not _has_exact_keys(a, ["fertility_gain_points", "units_per_mu", "max_applications_per_crop"]):
			return "operation.amendment_types.%s 字段不符" % kind
		for k in ["fertility_gain_points", "units_per_mu", "max_applications_per_crop"]:
			if not ValueUtils.is_integral(a[k]) or int(a[k]) < 1 or int(a[k]) > 100:
				return "operation.amendment_types.%s.%s 非法" % [kind, k]
	var ops: Dictionary = o["operations_by_crop"]
	if ops.size() != crops.size():
		return "operation.operations_by_crop 键数不符"
	var allowed: Dictionary = {"plough": ["use", "priority", "days_per_mu_bp"], "hoe_weed": ["use", "priority", "days_per_mu_bp", "start_day", "end_day"], "fertilize_apply": ["use", "priority", "days_per_mu_bp", "start_day", "end_day"], "protect_pest": ["use", "priority", "days_per_mu_bp", "start_day", "end_day", "effect_days"], "protect_frost": ["use", "priority", "days_per_mu_bp", "start_day", "end_day", "effect_days"], "harvest": ["use", "priority", "days_per_mu_bp"]}
	for cid in crops:
		var row2: Variant = ops.get(str(cid), null)
		if typeof(row2) != TYPE_DICTIONARY or not _has_exact_keys(row2, allowed.keys()):
			return "operation.operations_by_crop.%s 必须含六操作" % str(cid)
		var grow: int = 0
		for c in crops:
			if str(c) == str(cid):
				for cdoc in crop_docs:
					if str(cdoc["id"]) == str(cid):
						grow = int(cdoc["grow_days"])
		for op_name in allowed.keys():
			var op: Dictionary = row2[op_name]
			if not _has_exact_keys(op, allowed[op_name]):
				return "operation.%s.%s 字段不符" % [str(cid), op_name]
			var exp_use: String = "farm_fertility" if op_name == "fertilize_apply" else "farm_core"
			var exp_prio: int = 4 if op_name == "fertilize_apply" else (1 if op_name == "harvest" else 3)
			if str(op["use"]) != exp_use or not ValueUtils.is_integral(op["priority"]) or int(op["priority"]) != exp_prio:
				return "operation.%s.%s 的全周唯一 use/priority 非法" % [str(cid), op_name]
			if not ValueUtils.is_integral(op["days_per_mu_bp"]) or int(op["days_per_mu_bp"]) < 1 or int(op["days_per_mu_bp"]) > 100000:
				return "operation.%s.%s 工日系数非法" % [str(cid), op_name]
			if op_name in ["hoe_weed", "fertilize_apply"]:
				if not ValueUtils.is_integral(op["start_day"]) or not ValueUtils.is_integral(op["end_day"]) or int(op["start_day"]) < 0 or int(op["end_day"]) < int(op["start_day"]) or int(op["end_day"]) >= grow:
					return "operation.%s.%s 农时窗口越界" % [str(cid), op_name]
			if op_name in ["protect_pest", "protect_frost"]:
				if not ValueUtils.is_integral(op["start_day"]) or not ValueUtils.is_integral(op["end_day"]) or int(op["start_day"]) != 0 or int(op["end_day"]) != grow - 1 or not ValueUtils.is_integral(op["effect_days"]) or int(op["effect_days"]) < 1 or int(op["effect_days"]) > 360:
					return "operation.%s.%s 防护窗/时效非法" % [str(cid), op_name]
	var err: String = _crop_scalar_map_ok(o["harvest_shortfall_loss_bp_by_crop"], crops, 0, 10000)
	if err != "":
		return "operation.harvest_shortfall_loss_bp_by_crop " + err
	var m: Dictionary = o["management"]
	var mk: Array = ["base_bp", "late_sow_penalty_bp_per_day", "late_sow_cap_bp", "missed_timely_plough_penalty_bp", "missed_hoe_weed_penalty_bp", "base_harvest_loss_bp_by_crop", "late_harvest_loss_bp_per_day_by_crop", "late_harvest_cap_bp", "max_harvest_loss_bp"]
	if not _has_exact_keys(m, mk):
		return "operation.management 字段不符"
	for k in ["base_bp", "late_sow_penalty_bp_per_day", "late_sow_cap_bp", "missed_timely_plough_penalty_bp", "missed_hoe_weed_penalty_bp", "late_harvest_cap_bp", "max_harvest_loss_bp"]:
		if not ValueUtils.is_integral(m[k]) or int(m[k]) < 0 or int(m[k]) > 10000:
			return "operation.management.%s 非法" % k
	if int(m["base_bp"]) != 10000:
		return "operation.management.base_bp 必须为 10000"
	if int(m["late_sow_cap_bp"]) > int(m["base_bp"]) or int(m["missed_timely_plough_penalty_bp"]) + int(m["missed_hoe_weed_penalty_bp"]) > int(m["base_bp"]) or int(m["late_sow_cap_bp"]) + int(m["missed_timely_plough_penalty_bp"]) + int(m["missed_hoe_weed_penalty_bp"]) > int(m["base_bp"]):
		return "operation.management 罚分可超过 base_bp（会静默夹取，禁止）"
	for pair in [["base_harvest_loss_bp_by_crop", 0, 10000], ["late_harvest_loss_bp_per_day_by_crop", 0, 10000]]:
		err = _crop_scalar_map_ok(m[str(pair[0])], crops, int(pair[1]), int(pair[2]))
		if err != "":
			return "operation.management.%s %s" % [str(pair[0]), err]
	return ""

static func _validate_disaster_cross(d: Dictionary, rids: Array, crops: Array) -> String:
	if not _same_string_array(d["region_ids"], rids):
		return "disaster.region_ids 与主地区表不一致"
	for typ in ["drought", "waterlog"]:
		var t: Dictionary = d[typ]
		if not _has_exact_keys(t, ["moisture_max_points" if typ == "drought" else "moisture_min_points", "min_consecutive_months", "loss_bp_by_crop", "stage_factor_bp"]):
			return "disaster.%s 字段不符" % typ
		var mk: String = "moisture_max_points" if typ == "drought" else "moisture_min_points"
		if not ValueUtils.is_integral(t[mk]) or int(t[mk]) < 0 or int(t[mk]) > 100 or not ValueUtils.is_integral(t["min_consecutive_months"]) or int(t["min_consecutive_months"]) < 1 or int(t["min_consecutive_months"]) > 12 or not _int_array_of(t["stage_factor_bp"], 5, 0, 20000):
			return "disaster.%s 阈值/阶段因子非法" % typ
		var err: String = _crop_scalar_map_ok(t["loss_bp_by_crop"], crops, 0, 10000)
		if err != "":
			return "disaster.%s.loss_bp_by_crop %s" % [typ, err]
	var p: Dictionary = d["pest"]
	if not _has_exact_keys(p, ["base_trigger_bp_by_region", "vulnerable_months_by_crop", "moisture_dry_below_points", "moisture_wet_above_points", "dry_factor_bp", "moderate_factor_bp", "wet_factor_bp", "loss_bp_by_crop", "stage_factor_bp", "protection_remain_bp"]):
		return "disaster.pest 字段不符"
	var err2: String = _region_scalar_map_ok(p["base_trigger_bp_by_region"], rids, 0, 10000)
	if err2 != "":
		return "disaster.pest.base_trigger_bp_by_region " + err2
	if not ValueUtils.is_integral(p["moisture_dry_below_points"]) or not ValueUtils.is_integral(p["moisture_wet_above_points"]) or int(p["moisture_dry_below_points"]) < 0 or int(p["moisture_wet_above_points"]) > 100 or int(p["moisture_dry_below_points"]) >= int(p["moisture_wet_above_points"]):
		return "disaster.pest 湿度区间非法"
	for k in ["dry_factor_bp", "moderate_factor_bp", "wet_factor_bp"]:
		if not ValueUtils.is_integral(p[k]) or int(p[k]) < 0 or int(p[k]) > 30000:
			return "disaster.pest.%s 非法" % k
	if not _int_array_of(p["stage_factor_bp"], 5, 0, 20000) or not ValueUtils.is_integral(p["protection_remain_bp"]) or int(p["protection_remain_bp"]) < 0 or int(p["protection_remain_bp"]) > 10000:
		return "disaster.pest 阶段/防护因子非法"
	err2 = _crop_scalar_map_ok(p["loss_bp_by_crop"], crops, 0, 10000)
	if err2 != "":
		return "disaster.pest.loss_bp_by_crop " + err2
	var months: Dictionary = p["vulnerable_months_by_crop"]
	if months.size() != crops.size():
		return "disaster.pest.vulnerable_months_by_crop 键数不符"
	for cid in crops:
		var arr: Variant = months.get(str(cid), null)
		if typeof(arr) != TYPE_ARRAY or (arr as Array).is_empty():
			return "disaster.pest.vulnerable_months_by_crop.%s 必须非空" % str(cid)
		for mv in arr:
			if not ValueUtils.is_integral(mv) or int(mv) < 1 or int(mv) > 12:
				return "disaster.pest 月份非法"
	var f: Dictionary = d["frost"]
	if not _has_exact_keys(f, ["base_probability_bp_by_region", "draw_months", "month_factor_bp", "vulnerable_months_by_crop", "loss_bp_by_crop", "stage_factor_bp", "protection_remain_bp"]):
		return "disaster.frost 字段不符"
	err2 = _region_scalar_map_ok(f["base_probability_bp_by_region"], rids, 0, 10000)
	if err2 != "":
		return "disaster.frost.base_probability_bp_by_region " + err2
	if typeof(f["draw_months"]) != TYPE_ARRAY or (f["draw_months"] as Array).is_empty():
		return "disaster.frost.draw_months 必须非空"
	for mv2 in f["draw_months"]:
		if not ValueUtils.is_integral(mv2) or int(mv2) < 1 or int(mv2) > 12:
			return "disaster.frost.draw_months 含非法月"
	if not _int_array_of(f["month_factor_bp"], 12, 0, 20000) or not _int_array_of(f["stage_factor_bp"], 5, 0, 20000) or not ValueUtils.is_integral(f["protection_remain_bp"]) or int(f["protection_remain_bp"]) < 0 or int(f["protection_remain_bp"]) > 10000:
		return "disaster.frost 因子非法"
	err2 = _crop_scalar_map_ok(f["loss_bp_by_crop"], crops, 0, 10000)
	if err2 != "":
		return "disaster.frost.loss_bp_by_crop " + err2
	var fm: Dictionary = f["vulnerable_months_by_crop"]
	if fm.size() != crops.size():
		return "disaster.frost.vulnerable_months_by_crop 键数不符"
	for cid in crops:
		var arr2: Variant = fm.get(str(cid), null)
		if typeof(arr2) != TYPE_ARRAY or (arr2 as Array).is_empty():
			return "disaster.frost.vulnerable_months_by_crop.%s 必须非空" % str(cid)
		for mv3 in arr2:
			if not ValueUtils.is_integral(mv3) or int(mv3) < 1 or int(mv3) > 12 or not (f["draw_months"] as Array).has(int(mv3)):
				return "disaster.frost 易感月不在抽霜月/非法"
	var b: Dictionary = d["reserved_w3_07_buffers"]
	if not _has_exact_keys(b, ["drought_buffer_bp_by_region", "waterlog_drain_bp_by_region", "dyke_protection_bp_by_region"]):
		return "disaster.reserved_w3_07_buffers 字段不符"
	for bk in b.keys():
		err2 = _region_scalar_map_ok(b[bk], rids, 0, 0)
		if err2 != "":
			return "disaster reserved_w3_07_buffers.%s 为 W3-07 预留，当前必须全 0：%s" % [str(bk), err2]
	return ""

static func validate_tables_v3(raw_tables: Variant) -> Dictionary:
	if typeof(raw_tables) != TYPE_DICTIONARY:
		return _fail("w3_tables_v3 必须是字典")
	var raw: Dictionary = raw_tables as Dictionary
	if not _has_exact_keys(raw, V3_TABLE_KEYS):
		return _fail("w3_tables_v3 顶层必须且只能包含 %s" % str(V3_TABLE_KEYS))
	var v2raw: Dictionary = {}
	for key in V2_TABLE_KEYS:
		v2raw[key] = raw[key]
	var v2res: Dictionary = validate_tables_v2(v2raw)
	if not bool(v2res.get("ok", false)):
		return _fail("v2 五表校验失败：%s" % str(v2res.get("error", "")))
	var norm: Variant = _normalize_integral({"weather_params": raw["weather_params"], "operation_params": raw["operation_params"], "disaster_params": raw["disaster_params"], "warm_winter_params": raw["warm_winter_params"]})
	if typeof(norm) != TYPE_DICTIONARY:
		return _fail("v3 新表规范化失败")
	var nd: Dictionary = norm as Dictionary
	var wd: Dictionary = nd["weather_params"]
	var od: Dictionary = nd["operation_params"]
	var dd: Dictionary = nd["disaster_params"]
	var ww: Dictionary = nd["warm_winter_params"]
	for triple in [[wd, WEATHER_SCHEMA_PATH], [od, OPERATION_SCHEMA_PATH], [dd, DISASTER_SCHEMA_PATH], [ww, WARM_WINTER_SCHEMA_PATH]]:
		var err: String = _schema_validate(triple[0], str(triple[1]))
		if err != "":
			return _fail(err)
	var v2t: Dictionary = v2res["tables"]
	var rids: Array = []
	for rdoc in v2t["regions"]["regions"]:
		rids.append(str(rdoc["id"]))
	rids.sort()
	# 地区顺序统一规范化为字典序升序：表内排列不影响哈希、天气抽取或地块处理顺序。
	for v3doc in [wd, od, dd, ww]:
		v3doc["region_ids"] = rids.duplicate()
	var crop_docs: Array = v2t["crops"]["crops"]
	var crops: Array = []
	for cdoc in crop_docs:
		crops.append(str(cdoc["id"]))
	crops.sort()
	var e1: String = _validate_weather_cross(wd, rids, crops)
	if e1 != "":
		return _fail(e1)
	var e2: String = _validate_operation_cross(od, rids, crops, crop_docs)
	if e2 != "":
		return _fail(e2)
	var e3: String = _validate_disaster_cross(dd, rids, crops)
	if e3 != "":
		return _fail(e3)
	var e4: String = _validate_warm_winter_cross(ww, rids)
	if e4 != "":
		return _fail(e4)
	var tables: Dictionary = v2t.duplicate(true)
	tables["weather_params"] = wd
	tables["operation_params"] = od
	tables["disaster_params"] = dd
	tables["warm_winter_params"] = ww
	return {"ok": true, "error": "", "tables": tables, "table_hash": hash_tables_v3(tables)}

static func _validate_warm_winter_cross(w: Dictionary, rids: Array) -> String:
	if not _same_string_array(w["region_ids"], rids):
		return "warm_winter.region_ids 与主地区表不一致"
	for mk in ["winter_months", "pest_carry_months"]:
		if not _int_array_of(w[mk], (w[mk] as Array).size() if typeof(w[mk]) == TYPE_ARRAY else -1, 1, 12):
			return "warm_winter.%s 必须为非空整数月份数组" % mk
		var seen: Dictionary = {}
		for mv in w[mk]:
			if seen.has(int(mv)):
				return "warm_winter.%s 月份重复" % mk
			seen[int(mv)] = true
		if (w[mk] as Array).is_empty():
			return "warm_winter.%s 不得为空" % mk
	for pair in [["warm_winter_roll_min", 0, 9999], ["frost_probability_factor_bp", 0, 10000]]:
		if not ValueUtils.is_integral(w[str(pair[0])]) or int(w[str(pair[0])]) < int(pair[1]) or int(w[str(pair[0])]) > int(pair[2]):
			return "warm_winter.%s 非法" % str(pair[0])
	if not ValueUtils.is_integral(w["pest_trigger_factor_bp"]) or int(w["pest_trigger_factor_bp"]) < 10000 or int(w["pest_trigger_factor_bp"]) > 20000:
		return "warm_winter.pest_trigger_factor_bp 必须在 10000..20000"
	if not _int_array_of([w["judgment_month"]], 1, 1, 12) or not (w["winter_months"] as Array).has(int(w["judgment_month"])):
		return "warm_winter.judgment_month 必须在冬季月份内"
	for dm in w["winter_months"]:
		if (w["pest_carry_months"] as Array).has(int(dm)):
			return "warm_winter.winter_months 与 pest_carry_months 不得重叠"
	return ""

const GRANARY_PATH := "res://data/w3/w3_granary_params.json"
const INITIAL_GRANARIES_PATH := "res://data/w3/w3_initial_granaries.json"
const GRANARY_SCHEMA_PATH := "res://data/schema/w3_granary_params.schema.json"
const INITIAL_GRANARIES_SCHEMA_PATH := "res://data/schema/w3_initial_granaries.schema.json"
const GRANARY_ACCOUNTS := ["general", "seed", "relief", "military"]
const V4_TABLE_KEYS := ["population_params", "regions", "crops", "soil_params", "initial_lands", "weather_params", "operation_params", "disaster_params", "warm_winter_params", "granary_params", "initial_granaries"]

static func hash_tables_v4(tables: Dictionary) -> String:
	var payload: Dictionary = {}
	for key in V4_TABLE_KEYS:
		payload[key] = tables.get(key, {})
	return _sha256(canonical_text(payload))

static func load_tables_v4() -> Dictionary:
	var paths: Dictionary = {"population_params": PARAMS_PATH, "regions": REGIONS_PATH, "crops": CROPS_PATH, "soil_params": SOIL_PATH, "initial_lands": INITIAL_LANDS_PATH, "weather_params": WEATHER_PATH, "operation_params": OPERATION_PATH, "disaster_params": DISASTER_PATH, "warm_winter_params": WARM_WINTER_PATH, "granary_params": GRANARY_PATH, "initial_granaries": INITIAL_GRANARIES_PATH}
	var docs: Dictionary = {}
	for key in V4_TABLE_KEYS:
		var rr: Dictionary = _read_json(str(paths[key]))
		if not bool(rr.get("ok", false)):
			return _fail("%s 表不可读：%s" % [key, str(rr.get("error", ""))])
		docs[key] = rr["value"]
	return validate_tables_v4(docs)

static func validate_tables_v4(raw_tables: Variant) -> Dictionary:
	if typeof(raw_tables) != TYPE_DICTIONARY:
		return _fail("w3_tables_v4 必须是字典")
	var raw: Dictionary = raw_tables as Dictionary
	if not _has_exact_keys(raw, V4_TABLE_KEYS):
		return _fail("w3_tables_v4 顶层必须且只能包含 %s" % str(V4_TABLE_KEYS))
	var v3raw: Dictionary = {}
	for key in V3_TABLE_KEYS:
		v3raw[key] = raw[key]
	var r3: Dictionary = validate_tables_v3(v3raw)
	if not bool(r3.get("ok", false)):
		return _fail("v3 九表校验失败：%s" % str(r3.get("error", "")))
	var norm: Variant = _normalize_integral({"granary_params": raw["granary_params"], "initial_granaries": raw["initial_granaries"]})
	if typeof(norm) != TYPE_DICTIONARY:
		return _fail("v4 新表规范化失败")
	var nd: Dictionary = norm as Dictionary
	var gp: Dictionary = nd["granary_params"]
	var ig: Dictionary = nd["initial_granaries"]
	var err: String = _schema_validate(gp, GRANARY_SCHEMA_PATH)
	if err != "":
		return _fail(err)
	err = _schema_validate(ig, INITIAL_GRANARIES_SCHEMA_PATH)
	if err != "":
		return _fail(err)
	var t3: Dictionary = r3["tables"]
	var crops_arr: Array = []
	for cd in t3["crops"]["crops"]:
		crops_arr.append(str(cd["id"]))
	crops_arr.sort()
	var rids: Array = []
	for rd in t3["regions"]["regions"]:
		rids.append(str(rd["id"]))
	rids.sort()
	if not _is_int_in(gp["relief_refill_bp"], 0, 10000) or not _is_int_in(gp["relief_target_he"], 0, 1000000000) or not _is_int_in(gp["seed_reserve_bp"], 0, 10000) or not _is_int_in(gp["days_per_month"], 30, 30):
		return _fail("granary_params 岁末补粮率/月天数非法")
	if not (crops_arr as Array).has(str(gp["default_stocktake_crop_id"])):
		return _fail("granary_params.default_stocktake_crop_id 非作物")
	var types: Dictionary = gp["granary_types"]
	if types.is_empty() or types.size() > 16:
		return _fail("granary_params.granary_types 必须非空且不超过16型")
	for tn in types.keys():
		if typeof(tn) != TYPE_STRING or str(tn).strip_edges() == "":
			return _fail("仓型名非法")
		var td: Variant = types[tn]
		if typeof(td) != TYPE_DICTIONARY or not _has_exact_keys(td, ["loss_bp_by_month", "rodent_loss_bp", "rodent_months", "aged_after_months", "aged_extra_loss_bp", "misc_loss_max_bp", "misc_loss_event_chance_bp"]):
			return _fail("仓型 %s 字段不符" % str(tn))
		if not _int_array_of(td["loss_bp_by_month"], 12, 0, 10000) or not _is_int_in(td["rodent_loss_bp"], 0, 10000) or not _is_int_in(td["aged_extra_loss_bp"], 0, 10000) or not _is_int_in(td["misc_loss_max_bp"], 1, 9999) or not _is_int_in(td["misc_loss_event_chance_bp"], 0, 10000) or not _is_int_in(td["aged_after_months"], 1, 120):
			return _fail("仓型 %s 损耗参数非法" % str(tn))
		if int(td["misc_loss_event_chance_bp"]) > 0 and int(td["misc_loss_max_bp"]) > int(td["misc_loss_event_chance_bp"]):
			return _fail("仓型 %s misc_loss_max_bp 不得大于事件机会 bp" % str(tn))
		if typeof(td["rodent_months"]) != TYPE_ARRAY or (td["rodent_months"] as Array).is_empty():
			return _fail("仓型 %s 鼠害月份必须非空" % str(tn))
		var seen_m: Dictionary = {}
		for mv in td["rodent_months"]:
			if not _is_int_in(mv, 1, 12) or seen_m.has(int(mv)):
				return _fail("仓型 %s 鼠害月份重复或越界" % str(tn))
			seen_m[int(mv)] = true
		# 自然/偶然合成允许超过10000bp，由月结公式自然封顶并裁减偶然额度，不在表校验阶段静默禁止。
	if not types.has(str(gp["default_granary_type"])):
		return _fail("default_granary_type 未定义")
	var incoming: Dictionary = gp["store_allowed_reasons_by_account"]
	var outgoing: Dictionary = gp["withdraw_allowed_reasons_by_account"]
	if typeof(incoming) != TYPE_DICTIONARY or typeof(outgoing) != TYPE_DICTIONARY or not _has_exact_keys(incoming, GRANARY_ACCOUNTS) or not _has_exact_keys(outgoing, GRANARY_ACCOUNTS):
		return _fail("入/出库白名单必须恰含四账户")
	var ok_in: Dictionary = {"general": ["external_store", "initial", "test_injection"], "seed": ["test_injection"], "relief": ["test_injection"], "military": ["initial", "test_injection"]}
	var ok_out: Dictionary = {"general": ["food", "feed", "engineering"], "seed": ["seeding"], "relief": ["relief_food"], "military": []}
	for acc in GRANARY_ACCOUNTS:
		for pair in [[incoming, ok_in], [outgoing, ok_out]]:
			var rows: Variant = pair[0][acc]
			if typeof(rows) != TYPE_ARRAY:
				return _fail("账户 %s 白名单必须为数组" % acc)
			var seen: Dictionary = {}
			for rr in rows:
				if typeof(rr) != TYPE_STRING or seen.has(str(rr)) or not (pair[1][acc] as Array).has(str(rr)):
					return _fail("账户 %s 含非法/重复 reason：%s" % [acc, str(rr)])
				seen[str(rr)] = true
		if (outgoing[acc] as Array).has("spoilage_loss") or (incoming[acc] as Array).has("spoilage_loss") or (outgoing[acc] as Array).has("seed_reserve") or (outgoing[acc] as Array).has("relief_refill"):
			return _fail("spoilage_loss/预留调拨不得混入 store/withdraw 白名单")
	var ea: Dictionary = gp["earmark_allowed"]
	if typeof(ea) != TYPE_DICTIONARY or not _has_exact_keys(ea, ["seed", "relief"]) or str(ea["seed"]) != "seed_reserve" or str(ea["relief"]) != "relief_refill":
		return _fail("earmark_allowed 只允许 seed→seed_reserve、relief→relief_refill")
	var rows2: Variant = ig["granaries"]
	if typeof(rows2) != TYPE_ARRAY or (rows2 as Array).size() != rids.size():
		return _fail("initial_granaries 必须恰为八地区各一仓")
	var seen_r: Dictionary = {}
	var seen_g: Dictionary = {}
	var seen_id: Dictionary = {}
	for gv in rows2:
		if typeof(gv) != TYPE_DICTIONARY or not _has_exact_keys(gv, ["region_id", "granary_id", "granary_type", "capacity_he", "accounts"]):
			return _fail("initial_granaries 行字段不符")
		var g: Dictionary = gv as Dictionary
		var rid: String = str(g["region_id"])
		if not rids.has(rid) or seen_r.has(rid):
			return _fail("initial_granaries region_id 未知或重复：%s" % rid)
		seen_r[rid] = true
		if typeof(g["granary_id"]) != TYPE_STRING or str(g["granary_id"]).strip_edges() == "" or seen_g.has(str(g["granary_id"])):
			return _fail("granary_id 为空或重复")
		seen_g[str(g["granary_id"])] = true
		if not seen_id.has(rid):
			seen_id[rid] = {"granary_id": str(g["granary_id"]), "capacity_he": int(g["capacity_he"])}
		if typeof(g["granary_type"]) != TYPE_STRING or not types.has(str(g["granary_type"])):
			return _fail("granary_type 未定义：%s" % rid)
		if not _is_int_in(g["capacity_he"], 1, 1000000000):
			return _fail("capacity_he 必须为正整数且不超过10亿：%s" % rid)
		if typeof(g["accounts"]) != TYPE_DICTIONARY or not _has_exact_keys(g["accounts"], ["general", "relief", "military"]):
			return _fail("initial accounts 必须恰含 general/relief/military（seed 只从旧 seed_store 迁移）")
		var total: int = 0
		for acc2 in ["general", "relief", "military"]:
			if not _is_int_in(g["accounts"][acc2], 0, 1000000000):
				return _fail("initial %s.%s 必须为非负整数" % [rid, acc2])
			total += int(g["accounts"][acc2])
		for rd2 in t3["initial_lands"]["regions"]:
			if str(rd2["region_id"]) == rid:
				for cv in rd2["seed_store"].values():
					total += int(cv)
		if total > int(g["capacity_he"]):
			return _fail("初始库存（含迁移种子）超过容量：%s" % rid)
	var tables: Dictionary = t3.duplicate(true)
	tables["granary_params"] = gp
	tables["initial_granaries"] = ig
	return {"ok": true, "error": "", "tables": tables, "table_hash": hash_tables_v4(tables)}

static func _is_int_in(v: Variant, lo: int, hi: int) -> bool:
	return (typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT) and ValueUtils.is_integral(v) and int(v) >= lo and int(v) <= hi


# ============================================================ W3-05/06 v6 新表（仅 v6 读取）
const DIET_PATH := "res://data/w3/w3_diet_params.json"
const LIVESTOCK_PATH := "res://data/w3/w3_livestock_params.json"
const INITIAL_LIVESTOCK_PATH := "res://data/w3/w3_initial_livestock.json"
const HORSE_CAPACITY_PATH := "res://data/w3/w3_horse_pasture_capacity.json"
const DIET_SCHEMA_PATH := "res://data/schema/w3_diet_params.schema.json"
const LIVESTOCK_SCHEMA_PATH := "res://data/schema/w3_livestock_params.schema.json"
const INITIAL_LIVESTOCK_SCHEMA_PATH := "res://data/schema/w3_initial_livestock.schema.json"
const HORSE_CAPACITY_SCHEMA_PATH := "res://data/schema/w3_horse_pasture_capacity.schema.json"
const V6_NEW_TABLE_KEYS := ["diet_params", "livestock_params", "initial_livestock", "horse_pasture_capacity"]
const V6_TABLE_KEYS := ["population_params", "regions", "crops", "soil_params", "initial_lands", "weather_params", "operation_params", "disaster_params", "warm_winter_params", "granary_params", "initial_granaries", "diet_params", "livestock_params", "initial_livestock", "horse_pasture_capacity"]
const V6_ANIMALS := ["pig", "cattle", "chicken", "horse", "dog", "sheep"]
const V6_FIVE_ANIMALS := ["pig", "cattle", "chicken", "dog", "sheep"]

static func hash_tables_v6(tables: Dictionary) -> String:
	var payload: Dictionary = {}
	for key in V6_TABLE_KEYS:
		payload[key] = tables.get(key, {})
	return _sha256(canonical_text(payload))

static func load_tables_v6() -> Dictionary:
	var paths: Dictionary = {"population_params": PARAMS_PATH, "regions": REGIONS_PATH, "crops": CROPS_PATH, "soil_params": SOIL_PATH, "initial_lands": INITIAL_LANDS_PATH, "weather_params": WEATHER_PATH, "operation_params": OPERATION_PATH, "disaster_params": DISASTER_PATH, "warm_winter_params": WARM_WINTER_PATH, "granary_params": GRANARY_PATH, "initial_granaries": INITIAL_GRANARIES_PATH, "diet_params": DIET_PATH, "livestock_params": LIVESTOCK_PATH, "initial_livestock": INITIAL_LIVESTOCK_PATH, "horse_pasture_capacity": HORSE_CAPACITY_PATH}
	var docs: Dictionary = {}
	for key in V6_TABLE_KEYS:
		var rr: Dictionary = _read_json(str(paths[key]))
		if not bool(rr.get("ok", false)):
			return _fail("%s 表不可读：%s" % [key, str(rr.get("error", ""))])
		docs[key] = rr["value"]
	return validate_tables_v6(docs)

static func validate_tables_v6(raw_tables: Variant) -> Dictionary:
	if typeof(raw_tables) != TYPE_DICTIONARY:
		return _fail("w3_tables_v6 必须是字典")
	var raw: Dictionary = raw_tables as Dictionary
	if not _has_exact_keys(raw, V6_TABLE_KEYS):
		return _fail("w3_tables_v6 顶层必须且只能包含 %s" % str(V6_TABLE_KEYS))
	var v4raw: Dictionary = {}
	for key in V4_TABLE_KEYS:
		v4raw[key] = raw[key]
	var r4: Dictionary = validate_tables_v4(v4raw)
	if not bool(r4.get("ok", false)):
		return _fail("v4 十一表校验失败：%s" % str(r4.get("error", "")))
	var norm: Variant = _normalize_integral({"diet_params": raw["diet_params"], "livestock_params": raw["livestock_params"], "initial_livestock": raw["initial_livestock"], "horse_pasture_capacity": raw["horse_pasture_capacity"]})
	if typeof(norm) != TYPE_DICTIONARY:
		return _fail("v6 新表规范化失败")
	var nd: Dictionary = norm as Dictionary
	var err: String = _schema_validate(nd["diet_params"], DIET_SCHEMA_PATH)
	if err != "": return _fail(err)
	err = _schema_validate(nd["livestock_params"], LIVESTOCK_SCHEMA_PATH)
	if err != "": return _fail(err)
	err = _schema_validate(nd["initial_livestock"], INITIAL_LIVESTOCK_SCHEMA_PATH)
	if err != "": return _fail(err)
	err = _schema_validate(nd["horse_pasture_capacity"], HORSE_CAPACITY_SCHEMA_PATH)
	if err != "": return _fail(err)
	var tables: Dictionary = (r4["tables"] as Dictionary).duplicate(true)
	for key in V6_NEW_TABLE_KEYS:
		tables[key] = (nd[key] as Dictionary).duplicate(true)
	var rids: Array = []
	for rrmeta in tables["regions"]["regions"]:
		rids.append(str(rrmeta["id"]))
	var diet: Dictionary = tables["diet_params"]
	var crops: Array = diet["edible_crops"]
	if crops != ["millet", "broomcorn", "soybean", "wheat", "rice"]:
		return _fail("diet edible_crops 必须为五谷可食名单")
	if not crops.has(str(diet["opening_food_crop"])):
		return _fail("diet opening_food_crop 必须是可食作物")
	var coeff: Dictionary = diet["ration_coeff_bp"]
	for band in ["child_0_11", "teen_12_15", "adult_16_59", "elder_60_plus"]:
		if typeof(coeff.get(band, null)) != TYPE_DICTIONARY:
			return _fail("diet ration_coeff_bp 缺年龄段 %s" % band)
		for sex in ["male", "female"]:
			if not coeff[band].has(sex) or not ValueUtils.is_integral(coeff[band][sex]) or int(coeff[band][sex]) < 0 or int(coeff[band][sex]) > 20000:
				return _fail("diet ration_coeff_bp.%s.%s 非法" % [band, sex])
	if int(diet["meat_target_bp"]) <= 0 or int(diet["satiety_loss_full_gap_points"]) < 0 or int(diet["satiety_recovery_points"]) < 0:
		return _fail("diet 常量非法")
	if int(diet["stale_after_days"]) < 0 or int(diet["freshness_points_max"]) + int(diet["meat_points_max"]) + int(diet["diversity_points_per_crop"]) * int(diet["max_edible_crop_kinds"]) > 100:
		return _fail("diet 健康分权重超过 100")
	var live: Dictionary = tables["livestock_params"]
	var lr_sorted: Array = (live["region_ids"] as Array).duplicate()
	var rr_sorted: Array = rids.duplicate()
	lr_sorted.sort()
	rr_sorted.sort()
	if lr_sorted != rr_sorted:
		return _fail("livestock region_ids 必须与 regions 表一致")
	if live["animal_ids"] != V6_ANIMALS:
		return _fail("livestock animal_ids 必须为六畜顺序")
	for a in V6_FIVE_ANIMALS:
		if not live["city_caps"].has(a) or int(live["city_caps"][a]) < 0:
			return _fail("livestock city_caps 缺 %s" % a)
	for a in V6_ANIMALS:
		for mapname in ["labor_days_per_100_head_month", "manure_units_per_100_head_month"]:
			if not live[mapname].has(a) or int(live[mapname][a]) < 0:
				return _fail("livestock %s 缺 %s" % [mapname, a])
	for a in ["pig", "chicken", "sheep"]:
		if not live["meat_he_per_head_month"].has(a) or int(live["meat_he_per_head_month"][a]) < 0:
			return _fail("livestock meat 系数缺 %s" % a)
	for c in live["winter_months"]:
		if not ValueUtils.is_integral(c) or int(c) < 1 or int(c) > 12:
			return _fail("livestock winter_months 非法")
	if int(live["meat_storage_cap_he"]) <= 0 or int(live["hunt_roll_max"]) <= 0:
		return _fail("livestock 常量非法")
	var horse_caps: Dictionary = tables["horse_pasture_capacity"]["horse_pasture_capacity_heads"]
	if not _has_exact_keys(horse_caps, rids):
		return _fail("horse_pasture_capacity 必须恰含八城")
	var init_rows: Array = tables["initial_livestock"]["livestock"]
	if init_rows.size() != rids.size():
		return _fail("initial_livestock 行数非法")
	var seen: Dictionary = {}
	for row in init_rows:
		if typeof(row) != TYPE_DICTIONARY or typeof(row.get("region_id", null)) != TYPE_STRING or not rids.has(str(row["region_id"])):
			return _fail("initial_livestock region_id 非法")
		var rid: String = str(row["region_id"])
		if seen.has(rid):
			return _fail("initial_livestock 重复地区：%s" % rid)
		seen[rid] = true
		if not _has_exact_keys(row.get("heads", {}), V6_ANIMALS):
			return _fail("initial_livestock %s heads 非法" % rid)
		for a in V6_FIVE_ANIMALS:
			if int(row["heads"][a]) < 0 or int(row["heads"][a]) > int(live["city_caps"][a]):
				return _fail("initial_livestock %s.%s 超上限" % [rid, a])
		if int(row["heads"]["horse"]) < 0 or int(row["heads"]["horse"]) > int(horse_caps[rid]):
			return _fail("initial_livestock %s.horse 超马场容量" % rid)
		if int(row["initial_wool_units"]) < 0 or int(row["initial_wool_units"]) != int(live["initial_wool_units_by_region"][rid]):
			return _fail("initial_livestock %s.initial_wool_units 与参数表不一致" % rid)
	for rid2 in rids:
		if not seen.has(rid2):
			return _fail("initial_livestock 缺地区：%s" % str(rid2))
		if int(horse_caps[rid2]) < 0:
			return _fail("horse_pasture_capacity.%s 非法" % str(rid2))
	for a in ["cattle_hide_units_per_head_month", "arrow_feather_units_per_chicken_month", "wool_units_per_sheep_month", "dog_governance_points_per_dog", "dog_governance_cap_points", "cattle_harvest_bonus_bp_per_head", "cattle_harvest_bonus_cap_bp", "winter_wool_units_per_person_month"]:
		if int(live[a]) < 0:
			return _fail("livestock.%s 非法" % a)
	return {"ok": true, "error": "", "tables": tables, "table_hash": hash_tables_v6(tables)}

# ============================================================ W3-07 v7 水利表（新增，不改 v6 入口）
const WATERWORKS_PARAMS_PATH := "res://data/w3/w3_waterworks_params.json"
const INITIAL_WATERWORKS_PATH := "res://data/w3/w3_initial_waterworks.json"
const WATERWORKS_SCHEMA_PATH := "res://data/schema/w3_waterworks_params.schema.json"
const INITIAL_WATERWORKS_SCHEMA_PATH := "res://data/schema/w3_initial_waterworks.schema.json"
const V7_WATER_TABLE_KEYS := ["waterworks_params", "initial_waterworks"]
const V7_TABLE_KEYS := ["population_params", "regions", "crops", "soil_params", "initial_lands", "weather_params", "operation_params", "disaster_params", "warm_winter_params", "granary_params", "initial_granaries", "diet_params", "livestock_params", "initial_livestock", "horse_pasture_capacity", "waterworks_params", "initial_waterworks"]
const WATERWORKS_KINDS := ["canal", "pond", "dyke", "well"]

static func hash_tables_v7(tables: Dictionary) -> String:
	var payload: Dictionary = {}
	for key in V7_TABLE_KEYS:
		payload[key] = tables.get(key, {})
	return _sha256(canonical_text(payload))

static func hash_tables_waterworks(tables: Dictionary) -> String:
	var payload: Dictionary = {}
	for key in V7_WATER_TABLE_KEYS:
		payload[key] = tables.get(key, {})
	return _sha256(canonical_text(payload))

static func load_tables_v7() -> Dictionary:
	var paths: Dictionary = {"population_params": PARAMS_PATH, "regions": REGIONS_PATH, "crops": CROPS_PATH, "soil_params": SOIL_PATH, "initial_lands": INITIAL_LANDS_PATH, "weather_params": WEATHER_PATH, "operation_params": OPERATION_PATH, "disaster_params": DISASTER_PATH, "warm_winter_params": WARM_WINTER_PATH, "granary_params": GRANARY_PATH, "initial_granaries": INITIAL_GRANARIES_PATH, "diet_params": DIET_PATH, "livestock_params": LIVESTOCK_PATH, "initial_livestock": INITIAL_LIVESTOCK_PATH, "horse_pasture_capacity": HORSE_CAPACITY_PATH, "waterworks_params": WATERWORKS_PARAMS_PATH, "initial_waterworks": INITIAL_WATERWORKS_PATH}
	var docs: Dictionary = {}
	for key in V7_TABLE_KEYS:
		var rr: Dictionary = _read_json(str(paths[key]))
		if not bool(rr.get("ok", false)):
			return _fail("%s 表不可读：%s" % [key, str(rr.get("error", ""))])
		docs[key] = rr["value"]
	return validate_tables_v7(docs)

static func validate_tables_v7(raw_tables: Variant) -> Dictionary:
	if typeof(raw_tables) != TYPE_DICTIONARY:
		return _fail("w3_tables_v7 必须是字典")
	var raw: Dictionary = raw_tables as Dictionary
	if not _has_exact_keys(raw, V7_TABLE_KEYS):
		return _fail("w3_tables_v7 顶层必须且只能包含 %s" % str(V7_TABLE_KEYS))
	var v6raw: Dictionary = {}
	for key in V6_TABLE_KEYS:
		v6raw[key] = raw[key]
	var r6: Dictionary = validate_tables_v6(v6raw)
	if not bool(r6.get("ok", false)):
		return _fail("v6 十五表校验失败：%s" % str(r6.get("error", "")))
	var norm: Variant = _normalize_integral({"waterworks_params": raw["waterworks_params"], "initial_waterworks": raw["initial_waterworks"]})
	if typeof(norm) != TYPE_DICTIONARY:
		return _fail("v7 水利新表规范化失败")
	var nd: Dictionary = norm as Dictionary
	var err: String = _schema_validate(nd["waterworks_params"], WATERWORKS_SCHEMA_PATH)
	if err != "":
		return _fail(err)
	err = _schema_validate(nd["initial_waterworks"], INITIAL_WATERWORKS_SCHEMA_PATH)
	if err != "":
		return _fail(err)
	var tables: Dictionary = (r6["tables"] as Dictionary).duplicate(true)
	for key in V7_WATER_TABLE_KEYS:
		tables[key] = (nd[key] as Dictionary).duplicate(true)
	var rids: Array = []
	for rrmeta in tables["regions"]["regions"]:
		rids.append(str(rrmeta["id"]))
	rids.sort()
	var wp: Dictionary = tables["waterworks_params"]
	if int(wp["max_assets_per_region"]) < 1:
		return _fail("waterworks max_assets_per_region 必须 >= 1")
	if int(wp["initial_new_condition"]) < 0 or int(wp["initial_new_condition"]) > 100:
		return _fail("waterworks initial_new_condition 非法")
	if int(wp["dyke_breach_condition_points"]) < 0 or int(wp["breach_repair_condition_floor"]) > 100 or int(wp["breach_repair_condition_floor"]) < int(wp["dyke_breach_condition_points"]):
		return _fail("waterworks 堤防阈值非法")
	for kind in WATERWORKS_KINDS:
		var tpl: Dictionary = wp["kind_templates"][kind]
		for k in ["design_irrigation_points", "design_drainage_points", "design_drought_buffer_bp", "design_waterlog_drain_bp", "design_dyke_protection_bp", "service_labor_days", "service_grain_he", "service_recovery_points", "service_desilt_bp", "neglect_decay_points", "neglect_silt_add_bp", "build_labor_days", "build_grain_he"]:
			if int(tpl[k]) < 0:
				return _fail("waterworks kind_templates.%s.%s 非法" % [kind, k])
		for k2 in ["design_drought_buffer_bp", "design_waterlog_drain_bp", "design_dyke_protection_bp"]:
			if int(tpl[k2]) > 10000:
				return _fail("waterworks kind_templates.%s.%s 超过 10000" % [kind, k2])
		if int(tpl["service_desilt_bp"]) > 10000 or int(tpl["neglect_silt_add_bp"]) > 10000:
			return _fail("waterworks kind_templates.%s 泥沙 bp 超过 10000" % kind)
	var seeds: Array = tables["initial_waterworks"]["assets"]
	var seen_ids: Dictionary = {}
	var by_region: Dictionary = {}
	for row in seeds:
		var aid: String = str(row["asset_id"])
		if seen_ids.has(aid):
			return _fail("initial_waterworks asset_id 重复：%s" % aid)
		seen_ids[aid] = true
		var rid: String = str(row["region_id"])
		if not rids.has(rid):
			return _fail("initial_waterworks 未知地区：%s" % rid)
		if not by_region.has(rid):
			by_region[rid] = []
		by_region[rid].append(row)
		var bpids: Array = row["benefit_plot_ids"]
		if bpids.is_empty():
			return _fail("WATERWORKS_INITIAL_PLOTS_INVALID：initial_waterworks %s benefit_plot_ids 不得为空" % aid)
		var seen_p: Dictionary = {}
		for pidv in bpids:
			if typeof(pidv) != TYPE_STRING or str(pidv) == "":
				return _fail("WATERWORKS_INITIAL_PLOTS_INVALID：initial_waterworks %s benefit_plot_ids 元素必须为非空字符串" % aid)
			var pid: String = str(pidv)
			if seen_p.has(pid):
				return _fail("WATERWORKS_INITIAL_PLOTS_INVALID：initial_waterworks %s benefit_plot_ids 重复：%s" % [aid, pid])
			seen_p[pid] = true
			if not _plot_exists_for_region(tables, rid, pid):
				return _fail("WATERWORKS_INITIAL_PLOTS_INVALID：initial_waterworks %s 受益地块不属于地区：%s" % [aid, pid])
			if not _plot_is_cultivable_for_region(tables, rid, pid):
				return _fail("WATERWORKS_INITIAL_PLOTS_INVALID：initial_waterworks %s 受益地块非可耕地：%s" % [aid, pid])
		if int(row["condition"]) < 0 or int(row["condition"]) > 100 or int(row["silt_bp"]) < 0 or int(row["silt_bp"]) > 10000:
			return _fail("initial_waterworks %s condition/silt_bp 非法" % aid)
	for rid2 in rids:
		if int(wp["engineering_budget_he_by_region"][rid2]) < 0:
			return _fail("engineering_budget_he_by_region.%s 非法" % rid2)
		if (by_region.get(rid2, []) as Array).is_empty():
			return _fail("WATERWORKS_INITIAL_ASSETS_MISSING：地区 %s 至少需要 1 项初始水利资产" % rid2)
		if (by_region.get(rid2, []) as Array).size() > int(wp["max_assets_per_region"]):
			return _fail("initial_waterworks %s 超过 max_assets_per_region" % rid2)
	var out: Dictionary = {"ok": true, "error": "", "tables": tables, "table_hash": hash_tables_v7(tables), "waterworks_hash": hash_tables_waterworks(tables)}
	return out

static func _plot_exists_for_region(tables: Dictionary, rid: String, pid: String) -> bool:
	for row in tables["initial_lands"]["regions"]:
		if str(row["region_id"]) != rid:
			continue
		for p in row["plots"]:
			if str(p["id"]) == pid:
				return true
	return false

static func _plot_is_cultivable_for_region(tables: Dictionary, rid: String, pid: String) -> bool:
	for row in tables["initial_lands"]["regions"]:
		if str(row["region_id"]) != rid:
			continue
		for p in row["plots"]:
			if str(p["id"]) == pid:
				return bool(p.get("cultivable", false))
	return false
