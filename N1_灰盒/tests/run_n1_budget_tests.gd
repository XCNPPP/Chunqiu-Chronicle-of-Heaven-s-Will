extends SceneTree
## N1 收口 S08 最小预算模块（W4-02 budget）独立门禁测试。
## 只走公开 API（N1LiveSession / N1IntentGateway / W4MinSession / W4BudgetMin）。
## 运行：--headless --path $n1 --script res://tests/run_n1_budget_tests.gd
## 退出码：0=全过，1=有失败。最后一行：N1-BUDGET RESULT passed=<p> failed=<f> total=<t>

const EconomyLoader = preload("res://godot/scripts/economy/economy_loader.gd")
const DataCatalog = preload("res://godot/scripts/core/data_catalog.gd")
const W4Bridge = preload("res://godot/scripts/economy/w4_bridge.gd")
const N1LiveSession = preload("res://godot/scripts/core/n1_live_session.gd")
const N1IntentGateway = preload("res://godot/scripts/core/n1_intent_gateway.gd")
const W4MinSession = preload("res://godot/scripts/w4/w4_min_session.gd")
const W4BudgetMin = preload("res://godot/scripts/w4/w4_budget_min.gd")

var _passed := 0
var _failed := 0
var _total := 0

const REGION := "qin_qixi"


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
	print("[n1b] " + t)


func _sum_int_dict(d) -> int:
	var total := 0
	for k in d:
		total += int(d[k])
	return total


func _cash_sum(fv: Dictionary) -> int:
	return int(fv["treasury_cash_qian"]) + _sum_int_dict(fv["private_cash_qian_by_region"]) + int(fv.get("cash_fee_sink_qian", 0)) + int(fv.get("external_sector_cash_qian", 0))


func _count_ledger_kind(mod, kind: String) -> int:
	var n := 0
	var ledger: Array = mod.budget_view().get("ledger", [])
	for e in ledger:
		if typeof(e) == TYPE_DICTIONARY and str((e as Dictionary).get("kind", "")) == kind:
			n += 1
	return n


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
	var w4module = mm["module"]
	var att: Dictionary = session.attach_handlers(w4module.handlers(), w4module.intent_specs())
	if not bool(att.get("ok", false)):
		return {"ok": false, "error": "attach_handlers(w4): " + str(att.get("code", ""))}
	var bm: Dictionary = W4BudgetMin.create(session)
	if not bool(bm.get("ok", false)):
		return {"ok": false, "error": "W4BudgetMin.create: " + str(bm.get("code", "")) + " " + str(bm.get("message", ""))}
	var budget = bm["module"]
	var att2: Dictionary = session.attach_module("budget", budget)
	if not bool(att2.get("ok", false)):
		return {"ok": false, "error": "attach_module(budget): " + str(att2.get("code", "")) + " " + str(att2.get("message", ""))}
	var att3: Dictionary = session.attach_handlers(budget.handlers(), budget.intent_specs())
	if not bool(att3.get("ok", false)):
		return {"ok": false, "error": "attach_handlers(budget): " + str(att3.get("code", ""))}
	var gw: Dictionary = N1IntentGateway.create(session)
	if not bool(gw.get("ok", false)):
		return {"ok": false, "error": "N1IntentGateway.create: " + str(gw.get("code", ""))}
	return {"ok": true, "session": session, "gateway": gw["gateway"], "module": budget}


func _build_wired_w4_only(config: Dictionary) -> Dictionary:
	var sc: Dictionary = N1LiveSession.create(config)
	if not bool(sc.get("ok", false)):
		return {"ok": false, "error": "create: " + str(sc.get("code", ""))}
	var session = sc["session"]
	var mm: Dictionary = W4MinSession.create(session)
	if not bool(mm.get("ok", false)):
		return {"ok": false, "error": "W4MinSession.create: " + str(mm.get("code", ""))}
	var w4module = mm["module"]
	session.attach_handlers(w4module.handlers(), w4module.intent_specs())
	var gw: Dictionary = N1IntentGateway.create(session)
	if not bool(gw.get("ok", false)):
		return {"ok": false, "error": "N1IntentGateway.create: " + str(gw.get("code", ""))}
	return {"ok": true, "session": session, "gateway": gw["gateway"]}


