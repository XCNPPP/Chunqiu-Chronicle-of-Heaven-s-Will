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
const EconomyV6 = preload("res://godot/scripts/economy/economy_v6.gd")
const WaterworksV7 = preload("res://godot/scripts/economy/waterworks_v7.gd")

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
var _v6: RefCounted = null
var _v6_tables: Dictionary = {}
var _v6_tables_hash: String = ""
var _water: RefCounted = null
var _bridge: RefCounted = null
var _v7_tables: Dictionary = {}
var _v7_hash_v6: String = ""
var _v7_hash_full: String = ""
var _water_internal_write: bool = false
var _reserved_labor_internal_write: bool = false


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
	if _v6 != null:
		if bool(ctx.get("is_month_end", false)):
			var ck_v6: Dictionary = _rules.clock_snapshot()
			var vres: Dictionary = _v6.settle_month_block(int(ck_v6["year"]), int(ck_v6["month"]), int(ck_v6["day"]))
			if not bool(vres.get("ok", false)):
				return {"ok": false, "error": str(vres.get("message", vres.get("error", "v6 月结失败")))}
			if bool(ctx.get("is_year_end", false)) and _inject_settlement_failure_once:
				_inject_settlement_failure_once = false
				return {"ok": false, "error": "测试注入：settlement 在岁末人口结算后失败"}
		return {"ok": true, "error": ""}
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
	if typeof(txn) != TYPE_DICTIONARY:
		return {"ok": false, "code": "INVALID_TRANSACTION", "message": "事务必须为字典", "facts": []}
	var clock: Dictionary = _rules.clock_snapshot()
	var year: int = int(clock["year"])
	var month: int = int(clock["month"])
	var day: int = int(clock["day"])
	if _v6 != null:
		var vk: String = str(txn.get("kind", ""))
		if vk == "set_livestock":
			return _v6.set_livestock(txn)
		# v6 运行态公开旧事务入口采用显式白名单：冻结旧域允许的公开操作及 v6 自身调头/
		# 牛粮等由规范规则内部触发的旧写入口，不得从外部 economy_request 绕过。
		# 特别地，GranaryV4 的真实公开旧事务 kind 是 "stocktake"（产物才是
		# stocktake_shortage/stocktake_surplus），不能只按旧事实 kind 做黑名单。
		if _water != null and vk == "withdraw" and str(txn.get("account", "")) == "general" and str(txn.get("reason", "")) == "engineering" and not _water_internal_write:
			var eng_forbid_msg: String = "v7 公开入口禁止直接 withdraw general/engineering；工程粮仅可由 W3-07 岁修/新建受控上下文调用"
			return {"ok": false, "code": "WATERWORKS_ENGINEERING_WITHDRAW_FORBIDDEN", "message": eng_forbid_msg, "error": "WATERWORKS_ENGINEERING_WITHDRAW_FORBIDDEN：" + eng_forbid_msg, "facts": []}
		# 内部保留 demander 仅允许 v6/v7 规则层受控上下文生成；公开入口不得伪造
		# W3-06 岁牧或 W3-07 岁修/新建工日需求（写前拒绝，零副作用）。
		if vk == "labor_allocate" and not _reserved_labor_internal_write:
			var demands_guard: Variant = txn.get("demands", null)
			if typeof(demands_guard) == TYPE_ARRAY:
				for dg in demands_guard:
					if typeof(dg) == TYPE_DICTIONARY and _is_reserved_demander(dg.get("demander", "")):
						var reserved_code: String = "V7_RESERVED_DEMANDER_FORBIDDEN" if _water != null else "V6_RESERVED_DEMANDER_FORBIDDEN"
						var reserved_msg: String = "公开入口禁止传入内部保留 demander/use：%s/%s；仅内部受控上下文可生成" % [str(dg.get("demander", "")), str(dg.get("use", ""))]
						return {"ok": false, "code": reserved_code, "message": reserved_msg, "error": reserved_code + "：" + reserved_msg, "facts": []}
		var v7_internal_eng_withdraw: bool = _water != null and _water_internal_write and vk == "withdraw" and str(txn.get("account", "")) == "general" and str(txn.get("reason", "")) == "engineering"
		if not v7_internal_eng_withdraw and not ["labor_allocate", "sow", "harvest", "set_fallow", "transfer_people", "hidden_attachment"].has(vk):
			var forbid_msg: String = "v6 运行态禁止外部/手工旧交易：%s" % vk
			return {"ok": false, "code": "V6_EXTERNAL_OLD_TXN_FORBIDDEN", "message": forbid_msg, "error": "V6_EXTERNAL_OLD_TXN_FORBIDDEN：" + forbid_msg, "facts": []}
	var before: Dictionary = _core.checkpoint()
	var v6_before: Dictionary = _v6.checkpoint() if _v6 != null else {}
	var rules_before: Dictionary = _rules.snapshot() if _core.schema_version() == 4 else {}
	var sync_res: Dictionary = _core.ensure_labor_month(year, month)
	if not bool(sync_res.get("ok", false)):
		_core.restore_checkpoint(before)
		if _v6 != null: _v6.restore_checkpoint(v6_before)
		if not rules_before.is_empty(): _rules.restore_checkpoint(rules_before)
		return {"ok": false, "code": str(sync_res.get("code", "STALE_LABOR_MONTH")), "message": str(sync_res.get("message", "当月工日账同步失败")), "facts": []}
	var effective: Dictionary = txn
	if _core.schema_version() == 4 and str(txn.get("kind", "")) == "settle_month" and day == 30 and typeof(txn.get("region_id", null)) == TYPE_STRING and typeof(txn.get("month_key", null)) == TYPE_STRING:
		var rc0: Dictionary = _core._check_region(txn["region_id"])
		if bool(rc0.get("ok", false)):
			var gg0: Dictionary = _core.GranaryV4._g(_core, str(txn["region_id"]))
			if not (gg0["settled_months"] as Dictionary).has(str(txn["month_key"])):
				if str(txn["month_key"]) == "%d-%02d" % [year, month]:
					for rid0 in _core._ordered_region_ids():
						if str(rid0) == str(txn["region_id"]):
							break
						var gp0: Dictionary = _core.GranaryV4._g(_core, str(rid0))
						if not (gp0["settled_months"] as Dictionary).has(str(txn["month_key"])):
							_core.restore_checkpoint(before)
							if _v6 != null: _v6.restore_checkpoint(v6_before)
							if not rules_before.is_empty(): _rules.restore_checkpoint(rules_before)
							return {"ok": false, "code": "SETTLEMENT_ORDER_VIOLATION", "message": "月结必须按 region_id 升序：%s 尚未结算 %s，不能先结算 %s" % [str(rid0), str(txn["month_key"]), str(txn["region_id"])], "facts": []}
				var mdraw: Dictionary = _rules.rng_int("misc", 0, 9999)
				if not bool(mdraw.get("ok", false)):
					_core.restore_checkpoint(before)
					if _v6 != null: _v6.restore_checkpoint(v6_before)
					_rules.restore_checkpoint(rules_before)
					return {"ok": false, "code": "MISC_RNG_FAILED", "message": str(mdraw.get("error", "misc 抽取失败")), "facts": []}
				effective = txn.duplicate(true)
				effective["misc_roll"] = int(mdraw["value"])
	var res: Dictionary = _core.apply_transaction(effective, year, month, day)
	if not bool(res.get("ok", false)):
		_core.restore_checkpoint(before)
		if _v6 != null: _v6.restore_checkpoint(v6_before)
		if not rules_before.is_empty(): _rules.restore_checkpoint(rules_before)
		return {"ok": false, "code": str(res.get("code", "INVALID_TRANSACTION")), "message": str(res.get("message", "")), "facts": []}
	if _v6 != null and str(txn.get("kind", "")) == "harvest":
		for hf in res.get("facts", []):
			if str(hf.get("kind", "")) == "harvest_yield" and str(hf.get("output_kind", "")) == "grain":
				var hr: Dictionary = _v6.on_harvest_grain(hf)
				if not bool(hr.get("ok", false)):
					_core.restore_checkpoint(before)
					_v6.restore_checkpoint(v6_before)
					if not rules_before.is_empty(): _rules.restore_checkpoint(rules_before)
					return {"ok": false, "code": str(hr.get("code", "V6_BONUS_HOOK_FAILED")), "message": str(hr.get("message", hr.get("error", "牛粮加成钩子失败"))), "facts": []}
				res["v6_cattle_bonus_harvest"] = hr.get("fact", {})
	return res

## W3-07 受控内部工程粮支取：仅允许 waterworks_v7 的岁修/新建在预算自限后调用，不对外公开。
func _waterworks_internal_withdraw(txn: Dictionary) -> Dictionary:
	if _water == null:
		return {"ok": false, "code": "WATERWORKS_ENGINEERING_WITHDRAW_FORBIDDEN", "message": "仅 v7 会话的 W3-07 受控上下文可支取工程粮", "error": "WATERWORKS_ENGINEERING_WITHDRAW_FORBIDDEN：仅 v7 会话的 W3-07 受控上下文可支取工程粮", "facts": []}
	var prev: bool = _water_internal_write
	_water_internal_write = true
	var out: Dictionary = economy_request(txn)
	_water_internal_write = prev
	return out

## W3-07 受控内部工日申请：仅允许 waterworks_v7 的岁修/新建调用，不对外公开。
func _waterworks_internal_labor_allocate(txn: Dictionary) -> Dictionary:
	if _water == null:
		var msg: String = "仅 v7 会话的 W3-07 受控上下文可提交保留 demander 工日请求"
		return {"ok": false, "code": "V7_RESERVED_DEMANDER_FORBIDDEN", "message": msg, "error": "V7_RESERVED_DEMANDER_FORBIDDEN：" + msg, "facts": []}
	var prev: bool = _reserved_labor_internal_write
	_reserved_labor_internal_write = true
	var out: Dictionary = economy_request(txn)
	_reserved_labor_internal_write = prev
	return out


static func _is_reserved_demander(demander: Variant) -> bool:
	var d: String = str(demander)
	return d == "w3_06_livestock" or d == "w3_07_waterworks"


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
	var v6_before: Dictionary = _v6.checkpoint() if _v6 != null else {}
	var water_before: Dictionary = _water.checkpoint() if _water != null else {}
	var rules_before: Dictionary = _rules.snapshot() if _water != null else {}
	var res: Dictionary = _tick.run_day()
	if not bool(res.get("ok", false)):
		var restore_res: Dictionary = _core.restore_checkpoint(before)
		if _v6 != null: _v6.restore_checkpoint(v6_before)
		if _water != null:
			_water.restore_checkpoint(water_before)
			_rules.restore_checkpoint(rules_before)
		var out: Dictionary = res.duplicate(true)
		out["w3_rolled_back"] = bool(restore_res.get("ok", false))
		out["w3_rollback_error"] = str(restore_res.get("error", ""))
		return out
	if _water != null:
		var nck: Dictionary = _rules.clock_snapshot()
		if int(nck["month"]) == int(_v7_tables["waterworks_params"]["maintenance_window_month"]) and int(nck["day"]) == 1:
			var sr: Dictionary = _water.stage_annual_service_all(int(nck["year"]))
			if not bool(sr.get("ok", false)):
				_core.restore_checkpoint(before)
				_v6.restore_checkpoint(v6_before)
				_water.restore_checkpoint(water_before)
				_rules.restore_checkpoint(rules_before)
				return {"ok": false, "code": str(sr.get("code", "WATERWORKS_SERVICE_FAILED")), "error": str(sr.get("error", "岁修阶段失败")), "w3_rolled_back": true}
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
	if _bridge != null:
		return {
			"w3_schema_version": 8,
			"rules": _rules.snapshot(),
			"economy": _core.snapshot(),
			"w3_extra": {
				"v6": _v6.snapshot_extra(),
				"waterworks_v1": _water.snapshot_extra(),
				"bridge_v1": _bridge.snapshot_bridge_v1(),
			},
		}
	if _water != null:
		return {
			"w3_schema_version": 7,
			"rules": _rules.snapshot(),
			"economy": _core.snapshot(),
			"w3_extra": {"v6": _v6.snapshot_extra(), "waterworks_v1": _water.snapshot_extra()},
		}
	if _v6 != null:
		return {
			"w3_schema_version": 6,
			"rules": _rules.snapshot(),
			"economy": _core.snapshot(),
			"w3_extra": {"v6": _v6.snapshot_extra()},
		}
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


## W3-08 只读报表视图 DTO：独立于旧 report_view() 的原始 {rules,economy} 结构。
## 返回深副本，不暴露任何可写会话句柄；tables_hash 按当前版本完整表集给出。
func economy_report_view() -> Dictionary:
	var viewed_tables: Dictionary = _tables
	var viewed_hash: String = _core.table_hash()
	if _water != null:
		viewed_tables = _v7_tables
		viewed_hash = _v7_hash_full
	elif _v6 != null:
		viewed_tables = _v6_tables
		viewed_hash = _v6_tables_hash
	return {
		"tables": viewed_tables.duplicate(true),
		"tables_hash": viewed_hash,
		"report_view": snapshot(),
	}


