extends RefCounted
## W1 通用值校验：JSON 解析后整数可能变成整值 float，这里统一判断。
## 注意：bool 在 GDScript 里不是 int，这里不接受 bool 当整数。


static func is_integral(value: Variant) -> bool:
	if typeof(value) == TYPE_INT:
		return true
	if typeof(value) == TYPE_FLOAT:
		var f: float = float(value)
		if is_nan(f) or is_inf(f):
			return false
		# GDScript int 是 64 位；超过 2^53 的 float 已无法保证精确表示。
		return f == floor(f) and abs(f) <= 9007199254740992.0
	return false


static func as_int(value: Variant) -> int:
	if not is_integral(value):
		return 0
	return int(value)


static func deep_copy(value: Variant) -> Variant:
	if value is Dictionary:
		return (value as Dictionary).duplicate(true)
	if value is Array:
		return (value as Array).duplicate(true)
	return value
