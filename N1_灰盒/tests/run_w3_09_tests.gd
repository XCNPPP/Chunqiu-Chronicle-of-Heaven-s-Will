extends SceneTree
## W3-09 不变量与回归测试（v6/v7 真实规则 + W3-08 Builder/Runner 只读接口）。
## 仅新增测试，不修改冻结规则、旧测试或 W3-08 文件。

const EconomyLoader = preload("res://godot/scripts/economy/economy_loader.gd")
const EconomySession = preload("res://godot/scripts/economy/economy_session.gd")
const DataCatalog = preload("res://godot/scripts/core/data_catalog.gd")
const ReportBuilder = preload("res://godot/scripts/economy/report_builder.gd")
const ScenarioRunner = preload("res://godot/scripts/economy/scenario_runner.gd")

const ANIMALS := ["pig", "cattle", "chicken", "horse", "dog", "sheep"]
const CROPS := ["millet", "broomcorn", "soybean", "wheat", "rice", "hemp"]
const BANNED_LEGACY_KEYS := ["body_reserve", "energy_intake", "protein_intake", "energy_protein", "disease", "epidemic", "famine", "refugee", "refugees", "forage", "concentrate", "breeding", "slaughter", "mortality", "deaths", "age_sex_groups", "herd_age_sex"]
const SCOPE_A: Dictionary = {"kind": "nation", "from_ym": "-770-01", "to_ym": "-770-02"}

var passed: int = 0
var failed: int = 0
var clock: Dictionary = {}
var reg: Dictionary = {}
var t4: Dictionary = {}
var t6: Dictionary = {}
var t7: Dictionary = {}

func _initialize() -> void:
	call_deferred("_run")

func ck(name: String, cond: bool, detail: String = "") -> void:
	if cond:
		passed += 1
		print("  PASS  " + name)
	else:
		failed += 1
		print("  FAIL  " + name + (" :: " + detail if detail != "" else ""))

func ok(name: String, r: Dictionary) -> bool:
	var good: bool = bool(r.get("ok", false))
	if good:
		passed += 1
		print("  PASS  " + name)
	else:
		failed += 1
		print("  FAIL  " + name + " :: code=%s msg=%s err=%s" % [str(r.get("code", "")), str(r.get("message", "")), str(r.get("error", ""))])
	return good

func exact_err(r: Dictionary, want: String, path: String = "") -> bool:
	var good: bool = typeof(r) == TYPE_DICTIONARY and not bool(r.get("ok", true)) and str(r.get("code", "")) == want
	if path != "":
		good = good and str(r.get("field_path", "")) == path
	return good

func _sha(s: String) -> String:
	var ctx: HashingContext = HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(s.to_utf8_buffer())
	return ctx.finish().hex_encode()

func _canon(v: Variant) -> String:
	return EconomyLoader.canonical_text(v)

func _scope(from_ym: String, to_ym: String) -> Dictionary:
	return {"kind": "nation", "from_ym": from_ym, "to_ym": to_ym}

func _build(snap: Dictionary, view: Variant, scope: Dictionary, source: String = "actual") -> Dictionary:
	return ReportBuilder.build(snap, view, scope, source)

func _section(rep: Dictionary, k: String) -> Dictionary:
	return ((rep.get("sections", {}) as Dictionary).get(k, {}) as Dictionary)

func _old_ledger(snap: Dictionary) -> Array:
	return ((snap.get("economy", {}) as Dictionary).get("ledger", []) as Array)

func _v6_ledger(snap: Dictionary) -> Array:
	return ((((snap.get("w3_extra", {}) as Dictionary).get("v6", {}) as Dictionary).get("ledger", [])) as Array)

func _find_old(snap: Dictionary, kind: String, pred: Callable = Callable()) -> Dictionary:
	for fv in _old_ledger(snap):
		if typeof(fv) == TYPE_DICTIONARY:
			var f: Dictionary = fv as Dictionary
			if str(f.get("kind", "")) == kind and (not pred.is_valid() or bool(pred.call(f))):
				return f
	return {}

func _find_v6(snap: Dictionary, kind: String, pred: Callable = Callable()) -> Dictionary:
	for fv in _v6_ledger(snap):
		if typeof(fv) == TYPE_DICTIONARY:
			var f: Dictionary = fv as Dictionary
			if str(f.get("kind", "")) == kind and (not pred.is_valid() or bool(pred.call(f))):
				return f
	return {}

func _has_banned_key(v: Variant, banned: Array) -> bool:
	if typeof(v) == TYPE_DICTIONARY:
		var d: Dictionary = v as Dictionary
		for k in d.keys():
			if banned.has(str(k)):
				return true
			if _has_banned_key(d[k], banned):
				return true
	elif typeof(v) == TYPE_ARRAY:
		for x in (v as Array):
			if _has_banned_key(x, banned):
				return true
	return false

func _store_bijection(snap: Dictionary) -> Dictionary:
	var stores: Dictionary = {}
	for fv in _old_ledger(snap):
		if typeof(fv) == TYPE_DICTIONARY and str((fv as Dictionary).get("kind", "")) == "store":
			var sf: Dictionary = fv as Dictionary
			stores[int(sf.get("fact_id", 0))] = sf
	var refs: Dictionary = {}
	var o_count: int = 0
	var c_count: int = 0
	var bad_ref: bool = false
	for fv in _v6_ledger(snap):
		if typeof(fv) != TYPE_DICTIONARY: continue
		var f: Dictionary = fv as Dictionary
		var k: String = str(f.get("kind", ""))
		var sid: int = 0
		if k == "opening_food" and int(f.get("topup_he", 0)) > 0:
			sid = int(f.get("store_fact_id", 0)); o_count += 1
		elif k == "cattle_bonus_harvest" and int(f.get("stored_he", 0)) > 0:
			sid = int(f.get("store_fact_id", 0)); c_count += 1
		else:
			continue
		if not stores.has(sid): bad_ref = true
		refs[sid] = int(refs.get(sid, 0)) + 1
	var e_count: int = 0
	for sid2 in stores.keys():
		if str((stores[sid2] as Dictionary).get("reason", "")) == "external_store": e_count += 1
	var bijective: bool = not bad_ref and refs.size() == stores.size() and (o_count + c_count) == stores.size()
	for sid3 in refs.keys():
		if int(refs[sid3]) != 1: bijective = false
	return {"ok": bijective and e_count == o_count + c_count, "stores": stores.size(), "o": o_count, "c": c_count, "external": e_count, "bad_ref": bad_ref}

# 独立求和同一快照的年末人口（直接遍历 cohorts 的男女年龄数组，不调用 economy_v6.total_population）。
func _cohort_population(snap: Dictionary, rid: String) -> int:
	var regs: Dictionary = ((snap.get("economy", {}) as Dictionary).get("state", {}) as Dictionary).get("regions", {}) as Dictionary
	var r: Dictionary = regs.get(rid, {}) as Dictionary
	var total: int = 0
	for cv in (r.get("cohorts", []) as Array):
		if typeof(cv) != TYPE_DICTIONARY: continue
		var c: Dictionary = cv as Dictionary
		for v in (c.get("male_age_counts", []) as Array): total += int(v)
		for v in (c.get("female_age_counts", []) as Array): total += int(v)
	return total

# 独立按已知 FNV-1a/乘法混合公式推导 v6 围猎种子，不调用 EconomyV6.derive_hunt_seed 或 _hunt_roll。
func _independent_hunt_seed(seed_base: int, salt: String) -> int:
	var h: int = 2166136261
	for i in range(salt.length()):
		h = h ^ salt.unicode_at(i)
		h = (h * 16777619) & 0xFFFFFFFF
	var s: int = ((abs(int(seed_base)) * 2654435761) + h) & 0x7FFFFFFF
	if s == 0: s = 0x4D595DF4
	return s

func _independent_hunt_rolls(snap: Dictionary, live: Dictionary, draws: int) -> Dictionary:
	var seed_v: int = _independent_hunt_seed(int((snap.get("rules", {}) as Dictionary).get("seed", 0)), str(live["hunt_rng_salt"]))
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_v
	var rolls: Array = []
	for i in range(draws):
		rolls.append(int(rng.randi_range(0, int(live["hunt_roll_max"]))))
	return {"seed": seed_v, "rolls": rolls, "state": str(rng.state)}

