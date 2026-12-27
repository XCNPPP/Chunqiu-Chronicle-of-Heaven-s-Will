extends SceneTree
## W3-09 不变量与回归测试实测证据采集：
## 1) 四国×8 种子（4 校准 + 4 验证）各 1080 日固定合法决策脚本；
## 2) 三个年度边界（360/720/1080 日）from_snapshot_v6 重演、首年末续跑 720 日、独立重跑确定性；
## 3) 每项终态由 ReportBuilder 生成只读报告（无旧废字段、relief_refill 正确标签）；
## 4) AC-11 A 只读报告事实链样例；B/C/D 三个真实 Runner 案例；
## 5) 捕获全部 16 套测试的真实 passed/failed/exit code（W3-09 原始输出另写 w3_09_test_output.txt）。
## 本脚本只写 evidence/w3_09_evidence.json、w3_09_summary.md、w3_09_test_output.txt 与测试临时输出；
## 不修改规则、旧测试、旧证据、W3-08 文件。所有结论为开发自测证据，不代表独立 QA PASS 或用户验收。

const EconomyLoader = preload("res://godot/scripts/economy/economy_loader.gd")
const EconomySession = preload("res://godot/scripts/economy/economy_session.gd")
const DataCatalog = preload("res://godot/scripts/core/data_catalog.gd")
const ReportBuilder = preload("res://godot/scripts/economy/report_builder.gd")
const ScenarioRunner = preload("res://godot/scripts/economy/scenario_runner.gd")

const NATIONS: Array = ["QIN", "JIN", "QI", "CHU"]
const SEEDS: Array = [42, 101, 202, 303, 404, 505, 606, 707]
const CALIBRATION_SEEDS: Array = [42, 101, 202, 303]
const VALIDATION_SEEDS: Array = [404, 505, 606, 707]
const RID0: Dictionary = {"QIN": "qin_qixi", "JIN": "jin_fenghui", "QI": "qi_linzi", "CHU": "chu_jianghan"}
const BANNED_LEGACY_KEYS: Array = ["body_reserve", "energy_intake", "protein_intake", "energy_protein", "disease", "epidemic", "famine", "refugee", "refugees", "forage", "concentrate", "breeding", "slaughter", "mortality", "deaths", "age_sex_groups", "herd_age_sex"]
const SECTION_KEYS: Array = ["city_overview", "grain_flow", "yield_bridge", "diet_month", "livestock_month", "opening_and_bonus_ledger", "waterworks_summary", "shortage_analysis"]
const SUITES: Array = [
	"run_w1_tests.gd",
	"run_w2_01_tests.gd", "run_w2_02_tests.gd", "run_w2_03_tests.gd", "run_w2_04_tests.gd", "run_w2_05_tests.gd", "run_w2_06_tests.gd",
	"run_w3_01_tests.gd", "run_w3_02_tests.gd", "run_w3_03_tests.gd", "run_w3_04_tests.gd",
	"run_w3_05_tests.gd", "run_w3_06_tests.gd", "run_w3_07_tests.gd", "run_w3_08_tests.gd", "run_w3_09_tests.gd",
]
# 每套预期 passed 精确断言：子进程日志缺失/串线/少跑用例/退出异常均必须使 capture 失败。
const SUITE_EXPECTED: Dictionary = {
	"run_w1_tests.gd": 223,
	"run_w2_01_tests.gd": 60, "run_w2_02_tests.gd": 99, "run_w2_03_tests.gd": 103,
	"run_w2_04_tests.gd": 102, "run_w2_05_tests.gd": 150, "run_w2_06_tests.gd": 64,
	"run_w3_01_tests.gd": 352, "run_w3_02_tests.gd": 613, "run_w3_03_tests.gd": 449,
	"run_w3_04_tests.gd": 334, "run_w3_05_tests.gd": 106, "run_w3_06_tests.gd": 126,
	"run_w3_07_tests.gd": 209, "run_w3_08_tests.gd": 257, "run_w3_09_tests.gd": 84,
}

# 实现后、验证种子采集前冻结的判定阈值（仅作开发自测门槛，不替代独立 QA）。
const SATIETY_LOW_THRESHOLD: int = 80
const HEALTH_LOW_THRESHOLD: int = 80
const MAX_BASELINE_MS: int = 5000
const MAX_ENTRY_MS: int = 15000
const MAX_TOTAL_MATRIX_MS: int = 300000

var failed: int = 0
var clock: Dictionary = {}
var reg: Dictionary = {}
var t4: Dictionary = {}
var t6: Dictionary = {}
var t7: Dictionary = {}
var h4: String = ""
var h6: String = ""
var h7: String = ""
var hww: String = ""
var h7v6: String = ""

func _initialize() -> void:
	call_deferred("_run")

func ck(name: String, cond: bool, detail: String = "") -> void:
	if cond:
		print("  PASS  " + name)
	else:
		failed += 1
		print("  FAIL  " + name + (" :: " + detail if detail != "" else ""))

func _sha(s: String) -> String:
	var ctx: HashingContext = HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(s.to_utf8_buffer())
	return ctx.finish().hex_encode()

func _canon(v: Variant) -> String:
	return EconomyLoader.canonical_text(v)

func _snap_hash(snap: Dictionary) -> String:
	return _sha(_canon(snap))

func _section(rep: Dictionary, k: String) -> Dictionary:
	return ((rep.get("sections", {}) as Dictionary).get(k, {}) as Dictionary)

func _old_ledger(snap: Dictionary) -> Array:
	return ((snap.get("economy", {}) as Dictionary).get("ledger", []) as Array)

func _v6_ledger(snap: Dictionary) -> Array:
	return ((((snap.get("w3_extra", {}) as Dictionary).get("v6", {}) as Dictionary).get("ledger", [])) as Array)

func _clock_brief(c: Dictionary) -> Dictionary:
	return {"year": int(c.get("year", 0)), "month": int(c.get("month", 0)), "day": int(c.get("day", 0)), "days_elapsed": int(c.get("days_elapsed", 0)), "finished": bool(c.get("finished", false))}

func _ym_key(c: Dictionary) -> String:
	return "%d-%02d" % [int(c.get("year", 0)), int(c.get("month", 0))]

func _find_banned(v: Variant, path: String = "") -> Array:
	var out: Array = []
	if typeof(v) == TYPE_DICTIONARY:
		var d: Dictionary = v as Dictionary
		var keys: Array = d.keys()
		keys.sort()
		for kv in keys:
			var kk: String = str(kv)
			var p: String = kk if path == "" else path + "." + kk
			if BANNED_LEGACY_KEYS.has(kk):
				out.append(p)
			out.append_array(_find_banned(d[kv], p))
	elif typeof(v) == TYPE_ARRAY:
		var arr: Array = v as Array
		for i in range(arr.size()):
			out.append_array(_find_banned(arr[i], path + "[" + str(i) + "]"))
	return out

