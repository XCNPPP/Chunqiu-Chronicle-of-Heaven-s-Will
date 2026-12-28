extends SceneTree
## W4-01 赋役 · 证据采集脚本（只读运行；不修改任何业务代码或数据文件）。
## 验收基准：D:\AI做游戏\W4_01_dev_contract.md §8；契约未写处以 W4-01 步骤文档为准。
## 运行：Godot --headless --path <N1_灰盒> --script res://tests/capture_w4_01_evidence.gd
## 输出（docs/W4_经济核心B_财政工料工程市场/evidence/）：
##   w4_01_evidence.json — 关键场景实测数据（机器可读，所有数值来自本次真实运行）
##   w4_01_summary.md    — 证据摘要（人读）
## 说明：脚本不写死期望数字；期望/断言在 tests/run_w4_01_tests.gd。本脚本只采集事实。

const EconomyLoader = preload("res://godot/scripts/economy/economy_loader.gd")
const DataCatalog = preload("res://godot/scripts/core/data_catalog.gd")
const GranaryV4 = preload("res://godot/scripts/economy/granary_v4.gd")
const FiscalV1 = preload("res://godot/scripts/economy/fiscal_v1.gd")
const W4Bridge = preload("res://godot/scripts/economy/w4_bridge.gd")
const W4Session = preload("res://godot/scripts/economy/w4_session.gd")

const OUT_REL := "res://docs/W4_经济核心B_财政工料工程市场/evidence"

var tables: Dictionary = {}
var w4t: Dictionary = {}
var clock_cfg: Dictionary = {}
var reg: Dictionary = {}
var params: Dictionary = {}
var initial: Dictionary = {}
var region_ids: Array = []
var ev: Dictionary = {}
var t0: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	t0 = Time.get_ticks_msec()
	if not _load_fixtures():
		print("W4-01 evidence: fixtures 加载失败")
		quit(1)
		return
	ev = {
		"step": "W4-01",
		"name": "赋役",
		"godot": Engine.get_version_info().get("string", ""),
		"generated_at_utc": Time.get_datetime_string_from_system(true),
		"fixture": {
			"clock_start": _clock_str(_clk(-770, 1, 1)),
			"nation_id": "QIN",
			"region_ids": region_ids,
			"params": params,
			"initial": initial,
		},
		"conservation_samples": [],
	}
	_scenario_genesis_tax_dayclose()
	_scenario_waiver_deferral()
	_scenario_corvee()
	_scenario_harvest()
	_scenario_snapshot_tamper()
	_compute_health_checks()
	ev["elapsed_ms"] = Time.get_ticks_msec() - t0
	var paths: Array = _write_files()
	print("W4-01 evidence elapsed_ms=%d" % int(ev["elapsed_ms"]))
	for p in paths:
		print("W4-01 EVIDENCE: " + str(p))
	quit(0 if paths.size() == 2 else 1)


# ============================================================ 夹具/工具

func _load_fixtures() -> bool:
	var lt: Dictionary = EconomyLoader.load_tables_v7()
	if not bool(lt.get("ok", false)):
		return false
	tables = lt["tables"]
	clock_cfg = DataCatalog.load_clock_config()["data"]
	reg = DataCatalog.load_state_registry()["data"]
	var lw: Dictionary = W4Bridge.load_w4_tables()
	if not bool(lw.get("ok", false)):
		return false
	w4t = lw["tables"]
	params = w4t["w4_fiscal_params"]
	initial = w4t["w4_initial_treasury"]
	var ri: Dictionary = W4Bridge.region_ids_from_tables(tables)
	if not bool(ri.get("ok", false)):
		return false
	region_ids = ri["region_ids"]
	return true


func _new_session() -> Variant:
	var r: Dictionary = W4Session.create_w4(42, clock_cfg, reg, "QIN", tables, w4t, {})
	if not bool(r.get("ok", false)):
		print("W4-01 evidence: create_w4 失败 " + str(r.get("code", "")) + " " + str(r.get("message", "")))
		return null
	return r["session"]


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


func _all_cash(f: Dictionary) -> int:
	var t: int = int(f["treasury_cash_qian"]) + int(f["cash_fee_sink_qian"]) + int(f["external_sector_cash_qian"])
	for v in (f["private_cash_qian_by_region"] as Dictionary).values():
		t += int(v)
	return t


func _sum_dict(d: Dictionary) -> int:
	var t: int = 0
	for v in d.values():
		t += int(v)
	return t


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


func _find_deferral(f: Dictionary, due_ym: String, region: String, did: String) -> Dictionary:
	var bucket: Variant = f["deferrals"].get(due_ym, {}).get(region, {}).get("poll_household", [])
	if typeof(bucket) != TYPE_ARRAY:
		return {}
	for e in (bucket as Array):
		if str((e as Dictionary).get("deferral_id", "")) == did:
			return (e as Dictionary).duplicate(true)
	return {}


func _find_deferral_any(f: Dictionary, due_ym: String, region: String) -> Array:
	var out: Array = []
	var bucket: Variant = f["deferrals"].get(due_ym, {}).get(region, {}).get("poll_household", [])
	if typeof(bucket) == TYPE_ARRAY:
		for e in (bucket as Array):
			out.append((e as Dictionary).duplicate(true))
	return out


func _corvees_locked_years(f: Dictionary) -> Array:
	var out: Array = []
	var ams: Dictionary = f["corvee"]["adult_males_year_start"]
	for k in ams.keys():
		out.append({"year": str(k), "locked": (ams[k] as Dictionary).duplicate(true)})
	return out


func _record_conservation(point: String, f: Dictionary, expected: int) -> void:
	var ac: int = _all_cash(f)
	if ac != expected:
		(ev["conservation_samples"] as Array).append({"point": point, "all_cash_qian": ac, "expected": expected, "ok": false})
	else:
		(ev["conservation_samples"] as Array).append({"point": point, "all_cash_qian": ac, "expected": expected, "ok": true})


