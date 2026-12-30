extends RefCounted
## W4-01（赋役）会话门面：在 W3 v8 会话之上叠加财政（FiscalV1）容器、W4 幂等与日推进自动阶段。
## 不修改任何既有 W3 文件；只读调用 W3 v8 会话与桥。W4 快照 = {w4_schema_version:1, w3:<W3 v8>, w4_extra:<7 键>}。
## 幂等键 = kind + ":" + client_key；日推进/自动阶段通过 fiscal 容器原地推进。

const W3V8Bridge = preload("res://godot/scripts/economy/w3_v8_bridge.gd")
const EconomyLoader = preload("res://godot/scripts/economy/economy_loader.gd")
const FiscalV1 = preload("res://godot/scripts/economy/fiscal_v1.gd")
const W4Bridge = preload("res://godot/scripts/economy/w4_bridge.gd")
const ValueUtils = preload("res://godot/scripts/core/value_utils.gd")
const GranaryV4 = preload("res://godot/scripts/economy/granary_v4.gd")

const W4_SCHEMA_VERSION := 1
const W4_KINDS_V1: Array = ["tax_policy_set", "tax_waiver_apply", "tax_defer_apply"]
## M2 模块扩展入口（lead 建立）：模块（官员/预算/后续 S09/S10）的自动结算对 W4 财政容器的
## 机械改动必须经 w4_ext 写入 journal 以便 from_snapshot_w4 逐条重演；扩展函数必须是
## (fiscal_state, params, region_ids, clock, args) 的确定性函数，策略判断由调用方在 args 中给全。
const W4_EXT_MODULES: Dictionary = {
	"officials": "res://godot/scripts/w4/w4_official_effect.gd",
	"budget": "res://godot/scripts/w4/w4_budget_min.gd",
	"works": "res://godot/scripts/w4/w4_works_min.gd",
	"market": "res://godot/scripts/w4/w4_market_min.gd",
	"destiny": "res://godot/scripts/w4/w4_destiny_effect.gd",
}

const _W4_SNAPSHOT_KEYS: Array = ["w4_schema_version", "w3", "w4_extra"]
const _W3_SNAPSHOT_KEYS: Array = ["w3_schema_version", "rules", "economy", "w3_extra"]
const _W3_EXTRA_KEYS: Array = ["v6", "waterworks_v1", "bridge_v1"]
const _W4_EXTRA_KEYS: Array = ["base_w3_hash", "tables_hash", "containers", "rng", "day_closed", "journal", "idempotency"]
const _CONTAINER_KEYS: Array = ["fiscal_v1"]
const _JOURNAL_KEYS: Array = ["seq", "op", "kind", "payload", "result"]
const _IDEM_KEYS: Array = ["seq", "digest", "result"]

var _w3: RefCounted = null
var _w4_extra: Dictionary = {}
var _w4_tables: Dictionary = {}
var _params: Dictionary = {}
var _initial: Dictionary = {}
var _region_ids: Array = []
var _raw_registry: Dictionary = {}
var _nation_id: String = ""
var _w3_tables: Dictionary = {}
var _initial_args: Dictionary = {}
var _seed_value: int = 0
var _clock_config: Dictionary = {}


static func _ferr(code: String, message: String) -> Dictionary:
	return {"ok": false, "code": code, "message": message, "error": code + "：" + message}


static func _keys_match(d: Dictionary, keys: Array) -> bool:
	if d.size() != keys.size():
		return false
	for k in keys:
		if not d.has(k):
			return false
	return true


static func _compute_base_w3_hash(w3_snap: Dictionary) -> String:
	return EconomyLoader._sha256(EconomyLoader.canonical_text({
		"w3_table_hash": w3_snap["economy"]["table_hash"],
		"v6_tables_hash": w3_snap["w3_extra"]["v6"]["tables_hash"],
		"waterworks_tables_hash": w3_snap["w3_extra"]["waterworks_v1"]["tables_hash"],
		"bridge_v1": w3_snap["w3_extra"]["bridge_v1"],
	}))


## 计算 tables_hash 的纯函数形态：供 from_snapshot_w4（静态上下文）与实例方法共用。
static func _compute_tables_hash_of(w4_tables: Dictionary, w4_extra: Dictionary) -> String:
	var initial: Dictionary = w4_tables["w4_initial_treasury"]
	return EconomyLoader._sha256(EconomyLoader.canonical_text({
		"w4_tables_sorted": w4_tables,
		"containers_sorted_by_version": {"1": w4_extra["containers"]["fiscal_v1"]},
		"journal": w4_extra["journal"],
		"idempotency": w4_extra["idempotency"],
		"day_closed": w4_extra["day_closed"],
		"rng": w4_extra["rng"],
		"base_w3_hash": w4_extra["base_w3_hash"],
		"fixtures": {"w4_initial_treasury": {"table_id": str(initial["table_id"]), "schema_version": int(initial["schema_version"])}},
	}))


func _compute_tables_hash() -> String:
	return _compute_tables_hash_of(_w4_tables, _w4_extra)


func _refresh_hashes() -> void:
	_w4_extra["base_w3_hash"] = _compute_base_w3_hash(_w3.snapshot())
	_w4_extra["tables_hash"] = _compute_tables_hash()


