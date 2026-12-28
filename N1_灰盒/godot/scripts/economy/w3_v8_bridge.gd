extends RefCounted
## W3 v8 受控桥（bridge_v1）：W3 与 W4 之间唯一的受控写入口。
## 不设 class_name；core/granary/session 通过 load("res://godot/scripts/economy/w3_v8_bridge.gd") 惰性加载本文件。
## 本文件 preload economy_session.gd；session 不 preload 本文件，无循环。
## 桥实例只持有 _core/_rules，绝不持有 session，避免引用环。

const ValueUtils = preload("res://godot/scripts/core/value_utils.gd")
const EconomyCore = preload("res://godot/scripts/economy/economy_core.gd")
const GranaryV4 = preload("res://godot/scripts/economy/granary_v4.gd")
const EconomySession = preload("res://godot/scripts/economy/economy_session.gd")

## 全部 output_kind=="grain" 的作物 id 升序（依据 data/w3/w3_crops.json；hemp 为 fiber 不计入）。
const GRAIN_CROP_IDS: Array = ["broomcorn", "millet", "rice", "soybean", "wheat"]
const W4_BRIDGE_USES: Array = ["w4_corvee", "w4_extract"]

const WITHDRAWAL_KEYS: Array = ["bridge_id", "region_id", "amount_he", "rent_fact_id", "w3_general_fact_id", "year", "month", "day"]
const LABOR_KEYS: Array = ["bridge_id", "region_id", "use", "days_needed", "days_granted", "shortfall_days", "demander_id", "priority", "require_full", "year", "month", "day", "w3_request_id"]
const BRIDGE_FACT_KEYS: Array = ["fact_id", "kind", "date", "region_id", "granary_id", "account", "reason", "crop_candidates", "selection", "qty_he", "withdrawals", "total_before_he", "total_after_he", "bridge_id", "rent_fact_id"]
const WITHDRAWAL_ITEM_KEYS: Array = ["lot_id", "crop_id", "quantity_he", "stored_day", "age_days", "source_fact_id"]

var _core: RefCounted = null
var _rules: RefCounted = null
var _bridge_v1: Dictionary = {}


func _init() -> void:
	_bridge_v1 = {"version": 1, "seq": 0, "withdrawals": [], "labor_requests": []}


# ============================================================ 通用校验助手

static func _exact_keys(d: Dictionary, keys: Array) -> bool:
	if d.size() != keys.size():
		return false
	for k in keys:
		if not d.has(k):
			return false
	return true


static func _str_array_equals(arr: Variant, expected: Array) -> bool:
	if typeof(arr) != TYPE_ARRAY:
		return false
	var a: Array = arr
	if a.size() != expected.size():
		return false
	for i in range(a.size()):
		if typeof(a[i]) != TYPE_STRING or str(a[i]) != str(expected[i]):
			return false
	return true


static func _date_error(year: Variant, month: Variant, day: Variant, label: String) -> String:
	if not ValueUtils.is_integral(year) or int(year) < -100000 or int(year) > 100000:
		return "%s year 非法" % label
	if not ValueUtils.is_integral(month) or int(month) < 1 or int(month) > 12:
		return "%s month 非法" % label
	if not ValueUtils.is_integral(day) or int(day) < 1 or int(day) > 30:
		return "%s day 非法" % label
	return ""


static func _fact_date_equals(date: Variant, year: int, month: int, day: int) -> bool:
	if typeof(date) != TYPE_DICTIONARY:
		return false
	var d: Dictionary = date
	if not _exact_keys(d, ["year", "month", "day"]):
		return false
	return int(d["year"]) == year and int(d["month"]) == month and int(d["day"]) == day


static func _bfail(code: String, message: String) -> Dictionary:
	return {"ok": false, "code": code, "message": message, "error": message, "facts": []}


static func _vpass() -> Dictionary:
	return {"ok": true, "code": "OK", "message": "", "error": ""}


static func _vfail(code: String, message: String) -> Dictionary:
	return {"ok": false, "code": code, "message": message, "error": message}


static func _replay_mismatch(err: String) -> Dictionary:
	return {"error": "GRANARY_REPLAY_WITHDRAWAL_MISMATCH：" + err, "produced": []}


# ============================================================ §5.1 创建与快照

static func create_v8_session(seed_value: Variant, clock_config: Dictionary, raw_registry: Dictionary, nation_id: String, w3_tables_v7: Dictionary, initial_args: Dictionary = {}) -> Dictionary:
	var res: Dictionary = EconomySession.create_v7(seed_value, clock_config, raw_registry, nation_id, w3_tables_v7, initial_args)
	if not bool(res.get("ok", false)):
		return res
	var session: RefCounted = res["session"]
	var core: RefCounted = session._core
	core._v8_bridge_enabled = true
	# 把每个区域当前 labor_month 的 allocated_by_use 补齐为 _labor_use_keys() 的 8 键（原 6 键值保留，w4 两键置 0）。
	var keys: Array = core._labor_use_keys()
	for rid in core._ordered_region_ids():
		var lm: Dictionary = core._state["regions"][rid]["labor_month"]
		var old_alloc: Dictionary = lm["allocated_by_use"]
		var new_alloc: Dictionary = {}
		for k in keys:
			new_alloc[k] = int(old_alloc.get(k, 0))
		lm["allocated_by_use"] = new_alloc
	var bridge: RefCounted = load("res://godot/scripts/economy/w3_v8_bridge.gd").new()
	bridge._core = core
	bridge._rules = session._rules
	session._bridge = bridge
	return {"ok": true, "error": "", "code": "OK", "message": "", "session": session}


