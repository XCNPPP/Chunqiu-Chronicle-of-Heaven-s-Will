extends SceneTree
## W3-01 证据采集：从真实 EconomySession 初值生成证据 JSON，不手填数字。
## 无头运行：Godot…console.exe --headless --path N1_灰盒 --script res://tests/capture_w3_01_evidence.gd
## 只读表/会话；仅写 docs/W3…/evidence/w3_01_initial_population_labor.json，不写存档。

const EconomyLoader = preload("res://godot/scripts/economy/economy_loader.gd")
const EconomySession = preload("res://godot/scripts/economy/economy_session.gd")
const DataCatalog = preload("res://godot/scripts/core/data_catalog.gd")
const EVIDENCE_PATH := "res://docs/W3_经济核心A_人地粮畜/evidence/w3_01_initial_population_labor.json"
const NATIONS := ["QIN", "JIN", "QI", "CHU"]


func _initialize() -> void:
	call_deferred("_run")


func _cohort_pop(c: Dictionary) -> int:
	var n: int = 0
	for sex in ["male", "female"]:
		for v in c[sex + "_age_counts"]:
			n += int(v)
	return n


func _cohort_summary(c: Dictionary) -> Dictionary:
	var male: int = 0
	var female: int = 0
	for v in c["male_age_counts"]:
		male += int(v)
	for v in c["female_age_counts"]:
		female += int(v)
	return {
		"class_id": str(c["class_id"]),
		"status": str(c["status"]),
		"households": int(c["households"]),
		"male_total": male,
		"female_total": female,
		"total": male + female,
		"male_age_buckets": (c["male_age_counts"] as Array).size(),
		"female_age_buckets": (c["female_age_counts"] as Array).size(),
		"under_16": _range_sum(c, 0, 15),
		"age_16_59": _range_sum(c, 16, 59),
		"age_60_plus": int(c["male_age_counts"][60]) + int(c["female_age_counts"][60]),
	}


func _range_sum(c: Dictionary, lo: int, hi: int) -> int:
	var n: int = 0
	for age in range(lo, hi + 1):
		n += int(c["male_age_counts"][age]) + int(c["female_age_counts"][age])
	return n


func _region_summary(region: Dictionary) -> Dictionary:
	var cohorts: Array = []
	var total: int = 0
	var regular: int = 0
	var hidden: int = 0
	var refugee: int = 0
	for c in region["cohorts"]:
		var s: Dictionary = _cohort_summary(c)
		cohorts.append(s)
		total += int(s["total"])
		match str(s["status"]):
			"regular": regular += int(s["total"])
			"hidden": hidden += int(s["total"])
			"refugee": refugee += int(s["total"])
	cohorts.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if str(a["class_id"]) == str(b["class_id"]):
			return str(a["status"]) < str(b["status"])
		return str(a["class_id"]) < str(b["class_id"]))
	return {
		"id": str(region["id"]),
		"name": str(region["name"]),
		"nation_id": str(region["nation_id"]),
		"cohort_count": cohorts.size(),
		"population_total": total,
		"population_regular": regular,
		"population_hidden": hidden,
		"population_refugee": refugee,
		"cohorts": cohorts,
	}


func _nation_table_summary(regions: Array, nid: String) -> Dictionary:
	var rows: Array = []
	var total: int = 0
	for r in regions:
		if str(r["nation_id"]) != nid:
			continue
		var s: Dictionary = _region_summary(r)
		total += int(s["population_total"])
		rows.append({"id": s["id"], "name": s["name"], "cohort_count": s["cohort_count"], "population_total": s["population_total"], "population_regular": s["population_regular"], "population_hidden": s["population_hidden"], "population_refugee": s["population_refugee"]})
	return {"nation_id": nid, "region_count": rows.size(), "population_total": total, "regions": rows}


