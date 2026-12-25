extends RefCounted
## W1 轻量 JSON Schema 校验器（仅支持本项目 schema 用到的关键字子集）。
## 支持：type（含类型数组）、enum、const、properties、required、
## additionalProperties（bool 或 schema）、items、minItems、maxItems、
## minimum、maximum、minLength、maxLength、pattern。

const ValueUtils = preload("res://godot/scripts/core/value_utils.gd")

const SUPPORTED_TYPES := ["object", "array", "string", "integer", "number", "boolean", "null"]
const SUPPORTED_KEYWORDS := [
	"$schema", "$id", "title", "description", "$comment", "examples", "default",
	"type", "enum", "const", "properties", "required", "additionalProperties",
	"items", "minItems", "maxItems", "minimum", "maximum", "minLength", "maxLength", "pattern",
]


func validate(schema: Dictionary, value: Variant) -> Array:
	var errors: Array = []
	_check(schema, value, "$", errors)
	return errors


func _strict_equal(a: Variant, b: Variant) -> bool:
	var ta: int = typeof(a)
	var tb: int = typeof(b)
	# JSON 语义里 boolean 不属于 number；避免 GDScript 中 true == 1、false == 0 的宽松相等。
	if ta == TYPE_BOOL or tb == TYPE_BOOL:
		return ta == TYPE_BOOL and tb == TYPE_BOOL and bool(a) == bool(b)
	if (ta == TYPE_INT or ta == TYPE_FLOAT) and (tb == TYPE_INT or tb == TYPE_FLOAT):
		return float(a) == float(b)
	return ta == tb and a == b


func _schema_int(schema: Dictionary, key: String, path: String, errors: Array) -> int:
	if ValueUtils.is_integral(schema.get(key, null)):
		return int(schema[key])
	errors.append("%s: schema 的 %s 必须是整数" % [path, key])
	return 0


func _schema_number(schema: Dictionary, key: String, path: String, errors: Array) -> float:
	var v: Variant = schema.get(key, null)
	if (typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT) and typeof(v) != TYPE_BOOL:
		var n: float = float(v)
		if not is_nan(n) and not is_inf(n):
			return n
	errors.append("%s: schema 的 %s 必须是有限数值" % [path, key])
	return 0.0


func _matches_type(type_name: String, value: Variant) -> bool:
	match type_name:
		"object":
			return typeof(value) == TYPE_DICTIONARY
		"array":
			return typeof(value) == TYPE_ARRAY
		"string":
			return typeof(value) == TYPE_STRING
		"boolean":
			return typeof(value) == TYPE_BOOL
		"null":
			return typeof(value) == TYPE_NIL
		"integer":
			return ValueUtils.is_integral(value)
		"number":
			if typeof(value) == TYPE_INT:
				return true
			if typeof(value) == TYPE_FLOAT:
				return not is_nan(float(value)) and not is_inf(float(value))
			return false
	return false


