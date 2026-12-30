extends RefCounted
## S09 最小仓廪工程（W4-04 N1-min）：意图 works_start + 每日力役推进 + 完工等级/容量 + 幂等 + 快照。
## 主契约：docs/N1_收口_降本增效/M3/01_S09_仓廪工程接口设计.md。
## 不写 class_name；模块名固定 "works"；状态在 modules["works"]["works_v1"]。
## 财政改动只经 session.w4_ext("works", ...)；预算认领只经 _budget.claim_public_works；
## 不写 W3、不写 W4 财政容器、不改预算模块内部字段。

const FiscalV1 = preload("res://godot/scripts/economy/fiscal_v1.gd")

const SCHEMA_VERSION := 1
const DATA_PATH := "res://data/w4/w4_works_v1.json"

const COST_BUDGET_QIAN_PER_LEVEL := 200
const COST_GRAIN_HE_PER_LEVEL := 120
const WORKDAYS_PER_LEVEL := 60
const CAPACITY_BONUS_HE_PER_LEVEL := 600
const MAX_LEVEL := 3
const WINDOW_DAY_MIN := 1
const WINDOW_DAY_MAX := 15
const SUPPORTED_PROJECT_TYPES: Array = ["granary"]
const WORK_KIND := "granary"

const DEFAULT_CONSTANTS: Dictionary = {
	"cost_budget_qian_per_level": COST_BUDGET_QIAN_PER_LEVEL,
	"cost_grain_he_per_level": COST_GRAIN_HE_PER_LEVEL,
	"workdays_per_level": WORKDAYS_PER_LEVEL,
	"capacity_bonus_he_per_level": CAPACITY_BONUS_HE_PER_LEVEL,
	"max_level": MAX_LEVEL,
	"window_day_min": WINDOW_DAY_MIN,
	"window_day_max": WINDOW_DAY_MAX,
}

var _session = null
var _budget = null
var _region_ids: Array = []
var _c: Dictionary = {}
var _levels: Dictionary = {}
var _capacity_bonus: Dictionary = {}
var _active: Dictionary = {}
var _ledger: Array = []
var _events: Array = []
var _next_seq: int = 1
var _next_project_seq: int = 1
var _idem: Dictionary = {}
var _last_year: int = 0


func _init() -> void:
	pass


# ================================================================
# 接入
# ================================================================

static func create(p_session) -> Dictionary:
	if p_session == null or not (p_session is Object):
		return {"ok": false, "code": "BAD_SESSION", "message": "需要提供 N1LiveSession", "module": null}
	for m in ["w4_ext", "clock_snapshot", "fiscal_view", "granary_read_view", "record_rule_receipt", "read_model"]:
		if not (p_session as Object).has_method(str(m)):
			return {"ok": false, "code": "BAD_SESSION", "message": "session 缺少方法: " + str(m), "module": null}
	var cres: Dictionary = _load_constants()
	if not bool(cres.get("ok", false)):
		return {"ok": false, "code": "WORKS_DATA_INVALID", "message": str(cres.get("message", "")), "module": null}
	var c: Dictionary = cres["constants"]
	var region_ids: Array = []
	var fv: Dictionary = p_session.fiscal_view()
	var pr = fv.get("private_cash_qian_by_region", {})
	if typeof(pr) == TYPE_DICTIONARY:
		for k in (pr as Dictionary).keys():
			region_ids.append(str(k))
	region_ids.sort()
	var mod = load("res://godot/scripts/w4/w4_works_min.gd").new()
	mod._session = p_session
	mod._budget = null
	mod._c = c.duplicate(true)
	mod._region_ids = region_ids.duplicate()
	for rid in mod._region_ids:
		mod._levels[str(rid)] = 0
		mod._capacity_bonus[str(rid)] = 0
		mod._active[str(rid)] = {}
	mod._ledger = []
	mod._events = []
	mod._next_seq = 1
	mod._next_project_seq = 1
	mod._idem = {}
	mod._last_year = int(p_session.clock_snapshot().get("year", 0))
	return {"ok": true, "code": "OK", "message": "", "module": mod}


## 注入依赖：deps["budget"] = W4BudgetMin 实例（缺失时记录 null，调用时报 WORKS_BUDGET_UNAVAILABLE）。
func bind_deps(deps: Dictionary) -> Dictionary:
	_budget = deps.get("budget", null) if typeof(deps) == TYPE_DICTIONARY else null
	return {"ok": true, "code": "OK", "message": ""}


func public_works_remaining(region_id: String) -> int:
	if _budget == null:
		return 0
	return int(_budget.public_works_available(region_id))


# ================================================================
# 常量表
# ================================================================

static func _is_int_like(v) -> bool:
	if typeof(v) == TYPE_INT:
		return true
	if typeof(v) == TYPE_FLOAT:
		return v == floor(v) and abs(v) < 9007199254740992.0
	return false