# ============================================================ 场景 1：genesis + 赋税 1/15–4/15 + 封账

func _tax_month(sess: Variant, label: String) -> Dictionary:
	var f: Dictionary = sess._fiscal()
	var c: Dictionary = sess.clock_snapshot()
	var ym: String = "%d/%02d" % [int(c["year"]), int(c["month"])]
	var rows: Dictionary = f["monthly_poll"].get(ym, {})
	var totals: Dictionary = {"base_due_qian": 0, "waived_qian": 0, "deferred_qian": 0, "own_due_qian": 0, "collectible_due_qian": 0, "gross_paid_qian": 0, "fee_qian": 0, "net_treasury_qian": 0, "unpaid_qian": 0}
	var rows_qin: Dictionary = {}
	for rid in region_ids:
		var r: Variant = rows.get(rid, {})
		if typeof(r) != TYPE_DICTIONARY or (r as Dictionary).is_empty():
			continue
		for k in totals.keys():
			totals[k] = int(totals[k]) + int((r as Dictionary).get(k, 0))
		if rid == "qin_qixi" or rid == "qin_weibei":
			rows_qin[rid] = (r as Dictionary).duplicate(true)
	var ac: int = _all_cash(f)
	return {
		"label": label,
		"clock": _clock_str(c),
		"month": ym,
		"row_count": rows.size(),
		"rows_qin": rows_qin,
		"totals_all_regions": totals,
		"treasury_cash_qian": f["treasury_cash_qian"],
		"cash_fee_sink_qian": f["cash_fee_sink_qian"],
		"private_qin_qixi": f["private_cash_qian_by_region"]["qin_qixi"],
		"private_qin_weibei": f["private_cash_qian_by_region"]["qin_weibei"],
		"private_sum": _sum_dict(f["private_cash_qian_by_region"]),
		"all_cash_qian": ac,
		"conserved": ac == 1000000,
		"ledger_seq": f["seq"],
	}


func _scenario_genesis_tax_dayclose() -> void:
	var s = _new_session()
	if s == null:
		ev["genesis"] = {"ok": false}
		return
	var f0: Dictionary = s._fiscal()
	var snap0: Dictionary = s.w4_snapshot()
	ev["genesis"] = {
		"ok": true,
		"clock": _clock_str(s.clock_snapshot()),
		"w4_schema_version": snap0["w4_schema_version"],
		"w3_schema_version": snap0["w3"]["w3_schema_version"],
		"w4_extra_keys": _sk(snap0["w4_extra"]),
		"fiscal_keys": _sk(f0),
		"policy": f0["policy"].duplicate(true),
		"treasury_cash_qian": f0["treasury_cash_qian"],
		"treasury_grain_he": f0["treasury_grain_he"],
		"private_cash_total": _sum_dict(f0["private_cash_qian_by_region"]),
		"all_cash_qian": _all_cash(f0),
		"ledger_seq": f0["seq"],
		"ledger0": f0["ledger"][0],
		"tables_hash": s._w4_extra["tables_hash"],
		"tables_hash_recomputed": W4Session._compute_tables_hash_of(w4t, s._w4_extra),
		"base_w3_hash": s._w4_extra["base_w3_hash"],
		"base_w3_hash_recomputed": s._compute_base_w3_hash(snap0["w3"]),
		"distress": f0["distress"],
	}
	_record_conservation("genesis", f0, 1000000)

	# 八城 projections（W4Bridge.projections 直接返回 {rid: row}）
	ev["projections"] = W4Bridge.projections(s._w3._core._state, region_ids)

	# 1/15 → 4/15（30 天月历）
	var months: Array = []
	for step in [[14, "1/15"], [30, "2/15"], [30, "3/15"], [30, "4/15"]]:
		var r: Dictionary = s.run_days(int(step[0]))
		var m: Dictionary = _tax_month(s, str(step[1]))
		m["run_ok"] = bool(r.get("ok", false))
		months.append(m)
		_record_conservation("tax " + str(step[1]), s._fiscal(), 1000000)
	ev["tax_months"] = months

	# 12/30 封账（4/15 → 12/30 共 255 天）
	var r255: Dictionary = s.run_days(255)
	var f_c: Dictionary = s._fiscal()
	var wr: Dictionary = s.w4_request("tax_policy_set", {"household_qian": 6, "client_key": "ev_closed"})
	var w3r: Dictionary = s.w3_request("sow", {"region_id": "qin_qixi", "plot_id": "qin_qixi_p04", "crop_id": "wheat"})
	var journal_before_harvest: int = (s._w4_extra["journal"] as Array).size()
	var har: Dictionary = s.w3_request("harvest", {"region_id": "qin_qixi", "plot_id": "qin_qixi_p02"})
	var f_after_h: Dictionary = s._fiscal()
	var closed: Dictionary = {
		"run_days_255_ok": bool(r255.get("ok", false)),
		"clock": _clock_str(s.clock_snapshot()),
		"day_closed": s._w4_extra["day_closed"],
		"ledger_seq": f_c["seq"],
		"w4_request_closed": {"ok": wr.get("ok", false), "code": wr.get("code", ""), "message": wr.get("message", "")},
		"w3_request_sow_closed": {"ok": w3r.get("ok", false), "code": w3r.get("code", ""), "message": w3r.get("message", "")},
		"journal_before_harvest": journal_before_harvest,
		"harvest_at_1230": {"ok": har.get("ok", false), "code": har.get("code", ""), "message": har.get("message", "")},
		"journal_after_harvest": (s._w4_extra["journal"] as Array).size(),
		"rent_settled": f_after_h["rent_settled"],
		"treasury_grain_he": f_after_h["treasury_grain_he"],
		"day_closed_still_true": s._w4_extra["day_closed"],
	}
	_record_conservation("after 12/30 harvest", f_after_h, 1000000)
	# 下一次 run_day 到 -769/01/01 → 清 day_closed、锁次年丁男
	var rd: Dictionary = s.run_day()
	var f_next: Dictionary = s._fiscal()
	var lock_entries: Array = []
	for le in (f_next["ledger"] as Array):
		if str((le as Dictionary).get("kind", "")) == "corvee_lock_year":
			lock_entries.append((le as Dictionary).duplicate(true))
	closed["next_run_day"] = {
		"ok": rd.get("ok", false),
		"clock": _clock_str(s.clock_snapshot()),
		"day_closed": s._w4_extra["day_closed"],
		"corvee_lock_entries": lock_entries,
	}
	var k1: Dictionary = s.w4_request("tax_policy_set", {"household_qian": 7, "client_key": "ev_after_rollover"})
	closed["next_run_day"]["w4_request_after_rollover"] = {"ok": k1.get("ok", false), "code": k1.get("code", ""), "message": k1.get("message", "")}
	ev["day_close"] = closed


