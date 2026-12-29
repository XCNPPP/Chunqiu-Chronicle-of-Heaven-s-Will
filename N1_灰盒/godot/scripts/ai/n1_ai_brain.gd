class_name N1AIBrain
extends RefCounted
## S06 AI 国君决策引擎：观察国势 → 调 LLM（同步）→ 执行 4 类工具 → 落季度纪要。
## 预算：每季最多 4 次 LLM 调用或 6 个工具回合（先到者，硬上限常量）。
## 兜底：任何失败（TIMEOUT/STEP_LIMIT/BAD_OUTPUT/UNKNOWN_TOOL/GATEWAY_REJECTED/NETWORK_ERROR）
## 复用 S04 离线脑 OfflineBrain.build_requests 继续产意图（actor "offline"）。
## 工具冻结为 4 个：observe_state / submit_intent / query_receipts / end_period；无任意文件/网络/改数工具。

const OfflineBrain = preload("res://godot/scripts/ai/n1_offline_brain.gd")
const Prompt = preload("res://godot/scripts/ai/n1_ai_prompt.gd")

const ACTOR := "ai"
const MAX_LLM_CALLS := 4
const MAX_TOOL_ROUNDS := 6
const MAX_RETRY := 1
const MAX_PACKAGE := 4
const MAX_REASON := 200
const MAX_QUARTER_TOTAL_SEC := 20.0
const READ_SECTIONS: Array = ["meta", "clock", "headline", "granary", "finance", "destiny"]

const R_TIMEOUT := "TIMEOUT"
const R_STEP_LIMIT := "STEP_LIMIT"
const R_BAD_OUTPUT := "BAD_OUTPUT"
const R_UNKNOWN_TOOL := "UNKNOWN_TOOL"
const R_GATEWAY_REJECTED := "GATEWAY_REJECTED"
const R_NETWORK := "NETWORK_ERROR"

var protocol  # N1LLMProtocol（可为 null = 纯离线模式）
var model: String = ""


func _init(p_protocol, p_model: String = "") -> void:
	protocol = p_protocol
	model = p_model


## 运行一季决策。返回 minutes 字典（含 source/fallback_reason/fallback_detail/receipt_refs/rejections 等）。
## 若 ai_session 非空，顺带 record_quarter 写入投影。
func run_quarter(session, gateway, ai_session, year: int, month: int) -> Dictionary:
	var minutes := _new_minutes(year, month)
	if session == null or gateway == null:
		minutes["source"] = "fallback:" + R_NETWORK
		minutes["fallback_reason"] = R_NETWORK
		minutes["fallback_detail"] = "session/gateway 缺失"
		if ai_session != null:
			ai_session.record_quarter(minutes, [], [])
		return minutes
	var rm: Dictionary = session.read_model(READ_SECTIONS)
	# 纯离线模式（protocol 为 null）：直接复用 S04 离线脑，source="offline_brain"
	if protocol == null:
		var fb: Dictionary = _run_offline_fallback(gateway, rm, [], [])
		var m_off: Dictionary = _finalize(minutes, "offline_brain", "", "", fb["receipts"], fb["rejections"], {}, 0, 0, session, month)
		if ai_session != null:
			ai_session.record_quarter(m_off, fb["receipts"], fb["rejections"])
		return m_off

	var seed: int = int(rm.get("meta", {}).get("seed", 0))
	var allowed_kinds: Array = _as_str_array(gateway.allowed_kinds(ACTOR))
	var season: String = Prompt.season_of(month)
	var system_prompt: String = Prompt.build_system_prompt(season, allowed_kinds)
	var tools: Array = Prompt.build_tools(allowed_kinds)
	var state_text: String = Prompt.build_state_text(rm)

	var llm_calls: int = 0
	var tool_rounds: int = 0
	var receipts: Array = []
	var rejections: Array = []
	var fallback_reason: String = ""
	var fallback_detail: String = ""
	var quarter_deadline: int = Time.get_ticks_msec() + int(MAX_QUARTER_TOTAL_SEC * 1000.0)
	var submit_counter: int = 0
	var ended: bool = false
	var end_fields: Dictionary = {}

	while not ended and fallback_reason == "":
		if llm_calls >= MAX_LLM_CALLS or tool_rounds >= MAX_TOOL_ROUNDS:
			fallback_reason = R_STEP_LIMIT
			break
		if Time.get_ticks_msec() > quarter_deadline:
			fallback_reason = R_TIMEOUT
			fallback_detail = "季内总时长超过 %.0fs" % MAX_QUARTER_TOTAL_SEC
			break
		var user_msg: String = Prompt.build_user_prompt(season, year, month, state_text, receipts, rejections)
		var messages: Array = [
			{"role": "system", "content": system_prompt},
			{"role": "user", "content": user_msg},
		]
		var resp: Dictionary = protocol.request(messages, tools)
		llm_calls += 1
		if not bool(resp.get("ok", false)):
			var code: String = str(resp.get("code", ""))
			fallback_reason = _map_error(code)
			fallback_detail = code if code != "" else str(resp.get("message", ""))
			break
		var calls: Array = _extract_tool_calls(resp.get("result", {}))
		if calls.is_empty():
			fallback_reason = R_BAD_OUTPUT
			fallback_detail = "响应无合法 tool_calls"
			break
		for call in calls:
			if fallback_reason != "":
				break
			if tool_rounds >= MAX_TOOL_ROUNDS:
				fallback_reason = R_STEP_LIMIT
				break
			if Time.get_ticks_msec() > quarter_deadline:
				fallback_reason = R_TIMEOUT
				fallback_detail = "季内总时长超过 %.0fs" % MAX_QUARTER_TOTAL_SEC
				break
			tool_rounds += 1
			var name: String = str(call.get("name", ""))
			var args: Dictionary = call.get("args", {}) if call.get("args") is Dictionary else {}
			if name == Prompt.TOOL_OBSERVE or name == Prompt.TOOL_QUERY:
				continue
			elif name == Prompt.TOOL_SUBMIT:
				var rr: Dictionary = _exec_submit(gateway, seed, year, month, args, submit_counter, allowed_kinds)
				submit_counter = int(rr.get("counter", submit_counter))
				for r in rr.get("receipts", []):
					receipts.append(r)
				for r in rr.get("rejections", []):
					rejections.append(r)
				if int(rr.get("gateway_rejects", 0)) > 0:
					fallback_reason = R_GATEWAY_REJECTED
					fallback_detail = "Gateway 拒绝且重试后仍失败"
			elif name == Prompt.TOOL_END:
				end_fields = args
				ended = true
			else:
				rejections.append({"tool": name, "reason": "unknown_tool"})
				fallback_reason = R_UNKNOWN_TOOL
				fallback_detail = "未知工具 " + name

	if fallback_reason != "" and not ended:
		var fb: Dictionary = _run_offline_fallback(gateway, rm, receipts, rejections)
		receipts = fb["receipts"]
		rejections = fb["rejections"]

	var source: String = _source_label(ended, fallback_reason)
	var m: Dictionary = _finalize(minutes, source, fallback_reason, fallback_detail, receipts, rejections, end_fields, llm_calls, tool_rounds, session, month)
	if ai_session != null:
		ai_session.record_quarter(m, receipts, rejections)
	return m


