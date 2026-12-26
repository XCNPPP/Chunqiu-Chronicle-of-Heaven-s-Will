extends SceneTree
## W3-02《土地与作物》自动测试：数据契约、六作物历法、播种/收获/休耕、地力、快照与回滚。
## 无头运行：Godot…console.exe --headless --path N1_灰盒 --script res://tests/run_w3_02_tests.gd
## 测试只在内存中改表副本，不写存档、不改 W1/W2 封存文件。

const EconomyLoader = preload("res://godot/scripts/economy/economy_loader.gd")
const EconomyCore = preload("res://godot/scripts/economy/economy_core.gd")
const EconomySession = preload("res://godot/scripts/economy/economy_session.gd")
const Agronomy = preload("res://godot/scripts/economy/economy_agronomy.gd")
const DataCatalog = preload("res://godot/scripts/core/data_catalog.gd")
const V1_EXPECTED_HASH := "30116b82c0a31bcbc6f6d15a869dd4c93d95987ff653464625140614e55dd159"
const NATION_REGIONS := {
	"QIN": ["qin_qixi", "qin_weibei"],
	"JIN": ["jin_fenghui", "jin_jinbeiyuan"],
	"QI": ["qi_linzi", "qi_haibin"],
	"CHU": ["chu_jianghan", "chu_yunmeng"],
}

var _passed: int = 0
var _failed: int = 0
var _tables: Dictionary = {}
var _v1_tables: Dictionary = {}
var _reg_doc: Dictionary = {}
var _clock: Dictionary = {}
var _v2_hash: String = ""


func _initialize() -> void:
	call_deferred("_run")


func _check(name: String, ok: bool, detail: String = "") -> void:
	if ok:
		_passed += 1
		print("  PASS  %s" % name)
	else:
		_failed += 1
		print("  FAIL  %s%s" % [name, (" — " + detail) if detail != "" else ""])


func _canon(v: Variant) -> String:
	return EconomyLoader.canonical_text(v)


func _detail(r: Dictionary) -> String:
	return "ok=%s code=%s error=%s message=%s" % [str(r.get("ok", "")), str(r.get("code", "")), str(r.get("error", "")), str(r.get("message", ""))]


func _check_ok(name: String, r: Dictionary) -> void:
	_check(name, bool(r.get("ok", false)), _detail(r))


func _check_err(name: String, r: Dictionary, code: String) -> void:
	_check(name, not bool(r.get("ok", false)) and str(r.get("code", "")) == code, _detail(r))


func _new(nid: String = "QIN", tables: Variant = null, seed_value: int = 42, clock_cfg: Variant = null, initial_args: Dictionary = {}) -> Dictionary:
	var t: Dictionary = _tables if tables == null else tables
	var c: Dictionary = _clock if clock_cfg == null else clock_cfg
	return EconomySession.create_v2(seed_value, c, _reg_doc, nid, t, initial_args)


func _goto(s: RefCounted, year: int, month: int, day: int) -> Dictionary:
	var c: Dictionary = s.clock_snapshot()
	return _goto_abs(s, Agronomy.abs_day(year, month, day), "from %s" % str(c))


func _goto_abs(s: RefCounted, target_abs: int, label: String = "") -> Dictionary:
	var c: Dictionary = s.clock_snapshot()
	var cur: int = Agronomy.abs_day(int(c["year"]), int(c["month"]), int(c["day"]))
	if target_abs < cur:
		return {"ok": false, "error": "BACKWARDS target=%d cur=%d %s" % [target_abs, cur, label]}
	if target_abs == cur:
		return {"ok": true, "days_run": 0}
	return s.run_days(target_abs - cur)


func _goto_date(s: RefCounted, y: int, m: int, d: int, label: String = "") -> bool:
	var r: Dictionary = _goto(s, y, m, d)
	var ok: bool = bool(r.get("ok", false))
	if not ok:
		_check("推进时钟到 %d-%02d-%02d %s" % [y, m, d, label], false, _detail(r))
	return ok


func _goto_abs_date(s: RefCounted, target: int, label: String = "") -> bool:
	var dt: Dictionary = Agronomy.date_of_abs(target)
	var ok: bool = _goto_date(s, int(dt["year"]), int(dt["month"]), int(dt["day"]), label)
	return ok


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


func _plot(s: RefCounted, pid: String, today_abs: int = -1) -> Dictionary:
	var r: Dictionary = s.get_plot(pid, today_abs)
	return r.get("plot", {}) if bool(r.get("ok", false)) else {}


func _region(s: RefCounted, rid: String) -> Dictionary:
	return s.snapshot()["economy"]["state"]["regions"][rid]


func _seed(s: RefCounted, rid: String, crop: String) -> int:
	return int(_region(s, rid)["seed_store"][crop])


func _facts(s: RefCounted, kind: String) -> Array:
	var out: Array = []
	for f in s.snapshot()["economy"]["ledger"]:
		if str(f.get("kind", "")) == kind:
			out.append(f)
	return out


func _last_fact(s: RefCounted, kind: String) -> Dictionary:
	var arr: Array = _facts(s, kind)
	return arr[arr.size() - 1] if arr.size() > 0 else {}


func _init_region(tables: Dictionary, rid: String) -> Dictionary:
	for e in tables["initial_lands"]["regions"]:
		if str(e["region_id"]) == rid:
			return e
	return {}


func _with_seed(src: Dictionary, rid: String, crop: String, amount: int) -> Dictionary:
	var t: Dictionary = src.duplicate(true)
	_init_region(t, rid)["seed_store"][crop] = amount
	return t


func _set_initial_plot(src: Dictionary, pid: String, overrides: Dictionary) -> Dictionary:
	var t: Dictionary = src.duplicate(true)
	for e in t["initial_lands"]["regions"]:
		for p in e["plots"]:
			if str(p["id"]) == pid:
				for k in overrides.keys():
					p[k] = overrides[k]
	return t


func _expect_reject(name: String, before: String, s: RefCounted, r: Dictionary, code: String) -> void:
	_check_err(name, r, code)
	_check(name + "（无状态变化）", _canon(s.snapshot()) == before)


func _reject_snapshot(name: String, snap: Dictionary) -> void:
	var r: Dictionary = EconomySession.from_snapshot(snap, _reg_doc, _tables)
	_check("快照篡改拒绝：" + name, not bool(r.get("ok", false)), _detail(r))


# ============================================================ run
func _run() -> void:
	print("== W3-02 tests ==")
	var cfg_res: Dictionary = DataCatalog.load_clock_config()
	var reg_res: Dictionary = DataCatalog.load_state_registry()
	_check("DataCatalog 读取时钟/registry", bool(cfg_res.get("ok", false)) and bool(reg_res.get("ok", false)))
	_reg_doc = reg_res["data"]
	_clock = cfg_res["data"]
	var lr: Dictionary = EconomyLoader.load_tables_v2()
	_check("W3-02 五表加载通过", bool(lr.get("ok", false)), str(lr.get("error", "")))
	if not bool(lr.get("ok", false)):
		_finish()
		return
	_tables = lr["tables"]
	_v2_hash = str(lr["table_hash"])
	var base_after_load: String = _canon(_tables)
	_test_loader()
	_test_agronomy()
	_test_calendar_matrix_and_doublecrop()
	_test_initial_and_queries()
	_test_sow_basic()
	_test_seed_rules()
	_test_rotation_and_fertility()
	_test_harvest_specials()
	_test_fallow_and_settlement()
	_test_snapshot_and_clone()
	_test_review_regressions()
	_test_ownership_and_determinism()
	_check("全部测试期间数据表未被改写", _canon(_tables) == base_after_load)
	_finish()


func _finish() -> void:
	print("W3-02 TESTS passed=%d failed=%d" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)


func _test_loader() -> void:
	var v1r: Dictionary = EconomyLoader.load_tables()
	_check("v1 旧表加载仍可用", bool(v1r.get("ok", false)))
	if bool(v1r.get("ok", false)):
		_v1_tables = v1r["tables"]
		_check("v1 只哈希两表（旧哈希不变）", EconomyLoader.hash_tables(_v1_tables) == V1_EXPECTED_HASH)
		_check("v1 校验通过", bool(EconomyLoader.validate_tables(_v1_tables).get("ok", false)))
		_check("v2 校验通过", bool(EconomyLoader.validate_tables_v2(_tables).get("ok", false)))
		_check("v2 哈希五表并区别于 v1", _v2_hash != V1_EXPECTED_HASH and _v2_hash == EconomyLoader.hash_tables_v2(_tables) and _v2_hash.length() == 64)
		_check("v2 顶层五键", _tables.keys().size() == 5 and _tables.has("crops") and _tables.has("soil_params") and _tables.has("initial_lands"))
		var bad1: Dictionary = _tables.duplicate(true)
		bad1.erase("soil_params")
		_check("缺表被拒", not bool(EconomyLoader.validate_tables_v2(bad1).get("ok", false)))
		var bad2: Dictionary = _tables.duplicate(true)
		bad2["population_params"].erase("birth_male_bp")
		_check("旧两表缺关键参数后旧校验失败", not bool(EconomyLoader.validate_tables_v2(bad2).get("ok", false)))
		var bad3: Dictionary = _tables.duplicate(true)
		bad3["crops"]["crops"].pop_back()
		_check("少一种作物被拒", not bool(EconomyLoader.validate_tables_v2(bad3).get("ok", false)))
		var bad4: Dictionary = _tables.duplicate(true)
		bad4["initial_lands"]["regions"][0]["seed_store"]["millet"] = 1
		_check("初始种子偏离期望被拒", not bool(EconomyLoader.validate_tables_v2(bad4).get("ok", false)))
		var bad5: Dictionary = _tables.duplicate(true)
		bad5["initial_lands"]["regions"][0]["plots"][0]["fertility"] = 101
		_check("初始地力越界被拒", not bool(EconomyLoader.validate_tables_v2(bad5).get("ok", false)))
		var bad6: Dictionary = _tables.duplicate(true)
		bad6["crops"]["crops"][0]["grow_days"] = 0
		_check("作物生育期非法被拒", not bool(EconomyLoader.validate_tables_v2(bad6).get("ok", false)))
		var bad7: Dictionary = _tables.duplicate(true)
		bad7["crops"]["crops"][0]["plant_start_md"] = 331
		_check("播期非法被拒", not bool(EconomyLoader.validate_tables_v2(bad7).get("ok", false)))
		_check("v2 加载不改文件：两次加载哈希一致", str(EconomyLoader.load_tables_v2().get("table_hash", "")) == _v2_hash)


func _test_agronomy() -> void:
	_check("历法：-770-01-01 绝对日为 -277200", Agronomy.abs_day(-770, 1, 1) == -277200)
	_check("历法：-770-12-30 绝对日 -276841", Agronomy.abs_day(-770, 12, 30) == -276841)
	var d1: Dictionary = Agronomy.date_of_abs(-277200)
	_check("历法：反算 -770-01-01", int(d1["year"]) == -770 and int(d1["month"]) == 1 and int(d1["day"]) == 1)
	var d2: Dictionary = Agronomy.date_of_abs(-276841)
	_check("历法：跨年反算 -770-12-30", int(d2["year"]) == -770 and int(d2["month"]) == 12 and int(d2["day"]) == 30)
	var d3: Dictionary = Agronomy.date_of_abs(-277071)
	_check("历法：-770-05-10", int(d3["year"]) == -770 and int(d3["month"]) == 5 and int(d3["day"]) == 10)
	_check("定点：floor_div 对负数向下", Agronomy.floor_div(-1, 10) == -1 and Agronomy.floor_div(-10, 10) == -1 and Agronomy.floor_div(19, 10) == 1)
	_check("定点：ceil_div 对正数向上", Agronomy.ceil_div(1, 10) == 1 and Agronomy.ceil_div(20, 10) == 2 and Agronomy.ceil_div(0, 10) == 0)
	_check("定点：mul_bp 向下取整", Agronomy.mul_bp(1800, 9800) == 1764 and Agronomy.mul_bp(1764, 8880) == 1566)
	_check("纯工具：非负值无精度损失", Agronomy.mul_bp(10000, 10000) == 10000 and Agronomy.mul_bp(0, 10000) == 0)
	var crops: Array = _tables["crops"]["crops"]
	var all_present: bool = true
	var got: Array = []
	for c in crops:
		got.append(str(c["id"]))
		if int(c["grow_days"]) <= 0 or int(c["harvest_start_md"]) < 101 or int(c["plant_end_md"]) > 1230:
			all_present = false
	_check("六作物表可读且每作物生育期/窗口合法", crops.size() == 6 and all_present, str(got))
	var millet: Dictionary = Agronomy.crop_by_id(_tables, "millet")
	var rice: Dictionary = Agronomy.crop_by_id(_tables, "rice")
	var wheat: Dictionary = Agronomy.crop_by_id(_tables, "wheat")
	_check("粟播期 201..330", Agronomy.is_planting_date_allowed(millet, 2, 1) and Agronomy.is_planting_date_allowed(millet, 3, 30) and not Agronomy.is_planting_date_allowed(millet, 1, 30) and not Agronomy.is_planting_date_allowed(millet, 4, 1))
	_check("水稻播期 301..430", Agronomy.is_planting_date_allowed(rice, 3, 1) and Agronomy.is_planting_date_allowed(rice, 4, 30) and not Agronomy.is_planting_date_allowed(rice, 2, 30) and not Agronomy.is_planting_date_allowed(rice, 5, 1))
	_check("冬麦播期 901..1030", Agronomy.is_planting_date_allowed(wheat, 9, 1) and Agronomy.is_planting_date_allowed(wheat, 10, 30) and not Agronomy.is_planting_date_allowed(wheat, 8, 30) and not Agronomy.is_planting_date_allowed(wheat, 11, 1))
	var hw: Dictionary = Agronomy.harvest_window_abs(wheat, Agronomy.abs_day(-769, 5, 10))
	_check("冬麦跨年收获窗在成熟年 5/1..7/30", int(hw["start"]) == Agronomy.abs_day(-769, 5, 1) and int(hw["end"]) == Agronomy.abs_day(-769, 7, 30) and Agronomy.is_timely(wheat, Agronomy.abs_day(-769, 5, 10), Agronomy.abs_day(-769, 5, 10)) and not Agronomy.is_timely(wheat, Agronomy.abs_day(-769, 5, 10), Agronomy.abs_day(-769, 8, 1)))
	var sown_abs: int = Agronomy.abs_day(-770, 2, 1)
	_check("粟生长阶段：0 天为出苗", Agronomy.growth_stage(millet, sown_abs, sown_abs + 150, sown_abs) == "emergence")
	_check("粟生长阶段：15 天为营养生长", Agronomy.growth_stage(millet, sown_abs, sown_abs + 150, sown_abs + 15) == "vegetative")
	_check("粟生长阶段：75 天为生殖生长", Agronomy.growth_stage(millet, sown_abs, sown_abs + 150, sown_abs + 75) == "reproductive")
	_check("粟生长阶段：115 天为灌浆", Agronomy.growth_stage(millet, sown_abs, sown_abs + 150, sown_abs + 115) == "filling")
	_check("粟生长阶段：150 天成熟；前一天仍灌浆", Agronomy.growth_stage(millet, sown_abs, sown_abs + 150, sown_abs + 150) == "mature" and Agronomy.growth_stage(millet, sown_abs, sown_abs + 150, sown_abs + 149) == "filling")
	_check("成熟判断 is_mature", Agronomy.is_mature(100, 100) and not Agronomy.is_mature(100, 99))
	_check("连作 streak：异作/断档归 1，同作递增", Agronomy.next_streak("", 0, "millet") == 1 and Agronomy.next_streak("soybean", 2, "millet") == 1 and Agronomy.next_streak("millet", 0, "millet") == 1 and Agronomy.next_streak("millet", 1, "millet") == 2 and Agronomy.next_streak("millet", 3, "millet") == 4)
	var out: Dictionary = Agronomy.output_breakdown(millet, 9800, 8880, 160)
	_check("产量三因子整数向下：粟/岐西/地力84/160亩", int(out["base_output_per_mu"]) == 1800 and int(out["suitability_bp"]) == 9800 and int(out["fertility_factor_bp"]) == 8880 and int(out["potential_output_per_mu"]) == 1566 and int(out["output_units"]) == 1566 * 160, str(out))
	_check("草料副产物另算但同样向下", int(out["fodder_units"]) == Agronomy.mul_bp(Agronomy.mul_bp(1500, 9800), 8880) * 160)
	var hemp: Dictionary = Agronomy.crop_by_id(_tables, "hemp")
	var fiber_out: Dictionary = Agronomy.output_breakdown(hemp, 6000, 8880, 160)
	_check("纤维作物产量走 base_fiber_units 而不是谷物", int(fiber_out["base_output_per_mu"]) == 900 and int(fiber_out["output_units"]) == Agronomy.mul_bp(Agronomy.mul_bp(900, 6000), 8880) * 160)
	var fb_full: Dictionary = Agronomy.fertility_breakdown(80, 160, 160, millet, "", 0)
	_check("地力结算：首年粟 80→75（无连作）", int(fb_full["soil_cost_points"]) == 5 and int(fb_full["cont_penalty_points"]) == 0 and int(fb_full["legume_gain_points"]) == 0 and int(fb_full["after"]) == 75, str(fb_full))
	var fb_cont2: Dictionary = Agronomy.fertility_breakdown(75, 160, 160, millet, "millet", 1)
	_check("地力结算：连作第二年粟 75→68", int(fb_cont2["soil_cost_points"]) == 5 and int(fb_cont2["cont_penalty_points"]) == 2 and int(fb_cont2["after"]) == 68, str(fb_cont2))
	var fb_cont3: Dictionary = Agronomy.fertility_breakdown(68, 160, 160, millet, "millet", 2)
	_check("地力结算：连作第三年粟 68→59", int(fb_cont3["soil_cost_points"]) == 5 and int(fb_cont3["cont_penalty_points"]) == 4 and int(fb_cont3["after"]) == 59, str(fb_cont3))
	var fb_cont_cap: Dictionary = Agronomy.fertility_breakdown(80, 160, 160, millet, "millet", 1000)
	_check("连作惩罚受 cont_cap_points=6 封顶", int(fb_cont_cap["cont_penalty_points"]) == 6 and int(fb_cont_cap["after"]) == 69, str(fb_cont_cap))
	var fb_soy: Dictionary = Agronomy.fertility_breakdown(75, 160, 160, Agronomy.crop_by_id(_tables, "soybean"), "millet", 1)
	_check("地力结算：菽养地 +4、耗地 1，净 +3", int(fb_soy["soil_cost_points"]) == 1 and int(fb_soy["cont_penalty_points"]) == 0 and int(fb_soy["legume_gain_points"]) == 4 and int(fb_soy["after"]) == 78, str(fb_soy))
	var fb_partial: Dictionary = Agronomy.fertility_breakdown(80, 160, 80, millet, "millet", 2)
	_check("部分播种按亩比例取整：耗地 ceil=3、连作 ceil=2", int(fb_partial["soil_cost_points"]) == 3 and int(fb_partial["cont_penalty_points"]) == 2 and int(fb_partial["after"]) == 75, str(fb_partial))
	var fb_clamp_low: Dictionary = Agronomy.fertility_breakdown(2, 160, 160, millet, "", 0)
	_check("地力不低于 0 并记录夹取", int(fb_clamp_low["raw_after"]) == -3 and int(fb_clamp_low["after"]) == 0 and int(fb_clamp_low["clamp_adjustment_points"]) == 3, str(fb_clamp_low))
	var fb_clamp_high: Dictionary = Agronomy.fertility_breakdown(98, 160, 160, Agronomy.crop_by_id(_tables, "soybean"), "", 0)
	_check("地力不高于 100 并记录夹取", int(fb_clamp_high["raw_after"]) == 101 and int(fb_clamp_high["after"]) == 100 and int(fb_clamp_high["clamp_adjustment_points"]) == -1, str(fb_clamp_high))
	var bands: Array = _tables["soil_params"]["fallow_recovery_bands"]
	_check("休耕恢复带宽边界：0/29→3、30/59→2、60/79→1、80/100→0", Agronomy.recovery_points(0, bands) == 3 and Agronomy.recovery_points(29, bands) == 3 and Agronomy.recovery_points(30, bands) == 2 and Agronomy.recovery_points(59, bands) == 2 and Agronomy.recovery_points(60, bands) == 1 and Agronomy.recovery_points(79, bands) == 1 and Agronomy.recovery_points(80, bands) == 0 and Agronomy.recovery_points(100, bands) == 0)
	_check("休耕带宽无覆盖返回 -1", Agronomy.recovery_points(-1, bands) == -1 and Agronomy.recovery_points(101, bands) == -1)
	var sf: Array = _tables["soil_params"]["fertility_factor_bp_by_fertility"]
	_check("地力因子表 101 项且 3000+70f 夹到 10000", sf.size() == 101 and int(sf[0]) == 3000 and int(sf[84]) == 8880 and int(sf[99]) == 9930 and int(sf[100]) == 10000)
	var exp_seed: Dictionary = Agronomy.initial_seed_expected("CHU", "chu_jianghan", _tables["crops"])
	_check("CHU 水稻初态留种 16000，其余 12000", int(exp_seed["rice"]) == 16000 and int(exp_seed["millet"]) == 12000 and int(exp_seed["hemp"]) == 12000 and exp_seed.keys().size() == 6)
	var exp_seed_qin: Dictionary = Agronomy.initial_seed_expected("QIN", "qin_qixi", _tables["crops"])
	_check("QIN 非水稻国：水稻留种 0，其余五种各 12000", int(exp_seed_qin["rice"]) == 0 and int(exp_seed_qin["millet"]) == 12000 and int(exp_seed_qin["hemp"]) == 12000 and exp_seed_qin.keys().size() == 6)