static func create_w4(seed_value, clock_config: Dictionary, raw_registry: Dictionary, nation_id: String, w3_tables_v7: Dictionary, w4_tables_raw: Dictionary, initial_args: Dictionary = {}) -> Dictionary:
	var vt: Dictionary = W4Bridge.validate_w4_tables(w4_tables_raw)
	if not vt.get("ok", false):
		return {"ok": false, "code": "W4_TABLES_INVALID", "message": str(vt.get("message", vt.get("error", ""))), "error": str(vt.get("error", vt.get("message", "")))}
	var rids: Dictionary = W4Bridge.region_ids_from_tables(w3_tables_v7)
	if not rids.get("ok", false):
		return {"ok": false, "code": "W4_INVALID_PAYLOAD", "message": str(rids.get("message", rids.get("error", ""))), "error": str(rids.get("error", rids.get("message", "")))}
	var made: Dictionary = W3V8Bridge.create_v8_session(seed_value, clock_config, raw_registry, nation_id, w3_tables_v7, initial_args)
	if not made.get("ok", false):
		return {"ok": false, "code": "W4_INVALID_PAYLOAD", "message": str(made.get("error", made.get("message", ""))), "error": str(made.get("error", made.get("message", "")))}

	var s: RefCounted = load("res://godot/scripts/economy/w4_session.gd").new()
	s._w3 = made["session"]
	s._raw_registry = raw_registry
	s._nation_id = nation_id
	s._w3_tables = w3_tables_v7
	s._initial_args = initial_args
	s._seed_value = int(seed_value)
	s._clock_config = clock_config
	s._w4_tables = w4_tables_raw.duplicate(true)
	s._params = (s._w4_tables["w4_fiscal_params"] as Dictionary).duplicate(true)
	# 契约 §5「快照数值归一化不得把 int 变成 float」：Godot JSON 把整数面值解析成 float（200→200.0），
	# 这里把 POLICY_KEYS 里的标量（非数组）归一为 int，使 build_initial_state 存入 policy 的
	# land_rent_bp / collection_cost_bp 等为 int（符合 schema 的 integer 类型），
	# 与 from_snapshot 恢复路径的 _deep_intify 归一化结果一致；busy_months / corvee_months 两数组在
	# build_initial_state 内已逐项 int 化，无需在此处理。
	for _pk in FiscalV1.POLICY_KEYS:
		if typeof(s._params.get(_pk)) != TYPE_ARRAY and ValueUtils.is_integral(s._params.get(_pk)):
			s._params[_pk] = int(s._params[_pk])
	s._initial = (s._w4_tables["w4_initial_treasury"] as Dictionary).duplicate(true)
	s._region_ids = (rids["region_ids"] as Array).duplicate()

	var ck: Dictionary = s._w3.clock_snapshot()
	if int(ck.get("year", 0)) != -770 or int(ck.get("month", 0)) != 1 or int(ck.get("day", 0)) != 1:
		return _ferr("W4_INVALID_DATE", "W4-01 仅在 -770/1/1 创世；当前 " + str(int(ck.get("year", 0))) + "/" + str(int(ck.get("month", 0))) + "/" + str(int(ck.get("day", 0))))

	var fiscal: Dictionary = FiscalV1.build_initial_state(s._params, s._initial, s._region_ids)
	s._w4_extra = {
		"base_w3_hash": "",
		"tables_hash": "",
		"containers": {"fiscal_v1": fiscal},
		"rng": {"version": 1, "streams": {}},
		"day_closed": false,
		"journal": [],
		"idempotency": {},
	}
	s._w4_extra["base_w3_hash"] = _compute_base_w3_hash(s._w3.snapshot())

	var proj: Dictionary = W4Bridge.projections(s._w3._core._state, s._region_ids)
	var rc: Dictionary = FiscalV1.corvee_lock_year(fiscal, proj, int(ck["year"]), s._region_ids, ck)
	if not rc.get("ok", false):
		return _ferr("W4_NOT_INITIALIZED", str(rc.get("message", rc.get("error", ""))))
	var vc: Dictionary = FiscalV1.validate_container(fiscal, s._params, s._region_ids)
	if not vc.get("ok", false):
		return _ferr("W4_NOT_INITIALIZED", str(vc.get("message", vc.get("error", ""))))

	s._w4_extra["tables_hash"] = s._compute_tables_hash()
	return {"ok": true, "code": "OK", "message": "", "error": "", "session": s}