func _statuses(env: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for k in SECTION_KEYS:
		out[k] = str(_section(env, k).get("status", ""))
	return out

func _count_rows(env: Dictionary) -> Dictionary:
	return {
		"R1_regions": (_section(env, "city_overview").get("regions", []) as Array).size(),
		"R2_rows": (_section(env, "grain_flow").get("rows", []) as Array).size(),
		"R3_rows": (_section(env, "yield_bridge").get("rows", []) as Array).size(),
		"R4_rows": (_section(env, "diet_month").get("rows", []) as Array).size(),
		"R5_rows": (_section(env, "livestock_month").get("rows", []) as Array).size(),
		"R6_opening": (_section(env, "opening_and_bonus_ledger").get("opening_food", []) as Array).size(),
		"R6_bonus": (_section(env, "opening_and_bonus_ledger").get("cattle_bonus_harvest", []) as Array).size(),
		"R8_findings": (_section(env, "shortage_analysis").get("findings", []) as Array).size(),
	}

func _report_brief(rep: Dictionary) -> Dictionary:
	var tmp: String = ReportBuilder.to_json(rep)
	var md: String = ReportBuilder.to_markdown(rep)
	return {
		"report_version": str(rep.get("report_version", "")),
		"schema_version": int(rep.get("schema_version", 0)),
		"source": str(rep.get("source", "")),
		"tables_hash": str(rep.get("tables_hash", "")),
		"snapshot_hash": str(rep.get("snapshot_hash", "")),
		"scope": rep.get("scope", {}),
		"statuses": _statuses(rep),
		"row_counts": _count_rows(rep),
		"warnings_count": (rep.get("warnings", []) as Array).size(),
		"banned_keys_found": _find_banned(rep),
		"relief_refill_label": str(_section(rep, "grain_flow").get("relief_refill_label", "")),
		"report_json_sha256": _sha(tmp),
		"report_markdown_sha256": _sha(md),
		"report_json_bytes": tmp.to_utf8_buffer().size(),
		"markdown_bytes": md.to_utf8_buffer().size(),
	}

func _report_status_ok(statuses: Dictionary) -> bool:
	for k in SECTION_KEYS:
		var want: String = "not_applicable" if k == "waterworks_summary" else "ok"
		if str(statuses.get(k, "")) != want:
			return false
	return true

func _step_error(r: Dictionary) -> String:
	return "%s %s %s" % [str(r.get("code", "")), str(r.get("message", "")), str(r.get("error", ""))]

func _run_policy(seedv: int, nation: String) -> Dictionary:
	var t0: int = Time.get_ticks_msec()
	var failures: Array = []
	var cr: Dictionary = EconomySession.create_v6(seedv, clock, reg, nation, t6, {})
	if not bool(cr.get("ok", false)):
		failures.append("create_v6 失败：" + _step_error(cr))
		return {"ok": false, "failures": failures, "elapsed_ms": Time.get_ticks_msec() - t0}
	var s: RefCounted = cr["session"]
	var rid0: String = str(RID0[nation])
	var a1: Dictionary = s.set_livestock(rid0, "sheep", 0)
	if not bool(a1.get("ok", false)): failures.append("set_livestock(sheep=0) 失败：" + _step_error(a1))
	var a2: Dictionary = s.set_livestock(rid0, "pig", 60)
	if not bool(a2.get("ok", false)): failures.append("set_livestock(pig=60) 失败：" + _step_error(a2))
	if not failures.is_empty():
		return {"ok": false, "failures": failures, "elapsed_ms": Time.get_ticks_msec() - t0}
	var r330: Dictionary = s.run_days(330)
	if not bool(r330.get("ok", false)): failures.append("run_days(330) 失败：" + _step_error(r330))
	if nation == "QIN" and failures.is_empty():
		var hr: Dictionary = s.economy_request({"kind": "harvest", "region_id": rid0, "plot_id": rid0 + "_p02"})
		if not bool(hr.get("ok", false)): failures.append("公开 harvest p02 失败：" + _step_error(hr))
	var r30: Dictionary = s.run_days(30)
	if not bool(r30.get("ok", false)): failures.append("run_days(30) 失败：" + _step_error(r30))
	if not failures.is_empty():
		return {"ok": false, "failures": failures, "elapsed_ms": Time.get_ticks_msec() - t0}
	var snap_y1: Dictionary = s.snapshot()
	var clock_y1: Dictionary = s.clock_snapshot()
	var r360a: Dictionary = s.run_days(360)
	if not bool(r360a.get("ok", false)): failures.append("run_days(360)#2 失败：" + _step_error(r360a))
	if not failures.is_empty():
		return {"ok": false, "failures": failures, "elapsed_ms": Time.get_ticks_msec() - t0}
	var snap_y2: Dictionary = s.snapshot()
	var clock_y2: Dictionary = s.clock_snapshot()
	var r360b: Dictionary = s.run_days(360)
	if not bool(r360b.get("ok", false)): failures.append("run_days(360)#3 失败：" + _step_error(r360b))
	if not failures.is_empty():
		return {"ok": false, "failures": failures, "elapsed_ms": Time.get_ticks_msec() - t0}
	var snap_y3: Dictionary = s.snapshot()
	var clock_y3: Dictionary = s.clock_snapshot()
	var view_y3: Dictionary = s.economy_report_view()
	return {
		"ok": true,
		"failures": failures,
		"elapsed_ms": Time.get_ticks_msec() - t0,
		"session": s,
		"snap_y1": snap_y1, "snap_y2": snap_y2, "snap_y3": snap_y3,
		"clock_y1": clock_y1, "clock_y2": clock_y2, "clock_y3": clock_y3,
		"view_y3": view_y3,
	}

func _replay_check(snap: Dictionary) -> Dictionary:
	var rr: Dictionary = EconomySession.from_snapshot_v6(snap.duplicate(true), reg, t6)
	var is_ok: bool = bool(rr.get("ok", false))
	var rh: String = ""
	if is_ok:
		rh = _snap_hash((rr["session"] as RefCounted).snapshot())
	return {
		"ok": is_ok,
		"code": str(rr.get("code", "")),
		"message": str(rr.get("message", "")),
		"error": str(rr.get("error", "")),
		"replayed_snapshot_hash": rh,
		"same": is_ok and rh == _snap_hash(snap),
	}

func _resume_check(snap_y1: Dictionary, days: int, target_hash: String) -> Dictionary:
	var rr: Dictionary = EconomySession.from_snapshot_v6(snap_y1.duplicate(true), reg, t6)
	if not bool(rr.get("ok", false)):
		return {"ok": false, "same": false, "code": str(rr.get("code", "")), "error": str(rr.get("error", "")), "message": str(rr.get("message", "")), "snapshot_hash": "", "days": days}
	var rs: RefCounted = rr["session"]
	var run: Dictionary = rs.run_days(days)
	var sh: String = _snap_hash(rs.snapshot())
	return {
		"ok": bool(run.get("ok", false)),
		"same": bool(run.get("ok", false)) and sh == target_hash,
		"code": str(run.get("code", "")),
		"error": str(run.get("error", "")),
		"message": str(run.get("message", "")),
		"snapshot_hash": sh,
		"days": days,
	}

func _extract_metrics(snap: Dictionary) -> Dictionary:
	var m: Dictionary = {
		"diet": {"months": 0, "sat_min": 1000, "sat_max": -1, "sat_sum": 0, "health_min": 1000, "health_max": -1, "health_sum": 0, "sat_below_80": 0, "health_below_80": 0, "sat_decline": false, "sat_recover": false, "health_decline": false, "health_recover": false, "deficit_months": 0, "deficit_he_sum": 0},
		"livestock": {"months": 0, "labor_shortfall_months": 0, "wool_shortfall_months": 0, "wool_need_sum": 0, "wool_consumed_sum": 0, "wool_shortfall_sum": 0, "wool_added_sum": 0, "dog_points_max": 0, "manure_added_sum": 0, "meat_production_sum": 0, "meat_overflow_sum": 0, "meat_overflow_months": 0, "cattle_bp_max": 0, "bonus_count": 0, "bonus_positive_count": 0, "bonus_zero_count": 0, "bonus_stored_sum": 0, "heads_sha256": "", "final_heads": {}},
		"granary": {"old_fact_count": 0, "v6_fact_count": 0, "spoilage_events": 0, "spoilage_loss_he": 0, "overflow_loss_events": 0, "overflow_loss_he": 0, "relief_refill_events": 0, "relief_refill_he": 0, "relief_shortfall_events": 0, "relief_shortfall_he": 0},
	}
	var d: Dictionary = m["diet"] as Dictionary
	var lb: Dictionary = m["livestock"] as Dictionary
	var gr: Dictionary = m["granary"] as Dictionary
	var old_led: Array = _old_ledger(snap)
	var v6_led: Array = _v6_ledger(snap)
	gr["old_fact_count"] = old_led.size()
	gr["v6_fact_count"] = v6_led.size()
	var prev_sat: Dictionary = {}
	var prev_health: Dictionary = {}
	var down_sat: Dictionary = {}
	var down_health: Dictionary = {}
	var sat_declined: bool = false
	var sat_recovered: bool = false
	var health_declined: bool = false
	var health_recovered: bool = false
	var heads_parts: Array = []
	for fv in v6_led:
		if typeof(fv) != TYPE_DICTIONARY: continue
		var f: Dictionary = fv as Dictionary
		var k: String = str(f.get("kind", ""))
		if k == "diet_month":
			d["months"] = int(d["months"]) + 1
			var rid: String = str(f.get("region_id", ""))
			var sat: int = int(f.get("satiety_after", 0))
			var h: int = int(f.get("diet_health_after", 0))
			d["sat_min"] = mini(int(d["sat_min"]), sat)
			d["sat_max"] = maxi(int(d["sat_max"]), sat)
			d["sat_sum"] = int(d["sat_sum"]) + sat
			d["health_min"] = mini(int(d["health_min"]), h)
			d["health_max"] = maxi(int(d["health_max"]), h)
			d["health_sum"] = int(d["health_sum"]) + h
			if sat < SATIETY_LOW_THRESHOLD: d["sat_below_80"] = int(d["sat_below_80"]) + 1
			if h < HEALTH_LOW_THRESHOLD: d["health_below_80"] = int(d["health_below_80"]) + 1
			if prev_sat.has(rid):
				if sat < int(prev_sat[rid]):
					down_sat[rid] = true
					sat_declined = true
				if down_sat.has(rid) and sat > int(prev_sat[rid]):
					sat_recovered = true
			if prev_health.has(rid):
				if h < int(prev_health[rid]):
					down_health[rid] = true
					health_declined = true
				if down_health.has(rid) and h > int(prev_health[rid]):
					health_recovered = true
			prev_sat[rid] = sat
			prev_health[rid] = h
			var deficit: int = int(f.get("demand_he", 0)) - int(f.get("grain_he", 0)) - int(f.get("meat_eaten_he", 0))
			if deficit > 0:
				d["deficit_months"] = int(d["deficit_months"]) + 1
				d["deficit_he_sum"] = int(d["deficit_he_sum"]) + deficit
		elif k == "livestock_month":
			lb["months"] = int(lb["months"]) + 1
			if bool(f.get("labor_shortfall_flag", false)): lb["labor_shortfall_months"] = int(lb["labor_shortfall_months"]) + 1
			var wshort: int = int(f.get("winter_wool_shortfall_units", 0))
			if wshort > 0: lb["wool_shortfall_months"] = int(lb["wool_shortfall_months"]) + 1
			lb["wool_shortfall_sum"] = int(lb["wool_shortfall_sum"]) + wshort
			lb["wool_need_sum"] = int(lb["wool_need_sum"]) + int(f.get("winter_wool_need_units", 0))
			lb["wool_consumed_sum"] = int(lb["wool_consumed_sum"]) + int(f.get("winter_wool_consumed_units", 0))
			lb["wool_added_sum"] = int(lb["wool_added_sum"]) + int(f.get("wool_added_units", 0))
			lb["manure_added_sum"] = int(lb["manure_added_sum"]) + int(f.get("manure_added_units", 0))
			lb["meat_production_sum"] = int(lb["meat_production_sum"]) + int(f.get("meat_production_he", 0))
			var ov: int = int(f.get("meat_overflow_he", 0))
			lb["meat_overflow_sum"] = int(lb["meat_overflow_sum"]) + ov
			if ov > 0: lb["meat_overflow_months"] = int(lb["meat_overflow_months"]) + 1
			lb["cattle_bp_max"] = maxi(int(lb["cattle_bp_max"]), int(f.get("cattle_harvest_bonus_bp", 0)))
			lb["dog_points_max"] = maxi(int(lb["dog_points_max"]), int(f.get("dog_governance_points", 0)))
			var heads: Dictionary = f.get("heads_snapshot", {}) as Dictionary
			heads_parts.append(_canon(heads))
			(lb["final_heads"] as Dictionary)[str(f.get("region_id", ""))] = heads.duplicate(true)
		elif k == "cattle_bonus_harvest":
			lb["bonus_count"] = int(lb["bonus_count"]) + 1
			var stored: int = int(f.get("stored_he", 0))
			if stored > 0:
				lb["bonus_positive_count"] = int(lb["bonus_positive_count"]) + 1
				lb["bonus_stored_sum"] = int(lb["bonus_stored_sum"]) + stored
			else:
				lb["bonus_zero_count"] = int(lb["bonus_zero_count"]) + 1
	for fv in old_led:
		if typeof(fv) != TYPE_DICTIONARY: continue
		var f: Dictionary = fv as Dictionary
		var k: String = str(f.get("kind", ""))
		if k == "spoilage_loss":
			gr["spoilage_events"] = int(gr["spoilage_events"]) + 1
			gr["spoilage_loss_he"] = int(gr["spoilage_loss_he"]) + int(f.get("total_loss_he", 0))
		elif k == "overflow_loss":
			gr["overflow_loss_events"] = int(gr["overflow_loss_events"]) + 1
			gr["overflow_loss_he"] = int(gr["overflow_loss_he"]) + int(f.get("quantity_he", 0))
		elif k == "relief_refill":
			gr["relief_refill_events"] = int(gr["relief_refill_events"]) + 1
			gr["relief_refill_he"] = int(gr["relief_refill_he"]) + int(f.get("qty_he", 0))
		elif k == "relief_refill_shortfall":
			gr["relief_shortfall_events"] = int(gr["relief_shortfall_events"]) + 1
			gr["relief_shortfall_he"] = int(gr["relief_shortfall_he"]) + int(f.get("shortfall_he", 0))
	d["sat_decline"] = sat_declined
	d["sat_recover"] = sat_recovered
	d["health_decline"] = health_declined
	d["health_recover"] = health_recovered
	if int(d["months"]) > 0:
		d["sat_mean_x10000"] = (int(d["sat_sum"]) * 10000 + int(d["months"]) / 2) / int(d["months"])
		d["health_mean_x10000"] = (int(d["health_sum"]) * 10000 + int(d["months"]) / 2) / int(d["months"])
	else:
		d["sat_mean_x10000"] = 0
		d["health_mean_x10000"] = 0
	lb["heads_sha256"] = _sha("\n".join(heads_parts))
	return m

func _a_case(snap: Dictionary, view: Dictionary, rep: Dictionary) -> Dictionary:
	var out: Dictionary = {"fixture": "校准种子 seed42 / QIN，固定策略至 1080 日；A 仅由 ReportBuilder 只读解释，不调用 ScenarioRunner、不注入天气/RNG/规则", "runner_used": false}
	var hid: int = -1
	var hf: Dictionary = {}
	for fv in _old_ledger(snap):
		if typeof(fv) == TYPE_DICTIONARY and str((fv as Dictionary).get("kind", "")) == "harvest_yield":
			hf = fv as Dictionary
			hid = int(hf.get("fact_id", -1))
			break
	if hf.is_empty():
		out["ok"] = false
		out["error"] = "未找到真实 harvest_yield"
		return out
	var wb: Dictionary = hf.get("yield_breakdown", {}) as Dictionary
	var hinfo: Dictionary = {
		"fact_id": hid,
		"date": hf.get("date", {}),
		"region_id": str(hf.get("region_id", "")),
		"plot_id": str(hf.get("plot_id", "")),
		"crop_id": str(hf.get("crop_id", "")),
		"output_kind": str(hf.get("output_kind", "")),
		"output_units": int(hf.get("output_units", 0)),
		"seed_reserved_he": int(hf.get("seed_reserved_he", 0)),
		"general_stored_he": int(hf.get("general_stored_he", 0)),
		"stored_he": int(hf.get("stored_he", 0)),
		"overflow_loss_he": int(hf.get("overflow_loss_he", 0)),
		"inventory_posting_status": str(hf.get("inventory_posting_status", "")),
		"yield_breakdown": {
			"basis": str(wb.get("basis", "")),
			"crop_id": str(wb.get("crop_id", "")),
			"base_yield_he_per_mu": int(wb.get("base_yield_he_per_mu", 0)),
			"fertility_factor_bp": int(wb.get("fertility_factor_bp", 0)),
			"water_bp": int(wb.get("water_bp", 0)),
			"management_bp": int(wb.get("management_bp", 0)),
			"disaster_bp_remain": int(wb.get("disaster_bp_remain", 0)),
			"injury_bp_total": int(wb.get("injury_bp_total", 0)),
			"injury_bp_by_disaster": wb.get("injury_bp_by_disaster", {}),
			"gross_candidate_he": int(wb.get("gross_candidate_he", 0)),
			"field_harvest_loss_he": int(wb.get("field_harvest_loss_he", 0)),
			"net_harvest_he": int(wb.get("net_harvest_he", 0)),
			"net_output_per_mu": int(wb.get("net_output_per_mu", 0)),
			"factor_loss_total_he": int(wb.get("factor_loss_total_he", 0)),
		},
	}
	out["harvest_fact"] = hinfo
	var r3row: Dictionary = {}
	for rv in (_section(rep, "yield_bridge").get("rows", []) as Array):
		var r: Dictionary = rv as Dictionary
		if int(r.get("fact_id", -1)) == hid:
			r3row = r.duplicate(true)
			break
	out["r3_row"] = r3row
	var store_ids: Array = []
	for fv in _old_ledger(snap):
		if typeof(fv) != TYPE_DICTIONARY: continue
		var sf: Dictionary = fv as Dictionary
		if str(sf.get("kind", "")) == "store" and int(sf.get("source_fact_id", -1)) == hid and str(sf.get("region_id", "")) == str(hf.get("region_id", "")):
			store_ids.append(int(sf.get("fact_id", 0)))
	out["paired_store_fact_ids"] = store_ids
	var r2row: Dictionary = {}
	for rv in (_section(rep, "grain_flow").get("rows", []) as Array):
		var r: Dictionary = rv as Dictionary
		if str(r.get("region_id", "")) == str(hf.get("region_id", "")) and str(r.get("account", "")) == "general" and str(r.get("crop_id", "")) == str(hf.get("crop_id", "")):
			r2row = r
			break
	var r2brief: Dictionary = {}
	var inflow_ids: Array = []
	if not r2row.is_empty():
		for iv in (r2row.get("inflows", []) as Array):
			inflow_ids.append(int((iv as Dictionary).get("fact_id", -1)))
		r2brief = {
			"region_id": str(r2row.get("region_id", "")),
			"account": str(r2row.get("account", "")),
			"crop_id": str(r2row.get("crop_id", "")),
			"opening_he": int(r2row.get("opening_he", 0)),
			"closing_he": int(r2row.get("closing_he", 0)),
			"inflows": r2row.get("inflows", []),
			"outflows_count": (r2row.get("outflows", []) as Array).size(),
			"batch_losses": r2row.get("batch_losses", []),
		}
	out["r2_wheat_row"] = r2brief
	var store_in_r2_ok: bool = store_ids.size() > 0
	for sidv in store_ids:
		if not inflow_ids.has(int(sidv)): store_in_r2_ok = false
	out["paired_store_in_r2_inflows"] = store_in_r2_ok
	var diet_rows: Array = _section(rep, "diet_month").get("rows", []) as Array
	var diet_samples: Array = []
	for rv in diet_rows:
		var r: Dictionary = rv as Dictionary
		if str(r.get("region_id", "")) != "qin_qixi": continue
		var y: int = int(r.get("year", 0))
		var mm: int = int(r.get("month", 0))
		if (y == -770 and (mm == 11 or mm == 12)) or (y == -769 and mm == 1):
			diet_samples.append({
				"year": y, "month": mm, "fact_id": int(r.get("fact_id", 0)),
				"demand_he": int(r.get("demand_he", 0)), "grain_he": int(r.get("grain_he", 0)), "meat_eaten_he": int(r.get("meat_eaten_he", 0)),
				"deficit_he": int(r.get("deficit_he", 0)),
				"satiety_before": int(r.get("satiety_before", -1)), "satiety_after": int(r.get("satiety_after", -1)),
				"diet_health_before": int(r.get("diet_health_before", -1)), "diet_health_after": int(r.get("diet_health_after", -1)),
				"grain_crop_kinds": r.get("grain_crop_kinds", []),
				"low_score_note": str(r.get("low_score_note", "")),
			})
	out["r4_diet_samples"] = diet_samples
	var r8s: Dictionary = _section(rep, "shortage_analysis")
	var findings: Array = r8s.get("findings", []) as Array
	var y_finding: Dictionary = {}
	var d_finding: Dictionary = {}
	for fv in findings:
		var fd: Dictionary = fv as Dictionary
		if y_finding.is_empty() and str(fd.get("source_section", "")) == "yield_bridge" and int(fd.get("fact_id", -1)) == hid:
			y_finding = fd.duplicate(true)
		if d_finding.is_empty() and str(fd.get("source_section", "")) == "diet_month" and str(fd.get("region_id", "")) == "qin_qixi":
			d_finding = fd.duplicate(true)
	out["r8_yield_finding"] = y_finding
	out["r8_diet_finding"] = d_finding
	out["r8_findings_total"] = findings.size()
	out["links"] = {
		"step_1_weather_agronomy_to_yield": "yield_breakdown.water_bp/disaster_bp_remain/injury_bp_total/field_harvest_loss_he -> output_units=%d、net_harvest_he=%d" % [int(hf.get("output_units", 0)), int(wb.get("net_harvest_he", 0))],
		"step_2_yield_to_granary": "真实 harvest_yield#%d -> 配对旧 store#%s -> R3 fact_id=%d / R2 general-%s 入账流水" % [hid, JSON.stringify(store_ids), int(r3row.get("fact_id", -1)), str(hf.get("crop_id", ""))],
		"step_3_granary_to_diet": "旧粮仓入账/支取事实 -> v6 diet_month（样本月 %d 个）-> satiety/diet_health 与 R8 findings；不归因死亡/逃荒/疾病" % diet_samples.size(),
	}
	var cond_ok: bool = int(wb.get("water_bp", 10000)) < 10000 and int(wb.get("disaster_bp_remain", 10000)) < 10000 and int(wb.get("injury_bp_total", 0)) > 0 and int(wb.get("field_harvest_loss_he", 0)) > 0
	var r3_ok: bool = not r3row.is_empty() and int(r3row.get("fact_id", -1)) == hid and int(r3row.get("output_units", -1)) == int(hf.get("output_units", -2)) and int(r3row.get("seed_reserved_he", -1)) == int(hf.get("seed_reserved_he", -2))
	var r4_link_ok: bool = diet_samples.size() > 0 and not y_finding.is_empty() and not d_finding.is_empty() and not r2brief.is_empty()
	out["assertions"] = {
		"weather_agronomy_penalty_fields_present": cond_ok,
		"r3_row_matches_harvest_fact": r3_ok,
		"paired_store_matches_r2_inflows": store_in_r2_ok,
		"r8_yield_finding_matches_harvest": not y_finding.is_empty() and int(y_finding.get("fact_id", -1)) == hid,
		"diet_rows_and_r8_diet_finding_present": r4_link_ok,
		"report_source_actual": str(rep.get("source", "")) == "actual",
		"no_banned_legacy_keys": _find_banned(rep).is_empty(),
	}
	var all_ok: bool = cond_ok and r3_ok and store_in_r2_ok and (not y_finding.is_empty()) and int(y_finding.get("fact_id", -1)) == hid and r4_link_ok and str(rep.get("source", "")) == "actual" and _find_banned(rep).is_empty()
	out["ok"] = all_ok
	return out

func _run_entry(nation: String, seedv: int) -> Dictionary:
	var t0: int = Time.get_ticks_msec()
	var entry: Dictionary = {"nation": nation, "seed": seedv, "role": ("calibration" if CALIBRATION_SEEDS.has(seedv) else "validation"), "rid0": str(RID0[nation]), "ok": false, "failures": [], "tables_hash": h6}
	var base: Dictionary = _run_policy(seedv, nation)
	entry["baseline_ms"] = int(base.get("elapsed_ms", 0))
	if not bool(base.get("ok", false)):
		entry["failures"] = base.get("failures", [])
		entry["entry_ms"] = Time.get_ticks_msec() - t0
		return entry
	var failures: Array = []
	var snap1: Dictionary = base["snap_y1"] as Dictionary
	var snap2: Dictionary = base["snap_y2"] as Dictionary
	var snap3: Dictionary = base["snap_y3"] as Dictionary
	var view3: Dictionary = base["view_y3"] as Dictionary
	var final_hash: String = _snap_hash(snap3)
	entry["clock_final"] = _clock_brief(base["clock_y3"] as Dictionary)
	entry["final_snapshot_hash"] = final_hash
	entry["final_snapshot_canonical_bytes"] = _canon(snap3).to_utf8_buffer().size()
	var snaps: Array = []
	var pairs: Array = [["after_360d", snap1, base["clock_y1"]], ["after_720d", snap2, base["clock_y2"]], ["after_1080d", snap3, base["clock_y3"]]]
	for pv in pairs:
		var pair: Array = pv as Array
		var snap: Dictionary = pair[1] as Dictionary
		var rc: Dictionary = _replay_check(snap)
		var rec: Dictionary = {
			"label": str(pair[0]), "clock": _clock_brief(pair[2] as Dictionary),
			"snapshot_hash": _snap_hash(snap),
			"replay_ok": bool(rc.get("ok", false)), "replay_same": bool(rc.get("same", false)),
			"replay_code": str(rc.get("code", "")), "replay_error": str(rc.get("error", "")),
			"replay_message": str(rc.get("message", "")), "replayed_snapshot_hash": str(rc.get("replayed_snapshot_hash", "")),
		}
		snaps.append(rec)
		if not bool(rc.get("ok", false)) or not bool(rc.get("same", false)):
			failures.append("边界 %s from_snapshot_v6 失败/不一致：%s" % [str(pair[0]), JSON.stringify(rec)])
	entry["snapshots"] = snaps
	var resume: Dictionary = _resume_check(snap1, 720, final_hash)
	entry["resume_from_after_360d"] = resume
	if not bool(resume.get("ok", false)) or not bool(resume.get("same", false)):
		failures.append("首年末快照续跑 720 日失败/不一致：" + JSON.stringify(resume))
	var rerun: Dictionary = _run_policy(seedv, nation)
	var rerun_hash: String = ""
	if bool(rerun.get("ok", false)):
		rerun_hash = _snap_hash((rerun["session"] as RefCounted).snapshot())
	entry["rerun"] = {"ok": bool(rerun.get("ok", false)), "elapsed_ms": int(rerun.get("elapsed_ms", 0)), "snapshot_hash": rerun_hash, "same": bool(rerun.get("ok", false)) and rerun_hash == final_hash, "failures": rerun.get("failures", [])}
	if not bool(rerun.get("ok", false)) or rerun_hash != final_hash:
		failures.append("同输入独立重跑失败/终态不一致")
	var metrics: Dictionary = _extract_metrics(snap3)
	entry["metrics"] = metrics
	var to_ym: String = _ym_key(base["clock_y3"] as Dictionary)
	var scope: Dictionary = {"kind": "nation", "from_ym": "-770-01", "to_ym": to_ym}
	var snap_before: String = _canon(snap3)
	var view_before: String = _canon(view3)
	var br: Dictionary = ReportBuilder.build(snap3, view3, scope, "actual")
	if not bool(br.get("ok", false)):
		entry["report"] = {"ok": false, "code": str(br.get("code", "")), "field_path": str(br.get("field_path", "")), "message": str(br.get("message", "")), "error": str(br.get("error", ""))}
		failures.append("ReportBuilder.build 失败：" + JSON.stringify(entry["report"]))
	else:
		var rep: Dictionary = br["report"] as Dictionary
		var rb: Dictionary = _report_brief(rep)
		rb["ok"] = true
		rb["expected_status_ok"] = _report_status_ok(rb["statuses"] as Dictionary)
		rb["read_only_snapshot_unchanged"] = _canon(snap3) == snap_before
		rb["read_only_view_unchanged"] = _canon(view3) == view_before
		rb["relief_label_ok"] = str(rb.get("relief_refill_label", "")) == "岁末未保护补粮"
		rb["tables_hash_ok"] = str(rb.get("tables_hash", "")) == h6
		rb["source_actual"] = str(rb.get("source", "")) == "actual"
		rb["schema_version_ok"] = int(rb.get("schema_version", 0)) == 6
		entry["report"] = rb
		if not bool(rb["expected_status_ok"]) or not (rb["banned_keys_found"] as Array).is_empty() or not bool(rb["read_only_snapshot_unchanged"]) or not bool(rb["read_only_view_unchanged"]) or not bool(rb["relief_label_ok"]) or not bool(rb["tables_hash_ok"]) or not bool(rb["source_actual"]) or not bool(rb["schema_version_ok"]):
			failures.append("报告自检失败：" + JSON.stringify(rb))
		if nation == "QIN" and seedv == 42:
			entry["a_read_only"] = _a_case(snap3, view3, rep)
			if not bool((entry["a_read_only"] as Dictionary).get("ok", false)):
				failures.append("AC-11 A 只读解释样例断言失败：" + JSON.stringify(entry["a_read_only"]))
	entry["failures"] = failures
	entry["ok"] = failures.is_empty()
	entry["entry_ms"] = Time.get_ticks_msec() - t0
	return entry

func _diff_sections(control: Dictionary, experiment: Dictionary) -> Array:
	var out: Array = []
	for k in SECTION_KEYS:
		if _canon(_section(control, k)) != _canon(_section(experiment, k)):
			out.append(k)
	return out

func _runner_brief(res: Dictionary, subject_unchanged: bool) -> Dictionary:
	if not bool(res.get("ok", false)):
		return {"ok": false, "code": str(res.get("code", "")), "stage": str(res.get("stage", "")), "message": str(res.get("message", "")), "error": str(res.get("error", "")), "subject_unchanged": subject_unchanged}
	var out: Dictionary = {
		"ok": true,
		"experiment_id": str(res.get("experiment_id", "")),
		"validation": str(res.get("validation", "")),
		"original_hash": str(res.get("original_hash", "")),
		"control_hash": str(res.get("control_hash", "")),
		"experiment_hash": str(res.get("experiment_hash", "")),
		"horizon_days": int(res.get("horizon_days", 0)),
		"steps": res.get("steps", []),
		"control_report": _report_brief(res.get("control_report", {}) as Dictionary),
		"experiment_report": _report_brief(res.get("experiment_report", {}) as Dictionary),
		"subject_unchanged": subject_unchanged,
	}
	out["diff_sections"] = _diff_sections(res.get("control_report", {}) as Dictionary, res.get("experiment_report", {}) as Dictionary)
	return out

func _runner_good(rr: Dictionary, want_orig: String) -> bool:
	if not bool(rr.get("ok", false)): return false
	if str(rr.get("validation", "")) != "from_snapshot_v6": return false
	if str(rr.get("original_hash", "")) != want_orig: return false
	var cr: Dictionary = rr.get("control_report", {}) as Dictionary
	var er: Dictionary = rr.get("experiment_report", {}) as Dictionary
	if str(cr.get("source", "")) != "scenario" or str(er.get("source", "")) != "scenario": return false
	if (rr.get("steps", []) as Array).size() != 1: return false
	var st: Dictionary = (rr.get("steps", []) as Array)[0] as Dictionary
	if not bool(st.get("result_ok", false)): return false
	if (st.get("fact_ids_added", []) as Array).size() < 1: return false
	if str(rr.get("control_hash", "")) == str(rr.get("experiment_hash", "")): return false
	if _diff_sections(cr, er).is_empty(): return false
	return true

func _run_runners() -> Dictionary:
	var out: Dictionary = {"ok": false, "cases": {}, "failures": []}
	var failures: Array = out["failures"] as Array
	var cr: Dictionary = EconomySession.create_v6(42, clock, reg, "QIN", t6, {})
	if not bool(cr.get("ok", false)):
		failures.append("create_v6 失败：" + _step_error(cr))
		return out
	var sb: RefCounted = cr["session"]
	var r29: Dictionary = sb.run_days(29)
	if not bool(r29.get("ok", false)):
		failures.append("run_days(29) 失败：" + _step_error(r29))
		return out
	var snap30: Dictionary = sb.snapshot()
	var view30: Dictionary = sb.economy_report_view()
	var hash30: String = _snap_hash(snap30)
	var c30_before: String = _canon(snap30)
	var v30_before: String = _canon(view30)
	var scope_ab: Dictionary = {"kind": "nation", "from_ym": "-770-01", "to_ym": "-770-02"}
	var res_b: Dictionary = ScenarioRunner.run_v6(snap30, view30, [{"op": "economy_request", "args": {"kind": "set_fallow", "region_id": "qin_qixi", "plot_id": "qin_qixi_p01"}}], 30, scope_ab)
	var res_c: Dictionary = ScenarioRunner.run_v6(snap30, view30, [{"op": "economy_request", "args": {"kind": "set_livestock", "region_id": "qin_qixi", "animal": "pig", "count": 20}}], 30, scope_ab)
	var unchanged_bc: bool = _canon(snap30) == c30_before and _canon(view30) == v30_before
	var r30: Dictionary = sb.run_days(1)
	if not bool(r30.get("ok", false)):
		failures.append("run_days(1) 失败：" + _step_error(r30))
		return out
	var snap_m1: Dictionary = sb.snapshot()
	var view_m1: Dictionary = sb.economy_report_view()
	var hash_m1: String = _snap_hash(snap_m1)
	var cm1_before: String = _canon(snap_m1)
	var vm1_before: String = _canon(view_m1)
	var res_d: Dictionary = ScenarioRunner.run_v6(snap_m1, view_m1, [{"op": "economy_request", "args": {"kind": "sow", "region_id": "qin_qixi", "plot_id": "qin_qixi_p01", "crop_id": "millet", "area_mu": 1}}], 30, {"kind": "nation", "from_ym": "-770-02", "to_ym": "-770-03"})
	var unchanged_d: bool = _canon(snap_m1) == cm1_before and _canon(view_m1) == vm1_before
	out["fixture"] = {
		"base": "seed42/QIN create_v6",
		"snapshot_for_B_C": "run_days(29) 后可信快照（时钟 -770-01-30）",
		"snapshot_for_D": "同会话再 run_days(1)（时钟 -770-02-01）",
		"b_c_snapshot_hash": hash30, "d_snapshot_hash": hash_m1,
		"subject_unchanged_after_bc": unchanged_bc, "subject_unchanged_after_d": unchanged_d,
		"reports_source": "scenario（B/C/D 各自由 ScenarioRunner.run_v6 生成控制/实验两份报告）",
	}
	if not unchanged_bc: failures.append("Runner B/C 后原快照或视图发生变化")
	if not unchanged_d: failures.append("Runner D 后原快照或视图发生变化")
	out["cases"]["b_set_fallow"] = _runner_brief(res_b, unchanged_bc)
	out["cases"]["c_set_livestock"] = _runner_brief(res_c, unchanged_bc)
	out["cases"]["d_sow"] = _runner_brief(res_d, unchanged_d)
	var good_b: bool = _runner_good(res_b, hash30) and unchanged_bc
	var good_c: bool = _runner_good(res_c, hash30) and unchanged_bc
	var good_d: bool = _runner_good(res_d, hash_m1) and unchanged_d
	out["checks"] = {"b_set_fallow": good_b, "c_set_livestock": good_c, "d_sow": good_d}
	if not good_b: failures.append("Runner B 校验失败")
	if not good_c: failures.append("Runner C 校验失败")
	if not good_d: failures.append("Runner D 校验失败")
	out["ok"] = failures.is_empty()
	return out

func _parse_suite_result(txt: String) -> Dictionary:
	# 子进程经 --log-file 写 UTF-8 原始日志（避免 OS.execute 管道在中文 Windows 上按 GBK 转码；先直接文件读取再解析）。
	var patterns: Array = ["passed=([0-9]+) failed=([0-9]+)", "合计：([0-9]+) 通过，([0-9]+) 失败", "passed=([0-9]+)[^0-9]+failed=([0-9]+)"]
	for pv in patterns:
		var re: RegEx = RegEx.create_from_string(str(pv))
		var ms: Array = re.search_all(txt)
		if ms.size() > 0:
			var m: RegExMatch = ms[ms.size() - 1] as RegExMatch
			return {"passed": int(m.get_string(1)), "failed": int(m.get_string(2)), "result_line": m.get_string(0)}
	var ls: PackedStringArray = txt.split("\n")
	for i in range(ls.size() - 1, -1, -1):
		var line: String = ls[i].strip_edges()
		if line == "" or not line.begins_with("=="):
			continue
		var nr: RegEx = RegEx.create_from_string("[0-9]+")
		var nums: Array = nr.search_all(line)
		if nums.size() >= 2:
			var p: int = int((nums[nums.size() - 2] as RegExMatch).get_string(0))
			var f: int = int((nums[nums.size() - 1] as RegExMatch).get_string(0))
			return {"passed": p, "failed": f, "result_line": "passed=%d failed=%d" % [p, f]}
	return {"passed": -1, "failed": -1, "result_line": ""}

func _run_suites(evidence_dir: String) -> Dictionary:
	var out: Dictionary = {"ok": false, "executable": OS.get_executable_path(), "suites": [], "total_passed": 0, "total_failed": 0, "expected_total_passed": 0, "expected_mismatches": 0}
	var runs: Array = out["suites"] as Array
	var total_p: int = 0
	var total_f: int = 0
	var expected_total: int = 0
	var mismatches: int = 0
	var all_good: bool = true
	for ev in SUITES:
		expected_total += int(SUITE_EXPECTED.get(str(ev), -1))
	for sv in SUITES:
		var suite_name: String = str(sv)
		print("  .. 运行套件 ", suite_name)
		var t0: int = Time.get_ticks_msec()
		# 每次调用/每个套件唯一临时日志：并发运行另一 capture 时不会串读日志。
		var tmp_log: String = ProjectSettings.globalize_path("user://w3_09_suite_tmp_%d_%d_%d.log" % [OS.get_process_id(), Time.get_ticks_usec(), runs.size()])
		if FileAccess.file_exists(tmp_log):
			DirAccess.remove_absolute(tmp_log)
		var args: PackedStringArray = PackedStringArray(["--headless", "--path", ProjectSettings.globalize_path("res://"), "--script", "res://tests/" + suite_name, "--log-file", tmp_log])
		var output: Array = []
		var code: int = int(OS.execute(OS.get_executable_path(), args, output, true))
		var txt: String = ""
		var loaded_log: bool = false
		if FileAccess.file_exists(tmp_log):
			var lf: FileAccess = FileAccess.open(tmp_log, FileAccess.READ)
			if lf != null:
				txt = lf.get_as_text()
				lf.close()
				loaded_log = true
			# 无论读取是否成功都在此处清理本次唯一临时日志。
			DirAccess.remove_absolute(tmp_log)
		if not loaded_log:
			for lv in output:
				txt += str(lv) + "\n"
		var parsed: Dictionary = _parse_suite_result(txt)
		var ps: int = int(parsed.get("passed", -1))
		var fs: int = int(parsed.get("failed", -1))
		var expected_ps: int = int(SUITE_EXPECTED.get(suite_name, -1))
		var exact_ok: bool = expected_ps > 0 and code == 0 and fs == 0 and ps == expected_ps
		var rec: Dictionary = {"script": "tests/" + suite_name, "exit_code": code, "passed": ps, "failed": fs, "expected_passed": expected_ps, "expected_ok": exact_ok, "result_line": str(parsed.get("result_line", "")), "output_sha256": _sha(txt), "output_bytes": txt.to_utf8_buffer().size(), "elapsed_ms": Time.get_ticks_msec() - t0}
		runs.append(rec)
		if not exact_ok:
			all_good = false
			mismatches += 1
			print("     FAIL  exit=%d passed=%d failed=%d expected_passed=%d" % [code, ps, fs, expected_ps])
		else:
			print("     exit=%d passed=%d failed=%d expected=%d OK" % [code, ps, fs, expected_ps])
		if ps > 0: total_p += ps
		if fs > 0: total_f += fs
		if suite_name == "run_w3_09_tests.gd":
			var tf: FileAccess = FileAccess.open(evidence_dir.path_join("w3_09_test_output.txt"), FileAccess.WRITE)
			if tf == null:
				all_good = false
				print("  FAIL  无法写 w3_09_test_output.txt")
			else:
				tf.store_string(txt)
				tf.close()
	if total_p != expected_total:
		all_good = false
		print("  FAIL  16 套合计 passed=%d 不等于预期合计 %d" % [total_p, expected_total])
	out["ok"] = all_good
	out["total_passed"] = total_p
	out["total_failed"] = total_f
	out["expected_total_passed"] = expected_total
	out["expected_mismatches"] = mismatches
	return out

func _slim_sig(metrics: Dictionary) -> Dictionary:
	var d: Dictionary = metrics["diet"] as Dictionary
	var lb: Dictionary = metrics["livestock"] as Dictionary
	var gr: Dictionary = metrics["granary"] as Dictionary
	return {
		"sat_sum": int(d.get("sat_sum", 0)), "health_sum": int(d.get("health_sum", 0)),
		"deficit_he_sum": int(d.get("deficit_he_sum", 0)),
		"meat_production_sum": int(lb.get("meat_production_sum", 0)), "meat_overflow_sum": int(lb.get("meat_overflow_sum", 0)),
		"wool_shortfall_sum": int(lb.get("wool_shortfall_sum", 0)), "bonus_stored_sum": int(lb.get("bonus_stored_sum", 0)),
		"spoilage_loss_he": int(gr.get("spoilage_loss_he", 0)), "relief_refill_he": int(gr.get("relief_refill_he", 0)),
		"relief_shortfall_he": int(gr.get("relief_shortfall_he", 0)),
		"heads_sha256": str(lb.get("heads_sha256", "")),
	}

func _agg_slim(entries: Array) -> Dictionary:
	var acc: Dictionary = {"sat_sum": 0, "health_sum": 0, "deficit_he_sum": 0, "meat_production_sum": 0, "meat_overflow_sum": 0, "wool_shortfall_sum": 0, "bonus_stored_sum": 0, "spoilage_loss_he": 0, "relief_refill_he": 0, "relief_shortfall_he": 0}
	var heads: Array = []
	for ev in entries:
		var e: Dictionary = ev as Dictionary
		var s: Dictionary = _slim_sig(e["metrics"] as Dictionary)
		for k in acc.keys():
			acc[k] = int(acc[k]) + int(s.get(k, 0))
		heads.append(str(s.get("heads_sha256", "")))
	heads.sort()
	acc["heads_joined_sha256"] = _sha("\n".join(heads))
	return acc

func _distinct_count(arr: Array) -> int:
	var seen: Dictionary = {}
	for v in arr: seen[str(v)] = true
	return seen.size()

func _run() -> void:
	print("== W3-09 不变量与回归测试证据采集 ==")
	var l4: Dictionary = EconomyLoader.load_tables_v4()
	var l6: Dictionary = EconomyLoader.load_tables_v6()
	var l7: Dictionary = EconomyLoader.load_tables_v7()
	if not bool(l4.get("ok", false)) or not bool(l6.get("ok", false)) or not bool(l7.get("ok", false)):
		print("  FAIL  表加载失败"); quit(1); return
	t4 = l4["tables"] as Dictionary
	t6 = l6["tables"] as Dictionary
	t7 = l7["tables"] as Dictionary
	clock = DataCatalog.load_clock_config()["data"] as Dictionary
	reg = DataCatalog.load_state_registry()["data"] as Dictionary
	h4 = EconomyLoader.hash_tables_v4(t4)
	h6 = EconomyLoader.hash_tables_v6(t6)
	h7 = EconomyLoader.hash_tables_v7(t7)
	hww = EconomyLoader.hash_tables_waterworks(t7)
	h7v6 = EconomyLoader.hash_tables_v6(t7)
	var dir_path: String = ProjectSettings.globalize_path("res://docs/W3_经济核心A_人地粮畜/evidence")
	DirAccess.make_dir_recursive_absolute(dir_path)
	var out: Dictionary = {
		"generated_on": Time.get_date_string_from_system(true),
		"suite": "W3-09 不变量与回归测试",
		"authority": "由 tests/capture_w3_09_evidence.gd 实际运行 v6 规则层、from_snapshot_v6、ReportBuilder、ScenarioRunner 与全部 16 套 run_*_tests.gd 后写入；所有数值/哈希/耗时来自本次实际运行，不预填、不手工改原始日志。开发自测证据，不代表独立 QA PASS 或用户验收。",
		"table_hashes": {"v4": h4, "v6": h6, "v7_complete": h7, "v7_waterworks": hww, "v7_v6_subset": h7v6},
		"frozen_policy": {
			"description": "四国×8 固定种子各 1080 日；实现后、验证种子采集前冻结的固定合法决策脚本：开局 -770-01-01 对第一城公开 set_livestock(sheep=0, pig=60)；第 330 日后仅 QIN 对 qin_qixi_p02 公开 harvest；其余按自然规则运行，不调用私有阶段、不改 rules/RNG/tables。",
			"actions": [
				{"op": "economy_request", "args": {"kind": "set_livestock", "region_id": "<该国第一城>", "animal": "sheep", "count": 0}, "when": "开局 -770-01-01"},
				{"op": "economy_request", "args": {"kind": "set_livestock", "region_id": "<该国第一城>", "animal": "pig", "count": 60}, "when": "开局 -770-01-01"},
				{"op": "economy_request", "args": {"kind": "harvest", "region_id": "qin_qixi", "plot_id": "qin_qixi_p02"}, "when": "run_days(330) 后，仅 QIN 一次"},
			],
			"segments_days": [330, 30, 360, 360],
			"total_days": 1080,
			"annual_snapshots_at_days": [360, 720, 1080],
			"report_scope": {"kind": "nation", "from_ym": "-770-01", "to_ym": "终态快照时钟月（本次 -767-01）"},
		},
		"ac11_thresholds": {
			"satiety_low_threshold": SATIETY_LOW_THRESHOLD,
			"diet_health_low_threshold": HEALTH_LOW_THRESHOLD,
			"max_baseline_run_ms": MAX_BASELINE_MS,
			"max_entry_ms": MAX_ENTRY_MS,
			"max_total_matrix_ms": MAX_TOTAL_MATRIX_MS,
			"note": "阈值在实现写定后、本次采集前冻结；仅用于开发自测证据，实际耗时同时记录于各条目，不构成独立 QA 验收。",
		},
	}
	var matrix_t0: int = Time.get_ticks_msec()
	var entries: Array = []
	var a_case_from_matrix: Dictionary = {}
	for natv in NATIONS:
		var nat: String = str(natv)
		for seedv in SEEDS:
			var e: Dictionary = _run_entry(nat, int(seedv))
			entries.append(e)
			ck("矩阵 %s/seed=%d：1080日/三边界重演/续跑/独立重跑/报告" % [nat, int(seedv)], bool(e.get("ok", false)), JSON.stringify(e.get("failures", [])))
			if bool(e.get("ok", false)):
				print("     ok ms=%d ledger old=%d v6=%d deficits=%d sat_min=%d health_min=%d meat_prod=%d spoil=%d relief=%d" % [int(e["entry_ms"]), int((e["metrics"]["granary"] as Dictionary)["old_fact_count"]), int((e["metrics"]["granary"] as Dictionary)["v6_fact_count"]), int((e["metrics"]["diet"] as Dictionary)["deficit_months"]), int((e["metrics"]["diet"] as Dictionary)["sat_min"]), int((e["metrics"]["diet"] as Dictionary)["health_min"]), int((e["metrics"]["livestock"] as Dictionary)["meat_production_sum"]), int((e["metrics"]["granary"] as Dictionary)["spoilage_loss_he"]), int((e["metrics"]["granary"] as Dictionary)["relief_refill_he"])])
			if nat == "QIN" and int(seedv) == 42 and e.has("a_read_only"):
				a_case_from_matrix = e["a_read_only"] as Dictionary
	var total_matrix_ms: int = Time.get_ticks_msec() - matrix_t0
	out["matrix_total_ms"] = total_matrix_ms
	out["matrix"] = entries
	# ---------- 汇总/AC-11 判据 ----------
	var n_ok: int = 0
	var replay_all_ok: bool = true
	var replay_all_same: bool = true
	var resume_all_same: bool = true
	var rerun_all_same: bool = true
	var reports_all_ok: bool = true
	var reports_all_expected: bool = true
	var reports_banned_any: bool = false
	var labels_all_ok: bool = true
	var baseline_max: int = 0
	var baseline_min: int = -1
	var entry_max: int = 0
	var entry_min: int = -1
	var sat_decline_runs: int = 0
	var sat_recover_runs: int = 0
	var health_decline_runs: int = 0
	var health_recover_runs: int = 0
	var sat_min_all: int = 1000
	var sat_max_all: int = -1
	var health_min_all: int = 1000
	var health_max_all: int = -1
	var sat_below_total: int = 0
	var health_below_total: int = 0
	var deficit_months_total: int = 0
	var deficit_he_total: int = 0
	var meat_prod_runs: int = 0
	var meat_prod_total: int = 0
	var overflow_runs: int = 0
	var overflow_months_total: int = 0
	var overflow_he_total: int = 0
	var wool_short_runs: int = 0
	var wool_short_units_total: int = 0
	var labor_short_runs: int = 0
	var labor_short_months_total: int = 0
	var bonus_positive_total: int = 0
	var bonus_zero_total: int = 0
	var bonus_stored_total: int = 0
	var spoil_runs: int = 0
	var spoil_events_total: int = 0
	var spoil_he_total: int = 0
	var old_overflow_runs: int = 0
	var old_overflow_events_total: int = 0
	var old_overflow_he_total: int = 0
	var relief_runs: int = 0
	var relief_events_total: int = 0
	var relief_he_total: int = 0
	var relief_shortfall_runs: int = 0
	var relief_shortfall_he_total: int = 0
	var run_sigs: Array = []
	var head_sigs: Array = []
	var meat_prod_sums: Array = []
	var final_heads_sigs: Array = []
	var json_shas: Array = []
	for ev in entries:
		var e: Dictionary = ev as Dictionary
		if not bool(e.get("ok", false)): continue
		n_ok += 1
		for sv in (e["snapshots"] as Array):
			var sr: Dictionary = sv as Dictionary
			if not bool(sr.get("replay_ok", false)): replay_all_ok = false
			if not bool(sr.get("replay_same", false)): replay_all_same = false
		if not bool((e["resume_from_after_360d"] as Dictionary).get("same", false)): resume_all_same = false
		if not bool((e["rerun"] as Dictionary).get("same", false)): rerun_all_same = false
		var rb: Dictionary = e["report"] as Dictionary
		if not bool(rb.get("ok", false)): reports_all_ok = false
		if not bool(rb.get("expected_status_ok", false)): reports_all_expected = false
		if not (rb.get("banned_keys_found", []) as Array).is_empty(): reports_banned_any = true
		if not bool(rb.get("relief_label_ok", false)): labels_all_ok = false
		json_shas.append(str(rb.get("report_json_sha256", "")))
		var bms: int = int(e.get("baseline_ms", 0))
		var ems: int = int(e.get("entry_ms", 0))
		if bms > baseline_max: baseline_max = bms
		if baseline_min < 0 or bms < baseline_min: baseline_min = bms
		if ems > entry_max: entry_max = ems
		if entry_min < 0 or ems < entry_min: entry_min = ems
		var m: Dictionary = e["metrics"] as Dictionary
		var d: Dictionary = m["diet"] as Dictionary
		var lb: Dictionary = m["livestock"] as Dictionary
		var gr: Dictionary = m["granary"] as Dictionary
		if bool(d.get("sat_decline", false)): sat_decline_runs += 1
		if bool(d.get("sat_recover", false)): sat_recover_runs += 1
		if bool(d.get("health_decline", false)): health_decline_runs += 1
		if bool(d.get("health_recover", false)): health_recover_runs += 1
		sat_min_all = mini(sat_min_all, int(d.get("sat_min", 1000)))
		sat_max_all = maxi(sat_max_all, int(d.get("sat_max", -1)))
		health_min_all = mini(health_min_all, int(d.get("health_min", 1000)))
		health_max_all = maxi(health_max_all, int(d.get("health_max", -1)))
		sat_below_total += int(d.get("sat_below_80", 0))
		health_below_total += int(d.get("health_below_80", 0))
		deficit_months_total += int(d.get("deficit_months", 0))
		deficit_he_total += int(d.get("deficit_he_sum", 0))
		var mp: int = int(lb.get("meat_production_sum", 0))
		if mp > 0: meat_prod_runs += 1
		meat_prod_total += mp
		meat_prod_sums.append(mp)
		var ovm: int = int(lb.get("meat_overflow_months", 0))
		if ovm > 0: overflow_runs += 1
		overflow_months_total += ovm
		overflow_he_total += int(lb.get("meat_overflow_sum", 0))
		if int(lb.get("wool_shortfall_months", 0)) > 0: wool_short_runs += 1
		wool_short_units_total += int(lb.get("wool_shortfall_sum", 0))
		if int(lb.get("labor_shortfall_months", 0)) > 0: labor_short_runs += 1
		labor_short_months_total += int(lb.get("labor_shortfall_months", 0))
		bonus_positive_total += int(lb.get("bonus_positive_count", 0))
		bonus_zero_total += int(lb.get("bonus_zero_count", 0))
		bonus_stored_total += int(lb.get("bonus_stored_sum", 0))
		if int(gr.get("spoilage_events", 0)) > 0: spoil_runs += 1
		spoil_events_total += int(gr.get("spoilage_events", 0))
		spoil_he_total += int(gr.get("spoilage_loss_he", 0))
		if int(gr.get("overflow_loss_events", 0)) > 0: old_overflow_runs += 1
		old_overflow_events_total += int(gr.get("overflow_loss_events", 0))
		old_overflow_he_total += int(gr.get("overflow_loss_he", 0))
		if int(gr.get("relief_refill_events", 0)) > 0: relief_runs += 1
		relief_events_total += int(gr.get("relief_refill_events", 0))
		relief_he_total += int(gr.get("relief_refill_he", 0))
		if int(gr.get("relief_shortfall_events", 0)) > 0: relief_shortfall_runs += 1
		relief_shortfall_he_total += int(gr.get("relief_shortfall_he", 0))
		run_sigs.append(_canon(_slim_sig(m)))
		head_sigs.append(str(lb.get("heads_sha256", "")))
		final_heads_sigs.append(_canon(lb.get("final_heads", {})))
	var country_sigs: Array = []
	for natv2 in NATIONS:
		var subset: Array = []
		for ev2 in entries:
			var e2: Dictionary = ev2 as Dictionary
			if bool(e2.get("ok", false)) and str(e2.get("nation", "")) == str(natv2): subset.append(e2)
		country_sigs.append(_canon(_agg_slim(subset)))
	var val_seed_sigs: Array = []
	for sv2 in VALIDATION_SEEDS:
		var subset2: Array = []
		for ev3 in entries:
			var e3: Dictionary = ev3 as Dictionary
			if bool(e3.get("ok", false)) and int(e3.get("seed", 0)) == int(sv2): subset2.append(e3)
		val_seed_sigs.append(_canon(_agg_slim(subset2)))
	var cal_seed_sigs: Array = []
	for sv3 in CALIBRATION_SEEDS:
		var subset3: Array = []
		for ev4 in entries:
			var e4: Dictionary = ev4 as Dictionary
			if bool(e4.get("ok", false)) and int(e4.get("seed", 0)) == int(sv3): subset3.append(e4)
		cal_seed_sigs.append(_canon(_agg_slim(subset3)))
	var thresholds_ok: bool = baseline_max <= MAX_BASELINE_MS and entry_max <= MAX_ENTRY_MS and total_matrix_ms <= MAX_TOTAL_MATRIX_MS
	var matrix_all_green: bool = n_ok == 32 and replay_all_ok and replay_all_same and resume_all_same and rerun_all_same and reports_all_ok and reports_all_expected and not reports_banned_any and labels_all_ok
	var diet_diversity: bool = sat_min_all < sat_max_all and health_min_all < health_max_all and sat_decline_runs > 0 and sat_recover_runs > 0 and health_decline_runs > 0 and health_recover_runs > 0
	var livestock_positive: bool = meat_prod_total > 0 and (meat_prod_runs > 0 or overflow_runs > 0 or bonus_positive_total > 0)
	var livestock_short_and_overflow: bool = (wool_short_runs > 0 or labor_short_runs > 0) and (overflow_runs > 0 or bonus_zero_total > 0)
	var livestock_variation: bool = _distinct_count(head_sigs) > 1 and _distinct_count(final_heads_sigs) > 1 and _distinct_count(meat_prod_sums) > 1
	var granary_nontrivial: bool = spoil_runs > 0 and spoil_he_total > 0 and (spoil_runs > 0 or old_overflow_runs > 0 or relief_runs > 0 or relief_shortfall_runs > 0 or deficit_he_total > 0)
	var cross_variation: bool = _distinct_count(run_sigs) > 1 and _distinct_count(country_sigs) > 1 and _distinct_count(val_seed_sigs) > 1 and _distinct_count(cal_seed_sigs) > 1
	var runners: Dictionary = _run_runners()
	out["runners"] = runners
	ck("AC-11 Runner B/C/D 三例：真实公开请求、原快照不变、报告有语义差异", bool(runners.get("ok", false)), JSON.stringify(runners.get("failures", [])))
	var a_ok: bool = bool(a_case_from_matrix.get("ok", false))
	out["ac11"] = {
		"a_read_only_explanation": a_case_from_matrix,
		"b_set_fallow": (runners.get("cases", {}) as Dictionary).get("b_set_fallow", {}),
		"c_set_livestock": (runners.get("cases", {}) as Dictionary).get("c_set_livestock", {}),
		"d_sow": (runners.get("cases", {}) as Dictionary).get("d_sow", {}),
		"metrics_summary": {
			"runs_ok": n_ok, "runs_total": 32,
			"baseline_ms_min": baseline_min, "baseline_ms_max": baseline_max,
			"entry_ms_min": entry_min, "entry_ms_max": entry_max, "matrix_total_ms": total_matrix_ms,
			"diet": {"sat_min": sat_min_all, "sat_max": sat_max_all, "health_min": health_min_all, "health_max": health_max_all, "sat_below_%d_months" % SATIETY_LOW_THRESHOLD: sat_below_total, "health_below_%d_months" % HEALTH_LOW_THRESHOLD: health_below_total, "sat_decline_runs": sat_decline_runs, "sat_recover_runs": sat_recover_runs, "health_decline_runs": health_decline_runs, "health_recover_runs": health_recover_runs, "deficit_months_total": deficit_months_total, "deficit_he_total": deficit_he_total},
			"livestock": {"meat_production_runs": meat_prod_runs, "meat_production_total_he": meat_prod_total, "meat_overflow_runs": overflow_runs, "meat_overflow_months_total": overflow_months_total, "meat_overflow_total_he": overflow_he_total, "wool_shortfall_runs": wool_short_runs, "wool_shortfall_units_total": wool_short_units_total, "labor_shortfall_runs": labor_short_runs, "labor_shortfall_months_total": labor_short_months_total, "bonus_positive_facts": bonus_positive_total, "bonus_zero_facts": bonus_zero_total, "bonus_stored_total_he": bonus_stored_total, "distinct_heads_sha": _distinct_count(head_sigs), "distinct_final_heads": _distinct_count(final_heads_sigs), "distinct_meat_production_totals": _distinct_count(meat_prod_sums)},
			"granary": {"spoilage_runs": spoil_runs, "spoilage_events_total": spoil_events_total, "spoilage_loss_he_total": spoil_he_total, "overflow_loss_runs": old_overflow_runs, "overflow_loss_events_total": old_overflow_events_total, "overflow_loss_he_total": old_overflow_he_total, "relief_refill_runs": relief_runs, "relief_refill_events_total": relief_events_total, "relief_refill_he_total": relief_he_total, "relief_shortfall_runs": relief_shortfall_runs, "relief_shortfall_he_total": relief_shortfall_he_total},
			"variation": {"distinct_run_signatures": _distinct_count(run_sigs), "distinct_country_signatures": _distinct_count(country_sigs), "distinct_validation_seed_signatures": _distinct_count(val_seed_sigs), "distinct_calibration_seed_signatures": _distinct_count(cal_seed_sigs), "distinct_report_json": _distinct_count(json_shas)},
		},
		"criteria": {
			"matrix_all_green": matrix_all_green,
			"all_annual_boundary_replays_ok": replay_all_ok,
			"all_annual_boundary_replays_same": replay_all_same,
			"all_resume_same": resume_all_same,
			"all_rerun_same": rerun_all_same,
			"all_reports_ok": reports_all_ok and reports_all_expected,
			"no_banned_legacy_keys_in_reports": not reports_banned_any,
			"relief_refill_label_all_ok": labels_all_ok,
			"thresholds_ok": thresholds_ok,
			"diet_nontrivial_diversity": diet_diversity,
			"livestock_positive_evidence": livestock_positive,
			"livestock_shortfall_and_overflow_or_zero_bonus": livestock_short_and_overflow,
			"livestock_variation": livestock_variation,
			"granary_nontrivial": granary_nontrivial,
			"cross_country_seed_variation": cross_variation,
			"a_read_only_explanation_ok": a_ok,
			"runner_b_c_d_ok": bool(runners.get("ok", false)),
		},
	}
	var crit: Dictionary = out["ac11"]["criteria"] as Dictionary
	var all_crit: bool = true
	for kv in crit.keys():
		if not bool(crit[kv]): all_crit = false
	out["ac11"]["development_all_criteria_true"] = all_crit
	out["ac11"]["note"] = "以上为开发自测/采集判据，不是独立 QA PASS 或用户验收；验证/校准种子数值为本次实际运行观测。"
	ck("AC-11 开发自测判据全部为真（待独立 QA 复跑与用户验收）", all_crit, JSON.stringify(crit))
	# ---------- 全部测试套件 ----------
	print("  .. 运行全部 16 套测试（由 capture 通过 OS.execute 实际调用并记录 exit code）")
	var suites: Dictionary = _run_suites(dir_path)
	out["suites"] = suites
	ck("全部 16 套测试真实运行：每套 exit_code=0、failed=0、passed==expected_passed，且合计等于预期", bool(suites.get("ok", false)), JSON.stringify(suites))
	# ---------- 落盘 ----------
	var jf: FileAccess = FileAccess.open(dir_path.path_join("w3_09_evidence.json"), FileAccess.WRITE)
	if jf == null:
		print("  FAIL  无法写 w3_09_evidence.json"); quit(1); return
	jf.store_string(JSON.stringify(out, "  ", false) + "\n")
	jf.close()
	var lines: Array = []
	lines.append("# W3-09 不变量与回归测试实测证据摘要")
	lines.append("")
	lines.append("- 生成日期：" + str(out["generated_on"]))
	lines.append("- 权威来源：`tests/capture_w3_09_evidence.gd` 实际运行四国×8种子 1080日矩阵、`from_snapshot_v6` 年度边界重演/续跑/独立重跑、`ReportBuilder.build` 终态报告、AC-11 A 只读链与 B/C/D Runner，并通过 `OS.execute` 实际运行全部 16 套 `tests/run_*_tests.gd` 后写入 `w3_09_evidence.json`；本摘要与 `w3_09_test_output.txt` 由脚本/捕获真实输出落盘。")
	lines.append("- 性质：**开发自测证据**，待独立复审/独立 QA 复跑与用户验收；不宣称独立 QA PASS 或用户验收。")
	lines.append("- 表哈希：v4 `%s`；v6 `%s`；v7 完整 `%s`；v7 waterworks `%s`；v7 冻结 v6 子集 `%s`。" % [h4, h6, h7, hww, h7v6])
	lines.append("")
	lines.append("## 1. 矩阵、重演与确定性")
	lines.append("- 固定策略与阈值见 `w3_09_evidence.json.frozen_policy / ac11_thresholds`；校准种子 %s、验证种子 %s。" % [JSON.stringify(CALIBRATION_SEEDS), JSON.stringify(VALIDATION_SEEDS)])
	lines.append("- 32 组中完成且全部自检通过：**%d/32**；矩阵总耗时 %d ms（基线单次 min/max %d/%d ms；单项含重演/续跑/重跑/报告 min/max %d/%d ms）；阈值：基线≤%d ms、单项≤%d ms、矩阵≤%d ms → `thresholds_ok=%s`。" % [n_ok, total_matrix_ms, baseline_min, baseline_max, entry_min, entry_max, MAX_BASELINE_MS, MAX_ENTRY_MS, MAX_TOTAL_MATRIX_MS, str(thresholds_ok)])
	lines.append("- 年度边界重演：`replay_all_ok=%s`、`replay_all_same=%s`；首年末快照续跑720日与不中断终态一致 `resume_all_same=%s`；同输入独立重跑终态哈希一致 `rerun_all_same=%s`。" % [str(replay_all_ok), str(replay_all_same), str(resume_all_same), str(rerun_all_same)])
	lines.append("- 终态报告：全部 `ok` 且 R1–R6/R8 `ok`、R7 `not_applicable` → `%s`；所有报告无禁用旧键 `%s`；R2 `relief_refill_label=岁末未保护补粮` 全部通过 `%s`。" % [str(reports_all_ok and reports_all_expected), str(not reports_banned_any), str(labels_all_ok)])
	lines.append("")
	lines.append("## 2. AC-11 非平凡性与多样性（实际观测）")
	lines.append("- 膳食：跨全部运行 satiety [%d,%d]、diet_health [%d,%d]；satiety 下降/回升运行数 %d/%d，diet_health 下降/回升运行数 %d/%d；低于阈值 %d（satiety<80 月数 %d、diet_health<80 月数 %d）；缺粮月数合计 %d、缺口合计 %d he。" % [sat_min_all, sat_max_all, health_min_all, health_max_all, sat_decline_runs, sat_recover_runs, health_decline_runs, health_recover_runs, sat_below_total + health_below_total, sat_below_total, health_below_total, deficit_months_total, deficit_he_total])
	lines.append("- 六畜：正产肉运行数 %d、总产肉 %d he；肉池溢出运行数 %d、月数 %d、合计 %d he；冬季羊毛短缺运行数 %d、短缺 %d units；劳力不足运行数 %d、月数 %d；正入库牛粮事实 %d 条、零值牛粮 %d 条、牛粮入库合计 %d he。" % [meat_prod_runs, meat_prod_total, overflow_runs, overflow_months_total, overflow_he_total, wool_short_runs, wool_short_units_total, labor_short_runs, labor_short_months_total, bonus_positive_total, bonus_zero_total, bonus_stored_total])
	lines.append("- 六畜头数/肉产差异：`,heads_sha256` distinct=%d、final_heads distinct=%d、meat_production_sum distinct=%d；运行签名 distinct=%d、国家聚合签名 distinct=%d、验证种子聚合签名 distinct=%d、校准种子聚合签名 distinct=%d；报告 JSON distinct=%d。" % [_distinct_count(head_sigs), _distinct_count(final_heads_sigs), _distinct_count(meat_prod_sums), _distinct_count(run_sigs), _distinct_count(country_sigs), _distinct_count(val_seed_sigs), _distinct_count(cal_seed_sigs), _distinct_count(json_shas)])
	lines.append("- 粮仓：月损耗运行数 %d、事件 %d、合计 %d he；收获溢出运行数 %d、事件 %d、合计 %d he；岁末未保护补粮运行数 %d、事件 %d、合计 %d he；补粮缺口运行数 %d、缺口合计 %d he。" % [spoil_runs, spoil_events_total, spoil_he_total, old_overflow_runs, old_overflow_events_total, old_overflow_he_total, relief_runs, relief_events_total, relief_he_total, relief_shortfall_runs, relief_shortfall_he_total])
	lines.append("- 判据：`diet_nontrivial_diversity=%s`、`livestock_positive_evidence=%s`、`livestock_shortfall_and_overflow_or_zero_bonus=%s`、`livestock_variation=%s`、`granary_nontrivial=%s`、`cross_country_seed_variation=%s`；**全部 AC-11 开发判据为真 = %s**。" % [str(diet_diversity), str(livestock_positive), str(livestock_short_and_overflow), str(livestock_variation), str(granary_nontrivial), str(cross_variation), str(all_crit)])
	lines.append("")
	lines.append("## 3. AC-11 A 只读报告链与 B/C/D Runner 案例")
	lines.append("- **A 仅报告解释（不调用 Runner）**：`ok=%s`；样例 harvest_yield#%d（%s，%s，output_units=%d，net_harvest_he=%d，water_bp=%d，disaster_bp_remain=%d，injury_bp_total=%d，field_harvest_loss_he=%d）；R3 fact_id=%d；配对 store=%s；R2 general/%s 入账匹配=%s；R4 样本月=%s；R8 yield/diet finding=%s/%s。" % [str(a_ok), int((a_case_from_matrix.get("harvest_fact", {}) as Dictionary).get("fact_id", -1)), str((a_case_from_matrix.get("harvest_fact", {}) as Dictionary).get("region_id", "")), str((a_case_from_matrix.get("harvest_fact", {}) as Dictionary).get("crop_id", "")), int((a_case_from_matrix.get("harvest_fact", {}) as Dictionary).get("output_units", 0)), int(((a_case_from_matrix.get("harvest_fact", {}) as Dictionary).get("yield_breakdown", {}) as Dictionary).get("net_harvest_he", 0)), int(((a_case_from_matrix.get("harvest_fact", {}) as Dictionary).get("yield_breakdown", {}) as Dictionary).get("water_bp", 0)), int(((a_case_from_matrix.get("harvest_fact", {}) as Dictionary).get("yield_breakdown", {}) as Dictionary).get("disaster_bp_remain", 0)), int(((a_case_from_matrix.get("harvest_fact", {}) as Dictionary).get("yield_breakdown", {}) as Dictionary).get("injury_bp_total", 0)), int(((a_case_from_matrix.get("harvest_fact", {}) as Dictionary).get("yield_breakdown", {}) as Dictionary).get("field_harvest_loss_he", 0)), int((a_case_from_matrix.get("r3_row", {}) as Dictionary).get("fact_id", -1)), JSON.stringify(a_case_from_matrix.get("paired_store_fact_ids", [])), str((a_case_from_matrix.get("harvest_fact", {}) as Dictionary).get("crop_id", "")), str(a_case_from_matrix.get("paired_store_in_r2_inflows", false)), JSON.stringify((a_case_from_matrix.get("r4_diet_samples", []) as Array).size() if a_case_from_matrix.has("r4_diet_samples") else 0), JSON.stringify(a_case_from_matrix.get("r8_yield_finding", {})), JSON.stringify(a_case_from_matrix.get("r8_diet_finding", {}))])
	lines.append("- **Runner B set_fallow**：`ok=%s`，experiment_id=`%s`，diff_sections=`%s`，原快照不变=%s。" % [str((out["ac11"]["b_set_fallow"] as Dictionary).get("ok", false)), str((out["ac11"]["b_set_fallow"] as Dictionary).get("experiment_id", "")), JSON.stringify((out["ac11"]["b_set_fallow"] as Dictionary).get("diff_sections", [])), str((out["ac11"]["b_set_fallow"] as Dictionary).get("subject_unchanged", false))])
	lines.append("- **Runner C set_livestock**：`ok=%s`，experiment_id=`%s`，diff_sections=`%s`，原快照不变=%s。" % [str((out["ac11"]["c_set_livestock"] as Dictionary).get("ok", false)), str((out["ac11"]["c_set_livestock"] as Dictionary).get("experiment_id", "")), JSON.stringify((out["ac11"]["c_set_livestock"] as Dictionary).get("diff_sections", [])), str((out["ac11"]["c_set_livestock"] as Dictionary).get("subject_unchanged", false))])
	lines.append("- **Runner D sow**：`ok=%s`，experiment_id=`%s`，diff_sections=`%s`，原快照不变=%s。" % [str((out["ac11"]["d_sow"] as Dictionary).get("ok", false)), str((out["ac11"]["d_sow"] as Dictionary).get("experiment_id", "")), JSON.stringify((out["ac11"]["d_sow"] as Dictionary).get("diff_sections", [])), str((out["ac11"]["d_sow"] as Dictionary).get("subject_unchanged", false))])
	lines.append("")
	lines.append("## 4. 全部测试套件真实结果（capture 内 OS.execute）")
	lines.append("| 套件 | expected_passed | exit_code | passed | failed | 结果行 |")
	lines.append("|---|---:|---:|---:|---:|---|")
	for svv in (out["suites"]["suites"] as Array):
		var sr: Dictionary = svv as Dictionary
		lines.append("| `%s` | %d | %d | %d | %d | `%s` |" % [str(sr.get("script", "")), int(sr.get("expected_passed", -1)), int(sr.get("exit_code", -1)), int(sr.get("passed", -1)), int(sr.get("failed", -1)), str(sr.get("result_line", ""))])
	lines.append("")
	lines.append("- 合计：passed=%d、failed=%d、expected_passed=%d、expected_mismatches=%d；全部套件 exit_code=0、failed=0 且 passed 逐套等于预期 → `%s`。" % [int(out["suites"]["total_passed"]), int(out["suites"]["total_failed"]), int(out["suites"].get("expected_total_passed", -1)), int(out["suites"].get("expected_mismatches", -1)), str(out["suites"]["ok"])])
	lines.append("")
	lines.append("## 5. 残余与边界（不宣称事项）")
	lines.append("- 本证据为开发自测采集，**待独立设计/测试复审与独立 QA 复跑、用户验收**；不宣称独立 QA PASS 或用户验收。")
	lines.append("- 四国矩阵按 W3-09 稿为开发固定策略/冻结阈值下的 1080 日观测，不代表接入 W3-07 水利产量修正（旧 W3-03 生产路径尚未回接水利修正，矩阵不伪造水利接入）。")
	lines.append("- A 仅为 ReportBuilder 只读报告解释，不调用 Runner、不注入天气/灾害/RNG；B/C/D 是真实公开请求 Runner 案例，不涵盖天气/灾害型反事实。")
	lines.append("- 旧 W1/W2/W3-01～08 实现/数据/旧测试未在本步改动；16 套结果由本次 capture 实际执行记录，旧证据文件未重写。")
	lines.append("- 独立 QA 需复跑 `tests/run_w3_09_tests.gd` 与 `tests/capture_w3_09_evidence.gd` 并比对 `w3_09_evidence.json` 各快照/报告哈希与计数（耗时/生成日期可变）。")
	var mf: FileAccess = FileAccess.open(dir_path.path_join("w3_09_summary.md"), FileAccess.WRITE)
	if mf != null:
		mf.store_string("\n".join(lines) + "\n")
		mf.close()
	print("== W3-09 CAPTURE failed=%d ==" % failed)
	quit(0 if failed == 0 else 1)