func _finish() -> void:
	print("N1-BUDGET RESULT passed=%d failed=%d total=%d" % [_passed, _failed, _total])
	quit(0 if _failed == 0 else 1)


## ---- 主流程 ----

func _run() -> void:
	var fx := _load_fixtures()
	_ok(bool(fx.get("ok", false)), "0.1 fixtures 加载", str(fx.get("error", "")))
	if not bool(fx.get("ok", false)):
		_finish()
		return
	var config := _make_config(fx, 42)

	_sec("1 模块创建与默认表")
	_t01_creation(config)

	_sec("2 budget_amend 边界")
	_t02_amend_bounds(config)

	_sec("3 预算窗口 1–15 日")
	_t03_window(config)

	_sec("4 正追加超现金 INSUFFICIENT_FUNDS")
	_t04_insufficient(config)

	_sec("5 预备费释放")
	_t05_release(config)

	_sec("6 正常年可付清 + 月结")
	_t06_normal_year(config)

	_sec("7 欠项固定种子 + 现金守恒 + extra 作废")
	_t07_arrears(config)

	_sec("8 月结幂等")
	_t08_settle_idempotent(config)

	_sec("9 公共工程认领")
	_t09_public_works(config)

	_sec("10 只读模型 + 深拷贝")
	_t10_read_model(config)

	_sec("11 ui_destiny 无预算意图")
	_t11_ui_destiny(config)

	_sec("12 旧档无预算状态")
	_t12_old_snapshot(config)

	_sec("13 JSON 往返续跑一致")
	_t13_roundtrip(config)

	_sec("14 汇总")
	_finish()


## ---- 1 模块创建与默认表 ----

func _t01_creation(config: Dictionary) -> void:
	var w := _build_wired(config)
	_ok(bool(w.get("ok", false)), "1.1 装配成功", str(w.get("error", "")))
	if not bool(w.get("ok", false)):
		return
	var budget = w["module"]
	_ok(budget.has_method("apply_ext"), "1.2 有 apply_ext")
	_ok(budget.has_method("on_day") and budget.has_method("handlers") and budget.has_method("intent_specs"), "1.3 有 on_day/handlers/intent_specs")
	_ok(budget.has_method("snapshot_state") and budget.has_method("restore_state") and budget.has_method("read_model_fragment"), "1.4 有 snapshot/restore/read_model_fragment")
	var bad: Dictionary = W4BudgetMin.create(null)
	_ok(not bool(bad.get("ok", false)) and str(bad.get("code", "")) == "BAD_SESSION", "1.5 空 session 拒绝 BAD_SESSION", str(bad.get("code", "")))
	var view: Dictionary = budget.budget_view()
	var rids: Array = view.get("region_ids", [])
	_ok(rids.size() == 8, "1.6 region_ids 共 8 区", str(rids.size()))
	var fv: Dictionary = w["session"].fiscal_view()
	var fiscal_keys: Array = (fv["private_cash_qian_by_region"] as Dictionary).keys()
	var regions_match := true
	for rid in rids:
		if not fiscal_keys.has(rid):
			regions_match = false
	_ok(regions_match and fiscal_keys.size() == 8, "1.7 defaults 地区与 fiscal 容器一致", "fiscal=" + str(fiscal_keys.size()))
	var snap: Dictionary = budget.snapshot_state()
	var dd: Dictionary = snap.get("defaults", {})
	var cats_ok := true
	for rid in rids:
		if typeof(dd.get(rid)) != TYPE_DICTIONARY:
			cats_ok = false
			continue
		for cat in ["official_salary", "military", "ritual", "relief", "public_works", "reserve"]:
			if not (dd[rid] as Dictionary).has(cat) or int((dd[rid] as Dictionary)[cat]) < 0:
				cats_ok = false
	_ok(cats_ok, "1.8 每区六类非负整数")


## ---- 2 budget_amend 边界 ----

