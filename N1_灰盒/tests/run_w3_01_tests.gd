extends SceneTree
## W3-01 自动测试：人口/劳力/岁末/事务/快照/回滚/表加载。
## 无头运行：Godot…console.exe --headless --path N1_灰盒 --script res://tests/run_w3_01_tests.gd
## 测试不改 W1/W2 文件、不写存档；受控数据表只在内存深拷贝上修改，不落盘。

const EconomyLoader = preload("res://godot/scripts/economy/economy_loader.gd")
const EconomyCore = preload("res://godot/scripts/economy/economy_core.gd")
const EconomySession = preload("res://godot/scripts/economy/economy_session.gd")
const DataCatalog = preload("res://godot/scripts/core/data_catalog.gd")
const EXPECTED_HASH := "30116b82c0a31bcbc6f6d15a869dd4c93d95987ff653464625140614e55dd159"
const CLASS_IDS := ["farmers", "crafts", "shi", "merchants", "officials", "bonded", "refugees"]
const NATION_REGIONS := {
	"QIN": ["qin_qixi", "qin_weibei"],
	"JIN": ["jin_fenghui", "jin_jinbeiyuan"],
	"QI": ["qi_linzi", "qi_haibin"],
	"CHU": ["chu_jianghan", "chu_yunmeng"],
}
const OTHER_REGION := {"QIN": "qin_weibei", "JIN": "jin_fenghui", "QI": "qi_haibin", "CHU": "chu_yunmeng"}

var _passed: int = 0
var _failed: int = 0
var _base_tables: Dictionary = {}
var _reg_doc: Dictionary = {}
var _clock: Dictionary = {}
var _tr: Dictionary = {}


func _initialize() -> void:
	call_deferred("_run")


func _check(name: String, ok: bool, detail: String = "") -> void:
	if ok:
		_passed += 1
		print("  PASS  %s" % name)
	else:
		_failed += 1
		print("  FAIL  %s%s" % [name, (" — " + detail) if detail != "" else ""])


func _fail_detail(r: Dictionary) -> String:
	return "ok=%s code=%s error=%s message=%s" % [str(r.get("ok", "")), str(r.get("code", "")), str(r.get("error", "")), str(r.get("message", ""))]


func _text(v: Variant) -> String:
	return EconomyLoader.canonical_text(v)


func _new_session(nid: String = "QIN", tables: Variant = null, seed_value: int = 42, clock_cfg: Variant = null, initial_args: Dictionary = {}) -> Dictionary:
	var t: Dictionary = _base_tables if tables == null else tables
	var c: Dictionary = _clock if clock_cfg == null else clock_cfg
	return EconomySession.create(seed_value, c, _reg_doc, nid, t, initial_args)


func _region_state(s: RefCounted, rid: String) -> Dictionary:
	return s.snapshot()["economy"]["state"]["regions"][rid]


func _cohort_state(s: RefCounted, rid: String, cls: String, status: String = "regular") -> Dictionary:
	for c in _region_state(s, rid)["cohorts"]:
		if str(c["class_id"]) == cls and str(c["status"]) == status:
			return c.duplicate(true)
	return {}


func _cohort_pop(c: Dictionary) -> int:
	var n: int = 0
	for age in range(61):
		n += int(c["male_age_counts"][age]) + int(c["female_age_counts"][age])
	return n


func _region_pop(state_region: Dictionary) -> int:
	var n: int = 0
	for c in state_region["cohorts"]:
		n += _cohort_pop(c)
	return n


func _nation_pop(s: RefCounted) -> int:
	var st: Dictionary = s.snapshot()["economy"]["state"]["regions"]
	var n: int = 0
	for rid in st.keys():
		n += _region_pop(st[rid])
	return n


func _all_int_tree(v: Variant) -> bool:
	if typeof(v) == TYPE_DICTIONARY:
		for k in v.keys():
			if not _all_int_tree(v[k]):
				return false
		return true
	if typeof(v) == TYPE_ARRAY:
		for item in v:
			if not _all_int_tree(item):
				return false
		return true
	if typeof(v) == TYPE_FLOAT:
		return is_finite(v) and floor(v) == v
	return true


func _expected_raw(params: Dictionary, reg: Dictionary) -> int:
	var total: int = 0
	var workdays: int = int(params["workdays_per_adult_month"])
	var health: int = int(params["labor_health_bp"])
	var min_age: int = int(params["labor_min_age"])
	var age_bp: Array = params["age_labor_bp"]
	var denied: int = 10000 * 10000 * 10000
	for c in reg["cohorts"]:
		if str(c["status"]) == "hidden" or not (params["labor_eligible_classes"] as Array).has(str(c["class_id"])):
			continue
		for sex in ["male", "female"]:
			var sex_factor: int = int(params["labor_sex_bp"][sex])
			var arr: Array = c[sex + "_age_counts"]
			for age in range(min_age, 61):
				var per: int = (workdays * int(age_bp[age]) * sex_factor * health) / denied
				total += int(arr[age]) * per
	return total


func _expected_labor(params: Dictionary, reg: Dictionary, year: int, month: int) -> Dictionary:
	var raw: int = _expected_raw(params, reg)
	var season: int = int(params["season_bp_by_month"][month - 1])
	var available: int = (raw * season) / 10000
	var domestic: int = (available * int(params["domestic_bp"])) / 10000
	return {"year": year, "month": month, "raw_days": raw, "available_days": available, "domestic": domestic, "remaining_days": available - domestic}


# ============================================================ controlled table helpers
func _zeroed_tables() -> Dictionary:
	var t: Dictionary = _base_tables.duplicate(true)
	var p: Dictionary = t["population_params"]
	for sex in ["male", "female"]:
		for age in range(61):
			p["mortality_bp_by_sex"][sex][age] = 0
	for cls in p["class_ids"]:
		p["fertility_bp_by_class"][cls] = 0
	for reg in t["regions"]["regions"]:
		for c in reg["cohorts"]:
			c["households"] = 0
			for age in range(61):
				c["male_age_counts"][age] = 0
				c["female_age_counts"][age] = 0
	return t


func _meta_region(tables: Dictionary, rid: String) -> Dictionary:
	for reg in tables["regions"]["regions"]:
		if str(reg["id"]) == rid:
			return reg
	return {}


func _meta_cohort(tables: Dictionary, rid: String, cls: String, status: String = "regular") -> Dictionary:
	var reg: Dictionary = _meta_region(tables, rid)
	for c in reg["cohorts"]:
		if str(c["class_id"]) == cls and str(c["status"]) == status:
			return c
	return {}


func _add_people(tables: Dictionary, rid: String, cls: String, sex: String, age: int, count: int, status: String = "regular", households: int = -1) -> void:
	var reg: Dictionary = _meta_region(tables, rid)
	var target: Dictionary = {}
	for c in reg["cohorts"]:
		if str(c["class_id"]) == cls and str(c["status"]) == status:
			target = c
			break
	if target.is_empty():
		var male: Array = []
		var female: Array = []
		for _i in range(61):
			male.append(0)
			female.append(0)
		target = {"class_id": cls, "status": status, "households": 0, "male_age_counts": male, "female_age_counts": female}
		reg["cohorts"].append(target)
	target[sex + "_age_counts"][age] = int(target[sex + "_age_counts"][age]) + count
	if households >= 0:
		target["households"] = households
	elif int(target["households"]) == 0 and _cohort_pop(target) > 0:
		target["households"] = 1


func _find_demand(demands: Array, use: String, demander: String = "") -> Dictionary:
	for d in demands:
		if str(d["use"]) == use and (demander == "" or str(d["demander"]) == demander):
			return d
	return {}


func _find_fact(facts: Array, kind: String, extra_key: String = "", extra_val: String = "") -> Array:
	var out: Array = []
	for f in facts:
		if str(f["kind"]) != kind:
			continue
		if extra_key != "" and str(f.get(extra_key, "")) != extra_val:
			continue
		out.append(f)
	return out


func _ledger_index(snapshot: Dictionary, request_id: int) -> int:
	var led: Array = snapshot["economy"]["ledger"]
	for i in range(led.size()):
		if str(led[i]["kind"]) == "labor_allocation" and int(led[i]["request_id"]) == request_id:
			return i
	return -1


# ============================================================ runner
func _run() -> void:
	print("== W3-01 tests ==")
	var cfg_res: Dictionary = DataCatalog.load_clock_config()
	var reg_res: Dictionary = DataCatalog.load_state_registry()
	_check("DataCatalog 读取时钟/registry", bool(cfg_res.get("ok", false)) and bool(reg_res.get("ok", false)))
	_reg_doc = reg_res["data"]
	_clock = cfg_res["data"]
	_tr = EconomyLoader.load_tables()
	_check("W3 表加载成功", bool(_tr.get("ok", false)), _fail_detail(_tr))
	if not bool(_tr.get("ok", false)):
		_finish()
		return
	_base_tables = _tr["tables"]
	_check("表哈希与契约一致", str(_tr.get("table_hash", "")) == EXPECTED_HASH, str(_tr.get("table_hash", "")))
	_test_loader()
	_test_initial_and_labor()
	_test_age_boundaries()
	_test_births_and_deaths_carry()
	_test_death_carry_boundary_merge()
	_test_labor_allocation()
	_test_transfers()
	_test_hidden()
	_test_year_end_and_rollback()
	_test_snapshots()
	_test_qa_regressions()
	_test_qa5_regressions()
	_test_qa6_regressions()
	_finish()


func _finish() -> void:
	print("W3-01 TESTS passed=%d failed=%d" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)


# ============================================================ 1. loader / schema
func _test_loader() -> void:
	print("-- loader")
	var p: Dictionary = _base_tables["population_params"]
	_check("整数规范化：工日/参数为 int", typeof(p["workdays_per_adult_month"]) == TYPE_INT and typeof(p["labor_min_age"]) == TYPE_INT)
	_check("规范表全部为整数值", _all_int_tree(_base_tables))
	_check("age_labor_bp[12]==0 且 13..15 表定", int(p["age_labor_bp"][12]) == 0 and int(p["age_labor_bp"][13]) == 1500 and int(p["age_labor_bp"][15]) == 3500)
	_check("age_labor_bp[16..59]==10000", int(p["age_labor_bp"][16]) == 10000 and int(p["age_labor_bp"][59]) == 10000 and int(p["age_labor_bp"][60]) == 5000)
	# 重排原始输入后哈希不变
	var rev: Dictionary = _tr["tables"].duplicate(true)
	(rev["regions"]["regions"] as Array).reverse()
	for reg in rev["regions"]["regions"]:
		(reg["cohorts"] as Array).reverse()
	var rev_res: Dictionary = EconomyLoader.validate_tables(rev)
	_check("区域/cohorts 顺序无关且哈希稳定", bool(rev_res.get("ok", false)) and str(rev_res.get("table_hash", "")) == EXPECTED_HASH, _fail_detail(rev_res))
	# 整数写成 float 仍归一
	var fl: Dictionary = _tr["tables"].duplicate(true)
	fl["population_params"]["workdays_per_adult_month"] = 30.0
	var fl_res: Dictionary = EconomyLoader.validate_tables(fl)
	_check("整数浮点归一后哈希稳定", bool(fl_res.get("ok", false)) and str(fl_res.get("table_hash", "")) == EXPECTED_HASH, _fail_detail(fl_res))
	# 负向：缺字段、非整数、跨表口径、重复、0 人口 households
	var bad: Dictionary = _base_tables.duplicate(true)
	bad["population_params"].erase("workdays_per_adult_month")
	_check("loader 拒绝缺参数", not bool(EconomyLoader.validate_tables(bad).get("ok", false)))
	bad = _base_tables.duplicate(true)
	bad["population_params"]["workdays_per_adult_month"] = 30.5
	_check("loader 拒绝非整数参数", not bool(EconomyLoader.validate_tables(bad).get("ok", false)))
	bad = _base_tables.duplicate(true)
	bad["population_params"]["age_labor_bp"][15] = 9999
	_check("loader 拒绝年龄折算悖表", not bool(EconomyLoader.validate_tables(bad).get("ok", false)))
	bad = _base_tables.duplicate(true)
	bad["population_params"]["labor_use_priority_allowed"]["farm_core"] = [2]
	_check("loader 拒绝错配优先级", not bool(EconomyLoader.validate_tables(bad).get("ok", false)))
	bad = _base_tables.duplicate(true)
	(bad["regions"]["regions"] as Array).append((bad["regions"]["regions"][0] as Dictionary).duplicate(true))
	_check("loader 拒绝重复地区", not bool(EconomyLoader.validate_tables(bad).get("ok", false)))
	bad = _base_tables.duplicate(true)
	var r0: Dictionary = bad["regions"]["regions"][0]
	(r0["cohorts"] as Array).append((r0["cohorts"][0] as Dictionary).duplicate(true))
	_check("loader 拒绝重复 cohort", not bool(EconomyLoader.validate_tables(bad).get("ok", false)))
	bad = _base_tables.duplicate(true)
	var zc: Dictionary = bad["regions"]["regions"][0]["cohorts"][0]
	for age in range(61):
		zc["male_age_counts"][age] = 0
		zc["female_age_counts"][age] = 0
	zc["households"] = 1
	_check("loader 拒绝 0 人口 households>0", not bool(EconomyLoader.validate_tables(bad).get("ok", false)))
	bad = _base_tables.duplicate(true)
	var reg_b: Dictionary = bad["regions"]["regions"][0]
	var kept: Array = []
	for c in reg_b["cohorts"]:
		if str(c["class_id"]) != "shi":
			kept.append(c)
	reg_b["cohorts"] = kept
	_check("loader 拒绝缺阶层", not bool(EconomyLoader.validate_tables(bad).get("ok", false)))


# ============================================================ 2. initial state + labor formula
func _test_initial_and_labor() -> void:
	print("-- initial state / labor formula")
	var expected_totals := {"QIN": 9648, "JIN": 10331, "QI": 9431, "CHU": 9076}
	for nid in ["QIN", "JIN", "QI", "CHU"]:
		var cr: Dictionary = _new_session(nid)
		_check("%s 会话创建" % nid, bool(cr.get("ok", false)), _fail_detail(cr))
		if not bool(cr.get("ok", false)):
			continue
		var s: RefCounted = cr["session"]
		var snap: Dictionary = s.snapshot()
		_check("%s 只含激活国 2 地区" % nid, str(snap["economy"]["state"]["active_nation_id"]) == nid and snap["economy"]["state"]["regions"].keys().size() == 2)
		_check("%s 总人口与表一致" % nid, _nation_pop(s) == int(expected_totals[nid]), "%d vs %d" % [_nation_pop(s), int(expected_totals[nid])])
		_check("%s W1 rules 快照仍为九键 v1" % nid, snap["rules"].keys().size() == 9 and int(snap["rules"]["schema_version"]) == 1 and not snap["rules"].has("economy"))
		var all_ok: bool = true
		var sample: String = ""
		for rid in NATION_REGIONS[nid]:
			var res: Dictionary = s.preview_labor(rid)
			var l: Dictionary = res.get("labor", {})
			var tparams: Dictionary = _base_tables["population_params"]
			var regmeta: Dictionary = _meta_region(_base_tables, rid)
			var exp: Dictionary = _expected_labor(tparams, regmeta, -770, 1)
			var ok_l: bool = bool(res.get("ok", false)) and int(l["year"]) == -770 and int(l["month"]) == 1 \
				and int(l["raw_days"]) == int(exp["raw_days"]) and int(l["available_days"]) == int(exp["available_days"]) \
				and int(l["allocated_by_use"]["domestic"]) == int(exp["domestic"]) and int(l["remaining_days"]) == int(exp["remaining_days"]) \
				and int(l["available_days"]) == int(l["allocated_by_use"]["domestic"]) + int(l["remaining_days"])
			if not ok_l:
				all_ok = false
				sample = "%s expected=%s actual=%s" % [rid, str(exp), str(l)]
			if rid == NATION_REGIONS[nid][0]:
				_check("%s 非农配额按表且仅备忘" % nid, _text(l["non_agri_placeholder_days"]) == _text(tparams["non_agri_quota_days_by_nation"][nid]))
		_check("%s 两国初始工日与独立公式一致" % nid, all_ok, sample)
		if nid == "QIN":
			var q: Dictionary = s.preview_labor("qin_qixi")["labor"]
			_check("QIN 秦西隅初值（隐户不计劳）: raw=53406 available=48065 domestic=4806 remaining=43259", int(q["raw_days"]) == 53406 and int(q["available_days"]) == 48065 and int(q["allocated_by_use"]["domestic"]) == 4806 and int(q["remaining_days"]) == 43259, str(q))
			_check("QIN 非农备忘=160/65/28/48/130", int(q["non_agri_placeholder_days"]["crafts"]) == 160 and int(q["non_agri_placeholder_days"]["merchants"]) == 65 and int(q["non_agri_placeholder_days"]["shi"]) == 28 and int(q["non_agri_placeholder_days"]["officials"]) == 48 and int(q["non_agri_placeholder_days"]["military"]) == 130)
			_check("跨激活国 preview 拒绝", str(s.preview_labor("jin_fenghui").get("code", "")) == "CROSS_NATION_FORBIDDEN")
			_check("未知地区 preview 拒绝", str(s.preview_labor("no_such_region").get("code", "")) == "UNKNOWN_REGION")
	# 0 人口地区创建
	var zt: Dictionary = _zeroed_tables()
	_add_people(zt, "qin_qixi", "farmers", "male", 20, 1)
	var zc: Dictionary = _new_session("QIN", zt)
	_check("含 0 人口地区的表可创建", bool(zc.get("ok", false)), _fail_detail(zc))
	if bool(zc.get("ok", false)):
		var z: RefCounted = zc["session"]
		var lz: Dictionary = z.preview_labor("qin_weibei")["labor"]
		_check("0 人口地区工日全 0 且合法", int(lz["raw_days"]) == 0 and int(lz["available_days"]) == 0 and int(lz["remaining_days"]) == 0 and int(lz["allocated_by_use"]["domestic"]) == 0 and (lz["demands"] as Array).is_empty())
		var sz: Dictionary = z.snapshot()
		var rz: Dictionary = EconomySession.from_snapshot(sz, _reg_doc, zt)
		_check("0 人口地区快照可往返", bool(rz.get("ok", false)), _fail_detail(rz))
	# 全 0 国
	var zt2: Dictionary = _zeroed_tables()
	var z0: Dictionary = _new_session("QIN", zt2)
	_check("全 0 人口表亦可创建且工日为 0", bool(z0.get("ok", false)) and int(z0["session"].preview_labor("qin_qixi")["labor"]["available_days"]) == 0, _fail_detail(z0))
	# 创建参数错误
	var bad_n: Dictionary = _new_session("XX")
	_check("未知国家创建拒绝", not bool(bad_n.get("ok", false)))


