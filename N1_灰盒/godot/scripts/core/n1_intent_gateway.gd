class_name N1IntentGateway
extends RefCounted
## N1 意图网关（契约 §3）：fail-closed 意图路由 + 幂等 + payload schema 校验。
## 内部仅存 _session（N1LiveSession），不导出 get_session、不导出 Node/RefCounted/Callable。
## submit(actor, request) 永远返回 receipt 字典，不抛不返回 null。

const EconomyLoader = preload("res://godot/scripts/economy/economy_loader.gd")

const ACTORS: Array = ["offline", "ai", "ui_destiny", "system"]

var _session = null          # N1LiveSession
var _specs: Dictionary = {}  # kind -> spec（含 actor / payload_schema）
var _idem: Dictionary = {}   # (actor + "\u001f" + request_id) -> {kind, digest, receipt}（仅成功尝试）


static func create(p_session, p_registry: Array = []) -> Dictionary:
	if p_session == null or typeof(p_session) != TYPE_OBJECT:
		return {"ok": false, "code": "BAD_SESSION", "message": "p_session 必须为 N1LiveSession 实例", "gateway": null}
	if not p_session.has_method("record_receipt") or not p_session.has_method("intent_specs"):
		return {"ok": false, "code": "BAD_SESSION", "message": "p_session 缺少 N1LiveSession 必要方法", "gateway": null}
	var g: N1IntentGateway = new()
	g._session = p_session
	for sp in p_session.intent_specs():
		if typeof(sp) == TYPE_DICTIONARY and sp.has("kind"):
			g._specs[str(sp["kind"])] = (sp as Dictionary).duplicate(true)
	for sp in p_registry:
		if typeof(sp) == TYPE_DICTIONARY and sp.has("kind") and not g._specs.has(str(sp["kind"])):
			g._specs[str(sp["kind"])] = (sp as Dictionary).duplicate(true)
	g._rebuild_idem()
	return {"ok": true, "code": "OK", "message": "", "gateway": g}


func _rebuild_idem() -> void:
	_idem.clear()
	for r in _session.receipts_view():
		if typeof(r) != TYPE_DICTIONARY:
			continue
		var rd: Dictionary = r
		if not bool(rd.get("ok", false)):
			continue
		var key: String = str(rd.get("actor", "")) + "\u001f" + str(rd.get("request_id", ""))
		if key == "\u001f" or _idem.has(key):
			continue
		_idem[key] = {"kind": str(rd.get("kind", "")), "digest": str(rd.get("payload_digest", "")), "receipt": rd.duplicate(true)}


## ---- submit ----

