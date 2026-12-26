extends RefCounted
## W3-01 经济规则内核（人口、岁末出生/死亡/年龄推进、月度劳力容量与工日账、同国迁移、隐户依附）。
## 纯确定性、整数定点；只由 EconomySession 在事务检查点内调用。不依赖 UI/W2/文件系统/存档。

const ValueUtils = preload("res://godot/scripts/core/value_utils.gd")
const EconomyLoader = preload("res://godot/scripts/economy/economy_loader.gd")
const Agronomy = preload("res://godot/scripts/economy/economy_agronomy.gd")

const ECONOMY_SNAPSHOT_VERSION := 1
const ECONOMY_SNAPSHOT_VERSION_V2 := 2
const MAX_FACT_VALUE := 1000000000
const MAX_LABOR_DAYS := 20000000000000000
## 每地区「已封账 labor_archive + 当月 demands」的合计容量。
## 写入端、月结归档与快照校验共用此上限，保证任何被接受的写入都能被自身快照恢复。
const MAX_LABOR_HISTORY_ENTRIES := 65536
const MAX_REVERSE_BUCKET := 2000000000
const MUL_BP_DENOM := 10000
const AGE_BUCKETS := 61

const USE_KEYS := ["domestic", "farm_core", "water_corvee", "pasture_herding", "farm_fertility", "water_construction"]
const DEMAND_USES := ["farm_core", "water_corvee", "pasture_herding", "farm_fertility", "water_construction"]
const QUOTA_CLASS_KEYS := ["crafts", "merchants", "shi", "officials", "military"]
## plot_id 的合法类别由 use 决定；未列出的 use 不接受 plot_id。
const PLOT_KIND_BY_USE := {"farm_core": "plot", "farm_fertility": "plot", "pasture_herding": "pasture"}
## asset_id 的合法类别由 use 决定；granary 在本步无消费端口，误配一律拒绝。
const ASSET_KIND_BY_USE := {"pasture_herding": "pasture", "water_corvee": "water", "water_construction": "water"}
const SNAPSHOT_KEYS := ["w3_economy_schema_version", "state", "ledger", "next_fact_id", "next_lot_id", "next_request_id", "idempotency_keys", "remainder_carries", "table_hash"]

var _tables: Dictionary = {}
var _params: Dictionary = {}
var _table_hash: String = ""
var _all_region_nations: Dictionary = {}
var _plot_owners: Dictionary = {}
var _asset_owners: Dictionary = {}
var _state: Dictionary = {}
var _ledger: Array = []
var _next_fact_id: int = 1
var _next_lot_id: int = 1
var _next_request_id: int = 1
var _idempotency_keys: Dictionary = {}
var _remainder_carries: Dictionary = {}
var _schema_version: int = 1


# ============================================================ basic helpers
static func _mul_bp(value: int, bp: int) -> int:
	# 先分解商与余数，避免 value 很大时 value*bp 溢出 int64；结果与 (value*bp)/10000 精确一致。
	return (value / MUL_BP_DENOM) * bp + ((value % MUL_BP_DENOM) * bp) / MUL_BP_DENOM


## 非负整数 floor(a*b/d)，不依赖浮点且不产生中间溢出；要求 d>0。
static func _mul_div_floor(a: int, b: int, d: int) -> int:
	if a == 0 or b == 0:
		return 0
	var q0: int = a / d
	var rem: int = a % d
	var q: int = q0 * b
	if rem == 0:
		return q
	# 以二进制逐位累乘 rem*b，维护 (q2*d + r) 恒等式；r 始终 < d，rem < d，故 2*r+rem < 3*d，仍在 int64 内。
	var top: int = 0
	var tmp: int = b
	while tmp > 1:
		tmp >>= 1
		top += 1
	var q2: int = 0
	var r: int = 0
	for bit in range(top, -1, -1):
		q2 *= 2
		r *= 2
		if ((b >> bit) & 1) == 1:
			r += rem
		if r >= d:
			r -= d
			q2 += 1
		if r >= d:
			r -= d
			q2 += 1
	return q + q2


static func _ok(facts: Array = []) -> Dictionary:
	return {"ok": true, "code": "OK", "message": "", "facts": facts}


static func _fail(code: String, message: String) -> Dictionary:
	return {"ok": false, "code": code, "message": message, "facts": []}


static func _is_int_in(value: Variant, lo: int, hi: int) -> bool:
	return ValueUtils.is_integral(value) and int(value) >= lo and int(value) <= hi


static func _string_list(arr: Variant) -> bool:
	if typeof(arr) != TYPE_ARRAY:
		return false
	for item in arr:
		if typeof(item) != TYPE_STRING:
			return false
	return true


func _setup(tables: Dictionary, table_hash: String, schema_version: int = 1) -> void:
	_tables = tables
	_params = tables["population_params"]
	_table_hash = table_hash
	_schema_version = schema_version
	_all_region_nations = {}
	_plot_owners = {}
	_asset_owners = {}
	for reg in _tables["regions"]["regions"]:
		_all_region_nations[str(reg["id"])] = str(reg["nation_id"])
		for pid in reg["plot_ids"]:
			_plot_owners[str(pid)] = {"region_id": str(reg["id"]), "kind": "plot"}
		for pid2 in reg["pasture_ids"]:
			# 牧草地既是地块（用于 plot_id），也是牧场类资产（用于 pasture_herding 的 asset_id）。
			_plot_owners[str(pid2)] = {"region_id": str(reg["id"]), "kind": "pasture"}
			_asset_owners[str(pid2)] = {"region_id": str(reg["id"]), "kind": "pasture"}
		for aid in reg["granary_ids"]:
			_asset_owners[str(aid)] = {"region_id": str(reg["id"]), "kind": "granary"}
		for aid2 in reg["water_asset_ids"]:
			_asset_owners[str(aid2)] = {"region_id": str(reg["id"]), "kind": "water"}
	if schema_version == 2:
		# v2：磁盘 w3_regions.json 的空 plot/pasture 引用保持不变；地块归属由 w3_initial_lands.json 绑定。
		for reg_lands in _tables["initial_lands"]["regions"]:
			var land_rid: String = str(reg_lands["region_id"])
			for p in reg_lands["plots"]:
				var p_kind: String = str(p["kind"])
				var owner_kind: String = "non_cultivable"
				if p_kind == "dryland" or p_kind == "paddy":
					owner_kind = "plot"
				elif p_kind == "pasture":
					owner_kind = "pasture"
				_plot_owners[str(p["id"])] = {"region_id": land_rid, "kind": owner_kind}
				if p_kind == "pasture":
					_asset_owners[str(p["id"])] = {"region_id": land_rid, "kind": "pasture"}


func active_nation_id() -> String:
	return str(_state.get("active_nation_id", ""))


func table_hash() -> String:
	return _table_hash


func _region_meta(region_id: String) -> Dictionary:
	for reg in _tables["regions"]["regions"]:
		if str(reg["id"]) == region_id:
			return reg
	return {}


func _nation_region_ids(nation_id: String) -> Array:
	var ids: Array = _tables["regions"]["nations"][nation_id]["region_ids"].duplicate()
	ids.sort()
	return ids


func _active_region_ids() -> Array:
	var ids: Array = _state.get("regions", {}).keys()
	ids.sort()
	return ids


func _cohort_less(a: Dictionary, b: Dictionary) -> bool:
	var ca: Array = _params["class_ids"]
	var sa: Array = _params["status_ids"]
	var ia: int = ca.find(str(a.get("class_id", "")))
	var ib: int = ca.find(str(b.get("class_id", "")))
	if ia != ib:
		return ia < ib
	return sa.find(str(a.get("status", ""))) < sa.find(str(b.get("status", "")))


func _ordered_region_ids() -> Array:
	var ids: Array = _state["regions"].keys()
	ids.sort()
	return ids


func _ordered_cohorts(region: Dictionary) -> Array:
	var arr: Array = region["cohorts"].duplicate()
	arr.sort_custom(_cohort_less)
	return arr


func _copy_cohort(src: Dictionary) -> Dictionary:
	return src.duplicate(true)


func _quota_for_active() -> Dictionary:
	return _params["non_agri_quota_days_by_nation"][active_nation_id()].duplicate(true)


# ============================================================ initial state / construction
static func create(tables_input: Variant, nation_id: Variant, start_year: Variant, start_month: Variant) -> Dictionary:
	if typeof(nation_id) != TYPE_STRING or not EconomyLoader.NATION_IDS.has(str(nation_id)):
		return {"ok": false, "error": "未知国家：%s" % str(nation_id)}
	if not ValueUtils.is_integral(start_year) or not ValueUtils.is_integral(start_month):
		return {"ok": false, "error": "start_year/start_month 必须为整数"}
	if int(start_month) < 1 or int(start_month) > 12:
		return {"ok": false, "error": "start_month 超出 1..12"}
	var tr: Dictionary = EconomyLoader.validate_tables(tables_input)
	if not bool(tr.get("ok", false)):
		return {"ok": false, "error": str(tr.get("error", "数据表校验失败"))}
	var tables: Dictionary = tr["tables"]
	var core: RefCounted = load("res://godot/scripts/economy/economy_core.gd").new()
	core._setup(tables, str(tr["table_hash"]))
	var err: String = core._build_initial_state(str(nation_id), int(start_year), int(start_month))
	if err != "":
		return {"ok": false, "error": err}
	return {"ok": true, "error": "", "core": core, "table_hash": str(tr["table_hash"])}


## W3-02 新增：只接受标准开局 -770/1；使用五表 v2 校验与哈希，旧 create 路径不变。
static func create_v2(tables_input: Variant, nation_id: Variant, start_year: Variant, start_month: Variant) -> Dictionary:
	if typeof(nation_id) != TYPE_STRING or not EconomyLoader.NATION_IDS.has(str(nation_id)):
		return {"ok": false, "error": "未知国家：%s" % str(nation_id)}
	if not ValueUtils.is_integral(start_year) or not ValueUtils.is_integral(start_month):
		return {"ok": false, "error": "start_year/start_month 必须为整数"}
	if int(start_year) != -770 or int(start_month) != 1:
		return {"ok": false, "error": "UNSUPPORTED_START_CLOCK：create_v2 只接受标准开局 -770-01"}
	var tr: Dictionary = EconomyLoader.validate_tables_v2(tables_input)
	if not bool(tr.get("ok", false)):
		return {"ok": false, "error": str(tr.get("error", "数据表校验失败"))}
	var tables: Dictionary = tr["tables"]
	var core: RefCounted = load("res://godot/scripts/economy/economy_core.gd").new()
	core._setup(tables, str(tr["table_hash"]), 2)
	var err: String = core._build_initial_state_v2(str(nation_id), int(start_year), int(start_month))
	if err != "":
		return {"ok": false, "error": err}
	return {"ok": true, "error": "", "core": core, "table_hash": str(tr["table_hash"])}


func _build_initial_state(nation_id: String, start_year: int, start_month: int) -> String:
	_state = {"active_nation_id": nation_id, "regions": {}}
	for rid in _nation_region_ids(nation_id):
		var meta: Dictionary = _region_meta(rid)
		if meta.is_empty():
			return "地区表缺少 %s" % rid
		var cohorts: Array = []
		for c in meta["cohorts"]:
			cohorts.append(_copy_cohort(c))
		_state["regions"][rid] = {
			"id": rid,
			"name": str(meta["name"]),
			"nation_id": nation_id,
			"cohorts": cohorts,
			"labor_month": {},
			"labor_archive": [],
			"labor_raw_basis": 0,
		}
	for rid in _ordered_region_ids():
		var reg0: Dictionary = _state["regions"][rid]
		reg0["labor_month"] = _new_labor_month(reg0, start_year, start_month)
		# labor_month 是月初缓存：labor_raw_basis 记录生成该缓存时的 raw_days（月内迁徙/隐附不即时重算缓存）。
		# 快照校验用它核对缓存未被脱离月初人口依据单独篡改；月结重算时与新 raw 一同刷新。
		reg0["labor_raw_basis"] = int(reg0["labor_month"]["raw_days"])
	return ""


func _build_initial_state_v2(nation_id: String, start_year: int, start_month: int) -> String:
	var err0: String = _build_initial_state(nation_id, start_year, start_month)
	if err0 != "":
		return err0
	for rid in _ordered_region_ids():
		for reg_lands in _tables["initial_lands"]["regions"]:
			if str(reg_lands["region_id"]) != rid:
				continue
			_state["regions"][rid]["plots"] = (reg_lands["plots"] as Array).duplicate(true)
			_state["regions"][rid]["seed_store"] = (reg_lands["seed_store"] as Dictionary).duplicate(true)
			_state["regions"][rid]["byproducts"] = (reg_lands["byproducts"] as Dictionary).duplicate(true)
		if not _state["regions"][rid].has("plots"):
			return "初始地块表缺少激活地区 %s" % rid
	return ""


func _raw_labor_days_from_region(region: Dictionary) -> int:
	var total: int = 0
	var workdays: int = int(_params["workdays_per_adult_month"])
	var age_bp: Array = _params["age_labor_bp"]
	var sex_bp: Dictionary = _params["labor_sex_bp"]
	var health: int = int(_params["labor_health_bp"])
	var min_age: int = int(_params["labor_min_age"])
	var eligible: Array = _params["labor_eligible_classes"]
	var denom: int = 10000 * 10000 * 10000
	for cohort in region["cohorts"]:
		if str(cohort["status"]) == "hidden":
			# 隐户不入国家可调配工日；流民是否临时计劳由 labor_eligible_classes 表决定。
			continue
		var cls: String = str(cohort["class_id"])
		if not eligible.has(cls):
			continue
		for sex in ["male", "female"]:
			var arr: Array = cohort[sex + "_age_counts"]
			var sex_factor: int = int(sex_bp[sex])
			for age in range(min_age, AGE_BUCKETS):
				var age_factor: int = int(age_bp[age])
				if age_factor <= 0:
					continue
				var count: int = int(arr[age])
				if count <= 0:
					continue
				var per_person: int = (workdays * age_factor * sex_factor * health) / denom
				total += count * per_person
	return total


func _new_labor_month(region: Dictionary, year: int, month: int) -> Dictionary:
	var raw: int = _raw_labor_days_from_region(region)
	var season_bp: int = int(_params["season_bp_by_month"][month - 1])
	var available: int = _mul_bp(raw, season_bp)
	var domestic: int = _mul_bp(available, int(_params["domestic_bp"]))
	var allocated: Dictionary = {}
	for use in USE_KEYS:
		allocated[use] = 0
	allocated["domestic"] = domestic
	return {
		"year": year,
		"month": month,
		"raw_days": raw,
		"available_days": available,
		"allocated_by_use": allocated,
		"remaining_days": available - domestic,
		"non_agri_placeholder_days": _quota_for_active(),
		"demands": [],
	}


func ensure_labor_month(year: int, month: int) -> Dictionary:
	if year < -100000 or year > 100000 or month < 1 or month > 12:
		return _fail("INVALID_MONTH", "year/month 不在支持范围")
	var target_ym: int = year * 12 + month
	for rid in _ordered_region_ids():
		var reg: Dictionary = _state["regions"][rid]
		var lm: Dictionary = reg["labor_month"]
		if int(lm.get("year", 0)) == year and int(lm.get("month", 0)) == month:
			continue
		if typeof(lm) != TYPE_DICTIONARY or not lm.has("year") or not lm.has("month"):
			return _fail("STATE_CORRUPT", "region %s labor_month 非法" % rid)
		var old_ym: int = int(lm["year"]) * 12 + int(lm["month"])
		if old_ym > target_ym:
			return _fail("INVALID_MONTH", "labor_month 不能回退：当前缓存 %d-%02d，目标 %d-%02d" % [int(lm["year"]), int(lm["month"]), year, month])
		# 月结切到新缓存前，旧月全部 demands 原样封入 labor_archive（含日期/分配结果），
		# 使历史 labor_allocation 账本事实在任意后续快照中都仍可 1:1 对账，不因清空 demands 脱锚。
		if not (reg["labor_archive"] is Array) or not (lm["demands"] is Array):
			return _fail("STATE_CORRUPT", "region %s labor_archive/demands 非法" % rid)
		if (reg["labor_archive"] as Array).size() + (lm["demands"] as Array).size() > MAX_LABOR_HISTORY_ENTRIES:
			return _fail("STATE_CORRUPT", "region %s 待归档 labor_archive+demands 超过上限 %d，拒绝切月" % [rid, MAX_LABOR_HISTORY_ENTRIES])
		for d in lm["demands"]:
			(reg["labor_archive"] as Array).append((d as Dictionary).duplicate(true))
		reg["labor_month"] = _new_labor_month(reg, year, month)
		reg["labor_raw_basis"] = int(reg["labor_month"]["raw_days"])
	return _ok()


# ============================================================ reads
func _check_region(region_id: Variant) -> Dictionary:
	if typeof(region_id) != TYPE_STRING or str(region_id) == "":
		return _fail("UNKNOWN_REGION", "region_id 必须为非空字符串")
	var rid: String = str(region_id)
	if not _all_region_nations.has(rid):
		return _fail("UNKNOWN_REGION", "未知地区：%s" % rid)
	if str(_all_region_nations[rid]) != active_nation_id():
		return _fail("CROSS_NATION_FORBIDDEN", "不能访问非激活国地区：%s" % rid)
	if not _state["regions"].has(rid):
		return _fail("UNKNOWN_REGION", "激活国状态缺少地区：%s" % rid)
	return _ok()


func preview_labor(region_id: Variant) -> Dictionary:
	var rc: Dictionary = _check_region(region_id)
	if not bool(rc["ok"]):
		return rc
	var rid: String = str(region_id)
	return {"ok": true, "code": "OK", "message": "", "region_id": rid, "labor": _state["regions"][rid]["labor_month"].duplicate(true)}


# ============================================================ transaction validation helpers
func _validate_fields(obj: Dictionary, allowed: Array, required: Array, label: String) -> String:
	for k in obj.keys():
		if typeof(k) != TYPE_STRING or not allowed.has(str(k)):
			return "%s 含未知字段：%s" % [label, str(k)]
	for k in required:
		if not obj.has(k):
			return "%s 缺少字段：%s" % [label, k]
	return ""


func _extract_class(txn: Dictionary) -> Dictionary:
	var has_id: bool = txn.has("class_id")
	var has_alias: bool = txn.has("class")
	if not has_id and not has_alias:
		return {"ok": false, "error": "缺少字段：class_id"}
	if has_id and has_alias and str(txn["class_id"]) != str(txn["class"]):
		return {"ok": false, "error": "class 与 class_id 冲突"}
	var c: Variant = txn["class_id"] if has_id else txn["class"]
	if typeof(c) != TYPE_STRING or not (_params["class_ids"] as Array).has(str(c)):
		return {"ok": false, "error": "未知 class：%s" % str(c)}
	return {"ok": true, "class_id": str(c)}


func _extract_reason(txn: Dictionary, default_reason: String) -> Dictionary:
	if not txn.has("reason"):
		return {"ok": true, "reason": default_reason}
	if typeof(txn["reason"]) != TYPE_STRING:
		return {"ok": false, "error": "reason 必须为非空字符串"}
	var r: String = str(txn["reason"])
	if r.strip_edges() == "" or r.length() > 128:
		return {"ok": false, "error": "reason 长度必须 1..128"}
	return {"ok": true, "reason": r}


func _cohort_pair_valid(cls: String, st: String) -> bool:
	if not (_params["class_ids"] as Array).has(cls) or not (_params["status_ids"] as Array).has(st):
		return false
	if cls == "refugees":
		return st == "refugee"
	return st != "refugee"


func _find_cohort(region: Dictionary, cls: String, st: String) -> Dictionary:
	for cohort in region["cohorts"]:
		if str(cohort["class_id"]) == cls and str(cohort["status"]) == st:
			return cohort
	return {}


func _ensure_cohort(region: Dictionary, cls: String, st: String) -> Dictionary:
	var existing: Dictionary = _find_cohort(region, cls, st)
	if not existing.is_empty():
		return existing
	var fresh: Dictionary = {
		"class_id": cls,
		"status": st,
		"households": 0,
		"male_age_counts": [],
		"female_age_counts": [],
	}
	for _i in range(AGE_BUCKETS):
		fresh["male_age_counts"].append(0)
		fresh["female_age_counts"].append(0)
	region["cohorts"].append(fresh)
	return fresh


func _cohort_population(cohort: Dictionary) -> int:
	var total: int = 0
	for age in range(AGE_BUCKETS):
		total += int(cohort["male_age_counts"][age]) + int(cohort["female_age_counts"][age])
	return total


func _plan_move(source: Dictionary, sex: String, age_bucket: int, qty: int) -> Dictionary:
	var plan: Array = []
	if sex == "male" or sex == "any":
		var available: int = int(source["male_age_counts"][age_bucket])
		var take: int = mini(available, qty)
		if take > 0:
			plan.append({"sex": "male", "qty": take})
	if sex == "female" or sex == "any":
		var taken: int = 0
		for entry in plan:
			taken += int(entry["qty"])
		var need: int = qty - taken
		var available_f: int = int(source["female_age_counts"][age_bucket])
		# any 模式下 male 先耗，不足部分才取 female；固定 sex 模式只取该 sex。
		var take_f: int = mini(available_f, need) if sex == "any" else mini(available_f, qty)
		if take_f > 0:
			plan.append({"sex": "female", "qty": take_f})
	var total_planned: int = 0
	for entry in plan:
		total_planned += int(entry["qty"])
	if total_planned != qty:
		return {"ok": false, "error": "可调人口不足：需要 %d，可用 %d" % [qty, total_planned]}
	return {"ok": true, "plan": plan}


