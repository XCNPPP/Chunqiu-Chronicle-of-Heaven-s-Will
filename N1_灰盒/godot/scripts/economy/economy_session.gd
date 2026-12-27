extends RefCounted
## W3-01 会话门面：未改动的 W1 RulesCore + TickEngine 与 W3 EconomyCore 的组合，唯一经济写入口。
## W3Snapshot = {w3_schema_version:1, rules:<W1 v1 九键原样>, economy:<W3 economy snapshot v1>}。
## 事务/日推进两半配对回滚：TickEngine 回滚 W1；本门面在失败时回滚经济半。
## W3-02 追加 create_v2/from_snapshot_v2；from_snapshot 按外层版本 1/2 分派，v1 路径保持原行为。

const RulesCore = preload("res://godot/scripts/core/rules_core.gd")
const TickEngine = preload("res://godot/scripts/core/tick_engine.gd")
const EconomyCore = preload("res://godot/scripts/economy/economy_core.gd")
const EconomyLoader = preload("res://godot/scripts/economy/economy_loader.gd")
const Agronomy = preload("res://godot/scripts/economy/economy_agronomy.gd")
const ValueUtils = preload("res://godot/scripts/core/value_utils.gd")

const SNAPSHOT_VERSION := 1
const SNAPSHOT_VERSION_V2 := 2
const SNAPSHOT_VERSION_V3 := 3
const SNAPSHOT_KEYS := ["w3_schema_version", "rules", "economy"]
const W3_STAGES := ["production", "consumption", "disaster", "settlement"]

var _rules: RefCounted = null
var _tick: RefCounted = null
var _core: RefCounted = null
var _tables: Dictionary = {}
var _raw_registry: Dictionary = {}
var _clock_config: Dictionary = {}
var _nation_id: String = ""
var _inject_settlement_failure_once: bool = false


static func _fail(error: String) -> Dictionary:
	return {"ok": false, "error": error}


func _setup(rules: RefCounted, core: RefCounted, raw_registry: Dictionary, tables: Dictionary, initial_args: Dictionary) -> Dictionary:
	_rules = rules
	_core = core
	_raw_registry = raw_registry.duplicate(true)
	_tables = tables
	_clock_config = {"start_year": int(rules.clock_snapshot()["start_year"]), "end_year": int(rules.clock_snapshot()["end_year"])}
	_nation_id = str(rules.nation_id())
	_inject_settlement_failure_once = bool(initial_args.get("inject_settlement_failure", false))
	_tick = TickEngine.new(_rules)
	var reg_prod: Dictionary = _tick.register_stage("production", Callable(self, "_stage_production"))
	if not bool(reg_prod.get("ok", false)):
		return _fail(str(reg_prod.get("error", "注册 production 失败")))
	var reg_cons: Dictionary = _tick.register_stage("consumption", Callable(self, "_stage_consumption"))
	if not bool(reg_cons.get("ok", false)):
		return _fail(str(reg_cons.get("error", "注册 consumption 失败")))
	var reg_dis: Dictionary = _tick.register_stage("disaster", Callable(self, "_stage_disaster"))
	if not bool(reg_dis.get("ok", false)):
		return _fail(str(reg_dis.get("error", "注册 disaster 失败")))
	var reg_set: Dictionary = _tick.register_stage("settlement", Callable(self, "_stage_settlement"))
	if not bool(reg_set.get("ok", false)):
		return _fail(str(reg_set.get("error", "注册 settlement 失败")))
	return {"ok": true, "error": ""}


static func create(seed_value: Variant, clock_config: Dictionary, raw_registry: Dictionary, nation_id: String, w3_tables: Dictionary, initial_args: Dictionary = {}) -> Dictionary:
	if typeof(clock_config) != TYPE_DICTIONARY or typeof(raw_registry) != TYPE_DICTIONARY or typeof(w3_tables) != TYPE_DICTIONARY:
		return _fail("clock_config/raw_registry/w3_tables 必须为字典")
	if typeof(nation_id) != TYPE_STRING or not EconomyLoader.NATION_IDS.has(nation_id):
		return _fail("未知国家：%s" % str(nation_id))
	if typeof(initial_args) != TYPE_DICTIONARY:
		return _fail("initial_args 必须为字典")
	for k in initial_args.keys():
		if not ["inject_settlement_failure"].has(str(k)):
			return _fail("initial_args 含未知键：%s" % str(k))
	var rules_res: Dictionary = RulesCore.create(seed_value, clock_config, raw_registry, nation_id)
	if not bool(rules_res.get("ok", false)):
		return _fail(str(rules_res.get("error", "W1 RulesCore 创建失败")))
	var rules: RefCounted = rules_res["rules"]
	var clock: Dictionary = rules.clock_snapshot()
	var econ_res: Dictionary = EconomyCore.create(w3_tables, nation_id, int(clock["year"]), int(clock["month"]))
	if not bool(econ_res.get("ok", false)):
		return _fail(str(econ_res.get("error", "W3 数据表/经济内核初始化失败")))
	var core: RefCounted = econ_res["core"]
	var session: RefCounted = load("res://godot/scripts/economy/economy_session.gd").new()
	var setup_res: Dictionary = session._setup(rules, core, raw_registry, core._tables, initial_args)
	if not bool(setup_res.get("ok", false)):
		return _fail(str(setup_res.get("error", "W3 会话装配失败")))
	return {"ok": true, "error": "", "session": session}


