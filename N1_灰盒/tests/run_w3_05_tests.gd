extends SceneTree
## W3-05 v6 膳食规则层测试：独立 v6 入口，不改旧 v1~v4 路径。
const EconomyLoader = preload("res://godot/scripts/economy/economy_loader.gd")
const EconomySession = preload("res://godot/scripts/economy/economy_session.gd")
const RulesCore = preload("res://godot/scripts/core/rules_core.gd")
const DataCatalog = preload("res://godot/scripts/core/data_catalog.gd")
var passed: int = 0
var failed: int = 0
var tables: Dictionary = {}
var clock: Dictionary = {}
var reg: Dictionary = {}

func _initialize() -> void: call_deferred("_run")
func ck(name: String, ok: bool, detail: String = "") -> void:
	if ok: passed += 1; print("  PASS  " + name)
	else: failed += 1; print("  FAIL  " + name + (" :: " + detail if detail != "" else ""))
func ok(name: String, r: Dictionary) -> bool:
	var good: bool = bool(r.get("ok", false))
	ck(name, good, "code=%s msg=%s err=%s" % [str(r.get("code", "")), str(r.get("message", "")), str(r.get("error", ""))])
	return good
func exact_err(r: Dictionary, want: String) -> bool:
	return not bool(r.get("ok", true)) and str(r.get("code", "")) == want and str(r.get("error", "")).begins_with(want + "：")
func newv(seed_v: int = 42, nid: String = "QIN", args: Dictionary = {}) -> Dictionary:
	return EconomySession.create_v6(seed_v, clock, reg, nid, tables, args)
func canon(s: RefCounted) -> String: return EconomyLoader.canonical_text(s.snapshot())
func vfacts(s: RefCounted, kind: String) -> Array:
	var out: Array = []
	for f in s._v6._ledger:
		if str(f["kind"]) == kind: out.append(f)
	return out
func ofacts(s: RefCounted, kind: String) -> Array:
	var out: Array = []
	for f in s._core._ledger:
		if str(f["kind"]) == kind: out.append(f)
	return out
func fact_by_id(s: RefCounted, fid: int) -> Dictionary:
	for f in s._core._ledger:
		if int(f["fact_id"]) == fid: return f
	return {}

func stock_balances(s: RefCounted, rid: String) -> Dictionary:
	var g: Dictionary = s._core.GranaryV4._g(s._core, rid)
	var out: Dictionary = {}
	for a in ["general", "seed", "relief", "military"]:
		out[str(a)] = int(s._core.GranaryV4._balance(g, str(a)))
	return out

func guard_fingerprint(s: RefCounted, rid: String) -> String:
	return canon(s) + "\n" + EconomyLoader.canonical_text(s._v6.rng_snapshot()) + "\n" + EconomyLoader.canonical_text(s.clock_snapshot()) + "\n" + EconomyLoader.canonical_text(s._core._ledger) + "\n" + EconomyLoader.canonical_text(s._v6._ledger) + "\n" + EconomyLoader.canonical_text(stock_balances(s, rid))

func check_v6_stocktake_rejected(s: RefCounted, label: String, counted: Dictionary) -> void:
	var rid: String = "qin_qixi"
	var pre: String = guard_fingerprint(s, rid)
	var req: Dictionary = {"kind": "stocktake", "region_id": rid, "counted_he_by_account": counted, "reason": "second_review_stocktake_probe"}
	var res: Dictionary = s.economy_request(req)
	var post: String = guard_fingerprint(s, rid)
	ck("v6 运行态禁真实公开 kind=stocktake（%s）：拒 V6_EXTERNAL_OLD_TXN_FORBIDDEN 且快照/双账/库存/RNG/clock 逐字不变" % label, exact_err(res, "V6_EXTERNAL_OLD_TXN_FORBIDDEN") and post == pre, "got=%s err=%s" % [str(res.get("code", "")), str(res.get("error", ""))])