func _household_move_error(src_cohort: Dictionary, dst_existing: Dictionary, qty: int) -> String:
	# 规则来自 population_params.household_transfer_rules（loader 已校验固定值）。
	var src_pop: int = _cohort_population(src_cohort)
	var dst_pop: int = 0 if dst_existing.is_empty() else _cohort_population(dst_existing)
	var rules: Dictionary = _params["household_transfer_rules"]
	var give: int = int(rules["empty_destination_households"])
	var remain_min: int = int(rules["min_source_households_remaining"])
	if dst_pop == 0 and qty < src_pop and int(src_cohort["households"]) - give < remain_min:
		return "目标 cohort 为空，源 cohort 仅 %d 户；按表须划出 %d 户且源至少保留 %d 户，请减少迁出人数为整户迁出或先补户" % [int(src_cohort["households"]), give, remain_min]
	return ""


func _after_move(src: Dictionary, dst: Dictionary, dst_was_empty: bool) -> void:
	var rules: Dictionary = _params["household_transfer_rules"]
	if _cohort_population(src) == 0 and bool(rules["transfer_all_when_source_empty"]):
		# 整 cohort 迁空：户随人全部合并到目标，不凭空造户。
		dst["households"] = int(dst["households"]) + int(src["households"])
		src["households"] = 0
	elif dst_was_empty:
		# 迁入空 cohort 且源仍有人：按表从源划出固定户数给目标；预检已保证源够划且留有余量。
		var give: int = int(rules["empty_destination_households"])
		src["households"] = int(src["households"]) - give
		dst["households"] = int(dst["households"]) + give
	# 部分迁入已有人口的 cohort：户数不动；目标至少继承源的一整户，绝不凭空 +1。


func _append_fact(fact_without_id: Dictionary) -> Dictionary:
	var fact: Dictionary = {"fact_id": _next_fact_id}
	for k in fact_without_id.keys():
		fact[k] = fact_without_id[k]
	_next_fact_id += 1
	_ledger.append(fact)
	return fact.duplicate(true)


func _date_dict(year: int, month: int, day: int) -> Dictionary:
	return {"year": year, "month": month, "day": day}


## W3-01 所有写入入口共用的日期格式校验：与 _check_fact / from_snapshot 的持久化范围一致。
func _write_date_error(year: int, month: int, day: int) -> String:
	if year < -100000 or year > 100000 or month < 1 or month > 12:
		return "year/month 必须在支持范围（year -100000..100000，month 1..12）"
	if day < 1 or day > 30:
		return "day 必须在 1..30（游戏历法每年 12 月 × 30 日）"
	return ""


## 写入必须落在所有激活地区的当前 labor_month 账期；防止直接内核入口用合法但错月的日期写事实。
func _write_period_error(year: int, month: int) -> String:
	for rid in _ordered_region_ids():
		var lm: Dictionary = _state["regions"][rid]["labor_month"]
		if int(lm["year"]) != year or int(lm["month"]) != month:
			return "地区 %s 当月工日账为 %d-%02d，不能写入 %d-%02d 的事实" % [rid, int(lm["year"]), int(lm["month"]), year, month]
	return ""


# ============================================================ labor allocation
func _ownership_error(rid: String, use: String, plot_id: String, asset_id: String) -> String:
	if plot_id != "":
		var p_kind: String = str(PLOT_KIND_BY_USE.get(use, ""))
		if p_kind == "":
			return "ASSET_TYPE_MISMATCH：use=%s 不接受 plot_id" % use
		var pinfo: Dictionary = _plot_owners.get(plot_id, {})
		if pinfo.is_empty():
			return "CROSS_NATION_FORBIDDEN：plot_id=%s 尚未绑定任何地块（W3-01 资产表为空时不得写入具体地块）" % plot_id
		if str(pinfo["region_id"]) != rid:
			return "CROSS_NATION_FORBIDDEN：plot_id=%s 属于地区 %s，不得写入 %s" % [plot_id, str(pinfo["region_id"]), rid]
		if str(pinfo["kind"]) != p_kind:
			return "ASSET_TYPE_MISMATCH：plot_id=%s 类别为 %s，use=%s 需要 %s 类地块" % [plot_id, str(pinfo["kind"]), use, p_kind]
	if asset_id != "":
		var a_kind: String = str(ASSET_KIND_BY_USE.get(use, ""))
		if a_kind == "":
			return "ASSET_TYPE_MISMATCH：use=%s 不接受 asset_id（仓廪不参与 W3-01 工日申请）" % use
		var ainfo: Dictionary = _asset_owners.get(asset_id, {})
		if ainfo.is_empty():
			return "CROSS_NATION_FORBIDDEN：asset_id=%s 尚未绑定任何资产（W3-01 资产表为空时不得写入具体资产）" % asset_id
		if str(ainfo["region_id"]) != rid:
			return "CROSS_NATION_FORBIDDEN：asset_id=%s 属于地区 %s，不得写入 %s" % [asset_id, str(ainfo["region_id"]), rid]
		if str(ainfo["kind"]) != a_kind:
			return "ASSET_TYPE_MISMATCH：asset_id=%s 类别为 %s，use=%s 需要 %s 类资产" % [asset_id, str(ainfo["kind"]), use, a_kind]
	return ""


func _txn_labor_allocate(txn: Dictionary, year: int, month: int, day: int) -> Dictionary:
	var ferr: String = _validate_fields(txn, ["kind", "region_id", "demands"], ["kind", "region_id", "demands"], "labor_allocate")
	if ferr != "":
		return _fail("INVALID_ARGUMENT", ferr)
	var rc: Dictionary = _check_region(txn["region_id"])
	if not bool(rc["ok"]):
		return rc
	var rid: String = str(txn["region_id"])
	if typeof(txn["demands"]) != TYPE_ARRAY:
		return _fail("INVALID_DEMAND_LIST", "demands 必须为非空数组")
	var raw_demands: Array = txn["demands"]
	if raw_demands.size() < 1 or raw_demands.size() > 256:
		return _fail("INVALID_DEMAND_LIST", "demands 数量必须在 1..256")
	var region: Dictionary = _state["regions"][rid]
	var labor: Dictionary = region["labor_month"]
	if int(labor["year"]) != year or int(labor["month"]) != month:
		return _fail("STALE_LABOR_MONTH", "当月工日账未同步到 %d-%02d" % [year, month])
	# 同一上限同时约束写入与快照：archive 只增不减，当前月 demands 在切月时原样并入 archive；
	# 因此必须预留 archive 已占用条数，不能等到月结时才让合法会话产生无法恢复的快照。
	if (region["labor_archive"] as Array).size() + (labor["demands"] as Array).size() + raw_demands.size() > MAX_LABOR_HISTORY_ENTRIES:
		return _fail("LABOR_HISTORY_LIMIT", "地区 %s 的当月需求与 labor_archive 合计最多 %d 条" % [rid, MAX_LABOR_HISTORY_ENTRIES])
	var allowed_uses: Dictionary = _params["labor_use_priority_allowed"]
	var pending: Array = []
	for i in range(raw_demands.size()):
		var d: Variant = raw_demands[i]
		if typeof(d) != TYPE_DICTIONARY:
			return _fail("INVALID_ARGUMENT", "demands[%d] 必须为字典" % i)
		var dd: Dictionary = d as Dictionary
		var df: String = _validate_fields(dd, ["demander", "use", "priority", "days_needed", "plot_id", "asset_id"], ["demander", "use", "priority", "days_needed"], "demands[%d]" % i)
		if df != "":
			return _fail("INVALID_ARGUMENT", df)
		if typeof(dd["demander"]) != TYPE_STRING or str(dd["demander"]).strip_edges() == "" or str(dd["demander"]).length() > 64:
			return _fail("INVALID_ARGUMENT", "demander 必须为 1..64 字符非空字符串")
		var plot_id: String = ""
		var asset_id: String = ""
		if dd.has("plot_id"):
			if not _is_nonempty_str(dd["plot_id"], 64):
				return _fail("INVALID_ARGUMENT", "plot_id 若提供必须为 1..64 字符非空字符串")
			plot_id = str(dd["plot_id"])
		if dd.has("asset_id"):
			if not _is_nonempty_str(dd["asset_id"], 64):
				return _fail("INVALID_ARGUMENT", "asset_id 若提供必须为 1..64 字符非空字符串")
			asset_id = str(dd["asset_id"])
		if typeof(dd["use"]) != TYPE_STRING:
			return _fail("INVALID_USE", "use 必须为字符串")
		var use: String = str(dd["use"])
		if use == "non_agri_placeholder":
			return _fail("USE_MEMO_ONLY", "non_agri_placeholder 为占位备忘，不可作为工日需求")
		if use == "domestic":
			return _fail("USE_NOT_DEMANDABLE", "domestic 为自动预留底线，不可作为工日需求")
		if not allowed_uses.has(use):
			return _fail("INVALID_USE", "未知或不可申请的 use：%s" % use)
		if not ValueUtils.is_integral(dd["priority"]):
			return _fail("INVALID_PRIORITY", "priority 必须为整数")
		var prio: int = int(dd["priority"])
		if not (allowed_uses[use] as Array).has(prio):
			return _fail("INVALID_PRIORITY", "use=%s 不允许优先级 %d（允许 %s）" % [use, prio, str(allowed_uses[use])])
		if not ValueUtils.is_integral(dd["days_needed"]):
			return _fail("INVALID_DEMAND_DAYS", "days_needed 必须为整数")
		var need: int = int(dd["days_needed"])
		if need < 1 or need > MAX_FACT_VALUE:
			return _fail("INVALID_DEMAND_DAYS", "days_needed 必须在 1..%d" % MAX_FACT_VALUE)
		var own_err: String = _ownership_error(rid, use, plot_id, asset_id)
		if own_err != "":
			return _fail(own_err.get_slice("：", 0), own_err)
		# 先完成全部校验，再统一发 request_id；列表后项非法时计数器不被消耗，直接内核入口同样原子。
		pending.append({"demander": str(dd["demander"]), "use": use, "priority": prio, "days_needed": need, "days_allocated": 0, "shortfall": 0, "plot_id": plot_id, "asset_id": asset_id})
	for pi in range(pending.size()):
		pending[pi]["request_id"] = _next_request_id + pi
	_next_request_id += pending.size()
	# 同优先级固定升序：region_id（本事务固定）→ plot_id → asset_id → request_id。
	# demander 只是展示名，不参与定序；无地块/资产的 W3-01 请求退化为提交顺序 request_id。
	pending.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a["priority"]) != int(b["priority"]):
			return int(a["priority"]) < int(b["priority"])
		if str(a["plot_id"]) != str(b["plot_id"]):
			return str(a["plot_id"]) < str(b["plot_id"])
		if str(a["asset_id"]) != str(b["asset_id"]):
			return str(a["asset_id"]) < str(b["asset_id"])
		return int(a["request_id"]) < int(b["request_id"])
	)
	var pool: int = int(labor["remaining_days"])
	var idx: int = 0
	var date: Dictionary = _date_dict(year, month, day)
	var new_facts: Array = []
	var out_demands: Array = []
	while idx < pending.size():
		var prio_key: int = int(pending[idx]["priority"])
		var j: int = idx
		var group: Array = []
		var group_total: int = 0
		while j < pending.size() and int(pending[j]["priority"]) == prio_key:
			group.append(pending[j])
			group_total += int(pending[j]["days_needed"])
			j += 1
		if group_total <= pool:
			for entry in group:
				entry["days_allocated"] = int(entry["days_needed"])
			pool -= group_total
		else:
			var used: int = 0
			for entry in group:
				var alloc: int = _mul_div_floor(pool, int(entry["days_needed"]), group_total)
				entry["days_allocated"] = alloc
				used += alloc
			var leftover: int = pool - used
			# 依步骤文档 §3：余数按上述固定升序逐项 +1（非最大余数法），不按展示名 demander。
			for k in range(leftover):
				group[k]["days_allocated"] = int(group[k]["days_allocated"]) + 1
			pool = 0
		for entry in group:
			entry["shortfall"] = int(entry["days_needed"]) - int(entry["days_allocated"])
			var use: String = str(entry["use"])
			labor["allocated_by_use"][use] = int(labor["allocated_by_use"][use]) + int(entry["days_allocated"])
			var stored: Dictionary = entry.duplicate(true)
			stored.erase("plot_id")
			stored.erase("asset_id")
			# 需求永久保存提交日期：快照恢复只能用它与 labor_allocation 事实逐字段对账，不能只信账本自洽。
			stored["date"] = date.duplicate(true)
			if str(entry["plot_id"]) != "":
				stored["plot_id"] = str(entry["plot_id"])
			if str(entry["asset_id"]) != "":
				stored["asset_id"] = str(entry["asset_id"])
			out_demands.append(stored)
			var fact: Dictionary = _append_fact({
				"kind": "labor_allocation",
				"date": date,
				"region_id": rid,
				"request_id": int(entry["request_id"]),
				"use": use,
				"demander": str(entry["demander"]),
				"plot_id": str(entry["plot_id"]),
				"asset_id": str(entry["asset_id"]),
				"priority": prio_key,
				"days_needed": int(entry["days_needed"]),
				"days_allocated": int(entry["days_allocated"]),
				"shortfall": int(entry["shortfall"]),
			})
			new_facts.append(fact)
		idx = j
	labor["remaining_days"] = pool
	for stored in out_demands:
		labor["demands"].append(stored)
	# 持久化的整月 demands 统一按固定顺序排序（不只单笔事务内排序）：
	# priority→plot_id→asset_id→request_id；快照加载时据此重验，不允许任意对调。
	labor["demands"].sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return _demand_less(a, b)
	)
	return _ok(new_facts)


# ============================================================ population moves
func _apply_move_and_facts(src_reg: Dictionary, dst_reg: Dictionary, cls: String, src_status: String, dst_status: String, plan: Array, age_bucket: int, kind: String, reason: String, date: Dictionary, include_to_region: bool) -> Array:
	var src_cohort: Dictionary = _ensure_cohort(src_reg, cls, src_status)
	var dst_existing: Dictionary = _find_cohort(dst_reg, cls, dst_status)
	var dst_was_empty: bool = dst_existing.is_empty() or _cohort_population(dst_existing) == 0
	var dst_cohort: Dictionary = _ensure_cohort(dst_reg, cls, dst_status)
	for entry in plan:
		var sex: String = str(entry["sex"])
		var q: int = int(entry["qty"])
		if q <= 0:
			continue
		src_cohort[sex + "_age_counts"][age_bucket] = int(src_cohort[sex + "_age_counts"][age_bucket]) - q
		dst_cohort[sex + "_age_counts"][age_bucket] = int(dst_cohort[sex + "_age_counts"][age_bucket]) + q
	_after_move(src_cohort, dst_cohort, dst_was_empty)
	var facts: Array = []
	for entry in plan:
		var q2: int = int(entry["qty"])
		if q2 <= 0:
			continue
		var raw_fact: Dictionary = {}
		if include_to_region:
			raw_fact = {
				"kind": kind,
				"date": date,
				"region_id": str(src_reg["id"]),
				"to_region_id": str(dst_reg["id"]),
				"class_id": cls,
				"status": src_status,
				"sex": str(entry["sex"]),
				"age_bucket": age_bucket,
				"qty": q2,
				"reason": reason,
			}
		else:
			raw_fact = {
				"kind": kind,
				"date": date,
				"region_id": str(src_reg["id"]),
				"class_id": cls,
				"from_status": src_status,
				"to_status": dst_status,
				"sex": str(entry["sex"]),
				"age_bucket": age_bucket,
				"qty": q2,
				"reason": reason,
			}
		facts.append(_append_fact(raw_fact))
	return facts


func _txn_transfer(txn: Dictionary, year: int, month: int, day: int) -> Dictionary:
	var allowed: Array = ["kind", "from_region", "to_region", "class_id", "class", "age_bucket", "status", "sex", "qty", "reason"]
	var ferr: String = _validate_fields(txn, allowed, ["kind", "from_region", "to_region", "age_bucket", "qty"], "transfer_people")
	if ferr != "":
		return _fail("INVALID_ARGUMENT", ferr)
	var cr: Dictionary = _extract_class(txn)
	if not bool(cr["ok"]):
		return _fail("UNKNOWN_CLASS", str(cr["error"]))
	var cls: String = str(cr["class_id"])
	if cls == "refugees":
		return _fail("INVALID_STATUS", "refugees 的跨地区转移需使用对应流民事务，W3-01 占位不支持普通 transfer")
	var from_check: Dictionary = _check_region(txn["from_region"])
	if not bool(from_check["ok"]):
		return from_check
	var to_check: Dictionary = _check_region(txn["to_region"])
	if not bool(to_check["ok"]):
		return to_check
	var from_id: String = str(txn["from_region"])
	var to_id: String = str(txn["to_region"])
	if from_id == to_id:
		return _fail("SAME_REGION_TRANSFER", "迁出与迁入地区不能相同")
	if not ValueUtils.is_integral(txn["age_bucket"]):
		return _fail("INVALID_AGE_BUCKET", "age_bucket 必须为整数")
	var age_bucket: int = int(txn["age_bucket"])
	if age_bucket < 0 or age_bucket > 60:
		return _fail("INVALID_AGE_BUCKET", "age_bucket 必须在 0..60")
	if not ValueUtils.is_integral(txn["qty"]) or int(txn["qty"]) <= 0 or int(txn["qty"]) > MAX_FACT_VALUE:
		return _fail("INVALID_QUANTITY", "qty 必须为 1..%d 的整数" % MAX_FACT_VALUE)
	var qty: int = int(txn["qty"])
	var status: String = "regular"
	if txn.has("status"):
		if typeof(txn["status"]) != TYPE_STRING:
			return _fail("INVALID_STATUS", "status 必须为字符串")
		status = str(txn["status"])
	if status != "regular":
		return _fail("INVALID_STATUS", "W3-01 transfer_people 仅支持在籍(regular)人口；隐附走 hidden_attachment，流民主流程由 W3-05 驱动")
	if not _cohort_pair_valid(cls, status):
		return _fail("INVALID_STATUS", "class=%s 不允许 status=%s" % [cls, status])
	var sex: String = "any"
	if txn.has("sex"):
		if typeof(txn["sex"]) != TYPE_STRING or not ["male", "female", "any"].has(str(txn["sex"])):
			return _fail("INVALID_SEX", "sex 必须为 male/female/any")
		sex = str(txn["sex"])
	var rr: Dictionary = _extract_reason(txn, "transfer")
	if not bool(rr["ok"]):
		return _fail("INVALID_ARGUMENT", str(rr["error"]))
	var reason: String = str(rr["reason"])
	var src_reg: Dictionary = _state["regions"][from_id]
	var dst_reg: Dictionary = _state["regions"][to_id]
	var src: Dictionary = _find_cohort(src_reg, cls, status)
	if src.is_empty():
		return _fail("INSUFFICIENT_POPULATION", "迁出 cohort 不存在")
	var plan_res: Dictionary = _plan_move(src, sex, age_bucket, qty)
	if not bool(plan_res["ok"]):
		return _fail("INSUFFICIENT_POPULATION", str(plan_res["error"]))
	var hh_err: String = _household_move_error(src, _find_cohort(dst_reg, cls, status), qty)
	if hh_err != "":
		return _fail("INSUFFICIENT_HOUSEHOLDS", hh_err)
	var facts: Array = _apply_move_and_facts(src_reg, dst_reg, cls, status, status, plan_res["plan"], age_bucket, "transfer", reason, _date_dict(year, month, day), true)
	return _ok(facts)


func _txn_hidden(txn: Dictionary, year: int, month: int, day: int) -> Dictionary:
	var allowed: Array = ["kind", "region_id", "class_id", "class", "age_bucket", "qty", "sex", "direction", "reason"]
	var ferr: String = _validate_fields(txn, allowed, ["kind", "region_id", "age_bucket", "qty", "direction"], "hidden_attachment")
	if ferr != "":
		return _fail("INVALID_ARGUMENT", ferr)
	var rc: Dictionary = _check_region(txn["region_id"])
	if not bool(rc["ok"]):
		return rc
	var cr: Dictionary = _extract_class(txn)
	if not bool(cr["ok"]):
		return _fail("UNKNOWN_CLASS", str(cr["error"]))
	var cls: String = str(cr["class_id"])
	if cls == "refugees":
		return _fail("INVALID_CLASS_FOR_HIDDEN", "refugees 不可作隐户依附")
	if not ValueUtils.is_integral(txn["age_bucket"]):
		return _fail("INVALID_AGE_BUCKET", "age_bucket 必须为整数")
	var age_bucket: int = int(txn["age_bucket"])
	if age_bucket < 0 or age_bucket > 60:
		return _fail("INVALID_AGE_BUCKET", "age_bucket 必须在 0..60")
	if not ValueUtils.is_integral(txn["qty"]) or int(txn["qty"]) <= 0 or int(txn["qty"]) > MAX_FACT_VALUE:
		return _fail("INVALID_QUANTITY", "qty 必须为 1..%d 的整数" % MAX_FACT_VALUE)
	var qty: int = int(txn["qty"])
	var direction: String = ""
	if typeof(txn["direction"]) == TYPE_STRING:
		direction = str(txn["direction"])
	if not ["attach", "return"].has(direction):
		return _fail("INVALID_DIRECTION", "direction 必须为 attach 或 return")
	var sex: String = "any"
	if txn.has("sex"):
		if typeof(txn["sex"]) != TYPE_STRING or not ["male", "female", "any"].has(str(txn["sex"])):
			return _fail("INVALID_SEX", "sex 必须为 male/female/any")
		sex = str(txn["sex"])
	var rr: Dictionary = _extract_reason(txn, "hidden_attach" if direction == "attach" else "hidden_return")
	if not bool(rr["ok"]):
		return _fail("INVALID_ARGUMENT", str(rr["error"]))
	var reason: String = str(rr["reason"])
	var rid: String = str(txn["region_id"])
	var reg: Dictionary = _state["regions"][rid]
	var src_status: String = "regular" if direction == "attach" else "hidden"
	var dst_status: String = "hidden" if direction == "attach" else "regular"
	var fact_kind: String = "hidden" if direction == "attach" else "return"
	var src: Dictionary = _find_cohort(reg, cls, src_status)
	if src.is_empty():
		return _fail("INSUFFICIENT_POPULATION", "来源 cohort 不存在")
	var plan_res: Dictionary = _plan_move(src, sex, age_bucket, qty)
	if not bool(plan_res["ok"]):
		return _fail("INSUFFICIENT_POPULATION", str(plan_res["error"]))
	var hh_err: String = _household_move_error(src, _find_cohort(reg, cls, dst_status), qty)
	if hh_err != "":
		return _fail("INSUFFICIENT_HOUSEHOLDS", hh_err)
	var facts: Array = _apply_move_and_facts(reg, reg, cls, src_status, dst_status, plan_res["plan"], age_bucket, fact_kind, reason, _date_dict(year, month, day), false)
	return _ok(facts)


