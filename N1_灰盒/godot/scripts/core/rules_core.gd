extends RefCounted
## N1 规则内核（W1 最小集）：时间、随机流、状态写入闸、审计。
## 模型/界面永远只拿到 get_view() 的副本，且不能调用本文件的写入方法。

const ValueUtils = preload("res://godot/scripts/core/value_utils.gd")
const GameClock = preload("res://godot/scripts/core/game_clock.gd")
const RngStreams = preload("res://godot/scripts/core/rng_streams.gd")
const StateStore = preload("res://godot/scripts/core/state_store.gd")
const DataCatalog = preload("res://godot/scripts/core/data_catalog.gd")

const SNAPSHOT_SCHEMA_VERSION := 1
const MAX_SEED := 2147483647

var _seed: int = 1
var _nation_id: String = ""
var _clock: GameClock
var _rng: RngStreams
var _store: StateStore
var _decision_log: Array = []


func _init() -> void:
	# 使用静态 create()/from_snapshot() 完成装配，不要直接 new 后使用。
	pass


static func create(seed_value: Variant, clock_config: Dictionary, raw_registry: Dictionary, nation_id: String = "") -> Dictionary:
	if not ValueUtils.is_integral(seed_value):
		return {"ok": false, "error": "seed 必须是整数"}
	var seed_v: int = int(seed_value)
	if seed_v < 0 or seed_v > MAX_SEED:
		return {"ok": false, "error": "seed 必须在 0..%d 之间" % MAX_SEED}
	var cfg_res: Dictionary = GameClock.validate_config(clock_config)
	if not bool(cfg_res.get("ok", false)):
		return {"ok": false, "error": str(cfg_res.get("error", "时钟配置错误"))}
	var reg_res: Dictionary = StateStore.normalize_registry(raw_registry)
	if not bool(reg_res.get("ok", false)):
		return {"ok": false, "error": str(reg_res.get("error", "状态注册表错误"))}
	if typeof(nation_id) != TYPE_STRING or nation_id.length() > 64:
		return {"ok": false, "error": "nation_id 必须是不超过 64 字符的字符串"}
	var core: RefCounted = load("res://godot/scripts/core/rules_core.gd").new()
	core._setup(seed_v, cfg_res, reg_res["registry"], nation_id)
	return {"ok": true, "error": "", "rules": core}


func _setup(seed_v: int, cfg_res: Dictionary, registry: Dictionary, nation_id: String) -> void:
	_seed = seed_v
	_nation_id = nation_id
	_clock = GameClock.new(int(cfg_res["start_year"]), int(cfg_res["end_year"]))
	_rng = RngStreams.new(seed_v)
	_store = StateStore.new(seed_v, nation_id, registry)
	_decision_log = []


func seed() -> int:
	return _seed


func nation_id() -> String:
	return _nation_id


func clock_snapshot() -> Dictionary:
	return _clock.snapshot()


func get_view() -> Dictionary:
	return {
		"seed": _seed,
		"nation_id": _nation_id,
		"clock": _clock.snapshot(),
		"resources": _store.get_state_copy()["resources"],
		"flags": _store.get_state_copy()["flags"],
		"effect_count": _store.get_ledger_copy().size(),
		"decision_count": _decision_log.size(),
	}


## 唯一领域值写入入口。tick 由规则内核权威填写，调用方不能伪造。
func apply_effect(effect: Dictionary) -> Dictionary:
	var raw: Dictionary = effect.duplicate(true)
	raw["tick"] = _clock.snapshot()
	return _store.apply_effect(raw)


func advance_clock_day() -> Dictionary:
	return _clock.advance_one_day()


func rng_int(domain: String, from_value: int, to_value: int) -> Dictionary:
	if from_value > to_value:
		return {"ok": false, "error": "from 不能大于 to"}
	var stream: RandomNumberGenerator = _rng.get_stream(domain)
	if stream == null:
		return {"ok": false, "error": "未知随机域：%s" % domain}
	return {"ok": true, "error": "", "value": stream.randi_range(from_value, to_value)}


func rng_float(domain: String) -> Dictionary:
	var stream: RandomNumberGenerator = _rng.get_stream(domain)
	if stream == null:
		return {"ok": false, "error": "未知随机域：%s" % domain}
	return {"ok": true, "error": "", "value": stream.randf()}


func record_decision(kind: String, source_id: String, summary: String, payload: Dictionary = {}) -> Dictionary:
	if kind.strip_edges().is_empty():
		return {"ok": false, "error": "决策 kind 不能为空"}
	if source_id.strip_edges().is_empty():
		return {"ok": false, "error": "决策 source_id 不能为空"}
	if summary.strip_edges().is_empty():
		return {"ok": false, "error": "决策 summary 不能为空"}
	var rec: Dictionary = {
		"seq": _decision_log.size() + 1,
		"kind": kind,
		"source_id": source_id,
		"summary": summary,
		"tick": _clock.snapshot(),
		"payload": payload.duplicate(true),
	}
	var check: Dictionary = DataCatalog.validate("decision_record", rec)
	if not bool(check.get("ok", false)):
		return {"ok": false, "error": "决策记录不符合 schema：" + "; ".join(check.get("errors", []))}
	_decision_log.append(rec)
	return {"ok": true, "error": "", "decision": rec.duplicate(true)}


