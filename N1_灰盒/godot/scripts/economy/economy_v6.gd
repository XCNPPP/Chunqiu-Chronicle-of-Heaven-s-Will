extends RefCounted
## W3-05/06 v6 简化经济：独立 v6 自有状态/账本/RNG，复用冻结 W3-01～04 规则。
## 本模块只被 EconomySession 的 v6 路径调用；旧 v1～v4 不读取本模块。

const ValueUtils = preload("res://godot/scripts/core/value_utils.gd")
const GranaryV4 = preload("res://godot/scripts/economy/granary_v4.gd")
const Agronomy = preload("res://godot/scripts/economy/economy_agronomy.gd")

const ANIMALS := ["pig", "cattle", "chicken", "horse", "dog", "sheep"]
const FIVE_ANIMALS := ["pig", "cattle", "chicken", "dog", "sheep"]
const SNAPSHOT_V6_KEYS := ["state", "ledger", "rng", "next_fact_id", "tables_hash"]

var _core: RefCounted = null
var _rules: RefCounted = null
var _tables: Dictionary = {}
var _tables_hash: String = ""
var _state: Dictionary = {}
var _ledger: Array = []
var _next_fact_id: int = 1
var _rng_seed: int = 1
var _rng_state: int = 0


static func _fail(code: String, message: String) -> Dictionary:
	return {"ok": false, "code": code, "message": message, "error": code + "：" + message, "facts": []}


static func derive_hunt_seed(seed_base: int, salt: String) -> int:
	var h: int = 2166136261
	for i in range(salt.length()):
		h = h ^ salt.unicode_at(i)
		h = (h * 16777619) & 0xFFFFFFFF
	var s: int = ((abs(int(seed_base)) * 2654435761) + h) & 0x7FFFFFFF
	if s == 0:
		s = 0x4D595DF4
	return s


func tables_hash() -> String:
	return _tables_hash


func state_copy() -> Dictionary:
	return _state.duplicate(true)


func ledger_copy() -> Array:
	return _ledger.duplicate(true)


func rng_snapshot() -> Dictionary:
	return {"seed": _rng_seed, "state": str(_rng_state)}


func checkpoint() -> Dictionary:
	return {"state": _state.duplicate(true), "ledger": _ledger.duplicate(true), "next_fact_id": _next_fact_id, "rng_seed": _rng_seed, "rng_state": _rng_state}


func restore_checkpoint(cp: Dictionary) -> void:
	_state = (cp["state"] as Dictionary).duplicate(true)
	_ledger = (cp["ledger"] as Array).duplicate(true)
	_next_fact_id = int(cp["next_fact_id"])
	_rng_seed = int(cp["rng_seed"])
	_rng_state = int(cp["rng_state"])


func _append_fact(base: Dictionary) -> Dictionary:
	var f: Dictionary = {"fact_id": _next_fact_id}
	for k in base.keys():
		f[k] = base[k]
	_next_fact_id += 1
	_ledger.append(f.duplicate(true))
	return f.duplicate(true)


func _ordered_rids() -> Array:
	var rids: Array = []
	for k in _core._state["regions"].keys():
		rids.append(str(k))
	rids.sort()
	return rids


func _diet() -> Dictionary:
	return _tables["diet_params"]


func _live() -> Dictionary:
	return _tables["livestock_params"]


func _frontier() -> int:
	return int(_core._next_fact_id) - 1


func compute_d(rid: String) -> int:
	var diet: Dictionary = _diet()
	var r: int = int(diet["adult_male_monthly_ration_he"])
	var coeff: Dictionary = diet["ration_coeff_bp"]
	var reg: Dictionary = _core._state["regions"][rid]
	var weighted: int = 0
	for cohort in reg["cohorts"]:
		var ma: Array = cohort.get("male_age_counts", [])
		var fa: Array = cohort.get("female_age_counts", [])
		for age in range(61):
			var cm: int = 0
			var cf: int = 0
			if age <= 11:
				cm = int(coeff["child_0_11"]["male"]); cf = int(coeff["child_0_11"]["female"])
			elif age <= 15:
				cm = int(coeff["teen_12_15"]["male"]); cf = int(coeff["teen_12_15"]["female"])
			elif age <= 59:
				cm = int(coeff["adult_16_59"]["male"]); cf = int(coeff["adult_16_59"]["female"])
			else:
				cm = int(coeff["elder_60_plus"]["male"]); cf = int(coeff["elder_60_plus"]["female"])
			if age < ma.size():
				weighted += int(ma[age]) * cm
			if age < fa.size():
				weighted += int(fa[age]) * cf
	return (r * weighted) / 10000


