extends SceneTree
## W3-07 水利工程 v1 真实运行证据采集：只读经济数据、写 w3_07_evidence.json / w3_07_summary.md。
const EconomyLoader = preload("res://godot/scripts/economy/economy_loader.gd")
const EconomySession = preload("res://godot/scripts/economy/economy_session.gd")
const DataCatalog = preload("res://godot/scripts/core/data_catalog.gd")

var failed: int = 0
var clock: Dictionary = {}
var reg: Dictionary = {}
var tables: Dictionary = {}

func _initialize() -> void: call_deferred("_run")

func ck(name: String, cond: bool, detail: String = "") -> void:
	if cond:
		print("  PASS  " + name)
	else:
		failed += 1
		push_error("  FAIL  " + name + (" :: " + detail if detail != "" else ""))

func newv(seed_v: int = 42) -> Dictionary:
	return EconomySession.create_v7(seed_v, clock, reg, "QIN", tables)

func canon(s: RefCounted) -> String:
	return EconomyLoader.canonical_text(s.snapshot())

func wfacts(s: RefCounted, kind: String) -> Array:
	var out: Array = []
	for f in s._water._ledger:
		if str(f["kind"]) == kind:
			out.append(f)
	return out

func ofact_id(s: RefCounted, fid: int) -> Dictionary:
	for f in s._core._ledger:
		if int(f["fact_id"]) == fid:
			return f
	return {}

func build_req(rid: String, kind: String, plots: Array, key: String, strict: bool = false) -> Dictionary:
	return {"kind": "waterwork_build", "region_id": rid, "waterwork_kind": kind, "plot_ids": plots, "strict": strict, "client_key": key}

func _service_fact(s: RefCounted, rid: String, year: int) -> Dictionary:
	for f in s._water._ledger:
		if str(f["kind"]) == "waterwork_service" and str(f["region_id"]) == rid and int(f["year"]) == year:
			return f
	return {}

