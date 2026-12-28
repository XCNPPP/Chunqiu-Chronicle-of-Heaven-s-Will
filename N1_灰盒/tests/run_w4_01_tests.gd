extends SceneTree
## W4-01 赋役 T3 门禁测试（只写测试，不改业务代码/数据）。
## 验收基准：D:\AI做游戏\W4_01_dev_contract.md §8 A–G；契约未写处以 W4-01 步骤文档为准。
## 运行：Godot --headless --path <N1_灰盒> --script res://tests/run_w4_01_tests.gd
## 末行固定为：W4-01 RESULT passed=%d failed=%d total=%d；全过 exit 0，有失败 exit 1。

const EconomyLoader = preload("res://godot/scripts/economy/economy_loader.gd")
const DataCatalog = preload("res://godot/scripts/core/data_catalog.gd")
const EconomySession = preload("res://godot/scripts/economy/economy_session.gd")
const GranaryV4 = preload("res://godot/scripts/economy/granary_v4.gd")
const FiscalV1 = preload("res://godot/scripts/economy/fiscal_v1.gd")
const W3V8Bridge = preload("res://godot/scripts/economy/w3_v8_bridge.gd")
const W4Bridge = preload("res://godot/scripts/economy/w4_bridge.gd")
const W4Session = preload("res://godot/scripts/economy/w4_session.gd")

const POLL_ROW_KEYS := ["adult_count", "household_count", "waive_bp", "base_due_qian", "waived_qian", "deferred_qian", "due_deferred_today_qian", "own_due_qian", "collectible_due_qian", "gross_paid_qian", "net_treasury_qian", "fee_qian", "unpaid_qian", "assessed_at_clock"]
const RENT_KEYS := ["region_id", "crop_id", "general_stored_he", "rent_due_he", "rent_paid_he", "general_shortfall_he", "capacity_shortfall_he", "shortfall_he", "rent_year", "clock", "w3_general_fact_id", "bridge_id"]
const DEFERRAL_KEYS := ["deferral_id", "source_month", "defer_months", "due_month", "status", "amount_qian", "paid_qian", "frozen_at_clock"]
const CORVEE_REQ_KEYS := ["seq", "region_id", "work_kind", "requested_days", "quota_days", "granted_days", "shortfall_days", "w3_bridge_id", "w3_request_id", "year", "month", "clock"]
const GRAIN_CROPS := ["broomcorn", "millet", "rice", "soybean", "wheat"]

var passed: int = 0
var failed: int = 0
var total: int = 0
var fail_lines: Array = []
var t_start: int = 0
var w3_tables: Dictionary = {}
var w4_tables: Dictionary = {}
var params: Dictionary = {}
var initial: Dictionary = {}
var clock_cfg: Dictionary = {}
var raw_reg: Dictionary = {}
var region_ids: Array = []
var proj_full: Dictionary = {}


class MockAlloc:
	extends RefCounted
	var calls: Array = []
	var mode: String = "full"
	var fixed: int = 4
	func alloc(region, use, days_needed, demander_id, priority, require_full) -> Dictionary:
		calls.append([region, use, days_needed, demander_id, priority, require_full])
		if mode == "fail":
			return {"ok": false, "code": "W3_MOCK_FAIL", "message": "mock bridge rejected"}
		if mode == "over":
			return {"ok": true, "days_granted": int(days_needed) + 1, "bridge_id": 1, "w3_request_id": 2}
		var g: int = int(days_needed) if mode == "full" else fixed
		return {"ok": true, "days_granted": g, "bridge_id": 1, "w3_request_id": 2}
	func cb() -> Callable:
		return Callable(self, "alloc")


class MockWithdraw:
	extends RefCounted
	var calls: Array = []
	var mode: String = "ok"
	func wd(region, amount, fid) -> Dictionary:
		calls.append([region, amount, fid])
		if mode == "fail":
			return {"ok": false, "code": "W3_GRANARY_INSUFFICIENT", "message": "mock withdraw failed"}
		if mode == "amount_mismatch":
			return {"ok": true, "amount_he": int(amount) + 1, "rent_fact_id": fid, "w3_general_fact_id": 5, "bridge_id": 2}
		if mode == "fid_mismatch":
			return {"ok": true, "amount_he": amount, "rent_fact_id": int(fid) + 1, "w3_general_fact_id": 5, "bridge_id": 2}
		if mode == "bad_fact_id":
			return {"ok": true, "amount_he": amount, "rent_fact_id": fid, "w3_general_fact_id": 0, "bridge_id": 2}
		return {"ok": true, "amount_he": amount, "rent_fact_id": fid, "w3_general_fact_id": 5, "bridge_id": 2}
	func cb() -> Callable:
		return Callable(self, "wd")


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	t_start = Time.get_ticks_msec()
	if not _load_fixtures():
		print("W4-01 fixtures 加载失败，无法运行")
		print("W4-01 RESULT passed=0 failed=1 total=1")
		quit(1)
		return
	print("[W4-01] A 创建/数据 ...")
	_test_A_tables_and_genesis()
	print("[W4-01] B 田租 ...")
	_test_B_rent()
	print("[W4-01] C 口赋/户赋/减免缓征/压力 ...")
	_test_C_poll_tax()
	print("[W4-01] D 力役 ...")
	_test_D_corvee()
	print("[W4-01] E 幂等/日志/回滚 ...")
	_test_E_idempotency_journal_rollback()
	print("[W4-01] F 快照/版本/克隆/篡改 ...")
	_test_F_snapshot()
	print("[W4-01] G 守恒/回归 ...")
	_test_G_conservation_regression()
	var dt: int = Time.get_ticks_msec() - t_start
	print("")
	if failed > 0:
		print("W4-01 FAIL LIST (%d):" % failed)
		for l in fail_lines:
			print(l)
	print("W4-01 elapsed_ms=%d" % dt)
	print("W4-01 RESULT passed=%d failed=%d total=%d" % [passed, failed, passed + failed])
	quit(0 if failed == 0 else 1)


# ============================================================ 夹具与断言助手

func _load_fixtures() -> bool:
	var lt: Dictionary = EconomyLoader.load_tables_v7()
	if not bool(lt.get("ok", false)):
		return false
	w3_tables = lt["tables"]
	clock_cfg = DataCatalog.load_clock_config()["data"]
	raw_reg = DataCatalog.load_state_registry()["data"]
	var lw: Dictionary = W4Bridge.load_w4_tables()
	if not bool(lw.get("ok", false)):
		return false
	w4_tables = lw["tables"]
	params = w4_tables["w4_fiscal_params"]
	initial = w4_tables["w4_initial_treasury"]
	var ri: Dictionary = W4Bridge.region_ids_from_tables(w3_tables)
	if not bool(ri.get("ok", false)):
		return false
	region_ids = ri["region_ids"]
	proj_full = _proj_rows(_qx_proj(), _wb_proj())
	return true


func _s(v: Variant) -> String:
	var t: int = typeof(v)
	if t == TYPE_DICTIONARY or t == TYPE_ARRAY:
		return EconomyLoader.canonical_text(v)
	return str(v)


func _clip(s: String) -> String:
	if s.length() > 420:
		return s.substr(0, 420) + "…"
	return s


func _ck(name: String, cond: bool, expected: String, actual: String) -> void:
	total += 1
	if cond:
		passed += 1
	else:
		failed += 1
		var line: String = "[FAIL] %s | expected=%s | actual=%s" % [name, expected, _clip(actual)]
		fail_lines.append(line)
		print(line)


func _eq(name: String, actual: Variant, expected: Variant) -> void:
	var a: String = _s(actual)
	var e: String = _s(expected)
	_ck(name, a == e, _clip(e), _clip(a))


func _fresh_pure() -> Dictionary:
	return FiscalV1.build_initial_state(params, initial, region_ids)


func _fix_int_policy(st: Dictionary) -> void:
	FiscalV1.tax_policy_set(st, params, {"corvee_months": [1, 2, 10, 11, 12], "busy_months": [3, 4, 5, 6, 7, 8, 9]}, _clk(-770, 1, 1))


func _clk(y: int, m: int, d: int) -> Dictionary:
	return {"year": y, "month": m, "day": d}


func _clock_str(c: Dictionary) -> String:
	return "%d-%02d-%02d" % [int(c["year"]), int(c["month"]), int(c["day"])]


func _sk(v: Variant) -> Array:
	var arr: Array = []
	if typeof(v) == TYPE_DICTIONARY:
		arr = (v as Dictionary).keys()
	elif typeof(v) == TYPE_ARRAY:
		arr = (v as Array).duplicate()
	for i in range(arr.size()):
		arr[i] = str(arr[i])
	arr.sort()
	return arr


func _qx_proj() -> Dictionary:
	return {"regular_total": 5178, "adult_count": 2017, "adult_males_16_59": 1030}


func _wb_proj() -> Dictionary:
	return {"regular_total": 4067, "adult_count": 1576, "adult_males_16_59": 804}