static func from_snapshot_w4(snapshot, raw_registry: Dictionary, nation_id: String, w3_tables_v7: Dictionary, w4_tables_raw: Dictionary) -> Dictionary:
	# 步骤 1：外层结构 / 版本
	if typeof(snapshot) != TYPE_DICTIONARY:
		return _ferr("W4_SNAPSHOT_VERSION_MISMATCH", "snapshot 必须为 Dictionary")
	if not _keys_match(snapshot, _W4_SNAPSHOT_KEYS):
		return _ferr("W4_SNAPSHOT_VERSION_MISMATCH", "W4 顶层键必须精确为 " + str(_W4_SNAPSHOT_KEYS))
	if int(snapshot.get("w4_schema_version", -1)) != W4_SCHEMA_VERSION:
		return _ferr("W4_SNAPSHOT_VERSION_MISMATCH", "w4_schema_version 必须为 " + str(W4_SCHEMA_VERSION))
	var w3: Dictionary = snapshot["w3"]
	if typeof(w3) != TYPE_DICTIONARY or not _keys_match(w3, _W3_SNAPSHOT_KEYS):
		return _ferr("W4_SNAPSHOT_VERSION_MISMATCH", "w3 键必须精确为 " + str(_W3_SNAPSHOT_KEYS))
	if int(w3.get("w3_schema_version", -1)) != 8:
		return _ferr("W4_SNAPSHOT_VERSION_MISMATCH", "w3_schema_version 必须为 8")
	var w3_extra: Dictionary = w3["w3_extra"]
	if typeof(w3_extra) != TYPE_DICTIONARY or not _keys_match(w3_extra, _W3_EXTRA_KEYS):
		return _ferr("W4_SNAPSHOT_VERSION_MISMATCH", "w3_extra 键必须精确为 " + str(_W3_EXTRA_KEYS))
	var w4_extra: Dictionary = snapshot["w4_extra"]
	if typeof(w4_extra) != TYPE_DICTIONARY or not _keys_match(w4_extra, _W4_EXTRA_KEYS):
		return _ferr("W4_SNAPSHOT_VERSION_MISMATCH", "w4_extra 键必须精确为 " + str(_W4_EXTRA_KEYS))
	if not _keys_match(w4_extra["containers"], _CONTAINER_KEYS):
		return _ferr("W4_SNAPSHOT_VERSION_MISMATCH", "containers 键必须精确为 " + str(_CONTAINER_KEYS))

	# 步骤 2：w4_extra 类型
	var rng: Dictionary = w4_extra["rng"]
	if typeof(rng) != TYPE_DICTIONARY or int(rng.get("version", -1)) != 1 or typeof(rng.get("streams")) != TYPE_DICTIONARY:
		return _ferr("W4_SNAPSHOT_INTEGRITY", "rng 必须为 {version:1, streams:{}}")
	if typeof(w4_extra["day_closed"]) != TYPE_BOOL:
		return _ferr("W4_SNAPSHOT_INTEGRITY", "day_closed 必须为 bool")
	if typeof(w4_extra["journal"]) != TYPE_ARRAY:
		return _ferr("W4_SNAPSHOT_INTEGRITY", "journal 必须为 Array")
	if typeof(w4_extra["idempotency"]) != TYPE_DICTIONARY:
		return _ferr("W4_SNAPSHOT_INTEGRITY", "idempotency 必须为 Dictionary")
	if typeof(w4_extra["base_w3_hash"]) != TYPE_STRING or typeof(w4_extra["tables_hash"]) != TYPE_STRING:
		return _ferr("W4_SNAPSHOT_INTEGRITY", "base_w3_hash/tables_hash 必须为 String")
	if typeof(w4_extra["containers"]["fiscal_v1"]) != TYPE_DICTIONARY:
		return _ferr("W4_SNAPSHOT_INTEGRITY", "fiscal_v1 容器必须为 Dictionary")

	# 步骤 3：w4 表 / region_ids / rules 结构
	var vt: Dictionary = W4Bridge.validate_w4_tables(w4_tables_raw)
	if not vt.get("ok", false):
		return {"ok": false, "code": "W4_TABLES_INVALID", "message": str(vt.get("message", vt.get("error", ""))), "error": str(vt.get("error", vt.get("message", "")))}
	var rids: Dictionary = W4Bridge.region_ids_from_tables(w3_tables_v7)
	if not rids.get("ok", false):
		return _ferr("W4_SNAPSHOT_INTEGRITY", str(rids.get("message", rids.get("error", ""))))
	var rules: Dictionary = w3["rules"]
	if typeof(rules) != TYPE_DICTIONARY or not (typeof(rules.get("seed")) == TYPE_INT or typeof(rules.get("seed")) == TYPE_FLOAT):
		return _ferr("W4_SNAPSHOT_INTEGRITY", "rules.seed 缺失或非数值")
	if typeof(rules.get("clock_config")) != TYPE_DICTIONARY:
		return _ferr("W4_SNAPSHOT_INTEGRITY", "rules.clock_config 缺失")
	if not rules.get("clock_config").has("start_year") or not rules.get("clock_config").has("end_year"):
		return _ferr("W4_SNAPSHOT_INTEGRITY", "rules.clock_config 缺少 start_year/end_year")
	if not rules.has("nation_id"):
		return _ferr("W4_SNAPSHOT_INTEGRITY", "rules.nation_id 缺失")
	if str(rules["nation_id"]) != nation_id:
		return _ferr("W4_SNAPSHOT_INTEGRITY", "rules.nation_id 与 from_snapshot 参数不一致")
	if typeof(w3.get("economy")) != TYPE_DICTIONARY:
		return _ferr("W4_SNAPSHOT_INTEGRITY", "w3.economy 缺失")

	# fiscal 容器校验（依赖步骤 3 的 params/region_ids）
	var vc: Dictionary = FiscalV1.validate_container(w4_extra["containers"]["fiscal_v1"], vt["params"], rids["region_ids"])
	if not vc.get("ok", false):
		return _ferr("W4_SNAPSHOT_INTEGRITY", str(vc.get("message", vc.get("error", ""))))

	# 步骤 4：桥结构校验
	var bv: Dictionary = W3V8Bridge.validate_bridge_v1(w3["economy"], w3["w3_extra"]["bridge_v1"], rules["clock"])
	if not bv.get("ok", false):
		return _ferr("W4_SNAPSHOT_INTEGRITY", str(bv.get("message", bv.get("error", ""))))

	# 步骤 5：哈希重算比对
	if _compute_base_w3_hash(w3) != str(w4_extra["base_w3_hash"]):
		return _ferr("W4_SNAPSHOT_INTEGRITY", "base_w3_hash 不一致")
	if _compute_tables_hash_of(w4_tables_raw, w4_extra) != str(w4_extra["tables_hash"]):
		return _ferr("W4_SNAPSHOT_INTEGRITY", "tables_hash 不一致")

	# 步骤 6：journal 规范
	var journal: Array = w4_extra["journal"]
	for i in range(journal.size()):
		var e: Dictionary = journal[i]
		if typeof(e) != TYPE_DICTIONARY or not _keys_match(e, _JOURNAL_KEYS):
			return _ferr("W4_SNAPSHOT_INTEGRITY", "journal[%d] 键不规范" % i)
		if int(e.get("seq", -1)) != i + 1:
			return _ferr("W4_SNAPSHOT_INTEGRITY", "journal[%d] seq 必须为 %d" % [i, i + 1])
		var op: String = str(e["op"])
		if not ["run_day", "w3_request", "w4_request", "w4_ext"].has(op):
			return _ferr("W4_SNAPSHOT_INTEGRITY", "journal[%d] op 非法" % i)
		match op:
			"run_day":
				if str(e["kind"]) != "run_day":
					return _ferr("W4_SNAPSHOT_INTEGRITY", "journal[%d] run_day kind 非法" % i)
				if typeof(e["payload"]) != TYPE_DICTIONARY or not _keys_match(e["payload"], ["n"]) or int(e["payload"]["n"]) != 1:
					return _ferr("W4_SNAPSHOT_INTEGRITY", "journal[%d] run_day payload 必须为 {n:1}" % i)
			"w3_request":
				if typeof(e["kind"]) != TYPE_STRING or str(e["kind"]) == "":
					return _ferr("W4_SNAPSHOT_INTEGRITY", "journal[%d] w3_request kind 非法" % i)
				if typeof(e["payload"]) != TYPE_DICTIONARY:
					return _ferr("W4_SNAPSHOT_INTEGRITY", "journal[%d] w3_request payload 必须为 Dictionary" % i)
			"w4_request":
				if typeof(e["kind"]) != TYPE_STRING or not W4_KINDS_V1.has(str(e["kind"])):
					return _ferr("W4_SNAPSHOT_INTEGRITY", "journal[%d] w4_request kind 非法" % i)
				if typeof(e["payload"]) != TYPE_DICTIONARY or not e["payload"].has("client_key"):
					return _ferr("W4_SNAPSHOT_INTEGRITY", "journal[%d] w4_request payload 缺少 client_key" % i)
			"w4_ext":
				if typeof(e["kind"]) != TYPE_STRING or not W4_EXT_MODULES.has(str(e["kind"])):
					return _ferr("W4_SNAPSHOT_INTEGRITY", "journal[%d] w4_ext module 非法" % i)
				if typeof(e["payload"]) != TYPE_DICTIONARY or not _keys_match(e["payload"], ["kind", "args"]):
					return _ferr("W4_SNAPSHOT_INTEGRITY", "journal[%d] w4_ext payload 必须为 {kind,args}" % i)
				if typeof(e["payload"]["kind"]) != TYPE_STRING or str(e["payload"]["kind"]) == "":
					return _ferr("W4_SNAPSHOT_INTEGRITY", "journal[%d] w4_ext kind 非法" % i)
				if typeof(e["payload"]["args"]) != TYPE_DICTIONARY:
					return _ferr("W4_SNAPSHOT_INTEGRITY", "journal[%d] w4_ext args 必须为 Dictionary" % i)
		if typeof(e["result"]) != TYPE_DICTIONARY or e["result"].get("ok", false) != true:
			return _ferr("W4_SNAPSHOT_INTEGRITY", "journal[%d] result 必须为 ok:true 的 Dictionary" % i)

	# 步骤 7：idempotency 一致
	var idem: Dictionary = w4_extra["idempotency"]
	for k in idem.keys():
		var entry: Dictionary = idem[k]
		if typeof(entry) != TYPE_DICTIONARY or not _keys_match(entry, _IDEM_KEYS):
			return _ferr("W4_SNAPSHOT_INTEGRITY", "idempotency[%s] 键不规范" % str(k))
		var found: int = -1
		for i in range(journal.size()):
			var je: Dictionary = journal[i]
			if str(je["op"]) == "w4_request" and str(je["kind"]) + ":" + str(je["payload"]["client_key"]) == str(k):
				found = i
				break
		if found == -1:
			return _ferr("W4_SNAPSHOT_INTEGRITY", "idempotency[%s] 无对应 journal 条目" % str(k))
		var je: Dictionary = journal[found]
		if int(entry["seq"]) != int(je["seq"]):
			return _ferr("W4_SNAPSHOT_INTEGRITY", "idempotency[%s] seq 与 journal 不一致" % str(k))
		if str(entry["digest"]) != EconomyLoader._sha256(EconomyLoader.canonical_text(je["payload"])):
			return _ferr("W4_SNAPSHOT_INTEGRITY", "idempotency[%s] digest 与 payload 不一致" % str(k))
		if EconomyLoader.canonical_text(entry["result"]) != EconomyLoader.canonical_text(je["result"]):
			return _ferr("W4_SNAPSHOT_INTEGRITY", "idempotency[%s] result 与 journal 不一致" % str(k))
	for i in range(journal.size()):
		var je: Dictionary = journal[i]
		if str(je["op"]) == "w4_request":
			var ckey: String = str(je["kind"]) + ":" + str(je["payload"]["client_key"])
			if not idem.has(ckey):
				return _ferr("W4_SNAPSHOT_INTEGRITY", "journal[%d] w4_request 缺少 idempotency 条目" % i)

	# 步骤 8：重演
	var made: Dictionary = create_w4(int(rules["seed"]), rules["clock_config"], raw_registry, nation_id, w3_tables_v7, w4_tables_raw)
	if not made.get("ok", false):
		return made
	var s: RefCounted = made["session"]
	for i in range(journal.size()):
		var e: Dictionary = journal[i]
		var r: Dictionary
		match str(e["op"]):
			"run_day":
				r = s.run_day()
			"w3_request":
				r = s.w3_request(str(e["kind"]), (e["payload"] as Dictionary).duplicate(true))
			"w4_request":
				r = s.w4_request(str(e["kind"]), (e["payload"] as Dictionary).duplicate(true))
			"w4_ext":
				r = s.w4_ext(str(e["kind"]), str(e["payload"]["kind"]), (e["payload"]["args"] as Dictionary).duplicate(true))
		if not r.get("ok", false):
			return _ferr("W4_SNAPSHOT_INTEGRITY", "journal 第 %d 条重演失败：%s" % [i + 1, str(r.get("error", r.get("message", "")))])
		if EconomyLoader.canonical_text(r) != EconomyLoader.canonical_text(e["result"]):
			return _ferr("W4_SNAPSHOT_INTEGRITY", "journal 第 %d 条重演结果不一致" % (i + 1))
		if s._w4_extra["journal"].size() != i + 1:
			return _ferr("W4_SNAPSHOT_INTEGRITY", "journal 第 %d 条重演后长度不符" % (i + 1))

	# 步骤 9：最终快照全等
	if EconomyLoader.canonical_text(s.w4_snapshot()) != EconomyLoader.canonical_text(snapshot):
		return _ferr("W4_SNAPSHOT_INTEGRITY", "w4_snapshot 与输入快照不一致")
	return {"ok": true, "code": "OK", "message": "", "error": "", "session": s}