func total_population(rid: String) -> int:
	var total: int = 0
	var reg: Dictionary = _core._state["regions"][rid]
	for cohort in reg["cohorts"]:
		for v in cohort.get("male_age_counts", []):
			total += int(v)
		for v in cohort.get("female_age_counts", []):
			total += int(v)
	return total


func _initial_row(rid: String) -> Dictionary:
	for row in _tables["initial_livestock"]["livestock"]:
		if str(row.get("region_id", "")) == rid:
			return row
	return {}


func _hunt_roll() -> int:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = _rng_seed
	rng.state = _rng_state
	var v: int = int(rng.randi_range(0, int(_live()["hunt_roll_max"])))
	_rng_state = int(rng.state)
	return v


func init_genesis(core: RefCounted, rules: RefCounted, tables_v6: Dictionary, hash_v6: String) -> Dictionary:
	_core = core
	_rules = rules
	_tables = tables_v6
	_tables_hash = hash_v6
	_ledger = []
	_next_fact_id = 1
	var diet: Dictionary = _diet()
	var live: Dictionary = _live()
	var salt: String = str(live["hunt_rng_salt"])
	_rng_seed = derive_hunt_seed(int(rules.seed()), salt)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = _rng_seed
	_rng_state = int(rng.state)
	_state = {"regions": {}}
	for rid in _ordered_rids():
		var row: Dictionary = _initial_row(rid)
		if row.is_empty():
			return _fail("V6_INIT_FAILED", "initial_livestock 缺少地区：%s" % rid)
		_state["regions"][rid] = {
			"heads": (row["heads"] as Dictionary).duplicate(true),
			"meat_stock_he": 0,
			"strategic_resources": {"cattle_hide_units": 0, "arrow_feather_units": 0, "wool_units": int(row["initial_wool_units"])},
			"services": {"cattle_harvest_bonus_bp": 0, "dog_governance_points": 0},
			"last_labor": {"required_days": 0, "allocated_days": 0, "satisfaction_bp": 10000},
			"last_settled_ym": 0,
			"last_fact_id": 0,
		}
	var clock: Dictionary = rules.clock_snapshot()
	var y: int = int(clock["year"]); var m: int = int(clock["month"]); var d: int = int(clock["day"])
	var plan: Array = []
	for rid in _ordered_rids():
		var g: Dictionary = GranaryV4._g(_core, rid)
		var dd: int = compute_d(rid)
		var before_food: int = GranaryV4._balance(g, "general") + GranaryV4._balance(g, "relief")
		var room: int = maxi(0, int(g["capacity_he"]) - GranaryV4._total(g))
		var target: int = int(diet["opening_food_months"]) * dd
		var raw: int = maxi(0, target - before_food)
		var topup: int = mini(raw, room)
		var shortfall: int = maxi(0, target - before_food - topup)
		var store_id: int = 0
		if topup > 0:
			var sr: Dictionary = _core.apply_transaction({"kind": "store", "region_id": rid, "crop_id": str(diet["opening_food_crop"]), "account": "general", "qty_he": topup, "reason": "external_store", "source_fact_id": 0}, y, m, d)
			if not bool(sr.get("ok", false)):
				return _fail("V6_GENESIS_TOPUP_FAILED", str(sr.get("message", sr.get("error", "开局补粮入库失败"))))
			store_id = int(sr["facts"][0]["fact_id"])
		plan.append({"rid": rid, "D": dd, "before": before_food, "room": room, "target": target, "raw": raw, "topup": topup, "shortfall": shortfall, "store_id": store_id})
	var anchor: int = _frontier()
	for p in plan:
		var f: Dictionary = _append_fact({
			"kind": "opening_food", "after_old_fact_id": anchor,
			"region_id": str(p["rid"]), "date": {"year": y, "month": m, "day": d},
			"D": int(p["D"]), "before_food_he": int(p["before"]), "room_he": int(p["room"]),
			"target_he": int(p["target"]), "raw_need_he": int(p["raw"]), "topup_he": int(p["topup"]),
			"shortfall_he": int(p["shortfall"]), "crop_id": str(diet["opening_food_crop"]),
			"account": "general", "reason": "external_store", "store_fact_id": int(p["store_id"]),
		})
		_state["regions"][str(p["rid"])]["last_fact_id"] = int(f["fact_id"])
	return {"ok": true, "error": "", "code": "OK", "message": ""}