func _labor_summary(res: Dictionary) -> Dictionary:
	if not bool(res.get("ok", false)):
		return {"ok": false, "code": str(res.get("code", ""))}
	var l: Dictionary = res["labor"]
	var alloc: Dictionary = l["allocated_by_use"]
	var demands: Array = []
	for d in l["demands"]:
		demands.append(str(d.get("use", "")))
	return {
		"ok": true,
		"year": int(l["year"]),
		"month": int(l["month"]),
		"raw_days": int(l["raw_days"]),
		"available_days": int(l["available_days"]),
		"allocated_by_use": alloc.duplicate(true),
		"remaining_days": int(l["remaining_days"]),
		"non_agri_placeholder_days": l["non_agri_placeholder_days"].duplicate(true),
		"demand_count": demands.size(),
		"demand_uses_in_order": demands,
	}


func _canon(v: Variant) -> String:
	return JSON.stringify(v, "", true)


func _active_pop(session: RefCounted) -> int:
	var snap: Dictionary = session.snapshot()
	var n: int = 0
	for reg in snap["economy"]["state"]["regions"].values():
		for c in reg["cohorts"]:
			n += _cohort_pop(c)
	return n


func _three_year_replay(seed: int, tables: Dictionary, clock_cfg: Dictionary, registry: Dictionary) -> Dictionary:
	var cr: Dictionary = EconomySession.create(seed, clock_cfg, registry, "QIN", tables, {})
	if not bool(cr.get("ok", false)):
		return {"ok": false, "error": str(cr.get("error", ""))}
	var s: RefCounted = cr["session"]
	var years: Array = []
	for yi in range(3):
		var rr: Dictionary = s.run_days(360)
		if not bool(rr.get("ok", false)):
			return {"ok": false, "error": "year %d: %s" % [yi + 1, str(rr.get("error", ""))]}
		var snap: Dictionary = s.snapshot()
		var counts: Dictionary = {}
		for f in snap["economy"]["ledger"]:
			var k: String = str(f["kind"])
			counts[k] = int(counts.get(k, 0)) + 1
		var labor_by_region: Dictionary = {}
		for rid in snap["economy"]["state"]["regions"].keys():
			var l: Dictionary = s.preview_labor(str(rid))["labor"]
			labor_by_region[str(rid)] = {
				"year": int(l["year"]),
				"month": int(l["month"]),
				"raw_days": int(l["raw_days"]),
				"available_days": int(l["available_days"]),
				"remaining_days": int(l["remaining_days"]),
			}
		years.append({
			"year_index": yi + 1,
			"days_run": int(rr["days_run"]),
			"years_finished": int(rr["years_finished"]),
			"clock_after": rr["clock"].duplicate(true),
			"population_total_active": _active_pop(s),
			"labor_by_region": labor_by_region,
			"ledger_fact_counts": counts,
			"ledger_size": (snap["economy"]["ledger"] as Array).size(),
			"snapshot_sha256": _canon(snap).sha256_text(),
		})
	return {"ok": true, "seed": seed, "years": years, "final_snapshot_sha256": str(years[-1]["snapshot_sha256"])}