# ============================================================ 3. age boundaries
func _test_age_boundaries() -> void:
	print("-- age/labor boundaries")
	var t: Dictionary = _zeroed_tables()
	_add_people(t, "qin_qixi", "farmers", "male", 11, 5)
	_add_people(t, "qin_qixi", "farmers", "male", 12, 1)
	_add_people(t, "qin_qixi", "farmers", "male", 13, 1)
	_add_people(t, "qin_qixi", "farmers", "male", 15, 1)
	_add_people(t, "qin_qixi", "farmers", "male", 16, 1)
	_add_people(t, "qin_qixi", "farmers", "male", 59, 1)
	_add_people(t, "qin_qixi", "farmers", "male", 60, 1)
	_add_people(t, "qin_qixi", "farmers", "female", 16, 1)
	_add_people(t, "qin_qixi", "farmers", "female", 59, 1)
	var cr: Dictionary = _new_session("QIN", t)
	_check("受控表创建", bool(cr.get("ok", false)), _fail_detail(cr))
	if not bool(cr.get("ok", false)):
		return
	var s: RefCounted = cr["session"]
	var l: Dictionary = s.preview_labor("qin_qixi")["labor"]
	# 手工：男13=4, 男15=10, 男16=30, 男59=30, 男60=15, 女16=24, 女59=24 => 137；0-11与12岁=0
	_check("0–12 岁不计劳（含 5 名 11 岁和 1 名 12 岁）", int(l["raw_days"]) == 137, str(l))
	_check("1 月工日：raw137→available123→domestic12→remaining111", int(l["available_days"]) == 123 and int(l["allocated_by_use"]["domestic"]) == 12 and int(l["remaining_days"]) == 111)
	var r360: Dictionary = s.run_days(360)
	_check("无死亡/出生表运行 360 日成功", bool(r360.get("ok", false)) and int(r360["years_finished"]) == 1 and int(r360["clock"]["year"]) == -769 and int(r360["clock"]["month"]) == 1 and int(r360["clock"]["day"]) == 1, str(r360))
	var mc: Dictionary = _cohort_state(s, "qin_qixi", "farmers")
	_check("年龄边界：11→12,12→13,15→16,16→17,59→60", int(mc["male_age_counts"][12]) == 5 and int(mc["male_age_counts"][13]) == 1 and int(mc["male_age_counts"][16]) == 1 and int(mc["male_age_counts"][17]) == 1 and int(mc["male_age_counts"][60]) == 2 and int(mc["male_age_counts"][15]) == 0 and int(mc["male_age_counts"][11]) == 0)
	_check("女性 16→17、59→60；60+ 留在 60", int(mc["female_age_counts"][17]) == 1 and int(mc["female_age_counts"][60]) == 1 and int(mc["female_age_counts"][16]) == 0 and int(mc["female_age_counts"][59]) == 0)
	_check("总人口不变（13 人，无生死）", _nation_pop(s) == 13, str(_nation_pop(s)))
	_check("无出生/死亡事实（受控 0 率）", _find_fact(s.snapshot()["economy"]["ledger"], "birth").is_empty() and _find_fact(s.snapshot()["economy"]["ledger"], "death").is_empty())
	# 新一年第一个月工日账按新人口；production 在 1 月 1 日 tick 时算，故再推 1 日
	var r361: Dictionary = s.run_days(1)
	_check("继续推 1 日成功", bool(r361.get("ok", false)))
	var l2: Dictionary = s.preview_labor("qin_qixi")["labor"]
	# 新人口：12→13 的男 1 人=7、13→14=4、16→17=30、59→60 等两个 60 岁=30、女 17/60=36；巧合仍为 raw=137，但年份/月已按新人口重算。
	_check("新岁首月工日账按年龄进位后的新人口重算（-769-1, raw=137）", int(l2["year"]) == -769 and int(l2["month"]) == 1 and int(l2["raw_days"]) == 137 and int(l2["available_days"]) == 123, str(l2))


# ============================================================ 4. births/deaths carry
func _test_births_and_deaths_carry() -> void:
	print("-- births/deaths carries")
	# 出生进位：3 名 20 岁育龄女，fertility=5000bp → 年1 生 1（余5000），年2 生 2（累计3）
	var t: Dictionary = _zeroed_tables()
	t["population_params"]["fertility_bp_by_class"]["farmers"] = 5000
	_add_people(t, "qin_qixi", "farmers", "female", 20, 3)
	var cr: Dictionary = _new_session("QIN", t)
	_check("出生进位受控表创建", bool(cr.get("ok", false)), _fail_detail(cr))
	if bool(cr.get("ok", false)):
		var s: RefCounted = cr["session"]
		var r1: Dictionary = s.run_days(360)
		_check("出生第 1 年运行成功", bool(r1.get("ok", false)))
		var snap1: Dictionary = s.snapshot()
		var b1: Array = _find_fact(snap1["economy"]["ledger"], "birth")
		_check("出生余数进位：第 1 年 3×0.5=1 人（余 5000bp）", b1.size() == 1 and str(b1[0]["sex"]) == "female" and int(b1[0]["qty"]) == 1, str(b1))
		var c1: Dictionary = _cohort_state(s, "qin_qixi", "farmers")
		_check("第 1 年：育龄女 20→21，女婴入 0 岁", int(c1["female_age_counts"][21]) == 3 and int(c1["female_age_counts"][0]) == 1 and int(c1["male_age_counts"][0]) == 0 and _nation_pop(s) == 4)
		_check("出生余数 key 在快照中含 5000", int(snap1["economy"]["remainder_carries"].get("birth|qin_qixi|farmers|regular", -1)) == 5000 and int(snap1["economy"]["remainder_carries"].get("birth_sex|qin_qixi|farmers|regular", -1)) == 5150, str(snap1["economy"]["remainder_carries"]))
		var r2: Dictionary = s.run_days(360)
		_check("出生第 2 年运行成功", bool(r2.get("ok", false)))
		var snap2: Dictionary = s.snapshot()
		var births2: Array = []
		for f in snap2["economy"]["ledger"]:
			if str(f["kind"]) == "birth" and int(f["date"]["year"]) == -769:
				births2.append(f)
		# 年2：raw=3*5000+5000=20000→2 人；性别 raw=2*5150+5150=15450→男1余5450，女1
		var m2: int = 0
		var f2: int = 0
		for f in births2:
			if str(f["sex"]) == "male":
				m2 += int(f["qty"])
			else:
				f2 += int(f["qty"])
		_check("出生余数累计：第 2 年 2 人（男 1 + 女 1）", m2 == 1 and f2 == 1 and births2.size() == 2, str(births2))
		var c2: Dictionary = _cohort_state(s, "qin_qixi", "farmers")
		_check("第 2 年：女婴 0→1，新年生儿入 0；总人口 6", int(c2["female_age_counts"][1]) == 1 and int(c2["male_age_counts"][0]) == 1 and int(c2["female_age_counts"][0]) == 1 and int(c2["female_age_counts"][22]) == 3 and _nation_pop(s) == 6)
		_check("性别余数累计 5450，出生人数余数为 0 时 key 移除", int(snap2["economy"]["remainder_carries"].get("birth_sex|qin_qixi|farmers|regular", -1)) == 5450 and not snap2["economy"]["remainder_carries"].has("birth|qin_qixi|farmers|regular"), str(snap2["economy"]["remainder_carries"]))
		_check("出生事实年龄桶恒为 0", int(b1[0]["age_bucket"]) == 0)
	# 死亡进位：3 名 20 岁男，20/21 岁死亡率 33.33%；年1 0 死余9999，年2 1 死余9998
	var td: Dictionary = _zeroed_tables()
	td["population_params"]["mortality_bp_by_sex"]["male"][20] = 3333
	td["population_params"]["mortality_bp_by_sex"]["male"][21] = 3333
	_add_people(td, "qin_qixi", "farmers", "male", 20, 3)
	var dr: Dictionary = _new_session("QIN", td)
	_check("死亡进位受控表创建", bool(dr.get("ok", false)), _fail_detail(dr))
	if bool(dr.get("ok", false)):
		var ds: RefCounted = dr["session"]
		var d_run1: Dictionary = ds.run_days(360)
		var ds1: Dictionary = ds.snapshot()
		var dc_key: String = "death|qin_qixi|farmers|regular|male|21"
		_check("死亡第 1 年 3×0.3333=0 人（余 9999bp，随存活桶迁到 21 岁）", bool(d_run1.get("ok", false)) and _find_fact(ds1["economy"]["ledger"], "death").is_empty() and int(ds1["economy"]["remainder_carries"].get(dc_key, -1)) == 9999 and not ds1["economy"]["remainder_carries"].has("death|qin_qixi|farmers|regular|male|20") and int(_cohort_state(ds, "qin_qixi", "farmers")["male_age_counts"][21]) == 3, str(ds1["economy"]["remainder_carries"]))
		var d_run2: Dictionary = ds.run_days(360)
		var ds2: Dictionary = ds.snapshot()
		var d_facts: Array = []
		for f in ds2["economy"]["ledger"]:
			if str(f["kind"]) == "death":
				d_facts.append(f)
		_check("死亡第 2 年 3×0.3333+0.9999=1 人（余 9998bp，随存活桶迁到 22 岁）", bool(d_run2.get("ok", false)) and d_facts.size() == 1 and int(d_facts[0]["qty"]) == 1 and int(d_facts[0]["age_bucket"]) == 21 and int(ds2["economy"]["remainder_carries"].get("death|qin_qixi|farmers|regular|male|22", -1)) == 9998 and not ds2["economy"]["remainder_carries"].has("death|qin_qixi|farmers|regular|male|21"), str(d_facts) + " carries=" + str(ds2["economy"]["remainder_carries"]))
		var dc: Dictionary = _cohort_state(ds, "qin_qixi", "farmers")
		_check("死亡后不再入下岁桶：年2 死亡 1，余 2 人进 22 岁", int(dc["male_age_counts"][22]) == 2 and int(dc["male_age_counts"][21]) == 0 and _nation_pop(ds) == 2, str(dc["male_age_counts"].slice(19, 24)))


# ============================================================ 4b. 59→60+ 余数合并且不丢小数
func _test_death_carry_boundary_merge() -> void:
	print("-- death carry boundary 59/60 merge")
	var t: Dictionary = _zeroed_tables()
	for age in [58, 59, 60]:
		t["population_params"]["mortality_bp_by_sex"]["male"][age] = 3333
	_add_people(t, "qin_qixi", "farmers", "male", 58, 1)
	_add_people(t, "qin_qixi", "farmers", "male", 60, 1)
	var cr: Dictionary = _new_session("QIN", t)
	_check("跨桶余数受控表创建", bool(cr.get("ok", false)), _fail_detail(cr))
	if not bool(cr.get("ok", false)):
		return
	var s: RefCounted = cr["session"]
	var r1: Dictionary = s.run_days(360)
	var snap1: Dictionary = s.snapshot()
	var c1: Dictionary = _cohort_state(s, "qin_qixi", "farmers")
	_check("年1：58→59 与既有 60+ 各余 3333bp，且均无死亡", bool(r1.get("ok", false)) and _find_fact(snap1["economy"]["ledger"], "death").is_empty() and int(c1["male_age_counts"][59]) == 1 and int(c1["male_age_counts"][60]) == 1 and int(snap1["economy"]["remainder_carries"].get("death|qin_qixi|farmers|regular|male|59", -1)) == 3333 and int(snap1["economy"]["remainder_carries"].get("death|qin_qixi|farmers|regular|male|60", -1)) == 3333, str(snap1["economy"]["remainder_carries"]))
	var r2: Dictionary = s.run_days(360)
	var snap2: Dictionary = s.snapshot()
	var deaths2: Array = []
	for f in snap2["economy"]["ledger"]:
		if str(f["kind"]) == "death" and int(f["date"]["year"]) == -769:
			deaths2.append(f)
	var c2: Dictionary = _cohort_state(s, "qin_qixi", "farmers")
	# 年2：age59/age60 各 1 人×3333+余3333=6666→0 死，存活者仍各 1；年龄推进时 59 岁并入既有 60+，
	# 两人都仍活着（60+ 桶 2 人）；两个未满 1 人的余数分别保留在普通 60+ key 与 pending60 key，
	# 绝不提前预支合并后才会产生的死亡；下一岁末再加权合并统一取整。
	_check("年2：死亡阶段无死（不提前扣人），59 岁并入后 60+ 有 2 人", bool(r2.get("ok", false)) and deaths2.is_empty() and int(c2["male_age_counts"][60]) == 2 and int(c2["male_age_counts"][59]) == 0 and _nation_pop(s) == 2, str(deaths2) + " ages=" + str(c2["male_age_counts"].slice(57, 61)))
	_check("年2：60+ 原余数 6666bp 入普通 key，59 岁迁入余数 6666bp 入独立 pending key，59 岁 key 不残留", int(snap2["economy"]["remainder_carries"].get("death|qin_qixi|farmers|regular|male|60", -1)) == 6666 and int(snap2["economy"]["remainder_carries"].get("death_pending60|qin_qixi|farmers|regular|male", -1)) == 6666 and not snap2["economy"]["remainder_carries"].has("death|qin_qixi|farmers|regular|male|59"), str(snap2["economy"]["remainder_carries"]))
	var r3: Dictionary = s.run_days(360)
	var snap3: Dictionary = s.snapshot()
	var c3: Dictionary = _cohort_state(s, "qin_qixi", "farmers")
	var deaths3: Array = []
	for f in snap3["economy"]["ledger"]:
		if str(f["kind"]) == "death":
			deaths3.append(f)
	# 年3：60+ 2 人×3333 + 6666 + pending6666 = 19998 → 1 死；余 9998 只入普通 key，pending 清零。
	_check("年3：60+ 加权合并统一取整 2×3333+6666+6666=19998→1 死、余 9998bp", bool(r3.get("ok", false)) and deaths3.size() == 1 and int(deaths3[0]["qty"]) == 1 and int(deaths3[0]["age_bucket"]) == 60, str(deaths3))
	_check("年3：存活 1 人仍在 60+，普通 key=9998 且 pending60 清零不残留", int(c3["male_age_counts"][60]) == 1 and int(snap3["economy"]["remainder_carries"].get("death|qin_qixi|farmers|regular|male|60", -1)) == 9998 and int(snap3["economy"]["remainder_carries"].get("death_pending60|qin_qixi|farmers|regular|male", 0)) == 0 and not snap3["economy"]["remainder_carries"].has("death_pending60|qin_qixi|farmers|regular|male"), str(snap3["economy"]["remainder_carries"]))
	var r_snap: Dictionary = EconomySession.from_snapshot(s.snapshot(), _reg_doc, t)
	_check("岁末人口变动后 cached labor_month 未重算但带 ledger 依据的快照可恢复", bool(r_snap.get("ok", false)) and _text(r_snap["session"].snapshot()) == _text(s.snapshot()), _fail_detail(r_snap))
	# QA 复轮：紧邻上月缓存只因“每月1日 production 尚未 ensure”而合法；真实时钟到2日仍未刷新必须拒绝。
	var stale_day2: Dictionary = EconomyCore.from_snapshot(s.snapshot()["economy"], t, -769, 1, 2)
	_check("QA 复轮：非1日拒绝尚未刷新的紧邻上月 labor_month 缓存", not bool(stale_day2.get("ok", false)) and str(stale_day2.get("error", "")).contains("只允许当前月缓存；仅 1 日允许"), str(stale_day2.get("error", "")))
	# QA 反例：60 人×429bp 连续三年的逐年死亡/存活/余数（初版 B2“提前扣出生余数”路径会少算后续死亡）。
	var t2: Dictionary = _zeroed_tables()
	t2["population_params"]["mortality_bp_by_sex"]["male"][60] = 429
	_add_people(t2, "qin_qixi", "farmers", "male", 60, 60)
	var crq: Dictionary = _new_session("QIN", t2)
	var sq: RefCounted = crq["session"]
	var expect_counts: Array = [58, 55, 53]
	var expect_deaths: Array = [2, 3, 2]
	var expect_carries: Array = [5740, 622, 4217]
	var qa_ok: bool = bool(crq.get("ok", false))
	var qa_detail: String = ""
	for yi in range(3):
		var rrq: Dictionary = sq.run_days(360)
		var ssn: Dictionary = sq.snapshot()
		var cq: Dictionary = _cohort_state(sq, "qin_qixi", "farmers")
		var dq: Array = []
		for f in ssn["economy"]["ledger"]:
			if str(f["kind"]) == "death":
				dq.append(f)
		var got_count: int = int(cq["male_age_counts"][60])
		var got_death: int = int(dq[yi]["qty"]) if dq.size() == yi + 1 else -1
		var got_carry: int = int(ssn["economy"]["remainder_carries"].get("death|qin_qixi|farmers|regular|male|60", -1))
		if not bool(rrq.get("ok", false)) or dq.size() != yi + 1 or got_count != int(expect_counts[yi]) or got_death != int(expect_deaths[yi]) or got_carry != int(expect_carries[yi]):
			qa_ok = false
			qa_detail += " year%d count=%d death=%d carry=%d" % [yi + 1, got_count, got_death, got_carry]
	_check("QA 反例 60 人×429bp：标准递推三年死亡 [2,3,2]、存活 [58,55,53]、余数 [5740,622,4217]", qa_ok, qa_detail)


