extends RefCounted
## S07 天意 UI 控制器：天意页面对 Gateway 的唯一提交入口（独立于 game_shell.gd，shell 源码不含任何提交调用）。
##
## 全部写入只走 N1IntentGateway.submit("ui_destiny", {request_id, kind, payload})：
##  - actor 固定 "ui_destiny"（天意 catalog 仅允许该 actor）；
##  - request_id 由控制器按「会话 seed + kind + 已记录回执计数」确定性生成，不使用随机数/墙钟；
##    重复点击同一动作时同一 request_id 被网关幂等拦截，不会二次写入；规则记录的是网关实际生成的 request_id。
##  - 控制器不做任何业务校验的替代：payload 原样交给网关（schema）与天意模块 handler（语义校验），
##    返回网关回执（含 status/code/message/receipt_id），由页面展示。

const ACTOR := "ui_destiny"

var _session = null
var _gateway = null
var _seed: int = 0


static func create(p_session):
	var c = new()
	c._bind(p_session)
	return c


func _bind(p_session) -> void:
	_session = p_session
	_gateway = null
	_seed = 0
	if _session != null and typeof(_session) == TYPE_OBJECT:
		if _session.has_method("read_model"):
			var rm: Variant = _session.call("read_model", ["meta"])
			if typeof(rm) == TYPE_DICTIONARY:
				var meta_v: Variant = (rm as Dictionary).get("meta", {})
				if typeof(meta_v) == TYPE_DICTIONARY:
					_seed = int((meta_v as Dictionary).get("seed", 0))
		var gwr: Dictionary = N1IntentGateway.create(_session)
		if bool(gwr.get("ok", false)):
			_gateway = gwr.get("gateway", null)


func is_ready() -> bool:
	return _session != null and _gateway != null


func gateway():
	return _gateway


func actor() -> String:
	return ACTOR


func _count_kind(kind: String) -> int:
	var n: int = 0
	if _session != null:
		var receipts: Array = _session.receipts_view()
		for r in receipts:
			if typeof(r) == TYPE_DICTIONARY and str((r as Dictionary).get("actor", "")) == ACTOR and str((r as Dictionary).get("kind", "")) == kind:
				n += 1
	return n


func next_request_id(kind: String) -> String:
	var short_kind := kind.trim_prefix("destiny_")
	return "dst:%d:%s:%d" % [_seed, short_kind, _count_kind(kind) + 1]


func _submit(kind: String, payload: Dictionary) -> Dictionary:
	if _gateway == null:
		return {"status": "rejected", "ok": false, "code": "NO_GATEWAY", "message": "天意控制器尚未绑定会话", "receipt_id": "", "kind": kind}
	var req_id := next_request_id(kind)
	var receipt: Variant = _gateway.call("submit", ACTOR, {"request_id": req_id, "kind": kind, "payload": payload})
	if typeof(receipt) != TYPE_DICTIONARY:
		return {"status": "rejected", "ok": false, "code": "BAD_RECEIPT", "message": "网关未返回回执", "receipt_id": "", "kind": kind, "request_id": req_id}
	return receipt


## 年度占卜：四方向档位各 1..5（凶=1 … 大吉=5），总点数 ≤15。
func divine(year: int, military: int, diplomacy: int, economy: int, education: int) -> Dictionary:
	return _submit("destiny_divine", {"year": year, "military": military, "diplomacy": diplomacy, "economy": economy, "education": education})


## 托梦密谈：天意对国君说一段（≤200 字）；规则状态机负责国君开场与国君回应。
func dream_send(text: String) -> Dictionary:
	return _submit("destiny_dream_send", {"text": text})


## 封存最后一条天意密谈：text 必须等于当前最后一条天意密谈文本。
func dream_seal(year: int, text: String) -> Dictionary:
	return _submit("destiny_dream_seal", {"year": year, "text": text})


## 批注：target_kind ∈ {quarter_minutes, receipt, divine_forecast}；mood ∈ {-1,0,1}；comment ≤140 字。
func annotation_set(target_kind: String, target_id: String, mood: int, comment: String) -> Dictionary:
	return _submit("destiny_annotation_set", {"target_kind": target_kind, "target_id": target_id, "mood": mood, "comment": comment})