func apply_transaction(txn: Variant, year: int, month: int, day: int) -> Dictionary:
	# 日期校验先于任何分派/游标/状态改动：非法日期不能写出自身快照无法恢复的状态。
	var date_err: String = _write_date_error(year, month, day)
	if date_err != "":
		return _fail("INVALID_DATE", date_err)
	if typeof(txn) != TYPE_DICTIONARY:
		return _fail("INVALID_TRANSACTION", "事务必须为字典")
	var t: Dictionary = txn as Dictionary
	if not t.has("kind") or typeof(t["kind"]) != TYPE_STRING:
		return _fail("UNKNOWN_TRANSACTION_KIND", "事务缺少字符串 kind")
	var period_err: String = _write_period_error(year, month)
	if period_err != "":
		return _fail("STALE_LABOR_MONTH", period_err)
	if _schema_version == 2:
		var kind_v2: String = str(t["kind"])
		if kind_v2 == "sow":
			return _txn_sow(t, year, month, day)
		if kind_v2 == "harvest":
			return _txn_harvest(t, year, month, day)
		if kind_v2 == "set_fallow":
			return _txn_set_fallow(t, year, month, day)
	match str(t["kind"]):
		"labor_allocate":
			return _txn_labor_allocate(t, year, month, day)
		"transfer_people":
			return _txn_transfer(t, year, month, day)
		"hidden_attachment":
			return _txn_hidden(t, year, month, day)
		_:
			return _fail("UNKNOWN_TRANSACTION_KIND", "未支持事务类型：%s" % str(t["kind"]))


## 文档 §5 命名的内核便利入口：日期默认取该地区当前 labor_month（日=1）；
# 会话门面会用真实时钟日调用 apply_transaction，这里是直接调用内核时的等价入口。
func request_labor_allocation(region_id: Variant, demands: Array, year: Variant = null, month: Variant = null, day: int = 1) -> Dictionary:
	var rc: Dictionary = _check_region(region_id)
	if not bool(rc["ok"]):
		return rc
	var lm: Dictionary = _state["regions"][str(region_id)]["labor_month"]
	var y: int = int(lm["year"]) if year == null else int(year)
	var m: int = int(lm["month"]) if month == null else int(month)
	return apply_transaction({"kind": "labor_allocate", "region_id": region_id, "demands": demands}, y, m, day)


func transfer_people(from_region: Variant, to_region: Variant, class_id: Variant, age_bucket: Variant, qty: Variant, sex: String = "any", reason: String = "transfer", status: String = "regular", year: Variant = null, month: Variant = null, day: int = 1) -> Dictionary:
	var y: int = -770
	var m: int = 1
	var ids: Array = _active_region_ids()
	if not ids.is_empty():
		var lm: Dictionary = _state["regions"][str(ids[0])]["labor_month"]
		y = int(lm["year"])
		m = int(lm["month"])
	if year != null:
		y = int(year)
	if month != null:
		m = int(month)
	return apply_transaction({
		"kind": "transfer_people", "from_region": from_region, "to_region": to_region,
		"class_id": class_id, "age_bucket": age_bucket, "qty": qty, "sex": sex,
		"reason": reason, "status": status,
	}, y, m, day)


# ============================================================ year-end population
func _idempotency_key(year: int, month: int) -> String:
	return "year_end_population|%s|all_regions|%d|%d" % [active_nation_id(), year, month]


func _carry_set(key: String, value: int) -> void:
	if value == 0:
		_remainder_carries.erase(key)
	else:
		_remainder_carries[key] = value


func year_end_population(year: int, month: int, day: int) -> Dictionary:
	var date_err: String = _write_date_error(year, month, day)
	if date_err != "":
		return _fail("INVALID_DATE", date_err)
	var idem_key: String = _idempotency_key(year, month)
	if _idempotency_keys.has(idem_key):
		return {"ok": true, "code": "OK", "message": "", "facts": [], "already_applied": true}
	var period_err: String = _write_period_error(year, month)
	if period_err != "":
		return _fail("STALE_LABOR_MONTH", period_err)
	var date: Dictionary = _date_dict(year, month, day)
	var rid_list: Array = _ordered_region_ids()
	var birth_pending: Array = []
	var new_facts: Array = []

	# A. births (on year-start population; newborns do not die/age in the same year-end)
	for rid in rid_list:
		var reg: Dictionary = _state["regions"][rid]
		for cohort in _ordered_cohorts(reg):
			var cls: String = str(cohort["class_id"])
			var st: String = str(cohort["status"])
			var fertile: int = 0
			var fa: Array = cohort["female_age_counts"]
			for age in range(int(_params["fertile_age_min"]), int(_params["fertile_age_max"]) + 1):
				fertile += int(fa[age])
			if fertile <= 0:
				continue
			var eff_rate: int = _mul_bp(int(_params["fertility_bp_by_class"][cls]), int(_params["fertility_health_bp"]))
			var carry_key: String = "birth|%s|%s|%s" % [rid, cls, st]
			var raw: int = fertile * eff_rate + int(_remainder_carries.get(carry_key, 0))
			var total_births: int = raw / MUL_BP_DENOM
			_carry_set(carry_key, raw % MUL_BP_DENOM)
			var sex_key: String = "birth_sex|%s|%s|%s" % [rid, cls, st]
			var male_raw: int = total_births * int(_params["birth_male_bp"]) + int(_remainder_carries.get(sex_key, 0))
			var male_births: int = male_raw / MUL_BP_DENOM
			_carry_set(sex_key, male_raw % MUL_BP_DENOM)
			var female_births: int = total_births - male_births
			if male_births < 0 or female_births < 0:
				return _fail("INTERNAL_BIRTH_ERROR", "出生性别分配异常")
			birth_pending.append({"cohort": cohort, "male": male_births, "female": female_births})
			if male_births > 0:
				new_facts.append(_append_fact({"kind": "birth", "date": date, "region_id": rid, "class_id": cls, "status": st, "sex": "male", "age_bucket": 0, "qty": male_births, "reason": "year_end_birth"}))
			if female_births > 0:
				new_facts.append(_append_fact({"kind": "birth", "date": date, "region_id": rid, "class_id": cls, "status": st, "sex": "female", "age_bucket": 0, "qty": female_births, "reason": "year_end_birth"}))

	# B. deaths (on year-start population; newborns excluded)
	for rid in rid_list:
		var reg: Dictionary = _state["regions"][rid]
		for cohort in _ordered_cohorts(reg):
			var cls: String = str(cohort["class_id"])
			var st: String = str(cohort["status"])
			for sex in ["male", "female"]:
				var arr: Array = cohort[sex + "_age_counts"]
				# 上一年 59 岁并入 60+ 时带来的余数单独缓存在 pending60 键中（每个键仍严格 0..9999）。
				# 本岁末 60+ 的死亡递推把它与 60+ 原余数合并进同一个分子后统一取整；
				# 不提前扣人、不丢失后续死亡，也不制造 >9999bp 的非法余数。
				var pending60_key: String = "death_pending60|%s|%s|%s|%s" % [rid, cls, st, sex]
				var pending60: int = int(_remainder_carries.get(pending60_key, 0))
				if pending60 > 0:
					_carry_set(pending60_key, 0)
				for age in range(AGE_BUCKETS):
					var count: int = int(arr[age])
					if count <= 0:
						continue
					var base_rate: int = int(_params["mortality_bp_by_sex"][sex][age])
					var eff_rate: int = _mul_bp(base_rate, int(_params["mortality_class_bp"][cls]))
					var carry_key: String = "death|%s|%s|%s|%s|%d" % [rid, cls, st, sex, age]
					var carry_in: int = int(_remainder_carries.get(carry_key, 0))
					if age == 60:
						carry_in += pending60
					var raw: int = count * eff_rate + carry_in
					var deaths: int = raw / MUL_BP_DENOM
					if deaths > count:
						return _fail("INTERNAL_DEATH_ERROR", "死亡数超过存量")
					_carry_set(carry_key, raw % MUL_BP_DENOM)
					if deaths > 0:
						arr[age] = count - deaths
						new_facts.append(_append_fact({"kind": "death", "date": date, "region_id": rid, "class_id": cls, "status": st, "sex": sex, "age_bucket": age, "qty": deaths, "reason": "year_end_death"}))

	# C. age advance (after deaths, before adding newborns)
	for rid in rid_list:
		var reg: Dictionary = _state["regions"][rid]
		for cohort in _ordered_cohorts(reg):
			var cls: String = str(cohort["class_id"])
			var st: String = str(cohort["status"])
			for sex in ["male", "female"]:
				var arr: Array = cohort[sex + "_age_counts"]
				# 死亡余数随存活者的桶迁移，跨年不丢失；无人口/无存活者的空桶清除余数。
				var old_carries: Dictionary = {}
				var carry_prefix: String = "death|%s|%s|%s|%s|" % [rid, cls, st, sex]
				for age in range(AGE_BUCKETS):
					var old_val: int = int(_remainder_carries.get(carry_prefix + str(age), 0))
					if old_val != 0:
						old_carries[age] = old_val
					_carry_set(carry_prefix + str(age), 0)
				var next_arr: Array = []
				for age in range(AGE_BUCKETS):
					next_arr.append(int(arr[age]))
				for age in range(AGE_BUCKETS - 1):
					var moved: int = int(arr[age])
					if moved <= 0:
						continue
					var to_bucket: int = age + 1
					next_arr[age] -= moved
					next_arr[to_bucket] += moved
					if age < 59 and old_carries.has(age):
						_carry_set(carry_prefix + str(to_bucket), int(old_carries[age]))
					new_facts.append(_append_fact({"kind": "age_move", "date": date, "region_id": rid, "class_id": cls, "status": st, "sex": sex, "age_bucket": age, "to_bucket": to_bucket, "qty": moved, "reason": "year_end_age_advance"}))
				# 原 60+ 存活者的余数留在 60+ 常规键；59 岁存活者进入 60+ 的余数存入待合并键。
				# 两个键各自保持 0..9999；下一年 B 段把两者相加后统一按 60+ 死亡率递推取整。
				if int(arr[60]) > 0 and old_carries.has(60):
					_carry_set(carry_prefix + "60", int(old_carries[60]))
				if int(arr[59]) > 0 and old_carries.has(59):
					_carry_set("death_pending60|%s|%s|%s|%s" % [rid, cls, st, sex], int(old_carries[59]))
				cohort[sex + "_age_counts"] = next_arr

	# D. add newborns (age 0, neither died nor aged in this year)
	for item in birth_pending:
		var cohort: Dictionary = item["cohort"]
		cohort["male_age_counts"][0] = int(cohort["male_age_counts"][0]) + int(item["male"])
		cohort["female_age_counts"][0] = int(cohort["female_age_counts"][0]) + int(item["female"])

	# E. 户随人走：仅灭绝 cohort 的户数归零；存活 cohort 的户数不得凭空补 1（households 规则表约束）。
	for rid in rid_list:
		var reg: Dictionary = _state["regions"][rid]
		for cohort in reg["cohorts"]:
			if _cohort_population(cohort) == 0:
				cohort["households"] = 0
			elif int(cohort["households"]) < 1:
				return _fail("INTERNAL_HOUSEHOLD_ERROR", "存活 cohort 的户数不得小于 1")

	_idempotency_keys[idem_key] = true
	_next_lot_id = _next_lot_id  # W3-01 尚无批次；保留计数器语义
	return {"ok": true, "code": "OK", "message": "", "facts": new_facts, "already_applied": false}


# ============================================================ checkpoint / snapshot
func checkpoint() -> Dictionary:
	return {
		"state": _state.duplicate(true),
		"ledger_len": _ledger.size(),
		"next_fact_id": _next_fact_id,
		"next_lot_id": _next_lot_id,
		"next_request_id": _next_request_id,
		"idempotency_keys": _idempotency_keys.duplicate(true),
		"remainder_carries": _remainder_carries.duplicate(true),
	}


func restore_checkpoint(cp: Variant) -> Dictionary:
	if typeof(cp) != TYPE_DICTIONARY:
		return {"ok": false, "error": "checkpoint 必须是字典"}
	var c: Dictionary = cp as Dictionary
	for k in ["state", "ledger_len", "next_fact_id", "next_lot_id", "next_request_id", "idempotency_keys", "remainder_carries"]:
		if not c.has(k):
			return {"ok": false, "error": "checkpoint 缺少字段 %s" % k}
	for k in ["ledger_len", "next_fact_id", "next_lot_id", "next_request_id"]:
		if not ValueUtils.is_integral(c[k]):
			return {"ok": false, "error": "checkpoint.%s 必须为整数" % k}
	var ledger_len: int = int(c["ledger_len"])
	if ledger_len < 0 or ledger_len > _ledger.size():
		return {"ok": false, "error": "checkpoint.ledger_len 越界"}
	if typeof(c["state"]) != TYPE_DICTIONARY or typeof(c["idempotency_keys"]) != TYPE_DICTIONARY or typeof(c["remainder_carries"]) != TYPE_DICTIONARY:
		return {"ok": false, "error": "checkpoint 容器类型错误"}
	_state = (c["state"] as Dictionary).duplicate(true)
	_ledger.resize(ledger_len)
	_next_fact_id = int(c["next_fact_id"])
	_next_lot_id = int(c["next_lot_id"])
	_next_request_id = int(c["next_request_id"])
	_idempotency_keys = (c["idempotency_keys"] as Dictionary).duplicate(true)
	_remainder_carries = (c["remainder_carries"] as Dictionary).duplicate(true)
	return {"ok": true, "error": ""}


func snapshot() -> Dictionary:
	return {
		"w3_economy_schema_version": _schema_version,
		"state": _state.duplicate(true),
		"ledger": _ledger.duplicate(true),
		"next_fact_id": _next_fact_id,
		"next_lot_id": _next_lot_id,
		"next_request_id": _next_request_id,
		"idempotency_keys": _idempotency_keys.duplicate(true),
		"remainder_carries": _remainder_carries.duplicate(true),
		"table_hash": _table_hash,
	}


# ============================================================ snapshot validation
static func _has_exact_keys(d: Dictionary, keys: Array) -> bool:
	if d.size() != keys.size():
		return false
	for k in keys:
		if not d.has(k):
			return false
	return true


static func _is_nonempty_str(v: Variant, max_len: int = 128) -> bool:
	return typeof(v) == TYPE_STRING and str(v).strip_edges() != "" and str(v).length() <= max_len


func _check_fact(fact: Variant, expected_id: int) -> String:
	if typeof(fact) != TYPE_DICTIONARY:
		return "ledger[%d] 不是字典" % expected_id
	var f: Dictionary = fact as Dictionary
	if not ValueUtils.is_integral(f.get("fact_id", null)) or int(f["fact_id"]) != expected_id:
		return "ledger[%d].fact_id 必须为连续 %d" % [expected_id, expected_id]
	if typeof(f.get("kind", null)) != TYPE_STRING:
		return "ledger[%d].kind 必须为字符串" % expected_id
	var kind: String = str(f["kind"])
	var date: Variant = f.get("date", null)
	if typeof(date) != TYPE_DICTIONARY:
		return "ledger[%d].date 必须为字典" % expected_id
	var dd: Dictionary = date as Dictionary
	if not _has_exact_keys(dd, ["year", "month", "day"]) or not _is_int_in(dd["year"], -100000, 100000) or not _is_int_in(dd["month"], 1, 12) or not _is_int_in(dd["day"], 1, 30):
		return "ledger[%d].date 非法" % expected_id
	if typeof(f.get("region_id", null)) != TYPE_STRING or not _state["regions"].has(str(f["region_id"])):
		return "ledger[%d].region_id 不属于激活国" % expected_id
	var rid: String = str(f["region_id"])
	if ["sow", "harvest", "fallow_start", "fallow_recovery"].has(kind):
		if _schema_version != 2:
			return "ledger[%d] 未知 kind：%s" % [expected_id, kind]
		return _check_agronomy_fact(f, expected_id, rid, kind)
	match kind:
		"labor_allocation":
			var keys: Array = ["fact_id", "kind", "date", "region_id", "request_id", "use", "demander", "plot_id", "asset_id", "priority", "days_needed", "days_allocated", "shortfall"]
			if not _has_exact_keys(f, keys):
				return "ledger[%d] labor_allocation 字段不符" % expected_id
			if not _is_int_in(f["request_id"], 1, MAX_FACT_VALUE) or typeof(f["use"]) != TYPE_STRING or typeof(f["demander"]) != TYPE_STRING or not _is_int_in(f["priority"], 0, 5):
				return "ledger[%d] labor_allocation 基本字段非法" % expected_id
			var use: String = str(f["use"])
			if not DEMAND_USES.has(use) or not _is_nonempty_str(f["demander"], 64):
				return "ledger[%d] labor_allocation use/demander 非法" % expected_id
			if typeof(f["plot_id"]) != TYPE_STRING or typeof(f["asset_id"]) != TYPE_STRING or str(f["plot_id"]).length() > 64 or str(f["asset_id"]).length() > 64:
				return "ledger[%d] labor_allocation plot_id/asset_id 非法" % expected_id
			if (str(f["plot_id"]) != "" and not _is_nonempty_str(f["plot_id"], 64)) or (str(f["asset_id"]) != "" and not _is_nonempty_str(f["asset_id"], 64)):
				return "ledger[%d] labor_allocation plot_id/asset_id 非法" % expected_id
			var fact_own_err: String = _ownership_error(rid, use, str(f["plot_id"]), str(f["asset_id"]))
			if fact_own_err != "":
				return "ledger[%d] labor_allocation %s" % [expected_id, fact_own_err]
			if not (_params["labor_use_priority_allowed"][use] as Array).has(int(f["priority"])):
				return "ledger[%d] labor_allocation priority 非法" % expected_id
			if not _is_int_in(f["days_needed"], 1, MAX_FACT_VALUE) or not _is_int_in(f["days_allocated"], 0, MAX_FACT_VALUE) or not _is_int_in(f["shortfall"], 0, MAX_FACT_VALUE):
				return "ledger[%d] labor_allocation 数量非法" % expected_id
			if int(f["days_allocated"]) > int(f["days_needed"]) or int(f["shortfall"]) != int(f["days_needed"]) - int(f["days_allocated"]):
				return "ledger[%d] labor_allocation 数量不闭合" % expected_id
		"birth", "death":
			var keys2: Array = ["fact_id", "kind", "date", "region_id", "class_id", "status", "sex", "age_bucket", "qty", "reason"]
			if not _has_exact_keys(f, keys2):
				return "ledger[%d] %s 字段不符" % [expected_id, kind]
			var cls2: String = str(f["class_id"])
			if not _cohort_pair_valid(cls2, str(f["status"])) or typeof(f["sex"]) != TYPE_STRING or not ["male", "female"].has(str(f["sex"])) or not _is_int_in(f["age_bucket"], 0, 60) or not _is_int_in(f["qty"], 1, MAX_FACT_VALUE):
				return "ledger[%d] %s 内容非法" % [expected_id, kind]
			var expect_reason: String = "year_end_birth" if kind == "birth" else "year_end_death"
			if str(f["reason"]) != expect_reason:
				return "ledger[%d] %s reason 不符" % [expected_id, kind]
			if kind == "birth" and int(f["age_bucket"]) != 0:
				return "ledger[%d] birth age_bucket 必须为 0" % expected_id
		"age_move":
			var keys3: Array = ["fact_id", "kind", "date", "region_id", "class_id", "status", "sex", "age_bucket", "to_bucket", "qty", "reason"]
			if not _has_exact_keys(f, keys3):
				return "ledger[%d] age_move 字段不符" % expected_id
			if not _cohort_pair_valid(str(f["class_id"]), str(f["status"])) or typeof(f["sex"]) != TYPE_STRING or not ["male", "female"].has(str(f["sex"])) or not _is_int_in(f["age_bucket"], 0, 59) or not _is_int_in(f["to_bucket"], 1, 60) or not _is_int_in(f["qty"], 1, MAX_FACT_VALUE) or int(f["to_bucket"]) != int(f["age_bucket"]) + 1:
				return "ledger[%d] age_move 内容非法" % expected_id
			if str(f["reason"]) != "year_end_age_advance":
				return "ledger[%d] age_move reason 不符" % expected_id
		"transfer":
			var keys4: Array = ["fact_id", "kind", "date", "region_id", "to_region_id", "class_id", "status", "sex", "age_bucket", "qty", "reason"]
			if not _has_exact_keys(f, keys4):
				return "ledger[%d] transfer 字段不符" % expected_id
			if typeof(f["to_region_id"]) != TYPE_STRING or not _state["regions"].has(str(f["to_region_id"])) or str(f["to_region_id"]) == rid:
				return "ledger[%d] transfer to_region_id 非法" % expected_id
			var cls4: String = str(f["class_id"])
			if cls4 == "refugees" or str(f["status"]) != "regular" or typeof(f["sex"]) != TYPE_STRING or not ["male", "female"].has(str(f["sex"])) or not _is_int_in(f["age_bucket"], 0, 60) or not _is_int_in(f["qty"], 1, MAX_FACT_VALUE) or not _is_nonempty_str(f["reason"]):
				return "ledger[%d] transfer 内容非法" % expected_id
		"hidden", "return":
			var keys5: Array = ["fact_id", "kind", "date", "region_id", "class_id", "from_status", "to_status", "sex", "age_bucket", "qty", "reason"]
			if not _has_exact_keys(f, keys5):
				return "ledger[%d] %s 字段不符" % [expected_id, kind]
			var cls5: String = str(f["class_id"])
			var fs: String = str(f["from_status"])
			var ts: String = str(f["to_status"])
			if cls5 == "refugees" or not (_params["class_ids"] as Array).has(cls5):
				return "ledger[%d] %s class 非法" % [expected_id, kind]
			var ok_pair: bool = (fs == "regular" and ts == "hidden") if kind == "hidden" else (fs == "hidden" and ts == "regular")
			if not ok_pair or typeof(f["sex"]) != TYPE_STRING or not ["male", "female"].has(str(f["sex"])) or not _is_int_in(f["age_bucket"], 0, 60) or not _is_int_in(f["qty"], 1, MAX_FACT_VALUE) or not _is_nonempty_str(f["reason"]):
				return "ledger[%d] %s 内容非法" % [expected_id, kind]
		_:
			return "ledger[%d] 未知 kind：%s" % [expected_id, kind]
	return ""


