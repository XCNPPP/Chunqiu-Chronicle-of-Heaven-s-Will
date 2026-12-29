extends SceneTree
## N1 收口 M1 / S04 测试：离线规则脑跑完一个真实年 + 年度摘要 + 时间线 + 确定性 + 读档续跑。
## 运行：& $godot --headless --path <N1_灰盒> --script res://tests/run_n1_offline_year_tests.gd
## 输出：每条 [OK]/[FAIL]，末行 RESULT，退出码 0/1。

const Factory = preload("res://godot/scripts/readmodel/n1_session_factory.gd")
const OfflineBrain = preload("res://godot/scripts/ai/n1_offline_brain.gd")
const YearSummary = preload("res://godot/scripts/ai/n1_year_summary.gd")
const N1IntentGateway = preload("res://godot/scripts/core/n1_intent_gateway.gd")
const W4MinSession = preload("res://godot/scripts/w4/w4_min_session.gd")
const N1LiveSession = preload("res://godot/scripts/core/n1_live_session.gd")

const BRAIN_PATH := "res://godot/scripts/ai/n1_offline_brain.gd"
const SEED_A := 42
const SEED_B := 7
const SEED_C := 2026
const HEADLINE_TREASURY_START := 200000
const HEADLINE_PRIVATE_START := 800000
const SEED42_END_TREASURY := 395987
const SEED42_END_PRIVATE := 600000
const SEED42_END_GRANARY := 118550
const SEED2026_END_GRANARY := 118375
const GRANARY_CAPACITY_TOTAL := 230000
const EXPECTED_REJECT_CODE := "W4_DEFER_TARGET_INVALID"


class SpyGateway extends RefCounted:
	var inner: Object
	var submit_calls: Array = []
	var read_model_calls: int = 0

	func _init(g: Object) -> void:
		inner = g

	func submit(actor: String, request: Variant) -> Variant:
		var req: Dictionary = request
		submit_calls.append({
			"actor": actor,
			"request_id": str(req.get("request_id", "")),
			"kind": str(req.get("kind", "")),
		})
		return inner.submit(actor, request)

	func read_model(sections: Array = []) -> Dictionary:
		read_model_calls += 1
		return inner.read_model(sections)


var _pass: int = 0
var _fail: int = 0
var _fx: Dictionary = {}