func clone() -> Dictionary:
	if _bridge != null:
		return _v7_err("SNAPSHOT_VERSION_MISMATCH", "W3 v8 会话的快照恢复/clone 仅由 EconomyW4Session.from_snapshot_w4 提供")
	if _water != null:
		return from_snapshot_waterworks(snapshot(), _raw_registry, _v7_tables)
	if _v6 != null:
		return from_snapshot_v6(snapshot(), _raw_registry, _v6_tables)
	return from_snapshot(snapshot(), _raw_registry, _tables)


func table_hash_value() -> String:
	return _core.table_hash()


func v6_tables_hash() -> String:
	return _v6_tables_hash


func waterworks_request(txn: Variant) -> Dictionary:
	if _water == null:
		return {"ok": false, "code": "WATERWORKS_NOT_ACTIVE", "error": "WATERWORKS_NOT_ACTIVE：当前会话不是 v7", "message": "当前会话不是 v7", "facts": []}
	var cp_core: Dictionary = _core.checkpoint()
	var cp_v6: Dictionary = _v6.checkpoint()
	var cp_rules: Dictionary = _rules.snapshot()
	var cp_w: Dictionary = _water.checkpoint()
	var res: Dictionary = _water.request(txn)
	if not bool(res.get("ok", false)):
		_core.restore_checkpoint(cp_core)
		_v6.restore_checkpoint(cp_v6)
		_rules.restore_checkpoint(cp_rules)
		_water.restore_checkpoint(cp_w)
	return res


func water_benefit_for_plot(plot_id: Variant, year: Variant, month: Variant) -> Dictionary:
	if _water == null:
		return {"ok": false, "code": "WATERWORKS_NOT_ACTIVE", "error": "WATERWORKS_NOT_ACTIVE：当前会话不是 v7", "message": "当前会话不是 v7"}
	return _water.water_benefit_for_plot(plot_id, year, month)


func set_livestock(region_id: String, animal: String, count: int) -> Dictionary:
	return economy_request({"kind": "set_livestock", "region_id": region_id, "animal": animal, "count": count})


func get_city_livestock_view(region_id: Variant) -> Dictionary:
	if _v6 == null: return {"ok": false, "code": "V6_NOT_ACTIVE", "message": "当前会话不是 v6", "error": "当前会话不是 v6"}
	if typeof(region_id) != TYPE_STRING: return {"ok": false, "code": "UNKNOWN_REGION", "message": "未知地区", "error": "未知地区"}
	return _v6.get_city_livestock_view(str(region_id))


func get_city_resources(region_id: Variant) -> Dictionary:
	if _v6 == null: return {"ok": false, "code": "V6_NOT_ACTIVE", "message": "当前会话不是 v6", "error": "当前会话不是 v6"}
	if typeof(region_id) != TYPE_STRING: return {"ok": false, "code": "UNKNOWN_REGION", "message": "未知地区", "error": "未知地区"}
	return _v6.get_city_resources(str(region_id))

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


# ============================================================ W3-05/06 v6 独立入口
static func _create_v6_base(seed_value: Variant, clock_config: Dictionary, raw_registry: Dictionary, nation_id: String, tables_v6: Dictionary, hash_v6: String, initial_args: Dictionary) -> Dictionary:
	var rules_res: Dictionary = RulesCore.create(seed_value, clock_config, raw_registry, nation_id)
	if not bool(rules_res.get("ok", false)):
		return _fail(str(rules_res.get("error", "W1 RulesCore 创建失败")))
	var rules: RefCounted = rules_res["rules"]
	var clock: Dictionary = rules.clock_snapshot()
	if int(clock["year"]) != -770 or int(clock["month"]) != 1 or int(clock["day"]) != 1:
		return _fail("UNSUPPORTED_START_CLOCK：W3-05/06 v6 只支持标准开局 -770-01-01")
	var v4tables: Dictionary = {}
	for key in EconomyLoader.V4_TABLE_KEYS:
		v4tables[key] = tables_v6[key]
	var econ_res: Dictionary = EconomyCore.create_v4(v4tables, nation_id, int(clock["year"]), int(clock["month"]))
	if not bool(econ_res.get("ok", false)):
		return _fail("W3 v6 数据表/经济内核初始化失败：%s" % str(econ_res.get("error", "")))
	var core: RefCounted = econ_res["core"]
	var session: RefCounted = load("res://godot/scripts/economy/economy_session.gd").new()
	var setup_res: Dictionary = session._setup(rules, core, raw_registry, core._tables, initial_args)
	if not bool(setup_res.get("ok", false)):
		return _fail(str(setup_res.get("error", "W3 会话装配失败")))
	session._v6_tables = tables_v6
	session._v6_tables_hash = hash_v6
	var v6: RefCounted = EconomyV6.new()
	var gen_res: Dictionary = v6.init_genesis(core, rules, tables_v6, hash_v6)
	if not bool(gen_res.get("ok", false)):
		return {"ok": false, "error": str(gen_res.get("message", gen_res.get("error", "v6 genesis 初始化失败")))}
	session._v6 = v6
	return {"ok": true, "error": "", "session": session}


static func create_v6(seed_value: Variant, clock_config: Dictionary, raw_registry: Dictionary, nation_id: String, w3_tables_v6: Dictionary, initial_args: Dictionary = {}) -> Dictionary:
	if typeof(clock_config) != TYPE_DICTIONARY or typeof(raw_registry) != TYPE_DICTIONARY or typeof(w3_tables_v6) != TYPE_DICTIONARY:
		return _fail("clock_config/raw_registry/w3_tables_v6 必须为字典")
	if typeof(nation_id) != TYPE_STRING or not EconomyLoader.NATION_IDS.has(nation_id):
		return _fail("未知国家：%s" % str(nation_id))
	if typeof(initial_args) != TYPE_DICTIONARY:
		return _fail("initial_args 必须为字典")
	for k in initial_args.keys():
		if not ["inject_settlement_failure"].has(str(k)):
			return _fail("initial_args 含未知键：%s" % str(k))
	if not ValueUtils.is_integral(clock_config.get("start_year", null)) or int(clock_config["start_year"]) != -770:
		return _fail("UNSUPPORTED_START_CLOCK：W3-05/06 v6 只支持 start_year=-770")
	if clock_config.has("start_month") and (not ValueUtils.is_integral(clock_config["start_month"]) or int(clock_config["start_month"]) != 1):
		return _fail("UNSUPPORTED_START_CLOCK：W3-05/06 v6 只支持 start_month=1")
	var tr: Dictionary = EconomyLoader.validate_tables_v6(w3_tables_v6)
	if not bool(tr.get("ok", false)):
		return _fail("W3 v6 数据表校验失败：%s" % str(tr.get("error", "")))
	return _create_v6_base(seed_value, clock_config, raw_registry, nation_id, tr["tables"], str(tr["table_hash"]), initial_args)


static func _v6_err(code: String, message: String) -> Dictionary:
	return {"ok": false, "code": code, "message": message, "error": code + "：" + message}


static func _v6_is_int_value(v: Variant) -> bool:
	return typeof(v) == TYPE_INT or (typeof(v) == TYPE_FLOAT and float(v) == floor(float(v)))


static func _v6_fact_abs(f: Dictionary) -> int:
	if typeof(f.get("date", null)) == TYPE_DICTIONARY:
		var dt: Dictionary = f["date"]
		if _v6_is_int_value(dt.get("year", null)) and _v6_is_int_value(dt.get("month", null)) and _v6_is_int_value(dt.get("day", null)):
			return Agronomy.abs_day(int(dt["year"]), int(dt["month"]), int(dt["day"]))
	if _v6_is_int_value(f.get("year", null)) and _v6_is_int_value(f.get("month", null)) and _v6_is_int_value(f.get("day", null)):
		return Agronomy.abs_day(int(f["year"]), int(f["month"]), int(f["day"]))
	return -999999999


static func _v6_is_external_old_kind(kind: String) -> bool:
	return ["labor_allocation", "management_operation", "management_shortfall", "transfer", "hidden", "return", "sow", "harvest_yield", "fallow_start"].has(kind)


static func _v6_is_auto_labor_fact(f: Dictionary) -> bool:
	return str(f.get("kind", "")) == "labor_allocation" and str(f.get("use", "")) == "pasture_herding" and str(f.get("demander", "")) == "w3_06_livestock" and int(f.get("priority", -1)) == 3 and str(f.get("plot_id", "")) == "" and str(f.get("asset_id", "")) == "" and not f.has("operation")


static func _v6_is_external_old_fact(f: Dictionary) -> bool:
	var kind: String = str(f.get("kind", ""))
	if kind == "labor_allocation" and _v6_is_auto_labor_fact(f):
		return false
	if kind == "management_shortfall" and bool(f.get("missed_window", false)):
		return false
	return _v6_is_external_old_kind(kind)