static func _pos_int_or_neg(v) -> int:
	if not _is_int_like(v):
		return -1
	var n: int = int(v)
	return n if n > 0 else -1


static func _load_constants() -> Dictionary:
	var c: Dictionary = DEFAULT_CONSTANTS.duplicate(true)
	if not FileAccess.file_exists(DATA_PATH):
		return {"ok": true, "constants": c, "message": ""}
	var f := FileAccess.open(DATA_PATH, FileAccess.READ)
	if f == null:
		return {"ok": false, "constants": c, "message": "常数表打开失败: " + DATA_PATH}
	var text: String = f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return {"ok": false, "constants": c, "message": "常数表 JSON 解析失败"}
	var data: Dictionary = parsed
	if not _is_int_like(data.get("schema_version", null)) or int(data.get("schema_version", 0)) != 1:
		return {"ok": false, "constants": c, "message": "常数表 schema_version != 1"}
	var incoming = data.get("constants", {})
	if typeof(incoming) == TYPE_DICTIONARY:
		for k in DEFAULT_CONSTANTS.keys():
			if not (incoming as Dictionary).has(k):
				continue
			var v = (incoming as Dictionary)[k]
			if not _is_int_like(v):
				continue
			var n: int = int(v)
			if n < 0:
				continue
			c[k] = n
	# 最小合法保证：窗口/工日/倍率不能为 0 造成死循环或零成本
	if int(c["workdays_per_level"]) <= 0:
		c["workdays_per_level"] = WORKDAYS_PER_LEVEL
	if int(c["max_level"]) <= 0:
		c["max_level"] = MAX_LEVEL
	if int(c["capacity_bonus_he_per_level"]) < 0:
		c["capacity_bonus_he_per_level"] = CAPACITY_BONUS_HE_PER_LEVEL
	if int(c["window_day_min"]) < 1:
		c["window_day_min"] = WINDOW_DAY_MIN
	if int(c["window_day_max"]) < int(c["window_day_min"]):
		c["window_day_max"] = int(c["window_day_min"])
	return {"ok": true, "constants": c, "message": ""}


# ================================================================
# 意图 specs / handlers（gateway）
# ================================================================

func intent_specs() -> Array:
	return [{
		"kind": "works_start",
		"description": "仓廪工程开工：每月 1–15 日，认领公共工程预算 200 钱/级并扣国库粮 120 合/级，60 工日完工升级",
		"actor": ["ai", "offline"],
		"source": "w4_works_min",
		"payload_schema": {
			"type": "object",
			"required": ["region_id", "project_type", "client_key"],
			"additionalProperties": false,
			"properties": {
				"region_id": {"type": "string", "minLength": 1},
				"project_type": {"type": "string", "enum": ["granary"]},
				"client_key": {"type": "string", "minLength": 1, "maxLength": 64},
			},
		},
	}]


func handlers() -> Dictionary:
	return {"works_start": Callable(self, "_handle_works_start")}


func handle_intent(actor, kind, payload, context) -> Dictionary:
	if str(kind) == "works_start":
		return _handle_works_start(actor, payload, context)
	return _rej("WORKS_INVALID_KIND", "未知意图 kind: " + str(kind))


func _rej(code: String, message: String) -> Dictionary:
	return {"ok": false, "code": code, "message": message, "status": "rejected", "effect": "", "before": {}, "after": {}, "result": {}}


func _replay(client_key: String, digest: String, rid: String) -> Dictionary:
	var rec: Dictionary = _idem[client_key]
	var first_result: Dictionary = (rec.get("result", {}) as Dictionary).duplicate(true)
	var pid: String = str(first_result.get("project_id", ""))
	return {
		"ok": true,
		"code": "WORKS_STARTED",
		"message": "幂等回放",
		"status": "submitted",
		"effect": {"idempotent_replay": true, "kind": "works_start", "region_id": rid, "project_id": pid},
		"before": {},
		"after": {},
		"result": first_result,
	}