func _live_formula_ok(f: Dictionary, live: Dictionary, prev_wool: int, has_prev_wool: bool, month_population: int) -> bool:
	var heads: Dictionary = f.get("heads_snapshot", {}) as Dictionary
	var sat: int = int(f.get("labor_sat_bp", 0))
	var roll: int = int(f.get("hunt_roll", 0))
	var coef: Dictionary = live["labor_days_per_100_head_month"] as Dictionary
	var labor_sum: int = 0
	for a in ANIMALS:
		labor_sum += int(heads.get(a, 0)) * int(coef[a])
	var req: int = (labor_sum + 99) / 100
	var hp: int = int(heads.get("pig", 0)); var hc: int = int(heads.get("cattle", 0)); var hk: int = int(heads.get("chicken", 0))
	var hh: int = int(heads.get("horse", 0)); var hd: int = int(heads.get("dog", 0)); var hs: int = int(heads.get("sheep", 0))
	var meat_coef: Dictionary = live["meat_he_per_head_month"] as Dictionary
	var pork: int = (hp * int(meat_coef["pig"]) * sat) / 10000
	var egg: int = (hk * int(meat_coef["chicken"]) * sat) / 10000
	var mutton: int = (hs * int(meat_coef["sheep"]) * sat) / 10000
	var hunt_raw: int = (hd * int(live["hunt_meat_he_per_dog_max"]) * roll) / int(live["hunt_roll_max"])
	var hunt: int = (hunt_raw * sat) / 10000
	var production: int = pork + egg + mutton + hunt
	var mb: int = int(f.get("meat_before_production_he", 0))
	var cap_meat: int = int(live["meat_storage_cap_he"])
	var ma: int = mini(cap_meat, mb + production)
	var hide_added: int = (hc * int(live["cattle_hide_units_per_head_month"]) * sat) / 10000
	var feather_added: int = (hk * int(live["arrow_feather_units_per_chicken_month"]) * sat) / 10000
	var wool_added: int = (hs * int(live["wool_units_per_sheep_month"]) * sat) / 10000
	var wb: int = int(f.get("wool_stock_before_winter_units", 0))
	var wn: int = int(f.get("winter_wool_need_units", 0))
	var wc: int = int(f.get("winter_wool_consumed_units", 0))
	var ws: int = int(f.get("winter_wool_shortfall_units", 0))
	var wa: int = int(f.get("wool_stock_after_units", 0))
	var winter_months: Array = live["winter_months"] as Array
	var per_person: int = int(live["winter_wool_units_per_person_month"])
	var month_pop: int = int(month_population)
	var good: bool = req == int(f.get("labor_required_days", -1))
	good = good and sat == (mini(10000, (int(f.get("labor_allocated_days", 0)) * 10000) / req) if req > 0 else 10000)
	good = good and bool(f.get("labor_shortfall_flag", false)) == (int(f.get("labor_allocated_days", 0)) < req)
	good = good and pork == int(f.get("pork_meat_he", -1)) and egg == int(f.get("egg_meat_he", -1)) and mutton == int(f.get("mutton_meat_he", -1))
	good = good and hunt_raw == int(f.get("hunt_raw_he", -1)) and hunt == int(f.get("hunt_meat_he", -1)) and production == int(f.get("meat_production_he", -1))
	good = good and ma == int(f.get("meat_after_production_he", -1)) and (mb + production - ma) == int(f.get("meat_overflow_he", -1))
	good = good and hide_added == int(f.get("cattle_hide_added_units", -1)) and feather_added == int(f.get("arrow_feather_added_units", -1)) and wool_added == int(f.get("wool_added_units", -1))
	if winter_months.has(int(f.get("month", 0))):
		good = good and month_pop >= 0 and wn == month_pop * per_person
	else:
		good = good and wn == 0 and wc == 0 and ws == 0
	good = good and wc == mini(wb, wn) and ws == wn - wc and wa == wb - wc
	if has_prev_wool:
		good = good and wb == prev_wool + wool_added
	else:
		good = good and wb - wool_added >= 0
	var manure_coef: Dictionary = live["manure_units_per_100_head_month"] as Dictionary
	var manure_sum: int = hp * int(manure_coef["pig"]) + hc * int(manure_coef["cattle"]) + hk * int(manure_coef["chicken"]) + hh * int(manure_coef["horse"]) + hd * int(manure_coef["dog"]) + hs * int(manure_coef["sheep"])
	var manure_base: int = manure_sum / 100
	var manure_added: int = (manure_base * sat) / 10000
	var cattle_bp: int = mini(int(live["cattle_harvest_bonus_cap_bp"]), (hc * int(live["cattle_harvest_bonus_bp_per_head"]) * sat) / 10000)
	var dog_pts: int = mini(int(live["dog_governance_cap_points"]), (hd * int(live["dog_governance_points_per_dog"]) * sat) / 10000)
	good = good and manure_base == int(f.get("manure_base_units", -1)) and manure_added == int(f.get("manure_added_units", -1))
	good = good and int(f.get("amendments_manure_after_units", -1)) == int(f.get("amendments_manure_before_units", -2)) + manure_added
	good = good and cattle_bp == int(f.get("cattle_harvest_bonus_bp", -1)) and dog_pts == int(f.get("dog_governance_points", -1))
	return good

func _diet_formula_ok(f: Dictionary, diet: Dictionary, old_by_id: Dictionary) -> bool:
	var rid: String = str(f.get("region_id", ""))
	var ids: Array = f.get("withdrawal_fact_ids", []) as Array
	var gen: int = 0; var rel: int = 0; var old_grain: int = 0
	var kinds_map: Dictionary = {}
	var seen_ids: Dictionary = {}
	var good: bool = true
	for idv in ids:
		var wid: int = int(idv)
		if seen_ids.has(wid): good = false
		seen_ids[wid] = true
		var wf: Dictionary = old_by_id.get(wid, {}) as Dictionary
		if wf.is_empty() or str(wf.get("kind", "")) != "withdrawal" or str(wf.get("region_id", "")) != rid: good = false; continue
		var acct: String = str(wf.get("account", "")); var rsn: String = str(wf.get("reason", ""))
		var allowed_wr: bool = (acct == "general" and rsn == "food") or (acct == "relief" and rsn == "relief_food")
		if not allowed_wr: good = false
		var lines: Array = wf.get("withdrawals", []) as Array
		var wsum: int = 0
		for mv in lines:
			var md: Dictionary = mv as Dictionary
			var q: int = int(md.get("quantity_he", -1))
			if q <= 0: good = false
			wsum += q
			if acct == "general": gen += q
			elif acct == "relief": rel += q
			kinds_map[str(md.get("crop_id", ""))] = true
			if int(md.get("age_days", 0)) > int(diet["stale_after_days"]): old_grain += q
		if wsum != int(wf.get("qty_he", -1)): good = false
	var kinds: Array = kinds_map.keys(); kinds.sort()
	var D: int = int(f.get("demand_he", 0)); var G: int = int(f.get("grain_he", 0)); var M: int = int(f.get("meat_eaten_he", 0))
	var MB: int = int(f.get("meat_stock_before_he", 0)); var MA: int = int(f.get("meat_stock_after_he", 0))
	var sb: int = int(f.get("satiety_before", -1)); var sa: int = int(f.get("satiety_after", -1))
	var hb: int = int(f.get("diet_health_before", -1)); var ha: int = int(f.get("diet_health_after", -1))
	good = good and D >= 0 and gen == int(f.get("grain_general_he", -1)) and rel == int(f.get("grain_relief_he", -1)) and G == gen + rel
	good = good and old_grain == int(f.get("old_grain_he", -1)) and kinds == f.get("grain_crop_kinds", [])
	if D == 0:
		good = good and G == 0 and M == 0 and MB == MA and sa == sb and ha == hb and ids.is_empty()
	else:
		var target_bp: int = int(diet["meat_target_bp"])
		var P: int = mini(MB, (D * target_bp + 9999) / 10000)
		var gap: int = D - P - G
		var X: int = mini(MB - P, gap)
		var Me: int = P + X
		var T: int = G + Me
		var s_after_e: int = mini(100, sb + int(diet["satiety_recovery_points"]))
		if T != D:
			var deficit: int = D - T
			var loss: int = (deficit * int(diet["satiety_loss_full_gap_points"]) + D - 1) / D
			s_after_e = maxi(0, sb - loss)
		var diversity: int = mini(int(diet["diversity_points_per_crop"]) * int(diet["max_edible_crop_kinds"]), int(diet["diversity_points_per_crop"]) * kinds.size())
		var fresh: int = 0
		if G > 0: fresh = int(diet["freshness_points_max"]) - (old_grain * int(diet["freshness_points_max"]) + G - 1) / G
		var share_bp: int = (Me * 10000) / D
		var meat_pts: int = mini(int(diet["meat_points_max"]), (share_bp * int(diet["meat_points_max"])) / target_bp)
		good = good and M == Me and MA == MB - M and sa == s_after_e and ha == diversity + fresh + meat_pts
	return good

