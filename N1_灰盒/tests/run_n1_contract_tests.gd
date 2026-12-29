extends SceneTree
## N1 收口 S02 独立门禁测试。
## 只走公开 API（N1LiveSession / N1IntentGateway / W4MinSession），不依赖 dev 的 test_n1_contract_support.gd 内部细节。
## 运行：--headless --path $n1 --script res://tests/run_n1_contract_tests.gd
## 退出码：0=全过，1=有失败。最后一行：N1-CONTRACT RESULT passed=<p> failed=<f> total=<t>

const EconomyLoader = preload("res://godot/scripts/economy/economy_loader.gd")
const DataCatalog = preload("res://godot/scripts/core/data_catalog.gd")
const W4Bridge = preload("res://godot/scripts/economy/w4_bridge.gd")
const N1LiveSession = preload("res://godot/scripts/core/n1_live_session.gd")
const N1IntentGateway = preload("res://godot/scripts/core/n1_intent_gateway.gd")
const W4MinSession = preload("res://godot/scripts/w4/w4_min_session.gd")

var _passed := 0
var _failed := 0
var _total := 0


func _initialize() -> void:
	call_deferred("_run")


func _ok(cond: bool, label: String, detail: String = "") -> void:
	_total += 1
	if cond:
		_passed += 1
	else:
		_failed += 1
		var line := "[FAIL] " + label
		if detail != "":
			line += " :: " + detail
		print(line)


func _canon(v) -> String:
	if typeof(v) == TYPE_DICTIONARY or typeof(v) == TYPE_ARRAY:
		return EconomyLoader.canonical_text(v)
	return str(v)


func _sec(t: String) -> void:
	print("[n1c] " + t)


func _sum_int_dict(d) -> int:
	var total := 0
	for k in d:
		total += int(d[k])
	return total


func _last_ledger_kind(fv: Dictionary) -> String:
	var le: Array = fv.get("last_ledger_entries", [])
	if le.size() == 0:
		return ""
	var last = le.back()
	if typeof(last) != TYPE_DICTIONARY:
		return ""
	return str(last.get("kind", ""))


## ---- 夹具 / 装配 ----

func _load_fixtures() -> Dictionary:
	var lt: Dictionary = EconomyLoader.load_tables_v7()
	if not bool(lt.get("ok", false)):
		return {"ok": false, "error": "load_tables_v7: " + str(lt.get("message", lt.get("error", "")))}
	var clock_cfg: Dictionary = DataCatalog.load_clock_config()["data"]
	var raw_reg: Dictionary = DataCatalog.load_state_registry()["data"]
	var lw: Dictionary = W4Bridge.load_w4_tables()
	if not bool(lw.get("ok", false)):
		return {"ok": false, "error": "load_w4_tables: " + str(lw.get("message", lw.get("error", "")))}
	return {
		"ok": true,
		"w3_tables": lt["tables"],
		"w4_tables": lw["tables"],
		"clock_config": clock_cfg,
		"raw_registry": raw_reg,
	}


func _make_config(fx: Dictionary, seed: int = 42, nation_id: String = "QIN") -> Dictionary:
	return {
		"seed": seed,
		"clock_config": fx["clock_config"],
		"raw_registry": fx["raw_registry"],
		"nation_id": nation_id,
		"w3_tables_v7": fx["w3_tables"],
		"w4_tables_raw": fx["w4_tables"],
		"initial_args": {},
	}