func snapshot_bridge_v1() -> Dictionary:
	return _bridge_v1.duplicate(true)


func validate_v8_session() -> Dictionary:
	return validate_bridge_v1(_core.snapshot(), snapshot_bridge_v1(), _rules.clock_snapshot())


# ============================================================ §4 交叉校验（纯函数）

static func validate_bridge_v1(economy: Dictionary, bridge_v1: Variant, clock: Dictionary) -> Dictionary:
	# ---- §4.1 容器与回执结构 ----
	if typeof(bridge_v1) != TYPE_DICTIONARY:
		return _vfail("W4_BRIDGE_UNAVAILABLE", "bridge_v1 必须为字典")
	var bv: Dictionary = bridge_v1
	if not _exact_keys(bv, ["version", "seq", "withdrawals", "labor_requests"]):
		return _vfail("W4_BRIDGE_UNAVAILABLE", "bridge_v1 必须恰含 version/seq/withdrawals/labor_requests 四键")
	if not ValueUtils.is_integral(bv["version"]) or int(bv["version"]) != 1:
		return _vfail("W4_BRIDGE_UNAVAILABLE", "bridge_v1.version 必须为 1")
	if not ValueUtils.is_integral(bv["seq"]) or int(bv["seq"]) < 0:
		return _vfail("W4_BRIDGE_UNAVAILABLE", "bridge_v1.seq 必须为非负整数")
	if typeof(bv["withdrawals"]) != TYPE_ARRAY or typeof(bv["labor_requests"]) != TYPE_ARRAY:
		return _vfail("W4_BRIDGE_UNAVAILABLE", "withdrawals/labor_requests 必须为数组")
	var wds: Array = bv["withdrawals"]
	var lrs: Array = bv["labor_requests"]
	var seq: int = int(bv["seq"])
	if seq != wds.size() + lrs.size():
		return _vfail("W4_BRIDGE_UNAVAILABLE", "seq 必须等于 withdrawals.size()+labor_requests.size()")
	# 每组回执字段集合、bridge_id 归属与合并后 1..seq 无重无缺。
	var seen: Dictionary = {}
	for w in wds:
		if typeof(w) != TYPE_DICTIONARY:
			return _vfail("W4_BRIDGE_UNAVAILABLE", "withdrawals 项必须为字典")
		if not _exact_keys(w, WITHDRAWAL_KEYS):
			return _vfail("W4_BRIDGE_UNAVAILABLE", "withdrawals 回执必须恰 8 键")
		if not _bid_ok(w, seen, seq):
			return _vfail("W4_BRIDGE_UNAVAILABLE", "withdrawals 回执 bridge_id 非法")
	for l in lrs:
		if typeof(l) != TYPE_DICTIONARY:
			return _vfail("W4_BRIDGE_UNAVAILABLE", "labor_requests 项必须为字典")
		if not _exact_keys(l, LABOR_KEYS):
			return _vfail("W4_BRIDGE_UNAVAILABLE", "labor_requests 回执必须恰 13 键")
		if not _bid_ok(l, seen, seq):
			return _vfail("W4_BRIDGE_UNAVAILABLE", "labor_requests 回执 bridge_id 非法")
	for i in range(1, seq + 1):
		if not seen.has(i):
			return _vfail("W4_BRIDGE_UNAVAILABLE", "bridge_id 存在缺号/断号")
	# 各组严格升序。
	for i in range(1, wds.size()):
		if int(wds[i]["bridge_id"]) <= int(wds[i - 1]["bridge_id"]):
			return _vfail("W4_BRIDGE_UNAVAILABLE", "withdrawals bridge_id 非严格升序")
	for i in range(1, lrs.size()):
		if int(lrs[i]["bridge_id"]) <= int(lrs[i - 1]["bridge_id"]):
			return _vfail("W4_BRIDGE_UNAVAILABLE", "labor_requests bridge_id 非严格升序")
	# 逐回执类型 / 日期合法。
	for w in wds:
		var err: String = _wd_type_error(w)
		if err != "":
			return _vfail("W4_BRIDGE_UNAVAILABLE", err)
	for l in lrs:
		var err: String = _lr_type_error(l)
		if err != "":
			return _vfail("W4_BRIDGE_UNAVAILABLE", err)
	# 唯一性。
	var rf_set: Dictionary = {}
	var wfid_set: Dictionary = {}
	for w in wds:
		var rf: int = int(w["rent_fact_id"])
		if rf_set.has(rf):
			return _vfail("W4_BRIDGE_UNAVAILABLE", "withdrawals.rent_fact_id 重复")
		rf_set[rf] = true
		var wf: int = int(w["w3_general_fact_id"])
		if wfid_set.has(wf):
			return _vfail("W4_BRIDGE_UNAVAILABLE", "withdrawals.w3_general_fact_id 重复")
		wfid_set[wf] = true
	var rq_set: Dictionary = {}
	for l in lrs:
		var rq: int = int(l["w3_request_id"])
		if rq_set.has(rq):
			return _vfail("W4_BRIDGE_UNAVAILABLE", "labor_requests.w3_request_id 重复")
		rq_set[rq] = true

	# ---- §4.2 回执 ↔ 账本事实 ----
	var ledger: Variant = economy.get("ledger", null)
	if typeof(ledger) != TYPE_ARRAY:
		return _vfail("W4_BRIDGE_UNAVAILABLE", "economy.ledger 必须为数组")
	var fact_by_id: Dictionary = {}
	var labor_by_req: Dictionary = {}
	var w4_labor_reqs: Dictionary = {}
	var bridge_fact_ids: Dictionary = {}
	for fv in ledger:
		if typeof(fv) != TYPE_DICTIONARY:
			return _vfail("W4_BRIDGE_UNAVAILABLE", "economy.ledger 项必须为字典")
		var ff: Dictionary = fv
		if ValueUtils.is_integral(ff.get("fact_id", null)):
			fact_by_id[int(ff["fact_id"])] = ff
		var kk: String = str(ff.get("kind", ""))
		if kk == "labor_allocation":
			if ValueUtils.is_integral(ff.get("request_id", null)):
				labor_by_req[int(ff["request_id"])] = ff
				if W4_BRIDGE_USES.has(str(ff.get("use", ""))):
					w4_labor_reqs[int(ff["request_id"])] = true
		elif kk == "bridge_general_withdrawal":
			if ValueUtils.is_integral(ff.get("fact_id", null)):
				bridge_fact_ids[int(ff["fact_id"])] = true

	# §4.2 withdrawals：语义 + 对账 + rent 事实检查。
	for w in wds:
		var err: String = _wd_semantic_error(w)
		if err != "":
			return _vfail("W4_RENT_BRIDGE_REJECTED", err)
		var wfid: int = int(w["w3_general_fact_id"])
		if not fact_by_id.has(wfid):
			return _vfail("W4_RENT_BRIDGE_REJECTED", "w3_general_fact_id 指向的事实不存在")
		var bfact: Dictionary = fact_by_id[wfid]
		if str(bfact.get("kind", "")) != "bridge_general_withdrawal":
			return _vfail("W4_RENT_BRIDGE_REJECTED", "w3_general_fact_id 指向的事实非 bridge_general_withdrawal")
		if int(bfact.get("bridge_id", 0)) != int(w["bridge_id"]):
			return _vfail("W4_RENT_BRIDGE_REJECTED", "bridge 事实 bridge_id 与回执不一致")
		if int(bfact.get("rent_fact_id", 0)) != int(w["rent_fact_id"]):
			return _vfail("W4_RENT_BRIDGE_REJECTED", "bridge 事实 rent_fact_id 与回执不一致")
		if str(bfact.get("region_id", "")) != str(w["region_id"]):
			return _vfail("W4_RENT_BRIDGE_REJECTED", "bridge 事实 region_id 与回执不一致")
		if int(bfact.get("qty_he", 0)) != int(w["amount_he"]):
			return _vfail("W4_RENT_BRIDGE_REJECTED", "bridge 事实 qty_he 与回执 amount_he 不一致")
		if not _fact_date_equals(bfact.get("date", null), int(w["year"]), int(w["month"]), int(w["day"])):
			return _vfail("W4_RENT_BRIDGE_REJECTED", "bridge 事实 date 与回执不一致")
		var rf: int = int(w["rent_fact_id"])
		if not fact_by_id.has(rf):
			return _vfail("W4_RENT_BRIDGE_REJECTED", "rent_fact_id 指向的事实不存在")
		var rfact: Dictionary = fact_by_id[rf]
		if str(rfact.get("kind", "")) != "harvest_yield":
			return _vfail("W4_RENT_BRIDGE_REJECTED", "rent_fact_id 指向的事实非 harvest_yield")
		if str(rfact.get("inventory_posting_status", "")) != "POSTED_W3_04_GRANARY":
			return _vfail("W4_RENT_BRIDGE_REJECTED", "rent 收获未过账 POSTED_W3_04_GRANARY")
		if str(rfact.get("output_kind", "")) != "grain":
			return _vfail("W4_RENT_BRIDGE_REJECTED", "rent 收获非籽粒")
		if str(rfact.get("region_id", "")) != str(w["region_id"]):
			return _vfail("W4_RENT_BRIDGE_REJECTED", "rent 收获 region 与回执不一致")
		if not _fact_date_equals(rfact.get("date", null), int(w["year"]), int(w["month"]), int(w["day"])):
			return _vfail("W4_RENT_BRIDGE_REJECTED", "rent 收获非当日")
		if not ValueUtils.is_integral(rfact.get("general_stored_he", null)) or int(rfact["general_stored_he"]) < int(w["amount_he"]):
			return _vfail("W4_RENT_BRIDGE_REJECTED", "rent 收获 general_stored_he 不足 amount_he")

	# §4.2 labor_requests：语义 + 对账。
	for l in lrs:
		var err: String = _lr_semantic_error(l)
		if err != "":
			return _vfail("W4_LABOR_BRIDGE_REJECTED", err)
		var rq: int = int(l["w3_request_id"])
		if not labor_by_req.has(rq):
			return _vfail("W4_LABOR_BRIDGE_REJECTED", "w3_request_id 指向的 labor_allocation 事实不存在")
		var lfact: Dictionary = labor_by_req[rq]
		if str(lfact.get("region_id", "")) != str(l["region_id"]):
			return _vfail("W4_LABOR_BRIDGE_REJECTED", "labor 事实 region_id 与回执不一致")
		if str(lfact.get("use", "")) != str(l["use"]):
			return _vfail("W4_LABOR_BRIDGE_REJECTED", "labor 事实 use 与回执不一致")
		if str(lfact.get("demander", "")) != str(l["demander_id"]):
			return _vfail("W4_LABOR_BRIDGE_REJECTED", "labor 事实 demander 与回执不一致")
		if int(lfact.get("priority", 0)) != int(l["priority"]):
			return _vfail("W4_LABOR_BRIDGE_REJECTED", "labor 事实 priority 与回执不一致")
		if int(lfact.get("days_needed", 0)) != int(l["days_needed"]):
			return _vfail("W4_LABOR_BRIDGE_REJECTED", "labor 事实 days_needed 与回执不一致")
		if int(lfact.get("days_allocated", 0)) != int(l["days_granted"]):
			return _vfail("W4_LABOR_BRIDGE_REJECTED", "labor 事实 days_allocated 与回执 days_granted 不一致")
		if int(lfact.get("shortfall", 0)) != int(l["shortfall_days"]):
			return _vfail("W4_LABOR_BRIDGE_REJECTED", "labor 事实 shortfall 与回执不一致")
		if not _fact_date_equals(lfact.get("date", null), int(l["year"]), int(l["month"]), int(l["day"])):
			return _vfail("W4_LABOR_BRIDGE_REJECTED", "labor 事实 date 与回执不一致")

	# §4.2 双向覆盖：每条 w4 labor_allocation fact 必恰一条回执；每条 bridge_general_withdrawal fact 必恰一条回执。
	if w4_labor_reqs.size() != rq_set.size():
		return _vfail("W4_LABOR_BRIDGE_REJECTED", "w4 工日事实与回执条数不一致")
	for rk in w4_labor_reqs.keys():
		if not rq_set.has(rk):
			return _vfail("W4_LABOR_BRIDGE_REJECTED", "存在无回执的 w4 工日事实")
	for rk in rq_set.keys():
		if not w4_labor_reqs.has(rk):
			return _vfail("W4_LABOR_BRIDGE_REJECTED", "存在无对应 w4 工日事实的回执")
	if bridge_fact_ids.size() != wfid_set.size():
		return _vfail("W4_RENT_BRIDGE_REJECTED", "bridge_general_withdrawal 事实与回执条数不一致")
	for bk in bridge_fact_ids.keys():
		if not wfid_set.has(bk):
			return _vfail("W4_RENT_BRIDGE_REJECTED", "存在无回执的 bridge_general_withdrawal 事实")
	for bk in wfid_set.keys():
		if not bridge_fact_ids.has(bk):
			return _vfail("W4_RENT_BRIDGE_REJECTED", "存在无对应 bridge 事实的回执")
	return _vpass()