func _behavior_evidence(tables: Dictionary, clock_cfg: Dictionary, registry: Dictionary) -> Dictionary:
	var replay_a: Dictionary = _three_year_replay(42, tables, clock_cfg, registry)
	var replay_b: Dictionary = _three_year_replay(42, tables, clock_cfg, registry)
	var deterministic: bool = bool(replay_a.get("ok", false)) and bool(replay_b.get("ok", false)) and _canon(replay_a["years"]) == _canon(replay_b["years"])
	var out: Dictionary = {
		"three_year_replay_seed42_qin": replay_a,
		"same_seed_repeat_identical_yearly_hashes": deterministic,
	}
	# 合法短缺：需求超过可用工日不是错误，成功分配、shortfall 记账、余 0。
	var cr_short: Dictionary = EconomySession.create(42, clock_cfg, registry, "QIN", tables, {})
	var s_short: RefCounted = cr_short["session"]
	var before_short: String = _canon(s_short.snapshot())
	var short_res: Dictionary = s_short.economy_request({"kind": "labor_allocate", "region_id": "qin_qixi", "demands": [
		{"demander": "沟洫", "use": "water_corvee", "priority": 2, "days_needed": 50000},
	]})
	var fl: Array = short_res.get("facts", [])
	out["legal_shortage"] = {
		"request": {"kind": "labor_allocate", "region_id": "qin_qixi", "demands": [{"demander": "沟洫", "use": "water_corvee", "priority": 2, "days_needed": 50000}]},
		"ok": bool(short_res.get("ok", false)),
		"code": str(short_res.get("code", "")),
		"fact": fl[0] if fl.size() > 0 else {},
		"state_changed": _canon(s_short.snapshot()) != before_short,
		"remaining_days_after": int(s_short.preview_labor("qin_qixi")["labor"]["remaining_days"]),
	}
	# 非法事务（第二项优先级错配）：第一项也不能落账；快照逐字节不变且下一合法请求不跳号。
	var cr_bad: Dictionary = EconomySession.create(42, clock_cfg, registry, "QIN", tables, {})
	var s_bad: RefCounted = cr_bad["session"]
	var before_bad: String = _canon(s_bad.snapshot())
	var bad_req: Dictionary = {"kind": "labor_allocate", "region_id": "qin_qixi", "demands": [
		{"demander": "合法的前项", "use": "farm_core", "priority": 1, "days_needed": 100},
		{"demander": "非法的后项", "use": "farm_core", "priority": 2, "days_needed": 10},
	]}
	var bad_res: Dictionary = s_bad.economy_request(bad_req)
	var after_bad: String = _canon(s_bad.snapshot())
	var next_good: Dictionary = s_bad.economy_request({"kind": "labor_allocate", "region_id": "qin_qixi", "demands": [{"demander": "之后合法", "use": "farm_core", "priority": 1, "days_needed": 5}]})
	out["invalid_transaction_rollback"] = {
		"request": bad_req,
		"ok": bool(bad_res.get("ok", false)),
		"code": str(bad_res.get("code", "")),
		"message": str(bad_res.get("message", "")),
		"snapshot_unchanged": before_bad == after_bad,
		"snapshot_before_sha256": before_bad.sha256_text(),
		"snapshot_after_sha256": after_bad.sha256_text(),
		"next_valid_request_id": int(next_good["facts"][0]["request_id"]) if bool(next_good.get("ok", false)) else -1,
	}
	# 直接核心入口：无外层 checkpoint 可回滚时，也必须整笔拒绝且不消耗 request_id。
	var cr_core: Dictionary = EconomySession.create(42, clock_cfg, registry, "QIN", tables, {})
	var s_core: RefCounted = cr_core["session"]
	var before_core: String = _canon(s_core._core.snapshot())
	var core_res: Dictionary = s_core._core.request_labor_allocation("qin_qixi", [
		{"demander": "合法的前项", "use": "farm_core", "priority": 1, "days_needed": 100},
		{"demander": "非法的后项", "use": "farm_core", "priority": 2, "days_needed": 10},
	])
	out["direct_core_invalid_atomic"] = {
		"ok": bool(core_res.get("ok", false)),
		"code": str(core_res.get("code", "")),
		"core_snapshot_unchanged": before_core == _canon(s_core._core.snapshot()),
		"next_request_id_after": int(s_core._core.snapshot()["next_request_id"]),
		"next_fact_id_after": int(s_core._core.snapshot()["next_fact_id"]),
	}
	# 快照负向：内部自洽的伪造工日 raw 被拒；原始会话不参与修改。
	var cr_tamper: Dictionary = EconomySession.create(42, clock_cfg, registry, "QIN", tables, {})
	var s_tamper: RefCounted = cr_tamper["session"]
	var tamper_before: String = _canon(s_tamper.snapshot())
	var forged: Dictionary = s_tamper.snapshot().duplicate(true)
	var lm: Dictionary = forged["economy"]["state"]["regions"]["qin_qixi"]["labor_month"]
	lm["raw_days"] = 63406
	lm["available_days"] = 57065
	lm["allocated_by_use"]["domestic"] = 5706
	lm["remaining_days"] = 51359
	forged["economy"]["state"]["regions"]["qin_qixi"]["labor_raw_basis"] = 63406
	var tamper_res: Dictionary = EconomySession.from_snapshot(forged, registry, tables)
	out["snapshot_forged_labor_rejected"] = {
		"ok": bool(tamper_res.get("ok", false)),
		"error": str(tamper_res.get("error", "")),
		"original_session_unchanged": _canon(s_tamper.snapshot()) == tamper_before,
	}
	# clone 独立性：克隆改动不污染原；原再改动后，先前 clone 的完整快照逐字符不变。
	var cr_clone: Dictionary = EconomySession.create(42, clock_cfg, registry, "QIN", tables, {})
	var s_clone: RefCounted = cr_clone["session"]
	var orig0: String = _canon(s_clone.snapshot())
	var cl_res: Dictionary = s_clone.clone()
	var clone_s: RefCounted = cl_res["session"]
	var clone_act: Dictionary = clone_s.economy_request({"kind": "labor_allocate", "region_id": "qin_qixi", "demands": [{"demander": "clone", "use": "farm_core", "priority": 1, "days_needed": 10}]})
	var orig_unchanged_after_clone: bool = _canon(s_clone.snapshot()) == orig0
	var clone_text_after: String = _canon(clone_s.snapshot())
	var orig_act: Dictionary = s_clone.economy_request({"kind": "labor_allocate", "region_id": "qin_qixi", "demands": [{"demander": "orig", "use": "farm_core", "priority": 1, "days_needed": 20}]})
	out["clone_independence"] = {
		"clone_ok": bool(cl_res.get("ok", false)),
		"clone_action_ok": bool(clone_act.get("ok", false)),
		"original_unchanged_after_clone_action": orig_unchanged_after_clone,
		"original_action_ok": bool(orig_act.get("ok", false)),
		"previous_clone_snapshot_identical_after_original_action": clone_text_after == _canon(clone_s.snapshot()),
	}
	return out


