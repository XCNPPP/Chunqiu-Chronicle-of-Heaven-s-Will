extends RefCounted
## S08 最小预算模块（W4-02 budget）。
##
## 作为 N1LiveSession 的「预算」子模块接入（module name = "budget"）：
##   - create(p_session)  -> {ok, module, code, message}
##   - attach_module("budget", mod)  /  attach_handlers(mod.handlers(), mod.intent_specs())
##   - 同时注册为 W4 fiscal 容器扩展：w4_ext("budget", <kind>, args) -> apply_ext(self, kind, args)
##     （W4_EXT_MODULES 已指向本文件，无需改动 w4_session.gd）
##
## 预算六类：official_salary / military / ritual / relief / public_works / reserve。
## defaults 表中六类均为「月度」基准；public_works 不月付，改为「年度可申领额度」
##   = defaults[public_works] × 12 + extra[public_works] − claimed（年末作废，不跨年）。
##
## 本模块不新建第二份现金：所有现金流转经 session.w4_ext("budget", ...) 落到
## W4-01 真实 treasury_cash_qian / private_cash_qian_by_region / external_sector_cash_qian，
## 并保持 FiscalV1.validate_container 全部不变量（现金守恒、seq 递增、int 类型）。
class_name W4BudgetMin


const FiscalV1 = preload("res://godot/scripts/economy/fiscal_v1.gd")

const SCHEMA_VERSION: int = 1
const MONTHS_PER_YEAR: int = 12
const CATEGORIES: Array = ["official_salary", "military", "ritual", "relief", "public_works", "reserve"]
## 月结「支付」类（顺序即支付优先级；public_works 不月付、reserve 走预备费划转）。
const PAY_CATEGORIES: Array = ["official_salary", "military", "ritual", "relief"]
## 预备费可释放去向（五类，不含 reserve 自身）。
const RELEASE_TARGETS: Array = ["official_salary", "military", "ritual", "relief", "public_works"]
const MAX_AMOUNT: int = 50000
const DEFAULTS_PATH: String = "res://data/w4/w4_budget_defaults_v1.json"


var _session = null  # N1LiveSession（提供 w4_ext / fiscal_view / clock_snapshot / record_rule_receipt）
var _year: int = -770
var _region_ids: Array = []
var _defaults: Dictionary = {}       # rid -> {cat:int}
var _extra: Dictionary = {}          # rid -> {cat:int}（四类+reserve 月末作废；public_works 年末作废）
var _reserve_balance: Dictionary = {} # rid -> int（跨年保留）
var _arrears: Dictionary = {}        # rid -> {cat:int}（跨年保留）
var _paid_this_year: Dictionary = {} # rid -> {cat:int}（累计，年末清零）
var _paid_month: Dictionary = {}     # rid -> {cat:int}（本月累计，每次月结清零）
var _claimed: Dictionary = {}        # rid -> int（public_works 当年已认领，年末清零）
var _amend_positive_this_year: Dictionary = {} # rid -> int（当年正追加累计，用于现金上限校验）
var _last_settled_year_month: String = ""      # "YYYY/MM"（月结幂等）
var _ledger: Array = []              # 预算账本（模块级）
var _idem: Dictionary = {}           # client_key -> {digest, result}


func _init() -> void:
	pass


# ================================================================
# 接入
# ================================================================

static func create(p_session) -> Dictionary:
	if p_session == null or not (p_session is Object) or not (p_session as Object).has_method("w4_ext"):
		return {"ok": false, "module": null, "code": "BAD_SESSION", "message": "需要提供 N1LiveSession"}
	var fiscal_regions: Array = []
	var fv: Dictionary = p_session.fiscal_view()
	var pr = fv.get("private_cash_qian_by_region", {})
	if typeof(pr) == TYPE_DICTIONARY:
		fiscal_regions = (pr as Dictionary).keys()
	var dres: Dictionary = _load_defaults()
	if not bool(dres.get("ok", false)):
		return {"ok": false, "module": null, "code": "BUDGET_DEFAULTS_LOAD_FAILED", "message": str(dres.get("message", ""))}
	var region_ids: Array = dres["region_ids"]
	var defaults: Dictionary = dres["defaults"]
	if fiscal_regions.size() != region_ids.size():
		return {"ok": false, "module": null, "code": "BUDGET_REGION_MISMATCH", "message": "defaults 地区数与 fiscal 容器不一致"}
	for rid in region_ids:
		if not fiscal_regions.has(str(rid)):
			return {"ok": false, "module": null, "code": "BUDGET_REGION_MISMATCH", "message": "defaults 地区 " + str(rid) + " 不在 fiscal 容器"}
	var mod: W4BudgetMin = new()
	mod._session = p_session
	mod._region_ids = (region_ids as Array).duplicate()
	mod._defaults = defaults.duplicate(true)
	mod._year = int(p_session.clock_snapshot().get("year", 0))
	mod._init_maps()
	return {"ok": true, "module": mod, "code": "OK", "message": ""}