static func _bid_ok(r: Dictionary, seen: Dictionary, seq: int) -> bool:
	if not ValueUtils.is_integral(r["bridge_id"]):
		return false
	var bid: int = int(r["bridge_id"])
	if bid < 1 or bid > seq:
		return false
	if seen.has(bid):
		return false
	seen[bid] = true
	return true


static func _wd_type_error(w: Dictionary) -> String:
	if typeof(w["region_id"]) != TYPE_STRING or str(w["region_id"]) == "":
		return "withdrawals 回执 region_id 必须为非空字符串"
	if not ValueUtils.is_integral(w["amount_he"]):
		return "withdrawals 回执 amount_he 必须为整数"
	if not ValueUtils.is_integral(w["rent_fact_id"]):
		return "withdrawals 回执 rent_fact_id 必须为整数"
	if not ValueUtils.is_integral(w["w3_general_fact_id"]):
		return "withdrawals 回执 w3_general_fact_id 必须为整数"
	return _date_error(w["year"], w["month"], w["day"], "withdrawals 回执")


static func _wd_semantic_error(w: Dictionary) -> String:
	if int(w["amount_he"]) < 1 or int(w["amount_he"]) > EconomyCore.MAX_FACT_VALUE:
		return "amount_he 必须为 1..%d 整数" % EconomyCore.MAX_FACT_VALUE
	if int(w["rent_fact_id"]) < 1:
		return "rent_fact_id 必须为 >=1 整数"
	if int(w["w3_general_fact_id"]) < 1:
		return "w3_general_fact_id 必须为 >=1 整数"
	return ""