func _build_wired(config: Dictionary) -> Dictionary:
	var sc: Dictionary = N1LiveSession.create(config)
	if not bool(sc.get("ok", false)):
		return {"ok": false, "error": "create: " + str(sc.get("code", "")) + " " + str(sc.get("message", ""))}
	var session = sc["session"]
	var mm: Dictionary = W4MinSession.create(session)
	if not bool(mm.get("ok", false)):
		return {"ok": false, "error": "W4MinSession.create: " + str(mm.get("code", "")) + " " + str(mm.get("message", ""))}
	var module = mm["module"]
	var att: Dictionary = session.attach_handlers(module.handlers(), module.intent_specs())
	if not bool(att.get("ok", false)):
		return {"ok": false, "error": "attach_handlers: " + str(att.get("code", "")) + " " + str(att.get("message", ""))}
	var gw: Dictionary = N1IntentGateway.create(session)
	if not bool(gw.get("ok", false)):
		return {"ok": false, "error": "N1IntentGateway.create: " + str(gw.get("code", "")) + " " + str(gw.get("message", ""))}
	return {"ok": true, "session": session, "gateway": gw["gateway"], "module": module}


func _finish() -> void:
	print("N1-CONTRACT RESULT passed=%d failed=%d total=%d" % [_passed, _failed, _total])
	quit(0 if _failed == 0 else 1)


## ---- 主流程 ----

func _run() -> void:
	var fx := _load_fixtures()
	_ok(bool(fx.get("ok", false)), "0.1 fixtures 加载", str(fx.get("error", "")))
	if not bool(fx.get("ok", false)):
		_finish()
		return
	var config := _make_config(fx, 42)

	_sec("1/9 会话创建")
	_t01_session_creation(config)

	_sec("2/9 tax_policy_set 经 Gateway")
	var w := _build_wired(config)
	_ok(bool(w.get("ok", false)), "2.0 主会话装配", str(w.get("error", "")))
	if not bool(w.get("ok", false)):
		_finish()
		return
	var s0 = w["session"]
	var g0 = w["gateway"]
	_t02_policy_set(s0, g0)

	_sec("3/9 waiver + defer")
	_t03_waiver_defer(s0, g0)

	_sec("4/9 错误路径")
	_t04_errors(s0, g0)

	_sec("5/9 幂等")
	_t05_idempotency(s0, g0)

	_sec("6/9 只读模型")
	_t06_read_model(s0, g0)

	_sec("7/9 快照往返")
	_t07_snapshot(config)

	_sec("8/9 不走捷径 run_days")
	_t08_rundays(config)

	_sec("9/9 汇总")
	_finish()


## ---- 1 会话创建 ----

func _t01_session_creation(config: Dictionary) -> void:
	var ok_res := N1LiveSession.create(config)
	_ok(bool(ok_res.get("ok", false)), "1.1 create 正常 ok:true", str(ok_res.get("code", "")))
	var e1 := N1LiveSession.create({})
	_ok(not bool(e1.get("ok", false)), "1.2 create 空字典 ok:false")
	_ok(str(e1.get("code", "")) != "", "1.2 空字典带 code", str(e1.get("code", "")))
	_ok(str(e1.get("message", "")) != "", "1.2 空字典带 message", str(e1.get("message", "")))
	var bad_seed := config.duplicate(true)
	bad_seed["seed"] = "abc"
	var e2 := N1LiveSession.create(bad_seed)
	_ok(not bool(e2.get("ok", false)), "1.3 create seed='abc' ok:false")
	_ok(str(e2.get("code", "")) == "BAD_CONFIG", "1.3 seed='abc' code=BAD_CONFIG", str(e2.get("code", "")))
	var bad_seed2 := config.duplicate(true)
	bad_seed2["seed"] = {}
	var e3 := N1LiveSession.create(bad_seed2)
	_ok(not bool(e3.get("ok", false)), "1.4 create seed={} ok:false", str(e3.get("code", "")))


## ---- 2 tax_policy_set ----