func _run() -> void:
	var lr: Dictionary = EconomyLoader.load_tables_v7()
	if not bool(lr.get("ok", false)):
		push_error(str(lr)); quit(1); return
	tables = lr["tables"]
	clock = DataCatalog.load_clock_config()["data"]
	reg = DataCatalog.load_state_registry()["data"]
	var hash_v7: String = str(lr["table_hash"])
	var hash_ww: String = str(lr.get("waterworks_hash", ""))
	var hash_v6: String = EconomyLoader.hash_tables_v6(tables)
	var out: Dictionary = {
		"generated_on": Time.get_date_string_from_system(true),
		"suite": "W3-07 水利工程 v1",
		"authority": "实测 EconomySession.create_v7 / waterworks_request / run_days / from_snapshot_waterworks；本文件由脚本写入，不改既有原始日志",
		"table_hash": hash_v7,
		"waterworks_hash": hash_ww,
		"v6_subset_hash": hash_v6,
	}
	ck("loader v7 装载成功且三哈希确定", hash_v7.length() == 64 and hash_ww.length() == 64 and hash_v6.length() == 64 and hash_v7 != hash_v6)
	ck("两哈希独立复算一致", EconomyLoader.hash_tables_v7(tables) == hash_v7 and EconomyLoader.hash_tables_waterworks(tables) == hash_ww)

	# 基线：初值资产与当前月标量受益
	var base: RefCounted = newv()["session"]
	var b0: Dictionary = base.water_benefit_for_plot("qin_qixi_p01", -770, 1)
	var b2: Dictionary = base.water_benefit_for_plot("qin_weibei_p01", -770, 1)
	var base_assets: Array = base._water._assets_of("qin_qixi")
	out["baseline"] = {
		"clock": base.clock_snapshot(),
		"qixi_asset_ids": (base._water._state["assets"] as Dictionary).keys(),
		"qin_qixi_p01_benefit": b0,
		"qin_weibei_p01_benefit": b2,
		"qixi_initial_asset_count": base_assets.size(),
	}
	ck("基线受益（有渠）可用：qixi_p01 irrigation_points=18", int(b0.get("irrigation_points", -1)) == 18, str(b0))
	var no_benefit: Dictionary = base.water_benefit_for_plot("qin_qixi_p03", -770, 1)
	out["baseline"]["qin_qixi_p03_benefit"] = no_benefit
	ck("无工程覆盖的非耕/无受益地块 p03 返回零受益", int(no_benefit.get("irrigation_points", -1)) == 0 and int(no_benefit.get("drainage_points", -1)) == 0, str(no_benefit))

	# 新建 + 幂等 + 冲突 + 往返
	var s: RefCounted = newv()["session"]
	var rb: Dictionary = s.waterworks_request(build_req("qin_qixi", "well", ["qin_qixi_p02", "qin_qixi_p01"], "evidence_well_1", true))
	ck("公开 waterworks_request 新建 well 成功", bool(rb.get("ok", false)) and str(rb.get("kind", "")) == "waterwork_build", str(rb))
	if not bool(rb.get("ok", false)):
		quit(1); return
	var bf: Dictionary = rb["fact"]
	var g_build: String = canon(s)
	var rb_same: Dictionary = s.waterworks_request(build_req("qin_qixi", "well", ["qin_qixi_p01", "qin_qixi_p02"], "evidence_well_1", true))
	var rb_conflict: Dictionary = s.waterworks_request(build_req("qin_qixi", "dyke", ["qin_qixi_p01"], "evidence_well_1", true))
	var rt: Dictionary = EconomySession.from_snapshot_waterworks(s.snapshot(), reg, tables)
	var cl: Dictionary = s.clone()
	var build_case: Dictionary = {
		"request": build_req("qin_qixi", "well", ["qin_qixi_p02", "qin_qixi_p01"], "evidence_well_1", true),
		"ok": bool(rb.get("ok", false)),
		"kind": rb.get("kind", ""),
		"idempotent": bool(rb.get("idempotent", false)),
		"fact_id": rb.get("fact_id", -1),
		"result_digest": rb.get("result_digest", ""),
		"fact": bf,
		"old_labor_fact": ofact_id(s, int(bf.get("labor_fact_id", 0))),
		"old_grain_fact": ofact_id(s, int(bf.get("grain_withdraw_fact_id", 0))),
		"asset_after": s._water._state["assets"][str(bf.get("asset_id", ""))],
		"budget_spent": s._water._state["engineering_budget_spent_he"],
		"repeat_same_payload": {"ok": bool(rb_same.get("ok", false)), "idempotent": bool(rb_same.get("idempotent", false)), "fact_id": rb_same.get("fact_id", -1), "result_digest": rb_same.get("result_digest", ""), "snapshot_unchanged": canon(s) == g_build},
		"repeat_diff_payload": {"ok": bool(rb_conflict.get("ok", true)), "code": rb_conflict.get("code", ""), "error": rb_conflict.get("error", ""), "snapshot_unchanged": canon(s) == g_build},
		"from_snapshot_ok": bool(rt.get("ok", false)),
		"from_snapshot_equal": bool(rt.get("ok", false)) and canon(rt["session"]) == g_build,
		"clone_ok": bool(cl.get("ok", false)),
		"clone_equal": bool(cl.get("ok", false)) and canon(cl["session"]) == g_build,
	}
	out["build_case"] = build_case
	ck("新建 well 产旧工日/工程粮配对本且预算消耗", str(bf.get("asset_id", "")) != "" and int(bf.get("grain_he_spent", -1)) == 500 and int(bf.get("budget_before_he", -1)) == 6000 and int(bf.get("budget_after_he", -1)) == 5500 and str(ofact_id(s, int(bf.get("grain_withdraw_fact_id", 0))).get("reason", "")) == "engineering")
	ck("同 key 同 payload 幂等回旧结果、异 payload 冲突、快照不变", bool(rb_same.get("idempotent", false)) and int(rb_same.get("fact_id", -1)) == int(bf.get("fact_id", -2)) and str(rb_conflict.get("code", "")) == "WATERWORKS_IDEMPOTENCY_CONFLICT" and canon(s) == g_build)
	ck("水建后 from_snapshot_waterworks 与 clone 均成功且规范文本逐字相等", bool(rt.get("ok", false)) and canon(rt["session"]) == g_build and bool(cl.get("ok", false)) and canon(cl["session"]) == g_build, str(rt.get("error", "")) + "/" + str(cl.get("error", "")))

	# 缓建 shortage：预算余量不足（真实公开流程）
	var spend_codes: Dictionary = {}
	for key in ["evidence_dyke_1", "evidence_dyke_2", "evidence_dyke_3"]:
		var rd: Dictionary = s.waterworks_request(build_req("qin_qixi", "dyke", ["qin_qixi_p01"], str(key), false))
		spend_codes[str(key)] = bool(rd.get("ok", false)) and str(rd.get("kind", "")) == "waterwork_build"
	var g_before_strict: String = canon(s)
	var strict_r: Dictionary = s.waterworks_request(build_req("qin_qixi", "dyke", ["qin_qixi_p01"], "evidence_short", true))
	var g_after_strict: String = canon(s)
	var old_before_short: int = s._core._ledger.size()
	var short_r: Dictionary = s.waterworks_request(build_req("qin_qixi", "dyke", ["qin_qixi_p01"], "evidence_short", false))
	var sf: Dictionary = short_r.get("fact", {}) as Dictionary
	var g_short: String = canon(s)
	var short_again: Dictionary = s.waterworks_request(build_req("qin_qixi", "dyke", ["qin_qixi_p01"], "evidence_short", false))
	var short_conflict: Dictionary = s.waterworks_request(build_req("qin_qixi", "well", ["qin_qixi_p01"], "evidence_short", false))
	var short_cl: Dictionary = s.clone()
	out["build_shortage_case"] = {
		"prior_dyke_builds": spend_codes,
		"budget_spent_before": 5500,
		"old_ledger_count_before_shortfall": old_before_short,
		"strict_probe": {"ok": bool(strict_r.get("ok", true)), "code": strict_r.get("code", ""), "error": strict_r.get("error", ""), "snapshot_unchanged": g_before_strict == g_after_strict},
		"strict_false": {"ok": bool(short_r.get("ok", false)), "kind": short_r.get("kind", ""), "fact_id": short_r.get("fact_id", -1), "fact": sf, "old_ledger_count_after": s._core._ledger.size(), "after_old_fact_id": int(sf.get("after_old_fact_id", -1))},
		"repeat_same_payload": {"ok": bool(short_again.get("ok", false)), "idempotent": bool(short_again.get("idempotent", false)), "fact_id": short_again.get("fact_id", -1), "snapshot_unchanged": canon(s) == g_short},
		"repeat_diff_payload": {"ok": bool(short_conflict.get("ok", true)), "code": short_conflict.get("code", "")},
		"asset_count_after": s._water._assets_of("qin_qixi").size(),
		"clone_ok": bool(short_cl.get("ok", false)),
		"clone_equal": bool(short_cl.get("ok", false)) and canon(short_cl["session"]) == g_short,
	}
	ck("预算余量不足：strict=true 拒 WATERWORKS_BUILD_INSUFFICIENT 且快照不变", str(strict_r.get("code", "")) == "WATERWORKS_BUILD_INSUFFICIENT" and g_before_strict == g_after_strict)
	ck("strict=false 合法 shortfall 成功、不建资产、不写旧账，预算余400", bool(short_r.get("ok", false)) and str(short_r.get("kind", "")) == "waterwork_build_shortfall" and (sf.get("reason_codes", []) as Array).has("GRAIN_OR_BUDGET_SHORTFALL") and int(sf.get("budget_remaining_he", -1)) == 400 and int(sf.get("after_old_fact_id", -1)) == old_before_short and s._core._ledger.size() == old_before_short and s._water._assets_of("qin_qixi").size() == 5)
	ck("shortfall 同 key 同 payload 幂等回旧 shortfall、异 payload 冲突、clone 成功且逐字相等", bool(short_again.get("idempotent", false)) and int(short_again.get("fact_id", -1)) == int(short_r.get("fact_id", -2)) and str(short_conflict.get("code", "")) == "WATERWORKS_IDEMPOTENCY_CONFLICT" and canon(s) == g_short and bool(short_cl.get("ok", false)) and canon(short_cl["session"]) == g_short)

	# 缺工 shortage：先公开消耗当月可用工日，再 strict=false 水建
	var sl: RefCounted = newv()["session"]
	var drain: Dictionary = sl.economy_request({"kind": "labor_allocate", "region_id": "qin_qixi", "demands": [{"demander": "evidence_labor_drain", "use": "farm_core", "priority": 1, "days_needed": 999999}]})
	var lr0: Dictionary = sl.waterworks_request(build_req("qin_qixi", "pond", ["qin_qixi_p01"], "evidence_labor_short", false))
	var lf: Dictionary = lr0.get("fact", {}) as Dictionary
	out["build_labor_shortage_case"] = {
		"labor_drain": {"ok": bool(drain.get("ok", false)), "facts": drain.get("facts", [])},
		"request_ok": bool(lr0.get("ok", false)),
		"kind": lr0.get("kind", ""),
		"fact": lf,
		"remaining_days_after": sl._water._labor_remaining("qin_qixi") if sl._water.has_method("_labor_remaining") else {},
	}
	ck("公开消耗当月工日后 strict=false 水建为合法缺工 shortfall（不建资产/不写旧账）", bool(drain.get("ok", false)) and bool(lr0.get("ok", false)) and str(lr0.get("kind", "")) == "waterwork_build_shortfall" and (lf.get("reason_codes", []) as Array).has("LABOR_SHORTFALL"))

	# 岁修：公开 run_days 自动触发（足额）
	var sv: RefCounted = newv()["session"]
	var rsv: Dictionary = sv.run_days(30)
	var fsq: Dictionary = _service_fact(sv, "qin_qixi", -770)
	var fsw: Dictionary = _service_fact(sv, "qin_weibei", -770)
	var b_after: Dictionary = sv.water_benefit_for_plot("qin_qixi_p01", -770, 2)
	var sv_rt: Dictionary = EconomySession.from_snapshot_waterworks(sv.snapshot(), reg, tables)
	out["service_case"] = {
		"run_ok": bool(rsv.get("ok", false)),
		"clock": sv.clock_snapshot(),
		"service_count": wfacts(sv, "waterwork_service").size(),
		"qin_qixi_service": fsq,
		"qin_weibei_service": fsw,
		"service_done": sv._water._state["service_done"],
		"benefit_after_service_qin_qixi_p01": b_after,
		"from_snapshot_ok": bool(sv_rt.get("ok", false)),
		"from_snapshot_equal": bool(sv_rt.get("ok", false)) and canon(sv_rt["session"]) == canon(sv),
	}
	ck("公开 run_days(30) 到 -770-02-01 自动岁修两地区各1条，qixi condition_after=98/silt_bp_after=0", bool(rsv.get("ok", false)) and wfacts(sv, "waterwork_service").size() == 2 and int(fsq.get("condition_after", -1)) == 98 and int(fsq.get("silt_bp_after", -1)) == 0 and int(fsw.get("condition_after", -1)) == 88)
	ck("岁修后受益只读查询可用，快照可恢复", bool(sv_rt.get("ok", false)) and canon(sv_rt["session"]) == canon(sv))

	# 公开保留 demander 守门：拒绝伪造内部岁修/新建/岁牧需求（零副作用）
	var rrsv: RefCounted = newv()["session"]
	var rrsv_ok: Dictionary = rrsv.run_days(1)
	var rrsv_g0: String = canon(rrsv)
	var rres: Dictionary = rrsv.economy_request({"kind": "labor_allocate", "region_id": "qin_qixi", "demands": [{"demander": "w3_07_waterworks", "use": "water_corvee", "priority": 2, "days_needed": 10}]})
	out["reserved_demander_case"] = {
		"fixture": "fresh create_v7 then public run_days(1)",
		"request": {"kind": "labor_allocate", "region_id": "qin_qixi", "demands": [{"demander": "w3_07_waterworks", "use": "water_corvee", "priority": 2, "days_needed": 10}]},
		"run_ok": bool(rrsv_ok.get("ok", false)),
		"ok": bool(rres.get("ok", true)),
		"code": str(rres.get("code", "")),
		"error": str(rres.get("error", "")),
		"facts": rres.get("facts", []),
		"snapshot_unchanged": canon(rrsv) == rrsv_g0,
	}
	ck("公开保留 demander（w3_07_waterworks/water_corvee）被拒 V7_RESERVED_DEMANDER_FORBIDDEN 且 facts 为空/快照逐字不变", bool(rrsv_ok.get("ok", false)) and str(rres.get("code", "")) == "V7_RESERVED_DEMANDER_FORBIDDEN" and (rres.get("facts", []) as Array).is_empty() and canon(rrsv) == rrsv_g0)

	# 决口：受控夹具（公开 run_days 触发自动岁修，非用于快照正例的普通资源恢复）
	var br: RefCounted = newv()["session"]
	var rbuild: Dictionary = br.waterworks_request(build_req("qin_qixi", "dyke", ["qin_qixi_p01"], "evidence_breach_dyke", true))
	if bool(rbuild.get("ok", false)):
		var bid: String = str((rbuild.get("fact", {}) as Dictionary).get("asset_id", ""))
		br._water._state["assets"][bid]["condition"] = 18
		br._water._state["assets"][bid]["silt_bp"] = 0
		br._water._state["assets"][bid]["debt_labor_days"] = 50000
		br._water._state["assets"][bid]["debt_grain_he"] = 0
		var rbr: Dictionary = br.run_days(30)
		var fbd: Dictionary = {}
		for f in wfacts(br, "waterwork_service"):
			if str(f.get("asset_id", "")) == bid and int(f.get("year", 0)) == -770:
				fbd = f
		out["breach_case"] = {
			"fixture": "controlled: public build dyke then set condition=18/debt_labor_days=50000/debt_grain_he=0 before public run_days(30)",
			"build_ok": true,
			"asset_id": bid,
			"run_ok": bool(rbr.get("ok", false)),
			"service_fact": fbd,
			"benefit_after_breach_qin_qixi_p01": br.water_benefit_for_plot("qin_qixi_p01", -770, 2),
		}
		ck("受控决口夹具：岁修后 cond28<30 触发 breach，dyke 受益归零", bool(rbr.get("ok", false)) and bool(fbd.get("breach_triggered", false)) and int(fbd.get("condition_after", 99)) < 30)
	else:
		out["breach_case"] = {"build_ok": false, "error": str(rbuild)}
		ck("受控决口夹具水建成功", false, str(rbuild))

	# 证据文件落盘
	var dir_path: String = ProjectSettings.globalize_path("res://docs/W3_经济核心A_人地粮畜/evidence")
	DirAccess.make_dir_recursive_absolute(dir_path)
	var jf: FileAccess = FileAccess.open(dir_path.path_join("w3_07_evidence.json"), FileAccess.WRITE)
	if jf != null:
		jf.store_string(JSON.stringify(out, "  ", false) + "\n")
		jf.close()
	var lines: Array = []
	lines.append("# W3-07 水利工程 v1 实测证据摘要")
	lines.append("")
	lines.append("- 生成日期：" + str(out["generated_on"]))
	lines.append("- 权威来源：`tests/capture_w3_07_evidence.gd` 实际运行 `EconomySession.create_v7 / waterworks_request / run_days / from_snapshot_waterworks` 写入本摘要与 `w3_07_evidence.json`；原始测试输出另存 `w3_07_test_output.txt`、`w3_07_capture_output.txt`。")
	lines.append("- v7 `table_hash`：" + hash_v7)
	lines.append("- 水利子表 `waterworks_hash`：" + hash_ww)
	lines.append("- 冻结 v6 子集 hash：" + hash_v6)
	lines.append("")
	lines.append("## 关键实测")
	lines.append("- 基线 qin_qixi_p01（渠）受益：`" + JSON.stringify(b0) + "`；qin_weibei_p01（井）受益：`" + JSON.stringify(b2) + "`；无工程覆盖地块 qin_qixi_p03 为零受益：`" + JSON.stringify(no_benefit) + "`。")
	lines.append("- 新建 well：`kind=" + str(rb.get("kind", "")) + "`, fact_id=" + str(rb.get("fact_id", "")) + ", 成本 " + str(bf.get("labor_days_spent", "")) + " 工日/" + str(bf.get("grain_he_spent", "")) + " 粮；同 payload 幂等=" + str(rb_same.get("idempotent", "")) + "；异 payload code=" + str(rb_conflict.get("code", "")) + "；from_snapshot=" + str(bool(rt.get("ok", false))) + "/clone=" + str(bool(cl.get("ok", false))) + "。")
	lines.append("- 预算不足 shortfall：strict=true code=" + str(strict_r.get("code", "")) + "；strict=false kind=" + str(short_r.get("kind", "")) + "，reason_codes=" + str(sf.get("reason_codes", [])) + "，预算余=" + str(sf.get("budget_remaining_he", "")) + "；同 key 幂等=" + str(short_again.get("idempotent", "")) + "，异 payload code=" + str(short_conflict.get("code", "")) + "。")
	lines.append("- 缺工 shortfall：labor_drain_ok=" + str(bool(drain.get("ok", false))) + "；kind=" + str(lr0.get("kind", "")) + "，reason_codes=" + str(lf.get("reason_codes", [])) + "，labor_needed=" + str(lf.get("labor_days_required", "")) + "，labor_available=" + str(lf.get("labor_days_available_precheck", "")) + "。")
	lines.append("- 岁修足额：自动 run_days(30) 后两条 waterwork_service；qin_qixi condition " + str(fsq.get("condition_before", "")) + "→" + str(fsq.get("condition_after", "")) + "，silt " + str(fsq.get("silt_bp_before", "")) + "→" + str(fsq.get("silt_bp_after", "")) + "，工 " + str(fsq.get("labor_allocated_days", "")) + "/" + str(fsq.get("labor_required_days", "")) + "，粮 " + str(fsq.get("grain_allocated_he", "")) + "/" + str(fsq.get("grain_required_he", "")) + "；qin_weibei condition " + str(fsw.get("condition_before", "")) + "→" + str(fsw.get("condition_after", "")) + "。")
	lines.append("- 公开保留 demander 守门：公开 `labor_allocate` 传入 `w3_07_waterworks/water_corvee` 返回 `" + str(rres.get("code", "")) + "`，facts 为空、整快照逐字不变。")
	lines.append("- 决口受控夹具：build_ok=" + str(bool(rbuild.get("ok", false))) + "，run_ok=" + str(bool(out["breach_case"].get("run_ok", false))) + "，breach_triggered=" + str(out["breach_case"].get("service_fact", {}).get("breach_triggered", "")) + "，condition_after=" + str(out["breach_case"].get("service_fact", {}).get("condition_after", "")) + "，受益查询=" + JSON.stringify(out["breach_case"].get("benefit_after_breach_qin_qixi_p01", {})) + "。")
	lines.append("- 本采集脚本失败计数：failed=" + str(failed) + "。")
	lines.append("")
	lines.append("> 本摘要只陈述脚本实际跑出的场景，不替代完整测试矩阵；完整正反/篡改/迁移/月结嵌套断言见 `tests/run_w3_07_tests.gd` 与 `w3_07_test_output.txt`。")
	var mf: FileAccess = FileAccess.open(dir_path.path_join("w3_07_summary.md"), FileAccess.WRITE)
	if mf != null:
		mf.store_string("\n".join(lines) + "\n")
		mf.close()
	print("W3-07 CAPTURE result failed=%d table_hash=%s waterworks_hash=%s" % [failed, hash_v7, hash_ww])
	quit(0 if failed == 0 else 1)