func _validate_state(state: Variant) -> String:
	if typeof(state) != TYPE_DICTIONARY:
		return "state 必须为字典"
	var st: Dictionary = state as Dictionary
	if not _has_exact_keys(st, ["active_nation_id", "regions"]) or typeof(st["active_nation_id"]) != TYPE_STRING or not EconomyLoader.NATION_IDS.has(str(st["active_nation_id"])):
		return "state.active_nation_id/regions 非法"
	if str(st["active_nation_id"]) != active_nation_id():
		return "state.active_nation_id 与 core 初始化不一致"
	if typeof(st["regions"]) != TYPE_DICTIONARY:
		return "state.regions 必须为字典"
	var regs: Dictionary = st["regions"]
	var expect_rids: Array = _nation_region_ids(active_nation_id())
	if not _has_exact_keys(regs, expect_rids):
		return "state.regions 必须且只能包含激活国 2 个地区"
	for rid in expect_rids:
		var reg: Variant = regs[rid]
		if typeof(reg) != TYPE_DICTIONARY:
			return "state.regions.%s 必须为字典" % rid
		var r: Dictionary = reg as Dictionary
		if not _has_exact_keys(r, ["id", "name", "nation_id", "cohorts", "labor_month", "labor_archive", "labor_raw_basis"]):
			return "state.regions.%s 字段不符" % rid
		if not _is_int_in(r["labor_raw_basis"], 0, MAX_LABOR_DAYS):
			return "state.regions.%s.labor_raw_basis 非法" % rid
		if str(r["id"]) != rid or str(r["nation_id"]) != active_nation_id() or not _is_nonempty_str(r["name"], 64):
			return "state.regions.%s 身份字段非法" % rid
		if typeof(r["cohorts"]) != TYPE_ARRAY or (r["cohorts"] as Array).size() < 7 or (r["cohorts"] as Array).size() > 21:
			return "state.regions.%s.cohorts 数量非法" % rid
		var seen_pairs: Dictionary = {}
		var seen_classes: Dictionary = {}
		for c in r["cohorts"]:
			if typeof(c) != TYPE_DICTIONARY:
				return "region %s cohort 必须为字典" % rid
			var co: Dictionary = c as Dictionary
			if not _has_exact_keys(co, ["class_id", "status", "households", "male_age_counts", "female_age_counts"]):
				return "region %s cohort 字段不符" % rid
			var cls: String = str(co["class_id"])
			var cst: String = str(co["status"])
			if not _cohort_pair_valid(cls, cst):
				return "region %s cohort class/status 非法：%s|%s" % [rid, cls, cst]
			var pair: String = cls + "|" + cst
			if seen_pairs.has(pair):
				return "region %s cohort 重复：%s" % [rid, pair]
			seen_pairs[pair] = true
			seen_classes[cls] = true
			if not _is_int_in(co["households"], 0, 9007199254740992):
				return "region %s cohort households 非法" % rid
			var pop: int = 0
			for sex in ["male", "female"]:
				var arr: Variant = co[sex + "_age_counts"]
				if typeof(arr) != TYPE_ARRAY or (arr as Array).size() != AGE_BUCKETS:
					return "region %s cohort %s_age_counts 必须为 61 桶数组" % [rid, sex]
				for age in range(AGE_BUCKETS):
					if not _is_int_in(arr[age], 0, 1000000000):
						return "region %s cohort %s_age_counts[%d] 非法" % [rid, sex, age]
					pop += int(arr[age])
			var hh: int = int(co["households"])
			if pop == 0 and hh != 0:
				return "region %s cohort %s 0 人口 households 必须为 0" % [rid, pair]
			if pop > 0 and hh < 1:
				return "region %s cohort %s 人口>0 households 必须≥1" % [rid, pair]
		for cls2 in _params["class_ids"]:
			if not seen_classes.has(str(cls2)):
				return "region %s 缺少 class %s cohort" % [rid, str(cls2)]
		var lerr: String = _validate_labor_month(r["labor_month"], rid, r)
		if lerr != "":
			return lerr
		var aerr: String = _validate_labor_archive(r["labor_archive"], rid, int(r["labor_month"]["year"]), int(r["labor_month"]["month"]))
		if aerr != "":
			return aerr
		if (r["labor_archive"] as Array).size() + (r["labor_month"]["demands"] as Array).size() > MAX_LABOR_HISTORY_ENTRIES:
			return "region %s labor_archive 与 labor_month.demands 合计条数过多（上限 %d）" % [rid, MAX_LABOR_HISTORY_ENTRIES]
	return ""


func _validate_labor_month(lm: Variant, rid: String, reg: Dictionary) -> String:
	if typeof(lm) != TYPE_DICTIONARY:
		return "region %s labor_month 必须为字典" % rid
	var l: Dictionary = lm as Dictionary
	var keys: Array = ["year", "month", "raw_days", "available_days", "allocated_by_use", "remaining_days", "non_agri_placeholder_days", "demands"]
	if not _has_exact_keys(l, keys):
		return "region %s labor_month 字段不符" % rid
	if not _is_int_in(l["year"], -100000, 100000) or not _is_int_in(l["month"], 1, 12):
		return "region %s labor_month 年月非法" % rid
	for k in ["raw_days", "available_days", "remaining_days"]:
		if not _is_int_in(l[k], 0, MAX_LABOR_DAYS):
			return "region %s labor_month.%s 非法" % [rid, k]
	if int(l["raw_days"]) != int(reg["labor_raw_basis"]):
		return "region %s labor_month.raw_days 与月初劳工基准 labor_raw_basis 不符" % rid
	var month: int = int(l["month"])
	if int(l["available_days"]) != _mul_bp(int(l["raw_days"]), int(_params["season_bp_by_month"][month - 1])):
		return "region %s labor_month available_days 与 raw×season 不符" % rid
	if typeof(l["allocated_by_use"]) != TYPE_DICTIONARY or not _has_exact_keys(l["allocated_by_use"], USE_KEYS):
		return "region %s labor_month.allocated_by_use 非法" % rid
	var ab: Dictionary = l["allocated_by_use"]
	for use in USE_KEYS:
		if not _is_int_in(ab[use], 0, MAX_LABOR_DAYS):
			return "region %s labor_month.allocated_by_use.%s 非法" % [rid, use]
	var dom_expected: int = _mul_bp(int(l["available_days"]), int(_params["domestic_bp"]))
	if int(ab["domestic"]) != dom_expected:
		return "region %s labor_month domestic 预留与参数不符" % rid
	if typeof(l["non_agri_placeholder_days"]) != TYPE_DICTIONARY or not _has_exact_keys(l["non_agri_placeholder_days"], QUOTA_CLASS_KEYS):
		return "region %s labor_month non_agri_placeholder_days 非法" % rid
	var quota: Dictionary = _params["non_agri_quota_days_by_nation"][active_nation_id()]
	for k in QUOTA_CLASS_KEYS:
		if not _is_int_in(l["non_agri_placeholder_days"][k], 0, 1000000000) or int(l["non_agri_placeholder_days"][k]) != int(quota[k]):
			return "region %s labor_month placeholder 与配额表不符" % rid
	if typeof(l["demands"]) != TYPE_ARRAY:
		return "region %s labor_month.demands 必须为数组" % rid
	var demands: Array = l["demands"]
	if demands.size() > MAX_LABOR_HISTORY_ENTRIES:
		return "region %s labor_month.demands 条数过多（上限 %d）" % [rid, MAX_LABOR_HISTORY_ENTRIES]
	var seen_req: Dictionary = {}
	var sum_by_use: Dictionary = {}
	for use in USE_KEYS:
		sum_by_use[use] = 0
	var sum_allocated: int = int(ab["domestic"])
	for d in demands:
		if typeof(d) != TYPE_DICTIONARY:
			return "region %s labor_month.demands 元素必须为字典" % rid
		var de: Dictionary = d as Dictionary
		for rk in ["request_id", "date", "demander", "use", "priority", "days_needed", "days_allocated", "shortfall"]:
			if not de.has(rk):
				return "region %s labor_month.demands 字段不符" % rid
		for dk in de.keys():
			if not ["request_id", "date", "demander", "use", "priority", "days_needed", "days_allocated", "shortfall", "plot_id", "asset_id"].has(str(dk)):
				return "region %s labor_month.demands 字段不符" % rid
		var de_date: Variant = de["date"]
		if typeof(de_date) != TYPE_DICTIONARY:
			return "region %s labor_month.demands date 必须为字典" % rid
		var ddate: Dictionary = de_date as Dictionary
		if not _has_exact_keys(ddate, ["year", "month", "day"]) or not _is_int_in(ddate["year"], -100000, 100000) or not _is_int_in(ddate["month"], 1, 12) or not _is_int_in(ddate["day"], 1, 30):
			return "region %s labor_month.demands date 非法" % rid
		if int(ddate["year"]) != int(l["year"]) or int(ddate["month"]) != int(l["month"]):
			return "region %s labor_month.demands date 与 labor_month 年月不符" % rid
		for opt in ["plot_id", "asset_id"]:
			if de.has(opt) and not _is_nonempty_str(de[opt], 64):
				return "region %s labor_month.demands %s 非法" % [rid, opt]
		if typeof(de["use"]) != TYPE_STRING or not DEMAND_USES.has(str(de["use"])):
			return "region %s labor_month.demands use 非法" % rid
		var demand_own_err: String = _ownership_error(rid, str(de["use"]), str(de.get("plot_id", "")), str(de.get("asset_id", "")))
		if demand_own_err != "":
			return "region %s labor_month.demands %s" % [rid, demand_own_err]
		if not de.has("request_id") or not de.has("demander") or not de.has("use") or not de.has("priority") or not de.has("days_needed") or not de.has("days_allocated") or not de.has("shortfall"):
			return "region %s labor_month.demands 字段不符" % rid
		if not _is_int_in(de["request_id"], 1, MAX_FACT_VALUE) or seen_req.has(int(de["request_id"])):
			return "region %s labor_month.demands request_id 非法或重复" % rid
		seen_req[int(de["request_id"])] = true
		if typeof(de["use"]) != TYPE_STRING or not DEMAND_USES.has(str(de["use"])):
			return "region %s labor_month.demands use 非法" % rid
		var use2: String = str(de["use"])
		if not _is_nonempty_str(de["demander"], 64) or not _is_int_in(de["priority"], 0, 5):
			return "region %s labor_month.demands demander/priority 非法" % rid
		if not (_params["labor_use_priority_allowed"][use2] as Array).has(int(de["priority"])):
			return "region %s labor_month.demands priority 与该 use 不符" % rid
		if not _is_int_in(de["days_needed"], 1, MAX_FACT_VALUE) or not _is_int_in(de["days_allocated"], 0, MAX_FACT_VALUE) or not _is_int_in(de["shortfall"], 0, MAX_FACT_VALUE):
			return "region %s labor_month.demands 数量非法" % rid
		if int(de["days_allocated"]) > int(de["days_needed"]) or int(de["shortfall"]) != int(de["days_needed"]) - int(de["days_allocated"]):
			return "region %s labor_month.demands 数量不闭合" % rid
		sum_by_use[use2] = int(sum_by_use[use2]) + int(de["days_allocated"])
		sum_allocated += int(de["days_allocated"])
	for use in USE_KEYS:
		if use == "domestic":
			# domestic 是自动预留底线；不得出现在 demands 中，其值已与参数核对。
			if int(sum_by_use[use]) != 0:
				return "region %s labor_month.demands 不得包含 domestic" % rid
			continue
		if int(ab[use]) != int(sum_by_use[use]):
			return "region %s labor_month.allocated_by_use.%s 与 demands 不符" % [rid, use]
	if sum_allocated + int(l["remaining_days"]) != int(l["available_days"]):
		return "region %s labor_month 可用工日恒等式不成立" % rid
	return ""


func _validate_labor_archive(arch: Variant, rid: String, cache_year: int, cache_month: int) -> String:
	if typeof(arch) != TYPE_ARRAY:
		return "region %s labor_archive 必须为数组" % rid
	var arr: Array = arch as Array
	if arr.size() > MAX_LABOR_HISTORY_ENTRIES:
		return "region %s labor_archive 条数过多（上限 %d）" % [rid, MAX_LABOR_HISTORY_ENTRIES]
	var archive_ym: int = cache_year * 12 + cache_month
	var seen_req: Dictionary = {}
	for i in range(arr.size()):
		if typeof(arr[i]) != TYPE_DICTIONARY:
			return "region %s labor_archive[%d] 必须为字典" % [rid, i]
		var de: Dictionary = arr[i] as Dictionary
		for rk in ["request_id", "date", "demander", "use", "priority", "days_needed", "days_allocated", "shortfall"]:
			if not de.has(rk):
				return "region %s labor_archive[%d] 字段不符" % [rid, i]
		for dk in de.keys():
			if not ["request_id", "date", "demander", "use", "priority", "days_needed", "days_allocated", "shortfall", "plot_id", "asset_id"].has(str(dk)):
				return "region %s labor_archive[%d] 字段不符" % [rid, i]
		if typeof(de["date"]) != TYPE_DICTIONARY:
			return "region %s labor_archive[%d] date 必须为字典" % [rid, i]
		var dd: Dictionary = de["date"] as Dictionary
		if not _has_exact_keys(dd, ["year", "month", "day"]) or not _is_int_in(dd["year"], -100000, 100000) or not _is_int_in(dd["month"], 1, 12) or not _is_int_in(dd["day"], 1, 30):
			return "region %s labor_archive[%d] date 非法" % [rid, i]
		if int(dd["year"]) * 12 + int(dd["month"]) >= archive_ym:
			return "region %s labor_archive[%d] date 必须早于当前缓存月的自然月" % [rid, i]
		for opt in ["plot_id", "asset_id"]:
			if de.has(opt) and not _is_nonempty_str(de[opt], 64):
				return "region %s labor_archive[%d] %s 非法" % [rid, i, opt]
		if typeof(de["use"]) != TYPE_STRING or not DEMAND_USES.has(str(de["use"])):
			return "region %s labor_archive[%d] use 非法" % [rid, i]
		var use: String = str(de["use"])
		var own_err: String = _ownership_error(rid, use, str(de.get("plot_id", "")), str(de.get("asset_id", "")))
		if own_err != "":
			return "region %s labor_archive[%d] %s" % [rid, i, own_err]
		if not _is_int_in(de["request_id"], 1, MAX_FACT_VALUE) or seen_req.has(int(de["request_id"])):
			return "region %s labor_archive request_id 非法或重复" % rid
		seen_req[int(de["request_id"])] = true
		if not _is_nonempty_str(de["demander"], 64) or not _is_int_in(de["priority"], 0, 5):
			return "region %s labor_archive[%d] demander/priority 非法" % [rid, i]
		if not (_params["labor_use_priority_allowed"][use] as Array).has(int(de["priority"])):
			return "region %s labor_archive[%d] priority 与 use 不符" % [rid, i]
		if not _is_int_in(de["days_needed"], 1, MAX_FACT_VALUE) or not _is_int_in(de["days_allocated"], 0, MAX_FACT_VALUE) or not _is_int_in(de["shortfall"], 0, MAX_FACT_VALUE):
			return "region %s labor_archive[%d] 数量非法" % [rid, i]
		if int(de["days_allocated"]) > int(de["days_needed"]) or int(de["shortfall"]) != int(de["days_needed"]) - int(de["days_allocated"]):
			return "region %s labor_archive[%d] 数量不闭合" % [rid, i]
		if i > 0:
			var prev: Dictionary = arr[i - 1] as Dictionary
			var pd: Dictionary = prev["date"] as Dictionary
			var prev_ym: int = int(pd["year"]) * 12 + int(pd["month"])
			var cur_ym: int = int(dd["year"]) * 12 + int(dd["month"])
			if cur_ym < prev_ym:
				return "region %s labor_archive[%d] 未按封账月份升序" % [rid, i]
			if cur_ym == prev_ym and _demand_less(de, prev):
				return "region %s labor_archive[%d] 同月历史未按固定顺序（priority→plot_id→asset_id→request_id）" % [rid, i]
	return ""


func _demand_less(a: Dictionary, b: Dictionary) -> bool:
	if int(a["priority"]) != int(b["priority"]):
		return int(a["priority"]) < int(b["priority"])
	if str(a.get("plot_id", "")) != str(b.get("plot_id", "")):
		return str(a.get("plot_id", "")) < str(b.get("plot_id", ""))
	if str(a.get("asset_id", "")) != str(b.get("asset_id", "")):
		return str(a.get("asset_id", "")) < str(b.get("asset_id", ""))
	return int(a["request_id"]) < int(b["request_id"])


func _same_demand_fact(d: Dictionary, f: Dictionary) -> bool:
	if int(d["request_id"]) != int(f["request_id"]):
		return false
	var dd: Dictionary = d["date"] as Dictionary
	var fd: Dictionary = f["date"] as Dictionary
	if int(dd["year"]) != int(fd["year"]) or int(dd["month"]) != int(fd["month"]) or int(dd["day"]) != int(fd["day"]):
		return false
	if str(d["use"]) != str(f["use"]) or str(d["demander"]) != str(f["demander"]):
		return false
	if str(d.get("plot_id", "")) != str(f["plot_id"]) or str(d.get("asset_id", "")) != str(f["asset_id"]):
		return false
	if int(d["priority"]) != int(f["priority"]) or int(d["days_needed"]) != int(f["days_needed"]):
		return false
	if int(d["days_allocated"]) != int(f["days_allocated"]) or int(d["shortfall"]) != int(f["shortfall"]):
		return false
	return true


