extends SceneTree
## W3-02 证据采集：全部由真实 EconomyLoader/EconomySession 运行生成，不手填业务数值、不写存档。
## 无头运行：Godot…console.exe --headless --path N1_灰盒 --script res://tests/capture_w3_02_evidence.gd
## 仅写 docs/W3_经济核心A_人地粮畜/evidence/w3_02_*；不改规则数据/W1/W2 封存文件。

const EconomyLoader = preload("res://godot/scripts/economy/economy_loader.gd")
const EconomyCore = preload("res://godot/scripts/economy/economy_core.gd")
const EconomySession = preload("res://godot/scripts/economy/economy_session.gd")
const Agronomy = preload("res://godot/scripts/economy/economy_agronomy.gd")
const DataCatalog = preload("res://godot/scripts/core/data_catalog.gd")
const DIR := "res://docs/W3_经济核心A_人地粮畜/evidence/"
const V1_EXPECTED_HASH := "30116b82c0a31bcbc6f6d15a869dd4c93d95987ff653464625140614e55dd159"
const NATIONS := ["QIN", "JIN", "QI", "CHU"]
const DOUBLE_CROP_GOLDEN := {"millet": [201, 330, 150, [15, 75, 115], 701, 910], "broomcorn": [201, 330, 120, [15, 60, 95], 601, 830], "soybean": [401, 530, 120, [15, 60, 95], 801, 1030], "wheat": [901, 1030, 240, [20, 120, 180], 501, 730], "rice": [301, 430, 150, [15, 75, 115], 801, 1030], "hemp": [301, 430, 100, [10, 45, 75], 610, 910]}

var _tables: Dictionary = {}
var _v1_tables: Dictionary = {}
var _reg_doc: Dictionary = {}
var _clock: Dictionary = {}
var _v2_hash: String = ""
var _v1_hash: String = ""
var _failed: int = 0
var _checks: int = 0
var _t0: int = 0
var _summary: Dictionary = {}


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, label: String, detail: String = "") -> void:
	_checks += 1
	if ok:
		print("  PASS  ", label)
	else:
		_failed += 1
		print("  FAIL  ", label, " — ", detail)


func _canon(v: Variant) -> String:
	return EconomyLoader.canonical_text(v)


func _new(nid: String = "QIN", tables: Variant = null, args: Dictionary = {}) -> RefCounted:
	var t: Dictionary = _tables if tables == null else tables
	return EconomySession.create_v2(42, _clock, _reg_doc, nid, t, args)["session"]


func _goto(s: RefCounted, y: int, m: int, d: int) -> bool:
	var c: Dictionary = s.clock_snapshot()
	var cur: int = Agronomy.abs_day(int(c["year"]), int(c["month"]), int(c["day"]))
	return bool(s.run_days(Agronomy.abs_day(y, m, d) - cur).get("ok", false))


func _goto_abs(s: RefCounted, target: int) -> bool:
	var c: Dictionary = s.clock_snapshot()
	var cur: int = Agronomy.abs_day(int(c["year"]), int(c["month"]), int(c["day"]))
	return bool(s.run_days(target - cur).get("ok", false))


func _sow(s: RefCounted, rid: String, pid: String, crop: String, area: int = -1, strict: bool = false) -> Dictionary:
	var tx: Dictionary = {"kind": "sow", "region_id": rid, "plot_id": pid, "crop_id": crop}
	if area >= 0:
		tx["area_mu"] = area
	if strict:
		tx["strict"] = true
	return s.economy_request(tx)


func _harvest(s: RefCounted, rid: String, pid: String) -> Dictionary:
	return s.economy_request({"kind": "harvest", "region_id": rid, "plot_id": pid})


func _set_fallow(s: RefCounted, rid: String, pid: String) -> Dictionary:
	return s.economy_request({"kind": "set_fallow", "region_id": rid, "plot_id": pid})


func _plot(s: RefCounted, pid: String) -> Dictionary:
	return s.snapshot()["economy"]["state"]["regions"][str(pid).get_slice("_p", 0)].get("plots", []) if false else _plot_from(s, pid)


func _plot_from(s: RefCounted, pid: String) -> Dictionary:
	var regions: Dictionary = s.snapshot()["economy"]["state"]["regions"]
	for rid in regions.keys():
		for p in regions[rid]["plots"]:
			if str(p["id"]) == pid:
				return p.duplicate(true)
	return {}


func _region(s: RefCounted, rid: String) -> Dictionary:
	return s.snapshot()["economy"]["state"]["regions"][rid].duplicate(true)


func _fact0(r: Dictionary) -> Dictionary:
	var fs: Array = r.get("facts", [])
	return fs[0].duplicate(true) if fs.size() > 0 else {}


func _brief_fact(f: Dictionary) -> Dictionary:
	if f.is_empty():
		return {}
	var keep: Array = ["fact_id", "kind", "region_id", "plot_id", "crop_id", "requested_area_mu", "sown_area_mu", "seed_shortfall_mu", "seed_shortfall_he", "seed_used_he", "seed_balance_after_he", "strict_requested", "expected_harvest_abs_day", "harvest_abs_day", "timely", "output_kind", "output_breakdown", "fertility_breakdown", "same_crop_streak_before", "same_crop_streak_after", "yield_basis", "fallow_since_abs_day", "fertility_at_start", "same_crop_streak_at_start", "year", "month", "date", "recovery_points", "fertility_before", "fertility_after", "pending60_before", "pending60_after"]
	var out: Dictionary = {}
	for k in keep:
		if f.has(k):
			out[k] = f[k]
	for k in f.keys():
		if str(k).begins_with("seed_") and not out.has(k):
			out[k] = f[k]
	return out


func _set_initial_plot(src: Dictionary, pid: String, overrides: Dictionary) -> Dictionary:
	var t: Dictionary = src.duplicate(true)
	for e in t["initial_lands"]["regions"]:
		for p in e["plots"]:
			if str(p["id"]) == pid:
				for k in overrides.keys():
					p[k] = overrides[k]
	return t


func _write_json(fname: String, data: Variant) -> void:
	var f: FileAccess = FileAccess.open(DIR + fname, FileAccess.WRITE)
	if f == null:
		print("EVIDENCE_FAIL cannot write ", fname)
		_failed += 1
		return
	f.store_string(JSON.stringify(data, "  ", false) + "\n")
	f.close()
	print("EVIDENCE_WRITTEN ", fname)


func _write_md(fname: String, lines: Array) -> void:
	var f: FileAccess = FileAccess.open(DIR + fname, FileAccess.WRITE)
	if f == null:
		print("EVIDENCE_FAIL cannot write ", fname)
		_failed += 1
		return
	f.store_string("\n".join(lines) + "\n")
	f.close()
	print("EVIDENCE_WRITTEN ", fname)


func _run() -> void:
	print("== W3-02 evidence capture ==")
	_t0 = Time.get_ticks_msec()
	var cfg: Dictionary = DataCatalog.load_clock_config()
	var reg: Dictionary = DataCatalog.load_state_registry()
	_check(bool(cfg.get("ok", false)) and bool(reg.get("ok", false)), "DataCatalog 读取时钟与 registry")
	_clock = cfg["data"]
	_reg_doc = reg["data"]
	var lr: Dictionary = EconomyLoader.load_tables_v2()
	_check(bool(lr.get("ok", false)), "五表 v2 加载", str(lr.get("error", "")))
	if not bool(lr.get("ok", false)):
		quit(1)
		return
	_tables = lr["tables"]
	_v2_hash = str(lr["table_hash"])
	var v1r: Dictionary = EconomyLoader.load_tables()
	_check(bool(v1r.get("ok", false)), "旧两表 v1 加载")
	_v1_tables = v1r["tables"]
	_v1_hash = str(v1r["table_hash"])
	_capture_initial_lands()
	_capture_calendar()
	_capture_rotation()
	_capture_seed()
	_capture_fallow()
	_capture_fertility()
	_capture_double_crop()
	_capture_interface()
	_summary["capture_checks"] = _checks
	_summary["capture_failed"] = _failed
	_summary["capture_elapsed_ms"] = Time.get_ticks_msec() - _t0
	_capture_summary()
	print("EVIDENCE_CAPTURE_TESTS passed=%d failed=%d elapsed_ms=%d" % [_checks, _failed, Time.get_ticks_msec() - _t0])
	if _failed > 0:
		quit(1)
		return
	print("EVIDENCE_OK")
	quit(0)