static func _load_defaults() -> Dictionary:
	if not FileAccess.file_exists(DEFAULTS_PATH):
		return {"ok": false, "message": "默认表不存在: " + DEFAULTS_PATH}
	var f := FileAccess.open(DEFAULTS_PATH, FileAccess.READ)
	if f == null:
		return {"ok": false, "message": "默认表打开失败: " + DEFAULTS_PATH}
	var text: String = f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return {"ok": false, "message": "默认表 JSON 解析失败"}
	var data: Dictionary = parsed
	if int(data.get("schema_version", 0)) != 1:
		return {"ok": false, "message": "默认表 schema_version != 1"}
	var regions = data.get("regions", {})
	if typeof(regions) != TYPE_DICTIONARY or (regions as Dictionary).is_empty():
		return {"ok": false, "message": "默认表 regions 缺失/为空"}
	var region_ids: Array = []
	var defaults: Dictionary = {}
	for rid in (regions as Dictionary):
		var row = (regions as Dictionary)[rid]
		if typeof(row) != TYPE_DICTIONARY:
			return {"ok": false, "message": "地区 " + str(rid) + " 预算非字典"}
		var r: Dictionary = row
		var cat_map: Dictionary = {}
		for cat in CATEGORIES:
			var v = r.get(cat, null)
			if not _is_nonneg_int(v):
				return {"ok": false, "message": "地区 " + str(rid) + " 类别 " + str(cat) + " 非非负整数"}
			cat_map[cat] = int(v)
		region_ids.append(str(rid))
		defaults[str(rid)] = cat_map
	return {"ok": true, "region_ids": region_ids, "defaults": defaults}


static func _is_nonneg_int(v) -> bool:
	if typeof(v) == TYPE_INT:
		return int(v) >= 0
	if typeof(v) == TYPE_FLOAT:
		return v == floor(v) and v >= 0 and abs(v) < 9007199254740992.0
	return false


func _init_maps() -> void:
	_extra.clear()
	_reserve_balance.clear()
	_arrears.clear()
	_paid_this_year.clear()
	_paid_month.clear()
	_claimed.clear()
	_amend_positive_this_year.clear()
	_last_settled_year_month = ""
	_ledger.clear()
	_idem.clear()
	for rid in _region_ids:
		var zeros: Dictionary = {}
		for cat in CATEGORIES:
			zeros[cat] = 0
		_extra[rid] = zeros.duplicate()
		_arrears[rid] = zeros.duplicate()
		_paid_this_year[rid] = zeros.duplicate()
		_paid_month[rid] = zeros.duplicate()
		_reserve_balance[rid] = 0
		_claimed[rid] = 0
		_amend_positive_this_year[rid] = 0


# ================================================================
# 意图 specs / handlers（Gateway 接入；actor 仅 ai / offline）
# ================================================================

func intent_specs() -> Array:
	return [
		{"kind": "budget_amend", "actor": ["ai", "offline"], "payload_schema": {
			"type": "object",
			"required": ["region_id", "category", "amount_qian", "client_key"],
			"properties": {
				"region_id": {"type": "string", "minLength": 1},
				"category": {"type": "string", "enum": CATEGORIES},
				"amount_qian": {"type": "integer"},
				"client_key": {"type": "string", "minLength": 1, "maxLength": 64},
			},
			"additionalProperties": false,
		}},
		{"kind": "budget_release_reserve", "actor": ["ai", "offline"], "payload_schema": {
			"type": "object",
			"required": ["region_id", "to_category", "amount_qian", "client_key"],
			"properties": {
				"region_id": {"type": "string", "minLength": 1},
				"to_category": {"type": "string", "enum": RELEASE_TARGETS},
				"amount_qian": {"type": "integer"},
				"client_key": {"type": "string", "minLength": 1, "maxLength": 64},
			},
			"additionalProperties": false,
		}},
	]