static func _v6_audit_candidate(rs: RefCounted, old_led: Array, v6_led: Array) -> Dictionary:
	for i in range(old_led.size()):
		if typeof(old_led[i]) != TYPE_DICTIONARY:
			return _v6_err("V6_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT", "旧账[%d] 不是字典" % i)
		var f0: Dictionary = old_led[i]
		if not _v6_is_int_value(f0.get("fact_id", null)) or int(f0["fact_id"]) != i + 1:
			return _v6_err("V6_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT", "旧账 fact_id 非从1连续：位置 %d 得 %s" % [i + 1, str(f0.get("fact_id", null))])
		if typeof(f0.get("kind", null)) != TYPE_STRING or str(f0.get("kind", "")) == "":
			return _v6_err("V6_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT", "旧账[%d] kind 非法" % (i + 1))
	for i in range(v6_led.size()):
		if typeof(v6_led[i]) != TYPE_DICTIONARY:
			return _v6_err("V6_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT", "v6 账[%d] 不是字典" % i)
		var e0: Dictionary = v6_led[i]
		if not _v6_is_int_value(e0.get("fact_id", null)) or int(e0["fact_id"]) != i + 1:
			return _v6_err("V6_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT", "v6 账 fact_id 非从1连续：位置 %d 得 %s" % [i + 1, str(e0.get("fact_id", null))])
		if typeof(e0.get("kind", null)) != TYPE_STRING or str(e0.get("kind", "")) == "":
			return _v6_err("V6_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT", "v6 账[%d] kind 非法" % (i + 1))
	var seen_old: Dictionary = {}
	var stores: Dictionary = {}
	for fv in old_led:
		var f: Dictionary = fv
		var kind: String = str(f.get("kind", ""))
		if kind == "store":
			if str(f.get("reason", "")) != "external_store" or str(f.get("account", "")) != "general":
				return _v6_err("V6_REPLAY_STORE_REASON_FORBIDDEN", "旧账 fact_id=%d store 仅允许 general/external_store，实得 account=%s reason=%s" % [int(f["fact_id"]), str(f.get("account", "")), str(f.get("reason", ""))])
			stores[int(f["fact_id"])] = f
		elif kind == "stocktake_surplus":
			return _v6_err("V6_REPLAY_STOCKTAKE_SURPLUS_FORBIDDEN", "旧账 fact_id=%d 不得含 stocktake_surplus 盘盈" % int(f["fact_id"]))
		elif kind == "stocktake_shortage":
			return _v6_err("V6_REPLAY_STOCKTAKE_FORBIDDEN", "旧账 fact_id=%d 不得含 stocktake_shortage 盘亏" % int(f["fact_id"]))
		elif kind == "earmark":
			return _v6_err("V6_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT", "旧账 fact_id=%d 含 v6 不生成的 earmark 事实" % int(f["fact_id"]))
		elif kind == "harvest_yield":
			var cr: Dictionary = rs._core._crop_or_error(str(f.get("crop_id", "")))
			if cr.is_empty():
				return _v6_err("GRANARY_REPLAY_UNPOSTED_GRAIN_HARVEST", "旧账 fact_id=%d harvest_yield 作物未知，拒绝按旧域放行" % int(f["fact_id"]))
			if str(cr["output_kind"]) == "grain" and str(f.get("inventory_posting_status", "")) != "POSTED_W3_04_GRANARY":
				return _v6_err("GRANARY_REPLAY_UNPOSTED_GRAIN_HARVEST", "旧账 fact_id=%d v4 籽粒收获未过账（PENDING/旧域形态）" % int(f["fact_id"]))
		var dk: String = ""
		if kind == "spoilage_loss":
			dk = "spoilage_loss|%s|%s" % [str(f.get("region_id", "")), str(f.get("month_key", ""))]
		elif kind == "relief_refill" or kind == "relief_refill_shortfall":
			dk = "%s|%s|%s" % [kind, str(f.get("region_id", "")), str(f.get("year", ""))]
		elif kind == "weather_month":
			dk = "weather_month|%s|%s|%s" % [str(f.get("region_id", "")), str(f.get("year", "")), str(f.get("month", ""))]
		if dk != "":
			if seen_old.has(dk):
				return _v6_err("V6_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT", "旧账出现重复自动事实：%s" % dk)
			seen_old[dk] = true
	var seen_v6: Dictionary = {}
	for fv in v6_led:
		var e: Dictionary = fv
		var k6: String = str(e.get("kind", ""))
		var dk6: String = ""
		if k6 == "opening_food":
			dk6 = "opening_food|%s" % str(e.get("region_id", ""))
		elif k6 == "livestock_month":
			dk6 = "livestock_month|%s|%s|%s|%s" % [str(e.get("region_id", "")), str(e.get("year", "")), str(e.get("month", "")), str(e.get("day", ""))]
		elif k6 == "diet_month":
			dk6 = "diet_month|%s|%s|%s|%s" % [str(e.get("region_id", "")), str(e.get("year", "")), str(e.get("month", "")), str(e.get("day", ""))]
		elif k6 == "cattle_bonus_harvest":
			dk6 = "cattle_bonus_harvest|%s" % str(e.get("harvest_fact_id", ""))
		if dk6 != "":
			if seen_v6.has(dk6):
				return _v6_err("V6_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT", "v6 账出现重复自动事实：%s" % dk6)
			seen_v6[dk6] = true
	var ref_ids: Array = []
	var ref_seen: Dictionary = {}
	var opening_crop: String = str((rs._v6._diet() as Dictionary).get("opening_food_crop", "millet"))
	for fv in v6_led:
		var e2: Dictionary = fv
		var kk: String = str(e2.get("kind", ""))
		if kk == "opening_food":
			if not _v6_is_int_value(e2.get("topup_he", null)) or not _v6_is_int_value(e2.get("store_fact_id", null)):
				return _v6_err("V6_REPLAY_STORE_BINDING_MISMATCH", "opening_food 字段类型非法")
			var topup: int = int(e2["topup_he"])
			var sf: int = int(e2["store_fact_id"])
			if topup > 0:
				if sf <= 0:
					return _v6_err("V6_REPLAY_STORE_BINDING_MISMATCH", "opening_food topup>0 必须绑定 store_fact_id")
				if ref_seen.has(sf):
					return _v6_err("V6_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT", "store fact_id=%d 被多个开局/牛粮事实重复引用" % sf)
				ref_seen[sf] = true
				ref_ids.append(sf)
				if not stores.has(sf):
					return _v6_err("V6_REPLAY_STORE_BINDING_MISMATCH", "opening_food 引用的 store fact_id=%d 不存在" % sf)
				var s0: Dictionary = stores[sf]
				if str(s0.get("reason", "")) != "external_store" or str(s0.get("account", "")) != "general" or str(s0.get("region_id", "")) != str(e2.get("region_id", "")) or str(s0.get("crop_id", "")) != str(e2.get("crop_id", "")) or int(s0.get("qty_he", -1)) != topup or int(s0.get("source_fact_id", -1)) != 0:
					return _v6_err("V6_REPLAY_STORE_BINDING_MISMATCH", "opening_food 与 store fact_id=%d 绑定字段不一致" % sf)
				if str(e2.get("crop_id", "")) != opening_crop:
					return _v6_err("V6_REPLAY_STORE_BINDING_MISMATCH", "opening_food crop_id 必须为开局粮 %s" % opening_crop)
			elif topup == 0:
				if sf != 0:
					return _v6_err("V6_REPLAY_STORE_BINDING_MISMATCH", "opening_food topup=0 必须 store_fact_id=0")
			else:
				return _v6_err("V6_REPLAY_STORE_BINDING_MISMATCH", "opening_food topup_he 不得为负")
		elif kk == "cattle_bonus_harvest":
			if not _v6_is_int_value(e2.get("stored_he", null)) or not _v6_is_int_value(e2.get("store_fact_id", null)) or not _v6_is_int_value(e2.get("harvest_fact_id", null)):
				return _v6_err("V6_REPLAY_STORE_BINDING_MISMATCH", "cattle_bonus_harvest 字段类型非法")
			var stored: int = int(e2["stored_he"])
			var sf1: int = int(e2["store_fact_id"])
			var hid: int = int(e2["harvest_fact_id"])
			if stored > 0:
				if sf1 <= 0:
					return _v6_err("V6_REPLAY_STORE_BINDING_MISMATCH", "cattle_bonus_harvest stored>0 必须绑定 store_fact_id")
				if ref_seen.has(sf1):
					return _v6_err("V6_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT", "store fact_id=%d 被多个开局/牛粮事实重复引用" % sf1)
				ref_seen[sf1] = true
				ref_ids.append(sf1)
				if not stores.has(sf1):
					return _v6_err("V6_REPLAY_STORE_BINDING_MISMATCH", "cattle_bonus_harvest 引用的 store fact_id=%d 不存在" % sf1)
				var s1: Dictionary = stores[sf1]
				if str(s1.get("reason", "")) != "external_store" or str(s1.get("account", "")) != "general" or str(s1.get("region_id", "")) != str(e2.get("region_id", "")) or str(s1.get("crop_id", "")) != str(e2.get("crop_id", "")) or int(s1.get("qty_he", -1)) != stored or int(s1.get("source_fact_id", -1)) != hid:
					return _v6_err("V6_REPLAY_STORE_BINDING_MISMATCH", "cattle_bonus_harvest 与 store fact_id=%d 绑定字段不一致" % sf1)
			elif stored == 0:
				if sf1 != 0:
					return _v6_err("V6_REPLAY_STORE_BINDING_MISMATCH", "cattle_bonus_harvest stored=0 必须 store_fact_id=0")
			else:
				return _v6_err("V6_REPLAY_STORE_BINDING_MISMATCH", "cattle_bonus_harvest stored_he 不得为负")
	if ref_ids.size() != stores.size():
		return _v6_err("V6_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT", "旧 store 全账闭合失败：store=%d 引用=%d（存在未配对/丢失引用）" % [stores.size(), ref_ids.size()])
	return {"ok": true, "code": "OK", "message": ""}


static func _v6_compare_old_fact(exp: Dictionary, got: Dictionary, phase_block: bool) -> Dictionary:
	var ek: String = str(exp.get("kind", ""))
	var gk: String = str(got.get("kind", ""))
	if ek != gk:
		var auto_e: bool = ["labor_allocation", "management_shortfall", "weather_month", "spoilage_loss", "fallow_recovery", "relief_refill", "relief_refill_shortfall", "withdrawal", "birth", "death", "age_move", "disaster", "overflow_loss"].has(ek)
		var ext_g: bool = _v6_is_external_old_fact(got)
		if phase_block or (auto_e and ext_g) or (ek == "management_shortfall" and gk == "management_operation"):
			return _v6_err("V6_REPLAY_PHASE_VIOLATION", "旧账 fact_id=%d 阶段不符：期望 %s，实得 %s" % [int(got.get("fact_id", 0)), ek, gk])
		return _v6_err("V6_REPLAY_FACT_MISMATCH", "旧账 fact_id=%d 规范重演不一致：期望 %s，实得 %s" % [int(got.get("fact_id", 0)), ek, gk])
	if EconomyLoader.canonical_text(exp) != EconomyLoader.canonical_text(got):
		if ek == "labor_allocation" and _v6_is_auto_labor_fact(exp) and not _v6_is_auto_labor_fact(got):
			return _v6_err("V6_REPLAY_PHASE_VIOLATION", "旧账 fact_id=%d 月结自动劳动被外部/篡改 labor_allocation 顶替" % int(got.get("fact_id", 0)))
		if ek == "management_shortfall" and bool(exp.get("missed_window", false)) and not bool(got.get("missed_window", false)):
			return _v6_err("V6_REPLAY_PHASE_VIOLATION", "旧账 fact_id=%d 农时到期事实被外部田管短缺顶替" % int(got.get("fact_id", 0)))
		return _v6_err("V6_REPLAY_FACT_MISMATCH", "旧账 fact_id=%d 规范重演与本条不一致（期望 %s）" % [int(exp.get("fact_id", 0)), ek])
	return {"ok": true, "code": "OK", "message": ""}


static func _v6_compare_v6_fact(exp: Dictionary, got: Dictionary, phase_block: bool) -> Dictionary:
	var ek: String = str(exp.get("kind", ""))
	var gk: String = str(got.get("kind", ""))
	var monthly: Array = ["livestock_month", "diet_month"]
	if ek != gk:
		if phase_block or ek == "opening_food" or gk == "opening_food" or (monthly.has(ek) and (monthly.has(gk) or gk == "livestock_adjust")):
			return _v6_err("V6_REPLAY_PHASE_VIOLATION", "v6 账 fact_id=%d 阶段/月份块顺序不符：期望 %s，实得 %s" % [int(got.get("fact_id", 0)), ek, gk])
		return _v6_err("V6_REPLAY_FACT_MISMATCH", "v6 账 fact_id=%d 规范重演不一致：期望 %s，实得 %s" % [int(got.get("fact_id", 0)), ek, gk])
	if monthly.has(ek) and str(exp.get("region_id", "")) != str(got.get("region_id", "")):
		return _v6_err("V6_REPLAY_PHASE_VIOLATION", "v6 账 fact_id=%d 月结城市顺序不符：期望 %s，实得 %s" % [int(got.get("fact_id", 0)), str(exp.get("region_id", "")), str(got.get("region_id", ""))])
	if exp.has("after_old_fact_id") or got.has("after_old_fact_id"):
		var ea: Variant = exp.get("after_old_fact_id", null)
		var ga: Variant = got.get("after_old_fact_id", null)
		if not _v6_is_int_value(ea) or not _v6_is_int_value(ga) or int(ea) != int(ga):
			return _v6_err("V6_REPLAY_ANCHOR_MISMATCH", "v6 账 fact_id=%d after_old_fact_id 不符：期望 %s，实得 %s" % [int(got.get("fact_id", 0)), str(ea), str(ga)])
	if EconomyLoader.canonical_text(exp) != EconomyLoader.canonical_text(got):
		return _v6_err("V6_REPLAY_FACT_MISMATCH", "v6 账 fact_id=%d 规范重演与本条不一致（期望 %s）" % [int(exp.get("fact_id", 0)), ek])
	return {"ok": true, "code": "OK", "message": ""}


static func _v6_compare_after(rs: RefCounted, old_cand: Array, v6_cand: Array, old_idx: int, v6_idx: int, old_before: int, v6_before: int, phase_block: bool) -> Dictionary:
	var oi: int = old_idx
	while old_before < rs._core._ledger.size():
		var exp: Dictionary = rs._core._ledger[old_before]
		if oi >= old_cand.size():
			return _v6_err("V6_REPLAY_MISSING_FACT", "规范重演生成的旧事实未在候选账本出现：fact_id=%d kind=%s" % [int(exp.get("fact_id", old_before + 1)), str(exp.get("kind", ""))])
		var got: Dictionary = old_cand[oi]
		var ce: Dictionary = _v6_compare_old_fact(exp, got, phase_block)
		if not bool(ce.get("ok", false)):
			return ce
		old_before += 1
		oi += 1
	var vi: int = v6_idx
	while v6_before < rs._v6._ledger.size():
		var exp6: Dictionary = rs._v6._ledger[v6_before]
		if vi >= v6_cand.size():
			return _v6_err("V6_REPLAY_MISSING_FACT", "规范重演生成的 v6 事实未在候选账本出现：fact_id=%d kind=%s" % [int(exp6.get("fact_id", v6_before + 1)), str(exp6.get("kind", ""))])
		var got6: Dictionary = v6_cand[vi]
		var cv: Dictionary = _v6_compare_v6_fact(exp6, got6, phase_block)
		if not bool(cv.get("ok", false)):
			return cv
		v6_before += 1
		vi += 1
	return {"ok": true, "code": "OK", "old_idx": oi, "v6_idx": vi}


static func _v6_req_window(seen: Dictionary, start: int, count: int) -> bool:
	if seen.size() != count:
		return false
	for q in range(start, start + count):
		if not seen.has(q):
			return false
	for k in seen.keys():
		var kv: int = int(k)
		if kv < start or kv >= start + count:
			return false
	return true