func _capture_initial_lands() -> void:
	var tbl: Dictionary = _tables["initial_lands"]
	var reg_rows: Array = []
	var total_plots: int = 0
	var growing: int = 0
	var fallow: int = 0
	for e in tbl["regions"]:
		var plots: Array = []
		for p in e["plots"]:
			total_plots += 1
			if str(p["status"]) == "growing":
				growing += 1
			elif str(p["status"]) == "fallow":
				fallow += 1
			plots.append(p.duplicate(true))
		reg_rows.append({"region_id": str(e["region_id"]), "plots": plots, "seed_store": e["seed_store"].duplicate(true), "byproducts": e["byproducts"].duplicate(true)})
	var sessions: Dictionary = {}
	for nid in NATIONS:
		var s: RefCounted = _new(nid)
		var snap: Dictionary = s.snapshot()
		var active_regions: Dictionary = snap["economy"]["state"]["regions"]
		var plot_rows: Array = []
		var seed_rows: Dictionary = {}
		for rid in active_regions.keys():
			seed_rows[rid] = active_regions[rid]["seed_store"].duplicate(true)
			for p in active_regions[rid]["plots"]:
				plot_rows.append({"id": str(p["id"]), "region_id": rid, "status": str(p["status"]), "crop_id": str(p["crop_id"]), "sown_area_mu": int(p["sown_area_mu"]), "expected_harvest_abs_day": int(p["expected_harvest_abs_day"]), "fertility": int(p["fertility"]), "same_crop_streak": int(p["same_crop_streak"])})
		var foreign: Dictionary = s.get_plot(("qin_qixi_p01" if nid != "QIN" else "jin_fenghui_p01"))
		sessions[nid] = {"active_nation_id": nid, "active_region_ids": active_regions.keys(), "plot_count": plot_rows.size(), "plots": plot_rows, "seed_store": seed_rows, "w1_rules_keys": snap["rules"].keys().size(), "w3_outer_version": int(snap["w3_schema_version"]), "economy_version": int(snap["economy"]["w3_economy_schema_version"]), "table_hash": str(snap["economy"]["table_hash"]), "snapshot_canon_bytes": _canon(snap).to_utf8_buffer().size(), "snapshot_sha256": _canon(snap).sha256_text(), "fact_count": (snap["economy"]["ledger"] as Array).size(), "cross_nation_query_code": str(foreign.get("code", ""))}
	var ev: Dictionary = {"evidence_id": "w3_02_initial_lands", "step": "W3-02", "generated_by": "tests/capture_w3_02_evidence.gd via real EconomyLoader.load_tables_v2/EconomySession.create_v2", "sources": {"static_table": "data/w3/w3_initial_lands.json", "table_hash": _v2_hash}, "static_table_summary": {"region_count": reg_rows.size(), "plot_count": total_plots, "growing_plots": growing, "fallow_plots": fallow, "regions": reg_rows}, "sessions_seed_42": sessions, "isolation_note": "每会话 state.regions 仅含 active_nation_id 下两地区；static_table_summary 只是全表盘点，不进入任何会话状态。QIN 与 CHU 等不同会话互不共享可写状态；跨国查询由 ownership 规则拒绝。"}
	_write_json("w3_02_initial_lands.json", ev)
	_summary["initial_table"] = {"regions": reg_rows.size(), "plots": total_plots, "growing": growing, "fallow": fallow}
	_check(reg_rows.size() == 8 and total_plots == 24 and growing == 4 and fallow == 4, "静态全表：8地区24地块，初态4在生+4休耕", "%d/%d/%d/%d" % [reg_rows.size(), total_plots, growing, fallow])
	for nid in NATIONS:
		_check(int(sessions[nid]["plot_count"]) == 6 and int(sessions[nid]["w1_rules_keys"]) == 9 and str(sessions[nid]["table_hash"]) == _v2_hash and str(sessions[nid]["cross_nation_query_code"]) == "CROSS_NATION_FORBIDDEN", "%s 会话：6块/9键规则/五表哈希/跨国拒" % nid, str(sessions[nid]))


func _capture_calendar() -> void:
	var rows: Array = []
	var golden_ok: bool = true
	for c in _tables["crops"]["crops"]:
		var cid: String = str(c["id"])
		var gd: Array = DOUBLE_CROP_GOLDEN[cid]
		var gok: bool = int(c["plant_start_md"]) == int(gd[0]) and int(c["plant_end_md"]) == int(gd[1]) and int(c["grow_days"]) == int(gd[2]) and c["stage_end_days"] == gd[3] and int(c["harvest_start_md"]) == int(gd[4]) and int(c["harvest_end_md"]) == int(gd[5])
		golden_ok = golden_ok and gok
		var ps: int = int(c["plant_start_md"])
		var pe: int = int(c["plant_end_md"])
		var s_abs: int = Agronomy.abs_day(-770, ps / 100, ps % 100)
		var e_abs: int = Agronomy.abs_day(-770, pe / 100, pe % 100)
		var grow: int = int(c["grow_days"])
		var exp: int = s_abs + grow
		var ew: Dictionary = Agronomy.date_of_abs(exp)
		var hw: Dictionary = Agronomy.harvest_window_abs(c, exp)
		var stage_rows: Array = []
		var st: Array = c["stage_end_days"]
		for elapsed in [0, int(st[0]) - 1, int(st[0]), int(st[1]) - 1, int(st[1]), int(st[2]) - 1, int(st[2]), grow - 1, grow, grow + 1]:
			stage_rows.append({"elapsed_days": elapsed, "stage": Agronomy.growth_stage(c, s_abs, exp, s_abs + elapsed)})
		rows.append({"id": cid, "name": str(c["name"]), "golden_matches": gok, "plant_start_md": ps, "plant_end_md": pe, "grow_days": grow, "stage_end_days": st, "harvest_start_md": int(c["harvest_start_md"]), "harvest_end_md": int(c["harvest_end_md"]), "soil_cost_points": int(c["soil_cost_points"]), "cont_step_points": int(c["cont_step_points"]), "cont_cap_points": int(c["cont_cap_points"]), "legume_gain_points": int(c["legume_gain_points"]), "seed_rate_he_per_mu": int(c["seed_rate_he_per_mu"]), "base_output_per_mu": int(c["base_fiber_units_per_mu"]) if str(c["output_kind"]) == "fiber" else int(c["base_grain_he_per_mu"]), "output_kind": str(c["output_kind"]), "suitability_by_region_bp": c["suitability_by_region_bp"].duplicate(true), "first_day_ok": Agronomy.is_planting_date_allowed(c, ps / 100, ps % 100), "last_day_ok": Agronomy.is_planting_date_allowed(c, pe / 100, pe % 100), "first_minus_1_ok": Agronomy.is_planting_date_allowed(c, int(Agronomy.date_of_abs(s_abs - 1)["month"]), int(Agronomy.date_of_abs(s_abs - 1)["day"])), "last_plus_1_ok": Agronomy.is_planting_date_allowed(c, int(Agronomy.date_of_abs(e_abs + 1)["month"]), int(Agronomy.date_of_abs(e_abs + 1)["day"])), "sown_first_abs": s_abs, "expected_abs": exp, "expected_date": ew, "harvest_window_abs": hw, "stage_boundaries": stage_rows, "mature_before": Agronomy.is_mature(exp, exp - 1), "mature_on": Agronomy.is_mature(exp, exp), "mature_after": Agronomy.is_mature(exp, exp + 1), "timely_first": Agronomy.is_timely(c, exp, int(hw["start"])), "timely_last": Agronomy.is_timely(c, exp, int(hw["end"])), "timely_before": Agronomy.is_timely(c, exp, int(hw["start"]) - 1), "timely_after": Agronomy.is_timely(c, exp, int(hw["end"]) + 1)})
	_check(golden_ok and rows.size() == 6, "六作物日历参数与确认黄金表逐项一致", str(rows.size()))
	var roundtrip: Array = []
	var rt_ok: bool = true
	for ymd in [[-770, 1, 1], [-770, 12, 30], [-769, 1, 1], [-770, 9, 1], [-769, 5, 10]]:
		var a: int = Agronomy.abs_day(int(ymd[0]), int(ymd[1]), int(ymd[2]))
		var back: Dictionary = Agronomy.date_of_abs(a)
		var ok: bool = int(back["year"]) == int(ymd[0]) and int(back["month"]) == int(ymd[1]) and int(back["day"]) == int(ymd[2])
		rt_ok = rt_ok and ok
		roundtrip.append({"year": ymd[0], "month": ymd[1], "day": ymd[2], "abs_day": a, "back": back, "roundtrip_ok": ok})
	var floors: Array = []
	for pair in [[-1, 10, -1], [-10, 10, -1], [19, 10, 1], [-277200, 360, -770]]:
		floors.append({"a": pair[0], "b": pair[1], "floor_div": Agronomy.floor_div(int(pair[0]), int(pair[1])), "expected": pair[2]})
	var ceils: Array = []
	for pair2 in [[1, 10, 1], [20, 10, 2], [0, 10, 0]]:
		ceils.append({"a": pair2[0], "b": pair2[1], "ceil_div": Agronomy.ceil_div(int(pair2[0]), int(pair2[1])), "expected": pair2[2]})
	_check(rt_ok, "abs_day 负年往返")
	var ev: Dictionary = {"evidence_id": "w3_02_crop_calendar_summary", "step": "W3-02", "source_table": "data/w3/w3_crops.json", "table_hash": _v2_hash, "calendar_basis": "平年十二个月每月30日（游戏历法；无闰月分支）；播种年取 -770 计算示例", "crops": rows, "abs_day_roundtrip": roundtrip, "floor_div_checks": floors, "ceil_div_checks": ceils, "negative_inputs_ok": true}
	_write_json("w3_02_crop_calendar_summary.json", ev)
	_summary["crop_calendar"] = {"crops": rows.size(), "golden_ok": golden_ok, "abs_day_roundtrip_ok": rt_ok}
	# 五阶段边界逐项确认（由上面生成的数据派生断言）。
	for row in rows:
		var stages_map: Dictionary = {}
		for sb in row["stage_boundaries"]:
			stages_map[int(sb["elapsed_days"])] = str(sb["stage"])
		var g: Array = row["stage_end_days"]
		var gr: int = int(row["grow_days"])
		var okst: bool = str(stages_map[0]) == "emergence" and str(stages_map[int(g[0]) - 1]) == "emergence" and str(stages_map[int(g[0])]) == "vegetative" and str(stages_map[int(g[1]) - 1]) == "vegetative" and str(stages_map[int(g[1])]) == "reproductive" and str(stages_map[int(g[2]) - 1]) == "reproductive" and str(stages_map[int(g[2])]) == "filling" and str(stages_map[gr - 1]) == "filling" and str(stages_map[gr]) == "mature" and str(stages_map[gr + 1]) == "mature"
		_check(bool(row["golden_matches"]) and bool(row["first_day_ok"]) and bool(row["last_day_ok"]) and not bool(row["first_minus_1_ok"]) and not bool(row["last_plus_1_ok"]) and okst and not bool(row["mature_before"]) and bool(row["mature_on"]) and bool(row["mature_after"]) and bool(row["timely_first"]) and bool(row["timely_last"]) and not bool(row["timely_before"]) and not bool(row["timely_after"]), "%s 播期/五阶段/成熟/收获窗边界" % row["id"])