func _fiscal() -> Dictionary:
	return _w4_extra["containers"]["fiscal_v1"]


func _save_ckpt() -> Dictionary:
	return {
		"core": _w3._core.checkpoint(),
		"v6": _w3._v6.checkpoint(),
		"water": _w3._water.checkpoint(),
		"rules": _w3._rules.snapshot(),
		"bridge_v1": _w3._bridge.snapshot_bridge_v1(),
		"w4_extra": _w4_extra.duplicate(true),
	}


func _restore_ckpt(ck: Dictionary) -> Dictionary:
	var cr: Dictionary = _w3._core.restore_checkpoint(ck["core"])
	if not cr.get("ok", false):
		return {"ok": false, "message": "core:" + str(cr.get("error", ""))}
	_w3._v6.restore_checkpoint(ck["v6"])
	_w3._water.restore_checkpoint(ck["water"])
	var rr: Dictionary = _w3._rules.restore_checkpoint(ck["rules"])
	if not rr.get("ok", false):
		return {"ok": false, "message": "rules:" + str(rr.get("error", ""))}
	_w3._bridge._bridge_v1 = (ck["bridge_v1"] as Dictionary).duplicate(true)
	_w4_extra = (ck["w4_extra"] as Dictionary).duplicate(true)
	return {"ok": true, "message": ""}