func _test_calendar_matrix_and_doublecrop() -> void:
	# TR-04：六作物播期首末/前后一日、五阶段边界、成熟日前后、收获窗端点，逐作物穷举。
	var stage_names: Array = ["emergence", "vegetative", "reproductive", "filling", "mature"]
	var integration: Array = [
		{"id": "millet", "nation": "QIN", "region": "qin_qixi", "plot": "qin_qixi_p01"},
		{"id": "broomcorn", "nation": "QIN", "region": "qin_qixi", "plot": "qin_qixi_p01"},
		{"id": "soybean", "nation": "QIN", "region": "qin_qixi", "plot": "qin_qixi_p01"},
		{"id": "wheat", "nation": "QIN", "region": "qin_qixi", "plot": "qin_qixi_p01"},
		{"id": "hemp", "nation": "QIN", "region": "qin_qixi", "plot": "qin_qixi_p01"},
		{"id": "rice", "nation": "CHU", "region": "chu_jianghan", "plot": "chu_jianghan_p01"},
	]
	# 黄金参数：不得“拿被测表的值去测被测函数”导致表本身写错也全绿。
	var golden: Dictionary = {
		"millet": [201, 330, 150, [15, 75, 115], 701, 910],
		"broomcorn": [201, 330, 120, [15, 60, 95], 601, 830],
		"soybean": [401, 530, 120, [15, 60, 95], 801, 1030],
		"wheat": [901, 1030, 240, [20, 120, 180], 501, 730],
		"rice": [301, 430, 150, [15, 75, 115], 801, 1030],
		"hemp": [301, 430, 100, [10, 45, 75], 610, 910],
	}
	for c in _tables["crops"]["crops"]:
		var cid: String = str(c["id"])
		var gd: Array = golden[cid]
		_check("TR-04 %s 日历黄金参数（播期/生育期/阶段阈值/收获窗）与确认表一致" % cid,
			int(c["plant_start_md"]) == int(gd[0]) and int(c["plant_end_md"]) == int(gd[1])
			and int(c["grow_days"]) == int(gd[2]) and c["stage_end_days"] == gd[3]
			and int(c["harvest_start_md"]) == int(gd[4]) and int(c["harvest_end_md"]) == int(gd[5]),
			"got=%s golden=%s" % [str([c["plant_start_md"], c["plant_end_md"], c["grow_days"], c["stage_end_days"], c["harvest_start_md"], c["harvest_end_md"]]), str(gd)])
		var ps: int = int(c["plant_start_md"])
		var pe: int = int(c["plant_end_md"])
		var start_abs: int = Agronomy.abs_day(-770, ps / 100, ps % 100)
		var end_abs: int = Agronomy.abs_day(-770, pe / 100, pe % 100)
		var prev_d: Dictionary = Agronomy.date_of_abs(start_abs - 1)
		var next_d: Dictionary = Agronomy.date_of_abs(end_abs + 1)
		_check("TR-04 %s 播期首末日允许、首前/末后一日拒绝" % cid,
			Agronomy.is_planting_date_allowed(c, int(Agronomy.date_of_abs(start_abs)["month"]), int(Agronomy.date_of_abs(start_abs)["day"]))
			and Agronomy.is_planting_date_allowed(c, int(Agronomy.date_of_abs(end_abs)["month"]), int(Agronomy.date_of_abs(end_abs)["day"]))
			and not Agronomy.is_planting_date_allowed(c, int(prev_d["month"]), int(prev_d["day"]))
			and not Agronomy.is_planting_date_allowed(c, int(next_d["month"]), int(next_d["day"])),
			"plant=%d..%d prev=%s next=%s" % [ps, pe, str(prev_d), str(next_d)])
		var grow: int = int(c["grow_days"])
		var st: Array = c["stage_end_days"]
		var s0: int = int(st[0])
		var s1: int = int(st[1])
		var s2: int = int(st[2])
		var stage_ok: bool = (
			Agronomy.growth_stage(c, start_abs, start_abs + grow, start_abs + 0) == "emergence"
			and Agronomy.growth_stage(c, start_abs, start_abs + grow, start_abs + s0 - 1) == "emergence"
			and Agronomy.growth_stage(c, start_abs, start_abs + grow, start_abs + s0) == "vegetative"
			and Agronomy.growth_stage(c, start_abs, start_abs + grow, start_abs + s1 - 1) == "vegetative"
			and Agronomy.growth_stage(c, start_abs, start_abs + grow, start_abs + s1) == "reproductive"
			and Agronomy.growth_stage(c, start_abs, start_abs + grow, start_abs + s2 - 1) == "reproductive"
			and Agronomy.growth_stage(c, start_abs, start_abs + grow, start_abs + s2) == "filling"
			and Agronomy.growth_stage(c, start_abs, start_abs + grow, start_abs + grow - 1) == "filling"
			and Agronomy.growth_stage(c, start_abs, start_abs + grow, start_abs + grow) == "mature"
			and Agronomy.growth_stage(c, start_abs, start_abs + grow, start_abs + grow + 1) == "mature"
		)
		# 防止数组/命名误用：保证五阶段和表阶段边界确为递增的合法值。
		var stage_names_ok: bool = s0 > 0 and s0 < s1 and s1 < s2 and s2 < grow
		_check("TR-04 %s 五阶段逐边界（0/%d/%d/%d/%d-1/%d/%d+1）" % [cid, s0, s1, s2, grow, grow, grow], stage_ok and stage_names_ok, "stages=%s grow=%d names=%s" % [str(st), grow, str(stage_names)])
		_check("TR-04 %s 成熟前后：expected-1 false / expected true / expected+1 true" % cid,
			not Agronomy.is_mature(start_abs + grow, start_abs + grow - 1)
			and Agronomy.is_mature(start_abs + grow, start_abs + grow)
			and Agronomy.is_mature(start_abs + grow, start_abs + grow + 1))
		var exp_abs: int = start_abs + grow
		var ew: Dictionary = Agronomy.date_of_abs(exp_abs)
		var hw: Dictionary = Agronomy.harvest_window_abs(c, exp_abs)
		var hy: int = int(ew["year"])
		var hs: int = int(c["harvest_start_md"])
		var he: int = int(c["harvest_end_md"])
		var ws_abs: int = Agronomy.abs_day(hy, hs / 100, hs % 100)
		var we_abs: int = Agronomy.abs_day(hy, he / 100, he % 100)
		_check("TR-04 %s 收获窗=%d %d..%d：首末及时、前后一日不及时" % [cid, hy, hs, he],
			int(hw["start"]) == ws_abs and int(hw["end"]) == we_abs
			and Agronomy.is_timely(c, exp_abs, ws_abs) and Agronomy.is_timely(c, exp_abs, we_abs)
			and not Agronomy.is_timely(c, exp_abs, ws_abs - 1) and not Agronomy.is_timely(c, exp_abs, we_abs + 1))
	# 集成：每种作物各取播期第一天和最后一天，真实走 session 播种→成熟前一天→成熟日收获。
	for ic in integration:
		var cid2: String = str(ic["id"])
		var crop: Dictionary = Agronomy.crop_by_id(_tables, cid2)
		for phase in [["first", int(crop["plant_start_md"])], ["last", int(crop["plant_end_md"])]]:
			var tag: String = "TR-04 集成 %s 播期%s日 " % [cid2, str(phase[0])]
			var md: int = int(phase[1])
			var y: int = -770
			var m: int = md / 100
			var d: int = md % 100
			var s: RefCounted = _new(str(ic["nation"]))["session"]
			_check("%s推进到 %d-%02d-%02d" % [tag, y, m, d], _goto_date(s, y, m, d, tag))
			var rws: Dictionary = _sow(s, str(ic["region"]), str(ic["plot"]), cid2, -1, false)
			_check_ok("%s播种成功" % tag, rws)
			if not bool(rws.get("ok", false)):
				continue
			var exp2: int = Agronomy.abs_day(y, m, d) + int(crop["grow_days"])
			_check("%s推进到成熟前一天" % tag, _goto_abs_date(s, exp2 - 1, tag))
			var pprev: Dictionary = _plot(s, str(ic["plot"]), exp2 - 1)
			_check("%s成熟前一天：filling/未熟/剩1天" % tag, str(pprev["growth_stage"]) == "filling" and not bool(pprev["is_mature"]) and int(pprev["days_to_expected_harvest"]) == 1, str(pprev))
			var bprev: String = _canon(s.snapshot())
			_expect_reject("%s成熟前一天收获被拒 CROP_NOT_MATURE" % tag, bprev, s, _harvest(s, str(ic["region"]), str(ic["plot"])), "CROP_NOT_MATURE")
			_check("%s推进到成熟日" % tag, _goto_abs_date(s, exp2, tag))
			var pm: Dictionary = _plot(s, str(ic["plot"]))
			_check("%s成熟日：mature/true/0" % tag, str(pm["growth_stage"]) == "mature" and bool(pm["is_mature"]) and int(pm["days_to_expected_harvest"]) == 0, str(pm))
			var rh: Dictionary = _harvest(s, str(ic["region"]), str(ic["plot"]))
			_check_ok("%s成熟日收获成功" % tag, rh)
			var hf: Dictionary = rh.get("facts", [])[0] if (rh.get("facts", []) as Array).size() > 0 else {}
			_check("%s收获事实：expected=%d、timely=true、output>0" % [tag, exp2], int(hf.get("expected_harvest_abs_day", 0)) == exp2 and bool(hf.get("timely", false)) and int(hf.get("output_breakdown", {}).get("output_units", 0)) > 0, str(hf))
	# 集成负例：六作物播期前一天、后一天真实申请均被拒且原子回滚。
	for ic2 in integration:
		var cidy: String = str(ic2["id"])
		var cy: Dictionary = Agronomy.crop_by_id(_tables, cidy)
		var start_y: int = Agronomy.abs_day(-770, int(cy["plant_start_md"]) / 100, int(cy["plant_start_md"]) % 100)
		var end_y: int = Agronomy.abs_day(-770, int(cy["plant_end_md"]) / 100, int(cy["plant_end_md"]) % 100)
		for neg in [["前一日", start_y - 1], ["后一日", end_y + 1]]:
			var sn: RefCounted = _new(str(ic2["nation"]))["session"]
			var ntag: String = "TR-04 集成 %s 播期%s拒绝" % [cidy, str(neg[0])]
			_check("%s推进时钟" % ntag, _goto_abs_date(sn, int(neg[1]), ntag))
			var bn: String = _canon(sn.snapshot())
			_expect_reject("%s OUT_OF_PLANTING_WINDOW" % ntag, bn, sn, _sow(sn, str(ic2["region"]), str(ic2["plot"]), cidy), "OUT_OF_PLANTING_WINDOW")
	# 双熟对照：同地、同初始肥力/前作/连作，所有收获均成熟日整块收获；只比较谷物净产（不入种子账）。
	var comp_tables: Dictionary = _set_initial_plot(_tables, "qin_qixi_p01", {"fertility": 72, "last_crop_id": "wheat", "same_crop_streak": 1})
	var dbl: RefCounted = _new("QIN", comp_tables)["session"]
	_check("TR-04 双熟A：-770-09-01 播冬麦", _goto_date(dbl, -770, 9, 1, "双熟冬麦播"))
	var w_r: Dictionary = _sow(dbl, "qin_qixi", "qin_qixi_p01", "wheat", -1, false)
	_check_ok("TR-04 双熟A：冬麦播种成功", w_r)
	var w_exp: int = Agronomy.abs_day(-770, 9, 1) + 240
	_check("TR-04 双熟A：-769-05-01 收冬麦", _goto_abs_date(dbl, w_exp, "双熟冬麦收"))
	var w_h: Dictionary = _harvest(dbl, "qin_qixi", "qin_qixi_p01")
	_check_ok("TR-04 双熟A：冬麦成熟日收获成功", w_h)
	var w_fact: Dictionary = w_h.get("facts", [])[0] if (w_h.get("facts", []) as Array).size() > 0 else {}
	var w_grain: int = int(w_fact.get("output_breakdown", {}).get("output_units", 0))
	var mid_plot: Dictionary = _plot(dbl, "qin_qixi_p01")
	_check("TR-04 双熟A：冬麦收后地力 72→67（耗4+连作1）；茬口当日空闲", int(mid_plot["fertility"]) == 67 and str(mid_plot["status"]) == "idle", str(mid_plot))
	var s_r: Dictionary = _sow(dbl, "qin_qixi", "qin_qixi_p01", "soybean", -1, false)
	_check_ok("TR-04 双熟A：冬麦收后当日（-769-05-01）可接播菽", s_r)
	var s_exp: int = w_exp + 120
	_check("TR-04 双熟A：-769-09-01 收菽", _goto_abs_date(dbl, s_exp, "双熟菽收"))
	var s_h: Dictionary = _harvest(dbl, "qin_qixi", "qin_qixi_p01")
	_check_ok("TR-04 双熟A：菽成熟日收获成功", s_h)
	var s_fact: Dictionary = s_h.get("facts", [])[0] if (s_h.get("facts", []) as Array).size() > 0 else {}
	var s_grain: int = int(s_fact.get("output_breakdown", {}).get("output_units", 0))
	var double_total: int = w_grain + s_grain
	var after_soy: Dictionary = _plot(dbl, "qin_qixi_p01")
	_check("TR-04 双熟A：菽养地后地力67→70（-1+4），last=soybean/streak=1", int(after_soy["fertility"]) == 70 and str(after_soy["last_crop_id"]) == "soybean" and int(after_soy["same_crop_streak"]) == 1, str(after_soy))
	# 对照B：同初态地块单季粟（-769-02-01→-769-07-01）。
	var sm: RefCounted = _new("QIN", comp_tables)["session"]
	_check("TR-04 对照B：-769-02-01 播粟", _goto_date(sm, -769, 2, 1, "单粟播"))
	_check_ok("TR-04 对照B：单季粟播种成功", _sow(sm, "qin_qixi", "qin_qixi_p01", "millet", -1, false))
	_check("TR-04 对照B：-769-07-01 收粟", _goto_date(sm, -769, 7, 1, "单粟收"))
	var mh: Dictionary = _harvest(sm, "qin_qixi", "qin_qixi_p01")
	_check_ok("TR-04 对照B：单季粟收获成功", mh)
	var m_grain: int = int(mh.get("facts", [])[0].get("output_breakdown", {}).get("output_units", 0)) if (mh.get("facts", []) as Array).size() > 0 else 0
	# 对照C：同初态地块单季菽（-769-04-01→-769-08-01）。
	var ss: RefCounted = _new("QIN", comp_tables)["session"]
	_check("TR-04 对照C：-769-04-01 播菽", _goto_date(ss, -769, 4, 1, "单菽播"))
	_check_ok("TR-04 对照C：单季菽播种成功", _sow(ss, "qin_qixi", "qin_qixi_p01", "soybean", -1, false))
	_check("TR-04 对照C：-769-08-01 收菽", _goto_date(ss, -769, 8, 1, "单菽收"))
	var sh2: Dictionary = _harvest(ss, "qin_qixi", "qin_qixi_p01")
	_check_ok("TR-04 对照C：单季菽收获成功", sh2)
	var soy_single: int = int(sh2.get("facts", [])[0].get("output_breakdown", {}).get("output_units", 0)) if (sh2.get("facts", []) as Array).size() > 0 else 0
	_check("TR-04 双熟：冬麦→菽 两季谷物净产 > 单季粟与单季菽", double_total > m_grain and double_total > soy_single and double_total == w_grain + s_grain, "double=%d(w=%d+s=%d) millet=%d soybean=%d" % [double_total, w_grain, s_grain, m_grain, soy_single])
	print("DOUBLECROP grain_wheat=%d grain_soy_after_wheat=%d double_total=%d single_millet=%d single_soy=%d" % [w_grain, s_grain, double_total, m_grain, soy_single])


