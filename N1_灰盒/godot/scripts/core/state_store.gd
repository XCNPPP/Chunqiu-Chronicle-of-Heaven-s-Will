extends RefCounted
## W1 状态仓库与唯一写入闸。
## 资源/旗标只能经 apply_effect 修改；每次尝试（成功、夹取、拒绝）都写入审计账本。

const ValueUtils = preload("res://godot/scripts/core/value_utils.gd")

const SCHEMA_VERSION := 1
const MAX_ABS_VALUE := 1000000000000  # ±1e12，防止审计算术溢出
const MAX_REQUEST_SUMMARY_LEN := 120

var _seed: int = 0
var _nation_id: String = ""
var _registry: Dictionary = {"resources": {}, "flags": {}}
var _resources: Dictionary = {}  # key -> int
var _flags: Dictionary = {}      # key -> bool
var _ledger: Array = []
var _next_effect_id: int = 1


static func normalize_registry(raw: Dictionary) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		return {"ok": false, "error": "状态桶注册表必须是字典"}
	if raw.has("schema_version") and (not ValueUtils.is_integral(raw["schema_version"]) or int(raw["schema_version"]) != SCHEMA_VERSION):
		return {"ok": false, "error": "状态桶注册表 schema_version 不支持"}
	if not raw.has("resources") or typeof(raw["resources"]) != TYPE_DICTIONARY:
		return {"ok": false, "error": "注册表缺少 resources 字典"}
	if not raw.has("flags") or typeof(raw["flags"]) != TYPE_DICTIONARY:
		return {"ok": false, "error": "注册表缺少 flags 字典"}
	var norm_res: Dictionary = {}
	var norm_flags: Dictionary = {}
	for key in raw["resources"].keys():
		if typeof(key) != TYPE_STRING or String(key).is_empty():
			return {"ok": false, "error": "resources 的键必须是非空字符串"}
		var entry: Variant = raw["resources"][key]
		if typeof(entry) != TYPE_DICTIONARY:
			return {"ok": false, "error": "resources.%s 必须是字典" % key}
		for f in ["initial", "min", "max"]:
			if not entry.has(f) or not ValueUtils.is_integral(entry[f]):
				return {"ok": false, "error": "resources.%s.%s 必须是整数" % [key, f]}
		var initial: int = int(entry["initial"])
		var lo: int = int(entry["min"])
		var hi: int = int(entry["max"])
		if lo > hi:
			return {"ok": false, "error": "resources.%s 的 min 大于 max" % key}
		if initial < lo or initial > hi:
			return {"ok": false, "error": "resources.%s.initial 越界" % key}
		if abs(initial) > MAX_ABS_VALUE or abs(lo) > MAX_ABS_VALUE or abs(hi) > MAX_ABS_VALUE:
			return {"ok": false, "error": "resources.%s 的数值范围超出 ±1e12" % key}
		norm_res[key] = {"initial": initial, "min": lo, "max": hi}
	for key in raw["flags"].keys():
		if typeof(key) != TYPE_STRING or String(key).is_empty():
			return {"ok": false, "error": "flags 的键必须是非空字符串"}
		var entry: Variant = raw["flags"][key]
		if typeof(entry) != TYPE_DICTIONARY:
			return {"ok": false, "error": "flags.%s 必须是字典" % key}
		if not entry.has("initial") or typeof(entry["initial"]) != TYPE_BOOL:
			return {"ok": false, "error": "flags.%s.initial 必须是布尔值" % key}
		if norm_res.has(key):
			return {"ok": false, "error": "键 %s 同时出现在 resources 与 flags，语义不唯一" % key}
		norm_flags[key] = {"initial": bool(entry["initial"])}
	return {"ok": true, "error": "", "registry": {"resources": norm_res, "flags": norm_flags}}


func _init(seed_v: int, nation_id: String, registry: Dictionary) -> void:
	_seed = seed_v
	_nation_id = nation_id
	_registry = registry.duplicate(true)
	_resources = {}
	_flags = {}
	for key in _registry["resources"].keys():
		_resources[key] = int(_registry["resources"][key]["initial"])
	for key in _registry["flags"].keys():
		_flags[key] = bool(_registry["flags"][key]["initial"])
	_ledger = []
	_next_effect_id = 1