func handlers() -> Dictionary:
	return {
		"budget_amend": _handle_budget_amend,
		"budget_release_reserve": _handle_budget_release_reserve,
	}


# ================================================================
# 意图处理器
# ================================================================

func _handle_budget_amend(actor: String, payload: Dictionary, context: Dictionary) -> Dictionary:
	var rid: String = str(payload.get("region_id", ""))
	var category: String = str(payload.get("category", ""))
	var amount: int = int(payload.get("amount_qian", 0))
	var client_key: String = str(payload.get("client_key", ""))
	if not _region_ids.has(rid):
		return _rej("BAD_REGION", "未知地区: " + rid)
	if not CATEGORIES.has(category):
		return _rej("INVALID_PAYLOAD", "未知预算类别: " + category)
	if amount == 0 or abs(amount) > MAX_AMOUNT:
		return _rej("INVALID_PAYLOAD", "amount_qian 必须非 0 且 |amount|≤" + str(MAX_AMOUNT))
	if not _in_window():
		return _rej("BUDGET_WINDOW_CLOSED", "预算调整仅限每月 1–15 日")
	var digest: String = "budget_amend|" + rid + "|" + category + "|" + str(amount)
	var idem: Dictionary = _check_idem(client_key, digest)
	if idem["hit"]:
		return _replay(idem["result"])
	if idem["conflict"]:
		return _rej("BUDGET_IDEMPOTENCY_CONFLICT", "client_key 冲突：同 key 不同内容")
	var before: Dictionary = _budget_view()
	var cur_extra: int = _extra_get(rid, category)
	if amount > 0:
		var projected: int = int(_amend_positive_this_year.get(rid, 0)) + amount
		var treasury: int = int(_session.fiscal_view().get("treasury_cash_qian", 0))
		if projected > treasury:
			return _rej("INSUFFICIENT_FUNDS", "该地区当年累计正追加额超过国库现金")
		_amend_positive_this_year[rid] = projected
		_extra[rid][category] = cur_extra + amount
	else:
		var reduce: int = mini(cur_extra, -amount)
		_extra[rid][category] = cur_extra - reduce
	var after: Dictionary = _budget_view()
	var effect: Dictionary = {
		"region_id": rid, "category": category, "amount_qian": amount,
		"extra_before": cur_extra, "extra_after": _extra_get(rid, category),
	}
	var result: Dictionary = {"region_id": rid, "category": category, "amount_qian": amount, "extra": _extra_get(rid, category)}
	_set_idem(client_key, digest, result)
	_log_budget({"kind": "budget_amend", "region_id": rid, "category": category, "amount_qian": amount, "extra_after": _extra_get(rid, category)})
	return {"ok": true, "code": "OK", "message": "已调整预算", "status": "effective", "effect": effect, "before": before, "after": after, "result": result}


func _handle_budget_release_reserve(actor: String, payload: Dictionary, context: Dictionary) -> Dictionary:
	var rid: String = str(payload.get("region_id", ""))
	var to_category: String = str(payload.get("to_category", ""))
	var amount: int = int(payload.get("amount_qian", 0))
	var client_key: String = str(payload.get("client_key", ""))
	if not _region_ids.has(rid):
		return _rej("BAD_REGION", "未知地区: " + rid)
	if not RELEASE_TARGETS.has(to_category):
		return _rej("INVALID_PAYLOAD", "to_category 须为五类（不含 reserve）")
	if amount < 1 or amount > MAX_AMOUNT:
		return _rej("INVALID_PAYLOAD", "amount_qian 必须 1.." + str(MAX_AMOUNT))
	if not _in_window():
		return _rej("BUDGET_WINDOW_CLOSED", "预备费释放仅限每月 1–15 日")
	var digest: String = "budget_release_reserve|" + rid + "|" + to_category + "|" + str(amount)
	var idem: Dictionary = _check_idem(client_key, digest)
	if idem["hit"]:
		return _replay(idem["result"])
	if idem["conflict"]:
		return _rej("BUDGET_IDEMPOTENCY_CONFLICT", "client_key 冲突：同 key 不同内容")
	var rb: int = int(_reserve_balance.get(rid, 0))
	if amount > rb:
		return _rej("INSUFFICIENT_FUNDS", "预备费余额不足")
	var before: Dictionary = _budget_view()
	_reserve_balance[rid] = rb - amount
	_extra[rid][to_category] = _extra_get(rid, to_category) + amount
	var after: Dictionary = _budget_view()
	var effect: Dictionary = {"region_id": rid, "to_category": to_category, "amount_qian": amount, "reserve_before": rb, "reserve_after": int(_reserve_balance.get(rid, 0))}
	var result: Dictionary = {"region_id": rid, "to_category": to_category, "amount_qian": amount, "reserve_balance": int(_reserve_balance.get(rid, 0)), "extra": _extra_get(rid, to_category)}
	_set_idem(client_key, digest, result)
	_log_budget({"kind": "budget_release_reserve", "region_id": rid, "to_category": to_category, "amount_qian": amount})
	return {"ok": true, "code": "OK", "message": "已释放预备费", "status": "effective", "effect": effect, "before": before, "after": after, "result": result}


