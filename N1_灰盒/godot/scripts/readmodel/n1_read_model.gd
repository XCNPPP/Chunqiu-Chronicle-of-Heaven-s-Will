class_name N1ReadModel
extends RefCounted
## N1 只读模型构建器：从会话提供的只读视图（纯 JSON 值）构建契约 §4.1 顶层键。
## 纯函数，无实例状态；返回值全部为纯 JSON 值（无 Callable/RefCounted/Node），深拷贝出口。
## 内部不持有会话对象，只接收一份已经过深拷贝/只读委托的 view 字典。

const SCHEMA_VERSION := 1
const SOURCE := "real_rules"


## view 约定键：meta / clock / fiscal / w4_report / granary / receipts / modules。
## modules（M2 起）：{模块名: 该模块 read_model_fragment() 的返回}；
##   模块片段按其键名提供 "officials" / "budget" / "ai" / "destiny" 等只读 section，
##   以及可选 "headline_extra"（键不冲突时并入 headline）。
## sections 为空返回全部顶层键；否则只返回请求的 section（外加 schema_version）。
static func build(view: Dictionary, sections: Array = []) -> Dictionary:
	var mods: Dictionary = _modules_view(view)
	var full: Dictionary = {
		"schema_version": SCHEMA_VERSION,
		"meta": _build_meta(view, mods),
		"clock": _build_clock(view),
		"available": _build_available(mods),
		"headline": _build_headline(view, mods),
		"granary": _build_granary(view, mods),
		"finance": _build_finance(view, mods),
		"officials": _module_section(mods, ["officials"], "officials", "S05 未接官员模块"),
		"destiny": _module_section(mods, ["destiny", "n1_destiny"], "destiny", "S02 未接天意模块"),
		"ai": _module_section(mods, ["ai", "n1_ai"], "ai", "S02 未接 AI 国君模块"),
		"timeline": _build_timeline(view, mods),
	}
	# M3 W1：仅当 works 模块片段存在时才加入顶层 works 段（未接线 → 旧形状不变）
	var works_sec: Dictionary = _find_section(mods, ["works"], "works")
	if not works_sec.is_empty():
		full["works"] = _module_section(mods, ["works"], "works", "S09 未接仓廪工程模块")
	# M3 W2：仅当 market 模块片段存在时才加入顶层 market 段（未接线 → 旧形状不变）
	var market_sec: Dictionary = _find_section(mods, ["market"], "market")
	if not market_sec.is_empty():
		full["market"] = _module_section(mods, ["market"], "market", "S10 未接粮价官市模块")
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


static func _modules_view(view: Dictionary) -> Dictionary:
	var m = view.get("modules", {})
	if typeof(m) == TYPE_DICTIONARY:
		return m
	return {}


## 取得某模块片段里的 section 字典（不检查 available）；找不到返回 {}。
static func _find_section(mods: Dictionary, module_names: Array, key: String) -> Dictionary:
	for mname in module_names:
		var frag = mods.get(str(mname), {})
		if typeof(frag) != TYPE_DICTIONARY:
			continue
		var sec = (frag as Dictionary).get(key, null)
		if typeof(sec) == TYPE_DICTIONARY:
			return sec
	return {}


## 把模块 section 合入顶层：模块已提供且 available=true → 深拷贝；否则 _unavailable(原因)。
static func _module_section(mods: Dictionary, module_names: Array, key: String, missing_reason: String) -> Dictionary:
	var sec: Dictionary = _find_section(mods, module_names, key)
	if sec.is_empty():
		return _unavailable(missing_reason)
	if bool(sec.get("available", false)):
		return sec.duplicate(true)
	return _unavailable(str(sec.get("not_available_reason", missing_reason)))


static func _module_available(mods: Dictionary, module_names: Array, key: String) -> bool:
	var sec: Dictionary = _find_section(mods, module_names, key)
	return not sec.is_empty() and bool(sec.get("available", false))