static func _lr_type_error(l: Dictionary) -> String:
	if typeof(l["region_id"]) != TYPE_STRING or str(l["region_id"]) == "":
		return "labor_requests 回执 region_id 必须为非空字符串"
	if typeof(l["use"]) != TYPE_STRING:
		return "labor_requests 回执 use 必须为字符串"
	if typeof(l["demander_id"]) != TYPE_STRING:
		return "labor_requests 回执 demander_id 必须为字符串"
	if not ValueUtils.is_integral(l["days_needed"]):
		return "labor_requests 回执 days_needed 必须为整数"
	if not ValueUtils.is_integral(l["days_granted"]):
		return "labor_requests 回执 days_granted 必须为整数"
	if not ValueUtils.is_integral(l["shortfall_days"]):
		return "labor_requests 回执 shortfall_days 必须为整数"
	if not ValueUtils.is_integral(l["priority"]):
		return "labor_requests 回执 priority 必须为整数"
	if typeof(l["require_full"]) != TYPE_BOOL:
		return "labor_requests 回执 require_full 必须为 bool"
	if not ValueUtils.is_integral(l["w3_request_id"]):
		return "labor_requests 回执 w3_request_id 必须为整数"
	return _date_error(l["year"], l["month"], l["day"], "labor_requests 回执")