func _test_initial_and_queries() -> void:
	var qin: RefCounted = _new("QIN")["session"]
	var snap: Dictionary = qin.snapshot()
	_check("v2 快照外层版本=2、经济版本=2", int(snap["w3_schema_version"]) == 2 and int(snap["economy"]["w3_economy_schema_version"]) == 2)
	var st: Dictionary = snap["economy"]["state"]
	_check("单国只持有两个地区状态", st["regions"].keys().size() == 2 and st["regions"].has("qin_qixi") and st["regions"].has("qin_weibei") and str(st["active_nation_id"]) == "QIN")
	var p01: Dictionary = _plot(qin, "qin_qixi_p01")
	_check("初态读取：岐西 p01 空闲旱地 160 亩，地力 84，前作菽、连作 0", str(p01["status"]) == "idle" and str(p01["kind"]) == "dryland" and int(p01["area_mu"]) == 160 and int(p01["fertility"]) == 84 and str(p01["last_crop_id"]) == "soybean" and int(p01["same_crop_streak"]) == 0 and bool(p01["cultivable"]) and str(p01["crop_id"]) == "")
	_check("初态读取：空闲地派生字段为空/未成熟", str(p01["growth_stage"]) == "" and not bool(p01["is_mature"]) and int(p01["days_to_expected_harvest"]) == 0 and int(p01["timely_deadline_abs"]) == -1)
	var p02: Dictionary = _plot(qin, "qin_qixi_p02")
	_check("初态读取：岐西 p02 在生冬麦 140 亩，sown -277311，expected -277071", str(p02["status"]) == "growing" and str(p02["crop_id"]) == "wheat" and int(p02["sown_area_mu"]) == 140 and int(p02["sown_abs_day"]) == -277311 and int(p02["expected_harvest_abs_day"]) == -277071 and int(p02["same_crop_streak"]) == 1)
	_check("初态在生冬麦：1/1 已出苗111日、距成熟 129 天，营养生长期", bool(_plot(qin, "qin_qixi_p02", Agronomy.abs_day(-770, 1, 1))["is_mature"]) == false and int(p02["days_to_expected_harvest"]) == 129 and str(p02["growth_stage"]) == "vegetative", str(p02))
	var p02_mature: Dictionary = _plot(qin, "qin_qixi_p02", Agronomy.abs_day(-770, 5, 10))
	_check("初态在生冬麦：5/10 成熟且恰在收获窗内", str(p02_mature["growth_stage"]) == "mature" and bool(p02_mature["is_mature"]) and int(p02_mature["days_to_expected_harvest"]) == 0 and int(p02_mature["timely_deadline_abs"]) == Agronomy.abs_day(-770, 7, 30))
	var p03: Dictionary = _plot(qin, "qin_qixi_p03")
	_check("初态读取：岐西 p03 山坡非耕地 150 亩", str(p03["kind"]) == "hillside" and not bool(p03["cultivable"]) and int(p03["area_mu"]) == 150 and str(p03["status"]) == "idle" and int(p03["fertility"]) == 0)
	var wb01: Dictionary = _plot(qin, "qin_weibei_p01")
	var wb02: Dictionary = _plot(qin, "qin_weibei_p02")
	_check("初态读取：渭北 p01 空闲地力80、粟连作2", str(wb01["status"]) == "idle" and int(wb01["fertility"]) == 80 and str(wb01["last_crop_id"]) == "millet" and int(wb01["same_crop_streak"]) == 2)
	_check("初态读取：渭北 p02 休耕中，since -277200，粟连作0、地力52", str(wb02["status"]) == "fallow" and int(wb02["fallow_since_abs_day"]) == -277200 and str(wb02["last_crop_id"]) == "millet" and int(wb02["same_crop_streak"]) == 0 and int(wb02["fertility"]) == 52)
	var qx: Dictionary = _region(qin, "qin_qixi")
	_check("初态种子库六键齐全：QIN 水稻0，其余五种12000", qx["seed_store"].keys().size() == 6 and int(qx["seed_store"]["rice"]) == 0 and int(qx["seed_store"]["millet"]) == 12000 and int(qx["seed_store"]["hemp"]) == 12000 and int(qx["seed_store"]["wheat"]) == 12000)
	_check("初态副产品仅 fiber_units=0", qx["byproducts"].keys().size() == 1 and int(qx["byproducts"]["fiber_units"]) == 0)
	var lp: Dictionary = qin.list_region_plots("qin_qixi")
	_check("list_region_plots 返回本地区 3 块", bool(lp.get("ok", false)) and (lp["plots"] as Array).size() == 3 and str(lp["plots"][0]["id"]) == "qin_qixi_p01" and str(lp["plots"][1]["id"]) == "qin_qixi_p02" and str(lp["plots"][2]["id"]) == "qin_qixi_p03")
	_check("岐西：2 可耕 + 1 非耕，共 6 块/国", (lp["plots"] as Array).filter(func(p: Dictionary) -> bool: return bool(p["cultivable"])).size() == 2 and qin.list_region_plots("qin_weibei")["plots"].size() == 3)
	var ccr: Dictionary = qin.get_crop_calendar("rice", "qin_qixi")
	_check("get_crop_calendar 返回日历与适宜度（岐西水稻适宜0）", bool(ccr.get("ok", false)) and int(ccr["suitability_bp"]) == 0 and int(ccr["calendar"]["grow_days"]) == 150 and int(ccr["calendar"]["plant_start_md"]) == 301)
	_check_err("get_crop_calendar 未知作物", qin.get_crop_calendar("unknown", "qin_qixi"), "UNKNOWN_CROP")
	_check_err("get_crop_calendar 外国地区拒查", qin.get_crop_calendar("millet", "jin_fenghui"), "CROSS_NATION_FORBIDDEN")
	var sb: Dictionary = qin.get_region_seed_balance("qin_qixi")
	_check("get_region_seed_balance 返回六键", bool(sb.get("ok", false)) and sb["seed_store"].keys().size() == 6 and int(sb["seed_store"]["wheat"]) == 12000)
	var bp: Dictionary = qin.get_region_byproducts("qin_qixi")
	_check("get_region_byproducts 返回纤维 0", bool(bp.get("ok", false)) and int(bp["byproducts"]["fiber_units"]) == 0)
	_check_err("外国 plot 查询 CROSS_NATION_FORBIDDEN", qin.get_plot("jin_fenghui_p01"), "CROSS_NATION_FORBIDDEN")
	_check_err("外国地区列表查询 CROSS_NATION_FORBIDDEN", qin.list_region_plots("jin_fenghui"), "CROSS_NATION_FORBIDDEN")
	_check_err("未知 plot 查询 UNKNOWN_PLOT", qin.get_plot("no_such_plot"), "UNKNOWN_PLOT")
	_check_err("空 plot_id 查询 UNKNOWN_PLOT", qin.get_plot(""), "UNKNOWN_PLOT")
	var c_chu: RefCounted = _new("CHU")["session"]
	var cb: Dictionary = c_chu.get_region_seed_balance("chu_jianghan")
	var cp: Dictionary = _plot(c_chu, "chu_yunmeng_p02")
	_check("CHU 初态水稻留种16000（get_region_seed_balance）", bool(cb.get("ok", false)) and int(cb["seed_store"]["rice"]) == 16000 and int(cb["seed_store"]["millet"]) == 12000 and str(cp["status"]) == "growing" and str(cp["crop_id"]) == "wheat" and int(cp["expected_harvest_abs_day"]) == -277036 and int(cp["same_crop_streak"]) == 0)
	var all_ok: bool = true
	for nid in ["QIN", "JIN", "QI", "CHU"]:
		var ns_res: Dictionary = _new(nid)
		if not bool(ns_res.get("ok", false)):
			all_ok = false
			continue
		var ns: RefCounted = ns_res["session"]
		var nst: Dictionary = ns.snapshot()["economy"]["state"]
		if nst["regions"].keys().size() != 2:
			all_ok = false
		for rid in NATION_REGIONS[nid]:
			var lr: Dictionary = ns.list_region_plots(str(rid))
			if not bool(lr.get("ok", false)) or (lr.get("plots", []) as Array).size() != 3:
				all_ok = false
			var growing: int = 0
			for pp in lr.get("plots", []):
				if str(pp["status"]) == "growing":
					growing += 1
			if growing > 1:
				all_ok = false
	_check("四国 v2 会话可创建：每国2地区×3地块，均不超过1块冬麦在生", all_ok)


func _test_sow_basic() -> void:
	var qin: RefCounted = _new("QIN")["session"]
	var before: String = _canon(qin.snapshot())
	# --- 1/1 参数与合法性错误（均在窗口之前判定）
	var r: Dictionary
	r = qin.economy_request({"kind": "sow", "region_id": "qin_qixi", "plot_id": "qin_qixi_p01", "crop_id": "millet", "area_mu": 160, "extra": 1})
	_expect_reject("sow 未知字段被拒", before, qin, r, "INVALID_ARGUMENTS")
	r = qin.economy_request({"kind": "sow", "plot_id": "qin_qixi_p01", "crop_id": "millet"})
	_expect_reject("sow 缺 region_id 被拒", before, qin, r, "INVALID_ARGUMENTS")
	r = qin.economy_request({"kind": "sow", "region_id": "qin_qixi", "plot_id": "qin_qixi_p01"})
	_expect_reject("sow 缺 crop_id 被拒", before, qin, r, "INVALID_ARGUMENTS")
	r = qin.economy_request({"kind": "sow", "region_id": "qin_qixi", "plot_id": "qin_qixi_p01", "crop_id": "millet", "strict": "no"})
	_expect_reject("sow strict 必须布尔", before, qin, r, "INVALID_ARGUMENTS")
	r = qin.economy_request({"kind": "sow", "region_id": "qin_qixi", "plot_id": "qin_qixi_p01", "crop_id": "millet", "area_mu": 1.5})
	_expect_reject("sow area_mu 必须整数", before, qin, r, "INVALID_AREA")
	r = _sow(qin, "qin_qixi", "qin_qixi_p01", "unknown")
	_expect_reject("sow 未知作物被拒", before, qin, r, "UNKNOWN_CROP")
	r = _sow(qin, "qin_qixi", "qin_qixi_p03", "millet")
	_expect_reject("sow 非耕地被拒", before, qin, r, "PLOT_NOT_CULTIVABLE")
	r = _sow(qin, "qin_qixi", "qin_qixi_p02", "millet")
	_expect_reject("sow 已在生地块被拒", before, qin, r, "PLOT_BUSY")
	r = _sow(qin, "qin_qixi", "qin_qixi_p01", "rice")
	_expect_reject("sow 水稻不适用旱地 PLOT_KIND_MISMATCH", before, qin, r, "PLOT_KIND_MISMATCH")
	r = _sow(qin, "qin_qixi", "qin_weibei_p01", "millet", 160)
	_expect_reject("sow 别地区 plot 被拒", before, qin, r, "UNKNOWN_PLOT")
	r = _sow(qin, "qin_qixi", "jin_fenghui_p01", "millet", 160)
	_expect_reject("sow 外国 plot 被拒", before, qin, r, "CROSS_NATION_FORBIDDEN")
	r = _sow(qin, "jin_fenghui", "jin_fenghui_p01", "millet", 160)
	_expect_reject("sow 外国 region 被拒", before, qin, r, "CROSS_NATION_FORBIDDEN")
	r = _sow(qin, "qin_qixi", "qin_qixi_p01", "millet", 160)
	_expect_reject("sow 非播期被拒 OUT_OF_PLANTING_WINDOW", before, qin, r, "OUT_OF_PLANTING_WINDOW")
	_check("sow 非播期有错误信息说明月份窗口", not bool(r.get("ok", false)) and str(r.get("message", "")).contains("播期"), str(r))
	# --- 2/1 面积边界与拒绝后回滚
	_check("推进到 2/1（允许粟播期开始）", _goto_date(qin, -770, 2, 1, "sow 基础"))
	before = _canon(qin.snapshot())
	r = _sow(qin, "qin_qixi", "qin_qixi_p01", "millet", 0)
	_expect_reject("sow 面积 0 被拒", before, qin, r, "INVALID_AREA")
	r = _sow(qin, "qin_qixi", "qin_qixi_p01", "millet", 161)
	_expect_reject("sow 面积超过地块 161 亩被拒", before, qin, r, "AREA_EXCEEDS_PLOT")
	r = qin.economy_request({"kind": "sow", "region_id": "qin_qixi", "plot_id": "qin_qixi_p01", "crop_id": "millet", "area_mu": -2})
	_expect_reject("sow 面积为负被拒 INVALID_AREA", before, qin, r, "INVALID_AREA")
	r = _sow(qin, "qin_qixi", "qin_qixi_p01", "millet", 80)
	_check_ok("sow 岐西 p01 粟80亩成功", r)
	var sow_fact: Dictionary = r.get("facts", [])[0] if (r.get("facts", []) as Array).size() > 0 else {}
	_check("播种事实字段：请求/实播/用种/剩余/绝对日", str(sow_fact.get("kind", "")) == "sow" and str(sow_fact.get("plot_id", "")) == "qin_qixi_p01" and int(sow_fact.get("requested_area_mu", -1)) == 80 and int(sow_fact.get("sown_area_mu", -1)) == 80 and int(sow_fact.get("seed_rate_he_per_mu", -1)) == 6 and int(sow_fact.get("seed_used_he", -1)) == 480 and int(sow_fact.get("seed_balance_before_he", -1)) == 12000 and int(sow_fact.get("seed_balance_after_he", -1)) == 11520 and int(sow_fact.get("sown_abs_day", -999)) == Agronomy.abs_day(-770, 2, 1) and int(sow_fact.get("expected_harvest_abs_day", -999)) == Agronomy.abs_day(-770, 7, 1), str(sow_fact))
	var pg: Dictionary = _plot(qin, "qin_qixi_p01")
	_check("播种后地块：growing 粟80亩，sown=-277170，expected=-277020，fallow_since=-1", str(pg["status"]) == "growing" and str(pg["crop_id"]) == "millet" and int(pg["sown_area_mu"]) == 80 and int(pg["sown_abs_day"]) == -277170 and int(pg["expected_harvest_abs_day"]) == -277020 and int(pg["fallow_since_abs_day"]) == -1, str(pg))
	_check("播种后派生：2/1 出苗期 emergence，未成熟，剩余150天，期限9/10", str(pg["growth_stage"]) == "emergence" and not bool(pg["is_mature"]) and int(pg["days_to_expected_harvest"]) == 150 and int(pg["timely_deadline_abs"]) == Agronomy.abs_day(-770, 9, 10), str(pg))
	_check("播种只扣 seed_store 对应粟种（12000→11520），其它种子不动", _seed(qin, "qin_qixi", "millet") == 11520 and _seed(qin, "qin_qixi", "wheat") == 12000 and _seed(qin, "qin_qixi", "soybean") == 12000 and _seed(qin, "qin_qixi", "rice") == 0 and _seed(qin, "qin_qixi", "hemp") == 12000)
	_check("渭北种子未受影响", _seed(qin, "qin_weibei", "millet") == 12000)
	before = _canon(qin.snapshot())
	r = _sow(qin, "qin_qixi", "qin_qixi_p01", "millet", 10)
	_expect_reject("已出苗地块再次播种被拒 PLOT_BUSY", before, qin, r, "PLOT_BUSY")
	_check("岐西 p02 仍在生冬麦未被误改", str(_plot(qin, "qin_qixi_p02")["crop_id"]) == "wheat")
	_check("渭北 p02 仍为休耕（1/30 结算后52→54）、未因岐西播种改变", str(_plot(qin, "qin_weibei_p02")["status"]) == "fallow" and int(_plot(qin, "qin_weibei_p02")["fertility"]) == 54)