func get_state_copy() -> Dictionary:
	return {
		"schema_version": SCHEMA_VERSION,
		"seed": _seed,
		"nation_id": _nation_id,
		"resources": _resources.duplicate(true),
		"flags": _flags.duplicate(true),
	}


func get_ledger_copy() -> Array:
	return _ledger.duplicate(true)


func _auditable_value(value: Variant) -> Variant:
	if typeof(value) == TYPE_FLOAT:
		var f: float = float(value)
		if is_nan(f) or is_inf(f):
			return null
		return f
	if typeof(value) in [TYPE_INT, TYPE_BOOL, TYPE_NIL]:
		return value
	return null


## 被拒请求的原始值只做有界文字摘要，绝不把任意对象直接塞进账本 requested 字段；
## 否则一条被正确拒绝的写入会让整份快照过不了 schema，进而无法存档/回滚。
func _request_summary(value: Variant) -> String:
	var text: String = str(value)
	text = text.replace("\r", "\\r").replace("\n", "\\n")
	if text.length() > MAX_REQUEST_SUMMARY_LEN:
		text = text.left(MAX_REQUEST_SUMMARY_LEN) + "…"
	return "type=%s value=%s" % [type_string(typeof(value)), text]


func apply_effect(effect: Dictionary) -> Dictionary:
	var effect_id: int = _next_effect_id
	_next_effect_id += 1

	var raw_source_id: Variant = effect.get("source_id", "")
	var source_id: String = raw_source_id if typeof(raw_source_id) == TYPE_STRING else ""
	var raw_source_kind: Variant = effect.get("source_kind", "rule")
	var source_kind: String = raw_source_kind if typeof(raw_source_kind) == TYPE_STRING else ""
	if source_kind.is_empty():
		source_kind = "rule"
	var raw_bucket: Variant = effect.get("bucket", "")
	var bucket: String = raw_bucket if typeof(raw_bucket) == TYPE_STRING else ""
	var raw_key: Variant = effect.get("key", "")
	var key: String = raw_key if typeof(raw_key) == TYPE_STRING else ""
	var raw_op: Variant = effect.get("op", "")
	var op: String = raw_op if typeof(raw_op) == TYPE_STRING else ""
	var raw_note: Variant = effect.get("note", "")
	var note: String = raw_note if typeof(raw_note) == TYPE_STRING else str(raw_note)
	var raw_tick: Variant = effect.get("tick", {})
	var tick: Dictionary = raw_tick.duplicate(true) if typeof(raw_tick) == TYPE_DICTIONARY else {}
	var raw_value: Variant = effect.get("value", null)
	var requested: Variant = _auditable_value(raw_value)
	var requested_summary: String = ""
	if requested == null and raw_value != null:
		requested_summary = _request_summary(raw_value)

	var record: Dictionary = {
		"effect_id": effect_id,
		"source_id": source_id,
		"source_kind": source_kind,
		"bucket": bucket,
		"key": key,
		"op": op,
		"requested": requested,
		"before": null,
		"after": null,
		"applied": null,
		"clamped": false,
		"ok": false,
		"error": "",
		"tick": tick,
		"note": note,
	}
	if not requested_summary.is_empty():
		record["requested_summary"] = requested_summary

	var error: String = ""
	if source_id.is_empty():
		error = "source_id 不能为空"
	elif typeof(raw_source_kind) != TYPE_STRING:
		error = "source_kind 必须是字符串"
	elif source_kind.is_empty():
		error = "source_kind 不能为空"
	elif not ["resource", "flag"].has(bucket):
		error = "bucket 必须是 resource 或 flag"
	elif key.is_empty():
		error = "key 不能为空"
	else:
		if bucket == "resource":
			if not _registry["resources"].has(key):
				error = "资源键未注册：%s" % key
			elif op != "add" and op != "set":
				error = "资源操作必须是 add 或 set"
			elif not ValueUtils.is_integral(effect.get("value", null)):
				error = "资源操作 value 必须是整数"
			else:
				var value: int = int(effect["value"])
				if abs(value) > MAX_ABS_VALUE:
					error = "资源操作 value 超出 ±1e12"
				else:
					var rules: Dictionary = _registry["resources"][key]
					var before: int = int(_resources[key])
					var target: int = value
					if op == "add":
						target = before + value
					var lo: int = int(rules["min"])
					var hi: int = int(rules["max"])
					var after: int = target
					if after < lo:
						after = lo
					elif after > hi:
						after = hi
					var applied: int = after - before
					var clamped: bool = after != target
					_resources[key] = after
					record["before"] = before
					record["after"] = after
					record["applied"] = applied
					record["clamped"] = clamped
					record["ok"] = true
		elif bucket == "flag":
			if not _registry["flags"].has(key):
				error = "旗标键未注册：%s" % key
			elif op != "set_flag":
				error = "旗标操作必须是 set_flag"
			elif typeof(effect.get("value", null)) != TYPE_BOOL:
				error = "旗标操作 value 必须是布尔值"
			else:
				var before_flag: bool = bool(_flags[key])
				var after_flag: bool = bool(effect["value"])
				_flags[key] = after_flag
				record["before"] = before_flag
				record["after"] = after_flag
				record["applied"] = after_flag != before_flag
				record["ok"] = true

	if not error.is_empty():
		record["error"] = error
		_ledger.append(record)
		return {"ok": false, "error": error, "effect_id": effect_id, "record": record.duplicate(true)}

	_ledger.append(record)
	return {
		"ok": true,
		"error": "",
		"effect_id": effect_id,
		"before": record["before"],
		"after": record["after"],
		"applied": record["applied"],
		"clamped": record["clamped"],
		"record": record.duplicate(true),
	}