static func _lr_semantic_error(l: Dictionary) -> String:
	var use: String = str(l["use"])
	if not W4_BRIDGE_USES.has(use):
		return "use 必须为 w4_corvee/w4_extract"
	if str(l["demander_id"]) != use:
		return "demander_id 必须等于 use"
	if int(l["priority"]) != 6:
		return "priority 必须为 6"
	if int(l["days_needed"]) < 1 or int(l["days_needed"]) > EconomyCore.MAX_FACT_VALUE:
		return "days_needed 必须为 1..%d 整数" % EconomyCore.MAX_FACT_VALUE
	if int(l["days_granted"]) < 0 or int(l["days_granted"]) > int(l["days_needed"]):
		return "days_granted 必须为 0..days_needed"
	if int(l["shortfall_days"]) != int(l["days_needed"]) - int(l["days_granted"]):
		return "shortfall_days 必须等于 days_needed - days_granted"
	if int(l["w3_request_id"]) < 1:
		return "w3_request_id 必须为 >=1 整数"
	var require_full: bool = bool(l["require_full"])
	if (use == "w4_corvee" and require_full) or (use == "w4_extract" and not require_full):
		return "require_full 与 use 映射不匹配（w4_corvee=false / w4_extract=true）"
	if require_full and int(l["days_granted"]) != 0 and int(l["days_granted"]) != int(l["days_needed"]):
		return "require_full=true 时 days_granted 必须为 0 或 days_needed"
	return ""


# ============================================================ §5.2 桥1：通用粮 → 支付/财政

func bridge_withdraw_general_to_treasury(region_id, amount_he, rent_fact_id) -> Dictionary:
	# 1. v8 且桥启用。
	if _core == null or not _core._v8_bridge_enabled:
		return _bfail("W4_BRIDGE_UNAVAILABLE", "当前会话不是 W3 v8 桥模式")
	# 2. 参数。
	if typeof(region_id) != TYPE_STRING or str(region_id) == "":
		return _bfail("W4_RENT_BRIDGE_REJECTED", "region_id 必须为非空字符串")
	var rc: Dictionary = _core._check_region(region_id)
	if not bool(rc.get("ok", false)):
		return _bfail("W4_RENT_BRIDGE_REJECTED", "region_id 非法：%s" % str(rc.get("message", "")))
	if not ValueUtils.is_integral(amount_he) or int(amount_he) < 1 or int(amount_he) > EconomyCore.MAX_FACT_VALUE:
		return _bfail("W4_RENT_BRIDGE_REJECTED", "amount_he 必须为 1..%d 整数" % EconomyCore.MAX_FACT_VALUE)
	if not ValueUtils.is_integral(rent_fact_id) or int(rent_fact_id) < 1:
		return _bfail("W4_RENT_BRIDGE_REJECTED", "rent_fact_id 必须为 >=1 整数")
	var rid: String = str(region_id)
	var amount: int = int(amount_he)
	var rent_fid: int = int(rent_fact_id)
	# 3. 幂等：按 rent_fact_id。
	for w in _bridge_v1["withdrawals"]:
		if int(w["rent_fact_id"]) == rent_fid:
			if str(w["region_id"]) != rid or int(w["amount_he"]) != amount:
				return _bfail("W4_RENT_BRIDGE_REJECTED", "同 rent_fact_id 重复调用但载荷不同")
			var f: Dictionary = _ledger_fact_by_id(int(w["w3_general_fact_id"]))
			if f.is_empty():
				return _bfail("W4_RENT_BRIDGE_REJECTED", "回执指向的账本事实缺失（状态损坏）")
			return {
				"ok": true, "code": "OK", "message": "", "error": "",
				"replayed": true,
				"bridge_id": int(w["bridge_id"]), "region_id": str(w["region_id"]),
				"amount_he": int(w["amount_he"]), "rent_fact_id": int(w["rent_fact_id"]),
				"w3_general_fact_id": int(w["w3_general_fact_id"]),
				"fact": f.duplicate(true),
			}
	# 4. 参考事实检查。
	var rent_fact: Dictionary = _ledger_fact_by_id(rent_fid)
	if rent_fact.is_empty():
		return _bfail("W4_RENT_BRIDGE_REJECTED", "rent_fact_id 指向的账本事实不存在")
	if str(rent_fact.get("kind", "")) != "harvest_yield":
		return _bfail("W4_RENT_BRIDGE_REJECTED", "rent_fact_id 指向的事实非 harvest_yield")
	if str(rent_fact.get("inventory_posting_status", "")) != "POSTED_W3_04_GRANARY":
		return _bfail("W4_RENT_BRIDGE_REJECTED", "rent 收获未过账 POSTED_W3_04_GRANARY")
	if str(rent_fact.get("output_kind", "")) != "grain":
		return _bfail("W4_RENT_BRIDGE_REJECTED", "rent 收获非籽粒")
	if str(rent_fact.get("region_id", "")) != rid:
		return _bfail("W4_RENT_BRIDGE_REJECTED", "rent 收获 region 与请求不符")
	var clock: Dictionary = _rules.clock_snapshot()
	if not _fact_date_equals(rent_fact.get("date", null), int(clock["year"]), int(clock["month"]), int(clock["day"])):
		return _bfail("W4_RENT_BRIDGE_REJECTED", "rent 收获非当日")
	if not ValueUtils.is_integral(rent_fact.get("general_stored_he", null)) or int(rent_fact["general_stored_he"]) < amount:
		return _bfail("W4_RENT_BRIDGE_REJECTED", "amount_he 超过 rent 收获 general_stored_he")
	# 5. 余额检查（general 桶内全部粮作物 lot 合计）。
	var g: Dictionary = GranaryV4._g(_core, rid)
	var avail: int = 0
	for cid in GRAIN_CROP_IDS:
		avail += GranaryV4._balance(g, "general", cid)
	if avail < amount:
		return _bfail("W4_RENT_BRIDGE_REJECTED", "general 桶可用余额不足")
	# 6. 变更（此后无失败分支）。
	var before: int = GranaryV4._total(g)
	var moved: Array = GranaryV4._consume_in_place(_core, g, "general", GRAIN_CROP_IDS, amount, false)
	var after: int = GranaryV4._total(g)
	var next_bridge_id: int = int(_bridge_v1["seq"]) + 1
	var fact: Dictionary = _core._append_fact({
		"kind": "bridge_general_withdrawal",
		"date": _core._date_dict(int(clock["year"]), int(clock["month"]), int(clock["day"])),
		"region_id": rid,
		"granary_id": "granary_" + rid,
		"account": "general",
		"reason": "w4_rent_bridge",
		"crop_candidates": GRAIN_CROP_IDS.duplicate(),
		"selection": "all_fifo",
		"qty_he": amount,
		"withdrawals": moved,
		"total_before_he": before,
		"total_after_he": after,
		"bridge_id": next_bridge_id,
		"rent_fact_id": rent_fid,
	})
	var receipt: Dictionary = {
		"bridge_id": next_bridge_id,
		"region_id": rid,
		"amount_he": amount,
		"rent_fact_id": rent_fid,
		"w3_general_fact_id": int(fact["fact_id"]),
		"year": int(clock["year"]),
		"month": int(clock["month"]),
		"day": int(clock["day"]),
	}
	_bridge_v1["withdrawals"].append(receipt)
	_bridge_v1["seq"] = next_bridge_id
	return {
		"ok": true, "code": "OK", "message": "", "error": "",
		"replayed": false,
		"bridge_id": next_bridge_id, "region_id": rid, "amount_he": amount, "rent_fact_id": rent_fid,
		"w3_general_fact_id": int(fact["fact_id"]), "fact": fact,
	}


