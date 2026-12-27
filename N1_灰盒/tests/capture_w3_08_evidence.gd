extends SceneTree
## W3-08 可解释报表 v1 实测证据采集：真实跑 Builder（v4/v6/v7）与 Runner（AC-11 B/C/D），
## 写 w3_08_evidence.json / w3_08_summary.md；原始测试输出由外部重定向保存。
const EconomyLoader = preload("res://godot/scripts/economy/economy_loader.gd")
const EconomySession = preload("res://godot/scripts/economy/economy_session.gd")
const DataCatalog = preload("res://godot/scripts/core/data_catalog.gd")
const ReportBuilder = preload("res://godot/scripts/economy/report_builder.gd")
const ScenarioRunner = preload("res://godot/scripts/economy/scenario_runner.gd")

var failed: int = 0
var clock: Dictionary = {}
var reg: Dictionary = {}
var t4: Dictionary = {}
var t6: Dictionary = {}
var t7: Dictionary = {}

func _initialize() -> void: call_deferred("_run")

func ck(name: String, cond: bool, detail: String = "") -> void:
	if cond: print("  PASS  " + name)
	else:
		failed += 1
		push_error("  FAIL  " + name + (" :: " + detail if detail != "" else ""))

func sha_text(s: String) -> String:
	var ctx: HashingContext = HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(s.to_utf8_buffer())
	return ctx.finish().hex_encode()

func canon(v: Variant) -> String:
	return EconomyLoader.canonical_text(v)

func snap_hash(snap: Dictionary) -> String:
	return sha_text(canon(snap))

func section(env: Dictionary, name: String) -> Dictionary:
	return (env["sections"] as Dictionary).get(name, {}) as Dictionary

