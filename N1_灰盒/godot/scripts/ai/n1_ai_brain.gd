class_name N1AIBrain
extends RefCounted
## S06 AI 国君决策引擎：观察国势 → 调 LLM（同步）→ 执行 4 类工具 → 落季度纪要。
## 多轮回灌（2026-12-30 返修）：同一季内 messages 跨轮保留——每轮 assistant 的 tool_calls 与
## 之后每个工具返回的 tool 消息都追加进对话；observe_state / query_receipts / submit_intent
## 都产生真实 tool 结果回给模型，避免真实模型看到逐字相同的提示而重复同一调用。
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
const READ_SECTIONS: Array = ["meta", "clock", "headline", "granary", "finance", "officials", "destiny"]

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
	var intent_specs: Array = []
	if gateway.has_method("intent_catalog"):
		var cat: Variant = gateway.intent_catalog(ACTOR)
		if cat is Array:
			intent_specs = cat
	var season: String = Prompt.season_of(month)
	var system_prompt: String = Prompt.build_system_prompt(season, allowed_kinds, intent_specs)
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
	var messages: Array = [
		{"role": "system", "content": system_prompt},
		{"role": "user", "content": Prompt.build_user_prompt(season, year, month, state_text, [], [])},
	]

	while not ended and fallback_reason == "":
		if llm_calls >= MAX_LLM_CALLS or tool_rounds >= MAX_TOOL_ROUNDS:
			fallback_reason = R_STEP_LIMIT
			break
		if Time.get_ticks_msec() > quarter_deadline:
			fallback_reason = R_TIMEOUT
			fallback_detail = "季内总时长超过 %.0fs" % MAX_QUARTER_TOTAL_SEC
			break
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
		# 把本轮 assistant 的 tool_calls 原样回灌，下一轮模型能看到自己发过哪些调用。
		messages.append(_assistant_message(calls, _assistant_content(resp.get("result", {}))))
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
			var tool_content: String = ""
			if name == Prompt.TOOL_OBSERVE:
				var rm_now: Dictionary = session.read_model(READ_SECTIONS)
				tool_content = JSON.stringify({"ok": true, "tool": Prompt.TOOL_OBSERVE, "note": "当前最新国势（重新读取，含刚提交的变更）", "state": Prompt.build_state_text(rm_now)})
			elif name == Prompt.TOOL_QUERY:
				tool_content = _query_receipts_result(args, receipts, rejections)
			elif name == Prompt.TOOL_SUBMIT:
				var rr: Dictionary = _exec_submit(gateway, seed, year, month, args, submit_counter, allowed_kinds)
				submit_counter = int(rr.get("counter", submit_counter))
				for r in rr.get("receipts", []):
					receipts.append(r)
				for r in rr.get("rejections", []):
					rejections.append(r)
				tool_content = JSON.stringify({"ok": int(rr.get("gateway_rejects", 0)) == 0, "tool": Prompt.TOOL_SUBMIT, "results": rr.get("results", []), "note": "每项结果按提交顺序给出；被拒项可修正后重提，成功项勿重复提交"})
				if int(rr.get("gateway_rejects", 0)) > 0:
					fallback_reason = R_GATEWAY_REJECTED
					fallback_detail = "Gateway 拒绝且重试后仍失败"
			elif name == Prompt.TOOL_END:
				end_fields = args
				ended = true
				tool_content = JSON.stringify({"ok": true, "tool": Prompt.TOOL_END, "ended": true})
			else:
				rejections.append({"tool": name, "reason": "unknown_tool"})
				fallback_reason = R_UNKNOWN_TOOL
				fallback_detail = "未知工具 " + name
				tool_content = JSON.stringify({"ok": false, "tool": name, "error": "unknown_tool"})
			if tool_content != "":
				messages.append({"role": "tool", "tool_call_id": str(call.get("id", "")), "content": _with_budget_hint(tool_content, llm_calls)})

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
	var call_idx: int = 0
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
				if args_raw.strip_edges() == "":
					args_raw = "{}"
				var args_v: Variant = JSON.parse_string(args_raw)
				var args: Dictionary = _intify(args_v) if args_v is Dictionary else {}
				var tcid: String = str(tc.get("id", ""))
				if tcid == "":
					tcid = "call_%d" % call_idx
				call_idx += 1
				# arguments 同时保留原始 JSON 字符串，供回灌 assistant.tool_calls 时原样带回。
				out.append({"id": tcid, "name": name, "args": args, "arguments": args_raw})
	return out


## 取本轮 assistant 的 content 文本（可能为 null/空）；只作回灌占位，不驱动逻辑。
func _assistant_content(resp: Dictionary) -> String:
	var choices: Variant = resp.get("choices", [])
	if choices is Array and not choices.is_empty() and choices[0] is Dictionary:
		var msg: Variant = choices[0].get("message", {})
		if msg is Dictionary and msg.get("content") is String:
			return str(msg["content"])
	return ""