static func _v6_labor_dfs(rs: RefCounted, units: Array, pos: int) -> Dictionary:
	if pos >= units.size():
		return {"ok": true, "code": "OK", "message": ""}
	var a0: Dictionary = units[pos]["alloc"]
	var rid: String = str(a0.get("region_id", ""))
	if rid == "":
		return _v6_err("V6_REPLAY_FACT_MISMATCH", "labor_allocation 缺少 region_id")
	var expected_start: int = int(rs._core._next_request_id)
	var seen: Dictionary = {}
	for e in range(pos, units.size()):
		var a: Dictionary = units[e]["alloc"]
		if str(a.get("region_id", "")) != rid:
			break
		var qid: int = int(a.get("request_id", -1))
		seen[qid] = true
		var count: int = e - pos + 1
		if not _v6_req_window(seen, expected_start, count):
			continue
		var req_units: Array = []
		for j in range(pos, e + 1):
			req_units.append(units[j])
		req_units.sort_custom(func(x, y): return int((x["alloc"] as Dictionary).get("request_id", -1)) < int((y["alloc"] as Dictionary).get("request_id", -1)))
		var demands: Array = []
		for u in req_units:
			var alloc: Dictionary = u["alloc"]
			var d: Dictionary = {"demander": str(alloc.get("demander", "")), "use": str(alloc.get("use", "")), "priority": int(alloc.get("priority", 0)), "days_needed": int(alloc.get("days_needed", 0))}
			var pid: String = str(alloc.get("plot_id", ""))
			var aid: String = str(alloc.get("asset_id", ""))
			if pid != "":
				d["plot_id"] = pid
			if aid != "":
				d["asset_id"] = aid
			if alloc.has("operation"):
				d["operation"] = str(alloc.get("operation", ""))
				d["area_mu"] = int(alloc.get("area_mu", 0))
				d["crop_id"] = str(alloc.get("crop_id", ""))
			demands.append(d)
		var cp_core: Dictionary = rs._core.checkpoint()
		var cp_v6: Dictionary = rs._v6.checkpoint()
		var cp_rules: Dictionary = rs._rules.snapshot()
		var res: Dictionary = rs.economy_request({"kind": "labor_allocate", "region_id": rid, "demands": demands})
		var flat: Array = []
		for j in range(pos, e + 1):
			for ff in units[j]["facts"]:
				flat.append(ff)
		var matched: bool = bool(res.get("ok", false))
		if matched:
			var pf: Array = res.get("facts", [])
			if pf.size() != flat.size():
				matched = false
			else:
				for kk in range(flat.size()):
					if EconomyLoader.canonical_text(pf[kk]) != EconomyLoader.canonical_text(flat[kk]):
						matched = false
						break
		if matched:
			var rec: Dictionary = _v6_labor_dfs(rs, units, e + 1)
			if bool(rec.get("ok", false)):
				return {"ok": true, "code": "OK", "message": ""}
		rs._core.restore_checkpoint(cp_core)
		rs._v6.restore_checkpoint(cp_v6)
		rs._rules.restore_checkpoint(cp_rules)
	return _v6_err("V6_REPLAY_FACT_MISMATCH", "labor_allocate 事实无法按单个公开请求重演匹配（请求分组/字段/日期/顺序非法或重复）")


static func _v6_replay_labor_group(rs: RefCounted, old_cand: Array, start_idx: int, cur_abs: int) -> Dictionary:
	var units: Array = []
	var i: int = start_idx
	while i < old_cand.size():
		var f: Dictionary = old_cand[i]
		if str(f.get("kind", "")) != "labor_allocation":
			break
		if _v6_fact_abs(f) != cur_abs:
			break
		var uf: Array = [f.duplicate(true)]
		i += 1
		if i < old_cand.size():
			var nk: String = str((old_cand[i] as Dictionary).get("kind", ""))
			if nk == "management_operation" or nk == "management_shortfall":
				var mf: Dictionary = old_cand[i]
				if _v6_fact_abs(mf) != cur_abs:
					return _v6_err("V6_REPLAY_PHASE_VIOLATION", "management 事实日期与 labor_allocation 不一致")
				if int(mf.get("request_id", -1)) != int(f.get("request_id", -2)):
					return _v6_err("V6_REPLAY_FACT_MISMATCH", "management 事实 request_id 与前一 labor_allocation 不一致")
				uf.append(mf.duplicate(true))
				i += 1
		units.append({"alloc": f, "facts": uf})
	if units.is_empty():
		return _v6_err("V6_REPLAY_FACT_MISMATCH", "labor_allocation 分组为空")
	var dr: Dictionary = _v6_labor_dfs(rs, units, 0)
	if not bool(dr.get("ok", false)):
		return dr
	return {"ok": true, "code": "OK", "old_idx": i}


static func _v6_same_move_shape(a: Dictionary, b: Dictionary, kind: String) -> bool:
	if kind == "transfer":
		for k in ["region_id", "to_region_id", "class_id", "status", "age_bucket", "reason"]:
			if str(a.get(k, "")) != str(b.get(k, "")):
				return false
		return true
	for k in ["region_id", "class_id", "from_status", "to_status", "age_bucket", "reason"]:
		if str(a.get(k, "")) != str(b.get(k, "")):
			return false
	return true


static func _v6_txns_for_old_group(old_cand: Array, start_idx: int, kind: String, cur_abs: int) -> Dictionary:
	var f: Dictionary = old_cand[start_idx]
	if _v6_fact_abs(f) != cur_abs:
		return _v6_err("V6_REPLAY_PHASE_VIOLATION", "旧公开动作 fact_id=%d 日期与当前重演日不符" % int(f.get("fact_id", 0)))
	if kind == "sow":
		if not f.has("region_id") or not f.has("plot_id") or not f.has("crop_id") or not _v6_is_int_value(f.get("requested_area_mu", null)):
			return _v6_err("V6_REPLAY_FACT_MISMATCH", "sow 事实缺少重建请求所需字段 fact_id=%d" % int(f.get("fact_id", 0)))
		var txn_s: Dictionary = {"kind": "sow", "region_id": str(f["region_id"]), "plot_id": str(f["plot_id"]), "crop_id": str(f["crop_id"]), "area_mu": int(f["requested_area_mu"]), "strict": bool(f.get("strict_requested", false))}
		return {"ok": true, "code": "OK", "txns": [txn_s], "count": 1}
	if kind == "fallow_start":
		if not f.has("region_id") or not f.has("plot_id"):
			return _v6_err("V6_REPLAY_FACT_MISMATCH", "fallow_start 事实缺少 region_id/plot_id")
		return {"ok": true, "code": "OK", "txns": [{"kind": "set_fallow", "region_id": str(f["region_id"]), "plot_id": str(f["plot_id"])}], "count": 1}
	if kind == "withdrawal":
		# v7 不允许公开直接 general/engineering 支取；工程粮 withdrawal 只能由 waterworks
		# 岁修/新建受控批次消费。其余 v6/v7 合法路径中的 withdrawal 不会单独走到这里。
		if not f.has("region_id") or not f.has("account") or not f.has("reason") or not _v6_is_int_value(f.get("qty_he", null)) or not f.has("selection"):
			return _v6_err("V6_REPLAY_FACT_MISMATCH", "withdrawal 事实缺少重建请求所需字段 fact_id=%d" % int(f.get("fact_id", 0)))
		var sel: String = str(f["selection"])
		if not ["all_fifo", "explicit_crop_order"].has(sel) or not _v6_is_int_value(f.get("qty_he", null)) or int(f["qty_he"]) <= 0:
			return _v6_err("V6_REPLAY_FACT_MISMATCH", "withdrawal 事实 selection/qty_he 非法 fact_id=%d" % int(f.get("fact_id", 0)))
		var txn_w: Dictionary = {"kind": "withdraw", "region_id": str(f["region_id"]), "account": str(f["account"]), "reason": str(f["reason"]), "qty_he": int(f["qty_he"])}
		if sel == "explicit_crop_order":
			if typeof(f.get("crop_candidates", null)) != TYPE_ARRAY or (f["crop_candidates"] as Array).is_empty():
				return _v6_err("V6_REPLAY_FACT_MISMATCH", "withdrawal 显式顺序缺少 crop_candidates fact_id=%d" % int(f.get("fact_id", 0)))
			txn_w["crop_candidates"] = (f["crop_candidates"] as Array).duplicate()
		return {"ok": true, "code": "OK", "txns": [txn_w], "count": 1}
	if kind == "harvest_yield":
		if not f.has("region_id") or not f.has("plot_id"):
			return _v6_err("V6_REPLAY_FACT_MISMATCH", "harvest_yield 事实缺少 region_id/plot_id")
		return {"ok": true, "code": "OK", "txns": [{"kind": "harvest", "region_id": str(f["region_id"]), "plot_id": str(f["plot_id"])}], "count": 1}
	if kind == "transfer" or kind == "hidden" or kind == "return":
		var fsex: String = str(f.get("sex", ""))
		if not ["male", "female"].has(fsex) or not _v6_is_int_value(f.get("qty", null)) or not _v6_is_int_value(f.get("age_bucket", null)):
			return _v6_err("V6_REPLAY_FACT_MISMATCH", "人口移动事实缺少有效 sex/qty/age_bucket fact_id=%d" % int(f.get("fact_id", 0)))
		var qty: int = int(f["qty"])
		var sex_req: String = fsex
		var count_m: int = 1
		if start_idx + 1 < old_cand.size():
			var g: Dictionary = old_cand[start_idx + 1]
			if _v6_fact_abs(g) == cur_abs and str(g.get("kind", "")) == kind:
				var gsex: String = str(g.get("sex", ""))
				if ["male", "female"].has(gsex) and gsex != fsex and _v6_same_move_shape(f, g, kind) and _v6_is_int_value(g.get("qty", null)):
					qty += int(g["qty"])
					sex_req = "any"
					count_m = 2
		if kind == "transfer":
			if not f.has("from_region") and not f.has("region_id"):
				return _v6_err("V6_REPLAY_FACT_MISMATCH", "transfer 事实缺少 region_id")
			var txn_t: Dictionary = {"kind": "transfer_people", "from_region": str(f.get("region_id", f.get("from_region", ""))), "to_region": str(f.get("to_region_id", "")), "class_id": str(f.get("class_id", "")), "age_bucket": int(f["age_bucket"]), "qty": qty, "sex": sex_req, "reason": str(f.get("reason", "transfer")), "status": str(f.get("status", "regular"))}
			return {"ok": true, "code": "OK", "txns": [txn_t], "count": count_m}
		var direction: String = "attach" if kind == "hidden" else "return"
		var txn_h: Dictionary = {"kind": "hidden_attachment", "region_id": str(f.get("region_id", "")), "class_id": str(f.get("class_id", "")), "age_bucket": int(f["age_bucket"]), "qty": qty, "sex": sex_req, "direction": direction, "reason": str(f.get("reason", ""))}
		return {"ok": true, "code": "OK", "txns": [txn_h], "count": count_m}
	return _v6_err("V6_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT", "无法从旧事实重建公开动作 kind=%s fact_id=%d" % [kind, int(f.get("fact_id", 0))])