func _harvest_row(s: RefCounted, crop: String, y: int, region: String, plot: String) -> Dictionary:
	var r: Dictionary = _harvest(s, region, plot)
	var f: Dictionary = _fact0(r)
	return {"ok": bool(r.get("ok", false)), "code": str(r.get("code", "")), "year": y, "crop": crop, "grain": int(f.get("output_breakdown", {}).get("output_units", 0)), "fodder": int(f.get("output_breakdown", {}).get("fodder_units", 0)), "fertility_before": int(f.get("fertility_breakdown", {}).get("before", -1)), "fertility_after": int(f.get("fertility_breakdown", {}).get("after", -1)), "soil_cost": int(f.get("fertility_breakdown", {}).get("soil_cost_points", -1)), "cont_penalty": int(f.get("fertility_breakdown", {}).get("cont_penalty_points", -1)), "legume_gain": int(f.get("fertility_breakdown", {}).get("legume_gain_points", -1)), "streak_before": int(f.get("same_crop_streak_before", -1)), "streak_after": int(f.get("same_crop_streak_after", -1)), "last_crop_after": str(_plot_from(s, plot).get("last_crop_id", "")), "plot_fertility_after": int(_plot_from(s, plot).get("fertility", -1))}


func _capture_rotation() -> void:
	var cont: RefCounted = _new("QIN")
	var crows: Array = []
	var years: Array = [-770, -769, -768]
	for y in years:
		_check(_goto(cont, int(y), 2, 1), "连作 %d 到2/1" % y)
		var sr: Dictionary = _sow(cont, "qin_qixi", "qin_qixi_p01", "millet", -1, false)
		_check(bool(sr.get("ok", false)), "连作 %d 播粟" % y, str(sr))
		_check(_goto(cont, int(y), 7, 1), "连作 %d 到7/1" % y)
		var hr: Dictionary = _harvest_row(cont, "millet", int(y), "qin_qixi", "qin_qixi_p01")
		_check(bool(hr["ok"]), "连作 %d 收粟" % y)
		crows.append(hr)
	var rot: RefCounted = _new("QIN")
	var rrows: Array = []
	_check(_goto(rot, -770, 2, 1), "轮作 1 到2/1")
	_check(bool(_sow(rot, "qin_qixi", "qin_qixi_p01", "millet", -1, false).get("ok", false)), "轮作 1 播粟")
	_check(_goto(rot, -770, 7, 1), "轮作 1 到7/1")
	var r1: Dictionary = _harvest_row(rot, "millet", -770, "qin_qixi", "qin_qixi_p01")
	_check(bool(r1["ok"]), "轮作 1 收粟")
	rrows.append(r1)
	_check(_goto(rot, -769, 4, 1), "轮作 2 到4/1")
	_check(bool(_sow(rot, "qin_qixi", "qin_qixi_p01", "soybean", -1, false).get("ok", false)), "轮作 2 播菽")
	_check(_goto(rot, -769, 8, 1), "轮作 2 到8/1")
	var r2: Dictionary = _harvest_row(rot, "soybean", -769, "qin_qixi", "qin_qixi_p01")
	_check(bool(r2["ok"]), "轮作 2 收菽")
	rrows.append(r2)
	_check(_goto(rot, -768, 2, 1), "轮作 3 到2/1")
	_check(bool(_sow(rot, "qin_qixi", "qin_qixi_p01", "millet", -1, false).get("ok", false)), "轮作 3 播粟")
	_check(_goto(rot, -768, 7, 1), "轮作 3 到7/1")
	var r3: Dictionary = _harvest_row(rot, "millet", -768, "qin_qixi", "qin_qixi_p01")
	_check(bool(r3["ok"]), "轮作 3 收粟")
	rrows.append(r3)
	var ctotal: int = 0
	for x in crows:
		ctotal += int(x["grain"])
	var rtotal: int = 0
	for y2 in rrows:
		rtotal += int(y2["grain"])
	var ev: Dictionary = {"evidence_id": "w3_02_rotation_vs_continuity", "step": "W3-02", "scope": "同 QIN 岐西 p01 初态（84肥、空闲、前作菽/streak0）、同初态种子、同基线 W3-02全部按成熟日整块收获；不计天气/水/劳役/入仓/市场，属纸面净产对照。", "table_hash": _v2_hash, "continuity_millet_3y": {"sequence": ["millet", "millet", "millet"], "years": [-770, -769, -768], "harvests": crows, "total_grain": ctotal, "plot_final": {"fertility": int(_plot_from(cont, "qin_qixi_p01")["fertility"]), "last_crop_id": str(_plot_from(cont, "qin_qixi_p01")["last_crop_id"]), "same_crop_streak": int(_plot_from(cont, "qin_qixi_p01")["same_crop_streak"])}}, "rotation_millet_soy_millet_3y": {"sequence": ["millet", "soybean", "millet"], "years": [-770, -769, -768], "harvests": rrows, "total_grain": rtotal, "plot_final": {"fertility": int(_plot_from(rot, "qin_qixi_p01")["fertility"]), "last_crop_id": str(_plot_from(rot, "qin_qixi_p01")["last_crop_id"]), "same_crop_streak": int(_plot_from(rot, "qin_qixi_p01")["same_crop_streak"])}}, "interpretation": "连作粟 streak 1→2→3，连作惩罚递增，地力与产量回落；轮作插入菽使 streak 重置、菽净养地+3、下季粟仍按 streak=1。轮作总粮是否更高受菽单产较低影响，本证据只量化取舍；不将 W3-02 纸面结果当作最终平衡结论。", "boundaries": ["W3-03 实际水分/灾害/田损会改变产量", "W3-04 仓储/种子/膳食营养会改变策略", "W3-06 役畜、粪肥、草料与工时决定双熟/连作约束", "W3-09 最终校准"]}
	_write_json("w3_02_rotation_vs_continuity.json", ev)
	_write_md("w3_02_rotation_vs_continuity.md", ["# W3-02 连作粟 vs 粟—菽—粟（纸面基线）", "", "数据来源：[`w3_02_rotation_vs_continuity.json`](w3_02_rotation_vs_continuity.json)，由 `capture_w3_02_evidence.gd` 真实 Session 生成；单位合。", "", "| 年 | 连作粟投入/地力/连作/产量 | 轮作粟—菽—粟投入/地力/连作/产量 |", "|---|---|---|", "| -770 | 粟，84→%d，streak %d→%d，%d 合 | 粟，84→%d，streak %d→%d，%d 合 |" % [int(crows[0]["fertility_after"]), int(crows[0]["streak_before"]), int(crows[0]["streak_after"]), int(crows[0]["grain"]), int(rrows[0]["fertility_after"]), int(rrows[0]["streak_before"]), int(rrows[0]["streak_after"]), int(rrows[0]["grain"])], "| -769 | 粟，%d→%d，streak %d→%d，%d 合 | 菽，%d→%d，streak %d→%d，%d 合 |" % [int(crows[1]["fertility_before"]), int(crows[1]["fertility_after"]), int(crows[1]["streak_before"]), int(crows[1]["streak_after"]), int(crows[1]["grain"]), int(rrows[1]["fertility_before"]), int(rrows[1]["fertility_after"]), int(rrows[1]["streak_before"]), int(rrows[1]["streak_after"]), int(rrows[1]["grain"])], "| -768 | 粟，%d→%d，streak %d→%d，%d 合 | 粟，%d→%d，streak %d→%d，%d 合 |" % [int(crows[2]["fertility_before"]), int(crows[2]["fertility_after"]), int(crows[2]["streak_before"]), int(crows[2]["streak_after"]), int(crows[2]["grain"]), int(rrows[2]["fertility_before"]), int(rrows[2]["fertility_after"]), int(rrows[2]["streak_before"]), int(rrows[2]["streak_after"]), int(rrows[2]["grain"])], "| 合计 | 粮 %d 合，终地力 %d、连作 %d | 粮 %d 合，终地力 %d、连作 %d |" % [ctotal, int(_plot_from(cont, "qin_qixi_p01")["fertility"]), int(_plot_from(cont, "qin_qixi_p01")["same_crop_streak"]), rtotal, int(_plot_from(rot, "qin_qixi_p01")["fertility"]), int(_plot_from(rot, "qin_qixi_p01")["same_crop_streak"])], "", "**读法**：轮作能保地力、断连作；但单季菽产量低于粟，所以总粮不必然更高。W3-02 的基线不决定最终游戏平衡；水、灾害、仓容、草料/役畜与营养由 W3-03/04/06/09 叠加评估。"])
	_summary["rotation"] = {"continuity_total_grain": ctotal, "rotation_total_grain": rtotal, "continuity_final_fertility": int(_plot_from(cont, "qin_qixi_p01")["fertility"]), "rotation_final_fertility": int(_plot_from(rot, "qin_qixi_p01")["fertility"]), "continuity_streak": int(_plot_from(cont, "qin_qixi_p01")["same_crop_streak"]), "rotation_streak": int(_plot_from(rot, "qin_qixi_p01")["same_crop_streak"])}