static func _build_meta(view: Dictionary, mods: Dictionary) -> Dictionary:
	var m: Dictionary = view.get("meta", {})
	return {
		"source": SOURCE,
		"fixture": false,
		"read_only": true,
		"session_schema_version": SCHEMA_VERSION,
		"seed": int(m.get("seed", 0)),
		"nation_id": str(m.get("nation_id", "")),
		"rule_versions": {
			"w4_schema": 1,
			"w5": 1 if _module_available(mods, ["officials"], "officials") else 0,
			"w6": 1 if _module_available(mods, ["ai", "n1_ai"], "ai") else 0,
			"w7": 1 if _module_available(mods, ["destiny", "n1_destiny"], "destiny") else 0,
		},
	}


static func _build_clock(view: Dictionary) -> Dictionary:
	var c: Dictionary = view.get("clock", {})
	return {
		"year": int(c.get("year", 0)),
		"month": int(c.get("month", 0)),
		"day": int(c.get("day", 0)),
		"days_elapsed": int(c.get("days_elapsed", 0)),
	}


static func _build_available(mods: Dictionary) -> Dictionary:
	return {
		"granary": true,
		"finance": true,
		"officials": _module_available(mods, ["officials"], "officials"),
		"destiny": _module_available(mods, ["destiny", "n1_destiny"], "destiny"),
		"ai": _module_available(mods, ["ai", "n1_ai"], "ai"),
		"works": _module_available(mods, ["works"], "works"),
		"market": _module_available(mods, ["market"], "market"),
	}


static func _sum_int_map(m: Variant) -> int:
	var total: int = 0
	if typeof(m) != TYPE_DICTIONARY:
		return 0
	for k in (m as Dictionary).keys():
		total += int(m[k])
	return total


static func _build_headline(view: Dictionary, mods: Dictionary) -> Dictionary:
	var f: Dictionary = view.get("fiscal", {})
	var h: Dictionary = {
		"treasury_cash_qian": int(f.get("treasury_cash_qian", 0)),
		"treasury_grain_total": int(f.get("treasury_grain_he", 0)),
		"private_cash_qian_total": _sum_int_map(f.get("private_cash_qian_by_region", {})),
		"tax_due_qian_ytd": null,
		"tax_collected_qian_ytd": null,
		"tax_arrears_qian_asof": _sum_int_map(f.get("tax_arrears_cash", {})),
	}
	# 模块的 headline_extra：只补核心字段里没有的键（核心字段由财政状态唯一决定，不被覆盖）。
	var mnames: Array = mods.keys()
	mnames.sort()
	for mname in mnames:
		var frag = mods[mname]
		if typeof(frag) != TYPE_DICTIONARY:
			continue
		var extra = (frag as Dictionary).get("headline_extra", {})
		if typeof(extra) != TYPE_DICTIONARY:
			continue
		for k in (extra as Dictionary).keys():
			if not h.has(k) and typeof(k) == TYPE_STRING:
				var v = extra[k]
				if typeof(v) == TYPE_DICTIONARY or typeof(v) == TYPE_ARRAY:
					h[k] = (v as Variant).duplicate(true)
				else:
					h[k] = v
	return h


static func _build_granary(view: Dictionary, mods: Dictionary = {}) -> Dictionary:
	var g: Dictionary = view.get("granary", {})
	var regions: Array = []
	for r in g.get("regions", []):
		if typeof(r) == TYPE_DICTIONARY:
			regions.append((r as Dictionary).duplicate(true))
	var out: Dictionary = {
		"available": true,
		"source": SOURCE,
		"total_stock": int(g.get("total_stock", 0)),
		"regions": regions,
	}
	# M3 W1：works 可用时投影容量加成（不改 regions[].capacity 原值）
	if _module_available(mods, ["works"], "works"):
		var cb = _find_section(mods, ["works"], "works").get("capacity_bonus_by_region", null)
		if typeof(cb) == TYPE_DICTIONARY:
			var bonus: Dictionary = {}
			for k in (cb as Dictionary).keys():
				bonus[str(k)] = int((cb as Dictionary)[k])
			out["granary_capacity_bonus_by_region"] = bonus
	return out