func _labor_req(heads: Dictionary) -> int:
	var coef: Dictionary = _live()["labor_days_per_100_head_month"]
	var total: int = 0
	for a in ANIMALS:
		total += int(heads.get(a, 0)) * int(coef[a])
	return (total + 99) / 100


func _settle_livestock_one(rid: String, y: int, m: int, d: int) -> Dictionary:
	var st: Dictionary = _state["regions"][rid]
	var heads: Dictionary = (st["heads"] as Dictionary).duplicate(true)
	var live: Dictionary = _live()
	var req_days: int = _labor_req(heads)
	var alloc_days: int = 0
	var sat_bp: int = 10000
	var labor_fact_id: int = 0
	var labor_request_id: int = 0
	if req_days > 0:
		var lr: Dictionary = _core.apply_transaction({"kind": "labor_allocate", "region_id": rid, "demands": [{"demander": "w3_06_livestock", "use": "pasture_herding", "priority": 3, "days_needed": req_days}]}, y, m, d)
		if not bool(lr.get("ok", false)):
			return _fail("V6_LABOR_ALLOCATE_FAILED", "六畜月结劳动申请失败：%s" % str(lr.get("message", lr.get("error", ""))))
		var lf: Dictionary = lr["facts"][0]
		labor_fact_id = int(lf["fact_id"])
		labor_request_id = int(lf["request_id"])
		alloc_days = int(lf["days_allocated"])
		sat_bp = mini(10000, (alloc_days * 10000) / req_days)
	var roll: int = _hunt_roll()
	var hp: int = int(heads.get("pig", 0)); var hc: int = int(heads.get("cattle", 0)); var hk: int = int(heads.get("chicken", 0))
	var hh: int = int(heads.get("horse", 0)); var hd: int = int(heads.get("dog", 0)); var hs: int = int(heads.get("sheep", 0))
	var pork: int = (hp * int(live["meat_he_per_head_month"]["pig"]) * sat_bp) / 10000
	var egg: int = (hk * int(live["meat_he_per_head_month"]["chicken"]) * sat_bp) / 10000
	var mutton: int = (hs * int(live["meat_he_per_head_month"]["sheep"]) * sat_bp) / 10000
	var hunt_raw: int = (hd * int(live["hunt_meat_he_per_dog_max"]) * roll) / int(live["hunt_roll_max"])
	var hunt: int = (hunt_raw * sat_bp) / 10000
	var production: int = pork + egg + mutton + hunt
	var meat_before: int = int(st["meat_stock_he"])
	var meat_cap: int = int(live["meat_storage_cap_he"])
	var meat_after: int = mini(meat_cap, meat_before + production)
	var meat_overflow: int = meat_before + production - meat_after
	var hide_added: int = (hc * int(live["cattle_hide_units_per_head_month"]) * sat_bp) / 10000
	var feather_added: int = (hk * int(live["arrow_feather_units_per_chicken_month"]) * sat_bp) / 10000
	var wool_added: int = (hs * int(live["wool_units_per_sheep_month"]) * sat_bp) / 10000
	var sr: Dictionary = st["strategic_resources"]
	sr["cattle_hide_units"] = int(sr["cattle_hide_units"]) + hide_added
	sr["arrow_feather_units"] = int(sr["arrow_feather_units"]) + feather_added
	var wool_before_winter: int = int(sr["wool_units"]) + wool_added
	var winter_need: int = 0
	var winter_consumed: int = 0
	var winter_shortfall: int = 0
	var winter_months: Array = live["winter_months"]
	if winter_months.has(m):
		winter_need = total_population(rid) * int(live["winter_wool_units_per_person_month"])
		winter_consumed = mini(wool_before_winter, winter_need)
		winter_shortfall = winter_need - winter_consumed
	sr["wool_units"] = wool_before_winter - winter_consumed
	st["meat_stock_he"] = meat_after
	var manure_coef: Dictionary = live["manure_units_per_100_head_month"]
	var manure_sum: int = hp * int(manure_coef["pig"]) + hc * int(manure_coef["cattle"]) + hk * int(manure_coef["chicken"]) + hh * int(manure_coef["horse"]) + hd * int(manure_coef["dog"]) + hs * int(manure_coef["sheep"])
	var manure_base: int = manure_sum / 100
	var manure_added: int = (manure_base * sat_bp) / 10000
	var ag_rid: Dictionary = _core._state["agronomy"]["regions"][rid]
	var amend_before: int = int(ag_rid["amendments"]["manure_units"])
	var amend_after: int = amend_before + manure_added
	ag_rid["amendments"]["manure_units"] = amend_after
	var cattle_bp: int = mini(int(live["cattle_harvest_bonus_cap_bp"]), (hc * int(live["cattle_harvest_bonus_bp_per_head"]) * sat_bp) / 10000)
	var dog_points: int = mini(int(live["dog_governance_cap_points"]), (hd * int(live["dog_governance_points_per_dog"]) * sat_bp) / 10000)
	st["services"] = {"cattle_harvest_bonus_bp": cattle_bp, "dog_governance_points": dog_points}
	st["last_labor"] = {"required_days": req_days, "allocated_days": alloc_days, "satisfaction_bp": sat_bp}
	var f: Dictionary = _append_fact({
		"kind": "livestock_month", "after_old_fact_id": _frontier(),
		"year": y, "month": m, "day": d, "region_id": rid, "heads_snapshot": heads,
		"labor_fact_id": labor_fact_id, "labor_request_id": labor_request_id,
		"labor_required_days": req_days, "labor_allocated_days": alloc_days, "labor_sat_bp": sat_bp,
		"labor_shortfall_flag": alloc_days < req_days,
		"hunt_roll": roll, "hunt_raw_he": hunt_raw, "hunt_meat_he": hunt,
		"pork_meat_he": pork, "egg_meat_he": egg, "mutton_meat_he": mutton, "meat_production_he": production,
		"meat_before_production_he": meat_before, "meat_overflow_he": meat_overflow, "meat_after_production_he": meat_after,
		"cattle_hide_added_units": hide_added, "arrow_feather_added_units": feather_added, "wool_added_units": wool_added,
		"wool_stock_before_winter_units": wool_before_winter, "winter_wool_need_units": winter_need,
		"winter_wool_consumed_units": winter_consumed, "winter_wool_shortfall_units": winter_shortfall,
		"wool_stock_after_units": int(sr["wool_units"]),
		"manure_base_units": manure_base, "manure_added_units": manure_added,
		"amendments_manure_before_units": amend_before, "amendments_manure_after_units": amend_after,
		"cattle_harvest_bonus_bp": cattle_bp, "dog_governance_points": dog_points,
	})
	st["last_settled_ym"] = y * 12 + m
	st["last_fact_id"] = int(f["fact_id"])
	return {"ok": true, "fact": f}