func submit(actor, request) -> Dictionary:
	var tick: Dictionary = _session.clock_snapshot()

	# 1) actor 白名单
	if typeof(actor) != TYPE_STRING or not ACTORS.has(str(actor)):
		return _reject(tick, _as_str(actor), "", "", "", "BAD_ACTOR", "actor 必须为 offline/ai/ui_destiny/system 之一")
	var actor_s: String = str(actor)

	# 2) envelope：恰含三键
	if typeof(request) != TYPE_DICTIONARY or not _exact_keys(request, ["request_id", "kind", "payload"]):
		return _reject(tick, actor_s, "", "", "", "BAD_ENVELOPE", "request 必须恰含 request_id/kind/payload")
	var request_id: String = str(request["request_id"])
	var kind: String = str(request["kind"]) if typeof(request["kind"]) == TYPE_STRING else ""
	var payload: Variant = request["payload"]

	# 3) 字段校验
	if not _valid_request_id(request_id):
		return _reject(tick, actor_s, request_id, kind, "", "BAD_ENVELOPE", "request_id 必须非空、≤64 字符且匹配 ^[A-Za-z0-9_.:-]+$")
	if typeof(request["kind"]) != TYPE_STRING or kind == "":
		return _reject(tick, actor_s, request_id, "", "", "BAD_ENVELOPE", "kind 必须为非空字符串")
	if typeof(payload) != TYPE_DICTIONARY:
		return _reject(tick, actor_s, request_id, kind, "", "BAD_ENVELOPE", "payload 必须为 Dictionary")

	var digest: String = EconomyLoader.canonical_text({"kind": kind, "payload": payload})
	var idkey: String = actor_s + "\u001f" + request_id

	# 4) 幂等（仅成功尝试锁）
	if _idem.has(idkey):
		var prior: Dictionary = _idem[idkey]
		if str(prior.get("digest", "")) != digest:
			return _reject(tick, actor_s, request_id, kind, digest, "IDEMPOTENCY_CONFLICT", "同 request_id 但 kind/payload 与首次成功不一致")
		var replay: Dictionary = (prior["receipt"] as Dictionary).duplicate(true)
		replay["idempotent_replay"] = true
		replay["tick"] = tick
		replay["payload_digest"] = digest
		return _session.record_receipt(replay)

	# 5) catalog / handler
	var spec: Dictionary = _specs.get(kind, {})
	if spec.is_empty() or not (spec.get("actor", []) as Array).has(actor_s):
		return _reject(tick, actor_s, request_id, kind, digest, "UNKNOWN_INTENT", "kind 不在该 actor 的 catalog")
	if not _session.has_handler(kind):
		return _reject(tick, actor_s, request_id, kind, digest, "UNKNOWN_INTENT", "kind 无注册 handler")

	# 6) payload schema 校验
	var schema: Variant = spec.get("payload_schema", {})
	if typeof(schema) == TYPE_DICTIONARY:
		var verr: String = _validate_schema(payload, schema)
		if verr != "":
			return _reject(tick, actor_s, request_id, kind, digest, "INVALID_PAYLOAD", verr)

	# 7) 调 handler
	var hres: Dictionary = _session.call_handler(kind, actor_s, payload, {"gateway": self, "request_id": request_id})
	if typeof(hres) != TYPE_DICTIONARY:
		return _reject(tick, actor_s, request_id, kind, digest, "REJECTED_INTERNAL", "handler 返回非字典")
	var status: String = str(hres.get("status", ""))
	if not ["effective", "submitted", "rejected"].has(status):
		return _reject(tick, actor_s, request_id, kind, digest, "REJECTED_INTERNAL", "handler status 非法")
	var hok: bool = bool(hres.get("ok", false))
	var hcode: String = str(hres.get("code", "OK")).to_upper()
	var hmsg: String = str(hres.get("message", ""))
	var heffect: Variant = hres.get("effect", "")
	var hbefore: Variant = hres.get("before", {})
	var hafter: Variant = hres.get("after", {})
	var hresult: Variant = hres.get("result", {})

	var ok: bool = hok and (status == "effective" or status == "submitted")
	var receipt: Dictionary = {
		"request_id": request_id,
		"actor": actor_s,
		"kind": kind,
		"tick": tick,
		"ok": ok,
		"status": status,
		"code": hcode,
		"message": hmsg,
		"effect": heffect if ok else "",
		"before": (hbefore if typeof(hbefore) == TYPE_DICTIONARY else {}) if ok else {},
		"after": (hafter if typeof(hafter) == TYPE_DICTIONARY else {}) if ok else {},
		"result": (hresult if typeof(hresult) == TYPE_DICTIONARY else {}) if ok else {},
		"idempotent_replay": false,
		"source": "gateway",
		"payload_digest": digest,
	}
	var recorded: Dictionary = _session.record_receipt(receipt)
	if ok:
		_idem[idkey] = {"kind": kind, "digest": digest, "receipt": recorded.duplicate(true)}
	return recorded


func _reject(tick: Dictionary, actor_s: String, request_id: String, kind: String, digest: String, code: String, message: String) -> Dictionary:
	var r: Dictionary = {
		"request_id": request_id,
		"actor": actor_s,
		"kind": kind,
		"tick": tick,
		"ok": false,
		"status": "rejected",
		"code": code,
		"message": message,
		"effect": "",
		"before": {},
		"after": {},
		"result": {},
		"idempotent_replay": false,
		"source": "gateway",
		"payload_digest": digest,
	}
	return _session.record_receipt(r)


## ---- 只读出口 ----

func read_model(sections: Array = []) -> Dictionary:
	return _session.read_model(sections)


func intent_catalog(actor) -> Array:
	if typeof(actor) != TYPE_STRING or not ACTORS.has(str(actor)):
		return []
	var out: Array = []
	var actor_s: String = str(actor)
	for kind in _specs.keys():
		var sp: Dictionary = _specs[kind]
		if (sp.get("actor", []) as Array).has(actor_s):
			out.append(sp.duplicate(true))
	return out