func _validate_labor_ledger_consistency(expected_year: int, expected_month: int, expected_day: int) -> String:
	# 账本与状态必须逐条全字段对账：
	# - 全部 labor_allocation 事实按 request_id 唯一、连续占用到 next_request_id-1；
	# - 当前 labor_month.demands 对应同月事实，且按 priority→plot_id→asset_id→request_id 固定顺序；
	# - 已结账月份的 demands 永久封存在 labor_archive，仍逐条对账，不允许历史事实改写、伪造或脱锚；
	# - 一切 demand/事实日期不得晚于 W1 真实时钟（快照不能声明未来已分配）；
	# - 对账只证明快照内部一致，不提供密码学签名/防止同时整体重写 state 与 ledger。
	var now_serial: int = expected_year * 372 + expected_month * 31 + expected_day
	var facts_by_req: Dictionary = {}
	for fact in _ledger:
		if str(fact["kind"]) != "labor_allocation":
			continue
		var req_f: int = int(fact["request_id"])
		if facts_by_req.has(req_f):
			return "ledger labor_allocation request_id=%d 重复" % req_f
		facts_by_req[req_f] = fact
	var demands_seen: Dictionary = {}
	var matched: Dictionary = {}
	for rid in _ordered_region_ids():
		var reg: Dictionary = _state["regions"][rid]
		var lm: Dictionary = reg["labor_month"]
		var cache_ym: int = int(lm["year"]) * 12 + int(lm["month"])
		var demands: Array = lm["demands"]
		for di in range(demands.size()):
			var d: Dictionary = demands[di]
			if di > 0 and _demand_less(d, demands[di - 1]):
				return "state.regions.%s labor_month.demands 未按固定顺序（priority→plot_id→asset_id→request_id）" % rid
			var req_id: int = int(d["request_id"])
			if demands_seen.has(req_id):
				return "state 跨地区 demands request_id=%d 重复" % req_id
			demands_seen[req_id] = true
			if not facts_by_req.has(req_id):
				return "state.regions.%s labor_month.demands request_id=%d 缺少对应 labor_allocation 账本事实" % [rid, req_id]
			var f: Dictionary = facts_by_req[req_id]
			if str(f["region_id"]) != rid:
				return "state.regions.%s labor_month.demands request_id=%d 与账本事实 region_id=%s 不一致" % [rid, req_id, str(f["region_id"])]
			if not _same_demand_fact(d, f):
				return "state.regions.%s labor_month.demands request_id=%d 与账本 labor_allocation 不一致" % [rid, req_id]
			var dd: Dictionary = d["date"] as Dictionary
			if int(dd["year"]) * 372 + int(dd["month"]) * 31 + int(dd["day"]) > now_serial:
				return "state.regions.%s labor_month.demands request_id=%d 提交日期晚于 W1 真实日期" % [rid, req_id]
			matched[req_id] = true
		var archive: Array = reg["labor_archive"]
		for ai in range(archive.size()):
			var ad: Dictionary = archive[ai]
			var areq: int = int(ad["request_id"])
			if demands_seen.has(areq):
				return "state 跨地区 current/archive demands request_id=%d 重复" % areq
			demands_seen[areq] = true
			if not facts_by_req.has(areq):
				return "state.regions.%s labor_archive request_id=%d 缺少对应 labor_allocation 账本事实" % [rid, areq]
			var af: Dictionary = facts_by_req[areq]
			if str(af["region_id"]) != rid:
				return "state.regions.%s labor_archive request_id=%d 与账本事实 region_id=%s 不一致" % [rid, areq, str(af["region_id"])]
			if not _same_demand_fact(ad, af):
				return "state.regions.%s labor_archive request_id=%d 与账本 labor_allocation 不一致" % [rid, areq]
			var adfd: Dictionary = af["date"] as Dictionary
			var adym: int = int(adfd["year"]) * 12 + int(adfd["month"])
			if adym >= cache_ym:
				return "state.regions.%s labor_archive request_id=%d 不属于早于当前缓存月的封账历史" % [rid, areq]
			if int(adfd["year"]) * 372 + int(adfd["month"]) * 31 + int(adfd["day"]) > now_serial:
				return "state.regions.%s labor_archive request_id=%d 日期晚于 W1 真实日期" % [rid, areq]
			matched[areq] = true
	for req_key in facts_by_req.keys():
		var req_id2: int = int(req_key)
		if matched.has(req_id2):
			continue
		var f2: Dictionary = facts_by_req[req_id2]
		var rid2: String = str(f2["region_id"])
		var lm2: Dictionary = _state["regions"][rid2]["labor_month"]
		var fd2: Dictionary = f2["date"] as Dictionary
		var fact_ym: int = int(fd2["year"]) * 12 + int(fd2["month"])
		var cache_ym2: int = int(lm2["year"]) * 12 + int(lm2["month"])
		if fact_ym >= cache_ym2:
			return "ledger labor_allocation request_id=%d 属于当前账期但 state demands 缺少对应项" % req_id2
		return "ledger labor_allocation request_id=%d 早于当前账期但 labor_archive 缺少对应历史 demand" % req_id2
	var fact_count: int = facts_by_req.size()
	if int(_next_request_id) != fact_count + 1:
		return "next_request_id 与 labor_allocation 账本条数不闭合（next=%d, facts=%d）" % [int(_next_request_id), fact_count]
	var max_req: int = 0
	for req_key in facts_by_req.keys():
		max_req = maxi(max_req, int(req_key))
	if max_req != fact_count:
		return "labor_allocation request_id 不连续（facts=%d, max=%d）" % [fact_count, max_req]
	return ""


func _reverse_cohort(cohorts: Dictionary, cls: String, st: String) -> Dictionary:
	var key: String = cls + "|" + st
	if not cohorts.has(key):
		var male: Array = []
		var female: Array = []
		for _i in range(AGE_BUCKETS):
			male.append(0)
			female.append(0)
		cohorts[key] = {"class_id": cls, "status": st, "male_age_counts": male, "female_age_counts": female}
	return cohorts[key]


func _reverse_adjust(cohorts: Dictionary, cls: String, st: String, sex: String, age: int, delta: int) -> bool:
	var cohort: Dictionary = _reverse_cohort(cohorts, cls, st)
	var arr: Array = cohort[sex + "_age_counts"]
	var after: int = int(arr[age]) + delta
	# 逆推 60→59(…→20) 的岁末 age_move 时，中间桶是相邻两岁之和，可临时达到 2×MAX_FACT_VALUE；
	# 最终人口快照各桶仍必须是 schema 的 1e9 上限内（下方再逐桶检查）。
	if after < 0 or after > MAX_REVERSE_BUCKET:
		return false
	arr[age] = after
	return true


## 从当前人口倒序撤销 labor_month 同月内全部已入账人口事实，重建“生成该月初缓存时”的人口。
## 返回 {"ok": bool, "cohorts": Array, "error": String}；任何一步逆出负数/超过桶上限即说明快照不自洽。
func _month_start_cohorts_for_basis(rid: String, year: int, month: int) -> Dictionary:
	var reg: Dictionary = _state["regions"][rid]
	var cohorts: Dictionary = {}
	for cohort in reg["cohorts"]:
		var key: String = str(cohort["class_id"]) + "|" + str(cohort["status"])
		cohorts[key] = {
			"class_id": str(cohort["class_id"]),
			"status": str(cohort["status"]),
			"male_age_counts": (cohort["male_age_counts"] as Array).duplicate(),
			"female_age_counts": (cohort["female_age_counts"] as Array).duplicate(),
		}
	for li in range(_ledger.size() - 1, -1, -1):
		var f: Dictionary = _ledger[li]
		var kind: String = str(f["kind"])
		if not ["transfer", "hidden", "return", "birth", "death", "age_move"].has(kind):
			continue
		var fd: Dictionary = f["date"]
		if int(fd["year"]) != year or int(fd["month"]) != month:
			continue
		var cls: String = str(f["class_id"])
		var sex: String = str(f["sex"])
		var age: int = int(f["age_bucket"])
		var qty: int = int(f["qty"])
		var ok: bool = true
		match kind:
			"transfer":
				if str(f["region_id"]) == rid:
					ok = _reverse_adjust(cohorts, cls, str(f["status"]), sex, age, qty)
				elif str(f["to_region_id"]) == rid:
					ok = _reverse_adjust(cohorts, cls, str(f["status"]), sex, age, -qty)
			"hidden", "return":
				if str(f["region_id"]) != rid:
					continue
				ok = _reverse_adjust(cohorts, cls, str(f["to_status"]), sex, age, -qty)
				if ok:
					ok = _reverse_adjust(cohorts, cls, str(f["from_status"]), sex, age, qty)
			"birth":
				if str(f["region_id"]) != rid:
					continue
				ok = _reverse_adjust(cohorts, cls, str(f["status"]), sex, age, -qty)
			"death":
				if str(f["region_id"]) != rid:
					continue
				ok = _reverse_adjust(cohorts, cls, str(f["status"]), sex, age, qty)
			"age_move":
				if str(f["region_id"]) != rid:
					continue
				ok = _reverse_adjust(cohorts, cls, str(f["status"]), sex, int(f["to_bucket"]), -qty)
				if ok:
					ok = _reverse_adjust(cohorts, cls, str(f["status"]), sex, age, qty)
		if not ok:
			return {"ok": false, "error": "同月 ledger 的人口事实与当前人口无法逐步逆推（%s fact_id=%d）" % [kind, int(f["fact_id"])]}
	for cohort in cohorts.values():
		for sex in ["male", "female"]:
			var arr_final: Array = cohort[sex + "_age_counts"]
			for age in range(AGE_BUCKETS):
				if int(arr_final[age]) < 0 or int(arr_final[age]) > MAX_FACT_VALUE:
					return {"ok": false, "error": "逆推得到的月初人口桶超出 0..%d（%s/%s 桶 %d）" % [MAX_FACT_VALUE, sex, str(cohort["class_id"]), age]}
	return {"ok": true, "cohorts": cohorts.values(), "error": ""}


## from_snapshot 在 ledger 装载后调用：月初缓存的 raw_days 必须等于“当前人口倒序撤销同月人口事实后的月初人口”重算值。
# 仅检查“存在某条同月人口事实”不够：必须逐步逆推并重算，防止保留一条真实事实却把 raw/cache 调大到任意值。
func _validate_labor_basis_against_ledger() -> String:
	for rid in _ordered_region_ids():
		var reg: Dictionary = _state["regions"][rid]
		var lm: Dictionary = reg["labor_month"]
		var raw: int = int(lm["raw_days"])
		if int(reg["labor_raw_basis"]) != raw:
			return "state.regions.%s labor_raw_basis 与 raw_days 不符" % rid
		var rec: Dictionary = _month_start_cohorts_for_basis(rid, int(lm["year"]), int(lm["month"]))
		if not bool(rec["ok"]):
			return "state.regions.%s %s" % [rid, str(rec["error"])]
		var reconstructed_raw: int = _raw_labor_days_from_region({"cohorts": rec["cohorts"]})
		if reconstructed_raw != raw:
			return "state.regions.%s labor_month.raw_days=%d 与同月 ledger 逆推出的月初人口 raw=%d 不符" % [rid, raw, reconstructed_raw]
	return ""


## expected_year/expected_month 是 W1 真实时钟的当前年月；经济快照自身不能决定“现在”是哪个月。
static func from_snapshot(snapshot: Variant, tables_input: Variant, expected_year: int, expected_month: int, expected_day: int = 1) -> Dictionary:
	if expected_month < 1 or expected_month > 12:
		return {"ok": false, "error": "期望月份必须在 1..12"}
	if expected_day < 1 or expected_day > 30:
		return {"ok": false, "error": "期望日必须在 1..30"}
	if typeof(snapshot) != TYPE_DICTIONARY:
		return {"ok": false, "error": "economy 快照必须为字典"}
	var raw: Dictionary = snapshot as Dictionary
	if not _has_exact_keys(raw, SNAPSHOT_KEYS):
		return {"ok": false, "error": "economy 快照顶层字段不符"}
	var tr: Dictionary = EconomyLoader.validate_tables(tables_input)
	if not bool(tr.get("ok", false)):
		return {"ok": false, "error": str(tr.get("error", "数据表校验失败"))}
	var tables: Dictionary = tr["tables"]
	var hash: String = str(tr["table_hash"])
	var norm: Variant = EconomyLoader._normalize_integral(raw)
	if typeof(norm) != TYPE_DICTIONARY:
		return {"ok": false, "error": "economy 快照规范化失败"}
	var snap: Dictionary = norm as Dictionary
	if not _is_int_in(snap["w3_economy_schema_version"], 1, 1):
		return {"ok": false, "error": "w3_economy_schema_version 必须为 1"}
	if typeof(snap["table_hash"]) != TYPE_STRING or str(snap["table_hash"]) != hash:
		return {"ok": false, "error": "table_hash 与当前 W3 数据表不一致"}
	if not _is_int_in(snap["next_fact_id"], 1, 9007199254740992) or not _is_int_in(snap["next_lot_id"], 1, 9007199254740992) or not _is_int_in(snap["next_request_id"], 1, 9007199254740992):
		return {"ok": false, "error": "经济快照计数器必须为正整数"}
	if typeof(snap["idempotency_keys"]) != TYPE_DICTIONARY or typeof(snap["remainder_carries"]) != TYPE_DICTIONARY:
		return {"ok": false, "error": "idempotency_keys/remainder_carries 必须为字典"}
	for k in snap["idempotency_keys"].keys():
		if typeof(k) != TYPE_STRING or str(k) == "" or typeof(snap["idempotency_keys"][k]) != TYPE_BOOL or not bool(snap["idempotency_keys"][k]):
			return {"ok": false, "error": "idempotency_keys 非法"}
	for k in snap["remainder_carries"].keys():
		if typeof(k) != TYPE_STRING or str(k) == "" or not _is_int_in(snap["remainder_carries"][k], 0, 9999):
			return {"ok": false, "error": "remainder_carries 非法"}
	if typeof(snap["ledger"]) != TYPE_ARRAY:
		return {"ok": false, "error": "ledger 必须为数组"}
	var core: RefCounted = load("res://godot/scripts/economy/economy_core.gd").new()
	core._setup(tables, hash)
	var cand_state: Variant = snap["state"]
	if typeof(cand_state) != TYPE_DICTIONARY or typeof(cand_state.get("active_nation_id", null)) != TYPE_STRING or not EconomyLoader.NATION_IDS.has(str(cand_state["active_nation_id"])):
		return {"ok": false, "error": "state.active_nation_id/regions 非法"}
	core._state = {"active_nation_id": str(cand_state["active_nation_id"]), "regions": {}}
	var st_err: String = core._validate_state(snap["state"])
	if st_err != "":
		return {"ok": false, "error": st_err}
	# active_nation_id 由 state 决定；先装入 state 供 ledger 校验引用使用。
	core._state = (snap["state"] as Dictionary).duplicate(true)
	for reg in core._state["regions"].values():
		(reg["cohorts"] as Array).sort_custom(core._cohort_less)
	var clock_err: String = ""
	# W1 真实时钟为当前月时，labor_month 允许是当前月缓存；只有每月 1 日（production 尚未 ensure 当天
	# 的月缓存前）才允许仍是紧邻的上一个自然月（例如岁末结算后停在 -769-01-01、缓存仍为 -770-12）。
	# 每月 2 日起缓存必须已刷新为当前月；任何更早/更晚/跳过的月份都不是合法缓存。
	var prev_year: int = expected_year
	var prev_month: int = expected_month - 1
	if prev_month == 0:
		prev_month = 12
		prev_year -= 1
	for rid in core._ordered_region_ids():
		var clock_lm: Dictionary = core._state["regions"][rid]["labor_month"]
		var lm_y: int = int(clock_lm["year"])
		var lm_m: int = int(clock_lm["month"])
		var is_current: bool = lm_y == expected_year and lm_m == expected_month
		var is_prev_cache: bool = expected_day == 1 and lm_y == prev_year and lm_m == prev_month
		if not is_current and not is_prev_cache:
			clock_err = "state.regions.%s labor_month=%d-%02d 与 W1 真实时钟 %d-%02d-%02d 不一致（只允许当前月缓存；仅 1 日允许尚未刷新的紧邻上月缓存）" % [rid, lm_y, lm_m, expected_year, expected_month, expected_day]
			break
	if clock_err != "":
		return {"ok": false, "error": clock_err}
	var ledger: Array = snap["ledger"]
	if int(snap["next_fact_id"]) != ledger.size() + 1:
		return {"ok": false, "error": "next_fact_id 必须等于 ledger.size()+1"}
	var max_request_id: int = 0
	for i in range(ledger.size()):
		var ferr: String = core._check_fact(ledger[i], i + 1)
		if ferr != "":
			return {"ok": false, "error": ferr}
		if str(ledger[i]["kind"]) == "labor_allocation":
			max_request_id = maxi(max_request_id, int(ledger[i]["request_id"]))
	for rid in core._state["regions"].keys():
		for d in core._state["regions"][rid]["labor_month"]["demands"]:
			max_request_id = maxi(max_request_id, int(d["request_id"]))
		for ad in core._state["regions"][rid]["labor_archive"]:
			max_request_id = maxi(max_request_id, int(ad["request_id"]))
	if int(snap["next_request_id"]) <= max_request_id:
		return {"ok": false, "error": "next_request_id 必须大于已用 request_id"}
	core._ledger = ledger.duplicate(true)
	core._next_fact_id = int(snap["next_fact_id"])
	core._next_lot_id = int(snap["next_lot_id"])
	core._next_request_id = int(snap["next_request_id"])
	core._idempotency_keys = (snap["idempotency_keys"] as Dictionary).duplicate(true)
	core._remainder_carries = (snap["remainder_carries"] as Dictionary).duplicate(true)
	var basis_err: String = core._validate_labor_basis_against_ledger()
	if basis_err != "":
		return {"ok": false, "error": basis_err}
	var audit_err: String = core._validate_labor_ledger_consistency(expected_year, expected_month, expected_day)
	if audit_err != "":
		return {"ok": false, "error": audit_err}
	return {"ok": true, "error": "", "core": core, "table_hash": hash}


# ============================================================ W3-02 land & crops (schema v2)
static func _unknown_fields(d: Dictionary, allowed: Array) -> String:
	for k in d.keys():
		if not allowed.has(k):
			return "不支持的字段：%s" % str(k)
	return ""


func _plot_by_id(rid: String, plot_id: String) -> Dictionary:
	var reg: Dictionary = _state["regions"][rid]
	for p in reg["plots"]:
		if str(p["id"]) == plot_id:
			return p
	return {}


## 把“未知 plot”和“异国 plot”区分开：异国返回 CROSS_NATION_FORBIDDEN，其余未知/别区返回 UNKNOWN_PLOT。
func _resolve_plot(rid: String, plot_id: Variant) -> Dictionary:
	if typeof(plot_id) != TYPE_STRING or str(plot_id) == "":
		return _fail("UNKNOWN_PLOT", "plot_id 必须为非空字符串")
	var pid: String = str(plot_id)
	var p: Dictionary = _plot_by_id(rid, pid)
	if not p.is_empty():
		return {"ok": true, "plot": p}
	var init: Dictionary = Agronomy.initial_plot_entry(_tables, pid)
	if not init.is_empty():
		var owner_region: String = str(init["region_id"])
		if str(_all_region_nations.get(owner_region, "")) != active_nation_id():
			return _fail("CROSS_NATION_FORBIDDEN", "不能操作非激活国地块：%s" % pid)
	return _fail("UNKNOWN_PLOT", "plot_id 不属于地区 %s：%s" % [rid, pid])


func _crop_or_error(crop_id: String) -> Dictionary:
	return Agronomy.crop_by_id(_tables, crop_id)


func _txn_sow(t: Dictionary, year: int, month: int, day: int) -> Dictionary:
	var ferr: String = _unknown_fields(t, ["kind", "region_id", "plot_id", "crop_id", "area_mu", "strict"])
	if ferr != "":
		return _fail("INVALID_ARGUMENTS", ferr)
	if not t.has("region_id") or not t.has("plot_id") or not t.has("crop_id"):
		return _fail("INVALID_ARGUMENTS", "sow 缺少 region_id/plot_id/crop_id")
	if typeof(t["region_id"]) != TYPE_STRING or typeof(t["plot_id"]) != TYPE_STRING or typeof(t["crop_id"]) != TYPE_STRING:
		return _fail("INVALID_ARGUMENTS", "region_id/plot_id/crop_id 必须为字符串")
	if t.has("strict") and typeof(t["strict"]) != TYPE_BOOL:
		return _fail("INVALID_ARGUMENTS", "strict 必须为布尔")
	var strict: bool = bool(t.get("strict", false))
	if t.has("area_mu") and not ValueUtils.is_integral(t["area_mu"]):
		return _fail("INVALID_AREA", "area_mu 必须为整数")
	var rc: Dictionary = _check_region(t["region_id"])
	if not bool(rc["ok"]):
		return rc
	var rid: String = str(t["region_id"])
	var pr: Dictionary = _resolve_plot(rid, t["plot_id"])
	if not bool(pr["ok"]):
		return pr
	var plot: Dictionary = pr["plot"]
	if not bool(plot["cultivable"]):
		return _fail("PLOT_NOT_CULTIVABLE", "非耕地不能播种：%s" % str(plot["id"]))
	if str(plot["status"]) != "idle" and str(plot["status"]) != "fallow":
		return _fail("PLOT_BUSY", "地块当前状态 %s，不能播种" % str(plot["status"]))
	var cid: String = str(t["crop_id"])
	var crop: Dictionary = _crop_or_error(cid)
	if crop.is_empty():
		return _fail("UNKNOWN_CROP", "未知作物：%s" % cid)
	if not (crop["kind_allowed"] as Array).has(str(plot["kind"])):
		return _fail("PLOT_KIND_MISMATCH", "作物 %s 不适用于 %s" % [cid, str(plot["kind"])])
	var region: Dictionary = _state["regions"][rid]
	var suit_bp: int = int(crop["suitability_by_region_bp"][rid])
	if suit_bp <= 0:
		return _fail("CROP_UNSUITABLE", "地区 %s 不适宜种植 %s" % [rid, cid])
	if not Agronomy.is_planting_date_allowed(crop, month, day):
		return _fail("OUT_OF_PLANTING_WINDOW", "当前 %d-%02d-%02d 不在 %s 播期内" % [year, month, day, cid])
	var area: int = int(plot["area_mu"])
	if t.has("area_mu"):
		area = int(t["area_mu"])
		if area <= 0:
			return _fail("INVALID_AREA", "area_mu 必须为正整数")
		if area > int(plot["area_mu"]):
			return _fail("AREA_EXCEEDS_PLOT", "请求面积 %d 超过地块可播面积 %d" % [area, int(plot["area_mu"])])
	var seed_rate: int = int(crop["seed_rate_he_per_mu"])
	var balance: int = int(region["seed_store"][cid])
	var max_affordable: int = Agronomy.floor_div(balance, seed_rate)
	var sown_area: int = area
	if strict:
		if balance < area * seed_rate:
			return _fail("INSUFFICIENT_SEED", "strict 模式种子 %s 不足：需要 %d，余额 %d" % [cid, area * seed_rate, balance])
	else:
		sown_area = mini(area, max_affordable)
		if sown_area <= 0:
			return _fail("NO_AFFORDABLE_AREA", "种子余额 %d 不足一亩所需 %d" % [balance, seed_rate])
	var seed_used: int = sown_area * seed_rate
	var today_abs: int = Agronomy.abs_day(year, month, day)
	var expected_abs: int = today_abs + int(crop["grow_days"])
	var fact: Dictionary = _append_fact({
		"kind": "sow",
		"date": _date_dict(year, month, day),
		"region_id": rid,
		"plot_id": str(plot["id"]),
		"crop_id": cid,
		"requested_area_mu": area,
		"sown_area_mu": sown_area,
		"seed_rate_he_per_mu": seed_rate,
		"seed_used_he": seed_used,
		"seed_shortfall_mu": area - sown_area,
		"seed_shortfall_he": (area - sown_area) * seed_rate,
		"seed_balance_before_he": balance,
		"seed_balance_after_he": balance - seed_used,
		"strict_requested": strict,
		"sown_abs_day": today_abs,
		"expected_harvest_abs_day": expected_abs,
	})
	region["seed_store"][cid] = balance - seed_used
	plot["status"] = "growing"
	plot["crop_id"] = cid
	plot["sown_abs_day"] = today_abs
	plot["expected_harvest_abs_day"] = expected_abs
	plot["sown_area_mu"] = sown_area
	plot["fallow_since_abs_day"] = -1
	return _ok([fact])