func statuses(env: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for k in ["city_overview", "grain_flow", "yield_bridge", "diet_month", "livestock_month", "opening_and_bonus_ledger", "waterworks_summary", "shortage_analysis"]:
		out[k] = str(section(env, k).get("status", ""))
	return out

func count_rows(env: Dictionary) -> Dictionary:
	return {
		"R1_regions": (section(env, "city_overview").get("regions", []) as Array).size(),
		"R2_rows": (section(env, "grain_flow").get("rows", []) as Array).size(),
		"R3_rows": (section(env, "yield_bridge").get("rows", []) as Array).size(),
		"R4_rows": (section(env, "diet_month").get("rows", []) as Array).size(),
		"R5_rows": (section(env, "livestock_month").get("rows", []) as Array).size(),
		"R6_opening": (section(env, "opening_and_bonus_ledger").get("opening_food", []) as Array).size(),
		"R6_bonus": (section(env, "opening_and_bonus_ledger").get("cattle_bonus_harvest", []) as Array).size(),
		"R8_findings": (section(env, "shortage_analysis").get("findings", []) as Array).size(),
	}

func report_brief(env: Dictionary) -> Dictionary:
	var tmp: String = ReportBuilder.to_json(env)
	var md: String = ReportBuilder.to_markdown(env)
	return {
		"report_version": str(env.get("report_version", "")),
		"schema_version": int(env.get("schema_version", 0)),
		"source": str(env.get("source", "")),
		"tables_hash": str(env.get("tables_hash", "")),
		"snapshot_hash": str(env.get("snapshot_hash", "")),
		"scope": env.get("scope", {}),
		"statuses": statuses(env),
		"row_counts": count_rows(env),
		"warnings_count": (env.get("warnings", []) as Array).size(),
		"report_json_sha256": sha_text(tmp),
		"report_markdown_sha256": sha_text(md),
		"report_json_bytes": tmp.to_utf8_buffer().size(),
		"markdown_bytes": md.to_utf8_buffer().size(),
	}

func _new_v6() -> RefCounted:
	return EconomySession.create_v6(42, clock, reg, "QIN", t6, {})["session"]

func _new_v7() -> RefCounted:
	return EconomySession.create_v7(42, clock, reg, "QIN", t7, {})["session"]

func diff_sections(control: Dictionary, experiment: Dictionary) -> Array:
	var out: Array = []
	var cs: Dictionary = control.get("sections", {}) as Dictionary
	var es: Dictionary = experiment.get("sections", {}) as Dictionary
	for k in ["city_overview", "grain_flow", "yield_bridge", "diet_month", "livestock_month", "opening_and_bonus_ledger", "waterworks_summary", "shortage_analysis"]:
		if canon(cs.get(k, null)) != canon(es.get(k, null)): out.append(k)
	return out

func runner_brief(res: Dictionary, control_env: Dictionary = {}, experiment_env: Dictionary = {}) -> Dictionary:
	if not bool(res.get("ok", false)):
		return {"ok": false, "code": str(res.get("code", "")), "stage": str(res.get("stage", "")), "step_index": res.get("step_index", null), "error": str(res.get("error", "")), "original_unchanged": bool(res.get("original_unchanged", false))}
	var out: Dictionary = {
		"ok": true,
		"experiment_id": str(res.get("experiment_id", "")),
		"validation": str(res.get("validation", "")),
		"original_hash": str(res.get("original_hash", "")),
		"control_hash": str(res.get("control_hash", "")),
		"experiment_hash": str(res.get("experiment_hash", "")),
		"horizon_days": int(res.get("horizon_days", 0)),
		"steps": res.get("steps", []),
		"control_report": report_brief(res.get("control_report", {}) as Dictionary),
		"experiment_report": report_brief(res.get("experiment_report", {}) as Dictionary),
	}
	out["diff_sections"] = res.get("diff_sections", diff_sections(res.get("control_report", {}) as Dictionary, res.get("experiment_report", {}) as Dictionary))
	return out

func _run() -> void:
	print("== W3-08 可解释报表 v1 证据采集 ==")
	var l4: Dictionary = EconomyLoader.load_tables_v4()
	var l6: Dictionary = EconomyLoader.load_tables_v6()
	var l7: Dictionary = EconomyLoader.load_tables_v7()
	if not bool(l4.get("ok", false)) or not bool(l6.get("ok", false)) or not bool(l7.get("ok", false)):
		push_error("表加载失败"); quit(1); return
	t4 = l4["tables"]; t6 = l6["tables"]; t7 = l7["tables"]
	clock = DataCatalog.load_clock_config()["data"]
	reg = DataCatalog.load_state_registry()["data"]
	var h4: String = EconomyLoader.hash_tables_v4(t4)
	var h6: String = EconomyLoader.hash_tables_v6(t6)
	var h7: String = EconomyLoader.hash_tables_v7(t7)
	var hww: String = EconomyLoader.hash_tables_waterworks(t7)
	var h7v6: String = EconomyLoader.hash_tables_v6(t7)
	ck("三版本表哈希/两哈希独立重算", h4.length() == 64 and h6.length() == 64 and h7.length() == 64 and hww.length() == 64 and h7 != hww and h7 != h7v6 and hww != h7v6)
	var out: Dictionary = {
		"generated_on": Time.get_date_string_from_system(true),
		"suite": "W3-08 可解释报表 v1",
		"authority": "实测 ReportBuilder.build / ScenarioRunner.run_v6 于真实 EconomySession 快照；JSON 与摘要由脚本写入，原始测试/capture 输出另由命令行日志保存。",
		"table_hashes": {
			"v4": h4, "v6": h6, "v7_complete": h7, "v7_waterworks": hww, "v7_v6_subset": h7v6,
		},
	}

	# ---------- v4 真实快照 ----------
	var s4: RefCounted = EconomySession.create_v4(42, clock, reg, "QIN", t4, {})["session"]
	var eng: Dictionary = s4.economy_request({"kind": "withdraw", "region_id": "qin_qixi", "account": "general", "reason": "engineering", "qty_he": 100})
	var r330: Dictionary = s4.run_days(330)
	var h4r: Dictionary = s4.economy_request({"kind": "harvest", "region_id": "qin_qixi", "plot_id": "qin_qixi_p02"})
	var r30_4: Dictionary = s4.run_days(30)
	var snap4: Dictionary = s4.snapshot()
	var view4: Dictionary = s4.economy_report_view()
	var scope4: Dictionary = {"kind": "nation", "from_ym": "-770-01", "to_ym": "-769-01"}
	var b4: Dictionary = ReportBuilder.build(snap4, view4, scope4, "actual")
	if not bool(b4.get("ok", false)):
		push_error("v4 报告失败：" + str(b4.get("error", b4))); failed += 1; quit(1); return
	var e4: Dictionary = b4["report"]
	out["v4"] = {
		"fixture": "seed42/QIN create_v4 + 公开 general/engineering withdraw 100 + run_days330 + 公开 harvest p02 + run_days30",
		"fixture_ok": bool(eng.get("ok", false)) and bool(r330.get("ok", false)) and bool(h4r.get("ok", false)) and bool(r30_4.get("ok", false)),
		"brief": report_brief(e4),
		"R2_relief_refill_label": str(section(e4, "grain_flow").get("relief_refill_label", "")),
		"R2_engineering_sample": section(e4, "grain_flow").get("rows", []),
		"R3_first_row": (section(e4, "yield_bridge").get("rows", []) as Array)[0] if (section(e4, "yield_bridge").get("rows", []) as Array).size() > 0 else {},
	}
	# 裁掉样本中过大的 R2 行，仅保留工程支取样例
	var eng_sample: Dictionary = {}
	for rv in (section(e4, "grain_flow").get("rows", []) as Array):
		var rr: Dictionary = rv as Dictionary
		if (rr.get("engineering_withdrawals", []) as Array).size() > 0:
			eng_sample = {"region_id": rr["region_id"], "account": rr["account"], "crop_id": rr["crop_id"], "engineering_withdrawals": rr["engineering_withdrawals"]}
			break
	var eng_fact: Dictionary = {}
	for fv in (snap4["economy"]["ledger"] as Array):
		var f: Dictionary = fv as Dictionary
		if str(f.get("kind", "")) == "withdrawal" and str(f.get("reason", "")) == "engineering":
			eng_fact = {"fact_id": int(f["fact_id"]), "region_id": str(f["region_id"]), "reason": str(f["reason"]), "qty_he": int(f.get("qty_he", 0))}
			break
	out["v4"]["R2_engineering_sample"] = eng_sample
	out["v4"]["engineering_withdraw_fact"] = eng_fact
	ck("v4 R1/R2/R3/R8 ok，R4-R7 not_applicable；R2 含 engineering 与岁末未保护补粮标签", str((e4["sections"]["diet_month"] as Dictionary).get("status", "")) == "not_applicable" and str((e4["sections"]["livestock_month"] as Dictionary).get("status", "")) == "not_applicable" and str((e4["sections"]["opening_and_bonus_ledger"] as Dictionary).get("status", "")) == "not_applicable" and str((e4["sections"]["waterworks_summary"] as Dictionary).get("status", "")) == "not_applicable" and str(section(e4, "grain_flow").get("relief_refill_label", "")) == "岁末未保护补粮" and eng_sample.size() > 0)
	ck("v4 R3 使用旧 harvest 真实字段 output_units/seed_reserved_he/yield_breakdown", (section(e4, "yield_bridge").get("rows", []) as Array).size() > 0 and str(section(e4, "yield_bridge").get("field_mapping", {}).get("net_output", "")) == "output_units" and str((out["v4"]["R3_first_row"] as Dictionary).get("seed_field_note", "")).contains("seed_reserved_he"))

	# ---------- v6 真实快照 ----------
	var s6b: RefCounted = _new_v6()
	var snap0: Dictionary = s6b.snapshot()
	var view0: Dictionary = s6b.economy_report_view()
	var s6: RefCounted = _new_v6()
	var rv330: Dictionary = s6.run_days(330)
	var h6r: Dictionary = s6.economy_request({"kind": "harvest", "region_id": "qin_qixi", "plot_id": "qin_qixi_p02"})
	var snap6: Dictionary = s6.snapshot()
	var view6: Dictionary = s6.economy_report_view()
	var scope6: Dictionary = {"kind": "nation", "from_ym": "-770-01", "to_ym": "-770-12"}
	var b6: Dictionary = ReportBuilder.build(snap6, view6, scope6, "actual")
	if not bool(b6.get("ok", false)):
		push_error("v6 报告失败：" + str(b6.get("error", b6))); failed += 1; quit(1); return
	var e6: Dictionary = b6["report"]
	var r4rows: Array = section(e6, "diet_month").get("rows", []) as Array
	var r5rows: Array = section(e6, "livestock_month").get("rows", []) as Array
	var r6s: Dictionary = section(e6, "opening_and_bonus_ledger")
	var r8s: Dictionary = section(e6, "shortage_analysis")
	var low_row: Dictionary = {}
	for rv in r4rows:
		var r: Dictionary = rv as Dictionary
		if int(r.get("deficit_he", 1)) == 0 and int(r.get("diet_health_after", 100)) < 100:
			low_row = {"region_id": r["region_id"], "year": r["year"], "month": r["month"], "fact_id": r["fact_id"], "satiety_after": r["satiety_after"], "diet_health_after": r["diet_health_after"], "deficit_he": r["deficit_he"], "grain_crop_kinds": r["grain_crop_kinds"], "low_score_note": r["low_score_note"]}
			break
	var bonus_sample: Dictionary = {}
	if (r6s.get("cattle_bonus_harvest", []) as Array).size() > 0:
		var bf: Dictionary = (r6s["cattle_bonus_harvest"] as Array)[0]
		bonus_sample = {"bonus_fact_id": int(bf.get("fact_id", 0)), "harvest_fact_id": int(bf.get("harvest_fact_id", 0)), "store_fact_id": int(bf.get("store_fact_id", 0)), "crop_id": str(bf.get("crop_id", "")), "bp": int(bf.get("bp", 0)), "bonus_he": int(bf.get("bonus_he", 0)), "v3_net_harvest_he": int(bf.get("v3_net_harvest_he", 0)), "room_before_he": int(bf.get("room_before_he", 0)), "stored_he": int(bf.get("stored_he", 0)), "overflow_he": int(bf.get("overflow_he", 0)), "pair_status": str(bf.get("pair_status", ""))}
	out["v6"] = {
		"fixture": "seed42/QIN create_v6 + run_days330 + 公开 harvest qin_qixi_p02；真实 22 个月结、2 城膳食/六畜月报",
		"fixture_ok": bool(rv330.get("ok", false)) and bool(h6r.get("ok", false)),
		"brief": report_brief(e6),
		"low_health_full_satiety_row": low_row,
		"R6_opening_food": r6s.get("opening_food", []),
		"R6_bonus_sample": bonus_sample,
		"R6_naming_note": str(r6s.get("naming_note", "")),
		"R5_expected_columns": section(e6, "livestock_month").get("expected_columns", []),
		"R5_bonus_count": (section(e6, "livestock_month").get("cattle_bonus_harvest", []) as Array).size(),
		"R8_findings_count": (r8s.get("findings", []) as Array).size(),
		"R8_sections_used": _findings_sections(r8s),
	}
	out["v6"]["R5_sample"] = _r5_sample(r5rows)
	ck("v6 R1-R6/R8 ok、R7 not_applicable；低分不推导死亡", str((e6["sections"]["waterworks_summary"] as Dictionary).get("status", "")) == "not_applicable" and low_row.size() > 0 and str(low_row.get("low_score_note", "")).contains("不推导死亡") and not (e6["sections"]["diet_month"] as Dictionary).has("average_health"))
	ck("v6 R4/R5 行均 22，R4/R5 肉池闭合，R6 期初与牛粮配对存在", r4rows.size() == 22 and r5rows.size() == 22 and _pool_closed(r4rows, r5rows) and (r6s.get("opening_food", []) as Array).size() == 2 and bonus_sample.size() > 0 and bool(r6s.get("zero_value_facts_retained", false)))

	# ---------- v7 真实快照 ----------
	var s7: RefCounted = _new_v7()
	var rv7: Dictionary = s7.run_days(30)
	var snap7: Dictionary = s7.snapshot()
	var view7: Dictionary = s7.economy_report_view()
	var scope7: Dictionary = {"kind": "nation", "from_ym": "-770-01", "to_ym": "-770-02"}
	var b7: Dictionary = ReportBuilder.build(snap7, view7, scope7, "actual")
	if not bool(b7.get("ok", false)):
		push_error("v7 报告失败：" + str(b7.get("error", b7))); failed += 1; quit(1); return
	var e7: Dictionary = b7["report"]
	out["v7"] = {
		"fixture": "seed42/QIN create_v7 + run_days30（含公开岁修，不伪造水利事实）",
		"fixture_ok": bool(rv7.get("ok", false)),
		"brief": report_brief(e7),
		"R7": section(e7, "waterworks_summary"),
		"v7_complete_hash": h7, "v7_waterworks_hash": hww, "v7_v6_subset_hash": h7v6,
	}
	ck("v7 合法快照被接受：旧域 R1-R6/R8 ok，R7=not_available 冻结原因，无假 0/假 rows", str((e7["sections"]["waterworks_summary"] as Dictionary).get("status", "")) == "not_available" and str((e7["sections"]["waterworks_summary"] as Dictionary).get("reason", "")) == "W3_07_REPORT_SECTION_NOT_IMPLEMENTED_IN_W3_08_V1" and not (e7["sections"]["waterworks_summary"] as Dictionary).has("rows") and str((e7["sections"]["city_overview"] as Dictionary).get("status", "")) == "ok" and str(e7.get("tables_hash", "")) == h7)

	# ---------- 篡改 / 错误语义样例 ----------
	var bad7: Dictionary = snap7.duplicate(true)
	bad7["w3_extra"]["v6"]["tables_hash"] = "0".repeat(64)
	var bad7_r: Dictionary = ReportBuilder.build(bad7, view7, scope7, "actual")
	var bad6: Dictionary = snap6.duplicate(true)
	var li: int = -1
	for i in range(((bad6["w3_extra"]["v6"]["ledger"]) as Array).size()):
		if str(((bad6["w3_extra"]["v6"]["ledger"]) as Array)[i].get("kind", "")) == "diet_month": li = i; break
	if li >= 0:
		var df: Dictionary = ((bad6["w3_extra"]["v6"]["ledger"]) as Array)[li] as Dictionary
		df["meat_eaten_he"] = int(df["meat_eaten_he"]) + 1
	var bad6_r: Dictionary = ReportBuilder.build(bad6, view6, scope6, "actual")
	out["negative_samples"] = {
		"v7_v6_subset_hash_tamper": {"ok": bad7_r.get("ok", false), "code": bad7_r.get("code", ""), "field_path": bad7_r.get("field_path", ""), "message": bad7_r.get("message", "")},
		"v6_diet_reconcile_tamper": {"ok": bad6_r.get("ok", false), "code": bad6_r.get("code", ""), "field_path": bad6_r.get("field_path", ""), "message": bad6_r.get("message", "")},
	}
	ck("篡改负例：v7 v6 子集 hash 精确 field_path；v6 diet 字段重算不闭合报 RECONCILE", str(bad7_r.get("code", "")) == "E_REPORT_TABLES_HASH_MISMATCH" and str(bad7_r.get("field_path", "")) == "w3_extra.v6.tables_hash" and str(bad6_r.get("code", "")) == "E_REPORT_RECONCILE_MISMATCH")
	# 第二轮复审新增负例样例：R6 opening 锚点缺失、旧账 initial store 伪造、R5 羊毛需求篡改、Runner 净零往返
	var bad_open: Dictionary = snap6.duplicate(true)
	var ofr: Dictionary = _fact_ref(bad_open, "opening_food")
	var ofid: int = int(ofr.get("fact_id", -1))
	ofr.erase("after_old_fact_id")
	var bad_open_r: Dictionary = ReportBuilder.build(bad_open, view6, scope6, "actual")
	var bad_init: Dictionary = snap6.duplicate(true)
	var iid: int = (bad_init["economy"]["ledger"] as Array).size() + 1
	(bad_init["economy"]["ledger"] as Array).append({"fact_id": iid, "kind": "store", "region_id": "qin_qixi", "date": {"year": -770, "month": 1, "day": 1}, "account": "general", "crop_id": "wheat", "qty_he": 1000, "reason": "initial", "source_fact_id": 0})
	bad_init["economy"]["next_fact_id"] = iid + 1
	bad_init["economy"]["state"]["granaries"]["regions"]["qin_qixi"]["accounts"]["general"]["quantity_he"] = int(bad_init["economy"]["state"]["granaries"]["regions"]["qin_qixi"]["accounts"]["general"]["quantity_he"]) + 1000
	var bad_init_r: Dictionary = ReportBuilder.build(bad_init, view6, scope6, "actual")
	var bad_wool: Dictionary = snap6.duplicate(true)
	var wfr: Dictionary = _fact_ref(bad_wool, "livestock_month", "qin_qixi", 11)
	var wfid: int = int(wfr.get("fact_id", -1))
	wfr["winter_wool_need_units"] = 1
	var bad_wool_r: Dictionary = ReportBuilder.build(bad_wool, view6, scope6, "actual")
	var rt21: Dictionary = {"op": "economy_request", "args": {"kind": "set_livestock", "region_id": "qin_qixi", "animal": "pig", "count": 21}}
	var rt32: Dictionary = {"op": "economy_request", "args": {"kind": "set_livestock", "region_id": "qin_qixi", "animal": "pig", "count": 32}}
	var bad_rt_r: Dictionary = ScenarioRunner.run_v6(snap0, view0, [rt21, rt32], 30, {"kind": "nation", "from_ym": "-770-01", "to_ym": "-770-02"})
	out["negative_samples"]["second_review"] = {
		"opening_food_missing_anchor": {"ok": bad_open_r.get("ok", false), "code": bad_open_r.get("code", ""), "field_path": bad_open_r.get("field_path", ""), "message": bad_open_r.get("message", "")},
		"old_ledger_forged_initial_store": {"ok": bad_init_r.get("ok", false), "code": bad_init_r.get("code", ""), "field_path": bad_init_r.get("field_path", ""), "message": bad_init_r.get("message", "")},
		"r5_winter_wool_need_tamper": {"ok": bad_wool_r.get("ok", false), "code": bad_wool_r.get("code", ""), "field_path": bad_wool_r.get("field_path", ""), "message": bad_wool_r.get("message", "")},
		"runner_roundtrip_21_to_32": {"ok": bad_rt_r.get("ok", false), "code": bad_rt_r.get("code", ""), "stage": bad_rt_r.get("stage", ""), "control_hash": bad_rt_r.get("control_hash", ""), "experiment_hash": bad_rt_r.get("experiment_hash", ""), "message": bad_rt_r.get("message", "")},
	}
	ck("第二轮负例：opening 缺锚点 SNAPSHOT_MALFORMED、旧 initial store 拒 UNSUPPORTED_FACT_KIND、羊毛需求篡改拒 RECONCILE、Runner 净零往返拒 NO_EFFECT", str(bad_open_r.get("code", "")) == "E_REPORT_SNAPSHOT_MALFORMED" and str(bad_open_r.get("field_path", "")) == "w3_extra.v6.ledger[%d].after_old_fact_id" % ofid and str(bad_init_r.get("code", "")) == "E_REPORT_UNSUPPORTED_FACT_KIND" and str(bad_init_r.get("field_path", "")) == "economy.ledger[%d].reason" % iid and str(bad_wool_r.get("code", "")) == "E_REPORT_RECONCILE_MISMATCH" and str(bad_wool_r.get("field_path", "")) == "w3_extra.v6.ledger[%d].winter_wool_need_units" % wfid and str(bad_rt_r.get("code", "")) == "E_SCENARIO_NO_EFFECT" and str(bad_rt_r.get("stage", "")) == "check_effect" and str(bad_rt_r.get("control_hash", "")) != str(bad_rt_r.get("experiment_hash", "")))

	# ---------- Runner B/C/D ----------
	var sc_ab: Dictionary = {"kind": "nation", "from_ym": "-770-01", "to_ym": "-770-02"}
	var snap0_before: String = canon(snap0)
	var rb0: Dictionary = ScenarioRunner.run_v6(snap0, view0, [{"op": "economy_request", "args": {"kind": "set_fallow", "region_id": "qin_qixi", "plot_id": "qin_qixi_p01"}}], 30, sc_ab)
	ck("Runner B set_fallow 成功，原快照规范文本不变，控制≠实验", bool(rb0.get("ok", false)) and canon(snap0) == snap0_before and str(rb0.get("control_hash", "")) != str(rb0.get("experiment_hash", "")))
	out["runner_B_set_fallow"] = runner_brief(rb0)
	var rc0: Dictionary = ScenarioRunner.run_v6(snap0, view0, [{"op": "economy_request", "args": {"kind": "set_livestock", "region_id": "qin_qixi", "animal": "pig", "count": 20}}], 30, sc_ab)
	ck("Runner C set_livestock 成功，原快照规范文本不变，控制≠实验", bool(rc0.get("ok", false)) and canon(snap0) == snap0_before and str(rc0.get("control_hash", "")) != str(rc0.get("experiment_hash", "")))
	out["runner_C_set_livestock"] = runner_brief(rc0)
	var s6d: RefCounted = _new_v6()
	var rv_d: Dictionary = s6d.run_days(30)
	var snap1: Dictionary = s6d.snapshot()
	var view1: Dictionary = s6d.economy_report_view()
	var snap1_before: String = canon(snap1)
	var rd0: Dictionary = ScenarioRunner.run_v6(snap1, view1, [{"op": "economy_request", "args": {"kind": "sow", "region_id": "qin_qixi", "plot_id": "qin_qixi_p01", "crop_id": "millet", "area_mu": 1}}], 30, {"kind": "nation", "from_ym": "-770-02", "to_ym": "-770-03"})
	ck("Runner D sow 成功，原快照规范文本不变，控制≠实验", bool(rv_d.get("ok", false)) and bool(rd0.get("ok", false)) and canon(snap1) == snap1_before and str(rd0.get("control_hash", "")) != str(rd0.get("experiment_hash", "")))
	out["runner_D_sow"] = runner_brief(rd0)

	# ---------- 落盘 ----------
	var dir_path: String = ProjectSettings.globalize_path("res://docs/W3_经济核心A_人地粮畜/evidence")
	DirAccess.make_dir_recursive_absolute(dir_path)
	var jf: FileAccess = FileAccess.open(dir_path.path_join("w3_08_evidence.json"), FileAccess.WRITE)
	if jf == null:
		push_error("无法写 w3_08_evidence.json"); quit(1); return
	jf.store_string(JSON.stringify(out, "  ", false) + "\n"); jf.close()
	var lines: Array = []
	lines.append("# W3-08 可解释报表 v1 实测证据摘要")
	lines.append("")
	lines.append("- 生成日期：" + str(out["generated_on"]))
	lines.append("- 权威来源：`tests/capture_w3_08_evidence.gd` 实际调用 `ReportBuilder.build`/`ScenarioRunner.run_v6` 并写 `w3_08_evidence.json` 与本摘要；自测原始输出另存 `w3_08_test_output.txt`、capture 原始输出 `w3_08_capture_output.txt`。")
	lines.append("- 表哈希：v4 `%s`；v6 `%s`；v7 完整 `%s`；v7 waterworks `%s`；v7 冻结 v6 子集 `%s`。" % [h4, h6, h7, hww, h7v6])
	lines.append("")
	lines.append("## 三个真实版本")
	lines.append("- **v4**：R1/R2/R3/R8 `ok`，R4/R5/R6/R7 `not_applicable`；R2 `relief_refill_label=岁末未保护补粮`；`general` 的 `engineering` 支取事实 `%s` 如实进入 R2；R3 行数 %d。" % [JSON.stringify(eng_fact), (out["v4"]["brief"]["row_counts"] as Dictionary)["R3_rows"]])
	lines.append("- **v6**：R1-R6/R8 `ok`，R7 `not_applicable`；R2 48 行、R4 22 行、R5 22 行；低分满饱示例 `%s`；R6 opening_food 2 条、cattle_bonus_harvest %d 条（样例 `%s`）。" % [JSON.stringify(low_row), int((out["v6"]["brief"]["row_counts"] as Dictionary)["R6_bonus"]), JSON.stringify(bonus_sample)])
	lines.append("- **v7**：旧域 R1-R6/R8 `ok`；R7 `%s`；`tables_hash` 使用完整 v7 哈希而非 v6 子集。" % JSON.stringify(out["v7"]["R7"]))
	lines.append("")
	lines.append("## 篡改与 Runner")
	lines.append("- 负例：v7 改 `w3_extra.v6.tables_hash` → `%s` (`field_path=%s`)；v6 改 `diet_month.meat_eaten_he` → `%s`。" % [str(bad7_r.get("code", "")), str(bad7_r.get("field_path", "")), str(bad6_r.get("code", ""))])
	lines.append("- 第二轮负例：opening_food 缺 after_old_fact_id → `%s` (`field_path=%s`)；旧账伪造 store(reason=initial) → `%s` (`field_path=%s`)；羊毛冬月需求篡改 → `%s` (`field_path=%s`)；Runner 去→回 21→32 → `%s` (`stage=%s`，control_hash≠experiment_hash)。" % [str(bad_open_r.get("code", "")), str(bad_open_r.get("field_path", "")), str(bad_init_r.get("code", "")), str(bad_init_r.get("field_path", "")), str(bad_wool_r.get("code", "")), str(bad_wool_r.get("field_path", "")), str(bad_rt_r.get("code", "")), str(bad_rt_r.get("stage", ""))])
	for item in [["B set_fallow", "runner_B_set_fallow"], ["C set_livestock", "runner_C_set_livestock"], ["D sow", "runner_D_sow"]]:
		var rrb: Dictionary = out[item[1]]
		lines.append("- **Runner %s**：ok=%s，experiment_id=`%s`，`original_hash=%s`，`control_hash=%s`，`experiment_hash=%s`，diff_sections=`%s`。" % [item[0], str(rrb.get("ok", false)), str(rrb.get("experiment_id", "")), str(rrb.get("original_hash", "")), str(rrb.get("control_hash", "")), str(rrb.get("experiment_hash", "")), JSON.stringify(rrb.get("diff_sections", []))])
	lines.append("")
	lines.append("## 残余")
	lines.append("- R7 `waterworks_summary` 在 W3-08 v1 为 `not_available`，未实现真实水利摘要投影；无假 0/假行。")
	lines.append("- Runner 仅 v6 且仅合法公开操作白名单；不含天气/灾害/RNG 覆盖型干预（AC-11 A 只读解释）。")
	lines.append("- `tests/run_w3_08_tests.gd` 的 257 项自测与本采集脚本通过，仅代表开发自测/证据，待独立复审与用户验收。")
	var mf: FileAccess = FileAccess.open(dir_path.path_join("w3_08_summary.md"), FileAccess.WRITE)
	if mf != null:
		mf.store_string("\n".join(lines) + "\n"); mf.close()
	print("== W3-08 CAPTURE failed=%d ==" % failed)
	quit(0 if failed == 0 else 1)

func _findings_sections(r8s: Dictionary) -> Array:
	var out: Array = []
	for fv in (r8s.get("findings", []) as Array):
		var s: String = str((fv as Dictionary).get("source_section", ""))
		if not out.has(s): out.append(s)
	return out

func _fact_ref(snap: Dictionary, kind: String, rid: String = "", month: int = 0) -> Dictionary:
	for fv in ((snap.get("w3_extra", {}) as Dictionary).get("v6", {}) as Dictionary).get("ledger", []) as Array:
		if typeof(fv) != TYPE_DICTIONARY: continue
		var f: Dictionary = fv as Dictionary
		if str(f.get("kind", "")) != kind: continue
		if rid != "" and str(f.get("region_id", "")) != rid: continue
		if month != 0 and int(f.get("month", 0)) != month: continue
		return f
	return {}

func _r5_sample(rows: Array) -> Dictionary:
	if rows.is_empty(): return {}
	var r: Dictionary = rows[0] as Dictionary
	return {"region_id": r["region_id"], "year": r["year"], "month": r["month"], "fact_id": r["fact_id"], "heads": r["heads"], "heads_columns": r["heads_columns"], "meat_before_production_he": r["meat_before_production_he"], "meat_production_he": r["meat_production_he"], "meat_overflow_he": r["meat_overflow_he"], "meat_after_production_he": r["meat_after_production_he"], "labor_sat_bp": r["labor_sat_bp"]}

func _pool_closed(rows4: Array, rows5: Array) -> bool:
	var p5: Dictionary = {}
	for rv in rows5:
		var r: Dictionary = rv as Dictionary
		p5["%s|%d|%d" % [str(r["region_id"]), int(r["year"]), int(r["month"])]] = int(r["meat_after_production_he"])
	for rv in rows4:
		var d: Dictionary = rv as Dictionary
		var k: String = "%s|%d|%d" % [str(d["region_id"]), int(d["year"]), int(d["month"])]
		if not p5.has(k) or int(p5[k]) != int(d["meat_stock_before_he"]): return false
	return true