func _handle_works_start(actor, payload, context) -> Dictionary:
	# 1. payload 类型
	if typeof(payload) != TYPE_DICTIONARY:
		return _rej("WORKS_INVALID_PAYLOAD", "payload 必须为 Dictionary")
	var pl: Dictionary = payload
	# actor 兜底（gateway 路径已由 spec.actor 把关）
	if str(actor) != "ai" and str(actor) != "offline":
		return _rej("WORKS_ACTOR_NOT_ALLOWED", "works_start 仅允许 ai/offline")
	var rid: String = str(pl.get("region_id", ""))
	# 2. 地区
	if not _region_ids.has(rid):
		return _rej("UNKNOWN_REGION", "未知地区: " + rid)
	# 3. 工程类型
	var project_type: String = str(pl.get("project_type", ""))
	if not SUPPORTED_PROJECT_TYPES.has(project_type):
		return _rej("INVALID_PROJECT_TYPE", "仅支持 granary 工程")
	# 4. client_key 非空且 <=64
	var client_key: String = str(pl.get("client_key", ""))
	if client_key == "" or client_key.length() > 64:
		return _rej("WORKS_INVALID_PAYLOAD", "client_key 必须非空且 ≤64")
	# 5. 模块级幂等（在状态相关校验之前）
	var digest: String = "works_start|" + rid + "|" + project_type
	if _idem.has(client_key):
		var rec = _idem[client_key]
		if typeof(rec) == TYPE_DICTIONARY and str((rec as Dictionary).get("digest", "")) == digest:
			return _replay(client_key, digest, rid)
		return _rej("IDEMPOTENCY_CONFLICT", "client_key 冲突：同 key 不同内容")
	# 6. 日期窗口
	var clock: Dictionary = _session.clock_snapshot()
	var day: int = int(clock.get("day", 0))
	var year: int = int(clock.get("year", 0))
	var month: int = int(clock.get("month", 0))
	var days_elapsed: int = int(clock.get("days_elapsed", 0))
	var wmin: int = int(_c["window_day_min"])
	var wmax: int = int(_c["window_day_max"])
	if day < wmin or day > wmax:
		return _rej("WORKS_WINDOW_CLOSED", "仓廪开工仅限每月 %d–%d 日" % [wmin, wmax])
	# 7. 在建
	var level: int = int(_levels.get(rid, 0))
	var active_cur = _active.get(rid, {})
	if typeof(active_cur) == TYPE_DICTIONARY and not (active_cur as Dictionary).is_empty():
		return _rej("ALREADY_ACTIVE", "该地区已有在建仓廪")
	# 8. 等级
	var max_level: int = int(_c["max_level"])
	if level >= max_level:
		return _rej("MAX_LEVEL", "仓廪已达最高等级 %d" % max_level)
	# 9. 预算依赖
	if _budget == null:
		return _rej("WORKS_BUDGET_UNAVAILABLE", "预算模块未接入")
	# 10. 预算额度
	var cost_budget: int = int(_c["cost_budget_qian_per_level"])
	var avail: int = int(_budget.public_works_available(rid))
	if avail < cost_budget:
		return _rej("INSUFFICIENT_BUDGET", "公共工程可申领额度不足（可用 %d，需 %d）" % [avail, cost_budget])
	# 11. 国库粮
	var cost_grain: int = int(_c["cost_grain_he_per_level"])
	var treasury: int = int(_session.fiscal_view().get("treasury_grain_he", 0))
	if treasury < cost_grain:
		return _rej("INSUFFICIENT_GOODS", "国库粮不足（现有 %d，需 %d）" % [treasury, cost_grain])
	# 12. 执行：先扣粮（经 w4_ext，失败自动回滚），再认领预算，最后提交模块状态
	var gres: Dictionary = _session.w4_ext("works", "grain_deduct", {"region_id": rid, "amount_he": cost_grain})
	if not bool(gres.get("ok", false)):
		return _rej(str(gres.get("code", "INSUFFICIENT_GOODS")), str(gres.get("message", "扣粮失败")))
	var cres: Dictionary = _budget.claim_public_works(rid, cost_budget)
	if not bool(cres.get("ok", false)):
		# 预校验通过后不可达；粮已扣不回补（见 M3/01 §7 步骤 3 说明）
		return _rej(str(cres.get("code", "INSUFFICIENT_BUDGET")), str(cres.get("message", "预算认领失败")))
	var treasury_after: int = treasury - cost_grain
	var budget_after: int = avail - cost_budget
	var pid: String = "wrk-%06d" % _next_project_seq
	var work_required: int = int(_c["workdays_per_level"])
	var level_target: int = level + 1
	var project: Dictionary = {
		"project_id": pid,
		"region_id": rid,
		"project_type": "granary",
		"level_target": level_target,
		"work_done": 0,
		"work_required": work_required,
		"status": "active",
		"started_tick": {"year": year, "month": month, "day": day, "days_elapsed": days_elapsed},
	}
	_active[rid] = project
	_next_project_seq += 1
	var claimed_after: int = cost_budget
	if _budget.has_method("budget_view"):
		var bv: Dictionary = _budget.budget_view()
		var claimed_map = bv.get("claimed", {})
		if typeof(claimed_map) == TYPE_DICTIONARY:
			claimed_after = int((claimed_map as Dictionary).get(rid, budget_after * 0 + cost_budget))
	_append_ledger("works_start", clock, rid, {
		"project_id": pid,
		"cost_budget_qian": cost_budget,
		"cost_grain_he": cost_grain,
		"budget_claimed_after": claimed_after,
		"treasury_grain_after": treasury_after,
	})
	var before: Dictionary = {
		"window_day": day,
		"budget_available": avail,
		"treasury_grain_he": treasury,
		"levels": {rid: level},
		"active": false,
	}
	var after: Dictionary = {
		"budget_available": budget_after,
		"treasury_grain_he": treasury_after,
		"levels": {rid: level},
		"active": true,
		"project_id": pid,
	}
	var effect: Dictionary = {
		"kind": "works_start",
		"region_id": rid,
		"project_type": "granary",
		"project_id": pid,
		"level_before": level,
		"level_target": level_target,
		"cost_budget_qian": cost_budget,
		"cost_grain_he": cost_grain,
		"work_required": work_required,
		"budget_claim": {"category": "public_works", "claimed_qian": cost_budget, "available_after": budget_after},
		"grain_deduct": {"account": "fiscal_v1.treasury_grain_he", "amount_he": cost_grain, "treasury_grain_after": treasury_after, "ledger_seq": int(gres.get("seq", 0))},
		"started_tick": {"year": year, "month": month, "day": day, "days_elapsed": days_elapsed},
	}
	var result: Dictionary = {
		"ok": true,
		"code": "WORKS_STARTED",
		"works_started": true,
		"project_id": pid,
		"region_id": rid,
		"level_target": level_target,
		"work_required": work_required,
		"budget_available_after": budget_after,
		"treasury_grain_after": treasury_after,
	}
	_idem[client_key] = {"digest": digest, "result": result.duplicate(true)}
	return {
		"ok": true,
		"code": "WORKS_STARTED",
		"message": "仓廪工程已开工",
		"status": "submitted",
		"effect": effect,
		"before": before,
		"after": after,
		"result": result,
	}