func _test_seed_rules() -> void:
	# 种子不足是合法游戏状态；为在毫秒级覆盖缩播分支，在已创建的内存会话上只调低粟种库存作为白盒夹具。
	var s: RefCounted = _new("QIN")["session"]
	_goto_date(s, -770, 2, 1, "种子不足")
	s._core._state["regions"]["qin_qixi"]["seed_store"]["millet"] = 800
	var before: String = _canon(s.snapshot())
	var r: Dictionary = _sow(s, "qin_qixi", "qin_qixi_p01", "millet", 160, true)
	_expect_reject("strict=true 种子不足整笔拒 INSUFFICIENT_SEED", before, s, r, "INSUFFICIENT_SEED")
	_check("strict 拒后未写任何 sow 事实", _facts(s, "sow").size() == 0)
	r = _sow(s, "qin_qixi", "qin_qixi_p01", "millet", 160, false)
	_check_ok("strict=false 种子不足自动缩播成功", r)
	var sf: Dictionary = r.get("facts", [])[0] if (r.get("facts", []) as Array).size() > 0 else {}
	_check("缩播到 floor(800/6)=133 亩，短播27亩=162合，余种2合", int(sf.get("sown_area_mu", -1)) == 133 and int(sf.get("requested_area_mu", -1)) == 160 and int(sf.get("seed_shortfall_mu", -1)) == 27 and int(sf.get("seed_shortfall_he", -1)) == 162 and int(sf.get("seed_used_he", -1)) == 798 and int(sf.get("seed_balance_after_he", -1)) == 2 and bool(sf.get("strict_requested", true)) == false, str(sf))
	_check("缩播后状态：sown_area_mu=133，seed_store=2，其它粮种/别地区不变", int(_plot(s, "qin_qixi_p01")["sown_area_mu"]) == 133 and _seed(s, "qin_qixi", "millet") == 2 and _seed(s, "qin_qixi", "wheat") == 12000 and _seed(s, "qin_weibei", "millet") == 12000)
	# 同一副本 strict=true、面积在可负担范围内（100亩需600合）应成功
	var s2: RefCounted = _new("QIN")["session"]
	_goto_date(s2, -770, 2, 1, "strict 足额")
	s2._core._state["regions"]["qin_qixi"]["seed_store"]["millet"] = 800
	r = _sow(s2, "qin_qixi", "qin_qixi_p01", "millet", 100, true)
	_check_ok("strict=true 但种子足额（100亩需600合≤800）成功", r)
	var sf2: Dictionary = r.get("facts", [])[0] if (r.get("facts", []) as Array).size() > 0 else {}
	_check("strict 足额不缩播、shortfall=0、strict_requested=true", int(sf2.get("sown_area_mu", -1)) == 100 and int(sf2.get("seed_shortfall_mu", -1)) == 0 and int(sf2.get("seed_balance_after_he", -1)) == 200 and bool(sf2.get("strict_requested", false)))
	var s3: RefCounted = _new("QIN")["session"]
	_goto_date(s3, -770, 2, 1, "种子不足一亩")
	s3._core._state["regions"]["qin_qixi"]["seed_store"]["millet"] = 5
	before = _canon(s3.snapshot())
	r = _sow(s3, "qin_qixi", "qin_qixi_p01", "millet", 160, false)
	_expect_reject("非 strict 但种子不足一亩（5<6）拒 NO_AFFORDABLE_AREA", before, s3, r, "NO_AFFORDABLE_AREA")
	r = _sow(s3, "qin_qixi", "qin_qixi_p01", "millet", 160, true)
	_expect_reject("strict 且种子不足一亩→INSUFFICIENT_SEED", before, s3, r, "INSUFFICIENT_SEED")
	_check("缩播/拒播均不触碰常规粮仓与军粮：种子账仍为5", _seed(s3, "qin_qixi", "millet") == 5 and not s3.snapshot()["economy"]["state"]["regions"]["qin_qixi"].has("grain_accounts"))
	# 不存在的种子只在对应 key；millet=0但other种充足：不能借种
	var s4: RefCounted = _new("QIN")["session"]
	_goto_date(s4, -770, 2, 1, "粟种零")
	s4._core._state["regions"]["qin_qixi"]["seed_store"]["millet"] = 0
	before = _canon(s4.snapshot())
	r = _sow(s4, "qin_qixi", "qin_qixi_p01", "millet", -1, false)
	_expect_reject("粟种0不能拿其它种子替代（NO_AFFORDABLE_AREA）", before, s4, r, "NO_AFFORDABLE_AREA")


func _test_rotation_and_fertility() -> void:
	# 标准起点：把岐西 p01 设为 80/无前作/streak0（仅内存副本），复现设计示例。
	var t80: Dictionary = _set_initial_plot(_tables, "qin_qixi_p01", {"fertility": 80, "last_crop_id": "", "same_crop_streak": 0})
	var s: RefCounted = _new("QIN", t80)["session"]
	_check("内存副本：p01 起点 80/无前作/streak0 可初始化", s != null)
	var ferts: Array = []
	var streaks: Array = []
	var conts: Array = []
	for yr in [-770, -769, -768]:
		_check("粟连作：%d-02-01 到达" % yr, _goto_date(s, yr, 2, 1, "粟连作"))
		var r: Dictionary = _sow(s, "qin_qixi", "qin_qixi_p01", "millet", -1, false)
		_check_ok("粟连作：%d 播种成功（整块160亩）" % yr, r)
		_check("粟连作：%d-07-01 到达成熟日" % yr, _goto_date(s, yr, 7, 1, "粟连作收获"))
		r = _harvest(s, "qin_qixi", "qin_qixi_p01")
		_check_ok("粟连作：%d 收获成功" % yr, r)
		var h: Dictionary = r.get("facts", [])[0] if (r.get("facts", []) as Array).size() > 0 else {}
		var fb: Dictionary = h.get("fertility_breakdown", {})
		ferts.append(int(_plot(s, "qin_qixi_p01")["fertility"]))
		streaks.append(int(h.get("same_crop_streak_after", -1)))
		conts.append(int(fb.get("cont_penalty_points", -1)))
		_check("粟连作：%d 收获事实纯基准、及时、grain" % yr, str(h.get("yield_basis", "")) == "W3-02_baseline" and bool(h.get("timely", false)) and str(h.get("output_kind", "")) == "grain")
	_check("粟连作三年地力 80→75→68→59（耗地5+连作0/2/4）", ferts == [75, 68, 59] and streaks == [1, 2, 3] and conts == [0, 2, 4], "ferts=%s streaks=%s conts=%s" % [str(ferts), str(streaks), str(conts)])
	_check("三年后田块状态：idle/粟/streak3/地力59，sown/expected/sown_area清零", str(_plot(s, "qin_qixi_p01")["status"]) == "idle" and str(_plot(s, "qin_qixi_p01")["last_crop_id"]) == "millet" and int(_plot(s, "qin_qixi_p01")["same_crop_streak"]) == 3 and int(_plot(s, "qin_qixi_p01")["fertility"]) == 59 and int(_plot(s, "qin_qixi_p01")["sown_area_mu"]) == 0 and int(_plot(s, "qin_qixi_p01")["sown_abs_day"]) == -1 and int(_plot(s, "qin_qixi_p01")["expected_harvest_abs_day"]) == -1)
	# 粟→菽→粟轮作
	var sb: RefCounted = _new("QIN", t80)["session"]
	_goto_date(sb, -770, 2, 1, "轮作")
	_check_ok("轮作：-770 播粟", _sow(sb, "qin_qixi", "qin_qixi_p01", "millet", -1, false))
	_goto_date(sb, -770, 7, 1, "轮作")
	var h1: Dictionary = _harvest(sb, "qin_qixi", "qin_qixi_p01")
	_check_ok("轮作：-770 收粟→75", h1)
	_check("轮作：-770 收粟后地力75/streak1", int(_plot(sb, "qin_qixi_p01")["fertility"]) == 75 and int(_plot(sb, "qin_qixi_p01")["same_crop_streak"]) == 1)
	_goto_date(sb, -769, 4, 1, "轮作")
	var seed_soy_before: int = _seed(sb, "qin_qixi", "soybean")
	_check_ok("轮作：-769-04-01 播菽（整块160亩）", _sow(sb, "qin_qixi", "qin_qixi_p01", "soybean", -1, false))
	_check("轮作：播菽扣菽种 8×160=1280，不扣粟种", _seed(sb, "qin_qixi", "soybean") == seed_soy_before - 1280 and _seed(sb, "qin_qixi", "millet") == 11040)
	_goto_date(sb, -769, 8, 1, "轮作菽收")
	var h2r: Dictionary = _harvest(sb, "qin_qixi", "qin_qixi_p01")
	_check_ok("轮作：-769-08-01 收菽成功", h2r)
	var h2: Dictionary = h2r.get("facts", [])[0] if (h2r.get("facts", []) as Array).size() > 0 else {}
	var fb2: Dictionary = h2.get("fertility_breakdown", {})
	_check("菽养地：整块前75 耗1 豆固氮+4→78，连作0，新 streak1", int(fb2.get("before", -1)) == 75 and int(fb2.get("soil_cost_points", -1)) == 1 and int(fb2.get("legume_gain_points", -1)) == 4 and int(fb2.get("cont_penalty_points", -1)) == 0 and int(fb2.get("after", -1)) == 78 and int(h2.get("same_crop_streak_after", -1)) == 1, str(fb2))
	_goto_date(sb, -768, 2, 1, "轮作第三年")
	_check_ok("轮作：-768-02-01 再播粟", _sow(sb, "qin_qixi", "qin_qixi_p01", "millet", -1, false))
	_goto_date(sb, -768, 7, 1, "轮作第三年")
	var h3r: Dictionary = _harvest(sb, "qin_qixi", "qin_qixi_p01")
	_check_ok("轮作：-768-07-01 收粟成功", h3r)
	var h3: Dictionary = h3r.get("facts", [])[0] if (h3r.get("facts", []) as Array).size() > 0 else {}
	var fb3: Dictionary = h3.get("fertility_breakdown", {})
	_check("轮作：粟后菽再粟不连作，前78 耗5→73，streak归1", int(fb3.get("before", -1)) == 78 and int(fb3.get("cont_penalty_points", -1)) == 0 and int(fb3.get("legume_gain_points", -1)) == 0 and int(fb3.get("after", -1)) == 73 and int(h3.get("same_crop_streak_after", -1)) == 1, str(fb3))
	_check("轮作三年地力 80→75→78→73", int(_plot(sb, "qin_qixi_p01")["fertility"]) == 73 and str(_plot(sb, "qin_qixi_p01")["last_crop_id"]) == "millet")
	# 部分播种比例取整
	var sp: RefCounted = _new("QIN", t80)["session"]
	_goto_date(sp, -770, 2, 1, "部分播种")
	_check_ok("部分播种：第一年80亩", _sow(sp, "qin_qixi", "qin_qixi_p01", "millet", 80, false))
	_goto_date(sp, -770, 7, 1, "部分播种收")
	var hp1: Dictionary = _harvest(sp, "qin_qixi", "qin_qixi_p01")
	_check_ok("部分播种：第一年收", hp1)
	var hp1f: Dictionary = hp1.get("facts", [])[0] if (hp1.get("facts", []) as Array).size() > 0 else {}
	var pfb1: Dictionary = hp1f.get("fertility_breakdown", {})
	_check("部分播种第一年：耗地 ceil(5×80/160)=3，地力80→77，streak1", int(pfb1.get("soil_cost_points", -1)) == 3 and int(pfb1.get("cont_penalty_points", -1)) == 0 and int(pfb1.get("after", -1)) == 77 and int(hp1f.get("same_crop_streak_after", -1)) == 1, str(pfb1))
	_goto_date(sp, -769, 2, 1, "部分播种第二年")
	_check_ok("部分播种：第二年80亩", _sow(sp, "qin_qixi", "qin_qixi_p01", "millet", 80, false))
	_goto_date(sp, -769, 7, 1, "部分播种收第二年")
	var hp2: Dictionary = _harvest(sp, "qin_qixi", "qin_qixi_p01")
	var hp2f: Dictionary = hp2.get("facts", [])[0] if (hp2.get("facts", []) as Array).size() > 0 else {}
	var pfb2: Dictionary = hp2f.get("fertility_breakdown", {})
	_check("部分播种第二年：耗地3、连作 ceil(2×80/160)=1，77→73", int(pfb2.get("soil_cost_points", -1)) == 3 and int(pfb2.get("cont_penalty_points", -1)) == 1 and int(pfb2.get("after", -1)) == 73, str(pfb2))
	_check("部分播种第二年后 streak=2", int(_plot(sp, "qin_qixi_p01")["same_crop_streak"]) == 2)
	# 地力夹取下限/上限
	var tlow: Dictionary = _set_initial_plot(_tables, "qin_qixi_p01", {"fertility": 2, "last_crop_id": "", "same_crop_streak": 0})
	var slow: RefCounted = _new("QIN", tlow)["session"]
	_goto_date(slow, -770, 2, 1, "地力下限")
	_check_ok("地力2：播粟成功", _sow(slow, "qin_qixi", "qin_qixi_p01", "millet", -1, false))
	_goto_date(slow, -770, 7, 1, "地力下限收")
	var hlowr: Dictionary = _harvest(slow, "qin_qixi", "qin_qixi_p01")
	_check_ok("地力2：收粟成功并夹到0", hlowr)
	var hlow: Dictionary = hlowr.get("facts", [])[0] if (hlowr.get("facts", []) as Array).size() > 0 else {}
	var lfb: Dictionary = hlow.get("fertility_breakdown", {})
	_check("地力夹取下限：raw -3→0，clamp_adjustment=+3", int(lfb.get("raw_after", 99)) == -3 and int(lfb.get("after", 99)) == 0 and int(lfb.get("clamp_adjustment_points", 0)) == 3 and int(_plot(slow, "qin_qixi_p01")["fertility"]) == 0, str(lfb))
	var thigh: Dictionary = _set_initial_plot(_tables, "qin_qixi_p01", {"fertility": 98, "last_crop_id": "", "same_crop_streak": 0})
	var shigh: RefCounted = _new("QIN", thigh)["session"]
	_goto_date(shigh, -770, 4, 1, "地力上限")
	_check_ok("地力98：播菽成功", _sow(shigh, "qin_qixi", "qin_qixi_p01", "soybean", -1, false))
	_goto_date(shigh, -770, 8, 1, "地力上限收")
	var hhighr: Dictionary = _harvest(shigh, "qin_qixi", "qin_qixi_p01")
	_check_ok("地力98：收菽成功并夹到100", hhighr)
	var hhigh: Dictionary = hhighr.get("facts", [])[0] if (hhighr.get("facts", []) as Array).size() > 0 else {}
	var hfb: Dictionary = hhigh.get("fertility_breakdown", {})
	_check("地力夹取上限：98-1+4=101→100，clamp=-1", int(hfb.get("raw_after", 0)) == 101 and int(hfb.get("after", 0)) == 100 and int(hfb.get("clamp_adjustment_points", 0)) == -1 and int(_plot(shigh, "qin_qixi_p01")["fertility"]) == 100, str(hfb))