func _run() -> void:
	var tr: Dictionary = EconomyLoader.load_tables()
	var cfg: Dictionary = DataCatalog.load_clock_config()
	var regdoc: Dictionary = DataCatalog.load_state_registry()
	if not bool(tr.get("ok", false)) or not bool(cfg.get("ok", false)) or not bool(regdoc.get("ok", false)):
		print("EVIDENCE_FAIL ", tr.get("error", ""), " ", cfg.get("error", ""), " ", regdoc.get("error", ""))
		quit(1)
		return
	var tables: Dictionary = tr["tables"]
	var raw_registry: Dictionary = regdoc["data"]
	var clock_cfg: Dictionary = cfg["data"]
	var table_regions: Array = tables["regions"]["regions"]
	var full_by_nation: Dictionary = {}
	var full_region_count: int = 0
	var full_population: int = 0
	for nid in NATIONS:
		var ns: Dictionary = _nation_table_summary(table_regions, nid)
		full_by_nation[nid] = ns
		full_region_count += int(ns["region_count"])
		full_population += int(ns["population_total"])
	var sessions: Dictionary = {}
	for nid in NATIONS:
		var cr: Dictionary = EconomySession.create(42, clock_cfg, raw_registry, nid, tables, {})
		if not bool(cr.get("ok", false)):
			print("EVIDENCE_FAIL create ", nid, " ", cr.get("error", ""))
			quit(1)
			return
		var s: RefCounted = cr["session"]
		var snap: Dictionary = s.snapshot()
		var state: Dictionary = snap["economy"]["state"]
		var rids: Array = []
		for rig in state["regions"].keys():
			rids.append(str(rig))
		rids.sort()
		var sess_regions: Array = []
		var sess_pop: int = 0
		var lab_by_rid: Dictionary = {}
		for rid in rids:
			var rs: Dictionary = _region_summary(state["regions"][rid])
			sess_regions.append(rs)
			sess_pop += int(rs["population_total"])
			lab_by_rid[str(rid)] = _labor_summary(s.preview_labor(str(rid)))
		var foreign_res: Dictionary = s.preview_labor(str(full_by_nation["JIN" if nid != "JIN" else "QIN"]["regions"][0]["id"]))
		sessions[nid] = {
			"nation_id": str(s.nation_id()),
			"active_nation_id": str(state["active_nation_id"]),
			"active_region_ids": rids,
			"active_region_count": rids.size(),
			"population_total_active": sess_pop,
			"full_nation_table_population": int(full_by_nation[nid]["population_total"]),
			"w1_rules_keys": snap["rules"].keys().size(),
			"w1_schema_version": int(snap["rules"]["schema_version"]),
			"w3_schema_version": int(snap["w3_schema_version"]),
			"w3_table_hash": s.table_hash(),
			"regions": sess_regions,
			"initial_labor_by_region": lab_by_rid,
			"cross_nation_preview_code": str(foreign_res.get("code", "")),
		}
	var evidence: Dictionary = {
		"evidence_id": "w3_01_initial_population_labor",
		"schema_version": 1,
		"step": "W3-01",
		"generated_on": Time.get_date_string_from_system(true),
		"generated_by": "tests/capture_w3_01_evidence.gd via real EconomyLoader/EconomySession.create(seed=42) and preview_labor; no hand-authored values",
		"tables": {
			"table_hash": str(tr["table_hash"]),
			"population_params_path": "data/w3/w3_population_params.json",
			"regions_path": "data/w3/w3_regions.json",
			"params_schema": "data/schema/w3_population_params.schema.json",
			"regions_schema": "data/schema/w3_regions.schema.json",
		},
		"four_nation_full_table": {
			"region_count": full_region_count,
			"population_total": full_population,
			"by_nation": full_by_nation,
		},
		"sessions_seed_42": sessions,
		"boundary_note": "每会话 EconomyState 仅含 active_nation_id 的两地区；full_nation_table_population 仅来自全表静态摘要，不进入任何单会话状态。",
		"behavior_evidence": _behavior_evidence(tables, clock_cfg, raw_registry),
	}
	var f: FileAccess = FileAccess.open(EVIDENCE_PATH, FileAccess.WRITE)
	if f == null:
		print("EVIDENCE_FAIL write ", EVIDENCE_PATH, " err=", FileAccess.get_open_error())
		quit(1)
		return
	f.store_string(JSON.stringify(evidence, "  ", false) + "\n")
	f.close()
	print("EVIDENCE_WRITTEN ", EVIDENCE_PATH)
	print("TABLE_HASH ", str(tr["table_hash"]))
	print("FULL_TABLE regions=%d population=%d" % [full_region_count, full_population])
	for nid in NATIONS:
		var sd: Dictionary = sessions[nid]
		print("SESSION %s active=%s regions=%s pop=%d full_nation_pop=%d w1_keys=%d hash_match=%s cross_preview=%s" % [nid, sd["active_nation_id"], str(sd["active_region_ids"]), int(sd["population_total_active"]), int(sd["full_nation_table_population"]), int(sd["w1_rules_keys"]), str(str(sd["w3_table_hash"]) == str(tr["table_hash"])), sd["cross_nation_preview_code"]])
		for rd in sd["regions"]:
			var l: Dictionary = sd["initial_labor_by_region"][rd["id"]]
			print("  REGION %s %s total=%d regular=%d hidden=%d refugee=%d cohorts=%d" % [rd["id"], rd["name"], int(rd["population_total"]), int(rd["population_regular"]), int(rd["population_hidden"]), int(rd["population_refugee"]), int(rd["cohort_count"])])
			print("    LABOR %s raw=%d avail=%d domestic=%d remaining=%d allocated_sum=%d non_agri=%s" % [rd["id"], int(l["raw_days"]), int(l["available_days"]), int(l["allocated_by_use"]["domestic"]), int(l["remaining_days"]), int(l["allocated_by_use"]["domestic"]) + int(l["remaining_days"]), str(l["non_agri_placeholder_days"])])
	print("EVIDENCE_OK")
	quit(0)