# ================================================================
# 每日钩子：力役推进 + 完工
# ================================================================

func on_day(session) -> Dictionary:
	var clock: Dictionary = session.clock_snapshot()
	var year: int = int(clock.get("year", 0))
	var month: int = int(clock.get("month", 0))
	if year != _last_year:
		_year_reset(year)
	if _active.is_empty():
		return {"ok": true}
	# F1：月首日（clock 刚推进到 M/1）当月 labor_month 可能尚未在本月 production 阶段刷新，
	# 此刻请求力役会被 W4 桥以 STALE_LABOR_MONTH 拒绝。该情形在下方失败分支静默跳过
	# （不写状态/module_errors，次日起再请求）；但实测 2 月首日 labor_month 已同步，
	# 当日可正常请役（t21.7/t21.8 要求 2/1 完工），故不能按 day==1 一刀切跳过。
	var corvee_months = null
	var fv = session.fiscal_view()
	if typeof(fv) == TYPE_DICTIONARY:
		var pol = (fv as Dictionary).get("policy", {})
		if typeof(pol) == TYPE_DICTIONARY:
			corvee_months = (pol as Dictionary).get("corvee_months", [])
	for rid in _region_ids:
		var proj = _active.get(rid, {})
		if typeof(proj) != TYPE_DICTIONARY or (proj as Dictionary).is_empty():
			continue
		# 农忙月不抢力役：不调用 w4_ext、不写任何状态
		var is_corvee_month: bool = false
		if typeof(corvee_months) == TYPE_ARRAY:
			for m in (corvee_months as Array):
				if int(m) == month:
					is_corvee_month = true
					break
		if not is_corvee_month:
			continue
		var pd: Dictionary = proj
		var work_required: int = int(pd.get("work_required", _c["workdays_per_level"]))
		var work_done: int = int(pd.get("work_done", 0))
		var remaining: int = work_required - work_done
		if remaining <= 0:
			continue
		var res: Dictionary = session.w4_ext("works", "corvee_consume", {"region_id": rid, "days": remaining})
		if not bool(res.get("ok", false)):
			var code: String = str(res.get("code", ""))
			if code == "W4_WORKS_SEASON_CLOSED" or code == "W4_CORVEE_NOT_ELIGIBLE":
				continue
			# F1：月首日当月工日账未同步 → 视为本日暂不可请役，静默跳过（w4_ext 失败已整笔回滚，
			# 不写状态、不写 module_errors）；次日起再次请求剩余 remaining。
			if code == "W4_LABOR_BRIDGE_REJECTED" and (str(res.get("message", "")) + str(res.get("error", ""))).contains("STALE_LABOR_MONTH"):
				continue
			return {"ok": false, "code": code, "message": str(res.get("message", ""))}
		var g: int = int(res.get("granted_days", 0))
		if g <= 0:
			continue  # 不白送
		var done_after: int = work_done + g
		pd["work_done"] = done_after
		_active[rid] = pd
		_append_ledger("works_progress", clock, rid, {
			"project_id": str(pd.get("project_id", "")),
			"granted_days": g,
			"requested_days": remaining,
			"work_done": done_after,
			"work_required": work_required,
			"w3_bridge_id": res.get("w3_bridge_id", 0),
			"w3_request_id": res.get("w3_request_id", 0),
		})
		if done_after >= work_required:
			_complete(session, rid, pd)
	return {"ok": true}