func snapshot() -> Dictionary:
	return {
		"schema_version": SNAPSHOT_SCHEMA_VERSION,
		"seed": _seed,
		"clock_config": {"start_year": _clock.start_year, "end_year": _clock.end_year},
		"nation_id": _nation_id,
		"state": _store.get_state_copy(),
		"clock": _clock.snapshot(),
		"rng": _rng.snapshot(),
		"ledger": _store.get_ledger_copy(),
		"decisions": _decision_log.duplicate(true),
	}


static func _normalize_decision(raw: Dictionary) -> Dictionary:
	var out: Dictionary = raw.duplicate(true)
	if out.has("seq") and ValueUtils.is_integral(out["seq"]):
		out["seq"] = int(out["seq"])
	if typeof(out.get("tick", null)) == TYPE_DICTIONARY:
		var tick: Dictionary = out["tick"]
		for f in ["start_year", "end_year", "year", "month", "day", "days_elapsed"]:
			if tick.has(f) and typeof(tick[f]) == TYPE_FLOAT and ValueUtils.is_integral(tick[f]):
				tick[f] = int(tick[f])
		out["tick"] = tick
	return out


## 从存档快照恢复。所有字段/类型/schema/连续性都校验；失败不返回半成品。
static func from_snapshot(data: Dictionary, raw_registry: Dictionary) -> Dictionary:
	if typeof(data) != TYPE_DICTIONARY:
		return {"ok": false, "error": "存档快照必须是字典"}
	for key in ["schema_version", "seed", "clock_config", "nation_id", "state", "clock", "rng", "ledger", "decisions"]:
		if not data.has(key):
			return {"ok": false, "error": "存档快照缺少字段：%s" % key}
	if not ValueUtils.is_integral(data["schema_version"]) or int(data["schema_version"]) != SNAPSHOT_SCHEMA_VERSION:
		return {"ok": false, "error": "存档 schema_version 不支持"}
	if typeof(data["clock_config"]) != TYPE_DICTIONARY:
		return {"ok": false, "error": "clock_config 必须是字典"}
	if typeof(data["nation_id"]) != TYPE_STRING:
		return {"ok": false, "error": "nation_id 必须是字符串"}
	if typeof(data["state"]) != TYPE_DICTIONARY:
		return {"ok": false, "error": "state 必须是字典"}
	if typeof(data["clock"]) != TYPE_DICTIONARY:
		return {"ok": false, "error": "clock 必须是字典"}
	if typeof(data["rng"]) != TYPE_DICTIONARY:
		return {"ok": false, "error": "rng 必须是字典"}
	if typeof(data["ledger"]) != TYPE_ARRAY:
		return {"ok": false, "error": "ledger 必须是数组"}
	if typeof(data["decisions"]) != TYPE_ARRAY:
		return {"ok": false, "error": "decisions 必须是数组"}

	var created: Dictionary = create(data["seed"], data["clock_config"], raw_registry, str(data["nation_id"]))
	if not bool(created.get("ok", false)):
		return {"ok": false, "error": str(created.get("error", "创建运行失败"))}
	var core: RefCounted = created["rules"]

	# 数据契约校验（JSON 读回后整值 float 也由 schema 校验器接受）。
	var state_check: Dictionary = DataCatalog.validate("state", data["state"])
	if not bool(state_check.get("ok", false)):
		return {"ok": false, "error": "state schema 校验失败：" + "; ".join(state_check.get("errors", []))}
	for i in range((data["ledger"] as Array).size()):
		var raw_entry: Variant = (data["ledger"] as Array)[i]
		if typeof(raw_entry) != TYPE_DICTIONARY:
			return {"ok": false, "error": "ledger[%d] 必须是字典" % i}
		var ledger_check: Dictionary = DataCatalog.validate("effect_record", raw_entry)
		if not bool(ledger_check.get("ok", false)):
			return {"ok": false, "error": "ledger[%d] schema 校验失败：%s" % [i, "; ".join(ledger_check.get("errors", []))]}

	var restored_state: Dictionary = core._store.restore_state(data["state"], data["ledger"])
	if not bool(restored_state.get("ok", false)):
		return restored_state
	var restored_clock: Dictionary = core._clock.restore(data["clock"])
	if not bool(restored_clock.get("ok", false)):
		return restored_clock
	var restored_rng: Dictionary = core._rng.restore(data["rng"])
	if not bool(restored_rng.get("ok", false)):
		return restored_rng

	var decisions: Array = []
	for i in range((data["decisions"] as Array).size()):
		var raw_dec: Variant = (data["decisions"] as Array)[i]
		if typeof(raw_dec) != TYPE_DICTIONARY:
			return {"ok": false, "error": "decisions[%d] 必须是字典" % i}
		var dec_check: Dictionary = DataCatalog.validate("decision_record", raw_dec)
		if not bool(dec_check.get("ok", false)):
			return {"ok": false, "error": "decisions[%d] schema 校验失败：%s" % [i, "; ".join(dec_check.get("errors", []))]}
		var dec: Dictionary = _normalize_decision(raw_dec)
		if int(dec["seq"]) != i + 1:
			return {"ok": false, "error": "decisions[%d].seq 不连续" % i}
		decisions.append(dec)
	core._decision_log = decisions
	return {"ok": true, "error": "", "rules": core}