func _t02_amend_bounds(config: Dictionary) -> void:
	var w := _build_wired(config)
	_ok(bool(w.get("ok", false)), "2.0 装配", str(w.get("error", "")))
	if not bool(w.get("ok", false)):
		return
	var s = w["session"]
	var g = w["gateway"]
	var b: W4BudgetMin = w["module"]
	var base := {"region_id": REGION, "category": "military", "client_key": "ck"}
	var p1 = base.duplicate(true)
	p1["amount_qian"] = 100
	p1["client_key"] = "ck-pos"
	var r1 = g.submit("ai", {"request_id": "a-1", "kind": "budget_amend", "payload": p1})
	_ok(bool(r1.get("ok", false)), "2.1 +100 ok", str(r1.get("code", "")))
	_ok(int(r1["result"]["extra"]) == 100, "2.1 extra==100", str(r1["result"]["extra"]))
	var p2 = base.duplicate(true)
	p2["amount_qian"] = -30
	p2["client_key"] = "ck-neg"
	var r2 = g.submit("ai", {"request_id": "a-2", "kind": "budget_amend", "payload": p2})
	_ok(bool(r2.get("ok", false)) and int(r2["result"]["extra"]) == 70, "2.2 -30 后 extra==70", str(r2["result"]["extra"]))
	var p0 = base.duplicate(true)
	p0["amount_qian"] = 0
	p0["client_key"] = "ck-zero"
	var r0 = g.submit("ai", {"request_id": "a-3", "kind": "budget_amend", "payload": p0})
	_ok(not bool(r0.get("ok", false)) and str(r0.get("code", "")) == "INVALID_PAYLOAD", "2.3 amount=0 拒绝", str(r0.get("code", "")))
	var pbig = base.duplicate(true)
	pbig["amount_qian"] = 50001
	pbig["client_key"] = "ck-big"
	var rbig = g.submit("ai", {"request_id": "a-4", "kind": "budget_amend", "payload": pbig})
	_ok(not bool(rbig.get("ok", false)) and str(rbig.get("code", "")) == "INVALID_PAYLOAD", "2.4 +50001 拒绝", str(rbig.get("code", "")))
	var pbig2 = base.duplicate(true)
	pbig2["amount_qian"] = -50001
	pbig2["client_key"] = "ck-big2"
	var rbig2 = g.submit("ai", {"request_id": "a-5", "kind": "budget_amend", "payload": pbig2})
	_ok(not bool(rbig2.get("ok", false)) and str(rbig2.get("code", "")) == "INVALID_PAYLOAD", "2.5 -50001 拒绝", str(rbig2.get("code", "")))
	var pneg = base.duplicate(true)
	pneg["amount_qian"] = -9999
	pneg["client_key"] = "ck-floor"
	var rneg = g.submit("ai", {"request_id": "a-6", "kind": "budget_amend", "payload": pneg})
	_ok(bool(rneg.get("ok", false)) and int(rneg["result"]["extra"]) == 0, "2.6 负向只减未付 extra，地板为 0", str(rneg["result"]["extra"]))
	var pw = base.duplicate(true)
	pw["category"] = "nonsense"
	pw["amount_qian"] = 10
	pw["client_key"] = "ck-wrongcat"
	var rw = g.submit("ai", {"request_id": "a-7", "kind": "budget_amend", "payload": pw})
	_ok(not bool(rw.get("ok", false)) and str(rw.get("code", "")) == "INVALID_PAYLOAD", "2.7 未知类别 网关拦截 INVALID_PAYLOAD", str(rw.get("code", "")))


## ---- 3 预算窗口 ----