func _in_window() -> bool:
	var day: int = int(_session.clock_snapshot().get("day", 0))
	return day >= 1 and day <= 15


func _rej(code: String, message: String) -> Dictionary:
	return {"ok": false, "code": code, "message": message, "status": "rejected", "effect": "", "before": {}, "after": {}, "result": {}}


func _check_idem(client_key: String, digest: String) -> Dictionary:
	if _idem.has(client_key):
		var rec = _idem[client_key]
		if typeof(rec) == TYPE_DICTIONARY:
			var r: Dictionary = rec
			if str(r.get("digest", "")) == digest:
				return {"hit": true, "conflict": false, "result": (r.get("result", {}) as Dictionary).duplicate(true)}
			return {"hit": false, "conflict": true, "result": {}}
	return {"hit": false, "conflict": false, "result": {}}


func _set_idem(client_key: String, digest: String, result: Dictionary) -> void:
	_idem[client_key] = {"digest": digest, "result": result.duplicate(true)}


func _replay(result: Dictionary) -> Dictionary:
	return {"ok": true, "code": "OK", "message": "幂等回放", "status": "effective", "effect": "", "before": {}, "after": {}, "result": (result as Dictionary).duplicate(true)}


# ================================================================
# 每日钩子（年重置 + 月结）
# ================================================================

func on_day(session) -> Dictionary:
	var clock: Dictionary = session.clock_snapshot()
	var year: int = int(clock.get("year", 0))
	var month: int = int(clock.get("month", 0))
	var day: int = int(clock.get("day", 0))
	if year != _year:
		_year_reset(year)
	if day == 30:
		var ym: String = FiscalV1.ym_key(year, month)
		if ym != _last_settled_year_month:
			var sr: Dictionary = _settle_month(session, year, month)
			if not bool(sr.get("ok", false)):
				return sr
			_last_settled_year_month = ym
	return {"ok": true}


func _year_reset(new_year: int) -> void:
	for rid in _region_ids:
		for cat in CATEGORIES:
			_extra[rid][cat] = 0
			_paid_month[rid][cat] = 0
			_paid_this_year[rid][cat] = 0
		_claimed[rid] = 0
		_amend_positive_this_year[rid] = 0
		# arrears / reserve_balance 跨年保留
	_year = new_year


