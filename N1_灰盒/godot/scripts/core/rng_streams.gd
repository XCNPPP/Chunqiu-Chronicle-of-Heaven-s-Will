extends RefCounted
## 确定性分域随机流：每个领域有独立流，互不消耗对方随机数。
## 存档把 64 位 RNG state 存成十进制字符串，避免 JSON 数字精度丢失。

const ValueUtils = preload("res://godot/scripts/core/value_utils.gd")

const DOMAINS := ["weather", "pest", "illness", "official_mistake", "market", "event", "misc"]

var _base_seed: int = 1
var _streams: Dictionary = {}  # domain(String) -> RandomNumberGenerator


func _init(base_seed: int = 1) -> void:
	_base_seed = abs(int(base_seed)) & 0x7FFFFFFF
	_streams = {}
	for domain in DOMAINS:
		_create_stream(domain, domain_seed(domain))


func _create_stream(domain: String, seed_v: int) -> RandomNumberGenerator:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_v
	_streams[domain] = rng
	return rng


func is_valid_domain(domain: String) -> bool:
	return DOMAINS.has(domain)


## 给某领域派生一个稳定的 31 位种子（ASCII 域名的 FNV-1a）。
func domain_seed(domain: String) -> int:
	var h: int = 2166136261
	for i in range(domain.length()):
		h = h ^ domain.unicode_at(i)
		h = (h * 16777619) & 0xFFFFFFFF
	var s: int = ((_base_seed * 2654435761) + h) & 0x7FFFFFFF
	if s == 0:
		s = 0x4D595DF4
	return s


func get_stream(domain: String) -> RandomNumberGenerator:
	if not is_valid_domain(domain):
		return null
	if not _streams.has(domain):
		_create_stream(domain, domain_seed(domain))
	return _streams[domain] as RandomNumberGenerator


func snapshot() -> Dictionary:
	var out: Dictionary = {}
	for domain in DOMAINS:
		var rng: RandomNumberGenerator = get_stream(domain)
		out[domain] = {"seed": int(rng.seed), "state": str(rng.state)}
	return out


## 只接受十进制有符号 64 位整数。避免 String.to_int() 对超界数字先报引擎错再返回 0。
static func _parse_signed_int64(text: String) -> Dictionary:
	if text.is_empty():
		return {"ok": false, "error": "state 是空字符串"}
	var negative: bool = text.begins_with("-")
	var digits: String = text.substr(1) if negative else text
	if digits.is_empty():
		return {"ok": false, "error": "state 缺少数字"}
	for i in range(digits.length()):
		var code: int = digits.unicode_at(i)
		if code < 48 or code > 57:
			return {"ok": false, "error": "state 含非数字字符"}
	while digits.length() > 1 and digits.begins_with("0"):
		digits = digits.substr(1)
	if digits.length() > 19:
		return {"ok": false, "error": "state 超出有符号 64 位整数范围"}
	var limit: String = "9223372036854775808" if negative else "9223372036854775807"
	if digits.length() == 19 and digits > limit:
		return {"ok": false, "error": "state 超出有符号 64 位整数范围"}
	if digits == "0":
		negative = false
	var canonical: String = ("-" if negative else "") + digits
	return {"ok": true, "error": "", "value": canonical.to_int(), "text": canonical}


func restore(data: Dictionary) -> Dictionary:
	if typeof(data) != TYPE_DICTIONARY:
		return {"ok": false, "error": "rng 必须是字典"}
	# W1 的随机流总是完整存在（7 个域）；缺域/多域都视为损坏或版本不匹配。
	if data.size() != DOMAINS.size():
		return {"ok": false, "error": "rng 必须恰好包含 7 个已定义随机域"}
	for domain in data.keys():
		if typeof(domain) != TYPE_STRING or not is_valid_domain(domain):
			return {"ok": false, "error": "rng 含未知随机域：%s" % str(domain)}
	var created: Dictionary = {}
	for domain in DOMAINS:
		if not data.has(domain):
			return {"ok": false, "error": "rng 缺少随机域：%s" % domain}
		var entry: Variant = data[domain]
		if typeof(entry) != TYPE_DICTIONARY:
			return {"ok": false, "error": "rng.%s 必须是字典" % domain}
		if not entry.has("seed") or not ValueUtils.is_integral(entry["seed"]):
			return {"ok": false, "error": "rng.%s.seed 必须为整数" % domain}
		if not entry.has("state"):
			return {"ok": false, "error": "rng.%s 缺少 state" % domain}
		var st: Variant = entry["state"]
		if typeof(st) != TYPE_STRING and not ValueUtils.is_integral(st):
			return {"ok": false, "error": "rng.%s.state 必须为字符串或整数" % domain}
		var seed_v: int = int(entry["seed"])
		if seed_v < 0 or seed_v > 0x7FFFFFFF:
			return {"ok": false, "error": "rng.%s.seed 越界" % domain}
		if seed_v != domain_seed(domain):
			return {"ok": false, "error": "rng.%s.seed 与基础种子派生值不一致" % domain}
		var state_s: String = str(st)
		var parsed: Dictionary = _parse_signed_int64(state_s)
		if not bool(parsed.get("ok", false)):
			return {"ok": false, "error": "rng.%s.%s" % [domain, str(parsed.get("error", "state 非法"))]}
		var rng: RandomNumberGenerator = RandomNumberGenerator.new()
		rng.seed = seed_v
		rng.state = int(parsed["value"])
		created[domain] = rng
	_streams = created
	return {"ok": true, "error": ""}