func _t02_policy_set(s0, g0) -> void:
	var payload := {"household_qian": 6, "client_key": "n1c-policy-ck"}
	var receipt = g0.submit("ai", {"request_id": "n1c-policy-req-1", "kind": "tax_policy_set", "payload": payload})
	_ok(bool(receipt.get("ok", false)), "2.1 tax_policy_set ok:true", str(receipt.get("code", "")))
	_ok(str(receipt.get("status", "")) in ["effective", "submitted"], "2.2 status in effective/submitted", str(receipt.get("status", "")))
	var required := ["receipt_id", "request_id", "actor", "kind", "tick", "ok", "status", "code", "message", "effect", "before", "after", "result", "idempotent_replay", "source"]
	var missing := []
	for k in required:
		if not receipt.has(k):
			missing.append(k)
	_ok(missing.is_empty(), "2.3 receipt 必备键齐全", "missing=" + str(missing))
	_ok(str(receipt.get("receipt_id", "")) != "", "2.4 receipt_id 非空", str(receipt.get("receipt_id", "")))
	var fv: Dictionary = s0.fiscal_view()
	_ok(int(fv["policy"]["household_qian"]) == 6, "2.5 fiscal_view.policy.household_qian==6", str(fv["policy"]["household_qian"]))
	var rm: Dictionary = g0.read_model()
	_ok(int(rm["finance"]["fiscal"]["policy"]["household_qian"]) == 6, "2.6 read_model.finance.fiscal 同值", str(rm["finance"]["fiscal"]["policy"]["household_qian"]))


## ---- 3 waiver + defer ----

func _t03_waiver_defer(s0, g0) -> void:
	var wav = g0.submit("ai", {"request_id": "n1c-waiver-req", "kind": "tax_waiver_apply", "payload": {"region": "qin_qixi", "tax_type": "poll_household", "year": -770, "month": 1, "waive_bp": 500, "client_key": "n1c-waiver-ck"}})
	_ok(bool(wav.get("ok", false)), "3.1 waiver ok:true", str(wav.get("code", "")))
	_ok(_last_ledger_kind(s0.fiscal_view()) == "tax_waiver_apply", "3.2 waiver 进入 ledger", _last_ledger_kind(s0.fiscal_view()))
	var defr = g0.submit("ai", {"request_id": "n1c-defer-req", "kind": "tax_defer_apply", "payload": {"region": "qin_qixi", "tax_type": "poll_household", "year": -770, "month": 1, "defer_months": 2, "client_key": "n1c-defer-ck"}})
	_ok(bool(defr.get("ok", false)), "3.3 defer ok:true", str(defr.get("code", "")))
	_ok(_last_ledger_kind(s0.fiscal_view()) == "tax_defer_apply", "3.4 defer 进入 ledger", _last_ledger_kind(s0.fiscal_view()))


## ---- 4 错误路径 ----

