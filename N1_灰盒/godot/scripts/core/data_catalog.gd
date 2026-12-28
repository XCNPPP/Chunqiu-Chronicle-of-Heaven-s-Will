extends RefCounted
## W1 数据目录：所有读取都是只读；数据契约的入口。

const ValueUtils = preload("res://godot/scripts/core/value_utils.gd")
const SchemaValidator = preload("res://godot/scripts/core/schema_validator.gd")

const CLOCK_PATH := "res://data/config/clock.json"
const BUCKETS_PATH := "res://data/config/state_buckets.json"
const SCHEMA_DIR := "res://data/schema/"
const MANIFEST_PATH := "res://data/schema/manifest.json"


static func read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"ok": false, "error": "文件不存在：%s" % path}
	var f: FileAccess = FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {"ok": false, "error": "无法打开：%s" % path}
	var text: String = f.get_as_text()
	f.close()
	var parser: JSON = JSON.new()
	var err: int = parser.parse(text)
	if err != OK:
		return {"ok": false, "error": "JSON 解析失败 %s（第 %d 行）：%s" % [path, parser.get_error_line(), parser.get_error_message()]}
	if typeof(parser.data) != TYPE_DICTIONARY:
		return {"ok": false, "error": "顶层必须是 JSON 对象：%s" % path}
	return {"ok": true, "data": parser.data}


static func load_clock_config() -> Dictionary:
	var r: Dictionary = read_json(CLOCK_PATH)
	if not bool(r.get("ok", false)):
		return r
	var d: Dictionary = r["data"]
	if not d.has("schema_version") or not ValueUtils.is_integral(d["schema_version"]) or int(d["schema_version"]) != 1:
		return {"ok": false, "error": "clock.json schema_version 不支持"}
	for key in ["start_year", "end_year"]:
		if not d.has(key) or not ValueUtils.is_integral(d[key]):
			return {"ok": false, "error": "clock.json 缺少整数 %s" % key}
	var start_year: int = int(d["start_year"])
	var end_year: int = int(d["end_year"])
	if start_year > end_year:
		return {"ok": false, "error": "clock.json start_year 大于 end_year"}
	if d.has("days_per_month") and int(d["days_per_month"]) != 30:
		return {"ok": false, "error": "W1 历法固定为每月 30 日"}
	if d.has("months_per_year") and int(d["months_per_year"]) != 12:
		return {"ok": false, "error": "W1 历法固定为每年 12 月"}
	return {
		"ok": true,
		"data": {"schema_version": 1, "start_year": start_year, "end_year": end_year, "days_per_month": 30, "months_per_year": 12},
	}


static func load_state_registry() -> Dictionary:
	return read_json(BUCKETS_PATH)


static func load_schema_manifest() -> Dictionary:
	var r: Dictionary = read_json(MANIFEST_PATH)
	if not bool(r.get("ok", false)):
		return r
	var d: Dictionary = r["data"]
	if not d.has("schema_version") or not ValueUtils.is_integral(d["schema_version"]) or int(d["schema_version"]) != 1:
		return {"ok": false, "error": "schema manifest schema_version 不支持"}
	if not d.has("schemas") or typeof(d["schemas"]) != TYPE_DICTIONARY:
		return {"ok": false, "error": "schema manifest 缺少 schemas 字典"}
	for key in d["schemas"].keys():
		if typeof(key) != TYPE_STRING or typeof(d["schemas"][key]) != TYPE_STRING:
			return {"ok": false, "error": "schema manifest 的 schemas 映射必须为 字符串→字符串"}
	return r


static func load_schema(schema_key: String) -> Dictionary:
	var m: Dictionary = load_schema_manifest()
	if not bool(m.get("ok", false)):
		return m
	var schemas: Dictionary = m["data"]["schemas"]
	if not schemas.has(schema_key):
		return {"ok": false, "error": "schema manifest 未登记 %s" % schema_key}
	var path: String = SCHEMA_DIR + str(schemas[schema_key])
	var r: Dictionary = read_json(path)
	if not bool(r.get("ok", false)):
		return r
	return {"ok": true, "data": r["data"]}


static func validate(schema_key: String, value: Variant) -> Dictionary:
	var sr: Dictionary = load_schema(schema_key)
	if not bool(sr.get("ok", false)):
		return {"ok": false, "errors": [str(sr.get("error", "未知 schema 错误"))]}
	var validator: SchemaValidator = SchemaValidator.new()
	var errors: Array = validator.validate(sr["data"], value)
	return {"ok": errors.is_empty(), "errors": errors}