static func _v6_replay_timeline(rs: RefCounted, snap: Dictionary, old_idx0: int, v6_idx0: int, target: Dictionary) -> Dictionary:
	var old_cand: Array = (snap["economy"] as Dictionary)["ledger"]
	var v6_cand: Array = ((snap["w3_extra"] as Dictionary)["v6"] as Dictionary)["ledger"]
	var ty: int = int(target["year"])
	var tm: int = int(target["month"])
	var td: int = int(target["day"])
	var start_abs: int = Agronomy.abs_day(-770, 1, 1)
	var target_abs: int = Agronomy.abs_day(ty, tm, td)
	if target_abs < start_abs:
		return _v6_err("V6_REPLAY_CLOCK_INVALID", "候选时钟早于可信 genesis")
	var old_idx: int = old_idx0
	var v6_idx: int = v6_idx0
	var cur: Dictionary = rs.clock_snapshot()
	var guard: int = 0
	while true:
		guard += 1
		if guard > 200000:
			return _v6_err("V6_REPLAY_CLOCK_INVALID", "重演推进超过上限")
		var cy: int = int(cur["year"])
		var cm: int = int(cur["month"])
		var cd: int = int(cur["day"])
		var cur_abs: int = Agronomy.abs_day(cy, cm, cd)
		if cur_abs > target_abs:
			return _v6_err("V6_REPLAY_CLOCK_MISMATCH", "重演时钟超过候选时钟")
		var progressed: bool = true
		var safety: int = 0
		while progressed:
			progressed = false
			safety += 1
			if safety > 100000:
				return _v6_err("V6_REPLAY_CLOCK_INVALID", "单日阶段 B 推进超过上限")
			if old_idx < old_cand.size():
				var na: int = _v6_fact_abs(old_cand[old_idx])
				if na < cur_abs:
					return _v6_err("V6_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT", "旧账存在早于当前重演日的未消费/多余事实 fact_id=%d date_abs=%d cur=%d" % [int((old_cand[old_idx] as Dictionary).get("fact_id", 0)), na, cur_abs])
			if v6_idx < v6_cand.size():
				var nva: int = _v6_fact_abs(v6_cand[v6_idx])
				if nva < cur_abs:
					return _v6_err("V6_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT", "v6 账存在早于当前重演日的未消费/多余事实 fact_id=%d date_abs=%d cur=%d" % [int((v6_cand[v6_idx] as Dictionary).get("fact_id", 0)), nva, cur_abs])
			var old_here: bool = false
			var old_next_kind: String = ""
			if old_idx < old_cand.size():
				var of: Dictionary = old_cand[old_idx]
				old_next_kind = str(of.get("kind", ""))
				if _v6_fact_abs(of) == cur_abs and _v6_is_external_old_fact(of):
					old_here = true
			var v6_adj_ready: bool = false
			if v6_idx < v6_cand.size():
				var vn: Dictionary = v6_cand[v6_idx]
				var vnk: String = str(vn.get("kind", ""))
				if _v6_fact_abs(vn) == cur_abs and vnk == "livestock_adjust":
					var anchor: int = int(vn.get("after_old_fact_id", -1)) if _v6_is_int_value(vn.get("after_old_fact_id", null)) else -1
					if anchor < old_idx:
						return _v6_err("V6_REPLAY_ANCHOR_MISMATCH", "livestock_adjust fact_id=%d after_old_fact_id=%d 落后于当前 frontier=%d" % [int(vn.get("fact_id", 0)), anchor, old_idx])
					if anchor == old_idx:
						v6_adj_ready = true
					elif not old_here:
						return _v6_err("V6_REPLAY_ANCHOR_MISMATCH", "livestock_adjust fact_id=%d after_old_fact_id=%d 超过当前 frontier=%d 且无待执行旧动作" % [int(vn.get("fact_id", 0)), anchor, old_idx])
			if v6_adj_ready:
				var v6f: Dictionary = v6_cand[v6_idx]
				var old_before: int = rs._core._ledger.size()
				var v6_before: int = rs._v6._ledger.size()
				var ar: Dictionary = rs.set_livestock(str(v6f.get("region_id", "")), str(v6f.get("animal", "")), int(v6f.get("count_after", -1)))
				if not bool(ar.get("ok", false)):
					return _v6_err("V6_REPLAY_ACTION_FAILED", "livestock_adjust fact_id=%d 重演失败：%s" % [int(v6f.get("fact_id", 0)), str(ar.get("message", ar.get("error", "")))])
				if rs._v6._ledger.size() <= v6_before:
					return _v6_err("V6_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT", "livestock_adjust fact_id=%d 重演无新事实（重复/幂等空转）" % int(v6f.get("fact_id", 0)))
				var cmp: Dictionary = _v6_compare_after(rs, old_cand, v6_cand, old_idx, v6_idx, old_before, v6_before, false)
				if not bool(cmp.get("ok", false)):
					return cmp
				old_idx = int(cmp["old_idx"])
				v6_idx = int(cmp["v6_idx"])
				progressed = true
				continue
			if old_here:
				if old_next_kind == "labor_allocation":
					var lr: Dictionary = _v6_replay_labor_group(rs, old_cand, old_idx, cur_abs)
					if not bool(lr.get("ok", false)):
						return lr
					old_idx = int(lr["old_idx"])
					progressed = true
					continue
				if old_next_kind == "management_operation" or old_next_kind == "management_shortfall":
					return _v6_err("V6_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT", "旧账 fact_id=%d management 事实无对应 labor_allocation 请求" % int((old_cand[old_idx] as Dictionary).get("fact_id", 0)))
				var tg: Dictionary = _v6_txns_for_old_group(old_cand, old_idx, old_next_kind, cur_abs)
				if not bool(tg.get("ok", false)):
					return tg
				var start_old_idx: int = old_idx
				var old_before2: int = rs._core._ledger.size()
				var v6_before2: int = rs._v6._ledger.size()
				for txn in tg["txns"]:
					var ar2: Dictionary = rs.economy_request((txn as Dictionary).duplicate(true))
					if not bool(ar2.get("ok", false)):
						return _v6_err("V6_REPLAY_ACTION_FAILED", "旧公开动作 %s fact_id=%d 重演失败：%s" % [old_next_kind, int((old_cand[old_idx] as Dictionary).get("fact_id", 0)), str(ar2.get("message", ar2.get("error", "")))])
				var cmp2: Dictionary = _v6_compare_after(rs, old_cand, v6_cand, old_idx, v6_idx, old_before2, v6_before2, false)
				if not bool(cmp2.get("ok", false)):
					return cmp2
				old_idx = int(cmp2["old_idx"])
				v6_idx = int(cmp2["v6_idx"])
				if old_idx <= start_old_idx:
					return _v6_err("V6_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT", "旧公开动作 %s 重演未消费任何候选事实" % old_next_kind)
				progressed = true
				continue
			# 无外部动作：检查当前日 v6 事实的最早位置是否已越过阶段 B。
			if v6_idx < v6_cand.size():
				var vn2: Dictionary = v6_cand[v6_idx]
				var vnk2: String = str(vn2.get("kind", ""))
				var vna2: int = _v6_fact_abs(vn2)
				if vna2 == cur_abs:
					if vnk2 == "livestock_adjust":
						return _v6_err("V6_REPLAY_ANCHOR_MISMATCH", "livestock_adjust fact_id=%d 未满足当前 frontier=%d" % [int(vn2.get("fact_id", 0)), old_idx])
					if vnk2 == "opening_food":
						return _v6_err("V6_REPLAY_PHASE_VIOLATION", "opening_food fact_id=%d 只能出现在 genesis 前缀" % int(vn2.get("fact_id", 0)))
					if (vnk2 == "livestock_month" or vnk2 == "diet_month") and cd != 30:
						return _v6_err("V6_REPLAY_PHASE_VIOLATION", "月结块事实 fact_id=%d 只能出现在日30，当前为 %d" % [int(vn2.get("fact_id", 0)), cd])
					if vnk2 == "cattle_bonus_harvest":
						return _v6_err("V6_REPLAY_PHASE_VIOLATION", "cattle_bonus_harvest fact_id=%d 无对应的当前公开 harvest 动作" % int(vn2.get("fact_id", 0)))
			break
		if cur_abs == target_abs:
			break
		var old_before3: int = rs._core._ledger.size()
		var v6_before3: int = rs._v6._ledger.size()
		var rd: Dictionary = rs.run_day()
		if not bool(rd.get("ok", false)):
			return _v6_err("V6_REPLAY_RUN_DAY_FAILED", "日推进重演失败：%s" % str(rd.get("error", rd.get("message", "run_day failed"))))
		var phase_block: bool = (cd == 30)
		var cmp3: Dictionary = _v6_compare_after(rs, old_cand, v6_cand, old_idx, v6_idx, old_before3, v6_before3, phase_block)
		if not bool(cmp3.get("ok", false)):
			return cmp3
		old_idx = int(cmp3["old_idx"])
		v6_idx = int(cmp3["v6_idx"])
		if old_idx < old_cand.size() and _v6_fact_abs(old_cand[old_idx]) <= cur_abs:
			return _v6_err("V6_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT", "日推进后旧账仍有当日/更早未消费事实 fact_id=%d" % int((old_cand[old_idx] as Dictionary).get("fact_id", 0)))
		if v6_idx < v6_cand.size() and _v6_fact_abs(v6_cand[v6_idx]) <= cur_abs:
			return _v6_err("V6_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT", "日推进后 v6 账仍有当日/更早未消费事实 fact_id=%d" % int((v6_cand[v6_idx] as Dictionary).get("fact_id", 0)))
		var nc: Dictionary = rs.clock_snapshot()
		if Agronomy.abs_day(int(nc["year"]), int(nc["month"]), int(nc["day"])) <= cur_abs:
			return _v6_err("V6_REPLAY_CLOCK_STALLED", "重演时钟未推进")
		cur = nc
	if old_idx != old_cand.size():
		return _v6_err("V6_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT", "重演结束时旧账仍有 %d 条未消费事实（多余/重复/非法）" % (old_cand.size() - old_idx))
	if v6_idx != v6_cand.size():
		return _v6_err("V6_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT", "重演结束时 v6 账仍有 %d 条未消费事实（多余/重复/非法）" % (v6_cand.size() - v6_idx))
	return {"ok": true, "code": "OK", "old_idx": old_idx, "v6_idx": v6_idx}


static func from_snapshot_v6(snapshot: Variant, raw_registry: Dictionary, w3_tables_v6: Dictionary) -> Dictionary:
	if typeof(snapshot) != TYPE_DICTIONARY:
		return _v6_err("SNAPSHOT_VERSION_MISMATCH", "W3Snapshot v6 必须为字典")
	var snap: Dictionary = snapshot as Dictionary
	if not EconomyCore._has_exact_keys(snap, ["w3_schema_version", "rules", "economy", "w3_extra"]):
		return _v6_err("SNAPSHOT_VERSION_MISMATCH", "v6 顶层必须恰含 w3_schema_version/rules/economy/w3_extra")
	if not ValueUtils.is_integral(snap["w3_schema_version"]) or int(snap["w3_schema_version"]) != 6:
		return _v6_err("SNAPSHOT_VERSION_MISMATCH", "w3_schema_version 必须为 6")
	if typeof(snap["rules"]) != TYPE_DICTIONARY or typeof(snap["economy"]) != TYPE_DICTIONARY or typeof(snap["w3_extra"]) != TYPE_DICTIONARY:
		return _v6_err("SNAPSHOT_VERSION_MISMATCH", "rules/economy/w3_extra 必须为字典")
	var extra_box: Dictionary = snap["w3_extra"] as Dictionary
	if not EconomyCore._has_exact_keys(extra_box, ["v6"]) or typeof(extra_box["v6"]) != TYPE_DICTIONARY:
		return _v6_err("SNAPSHOT_VERSION_MISMATCH", "v6 w3_extra 必须恰含 v6 容器")
	var extra: Dictionary = extra_box["v6"] as Dictionary
	if not EconomyCore._has_exact_keys(extra, EconomyV6.SNAPSHOT_V6_KEYS):
		return _v6_err("SNAPSHOT_VERSION_MISMATCH", "w3_extra.v6 字段非法")
	if typeof(extra["state"]) != TYPE_DICTIONARY or typeof(extra["ledger"]) != TYPE_ARRAY or typeof(extra["rng"]) != TYPE_DICTIONARY or typeof(extra["tables_hash"]) != TYPE_STRING:
		return _v6_err("SNAPSHOT_VERSION_MISMATCH", "v6 容器字段类型非法")
	if not ValueUtils.is_integral(extra["next_fact_id"]) or int(extra["next_fact_id"]) < 1:
		return _v6_err("SNAPSHOT_VERSION_MISMATCH", "v6 next_fact_id 非法")
	var v6_led0: Array = extra["ledger"] as Array
	if int(extra["next_fact_id"]) != v6_led0.size() + 1:
		return _v6_err("V6_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT", "v6 next_fact_id 必须等于 ledger.size()+1")
	if typeof((snap["economy"] as Dictionary).get("ledger", null)) != TYPE_ARRAY:
		return _v6_err("SNAPSHOT_VERSION_MISMATCH", "economy.ledger 必须为数组")
	if typeof(raw_registry) != TYPE_DICTIONARY or typeof(w3_tables_v6) != TYPE_DICTIONARY:
		return _v6_err("SNAPSHOT_VERSION_MISMATCH", "raw_registry/w3_tables_v6 必须为字典")
	var tr: Dictionary = EconomyLoader.validate_tables_v6(w3_tables_v6)
	if not bool(tr.get("ok", false)):
		return _v6_err("W3_V6_TABLES_INVALID", "W3 v6 数据表校验失败：%s" % str(tr.get("error", "")))
	if str(extra["tables_hash"]) != str(tr["table_hash"]):
		return _v6_err("W3_V6_TABLES_HASH_MISMATCH", "w3_extra.v6.tables_hash 与完整表集不一致")
	var rules_snap: Dictionary = snap["rules"] as Dictionary
	if typeof(rules_snap.get("seed", null)) == TYPE_NIL or typeof(rules_snap.get("clock_config", null)) != TYPE_DICTIONARY or typeof(rules_snap.get("nation_id", null)) != TYPE_STRING:
		return _v6_err("W1_RULES_INVALID", "W1 rules 快照无效：缺少 seed/clock_config/nation_id")
	var rs_check: Dictionary = RulesCore.from_snapshot((snap["rules"] as Dictionary).duplicate(true), raw_registry)
	if not bool(rs_check.get("ok", false)):
		return _v6_err("W1_RULES_INVALID", "W1 rules 快照无效：%s" % str(rs_check.get("error", "")))
	var candidate_rules: RefCounted = rs_check["rules"]
	var target: Dictionary = candidate_rules.clock_snapshot()
	var seed_value: int = int(rules_snap["seed"])
	var clock_config: Dictionary = (rules_snap["clock_config"] as Dictionary).duplicate(true)
	var nation: String = str(rules_snap["nation_id"])
	var base_res: Dictionary = _create_v6_base(seed_value, clock_config, raw_registry, nation, tr["tables"], str(tr["table_hash"]), {})
	if not bool(base_res.get("ok", false)):
		return _v6_err("V6_REPLAY_INIT_FAILED", str(base_res.get("error", "可信 genesis 初始化失败")))
	var rs: RefCounted = base_res["session"]
	var old_led: Array = (snap["economy"] as Dictionary)["ledger"] as Array
	var v6_led: Array = extra["ledger"] as Array
	var audit_res: Dictionary = _v6_audit_candidate(rs, old_led, v6_led)
	if not bool(audit_res.get("ok", false)):
		return audit_res
	var base_old: Array = rs._core._ledger
	var base_v6: Array = rs._v6._ledger
	if old_led.size() < base_old.size() or v6_led.size() < base_v6.size():
		return _v6_err("V6_REPLAY_MISSING_FACT", "候选账本短于可信 genesis 前缀")
	for i in range(base_old.size()):
		var ce: Dictionary = _v6_compare_old_fact(base_old[i], old_led[i], false)
		if not bool(ce.get("ok", false)):
			return ce
	for i in range(base_v6.size()):
		var cv: Dictionary = _v6_compare_v6_fact(base_v6[i], v6_led[i], false)
		if not bool(cv.get("ok", false)):
			return cv
	var rr: Dictionary = _v6_replay_timeline(rs, snap, base_old.size(), base_v6.size(), target)
	if not bool(rr.get("ok", false)):
		return rr
	if EconomyLoader.canonical_text(rs.snapshot()) != EconomyLoader.canonical_text(snap):
		return _v6_err("V6_REPLAY_STATE_MISMATCH", "可信 genesis 单时间线重演终态与候选快照不一致")
	return {"ok": true, "error": "", "code": "OK", "session": rs}