func _t04_errors(s0, g0) -> void:
	var before := _canon(s0.fiscal_view())
	var r1 = g0.submit("hacker", {"request_id": "n1c-err-1", "kind": "tax_policy_set", "payload": {"client_key": "n1c-err-ck"}})
	_ok(not bool(r1.get("ok", false)), "4.1 BAD_ACTOR ok:false")
	_ok(str(r1.get("code", "")) == "BAD_ACTOR", "4.1 BAD_ACTOR code", str(r1.get("code", "")))
	var r2 = g0.submit("ai", {"request_id": "n1c-err-2", "kind": "tax_policy_set", "payload": {"client_key": "n1c-err-ck"}, "extra": 1})
	_ok(not bool(r2.get("ok", false)), "4.2 BAD_ENVELOPE 多顶层字段 ok:false")
	_ok(str(r2.get("code", "")) == "BAD_ENVELOPE", "4.2 BAD_ENVELOPE code", str(r2.get("code", "")))
	var r3 = g0.submit("ai", {"request_id": "bad id", "kind": "tax_policy_set", "payload": {"client_key": "n1c-err-ck"}})
	_ok(not bool(r3.get("ok", false)), "4.3 BAD_ENVELOPE 空格 request_id ok:false")
	_ok(str(r3.get("code", "")) == "BAD_ENVELOPE", "4.3 BAD_ENVELOPE code", str(r3.get("code", "")))
	var r4 = g0.submit("ai", {"request_id": "n1c-err-4", "kind": "totally_unknown", "payload": {}})
	_ok(not bool(r4.get("ok", false)), "4.4 UNKNOWN_INTENT 未知 kind ok:false")
	_ok(str(r4.get("code", "")) == "UNKNOWN_INTENT", "4.4 UNKNOWN_INTENT code", str(r4.get("code", "")))
	var r5 = g0.submit("ui_destiny", {"request_id": "n1c-err-5", "kind": "tax_policy_set", "payload": {"client_key": "n1c-err-ck"}})
	_ok(not bool(r5.get("ok", false)), "4.5 UNKNOWN_INTENT ui_destiny ok:false")
	_ok(str(r5.get("code", "")) == "UNKNOWN_INTENT", "4.5 UNKNOWN_INTENT code", str(r5.get("code", "")))
	var r6 = g0.submit("ai", {"request_id": "n1c-err-6", "kind": "tax_policy_set", "payload": {"household_qian": "abc", "client_key": "n1c-err-ck"}})
	_ok(not bool(r6.get("ok", false)), "4.6 INVALID_PAYLOAD household_qian 字符串 ok:false")
	_ok(str(r6.get("code", "")) == "INVALID_PAYLOAD", "4.6 INVALID_PAYLOAD code", str(r6.get("code", "")))
	var r6b = g0.submit("ai", {"request_id": "n1c-err-6b", "kind": "tax_policy_set", "payload": {"household_qian": 999, "client_key": "n1c-err-ck"}})
	_ok(not bool(r6b.get("ok", false)), "4.6b household_qian=999 ok:false")
	_ok(str(r6b.get("code", "")) == "INVALID_PAYLOAD", "4.6b household_qian=999 网关拦为 INVALID_PAYLOAD", str(r6b.get("code", "")))
	var r7 = g0.submit("ai", {"request_id": "n1c-err-7", "kind": "tax_waiver_apply", "payload": {"region": "nowhere", "tax_type": "poll_household", "year": -770, "month": 1, "waive_bp": 500, "client_key": "n1c-err-ck"}})
	_ok(not bool(r7.get("ok", false)), "4.7 W4 拒绝透传 ok:false")
	_ok(str(r7.get("code", "")) == "W4_VALUE_OUT_OF_RANGE", "4.7 W4 拒绝码", str(r7.get("code", "")))
	_ok(before == _canon(s0.fiscal_view()), "4.9 拒绝类错误后 fiscal 状态不变")
	var c1 = g0.submit("ai", {"request_id": "n1c-conflict-req", "kind": "tax_policy_set", "payload": {"household_qian": 6, "client_key": "n1c-conflict-ck-1"}})
	_ok(bool(c1.get("ok", false)), "4.10 IDEMPOTENCY_CONFLICT 前置成功", str(c1.get("code", "")))
	var before_c2 := _canon(s0.fiscal_view())
	var c2 = g0.submit("ai", {"request_id": "n1c-conflict-req", "kind": "tax_policy_set", "payload": {"household_qian": 8, "client_key": "n1c-conflict-ck-2"}})
	_ok(not bool(c2.get("ok", false)), "4.10 IDEMPOTENCY_CONFLICT ok:false")
	_ok(str(c2.get("code", "")) == "IDEMPOTENCY_CONFLICT", "4.10 IDEMPOTENCY_CONFLICT code", str(c2.get("code", "")))
	_ok(before_c2 == _canon(s0.fiscal_view()), "4.11 冲突拒绝后 fiscal 状态不变")


## ---- 5 幂等 ----