func _check(schema: Dictionary, value: Variant, path: String, errors: Array) -> void:
	for kw in schema.keys():
		if typeof(kw) != TYPE_STRING or not SUPPORTED_KEYWORDS.has(kw):
			errors.append("%s: schema 使用了校验器不支持的关键字 %s" % [path, str(kw)])
	if schema.has("type"):
		var expected: Array = []
		if typeof(schema["type"]) == TYPE_ARRAY:
			expected = schema["type"]
		elif typeof(schema["type"]) == TYPE_STRING:
			expected = [schema["type"]]
		else:
			errors.append("%s: schema 的 type 必须是字符串或字符串数组" % path)
			return
		var matched: bool = false
		for t in expected:
			if typeof(t) != TYPE_STRING or not SUPPORTED_TYPES.has(t):
				errors.append("%s: schema type 含非法类型 %s" % [path, str(t)])
				return
			if _matches_type(t, value):
				matched = true
				break
		if not matched:
			errors.append("%s: 类型应为 %s，实际为 %s" % [path, str(schema["type"]), type_string(typeof(value))])
			return

	if schema.has("enum"):
		if typeof(schema["enum"]) != TYPE_ARRAY:
			errors.append("%s: schema 的 enum 必须是数组" % path)
			return
		var allowed: Array = schema["enum"]
		var found: bool = false
		for item in allowed:
			if _strict_equal(item, value):
				found = true
				break
		if not found:
			errors.append("%s: 值不在枚举 %s 内" % [path, str(allowed)])
			return

	if schema.has("const"):
		if not _strict_equal(value, schema["const"]):
			errors.append("%s: 值应等于常量 %s" % [path, str(schema["const"])])
			return

	var is_number: bool = (typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT) and typeof(value) != TYPE_BOOL
	if is_number:
		var n: float = float(value)
		if schema.has("minimum"):
			var min_v: float = _schema_number(schema, "minimum", path, errors)
			if n < min_v:
				errors.append("%s: 数值 %s 小于 minimum %s" % [path, str(n), str(min_v)])
		if schema.has("maximum"):
			var max_v: float = _schema_number(schema, "maximum", path, errors)
			if n > max_v:
				errors.append("%s: 数值 %s 大于 maximum %s" % [path, str(n), str(max_v)])

	if typeof(value) == TYPE_STRING:
		var s: String = str(value)
		if schema.has("minLength"):
			var min_len: int = _schema_int(schema, "minLength", path, errors)
			if s.length() < min_len:
				errors.append("%s: 字符串长度小于 minLength %s" % [path, str(min_len)])
		if schema.has("maxLength"):
			var max_len: int = _schema_int(schema, "maxLength", path, errors)
			if s.length() > max_len:
				errors.append("%s: 字符串长度大于 maxLength %s" % [path, str(max_len)])
		if schema.has("pattern"):
			var rx: RegEx = RegEx.new()
			var compiled: int = rx.compile(str(schema["pattern"]))
			if compiled != OK:
				errors.append("%s: schema 的 pattern 无法编译" % path)
			elif rx.search(s) == null:
				errors.append("%s: 字符串 '%s' 不匹配 pattern %s" % [path, s, str(schema["pattern"])])

	if typeof(value) == TYPE_DICTIONARY:
		var obj: Dictionary = value as Dictionary
		if schema.has("required"):
			if typeof(schema["required"]) != TYPE_ARRAY:
				errors.append("%s: schema 的 required 必须是数组" % path)
			else:
				for key in schema["required"]:
					if typeof(key) != TYPE_STRING:
						errors.append("%s: schema required 含非字符串项" % path)
					elif not obj.has(key):
						errors.append("%s: 缺少必填字段 %s" % [path, key])
		var props: Dictionary = {}
		if schema.has("properties"):
			if typeof(schema["properties"]) != TYPE_DICTIONARY:
				errors.append("%s: schema 的 properties 必须是字典" % path)
			else:
				props = schema["properties"]
		for key in obj.keys():
			var child_path: String = "%s.%s" % [path, str(key)]
			if props.has(key):
				if typeof(props[key]) == TYPE_DICTIONARY:
					_check(props[key], obj[key], child_path, errors)
			elif schema.has("additionalProperties"):
				var extra: Variant = schema["additionalProperties"]
				if typeof(extra) == TYPE_BOOL and not bool(extra):
					errors.append("%s: 不允许的额外字段 %s" % [path, str(key)])
				elif typeof(extra) == TYPE_DICTIONARY:
					_check(extra, obj[key], child_path, errors)

	if typeof(value) == TYPE_ARRAY:
		var arr: Array = value as Array
		if schema.has("minItems"):
			var min_items: int = _schema_int(schema, "minItems", path, errors)
			if arr.size() < min_items:
				errors.append("%s: 数组元素个数小于 minItems %s" % [path, str(min_items)])
		if schema.has("maxItems"):
			var max_items: int = _schema_int(schema, "maxItems", path, errors)
			if arr.size() > max_items:
				errors.append("%s: 数组元素个数大于 maxItems %s" % [path, str(max_items)])
		if schema.has("items"):
			if typeof(schema["items"]) != TYPE_DICTIONARY:
				errors.append("%s: schema 的 items 必须是字典" % path)
			else:
				for i in range(arr.size()):
					_check(schema["items"], arr[i], "%s[%d]" % [path, i], errors)