func _check(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("[OK] ", label)
	else:
		_fail += 1
		print("[FAIL] ", label, " :: ", detail)


func _canon(v: Variant) -> String:
	return YearSummary.canonical(v)


func _json_pure(v: Variant) -> bool:
	var t: int = typeof(v)
	if t == TYPE_DICTIONARY:
		var d: Dictionary = v
		for k in d.keys():
			if typeof(k) != TYPE_STRING:
				return false
			if not _json_pure(d[k]):
				return false
		return true
	if t == TYPE_ARRAY:
		var a: Array = v
		for it in a:
			if not _json_pure(it):
				return false
		return true
	return t == TYPE_STRING or t == TYPE_INT or t == TYPE_FLOAT or t == TYPE_BOOL or t == TYPE_NIL


func _attach_after_restore(session: Object) -> Dictionary:
	var mm: Dictionary = W4MinSession.create(session)
	if not bool(mm.get("ok", false)):
		return {"ok": false, "why": "W4MinSession.create failed"}
	var module: Object = mm["module"]
	var att: Dictionary = session.attach_handlers(module.handlers(), module.intent_specs())
	if not bool(att.get("ok", false)):
		return {"ok": false, "why": "attach_handlers failed"}
	var gw: Dictionary = N1IntentGateway.create(session)
	if not bool(gw.get("ok", false)):
		return {"ok": false, "why": "gateway create failed"}
	return {"ok": true, "gateway": gw["gateway"]}


func _run_year(seed: int, days: int = 360) -> Dictionary:
	var built: Dictionary = Factory.build_wired_default(seed)
	var out: Dictionary = {"built_ok": bool(built.get("ok", false)), "seed": seed}
	if not out["built_ok"]:
		out["built"] = built
		return out
	var session: Object = built["session"]
	var raw_gateway: Object = built["gateway"]
	var spy: SpyGateway = SpyGateway.new(raw_gateway)
	var brain: RefCounted = OfflineBrain.new()
	var start_state: Dictionary = YearSummary.key_state(session)
	var start_clock: Dictionary = start_state.get("clock", {})
	var decision_days: int = 0
	var brain_submitted: int = 0
	var run_day_keys: Array = []
	var all_run_ok: bool = true
	for i in range(days):
		var step: Dictionary = brain.on_day(session, spy)
		if bool(step.get("decision", false)):
			decision_days += 1
		brain_submitted += (step.get("submitted", []) as Array).size()
		var rr: Dictionary = session.run_day()
		if i == 0:
			run_day_keys = rr.keys()
		if not bool(rr.get("ok", false)):
			all_run_ok = false
	var summary: Dictionary = YearSummary.build_year_summary(session, start_state, {"year": int(start_clock.get("year", 0))})
	out["session"] = session
	out["gateway"] = raw_gateway
	out["spy"] = spy
	out["start_state"] = start_state
	out["decision_days"] = decision_days
	out["brain_submitted"] = brain_submitted
	out["run_day_keys"] = run_day_keys
	out["all_run_ok"] = all_run_ok
	out["summary"] = summary
	out["snapshot"] = session.snapshot()
	out["snapshot_json"] = JSON.stringify(session.snapshot(), "", true)
	out["summary_json"] = JSON.stringify(summary, "", true)
	return out


## 读档续跑对比：连续路径 vs JSON 临时文件读回 from_snapshot 路径。
func _resume_compare(seed: int, split_days: int, extra_days: int) -> Dictionary:
	var out: Dictionary = {}
	# ---- 路径 A：连续跑 ----
	var built_a: Dictionary = Factory.build_wired_default(seed)
	if not bool(built_a.get("ok", false)):
		out["error"] = "build A failed"
		return out
	var sa: Object = built_a["session"]
	var gwa: Object = built_a["gateway"]
	var braina: RefCounted = OfflineBrain.new()
	for i in range(split_days):
		braina.on_day(sa, gwa)
		sa.run_day()
	var snap_mid: Dictionary = sa.snapshot()
	var state_mid: Dictionary = YearSummary.key_state(sa)
	for i in range(extra_days):
		braina.on_day(sa, gwa)
		sa.run_day()
	var snap_a_end: Dictionary = sa.snapshot()
	var sum_a: Dictionary = YearSummary.build_year_summary(sa, state_mid, {"year": -770})
	# ---- 路径 B：JSON 写临时文件再读回 from_snapshot ----
	var tmp_path: String = OS.get_temp_dir().path_join("n1_s04_resume_%d_%d.json" % [seed, split_days])
	var fw: FileAccess = FileAccess.open(tmp_path, FileAccess.WRITE)
	fw.store_string(JSON.stringify(snap_mid, "", true))
	fw.close()
	var fr: FileAccess = FileAccess.open(tmp_path, FileAccess.READ)
	var json_text: String = fr.get_as_text()
	fr.close()
	var parsed: Variant = JSON.parse_string(json_text)
	var rm_rc: int = int(DirAccess.remove_absolute(tmp_path))
	out["tmp_removed"] = (rm_rc == OK) and (not FileAccess.file_exists(tmp_path))
	if typeof(parsed) != TYPE_DICTIONARY:
		out["error"] = "JSON.parse_string failed"
		return out
	var cfg: Dictionary = Factory.make_config(_fx, seed)
	var restored: Dictionary = N1LiveSession.from_snapshot(parsed, cfg)
	out["from_ok"] = bool(restored.get("ok", false))
	out["from_code"] = str(restored.get("code", ""))
	if not out["from_ok"]:
		return out
	var sb: Object = restored["session"]
	out["state_equal_after_restore"] = (_canon(YearSummary.key_state(sb)) == _canon(state_mid))
	out["receipts_equal_after_restore"] = (_canon(sb.receipts_view()) == _canon(_receipts_of(snap_mid)))
	var att: Dictionary = _attach_after_restore(sb)
	out["reattach_ok"] = bool(att.get("ok", false))
	if not out["reattach_ok"]:
		return out
	var gwb: Object = att["gateway"]
	var brainb: RefCounted = OfflineBrain.new()
	for i in range(extra_days):
		brainb.on_day(sb, gwb)
		sb.run_day()
	var snap_b_end: Dictionary = sb.snapshot()
	var sum_b: Dictionary = YearSummary.build_year_summary(sb, state_mid, {"year": -770})
	out["snapshot_equal"] = (_canon(snap_a_end) == _canon(snap_b_end))
	out["summary_equal"] = (_canon(sum_a) == _canon(sum_b))
	out["snapshot_a_keys_count"] = (snap_a_end.get("receipts", []) as Array).size()
	out["snapshot_b_keys_count"] = (snap_b_end.get("receipts", []) as Array).size()
	out["days_run"] = int(sum_a.get("days_run", -1))
	out["accepted"] = int(sum_a.get("accepted_intents", -1))
	out["rejected"] = int(sum_a.get("rejected_intents", -1))
	out["snapshot_eq_plain"] = (JSON.stringify(snap_a_end, "", true) == JSON.stringify(snap_b_end, "", true))
	out["summary_eq_plain"] = (JSON.stringify(sum_a, "", true) == JSON.stringify(sum_b, "", true))
	return out


func _receipts_of(snap: Dictionary) -> Array:
	return (snap.get("receipts", []) as Array).duplicate(true)


func _init() -> void:
	print("== N1 S04 offline year tests ==")
	_fx = Factory.load_fixtures()
	_check(bool(_fx.get("ok", false)), "T00 fixtures load ok", str(_fx.get("error", "")))

	# ---------------- T1 脑源码静态只读扫描 ----------------
	var brain_text: String = ""
	var bf: FileAccess = FileAccess.open(BRAIN_PATH, FileAccess.READ)
	if bf != null:
		brain_text = bf.get_as_text()
		bf.close()
	_check(brain_text.length() > 0, "T01 brain source readable and non-empty", "len=%d" % brain_text.length())
	var forbidden: Array = [
		"w4_request(", "_w4", "run_day(", "fiscal_v1", "granary_v4",
		"RandomNumberGenerator", "randi(", "randf(", "randf_range", "randi_range",
		"Time.", "OS.", "snapshot(", "N1LiveSession", "record_receipt",
		"attach_handlers", "call_handler", "w4_session", "economy_", "FileAccess", "HTTPRequest",
	]
	var hits: Array = []
	for f in forbidden:
		if brain_text.find(str(f)) >= 0:
			hits.append(str(f))
	_check(hits.is_empty(), "T02 brain source has no direct-write / rule-internal / RNG / wallclock tokens", "hits=%s" % JSON.stringify(hits))
	_check(brain_text.find("gateway.submit(") >= 0, "T03 brain submits only through gateway.submit(...)")
	_check(brain_text.find("read_model(") >= 0, "T04 brain reads facts via session.read_model(...)")
	_check(brain_text.find("w4_request(") < 0 and brain_text.find("fiscal_v1") < 0, "T05 brain does not call w4_request / fiscal_v1 directly")

	# ---------------- 三种子真实年 ----------------
	var res42: Dictionary = _run_year(SEED_A)
	_check(bool(res42.get("built_ok", false)), "T06 seed 42 build_wired_default ok", str(res42.get("built", "")))
	var res7: Dictionary = _run_year(SEED_B)
	_check(bool(res7.get("built_ok", false)), "T07 seed 7 build_wired_default ok", str(res7.get("built", "")))
	var res2026: Dictionary = _run_year(SEED_C)
	_check(bool(res2026.get("built_ok", false)), "T08 seed 2026 build_wired_default ok", str(res2026.get("built", "")))
	if _fail > 0 and not bool(res42.get("built_ok", false)):
		print("RESULT n1_offline_year_tests pass=%d fail=%d total=%d" % [_pass, _fail, _pass + _fail])
		quit(1)
		return

	var s42: Dictionary = res42["summary"]
	var start42: Dictionary = res42["start_state"]
	var end42: Dictionary = s42.get("ending_state", {})
	var clock42: Dictionary = end42.get("clock", {})
	var clock42_start: Dictionary = start42.get("clock", {})

	# ---------------- T2 一年 360 日真实推进 ----------------
	_check(int(s42.get("days_run", -1)) == 360, "T09 seed 42 days_run == 360", "days_run=%s" % str(s42.get("days_run", -1)))
	_check(int(clock42_start.get("days_elapsed", -1)) == 0, "T10 start days_elapsed == 0", str(clock42_start))
	_check(int(clock42.get("days_elapsed", -1)) == 360, "T11 end days_elapsed == 360", str(clock42))
	_check(int(clock42_start.get("year", 0)) == -770 and int(clock42_start.get("month", 0)) == 1 and int(clock42_start.get("day", 0)) == 1, "T12 start clock == -770-01-01", str(clock42_start))
	_check(int(clock42.get("year", 0)) == -769 and int(clock42.get("month", 0)) == 1 and int(clock42.get("day", 0)) == 1, "T13 end clock == -769-01-01", str(clock42))
	_check(bool(res42.get("all_run_ok", false)), "T14 all 360 run_day calls returned ok=true")
	_check(not (res42.get("run_day_keys", []) as Array).has("year_finished"), "T15 W4 run_day has no year_finished field to fabricate", "keys=%s" % JSON.stringify(res42.get("run_day_keys", [])))
	_check(int(res42.get("decision_days", 0)) == 4, "T16 brain decides on 4 quarter-start days (m1/m4/m7/m10 day 1)", "decision_days=%s" % str(res42.get("decision_days", 0)))
	var sess42: Object = res42["session"]
	var sess7: Object = res7["session"]
	var sess2026: Object = res2026["session"]
	_check(int(res42.get("brain_submitted", 0)) == (sess42.receipts_view() as Array).size(), "T17 brain submitted count == session receipts count")
	_check(int(res7.get("brain_submitted", 0)) == (sess7.receipts_view() as Array).size(), "T18 seed 7 submitted count == receipts count")
	_check(int(res2026.get("brain_submitted", 0)) == (sess2026.receipts_view() as Array).size(), "T19 seed 2026 submitted count == receipts count")
	_check(int((res2026["summary"] as Dictionary).get("days_run", -1)) == 360, "T20 seed 2026 still runs 360 days after a rejection")

	# ---------------- T3 Gateway 路径与回执合法性 ----------------
	var spy42: SpyGateway = res42["spy"]
	_check(spy42.submit_calls.size() == (sess42.receipts_view() as Array).size(), "T21 spy submit calls == receipts (no bypass)", "calls=%d receipts=%d" % [spy42.submit_calls.size(), (sess42.receipts_view() as Array).size()])
	_check(brain_text.find("session.read_model(") >= 0 and spy42.submit_calls.size() == int(res42.get("brain_submitted", -1)), "T22 brain reads facts via session.read_model and every submitted intent went through the gateway spy", "submit_calls=%d brain_submitted=%s" % [spy42.submit_calls.size(), str(res42.get("brain_submitted", -1))])
	var rx_id: RegEx = RegEx.new()
	rx_id.compile("^offline:[0-9]+:-?[0-9]+:m[0-9]+_(policy|waiver|defer)$")
	var all_actor_ok: bool = true
	var all_rid_ok: bool = true
	var all_source_ok: bool = true
	var all_kind_ok: bool = true
	var rid_unique: Dictionary = {}
	var no_replay: bool = true
	var seen_ids: Array = []
	for rec in (sess42.receipts_view() as Array):
		var rd: Dictionary = rec
		seen_ids.append(str(rd.get("request_id", "")))
		if str(rd.get("actor", "")) != "offline":
			all_actor_ok = false
		if rx_id.search(str(rd.get("request_id", ""))) == null:
			all_rid_ok = false
		if str(rd.get("source", "")) != "gateway":
			all_source_ok = false
		if not ["tax_policy_set", "tax_waiver_apply", "tax_defer_apply"].has(str(rd.get("kind", ""))):
			all_kind_ok = false
		if bool(rd.get("idempotent_replay", false)):
			no_replay = false
		rid_unique[str(rd.get("request_id", ""))] = true
	for c in spy42.submit_calls:
		if str((c as Dictionary).get("actor", "")) != "offline":
			all_actor_ok = false
		if not seen_ids.has(str((c as Dictionary).get("request_id", ""))):
			all_rid_ok = false
	_check(all_actor_ok, "T23 all submissions actor == 'offline' (spec whitelist)")
	_check(all_rid_ok, "T24 request_id matches offline:<seed>:<year>:m<month>_<tag> and corresponds to a receipt", "seen=%s" % JSON.stringify(seen_ids))
	_check(all_source_ok, "T25 every receipt source == 'gateway'")
	_check(all_kind_ok, "T26 every kind is one of the 3 real W4-01 intent kinds")
	_check(rid_unique.size() == seen_ids.size(), "T27 no duplicate request_id within the run", JSON.stringify(seen_ids))
	_check(no_replay and int(s42.get("idempotent_replays", -1)) == 0, "T28 no accidental idempotent replay in seed 42")
	_check(int(s42.get("intents_submitted", -1)) <= int(OfflineBrain.YEAR_MAX_INTENTS), "T29 intents_submitted <= YEAR_MAX_INTENTS(4)", str(s42.get("intents_submitted", -1)))
	_check(int(s42.get("first_submissions", -1)) == int(s42.get("intents_submitted", -2)), "T30 first_submissions == intents_submitted when no replays")
	_check(spy42.submit_calls.size() <= 12, "T31 submit calls per year <= 12 (strategy <= 4)", str(spy42.submit_calls.size()))

	# ---------------- T4 seed 42 摘要与年末真实状态 ----------------
	var fz42: Dictionary = sess42.fiscal_view()
	var gran42: Dictionary = sess42.granary_read_view()
	var rm42: Dictionary = sess42.read_model()
	var hl42: Dictionary = rm42.get("headline", {})
	_check(int(s42.get("accepted_intents", 0)) == 1 and int(s42.get("rejected_intents", 0)) == 0, "T32 seed 42 accepted==1 rejected==0", "acc=%s rej=%s" % [str(s42.get("accepted_intents", -1)), str(s42.get("rejected_intents", -1))])
	var bk42: Dictionary = s42.get("receipts", {}).get("by_kind", {})
	_check(bk42.has("tax_policy_set") and int((bk42["tax_policy_set"] as Dictionary).get("accepted", 0)) == 1, "T33 seed 42 tax_policy_set accepted == 1")
	_check((s42.get("accepted_receipt_ids", []) as Array) == ["rcpt-000001"], "T34 seed 42 accepted receipt rcpt-000001", JSON.stringify(s42.get("accepted_receipt_ids", [])))
	_check(int(start42.get("treasury_cash_qian", -1)) == HEADLINE_TREASURY_START, "T35 start treasury_cash_qian == 200000", str(start42.get("treasury_cash_qian", -1)))
	_check(int(start42.get("private_cash_qian_total", -1)) == HEADLINE_PRIVATE_START, "T36 start private_cash_qian_total == 800000", str(start42.get("private_cash_qian_total", -1)))
	var start_policy: Dictionary = start42.get("policy", {})
	_check(float(start_policy.get("poll_per_adult_qian", -1.0)) == 1.0 and float(start_policy.get("household_qian", -1.0)) == 5.0, "T37 start policy poll=1 household=5 (real floats)", JSON.stringify(start_policy))
	_check((start42.get("granary", {}) as Dictionary).get("total_stock", -1) == 230000, "T38 start granary total_stock == 230000", str((start42.get("granary", {}) as Dictionary).get("total_stock", -1)))
	_check(int(end42.get("treasury_cash_qian", -1)) == int(fz42.get("treasury_cash_qian", -2)), "T39 ending treasury_cash == fiscal_view.treasury_cash_qian", "%s vs %s" % [str(end42.get("treasury_cash_qian", "")), str(fz42.get("treasury_cash_qian", ""))])
	_check(int(end42.get("treasury_cash_qian", -1)) == SEED42_END_TREASURY, "T40 ending treasury_cash_qian == 395987 (real measured)", str(end42.get("treasury_cash_qian", -1)))
	_check(int(end42.get("private_cash_qian_total", -1)) == int(hl42.get("private_cash_qian_total", -2)) and int(end42.get("private_cash_qian_total", -1)) == SEED42_END_PRIVATE, "T41 ending private_cash_qian_total == headline == 600000")
	_check(int(end42.get("treasury_grain_he", -1)) == int(hl42.get("treasury_grain_total", -2)), "T42 ending treasury_grain_he == headline.treasury_grain_total")
	var end_gran: Dictionary = end42.get("granary", {})
	_check(int(end_gran.get("total_stock", -1)) == int(gran42.get("total_stock", -2)), "T43 ending granary.total_stock == granary_read_view.total_stock")
	_check(int(end_gran.get("total_stock", -1)) == SEED42_END_GRANARY, "T44 ending granary.total_stock == 118550 (real measured)", str(end_gran.get("total_stock", -1)))
	_check(int(end_gran.get("total_capacity", -1)) == GRANARY_CAPACITY_TOTAL, "T45 ending granary.total_capacity == 230000")
	var end_policy: Dictionary = end42.get("policy", {})
	_check(int(end_policy.get("poll_per_adult_qian", -1)) == int((fz42.get("policy", {}) as Dictionary).get("poll_per_adult_qian", -2)) and int(end_policy.get("poll_per_adult_qian", -1)) == 2, "T46 ending policy.poll_per_adult_qian == fiscal_view == 2")
	_check(int(end_policy.get("household_qian", -1)) == 8, "T47 ending policy.household_qian == 8", str(end_policy.get("household_qian", -1)))
	_check(int(end42.get("tax_arrears_total", -1)) == 63832, "T48 ending tax_arrears_total == 63832 (sum of fiscal tax_arrears_cash)", str(end42.get("tax_arrears_total", -1)))
	var fz_end_keys: Array = ["treasury_cash_qian", "cash_fee_sink_qian", "external_sector_cash_qian", "tax_arrears_cash", "policy", "distress", "corvee_adult_males_year_start"]
	var meta_missing: Array = []
	for k in fz_end_keys:
		if not fz42.has(k):
			meta_missing.append(k)
	_check(meta_missing.is_empty(), "T49 fiscal_view keys cross-checked", JSON.stringify(meta_missing))

	# ---------------- T5 摘要结构 / key_changes / causes ----------------
	var need_fields: Array = ["year", "days_run", "starting_state", "ending_state", "intents_submitted", "receipts", "accepted_intents", "rejected_intents", "key_changes", "causes", "known_limitations"]
	var missing_fields: Array = []
	for k in need_fields:
		if not s42.has(k):
			missing_fields.append(str(k))
	_check(missing_fields.is_empty(), "T50 summary has all required top-level fields", JSON.stringify(missing_fields))
	_check(int(s42.get("year", 0)) == -770, "T51 summary.year == -770", str(s42.get("year", -1)))
	_check((s42.get("known_limitations", []) as Array).size() >= 5, "T52 known_limitations non-empty list")
	_check(_json_pure(s42) and _json_pure(res42["snapshot"]), "T53 summary and snapshot are pure JSON values (no Objects/Callables)")
	var round_trip: Variant = JSON.parse_string(JSON.stringify(s42, "", true))
	_check(typeof(round_trip) == TYPE_DICTIONARY and _canon(round_trip) == _canon(s42), "T54 summary JSON stringify/parse round-trip canonical equal")
	var rx_ts: RegEx = RegEx.new()
	rx_ts.compile("\\d{4}-\\d{2}-\\d{2}T\\d{2}:\\d{2}")
	_check(rx_ts.search(JSON.stringify(s42, "", true)) == null, "T55 summary JSON has no wall-clock ISO timestamps")
	var changes42: Array = s42.get("key_changes", [])
	var causes42: Array = s42.get("causes", [])
	_check(changes42.size() > 0 and changes42.size() == causes42.size(), "T56 key_changes non-empty and count == causes count", "chg=%d cause=%d" % [changes42.size(), causes42.size()])
	var change_by_key: Dictionary = {}
	var causes_by_key: Dictionary = {}
	for c in changes42:
		change_by_key[str((c as Dictionary).get("key", ""))] = c
	for c in causes42:
		causes_by_key[str((c as Dictionary).get("key", ""))] = c
	var tr_change: Dictionary = change_by_key.get("treasury_cash_qian", {})
	_check(int(tr_change.get("from", -1)) == HEADLINE_TREASURY_START and int(tr_change.get("to", -1)) == SEED42_END_TREASURY and int(tr_change.get("delta", 0)) == SEED42_END_TREASURY - HEADLINE_TREASURY_START, "T57 key_change treasury_cash_qian 200000 -> 395987 delta 195987", JSON.stringify(tr_change))
	var pol_change: Dictionary = change_by_key.get("policy.poll_per_adult_qian", {})
	_check(pol_change.size() > 0 and float(pol_change.get("from", -1.0)) == 1.0 and float(pol_change.get("to", -1.0)) == 2.0, "T58 key_change policy.poll_per_adult_qian 1.0 -> 2.0", JSON.stringify(pol_change))
	var gran_change: Dictionary = change_by_key.get("granary.total_stock", {})
	_check(int(gran_change.get("from", -1)) == 230000 and int(gran_change.get("to", -1)) == SEED42_END_GRANARY, "T59 key_change granary.total_stock 230000 -> 118550", JSON.stringify(gran_change))
	var pol_cause: Dictionary = causes_by_key.get("policy.poll_per_adult_qian", {})
	_check(str(pol_cause.get("reason_field", "")) == "provided" and str(pol_cause.get("ref_type", "")) == "fiscal_ledger" and (pol_cause.get("receipt_ids", []) as Array).has("rcpt-000001") and ((pol_cause.get("fiscal_ledger", {}) as Dictionary).get("kinds", {}) as Dictionary).has("tax_policy_set"), "T60 policy cause: provided + fiscal_ledger(tax_policy_set) + receipt rcpt-000001", JSON.stringify(pol_cause))
	var tr_cause: Dictionary = causes_by_key.get("treasury_cash_qian", {})
	var tr_fz_kinds: Dictionary = (tr_cause.get("fiscal_ledger", {}) as Dictionary).get("kinds", {})
	_check(str(tr_cause.get("reason_field", "")) == "字段未提供" and int((tr_cause.get("fiscal_ledger", {}) as Dictionary).get("count", 0)) > 0 and tr_fz_kinds.has("monthly_poll_collect") and tr_fz_kinds.has("monthly_poll_assess"), "T61 treasury cash cause: fiscal ledger rows (collect+assess), reason_field=字段未提供", JSON.stringify(tr_cause))
	var gran_cause: Dictionary = causes_by_key.get("granary.total_stock", {})
	var gran_w3_kinds: Dictionary = (gran_cause.get("w3_core_ledger", {}) as Dictionary).get("kinds", {})
	_check(str(gran_cause.get("ref_type", "")) == "w3_core_ledger" and str(gran_cause.get("reason_field", "")) == "provided" and gran_w3_kinds.has("spoilage_loss") and gran_w3_kinds.has("withdrawal") and gran_w3_kinds.has("disaster"), "T62 granary cause: w3_core_ledger spoilage_loss/withdrawal/disaster, provided", JSON.stringify(gran_cause))
	var cv_cause: Dictionary = causes_by_key.get("corvee_adult_males_year_start.qin_qixi", {})
	_check(str(cv_cause.get("ref_type", "")) == "fiscal_ledger" and str(cv_cause.get("reason_field", "")) == "provided" and ((cv_cause.get("fiscal_ledger", {}) as Dictionary).get("kinds", {}) as Dictionary).has("corvee_lock_year"), "T63 corvee cause: fiscal_ledger corvee_lock_year (locked field), provided", JSON.stringify(cv_cause))
	var all_cause_have_family: bool = true
	for c in causes42:
		var cd: Dictionary = c
		if not cd.has("key") or not cd.has("family") or not cd.has("ref_type") or not cd.has("receipt_ids") or not cd.has("fiscal_ledger") or not cd.has("w3_core_ledger") or not cd.has("reason_field"):
			all_cause_have_family = false
	_check(all_cause_have_family, "T64 every cause carries key/family/ref_type/receipt_ids/fiscal_ledger/w3_core_ledger/reason_field")

	# ---------------- T6 seed 2026：真实规则拒绝 + 系统继续 ----------------
	var s2026: Dictionary = res2026["summary"]
	var rej_list: Array = s2026.get("rejected_receipts", [])
	_check(int(s2026.get("accepted_intents", -1)) == 1 and int(s2026.get("rejected_intents", -1)) == 1 and int(s2026.get("intents_submitted", -1)) == 2, "T65 seed 2026: submitted==2 accepted==1 rejected==1", JSON.stringify([s2026.get("intents_submitted", -1), s2026.get("accepted_intents", -1), s2026.get("rejected_intents", -1)]))
	_check(rej_list.size() == 1, "T66 seed 2026 rejected_receipts has exactly 1 entry", str(rej_list.size()))
	var rej0: Dictionary = rej_list[0] if rej_list.size() > 0 else {}
	_check(str(rej0.get("code", "")) == EXPECTED_REJECT_CODE and str(rej0.get("kind", "")) == "tax_defer_apply", "T67 rejection is tax_defer_apply with real rule code W4_DEFER_TARGET_INVALID", JSON.stringify(rej0))
	_check(str(rej0.get("receipt_id", "")) == "rcpt-000002" and int(rej0.get("days_elapsed", -1)) == 270 and str(rej0.get("date", "")) == "-770-10-01", "T68 rejection receipt rcpt-000002 at tick 270 / -770-10-01", JSON.stringify(rej0))
	var rv2026: Array = sess2026.receipts_view()
	var rej_receipt: Dictionary = rv2026[1] if rv2026.size() > 1 else {}
	_check(str(rej_receipt.get("status", "")) == "rejected" and bool(rej_receipt.get("ok", true)) == false and str(rej_receipt.get("source", "")) == "gateway", "T69 session receipts_view()[1] status=rejected ok=false source=gateway")
	var by_status_2026: Dictionary = s2026.get("receipts", {}).get("by_status", {})
	_check(int(by_status_2026.get("rejected", 0)) == 1 and int(by_status_2026.get("effective", 0)) == 1, "T70 seed 2026 by_status: effective==1 rejected==1", JSON.stringify(by_status_2026))
	_check(int((res2026["spy"] as SpyGateway).submit_calls.size()) == 2, "T71 seed 2026 spy submit calls == 2")
	_check(int(s2026.get("idempotent_replays", -1)) == 0, "T72 seed 2026 no idempotent replay")
	var end2026: Dictionary = s2026.get("ending_state", {})
	_check(int(end2026.get("treasury_cash_qian", -1)) == SEED42_END_TREASURY and int((end2026.get("granary", {}) as Dictionary).get("total_stock", -1)) == SEED2026_END_GRANARY, "T73 seed 2026 ending: treasury 395987, granary 118375", JSON.stringify([end2026.get("treasury_cash_qian", -1), (end2026.get("granary", {}) as Dictionary).get("total_stock", -1)]))
	_check(int(s2026.get("days_run", -1)) == 360, "T74 seed 2026 days_run == 360 after rejection")

	# ---------------- T7 三 seed 差异 + 确定性 ----------------
	var s7: Dictionary = res7["summary"]
	_check(int(s7.get("accepted_intents", -1)) >= 1 and int(s7.get("rejected_intents", -1)) == 0 and int(s7.get("days_run", -1)) == 360, "T75 seed 7: accepted>=1 rejected==0 days_run==360", JSON.stringify([s7.get("accepted_intents", -1), s7.get("rejected_intents", -1), s7.get("days_run", -1)]))
	var gran7: int = int(((s7.get("ending_state", {}) as Dictionary).get("granary", {}) as Dictionary).get("total_stock", -1))
	_check(gran7 == SEED42_END_GRANARY and gran7 != SEED2026_END_GRANARY, "T76 different seeds produce real data differences (seed 7 granary 118550 vs seed 2026 118375)", str(gran7))
	_check(int(s7.get("seed", -1)) == SEED_B and int(s2026.get("seed", -1)) == SEED_C, "T77 summary seed fields echo requested seeds")
	var res42b: Dictionary = _run_year(SEED_A)
	_check(str(res42b.get("snapshot_json", "")) == str(res42.get("snapshot_json", "")), "T78 same seed 42 twice: snapshot JSON identical (deterministic)", "lenA=%d lenB=%d" % [str(res42.get("snapshot_json", "")).length(), str(res42b.get("snapshot_json", "")).length()])
	_check(str(res42b.get("summary_json", "")) == str(res42.get("summary_json", "")), "T79 same seed 42 twice: summary JSON identical")
	var res2026b: Dictionary = _run_year(SEED_C)
	_check(str(res2026b.get("snapshot_json", "")) == str(res2026.get("snapshot_json", "")) and str(res2026b.get("summary_json", "")) == str(res2026.get("summary_json", "")), "T80 same seed 2026 twice: snapshot & summary identical (rejection deterministic)")

	# ---------------- T8 时间线 ----------------
	var tv42: Dictionary = YearSummary.timeline_view(sess42, 0)
	_check(bool(tv42.get("ok", false)) and int(tv42.get("total", -1)) == int(tv42.get("returned", -2)) and bool(tv42.get("truncated", true)) == false, "T81 timeline limit<=0: ok, not truncated, returned==total", JSON.stringify([tv42.get("total", -1), tv42.get("returned", -2)]))
	var items42: Array = tv42.get("items", [])
	var asc_ok: bool = true
	var seq_ok: bool = true
	var fields_ok: bool = true
	var who_ok: bool = true
	var types_ok: bool = true
	for i in range(items42.size()):
		var it: Dictionary = items42[i]
		if int(it.get("seq", 0)) != i + 1:
			seq_ok = false
		if i > 0 and int(it.get("days_elapsed", 0)) < int((items42[i - 1] as Dictionary).get("days_elapsed", 0)):
			asc_ok = false
		for k in ["kind", "who", "who_label", "year", "month", "day", "days_elapsed", "status", "code", "summary"]:
			if not it.has(k):
				fields_ok = false
		if str(it.get("who", "")) == "":
			who_ok = false
		if str(it.get("source", "")) == "gateway_receipt" and (str(it.get("who", "")) != "offline" or str(it.get("who_label", "")) != "offline_ai"):
			who_ok = false
		if not ["gateway_receipt", "rule_ledger"].has(str(it.get("source", ""))):
			types_ok = false
	_check(asc_ok and seq_ok, "T82 timeline ascending by days_elapsed, seq 1..total", "n=%d" % items42.size())
	_check(fields_ok, "T83 every timeline item has kind/who/date/status/code/summary fields")
	_check(who_ok, "T84 every timeline item has who; intent events who=offline & who_label=offline_ai")
	_check(types_ok, "T85 timeline sources limited to gateway_receipt / rule_ledger")
	var rv42: Array = sess42.receipts_view()
	_check(int(tv42.get("receipt_events", -1)) == rv42.size() and int(tv42.get("receipt_events", -1)) >= 1, "T86 timeline includes all receipts (receipt_events == receipts_view size >= 1)", "%s vs %d" % [str(tv42.get("receipt_events", -1)), rv42.size()])
	var sys_kinds: Dictionary = {}
	var intent_owned_sys: bool = false
	for it in items42:
		var itd: Dictionary = it
		if str(itd.get("source", "")) == "rule_ledger":
			var k: String = str(itd.get("kind", ""))
			sys_kinds[k] = int(sys_kinds.get(k, 0)) + 1
			if ["tax_policy_set", "tax_waiver_apply", "tax_defer_apply"].has(k):
				intent_owned_sys = true
	_check(sys_kinds.has("monthly_poll_collect") and sys_kinds.has("monthly_poll_assess") and sys_kinds.has("corvee_lock_year"), "T87 timeline has real system ledger events (collect/assess/corvee_lock_year)", JSON.stringify(sys_kinds))
	_check(not intent_owned_sys, "T88 intent-owned fiscal ledger rows are represented by receipt events only (not duplicated)")
	var tv42_lim: Dictionary = YearSummary.timeline_view(sess42, 3)
	var items_lim: Array = tv42_lim.get("items", [])
	var lim_seq_ok: bool = items_lim.size() == 3 and int((items_lim[0] as Dictionary).get("seq", -1)) == int(tv42.get("total", 0)) - 2 and int((items_lim[2] as Dictionary).get("seq", -1)) == int(tv42.get("total", 0))
	_check(bool(tv42_lim.get("truncated", false)) and int(tv42_lim.get("truncated_count", -1)) == int(tv42.get("total", 0)) - 3 and int(tv42_lim.get("returned", -1)) == 3 and lim_seq_ok, "T89 timeline limit=3 truncates to newest 3 with global seq tail", JSON.stringify([tv42_lim.get("total", -1), tv42_lim.get("returned", -1), tv42_lim.get("truncated_count", -1)]))
	# 深拷贝隔离
	if items_lim.size() > 0:
		var first_ev: Dictionary = items_lim[0]
		first_ev["kind"] = "TAMPERED"
		if typeof(first_ev.get("detail", {})) == TYPE_DICTIONARY:
			(first_ev["detail"] as Dictionary)["kind"] = "TAMPERED"
	var tv42_lim_again: Dictionary = YearSummary.timeline_view(sess42, 3)
	var mutate_ok: bool = str(((tv42_lim_again.get("items", []) as Array)[0] as Dictionary).get("kind", "")) != "TAMPERED"
	_check(mutate_ok, "T90 timeline returns deep copies (mutating result does not affect re-read)")
	var tv42_snap: Dictionary = YearSummary.timeline_view(res42["snapshot"], 0)
	_check(_canon(tv42_snap) == _canon(tv42), "T91 timeline from snapshot dict == timeline from session")
	var tv2026: Dictionary = YearSummary.timeline_view(res2026["session"], 0)
	var rej_ev: Dictionary = {}
	for it in (tv2026.get("items", []) as Array):
		if str((it as Dictionary).get("request_id", "")) == "offline:2026:-770:m10_defer":
			rej_ev = it
	_check(not rej_ev.is_empty() and str(rej_ev.get("status", "")) == "rejected" and str(rej_ev.get("code", "")) == EXPECTED_REJECT_CODE and str(rej_ev.get("who", "")) == "offline" and str(rej_ev.get("who_label", "")) == "offline_ai", "T92 seed 2026 timeline contains rejected defer event with who/status/code", JSON.stringify(rej_ev))
	_check(int(tv2026.get("receipt_events", -1)) == 2 and int(tv2026.get("system_events", -1)) > 0, "T93 seed 2026 timeline counts: 2 receipt events + system events")
	_check(int(tv42.get("total", 0)) >= 190 and int(tv2026.get("total", 0)) >= 190, "T94 timeline total covers a real year (>=190 events)", JSON.stringify([tv42.get("total", 0), tv2026.get("total", 0)]))

	# ---------------- T9 快照重建摘要 ----------------
	var snap42: Dictionary = res42["snapshot"]
	var rebuilt42: Dictionary = YearSummary.summary_from_snapshot(snap42, start42, {"year": -770})
	_check(_canon(rebuilt42) == _canon(s42), "T95 summary rebuilt from snapshot + starting_state == range summary (canonical equal)")
	_check(_canon(YearSummary.key_state(snap42)) == _canon(YearSummary.key_state(sess42)), "T96 key_state from snapshot == key_state from session")
	var no_start: Dictionary = YearSummary.build_year_summary(snap42)
	_check(bool(no_start.get("ok", false)) and int(no_start.get("days_run", -1)) == 360 and int(no_start.get("accepted_intents", -1)) == 1 and int(no_start.get("rejected_intents", -1)) == 0, "T97 build_year_summary(snapshot) without starting_state derives year window (360 days, 1 accepted)", JSON.stringify([no_start.get("days_run", -1), no_start.get("accepted_intents", -1), no_start.get("rejected_intents", -1)]))
	_check((no_start.get("key_changes", []) as Array).is_empty() and (no_start.get("causes", []) as Array).is_empty() and (no_start.get("starting_state", {"x": 1}) as Dictionary).is_empty(), "T98 without starting_state: starting_state empty, key_changes/causes empty (no fabrication)")
	_check(_canon(no_start.get("ending_state", {})) == _canon(end42), "T99 without starting_state: ending_state still equals real ending key_state")
	var end_seed_2026: Dictionary = YearSummary.summary_from_snapshot(res2026["snapshot"], res2026["start_state"], {"year": -770})
	_check(_canon(end_seed_2026) == _canon(s2026), "T100 seed 2026 summary rebuilt from snapshot (incl. rejected receipt) equals original")

	# ---------------- T10 JSON 临时文件读档 + 续跑 30 日 ----------------
	var rc42: Dictionary = _resume_compare(SEED_A, 330, 30)
	_check(bool(rc42.get("from_ok", false)) and bool(rc42.get("reattach_ok", false)), "T101 seed 42: JSON temp file -> from_snapshot -> reattach handlers ok", JSON.stringify([rc42.get("from_ok", false), rc42.get("from_code", ""), rc42.get("reattach_ok", false), rc42.get("error", "")]))
	_check(bool(rc42.get("state_equal_after_restore", false)) and bool(rc42.get("receipts_equal_after_restore", false)), "T102 seed 42: restored session key_state & receipts equal the pre-save snapshot")
	_check(bool(rc42.get("snapshot_equal", false)) and bool(rc42.get("summary_equal", false)), "T103 seed 42: 330->360 resume-from-disk matches continuous run (snapshot+summary)", JSON.stringify([rc42.get("snapshot_equal", false), rc42.get("summary_equal", false), rc42.get("error", "")]))
	_check(int(rc42.get("days_run", -1)) == 30, "T104 seed 42: resumed segment days_run == 30", str(rc42.get("days_run", -1)))
	_check(bool(rc42.get("tmp_removed", false)), "T105 temp snapshot file removed from OS temp dir")
	_check(bool(rc42.get("snapshot_eq_plain", false)) and bool(rc42.get("summary_eq_plain", false)), "T106 seed 42: resume comparison also equal without number normalization (plain JSON text)")
	var rc2026: Dictionary = _resume_compare(SEED_C, 270, 30)
	_check(bool(rc2026.get("from_ok", false)) and bool(rc2026.get("reattach_ok", false)), "T107 seed 2026: JSON temp file -> from_snapshot -> reattach ok", JSON.stringify([rc2026.get("from_ok", false), rc2026.get("from_code", ""), rc2026.get("reattach_ok", false), rc2026.get("error", "")]))
	_check(bool(rc2026.get("snapshot_equal", false)) and bool(rc2026.get("summary_equal", false)), "T108 seed 2026: 270->300 resume (crosses m10 decision & rejection) matches continuous run", JSON.stringify([rc2026.get("snapshot_equal", false), rc2026.get("summary_equal", false), rc2026.get("error", "")]))
	_check(int(rc2026.get("rejected", -1)) == 1 and int(rc2026.get("accepted", -1)) == 0 and int(rc2026.get("days_run", -1)) == 30, "T109 seed 2026: resumed segment 270->300 has 30 days with the deferred rejection recorded", JSON.stringify([rc2026.get("rejected", -1), rc2026.get("accepted", -1), rc2026.get("days_run", -1)]))
	_check(int(rc2026.get("snapshot_b_keys_count", -1)) == 2 and bool(rc2026.get("state_equal_after_restore", false)), "T110 seed 2026 restored session continues receipt numbering (rcpt-000002 created after reload)")
	_check(bool(rc2026.get("tmp_removed", false)) and bool(rc2026.get("state_equal_after_restore", false)) and bool(rc2026.get("receipts_equal_after_restore", false)), "T111 seed 2026: temp snapshot removed, restored key_state & receipts equal pre-save snapshot")

	# ---------------- 收尾 ----------------
	print("RESULT n1_offline_year_tests pass=%d fail=%d total=%d" % [_pass, _fail, _pass + _fail])
	if _fail > 0:
		quit(1)
	else:
		quit(0)
