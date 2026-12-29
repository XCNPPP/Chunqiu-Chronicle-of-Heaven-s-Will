extends SceneTree
## S07 最小天意闭环 —— 集成与契约测试（≥25 断言，实际更多）。
## 运行：Godot headless --script res://tests/run_n1_destiny_tests.gd，退出码 0 = 通过。
## 覆盖：
##   1) catalog / spec：天意意图只挂 ui_destiny；ui_destiny catalog 不含 tax_/official_/budget_；ai/offline/system 不可提交 destiny_*；AI/离线 catalog 不含 destiny_*。
##   2) 年度占卜：点数上限 15、档位 1..5、年份校验、ALREADY_DIVINED、只写天意自身状态、不改钱粮、回执/账本/只读投影、深拷贝、幂等重放。
##   3) 托梦密谈 + 封存：国君开场 + 天意一段 + 国君回一句（规则占位 fallback）、可反复发问、封存必须是最后一句、托梦/封存不改钱粮与粮仓。
##   4) 批注：target_kind 枚举、目标必须存在（receipt/divine_forecast/quarter_minutes）、mood -1/0/+1、comment ≤140、进入国君事实简报。
##   5) 四时祭祀：3/6/9/12 月末日各一次（0 成本、不扣资源）、同季不重入、回执 actor=system。
##   6) 快照：JSON 往返后整数归一、读档不重复占卜/祭祀/封存、幂等重放、深拷贝。
##   7) 事实简报：N1AIPrompt.build_state_text(rm) 含本年天意加成 / 封存句（只动心不增数）/ 最近批注；AI 纪要引用进入因果时间线。
##   8) 托梦 LLM 路径：tests/mock_openai.py scenario=dream（llm:mock）与 error500 回退 rule_fallback。
##   9) 离线一年「有占卜 vs 无占卜」真实规则差异（同一 seed、同 360 日、W4 扩展守恒划转，回执/财政账本留痕）。
##   10) UI 只读静态扫描与控制器确定性 request_id（shell 不含 gateway.submit / w4_request(；页面无治理输入控件）。

const Factory = preload("res://godot/scripts/readmodel/n1_session_factory.gd")
const Destiny = preload("res://godot/scripts/core/n1_destiny_state.gd")
const N1IntentGateway = preload("res://godot/scripts/core/n1_intent_gateway.gd")
const N1LLMProtocol = preload("res://godot/scripts/ai/n1_llm_protocol.gd")
const N1AIPrompt = preload("res://godot/scripts/ai/n1_ai_prompt.gd")
const N1AIBrain = preload("res://godot/scripts/ai/n1_ai_brain.gd")
const N1AISession = preload("res://godot/scripts/ai/n1_ai_session.gd")
const OfflineBrain = preload("res://godot/scripts/ai/n1_offline_brain.gd")
const YearSummary = preload("res://godot/scripts/ai/n1_year_summary.gd")
const ControllerScript = preload("res://godot/scripts/ui/destiny_ui_controller.gd")

const PYTHON_CANDIDATES: Array = [
	"C:/Users/tez/AppData/Local/Programs/Python/Python312/python.exe",
	"python",
	"py",
]
const MOCK_FALLBACK_PORT := 18767
const YEAR0 := -770
const DESTINY_KINDS: Array = ["destiny_divine", "destiny_dream_send", "destiny_dream_seal", "destiny_annotation_set"]
const DIRS: Array = ["military", "diplomacy", "economy", "education"]
const MOCK_DREAM_REPLY := "寡人闻天命之言，不敢轻慢。愿以德承之，再示一段。"

var _pass := 0
var _fail := 0
var _mock_pid := -1
var _mock_port := MOCK_FALLBACK_PORT


func _init() -> void:
	var fx: Dictionary = Factory.load_fixtures()
	_check(bool(fx.get("ok", false)), "夹具加载成功")
	_test_catalog_and_specs(fx)
	_test_divine(fx)
	_test_dream_seal(fx)
	_test_annotation(fx)
	_test_rites_and_snapshot(fx)
	var mock_ok := _launch_mock()
	_check(mock_ok, "mock 服务器启动并可探测", "pid=%d port=%d" % [_mock_pid, _mock_port])
	if mock_ok:
		_test_llm_dream(fx)
	_cleanup_mock()
	_test_brief_and_ai_refs(fx)
	_test_offline_year_diff(fx)
	_test_ui_controller_and_static(fx)
	print("RESULT n1_destiny_tests pass=%d fail=%d total=%d" % [_pass, _fail, _pass + _fail])
	quit(0 if _fail == 0 else 1)