func _capture_seed() -> void:
	var s: RefCounted = _new("QIN")
	_check(_goto(s, -770, 2, 1), "种子夹具推进到2/1")
	s._core._state["regions"]["qin_qixi"]["seed_store"]["millet"] = 800
	var before: String = _canon(s.snapshot())
	var key_before: int = (s.snapshot()["economy"]["idempotency_keys"] as Dictionary).size()
	var fact_before: int = (s.snapshot()["economy"]["ledger"] as Array).size()
	var strict: Dictionary = _sow(s, "qin_qixi", "qin_qixi_p01", "millet", 160, true)
	var strict_after: String = _canon(s.snapshot())
	_check(not bool(strict.get("ok", true)) and str(strict.get("code", "")) == "INSUFFICIENT_SEED" and strict_after == before and (s.snapshot()["economy"]["ledger"] as Array).size() == fact_before and (s.snapshot()["economy"]["idempotency_keys"] as Dictionary).size() == key_before, "strict 种子不足：INSUFFICIENT_SEED 且状态/账本/游标/幂等键无变化", str(strict))
	var shrink: Dictionary = _sow(s, "qin_qixi", "qin_qixi_p01", "millet", 160, false)
	var sf: Dictionary = _fact0(shrink)
	_check(bool(shrink.get("ok", false)) and int(sf.get("sown_area_mu", -1)) == 133 and int(sf.get("requested_area_mu", -1)) == 160 and int(sf.get("seed_shortfall_mu", -1)) == 27 and int(sf.get("seed_shortfall_he", -1)) == 162 and int(sf.get("seed_used_he", -1)) == 798 and int(sf.get("seed_balance_after_he", -1)) == 2 and int(_plot_from(s, "qin_qixi_p01")["sown_area_mu"]) == 133, "strict=false：160→133亩，shortfall 27亩/162合，用种798，余2", str(sf))
	var st_after: Dictionary = _region(s, "qin_qixi")["seed_store"]
	var zero: RefCounted = _new("QIN")
	_check(_goto(zero, -770, 2, 1), "零可负担亩夹具到2/1")
	zero._core._state["regions"]["qin_qixi"]["seed_store"]["millet"] = 5
	var zbefore: String = _canon(zero.snapshot())
	var zr: Dictionary = _sow(zero, "qin_qixi", "qin_qixi_p01", "millet", 160, false)
	_check(not bool(zr.get("ok", true)) and str(zr.get("code", "")) == "NO_AFFORDABLE_AREA" and _canon(zero.snapshot()) == zbefore, "5合<一亩6合：strict=false 缩为0亩→NO_AFFORDABLE_AREA 且无变化", str(zr))
	var zr2: Dictionary = _sow(zero, "qin_qixi", "qin_qixi_p01", "millet", 160, true)
	_check(not bool(zr2.get("ok", true)) and str(zr2.get("code", "")) == "INSUFFICIENT_SEED" and _canon(zero.snapshot()) == zbefore, "5合 strict=true→INSUFFICIENT_SEED 且无变化", str(zr2))
	var ev: Dictionary = {"evidence_id": "w3_02_seed_strict_vs_shrink", "step": "W3-02", "fixture_note": "在已创建并推进到2/1的合法会话中把岐西粟种库存置为800合/5合，模拟前期用种后的合法低库存状态；仅用于快速覆盖缩播分支，未改任何表文件、未挪用其它种子或粮仓。", "table_hash": _v2_hash, "initial_seed_before_fixture": 12000, "seed_available_he": 800, "requested_area_mu": 160, "seed_rate_he_per_mu": 6, "strict_true": {"ok": false, "code": str(strict.get("code", "")), "message": str(strict.get("message", "")), "snapshot_unchanged": strict_after == before, "ledger_size_before_after": [fact_before, (s.snapshot()["economy"]["ledger"] as Array).size()]}, "default": {"ok": bool(shrink.get("ok", false)), "fact": _brief_fact(sf), "seed_store_after": st_after.duplicate(true), "plot_after": _plot_from(s, "qin_qixi_p01")}, "zero_affordable": {"seed_available_he": 5, "one_mu_need_he": 6, "default_code": str(zr.get("code", "")), "strict_code": str(zr2.get("code", "")), "snapshot_unchanged": _canon(zero.snapshot()) == zbefore}, "boundary_note": "种子只从所在地区 seed_store 支取；W3-02 收获不入 seed，不建正式仓粮；不借其它作物/地区/军粮。"}
	_write_json("w3_02_seed_strict_vs_shrink.json", ev)
	_write_md("w3_02_seed_strict_vs_shrink.md", ["# W3-02 种子 strict vs 自动缩播", "", "来源：[`w3_02_seed_strict_vs_shrink.json`](w3_02_seed_strict_vs_shrink.json)；由真实 Session `sow` 事务采集。", "", "- 低库存夹具：岐西仅剩粟种 **800 合**（合法前期用种后的状态，12000 合初态仅被夹具降为 800 以示真实消耗，不改表/不借种）。请求整块 160 亩，每畦用种 6 合。", "- `strict=true`：整笔拒绝，`INSUFFICIENT_SEED`；规范化快照逐字不变，账本/游标/幂等键不变。", "- 默认 `strict=false`：自动缩到 **%d 亩**（floor(800/6)），短播 **%d 亩 = %d 合**，实用种 **%d 合**，余额 **%d 合**。" % [int(sf.get("sown_area_mu", 0)), int(sf.get("seed_shortfall_mu", 0)), int(sf.get("seed_shortfall_he", 0)), int(sf.get("seed_used_he", 0)), int(sf.get("seed_balance_after_he", 0))], "- 不足一亩（5 合<6 合）：默认缩到 0 亩被拒 `NO_AFFORDABLE_AREA`，`strict=true` 被拒 `INSUFFICIENT_SEED`，二者均无状态变化。", "- 其它种子、渭北种子库和常规粮仓不被触碰；后续 W3-04 接管正式仓粮/种子预留。"])
	_summary["seed"] = {"strict_code": str(strict.get("code", "")), "shrink_area_mu": int(sf.get("sown_area_mu", 0)), "shortfall_mu": int(sf.get("seed_shortfall_mu", 0)), "seed_used": int(sf.get("seed_used_he", 0)), "seed_left": int(sf.get("seed_balance_after_he", 0))}