# ============================================================ W3-07 水利工程 v1 (v7)
static func _v7_err(code: String, message: String, field_path: String = "") -> Dictionary:
	var out: Dictionary = {"ok": false, "code": code, "message": message, "error": code + "：" + message}
	if field_path != "": out["field_path"] = field_path
	return out


static func _create_v7_base(seed_value: Variant, clock_config: Dictionary, raw_registry: Dictionary, nation_id: String, tables_v7: Dictionary, hash_v7: String, hash_v6: String, initial_args: Dictionary) -> Dictionary:
	var base: Dictionary = _create_v6_base(seed_value, clock_config, raw_registry, nation_id, tables_v7, hash_v6, initial_args)
	if not bool(base.get("ok", false)):
		return base
	var session: RefCounted = base["session"]
	session._v7_tables = tables_v7
	session._v7_hash_v6 = hash_v6
	session._v7_hash_full = hash_v7
	var ww: RefCounted = WaterworksV7.new()
	var gr: Dictionary = ww.init_genesis(session, session._rules, session._core, tables_v7, hash_v7, hash_v6)
	if not bool(gr.get("ok", false)):
		return _v7_err("WATERWORKS_INIT_FAILED", str(gr.get("message", gr.get("error", "岁修初态初始化失败"))))
	session._water = ww
	return {"ok": true, "error": "", "code": "OK", "session": session}


static func create_v7(seed_value: Variant, clock_config: Dictionary, raw_registry: Dictionary, nation_id: String, w3_tables_v7: Dictionary, initial_args: Dictionary = {}) -> Dictionary:
	if typeof(clock_config) != TYPE_DICTIONARY or typeof(raw_registry) != TYPE_DICTIONARY or typeof(w3_tables_v7) != TYPE_DICTIONARY:
		return _v7_err("WATERWORKS_INVALID_ARGUMENT", "clock_config/raw_registry/w3_tables_v7 必须为字典")
	if typeof(nation_id) != TYPE_STRING or not EconomyLoader.NATION_IDS.has(nation_id):
		return _v7_err("WATERWORKS_UNKNOWN_REGION", "未知国家：%s" % str(nation_id))
	if typeof(initial_args) != TYPE_DICTIONARY:
		return _v7_err("WATERWORKS_INVALID_ARGUMENT", "initial_args 必须为字典")
	for k in initial_args.keys():
		if not ["inject_settlement_failure"].has(str(k)):
			return _v7_err("WATERWORKS_INVALID_ARGUMENT", "initial_args 含未知键：%s" % str(k))
	if not ValueUtils.is_integral(clock_config.get("start_year", null)) or int(clock_config["start_year"]) != -770:
		return _v7_err("WATERWORKS_INVALID_ARGUMENT", "W3-07 v7 只支持 start_year=-770")
	if clock_config.has("start_month") and (not ValueUtils.is_integral(clock_config["start_month"]) or int(clock_config["start_month"]) != 1):
		return _v7_err("WATERWORKS_INVALID_ARGUMENT", "W3-07 v7 只支持 start_month=1")
	var tr: Dictionary = EconomyLoader.validate_tables_v7(w3_tables_v7)
	if not bool(tr.get("ok", false)):
		return _v7_err("W3_V7_TABLES_INVALID", "W3 v7 数据表校验失败：%s" % str(tr.get("error", "")))
	var tables: Dictionary = tr["tables"]
	return _create_v7_base(seed_value, clock_config, raw_registry, nation_id, tables, str(tr["table_hash"]), EconomyLoader.hash_tables_v6(tables), initial_args)


static func _v7_compare_after(rs: RefCounted, old_cand: Array, v6_cand: Array, w_cand: Array, old_idx: int, v6_idx: int, w_idx: int, old_before: int, v6_before: int, w_before: int) -> Dictionary:
	var oi: int = old_idx; var vi: int = v6_idx; var wi: int = w_idx
	while old_before < rs._core._ledger.size():
		if oi >= old_cand.size():
			return _v7_err("V7_REPLAY_MISSING_FACT", "规范重演生成的旧事实未在候选中出现（fact_id=%d kind=%s）" % [int(rs._core._ledger[old_before].get("fact_id", 0)), str(rs._core._ledger[old_before].get("kind", ""))])
		if EconomyLoader.canonical_text(rs._core._ledger[old_before]) != EconomyLoader.canonical_text(old_cand[oi]):
			return _v7_err("V6_REPLAY_FACT_MISMATCH", "旧事实重演不一致 fact_id=%d kind=%s" % [int(rs._core._ledger[old_before].get("fact_id", 0)), str(rs._core._ledger[old_before].get("kind", ""))])
		old_before += 1; oi += 1
	while v6_before < rs._v6._ledger.size():
		if vi >= v6_cand.size():
			return _v7_err("V7_REPLAY_MISSING_FACT", "规范重演生成的 v6 事实未在候选中出现（fact_id=%d kind=%s）" % [int(rs._v6._ledger[v6_before].get("fact_id", 0)), str(rs._v6._ledger[v6_before].get("kind", ""))])
		if EconomyLoader.canonical_text(rs._v6._ledger[v6_before]) != EconomyLoader.canonical_text(v6_cand[vi]):
			return _v7_err("V6_REPLAY_FACT_MISMATCH", "v6 事实重演不一致 fact_id=%d kind=%s" % [int(rs._v6._ledger[v6_before].get("fact_id", 0)), str(rs._v6._ledger[v6_before].get("kind", ""))])
		v6_before += 1; vi += 1
	while w_before < rs._water._ledger.size():
		if wi >= w_cand.size():
			return _v7_err("V7_REPLAY_MISSING_FACT", "规范重演生成的水利事实未在候选中出现（fact_id=%d kind=%s）" % [int(rs._water._ledger[w_before].get("fact_id", 0)), str(rs._water._ledger[w_before].get("kind", ""))])
		if EconomyLoader.canonical_text(rs._water._ledger[w_before]) != EconomyLoader.canonical_text(w_cand[wi]):
			return _v7_err("V7_REPLAY_FACT_MISMATCH", "水利事实重演不一致 fact_id=%d kind=%s" % [int(rs._water._ledger[w_before].get("fact_id", 0)), str(rs._water._ledger[w_before].get("kind", ""))])
		w_before += 1; wi += 1
	return {"ok": true, "code": "OK", "old_idx": oi, "v6_idx": vi, "w_idx": wi}


static func _v7_try_water_action(rs: RefCounted, old_cand: Array, v6_cand: Array, w_cand: Array, old_idx: int, v6_idx: int, w_idx: int, txn: Dictionary) -> Dictionary:
	var cp_core: Dictionary = rs._core.checkpoint()
	var cp_v6: Dictionary = rs._v6.checkpoint()
	var cp_rules: Dictionary = rs._rules.snapshot()
	var cp_w: Dictionary = rs._water.checkpoint()
	var ob: int = rs._core._ledger.size(); var vb: int = rs._v6._ledger.size(); var wb: int = rs._water._ledger.size()
	var ar: Dictionary = rs.waterworks_request(txn)
	if not bool(ar.get("ok", false)):
		rs._core.restore_checkpoint(cp_core); rs._v6.restore_checkpoint(cp_v6); rs._rules.restore_checkpoint(cp_rules); rs._water.restore_checkpoint(cp_w)
		return {"ok": false, "code": "V7_REPLAY_ACTION_FAILED", "message": "水利公开动作重演失败：%s" % str(ar.get("message", ar.get("error", ""))), "error": "V7_REPLAY_ACTION_FAILED：" + str(ar.get("message", ar.get("error", "")))}
	var ar_kind: String = str(ar.get("kind", ""))
	var old_grew: bool = rs._core._ledger.size() > ob
	var old_unchanged: bool = rs._core._ledger.size() == ob and rs._v6._ledger.size() == vb
	if rs._water._ledger.size() <= wb or (ar_kind == "waterwork_build" and not old_grew) or (ar_kind == "waterwork_build_shortfall" and not old_unchanged):
		rs._core.restore_checkpoint(cp_core); rs._v6.restore_checkpoint(cp_v6); rs._rules.restore_checkpoint(cp_rules); rs._water.restore_checkpoint(cp_w)
		return {"ok": false, "code": "V7_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT", "message": "水利动作未产生预期的新事实（重复/幂等空转）", "error": "V7_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT：水利动作未产生预期的新事实"}
	var cmp: Dictionary = _v7_compare_after(rs, old_cand, v6_cand, w_cand, old_idx, v6_idx, w_idx, ob, vb, wb)
	if not bool(cmp.get("ok", false)):
		rs._core.restore_checkpoint(cp_core); rs._v6.restore_checkpoint(cp_v6); rs._rules.restore_checkpoint(cp_rules); rs._water.restore_checkpoint(cp_w)
		return cmp
	return cmp