func _year_reset(new_year: int) -> void:
	# 仅年度性临时值；levels/active/work_done/capacity/ledger/events/idem 跨年保留。
	_last_year = new_year


func _complete(session, rid: String, proj: Dictionary) -> void:
	var clock: Dictionary = session.clock_snapshot()
	var year: int = int(clock.get("year", 0))
	var month: int = int(clock.get("month", 0))
	var day: int = int(clock.get("day", 0))
	var days_elapsed: int = int(clock.get("days_elapsed", 0))
	var bonus: int = int(_c["capacity_bonus_he_per_level"])
	var max_level: int = int(_c["max_level"])
	var level_before: int = int(_levels.get(rid, 0))
	var level_after: int = level_before + 1
	if level_after > max_level:
		level_after = max_level
	var cap_before: int = int(_capacity_bonus.get(rid, 0))
	var cap_after: int = cap_before + bonus if level_before < max_level else cap_before
	_levels[rid] = level_after
	_capacity_bonus[rid] = cap_after
	_active[rid] = {}
	var before: Dictionary = {"region_id": rid, "level": level_before, "capacity_bonus": cap_before, "active": true}
	var after: Dictionary = {"region_id": rid, "level": level_after, "capacity_bonus": cap_after, "active": false}
	var pid: String = str(proj.get("project_id", ""))
	var text: String = "仓廪完工：%s 升至 %d 级（容量加成 +%d 合）" % [rid, level_after, bonus]
	var ev: Dictionary = {
		"seq": _events.size() + 1,
		"kind": "works_completed",
		"region_id": rid,
		"project_id": pid,
		"level": level_after,
		"capacity_bonus_he": cap_after,
		"tick": {"year": year, "month": month, "day": day, "days_elapsed": days_elapsed},
		"receipt_id": "",
		"text": text,
	}
	_events.append(ev)
	var effect: Dictionary = {
		"kind": "works_completed",
		"region_id": rid,
		"project_id": pid,
		"level": level_after,
		"capacity_bonus_he": cap_after,
		"level_before": level_before,
		"capacity_bonus_before": cap_before,
	}
	var result: Dictionary = {"ok": true, "level": level_after, "capacity_bonus_he": cap_after}
	var rc: Dictionary = session.record_rule_receipt("works_completed", "WORKS_COMPLETED", text, effect, before, after, result, "rule")
	var receipt_id: String = str(rc.get("receipt_id", ""))
	ev["receipt_id"] = receipt_id
	_events[_events.size() - 1] = ev
	_append_ledger("works_completed", clock, rid, {
		"project_id": pid,
		"level": level_after,
		"level_before": level_before,
		"capacity_bonus_he": cap_after,
		"receipt_id": receipt_id,
	})


func _append_ledger(kind: String, clock: Dictionary, rid: String, detail: Dictionary) -> Dictionary:
	var entry: Dictionary = {
		"seq": _next_seq,
		"kind": kind,
		"clock": FiscalV1.clock_str(clock),
		"year": int(clock.get("year", 0)),
		"month": int(clock.get("month", 0)),
		"day": int(clock.get("day", 0)),
		"region_id": rid,
	}
	for k in detail.keys():
		if not entry.has(k):
			entry[k] = detail[k]
	_next_seq += 1
	_ledger.append(entry)
	return entry


# ================================================================
# apply_ext（被 w4_ext 在全新实例上调用；必须无状态、确定性）
# ================================================================

func apply_ext(w4_session, kind: String, args: Dictionary) -> Dictionary:
	match str(kind):
		"grain_deduct":
			var rid: String = str(args.get("region_id", ""))
			var amount: int = _pos_int_or_neg(args.get("amount_he", null))
			if rid == "" or amount <= 0:
				return {"ok": false, "code": "WORK_EXT_BAD_ARGS", "message": "grain_deduct 参数非法"}
			var state: Dictionary = w4_session._fiscal()
			var pr = state.get("private_cash_qian_by_region", {})
			if typeof(pr) != TYPE_DICTIONARY or not (pr as Dictionary).has(rid):
				return {"ok": false, "code": "UNKNOWN_REGION", "message": "未知地区: " + rid}
			var treasury: int = int(state.get("treasury_grain_he", 0))
			if treasury < amount:
				return {"ok": false, "code": "INSUFFICIENT_GOODS", "message": "国库粮不足"}
			state["treasury_grain_he"] = treasury - amount
			var clock: Dictionary = w4_session.clock_snapshot()
			FiscalV1._append_ledger(state, "works_grain_deduct", clock, {"region_id": rid, "amount_he": amount, "treasury_grain_after": treasury - amount})
			return {"ok": true, "code": "OK", "message": "", "region_id": rid, "amount_he": amount, "treasury_grain_before": treasury, "treasury_grain_after": treasury - amount, "seq": int(state["seq"])}
		"corvee_consume":
			var rid2: String = str(args.get("region_id", ""))
			var days: int = _pos_int_or_neg(args.get("days", null))
			if rid2 == "" or days <= 0:
				return {"ok": false, "code": "WORK_EXT_BAD_ARGS", "message": "corvee_consume 参数非法"}
			var res: Dictionary = w4_session._corvee_consume_for_works(rid2, days, WORK_KIND)
			if not bool(res.get("ok", false)):
				return res
			return {
				"ok": true,
				"code": "OK",
				"message": "",
				"region_id": rid2,
				"requested_days": days,
				"granted_days": int(res.get("granted_days", 0)),
				"quota_days": int(res.get("quota_days", 0)),
				"shortfall_days": int(res.get("shortfall_days", 0)),
				"w3_bridge_id": res.get("w3_bridge_id", 0),
				"w3_request_id": int(res.get("w3_request_id", 0)),
			}
		_:
			return {"ok": false, "code": "WORK_EXT_UNKNOWN_KIND", "message": "未知 ext kind: " + str(kind)}