func _as_str_array(v) -> Array:
	var out: Array = []
	if v is Array:
		for x in v:
			out.append(str(x))
	return out


func _source_label(ended: bool, fallback_reason: String) -> String:
	if ended and fallback_reason == "":
		return "llm:" + model
	if fallback_reason == "":
		return "llm:" + model
	return "fallback:" + fallback_reason


func _map_error(code: String) -> String:
	if code == "TIMEOUT":
		return R_TIMEOUT
	if code == "BAD_RESPONSE":
		return R_BAD_OUTPUT
	return R_NETWORK


## 从 OpenAI 兼容响应提取 tool_calls：[{name,args}]；坏 JSON/无调用 → []。
func _extract_tool_calls(resp: Dictionary) -> Array:
	var out: Array = []
	var choices: Variant = resp.get("choices", [])
	if not (choices is Array):
		return []
	for choice in choices:
		if not (choice is Dictionary):
			continue
		var msg: Dictionary = choice.get("message", {}) if choice.get("message") is Dictionary else {}
		var tcs: Variant = msg.get("tool_calls", [])
		if tcs is Array:
			for tc in tcs:
				if not (tc is Dictionary):
					continue
				var fn: Dictionary = tc.get("function", {}) if tc.get("function") is Dictionary else {}
				var name: String = str(fn.get("name", ""))
				if name == "":
					continue
				var args_raw: String = str(fn.get("arguments", "{}"))
				var args_v: Variant = JSON.parse_string(args_raw)
				var args: Dictionary = _intify(args_v) if args_v is Dictionary else {}
				out.append({"name": name, "args": args})
	return out


## Godot 的 JSON.parse_string 把所有数字解析为 float（2 → 2.0），
## 会触发各 intent 的 integer 类型校验失败。这里把整数型 float 归一为 int（递归）。
func _intify(v):
	if v is float and fmod(v, 1.0) == 0.0:
		return int(v)
	if v is Dictionary:
		var out := {}
		for k in v:
			out[k] = _intify(v[k])
		return out
	if v is Array:
		var arr: Array = []
		for x in v:
			arr.append(_intify(x))
		return arr
	return v


func _run_offline_fallback(gateway, rm: Dictionary, receipts: Array, rejections: Array) -> Dictionary:
	var out := {"receipts": receipts.duplicate(), "rejections": rejections.duplicate()}
	var requests: Array = OfflineBrain.build_requests(rm, 0)
	for req in requests:
		if req is Dictionary:
			var receipt: Variant = gateway.submit(OfflineBrain.ACTOR, req)
			if receipt is Dictionary:
				out["receipts"].append(receipt)
	return out