func _t03_window(config: Dictionary) -> void:
	var w := _build_wired(config)
	_ok(bool(w.get("ok", false)), "3.0 装配", str(w.get("error", "")))
	if not bool(w.get("ok", false)):
		return
	var s = w["session"]
	var g = w["gateway"]
	s.run_days(15)  # day 1 → day 16
	var p := {"region_id": REGION, "category": "military", "amount_qian": 10, "client_key": "ck-win"}
	var r = g.submit("ai", {"request_id": "w-1", "kind": "budget_amend", "payload": p})
	_ok(not bool(r.get("ok", false)) and str(r.get("code", "")) == "BUDGET_WINDOW_CLOSED", "3.1 day16 拒绝 BUDGET_WINDOW_CLOSED", str(r.get("code", "")))
	var rp := {"region_id": REGION, "to_category": "military", "amount_qian": 10, "client_key": "ck-win-r"}
	var rr = g.submit("ai", {"request_id": "w-2", "kind": "budget_release_reserve", "payload": rp})
	_ok(not bool(rr.get("ok", false)) and str(rr.get("code", "")) == "BUDGET_WINDOW_CLOSED", "3.2 释放 day16 拒绝", str(rr.get("code", "")))


## ---- 4 正追加超现金 ----

func _t04_insufficient(config: Dictionary) -> void:
	var w := _build_wired(config)
	_ok(bool(w.get("ok", false)), "4.0 装配", str(w.get("error", "")))
	if not bool(w.get("ok", false)):
		return
	var s = w["session"]
	var g = w["gateway"]
	var treas := int(s.fiscal_view()["treasury_cash_qian"])
	for i in range(4):
		var p := {"region_id": REGION, "category": "military", "amount_qian": 50000, "client_key": "ck-ins-%d" % i}
		var r = g.submit("ai", {"request_id": "ins-%d" % i, "kind": "budget_amend", "payload": p})
		_ok(bool(r.get("ok", false)), "4.1 +50000×%d ok" % (i + 1), str(r.get("code", "")))
	var p5 := {"region_id": REGION, "category": "military", "amount_qian": 50000, "client_key": "ck-ins-5"}
	var r5 = g.submit("ai", {"request_id": "ins-5", "kind": "budget_amend", "payload": p5})
	_ok(not bool(r5.get("ok", false)) and str(r5.get("code", "")) == "INSUFFICIENT_FUNDS", "4.2 第 5 笔超现金拒绝 INSUFFICIENT_FUNDS", str(r5.get("code", "")))
	_ok(int(s.fiscal_view()["treasury_cash_qian"]) == treas, "4.3 amend 不动现金", "treasury 仍 %d" % treas)


## ---- 5 预备费释放 ----

func _t05_release(config: Dictionary) -> void:
	var w := _build_wired(config)
	_ok(bool(w.get("ok", false)), "5.0 装配", str(w.get("error", "")))
	if not bool(w.get("ok", false)):
		return
	var s = w["session"]
	var g = w["gateway"]
	var b: W4BudgetMin = w["module"]
	s.run_days(29)  # 月 1 结 → 预备费入账
	s.run_days(1)   # day 1/2（窗口开）
	var rb0: int = int(b.budget_view()["reserve_balance"][REGION])
	_ok(rb0 > 0, "5.1 月结后预备费余额 >0", str(rb0))
	var p := {"region_id": REGION, "to_category": "military", "amount_qian": 100, "client_key": "ck-rel"}
	var r = g.submit("ai", {"request_id": "rel-1", "kind": "budget_release_reserve", "payload": p})
	_ok(bool(r.get("ok", false)), "5.2 释放 100 ok", str(r.get("code", "")))
	_ok(int(r["result"]["reserve_balance"]) == rb0 - 100, "5.3 余额减少 100", str(r["result"]["reserve_balance"]))
	_ok(int(r["result"]["extra"]) == 100, "5.4 对应类别 extra +100", str(r["result"]["extra"]))
	var p0 := {"region_id": REGION, "to_category": "military", "amount_qian": 0, "client_key": "ck-rel-0"}
	var r0 = g.submit("ai", {"request_id": "rel-2", "kind": "budget_release_reserve", "payload": p0})
	_ok(not bool(r0.get("ok", false)) and str(r0.get("code", "")) == "INVALID_PAYLOAD", "5.5 amount=0 拒绝", str(r0.get("code", "")))
	var phuge := {"region_id": REGION, "to_category": "military", "amount_qian": 50000, "client_key": "ck-rel-huge"}
	var rhuge = g.submit("ai", {"request_id": "rel-3", "kind": "budget_release_reserve", "payload": phuge})
	_ok(not bool(rhuge.get("ok", false)) and str(rhuge.get("code", "")) == "INSUFFICIENT_FUNDS", "5.6 超额释放拒绝", str(rhuge.get("code", "")))
	var preset := {"region_id": REGION, "to_category": "reserve", "amount_qian": 10, "client_key": "ck-rel-res"}
	var rres = g.submit("ai", {"request_id": "rel-4", "kind": "budget_release_reserve", "payload": preset})
	_ok(not bool(rres.get("ok", false)) and str(rres.get("code", "")) == "INVALID_PAYLOAD", "5.7 to_category=reserve 拒绝", str(rres.get("code", "")))