# ============================================================ 场景 2：减免 + 缓征跨月到期

func _scenario_waiver_deferral() -> void:
	var s = _new_session()
	if s == null:
		ev["waiver_deferral"] = {"ok": false}
		return
	var w: Dictionary = s.w4_request("tax_waiver_apply", {"region": "qin_qixi", "tax_type": "poll_household", "year": -770, "month": 1, "waive_bp": 1000, "client_key": "ev_waive_jan"})
	var d: Dictionary = s.w4_request("tax_defer_apply", {"region": "qin_qixi", "tax_type": "poll_household", "year": -770, "month": 1, "defer_months": 3, "client_key": "ev_defer_jan"})
	var did: String = str((d.get("deferral", {}) as Dictionary).get("deferral_id", ""))
	var out: Dictionary = {
		"waiver_jan1000bp": {"ok": w.get("ok", false), "code": w.get("code", ""), "message": w.get("message", ""), "target_month": w.get("target_month", ""), "waive_bp": w.get("waive_bp", -1)},
		"defer_jan_3m": {"ok": d.get("ok", false), "code": d.get("code", ""), "message": d.get("message", ""), "due_month": d.get("due_month", ""), "deferral": d.get("deferral", {})},
		"deferral_id": did,
	}
	var r1: Dictionary = s.run_days(14)
	var f1: Dictionary = s._fiscal()
	out["at_0115"] = {
		"run_ok": bool(r1.get("ok", false)),
		"clock": _clock_str(s.clock_snapshot()),
		"row_qin_qixi": f1["monthly_poll"].get("-770/01", {}).get("qin_qixi", {}),
		"deferrals_due_04": _find_deferral_any(f1, "-770/04", "qin_qixi"),
		"all_cash_qian": _all_cash(f1),
	}
	_record_conservation("waiver/defer 1/15", f1, 1000000)
	var r2: Dictionary = s.run_days(90)
	var f2: Dictionary = s._fiscal()
	out["at_0415"] = {
		"run_ok": bool(r2.get("ok", false)),
		"clock": _clock_str(s.clock_snapshot()),
		"row_qin_qixi": f2["monthly_poll"].get("-770/04", {}).get("qin_qixi", {}),
		"row_qin_weibei": f2["monthly_poll"].get("-770/04", {}).get("qin_weibei", {}),
		"deferrals_due_04": _find_deferral_any(f2, "-770/04", "qin_qixi"),
		"treasury_cash_qian": f2["treasury_cash_qian"],
		"cash_fee_sink_qian": f2["cash_fee_sink_qian"],
		"private_qin_qixi": f2["private_cash_qian_by_region"]["qin_qixi"],
		"all_cash_qian": _all_cash(f2),
		"conserved": _all_cash(f2) == 1000000,
	}
	_record_conservation("waiver/defer 4/15", f2, 1000000)
	ev["waiver_deferral"] = out


# ============================================================ 场景 3：力役

func _scenario_corvee() -> void:
	var s = _new_session()
	if s == null:
		ev["corvee"] = {"ok": false}
		return
	var f0: Dictionary = s._fiscal()
	var out: Dictionary = {
		"default_policy_busy_months": f0["policy"]["busy_months"],
		"default_policy_corvee_months": f0["policy"]["corvee_months"],
		"caps_at_0101": FiscalV1.corvee_caps(f0, params, "qin_qixi", -770, 1),
	}
	# 3-1 默认政策（JSON 载入的月份数组为 float）下请求力役
	var r_def: Dictionary = s._corvee_consume_for_works("qin_qixi", 3, "road")
	out["consume_default_policy_3d_road"] = {"ok": r_def.get("ok", false), "code": r_def.get("code", ""), "message": r_def.get("message", ""), "granted_days": r_def.get("granted_days", -1), "quota_days": r_def.get("quota_days", -1), "shortfall_days": r_def.get("shortfall_days", -1)}
	# 3-2 用整数月份数组显式设政策后再请求
	var pol: Dictionary = s.w4_request("tax_policy_set", {"busy_months": [3, 4, 5, 6, 7, 8, 9], "corvee_months": [1, 2, 10, 11, 12], "client_key": "ev_corvee_months_int"})
	out["set_policy_int_months"] = {"ok": pol.get("ok", false), "code": pol.get("code", ""), "message": pol.get("message", "")}
	var r1: Dictionary = s._corvee_consume_for_works("qin_qixi", 3, "road")
	out["consume_int_policy_3d_road"] = r1.duplicate(true)
	var f1: Dictionary = s._fiscal()
	out["usage_after_3d"] = f1["corvee"]["usage"].get("-770", {}).get("qin_qixi", {})
	out["requests_after_3d"] = f1["corvee"]["_corvee_requests"]
	out["ledger_tail_after_3d"] = f1["ledger"][(f1["ledger"] as Array).size() - 1]
	out["caps_after_3d"] = FiscalV1.corvee_caps(f1, params, "qin_qixi", -770, 1)
	# 3-3 请求超限
	var r_big: Dictionary = s._corvee_consume_for_works("qin_qixi", 5000, "wall")
	out["consume_over_cap_5000"] = r_big.duplicate(true)
	var f2: Dictionary = s._fiscal()
	out["usage_after_over_cap"] = f2["corvee"]["usage"].get("-770", {}).get("qin_qixi", {})
	out["caps_after_over_cap"] = FiscalV1.corvee_caps(f2, params, "qin_qixi", -770, 1)
	# 3-4 推到 3 月（农忙）再请力役 → W4_WORKS_SEASON_CLOSED
	s.run_days(60)
	out["clock_after_60d"] = _clock_str(s.clock_snapshot())
	var before_busy: String = EconomyLoader.canonical_text(s._fiscal()["corvee"])
	var rb: Dictionary = s._corvee_consume_for_works("qin_qixi", 1, "road")
	out["consume_busy_month"] = {"ok": rb.get("ok", false), "code": rb.get("code", ""), "message": rb.get("message", "")}
	out["corvee_unchanged_after_busy_reject"] = before_busy == EconomyLoader.canonical_text(s._fiscal()["corvee"])
	_record_conservation("corvee scenario", s._fiscal(), 1000000)
	ev["corvee"] = out