func _run() -> void:
	print("== W3-05 v6 膳食测试 ==")
	var lr: Dictionary = EconomyLoader.load_tables_v6()
	if not ok("v6 装载十五表并交叉校验", lr): _finish(); return
	tables = lr["tables"]
	ck("v6 tables_hash 为 64 位且确定可复算", str(lr["table_hash"]).length() == 64 and str(lr["table_hash"]) == EconomyLoader.hash_tables_v6(tables), str(lr.get("table_hash", "")))
	var bad: Dictionary = tables.duplicate(true)
	bad["diet_params"]["edible_crops"] = ["millet"]
	ck("loader 反例：diet 可食作物表不全拒载", not bool(EconomyLoader.validate_tables_v6(bad).get("ok", true)))
	bad = tables.duplicate(true)
	bad["diet_params"]["opening_food_crop"] = "hemp"
	ck("loader 反例：opening_food_crop=hemp 拒载", not bool(EconomyLoader.validate_tables_v6(bad).get("ok", true)))
	bad = tables.duplicate(true)
	bad["diet_params"]["meat_target_bp"] = 0
	ck("loader 反例：meat_target_bp=0 拒载", not bool(EconomyLoader.validate_tables_v6(bad).get("ok", true)))
	clock = DataCatalog.load_clock_config()["data"]
	reg = DataCatalog.load_state_registry()["data"]

	# ---------- 创建、genesis、外层版本 ----------
	var made: Dictionary = newv()
	if not ok("create_v6 seed42 QIN", made): _finish(); return
	var s: RefCounted = made["session"]
	var sn: Dictionary = s.snapshot()
	ck("v6 快照恰为四顶层键且 w3_schema_version=6", sn.keys().size() == 4 and int(sn["w3_schema_version"]) == 6 and sn.has("w3_extra"))
	ck("w3_extra 恰含 v6，容器恰含五键", sn["w3_extra"].keys() == ["v6"] and sn["w3_extra"]["v6"].keys().size() == 5 and sn["w3_extra"]["v6"].has("rng") and sn["w3_extra"]["v6"].has("tables_hash"))
	ck("v6 容器 tables_hash 等于完整表集哈希", str(sn["w3_extra"]["v6"]["tables_hash"]) == str(lr["table_hash"]))
	ck("只激活秦两城", s._core._state["regions"].keys().size() == 2 and s._v6._state["regions"].keys().size() == 2)
	var opf: Array = vfacts(s, "opening_food")
	ck("genesis 每激活城一条 opening_food，id=1..2 锚=2", opf.size() == 2 and int(opf[0]["fact_id"]) == 1 and int(opf[1]["fact_id"]) == 2 and int(opf[0]["after_old_fact_id"]) == 2 and int(opf[1]["after_old_fact_id"]) == 2)
	var stf: Array = ofacts(s, "store")
	ck("genesis 旧 store 两条 external_store/general/millet/source=0", stf.size() == 2 and int(stf[0]["fact_id"]) == 1 and int(stf[1]["fact_id"]) == 2 and str(stf[0]["reason"]) == "external_store" and str(stf[0]["account"]) == "general" and str(stf[0]["crop_id"]) == "millet" and int(stf[0]["source_fact_id"]) == 0)
	var o0: Dictionary = opf[0]
	ck("岐西 opening_food 字段/公式逐项正确", str(o0["region_id"]) == "qin_qixi" and int(o0["D"]) == 14466 and int(o0["before_food_he"]) == 6600 and int(o0["room_he"]) == 53100 and int(o0["target_he"]) == 72330 and int(o0["raw_need_he"]) == 65730 and int(o0["topup_he"]) == 53100 and int(o0["shortfall_he"]) == 12630 and str(o0["crop_id"]) == "millet" and str(o0["account"]) == "general" and str(o0["reason"]) == "external_store" and int(o0["store_fact_id"]) == 1)
	var o1: Dictionary = opf[1]
	ck("渭北 opening_food 字段/公式逐项正确", str(o1["region_id"]) == "qin_weibei" and int(o1["D"]) == 11346 and int(o1["before_food_he"]) == 6100 and int(o1["room_he"]) == 43600 and int(o1["target_he"]) == 56730 and int(o1["raw_need_he"]) == 50630 and int(o1["topup_he"]) == 43600 and int(o1["shortfall_he"]) == 7030 and int(o1["store_fact_id"]) == 2)
	var gq: Dictionary = s._core.GranaryV4._g(s._core, "qin_qixi")
	ck("岐西补后总占用=容量 120000、可食=59700", s._core.GranaryV4._total(gq) == 120000 and s._core.GranaryV4._balance(gq, "general") + s._core.GranaryV4._balance(gq, "relief") == 59700)
	ck("v6 新初态六畜头数/初始羊毛/肉池/服务/劳动占位", str(s._v6._state["regions"]["qin_qixi"]["heads"]) == str({"pig": 32, "cattle": 10, "chicken": 120, "horse": 24, "dog": 20, "sheep": 80}) and int(s._v6._state["regions"]["qin_qixi"]["strategic_resources"]["wool_units"]) == 5403 and int(s._v6._state["regions"]["qin_qixi"]["meat_stock_he"]) == 0 and int(s._v6._state["regions"]["qin_qixi"]["services"]["cattle_harvest_bonus_bp"]) == 0 and int(s._v6._state["regions"]["qin_qixi"]["last_labor"]["satisfaction_bp"]) == 10000)

	# 八城 D 由可信 W3-01 cohort 独立算
	var expected_d: Dictionary = {"qin_qixi": 14466, "qin_weibei": 11346, "jin_fenghui": 15467, "jin_jinbeiyuan": 12188, "qi_linzi": 14297, "qi_haibin": 10935, "chu_jianghan": 14222, "chu_yunmeng": 10061}
	for nid in ["QIN", "JIN", "QI", "CHU"]:
		var rr: Dictionary = newv(42, nid)
		if ok("创建 " + nid + " 用于八城 D 核对", rr):
			var ss: RefCounted = rr["session"]
			for rid in ss._v6._state["regions"].keys():
				ck("D[%s]=%d" % [str(rid), int(expected_d[str(rid)])], ss._v6.compute_d(str(rid)) == int(expected_d[str(rid)]), str(ss._v6.compute_d(str(rid))))

	# ---------- 调头操作与 v6 写入边界 ----------
	var sa: RefCounted = newv()["session"]
	var before_a: String = canon(sa)
	var adj: Dictionary = sa.set_livestock("qin_qixi", "pig", 40)
	ck("set_livestock 改头成功写 livestock_adjust", bool(adj.get("ok", false)) and sa._v6._state["regions"]["qin_qixi"]["heads"]["pig"] == 40 and vfacts(sa, "livestock_adjust").size() == 1 and int(vfacts(sa, "livestock_adjust")[0]["count_before"]) == 32 and int(vfacts(sa, "livestock_adjust")[0]["count_after"]) == 40 and int(vfacts(sa, "livestock_adjust")[0]["after_old_fact_id"]) == 2)
	var bsame: String = canon(sa)
	var same: Dictionary = sa.set_livestock("qin_qixi", "pig", 40)
	ck("set_livestock 同值无操作、不写事实、快照不变", bool(same.get("ok", false)) and vfacts(sa, "livestock_adjust").size() == 1 and canon(sa) == bsame)
	for spec in [["negative", {"kind": "set_livestock", "region_id": "qin_qixi", "animal": "pig", "count": -1}], ["float", {"kind": "set_livestock", "region_id": "qin_qixi", "animal": "pig", "count": 1.5}], ["unknown_animal", {"kind": "set_livestock", "region_id": "qin_qixi", "animal": "ox", "count": 1}], ["city_cap", {"kind": "set_livestock", "region_id": "qin_qixi", "animal": "pig", "count": 61}], ["horse_cap", {"kind": "set_livestock", "region_id": "qin_qixi", "animal": "horse", "count": 33}], ["cross_nation", {"kind": "set_livestock", "region_id": "chu_jianghan", "animal": "pig", "count": 1}]]:
		var rb: String = canon(sa)
		var er: Dictionary = sa.economy_request(spec[1])
		var want: String = "INVALID_LIVESTOCK_COUNT"
		if str(spec[0]) == "city_cap": want = "LIVESTOCK_CAP_EXCEEDED"
		elif str(spec[0]) == "horse_cap": want = "HORSE_PASTURE_CAPACITY_EXCEEDED"
		elif str(spec[0]) == "cross_nation": want = "CROSS_NATION_FORBIDDEN"
		ck("set_livestock 反例 %s 拒 %s 且回滚" % [str(spec[0]), want], not bool(er.get("ok", true)) and str(er.get("code", "")) == want and canon(sa) == rb, "got=" + str(er.get("code", "")))
	for kind in ["withdraw", "store", "earmark", "settle_month", "stocktake", "stocktake_surplus", "stocktake_shortage", "unknown_kind_probe"]:
		var b1: String = canon(sa)
		var tx: Dictionary = {"kind": kind, "region_id": "qin_qixi"}
		if kind == "withdraw": tx.merge({"account": "general", "qty_he": 1, "reason": "food"}, true)
		elif kind == "store": tx.merge({"crop_id": "wheat", "account": "general", "qty_he": 1, "reason": "external_store"}, true)
		elif kind == "settle_month": tx.merge({"month_key": "-770-01"}, true)
		elif kind == "stocktake_surplus" or kind == "stocktake_shortage": tx.merge({"account": "general", "crop_id": "wheat", "counted_he": 0}, true)
		var fr: Dictionary = sa.economy_request(tx)
		ck("v6 运行态禁外部/手工旧交易 %s" % kind, not bool(fr.get("ok", true)) and str(fr.get("code", "")) == "V6_EXTERNAL_OLD_TXN_FORBIDDEN" and canon(sa) == b1, "got=" + str(fr.get("code", "")))
	# 真实公开入口 stocktake（盘亏/盘盈/盘面相等）都必须命中白名单拒绝，且不得写任何旧/v6 状态。
	var st_def: RefCounted = newv()["session"]
	var st_def_counted: Dictionary = stock_balances(st_def, "qin_qixi")
	st_def_counted["general"] = int(st_def_counted["general"]) - 10
	check_v6_stocktake_rejected(st_def, "盘亏10", st_def_counted)
	var st_sur: RefCounted = newv()["session"]
	var st_sur_run: Dictionary = st_sur.run_days(30)
	var st_sur_counted: Dictionary = stock_balances(st_sur, "qin_qixi")
	var st_sur_total: int = 0
	for a_sur in st_sur_counted.keys(): st_sur_total += int(st_sur_counted[a_sur])
	var st_sur_cap: int = int(st_sur._core.GranaryV4._g(st_sur._core, "qin_qixi")["capacity_he"])
	st_sur_counted["general"] = int(st_sur_counted["general"]) + 10
	ck("盘盈前置夹具：run_days(30) 后余容足够使盘面+10 不超仓容", bool(st_sur_run.get("ok", false)) and st_sur_total + 10 <= st_sur_cap, "code=%s total=%d cap=%d" % [str(st_sur_run.get("code", "")), st_sur_total, st_sur_cap])
	check_v6_stocktake_rejected(st_sur, "盘盈10", st_sur_counted)
	var st_eq: RefCounted = newv()["session"]
	var st_eq_counted: Dictionary = stock_balances(st_eq, "qin_qixi")
	check_v6_stocktake_rejected(st_eq, "盘面相等", st_eq_counted)

	# ---------- 首月：六畜→膳食→月损顺序与公式 ----------
	var s1: RefCounted = newv()["session"]
	ok("首月推进 29 日到 -770-01-30", s1.run_days(29))
	ck("day30 未月结：无 livestock_month/diet_month", vfacts(s1, "livestock_month").is_empty() and vfacts(s1, "diet_month").is_empty() and s1.clock_snapshot()["day"] == 30)
	var expect_day30: String = canon(s1)
	var c30: Dictionary = EconomySession.from_snapshot_v6(s1.snapshot(), reg, tables)
	ck("day30 未月结快照 from_snapshot_v6 成功且规范文本逐字相等", bool(c30.get("ok", false)) and canon(c30["session"]) == expect_day30 and str(c30.get("error", "")) == str(""), str(c30.get("error", "")))
	var r30: Dictionary = s1.run_days(1)
	if not ok("首月 run_days(1) 完成月结并进入 -770-02-01", r30): _finish(); return
	ck("首月末进入 -770-02-01", s1.clock_snapshot()["year"] == -770 and s1.clock_snapshot()["month"] == 2 and s1.clock_snapshot()["day"] == 1)
	ck("首月恰写 2 条 livestock_month + 2 条 diet_month（城升序）", vfacts(s1, "livestock_month").size() == 2 and vfacts(s1, "diet_month").size() == 2 and str(vfacts(s1, "livestock_month")[0]["region_id"]) == "qin_qixi" and str(vfacts(s1, "diet_month")[0]["region_id"]) == "qin_qixi" and int(vfacts(s1, "diet_month")[0]["fact_id"]) < int(vfacts(s1, "diet_month")[1]["fact_id"]))
	var lm0: Dictionary = vfacts(s1, "livestock_month")[0]
	var df0: Dictionary = vfacts(s1, "diet_month")[0]
	var lf0: Dictionary = fact_by_id(s1, int(lm0["labor_fact_id"]))
	ck("岐西首月六畜劳动：L_req=694、L_alloc=694、sat=10000、绑定劳动事实", int(lm0["labor_required_days"]) == 694 and int(lm0["labor_allocated_days"]) == 694 and int(lm0["labor_sat_bp"]) == 10000 and not bool(lm0["labor_shortfall_flag"]) and str(lf0.get("kind", "")) == "labor_allocation" and str(lf0.get("use", "")) == "pasture_herding" and str(lf0.get("demander", "")) == "w3_06_livestock" and int(lf0.get("priority", -1)) == 3 and int(lf0.get("request_id", -1)) == int(lm0["labor_request_id"]) and int(lf0.get("fact_id", -1)) == int(lm0["labor_fact_id"]) and int(lm0["after_old_fact_id"]) == int(lm0["labor_fact_id"]))
	ck("岐西首月产出/肉池/战略资源/服务/粪肥按表值", int(lm0["pork_meat_he"]) == 576 and int(lm0["egg_meat_he"]) == 120 and int(lm0["mutton_meat_he"]) == 80 and int(lm0["hunt_raw_he"]) == (20 * 5 * int(lm0["hunt_roll"])) / 9999 and int(lm0["hunt_meat_he"]) == int(lm0["hunt_raw_he"]) and int(lm0["meat_production_he"]) == 576 + 120 + 80 + int(lm0["hunt_meat_he"]) and int(lm0["meat_before_production_he"]) == 0 and int(lm0["meat_after_production_he"]) == int(lm0["meat_production_he"]) and int(lm0["meat_overflow_he"]) == 0 and int(lm0["cattle_hide_added_units"]) == 10 and int(lm0["arrow_feather_added_units"]) == 120 and int(lm0["wool_added_units"]) == 2400 and int(lm0["cattle_harvest_bonus_bp"]) == 250 and int(lm0["dog_governance_points"]) == 20)
	ck("岐西首月冬季羊毛：5403+2400→需5403/耗5403/缺0/余2400", int(lm0["wool_stock_before_winter_units"]) == 7803 and int(lm0["winter_wool_need_units"]) == 5403 and int(lm0["winter_wool_consumed_units"]) == 5403 and int(lm0["winter_wool_shortfall_units"]) == 0 and int(lm0["wool_stock_after_units"]) == 2400 and int(s1._v6._state["regions"]["qin_qixi"]["strategic_resources"]["wool_units"]) == 2400)
	ck("岐西首月粪肥 base22/add22→amendments 3000→3022", int(lm0["manure_base_units"]) == 22 and int(lm0["manure_added_units"]) == 22 and int(lm0["amendments_manure_before_units"]) == 3000 and int(lm0["amendments_manure_after_units"]) == 3022 and int(s1._core._state["agronomy"]["regions"]["qin_qixi"]["amendments"]["manure_units"]) == 3022)
	var wid: int = int(df0["withdrawal_fact_ids"][0])
	var wf: Dictionary = fact_by_id(s1, wid)
	ck("岐西首月 diet：D14466/计划肉724/粮13742/肉24/无缺口", int(df0["demand_he"]) == 14466 and int(df0["meat_stock_before_he"]) == int(lm0["meat_after_production_he"]) and int(df0["meat_eaten_he"]) == 724 and int(df0["grain_general_he"]) == 13742 and int(df0["grain_relief_he"]) == 0 and int(df0["grain_he"]) == 13742 and int(df0["old_grain_he"]) == 0 and int(df0["grain_crop_kinds"].size()) == 1 and str(df0["grain_crop_kinds"][0]) == "millet" and int(df0["meat_stock_after_he"]) == int(df0["meat_stock_before_he"]) - 724)
	ck("岐西首月 withdrawal 恰一条 general/food/13742、全 FIFO、绑定 id/锚", df0["withdrawal_fact_ids"].size() == 1 and str(wf["kind"]) == "withdrawal" and str(wf["account"]) == "general" and str(wf["reason"]) == "food" and str(wf["selection"]) == "all_fifo" and int(wf["qty_he"]) == 13742 and int(wf["fact_id"]) == wid and int(df0["after_old_fact_id"]) == wid)
	var wsum: int = 0
	for mv in wf["withdrawals"]: wsum += int(mv["quantity_he"])
	ck("withdrawal 逐批 quantity_he 合计=13742=df.grain_general_he", wsum == 13742 and int(df0["grain_general_he"]) == wsum)
	ck("岐西首月饱食 100→100、健康 100→68（1种粮/全新鲜/肉达标）", int(df0["satiety_before"]) == 100 and int(df0["satiety_after"]) == 100 and int(df0["diet_health_before"]) == 100 and int(df0["diet_health_after"]) == 68 and int(s1._core._state["regions"]["qin_qixi"]["satiety"]) == 100 and int(s1._core._state["regions"]["qin_qixi"]["diet_health"]) == 68)
	var dm1: Dictionary = vfacts(s1, "diet_month")[1]
	ck("渭北首月 D11346、P568、粮10778、饱食100、健康68", int(dm1["demand_he"]) == 11346 and int(dm1["meat_eaten_he"]) == 568 and int(dm1["grain_he"]) == 10778 and int(dm1["satiety_after"]) == 100 and int(dm1["diet_health_after"]) == 68)
	var old_ids: Array = []
	for f in s1._core._ledger:
		if str(f["kind"]) in ["labor_allocation", "withdrawal", "spoilage_loss"]: old_ids.append(str(f["kind"]))
	ck("首月旧账顺序：labor(qixi,weibei)→withdrawal(qixi,weibei)→spoilage(qixi,weibei)", old_ids == ["labor_allocation", "labor_allocation", "withdrawal", "withdrawal", "spoilage_loss", "spoilage_loss"])
	var sp0: Dictionary = ofacts(s1, "spoilage_loss")[0]
	ck("岐西月损 misc_roll 与规则流独立可读、且发生在膳食支取后", sp0.has("misc_roll") and int(sp0["total_after_he"]) < 120000 - 13742 and int(sp0["total_after_he"]) > 59700 - 13742)

	# ---------- 月结块幂等 / 非日30 / 部分已结守卫 ----------
	var idem_pre: String = canon(s1)
	var idem_rng: String = EconomyLoader.canonical_text(s1._v6.rng_snapshot())
	var idem_rules: String = EconomyLoader.canonical_text(s1._rules.snapshot())
	var idem_r: Dictionary = s1._v6.settle_month_block(-770, 1, 30)
	ck("全激活城已结且时钟已到次月：正确 -770-01-30 二次 settle_month_block 幂等空操作、无新事实、RNG/rules/快照不变", bool(idem_r.get("ok", false)) and bool(idem_r.get("already_applied", false)) and (idem_r.get("facts", []) as Array).is_empty() and canon(s1) == idem_pre and EconomyLoader.canonical_text(s1._v6.rng_snapshot()) == idem_rng and EconomyLoader.canonical_text(s1._rules.snapshot()) == idem_rules and vfacts(s1, "livestock_month").size() == 2 and vfacts(s1, "diet_month").size() == 2 and ofacts(s1, "labor_allocation").size() == 2 and ofacts(s1, "withdrawal").size() == 2, str(idem_r.get("error", "")))
	var idem_bad_d: Dictionary = s1._v6.settle_month_block(-770, 1, 29)
	ck("全已结月份但 d=29：日期校验先于幂等早退，拒 V6_SETTLE_DATE_INVALID 且无写入", exact_err(idem_bad_d, "V6_SETTLE_DATE_INVALID") and canon(s1) == idem_pre and EconomyLoader.canonical_text(s1._v6.rng_snapshot()) == idem_rng and EconomyLoader.canonical_text(s1._rules.snapshot()) == idem_rules, str(idem_bad_d.get("error", "")))
	var idem_bad_m: Dictionary = s1._v6.settle_month_block(-770, 13, 30)
	ck("月结非法月份 m=13：拒 V6_SETTLE_DATE_INVALID 且无写入", exact_err(idem_bad_m, "V6_SETTLE_DATE_INVALID") and canon(s1) == idem_pre, str(idem_bad_m.get("error", "")))
	var idem_bad_y: Dictionary = s1._v6.settle_month_block(-772, 1, 30)
	ck("月结年份超出时钟合法范围：拒 V6_SETTLE_DATE_INVALID 且无写入", exact_err(idem_bad_y, "V6_SETTLE_DATE_INVALID") and canon(s1) == idem_pre, str(idem_bad_y.get("error", "")))
	var sdate: RefCounted = newv()["session"]
	var dpre1: String = canon(sdate)
	var d1: Dictionary = sdate._v6.settle_month_block(-770, 1, 30)
	ck("未到日30：settle_month_block 拒 V6_SETTLE_DATE_INVALID 且无写入", exact_err(d1, "V6_SETTLE_DATE_INVALID") and canon(sdate) == dpre1, str(d1.get("error", "")))
	sdate.run_days(29)
	var dpre2: String = canon(sdate)
	var d2: Dictionary = sdate._v6.settle_month_block(-770, 2, 30)
	ck("日30 但月份不符：settle_month_block 拒 V6_SETTLE_DATE_INVALID 且无写入", exact_err(d2, "V6_SETTLE_DATE_INVALID") and canon(sdate) == dpre2, str(d2.get("error", "")))
	var spart: RefCounted = newv()["session"]
	spart.run_days(30)
	var gpart: Dictionary = spart._core.GranaryV4._g(spart._core, "qin_qixi")
	(gpart["settled_months"] as Dictionary).erase("-770-01")
	var ppre: String = canon(spart)
	var prng: String = EconomyLoader.canonical_text(spart._v6.rng_snapshot())
	var pold: int = spart._core._ledger.size()
	var pv6: int = spart._v6._ledger.size()
	var prpart: Dictionary = spart._v6.settle_month_block(-770, 1, 30)
	ck("部分已结非法状态：settle_month_block 拒 V6_SETTLE_PARTIAL_SETTLED 且 RNG/双账/快照不变", exact_err(prpart, "V6_SETTLE_PARTIAL_SETTLED") and canon(spart) == ppre and EconomyLoader.canonical_text(spart._v6.rng_snapshot()) == prng and spart._core._ledger.size() == pold and spart._v6._ledger.size() == pv6, str(prpart.get("error", "")))

	# ---------- D==0 早退（内部受控边界：直接改人口零需求，时钟须在日30） ----------
	var s0: RefCounted = newv()["session"]
	for rid in s0._core._state["regions"].keys():
		for co in s0._core._state["regions"][rid]["cohorts"]:
			for i in range((co["male_age_counts"] as Array).size()): co["male_age_counts"][i] = 0
			for i in range((co["female_age_counts"] as Array).size()): co["female_age_counts"][i] = 0
	var zadv: Dictionary = s0.run_days(29)
	ck("D==0 内部边界夹具：时钟推进到 -770-01-30", bool(zadv.get("ok", false)) and s0.clock_snapshot()["year"] == -770 and s0.clock_snapshot()["month"] == 1 and s0.clock_snapshot()["day"] == 30, str(zadv.get("error", "")))
	var zr: Dictionary = s0._v6.settle_month_block(-770, 1, 30)
	ck("D==0 内部边界 settle block 成功", bool(zr.get("ok", false)), str(zr.get("message", "")))
	var zdfs: Array = vfacts(s0, "diet_month")
	var zlms: Array = vfacts(s0, "livestock_month")
	var z_ok: bool = zdfs.size() == 2 and ofacts(s0, "withdrawal").is_empty()
	for zi in range(zdfs.size()):
		var zf: Dictionary = zdfs[zi]
		var zl: Dictionary = zlms[zi]
		z_ok = z_ok and int(zf["demand_he"]) == 0 and (zf["withdrawal_fact_ids"] as Array).is_empty() and int(zf["grain_he"]) == 0 and int(zf["meat_eaten_he"]) == 0 and int(zf["meat_stock_before_he"]) == int(zl["meat_after_production_he"]) and int(zf["meat_stock_after_he"]) == int(zf["meat_stock_before_he"]) and int(zf["satiety_before"]) == 100 and int(zf["satiety_after"]) == 100 and int(zf["diet_health_before"]) == 100 and int(zf["diet_health_after"]) == 100
	ck("D==0：零消费事实、无 withdraw、不调用肉接口、两指标沿用、肉池不动", z_ok and ofacts(s0, "withdrawal").is_empty())
	# D==0 受控合法夹具端到端：走公开 run_days(30) 而非直接调内部月结块
	var s0pub: RefCounted = newv()["session"]
	for rid in s0pub._core._state["regions"].keys():
		for co in s0pub._core._state["regions"][rid]["cohorts"]:
			for i in range((co["male_age_counts"] as Array).size()): co["male_age_counts"][i] = 0
			for i in range((co["female_age_counts"] as Array).size()): co["female_age_counts"][i] = 0
	var r0pub: Dictionary = s0pub.run_days(30)
	var pub_dfs: Array = vfacts(s0pub, "diet_month")
	var pub_lms: Array = vfacts(s0pub, "livestock_month")
	var pub_ok: bool = bool(r0pub.get("ok", false)) and s0pub.clock_snapshot()["year"] == -770 and s0pub.clock_snapshot()["month"] == 2 and s0pub.clock_snapshot()["day"] == 1 and pub_dfs.size() == 2 and pub_lms.size() == 2 and ofacts(s0pub, "withdrawal").is_empty()
	for zi in range(pub_dfs.size()):
		var zf: Dictionary = pub_dfs[zi]
		var zl: Dictionary = pub_lms[zi]
		pub_ok = pub_ok and int(zf["demand_he"]) == 0 and (zf["withdrawal_fact_ids"] as Array).is_empty() and int(zf["grain_he"]) == 0 and int(zf["meat_eaten_he"]) == 0 and int(zf["meat_stock_before_he"]) == int(zl["meat_after_production_he"]) and int(zf["meat_stock_after_he"]) == int(zf["meat_stock_before_he"]) and int(zf["satiety_before"]) == 100 and int(zf["satiety_after"]) == 100 and int(zf["diet_health_before"]) == 100 and int(zf["diet_health_after"]) == 100
	ck("D==0 受控合法夹具经公开 run_days(30) 端到端成功：零消费、无 withdraw、两城月结事实齐全", pub_ok, str(r0pub.get("error", "")))

	# ---------- 长跑一年不变量 + 回放 ----------
	var sy: RefCounted = newv()["session"]
	var ry: Dictionary = sy.run_days(360)
	if not ok("v6 连续推进 360 天到 -769-01-01", ry): _finish(); return
	ck("360 天后年结数=1、时钟 -769-01-01", int(ry.get("years_finished", -1)) == 1 and sy.clock_snapshot()["year"] == -769 and sy.clock_snapshot()["month"] == 1 and sy.clock_snapshot()["day"] == 1)
	var lms: Array = vfacts(sy, "livestock_month")
	var dfs: Array = vfacts(sy, "diet_month")
	ck("一年恰 24 条 livestock_month + 24 条 diet_month", lms.size() == 24 and dfs.size() == 24, "%d/%d" % [lms.size(), dfs.size()])
	var inv_ok: bool = true
	var full_m: int = 0; var relief_m: int = 0; var short_m: int = 0; var meat_days_ok: bool = true
	var details: String = ""
	for dfv in dfs:
		var df: Dictionary = dfv
		var rid: String = str(df["region_id"])
		var dd: int = int(df["demand_he"])
		if dd != int(expected_d[rid]): inv_ok = false; details += "D "
		if int(df["grain_he"]) != int(df["grain_general_he"]) + int(df["grain_relief_he"]): inv_ok = false; details += "Gclose "
		if int(df["meat_stock_after_he"]) != int(df["meat_stock_before_he"]) - int(df["meat_eaten_he"]): inv_ok = false; details += "meatclose "
		var wg: int = 0; var wr: int = 0; var oldh: int = 0; var kset: Dictionary = {}
		var expected_ids: Array = []
		for wfid in df["withdrawal_fact_ids"]:
			var bf: Dictionary = fact_by_id(sy, int(wfid))
			expected_ids.append(int(wfid))
			if str(bf.get("kind", "")) != "withdrawal": inv_ok = false
			var acc: String = str(bf.get("account", "")); var rsn: String = str(bf.get("reason", ""))
			if not ((acc == "general" and rsn == "food") or (acc == "relief" and rsn == "relief_food")): inv_ok = false
			for mv in bf.get("withdrawals", []):
				var q: int = int(mv["quantity_he"])
				if acc == "general": wg += q
				else: wr += q
				if q > 0: kset[str(mv["crop_id"])] = true
				if int(mv["age_days"]) > 180: oldh += q
		if expected_ids.size() > 2: inv_ok = false
		if wg != int(df["grain_general_he"]) or wr != int(df["grain_relief_he"]): inv_ok = false; details += "wsum "
		if oldh != int(df["old_grain_he"]): inv_ok = false; details += "old "
		var ks: Array = []
		for kk in kset.keys(): ks.append(kk)
		ks.sort()
		if ks != df["grain_crop_kinds"]: inv_ok = false; details += "kinds "
		var P: int = mini(int(df["meat_stock_before_he"]), (dd * 500 + 9999) / 10000)
		var Gn: int = dd - P
		var gg: int = mini(int(df["grain_general_he"]) + int(df["grain_relief_he"]), Gn)
		# 实际出库 G 可以少于 G_need（库存不足），但不得超 G_need
		if int(df["grain_he"]) > Gn: inv_ok = false; details += "Gn "
		var gap: int = dd - P - int(df["grain_he"])
		var X: int = mini(int(df["meat_stock_before_he"]) - P, gap)
		var M: int = P + X
		if int(df["meat_eaten_he"]) != M: inv_ok = false; details += "M "
		var T: int = int(df["grain_he"]) + M
		var s_after_exp: int = 0
		if T == dd: s_after_exp = mini(100, int(df["satiety_before"]) + 10); full_m += 1
		else: s_after_exp = maxi(0, int(df["satiety_before"]) - ((dd - T) * 60 + dd - 1) / dd); short_m += 1
		if s_after_exp != int(df["satiety_after"]): inv_ok = false; details += "sat "
		var divp: int = mini(40, 8 * ks.size())
		var freshp: int = 0
		if int(df["grain_he"]) > 0: freshp = 30 - (oldh * 30 + int(df["grain_he"]) - 1) / int(df["grain_he"])
		var share: int = (M * 10000) / dd
		var meatp: int = mini(30, (share * 30) / 500)
		if divp + freshp + meatp != int(df["diet_health_after"]): inv_ok = false; details += "health "
		if int(df["grain_relief_he"]) > 0: relief_m += 1
		if int(df["meat_stock_before_he"]) > 2400 or int(df["meat_stock_after_he"]) < 0: meat_days_ok = false
	ck("一年全部 diet_month 按表常量独立复算：P/gap/X/M/T/饱食/健康/老粮/种数/绑定 withdrawal 全闭合", inv_ok, details)
	ck("一年内出现足额月、relief 兜底月、缺口月，肉池始终≤2400且不为负", full_m > 0 and relief_m > 0 and short_m > 0 and meat_days_ok, "full=%d relief=%d short=%d" % [full_m, relief_m, short_m])
	var t0: int = Time.get_ticks_msec()
	var cy: Dictionary = sy.clone()
	ck("360 天快照 clone 成功且规范文本逐字相等", bool(cy.get("ok", false)) and canon(cy["session"]) == canon(sy), str(cy.get("error", "")))
	print("  INFO  clone360 ms=", Time.get_ticks_msec() - t0)

	# ---------- 快照版本/篡改负例 ----------
	var base: String = canon(sy)
	var bads: Array = []
	var b1: Dictionary = sy.snapshot(); b1["w3_schema_version"] = 4; bads.append(["外层版本改 4", b1, "SNAPSHOT_VERSION_MISMATCH"])
	var b2: Dictionary = sy.snapshot(); b2["w3_extra"]["waterworks_v1"] = {}; bads.append(["额外容器夹带", b2, "SNAPSHOT_VERSION_MISMATCH"])
	var b3: Dictionary = sy.snapshot(); b3.erase("w3_extra"); bads.append(["缺 w3_extra", b3, "SNAPSHOT_VERSION_MISMATCH"])
	var b4: Dictionary = sy.snapshot(); b4["w3_extra"]["v6"]["tables_hash"] = "0".repeat(64); bads.append(["tables_hash 篡改", b4, "W3_V6_TABLES_HASH_MISMATCH"])
	var b5: Dictionary = sy.snapshot(); b5["w3_extra"]["v6"]["state"]["regions"]["qin_qixi"]["meat_stock_he"] = int(b5["w3_extra"]["v6"]["state"]["regions"]["qin_qixi"]["meat_stock_he"]) + 1; bads.append(["肉池状态篡改", b5, "V6_REPLAY_STATE_MISMATCH"])
	var b6: Dictionary = sy.snapshot(); (b6["w3_extra"]["v6"]["ledger"] as Array).pop_back(); bads.append(["v6 账本删事实", b6, "V6_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT"])
	var b7: Dictionary = sy.snapshot(); (b7["w3_extra"]["v6"]["ledger"] as Array).append((b7["w3_extra"]["v6"]["ledger"] as Array)[-1].duplicate(true)); bads.append(["v6 账本重复尾事实", b7, "V6_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT"])
	var b8: Dictionary = sy.snapshot(); b8["economy"]["state"]["regions"]["qin_qixi"]["satiety"] = 100; bads.append(["饱食旧状态篡改", b8, "V6_REPLAY_STATE_MISMATCH"])
	var b9: Dictionary = sy.snapshot(); (b9["economy"]["ledger"] as Array).append({"fact_id": (b9["economy"]["ledger"] as Array).size() + 1, "kind": "store", "date": {"year": -769, "month": 1, "day": 1}, "region_id": "qin_qixi", "granary_id": "granary_qin_qixi", "crop_id": "millet", "account": "general", "qty_he": 100, "reason": "external_store", "source_fact_id": 0}); bads.append(["旧账尾追加伪造 store", b9, "V6_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT"])
	var b10: Dictionary = sy.snapshot(); b10["economy"]["ledger"] = []; bads.append(["旧账清空", b10, "V6_REPLAY_STORE_BINDING_MISMATCH"])
	# 重复自动事实 / 幂等触发负例：追加尾、插中间并重编号、额外 misc roll+推进 rules 都不得绕过
	var b11: Dictionary = sy.snapshot()
	var led11: Array = b11["economy"]["ledger"]
	var sp11: Dictionary = {}
	for f in led11:
		if str(f["kind"]) == "spoilage_loss": sp11 = (f as Dictionary).duplicate(true); break
	sp11["fact_id"] = led11.size() + 1
	led11.append(sp11)
	b11["economy"]["next_fact_id"] = led11.size() + 1
	bads.append(["重复 spoilage_loss 追加账尾", b11, "V6_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT"])
	var b12: Dictionary = sy.snapshot()
	var led12: Array = b12["economy"]["ledger"]
	var idx12: int = -1
	for i in range(led12.size()):
		if str((led12[i] as Dictionary)["kind"]) == "spoilage_loss": idx12 = i; break
	led12.insert(idx12 + 1, (led12[idx12] as Dictionary).duplicate(true))
	for i in range(led12.size()): (led12[i] as Dictionary)["fact_id"] = i + 1
	b12["economy"]["next_fact_id"] = led12.size() + 1
	bads.append(["重复 spoilage_loss 插中间并重编号", b12, "V6_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT"])
	var b13: Dictionary = sy.snapshot()
	var led13: Array = b13["economy"]["ledger"]
	var sp13: Dictionary = {}
	for f in led13:
		if str(f["kind"]) == "spoilage_loss": sp13 = (f as Dictionary).duplicate(true); break
	var rr13: Dictionary = RulesCore.from_snapshot((b13["rules"] as Dictionary).duplicate(true), reg)
	if bool(rr13.get("ok", false)):
		var rc13: RefCounted = rr13["rules"]
		var draw13: Dictionary = rc13.rng_int("misc", 0, 9999)
		sp13["misc_roll"] = int(draw13.get("value", -1))
		sp13["fact_id"] = led13.size() + 1
		led13.append(sp13)
		b13["economy"]["next_fact_id"] = led13.size() + 1
		b13["rules"] = rc13.snapshot()
	bads.append(["重复 spoilage_loss + 下一枚 misc roll + rules 后移", b13, "V6_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT"])
	var b14: Dictionary = sy.snapshot()
	var led14: Array = b14["economy"]["ledger"]
	var sf14: Dictionary = {}
	for f in led14:
		if str(f["kind"]) == "relief_refill_shortfall": sf14 = (f as Dictionary).duplicate(true); break
	sf14["fact_id"] = led14.size() + 1
	led14.append(sf14)
	b14["economy"]["next_fact_id"] = led14.size() + 1
	bads.append(["重复 relief_refill_shortfall 追加账尾", b14, "V6_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT"])
	var b15: Dictionary = sy.snapshot()
	var led15: Array = b15["economy"]["ledger"]
	var idx15: int = -1
	for i in range(led15.size()):
		if str((led15[i] as Dictionary)["kind"]) == "relief_refill_shortfall": idx15 = i; break
	led15.insert(idx15 + 1, (led15[idx15] as Dictionary).duplicate(true))
	for i in range(led15.size()): (led15[i] as Dictionary)["fact_id"] = i + 1
	b15["economy"]["next_fact_id"] = led15.size() + 1
	bads.append(["重复 relief_refill_shortfall 插中间并重编号", b15, "V6_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT"])
	for reason in ["test_injection", "initial"]:
		var bs: Dictionary = sy.snapshot()
		var leds: Array = bs["economy"]["ledger"]
		leds.append({"fact_id": leds.size() + 1, "kind": "store", "date": {"year": -769, "month": 1, "day": 1}, "region_id": "qin_qixi", "granary_id": "granary_qin_qixi", "crop_id": "millet", "account": "general", "qty_he": 100, "reason": reason, "source_fact_id": 0})
		bs["economy"]["next_fact_id"] = leds.size() + 1
		bads.append(["旧 store 非法 reason=" + reason, bs, "V6_REPLAY_STORE_REASON_FORBIDDEN"])
	var bsu: Dictionary = sy.snapshot()
	var ledsu: Array = bsu["economy"]["ledger"]
	ledsu.append({"fact_id": ledsu.size() + 1, "kind": "stocktake_surplus", "date": {"year": -769, "month": 1, "day": 1}, "region_id": "qin_qixi"})
	bsu["economy"]["next_fact_id"] = ledsu.size() + 1
	bads.append(["旧账注入 stocktake_surplus", bsu, "V6_REPLAY_STOCKTAKE_SURPLUS_FORBIDDEN"])
	var bsk: Dictionary = sy.snapshot()
	var ledsk: Array = bsk["economy"]["ledger"]
	ledsk.append({"fact_id": ledsk.size() + 1, "kind": "stocktake_shortage", "date": {"year": -769, "month": 1, "day": 1}, "region_id": "qin_qixi"})
	bsk["economy"]["next_fact_id"] = ledsk.size() + 1
	bads.append(["旧账注入 stocktake_shortage", bsk, "V6_REPLAY_STOCKTAKE_FORBIDDEN"])
	var bmf: Dictionary = sy.snapshot()
	(bmf["w3_extra"]["v6"]["ledger"] as Array).pop_back()
	bmf["w3_extra"]["v6"]["next_fact_id"] = (bmf["w3_extra"]["v6"]["ledger"] as Array).size() + 1
	bads.append(["v6 账删除末条并同步 next_fact_id", bmf, "V6_REPLAY_MISSING_FACT"])
	var bph: Dictionary = sy.snapshot()
	for f in bph["w3_extra"]["v6"]["ledger"]:
		if str(f["kind"]) == "livestock_month":
			f["day"] = 29
			break
	bads.append(["livestock_month 提前到日29（阶段违规）", bph, "V6_REPLAY_PHASE_VIOLATION"])
	var ban: Dictionary = sa.snapshot()
	for f in ban["w3_extra"]["v6"]["ledger"]:
		if str(f["kind"]) == "livestock_adjust":
			f["after_old_fact_id"] = 999
			break
	bads.append(["livestock_adjust 锚点越界", ban, "V6_REPLAY_ANCHOR_MISMATCH"])
	for bspec in bads:
		var rr2: Dictionary = EconomySession.from_snapshot_v6(bspec[1], reg, tables)
		var got: String = str(rr2.get("code", ""))
		var msg: String = str(rr2.get("error", ""))
		var matched: bool = not bool(rr2.get("ok", true)) and got == str(bspec[2]) and msg.begins_with(got + "：")
		ck("v6 快照负例 %s 拒 %s" % [str(bspec[0]), str(bspec[2])], matched, "got=%s msg=%s" % [got, msg])
	ck("旧 from_snapshot 不接收 v6 快照", not bool(EconomySession.from_snapshot(sy.snapshot(), reg, tables).get("ok", true)))
	ck("所有篡改负例后原会话快照未被改动", canon(sy) == base)

	_finish()

func _finish() -> void:
	print("W3-05 RESULT passed=%d failed=%d total=%d" % [passed, failed, passed + failed])
	quit(1 if failed > 0 else 0)