func _settle_diet_one(rid: String, y: int, m: int, d: int) -> Dictionary:
	var diet: Dictionary = _diet()
	var st: Dictionary = _state["regions"][rid]
	var dd: int = compute_d(rid)
	var s_before: int = int(_core._state["regions"][rid].get("satiety", int(diet["initial_satiety"])))
	var h_before: int = int(_core._state["regions"][rid].get("diet_health", int(diet["initial_diet_health"])))
	var meat_before: int = int(st["meat_stock_he"])
	var withdrawal_ids: Array = []
	var grain_general: int = 0
	var grain_relief: int = 0
	var G: int = 0
	var M: int = 0
	var old_grain: int = 0
	var kinds_map: Dictionary = {}
	var s_after: int = s_before
	var h_after: int = h_before
	if dd > 0:
		var target_bp: int = int(diet["meat_target_bp"])
		var P: int = mini(meat_before, (dd * target_bp + 9999) / 10000)
		var g_need: int = dd - P
		var g: Dictionary = GranaryV4._g(_core, rid)
		var gen_bal: int = GranaryV4._balance(g, "general")
		var rel_bal: int = GranaryV4._balance(g, "relief")
		var general_drawn: int = mini(gen_bal, g_need)
		var relief_drawn: int = mini(rel_bal, g_need - general_drawn)
		if general_drawn > 0:
			var wr: Dictionary = _core.apply_transaction({"kind": "withdraw", "region_id": rid, "account": "general", "qty_he": general_drawn, "reason": "food"}, y, m, d)
			if not bool(wr.get("ok", false)):
				return _fail("V6_DIET_WITHDRAW_FAILED", "膳食支取 general 失败：%s" % str(wr.get("message", wr.get("error", ""))))
			var wf: Dictionary = wr["facts"][0]
			withdrawal_ids.append(int(wf["fact_id"]))
			for mv in wf["withdrawals"]:
				var qty: int = int(mv["quantity_he"])
				grain_general += qty
				kinds_map[str(mv["crop_id"])] = true
				if int(mv["age_days"]) > int(diet["stale_after_days"]):
					old_grain += qty
		if relief_drawn > 0:
			var wr2: Dictionary = _core.apply_transaction({"kind": "withdraw", "region_id": rid, "account": "relief", "qty_he": relief_drawn, "reason": "relief_food"}, y, m, d)
			if not bool(wr2.get("ok", false)):
				return _fail("V6_DIET_WITHDRAW_FAILED", "膳食支取 relief 失败：%s" % str(wr2.get("message", wr2.get("error", ""))))
			var wf2: Dictionary = wr2["facts"][0]
			withdrawal_ids.append(int(wf2["fact_id"]))
			for mv in wf2["withdrawals"]:
				var qty2: int = int(mv["quantity_he"])
				grain_relief += qty2
				kinds_map[str(mv["crop_id"])] = true
				if int(mv["age_days"]) > int(diet["stale_after_days"]):
					old_grain += qty2
		G = grain_general + grain_relief
		var gap: int = dd - P - G
		var X: int = mini(meat_before - P, gap)
		M = P + X
		var consumed: int = consume_city_meat(rid, P + X)
		if consumed != M:
			return _fail("V6_DIET_MEAT_MISMATCH", "肉池消耗与预期不一致：want=%d got=%d" % [M, consumed])
		var T: int = G + M
		if T == dd:
			s_after = mini(100, s_before + int(diet["satiety_recovery_points"]))
		else:
			var deficit: int = dd - T
			var loss: int = (deficit * int(diet["satiety_loss_full_gap_points"]) + dd - 1) / dd
			s_after = maxi(0, s_before - loss)
		var kinds: Array = kinds_map.keys()
		kinds.sort()
		var diversity: int = mini(int(diet["diversity_points_per_crop"]) * int(diet["max_edible_crop_kinds"]), int(diet["diversity_points_per_crop"]) * kinds.size())
		var fresh: int = 0
		if G > 0:
			fresh = int(diet["freshness_points_max"]) - (old_grain * int(diet["freshness_points_max"]) + G - 1) / G
		var share_bp: int = (M * 10000) / dd
		var meat_points: int = mini(int(diet["meat_points_max"]), (share_bp * int(diet["meat_points_max"])) / target_bp)
		h_after = diversity + fresh + meat_points
		var df: Dictionary = _append_fact({
			"kind": "diet_month", "after_old_fact_id": _frontier(),
			"year": y, "month": m, "day": d, "region_id": rid, "demand_he": dd,
			"withdrawal_fact_ids": withdrawal_ids, "grain_general_he": grain_general, "grain_relief_he": grain_relief,
			"grain_he": G, "old_grain_he": old_grain, "grain_crop_kinds": kinds,
			"meat_stock_before_he": meat_before, "meat_eaten_he": M, "meat_stock_after_he": meat_before - M,
			"satiety_before": s_before, "satiety_after": s_after, "diet_health_before": h_before, "diet_health_after": h_after,
		})
		_core._state["regions"][rid]["satiety"] = s_after
		_core._state["regions"][rid]["diet_health"] = h_after
		st["last_settled_ym"] = y * 12 + m
		st["last_fact_id"] = int(df["fact_id"])
	else:
		var df0: Dictionary = _append_fact({
			"kind": "diet_month", "after_old_fact_id": _frontier(),
			"year": y, "month": m, "day": d, "region_id": rid, "demand_he": 0,
			"withdrawal_fact_ids": [], "grain_general_he": 0, "grain_relief_he": 0,
			"grain_he": 0, "old_grain_he": 0, "grain_crop_kinds": [],
			"meat_stock_before_he": meat_before, "meat_eaten_he": 0, "meat_stock_after_he": meat_before,
			"satiety_before": s_before, "satiety_after": s_before, "diet_health_before": h_before, "diet_health_after": h_before,
		})
		_core._state["regions"][rid]["satiety"] = s_before
		_core._state["regions"][rid]["diet_health"] = h_before
		st["last_settled_ym"] = y * 12 + m
		st["last_fact_id"] = int(df0["fact_id"])
	return {"ok": true}