# ================================================================
# 快照 / 恢复
# ================================================================

func snapshot_state() -> Dictionary:
	return {
		"works_v1": {
			"schema_version": SCHEMA_VERSION,
			"region_ids": _region_ids.duplicate(),
			"levels": _levels.duplicate(true),
			"capacity_bonus": _capacity_bonus.duplicate(true),
			"active_by_region": _active.duplicate(true),
			"ledger": _ledger.duplicate(true),
			"events": _events.duplicate(true),
			"next_seq": _next_seq,
			"next_project_seq": _next_project_seq,
			"idem": _idem.duplicate(true),
		},
	}


static func _intify_all(v):
	if typeof(v) == TYPE_FLOAT and v == floor(v) and abs(v) < 9007199254740992.0:
		return int(v)
	if typeof(v) == TYPE_DICTIONARY:
		var out: Dictionary = {}
		for k in (v as Dictionary).keys():
			out[k] = _intify_all((v as Dictionary)[k])
		return out
	if typeof(v) == TYPE_ARRAY:
		var arr: Array = []
		for x in (v as Array):
			arr.append(_intify_all(x))
		return arr
	return v


static func _sres(code: String, message: String) -> Dictionary:
	return {"ok": false, "code": code, "message": message}


static func _project_seq(pid: String) -> int:
	if not pid.begins_with("wrk-"):
		return 0
	var suffix: String = pid.substr(4)
	if not suffix.is_valid_int():
		return 0
	return int(suffix)