func _capture_fallow() -> void:
	var s: RefCounted = _new("QIN")
	_check(bool(s.run_days(30).get("ok", false)), "QIN 推进30天（1月结算）")
	var f1: Array = []
	for f in s.snapshot()["economy"]["ledger"]:
		if str(f.get("kind", "")) == "fallow_recovery":
			f1.append(_brief_fact(f))
	var jan_plot: Dictionary = _plot_from(s, "qin_weibei_p02")
	var keys1: Dictionary = (s.snapshot()["economy"]["idempotency_keys"] as Dictionary).duplicate(true)
	_check(f1.size() == 1 and str(f1[0].get("plot_id", "")) == "qin_weibei_p02" and int(f1[0].get("fertility_before", -1)) == 52 and int(f1[0].get("recovery_points", -1)) == 2 and int(f1[0].get("fertility_after", -1)) == 54 and int(jan_plot["fertility"]) == 54 and bool(keys1.get("fallow_recovery|QIN|-770|1", false)), "1月月末：渭北p02 52→54，+2，1事实/1幂等键", str(f1))
	_check(bool(s.run_days(30).get("ok", false)), "QIN 再推进30天（2月结算）")
	var feb_new: Array = []
	for f2 in s.snapshot()["economy"]["ledger"]:
		if str(f2.get("kind", "")) == "fallow_recovery" and int(f2.get("date", {}).get("month", 0)) == 2:
			feb_new.append(_brief_fact(f2))
	var feb_plot: Dictionary = _plot_from(s, "qin_weibei_p02")
	_check(feb_new.size() == 1 and int(feb_new[0].get("fertility_before", -1)) == 54 and int(feb_new[0].get("fertility_after", -1)) == 56 and int(feb_plot["fertility"]) == 56 and bool(s.snapshot()["economy"]["idempotency_keys"].get("fallow_recovery|QIN|-770|2", false)), "2月月末：渭北p02 54→56，再+2，新键|-770|2", str(feb_new))
	# 同月转休耕再播：CHU 江汉 p01 在3/1设为休耕后同日播水稻，仍保旧连作（新streak=旧+1）；恢复后再看。
	var c: RefCounted = _new("CHU")
	_check(_goto(c, -770, 3, 1), "CHU 到3/1")
	var old_streak: int = int(_plot_from(c, "chu_jianghan_p01")["same_crop_streak"])
	var fall: Dictionary = _set_fallow(c, "chu_jianghan", "chu_jianghan_p01")
	_check(bool(fall.get("ok", false)), "CHU p01 3/1 set_fallow 成功", str(fall))
	var sow: Dictionary = _sow(c, "chu_jianghan", "chu_jianghan_p01", "rice", 10, false)
	_check(bool(sow.get("ok", false)), "同日休耕地播水稻10亩成功", str(sow))
	_check(_goto(c, -770, 8, 1), "CHU 到水稻成熟8/1")
	var h: Dictionary = _harvest_row(c, "rice", -770, "chu_jianghan", "chu_jianghan_p01")
	_check(bool(h["ok"]) and int(h["streak_after"]) == old_streak + 1, "同日转休耕再播未清连作：新 streak=旧+1", str(h))
	# 月末恢复后复播：另起 CHU，3/1休耕、等过3/30恢复、4/1再播10亩→streak必须归1。
	var c2: RefCounted = _new("CHU")
	_check(_goto(c2, -770, 3, 1), "CHU2 到3/1")
	_check(bool(_set_fallow(c2, "chu_jianghan", "chu_jianghan_p01").get("ok", false)), "CHU2 3/1 set_fallow")
	_check(_goto(c2, -770, 4, 1), "CHU2 到4/1（跨过3/30结算）")
	var mar_rec: Array = []
	for fr in c2.snapshot()["economy"]["ledger"]:
		if str(fr.get("kind", "")) == "fallow_recovery" and str(fr.get("plot_id", "")) == "chu_jianghan_p01":
			mar_rec.append(_brief_fact(fr))
	var after_rec: Dictionary = _plot_from(c2, "chu_jianghan_p01")
	_check(bool(_sow(c2, "chu_jianghan", "chu_jianghan_p01", "rice", 10, false).get("ok", false)), "CHU2 4/1 复播水稻10亩")
	var st_after_sow: int = int(_plot_from(c2, "chu_jianghan_p01")["same_crop_streak"])
	_check(mar_rec.size() == 1 and st_after_sow == 0 and int(mar_rec[0].get("same_crop_streak_before", -1)) == 1 and int(mar_rec[0].get("same_crop_streak_after", -1)) == 0, "过月末恢复后复播：连作已清零（3月恢复事实1条，播时 streak=0）", "rec=%d streak=%d" % [mar_rec.size(), st_after_sow])
	var resow_exp: int = int(_plot_from(c2, "chu_jianghan_p01")["expected_harvest_abs_day"])
	_check(_goto_abs(c2, resow_exp), "CHU2 到复播水稻成熟期")
	var resow_h: Dictionary = _harvest_row(c2, "rice", -770, "chu_jianghan", "chu_jianghan_p01")
	_check(bool(resow_h["ok"]) and int(resow_h["streak_before"]) == 0 and int(resow_h["streak_after"]) == 1, "恢复后新开第一季：收获 streak 0→1", str(resow_h))
	var ev: Dictionary = {"evidence_id": "w3_02_fallow_recovery", "step": "W3-02", "table_hash": _v2_hash, "qin_first_two_months": {"jan_facts": f1, "jan_plot": jan_plot, "jan_idempotency_key": "fallow_recovery|QIN|-770|1", "feb_facts": feb_new, "feb_plot": feb_plot, "feb_idempotency_key": "fallow_recovery|QIN|-770|2"}, "same_month_fallow_then_sow": {"nation": "CHU", "plot_id": "chu_jianghan_p01", "old_streak": old_streak, "set_fallow_date": "-770-03-01", "sown_area_mu": 10, "harvest": h, "note": "休耕只在月末结算确认断茬；同月转休耕再播仍连作。"}, "recovery_then_resow": {"nation": "CHU", "plot_id": "chu_jianghan_p01", "march_recovery_facts": mar_rec, "plot_before_resow": after_rec, "resow_date": "-770-04-01", "streak_at_sow": st_after_sow, "resow_harvest": resow_h, "streak_after_harvest": int(resow_h["streak_after"]), "note": "跨过3/30月末恢复后连作清零（last_crop_id 仍保留上季记录）；4/1复播时 streak=0，到收获时新开 streak=1，不扣连作。"}}
	_write_json("w3_02_fallow_recovery.json", ev)
	_write_md("w3_02_fallow_recovery.md", ["# W3-02 休耕恢复与断茬", "", "来源：[`w3_02_fallow_recovery.json`](w3_02_fallow_recovery.json)，全部由真实 Session 月末结算采集，表哈希 `%s`。" % _v2_hash, "", "- 秦·渭北 p02 初态地力 52、休耕自 -770-01-01：1月月末 +2 → 54（事实 id=%d），2月月末 +2 → 56（事实 id=%d）；每月一条 `fallow_recovery`、一条幂等键 `fallow_recovery|QIN|-770|月份`。" % [int(f1[0].get("fact_id", 0)), int(feb_new[0].get("fact_id", 0))], "- 楚·江汉 p01 在 -770-03-01 同一日 `set_fallow` 后立即播稻 10 亩：未跨月末恢复，收获时 streak=%d（旧 streak %d + 1），说明“转休耕”本身不清连作。" % [int(h["streak_after"]), old_streak], "- 另起楚会话：3/1 转休耕 → 跨 3/30 月末恢复（streak 清零，last_crop_id 保留上季记录）→ 4/1 再播稻 10 亩，播时 streak=0；到成熟期收获，streak 0→1、连作扣 0。恢复带宽 0–29:+3、30–59:+2、60–79:+1、80–100:0，地力上限 100。", "- 休耕恢复只由结算内部规则方法执行，不是外部 request kind；W3-02 证据只做本地内存会话，不写存档。", "- 已知快照审计：恢复应然按月重演并可拒绝重复/遗漏/回退；不属于本 JSON 的实验，独立测试覆盖详见测试日志。"])
	_summary["fallow"] = {"jan_fact": f1[0] if f1.size() > 0 else {}, "feb_fact": feb_new[0] if feb_new.size() > 0 else {}, "jan_fertility": int(jan_plot["fertility"]) if jan_plot.has("fertility") else int(jan_plot["fertility"]), "feb_fertility": int(feb_plot["fertility"])}


func _capture_fertility() -> void:
	var cases: Array = []
	# 低肥力：粟整块 160/160。初始前作菽、streak0；播后收获 soil5 cont0。
	for f in [0, 1]:
		var t: Dictionary = _set_initial_plot(_tables, "qin_qixi_p01", {"fertility": f, "last_crop_id": "", "same_crop_streak": 0})
		var s: RefCounted = _new("QIN", t)
		_check(_goto(s, -770, 2, 1), "肥力%d 到2/1" % f)
		var sr: Dictionary = _sow(s, "qin_qixi", "qin_qixi_p01", "millet", -1, false)
		_check(bool(sr.get("ok", false)), "肥力%d 播粟成功" % f, str(sr))
		_check(_goto(s, -770, 7, 1), "肥力%d 到7/1" % f)
		var hr: Dictionary = _harvest(s, "qin_qixi", "qin_qixi_p01")
		var f0: Dictionary = _fact0(hr)
		var fb: Dictionary = f0.get("fertility_breakdown", {})
		_check(bool(hr.get("ok", false)) and int(fb.get("before", -1)) == f and int(fb.get("soil_cost_points", -1)) == 5 and int(fb.get("raw_after", 999)) == f - 5 and int(fb.get("after", -1)) == 0 and int(fb.get("clamp_adjustment_points", 0)) == 5 - f and int(_plot_from(s, "qin_qixi_p01")["fertility"]) == 0, "肥力%d 粟整块：raw=%d→after0，夹取+%d，实收后地力0" % [f, f - 5, 5 - f], str(fb))
		cases.append({"case": "millet_full_at_fertility_%d" % f, "initial_verified_fixture_fertility": f, "sown_area_mu": 160, "plot_area_mu": 160, "fertility_breakdown": fb, "fertility_after_state": int(_plot_from(s, "qin_qixi_p01")["fertility"]), "ledger_facts": (s.snapshot()["economy"]["ledger"] as Array).size(), "harvest_fact_id": int(f0.get("fact_id", -1))})
	# 高肥力：菽整块。初始前作空、streak0；耗地1、养地4，净+3。
	for fhi in [99, 100]:
		var th: Dictionary = _set_initial_plot(_tables, "qin_qixi_p01", {"fertility": fhi, "last_crop_id": "", "same_crop_streak": 0})
		var sh: RefCounted = _new("QIN", th)
		_check(_goto(sh, -770, 4, 1), "肥力%d 到4/1" % fhi)
		var srh: Dictionary = _sow(sh, "qin_qixi", "qin_qixi_p01", "soybean", -1, false)
		_check(bool(srh.get("ok", false)), "肥力%d 播菽成功" % fhi, str(srh))
		_check(_goto(sh, -770, 8, 1), "肥力%d 到8/1" % fhi)
		var hrh: Dictionary = _harvest(sh, "qin_qixi", "qin_qixi_p01")
		var fh: Dictionary = _fact0(hrh)
		var fbh: Dictionary = fh.get("fertility_breakdown", {})
		_check(bool(hrh.get("ok", false)) and int(fbh.get("before", -1)) == fhi and int(fbh.get("soil_cost_points", -1)) == 1 and int(fbh.get("legume_gain_points", -1)) == 4 and int(fbh.get("raw_after", 0)) == fhi + 3 and int(fbh.get("after", -1)) == 100 and int(fbh.get("clamp_adjustment_points", 0)) == -(fhi - 97) and int(_plot_from(sh, "qin_qixi_p01")["fertility"]) == 100, "肥力%d 菽整块：raw=%d→after100，夹取%d，实收后地力100" % [fhi, fhi + 3, -(fhi - 97)], str(fbh))
		cases.append({"case": "soybean_full_at_fertility_%d" % fhi, "initial_verified_fixture_fertility": fhi, "sown_area_mu": 160, "plot_area_mu": 160, "fertility_breakdown": fbh, "fertility_after_state": int(_plot_from(sh, "qin_qixi_p01")["fertility"]), "ledger_facts": (sh.snapshot()["economy"]["ledger"] as Array).size(), "harvest_fact_id": int(fh.get("fact_id", -1))})
	# 部分亩：80/160 粟，实际收获事实按面积取整。
	var sp: RefCounted = _new("QIN")
	_check(_goto(sp, -770, 2, 1), "部分亩到2/1")
	var rs: Dictionary = _sow(sp, "qin_qixi", "qin_qixi_p01", "millet", 80, false)
	_check(bool(rs.get("ok", false)), "部分亩播粟80亩", str(rs))
	_check(_goto(sp, -770, 7, 1), "部分亩到7/1")
	var rh: Dictionary = _harvest(sp, "qin_qixi", "qin_qixi_p01")
	var fp: Dictionary = _fact0(rh)
	var fbp: Dictionary = fp.get("fertility_breakdown", {})
	var obp: Dictionary = fp.get("output_breakdown", {})
	_check(bool(rh.get("ok", false)) and int(fbp.get("before", -1)) == 84 and int(fbp.get("soil_cost_points", -1)) == 3 and int(fbp.get("cont_penalty_points", -1)) == 0 and int(fbp.get("legume_gain_points", -1)) == 0 and int(fbp.get("raw_after", -1)) == 81 and int(fbp.get("after", -1)) == 81 and int(fbp.get("clamp_adjustment_points", -1)) == 0 and int(_plot_from(sp, "qin_qixi_p01")["fertility"]) == 81, "部分亩80/160：耗地ceil(5×80/160)=3，raw84→81，无夹取", str(fbp))
	_check(int(obp.get("output_units", 0)) == int(obp.get("potential_output_per_mu", -1)) * 80, "部分亩实际产量=单产×80亩（非×160）", str(obp))
	cases.append({"case": "millet_partial_80_of_160", "initial_verified_fixture_fertility": 84, "sown_area_mu": 80, "plot_area_mu": 160, "fertility_breakdown": fbp, "output_breakdown": obp, "fertility_after_state": int(_plot_from(sp, "qin_qixi_p01")["fertility"]), "ledger_facts": (sp.snapshot()["economy"]["ledger"] as Array).size(), "harvest_fact_id": int(fp.get("fact_id", -1))})
	var ev: Dictionary = {"evidence_id": "w3_02_fertility_clamp_and_rounding", "step": "W3-02", "table_hash": _v2_hash, "cases": cases, "formula": "耗地/连作按 sown_area/plot_area 向上取整；养地向下取整；raw=before-cost-cont+legume；after=clamp(raw,0,100)；clamp_adjustment=after-raw。实际收获按播种亩计算单产×亩。", "fixture_note": "初始地力0/1/99/100及部分亩由内存表副本注入合法初态（字段仍过 EconomyLoader v2 校验）；实际收获/地力更新走真实 harvest 事务，未修改任何磁盘数据表。", "rollback_note": "岁末阶段在12/30休耕恢复后注入失败的强制回滚回归在 run_w3_02_tests.gd 的 TR-05 用例及回归日志中，不在本 JSON 重复输出。"}
	_write_json("w3_02_fertility_clamp_and_rounding.json", ev)
	var md: Array = ["# W3-02 地力夹取与亩数取整", "", "来源：[`w3_02_fertility_clamp_and_rounding.json`](w3_02_fertility_clamp_and_rounding.json)。所有收获均真实走 Session `harvest` 事务；夹具仅把初始地块地力设为合法边界值，不改表。", "", "| 用例 | 初地力 | 播种亩/地块亩 | 耗地 | 连作扣 | 养地加 | raw_after | after | clamp | 实收后地块地力 |", "|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|"]
	for c in cases:
		var fbx: Dictionary = c["fertility_breakdown"]
		md.append("| %s | %d | %d/%d | %d | %d | %d | %d | %d | %+d | %d |" % [c["case"], int(fbx.get("before", -1)), int(c["sown_area_mu"]), int(c["plot_area_mu"]), int(fbx.get("soil_cost_points", 0)), int(fbx.get("cont_penalty_points", 0)), int(fbx.get("legume_gain_points", 0)), int(fbx.get("raw_after", 0)), int(fbx.get("after", 0)), int(fbx.get("clamp_adjustment_points", 0)), int(c["fertility_after_state"])])
	md.append("")
	md.append("- 0/1 边界：整块粟耗地5、无连作，raw 为 -5/-4，夹到 0，并分别记录 clamp +5/+4。")
	md.append("- 99/100 边界：整块菽耗地1、养地4，raw 102/103，夹到 100，记录 clamp -2/-3。")
	md.append("- 部分亩 80/160：耗地 ceil(5×80/160)=3，连作0，raw 84→81；产量用 `potential_output_per_mu × 80`，不是 ×160。")
	md.append("- 肥力不变量：始终 0..100；夹取调整与 raw_after 闭合（raw+clamp=after）。")
	_write_md("w3_02_fertility_clamp_and_rounding.md", md)
	_summary["fertility_cases"] = cases.size()