static func create_v2(seed_value: Variant, clock_config: Dictionary, raw_registry: Dictionary, nation_id: String, w3_tables_v2: Dictionary, initial_args: Dictionary = {}) -> Dictionary:
	if typeof(clock_config) != TYPE_DICTIONARY or typeof(raw_registry) != TYPE_DICTIONARY or typeof(w3_tables_v2) != TYPE_DICTIONARY:
		return _fail("clock_config/raw_registry/w3_tables_v2 必须为字典")
	if typeof(nation_id) != TYPE_STRING or not EconomyLoader.NATION_IDS.has(nation_id):
		return _fail("未知国家：%s" % str(nation_id))
	if typeof(initial_args) != TYPE_DICTIONARY:
		return _fail("initial_args 必须为字典")
	for k in initial_args.keys():
		if not ["inject_settlement_failure"].has(str(k)):
			return _fail("initial_args 含未知键：%s" % str(k))
	# 初态在种/休耕的绝对日由标准开局日推出；且 W1 开局只能是正月一日，故只接受 start_year=-770。
	var start_year_ok: bool = ValueUtils.is_integral(clock_config.get("start_year", null)) and int(clock_config["start_year"]) == -770
	var start_month_ok: bool = true
	if clock_config.has("start_month"):
		start_month_ok = ValueUtils.is_integral(clock_config["start_month"]) and int(clock_config["start_month"]) == 1
	if not start_year_ok or not start_month_ok:
		return _fail("UNSUPPORTED_START_CLOCK：W3-02 v2 只支持标准开局 start_year=-770、start_month=1")
	var rules_res: Dictionary = RulesCore.create(seed_value, clock_config, raw_registry, nation_id)
	if not bool(rules_res.get("ok", false)):
		return _fail(str(rules_res.get("error", "W1 RulesCore 创建失败")))
	var rules: RefCounted = rules_res["rules"]
	var clock: Dictionary = rules.clock_snapshot()
	if int(clock["year"]) != -770 or int(clock["month"]) != 1 or int(clock["day"]) != 1:
		return _fail("UNSUPPORTED_START_CLOCK：W3-02 v2 只支持标准开局 -770-01-01")
	var econ_res: Dictionary = EconomyCore.create_v2(w3_tables_v2, nation_id, int(clock["year"]), int(clock["month"]))
	if not bool(econ_res.get("ok", false)):
		return _fail(str(econ_res.get("error", "W3 v2 数据表/经济内核初始化失败")))
	var core: RefCounted = econ_res["core"]
	var session: RefCounted = load("res://godot/scripts/economy/economy_session.gd").new()
	var setup_res: Dictionary = session._setup(rules, core, raw_registry, core._tables, initial_args)
	if not bool(setup_res.get("ok", false)):
		return _fail(str(setup_res.get("error", "W3 会话装配失败")))
	return {"ok": true, "error": "", "session": session}


static func from_snapshot(snapshot: Variant, raw_registry: Dictionary, w3_tables: Dictionary) -> Dictionary:
	if typeof(snapshot) != TYPE_DICTIONARY:
		return _fail("W3Snapshot 必须为字典")
	var snap: Dictionary = snapshot as Dictionary
	if not EconomyCore._has_exact_keys(snap, SNAPSHOT_KEYS):
		return _fail("W3Snapshot 顶层字段必须恰为 w3_schema_version/rules/economy")
	if not ValueUtils.is_integral(snap["w3_schema_version"]):
		return _fail("W3Snapshot w3_schema_version 不支持")
	var version: int = int(snap["w3_schema_version"])
	if version == SNAPSHOT_VERSION_V2:
		if typeof(w3_tables) != TYPE_DICTIONARY:
			return _fail("raw_registry/w3_tables 必须为字典")
		return _from_snapshot_v2_checked(snap, raw_registry, w3_tables)
	if version == 4:
		if typeof(w3_tables) != TYPE_DICTIONARY:
			return _fail("raw_registry/w3_tables 必须为字典")
		return _from_snapshot_v4_checked(snap, raw_registry, w3_tables)
	if version == SNAPSHOT_VERSION_V3:
		if typeof(w3_tables) != TYPE_DICTIONARY:
			return _fail("raw_registry/w3_tables 必须为字典")
		return _from_snapshot_v3_checked(snap, raw_registry, w3_tables)
	if version != SNAPSHOT_VERSION:
		return _fail("W3Snapshot w3_schema_version 不支持")
	if typeof(snap["rules"]) != TYPE_DICTIONARY or typeof(snap["economy"]) != TYPE_DICTIONARY:
		return _fail("W3Snapshot rules/economy 必须为字典")
	if typeof(raw_registry) != TYPE_DICTIONARY or typeof(w3_tables) != TYPE_DICTIONARY:
		return _fail("raw_registry/w3_tables 必须为字典")
	var rules_res: Dictionary = RulesCore.from_snapshot((snap["rules"] as Dictionary).duplicate(true), raw_registry)
	if not bool(rules_res.get("ok", false)):
		return _fail("W1 rules 快照无效：%s" % str(rules_res.get("error", "")))
	var rules: RefCounted = rules_res["rules"]
	var clock: Dictionary = rules.clock_snapshot()
	# 经济半的 labor_month 必须绑定 W1 真实时钟；不能由快照自己的年月自证“现在”。
	var econ_res: Dictionary = EconomyCore.from_snapshot((snap["economy"] as Dictionary).duplicate(true), w3_tables, int(clock["year"]), int(clock["month"]), int(clock["day"]))
	if not bool(econ_res.get("ok", false)):
		return _fail("W3 economy 快照无效：%s" % str(econ_res.get("error", "")))
	var core: RefCounted = econ_res["core"]
	if str(rules.nation_id()) != core.active_nation_id():
		return _fail("W1 rules.nation_id 与 W3 economy.active_nation_id 不一致")
	var session: RefCounted = load("res://godot/scripts/economy/economy_session.gd").new()
	var setup_res: Dictionary = session._setup(rules, core, raw_registry, core._tables, {})
	if not bool(setup_res.get("ok", false)):
		return _fail(str(setup_res.get("error", "W3 会话装配失败")))
	return {"ok": true, "error": "", "session": session}