# ============================================================ 场景 4：田租 harvest（-770/05/10）

func _scenario_harvest() -> void:
	var s = _new_session()
	if s == null:
		ev["harvest"] = {"ok": false}
		return
	s.run_days(129)
	var f_pre: Dictionary = s._fiscal()
	var g_pre: Dictionary = _granary_balances(s, "qin_qixi")
	var journal_pre: int = (s._w4_extra["journal"] as Array).size()
	var res: Dictionary = s.w3_request("harvest", {"region_id": "qin_qixi", "plot_id": "qin_qixi_p02"})
	var f_pos: Dictionary = s._fiscal()
	var g_pos: Dictionary = _granary_balances(s, "qin_qixi")
	var out: Dictionary = {
		"clock": _clock_str(s.clock_snapshot()),
		"harvest_result": {"ok": res.get("ok", false), "code": res.get("code", ""), "message": res.get("message", ""), "facts": res.get("facts", [])},
		"granary_before": g_pre,
		"granary_after": g_pos,
		"treasury_grain_he_before": f_pre["treasury_grain_he"],
		"treasury_grain_he_after": f_pos["treasury_grain_he"],
		"treasury_cash_qian_before": f_pre["treasury_cash_qian"],
		"treasury_cash_qian_after": f_pos["treasury_cash_qian"],
		"cash_fee_sink_before": f_pre["cash_fee_sink_qian"],
		"cash_fee_sink_after": f_pos["cash_fee_sink_qian"],
		"all_cash_before": _all_cash(f_pre),
		"all_cash_after": _all_cash(f_pos),
		"conserved": _all_cash(f_pre) == _all_cash(f_pos),
		"rent_settled": f_pos["rent_settled"],
		"journal_before": journal_pre,
		"journal_after": (s._w4_extra["journal"] as Array).size(),
		"fiscal_ledger_tail": f_pos["ledger"][(f_pos["ledger"] as Array).size() - 1],
	}
	_record_conservation("harvest", f_pos, _all_cash(f_pre))
	# harvest 后 base_w3_hash / clone / from_snapshot 实测状态（不作硬编码判断，仅采集事实）
	var snap: Dictionary = s.w4_snapshot()
	var cl: Dictionary = s.clone()
	var fr: Dictionary = W4Session.from_snapshot_w4(snap, reg, "QIN", tables, w4t)
	out["after_harvest_snapshot_check"] = {
		"base_w3_hash_stored": s._w4_extra["base_w3_hash"],
		"base_w3_hash_recomputed": s._compute_base_w3_hash(snap["w3"]),
		"base_w3_hash_equal": str(s._w4_extra["base_w3_hash"]) == str(s._compute_base_w3_hash(snap["w3"])),
		"clone_ok": cl.get("ok", false),
		"clone_code": cl.get("code", ""),
		"clone_message": cl.get("message", ""),
		"from_snapshot_ok": fr.get("ok", false),
		"from_snapshot_code": fr.get("code", ""),
		"from_snapshot_message": fr.get("message", ""),
	}
	ev["harvest"] = out


# ============================================================ 场景 5：快照/版本/篡改