# ============================================================ 5. labor allocation
func _test_labor_allocation() -> void:
	print("-- labor allocation")
	var cr: Dictionary = _new_session("QIN")
	if not bool(cr.get("ok", false)):
		_check("劳动测试会话创建", false, _fail_detail(cr))
		return
	var s: RefCounted = cr["session"]
	var r: Dictionary = s.economy_request({"kind": "labor_allocate", "region_id": "qin_qixi", "demands": [
		{"demander": "渠工", "use": "water_construction", "priority": 5, "days_needed": 50000},
		{"demander": "大田", "use": "farm_core", "priority": 1, "days_needed": 1000},
		{"demander": "沟洫", "use": "water_corvee", "priority": 2, "days_needed": 500},
		{"demander": "牧", "use": "pasture_herding", "priority": 3, "days_needed": 2000},
		{"demander": "肥", "use": "farm_fertility", "priority": 4, "days_needed": 1500},
	]})
	_check("五去向混合申请成功（合法短缺不回滚）", bool(r.get("ok", false)) and str(r.get("code", "")) == "OK", _fail_detail(r))
	var labor: Dictionary = s.preview_labor("qin_qixi")["labor"]
	var facts: Array = r.get("facts", [])
	_check("分配事实 5 条且连续 fact_id", facts.size() == 5 and int(facts[0]["fact_id"]) == 1 and int(facts[4]["fact_id"]) == 5)
	_check("优先级严格 1..5 先到先得", int(facts[0]["priority"]) == 1 and str(facts[0]["use"]) == "farm_core" and int(facts[1]["priority"]) == 2 and int(facts[2]["priority"]) == 3 and int(facts[3]["priority"]) == 4 and int(facts[4]["priority"]) == 5)
	_check("逐级分配：1000/500/2000/1500/38259，余 0", int(facts[0]["days_allocated"]) == 1000 and int(facts[1]["days_allocated"]) == 500 and int(facts[2]["days_allocated"]) == 2000 and int(facts[3]["days_allocated"]) == 1500 and int(facts[4]["days_allocated"]) == 38259 and int(labor["remaining_days"]) == 0, str(labor))
	_check("超需求以 shortfall=11741 记入，不失败", int(facts[4]["days_needed"]) == 50000 and int(facts[4]["shortfall"]) == 11741 and int(facts[4]["days_allocated"]) + int(facts[4]["shortfall"]) == 50000)
	_check("allocated_by_use 汇总正确且守恒", int(labor["allocated_by_use"]["farm_core"]) == 1000 and int(labor["allocated_by_use"]["water_corvee"]) == 500 and int(labor["allocated_by_use"]["pasture_herding"]) == 2000 and int(labor["allocated_by_use"]["farm_fertility"]) == 1500 and int(labor["allocated_by_use"]["water_construction"]) == 38259 and int(labor["allocated_by_use"]["domestic"]) == 4806 and int(labor["available_days"]) == 48065 and int(labor["available_days"]) == 4806 + 43259)
	_check("request_id 按提交顺序分配（渠工=1，大田=2）", int(facts[0]["request_id"]) == 2 and int(facts[4]["request_id"]) == 1)
	_check("stored demands 按确定顺序且与事实一致", (labor["demands"] as Array).size() == 5 and int(labor["demands"][0]["request_id"]) == 2 and int(labor["demands"][4]["shortfall"]) == 11741)
	var r0: Dictionary = s.economy_request({"kind": "labor_allocate", "region_id": "qin_qixi", "demands": [{"demander": "追加", "use": "farm_core", "priority": 1, "days_needed": 100}]})
	_check("余 0 时仍合法成功，shortfall=100", bool(r0.get("ok", false)) and int(r0["facts"][0]["days_allocated"]) == 0 and int(r0["facts"][0]["shortfall"]) == 100 and int(r0["facts"][0]["fact_id"]) == 6)
	_check("余 0 后 remaining 仍为 0", int(s.preview_labor("qin_qixi")["labor"]["remaining_days"]) == 0)
	var rt: Dictionary = EconomySession.from_snapshot(s.snapshot(), _reg_doc, _base_tables)
	_check("分配后快照可恢复且往返一致", bool(rt.get("ok", false)) and _text(rt["session"].snapshot()) == _text(s.snapshot()), _fail_detail(rt))
	# 同优先级比例分配 + 按契约固定升序：无 plot/asset 时退化到提交顺序 request_id（展示名 demander 不参与排序）
	var c2: Dictionary = _new_session("QIN")
	var s2: RefCounted = c2["session"]
	var rp: Dictionary = s2.economy_request({"kind": "labor_allocate", "region_id": "qin_qixi", "demands": [
		{"demander": "C", "use": "farm_core", "priority": 3, "days_needed": 40000},
		{"demander": "A", "use": "farm_core", "priority": 3, "days_needed": 20000},
		{"demander": "B", "use": "pasture_herding", "priority": 3, "days_needed": 20000},
	]})
	var pf: Array = rp.get("facts", [])
	_check("同优先级比例分配成功", bool(rp.get("ok", false)) and pf.size() == 3, _fail_detail(rp))
	_check("同优先级按 request_id 提交固定序：C(req1)/A(req2)/B(req3)，展示名 A/B/C 不决定顺序", str(pf[0]["demander"]) == "C" and int(pf[0]["request_id"]) == 1 and str(pf[1]["demander"]) == "A" and int(pf[1]["request_id"]) == 2 and str(pf[2]["demander"]) == "B" and int(pf[2]["request_id"]) == 3, str(pf))
	# pool=43259，提交顺序 C40000/A20000/B20000 → floors 21629/10814/10814 sum43257，余 2 按固定升序逐项给 C、A 各 +1
	_check("同优先级按比例整数分配且余数按固定升序给 C、A：21630/10815/10814", int(pf[0]["days_allocated"]) == 21630 and int(pf[1]["days_allocated"]) == 10815 and int(pf[2]["days_allocated"]) == 10814, str(pf))
	_check("同优先级合计=43259，余0", int(pf[0]["days_allocated"]) + int(pf[1]["days_allocated"]) + int(pf[2]["days_allocated"]) == 43259 and int(s2.preview_labor("qin_qixi")["labor"]["remaining_days"]) == 0)
	# 排序键扩展：同 region、同 priority 时依次比较 plot_id → asset_id → request_id；demander 名不参与。
	# 仅在内存测试表中给 qin_qixi 绑定地块/牧草地/仓廪/水利资产；pasture_herding 可同时带 pasture 类 plot_id 与 asset_id。
	var f_tables: Dictionary = _base_tables.duplicate(true)
	var freg: Dictionary = _meta_region(f_tables, "qin_qixi")
	freg["plot_ids"] = ["plot_a", "plot_b"]
	freg["pasture_ids"] = ["pasture_a", "pasture_b"]
	freg["granary_ids"] = ["granary_a"]
	freg["water_asset_ids"] = ["water_a", "water_b"]
	(_meta_region(f_tables, "jin_fenghui")["plot_ids"] as Array).append("plot_jin")
	(_meta_region(f_tables, "jin_fenghui")["water_asset_ids"] as Array).append("water_jin")
	var c2b: Dictionary = _new_session("QIN", f_tables)
	var s2b: RefCounted = c2b["session"]
	var rpb: Dictionary = s2b.economy_request({"kind": "labor_allocate", "region_id": "qin_qixi", "demands": [
		{"demander": "甲", "use": "pasture_herding", "priority": 3, "days_needed": 100, "plot_id": "pasture_b"},
		{"demander": "乙", "use": "pasture_herding", "priority": 3, "days_needed": 100, "plot_id": "pasture_a", "asset_id": "pasture_b"},
		{"demander": "丙", "use": "pasture_herding", "priority": 3, "days_needed": 100, "plot_id": "pasture_a", "asset_id": "pasture_a"},
		{"demander": "丁", "use": "pasture_herding", "priority": 3, "days_needed": 100, "plot_id": "pasture_a"},
	]})
	var pfb: Array = rpb.get("facts", [])
	var order_ok: bool = bool(rpb.get("ok", false)) and pfb.size() == 4
	if order_ok:
		# pasture_a 无 asset 的空串最先，然后 pasture_a/pasture_a、pasture_a/pasture_b，最后 pasture_b；request_id 为提交序号 4,3,2,1。
		order_ok = str(pfb[0]["plot_id"]) == "pasture_a" and str(pfb[0]["asset_id"]) == "" and int(pfb[0]["request_id"]) == 4 \
			and str(pfb[1]["plot_id"]) == "pasture_a" and str(pfb[1]["asset_id"]) == "pasture_a" and int(pfb[1]["request_id"]) == 3 \
			and str(pfb[2]["plot_id"]) == "pasture_a" and str(pfb[2]["asset_id"]) == "pasture_b" and int(pfb[2]["request_id"]) == 2 \
			and str(pfb[3]["plot_id"]) == "pasture_b" and str(pfb[3]["asset_id"]) == "" and int(pfb[3]["request_id"]) == 1
		for entry in pfb:
			if int(entry["days_allocated"]) != 100:
				order_ok = false
	_check("同优先级排序：plot_id→asset_id→request_id，且可选字段持久化（pasture 类）", order_ok, str(pfb))
	var stored_b: Array = s2b.preview_labor("qin_qixi")["labor"]["demands"]
	_check("stored demands 保留非空 plot_id/asset_id 且顺序与事实一致", stored_b.size() == 4 and str(stored_b[0]["plot_id"]) == "pasture_a" and not stored_b[0].has("asset_id") and str(stored_b[1]["asset_id"]) == "pasture_a" and str(stored_b[2]["asset_id"]) == "pasture_b" and str(stored_b[3]["plot_id"]) == "pasture_b", str(stored_b))
	var rr_b: Dictionary = EconomySession.from_snapshot(s2b.snapshot(), _reg_doc, f_tables)
	_check("带 plot/asset 需求的会话快照可恢复且往返一致", bool(rr_b.get("ok", false)) and _text(rr_b["session"].snapshot()) == _text(s2b.snapshot()), _fail_detail(rr_b))
	# W3-01 真实数据资产表为空：非空可选 id 必须拒绝；内存绑定后，跨地区/不存在 id 也必须拒绝，且不消耗 request_id。
	var bad_own_cases: Array = [
		{"label": "跨地区水利资产", "use": "water_corvee", "priority": 2, "asset_id": "water_jin", "code": "CROSS_NATION_FORBIDDEN"},
		{"label": "跨地区地块", "use": "farm_core", "priority": 1, "plot_id": "plot_jin", "code": "CROSS_NATION_FORBIDDEN"},
		{"label": "不存在地块", "use": "farm_core", "priority": 1, "plot_id": "no_such_plot", "code": "CROSS_NATION_FORBIDDEN"},
		{"label": "不存在水利资产", "use": "water_corvee", "priority": 2, "asset_id": "no_such_asset", "code": "CROSS_NATION_FORBIDDEN"},
		{"label": "水利用途配仓廪资产", "use": "water_corvee", "priority": 2, "asset_id": "granary_a", "code": "ASSET_TYPE_MISMATCH"},
		{"label": "水利用途配牧场资产", "use": "water_corvee", "priority": 2, "asset_id": "pasture_a", "code": "ASSET_TYPE_MISMATCH"},
		{"label": "畜牧用途配仓廪资产", "use": "pasture_herding", "priority": 3, "asset_id": "granary_a", "code": "ASSET_TYPE_MISMATCH"},
		{"label": "畜牧用途配水利资产", "use": "pasture_herding", "priority": 3, "asset_id": "water_a", "code": "ASSET_TYPE_MISMATCH"},
		{"label": "田间用途配水利资产", "use": "farm_core", "priority": 1, "asset_id": "water_a", "code": "ASSET_TYPE_MISMATCH"},
		{"label": "田间用途配牧场资产", "use": "farm_core", "priority": 1, "asset_id": "pasture_a", "code": "ASSET_TYPE_MISMATCH"},
		{"label": "水利用途配田地", "use": "water_corvee", "priority": 2, "plot_id": "plot_a", "code": "ASSET_TYPE_MISMATCH"},
		{"label": "畜牧用途配田地块", "use": "pasture_herding", "priority": 3, "plot_id": "plot_a", "code": "ASSET_TYPE_MISMATCH"},
	]
	for bad_own in bad_own_cases:
		var before_bad: int = int(s2b.snapshot()["economy"]["next_request_id"])
		var before_own_state: String = _text(s2b.snapshot()["economy"]["state"])
		var demand_bad: Dictionary = {"demander": "越权", "use": str(bad_own["use"]), "priority": int(bad_own["priority"]), "days_needed": 1}
		if bad_own.has("plot_id"):
			demand_bad["plot_id"] = str(bad_own["plot_id"])
		if bad_own.has("asset_id"):
			demand_bad["asset_id"] = str(bad_own["asset_id"])
		var bad_res: Dictionary = s2b.economy_request({"kind": "labor_allocate", "region_id": "qin_qixi", "demands": [demand_bad]})
		_check("%s 写入拒绝 %s 且游标/状态不变" % [str(bad_own["label"]), str(bad_own["code"])], not bool(bad_res.get("ok", false)) and str(bad_res.get("code", "")) == str(bad_own["code"]) and int(s2b.snapshot()["economy"]["next_request_id"]) == before_bad and _text(s2b.snapshot()["economy"]["state"]) == before_own_state, _fail_detail(bad_res))
	var s_empty_assets: RefCounted = _new_session("QIN")["session"]
	var empty_asset_res: Dictionary = s_empty_assets.economy_request({"kind": "labor_allocate", "region_id": "qin_qixi", "demands": [{"demander": "空表", "use": "farm_core", "priority": 1, "days_needed": 1, "plot_id": "plot_a"}]})
	_check("W3-01 真实空资产表拒绝非空 plot_id（不把 id 当自由标签）", not bool(empty_asset_res.get("ok", false)) and str(empty_asset_res.get("code", "")) == "CROSS_NATION_FORBIDDEN", _fail_detail(empty_asset_res))
	var empty_asset_res2: Dictionary = s_empty_assets.economy_request({"kind": "labor_allocate", "region_id": "qin_qixi", "demands": [{"demander": "空表2", "use": "water_corvee", "priority": 2, "days_needed": 1, "asset_id": "water_a"}]})
	_check("W3-01 真实空资产表拒绝非空 asset_id（水利用途）", not bool(empty_asset_res2.get("ok", false)) and str(empty_asset_res2.get("code", "")) == "CROSS_NATION_FORBIDDEN", _fail_detail(empty_asset_res2))
	# 非法请求全量回滚 + 计数器不变
	var c3: Dictionary = _new_session("QIN")
	var s3: RefCounted = c3["session"]
	var good0: Dictionary = s3.economy_request({"kind": "labor_allocate", "region_id": "qin_qixi", "demands": [{"demander": "先", "use": "farm_core", "priority": 1, "days_needed": 50}]})
	_check("首个合法申请 request_id=1", bool(good0.get("ok", false)) and int(good0["facts"][0]["request_id"]) == 1)
	var bad_cases: Array = [
		[{"kind": "labor_allocate", "region_id": "jin_fenghui", "demands": [{"demander": "x", "use": "farm_core", "priority": 1, "days_needed": 1}]}, "CROSS_NATION_FORBIDDEN", "异国 region 写入"],
		[{"kind": "labor_allocate", "region_id": "no_such", "demands": [{"demander": "x", "use": "farm_core", "priority": 1, "days_needed": 1}]}, "UNKNOWN_REGION", "未知 region"],
		[{"kind": "labor_allocate", "region_id": "qin_qixi", "demands": []}, "INVALID_DEMAND_LIST", "空需求列表"],
		[{"kind": "labor_allocate", "region_id": "qin_qixi", "demands": "x"}, "INVALID_DEMAND_LIST", "需求非数组"],
		[{"kind": "labor_allocate", "region_id": "qin_qixi", "demands": [{"demander": "x", "use": "domestic", "priority": 0, "days_needed": 1}]}, "USE_NOT_DEMANDABLE", "domestic 不可申请"],
		[{"kind": "labor_allocate", "region_id": "qin_qixi", "demands": [{"demander": "x", "use": "non_agri_placeholder", "priority": 1, "days_needed": 1}]}, "USE_MEMO_ONLY", "占位配额不可申请"],
		[{"kind": "labor_allocate", "region_id": "qin_qixi", "demands": [{"demander": "x", "use": "unknown_use", "priority": 1, "days_needed": 1}]}, "INVALID_USE", "未知 use"],
		[{"kind": "labor_allocate", "region_id": "qin_qixi", "demands": [{"demander": "x", "use": "farm_core", "priority": 2, "days_needed": 1}]}, "INVALID_PRIORITY", "错配优先级"],
		[{"kind": "labor_allocate", "region_id": "qin_qixi", "demands": [{"demander": "x", "use": "farm_core", "priority": 1, "days_needed": 0}]}, "INVALID_DEMAND_DAYS", "需求 0 天"],
		[{"kind": "labor_allocate", "region_id": "qin_qixi", "demands": [{"demander": "x", "use": "farm_core", "priority": 1, "days_needed": 1.5}]}, "INVALID_DEMAND_DAYS", "需求非整数"],
		[{"kind": "labor_allocate", "region_id": "qin_qixi", "demands": [{"demander": "", "use": "farm_core", "priority": 1, "days_needed": 1}]}, "INVALID_ARGUMENT", "空 demander"],
		[{"kind": "labor_allocate", "region_id": "qin_qixi", "demands": [{"demander": "x", "use": "farm_core", "priority": 1, "days_needed": 1, "extra": 1}]}, "INVALID_ARGUMENT", "需求含未知字段"],
		[{"kind": "labor_allocate", "region_id": "qin_qixi", "demands": [{"demander": "x", "use": "farm_core", "priority": 1, "days_needed": 1}], "extra": 1}, "INVALID_ARGUMENT", "事务含未知字段"],
		[{"kind": "no_such_kind"}, "UNKNOWN_TRANSACTION_KIND", "未知事务类型"],
		[{}, "UNKNOWN_TRANSACTION_KIND", "缺 kind"],
	]
	for case in bad_cases:
		var before_bad: String = _text(s3.snapshot())
		var rb: Dictionary = s3.economy_request(case[0])
		_check("%s 被拒（%s）" % [case[2], case[1]], not bool(rb.get("ok", false)) and str(rb.get("code", "")) == str(case[1]), _fail_detail(rb))
		_check("%s 回滚后快照逐字节一致" % case[2], _text(s3.snapshot()) == before_bad)
	# 合法请求后坏请求堆叠：request_id 不跳号
	var after_bad: Dictionary = s3.economy_request({"kind": "labor_allocate", "region_id": "qin_qixi", "demands": [{"demander": "后", "use": "farm_core", "priority": 1, "days_needed": 10}]})
	_check("非法请求后 counter 未消耗：下一合法 request_id=2/fact_id=2", bool(after_bad.get("ok", false)) and int(after_bad["facts"][0]["request_id"]) == 2 and int(after_bad["facts"][0]["fact_id"]) == 2, str(after_bad))
	# 直接内核便利入口
	var c4: Dictionary = _new_session("QIN")
	var core_res: Dictionary = c4["session"]._core.request_labor_allocation("qin_qixi", [{"demander": "核", "use": "farm_core", "priority": 1, "days_needed": 10}])
	_check("EconomyCore.request_labor_allocation 便利入口可用", bool(core_res.get("ok", false)) and int(core_res["facts"][0]["days_allocated"]) == 10, _fail_detail(core_res))
	# 直接内核入口的后项非法：不得先给前项发掉 request_id / fact_id，也不得留下部分变更（无外层 checkpoint 可回滚）。
	var c5: Dictionary = _new_session("QIN")
	var s5: RefCounted = c5["session"]
	var c5_before: String = _text(s5._core.snapshot())
	var direct_bad: Dictionary = s5._core.request_labor_allocation("qin_qixi", [
		{"demander": "合法的前项", "use": "farm_core", "priority": 1, "days_needed": 100},
		{"demander": "非法的后项", "use": "farm_core", "priority": 2, "days_needed": 1},
	])
	_check("直接内核入口后项非法被拒且 state/计数器/账本全不变", not bool(direct_bad.get("ok", false)) and _text(s5._core.snapshot()) == c5_before, _fail_detail(direct_bad) + " before=" + c5_before + " after=" + _text(s5._core.snapshot()))
	var direct_bad2: Dictionary = s5._core.request_labor_allocation("qin_qixi", [
		{"demander": "前项合法", "use": "farm_core", "priority": 1, "days_needed": 10},
		{"demander": "后项带非法 plot_id", "use": "farm_core", "priority": 1, "days_needed": 10, "plot_id": ""},
	])
	_check("直接内核入口非法可选字段（空 plot_id）整笔拒绝且无消耗", not bool(direct_bad2.get("ok", false)) and _text(s5._core.snapshot()) == c5_before, _fail_detail(direct_bad2))
	var direct_good: Dictionary = s5._core.request_labor_allocation("qin_qixi", [{"demander": "之后合法", "use": "farm_core", "priority": 1, "days_needed": 10}])
	_check("直接内核入口失败后下一合法请求仍 request_id=1/fact_id=1", bool(direct_good.get("ok", false)) and int(direct_good["facts"][0]["request_id"]) == 1 and int(direct_good["facts"][0]["fact_id"]) == 1 and int(s5._core.snapshot()["next_request_id"]) == 2, _fail_detail(direct_good))