static func from_snapshot_v2(snapshot: Variant, raw_registry: Dictionary, w3_tables: Dictionary) -> Dictionary:
	if typeof(snapshot) != TYPE_DICTIONARY:
		return _fail("W3Snapshot 必须为字典")
	var snap: Dictionary = snapshot as Dictionary
	if not EconomyCore._has_exact_keys(snap, SNAPSHOT_KEYS):
		return _fail("W3Snapshot 顶层字段必须恰为 w3_schema_version/rules/economy")
	if not ValueUtils.is_integral(snap["w3_schema_version"]) or int(snap["w3_schema_version"]) != SNAPSHOT_VERSION_V2:
		return _fail("W3Snapshot w3_schema_version 必须为 2")
	if typeof(snap["rules"]) != TYPE_DICTIONARY or typeof(snap["economy"]) != TYPE_DICTIONARY:
		return _fail("W3Snapshot rules/economy 必须为字典")
	if typeof(raw_registry) != TYPE_DICTIONARY or typeof(w3_tables) != TYPE_DICTIONARY:
		return _fail("raw_registry/w3_tables 必须为字典")
	return _from_snapshot_v2_checked(snap, raw_registry, w3_tables)


static func _from_snapshot_v2_checked(snap: Dictionary, raw_registry: Dictionary, w3_tables: Dictionary) -> Dictionary:
	if typeof(raw_registry) != TYPE_DICTIONARY:
		return _fail("raw_registry/w3_tables 必须为字典")
	if typeof(snap["rules"]) != TYPE_DICTIONARY or typeof(snap["economy"]) != TYPE_DICTIONARY:
		return _fail("W3Snapshot rules/economy 必须为字典")
	var rules_res: Dictionary = RulesCore.from_snapshot((snap["rules"] as Dictionary).duplicate(true), raw_registry)
	if not bool(rules_res.get("ok", false)):
		return _fail("W1 rules 快照无效：%s" % str(rules_res.get("error", "")))
	var rules: RefCounted = rules_res["rules"]
	var clock: Dictionary = rules.clock_snapshot()
	var econ_res: Dictionary = EconomyCore.from_snapshot_v2((snap["economy"] as Dictionary).duplicate(true), w3_tables, int(clock["year"]), int(clock["month"]), int(clock["day"]))
	if not bool(econ_res.get("ok", false)):
		return _fail("W3 economy v2 快照无效：%s" % str(econ_res.get("error", "")))
	var core: RefCounted = econ_res["core"]
	if str(rules.nation_id()) != core.active_nation_id():
		return _fail("W1 rules.nation_id 与 W3 economy.active_nation_id 不一致")
	var session: RefCounted = load("res://godot/scripts/economy/economy_session.gd").new()
	var setup_res: Dictionary = session._setup(rules, core, raw_registry, core._tables, {})
	if not bool(setup_res.get("ok", false)):
		return _fail(str(setup_res.get("error", "W3 会话装配失败")))
	return {"ok": true, "error": "", "session": session}