func consume_city_meat(rid: String, want_he: int) -> int:
	if not _state["regions"].has(rid):
		return 0
	var st: Dictionary = _state["regions"][rid]
	var have: int = int(st["meat_stock_he"])
	var take: int = mini(have, maxi(0, int(want_he)))
	st["meat_stock_he"] = have - take
	return take


func _settle_tail(y: int, m: int, d: int) -> Dictionary:
	var rids: Array = _ordered_rids()
	var mk: String = "%d-%02d" % [y, m]
	for rid in rids:
		var g: Dictionary = GranaryV4._g(_core, str(rid))
		if (g["settled_months"] as Dictionary).has(mk):
			continue
		var dr: Dictionary = _rules.rng_int("misc", 0, 9999)
		if not bool(dr.get("ok", false)):
			return _fail("V6_MISC_RNG_FAILED", str(dr.get("error", "misc 抽取失败")))
		var sr: Dictionary = _core.apply_transaction({"kind": "settle_month", "region_id": str(rid), "month_key": mk, "misc_roll": int(dr["value"])}, y, m, d)
		if not bool(sr.get("ok", false)):
			return _fail("V6_SPOILAGE_SETTLE_FAILED", str(sr.get("message", sr.get("error", "月损耗失败"))))
	var fr: Dictionary = _core.apply_fallow_recovery(y, m, d)
	if not bool(fr.get("ok", false)):
		return _fail("V6_FALLOW_FAILED", str(fr.get("message", fr.get("error", "休耕恢复失败"))))
	if m == 12 and d == 30:
		var rr: Dictionary = GranaryV4.relief_all(_core, y, m, d)
		if not bool(rr.get("ok", false)):
			return _fail("V6_RELIEF_FAILED", str(rr.get("message", rr.get("error", "岁末未保护补粮失败"))))
		var yr: Dictionary = _core.year_end_population(y, m, d)
		if not bool(yr.get("ok", false)):
			return _fail("V6_YEAR_END_FAILED", str(yr.get("message", yr.get("error", "年结人口失败"))))
	return {"ok": true}