## ---- 6 正常年可付清 ----

func _t06_normal_year(config: Dictionary) -> void:
	var w := _build_wired(config)
	_ok(bool(w.get("ok", false)), "6.0 装配", str(w.get("error", "")))
	if not bool(w.get("ok", false)):
		return
	var s = w["session"]
	var b: W4BudgetMin = w["module"]
	var r: Dictionary = s.run_days(359)
	_ok(bool(r.get("ok", false)), "6.1 run_days(359) 全年", str(r.get("error", "")))
	var v: Dictionary = b.budget_view()
	var arr_total := 0
	for rid in v["arrears"]:
		for cat in v["arrears"][rid]:
			arr_total += int(v["arrears"][rid][cat])
	_ok(arr_total == 0, "6.2 正常年欠项为 0", str(arr_total))
	_ok(int(s.fiscal_view()["treasury_cash_qian"]) >= 0, "6.3 国库不为负", str(s.fiscal_view()["treasury_cash_qian"]))
	_ok(int(v["reserve_balance"][REGION]) == 2400, "6.4 预备费余额 200×12=2400", str(v["reserve_balance"][REGION]))
	_ok(int(v["paid_this_year"][REGION]["military"]) == 3600, "6.5 military 年付 300×12=3600", str(v["paid_this_year"][REGION]["military"]))
	_ok(_count_ledger_kind(b, "settle_month") == 12, "6.6 全年 12 次月结", str(_count_ledger_kind(b, "settle_month")))
	s.run_days(1)  # day 1/1/-769 → 年重置
	var v2: Dictionary = b.budget_view()
	_ok(int(v2["year"]) == -769, "6.7 年重置后 year==-769", str(v2["year"]))
	_ok(int(v2["paid_this_year"][REGION]["military"]) == 0, "6.8 年重置 paid_this_year 清零", str(v2["paid_this_year"][REGION]["military"]))


## ---- 7 欠项固定种子 + 守恒 + extra 作废 ----