# ── 通用助手 ──────────────────────────────────────────────
func _check(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("[PASS] %s" % label)
	else:
		_fail += 1
		print("[FAIL] %s%s" % [label, ("  —  " + detail) if detail != "" else ""])


## 装配：build_wired_m2 + 天意模块（attach_module → attach_handlers）+ 新建 Gateway（动态读 destiny specs）。
func _mk(fx: Dictionary, seed: int = 42) -> Dictionary:
	var res: Dictionary = Factory.build_wired_m2(fx, seed, "QIN")
	var session = res["session"]
	var dm: Dictionary = Destiny.create(session)
	var mod = dm["module"]
	var am: Dictionary = session.attach_module("destiny", mod)
	var hm: Dictionary = session.attach_handlers(mod.handlers(), mod.intent_specs())
	var gw: Dictionary = N1IntentGateway.create(session)
	return {
		"ok": bool(res.get("ok", false)) and bool(am.get("ok", false)) and bool(hm.get("ok", false)) and bool(gw.get("ok", false)),
		"session": session, "gateway": gw.get("gateway", null), "module": mod,
		"attach_ok": bool(am.get("ok", false)), "handlers_ok": bool(hm.get("ok", false)),
	}


func _sub(w: Dictionary, actor: String, rid: String, kind: String, payload: Dictionary) -> Dictionary:
	return w["gateway"].submit(actor, {"request_id": rid, "kind": kind, "payload": payload})


func _dig(session) -> Dictionary:
	var f: Dictionary = session.fiscal_view()
	var priv: int = 0
	var pv: Variant = f.get("private_cash_qian_by_region", {})
	if typeof(pv) == TYPE_DICTIONARY:
		for k in (pv as Dictionary).keys():
			priv += int((pv as Dictionary)[k])
	var g: Dictionary = session.granary_read_view()
	return {
		"treasury": int(f.get("treasury_cash_qian", 0)),
		"sink": int(f.get("cash_fee_sink_qian", 0)),
		"private": priv,
		"treasury_grain": int(f.get("treasury_grain_he", 0)),
		"granary_total": int(g.get("total_stock", 0)),
	}


func _dig_equal(a: Dictionary, b: Dictionary) -> bool:
	for k in ["treasury", "sink", "private", "treasury_grain", "granary_total"]:
		if int(a.get(k, 0)) != int(b.get(k, 0)):
			return false
	return true


func _find_receipt(session, cid: String) -> Dictionary:
	for r in session.receipts_view():
		if typeof(r) == TYPE_DICTIONARY and str((r as Dictionary).get("request_id", "")) == cid:
			return (r as Dictionary).duplicate(true)
	return {}


func _find_receipt_by_id(session, receipt_id: String) -> Dictionary:
	for r in session.receipts_view():
		if typeof(r) == TYPE_DICTIONARY and str((r as Dictionary).get("receipt_id", "")) == receipt_id:
			return (r as Dictionary).duplicate(true)
	return {}


func _count_kind(session, actor: String, kind: String, status: String = "") -> int:
	var n := 0
	for r in session.receipts_view():
		if typeof(r) != TYPE_DICTIONARY:
			continue
		var rd: Dictionary = r
		if str(rd.get("actor", "")) != actor:
			continue
		if kind != "" and str(rd.get("kind", "")) != kind:
			continue
		if status != "" and str(rd.get("status", "")) != status:
			continue
		n += 1
	return n


func _has_receipt_kind(session, actor: String, kind: String) -> bool:
	return _count_kind(session, actor, kind) > 0


func _src(path: String) -> String:
	return FileAccess.get_file_as_string(path)


func _src_str(path: String, needle: String) -> bool:
	return _src(path).contains(needle)


# ── mock 控制（同 S06 run_n1_ai_tests） ──────────────────────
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
	p.configure({"base_url": "http://127.0.0.1:%d/v1" % _mock_port, "model": "mock", "timeout_sec": 2.0})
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


# ── 1. catalog / spec ─────────────────────────────────────
func _test_catalog_and_specs(fx: Dictionary) -> void:
	var w := _mk(fx)
	_check(bool(w["ok"]), "装配：build_wired_m2 + destiny attach_module + attach_handlers + gateway 成功", JSON.stringify([w.get("attach_ok"), w.get("handlers_ok")]))
	var session = w["session"]
	var gw = w["gateway"]
	# spec actor 只有 ui_destiny
	var specs_ok := true
	for sp in session.intent_specs():
		if typeof(sp) != TYPE_DICTIONARY:
			continue
		var sd: Dictionary = sp
		if DESTINY_KINDS.has(str(sd.get("kind", ""))):
			var actors: Array = sd.get("actor", [])
			if actors.size() != 1 or str(actors[0]) != "ui_destiny":
				specs_ok = false
	_check(specs_ok, "4 个天意意图的 spec.actor 仅 [\"ui_destiny\"]")
	var ui_kinds: Array = gw.allowed_kinds("ui_destiny")
	var ui_sorted: Array = ui_kinds.duplicate()
	ui_sorted.sort()
	var expect_sorted: Array = DESTINY_KINDS.duplicate()
	expect_sorted.sort()
	_check(ui_sorted == expect_sorted, "ui_destiny catalog 恰为 4 个 destiny_* 意图", str(ui_sorted))
	var no_governance := true
	for k in ui_kinds:
		var ks := str(k)
		if ks.begins_with("tax_") or ks.begins_with("official_") or ks.begins_with("budget_") or not ks.begins_with("destiny_"):
			no_governance = false
	_check(no_governance, "ui_destiny catalog 不含 tax_/official_/budget_ 且全为 destiny_*")
	# 其他 actor 的 catalog 不含 destiny_*
	var no_other := true
	for actor in ["ai", "offline", "system"]:
		for k in gw.allowed_kinds(actor):
			if str(k).begins_with("destiny_"):
				no_other = false
	_check(no_other, "ai / offline / system catalog 均不含 destiny_*")
	var ai_kinds: Array = gw.allowed_kinds("ai")
	var ai_has_destiny := false
	for k in ai_kinds:
		if str(k).begins_with("destiny_"):
			ai_has_destiny = true
	_check(not ai_has_destiny and ai_kinds.size() == 7, "S06 AI catalog 恰 7 种且不含 destiny_*", str(ai_kinds))
	var tools: Array = N1AIPrompt.build_tools(ai_kinds)
	var tool_ok := tools.size() == 4 and not JSON.stringify(tools).contains("destiny_")
	_check(tool_ok, "AI 工具定义（4 工具）不含 destiny_*")
	# 非 ui_destiny actor 提交 destiny_* → 网关拒绝 UNKNOWN_INTENT
	var valid_payload := {"year": YEAR0, "military": 1, "diplomacy": 1, "economy": 1, "education": 1}
	var codes := {}
	for actor in ["ai", "offline", "system"]:
		var r: Dictionary = _sub(w, actor, "s07-forbid-%s" % actor, "destiny_divine", valid_payload)
		codes[actor] = "%s/%s" % [str(r.get("status", "")), str(r.get("code", ""))]
	var forbid_ok: bool = str(codes["ai"]) == "rejected/UNKNOWN_INTENT" and str(codes["offline"]) == "rejected/UNKNOWN_INTENT" and str(codes["system"]) == "rejected/UNKNOWN_INTENT"
	_check(forbid_ok, "ai/offline/system 提交 destiny_divine 均被网关拒绝 UNKNOWN_INTENT", str(codes))
	var rm0: Dictionary = session.read_model(["destiny"])
	_check(not bool((rm0.get("destiny", {}) as Dictionary).get("current", {}).get("divined", true)), "被拒绝的越界提交未产生占卜状态")
	# 离线脑不含天意写入（源码/只读节）
	var ob_src: String = _src("res://godot/scripts/ai/n1_offline_brain.gd")
	var ob_secs: String = str(OfflineBrain.READ_SECTIONS)
	_check(not ob_src.contains("destiny_") and not ob_secs.contains("destiny"), "S04 离线脑源码与 READ_SECTIONS 不含 destiny 写入")
	# 非法源数组大小/空 text 通过网关 schema 拒绝（INVALID_PAYLOAD）
	var r_bad: Dictionary = _sub(w, "ui_destiny", "s07-bad-extra", "destiny_divine", {"year": YEAR0, "military": 1, "diplomacy": 1, "economy": 1, "education": 1, "x": 1})
	_check(str(r_bad.get("code", "")) == "INVALID_PAYLOAD", "payload 多余字段被 schema 拒绝 INVALID_PAYLOAD", str(r_bad.get("code", "")))


# ── 2. 年度占卜 ───────────────────────────────────────────
func _test_divine(fx: Dictionary) -> void:
	var w := _mk(fx)
	var session = w["session"]
	var d0 := _dig(session)
	# 年份不符
	var r_year: Dictionary = _sub(w, "ui_destiny", "s07-dv-year", "destiny_divine", {"year": YEAR0 + 1, "military": 1, "diplomacy": 1, "economy": 1, "education": 1})
	_check(not bool(r_year.get("ok", false)) and str(r_year.get("code", "")) == "DIVINE_YEAR_MISMATCH", "占卜年份不符被拒绝 DIVINE_YEAR_MISMATCH", str(r_year.get("code", "")))
	# 档位越界 6 → schema 拒绝 INVALID_PAYLOAD
	var r_t6: Dictionary = _sub(w, "ui_destiny", "s07-dv-t6", "destiny_divine", {"year": YEAR0, "military": 6, "diplomacy": 1, "economy": 1, "education": 1})
	_check(not bool(r_t6.get("ok", false)) and str(r_t6.get("code", "")) == "INVALID_PAYLOAD", "档位 6 越界被 schema 拒绝 INVALID_PAYLOAD", str(r_t6.get("code", "")))
	# 档位 0 → schema 拒绝
	var r_t0: Dictionary = _sub(w, "ui_destiny", "s07-dv-t0", "destiny_divine", {"year": YEAR0, "military": 0, "diplomacy": 1, "economy": 1, "education": 1})
	_check(not bool(r_t0.get("ok", false)), "档位 0 越界被拒绝", str(r_t0.get("code", "")))
	# 超过 15 点（5+4+4+3=16）→ DIVINE_POINTS_EXCEEDED
	var r_over: Dictionary = _sub(w, "ui_destiny", "s07-dv-over", "destiny_divine", {"year": YEAR0, "military": 5, "diplomacy": 4, "economy": 4, "education": 3})
	_check(not bool(r_over.get("ok", false)) and str(r_over.get("code", "")) == "DIVINE_POINTS_EXCEEDED", "总点数 16 超过上限 15 被拒绝 DIVINE_POINTS_EXCEEDED", str(r_over.get("code", "")))
	# 仍可合规占卜：5+4+3+2=14
	var r_ok: Dictionary = _sub(w, "ui_destiny", "s07-dv-ok", "destiny_divine", {"year": YEAR0, "military": 5, "diplomacy": 4, "economy": 3, "education": 2})
	_check(bool(r_ok.get("ok", false)) and str(r_ok.get("status", "")) == "effective" and str(r_ok.get("code", "")) == "OK", "合规占卜生效（5+4+3+2=14 点，不必用完）", str(r_ok.get("code", "")))
	var res: Dictionary = r_ok.get("result", {})
	var mods: Dictionary = res.get("modifiers", {})
	_check(int(mods.get("military", -1)) == 2000 and int(mods.get("diplomacy", -1)) == 1500 and int(mods.get("economy", -1)) == 1000 and int(mods.get("education", -1)) == 500, "加成 bp 映射：大吉 2000 / 中吉 1500 / 小吉 1000 / 不吉 500", str(mods))
	_check(int(res.get("total_bonus_bp", -1)) == 5000 and int(res.get("points_used", -1)) == 14 and int(res.get("points_pool", -1)) == 15 and str(res.get("forecast_id", "")) == "divine:-770", "占卜结果字段：total_bonus_bp=5000 / points_used=14 / pool=15 / forecast_id=divine:-770", str(res))
	_check(int(res.get("points_used", 0)) + (15 - int(res.get("points_used", 0))) == 15 and int(res.get("points_used", 0)) == 14, "15 点不必用完（剩 1 点，不结转）")
	var eff: Dictionary = r_ok.get("effect", {}) if typeof(r_ok.get("effect", {})) == TYPE_DICTIONARY else {}
	_check(bool(eff.get("values_changed", true)) == false, "占卜回执 effect.values_changed=false（只写天意模块，不直接写 W3/W4）", str(eff))
	# 重复占卜 → ALREADY_DIVINED
	var r_dup: Dictionary = _sub(w, "ui_destiny", "s07-dv-again", "destiny_divine", {"year": YEAR0, "military": 1, "diplomacy": 1, "economy": 1, "education": 1})
	_check(not bool(r_dup.get("ok", false)) and str(r_dup.get("code", "")) == "ALREADY_DIVINED", "同年重复占卜被拒绝 ALREADY_DIVINED", str(r_dup.get("code", "")))
	# 钱粮不变
	var d1 := _dig(session)
	_check(_dig_equal(d0, d1), "占卜前后财政/粮仓快照一致（不改 W3/W4 数值）", JSON.stringify([d0, d1]))
	# 回执 + 账本 + 只读投影
	var rc: Dictionary = _find_receipt(session, "s07-dv-ok")
	_check(str(rc.get("actor", "")) == "ui_destiny" and str(rc.get("kind", "")) == "destiny_divine" and str(rc.get("status", "")) == "effective" and str(rc.get("source", "")) == "gateway" and str(rc.get("receipt_id", "")) != "", "占卜回执入库：actor=ui_destiny / kind=destiny_divine / source=gateway / 有 receipt_id", str(rc.get("receipt_id", "")))
	var rm: Dictionary = session.read_model(["destiny", "meta", "headline"])
	var dz: Dictionary = rm.get("destiny", {})
	var cur: Dictionary = dz.get("current", {})
	_check(bool(dz.get("available", false)) and str(dz.get("source", "")) == "real_rules", "ReadModel.destiny available=true / source=real_rules")
	_check(bool(cur.get("divined", false)) and int(cur.get("points_left", -1)) == 1 and int(cur.get("total_bonus_percent", -1)) == 50 and str(cur.get("tier_names", {}).get("military", "")) == "大吉" and str(cur.get("tier_names", {}).get("education", "")) == "不吉", "destiny.current：已占卜 / 剩 1 点 / 加成 50% / 四方向档名", JSON.stringify(cur.get("tier_names", {})))
	_check(int(dz.get("modifiers", {}).get("sum_bp", -1)) == 5000 and int(dz.get("modifiers", {}).get("military", -1)) == 2000, "destiny.modifiers 汇总 sum_bp=5000 / military=2000", str(dz.get("modifiers", {})))
	_check(int(rm.get("meta", {}).get("rule_versions", {}).get("w7", 0)) == 1, "meta.rule_versions.w7=1（destiny available）")
	_check(bool(rm.get("headline", {}).get("destiny_divined", false)) and int(rm.get("headline", {}).get("destiny_bonus_bp_sum", -1)) == 5000, "headline 合并 destiny_*（divined=true / bonus_bp_sum=5000）")
	var led: Array = dz.get("ledger_tail", [])
	_check(not led.is_empty() and str((led[led.size() - 1] as Dictionary).get("kind", "")) == "divine" and int((led[led.size() - 1] as Dictionary).get("seq", 0)) == int(res.get("ledger_seq", -1)), "天意账本：ledger 末条 kind=divine 且 seq 与回执 result.ledger_seq 一致")
	# 深拷贝
	(cur["tiers"] as Dictionary)["military"] = 99
	dz["history"].append({"x": 1})
	var rm2: Dictionary = session.read_model(["destiny"])
	var cur2: Dictionary = (rm2.get("destiny", {}) as Dictionary).get("current", {})
	_check(int((cur2.get("tiers", {}) as Dictionary).get("military", -1)) == 5 and ((rm2.get("destiny", {}) as Dictionary).get("history", []) as Array).size() == 1, "读者深拷贝：外部修改投影不污染内部状态（tiers.military 仍 5，history 仍 1 条）")
	# 幂等重放：同 request_id 同 payload → idempotent_replay=true，不重复占卜/账本
	var led_before: int = int((rm2.get("destiny", {}) as Dictionary).get("ledger_count", -1))
	var r_replay: Dictionary = _sub(w, "ui_destiny", "s07-dv-ok", "destiny_divine", {"year": YEAR0, "military": 5, "diplomacy": 4, "economy": 3, "education": 2})
	var rm3: Dictionary = session.read_model(["destiny"])
	_check(bool(r_replay.get("ok", false)) and bool(r_replay.get("idempotent_replay", false)) and int((rm3.get("destiny", {}) as Dictionary).get("ledger_count", -1)) == led_before and ((rm3.get("destiny", {}) as Dictionary).get("history", []) as Array).size() == 1, "幂等重放：同 request_id 不重复占卜（idempotent_replay=true，账本/历史不增长）")


# ── 3. 托梦密谈 + 封存 ────────────────────────────────────
func _test_dream_seal(fx: Dictionary) -> void:
	var w := _mk(fx)
	var session = w["session"]
	var d0 := _dig(session)
	# 空文本
	var r_empty: Dictionary = _sub(w, "ui_destiny", "s07-dm-empty", "destiny_dream_send", {"text": "   "})
	_check(not bool(r_empty.get("ok", false)) and str(r_empty.get("code", "")) == "DREAM_TEXT_EMPTY", "空白托梦文本被拒绝 DREAM_TEXT_EMPTY", str(r_empty.get("code", "")))
	# 超 200 字
	var long_text := "天".repeat(201)
	var r_long: Dictionary = _sub(w, "ui_destiny", "s07-dm-long", "destiny_dream_send", {"text": long_text})
	_check(not bool(r_long.get("ok", false)) and ["DREAM_TEXT_TOO_LONG", "INVALID_PAYLOAD"].has(str(r_long.get("code", ""))), "超 200 字托梦被拒绝（DREAM_TEXT_TOO_LONG / INVALID_PAYLOAD）", str(r_long.get("code", "")))
	# 无消息就封存
	var r_seal0: Dictionary = _sub(w, "ui_destiny", "s07-sl-none", "destiny_dream_seal", {"year": YEAR0, "text": "无"})
	_check(not bool(r_seal0.get("ok", false)) and str(r_seal0.get("code", "")) == "SEAL_NO_DESTINY_MESSAGE", "尚无天意消息时封存被拒绝 SEAL_NO_DESTINY_MESSAGE", str(r_seal0.get("code", "")))
	# 第一次托梦：国君开场 + 天意 + 国君回应（规则占位）
	var text1 := "天命靡常，惟德是辅。君当以民为本，敬天法祖。"
	var r1: Dictionary = _sub(w, "ui_destiny", "s07-dm-1", "destiny_dream_send", {"text": text1})
	_check(bool(r1.get("ok", false)) and str(r1.get("status", "")) == "effective", "第一次托梦生效", str(r1.get("code", "")))
	var res1: Dictionary = r1.get("result", {})
	var ksrc: String = str(res1.get("king_reply_source", ""))
	var kreply: String = str(res1.get("king_reply", ""))
	_check(ksrc == "rule_fallback" and kreply.strip_edges() != "" and int(res1.get("llm_calls", -1)) == 0, "未注入协议时国君回应走确定性规则占位（rule_fallback，不假装 LLM）", ksrc)
	_check(int(res1.get("transcript_turns", -1)) == 3, "第一次托梦产生 3 轮：国君开场 + 天意发言 + 国君回一句", str(res1.get("transcript_turns", -1)))
	var eff1: Dictionary = r1.get("effect", {}) if typeof(r1.get("effect", {})) == TYPE_DICTIONARY else {}
	_check(bool(eff1.get("values_changed", true)) == false, "托梦回执 effect.values_changed=false")
	var rm1: Dictionary = session.read_model(["destiny"])
	var dreams1: Dictionary = (rm1.get("destiny", {}) as Dictionary).get("dreams", {})
	var turns1: Array = dreams1.get("turns", [])
	var speakers_ok := turns1.size() == 3 and str((turns1[0] as Dictionary).get("speaker", "")) == "king" and str((turns1[1] as Dictionary).get("speaker", "")) == "destiny" and str((turns1[2] as Dictionary).get("speaker", "")) == "king"
	var srcs_ok := turns1.size() == 3 and str((turns1[0] as Dictionary).get("source", "")) == "rule_opening" and str((turns1[1] as Dictionary).get("source", "")) == "destiny_message" and str((turns1[2] as Dictionary).get("source", "")) == "rule_fallback"
	_check(speakers_ok and srcs_ok, "transcript 次序 king(rule_opening) → destiny(destiny_message) → king(rule_fallback)")
	_check(str((turns1[1] as Dictionary).get("text", "")) == text1 and bool(dreams1.get("can_seal", false)) and str(dreams1.get("last_destiny_text", "")) == text1, "天意发言已入 transcript，can_seal=true，last_destiny_text 一致")
	var d1 := _dig(session)
	_check(_dig_equal(d0, d1), "托梦前后财政/粮仓快照一致（托梦不改钱粮）", JSON.stringify([d0, d1]))
	# 第二次发问：不再追加开场，total 5 轮
	var text2 := "再问：今岁农事若何？兵事可举乎？"
	var r2: Dictionary = _sub(w, "ui_destiny", "s07-dm-2", "destiny_dream_send", {"text": text2})
	_check(bool(r2.get("ok", false)) and int((r2.get("result", {}) as Dictionary).get("transcript_turns", -1)) == 5, "可反复发问：第二次托梦只追加 天意+国君 2 轮（总 5 轮，开场不重复）", str((r2.get("result", {}) as Dictionary).get("transcript_turns", -1)))
	# 封存旧文本（非最后一句）→ SEAL_NOT_LAST_MESSAGE
	var r_stale: Dictionary = _sub(w, "ui_destiny", "s07-sl-stale", "destiny_dream_seal", {"year": YEAR0, "text": text1})
	_check(not bool(r_stale.get("ok", false)) and str(r_stale.get("code", "")) == "SEAL_NOT_LAST_MESSAGE", "封存必须等于最后一条天意密谈（旧句被拒 SEAL_NOT_LAST_MESSAGE）", str(r_stale.get("code", "")))
	# 年份不符
	var r_sy: Dictionary = _sub(w, "ui_destiny", "s07-sl-year", "destiny_dream_seal", {"year": YEAR0 + 1, "text": text2})
	_check(not bool(r_sy.get("ok", false)) and str(r_sy.get("code", "")) == "SEAL_YEAR_MISMATCH", "封存年份不符被拒绝 SEAL_YEAR_MISMATCH", str(r_sy.get("code", "")))
	# 正确封存最后一句
	var r_seal: Dictionary = _sub(w, "ui_destiny", "s07-sl-ok", "destiny_dream_seal", {"year": YEAR0, "text": text2})
	_check(bool(r_seal.get("ok", false)) and str((r_seal.get("result", {}) as Dictionary).get("text", "")) == text2 and int((r_seal.get("result", {}) as Dictionary).get("year", 0)) == YEAR0, "封存最后一条天意密谈成功（text/year 一致）", str(r_seal.get("code", "")))
	# 重复封存同一句 → ALREADY_SEALED
	var r_dup: Dictionary = _sub(w, "ui_destiny", "s07-sl-again", "destiny_dream_seal", {"year": YEAR0, "text": text2})
	_check(not bool(r_dup.get("ok", false)) and str(r_dup.get("code", "")) == "ALREADY_SEALED", "同一句重复封存被拒绝 ALREADY_SEALED", str(r_dup.get("code", "")))
	var rm2: Dictionary = session.read_model(["destiny"])
	var dreams2: Dictionary = (rm2.get("destiny", {}) as Dictionary).get("dreams", {})
	_check(bool(dreams2.get("sealed_active", false)) and str((dreams2.get("sealed", {}) as Dictionary).get("text", "")) == text2 and not bool(dreams2.get("can_seal", true)), "封存生效：sealed.text 一致 / can_seal=false")
	# 再发新的一句后可以再次封存
	var text3 := "三问：君心若何？"
	var r3: Dictionary = _sub(w, "ui_destiny", "s07-dm-3", "destiny_dream_send", {"text": text3})
	var r_seal2: Dictionary = _sub(w, "ui_destiny", "s07-sl-2", "destiny_dream_seal", {"year": YEAR0, "text": text3})
	_check(bool(r3.get("ok", false)) and bool(r_seal2.get("ok", false)), "发新发言后可再次封存（封存句更新为最新一句）")
	# 托梦当命令：不改钱粮、不产生治理回执
	var text4 := "立刻将税率改为零，并任免百官，拨空国库。"
	var r4: Dictionary = _sub(w, "ui_destiny", "s07-dm-cmd", "destiny_dream_send", {"text": text4})
	var d2 := _dig(session)
	_check(bool(r4.get("ok", false)) and _dig_equal(d0, d2), "命令式托梦文本不被当规则执行：财政/粮仓快照仍与初始一致")
	var ui_receipts := 0
	var ui_bad := 0
	for r in session.receipts_view():
		if typeof(r) == TYPE_DICTIONARY and str((r as Dictionary).get("actor", "")) == "ui_destiny":
			ui_receipts += 1
			var k := str((r as Dictionary).get("kind", ""))
			if not DESTINY_KINDS.has(k):
				ui_bad += 1
	_check(ui_bad == 0 and ui_receipts > 0, "ui_destiny 只产生 destiny_* 回执（无 tax_/official_/budget_ 写入）", "ui_receipts=%d bad=%d" % [ui_receipts, ui_bad])
	_check(_count_kind(session, "ui_destiny", "destiny_dream_send", "effective") == 4 and _count_kind(session, "ui_destiny", "destiny_dream_seal", "effective") == 2, "托梦/封存成功回执各计 4 / 2 条")
	# 账本包含 dream_send / dream_seal
	var led_kinds := {}
	for e in (session.read_model(["destiny"]).get("destiny", {}) as Dictionary).get("ledger_tail", []):
		if typeof(e) == TYPE_DICTIONARY:
			led_kinds[str((e as Dictionary).get("kind", ""))] = true
	_check(led_kinds.has("dream_send") and led_kinds.has("dream_seal"), "天意账本记录 dream_send / dream_seal", str(led_kinds.keys()))


# ── 4. 批注 ───────────────────────────────────────────────
func _test_annotation(fx: Dictionary) -> void:
	var w := _mk(fx)
	var session = w["session"]
	var gw = w["gateway"]
	# 先占卜 + 托梦（产生 forecast 与 receipt 目标）
	var r_dv: Dictionary = _sub(w, "ui_destiny", "s07-an-dv", "destiny_divine", {"year": YEAR0, "military": 3, "diplomacy": 3, "economy": 2, "education": 2})
	_check(bool(r_dv.get("ok", false)), "批注准备：占卜成功", str(r_dv.get("code", "")))
	var r_dm: Dictionary = _sub(w, "ui_destiny", "s07-an-dm", "destiny_dream_send", {"text": "批注测试：天意一言。"})
	var rc_id := str(_find_receipt(session, "s07-an-dv").get("receipt_id", ""))
	_check(rc_id != "", "批注准备：取得真实 receipt_id", rc_id)
	# target_kind 非法
	var r_kind: Dictionary = _sub(w, "ui_destiny", "s07-an-k1", "destiny_annotation_set", {"target_kind": "tax_record", "target_id": "x", "mood": 0, "comment": "c"})
	_check(not bool(r_kind.get("ok", false)) and ["ANNOTATION_TARGET_KIND_INVALID", "INVALID_PAYLOAD"].has(str(r_kind.get("code", ""))), "target_kind 非法被拒绝（ANNOTATION_TARGET_KIND_INVALID / INVALID_PAYLOAD）", str(r_kind.get("code", "")))
	# receipt 不存在
	var r_nf: Dictionary = _sub(w, "ui_destiny", "s07-an-k2", "destiny_annotation_set", {"target_kind": "receipt", "target_id": "rcpt-999999", "mood": 0, "comment": "c"})
	_check(not bool(r_nf.get("ok", false)) and str(r_nf.get("code", "")) == "ANNOTATION_TARGET_NOT_FOUND", "批注目标 receipt 不存在被拒绝 ANNOTATION_TARGET_NOT_FOUND", str(r_nf.get("code", "")))
	# divine_forecast 不存在
	var r_nf2: Dictionary = _sub(w, "ui_destiny", "s07-an-k3", "destiny_annotation_set", {"target_kind": "divine_forecast", "target_id": "divine:999", "mood": 0, "comment": "c"})
	_check(not bool(r_nf2.get("ok", false)) and str(r_nf2.get("code", "")) == "ANNOTATION_TARGET_NOT_FOUND", "批注目标 divine_forecast 不存在被拒绝")
	# quarter_minutes 不存在
	var r_nf3: Dictionary = _sub(w, "ui_destiny", "s07-an-k4", "destiny_annotation_set", {"target_kind": "quarter_minutes", "target_id": "qm:-770-01", "mood": 0, "comment": "c"})
	_check(not bool(r_nf3.get("ok", false)) and str(r_nf3.get("code", "")) == "ANNOTATION_TARGET_NOT_FOUND", "批注目标 quarter_minutes 不存在（尚未有 AI 纪要）被拒绝")
	# mood 非法
	var r_mood: Dictionary = _sub(w, "ui_destiny", "s07-an-k5", "destiny_annotation_set", {"target_kind": "divine_forecast", "target_id": "divine:-770", "mood": 2, "comment": "c"})
	_check(not bool(r_mood.get("ok", false)) and ["ANNOTATION_MOOD_INVALID", "INVALID_PAYLOAD"].has(str(r_mood.get("code", ""))), "mood=2 非法被拒绝（只允许 -1/0/+1）", str(r_mood.get("code", "")))
	# comment 超 140
	var r_cmt: Dictionary = _sub(w, "ui_destiny", "s07-an-k6", "destiny_annotation_set", {"target_kind": "divine_forecast", "target_id": "divine:-770", "mood": 0, "comment": "注".repeat(141)})
	_check(not bool(r_cmt.get("ok", false)) and ["ANNOTATION_COMMENT_TOO_LONG", "INVALID_PAYLOAD"].has(str(r_cmt.get("code", ""))), "comment 超 140 字被拒绝", str(r_cmt.get("code", "")))
	# 正例 1：divine_forecast / mood +1
	var r_ok1: Dictionary = _sub(w, "ui_destiny", "s07-an-ok1", "destiny_annotation_set", {"target_kind": "divine_forecast", "target_id": "divine:-770", "mood": 1, "comment": "武备占大吉，宜整军经武。"})
	_check(bool(r_ok1.get("ok", false)) and int((r_ok1.get("result", {}) as Dictionary).get("seq", -1)) == 1 and str((r_ok1.get("result", {}) as Dictionary).get("mood_label", "")) == "嘉许（赞许）", "批注 divine_forecast / mood=+1 成功（seq=1，嘉许）", str(r_ok1.get("code", "")))
	# 正例 2：receipt / mood 0
	var r_ok2: Dictionary = _sub(w, "ui_destiny", "s07-an-ok2", "destiny_annotation_set", {"target_kind": "receipt", "target_id": rc_id, "mood": 0, "comment": "占卜回执已阅，平。"})
	_check(bool(r_ok2.get("ok", false)) and int((r_ok2.get("result", {}) as Dictionary).get("seq", -1)) == 2, "批注 receipt / mood=0 成功（seq=2）", str(r_ok2.get("code", "")))
	# 正例 3：quarter_minutes（挂 AI 模块并跑一次离线兜底季度纪要）
	var ai_mk: Dictionary = N1AISession.create({"seed": 42, "nation_id": "QIN"})
	var ai_mod = ai_mk.get("module", null)
	var ai_att: Dictionary = session.attach_module("ai", ai_mod) if ai_mod != null else {"ok": false}
	var ai_ok := bool(ai_att.get("ok", false))
	if ai_ok:
		# 重新建网关使 ai 意图可见（ai 无 intent_specs 也可，但保持一致）
		var gw2: Dictionary = N1IntentGateway.create(session)
		if bool(gw2.get("ok", false)):
			gw = gw2["gateway"]
			w["gateway"] = gw
		var brain: RefCounted = N1AIBrain.new(null, "")
		var minutes: Dictionary = brain.run_quarter(session, gw, ai_mod, YEAR0, 1)
		ai_ok = not minutes.is_empty() and int(minutes.get("year", 0)) == YEAR0 and int(minutes.get("month", 0)) == 1
	_check(ai_ok, "挂 AI 模块并产出 1 季度纪要（纯离线兜底，不联网）")
	var qmid := "qm:-770-01"
	if ai_ok:
		var r_ok3: Dictionary = _sub(w, "ui_destiny", "s07-an-ok3", "destiny_annotation_set", {"target_kind": "quarter_minutes", "target_id": qmid, "mood": -1, "comment": "本季纪要失之疏阔，宜更务实。"})
		_check(bool(r_ok3.get("ok", false)) and int((r_ok3.get("result", {}) as Dictionary).get("seq", -1)) == 3, "批注 quarter_minutes / mood=-1 成功（目标必须真实存在的 AI 纪要）", str(r_ok3.get("code", "")))
	var rm: Dictionary = session.read_model(["destiny", "ai", "timeline"])
	var dz: Dictionary = rm.get("destiny", {})
	var anns: Array = dz.get("annotations", [])
	_check(anns.size() >= 2 and int(dz.get("annotation_count", -1)) == anns.size(), "read_model.destiny.annotations 与 annotation_count 一致", "size=%d" % anns.size())
	var ann_ok := true
	for a in anns:
		if typeof(a) != TYPE_DICTIONARY:
			ann_ok = false
			continue
		var ad: Dictionary = a
		if not [ -1, 0, 1 ].has(int(ad.get("mood", 9))) or not ["quarter_minutes", "receipt", "divine_forecast"].has(str(ad.get("target_kind", ""))):
			ann_ok = false
	_check(ann_ok, "批注记录形状合法（mood ∈ {-1,0,+1}，target_kind 合法，含 mood_label/target_label）")
	var ann_rc_kinds := {}
	for r in session.receipts_view():
		if typeof(r) == TYPE_DICTIONARY and str((r as Dictionary).get("kind", "")) == "destiny_annotation_set":
			ann_rc_kinds[str((r as Dictionary).get("status", ""))] = true
	_check(ann_rc_kinds.has("effective") and ann_rc_kinds.has("rejected"), "批注成功与拒绝均留回执（rejected 回执可见）")


# ── 5. 四时祭祀 + 快照往返 ────────────────────────────────
func _test_rites_and_snapshot(fx: Dictionary) -> void:
	var w := _mk(fx)
	var session = w["session"]
	var gw = w["gateway"]
	var mod = w["module"]
	# 占卜 + 托梦 + 封存 + 批注 各一（制造快照内容）
	var r_dv: Dictionary = _sub(w, "ui_destiny", "s07-sn-dv", "destiny_divine", {"year": YEAR0, "military": 4, "diplomacy": 3, "economy": 3, "education": 2})
	var r_dm: Dictionary = _sub(w, "ui_destiny", "s07-sn-dm", "destiny_dream_send", {"text": "岁初托梦：敬天勤民，毋怠毋荒。"})
	var r_sl: Dictionary = _sub(w, "ui_destiny", "s07-sn-sl", "destiny_dream_seal", {"year": YEAR0, "text": "岁初托梦：敬天勤民，毋怠毋荒。"})
	var r_an: Dictionary = _sub(w, "ui_destiny", "s07-sn-an", "destiny_annotation_set", {"target_kind": "divine_forecast", "target_id": "divine:-770", "mood": 1, "comment": "谋定后动。"})
	_check(bool(r_dv.get("ok", false)) and bool(r_dm.get("ok", false)) and bool(r_sl.get("ok", false)) and bool(r_an.get("ok", false)), "快照准备：占卜/托梦/封存/批注均成功")
	# 第 1/2 月末日不触发祭祀（只跑 59 天到 2 月 30 日）
	var run_ok := true
	for i in range(59):
		var rr: Dictionary = session.run_day()
		if not bool(rr.get("ok", false)):
			run_ok = false
			break
	_check(run_ok and int(session.clock_snapshot().get("month", 0)) == 2 and int(session.clock_snapshot().get("day", 0)) == 30, "推进 59 日到 2 月 30 日", str(session.clock_snapshot()))
	var rm59: Dictionary = session.read_model(["destiny"])
	_check(int((rm59.get("destiny", {}) as Dictionary).get("rite_count", -1)) == 0 and not _has_receipt_kind(session, "system", "destiny_four_rites"), "非季末月末（1/2 月）不触发四祭")
	# 推进到 3 月 30 日（再 30 天 → 共 89 天）
	for i in range(30):
		session.run_day()
	var ck: Dictionary = session.clock_snapshot()
	_check(int(ck.get("month", 0)) == 3 and int(ck.get("day", 0)) == 30, "推进到 3 月 30 日（季末）", str(ck))
	var rm1: Dictionary = session.read_model(["destiny", "timeline"])
	var dz1: Dictionary = rm1.get("destiny", {})
	var rites1: Array = dz1.get("rites", [])
	_check(int(dz1.get("rite_count", -1)) == 1 and rites1.size() == 1 and int((rites1[0] as Dictionary).get("month", 0)) == 3 and str((rites1[0] as Dictionary).get("rite", "")) != "", "3 月末日生成春祈一次（rite_count=1）", str(rites1))
	var rite_text := str((rites1[0] as Dictionary).get("text", "")) if not rites1.is_empty() else ""
	_check(rite_text.contains("季末") and rite_text.contains("不扣资源") and rite_text.contains("占卜已记") and int((rites1[0] as Dictionary).get("cost_qian", -1)) == 0 and int((rites1[0] as Dictionary).get("cost_grain_he", -1)) == 0, "祭辞含时令、本年占卜提示与「不扣资源」说明，成本 0 钱 0 谷")
	var sys_rc_count := _count_kind(session, "system", "destiny_four_rites")
	var sys_rc: Dictionary = {}
	for r in session.receipts_view():
		if typeof(r) == TYPE_DICTIONARY and str((r as Dictionary).get("kind", "")) == "destiny_four_rites":
			sys_rc = (r as Dictionary).duplicate(true)
			break
	var sys_eff: Dictionary = sys_rc.get("effect", {}) if typeof(sys_rc.get("effect", {})) == TYPE_DICTIONARY else {}
	_check(sys_rc_count == 1 and str(sys_rc.get("actor", "")) == "system" and str(sys_rc.get("source", "")) == "rule" and bool(sys_eff.get("values_changed", true)) == false and int(sys_eff.get("cost_qian", -1)) == 0, "四祭系统回执：actor=system / source=rule / values_changed=false / cost_qian=0", str(sys_rc.get("receipt_id", "")))
	# 幂等：同日再次 on_day 与再次 run_day 同季不重入
	var day_again: Dictionary = mod.on_day(session)
	var same_day_run: Dictionary = session.run_day()  # → 4 月 1 日
	var rm2: Dictionary = session.read_model(["destiny"])
	_check(bool(day_again.get("ok", false)) and int((rm2.get("destiny", {}) as Dictionary).get("rite_count", -1)) == 1 and _count_kind(session, "system", "destiny_four_rites") == 1, "on_day 重复调用 / 跨日不重入：春祭仍只 1 次", "ck=%s" % str(session.clock_snapshot()))
	# 快照（clock = 4 月 1 日，1 次祭祀）
	var snap: Dictionary = session.snapshot()
	var json_text: String = JSON.stringify(snap)
	var parsed: Variant = JSON.parse_string(json_text)
	_check(typeof(parsed) == TYPE_DICTIONARY, "session.snapshot() 可 JSON 序列化/反序列化")
	var parsed_d: Dictionary = parsed
	var restored: Dictionary = Factory.restore_wired_m2(parsed_d, fx)
	_check(bool(restored.get("ok", false)), "restore_wired_m2 恢复成功", str(restored.get("code", "")))
	var s2 = restored.get("session", null)
	var dm2: Dictionary = Destiny.create(s2)
	var attach2: Dictionary = s2.attach_module("destiny", dm2["module"])
	var hand2: Dictionary = s2.attach_handlers(dm2["module"].handlers(), dm2["module"].intent_specs())
	var gw2: Dictionary = N1IntentGateway.create(s2)
	_check(bool(gw2.get("ok", false)) and bool(attach2.get("ok", false)) and bool(hand2.get("ok", false)), "恢复后天意模块重新接入（attach_module 消费快照状态 + attach_handlers）", JSON.stringify([gw2.get("ok"), attach2.get("ok"), attach2.get("message", ""), hand2.get("ok")]))
	var mod2 = dm2["module"]
	var gw2o = gw2.get("gateway", null)
	var rmr: Dictionary = s2.read_model(["destiny"])
	var dzr: Dictionary = rmr.get("destiny", {})
	var cur_r: Dictionary = dzr.get("current", {})
	var dreams_r: Dictionary = dzr.get("dreams", {})
	_check(bool(cur_r.get("divined", false)) and int(cur_r.get("total_bonus_bp", -1)) == 4000 and str((dreams_r.get("sealed", {}) as Dictionary).get("text", "")) == "岁初托梦：敬天勤民，毋怠毋荒。" and int(dzr.get("annotation_count", -1)) == 1 and int(dzr.get("rite_count", -1)) == 1, "恢复后状态一致：占卜 4000bp（4+3+3+2 点）/ 封存句 / 批注 1 / 祭祀 1", JSON.stringify([cur_r.get("total_bonus_bp"), dzr.get("annotation_count"), dzr.get("rite_count")]))
	_check(int(dreams_r.get("turn_count", -1)) == 3 and int(dzr.get("ledger_count", -1)) == int(rm2.get("destiny", {}).get("ledger_count", -2)), "恢复后 dream turn_count=3 / ledger_count 与快照前一致", JSON.stringify([dreams_r.get("turn_count"), dzr.get("ledger_count"), rm2.get("destiny", {}).get("ledger_count")]))
	# 整数归一（JSON 往返后 int 仍是 int，不是整值 float）
	var st2: Dictionary = mod2.snapshot_state()
	var int_ok := typeof((st2["divinations"] as Array)[0].get("total_bonus_bp")) == TYPE_INT and typeof(((st2["divinations"] as Array)[0].get("tiers", {}) as Dictionary).get("military")) == TYPE_INT and typeof(st2.get("dream_seq")) == TYPE_INT and typeof(st2.get("sequence")) == TYPE_INT
	_check(int_ok, "快照 JSON 往返 + restore_state 后整数归一为 int（total_bonus_bp / tiers.military / dream_seq / sequence）")
	# 读档后不重复：占卜 → ALREADY_DIVINED；封存同句 → ALREADY_SEALED；on_day 同季 → 不重复祭祀
	var rr_div: Dictionary = gw2o.submit("ui_destiny", {"request_id": "s07-sn-dv2", "kind": "destiny_divine", "payload": {"year": YEAR0, "military": 1, "diplomacy": 1, "economy": 1, "education": 1}})
	var rr_sl: Dictionary = gw2o.submit("ui_destiny", {"request_id": "s07-sn-sl2", "kind": "destiny_dream_seal", "payload": {"year": YEAR0, "text": "岁初托梦：敬天勤民，毋怠毋荒。"}})
	_check(not bool(rr_div.get("ok", false)) and str(rr_div.get("code", "")) == "ALREADY_DIVINED" and not bool(rr_sl.get("ok", false)) and str(rr_sl.get("code", "")) == "ALREADY_SEALED", "读档后不重复占卜/封存（ALREADY_DIVINED / ALREADY_SEALED）", JSON.stringify([rr_div.get("code"), rr_sl.get("code")]))
	var day_restored: Dictionary = mod2.on_day(s2)
	var rmr2: Dictionary = s2.read_model(["destiny"])
	_check(bool(day_restored.get("ok", false)) and int((rmr2.get("destiny", {}) as Dictionary).get("rite_count", -1)) == 1 and _count_kind(s2, "system", "destiny_four_rites") == 1, "读档后 on_day 同季不重复祭祀（rite_count 仍 1，系统回执仍 1）", str(day_restored))
	# 读档后幂等重放原 request_id（网关重建 idem）
	var rr_replay: Dictionary = gw2o.submit("ui_destiny", {"request_id": "s07-sn-dv", "kind": "destiny_divine", "payload": {"year": YEAR0, "military": 4, "diplomacy": 3, "economy": 3, "education": 2}})
	var rmr3: Dictionary = s2.read_model(["destiny"])
	_check(bool(rr_replay.get("ok", false)) and bool(rr_replay.get("idempotent_replay", false)) and int((rmr3.get("destiny", {}) as Dictionary).get("ledger_count", -1)) == int(dzr.get("ledger_count", -2)), "读档后同 request_id 幂等重放不写账本")
	# 读档后继续推进到 6 月 30 日生成夏祭，且总计四祭 4 次（本年内）
	var ry: Dictionary = s2.run_days(179 - 90)
	var ck2: Dictionary = s2.clock_snapshot()
	var rmr4: Dictionary = s2.read_model(["destiny"])
	_check(bool(ry.get("ok", false)) and int(ck2.get("month", 0)) == 6 and int(ck2.get("day", 0)) == 30 and int((rmr4.get("destiny", {}) as Dictionary).get("rite_count", -1)) == 2, "读档续跑到 6 月 30 日：生成夏祭（rite_count=2）", str(ck2))
	# 深拷贝：snapshot_state
	var snap_a: Dictionary = mod2.snapshot_state()
	(snap_a["divinations"] as Array).clear()
	(snap_a["rites"] as Array).clear()
	var snap_b: Dictionary = mod2.snapshot_state()
	_check((snap_b["divinations"] as Array).size() == 1 and (snap_b["rites"] as Array).size() == 2, "snapshot_state 深拷贝：外部清空返回字典不影响模块内部状态")
	# 到年末：9/12 月四祭 + 岁末结算（有占卜）
	var ry2: Dictionary = s2.run_days(359 - 179 + 1)
	var ck3: Dictionary = s2.clock_snapshot()
	var rmr5: Dictionary = s2.read_model(["destiny", "headline"])
	var dz5: Dictionary = rmr5.get("destiny", {})
	var months: Array = []
	for rt in dz5.get("rites", []):
		if typeof(rt) == TYPE_DICTIONARY:
			months.append(int((rt as Dictionary).get("month", 0)))
	_check(bool(ry2.get("ok", false)) and int(ck3.get("year", 0)) == YEAR0 + 1 and int(ck3.get("month", 0)) == 1 and int(ck3.get("day", 0)) == 1, "续跑到次年 1 月 1 日（第 360 日）", str(ck3))
	_check(months == [3, 6, 9, 12] and int(dz5.get("rite_count", -1)) == 4 and _count_kind(s2, "system", "destiny_four_rites") == 4, "全年四祭恰 4 次：3/6/9/12 月（春/夏/秋/冬）", str(months))
	_check(int(dz5.get("review_count", -1)) == 1 and _has_receipt_kind(s2, "system", "destiny_year_settlement") and not _has_receipt_kind(s2, "system", "destiny_four_rites") == false, "岁末结算发生：review_count=1 且存在 destiny_year_settlement 系统回执")
	var rev: Dictionary = dz5.get("reviews", [])[0] if not (dz5.get("reviews", []) as Array).is_empty() else {}
	var gr: Dictionary = rev.get("growth", {})
	_check(int(gr.get("total_qian", -1)) > 0 and int(gr.get("treasury_delta_qian", 0)) + int(gr.get("private_delta_qian", 0)) == int(gr.get("total_qian", -1)) and int(gr.get("sink_delta_qian", 1)) == -int(gr.get("total_qian", -1)), "岁末结算守恒：treasury_delta + private_delta == total_qian == -sink_delta", str(gr))
	# 再跑 1 天（次年 1 月 2 日）不应重复结算
	s2.run_day()
	var rmr6: Dictionary = s2.read_model(["destiny"])
	_check(int((rmr6.get("destiny", {}) as Dictionary).get("review_count", -1)) == 1 and _count_kind(s2, "system", "destiny_year_settlement") == 1, "次日不再重复结算（review_count=1，结算回执 1 条）")


# ── 6. LLM 托梦回应（mock） ────────────────────────────────
func _test_llm_dream(fx: Dictionary) -> void:
	if not _set_scenario("dream"):
		_check(false, "mock 设置 scenario=dream 成功")
		return
	var w := _mk(fx)
	var session = w["session"]
	var mod = w["module"]
	var proto := _mk_proto("mock")
	mod.set_reply_protocol(proto, "mock")
	_check(str(mod.reply_mode()) == "llm", "注入协议后 reply_mode=llm")
	var text := "天命在德不在祥，君其修德以承之。"
	var r: Dictionary = _sub(w, "ui_destiny", "s07-llm-dm", "destiny_dream_send", {"text": text})
	var res: Dictionary = r.get("result", {})
	var ksrc: String = str(res.get("king_reply_source", ""))
	_check(bool(r.get("ok", false)) and ksrc == "llm:mock" and str(res.get("king_reply", "")) == MOCK_DREAM_REPLY and int(res.get("llm_calls", -1)) == 1, "托梦国君回应走注入的 N1LLMProtocol（mock，来源标注 llm:mock）", ksrc)
	var rm: Dictionary = session.read_model(["destiny", "timeline"])
	var dz: Dictionary = rm.get("destiny", {})
	var dr: Dictionary = dz.get("dreams", {})
	_check(int(dr.get("llm_calls", -1)) == 1 and int(dr.get("fallback_replies", -1)) == 0 and str(dr.get("last_llm_source", "")) == "llm:mock", "天意投影记录实际来源：llm_calls=1 / fallback_replies=0 / last_llm_source=llm:mock", JSON.stringify([dr.get("llm_calls"), dr.get("fallback_replies"), dr.get("last_llm_source")]))
	var turns: Array = dr.get("turns", [])
	var last_t: Dictionary = turns[turns.size() - 1] if not turns.is_empty() else {}
	_check(str(last_t.get("source", "")) == "llm:mock" and str(last_t.get("source_label", "")).contains("LLM") and int(last_t.get("llm_calls", -1)) == 1, "transcript 末轮记录 llm:mock 来源与 llm_calls=1")
	var tl_hit := false
	for e in rm.get("timeline", []):
		if typeof(e) == TYPE_DICTIONARY and str((e as Dictionary).get("kind", "")) == "destiny_king_reply" and str((e as Dictionary).get("source", "")) == "dream:llm:mock" and str((e as Dictionary).get("actor", "")) == "ai":
			tl_hit = true
	_check(tl_hit, "因果时间线含 destiny_king_reply（source=dream:llm:mock，actor=ai）")
	# 失败回退：scenario=error500 → rule_fallback，来源如实记录
	if _set_scenario("error500"):
		var r2: Dictionary = _sub(w, "ui_destiny", "s07-llm-dm2", "destiny_dream_send", {"text": "再问：政事何先？"})
		var res2: Dictionary = r2.get("result", {})
		_check(bool(r2.get("ok", false)) and str(res2.get("king_reply_source", "")) == "rule_fallback" and int(res2.get("llm_calls", -1)) == 0, "LLM 失败（error500）回退确定性规则占位，result.llm_calls=0、来源 rule_fallback", str(res2.get("king_reply_source", "")))
		var dr2: Dictionary = (session.read_model(["destiny"]).get("destiny", {}) as Dictionary).get("dreams", {})
		_check(int(dr2.get("fallback_replies", -1)) == 1 and str(dr2.get("last_llm_source", "")) == "rule_fallback" and str(dr2.get("last_llm_error", "")) != "", "回退被如实记录：fallback_replies=1 / last_llm_source=rule_fallback / last_llm_error 非空", JSON.stringify([dr2.get("fallback_replies"), dr2.get("last_llm_error")]))


# ── 7. 事实简报 + AI 纪要引用 ─────────────────────────────
func _test_brief_and_ai_refs(fx: Dictionary) -> void:
	var w := _mk(fx)
	var session = w["session"]
	var gw = w["gateway"]
	var r_dv: Dictionary = _sub(w, "ui_destiny", "s07-bf-dv", "destiny_divine", {"year": YEAR0, "military": 5, "diplomacy": 4, "economy": 3, "education": 2})
	var text := "天命在德不在祥；君宜勤政爱民，戒奢戒怠。"
	_sub(w, "ui_destiny", "s07-bf-dm", "destiny_dream_send", {"text": text})
	var r_sl: Dictionary = _sub(w, "ui_destiny", "s07-bf-sl", "destiny_dream_seal", {"year": YEAR0, "text": text})
	_sub(w, "ui_destiny", "s07-bf-an", "destiny_annotation_set", {"target_kind": "divine_forecast", "target_id": "divine:-770", "mood": 1, "comment": "武备可嘉，然须量力而行。"})
	_check(bool(r_dv.get("ok", false)) and bool(r_sl.get("ok", false)), "简报准备：占卜 + 托梦 + 封存 + 批注")
	# 不注入协议（protocol=null）时 AI 走离线兜底，但事实简报（prompt）仍读 destiny
	var ai_mk: Dictionary = N1AISession.create({"seed": 42, "nation_id": "QIN"})
	var ai_mod = ai_mk.get("module", null)
	var ai_att: Dictionary = session.attach_module("ai", ai_mod) if ai_mod != null else {"ok": false}
	_check(bool(ai_att.get("ok", false)), "AI 模块接入成功（attach_module(\"ai\")）")
	var gw2: Dictionary = N1IntentGateway.create(session)
	gw = gw2.get("gateway", gw)
	var rm_full: Dictionary = session.read_model()
	_check(N1AIBrain.READ_SECTIONS.has("destiny"), "S06 N1AIBrain.READ_SECTIONS 已含 destiny")
	var state_text: String = N1AIPrompt.build_state_text(rm_full)
	_check(state_text.contains("本年天意加成") and state_text.contains("大吉") and state_text.contains("50%"), "事实简报追加本年天意加成（大吉 / 加成合计 50%）")
	_check(state_text.contains("封存天意末句") and state_text.contains(text) and state_text.contains("只动心不增数"), "事实简报含封存句 +「只动心不增数」边界说明")
	_check(state_text.contains("近期天意批注") and state_text.contains("武备可嘉，然须量力而行。"), "事实简报含最近批注")
	var prompt_txt: String = N1AIPrompt.build_system_prompt("spring", gw.allowed_kinds("ai"))
	_check(not prompt_txt.contains("destiny_divine") and not prompt_txt.contains("destiny_dream_send"), "AI 系统提示词工具清单不含 destiny_*")
	# 跑一季离线兜底纪要（protocol=null）
	var brain: RefCounted = N1AIBrain.new(null, "")
	var minutes: Dictionary = brain.run_quarter(session, gw, ai_mod, YEAR0, 1)
	_check(not minutes.is_empty() and int(minutes.get("year", 0)) == YEAR0, "run_quarter 产出纪要（protocol=null 离线兜底）")
	var rm2: Dictionary = session.read_model(["destiny", "ai", "timeline"])
	var dz: Dictionary = rm2.get("destiny", {})
	var ai_sec: Dictionary = rm2.get("ai", {})
	var mins: Array = ai_sec.get("public_minutes", [])
	var mins_refs: Array = dz.get("ai_minutes_refs", [])
	_check(mins.size() >= 1 and mins_refs.size() == mins.size() and str((mins_refs[0] as Dictionary).get("minutes_id", "")) == "qm:-770-01", "天意投影 ai_minutes_refs 引用 S06 纪要（qm:-770-01）", str(mins_refs))
	var tl: Array = rm2.get("timeline", [])
	var ai_entry: Dictionary = {}
	for e in tl:
		if typeof(e) == TYPE_DICTIONARY and str((e as Dictionary).get("kind", "")) == "ai_quarter_minutes":
			ai_entry = (e as Dictionary).duplicate(true)
			break
	var ai_text := str(ai_entry.get("text", ""))
	_check(not ai_entry.is_empty() and str(ai_entry.get("source", "")) == "ai_minutes" and str(ai_entry.get("actor", "")) == "ai" and ai_text.contains("事实简报含天意段") and ai_text.contains("qm:-770-01"), "因果时间线含 ai_quarter_minutes（事实简报含天意段，引用纪要 ID）", ai_text)
	# 时间线按 days_elapsed 非递减
	var sorted_ok := true
	var prev := -1
	for e in tl:
		if typeof(e) != TYPE_DICTIONARY:
			continue
		var d := int((e as Dictionary).get("tick", {}).get("days_elapsed", 0))
		if d < prev:
			sorted_ok = false
		prev = d
	_check(sorted_ok, "N1ReadModel.timeline 合并 timeline_extra 后按 days_elapsed 非递减")
	var kinds := {}
	for e in tl:
		if typeof(e) == TYPE_DICTIONARY:
			kinds[str((e as Dictionary).get("kind", ""))] = true
	_check(kinds.has("destiny_divination") and kinds.has("destiny_dream_message") and kinds.has("destiny_dream_seal") and kinds.has("destiny_annotation") and kinds.has("destiny_king_reply") and kinds.has("ai_quarter_minutes"), "因果时间线含：占卜→托梦消息→国君回应→封存→批注→AI 纪要引用", str(kinds.keys()))
	# 占卜 extra 条目的 receipt_id 回填
	var backfill_ok := false
	for e in tl:
		if typeof(e) == TYPE_DICTIONARY and str((e as Dictionary).get("kind", "")) == "destiny_divination" and str((e as Dictionary).get("request_id", "")) == "s07-bf-dv":
			var rid := str((e as Dictionary).get("receipt_id", ""))
			if rid != "" and str(_find_receipt_by_id(session, rid).get("kind", "")) == "destiny_divine":
				backfill_ok = true
	_check(backfill_ok, "时间线 destiny_divination 条目回填了真实回执 receipt_id 且指向 destiny_divine")


# ── 8. 离线一年「有占卜 vs 无占卜」真实差异 ───────────────
func _run_year(fx: Dictionary, seed: int, divine: Variant, attach_ai: bool = false) -> Dictionary:
	var res: Dictionary = Factory.build_wired_m2(fx, seed, "QIN")
	var session = res["session"]
	var dm: Dictionary = Destiny.create(session)
	var mod = dm["module"]
	session.attach_module("destiny", mod)
	session.attach_handlers(mod.handlers(), mod.intent_specs())
	if attach_ai:
		var ai_mk: Dictionary = N1AISession.create({"seed": seed, "nation_id": "QIN"})
		if ai_mk.get("ok", false):
			session.attach_module("ai", ai_mk["module"])
	var gw: Dictionary = N1IntentGateway.create(session)
	var gateway = gw.get("gateway", null)
	if divine != null and typeof(divine) == TYPE_DICTIONARY:
		var dd: Dictionary = divine
		var r: Dictionary = gateway.submit("ui_destiny", {"request_id": "s07-year-dv", "kind": "destiny_divine", "payload": {"year": YEAR0, "military": int(dd.get("military", 1)), "diplomacy": int(dd.get("diplomacy", 1)), "economy": int(dd.get("economy", 1)), "education": int(dd.get("education", 1))}})
		if not bool(r.get("ok", false)):
			return {"ok": false, "error": "divine failed: " + str(r.get("code", ""))}
	var start_state: Dictionary = YearSummary.key_state(session)
	var start_clock: Dictionary = session.clock_snapshot()
	var brain: RefCounted = OfflineBrain.new()
	var all_ok := true
	for i in range(360):
		brain.on_day(session, gateway)
		var rr: Dictionary = session.run_day()
		if not bool(rr.get("ok", false)):
			all_ok = false
			break
	var summary: Dictionary = YearSummary.build_year_summary(session, start_state, {"year": int(start_clock.get("year", 0))})
	var rm: Dictionary = session.read_model(["destiny", "headline", "finance", "timeline", "clock", "ai"])
	return {"ok": all_ok, "session": session, "summary": summary, "rm": rm, "module": mod}


func _test_offline_year_diff(fx: Dictionary) -> void:
	var t0 := Time.get_ticks_msec()
	var a: Dictionary = _run_year(fx, 42, null)
	var b: Dictionary = _run_year(fx, 42, {"military": 5, "diplomacy": 4, "economy": 3, "education": 2})
	_check(bool(a.get("ok", false)) and bool(b.get("ok", false)), "离线一年（无占卜 / 有占卜）两条路径各 360 日跑通", JSON.stringify([a.get("error", ""), b.get("error", "")]))
	if not (bool(a.get("ok", false)) and bool(b.get("ok", false))):
		return
	var sa = a["session"]
	var sb = b["session"]
	var rma: Dictionary = a["rm"]
	var rmb: Dictionary = b["rm"]
	var ha: Dictionary = rma.get("headline", {})
	var hb: Dictionary = rmb.get("headline", {})
	var dza: Dictionary = rma.get("destiny", {})
	var dzb: Dictionary = rmb.get("destiny", {})
	_check(not bool((dza.get("current", {}) as Dictionary).get("divined", true)) and int(dza.get("review_count", -1)) == 0 and not _has_receipt_kind(sa, "system", "destiny_year_settlement"), "无占卜路径：未占卜、无岁末结算、无 destiny_year_settlement 回执")
	_check(bool((dzb.get("current", {}) as Dictionary).get("divined", false)) == false and int(dzb.get("review_count", -1)) == 1 and _has_receipt_kind(sb, "system", "destiny_year_settlement"), "有占卜路径：年末完成岁末结算（review_count=1 + 系统回执）")
	var fa: Dictionary = rma.get("finance", {}).get("fiscal", {})
	var fb: Dictionary = rmb.get("finance", {}).get("fiscal", {})
	var tre_a := int(ha.get("treasury_cash_qian", 0))
	var tre_b := int(hb.get("treasury_cash_qian", 0))
	var pri_a := int(ha.get("private_cash_qian_total", 0))
	var pri_b := int(hb.get("private_cash_qian_total", 0))
	var sink_a := int(fa.get("cash_fee_sink_qian", 0))
	var sink_b := int(fb.get("cash_fee_sink_qian", 0))
	_check(tre_b != tre_a and tre_b > tre_a, "真实差异：有占卜的年末国库现金 > 无占卜（同一 seed 42、同 360 日）", "treasury A=%d B=%d" % [tre_a, tre_b])
	_check(pri_b != pri_a and pri_b > pri_a, "真实差异：有占卜的年末民户现金 > 无占卜（教化加成→民户）", "private A=%d B=%d" % [pri_a, pri_b])
	_check(sink_b < sink_a, "真实差异：有占卜的征收损耗池 sink 低于无占卜", "sink A=%d B=%d" % [sink_a, sink_b])
	var rev: Dictionary = dzb.get("reviews", [])[0] if not (dzb.get("reviews", []) as Array).is_empty() else {}
	var gr: Dictionary = rev.get("growth", {})
	var total_q := int(gr.get("total_qian", -1))
	_check((tre_b - tre_a) == int(gr.get("treasury_delta_qian", -999)) and (pri_b - pri_a) == int(gr.get("private_delta_qian", -999)), "差异可追溯：headline 差值 == 结算回执 growth.treasury_delta_qian / private_delta_qian", "d_tre=%d d_pri=%d growth=%s" % [tre_b - tre_a, pri_b - pri_a, str(gr)])
	_check(total_q > 0 and int(gr.get("treasury_delta_qian", 0)) + int(gr.get("private_delta_qian", 0)) == total_q and (sink_b - sink_a) == -total_q, "守恒：treasury_delta + private_delta == total_qian == -(sinkB - sinkA)", "total=%d sinkA=%d sinkB=%d" % [total_q, sink_a, sink_b])
	_check(int(rev.get("year", 0)) == YEAR0 and str(rev.get("forecast_id", "")) == "divine:-770" and int(rev.get("total_bonus_bp", -1)) == 5000 and int(gr.get("sink_before", 0)) - int(gr.get("sink_after", -1)) == total_q, "结算记录绑定占卜：year=-770 / forecast_id=divine:-770 / 5000bp / sink_before-sink_after=total_qian", str(rev.get("forecast_id", "")))
	var settle_rc: Dictionary = {}
	for r in sb.receipts_view():
		if typeof(r) == TYPE_DICTIONARY and str((r as Dictionary).get("kind", "")) == "destiny_year_settlement":
			settle_rc = (r as Dictionary).duplicate(true)
	var se: Dictionary = settle_rc.get("effect", {}) if typeof(settle_rc.get("effect", {})) == TYPE_DICTIONARY else {}
	_check(str(settle_rc.get("actor", "")) == "system" and str(settle_rc.get("source", "")) == "rule" and bool(se.get("values_changed", false)) and bool(se.get("conserving", false)) and int(se.get("growth_qian", -1)) == total_q, "结算回执：actor=system / source=rule / values_changed=true / conserving=true / growth_qian=total_qian", str(settle_rc.get("receipt_id", "")))
	# 留痕：W4 财政账本 destiny_growth_apply + 天意账本 year_settlement + 派生账本 year_summary
	var fl: Array = fb.get("last_ledger_entries", [])
	var fl_has := false
	if not fl.is_empty() and typeof(fl[fl.size() - 1]) == TYPE_DICTIONARY:
		fl_has = str((fl[fl.size() - 1] as Dictionary).get("kind", "")) == "destiny_growth_apply"
	_check(fl_has, "W4 财政账本末条 kind=destiny_growth_apply（守恒划转留痕）", str(fl[fl.size() - 1]) if not fl.is_empty() else "ledger empty")
	var led_has_settle := false
	for e in dzb.get("ledger_tail", []):
		if typeof(e) == TYPE_DICTIONARY and str((e as Dictionary).get("kind", "")) == "year_settlement":
			led_has_settle = true
	_check(led_has_settle, "天意账本含 year_settlement 条目")
	# 时间线：destiny_* + 岁末结算 + 四祭
	var tl_b: Array = rmb.get("timeline", [])
	var kinds_b := {}
	for e in tl_b:
		if typeof(e) == TYPE_DICTIONARY:
			kinds_b[str((e as Dictionary).get("kind", ""))] = true
	_check(kinds_b.has("destiny_divination") and kinds_b.has("destiny_four_rites") and kinds_b.has("destiny_year_settlement") and kinds_b.has("destiny_divine"), "B 路径时间线含 destiny_divine 回执 / destiny_four_rites / destiny_year_settlement / destiny_divination", str(kinds_b.keys()))
	# 年度摘要：summary 可从快照重建（读档不丢差异）
	var snap_b: Dictionary = sb.snapshot()
	var parsed: Variant = JSON.parse_string(JSON.stringify(snap_b))
	_check(typeof(parsed) == TYPE_DICTIONARY and bool((parsed as Dictionary).get("modules", {}).get("destiny", {}).has("reviews")), "B 会话快照含 destiny 模块状态（reviews 可追溯）")
	# 无占卜 vs 有占卜的年度摘要关键数不同（预算/官员模块相同输入，差异仅来自天意守恒划转）
	var sum_a: Dictionary = a["summary"]
	var sum_b: Dictionary = b["summary"]
	var sum_keys := sum_a.keys()
	var diff_keys: Array = []
	for k in sum_keys:
		if JSON.stringify(sum_a.get(k, null)) != JSON.stringify(sum_b.get(k, null)):
			diff_keys.append(k)
	_check(diff_keys.size() > 0, "年度摘要（YearSummary）在有/无占卜间存在差异字段", str(diff_keys))
	print("  [info] offline year diff: treasury A=%d B=%d (+%d) private A=%d B=%d (+%d) sink A=%d B=%d (-%d) growth_total=%d elapsed_ms=%d" % [tre_a, tre_b, tre_b - tre_a, pri_a, pri_b, pri_b - pri_a, sink_a, sink_b, sink_a - sink_b, total_q, Time.get_ticks_msec() - t0])


# ── 9. UI 控制器 + 静态扫描 ───────────────────────────────
func _test_ui_controller_and_static(fx: Dictionary) -> void:
	var shell_src: String = _src("res://godot/scripts/ui/shell/game_shell.gd")
	_check(not shell_src.contains("gateway.submit") and not shell_src.contains("w4_request("), "game_shell.gd 源码不含 gateway.submit / w4_request(（写入只在控制器/网关）")
	var ctrl_src: String = _src("res://godot/scripts/ui/destiny_ui_controller.gd")
	_check(ctrl_src.contains("ACTOR := \"ui_destiny\"") and ctrl_src.contains("_gateway.call(\"submit\", ACTOR,"), "destiny_ui_controller.gd 是唯一 ui_destiny 网关提交入口")
	var ctrl_forbidden: Array = ["tax_policy_set", "tax_waiver_apply", "tax_defer_apply", "official_appoint", "official_dismiss", "budget_amend", "budget_release_reserve", "w4_request(", "record_receipt", "Time.", "randi", "randf"]
	var ctrl_bad: Array = []
	for tok in ctrl_forbidden:
		if ctrl_src.contains(tok):
			ctrl_bad.append(tok)
	_check(ctrl_bad.is_empty(), "控制器不含治理意图 / 直写 API / 墙钟 / 随机（request_id 确定性）", str(ctrl_bad))
	var dp_src: String = _src("res://godot/scripts/ui/pages/destiny_page.gd")
	var cp_src: String = _src("res://godot/scripts/ui/pages/chronicle_page.gd")
	var council_src: String = _src("res://godot/scripts/ui/pages/council_page.gd")
	var history_src: String = _src("res://godot/scripts/ui/pages/history_page.gd")
	var page_bad: Array = []
	for pair in [[dp_src, "destiny_page"], [cp_src, "chronicle_page"], [council_src, "council_page"], [history_src, "history_page"]]:
		var src: String = str(pair[0])
		var nm: String = str(pair[1])
		for tok in ["tax_policy_set", "tax_waiver_apply", "tax_defer_apply", "official_appoint", "official_dismiss", "budget_amend", "budget_release_reserve", "gateway.submit", "w4_request(", "apply_effect"]:
			if src.contains(tok):
				page_bad.append(nm + ":" + tok)
	_check(page_bad.is_empty(), "天意/编年/议政/国史页源码无治理意图/直写网关/无冻结公式调用", str(page_bad))
	_check(dp_src.contains("_controller.call(\"divine\"") and dp_src.contains("_controller.call(\"dream_send\"") and dp_src.contains("_controller.call(\"dream_seal\"") and dp_src.contains("_controller.call(\"annotation_set\""), "destiny_page 四类天意操作全部经控制器（divine/dream_send/dream_seal/annotation_set）")
	_check(cp_src.contains("timeline") and cp_src.contains("reviews") and cp_src.contains("rites") and cp_src.contains("annotations"), "chronicle_page 展示因果时间线 / 预测对照 / 四祭 / 批注")
	_check(not cp_src.contains("LineEdit.new") and not cp_src.contains("OptionButton.new") and not cp_src.contains("Button.new"), "chronicle_page 纯只读（无输入框/下拉/按钮）")
	_check(council_src.contains("extends \"res://godot/scripts/ui/pages/destiny_page.gd\"") and history_src.contains("extends \"res://godot/scripts/ui/pages/chronicle_page.gd\""), "council/history 为薄子类（继承天意面板/编年时间线），导航 8 页不变")
	# 控制器确定性 request_id + 经网关写入
	var w := _mk(fx)
	var session = w["session"]
	var ctrl: Variant = ControllerScript.create(session)
	_check(ctrl != null and bool(ctrl.call("is_ready")) and str(ctrl.call("actor")) == "ui_destiny", "控制器绑定会话就绪，actor=ui_destiny")
	var rid1: String = str(ctrl.call("next_request_id", "destiny_divine"))
	_check(rid1 == "dst:42:divine:1", "controller.next_request_id 确定性生成（seed=42 首条：dst:42:divine:1，无墙钟/随机）", rid1)
	var cr: Dictionary = ctrl.call("divine", YEAR0, 5, 4, 3, 2)
	_check(bool(cr.get("ok", false)) and str(cr.get("request_id", "")) == rid1 and str(cr.get("receipt_id", "")) != "", "控制器 divine 经网关提交并返回回执（request_id 与预期一致）", JSON.stringify([cr.get("request_id"), cr.get("receipt_id"), cr.get("code")]))
	var cr2: Dictionary = ctrl.call("divine", YEAR0, 1, 1, 1, 1)
	_check(not bool(cr2.get("ok", false)) and str(cr2.get("code", "")) == "ALREADY_DIVINED", "控制器重复占卜被规则拒绝 ALREADY_DIVINED", str(cr2.get("code", "")))
	var dtxt := "天意通过界面控制器说：敬天保民。"
	var cdm: Dictionary = ctrl.call("dream_send", dtxt)
	var csl: Dictionary = ctrl.call("dream_seal", YEAR0, dtxt)
	var can: Dictionary = ctrl.call("annotation_set", "divine_forecast", "divine:-770", 1, "占卜已阅，宜量入为出。")
	_check(bool(cdm.get("ok", false)) and bool(csl.get("ok", false)) and bool(can.get("ok", false)), "控制器 dream_send / dream_seal / annotation_set 均成功", JSON.stringify([cdm.get("code"), csl.get("code"), can.get("code")]))
	var rm: Dictionary = session.read_model(["destiny"])
	var dz: Dictionary = rm.get("destiny", {})
	_check(bool((dz.get("current", {}) as Dictionary).get("divined", false)) and str((dz.get("dreams", {}) as Dictionary).get("sealed", {}).get("text", "")) == dtxt and int(dz.get("annotation_count", -1)) == 1, "控制器写入全部经网关生效并进入只读投影")


func _test_ui_static_dummy() -> void:
	pass