# ============================================================ §5.3 桥2：工日

func bridge_labor_allocate(region_id, use, days_needed, demander_id, priority, require_full) -> Dictionary:
	# 1. v8 且桥启用。
	if _core == null or not _core._v8_bridge_enabled:
		return _bfail("W4_BRIDGE_UNAVAILABLE", "当前会话不是 W3 v8 桥模式")
	# 2. 参数。
	if typeof(use) != TYPE_STRING or not W4_BRIDGE_USES.has(str(use)):
		return _bfail("W4_LABOR_BRIDGE_REJECTED", "use 必须为 w4_corvee/w4_extract")
	if typeof(demander_id) != TYPE_STRING or str(demander_id) != str(use):
		return _bfail("W4_LABOR_BRIDGE_REJECTED", "demander_id 必须等于 use")
	if not ValueUtils.is_integral(priority) or int(priority) != 6:
		return _bfail("W4_LABOR_BRIDGE_REJECTED", "priority 必须为整数 6")
	if not ValueUtils.is_integral(days_needed) or int(days_needed) < 1 or int(days_needed) > EconomyCore.MAX_FACT_VALUE:
		return _bfail("W4_LABOR_BRIDGE_REJECTED", "days_needed 必须为 1..%d 整数" % EconomyCore.MAX_FACT_VALUE)
	if typeof(require_full) != TYPE_BOOL:
		return _bfail("W4_LABOR_BRIDGE_REJECTED", "require_full 必须为 bool")
	if (str(use) == "w4_corvee" and require_full) or (str(use) == "w4_extract" and not require_full):
		return _bfail("W4_LABOR_BRIDGE_REJECTED", "require_full 与 use 映射不匹配（w4_corvee=false / w4_extract=true）")
	var rc: Dictionary = _core._check_region(region_id)
	if not bool(rc.get("ok", false)):
		return _bfail("W4_LABOR_BRIDGE_REJECTED", "region_id 非法：%s" % str(rc.get("message", "")))
	var clock: Dictionary = _rules.clock_snapshot()
	# 3. 调 core 内部桥入口。
	var res: Dictionary = _core._apply_v8_bridge_labor(str(region_id), str(use), int(days_needed), str(demander_id), int(priority), require_full, int(clock["year"]), int(clock["month"]), int(clock["day"]))
	if not bool(res.get("ok", false)):
		var code: String = str(res.get("code", ""))
		if code == "W4_BRIDGE_UNAVAILABLE":
			return _bfail("W4_BRIDGE_UNAVAILABLE", str(res.get("message", "")))
		return _bfail("W4_LABOR_BRIDGE_REJECTED", "core:%s:%s" % [code, str(res.get("message", ""))])
	# 4. 成功：回执入 labor_requests，seq 递增。
	var fact: Dictionary = res["fact"]
	var next_bridge_id: int = int(_bridge_v1["seq"]) + 1
	var receipt: Dictionary = {
		"bridge_id": next_bridge_id,
		"region_id": str(region_id),
		"use": str(use),
		"days_needed": int(days_needed),
		"days_granted": int(fact["days_allocated"]),
		"shortfall_days": int(fact["shortfall"]),
		"demander_id": str(demander_id),
		"priority": int(priority),
		"require_full": require_full,
		"year": int(clock["year"]),
		"month": int(clock["month"]),
		"day": int(clock["day"]),
		"w3_request_id": int(fact["request_id"]),
	}
	_bridge_v1["labor_requests"].append(receipt)
	_bridge_v1["seq"] = next_bridge_id
	return {
		"ok": true, "code": "OK", "message": "", "error": "",
		"bridge_id": next_bridge_id, "region_id": str(region_id), "use": str(use),
		"days_needed": int(days_needed), "days_granted": int(fact["days_allocated"]),
		"shortfall_days": int(fact["shortfall"]), "w3_request_id": int(fact["request_id"]),
		"fact": fact.duplicate(true),
	}