func _settle_month(session, year: int, month: int) -> Dictionary:
	var before: Dictionary = session.fiscal_view().duplicate(true)
	var remaining: int = int(before.get("treasury_cash_qian", 0))
	var plan: Array = []
	var unpaid_base_map: Dictionary = {}
	var unpaid_extra_map: Dictionary = {}
	var deposit_map: Dictionary = {}
	for rid in _region_ids:
		unpaid_base_map[rid] = {}
		unpaid_extra_map[rid] = {}
		for cat in PAY_CATEGORIES:
			var arr: int = _arrears_get(rid, cat)
			var base: int = _defaults_get(rid, cat)
			var extra: int = _extra_get(rid, cat)
			var pay_arr: int = mini(arr, remaining)
			remaining -= pay_arr
			var pay_base: int = mini(base, remaining)
			remaining -= pay_base
			var pay_extra: int = mini(extra, remaining)
			remaining -= pay_extra
			var pay: int = pay_arr + pay_base + pay_extra
			if pay > 0:
				plan.append({"region_id": rid, "category": cat, "amount": pay})
			unpaid_base_map[rid][cat] = (arr - pay_arr) + (base - pay_base)
			unpaid_extra_map[rid][cat] = extra - pay_extra
	for rid in _region_ids:
		var target: int = _defaults_get(rid, "reserve") + _extra_get(rid, "reserve")
		var dep: int = mini(target, remaining)
		remaining -= dep
		deposit_map[rid] = dep
		if dep > 0:
			plan.append({"region_id": rid, "category": "reserve", "amount": dep})
	# 执行 ext（纯机械，金额均 ≤ 当前剩余现金，不会失败；失败即回滚由 lead 侧处理）
	for item in plan:
		var cat: String = str(item["category"])
		var r: Dictionary
		if cat == "reserve":
			r = session.w4_ext("budget", "reserve_deposit", {"region_id": str(item["region_id"]), "amount": int(item["amount"])})
		else:
			r = session.w4_ext("budget", "pay_category", {"region_id": str(item["region_id"]), "category": cat, "amount": int(item["amount"])})
		if typeof(r) != TYPE_DICTIONARY or not bool((r as Dictionary).get("ok", false)):
			return {"ok": false, "code": str((r as Dictionary).get("code", "BUDGET_SETTLE_FAILED")), "message": str((r as Dictionary).get("message", "月结 ext 失败"))}
	# 全部 ext 成功后更新模块状态
	for rid in _region_ids:
		for cat in PAY_CATEGORIES:
			_paid_month[rid][cat] = 0
			_arrears[rid][cat] = int(unpaid_base_map[rid][cat])
			_extra[rid][cat] = 0
		_extra[rid]["reserve"] = 0
	for item in plan:
		var rid: String = str(item["region_id"])
		var cat: String = str(item["category"])
		var amount: int = int(item["amount"])
		if cat == "reserve":
			_reserve_balance[rid] = int(_reserve_balance.get(rid, 0)) + amount
		else:
			_paid_month[rid][cat] = int(_paid_month[rid].get(cat, 0)) + amount
			_paid_this_year[rid][cat] = _paid_this_year_get(rid, cat) + amount
	var after: Dictionary = session.fiscal_view().duplicate(true)
	var effect: Dictionary = {
		"year": year, "month": month,
		"plan": plan.duplicate(true),
		"unpaid_base": unpaid_base_map.duplicate(true),
		"unpaid_extra": unpaid_extra_map.duplicate(true),
		"reserve_deposited": deposit_map.duplicate(true),
	}
	_log_budget({"kind": "settle_month", "year": year, "month": month, "plan": plan.duplicate(true)})
	var result: Dictionary = {
		"paid_month": _paid_month.duplicate(true),
		"arrears": _arrears.duplicate(true),
		"reserve_balance": _reserve_balance.duplicate(true),
	}
	session.record_rule_receipt("budget_settle_month", "OK", "预算月结完成", effect, before, after, result, "budget")
	return {"ok": true, "code": "OK", "message": ""}


# ================================================================
# 公共工程认领 API（供 S09 / S10 同步调用）
# ================================================================

func public_works_available(region_id: String) -> int:
	if not _region_ids.has(region_id):
		return 0
	var annual_base: int = _defaults_get(region_id, "public_works") * MONTHS_PER_YEAR
	var total: int = annual_base + _extra_get(region_id, "public_works")
	var claimed: int = int(_claimed.get(region_id, 0))
	return max(0, total - claimed)


func claim_public_works(region_id: String, amount: int) -> Dictionary:
	if not _region_ids.has(region_id):
		return {"ok": false, "code": "BAD_REGION", "message": "未知地区: " + region_id}
	if amount <= 0:
		return {"ok": false, "code": "INVALID_PAYLOAD", "message": "amount 必须 > 0"}
	var avail: int = public_works_available(region_id)
	if amount > avail:
		return {"ok": false, "code": "INSUFFICIENT_BUDGET", "message": "公共工程可申领额度不足", "available": avail, "requested": amount}
	_claimed[region_id] = int(_claimed.get(region_id, 0)) + amount
	_log_budget({"kind": "claim_public_works", "region_id": region_id, "amount_qian": amount, "remaining": public_works_available(region_id)})
	return {"ok": true, "code": "OK", "amount": amount}