func _test_harvest_specials() -> void:
	# 冬麦跨年：原有在生冬麦直接到成熟日收获
	var q: RefCounted = _new("QIN")["session"]
	_check("冬麦跨年：推进到 -770-05-10（岐西 p02 成熟日）", _goto_date(q, -770, 5, 10, "冬麦收获"))
	var before_early: String = _canon(q.snapshot())
	var r: Dictionary = _harvest(q, "qin_qixi", "qin_qixi_p01")
	_expect_reject("未播种的空闲地不能收获 PLOT_HAS_NO_CROP", before_early, q, r, "PLOT_HAS_NO_CROP")
	var seed_wheat_before: int = _seed(q, "qin_qixi", "wheat")
	var rw: Dictionary = _harvest(q, "qin_qixi", "qin_qixi_p02")
	_check_ok("冬麦：-770-05-10 跨年收获成功", rw)
	var fw: Dictionary = rw.get("facts", [])[0] if (rw.get("facts", []) as Array).size() > 0 else {}
	var fbw: Dictionary = fw.get("fertility_breakdown", {})
	_check("冬麦收获事实：成熟日=5/10、收获日=5/10、timely=true、grain", int(fw.get("expected_harvest_abs_day", 0)) == -277071 and int(fw.get("harvest_abs_day", 0)) == -277071 and bool(fw.get("timely", false)) and str(fw.get("output_kind", "")) == "grain", str(fw))
	_check("冬麦地力：前72，耗地4，连作 streak1→2 扣1，后67", int(fbw.get("before", -1)) == 72 and int(fbw.get("soil_cost_points", -1)) == 4 and int(fbw.get("cont_penalty_points", -1)) == 1 and int(fbw.get("after", -1)) == 67 and int(fw.get("same_crop_streak_before", -1)) == 1 and int(fw.get("same_crop_streak_after", -1)) == 2, str(fbw))
	_check("冬麦收获不改种子账（种子与收获物分账）；收获事实直达 buffer 口径", _seed(q, "qin_qixi", "wheat") == seed_wheat_before and int(fw.get("output_breakdown", {}).get("output_units", 0)) > 0 and str(fw.get("yield_basis", "")) == "W3-02_baseline")
	var pw: Dictionary = _plot(q, "qin_qixi_p02")
	_check("冬麦收获后：p02 idle、crop=''、last=wheat、streak2、fert67、sown/expected/sown_area归零", str(pw["status"]) == "idle" and str(pw["crop_id"]) == "" and str(pw["last_crop_id"]) == "wheat" and int(pw["same_crop_streak"]) == 2 and int(pw["fertility"]) == 67 and int(pw["sown_area_mu"]) == 0 and int(pw["sown_abs_day"]) == -1 and int(pw["expected_harvest_abs_day"]) == -1)
	before_early = _canon(q.snapshot())
	_expect_reject("已收地块不能重复收获 PLOT_HAS_NO_CROP", before_early, q, _harvest(q, "qin_qixi", "qin_qixi_p02"), "PLOT_HAS_NO_CROP")
	# 冬麦晚收仍可收但 timely=false
	var c: RefCounted = _new("CHU")["session"]
	_check("晚收：楚·云梦 p02 初始冬麦 expected -277036（-770-06-15）", int(_plot(c, "chu_yunmeng_p02")["expected_harvest_abs_day"]) == -277036 and int(_plot(c, "chu_yunmeng_p02")["same_crop_streak"]) == 0 and str(_plot(c, "chu_yunmeng_p02")["last_crop_id"]) == "soybean")
	_check("晚收：推进到成熟日 -770-06-15", _goto_date(c, -770, 6, 15, "楚冬麦成熟"))
	var pe: Dictionary = _plot(c, "chu_yunmeng_p02", Agronomy.abs_day(-770, 6, 15))
	_check("楚冬麦成熟日6/15：mature，timely deadline=7/30", bool(pe["is_mature"]) and str(pe["growth_stage"]) == "mature" and int(pe["timely_deadline_abs"]) == Agronomy.abs_day(-770, 7, 30), str(pe))
	var rl0: Dictionary = _harvest(c, "chu_yunmeng", "chu_yunmeng_p02")
	_check_ok("楚冬麦成熟日当天收获成功", rl0)
	_check("楚冬麦当天 timely=true", bool(rl0.get("facts", [])[0].get("timely", false)))
	var c_late: RefCounted = _new("CHU")["session"]
	_goto_date(c_late, -770, 8, 1, "楚冬麦晚收")
	var pl_before: Dictionary = _plot(c_late, "chu_yunmeng_p02")
	_check("超过窗口（8/1）仍可收（仅不 timely，产量不扣在 W3-02 基准）", bool(pl_before["is_mature"]) and Agronomy.abs_day(-770, 8, 1) > int(pl_before["timely_deadline_abs"]))
	var rl: Dictionary = _harvest(c_late, "chu_yunmeng", "chu_yunmeng_p02")
	_check_ok("晚收：8/1 收冬麦成功", rl)
	var fl: Dictionary = rl.get("facts", [])[0] if (rl.get("facts", []) as Array).size() > 0 else {}
	_check("晚收事实：timely=false，其他仍按无天气基准，地力74-4=70、streak1", bool(fl.get("timely", true)) == false and str(fl.get("yield_basis", "")) == "W3-02_baseline" and int(fl.get("fertility_breakdown", {}).get("after", -1)) == 70 and int(fl.get("same_crop_streak_after", -1)) == 1, str(fl))
	# 纤维作物（麻）：不是谷物入 byproducts.fiber_units
	var s: RefCounted = _new("QIN")["session"]
	_goto_date(s, -770, 4, 1, "麻播期")
	var before_hemp: String = _canon(s.snapshot())
	# p01 是旱地可种；p02 在生 wheat 是 busy，仅验证错误码
	_check_err("在生冬麦地块不能套种麻（PLOT_BUSY）", _sow(s, "qin_qixi", "qin_qixi_p02", "hemp", 1), "PLOT_BUSY")
	r = _sow(s, "qin_qixi", "qin_qixi_p01", "hemp", -1, false)
	_check_ok("麻：4/1 播种全部160亩", r)
	_check("麻播种：耗种7×160=1120，剩余10880", _seed(s, "qin_qixi", "hemp") == 10880)
	var ph: Dictionary = _plot(s, "qin_qixi_p01")
	var exp_h: int = int(ph["expected_harvest_abs_day"])
	_check("麻：expected=sown(4/1)+100 天、阶段随 elapsed", exp_h == Agronomy.abs_day(-770, 4, 1) + 100 and str(ph["growth_stage"]) == "emergence")
	_check("麻：成熟日到达", _goto_abs_date(s, exp_h, "麻收获"))
	var fiber_before: int = int(_region(s, "qin_qixi")["byproducts"]["fiber_units"])
	var seed_hemp_before: int = _seed(s, "qin_qixi", "hemp")
	var rh: Dictionary = _harvest(s, "qin_qixi", "qin_qixi_p01")
	_check_ok("麻：成熟日收获成功", rh)
	var fh: Dictionary = rh.get("facts", [])[0] if (rh.get("facts", []) as Array).size() > 0 else {}
	var ob: Dictionary = fh.get("output_breakdown", {})
	var fiber_after: int = int(_region(s, "qin_qixi")["byproducts"]["fiber_units"])
	_check("纤维产物 output_kind=fiber；base_output_per_mu=900；产出按地力84因子计算", str(fh.get("output_kind", "")) == "fiber" and int(ob.get("base_output_per_mu", -1)) == 900 and int(ob.get("fertility_factor_bp", -1)) == 8880 and int(ob.get("potential_output_per_mu", -1)) == Agronomy.mul_bp(Agronomy.mul_bp(900, 6000), 8880), str(ob))
	_check("麻：byproducts.fiber_units 增加 output_units；种子账不变", fiber_before == 0 and fiber_after == int(ob.get("output_units", -999)) and fiber_after > 0 and _seed(s, "qin_qixi", "hemp") == seed_hemp_before, "before=%d after=%d out=%s" % [fiber_before, fiber_after, str(ob)])
	_check("麻收获地力：84-4=80、streak1、last_crop=hemp", int(_plot(s, "qin_qixi_p01")["fertility"]) == 80 and int(_plot(s, "qin_qixi_p01")["same_crop_streak"]) == 1 and str(_plot(s, "qin_qixi_p01")["last_crop_id"]) == "hemp")
	_check("麻：不产生任何 grain/seed_store 入账", _seed(s, "qin_qixi", "wheat") == 12000 and _seed(s, "qin_qixi", "millet") == 12000 and _seed(s, "qin_qixi", "rice") == 0 and _seed(s, "qin_qixi", "soybean") == 12000 and _seed(s, "qin_qixi", "hemp") == seed_hemp_before)
	# 早收拒绝对所有作物一致：麻未熟前
	var s_early: RefCounted = _new("QIN")["session"]
	_goto_date(s_early, -770, 4, 1, "早收拒绝")
	_check_ok("早收测试：4/1 播麻", _sow(s_early, "qin_qixi", "qin_qixi_p01", "hemp", -1, false))
	_goto_date(s_early, -770, 5, 1, "早收拒绝前一日")
	var before_early2: String = _canon(s_early.snapshot())
	_expect_reject("麻未成熟提前收割被拒 CROP_NOT_MATURE", before_early2, s_early, _harvest(s_early, "qin_qixi", "qin_qixi_p01"), "CROP_NOT_MATURE")
	_check("早收拒后地块仍在生、未成熟、时钟未异常", str(_plot(s_early, "qin_qixi_p01")["status"]) == "growing" and not bool(_plot(s_early, "qin_qixi_p01")["is_mature"]) and int(s_early.clock_snapshot()["month"]) == 5 and int(s_early.clock_snapshot()["day"]) == 1)


