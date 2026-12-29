extends SceneTree
## S06 AI 国君真实 LM Studio 端到端验证（不是 mock）。
## 用法：
##   & $godot --headless --path <N1_灰盒> --script res://tests/run_n1_ai_live_lmstudio.gd
## 可选环境变量：N1_LLM_BASE_URL（默认 http://127.0.0.1:1234/v1）、N1_LLM_MODEL（默认 qwen3vl-4b-instruct）。
## 做什么：用全量 M2 装配（W4-min + 税/预算/官员/天意/AI 模块）真实调用本机 LM Studio，
## 跑 2026 年春季（-770 年 1 月）一个决策季，断言真实模型路径（非离线兜底）完成、回执与投影一致。
## 只读/只观测模型输出，不改任何规则常量；端点与模型名走环境变量，不写死在 AI 模块里。

const Factory = preload("res://godot/scripts/readmodel/n1_session_factory.gd")
const N1AIBrain = preload("res://godot/scripts/ai/n1_ai_brain.gd")
const N1LLMProtocol = preload("res://godot/scripts/ai/n1_llm_protocol.gd")

var _pass := 0
var _fail := 0


## 只用于观测：记录每轮 LLM 请求的响应（工具名/参数/耗时/错误），不改变 brain 行为。
class TraceProto extends RefCounted:
	var inner
	var rounds: Array = []

	func _init(p): inner = p

	func request(messages: Array, tools: Array = []) -> Dictionary:
		var t0 := Time.get_ticks_msec()
		var resp: Dictionary = inner.request(messages, tools)
		var elapsed := Time.get_ticks_msec() - t0
		var rec := {"ms": elapsed, "ok": bool(resp.get("ok", false)), "code": str(resp.get("code", "")), "calls": []}
		var result = resp.get("result", {})
		if result is Dictionary:
			var choices = result.get("choices", [])
			if choices is Array and choices.size() > 0 and choices[0] is Dictionary:
				var msg: Dictionary = choices[0].get("message", {})
				rec["finish_reason"] = str(choices[0].get("finish_reason", ""))
				var content := str(msg.get("content", ""))
				if content != "":
					rec["content"] = content.substr(0, 160)
				var tcs = msg.get("tool_calls", [])
				if tcs is Array:
					for tc in tcs:
						if tc is Dictionary:
							var fn: Dictionary = tc.get("function", {})
							var args := str(fn.get("arguments", ""))
							rec["calls"].append("%s(%s)" % [str(fn.get("name", "")), args.substr(0, 180)])
		rec["prompt_chars"] = str(messages).length()
		rounds.append(rec)
		return resp