func _t07_arrears(config: Dictionary) -> void:
	var w := _build_wired(config)
	_ok(bool(w.get("ok", false)), "7.0 装配", str(w.get("error", "")))
	if not bool(w.get("ok", false)):
		return
	var s = w["session"]
	var b: W4BudgetMin = w["module"]
	# 固定种子：qin_qixi military base 抬到 400000，其余类别归零，制造确定性欠项。
	var snap: Dictionary = b.snapshot_state()
	var dd: Dictionary = snap["defaults"]
	for rid in dd:
		for cat in dd[rid]:
			dd[rid][cat] = 0
	dd[REGION]["military"] = 400000
	var rr: Dictionary = b.restore_state(snap)
	_ok(bool(rr.get("ok", false)), "7.1 restore 注入欠项种子", str(rr.get("code", "")) + " " + str(rr.get("message", "")))
	# 第 1 天窗口内：正追加 extra=50000（之后现金不够付 extra，应作废）
	var p := {"region_id": REGION, "category": "military", "amount_qian": 50000, "client_key": "ck-arr-extra"}
	var ram = w["gateway"].submit("ai", {"request_id": "arr-extra", "kind": "budget_amend", "payload": p})
	_ok(bool(ram.get("ok", false)), "7.2 欠项种子下 extra +50000", str(ram.get("code", "")))
	s.run_days(28)  # day 29
	var fv_before: Dictionary = s.fiscal_view()
	var sum_before := _cash_sum(fv_before)
	var treas_before := int(fv_before["treasury_cash_qian"])
	s.run_days(1)   # day 30 → 月结
	var fv_after: Dictionary = s.fiscal_view()
	var sum_after := _cash_sum(fv_after)
	var treas_after := int(fv_after["treasury_cash_qian"])
	var v: Dictionary = b.budget_view()
	_ok(sum_before == sum_after, "7.3 月结现金守恒（各现金账户之和不变）", "before=%d after=%d" % [sum_before, sum_after])
	_ok(treas_after >= 0, "7.4 国库不为负", str(treas_after))
	_ok(treas_after <= treas_before, "7.5 月结只支出不增加国库", "%d→%d" % [treas_before, treas_after])
	_ok(int(v["arrears"][REGION]["military"]) > 0, "7.6 military 欠项形成", str(v["arrears"][REGION]["military"]))
	# extra 未付作废：paid + arrears == base（50000 extra 既未付也未进欠项）
	_ok(int(v["paid_month"][REGION]["military"]) + int(v["arrears"][REGION]["military"]) == 400000, "7.7 extra 未付作废（paid+arrears==base）", "paid=%d arrears=%d" % [v["paid_month"][REGION]["military"], v["arrears"][REGION]["military"]])
	_ok(int(v["extra"][REGION]["military"]) == 0, "7.8 extra 月末清零", str(v["extra"][REGION]["military"]))
	# 欠项跨年保留：跑完全年，欠项不因月结清零（只要现金仍不足）
	var arr_at_month1: int = int(v["arrears"][REGION]["military"])
	s.run_days(330)  # 跑到 12/30/-770
	var v_year_end: Dictionary = b.budget_view()
	_ok(int(v_year_end["arrears"][REGION]["military"]) > 0, "7.9 欠项跨月保留（年末仍 >0）", str(v_year_end["arrears"][REGION]["military"]))
	s.run_days(1)  # 1/1/-769 年重置
	var v_year2: Dictionary = b.budget_view()
	_ok(int(v_year2["arrears"][REGION]["military"]) == int(v_year_end["arrears"][REGION]["military"]), "7.10 欠项跨年保留（年重置不清欠项）", str(v_year2["arrears"][REGION]["military"]))


## ---- 8 月结幂等 ----

func _t08_settle_idempotent(config: Dictionary) -> void:
	var w := _build_wired(config)
	_ok(bool(w.get("ok", false)), "8.0 装配", str(w.get("error", "")))
	if not bool(w.get("ok", false)):
		return
	var s = w["session"]
	var b: W4BudgetMin = w["module"]
	s.run_days(29)  # 月 1 结
	var v1: Dictionary = b.budget_view()
	var ym1: String = str(v1["last_settled_year_month"])
	_ok(ym1 == "-770/01", "8.1 月 1 已结 last_settled=-770/01", ym1)
	_ok(_count_ledger_kind(b, "settle_month") == 1, "8.2 月结账本 1 条", str(_count_ledger_kind(b, "settle_month")))
	s.run_days(1)  # day 1/2
	var v2: Dictionary = b.budget_view()
	_ok(str(v2["last_settled_year_month"]) == ym1, "8.3 day1 不重复结", str(v2["last_settled_year_month"]))
	s.run_days(29)  # day 30/2 → 月 2 结
	var v3: Dictionary = b.budget_view()
	_ok(str(v3["last_settled_year_month"]) == "-770/02", "8.4 月 2 已结", str(v3["last_settled_year_month"]))
	_ok(_count_ledger_kind(b, "settle_month") == 2, "8.5 月结账本 2 条（无重复）", str(_count_ledger_kind(b, "settle_month")))


## ---- 9 公共工程认领 ----