func settle_month_block(y: int, m: int, d: int) -> Dictionary:
	# 日期/历法合法性必须先于幂等早退：已结月也不接受 d!=30、非法月份或超时钟范围的年份。
	var clock: Dictionary = _rules.clock_snapshot()
	var clock_y: int = int(clock["year"])
	var clock_m: int = int(clock["month"])
	var start_y: int = int(clock.get("start_year", -100000))
	var end_y: int = int(clock.get("end_year", 100000))
	if d != 30 or m < 1 or m > 12 or y < start_y or y > end_y:
		return _fail("V6_SETTLE_DATE_INVALID", "月结块只接受合法历法月份的日30：请求 %d-%02d-%02d" % [y, m, d])
	var rids: Array = _ordered_rids()
	var mk: String = "%d-%02d" % [y, m]
	var settled_count: int = 0
	for rid0 in rids:
		var g0: Dictionary = GranaryV4._g(_core, str(rid0))
		if (g0["settled_months"] as Dictionary).has(mk):
			settled_count += 1
	# 全激活城已结：仅“已结月份 + 合法日30”幂等空操作成功；时钟可已推进到次月，
	# 但请求年月不得晚于当前时钟月。不再抽任何 RNG、不写事实、不改状态。
	if settled_count == rids.size():
		if y > clock_y or (y == clock_y and m > clock_m):
			return _fail("V6_SETTLE_DATE_INVALID", "月结块请求月份晚于当前时钟：请求 %d-%02d-%02d，时钟 %d-%02d-%02d" % [y, m, d, clock_y, clock_m, int(clock["day"])])
		return {"ok": true, "code": "OK", "message": "", "already_applied": true, "facts": []}
	# 部分已结不是可恢复的规范状态：整笔拒绝，由调用方回滚。
	if settled_count > 0:
		return _fail("V6_SETTLE_PARTIAL_SETTLED", "月结块部分已结：%s 已结 %d/%d 城，拒绝继续" % [mk, settled_count, rids.size()])
	# 月份/阶段守卫：未结月只能在当前时钟的日30 由 settlement 阶段调用。
	if clock_y != y or clock_m != m or int(clock["day"]) != 30:
		return _fail("V6_SETTLE_DATE_INVALID", "月结块只能在当前时钟的日30 执行：请求 %d-%02d-%02d，时钟 %d-%02d-%02d" % [y, m, d, clock_y, clock_m, int(clock["day"])])
	# 内部原子回滚：任何一步失败都恢复 core/v6/rules（含 misc RNG）到块前。
	var cp_core: Dictionary = _core.checkpoint()
	var cp_v6: Dictionary = checkpoint()
	var cp_rules: Dictionary = _rules.snapshot()
	for rid in rids:
		var lr: Dictionary = _settle_livestock_one(str(rid), y, m, d)
		if not bool(lr.get("ok", false)):
			_rollback_settle(cp_core, cp_v6, cp_rules)
			return lr
	for rid in rids:
		var dr: Dictionary = _settle_diet_one(str(rid), y, m, d)
		if not bool(dr.get("ok", false)):
			_rollback_settle(cp_core, cp_v6, cp_rules)
			return dr
	var tr: Dictionary = _settle_tail(y, m, d)
	if not bool(tr.get("ok", false)):
		_rollback_settle(cp_core, cp_v6, cp_rules)
		return tr
	return {"ok": true, "code": "OK", "message": "", "facts": []}


