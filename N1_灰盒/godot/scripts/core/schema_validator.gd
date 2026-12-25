extends RefCounted
## W1 轻量 JSON Schema 校验器（仅支持本项目 schema 用到的关键字子集）。
## 支持：type（含类型数组）、enum、const、properties、required、
## additionalProperties（bool 或 schema）、items、minItems、maxItems、
## minimum、maximum、minLength、maxLength、pattern。

const ValueUtils = preload("res://godot/scripts/core/value_utils.gd")

const SUPPORTED_TYPES := ["object", "array", "string", "integer", "number", "boolean", "null"]


func validate(schema: Dictionary, value: Variant) -> Array:
	var errors: Array = []
	_check(schema, value, "$", errors)
	return errors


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
	if schema.has("type"):
		var expected: Array = []
		if typeof(schema["type"]) == TYPE_ARRAY:
			expected = schema["type"]
		else:
			expected = [schema["type"]]
		var matched: bool = false
		for t in expected:
			if typeof(t) == TYPE_STRING and SUPPORTED_TYPES.has(t) and _matches_type(t, value):
				matched = true
				break
		if not matched:
			errors.append("%s: 类型应为 %s，实际为 %s" % [path, str(schema["type"]), type_string(typeof(value))])
			return

	if schema.has("enum"):
		var allowed: Array = schema["enum"]
		var found: bool = false
		for item in allowed:
			if item == value:
				found = true
				break
		if not found:
			errors.append("%s: 值不在枚举 %s 内" % [path, str(allowed)])
			return

	if schema.has("const"):
		if value != schema["const"]:
			errors.append("%s: 值应等于常量 %s" % [path, str(schema["const"])])
			return

	var is_number: bool = (typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT) and typeof(value) != TYPE_BOOL
	if is_number:
		var n: float = float(value)
		if schema.has("minimum") and n < float(schema["minimum"]):
			errors.append("%s: 数值 %s 小于 minimum %s" % [path, str(n), str(schema["minimum"])])
		if schema.has("maximum") and n > float(schema["maximum"]):
			errors.append("%s: 数值 %s 大于 maximum %s" % [path, str(n), str(schema["maximum"])])

	if typeof(value) == TYPE_STRING:
		var s: String = str(value)
		if schema.has("minLength") and s.length() < int(schema["minLength"]):
			errors.append("%s: 字符串长度小于 minLength %s" % [path, str(schema["minLength"])])
		if schema.has("maxLength") and s.length() > int(schema["maxLength"]):
			errors.append("%s: 字符串长度大于 maxLength %s" % [path, str(schema["maxLength"])])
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
			for key in schema["required"]:
				if typeof(key) == TYPE_STRING and not obj.has(key):
					errors.append("%s: 缺少必填字段 %s" % [path, key])
		var props: Dictionary = {}
		if schema.has("properties"):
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
		if schema.has("minItems") and arr.size() < int(schema["minItems"]):
			errors.append("%s: 数组元素个数小于 minItems %s" % [path, str(schema["minItems"])])
		if schema.has("maxItems") and arr.size() > int(schema["maxItems"]):
			errors.append("%s: 数组元素个数大于 maxItems %s" % [path, str(schema["maxItems"])])
		if schema.has("items") and typeof(schema["items"]) == TYPE_DICTIONARY:
			for i in range(arr.size()):
				_check(schema["items"], arr[i], "%s[%d]" % [path, i], errors)