static func _build_finance(view: Dictionary, mods: Dictionary) -> Dictionary:
	var out: Dictionary = {
		"scope": "w4_01_only",
		"source": SOURCE,
		"fiscal": (view.get("fiscal", {}) as Dictionary).duplicate(true),
		"w4_report": (view.get("w4_report", {}) as Dictionary).duplicate(true),
	}
	# S08 起：预算模块提供 finance 子块（键 "budget"）；模块未接入时不加此键（M1 形状不变）。
	var budget_sec: Dictionary = _find_section(mods, ["budget"], "budget")
	if not budget_sec.is_empty():
		out["budget"] = budget_sec.duplicate(true) if bool(budget_sec.get("available", false)) else _unavailable(str(budget_sec.get("not_available_reason", "预算模块不可用")))
	# M3 W1：works 模块提供 finance 子块（模块未接入时不加此键）
	var works_sec: Dictionary = _find_section(mods, ["works"], "works")
	if not works_sec.is_empty():
		out["works"] = works_sec.duplicate(true) if bool(works_sec.get("available", false)) else _unavailable(str(works_sec.get("not_available_reason", "仓廪工程模块不可用")))
	# M3 W2：market 模块提供 finance 子块（模块未接入时不加此键）
	var market_sec: Dictionary = _find_section(mods, ["market"], "market")
	if not market_sec.is_empty():
		out["market"] = market_sec.duplicate(true) if bool(market_sec.get("available", false)) else _unavailable(str(market_sec.get("not_available_reason", "粮价官市模块不可用")))
	return out


static func _build_timeline(view: Dictionary, mods: Dictionary = {}) -> Array:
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
	# S07：合并模块 timeline_extra（天意/AI 纪要等），按 request_id 回填成功回执的 receipt_id；
	# 未接入任何带 timeline_extra 的模块时形状与旧版完全一致（仅回执条目、按 days_elapsed 稳定排序）。
	var req_to_receipt: Dictionary = {}
	for r in receipts:
		if typeof(r) != TYPE_DICTIONARY:
			continue
		var rd2: Dictionary = r
		var rid: String = str(rd2.get("receipt_id", ""))
		var reqid: String = str(rd2.get("request_id", ""))
		if rid == "" or reqid == "":
			continue
		if str(rd2.get("status", "effective")) != "effective":
			continue
		if req_to_receipt.has(reqid):
			req_to_receipt[reqid] = ""  # 同 request_id 多条成功回执：歧义，不回填
		else:
			req_to_receipt[reqid] = rid
	var mnames: Array = mods.keys()
	mnames.sort()
	for mname in mnames:
		var frag = mods[mname]
		if typeof(frag) != TYPE_DICTIONARY:
			continue
		var extra = (frag as Dictionary).get("timeline_extra", [])
		if typeof(extra) != TYPE_ARRAY:
			continue
		for e in (extra as Array):
			if typeof(e) != TYPE_DICTIONARY:
				continue
			var ed: Dictionary = (e as Dictionary).duplicate(true)
			ed["tick"] = ((ed.get("tick", {}) as Dictionary) if ed.get("tick", {}) is Dictionary else {}).duplicate(true)
			ed["kind"] = str(ed.get("kind", ""))
			ed["source"] = str(ed.get("source", ""))
			ed["actor"] = str(ed.get("actor", ""))
			ed["text"] = str(ed.get("text", ""))
			ed["receipt_id"] = str(ed.get("receipt_id", ""))
			if not ed.has("visibility"):
				ed["visibility"] = "public"
			if not ed.has("cause_code"):
				ed["cause_code"] = ""
			var req2: String = str(ed.get("request_id", ""))
			if ed["receipt_id"] == "" and req2 != "" and req_to_receipt.has(req2):
				ed["receipt_id"] = str(req_to_receipt[req2])
			out.append(ed)
	# 稳定排序：先按 days_elapsed，再按原序（先回执后模块补充）。
	for i in range(out.size()):
		out[i]["_order"] = i
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var at: Dictionary = a["tick"]
		var bt: Dictionary = b["tick"]
		var ad: int = int(at.get("days_elapsed", 0))
		var bd: int = int(bt.get("days_elapsed", 0))
		if ad != bd:
			return ad < bd
		return int(a.get("_order", 0)) < int(b.get("_order", 0)))
	for e2 in out:
		(e2 as Dictionary).erase("_order")
	return out
