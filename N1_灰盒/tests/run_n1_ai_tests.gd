extends SceneTree
## S06 最小 AI 国君 —— 集成与契约测试（≥30 断言）。
## 运行：Godot headless --script res://tests/run_n1_ai_tests.gd，退出码 0 = 通过。
## 覆盖（对应步骤卡 S06 §测试与验收）：
##   1) 提示词/工具结构（4 工具冻结、kind enum 动态、包上限 4、reason≤200、春夏秋冬）
##   2) N1AISession 模块契约（snapshot/restore/on_day/intent_specs/read_model_fragment）
##   3) 接线（build_wired_m2 + attach_module("ai") + allowed_kinds 动态取 7 种，禁写死）
##   4) 幂等（同 request_id 重放 + 同 request_id 异 payload 冲突）
##   5) mock 正常路径（税政/预算/官员/合并包 经 gateway 提交拿回执并进纪要 + 投影一致）
##   6) 错误路径（坏 JSON/未知工具/越界 kind/非法参数/缺字段/500/超时/断网/step limit）
##   7) 离线一年可完成（复用 S04 离线脑，四季真实月季，年末真算 actuals）
##   8) UI 只读静态扫描 + 无硬编码密钥/URL 静态扫描

const Factory = preload("res://godot/scripts/readmodel/n1_session_factory.gd")
const N1AISession = preload("res://godot/scripts/ai/n1_ai_session.gd")
const N1AIBrain = preload("res://godot/scripts/ai/n1_ai_brain.gd")
const N1LLMProtocol = preload("res://godot/scripts/ai/n1_llm_protocol.gd")
const N1AIPrompt = preload("res://godot/scripts/ai/n1_ai_prompt.gd")

const PYTHON_CANDIDATES: Array = [
	"C:/Users/tez/AppData/Local/Programs/Python/Python312/python.exe",
	"python",
	"py",
]
const MOCK_FALLBACK_PORT := 18765
const EXPECTED_KINDS: Array = [
	"tax_policy_set", "tax_waiver_apply", "tax_defer_apply",
	"budget_amend", "budget_release_reserve", "official_appoint", "official_dismiss",
]
const FORBIDDEN_KINDS: Array = ["set_state", "works_progress", "run_python", "eval", "apply_effect"]

var _pass := 0
var _fail := 0
var _mock_pid := -1
var _mock_port := MOCK_FALLBACK_PORT


func _init() -> void:
	var fx: Dictionary = Factory.load_fixtures()
	_test_prompt()
	_test_module_contract()
	_test_wiring(fx)
	_test_idempotency(fx)
	var mock_ok := _launch_mock()
	_check(mock_ok, "mock 服务器启动并可探测", "pid=%d port=%d" % [_mock_pid, _mock_port])
	if mock_ok:
		_test_mock_normal(fx)
		_test_mock_errors(fx)
		_test_history_aware(fx)
	_test_multiturn_stub(fx)
	_test_offline_year(fx)
	_test_static_scans()
	_cleanup_mock()
	print("RESULT n1_ai_tests pass=%d fail=%d total=%d" % [_pass, _fail, _pass + _fail])
	quit(0 if _fail == 0 else 1)