static func create_v3(seed_value: Variant, clock_config: Dictionary, raw_registry: Dictionary, nation_id: String, w3_tables_v3: Dictionary, initial_args: Dictionary = {}) -> Dictionary:
	if typeof(clock_config) != TYPE_DICTIONARY or typeof(raw_registry) != TYPE_DICTIONARY or typeof(w3_tables_v3) != TYPE_DICTIONARY:
		return _fail("clock_config/raw_registry/w3_tables_v3 必须为字典")
	if typeof(nation_id) != TYPE_STRING or not EconomyLoader.NATION_IDS.has(nation_id):
		return _fail("未知国家：%s" % str(nation_id))
	if typeof(initial_args) != TYPE_DICTIONARY:
		return _fail("initial_args 必须为字典")
	for k in initial_args.keys():
		if not ["inject_settlement_failure"].has(str(k)):
			return _fail("initial_args 含未知键：%s" % str(k))
	if not ValueUtils.is_integral(clock_config.get("start_year", null)) or int(clock_config["start_year"]) != -770:
		return _fail("UNSUPPORTED_START_CLOCK：W3-03 v3 只支持 start_year=-770")
	if clock_config.has("start_month") and (not ValueUtils.is_integral(clock_config["start_month"]) or int(clock_config["start_month"]) != 1):
		return _fail("UNSUPPORTED_START_CLOCK：W3-03 v3 只支持 start_month=1")
	var rules_res: Dictionary = RulesCore.create(seed_value, clock_config, raw_registry, nation_id)
	if not bool(rules_res.get("ok", false)):
		return _fail(str(rules_res.get("error", "W1 RulesCore 创建失败")))
	var rules: RefCounted = rules_res["rules"]
	var clock: Dictionary = rules.clock_snapshot()
	if int(clock["year"]) != -770 or int(clock["month"]) != 1 or int(clock["day"]) != 1:
		return _fail("UNSUPPORTED_START_CLOCK：W3-03 v3 只支持标准开局 -770-01-01")
	var econ_res: Dictionary = EconomyCore.create_v3(w3_tables_v3, nation_id, int(clock["year"]), int(clock["month"]))
	if not bool(econ_res.get("ok", false)):
		return _fail(str(econ_res.get("error", "W3 v3 数据表/经济内核初始化失败")))
	var core: RefCounted = econ_res["core"]
	var session: RefCounted = load("res://godot/scripts/economy/economy_session.gd").new()
	var setup_res: Dictionary = session._setup(rules, core, raw_registry, core._tables, initial_args)
	if not bool(setup_res.get("ok", false)):
		return _fail(str(setup_res.get("error", "W3 会话装配失败")))
	return {"ok": true, "error": "", "session": session}

static func _from_snapshot_v3_checked(snap: Dictionary, raw_registry: Dictionary, w3_tables: Dictionary) -> Dictionary:
	if typeof(raw_registry) != TYPE_DICTIONARY:
		return _fail("raw_registry/w3_tables 必须为字典")
	if typeof(snap["rules"]) != TYPE_DICTIONARY or typeof(snap["economy"]) != TYPE_DICTIONARY:
		return _fail("W3Snapshot rules/economy 必须为字典")
	var rules_res: Dictionary = RulesCore.from_snapshot((snap["rules"] as Dictionary).duplicate(true), raw_registry)
	if not bool(rules_res.get("ok", false)):
		return _fail("W1 rules 快照无效：%s" % str(rules_res.get("error", "")))
	var rules: RefCounted = rules_res["rules"]
	var clock: Dictionary = rules.clock_snapshot()
	var econ_res: Dictionary = EconomyCore.from_snapshot_v3((snap["economy"] as Dictionary).duplicate(true), w3_tables, int(clock["year"]), int(clock["month"]), int(clock["day"]))
	if not bool(econ_res.get("ok", false)):
		return _fail("W3 economy v3 快照无效：%s" % str(econ_res.get("error", "")))
	var core: RefCounted = econ_res["core"]
	# 天气事实不是自我认证：从 W1 可信种子独立重放天气/虫害流，并核对每条月事实和流末态。
	var rng_origin_error: String = _verify_weather_rng_origin(core, snap["rules"])
	if rng_origin_error != "":
		return _fail(rng_origin_error)
	if str(rules.nation_id()) != core.active_nation_id():
		return _fail("W1 rules.nation_id 与 W3 economy.active_nation_id 不一致")
	var session: RefCounted = load("res://godot/scripts/economy/economy_session.gd").new()
	var setup_res: Dictionary = session._setup(rules, core, raw_registry, core._tables, {})
	if not bool(setup_res.get("ok", false)):
		return _fail(str(setup_res.get("error", "W3 会话装配失败")))
	return {"ok": true, "error": "", "session": session}