func _test_fallow_and_settlement() -> void:
	# 休耕限制：楚（有水稻水田）
	var c0: RefCounted = _new("CHU")["session"]
	var before0: String = _canon(c0.snapshot())
	_expect_reject("set_fallow 非耕地被拒 PLOT_NOT_CULTIVABLE", before0, c0, _set_fallow(c0, "chu_jianghan", "chu_jianghan_p03"), "PLOT_NOT_CULTIVABLE")
	_expect_reject("set_fallow 已休耕地被拒 PLOT_ALREADY_FALLOW", before0, c0, _set_fallow(c0, "chu_jianghan", "chu_jianghan_p02"), "PLOT_ALREADY_FALLOW")
	_expect_reject("set_fallow 在生冬麦被拒 PLOT_BUSY", before0, c0, _set_fallow(c0, "chu_yunmeng", "chu_yunmeng_p02"), "PLOT_BUSY")
	_expect_reject("set_fallow 外国 plot 被拒 CROSS_NATION_FORBIDDEN", before0, c0, _set_fallow(c0, "chu_jianghan", "qin_qixi_p01"), "CROSS_NATION_FORBIDDEN")
	_expect_reject("set_fallow 外国 region 被拒 CROSS_NATION_FORBIDDEN", before0, c0, _set_fallow(c0, "qin_qixi", "qin_qixi_p01"), "CROSS_NATION_FORBIDDEN")
	# 同日内 set_fallow→sow 不清连作：3/1 set_fallow、同日立即播水稻10亩
	var ca: RefCounted = _new("CHU")["session"]
	_goto_date(ca, -770, 3, 1, "休耕反例A")
	var rf: Dictionary = _set_fallow(ca, "chu_jianghan", "chu_jianghan_p01")
	_check_ok("set_fallow 合法：江汉 p01 设为休耕", rf)
	var ff: Dictionary = rf.get("facts", [])[0] if (rf.get("facts", []) as Array).size() > 0 else {}
	_check("fallow_start 事实：fertility_at_start=72、streak_at_start=1、date=3/1", str(ff.get("kind", "")) == "fallow_start" and int(ff.get("fertility_at_start", -1)) == 72 and int(ff.get("same_crop_streak_at_start", -1)) == 1 and int(ff.get("date", {}).get("month", 0)) == 3 and int(ff.get("date", {}).get("day", 0)) == 1, str(ff))
	var pf: Dictionary = _plot(ca, "chu_jianghan_p01")
	_check("set_fallow 后状态：fallow、fallow_since=3/1，fertility/streak/last保持", str(pf["status"]) == "fallow" and int(pf["fallow_since_abs_day"]) == Agronomy.abs_day(-770, 3, 1) and int(pf["fertility"]) == 72 and int(pf["same_crop_streak"]) == 1 and str(pf["last_crop_id"]) == "rice")
	var rs: Dictionary = _sow(ca, "chu_jianghan", "chu_jianghan_p01", "rice", 10, false)
	_check_ok("休耕地同日可播水稻10亩", rs)
	_check("播种后 fallow_since 清 -1，幼龄/3/1播种", str(_plot(ca, "chu_jianghan_p01")["status"]) == "growing" and int(_plot(ca, "chu_jianghan_p01")["fallow_since_abs_day"]) == -1 and int(_plot(ca, "chu_jianghan_p01")["sown_abs_day"]) == Agronomy.abs_day(-770, 3, 1) and int(_plot(ca, "chu_jianghan_p01")["same_crop_streak"]) == 1)
	_goto_date(ca, -770, 8, 1, "休耕反例A收")
	var ra: Dictionary = _harvest(ca, "chu_jianghan", "chu_jianghan_p01")
	_check_ok("同日休耕未清连作：8/1 收稻成功", ra)
	var fa: Dictionary = ra.get("facts", [])[0] if (ra.get("facts", []) as Array).size() > 0 else {}
	var fba: Dictionary = fa.get("fertility_breakdown", {})
	_check("反例A：新 streak=2，小亩连作扣1，地力72-1-1=70（连作未清）", int(fa.get("same_crop_streak_after", -1)) == 2 and int(fba.get("cont_penalty_points", -1)) == 1 and int(fba.get("soil_cost_points", -1)) == 1 and int(fba.get("after", -1)) == 70, str(fba))
	# 正例B：3/1 set_fallow，等月末3/30休耕恢复后，4/1再播水稻10亩 → streak归1、不连作
	var cb: RefCounted = _new("CHU")["session"]
	_goto_date(cb, -770, 3, 1, "休耕正例B")
	_check_ok("正例B：3/1 set_fallow", _set_fallow(cb, "chu_jianghan", "chu_jianghan_p01"))
	# TickEngine 在推进前以当日为 ctx：3/30 的月末结算随 3/30→4/1 的 run_day 落账。
	_goto_date(cb, -770, 4, 1, "正例B月末结算")
	var pb: Dictionary = _plot(cb, "chu_jianghan_p01")
	var frecs: Array = _facts(cb, "fallow_recovery")
	var marr: Array = []
	for x in frecs:
		if str(x["plot_id"]) == "chu_jianghan_p01":
			marr.append(x)
	_check("正例B：3/30休耕恢复此前为稻 streak1→0，地力72→73（+1）", str(pb["status"]) == "fallow" and int(pb["same_crop_streak"]) == 0 and int(pb["fertility"]) == 73 and marr.size() == 1 and int(marr[0]["same_crop_streak_before"]) == 1 and int(marr[0]["same_crop_streak_after"]) == 0 and int(marr[0]["recovery_points"]) == 1 and int(marr[0]["fertility_after"]) == 73, str(marr))
	_check("正例B：fallow_recovery 事实日期3/30及幂等键 fallow_recovery|CHU|-770|3", int(marr[0]["date"]["month"]) == 3 and int(marr[0]["date"]["day"]) == 30 and bool(cb.snapshot()["economy"]["idempotency_keys"].get("fallow_recovery|CHU|-770|3", false)))
	_check_ok("正例B：4/1 播水稻10亩", _sow(cb, "chu_jianghan", "chu_jianghan_p01", "rice", 10, false))
	var expb: int = int(_plot(cb, "chu_jianghan_p01")["expected_harvest_abs_day"])
	_goto_abs_date(cb, expb, "正例B收稻")
	var rb: Dictionary = _harvest(cb, "chu_jianghan", "chu_jianghan_p01")
	_check_ok("正例B：收稻成功", rb)
	var fb: Dictionary = rb.get("facts", [])[0] if (rb.get("facts", []) as Array).size() > 0 else {}
	var fbb: Dictionary = fb.get("fertility_breakdown", {})
	_check("正例B：streak=1、连作扣0，地力73-1=72，优于反例A的70", int(fb.get("same_crop_streak_after", -1)) == 1 and int(fbb.get("cont_penalty_points", -1)) == 0 and int(fbb.get("soil_cost_points", -1)) == 1 and int(fbb.get("after", -1)) == 72, str(fbb))
	# 月中休耕：3/2 set_fallow→3/30 结算不满足整月；到 4/30 满月才恢复（均在次月1日可见）
	var cc: RefCounted = _new("CHU")["session"]
	_goto_date(cc, -770, 3, 2, "月中休耕")
	_check_ok("月中休耕：3/2 set_fallow", _set_fallow(cc, "chu_jianghan", "chu_jianghan_p01"))
	_goto_date(cc, -770, 4, 1, "月中休耕3月末结算")
	_check("月中休耕（3/2开始）：3/30不恢复，地力仍72、streak仍1、仍fallow", int(_plot(cc, "chu_jianghan_p01")["fertility"]) == 72 and int(_plot(cc, "chu_jianghan_p01")["same_crop_streak"]) == 1 and str(_plot(cc, "chu_jianghan_p01")["status"]) == "fallow")
	var marr_c: Array = []
	for x in _facts(cc, "fallow_recovery"):
		if str(x["plot_id"]) == "chu_jianghan_p01" and int(x["date"]["month"]) == 3:
			marr_c.append(x)
	_check("月中休耕：3月无该地块 fallow_recovery 事实", marr_c.size() == 0)
	_goto_date(cc, -770, 5, 1, "月中休耕4月末结算")
	var mc2: Array = []
	for x in _facts(cc, "fallow_recovery"):
		if str(x["plot_id"]) == "chu_jianghan_p01" and int(x["date"]["month"]) == 4:
			mc2.append(x)
	_check("月中休耕：4/30整月后恢复，72→73、streak1→0并写事实", int(_plot(cc, "chu_jianghan_p01")["fertility"]) == 73 and int(_plot(cc, "chu_jianghan_p01")["same_crop_streak"]) == 0 and mc2.size() == 1 and int(mc2[0]["fertility_after"]) == 73 and int(mc2[0]["recovery_points"]) == 1, str(mc2))
	# 初始休耕 + 月末重复幂等 + 日期/账期守卫
	var q: RefCounted = _new("QIN")["session"]
	var q_before: String = _canon(q.snapshot())
	var r1: Dictionary = q._core.apply_fallow_recovery(-770, 1, 29)
	_check_err("休耕结算 day=29 被拒 NOT_MONTH_END", r1, "NOT_MONTH_END")
	_check("day=29 拒写后状态/游标/账本不变", _canon(q.snapshot()) == q_before)
	var day_bad: bool = true
	for dd in [0, 31, -1, 32]:
		var rd: Dictionary = q._core.apply_fallow_recovery(-770, 1, int(dd))
		if bool(rd.get("ok", false)) or str(rd.get("code", "")) != "INVALID_DATE":
			day_bad = false
	_check("休耕结算非法 day=0/31/-1/32 被拒 INVALID_DATE", day_bad)
	var rfuture: Dictionary = q._core.apply_fallow_recovery(-770, 2, 30)
	_check_err("休耕结算非当前账期（当前1月，传2/30）拒 STALE_LABOR_MONTH", rfuture, "STALE_LABOR_MONTH")
	var rpast: Dictionary = q._core.apply_fallow_recovery(-769, 1, 30)
	_check_err("休耕结算未来年份拒 STALE_LABOR_MONTH", rpast, "STALE_LABOR_MONTH")
	_check("所有非法休耕结算拒写后快照逐字节不变", _canon(q.snapshot()) == q_before)
	var reqbad: Dictionary = q.economy_request({"kind": "fallow_recovery", "region_id": "qin_qixi"})
	_check("fallow_recovery 不能作为外部 economy_request kind", not bool(reqbad.get("ok", false)) and str(reqbad.get("code", "")) == "UNKNOWN_TRANSACTION_KIND", _detail(reqbad))
	# 1/29 前无恢复
	_goto_date(q, -770, 1, 29, "初始休耕")
	_check("初始休耕（渭北 p02 52）：1/29尚未恢复，仍52", int(_plot(q, "qin_weibei_p02")["fertility"]) == 52 and str(_plot(q, "qin_weibei_p02")["status"]) == "fallow" and _facts(q, "fallow_recovery").size() == 0)
	_check("1/29→2/1 处理1/30结算触发休耕恢复成功", _goto_date(q, -770, 2, 1, "初始休耕月末结算") and int(_plot(q, "qin_weibei_p02")["fertility"]) == 54)
	var qfs: Array = _facts(q, "fallow_recovery")
	_check("渭北 p02 1/30恢复事实：52→54(+2)，streak0→0，日期1/30", qfs.size() == 1 and str(qfs[0]["plot_id"]) == "qin_weibei_p02" and int(qfs[0]["fertility_before"]) == 52 and int(qfs[0]["recovery_points"]) == 2 and int(qfs[0]["fertility_after"]) == 54 and int(qfs[0]["same_crop_streak_before"]) == 0 and int(qfs[0]["same_crop_streak_after"]) == 0 and int(qfs[0]["date"]["month"]) == 1 and int(qfs[0]["date"]["day"]) == 30, str(qfs))
	_check("休耕幂等键 fallow_recovery|QIN|-770|1 落账为 true", bool(q.snapshot()["economy"]["idempotency_keys"].get("fallow_recovery|QIN|-770|1", false)))
	var q_after_first: String = _canon(q.snapshot())
	var again: Dictionary = q._core.apply_fallow_recovery(-770, 1, 30)
	_check("同月重复调用：already_applied=true、facts=[]、不改状态", bool(again.get("ok", false)) and bool(again.get("already_applied", false)) and (again.get("facts", [1]) as Array).size() == 0 and _canon(q.snapshot()) == q_after_first, str(again))
	_goto_date(q, -770, 3, 1, "初始休耕2月末结算")
	_check("休耕恢复带宽：2/30结算 54→56(+2)", int(_plot(q, "qin_weibei_p02")["fertility"]) == 56)
	_goto_date(q, -770, 4, 1, "初始休耕3月末结算")
	_check("休耕恢复带宽：3/30结算 56→58(+2)", int(_plot(q, "qin_weibei_p02")["fertility"]) == 58)
	_goto_date(q, -770, 5, 1, "初始休耕4月末结算")
	_check("休耕恢复带宽：4/30结算 58→60(+2)", int(_plot(q, "qin_weibei_p02")["fertility"]) == 60)
	_goto_date(q, -770, 6, 1, "初始休耕5月末结算")
	_check("休耕恢复带宽：5/30结算 60→61(+1，进入60..79带宽)", int(_plot(q, "qin_weibei_p02")["fertility"]) == 61)
	# 休耕期间播种停止恢复
	var qs: RefCounted = _new("QIN")["session"]
	_goto_date(qs, -770, 1, 30, "休耕中播种")
	_goto_date(qs, -770, 2, 1, "休耕中播种次日")
	var r_s: Dictionary = _sow(qs, "qin_weibei", "qin_weibei_p02", "millet", -1, false)
	_check_ok("渭北 p02 休耕地2/1可播粟（整块120亩）", r_s)
	_check("播种后 p02 growing、sown120、fallow_since=-1、保留连作 streak0", str(_plot(qs, "qin_weibei_p02")["status"]) == "growing" and int(_plot(qs, "qin_weibei_p02")["sown_area_mu"]) == 120 and int(_plot(qs, "qin_weibei_p02")["fallow_since_abs_day"]) == -1 and int(_plot(qs, "qin_weibei_p02")["same_crop_streak"]) == 0)
	var qs_feb_before: String = _canon(qs.snapshot())
	_goto_date(qs, -770, 3, 1, "休耕中播种2月末结算")
	var qsf: Array = []
	for x in _facts(qs, "fallow_recovery"):
		if str(x["plot_id"]) == "qin_weibei_p02" and int(x["date"]["month"]) == 2:
			qsf.append(x)
	_check("休耕变在生后2/30结算不恢复、不写2月 fallow_recovery，地力保持54", qsf.size() == 0 and int(_plot(qs, "qin_weibei_p02")["fertility"]) == 54)
	_check("2月末无该地块恢复事实，仍写月度幂等键（后续重放一致）", bool(qs.snapshot()["economy"]["idempotency_keys"].get("fallow_recovery|QIN|-770|2", false)) and qs_feb_before != _canon(qs.snapshot()))
	# 80-100 带宽点为0：仍清 streak 并记事实；之后零分且零 streak 不再记事实
	var t80: Dictionary = _set_initial_plot(_tables, "qin_qixi_p01", {"fertility": 84, "last_crop_id": "", "same_crop_streak": 0})
	var q80: RefCounted = _new("QIN", t80)["session"]
	_goto_date(q80, -770, 9, 1, "高肥休耕")
	_check_ok("高肥休耕测试：9/1 播冬麦160亩", _sow(q80, "qin_qixi", "qin_qixi_p01", "wheat", -1, false))
	_goto_date(q80, -769, 5, 1, "高肥休耕收麦")
	var hw_r: Dictionary = _harvest(q80, "qin_qixi", "qin_qixi_p01")
	_check_ok("高肥休耕测试：-769-05-01 收冬麦成功", hw_r)
	var hwp: Dictionary = _plot(q80, "qin_qixi_p01")
	_check("收冬麦后：fertility=80、last=wheat、streak=1（84-4）", int(hwp["fertility"]) == 80 and str(hwp["last_crop_id"]) == "wheat" and int(hwp["same_crop_streak"]) == 1, str(hwp))
	_check_ok("高肥休耕测试：-769-05-01 收后即设休耕", _set_fallow(q80, "qin_qixi", "qin_qixi_p01"))
	_goto_date(q80, -769, 6, 1, "高肥休耕5月末结算")
	var hf5: Array = []
	for x in _facts(q80, "fallow_recovery"):
		if str(x["plot_id"]) == "qin_qixi_p01" and int(x["date"]["year"]) == -769 and int(x["date"]["month"]) == 5:
			hf5.append(x)
	var p80: Dictionary = _plot(q80, "qin_qixi_p01")
	_check("地力80带宽恢复0但 streak1→0：fertility_before=80 recovery0 after80，streak 1→0，仍写事实", hf5.size() == 1 and int(hf5[0]["fertility_before"]) == 80 and int(hf5[0]["recovery_points"]) == 0 and int(hf5[0]["fertility_after"]) == 80 and int(hf5[0]["same_crop_streak_before"]) == 1 and int(hf5[0]["same_crop_streak_after"]) == 0 and int(p80["fertility"]) == 80 and int(p80["same_crop_streak"]) == 0 and str(p80["status"]) == "fallow", str(hf5))
	_goto_date(q80, -769, 7, 1, "高肥休耕6月末结算")
	var hf6: Array = []
	var p01_facts_after_june: int = 0
	for x in _facts(q80, "fallow_recovery"):
		if str(x["plot_id"]) == "qin_qixi_p01":
			if int(x["date"]["year"]) == -769 and int(x["date"]["month"]) == 6:
				hf6.append(x)
			if int(x["date"]["year"]) == -769 and int(x["date"]["month"]) >= 5:
				p01_facts_after_june += 1
	_check("地力80且 streak0：6月p01不再写恢复事实，fertility保持80；月幂等键仍置true", hf6.size() == 0 and p01_facts_after_june == 1 and int(_plot(q80, "qin_qixi_p01")["fertility"]) == 80 and bool(q80.snapshot()["economy"]["idempotency_keys"].get("fallow_recovery|QIN|-769|6", false)))
	# 初始冬麦也按月参与休耕？不——在生不恢复：岐西 p02 在生长期间不能被算休耕
	var c_live: RefCounted = _new("CHU")["session"]
	_goto_date(c_live, -770, 2, 1, "在生不参与休耕（1/30结算）")
	var live_recs: Array = []
	for x in _facts(c_live, "fallow_recovery"):
		if str(x["plot_id"]) == "chu_yunmeng_p02":
			live_recs.append(x)
	_check("初始在生冬麦（云梦 p02）1/30不参与休耕恢复、不写事实", live_recs.size() == 0 and int(_plot(c_live, "chu_yunmeng_p02")["fertility"]) == 74)
	# 年推进：岁末 settlement + 休耕恢复同月共存（QIN 从 -770-01-01 走 360 天到 -769-01-01）
	var y: RefCounted = _new("QIN")["session"]
	var yr: Dictionary = y.run_days(360)
	_check("整年推进360天成功，时钟到 -769-01-01", bool(yr.get("ok", false)) and int(yr.get("days_run", 0)) == 360 and int(yr.get("years_finished", 0)) == 1, str(yr))
	var ysnap: Dictionary = y.snapshot()
	_check("岁末：12月 year_end_population 与 fallow_recovery 幂等键存在、出生死亡事实已落账", bool(ysnap["economy"]["idempotency_keys"].get("year_end_population|QIN|all_regions|-770|12", false)) and bool(ysnap["economy"]["idempotency_keys"].get("fallow_recovery|QIN|-770|12", false)) and _facts(y, "birth").size() > 0 and _facts(y, "death").size() > 0)
	var yrr: Dictionary = EconomySession.from_snapshot(ysnap, _reg_doc, _tables)
	_check("含岁末人口/分月休耕恢复事实的 v2 快照可重载且字节一致", bool(yrr.get("ok", false)) and _canon(yrr["session"].snapshot()) == _canon(ysnap), str(yrr.get("error", "")))