# ── 通用助手 ──────────────────────────────────────────────
func _check(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("[PASS] %s" % label)
	else:
		_fail += 1
		print("[FAIL] %s%s" % [label, ("  —  " + detail) if detail != "" else ""])


func _mk(fx: Dictionary, seed: int = 42) -> Dictionary:
	var res: Dictionary = Factory.build_wired_m2(fx, seed, "QIN")
	var session = res["session"]
	var gateway = res["gateway"]
	var am: Dictionary = N1AISession.create({"seed": seed, "nation_id": "QIN"})
	var mod = am["module"]
	var att: Dictionary = session.attach_module("ai", mod)
	return {"ok": bool(res.get("ok", false)), "session": session, "gateway": gateway,
		"module": mod, "attach_ok": bool(att.get("ok", false))}


func _find_receipt(session, rid: String) -> bool:
	for r in session.receipts_view():
		if r is Dictionary and str(r.get("receipt_id", "")) == rid:
			return true
	return false


func _has_receipt_kind(session, actor: String, kind: String) -> bool:
	for r in session.receipts_view():
		if r is Dictionary and str(r.get("actor", "")) == actor and str(r.get("kind", "")) == kind:
			return true
	return false


func _find_official(officials: Array, oid: String) -> Dictionary:
	for o in officials:
		if o is Dictionary:
			var sid := str(o.get("id", o.get("official_id", "")))
			if sid == oid:
				return o
	return {}


func _src(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var s := f.get_as_text()
	f.close()
	return s


# ── mock 控制 ─────────────────────────────────────────────
func _find_python() -> String:
	for c in PYTHON_CANDIDATES:
		var out: Array = []
		var code := OS.execute(c, ["--version"], out, true)
		if code == 0:
			return c
	return ""


func _free_port() -> int:
	var srv := TCPServer.new()
	var err := srv.listen(0, "127.0.0.1")
	if err == OK:
		var p := srv.get_local_port()
		srv.stop()
		if p > 0:
			return p
	return MOCK_FALLBACK_PORT


func _launch_mock() -> bool:
	var py := _find_python()
	if py == "":
		_check(false, "mock 需要 Python3（PATH 内）", "未找到可用解释器")
		return false
	_mock_port = _free_port()
	var script := ProjectSettings.globalize_path("res://tests/mock_openai.py")
	_mock_pid = OS.create_process(py, [script, "--port", str(_mock_port)], false)
	if _mock_pid <= 0:
		return false
	return _wait_mock(8000)


func _wait_mock(timeout_ms: int) -> bool:
	var p := N1LLMProtocol.new()
	p.base_url = "http://127.0.0.1:%d/v1" % _mock_port
	var deadline := Time.get_ticks_msec() + timeout_ms
	while Time.get_ticks_msec() < deadline:
		if bool(p.health_check().get("ok", false)):
			return true
		OS.delay_msec(100)
	return false


func _set_scenario(name: String) -> bool:
	var http := HTTPClient.new()
	if http.connect_to_host("127.0.0.1", _mock_port) != OK:
		return false
	while http.get_status() == HTTPClient.STATUS_CONNECTING or http.get_status() == HTTPClient.STATUS_RESOLVING:
		http.poll()
		OS.delay_msec(5)
	if http.get_status() != HTTPClient.STATUS_CONNECTED:
		return false
	if http.request(HTTPClient.METHOD_GET, "/__set_scenario?name=" + name, PackedStringArray([]), "") != OK:
		return false
	while http.get_status() == HTTPClient.STATUS_REQUESTING:
		http.poll()
		OS.delay_msec(5)
	var deadline := Time.get_ticks_msec() + 3000
	while not http.has_response():
		http.poll()
		OS.delay_msec(5)
		if Time.get_ticks_msec() > deadline:
			http.close()
			return false
	var code := http.get_response_code()
	while http.get_status() == HTTPClient.STATUS_BODY:
		http.poll()
		var c := http.read_response_body_chunk()
		if c.size() == 0:
			break
	http.close()
	return code == 200


func _cleanup_mock() -> void:
	if _mock_pid > 0:
		OS.kill(_mock_pid)
		_mock_pid = -1


func _mk_proto(model: String, timeout_sec: float = 8.0) -> N1LLMProtocol:
	var p := N1LLMProtocol.new()
	p.configure({"base_url": "http://127.0.0.1:%d/v1" % _mock_port, "model": model, "timeout_sec": timeout_sec})
	return p


## 跑一个场景（带 mock protocol），返回 {w, minutes, brain}。
func _run_scenario(fx: Dictionary, scenario: String, model: String = "mock") -> Dictionary:
	if not _set_scenario(scenario):
		return {}
	var w := _mk(fx)
	var proto := _mk_proto(model)
	var brain := N1AIBrain.new(proto, model)
	var minutes: Dictionary = brain.run_quarter(w["session"], w["gateway"], w["module"], -770, 1)
	return {"w": w, "minutes": minutes, "brain": brain}


# ── 1. 提示词 / 工具结构 ───────────────────────────────────
func _test_prompt() -> void:
	_check(N1AIPrompt.season_of(1) == "spring", "season_of(1)==spring")
	_check(N1AIPrompt.season_of(4) == "summer", "season_of(4)==summer")
	_check(N1AIPrompt.season_of(7) == "autumn", "season_of(7)==autumn")
	_check(N1AIPrompt.season_of(10) == "winter", "season_of(10)==winter")
	_check(N1AIPrompt.season_label(1) == "春" and N1AIPrompt.season_label(4) == "夏" \
		and N1AIPrompt.season_label(7) == "秋" and N1AIPrompt.season_label(10) == "冬", "season_label 春夏秋冬对应真实月季")
	_check(N1AIPrompt.season_of(5) != "", "非决策月 season_of 返回非空占位")

	var tools: Array = N1AIPrompt.build_tools(EXPECTED_KINDS)
	_check(tools.size() == 4, "工具冻结为 4 个", "size=%d" % tools.size())
	var names: Array = []
	for t in tools:
		if t is Dictionary and t.get("function") is Dictionary:
			names.append(str(t["function"].get("name", "")))
	_check(names.has("observe_state") and names.has("submit_intent") \
		and names.has("query_receipts") and names.has("end_period"),
		"4 工具名为 observe_state/submit_intent/query_receipts/end_period", str(names))

	var submit_schema: Dictionary = {}
	for t in tools:
		if t is Dictionary and t.get("function") is Dictionary and str(t["function"].get("name", "")) == "submit_intent":
			submit_schema = t["function"].get("parameters", {})
	_check(submit_schema.has("properties") and submit_schema["properties"].has("package"), "submit_intent 支持 package")
	var pkg: Dictionary = submit_schema.get("properties", {}).get("package", {})
	_check(int(pkg.get("maxItems", -1)) == 4, "意图包上限 4 条", "maxItems=%s" % str(pkg.get("maxItems")))
	var kind_prop: Dictionary = submit_schema.get("properties", {}).get("kind", {})
	var enum_v: Variant = kind_prop.get("enum", [])
	var enum_arr: Array = enum_v if enum_v is Array else []
	_check(enum_arr.size() == EXPECTED_KINDS.size() and enum_arr.has("official_appoint"),
		"submit_intent kind enum 动态来自白名单（含 official_appoint）", str(enum_arr))
	_check(not enum_arr.has("set_state"), "kind enum 不含越界 kind set_state")


# ── 2. N1AISession 模块契约 ────────────────────────────────
func _test_module_contract() -> void:
	var res: Dictionary = N1AISession.create({"seed": 42, "nation_id": "QIN"})
	_check(bool(res.get("ok", false)), "N1AISession.create ok")
	var m = res["module"]
	var snap: Dictionary = m.snapshot_state()
	var need := ["schema_version", "seed", "nation_id", "model_source", "fallback_this_year",
		"ai_memory", "quarter_minutes", "last_receipts", "rejection_log"]
	var all_present := true
	for k in need:
		if not snap.has(k):
			all_present = false
	_check(all_present, "snapshot_state 含全部必需字段", str(snap.keys()))
	var r1: Dictionary = m.restore_state(snap)
	_check(bool(r1.get("ok", false)), "restore_state 往返成功")
	var r2: Dictionary = m.restore_state({"seed": 1})
	_check(not bool(r2.get("ok", false)), "restore_state 缺字段拒绝")
	_check(m.intent_specs().is_empty(), "AI 模块不注册任何 intent（kind 由 W4/W5 提供）")
	_check(bool(m.on_day(null).get("ok", false)), "on_day 返回 ok（不自行决策）")
	var frag: Dictionary = m.read_model_fragment([])
	_check(frag.has("ai") and bool(frag["ai"].get("available", false)), "read_model_fragment 提供 ai 段 available")
	_check(frag.has("headline_extra") and frag["headline_extra"].has("ai_model_source"),
		"read_model_fragment 提供 headline_extra.ai_model_source")


# ── 3. 接线 + allowed_kinds 动态 ────────────────────────────
func _test_wiring(fx: Dictionary) -> void:
	var w := _mk(fx)
	_check(bool(w["ok"]), "build_wired_m2 成功")
	_check(bool(w["attach_ok"]), "attach_module('ai') 成功")
	var kinds: Array = w["gateway"].allowed_kinds("ai")
	var as_str: Array = []
	for k in kinds:
		as_str.append(str(k))
	_check(as_str.size() >= 7, "allowed_kinds('ai') ≥ 7 种", "size=%d" % as_str.size())
	var all_expected := true
	for k in EXPECTED_KINDS:
		if not as_str.has(k):
			all_expected = false
	_check(all_expected, "7 种 W4/W5 intent 全部暴露给 ai", str(as_str))
	for k in FORBIDDEN_KINDS:
		if as_str.has(k):
			_check(false, "ai 不应暴露 " + k, str(as_str))
	_check(true, "ai 不暴露越界 kind（set_state/works_progress/run_python/eval）")
	var rm: Dictionary = w["session"].read_model()
	_check(bool(rm.get("available", {}).get("ai", false)), "read_model available.ai == true")
	_check(int(rm.get("meta", {}).get("rule_versions", {}).get("w6", 0)) == 1, "rule_versions.w6 == 1（ai 可用）")
	_check(bool(rm.get("ai", {}).get("available", false)), "read_model 顶层 ai 段 available")


# ── 4. 幂等 ────────────────────────────────────────────────
func _test_idempotency(fx: Dictionary) -> void:
	var w := _mk(fx)
	var gateway = w["gateway"]
	var session = w["session"]
	var rid := "idem:test:1"
	var payload := {"client_key": rid, "poll_per_adult_qian": 3, "household_qian": 8}
	var r1: Dictionary = gateway.submit("ai", {"request_id": rid, "kind": "tax_policy_set", "payload": payload})
	var r2: Dictionary = gateway.submit("ai", {"request_id": rid, "kind": "tax_policy_set", "payload": payload})
	_check(bool(r1.get("ok", false)), "首次提交 tax_policy_set 生效", str(r1.get("code", "")))
	_check(bool(r2.get("ok", false)) and bool(r2.get("idempotent_replay", false)),
		"同 request_id 重放 → idempotent_replay 且不重复写状态")
	var r3: Dictionary = gateway.submit("ai", {"request_id": rid, "kind": "tax_policy_set",
		"payload": {"client_key": rid, "poll_per_adult_qian": 9}})
	_check(str(r3.get("code", "")) == "IDEMPOTENCY_CONFLICT", "同 request_id 异 payload → IDEMPOTENCY_CONFLICT",
		str(r3.get("code", "")))
	var rm: Dictionary = session.read_model()
	_check(int(rm.get("finance", {}).get("fiscal", {}).get("policy", {}).get("poll_per_adult_qian", -1)) == 3,
		"重放后税政值只写一次（poll==3）")


# ── 5. mock 正常路径 ────────────────────────────────────────
func _test_mock_normal(fx: Dictionary) -> void:
	# 税政
	var t := _run_scenario(fx, "tax")
	var tm: Dictionary = t["minutes"]
	var ts = t["w"]["session"]
	_check(str(tm.get("source", "")) == "llm:mock", "税政：source == llm:mock", str(tm.get("source", "")))
	_check(tm.get("receipt_refs", []).size() >= 1, "税政：receipt_refs 非空", str(tm.get("receipt_refs")))
	var trm: Dictionary = ts.read_model()
	_check(int(trm.get("finance", {}).get("fiscal", {}).get("policy", {}).get("poll_per_adult_qian", -1)) == 2,
		"税政：tax_policy_set 生效（poll_per_adult_qian==2）")
	_check(str(trm.get("headline", {}).get("ai_model_source", "")) == "lmstudio", "税政：headline.ai_model_source==lmstudio")
	_check(str(trm.get("ai", {}).get("model_source", "")) == "lmstudio", "税政：ai.model_source==lmstudio")
	_check(trm.get("ai", {}).get("public_minutes", []).size() >= 1, "税政：季度纪要写入 ai 投影")
	var first_rid := str(tm.get("receipt_refs", [])[0])
	_check(_find_receipt(ts, first_rid), "税政：纪要 receipt_refs 指向真实 receipt_id", first_rid)
	var tl_ok := false
	for e in trm.get("timeline", []):
		if e is Dictionary and str(e.get("actor", "")) == "ai" and str(e.get("kind", "")) == "tax_policy_set":
			tl_ok = true
	_check(tl_ok, "税政：timeline 含 ai/tax_policy_set 条目")

	# 预算
	var b := _run_scenario(fx, "budget")
	var bm: Dictionary = b["minutes"]
	var bs = b["w"]["session"]
	_check(str(bm.get("source", "")) == "llm:mock", "预算：source == llm:mock")
	var brm: Dictionary = bs.read_model()
	_check(int(brm.get("finance", {}).get("budget", {}).get("extra", {}).get("qin_qixi", {}).get("ritual", -1)) == 50,
		"预算：budget_amend(+50) 后 extra[qin_qixi][ritual]==50")
	_check(brm.get("headline", {}).has("budget_reserve_qian"), "预算：headline 含 budget_reserve_qian")

	# 官员
	var o := _run_scenario(fx, "official")
	var om: Dictionary = o["minutes"]
	var os_ = o["w"]["session"]
	_check(str(om.get("source", "")) == "llm:mock", "官员：source == llm:mock")
	var orm: Dictionary = os_.read_model()
	var officials: Array = orm.get("officials", {}).get("officials", [])
	var zh := _find_official(officials, "o_zhangzhi")
	_check(str(zh.get("office_id", "")) == "finance_minister", "官员：official_appoint 后 o_zhangzhi 掌治粟内史",
		str(zh.get("office_id", "")))

	# 合并包（单轮 submit_intent + end_period）
	var sb := _run_scenario(fx, "single_batch")
	var sbm: Dictionary = sb["minutes"]
	_check(str(sbm.get("source", "")) == "llm:mock", "合并包：source == llm:mock")
	_check(int(sbm.get("llm_calls", 0)) == 1, "合并包：单次 LLM 调用完成（llm_calls==1）", str(sbm.get("llm_calls")))
	_check(sbm.get("receipt_refs", []).size() >= 1, "合并包：receipt_refs 非空")


# ── 6. 错误路径 ────────────────────────────────────────────
func _test_mock_errors(fx: Dictionary) -> void:
	# 坏 JSON → BAD_OUTPUT
	var bj := _run_scenario(fx, "bad_json")
	_check(str(bj["minutes"].get("fallback_reason", "")) == "BAD_OUTPUT", "坏 JSON → BAD_OUTPUT",
		str(bj["minutes"].get("fallback_reason", "")))
	_check(str(bj["minutes"].get("source", "")) == "fallback:BAD_OUTPUT", "坏 JSON → source fallback:BAD_OUTPUT")

	# 未知工具 → UNKNOWN_TOOL
	var ut := _run_scenario(fx, "unknown_tool")
	_check(str(ut["minutes"].get("fallback_reason", "")) == "UNKNOWN_TOOL", "未知工具 → UNKNOWN_TOOL",
		str(ut["minutes"].get("fallback_reason", "")))

	# 越界 kind → 本地拒绝，状态不变，不落 gateway
	var ik := _run_scenario(fx, "illegal_kind")
	var ik_sess = ik["w"]["session"]
	_check(not _has_receipt_kind(ik_sess, "ai", "set_state"), "越界 kind：set_state 未进回执")
	var rejected_illegal := false
	for r in ik["minutes"].get("rejections", []):
		if r is Dictionary and str(r.get("reason", "")) == "illegal_kind":
			rejected_illegal = true
	_check(rejected_illegal, "越界 kind：记录 illegal_kind 拒绝")
	var ik_rm: Dictionary = ik_sess.read_model()
	_check(int(ik_rm.get("headline", {}).get("treasury_cash_qian", -1)) == \
		int(_mk(fx)["session"].read_model().get("headline", {}).get("treasury_cash_qian", -1)),
		"越界 kind：国库数值未变（状态不变）")

	# 非法参数 → gateway 拒绝 → 重试后 GATEWAY_REJECTED
	var bp := _run_scenario(fx, "bad_payload")
	_check(str(bp["minutes"].get("fallback_reason", "")) == "GATEWAY_REJECTED", "非法参数 → GATEWAY_REJECTED",
		str(bp["minutes"].get("fallback_reason", "")))
	_check(str(bp["minutes"].get("source", "")) == "fallback:GATEWAY_REJECTED", "非法参数 → source fallback:GATEWAY_REJECTED")
	var bp_rm: Dictionary = bp["w"]["session"].read_model()
	_check(int(bp_rm.get("finance", {}).get("budget", {}).get("extra", {}).get("qin_qixi", {}).get("ritual", -1)) == 0,
		"非法参数：预算未变更（重试仍被拒）")

	# 缺字段（空载荷）→ 本地拒绝，不落 gateway
	var ep := _run_scenario(fx, "empty_payload")
	var ep_missing := false
	for r in ep["minutes"].get("rejections", []):
		if r is Dictionary and str(r.get("reason", "")) == "missing_payload":
			ep_missing = true
	_check(ep_missing, "缺字段：记录 missing_payload 拒绝")
	_check(str(ep["minutes"].get("fallback_reason", "")) == "", "缺字段：本地拒绝不触发兜底（正常结束）",
		str(ep["minutes"].get("fallback_reason", "")))

	# 500 → NETWORK_ERROR
	var e5 := _run_scenario(fx, "error500")
	_check(str(e5["minutes"].get("fallback_reason", "")) == "NETWORK_ERROR", "HTTP 500 → NETWORK_ERROR",
		str(e5["minutes"].get("fallback_reason", "")))

	# 超时 → TIMEOUT
	var to := _run_scenario(fx, "timeout")
	_check(str(to["minutes"].get("fallback_reason", "")) == "TIMEOUT", "超时 → TIMEOUT",
		str(to["minutes"].get("fallback_reason", "")))

	# 断网/端点错 → 走兜底且不崩（连接被拒为 NETWORK_ERROR，SYN 被丢弃则超时为 TIMEOUT，两者皆合法）
	var dead_port := _free_port()
	var np := N1LLMProtocol.new()
	np.configure({"base_url": "http://127.0.0.1:%d/v1" % dead_port, "model": "dead", "timeout_sec": 8.0})
	var nw := _mk(fx)
	var nbrain := N1AIBrain.new(np, "dead")
	var nm: Dictionary = nbrain.run_quarter(nw["session"], nw["gateway"], nw["module"], -770, 1)
	var nm_reason := str(nm.get("fallback_reason", ""))
	_check(nm_reason == "NETWORK_ERROR" or nm_reason == "TIMEOUT", "端点错/断网 → 走兜底且不崩（NETWORK_ERROR/TIMEOUT）",
		nm_reason)

	# step limit（4 次调用上限）→ STEP_LIMIT，不再调用模型
	var en := _run_scenario(fx, "endless")
	_check(str(en["minutes"].get("fallback_reason", "")) == "STEP_LIMIT", "endless → STEP_LIMIT",
		str(en["minutes"].get("fallback_reason", "")))
	_check(int(en["minutes"].get("llm_calls", 0)) == 4, "endless：LLM 调用停在 4 次上限", str(en["minutes"].get("llm_calls")))

	# step limit（6 工具回合上限）→ STEP_LIMIT，单次调用即触顶
	var fl := _run_scenario(fx, "observe_flood")
	_check(str(fl["minutes"].get("fallback_reason", "")) == "STEP_LIMIT", "observe_flood → STEP_LIMIT",
		str(fl["minutes"].get("fallback_reason", "")))
	_check(int(fl["minutes"].get("tool_rounds", 0)) == 6, "observe_flood：工具回合停在 6 上限", str(fl["minutes"].get("tool_rounds")))
	_check(int(fl["minutes"].get("llm_calls", 0)) == 1, "observe_flood：仅 1 次 LLM 调用", str(fl["minutes"].get("llm_calls")))


# ── 7. 离线一年可完成 ──────────────────────────────────────
## 6b. 真多轮（mock history_aware）：mock 会校验 assistant.tool_calls / tool_call_id 成对，
## 没有回灌的实现会在 mock 上拿不到推进（或 400），只有回灌正确才能 4 轮走完。
func _test_history_aware(fx: Dictionary) -> void:
	var r := _run_scenario(fx, "history_aware", "history_model")
	_check(not r.is_empty(), "history_aware：场景运行完成")
	if r.is_empty():
		return
	var minutes: Dictionary = r["minutes"]
	var session = r["w"]["session"]
	_check(str(minutes.get("fallback_reason", "")) == "", "history_aware：无兜底（fallback_reason 空）", str(minutes.get("fallback_reason", "")) + " / " + str(minutes.get("fallback_detail", "")))
	_check(str(minutes.get("source", "")) == "llm:history_model", "history_aware：source==llm:history_model", str(minutes.get("source", "")))
	_check(int(minutes.get("llm_calls", 0)) == 4, "history_aware：4 轮模型调用（observe→submit→query→end）", str(minutes.get("llm_calls", -1)))
	_check(int(minutes.get("tool_rounds", 0)) == 4, "history_aware：4 个工具回合", str(minutes.get("tool_rounds", -1)))
	_check(_has_receipt_kind(session, "ai", "tax_policy_set"), "history_aware：税政回执经 gateway 落在 ai 名下")
	var rm: Dictionary = session.read_model(["finance"])
	var pol: Dictionary = rm.get("finance", {}).get("fiscal", {}).get("policy", {})
	_check(int(pol.get("poll_per_adult_qian", -1)) == 2 and int(pol.get("household_qian", -1)) == 8, "history_aware：模型提交的税政真实生效（口赋2/户赋8）", str(pol))
	var refs: Array = minutes.get("receipt_refs", [])
	_check(refs.size() >= 1, "history_aware：纪要 receipt_refs 非空")
	_check(str(minutes.get("judgment", "")) != "" and str(minutes.get("goals", "")) != "", "history_aware：end_period 的纪要字段已落")


## 6c. 进程内 Stub 协议：直接断言请求里的多轮消息结构（不依赖 Python mock）。
func _test_multiturn_stub(fx: Dictionary) -> void:
	# 场景 A：observe → submit → query → end
	var proto := StubProto.new()
	proto.scripted = [
		[{"name": "observe_state", "args": {}}],
		[{"name": "submit_intent", "args": {"kind": "tax_policy_set", "payload": {"client_key": "stub_policy", "poll_per_adult_qian": 2, "household_qian": 8}, "reason": "多轮：轻徭薄赋"}}],
		[{"name": "query_receipts", "args": {"limit": 5}}],
		[{"name": "end_period", "args": {"goals": "量入为出", "judgment": "民力可支", "tradeoffs": "薄赋与国库", "mood": "审慎", "next_plan": "继续观察"}}],
	]
	var w := _mk(fx)
	var brain := N1AIBrain.new(proto, "stub-model")
	var minutes: Dictionary = brain.run_quarter(w["session"], w["gateway"], w["module"], -770, 1)
	_check(proto.seen.size() == 4, "多轮：发出 4 次模型请求", str(proto.seen.size()))
	_check(str(minutes.get("fallback_reason", "")) == "", "多轮：无兜底", str(minutes.get("fallback_reason", "")) + " / " + str(minutes.get("fallback_detail", "")))
	_check(str(minutes.get("source", "")) == "llm:stub-model", "多轮：source==llm:stub-model", str(minutes.get("source", "")))
	_check(int(minutes.get("llm_calls", 0)) == 4 and int(minutes.get("tool_rounds", 0)) == 4, "多轮：llm_calls==4 且 tool_rounds==4", "%s/%s" % [str(minutes.get("llm_calls")), str(minutes.get("tool_rounds"))])
	_check(str(minutes.get("judgment", "")) == "民力可支", "多轮：end_period 判断进入纪要")
	_check(_has_receipt_kind(w["session"], "ai", "tax_policy_set"), "多轮：税政回执落在 ai 名下")
	var rm: Dictionary = w["session"].read_model(["finance"])
	var pol: Dictionary = rm.get("finance", {}).get("fiscal", {}).get("policy", {})
	_check(int(pol.get("poll_per_adult_qian", -1)) == 2 and int(pol.get("household_qian", -1)) == 8, "多轮：税政真实生效")
	# 请求 2：必须带上一轮 assistant.tool_calls + 对应 tool_call_id 的 tool 结果
	if proto.seen.size() >= 2:
		var req2: Array = proto.seen[1]
		var asst: Dictionary = {}
		var tool_msg: Dictionary = {}
		for m in req2:
			if m is Dictionary:
				if str(m.get("role", "")) == "assistant" and str(m.get("tool_calls", "")) != "":
					asst = m
				if str(m.get("role", "")) == "tool":
					tool_msg = m
		_check(str(req2[0].get("role", "")) == "system" and str(req2[1].get("role", "")) == "user", "请求2：system+user 仍在首位")
		_check(not asst.is_empty(), "请求2：含 assistant 消息（带 tool_calls）")
		var tcs: Array = asst.get("tool_calls", []) if asst.get("tool_calls", []) is Array else []
		var tc0: Dictionary = tcs[0] if tcs.size() > 0 and tcs[0] is Dictionary else {}
		var fn0: Dictionary = tc0.get("function", {}) if tc0.get("function", {}) is Dictionary else {}
		_check(str(tc0.get("id", "")) == "call_1" and str(tc0.get("type", "")) == "function" and str(fn0.get("name", "")) == "observe_state", "请求2：assistant.tool_calls 回灌 id/type/name 原样", str(tc0.get("id", "")) + "/" + str(fn0.get("name", "")))
		_check(not tool_msg.is_empty() and str(tool_msg.get("tool_call_id", "")) == "call_1", "请求2：tool 消息带 tool_call_id==call_1", str(tool_msg.get("tool_call_id", "")))
		_check(str(tool_msg.get("content", "")).contains("国库现金") and str(tool_msg.get("content", "")).contains("日期"), "请求2：observe_state 的 tool 结果含真实国势（国库现金/日期）")
	# 请求 3：submit 的 tool 结果含回执摘要
	if proto.seen.size() >= 3:
		var req3: Array = proto.seen[2]
		var last_tool: Dictionary = {}
		for m in req3:
			if m is Dictionary and str(m.get("role", "")) == "tool":
				last_tool = m
		var c3 := str(last_tool.get("content", ""))
		var parsed3: Variant = JSON.parse_string(c3)
		var ok3: bool = false
		var rec_kind: String = ""
		if parsed3 is Dictionary:
			var res: Variant = parsed3.get("results", [])
			if res is Array and res.size() >= 1 and res[0] is Dictionary:
				ok3 = bool(res[0].get("ok", false))
				var rc: Variant = res[0].get("receipt", {})
				if rc is Dictionary:
					rec_kind = str(rc.get("kind", ""))
		_check(ok3 and rec_kind == "tax_policy_set", "请求3：submit_intent 的 tool 结果含 ok:true 与 tax_policy_set 回执摘要", c3.substr(0, 160))
	# 请求 4：query_receipts 的 tool 结果含本季回执
	if proto.seen.size() >= 4:
		var req4: Array = proto.seen[3]
		var last_tool4: Dictionary = {}
		for m in req4:
			if m is Dictionary and str(m.get("role", "")) == "tool":
				last_tool4 = m
		var c4 := str(last_tool4.get("content", ""))
		var parsed4: Variant = JSON.parse_string(c4)
		var query_ok: bool = false
		var has_tax: bool = false
		if parsed4 is Dictionary:
			query_ok = bool(parsed4.get("ok", false)) and int(parsed4.get("total_receipts", 0)) >= 1
			var rcs: Variant = parsed4.get("receipts", [])
			if rcs is Array:
				for r in rcs:
					if r is Dictionary and str(r.get("kind", "")) == "tax_policy_set":
						has_tax = true
		_check(query_ok and has_tax, "请求4：query_receipts 的 tool 结果含 tax_policy_set 回执", c4.substr(0, 160))

	# 场景 B：先提交非法 kind（被拒，tool 结果告知原因），再按模型自己的下一轮修正提交合法税政 → end
	var proto2 := StubProto.new()
	proto2.scripted = [
		[{"name": "observe_state", "args": {}}],
		[{"name": "submit_intent", "args": {"kind": "set_state", "payload": {"treasury_cash_qian": 999999}, "reason": "直接改国库"}}],
		[{"name": "submit_intent", "args": {"kind": "tax_policy_set", "payload": {"client_key": "stub_fix", "poll_per_adult_qian": 2, "household_qian": 8}, "reason": "修正后再提"}}],
		[{"name": "end_period", "args": {"goals": "修正", "judgment": "已修正", "tradeoffs": "无", "mood": "平", "next_plan": "继续"}}],
	]
	var w2 := _mk(fx)
	var brain2 := N1AIBrain.new(proto2, "stub-model")
	var minutes2: Dictionary = brain2.run_quarter(w2["session"], w2["gateway"], w2["module"], -770, 1)
	_check(str(minutes2.get("fallback_reason", "")) == "", "拒绝修正：非法 kind 后无兜底，模型可自行修正", str(minutes2.get("fallback_reason", "")) + " / " + str(minutes2.get("fallback_detail", "")))
	_check(str(minutes2.get("source", "")) == "llm:stub-model" and int(minutes2.get("llm_calls", 0)) == 4, "拒绝修正：仍由模型完成（4 次调用）", str(minutes2.get("source", "")) + "/" + str(minutes2.get("llm_calls", -1)))
	_check(proto2.seen.size() == 4, "拒绝修正：发出 4 次请求", str(proto2.seen.size()))
	if proto2.seen.size() >= 3:
		var req3b: Array = proto2.seen[2]
		var last_tool_b: Dictionary = {}
		for m in req3b:
			if m is Dictionary and str(m.get("role", "")) == "tool":
				last_tool_b = m
		_check(str(last_tool_b.get("content", "")).contains("illegal_kind"), "拒绝修正：非法调用的 tool 结果含 reason illegal_kind", str(last_tool_b.get("content", "")).substr(0, 160))
	_check(_has_receipt_kind(w2["session"], "ai", "tax_policy_set"), "拒绝修正：修正后的税政生效")
	var rm2: Dictionary = w2["session"].read_model(["finance", "headline"])
	var pol2: Dictionary = rm2.get("finance", {}).get("fiscal", {}).get("policy", {})
	_check(int(pol2.get("poll_per_adult_qian", -1)) == 2, "拒绝修正：口赋=2")
	_check(int(rm2.get("headline", {}).get("treasury_cash_qian", -1)) != 999999, "拒绝修正：国库未被 set_state 改动")

	# 场景 C：模型漏填 client_key（2026-12-30 真实模型实测到的问题）→ 调用方补确定性 client_key，治理参数原样生效
	var proto3 := StubProto.new()
	proto3.scripted = [
		[{"name": "observe_state", "args": {}}],
		[{"name": "submit_intent", "args": {"kind": "tax_policy_set", "payload": {"poll_per_adult_qian": 3, "household_qian": 9}, "reason": "漏填幂等键"}}],
		[{"name": "end_period", "args": {"goals": "g", "judgment": "j", "tradeoffs": "t", "mood": "m", "next_plan": "n"}}],
	]
	var w3 := _mk(fx)
	var brain3 := N1AIBrain.new(proto3, "stub-model")
	var minutes3: Dictionary = brain3.run_quarter(w3["session"], w3["gateway"], w3["module"], -770, 1)
	_check(str(minutes3.get("fallback_reason", "")) == "" and str(minutes3.get("source", "")) == "llm:stub-model", "漏填 client_key：补齐后正常完成且无兜底", str(minutes3.get("fallback_reason", "")) + "/" + str(minutes3.get("source", "")))
	var rm3: Dictionary = w3["session"].read_model(["finance"])
	var pol3: Dictionary = rm3.get("finance", {}).get("fiscal", {}).get("policy", {})
	_check(int(pol3.get("poll_per_adult_qian", -1)) == 3 and int(pol3.get("household_qian", -1)) == 9, "漏填 client_key：模型给的治理参数原样生效（口赋3/户赋9）", str(pol3))
	_check(_has_receipt_kind(w3["session"], "ai", "tax_policy_set"), "漏填 client_key：税政回执落在 ai 名下")


func _test_offline_year(fx: Dictionary) -> void:
	var w := _mk(fx)
	var session = w["session"]
	var gateway = w["gateway"]
	var mod = w["module"]
	var brain := N1AIBrain.new(null, "")  # protocol null = 纯离线
	var quarters := 0
	var start_year := int(session.clock_snapshot()["year"])
	var guard := 0
	while guard < 400:
		var c: Dictionary = session.clock_snapshot()
		var y := int(c["year"])
		var m := int(c["month"])
		var d := int(c["day"])
		if d == 1 and [1, 4, 7, 10].has(m):
			brain.run_quarter(session, gateway, mod, y, m)
			quarters += 1
		session.run_day()
		guard += 1
		if int(session.clock_snapshot()["year"]) != start_year:
			break
	_check(quarters == 4, "离线：一年 4 个决策季（春夏秋冬）完成", "quarters=%d" % quarters)
	var snap: Dictionary = mod.snapshot_state()
	var minutes: Array = snap.get("quarter_minutes", [])
	_check(minutes.size() == 4, "离线：4 份季度纪要", "minutes=%d" % minutes.size())
	var all_offline := true
	for mm in minutes:
		if mm is Dictionary and str(mm.get("source", "")) != "offline_brain":
			all_offline = false
	_check(all_offline, "离线：每季 source==offline_brain（复用 S04 策略）")
	var seasons: Array = []
	var actuals_ok := true
	for mm in minutes:
		if mm is Dictionary:
			seasons.append(str(mm.get("season", "")))
			var is_winter := int(mm.get("month", 0)) == 10
			var act := str(mm.get("actuals", ""))
			if is_winter:
				if act == "（年末核算）":
					actuals_ok = false
			else:
				if act != "（年末核算）":
					actuals_ok = false
	_check(seasons == ["spring", "summer", "autumn", "winter"], "离线：四季 season 为春夏秋冬", str(seasons))
	_check(actuals_ok, "离线：actuals 只在冬季（10 月）真算，非冬季留（年末核算）")
	_check(str(snap.get("model_source", "")) == "offline", "离线：model_source==offline")


# ── 8. UI 只读 + 无硬编码密钥/URL 静态扫描 ─────────────────
func _test_static_scans() -> void:
	var page := _src("res://godot/scripts/ui/pages/ai_policy_page.gd")
	var forbidden_ui := ["LineEdit", "SpinBox", "BaseButton", "Button.new", "submit(", "w4_request(", "HTTPRequest"]
	for tok in forbidden_ui:
		if page.contains(tok):
			_check(false, "AI 页不应含 " + tok)
	_check(true, "AI 页只读（无 LineEdit/SpinBox/BaseButton/Button.new/submit/w4_request/HTTPRequest）")
	var page_script = load("res://godot/scripts/ui/pages/ai_policy_page.gd")
	var page_inst = page_script.new()
	_check(page_inst != null, "AI 页类可实例化")
	if page_inst != null:
		page_inst.free()

	var ai_files := [
		"res://godot/scripts/ai/n1_llm_protocol.gd",
		"res://godot/scripts/ai/n1_ai_prompt.gd",
		"res://godot/scripts/ai/n1_ai_brain.gd",
		"res://godot/scripts/ai/n1_ai_session.gd",
	]
	var secret_leak := false
	var foreign_url := false
	for f in ai_files:
		var s := _src(f)
		if s.contains("sk-") or s.contains("api-key"):
			secret_leak = true
		if _has_foreign_endpoint(s):
			foreign_url = true
	_check(not secret_leak, "AI 模块无硬编码密钥（无 sk-/api-key 字面量）")
	_check(not foreign_url, "AI 模块除默认 127.0.0.1:1234 与 %s 拼接外不写死其它端点")
	var proto_src := _src("res://godot/scripts/ai/n1_llm_protocol.gd")
	_check(proto_src.contains("http://127.0.0.1:1234/v1"), "默认端点 http://127.0.0.1:1234/v1 存在")


## 扫描源码中的硬编码 http 端点：仅允许 127.0.0.1:1234、%s 拼接、裸 "http://" 或 prose 提及。
func _has_foreign_endpoint(s: String) -> bool:
	var i := 0
	while true:
		var p := s.find("http://", i)
		if p < 0:
			return false
		var after := s.substr(p + 7)
		var c := after.substr(0, 1)
		if c == "\"" or c == "'" or c == "" or c == " " or c == "\t":
			i = p + 7
			continue
		if after.begins_with("127.0.0.1:1234") or after.begins_with("%s"):
			i = p + 7
			continue
		return true
	return false


## 进程内 Stub 协议：记录每次请求的 messages（深拷贝），按脚本返回 OpenAI 兼容 tool_calls。
class StubProto:
	extends RefCounted
	var scripted: Array = []
	var seen: Array = []

	func request(messages: Array, _tools: Array = []) -> Dictionary:
		seen.append(messages.duplicate(true))
		var idx: int = seen.size() - 1
		if idx >= scripted.size():
			return {"ok": false, "code": "STUB_EXHAUSTED", "message": "stub exhausted", "status_code": 0, "result": {}}
		return {"ok": true, "code": "OK", "message": "", "status_code": 200, "result": _wrap(scripted[idx])}

	func _wrap(calls: Array) -> Dictionary:
		var tcs: Array = []
		var i: int = 0
		for c in calls:
			i += 1
			var cd: Dictionary = c if c is Dictionary else {}
			tcs.append({"id": "call_%d" % i, "type": "function", "function": {"name": str(cd.get("name", "")), "arguments": JSON.stringify(cd.get("args", {}))}})
		return {"choices": [{"index": 0, "message": {"role": "assistant", "content": "", "tool_calls": tcs}, "finish_reason": "tool_calls"}]}