func _normalize_ledger_entry(entry: Dictionary) -> Dictionary:
	var out: Dictionary = entry.duplicate(true)
	if out.has("effect_id") and ValueUtils.is_integral(out["effect_id"]):
		out["effect_id"] = int(out["effect_id"])
	for field in ["before", "after", "applied", "requested"]:
		if out.has(field) and typeof(out[field]) == TYPE_FLOAT and ValueUtils.is_integral(out[field]):
			out[field] = int(out[field])
	if typeof(out.get("tick", null)) == TYPE_DICTIONARY:
		var tick: Dictionary = out["tick"]
		for f in ["start_year", "end_year", "year", "month", "day", "days_elapsed"]:
			if tick.has(f) and typeof(tick[f]) == TYPE_FLOAT and ValueUtils.is_integral(tick[f]):
				tick[f] = int(tick[f])
		out["tick"] = tick
	return out


## 从存档恢复：校验键集合、类型、上下限与账本基本连续性；失败不改当前对象。
func restore_state(state_data: Dictionary, ledger: Array) -> Dictionary:
	if typeof(state_data) != TYPE_DICTIONARY:
		return {"ok": false, "error": "state 必须是字典"}
	if not state_data.has("schema_version") or not ValueUtils.is_integral(state_data["schema_version"]) or int(state_data["schema_version"]) != SCHEMA_VERSION:
		return {"ok": false, "error": "state.schema_version 不支持"}
	if not state_data.has("seed") or not ValueUtils.is_integral(state_data["seed"]) or int(state_data["seed"]) != _seed:
		return {"ok": false, "error": "state.seed 与运行种子不一致"}
	if not state_data.has("nation_id") or typeof(state_data["nation_id"]) != TYPE_STRING or str(state_data["nation_id"]) != _nation_id:
		return {"ok": false, "error": "state.nation_id 与运行不一致"}
	if not state_data.has("resources") or typeof(state_data["resources"]) != TYPE_DICTIONARY:
		return {"ok": false, "error": "state.resources 必须是字典"}
	if not state_data.has("flags") or typeof(state_data["flags"]) != TYPE_DICTIONARY:
		return {"ok": false, "error": "state.flags 必须是字典"}

	var raw_res: Dictionary = state_data["resources"]
	var raw_flags: Dictionary = state_data["flags"]
	if raw_res.size() != _registry["resources"].size() or raw_flags.size() != _registry["flags"].size():
		return {"ok": false, "error": "state 的键集合与注册表不一致"}
	var new_res: Dictionary = {}
	for key in _registry["resources"].keys():
		if not raw_res.has(key) or not ValueUtils.is_integral(raw_res[key]):
			return {"ok": false, "error": "state.resources.%s 缺失或类型错误" % key}
		var v: int = int(raw_res[key])
		var rules: Dictionary = _registry["resources"][key]
		if v < int(rules["min"]) or v > int(rules["max"]):
			return {"ok": false, "error": "state.resources.%s 越界" % key}
		new_res[key] = v
	var new_flags: Dictionary = {}
	for key in _registry["flags"].keys():
		if not raw_flags.has(key) or typeof(raw_flags[key]) != TYPE_BOOL:
			return {"ok": false, "error": "state.flags.%s 缺失或类型错误" % key}
		new_flags[key] = bool(raw_flags[key])

	if typeof(ledger) != TYPE_ARRAY:
		return {"ok": false, "error": "audit_ledger 必须是数组"}
	var new_ledger: Array = []
	for i in range((ledger as Array).size()):
		var raw_entry: Variant = (ledger as Array)[i]
		if typeof(raw_entry) != TYPE_DICTIONARY:
			return {"ok": false, "error": "audit_ledger[%d] 必须是字典" % i}
		var entry: Dictionary = raw_entry as Dictionary
		if not entry.has("effect_id") or not ValueUtils.is_integral(entry["effect_id"]):
			return {"ok": false, "error": "audit_ledger[%d].effect_id 类型错误" % i}
		if int(entry["effect_id"]) != i + 1:
			return {"ok": false, "error": "audit_ledger[%d].effect_id 不连续" % i}
		for required in ["source_id", "source_kind", "bucket", "key", "op", "ok", "error", "tick", "note"]:
			if not entry.has(required):
				return {"ok": false, "error": "audit_ledger[%d] 缺少字段 %s" % [i, required]}
		if typeof(entry.get("ok")) != TYPE_BOOL:
			return {"ok": false, "error": "audit_ledger[%d].ok 类型错误" % i}
		var normalized: Dictionary = _normalize_ledger_entry(entry)
		var shape_error: String = _validate_ledger_shape(normalized, i)
		if not shape_error.is_empty():
			return {"ok": false, "error": shape_error}
		new_ledger.append(normalized)

	# 账本不是装饰：从注册表初值重放每一条记录，核对 before/after/applied/clamped/ok 与最终状态。
	var replay_error: String = _verify_ledger_replay(new_ledger, new_res, new_flags)
	if not replay_error.is_empty():
		return {"ok": false, "error": replay_error}

	_resources = new_res
	_flags = new_flags
	_ledger = new_ledger
	_next_effect_id = new_ledger.size() + 1
	return {"ok": true, "error": ""}