static func _v7_replay_timeline(rs: RefCounted, snap: Dictionary, old_idx0: int, v6_idx0: int, w_idx0: int, target: Dictionary) -> Dictionary:
	var ex: Dictionary = snap["w3_extra"] as Dictionary
	var old_cand: Array = (snap["economy"] as Dictionary)["ledger"] as Array
	var v6_cand: Array = (ex["v6"] as Dictionary)["ledger"] as Array
	var w_cand: Array = (ex["waterworks_v1"] as Dictionary)["ledger"] as Array
	var ty: int = int(target["year"]); var tm: int = int(target["month"]); var td: int = int(target["day"])
	var start_abs: int = Agronomy.abs_day(-770, 1, 1)
	var target_abs: int = Agronomy.abs_day(ty, tm, td)
	if target_abs < start_abs:
		return _v7_err("V7_REPLAY_CLOCK_INVALID", "候选时钟早于可信 genesis")
	var old_idx: int = old_idx0; var v6_idx: int = v6_idx0; var w_idx: int = w_idx0
	var cur: Dictionary = rs.clock_snapshot()
	var guard: int = 0
	while true:
		guard += 1
		if guard > 200000:
			return _v7_err("V7_REPLAY_CLOCK_INVALID", "重演推进超过上限")
		var cy: int = int(cur["year"]); var cm: int = int(cur["month"]); var cd: int = int(cur["day"])
		var cur_abs: int = Agronomy.abs_day(cy, cm, cd)
		if cur_abs > target_abs:
			return _v7_err("V7_REPLAY_CLOCK_MISMATCH", "重演时钟超过候选时钟")
		var progressed: bool = true
		var safety: int = 0
		while progressed:
			progressed = false
			safety += 1
			if safety > 100000:
				return _v7_err("V7_REPLAY_CLOCK_INVALID", "单日阶段推进超过上限")
			if old_idx < old_cand.size():
				var na: int = _v6_fact_abs(old_cand[old_idx])
				if na < cur_abs:
					return _v7_err("V6_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT", "旧账存在早于当前重演日的未消费/多余事实 fact_id=%d date_abs=%d cur=%d" % [int((old_cand[old_idx] as Dictionary).get("fact_id", 0)), na, cur_abs])
			if v6_idx < v6_cand.size():
				var nva: int = _v6_fact_abs(v6_cand[v6_idx])
				if nva < cur_abs:
					return _v7_err("V6_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT", "v6 账存在早于当前重演日的未消费/多余事实 fact_id=%d date_abs=%d cur=%d" % [int((v6_cand[v6_idx] as Dictionary).get("fact_id", 0)), nva, cur_abs])
			if w_idx < w_cand.size():
				var nwa: int = _v6_fact_abs(w_cand[w_idx])
				if nwa < cur_abs:
					return _v7_err("V7_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT", "水利账存在早于当前重演日的未消费/多余事实 fact_id=%d date_abs=%d cur=%d" % [int((w_cand[w_idx] as Dictionary).get("fact_id", 0)), nwa, cur_abs])
			var old_here: bool = false; var old_next_kind: String = ""
			if old_idx < old_cand.size():
				var of: Dictionary = old_cand[old_idx]
				old_next_kind = str(of.get("kind", ""))
				if _v6_fact_abs(of) == cur_abs and (_v6_is_external_old_fact(of) or (old_next_kind == "withdrawal" and str(of.get("reason", "")) == "engineering")):
					if old_next_kind == "labor_allocation" and str(of.get("demander", "")) == "w3_07_waterworks" and str(of.get("use", "")) == "water_corvee":
						return _v7_err("V7_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT", "岁修工日事实必须由规范自动岁修阶段生成，不能作为普通外部动作重演 fact_id=%d" % int(of.get("fact_id", 0)))
					old_here = true
			var v6_adj_ready: bool = false
			if v6_idx < v6_cand.size():
				var vn: Dictionary = v6_cand[v6_idx]
				var vnk: String = str(vn.get("kind", ""))
				if _v6_fact_abs(vn) == cur_abs and vnk == "livestock_adjust":
					var anchor: int = int(vn.get("after_old_fact_id", -1)) if _v6_is_int_value(vn.get("after_old_fact_id", null)) else -1
					if anchor < old_idx:
						return _v7_err("V6_REPLAY_ANCHOR_MISMATCH", "livestock_adjust after_old_fact_id 落后于 frontier")
					if anchor == old_idx:
						v6_adj_ready = true
					elif not old_here:
						return _v7_err("V6_REPLAY_ANCHOR_MISMATCH", "livestock_adjust after_old_fact_id 超过 frontier 且无待执行旧动作")
			if v6_adj_ready:
				var v6f: Dictionary = v6_cand[v6_idx]
				var ob0: int = rs._core._ledger.size(); var vb0: int = rs._v6._ledger.size(); var wb0: int = rs._water._ledger.size()
				var ar0: Dictionary = rs.set_livestock(str(v6f.get("region_id", "")), str(v6f.get("animal", "")), int(v6f.get("count_after", -1)))
				if not bool(ar0.get("ok", false)):
					return _v7_err("V6_REPLAY_ACTION_FAILED", "livestock_adjust 重演失败：%s" % str(ar0.get("message", ar0.get("error", ""))))
				if rs._v6._ledger.size() <= vb0:
					return _v7_err("V6_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT", "livestock_adjust 重演无新事实")
				var cmp0: Dictionary = _v7_compare_after(rs, old_cand, v6_cand, w_cand, old_idx, v6_idx, w_idx, ob0, vb0, wb0)
				if not bool(cmp0.get("ok", false)): return cmp0
				old_idx = int(cmp0["old_idx"]); v6_idx = int(cmp0["v6_idx"]); w_idx = int(cmp0["w_idx"])
				progressed = true
				continue
			if old_here:
				if old_next_kind == "labor_allocation":
					var of2: Dictionary = old_cand[old_idx]
					if str(of2.get("demander", "")) == "w3_07_waterworks" and str(of2.get("use", "")) == "water_construction":
						# 新建：从紧随的水利 build 事实重建请求；provider 先 labor 再 withdraw 再 water fact。
						if w_idx >= w_cand.size():
							return _v7_err("V7_REPLAY_ANCHOR_MISMATCH", "water_construction labor_allocation 后缺水work_build 事实")
						var wf: Dictionary = w_cand[w_idx]
						if _v6_fact_abs(wf) != cur_abs or str(wf.get("kind", "")) != "waterwork_build":
							return _v7_err("V7_REPLAY_ANCHOR_MISMATCH", "water_construction 对应水利事实不是 waterwork_build")
						var last_fail: Dictionary = {}
						var matched_b: bool = false
						for sf in [false, true]:
							var txn_b: Dictionary = {"kind": "waterwork_build", "region_id": str(wf["region_id"]), "waterwork_kind": str(wf["kind_of_asset"]), "plot_ids": (wf["benefit_plot_ids"] as Array).duplicate(), "strict": bool(sf), "client_key": str(wf["client_key"])}
							var trb: Dictionary = _v7_try_water_action(rs, old_cand, v6_cand, w_cand, old_idx, v6_idx, w_idx, txn_b)
							if bool(trb.get("ok", false)):
								old_idx = int(trb["old_idx"]); v6_idx = int(trb["v6_idx"]); w_idx = int(trb["w_idx"])
								matched_b = true; break
							last_fail = trb
						if not matched_b: return last_fail
						progressed = true
						continue
					var lr: Dictionary = _v6_replay_labor_group(rs, old_cand, old_idx, cur_abs)
					if not bool(lr.get("ok", false)): return lr
					var new_old_i: int = int(lr["old_idx"])
					if rs._v6._ledger.size() != v6_idx or rs._water._ledger.size() != w_idx:
						return _v7_err("V6_REPLAY_FACT_MISMATCH", "普通 labor_allocate 重演产生了非预期 v6/水利事实")
					old_idx = new_old_i
					progressed = true
					continue
				if old_next_kind == "management_operation" or old_next_kind == "management_shortfall":
					return _v7_err("V6_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT", "旧账 management 事实无对应 labor_allocation 请求")
				if old_next_kind == "withdrawal" and str((old_cand[old_idx] as Dictionary).get("account", "")) == "general" and str((old_cand[old_idx] as Dictionary).get("reason", "")) == "engineering":
					return _v7_err("WATERWORKS_ENGINEERING_WITHDRAW_FORBIDDEN", "v7 工程粮 withdrawal 只能作为 W3-07 岁修/新建受控批次的一部分被消费，不能独立重演")
				var tg: Dictionary = _v6_txns_for_old_group(old_cand, old_idx, old_next_kind, cur_abs)
				if not bool(tg.get("ok", false)): return tg
				var start_old_idx: int = old_idx
				var ob2: int = rs._core._ledger.size(); var vb2: int = rs._v6._ledger.size(); var wb2: int = rs._water._ledger.size()
				for txn in tg["txns"]:
					var ar2: Dictionary = rs.economy_request((txn as Dictionary).duplicate(true))
					if not bool(ar2.get("ok", false)):
						return _v7_err("V6_REPLAY_ACTION_FAILED", "旧公开动作 %s 重演失败：%s" % [old_next_kind, str(ar2.get("message", ar2.get("error", "")))])
				var cmp2: Dictionary = _v7_compare_after(rs, old_cand, v6_cand, w_cand, old_idx, v6_idx, w_idx, ob2, vb2, wb2)
				if not bool(cmp2.get("ok", false)): return cmp2
				old_idx = int(cmp2["old_idx"]); v6_idx = int(cmp2["v6_idx"]); w_idx = int(cmp2["w_idx"])
				if old_idx <= start_old_idx:
					return _v7_err("V6_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT", "旧公开动作 %s 重演未消费任何候选事实" % old_next_kind)
				progressed = true
				continue
			if w_idx < w_cand.size():
				var wn: Dictionary = w_cand[w_idx]
				if _v6_fact_abs(wn) == cur_abs and str(wn.get("kind", "")) == "waterwork_build_shortfall":
					var txn_s: Dictionary = {"kind": "waterwork_build", "region_id": str(wn["region_id"]), "waterwork_kind": str(wn["kind_of_asset"]), "plot_ids": (wn["benefit_plot_ids"] as Array).duplicate(), "strict": false, "client_key": str(wn["client_key"])}
					var trs: Dictionary = _v7_try_water_action(rs, old_cand, v6_cand, w_cand, old_idx, v6_idx, w_idx, txn_s)
					if not bool(trs.get("ok", false)):
						if str(trs.get("code", "")) == "V7_REPLAY_ACTION_FAILED": return _v7_err("V7_REPLAY_ANCHOR_MISMATCH", "waterwork_build_shortfall 无法按规范公开动作重演")
						return trs
					old_idx = int(trs["old_idx"]); v6_idx = int(trs["v6_idx"]); w_idx = int(trs["w_idx"])
					progressed = true
					continue
				if _v6_fact_abs(wn) == cur_abs and str(wn.get("kind", "")) == "waterwork_build":
					return _v7_err("V7_REPLAY_ANCHOR_MISMATCH", "waterwork_build 事实缺前置旧 labor/withdraw 动作或 frontier 不符")
			if v6_idx < v6_cand.size():
				var vn2: Dictionary = v6_cand[v6_idx]
				var vnk2: String = str(vn2.get("kind", ""))
				if _v6_fact_abs(vn2) == cur_abs:
					if vnk2 == "livestock_adjust":
						return _v7_err("V6_REPLAY_ANCHOR_MISMATCH", "livestock_adjust 未满足当前 frontier")
					if vnk2 == "opening_food":
						return _v7_err("V6_REPLAY_PHASE_VIOLATION", "opening_food 只能出现在 genesis 前缀")
					if (vnk2 == "livestock_month" or vnk2 == "diet_month") and cd != 30:
						return _v7_err("V6_REPLAY_PHASE_VIOLATION", "月结块事实只能出现在日30")
					if vnk2 == "cattle_bonus_harvest":
						return _v7_err("V6_REPLAY_PHASE_VIOLATION", "cattle_bonus_harvest 无对应当前公开 harvest")
			break
		if cur_abs == target_abs:
			break
		var ob3: int = rs._core._ledger.size(); var vb3: int = rs._v6._ledger.size(); var wb3: int = rs._water._ledger.size()
		var rd: Dictionary = rs.run_day()
		if not bool(rd.get("ok", false)):
			return _v7_err("V7_REPLAY_RUN_DAY_FAILED", "日推进重演失败：%s" % str(rd.get("error", rd.get("message", "run_day failed"))))
		var cmp3: Dictionary = _v7_compare_after(rs, old_cand, v6_cand, w_cand, old_idx, v6_idx, w_idx, ob3, vb3, wb3)
		if not bool(cmp3.get("ok", false)): return cmp3
		old_idx = int(cmp3["old_idx"]); v6_idx = int(cmp3["v6_idx"]); w_idx = int(cmp3["w_idx"])
		if old_idx < old_cand.size() and _v6_fact_abs(old_cand[old_idx]) <= cur_abs:
			return _v7_err("V6_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT", "日推进后旧账仍有当日/更早未消费事实")
		if v6_idx < v6_cand.size() and _v6_fact_abs(v6_cand[v6_idx]) <= cur_abs:
			return _v7_err("V6_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT", "日推进后 v6 账仍有当日/更早未消费事实")
		if w_idx < w_cand.size() and _v6_fact_abs(w_cand[w_idx]) <= cur_abs:
			return _v7_err("V7_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT", "日推进后水利账仍有当日/更早未消费事实")
		var nc: Dictionary = rs.clock_snapshot()
		if Agronomy.abs_day(int(nc["year"]), int(nc["month"]), int(nc["day"])) <= cur_abs:
			return _v7_err("V7_REPLAY_CLOCK_STALLED", "重演时钟未推进")
		cur = nc
	if old_idx != old_cand.size():
		return _v7_err("V6_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT", "重演结束时旧账仍有 %d 条未消费事实" % (old_cand.size() - old_idx))
	if v6_idx != v6_cand.size():
		return _v7_err("V6_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT", "重演结束时 v6 账仍有 %d 条未消费事实" % (v6_cand.size() - v6_idx))
	if w_idx != w_cand.size():
		return _v7_err("V7_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT", "重演结束时水利账仍有 %d 条未消费事实" % (w_cand.size() - w_idx))
	return {"ok": true, "code": "OK", "old_idx": old_idx, "v6_idx": v6_idx, "w_idx": w_idx}