# ================================================================
# W4 fiscal 扩展（apply_ext）：确定性机械改动，保持容器不变量
# ================================================================

func apply_ext(w4_session, kind: String, args: Dictionary) -> Dictionary:
	var state: Dictionary = w4_session._fiscal()
	var clock: Dictionary = w4_session.clock_snapshot()
	match kind:
		"pay_category":
			var rid: String = str(args.get("region_id", ""))
			var category: String = str(args.get("category", ""))
			var amount: int = int(args.get("amount", 0))
			if rid == "" or not CATEGORIES.has(category) or amount <= 0:
				return {"ok": false, "code": "BUDGET_EXT_BAD_ARGS", "message": "pay_category 参数非法"}
			return _ext_pay_category(state, clock, rid, category, amount)
		"reserve_deposit":
			var rid2: String = str(args.get("region_id", ""))
			var amount2: int = int(args.get("amount", 0))
			if rid2 == "" or amount2 <= 0:
				return {"ok": false, "code": "BUDGET_EXT_BAD_ARGS", "message": "reserve_deposit 参数非法"}
			return _ext_reserve_deposit(state, clock, rid2, amount2)
		_:
			return {"ok": false, "code": "BUDGET_EXT_UNKNOWN_KIND", "message": "未知 ext kind: " + kind}


func _ext_pay_category(state: Dictionary, clock: Dictionary, rid: String, category: String, amount: int) -> Dictionary:
	var treasury: int = int(state.get("treasury_cash_qian", 0))
	var by_region = state.get("private_cash_qian_by_region", {})
	if typeof(by_region) != TYPE_DICTIONARY or not (by_region as Dictionary).has(rid):
		return {"ok": false, "code": "BUDGET_EXT_BAD_REGION", "message": "地区不存在: " + rid}
	if amount > treasury:
		return {"ok": false, "code": "BUDGET_EXT_INSUFFICIENT", "message": "国库现金不足"}
	state["treasury_cash_qian"] = treasury - amount
	(by_region as Dictionary)[rid] = int((by_region as Dictionary).get(rid, 0)) + amount
	_append_ledger(state, "w4_budget_pay", clock, {"region_id": rid, "category": category, "amount_qian": amount})
	return {"ok": true, "code": "OK", "message": "", "region_id": rid, "category": category, "amount_qian": amount}


func _ext_reserve_deposit(state: Dictionary, clock: Dictionary, rid: String, amount: int) -> Dictionary:
	var treasury: int = int(state.get("treasury_cash_qian", 0))
	if amount > treasury:
		return {"ok": false, "code": "BUDGET_EXT_INSUFFICIENT", "message": "国库现金不足"}
	state["treasury_cash_qian"] = treasury - amount
	state["external_sector_cash_qian"] = int(state.get("external_sector_cash_qian", 0)) + amount
	_append_ledger(state, "w4_budget_reserve_deposit", clock, {"region_id": rid, "amount_qian": amount})
	return {"ok": true, "code": "OK", "message": "", "region_id": rid, "amount_qian": amount}


## 财政账本追加（复刻 FiscalV1._append_ledger 的机械逻辑；FiscalV1 该函数为私有，不在外部调用）。
static func _append_ledger(state: Dictionary, kind: String, clock: Dictionary, detail: Dictionary) -> Dictionary:
	var seq := int(state["seq"]) + 1
	var entry := {
		"seq": seq,
		"kind": kind,
		"clock": FiscalV1.clock_str(clock),
		"year": int(clock["year"]),
		"month": int(clock["month"]),
		"day": int(clock["day"]),
	}
	for k in detail:
		if not entry.has(k):
			entry[k] = detail[k]
	state["seq"] = seq
	(state["ledger"] as Array).append(entry)
	return entry


# ================================================================
# 快照 / 恢复（状态放在 modules["budget"]，不塞进 W4 fiscal 容器）
# ================================================================

func snapshot_state() -> Dictionary:
	return {
		"schema_version": SCHEMA_VERSION,
		"year": _year,
		"region_ids": _region_ids.duplicate(),
		"defaults": _defaults.duplicate(true),
		"extra": _extra.duplicate(true),
		"reserve_balance": _reserve_balance.duplicate(true),
		"arrears": _arrears.duplicate(true),
		"paid_this_year": _paid_this_year.duplicate(true),
		"paid_month": _paid_month.duplicate(true),
		"claimed": _claimed.duplicate(true),
		"amend_positive_this_year": _amend_positive_this_year.duplicate(true),
		"last_settled_year_month": _last_settled_year_month,
		"ledger": _ledger.duplicate(true),
		"idem": _idem.duplicate(true),
	}