func _validate_ledger_shape(entry: Dictionary, index: int) -> String:
	for field in ["source_id", "source_kind", "bucket", "key", "op", "error", "note"]:
		if typeof(entry.get(field)) != TYPE_STRING:
			return "audit_ledger[%d].%s 必须是字符串" % [index, field]
	if entry.has("requested_summary"):
		if typeof(entry.get("requested_summary")) != TYPE_STRING or str(entry.get("requested_summary")).length() > 180:
			return "audit_ledger[%d].requested_summary 必须是不超过 180 字的字符串" % index
	if typeof(entry.get("clamped")) != TYPE_BOOL:
		return "audit_ledger[%d].clamped 必须是布尔值" % index
	if typeof(entry.get("tick")) != TYPE_DICTIONARY:
		return "audit_ledger[%d].tick 必须是字典" % index
	return ""


func _verify_ledger_replay(ledger: Array, expected_resources: Dictionary, expected_flags: Dictionary) -> String:
	var work_res: Dictionary = {}
	for key in _registry["resources"].keys():
		work_res[key] = int(_registry["resources"][key]["initial"])
	var work_flags: Dictionary = {}
	for key in _registry["flags"].keys():
		work_flags[key] = bool(_registry["flags"][key]["initial"])

	for i in range(ledger.size()):
		var entry: Dictionary = ledger[i]
		var ok: bool = bool(entry["ok"])
		var bucket: String = str(entry["bucket"])
		var key: String = str(entry["key"])
		var op: String = str(entry["op"])
		var requested: Variant = entry.get("requested", null)
		if not ok:
			if str(entry.get("error", "")).is_empty():
				return "audit_ledger[%d] 是拒绝记录但没有 error 说明" % i
			continue
		if str(entry.get("source_id", "")).is_empty() or str(entry.get("source_kind", "")).is_empty():
			return "audit_ledger[%d] 成功记录缺少 source_id 或 source_kind" % i
		if entry.has("requested_summary"):
			return "audit_ledger[%d] 成功记录不应带 requested_summary" % i
		if str(entry.get("error", "")) != "":
			return "audit_ledger[%d] 成功记录不应带 error" % i
		if bucket == "resource":
			if not _registry["resources"].has(key):
				return "audit_ledger[%d] 成功记录写入未注册资源 %s" % [i, key]
			if op != "add" and op != "set":
				return "audit_ledger[%d] 成功资源记录操作非法：%s" % [i, op]
			if not ValueUtils.is_integral(requested):
				return "audit_ledger[%d] 成功资源记录的 requested 不是整数" % i
			var value: int = int(requested)
			if abs(value) > MAX_ABS_VALUE:
				return "audit_ledger[%d] 成功资源记录 requested 越界" % i
			var rule: Dictionary = _registry["resources"][key]
			var before: int = int(work_res[key])
			var target: int = value if op == "set" else before + value
			var after: int = target
			var lo: int = int(rule["min"])
			var hi: int = int(rule["max"])
			if after < lo:
				after = lo
			elif after > hi:
				after = hi
			if not ValueUtils.is_integral(entry.get("before", null)) or int(entry["before"]) != before:
				return "audit_ledger[%d].before 与重放状态不一致" % i
			if not ValueUtils.is_integral(entry.get("after", null)) or int(entry["after"]) != after:
				return "audit_ledger[%d].after 与重放结果不一致" % i
			if not ValueUtils.is_integral(entry.get("applied", null)) or int(entry["applied"]) != after - before:
				return "audit_ledger[%d].applied 与重放结果不一致" % i
			if typeof(entry.get("clamped", null)) != TYPE_BOOL or bool(entry["clamped"]) != (after != target):
				return "audit_ledger[%d].clamped 与重放结果不一致" % i
			work_res[key] = after
		elif bucket == "flag":
			if not _registry["flags"].has(key):
				return "audit_ledger[%d] 成功记录写入未注册旗标 %s" % [i, key]
			if op != "set_flag" or typeof(requested) != TYPE_BOOL:
				return "audit_ledger[%d] 成功旗标记录操作或值类型非法" % i
			var before_flag: bool = bool(work_flags[key])
			var after_flag: bool = bool(requested)
			var applied_flag: bool = after_flag != before_flag
			if typeof(entry.get("before", null)) != TYPE_BOOL or bool(entry["before"]) != before_flag:
				return "audit_ledger[%d].before（旗标）与重放状态不一致" % i
			if typeof(entry.get("after", null)) != TYPE_BOOL or bool(entry["after"]) != after_flag:
				return "audit_ledger[%d].after（旗标）与重放结果不一致" % i
			if typeof(entry.get("applied", null)) != TYPE_BOOL or bool(entry["applied"]) != applied_flag:
				return "audit_ledger[%d].applied（旗标）与重放结果不一致" % i
			if typeof(entry.get("clamped", null)) != TYPE_BOOL or bool(entry["clamped"]):
				return "audit_ledger[%d].clamped（旗标）应为 false" % i
			work_flags[key] = after_flag
		else:
			return "audit_ledger[%d] 成功记录使用非法 bucket：%s" % [i, bucket]

	if work_res != expected_resources:
		return "state.resources 与账本重放结果不一致"
	if work_flags != expected_flags:
		return "state.flags 与账本重放结果不一致"
	return ""