func _rollback_settle(cp_core: Dictionary, cp_v6: Dictionary, cp_rules: Dictionary) -> void:
	_core.restore_checkpoint(cp_core)
	restore_checkpoint(cp_v6)
	_rules.restore_checkpoint(cp_rules)


func _settle_month_block_legacy(y: int, m: int, d: int) -> Dictionary:
	var rids: Array = _ordered_rids()
	for rid in rids:
		var lr: Dictionary = _settle_livestock_one(str(rid), y, m, d)
		if not bool(lr.get("ok", false)):
			return lr
	for rid in rids:
		var dr: Dictionary = _settle_diet_one(str(rid), y, m, d)
		if not bool(dr.get("ok", false)):
			return dr
	return _settle_tail(y, m, d)


func set_livestock(txn: Dictionary) -> Dictionary:
	var allowed: Array = ["kind", "region_id", "animal", "count"]
	for k in txn.keys():
		if not allowed.has(str(k)):
			return _fail("INVALID_ARGUMENT", "set_livestock 含未知字段：%s" % str(k))
	if not txn.has("region_id") or typeof(txn["region_id"]) != TYPE_STRING:
		return _fail("INVALID_ARGUMENT", "region_id 必须为非空字符串")
	var rc: Dictionary = _core._check_region(txn["region_id"])
	if not bool(rc.get("ok", false)):
		return {"ok": false, "code": str(rc.get("code", "UNKNOWN_REGION")), "message": str(rc.get("message", "")), "error": str(rc.get("message", "")), "facts": []}
	var rid: String = str(txn["region_id"])
	if not txn.has("animal") or typeof(txn["animal"]) != TYPE_STRING or not ANIMALS.has(str(txn["animal"])):
		return _fail("INVALID_LIVESTOCK_COUNT", "animal 必须为六畜之一")
	var animal: String = str(txn["animal"])
	if not txn.has("count") or not ValueUtils.is_integral(txn["count"]) or int(txn["count"]) < 0:
		return _fail("INVALID_LIVESTOCK_COUNT", "count 必须为非负整数")
	var cnt: int = int(txn["count"])
	var live: Dictionary = _live()
	if animal == "horse":
		var cap: int = int(_tables["horse_pasture_capacity"]["horse_pasture_capacity_heads"][rid])
		if cnt > cap:
			return _fail("HORSE_PASTURE_CAPACITY_EXCEEDED", "马头数超过独立马场容量 %d" % cap)
	else:
		var cap2: int = int(live["city_caps"][animal])
		if cnt > cap2:
			return _fail("LIVESTOCK_CAP_EXCEEDED", "%s 头数超过城内上限 %d" % [animal, cap2])
	var st: Dictionary = _state["regions"][rid]
	var before: int = int(st["heads"][animal])
	if before == cnt:
		return {"ok": true, "code": "OK", "message": "", "already_applied": true, "facts": []}
	var clock: Dictionary = _rules.clock_snapshot()
	var y: int = int(clock["year"]); var m: int = int(clock["month"]); var d: int = int(clock["day"])
	st["heads"][animal] = cnt
	var f: Dictionary = _append_fact({"kind": "livestock_adjust", "after_old_fact_id": _frontier(), "date": {"year": y, "month": m, "day": d}, "day_index": Agronomy.abs_day(y, m, d), "region_id": rid, "animal": animal, "count_before": before, "count_after": cnt})
	st["last_fact_id"] = int(f["fact_id"])
	return {"ok": true, "code": "OK", "message": "", "facts": [f]}