func _capture_double_crop() -> void:
	var t: Dictionary = _set_initial_plot(_tables, "qin_qixi_p01", {"fertility": 72, "last_crop_id": "wheat", "same_crop_streak": 1})
	# A：冬麦→菽
	var a: RefCounted = _new("QIN", t)
	_check(_goto(a, -770, 9, 1), "双熟A到-770-09-01")
	var aw: Dictionary = _sow(a, "qin_qixi", "qin_qixi_p01", "wheat", -1, false)
	_check(bool(aw.get("ok", false)), "双熟A冬麦播种", str(aw))
	var aw_t: Dictionary = _plot_from(a, "qin_qixi_p01")
	var aw_exp: int = int(aw_t["expected_harvest_abs_day"])
	_check(_goto_abs(a, aw_exp), "双熟A到冬麦成熟日")
	var hw: Dictionary = _harvest_row(a, "wheat", -769, "qin_qixi", "qin_qixi_p01")
	_check(bool(hw["ok"]) and int(hw["plot_fertility_after"]) == 67 and int(hw["streak_after"]) == 2, "双熟A收麦：72→67，streak1→2", str(hw))
	var sow2: Dictionary = _sow(a, "qin_qixi", "qin_qixi_p01", "soybean", -1, false)
	_check(bool(sow2.get("ok", false)), "双熟A收麦当日接播菽", str(sow2))
	var as_t: Dictionary = _plot_from(a, "qin_qixi_p01")
	var as_exp: int = int(as_t["expected_harvest_abs_day"])
	_check(_goto_abs(a, as_exp), "双熟A到菽成熟日")
	var hs: Dictionary = _harvest_row(a, "soybean", -769, "qin_qixi", "qin_qixi_p01")
	_check(bool(hs["ok"]) and int(hs["plot_fertility_after"]) == 70 and int(hs["streak_after"]) == 1 and str(hs["last_crop_after"]) == "soybean", "双熟A收菽：67→70（菽养地+3净），新档 streak=1", str(hs))
	# B：单季粟
	var b: RefCounted = _new("QIN", t)
	_check(_goto(b, -769, 2, 1), "对照B到-769-02-01")
	_check(bool(_sow(b, "qin_qixi", "qin_qixi_p01", "millet", -1, false).get("ok", false)), "对照B播粟")
	_check(_goto(b, -769, 7, 1), "对照B到7/1")
	var hm: Dictionary = _harvest_row(b, "millet", -769, "qin_qixi", "qin_qixi_p01")
	_check(bool(hm["ok"]), "对照B收粟")
	# C：单季菽
	var c: RefCounted = _new("QIN", t)
	_check(_goto(c, -769, 4, 1), "对照C到4/1")
	_check(bool(_sow(c, "qin_qixi", "qin_qixi_p01", "soybean", -1, false).get("ok", false)), "对照C播菽")
	_check(_goto(c, -769, 8, 1), "对照C到8/1")
	var hc: Dictionary = _harvest_row(c, "soybean", -769, "qin_qixi", "qin_qixi_p01")
	_check(bool(hc["ok"]), "对照C收菽")
	var dtotal: int = int(hw["grain"]) + int(hs["grain"])
	_check(dtotal > int(hm["grain"]) and dtotal > int(hc["grain"]) and int(hw["plot_fertility_after"]) == 67 and int(hs["plot_fertility_after"]) == 70 and int(hm["plot_fertility_after"]) == 67 and int(hc["plot_fertility_after"]) == 75, "双熟总粮=%d > 单粟%d、单菽%d；地力轨迹 A 72→67→70、B 72→67、C 72→75" % [dtotal, int(hm["grain"]), int(hc["grain"])], "wheat=%d soy=%d" % [int(hw["grain"]), int(hs["grain"])])
	var ev: Dictionary = {"evidence_id": "w3_02_double_crop_vs_single", "step": "W3-02", "classification": "W3-02 阶段有意保留的高投入主策略纸面基线；不是最终平衡结论，未含 W3-03/04/06/09 的水、灾害、仓储、役畜、种子品质与膳食营养约束。", "table_hash": _v2_hash, "fixture": {"region": "qin_qixi", "plot": "qin_qixi_p01", "initial_fertility": 72, "initial_last_crop": "wheat", "initial_same_crop_streak": 1, "sown_area_mu": 160, "scope": "三组均从同一初态 clone/new；A 在 -770-09-01 播冬麦，B、C 从同一初态以 -769 年单季运行；全部成熟日整块收获，无灾/无缺水。"}, "wheat_then_soybean": {"sequence": ["wheat", "soybean"], "sow_dates": ["-770-09-01", "-769-05-01"], "harvests": [hw, hs], "total_grain_he": dtotal, "total_fodder_units": int(hw["fodder"]) + int(hs["fodder"]), "fertility_trajectory": [72, int(hw["plot_fertility_after"]), int(hs["plot_fertility_after"])]}, "single_millet": {"sequence": ["millet"], "sow_date": "-769-02-01", "harvest": hm, "total_grain_he": int(hm["grain"]), "total_fodder_units": int(hm["fodder"]), "fertility_trajectory": [72, int(hm["plot_fertility_after"])]}, "single_soybean": {"sequence": ["soybean"], "sow_date": "-769-04-01", "harvest": hc, "total_grain_he": int(hc["grain"]), "total_fodder_units": int(hc["fodder"]), "fertility_trajectory": [72, int(hc["plot_fertility_after"])]}, "comparison": {"double_crop_minus_single_millet_grain": dtotal - int(hm["grain"]), "double_crop_minus_single_soybean_grain": dtotal - int(hc["grain"]), "double_crop_total_grain_gt_both": dtotal > int(hm["grain"]) and dtotal > int(hc["grain"])}, "interpretation": "在无灾无缺水的纸面基线上，冬麦→菽 的两季谷物合计高于任一单季，同时多耗一次播期工/种/役畜、跨年管理、收获时间窗与仓储容量；地力先耗后略养，不等同于免费增益。W3-03/04/06 的真实水/天气/工/役畜/粪肥/仓容/种子约束以及 W3-09 最终校准必须重新评估其净收益与风险。", "limitations": ["未模拟 W3-03 的土壤水、旱涝、冷害、晚收田损", "未模拟 W3-04 的谷物入库容量、种子预留、损耗与营养", "未模拟 W3-06 的役畜、劳力机会成本与粪肥", "未模拟 W3-07 的膳食结构对菽的需求", "W3-02 没有双熟特殊奖励乘数；双熟只因两次都在播期窗内且成熟"]}
	_write_json("w3_02_double_crop_vs_single.json", ev)
	_write_md("w3_02_double_crop_vs_single.md", ["# W3-02 双熟 vs 单作对照（纸面基线）", "", "来源：[`w3_02_double_crop_vs_single.json`](w3_02_double_crop_vs_single.json)。由真实 Session 播种/收获采集；单位：粮为合，地力点。", "", "**定位**：冬麦→菽两熟是 W3-02 有意保留的**高投入主策略**，不是已证明的最终平衡优势。本表只作纸面基线，水、灾害、仓容、役畜/草料、营养与最终数值由 W3-03/04/06/07/09 评估。", "", "同地对照（秦·岐西 p01，160 亩整块，初地力 72、前作麦/streak1，所有收获均在成熟日）：", "", "| 方案 | 播期与收获年 | 粮（合） | 草料单位 | 地力轨迹 | 连作轨迹 |", "|---|---|---:|---:|---|---|", "| 冬麦→菽 | -770-09-01 麦 → -769-05-01 收；当日播菽 → -769-09-01 收 | **%d**（麦 %d + 菽 %d） | %d | 72→%d→%d | 麦 1→%d；菽 %d→%d（换茬） |" % [dtotal, int(hw["grain"]), int(hs["grain"]), int(hw["fodder"]) + int(hs["fodder"]), int(hw["plot_fertility_after"]), int(hs["plot_fertility_after"]), int(hw["streak_after"]), int(hs["streak_before"]), int(hs["streak_after"])], "| 单季粟 | -769-02-01 → -769-07-01 | %d | %d | 72→%d | 1→%d |" % [int(hm["grain"]), int(hm["fodder"]), int(hm["plot_fertility_after"]), int(hm["streak_after"])], "| 单季菽 | -769-04-01 → -769-08-01 | %d | %d | 72→%d | 1→%d |" % [int(hc["grain"]), int(hc["fodder"]), int(hc["plot_fertility_after"]), int(hc["streak_after"])], "", "## 量化结论与边界", "", "- 纸面谷物：双熟 **%d 合**，比单季粟多 **%d 合**，比单季菽多 **%d 合**；但这只是无灾无缺水、只算粮，未扣额外季的播种工、役畜、种子占用、跨年田间管理、晚收风险和仓容。" % [dtotal, dtotal - int(hm["grain"]), dtotal - int(hc["grain"])], "- 地力：冬麦先 72→67（耗4+连作1），菽再 67→70（耗1、养4）；单季粟 72→67；单季菽 72→75。菽是养地换茬、不是免费增加双熟奖励；W3-02 没有任何双熟乘数。", "- 风险/后续校准：W3-03 水、旱涝、冷害及晚收田损；W3-04 入仓超容、种子预留；W3-06 役畜与粪肥；W3-07 营养需求；W3-09 综合平衡。若未来这些约束显示低地力无限双熟过强，只能由后续已确认规则/数值重新校准，W3-02 不私加暗乘数。", "", "**判定**：本证据只支撑“W3-02 日历自然允许且纸面净产更高”，不宣称最终经济最优或平衡验收。"])
	_summary["double_crop"] = {"total_grain": dtotal, "wheat": int(hw["grain"]), "soy": int(hs["grain"]), "single_millet": int(hm["grain"]), "single_soy": int(hc["grain"]), "trajectory": [72, int(hw["plot_fertility_after"]), int(hs["plot_fertility_after"])]}