# ============================================================ 6. transfers
func _test_transfers() -> void:
	print("-- transfers")
	var cr: Dictionary = _new_session("QIN")
	var s: RefCounted = cr["session"]
	var src_before: Dictionary = _cohort_state(s, "qin_qixi", "farmers")
	var dst_before: Dictionary = _cohort_state(s, "qin_weibei", "farmers")
	var male20: int = int(src_before["male_age_counts"][20])
	_check("默认秦西隅有成年男性可迁", male20 >= 3, str(male20))
	var qty: int = 3
	var pop0: int = _nation_pop(s)
	var old_labor: Dictionary = s.preview_labor("qin_qixi")["labor"].duplicate(true)
	var r: Dictionary = s.transfer_people("qin_qixi", "qin_weibei", "farmers", 20, qty, "male", "relocate")
	_check("同国两地区迁移成功", bool(r.get("ok", false)) and r.get("facts", []).size() == 1 and str(r["facts"][0]["kind"]) == "transfer" and str(r["facts"][0]["region_id"]) == "qin_qixi" and str(r["facts"][0]["to_region_id"]) == "qin_weibei" and int(r["facts"][0]["qty"]) == qty and str(r["facts"][0]["sex"]) == "male" and int(r["facts"][0]["age_bucket"]) == 20, _fail_detail(r))
	var src_after: Dictionary = _cohort_state(s, "qin_qixi", "farmers")
	var dst_after: Dictionary = _cohort_state(s, "qin_weibei", "farmers")
	_check("迁出减 qty、迁入加 qty，男性 20 岁", int(src_after["male_age_counts"][20]) == male20 - qty and int(dst_after["male_age_counts"][20]) == int(dst_before["male_age_counts"][20]) + qty)
	_check("迁移总人口守恒", _nation_pop(s) == pop0)
	_check("迁移不即时改当月 cached labor_month", _text(s.preview_labor("qin_qixi")["labor"]) == _text(old_labor))
	var rr_imm: Dictionary = EconomySession.from_snapshot(s.snapshot(), _reg_doc, _base_tables)
	_check("月内迁移后 cached labor_month 未重算，但含同月 transfer 事实的快照可恢复", bool(rr_imm.get("ok", false)) and _text(rr_imm["session"].snapshot()) == _text(s.snapshot()), _fail_detail(rr_imm))
	var m_after: Dictionary = s.snapshot()["economy"]["state"]["regions"]["qin_qixi"]
	var exp_raw_after: int = _expected_raw(_base_tables["population_params"], m_after)
	var lm_old_year: int = int(old_labor["year"])
	var lm_old_month: int = int(old_labor["month"])
	_check("迁移当月账仍缓存 old", lm_old_year == -770 and lm_old_month == 1)
	var rr: Dictionary = s.run_days(31)
	_check("迁移后推 31 日成功", bool(rr.get("ok", false)), str(rr))
	var lnext: Dictionary = s.preview_labor("qin_qixi")["labor"]
	_check("次月工日账按最预人口重算（raw 减少 3×30=90，year=-770 month=2）", int(lnext["year"]) == -770 and int(lnext["month"]) == 2 and int(lnext["raw_days"]) == exp_raw_after and int(lnext["raw_days"]) == int(old_labor["raw_days"]) - qty * 30, "actual_raw=%d expected=%d old=%d" % [int(lnext["raw_days"]), exp_raw_after, int(old_labor["raw_days"])])
	# 非法迁移
	var other_bad: Array = [
		["qin_qixi", "qin_weibei", "farmers", 20, male20 + 100, "male", "transfer", "INSUFFICIENT_POPULATION", "超人口迁移"],
		["qin_qixi", "jin_fenghui", "farmers", 20, 1, "male", "transfer", "CROSS_NATION_FORBIDDEN", "迁入异国"],
		["qin_qixi", "qin_qixi", "farmers", 20, 1, "male", "transfer", "SAME_REGION_TRANSFER", "同地区迁移"],
		["qin_qixi", "qin_weibei", "farmers", 61, 1, "male", "transfer", "INVALID_AGE_BUCKET", "年龄 61 越界"],
		["qin_qixi", "qin_weibei", "farmers", -1, 1, "male", "transfer", "INVALID_AGE_BUCKET", "年龄负数"],
		["qin_qixi", "qin_weibei", "farmers", 2.5, 1, "male", "transfer", "INVALID_AGE_BUCKET", "年龄非整数"],
		["qin_qixi", "qin_weibei", "farmers", 20, 0, "male", "transfer", "INVALID_QUANTITY", "迁移 0 人"],
		["qin_qixi", "qin_weibei", "farmers", 20, -1, "male", "transfer", "INVALID_QUANTITY", "迁移负数"],
		["qin_qixi", "qin_weibei", "farmers", 20, 1.5, "male", "transfer", "INVALID_QUANTITY", "迁移非整数"],
		["qin_qixi", "qin_weibei", "farmers", 20, 1, "all", "transfer", "INVALID_SEX", "非法性别"],
		["qin_qixi", "qin_weibei", "unknown_class", 20, 1, "male", "transfer", "UNKNOWN_CLASS", "未知阶层"],
		["qin_qixi", "qin_weibei", "refugees", 20, 1, "male", "transfer", "INVALID_STATUS", "普通迁移流民拒绝"],
		["qin_qixi", "qin_weibei", "farmers", 20, 1, "male", "", "INVALID_ARGUMENT", "空 reason"],
	]
	for bc in other_bad:
		var before_t: String = _text(s.snapshot())
		var rb: Dictionary = s.transfer_people(bc[0], bc[1], bc[2], bc[3], bc[4], bc[5], bc[6])
		_check("非法迁移拒绝：%s（%s）" % [bc[8], bc[7]], not bool(rb.get("ok", false)) and str(rb.get("code", "")) == str(bc[7]), _fail_detail(rb))
		_check("非法迁移回滚：%s 快照逐字节一致" % bc[8], _text(s.snapshot()) == before_t)
	# status=hidden / refugee 明确拒绝
	var b1: String = _text(s.snapshot())
	var r_hidden: Dictionary = s.transfer_people("qin_qixi", "qin_weibei", "farmers", 20, 1, "male", "transfer", "hidden")
	_check("普通 transfer 传 status=hidden 被拒", not bool(r_hidden.get("ok", false)) and str(r_hidden.get("code", "")) == "INVALID_STATUS" and _text(s.snapshot()) == b1, _fail_detail(r_hidden))
	var b2: String = _text(s.snapshot())
	var r_extra: Dictionary = s.economy_request({"kind": "transfer_people", "from_region": "qin_qixi", "to_region": "qin_weibei", "class_id": "farmers", "age_bucket": 20, "qty": 1, "bogus": true})
	_check("迁移未知字段被拒并回滚", not bool(r_extra.get("ok", false)) and str(r_extra.get("code", "")) == "INVALID_ARGUMENT" and _text(s.snapshot()) == b2, _fail_detail(r_extra))
	# 迁空一个 bucket 时整户随迁（受控 1 人 1 户）
	var t: Dictionary = _zeroed_tables()
	_add_people(t, "qin_qixi", "farmers", "male", 20, 1, "regular", 1)
	var cc: Dictionary = _new_session("QIN", t)
	if bool(cc.get("ok", false)):
		var cs: RefCounted = cc["session"]
		var rm: Dictionary = cs.transfer_people("qin_qixi", "qin_weibei", "farmers", 20, 1, "male")
		var src_c: Dictionary = _cohort_state(cs, "qin_qixi", "farmers")
		var dst_c: Dictionary = _cohort_state(cs, "qin_weibei", "farmers")
		_check("整户迁空：源 cohort 户归 0、人口 0", bool(rm.get("ok", false)) and int(src_c["households"]) == 0 and _cohort_pop(src_c) == 0 and int(dst_c["households"]) == 1 and _cohort_pop(dst_c) == 1)
		var err_after: Dictionary = EconomySession.from_snapshot(cs.snapshot(), _reg_doc, t)
		_check("含 0 人口 cohort 的快照通过校验", bool(err_after.get("ok", false)), _fail_detail(err_after))
	else:
		_check("整户迁空测试会话创建", false, _fail_detail(cc))


# ============================================================ 7. hidden
func _test_hidden() -> void:
	print("-- hidden attachment")
	var cr: Dictionary = _new_session("QIN")
	var s: RefCounted = cr["session"]
	var reg0: Dictionary = _region_state(s, "qin_qixi")
	var regpop0: int = _region_pop(reg0)
	var tmp: Dictionary = _cohort_state(s, "qin_qixi", "farmers", "regular")
	var tmp_count: int = int(tmp["male_age_counts"][20])
	var hid0: Dictionary = _cohort_state(s, "qin_qixi", "farmers", "hidden")
	var hid_count0: int = int(hid0["male_age_counts"][20])
	var qty: int = 5
	_check("默认秦西隅 20 岁农男 ≥5", tmp_count >= qty, str(tmp_count))
	var labor0: Dictionary = s.preview_labor("qin_qixi")["labor"].duplicate(true)
	var r: Dictionary = s.hidden_attachment("qin_qixi", "farmers", 20, qty, "attach", "male", "托庇")
	_check("隐附成功", bool(r.get("ok", false)) and r.get("facts", []).size() == 1 and str(r["facts"][0]["kind"]) == "hidden" and str(r["facts"][0]["from_status"]) == "regular" and str(r["facts"][0]["to_status"]) == "hidden" and int(r["facts"][0]["qty"]) == qty, _fail_detail(r))
	var reg_c: Dictionary = _cohort_state(s, "qin_qixi", "farmers", "regular")
	var hid_c: Dictionary = _cohort_state(s, "qin_qixi", "farmers", "hidden")
	_check("隐附只做状态转移：regular−5、hidden+5、总口不变", int(reg_c["male_age_counts"][20]) == tmp_count - qty and int(hid_c["male_age_counts"][20]) == hid_count0 + qty and _region_pop(_region_state(s, "qin_qixi")) == regpop0 and hid_c.is_empty() == false)
	_check("隐附后不改变当月缓存", _text(s.preview_labor("qin_qixi")["labor"]) == _text(labor0))
	var run1: Dictionary = s.run_days(31)
	_check("隐附后推 31 日成功", bool(run1.get("ok", false)), str(run1))
	var labor1: Dictionary = s.preview_labor("qin_qixi")["labor"]
	# 隐户的 20 岁男 5 人本应 30 日/人，被排除 → raw 减 150
	_check("次月工日排除隐户：raw = old−150", int(labor1["year"]) == -770 and int(labor1["month"]) == 2 and int(labor1["raw_days"]) == int(labor0["raw_days"]) - qty * 30, "old=%d new=%d" % [int(labor0["raw_days"]), int(labor1["raw_days"])])
	# 归还
	var r2: Dictionary = s.hidden_attachment("qin_qixi", "farmers", 20, qty, "return", "male", "出籍")
	_check("归还成功且 kind=return", bool(r2.get("ok", false)) and str(r2["facts"][0]["kind"]) == "return" and str(r2["facts"][0]["from_status"]) == "hidden" and str(r2["facts"][0]["to_status"]) == "regular", _fail_detail(r2))
	var reg_c2: Dictionary = _cohort_state(s, "qin_qixi", "farmers", "regular")
	var hid_c2: Dictionary = _cohort_state(s, "qin_qixi", "farmers", "hidden")
	_check("归还后人数回到初值：regular=male20初始、hidden=初始值", int(reg_c2["male_age_counts"][20]) == tmp_count and int(hid_c2["male_age_counts"][20]) == hid_count0 and _region_pop(_region_state(s, "qin_qixi")) == regpop0)
	var run2: Dictionary = s.run_days(31)
	_check("归还后继续推 31 日成功", bool(run2.get("ok", false)), str(run2))
	_check("归还后次月工日恢复全量 raw", int(s.preview_labor("qin_qixi")["labor"]["raw_days"]) == int(labor0["raw_days"]), str(s.preview_labor("qin_qixi")["labor"]["raw_days"]))
	# 隐附非法
	var hid_bad: Array = [
		["qin_qixi", "farmers", 20, tmp_count + 500, "attach", "male", {}, "INSUFFICIENT_POPULATION", "隐附超过在籍人口"],
		["qin_qixi", "farmers", 20, 1, "attach", "male", {"direction": "sideways"}, "INVALID_DIRECTION", "未知 direction"],
		["qin_qixi", "refugees", 20, 1, "attach", "male", {"direction": "attach"}, "INVALID_CLASS_FOR_HIDDEN", "流民不可隐附"],
		["jin_fenghui", "farmers", 20, 1, "attach", "male", {"direction": "attach"}, "CROSS_NATION_FORBIDDEN", "异国隐附"],
		["qin_qixi", "farmers", 61, 1, "attach", "male", {"direction": "attach"}, "INVALID_AGE_BUCKET", "隐附年龄越界"],
		["qin_qixi", "farmers", 20, 0, "attach", "male", {"direction": "attach"}, "INVALID_QUANTITY", "隐附 0 人"],
		["qin_qixi", "farmers", 20, 1, "attach", "male", {"direction": "attach", "sex": "x"}, "INVALID_SEX", "隐附非法性别"],
		["qin_qixi", "farmers", 20, 1, "attach", "male", {"direction": "attach", "reason": ""}, "INVALID_ARGUMENT", "隐附空 reason"],
	]
	for hb in hid_bad:
		var before_h: String = _text(s.snapshot())
		var rh: Dictionary = s.economy_request({"kind": "hidden_attachment", "region_id": hb[0], "class_id": hb[1], "age_bucket": hb[2], "qty": hb[3], "direction": hb[4], "sex": hb[5], "reason": "test"} if hb[6].is_empty() else _merge_hidden_args(hb))
		_check("非法隐附拒绝：%s（%s）" % [hb[8], hb[7]], not bool(rh.get("ok", false)) and str(rh.get("code", "")) == str(hb[7]), _fail_detail(rh))
		_check("非法隐附回滚：%s 快照逐字节一致" % hb[8], _text(s.snapshot()) == before_h)


func _merge_hidden_args(hb: Array) -> Dictionary:
	var txn: Dictionary = {"kind": "hidden_attachment", "region_id": hb[0], "class_id": hb[1], "age_bucket": hb[2], "qty": hb[3], "direction": hb[4], "sex": hb[5], "reason": "case"}
	# hb[6] 暂存额外覆盖（direction 或 reason）；region/class/age/qty 分别覆盖
	var extra: Dictionary = hb[6]
	if extra.is_empty():
		return txn
	if extra.has("direction"):
		txn["direction"] = extra["direction"]
	if extra.has("sex"):
		txn["sex"] = extra["sex"]
	if extra.has("reason"):
		txn["reason"] = extra["reason"]
	return txn