# ============================================================ 账本 / 重演 静态函数（供 core/granary 调用）

func _ledger_fact_by_id(fact_id: int) -> Dictionary:
	var idx: int = fact_id - 1
	if idx < 0 or idx >= _core._ledger.size():
		return {}
	var f: Variant = _core._ledger[idx]
	if typeof(f) != TYPE_DICTIONARY or int((f as Dictionary).get("fact_id", 0)) != fact_id:
		return {}
	return f


## 供 core._check_fact 调用：校验 §3.1 全部约束；合法返回 ""，否则 "ledger[%d] BRIDGE_FACT_INVALID：<细节>"。
static func check_bridge_general_withdrawal_fact(c: RefCounted, f: Dictionary, expected_id: int) -> String:
	if not c._v8_bridge_enabled:
		return "ledger[%d] BRIDGE_FACT_INVALID：非 v8 会话不得出现 bridge_general_withdrawal 事实" % expected_id
	if not _exact_keys(f, BRIDGE_FACT_KEYS):
		return "ledger[%d] BRIDGE_FACT_INVALID：字段集合必须恰 15 键" % expected_id
	if str(f["kind"]) != "bridge_general_withdrawal":
		return "ledger[%d] BRIDGE_FACT_INVALID：kind 非法" % expected_id
	var date: Variant = f["date"]
	if typeof(date) != TYPE_DICTIONARY or not _exact_keys(date, ["year", "month", "day"]):
		return "ledger[%d] BRIDGE_FACT_INVALID：date 非法" % expected_id
	if _date_error(date["year"], date["month"], date["day"], "date") != "":
		return "ledger[%d] BRIDGE_FACT_INVALID：date 越界" % expected_id
	if typeof(f["region_id"]) != TYPE_STRING or not c._state["regions"].has(str(f["region_id"])):
		return "ledger[%d] BRIDGE_FACT_INVALID：region_id 不存在" % expected_id
	var rid: String = str(f["region_id"])
	if typeof(f["granary_id"]) != TYPE_STRING or str(f["granary_id"]) != "granary_" + rid:
		return "ledger[%d] BRIDGE_FACT_INVALID：granary_id 必须为 granary_<region_id>" % expected_id
	if typeof(f["account"]) != TYPE_STRING or str(f["account"]) != "general":
		return "ledger[%d] BRIDGE_FACT_INVALID：account 必须为 general" % expected_id
	if typeof(f["reason"]) != TYPE_STRING or str(f["reason"]) != "w4_rent_bridge":
		return "ledger[%d] BRIDGE_FACT_INVALID：reason 必须为 w4_rent_bridge" % expected_id
	if typeof(f["selection"]) != TYPE_STRING or str(f["selection"]) != "all_fifo":
		return "ledger[%d] BRIDGE_FACT_INVALID：selection 必须为 all_fifo" % expected_id
	if not _str_array_equals(f["crop_candidates"], GRAIN_CROP_IDS):
		return "ledger[%d] BRIDGE_FACT_INVALID：crop_candidates 必须为 grain 作物 id 升序" % expected_id
	if not ValueUtils.is_integral(f["qty_he"]) or int(f["qty_he"]) < 1 or int(f["qty_he"]) > EconomyCore.MAX_FACT_VALUE:
		return "ledger[%d] BRIDGE_FACT_INVALID：qty_he 非法" % expected_id
	var qty: int = int(f["qty_he"])
	var wds: Variant = f["withdrawals"]
	if typeof(wds) != TYPE_ARRAY or (wds as Array).is_empty():
		return "ledger[%d] BRIDGE_FACT_INVALID：withdrawals 必须为非空数组" % expected_id
	var sum: int = 0
	for mv in wds:
		if typeof(mv) != TYPE_DICTIONARY or not _exact_keys(mv, WITHDRAWAL_ITEM_KEYS):
			return "ledger[%d] BRIDGE_FACT_INVALID：withdrawals 项必须恰 6 键" % expected_id
		if not ValueUtils.is_integral(mv["lot_id"]) or int(mv["lot_id"]) < 1:
			return "ledger[%d] BRIDGE_FACT_INVALID：lot_id 非法" % expected_id
		if typeof(mv["crop_id"]) != TYPE_STRING or not GRAIN_CROP_IDS.has(str(mv["crop_id"])):
			return "ledger[%d] BRIDGE_FACT_INVALID：crop_id 不在候选内" % expected_id
		if not ValueUtils.is_integral(mv["quantity_he"]) or int(mv["quantity_he"]) <= 0:
			return "ledger[%d] BRIDGE_FACT_INVALID：quantity_he 必须为正整数" % expected_id
		if not ValueUtils.is_integral(mv["stored_day"]):
			return "ledger[%d] BRIDGE_FACT_INVALID：stored_day 非法" % expected_id
		if not ValueUtils.is_integral(mv["age_days"]) or int(mv["age_days"]) < 0:
			return "ledger[%d] BRIDGE_FACT_INVALID：age_days 非法" % expected_id
		if not ValueUtils.is_integral(mv["source_fact_id"]):
			return "ledger[%d] BRIDGE_FACT_INVALID：source_fact_id 非法" % expected_id
		sum += int(mv["quantity_he"])
	if sum != qty:
		return "ledger[%d] BRIDGE_FACT_INVALID：withdrawals 合计 != qty_he" % expected_id
	if not ValueUtils.is_integral(f["total_before_he"]) or int(f["total_before_he"]) < 0:
		return "ledger[%d] BRIDGE_FACT_INVALID：total_before_he 非法" % expected_id
	if not ValueUtils.is_integral(f["total_after_he"]) or int(f["total_after_he"]) < 0:
		return "ledger[%d] BRIDGE_FACT_INVALID：total_after_he 非法" % expected_id
	if int(f["total_after_he"]) != int(f["total_before_he"]) - qty:
		return "ledger[%d] BRIDGE_FACT_INVALID：total_after_he != total_before_he - qty_he" % expected_id
	if not ValueUtils.is_integral(f["bridge_id"]) or int(f["bridge_id"]) < 1:
		return "ledger[%d] BRIDGE_FACT_INVALID：bridge_id 非法" % expected_id
	if not ValueUtils.is_integral(f["rent_fact_id"]) or int(f["rent_fact_id"]) < 1:
		return "ledger[%d] BRIDGE_FACT_INVALID：rent_fact_id 非法" % expected_id
	return ""


