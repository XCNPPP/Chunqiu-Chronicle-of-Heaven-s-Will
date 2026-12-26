extends RefCounted
## W3-01 经济规则内核（人口、岁末出生/死亡/年龄推进、月度劳力容量与工日账、同国迁移、隐户依附）。
## 纯确定性、整数定点；只由 EconomySession 在事务检查点内调用。不依赖 UI/W2/文件系统/存档。

const ValueUtils = preload("res://godot/scripts/core/value_utils.gd")
const EconomyLoader = preload("res://godot/scripts/economy/economy_loader.gd")

const ECONOMY_SNAPSHOT_VERSION := 1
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


func _setup(tables: Dictionary, table_hash: String) -> void:
	_tables = tables
	_params = tables["population_params"]
	_table_hash = table_hash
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
		"w3_economy_schema_version": ECONOMY_SNAPSHOT_VERSION,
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