func run_day() -> Dictionary:
	var ck: Dictionary = _save_ckpt()
	var before: Dictionary = _w3.clock_snapshot()
	var r3: Dictionary = _w3.run_day()
	if not r3.get("ok", false):
		_restore_ckpt(ck)
		return {"ok": false, "code": "W3_RUN_DAY_FAILED", "message": str(r3.get("error", r3.get("message", ""))), "error": str(r3.get("error", r3.get("message", ""))), "facts": [], "clock": _w3.clock_snapshot()}
	var D: Dictionary = _w3.clock_snapshot()
	if bool(_w4_extra["day_closed"]) and int(D["month"]) == 1 and int(D["day"]) == 1:
		_w4_extra["day_closed"] = false

	var fiscal: Dictionary = _fiscal()
	var proj: Dictionary = W4Bridge.projections(_w3._core._state, _region_ids)
	if int(D["month"]) == 1 and int(D["day"]) == 1:
		var rc: Dictionary = FiscalV1.corvee_lock_year(fiscal, proj, int(D["year"]), _region_ids, D)
		if not rc.get("ok", false):
			_restore_ckpt(ck)
			return {"ok": false, "code": str(rc.get("code", "W4_NOT_INITIALIZED")), "message": str(rc.get("message", "")), "error": str(rc.get("error", "")), "facts": [], "clock": _w3.clock_snapshot()}
	if int(D["day"]) == int(_params["collection_day"]):
		var rtax: Dictionary = FiscalV1.auto_tax_stage(fiscal, _params, proj, D, _region_ids)
		if not rtax.get("ok", false):
			_restore_ckpt(ck)
			return {"ok": false, "code": str(rtax.get("code", "W4_AUTOMATIC_STAGE_FAILED")), "message": str(rtax.get("message", "")), "error": str(rtax.get("error", "")), "facts": [], "clock": _w3.clock_snapshot()}
	if int(D["month"]) == 12 and int(D["day"]) == 30:
		_w4_extra["day_closed"] = true

	var result: Dictionary = {"ok": true, "code": "OK", "message": "", "error": "", "day": D.duplicate(true), "settled_day": before.duplicate(true), "clock": D.duplicate(true)}
	_w4_extra["journal"].append({"seq": _w4_extra["journal"].size() + 1, "op": "run_day", "kind": "run_day", "payload": {"n": 1}, "result": result.duplicate(true)})
	_refresh_hashes()
	return result