## 构造要回灌给模型的 assistant 消息：tool_calls 里的 id/name/arguments 与模型返回一一对应。
func _assistant_message(calls: Array, content: String) -> Dictionary:
	var tcs: Array = []
	for c in calls:
		if c is Dictionary:
			tcs.append({
				"id": str(c.get("id", "")),
				"type": "function",
				"function": {"name": str(c.get("name", "")), "arguments": str(c.get("arguments", "{}"))},
			})
	return {"role": "assistant", "content": content, "tool_calls": tcs}


## 回执的紧凑摘要（用于 tool 消息，避免把 before/after 大对象塞回上下文）。
func _brief_receipt(r: Dictionary) -> Dictionary:
	return {
		"receipt_id": str(r.get("receipt_id", "")),
		"request_id": str(r.get("request_id", "")),
		"kind": str(r.get("kind", "")),
		"ok": bool(r.get("ok", false)),
		"status": str(r.get("status", "")),
		"code": str(r.get("code", "")),
		"message": str(r.get("message", "")),
		"idempotent_replay": bool(r.get("idempotent_replay", false)),
	}


## 在工具结果 JSON 里附加本季剩余调用预算提示（_remaining_llm_calls / _next_must），
## 让真实模型知道自己离硬上限还有几轮；纯提示字段，不改变工具语义。
func _with_budget_hint(tool_content: String, llm_calls_used: int) -> String:
	var rem: int = MAX_LLM_CALLS - llm_calls_used
	var parsed: Variant = JSON.parse_string(tool_content)
	if parsed is Dictionary:
		(parsed as Dictionary)["_remaining_llm_calls"] = rem
		if rem <= 1:
			(parsed as Dictionary)["_next_must"] = "end_period"
			(parsed as Dictionary)["_next_must_reason"] = "已到最后一轮模型调用，若本轮不以 end_period 结束将触发 STEP_LIMIT 离线兜底"
		return JSON.stringify(parsed)
	return tool_content


## query_receipts 的 tool 结果：本季已提交回执列表（最近 limit 条）+ 拒绝摘要 + 总数。
func _query_receipts_result(args: Dictionary, receipts: Array, rejections: Array) -> String:
	var limit: int = clampi(int(args.get("limit", 10)), 1, 50)
	var briefs: Array = []
	var start_i: int = maxi(0, receipts.size() - limit)
	for i in range(start_i, receipts.size()):
		if receipts[i] is Dictionary:
			briefs.append(_brief_receipt(receipts[i]))
	var rej_brief: Array = []
	for r in rejections:
		if r is Dictionary:
			rej_brief.append({
				"kind": str(r.get("kind", "")),
				"code": str(r.get("code", "")),
				"reason": str(r.get("reason", "")),
				"tool": str(r.get("tool", "")),
			})
	return JSON.stringify({"ok": true, "tool": Prompt.TOOL_QUERY, "receipts": briefs, "rejections": rej_brief, "total_receipts": receipts.size()})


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
	var out := {"counter": counter, "receipts": [], "rejections": [], "gateway_rejects": 0, "results": []}
	var items: Array = []
	if args.has("package") and args["package"] is Array:
		for p in args["package"]:
			if p is Dictionary:
				items.append(p)
	else:
		items.append(args)
	if items.size() > MAX_PACKAGE:
		out["rejections"].append({"kind": "package", "reason": "package_too_large", "detail": "%d > %d" % [items.size(), MAX_PACKAGE]})
		out["results"].append({"ok": false, "kind": "package", "reason": "package_too_large", "detail": "%d > %d" % [items.size(), MAX_PACKAGE]})
		return out
	for item in items:
		var d: Dictionary = item
		var kind: String = str(d.get("kind", ""))
		if kind == "" or not allowed_kinds.has(kind):
			out["rejections"].append({"kind": kind, "reason": "illegal_kind"})
			out["results"].append({"ok": false, "kind": kind, "reason": "illegal_kind"})
			continue
		var payload_v: Variant = d.get("payload", {})
		var payload: Dictionary = payload_v if payload_v is Dictionary else {}
		if payload.is_empty():
			out["rejections"].append({"kind": kind, "reason": "missing_payload"})
			out["results"].append({"ok": false, "kind": kind, "reason": "missing_payload"})
			continue
		# 2026-12-30 返修：client_key 是幂等令牌（调用方职责，不参与治理决策）。
		# 小模型常常只填政策字段而漏掉 client_key；这里按「顶层 client_key → 确定性 request_id 同源键」补齐，
		# 不改变模型给出的任何治理参数；模型已提供则原样使用。
		var _ck_ok: bool = payload.has("client_key") and payload["client_key"] is String and str(payload["client_key"]).strip_edges() != ""
		if not _ck_ok:
			if d.get("client_key", "") is String and str(d.get("client_key", "")).strip_edges() != "":
				payload["client_key"] = str(d.get("client_key", ""))
			else:
				payload["client_key"] = _rid(seed, year, month, kind, counter)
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
			out["results"].append({"ok": false, "kind": kind, "receipt": _brief_receipt(last_receipt)})
		else:
			out["results"].append({"ok": true, "kind": kind, "receipt": _brief_receipt(out["receipts"][out["receipts"].size() - 1])})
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