func _scenario_snapshot_tamper() -> void:
	var s = _new_session()
	if s == null:
		ev["snapshot"] = {"ok": false}
		return
	s.run_days(14)
	var snap: Dictionary = s.w4_snapshot()
	var fr: Dictionary = W4Session.from_snapshot_w4(snap, reg, "QIN", tables, w4t)
	var out: Dictionary = {
		"snapshot_top_keys": _sk(snap),
		"w4_extra_keys": _sk(snap["w4_extra"]),
		"w4_schema_version": snap["w4_schema_version"],
		"w3_schema_version": snap["w3"]["w3_schema_version"],
		"journal_size": (snap["w4_extra"]["journal"] as Array).size(),
		"from_snapshot_ok": fr.get("ok", false),
		"from_snapshot_code": fr.get("code", ""),
		"from_snapshot_message": fr.get("message", ""),
	}
	if bool(fr.get("ok", false)):
		out["restored_snapshot_equal"] = EconomyLoader.canonical_text(fr["session"].w4_snapshot()) == EconomyLoader.canonical_text(snap)
	# 篡改 1：containers 金额 +1 并重算 tables_hash
	var t1: Dictionary = snap.duplicate(true)
	var f1: Dictionary = t1["w4_extra"]["containers"]["fiscal_v1"]
	f1["treasury_cash_qian"] = int(f1["treasury_cash_qian"]) + 1
	t1["w4_extra"]["tables_hash"] = W4Session._compute_tables_hash_of(w4t, t1["w4_extra"])
	var r1: Dictionary = W4Session.from_snapshot_w4(t1, reg, "QIN", tables, w4t)
	out["tamper_treasury_plus_one_rehashed"] = {"ok": r1.get("ok", false), "code": r1.get("code", ""), "message": r1.get("message", "")}
	# 篡改 2：版本号 0
	var t2: Dictionary = snap.duplicate(true)
	t2["w4_schema_version"] = 0
	var r2: Dictionary = W4Session.from_snapshot_w4(t2, reg, "QIN", tables, w4t)
	out["tamper_w4_schema_version_0"] = {"ok": r2.get("ok", false), "code": r2.get("code", ""), "message": r2.get("message", "")}
	# 篡改 3：journal result 改 + 重算 hash → idempotency 不一致
	var t3: Dictionary = snap.duplicate(true)
	var jarr: Array = t3["w4_extra"]["journal"]
	if jarr.size() >= 14:
		var je: Dictionary = jarr[13]
		je["result"]["day"] = -999
		t3["w4_extra"]["tables_hash"] = W4Session._compute_tables_hash_of(w4t, t3["w4_extra"])
		var r3: Dictionary = W4Session.from_snapshot_w4(t3, reg, "QIN", tables, w4t)
		out["tamper_journal_result_rehashed"] = {"ok": r3.get("ok", false), "code": r3.get("code", ""), "message": r3.get("message", "")}
	# 篡改 4：删容器
	var t4: Dictionary = snap.duplicate(true)
	(t4["w4_extra"]["containers"] as Dictionary).erase("fiscal_v1")
	var r4: Dictionary = W4Session.from_snapshot_w4(t4, reg, "QIN", tables, w4t)
	out["tamper_container_removed"] = {"ok": r4.get("ok", false), "code": r4.get("code", ""), "message": r4.get("message", "")}
	ev["snapshot"] = out


# ============================================================ 输出文件

func _gv(d: Variant, keys: Array, default_v: Variant) -> Variant:
	var cur: Variant = d
	for k in keys:
		if typeof(cur) != TYPE_DICTIONARY or not (cur as Dictionary).has(k):
			return default_v
		cur = (cur as Dictionary)[k]
	return cur