static func _verify_weather_rng_origin(core: RefCounted, rules_snap: Dictionary) -> String:
	var seed_v: Variant = (rules_snap as Dictionary).get("seed", null)
	if not ValueUtils.is_integral(seed_v) or int(seed_v) <= 0:
		return "W3_WEATHER_RNG_SEED_INVALID：rules.seed 必须为正整数"
	var rng: RefCounted = load("res://godot/scripts/core/rng_streams.gd").new(int(seed_v))
	var rids: Array = core._ordered_region_ids()
	rids.sort()
	var month_seen: Dictionary = {}
	var expected_facts: int = 0
	for fv in core._ledger:
		var f: Dictionary = fv
		if str(f["kind"]) != "weather_month":
			continue
		var my: String = "%d-%02d" % [int(f["date"]["year"]), int(f["date"]["month"])]
		if month_seen.has(my):
			continue
		month_seen[my] = true
		for rid in rids:
			var wr: Dictionary = core._weather_fact_for(0, str(rid), int(f["date"]["year"]), int(f["date"]["month"]), {"rain_roll": 0, "pest_roll": 0, "frost_roll": 0, "warm_winter_roll": 0})
			var wstream: RandomNumberGenerator = rng.get_stream("weather")
			var pstream: RandomNumberGenerator = rng.get_stream("pest")
			var draws: Dictionary = {"rain_roll": wstream.randi_range(0, 9999), "frost_roll": wstream.randi_range(0, 9999), "warm_winter_roll": wstream.randi_range(0, 9999), "pest_roll": pstream.randi_range(0, 9999)}
			var found: Dictionary = {}
			for cand in core._ledger:
				if str(cand["kind"]) == "weather_month" and str(cand["region_id"]) == str(rid) and int(cand["date"]["year"]) == int(f["date"]["year"]) and int(cand["date"]["month"]) == int(f["date"]["month"]):
					found = cand
					break
			if found.is_empty():
				return "W3_WEATHER_FACT_MISSING：%s@%s" % [str(rid), my]
			for rk in draws.keys():
				if int(found[rk]) != int(draws[rk]):
					return "W3_WEATHER_RNG_MISMATCH：%s@%s.%s 台账值=%s，可信种子复算=%s" % [str(rid), my, rk, str(found[rk]), str(draws[rk])]
			expected_facts += 1
	if core.schema_version() == 4:
		# 每仓已结月按账本时间顺序恰好一次 misc 抽数（含空仓命中/未命中）；核 roll 与此前校验过的 rng.seed。
		for fv4 in core._ledger:
			var fmis: Dictionary = fv4
			if str(fmis["kind"]) != "spoilage_loss":
				continue
			var mroll: int = int(rng.get_stream("misc").randi_range(0, 9999))
			if int(fmis.get("misc_roll", -1)) != mroll:
				return "W3_MISC_RNG_MISMATCH：%s@%s misc_roll=%s，可信种子复算=%d" % [str(fmis["region_id"]), str(fmis["month_key"]), str(fmis.get("misc_roll", null)), mroll]
	var final_rng: Dictionary = rng.snapshot()
	var snap_rng: Dictionary = rules_snap.get("rng", {})
	var domains: Array = ["weather", "pest"]
	if core.schema_version() == 4:
		domains.append("misc")
	for domain in domains:
		if str((snap_rng.get(domain, {}) as Dictionary).get("state", "")) != str(final_rng[domain]["state"]):
			return "W3_WEATHER_RNG_STATE_MISMATCH：rules.rng.%s 末态与按台账复算抽取次数不一致" % domain
	return ""


func _stage_production(_rules_arg: RefCounted, _ctx: Dictionary) -> Dictionary:
	var clock: Dictionary = _rules.clock_snapshot()
	if _core.schema_version() >= 3:
		var due: Dictionary = _core.evaluate_agronomy_deadlines(int(clock["year"]), int(clock["month"]), int(clock["day"]))
		if not bool(due.get("ok", false)):
			return {"ok": false, "error": str(due.get("message", "农时到期检查失败"))}
	if int(clock["day"]) == 1:
		var res: Dictionary = _core.ensure_labor_month(int(clock["year"]), int(clock["month"]))
		if not bool(res.get("ok", false)):
			return {"ok": false, "error": str(res.get("message", "月初工日账失败"))}
		if _core.schema_version() >= 3:
			var rolls: Array = []
			var rids: Array = _core._ordered_region_ids()
			rids.sort()
			for rid in rids:
				var draw_rain: Dictionary = _rules.rng_int("weather", 0, 9999)
				var draw_frost: Dictionary = _rules.rng_int("weather", 0, 9999)
				var draw_warm: Dictionary = _rules.rng_int("weather", 0, 9999)
				var draw_pest: Dictionary = _rules.rng_int("pest", 0, 9999)
				if not bool(draw_rain.get("ok", false)) or not bool(draw_frost.get("ok", false)) or not bool(draw_warm.get("ok", false)) or not bool(draw_pest.get("ok", false)):
					return {"ok": false, "error": "月度天气随机抽取失败：" + str(draw_rain.get("error", "")) + str(draw_frost.get("error", "")) + str(draw_pest.get("error", ""))}
				rolls.append({"rain_roll": int(draw_rain["value"]), "pest_roll": int(draw_pest["value"]), "frost_roll": int(draw_frost["value"]), "warm_winter_roll": int(draw_warm["value"])})
			var wres: Dictionary = _core.ensure_weather_month(int(clock["year"]), int(clock["month"]), 1, rolls)
			if not bool(wres.get("ok", false)):
				return {"ok": false, "error": str(wres.get("message", "月度天气/水分推进失败"))}
	return {"ok": true, "error": ""}


func _stage_consumption(_rules_arg: RefCounted, _ctx: Dictionary) -> Dictionary:
	return {"ok": true, "error": ""}


func _stage_disaster(_rules_arg: RefCounted, _ctx: Dictionary) -> Dictionary:
	return {"ok": true, "error": ""}