## 执行 submit_intent：支持单条（kind+payload）或意图包（package，≤4 条）。
## 每条经 gateway 以 actor "ai" 提交；Gateway 拒绝后最多重试 1 次（换 request_id），再失败计入 gateway_rejects。
## 返回 {counter, receipts, rejections, gateway_rejects}。
func _exec_submit(gateway, seed: int, year: int, month: int, args: Dictionary, counter: int, allowed_kinds: Array) -> Dictionary:
	var out := {"counter": counter, "receipts": [], "rejections": [], "gateway_rejects": 0}
	var items: Array = []
	if args.has("package") and args["package"] is Array:
		for p in args["package"]:
			if p is Dictionary:
				items.append(p)
	else:
		items.append(args)
	if items.size() > MAX_PACKAGE:
		out["rejections"].append({"kind": "package", "reason": "package_too_large", "detail": "%d > %d" % [items.size(), MAX_PACKAGE]})
		return out
	for item in items:
		var d: Dictionary = item
		var kind: String = str(d.get("kind", ""))
		if kind == "" or not allowed_kinds.has(kind):
			out["rejections"].append({"kind": kind, "reason": "illegal_kind"})
			continue
		var payload_v: Variant = d.get("payload", {})
		var payload: Dictionary = payload_v if payload_v is Dictionary else {}
		if payload.is_empty():
			out["rejections"].append({"kind": kind, "reason": "missing_payload"})
			continue
		var reason: String = str(d.get("reason", ""))
		if reason.length() > MAX_REASON:
			reason = reason.substr(0, MAX_REASON)
		var attempt := 0
		var got_ok := false
		var last_receipt: Dictionary = {}
		while attempt <= MAX_RETRY and not got_ok:
			var rid: String = _rid(seed, year, month, kind, counter)
			counter += 1
			var receipt: Variant = gateway.submit(ACTOR, {"request_id": rid, "kind": kind, "payload": payload})
			attempt += 1
			if receipt is Dictionary and bool(receipt.get("ok", false)):
				got_ok = true
				out["receipts"].append(receipt)
			else:
				last_receipt = receipt if receipt is Dictionary else {"kind": kind, "reason": "submit_failed"}
		if not got_ok:
			out["rejections"].append(last_receipt)
			out["gateway_rejects"] += 1
	out["counter"] = counter
	return out


func _rid(seed: int, year: int, month: int, kind: String, n: int) -> String:
	return "llm:%d:%d:m%d_%s_%d" % [seed, year, month, kind, n]


func _new_minutes(year: int, month: int) -> Dictionary:
	return {
		"year": year,
		"month": month,
		"season": Prompt.season_of(month),
		"source": "",
		"goals": "",
		"judgment": "",
		"tradeoffs": "",
		"expectations": "",
		"actuals": "",
		"mood": "",
		"next_plan": "",
		"receipt_refs": [],
		"rejections": [],
		"fallback_reason": "",
		"fallback_detail": "",
		"llm_calls": 0,
		"tool_rounds": 0,
	}


func _finalize(minutes: Dictionary, source: String, fallback_reason: String, fallback_detail: String, receipts: Array, rejections: Array, end_fields: Dictionary, llm_calls: int, tool_rounds: int, session, month: int) -> Dictionary:
	minutes["source"] = source
	minutes["fallback_reason"] = fallback_reason
	minutes["fallback_detail"] = fallback_detail
	minutes["llm_calls"] = llm_calls
	minutes["tool_rounds"] = tool_rounds
	minutes["receipt_refs"] = []
	for r in receipts:
		if r is Dictionary:
			var rid := str(r.get("receipt_id", ""))
			if rid != "":
				minutes["receipt_refs"].append(rid)
	minutes["rejections"] = rejections
	minutes["goals"] = str(end_fields.get("goals", "量入为出，稳定国计民生"))
	minutes["judgment"] = str(end_fields.get("judgment", "以当前国势为准，按规则决策"))
	minutes["tradeoffs"] = str(end_fields.get("tradeoffs", "在增收与民困之间权衡"))
	minutes["mood"] = str(end_fields.get("mood", "审慎"))
	minutes["next_plan"] = str(end_fields.get("next_plan", "继续观察下季国势"))
	minutes["expectations"] = str(end_fields.get("expectations", "（年末核算）"))
	minutes["actuals"] = _actuals(session, month)
	return minutes


## 预期/实际只在年末真算：仅冬季（10 月，本年度最后一个决策季）从真实 read_model 取数，不伪造。
func _actuals(session, month: int) -> String:
	if month != 10:
		return "（年末核算）"
	var rm: Dictionary = session.read_model(["headline", "granary"])
	var hl: Dictionary = rm.get("headline", {}) if rm.get("headline") is Dictionary else {}
	var gran: Dictionary = rm.get("granary", {}) if rm.get("granary") is Dictionary else {}
	return "国库现金 %s ｜ 民间现金 %s ｜ 国库粮 %s ｜ 粮仓 %s" % [
		str(hl.get("treasury_cash_qian", "?")),
		str(hl.get("private_cash_qian_total", "?")),
		str(hl.get("treasury_grain_total", "?")),
		str(gran.get("total_stock", "?")),
	]