func _run() -> void:
	print("== W3-09 不变量与回归测试 ==")
	var l4: Dictionary = EconomyLoader.load_tables_v4()
	var l6: Dictionary = EconomyLoader.load_tables_v6()
	var l7: Dictionary = EconomyLoader.load_tables_v7()
	if not ok("装载 v4 表", l4) or not ok("装载 v6 表", l6) or not ok("装载 v7 表", l7):
		_finish(); return
	t4 = l4["tables"]; t6 = l6["tables"]; t7 = l7["tables"]
	clock = DataCatalog.load_clock_config()["data"]
	reg = DataCatalog.load_state_registry()["data"]

	# ---------- 固定真实夹具 ----------
	var s6n: RefCounted = EconomySession.create_v6(42, clock, reg, "QIN", t6, {})["session"]
	if not ok("夹具：create_v6 seed42 QIN run_days(29)", s6n.run_days(29)): _finish(); return
	var snap_day30: Dictionary = s6n.snapshot()
	var view_day30: Dictionary = s6n.economy_report_view()
	var day30_clock: Dictionary = snap_day30["rules"]["clock"]
	ck("day30 未结快照：时钟 -770-01-30 且可 from_snapshot_v6 恢复", int(day30_clock["year"]) == -770 and int(day30_clock["month"]) == 1 and int(day30_clock["day"]) == 30)
	var r30: Dictionary = EconomySession.from_snapshot_v6(snap_day30, reg, t6)
	ck("day30 未结快照可信重演成功且规范文本逐字相等", bool(r30.get("ok", false)) and _canon((r30.get("session", null) as RefCounted).snapshot()) == _canon(snap_day30), str(r30.get("error", "")))
	if not ok("夹具：day30 推进 1 日到 -770-02-01", s6n.run_days(1)): _finish(); return
	var snap_m1: Dictionary = s6n.snapshot()
	var view_m1: Dictionary = s6n.economy_report_view()
	ck("跨月后 -770-02-01 快照可 from_snapshot_v6 恢复", bool(EconomySession.from_snapshot_v6(snap_m1, reg, t6).get("ok", false)))
	var s6fresh: RefCounted = EconomySession.create_v6(42, clock, reg, "QIN", t6, {})["session"]
	if not ok("夹具：独立重跑 run_days(30)", s6fresh.run_days(30)): _finish(); return
	ck("I-07 同 genesis/种子/输入 30 日重跑规范文本逐字相等", _canon(s6fresh.snapshot()) == _canon(snap_m1))
	var clone_m1_r: Dictionary = EconomySession.from_snapshot_v6(snap_m1, reg, t6)
	if ok("I-07 月终快照 from_snapshot_v6 建克隆", clone_m1_r):
		var s6c: RefCounted = clone_m1_r["session"]
		var orig_run: Dictionary = s6n.run_days(30)
		var clone_run: Dictionary = s6c.run_days(30)
		ck("I-07 快照续跑 30 日与不中断续跑终态逐字一致", bool(orig_run.get("ok", false)) and bool(clone_run.get("ok", false)) and _canon(s6c.snapshot()) == _canon(s6n.snapshot()))

	var s6h: RefCounted = EconomySession.create_v6(42, clock, reg, "QIN", t6, {})["session"]
	if not ok("夹具：v6 run_days(330)", s6h.run_days(330)): _finish(); return
	if not ok("夹具：v6 公开 harvest qin_qixi_p02", s6h.economy_request({"kind": "harvest", "region_id": "qin_qixi", "plot_id": "qin_qixi_p02"})): _finish(); return
	var snap_h: Dictionary = s6h.snapshot()
	var view_h: Dictionary = s6h.economy_report_view()
	var scope_h: Dictionary = _scope("-770-01", "-770-12")
	var bh: Dictionary = _build(snap_h, view_h, scope_h, "actual")
	if not ok("夹具：真实 v6 harvest 快照 Builder 报告", bh): _finish(); return
	var hrep: Dictionary = bh["report"]
	var hsnap_before: String = _canon(snap_h)
	var hview_before: String = _canon(view_h)

	var s6z: RefCounted = EconomySession.create_v6(42, clock, reg, "QIN", t6, {})["session"]
	s6z.set_livestock("qin_qixi", "cattle", 0)
	s6z.set_livestock("qin_weibei", "cattle", 0)
	var z_run: Dictionary = s6z.run_days(330)
	var z_harv: Dictionary = s6z.economy_request({"kind": "harvest", "region_id": "qin_qixi", "plot_id": "qin_qixi_p02"})
	if not ok("夹具：零牛粮 run_days(330)", z_run) or not ok("夹具：零牛粮 harvest", z_harv):
		_finish(); return
	var snap_z: Dictionary = s6z.snapshot()

	# 合法公开策略触发真实短缺：qin_qixi 羊=0/猪=60，运行 1080 日（不注入任何非法状态）。
	var s6sh: RefCounted = EconomySession.create_v6(42, clock, reg, "QIN", t6, {})["session"]
	if not ok("夹具：短缺策略 set_livestock sheep=0", s6sh.set_livestock("qin_qixi", "sheep", 0)) or not ok("夹具：短缺策略 set_livestock pig=60", s6sh.set_livestock("qin_qixi", "pig", 60)):
		_finish(); return
	if not ok("夹具：合法短缺策略 run_days(1080)", s6sh.run_days(1080)): _finish(); return
	var snap_sh: Dictionary = s6sh.snapshot()

	var s7: RefCounted = EconomySession.create_v7(42, clock, reg, "QIN", t7, {})["session"]
	if not ok("夹具：create_v7 seed42 QIN run_days(30)", s7.run_days(30)): _finish(); return
	var snap7: Dictionary = s7.snapshot()
	var view7: Dictionary = s7.economy_report_view()
	var scope7: Dictionary = _scope("-770-01", "-770-02")
	var b7: Dictionary = _build(snap7, view7, scope7, "actual")
	if not ok("I-09 真实 v7 快照 Builder 报告", b7): _finish(); return
	var rep7: Dictionary = b7["report"]

	# ---------- I-01 类型/有限域/已废止字段 ----------
	print("-- I-01 类型、有限域与已废止字段 --")
	var live: Dictionary = t6["livestock_params"]
	var cap_meat: int = int(live["meat_storage_cap_he"])
	var cap_bp: int = int(live["cattle_harvest_bonus_cap_bp"])
	var cap_dog: int = int(live["dog_governance_cap_points"])
	var domain_ok: bool = true
	var has_dm: bool = false
	var has_lm: bool = false
	var note_ok: bool = true
	for fv in _v6_ledger(snap_h):
		var f: Dictionary = fv as Dictionary
		var k: String = str(f.get("kind", ""))
		if k == "diet_month":
			has_dm = true
			for key in ["satiety_before", "satiety_after", "diet_health_before", "diet_health_after"]:
				if typeof(f.get(key, null)) != TYPE_INT or int(f[key]) < 0 or int(f[key]) > 100: domain_ok = false
			if typeof(f.get("meat_stock_after_he", null)) != TYPE_INT or int(f["meat_stock_after_he"]) < 0: domain_ok = false
		elif k == "livestock_month":
			has_lm = true
			var hs: Dictionary = f.get("heads_snapshot", {}) as Dictionary
			if hs.keys().size() != 6: domain_ok = false
			for a in ANIMALS:
				if typeof(hs.get(a, null)) != TYPE_INT or int(hs[a]) < 0: domain_ok = false
			if int(f.get("meat_after_production_he", -1)) < 0 or int(f.get("meat_after_production_he", -1)) > cap_meat: domain_ok = false
			if int(f.get("cattle_harvest_bonus_bp", -1)) < 0 or int(f.get("cattle_harvest_bonus_bp", -1)) > cap_bp: domain_ok = false
			if int(f.get("dog_governance_points", -1)) < 0 or int(f.get("dog_governance_points", -1)) > cap_dog: domain_ok = false
			if int(f.get("manure_base_units", -1)) < 0 or int(f.get("manure_added_units", -1)) < 0: domain_ok = false
	ck("I-01 v6 有真实 livestock_month/diet_month", has_lm and has_dm)
	ck("I-01 satiety/diet_health∈[0,100]整数、头数非负、肉池/BP/狗点/粪肥有限域", domain_ok)
	var state_regs: Dictionary = snap_h["economy"]["state"]["regions"] as Dictionary
	var state_ok: bool = true
	for rid in state_regs.keys():
		var sr: Dictionary = state_regs[rid] as Dictionary
		for k2 in ["satiety", "diet_health"]:
			if typeof(sr.get(k2, null)) != TYPE_INT or int(sr[k2]) < 0 or int(sr[k2]) > 100: state_ok = false
		var agro: Dictionary = ((snap_h["economy"]["state"]["agronomy"] as Dictionary).get("regions", {}) as Dictionary).get(rid, {}) as Dictionary
		var manure: Variant = ((agro.get("amendments", {}) as Dictionary).get("manure_units", null))
		if typeof(manure) != TYPE_INT or int(manure) < 0: state_ok = false
	for rid in (snap_h["w3_extra"]["v6"]["state"]["regions"] as Dictionary).keys():
		var vr: Dictionary = snap_h["w3_extra"]["v6"]["state"]["regions"][rid] as Dictionary
		if int(vr.get("meat_stock_he", -1)) < 0 or int(vr.get("meat_stock_he", -1)) > cap_meat: state_ok = false
		var svc: Dictionary = vr.get("services", {}) as Dictionary
		if int(svc.get("cattle_harvest_bonus_bp", -1)) > cap_bp or int(svc.get("dog_governance_points", -1)) > cap_dog: state_ok = false
		var sr2: Dictionary = vr.get("strategic_resources", {}) as Dictionary
		for sk in ["cattle_hide_units", "arrow_feather_units", "wool_units"]:
			if int(sr2.get(sk, -1)) < 0: state_ok = false
	ck("I-01 旧态 satiety/diet_health/粪肥与 v6 态肉池/服务/战略资源有限域一致", state_ok)
	var v6_state_keys_ok: bool = true
	for rid in (snap_h["w3_extra"]["v6"]["state"]["regions"] as Dictionary).keys():
		var kr: Array = (snap_h["w3_extra"]["v6"]["state"]["regions"][rid] as Dictionary).keys()
		kr.sort()
		if kr != ["heads", "last_fact_id", "last_labor", "last_settled_ym", "meat_stock_he", "services", "strategic_resources"]: v6_state_keys_ok = false
	ck("I-01 v6 区域态键集固定，无年龄性别/草料/繁殖/死亡字段", v6_state_keys_ok)
	var report_clean_6: bool = not _has_banned_key(hrep, BANNED_LEGACY_KEYS)
	var report_clean_7: bool = not _has_banned_key(rep7, BANNED_LEGACY_KEYS)
	ck("I-01 v6/v7 报告 AST/键清单无已废止能量蛋白/疾病/逃荒/草料/繁殖/屠宰/死亡指标", report_clean_6 and report_clean_7)
	ck("I-01 低 satiety/diet_health 只投影指标、不推导死亡/逃荒/疾病", _section(hrep, "diet_month").get("metric_note", "").contains("不合成平均健康度"))

	# ---------- I-02 旧粮仓/农艺 ----------
	print("-- I-02 旧粮仓/农艺不变量 --")
	var hgrain: Dictionary = _find_old(snap_h, "harvest_yield", func(f): return str(f.get("output_kind", "")) == "grain")
	var hg_ok: bool = not hgrain.is_empty() and str(hgrain.get("inventory_posting_status", "")) == "POSTED_W3_04_GRANARY" and typeof(hgrain.get("output_units", null)) == TYPE_INT and int(hgrain["output_units"]) >= 0 and typeof(hgrain.get("seed_reserved_he", null)) == TYPE_INT and int(hgrain["seed_reserved_he"]) >= 0 and not hgrain.has("seed_used_he") and not hgrain.has("v3_net_he") and not hgrain.has("v3_net_harvest_he")
	ck("I-02 真实籽粒 harvest POSTED、output_units/seed_reserved_he 字段真实且无 seed_used_he/v3_net*", hg_ok)
	var yb: Dictionary = hgrain.get("yield_breakdown", {}) as Dictionary
	var yb_ok: bool = ["gross_candidate_he", "field_harvest_loss_he", "net_harvest_he", "sown_area_mu"].all(func(k): return typeof(yb.get(k, null)) == TYPE_INT and int(yb[k]) >= 0) and int(yb.get("net_harvest_he", -1)) == int(hgrain.get("output_units", -2)) and int(yb.get("gross_candidate_he", 0)) - int(yb.get("field_harvest_loss_he", 0)) == int(yb.get("net_harvest_he", -1))
	ck("I-02 yield_breakdown 四真实字段整数且毛产-田损=净产=output_units", yb_ok)
	var pend: Dictionary = snap_h.duplicate(true)
	for fv in _old_ledger(pend):
		if str((fv as Dictionary).get("kind", "")) == "harvest_yield" and int((fv as Dictionary).get("output_units", -1)) == int(hgrain.get("output_units", -2)):
			(fv as Dictionary)["inventory_posting_status"] = "PENDING_W3_04_NOT_POSTED"
			break
	var pr_pend: Dictionary = EconomySession.from_snapshot_v6(pend, reg, t6)
	ck("I-02 籽粒收获回滚 PENDING 拒 GRANARY_REPLAY_UNPOSTED_GRAIN_HARVEST", exact_err(pr_pend, "GRANARY_REPLAY_UNPOSTED_GRAIN_HARVEST"), str(pr_pend.get("error", "")))
	ck("I-02 day30 当月未结合法且 -770-01 月结后继续运行不破坏 marker 约束", bool(r30.get("ok", false)) and bool(EconomySession.from_snapshot_v6(snap_m1, reg, t6).get("ok", false)))

	# ---------- I-03 全账 store 多重集守恒与配对 ----------
	print("-- I-03 全账 store 双射与 genesis/牛粮配对 --")
	var bij: Dictionary = _store_bijection(snap_h)
	ck("I-03 全账 store 多重集 S/O/C 带重数双射、external_store 恰等于 O⊎C", bool(bij.get("ok", false)), str(bij))
	var open_f: Dictionary = _find_v6(snap_h, "opening_food", func(f): return int(f.get("topup_he", 0)) > 0)
	var open_store: Dictionary = _find_old(snap_h, "store", func(f): return int(f.get("fact_id", -1)) == int(open_f.get("store_fact_id", -2)))
	var bonus_f: Dictionary = _find_v6(snap_h, "cattle_bonus_harvest", func(f): return int(f.get("stored_he", 0)) > 0)
	var bonus_store: Dictionary = _find_old(snap_h, "store", func(f): return int(f.get("fact_id", -1)) == int(bonus_f.get("store_fact_id", -2)))
	var bonus_harv: Dictionary = _find_old(snap_h, "harvest_yield", func(f): return int(f.get("fact_id", -1)) == int(bonus_f.get("harvest_fact_id", -2)))
	var pair_ok: bool = not open_f.is_empty() and not open_store.is_empty() and str(open_store.get("reason", "")) == "external_store" and str(open_store.get("account", "")) == "general" and str(open_store.get("region_id", "")) == str(open_f.get("region_id", "")) and str(open_store.get("crop_id", "")) == str(open_f.get("crop_id", "")) and int(open_store.get("source_fact_id", -1)) == 0 and int(open_store.get("qty_he", -1)) == int(open_f.get("topup_he", -2))
	pair_ok = pair_ok and not bonus_f.is_empty() and not bonus_store.is_empty() and not bonus_harv.is_empty() and str(bonus_store.get("reason", "")) == "external_store" and str(bonus_store.get("account", "")) == "general" and int(bonus_store.get("source_fact_id", -1)) == int(bonus_harv.get("fact_id", -2)) and int(bonus_store.get("qty_he", -1)) == int(bonus_f.get("stored_he", -2)) and str(bonus_f.get("region_id", "")) == str(bonus_store.get("region_id", "")) and str(bonus_f.get("crop_id", "")) == str(bonus_store.get("crop_id", ""))
	ck("I-03 opening_food 配对 source_fact_id=0/qty=topup；cattle_bonus 配对 source_fact_id=harvest_fact_id/qty=stored_he", pair_ok)
	var zbon: Dictionary = _find_v6(snap_z, "cattle_bonus_harvest", func(f): return int(f.get("bp", -1)) == 0 or int(f.get("stored_he", -1)) == 0)
	ck("I-04 零牛粮仍落零值 cattle_bonus_harvest 且 store_fact_id=0/stored_he=0", not zbon.is_empty() and int(zbon.get("stored_he", -1)) == 0 and int(zbon.get("store_fact_id", -1)) == 0 and str(zbon.get("pair_status", "")) == "")
	var bad_open: Dictionary = snap_h.duplicate(true)
	var bo_i: int = -1
	for i in range(_old_ledger(bad_open).size()):
		if int((_old_ledger(bad_open)[i] as Dictionary).get("fact_id", -1)) == int(open_store.get("fact_id", -2)): bo_i = i
	if bo_i >= 0: (_old_ledger(bad_open)[bo_i] as Dictionary)["source_fact_id"] = int(open_f.get("fact_id", -1))
	var rbo: Dictionary = EconomySession.from_snapshot_v6(bad_open, reg, t6)
	ck("I-03 opening_food 配对 store 的 source_fact_id 写成 opening 自身 id 拒 V6_REPLAY_STORE_BINDING_MISMATCH", exact_err(rbo, "V6_REPLAY_STORE_BINDING_MISMATCH"), str(rbo.get("error", "")))
	var bad_bon: Dictionary = snap_h.duplicate(true)
	var bb_i: int = -1
	for i in range(_old_ledger(bad_bon).size()):
		if int((_old_ledger(bad_bon)[i] as Dictionary).get("fact_id", -1)) == int(bonus_store.get("fact_id", -2)): bb_i = i
	if bb_i >= 0: (_old_ledger(bad_bon)[bb_i] as Dictionary)["source_fact_id"] = int(bonus_f.get("fact_id", -1))
	var rbb: Dictionary = EconomySession.from_snapshot_v6(bad_bon, reg, t6)
	ck("I-03 牛粮 store 的 source_fact_id 写成 v6 event id 拒 V6_REPLAY_STORE_BINDING_MISMATCH", exact_err(rbb, "V6_REPLAY_STORE_BINDING_MISMATCH"), str(rbb.get("error", "")))
	var extra_store: Dictionary = snap_h.duplicate(true)
	var el: Array = _old_ledger(extra_store)
	el.append({"fact_id": el.size() + 1, "kind": "store", "region_id": "qin_qixi", "crop_id": "millet", "account": "general", "qty_he": 1, "reason": "external_store", "source_fact_id": 0, "date": {"year": -770, "month": 12, "day": 1}})
	extra_store["economy"]["next_fact_id"] = el.size() + 1
	var rex: Dictionary = EconomySession.from_snapshot_v6(extra_store, reg, t6)
	ck("I-03 额外未配对 external_store 追加账尾被重演拒收", not bool(rex.get("ok", true)) and str(rex.get("code", "")).begins_with("V6_REPLAY_"), "code=%s err=%s" % [str(rex.get("code", "")), str(rex.get("error", ""))])
	var testinj: Dictionary = snap_h.duplicate(true)
	var tl: Array = _old_ledger(testinj)
	tl.append({"fact_id": tl.size() + 1, "kind": "store", "region_id": "qin_qixi", "crop_id": "millet", "account": "general", "qty_he": 1, "reason": "test_injection", "source_fact_id": 0, "date": {"year": -770, "month": 12, "day": 1}})
	testinj["economy"]["next_fact_id"] = tl.size() + 1
	var rtij: Dictionary = EconomySession.from_snapshot_v6(testinj, reg, t6)
	ck("I-06 旧账尾追加 test_injection store 拒 V6_REPLAY_STORE_REASON_FORBIDDEN", exact_err(rtij, "V6_REPLAY_STORE_REASON_FORBIDDEN"), str(rtij.get("error", "")))

	# ---------- I-04 月结闭合/公式/跨表 ----------
	print("-- I-04 月结闭合与跨表 --")
	var diet_ok: bool = true
	var live_ok: bool = true
	var live_by: Dictionary = {}
	var old_by_id: Dictionary = {}
	for fv in _old_ledger(snap_h):
		if typeof(fv) == TYPE_DICTIONARY and str((fv as Dictionary).get("kind", "")) == "withdrawal":
			old_by_id[int((fv as Dictionary).get("fact_id", -1))] = fv
	var prev_wool_by_rid: Dictionary = {}
	var last_wool_by_rid: Dictionary = {}
	var diet_ref_count: Dictionary = {}
	var diet_params: Dictionary = t6["diet_params"] as Dictionary
	var live_params: Dictionary = t6["livestock_params"] as Dictionary
	# snap_h 不含人口变动事实：从同一快照的 cohorts 独立求和得到的即各月当周全部人口。
	var pop_by_rid: Dictionary = {}
	var pop_has_mutation: bool = false
	for ridp in (snap_h["economy"]["state"]["regions"] as Dictionary).keys():
		pop_by_rid[str(ridp)] = _cohort_population(snap_h, str(ridp))
	for fvp in _old_ledger(snap_h):
		if typeof(fvp) == TYPE_DICTIONARY and ["birth", "death", "hidden", "return", "transfer", "age_move"].has(str((fvp as Dictionary).get("kind", ""))):
			pop_has_mutation = true
	ck("I-04 人口夹具：snap_h 无人口变动事实，独立求和 snap_h 终态 cohorts 即各月当周全部人口且两城为正", not pop_has_mutation and pop_by_rid.size() == 2 and int(pop_by_rid.get("qin_qixi", 0)) > 0 and int(pop_by_rid.get("qin_weibei", 0)) > 0, JSON.stringify(pop_by_rid))
	var winter_need_ok: bool = true
	var winter_need_neg_rejected: bool = true
	var winter_need_checked: int = 0
	for fv in _v6_ledger(snap_h):
		var f: Dictionary = fv as Dictionary
		if str(f.get("kind", "")) == "livestock_month":
			live_by["%s|%d|%d" % [str(f.get("region_id", "")), int(f.get("year", 0)), int(f.get("month", 0))]] = f
			var D: int = int(f.get("labor_required_days", 0)); var A: int = int(f.get("labor_allocated_days", 0)); var SAT: int = int(f.get("labor_sat_bp", 0))
			if D < 0 or A < 0 or A > D or SAT != (mini(10000, (A * 10000) / D) if D > 0 else 10000): live_ok = false
			if bool(f.get("labor_shortfall_flag", false)) != (A < D): live_ok = false
			var mb: int = int(f.get("meat_before_production_he", 0)); var mp: int = int(f.get("meat_production_he", 0)); var ma: int = int(f.get("meat_after_production_he", 0)); var mo: int = int(f.get("meat_overflow_he", 0))
			if mp != int(f.get("pork_meat_he", 0)) + int(f.get("egg_meat_he", 0)) + int(f.get("mutton_meat_he", 0)) + int(f.get("hunt_meat_he", 0)): live_ok = false
			if ma != mini(cap_meat, mb + mp) or mo != mb + mp - ma: live_ok = false
			var wb: int = int(f.get("wool_stock_before_winter_units", 0)); var wn: int = int(f.get("winter_wool_need_units", 0)); var wc: int = int(f.get("winter_wool_consumed_units", 0)); var wa: int = int(f.get("wool_stock_after_units", 0)); var ws: int = int(f.get("winter_wool_shortfall_units", 0))
			if wc != mini(wb, wn) or wa != wb - wc or ws != wn - wc: live_ok = false
			if int(f.get("amendments_manure_after_units", -1)) != int(f.get("amendments_manure_before_units", -2)) + int(f.get("manure_added_units", -3)): live_ok = false
			var lrid: String = str(f.get("region_id", ""))
			var has_prev: bool = prev_wool_by_rid.has(lrid)
			var pop_at_month: int = int(pop_by_rid.get(lrid, -1))
			if not _live_formula_ok(f, live_params, int(prev_wool_by_rid.get(lrid, 0)), has_prev, pop_at_month): live_ok = false
			if (live_params["winter_months"] as Array).has(int(f.get("month", 0))):
				winter_need_checked += 1
				var expected_need: int = pop_at_month * int(live_params["winter_wool_units_per_person_month"])
				if int(f.get("winter_wool_need_units", -1)) != expected_need: winter_need_ok = false
				# 负例：need+1，并把消耗/短缺/月末库存调整为账面自洽，仍必须被人口×系数重算拒绝。
				var bad_need: Dictionary = f.duplicate(true)
				var new_wn: int = int(f.get("winter_wool_need_units", 0)) + 1
				var wb0: int = int(f.get("wool_stock_before_winter_units", 0))
				var new_wc: int = mini(wb0, new_wn)
				bad_need["winter_wool_need_units"] = new_wn
				bad_need["winter_wool_consumed_units"] = new_wc
				bad_need["winter_wool_shortfall_units"] = new_wn - new_wc
				bad_need["wool_stock_after_units"] = wb0 - new_wc
				if _live_formula_ok(bad_need, live_params, int(prev_wool_by_rid.get(lrid, 0)), has_prev, pop_at_month):
					winter_need_neg_rejected = false
			prev_wool_by_rid[lrid] = wa
			last_wool_by_rid[lrid] = wa
		elif str(f.get("kind", "")) == "diet_month":
			var D2: int = int(f.get("demand_he", 0)); var G: int = int(f.get("grain_he", 0)); var M: int = int(f.get("meat_eaten_he", 0)); var MB: int = int(f.get("meat_stock_before_he", 0)); var MA: int = int(f.get("meat_stock_after_he", 0))
			if G != int(f.get("grain_general_he", 0)) + int(f.get("grain_relief_he", 0)): diet_ok = false
			if G < 0 or M < 0 or G + M > D2 or MA != MB - M or M > mini(MB, D2): diet_ok = false
			if D2 == 0 and (M != 0 or not (f.get("withdrawal_fact_ids", []) as Array).is_empty()): diet_ok = false
			if int(f.get("meat_stock_before_he", -1)) != int((live_by.get("%s|%d|%d" % [str(f.get("region_id", "")), int(f.get("year", 0)), int(f.get("month", 0))], {}) as Dictionary).get("meat_after_production_he", -2)): diet_ok = false
			if not _diet_formula_ok(f, diet_params, old_by_id): diet_ok = false
			for idv in (f.get("withdrawal_fact_ids", []) as Array):
				diet_ref_count[int(idv)] = int(diet_ref_count.get(int(idv), 0)) + 1
	var final_v6_regions: Dictionary = snap_h["w3_extra"]["v6"]["state"]["regions"] as Dictionary
	for rid in last_wool_by_rid.keys():
		if int((final_v6_regions.get(rid, {}) as Dictionary).get("strategic_resources", {}).get("wool_units", -1)) != int(last_wool_by_rid[rid]): live_ok = false
	if diet_ref_count.size() != old_by_id.size():
		diet_ok = false
	for wid in old_by_id.keys():
		if int(diet_ref_count.get(wid, 0)) != 1: diet_ok = false
	ck("I-04 六畜月结逐字段公式重算：劳力/六畜产肉/围猎/肉池上限与溢出/战略资源/羊毛链与终态/粪肥/服务", live_ok)
	ck("I-04 膳食月结逐字段公式重算：支取双射、G=gen+relief、M=P+X、饱食/健康三项得分/新旧粮/肉池链/缺口，D=0 不外食", diet_ok)
	ck("I-04 冬月羊毛需求独立重算=当周全部人口×表系数；同步调整消耗/短缺/月末库存后的 need+1 负例仍被拒", winter_need_checked > 0 and winter_need_ok and winter_need_neg_rejected, "checked=%d need_ok=%s neg_rejected=%s" % [winter_need_checked, str(winter_need_ok), str(winter_need_neg_rejected)])
	var bonus_math_ok: bool = not bonus_f.is_empty() and not bonus_harv.is_empty() and int(bonus_f.get("v3_net_harvest_he", -1)) == int(bonus_harv.get("output_units", -2)) and int(bonus_f.get("bonus_he", -1)) == (int(bonus_f.get("v3_net_harvest_he", 0)) * int(bonus_f.get("bp", 0))) / 10000 and int(bonus_f.get("stored_he", -1)) == mini(int(bonus_f.get("bonus_he", 0)), int(bonus_f.get("room_before_he", 0))) and int(bonus_f.get("overflow_he", -1)) == int(bonus_f.get("bonus_he", 0)) - int(bonus_f.get("stored_he", 0))
	ck("I-04 牛粮公式 bonus=floor(output_units*bp/10000)、stored=min(bonus,room_before)、overflow=bonus-stored", bonus_math_ok)
	var low_full: bool = false
	for fv in _v6_ledger(snap_h):
		var f: Dictionary = fv as Dictionary
		if str(f.get("kind", "")) == "diet_month" and int(f.get("demand_he", 0)) - int(f.get("grain_he", 0)) - int(f.get("meat_eaten_he", 0)) == 0 and int(f.get("diet_health_after", 100)) < 100 and int(f.get("satiety_after", 0)) >= 90:
			low_full = true
	ck("I-04 存在全粟米/低 diet_health 68 而 satiety 高且 deficit=0 的真实月份（两指标独立）", low_full)

	# ---------- I-05 单一时间线/阶段/锚点/RNG ----------
	print("-- I-05 单一时间线、版本、RNG 与账本 --")
	var v6_snap_keys: Array = snap_h.keys(); v6_snap_keys.sort()
	var v7_snap_keys: Array = snap7.keys(); v7_snap_keys.sort()
	ck("I-07 v6 顶层四键/容器仅 v6、v7 顶层四键/容器恰 v6+waterworks_v1", v6_snap_keys == ["economy", "rules", "w3_extra", "w3_schema_version"] and (snap_h["w3_extra"] as Dictionary).keys() == ["v6"] and v7_snap_keys == ["economy", "rules", "w3_extra", "w3_schema_version"] and (snap7["w3_extra"] as Dictionary).keys().size() == 2 and (snap7["w3_extra"] as Dictionary).has("waterworks_v1"))
	var v4gen: Dictionary = EconomySession.create_v4(42, clock, reg, "QIN", t4, {})["session"].snapshot()
	var r4x: Dictionary = EconomySession.from_snapshot(snap_h, reg, t4)
	ck("I-07 v4/v6/v7 入口互拒（旧 v4 入口无 structured code 按顶层形状错误拒；v6/v7 按 SNAPSHOT_VERSION_MISMATCH）", not bool(r4x.get("ok", true)) and str(r4x.get("error", "")).contains("顶层字段") and exact_err(EconomySession.from_snapshot_v6(snap7, reg, t6), "SNAPSHOT_VERSION_MISMATCH") and exact_err(EconomySession.from_snapshot_waterworks(snap_m1, reg, t7), "SNAPSHOT_VERSION_MISMATCH") and exact_err(EconomySession.from_snapshot_waterworks(v4gen, reg, t7), "SNAPSHOT_VERSION_MISMATCH"), str(r4x.get("error", "")))
	var mig_in: Dictionary = EconomySession.create_v6(42, clock, reg, "QIN", t6, {})["session"].snapshot()
	var mig: Dictionary = EconomySession.migrate_snapshot_v6_to_v7(mig_in, reg, t7)
	var mig_ok: bool = bool(mig.get("ok", false)) and mig.has("session")
	if bool(mig.get("ok", false)):
		var mig_snap: Dictionary = (mig["session"] as RefCounted).snapshot()
		mig_ok = mig_ok and bool(EconomySession.from_snapshot_waterworks(mig_snap, reg, t7).get("ok", false)) and int(mig_snap["w3_extra"]["waterworks_v1"]["next_fact_id"]) == 1
	ck("I-07 v6 genesis 早于 Y0-02-01 可显式迁移 v7，含空水利账并通过 v7 重演", mig_ok, str(mig.get("error", "")))
	var mig_late: Dictionary = EconomySession.migrate_snapshot_v6_to_v7(snap_m1, reg, t7)
	ck("I-07 已到 Y0-02-01 的 v6 快照 v6→v7 拒 WATERWORKS_MIGRATION_NOT_ELIGIBLE", exact_err(mig_late, "WATERWORKS_MIGRATION_NOT_ELIGIBLE"), str(mig_late.get("error", "")))
	var lm_cnt: int = 0
	var lm_rolls: Array = []
	var lm_groups: Dictionary = {}
	for fv in _v6_ledger(snap_h):
		var f: Dictionary = fv as Dictionary
		if str(f.get("kind", "")) == "livestock_month":
			lm_cnt += 1
			lm_rolls.append(int(f.get("hunt_roll", -1)))
			var ymo: int = int(f.get("year", 0)) * 12 + int(f.get("month", 0))
			if not lm_groups.has(ymo): lm_groups[ymo] = []
			(lm_groups[ymo] as Array).append(str(f.get("region_id", "")))
	var lm_order_ok: bool = lm_cnt == 22 and lm_groups.size() == 11
	for ymo in lm_groups.keys():
		var grs: Array = (lm_groups[ymo] as Array).duplicate()
		var grs_sorted: Array = grs.duplicate()
		grs_sorted.sort()
		if grs.size() != 2 or grs != grs_sorted: lm_order_ok = false
	var rng_ref: Dictionary = _independent_hunt_rolls(snap_h, live, lm_cnt)
	var v6_rng: Dictionary = snap_h["w3_extra"]["v6"]["rng"] as Dictionary
	var rng_ok: bool = lm_order_ok and lm_rolls == (rng_ref["rolls"] as Array) and int(v6_rng.get("seed", -1)) == int(rng_ref["seed"]) and str(v6_rng.get("state", "")) == str(rng_ref["state"])
	ck("I-05 v6 围猎 RNG 独立推导：22 次 day30 抽值逐值一致、seed/终态一致，且每月按 region_id 升序两城各抽一次", rng_ok, "lm=%d order=%s rolls_eq=%s seed=%s state_eq=%s" % [lm_cnt, str(lm_order_ok), str(lm_rolls == (rng_ref["rolls"] as Array)), str(int(v6_rng.get("seed", -1)) == int(rng_ref["seed"])), str(str(v6_rng.get("state", "")) == str(rng_ref["state"]))])
	# 零狗/全畜零仍必须在 day30 消耗一次 v6 RNG：独立推导两次抽值并核对终态。
	var zero_all_ok: bool = true
	var s6za: RefCounted = EconomySession.create_v6(42, clock, reg, "QIN", t6, {})["session"]
	for zrid in ["qin_qixi", "qin_weibei"]:
		for za in ANIMALS:
			if not bool(s6za.set_livestock(zrid, za, 0).get("ok", false)): zero_all_ok = false
	var zall_run: Dictionary = s6za.run_days(30)
	var snap_za: Dictionary = s6za.snapshot()
	var za_lm: Array = []
	var za_order: Array = []
	var za_heads_zero: bool = true
	var za_meat_zero: bool = true
	for fv in _v6_ledger(snap_za):
		var fz: Dictionary = fv as Dictionary
		if str(fz.get("kind", "")) == "livestock_month":
			za_lm.append(int(fz.get("hunt_roll", -1)))
			za_order.append(str(fz.get("region_id", "")))
			var hsz: Dictionary = fz.get("heads_snapshot", {}) as Dictionary
			for a in ANIMALS:
				if int(hsz.get(a, -1)) != 0: za_heads_zero = false
			if int(fz.get("hunt_meat_he", -1)) != 0: za_meat_zero = false
	var za_rids: Array = (snap_za["economy"]["state"]["regions"] as Dictionary).keys()
	za_rids.sort()
	var zref: Dictionary = _independent_hunt_rolls(snap_za, live, 2)
	var zrng: Dictionary = snap_za["w3_extra"]["v6"]["rng"] as Dictionary
	var zero_all_rng_ok: bool = zero_all_ok and bool(zall_run.get("ok", false)) and za_lm.size() == 2 and za_order == za_rids and za_heads_zero and za_meat_zero and za_lm == (zref["rolls"] as Array) and int(zrng.get("seed", -1)) == int(zref["seed"]) and str(zrng.get("state", "")) == str(zref["state"])
	ck("I-05 全畜零夹具 day30 仍按 sorted region 各抽一次 v6 RNG（零狗/零肉不省略抽签）：抽值/seed/终态独立一致", zero_all_rng_ok, "setup=%s run=%s rolls=%s ref=%s state_eq=%s heads_zero=%s meat_zero=%s" % [str(zero_all_ok), str(zall_run.get("ok", false)), str(za_lm), str(zref["rolls"]), str(str(zrng.get("state", "")) == str(zref["state"])), str(za_heads_zero), str(za_meat_zero)])
	var misc_cnt: int = 0
	var misc_stores: bool = true
	for fv in _old_ledger(snap_h):
		var f: Dictionary = fv as Dictionary
		if str(f.get("kind", "")) == "spoilage_loss":
			misc_cnt += 1
			if not f.has("misc_roll") or typeof(f.get("misc_roll", null)) != TYPE_INT: misc_stores = false
	ck("I-05 旧 misc 仅 W3-04 月损每未结城每城抽 1 次（22 城月=2城×11月）并绑定 spoilage_loss", misc_stores and misc_cnt == 22, "misc=%d" % misc_cnt)
	var next_ok: bool = int(snap_h["economy"]["next_fact_id"]) == _old_ledger(snap_h).size() + 1 and int(snap_h["w3_extra"]["v6"]["next_fact_id"]) == _v6_ledger(snap_h).size() + 1
	var ids_cont: bool = true
	for i in range(_old_ledger(snap_h).size()):
		if int((_old_ledger(snap_h)[i] as Dictionary)["fact_id"]) != i + 1: ids_cont = false
	for i in range(_v6_ledger(snap_h).size()):
		if int((_v6_ledger(snap_h)[i] as Dictionary)["fact_id"]) != i + 1: ids_cont = false
	ck("I-05 双账 fact_id 连续唯一、next_fact_id=N+1、无空洞", next_ok and ids_cont)
	var hy_r: Dictionary = EconomySession.from_snapshot_v6(snap_h.duplicate(true), reg, t6)
	if ok("I-05 真实 harvest 快照 from_snapshot_v6 建克隆", hy_r):
		var hy: RefCounted = hy_r["session"]
		var hy_run: Dictionary = hy.run_days(30)
		var snap_hy: Dictionary = hy.snapshot()
		var rel: Dictionary = _find_old(snap_hy, "relief_refill", func(f): return int(f.get("qty_he", 0)) > 0)
		ck("I-05 跨岁末真实产生岁末未保护补粮 relief_refill（正数量）且未伪称保护口粮", bool(hy_run.get("ok", false)) and not rel.is_empty())
		if not rel.is_empty():
			var rel_dup: Dictionary = snap_hy.duplicate(true)
			var rl: Array = _old_ledger(rel_dup)
			var rd: Dictionary = rel.duplicate(true)
			rd["fact_id"] = rl.size() + 1
			rl.append(rd)
			rel_dup["economy"]["next_fact_id"] = rl.size() + 1
			var rr: Dictionary = EconomySession.from_snapshot_v6(rel_dup, reg, t6)
			ck("I-05 追加重复 relief_refill 账尾拒 V6_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT", exact_err(rr, "V6_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT"), str(rr.get("error", "")))
	var rollback_ok: bool = false
	var s6f1: RefCounted = EconomySession.create_v6(42, clock, reg, "QIN", t6, {})["session"]
	var s6f2: RefCounted = EconomySession.create_v6(42, clock, reg, "QIN", t6, {})["session"]
	var bad_set: Dictionary = s6f1.set_livestock("qin_qixi", "pig", 999)
	var good1: Dictionary = s6f1.set_livestock("qin_qixi", "pig", 20)
	var good2: Dictionary = s6f2.set_livestock("qin_qixi", "pig", 20)
	rollback_ok = exact_err(bad_set, "LIVESTOCK_CAP_EXCEEDED") and bool(good1.get("ok", false)) and bool(good2.get("ok", false)) and _canon(s6f1.snapshot()) == _canon(s6f2.snapshot())
	ck("I-07 非法 set_livestock 失败回滚不占 fact_id，重试终态与一次成功逐字相同", rollback_ok)

	# ---------- I-06 账户/用途/授权 ----------
	print("-- I-06 账户、用途、授权与 W3-07 工程粮 --")
	var v6wd_ok: bool = true
	for fv in _old_ledger(snap_h):
		var f: Dictionary = fv as Dictionary
		if str(f.get("kind", "")) == "withdrawal":
			var acct: String = str(f.get("account", "")); var rsn: String = str(f.get("reason", ""))
			if not ((acct == "general" and rsn == "food") or (acct == "relief" and rsn == "relief_food")): v6wd_ok = false
	ck("I-06 v6 自然历史全部 withdrawal 仅 general/food 或 relief/relief_food（无 seed/military/feed/engineering）", v6wd_ok)
	var s7b: RefCounted = EconomySession.create_v7(42, clock, reg, "QIN", t7, {})["session"]
	var g7_0: String = _canon(s7b.snapshot())
	var wr: Dictionary = s7b.economy_request({"kind": "withdraw", "region_id": "qin_qixi", "account": "general", "reason": "engineering", "qty_he": 100})
	ck("I-06 v7 公开直接 general/engineering withdraw 拒 WATERWORKS_ENGINEERING_WITHDRAW_FORBIDDEN 且零副作用", exact_err(wr, "WATERWORKS_ENGINEERING_WITHDRAW_FORBIDDEN") and _canon(s7b.snapshot()) == g7_0, str(wr.get("error", "")))
	var wb: Dictionary = s7b.waterworks_request({"kind": "waterwork_build", "region_id": "qin_qixi", "waterwork_kind": "well", "plot_ids": ["qin_qixi_p01"], "client_key": "w309_well", "strict": true})
	ck("I-06/I-09 v7 受控水建内建工程粮/工日成功且计入年预算", bool(wb.get("ok", false)) and int(s7b._water._state["engineering_budget_spent_he"]["qin_qixi"]["-770"]) == int(t7["waterworks_params"]["kind_templates"]["well"]["build_grain_he"]), str(wb.get("error", "")))
	var ben_cur: Dictionary = s7b.water_benefit_for_plot("qin_qixi_p01", -770, 1)
	var ben_old: Dictionary = s7b.water_benefit_for_plot("qin_qixi_p01", -769, 1)
	ck("I-09 v7 water_benefit_for_plot 仅当前月有效；未来月拒 WATER_BENEFIT_NOT_CURRENT_MONTH", bool(ben_cur.get("ok", false)) and int(ben_cur.get("irrigation_points", 0)) > 0 and exact_err(ben_old, "WATER_BENEFIT_NOT_CURRENT_MONTH"), "cur=%s old=%s" % [str(ben_cur), str(ben_old)])

	# ---------- I-07/I-09 W3-07 v7 恢复/哈希/报告 ----------
	print("-- I-09 W3-07 v7 重演/双哈希与 W3-08 报表 --")
	var v7_restore: Dictionary = EconomySession.from_snapshot_waterworks(snap7, reg, t7)
	ck("I-09 真实 v7 快照 from_snapshot_waterworks 成功且规范文本逐字相等", bool(v7_restore.get("ok", false)) and _canon((v7_restore.get("session", null) as RefCounted).snapshot()) == _canon(snap7), str(v7_restore.get("error", "")))
	var h7_expected: String = EconomyLoader.hash_tables_v7(t7)
	var h7_sub: String = str(snap7["w3_extra"]["v6"]["tables_hash"])
	var h7_ww: String = str(snap7["w3_extra"]["waterworks_v1"]["tables_hash"])
	ck("I-09 v7 两哈希独立：waterworks_v1=完整 v7 哈希，v6=冻结 v6 子集哈希，二者不等不互替", h7_expected == h7_ww and h7_ww == str(view7["tables_hash"]) and h7_sub == str(EconomyLoader.hash_tables_v6(t6)) and h7_sub != h7_ww, "h7=%s sub=%s ww=%s" % [h7_expected, h7_sub, h7_ww])
	var bad_wwh: Dictionary = snap7.duplicate(true)
	bad_wwh["w3_extra"]["waterworks_v1"]["tables_hash"] = "0".repeat(64)
	var rwwh: Dictionary = EconomySession.from_snapshot_waterworks(bad_wwh, reg, t7)
	ck("I-09 v7 篡改 waterworks_v1.tables_hash 拒 WATERWORKS_TABLES_HASH_MISMATCH field_path=w3_extra.waterworks_v1.tables_hash", exact_err(rwwh, "WATERWORKS_TABLES_HASH_MISMATCH", "w3_extra.waterworks_v1.tables_hash"), str(rwwh.get("error", "")))
	var bad_v6h: Dictionary = snap7.duplicate(true)
	bad_v6h["w3_extra"]["v6"]["tables_hash"] = h7_expected
	var rv6h: Dictionary = EconomySession.from_snapshot_waterworks(bad_v6h, reg, t7)
	ck("I-09 v7 篡改 v6.tables_hash（填完整 v7 hash）拒并精确 field_path=w3_extra.v6.tables_hash", exact_err(rv6h, "WATERWORKS_TABLES_HASH_MISMATCH", "w3_extra.v6.tables_hash"), str(rv6h.get("error", "")))
	var r7sec: Dictionary = _section(rep7, "waterworks_summary")
	var v7_old_ok: bool = ["city_overview", "grain_flow", "yield_bridge", "diet_month", "livestock_month", "opening_and_bonus_ledger", "shortage_analysis"].all(func(k): return str(_section(rep7, k).get("status", "")) == "ok")
	ck("I-09 真实 v7 报表 R7=not_available（冻结原因）且旧域 R1-R6/R8 正常", r7sec == {"status": "not_available", "reason": "W3_07_REPORT_SECTION_NOT_IMPLEMENTED_IN_W3_08_V1"} and v7_old_ok, str(r7sec))
	var b7_same: Dictionary = _build(snap7, view7, scope7, "actual")
	ck("I-09 Builder 两次同参字节一致，且不改快照/视图入参", bool(b7_same.get("ok", false)) and ReportBuilder.to_json(rep7) == ReportBuilder.to_json(b7_same["report"] as Dictionary) and ReportBuilder.to_markdown(rep7) == ReportBuilder.to_markdown(b7_same["report"] as Dictionary))
	var b_h2: Dictionary = _build(snap_h, view_h, scope_h, "actual")
	ck("I-09 Builder 两次同参 v6 字节一致，不改快照/视图/账本/RNG", bool(b_h2.get("ok", false)) and _canon(snap_h) == hsnap_before and _canon(view_h) == hview_before and ReportBuilder.to_json(hrep) == ReportBuilder.to_json(b_h2["report"] as Dictionary))
	var b7_bad_view: Dictionary = _build(snap_h, {"tables": view_h["tables"], "tables_hash": "0".repeat(64)}, scope_h, "actual")
	ck("I-09 Builder 表哈希与视图不符拒 E_REPORT_TABLES_HASH_MISMATCH field_path=tables_or_view.tables_hash", exact_err(b7_bad_view, "E_REPORT_TABLES_HASH_MISMATCH", "tables_or_view.tables_hash"))
	var b7_hist: Dictionary = _build(snap_h, view_h, _scope("-770-01", "-769-12"), "actual")
	ck("I-09 Builder 拒绝非当前月历史期末 scope，防混时点假数据", exact_err(b7_hist, "E_REPORT_SCOPE_INVALID", "scope.to_ym"))

	# ---------- I-09 W3-08 Runner AC-11 B/C/D + A 只读解释 ----------
	print("-- I-09 W3-08 Builder/Runner AC-11 B/C/D（A 只读解释） --")
	var step_b: Array = [{"op": "economy_request", "args": {"kind": "set_fallow", "region_id": "qin_qixi", "plot_id": "qin_qixi_p01"}}]
	var step_c: Array = [{"op": "economy_request", "args": {"kind": "set_livestock", "region_id": "qin_qixi", "animal": "pig", "count": 20}}]
	var step_d: Array = [{"op": "economy_request", "args": {"kind": "sow", "region_id": "qin_qixi", "plot_id": "qin_qixi_p01", "crop_id": "millet", "area_mu": 1}}]
	var runner_day30_before: String = _canon(snap_day30)
	var runner_m1_before: String = _canon(snap_m1)
	var rb: Dictionary = ScenarioRunner.run_v6(snap_day30, view_day30, step_b, 30, SCOPE_A)
	var rc: Dictionary = ScenarioRunner.run_v6(snap_day30, view_day30, step_c, 30, SCOPE_A)
	var rd: Dictionary = ScenarioRunner.run_v6(snap_m1, view_m1, step_d, 30, _scope("-770-02", "-770-03"))
	for item in [["B set_fallow", rb], ["C set_livestock", rc], ["D sow", rd]]:
		var nm: String = str(item[0]); var rr: Dictionary = item[1] as Dictionary
		ck("AC-11 Runner %s 真实公开请求成功：from_snapshot_v6 验证、控制≠实验、原哈希不变、source=scenario" % nm, bool(rr.get("ok", false)) and str(rr.get("validation", "")) == "from_snapshot_v6" and str(rr.get("control_hash", "")) != str(rr.get("experiment_hash", "")) and str(rr.get("control_report", {}).get("source", "")) == "scenario" and str(rr.get("experiment_report", {}).get("source", "")) == "scenario" and (rr.get("steps", []) as Array).size() == 1 and ((rr["steps"] as Array)[0].get("fact_ids_added", []) as Array).size() >= 1, "code=%s err=%s" % [str(rr.get("code", "")), str(rr.get("error", ""))])
	ck("AC-11 Runner 三案例调用后原 day30/-770-02-01 快照及 harvest 快照规范文本均不变", _canon(snap_day30) == runner_day30_before and _canon(snap_m1) == runner_m1_before and _canon(snap_h) == hsnap_before)
	var rb_empty: Dictionary = ScenarioRunner.run_v6(snap_day30, view_day30, [], 30, SCOPE_A)
	ck("AC-11 Runner 空干预拒 E_SCENARIO_INTERVENTION_REJECTED 不返回半份", exact_err(rb_empty, "E_SCENARIO_INTERVENTION_REJECTED") and not rb_empty.has("experiment_report"))
	var rb_v7: Dictionary = ScenarioRunner.run_v6(snap7, view7, step_b, 5, scope7)
	ck("AC-11 Runner 只接受 v6：v7 拒 E_SCENARIO_SCHEMA_UNSUPPORTED（frozen W3-08 合同）", exact_err(rb_v7, "E_SCENARIO_SCHEMA_UNSUPPORTED"))
	var step_rt: Array = [
		{"op": "economy_request", "args": {"kind": "set_livestock", "region_id": "qin_qixi", "animal": "pig", "count": 21}},
		{"op": "economy_request", "args": {"kind": "set_livestock", "region_id": "qin_qixi", "animal": "pig", "count": 32}},
	]
	var rb_rt: Dictionary = ScenarioRunner.run_v6(snap_day30, view_day30, step_rt, 30, SCOPE_A)
	ck("AC-11 Runner 两步净零往返（pig 21→32）虽历史哈希不同但报告无章节差异，拒 E_SCENARIO_NO_EFFECT", exact_err(rb_rt, "E_SCENARIO_NO_EFFECT") and not rb_rt.has("experiment_report"), "code=%s err=%s" % [str(rb_rt.get("code", "")), str(rb_rt.get("error", ""))])
	var r8: Dictionary = _section(hrep, "shortage_analysis")
	var r8_ok: bool = str(r8.get("status", "")) == "ok" and (r8.get("findings", []) as Array).size() > 0 and (r8.get("findings", []) as Array).all(func(x): return (x as Dictionary).has("source_section") and (x as Dictionary).has("fact_id") and (x as Dictionary).has("field_delta") and ["city_overview", "grain_flow", "yield_bridge", "diet_month", "livestock_month", "opening_and_bonus_ledger"].has(str((x as Dictionary)["source_section"])))
	ck("AC-11 A 只读解释：R8 仅引用可用章节、带源事实 id 与差值，不伪造 Runner/天气注入", r8_ok and str(r8.get("legacy_consequence_note", "")).contains("不推导"))

	# ---------- I-08 合法短缺/非法失败分界 ----------
	print("-- I-08 合法短缺/非法失败与幂等边界 --")
	var legal_def: bool = false
	for fv in _v6_ledger(snap_h):
		var f: Dictionary = fv as Dictionary
		if str(f.get("kind", "")) == "diet_month" and int(f.get("demand_he", 0)) - int(f.get("grain_he", 0)) - int(f.get("meat_eaten_he", 0)) > 0: legal_def = true
	var short_def: bool = false
	var short_wool: bool = false
	var short_overflow: bool = false
	for fv in _v6_ledger(snap_sh):
		var f: Dictionary = fv as Dictionary
		if str(f.get("kind", "")) == "diet_month" and int(f.get("demand_he", 0)) - int(f.get("grain_he", 0)) - int(f.get("meat_eaten_he", 0)) > 0: short_def = true
		if str(f.get("kind", "")) == "livestock_month":
			if int(f.get("winter_wool_shortfall_units", 0)) > 0: short_wool = true
			if int(f.get("meat_overflow_he", 0)) > 0: short_overflow = true
	ck("I-08 合法月结可落账缺粮（真实字段差）而非错误；公开策略 sheep=0/pig=60 真实产生缺粮/冬毛短缺/肉池溢出", legal_def and short_def and short_wool and short_overflow, "def=%s/%s wool=%s over=%s" % [str(legal_def), str(short_def), str(short_wool), str(short_overflow)])
	ck("I-08 合法短缺只缩放指标/产肉/配给，不合成死亡/逃荒/疾病废止字段（真实短缺夹具无禁止键）", not _has_banned_key(snap_sh["w3_extra"]["v6"]["state"], BANNED_LEGACY_KEYS))
	var sow_before: String = _canon(s6f2.snapshot())
	var bad_sow: Dictionary = s6f2.economy_request({"kind": "sow", "region_id": "qin_qixi", "plot_id": "qin_qixi_p01", "crop_id": "not_a_crop", "area_mu": 1})
	var sow_after: String = _canon(s6f2.snapshot())
	ck("I-08 非法 sow crop 枚举被拒且零副作用（错误码非空、前后规范文本逐字相等）", not bool(bad_sow.get("ok", true)) and str(bad_sow.get("code", "")) != "" and sow_after == sow_before, "code=%s before_sha=%s after_sha=%s" % [str(bad_sow.get("code", "")), _sha(sow_before), _sha(sow_after)])
	var rep7_bad: Dictionary = _build(snap7, view7, scope7, "actual")
	ck("I-08 Builder 失败不返回半份报告（坏视图 tables_hash 无 report 键）", exact_err(b7_bad_view, "E_REPORT_TABLES_HASH_MISMATCH") and not b7_bad_view.has("report"))
	ck("I-08 relief_refill 对外名称统一为岁末未保护补粮，未称保护口粮", str(_section(hrep, "grain_flow").get("relief_refill_label", "")) == "岁末未保护补粮" and str(_section(hrep, "opening_and_bonus_ledger").get("naming_note", "")).contains("岁末未保护补粮"))

	# 收尾不变量
	ck("I-07 收尾：真实快速夹具快照与视图未被任何断言/Builder/Runner 改动", _canon(snap_h) == hsnap_before and _canon(view_h) == hview_before)
	_finish()

func _finish() -> void:
	print("== W3-09 RESULT passed=%d failed=%d total=%d ==" % [passed, failed, passed + failed])
	quit(0 if failed == 0 else 1)