func _check(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("[PASS] %s" % label)
	else:
		_fail += 1
		print("[FAIL] %s%s" % [label, ("  —  " + detail) if detail != "" else ""])


func _init() -> void:
	var t0 := Time.get_ticks_msec()
	var base_url := "http://127.0.0.1:1234/v1"
	if OS.get_environment("N1_LLM_BASE_URL") != "":
		base_url = OS.get_environment("N1_LLM_BASE_URL")
	var model := "qwen3vl-4b-instruct"
	if OS.get_environment("N1_LLM_MODEL") != "":
		model = OS.get_environment("N1_LLM_MODEL")
	print("== N1 AI 真实 LM Studio 端到端（base_url=%s model=%s） ==" % [base_url, model])

	var fx: Dictionary = Factory.load_fixtures()
	_check(bool(fx.get("ok", false)), "L0 真实夹具加载 ok", str(fx.get("error", "")))
	var full: Dictionary = Factory.build_wired_m2_full_default(42, "QIN")
	_check(bool(full.get("ok", false)) and full.get("session") != null and full.get("gateway") != null, "L1 全量 M2 装配 ok（含 ai/destiny/officials/budget）", str(full.get("code", "")) + " " + str(full.get("message", "")))
	if not bool(full.get("ok", false)):
		_finish(t0)
		return
	var session = full["session"]
	var gateway = full["gateway"]
	var ai_mod = full.get("ai_module")

	var proto := N1LLMProtocol.new()
	proto.configure({"base_url": base_url, "model": model, "timeout_sec": 12.0})
	var hc: Dictionary = proto.health_check()
	print("  protocol.health_check=%s" % str(hc.get("code", "")))
	_check(bool(hc.get("ok", false)), "L2 LM Studio 服务可达（/health）", str(hc.get("code", "")) + " " + str(hc.get("message", "")))

	var rm_before: Dictionary = session.read_model(["finance", "officials", "headline"])
	var pol_before: Dictionary = rm_before.get("finance", {}).get("fiscal", {}).get("policy", {})
	var cash_before: int = int(rm_before.get("headline", {}).get("treasury_cash_qian", -1))
	print("  before: poll=%s household=%s treasury_cash=%d" % [str(pol_before.get("poll_per_adult_qian", "?")), str(pol_before.get("household_qian", "?")), cash_before])

	var trace := TraceProto.new(proto)
	var brain := N1AIBrain.new(trace, model)
	var t1 := Time.get_ticks_msec()
	var minutes: Dictionary = brain.run_quarter(session, gateway, ai_mod, -770, 1)
	var elapsed := Time.get_ticks_msec() - t1
	print("  run_quarter elapsed_ms=%d" % elapsed)
	print("  ---- LLM rounds (%d) ----" % trace.rounds.size())
	for i in range(trace.rounds.size()):
		var rec: Dictionary = trace.rounds[i]
		print("  R%d ms=%s ok=%s code=%s finish=%s prompt_chars=%s" % [i + 1, str(rec.get("ms", "")), str(rec.get("ok", "")), str(rec.get("code", "")), str(rec.get("finish_reason", "")), str(rec.get("prompt_chars", ""))])
		if rec.has("content"):
			print("     content: %s" % str(rec.get("content", "")))
		for c in rec.get("calls", []):
			print("     call: %s" % str(c))
	print("  ---- end rounds ----")
	print("  source=%s fallback_reason=%s fallback_detail=%s" % [str(minutes.get("source", "")), str(minutes.get("fallback_reason", "")), str(minutes.get("fallback_detail", ""))])
	print("  llm_calls=%s tool_rounds=%s receipt_refs=%s" % [str(minutes.get("llm_calls", "")), str(minutes.get("tool_rounds", "")), str(minutes.get("receipt_refs", []))])
	print("  goals=%s" % str(minutes.get("goals", "")))
	print("  judgment=%s" % str(minutes.get("judgment", "")))
	print("  mood=%s" % str(minutes.get("mood", "")))
	print("  next_plan=%s" % str(minutes.get("next_plan", "")))
	var rej: Array = minutes.get("rejections", [])
	print("  rejections_count=%d" % int(rej.size()))
	for r in rej:
		if r is Dictionary:
			print("    rejection: kind=%s code=%s reason=%s detail=%s" % [str((r as Dictionary).get("kind", "")), str((r as Dictionary).get("code", "")), str((r as Dictionary).get("reason", "")), str((r as Dictionary).get("detail", ""))])

	_check(str(minutes.get("source", "")) == "llm:" + model, "L3 真实模型完成本季（source == llm:<model>，未走离线兜底）", "source=%s fallback=%s/%s" % [str(minutes.get("source", "")), str(minutes.get("fallback_reason", "")), str(minutes.get("fallback_detail", ""))])
	_check(int(minutes.get("llm_calls", 0)) >= 1, "L4 至少发生 1 次真实 LLM 调用", str(minutes.get("llm_calls", 0)))
	_check(int(minutes.get("tool_rounds", 0)) >= 1, "L5 至少执行 1 个工具回合", str(minutes.get("tool_rounds", 0)))
	var refs: Array = minutes.get("receipt_refs", [])
	_check(refs.size() >= 1, "L6 真实决策产生了网关回执（receipt_refs 非空）", str(refs))
	var rm_after: Dictionary = session.read_model(["finance", "granary", "headline", "ai"])
	var ai_rm: Dictionary = rm_after.get("ai", {})
	_check(str(ai_rm.get("model_source", "")) == "lmstudio", "L7 ai.model_source == lmstudio", str(ai_rm.get("model_source", "")))
	_check(str(rm_after.get("headline", {}).get("ai_model_source", "")) == "lmstudio", "L8 headline.ai_model_source == lmstudio", str(rm_after.get("headline", {}).get("ai_model_source", "")))
	var mins_arr: Array = ai_rm.get("public_minutes", [])
	_check(mins_arr.size() >= 1, "L9 季度纪要写入 ai 投影", "len=%d" % mins_arr.size())
	_check(int(ai_rm.get("fallback_this_year", -1)) == 0, "L10 本次决策未发生兜底（fallback_this_year == 0）", str(ai_rm.get("fallback_this_year", -1)))
	if mins_arr.size() >= 1 and mins_arr[mins_arr.size() - 1] is Dictionary:
		var last: Dictionary = mins_arr[mins_arr.size() - 1]
		_check(str(last.get("source", "")) == "llm:" + model, "L11 最后一条纪要 source 与模型一致", str(last.get("source", "")))

	# 输出改动摘要：真实回执种类、是否改变了税政/预算/官员/国库
	var kinds: Array = []
	for rc in session.receipts_view():
		if rc is Dictionary and str((rc as Dictionary).get("actor", "")) == "ai":
			kinds.append(str((rc as Dictionary).get("kind", "")))
	print("  ai receipts kinds=%s" % str(kinds))
	var pol_after: Dictionary = rm_after.get("finance", {}).get("fiscal", {}).get("policy", {})
	print("  after: poll=%s household=%s treasury_cash=%d" % [str(pol_after.get("poll_per_adult_qian", "?")), str(pol_after.get("household_qian", "?")), int(rm_after.get("headline", {}).get("treasury_cash_qian", -1))])
	_finish(t0)


func _finish(t0: int) -> void:
	var elapsed := Time.get_ticks_msec() - t0
	print("\nN1-AI-LIVE-LMSTUDIO RESULT passed=%d failed=%d total=%d elapsed_ms=%d" % [_pass, _fail, _pass + _fail, elapsed])
	quit(0 if _fail == 0 else 1)