func _t09_public_works(config: Dictionary) -> void:
	var w := _build_wired(config)
	_ok(bool(w.get("ok", false)), "9.0 装配", str(w.get("error", "")))
	if not bool(w.get("ok", false)):
		return
	var b: W4BudgetMin = w["module"]
	var avail0 := b.public_works_available(REGION)
	_ok(avail0 == 1200, "9.1 年度可申领 =100×12=1200", str(avail0))
	var c1: Dictionary = b.claim_public_works(REGION, 500)
	_ok(bool(c1.get("ok", false)) and int(c1.get("amount", 0)) == 500, "9.2 认领 500 ok", str(c1.get("amount", "")))
	_ok(b.public_works_available(REGION) == 700, "9.3 剩余 700", str(b.public_works_available(REGION)))
	var c2: Dictionary = b.claim_public_works(REGION, 701)
	_ok(not bool(c2.get("ok", false)) and str(c2.get("code", "")) == "INSUFFICIENT_BUDGET", "9.4 超额认领拒绝 INSUFFICIENT_BUDGET", str(c2.get("code", "")))
	var c3: Dictionary = b.claim_public_works(REGION, -5)
	_ok(not bool(c3.get("ok", false)) and str(c3.get("code", "")) == "INVALID_PAYLOAD", "9.5 负额拒绝", str(c3.get("code", "")))
	var c4: Dictionary = b.claim_public_works("nowhere", 10)
	_ok(not bool(c4.get("ok", false)) and str(c4.get("code", "")) == "BAD_REGION", "9.6 未知地区拒绝", str(c4.get("code", "")))


## ---- 10 只读模型 + 深拷贝 ----

func _t10_read_model(config: Dictionary) -> void:
	var w := _build_wired(config)
	_ok(bool(w.get("ok", false)), "10.0 装配", str(w.get("error", "")))
	if not bool(w.get("ok", false)):
		return
	var b: W4BudgetMin = w["module"]
	var frag: Dictionary = b.read_model_fragment()
	_ok(frag.has("budget") and frag.has("headline_extra"), "10.1 片段含 budget 与 headline_extra", str(frag.keys()))
	_ok(bool(frag["budget"]["available"]) == true and str(frag["budget"]["source"]) == "real_rules", "10.2 available/source==real_rules")
	_ok(frag["headline_extra"].has("budget_arrears_qian_total") and frag["headline_extra"].has("budget_reserve_qian"), "10.3 headline_extra 含欠项合计/预备费余额")
	_ok(frag["budget"].has("public_works_available"), "10.4 budget 含公共工程可申领额度")
	var before := _canon(b.budget_view())
	var frag2: Dictionary = b.read_model_fragment()
	frag2["budget"]["__probe__"] = "mutated"
	frag2["headline_extra"]["__probe__"] = 123
	_ok(_canon(b.budget_view()) == before, "10.5 read_model_fragment 深拷贝，篡改返回不影响模块")
	var frag3: Dictionary = b.read_model_fragment(["finance"])
	_ok(typeof(frag3) == TYPE_DICTIONARY, "10.6 任意 sections 返回 Dictionary")


## ---- 11 ui_destiny 无预算意图 ----

func _t11_ui_destiny(config: Dictionary) -> void:
	var w := _build_wired(config)
	_ok(bool(w.get("ok", false)), "11.0 装配", str(w.get("error", "")))
	if not bool(w.get("ok", false)):
		return
	var g = w["gateway"]
	var r = g.submit("ui_destiny", {"request_id": "ud-1", "kind": "budget_amend", "payload": {"region_id": REGION, "category": "military", "amount_qian": 10, "client_key": "ck-ud"}})
	_ok(not bool(r.get("ok", false)) and str(r.get("code", "")) == "UNKNOWN_INTENT", "11.1 ui_destiny 无预算意图 UNKNOWN_INTENT", str(r.get("code", "")))


## ---- 12 旧档无预算状态 ----