# ============================================================ 8. year end + rollback
func _test_year_end_and_rollback() -> void:
	print("-- year end / rollback")
	var cr: Dictionary = _new_session("QIN")
	var s: RefCounted = cr["session"]
	var snap0: Dictionary = s.snapshot()
	var pop0: int = _nation_pop(s)
	var r1: Dictionary = s.run_days(360)
	_check("默认表推 360 日：到 -769 春1月1日、完成1年", bool(r1.get("ok", false)) and int(r1["years_finished"]) == 1 and int(r1["clock"]["year"]) == -769 and int(r1["clock"]["month"]) == 1 and int(r1["clock"]["day"]) == 1, str(r1))
	var snap1: Dictionary = s.snapshot()
	var ledger1: Array = snap1["economy"]["ledger"]
	var btot: int = 0
	var dtot: int = 0
	var age_facts: Array = []
	var birth_facts: Array = []
	var death_facts: Array = []
	for f in ledger1:
		match str(f["kind"]):
			"birth":
				btot += int(f["qty"])
				birth_facts.append(f)
			"death":
				dtot += int(f["qty"])
				death_facts.append(f)
			"age_move":
				age_facts.append(f)
	_check("岁末产生 birth/death/age_move 事实", btot > 0 and dtot > 0 and age_facts.size() > 0 and birth_facts.size() > 0 and death_facts.size() > 0, "birth=%d death=%d age=%d" % [btot, dtot, age_facts.size()])
	_check("岁末人口守恒：初+出生−死亡=末", _nation_pop(s) == pop0 + btot - dtot, "%d + %d - %d != %d" % [pop0, btot, dtot, _nation_pop(s)])
	_check("岁末事实全部日期为 -770-12-30", _all_facts_on_date(ledger1, -770, 12, 30))
	_check("账本 fact_id 连续且 next_fact_id=len+1", int(snap1["economy"]["next_fact_id"]) == ledger1.size() + 1 and _contiguous(ledger1))
	_check("年结幂等键已登记", snap1["economy"]["idempotency_keys"].has("year_end_population|QIN|all_regions|-770|12"))
	_check("W1 rules 快照未被写 economy，state/resources/flags 原样保留", snap1["rules"].keys().size() == 9 and not snap1["rules"].has("economy") and _text(snap1["rules"]["state"]) == _text(snap0["rules"]["state"]) and _text(snap1["rules"]["state"]["resources"]) == _text(snap0["rules"]["state"]["resources"]) and _text(snap1["rules"]["state"]["flags"]) == _text(snap0["rules"]["state"]["flags"]))
	# 年龄推进事实与最终桶守恒（对所有地区）
	var bucket_ok: bool = true
	var bucket_detail: String = ""
	for rid in NATION_REGIONS["QIN"]:
		for c in snap1["economy"]["state"]["regions"][rid]["cohorts"]:
			for sex in ["male", "female"]:
				var arr: Array = c[sex + "_age_counts"]
				if int(arr[0]) != _birth_qty(snap1, rid, str(c["class_id"]), str(c["status"]), sex):
					bucket_ok = false
					bucket_detail = "%s %s/%s/%s age0=%d births=%d" % [rid, c["class_id"], c["status"], sex, int(arr[0]), _birth_qty(snap1, rid, str(c["class_id"]), str(c["status"]), sex)]
				for age in range(61):
					if int(arr[age]) < 0:
						bucket_ok = false
	_check("岁末后 0 岁桶 = 当年出生数，且所有桶≥0", bucket_ok, bucket_detail)
	# 岁末后首月：再推 1 日触发 1 月1日 production，验证新人口重算
	var r1b: Dictionary = s.run_days(1)
	_check("岁末后推 1 日成功", bool(r1b.get("ok", false)), str(r1b))
	var l_new: Dictionary = s.preview_labor("qin_qixi")["labor"]
	var exp_new: Dictionary = _expected_labor(_base_tables["population_params"], snap1["economy"]["state"]["regions"]["qin_qixi"], -769, 1)
	_check("岁末后首月工日按新人口重算（year=-769 month=1）", int(l_new["year"]) == -769 and int(l_new["month"]) == 1 and int(l_new["raw_days"]) == int(exp_new["raw_days"]) and int(l_new["available_days"]) == int(exp_new["available_days"]) and int(l_new["remaining_days"]) == int(exp_new["remaining_days"]), "actual=%s expected=%s" % [str(l_new), str(exp_new)])
	# 直接重复调用 core.year_end_population 幂等
	var before_again: String = _text(s.snapshot())
	var again: Dictionary = s._core.year_end_population(-770, 12, 30)
	_check("重复岁末结算幂等：already_applied=true 且零新事实", bool(again.get("ok", false)) and bool(again.get("already_applied", false)) and (again.get("facts", []) as Array).is_empty())
	_check("重复岁末结算不改任何状态", _text(s.snapshot()) == before_again)
	# 完整 3 年：到 -768 年末终局
	var r2: Dictionary = s.run_days(360)
	_check("第 2 年完成", bool(r2.get("ok", false)) and int(r2["years_finished"]) == 1 and int(r2["clock"]["year"]) == -768 and int(r2["clock"]["month"]) == 1)
	# 第 3 年：从 -768-1-2 已推过1日，要推 719 日到终局（余 359 +360）
	var r3: Dictionary = s.run_days(359)
	_check("到 -768 年末自动终局 finished=true", bool(r3.get("ok", false)) and bool(r3.get("finished", false)) and int(r3["years_finished"]) == 1 and int(r3["clock"]["end_year"]) == -768, str(r3))
	var snap_final: Dictionary = s.snapshot()
	_check("三年岁末幂等键共 3 个", snap_final["economy"]["idempotency_keys"].size() == 3 and snap_final["economy"]["idempotency_keys"].has("year_end_population|QIN|all_regions|-768|12"))
	var before_stop: String = _text(snap_final)
	var rstop: Dictionary = s.run_day()
	_check("终局后 run_day 拒绝且快照不变", not bool(rstop.get("ok", false)) and _text(s.snapshot()) == before_stop)
	# 注入岁末结算失败：W1+W3 配对回滚、重试成功
	var cf: Dictionary = _new_session("QIN", null, 42, null, {"inject_settlement_failure": true})
	_check("注入失败测试会话创建", bool(cf.get("ok", false)), _fail_detail(cf))
	if bool(cf.get("ok", false)):
		var sf: RefCounted = cf["session"]
		var pre: Dictionary = sf.run_days(359)
		_check("推 359 日到 -770-12-30", bool(pre.get("ok", false)) and int(pre["clock"]["year"]) == -770 and int(pre["clock"]["month"]) == 12 and int(pre["clock"]["day"]) == 30, str(pre))
		var before_fail: String = _text(sf.snapshot())
		var before_fail_pop: int = _nation_pop(sf)
		var rf: Dictionary = sf.run_day()
		_check("注入 settlement 在岁末人口结算后失败：run_day 返回失败并标记双回滚", not bool(rf.get("ok", false)) and bool(rf.get("w3_rolled_back", false)) and bool(rf.get("rolled_back", false)), str(rf))
		_check("失败后 W3Snapshot 逐字节回到失败前（事实/游标/进位器/人口全回滚）", _text(sf.snapshot()) == before_fail)
		_check("失败后 clock 仍停在 -770-12-30、人口未变、无年结幂等键", int(sf.clock_snapshot()["year"]) == -770 and int(sf.clock_snapshot()["month"]) == 12 and int(sf.clock_snapshot()["day"]) == 30 and _nation_pop(sf) == before_fail_pop and not sf.snapshot()["economy"]["idempotency_keys"].has("year_end_population|QIN|all_regions|-770|12"))
		var retry: Dictionary = sf.run_day()
		_check("失败注入一次性：重试成功并跨入 -769-1-1", bool(retry.get("ok", false)) and int(retry["clock"]["year"]) == -769 and int(retry["clock"]["month"]) == 1 and int(retry["clock"]["day"]) == 1 and bool(retry.get("year_finished", false)), str(retry))
		var sretry: Dictionary = sf.snapshot()
		_check("重试后年结已提交且人口/账本闭合", sretry["economy"]["idempotency_keys"].has("year_end_population|QIN|all_regions|-770|12") and int(sretry["economy"]["next_fact_id"]) == (sretry["economy"]["ledger"] as Array).size() + 1 and _contiguous(sretry["economy"]["ledger"]))


func _all_facts_on_date(ledger: Array, year: int, month: int, day: int) -> bool:
	for f in ledger:
		var d: Dictionary = f["date"]
		if int(d["year"]) != year or int(d["month"]) != month or int(d["day"]) != day:
			return false
	return true


func _contiguous(ledger: Array) -> bool:
	for i in range(ledger.size()):
		if int(ledger[i]["fact_id"]) != i + 1:
			return false
	return true


func _birth_qty(snap: Dictionary, rid: String, cls: String, status: String, sex: String) -> int:
	var n: int = 0
	for f in snap["economy"]["ledger"]:
		if str(f["kind"]) == "birth" and str(f["region_id"]) == rid and str(f["class_id"]) == cls and str(f["status"]) == status and str(f["sex"]) == sex:
			n += int(f["qty"])
	return n


# ============================================================ 9. snapshots
func _test_snapshots() -> void:
	print("-- snapshots / clone")
	var cr: Dictionary = _new_session("QIN")
	var s: RefCounted = cr["session"]
	var init: Dictionary = s.snapshot()
	_check("W3Snapshot 顶层恰 w3_schema_version/rules/economy", init.keys().size() == 3 and init.has("w3_schema_version") and init.has("rules") and init.has("economy") and int(init["w3_schema_version"]) == 1)
	var econ: Dictionary = init["economy"]
	_check("economy 快照字段齐备", econ.keys().size() == 9 and int(econ["w3_economy_schema_version"]) == 1 and str(econ["table_hash"]) == EXPECTED_HASH and int(econ["next_fact_id"]) == 1 and int(econ["next_request_id"]) == 1)
	var rules_keys_ok: bool = true
	for k in ["schema_version", "seed", "clock_config", "nation_id", "state", "clock", "rng", "ledger", "decisions"]:
		if not init["rules"].has(k):
			rules_keys_ok = false
	_check("W1 rules 九键 v1 原样保留", rules_keys_ok and init["rules"].keys().size() == 9 and int(init["rules"]["schema_version"]) == 1)
	var text0: String = _text(init)
	var rr: Dictionary = EconomySession.from_snapshot(init.duplicate(true), _reg_doc, _base_tables)
	_check("初始快照 restored ok 且 canonical 往返一致", bool(rr.get("ok", false)) and _text(rr["session"].snapshot()) == text0, _fail_detail(rr))
	# JSON 往返（int 变 float）仍应恢复且 canonical 相等
	var js: Variant = JSON.parse_string(JSON.stringify(init))
	var rj: Dictionary = EconomySession.from_snapshot(js, _reg_doc, _base_tables)
	_check("快照经 JSON 文本往返（整数归一）后仍可恢复且一致", bool(rj.get("ok", false)) and _text(rj["session"].snapshot()) == text0, _fail_detail(rj))
	# 修改 report_view 深拷贝不污染
	var rv: Dictionary = s.report_view()
	rv["economy"]["state"]["regions"]["qin_qixi"]["labor_month"]["remaining_days"] = 1
	_check("report_view 深拷贝：外部修改不影响会话", _text(s.snapshot()) == text0)
	# clone：改克隆不影响原；原改不影响先前克隆
	var before_clone: Dictionary = s.clone()
	_check("clone 成功", bool(before_clone.get("ok", false)), _fail_detail(before_clone))
	var clone_text_after: String = ""
	if bool(before_clone.get("ok", false)):
		var cl: RefCounted = before_clone["session"]
		var rcl: Dictionary = cl.economy_request({"kind": "labor_allocate", "region_id": "qin_qixi", "demands": [{"demander": "clone", "use": "farm_core", "priority": 1, "days_needed": 100}]})
		_check("clone 内申请成功但原会话逐字节不变", bool(rcl.get("ok", false)) and _text(s.snapshot()) == text0)
		_check("clone 快照已变化（与原不同）", _text(cl.snapshot()) != text0)
		clone_text_after = _text(cl.snapshot())
		# 原会话改变后，先前 clone 不变（其 snapshot 独立）
		var orig_after: Dictionary = s.economy_request({"kind": "labor_allocate", "region_id": "qin_qixi", "demands": [{"demander": "orig", "use": "farm_core", "priority": 1, "days_needed": 50}]})
		_check("原会话请求后：原会话已变化，先前 clone 的完整快照逐字符保持不变", bool(orig_after.get("ok", false)) and _text(s.snapshot()) != text0 and _text(cl.snapshot()) == clone_text_after, _fail_detail(orig_after))
	# 损坏反例：任一 half 损坏都拒绝，且原会话不变
	var original_text: String = _text(s.snapshot())
	var bad_snaps: Array = []
	var a: Dictionary = init.duplicate(true)
	a["rules"] = a["rules"].duplicate(true)
	a["rules"]["schema_version"] = 99
	bad_snaps.append([a, "W1 半边 schema_version 篡改"])
	var b: Dictionary = init.duplicate(true)
	b["economy"]["table_hash"] = "0".repeat(64)
	bad_snaps.append([b, "W3 table_hash 篡改"])
	var c: Dictionary = init.duplicate(true)
	c["economy"]["next_fact_id"] = 2
	bad_snaps.append([c, "next_fact_id 与 ledger 不符"])
	var d: Dictionary = init.duplicate(true)
	d["economy"]["state"]["regions"]["qin_qixi"]["cohorts"][0]["male_age_counts"][0] = -1
	bad_snaps.append([d, "cohort 人数负数"])
	var e: Dictionary = init.duplicate(true)
	(e["economy"]["state"]["regions"]["qin_qixi"]["cohorts"][0]["male_age_counts"] as Array).remove_at(60)
	bad_snaps.append([e, "年龄桶不足 61"])
	var f: Dictionary = init.duplicate(true)
	f["economy"]["state"]["regions"]["qin_qixi"]["cohorts"][0]["male_age_counts"][0] = 1.5
	bad_snaps.append([f, "非整数人口"])
	var g: Dictionary = init.duplicate(true)
	g["economy"]["state"]["regions"]["qin_qixi"]["labor_month"]["raw_days"] = 1
	g["economy"]["state"]["regions"]["qin_qixi"]["labor_month"]["available_days"] = 1
	bad_snaps.append([g, "月度 raw_days 与月初基准 labor_raw_basis 不符"])
	# QA P0 反例：单改 labor_month 为完全自洽的伪造值（raw63406/available57065/domestic5706/remaining51359）。
	var g2: Dictionary = init.duplicate(true)
	var lm_g2: Dictionary = g2["economy"]["state"]["regions"]["qin_qixi"]["labor_month"]
	lm_g2["raw_days"] = 63406
	lm_g2["available_days"] = 57065
	lm_g2["allocated_by_use"]["domestic"] = 5706
	lm_g2["remaining_days"] = 51359
	bad_snaps.append([g2, "labor_month 内部自洽但 raw_days 脱离月初基准"])
	# 连 labor_raw_basis 一起伪造：必须由实际人口/同月 ledger 独立依据揭穿，不能仅靠两字段自证。
	var g3: Dictionary = g2.duplicate(true)
	g3["economy"]["state"]["regions"]["qin_qixi"]["labor_raw_basis"] = 63406
	bad_snaps.append([g3, "raw_days 与 labor_raw_basis 一起伪造（初始快照无同月人口事实）"])
	var h: Dictionary = init.duplicate(true)
	h["economy"]["state"]["regions"]["qin_qixi"]["labor_month"]["allocated_by_use"]["domestic"] = 0
	bad_snaps.append([h, "domestic 预留被改"])
	var i: Dictionary = init.duplicate(true)
	i["economy"].erase("remainder_carries")
	bad_snaps.append([i, "economy 缺字段"])
	var j: Dictionary = init.duplicate(true)
	j["w3_schema_version"] = 2
	bad_snaps.append([j, "w3_schema_version 不支持"])
	var k: Dictionary = init.duplicate(true)
	k["economy"]["state"]["active_nation_id"] = "JIN"
	bad_snaps.append([k, "active_nation_id 与 rules 不一致"])
	var l: Dictionary = init.duplicate(true)
	l["extra_key"] = 1
	bad_snaps.append([l, "W3Snapshot 多顶层字段"])
	var m: Dictionary = init.duplicate(true)
	m["economy"]["next_request_id"] = 0
	bad_snaps.append([m, "next_request_id 非正"])
	for bs in bad_snaps:
		var res: Dictionary = EconomySession.from_snapshot(bs[0], _reg_doc, _base_tables)
		_check("损坏快照拒绝：%s" % bs[1], not bool(res.get("ok", false)), str(res.get("error", "")))
	_check("多次 from_snapshot 失败不影响原会话", _text(s.snapshot()) == original_text)
	# 已提交带账本快照的损坏：ledger fact 篡改
	var s2: RefCounted = _new_session("QIN")["session"]
	s2.economy_request({"kind": "labor_allocate", "region_id": "qin_qixi", "demands": [{"demander": "bad", "use": "farm_core", "priority": 1, "days_needed": 10}]})
	var mid: Dictionary = s2.snapshot()
	var ok_mid: Dictionary = EconomySession.from_snapshot(mid, _reg_doc, _base_tables)
	_check("带账本快照可恢复", bool(ok_mid.get("ok", false)), _fail_detail(ok_mid))
	var bm: Dictionary = mid.duplicate(true)
	bm["economy"]["ledger"][0]["shortfall"] = 999
	_check("ledger shortfall 不闭合被拒", not bool(EconomySession.from_snapshot(bm, _reg_doc, _base_tables).get("ok", false)))
	var bm2: Dictionary = mid.duplicate(true)
	bm2["economy"]["ledger"][0]["fact_id"] = 2
	_check("ledger fact_id 不连续被拒", not bool(EconomySession.from_snapshot(bm2, _reg_doc, _base_tables).get("ok", false)))
	var bm3: Dictionary = mid.duplicate(true)
	bm3["economy"]["ledger"][0]["region_id"] = "jin_fenghui"
	_check("ledger 引用异国 region 被拒", not bool(EconomySession.from_snapshot(bm3, _reg_doc, _base_tables).get("ok", false)))
	# 即使有 labor_allocation 账本事实，也不能解释工日 raw 被连带 labor_raw_basis 一起伪造。
	var bm4: Dictionary = mid.duplicate(true)
	var lm4: Dictionary = bm4["economy"]["state"]["regions"]["qin_qixi"]["labor_month"]
	var fake_raw: int = int(lm4["raw_days"]) + 10000
	# 用表参数重算 available/domestic/remaining，避免被旧公式校验提前拦下。
	var params_q: Dictionary = _base_tables["population_params"]
	var fake_available: int = fake_raw * int(params_q["season_bp_by_month"][0]) / 10000
	var fake_domestic: int = fake_available * int(params_q["domestic_bp"]) / 10000
	var other_alloc: int = 0
	for use_k in lm4["allocated_by_use"].keys():
		if str(use_k) != "domestic":
			other_alloc += int(lm4["allocated_by_use"][use_k])
	lm4["raw_days"] = fake_raw
	lm4["available_days"] = fake_available
	lm4["allocated_by_use"]["domestic"] = fake_domestic
	lm4["remaining_days"] = fake_available - fake_domestic - other_alloc
	bm4["economy"]["state"]["regions"]["qin_qixi"]["labor_raw_basis"] = fake_raw
	var bm4_res: Dictionary = EconomySession.from_snapshot(bm4, _reg_doc, _base_tables)
	_check("raw_days 与 labor_raw_basis 一起伪造且仅有劳工分配事实时仍被拒", not bool(bm4_res.get("ok", false)) and str(bm4_res.get("error", "")).contains("逆推出的月初人口 raw="), str(bm4_res.get("error", "")))