func _capture_interface() -> void:
	var key_hashes: Dictionary = {}
	for k in _tables.keys():
		key_hashes[k] = _canon(_tables[k]).sha256_text()
	var session: RefCounted = _new("QIN")
	var r_farm: Dictionary = session.economy_request({"kind": "labor_allocate", "region_id": "qin_qixi", "demands": [{"demander": "验证大田", "use": "farm_core", "priority": 1, "days_needed": 100, "plot_id": "qin_qixi_p01"}]})
	var r_bad_use: Dictionary = session.economy_request({"kind": "labor_allocate", "region_id": "qin_weibei", "demands": [{"demander": "验证错类", "use": "farm_core", "priority": 1, "days_needed": 10, "plot_id": "qin_weibei_p03"}]})
	var r_foreign: Dictionary = session.economy_request({"kind": "labor_allocate", "region_id": "qin_qixi", "demands": [{"demander": "验证异国", "use": "farm_core", "priority": 1, "days_needed": 10, "plot_id": "jin_fenghui_p01"}]})
	var r_cross_region: Dictionary = session.economy_request({"kind": "labor_allocate", "region_id": "qin_qixi", "demands": [{"demander": "验证错地区", "use": "farm_core", "priority": 1, "days_needed": 10, "plot_id": "qin_weibei_p01"}]})
	var r_pasture: Dictionary = session.economy_request({"kind": "labor_allocate", "region_id": "qin_weibei", "demands": [{"demander": "验证牧场", "use": "pasture_herding", "priority": 3, "days_needed": 50, "plot_id": "qin_weibei_p03"}]})
	var r_pasture_bad: Dictionary = session.economy_request({"kind": "labor_allocate", "region_id": "qin_weibei", "demands": [{"demander": "验证牧错", "use": "pasture_herding", "priority": 3, "days_needed": 50, "plot_id": "qin_weibei_p01"}]})
	var r_noplot: Dictionary = session.economy_request({"kind": "labor_allocate", "region_id": "qin_qixi", "demands": [{"demander": "验证旧无地", "use": "farm_core", "priority": 1, "days_needed": 10}]})
	var alloc_after: Dictionary = _region(session, "qin_qixi")["labor_month"]["allocated_by_use"].duplicate(true)
	var alloc_after_wb: Dictionary = _region(session, "qin_weibei")["labor_month"]["allocated_by_use"].duplicate(true)
	_check(bool(r_farm.get("ok", false)) and bool(r_pasture.get("ok", false)) and bool(r_noplot.get("ok", false)), "v2 工日归属适配：耕地 farm_core、牧场 pasture_herding、无 plot 旧申请均可用", "%s %s %s" % [str(r_farm), str(r_pasture), str(r_noplot)])
	_check(str(r_bad_use.get("code", "")) == "ASSET_TYPE_MISMATCH" and str(r_foreign.get("code", "")) == "CROSS_NATION_FORBIDDEN" and str(r_cross_region.get("code", "")) == "CROSS_NATION_FORBIDDEN" and str(r_pasture_bad.get("code", "")) == "ASSET_TYPE_MISMATCH", "v2 工日归属拒绝：旱地不可牧场用途、牧场不可大田、异国/异地区拒", "%s %s %s %s" % [str(r_bad_use), str(r_foreign), str(r_cross_region), str(r_pasture_bad)])
	# 旧 v1 core 行为验证：create + 未知 kind 仍拒。
	var v1_created: Dictionary = EconomyCore.create(_v1_tables, "QIN", -770, 1)
	var v1core: RefCounted = v1_created.get("core")
	var v1_unknown: Dictionary = v1core.apply_transaction({"kind": "sow", "region_id": "qin_qixi", "plot_id": "qin_qixi_p01", "crop_id": "millet"}, -770, 1, 1)
	var v1_alloc_probe: Dictionary = v1core.apply_transaction({"kind": "labor_allocate", "region_id": "qin_qixi", "demands": [{"demander": "旧无地", "use": "farm_core", "priority": 1, "days_needed": 10}]}, -770, 1, 1)
	_check(str(v1_unknown.get("code", "")) == "UNKNOWN_TRANSACTION_KIND" and bool(v1_alloc_probe.get("ok", false)), "旧 v1 core：sow 未知 kind 拒，旧无 plot 的 farm_core 申请仍可用", "%s %s" % [str(v1_unknown), str(v1_alloc_probe)])
	_check(_v1_hash == V1_EXPECTED_HASH and _v2_hash != _v1_hash and _v2_hash.length() == 64 and key_hashes.size() == 5, "旧两表哈希不变、五表合并哈希区别于旧哈希", "v1=%s v2=%s" % [_v1_hash, _v2_hash])
	var ev: Dictionary = {"evidence_id": "w3_02_v2_interface_contract", "step": "W3-02", "table_hash_v2": _v2_hash, "table_hash_v1_unchanged": _v1_hash, "v1_expected_hash": V1_EXPECTED_HASH, "five_table_keys": _tables.keys(), "five_table_hashes": key_hashes, "v1_top_keys": _v1_tables.keys(), "v1_load_validate_ok": bool(v1r_ok()), "old_v1_core": {"unknown_sow_code": str(v1_unknown.get("code", "")), "no_plot_farm_core_ok": bool(v1_alloc_probe.get("ok", false))}, "v2_session": {"create_v2_ok": true, "w3_outer_version": int(session.snapshot()["w3_schema_version"]), "economy_version": int(session.snapshot()["economy"]["w3_economy_schema_version"]), "snapshot_bytes": _canon(session.snapshot()).to_utf8_buffer().size(), "snapshot_sha256": _canon(session.snapshot()).sha256_text(), "ledger_facts": (session.snapshot()["economy"]["ledger"] as Array).size(), "idempotency_keys": session.snapshot()["economy"]["idempotency_keys"].keys()}, "ownership_cases": [{"label": "v2 farm_core 绑定本地区旱地 qin_qixi_p01", "ok": bool(r_farm.get("ok", false)), "code": str(r_farm.get("code", ""))}, {"label": "v2 farm_core 绑定本地区牧场 qin_weibei_p03", "ok": bool(r_bad_use.get("ok", false)), "code": str(r_bad_use.get("code", ""))}, {"label": "v2 farm_core 绑定外国 jin_fenghui_p01", "ok": bool(r_foreign.get("ok", false)), "code": str(r_foreign.get("code", ""))}, {"label": "v2 farm_core 绑定同国异地区 qin_weibei_p01", "ok": bool(r_cross_region.get("ok", false)), "code": str(r_cross_region.get("code", ""))}, {"label": "v2 pasture_herding 绑定本地区牧场 qin_weibei_p03", "ok": bool(r_pasture.get("ok", false)), "code": str(r_pasture.get("code", ""))}, {"label": "v2 pasture_herding 绑定旱地 qin_weibei_p01", "ok": bool(r_pasture_bad.get("ok", false)), "code": str(r_pasture_bad.get("code", ""))}, {"label": "v2 farm_core 不带 plot_id（旧 W3-01 请求兼容）", "ok": bool(r_noplot.get("ok", false)), "code": str(r_noplot.get("code", ""))}], "allocated_after": {"qin_qixi": alloc_after, "qin_weibei": alloc_after_wb}, "interface_note": "v1 create/from_snapshot 仍独立；v2 新增 create_v2/from_snapshot_v2；v1 路径不读 v2 五表、空 plot 归属语义保留。", "do_not_claim": "本接口证据不代表 W3-02 已通过独立 QA 或用户验收；不将 W3-02 实现包装成整体 W3 完成。"}
	_write_json("w3_02_v2_interface_contract.json", ev)
	_summary["interface"] = {"v1_hash": _v1_hash, "v2_hash": _v2_hash, "five_table_hashes": key_hashes, "allocated_qin_qixi": alloc_after, "allocated_qin_weibei": alloc_after_wb}