func _t05_idempotency(s0, g0) -> void:
	var req_id := "n1c-idem-req"
	var payload := {"household_qian": 7, "client_key": "n1c-idem-ck"}
	var first = g0.submit("ai", {"request_id": req_id, "kind": "tax_policy_set", "payload": payload})
	_ok(bool(first.get("ok", false)), "5.0 首次提交成功", str(first.get("code", "")))
	var first_id := str(first.get("receipt_id", ""))
	var first_result := _canon(first.get("result", {}))
	var first_before := _canon(first.get("before", {}))
	var first_after := _canon(first.get("after", {}))
	var state_before := _canon(s0.fiscal_view())
	var replay = g0.submit("ai", {"request_id": req_id, "kind": "tax_policy_set", "payload": payload})
	_ok(bool(replay.get("idempotent_replay", false)), "5.1 重放 idempotent_replay==true")
	var replay_id := str(replay.get("receipt_id", ""))
	var rv = s0.receipts_view()
	var last_id := str(rv[rv.size() - 1].get("receipt_id", "")) if rv.size() > 0 else ""
	var prev_id := str(rv[rv.size() - 2].get("receipt_id", "")) if rv.size() > 1 else ""
	_ok(replay_id != first_id and replay_id.begins_with("rcpt-") and last_id == replay_id and prev_id == first_id, "5.2 重放作为新 receipt 递增记录（新 receipt_id，不重用首次 ID；首次 receipt 保留）", "first=" + first_id + " replay=" + replay_id + " last=" + last_id + " prev=" + prev_id)
	_ok(_canon(replay.get("result", {})) == first_result, "5.3 重放 result 相同")
	_ok(_canon(replay.get("before", {})) == first_before, "5.4 重放 before 相同")
	_ok(_canon(replay.get("after", {})) == first_after, "5.5 重放 after 相同")
	_ok(state_before == _canon(s0.fiscal_view()), "5.6 重放后业务状态不变")
	var r_off = g0.submit("offline", {"request_id": req_id, "kind": "tax_policy_set", "payload": {"household_qian": 7, "client_key": "n1c-idem-ck-off"}})
	_ok(bool(r_off.get("ok", false)), "5.7 不同 actor 相同 request_id 各自成功", str(r_off.get("code", "")))


## ---- 6 只读模型 ----

func _t06_read_model(s0, g0) -> void:
	var rm: Dictionary = s0.read_model()
	_ok(typeof(rm) == TYPE_DICTIONARY, "6.1 read_model 返回 Dictionary")
	var js := JSON.stringify(rm)
	var parsed = JSON.parse_string(js)
	_ok(typeof(parsed) == TYPE_DICTIONARY, "6.2 read_model JSON 往返为 Dictionary")
	var top := ["schema_version", "meta", "clock", "available", "headline", "granary", "finance", "officials", "destiny", "ai", "timeline"]
	var miss := []
	for k in top:
		if not rm.has(k):
			miss.append(k)
	_ok(miss.is_empty(), "6.3 顶层键齐全", "missing=" + str(miss))
	_ok(str(rm["meta"]["source"]) == "real_rules", "6.4 meta.source==real_rules", str(rm["meta"]["source"]))
	_ok(bool(rm["meta"]["fixture"]) == false, "6.5 meta.fixture==false")
	_ok(bool(rm["meta"]["read_only"]) == true, "6.6 meta.read_only==true")
	_ok(bool(rm["available"]["officials"]) == false, "6.7 available.officials==false")
	_ok(bool(rm["available"]["destiny"]) == false, "6.8 available.destiny==false")
	_ok(bool(rm["available"]["ai"]) == false, "6.9 available.ai==false")
	var fv: Dictionary = s0.fiscal_view()
	_ok(int(rm["headline"]["treasury_cash_qian"]) == int(fv["treasury_cash_qian"]), "6.10 headline.treasury_cash_qian 与 fiscal_view 相等")
	_ok(int(rm["headline"]["treasury_grain_total"]) == int(fv["treasury_grain_he"]), "6.11 headline.treasury_grain_total 与 fiscal_view 相等")
	_ok(int(rm["headline"]["private_cash_qian_total"]) == _sum_int_dict(fv["private_cash_qian_by_region"]), "6.12 headline.private_cash_qian_total==Σ by_region")
	_ok(int(rm["headline"]["tax_arrears_qian_asof"]) == _sum_int_dict(fv["tax_arrears_cash"]), "6.13 headline.tax_arrears_qian_asof==Σ arrears")
	var gran: Dictionary = rm["granary"]
	var regs: Array = gran["regions"]
	_ok(bool(gran["available"]) == true, "6.14 granary.available==true")
	_ok(regs.size() > 0, "6.15 granary.regions 非空")
	var stock_sum := 0
	var region_ok := true
	for r in regs:
		stock_sum += int(r["stock"])
		if not (r.has("stock") and r.has("capacity") and r.has("accounts")):
			region_ok = false
	_ok(int(gran["total_stock"]) == stock_sum, "6.16 granary.total_stock==Σ regions.stock")
	_ok(region_ok, "6.17 每个 region 有 stock/capacity/accounts")
	_ok(rm["finance"].has("fiscal") and rm["finance"].has("w4_report"), "6.18 finance 含 fiscal 与 w4_report")
	_ok(typeof(rm["timeline"]) == TYPE_ARRAY, "6.19 timeline 是 Array")
	_ok((rm["timeline"] as Array).size() >= 1, "6.20 timeline 至少一条")
	var rmf: Dictionary = s0.read_model(["finance"])
	_ok(rmf.has("finance") and not rmf.has("headline") and not rmf.has("granary") and not rmf.has("timeline"), "6.21 sections=['finance'] 只含 finance", "keys=" + str(rmf.keys()))