# ============================================================ 11. QA P0/P1/P2 regressions
func _tampered_labor_raw(snapshot: Dictionary, rid: String, fake_raw: int) -> Dictionary:
	var d: Dictionary = snapshot.duplicate(true)
	var lm: Dictionary = d["economy"]["state"]["regions"][rid]["labor_month"]
	var p: Dictionary = _base_tables["population_params"]
	var fake_available: int = fake_raw * int(p["season_bp_by_month"][int(lm["month"]) - 1]) / 10000
	var fake_domestic: int = fake_available * int(p["domestic_bp"]) / 10000
	var other_alloc: int = 0
	for use_k in lm["allocated_by_use"].keys():
		if str(use_k) != "domestic":
			other_alloc += int(lm["allocated_by_use"][use_k])
	lm["raw_days"] = fake_raw
	lm["available_days"] = fake_available
	lm["allocated_by_use"]["domestic"] = fake_domestic
	lm["remaining_days"] = fake_available - fake_domestic - other_alloc
	d["economy"]["state"]["regions"][rid]["labor_raw_basis"] = fake_raw
	return d


## 只把某地区 labor_month 改成另一个月并保持月内公式自洽，raw 与月初人口基准不变；用于证明恢复必须绑定 W1 真实时钟。
func _tampered_labor_month(snapshot: Dictionary, rid: String, new_month: int) -> Dictionary:
	var d: Dictionary = snapshot.duplicate(true)
	var lm: Dictionary = d["economy"]["state"]["regions"][rid]["labor_month"]
	lm["month"] = new_month
	var raw: int = int(lm["raw_days"])
	var p: Dictionary = _base_tables["population_params"]
	var available: int = raw * int(p["season_bp_by_month"][new_month - 1]) / 10000
	var domestic: int = available * int(p["domestic_bp"]) / 10000
	var other_alloc: int = 0
	for use_k in lm["allocated_by_use"].keys():
		if str(use_k) != "domestic":
			other_alloc += int(lm["allocated_by_use"][use_k])
	lm["available_days"] = available
	lm["allocated_by_use"]["domestic"] = domestic
	lm["remaining_days"] = available - domestic - other_alloc
	return d