func _test_snapshot_and_clone() -> void:
	# 建一个包含：初始冬麦、休耕恢复、播粟、收粟、再休耕、月末再恢复 的丰富 v2 快照（停在 -770-08-01，7/30 已结算）
	var s: RefCounted = _new("QIN")["session"]
	_check("快照测试流程推进", _goto_date(s, -770, 1, 30, "snap") and _goto_date(s, -770, 2, 1, "snap") and bool(_sow(s, "qin_qixi", "qin_qixi_p01", "millet", -1, false).get("ok", false)) and _goto_date(s, -770, 7, 1, "snap") and bool(_harvest(s, "qin_qixi", "qin_qixi_p01").get("ok", false)) and bool(_set_fallow(s, "qin_qixi", "qin_qixi_p01").get("ok", false)) and _goto_date(s, -770, 8, 1, "snap 7/30结算"))
	_check("快照场景末年状态：岐西 p01 fallow 地力80 streak0；p02 冬麦成熟未收", str(_plot(s, "qin_qixi_p01")["status"]) == "fallow" and int(_plot(s, "qin_qixi_p01")["fertility"]) == 80 and int(_plot(s, "qin_qixi_p01")["same_crop_streak"]) == 0 and str(_plot(s, "qin_qixi_p02")["status"]) == "growing" and bool(_plot(s, "qin_qixi_p02")["is_mature"]))
	var snap: Dictionary = s.snapshot()
	var sc: String = _canon(snap)
	_check("丰富快照含 sow/harvest/fallow_start/fallow_recovery", _facts(s, "sow").size() == 1 and _facts(s, "harvest").size() == 1 and _facts(s, "fallow_start").size() == 1 and _facts(s, "fallow_recovery").size() >= 2)
	var rr: Dictionary = EconomySession.from_snapshot(snap, _reg_doc, _tables)
	_check_ok("v2 快照重载成功", rr)
	if bool(rr.get("ok", false)):
		var rs: RefCounted = rr["session"]
		_check("v2 快照重载后 canonical 逐字节一致，外层/经济版本均2", _canon(rs.snapshot()) == sc and int(rs.snapshot()["w3_schema_version"]) == 2 and int(rs.snapshot()["economy"]["w3_economy_schema_version"]) == 2)
		var rr2: Dictionary = EconomySession.from_snapshot_v2(rs.snapshot(), _reg_doc, _tables)
		_check("from_snapshot_v2 显式入口同样成功且一致", bool(rr2.get("ok", false)) and _canon(rr2["session"].snapshot()) == sc)
	# clone 独立性
	var clr: Dictionary = s.clone()
	_check_ok("clone() 成功", clr)
	if bool(clr.get("ok", false)):
		var cl: RefCounted = clr["session"]
		_check("clone 初始快照与原会话一致", _canon(cl.snapshot()) == sc)
		var cl_go: bool = _goto_date(cl, -769, 2, 1, "clone 跨年至翌年春播")
		var cl_h: Dictionary = _harvest(cl, "qin_qixi", "qin_qixi_p01")
		var cl_s: Dictionary = _sow(cl, "qin_qixi", "qin_qixi_p01", "millet", 50, false)
		_check("clone 独立推进到翌年2/1、休耕地播粟50亩成功，且无在生作物的 harvest 被拒", cl_go and bool(cl_s.get("ok", false)) and not bool(cl_h.get("ok", false)))
		var clp: Dictionary = _plot(cl, "qin_qixi_p01")
		_check("clone 变更后：p01 growing 粟50亩；原会话仍 fallow 且快照字节不变", str(clp["status"]) == "growing" and int(clp["sown_area_mu"]) == 50 and _canon(s.snapshot()) == sc)
		_check("clone 的时钟/状态不泄漏回原会话", int(s.clock_snapshot()["year"]) == -770 and int(s.clock_snapshot()["month"]) == 8 and int(s.clock_snapshot()["day"]) == 1 and int(cl.clock_snapshot()["year"]) == -769 and int(cl.clock_snapshot()["month"]) == 2 and int(cl.clock_snapshot()["day"]) == 1)
	# create_v2 入口校验
	var bad_clock: Dictionary = _clock.duplicate(true)
	bad_clock["start_year"] = -769
	var bad_clock_res: Dictionary = EconomySession.create_v2(42, bad_clock, _reg_doc, "QIN", _tables)
	_check("create_v2 非标准开局年 -769 被拒", not bool(bad_clock_res.get("ok", false)) and str(bad_clock_res.get("error", "")).contains("UNSUPPORTED_START_CLOCK"), str(bad_clock_res))
	var bad_clock2: Dictionary = _clock.duplicate(true)
	bad_clock2["start_month"] = 2
	var bad_clock2_res: Dictionary = EconomySession.create_v2(42, bad_clock2, _reg_doc, "QIN", _tables)
	_check("create_v2 非正月开局 start_month=2 被拒", not bool(bad_clock2_res.get("ok", false)) and str(bad_clock2_res.get("error", "")).contains("UNSUPPORTED_START_CLOCK"), str(bad_clock2_res))
	_check("create_v2 用 v1 旧表被拒", not bool(EconomySession.create_v2(42, _clock, _reg_doc, "QIN", _v1_tables).get("ok", false)))
	# v1 路径兼容
	var v1r: Dictionary = EconomySession.create(42, _clock, _reg_doc, "QIN", _v1_tables)
	_check_ok("v1 EconomySession.create 仍成功", v1r)
	if bool(v1r.get("ok", false)):
		var v1s: RefCounted = v1r["session"]
		var v1snap: Dictionary = v1s.snapshot()
		_check("v1 快照外层版本=1、经济版本=1、无 plots", int(v1snap["w3_schema_version"]) == 1 and int(v1snap["economy"]["w3_economy_schema_version"]) == 1 and not (v1snap["economy"]["state"]["regions"]["qin_qixi"] as Dictionary).has("plots"))
		var v1back: Dictionary = EconomySession.from_snapshot(v1snap, _reg_doc, _v1_tables)
		_check("v1 快照可恢复且字节一致（旧行为不回归）", bool(v1back.get("ok", false)) and _canon(v1back["session"].snapshot()) == _canon(v1snap), str(v1back.get("error", "")))
		var v1wrong: Dictionary = EconomySession.from_snapshot(v1snap, _reg_doc, _tables)
		_check("v1 快照不能拿 v2 新表恢复（版本不匹配）", not bool(v1wrong.get("ok", false)))
	var v2wrong: Dictionary = EconomySession.from_snapshot(snap, _reg_doc, _v1_tables)
	_check("v2 快照不能拿 v1 缺表恢复", not bool(v2wrong.get("ok", false)))
	# ---------- 篡改快照：应从 EconomySession.from_snapshot 被拒
	var east: String = "economy"
	var st: Dictionary = (snap[east]["state"] as Dictionary)
	var t: Dictionary
	t = snap.duplicate(true); t["w3_schema_version"] = 3
	_reject_snapshot("外层版本3", t)
	t = snap.duplicate(true); t[east]["w3_economy_schema_version"] = 1
	_reject_snapshot("经济版本改成1", t)
	t = snap.duplicate(true); t[east]["table_hash"] = "0".repeat(64)
	_reject_snapshot("表哈希改0", t)
	t = snap.duplicate(true); t[east]["state"]["active_nation_id"] = "JIN"
	_reject_snapshot("active_nation改为JIN（与W1不符）", t)
	t = snap.duplicate(true); t[east]["state"]["regions"].erase("qin_weibei")
	_reject_snapshot("少一个地区", t)
	t = snap.duplicate(true); t[east]["state"]["regions"]["qin_qixi"]["plots"].pop_back()
	_reject_snapshot("少一块地", t)
	t = snap.duplicate(true); t[east]["state"]["regions"]["qin_qixi"]["plots"].reverse()
	_reject_snapshot("plots 顺序颠倒", t)
	t = snap.duplicate(true); t[east]["state"]["regions"]["qin_qixi"]["plots"][0]["id"] = "fake_plot"
	_reject_snapshot("plot id 被改名", t)
	t = snap.duplicate(true); t[east]["state"]["regions"]["qin_qixi"]["plots"][0]["area_mu"] = 999
	_reject_snapshot("plot 面积被改", t)
	t = snap.duplicate(true); t[east]["state"]["regions"]["qin_qixi"]["plots"][0]["cultivable"] = false
	_reject_snapshot("plot cultivable 被改", t)
	t = snap.duplicate(true); t[east]["state"]["regions"]["qin_qixi"]["plots"][0]["kind"] = "paddy"
	_reject_snapshot("plot kind 被改", t)
	t = snap.duplicate(true); t[east]["state"]["regions"]["qin_qixi"]["plots"][0]["status"] = "idle"
	_reject_snapshot("已休耕地被改 idle（重放不符）", t)
	t = snap.duplicate(true); t[east]["state"]["regions"]["qin_qixi"]["plots"][0]["fertility"] = 81
	_reject_snapshot("地力被改高1（重放不符）", t)
	t = snap.duplicate(true); t[east]["state"]["regions"]["qin_qixi"]["plots"][0]["same_crop_streak"] = 3
	_reject_snapshot("休耕地 streak 被改", t)
	t = snap.duplicate(true); t[east]["state"]["regions"]["qin_qixi"]["plots"][0]["fallow_since_abs_day"] = Agronomy.abs_day(-770, 7, 2)
	_reject_snapshot("fallow_since 被挪后一天", t)
	t = snap.duplicate(true); t[east]["state"]["regions"]["qin_qixi"]["plots"][0]["growth_stage"] = "mature"
	_reject_snapshot("plot 含派生字段 growth_stage", t)
	t = snap.duplicate(true); t[east]["state"]["regions"]["qin_qixi"]["seed_store"]["millet"] += 1
	_reject_snapshot("种子库被加1", t)
	t = snap.duplicate(true); t[east]["state"]["regions"]["qin_qixi"]["seed_store"].erase("hemp")
	_reject_snapshot("种子库少 hemp", t)
	t = snap.duplicate(true); t[east]["state"]["regions"]["qin_qixi"]["seed_store"]["rice"] = -1
	_reject_snapshot("种子库负值", t)
	t = snap.duplicate(true); t[east]["state"]["regions"]["qin_qixi"]["byproducts"]["fiber_units"] = -1
	_reject_snapshot("byproducts 负值", t)
	t = snap.duplicate(true); t[east]["state"]["regions"]["qin_qixi"]["byproducts"]["grain_units"] = 0
	_reject_snapshot("byproducts 多出 grain_units", t)
	t = snap.duplicate(true); t[east]["next_fact_id"] = int(t[east]["next_fact_id"]) + 1
	_reject_snapshot("next_fact_id 与账本不符", t)
	t = snap.duplicate(true); t[east]["idempotency_keys"]["fallow_recovery|QIN|-770|7"] = false
	_reject_snapshot("幂等键值改 false", t)
	t = snap.duplicate(true); t[east]["idempotency_keys"]["evil|QIN|1|2"] = true
	_reject_snapshot("未知幂等键格式", t)
	t = snap.duplicate(true); t[east]["idempotency_keys"]["fallow_recovery|QIN|-770|8"] = true
	_reject_snapshot("尚未结算的当月8月休耕幂等键", t)
	t = snap.duplicate(true); t[east]["idempotency_keys"].erase("fallow_recovery|QIN|-770|7")
	_reject_snapshot("删除已有休耕幂等键", t)
	t = snap.duplicate(true); t[east]["idempotency_keys"]["fallow_recovery|JIN|-770|7"] = true
	_reject_snapshot("异国休耕幂等键", t)
	t = snap.duplicate(true); t[east]["idempotency_keys"]["fallow_recovery|QIN|-770|07"] = true
	_reject_snapshot("幂等键月份带前导零（非规范键）", t)
	t = snap.duplicate(true); t[east]["idempotency_keys"]["fallow_recovery|QIN|-770|+7"] = true
	_reject_snapshot("幂等键月份带正号（非规范键）", t)
	t = snap.duplicate(true)
	for i in range(t[east]["ledger"].size()):
		if str(t[east]["ledger"][i].get("kind", "")) == "harvest":
			t[east]["ledger"][i]["output_breakdown"]["output_units"] = int(t[east]["ledger"][i]["output_breakdown"]["output_units"]) + 1
			break
	_reject_snapshot("harvest 事实 output_units 被改+1", t)
	t = snap.duplicate(true)
	for i in range(t[east]["ledger"].size()):
		if str(t[east]["ledger"][i].get("kind", "")) == "harvest":
			# 重算本应 soil5/raw79/after79；联动改写为 soil6/raw78/after78 仍满足形状闭合，但违背农艺表重放。
			t[east]["ledger"][i]["fertility_breakdown"]["soil_cost_points"] = 6
			t[east]["ledger"][i]["fertility_breakdown"]["raw_after"] = 78
			t[east]["ledger"][i]["fertility_breakdown"]["after"] = 78
			break
	_reject_snapshot("harvest 事实地力结果被联动改低（重放不符）", t)
	t = snap.duplicate(true); t[east]["ledger"].pop_back()
	_reject_snapshot("账本删最后一条（重放/游标不符）", t)
	t = snap.duplicate(true); t[east]["ledger"].append(t[east]["ledger"][t[east]["ledger"].size() - 1].duplicate(true))
	_reject_snapshot("账本重复末条", t)
	t = snap.duplicate(true); t[east]["next_request_id"] = 0
	_reject_snapshot("next_request_id 被改为 0（非正整数）", t)


func _test_review_regressions() -> void:
	# TR-01：无参只读查询必须跟随 W1 真实时钟“年月日”，而不是固定当月1日。
	var q: RefCounted = _new("QIN")["session"]
	_goto_date(q, -770, 5, 9, "TR-01 成熟前一日")
	var q_plot_before: Dictionary = q.get_plot("qin_qixi_p02")
	_check("TR-01：5/9 无参 get_plot 冬麦未熟（提前1日，stage filling，days_to=1）", bool(q_plot_before.get("ok", false)) and str(q_plot_before["plot"]["growth_stage"]) == "filling" and not bool(q_plot_before["plot"]["is_mature"]) and int(q_plot_before["plot"]["days_to_expected_harvest"]) == 1, str(q_plot_before.get("plot", {})))
	_check("TR-01：5/10 到成熟日", _goto_date(q, -770, 5, 10, "TR-01 成熟日"))
	var qp: Dictionary = q.get_plot("qin_qixi_p02")
	_check("TR-01：成熟日无参 get_plot 返回 mature/true/0", bool(qp.get("ok", false)) and str(qp["plot"]["growth_stage"]) == "mature" and bool(qp["plot"]["is_mature"]) and int(qp["plot"]["days_to_expected_harvest"]) == 0, str(qp.get("plot", {})))
	var qlist: Dictionary = q.list_region_plots("qin_qixi")
	var qlist_p02: Dictionary = {}
	if bool(qlist.get("ok", false)):
		for lp in qlist["plots"]:
			if str(lp["id"]) == "qin_qixi_p02":
				qlist_p02 = lp
	_check("TR-01：成熟日无参 list_region_plots 同报 mature/true/0", not qlist_p02.is_empty() and str(qlist_p02["growth_stage"]) == "mature" and bool(qlist_p02["is_mature"]) and int(qlist_p02["days_to_expected_harvest"]) == 0, str(qlist_p02))
	_check("TR-01：5/12 到达成熟后第2日", _goto_date(q, -770, 5, 12, "TR-01 月中"))
	var qp12: Dictionary = q.get_plot("qin_qixi_p02")
	_check("TR-01：5/12 无参查询保持 mature/true/0（不因月初占位回退）", bool(qp12.get("ok", false)) and str(qp12["plot"]["growth_stage"]) == "mature" and bool(qp12["plot"]["is_mature"]) and int(qp12["plot"]["days_to_expected_harvest"]) == 0, str(qp12.get("plot", {})))
	var qlist12: Dictionary = q.list_region_plots("qin_qixi")
	var qlist12_p02: Dictionary = {}
	if bool(qlist12.get("ok", false)):
		for lp2 in qlist12["plots"]:
			if str(lp2["id"]) == "qin_qixi_p02":
				qlist12_p02 = lp2
	_check("TR-01：5/12 无参 list_region_plots 同样按真实日", not qlist12_p02.is_empty() and str(qlist12_p02["growth_stage"]) == "mature" and bool(qlist12_p02["is_mature"]) and int(qlist12_p02["days_to_expected_harvest"]) == 0, str(qlist12_p02))
	var qp_explicit: Dictionary = q.get_plot("qin_qixi_p02", Agronomy.abs_day(-770, 5, 9))
	_check("TR-01：显式 today_abs_value 仍可覆写查询日期（5/9→未熟1天）", bool(qp_explicit.get("ok", false)) and not bool(qp_explicit["plot"]["is_mature"]) and int(qp_explicit["plot"]["days_to_expected_harvest"]) == 1, str(qp_explicit.get("plot", {})))
	# TR-02 / TR-03：已闭账月份的 fallow_recovery 既不能缺失，也不能同月同地块重复。
	var r: RefCounted = _new("QIN")["session"]
	var r_run: Dictionary = r.run_days(30)
	_check_ok("TR-02 前置：QIN 推进30天到 -770-02-01", r_run)
	var rsnap: Dictionary = r.snapshot()
	var re: Dictionary = rsnap["economy"]
	var recs: Array = _facts(r, "fallow_recovery")
	_check("TR-02 前置：1月结算仅1条 fallow_recovery（渭北 p02 52→54）", recs.size() == 1 and str(recs[0]["plot_id"]) == "qin_weibei_p02" and int(recs[0]["fertility_before"]) == 52 and int(recs[0]["recovery_points"]) == 2 and int(recs[0]["fertility_after"]) == 54, str(recs))
	_check("TR-02 前置：合法快照可从 v2 恢复", bool(EconomySession.from_snapshot_v2(rsnap, _reg_doc, _tables).get("ok", false)))
	# 攻击 A：删掉恢复事实、回退肥力与 next_fact_id，但保留闭账幂等键。
	var ta: Dictionary = rsnap.duplicate(true)
	var ea: Dictionary = ta["economy"]
	ea["ledger"] = []
	ea["next_fact_id"] = 1
	ea["state"]["regions"]["qin_weibei"]["plots"][1]["fertility"] = 52
	_check("TR-02 篡改夹具：键仍为 true、事实删空、肥力回退52、游标1", bool(ea["idempotency_keys"].has("fallow_recovery|QIN|-770|1")) and (ea["ledger"] as Array).is_empty() and int(ea["state"]["regions"]["qin_weibei"]["plots"][1]["fertility"]) == 52 and int(ea["next_fact_id"]) == 1)
	var tra: Dictionary = EconomySession.from_snapshot_v2(ta, _reg_doc, _tables)
	_check("TR-02：删事实+回退状态但保留闭账键被拒", not bool(tra.get("ok", false)) and str(tra.get("error", "")).contains("fallow_recovery"), str(tra))
	# 攻击 B：只删事实保留状态/游标；必须拒绝。
	var tb: Dictionary = rsnap.duplicate(true)
	tb["economy"]["ledger"] = []
	var trb: Dictionary = EconomySession.from_snapshot_v2(tb, _reg_doc, _tables)
	_check("TR-02：只删恢复事实被拒", not bool(trb.get("ok", false)), str(trb))
	# 攻击 C：重复同月同地块恢复事实，state 肥力同步抬到56、游标+1，一条幂等键。
	var tc: Dictionary = rsnap.duplicate(true)
	var ec: Dictionary = tc["economy"]
	var f2: Dictionary = recs[0].duplicate(true)
	f2["fact_id"] = 2
	f2["fertility_before"] = 54
	f2["recovery_points"] = 2
	f2["fertility_after"] = 56
	f2["same_crop_streak_before"] = 0
	f2["same_crop_streak_after"] = 0
	ec["ledger"].append(f2)
	ec["next_fact_id"] = 3
	ec["state"]["regions"]["qin_weibei"]["plots"][1]["fertility"] = 56
	var trc: Dictionary = EconomySession.from_snapshot_v2(tc, _reg_doc, _tables)
	_check("TR-03：同月同地块重复恢复并同步加肥到56被拒（重复）", not bool(trc.get("ok", false)) and str(trc.get("error", "")).contains("重复"), str(trc))
	# 攻击 D：重复事实但状态只吸收第一次，仍必须拒绝。
	var td: Dictionary = tc.duplicate(true)
	td["economy"]["state"]["regions"]["qin_weibei"]["plots"][1]["fertility"] = 54
	var trd: Dictionary = EconomySession.from_snapshot_v2(td, _reg_doc, _tables)
	_check("TR-03：重复恢复事实但状态只加一次也被拒", not bool(trd.get("ok", false)), str(trd))
	# TR-05：地力极限 0/1/99/100 的原始值、夹取，以及部分亩实收。
	var cwheat: Dictionary = Agronomy.crop_by_id(_tables, "wheat")
	var csoy: Dictionary = Agronomy.crop_by_id(_tables, "soybean")
	for f in [0, 1]:
		var flo: Dictionary = Agronomy.fertility_breakdown(f, 100, 100, cwheat, "wheat", 1)
		_check("TR-05 肥力%d 连作麦整块：耗4+连作1、raw=%d→after0、夹取+%d" % [f, f - 5, 5 - f], int(flo["soil_cost_points"]) == 4 and int(flo["cont_penalty_points"]) == 1 and int(flo["raw_after"]) == f - 5 and int(flo["after"]) == 0 and int(flo["clamp_adjustment_points"]) == 5 - f, str(flo))
	for fhi in [99, 100]:
		var fhi_out: Dictionary = Agronomy.fertility_breakdown(fhi, 100, 100, csoy, "", 0)
		_check("TR-05 肥力%d 整块菽：raw=%d→after100、夹取%d" % [fhi, fhi + 3, -(fhi - 97)], int(fhi_out["raw_after"]) == fhi + 3 and int(fhi_out["after"]) == 100 and int(fhi_out["clamp_adjustment_points"]) == -(fhi - 97), str(fhi_out))
	for flim in [0, 1]:
		var low_t: Dictionary = _set_initial_plot(_tables, "qin_qixi_p01", {"fertility": flim, "last_crop_id": "", "same_crop_streak": 0})
		var sl: RefCounted = _new("QIN", low_t)["session"]
		_check("TR-05 肥力%d 收获推进到2/1" % flim, _goto_date(sl, -770, 2, 1, "TR-05 肥力%d" % flim))
		var rsl: Dictionary = _sow(sl, "qin_qixi", "qin_qixi_p01", "millet", -1, false)
		_check_ok("TR-05 肥力%d 播粟成功（不因低肥力被拒）" % flim, rsl)
		_check("TR-05 肥力%d 推进到7/1" % flim, _goto_date(sl, -770, 7, 1, "TR-05 肥力%d 收" % flim))
		var rhl: Dictionary = _harvest(sl, "qin_qixi", "qin_qixi_p01")
		_check_ok("TR-05 肥力%d 收获成功" % flim, rhl)
		var fbl: Dictionary = rhl.get("facts", [])[0].get("fertility_breakdown", {}) if (rhl.get("facts", []) as Array).size() > 0 else {}
		_check("TR-05 肥力%d 实收事实：raw=%d→after0、夹取+%d、地块肥力0" % [flim, flim - 5, 5 - flim],
			int(fbl.get("before", -1)) == flim and int(fbl.get("soil_cost_points", -1)) == 5 and int(fbl.get("raw_after", 999)) == flim - 5 and int(fbl.get("after", -1)) == 0 and int(fbl.get("clamp_adjustment_points", 0)) == 5 - flim and int(_plot(sl, "qin_qixi_p01")["fertility"]) == 0,
			str(fbl))
	for fhi2 in [99, 100]:
		var high_t: Dictionary = _set_initial_plot(_tables, "qin_qixi_p01", {"fertility": fhi2, "last_crop_id": "", "same_crop_streak": 0})
		var sh: RefCounted = _new("QIN", high_t)["session"]
		_check("TR-05 肥力%d 收获推进到4/1" % fhi2, _goto_date(sh, -770, 4, 1, "TR-05 高肥%d" % fhi2))
		_check_ok("TR-05 肥力%d 播菽成功" % fhi2, _sow(sh, "qin_qixi", "qin_qixi_p01", "soybean", -1, false))
		_check("TR-05 肥力%d 推进到8/1" % fhi2, _goto_date(sh, -770, 8, 1, "TR-05 高肥%d 收" % fhi2))
		var rhh: Dictionary = _harvest(sh, "qin_qixi", "qin_qixi_p01")
		_check_ok("TR-05 肥力%d 收获成功" % fhi2, rhh)
		var fbh: Dictionary = rhh.get("facts", [])[0].get("fertility_breakdown", {}) if (rhh.get("facts", []) as Array).size() > 0 else {}
		_check("TR-05 肥力%d 实收事实：raw=%d→after100、夹取%d、地块肥力100" % [fhi2, fhi2 + 3, -(fhi2 - 97)],
			int(fbh.get("before", -1)) == fhi2 and int(fbh.get("soil_cost_points", -1)) == 1 and int(fbh.get("legume_gain_points", -1)) == 4 and int(fbh.get("raw_after", 0)) == fhi2 + 3 and int(fbh.get("after", -1)) == 100 and int(fbh.get("clamp_adjustment_points", 0)) == -(fhi2 - 97) and int(_plot(sh, "qin_qixi_p01")["fertility"]) == 100,
			str(fbh))
	# 部分亩（80/160）实际收获：耗地 ceil=3、连作 0（初始前作菽已断茬）、产量按 80 亩。
	var sp: RefCounted = _new("QIN")["session"]
	_check("TR-05 部分亩推进到2/1", _goto_date(sp, -770, 2, 1, "部分亩"))
	var rsp: Dictionary = _sow(sp, "qin_qixi", "qin_qixi_p01", "millet", 80, false)
	_check_ok("TR-05 部分亩播粟80亩成功", rsp)
	_check("TR-05 部分亩推进到7/1", _goto_date(sp, -770, 7, 1, "部分亩收"))
	var rhp: Dictionary = _harvest(sp, "qin_qixi", "qin_qixi_p01")
	_check_ok("TR-05 部分亩收获成功", rhp)
	var fbp: Dictionary = rhp.get("facts", [])[0].get("fertility_breakdown", {}) if (rhp.get("facts", []) as Array).size() > 0 else {}
	var obp: Dictionary = rhp.get("facts", [])[0].get("output_breakdown", {}) if (rhp.get("facts", []) as Array).size() > 0 else {}
	_check("TR-05 部分亩实收：肥力84-3=81（耗地ceil3、无连作）、单产×80亩", int(fbp.get("before", -1)) == 84 and int(fbp.get("soil_cost_points", -1)) == 3 and int(fbp.get("cont_penalty_points", -1)) == 0 and int(fbp.get("raw_after", -1)) == 81 and int(fbp.get("after", -1)) == 81 and int(fbp.get("clamp_adjustment_points", -1)) == 0 and int(obp.get("output_units", 0)) == int(obp.get("potential_output_per_mu", -1)) * 80 and int(_plot(sp, "qin_qixi_p01")["fertility"]) == 81, str(fbp))
	# TR-05：12/30 月末结算已先执行休耕恢复，随后岁末阶段注入失败；两半+经济事实/幂等键/游标必须整体回滚，重试只成功一次。
	var inj: RefCounted = _new("QIN", null, 42, null, {"inject_settlement_failure": true})["session"]
	_check("TR-05 注入失败：推进到 -770-12-30", _goto_date(inj, -770, 12, 30, "岁末注入前"))
	var inj_before: String = _canon(inj.snapshot())
	var inj_clock_before: String = _canon(inj.clock_snapshot())
	var inj_ledger_before: int = (inj.snapshot()["economy"]["ledger"] as Array).size()
	var inj_keys_before: Dictionary = (inj.snapshot()["economy"]["idempotency_keys"] as Dictionary).duplicate(true)
	var dec_before: int = 0
	for f0 in _facts(inj, "fallow_recovery"):
		if int(f0.get("date", {}).get("month", 0)) == 12:
			dec_before += 1
	var ir: Dictionary = inj.run_day()
	var after_fail_snap: String = _canon(inj.snapshot())
	_check("TR-05 岁末注入失败：ok=false、w3_rolled_back=true、错误形态为注入失败", not bool(ir.get("ok", true)) and bool(ir.get("w3_rolled_back", false)) and str(ir.get("error", "")) != "", str(ir))
	_check("TR-05 岁末失败后：规范化快照逐字相等、时钟停 12/30、无12月恢复事实、账本/next_fact_id/幂等键全恢复", after_fail_snap == inj_before and _canon(inj.clock_snapshot()) == inj_clock_before and (inj.snapshot()["economy"]["ledger"] as Array).size() == inj_ledger_before and dec_before == 0 and bool((inj.snapshot()["economy"]["idempotency_keys"] as Dictionary) == inj_keys_before), "dec_before=%d clock=%s" % [dec_before, str(inj.clock_snapshot())])
	var ir2: Dictionary = inj.run_day()
	_check_ok("TR-05 岁末注入只触发一次：重试 run_day 成功", ir2)
	var inj_after: Dictionary = inj.snapshot()
	var dec_after: int = 0
	for f1 in _facts(inj, "fallow_recovery"):
		if int(f1.get("date", {}).get("month", 0)) == 12:
			dec_after += 1
	var inj_keys_after: Dictionary = inj_after["economy"]["idempotency_keys"]
	_check("TR-05 重试成功仅一次：进入 -769-01-01，12月恢复仅1条事实，两条幂等键各=true，快照可恢复", int(inj.clock_snapshot().get("year", 0)) == -769 and int(inj.clock_snapshot().get("month", 0)) == 1 and int(inj.clock_snapshot().get("day", 0)) == 1 and dec_after == 1 and bool(inj_keys_after.get("fallow_recovery|QIN|-770|12", false)) and bool(inj_keys_after.get("year_end_population|QIN|all_regions|-770|12", false)) and bool(EconomySession.from_snapshot_v2(inj_after, _reg_doc, _tables).get("ok", false)), "clock=%s dec=%d keys=%s" % [str(inj.clock_snapshot()), dec_after, str(inj_keys_after.keys())])
	# TR-07：重放中 next_streak 必须先按旧前作/旧 streak 计算再覆盖 last_crop；用“麦(初始连作1)→收后连作2→菽应断茬为1”抓旧写法把菽误算成3。
	var rot: RefCounted = _new("QIN")["session"]
	_check("TR-07 推进到冬麦成熟 5/10", _goto_date(rot, -770, 5, 10, "TR-07 麦收"))
	var rot_w: Dictionary = _harvest(rot, "qin_qixi", "qin_qixi_p02")
	_check_ok("TR-07 收初始冬麦（streak2）", rot_w)
	_check("TR-07 麦收后 p02 idle/last=wheat/streak2", str(_plot(rot, "qin_qixi_p02")["last_crop_id"]) == "wheat" and int(_plot(rot, "qin_qixi_p02")["same_crop_streak"]) == 2)
	var rot_s: Dictionary = _sow(rot, "qin_qixi", "qin_qixi_p02", "soybean", -1, false)
	_check_ok("TR-07 收麦当日接播菽（换茬）", rot_s)
	_check("TR-07 推进到菽成熟 9/7", _goto_abs_date(rot, Agronomy.abs_day(-770, 5, 10) + 120, "TR-07 菽收"))
	var rot_h: Dictionary = _harvest(rot, "qin_qixi", "qin_qixi_p02")
	_check_ok("TR-07 收换茬菽", rot_h)
	var rot_p: Dictionary = _plot(rot, "qin_qixi_p02")
	_check("TR-07 麦→菽后 p02 last=soybean/streak1（不是3）", str(rot_p["last_crop_id"]) == "soybean" and int(rot_p["same_crop_streak"]) == 1, str(rot_p))
	var rot_snap: Dictionary = rot.snapshot()
	var rot_restored: Dictionary = EconomySession.from_snapshot_v2(rot_snap, _reg_doc, _tables)
	_check("TR-07 换茬收获后 v2 快照重放恢复成功", bool(rot_restored.get("ok", false)), str(rot_restored))
	if bool(rot_restored.get("ok", false)):
		_check("TR-07 恢复后规范化快照逐字一致、last=soybean/streak1", _canon(rot_restored["session"].snapshot()) == _canon(rot_snap) and str(rot_restored["session"].get_plot("qin_qixi_p02")["plot"]["same_crop_streak"]) == "1", str(rot_restored["session"].get_plot("qin_qixi_p02")))