func restore_state(state: Dictionary) -> Dictionary:
	# 1. 外层
	if typeof(state) != TYPE_DICTIONARY or not state.has("works_v1"):
		return _sres("MISSING_WORKS_STATE", "works 模块状态缺失")
	var wv = state["works_v1"]
	if typeof(wv) != TYPE_DICTIONARY:
		return _sres("WORKS_STATE_CORRUPT", "works_v1 必须为字典")
	var w: Dictionary = wv
	# 2. 版本
	if not _is_int_like(w.get("schema_version", null)) or int(w.get("schema_version", 0)) != SCHEMA_VERSION:
		return _sres("WORKS_STATE_VERSION", "works 状态 schema_version 不支持")
	# 3. region_ids
	var rv = w.get("region_ids", null)
	if typeof(rv) != TYPE_ARRAY or (rv as Array).is_empty():
		return _sres("WORKS_STATE_CORRUPT", "works 状态 region_ids 为空")
	var region_ids: Array = []
	var seen: Dictionary = {}
	for x in (rv as Array):
		if typeof(x) != TYPE_STRING or str(x) == "":
			return _sres("WORKS_STATE_CORRUPT", "works 状态 region_ids 必须为非空字符串数组")
		var rs: String = str(x)
		if seen.has(rs):
			return _sres("WORKS_STATE_CORRUPT", "works 状态 region_ids 重复: " + rs)
		seen[rs] = true
		region_ids.append(rs)
	var bonus: int = int(_c["capacity_bonus_he_per_level"])
	var workdays: int = int(_c["workdays_per_level"])
	var max_level: int = int(_c["max_level"])
	# 4. levels / capacity_bonus
	var lv_raw = w.get("levels", null)
	var cb_raw = w.get("capacity_bonus", null)
	if typeof(lv_raw) != TYPE_DICTIONARY or typeof(cb_raw) != TYPE_DICTIONARY:
		return _sres("WORKS_STATE_CORRUPT", "levels/capacity_bonus 必须为字典")
	var levels: Dictionary = {}
	var caps: Dictionary = {}
	for rid in region_ids:
		if not (lv_raw as Dictionary).has(rid) or not (cb_raw as Dictionary).has(rid):
			return _sres("WORKS_STATE_CORRUPT", "levels/capacity_bonus 缺少地区: " + str(rid))
		var lvv = (lv_raw as Dictionary)[rid]
		var cbv = (cb_raw as Dictionary)[rid]
		if not _is_int_like(lvv) or not _is_int_like(cbv):
			return _sres("WORKS_STATE_CORRUPT", "levels/capacity_bonus 必须为整数: " + str(rid))
		var lv_i: int = int(lvv)
		var cb_i: int = int(cbv)
		if lv_i < 0 or lv_i > max_level:
			return _sres("WORKS_STATE_CORRUPT", "levels 越界: " + str(rid))
		if cb_i < 0 or cb_i != lv_i * bonus:
			return _sres("WORKS_STATE_CORRUPT", "capacity_bonus 与 levels 不一致: " + str(rid))
		levels[str(rid)] = lv_i
		caps[str(rid)] = cb_i
	# 5. active_by_region
	var av_raw = w.get("active_by_region", null)
	if typeof(av_raw) != TYPE_DICTIONARY:
		return _sres("WORKS_STATE_CORRUPT", "active_by_region 必须为字典")
	var active: Dictionary = {}
	for rid in region_ids:
		var rs2: String = str(rid)
		if not (av_raw as Dictionary).has(rs2):
			return _sres("WORKS_STATE_CORRUPT", "active_by_region 缺少地区: " + rs2)
		var pv = (av_raw as Dictionary)[rs2]
		if typeof(pv) != TYPE_DICTIONARY:
			return _sres("WORKS_STATE_CORRUPT", "active 项必须为字典: " + rs2)
		var pd: Dictionary = pv
		if pd.is_empty():
			active[rs2] = {}
			continue
		if str(pd.get("project_type", "")) != "granary":
			return _sres("WORKS_STATE_CORRUPT", "active project_type 非 granary: " + rs2)
		if str(pd.get("status", "")) != "active":
			return _sres("WORKS_STATE_CORRUPT", "active status 非 active: " + rs2)
		if not _is_int_like(pd.get("work_required", null)) or int(pd.get("work_required", -1)) != workdays:
			return _sres("WORKS_STATE_CORRUPT", "active work_required 非法: " + rs2)
		if not _is_int_like(pd.get("work_done", null)):
			return _sres("WORKS_STATE_CORRUPT", "active work_done 非法: " + rs2)
		var wd: int = int(pd.get("work_done", -1))
		if wd < 0 or wd >= workdays:
			return _sres("WORKS_STATE_CORRUPT", "active work_done 越界: " + rs2)
		if not _is_int_like(pd.get("level_target", null)):
			return _sres("WORKS_STATE_CORRUPT", "active level_target 非法: " + rs2)
		var lt: int = int(pd.get("level_target", -1))
		if lt != int(levels[rs2]) + 1:
			return _sres("WORKS_STATE_CORRUPT", "active level_target 与 levels 不一致: " + rs2)
		if int(levels[rs2]) >= max_level:
			return _sres("WORKS_STATE_CORRUPT", "active 存在但等级已满: " + rs2)
		var st_raw = pd.get("started_tick", {})
		var st: Dictionary = {"year": 0, "month": 0, "day": 0, "days_elapsed": 0}
		if typeof(st_raw) == TYPE_DICTIONARY:
			for k in st.keys():
				if _is_int_like((st_raw as Dictionary).get(k, null)):
					st[k] = int((st_raw as Dictionary)[k])
		active[rs2] = {
			"project_id": str(pd.get("project_id", "")),
			"region_id": rs2,
			"project_type": "granary",
			"level_target": lt,
			"work_done": wd,
			"work_required": workdays,
			"status": "active",
			"started_tick": st,
		}
	# 6. ledger / events / idem / next_seq
	var lgr = w.get("ledger", null)
	if typeof(lgr) != TYPE_ARRAY:
		return _sres("WORKS_STATE_CORRUPT", "ledger 必须为数组")
	var ledger: Array = []
	for i in range((lgr as Array).size()):
		var le = (lgr as Array)[i]
		if typeof(le) != TYPE_DICTIONARY:
			return _sres("WORKS_STATE_CORRUPT", "ledger 条目必须为字典")
		var led: Dictionary = (le as Dictionary).duplicate(true)
		if not _is_int_like(led.get("seq", null)) or int(led.get("seq", 0)) != i + 1:
			return _sres("WORKS_STATE_CORRUPT", "ledger seq 不连续")
		ledger.append(_intify_all(led))
	var evr = w.get("events", null)
	if typeof(evr) != TYPE_ARRAY:
		return _sres("WORKS_STATE_CORRUPT", "events 必须为数组")
	var events: Array = []
	for ev in (evr as Array):
		if typeof(ev) != TYPE_DICTIONARY:
			return _sres("WORKS_STATE_CORRUPT", "events 条目必须为字典")
		events.append(_intify_all((ev as Dictionary).duplicate(true)))
	var next_seq_v = w.get("next_seq", null)
	if not _is_int_like(next_seq_v):
		return _sres("WORKS_STATE_CORRUPT", "next_seq 必须为整数")
	var next_seq: int = int(next_seq_v)
	if next_seq != ledger.size() + 1:
		return _sres("WORKS_STATE_CORRUPT", "next_seq 与 ledger 长度不一致")
	var idem_raw = w.get("idem", {})
	if idem_raw == null:
		idem_raw = {}
	if typeof(idem_raw) != TYPE_DICTIONARY:
		return _sres("WORKS_STATE_CORRUPT", "idem 必须为字典")
	var idem: Dictionary = {}
	for k in (idem_raw as Dictionary).keys():
		var rec = (idem_raw as Dictionary)[k]
		if typeof(rec) != TYPE_DICTIONARY:
			return _sres("WORKS_STATE_CORRUPT", "idem 条目必须为字典")
		idem[str(k)] = _intify_all((rec as Dictionary).duplicate(true))
	var nps_raw = w.get("next_project_seq", 1)
	var next_project_seq: int = int(nps_raw) if _is_int_like(nps_raw) else 1
	if next_project_seq < 1:
		next_project_seq = 1
	# 扫描 ledger/events 已出现的项目序号，保证不重用
	for ent in ledger:
		if typeof(ent) == TYPE_DICTIONARY:
			var s1: int = _project_seq(str((ent as Dictionary).get("project_id", "")))
			if s1 + 1 > next_project_seq:
				next_project_seq = s1 + 1
	for ent in events:
		if typeof(ent) == TYPE_DICTIONARY:
			var s2: int = _project_seq(str((ent as Dictionary).get("project_id", "")))
			if s2 + 1 > next_project_seq:
				next_project_seq = s2 + 1
	# 7. 一次性提交（校验全部通过后才修改既有状态）
	_region_ids = region_ids
	_levels = levels
	_capacity_bonus = caps
	_active = active
	_ledger = ledger
	_events = events
	_next_seq = next_seq
	_next_project_seq = next_project_seq
	_idem = idem
	_last_year = int(_session.clock_snapshot().get("year", 0)) if _session != null else 0
	return {"ok": true, "code": "OK", "message": ""}