func _txn_harvest(t: Dictionary, year: int, month: int, day: int) -> Dictionary:
	var ferr: String = _unknown_fields(t, ["kind", "region_id", "plot_id"])
	if ferr != "":
		return _fail("INVALID_ARGUMENTS", ferr)
	if not t.has("region_id") or not t.has("plot_id"):
		return _fail("INVALID_ARGUMENTS", "harvest 缺少 region_id/plot_id")
	if typeof(t["region_id"]) != TYPE_STRING or typeof(t["plot_id"]) != TYPE_STRING:
		return _fail("INVALID_ARGUMENTS", "region_id/plot_id 必须为字符串")
	var rc: Dictionary = _check_region(t["region_id"])
	if not bool(rc["ok"]):
		return rc
	var rid: String = str(t["region_id"])
	var pr: Dictionary = _resolve_plot(rid, t["plot_id"])
	if not bool(pr["ok"]):
		return pr
	var plot: Dictionary = pr["plot"]
	if str(plot["status"]) != "growing" or str(plot["crop_id"]) == "":
		return _fail("PLOT_HAS_NO_CROP", "地块没有可收获的在生作物：%s" % str(plot["id"]))
	var today_abs: int = Agronomy.abs_day(year, month, day)
	if today_abs < int(plot["expected_harvest_abs_day"]):
		return _fail("CROP_NOT_MATURE", "作物未成熟：今日绝对日 %d，成熟日 %d" % [today_abs, int(plot["expected_harvest_abs_day"])])
	var cid: String = str(plot["crop_id"])
	var crop: Dictionary = _crop_or_error(cid)
	if crop.is_empty():
		return _fail("STATE_CORRUPT", "在生作物未知：%s" % cid)
	var region: Dictionary = _state["regions"][rid]
	var before: int = int(plot["fertility"])
	var soil_factor: int = int(_tables["soil_params"]["fertility_factor_bp_by_fertility"][before])
	var suit_bp: int = int(crop["suitability_by_region_bp"][rid])
	var output: Dictionary = Agronomy.output_breakdown(crop, suit_bp, soil_factor, int(plot["sown_area_mu"]))
	var fert_bd: Dictionary = Agronomy.fertility_breakdown(before, int(plot["area_mu"]), int(plot["sown_area_mu"]), crop, str(plot["last_crop_id"]), int(plot["same_crop_streak"]))
	var old_streak: int = int(plot["same_crop_streak"])
	var new_streak: int = Agronomy.next_streak(str(plot["last_crop_id"]), old_streak, cid)
	var out_kind: String = str(crop["output_kind"])
	if out_kind == "fiber" and int(region["byproducts"]["fiber_units"]) + int(output["output_units"]) > MAX_FACT_VALUE:
		return _fail("BYPRODUCT_LIMIT_EXCEEDED", "收获后麻纤维累计值将超过 %d" % MAX_FACT_VALUE)
	var fact: Dictionary = _append_fact({
		"kind": "harvest",
		"date": _date_dict(year, month, day),
		"region_id": rid,
		"plot_id": str(plot["id"]),
		"crop_id": cid,
		"yield_basis": "W3-02_baseline",
		"timely": Agronomy.is_timely(crop, int(plot["expected_harvest_abs_day"]), today_abs),
		"sown_abs_day": int(plot["sown_abs_day"]),
		"expected_harvest_abs_day": int(plot["expected_harvest_abs_day"]),
		"harvest_abs_day": today_abs,
		"sown_area_mu": int(plot["sown_area_mu"]),
		"plot_area_mu": int(plot["area_mu"]),
		"output_kind": out_kind,
		"same_crop_streak_before": old_streak,
		"same_crop_streak_after": new_streak,
		"output_breakdown": output,
		"fertility_breakdown": fert_bd,
	})
	if out_kind == "fiber":
		region["byproducts"]["fiber_units"] = int(region["byproducts"]["fiber_units"]) + int(output["output_units"])
	plot["status"] = "idle"
	plot["crop_id"] = ""
	plot["sown_abs_day"] = -1
	plot["expected_harvest_abs_day"] = -1
	plot["sown_area_mu"] = 0
	plot["fallow_since_abs_day"] = -1
	plot["last_crop_id"] = cid
	plot["same_crop_streak"] = new_streak
	plot["fertility"] = int(fert_bd["after"])
	return _ok([fact])


func _txn_set_fallow(t: Dictionary, year: int, month: int, day: int) -> Dictionary:
	var ferr: String = _unknown_fields(t, ["kind", "region_id", "plot_id"])
	if ferr != "":
		return _fail("INVALID_ARGUMENTS", ferr)
	if not t.has("region_id") or not t.has("plot_id"):
		return _fail("INVALID_ARGUMENTS", "set_fallow 缺少 region_id/plot_id")
	if typeof(t["region_id"]) != TYPE_STRING or typeof(t["plot_id"]) != TYPE_STRING:
		return _fail("INVALID_ARGUMENTS", "region_id/plot_id 必须为字符串")
	var rc: Dictionary = _check_region(t["region_id"])
	if not bool(rc["ok"]):
		return rc
	var rid: String = str(t["region_id"])
	var pr: Dictionary = _resolve_plot(rid, t["plot_id"])
	if not bool(pr["ok"]):
		return pr
	var plot: Dictionary = pr["plot"]
	if not bool(plot["cultivable"]):
		return _fail("PLOT_NOT_CULTIVABLE", "非耕地不能设休耕：%s" % str(plot["id"]))
	if str(plot["status"]) == "growing":
		return _fail("PLOT_BUSY", "在生地块不能设休耕：%s" % str(plot["id"]))
	if str(plot["status"]) == "fallow":
		return _fail("PLOT_ALREADY_FALLOW", "地块已在休耕：%s" % str(plot["id"]))
	var today_abs: int = Agronomy.abs_day(year, month, day)
	var fact: Dictionary = _append_fact({
		"kind": "fallow_start",
		"date": _date_dict(year, month, day),
		"region_id": rid,
		"plot_id": str(plot["id"]),
		"fertility_at_start": int(plot["fertility"]),
		"same_crop_streak_at_start": int(plot["same_crop_streak"]),
	})
	plot["status"] = "fallow"
	plot["fallow_since_abs_day"] = today_abs
	return _ok([fact])


func _fallow_idempotency_key(year: int, month: int) -> String:
	return "fallow_recovery|%s|%d|%d" % [active_nation_id(), year, month]


## 月末休耕恢复：日期→30日→账期→幂等键→结算；不是外部 request kind。
func apply_fallow_recovery(year: int, month: int, day: int) -> Dictionary:
	var date_err: String = _write_date_error(year, month, day)
	if date_err != "":
		return _fail("INVALID_DATE", date_err)
	if day != 30:
		return _fail("NOT_MONTH_END", "休耕恢复只能在每月 30 日（day=30）结算")
	var period_err: String = _write_period_error(year, month)
	if period_err != "":
		return _fail("STALE_LABOR_MONTH", period_err)
	var idem_key: String = _fallow_idempotency_key(year, month)
	if _idempotency_keys.has(idem_key):
		return {"ok": true, "code": "OK", "message": "", "facts": [], "already_applied": true}
	var month_first_abs: int = Agronomy.abs_day(year, month, 1)
	var bands: Array = _tables["soil_params"]["fallow_recovery_bands"]
	var new_facts: Array = []
	var rids: Array = _ordered_region_ids()
	for rid in rids:
		var reg: Dictionary = _state["regions"][rid]
		var plots: Array = reg["plots"]
		plots.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return str(a["id"]) < str(b["id"]))
		reg["plots"] = plots
		for p in reg["plots"]:
			if str(p["status"]) != "fallow":
				continue
			if int(p["fallow_since_abs_day"]) > month_first_abs:
				continue
			var before: int = int(p["fertility"])
			var pts: int = Agronomy.recovery_points(before, bands)
			if pts < 0:
				return _fail("STATE_CORRUPT", "地力 %d 无对应休耕恢复带宽" % before)
			var after: int = mini(100, before + pts)
			var streak_before: int = int(p["same_crop_streak"])
			if pts == 0 and streak_before == 0:
				continue
			p["fertility"] = after
			p["same_crop_streak"] = 0
			new_facts.append(_append_fact({
				"kind": "fallow_recovery",
				"date": _date_dict(year, month, 30),
				"region_id": rid,
				"plot_id": str(p["id"]),
				"fertility_before": before,
				"recovery_points": after - before,
				"fertility_after": after,
				"same_crop_streak_before": streak_before,
				"same_crop_streak_after": 0,
			}))
	_idempotency_keys[idem_key] = true
	return {"ok": true, "code": "OK", "message": "", "facts": new_facts, "already_applied": false}


func _today_abs_or_default(today_abs_value: int) -> int:
	if today_abs_value != -1:
		return today_abs_value
	for rid in _ordered_region_ids():
		var lm: Dictionary = _state["regions"][rid]["labor_month"]
		return Agronomy.abs_day(int(lm["year"]), int(lm["month"]), 1)
	return Agronomy.MIN_ABS_DAY


func _enrich_plot_public(p: Dictionary, today_abs: int) -> Dictionary:
	var out: Dictionary = p.duplicate(true)
	var stage: String = ""
	var mature: bool = false
	var days_to: int = 0
	var deadline: int = -1
	if str(p["status"]) == "growing":
		var crop: Dictionary = _crop_or_error(str(p["crop_id"]))
		if not crop.is_empty():
			stage = Agronomy.growth_stage(crop, int(p["sown_abs_day"]), int(p["expected_harvest_abs_day"]), today_abs)
			mature = today_abs >= int(p["expected_harvest_abs_day"])
			days_to = maxi(0, int(p["expected_harvest_abs_day"]) - today_abs)
			deadline = int(Agronomy.harvest_window_abs(crop, int(p["expected_harvest_abs_day"]))["end"])
	out["growth_stage"] = stage
	out["is_mature"] = mature
	out["days_to_expected_harvest"] = days_to
	out["timely_deadline_abs"] = deadline
	return out


func get_plot(plot_id: Variant, today_abs_value: int = -1) -> Dictionary:
	if typeof(plot_id) != TYPE_STRING or str(plot_id) == "":
		return _fail("UNKNOWN_PLOT", "plot_id 必须为非空字符串")
	var pid: String = str(plot_id)
	for rid in _ordered_region_ids():
		var p: Dictionary = _plot_by_id(rid, pid)
		if not p.is_empty():
			var out: Dictionary = _ok()
			out["plot"] = _enrich_plot_public(p, _today_abs_or_default(today_abs_value))
			return out
	var init: Dictionary = Agronomy.initial_plot_entry(_tables, pid)
	if not init.is_empty() and str(_all_region_nations.get(str(init["region_id"]), "")) != active_nation_id():
		return _fail("CROSS_NATION_FORBIDDEN", "不能查看非激活国地块：%s" % pid)
	return _fail("UNKNOWN_PLOT", "未知 plot：%s" % pid)


func list_region_plots(region_id: Variant, today_abs_value: int = -1) -> Dictionary:
	var rc: Dictionary = _check_region(region_id)
	if not bool(rc["ok"]):
		return rc
	var rid: String = str(region_id)
	var today: int = _today_abs_or_default(today_abs_value)
	var arr: Array = []
	var ids: Array = []
	for p in _state["regions"][rid]["plots"]:
		ids.append(str(p["id"]))
	ids.sort()
	for pid in ids:
		arr.append(_enrich_plot_public(_plot_by_id(rid, str(pid)), today))
	var out: Dictionary = _ok()
	out["region_id"] = rid
	out["plots"] = arr
	return out


func get_crop_calendar(crop_id: Variant, region_id: Variant) -> Dictionary:
	if typeof(crop_id) != TYPE_STRING or str(crop_id) == "":
		return _fail("UNKNOWN_CROP", "crop_id 必须为非空字符串")
	var crop: Dictionary = _crop_or_error(str(crop_id))
	if crop.is_empty():
		return _fail("UNKNOWN_CROP", "未知作物：%s" % str(crop_id))
	var rc: Dictionary = _check_region(region_id)
	if not bool(rc["ok"]):
		return rc
	var rid: String = str(region_id)
	var out: Dictionary = _ok()
	out["crop_id"] = str(crop_id)
	out["region_id"] = rid
	out["suitability_bp"] = int(crop["suitability_by_region_bp"][rid])
	out["calendar"] = crop.duplicate(true)
	return out


func get_region_seed_balance(region_id: Variant) -> Dictionary:
	var rc: Dictionary = _check_region(region_id)
	if not bool(rc["ok"]):
		return rc
	var rid: String = str(region_id)
	var out: Dictionary = _ok()
	out["region_id"] = rid
	out["seed_store"] = (_state["regions"][rid]["seed_store"] as Dictionary).duplicate(true)
	return out


func get_region_byproducts(region_id: Variant) -> Dictionary:
	var rc: Dictionary = _check_region(region_id)
	if not bool(rc["ok"]):
		return rc
	var rid: String = str(region_id)
	var out: Dictionary = _ok()
	out["region_id"] = rid
	out["byproducts"] = (_state["regions"][rid]["byproducts"] as Dictionary).duplicate(true)
	return out


func schema_version() -> int:
	return _schema_version


func _check_agronomy_fact(f: Dictionary, expected_id: int, rid: String, kind: String) -> String:
	var pid: String = str(f.get("plot_id", ""))
	if typeof(f.get("plot_id", null)) != TYPE_STRING or pid == "":
		return "ledger[%d] %s plot_id 非法" % [expected_id, kind]
	if not _plot_owners.has(pid):
		return "ledger[%d] %s plot_id 不存在" % [expected_id, kind]
	if str(_plot_owners[pid]["region_id"]) != rid:
		return "ledger[%d] %s plot 与 region 不匹配" % [expected_id, kind]
	var date: Dictionary = f["date"]
	var fact_abs: int = Agronomy.abs_day(int(date["year"]), int(date["month"]), int(date["day"]))
	if kind == "sow":
		var keys: Array = ["fact_id", "kind", "date", "region_id", "plot_id", "crop_id", "requested_area_mu", "sown_area_mu", "seed_rate_he_per_mu", "seed_used_he", "seed_shortfall_mu", "seed_shortfall_he", "seed_balance_before_he", "seed_balance_after_he", "strict_requested", "sown_abs_day", "expected_harvest_abs_day"]
		if not _has_exact_keys(f, keys):
			return "ledger[%d] sow 字段不符" % expected_id
		if typeof(f["crop_id"]) != TYPE_STRING or typeof(f["strict_requested"]) != TYPE_BOOL:
			return "ledger[%d] sow crop/strict 类型非法" % expected_id
		var crop: Dictionary = _crop_or_error(str(f["crop_id"]))
		if crop.is_empty():
			return "ledger[%d] sow 未知作物" % expected_id
		for k in ["requested_area_mu", "sown_area_mu", "seed_rate_he_per_mu", "seed_used_he", "seed_shortfall_mu", "seed_shortfall_he", "seed_balance_before_he", "seed_balance_after_he"]:
			if not _is_int_in(f[k], 0, 9007199254740992):
				return "ledger[%d] sow %s 非法" % [expected_id, k]
		if int(f["requested_area_mu"]) < 1 or int(f["sown_area_mu"]) < 1 or int(f["sown_area_mu"]) > int(f["requested_area_mu"]):
			return "ledger[%d] sow 面积关系非法" % expected_id
		if int(f["seed_rate_he_per_mu"]) <= 0 or int(f["seed_rate_he_per_mu"]) != int(crop["seed_rate_he_per_mu"]):
			return "ledger[%d] sow seed_rate 与作物表不符" % expected_id
		if int(f["seed_used_he"]) != int(f["sown_area_mu"]) * int(f["seed_rate_he_per_mu"]):
			return "ledger[%d] sow 用种不闭合" % expected_id
		if int(f["seed_shortfall_mu"]) != int(f["requested_area_mu"]) - int(f["sown_area_mu"]) or int(f["seed_shortfall_he"]) != int(f["seed_shortfall_mu"]) * int(f["seed_rate_he_per_mu"]):
			return "ledger[%d] sow 缺种面积不闭合" % expected_id
		if int(f["seed_balance_after_he"]) != int(f["seed_balance_before_he"]) - int(f["seed_used_he"]) or int(f["seed_balance_after_he"]) < 0:
			return "ledger[%d] sow 种子余额不闭合" % expected_id
		if bool(f["strict_requested"]) and int(f["seed_shortfall_mu"]) != 0:
			return "ledger[%d] sow strict 不得缺种" % expected_id
		if not _is_int_in(f["sown_abs_day"], Agronomy.MIN_ABS_DAY, Agronomy.MAX_ABS_DAY) or not _is_int_in(f["expected_harvest_abs_day"], Agronomy.MIN_ABS_DAY, Agronomy.MAX_ABS_DAY):
			return "ledger[%d] sow 绝对日越界" % expected_id
		if int(f["sown_abs_day"]) != fact_abs or int(f["expected_harvest_abs_day"]) != int(f["sown_abs_day"]) + int(crop["grow_days"]):
			return "ledger[%d] sow 日期与事实日期/生长期不符" % expected_id
		if not Agronomy.is_planting_abs_allowed(crop, int(f["sown_abs_day"])):
			return "ledger[%d] sow 不在播期" % expected_id
	elif kind == "harvest":
		var keys2: Array = ["fact_id", "kind", "date", "region_id", "plot_id", "crop_id", "yield_basis", "timely", "sown_abs_day", "expected_harvest_abs_day", "harvest_abs_day", "sown_area_mu", "plot_area_mu", "output_kind", "same_crop_streak_before", "same_crop_streak_after", "output_breakdown", "fertility_breakdown"]
		if not _has_exact_keys(f, keys2):
			return "ledger[%d] harvest 字段不符" % expected_id
		if typeof(f["crop_id"]) != TYPE_STRING or typeof(f["yield_basis"]) != TYPE_STRING or typeof(f["output_kind"]) != TYPE_STRING or typeof(f["timely"]) != TYPE_BOOL:
			return "ledger[%d] harvest 基本字段类型非法" % expected_id
		var crop2: Dictionary = _crop_or_error(str(f["crop_id"]))
		if crop2.is_empty():
			return "ledger[%d] harvest 未知作物" % expected_id
		if str(f["yield_basis"]) != "W3-02_baseline" or str(f["output_kind"]) != str(crop2["output_kind"]):
			return "ledger[%d] harvest 产出依据/类别非法" % expected_id
		for k2 in ["sown_abs_day", "expected_harvest_abs_day", "harvest_abs_day"]:
			if not _is_int_in(f[k2], Agronomy.MIN_ABS_DAY, Agronomy.MAX_ABS_DAY):
				return "ledger[%d] harvest %s 越界" % [expected_id, k2]
		if not _is_int_in(f["plot_area_mu"], 1, MAX_FACT_VALUE) or not _is_int_in(f["sown_area_mu"], 1, MAX_FACT_VALUE):
			return "ledger[%d] harvest 面积非法" % expected_id
		if int(f["sown_area_mu"]) > int(f["plot_area_mu"]):
			return "ledger[%d] harvest 播种面积超过地块面积" % expected_id
		if int(f["expected_harvest_abs_day"]) != int(f["sown_abs_day"]) + int(crop2["grow_days"]):
			return "ledger[%d] harvest 成熟日不吻合" % expected_id
		if int(f["harvest_abs_day"]) < int(f["expected_harvest_abs_day"]) or int(f["harvest_abs_day"]) != fact_abs:
			return "ledger[%d] harvest 收获日非法" % expected_id
		if bool(f["timely"]) != Agronomy.is_timely(crop2, int(f["expected_harvest_abs_day"]), int(f["harvest_abs_day"])):
			return "ledger[%d] harvest timely 与日历不符" % expected_id
		if not _is_int_in(f["same_crop_streak_before"], 0, MAX_FACT_VALUE) or not _is_int_in(f["same_crop_streak_after"], 1, MAX_FACT_VALUE):
			return "ledger[%d] harvest streak 非法" % expected_id
		if int(f["same_crop_streak_after"]) != 1 and int(f["same_crop_streak_after"]) != int(f["same_crop_streak_before"]) + 1:
			return "ledger[%d] harvest streak 不闭合" % expected_id
		if typeof(f["output_breakdown"]) != TYPE_DICTIONARY or typeof(f["fertility_breakdown"]) != TYPE_DICTIONARY:
			return "ledger[%d] harvest 明细必须为字典" % expected_id
		var ob: Dictionary = f["output_breakdown"]
		var ob_keys: Array = ["base_output_per_mu", "suitability_bp", "fertility_factor_bp", "potential_output_per_mu", "output_units", "fodder_units"]
		if not _has_exact_keys(ob, ob_keys):
			return "ledger[%d] harvest output_breakdown 字段不符" % expected_id
		for ok in ob_keys:
			if not _is_int_in(ob[ok], 0, MAX_LABOR_DAYS):
				return "ledger[%d] harvest output_breakdown.%s 非法" % [expected_id, ok]
		if int(ob["potential_output_per_mu"]) * int(f["sown_area_mu"]) != int(ob["output_units"]):
			return "ledger[%d] harvest 产出不闭合" % expected_id
		if int(ob["suitability_bp"]) != int(crop2["suitability_by_region_bp"][rid]):
			return "ledger[%d] harvest 适宜度与地区表不符" % expected_id
		if int(ob["base_output_per_mu"]) != (int(crop2["base_fiber_units_per_mu"]) if str(crop2["output_kind"]) == "fiber" else int(crop2["base_grain_he_per_mu"])):
			return "ledger[%d] harvest 基础产出与作物表不符" % expected_id
		var fb: Dictionary = f["fertility_breakdown"]
		var fb_keys: Array = ["before", "soil_cost_points", "cont_penalty_points", "legume_gain_points", "raw_after", "clamp_adjustment_points", "after"]
		if not _has_exact_keys(fb, fb_keys):
			return "ledger[%d] harvest fertility_breakdown 字段不符" % expected_id
		if not _is_int_in(fb["before"], 0, 100) or not _is_int_in(fb["after"], 0, 100):
			return "ledger[%d] harvest 地力前后越界" % expected_id
		for fk in ["soil_cost_points", "cont_penalty_points", "legume_gain_points"]:
			if not _is_int_in(fb[fk], 0, 9007199254740992):
				return "ledger[%d] harvest fertility_breakdown.%s 非法" % [expected_id, fk]
		if not _is_int_in(fb["raw_after"], -9007199254740992, 9007199254740992) or not _is_int_in(fb["clamp_adjustment_points"], -9007199254740992, 9007199254740992):
			return "ledger[%d] harvest raw_after/clamp 非法" % expected_id
		var raw2: int = int(fb["before"]) - int(fb["soil_cost_points"]) - int(fb["cont_penalty_points"]) + int(fb["legume_gain_points"])
		if raw2 != int(fb["raw_after"]) or int(fb["after"]) != clampi(raw2, 0, 100) or int(fb["clamp_adjustment_points"]) != int(fb["after"]) - raw2:
			return "ledger[%d] harvest 地力账不闭合" % expected_id
	elif kind == "fallow_start":
		var keys3: Array = ["fact_id", "kind", "date", "region_id", "plot_id", "fertility_at_start", "same_crop_streak_at_start"]
		if not _has_exact_keys(f, keys3):
			return "ledger[%d] fallow_start 字段不符" % expected_id
		if not _is_int_in(f["fertility_at_start"], 0, 100) or not _is_int_in(f["same_crop_streak_at_start"], 0, MAX_FACT_VALUE):
			return "ledger[%d] fallow_start 数值非法" % expected_id
		if int(date["day"]) != int(Agronomy.date_of_abs(fact_abs)["day"]):
			return "ledger[%d] fallow_start 日期非法" % expected_id
	elif kind == "fallow_recovery":
		var keys4: Array = ["fact_id", "kind", "date", "region_id", "plot_id", "fertility_before", "recovery_points", "fertility_after", "same_crop_streak_before", "same_crop_streak_after"]
		if not _has_exact_keys(f, keys4):
			return "ledger[%d] fallow_recovery 字段不符" % expected_id
		if int(date["day"]) != 30:
			return "ledger[%d] fallow_recovery 必须在月末 30 日" % expected_id
		if not _is_int_in(f["fertility_before"], 0, 100) or not _is_int_in(f["fertility_after"], 0, 100) or not _is_int_in(f["recovery_points"], 0, 100) or not _is_int_in(f["same_crop_streak_before"], 0, MAX_FACT_VALUE) or not _is_int_in(f["same_crop_streak_after"], 0, MAX_FACT_VALUE):
			return "ledger[%d] fallow_recovery 数值非法" % expected_id
		if int(f["same_crop_streak_after"]) != 0 or int(f["fertility_after"]) != int(f["fertility_before"]) + int(f["recovery_points"]):
			return "ledger[%d] fallow_recovery 数值不闭合" % expected_id
	return ""