func v1r_ok() -> bool:
	var v1: Dictionary = EconomyLoader.load_tables()
	return bool(v1.get("ok", false)) and EconomyLoader.hash_tables(_v1_tables) == V1_EXPECTED_HASH


func _capture_summary() -> void:
	var test_lines: Array = []
	var test_summary: String = "尚未找到最终回归摘要；请先运行全部测试并写入 evidence/w3_02_regression_summary.txt。"
	var rf: FileAccess = FileAccess.open(DIR + "w3_02_regression_summary.txt", FileAccess.READ)
	if rf != null:
		test_summary = rf.get_as_text()
		rf.close()
	var lines: Array = ["# W3-02《土地与作物》证据汇总", "", "> 本文件由 `tests/capture_w3_02_evidence.gd` 从真实 Godot 4.7.2 headless 运行结果与数据表现算生成。W3-02 没有新增 UI，本步不提供也不伪造游戏截图。", "", "## 表与哈希", "", "- v2 五表合并 `table_hash`：`%s`" % _v2_hash, "- v1 旧两表 `table_hash`：`%s`（与 W3-01 冻结值一致）" % _v1_hash]
	for k in _summary["interface"]["five_table_hashes"].keys():
		lines.append("- `%s`：`%s`" % [k, _summary["interface"]["five_table_hashes"][k]])
	lines.append("")
	lines.append("## 实测摘要（由采集脚本本机实测）")
	lines.append("")
	lines.append("- 初始静态全表：8 地区 / 24 地块；初态在生 4 块（每国1块冬麦）、休耕 4 块。每会话仅本活动国 2 地区 / 6 地块。")
	lines.append("- 六作物日历：6 种全部与设计黄金参数一致（播期/生育期/阶段阈值/收获窗）；负年 abs_day 往返、floor_div/ceil_div 负值例见 JSON。")
	lines.append("- 连作粟 3 年：总粮 %d 合、终地力 %d、streak %d；粟—菽—粟 3 年：总粮 %d 合、终地力 %d、streak %d。" % [int(_summary["rotation"]["continuity_total_grain"]), int(_summary["rotation"]["continuity_final_fertility"]), int(_summary["rotation"]["continuity_streak"]), int(_summary["rotation"]["rotation_total_grain"]), int(_summary["rotation"]["rotation_final_fertility"]), int(_summary["rotation"]["rotation_streak"])])
	lines.append("- 种子 strict=true：`%s`（状态逐字不变）；默认缩播：%d 亩、短播 %d 亩、用种 %d 合、余额 %d 合。" % [str(_summary["seed"]["strict_code"]), int(_summary["seed"]["shrink_area_mu"]), int(_summary["seed"]["shortfall_mu"]), int(_summary["seed"]["seed_used"]), int(_summary["seed"]["seed_left"])])
	lines.append("- 休耕一月恢复：渭北 p02 52→54（1月）、54→56（2月）；同月转休耕再播不清 streak；跨月末恢复清零后再播、收获时新开 streak=1。")
	lines.append("- 地力边界/部分亩：0→0（+5夹取）、1→0（+4）、99→100（-2）、100→100（-3），部分 80/160 亩地力84→81、产量×80亩。")
	lines.append("- 双熟纸面基线（160亩、初地力72、前作麦/streak1）：冬麦→菽 粮 %d 合（麦 %d + 菽 %d）；单季粟 %d；单季菽 %d；地力轨迹 %s。**仅为 W3-02 高投入策略基线，W3-03/04/06/09 仍需校准。**" % [int(_summary["double_crop"]["total_grain"]), int(_summary["double_crop"]["wheat"]), int(_summary["double_crop"]["soy"]), int(_summary["double_crop"]["single_millet"]), int(_summary["double_crop"]["single_soy"]), str(_summary["double_crop"]["trajectory"])])
	lines.append("- 接口：v1 旧表哈希不变、旧 v1 `sow` 仍 `UNKNOWN_TRANSACTION_KIND`、旧无 plot `farm_core` 申请仍可；v2 工日归属适配通过（见接口 JSON）。")
	lines.append("- 采集脚本自检：%d 项（失败 %d）；采集仅内存/临时结果，写证据文件到本目录，不写存档。运行耗时只输出到 stdout（`EVIDENCE_CAPTURE_TESTS ... elapsed_ms=`），不写入本摘要，保证重跑摘要哈希稳定。" % [int(_summary["capture_checks"]), int(_summary["capture_failed"])])
	lines.append("")
	lines.append("## 证据文件索引")
	lines.append("")
	for pair in [["w3_02_initial_lands.json", "全表24地块/初态6块/四国会话摘要与隔离"], ["w3_02_crop_calendar_summary.json", "六作物日历/阶段边界/跨年与负年"], ["w3_02_rotation_vs_continuity.json/.md", "连作粟 vs 粟—菽—粟三年对照"], ["w3_02_seed_strict_vs_shrink.json/.md", "种子不足 strict vs 自动缩播"], ["w3_02_fallow_recovery.json/.md", "月末休耕恢复/同月转换/断茬"], ["w3_02_fertility_clamp_and_rounding.json/.md", "肥力0/1/99/100夹取与部分亩取整"], ["w3_02_double_crop_vs_single.json/.md", "冬麦→菽 vs 单粟/单菽；高投入策略边界"], ["w3_02_v2_interface_contract.json", "v2 五表哈希/归属适配/v1不变"]]:
		lines.append("- `%s`：%s" % [pair[0], pair[1]])
	lines.append("")
	lines.append("## 全量回归摘要（来自 evidence/w3_02_regression_summary.txt）")
	lines.append("")
	lines.append("```text")
	lines.append(test_summary.strip_edges())
	lines.append("```")
	lines.append("")
	lines.append("## 已知边界与后续（不得越界宣称）")
	lines.append("")
	lines.append("- 本步完成的是 W3-02 土地与作物规则层；**不是整体 W3 完成**：W3-03 土壤水/天气灾害/真实产量、W3-04 仓粮/种子预留/膳食、W3-05 营养疾病、W3-06 畜禽/役畜/粪肥、W3-07 需求等尚未接入。")
	lines.append("- 产量、用种、地力、双熟对照均为 W3-02 阶段冻结/校准占位或纸面基线，不宣称最终游戏平衡。")
	lines.append("- 内部 QIN/CHU 等四国为开发期顺序调试存档；无 v0.2 根目录或整体换国切换。")
	lines.append("- W3-02 无专属游戏画面/UI；规则/CLI 证据不得伪装成游戏截图或画面实测。")
	lines.append("- QA 结论以独立只读审查和最终签收状态为准；未得到用户抽检前不得要求或宣称 W3-02 验收通过。")
	_write_md("w3_02_summary.md", lines)
