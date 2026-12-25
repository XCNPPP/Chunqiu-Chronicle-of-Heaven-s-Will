extends RefCounted
## 确定性分域随机流：每个领域有独立流，互不消耗对方随机数。
## 存档把 64 位 RNG state 存成十进制字符串，避免 JSON 数字精度丢失。

const ValueUtils = preload("res://godot/scripts/core/value_utils.gd")

const DOMAINS := ["weather", "pest", "illness", "official_mistake", "market", "event", "misc"]

var _base_seed: int = 1
var _streams: Dictionary = {}  # domain(String) -> RandomNumberGenerator


func _init(base_seed: int = 1) -> void:
	_base_seed = abs(int(base_seed)) & 0x7FFFFFFF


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
		var rng: RandomNumberGenerator = RandomNumberGenerator.new()
		rng.seed = domain_seed(domain)
		_streams[domain] = rng
	return _streams[domain] as RandomNumberGenerator


func snapshot() -> Dictionary:
	var out: Dictionary = {}
	var keys: Array = _streams.keys()
	keys.sort()
	for domain in keys:
		var rng: RandomNumberGenerator = _streams[domain] as RandomNumberGenerator
		out[domain] = {"seed": int(rng.seed), "state": str(rng.state)}
	return out


func restore(data: Dictionary) -> Dictionary:
	if typeof(data) != TYPE_DICTIONARY:
		return {"ok": false, "error": "rng 必须是字典"}
	var created: Dictionary = {}
	for domain in data.keys():
		if typeof(domain) != TYPE_STRING or not is_valid_domain(domain):
			return {"ok": false, "error": "rng 含未知随机域：%s" % str(domain)}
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
		var state_s: String = str(st)
		if not state_s.is_valid_int():
			return {"ok": false, "error": "rng.%s.state 不是合法整数" % domain}
		var rng: RandomNumberGenerator = RandomNumberGenerator.new()
		rng.seed = seed_v
		rng.state = state_s.to_int()
		created[domain] = rng
	_streams = created
	return {"ok": true, "error": ""}
