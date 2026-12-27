extends SceneTree
## W3-06 v6 六畜规则层测试：独立 v6 容器/账本/RNG，复用冻结 W3-01 labor_allocate 等。
const EconomyLoader = preload("res://godot/scripts/economy/economy_loader.gd")
const EconomySession = preload("res://godot/scripts/economy/economy_session.gd")
const DataCatalog = preload("res://godot/scripts/core/data_catalog.gd")
var passed: int = 0
var failed: int = 0
var tables: Dictionary = {}
var clock: Dictionary = {}
var reg: Dictionary = {}

func _initialize() -> void: call_deferred("_run")
func ck(name: String, cond: bool, detail: String = "") -> void:
	if cond: passed += 1; print("  PASS  " + name)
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

func _run() -> void:
	print("== W3-06 v6 六畜测试 ==")
	var lr: Dictionary = EconomyLoader.load_tables_v6()
	if not ok("v6 装载十五表并交叉校验", lr): _finish(); return
	tables = lr["tables"]
	ck("v6 tables_hash 64 位且确定可复算", str(lr["table_hash"]).length() == 64 and str(lr["table_hash"]) == EconomyLoader.hash_tables_v6(tables), str(lr.get("table_hash", "")))
	print("  INFO  v6 tables_hash=", lr["table_hash"])
	var live: Dictionary = tables["livestock_params"]
	ck("六畜表常量与定稿一致：上限/工日/肉/粪肥", live["city_caps"] == {"pig": 60, "cattle": 20, "chicken": 200, "dog": 40, "sheep": 160} and int(live["labor_days_per_100_head_month"]["pig"]) == 300 and int(live["labor_days_per_100_head_month"]["cattle"]) == 900 and int(live["labor_days_per_100_head_month"]["horse"]) == 1200 and int(live["labor_days_per_100_head_month"]["dog"]) == 60 and int(live["meat_he_per_head_month"]["pig"]) == 18 and int(live["manure_units_per_100_head_month"]["cattle"]) == 50 and int(live["cattle_harvest_bonus_cap_bp"]) == 300 and int(live["dog_governance_cap_points"]) == 20 and int(live["meat_storage_cap_he"]) == 2400 and int(live["hunt_roll_max"]) == 9999)
	for spec in [["缺 livestock_params", "missing"], ["初猪超上限", "pig_cap"], ["初马超容量", "horse_cap"], ["初羊毛不一致", "wool"], ["动物顺序错", "animals"]]:
		var bad: Dictionary = tables.duplicate(true)
		var tag: String = str(spec[1])
		if tag == "missing": bad.erase("livestock_params")
		elif tag == "pig_cap": bad["initial_livestock"]["livestock"][0]["heads"]["pig"] = 61
		elif tag == "horse_cap": bad["initial_livestock"]["livestock"][0]["heads"]["horse"] = 33
		elif tag == "wool": bad["initial_livestock"]["livestock"][0]["initial_wool_units"] = 5404
		elif tag == "animals": bad["livestock_params"]["animal_ids"] = ["pig", "cattle", "chicken", "horse", "dog", "ox"]
		ck("loader 反例 " + str(spec[0]) + " 拒载", not bool(EconomyLoader.validate_tables_v6(bad).get("ok", true)))
	clock = DataCatalog.load_clock_config()["data"]
	reg = DataCatalog.load_state_registry()["data"]

	# ---------- 创建：初态/头数/羊毛/RNG ----------
	var made: Dictionary = newv()
	if not ok("create_v6 seed42 QIN", made): _finish(); return
	var s: RefCounted = made["session"]
	var init_ok: bool = true
	var init_expect: Dictionary = {"qin_qixi": [32, 10, 120, 24, 20, 80, 5403, 32, 250, 20], "qin_weibei": [26, 12, 100, 40, 16, 70, 4245, 48, 300, 16]}
	for rid in ["qin_qixi", "qin_weibei"]:
		var st0: Dictionary = s._v6._state["regions"][rid]
		var ex: Array = init_expect[rid]
		init_ok = init_ok and int(st0["heads"]["pig"]) == ex[0] and int(st0["heads"]["cattle"]) == ex[1] and int(st0["heads"]["chicken"]) == ex[2] and int(st0["heads"]["horse"]) == ex[3] and int(st0["heads"]["dog"]) == ex[4] and int(st0["heads"]["sheep"]) == ex[5] and int(st0["strategic_resources"]["wool_units"]) == ex[6] and int(st0["strategic_resources"]["cattle_hide_units"]) == 0 and int(st0["strategic_resources"]["arrow_feather_units"]) == 0 and int(st0["meat_stock_he"]) == 0 and int(st0["services"]["cattle_harvest_bonus_bp"]) == 0 and int(st0["services"]["dog_governance_points"]) == 0 and int(st0["last_labor"]["satisfaction_bp"]) == 10000 and int(st0["last_settled_ym"]) == 0
		var view: Dictionary = s.get_city_livestock_view(rid)
		init_ok = init_ok and bool(view.get("ok", false)) and int(view["horse_pasture_capacity_heads"]) == ex[7] and int(view["horse_pasture_capacity_heads"]) >= int(st0["heads"]["horse"])
	ck("两城六畜初值/战略资源/服务/劳动占位/马场容量均按表冻结", init_ok)
	var s_same: RefCounted = newv()["session"]
	ck("同 seed 两会话 v6 RNG 初态相同且独立", str(s._v6.rng_snapshot()["seed"]) == str(s_same._v6.rng_snapshot()["seed"]) and str(s._v6.rng_snapshot()["state"]) == str(s_same._v6.rng_snapshot()["state"]))
	var s_diff: RefCounted = newv(43)["session"]
	ck("不同 seed v6 RNG 种子不同", str(s._v6.rng_snapshot()["seed"]) != str(s_diff._v6.rng_snapshot()["seed"]))
	var rng0: String = str(s._v6.rng_snapshot()["state"])
	ok("首月前推进 29 日", s.run_days(29))
	ck("日30 月结前不抽猎、v6 RNG 游标不动", str(s._v6.rng_snapshot()["state"]) == rng0 and vfacts(s, "livestock_month").is_empty())

	# ---------- 首月满人工：精确规则 ----------
	var r30: Dictionary = s.run_days(1)
	if not ok("首月 run_days(1) 进入 -770-02-01", r30): _finish(); return
	ck("月结后 v6 RNG 游标前进（两城各抽一次）", str(s._v6.rng_snapshot()["state"]) != rng0)
	var lms: Array = vfacts(s, "livestock_month")
	ck("首月恰 2 条 livestock_month，城升序 qixi→weibei", lms.size() == 2 and str(lms[0]["region_id"]) == "qin_qixi" and str(lms[1]["region_id"]) == "qin_weibei" and int(lms[0]["fact_id"]) == 3 and int(lms[1]["fact_id"]) == 4)
	var lm0: Dictionary = lms[0]
	var lf0: Dictionary = fact_by_id(s, int(lm0["labor_fact_id"]))
	ck("岐西 L_req=694/L_alloc=694/sat=10000，绑定旧 labor_allocate 事实 request1", int(lm0["labor_required_days"]) == 694 and int(lm0["labor_allocated_days"]) == 694 and int(lm0["labor_sat_bp"]) == 10000 and not bool(lm0["labor_shortfall_flag"]) and int(lm0["labor_fact_id"]) == 5 and int(lm0["labor_request_id"]) == 1 and int(lm0["after_old_fact_id"]) == 5 and str(lf0.get("use", "")) == "pasture_herding" and str(lf0.get("demander", "")) == "w3_06_livestock" and int(lf0.get("priority", -1)) == 3 and int(lf0.get("request_id", -1)) == 1 and int(lf0.get("days_allocated", -1)) == 694 and str(lf0.get("plot_id", "x")) == "" and str(lf0.get("asset_id", "x")) == "")
	var roll0: int = int(lm0["hunt_roll"])
	var hraw0: int = (20 * 5 * roll0) / 9999
	var prod0: int = 576 + 120 + 80 + hraw0
	ck("岐西满人工产出：猪576/蛋120/羊80/猎 raw=floor(20×5×roll/9999)=" + str(hraw0) + "、合肉=" + str(prod0), int(lm0["pork_meat_he"]) == 576 and int(lm0["egg_meat_he"]) == 120 and int(lm0["mutton_meat_he"]) == 80 and int(lm0["hunt_raw_he"]) == hraw0 and int(lm0["hunt_meat_he"]) == hraw0 and int(lm0["meat_production_he"]) == prod0 and int(lm0["meat_before_production_he"]) == 0 and int(lm0["meat_after_production_he"]) == prod0 and int(lm0["meat_overflow_he"]) == 0)
	ck("岐西满人工：牛皮10/箭羽120/羊毛增2400", int(lm0["cattle_hide_added_units"]) == 10 and int(lm0["arrow_feather_added_units"]) == 120 and int(lm0["wool_added_units"]) == 2400)
	ck("岐西 1 月冬季羊毛：5403+2400，需5403耗5403缺0余2400", int(lm0["wool_stock_before_winter_units"]) == 7803 and int(lm0["winter_wool_need_units"]) == 5403 and int(lm0["winter_wool_consumed_units"]) == 5403 and int(lm0["winter_wool_shortfall_units"]) == 0 and int(lm0["wool_stock_after_units"]) == 2400)
	ck("岐西粪肥 base22/add22，amendments 3000→3022 且回写共享旧态", int(lm0["manure_base_units"]) == 22 and int(lm0["manure_added_units"]) == 22 and int(lm0["amendments_manure_before_units"]) == 3000 and int(lm0["amendments_manure_after_units"]) == 3022 and int(s._core._state["agronomy"]["regions"]["qin_qixi"]["amendments"]["manure_units"]) == 3022)
	ck("岐西服务值：牛粮 bp250、犬治理20", int(lm0["cattle_harvest_bonus_bp"]) == 250 and int(lm0["dog_governance_points"]) == 20 and int(s._v6._state["regions"]["qin_qixi"]["services"]["cattle_harvest_bonus_bp"]) == 250 and int(s._v6._state["regions"]["qin_qixi"]["services"]["dog_governance_points"]) == 20)
	var lm1: Dictionary = lms[1]
	var roll1: int = int(lm1["hunt_roll"])
	var hraw1: int = (16 * 5 * roll1) / 9999
	ck("渭北满人工：L_req=856/产出/牛皮12/箭羽100/粪肥27→amendments 3027", int(lm1["labor_required_days"]) == 856 and int(lm1["labor_allocated_days"]) == 856 and int(lm1["labor_sat_bp"]) == 10000 and int(lm1["hunt_raw_he"]) == hraw1 and int(lm1["pork_meat_he"]) == 468 and int(lm1["egg_meat_he"]) == 100 and int(lm1["mutton_meat_he"]) == 70 and int(lm1["meat_production_he"]) == 638 + hraw1 and int(lm1["cattle_hide_added_units"]) == 12 and int(lm1["arrow_feather_added_units"]) == 100 and int(lm1["wool_added_units"]) == 2100 and int(lm1["wool_stock_before_winter_units"]) == 6345 and int(lm1["winter_wool_need_units"]) == 4245 and int(lm1["winter_wool_consumed_units"]) == 4245 and int(lm1["wool_stock_after_units"]) == 2100 and int(lm1["manure_base_units"]) == 27 and int(lm1["manure_added_units"]) == 27 and int(lm1["amendments_manure_after_units"]) == 3027 and int(lm1["cattle_harvest_bonus_bp"]) == 300 and int(lm1["dog_governance_points"]) == 16)
	var res_view: Dictionary = s.get_city_resources("qin_qixi")
	var view_before: String = canon(s)
	var view2: Dictionary = s.get_city_livestock_view("qin_qixi")
	ck("查询只读：get_city_resources/livestock_view 返回真实库存、不写快照", bool(res_view.get("ok", false)) and bool(view2.get("ok", false)) and int(res_view["cattle_hide_units"]) == 10 and int(res_view["arrow_feather_units"]) == 120 and int(res_view["wool_units"]) == 2400 and int(res_view["meat_stock_he"]) == int(s._v6._state["regions"]["qin_qixi"]["meat_stock_he"]) and int(res_view["military_horses_available_heads"]) == 24 and int(view2["last_livestock_month"]["fact_id"]) == 3 and canon(s) == view_before)

	# ---------- 第 2 月：非冬季、粪肥续累、月界 ----------
	var r60: Dictionary = s.run_days(30)
	if not ok("继续推进 30 日到 -770-03-01", r60): _finish(); return
	var lm_feb: Array = []
	for f in vfacts(s, "livestock_month"):
		if int(f["month"]) == 2: lm_feb.append(f)
	ck("2 月非冬季：need/consumed/shortfall=0，羊毛库存=期初+新增", lm_feb.size() == 2 and int(lm_feb[0]["winter_wool_need_units"]) == 0 and int(lm_feb[0]["winter_wool_consumed_units"]) == 0 and int(lm_feb[0]["winter_wool_shortfall_units"]) == 0 and int(lm_feb[0]["wool_stock_after_units"]) == int(lm_feb[0]["wool_stock_before_winter_units"]) and int(lm_feb[0]["wool_stock_before_winter_units"]) == 2400 + int(lm_feb[0]["wool_added_units"]))
	var jan_add: int = int(lm0["manure_added_units"])
	var feb_amend_ok: bool = int(lm_feb[0]["amendments_manure_before_units"]) == 3022 and int(lm_feb[0]["amendments_manure_after_units"]) == 3022 + int(lm_feb[0]["manure_added_units"]) and int(s._core._state["agronomy"]["regions"]["qin_qixi"]["amendments"]["manure_units"]) == 3022 + int(lm_feb[0]["manure_added_units"])
	ck("粪肥月结续累：2 月 before=1 月 after，after=before+added 并与共享 amendments 一致", feb_amend_ok and jan_add > 0)

	# ---------- 全零六畜：仍抽猎、L_req=0 不调 labor_allocate ----------
	var sz: RefCounted = newv()["session"]
	for rid in ["qin_qixi", "qin_weibei"]:
		for a in ["pig", "cattle", "chicken", "horse", "dog", "sheep"]:
			ok("全零设置 %s/%s" % [rid, a], sz.set_livestock(rid, a, 0))
	var old_labor_before: int = ofacts(sz, "labor_allocation").size()
	var rz: Dictionary = sz.run_days(30)
	ck("全零六畜月结成功并进入 -770-02-01", bool(rz.get("ok", false)) and sz.clock_snapshot()["month"] == 2, str(rz.get("error", "")))
	var zl: Array = vfacts(sz, "livestock_month")
	var zl_ok: bool = zl.size() == 2 and ofacts(sz, "labor_allocation").size() == old_labor_before
	for zf in zl:
		zl_ok = zl_ok and int(zf["labor_required_days"]) == 0 and int(zf["labor_allocated_days"]) == 0 and int(zf["labor_sat_bp"]) == 10000 and int(zf["labor_fact_id"]) == 0 and int(zf["labor_request_id"]) == 0 and int(zf["hunt_roll"]) >= 0 and int(zf["hunt_roll"]) <= 9999 and int(zf["hunt_raw_he"]) == 0 and int(zf["meat_production_he"]) == 0 and int(zf["manure_base_units"]) == 0 and int(zf["manure_added_units"]) == 0 and int(zf["cattle_harvest_bonus_bp"]) == 0 and int(zf["dog_governance_points"]) == 0
	ck("全零：不调用旧 labor_allocate、L_req/alloc=0、sat=10000、零产出仍写事实并抽猎 roll", zl_ok and int(zl[0]["after_old_fact_id"]) == 4 and int(zl[0]["hunt_roll"]) >= 0 and int(zl[0]["hunt_roll"]) <= 9999)
	# 与真正同月数同 seed 的基线比较（sz 月1 结束进入月2 day1，v6 RNG 月末应等于 s 在月1 结束时的状态）
	var s_base1: RefCounted = newv()["session"]
	s_base1.run_days(30)
	ck("全零城仍每城抽 1 次：RNG 末态与同 seed 正常存栏一月末完全相同", str(sz._v6.rng_snapshot()["state"]) == str(s_base1._v6.rng_snapshot()["state"]) and str(sz._v6.rng_snapshot()["seed"]) == str(s_base1._v6.rng_snapshot()["seed"]))

	# ---------- 缺工：labor_sat_bp 同率削减 ----------
	var sl: RefCounted = newv()["session"]
	ok("缺工场景推进到 day30", sl.run_days(29))
	var lab_now: Dictionary = sl.preview_labor("qin_qixi")
	var remain: int = int(lab_now["labor"]["remaining_days"])
	var drain: Dictionary = sl.economy_request({"kind": "labor_allocate", "region_id": "qin_qixi", "demands": [{"demander": "test_drain", "use": "farm_core", "priority": 1, "days_needed": remain}]})
	ck("先用合法 farm_core 优先需求占满 qixi 剩余工日", bool(drain.get("ok", false)) and remain > 0, str(drain.get("message", "")))
	var rl: Dictionary = sl.run_days(1)
	var ll: Array = vfacts(sl, "livestock_month")
	var ll0: Dictionary = {}
	for f in ll:
		if str(f["region_id"]) == "qin_qixi": ll0 = f
	ck("缺工月结仍成功写事实", bool(rl.get("ok", false)) and not ll0.is_empty(), str(rl.get("error", "")))
	if not ll0.is_empty():
		var sat: int = int(ll0["labor_sat_bp"])
		var alloc_d: int = int(ll0["labor_allocated_days"])
		var req_d: int = int(ll0["labor_required_days"])
		var sat_exp: int = mini(10000, (alloc_d * 10000) / req_d) if req_d > 0 else 10000
		var hr: int = int(ll0["hunt_raw_he"])
		var ck_labor: bool = req_d == 694 and alloc_d < req_d and sat == sat_exp and bool(ll0["labor_shortfall_flag"]) and int(ll0["labor_fact_id"]) > 0 and int(ll0["after_old_fact_id"]) == int(ll0["labor_fact_id"])
		ck_labor = ck_labor and int(ll0["pork_meat_he"]) == (32 * 18 * sat) / 10000 and int(ll0["egg_meat_he"]) == (120 * 1 * sat) / 10000 and int(ll0["mutton_meat_he"]) == (80 * 1 * sat) / 10000 and int(ll0["hunt_meat_he"]) == (hr * sat) / 10000 and int(ll0["meat_production_he"]) == int(ll0["pork_meat_he"]) + int(ll0["egg_meat_he"]) + int(ll0["mutton_meat_he"]) + int(ll0["hunt_meat_he"])
		ck_labor = ck_labor and int(ll0["cattle_hide_added_units"]) == (10 * sat) / 10000 and int(ll0["arrow_feather_added_units"]) == (120 * sat) / 10000 and int(ll0["wool_added_units"]) == (80 * 30 * sat) / 10000 and int(ll0["manure_base_units"]) == 22 and int(ll0["manure_added_units"]) == (22 * sat) / 10000 and int(ll0["cattle_harvest_bonus_bp"]) == (10 * 25 * sat) / 10000 and int(ll0["dog_governance_points"]) == (20 * 1 * sat) / 10000 and int(ll0["amendments_manure_after_units"]) == 3000 + int(ll0["manure_added_units"])
		ck("缺工：L_req=694 不减头，sat 同率削减全部产出/服务/粪肥（逐项 floor）", ck_labor, "sat=%d alloc=%d hr=%d" % [sat, alloc_d, hr])

	# ---------- 旧 RNG 不受猎取影响 ----------
	var v4t: Dictionary = {}
	for key in EconomyLoader.V4_TABLE_KEYS: v4t[key] = tables[key]
	var sv4: Dictionary = EconomySession.create_v4(42, clock, reg, "QIN", v4t)
	if ok("v4 兼容会话创建（同一 v6 表集只取十一表）", sv4):
		var s4: RefCounted = sv4["session"]
		ok("v4 对照推进 30 天", s4.run_days(30))
		var sr: Dictionary = s_base1.snapshot()["rules"]["rng"]
		var r4: Dictionary = s4.snapshot()["rules"]["rng"]
		ck("v6 捕猎不读写旧 rules.rng：weather/pest/misc 末态与纯 v4 同 seed 30 天完全一致", str(sr) == str(r4), "v6=%s v4=%s" % [str(sr["misc"]), str(r4["misc"])])

	# ---------- 冬季羊毛不足：只记缺口，不扣指标/人口 ----------
	var sw: RefCounted = newv()["session"]
	ok("羊毛不足场景 sheep=0", sw.set_livestock("qin_qixi", "sheep", 0))
	# 内部受控边界夹具：直接置羊毛 0 只为单月算术断言；合法公开流程端到端见下方 swp。
	sw._v6._state["regions"]["qin_qixi"]["strategic_resources"]["wool_units"] = 0
	var rw: Dictionary = sw.run_days(30)
	var lw0: Dictionary = {}
	for f in vfacts(sw, "livestock_month"):
		if str(f["region_id"]) == "qin_qixi": lw0 = f
	var dw0: Dictionary = {}
	for f in vfacts(sw, "diet_month"):
		if str(f["region_id"]) == "qin_qixi": dw0 = f
	ck("冬季羊毛不足：need5403/consumed0/shortfall5403/after0，不扣饱食/健康/人口（肉食少羊肉致健康67但非缺羊毛扣分）", bool(rw.get("ok", false)) and int(lw0["winter_wool_need_units"]) == 5403 and int(lw0["winter_wool_consumed_units"]) == 0 and int(lw0["winter_wool_shortfall_units"]) == 5403 and int(lw0["wool_stock_after_units"]) == 0 and int(lw0["wool_added_units"]) == 0 and int(dw0["satiety_after"]) == 100 and int(dw0["diet_health_after"]) == 67 and int(sw._v6.total_population("qin_qixi")) == 5403)
	# 合法公开流程端到端：公开 set_livestock(sheep=0) 后连跑 390 日，次年 1 月自然出现羊毛缺口
	var swp: RefCounted = newv()["session"]
	ok("羊毛不足公开流程：set_livestock qin_qixi sheep=0", swp.set_livestock("qin_qixi", "sheep", 0))
	var rwpre: Dictionary = swp.run_days(389)
	var pop_pre_w: int = swp._v6.total_population("qin_qixi")
	var rwp: Dictionary = swp.run_days(1)
	var lwp: Dictionary = {}
	for f in vfacts(swp, "livestock_month"):
		if str(f["region_id"]) == "qin_qixi" and int(f["year"]) == -769 and int(f["month"]) == 1: lwp = f
	ck("羊毛不足合法公开流程：389 日到 -769-01-30 后结算 1 日到 -769-02-01，次年 1 月 need=当日人口/consumed0/shortfall=人口/after0、不扣人口", bool(rwpre.get("ok", false)) and bool(rwp.get("ok", false)) and swp.clock_snapshot()["year"] == -769 and swp.clock_snapshot()["month"] == 2 and swp.clock_snapshot()["day"] == 1 and not lwp.is_empty() and int(lwp["winter_wool_need_units"]) == pop_pre_w and int(lwp["winter_wool_consumed_units"]) == 0 and int(lwp["winter_wool_shortfall_units"]) == pop_pre_w and int(lwp["wool_stock_after_units"]) == 0 and int(lwp["wool_added_units"]) == 0 and swp._v6.total_population("qin_qixi") == pop_pre_w, "pop_pre=%d need=%s short=%s pop_after=%s clock=%s err=%s" % [pop_pre_w, str(lwp.get("winter_wool_need_units", "")), str(lwp.get("winter_wool_shortfall_units", "")), str(swp._v6.total_population("qin_qixi")), str(swp.clock_snapshot()), str(rwp.get("error", ""))])

	# ---------- 肉池上限与溢出 ----------
	var sm: RefCounted = newv()["session"]
	for pair in [["pig", 60], ["chicken", 200], ["sheep", 160], ["dog", 40]]:
		ok("拉满 qixi %s=%d" % [pair[0], pair[1]], sm.set_livestock("qin_qixi", pair[0], pair[1]))
	var rm: Dictionary = sm.run_days(150)
	var m_ov: Dictionary = {}; var m_first: Dictionary = {}
	for f in vfacts(sm, "livestock_month"):
		if str(f["region_id"]) == "qin_qixi":
			if int(f["month"]) == 1: m_first = f
			if int(f["meat_overflow_he"]) > 0 and m_ov.is_empty(): m_ov = f
	ck("满产多月：首月池值=产出；首次溢出月 after=2400、overflow=before+prod−2400>0（before 为上月消费后结转）", bool(rm.get("ok", false)) and int(m_first["meat_before_production_he"]) == 0 and int(m_first["meat_after_production_he"]) == int(m_first["meat_production_he"]) and not m_ov.is_empty() and int(m_ov["meat_before_production_he"]) < 2400 and int(m_ov["meat_before_production_he"]) + int(m_ov["meat_production_he"]) > 2400 and int(m_ov["meat_after_production_he"]) == 2400 and int(m_ov["meat_overflow_he"]) == int(m_ov["meat_before_production_he"]) + int(m_ov["meat_production_he"]) - 2400 and int(m_ov["meat_overflow_he"]) > 0)

	# ---------- 月界：日30 前登记计入当月，结后/次月只影响下一未结月 ----------
	var m30a: RefCounted = newv()["session"]
	ok("月界 A：推进到 -770-01-30", m30a.run_days(29))
	ok("月界 A：日30 月结块前调 pig→60", m30a.set_livestock("qin_qixi", "pig", 60))
	var adjA: Array = vfacts(m30a, "livestock_adjust")
	ck("月界 A：adjust 记日期 -770-01-30 且锚=当时旧 frontier=4", adjA.size() == 1 and adjA[0]["date"] == {"year": -770, "month": 1, "day": 30} and int(adjA[0]["after_old_fact_id"]) == 4)
	ok("月界 A：过日30 月结", m30a.run_days(1))
	var a_jan: Dictionary = {}
	for f in vfacts(m30a, "livestock_month"):
		if int(f["month"]) == 1 and str(f["region_id"]) == "qin_qixi": a_jan = f
	ck("月界 A：1 月 livestock_month 使用日30 块前调整后的 pig=60（产出1080）", int(a_jan["heads_snapshot"]["pig"]) == 60 and int(a_jan["pork_meat_he"]) == 1080)
	var m30b: RefCounted = newv()["session"]
	ok("月界 B：推进 30 日到 -770-02-01 已结 1 月", m30b.run_days(30))
	ok("月界 B：次月月结前调 pig→60", m30b.set_livestock("qin_qixi", "pig", 60))
	var bc: Dictionary = m30b.clone()
	ck("月界 B：含 livestock_adjust 的未结月快照 clone 成功且规范文本相等", bool(bc.get("ok", false)) and canon(bc["session"]) == canon(m30b), str(bc.get("error", "")))
	ok("月界 B：推进 30 日到 -770-03-01 结算 2 月", m30b.run_days(30))
	var b_jan: Dictionary = {}; var b_feb: Dictionary = {}
	for f in vfacts(m30b, "livestock_month"):
		if str(f["region_id"]) == "qin_qixi":
			if int(f["month"]) == 1: b_jan = f
			elif int(f["month"]) == 2: b_feb = f
	ck("月界 B：1 月已结保持 pig=32，2 月才生效 pig=60", int(b_jan["heads_snapshot"]["pig"]) == 32 and int(b_jan["pork_meat_he"]) == 576 and int(b_feb["heads_snapshot"]["pig"]) == 60 and int(b_feb["pork_meat_he"]) == 1080)

	# ---------- 整月原子回滚（岁末注入失败后 core/rules/v6 全恢复，重试成功） ----------
	var sf: Dictionary = newv(42, "QIN", {"inject_settlement_failure": true})
	if ok("注入失败会话创建", sf):
		var sfi: RefCounted = sf["session"]
		ok("注入会话推进 359 日到 -770-12-30", sfi.run_days(359))
		ck("注入会话当前为 -770-12-30 且 12 月未结", sfi.clock_snapshot()["month"] == 12 and sfi.clock_snapshot()["day"] == 30 and vfacts(sfi, "livestock_month").size() == 22)
		var pre_fail: String = canon(sfi)
		var fail_r: Dictionary = sfi.run_day()
		ck("日30 岁末注入失败：run_day 失败并回滚整月", not bool(fail_r.get("ok", true)) and bool(fail_r.get("w3_rolled_back", false)) and canon(sfi) == pre_fail, "ok=%s rolled=%s" % [str(fail_r.get("ok", "")), str(fail_r.get("w3_rolled_back", ""))])
		ck("失败后 v6 月结事实仍只有 22 条 livestock_month、时钟未推进", vfacts(sfi, "livestock_month").size() == 22 and sfi.clock_snapshot()["day"] == 30)
		var retry: Dictionary = sfi.run_day()
		ck("回滚后重试成功进入 -769-01-01（v6 事实 24 条、年结1）", bool(retry.get("ok", false)) and str(retry.get("error", "")) == "" and sfi.clock_snapshot()["year"] == -769 and sfi.clock_snapshot()["month"] == 1 and sfi.clock_snapshot()["day"] == 1 and vfacts(sfi, "livestock_month").size() == 24 and bool(retry.get("year_finished", false)), str(retry.get("error", "")))

	# ---------- 普通收获牛粮加成钩子 ----------
	# 用独立会话推进到 12-01（之前已由 11-30 六畜月结写入 bp=250）
	var sh: RefCounted = newv()["session"]
	var rh: Dictionary = sh.run_days(330)
	if not ok("钩子会话推进到 -770-12-01", rh): _finish(); return
	ck("钩子前服务值：岐西 cattle_harvest_bonus_bp=250（上一月已提交）", int(sh._v6._state["regions"]["qin_qixi"]["services"]["cattle_harvest_bonus_bp"]) == 250)
	var gpre: Dictionary = sh._core.GranaryV4._g(sh._core, "qin_qixi")
	var pre_room: int = maxi(0, int(gpre["capacity_he"]) - sh._core.GranaryV4._total(gpre))
	var nold: int = sh._core._ledger.size()
	var harv: Dictionary = sh.economy_request({"kind": "harvest", "region_id": "qin_qixi", "plot_id": "qin_qixi_p02"})
	if not ok("普通日 harvest qin_qixi_p02 成功", harv): _finish(); return
	var hf: Dictionary = {}
	for f in harv.get("facts", []):
		if str(f["kind"]) == "harvest_yield": hf = f
	ck("旧 harvest 照常 POSTED：output_units 净产、seed_reserved_he 留种、yield_breakdown 四键、无 v3_net 新字段", str(hf.get("inventory_posting_status", "")) == "POSTED_W3_04_GRANARY" and str(hf.get("output_kind", "")) == "grain" and int(hf.get("output_units", 0)) > 0 and hf.has("seed_reserved_he") and not hf.has("seed_used_he") and not hf.has("v3_net_harvest_he") and hf["yield_breakdown"].has("gross_candidate_he") and hf["yield_breakdown"].has("field_harvest_loss_he") and hf["yield_breakdown"].has("net_harvest_he") and hf["yield_breakdown"].has("sown_area_mu") and int(hf["seed_reserved_he"]) == (int(hf["stored_he"]) * 600) / 10000)
	var bfacts: Array = vfacts(sh, "cattle_bonus_harvest")
	ck("每笔五谷 harvest 恰写一条 cattle_bonus_harvest", bfacts.size() == 1 and str(sh._v6._ledger[-1]["kind"]) == "cattle_bonus_harvest")
	var bf: Dictionary = bfacts[0]
	var exp_room: int = maxi(0, pre_room - int(hf["stored_he"]))
	var exp_bonus: int = (int(hf["output_units"]) * 250) / 10000
	var exp_stored: int = mini(exp_bonus, exp_room)
	ck("牛粮字段/数量：bp=250、v3_net=output_units、room_before=预入库余容、bonus=floor(net×bp/10000)、stored=min(bonus,room)、overflow=bonus−stored", int(bf["bp"]) == 250 and int(bf["v3_net_harvest_he"]) == int(hf["output_units"]) and int(bf["harvest_fact_id"]) == int(hf["fact_id"]) and str(bf["crop_id"]) == str(hf["crop_id"]) and int(bf["room_before_he"]) == exp_room and int(bf["bonus_he"]) == exp_bonus and int(bf["stored_he"]) == exp_stored and int(bf["overflow_he"]) == exp_bonus - exp_stored, "room=%s/%s bonus=%s/%s stored=%s/%s" % [str(bf["room_before_he"]), str(exp_room), str(bf["bonus_he"]), str(exp_bonus), str(bf["stored_he"]), str(exp_stored)])
	ck("正余容正例：stored>0、配一对旧 store 且受旧冻结规则过账", exp_bonus > 0 and exp_stored > 0 and int(bf["stored_he"]) > 0 and int(bf["store_fact_id"]) > int(hf["fact_id"]) and int(bf["after_old_fact_id"]) == int(bf["store_fact_id"]))
	var sf_store: Dictionary = fact_by_id(sh, int(bf["store_fact_id"]))
	ck("配对旧 store：external_store/general/同作物/qty=stored_he/source_fact_id=harvest fact_id", str(sf_store.get("kind", "")) == "store" and str(sf_store.get("reason", "")) == "external_store" and str(sf_store.get("account", "")) == "general" and str(sf_store.get("region_id", "")) == "qin_qixi" and str(sf_store.get("crop_id", "")) == str(hf["crop_id"]) and int(sf_store.get("qty_he", -1)) == int(bf["stored_he"]) and int(sf_store.get("source_fact_id", -1)) == int(hf["fact_id"]))
	ck("旧账新增恰 harvest 与一条配对 store（无重复入库、无旧 harvest 加字段）", sh._core._ledger.size() == nold + 2 and str(sh._core._ledger[nold]["kind"]) == "harvest_yield" and str(sh._core._ledger[nold + 1]["kind"]) == "store")
	var hsnap: String = canon(sh)
	var hclone: Dictionary = sh.clone()
	ck("含普通 harvest 钩子与 cattle_bonus_harvest 的快照 clone 成功且规范文本逐字相等", bool(hclone.get("ok", false)) and canon(hclone["session"]) == hsnap, str(hclone.get("error", "")))

	# ---------- 籽粒回滚/PENDING 与 hemp 负正例 ----------
	var pending_neg: Dictionary = sh._v6.on_harvest_grain({"kind": "harvest_yield", "output_kind": "grain", "inventory_posting_status": "PENDING_W3_04_NOT_POSTED", "region_id": "qin_qixi", "crop_id": "wheat", "fact_id": 999, "output_units": 100})
	ck("钩子显式拒未过账籽粒 harvest（V6_HARVEST_NOT_POSTED），不产粮/不写事实", not bool(pending_neg.get("ok", true)) and str(pending_neg.get("code", "")) == "V6_HARVEST_NOT_POSTED" and str(sh._v6._ledger[-1]["kind"]) == "cattle_bonus_harvest")
	var hemp_fact: Dictionary = {"kind": "harvest_yield", "output_kind": "fiber", "inventory_posting_status": "PENDING_W3_04_NOT_POSTED", "region_id": "qin_qixi", "crop_id": "hemp", "fact_id": 999, "output_units": 100}
	var nv6: int = sh._v6._ledger.size()
	var hemp_r: Dictionary = sh._v6.on_harvest_grain(hemp_fact)
	ck("hemp 纤维不写牛粮加成事实、不触发籽粒 POSTED 要求（兼容旧非籽粒路径）", bool(hemp_r.get("ok", false)) and sh._v6._ledger.size() == nv6)
	# 篡改：旧 harvest 回滚为 PENDING（候选快照试图接受）→ 重演不相等拒
	var pb1: Dictionary = sh.snapshot()
	for f in pb1["economy"]["ledger"]:
		if str(f["kind"]) == "harvest_yield":
			f["inventory_posting_status"] = "PENDING_W3_04_NOT_POSTED"
	var pr1: Dictionary = EconomySession.from_snapshot_v6(pb1, reg, tables)
	ck("v6 快照把真实籽粒 harvest 回滚为 PENDING 拒收", exact_err(pr1, "GRANARY_REPLAY_UNPOSTED_GRAIN_HARVEST"), str(pr1.get("error", "")))
	var pb2: Dictionary = sh.snapshot()
	for f in pb2["economy"]["ledger"]:
		if str(f["kind"]) == "harvest_yield":
			f["output_units"] = int(f["output_units"]) - 100
	var pr2: Dictionary = EconomySession.from_snapshot_v6(pb2, reg, tables)
	ck("v6 快照篡改旧 harvest output_units 拒收", exact_err(pr2, "V6_REPLAY_FACT_MISMATCH"), str(pr2.get("error", "")))
	var pb3: Dictionary = sh.snapshot()
	for f in pb3["w3_extra"]["v6"]["ledger"]:
		if str(f["kind"]) == "cattle_bonus_harvest":
			f["stored_he"] = int(f["stored_he"]) - 10
	var pr3: Dictionary = EconomySession.from_snapshot_v6(pb3, reg, tables)
	ck("v6 快照篡改 cattle_bonus_harvest.stored_he 拒收", exact_err(pr3, "V6_REPLAY_STORE_BINDING_MISMATCH"), str(pr3.get("error", "")))
	var pb4: Dictionary = sh.snapshot()
	(pb4["w3_extra"]["v6"]["ledger"] as Array).pop_back()
	var pr4: Dictionary = EconomySession.from_snapshot_v6(pb4, reg, tables)
	ck("v6 快照删除 cattle_bonus_harvest 事实拒收", exact_err(pr4, "V6_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT"), str(pr4.get("error", "")))
	var pb5: Dictionary = sh.snapshot()
	for i in range((pb5["economy"]["ledger"] as Array).size()):
		var ff: Dictionary = pb5["economy"]["ledger"][i]
		if str(ff["kind"]) == "store" and int(ff["source_fact_id"]) > 0:
			ff["source_fact_id"] = 0
	var pr5: Dictionary = EconomySession.from_snapshot_v6(pb5, reg, tables)
	ck("v6 快照破坏配对 store 的 source_fact_id 拒收", exact_err(pr5, "V6_REPLAY_STORE_BINDING_MISMATCH"), str(pr5.get("error", "")))
	ck("钩子/负例之后原会话快照未被改动", canon(sh) == hsnap)

	# ---------- 重复 relief_refill（真实 harvest 后跨岁末）负例 ----------
	var srel_box: Dictionary = sh.clone()
	if ok("补粮夹具：含普通 harvest 的快照 clone 成功", srel_box):
		var srel: RefCounted = srel_box["session"]
		var rrel: Dictionary = srel.run_days(30)
		var rels: Array = ofacts(srel, "relief_refill")
		ck("真实 harvest 后跨岁末产生 relief_refill 事实", bool(rrel.get("ok", false)) and not rels.is_empty(), str(rrel.get("error", "")))
		if not rels.is_empty():
			var rtail: Dictionary = srel.snapshot()
			var rled0: Array = rtail["economy"]["ledger"]
			var rdup: Dictionary = (rels[0] as Dictionary).duplicate(true)
			rdup["fact_id"] = rled0.size() + 1
			rled0.append(rdup)
			rtail["economy"]["next_fact_id"] = rled0.size() + 1
			var rr_tail: Dictionary = EconomySession.from_snapshot_v6(rtail, reg, tables)
			ck("重复 relief_refill 追加账尾拒 V6_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT", exact_err(rr_tail, "V6_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT"), str(rr_tail.get("error", "")))
			var rmid: Dictionary = srel.snapshot()
			var rled1: Array = rmid["economy"]["ledger"]
			var ridx: int = -1
			for i in range(rled1.size()):
				if str((rled1[i] as Dictionary)["kind"]) == "relief_refill":
					ridx = i
					break
			rled1.insert(ridx + 1, (rled1[ridx] as Dictionary).duplicate(true))
			for i in range(rled1.size()): (rled1[i] as Dictionary)["fact_id"] = i + 1
			rmid["economy"]["next_fact_id"] = rled1.size() + 1
			var rr_mid: Dictionary = EconomySession.from_snapshot_v6(rmid, reg, tables)
			ck("重复 relief_refill 插中间并重编号拒 V6_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT", exact_err(rr_mid, "V6_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT"), str(rr_mid.get("error", "")))

	# ---------- P0-1 混合真实历史：手工配工+田管+sow+fallow+调人+隐藏+普通harvest+set_livestock，跨月跨年 ----------
	var mx: RefCounted = newv()["session"]
	if not ok("混合历史：手工 farm_core 配工 qin_qixi_p01", mx.economy_request({"kind": "labor_allocate", "region_id": "qin_qixi", "demands": [{"demander": "independent_review", "use": "farm_core", "priority": 1, "days_needed": 10, "plot_id": "qin_qixi_p01"}]})): _finish(); return
	if not ok("混合历史：transfer_people qin_qixi→qin_weibei farmers age20 male qty1", mx.economy_request({"kind": "transfer_people", "from_region": "qin_qixi", "to_region": "qin_weibei", "class_id": "farmers", "age_bucket": 20, "qty": 1, "sex": "male", "reason": "mixed_history"})): _finish(); return
	if not ok("混合历史：hidden_attachment qin_qixi crafts age20 male qty1 attach", mx.economy_request({"kind": "hidden_attachment", "region_id": "qin_qixi", "class_id": "crafts", "age_bucket": 20, "qty": 1, "sex": "male", "direction": "attach", "reason": "mixed_history"})): _finish(); return
	if not ok("混合历史：set_livestock qin_qixi pig=40", mx.set_livestock("qin_qixi", "pig", 40)): _finish(); return
	if not ok("混合历史：run_days(11) 到 -770-01-12", mx.run_days(11)): _finish(); return
	if not ok("混合历史：qin_qixi_p02 追肥 fertilize_apply", mx.economy_request({"kind": "labor_allocate", "region_id": "qin_qixi", "demands": [{"demander": "field:fertilize_apply", "use": "farm_fertility", "priority": 4, "days_needed": 2, "plot_id": "qin_qixi_p02", "operation": "fertilize_apply", "area_mu": 140, "crop_id": "wheat"}]})): _finish(); return
	if not ok("混合历史：qin_qixi_p02 防虫 protect_pest", mx.economy_request({"kind": "labor_allocate", "region_id": "qin_qixi", "demands": [{"demander": "field:protect_pest", "use": "farm_core", "priority": 3, "days_needed": 1, "plot_id": "qin_qixi_p02", "operation": "protect_pest", "area_mu": 140, "crop_id": "wheat"}]})): _finish(); return
	if not ok("混合历史：qin_qixi_p01 set_fallow", mx.economy_request({"kind": "set_fallow", "region_id": "qin_qixi", "plot_id": "qin_qixi_p01"})): _finish(); return
	ck("混合历史前段事实：手工配工+田管+调人+隐藏+调头+休耕均已入旧/v6 账", ofacts(mx, "management_operation").size() == 2 and ofacts(mx, "transfer").size() == 1 and ofacts(mx, "hidden").size() == 1 and ofacts(mx, "fallow_start").size() == 1 and vfacts(mx, "livestock_adjust").size() == 1)
	var cm_mid: Dictionary = mx.clone()
	ck("混合历史中段（田管/调人/隐藏/休耕后）clone 成功且规范文本逐字相等", bool(cm_mid.get("ok", false)) and canon(cm_mid["session"]) == canon(mx), str(cm_mid.get("error", "")))
	if not ok("混合历史：run_days(118) 到 -770-05-10", mx.run_days(118)): _finish(); return
	if not ok("混合历史：普通 harvest qin_qixi_p02", mx.economy_request({"kind": "harvest", "region_id": "qin_qixi", "plot_id": "qin_qixi_p02"})): _finish(); return
	ck("混合历史首个 harvest 后旧 harvest_yield=1、v6 cattle_bonus_harvest=1", ofacts(mx, "harvest_yield").size() == 1 and vfacts(mx, "cattle_bonus_harvest").size() == 1 and str(ofacts(mx, "harvest_yield")[0]["inventory_posting_status"]) == "POSTED_W3_04_GRANARY")
	if not ok("混合历史：run_days(111) 到 -770-09-01", mx.run_days(111)): _finish(); return
	if not ok("混合历史：公开 sow wheat qin_qixi_p01 area_mu=1", mx.economy_request({"kind": "sow", "region_id": "qin_qixi", "plot_id": "qin_qixi_p01", "crop_id": "wheat", "area_mu": 1})): _finish(); return
	if not ok("混合历史：run_days(240) 跨岁末到 -769-05-01", mx.run_days(240)): _finish(); return
	if not ok("混合历史：播种后普通 harvest qin_qixi_p01", mx.economy_request({"kind": "harvest", "region_id": "qin_qixi", "plot_id": "qin_qixi_p01"})): _finish(); return
	ck("混合历史终态时钟 -769-05-01 且 sow=1、harvest_yield=2、cattle_bonus=2、livestock_month/diet_month 各32", mx.clock_snapshot()["year"] == -769 and mx.clock_snapshot()["month"] == 5 and mx.clock_snapshot()["day"] == 1 and ofacts(mx, "sow").size() == 1 and ofacts(mx, "harvest_yield").size() == 2 and vfacts(mx, "cattle_bonus_harvest").size() == 2 and vfacts(mx, "livestock_month").size() == 32 and vfacts(mx, "diet_month").size() == 32)
	var mx_before: String = canon(mx)
	var cm_fin: Dictionary = mx.clone()
	ck("混合历史最终快照 clone 恢复成功且规范文本逐字相等", bool(cm_fin.get("ok", false)) and canon(cm_fin["session"]) == mx_before, str(cm_fin.get("error", "")))
	if not bool(cm_fin.get("ok", false)): _finish(); return
	var cf_direct: Dictionary = EconomySession.from_snapshot_v6(mx.snapshot(), reg, tables)
	ck("混合历史最终快照 from_snapshot_v6 直接恢复成功且规范文本逐字相等", bool(cf_direct.get("ok", false)) and canon(cf_direct["session"]) == mx_before, str(cf_direct.get("error", "")))
	var sx: Dictionary = mx.snapshot()
	var fs: Dictionary = cm_fin["session"].snapshot()
	ck("混合历史 clone 的 state/rules/RNG/双账/tables_hash 逐字一致", EconomyLoader.canonical_text(sx["w3_extra"]["v6"]["state"]) == EconomyLoader.canonical_text(fs["w3_extra"]["v6"]["state"]) and EconomyLoader.canonical_text(sx["rules"]) == EconomyLoader.canonical_text(fs["rules"]) and EconomyLoader.canonical_text(sx["w3_extra"]["v6"]["rng"]) == EconomyLoader.canonical_text(fs["w3_extra"]["v6"]["rng"]) and EconomyLoader.canonical_text(sx["economy"]["ledger"]) == EconomyLoader.canonical_text(fs["economy"]["ledger"]) and EconomyLoader.canonical_text(sx["w3_extra"]["v6"]["ledger"]) == EconomyLoader.canonical_text(fs["w3_extra"]["v6"]["ledger"]) and str(sx["w3_extra"]["v6"]["tables_hash"]) == str(fs["w3_extra"]["v6"]["tables_hash"]))
	var rmx_o: Dictionary = mx.run_days(30)
	var rmx_c: Dictionary = cm_fin["session"].run_days(30)
	ck("混合历史 clone 续跑 30 日与不中断一致（时钟/state/rules/RNG/双账/规范文本）", bool(rmx_o.get("ok", false)) and bool(rmx_c.get("ok", false)) and mx.clock_snapshot()["year"] == -769 and mx.clock_snapshot()["month"] == 6 and canon(mx) == canon(cm_fin["session"]) and EconomyLoader.canonical_text(mx.snapshot()["rules"]) == EconomyLoader.canonical_text(cm_fin["session"].snapshot()["rules"]) and EconomyLoader.canonical_text(mx.snapshot()["w3_extra"]["v6"]["rng"]) == EconomyLoader.canonical_text(cm_fin["session"].snapshot()["w3_extra"]["v6"]["rng"]), str(rmx_o.get("error", "")) + "/" + str(rmx_c.get("error", "")))

	# ---------- 内部保留 demander 守门：W3-06 岁牧保留名禁止公开伪造 ----------
	var rsv6: RefCounted = newv()["session"]
	if not ok("保留 demander 夹具：v6 先推进1日", rsv6.run_days(1)): _finish(); return
	var gr6_0: String = canon(rsv6)
	var rsnap6_0: Dictionary = rsv6.snapshot()
	var r6_old0: int = rsv6._core._ledger.size(); var r6_v60: int = rsv6._v6._ledger.size()
	for r6spec in [["w3_06_livestock", "pasture_herding", 3], ["w3_07_waterworks", "water_corvee", 2], ["w3_07_waterworks", "water_construction", 5]]:
		var r6r: Dictionary = rsv6.economy_request({"kind": "labor_allocate", "region_id": "qin_qixi", "demands": [{"demander": str(r6spec[0]), "use": str(r6spec[1]), "priority": int(r6spec[2]), "days_needed": 10}]})
		ck("v6 公开 labor_allocate 拒保留 demander %s/%s → V6_RESERVED_DEMANDER_FORBIDDEN 且 facts 为空/整快照与双账/RNG/哈希逐字不变" % [str(r6spec[0]), str(r6spec[1])], exact_err(r6r, "V6_RESERVED_DEMANDER_FORBIDDEN") and (r6r.get("facts", null) is Array) and (r6r.get("facts", []) as Array).is_empty() and canon(rsv6) == gr6_0 and rsv6._core._ledger.size() == r6_old0 and rsv6._v6._ledger.size() == r6_v60 and EconomyLoader.canonical_text(rsv6._rules.snapshot()) == EconomyLoader.canonical_text(rsnap6_0["rules"]) and str(rsv6._v6_tables_hash) == str(rsnap6_0["w3_extra"]["v6"]["tables_hash"]), str(r6r.get("error", "")))
	var r6_mix: Dictionary = rsv6.economy_request({"kind": "labor_allocate", "region_id": "qin_qixi", "demands": [{"demander": "independent_review", "use": "farm_core", "priority": 1, "days_needed": 1, "plot_id": "qin_qixi_p01"}, {"demander": "w3_06_livestock", "use": "pasture_herding", "priority": 3, "days_needed": 5}]})
	ck("v6 公开混合 demands 含后项保留 demander 也整笔拒绝且零副作用", exact_err(r6_mix, "V6_RESERVED_DEMANDER_FORBIDDEN") and canon(rsv6) == gr6_0)
	if not ok("保留 demander 被拒后，v6 会话继续 run_days(29) 正常到月结并生成岁牧 labor_allocation", rsv6.run_days(29)): _finish(); return
	ck("保留 demander 被拒后月结正常：v6 产 livestock_month/diet_month 且旧 labor_allocation 使用 w3_06_livestock", vfacts(rsv6, "livestock_month").size() == 2 and vfacts(rsv6, "diet_month").size() == 2 and ofacts(rsv6, "labor_allocation").size() == 2 and str(ofacts(rsv6, "labor_allocation")[0].get("demander", "")) == "w3_06_livestock")

	_finish()

func _finish() -> void:
	print("W3-06 RESULT passed=%d failed=%d total=%d" % [passed, failed, passed + failed])
	quit(1 if failed > 0 else 0)
