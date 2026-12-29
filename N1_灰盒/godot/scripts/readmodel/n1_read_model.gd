class_name N1ReadModel
extends RefCounted
## N1 只读模型构建器：从会话提供的只读视图（纯 JSON 值）构建契约 §4.1 顶层键。
## 纯函数，无实例状态；返回值全部为纯 JSON 值（无 Callable/RefCounted/Node），深拷贝出口。
## 内部不持有会话对象，只接收一份已经过深拷贝/只读委托的 view 字典。

const SCHEMA_VERSION := 1
const SOURCE := "real_rules"


## view 约定键：meta / clock / fiscal / w4_report / granary / receipts。
## sections 为空返回全部顶层键；否则只返回请求的 section（外加 schema_version）。
static func build(view: Dictionary, sections: Array = []) -> Dictionary:
	var full: Dictionary = {
		"schema_version": SCHEMA_VERSION,
		"meta": _build_meta(view),
		"clock": _build_clock(view),
		"available": _build_available(),
		"headline": _build_headline(view),
		"granary": _build_granary(view),
		"finance": _build_finance(view),
		"officials": _unavailable("S02 未接官员模块"),
		"destiny": _unavailable("S02 未接天意模块"),
		"ai": _unavailable("S02 未接 AI 国君模块"),
		"timeline": _build_timeline(view),
	}
	if sections.is_empty():
		return full
	var out: Dictionary = {"schema_version": SCHEMA_VERSION}
	for s in sections:
		var key: String = str(s)
		if full.has(key):
			out[key] = full[key]
	return out


static func _unavailable(reason: String) -> Dictionary:
	return {"available": false, "not_available_reason": reason, "source": SOURCE}


static func _build_meta(view: Dictionary) -> Dictionary:
	var m: Dictionary = view.get("meta", {})
	return {
		"source": SOURCE,
		"fixture": false,
		"read_only": true,
		"session_schema_version": SCHEMA_VERSION,
		"seed": int(m.get("seed", 0)),
		"nation_id": str(m.get("nation_id", "")),
		"rule_versions": {"w4_schema": 1, "w5": 0, "w6": 0, "w7": 0},
	}


static func _build_clock(view: Dictionary) -> Dictionary:
	var c: Dictionary = view.get("clock", {})
	return {
		"year": int(c.get("year", 0)),
		"month": int(c.get("month", 0)),
		"day": int(c.get("day", 0)),
		"days_elapsed": int(c.get("days_elapsed", 0)),
	}


static func _build_available() -> Dictionary:
	return {
		"granary": true,
		"finance": true,
		"officials": false,
		"destiny": false,
		"ai": false,
		"works": false,
		"market": false,
	}


static func _sum_int_map(m: Variant) -> int:
	var total: int = 0
	if typeof(m) != TYPE_DICTIONARY:
		return 0
	for k in (m as Dictionary).keys():
		total += int(m[k])
	return total


static func _build_headline(view: Dictionary) -> Dictionary:
	var f: Dictionary = view.get("fiscal", {})
	return {
		"treasury_cash_qian": int(f.get("treasury_cash_qian", 0)),
		"treasury_grain_total": int(f.get("treasury_grain_he", 0)),
		"private_cash_qian_total": _sum_int_map(f.get("private_cash_qian_by_region", {})),
		"tax_due_qian_ytd": null,
		"tax_collected_qian_ytd": null,
		"tax_arrears_qian_asof": _sum_int_map(f.get("tax_arrears_cash", {})),
	}


static func _build_granary(view: Dictionary) -> Dictionary:
	var g: Dictionary = view.get("granary", {})
	var regions: Array = []
	for r in g.get("regions", []):
		if typeof(r) == TYPE_DICTIONARY:
			regions.append((r as Dictionary).duplicate(true))
	return {
		"available": true,
		"source": SOURCE,
		"total_stock": int(g.get("total_stock", 0)),
		"regions": regions,
	}


static func _build_finance(view: Dictionary) -> Dictionary:
	return {
		"scope": "w4_01_only",
		"source": SOURCE,
		"fiscal": (view.get("fiscal", {}) as Dictionary).duplicate(true),
		"w4_report": (view.get("w4_report", {}) as Dictionary).duplicate(true),
	}


static func _build_timeline(view: Dictionary) -> Array:
	var out: Array = []
	var receipts: Array = view.get("receipts", [])
	for r in receipts:
		if typeof(r) != TYPE_DICTIONARY:
			continue
		var rd: Dictionary = r
		var tick: Dictionary = rd.get("tick", {})
		out.append({
			"tick": tick.duplicate(true),
			"kind": str(rd.get("kind", "")),
			"source": str(rd.get("source", "gateway")),
			"actor": str(rd.get("actor", "")),
			"text": str(rd.get("message", "")),
			"receipt_id": str(rd.get("receipt_id", "")),
			"cause_code": str(rd.get("code", "")),
			"visibility": "public",
		})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var at: Dictionary = a["tick"]
		var bt: Dictionary = b["tick"]
		return int(at.get("days_elapsed", 0)) < int(bt.get("days_elapsed", 0)))
	return out