func on_harvest_grain(harvest_fact: Dictionary) -> Dictionary:
	if str(harvest_fact.get("kind", "")) != "harvest_yield":
		return {"ok": true}
	if str(harvest_fact.get("output_kind", "")) != "grain":
		return {"ok": true}
	if str(harvest_fact.get("inventory_posting_status", "")) != "POSTED_W3_04_GRANARY":
		return _fail("V6_HARVEST_NOT_POSTED", "籽粒收获未过账，拒绝牛粮钩子")
	var rid: String = str(harvest_fact["region_id"])
	var crop_id: String = str(harvest_fact["crop_id"])
	var harvest_id: int = int(harvest_fact["fact_id"])
	var st: Dictionary = _state["regions"][rid]
	var bp: int = int(st["services"]["cattle_harvest_bonus_bp"])
	var net: int = int(harvest_fact["output_units"])
	var g: Dictionary = GranaryV4._g(_core, rid)
	var room_before: int = maxi(0, int(g["capacity_he"]) - GranaryV4._total(g))
	var bonus: int = (net * bp) / 10000
	var stored: int = mini(bonus, room_before)
	var overflow: int = bonus - stored
	var store_id: int = 0
	var clock: Dictionary = _rules.clock_snapshot()
	var y: int = int(clock["year"]); var m: int = int(clock["month"]); var d: int = int(clock["day"])
	if stored > 0:
		var sr: Dictionary = _core.apply_transaction({"kind": "store", "region_id": rid, "crop_id": crop_id, "account": "general", "qty_he": stored, "reason": "external_store", "source_fact_id": harvest_id}, y, m, d)
		if not bool(sr.get("ok", false)):
			return _fail("V6_BONUS_STORE_FAILED", str(sr.get("message", sr.get("error", "牛粮配对入库失败"))))
		store_id = int(sr["facts"][0]["fact_id"])
	var anchor: int = _frontier()
	if store_id > 0:
		anchor = store_id
	else:
		anchor = harvest_id
	var bf: Dictionary = _append_fact({
		"kind": "cattle_bonus_harvest", "after_old_fact_id": anchor,
		"year": y, "month": m, "day": d, "region_id": rid,
		"harvest_fact_id": harvest_id, "store_fact_id": store_id, "crop_id": crop_id, "bp": bp,
		"v3_net_harvest_he": net, "room_before_he": room_before, "bonus_he": bonus,
		"stored_he": stored, "overflow_he": overflow,
	})
	st["last_fact_id"] = int(bf["fact_id"])
	return {"ok": true, "fact": bf}


func get_city_livestock_view(rid: String) -> Dictionary:
	if not _state["regions"].has(rid):
		return _fail("UNKNOWN_REGION", "未知地区：%s" % rid)
	var st: Dictionary = _state["regions"][rid]
	var last: Dictionary = {}
	for f in _ledger:
		if str(f.get("kind", "")) == "livestock_month" and str(f.get("region_id", "")) == rid:
			last = f.duplicate(true)
	return {"ok": true, "region_id": rid, "heads": (st["heads"] as Dictionary).duplicate(true), "city_caps": (_live()["city_caps"] as Dictionary).duplicate(true), "horse_pasture_capacity_heads": int(_tables["horse_pasture_capacity"]["horse_pasture_capacity_heads"][rid]), "last_labor": (st["last_labor"] as Dictionary).duplicate(true), "last_livestock_month": last, "meat_stock_he": int(st["meat_stock_he"]), "services": (st["services"] as Dictionary).duplicate(true), "strategic_resources": (st["strategic_resources"] as Dictionary).duplicate(true)}


func get_city_resources(rid: String) -> Dictionary:
	if not _state["regions"].has(rid):
		return _fail("UNKNOWN_REGION", "未知地区：%s" % rid)
	var st: Dictionary = _state["regions"][rid]
	var sr: Dictionary = st["strategic_resources"]
	return {"ok": true, "region_id": rid, "cattle_hide_units": int(sr["cattle_hide_units"]), "arrow_feather_units": int(sr["arrow_feather_units"]), "wool_units": int(sr["wool_units"]), "meat_stock_he": int(st["meat_stock_he"]), "military_horses_available_heads": int(st["heads"]["horse"])}


func snapshot_extra() -> Dictionary:
	return {"state": _state.duplicate(true), "ledger": _ledger.duplicate(true), "rng": rng_snapshot(), "next_fact_id": _next_fact_id, "tables_hash": _tables_hash}


static func validate_extra_and_load(core: RefCounted, rules: RefCounted, tables_v6: Dictionary, hash_v6: String, extra: Dictionary) -> Dictionary:
	# 结构校验与恢复由 EconomySession 的重演驱动负责；本函数供重演后构建候选对象。
	var v6: RefCounted = load("res://godot/scripts/economy/economy_v6.gd").new()
	v6._core = core
	v6._rules = rules
	v6._tables = tables_v6
	v6._tables_hash = hash_v6
	v6._state = (extra["state"] as Dictionary).duplicate(true)
	v6._ledger = (extra["ledger"] as Array).duplicate(true)
	v6._next_fact_id = int(extra["next_fact_id"])
	v6._rng_seed = int((extra["rng"] as Dictionary).get("seed", 1))
	v6._rng_state = int(str((extra["rng"] as Dictionary).get("state", "0")))
	return {"ok": true, "v6": v6}
