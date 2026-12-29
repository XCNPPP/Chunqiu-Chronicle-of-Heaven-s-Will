class_name W4MinSession
extends RefCounted
## W4-min 最小模块/适配器：把 W4-01 三个 kind 封装成 Gateway 需要的 handlers + specs。
## 模块自身不保存第二份经济/税务状态 —— 唯一所有者是 N1LiveSession 内的 W4Session。
## handle_intent 经真实 w4_request(kind,payload) 执行，返回统一 handler 形状
## {"ok","code","message","status","effect","before","after","result"}，保留 W4 原始 code/信息。

const KINDS: Array = ["tax_policy_set", "tax_waiver_apply", "tax_defer_apply"]

var _session = null  # N1LiveSession（仅调用其薄委托，不保存状态）


static func create(p_session) -> Dictionary:
	if p_session == null or typeof(p_session) != TYPE_OBJECT or not p_session.has_method("w4_request"):
		return {"ok": false, "code": "BAD_SESSION", "message": "p_session 必须为 N1LiveSession 实例", "module": null}
	var m: W4MinSession = new()
	m._session = p_session
	return {"ok": true, "code": "OK", "message": "", "module": m}


## 三个 kind 的 intent spec（含 payload_schema）。actor 白名单 S02 仅 offline/ai。
func intent_specs() -> Array:
	return [
		{
			"kind": "tax_policy_set",
			"description": "设定田租/口赋/户赋/力役等税政策参数（至少一个 POLICY 键，可整表重设）",
			"actor": ["offline", "ai"],
			"source": "w4_min",
			"payload_schema": {
				"type": "object",
				"required": ["client_key"],
				"additionalProperties": false,
				"properties": {
					"client_key": {"type": "string", "minLength": 1},
					"land_rent_bp": {"type": "integer", "minimum": 0, "maximum": 3000},
					"poll_per_adult_qian": {"type": "integer", "minimum": 0, "maximum": 20},
					"household_qian": {"type": "integer", "minimum": 0, "maximum": 100},
					"collection_cost_bp": {"type": "integer", "minimum": 0, "maximum": 2000},
					"corvee_days_per_adult_male": {"type": "integer", "minimum": 0, "maximum": 60},
					"corvee_month_cap_days": {"type": "integer", "minimum": 0, "maximum": 10},
					"people_per_household": {"type": "integer", "minimum": 1, "maximum": 20},
					"busy_months": {"type": "array"},
					"corvee_months": {"type": "array"},
				},
			},
		},
		{
			"kind": "tax_waiver_apply",
			"description": "对指定地区/税种/月份的应征税额按 bp 减免（0..10000，10000=全免）",
			"actor": ["offline", "ai"],
			"source": "w4_min",
			"payload_schema": {
				"type": "object",
				"required": ["region", "tax_type", "year", "month", "waive_bp", "client_key"],
				"additionalProperties": false,
				"properties": {
					"region": {"type": "string", "minLength": 1},
					"tax_type": {"type": "string", "enum": ["poll_household"]},
					"year": {"type": "integer"},
					"month": {"type": "integer", "minimum": 1, "maximum": 12},
					"waive_bp": {"type": "integer", "minimum": 0, "maximum": 10000},
					"client_key": {"type": "string", "minLength": 1},
				},
			},
		},
		{
			"kind": "tax_defer_apply",
			"description": "对指定地区/税种/月份到期税额递延（defer_months 1..3，且 month+defer_months<=12）",
			"actor": ["offline", "ai"],
			"source": "w4_min",
			"payload_schema": {
				"type": "object",
				"required": ["region", "tax_type", "year", "month", "defer_months", "client_key"],
				"additionalProperties": false,
				"properties": {
					"region": {"type": "string", "minLength": 1},
					"tax_type": {"type": "string", "enum": ["poll_household"]},
					"year": {"type": "integer"},
					"month": {"type": "integer", "minimum": 1, "maximum": 12},
					"defer_months": {"type": "integer", "minimum": 1, "maximum": 3},
					"client_key": {"type": "string", "minLength": 1},
				},
			},
		},
	]


## handlers: kind -> Callable(actor, payload, context) -> Dictionary（统一 handler 形状）。
func handlers() -> Dictionary:
	return {
		"tax_policy_set": func(actor, payload, context): return _dispatch("tax_policy_set", actor, payload, context),
		"tax_waiver_apply": func(actor, payload, context): return _dispatch("tax_waiver_apply", actor, payload, context),
		"tax_defer_apply": func(actor, payload, context): return _dispatch("tax_defer_apply", actor, payload, context),
	}


func handler_for(kind) -> Callable:
	return handlers().get(str(kind), Callable())


func handle_intent(actor, kind, payload, context) -> Dictionary:
	return _dispatch(str(kind), actor, payload, context)


func _dispatch(kind: String, actor, payload, context) -> Dictionary:
	if not KINDS.has(kind):
		return _rej("W4_INVALID_KIND", "W4-min 不支持 kind: " + kind)
	if typeof(payload) != TYPE_DICTIONARY:
		return _rej("W4_INVALID_PAYLOAD", "payload 必须为 Dictionary")
	var before: Dictionary = _session.fiscal_view()
	var res: Dictionary = _session.w4_request(kind, payload)
	if not res.get("ok", false):
		return _rej(str(res.get("code", "W4_REJECTED")), str(res.get("message", res.get("error", ""))))
	var after: Dictionary = _session.fiscal_view()
	return {
		"ok": true,
		"code": "OK",
		"message": str(res.get("message", "")),
		"status": "effective",
		"effect": _effect_summary(kind, payload, res),
		"before": before,
		"after": after,
		"result": res.duplicate(true),
	}


func _rej(code: String, message: String) -> Dictionary:
	return {"ok": false, "code": code, "message": message, "status": "rejected", "effect": "", "before": {}, "after": {}, "result": {}}


func _effect_summary(kind: String, payload: Dictionary, res: Dictionary) -> Dictionary:
	match kind:
		"tax_policy_set":
			return {"kind": kind, "policy": (res.get("policy", {}) as Dictionary).duplicate(true)}
		"tax_waiver_apply":
			return {"kind": kind, "region": str(payload.get("region", "")), "tax_type": str(payload.get("tax_type", "")), "target_month": str(payload.get("year", "")) + "/" + str(payload.get("month", "")), "waive_bp": int(payload.get("waive_bp", 0))}
		"tax_defer_apply":
			return {"kind": kind, "region": str(payload.get("region", "")), "due_month": str(res.get("due_month", "")), "defer_months": int(payload.get("defer_months", 0))}
	return {"kind": kind}


## 只读数据源访问（finance/granary 片段），深拷贝出口经 session 委托。
func read_model_fragment(sections: Array = []) -> Dictionary:
	var s: Array = sections
	if s.is_empty():
		s = ["granary", "finance"]
	return _session.read_model(s)