func restore_state(state: Dictionary) -> Dictionary:
	if typeof(state) != TYPE_DICTIONARY:
		return {"ok": false, "code": "MISSING_BUDGET_STATE", "message": "预算状态缺失或非字典"}
	if not state.has("schema_version") or not state.has("region_ids") or not state.has("defaults"):
		return {"ok": false, "code": "MISSING_BUDGET_STATE", "message": "旧 W4-01 快照无预算状态"}
	if int(state.get("schema_version", 0)) != SCHEMA_VERSION:
		return {"ok": false, "code": "BUDGET_STATE_VERSION", "message": "预算状态 schema_version 不支持"}
	var region_ids: Array = []
	var rv = state.get("region_ids", [])
	if typeof(rv) == TYPE_ARRAY:
		for rid in rv:
			region_ids.append(str(rid))
	if region_ids.is_empty():
		return {"ok": false, "code": "BUDGET_STATE_CORRUPT", "message": "预算状态 region_ids 为空"}
	var defaults: Dictionary = {}
	var dv = state.get("defaults", {})
	if typeof(dv) == TYPE_DICTIONARY:
		for rid in (dv as Dictionary):
			defaults[str(rid)] = _intify_cat_map((dv as Dictionary).get(rid, {}))
	_region_ids = region_ids
	_defaults = defaults
	_year = int(state.get("year", _session.clock_snapshot().get("year", 0)))
	_extra = _intify_map(state.get("extra", {}), 0)
	_reserve_balance = _intify_map(state.get("reserve_balance", {}), 0)
	_arrears = _intify_map(state.get("arrears", {}), 0)
	_paid_this_year = _intify_map(state.get("paid_this_year", {}), 0)
	_paid_month = _intify_map(state.get("paid_month", {}), 0)
	_claimed = _intify_map(state.get("claimed", {}), 0)
	_amend_positive_this_year = _intify_map(state.get("amend_positive_this_year", {}), 0)
	_last_settled_year_month = str(state.get("last_settled_year_month", ""))
	_ledger = _intify_ledger(state.get("ledger", []))
	_idem = _intify_idem(state.get("idem", {}))
	# 补齐缺失的 region/category 键，保证后续访问不炸
	for rid in _region_ids:
		if not _extra.has(rid):
			_extra[rid] = _zero_cat_map()
		if not _arrears.has(rid):
			_arrears[rid] = _zero_cat_map()
		if not _paid_this_year.has(rid):
			_paid_this_year[rid] = _zero_cat_map()
		if not _paid_month.has(rid):
			_paid_month[rid] = _zero_cat_map()
		if not _reserve_balance.has(rid):
			_reserve_balance[rid] = 0
		if not _claimed.has(rid):
			_claimed[rid] = 0
		if not _amend_positive_this_year.has(rid):
			_amend_positive_this_year[rid] = 0
	return {"ok": true, "code": "OK", "message": ""}


func _zero_cat_map() -> Dictionary:
	var z: Dictionary = {}
	for cat in CATEGORIES:
		z[cat] = 0
	return z


func _intify_cat_map(v) -> Dictionary:
	var out: Dictionary = {}
	if typeof(v) == TYPE_DICTIONARY:
		for cat in CATEGORIES:
			out[cat] = _to_int((v as Dictionary).get(cat, 0))
	else:
		out = _zero_cat_map()
	return out


func _intify_map(v, default: int) -> Dictionary:
	var out: Dictionary = {}
	if typeof(v) == TYPE_DICTIONARY:
		for rid in (v as Dictionary):
			var row = (v as Dictionary)[rid]
			if typeof(row) == TYPE_DICTIONARY:
				out[str(rid)] = _intify_cat_map(row)
			else:
				out[str(rid)] = _to_int(row)
	else:
		out = {}
	return out


func _intify_ledger(v) -> Array:
	var out: Array = []
	if typeof(v) == TYPE_ARRAY:
		for e in v:
			if typeof(e) == TYPE_DICTIONARY:
				out.append((e as Dictionary).duplicate(true))
	return out