static func from_snapshot_waterworks(snapshot: Variant, raw_registry: Dictionary, w3_tables_v7: Dictionary) -> Dictionary:
	if typeof(snapshot) != TYPE_DICTIONARY:
		return _v7_err("SNAPSHOT_VERSION_MISMATCH", "W3Snapshot v7 必须为字典")
	var snap: Dictionary = snapshot as Dictionary
	if not EconomyCore._has_exact_keys(snap, ["w3_schema_version", "rules", "economy", "w3_extra"]):
		return _v7_err("SNAPSHOT_VERSION_MISMATCH", "v7 顶层必须恰含 w3_schema_version/rules/economy/w3_extra")
	if not ValueUtils.is_integral(snap["w3_schema_version"]) or int(snap["w3_schema_version"]) != 7:
		return _v7_err("SNAPSHOT_VERSION_MISMATCH", "w3_schema_version 必须为 7")
	if typeof(snap["rules"]) != TYPE_DICTIONARY or typeof(snap["economy"]) != TYPE_DICTIONARY or typeof(snap["w3_extra"]) != TYPE_DICTIONARY:
		return _v7_err("SNAPSHOT_VERSION_MISMATCH", "rules/economy/w3_extra 必须为字典")
	var exbox: Dictionary = snap["w3_extra"] as Dictionary
	if not EconomyCore._has_exact_keys(exbox, ["v6", "waterworks_v1"]) or typeof(exbox["v6"]) != TYPE_DICTIONARY or typeof(exbox["waterworks_v1"]) != TYPE_DICTIONARY:
		return _v7_err("SNAPSHOT_VERSION_MISMATCH", "v7 w3_extra 必须恰含 v6 与 waterworks_v1 容器")
	var extra6: Dictionary = exbox["v6"] as Dictionary
	if not EconomyCore._has_exact_keys(extra6, EconomyV6.SNAPSHOT_V6_KEYS):
		return _v7_err("SNAPSHOT_VERSION_MISMATCH", "w3_extra.v6 字段非法")
	if typeof(extra6["state"]) != TYPE_DICTIONARY or typeof(extra6["ledger"]) != TYPE_ARRAY or typeof(extra6["rng"]) != TYPE_DICTIONARY or typeof(extra6["tables_hash"]) != TYPE_STRING or not ValueUtils.is_integral(extra6["next_fact_id"]) or int(extra6["next_fact_id"]) < 1:
		return _v7_err("SNAPSHOT_VERSION_MISMATCH", "v6 容器字段类型非法")
	if typeof((snap["economy"] as Dictionary).get("ledger", null)) != TYPE_ARRAY:
		return _v7_err("SNAPSHOT_VERSION_MISMATCH", "economy.ledger 必须为数组")
	if typeof(raw_registry) != TYPE_DICTIONARY or typeof(w3_tables_v7) != TYPE_DICTIONARY:
		return _v7_err("SNAPSHOT_VERSION_MISMATCH", "raw_registry/w3_tables_v7 必须为字典")
	var tr: Dictionary = EconomyLoader.validate_tables_v7(w3_tables_v7)
	if not bool(tr.get("ok", false)):
		return _v7_err("W3_V7_TABLES_INVALID", "W3 v7 数据表校验失败：%s" % str(tr.get("error", "")))
	var tables: Dictionary = tr["tables"]
	var h_v7: String = str(tr["table_hash"]); var h_v6: String = EconomyLoader.hash_tables_v6(tables)
	if str(extra6["tables_hash"]) != h_v6:
		return _v7_err("WATERWORKS_TABLES_HASH_MISMATCH", "w3_extra.v6.tables_hash 与冻结 v6 子集不一致", "w3_extra.v6.tables_hash")
	var extraw: Dictionary = exbox["waterworks_v1"] as Dictionary
	if not EconomyCore._has_exact_keys(extraw, ["state", "ledger", "next_fact_id", "tables_hash"]):
		return _v7_err("SNAPSHOT_VERSION_MISMATCH", "w3_extra.waterworks_v1 字段非法")
	if typeof(extraw["state"]) != TYPE_DICTIONARY or typeof(extraw["ledger"]) != TYPE_ARRAY or typeof(extraw["tables_hash"]) != TYPE_STRING or not ValueUtils.is_integral(extraw["next_fact_id"]) or int(extraw["next_fact_id"]) < 1:
		return _v7_err("SNAPSHOT_VERSION_MISMATCH", "waterworks_v1 容器字段类型非法")
	if str(extraw["tables_hash"]) != h_v7:
		return _v7_err("WATERWORKS_TABLES_HASH_MISMATCH", "w3_extra.waterworks_v1.tables_hash 与 v7 完整表集不一致", "w3_extra.waterworks_v1.tables_hash")
	if int(extra6["next_fact_id"]) != (extra6["ledger"] as Array).size() + 1:
		return _v7_err("V6_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT", "v6 next_fact_id 必须等于 ledger.size()+1")
	var rules_snap: Dictionary = snap["rules"] as Dictionary
	if typeof(rules_snap.get("seed", null)) == TYPE_NIL or typeof(rules_snap.get("clock_config", null)) != TYPE_DICTIONARY or typeof(rules_snap.get("nation_id", null)) != TYPE_STRING:
		return _v7_err("W1_RULES_INVALID", "W1 rules 快照无效：缺少 seed/clock_config/nation_id")
	var rs_check: Dictionary = RulesCore.from_snapshot((snap["rules"] as Dictionary).duplicate(true), raw_registry)
	if not bool(rs_check.get("ok", false)):
		return _v7_err("W1_RULES_INVALID", "W1 rules 快照无效：%s" % str(rs_check.get("error", "")))
	var candidate_rules: RefCounted = rs_check["rules"]
	var target: Dictionary = candidate_rules.clock_snapshot()
	var seed_value: int = int(rules_snap["seed"])
	var clock_config: Dictionary = (rules_snap["clock_config"] as Dictionary).duplicate(true)
	var nation: String = str(rules_snap["nation_id"])
	var base_res: Dictionary = _create_v7_base(seed_value, clock_config, raw_registry, nation, tables, h_v7, h_v6, {})
	if not bool(base_res.get("ok", false)):
		return _v7_err("V7_REPLAY_INIT_FAILED", str(base_res.get("error", "可信 v7 genesis 初始化失败")))
	var rs: RefCounted = base_res["session"]
	var ae: Dictionary = rs._water.audit_extra(extraw)
	if not bool(ae.get("ok", false)): return ae
	var old_led: Array = (snap["economy"] as Dictionary)["ledger"] as Array
	var v6_led: Array = extra6["ledger"] as Array
	var w_led: Array = extraw["ledger"] as Array
	var audit_res: Dictionary = _v6_audit_candidate(rs, old_led, v6_led)
	if not bool(audit_res.get("ok", false)): return audit_res
	var base_old: Array = rs._core._ledger; var base_v6: Array = rs._v6._ledger; var base_w: Array = rs._water._ledger
	if old_led.size() < base_old.size() or v6_led.size() < base_v6.size() or w_led.size() < base_w.size():
		return _v7_err("V7_REPLAY_MISSING_FACT", "候选账本短于可信 genesis 前缀")
	for i in range(base_old.size()):
		if EconomyLoader.canonical_text(base_old[i]) != EconomyLoader.canonical_text(old_led[i]):
			return _v7_err("V6_REPLAY_FACT_MISMATCH", "旧账 genesis 前缀不一致")
	for i in range(base_v6.size()):
		if EconomyLoader.canonical_text(base_v6[i]) != EconomyLoader.canonical_text(v6_led[i]):
			return _v7_err("V6_REPLAY_FACT_MISMATCH", "v6 账 genesis 前缀不一致")
	for i in range(base_w.size()):
		if EconomyLoader.canonical_text(base_w[i]) != EconomyLoader.canonical_text(w_led[i]):
			return _v7_err("V7_REPLAY_FACT_MISMATCH", "水利账 genesis 前缀不一致")
	var rr: Dictionary = _v7_replay_timeline(rs, snap, base_old.size(), base_v6.size(), base_w.size(), target)
	if not bool(rr.get("ok", false)): return rr
	if EconomyLoader.canonical_text(rs.snapshot()) != EconomyLoader.canonical_text(snap):
		return _v7_err("V7_REPLAY_STATE_MISMATCH", "可信 v7 单时间线重演终态与候选快照不一致")
	return {"ok": true, "error": "", "code": "OK", "session": rs}


## v4 纯 genesis -> v6 可信 genesis（只允许旧账为空且时钟为 Y0-01-01）。不伪实现任意旧操作迁移。
static func migrate_snapshot_v4_to_v6(snapshot: Variant, raw_registry: Dictionary, w3_tables_v6: Dictionary) -> Dictionary:
	if typeof(snapshot) != TYPE_DICTIONARY:
		return _v7_err("SNAPSHOT_VERSION_MISMATCH", "v4 快照必须为字典")
	var snap: Dictionary = snapshot as Dictionary
	if not EconomyCore._has_exact_keys(snap, ["w3_schema_version", "rules", "economy"]) or not ValueUtils.is_integral(snap.get("w3_schema_version", null)) or int(snap["w3_schema_version"]) != 4:
		return _v7_err("SNAPSHOT_VERSION_MISMATCH", "v4→v6 只接受纯 w3_schema_version=4 且无 w3_extra 的快照")
	if typeof(snap["rules"]) != TYPE_DICTIONARY or typeof(snap["economy"]) != TYPE_DICTIONARY:
		return _v7_err("SNAPSHOT_VERSION_MISMATCH", "rules/economy 必须为字典")
	if typeof(raw_registry) != TYPE_DICTIONARY or typeof(w3_tables_v6) != TYPE_DICTIONARY:
		return _v7_err("SNAPSHOT_VERSION_MISMATCH", "raw_registry/w3_tables_v6 必须为字典")
	var tr: Dictionary = EconomyLoader.validate_tables_v6(w3_tables_v6)
	if not bool(tr.get("ok", false)):
		return _v7_err("W3_V6_TABLES_INVALID", "W3 v6 数据表校验失败：%s" % str(tr.get("error", "")))
	var tables: Dictionary = tr["tables"]
	var v4t: Dictionary = {}
	for key in EconomyLoader.V4_TABLE_KEYS: v4t[key] = tables[key]
	var old_res: Dictionary = from_snapshot(snap, raw_registry, v4t)
	if not bool(old_res.get("ok", false)):
		return _v7_err("SNAPSHOT_VERSION_MISMATCH", "v4→v6 源快照未通过旧 from_snapshot_v4：%s" % str(old_res.get("error", "")))
	var old_session: RefCounted = old_res["session"]
	var ck: Dictionary = old_session._rules.clock_snapshot()
	if int(ck["year"]) != -770 or int(ck["month"]) != 1 or int(ck["day"]) != 1 or old_session._core._ledger.size() != 0:
		return _v7_err("SNAPSHOT_MIGRATION_NOT_ELIGIBLE", "v4→v6 迁移只允许旧经济账为空的纯 genesis（-770-01-01）")
	var rsnap: Dictionary = snap["rules"] as Dictionary
	var out: Dictionary = create_v6(rsnap["seed"], (rsnap["clock_config"] as Dictionary).duplicate(true), raw_registry, str(rsnap["nation_id"]), w3_tables_v6, {})
	if not bool(out.get("ok", false)):
		return _v7_err("MIGRATION_V4_TO_V6_FAILED", str(out.get("error", "v4→v6 迁移失败")))
	var candidate: Dictionary = (out["session"] as RefCounted).snapshot()
	var verified: Dictionary = from_snapshot_v6(candidate, raw_registry, tables)
	if not bool(verified.get("ok", false)):
		return _v7_err("MIGRATION_V4_TO_V6_FAILED", "v4→v6 候选未通过 v6 重演校验：%s" % str(verified.get("error", "")))
	return {"ok": true, "error": "", "code": "OK", "session": verified["session"]}


## v6 纯 genesis -> v7（仅时钟严格早于首个岁修规范阶段 Y0-02-01）。未来迁移语义不在此实现。
static func migrate_snapshot_v6_to_v7(snapshot: Variant, raw_registry: Dictionary, w3_tables_v7: Dictionary) -> Dictionary:
	if typeof(snapshot) != TYPE_DICTIONARY:
		return _v7_err("SNAPSHOT_VERSION_MISMATCH", "v6 快照必须为字典")
	var snap: Dictionary = snapshot as Dictionary
	if not EconomyCore._has_exact_keys(snap, ["w3_schema_version", "rules", "economy", "w3_extra"]) or not ValueUtils.is_integral(snap.get("w3_schema_version", null)) or int(snap["w3_schema_version"]) != 6:
		return _v7_err("SNAPSHOT_VERSION_MISMATCH", "v6→v7 只接受纯 w3_schema_version=6 且恰有 v6 容器的快照")
	if typeof(snap["rules"]) != TYPE_DICTIONARY or typeof(snap["economy"]) != TYPE_DICTIONARY or typeof(snap["w3_extra"]) != TYPE_DICTIONARY:
		return _v7_err("SNAPSHOT_VERSION_MISMATCH", "rules/economy/w3_extra 必须为字典")
	if typeof(raw_registry) != TYPE_DICTIONARY or typeof(w3_tables_v7) != TYPE_DICTIONARY:
		return _v7_err("SNAPSHOT_VERSION_MISMATCH", "raw_registry/w3_tables_v7 必须为字典")
	var tr: Dictionary = EconomyLoader.validate_tables_v7(w3_tables_v7)
	if not bool(tr.get("ok", false)):
		return _v7_err("W3_V7_TABLES_INVALID", "W3 v7 数据表校验失败：%s" % str(tr.get("error", "")))
	var tables: Dictionary = tr["tables"]
	var v6t: Dictionary = {}
	for key in EconomyLoader.V6_TABLE_KEYS: v6t[key] = tables[key]
	var v6_res: Dictionary = from_snapshot_v6(snap, raw_registry, v6t)
	if not bool(v6_res.get("ok", false)):
		return _v7_err("SNAPSHOT_VERSION_MISMATCH", "v6→v7 源快照未通过 from_snapshot_v6：%s" % str(v6_res.get("error", "")))
	var v6s: RefCounted = v6_res["session"]
	var ck: Dictionary = v6s._rules.clock_snapshot()
	var cutoff: int = Agronomy.abs_day(-770, 2, 1)
	var cur_abs: int = Agronomy.abs_day(int(ck["year"]), int(ck["month"]), int(ck["day"]))
	if cur_abs >= cutoff:
		return _v7_err("WATERWORKS_MIGRATION_NOT_ELIGIBLE", "v6→v7 迁移只允许尚未跨过首个岁修规范阶段（< -770-02-01）的快照")
	var rsnap: Dictionary = snap["rules"] as Dictionary
	var out: Dictionary = create_v7(rsnap["seed"], (rsnap["clock_config"] as Dictionary).duplicate(true), raw_registry, str(rsnap["nation_id"]), w3_tables_v7, {})
	if not bool(out.get("ok", false)):
		return _v7_err("MIGRATION_V6_TO_V7_FAILED", str(out.get("error", "v6→v7 迁移失败")))
	var fresh: RefCounted = out["session"]
	# 仅携带已在窗口前合法发生的 v6 旧账；v6 状态/账本原样保留，不重编号、不伪造。
	var candidate: Dictionary = {
		"w3_schema_version": 7,
		"rules": (snap["rules"] as Dictionary).duplicate(true),
		"economy": (snap["economy"] as Dictionary).duplicate(true),
		"w3_extra": {
			"v6": ((snap["w3_extra"] as Dictionary)["v6"] as Dictionary).duplicate(true),
			"waterworks_v1": fresh._water.snapshot_extra(),
		},
	}
	var migrated: Dictionary = from_snapshot_waterworks(candidate, raw_registry, tables)
	if not bool(migrated.get("ok", false)):
		return _v7_err("MIGRATION_V6_TO_V7_FAILED", "v6→v7 候选未通过 v7 重演校验：%s" % str(migrated.get("error", "")))
	return {"ok": true, "error": "", "code": "OK", "session": migrated["session"]}