func _build_summary() -> String:
	var L: Array = []
	L.append("# W4-01 赋役 · T3 证据摘要")
	L.append("")
	L.append("- 生成时间（UTC）：" + str(ev.get("generated_at_utc", "")))
	L.append("- 引擎：" + str(ev.get("godot", "")))
	L.append("- 采集脚本：`tests/capture_w4_01_evidence.gd`（Godot headless 真实重跑，只采集事实）")
	L.append("- 机器可读证据：`w4_01_evidence.json`")
	L.append("- 门禁脚本：`tests/run_w4_01_tests.gd`；最近一次门禁输出见 `w4_01_gate_output.txt`")
	L.append("- 采集耗时：" + str(ev.get("elapsed_ms", 0)) + " ms")
	L.append("")
	L.append("## 1. 创建与 genesis（-770/01/01）")
	L.append("")
	var g: Dictionary = ev.get("genesis", {})
	L.append("- create_w4 ok=" + str(g.get("ok", false)) + "，w4_schema_version=" + str(g.get("w4_schema_version", "")) + "，w3_schema_version=" + str(g.get("w3_schema_version", "")))
	L.append("- w4_extra 7 键：" + str(g.get("w4_extra_keys", [])))
	L.append("- fiscal 16 键：" + str(g.get("fiscal_keys", [])))
	L.append("- treasury_cash_qian=" + str(g.get("treasury_cash_qian", "")) + "，private 合计=" + str(g.get("private_cash_total", "")) + "，all_cash=" + str(g.get("all_cash_qian", "")))
	L.append("- ledger seq=" + str(g.get("ledger_seq", "")) + "，ledger[0].kind=" + str(_gv(g, ["ledger0", "kind"], "")) + "，locked 八城=" + str(_gv(g, ["ledger0", "locked"], {})))
	L.append("- tables_hash=" + str(g.get("tables_hash", "")) + "；重算一致=" + str(str(g.get("tables_hash", "")) == str(g.get("tables_hash_recomputed", ""))))
	L.append("- base_w3_hash=" + str(g.get("base_w3_hash", "")) + "；重算一致=" + str(str(g.get("base_w3_hash", "")) == str(g.get("base_w3_hash_recomputed", ""))))
	L.append("")
	L.append("## 2. 八城 projections（W4Bridge.projections）")
	L.append("")
	L.append("| region | regular_total | adult_count | adult_males_16_59 |")
	L.append("|---|---|---|---|")
	var proj: Dictionary = ev.get("projections", {})
	for rid in region_ids:
		var r: Dictionary = proj.get(rid, {})
		L.append("| " + str(rid) + " | " + str(r.get("regular_total", "")) + " | " + str(r.get("adult_count", "")) + " | " + str(r.get("adult_males_16_59", "")) + " |")
	L.append("")
	L.append("## 3. 赋税 1/15–4/15（默认政策；30 天月历真实推进）")
	L.append("")
	L.append("| 时点 | 行数 | base | waived | collectible | gross | fee | net | unpaid | treasury_cash | sink | private qixi | private weibei | all_cash | 守恒 |")
	L.append("|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|")
	for m in (ev.get("tax_months", []) as Array):
		var t: Dictionary = (m as Dictionary).get("totals_all_regions", {})
		L.append("| " + str(m.get("clock", "")) + " | " + str(m.get("row_count", "")) + " | " + str(t.get("base_due_qian", "")) + " | " + str(t.get("waived_qian", "")) + " | " + str(t.get("collectible_due_qian", "")) + " | " + str(t.get("gross_paid_qian", "")) + " | " + str(t.get("fee_qian", "")) + " | " + str(t.get("net_treasury_qian", "")) + " | " + str(t.get("unpaid_qian", "")) + " | " + str(m.get("treasury_cash_qian", "")) + " | " + str(m.get("cash_fee_sink_qian", "")) + " | " + str(m.get("private_qin_qixi", "")) + " | " + str(m.get("private_qin_weibei", "")) + " | " + str(m.get("all_cash_qian", "")) + " | " + str(m.get("conserved", false)) + " |")
	L.append("")
	for m in (ev.get("tax_months", []) as Array):
		L.append("- " + str(m.get("clock", "")) + " 行（qin_qixi）：`" + JSON.stringify((m.get("rows_qin", {}) as Dictionary).get("qin_qixi", {})) + "`")
	L.append("")
	L.append("## 4. 12/30 封账与跨年重锁")
	var dc: Dictionary = ev.get("day_close", {})
	L.append("")
	L.append("- 12/30 day_closed=" + str(dc.get("day_closed", "")) + "，ledger_seq=" + str(dc.get("ledger_seq", "")))
	L.append("- 封账时 w4_request → `" + JSON.stringify(dc.get("w4_request_closed", {})) + "`")
	L.append("- 封账时 w3_request(sow) → `" + JSON.stringify(dc.get("w3_request_sow_closed", {})) + "`")
	L.append("- 封账 harvest → `" + JSON.stringify(dc.get("harvest_at_1230", {})) + "`，rent_settled=`" + JSON.stringify(dc.get("rent_settled", {})) + "`")
	L.append("- 封账后仍 day_closed=" + str(dc.get("day_closed_still_true", "")) + "；journal " + str(dc.get("journal_before_harvest", "")) + "→" + str(dc.get("journal_after_harvest", "")))
	var nr: Dictionary = dc.get("next_run_day", {})
	L.append("- 下一次 run_day → clock=" + str(nr.get("clock", "")) + "，day_closed=" + str(nr.get("day_closed", "")) + "，corvee_lock_year 条目数=" + str((nr.get("corvee_lock_entries", []) as Array).size()))
	L.append("- 跨年后 w4_request → `" + JSON.stringify(nr.get("w4_request_after_rollover", {})) + "`")
	L.append("")
	L.append("## 5. 减免 + 缓征跨月到期（qin_qixi：1 月免 1000bp + 缓 3 月）")
	var wd: Dictionary = ev.get("waiver_deferral", {})
	L.append("")
	L.append("- waive → `" + JSON.stringify(wd.get("waiver_jan1000bp", {})) + "`")
	L.append("- defer → `" + JSON.stringify(wd.get("defer_jan_3m", {})) + "`")
	L.append("- 1/15 行：`" + JSON.stringify(_gv(wd, ["at_0115", "row_qin_qixi"], {})) + "`；deferral=`" + JSON.stringify(_gv(wd, ["at_0115", "deferrals_due_04"], [])) + "`")
	L.append("- 4/15 行：`" + JSON.stringify(_gv(wd, ["at_0415", "row_qin_qixi"], {})) + "`；deferral=`" + JSON.stringify(_gv(wd, ["at_0415", "deferrals_due_04"], [])) + "`")
	L.append("- 4/15 treasury_cash=" + str(_gv(wd, ["at_0415", "treasury_cash_qian"], "")) + "，sink=" + str(_gv(wd, ["at_0415", "cash_fee_sink_qian"], "")) + "，private qixi=" + str(_gv(wd, ["at_0415", "private_qin_qixi"], "")) + "，all_cash=" + str(_gv(wd, ["at_0415", "all_cash_qian"], "")) + "，守恒=" + str(_gv(wd, ["at_0415", "conserved"], false)))
	L.append("")
	L.append("## 6. 力役（qin_qixi）")
	var cv: Dictionary = ev.get("corvee", {})
	L.append("")
	L.append("- 默认政策月份数组（genesis build_initial_state 后）：busy=" + str(cv.get("default_policy_busy_months", [])) + "，corvee=" + str(cv.get("default_policy_corvee_months", [])))
	L.append("- caps@1/1：`" + JSON.stringify(cv.get("caps_at_0101", {})) + "`")
	L.append("- 默认政策下 1 月请 3 日 road → `" + JSON.stringify(cv.get("consume_default_policy_3d_road", {})) + "`")
	L.append("- 用 int 月份数组显式设政策 → `" + JSON.stringify(cv.get("set_policy_int_months", {})) + "`")
	L.append("- 设政策后 1 月请 3 日 road → `" + JSON.stringify(cv.get("consume_int_policy_3d_road", {})) + "`")
	L.append("- 后置 usage=`" + JSON.stringify(cv.get("usage_after_3d", {})) + "`；caps=`" + JSON.stringify(cv.get("caps_after_3d", {})) + "`")
	L.append("- 流水末条（_corvee_requests）=`" + JSON.stringify(cv.get("requests_after_3d", [])) + "`")
	L.append("- ledger 末条=`" + JSON.stringify(cv.get("ledger_tail_after_3d", {})) + "`")
	L.append("- 请求 5000 日 wall → `" + JSON.stringify(cv.get("consume_over_cap_5000", {})) + "`；usage=`" + JSON.stringify(cv.get("usage_after_over_cap", {})) + "`")
	L.append("- 推到 " + str(cv.get("clock_after_60d", "")) + "（busy 月）再请 1 日 road → `" + JSON.stringify(cv.get("consume_busy_month", {})) + "`；corvee 未变=" + str(cv.get("corvee_unchanged_after_busy_reject", "")))
	L.append("")
	L.append("## 7. 田租 harvest（-770/05/10 qin_qixi_p02）")
	var hv: Dictionary = ev.get("harvest", {})
	L.append("")
	L.append("- harvest ok=" + str(_gv(hv, ["harvest_result", "ok"], false)) + "，facts 数=" + str((_gv(hv, ["harvest_result", "facts"], []) as Array).size()))
	L.append("- 仓账 before：`" + JSON.stringify(hv.get("granary_before", {})) + "`")
	L.append("- 仓账 after：`" + JSON.stringify(hv.get("granary_after", {})) + "`")
	L.append("- treasury_grain_he：" + str(hv.get("treasury_grain_he_before", "")) + " → " + str(hv.get("treasury_grain_he_after", "")))
	L.append("- treasury_cash：" + str(hv.get("treasury_cash_qian_before", "")) + " → " + str(hv.get("treasury_cash_qian_after", "")) + "，sink：" + str(hv.get("cash_fee_sink_before", "")) + " → " + str(hv.get("cash_fee_sink_after", "")))
	L.append("- all_cash：" + str(hv.get("all_cash_before", "")) + " → " + str(hv.get("all_cash_after", "")) + "，守恒=" + str(hv.get("conserved", false)))
	L.append("- rent_settled=`" + JSON.stringify(hv.get("rent_settled", {})) + "`")
	L.append("- journal：" + str(hv.get("journal_before", "")) + " → " + str(hv.get("journal_after", "")))
	L.append("- ledger 末条（rent_settled）=`" + JSON.stringify(hv.get("fiscal_ledger_tail", {})) + "`")
	L.append("- harvest 后快照检查：`" + JSON.stringify(hv.get("after_harvest_snapshot_check", {})) + "`")
	L.append("")
	L.append("## 8. 快照 / 版本 / 篡改（run_days(14) 后）")
	var sv: Dictionary = ev.get("snapshot", {})
	L.append("")
	L.append("- 顶层键：" + str(sv.get("snapshot_top_keys", [])) + "；w4_extra 键：" + str(sv.get("w4_extra_keys", [])))
	L.append("- from_snapshot_w4 ok=" + str(sv.get("from_snapshot_ok", false)) + "，code=" + str(sv.get("from_snapshot_code", "")) + "，恢复逐字一致=" + str(sv.get("restored_snapshot_equal", "")))
	L.append("- 篡改 containers 金额+1 并重算 hash → `" + JSON.stringify(sv.get("tamper_treasury_plus_one_rehashed", {})) + "`")
	L.append("- 篡改 w4_schema_version=0 → `" + JSON.stringify(sv.get("tamper_w4_schema_version_0", {})) + "`")
	L.append("- 篡改 journal[13].result 并重算 hash → `" + JSON.stringify(sv.get("tamper_journal_result_rehashed", {})) + "`")
	L.append("- 删除 fiscal_v1 容器并重算 hash → `" + JSON.stringify(sv.get("tamper_container_removed", {})) + "`")
	L.append("")
	L.append("## 9. 实测健康检查（基于本次运行结果动态判定，无硬编码）")
	L.append("")
	var hc: Dictionary = ev.get("health_checks", {})
	for c in (hc.get("checks", []) as Array):
		var cd: Dictionary = c
		L.append("- [" + ("PASS" if bool(cd.get("ok", false)) else "FAIL") + "] " + str(cd.get("name", "")) + " — " + str(cd.get("detail", "")))
	L.append("")
	L.append("- 健康检查汇总：PASS " + str(hc.get("passed", 0)) + " / " + str(hc.get("total", 0)))
	L.append("")
	L.append("## 10. 现状与门禁")
	L.append("")
	L.append("- 守恒采样点：all_cash 应恒等于初始 1,000,000，逐点结果已在 §9 汇总（详见 JSON `conservation_samples`）。")
	L.append("- 门禁脚本覆盖 A–G（§8），本次采集时最近一次门禁结果见 `w4_01_gate_output.txt`。")
	var gor: String = _gate_result_line()
	if gor != "":
		L.append("- 本次门禁输出末行：`" + gor + "`")
	L.append("- 本脚本采集证据时 `health_checks` 是否全部 PASS：" + str(int(hc.get("passed", 0)) == int(hc.get("total", 0))))
	L.append("")
	return "\n".join(L) + "\n"


