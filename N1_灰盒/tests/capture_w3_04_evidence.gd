extends SceneTree
## W3-04 真实运行证据采集（只读经济数据，写唯一证据 JSON；不修改输出日志/既有证据）。
const EconomyLoader = preload("res://godot/scripts/economy/economy_loader.gd")
const EconomySession = preload("res://godot/scripts/economy/economy_session.gd")
const DataCatalog = preload("res://godot/scripts/core/data_catalog.gd")
func _initialize() -> void: call_deferred("_run")
func _run() -> void:
	var lr: Dictionary = EconomyLoader.load_tables_v4()
	if not bool(lr.get("ok", false)): push_error(str(lr)); quit(1); return
	var tables: Dictionary = lr["tables"]
	var clock: Dictionary = DataCatalog.load_clock_config()["data"]
	var reg: Dictionary = DataCatalog.load_state_registry()["data"]
	var out: Dictionary = {"generated_on": Time.get_date_string_from_system(true), "suite": "W3-04 粮仓与损耗", "table_hash": str(lr["table_hash"]), "authority": "实测 EconomySession.create_v4 / run_days / economy_request；本文件由脚本写入", "initial_by_nation": {}, "qin_qixi_run": {}}
	for nid in ["QIN","JIN","QI","CHU"]:
		var sr: Dictionary = EconomySession.create_v4(42, clock, reg, nid, tables)
		if not bool(sr.get("ok", false)): push_error(str(sr)); quit(1); return
		var s: RefCounted = sr["session"]
		var gs: Dictionary = {}
		for rid in s._core._ordered_region_ids():
			var g: Dictionary = s._core._state["granaries"]["regions"][rid]
			gs[str(rid)] = {"granary_id": g["granary_id"], "capacity_he": g["capacity_he"], "accounts": g["accounts"].duplicate(true), "total_he": s._core.GranaryV4._total(g), "lot_count": (g["lots"] as Array).size()}
		out["initial_by_nation"][nid] = gs
	# 正常经营一年 + 二月真实播种（独立会话）
	var s2: RefCounted = EconomySession.create_v4(42, clock, reg, "QIN", tables)["session"]
	var r1: Dictionary = s2.run_days(390)
	if not bool(r1.get("ok", false)): push_error(str(r1)); quit(1); return
	var before: int = int(s2._core.GranaryV4._balance(s2._core._state["granaries"]["regions"]["qin_qixi"], "seed", "millet"))
	var s3: RefCounted = EconomySession.create_v4(42, clock, reg, "QIN", tables)["session"]
	var r30: Dictionary = s3.run_days(30)
	s3.run_days(30)
	var sowr: Dictionary = s3.economy_request({"kind":"sow","region_id":"qin_qixi","plot_id":"qin_qixi_p01","crop_id":"millet","area_mu":10,"strict":true})
	var hr: Dictionary = s2.economy_request({"kind":"harvest","region_id":"qin_qixi","plot_id":"qin_qixi_p02"})
	if not bool(hr.get("ok", false)): push_error(str(hr)); quit(1); return
	var spoils: Array = []
	var refills: Array = []
	var hvs: Array = []
	for f in s2._core._ledger:
		if str(f["kind"]) == "spoilage_loss" and str(f["region_id"]) == "qin_qixi": spoils.append(f)
		if str(f["kind"]) == "relief_refill": refills.append(f)
		if str(f["kind"]) == "harvest_yield": hvs.append(f)
	var dec: Dictionary = spoils[-1]
	var back: Dictionary = EconomySession.from_snapshot(s2.snapshot(), reg, tables)
	out["qin_qixi_run"] = {"days_run": r1["days_run"], "clock": r1["clock"], "harvest_response_ok": bool(hr.get("ok", false)), "harvest_facts": hvs, "spoilage_fact_count": spoils.size(), "spoilage_total_he": spoils[-1]["total_loss_he"], "last_month_spoilage": dec, "relief_refill": refills, "roundtrip_ok": bool(back.get("ok", false)), "final_granary": s2._core._state["granaries"]["regions"]["qin_qixi"].duplicate(true)}
	var s4: RefCounted = EconomySession.create_v4(42, clock, reg, "QIN", tables)["session"]
	var fill: int = int(s4._core._state["granaries"]["regions"]["qin_qixi"]["capacity_he"]) - s4._core.GranaryV4._total(s4._core._state["granaries"]["regions"]["qin_qixi"]) - 1
	var fr: Dictionary = s4.economy_request({"kind":"store","region_id":"qin_qixi","crop_id":"millet","account":"general","qty_he":fill,"reason":"external_store"})
	var runf: Dictionary = s4.run_days(390)
	var hf: Dictionary = s4.economy_request({"kind":"harvest","region_id":"qin_qixi","plot_id":"qin_qixi_p02"})
	var of: Array = []
	var posted: Array = []
	for f in s4._core._ledger:
		if str(f["kind"]) == "overflow_loss": of.append(f)
		if str(f["kind"]) == "harvest_yield": posted.append(f)
	out["overflow_case"] = {"fill_store_ok": bool(fr.get("ok", false)), "fill_qty_he": fill, "run_ok": bool(runf.get("ok", false)), "harvest_ok": bool(hf.get("ok", false)), "overflow_facts": of, "posted_harvest": posted, "final_total_he": s4._core.GranaryV4._total(s4._core._state["granaries"]["regions"]["qin_qixi"]), "capacity_he": s4._core._state["granaries"]["regions"]["qin_qixi"]["capacity_he"]}
	out["sow_case"] = {"run30_ok": bool(r30.get("ok", false)), "millet_seed_before": before, "sow_response": sowr, "millet_seed_after": s3._core.GranaryV4._balance(s3._core._state["granaries"]["regions"]["qin_qixi"], "seed", "millet")}
	# 最坏空容边界：同一真实成熟基座快照，外部入库精确填至各空容后真实 harvest，再快照往返。
	var pre: RefCounted = EconomySession.create_v4(42, clock, reg, "QIN", tables)["session"]
	var pr: Dictionary = pre.run_days(390)
	var pg: Dictionary = pre._core._state["granaries"]["regions"]["qin_qixi"]
	var free0: int = int(pg["capacity_he"]) - pre._core.GranaryV4._total(pre._core._state["granaries"]["regions"]["qin_qixi"])
	var cap_cases: Array = []
	var probe_res: Dictionary = EconomySession.from_snapshot(pre.snapshot(), reg, tables)
	var hp: Dictionary = probe_res["session"].economy_request({"kind":"harvest","region_id":"qin_qixi","plot_id":"qin_qixi_p02"})
	var net0: int = int(hp["facts"][0]["output_units"])
	var plan0: int = probe_res["session"]._core._mul_bp(net0, int(tables["granary_params"]["seed_reserve_bp"]))
	for gapv in [0, 1, maxi(0, plan0 - 1), plan0, free0]:
		var gap: int = mini(int(gapv), free0)
		var cl: RefCounted = EconomySession.from_snapshot(pre.snapshot(), reg, tables)["session"]
		var fill2: int = free0 - gap
		var fill_ok: bool = true
		if fill2 > 0:
			fill_ok = bool(cl.economy_request({"kind":"store","region_id":"qin_qixi","crop_id":"millet","account":"general","qty_he":fill2,"reason":"external_store"}).get("ok", false))
		var hr2: Dictionary = cl.economy_request({"kind":"harvest","region_id":"qin_qixi","plot_id":"qin_qixi_p02"})
		var rec: Dictionary = {"gap_target_he": int(gapv), "empty_space_before_harvest_he": gap, "fill_qty_he": fill2, "fill_ok": fill_ok, "harvest_ok": bool(hr2.get("ok", false))}
		if bool(hr2.get("ok", false)):
			var fh: Dictionary = hr2["facts"][0]
			rec["output_units"] = int(fh["output_units"])
			rec["seed_reserve_bp"] = int(tables["granary_params"]["seed_reserve_bp"])
			rec["plan_he"] = plan0
			rec["seed_reserved_he"] = int(fh["seed_reserved_he"])
			rec["general_stored_he"] = int(fh["general_stored_he"])
			rec["stored_he"] = int(fh["stored_he"])
			rec["overflow_loss_he"] = int(fh["overflow_loss_he"])
			rec["capacity_he"] = int(fh["capacity_he"])
			var rr2: Dictionary = EconomySession.from_snapshot(cl.snapshot(), reg, tables)
			rec["roundtrip_ok"] = bool(rr2.get("ok", false))
			rec["roundtrip_equal"] = bool(rr2.get("ok", false)) and EconomyLoader.canonical_text(rr2["session"].snapshot()["economy"]) == EconomyLoader.canonical_text(cl.snapshot()["economy"])
			rec["roundtrip_error"] = str(rr2.get("error", ""))
		cap_cases.append(rec)
	out["capacity_boundary_cases"] = {"pre_run_ok": bool(pr.get("ok", false)), "probe_ok": bool(hp.get("ok", false)), "free0_he": free0, "cases": cap_cases}
	var misc_hits: int = 0
	var misc_nonzero_entries: int = 0
	for fm in spoils:
		if int(fm.get("misc_loss_bp_sampled", 0)) > 0: misc_hits += 1
		for em in fm.get("entries", []):
			if int(em.get("misc_loss_bp_applied", 0)) > 0: misc_nonzero_entries += 1
	out["misc_observation"] = {"region_id": "qin_qixi", "months": spoils.size(), "first_month": spoils[0], "hits": misc_hits, "positive_entry_count": misc_nonzero_entries, "authority": "全部为公开 run_days 月结真实事实；seed42 当前样本未必命中，边界/命中另由自动测试与真实空仓补证"}
	out["post_repair_scope"] = {"replay_authority": "from_snapshot_v4 重演 v4 粮仓全部动作/月结/岁末并复核 v3 派生农艺", "misc": "仓型 chance/max bp 表驱动，每仓每结月消耗一次既有 misc 域，仅并入 spoilage_loss", "stocktake_seed": "seed 含 hemp 全批全局 FIFO 盘亏", "relief": "岁末未保护补粮：只从 general 可用余量×bp 补至 relief 目标上限，不足记 shortfall；非已保护目标，需求保护待 W3-05/06/07 接入后验证", "round2": "day30 当月可尚未月结/已手工结清；账本事实必须被重演一一消费，幂等空产出与不可生成 kind 一律拒；公开 settle_month 只允许按 region_id 升序结算第一个未结区"}
	# ---- 第二轮复审修复实测（真实公开调用/真实快照，结果写入本证据）----
	var r2: Dictionary = {}
	var u30: RefCounted = EconomySession.create_v4(42, clock, reg, "QIN", tables)["session"]
	var u_run: Dictionary = u30.run_days(29)
	var u_before_rev: String = EconomyLoader.canonical_text(u30.snapshot())
	var u_rev: Dictionary = u30.economy_request({"kind": "settle_month", "region_id": "qin_weibei", "month_key": "-770-01"})
	var u_rev_unchanged: bool = EconomyLoader.canonical_text(u30.snapshot()) == u_before_rev
	var u_rt: Dictionary = EconomySession.from_snapshot(u30.snapshot(), reg, tables)
	var u_cl: Dictionary = u30.clone()
	r2["day30_unsettled"] = {"run_days": 29, "run_ok": bool(u_run.get("ok", false)), "clock": u30.clock_snapshot(), "settled_months_qixi": (u30._core._state["granaries"]["regions"]["qin_qixi"]["settled_months"] as Dictionary).keys(), "from_snapshot_ok": bool(u_rt.get("ok", false)), "clone_ok": bool(u_cl.get("ok", false)), "roundtrip_equal": bool(u_rt.get("ok", false)) and EconomyLoader.canonical_text(u_rt["session"].snapshot()) == EconomyLoader.canonical_text(u30.snapshot()), "error": str(u_rt.get("error", ""))}
	r2["reverse_order_public_call"] = {"ok": bool(u_rev.get("ok", false)), "code": str(u_rev.get("code", "")), "message": str(u_rev.get("message", "")), "facts": (u_rev.get("facts", []) as Array).size(), "snapshot_unchanged": u_rev_unchanged}
	var m_q: Dictionary = u30.economy_request({"kind": "settle_month", "region_id": "qin_qixi", "month_key": "-770-01"})
	var m_q_again: Dictionary = u30.economy_request({"kind": "settle_month", "region_id": "qin_qixi", "month_key": "-770-01"})
	var m_w: Dictionary = u30.economy_request({"kind": "settle_month", "region_id": "qin_weibei", "month_key": "-770-01"})
	var m_rolls: Dictionary = {}
	for f2 in u30._core._ledger:
		if str(f2["kind"]) == "spoilage_loss":
			m_rolls[str(f2["region_id"])] = int(f2["misc_roll"])
	var m_rt: Dictionary = EconomySession.from_snapshot(u30.snapshot(), reg, tables)
	var m_cl: Dictionary = u30.clone()
	r2["day30_manual_settled_forward_order"] = {"qixi_ok": bool(m_q.get("ok", false)), "qixi_repeat_already_applied": bool(m_q_again.get("already_applied", false)), "qixi_repeat_facts": (m_q_again.get("facts", []) as Array).size(), "weibei_ok": bool(m_w.get("ok", false)), "misc_rolls": m_rolls, "from_snapshot_ok": bool(m_rt.get("ok", false)), "clone_ok": bool(m_cl.get("ok", false)), "roundtrip_equal": bool(m_rt.get("ok", false)) and EconomyLoader.canonical_text(m_rt["session"].snapshot()) == EconomyLoader.canonical_text(u30.snapshot()), "error": str(m_rt.get("error", ""))}
	var auto30: RefCounted = EconomySession.create_v4(42, clock, reg, "QIN", tables)["session"]
	auto30.run_days(30)
	var auto_rolls: Dictionary = {}
	for f3 in auto30._core._ledger:
		if str(f3["kind"]) == "spoilage_loss":
			auto_rolls[str(f3["region_id"])] = int(f3["misc_roll"])
	r2["auto_month_end"] = {"clock_after_30_days": auto30.clock_snapshot(), "misc_rolls": auto_rolls}
	# 负例：复制首条岁末未保护补粮事实追加账尾
	var s360: RefCounted = EconomySession.create_v4(42, clock, reg, "QIN", tables)["session"]
	s360.run_days(360)
	var l360: Array = s360._core._ledger
	var idx_rf: int = -1
	var idx_sp: int = -1
	var sp_count: int = 0
	for i in range(l360.size()):
		if str(l360[i]["kind"]) == "relief_refill" and idx_rf < 0:
			idx_rf = i
		if str(l360[i]["kind"]) == "spoilage_loss":
			sp_count += 1
			if idx_sp < 0:
				idx_sp = i
	var snap_dup: Dictionary = s360.snapshot()
	var ldup: Array = snap_dup["economy"]["ledger"]
	var cpy: Dictionary = (ldup[idx_rf] as Dictionary).duplicate(true)
	cpy["fact_id"] = ldup.size() + 1
	ldup.append(cpy)
	snap_dup["economy"]["next_fact_id"] = ldup.size() + 1
	var dup_res: Dictionary = EconomySession.from_snapshot(snap_dup, reg, tables)
	r2["duplicate_relief_refill_tail"] = {"ok": bool(dup_res.get("ok", false)), "error": str(dup_res.get("error", ""))}
	# 负例：复制首月 spoilage_loss 插入原事实旁（重编号 + 改下一枚 misc roll + 同步 rules misc 终态与投影天气镜像）
	var snap_sp: Dictionary = s360.snapshot()
	var lsp: Array = snap_sp["economy"]["ledger"]
	var seed_v: int = int(s360._rules.snapshot()["seed"])
	var rs: RefCounted = load("res://godot/scripts/core/rng_streams.gd").new(seed_v)
	var mstream: RandomNumberGenerator = rs.get_stream("misc")
	var draws: Array = []
	for _k in range(sp_count + 1):
		draws.append(mstream.randi_range(0, 9999))
	var dup_sp: Dictionary = (lsp[idx_sp] as Dictionary).duplicate(true)
	dup_sp["misc_roll"] = int(draws[1])
	lsp.insert(idx_sp + 1, dup_sp)
	_renumber_after_dup(lsp, idx_sp + 1)
	_sync_weather_mirror(snap_sp)
	snap_sp["economy"]["next_fact_id"] = lsp.size() + 1
	snap_sp["rules"]["rng"]["misc"] = rs.snapshot()["misc"]
	var dup_sp_res: Dictionary = EconomySession.from_snapshot(snap_sp, reg, tables)
	r2["duplicate_spoilage_loss_insert"] = {"ok": bool(dup_sp_res.get("ok", false)), "error": str(dup_sp_res.get("error", "")), "first_draw": int(draws[0]), "next_draw": int(draws[1])}
	out["round2_review_fixes"] = r2
	# ---- 第三轮复审修复实测（真实公开调用/真实快照；缺陷A 防PENDING回滚 + 缺陷H 叙事边界诚实收窄）----
	var r3: Dictionary = {}
	var g390: RefCounted = EconomySession.create_v4(42, clock, reg, "QIN", tables)["session"]
	var g390_run: Dictionary = g390.run_days(390)
	var h390: Dictionary = g390.economy_request({"kind":"harvest","region_id":"qin_qixi","plot_id":"qin_qixi_p02"})
	var sn390: Dictionary = g390.snapshot()
	var hfact: Dictionary = h390["facts"][0]
	var rt390: Dictionary = EconomySession.from_snapshot(sn390, reg, tables)
	r3["grain_harvest_positive"] = {"run_ok": bool(g390_run.get("ok", false)), "harvest_ok": bool(h390.get("ok", false)), "fact_id": int(hfact["fact_id"]), "crop_id": str(hfact["crop_id"]), "output_kind": str(hfact["output_kind"]), "inventory_posting_status": str(hfact["inventory_posting_status"]), "stored_lots": (hfact["stored_lots"] as Array).size(), "seed_reserved_he": int(hfact["seed_reserved_he"]), "general_stored_he": int(hfact["general_stored_he"]), "stored_he": int(hfact["stored_he"]), "overflow_loss_he": int(hfact["overflow_loss_he"]), "original_from_snapshot_ok": bool(rt390.get("ok", false)), "original_roundtrip_equal": bool(rt390.get("ok", false)) and EconomyLoader.canonical_text(rt390["session"].snapshot()["economy"]) == EconomyLoader.canonical_text(sn390["economy"])}
	var rb390: Dictionary = _rollback_grain_harvest(sn390, hfact)
	if bool(rb390.get("ok", false)):
		var dry: Dictionary = EconomySession.from_snapshot(rb390["snap"], reg, tables)
		var lost_he: int = g390._core.GranaryV4._total(sn390["economy"]["state"]["granaries"]["regions"]["qin_qixi"]) - g390._core.GranaryV4._total(rb390["snap"]["economy"]["state"]["granaries"]["regions"]["qin_qixi"])
		var kept_fact: Dictionary = rb390["snap"]["economy"]["ledger"][int(hfact["fact_id"]) - 1]
		r3["grain_harvest_pending_rollback_rejected"] = {"candidate_built": true, "harvest_fact_kept_with_status": str(kept_fact.get("inventory_posting_status", "")), "hook_fields_removed": ["granary_id","seed_reserved_he","general_stored_he","stored_he","overflow_loss_he","stored_lots","granary_total_before_he","granary_total_after_he","capacity_he"], "removed_facts": int(rb390["removed_facts"]), "inventory_lost_if_accepted_he": lost_he, "from_snapshot_ok": bool(dry.get("ok", false)), "from_snapshot_error": str(dry.get("error", ""))}
	else:
		r3["grain_harvest_pending_rollback_rejected"] = {"candidate_built": false, "error": str(rb390.get("error", ""))}
	var sn_only: Dictionary = g390.snapshot()
	(sn_only["economy"]["ledger"][int(hfact["fact_id"]) - 1] as Dictionary)["inventory_posting_status"] = "PENDING_W3_04_NOT_POSTED"
	var only_res: Dictionary = EconomySession.from_snapshot(sn_only, reg, tables)
	r3["posted_fields_kept_status_flipped_pending"] = {"from_snapshot_ok": bool(only_res.get("ok", false)), "error": str(only_res.get("error", ""))}
	# 满仓真实收获基座 s4（已入库填仓 + run390 + harvest p02）
	var snov: Dictionary = s4.snapshot()
	var hov: Dictionary = {}
	for f4 in snov["economy"]["ledger"]:
		if str(f4["kind"]) == "harvest_yield": hov = f4
	var rtov: Dictionary = EconomySession.from_snapshot(s4.snapshot(), reg, tables)
	var rbov: Dictionary = _rollback_grain_harvest(snov, hov)
	if bool(rbov.get("ok", false)):
		var dryov: Dictionary = EconomySession.from_snapshot(rbov["snap"], reg, tables)
		var ov_kept: Dictionary = {}
		for f5 in rbov["snap"]["economy"]["ledger"]:
			if str(f5["kind"]) == "harvest_yield": ov_kept = f5
		var ovleft: int = 0
		for f6 in rbov["snap"]["economy"]["ledger"]:
			if str(f6["kind"]) == "overflow_loss": ovleft += 1
		r3["overflow_harvest_pending_rollback_rejected"] = {"candidate_built": true, "harvest_fact_kept_with_status": str(ov_kept.get("inventory_posting_status", "")), "hook_fields_removed": 9, "overflow_loss_facts_left": ovleft, "stored_he_lost_if_accepted": int(hov["stored_he"]), "overflow_loss_he": int(hov["overflow_loss_he"]), "from_snapshot_ok": bool(dryov.get("ok", false)), "from_snapshot_error": str(dryov.get("error", ""))}
	else:
		r3["overflow_harvest_pending_rollback_rejected"] = {"candidate_built": false, "error": str(rbov.get("error", ""))}
	var snov_only: Dictionary = s4.snapshot()
	for f7 in snov_only["economy"]["ledger"]:
		if str(f7["kind"]) == "harvest_yield": f7["inventory_posting_status"] = "PENDING_W3_04_NOT_POSTED"
	var ov_only_res: Dictionary = EconomySession.from_snapshot(snov_only, reg, tables)
	r3["overflow_case_positive"] = {"from_snapshot_ok": bool(rtov.get("ok", false)), "original_roundtrip_equal": bool(rtov.get("ok", false)) and EconomyLoader.canonical_text(rtov["session"].snapshot()["economy"]) == EconomyLoader.canonical_text(s4.snapshot()["economy"]), "status_flipped_only_rejected": not bool(ov_only_res.get("ok", true)), "status_flipped_only_error": str(ov_only_res.get("error", ""))}
	# 兼容正例：v4 hemp fiber 与旧 schema<4 籽粒 PENDING
	var gh: RefCounted = EconomySession.create_v4(42, clock, reg, "QIN", tables)["session"]
	var gh_r: Array = [gh.run_days(60), gh.economy_request({"kind":"sow","region_id":"qin_qixi","plot_id":"qin_qixi_p01","crop_id":"hemp"}), gh.run_days(100)]
	var gh_h: Dictionary = gh.economy_request({"kind":"harvest","region_id":"qin_qixi","plot_id":"qin_qixi_p01"})
	var gh_rr: Dictionary = EconomySession.from_snapshot(gh.snapshot(), reg, tables)
	var gh_fact: Dictionary = {}
	if not (gh_h.get("facts", []) as Array).is_empty(): gh_fact = gh_h["facts"][0]
	r3["v4_hemp_fiber_positive"] = {"requests_ok": bool(gh_r[0].get("ok", false)) and bool(gh_r[1].get("ok", false)) and bool(gh_r[2].get("ok", false)), "harvest_ok": bool(gh_h.get("ok", false)), "output_kind": str(gh_fact.get("output_kind", "")), "inventory_posting_status": str(gh_fact.get("inventory_posting_status", "")), "has_granary_id": gh_fact.has("granary_id"), "from_snapshot_ok": bool(gh_rr.get("ok", false)), "roundtrip_equal": bool(gh_rr.get("ok", false)) and EconomyLoader.canonical_text(gh_rr["session"].snapshot()["economy"]) == EconomyLoader.canonical_text(gh.snapshot()["economy"])}
	var l3: Dictionary = EconomyLoader.load_tables_v3()
	if bool(l3.get("ok", false)):
		var gv3: RefCounted = EconomySession.create_v3(42, clock, reg, "QIN", l3["tables"])["session"]
		var gv3_run: Dictionary = gv3.run_days(390)
		var gv3_h: Dictionary = gv3.economy_request({"kind":"harvest","region_id":"qin_qixi","plot_id":"qin_qixi_p02"})
		var gv3_sn: Dictionary = gv3.snapshot()
		var gv3_rr: Dictionary = EconomySession.from_snapshot(gv3_sn, reg, l3["tables"])
		var gv3_f: Dictionary = {}
		if not (gv3_h.get("facts", []) as Array).is_empty(): gv3_f = gv3_h["facts"][0]
		r3["legacy_v3_grain_pending_still_compatible"] = {"run_ok": bool(gv3_run.get("ok", false)), "harvest_ok": bool(gv3_h.get("ok", false)), "core_schema_version": int(gv3_sn.get("w3_schema_version", -1)), "inventory_posting_status": str(gv3_f.get("inventory_posting_status", "")), "from_snapshot_ok": bool(gv3_rr.get("ok", false)), "error": str(gv3_rr.get("error", ""))}
	else:
		r3["legacy_v3_grain_pending_still_compatible"] = {"load_v3_ok": false, "error": str(l3.get("error", ""))}
	# 缺陷H：sow 叙事/缺口字段只做闭合校验，明示不认证（方案b诚实收窄）
	var nh: RefCounted = EconomySession.create_v4(42, clock, reg, "QIN", tables)["session"]
	nh.run_days(30)
	var nsow: Dictionary = nh.economy_request({"kind":"sow","region_id":"qin_qixi","plot_id":"qin_qixi_p01","crop_id":"millet","area_mu":10,"strict":true})
	var nsow_fact: Dictionary = {}
	if not (nsow.get("facts", []) as Array).is_empty(): nsow_fact = nsow["facts"][0]
	var nsow_id: int = int(nsow_fact.get("fact_id", -1))
	var nsow_orig: Dictionary = {"strict_requested": bool(nsow_fact.get("strict_requested", false)), "requested_area_mu": int(nsow_fact.get("requested_area_mu", -1)), "seed_shortfall_mu": int(nsow_fact.get("seed_shortfall_mu", -1)), "seed_shortfall_he": int(nsow_fact.get("seed_shortfall_he", -1))}
	var sn_narr: Dictionary = nh.snapshot()
	for fn in sn_narr["economy"]["ledger"]:
		if str(fn["kind"]) == "sow" and int(fn["fact_id"]) == nsow_id:
			fn["strict_requested"] = false; fn["requested_area_mu"] = 20; fn["seed_shortfall_mu"] = 10; fn["seed_shortfall_he"] = 60
	var narr_res: Dictionary = EconomySession.from_snapshot(sn_narr, reg, tables)
	var sn_strict: Dictionary = nh.snapshot()
	for fs in sn_strict["economy"]["ledger"]:
		if str(fs["kind"]) == "sow" and int(fs["fact_id"]) == nsow_id:
			fs["strict_requested"] = false
	var strict_res: Dictionary = EconomySession.from_snapshot(sn_strict, reg, tables)
	var sn_real: Dictionary = nh.snapshot()
	for fr2 in sn_real["economy"]["ledger"]:
		if str(fr2["kind"]) == "sow" and int(fr2["fact_id"]) == nsow_id:
			fr2["seed_used_he"] = int(fr2["seed_used_he"]) + 1
	var real_res: Dictionary = EconomySession.from_snapshot(sn_real, reg, tables)
	r3["sow_narrative_boundary"] = {"fact_id": nsow_id, "certified_fields_original": {"sown_area_mu": int(nsow_fact.get("sown_area_mu", -1)), "seed_rate_he_per_mu": int(nsow_fact.get("seed_rate_he_per_mu", -1)), "seed_used_he": int(nsow_fact.get("seed_used_he", -1))}, "narrative_fields_original": nsow_orig, "self_consistent_rewrite": {"strict_requested": false, "requested_area_mu": 20, "seed_shortfall_mu": 10, "seed_shortfall_he": 60}, "self_consistent_rewrite_accepted": bool(narr_res.get("ok", false)), "single_strict_flip_accepted": bool(strict_res.get("ok", false)), "certified_seed_used_plus_one_rejected": not bool(real_res.get("ok", true)), "certified_seed_used_plus_one_error": str(real_res.get("error", "")), "honesty_note": "sow 叙事/缺口字段(strict_requested/requested_area_mu/seed_shortfall_mu/he)仅闭合校验，不作为快照认证的历史真值；W3-04 自身认证限于 sown_area_mu×seed_rate_he_per_mu==seed_used_he、seed 余额扣减、地块/规范闭合。方案b诚实收窄，不宣称漏洞修复。"}
	r3["post_repair_scope"] = {"defect_A": "schema>=4 籽粒 harvest_yield 必须 POSTED_W3_04_GRANARY 且过账字段完整；PENDING/去字段/伪作物一律 GRANARY_REPLAY_UNPOSTED_GRAIN_HARVEST；仅 hemp/fiber 与旧 schema<4 保留 legacy", "defect_H": "sow 请求/缺口叙事字段不认证，仅闭合；文档与测试明示，不宣称逐条重演 sow 全部字段", "observation_I": "reason=test_injection 仅测试注入口、非生产粮源；当前无运行门禁，未来接入外部输入须加 test_mode 门禁/发布剔除，不宣称安全隔离"}
	out["round3_review_fixes"] = r3
	var path: String = "res://docs/W3_经济核心A_人地粮畜/evidence/w3_04_granary_evidence.json"
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if f == null: push_error("cannot write evidence"); quit(1); return
	f.store_string(JSON.stringify(out, "  ", false) + "\n"); f.close()
	print("W3_04_EVIDENCE_WRITTEN ", ProjectSettings.globalize_path(path), " hash=", lr["table_hash"], " overflow=", of.size(), " roundtrip=", bool(back.get("ok", false)))
	quit(0)