func _test_qa_regressions() -> void:
	print("-- QA P0/P1/P2 regressions")
	# P0：迁移 + 同月账本事实，不能作为伪造劳动力 raw 的免死金牌。
	var s0: RefCounted = _new_session("QIN")["session"]
	var rt: Dictionary = s0.transfer_people("qin_qixi", "qin_weibei", "farmers", 20, 1, "male", "relocate")
	_check("QA P0 前置：合法迁移 1 人成功", bool(rt.get("ok", false)), _fail_detail(rt))
	var snap_t: Dictionary = s0.snapshot()
	var valid_t: Dictionary = EconomySession.from_snapshot(snap_t, _reg_doc, _base_tables)
	_check("QA P0 前置：合法迁移后的真实快照可恢复", bool(valid_t.get("ok", false)), _fail_detail(valid_t))
	# QA P0 复轮：只改月份（raw 与月初基准不变、月内公式自洽），经济快照不能自定“现在是几月”。
	var fm_qixi_res: Dictionary = EconomySession.from_snapshot(_tampered_labor_month(snap_t, "qin_qixi", 7), _reg_doc, _base_tables)
	_check("QA P0 复轮：改秦西隅 labor_month=7（raw/月内公式自洽）必须被 W1 真实时钟拒绝", not bool(fm_qixi_res.get("ok", false)) and str(fm_qixi_res.get("error", "")).contains("W1 真实时钟"), str(fm_qixi_res.get("error", "")))
	var fm_weibei_res: Dictionary = EconomySession.from_snapshot(_tampered_labor_month(snap_t, "qin_weibei", 2), _reg_doc, _base_tables)
	_check("QA P0 复轮：迁移后改渭北 labor_month=2（账本仍真实 1 月迁移）必须被 W1 真实时钟拒绝", not bool(fm_weibei_res.get("ok", false)) and str(fm_weibei_res.get("error", "")).contains("W1 真实时钟"), str(fm_weibei_res.get("error", "")))
	var s_zero: RefCounted = _new_session("QIN")["session"]
	var fm_zero_res: Dictionary = EconomySession.from_snapshot(_tampered_labor_month(s_zero.snapshot(), "qin_qixi", 7), _reg_doc, _base_tables)
	_check("QA P0 复轮：初始会话改月份伪造容量被拒且仅返回错误", not bool(fm_zero_res.get("ok", false)) and fm_zero_res.has("error"), str(fm_zero_res.get("error", "")))
	var fake_t: Dictionary = _tampered_labor_raw(snap_t, "qin_qixi", 106812)
	var fake_t_res: Dictionary = EconomySession.from_snapshot(fake_t, _reg_doc, _base_tables)
	_check("QA P0 复现：迁移同月账本不能掩盖 raw/labor_raw_basis 伪造", not bool(fake_t_res.get("ok", false)) and str(fake_t_res.get("error", "")).contains("逆推出的月初人口 raw=53406"), str(fake_t_res.get("error", "")))

	# P1：crafts 的 hidden cohort 初始不存在；1 人 attach 再 return 必须户数守恒。
	var s_h: RefCounted = _new_session("QIN")["session"]
	var c0: Dictionary = _cohort_state(s_h, "qin_qixi", "crafts", "regular")
	var h0: Dictionary = _cohort_state(s_h, "qin_qixi", "crafts", "hidden")
	var pop0: int = _cohort_pop(c0)
	var hh0: int = int(c0["households"])
	var h0_pop: int = 0 if h0.is_empty() else _cohort_pop(h0)
	var regpop0: int = _region_pop(_region_state(s_h, "qin_qixi"))
	_check("QA P1 前置：岐西周人工匠 53 户、20 岁男>0、hidden 初始空", hh0 == 53 and pop0 == 265 and int(c0["male_age_counts"][20]) > 0 and h0_pop == 0, "hh=%d pop=%d hiddenpop=%d" % [hh0, pop0, h0_pop])
	var ra: Dictionary = s_h.hidden_attachment("qin_qixi", "crafts", 20, 1, "attach", "male", "QA P1")
	var c1: Dictionary = _cohort_state(s_h, "qin_qixi", "crafts", "regular")
	var h1: Dictionary = _cohort_state(s_h, "qin_qixi", "crafts", "hidden")
	_check("QA P1：隐附 1 人按表从源划 1 户给空 hidden", bool(ra.get("ok", false)) and int(c1["households"]) == hh0 - 1 and int(h1["households"]) == 1 and _cohort_pop(h1) == 1, "src_hh=%d hidden_hh=%d hidden_pop=%d" % [int(c1["households"]), int(h1["households"]), _cohort_pop(h1)])
	var snap_ha: Dictionary = s_h.snapshot()
	var valid_ha: Dictionary = EconomySession.from_snapshot(snap_ha, _reg_doc, _base_tables)
	_check("QA P0 前置：隐附后的真实快照可恢复", bool(valid_ha.get("ok", false)), _fail_detail(valid_ha))
	var fake_h: Dictionary = _tampered_labor_raw(snap_ha, "qin_qixi", 106812)
	var fake_h_res: Dictionary = EconomySession.from_snapshot(fake_h, _reg_doc, _base_tables)
	_check("QA P0 复现：隐附同月账本不能掩盖 raw/labor_raw_basis 伪造", not bool(fake_h_res.get("ok", false)) and str(fake_h_res.get("error", "")).contains("逆推出的月初人口 raw=53406"), str(fake_h_res.get("error", "")))
	var rr_ret: Dictionary = s_h.hidden_attachment("qin_qixi", "crafts", 20, 1, "return", "male", "QA P1")
	var c2: Dictionary = _cohort_state(s_h, "qin_qixi", "crafts", "regular")
	var h2: Dictionary = _cohort_state(s_h, "qin_qixi", "crafts", "hidden")
	_check("QA P1 复现：attach→return 人口与 households 回到原值", bool(rr_ret.get("ok", false)) and _cohort_pop(c2) == pop0 and _cohort_pop(h2) == 0 and int(c2["households"]) == hh0 and _region_pop(_region_state(s_h, "qin_qixi")) == regpop0, "pop=%d hh=%d hidden_pop=%d hidden_hh=%d" % [_cohort_pop(c2), int(c2["households"]), _cohort_pop(h2), int(h2["households"])])
	var rr_hr: Dictionary = EconomySession.from_snapshot(s_h.snapshot(), _reg_doc, _base_tables)
	_check("QA P1：attach→return 后快照仍可恢复", bool(rr_hr.get("ok", false)), _fail_detail(rr_hr))

	# P1：households 拆分/合并按表；源仅 1 户时不允许向空目标部分迁出。
	var t_hh: Dictionary = _zeroed_tables()
	_add_people(t_hh, "qin_qixi", "crafts", "male", 20, 5, "regular", 2)
	var chh: Dictionary = _new_session("QIN", t_hh)
	_check("QA P1 households 受控会话创建", bool(chh.get("ok", false)), _fail_detail(chh))
	if bool(chh.get("ok", false)):
		var shh: RefCounted = chh["session"]
		var r_split: Dictionary = shh.transfer_people("qin_qixi", "qin_weibei", "crafts", 20, 1, "male", "split")
		var s_left: Dictionary = _cohort_state(shh, "qin_qixi", "crafts", "regular")
		var s_right: Dictionary = _cohort_state(shh, "qin_weibei", "crafts", "regular")
		_check("QA P1：向空目标部分迁移按表划 1 户（源 2→1、目标 0→1）", bool(r_split.get("ok", false)) and int(s_left["households"]) == 1 and int(s_right["households"]) == 1 and _cohort_pop(s_left) == 4 and _cohort_pop(s_right) == 1, "left=%s right=%s" % [_fail_detail(r_split), str([int(s_left["households"]), _cohort_pop(s_left), int(s_right["households"]), _cohort_pop(s_right)])])
		var r_merge: Dictionary = shh.transfer_people("qin_qixi", "qin_weibei", "crafts", 20, 4, "male", "merge")
		var s_left2: Dictionary = _cohort_state(shh, "qin_qixi", "crafts", "regular")
		var s_right2: Dictionary = _cohort_state(shh, "qin_weibei", "crafts", "regular")
		_check("QA P1：源余 1 户整户迁入已有目标，户数合并 1+1=2（总户守恒）", bool(r_merge.get("ok", false)) and _cohort_pop(s_left2) == 0 and int(s_left2["households"]) == 0 and _cohort_pop(s_right2) == 5 and int(s_right2["households"]) == 2, _fail_detail(r_merge))
		var rr_hh: Dictionary = EconomySession.from_snapshot(shh.snapshot(), _reg_doc, t_hh)
		_check("QA P1：户拆分/合并后快照可恢复", bool(rr_hh.get("ok", false)), _fail_detail(rr_hh))
	var t_hh1: Dictionary = _zeroed_tables()
	_add_people(t_hh1, "qin_qixi", "crafts", "male", 20, 5, "regular", 1)
	var chh1: Dictionary = _new_session("QIN", t_hh1)
	if bool(chh1.get("ok", false)):
		var shh1: RefCounted = chh1["session"]
		var before_h1: String = _text(shh1.snapshot())
		var r_no_h: Dictionary = shh1.transfer_people("qin_qixi", "qin_weibei", "crafts", 20, 1, "male", "no_household")
		_check("QA P1：源仅 1 户时向空目标部分迁出拒绝 INSUFFICIENT_HOUSEHOLDS 且回滚", not bool(r_no_h.get("ok", false)) and str(r_no_h.get("code", "")) == "INSUFFICIENT_HOUSEHOLDS" and _text(shh1.snapshot()) == before_h1, _fail_detail(r_no_h))
	else:
		_check("QA P1 单户源受控会话创建", false, _fail_detail(chh1))

	# P1：未绑定/跨地区的 plot/asset 不得写入快照，且 loader 拒绝跨地区重复资产。
	var s_own: RefCounted = _new_session("QIN")["session"]
	var r_own: Dictionary = s_own.economy_request({"kind": "labor_allocate", "region_id": "qin_qixi", "demands": [{"demander": "无资产", "use": "farm_core", "priority": 1, "days_needed": 10}]})
	_check("QA P1 前置：空资产表无 plot/asset 的合法申请成功", bool(r_own.get("ok", false)), _fail_detail(r_own))
	var snap_own: Dictionary = s_own.snapshot()
	var snap_demand_fake: Dictionary = snap_own.duplicate(true)
	snap_demand_fake["economy"]["state"]["regions"]["qin_qixi"]["labor_month"]["demands"][0]["plot_id"] = "plot_a"
	var d_res: Dictionary = EconomySession.from_snapshot(snap_demand_fake, _reg_doc, _base_tables)
	_check("QA P1：快照 demands 注入未绑定 plot_id 被拒", not bool(d_res.get("ok", false)) and str(d_res.get("error", "")).contains("CROSS_NATION_FORBIDDEN"), str(d_res.get("error", "")))
	var snap_fact_fake: Dictionary = snap_own.duplicate(true)
	snap_fact_fake["economy"]["ledger"][0]["asset_id"] = "asset_a"
	var f_res: Dictionary = EconomySession.from_snapshot(snap_fact_fake, _reg_doc, _base_tables)
	_check("QA 复轮：快照 ledger 的 farm_core 事实注入 asset_id 被用途类别校验拒绝", not bool(f_res.get("ok", false)) and str(f_res.get("error", "")).contains("ASSET_TYPE_MISMATCH"), str(f_res.get("error", "")))
	var s_own2: RefCounted = _new_session("QIN")["session"]
	var r_own2: Dictionary = s_own2.economy_request({"kind": "labor_allocate", "region_id": "qin_qixi", "demands": [{"demander": "无资产渠工", "use": "water_corvee", "priority": 2, "days_needed": 10}]})
	_check("QA 复轮前置：空资产表无 asset 的 water_corvee 合法申请成功", bool(r_own2.get("ok", false)), _fail_detail(r_own2))
	var snap_fact_fake2: Dictionary = s_own2.snapshot().duplicate(true)
	snap_fact_fake2["economy"]["ledger"][0]["asset_id"] = "asset_a"
	var f_res2: Dictionary = EconomySession.from_snapshot(snap_fact_fake2, _reg_doc, _base_tables)
	_check("QA 复轮：快照 ledger 的 water_corvee 事实注入未绑定 asset_id 被拒 CROSS_NATION_FORBIDDEN", not bool(f_res2.get("ok", false)) and str(f_res2.get("error", "")).contains("CROSS_NATION_FORBIDDEN"), str(f_res2.get("error", "")))
	var t_rule: Dictionary = _base_tables.duplicate(true)
	t_rule["population_params"]["household_transfer_rules"]["min_source_households_remaining"] = 0
	var tr_rule: Dictionary = EconomyLoader.validate_tables(t_rule)
	_check("QA P1：loader 拒绝非表定 households 规则", not bool(tr_rule.get("ok", false)) and str(tr_rule.get("error", "")).contains("household_transfer_rules"), _fail_detail(tr_rule))
	var t_dupplot: Dictionary = _base_tables.duplicate(true)
	(_meta_region(t_dupplot, "qin_qixi")["plot_ids"] as Array).append("dup_plot")
	(_meta_region(t_dupplot, "qin_weibei")["pasture_ids"] as Array).append("dup_plot")
	var dupplot_res: Dictionary = EconomyLoader.validate_tables(t_dupplot)
	_check("QA P1：loader 拒绝跨地区/跨类别重复 plot/pasture id", not bool(dupplot_res.get("ok", false)) and str(dupplot_res.get("error", "")).contains("plot_ids/pasture_ids 跨地区/跨类别重复"), _fail_detail(dupplot_res))
	var t_dupasset: Dictionary = _base_tables.duplicate(true)
	(_meta_region(t_dupasset, "qin_qixi")["granary_ids"] as Array).append("dup_asset")
	(_meta_region(t_dupasset, "qin_weibei")["water_asset_ids"] as Array).append("dup_asset")
	var dupasset_res: Dictionary = EconomyLoader.validate_tables(t_dupasset)
	_check("QA P1：loader 拒绝跨地区/跨类别重复 granary/water asset id", not bool(dupasset_res.get("ok", false)) and str(dupasset_res.get("error", "")).contains("asset ids 跨地区/跨类别重复"), _fail_detail(dupasset_res))
	var t_dupcross: Dictionary = _base_tables.duplicate(true)
	(_meta_region(t_dupcross, "qin_qixi")["plot_ids"] as Array).append("dup_cross")
	(_meta_region(t_dupcross, "qin_weibei")["water_asset_ids"] as Array).append("dup_cross")
	var dupcross_res: Dictionary = EconomyLoader.validate_tables(t_dupcross)
	_check("QA 复轮：loader 拒绝 plot 与 asset 跨类别共用同一 id", not bool(dupcross_res.get("ok", false)) and str(dupcross_res.get("error", "")).contains("asset ids 跨地区/跨类别重复"), _fail_detail(dupcross_res))

	# P2：schema 合法极值（单桶 10 亿）可快照/克隆往返；极大需求比例分配不溢出。
	var t_max: Dictionary = _zeroed_tables()
	_add_people(t_max, "qin_qixi", "farmers", "male", 20, 1000000000, "regular", 1)
	var cmax: Dictionary = _new_session("QIN", t_max)
	_check("QA P2 schema 极值 10 亿人口会话创建", bool(cmax.get("ok", false)), _fail_detail(cmax))
	if bool(cmax.get("ok", false)):
		var smax: RefCounted = cmax["session"]
		var snap_max: Dictionary = smax.snapshot()
		var lm_max0: Dictionary = snap_max["economy"]["state"]["regions"]["qin_qixi"]["labor_month"]
		_check("QA P2 10 亿 20 岁男农 raw=30,000,000,000；available=27,000,000,000；remaining=24,300,000,000", int(lm_max0["raw_days"]) == 30000000000 and int(lm_max0["available_days"]) == 27000000000 and int(lm_max0["remaining_days"]) == 24300000000, str(lm_max0))
		var rr_max0: Dictionary = EconomySession.from_snapshot(snap_max, _reg_doc, t_max)
		_check("QA P2 极值 snapshots 可通过 from_snapshot（不再自相矛盾）", bool(rr_max0.get("ok", false)) and _text(rr_max0["session"].snapshot()) == _text(snap_max), _fail_detail(rr_max0))
		var big_demands: Array = []
		for di in range(25):
			big_demands.append({"demander": "D%d" % di, "use": "farm_core", "priority": 1, "days_needed": 1000000000})
		var r_bigmul: Dictionary = smax.economy_request({"kind": "labor_allocate", "region_id": "qin_qixi", "demands": big_demands})
		var big_facts: Array = r_bigmul.get("facts", [])
		var big_sum: int = 0
		var big_all_ok: bool = big_facts.size() == 25
		for bf in big_facts:
			big_sum += int(bf["days_allocated"])
			if int(bf["days_allocated"]) != 972000000 or int(bf["shortfall"]) != 28000000:
				big_all_ok = false
		var lm_max1: Dictionary = smax.snapshot()["economy"]["state"]["regions"]["qin_qixi"]["labor_month"]
		_check("QA P2 极大比例分配（pool*days_needed 超 int64 范围）不溢出且总量闭合", bool(r_bigmul.get("ok", false)) and big_all_ok and big_sum == 24300000000 and int(lm_max1["remaining_days"]) == 0, _fail_detail(r_bigmul) + " sum=%d facts=%d" % [big_sum, big_facts.size()])
		var rr_max1: Dictionary = EconomySession.from_snapshot(smax.snapshot(), _reg_doc, t_max)
		_check("QA P2 极大比例分配后快照可恢复", bool(rr_max1.get("ok", false)), _fail_detail(rr_max1))

	# QA P2 复轮：合法极值在岁末 age_move 后，倒推月初桶的中间态可到 2×1e9；快照恢复仍须通过且最终桶≤1e9。
	var t_ye_max: Dictionary = _zeroed_tables()
	for age_i in range(20, 60):
		_add_people(t_ye_max, "qin_qixi", "farmers", "male", age_i, 1000000000, "regular", 1)
	var c_ye_max: Dictionary = _new_session("QIN", t_ye_max)
	_check("QA P2 复轮：40 个单岁桶各 10 亿合法表可创建会话", bool(c_ye_max.get("ok", false)), _fail_detail(c_ye_max))
	if bool(c_ye_max.get("ok", false)):
		var s_ye_max: RefCounted = c_ye_max["session"]
		var r_ye_max: Dictionary = s_ye_max.run_days(360)
		var snap_ye_max: Dictionary = s_ye_max.snapshot()
		var rr_ye_max: Dictionary = EconomySession.from_snapshot(snap_ye_max, _reg_doc, t_ye_max)
		_check("QA P2 复轮：合法极值岁末结算后 snapshot→from_snapshot 往返成功（逆推中间态不越界）", bool(r_ye_max.get("ok", false)) and bool(rr_ye_max.get("ok", false)) and _text(rr_ye_max["session"].snapshot()) == _text(snap_ye_max), _fail_detail(r_ye_max) + " / " + _fail_detail(rr_ye_max))

	# 第三轮 QA P1：ledger.labor_allocation 必须与 state.labor_month.demands 1:1 全字段对账，不能只凭账本自洽。
	var q3_tables: Dictionary = _base_tables.duplicate(true)
	var q3_reg: Dictionary = _meta_region(q3_tables, "qin_qixi")
	q3_reg["plot_ids"] = ["plot_a", "plot_b"]
	q3_reg["water_asset_ids"] = ["water_a", "water_b"]
	var c_q3: Dictionary = _new_session("QIN", q3_tables)
	_check("QA3 前置：对账用绑定地块/资产会话创建", bool(c_q3.get("ok", false)), _fail_detail(c_q3))
	if bool(c_q3.get("ok", false)):
		var s_q3: RefCounted = c_q3["session"]
		var r_q3: Dictionary = s_q3.economy_request({"kind": "labor_allocate", "region_id": "qin_qixi", "demands": [
			{"demander": "对账甲", "use": "farm_core", "priority": 1, "days_needed": 100, "plot_id": "plot_a"},
			{"demander": "对账乙", "use": "water_corvee", "priority": 2, "days_needed": 60, "asset_id": "water_a"},
		]})
		_check("QA3 前置：两笔绑定地块/水利资产的需求成功", bool(r_q3.get("ok", false)), _fail_detail(r_q3))
		var q3_base: Dictionary = s_q3.snapshot()
		var q3_text: String = _text(q3_base)
		var li1: int = _ledger_index(q3_base, 1)
		var li2: int = _ledger_index(q3_base, 2)
		_check("QA3 前置：账本含 request_id=1/2 两条 labor_allocation", li1 >= 0 and li2 >= 0, "li1=%d li2=%d" % [li1, li2])
		var q3_valid: Dictionary = EconomySession.from_snapshot(q3_base, _reg_doc, q3_tables)
		_check("QA3 前置：未篡改的 demand/ledger 快照可恢复且往返一致", bool(q3_valid.get("ok", false)) and _text(q3_valid["session"].snapshot()) == q3_text, _fail_detail(q3_valid))

		# 账本单条仍自洽（60+60=120 或 100+0=100），但与 state 的分配额/缺口不一致。
		var q3_alloc: Dictionary = q3_base.duplicate(true)
		q3_alloc["economy"]["ledger"][li1]["days_allocated"] = 50
		q3_alloc["economy"]["ledger"][li1]["shortfall"] = 50
		var q3_alloc_res: Dictionary = EconomySession.from_snapshot(q3_alloc, _reg_doc, q3_tables)
		_check("QA3 P1 复现：仅改账本 days_allocated=50/shortfall=50（单条自洽）被拒", not bool(q3_alloc_res.get("ok", false)) and str(q3_alloc_res.get("error", "")).contains("与账本 labor_allocation 不一致"), str(q3_alloc_res.get("error", "")))

		var q3_fields_ok: bool = true
		var q3_field_bad: Array = []
		for q3_case in [
			["priority", 3, "priority"],
			["demander", "冒名", "demander"],
			["plot_id", "plot_b", "plot_id"],
		]:
			var q3_mut: Dictionary = q3_base.duplicate(true)
			q3_mut["economy"]["ledger"][li1][str(q3_case[0])] = q3_case[1]
			var q3_res: Dictionary = EconomySession.from_snapshot(q3_mut, _reg_doc, q3_tables)
			if bool(q3_res.get("ok", false)) or not str(q3_res.get("error", "")).contains("与账本 labor_allocation 不一致"):
				q3_fields_ok = false
				q3_field_bad.append("%s -> %s" % [str(q3_case[2]), _fail_detail(q3_res)])
		_check("QA3 P1：仅改账本 priority/demander/plot_id 均被对账拒绝", q3_fields_ok, " | ".join(q3_field_bad))

		# 用途与其合法优先级一起改，单条事实仍合法，只与 demand 的 use/priority 不同。
		var q3_use: Dictionary = q3_base.duplicate(true)
		q3_use["economy"]["ledger"][li1]["use"] = "farm_fertility"
		q3_use["economy"]["ledger"][li1]["priority"] = 4
		var q3_use_res: Dictionary = EconomySession.from_snapshot(q3_use, _reg_doc, q3_tables)
		_check("QA3 P1：改账本 use（配合法 priority）被对账拒绝", not bool(q3_use_res.get("ok", false)) and str(q3_use_res.get("error", "")).contains("与账本 labor_allocation 不一致"), str(q3_use_res.get("error", "")))
		var q3_asset: Dictionary = q3_base.duplicate(true)
		q3_asset["economy"]["ledger"][li2]["asset_id"] = "water_b"
		var q3_asset_res: Dictionary = EconomySession.from_snapshot(q3_asset, _reg_doc, q3_tables)
		_check("QA3 P1：改账本 asset_id 为另一合法绑定资产被对账拒绝", not bool(q3_asset_res.get("ok", false)) and str(q3_asset_res.get("error", "")).contains("与账本 labor_allocation 不一致"), str(q3_asset_res.get("error", "")))

		# 日期：只改 day（仍合法且仍在缓存月）或改 month，以及只改 state demand 的日期，都必须拒绝。
		var q3_date_ok: bool = true
		var q3_date_bad: Array = []
		var q3_dday: Dictionary = q3_base.duplicate(true)
		q3_dday["economy"]["ledger"][li1]["date"]["day"] = 2
		var q3_dday_res: Dictionary = EconomySession.from_snapshot(q3_dday, _reg_doc, q3_tables)
		if bool(q3_dday_res.get("ok", false)) or not str(q3_dday_res.get("error", "")).contains("与账本 labor_allocation 不一致"):
			q3_date_ok = false
			q3_date_bad.append("fact date.day -> " + _fail_detail(q3_dday_res))
		var q3_dmonth: Dictionary = q3_base.duplicate(true)
		q3_dmonth["economy"]["ledger"][li1]["date"]["month"] = 2
		var q3_dmonth_res: Dictionary = EconomySession.from_snapshot(q3_dmonth, _reg_doc, q3_tables)
		if bool(q3_dmonth_res.get("ok", false)) or not str(q3_dmonth_res.get("error", "")).contains("与账本 labor_allocation 不一致"):
			q3_date_ok = false
			q3_date_bad.append("fact date.month -> " + _fail_detail(q3_dmonth_res))
		var q3_demand_day: Dictionary = q3_base.duplicate(true)
		q3_demand_day["economy"]["state"]["regions"]["qin_qixi"]["labor_month"]["demands"][0]["date"]["day"] = 2
		var q3_demand_day_res: Dictionary = EconomySession.from_snapshot(q3_demand_day, _reg_doc, q3_tables)
		if bool(q3_demand_day_res.get("ok", false)) or not str(q3_demand_day_res.get("error", "")).contains("与账本 labor_allocation 不一致"):
			q3_date_ok = false
			q3_date_bad.append("demand date.day -> " + _fail_detail(q3_demand_day_res))
		_check("QA3 P1：篡改事实 date.day/date.month 或 demand date.day 被对账拒绝", q3_date_ok, " | ".join(q3_date_bad))

		# request_id 改成与另一事实重复：单条仍合法、next_request_id 仍大于 max，但账本重复必须拒绝。
		var q3_req: Dictionary = q3_base.duplicate(true)
		q3_req["economy"]["ledger"][li1]["request_id"] = 2
		var q3_req_res: Dictionary = EconomySession.from_snapshot(q3_req, _reg_doc, q3_tables)
		_check("QA3 P1：篡改账本 request_id 造成重复被拒", not bool(q3_req_res.get("ok", false)) and str(q3_req_res.get("error", "")).contains("ledger labor_allocation request_id=2 重复"), str(q3_req_res.get("error", "")))

		# 缺失账本：删除 request_id=2 的事实并同步 next_fact_id，使账本自身连续，state demand 仍存在。
		var q3_missing: Dictionary = q3_base.duplicate(true)
		var q3_missing_led: Array = q3_missing["economy"]["ledger"]
		q3_missing_led.remove_at(li2)
		q3_missing["economy"]["next_fact_id"] = 2
		var q3_missing_res: Dictionary = EconomySession.from_snapshot(q3_missing, _reg_doc, q3_tables)
		_check("QA3 P1：缺失对应的 labor_allocation 账本事实被拒", not bool(q3_missing_res.get("ok", false)) and str(q3_missing_res.get("error", "")).contains("缺少对应 labor_allocation 账本事实"), str(q3_missing_res.get("error", "")))

		# 重复账本：追加一条 fact_id 连续但 request_id=1 的重复事实。
		var q3_dup: Dictionary = q3_base.duplicate(true)
		var q3_dup_led: Array = q3_dup["economy"]["ledger"]
		var q3_dup_fact: Dictionary = (q3_dup_led[li1] as Dictionary).duplicate(true)
		q3_dup_fact["fact_id"] = 3
		q3_dup_fact["request_id"] = 1
		q3_dup_led.append(q3_dup_fact)
		q3_dup["economy"]["next_fact_id"] = 4
		var q3_dup_res: Dictionary = EconomySession.from_snapshot(q3_dup, _reg_doc, q3_tables)
		_check("QA3 P1：重复 labor_allocation 账本事实被拒", not bool(q3_dup_res.get("ok", false)) and str(q3_dup_res.get("error", "")).contains("ledger labor_allocation request_id=1 重复"), str(q3_dup_res.get("error", "")))

		# 多余账本：追加一条本账期、request_id=3 的自洽事实，但 state 无对应 demand；游标对齐到 4/4。
		var q3_extra: Dictionary = q3_base.duplicate(true)
		var q3_extra_led: Array = q3_extra["economy"]["ledger"]
		var q3_extra_fact: Dictionary = (q3_extra_led[li2] as Dictionary).duplicate(true)
		q3_extra_fact["fact_id"] = 3
		q3_extra_fact["request_id"] = 3
		q3_extra_led.append(q3_extra_fact)
		q3_extra["economy"]["next_fact_id"] = 4
		q3_extra["economy"]["next_request_id"] = 4
		var q3_extra_res: Dictionary = EconomySession.from_snapshot(q3_extra, _reg_doc, q3_tables)
		_check("QA3 P1：当前账期多余 labor_allocation 事实被拒", not bool(q3_extra_res.get("ok", false)) and str(q3_extra_res.get("error", "")).contains("属于当前账期但 state demands 缺少对应项"), str(q3_extra_res.get("error", "")))

		# 游标虚增（无对应事实）被拒。
		var q3_counter: Dictionary = q3_base.duplicate(true)
		q3_counter["economy"]["next_request_id"] = 4
		var q3_counter_res: Dictionary = EconomySession.from_snapshot(q3_counter, _reg_doc, q3_tables)
		_check("QA3 P1：next_request_id 虚增/与 labor_allocation 条数不闭合被拒", not bool(q3_counter_res.get("ok", false)) and str(q3_counter_res.get("error", "")).contains("next_request_id 与 labor_allocation 账本条数不闭合"), str(q3_counter_res.get("error", "")))
		_check("QA3：全部篡改快照被拒且原会话/原输入快照未变", _text(s_q3.snapshot()) == q3_text and _text(q3_base) == q3_text, "session=%s input=%s" % [_text(s_q3.snapshot()) == q3_text, _text(q3_base) == q3_text])

		# 第四轮 QA P1-1：demand 与账本事实日期均不得晚于 W1 真实时钟；双侧同步改到未来日也必须拒绝。
		var q4_future: Dictionary = q3_base.duplicate(true)
		q4_future["economy"]["state"]["regions"]["qin_qixi"]["labor_month"]["demands"][0]["date"]["day"] = 30
		q4_future["economy"]["ledger"][li1]["date"]["day"] = 30
		var q4_future_res: Dictionary = EconomySession.from_snapshot(q4_future, _reg_doc, q3_tables)
		_check("QA4 P1 复现：当前账期 demand+ledger 双侧改 day=30（晚于 W1 真实 1 日）被拒", not bool(q4_future_res.get("ok", false)) and str(q4_future_res.get("error", "")).contains("晚于 W1 真实日期"), _fail_detail(q4_future_res))
		var q4_future_core: Dictionary = EconomyCore.from_snapshot(q4_future["economy"], q3_tables, -770, 1, 1)
		_check("QA4 P1-1：直接内核 from_snapshot 同样拒绝双侧未来日", not bool(q4_future_core.get("ok", false)) and str(q4_future_core.get("error", "")).contains("晚于 W1 真实日期"), _fail_detail(q4_future_core))
		var q4_day2: Dictionary = q3_base.duplicate(true)
		q4_day2["economy"]["state"]["regions"]["qin_qixi"]["labor_month"]["demands"][0]["date"]["day"] = 2
		q4_day2["economy"]["ledger"][li1]["date"]["day"] = 2
		var q4_day2_ok: Dictionary = EconomyCore.from_snapshot(q4_day2["economy"], q3_tables, -770, 1, 2)
		var q4_day2_bad: Dictionary = EconomyCore.from_snapshot(q4_day2["economy"], q3_tables, -770, 1, 1)
		_check("QA4 P1-1：日期边界 day=2 在真实 day2 接受、在 day1 拒绝", bool(q4_day2_ok.get("ok", false)) and not bool(q4_day2_bad.get("ok", false)) and str(q4_day2_bad.get("error", "")).contains("晚于 W1 真实日期"), _fail_detail(q4_day2_ok) + " / " + _fail_detail(q4_day2_bad))
		var c_q4now: Dictionary = _new_session("QIN")
		var s_q4now: RefCounted = c_q4now["session"]
		var q4_now_run: Dictionary = s_q4now.run_days(9)
		var q4_now_res: Dictionary = s_q4now.request_labor_allocation("qin_qixi", [{"demander": "旬日申请", "use": "farm_core", "priority": 1, "days_needed": 100}])
		var q4_now_snap: Dictionary = s_q4now.snapshot()
		var q4_now_li: int = _ledger_index(q4_now_snap, 1)
		q4_now_snap["economy"]["state"]["regions"]["qin_qixi"]["labor_month"]["demands"][0]["date"]["day"] = 11
		q4_now_snap["economy"]["ledger"][q4_now_li]["date"]["day"] = 11
		var q4_now_bad: Dictionary = EconomySession.from_snapshot(q4_now_snap, _reg_doc, _base_tables)
		_check("QA4 P1-1：真实推进到 -770-01-10 申请后双侧改 day=11/30 被拒", bool(q4_now_run.get("ok", false)) and int((s_q4now.clock_snapshot() as Dictionary)["day"]) == 10 and bool(q4_now_res.get("ok", false)) and not bool(q4_now_bad.get("ok", false)) and str(q4_now_bad.get("error", "")).contains("晚于 W1 真实日期"), _fail_detail(q4_now_bad))

		# 第四轮 QA P1-2：月份结转后旧 demands 必须封存进 labor_archive，历史账本不可改写、替换或伪造追加。
		var c_q4a: Dictionary = _new_session("QIN")
		var s_q4a: RefCounted = c_q4a["session"]
		var q4a_r1: Dictionary = s_q4a.request_labor_allocation("qin_qixi", [{"demander": "一月基", "use": "farm_core", "priority": 1, "days_needed": 100}])
		var q4a_run: Dictionary = s_q4a.run_days(31)
		var q4a_base: Dictionary = s_q4a.snapshot()
		var q4a_reg: Dictionary = q4a_base["economy"]["state"]["regions"]["qin_qixi"]
		var q4a_li: int = _ledger_index(q4a_base, 1)
		_check("QA4 前置：1月申请后推进31天到2月，demands清空、labor_archive保留1条历史 demand", bool(q4a_r1.get("ok", false)) and bool(q4a_run.get("ok", false)) and int((s_q4a.clock_snapshot() as Dictionary)["month"]) == 2 and (q4a_reg["labor_month"]["demands"] as Array).is_empty() and (q4a_reg["labor_archive"] as Array).size() == 1 and q4a_li >= 0, _fail_detail(q4a_run))
		var q4a_ok: Dictionary = EconomySession.from_snapshot(q4a_base, _reg_doc, _base_tables)
		_check("QA4 P1-2 前置：结转后合法快照可恢复且往返一致", bool(q4a_ok.get("ok", false)) and _text(q4a_ok["session"].snapshot()) == _text(q4a_base), _fail_detail(q4a_ok))
		var q4a_alloc: Dictionary = q4a_base.duplicate(true)
		q4a_alloc["economy"]["ledger"][q4a_li]["days_allocated"] = 50
		q4a_alloc["economy"]["ledger"][q4a_li]["shortfall"] = 50
		var q4a_alloc_res: Dictionary = EconomySession.from_snapshot(q4a_alloc, _reg_doc, _base_tables)
		_check("QA4 P1-2 复现 A1：结转后把1月旧事实改成 50/50 被 labor_archive 对账拒绝", not bool(q4a_alloc_res.get("ok", false)) and str(q4a_alloc_res.get("error", "")).contains("labor_archive request_id=1 与账本 labor_allocation 不一致"), _fail_detail(q4a_alloc_res))
		var q4a_forged_value: Dictionary = q4a_base.duplicate(true)
		q4a_forged_value["economy"]["ledger"][q4a_li]["days_needed"] = 123456
		q4a_forged_value["economy"]["ledger"][q4a_li]["days_allocated"] = 0
		q4a_forged_value["economy"]["ledger"][q4a_li]["shortfall"] = 123456
		var q4a_value_res: Dictionary = EconomySession.from_snapshot(q4a_forged_value, _reg_doc, _base_tables)
		_check("QA4 P1-2 复现 A2：结转后把1月旧事实替换为 123456/0 被 labor_archive 对账拒绝", not bool(q4a_value_res.get("ok", false)) and str(q4a_value_res.get("error", "")).contains("labor_archive request_id=1 与账本 labor_allocation 不一致"), _fail_detail(q4a_value_res))
		var q4a_arch_tamper: Dictionary = q4a_base.duplicate(true)
		q4a_arch_tamper["economy"]["state"]["regions"]["qin_qixi"]["labor_archive"][0]["days_allocated"] = 50
		q4a_arch_tamper["economy"]["state"]["regions"]["qin_qixi"]["labor_archive"][0]["shortfall"] = 50
		var q4a_arch_res: Dictionary = EconomySession.from_snapshot(q4a_arch_tamper, _reg_doc, _base_tables)
		_check("QA4 P1-2：仅篡改 labor_archive 历史 demand 被账本对账拒绝", not bool(q4a_arch_res.get("ok", false)) and str(q4a_arch_res.get("error", "")).contains("labor_archive request_id=1 与账本 labor_allocation 不一致"), _fail_detail(q4a_arch_res))
		var q4a_inject: Dictionary = q4a_base.duplicate(true)
		var q4a_next_req: int = int(q4a_inject["economy"]["next_request_id"])
		(q4a_inject["economy"]["ledger"] as Array).append({
			"fact_id": (q4a_inject["economy"]["ledger"] as Array).size() + 1,
			"kind": "labor_allocation",
			"date": {"year": -770, "month": 1, "day": 15},
			"region_id": "qin_qixi",
			"request_id": q4a_next_req,
			"use": "farm_core",
			"demander": "FORGED",
			"plot_id": "",
			"asset_id": "",
			"priority": 1,
			"days_needed": 50,
			"days_allocated": 50,
			"shortfall": 0,
		})
		q4a_inject["economy"]["next_fact_id"] = (q4a_inject["economy"]["ledger"] as Array).size() + 1
		q4a_inject["economy"]["next_request_id"] = q4a_next_req + 1
		var q4a_inject_res: Dictionary = EconomySession.from_snapshot(q4a_inject, _reg_doc, _base_tables)
		_check("QA4 P1-2 复现 B：结转后伪造追加历史事实并同步两游标被 labor_archive 缺失拒绝", not bool(q4a_inject_res.get("ok", false)) and str(q4a_inject_res.get("error", "")).contains("早于当前账期但 labor_archive 缺少对应历史 demand"), _fail_detail(q4a_inject_res))
		var q4a_arch_empty: Dictionary = q4a_base.duplicate(true)
		q4a_arch_empty["economy"]["state"]["regions"]["qin_qixi"]["labor_archive"] = []
		var q4a_empty_res: Dictionary = EconomySession.from_snapshot(q4a_arch_empty, _reg_doc, _base_tables)
		_check("QA4 P1-2：清空 labor_archive 使历史事实脱锚被拒", not bool(q4a_empty_res.get("ok", false)) and str(q4a_empty_res.get("error", "")).contains("早于当前账期但 labor_archive 缺少对应历史 demand"), _fail_detail(q4a_empty_res))

		# 第四轮 QA P2：同月 demands 的持久化数组顺序必须符合固定排序 priority→plot_id→asset_id→request_id。
		var q4_order: Dictionary = q3_base.duplicate(true)
		var q4_dems: Array = q4_order["economy"]["state"]["regions"]["qin_qixi"]["labor_month"]["demands"]
		var q4_tmp: Variant = q4_dems[0]
		q4_dems[0] = q4_dems[1]
		q4_dems[1] = q4_tmp
		var q4_order_res: Dictionary = EconomySession.from_snapshot(q4_order, _reg_doc, q3_tables)
		_check("QA4 P2：同月两条合法 demands 数组对调被固定顺序重验拒绝", not bool(q4_order_res.get("ok", false)) and str(q4_order_res.get("error", "")).contains("未按固定顺序"), _fail_detail(q4_order_res))

	# 岁末合法快照仍可恢复。
	var s_ye: RefCounted = _new_session("QIN")["session"]
	var r_ye: Dictionary = s_ye.run_days(360)
	var rr_ye: Dictionary = EconomySession.from_snapshot(s_ye.snapshot(), _reg_doc, _base_tables)
	_check("岁末结算后合法快照可恢复", bool(r_ye.get("ok", false)) and bool(rr_ye.get("ok", false)), _fail_detail(r_ye) + " / " + _fail_detail(rr_ye))