## ---- 7 快照往返 ----

func _t07_snapshot(config: Dictionary) -> void:
	var w := _build_wired(config)
	_ok(bool(w.get("ok", false)), "7.0 快照会话装配", str(w.get("error", "")))
	if not bool(w.get("ok", false)):
		return
	var s2 = w["session"]
	var g2 = w["gateway"]
	g2.submit("ai", {"request_id": "snap-policy", "kind": "tax_policy_set", "payload": {"household_qian": 6, "client_key": "snap-ck-1"}})
	g2.submit("ai", {"request_id": "snap-waiver", "kind": "tax_waiver_apply", "payload": {"region": "qin_qixi", "tax_type": "poll_household", "year": -770, "month": 1, "waive_bp": 300, "client_key": "snap-ck-2"}})
	g2.submit("ai", {"request_id": "snap-defer", "kind": "tax_defer_apply", "payload": {"region": "qin_qixi", "tax_type": "poll_household", "year": -770, "month": 1, "defer_months": 2, "client_key": "snap-ck-3"}})
	var snap1_canon := _canon(s2.snapshot())
	var m: Dictionary = s2.snapshot()
	m["next_receipt_no"] = 999999
	(m["receipts"] as Array).clear()
	if typeof(m.get("economy")) == TYPE_DICTIONARY:
		m["economy"]["__probe__"] = "mutated"
	_ok(_canon(s2.snapshot()) == snap1_canon, "7.1 snapshot 深拷贝：篡改返回副本不影响会话")
	var snap: Dictionary = s2.snapshot()
	var js := JSON.stringify(snap)
	var parsed = JSON.parse_string(js)
	_ok(typeof(parsed) == TYPE_DICTIONARY, "7.2 snapshot JSON 往返为 Dictionary")
	var parsed_before := JSON.stringify(parsed)
	var res: Dictionary = N1LiveSession.from_snapshot(parsed, config)
	_ok(bool(res.get("ok", false)), "7.3 from_snapshot ok:true", str(res.get("code", "")) + " " + str(res.get("message", "")))
	_ok(JSON.stringify(parsed) == parsed_before, "7.4 from_snapshot 不修改传入 parsed")
	if not bool(res.get("ok", false)):
		return
	var restored = res["session"]
	_ok(_canon(restored.receipts_view()) == _canon(s2.receipts_view()), "7.5 恢复后 receipts_view 相等")
	_ok(_canon(restored.clock_snapshot()) == _canon(s2.clock_snapshot()), "7.6 恢复后 clock_snapshot 相等")
	_ok(_canon(restored.read_model()) == _canon(s2.read_model()), "7.7 恢复后 read_model 相等")
	var mm2: Dictionary = W4MinSession.create(restored)
	var module2 = mm2["module"]
	restored.attach_handlers(module2.handlers(), module2.intent_specs())
	var gw2 = N1IntentGateway.create(restored)["gateway"]
	var replay = gw2.submit("ai", {"request_id": "snap-policy", "kind": "tax_policy_set", "payload": {"household_qian": 6, "client_key": "snap-ck-1"}})
	_ok(bool(replay.get("idempotent_replay", false)), "7.8 恢复后重放 idempotent_replay==true")
	var newp := {"household_qian": 9, "client_key": "snap-ck-4"}
	g2.submit("ai", {"request_id": "snap-policy-2", "kind": "tax_policy_set", "payload": newp})
	gw2.submit("ai", {"request_id": "snap-policy-2", "kind": "tax_policy_set", "payload": newp})
	_ok(_canon(s2.fiscal_view()) == _canon(restored.fiscal_view()), "7.9 恢复会话续跑 fiscal 一致")
	var bad1 := {"session_schema_version": 999, "seed": 42, "nation_id": "QIN", "economy": {}, "receipts": [], "next_receipt_no": 0}
	var b1 := N1LiveSession.from_snapshot(bad1, config)
	_ok(not bool(b1.get("ok", false)), "7.10 from_snapshot schema_version!=1 ok:false")
	_ok(str(b1.get("code", "")) != "", "7.10 坏档带 code", str(b1.get("code", "")))
	var bad2 := {"session_schema_version": 1, "seed": 42, "nation_id": "QIN", "economy": {}, "receipts": [], "next_receipt_no": "abc"}
	var b2 := N1LiveSession.from_snapshot(bad2, config)
	_ok(not bool(b2.get("ok", false)), "7.11 from_snapshot next_receipt_no 类型错 ok:false")
	_ok(str(b2.get("code", "")) != "", "7.11 坏档带 code", str(b2.get("code", "")))