func _stage_settlement(_rules_arg: RefCounted, ctx: Dictionary) -> Dictionary:
	if bool(ctx.get("is_month_end", false)) and _core.schema_version() == 4:
		var ck: Dictionary = _rules.clock_snapshot()
		var settle_rids: Array = _core._ordered_region_ids()
		settle_rids.sort()
		for rid in settle_rids:
			var mk: String = "%d-%02d" % [int(ck["year"]), int(ck["month"])]
			var gg: Dictionary = _core.GranaryV4._g(_core, str(rid))
			if (gg["settled_months"] as Dictionary).has(mk):
				continue
			var dr: Dictionary = _rules.rng_int("misc", 0, 9999)
			if not bool(dr.get("ok", false)):
				return {"ok": false, "error": "月度仓储意外损耗 misc 域抽取失败：" + str(dr.get("error", ""))}
			var sr: Dictionary = _core.apply_transaction({"kind": "settle_month", "region_id": str(rid), "month_key": mk, "misc_roll": int(dr["value"])}, int(ck["year"]), int(ck["month"]), int(ck["day"]))
			if not bool(sr.get("ok", false)):
				return {"ok": false, "error": str(sr.get("message", "月度粮仓损耗结算失败"))}
	if bool(ctx.get("is_month_end", false)) and (_core.schema_version() == 2 or _core.schema_version() >= 3):
		var clock_m: Dictionary = _rules.clock_snapshot()
		var fallow_res: Dictionary = _core.apply_fallow_recovery(int(clock_m["year"]), int(clock_m["month"]), int(clock_m["day"]))
		if not bool(fallow_res.get("ok", false)):
			return {"ok": false, "error": str(fallow_res.get("message", "月末休耕恢复失败"))}
	if bool(ctx.get("is_year_end", false)):
		var clock: Dictionary = _rules.clock_snapshot()
		if _core.schema_version() == 4:
			var rr: Dictionary = _core.GranaryV4.relief_all(_core, int(clock["year"]), int(clock["month"]), int(clock["day"]))
			if not bool(rr.get("ok", false)):
				return {"ok": false, "error": str(rr.get("message", "岁末义仓补粮失败"))}
		var res: Dictionary = _core.year_end_population(int(clock["year"]), int(clock["month"]), int(clock["day"]))
		if not bool(res.get("ok", false)):
			return {"ok": false, "error": str(res.get("message", "岁末人口结算失败"))}
		if _inject_settlement_failure_once:
			_inject_settlement_failure_once = false
			return {"ok": false, "error": "测试注入：settlement 在岁末人口结算后失败"}
	return {"ok": true, "error": ""}


# ============================================================ public read/config
func nation_id() -> String:
	return _nation_id


func table_hash() -> String:
	return _core.table_hash()


func clock_snapshot() -> Dictionary:
	return _rules.clock_snapshot()


func checkpoint_pair() -> Dictionary:
	return {"rules": _rules.snapshot(), "economy": _core.checkpoint()}


func preview_labor(region_id: Variant) -> Dictionary:
	return _core.preview_labor(region_id)


func get_plot(plot_id: Variant, today_abs_value: int = -1) -> Dictionary:
	return _core.get_plot(plot_id, _query_today_abs(today_abs_value))


func list_region_plots(region_id: Variant, today_abs_value: int = -1) -> Dictionary:
	return _core.list_region_plots(region_id, _query_today_abs(today_abs_value))


## 只读派生查询默认使用 W1 真实时钟日（年/月/日），不再用 labor_month 的月初占位。
func _query_today_abs(today_abs_value: int) -> int:
	if today_abs_value != -1:
		return today_abs_value
	var c: Dictionary = _rules.clock_snapshot()
	return Agronomy.abs_day(int(c["year"]), int(c["month"]), int(c["day"]))


func get_crop_calendar(crop_id: Variant, region_id: Variant) -> Dictionary:
	return _core.get_crop_calendar(crop_id, region_id)


func get_region_seed_balance(region_id: Variant) -> Dictionary:
	if _core.schema_version() == 4:
		var rc: Dictionary = _core._check_region(region_id)
		if not bool(rc.ok): return rc
		var g: Dictionary = _core._state["granaries"]["regions"][str(region_id)]
		var out: Dictionary = {}
		for cd in _core._tables["crops"]["crops"]: out[str(cd["id"])] = _core.GranaryV4._balance(g, "seed", str(cd["id"]))
		return {"ok": true, "code": "OK", "message": "", "region_id": str(region_id), "seed_balances": out}
	return _core.get_region_seed_balance(region_id)


func get_region_byproducts(region_id: Variant) -> Dictionary:
	return _core.get_region_byproducts(region_id)