func _test_qa5_regressions() -> void:
	print("-- QA5: labor_archive 容量一致性与归档顺序")
	# 第五轮 QA P2：labor_archive 的月份与同月固定顺序必须与写入端一致。
	var q5_oc: Dictionary = _new_session("QIN")
	_check("QA5 P2 前置：归档顺序测试会话创建", bool(q5_oc.get("ok", false)), _fail_detail(q5_oc))
	if bool(q5_oc.get("ok", false)):
		var q5_os: RefCounted = q5_oc["session"]
		var q5_req: Array = [
			{"demander": "农", "use": "farm_core", "priority": 1, "days_needed": 1},
			{"demander": "渠", "use": "water_corvee", "priority": 2, "days_needed": 1},
			{"demander": "牧", "use": "pasture_herding", "priority": 3, "days_needed": 1},
		]
		var q5_or: Dictionary = q5_os.request_labor_allocation("qin_qixi", q5_req)
		var q5_run: Dictionary = q5_os.run_days(31)
		var q5_osnap: Dictionary = q5_os.snapshot()
		var q5_oarch: Array = q5_osnap["economy"]["state"]["regions"]["qin_qixi"]["labor_archive"]
		_check("QA5 P2 前置：三条不同优先级申请成功并结转归档 3 条（request_id=[1,2,3]）", bool(q5_or.get("ok", false)) and bool(q5_run.get("ok", false)) and q5_oarch.size() == 3 and int(q5_oarch[0]["request_id"]) == 1 and int(q5_oarch[1]["request_id"]) == 2 and int(q5_oarch[2]["request_id"]) == 3, _fail_detail(q5_or) + " / " + _fail_detail(q5_run) + " size=" + str(q5_oarch.size()))
		var q5_ovalid: Dictionary = EconomySession.from_snapshot(q5_osnap, _reg_doc, _base_tables)
		_check("QA5 P2 前置：规范顺序的归档快照可恢复", bool(q5_ovalid.get("ok", false)) and _text(q5_ovalid["session"].snapshot()) == _text(q5_osnap), _fail_detail(q5_ovalid))
		var q5_obad: Dictionary = q5_osnap.duplicate(true)
		var q5_obad_arr: Array = q5_obad["economy"]["state"]["regions"]["qin_qixi"]["labor_archive"]
		q5_obad["economy"]["state"]["regions"]["qin_qixi"]["labor_archive"] = [q5_obad_arr[2], q5_obad_arr[0], q5_obad_arr[1]]
		var q5_obad_res: Dictionary = EconomySession.from_snapshot(q5_obad, _reg_doc, _base_tables)
		_check("QA5 P2：labor_archive 同月历史顺序改为 [3,1,2] 被固定顺序校验拒绝", not bool(q5_obad_res.get("ok", false)) and str(q5_obad_res.get("error", "")).contains("labor_archive[1] 同月历史未按固定顺序"), _fail_detail(q5_obad_res))

	# 第五轮 QA P1：写入端、月结归档与快照校验共用每地区 65536 条历史/当月容量上限。
	# 256 批 × 256 条 = 65536 是边界；第 257 批必须在写入前被拒，而不是月结后才造出不可恢复会话。
	var q5_cc: Dictionary = _new_session("QIN")
	_check("QA5 P1 前置：容量边界测试会话创建", bool(q5_cc.get("ok", false)), _fail_detail(q5_cc))
	if bool(q5_cc.get("ok", false)):
		var q5_cs: RefCounted = q5_cc["session"]
		var q5_batch: Array = []
		for bi in range(256):
			q5_batch.append({"demander": "容量边界", "use": "farm_core", "priority": 1, "days_needed": 1})
		var q5_accepted: int = 0
		var q5_limit: Dictionary = {}
		var q5_before_limit: String = ""
		for b in range(257):
			if b == 256:
				q5_before_limit = _text(q5_cs.snapshot())
			var q5_br: Dictionary = q5_cs.request_labor_allocation("qin_qixi", q5_batch)
			if b < 256:
				if bool(q5_br.get("ok", false)):
					q5_accepted += 1
			else:
				q5_limit = q5_br
		_check("QA5 P1 前置：前 256 批×256=65536 条需求全部合法成功", q5_accepted == 256, str(q5_accepted))
		_check("QA5 P1：第 257 批（将使合计达 65792 条）写入前被拒 LABOR_HISTORY_LIMIT", not bool(q5_limit.get("ok", false)) and str(q5_limit.get("code", "")) == "LABOR_HISTORY_LIMIT", _fail_detail(q5_limit))
		_check("QA5 P1：容量拒写后会话状态/游标/账本逐字节不变", _text(q5_cs.snapshot()) == q5_before_limit)

		var q5_full: Dictionary = q5_cs.snapshot()
		var q5_reg: Dictionary = q5_full["economy"]["state"]["regions"]["qin_qixi"]
		_check("QA5 P1：拒写后当月恰有 65536 条 demands 且 next_request_id=65537", (q5_reg["labor_month"]["demands"] as Array).size() == 65536 and int(q5_full["economy"]["next_request_id"]) == 65537, "demands=%d next_req=%d" % [(q5_reg["labor_month"]["demands"] as Array).size(), int(q5_full["economy"]["next_request_id"])])
		var q5_run31: Dictionary = q5_cs.run_days(31)
		var q5_after: Dictionary = q5_cs.snapshot()
		var q5_areg: Dictionary = q5_after["economy"]["state"]["regions"]["qin_qixi"]
		_check("QA5 P1：满额结转成功，labor_archive=65536 且当月 demands 清空", bool(q5_run31.get("ok", false)) and (q5_areg["labor_archive"] as Array).size() == 65536 and (q5_areg["labor_month"]["demands"] as Array).is_empty(), _fail_detail(q5_run31) + " archive=" + str((q5_areg["labor_archive"] as Array).size()))
		var q5_rr: Dictionary = EconomySession.from_snapshot(q5_after, _reg_doc, _base_tables)
		_check("QA5 P1：满额归档后的自身快照可恢复且 canonical 一致", bool(q5_rr.get("ok", false)) and _text(q5_rr["session"].snapshot()) == _text(q5_after), _fail_detail(q5_rr))
		var q5_next: Dictionary = q5_cs.request_labor_allocation("qin_qixi", [{"demander": "满额后", "use": "farm_core", "priority": 1, "days_needed": 1}])
		_check("QA5 P1：archive 已满 65536 时新月份申请被拒 LABOR_HISTORY_LIMIT 且状态不变", not bool(q5_next.get("ok", false)) and str(q5_next.get("code", "")) == "LABOR_HISTORY_LIMIT" and _text(q5_cs.snapshot()) == _text(q5_after), _fail_detail(q5_next))


func _test_qa6_regressions() -> void:
	print("-- QA6 direct-core write date validation")
	var s: RefCounted = _new_session("QIN")["session"]
	var core: RefCounted = s._core
	var before: String = _text(s.snapshot())
	var req: Array = [{"demander": "日期边界探针", "use": "farm_core", "priority": 1, "days_needed": 100}]

	var all_bad: bool = true
	var bad_detail: String = ""
	for d in [0, 31, -1, 32]:
		var r_bad: Dictionary = core.request_labor_allocation("qin_qixi", req, null, null, int(d))
		if bool(r_bad.get("ok", false)) or str(r_bad.get("code", "")) != "INVALID_DATE":
			all_bad = false
			bad_detail += "day=%d %s; " % [int(d), _fail_detail(r_bad)]
	_check("QA6 P1：直接内核 request_labor_allocation 拒绝 day=0/31/-1/32", all_bad, bad_detail)
	_check("QA6 P1：直接内核非法 day 拒写后快照/游标/账本逐字节不变", _text(s.snapshot()) == before)

	var tx_labor: Dictionary = {"kind": "labor_allocate", "region_id": "qin_qixi", "demands": req}
	var tx_transfer: Dictionary = {"kind": "transfer_people", "from_region": "qin_qixi", "to_region": "qin_weibei", "class_id": "farmers", "age_bucket": 20, "qty": 1, "sex": "male", "reason": "qa6"}
	var tx_hidden: Dictionary = {"kind": "hidden_attachment", "region_id": "qin_qixi", "class_id": "crafts", "age_bucket": 20, "qty": 1, "sex": "male", "direction": "attach", "reason": "qa6"}
	var checks: Array = [
		["apply_transaction labor_allocate", tx_labor],
		["apply_transaction transfer_people", tx_transfer],
		["apply_transaction hidden_attachment", tx_hidden],
	]
	var all_tx_bad: bool = true
	var tx_detail: String = ""
	for pair in checks:
		for d in [0, 31]:
			var r_tx: Dictionary = core.apply_transaction(pair[1], -770, 1, int(d))
			if bool(r_tx.get("ok", false)) or str(r_tx.get("code", "")) != "INVALID_DATE":
				all_tx_bad = false
				tx_detail += "%s day=%d %s; " % [str(pair[0]), int(d), _fail_detail(r_tx)]
	_check("QA6 P1：apply_transaction 三类写入 day=0/31 均在分派前被拒 INVALID_DATE", all_tx_bad, tx_detail)

	var tr_bad: bool = true
	var tr_detail: String = ""
	for d in [0, 31]:
		var r_tr: Dictionary = core.transfer_people("qin_qixi", "qin_weibei", "farmers", 20, 1, "male", "qa6", "regular", null, null, int(d))
		if bool(r_tr.get("ok", false)) or str(r_tr.get("code", "")) != "INVALID_DATE":
			tr_bad = false
			tr_detail += "day=%d %s; " % [int(d), _fail_detail(r_tr)]
	_check("QA6 P1：transfer_people 直接入口拒绝 day=0/31", tr_bad, tr_detail)

	var ye_bad: bool = true
	var ye_detail: String = ""
	for d in [0, 31]:
		var r_ye: Dictionary = core.year_end_population(-770, 1, int(d))
		if bool(r_ye.get("ok", false)) or str(r_ye.get("code", "")) != "INVALID_DATE":
			ye_bad = false
			ye_detail += "day=%d %s; " % [int(d), _fail_detail(r_ye)]
	_check("QA6 P1：year_end_population 拒绝 day=0/31 且不进入写入", ye_bad, ye_detail)
	_check("QA6 P1：transfer/year_end 等所有非法日期拒写后快照/游标/账本逐字节不变", _text(s.snapshot()) == before)

	var valid: Dictionary = core.request_labor_allocation("qin_qixi", req, null, null, 1)
	var snap_after: Dictionary = s.snapshot()
	var rr: Dictionary = EconomySession.from_snapshot(snap_after, _reg_doc, _base_tables)
	_check("QA6 P1：非法日期拒写不污损会话，随后合法 day=1 申请成功且本会话快照可恢复一致", bool(valid.get("ok", false)) and int(snap_after["economy"]["next_request_id"]) == 2 and (snap_after["economy"]["ledger"] as Array).size() == 1 and bool(rr.get("ok", false)) and _text(rr["session"].snapshot()) == _text(snap_after), _fail_detail(valid) + " restore=" + _fail_detail(rr))

	var s2: RefCounted = _new_session("QIN")["session"]
	var core2: RefCounted = s2._core
	var before2: String = _text(s2.snapshot())
	var r_m1: Dictionary = core2.request_labor_allocation("qin_qixi", req, -770, 2, 1)
	var r_m2: Dictionary = core2.transfer_people("qin_qixi", "qin_weibei", "farmers", 20, 1, "male", "qa6", "regular", -770, 2, 1)
	var r_m3: Dictionary = core2.apply_transaction(tx_hidden, -770, 2, 1)
	var r_m4: Dictionary = core2.year_end_population(-770, 2, 30)
	var month_all_bad: bool = true
	var month_detail: String = ""
	for pair in [["labor", r_m1], ["transfer", r_m2], ["hidden", r_m3], ["year_end", r_m4]]:
		if bool(pair[1].get("ok", false)) or str(pair[1].get("code", "")) != "STALE_LABOR_MONTH":
			month_all_bad = false
			month_detail += "%s %s; " % [str(pair[0]), _fail_detail(pair[1])]
	_check("QA6 P1：直接内核四类写入传入非当前账期的合法日期均被拒 STALE_LABOR_MONTH", month_all_bad, month_detail)
	_check("QA6 P1：非当前账期拒写后快照/游标/账本逐字节不变", _text(s2.snapshot()) == before2)