## ---- 8 不走捷径 run_days ----

func _t08_rundays(config: Dictionary) -> void:
	var w := _build_wired(config)
	_ok(bool(w.get("ok", false)), "8.0 rundays 会话装配", str(w.get("error", "")))
	if not bool(w.get("ok", false)):
		return
	var s3 = w["session"]
	var g3 = w["gateway"]
	var rp = g3.submit("ai", {"request_id": "run-policy", "kind": "tax_policy_set", "payload": {"household_qian": 6, "client_key": "run-ck"}})
	_ok(bool(rp.get("ok", false)), "8.1 Gateway 提交税政成功", str(rp.get("code", "")))
	var clock0: Dictionary = s3.clock_snapshot()
	var treas0: int = int(s3.fiscal_view()["treasury_cash_qian"])
	var r: Dictionary = s3.run_days(15)
	_ok(bool(r.get("ok", false)), "8.2 run_days(15) ok:true", str(r.get("error", "")))
	var clock1: Dictionary = s3.clock_snapshot()
	_ok(int(clock1["days_elapsed"]) == int(clock0["days_elapsed"]) + 15, "8.3 clock 前进 15 天", "from=%s to=%s" % [str(clock0["days_elapsed"]), str(clock1["days_elapsed"])])
	var rm: Dictionary = s3.read_model()
	_ok(int(rm["clock"]["days_elapsed"]) == int(clock1["days_elapsed"]), "8.4 read_model.clock 与实际一致")
	_ok(int(s3.fiscal_view()["treasury_cash_qian"]) != treas0, "8.5 收税日后 treasury_cash_qian 变化", "before=%d after=%d" % [treas0, int(s3.fiscal_view()["treasury_cash_qian"])])