# ============================================================ public write facade
func economy_request(txn: Dictionary) -> Dictionary:
	var before: Dictionary = _core.checkpoint()
	if typeof(txn) != TYPE_DICTIONARY:
		return {"ok": false, "code": "INVALID_TRANSACTION", "message": "事务必须为字典", "facts": []}
	var clock: Dictionary = _rules.clock_snapshot()
	var year: int = int(clock["year"])
	var month: int = int(clock["month"])
	var day: int = int(clock["day"])
	var rules_before: Dictionary = _rules.snapshot() if _core.schema_version() == 4 else {}
	var sync_res: Dictionary = _core.ensure_labor_month(year, month)
	if not bool(sync_res.get("ok", false)):
		_core.restore_checkpoint(before)
		if not rules_before.is_empty(): _rules.restore_checkpoint(rules_before)
		return {"ok": false, "code": str(sync_res.get("code", "STALE_LABOR_MONTH")), "message": str(sync_res.get("message", "当月工日账同步失败")), "facts": []}
	var effective: Dictionary = txn
	if _core.schema_version() == 4 and str(txn.get("kind", "")) == "settle_month" and day == 30 and typeof(txn.get("region_id", null)) == TYPE_STRING and typeof(txn.get("month_key", null)) == TYPE_STRING:
		var rc0: Dictionary = _core._check_region(txn["region_id"])
		if bool(rc0.get("ok", false)):
			var gg0: Dictionary = _core.GranaryV4._g(_core, str(txn["region_id"]))
			if not (gg0["settled_months"] as Dictionary).has(str(txn["month_key"])):
				# 每仓每未结月必须按 region_id 升序结算一次：公开 settle_month 只允许结算第一个未结区，
				# 前序区未结则整笔拒绝且不消耗 misc 随机数（否则调用顺序会改变 RNG 归属与命中分配）。
				if str(txn["month_key"]) == "%d-%02d" % [year, month]:
					for rid0 in _core._ordered_region_ids():
						if str(rid0) == str(txn["region_id"]):
							break
						var gp0: Dictionary = _core.GranaryV4._g(_core, str(rid0))
						if not (gp0["settled_months"] as Dictionary).has(str(txn["month_key"])):
							_core.restore_checkpoint(before)
							if not rules_before.is_empty(): _rules.restore_checkpoint(rules_before)
							return {"ok": false, "code": "SETTLEMENT_ORDER_VIOLATION", "message": "月结必须按 region_id 升序：%s 尚未结算 %s，不能先结算 %s" % [str(rid0), str(txn["month_key"]), str(txn["region_id"])], "facts": []}
				var mdraw: Dictionary = _rules.rng_int("misc", 0, 9999)
				if not bool(mdraw.get("ok", false)):
					_core.restore_checkpoint(before)
					_rules.restore_checkpoint(rules_before)
					return {"ok": false, "code": "MISC_RNG_FAILED", "message": str(mdraw.get("error", "misc 抽取失败")), "facts": []}
				effective = txn.duplicate(true)
				effective["misc_roll"] = int(mdraw["value"])
	var res: Dictionary = _core.apply_transaction(effective, year, month, day)
	if not bool(res.get("ok", false)):
		_core.restore_checkpoint(before)
		if not rules_before.is_empty(): _rules.restore_checkpoint(rules_before)
		return {"ok": false, "code": str(res.get("code", "INVALID_TRANSACTION")), "message": str(res.get("message", "")), "facts": []}
	return res


func request_labor_allocation(region_id: String, demands: Array) -> Dictionary:
	return economy_request({"kind": "labor_allocate", "region_id": region_id, "demands": demands})


func transfer_people(from_region: String, to_region: String, class_id: String, age_bucket: Variant, qty: Variant, sex: String = "any", reason: String = "transfer", status: String = "regular") -> Dictionary:
	return economy_request({
		"kind": "transfer_people",
		"from_region": from_region,
		"to_region": to_region,
		"class_id": class_id,
		"age_bucket": age_bucket,
		"qty": qty,
		"sex": sex,
		"reason": reason,
		"status": status,
	})


func hidden_attachment(region_id: String, class_id: String, age_bucket: Variant, qty: Variant, direction: String = "attach", sex: String = "any", reason: String = "") -> Dictionary:
	var txn: Dictionary = {
		"kind": "hidden_attachment",
		"region_id": region_id,
		"class_id": class_id,
		"age_bucket": age_bucket,
		"qty": qty,
		"sex": sex,
		"direction": direction,
	}
	if reason != "":
		txn["reason"] = reason
	return economy_request(txn)


func run_day() -> Dictionary:
	var before: Dictionary = _core.checkpoint()
	var res: Dictionary = _tick.run_day()
	if not bool(res.get("ok", false)):
		var restore_res: Dictionary = _core.restore_checkpoint(before)
		var out: Dictionary = res.duplicate(true)
		out["w3_rolled_back"] = bool(restore_res.get("ok", false))
		out["w3_rollback_error"] = str(restore_res.get("error", ""))
		return out
	return res


func run_days(count: int) -> Dictionary:
	if not ValueUtils.is_integral(count) or count < 0:
		return {"ok": false, "error": "count 必须为非负整数", "days_run": 0, "years_finished": 0, "clock": _rules.clock_snapshot()}
	if count > 36000:
		return {"ok": false, "error": "count 过大（上限 36000）", "days_run": 0, "years_finished": 0, "clock": _rules.clock_snapshot()}
	var ran: int = 0
	var years_finished: int = 0
	for _i in range(count):
		var res: Dictionary = run_day()
		if not bool(res.get("ok", false)):
			return {
				"ok": false,
				"error": str(res.get("error", "推进失败")),
				"days_run": ran,
				"years_finished": years_finished,
				"clock": _rules.clock_snapshot(),
			}
		ran += 1
		if bool(res.get("year_finished", false)):
			years_finished += 1
	var final_clock: Dictionary = _rules.clock_snapshot()
	return {
		"ok": true,
		"error": "",
		"days_run": ran,
		"years_finished": years_finished,
		"clock": final_clock,
		"finished": bool(final_clock.get("finished", false)),
	}