func _validate_state_v2(state: Variant) -> String:
	if typeof(state) != TYPE_DICTIONARY:
		return "state 必须为字典"
	var st: Dictionary = state as Dictionary
	if not _has_exact_keys(st, ["active_nation_id", "regions"]) or typeof(st["active_nation_id"]) != TYPE_STRING or not EconomyLoader.NATION_IDS.has(str(st["active_nation_id"])):
		return "state.active_nation_id/regions 非法"
	if str(st["active_nation_id"]) != active_nation_id():
		return "state.active_nation_id 与 core 初始化不一致"
	if typeof(st["regions"]) != TYPE_DICTIONARY:
		return "state.regions 必须为字典"
	var regs: Dictionary = st["regions"]
	var expect_rids: Array = _nation_region_ids(active_nation_id())
	if not _has_exact_keys(regs, expect_rids):
		return "state.regions 必须且只能包含激活国 2 个地区"
	# 先造旧 7 键视图，原样复用 W3-01 整套相对/一致性校验（人口、劳力、历史）。
	var old_state: Dictionary = {"active_nation_id": active_nation_id(), "regions": {}}
	for rid in expect_rids:
		var reg0: Variant = regs[rid]
		if typeof(reg0) != TYPE_DICTIONARY:
			return "state.regions.%s 必须为字典" % rid
		var r0: Dictionary = reg0 as Dictionary
		if not _has_exact_keys(r0, ["id", "name", "nation_id", "cohorts", "labor_month", "labor_archive", "labor_raw_basis", "plots", "seed_store", "byproducts"]):
			return "state.regions.%s 字段不符（v2 应为 10 键）" % rid
		var old_reg: Dictionary = r0.duplicate(true)
		old_reg.erase("plots")
		old_reg.erase("seed_store")
		old_reg.erase("byproducts")
		old_state["regions"][rid] = old_reg
	var old_err: String = _validate_state(old_state)
	if old_err != "":
		return old_err
	# 新字段：每地区 3 块地、6 作物种子、1 副产品账户。
	var seed_keys: Array = []
	for crop in _tables["crops"]["crops"]:
		seed_keys.append(str(crop["id"]))
	var seen_plots: Dictionary = {}
	for rid in expect_rids:
		var r: Dictionary = regs[rid]
		var lands: Dictionary = Agronomy.initial_region_entry(_tables, rid)
		if lands.is_empty():
			return "初始地块表缺少地区 %s" % rid
		if typeof(r["plots"]) != TYPE_ARRAY:
			return "state.regions.%s.plots 必须为数组" % rid
		var plots: Array = r["plots"]
		if plots.size() != (lands["plots"] as Array).size():
			return "state.regions.%s.plots 数量与静态表不符" % rid
		var seen_ids: Array = []
		var cultivable_count: int = 0
		for pv in plots:
			if typeof(pv) != TYPE_DICTIONARY:
				return "state.regions.%s.plots 元素必须为字典" % rid
			var p: Dictionary = pv as Dictionary
			if not _has_exact_keys(p, EconomyLoader.PLOT_KEYS):
				return "state.regions.%s.plots 字段不符（应为 14 键）" % rid
			if typeof(p["id"]) != TYPE_STRING or typeof(p["kind"]) != TYPE_STRING or typeof(p["status"]) != TYPE_STRING or typeof(p["crop_id"]) != TYPE_STRING or typeof(p["last_crop_id"]) != TYPE_STRING or typeof(p["cultivable"]) != TYPE_BOOL:
				return "state.regions.%s.plots 基本字段类型非法" % rid
			var pid: String = str(p["id"])
			if seen_plots.has(pid):
				return "state 中 plot_id 重复：%s" % pid
			seen_plots[pid] = true
			seen_ids.append(pid)
			var static_p: Dictionary = Agronomy.initial_plot_entry(_tables, pid)
			if static_p.is_empty():
				return "state 中存在未知 plot：%s" % pid
			if str(static_p["region_id"]) != rid or str(static_p["kind"]) != str(p["kind"]) or bool(static_p["cultivable"]) != bool(p["cultivable"]):
				return "plot %s 静态身份/地类/可耕性被篡改" % pid
			if not ValueUtils.is_integral(p["area_mu"]) or int(p["area_mu"]) != int(static_p["area_mu"]):
				return "plot %s 静态面积被篡改" % pid
			var perr: String = _validate_plot_public_shape(p, rid)
			if perr != "":
				return "plot %s %s" % [pid, perr]
			if bool(p["cultivable"]):
				cultivable_count += 1
			else:
				if str(p["status"]) != "idle" or str(p["crop_id"]) != "" or int(p["sown_abs_day"]) != -1 or int(p["expected_harvest_abs_day"]) != -1 or int(p["sown_area_mu"]) != 0 or int(p["fallow_since_abs_day"]) != -1 or str(p["last_crop_id"]) != "" or int(p["same_crop_streak"]) != 0 or int(p["fertility"]) != 0:
					return "非耕地 %s 不得带历史/在种/休耕/肥力" % pid
		if cultivable_count != 2:
			return "state.regions.%s 可耕地必须恰 2 块" % rid
		seen_ids.sort()
		var actual_ids: Array = []
		for p in plots:
			actual_ids.append(str(p["id"]))
		if actual_ids != seen_ids:
			return "state.regions.%s.plots 必须按 plot_id 升序" % rid
		if typeof(r["seed_store"]) != TYPE_DICTIONARY or not _has_exact_keys(r["seed_store"], seed_keys):
			return "state.regions.%s.seed_store 必须恰含六作物种子" % rid
		for cid in seed_keys:
			if not _is_int_in(r["seed_store"][cid], 0, MAX_FACT_VALUE):
				return "state.regions.%s.seed_store.%s 非法" % [rid, cid]
		if typeof(r["byproducts"]) != TYPE_DICTIONARY or not _has_exact_keys(r["byproducts"], ["fiber_units"]):
			return "state.regions.%s.byproducts 字段不符" % rid
		if not _is_int_in(r["byproducts"]["fiber_units"], 0, MAX_FACT_VALUE):
			return "state.regions.%s.byproducts.fiber_units 非法" % rid
	return ""


## 单块地 14 键类型/范围/三状态形状（不含历史闭环；历史回放另行核验）。
func _validate_plot_public_shape(p: Dictionary, rid: String) -> String:
	var is_cult: bool = bool(p["cultivable"])
	var area: int = int(p["area_mu"])
	if not _is_int_in(p["area_mu"], 1, MAX_FACT_VALUE):
		return "area_mu 非法"
	if not _is_int_in(p["fertility"], 0, 100):
		return "fertility 越界"
	for k in ["sown_abs_day", "expected_harvest_abs_day", "sown_area_mu", "same_crop_streak", "fallow_since_abs_day"]:
		if not ValueUtils.is_integral(p[k]):
			return "%s 必须为整数" % k
	for k2 in ["sown_abs_day", "expected_harvest_abs_day", "fallow_since_abs_day"]:
		if int(p[k2]) != -1 and not _is_int_in(p[k2], Agronomy.MIN_ABS_DAY, Agronomy.MAX_ABS_DAY):
			return "%s 绝对日越界" % k2
	if not _is_int_in(p["sown_area_mu"], 0, MAX_FACT_VALUE) or not _is_int_in(p["same_crop_streak"], 0, MAX_FACT_VALUE):
		return "sown_area_mu/same_crop_streak 越界"
	var status: String = str(p["status"])
	if not ["idle", "fallow", "growing"].has(status):
		return "status 非法"
	var cid: String = str(p["crop_id"])
	var last_crop: String = str(p["last_crop_id"])
	if last_crop != "" and _crop_or_error(last_crop).is_empty():
		return "last_crop_id 未知作物"
	if last_crop == "" and int(p["same_crop_streak"]) != 0:
		return "空 last_crop 必须 streak=0"
	if not is_cult:
		if str(p["kind"]) != "pasture" and str(p["kind"]) != "marsh" and str(p["kind"]) != "woodland" and str(p["kind"]) != "hillside":
			return "非耕地 kind 非法"
		return ""
	if status == "idle" or status == "fallow":
		if cid != "" or int(p["sown_abs_day"]) != -1 or int(p["expected_harvest_abs_day"]) != -1 or int(p["sown_area_mu"]) != 0:
			return "%s 不得带在生作物字段" % status
		if status == "idle" and int(p["fallow_since_abs_day"]) != -1:
			return "idle 的 fallow_since_abs_day 必须为 -1"
		if status == "fallow" and int(p["fallow_since_abs_day"]) == -1:
			return "fallow 必须带休耕起始绝对日"
	elif status == "growing":
		var crop: Dictionary = _crop_or_error(cid)
		if crop.is_empty():
			return "growing 未知作物"
		if not (crop["kind_allowed"] as Array).has(str(p["kind"])):
			return "growing 作物与地类不匹配"
		if int(crop["suitability_by_region_bp"][rid]) <= 0:
			return "growing 作物在该地区不适宜"
		if int(p["sown_area_mu"]) < 1 or int(p["sown_area_mu"]) > area:
			return "growing sown_area_mu 越界"
		if int(p["fallow_since_abs_day"]) != -1:
			return "growing 的 fallow_since_abs_day 必须为 -1"
		if int(p["sown_abs_day"]) == -1 or int(p["expected_harvest_abs_day"]) == -1:
			return "growing 缺少播期/成熟期绝对日"
		if int(p["expected_harvest_abs_day"]) != int(p["sown_abs_day"]) + int(crop["grow_days"]):
			return "growing expected 与 grow_days 不符"
		if not Agronomy.is_planting_abs_allowed(crop, int(p["sown_abs_day"])):
			return "growing 播种日不在播期窗"
	return ""


func _validate_v2_idempotency_keys(expected_year: int, expected_month: int) -> String:
	var current_idx: int = expected_year * 12 + (expected_month - 1)
	var first_idx: int = -770 * 12
	if current_idx < first_idx:
		return "当前年月早于 v2 初始年月"
	var seen_fallow: Dictionary = {}
	var seen_year_end: Dictionary = {}
	for k in _idempotency_keys.keys():
		if typeof(k) != TYPE_STRING or str(k) == "":
			return "idempotency_keys 键非法"
		var ks: String = str(k)
		var parts: PackedStringArray = ks.split("|")
		var nation: String = ""
		var y_str: String = ""
		var m_str: String = ""
		if parts.size() == 5 and parts[0] == "year_end_population" and parts[2] == "all_regions":
			nation = parts[1]
			y_str = parts[3]
			m_str = parts[4]
		elif parts.size() == 4 and parts[0] == "fallow_recovery":
			nation = parts[1]
			y_str = parts[2]
			m_str = parts[3]
		else:
			return "idempotency_keys 含未知格式键：%s" % ks
		if not EconomyLoader.NATION_IDS.has(nation) or nation != active_nation_id():
			return "idempotency_keys 国家非法：%s" % ks
		if not y_str.is_valid_int() or not m_str.is_valid_int():
			return "idempotency_keys 年月非整数：%s" % ks
		var y: int = int(y_str)
		var m: int = int(m_str)
		if not _is_int_in(y, -100000, 100000) or not _is_int_in(m, 1, 12):
			return "idempotency_keys 年月越界：%s" % ks
		var canonical_key: String = ("fallow_recovery|%s|%d|%d" % [nation, y, m]) if parts[0] == "fallow_recovery" else ("year_end_population|%s|all_regions|%d|%d" % [nation, y, m])
		if ks != canonical_key:
			return "idempotency_keys 含非规范键：%s（应为 %s）" % [ks, canonical_key]
		var idx: int = y * 12 + (m - 1)
		# TickEngine 在推进时钟之前运行当日阶段：某月 30 日的结算，只有进入次月 1 日后才出现在持久状态。
		# 因此当前月及其以后、或早于 v2 初始年月的幂等键都不可能是合法会话状态。
		if idx >= current_idx:
			return "idempotency_keys 含尚未结算的当月/未来账期：%s" % ks
		if idx < first_idx:
			return "idempotency_keys 早于 v2 初始年月：%s" % ks
		if parts[0] == "fallow_recovery":
			seen_fallow[idx] = true
		else:
			if m != 12:
				return "year_end_population 幂等键月份必须为 12：%s" % ks
			seen_year_end[y] = true
	# 每个月末结算都应持有一个持久幂等键，即使当月没有任何地块写出恢复事实。
	for idx2 in range(first_idx, current_idx):
		if not seen_fallow.has(idx2):
			var fy: int = Agronomy.floor_div(idx2, 12)
			var fm: int = idx2 - fy * 12 + 1
			return "idempotency_keys 缺少已结算月份 fallow_recovery|%s|%d|%d" % [active_nation_id(), fy, fm]
	# 每个已经过去的年都应有岁末人口幂等键（W3-01 既有账本事实；v2 严格恢复一并核验）。
	for cy in range(-770, expected_year):
		if not seen_year_end.has(cy):
			return "idempotency_keys 缺少已结算年度 year_end_population|%s|all_regions|%d|12" % [active_nation_id(), cy]
	return ""