func run_days(n) -> Dictionary:
	if not ValueUtils.is_integral(n) or int(n) < 0:
		return {"ok": false, "code": "W4_VALUE_OUT_OF_RANGE", "message": "n 必须为非负整数", "error": "W4_VALUE_OUT_OF_RANGE：n 必须为非负整数", "facts": []}
	for i in range(int(n)):
		var r: Dictionary = run_day()
		if not r.get("ok", false):
			return {"ok": false, "code": str(r.get("code", "W3_RUN_DAY_FAILED")), "message": str(r.get("message", "")), "error": str(r.get("error", "")), "days_run": i, "clock": _w3.clock_snapshot()}
	return {"ok": true, "code": "OK", "message": "", "error": "", "days_run": int(n), "clock": _w3.clock_snapshot()}


func w3_request(kind, payload) -> Dictionary:
	if typeof(kind) != TYPE_STRING or str(kind) == "":
		return {"ok": false, "code": "W4_INVALID_PAYLOAD", "message": "kind 必须为非空字符串", "error": "W4_INVALID_PAYLOAD：kind 必须为非空字符串", "facts": []}
	if typeof(payload) != TYPE_DICTIONARY:
		return {"ok": false, "code": "W4_INVALID_PAYLOAD", "message": "payload 必须为 Dictionary", "error": "W4_INVALID_PAYLOAD：payload 必须为 Dictionary", "facts": []}
	if payload.has("kind") and str(payload["kind"]) != str(kind):
		return {"ok": false, "code": "W4_INVALID_PAYLOAD", "message": "payload.kind 与 kind 参数不一致", "error": "W4_INVALID_PAYLOAD：payload.kind 与 kind 参数不一致", "facts": []}
	if bool(_w4_extra["day_closed"]) and str(kind) != "harvest":
		return {"ok": false, "code": "W4_DAY_CLOSED", "message": "12/30 封账中，仅允许 W3 harvest 请求", "error": "W4_DAY_CLOSED：12/30 封账中，仅允许 W3 harvest 请求", "facts": []}

	var ck: Dictionary = _save_ckpt()
	var before_w3: String = EconomyLoader.canonical_text(_w3.snapshot())
	var before_fis: String = EconomyLoader.canonical_text(_w4_extra["containers"])

	var txn: Dictionary = payload.duplicate(true)
	txn["kind"] = kind
	var res: Dictionary = _w3.economy_request(txn)
	if not res.get("ok", false):
		_restore_ckpt(ck)
		return {"ok": false, "code": str(res.get("code", "W3_REQUEST_FAILED")), "message": str(res.get("message", res.get("error", ""))), "error": str(res.get("error", res.get("message", ""))), "facts": []}

	if str(kind) == "harvest":
		var D: Dictionary = _w3.clock_snapshot()
		var fiscal: Dictionary = _fiscal()
		var facts: Array = res.get("facts", [])
		for f in facts:
			if typeof(f) != TYPE_DICTIONARY:
				continue
			if str(f.get("kind", "")) != "harvest_yield":
				continue
			if str(f.get("output_kind", "")) != "grain":
				continue
			if str(f.get("inventory_posting_status", "")) != "POSTED_W3_04_GRANARY":
				continue
			if not W3V8Bridge.GRAIN_CROP_IDS.has(str(f.get("crop_id", ""))):
				continue
			var rid: String = str(f["region_id"])
			var gen_avail = W4Bridge.general_available_he(_w3._core, rid)
			var hr: Dictionary = FiscalV1.on_harvest_yield(fiscal, _params, f, {
				"general_available_he": gen_avail,
				"withdraw": Callable(self, "_bridge_withdraw"),
				"clock": D,
				"rent_year": int(D["year"]),
			})
			if not hr.get("ok", false):
				var rrb: Dictionary = _restore_ckpt(ck)
				if not rrb.get("ok", false):
					return {"ok": false, "code": "W4_ROLLBACK_FAILED", "message": str(rrb.get("message", "")), "error": "W4_ROLLBACK_FAILED：" + str(rrb.get("message", "")), "facts": []}
				return {"ok": false, "code": str(hr.get("code", "W4_RENT_BRIDGE_REJECTED")), "message": str(hr.get("message", "")), "error": str(hr.get("error", "")), "facts": []}

	var changed: bool = EconomyLoader.canonical_text(_w3.snapshot()) != before_w3 or EconomyLoader.canonical_text(_w4_extra["containers"]) != before_fis
	if changed:
		_w4_extra["journal"].append({"seq": _w4_extra["journal"].size() + 1, "op": "w3_request", "kind": kind, "payload": payload.duplicate(true), "result": res.duplicate(true)})
		_refresh_hashes()
	return res