func _intify_idem(v) -> Dictionary:
	var out: Dictionary = {}
	if typeof(v) == TYPE_DICTIONARY:
		for k in (v as Dictionary):
			var rec = (v as Dictionary)[k]
			if typeof(rec) == TYPE_DICTIONARY:
				var r: Dictionary = rec
				var result = r.get("result", {})
				var res_copy: Dictionary = (result as Dictionary).duplicate(true) if typeof(result) == TYPE_DICTIONARY else {}
				out[str(k)] = {"digest": str(r.get("digest", "")), "result": res_copy}
	return out


func _to_int(v) -> int:
	if typeof(v) == TYPE_INT:
		return int(v)
	if typeof(v) == TYPE_FLOAT:
		return int(v)
	if typeof(v) == TYPE_STRING and str(v).is_valid_int():
		return int(str(v))
	return 0


# ================================================================
# 只读视图（供 ReadModel / 测试）
# ================================================================

func budget_view() -> Dictionary:
	return _budget_view()


func _budget_view() -> Dictionary:
	return {
		"year": _year,
		"region_ids": _region_ids.duplicate(),
		"extra": _extra.duplicate(true),
		"reserve_balance": _reserve_balance.duplicate(true),
		"arrears": _arrears.duplicate(true),
		"paid_this_year": _paid_this_year.duplicate(true),
		"paid_month": _paid_month.duplicate(true),
		"claimed": _claimed.duplicate(true),
		"last_settled_year_month": _last_settled_year_month,
		"ledger": _ledger.duplicate(true),
	}


func read_model_fragment(sections: Array = []) -> Dictionary:
	var pw_avail: Dictionary = {}
	for rid in _region_ids:
		pw_avail[rid] = public_works_available(rid)
	var budget: Dictionary = {
		"available": true,
		"source": "real_rules",
		"schema_version": SCHEMA_VERSION,
		"year": _year,
		"region_ids": _region_ids.duplicate(),
		"defaults": _defaults.duplicate(true),
		"extra": _extra.duplicate(true),
		"reserve_balance": _reserve_balance.duplicate(true),
		"arrears": _arrears.duplicate(true),
		"paid_this_year": _paid_this_year.duplicate(true),
		"paid_month": _paid_month.duplicate(true),
		"claimed": _claimed.duplicate(true),
		"public_works_available": pw_avail,
		"last_settled_year_month": _last_settled_year_month,
		"ledger": _ledger.duplicate(true),
	}
	var headline_extra: Dictionary = {
		"budget_arrears_qian_total": _arrears_total(),
		"budget_reserve_qian": _reserve_total(),
	}
	return {"budget": budget, "headline_extra": headline_extra}


# ================================================================
# 内部工具
# ================================================================

func _extra_get(rid: String, cat: String) -> int:
	var row = _extra.get(rid, {})
	if typeof(row) != TYPE_DICTIONARY:
		return 0
	return int((row as Dictionary).get(cat, 0))


func _arrears_get(rid: String, cat: String) -> int:
	var row = _arrears.get(rid, {})
	if typeof(row) != TYPE_DICTIONARY:
		return 0
	return int((row as Dictionary).get(cat, 0))


func _defaults_get(rid: String, cat: String) -> int:
	var row = _defaults.get(rid, {})
	if typeof(row) != TYPE_DICTIONARY:
		return 0
	return int((row as Dictionary).get(cat, 0))


func _paid_this_year_get(rid: String, cat: String) -> int:
	var row = _paid_this_year.get(rid, {})
	if typeof(row) != TYPE_DICTIONARY:
		return 0
	return int((row as Dictionary).get(cat, 0))


func _arrears_total() -> int:
	var total: int = 0
	for rid in _region_ids:
		for cat in CATEGORIES:
			total += _arrears_get(rid, cat)
	return total


func _reserve_total() -> int:
	var total: int = 0
	for rid in _region_ids:
		total += int(_reserve_balance.get(rid, 0))
	return total


func _log_budget(detail: Dictionary) -> Dictionary:
	var e: Dictionary = detail.duplicate(true)
	e["seq"] = _ledger.size() + 1
	var clock: Dictionary = _session.clock_snapshot()
	e["year"] = int(clock.get("year", 0))
	e["month"] = int(clock.get("month", 0))
	e["day"] = int(clock.get("day", 0))
	_ledger.append(e)
	return e.duplicate(true)