func _test_ownership_and_determinism() -> void:
	# v2 W3-01 工日归属接口衔接：真实 plot_id 不再被 CROSS_NATION 拒绝
	var s: RefCounted = _new("QIN")["session"]
	var before: String = _canon(s.snapshot())
	var r1: Dictionary = s.economy_request({"kind": "labor_allocate", "region_id": "qin_qixi", "demands": [{"demander": "大田", "use": "farm_core", "priority": 1, "days_needed": 100, "plot_id": "qin_qixi_p01"}]})
	_check_ok("v2 工日申请绑定真实旱地 plot_id 成功", r1)
	_check("v2 工日 allocation 写入 farm_core=100", bool(r1.get("ok", false)) and int(_region(s, "qin_qixi")["labor_month"]["allocated_by_use"]["farm_core"]) == 100)
	var before_bad: String = _canon(s.snapshot())
	var rb: Dictionary = s.economy_request({"kind": "labor_allocate", "region_id": "qin_weibei", "demands": [{"demander": "错类", "use": "farm_core", "priority": 1, "days_needed": 10, "plot_id": "qin_weibei_p03"}]})
	_expect_reject("v2 工日 farm_core 不能绑定牧场（ASSET_TYPE_MISMATCH）", before_bad, s, rb, "ASSET_TYPE_MISMATCH")
	rb = s.economy_request({"kind": "labor_allocate", "region_id": "qin_qixi", "demands": [{"demander": "异国", "use": "farm_core", "priority": 1, "days_needed": 10, "plot_id": "jin_fenghui_p01"}]})
	_expect_reject("v2 工日 farm_core 不能绑定外国地块（CROSS_NATION_FORBIDDEN）", before_bad, s, rb, "CROSS_NATION_FORBIDDEN")
	rb = s.economy_request({"kind": "labor_allocate", "region_id": "qin_qixi", "demands": [{"demander": "错地区", "use": "farm_core", "priority": 1, "days_needed": 10, "plot_id": "qin_weibei_p01"}]})
	_expect_reject("v2 工日 farm_core 同国不同地区地块被拒 CROSS_NATION_FORBIDDEN", before_bad, s, rb, "CROSS_NATION_FORBIDDEN")
	rb = s.economy_request({"kind": "labor_allocate", "region_id": "qin_qixi", "demands": [{"demander": "非耕", "use": "farm_core", "priority": 1, "days_needed": 10, "plot_id": "qin_qixi_p03"}]})
	_expect_reject("v2 工日 farm_core 不能绑定非耕地（ASSET_TYPE_MISMATCH）", before_bad, s, rb, "ASSET_TYPE_MISMATCH")
	rb = s.economy_request({"kind": "labor_allocate", "region_id": "qin_weibei", "demands": [{"demander": "牧", "use": "pasture_herding", "priority": 3, "days_needed": 50, "plot_id": "qin_weibei_p03"}]})
	_check_ok("v2 工日 pasture_herding 可绑定本地区牧场 plot_id", rb)
	_check("v2 工日 pasture_herding=50 写入", bool(rb.get("ok", false)) and int(_region(s, "qin_weibei")["labor_month"]["allocated_by_use"]["pasture_herding"]) == 50)
	var rb2: Dictionary = s.economy_request({"kind": "labor_allocate", "region_id": "qin_weibei", "demands": [{"demander": "牧错", "use": "pasture_herding", "priority": 3, "days_needed": 50, "plot_id": "qin_weibei_p01"}]})
	_check_err("v2 工日 pasture_herding 绑定旱地被拒 ASSET_TYPE_MISMATCH", rb2, "ASSET_TYPE_MISMATCH")
	var rb3: Dictionary = s.economy_request({"kind": "labor_allocate", "region_id": "qin_qixi", "demands": [{"demander": "空资产旧行为", "use": "farm_core", "priority": 1, "days_needed": 70}]})
	_check_ok("v2 工日 farm_core 不带 plot_id 仍成功（旧 W3-01 申请不回归）", rb3)
	# 失败原子回滚：合法申请后紧接非法申请，合法前项不得部分落入账本
	var sbefore: String = _canon(s.snapshot())
	var mix: Dictionary = s.economy_request({"kind": "labor_allocate", "region_id": "qin_qixi", "demands": [{"demander": "合法前项", "use": "farm_core", "priority": 1, "days_needed": 10, "plot_id": "qin_qixi_p01"}, {"demander": "非法后项", "use": "farm_core", "priority": 1, "days_needed": 10, "plot_id": "jin_fenghui_p01"}]})
	_expect_reject("v2 混合工日申请前合法后非法整笔回滚", sbefore, s, mix, "CROSS_NATION_FORBIDDEN")
	# 失败播种整笔回滚（session checkpoint/restore）
	var fs: RefCounted = _new("QIN")["session"]
	_goto_date(fs, -770, 2, 1, "回滚")
	var fbefore: String = _canon(fs.snapshot())
	var bad_tx: Dictionary = {"kind": "sow", "region_id": "qin_qixi", "plot_id": "qin_qixi_p01", "crop_id": "millet", "area_mu": 9999}
	_expect_reject("失败播种后经济快照/时钟/种子逐字节不变", fbefore, fs, fs.economy_request(bad_tx), "AREA_EXCEEDS_PLOT")
	var good_after: Dictionary = _sow(fs, "qin_qixi", "qin_qixi_p01", "millet", -1, false)
	_check_ok("失败播种后紧接着合法播种成功", good_after)
	_check("失败回滚不污染 next_request_id：仅写入一次合法 sow", _facts(fs, "sow").size() == 1 and _facts(fs, "harvest").size() == 0)
	# 确定性：同种子同操作序列 → 每阶段快照逐字节一致
	var da: RefCounted = _new("QIN", null, 42)["session"]
	var db: RefCounted = _new("QIN", null, 42)["session"]
	_check("确定性：两独立会话初始快照一致，同 table_hash", _canon(da.snapshot()) == _canon(db.snapshot()) and da.table_hash_value() == db.table_hash_value())
	for step in ["goto", "sow", "advance", "harvest"]:
		if step == "goto":
			_goto_date(da, -770, 2, 1, "det A")
			_goto_date(db, -770, 2, 1, "det B")
		elif step == "sow":
			_sow(da, "qin_qixi", "qin_qixi_p01", "millet", 100, false)
			_sow(db, "qin_qixi", "qin_qixi_p01", "millet", 100, false)
		elif step == "advance":
			da.run_days(45)
			db.run_days(45)
		else:
			_goto_date(da, -770, 7, 1, "det A")
			_goto_date(db, -770, 7, 1, "det B")
			_harvest(da, "qin_qixi", "qin_qixi_p01")
			_harvest(db, "qin_qixi", "qin_qixi_p01")
		_check("确定性：%s 后两同种子会话快照逐字节一致" % step, _canon(da.snapshot()) == _canon(db.snapshot()))
	_check("确定性：不同种子只影响 W1 随机流，不影响 W3 农艺初态与播种/收获结果", _plot(da, "qin_qixi_p01")["fertility"] == _plot(db, "qin_qixi_p01")["fertility"] and int(_plot(da, "qin_qixi_p01")["fertility"]) == 80 and int(_region(da, "qin_qixi")["seed_store"]["millet"]) == int(_region(db, "qin_qixi")["seed_store"]["millet"]))
	# 边界守卫：麻纤维累计值达到快照允许最大值时，下一笔收获必须在写入事实/清田前整笔拒绝。
	var hs: RefCounted = _new("QIN")["session"]
	_goto_date(hs, -770, 4, 1, "纤维上限守卫")
	_check_ok("纤维上限守卫：4/1 播麻", _sow(hs, "qin_qixi", "qin_qixi_p01", "hemp", 160, false))
	_goto_date(hs, -770, 7, 11, "纤维上限守卫收获")
	hs._core._state["regions"]["qin_qixi"]["byproducts"]["fiber_units"] = 1000000000
	var hfb: String = _canon(hs.snapshot())
	_expect_reject("麻收获后纤维超 MAX_FACT_VALUE 被拒 BYPRODUCT_LIMIT_EXCEEDED", hfb, hs, _harvest(hs, "qin_qixi", "qin_qixi_p01"), "BYPRODUCT_LIMIT_EXCEEDED")