# ================================================================
# 只读投影
# ================================================================

func read_model_fragment(sections: Array = []) -> Dictionary:
	var rids: Array = _region_ids.duplicate()
	rids.sort()
	var levels_by_region: Dictionary = {}
	var capacity_by_region: Dictionary = {}
	var active_list: Array = []
	var active_by_region: Dictionary = {}
	var pw_remaining: Dictionary = {}
	var cap_total: int = 0
	var pw_total: int = 0
	var active_count: int = 0
	for rid in rids:
		var rs: String = str(rid)
		var lv: int = int(_levels.get(rs, 0))
		var cap: int = int(_capacity_bonus.get(rs, 0))
		levels_by_region[rs] = lv
		capacity_by_region[rs] = cap
		cap_total += cap
		var pr = _active.get(rs, {})
		if typeof(pr) == TYPE_DICTIONARY and not (pr as Dictionary).is_empty():
			active_by_region[rs] = (pr as Dictionary).duplicate(true)
			active_list.append((pr as Dictionary).duplicate(true))
			active_count += 1
		else:
			active_by_region[rs] = {}
		var rem: int = public_works_remaining(rs)
		pw_remaining[rs] = rem
		pw_total += rem
	var last_event_seq: int = 0
	if _events.size() > 0:
		var last_ev = _events[_events.size() - 1]
		if typeof(last_ev) == TYPE_DICTIONARY:
			last_event_seq = int((last_ev as Dictionary).get("seq", _events.size()))
	var works: Dictionary = {
		"available": true,
		"source": "real_rules",
		"schema_version": SCHEMA_VERSION,
		"levels_by_region": levels_by_region.duplicate(true),
		"capacity_bonus_by_region": capacity_by_region.duplicate(true),
		"active": active_list.duplicate(true),
		"active_by_region": active_by_region.duplicate(true),
		"public_works_remaining": pw_remaining.duplicate(true),
		"granary_capacity_bonus_by_region": capacity_by_region.duplicate(true),
		"constants": _c.duplicate(true),
		"ledger_count": _ledger.size(),
		"events_count": _events.size(),
		"last_event_seq": last_event_seq,
		"idempotency_keys": _idem.size(),
	}
	var headline_extra: Dictionary = {
		"works_capacity_bonus_total_he": cap_total,
		"works_public_works_remaining_qian_total": pw_total,
		"works_active_count": active_count,
	}
	return {"works": works.duplicate(true), "headline_extra": headline_extra.duplicate(true)}