## 从冻结初始地块出发按 ledger 顺序重放全部农艺事实；最终 plots/seed_store/byproducts 必须逐值等于快照。
func _validate_agronomy_replay(expected_year: int, expected_month: int, expected_day: int) -> String:
	var today_abs: int = Agronomy.abs_day(expected_year, expected_month, expected_day)
	var today_ord: int = expected_year * 360 + (expected_month - 1) * 30 + (expected_day - 1)
	var active: Array = _ordered_region_ids()
	var sim_plots: Dictionary = {}
	var sim_seed: Dictionary = {}
	var sim_by: Dictionary = {}
	for rid in active:
		var lands: Dictionary = Agronomy.initial_region_entry(_tables, rid)
		var arr: Array = []
		for ip in lands["plots"]:
			arr.append((ip as Dictionary).duplicate(true))
		sim_plots[rid] = arr
		sim_seed[rid] = (lands["seed_store"] as Dictionary).duplicate(true)
		sim_by[rid] = (lands["byproducts"] as Dictionary).duplicate(true)
	var bands: Array = _tables["soil_params"]["fallow_recovery_bands"]
	for f in _ledger:
		var kind: String = str(f["kind"])
		var dd: Dictionary = f["date"]
		var fd_ord: int = int(dd["year"]) * 360 + (int(dd["month"]) - 1) * 30 + (int(dd["day"]) - 1)
		if fd_ord > today_ord:
			return "ledger[%d] 事实日期晚于当前会话日期" % int(f["fact_id"])
		if not ["sow", "harvest", "fallow_start", "fallow_recovery"].has(kind):
			continue
		var rid: String = str(f["region_id"])
		var pid: String = str(f["plot_id"])
		var fact_abs: int = Agronomy.abs_day(int(dd["year"]), int(dd["month"]), int(dd["day"]))
		var plot: Dictionary = {}
		for p in sim_plots[rid]:
			if str(p["id"]) == pid:
				plot = p
				break
		if plot.is_empty():
			return "ledger[%d] 重放找不到地块 %s" % [int(f["fact_id"]), pid]
		if kind == "sow":
			if not bool(plot["cultivable"]) or (str(plot["status"]) != "idle" and str(plot["status"]) != "fallow"):
				return "ledger[%d] sow 重放时地块不可播" % int(f["fact_id"])
			var crop: Dictionary = _crop_or_error(str(f["crop_id"]))
			if crop.is_empty() or not (crop["kind_allowed"] as Array).has(str(plot["kind"])) or int(crop["suitability_by_region_bp"][rid]) <= 0 or not Agronomy.is_planting_abs_allowed(crop, fact_abs):
				return "ledger[%d] sow 重放时作物/地类/日历不合法" % int(f["fact_id"])
			var requested: int = int(f["requested_area_mu"])
			if requested < 1 or requested > int(plot["area_mu"]):
				return "ledger[%d] sow 重放面积越界" % int(f["fact_id"])
			var rate: int = int(crop["seed_rate_he_per_mu"])
			var balance: int = int(sim_seed[rid][str(f["crop_id"])])
			var strict: bool = bool(f["strict_requested"])
			var expected_sown: int = 0
			if strict:
				if balance < requested * rate:
					return "ledger[%d] sow strict 在重放时种子不足" % int(f["fact_id"])
				expected_sown = requested
			else:
				expected_sown = mini(requested, Agronomy.floor_div(balance, rate))
				if expected_sown < 1:
					return "ledger[%d] sow 重放时无可负担面积" % int(f["fact_id"])
			if int(f["sown_area_mu"]) != expected_sown or int(f["seed_used_he"]) != expected_sown * rate or int(f["seed_shortfall_mu"]) != requested - expected_sown or int(f["seed_shortfall_he"]) != (requested - expected_sown) * rate:
				return "ledger[%d] sow 重放面积/用种/缺种与事实不符" % int(f["fact_id"])
			if int(f["seed_balance_before_he"]) != balance or int(f["seed_balance_after_he"]) != balance - expected_sown * rate:
				return "ledger[%d] sow 重放种子余额与事实不符" % int(f["fact_id"])
			if int(f["sown_abs_day"]) != fact_abs or int(f["expected_harvest_abs_day"]) != fact_abs + int(crop["grow_days"]):
				return "ledger[%d] sow 重放日期与事实不符" % int(f["fact_id"])
			sim_seed[rid][str(f["crop_id"])] = balance - expected_sown * rate
			plot["status"] = "growing"
			plot["crop_id"] = str(f["crop_id"])
			plot["sown_abs_day"] = fact_abs
			plot["expected_harvest_abs_day"] = fact_abs + int(crop["grow_days"])
			plot["sown_area_mu"] = expected_sown
			plot["fallow_since_abs_day"] = -1
		elif kind == "harvest":
			if str(plot["status"]) != "growing" or str(plot["crop_id"]) != str(f["crop_id"]):
				return "ledger[%d] harvest 重放时地块不在种该作物" % int(f["fact_id"])
			var crop2: Dictionary = _crop_or_error(str(f["crop_id"]))
			var expected2: int = int(plot["expected_harvest_abs_day"])
			if fact_abs < expected2 or fact_abs != int(f["harvest_abs_day"]):
				return "ledger[%d] harvest 重放时未熟或收获日不符" % int(f["fact_id"])
			if int(f["sown_abs_day"]) != int(plot["sown_abs_day"]) or expected2 != int(f["expected_harvest_abs_day"]) or int(f["sown_area_mu"]) != int(plot["sown_area_mu"]) or int(f["plot_area_mu"]) != int(plot["area_mu"]):
				return "ledger[%d] harvest 重放田间信息与事实不符" % int(f["fact_id"])
			var before: int = int(plot["fertility"])
			var soil_bp: int = int(_tables["soil_params"]["fertility_factor_bp_by_fertility"][before])
			var suit_bp: int = int(crop2["suitability_by_region_bp"][rid])
			var out_bd: Dictionary = Agronomy.output_breakdown(crop2, suit_bp, soil_bp, int(plot["sown_area_mu"]))
			var fb: Dictionary = Agronomy.fertility_breakdown(before, int(plot["area_mu"]), int(plot["sown_area_mu"]), crop2, str(plot["last_crop_id"]), int(plot["same_crop_streak"]))
			var new_streak: int = Agronomy.next_streak(str(plot["last_crop_id"]), int(plot["same_crop_streak"]), str(f["crop_id"]))
			if bool(f["timely"]) != Agronomy.is_timely(crop2, expected2, fact_abs):
				return "ledger[%d] harvest 重放 timely 不符" % int(f["fact_id"])
			if int(f["same_crop_streak_before"]) != int(plot["same_crop_streak"]) or int(f["same_crop_streak_after"]) != new_streak:
				return "ledger[%d] harvest 重放 streak 不符" % int(f["fact_id"])
			if EconomyLoader.canonical_text(out_bd) != EconomyLoader.canonical_text(f["output_breakdown"]):
				return "ledger[%d] harvest 重放产出明细与事实不符" % int(f["fact_id"])
			if EconomyLoader.canonical_text(fb) != EconomyLoader.canonical_text(f["fertility_breakdown"]):
				return "ledger[%d] harvest 重放地力明细与事实不符" % int(f["fact_id"])
			if str(crop2["output_kind"]) == "fiber":
				var next_fiber: int = int(sim_by[rid]["fiber_units"]) + int(out_bd["output_units"])
				if next_fiber > MAX_FACT_VALUE:
					return "ledger[%d] harvest 重放纤维累计超上限" % int(f["fact_id"])
				sim_by[rid]["fiber_units"] = next_fiber
			plot["status"] = "idle"
			plot["crop_id"] = ""
			plot["sown_abs_day"] = -1
			plot["expected_harvest_abs_day"] = -1
			plot["sown_area_mu"] = 0
			plot["fallow_since_abs_day"] = -1
			plot["last_crop_id"] = str(f["crop_id"])
			plot["same_crop_streak"] = new_streak
			plot["fertility"] = int(fb["after"])
		elif kind == "fallow_start":
			if not bool(plot["cultivable"]) or str(plot["status"]) != "idle":
				return "ledger[%d] fallow_start 重放时地块非空闲可耕地" % int(f["fact_id"])
			if int(f["fertility_at_start"]) != int(plot["fertility"]) or int(f["same_crop_streak_at_start"]) != int(plot["same_crop_streak"]):
				return "ledger[%d] fallow_start 重放地力/连作与事实不符" % int(f["fact_id"])
			plot["status"] = "fallow"
			plot["fallow_since_abs_day"] = fact_abs
		elif kind == "fallow_recovery":
			var month_first: int = Agronomy.abs_day(int(dd["year"]), int(dd["month"]), 1)
			if str(plot["status"]) != "fallow" or int(plot["fallow_since_abs_day"]) > month_first:
				return "ledger[%d] fallow_recovery 重放时未满足整月休耕" % int(f["fact_id"])
			var b: int = int(plot["fertility"])
			var pts: int = Agronomy.recovery_points(b, bands)
			var st0: int = int(plot["same_crop_streak"])
			if pts < 0 or (pts == 0 and st0 == 0):
				return "ledger[%d] fallow_recovery 不应写事实或带宽非法" % int(f["fact_id"])
			var af: int = mini(100, b + pts)
			if int(f["fertility_before"]) != b or int(f["recovery_points"]) != af - b or int(f["fertility_after"]) != af or int(f["same_crop_streak_before"]) != st0 or int(f["same_crop_streak_after"]) != 0:
				return "ledger[%d] fallow_recovery 重放数值与事实不符" % int(f["fact_id"])
			plot["fertility"] = af
			plot["same_crop_streak"] = 0
	for rid2 in active:
		var cur_plots: Array = _state["regions"][rid2]["plots"]
		var sim_plots_arr: Array = sim_plots[rid2]
		if cur_plots.size() != sim_plots_arr.size():
			return "state.regions.%s.plots 与农艺账本重放结果数量不符" % rid2
		for i in range(cur_plots.size()):
			if EconomyLoader.canonical_text(cur_plots[i]) != EconomyLoader.canonical_text(sim_plots_arr[i]):
				return "state.regions.%s.plots[%s] 与农艺账本重放结果不符" % [rid2, str((sim_plots_arr[i] as Dictionary)["id"])]
		if EconomyLoader.canonical_text(_state["regions"][rid2]["seed_store"]) != EconomyLoader.canonical_text(sim_seed[rid2]):
			return "state.regions.%s.seed_store 与播种事实重放不符" % rid2
		if EconomyLoader.canonical_text(_state["regions"][rid2]["byproducts"]) != EconomyLoader.canonical_text(sim_by[rid2]):
			return "state.regions.%s.byproducts 与麻收获事实重放不符" % rid2
	for f2 in _ledger:
		if str(f2["kind"]) == "fallow_recovery":
			var d2: Dictionary = f2["date"]
			var k2: String = "fallow_recovery|%s|%d|%d" % [active_nation_id(), int(d2["year"]), int(d2["month"])]
			if not _idempotency_keys.has(k2):
				return "农艺账本含 fallow_recovery 事实但缺少持久幂等键：%s" % k2
	return _validate_fallow_recovery_schedule(expected_year, expected_month, expected_day)


## 月末休耕恢复的独立应然重算：每个已闭账月份按当月最后状态计算应恢复集合，
## 再与账本中该月 fallow_recovery 事实逐条核对。用来识别“删掉事实并回退地力但保留幂等键”、
## “同月同地块重复恢复”以及缺失/多余恢复；快照校验不能只靠“账本里的恢复事实自身数值闭合”。
func _validate_fallow_recovery_schedule(expected_year: int, expected_month: int, expected_day: int) -> String:
	var today_ord: int = expected_year * 360 + (expected_month - 1) * 30 + (expected_day - 1)
	var first_ord: int = -770 * 360
	var active: Array = _ordered_region_ids()
	var sim_plots: Dictionary = {}
	for rid in active:
		var lands: Dictionary = Agronomy.initial_region_entry(_tables, rid)
		var arr: Array = []
		for ip in lands["plots"]:
			arr.append((ip as Dictionary).duplicate(true))
		arr.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return str(a["id"]) < str(b["id"]))
		sim_plots[rid] = arr
	var bands: Array = _tables["soil_params"]["fallow_recovery_bands"]
	var first_idx: int = -770 * 12
	var current_idx: int = expected_year * 12 + (expected_month - 1)
	var cursor: int = 0
	var prev_ord: int = -9223372036854775807
	for m_idx in range(first_idx, current_idx + 1):
		var my: int = Agronomy.floor_div(m_idx, 12)
		var mm: int = m_idx - my * 12 + 1
		var month_first_abs: int = Agronomy.abs_day(my, mm, 1)
		var bound_ord: int = today_ord if m_idx == current_idx else (my * 360 + (mm - 1) * 30 + 29)
		var actual_recoveries: Array = []
		var recovery_started: bool = false
		while cursor < _ledger.size():
			var f: Dictionary = _ledger[cursor]
			var dd: Dictionary = f["date"]
			var fd_ord: int = int(dd["year"]) * 360 + (int(dd["month"]) - 1) * 30 + (int(dd["day"]) - 1)
			if fd_ord > bound_ord:
				break
			if fd_ord < first_ord:
				return "农艺重算：ledger[%d] 日期早于 v2 初始日" % int(f["fact_id"])
			if fd_ord < prev_ord:
				return "农艺重算：ledger[%d] 事实日期倒序" % int(f["fact_id"])
			if fd_ord > today_ord:
				return "农艺重算：ledger[%d] 事实日期晚于当前会话日期" % int(f["fact_id"])
			prev_ord = fd_ord
			var kind: String = str(f["kind"])
			if not ["sow", "harvest", "fallow_start", "fallow_recovery"].has(kind):
				cursor += 1
				continue
			if kind == "fallow_recovery":
				if m_idx >= current_idx:
					return "农艺重算：ledger[%d] 当前账期尚未闭账，不应已有 fallow_recovery 事实" % int(f["fact_id"])
				if int(dd["year"]) != my or int(dd["month"]) != mm or int(dd["day"]) != 30:
					return "农艺重算：ledger[%d] fallow_recovery 必须记在账期月末 day=30" % int(f["fact_id"])
				actual_recoveries.append(f)
				recovery_started = true
				cursor += 1
				continue
			if recovery_started:
				return "农艺重算：ledger[%d] 月末恢复后同账期不得再接农艺操作" % int(f["fact_id"])
			var rid: String = str(f["region_id"])
			var pid: String = str(f["plot_id"])
			var fact_abs: int = Agronomy.abs_day(int(dd["year"]), int(dd["month"]), int(dd["day"]))
			var plot: Dictionary = {}
			for p in sim_plots[rid]:
				if str(p["id"]) == pid:
					plot = p
					break
			if plot.is_empty():
				return "农艺重算：ledger[%d] 找不到地块 %s" % [int(f["fact_id"]), pid]
			if kind == "sow":
				plot["status"] = "growing"
				plot["crop_id"] = str(f["crop_id"])
				plot["sown_abs_day"] = int(f["sown_abs_day"])
				plot["expected_harvest_abs_day"] = int(f["expected_harvest_abs_day"])
				plot["sown_area_mu"] = int(f["sown_area_mu"])
				plot["fallow_since_abs_day"] = -1
			elif kind == "harvest":
				var crop: Dictionary = _crop_or_error(str(f["crop_id"]))
				if crop.is_empty():
					return "农艺重算：ledger[%d] 收获未知作物" % int(f["fact_id"])
				var fb: Dictionary = Agronomy.fertility_breakdown(int(plot["fertility"]), int(plot["area_mu"]), int(plot["sown_area_mu"]), crop, str(plot["last_crop_id"]), int(plot["same_crop_streak"]))
				var ns4: int = Agronomy.next_streak(str(plot["last_crop_id"]), int(plot["same_crop_streak"]), str(f["crop_id"]))
				plot["status"] = "idle"
				plot["crop_id"] = ""
				plot["sown_abs_day"] = -1
				plot["expected_harvest_abs_day"] = -1
				plot["sown_area_mu"] = 0
				plot["fallow_since_abs_day"] = -1
				plot["last_crop_id"] = str(f["crop_id"])
				plot["same_crop_streak"] = ns4
				plot["fertility"] = int(fb["after"])
			elif kind == "fallow_start":
				plot["status"] = "fallow"
				plot["fallow_since_abs_day"] = fact_abs
			cursor += 1
		if m_idx == current_idx:
			continue
		var expected: Array = []
		for rid3 in active:
			for p3 in sim_plots[rid3]:
				if str(p3["status"]) != "fallow" or int(p3["fallow_since_abs_day"]) > month_first_abs:
					continue
				var b3: int = int(p3["fertility"])
				var pts3: int = Agronomy.recovery_points(b3, bands)
				if pts3 < 0:
					return "农艺重算：账期 %d-%02d 地块 %s 休耕地力带宽非法" % [my, mm, str(p3["id"])]
				var a3: int = mini(100, b3 + pts3)
				var st3: int = int(p3["same_crop_streak"])
				if pts3 == 0 and st3 == 0:
					continue
				expected.append({"region_id": rid3, "plot_id": str(p3["id"]), "fertility_before": b3, "recovery_points": a3 - b3, "fertility_after": a3, "same_crop_streak_before": st3, "same_crop_streak_after": 0})
		var seen: Dictionary = {}
		for rf in actual_recoveries:
			var rk: String = str(rf["region_id"]) + "|" + str(rf["plot_id"])
			if seen.has(rk):
				return "农艺重算：账期 %d-%02d 同月同地块重复 fallow_recovery：%s" % [my, mm, rk]
			seen[rk] = true
		if actual_recoveries.size() != expected.size():
			return "农艺重算：账期 %d-%02d fallow_recovery 事实数不符（账本 %d 条，应恢复 %d 条；缺失或多余）" % [my, mm, actual_recoveries.size(), expected.size()]
		for j in range(expected.size()):
			var e: Dictionary = expected[j]
			var a: Dictionary = actual_recoveries[j]
			for key in ["region_id", "plot_id", "fertility_before", "recovery_points", "fertility_after", "same_crop_streak_before", "same_crop_streak_after"]:
				if a[key] != e[key]:
					return "农艺重算：账期 %d-%02d fallow_recovery 第%d条 %s 与应恢复不符（应 %s，实 %s）" % [my, mm, j + 1, key, str(e[key]), str(a[key])]
		for rid4 in active:
			for p4 in sim_plots[rid4]:
				if str(p4["status"]) != "fallow" or int(p4["fallow_since_abs_day"]) > month_first_abs:
					continue
				var b4: int = int(p4["fertility"])
				var pts4: int = Agronomy.recovery_points(b4, bands)
				var a4: int = mini(100, b4 + pts4)
				if pts4 == 0 and int(p4["same_crop_streak"]) == 0:
					continue
				p4["fertility"] = a4
				p4["same_crop_streak"] = 0
	if cursor != _ledger.size():
		return "农艺重算：ledger 余下事实日期晚于当前会话日期，无法重放"
	return ""


func _validate_v2_fact_dates(expected_year: int, expected_month: int, expected_day: int) -> String:
	var today_ord: int = expected_year * 360 + (expected_month - 1) * 30 + (expected_day - 1)
	for f in _ledger:
		var d: Dictionary = f["date"]
		var ord_value: int = int(d["year"]) * 360 + (int(d["month"]) - 1) * 30 + (int(d["day"]) - 1)
		if ord_value > today_ord:
			return "ledger[%d] 日期晚于当前会话日期" % int(f["fact_id"])
	return ""


## W3-02 专用严格加载入口：v2 五表校验/哈希；日期不得早于初态日；全部旧字段 + 地块/种子/账本重放核验。
static func from_snapshot_v2(snapshot: Variant, tables_input: Variant, expected_year: int, expected_month: int, expected_day: int = 1) -> Dictionary:
	if expected_month < 1 or expected_month > 12:
		return {"ok": false, "error": "期望月份必须在 1..12"}
	if expected_day < 1 or expected_day > 30:
		return {"ok": false, "error": "期望日必须在 1..30"}
	if typeof(snapshot) != TYPE_DICTIONARY:
		return {"ok": false, "error": "economy 快照必须为字典"}
	var initial_abs: int = Agronomy.abs_day(-770, 1, 1)
	var today_abs: int = Agronomy.abs_day(expected_year, expected_month, expected_day)
	if today_abs < initial_abs:
		return {"ok": false, "error": "BEFORE_INITIAL_DAY：当前日期早于冬麦—土地插件的初始绝对日"}
	var raw: Dictionary = snapshot as Dictionary
	if not _has_exact_keys(raw, SNAPSHOT_KEYS):
		return {"ok": false, "error": "economy 快照顶层字段不符"}
	var tr: Dictionary = EconomyLoader.validate_tables_v2(tables_input)
	if not bool(tr.get("ok", false)):
		return {"ok": false, "error": str(tr.get("error", "数据表校验失败"))}
	var tables: Dictionary = tr["tables"]
	var hash: String = str(tr["table_hash"])
	var norm: Variant = EconomyLoader._normalize_integral(raw)
	if typeof(norm) != TYPE_DICTIONARY:
		return {"ok": false, "error": "economy 快照规范化失败"}
	var snap: Dictionary = norm as Dictionary
	if not _is_int_in(snap["w3_economy_schema_version"], 2, 2):
		return {"ok": false, "error": "w3_economy_schema_version 必须为 2"}
	if typeof(snap["table_hash"]) != TYPE_STRING or str(snap["table_hash"]) != hash:
		return {"ok": false, "error": "table_hash 与五表 v2 数据表不一致"}
	if not _is_int_in(snap["next_fact_id"], 1, 9007199254740992) or not _is_int_in(snap["next_lot_id"], 1, 9007199254740992) or not _is_int_in(snap["next_request_id"], 1, 9007199254740992):
		return {"ok": false, "error": "经济快照计数器必须为正整数"}
	if typeof(snap["idempotency_keys"]) != TYPE_DICTIONARY or typeof(snap["remainder_carries"]) != TYPE_DICTIONARY:
		return {"ok": false, "error": "idempotency_keys/remainder_carries 必须为字典"}
	for k in snap["idempotency_keys"].keys():
		if typeof(k) != TYPE_STRING or str(k) == "" or typeof(snap["idempotency_keys"][k]) != TYPE_BOOL or not bool(snap["idempotency_keys"][k]):
			return {"ok": false, "error": "idempotency_keys 非法"}
	for k in snap["remainder_carries"].keys():
		if typeof(k) != TYPE_STRING or str(k) == "" or not _is_int_in(snap["remainder_carries"][k], 0, 9999):
			return {"ok": false, "error": "remainder_carries 非法"}
	if typeof(snap["ledger"]) != TYPE_ARRAY:
		return {"ok": false, "error": "ledger 必须为数组"}
	var core: RefCounted = load("res://godot/scripts/economy/economy_core.gd").new()
	core._setup(tables, hash, 2)
	var cand_state: Variant = snap["state"]
	if typeof(cand_state) != TYPE_DICTIONARY or typeof(cand_state.get("active_nation_id", null)) != TYPE_STRING or not EconomyLoader.NATION_IDS.has(str(cand_state["active_nation_id"])):
		return {"ok": false, "error": "state.active_nation_id/regions 非法"}
	core._state = {"active_nation_id": str(cand_state["active_nation_id"]), "regions": {}}
	var st_err: String = core._validate_state_v2(snap["state"])
	if st_err != "":
		return {"ok": false, "error": st_err}
	core._state = (snap["state"] as Dictionary).duplicate(true)
	for reg in core._state["regions"].values():
		(reg["cohorts"] as Array).sort_custom(core._cohort_less)
	var clock_err: String = ""
	var prev_year: int = expected_year
	var prev_month: int = expected_month - 1
	if prev_month == 0:
		prev_month = 12
		prev_year -= 1
	for rid in core._ordered_region_ids():
		var clock_lm: Dictionary = core._state["regions"][rid]["labor_month"]
		var lm_y: int = int(clock_lm["year"])
		var lm_m: int = int(clock_lm["month"])
		var is_current: bool = lm_y == expected_year and lm_m == expected_month
		var is_prev_cache: bool = expected_day == 1 and lm_y == prev_year and lm_m == prev_month
		if not is_current and not is_prev_cache:
			clock_err = "state.regions.%s labor_month=%d-%02d 与真实时钟 %d-%02d-%02d 不一致" % [rid, lm_y, lm_m, expected_year, expected_month, expected_day]
			break
	if clock_err != "":
		return {"ok": false, "error": clock_err}
	var ledger: Array = snap["ledger"]
	if int(snap["next_fact_id"]) != ledger.size() + 1:
		return {"ok": false, "error": "next_fact_id 必须等于 ledger.size()+1"}
	var max_request_id: int = 0
	for i in range(ledger.size()):
		var ferr: String = core._check_fact(ledger[i], i + 1)
		if ferr != "":
			return {"ok": false, "error": ferr}
		if str(ledger[i]["kind"]) == "labor_allocation":
			max_request_id = maxi(max_request_id, int(ledger[i]["request_id"]))
	for rid2 in core._state["regions"].keys():
		for d in core._state["regions"][rid2]["labor_month"]["demands"]:
			max_request_id = maxi(max_request_id, int(d["request_id"]))
		for ad in core._state["regions"][rid2]["labor_archive"]:
			max_request_id = maxi(max_request_id, int(ad["request_id"]))
	if int(snap["next_request_id"]) <= max_request_id:
		return {"ok": false, "error": "next_request_id 必须大于已用 request_id"}
	core._ledger = ledger.duplicate(true)
	core._next_fact_id = int(snap["next_fact_id"])
	core._next_lot_id = int(snap["next_lot_id"])
	core._next_request_id = int(snap["next_request_id"])
	core._idempotency_keys = (snap["idempotency_keys"] as Dictionary).duplicate(true)
	core._remainder_carries = (snap["remainder_carries"] as Dictionary).duplicate(true)
	var idem_err: String = core._validate_v2_idempotency_keys(expected_year, expected_month)
	if idem_err != "":
		return {"ok": false, "error": idem_err}
	var dates_err: String = core._validate_v2_fact_dates(expected_year, expected_month, expected_day)
	if dates_err != "":
		return {"ok": false, "error": dates_err}
	var replay_err: String = core._validate_agronomy_replay(expected_year, expected_month, expected_day)
	if replay_err != "":
		return {"ok": false, "error": replay_err}
	var basis_err: String = core._validate_labor_basis_against_ledger()
	if basis_err != "":
		return {"ok": false, "error": basis_err}
	var audit_err: String = core._validate_labor_ledger_consistency(expected_year, expected_month, expected_day)
	if audit_err != "":
		return {"ok": false, "error": audit_err}
	return {"ok": true, "error": "", "core": core, "table_hash": hash}