func _proj_rows(qx: Dictionary, wb: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for rid in region_ids:
		out[rid] = {"regular_total": 0, "adult_count": 0, "adult_males_16_59": 0}
	if not qx.is_empty():
		out["qin_qixi"] = qx.duplicate(true)
	if not wb.is_empty():
		out["qin_weibei"] = wb.duplicate(true)
	return out


func _all_cash(f: Dictionary) -> int:
	var t: int = int(f["treasury_cash_qian"]) + int(f["cash_fee_sink_qian"]) + int(f["external_sector_cash_qian"])
	for v in (f["private_cash_qian_by_region"] as Dictionary).values():
		t += int(v)
	return t


func _domestic(f: Dictionary) -> int:
	var t: int = int(f["treasury_cash_qian"])
	for v in (f["private_cash_qian_by_region"] as Dictionary).values():
		t += int(v)
	return t


func _exp_priv(over: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for rid in region_ids:
		out[rid] = int(over.get(rid, 100000))
	return out


func _new_session_result() -> Dictionary:
	return W4Session.create_w4(42, clock_cfg, raw_reg, "QIN", w3_tables, w4_tables, {})


func _must_session(label: String) -> Variant:
	var r: Dictionary = _new_session_result()
	if not bool(r.get("ok", false)):
		_ck(label + " | create_w4", false, "ok=true", "code=%s msg=%s" % [str(r.get("code", "")), str(r.get("message", ""))])
		return null
	return r["session"]


func _row_zero(day_s: String) -> Dictionary:
	return {"adult_count": 0, "household_count": 0, "waive_bp": 0, "base_due_qian": 0, "waived_qian": 0, "deferred_qian": 0, "due_deferred_today_qian": 0, "own_due_qian": 0, "collectible_due_qian": 0, "gross_paid_qian": 0, "net_treasury_qian": 0, "fee_qian": 0, "unpaid_qian": 0, "assessed_at_clock": day_s}


func _find_deferral(f: Dictionary, due_ym: String, rid: String, did: String) -> Dictionary:
	var lst: Array = ((((f["deferrals"] as Dictionary).get(due_ym, {}) as Dictionary).get(rid, {}) as Dictionary).get("poll_household", []) as Array)
	for e in lst:
		if str((e as Dictionary).get("deferral_id", "")) == did:
			return e
	return {}


func _granary_balances(sess: Variant, rid: String) -> Dictionary:
	var g: Dictionary = GranaryV4._g(sess._w3._core, rid)
	var out: Dictionary = {"general": {"sum": 0}, "military": {"sum": 0}, "relief": {"sum": 0}, "seed": {"sum": 0}}
	for lot in (g["lots"] as Array):
		var acc: String = str((lot as Dictionary).get("account", ""))
		if not out.has(acc):
			continue
		var crop: String = str((lot as Dictionary).get("crop_id", ""))
		var q: int = int((lot as Dictionary).get("quantity_he", 0))
		out[acc][crop] = int(out[acc].get(crop, 0)) + q
		out[acc]["sum"] = int(out[acc]["sum"]) + q
	return out


func _reject_w4(name: String, sess: Variant, kind: String, payload: Dictionary, expected_code: String) -> Dictionary:
	var before: String = EconomyLoader.canonical_text(sess.w4_snapshot())
	var res: Dictionary = sess.w4_request(kind, payload)
	var code_s: String = str(res.get("code", ""))
	_ck(name + " | 拒绝", (not bool(res.get("ok", true))) and code_s == expected_code, "fail code=" + expected_code, "ok=%s code=%s msg=%s" % [str(res.get("ok", true)), code_s, str(res.get("message", ""))])
	_eq(name + " | 零副作用", EconomyLoader.canonical_text(sess.w4_snapshot()), before)
	return res


func _ctx_b(avail: int, mw: MockWithdraw, y: int, m: int, d: int) -> Dictionary:
	return {"general_available_he": avail, "withdraw": mw.cb(), "clock": _clk(y, m, d), "rent_year": y}


func _mk_fact(fid: int, region: String, crop: String, gsh: int) -> Dictionary:
	return {"fact_id": fid, "kind": "harvest_yield", "output_kind": "grain", "inventory_posting_status": "POSTED_W3_04_GRANARY", "crop_id": crop, "region_id": region, "general_stored_he": gsh}


# ============================================================ A 创建/数据

func _test_A_tables_and_genesis() -> void:
	var v: Dictionary = W4Bridge.validate_w4_tables(w4_tables)
	_ck("A01 validate_w4_tables 通过", bool(v.get("ok", false)), "ok=true", "code=%s msg=%s" % [str(v.get("code", "")), str(v.get("message", ""))])
	_eq("A02 w4 表顶层键精确", _sk(w4_tables), _sk(["w4_fiscal_params", "w4_initial_treasury"]))
	# 坏表：policy 参数越界
	var bad: Dictionary = w4_tables.duplicate(true)
	bad["w4_fiscal_params"]["land_rent_bp"] = 10001
	var vb: Dictionary = W4Bridge.validate_w4_tables(bad)
	_ck("A03 坏表 land_rent_bp=10001 → W4_TABLES_INVALID", (not bool(vb.get("ok", true))) and str(vb.get("code", "")) == "W4_TABLES_INVALID", "W4_TABLES_INVALID", "code=%s msg=%s" % [str(vb.get("code", "")), str(vb.get("message", ""))])
	var rb: Dictionary = W4Session.create_w4(42, clock_cfg, raw_reg, "QIN", w3_tables, bad, {})
	_ck("A04 create 坏表拒绝", (not bool(rb.get("ok", true))) and str(rb.get("code", "")) == "W4_TABLES_INVALID", "W4_TABLES_INVALID", "code=%s msg=%s" % [str(rb.get("code", "")), str(rb.get("message", ""))])
	# 坏表：初始值不一致
	var bad2: Dictionary = w4_tables.duplicate(true)
	bad2["w4_initial_treasury"]["initial_treasury_cash_qian"] = 199999
	var vb2: Dictionary = W4Bridge.validate_w4_tables(bad2)
	_ck("A05 初始值不一致 → W4_TABLES_INVALID", (not bool(vb2.get("ok", true))) and str(vb2.get("code", "")) == "W4_TABLES_INVALID", "W4_TABLES_INVALID", "code=%s msg=%s" % [str(vb2.get("code", "")), str(vb2.get("message", ""))])
	# 坏表：未知顶层键
	var bad3: Dictionary = w4_tables.duplicate(true)
	bad3["w4_extra_unknown"] = {}
	var vb3: Dictionary = W4Bridge.validate_w4_tables(bad3)
	_ck("A06 未知顶层键 → W4_TABLES_INVALID", (not bool(vb3.get("ok", true))) and str(vb3.get("code", "")) == "W4_TABLES_INVALID", "W4_TABLES_INVALID", "code=%s msg=%s" % [str(vb3.get("code", "")), str(vb3.get("message", ""))])
	# 坏表：collection_day 越界
	var bad4: Dictionary = w4_tables.duplicate(true)
	bad4["w4_fiscal_params"]["collection_day"] = 0
	var vb4: Dictionary = W4Bridge.validate_w4_tables(bad4)
	_ck("A07 collection_day=0 → W4_TABLES_INVALID", (not bool(vb4.get("ok", true))) and str(vb4.get("code", "")) == "W4_TABLES_INVALID", "W4_TABLES_INVALID", "code=%s msg=%s" % [str(vb4.get("code", "")), str(vb4.get("message", ""))])
	# 坏表：月份划分不合法（busy 与 corvee 有交集）
	var bad5: Dictionary = w4_tables.duplicate(true)
	bad5["w4_fiscal_params"]["busy_months"] = [2, 3, 4, 5, 6, 7, 8, 9]
	var vb5: Dictionary = W4Bridge.validate_w4_tables(bad5)
	_ck("A08 月份重叠 → W4_TABLES_INVALID", (not bool(vb5.get("ok", true))) and str(vb5.get("code", "")) == "W4_TABLES_INVALID", "W4_TABLES_INVALID", "code=%s msg=%s" % [str(vb5.get("code", "")), str(vb5.get("message", ""))])
	# genesis
	var s0 = _must_session("A10 genesis")
	if s0 == null:
		return
	var snap: Dictionary = s0.w4_snapshot()
	_eq("A10 snapshot 顶层键", _sk(snap), _sk(["w4_schema_version", "w3", "w4_extra"]))
	_eq("A11 w4_schema_version=1", snap["w4_schema_version"], 1)
	_eq("A12 w3_schema_version=8", snap["w3"]["w3_schema_version"], 8)
	var extra: Dictionary = snap["w4_extra"]
	_eq("A13 w4_extra 7 键", _sk(extra), _sk(["base_w3_hash", "tables_hash", "containers", "rng", "day_closed", "journal", "idempotency"]))
	_eq("A14 rng 形状", extra["rng"], {"version": 1, "streams": {}})
	_eq("A15 day_closed=false", extra["day_closed"], false)
	_eq("A16 journal 空", extra["journal"], [])
	_eq("A17 idempotency 空", extra["idempotency"], {})
	_eq("A18 containers 键", _sk(extra["containers"]), ["fiscal_v1"])
	var f0: Dictionary = s0._fiscal()
	_eq("A19 fiscal 16 键", _sk(f0), _sk(["policy", "treasury_grain_he", "treasury_cash_qian", "private_cash_qian_by_region", "cash_fee_sink_qian", "external_sector_cash_qian", "defense_points_by_region", "rent_settled", "monthly_poll", "waivers", "deferrals", "tax_arrears_cash", "corvee", "distress", "ledger", "seq"]))
	_eq("A20 containers.fiscal_v1 即 _fiscal", EconomyLoader.canonical_text(extra["containers"]["fiscal_v1"]), EconomyLoader.canonical_text(f0))
	_eq("A21 treasury_grain_he=0", f0["treasury_grain_he"], 0)
	_eq("A22 treasury_cash_qian=200000", f0["treasury_cash_qian"], 200000)
	_eq("A23 private 各城 100000", f0["private_cash_qian_by_region"], _exp_priv({}))
	_eq("A24 sink/external=0", [f0["cash_fee_sink_qian"], f0["external_sector_cash_qian"]], [0, 0])
	_eq("A25 defense/arrears=0", [f0["defense_points_by_region"], f0["tax_arrears_cash"]], _sk_pairs_zero())
	_eq("A26 rent_settled/monthly_poll/waivers/deferrals 空", [ (f0["rent_settled"] as Dictionary).size(), (f0["monthly_poll"] as Dictionary).size(), (f0["waivers"] as Dictionary).size(), (f0["deferrals"] as Dictionary).size() ], [0, 0, 0, 0])
	_eq("A27 distress 初值", f0["distress"], {"streak": 0, "active": false, "corvee_bp": 10000, "private_vitality_bp": 10000, "last_ratio_bp": 10000})
	_eq("A28 policy 9 键", _sk(f0["policy"]), _sk(["land_rent_bp", "poll_per_adult_qian", "household_qian", "collection_cost_bp", "corvee_days_per_adult_male", "corvee_month_cap_days", "people_per_household", "busy_months", "corvee_months"]))
	_eq("A29 policy 值", [int(f0["policy"]["land_rent_bp"]), int(f0["policy"]["poll_per_adult_qian"]), int(f0["policy"]["household_qian"]), int(f0["policy"]["collection_cost_bp"]), int(f0["policy"]["corvee_days_per_adult_male"]), int(f0["policy"]["corvee_month_cap_days"]), int(f0["policy"]["people_per_household"])], [1000, 1, 5, 200, 30, 4, 5])
	_eq("A30 policy busy/corvee 月数", [(f0["policy"]["busy_months"] as Array).size(), (f0["policy"]["corvee_months"] as Array).size()], [7, 5])
	_eq("A31 corvee usage/_corvee_requests 初值", [f0["corvee"]["usage"], f0["corvee"]["_corvee_requests"]], [{}, []])
	# genesis 锁丁男 ledger seq=1
	_eq("A32 genesis ledger 只有 1 条", f0["ledger"].size(), 1)
	_eq("A33 genesis seq=1", f0["seq"], 1)
	var le0: Dictionary = f0["ledger"][0]
	_eq("A34 ledger[0] kind=corvee_lock_year", le0["kind"], "corvee_lock_year")
	_eq("A35 ledger[0] seq=1", le0["seq"], 1)
	_eq("A36 ledger[0] clock=-770-01-01", le0["clock"], "-770-01-01")
	_eq("A37 ledger[0] year/month/day", [le0["year"], le0["month"], le0["day"]], [-770, 1, 1])
	var locked: Dictionary = le0["locked"]
	_eq("A38 genesis 锁定 8 城", locked.size(), 8)
	_eq("A39 genesis locked qin_qixi=1030", int(locked.get("qin_qixi", -1)), 1030)
	_eq("A40 genesis locked qin_weibei=804", int(locked.get("qin_weibei", -1)), 804)
	var others_locked_zero: bool = true
	for rid in region_ids:
		if rid != "qin_qixi" and rid != "qin_weibei" and int(locked.get(rid, -1)) != 0:
			others_locked_zero = false
	_ck("A41 其余 6 城锁定 0", others_locked_zero, "all 0", str(locked))
	_eq("A42 ams 与 ledger locked 一致", f0["corvee"]["adult_males_year_start"].get("-770", {}), locked)
	# hash
	var th: String = str(extra["tables_hash"])
	_eq("A43 tables_hash 重算一致", W4Session._compute_tables_hash_of(w4_tables, extra), th)
	_ck("A44 tables_hash 64 位", th.length() == 64, "len=64", "len=%d" % th.length())
	var bh: String = str(extra["base_w3_hash"])
	_eq("A45 base_w3_hash 等于重算值", s0._compute_base_w3_hash(snap["w3"]), bh)
	_ck("A46 base_w3_hash 64 位", bh.length() == 64, "len=64", "len=%d" % bh.length())
	var s0b = _must_session("A47 genesis 第二把")
	if s0b != null:
		_eq("A47 两次创建 tables_hash 稳定", s0b.w4_snapshot()["w4_extra"]["tables_hash"], th)
		_eq("A48 两次创建 base_w3_hash 稳定", s0b.w4_snapshot()["w4_extra"]["base_w3_hash"], bh)
	_eq("A49 clock=-770-01-01", _clock_str(s0.clock_snapshot()), "-770-01-01")
	_eq("A50 初始 all_cash=1000000", _all_cash(f0), 1000000)
	_eq("A51 fiscal_view 19 键", _sk(s0.fiscal_view()), _sk(["ok", "code", "message", "error", "policy", "treasury_grain_he", "treasury_cash_qian", "private_cash_qian_by_region", "cash_fee_sink_qian", "external_sector_cash_qian", "tax_arrears_cash", "corvee_adult_males_year_start", "corvee_usage", "distress", "current_month", "monthly_poll", "last_ledger_entries", "ledger_count", "rent_settled_count"]))
	_eq("A52 fiscal_view current_month", s0.fiscal_view()["current_month"], "-770/01")
	_eq("A53 report_view 键", _sk(s0.w4_report_view()), _sk(["ok", "code", "message", "error", "w4_schema_version", "step", "fiscal", "region_ids", "tables_hash", "day_closed", "clock"]))
	_eq("A54 report_view step", s0.w4_report_view()["step"], "W4-01")
	# 非标准开局时钟：W3 先拒绝（UNSUPPORTED_START_CLOCK），W4 按契约 6.1 包裹为 W4_INVALID_PAYLOAD
	var clock_bad: Dictionary = clock_cfg.duplicate(true)
	clock_bad["start_year"] = -769
	var rb2: Dictionary = W4Session.create_w4(42, clock_bad, raw_reg, "QIN", w3_tables, w4_tables, {})
	_ck("A55 非标准开局时钟拒绝", (not bool(rb2.get("ok", true))) and str(rb2.get("code", "")) == "W4_INVALID_PAYLOAD", "W4_INVALID_PAYLOAD", "code=%s msg=%s err=%s" % [str(rb2.get("code", "")), str(rb2.get("message", "")), str(rb2.get("error", ""))])
	_ck("A56 非标准开局 message 说明 W3 只支持 start_year=-770", str(rb2.get("message", "")).contains("start_year=-770"), "含 start_year=-770", str(rb2.get("message", "")))
	# 说明：契约 6.1 的 W4_INVALID_DATE 因 W3 create_v7 先行拒绝非 -770 开局，在公开 create_w4 路径不可达；
	# 这里按 lead 实测口径断言 W4_INVALID_PAYLOAD 包裹，不对 W4_INVALID_DATE 做不可达断言。


func _sk_pairs_zero() -> Array:
	var defs: Dictionary = {}
	var arr: Dictionary = {}
	for rid in region_ids:
		defs[rid] = 0
		arr[rid] = 0
	return [defs, arr]


# ============================================================ B 田租

func _test_B_rent() -> void:
	# ---------- 纯函数：on_harvest_yield ----------
	var w10 := MockWithdraw.new()
	for i in range(GRAIN_CROPS.size()):
		var crop: String = str(GRAIN_CROPS[i])
		var st: Dictionary = _fresh_pure()
		var mw := MockWithdraw.new()
		var fid: int = 100 + i
		var fact: Dictionary = _mk_fact(fid, "qin_qixi", crop, 10000)
		fact["seed_reserved_he"] = 4000
		var res: Dictionary = FiscalV1.on_harvest_yield(st, params, fact, _ctx_b(10000, mw, -770, 5, 10))
		var rec: Dictionary = res.get("record", {})
		_ck("B01 五谷收租[%s]" % crop, bool(res.get("ok", false)) and int(rec.get("rent_due_he", -1)) == 1000 and int(rec.get("rent_paid_he", -1)) == 1000 and int(rec.get("general_shortfall_he", -1)) == 0 and int(rec.get("capacity_shortfall_he", -1)) == 0 and int(rec.get("shortfall_he", -1)) == 0, "ok due=1000 paid=1000 shortfall=0", _s(res))
		_eq("B02 五谷收租 ledger 增 1[%s]" % crop, st["seq"], 1)
		_eq("B03 五谷收租 treasury_grain_he[%s]" % crop, st["treasury_grain_he"], 1000)
		_eq("B04 五谷收租 withdraw 调用参数[%s]" % crop, mw.calls, [["qin_qixi", 1000, fid]])
		_eq("B05 五谷收租 record 12 键[%s]" % crop, _sk(rec), _sk(RENT_KEYS))
		_eq("B06 五谷收租 record 值[%s]" % crop, rec, {"region_id": "qin_qixi", "crop_id": crop, "general_stored_he": 10000, "rent_due_he": 1000, "rent_paid_he": 1000, "general_shortfall_he": 0, "capacity_shortfall_he": 0, "shortfall_he": 0, "rent_year": -770, "clock": "-770-05-10", "w3_general_fact_id": 5, "bridge_id": 2})
		_eq("B07 五谷收租 rent_settled 键为 fact_id 字符串[%s]" % crop, _sk(st["rent_settled"]), [str(fid)])
		_eq("B08 五谷收租 rent_settled 值[%s]" % crop, st["rent_settled"][str(fid)], rec)
		var le: Dictionary = st["ledger"][st["seq"] - 1]
		_eq("B09 五谷收租 ledger 条目[%s]" % crop, le, {"seq": 1, "kind": "rent_settled", "clock": "-770-05-10", "year": -770, "month": 5, "day": 10, "w3_rent_fact_id": fid, "region_id": "qin_qixi", "crop_id": crop, "rent_due_he": 1000, "rent_paid_he": 1000, "shortfall_he": 0})
		if crop == "wheat":
			var vc: Dictionary = FiscalV1.validate_container(st, params, region_ids)
			_ck("B10 五谷收租后容器校验通过", bool(vc.get("ok", false)), "ok=true", "code=%s msg=%s" % [str(vc.get("code", "")), str(vc.get("message", ""))])
			# 同 fact 二次 on_harvest_yield 幂等
			var st_same: String = EconomyLoader.canonical_text(st)
			var r_again: Dictionary = FiscalV1.on_harvest_yield(st, params, fact, _ctx_b(10000, mw, -770, 5, 10))
			_ck("B11 同 fact 二次 on_harvest_yield replayed", bool(r_again.get("ok", false)) and r_again.get("replayed", false) == true and r_again.get("skipped", false) == false, "ok replayed=true skipped=false", _s(r_again))
			_eq("B12 二次返回 record 与首次一致", r_again.get("record", {}), rec)
			_eq("B13 二次 on_harvest_yield 状态逐字不变", EconomyLoader.canonical_text(st), st_same)
			_eq("B14 二次 on_harvest_yield 未再调 withdraw", mw.calls.size(), 1)
			# 仅按 general_stored_he 计租，不含 seed_reserved
			var st_s: Dictionary = _fresh_pure()
			var mw_s := MockWithdraw.new()
			var f_s: Dictionary = _mk_fact(7, "qin_qixi", "wheat", 1000)
			f_s["seed_reserved_he"] = 5000
			f_s["stored_he"] = 6000
			var rs: Dictionary = FiscalV1.on_harvest_yield(st_s, params, f_s, _ctx_b(100000, mw_s, -770, 5, 10))
			_eq("B15 只按 general_stored_he 计租（不含 seed_reserved）", [int(rs.get("record", {}).get("rent_due_he", -1)), int(rs.get("record", {}).get("rent_paid_he", -1))], [100, 100])
	# 麻不收租 / 条件跳过
	var hemp_fact: Dictionary = _mk_fact(200, "qin_qixi", "hemp", 10000)
	var st_h: Dictionary = _fresh_pure()
	var mw_h := MockWithdraw.new()
	var r_h: Dictionary = FiscalV1.on_harvest_yield(st_h, params, hemp_fact, _ctx_b(10000, mw_h, -770, 5, 10))
	_ck("B16 麻不收租（skipped）", bool(r_h.get("ok", false)) and r_h.get("skipped", false) == true and r_h.get("replayed", false) == false, "ok skipped=true replayed=false", _s(r_h))
	_eq("B17 麻不收租零状态变更", EconomyLoader.canonical_text(st_h), EconomyLoader.canonical_text(_fresh_pure()))
	_eq("B18 麻不收租不调 withdraw", mw_h.calls.size(), 0)
	var kinds_skip := [["sowing", "grain", "wheat", "POSTED_W3_04_GRANARY"], ["harvest_yield", "fiber", "wheat", "POSTED_W3_04_GRANARY"], ["harvest_yield", "grain", "wheat", "PENDING"]]
	var skip_labels := ["非 harvest_yield kind", "非 grain 输出", "非 POSTED_W3_04_GRANARY"]
	for i in range(kinds_skip.size()):
		var kk: Array = kinds_skip[i]
		var fs: Dictionary = {"fact_id": 201 + i, "kind": kk[0], "output_kind": kk[1], "crop_id": kk[2], "inventory_posting_status": kk[3], "region_id": "qin_qixi", "general_stored_he": 10000}
		var st_x: Dictionary = _fresh_pure()
		var mw_x := MockWithdraw.new()
		var rx: Dictionary = FiscalV1.on_harvest_yield(st_x, params, fs, _ctx_b(10000, mw_x, -770, 5, 10))
		_ck("B19 跳过条件[%s]" % str(skip_labels[i]), bool(rx.get("ok", false)) and rx.get("skipped", false) == true, "ok skipped=true", _s(rx))
		_eq("B20 跳过零状态变更[%s]" % str(skip_labels[i]), EconomyLoader.canonical_text(st_x), EconomyLoader.canonical_text(_fresh_pure()))
	# fact 非字典
	var st_nd: Dictionary = _fresh_pure()
	var r_nd: Dictionary = FiscalV1.on_harvest_yield(st_nd, params, "not_a_fact", _ctx_b(10000, MockWithdraw.new(), -770, 5, 10))
	_ck("B21 fact 非字典 → W4_INVALID_PAYLOAD", (not bool(r_nd.get("ok", true))) and str(r_nd.get("code", "")) == "W4_INVALID_PAYLOAD", "W4_INVALID_PAYLOAD", _s(r_nd))
	# 参数非法
	var bad_cases := [
		["B22 fact_id=0", _mk_fact(0, "qin_qixi", "wheat", 1000), 1000, "fact_id 必须为 >=1 整数"],
		["B23 region 非法", _mk_fact(5, "nowhere", "wheat", 1000), 1000, "region_id 非法"],
		["B24 general_stored_he 为负", _mk_fact(5, "qin_qixi", "wheat", -1), 1000, "general_stored_he 必须非负整数"],
	]
	for bc in bad_cases:
		var st_b: Dictionary = _fresh_pure()
		var mw_b := MockWithdraw.new()
		var rb2: Dictionary = FiscalV1.on_harvest_yield(st_b, params, bc[1], _ctx_b(bc[2], mw_b, -770, 5, 10))
		_ck("B25 参数拒绝[%s] → W4_RENT_BRIDGE_REJECTED" % str(bc[0]), (not bool(rb2.get("ok", true))) and str(rb2.get("code", "")) == "W4_RENT_BRIDGE_REJECTED", "W4_RENT_BRIDGE_REJECTED", _s(rb2))
		_eq("B26 参数拒绝零状态变更[%s]" % str(bc[0]), EconomyLoader.canonical_text(st_b), EconomyLoader.canonical_text(_fresh_pure()))
	# 取整：gsh=15 → rent_due=1；gsh=4 → rent_due=0 且不调桥
	var st_r1: Dictionary = _fresh_pure()
	var mw_r1 := MockWithdraw.new()
	var rr1: Dictionary = FiscalV1.on_harvest_yield(st_r1, params, _mk_fact(31, "qin_qixi", "millet", 15), _ctx_b(1000, mw_r1, -770, 5, 10))
	_eq("B27 向下取整 gsh=15 → rent_due=1", [int(rr1.get("record", {}).get("rent_due_he", -1)), int(rr1.get("record", {}).get("rent_paid_he", -1))], [1, 1])
	var st_r0: Dictionary = _fresh_pure()
	var mw_r0 := MockWithdraw.new()
	var rr0: Dictionary = FiscalV1.on_harvest_yield(st_r0, params, _mk_fact(32, "qin_qixi", "millet", 4), _ctx_b(1000, mw_r0, -770, 5, 10))
	_ck("B28 rent_due=0 不收租不调桥", bool(rr0.get("ok", false)) and int(rr0.get("record", {}).get("rent_due_he", -1)) == 0 and int(rr0.get("record", {}).get("rent_paid_he", -1)) == 0 and mw_r0.calls.size() == 0 and int(rr0.get("record", {}).get("bridge_id", -1)) == 0 and int(rr0.get("record", {}).get("w3_general_fact_id", -1)) == 0, "ok due=0 paid=0 calls=0 ids=0", _s(rr0))
	_eq("B29 rent_due=0 记录仍落 rent_settled", st_r0["rent_settled"].has("32"), true)
	# 仓容满：treasury_grain_he 先置 3000
	var st_cap: Dictionary = _fresh_pure()
	st_cap["treasury_grain_he"] = 3000
	var mw_cap := MockWithdraw.new()
	var r_cap: Dictionary = FiscalV1.on_harvest_yield(st_cap, params, _mk_fact(41, "qin_qixi", "wheat", 10000), _ctx_b(10000, mw_cap, -770, 5, 10))
	var rec_cap: Dictionary = r_cap.get("record", {})
	_ck("B30 仓容满 capacity_shortfall=1000", bool(r_cap.get("ok", false)) and int(rec_cap.get("rent_due_he", -1)) == 1000 and int(rec_cap.get("rent_paid_he", -1)) == 0 and int(rec_cap.get("capacity_shortfall_he", -1)) == 1000 and int(rec_cap.get("general_shortfall_he", -1)) == 0 and int(rec_cap.get("shortfall_he", -1)) == 1000, "due=1000 paid=0 capacity_shortfall=1000 general_shortfall=0 shortfall=1000", _s(r_cap))
	_eq("B31 仓容满不调桥", mw_cap.calls.size(), 0)
	_eq("B32 仓容满 treasury_grain_he 不变", st_cap["treasury_grain_he"], 3000)
	_eq("B33 仓容满 bridge ids 为 0", [int(rec_cap.get("w3_general_fact_id", -1)), int(rec_cap.get("bridge_id", -1))], [0, 0])
	_eq("B34 仓容满仍落 rent_settled", st_cap["rent_settled"].has("41"), true)
	# 仓容部分：treasury_grain_he=2600 → 可收 400
	var st_cap2: Dictionary = _fresh_pure()
	st_cap2["treasury_grain_he"] = 2600
	var mw_cap2 := MockWithdraw.new()
	var r_cap2: Dictionary = FiscalV1.on_harvest_yield(st_cap2, params, _mk_fact(42, "qin_qixi", "wheat", 10000), _ctx_b(10000, mw_cap2, -770, 5, 10))
	var rec_cap2: Dictionary = r_cap2.get("record", {})
	_ck("B35 仓容部分 capacity_shortfall=600", bool(r_cap2.get("ok", false)) and int(rec_cap2.get("rent_due_he", -1)) == 1000 and int(rec_cap2.get("rent_paid_he", -1)) == 400 and int(rec_cap2.get("capacity_shortfall_he", -1)) == 600 and int(rec_cap2.get("general_shortfall_he", -1)) == 0 and int(rec_cap2.get("shortfall_he", -1)) == 600, "due=1000 paid=400 cap_short=600 general_short=0 total=600", _s(r_cap2))
	_eq("B36 仓容部分 withdraw 400", mw_cap2.calls, [["qin_qixi", 400, 42]])
	_eq("B37 仓容部分 treasury_grain_he=3000", st_cap2["treasury_grain_he"], 3000)
	# general 可用不足：ctx 注入 avail=500
	var st_gen: Dictionary = _fresh_pure()
	var mw_gen := MockWithdraw.new()
	var r_gen: Dictionary = FiscalV1.on_harvest_yield(st_gen, params, _mk_fact(43, "qin_qixi", "wheat", 10000), _ctx_b(500, mw_gen, -770, 5, 10))
	var rec_gen: Dictionary = r_gen.get("record", {})
	_ck("B38 general 可用不足 general_shortfall=500", bool(r_gen.get("ok", false)) and int(rec_gen.get("rent_due_he", -1)) == 1000 and int(rec_gen.get("rent_paid_he", -1)) == 500 and int(rec_gen.get("general_shortfall_he", -1)) == 500 and int(rec_gen.get("capacity_shortfall_he", -1)) == 0 and int(rec_gen.get("shortfall_he", -1)) == 500, "due=1000 paid=500 general_short=500 cap_short=0 total=500", _s(r_gen))
	_eq("B39 general 可用不足 withdraw 500", mw_gen.calls, [["qin_qixi", 500, 43]])
	_eq("B40 general 可用不足 treasury_grain_he=500", st_gen["treasury_grain_he"], 500)
	# withdraw 失败回滚（纯函数：状态零变更）
	var fail_modes := [["fail", "mock withdraw failed"], ["amount_mismatch", "amount_he 与 rent_paid 不符"], ["fid_mismatch", "rent_fact_id 与 fid 不符"], ["bad_fact_id", "w3_general_fact_id 必须 >=1"]]
	var fail_names := ["桥 ok=false", "桥 amount_he 不符", "桥 rent_fact_id 不符", "桥 w3_general_fact_id<1"]
	for i in range(fail_modes.size()):
		var st_f: Dictionary = _fresh_pure()
		var mw_f := MockWithdraw.new()
		mw_f.mode = str(fail_modes[i][0])
		var r_f: Dictionary = FiscalV1.on_harvest_yield(st_f, params, _mk_fact(50 + i, "qin_qixi", "wheat", 10000), _ctx_b(10000, mw_f, -770, 5, 10))
		_ck("B41 withdraw 失败[%s] → W4_RENT_BRIDGE_REJECTED" % str(fail_names[i]), (not bool(r_f.get("ok", true))) and str(r_f.get("code", "")) == "W4_RENT_BRIDGE_REJECTED" and str(r_f.get("message", "")).contains(str(fail_modes[i][1])), "W4_RENT_BRIDGE_REJECTED 含[%s]" % str(fail_modes[i][1]), _s(r_f))
		_eq("B42 withdraw 失败零状态变更[%s]" % str(fail_names[i]), EconomyLoader.canonical_text(st_f), EconomyLoader.canonical_text(_fresh_pure()))
		_eq("B43 withdraw 失败已调桥 1 次[%s]" % str(fail_names[i]), mw_f.calls.size(), 1)

	# ---------- 真实会话：harvest 夹具 ----------
	var sb = _must_session("B50 实况 harvest")
	if sb != null:
		var rr: Dictionary = sb.run_days(129)
		_ck("B50 run_days(129) ok", bool(rr.get("ok", false)), "ok=true", str(rr.get("code", "")))
		_eq("B51 clock 5/10", _clock_str(sb.clock_snapshot()), "-770-05-10")
		var g0: Dictionary = _granary_balances(sb, "qin_qixi")
		_eq("B52 harvest 前 general 3744", g0["general"]["sum"], 3744)
		_eq("B53 harvest 前 seed 59770", g0["seed"]["sum"], 59770)
		_eq("B54 harvest 前 military 299 / relief 598", [g0["military"]["sum"], g0["relief"]["sum"]], [299, 598])
		var f_pre: Dictionary = sb._fiscal()
		var pre_tc: int = int(f_pre["treasury_cash_qian"])
		var pre_sink: int = int(f_pre["cash_fee_sink_qian"])
		var res: Dictionary = sb.w3_request("harvest", {"region_id": "qin_qixi", "plot_id": "qin_qixi_p02"})
		_ck("B55 harvest 成功", bool(res.get("ok", false)), "ok=true", "code=%s msg=%s" % [str(res.get("code", "")), str(res.get("message", ""))])
		if bool(res.get("ok", false)):
			_eq("B56 harvest facts 数 1", (res.get("facts", []) as Array).size(), 1)
			var fact: Dictionary = res["facts"][0]
			_eq("B57 fact kind", fact.get("kind", ""), "harvest_yield")
			_eq("B58 fact crop_id", fact.get("crop_id", ""), "wheat")
			_ck("B59 fact seed_reserved_he>0", int(fact.get("seed_reserved_he", 0)) > 0, ">0", str(fact.get("seed_reserved_he", 0)))
			var fid: int = int(fact.get("fact_id", 0))
			var gsh: int = int(fact.get("general_stored_he", 0))
			var sres: int = int(fact.get("seed_reserved_he", 0))
			var due_exp: int = int(floor(float(gsh * 1000) / 10000.0))
			var f1: Dictionary = sb._fiscal()
			var rs: Dictionary = f1["rent_settled"]
			_ck("B60 rent_settled 按 fact_id 记录", rs.has(str(fid)), "has %d" % fid, str(rs.keys()))
			var rec: Dictionary = rs.get(str(fid), {})
			_eq("B61 rent_settled 12 键", _sk(rec), _sk(RENT_KEYS))
			_eq("B62 rent_due_he 等于 general_stored_he×10%(向下)", [int(rec.get("general_stored_he", -1)), int(rec.get("rent_due_he", -1))], [gsh, due_exp])
			_eq("B63 rent_paid_he=3000（仓容 3000 截断）", int(rec.get("rent_paid_he", -1)), 3000)
			_eq("B64 capacity_shortfall_he=rent_due-rent_paid", int(rec.get("capacity_shortfall_he", -1)), due_exp - 3000)
			_eq("B65 general_shortfall_he=0", int(rec.get("general_shortfall_he", -1)), 0)
			_eq("B66 shortfall_he=rent_due-rent_paid", int(rec.get("shortfall_he", -1)), due_exp - 3000)
			_eq("B67 rent_year=-770", int(rec.get("rent_year", 0)), -770)
			_eq("B68 clock=-770-05-10", rec.get("clock", ""), "-770-05-10")
			_eq("B69 region_id/crop_id", [rec.get("region_id", ""), rec.get("crop_id", "")], ["qin_qixi", "wheat"])
			_ck("B70 w3_general_fact_id>=1 且 bridge_id>=1", int(rec.get("w3_general_fact_id", 0)) >= 1 and int(rec.get("bridge_id", 0)) >= 1, "both>=1", "w3f=%s bridge=%s" % [str(rec.get("w3_general_fact_id", "")), str(rec.get("bridge_id", ""))])
			_eq("B71 treasury_grain_he 增量==rent_paid_he", f1["treasury_grain_he"], int(rec.get("rent_paid_he", -1)))
			_eq("B72 treasury_grain_he=3000", f1["treasury_grain_he"], 3000)
			# W3 侧：withdrawal 事实与 W4 入账相等
			var core_ledger: Array = sb._w3._core._ledger
			var wd_fact: Dictionary = {}
			var ext_store: int = 0
			for lf in core_ledger:
				var lfd: Dictionary = lf
				if str(lfd.get("kind", "")) == "bridge_general_withdrawal" and int(lfd.get("rent_fact_id", -1)) == fid:
					wd_fact = lfd
				if str(lfd.get("kind", "")) == "store" and str(lfd.get("reason", "")) == "external_store" and int(lfd.get("source_fact_id", -1)) == fid and str(lfd.get("account", "")) == "general":
					ext_store += int(lfd.get("qty_he", 0))
			_ck("B73 W3 有 bridge_general_withdrawal 事实", not wd_fact.is_empty(), "found", "ledger_size=%d" % core_ledger.size())
			_eq("B74 W3 提粮量==W4 treasury_grain_he 增量", int(wd_fact.get("qty_he", -1)), 3000)
			# 仓库余额：seed/military/relief 规则
			var g1: Dictionary = _granary_balances(sb, "qin_qixi")
			_eq("B75 seed 账户只增 seed_reserved_he", g1["seed"]["sum"], int(g0["seed"]["sum"]) + sres)
			_eq("B76 military 余额不变", g1["military"]["sum"], g0["military"]["sum"])
			_eq("B77 relief 余额不变", g1["relief"]["sum"], g0["relief"]["sum"])
			_eq("B78 general 余额 = 前 + general_stored_he + external_store - rent_paid_he", g1["general"]["sum"], int(g0["general"]["sum"]) + gsh + ext_store - int(rec.get("rent_paid_he", 0)))
			_eq("B79 general_stored_he + seed_reserved_he <= 入仓总量增量", gsh + sres <= (int(g1["general"]["sum"]) + int(g1["seed"]["sum"]) - int(g0["general"]["sum"]) - int(g0["seed"]["sum"]) + int(rec.get("rent_paid_he", 0))), true)
			# 现金守恒（harvest 不动现金）
			var f1b: Dictionary = sb._fiscal()
			_eq("B80 harvest 不动现金总量", _all_cash(f1b), 1000000)
			_eq("B81 harvest treasury_cash 不变", f1b["treasury_cash_qian"], pre_tc)
			_eq("B82 harvest sink 不变", f1b["cash_fee_sink_qian"], pre_sink)
			# journal
			var jn: int = (sb._w4_extra["journal"] as Array).size()
			_eq("B83 journal 含 129 run_day + 1 harvest", jn, 130)
			var hj: Dictionary = sb._w4_extra["journal"][jn - 1]
			_eq("B84 harvest journal op", hj.get("op", ""), "w3_request")
			_eq("B85 harvest journal kind", hj.get("kind", ""), "harvest")
			_eq("B86 harvest journal payload", hj.get("payload", {}), {"region_id": "qin_qixi", "plot_id": "qin_qixi_p02"})
			_eq("B87 harvest journal result facts 数", ((hj.get("result", {}) as Dictionary).get("facts", []) as Array).size(), 1)
			# 重复 harvest（同 plot）被 W3 拒绝，快照与 journal 不变
			var snap_after: String = EconomyLoader.canonical_text(sb.w4_snapshot())
			var hr2: Dictionary = sb.w3_request("harvest", {"region_id": "qin_qixi", "plot_id": "qin_qixi_p02"})
			_ck("B88 重复 harvest 被拒（PLOT_HAS_NO_CROP）", not bool(hr2.get("ok", true)), "ok=false", "ok=%s code=%s msg=%s" % [str(hr2.get("ok", true)), str(hr2.get("code", "")), str(hr2.get("message", ""))])
			_eq("B89 重复 harvest journal 不变", (sb._w4_extra["journal"] as Array).size(), jn)
			_eq("B90 重复 harvest 快照逐字不变", EconomyLoader.canonical_text(sb.w4_snapshot()), snap_after)
			_eq("B91 重复 harvest treasury_grain_he 不变", sb._fiscal()["treasury_grain_he"], 3000)

	# ---------- 真实会话：桥失败→整笔 w3_request 回滚 ----------
	var sb2 = _must_session("B95 回滚注入会话")
	if sb2 != null:
		sb2.run_days(129)
		var core = sb2._w3._core
		var fid_fake: int = (core._ledger as Array).size() + 1
		var bv: Dictionary = sb2._w3._bridge._bridge_v1
		bv["withdrawals"].append({"bridge_id": int(bv["seq"]) + 1, "region_id": "qin_qixi", "amount_he": 1, "rent_fact_id": fid_fake, "w3_general_fact_id": 1, "year": -770, "month": 5, "day": 10})
		bv["seq"] = int(bv["seq"]) + 1
		var snap_before: String = EconomyLoader.canonical_text(sb2.w4_snapshot())
		var jn_before: int = (sb2._w4_extra["journal"] as Array).size()
		var idem_before: Array = _sk(sb2._w4_extra["idempotency"])
		var f_before: String = EconomyLoader.canonical_text(sb2._fiscal())
		var g_before: String = _s(_granary_balances(sb2, "qin_qixi"))
		var r_roll: Dictionary = sb2.w3_request("harvest", {"region_id": "qin_qixi", "plot_id": "qin_qixi_p02"})
		_ck("B95 模拟桥冲突→harvest 整笔拒绝 W4_RENT_BRIDGE_REJECTED", (not bool(r_roll.get("ok", true))) and str(r_roll.get("code", "")) == "W4_RENT_BRIDGE_REJECTED", "W4_RENT_BRIDGE_REJECTED", "ok=%s code=%s msg=%s" % [str(r_roll.get("ok", true)), str(r_roll.get("code", "")), str(r_roll.get("message", ""))])
		_ck("B96 失败信息含桥原因", str(r_roll.get("message", "")).contains("同 rent_fact_id 重复调用但载荷不同"), "含桥消息", str(r_roll.get("message", "")))
		_eq("B97 失败后 W3+W4 快照逐字恢复", EconomyLoader.canonical_text(sb2.w4_snapshot()), snap_before)
		_eq("B98 失败后 journal 未追加", (sb2._w4_extra["journal"] as Array).size(), jn_before)
		_eq("B99 失败后 idempotency 不变", _sk(sb2._w4_extra["idempotency"]), idem_before)
		_eq("B100 失败后 fiscal 逐字不变", EconomyLoader.canonical_text(sb2._fiscal()), f_before)
		_eq("B101 失败后 granary 逐字不变", _s(_granary_balances(sb2, "qin_qixi")), g_before)
		_eq("B102 失败后无 rent_settled 残留", (sb2._fiscal()["rent_settled"] as Dictionary).size(), 0)
		_eq("B103 失败后 treasury_grain_he 仍 0", sb2._fiscal()["treasury_grain_he"], 0)
		# 清理注入回执后同会话重试应成功（证明回滚后会话可继续使用）
		var bv2: Dictionary = sb2._w3._bridge._bridge_v1
		bv2["withdrawals"].clear()
		bv2["seq"] = 0
		var r_retry: Dictionary = sb2.w3_request("harvest", {"region_id": "qin_qixi", "plot_id": "qin_qixi_p02"})
		_ck("B104 清理注入后 harvest 成功", bool(r_retry.get("ok", false)), "ok=true", "code=%s msg=%s" % [str(r_retry.get("code", "")), str(r_retry.get("message", ""))])
		_eq("B105 重试后 treasury_grain_he=3000", sb2._fiscal()["treasury_grain_he"], 3000)
		_eq("B106 重试后 journal +1", (sb2._w4_extra["journal"] as Array).size(), jn_before + 1)
		_eq("B107 重试后 rent_settled 1 条", (sb2._fiscal()["rent_settled"] as Dictionary).size(), 1)

	# ---------- 12/30 封账 ----------
	var sc = _must_session("B110 封账会话")
	if sc != null:
		var rr2: Dictionary = sc.run_days(359)
		_ck("B110 run_days(359) ok", bool(rr2.get("ok", false)), "ok=true", str(rr2.get("code", "")))
		_eq("B111 clock 12/30", _clock_str(sc.clock_snapshot()), "-770-12-30")
		_eq("B112 day_closed=true", sc._w4_extra["day_closed"], true)
		_eq("B113 至 12 月共 12 次评税后 ledger seq=193", sc._fiscal()["seq"], 193)
		var jn0: int = (sc._w4_extra["journal"] as Array).size()
		_eq("B114 journal=359（仅 run_day）", jn0, 359)
		var snap0: String = EconomyLoader.canonical_text(sc.w4_snapshot())
		var r_w4: Dictionary = sc.w4_request("tax_policy_set", {"household_qian": 6, "client_key": "closed1"})
		_ck("B115 封账期 w4_request → W4_DAY_CLOSED", (not bool(r_w4.get("ok", true))) and str(r_w4.get("code", "")) == "W4_DAY_CLOSED", "W4_DAY_CLOSED", "ok=%s code=%s msg=%s" % [str(r_w4.get("ok", true)), str(r_w4.get("code", "")), str(r_w4.get("message", ""))])
		var r_w3: Dictionary = sc.w3_request("sow", {"region_id": "qin_qixi"})
		_ck("B116 封账期 w3_request(非 harvest) → W4_DAY_CLOSED", (not bool(r_w3.get("ok", true))) and str(r_w3.get("code", "")) == "W4_DAY_CLOSED", "W4_DAY_CLOSED", "ok=%s code=%s msg=%s" % [str(r_w3.get("ok", true)), str(r_w3.get("code", "")), str(r_w3.get("message", ""))])
		_eq("B117 封账拒绝零副作用", EconomyLoader.canonical_text(sc.w4_snapshot()), snap0)
		var hr3: Dictionary = sc.w3_request("harvest", {"region_id": "qin_qixi", "plot_id": "qin_qixi_p02"})
		_ck("B118 封账期 harvest 仍成功", bool(hr3.get("ok", false)), "ok=true", "code=%s msg=%s" % [str(hr3.get("code", "")), str(hr3.get("message", ""))])
		if bool(hr3.get("ok", false)):
			_eq("B119 封账 harvest facts 数 1", (hr3.get("facts", []) as Array).size(), 1)
			var hf: Dictionary = hr3["facts"][0]
			var rec2: Dictionary = sc._fiscal()["rent_settled"].get(str(int(hf.get("fact_id", 0))), {})
			_eq("B120 封账 harvest 租记录存在且 12 键", _sk(rec2), _sk(RENT_KEYS))
			_eq("B121 封账 harvest 租归属旧年 rent_year=-770", int(rec2.get("rent_year", 0)), -770)
			_eq("B122 封账 harvest 租 clock=-770-12-30", rec2.get("clock", ""), "-770-12-30")
			_eq("B123 封账 harvest rent_paid_he=2980", int(rec2.get("rent_paid_he", -1)), 2980)
			_eq("B124 封账 harvest treasury_grain_he=2980", sc._fiscal()["treasury_grain_he"], 2980)
			_eq("B125 封账 harvest ledger seq=194", sc._fiscal()["seq"], 194)
			_eq("B126 封账 harvest 后 day_closed 仍 true", sc._w4_extra["day_closed"], true)
			_eq("B127 封账 harvest journal +1", (sc._w4_extra["journal"] as Array).size(), jn0 + 1)
		var nd: Dictionary = sc.run_day()
		_ck("B128 次日 run_day ok", bool(nd.get("ok", false)), "ok=true", str(nd.get("code", "")))
		_eq("B129 clock=-769-01-01", _clock_str(sc.clock_snapshot()), "-769-01-01")
		_eq("B130 day_closed 解除", sc._w4_extra["day_closed"], false)
		var ams: Dictionary = sc._fiscal()["corvee"]["adult_males_year_start"]
		_ck("B131 -769 年自动锁定 8 城", ams.has("-769") and (ams["-769"] as Dictionary).size() == 8, "8 城", str(ams.get("-769", {})))
		_eq("B132 -769 qin_qixi=1085", int((ams.get("-769", {}) as Dictionary).get("qin_qixi", -1)), 1085)
		_eq("B133 -769 qin_weibei=848", int((ams.get("-769", {}) as Dictionary).get("qin_weibei", -1)), 848)
		_eq("B134 -769 其余 6 城为 0", (ams.get("-769", {}) as Dictionary).get("jin_fenghui", -1), 0)
		_eq("B135 旧年 -770 锁保留 qin_qixi=1030", int((ams.get("-770", {}) as Dictionary).get("qin_qixi", -1)), 1030)
		var lock_year_entries: int = 0
		for le in (sc._fiscal()["ledger"] as Array):
			if str((le as Dictionary).get("kind", "")) == "corvee_lock_year":
				lock_year_entries += 1
		_eq("B136 -770 与 -769 各锁一次（共 2 条 corvee_lock_year）", lock_year_entries, 2)
		var ok_open: Dictionary = sc.w4_request("tax_policy_set", {"household_qian": 6, "client_key": "open1"})
		_ck("B137 1/1 后 w4_request 恢复可用", bool(ok_open.get("ok", false)), "ok=true", "code=%s msg=%s" % [str(ok_open.get("code", "")), str(ok_open.get("message", ""))])

	# ---------- v7 会话无桥：withdraw 包装 → W4_BRIDGE_UNAVAILABLE ----------
	var v7r: Dictionary = EconomySession.create_v7(42, clock_cfg, raw_reg, "QIN", w3_tables, {})
	_ck("B140 v7 会话创建成功", bool(v7r.get("ok", false)), "ok=true", "code=%s msg=%s" % [str(v7r.get("code", "")), str(v7r.get("message", ""))])
	if bool(v7r.get("ok", false)):
		var v7 = v7r["session"]
		var b7 = W3V8Bridge.new()
		b7._core = v7._core
		b7._rules = v7._rules
		var wr7: Dictionary = b7.bridge_withdraw_general_to_treasury("qin_qixi", 1, 1)
		_ck("B141 v7 会话 withdraw → W4_BRIDGE_UNAVAILABLE", (not bool(wr7.get("ok", true))) and str(wr7.get("code", "")) == "W4_BRIDGE_UNAVAILABLE", "W4_BRIDGE_UNAVAILABLE", "ok=%s code=%s msg=%s" % [str(wr7.get("ok", true)), str(wr7.get("code", "")), str(wr7.get("message", ""))])
		var lr7: Dictionary = b7.bridge_labor_allocate("qin_qixi", "w4_corvee", 1, "w4_corvee", 6, false)
		_ck("B142 v7 会话 labor_allocate → W4_BRIDGE_UNAVAILABLE", (not bool(lr7.get("ok", true))) and str(lr7.get("code", "")) == "W4_BRIDGE_UNAVAILABLE", "W4_BRIDGE_UNAVAILABLE", "ok=%s code=%s msg=%s" % [str(lr7.get("ok", true)), str(lr7.get("code", "")), str(lr7.get("message", ""))])


# ============================================================ C 口赋/户赋/减免缓征/压力

func _test_C_poll_tax() -> void:
	# C01–C09 投影与手算 cohorts 一致；W3 只为活跃国建区域，其余 6 城全 0
	var sc0 = _must_session("C00 投影会话")
	if sc0 != null:
		var projs: Dictionary = W4Bridge.projections(sc0._w3._core._state, region_ids)
		_ck("C01 projections 返回 8 城", projs.size() == region_ids.size(), "8", str(projs.size()))
		for rid in region_ids:
			var manual: Dictionary = _manual_proj(sc0, rid)
			_eq("C02 投影 qin_qixi 规则值" if rid == "qin_qixi" else ("C03 投影 qin_weibei 规则值" if rid == "qin_weibei" else "C04 投影 %s 全 0" % rid), projs.get(rid, {}), manual)
		_eq("C05 qin_qixi 投影精确值", projs.get("qin_qixi", {}), {"regular_total": 5178, "adult_count": 2017, "adult_males_16_59": 1030})
		_eq("C06 qin_weibei 投影精确值", projs.get("qin_weibei", {}), {"regular_total": 4067, "adult_count": 1576, "adult_males_16_59": 804})
		var z_ok: bool = true
		for rid in region_ids:
			if rid != "qin_qixi" and rid != "qin_weibei":
				var pd: Dictionary = projs.get(rid, {})
				if int(pd.get("regular_total", -1)) != 0 or int(pd.get("adult_count", -1)) != 0 or int(pd.get("adult_males_16_59", -1)) != 0:
					z_ok = false
		_ck("C07 其余 6 城投影全 0", z_ok, "all zero", str(projs))

	# ---------- 会话 S1：减免+缓征+跨月到期+4/15 冲抵 ----------
	var s1 = _must_session("C10 评税会话")
	if s1 != null:
		var w1: Dictionary = s1.w4_request("tax_waiver_apply", {"region": "qin_qixi", "tax_type": "poll_household", "year": -770, "month": 1, "waive_bp": 1000, "client_key": "w1"})
		_ck("C10 1 月减免登记成功", bool(w1.get("ok", false)) and str(w1.get("code", "")) == "OK", "ok code=OK", "code=%s msg=%s" % [str(w1.get("code", "")), str(w1.get("message", ""))])
		_eq("C11 减免返回键", _sk(w1), _sk(["ok", "code", "message", "error", "kind", "region_id", "tax_type", "target_month", "waive_bp"]))
		_eq("C12 减免返回 kind/target_month/waive_bp", [w1.get("kind", ""), w1.get("target_month", ""), int(w1.get("waive_bp", -1))], ["tax_waiver_apply", "-770/01", 1000])
		_eq("C13 waivers 落盘", s1._fiscal()["waivers"], {"-770/01": {"qin_qixi": {"poll_household_bp": 1000}}})
		_eq("C14 减免不写 monthly_poll", (s1._fiscal()["monthly_poll"] as Dictionary).size(), 0)
		_eq("C15 减免 ledger seq=2 且末条 kind", [s1._fiscal()["seq"], s1._fiscal()["ledger"][1]["kind"]], [2, "tax_waiver_apply"])
		var d1: Dictionary = s1.w4_request("tax_defer_apply", {"region": "qin_qixi", "tax_type": "poll_household", "year": -770, "month": 1, "defer_months": 3, "client_key": "d1"})
		_ck("C16 1 月缓征 3 月登记成功", bool(d1.get("ok", false)), "ok", "code=%s msg=%s" % [str(d1.get("code", "")), str(d1.get("message", ""))])
		_eq("C17 缓征返回键", _sk(d1), _sk(["ok", "code", "message", "error", "kind", "region_id", "tax_type", "target_month", "defer_months", "due_month", "deferral"]))
		_eq("C18 缓征 due_month=-770/04", d1.get("due_month", ""), "-770/04")
		var d1e: Dictionary = d1.get("deferral", {})
		_eq("C19 deferral entry 8 键", _sk(d1e), _sk(DEFERRAL_KEYS))
		_eq("C20 缓征 entry 初值=d_0003 scheduled", d1e, {"deferral_id": "d_0003", "source_month": "-770/01", "defer_months": 3, "due_month": "-770/04", "status": "scheduled", "amount_qian": 0, "paid_qian": 0, "frozen_at_clock": ""})
		_eq("C21 deferrals 落盘结构", s1._fiscal()["deferrals"], {"-770/04": {"qin_qixi": {"poll_household": [d1e]}}})
		_eq("C22 缓征不写 monthly_poll", (s1._fiscal()["monthly_poll"] as Dictionary).size(), 0)
		_eq("C23 缓征后 ledger seq=3 末条 kind", [s1._fiscal()["seq"], s1._fiscal()["ledger"][2]["kind"]], [3, "tax_defer_apply"])
		var w2: Dictionary = s1.w4_request("tax_waiver_apply", {"region": "qin_qixi", "tax_type": "poll_household", "year": -770, "month": 2, "waive_bp": 5000, "client_key": "w2"})
		_ck("C24 2 月减免 5000 登记成功", bool(w2.get("ok", false)), "ok", "code=%s msg=%s" % [str(w2.get("code", "")), str(w2.get("message", ""))])
		var d2: Dictionary = s1.w4_request("tax_defer_apply", {"region": "qin_qixi", "tax_type": "poll_household", "year": -770, "month": 2, "defer_months": 2, "client_key": "d2"})
		_ck("C25 2 月缓征 2 月登记成功", bool(d2.get("ok", false)), "ok", "code=%s msg=%s" % [str(d2.get("code", "")), str(d2.get("message", ""))])
		_eq("C26 第二个 deferral_id=d_0005 due=-770/04", [str((d2.get("deferral", {}) as Dictionary).get("deferral_id", "")), str(d2.get("due_month", ""))], ["d_0005", "-770/04"])
		_eq("C27 4 条登记后 ledger seq=5", s1._fiscal()["seq"], 5)

		var r1: Dictionary = s1.run_days(14)
		_ck("C30 run_days(14) 到 1/15", bool(r1.get("ok", false)) and _clock_str(s1.clock_snapshot()) == "-770-01-15", "ok -770-01-15", "ok=%s clock=%s code=%s" % [str(r1.get("ok", false)), _clock_str(s1.clock_snapshot()), str(r1.get("code", ""))])
		var f: Dictionary = s1._fiscal()
		_eq("C31 1/15 后 ledger seq=21", f["seq"], 21)
		var jan: Dictionary = f["monthly_poll"].get("-770/01", {})
		_eq("C32 1/15 评税 8 城", jan.size(), 8)
		_eq("C33 1/15 qin_qixi 行", jan.get("qin_qixi", {}), _jan_qixi_row())
		_eq("C34 1/15 qin_qixi 行 14 键", _sk(jan.get("qin_qixi", {})), _sk(POLL_ROW_KEYS))
		_eq("C35 1/15 qin_weibei 行", jan.get("qin_weibei", {}), _weibei_row("-770-01-15"))
		var z1: bool = true
		var zlist: Array = []
		for rid in region_ids:
			if rid != "qin_qixi" and rid != "qin_weibei":
				if EconomyLoader.canonical_text(jan.get(rid, {})) != EconomyLoader.canonical_text(_row_zero("-770-01-15")):
					z1 = false
					zlist.append(rid)
		_ck("C36 1/15 其余 6 城零行", z1, "all zero rows", str(zlist))
		_eq("C37 1/15 treasury_cash_qian=205533（weibei 税后）", f["treasury_cash_qian"], 205533)
		_eq("C38 1/15 cash_fee_sink_qian=113", f["cash_fee_sink_qian"], 113)
		_eq("C39 1/15 private：weibei 94354 其余 100000", f["private_cash_qian_by_region"], _exp_priv({"qin_weibei": 94354}))
		_eq("C40 1/15 all_cash 守恒=1000000", _all_cash(f), 1000000)
		_eq("C41 1/15 domestic + sink 守恒", _domestic(f) + int(f["cash_fee_sink_qian"]), 1000000)
		_eq("C42 1/15 d_0003 → pending 6478 frozen=-770-01-15", _find_deferral(f, "-770/04", "qin_qixi", "d_0003"), {"deferral_id": "d_0003", "source_month": "-770/01", "defer_months": 3, "due_month": "-770/04", "status": "pending", "amount_qian": 6478, "paid_qian": 0, "frozen_at_clock": "-770-01-15"})
		_eq("C43 1/15 d_0005 仍 scheduled 0", _find_deferral(f, "-770/04", "qin_qixi", "d_0005"), {"deferral_id": "d_0005", "source_month": "-770/02", "defer_months": 2, "due_month": "-770/04", "status": "scheduled", "amount_qian": 0, "paid_qian": 0, "frozen_at_clock": ""})
		_eq("C44 1/15 qin_qixi 现金未扣（collectible=0）", f["private_cash_qian_by_region"]["qin_qixi"], 100000)
		_eq("C45 1/15 tax_arrears_cash 全 0", f["tax_arrears_cash"], _exp_priv({}).keys().reduce(func(acc, k): acc[k] = 0; return acc, {}))

		var r2: Dictionary = s1.run_days(30)
		_ck("C50 run_days(30) 到 2/15", bool(r2.get("ok", false)) and _clock_str(s1.clock_snapshot()) == "-770-02-15", "ok -770-02-15", "ok=%s clock=%s" % [str(r2.get("ok", false)), _clock_str(s1.clock_snapshot())])
		f = s1._fiscal()
		_eq("C51 2/15 后 ledger seq=37", f["seq"], 37)
		var feb: Dictionary = f["monthly_poll"].get("-770/02", {})
		_eq("C52 2/15 评税 8 城", feb.size(), 8)
		_eq("C53 2/15 qin_qixi 行（先免后缓：own_due=3599 deferred=3599 collectible=0）", feb.get("qin_qixi", {}), {"adult_count": 2017, "household_count": 1036, "waive_bp": 5000, "base_due_qian": 7197, "waived_qian": 3598, "deferred_qian": 3599, "due_deferred_today_qian": 0, "own_due_qian": 3599, "collectible_due_qian": 0, "gross_paid_qian": 0, "net_treasury_qian": 0, "fee_qian": 0, "unpaid_qian": 0, "assessed_at_clock": "-770-02-15"})
		_eq("C54 2/15 qin_weibei 行", feb.get("qin_weibei", {}), _weibei_row("-770-02-15"))
		_eq("C55 2/15 qin_weibei 现金 88708", f["private_cash_qian_by_region"]["qin_weibei"], 88708)
		_eq("C56 2/15 treasury=211066 sink=226", [f["treasury_cash_qian"], f["cash_fee_sink_qian"]], [211066, 226])
		_eq("C57 2/15 d_0005 → pending 3599 frozen=-770-02-15", _find_deferral(f, "-770/04", "qin_qixi", "d_0005"), {"deferral_id": "d_0005", "source_month": "-770/02", "defer_months": 2, "due_month": "-770/04", "status": "pending", "amount_qian": 3599, "paid_qian": 0, "frozen_at_clock": "-770-02-15"})
		_eq("C58 2/15 d_0003 仍 pending 6478", _find_deferral(f, "-770/04", "qin_qixi", "d_0003"), {"deferral_id": "d_0003", "source_month": "-770/01", "defer_months": 3, "due_month": "-770/04", "status": "pending", "amount_qian": 6478, "paid_qian": 0, "frozen_at_clock": "-770-01-15"})
		_eq("C59 2/15 all_cash 守恒=1000000", _all_cash(f), 1000000)

		var r3: Dictionary = s1.run_days(30)
		_ck("C60 run_days(30) 到 3/15", bool(r3.get("ok", false)) and _clock_str(s1.clock_snapshot()) == "-770-03-15", "ok -770-03-15", "ok=%s clock=%s" % [str(r3.get("ok", false)), _clock_str(s1.clock_snapshot())])
		f = s1._fiscal()
		_eq("C61 3/15 后 ledger seq=53", f["seq"], 53)
		var mar: Dictionary = f["monthly_poll"].get("-770/03", {})
		_eq("C62 3/15 qin_qixi 行（无减免无缓征：收 7197 fee=144 net=7053）", mar.get("qin_qixi", {}), {"adult_count": 2017, "household_count": 1036, "waive_bp": 0, "base_due_qian": 7197, "waived_qian": 0, "deferred_qian": 0, "due_deferred_today_qian": 0, "own_due_qian": 7197, "collectible_due_qian": 7197, "gross_paid_qian": 7197, "net_treasury_qian": 7053, "fee_qian": 144, "unpaid_qian": 0, "assessed_at_clock": "-770-03-15"})
		_eq("C63 3/15 qin_weibei 行", mar.get("qin_weibei", {}), _weibei_row("-770-03-15"))
		_eq("C64 3/15 现金：qixi 92803 weibei 83062", [f["private_cash_qian_by_region"]["qin_qixi"], f["private_cash_qian_by_region"]["qin_weibei"]], [92803, 83062])
		_eq("C65 3/15 treasury=223652 sink=483", [f["treasury_cash_qian"], f["cash_fee_sink_qian"]], [223652, 483])
		_eq("C66 3/15 d_0003/d_0005 仍 pending", [str(_find_deferral(f, "-770/04", "qin_qixi", "d_0003").get("status", "")), str(_find_deferral(f, "-770/04", "qin_qixi", "d_0005").get("status", ""))], ["pending", "pending"])
		_eq("C67 3/15 all_cash 守恒=1000000", _all_cash(f), 1000000)

		var r4: Dictionary = s1.run_days(30)
		_ck("C70 run_days(30) 到 4/15", bool(r4.get("ok", false)) and _clock_str(s1.clock_snapshot()) == "-770-04-15", "ok -770-04-15", "ok=%s clock=%s" % [str(r4.get("ok", false)), _clock_str(s1.clock_snapshot())])
		f = s1._fiscal()
		_eq("C71 4/15 后 ledger seq=69", f["seq"], 69)
		var apr: Dictionary = f["monthly_poll"].get("-770/04", {})
		_eq("C72 4/15 qin_qixi 行（4 月税+两笔到期缓征一并收）", apr.get("qin_qixi", {}), {"adult_count": 2017, "household_count": 1036, "waive_bp": 0, "base_due_qian": 7197, "waived_qian": 0, "deferred_qian": 0, "due_deferred_today_qian": 10077, "own_due_qian": 7197, "collectible_due_qian": 17274, "gross_paid_qian": 17274, "net_treasury_qian": 16928, "fee_qian": 346, "unpaid_qian": 0, "assessed_at_clock": "-770-04-15"})
		_eq("C73 4/15 qin_weibei 行", apr.get("qin_weibei", {}), _weibei_row("-770-04-15"))
		_eq("C74 4/15 d_0003 settled paid=6478", _find_deferral(f, "-770/04", "qin_qixi", "d_0003"), {"deferral_id": "d_0003", "source_month": "-770/01", "defer_months": 3, "due_month": "-770/04", "status": "settled", "amount_qian": 6478, "paid_qian": 6478, "frozen_at_clock": "-770-01-15"})
		_eq("C75 4/15 d_0005 settled paid=3599", _find_deferral(f, "-770/04", "qin_qixi", "d_0005"), {"deferral_id": "d_0005", "source_month": "-770/02", "defer_months": 2, "due_month": "-770/04", "status": "settled", "amount_qian": 3599, "paid_qian": 3599, "frozen_at_clock": "-770-02-15"})
		_eq("C76 4/15 现金：qixi 75529 weibei 77416", [f["private_cash_qian_by_region"]["qin_qixi"], f["private_cash_qian_by_region"]["qin_weibei"]], [75529, 77416])
		_eq("C77 4/15 treasury=246113 sink=942", [f["treasury_cash_qian"], f["cash_fee_sink_qian"]], [246113, 942])
		_eq("C78 4/15 tax_arrears_cash 全 0", _int_sum(f["tax_arrears_cash"]), 0)
		_eq("C79 4/15 all_cash 守恒=1000000", _all_cash(f), 1000000)
		_eq("C80 4/15 domestic+sink 守恒", _domestic(f) + int(f["cash_fee_sink_qian"]), 1000000)
		_eq("C81 4/15 distress 回常态", f["distress"], {"streak": 0, "active": false, "corvee_bp": 10000, "private_vitality_bp": 10000, "last_ratio_bp": 10000})
		var fv: Dictionary = s1.fiscal_view()
		_eq("C82 fiscal_view monthly_poll 即当月行", fv["monthly_poll"], apr)
		_eq("C83 fiscal_view ledger_count=69 且 last_ledger_entries 20 条", [int(fv["ledger_count"]), (fv["last_ledger_entries"] as Array).size()], [69, 20])
		_eq("C84 fiscal_view rent_settled_count=0", fv["rent_settled_count"], 0)
		_eq("C85 monthly_poll 历史月保留 4 个月", _sk(f["monthly_poll"]), _sk(["-770/01", "-770/02", "-770/03", "-770/04"]))
		_eq("C86 fiscal_view current_month=-770/04", fv["current_month"], "-770/04")
		_eq("C87 waivers 仅两条且保持原样", f["waivers"], {"-770/01": {"qin_qixi": {"poll_household_bp": 1000}}, "-770/02": {"qin_qixi": {"poll_household_bp": 5000}}})
		var vc1: Dictionary = FiscalV1.validate_container(f, params, region_ids)
		_ck("C88 4 个月评税后容器校验通过", bool(vc1.get("ok", false)), "ok=true", "code=%s msg=%s" % [str(vc1.get("code", "")), str(vc1.get("message", ""))])

	# ---------- C90+ 拒绝/冻结/范围（1/15 会话） ----------
	var sc1 = _must_session("C90 拒绝会话")
	if sc1 != null:
		sc1.run_days(14)
		var base: Dictionary = {"region": "qin_qixi", "tax_type": "poll_household", "year": -770, "month": 1, "waive_bp": 100, "client_key": "x"}
		var p1: Dictionary = base.duplicate(true)
		p1["client_key"] = "fz1"
		_reject_w4("C90 D=15 当月减免冻结", sc1, "tax_waiver_apply", p1, "W4_MONTH_FROZEN")
		var p2: Dictionary = {"region": "qin_qixi", "tax_type": "poll_household", "year": -770, "month": 1, "defer_months": 2, "client_key": "fz2"}
		_reject_w4("C91 D=15 当月缓征冻结", sc1, "tax_defer_apply", p2, "W4_MONTH_FROZEN")
		# 未来月允许：3 月减免 100bp
		var okw: Dictionary = sc1.w4_request("tax_waiver_apply", {"region": "qin_qixi", "tax_type": "poll_household", "year": -770, "month": 3, "waive_bp": 100, "client_key": "fw3"})
		_ck("C92 未来月减免允许登记", bool(okw.get("ok", false)), "ok", "code=%s msg=%s" % [str(okw.get("code", "")), str(okw.get("message", ""))])
		_reject_w4("C93 重复减免被拒", sc1, "tax_waiver_apply", {"region": "qin_qixi", "tax_type": "poll_household", "year": -770, "month": 3, "waive_bp": 200, "client_key": "fw3b"}, "W4_DUPLICATE_REQUEST")
		# 契约 §8：先免后缓允许（同源月已有减免仍可缓征，缓征基数按减免后 own_due 冻结）
		var okd3: Dictionary = sc1.w4_request("tax_defer_apply", {"region": "qin_qixi", "tax_type": "poll_household", "year": -770, "month": 3, "defer_months": 1, "client_key": "fd3"})
		_ck("C94 先免后缓（同源月）允许：缓征成功 due=-770/04", bool(okd3.get("ok", false)) and str(okd3.get("due_month", "")) == "-770/04", "ok due=-770/04", "ok=%s code=%s due=%s msg=%s" % [str(okd3.get("ok", false)), str(okd3.get("code", "")), str(okd3.get("due_month", "")), str(okd3.get("message", ""))])
		_eq("C94b 该缓征 deferral_id=d_0019（seq 17 来自 1/15 评税日志 + 本笔成功）", str((okd3.get("deferral", {}) as Dictionary).get("deferral_id", "")), "d_0019")
		_reject_w4("C94c 重复缓征被拒", sc1, "tax_defer_apply", {"region": "qin_qixi", "tax_type": "poll_household", "year": -770, "month": 3, "defer_months": 1, "client_key": "fd3b"}, "W4_DUPLICATE_REQUEST")
		var okd: Dictionary = sc1.w4_request("tax_defer_apply", {"region": "qin_qixi", "tax_type": "poll_household", "year": -770, "month": 5, "defer_months": 2, "client_key": "fd5"})
		_ck("C95 未来月缓征允许登记", bool(okd.get("ok", false)) and str(okd.get("due_month", "")) == "-770/07", "ok due=-770/07", "ok=%s code=%s due=%s" % [str(okd.get("ok", false)), str(okd.get("code", "")), str(okd.get("due_month", ""))])
		_eq("C96 该缓征 deferral_id=d_0020", str((okd.get("deferral", {}) as Dictionary).get("deferral_id", "")), "d_0020")
		_reject_w4("C97 先缓后免被拒", sc1, "tax_waiver_apply", {"region": "qin_qixi", "tax_type": "poll_household", "year": -770, "month": 5, "waive_bp": 100, "client_key": "fw5"}, "W4_DUPLICATE_REQUEST")
		_reject_w4("C98 重复缓征被拒", sc1, "tax_defer_apply", {"region": "qin_qixi", "tax_type": "poll_household", "year": -770, "month": 5, "defer_months": 1, "client_key": "fd5b"}, "W4_DUPLICATE_REQUEST")
		_reject_w4("C99 11 月缓 3 月跨年拒绝", sc1, "tax_defer_apply", {"region": "qin_qixi", "tax_type": "poll_household", "year": -770, "month": 11, "defer_months": 3, "client_key": "fd11"}, "W4_DEFER_TARGET_INVALID")
		_reject_w4("C100 12 月税不可缓", sc1, "tax_defer_apply", {"region": "qin_qixi", "tax_type": "poll_household", "year": -770, "month": 12, "defer_months": 1, "client_key": "fd12"}, "W4_DEFER_TARGET_INVALID")
		var bad_defer := [
			["C101 defer_months=0", {"region": "qin_qixi", "tax_type": "poll_household", "year": -770, "month": 6, "defer_months": 0, "client_key": "bd1"}, "W4_DEFER_TARGET_INVALID"],
			["C102 defer_months=4", {"region": "qin_qixi", "tax_type": "poll_household", "year": -770, "month": 6, "defer_months": 4, "client_key": "bd2"}, "W4_DEFER_TARGET_INVALID"],
			["C103 defer_months 非整数", {"region": "qin_qixi", "tax_type": "poll_household", "year": -770, "month": 6, "defer_months": "2", "client_key": "bd3"}, "W4_INVALID_PAYLOAD"],
			["C104 缺 defer_months", {"region": "qin_qixi", "tax_type": "poll_household", "year": -770, "month": 6, "client_key": "bd4"}, "W4_INVALID_PAYLOAD"],
		]
		for bd in bad_defer:
			_reject_w4(str(bd[0]), sc1, "tax_defer_apply", bd[1], str(bd[2]))
		var bad_waive := [
			["C105 year 不等于当前年", {"region": "qin_qixi", "tax_type": "poll_household", "year": -769, "month": 6, "waive_bp": 100, "client_key": "bw1"}, "W4_VALUE_OUT_OF_RANGE"],
			["C106 month=0", {"region": "qin_qixi", "tax_type": "poll_household", "year": -770, "month": 0, "waive_bp": 100, "client_key": "bw2"}, "W4_VALUE_OUT_OF_RANGE"],
			["C107 month=13", {"region": "qin_qixi", "tax_type": "poll_household", "year": -770, "month": 13, "waive_bp": 100, "client_key": "bw3"}, "W4_VALUE_OUT_OF_RANGE"],
			["C108 waive_bp=10001", {"region": "qin_qixi", "tax_type": "poll_household", "year": -770, "month": 6, "waive_bp": 10001, "client_key": "bw4"}, "W4_VALUE_OUT_OF_RANGE"],
			["C109 waive_bp=-1", {"region": "qin_qixi", "tax_type": "poll_household", "year": -770, "month": 6, "waive_bp": -1, "client_key": "bw5"}, "W4_VALUE_OUT_OF_RANGE"],
			["C110 tax_type 非法", {"region": "qin_qixi", "tax_type": "land_rent", "year": -770, "month": 6, "waive_bp": 100, "client_key": "bw6"}, "W4_VALUE_OUT_OF_RANGE"],
			["C111 region 非法", {"region": "nowhere", "tax_type": "poll_household", "year": -770, "month": 6, "waive_bp": 100, "client_key": "bw7"}, "W4_VALUE_OUT_OF_RANGE"],
			["C112 未知字段", {"region": "qin_qixi", "tax_type": "poll_household", "year": -770, "month": 6, "waive_bp": 100, "extra": 1, "client_key": "bw8"}, "W4_INVALID_PAYLOAD"],
			["C113 缺 waive_bp", {"region": "qin_qixi", "tax_type": "poll_household", "year": -770, "month": 6, "client_key": "bw9"}, "W4_INVALID_PAYLOAD"],
			["C114 client_key 空白", {"region": "qin_qixi", "tax_type": "poll_household", "year": -770, "month": 6, "waive_bp": 100, "client_key": "   "}, "W4_INVALID_PAYLOAD"],
		]
		for bw in bad_waive:
			_reject_w4(str(bw[0]), sc1, "tax_waiver_apply", bw[1], str(bw[2]))
		_eq("C115 拒绝后 3 条成功登记（seq=20 = 1 genesis + 16 评税 + 3）", sc1._fiscal()["seq"], 20)
		_eq("C116 拒绝后 waivers 仅 3 月一条", sc1._fiscal()["waivers"], {"-770/03": {"qin_qixi": {"poll_household_bp": 100}}})
		_eq("C117 deferrals 含 d_0019 于 -770/04 scheduled", _find_deferral(sc1._fiscal(), "-770/04", "qin_qixi", "d_0019"), {"deferral_id": "d_0019", "source_month": "-770/03", "defer_months": 1, "due_month": "-770/04", "status": "scheduled", "amount_qian": 0, "paid_qian": 0, "frozen_at_clock": ""})
		_eq("C117b deferrals 含 d_0020 于 -770/07 scheduled", _find_deferral(sc1._fiscal(), "-770/07", "qin_qixi", "d_0020"), {"deferral_id": "d_0020", "source_month": "-770/05", "defer_months": 2, "due_month": "-770/07", "status": "scheduled", "amount_qian": 0, "paid_qian": 0, "frozen_at_clock": ""})
		_eq("C118 monthly_poll 只有 1 月 8 行（登记不触发评税）", [_sk(sc1._fiscal()["monthly_poll"]), (sc1._fiscal()["monthly_poll"].get("-770/01", {}) as Dictionary).size()], [_sk(["-770/01"]), 8])
		_eq("C119 journal 17 条（14 run_day + 3 成功 w4；失败不入日志）", (sc1._w4_extra["journal"] as Array).size(), 17)

	# ---------- C120+ 压力（纯函数，单城 region_ids 避免全局 distress 被其它城覆盖） ----------
	var pr_ids: Array = ["qin_qixi"]
	var pr_proj: Dictionary = {"qin_qixi": _qx_proj()}
	var stp: Dictionary = FiscalV1.build_initial_state(params, initial, region_ids)
	_fix_int_policy(stp)
	var ac0: int = _all_cash(stp)
	stp["private_cash_qian_by_region"]["qin_qixi"] = 1000
	ac0 = _all_cash(stp)
	var a1: Dictionary = FiscalV1.auto_tax_stage(stp, params, pr_proj, _clk(-770, 1, 15), pr_ids)
	_ck("C120 压力月1 评税 ok 且仅 1 城行", bool(a1.get("ok", false)) and (a1.get("rows", {}) as Dictionary).size() == 1, "ok rows=1", _s(a1))
	_eq("C121 月1 行（gross=1000 fee=20 net=980 unpaid=6197）", (a1.get("rows", {}) as Dictionary).get("qin_qixi", {}), {"adult_count": 2017, "household_count": 1036, "waive_bp": 0, "base_due_qian": 7197, "waived_qian": 0, "deferred_qian": 0, "due_deferred_today_qian": 0, "own_due_qian": 7197, "collectible_due_qian": 7197, "gross_paid_qian": 1000, "net_treasury_qian": 980, "fee_qian": 20, "unpaid_qian": 6197, "assessed_at_clock": "-770-01-15"})
	_eq("C122 月1 distress streak=1 active bp=9500 ratio=1389", stp["distress"], {"streak": 1, "active": true, "corvee_bp": 9500, "private_vitality_bp": 9500, "last_ratio_bp": 1389})
	_eq("C123 月1 欠税累计 6197 且 private 归零", [stp["tax_arrears_cash"]["qin_qixi"], stp["private_cash_qian_by_region"]["qin_qixi"]], [6197, 0])
	_eq("C124 月1 treasury=200980 sink=20", [stp["treasury_cash_qian"], stp["cash_fee_sink_qian"]], [200980, 20])
	_eq("C125 月1 all_cash 守恒", _all_cash(stp), ac0)
	var seq_after_a1: int = stp["seq"]
	var a1b: Dictionary = FiscalV1.auto_tax_stage(stp, params, pr_proj, _clk(-770, 1, 15), pr_ids)
	_ck("C126 同日再调 auto_tax_stage 幂等（rows 空 seq 不变）", bool(a1b.get("ok", false)) and (a1b.get("rows", {}) as Dictionary).size() == 0 and stp["seq"] == seq_after_a1, "ok rows=0 seq same", _s(a1b))
	var a2: Dictionary = FiscalV1.auto_tax_stage(stp, params, pr_proj, _clk(-770, 2, 15), pr_ids)
	_eq("C127 月2 行（无现金 gross=0 unpaid=7197）", (a2.get("rows", {}) as Dictionary).get("qin_qixi", {}).get("unpaid_qian", -1), 7197)
	_eq("C128 月2 distress streak=2 active bp=9000 ratio=0", stp["distress"], {"streak": 2, "active": true, "corvee_bp": 9000, "private_vitality_bp": 9000, "last_ratio_bp": 0})
	_eq("C129 月2 欠税累计 13394", stp["tax_arrears_cash"]["qin_qixi"], 13394)
	_eq("C130 月2 all_cash 守恒", _all_cash(stp), ac0)
	stp["private_cash_qian_by_region"]["qin_qixi"] = 3000
	ac0 = _all_cash(stp)
	var a3: Dictionary = FiscalV1.auto_tax_stage(stp, params, pr_proj, _clk(-770, 3, 15), pr_ids)
	_eq("C131 月3 行（gross=3000 fee=60 net=2940 unpaid=4197）", [(a3.get("rows", {}) as Dictionary).get("qin_qixi", {}).get("gross_paid_qian", -1), (a3.get("rows", {}) as Dictionary).get("qin_qixi", {}).get("fee_qian", -1), (a3.get("rows", {}) as Dictionary).get("qin_qixi", {}).get("net_treasury_qian", -1), (a3.get("rows", {}) as Dictionary).get("qin_qixi", {}).get("unpaid_qian", -1)], [3000, 60, 2940, 4197])
	_eq("C132 月3 distress streak=3 active bp=8500 ratio=4168", stp["distress"], {"streak": 3, "active": true, "corvee_bp": 8500, "private_vitality_bp": 8500, "last_ratio_bp": 4168})
	_eq("C133 月3 欠税累计 17591", stp["tax_arrears_cash"]["qin_qixi"], 17591)
	_eq("C134 月3 all_cash 守恒", _all_cash(stp), ac0)
	stp["private_cash_qian_by_region"]["qin_qixi"] = 7276
	ac0 = _all_cash(stp)
	var a5: Dictionary = FiscalV1.auto_tax_stage(stp, params, pr_proj, _clk(-770, 5, 15), pr_ids)
	_eq("C135 月5 足额缴纳 → 恢复常态", stp["distress"], {"streak": 0, "active": false, "corvee_bp": 10000, "private_vitality_bp": 10000, "last_ratio_bp": 10000})
	_eq("C136 月5 欠税不因恢复月清零", stp["tax_arrears_cash"]["qin_qixi"], 17591)
	_eq("C137 月5 all_cash 守恒", _all_cash(stp), ac0)
	var a6: Dictionary = FiscalV1.auto_tax_stage(stp, params, pr_proj, _clk(-770, 6, 15), pr_ids)
	_eq("C138 月6 仅剩 79 现金再触发 streak=1 bp=9500 ratio=109", stp["distress"], {"streak": 1, "active": true, "corvee_bp": 9500, "private_vitality_bp": 9500, "last_ratio_bp": 109})
	_eq("C139 月6 欠税累计 24709", stp["tax_arrears_cash"]["qin_qixi"], 24709)
	# 月7 collectible=0（全免）→ 回常态
	stp["waivers"]["-770/07"] = {"qin_qixi": {"poll_household_bp": 10000}}
	var a7: Dictionary = FiscalV1.auto_tax_stage(stp, params, pr_proj, _clk(-770, 7, 15), pr_ids)
	var r7: Dictionary = (a7.get("rows", {}) as Dictionary).get("qin_qixi", {})
	_eq("C140 月7 全免 collectible=0 行", [r7.get("waived_qian", -1), r7.get("own_due_qian", -1), r7.get("collectible_due_qian", -1), r7.get("gross_paid_qian", -1), r7.get("unpaid_qian", -1)], [7197, 0, 0, 0, 0])
	_eq("C141 月7 collectible=0 不触发压力并回常态", stp["distress"], {"streak": 0, "active": false, "corvee_bp": 10000, "private_vitality_bp": 10000, "last_ratio_bp": 10000})
	_eq("C142 月7 欠税不再累计", stp["tax_arrears_cash"]["qin_qixi"], 24709)
	_eq("C143 月7 all_cash 守恒", _all_cash(stp), ac0)
	# 说明：distress 是全局单实例；8 城循环时按 region_ids 顺序逐城写入，后处理的城会覆盖前城
	#（含 collectible==0 的城会回常态）。按契约 §3.7 字面逐行公式，这是预期行为，故压力断言用单城 region_ids 覆盖。


func _int_sum(d: Dictionary) -> int:
	var t: int = 0
	for v in d.values():
		t += int(v)
	return t


func _jan_qixi_row() -> Dictionary:
	return {"adult_count": 2017, "household_count": 1036, "waive_bp": 1000, "base_due_qian": 7197, "waived_qian": 719, "deferred_qian": 6478, "due_deferred_today_qian": 0, "own_due_qian": 6478, "collectible_due_qian": 0, "gross_paid_qian": 0, "net_treasury_qian": 0, "fee_qian": 0, "unpaid_qian": 0, "assessed_at_clock": "-770-01-15"}


func _weibei_row(day_s: String) -> Dictionary:
	return {"adult_count": 1576, "household_count": 814, "waive_bp": 0, "base_due_qian": 5646, "waived_qian": 0, "deferred_qian": 0, "due_deferred_today_qian": 0, "own_due_qian": 5646, "collectible_due_qian": 5646, "gross_paid_qian": 5646, "net_treasury_qian": 5533, "fee_qian": 113, "unpaid_qian": 0, "assessed_at_clock": day_s}


func _manual_proj(sess: Variant, rid: String) -> Dictionary:
	var regions: Dictionary = sess._w3._core._state.get("regions", {})
	if not regions.has(rid):
		return {"regular_total": 0, "adult_count": 0, "adult_males_16_59": 0}
	var cohorts: Array = (regions[rid] as Dictionary).get("cohorts", [])
	var regular_total: int = 0
	var adult_count: int = 0
	var adult_males: int = 0
	for c in cohorts:
		var cd: Dictionary = c
		var male: Array = cd.get("male_age_counts", [])
		var female: Array = cd.get("female_age_counts", [])
		for a in range(0, 61):
			var m: int = int(male[a]) if a < male.size() else 0
			var f: int = int(female[a]) if a < female.size() else 0
			if str(cd.get("status", "")) == "regular":
				regular_total += m + f
				if a >= 16 and a <= 59:
					adult_count += m + f
					if str(cd.get("class_id", "")) != "refugees":
						adult_males += m
	return {"regular_total": regular_total, "adult_count": adult_count, "adult_males_16_59": adult_males}


# ============================================================ D 力役

func _test_D_corvee() -> void:
	# ---------- 会话 SD：默认政策（genesis policy 月数组来自 JSON 为 float） ----------
	var sd = _must_session("D00 默认政策会话")
	if sd != null:
		var f0: Dictionary = sd._fiscal()
		var caps0: Dictionary = FiscalV1.corvee_caps(f0, params, "qin_qixi", -770, 1)
		_eq("D00 caps 返回键", _sk(caps0), _sk(["ok", "code", "message", "error", "adult_males", "annual_base", "monthly_base", "corvee_bp", "annual_cap", "monthly_cap", "used_year", "used_month", "remaining_year", "remaining_month"]))
		_eq("D01 caps 数值（adult=1030 annual=30900 monthly=4120）", [int(caps0.get("adult_males", -1)), int(caps0.get("annual_base", -1)), int(caps0.get("monthly_base", -1)), int(caps0.get("corvee_bp", -1)), int(caps0.get("annual_cap", -1)), int(caps0.get("monthly_cap", -1)), int(caps0.get("used_year", -1)), int(caps0.get("used_month", -1)), int(caps0.get("remaining_year", -1)), int(caps0.get("remaining_month", -1))], [1030, 30900, 4120, 10000, 30900, 4120, 0, 0, 30900, 4120])
		var caps_bad: Dictionary = FiscalV1.corvee_caps(f0, params, "qin_qixi", -771, 1)
		_ck("D02 未锁年份 caps → W4_CORVEE_NOT_ELIGIBLE", (not bool(caps_bad.get("ok", true))) and str(caps_bad.get("code", "")) == "W4_CORVEE_NOT_ELIGIBLE", "W4_CORVEE_NOT_ELIGIBLE", "code=%s msg=%s" % [str(caps_bad.get("code", "")), str(caps_bad.get("message", ""))])
		var caps_other: Dictionary = FiscalV1.corvee_caps(f0, params, "jin_fenghui", -770, 1)
		_eq("D03 非活跃城 caps adult=0（锁定 0）", [int(caps_other.get("adult_males", -1)), int(caps_other.get("annual_cap", -1)), int(caps_other.get("monthly_cap", -1))], [0, 0, 0])
		# 默认政策 1 月（属契约 corvee_months）应可请力役
		var r_def: Dictionary = sd._corvee_consume_for_works("qin_qixi", 10, "road")
		_ck("D04 默认政策 1 月请力役 10 日应成功", bool(r_def.get("ok", false)) and str(r_def.get("code", "")) == "OK" and int(r_def.get("granted_days", -1)) == 10, "ok code=OK granted=10", "ok=%s code=%s msg=%s" % [str(r_def.get("ok", false)), str(r_def.get("code", "")), str(r_def.get("message", ""))])

	# ---------- 会话 SD2：int 月数组政策 + 真实桥 ----------
	var sd2 = _must_session("D10 int 政策会话")
	if sd2 != null:
		var pr: Dictionary = sd2.w4_request("tax_policy_set", {"corvee_months": [1, 2, 10, 11, 12], "busy_months": [3, 4, 5, 6, 7, 8, 9], "client_key": "p1"})
		_ck("D10 int 月数组政策写入成功", bool(pr.get("ok", false)) and str(pr.get("code", "")) == "OK", "ok", "code=%s msg=%s" % [str(pr.get("code", "")), str(pr.get("message", ""))])
		_eq("D11 policy.corvee_months 为 int 数组", sd2._fiscal()["policy"]["corvee_months"], [1, 2, 10, 11, 12])
		var c1: Dictionary = sd2._corvee_consume_for_works("qin_qixi", 3, "road")
		_ck("D12 1/1 请力役 3 日：ok granted=3 quota=3 shortfall=0", bool(c1.get("ok", false)) and int(c1.get("granted_days", -1)) == 3 and int(c1.get("quota_days", -1)) == 3 and int(c1.get("shortfall_days", -1)) == 0, "ok granted=3 quota=3 shortfall=0", _s(c1))
		_ck("D13 桥返回 w3_bridge_id/w3_request_id>=1", int(c1.get("w3_bridge_id", 0)) >= 1 and int(c1.get("w3_request_id", 0)) >= 1, ">=1", _s(c1))
		var f2: Dictionary = sd2._fiscal()
		_eq("D14 usage 年/月累计", f2["corvee"]["usage"].get("-770", {}).get("qin_qixi", {}), {"used_year": 3, "used_month_by_month": {"1": 3}})
		var reqs: Array = f2["corvee"]["_corvee_requests"]
		_eq("D15 _corvee_requests 1 条", reqs.size(), 1)
		var rq: Dictionary = reqs[0] if reqs.size() > 0 else {}
		_eq("D16 流水键 12 键", _sk(rq), _sk(CORVEE_REQ_KEYS))
		_eq("D17 流水值", rq, {"seq": 3, "region_id": "qin_qixi", "work_kind": "road", "requested_days": 3, "quota_days": 3, "granted_days": 3, "shortfall_days": 0, "w3_bridge_id": int(c1.get("w3_bridge_id", -1)), "w3_request_id": int(c1.get("w3_request_id", -1)), "year": -770, "month": 1, "clock": "-770-01-01"})
		var lk: Dictionary = f2["ledger"][f2["seq"] - 1]
		_eq("D18 ledger 末条 kind=corvee_consume 且 seq 自洽", [lk.get("seq", -1), lk.get("kind", ""), int(lk.get("granted_days", -1)), int(lk.get("requested_days", -1)), int(lk.get("quota_days", -1)), int(lk.get("shortfall_days", -1))], [3, "corvee_consume", 3, 3, 3, 0])
		_eq("D19 ledger seq=3", f2["seq"], 3)
		_eq("D20 W3 桥 labor_requests 1 条", (sd2._w3._bridge._bridge_v1["labor_requests"] as Array).size(), 1)
		_eq("D21 现金守恒（力役不动现金）", _all_cash(f2), 1000000)
		# 部分授予：先让 W3 当月余工降为 5，再向 W4 请 4264
		var lm: Dictionary = sd2._w3._core._state["regions"]["qin_qixi"]["labor_month"]
		var r_avail: int = int(lm.get("remaining_days", 0))
		_ck("D22 前置：W3 当月余工>5", r_avail > 5, ">5", "remaining_days=%d" % r_avail)
		if r_avail > 5:
			var drain: Dictionary = sd2.w3_request("labor_allocate", {"region_id": "qin_qixi", "demands": [{"demander": "test_drain", "use": "farm_core", "priority": 1, "days_needed": r_avail - 5}]})
			_ck("D23 drain 请求成功", bool(drain.get("ok", false)), "ok=true", "code=%s msg=%s" % [str(drain.get("code", "")), str(drain.get("message", ""))])
			_eq("D24 drain 后 W3 余工=5", int(sd2._w3._core._state["regions"]["qin_qixi"]["labor_month"]["remaining_days"]), 5)
			var c3: Dictionary = sd2._corvee_consume_for_works("qin_qixi", 4264, "road")
			_ck("D25 部分授予：requested=4264 quota=4117(月cap 4120-已用3) granted=5 shortfall=4259", bool(c3.get("ok", false)) and int(c3.get("quota_days", -1)) == 4117 and int(c3.get("granted_days", -1)) == 5 and int(c3.get("shortfall_days", -1)) == 4259, "ok quota=4117 granted=5 shortfall=4259", _s(c3))
			_eq("D26 部分授予后 usage", sd2._fiscal()["corvee"]["usage"].get("-770", {}).get("qin_qixi", {}), {"used_year": 8, "used_month_by_month": {"1": 8}})
			var reqs2: Array = sd2._fiscal()["corvee"]["_corvee_requests"]
			_eq("D27 流水 2 条", reqs2.size(), 2)
			var rq2: Dictionary = reqs2[1] if reqs2.size() > 1 else {}
			_eq("D28 流水2 值", rq2, {"seq": 4, "region_id": "qin_qixi", "work_kind": "road", "requested_days": 4264, "quota_days": 4117, "granted_days": 5, "shortfall_days": 4259, "w3_bridge_id": int(c3.get("w3_bridge_id", -1)), "w3_request_id": int(c3.get("w3_request_id", -1)), "year": -770, "month": 1, "clock": "-770-01-01"})
			_eq("D29 ledger 末条 kind=corvee_consume seq=4 granted=5", [sd2._fiscal()["ledger"][3]["kind"], int(sd2._fiscal()["ledger"][3]["seq"]), int(sd2._fiscal()["ledger"][3]["granted_days"])], ["corvee_consume", 4, 5])
			_eq("D30 部分授予 W3 labor_requests 2 条", (sd2._w3._bridge._bridge_v1["labor_requests"] as Array).size(), 2)
		# 3 月农忙拒绝
		sd2.run_days(60)
		_eq("D31 clock=-770-03-01", _clock_str(sd2.clock_snapshot()), "-770-03-01")
		var f3: Dictionary = sd2._fiscal()
		var usage_before: String = EconomyLoader.canonical_text(f3["corvee"])
		var br_before: int = (sd2._w3._bridge._bridge_v1["labor_requests"] as Array).size()
		var c2: Dictionary = sd2._corvee_consume_for_works("qin_qixi", 1, "road")
		_ck("D32 3 月农忙 → W4_WORKS_SEASON_CLOSED", (not bool(c2.get("ok", true))) and str(c2.get("code", "")) == "W4_WORKS_SEASON_CLOSED", "W4_WORKS_SEASON_CLOSED", "ok=%s code=%s msg=%s" % [str(c2.get("ok", true)), str(c2.get("code", "")), str(c2.get("message", ""))])
		_eq("D33 农忙拒绝不改 usage 不发桥", [EconomyLoader.canonical_text(sd2._fiscal()["corvee"]), (sd2._w3._bridge._bridge_v1["labor_requests"] as Array).size()], [usage_before, br_before])
		var c_kind: Dictionary = sd2._corvee_consume_for_works("qin_qixi", 1, "canal")
		_ck("D34 work_kind 非法 → W4_INVALID_PAYLOAD", (not bool(c_kind.get("ok", true))) and str(c_kind.get("code", "")) == "W4_INVALID_PAYLOAD", "W4_INVALID_PAYLOAD", "code=%s" % str(c_kind.get("code", "")))
		var c_zero: Dictionary = sd2._corvee_consume_for_works("qin_qixi", 0, "road")
		_ck("D35 requested_days=0 → W4_VALUE_OUT_OF_RANGE", (not bool(c_zero.get("ok", true))) and str(c_zero.get("code", "")) == "W4_VALUE_OUT_OF_RANGE", "W4_VALUE_OUT_OF_RANGE", "code=%s" % str(c_zero.get("code", "")))
		var c_badreg: Dictionary = sd2._corvee_consume_for_works("nowhere", 1, "road")
		_ck("D36 region 非法 → W4_VALUE_OUT_OF_RANGE", (not bool(c_badreg.get("ok", true))) and str(c_badreg.get("code", "")) == "W4_VALUE_OUT_OF_RANGE", "W4_VALUE_OUT_OF_RANGE", "code=%s" % str(c_badreg.get("code", "")))
		# 2 月属 corvee_months：验证 1/1→2/1 后仍可请，且 2 月月 cap 重新计
		# （用另一会话 D40，保持短时长）
		_eq("D37 年中不重锁（-770 只有 1 条 corvee_lock_year）", _count_lock_entries(sd2._fiscal()), 1)

	# ---------- D40+ 纯函数补充：2 月跨月 cap、quota=0、年 cap、压力、桥失败/超授 ----------
	var stl: Dictionary = _fresh_pure()
	_fix_int_policy(stl)
	FiscalV1.corvee_lock_year(stl, proj_full, -770, region_ids, _clk(-770, 1, 1))
	var ml0 := MockAlloc.new()
	var cl_feb: Dictionary = FiscalV1.corvee_consume_for_works(stl, params, "qin_qixi", 5000, "road", _clk(-770, 2, 10), ml0.cb())
	_ck("D40 2 月 月 cap 独立重置：quota=4120 granted=4120", bool(cl_feb.get("ok", false)) and int(cl_feb.get("quota_days", -1)) == 4120 and int(cl_feb.get("granted_days", -1)) == 4120, "quota=4120 granted=4120", _s(cl_feb))
	_eq("D41 2 月 usage 月键分月累计", stl["corvee"]["usage"].get("-770", {}).get("qin_qixi", {}), {"used_year": 4120, "used_month_by_month": {"2": 4120}})
	_eq("D42 allocate 入参", ml0.calls, [["qin_qixi", "w4_corvee", 4120, "w4_corvee", 6, false]])
	# 同月再请：月 cap 已尽 → quota=0 不调桥
	var ml1 := MockAlloc.new()
	var cq: Dictionary = FiscalV1.corvee_consume_for_works(stl, params, "qin_qixi", 7, "granary", _clk(-770, 2, 11), ml1.cb())
	_ck("D43 月 cap 已尽 quota=0 granted=0 shortfall=7 且不调桥", bool(cq.get("ok", false)) and int(cq.get("granted_days", -1)) == 0 and int(cq.get("quota_days", -1)) == 0 and int(cq.get("shortfall_days", -1)) == 7 and ml1.calls.size() == 0 and int(cq.get("w3_bridge_id", -1)) == 0 and int(cq.get("w3_request_id", -1)) == 0, "ok granted=0 quota=0 shortfall=7 calls=0 ids=0", _s(cq) + " calls=" + str(ml1.calls.size()))
	_eq("D44 quota=0 usage 不变", stl["corvee"]["usage"].get("-770", {}).get("qin_qixi", {}), {"used_year": 4120, "used_month_by_month": {"2": 4120}})
	_eq("D45 quota=0 仍追加流水与 ledger", [(stl["corvee"]["_corvee_requests"] as Array).size(), str(stl["ledger"][stl["seq"] - 1]["kind"]), int(stl["ledger"][stl["seq"] - 1]["shortfall_days"])], [2, "corvee_consume", 7])
	# 年 cap 绑定：usage 年已用 30800（月键 100），请求 500 → quota=100
	var stq2: Dictionary = _fresh_pure()
	_fix_int_policy(stq2)
	FiscalV1.corvee_lock_year(stq2, proj_full, -770, region_ids, _clk(-770, 1, 1))
	stq2["corvee"]["usage"]["-770"] = {"qin_qixi": {"used_year": 30800, "used_month_by_month": {"1": 100}}}
	var mq2 := MockAlloc.new()
	var cq3: Dictionary = FiscalV1.corvee_consume_for_works(stq2, params, "qin_qixi", 500, "granary", _clk(-770, 1, 20), mq2.cb())
	_ck("D46 年 cap 剩余 100：quota=100 granted=100 shortfall=400", bool(cq3.get("ok", false)) and int(cq3.get("quota_days", -1)) == 100 and int(cq3.get("granted_days", -1)) == 100 and int(cq3.get("shortfall_days", -1)) == 400, "quota=100 granted=100 shortfall=400", _s(cq3))
	_eq("D47 usage 累计到年 cap", stq2["corvee"]["usage"]["-770"]["qin_qixi"], {"used_year": 30900, "used_month_by_month": {"1": 200}})
	_eq("D48 allocate 入参 days=100", mq2.calls, [["qin_qixi", "w4_corvee", 100, "w4_corvee", 6, false]])
	# 未锁年份的 consume
	var mun := MockAlloc.new()
	var st_ul: Dictionary = _fresh_pure()
	_fix_int_policy(st_ul)
	FiscalV1.corvee_lock_year(st_ul, proj_full, -770, region_ids, _clk(-770, 1, 1))
	var c_un: Dictionary = FiscalV1.corvee_consume_for_works(st_ul, params, "qin_qixi", 5, "road", _clk(-769, 1, 1), mun.cb())
	_ck("D49 未锁年份 consume → W4_CORVEE_NOT_ELIGIBLE 且不调桥", (not bool(c_un.get("ok", true))) and str(c_un.get("code", "")) == "W4_CORVEE_NOT_ELIGIBLE" and mun.calls.size() == 0, "W4_CORVEE_NOT_ELIGIBLE calls=0", _s(c_un) + " calls=" + str(mun.calls.size()))
	# 桥 ok=false → 透传桥 code，W4 零变更
	var st_bf: Dictionary = _fresh_pure()
	_fix_int_policy(st_bf)
	FiscalV1.corvee_lock_year(st_bf, proj_full, -770, region_ids, _clk(-770, 1, 1))
	var st_bf_before: String = EconomyLoader.canonical_text(st_bf)
	var mbf := MockAlloc.new()
	mbf.mode = "fail"
	var c_bf: Dictionary = FiscalV1.corvee_consume_for_works(st_bf, params, "qin_qixi", 5, "road", _clk(-770, 1, 10), mbf.cb())
	_ck("D50 桥 ok=false → code=桥码且状态零变更", (not bool(c_bf.get("ok", true))) and str(c_bf.get("code", "")) == "W3_MOCK_FAIL" and mbf.calls.size() == 1 and EconomyLoader.canonical_text(st_bf) == st_bf_before, "W3_MOCK_FAIL unchanged", _s(c_bf))
	# 桥超授（days_granted=quota+1）→ W4_LABOR_BRIDGE_REJECTED 且状态零变更
	var mbo := MockAlloc.new()
	mbo.mode = "over"
	var c_bo: Dictionary = FiscalV1.corvee_consume_for_works(st_bf, params, "qin_qixi", 5, "road", _clk(-770, 1, 10), mbo.cb())
	_ck("D51 桥 days_granted>quota → W4_LABOR_BRIDGE_REJECTED 且零变更", (not bool(c_bo.get("ok", true))) and str(c_bo.get("code", "")) == "W4_LABOR_BRIDGE_REJECTED" and EconomyLoader.canonical_text(st_bf) == st_bf_before, "W4_LABOR_BRIDGE_REJECTED unchanged", _s(c_bo))
	# 压力 bp 下修 caps 同步下修
	var stl2: Dictionary = _fresh_pure()
	_fix_int_policy(stl2)
	FiscalV1.corvee_lock_year(stl2, proj_full, -770, region_ids, _clk(-770, 1, 1))
	stl2["distress"] = {"streak": 1, "active": true, "corvee_bp": 9500, "private_vitality_bp": 9500, "last_ratio_bp": 1374}
	var cl_p: Dictionary = FiscalV1.corvee_caps(stl2, params, "qin_qixi", -770, 1)
	_eq("D52 压力 bp=9500 caps 同步下修", [int(cl_p.get("adult_males", -1)), int(cl_p.get("annual_base", -1)), int(cl_p.get("monthly_base", -1)), int(cl_p.get("corvee_bp", -1)), int(cl_p.get("annual_cap", -1)), int(cl_p.get("monthly_cap", -1))], [1030, 30900, 4120, 9500, 29355, 3914])
	var mlp := MockAlloc.new()
	var cl_p2: Dictionary = FiscalV1.corvee_consume_for_works(stl2, params, "qin_qixi", 5000, "wall", _clk(-770, 1, 20), mlp.cb())
	_ck("D53 压力下月 cap 截断 quota=3914 granted=3914 shortfall=1086", bool(cl_p2.get("ok", false)) and int(cl_p2.get("quota_days", -1)) == 3914 and int(cl_p2.get("granted_days", -1)) == 3914 and int(cl_p2.get("shortfall_days", -1)) == 1086, "quota=3914 granted=3914 shortfall=1086", _s(cl_p2))
	_eq("D54 压力下 allocate 参数 priority=6 require_full=false", mlp.calls, [["qin_qixi", "w4_corvee", 3914, "w4_corvee", 6, false]])
	_eq("D55 压力下 usage 累计", stl2["corvee"]["usage"].get("-770", {}).get("qin_qixi", {}), {"used_year": 3914, "used_month_by_month": {"1": 3914}})
	stl2["corvee"]["usage"]["-770"]["qin_qixi"] = {"used_year": 29355, "used_month_by_month": {"1": 3914}}
	var cl_p3: Dictionary = FiscalV1.corvee_caps(stl2, params, "qin_qixi", -770, 1)
	_eq("D56 used>=cap remaining=0", [int(cl_p3.get("used_year", -1)), int(cl_p3.get("used_month", -1)), int(cl_p3.get("remaining_year", -1)), int(cl_p3.get("remaining_month", -1))], [29355, 3914, 0, 0])
	var mlp2 := MockAlloc.new()
	var cl_p4: Dictionary = FiscalV1.corvee_consume_for_works(stl2, params, "qin_qixi", 5, "road", _clk(-770, 1, 21), mlp2.cb())
	_ck("D57 压力下 remaining=0 quota=0 不调桥", bool(cl_p4.get("ok", false)) and int(cl_p4.get("quota_days", -1)) == 0 and int(cl_p4.get("granted_days", -1)) == 0 and int(cl_p4.get("shortfall_days", -1)) == 5 and mlp2.calls.size() == 0, "ok quota=0 granted=0 shortfall=5 calls=0", _s(cl_p4))
	# 力役失败模板参数错误：quota<=0 时仍写流水，不写 allocate
	var vc_d: Dictionary = FiscalV1.validate_container(st_ul, params, region_ids)
	_ck("D58 纯力役成功状态容器校验通过", bool(vc_d.get("ok", false)), "ok=true", "code=%s msg=%s" % [str(vc_d.get("code", "")), str(vc_d.get("message", ""))])


func _count_lock_entries(f: Dictionary) -> int:
	var n: int = 0
	for le in (f["ledger"] as Array):
		if str((le as Dictionary).get("kind", "")) == "corvee_lock_year":
			n += 1
	return n


# ============================================================ E 幂等/日志/回滚

func _test_E_idempotency_journal_rollback() -> void:
	var se = _must_session("E00 幂等会话")
	if se == null:
		return
	var h0: String = str(se._w4_extra["tables_hash"])
	var p1: Dictionary = {"household_qian": 6, "client_key": "k1"}
	var r1: Dictionary = se.w4_request("tax_policy_set", p1)
	_ck("E01 policy 写成功", bool(r1.get("ok", false)) and str(r1.get("code", "")) == "OK", "ok code=OK", "code=%s msg=%s" % [str(r1.get("code", "")), str(r1.get("message", ""))])
	_eq("E02 policy 返回键", _sk(r1), _sk(["ok", "code", "message", "error", "kind", "policy"]))
	_eq("E03 policy 返回 kind", r1.get("kind", ""), "tax_policy_set")
	_eq("E04 policy 返回 policy.household_qian=6", int((r1.get("policy", {}) as Dictionary).get("household_qian", -1)), 6)
	_eq("E05 policy 生效", int(se._fiscal()["policy"]["household_qian"]), 6)
	_eq("E06 ledger seq=2 且末条 kind=tax_policy_set", [se._fiscal()["seq"], se._fiscal()["ledger"][1]["kind"]], [2, "tax_policy_set"])
	_eq("E07 ledger 末条 changes=household_qian 6", se._fiscal()["ledger"][1]["changes"], {"household_qian": 6})
	var jarr: Array = se._w4_extra["journal"]
	_eq("E08 journal 1 条", jarr.size(), 1)
	var je: Dictionary = jarr[0] if jarr.size() > 0 else {}
	_eq("E09 journal 条目键", _sk(je), _sk(["seq", "op", "kind", "payload", "result"]))
	_eq("E10 journal 条目 seq/op/kind", [int(je.get("seq", -1)), str(je.get("op", "")), str(je.get("kind", ""))], [1, "w4_request", "tax_policy_set"])
	_eq("E11 journal payload 原样保留（含 client_key）", je.get("payload", {}), p1)
	_eq("E12 journal result 与返回一致", je.get("result", {}), r1)
	var idem: Dictionary = se._w4_extra["idempotency"]
	_eq("E13 idempotency 键 kind:client_key", _sk(idem), ["tax_policy_set:k1"])
	var ie: Dictionary = idem.get("tax_policy_set:k1", {})
	_eq("E14 idempotency 条目键", _sk(ie), _sk(["seq", "digest", "result"]))
	_eq("E15 idempotency seq=1", int(ie.get("seq", -1)), 1)
	_eq("E16 idempotency digest=sha256(canonical(payload))", str(ie.get("digest", "")), EconomyLoader._sha256(EconomyLoader.canonical_text(p1)))
	_eq("E17 idempotency result 与返回一致", ie.get("result", {}), r1)
	_ck("E18 tables_hash 随写变更", str(se._w4_extra["tables_hash"]) != h0, "changed", str(se._w4_extra["tables_hash"]))
	_eq("E19 report tables_hash 等于 extra", se.w4_report_view()["tables_hash"], se._w4_extra["tables_hash"])
	_eq("E20 现金守恒", _all_cash(se._fiscal()), 1000000)
	# 同 key 同 payload 重放
	var r1b: Dictionary = se.w4_request("tax_policy_set", p1)
	_eq("E21 同 key 同 payload 返回首次结果", r1b, r1)
	_eq("E22 重放不追加 journal/不改 ledger/idem", [(se._w4_extra["journal"] as Array).size(), se._fiscal()["seq"], (se._w4_extra["idempotency"] as Dictionary).size()], [1, 2, 1])
	# 同 key 异 payload
	_reject_w4("E23 同 key 异 payload → W4_DUPLICATE_REQUEST", se, "tax_policy_set", {"household_qian": 7, "client_key": "k1"}, "W4_DUPLICATE_REQUEST")
	# 跨 kind 同 client_key 不冲突
	var rw: Dictionary = se.w4_request("tax_waiver_apply", {"region": "qin_qixi", "tax_type": "poll_household", "year": -770, "month": 5, "waive_bp": 100, "client_key": "k1"})
	_ck("E24 跨 kind 同 client_key 不冲突", bool(rw.get("ok", false)), "ok", "code=%s msg=%s" % [str(rw.get("code", "")), str(rw.get("message", ""))])
	_eq("E25 idempotency 2 键", _sk(se._w4_extra["idempotency"]), ["tax_policy_set:k1", "tax_waiver_apply:k1"])
	_eq("E26 journal 2 条（seq 2 op=w4_request）", [(se._w4_extra["journal"] as Array).size(), (se._w4_extra["journal"][1] as Dictionary).get("seq", -1), (se._w4_extra["journal"][1] as Dictionary).get("op", "")], [2, 2, "w4_request"])
	var wp: Dictionary = {"region": "qin_qixi", "tax_type": "poll_household", "year": -770, "month": 5, "waive_bp": 100, "client_key": "k1"}
	_eq("E27 第二条 idempotency digest 正确", str(se._w4_extra["idempotency"]["tax_waiver_apply:k1"]["digest"]), EconomyLoader._sha256(EconomyLoader.canonical_text(wp)))
	_eq("E28 ledger seq=3", se._fiscal()["seq"], 3)
	_eq("E29 journal result 与返回一致（第二条）", se._w4_extra["journal"][1]["result"], rw)
	# 各类非法请求：零副作用
	_reject_w4("E30 未知 kind → W4_INVALID_KIND", se, "not_a_kind", {"client_key": "zz"}, "W4_INVALID_KIND")
	_reject_w4("E31 缺 client_key → W4_INVALID_PAYLOAD", se, "tax_policy_set", {"household_qian": 5}, "W4_INVALID_PAYLOAD")
	_reject_w4("E32 client_key 空白 → W4_INVALID_PAYLOAD", se, "tax_policy_set", {"household_qian": 5, "client_key": "   "}, "W4_INVALID_PAYLOAD")
	_reject_w4("E33 client_key 非字符串 → W4_INVALID_PAYLOAD", se, "tax_policy_set", {"household_qian": 5, "client_key": 5}, "W4_INVALID_PAYLOAD")
	_reject_w4("E34 未知 policy 键 → W4_INVALID_PAYLOAD", se, "tax_policy_set", {"client_key": "kb", "foo": 1}, "W4_INVALID_PAYLOAD")
	_reject_w4("E35 空 policy → W4_INVALID_PAYLOAD", se, "tax_policy_set", {"client_key": "ke"}, "W4_INVALID_PAYLOAD")
	_reject_w4("E36 land_rent_bp 越界 → W4_VALUE_OUT_OF_RANGE", se, "tax_policy_set", {"client_key": "kr", "land_rent_bp": 10001}, "W4_VALUE_OUT_OF_RANGE")
	_reject_w4("E37 busy+covree 不并集 1..12 → W4_VALUE_OUT_OF_RANGE", se, "tax_policy_set", {"client_key": "kp", "busy_months": [3, 4, 5, 6, 7, 8]}, "W4_VALUE_OUT_OF_RANGE")
	_reject_w4("E38 busy 月非升序 → W4_VALUE_OUT_OF_RANGE", se, "tax_policy_set", {"client_key": "ka", "busy_months": [9, 8, 7, 6, 5, 4, 3]}, "W4_VALUE_OUT_OF_RANGE")
	_reject_w4("E39 busy 月含 13 → W4_VALUE_OUT_OF_RANGE", se, "tax_policy_set", {"client_key": "k13", "busy_months": [3, 4, 5, 6, 7, 8, 13]}, "W4_VALUE_OUT_OF_RANGE")
	_reject_w4("E40 policy 非整值 → W4_INVALID_PAYLOAD", se, "tax_policy_set", {"client_key": "kf", "household_qian": 6.5}, "W4_INVALID_PAYLOAD")
	# 失败（已回滚）的 key 可重用
	var rfail: Dictionary = se.w4_request("tax_waiver_apply", {"region": "qin_qixi", "tax_type": "poll_household", "year": -769, "month": 6, "waive_bp": 100, "client_key": "reuse"})
	_ck("E41 失败请求返回 W4_VALUE_OUT_OF_RANGE", (not bool(rfail.get("ok", true))) and str(rfail.get("code", "")) == "W4_VALUE_OUT_OF_RANGE", "W4_VALUE_OUT_OF_RANGE", "code=%s" % str(rfail.get("code", "")))
	_ck("E42 失败请求不占用幂等键", not (se._w4_extra["idempotency"] as Dictionary).has("tax_waiver_apply:reuse"), "absent", str(_sk(se._w4_extra["idempotency"])))
	var rok: Dictionary = se.w4_request("tax_waiver_apply", {"region": "qin_qixi", "tax_type": "poll_household", "year": -770, "month": 6, "waive_bp": 0, "client_key": "reuse"})
	_ck("E43 失败已回滚 key 可重用成功", bool(rok.get("ok", false)), "ok", "code=%s msg=%s" % [str(rok.get("code", "")), str(rok.get("message", ""))])
	_eq("E44 重用成功后 journal=3 ledger seq=4", [(se._w4_extra["journal"] as Array).size(), se._fiscal()["seq"]], [3, 4])
	_eq("E45 重用成功后 idempotency 3 键", _sk(se._w4_extra["idempotency"]), ["tax_policy_set:k1", "tax_waiver_apply:k1", "tax_waiver_apply:reuse"])
	_eq("E46 全程现金守恒", _all_cash(se._fiscal()), 1000000)

	# ---------- E50+ run_day / run_days 日志 ----------
	var se2 = _must_session("E50 run_day 日志会话")
	if se2 != null:
		var rd: Dictionary = se2.run_day()
		_ck("E50 run_day ok", bool(rd.get("ok", false)), "ok=true", str(rd.get("code", "")))
		var j2: Array = se2._w4_extra["journal"]
		_eq("E51 run_day journal 1 条", j2.size(), 1)
		var jr: Dictionary = j2[0] if j2.size() > 0 else {}
		_eq("E52 run_day journal 条目", [int(jr.get("seq", -1)), str(jr.get("op", "")), str(jr.get("kind", "")), jr.get("payload", {})], [1, "run_day", "run_day", {"n": 1}])
		_sum_ok("E53 run_day journal result.ok", jr.get("result", {}))
		_eq("E54 clock 前进 1 天", _clock_str(se2.clock_snapshot()), "-770-01-02")
		var rd3: Dictionary = se2.run_days(3)
		_ck("E55 run_days(3) ok", bool(rd3.get("ok", false)) and int(rd3.get("days_run", -1)) == 3, "ok days_run=3", _s(rd3))
		_eq("E56 run_days(3) 追加 3 条 journal", [(se2._w4_extra["journal"] as Array).size(), int(se2._w4_extra["journal"][3]["seq"]), se2._w4_extra["journal"][3]["payload"]["n"]], [4, 4, 1])
		_eq("E57 run_days 后 clock 1/5", _clock_str(se2.clock_snapshot()), "-770-01-05")
		var snap_neg: String = EconomyLoader.canonical_text(se2.w4_snapshot())
		var rneg: Dictionary = se2.run_days(-1)
		_ck("E58 run_days(-1) → W4_VALUE_OUT_OF_RANGE", (not bool(rneg.get("ok", true))) and str(rneg.get("code", "")) == "W4_VALUE_OUT_OF_RANGE", "W4_VALUE_OUT_OF_RANGE", "code=%s msg=%s" % [str(rneg.get("code", "")), str(rneg.get("message", ""))])
		_eq("E59 run_days(-1) 零副作用", EconomyLoader.canonical_text(se2.w4_snapshot()), snap_neg)
		var rz: Dictionary = se2.run_days(0)
		_ck("E60 run_days(0) → ok days_run=0 且 journal 不变", bool(rz.get("ok", false)) and int(rz.get("days_run", -1)) == 0 and (se2._w4_extra["journal"] as Array).size() == 4, "ok days_run=0 journal=4", _s(rz))
		_eq("E61 run_days 后 ledger 无新增（未到评税日）", se2._fiscal()["seq"], 1)

	# ---------- E70+ harvest 的 W3 变更日志（仅变更才记） ----------
	var se3 = _must_session("E70 harvest 日志会话")
	if se3 != null:
		var r129: Dictionary = se3.run_days(129)
		_ck("E70 run_days(129) ok", bool(r129.get("ok", false)), "ok=true", str(r129.get("code", "")))
		var j_before: int = (se3._w4_extra["journal"] as Array).size()
		_eq("E71 129 天 journal=129", j_before, 129)
		var hr: Dictionary = se3.w3_request("harvest", {"region_id": "qin_qixi", "plot_id": "qin_qixi_p02"})
		_ck("E72 harvest 成功", bool(hr.get("ok", false)), "ok=true", "code=%s msg=%s" % [str(hr.get("code", "")), str(hr.get("message", ""))])
		_eq("E73 变更性 w3_request 追加 1 条 journal", (se3._w4_extra["journal"] as Array).size(), j_before + 1)
		var hj: Dictionary = se3._w4_extra["journal"][j_before]
		_eq("E74 harvest journal 条目", [int(hj.get("seq", -1)), str(hj.get("op", "")), str(hj.get("kind", "")), hj.get("payload", {})], [130, "w3_request", "harvest", {"region_id": "qin_qixi", "plot_id": "qin_qixi_p02"}])
		_eq("E75 harvest journal result 与返回一致", hj.get("result", {}), hr)
		var snap_h: String = EconomyLoader.canonical_text(se3.w4_snapshot())
		# 只读幂等的 w3_request 失败：W3 拒绝 → W4 不追加 journal、快照不变
		var hr2: Dictionary = se3.w3_request("harvest", {"region_id": "qin_qixi", "plot_id": "qin_qixi_p02"})
		_ck("E76 重复 harvest 被 W3 拒绝", not bool(hr2.get("ok", true)), "ok=false", "code=%s msg=%s" % [str(hr2.get("code", "")), str(hr2.get("message", ""))])
		_eq("E77 W3 拒绝的请求不追加 journal、快照不变", [(se3._w4_extra["journal"] as Array).size(), EconomyLoader.canonical_text(se3.w4_snapshot())], [j_before + 1, snap_h])
		# 失败请求（桥冲突注入后）同样不追加
		var bv3: Dictionary = se3._w3._bridge._bridge_v1
		var fidf: int = (se3._w3._core._ledger as Array).size() + 1
		bv3["withdrawals"].append({"bridge_id": int(bv3["seq"]) + 1, "region_id": "qin_qixi", "amount_he": 1, "rent_fact_id": fidf, "w3_general_fact_id": 1, "year": -770, "month": 5, "day": 10})
		bv3["seq"] = int(bv3["seq"]) + 1
		var snap_h2: String = EconomyLoader.canonical_text(se3.w4_snapshot())
		var hr3: Dictionary = se3.w3_request("harvest", {"region_id": "qin_qixi", "plot_id": "qin_qixi_p04"})
		_ck("E78 桥冲突请求失败（W4_RENT_BRIDGE_REJECTED 或 W3 拒绝）", not bool(hr3.get("ok", true)), "ok=false", "code=%s msg=%s" % [str(hr3.get("code", "")), str(hr3.get("message", ""))])
		_eq("E79 失败请求不追加 journal、快照逐字恢复", [(se3._w4_extra["journal"] as Array).size(), EconomyLoader.canonical_text(se3.w4_snapshot())], [j_before + 1, snap_h2])
		# W4 幂等表不含任何 w3_request（w3_request 不入 idempotency）
		_eq("E80 w3_request 不写 idempotency", (se3._w4_extra["idempotency"] as Dictionary).size(), 0)


func _sum_ok(label: String, res: Dictionary) -> void:
	_ck(label, res.get("ok", false) == true, "ok=true", _s(res))


# ============================================================ F 快照/版本/克隆/篡改

func _test_F_snapshot() -> void:
	var sg = _must_session("F00 快照会话")
	if sg == null:
		return
	var r14: Dictionary = sg.run_days(14)
	_ck("F00 run_days(14) ok", bool(r14.get("ok", false)), "ok=true", str(r14.get("code", "")))
	var snap14: Dictionary = sg.w4_snapshot()
	var extra14: Dictionary = snap14["w4_extra"]
	_eq("F01 snapshot 顶层键", _sk(snap14), _sk(["w4_schema_version", "w3", "w4_extra"]))
	_eq("F02 w3_schema_version=8", snap14["w3"]["w3_schema_version"], 8)
	_eq("F03 w3 键", _sk(snap14["w3"]), _sk(["w3_schema_version", "rules", "economy", "w3_extra"]))
	_eq("F04 w3_extra 键", _sk(snap14["w3"]["w3_extra"]), _sk(["v6", "waterworks_v1", "bridge_v1"]))
	_eq("F05 w4_extra 7 键", _sk(extra14), _sk(["base_w3_hash", "tables_hash", "containers", "rng", "day_closed", "journal", "idempotency"]))
	_eq("F06 journal 14 条（run_days 满 14 天）", (extra14["journal"] as Array).size(), 14)
	_eq("F07 1/15 后 ledger seq=17", extra14["containers"]["fiscal_v1"]["seq"], 17)
	_eq("F08 day_closed=false", extra14["day_closed"], false)
	_eq("F09 rng 形状", extra14["rng"], {"version": 1, "streams": {}})
	# from_snapshot 成功恢复（未过桥无桥操作：base hash 不变）
	var snap14_copy: String = EconomyLoader.canonical_text(snap14)
	var fr: Dictionary = W4Session.from_snapshot_w4(snap14, raw_reg, "QIN", w3_tables, w4_tables)
	_ck("F10 from_snapshot_w4(run_days14) 成功", bool(fr.get("ok", false)), "ok=true", "code=%s msg=%s" % [str(fr.get("code", "")), str(fr.get("message", ""))])
	_eq("F11 from_snapshot 不改输入快照", EconomyLoader.canonical_text(snap14), snap14_copy)
	if not bool(fr.get("ok", false)):
		return
	var sgf = fr["session"]
	_eq("F12 恢复后快照逐字相等", EconomyLoader.canonical_text(sgf.w4_snapshot()), snap14_copy)
	# clone（run_days 后）成功且独立
	var cl: Dictionary = sg.clone()
	_ck("F13 clone() 成功", bool(cl.get("ok", false)), "ok=true", "code=%s msg=%s" % [str(cl.get("code", "")), str(cl.get("message", ""))])
	if bool(cl.get("ok", false)):
		var scl = cl["session"]
		_eq("F14 clone 快照与源一致", EconomyLoader.canonical_text(scl.w4_snapshot()), snap14_copy)
		var sg_before_clone_run: String = EconomyLoader.canonical_text(sg.w4_snapshot())
		var clr: Dictionary = scl.run_day()
		_ck("F15 clone 可独立 run_day", bool(clr.get("ok", false)), "ok=true", str(clr.get("code", "")))
		_eq("F16 clone 推进不污染源会话", EconomyLoader.canonical_text(sg.w4_snapshot()), sg_before_clone_run)
		_eq("F17 clone clock 到 1/16", _clock_str(scl.clock_snapshot()), "-770-01-16")
		_eq("F18 clone journal=15", (scl._w4_extra["journal"] as Array).size(), 15)
	# 恢复会话与原会话继续推进结果一致：run_day + w4_request
	var og: Dictionary = sg.run_day()
	var rg: Dictionary = sgf.run_day()
	_eq("F20 原会话与恢复会话 run_day 结果一致", og, rg)
	_eq("F21 继续 run_day 后快照一致", EconomyLoader.canonical_text(sg.w4_snapshot()), EconomyLoader.canonical_text(sgf.w4_snapshot()))
	var sp: Dictionary = {"household_qian": 6, "client_key": "k"}
	var gw: Dictionary = sg.w4_request("tax_policy_set", sp)
	var rw: Dictionary = sgf.w4_request("tax_policy_set", sp)
	_eq("F22 原会话与恢复会话 w4_request 结果一致", gw, rw)
	_eq("F23 继续 w4_request 后快照一致", EconomyLoader.canonical_text(sg.w4_snapshot()), EconomyLoader.canonical_text(sgf.w4_snapshot()))
	_eq("F24 恢复会话可写 policy（household_qian=6）", int(sgf._fiscal()["policy"]["household_qian"]), 6)
	_eq("F25 恢复会话 journal=16", (sgf._w4_extra["journal"] as Array).size(), 16)
	# 篡改用基准：snap14（含 14 run_day）；snap15（含 w4_request k1）
	var sg2 = _must_session("F30 幂等快照会话")
	if sg2 == null:
		return
	sg2.run_days(14)
	sg2.w4_request("tax_policy_set", {"household_qian": 6, "client_key": "k1"})
	var snap15: Dictionary = sg2.w4_snapshot()
	_eq("F30 基准快照 journal=15", (snap15["w4_extra"]["journal"] as Array).size(), 15)
	_eq("F31 基准快照 journal[14] kind=tax_policy_set", str(snap15["w4_extra"]["journal"][14].get("kind", "")), "tax_policy_set")
	# 版本/形状类 → W4_SNAPSHOT_VERSION_MISMATCH
	_tamper_case("F40 w4_schema_version=0", snap14, func(s): s["w4_schema_version"] = 0, "W4_SNAPSHOT_VERSION_MISMATCH")
	_tamper_case("F41 w4_schema_version=2", snap14, func(s): s["w4_schema_version"] = 2, "W4_SNAPSHOT_VERSION_MISMATCH")
	_tamper_case("F42 w3_schema_version=7", snap14, func(s): s["w3"]["w3_schema_version"] = 7, "W4_SNAPSHOT_VERSION_MISMATCH")
	_tamper_case("F43 w3 缺 w3_extra 键", snap14, func(s): s["w3"].erase("w3_extra"), "W4_SNAPSHOT_VERSION_MISMATCH")
	_tamper_case("F44 w3 多未知键", snap14, func(s): s["w3"]["extra_key"] = 1, "W4_SNAPSHOT_VERSION_MISMATCH")
	_tamper_case("F45 w4_extra 缺 rng 键", snap14, func(s): s["w4_extra"].erase("rng"), "W4_SNAPSHOT_VERSION_MISMATCH")
	_tamper_case("F46 containers 缺 fiscal_v1", snap14, func(s): s["w4_extra"]["containers"].erase("fiscal_v1"), "W4_SNAPSHOT_VERSION_MISMATCH")
	_tamper_case("F47 containers 多未知容器", snap14, func(s): s["w4_extra"]["containers"]["other"] = {}, "W4_SNAPSHOT_VERSION_MISMATCH")
	_tamper_case("F48 顶层多未知键", snap14, func(s): s["extra_top"] = 1, "W4_SNAPSHOT_VERSION_MISMATCH")
	# 篡改 containers 金额（重算 tables_hash）→ W4_SNAPSHOT_INTEGRITY
	_tamper_case("F50 containers 现金 +1（重算 hash）", snap14, func(s): s["w4_extra"]["containers"]["fiscal_v1"]["treasury_cash_qian"] = int(s["w4_extra"]["containers"]["fiscal_v1"]["treasury_cash_qian"]) + 1, "W4_SNAPSHOT_INTEGRITY", true)
	_tamper_case("F51 containers 仓粮 +1（重算 hash）", snap14, func(s): s["w4_extra"]["containers"]["fiscal_v1"]["treasury_grain_he"] = int(s["w4_extra"]["containers"]["fiscal_v1"]["treasury_grain_he"]) + 1, "W4_SNAPSHOT_INTEGRITY", true)
	_tamper_case("F52 fiscal 缺少 private 区域键（重算 hash）", snap14, func(s): s["w4_extra"]["containers"]["fiscal_v1"]["private_cash_qian_by_region"].erase("qin_qixi"), "W4_SNAPSHOT_INTEGRITY", true)
	_tamper_case("F53 fiscal seq=999（重算 hash）", snap14, func(s): s["w4_extra"]["containers"]["fiscal_v1"]["seq"] = 999, "W4_SNAPSHOT_INTEGRITY", true)
	_tamper_case("F54 fiscal 顶层多键（重算 hash）", snap14, func(s): s["w4_extra"]["containers"]["fiscal_v1"]["extra"] = 1, "W4_SNAPSHOT_INTEGRITY", true)
	_tamper_case("F55 fiscal distress 不一致（重算 hash）", snap14, func(s): s["w4_extra"]["containers"]["fiscal_v1"]["distress"]["corvee_bp"] = 9000, "W4_SNAPSHOT_INTEGRITY", true)
	_tamper_case("F56 fiscal ledger 末条 seq 被改（重算 hash）", snap14, func(s): s["w4_extra"]["containers"]["fiscal_v1"]["ledger"][16]["seq"] = 99, "W4_SNAPSHOT_INTEGRITY", true)
	# 篡改 w4_extra 的 hash / rng / day_closed
	_tamper_case("F60 tables_hash 改（不重算）", snap14, func(s): s["w4_extra"]["tables_hash"] = "0".repeat(64), "W4_SNAPSHOT_INTEGRITY")
	_tamper_case("F61 base_w3_hash 改（重算 tables_hash）", snap14, func(s): s["w4_extra"]["base_w3_hash"] = "0".repeat(64), "W4_SNAPSHOT_INTEGRITY", true)
	_tamper_case("F62 rng.version=2（重算 hash）", snap14, func(s): s["w4_extra"]["rng"]["version"] = 2, "W4_SNAPSHOT_INTEGRITY", true)
	_tamper_case("F63 rng 多流（重算 hash）", snap14, func(s): s["w4_extra"]["rng"]["streams"]["s"] = 1, "W4_SNAPSHOT_INTEGRITY", true)
	_tamper_case("F64 day_closed 非 bool（重算 hash）", snap14, func(s): s["w4_extra"]["day_closed"] = "yes", "W4_SNAPSHOT_INTEGRITY", true)
	# journal / idempotency 篡改
	_tamper_case("F70 journal[13].result 被改（重算 hash）", snap14, func(s): s["w4_extra"]["journal"][13]["result"]["code"] = "TAMPERED", "W4_SNAPSHOT_INTEGRITY", true)
	_tamper_case("F71 journal 删末条（重算 hash）", snap14, func(s): s["w4_extra"]["journal"].pop_back(), "W4_SNAPSHOT_INTEGRITY", true)
	_tamper_case("F72 journal 交换前两条（重算 hash）", snap14, func(s):
		var a = s["w4_extra"]["journal"][0]
		s["w4_extra"]["journal"][0] = s["w4_extra"]["journal"][1]
		s["w4_extra"]["journal"][1] = a, "W4_SNAPSHOT_INTEGRITY", true)
	_tamper_case("F73 journal[3].seq 被改（重算 hash）", snap14, func(s): s["w4_extra"]["journal"][3]["seq"] = 99, "W4_SNAPSHOT_INTEGRITY", true)
	_tamper_case("F74 journal[5].op 改 w4_request（重算 hash）", snap14, func(s): s["w4_extra"]["journal"][5]["op"] = "w4_request", "W4_SNAPSHOT_INTEGRITY", true)
	_tamper_case("F75 journal[0].payload.n 改 2（重算 hash）", snap14, func(s): s["w4_extra"]["journal"][0]["payload"]["n"] = 2, "W4_SNAPSHOT_INTEGRITY", true)
	_tamper_case("F76 journal 加未知 op（重算 hash）", snap14, func(s): s["w4_extra"]["journal"][0]["op"] = "unknown_op", "W4_SNAPSHOT_INTEGRITY", true)
	_tamper_case("F77 journal[14].result.ok=false（重算 hash）", snap15, func(s): s["w4_extra"]["journal"][14]["result"]["ok"] = false, "W4_SNAPSHOT_INTEGRITY", true)
	_tamper_case("F78 journal[14].payload.household_qian=7（重算 hash）", snap15, func(s): s["w4_extra"]["journal"][14]["payload"]["household_qian"] = 7, "W4_SNAPSHOT_INTEGRITY", true)
	_tamper_case("F79 journal[14].kind 改 tax_waiver_apply（重算 hash）", snap15, func(s): s["w4_extra"]["journal"][14]["kind"] = "tax_waiver_apply", "W4_SNAPSHOT_INTEGRITY", true)
	_tamper_case("F80 idempotency digest 改 0（重算 hash）", snap15, func(s): s["w4_extra"]["idempotency"]["tax_policy_set:k1"]["digest"] = "0".repeat(64), "W4_SNAPSHOT_INTEGRITY", true)
	_tamper_case("F81 idempotency seq 改 99（重算 hash）", snap15, func(s): s["w4_extra"]["idempotency"]["tax_policy_set:k1"]["seq"] = 99, "W4_SNAPSHOT_INTEGRITY", true)
	_tamper_case("F82 idempotency 多条无对应 journal（重算 hash）", snap15, func(s): s["w4_extra"]["idempotency"]["tax_waiver_apply:ghost"] = s["w4_extra"]["idempotency"]["tax_policy_set:k1"].duplicate(true), "W4_SNAPSHOT_INTEGRITY", true)
	_tamper_case("F83 idempotency 缺条目（重算 hash）", snap15, func(s): s["w4_extra"]["idempotency"].erase("tax_policy_set:k1"), "W4_SNAPSHOT_INTEGRITY", true)
	_tamper_case("F84 idempotency result 改（重算 hash）", snap15, func(s): s["w4_extra"]["idempotency"]["tax_policy_set:k1"]["result"]["policy"]["household_qian"] = 7, "W4_SNAPSHOT_INTEGRITY", true)
	# 篡改 W3 侧（economy 金额）+ 重算 hash → 经 W3 自校验拒绝（W4_INVALID_PAYLOAD 或 W4_SNAPSHOT_INTEGRITY 均表示拒绝）
	_tamper_case_any("F85 W3 economy 篡改（重算 hash）", snap14, func(s): s["w3"]["economy"]["state"]["regions"]["qin_qixi"]["labor_month"]["remaining_days"] = int(s["w3"]["economy"]["state"]["regions"]["qin_qixi"]["labor_month"]["remaining_days"]) + 1, ["W4_SNAPSHOT_INTEGRITY", "W4_INVALID_PAYLOAD", "W4_SNAPSHOT_VERSION_MISMATCH"], true)
	# 篡改 bridge_v1（回执字段改）+ 重算 hash
	_tamper_case_any("F86 W3 bridge_v1 改 version（重算 hash）", snap14, func(s): s["w3"]["w3_extra"]["bridge_v1"]["version"] = 2, ["W4_SNAPSHOT_INTEGRITY", "W4_BRIDGE_UNAVAILABLE"], true)

	# ---------- F90+ harvest 之后的 clone / from_snapshot（契约 §6 要求 OK；当前实现缺陷 → 预期失败） ----------
	var sh = _must_session("F90 harvest 快照会话")
	if sh != null:
		sh.run_days(129)
		var hres: Dictionary = sh.w3_request("harvest", {"region_id": "qin_qixi", "plot_id": "qin_qixi_p02"})
		_ck("F90 harvest 前置 ok", bool(hres.get("ok", false)), "ok=true", "code=%s msg=%s" % [str(hres.get("code", "")), str(hres.get("message", ""))])
		if bool(hres.get("ok", false)):
			var snap_h: Dictionary = sh.w4_snapshot()
			var stored_bh: String = str(snap_h["w4_extra"]["base_w3_hash"])
			var recomputed_bh: String = sh._compute_base_w3_hash(snap_h["w3"])
			_ck("F91 harvest 后 base_w3_hash 应等于按 W3 重算值（契约 §6）", stored_bh == recomputed_bh, recomputed_bh, stored_bh)
			var frh: Dictionary = W4Session.from_snapshot_w4(snap_h, raw_reg, "QIN", w3_tables, w4_tables)
			_ck("F92 harvest 后 from_snapshot_w4 应成功", bool(frh.get("ok", false)), "ok=true", "code=%s msg=%s" % [str(frh.get("code", "")), str(frh.get("message", ""))])
			var clh: Dictionary = sh.clone()
			_ck("F93 harvest 后 clone() 应成功", bool(clh.get("ok", false)), "ok=true", "code=%s msg=%s" % [str(clh.get("code", "")), str(clh.get("message", ""))])
			if bool(clh.get("ok", false)):
				_eq("F94 harvest 后 clone 快照一致", EconomyLoader.canonical_text(clh["session"].w4_snapshot()), EconomyLoader.canonical_text(snap_h))


func _tamper_case(name: String, base_snap: Dictionary, mutate: Callable, expected_code: String, rehash: bool = false) -> void:
	_tamper_case_any(name, base_snap, mutate, [expected_code], rehash)


func _tamper_case_any(name: String, base_snap: Dictionary, mutate: Callable, expected_codes: Array, rehash: bool = false) -> void:
	var s: Dictionary = base_snap.duplicate(true)
	mutate.call(s)
	if rehash:
		s["w4_extra"]["tables_hash"] = W4Session._compute_tables_hash_of(w4_tables, s["w4_extra"])
	var r: Dictionary = W4Session.from_snapshot_w4(s, raw_reg, "QIN", w3_tables, w4_tables)
	var code_s: String = str(r.get("code", ""))
	_ck(name + " | 拒绝 code∈" + str(expected_codes), (not bool(r.get("ok", true))) and expected_codes.has(code_s), "reject code∈" + str(expected_codes), "ok=%s code=%s msg=%s" % [str(r.get("ok", true)), code_s, str(r.get("message", ""))])


# ============================================================ G 守恒/回归

func _test_G_conservation_regression() -> void:
	# G01–G10 守恒与账户非负在 C 组已逐月断言；此处对新建会话做一次完整评税再断言
	var sg3 = _must_session("G00 回归会话")
	if sg3 != null:
		var sn0: Dictionary = sg3.w4_snapshot()
		var econ0: String = str(sn0["w3"]["economy"]["table_hash"])
		var v60: String = str(sn0["w3"]["w3_extra"]["v6"]["tables_hash"])
		var ww0: String = str(sn0["w3"]["w3_extra"]["waterworks_v1"]["tables_hash"])
		var bh0: String = str(sn0["w4_extra"]["base_w3_hash"])
		var br0: String = EconomyLoader.canonical_text(sn0["w3"]["w3_extra"]["bridge_v1"])
		var r1: Dictionary = sg3.run_days(14)
		_ck("G01 run_days(14) ok", bool(r1.get("ok", false)), "ok=true", str(r1.get("code", "")))
		var sn1: Dictionary = sg3.w4_snapshot()
		_eq("G02 W3 economy.table_hash 前后不变", str(sn1["w3"]["economy"]["table_hash"]), econ0)
		_eq("G03 W3 v6.tables_hash 前后不变", str(sn1["w3"]["w3_extra"]["v6"]["tables_hash"]), v60)
		_eq("G04 W3 waterworks_v1.tables_hash 前后不变", str(sn1["w3"]["w3_extra"]["waterworks_v1"]["tables_hash"]), ww0)
		_eq("G05 W4 base_w3_hash 前后不变（无桥操作）", str(sn1["w4_extra"]["base_w3_hash"]), bh0)
		_eq("G06 W3 bridge_v1 未变（无桥操作）", EconomyLoader.canonical_text(sn1["w3"]["w3_extra"]["bridge_v1"]), br0)
		var f: Dictionary = sg3._fiscal()
		_eq("G07 1/15 后 all_cash=1000000", _all_cash(f), 1000000)
		_eq("G08 1/15 后 domestic+sink=1000000", _domestic(f) + int(f["cash_fee_sink_qian"]), 1000000)
		_eq("G09 1/15 后 sink 增量=257=Σfee（qixi 144 + weibei 113）", f["cash_fee_sink_qian"], 144 + 113)
		_eq("G10 1/15 后 treasury=212586=200000+Σnet", f["treasury_cash_qian"], 200000 + 7053 + 5533)
		var nonneg: bool = int(f["treasury_cash_qian"]) >= 0 and int(f["cash_fee_sink_qian"]) >= 0 and int(f["external_sector_cash_qian"]) >= 0 and int(f["treasury_grain_he"]) >= 0
		for v in (f["private_cash_qian_by_region"] as Dictionary).values():
			if int(v) < 0:
				nonneg = false
		_ck("G11 各账户非负", nonneg, "all>=0", _s(f))
		# 追加 W4 写请求后守恒仍成立、W3 哈希仍不变
		sg3.w4_request("tax_waiver_apply", {"region": "qin_qixi", "tax_type": "poll_household", "year": -770, "month": 5, "waive_bp": 1000, "client_key": "g1"})
		var f2: Dictionary = sg3._fiscal()
		var sn2: Dictionary = sg3.w4_snapshot()
		_eq("G12 追加 W4 请求后 all_cash 守恒", _all_cash(f2), 1000000)
		_eq("G13 追加 W4 请求后 W3 哈希不变", [str(sn2["w3"]["economy"]["table_hash"]), str(sn2["w3"]["w3_extra"]["v6"]["tables_hash"]), str(sn2["w3"]["w3_extra"]["waterworks_v1"]["tables_hash"])], [econ0, v60, ww0])
		_eq("G14 追加 W4 请求后 base_w3_hash 不变", str(sn2["w4_extra"]["base_w3_hash"]), bh0)
		# W3 既有公开入口拒绝 w4_corvee / w4_extract / priority 6（v8 会话）
		var v8 = sg3._w3
		var snap_g: String = EconomyLoader.canonical_text(sg3.w4_snapshot())
		var lr_c: Dictionary = v8.economy_request({"kind": "labor_allocate", "region_id": "qin_qixi", "demands": [{"demander": "w4_corvee", "use": "w4_corvee", "priority": 6, "days_needed": 1}]})
		_ck("G15 W3 公开入口拒绝 w4_corvee（USE_BRIDGE_ONLY）", (not bool(lr_c.get("ok", true))) and str(lr_c.get("code", "")) == "USE_BRIDGE_ONLY", "USE_BRIDGE_ONLY", "ok=%s code=%s msg=%s" % [str(lr_c.get("ok", true)), str(lr_c.get("code", "")), str(lr_c.get("message", ""))])
		var lr_e: Dictionary = v8.economy_request({"kind": "labor_allocate", "region_id": "qin_qixi", "demands": [{"demander": "w4_extract", "use": "w4_extract", "priority": 6, "days_needed": 1}]})
		_ck("G16 W3 公开入口拒绝 w4_extract（USE_BRIDGE_ONLY）", (not bool(lr_e.get("ok", true))) and str(lr_e.get("code", "")) == "USE_BRIDGE_ONLY", "USE_BRIDGE_ONLY", "ok=%s code=%s msg=%s" % [str(lr_e.get("ok", true)), str(lr_e.get("code", "")), str(lr_e.get("message", ""))])
		var lr_p6: Dictionary = v8.economy_request({"kind": "labor_allocate", "region_id": "qin_qixi", "demands": [{"demander": "x", "use": "farm_core", "priority": 6, "days_needed": 1}]})
		_ck("G17 W3 公开入口拒绝 farm_core priority 6（INVALID_PRIORITY）", (not bool(lr_p6.get("ok", true))) and str(lr_p6.get("code", "")) == "INVALID_PRIORITY", "INVALID_PRIORITY", "ok=%s code=%s msg=%s" % [str(lr_p6.get("ok", true)), str(lr_p6.get("code", "")), str(lr_p6.get("message", ""))])
		var lr_use: Dictionary = v8.economy_request({"kind": "labor_allocate", "region_id": "qin_qixi", "demands": [{"demander": "x", "use": "canal", "priority": 1, "days_needed": 1}]})
		_ck("G18 W3 公开入口拒绝未知 use（INVALID_USE）", (not bool(lr_use.get("ok", true))) and str(lr_use.get("code", "")) == "INVALID_USE", "INVALID_USE", "ok=%s code=%s msg=%s" % [str(lr_use.get("ok", true)), str(lr_use.get("code", "")), str(lr_use.get("message", ""))])
		_eq("G19 W3 公开入口拒绝后 W4 快照逐字不变", EconomyLoader.canonical_text(sg3.w4_snapshot()), snap_g)
		# 运行结束容器校验仍通过
		var vcg: Dictionary = FiscalV1.validate_container(f2, params, region_ids)
		_ck("G20 回归会话容器校验通过", bool(vcg.get("ok", false)), "ok=true", "code=%s msg=%s" % [str(vcg.get("code", "")), str(vcg.get("message", ""))])
		# 再跑 1 天（跨过 1/15 到 1/16）确保自动评税仅一次、无重复
		sg3.run_day()
		_eq("G21 1/16 无额外评税（ledger seq 仍 17+1）", sg3._fiscal()["seq"], 18)
		_eq("G22 1/16 all_cash 守恒", _all_cash(sg3._fiscal()), 1000000)