func _t12_old_snapshot(config: Dictionary) -> void:
	var w := _build_wired_w4_only(config)
	_ok(bool(w.get("ok", false)), "12.0 W4-only 装配", str(w.get("error", "")))
	if not bool(w.get("ok", false)):
		return
	var s = w["session"]
	s.run_days(30)
	var snap: Dictionary = s.snapshot()
	var parsed = JSON.parse_string(JSON.stringify(snap))
	var res: Dictionary = N1LiveSession.from_snapshot(parsed, config)
	_ok(bool(res.get("ok", false)), "12.1 旧档 from_snapshot ok", str(res.get("code", "")))
	if not bool(res.get("ok", false)):
		return
	var restored = res["session"]
	var bm: Dictionary = W4BudgetMin.create(restored)
	var mod = bm["module"]
	var att: Dictionary = restored.attach_module("budget", mod)
	_ok(not bool(att.get("ok", false)), "12.2 旧档无预算状态 attach_module 拒绝", str(att.get("code", "")))
	_ok(str(att.get("code", "")) == "MISSING_BUDGET_STATE", "12.3 code==MISSING_BUDGET_STATE", str(att.get("code", "")))


## ---- 13 JSON 往返续跑一致 ----

func _t13_roundtrip(config: Dictionary) -> void:
	var wa := _build_wired(config)
	_ok(bool(wa.get("ok", false)), "13.0 装配", str(wa.get("error", "")))
	if not bool(wa.get("ok", false)):
		return
	var sA = wa["session"]
	var gA = wa["gateway"]
	gA.submit("ai", {"request_id": "rt-1", "kind": "budget_amend", "payload": {"region_id": REGION, "category": "military", "amount_qian": 100, "client_key": "ck-rt"}})
	sA.run_days(29)  # 月 1 结
	var snap: Dictionary = sA.snapshot()
	var parsed = JSON.parse_string(JSON.stringify(snap))
	var res: Dictionary = N1LiveSession.from_snapshot(parsed, config)
	_ok(bool(res.get("ok", false)), "13.1 from_snapshot ok", str(res.get("code", "")) + " " + str(res.get("message", "")))
	if not bool(res.get("ok", false)):
		return
	var sB = res["session"]
	var bm: Dictionary = W4BudgetMin.create(sB)
	var modB = bm["module"]
	var att: Dictionary = sB.attach_module("budget", modB)
	_ok(bool(att.get("ok", false)), "13.2 恢复会话重挂预算模块", str(att.get("code", "")) + " " + str(att.get("message", "")))
	if not bool(att.get("ok", false)):
		return
	sB.attach_handlers(modB.handlers(), modB.intent_specs())
	_ok(_canon(modB.budget_view()) == _canon(wa["module"].budget_view()), "13.3 恢复后预算状态与源一致")
	sA.run_days(1)  # day 1/2
	sB.run_days(1)
	_ok(_canon(modB.budget_view()) == _canon(wa["module"].budget_view()), "13.4 续跑 1 天后预算状态一致")
	_ok(_canon(sB.fiscal_view()) == _canon(sA.fiscal_view()), "13.5 续跑后 fiscal 一致")


## ---- 幂等（client_key） ----

func _t14_client_key_idem(config: Dictionary) -> void:
	var w := _build_wired(config)
	_ok(bool(w.get("ok", false)), "14.0 装配", str(w.get("error", "")))
	if not bool(w.get("ok", false)):
		return
	var g = w["gateway"]
	var p := {"region_id": REGION, "category": "military", "amount_qian": 100, "client_key": "ck-idem"}
	var r1 = g.submit("ai", {"request_id": "id-1", "kind": "budget_amend", "payload": p})
	_ok(bool(r1.get("ok", false)), "14.1 首次 ok", str(r1.get("code", "")))
	var r2 = g.submit("ai", {"request_id": "id-2", "kind": "budget_amend", "payload": p})
	_ok(bool(r2.get("ok", false)) and int(r2["result"]["extra"]) == 100, "14.2 同 client_key 同内容回放，extra 仍 100", str(r2["result"]["extra"]))
	var p2 := {"region_id": REGION, "category": "military", "amount_qian": 200, "client_key": "ck-idem"}
	var r3 = g.submit("ai", {"request_id": "id-3", "kind": "budget_amend", "payload": p2})
	_ok(not bool(r3.get("ok", false)) and str(r3.get("code", "")) == "BUDGET_IDEMPOTENCY_CONFLICT", "14.3 同 client_key 不同内容冲突", str(r3.get("code", "")))