func allowed_kinds(actor) -> Array:
	if typeof(actor) != TYPE_STRING or not ACTORS.has(str(actor)):
		return []
	var out: Array = []
	var actor_s: String = str(actor)
	for kind in _specs.keys():
		if (_specs[kind].get("actor", []) as Array).has(actor_s):
			out.append(str(kind))
	return out


func intent_spec(kind) -> Dictionary:
	var sp: Dictionary = _specs.get(str(kind), {})
	return sp.duplicate(true) if not sp.is_empty() else {}


func receipts_view() -> Array:
	return _session.receipts_view()


## ---- 校验辅助 ----

static func _as_str(v) -> String:
	if typeof(v) == TYPE_STRING:
		return v
	return str(v)


static func _exact_keys(d: Dictionary, keys: Array) -> bool:
	if d.size() != keys.size():
		return false
	for k in keys:
		if not d.has(k):
			return false
	return true


static func _valid_request_id(s: String) -> bool:
	if s.length() == 0 or s.length() > 64:
		return false
	for i in range(s.length()):
		var c: int = s.unicode_at(i)
		var alpha: bool = (c >= 65 and c <= 90) or (c >= 97 and c <= 122)
		var digit: bool = (c >= 48 and c <= 57)
		var punct: bool = (c == 46) or (c == 95) or (c == 58) or (c == 45)  # . _ : -
		if not (alpha or digit or punct):
			return false
	return true


## payload_schema 子集校验：type/required/properties/additionalProperties/enum/minimum/maximum/minLength/maxLength。
## 未知字段默认拒绝（additionalProperties 缺省 false）。返回 "" 表示通过。
static func _validate_schema(value: Variant, schema: Dictionary) -> String:
	if not schema.has("type"):
		return ""
	var t: String = str(schema["type"])
	var vt: int = typeof(value)
	var ok: bool = true
	match t:
		"object": ok = (vt == TYPE_DICTIONARY)
		"string": ok = (vt == TYPE_STRING)
		"integer": ok = (vt == TYPE_INT)
		"number": ok = (vt == TYPE_INT or vt == TYPE_FLOAT)
		"array": ok = (vt == TYPE_ARRAY)
		"boolean": ok = (vt == TYPE_BOOL)
		"null": ok = (vt == TYPE_NIL)
		_: ok = false
	if not ok:
		return "type 应为 " + t
	if schema.has("enum"):
		var found: bool = false
		for e in schema["enum"]:
			if _eq(e, value):
				found = true
				break
		if not found:
			return "值不在 enum 中"
	if t == "object":
		var d: Dictionary = value
		if schema.has("required"):
			for k in schema["required"]:
				if not d.has(str(k)):
					return "缺少必填字段: " + str(k)
		var props: Dictionary = schema.get("properties", {})
		var allow_extra: bool = bool(schema.get("additionalProperties", false))
		for k in d.keys():
			if props.has(str(k)):
				var sub: Variant = props[str(k)]
				if typeof(sub) == TYPE_DICTIONARY:
					var e2: String = _validate_schema(d[str(k)], sub)
					if e2 != "":
						return str(k) + ": " + e2
			elif not allow_extra:
				return "未知字段: " + str(k)
	elif t == "string":
		if schema.has("minLength") and (value as String).length() < int(schema["minLength"]):
			return "字符串长度小于 minLength"
		if schema.has("maxLength") and (value as String).length() > int(schema["maxLength"]):
			return "字符串长度大于 maxLength"
	elif t == "array":
		if schema.has("minLength") and (value as Array).size() < int(schema["minLength"]):
			return "数组长度小于 minLength"
		if schema.has("maxLength") and (value as Array).size() > int(schema["maxLength"]):
			return "数组长度大于 maxLength"
	elif t == "integer" or t == "number":
		var n: float = float(value)
		if schema.has("minimum") and n < float(schema["minimum"]):
			return "值小于 minimum"
		if schema.has("maximum") and n > float(schema["maximum"]):
			return "值大于 maximum"
	return ""


static func _eq(a, b) -> bool:
	if typeof(a) == TYPE_INT or typeof(a) == TYPE_FLOAT:
		if typeof(b) == TYPE_INT or typeof(b) == TYPE_FLOAT:
			return float(a) == float(b)
	return a == b