func w4_request(kind, payload) -> Dictionary:
	if typeof(kind) != TYPE_STRING or not W4_KINDS_V1.has(str(kind)):
		return {"ok": false, "code": "W4_INVALID_KIND", "message": "W4-01 仅支持: " + str(W4_KINDS_V1), "error": "W4_INVALID_KIND：W4-01 仅支持: " + str(W4_KINDS_V1)}
	if typeof(payload) != TYPE_DICTIONARY or typeof(payload.get("client_key")) != TYPE_STRING or str(payload["client_key"]).strip_edges() == "":
		return {"ok": false, "code": "W4_INVALID_PAYLOAD", "message": "client_key 必须为非空字符串", "error": "W4_INVALID_PAYLOAD：client_key 必须为非空字符串"}

	var ckey: String = str(kind) + ":" + str(payload["client_key"])
	var digest: String = EconomyLoader._sha256(EconomyLoader.canonical_text(payload))
	if _w4_extra["idempotency"].has(ckey):
		var entry: Dictionary = _w4_extra["idempotency"][ckey]
		if str(entry["digest"]) == digest:
			return (entry["result"] as Dictionary).duplicate(true)
		return {"ok": false, "code": "W4_DUPLICATE_REQUEST", "message": "相同 client_key 不同 payload", "error": "W4_DUPLICATE_REQUEST：相同 client_key 不同 payload"}
	if bool(_w4_extra["day_closed"]):
		return {"ok": false, "code": "W4_DAY_CLOSED", "message": "12/30 封账中，W4 写请求被拒绝", "error": "W4_DAY_CLOSED：12/30 封账中，W4 写请求被拒绝"}

	var ck: Dictionary = _save_ckpt()
	var fiscal: Dictionary = _fiscal()
	var clock: Dictionary = _w3.clock_snapshot()
	var res: Dictionary
	match str(kind):
		"tax_policy_set":
			res = FiscalV1.tax_policy_set(fiscal, _params, payload, clock)
		"tax_waiver_apply":
			res = FiscalV1.tax_waiver_apply(fiscal, _params, payload, clock)
		"tax_defer_apply":
			res = FiscalV1.tax_defer_apply(fiscal, _params, payload, clock)
		_:
			return {"ok": false, "code": "W4_INVALID_KIND", "message": "W4-01 仅支持: " + str(W4_KINDS_V1), "error": "W4_INVALID_KIND：W4-01 仅支持: " + str(W4_KINDS_V1)}
	if not res.get("ok", false):
		var rrb: Dictionary = _restore_ckpt(ck)
		if not rrb.get("ok", false):
			return {"ok": false, "code": "W4_ROLLBACK_FAILED", "message": str(rrb.get("message", "")), "error": "W4_ROLLBACK_FAILED：" + str(rrb.get("message", ""))}
		return res

	_w4_extra["journal"].append({"seq": _w4_extra["journal"].size() + 1, "op": "w4_request", "kind": str(kind), "payload": payload.duplicate(true), "result": res.duplicate(true)})
	_w4_extra["idempotency"][ckey] = {"seq": _w4_extra["journal"].size(), "digest": digest, "result": res.duplicate(true)}
	_w4_extra["tables_hash"] = _compute_tables_hash()
	return res


## _ext_call：加载模块扩展脚本并调用其实例方法 apply_ext(w4_session, kind, args)。
## 扩展函数必须是确定性的机械改动（策略数值由调用方在 args 中给全），供 journal 重演。
static func _ext_call(module_name: String, s: RefCounted, kind: String, args: Dictionary) -> Dictionary:
	var path: String = str(W4_EXT_MODULES.get(module_name, ""))
	if path == "" or not ResourceLoader.exists(path):
		return {"ok": false, "code": "W4_EXT_UNAVAILABLE", "message": "W4 扩展模块不可用: " + module_name, "error": "W4_EXT_UNAVAILABLE：W4 扩展模块不可用: " + module_name}
	var scr = load(path)
	if scr == null:
		return {"ok": false, "code": "W4_EXT_UNAVAILABLE", "message": "W4 扩展模块加载失败: " + module_name, "error": "W4_EXT_UNAVAILABLE：W4 扩展模块加载失败: " + module_name}
	var inst = scr.new()
	if typeof(inst) != TYPE_OBJECT or not inst.has_method("apply_ext"):
		return {"ok": false, "code": "W4_EXT_UNAVAILABLE", "message": "W4 扩展模块缺少 apply_ext: " + module_name, "error": "W4_EXT_UNAVAILABLE：W4 扩展模块缺少 apply_ext: " + module_name}
	var res = inst.call("apply_ext", s, kind, args)
	if typeof(res) != TYPE_DICTIONARY:
		return {"ok": false, "code": "W4_EXT_FAILED", "message": "apply_ext 返回非字典", "error": "W4_EXT_FAILED：apply_ext 返回非字典"}
	var rd: Dictionary = res
	rd["ok"] = bool(rd.get("ok", false))
	if not rd["ok"]:
		if not rd.has("code"):
			rd["code"] = "W4_EXT_FAILED"
		if not rd.has("message"):
			rd["message"] = ""
		if not rd.has("error"):
			rd["error"] = str(rd["code"]) + "：" + str(rd["message"])
	return rd