func _renumber_after_dup(led: Array, ins_idx: int) -> void:
	var old_id: int = int((led[ins_idx] as Dictionary)["fact_id"])
	for j in range(ins_idx, led.size()):
		var fj: Dictionary = led[j]
		fj["fact_id"] = int(fj["fact_id"]) + 1
	for j2 in range(led.size()):
		var fk: Dictionary = led[j2]
		if fk.has("source_fact_id") and int(fk["source_fact_id"]) > old_id:
			fk["source_fact_id"] = int(fk["source_fact_id"]) + 1

func _sync_weather_mirror(snap: Dictionary) -> void:
	var led: Array = snap["economy"]["ledger"]
	var lastw: Dictionary = {}
	for i in range(led.size()):
		if str(led[i]["kind"]) == "weather_month":
			lastw[str(led[i]["region_id"])] = led[i]
	for rid in lastw.keys():
		snap["economy"]["state"]["agronomy"]["regions"][rid]["weather"] = (lastw[rid] as Dictionary).duplicate(true)

func _rollback_grain_harvest(base_snap: Dictionary, hf: Dictionary) -> Dictionary:
	# 对照组构造：把真实 POSTED 籽粒收获改回 PENDING 旧形态（保留事实本身，删其 v4 过账字段、批次、账、carry；重算全局 next_lot_id/next_fact_id）
	const V4_KEYS: Array = ["granary_id","seed_reserved_he","general_stored_he","stored_he","overflow_loss_he","stored_lots","granary_total_before_he","granary_total_after_he","capacity_he"]
	var sn: Dictionary = base_snap.duplicate(true)
	var eco: Dictionary = sn["economy"]
	var rid: String = str(hf["region_id"])
	var hid: int = int(hf["fact_id"])
	var eg: Dictionary = eco["state"]["granaries"]["regions"][rid]
	var keep: Array = []
	var removed_ov: int = 0
	var found_posted: bool = false
	for fi in eco["ledger"]:
		if str(fi["kind"]) == "harvest_yield" and int(fi["fact_id"]) == hid and str(fi.get("inventory_posting_status", "")) == "POSTED_W3_04_GRANARY" and str(fi.get("output_kind", "")) == "grain":
			found_posted = true
		if str(fi["kind"]) == "overflow_loss" and int(fi.get("source_fact_id", -1)) == hid:
			removed_ov += 1
			continue
		keep.append(fi)
	if not found_posted: return {"ok": false, "error": "harvest fact not POSTED grain"}
	eco["ledger"] = keep
	for sl in hf["stored_lots"]:
		var lid: int = int(sl["lot_id"])
		var acc: String = str(sl["account"])
		var q: int = int(sl["quantity_he"])
		var idx: int = -1
		for i in range((eg["lots"] as Array).size()):
			if int(eg["lots"][i]["lot_id"]) == lid: idx = i
		if idx < 0 or str(eg["lots"][idx]["account"]) != acc or int(eg["lots"][idx]["quantity_he"]) != q: return {"ok": false, "error": "lot mismatch %d" % lid}
		eg["lots"].remove_at(idx)
		eg["accounts"][acc]["quantity_he"] = int(eg["accounts"][acc]["quantity_he"]) - q
		eg["spoilage_carries"].erase(str(lid))
	var max_lot: int = 0
	for gr_all in eco["state"]["granaries"]["regions"].values():
		for l2 in gr_all["lots"]: max_lot = maxi(max_lot, int(l2["lot_id"]))
	eco["next_lot_id"] = max_lot + 1
	eco["next_fact_id"] = keep.size() + 1
	for f2 in keep:
		if str(f2["kind"]) == "harvest_yield" and int(f2["fact_id"]) == hid:
			for k in V4_KEYS: f2.erase(k)
			f2["inventory_posting_status"] = "PENDING_W3_04_NOT_POSTED"
	return {"ok": true, "snap": sn, "removed_ov": removed_ov, "removed_facts": removed_ov}