func snapshot() -> Dictionary:
	return {
		"w3_schema_version": _core.schema_version(),
		"rules": _rules.snapshot(),
		"economy": _core.snapshot(),
	}


func report_view() -> Dictionary:
	return {
		"rules": _rules.snapshot(),
		"economy": _core.snapshot(),
	}


func clone() -> Dictionary:
	return from_snapshot(snapshot(), _raw_registry, _tables)


func table_hash_value() -> String:
	return _core.table_hash()

static func create_v4(seed_value: Variant, clock_config: Dictionary, raw_registry: Dictionary, nation_id: String, w3_tables_v4: Dictionary, initial_args: Dictionary = {}) -> Dictionary:
	if typeof(clock_config) != TYPE_DICTIONARY or typeof(raw_registry) != TYPE_DICTIONARY or typeof(w3_tables_v4) != TYPE_DICTIONARY:
		return _fail("clock_config/raw_registry/w3_tables_v4 必须为字典")
	if typeof(nation_id) != TYPE_STRING or not EconomyLoader.NATION_IDS.has(nation_id): return _fail("未知国家：%s" % str(nation_id))
	if typeof(initial_args) != TYPE_DICTIONARY: return _fail("initial_args 必须为字典")
	for k in initial_args.keys():
		if not ["inject_settlement_failure"].has(str(k)): return _fail("initial_args 含未知键：%s" % str(k))
	if not ValueUtils.is_integral(clock_config.get("start_year", null)) or int(clock_config["start_year"]) != -770: return _fail("UNSUPPORTED_START_CLOCK：W3-04 v4 只支持 start_year=-770")
	if clock_config.has("start_month") and (not ValueUtils.is_integral(clock_config["start_month"]) or int(clock_config["start_month"]) != 1): return _fail("UNSUPPORTED_START_CLOCK：W3-04 v4 只支持 start_month=1")
	var rules_res: Dictionary = RulesCore.create(seed_value, clock_config, raw_registry, nation_id)
	if not bool(rules_res.get("ok", false)): return _fail(str(rules_res.get("error", "W1 RulesCore 创建失败")))
	var rules: RefCounted = rules_res["rules"]
	var clock: Dictionary = rules.clock_snapshot()
	if int(clock["year"]) != -770 or int(clock["month"]) != 1 or int(clock["day"]) != 1: return _fail("UNSUPPORTED_START_CLOCK：W3-04 v4 只支持标准开局 -770-01-01")
	var econ_res: Dictionary = EconomyCore.create_v4(w3_tables_v4, nation_id, int(clock["year"]), int(clock["month"]))
	if not bool(econ_res.get("ok", false)): return _fail("W3 v4 数据表/经济内核初始化失败：%s" % str(econ_res.get("error", "")))
	var core: RefCounted = econ_res["core"]
	var session: RefCounted = load("res://godot/scripts/economy/economy_session.gd").new()
	var setup_res: Dictionary = session._setup(rules, core, raw_registry, core._tables, initial_args)
	if not bool(setup_res.get("ok", false)): return _fail(str(setup_res.get("error", "W3 会话装配失败")))
	return {"ok": true, "error": "", "session": session}

static func _from_snapshot_v4_checked(snap: Dictionary, raw_registry: Dictionary, w3_tables: Dictionary) -> Dictionary:
	if typeof(raw_registry) != TYPE_DICTIONARY: return _fail("raw_registry/w3_tables 必须为字典")
	if typeof(snap["rules"]) != TYPE_DICTIONARY or typeof(snap["economy"]) != TYPE_DICTIONARY: return _fail("W3Snapshot rules/economy 必须为字典")
	var rules_res: Dictionary = RulesCore.from_snapshot((snap["rules"] as Dictionary).duplicate(true), raw_registry)
	if not bool(rules_res.get("ok", false)): return _fail("W1 rules 快照无效：%s" % str(rules_res.get("error", "")))
	var rules: RefCounted = rules_res["rules"]
	var clock: Dictionary = rules.clock_snapshot()
	var econ_res: Dictionary = EconomyCore.from_snapshot_v4((snap["economy"] as Dictionary).duplicate(true), w3_tables, int(clock["year"]), int(clock["month"]), int(clock["day"]))
	if not bool(econ_res.get("ok", false)): return _fail("W3 economy v4 快照无效：%s" % str(econ_res.get("error", "")))
	var core: RefCounted = econ_res["core"]
	var rng_origin_error: String = _verify_weather_rng_origin(core, snap["rules"])
	if rng_origin_error != "": return _fail(rng_origin_error)
	if str(rules.nation_id()) != core.active_nation_id(): return _fail("W1 rules.nation_id 与 W3 economy.active_nation_id 不一致")
	var session: RefCounted = load("res://godot/scripts/economy/economy_session.gd").new()
	var setup_res: Dictionary = session._setup(rules, core, raw_registry, core._tables, {})
	if not bool(setup_res.get("ok", false)): return _fail(str(setup_res.get("error", "W3 会话装配失败")))
	return {"ok": true, "error": "", "session": session}