## w4_ext：M2 模块（官员/预算/后续）对 W4 财政容器的自动机械改动入口。
## 成功：写入 journal（op=w4_ext）并刷新 tables_hash，保证 from_snapshot_w4 可逐条重演。
## 失败：恢复检查点，不写 journal。
func w4_ext(module_name: String, kind: String, args: Dictionary) -> Dictionary:
	if typeof(module_name) != TYPE_STRING or not W4_EXT_MODULES.has(str(module_name)):
		return {"ok": false, "code": "W4_INVALID_KIND", "message": "W4 扩展模块未知: " + str(module_name), "error": "W4_INVALID_KIND：未知扩展模块: " + str(module_name)}
	if typeof(kind) != TYPE_STRING or str(kind) == "":
		return {"ok": false, "code": "W4_INVALID_PAYLOAD", "message": "扩展 kind 必须为非空字符串", "error": "W4_INVALID_PAYLOAD：扩展 kind 必须为非空字符串"}
	if typeof(args) != TYPE_DICTIONARY:
		return {"ok": false, "code": "W4_INVALID_PAYLOAD", "message": "扩展 args 必须为 Dictionary", "error": "W4_INVALID_PAYLOAD：扩展 args 必须为 Dictionary"}
	var ck: Dictionary = _save_ckpt()
	var res: Dictionary = _ext_call(str(module_name), self, str(kind), args.duplicate(true))
	if not bool(res.get("ok", false)):
		var rrb: Dictionary = _restore_ckpt(ck)
		if not rrb.get("ok", false):
			return {"ok": false, "code": "W4_ROLLBACK_FAILED", "message": str(rrb.get("message", "")), "error": "W4_ROLLBACK_FAILED：" + str(rrb.get("message", ""))}
		return res
	var vc: Dictionary = FiscalV1.validate_container(_fiscal(), _params, _region_ids)
	if not bool(vc.get("ok", false)):
		_restore_ckpt(ck)
		var vmsg: String = str(vc.get("message", vc.get("error", "")))
		return {"ok": false, "code": "W4_EXT_INVARIANT", "message": vmsg, "error": "W4_EXT_INVARIANT：" + vmsg}
	_w4_extra["journal"].append({"seq": _w4_extra["journal"].size() + 1, "op": "w4_ext", "kind": str(module_name), "payload": {"kind": str(kind), "args": args.duplicate(true)}, "result": res.duplicate(true)})
	_refresh_hashes()
	return res


func _bridge_withdraw(region, amount_he, rent_fid) -> Dictionary:
	return _w3._bridge.bridge_withdraw_general_to_treasury(region, amount_he, rent_fid)


func _bridge_labor(region, use, days_needed, demander_id, priority, require_full) -> Dictionary:
	return _w3._bridge.bridge_labor_allocate(region, use, days_needed, demander_id, priority, require_full)


func _corvee_consume_for_works(region, requested_days, work_kind) -> Dictionary:
	var res: Dictionary = FiscalV1.corvee_consume_for_works(_fiscal(), _params, region, requested_days, work_kind, _w3.clock_snapshot(), Callable(self, "_bridge_labor"))
	if res.get("ok", false):
		_refresh_hashes()
	return res


func w4_snapshot() -> Dictionary:
	var extra: Dictionary = _w4_extra.duplicate(true)
	extra["tables_hash"] = _compute_tables_hash()
	return {
		"w4_schema_version": W4_SCHEMA_VERSION,
		"w3": _w3.snapshot(),
		"w4_extra": extra,
	}


func fiscal_view() -> Dictionary:
	return FiscalV1.fiscal_view(_fiscal(), _params, _region_ids, _w3.clock_snapshot())


## S02 只读粮仓视图（从真实 W3 状态读取，不读 W2 夹具）。stock_change_ytd 无年初基线写 null。
func granary_read_view() -> Dictionary:
	var core: RefCounted = _w3._core
	var rstate: Dictionary = core._state["regions"]
	var cur_year: int = int(_w3.clock_snapshot()["year"])
	var regions: Array = []
	var total_stock: int = 0
	for rid in core._ordered_region_ids():
		var rs: String = str(rid)
		var g: Dictionary = GranaryV4._g(core, rs)
		var stock: int = 0
		var accounts: Dictionary = {}
		for acc in GranaryV4.ACCOUNTS:
			var q: int = GranaryV4._balance(g, str(acc))
			accounts[str(acc)] = q
			stock += q
		total_stock += stock
		var loss_ytd: int = 0
		for f in core._ledger:
			if typeof(f) != TYPE_DICTIONARY:
				continue
			var fd: Dictionary = f
			var fdate: Dictionary = fd.get("date", {})
			if str(fd.get("kind", "")) == "spoilage_loss" and str(fd.get("region_id", "")) == rs and int(fdate.get("year", cur_year + 1)) == cur_year:
				loss_ytd += int(fd.get("total_loss_he", 0))
		regions.append({"region_id": rs, "name": str((rstate[rs] as Dictionary).get("name", rs)), "stock": stock, "capacity": int(g["capacity_he"]), "accounts": accounts, "stock_change_ytd": null, "loss_ytd": loss_ytd})
	return {"total_stock": total_stock, "regions": regions}


func w4_report_view() -> Dictionary:
	return {
		"ok": true, "code": "OK", "message": "", "error": "",
		"w4_schema_version": W4_SCHEMA_VERSION,
		"step": "W4-01",
		"fiscal": fiscal_view(),
		"region_ids": _region_ids.duplicate(),
		"tables_hash": _w4_extra["tables_hash"],
		"day_closed": bool(_w4_extra["day_closed"]),
		"clock": _w3.clock_snapshot(),
	}


func clock_snapshot() -> Dictionary:
	return _w3.clock_snapshot()


func clone() -> Dictionary:
	return from_snapshot_w4(w4_snapshot(), _raw_registry, _nation_id, _w3_tables, _w4_tables)