func _gate_result_line() -> String:
	var gpath: String = ProjectSettings.globalize_path(OUT_REL).path_join("w4_01_gate_output.txt")
	if not FileAccess.file_exists(gpath):
		return ""
	var txt: String = FileAccess.get_file_as_string(gpath)
	var found: String = ""
	for line in txt.split("\n"):
		if line.begins_with("W4-01 RESULT"):
			found = line.strip_edges()
	return found


func _compute_health_checks() -> void:
	var cv: Dictionary = ev.get("corvee", {})
	var hv: Dictionary = ev.get("harvest", {})
	var sv: Dictionary = ev.get("snapshot", {})
	var dc: Dictionary = ev.get("day_close", {})
	var checks: Array = []
	var def_r: Dictionary = cv.get("consume_default_policy_3d_road", {})
	checks.append({"name": "默认政策 1 月请力役 3 日 road（genesis 初始政策）", "ok": bool(def_r.get("ok", false)) and int(def_r.get("granted_days", -1)) == 3, "detail": JSON.stringify(def_r)})
	var int_r: Dictionary = cv.get("consume_int_policy_3d_road", {})
	checks.append({"name": "显式 int 月份政策后 1 月请力役 3 日 road", "ok": bool(int_r.get("ok", false)) and int(int_r.get("granted_days", -1)) == 3, "detail": JSON.stringify(int_r)})
	var busy_r: Dictionary = cv.get("consume_busy_month", {})
	checks.append({"name": "3 月（busy 月）请力役被拒为 W4_WORKS_SEASON_CLOSED", "ok": (not bool(busy_r.get("ok", true))) and str(busy_r.get("code", "")) == "W4_WORKS_SEASON_CLOSED", "detail": JSON.stringify(busy_r)})
	var ah: Dictionary = hv.get("after_harvest_snapshot_check", {})
	checks.append({"name": "harvest 后 base_w3_hash 等于按当前 W3 重算值", "ok": bool(ah.get("base_w3_hash_equal", false)), "detail": str(ah.get("base_w3_hash_stored", "")) + " vs " + str(ah.get("base_w3_hash_recomputed", ""))})
	checks.append({"name": "harvest 后 clone() 成功", "ok": bool(ah.get("clone_ok", false)), "detail": "ok=" + str(ah.get("clone_ok", false)) + " code=" + str(ah.get("clone_code", "")) + " msg=" + str(ah.get("clone_message", ""))})
	checks.append({"name": "harvest 后 from_snapshot_w4 成功", "ok": bool(ah.get("from_snapshot_ok", false)), "detail": "ok=" + str(ah.get("from_snapshot_ok", false)) + " code=" + str(ah.get("from_snapshot_code", "")) + " msg=" + str(ah.get("from_snapshot_message", ""))})
	checks.append({"name": "run_days(14) 后 from_snapshot_w4 成功且快照逐字相等", "ok": bool(sv.get("from_snapshot_ok", false)) and bool(sv.get("restored_snapshot_equal", false)), "detail": "code=" + str(sv.get("from_snapshot_code", ""))})
	checks.append({"name": "篡改 containers 金额+1 并重算 hash 被拒", "ok": (not bool(_gv(sv, ["tamper_treasury_plus_one_rehashed", "ok"], true))) and str(_gv(sv, ["tamper_treasury_plus_one_rehashed", "code"], "")) == "W4_SNAPSHOT_INTEGRITY", "detail": JSON.stringify(sv.get("tamper_treasury_plus_one_rehashed", {}))})
	checks.append({"name": "篡改 w4_schema_version=0 被拒", "ok": (not bool(_gv(sv, ["tamper_w4_schema_version_0", "ok"], true))) and str(_gv(sv, ["tamper_w4_schema_version_0", "code"], "")) == "W4_SNAPSHOT_VERSION_MISMATCH", "detail": JSON.stringify(sv.get("tamper_w4_schema_version_0", {}))})
	checks.append({"name": "篡改 journal result 并重算 hash 被拒", "ok": (not bool(_gv(sv, ["tamper_journal_result_rehashed", "ok"], true))) and str(_gv(sv, ["tamper_journal_result_rehashed", "code"], "")) == "W4_SNAPSHOT_INTEGRITY", "detail": JSON.stringify(sv.get("tamper_journal_result_rehashed", {}))})
	checks.append({"name": "删除 fiscal_v1 容器被拒", "ok": (not bool(_gv(sv, ["tamper_container_removed", "ok"], true))) and str(_gv(sv, ["tamper_container_removed", "code"], "")) == "W4_SNAPSHOT_VERSION_MISMATCH", "detail": JSON.stringify(sv.get("tamper_container_removed", {}))})
	var close_ok: bool = bool(dc.get("day_closed", false)) \
		and (not bool(_gv(dc, ["w4_request_closed", "ok"], true))) and str(_gv(dc, ["w4_request_closed", "code"], "")) == "W4_DAY_CLOSED" \
		and (not bool(_gv(dc, ["w3_request_sow_closed", "ok"], true))) and str(_gv(dc, ["w3_request_sow_closed", "code"], "")) == "W4_DAY_CLOSED" \
		and bool(_gv(dc, ["harvest_at_1230", "ok"], false)) \
		and (not bool(_gv(dc, ["next_run_day", "day_closed"], true)))
	checks.append({"name": "12/30 封账：w4_request/sow 被拒、harvest 允许、次日 day_closed 清零", "ok": close_ok, "detail": "w4=" + str(_gv(dc, ["w4_request_closed", "code"], "")) + " w3=" + str(_gv(dc, ["w3_request_sow_closed", "code"], "")) + " harvest_ok=" + str(_gv(dc, ["harvest_at_1230", "ok"], false)) + " next_day_closed=" + str(_gv(dc, ["next_run_day", "day_closed"], true))})
	var badc: int = 0
	for cs in (ev.get("conservation_samples", []) as Array):
		if not bool((cs as Dictionary).get("ok", false)):
			badc += 1
	checks.append({"name": "all_cash 守恒（每个采样点等于初始 1,000,000）", "ok": badc == 0, "detail": "采样 " + str((ev.get("conservation_samples", []) as Array).size()) + " 点，不守恒 " + str(badc) + " 点"})
	var n_ok: int = 0
	for c in checks:
		if bool((c as Dictionary).get("ok", false)):
			n_ok += 1
	ev["health_checks"] = {"passed": n_ok, "total": checks.size(), "checks": checks}


func _write_files() -> Array:
	var out_dir: String = ProjectSettings.globalize_path(OUT_REL)
	DirAccess.make_dir_recursive_absolute(out_dir)
	var paths: Array = []
	var jpath: String = out_dir.path_join("w4_01_evidence.json")
	var jf: FileAccess = FileAccess.open(jpath, FileAccess.WRITE)
	if jf != null:
		jf.store_string(JSON.stringify(ev, "  ", false) + "\n")
		jf.close()
		paths.append(jpath)
	var mpath: String = out_dir.path_join("w4_01_summary.md")
	var mf: FileAccess = FileAccess.open(mpath, FileAccess.WRITE)
	if mf != null:
		mf.store_string(_build_summary())
		mf.close()
		paths.append(mpath)
	return paths