## 供 granary replay_and_verify 调用：在新鲜 v4 core 上按规范重演取出，产出同形事实供 canonical 比对。
## 注意：t 是重演用新鲜 core，其 _v8_bridge_enabled 为 false；本函数不检查该标志。
static func replay_general_withdrawal(t: RefCounted, f: Dictionary) -> Dictionary:
	if typeof(f) != TYPE_DICTIONARY:
		return _replay_mismatch("事实必须为字典")
	if typeof(f.get("region_id", null)) != TYPE_STRING or not t._state["regions"].has(str(f["region_id"])):
		return _replay_mismatch("region_id 非法")
	var rid: String = str(f["region_id"])
	if not ValueUtils.is_integral(f.get("qty_he", null)) or int(f["qty_he"]) < 1:
		return _replay_mismatch("qty_he 非法")
	var qty: int = int(f["qty_he"])
	if not _str_array_equals(f.get("crop_candidates", null), GRAIN_CROP_IDS):
		return _replay_mismatch("crop_candidates 不匹配规范")
	if typeof(f.get("account", null)) != TYPE_STRING or str(f["account"]) != "general":
		return _replay_mismatch("account 不匹配规范")
	if typeof(f.get("reason", null)) != TYPE_STRING or str(f["reason"]) != "w4_rent_bridge":
		return _replay_mismatch("reason 不匹配规范")
	if typeof(f.get("selection", null)) != TYPE_STRING or str(f["selection"]) != "all_fifo":
		return _replay_mismatch("selection 不匹配规范")
	if not ValueUtils.is_integral(f.get("bridge_id", null)) or int(f["bridge_id"]) < 1:
		return _replay_mismatch("bridge_id 非法")
	if not ValueUtils.is_integral(f.get("rent_fact_id", null)) or int(f["rent_fact_id"]) < 1:
		return _replay_mismatch("rent_fact_id 非法")
	t._next_fact_id = int(f["fact_id"])
	var g: Dictionary = GranaryV4._g(t, rid)
	var before: int = GranaryV4._total(g)
	var moved: Array = GranaryV4._consume_in_place(t, g, "general", GRAIN_CROP_IDS, qty, false)
	var after: int = GranaryV4._total(g)
	var base: Dictionary = {
		"kind": "bridge_general_withdrawal",
		"date": (f["date"] as Dictionary).duplicate(true),
		"region_id": rid,
		"granary_id": "granary_" + rid,
		"account": "general",
		"reason": "w4_rent_bridge",
		"crop_candidates": GRAIN_CROP_IDS.duplicate(),
		"selection": "all_fifo",
		"qty_he": qty,
		"withdrawals": moved,
		"total_before_he": before,
		"total_after_he": after,
		"bridge_id": int(f["bridge_id"]),
		"rent_fact_id": int(f["rent_fact_id"]),
	}
	var af: Dictionary = t._append_fact(base)
	return {"error": "", "produced": [af]}
