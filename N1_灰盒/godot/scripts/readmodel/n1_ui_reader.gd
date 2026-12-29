extends RefCounted
## S03 只读投影 helper：把真实 N1ReadModel 快照（纯 Dictionary）整理成三页可渲染的纯 JSON 字典。
## 纯静态函数、无状态；不读夹具、不写规则、不持有会话对象；页面只拿到这里产出的纯数据深拷贝。
## 所有数值都带 field（N1ReadModel 内的读取路径）与 note（真实规则来源/缺口原因），页面不得自行补算规则值。

const REGION_NAMES := {
	"qin_qixi": "岐西",
	"qin_weibei": "渭北",
	"jin_fenghui": "汾浍",
	"jin_jinbeiyuan": "晋北原",
	"qi_haibin": "海滨",
	"qi_linzi": "临淄",
	"chu_jianghan": "江汉",
	"chu_yunmeng": "云梦",
}
const REGION_ORDER: Array[String] = ["qin_qixi", "qin_weibei", "jin_fenghui", "jin_jinbeiyuan", "qi_haibin", "qi_linzi", "chu_jianghan", "chu_yunmeng"]
const LEDGER_KIND_LABELS := {
	"monthly_poll_assess": "当月赋税评定",
	"monthly_poll_collect": "当月赋税征收",
	"corvee_lock_year": "徭役年初锁定",
	"corvee_consume": "徭役使用",
	"rent_settled": "田租结算",
	"tax_policy_set": "税率调整",
	"tax_waiver_apply": "减免",
	"tax_defer_apply": "缓缴",
}


static func _dict(v: Variant) -> Dictionary:
	return (v as Dictionary) if v is Dictionary else {}


static func _arr(v: Variant) -> Array:
	return (v as Array) if v is Array else []


static func _is_num(v: Variant) -> bool:
	return typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT


static func _num_str(v: Variant) -> String:
	if not _is_num(v):
		return "未提供"
	if typeof(v) == TYPE_INT:
		return str(int(v))
	var f: float = float(v)
	if absf(f - round(f)) < 0.0001:
		return str(int(round(f)))
	return "%.2f" % f


static func _sum(rows: Array, key: String) -> int:
	var total: int = 0
	for raw in rows:
		if raw is Dictionary:
			var v: Variant = (raw as Dictionary).get(key)
			if _is_num(v):
				total += int(v)
	return total


static func _row(label: String, value_text: String, field: String, note: String = "") -> Dictionary:
	return {"label": label, "value": value_text, "field": field, "note": note}


static func region_name(region_id: String, fallback: String = "") -> String:
	if REGION_NAMES.has(region_id):
		return str(REGION_NAMES[region_id])
	if not fallback.is_empty():
		return fallback
	return region_id


static func _ordered_ids(keys: Array) -> Array:
	var out: Array = []
	for rid in REGION_ORDER:
		if keys.has(rid):
			out.append(rid)
	for raw in keys:
		var rid: String = str(raw)
		if not out.has(rid):
			out.append(rid)
	return out


static func _poll_total_text(poll: Dictionary, key: String, unit: String, empty_text: String) -> String:
	if poll.is_empty():
		return empty_text
	var rows: Array = []
	for raw in poll.values():
		if raw is Dictionary:
			rows.append(raw)
	return "%s %s" % [_num_str(_sum(rows, key)), unit]


static func _map_brief(mapping: Dictionary, unit: String, empty_text: String = "未记录（空字典）") -> String:
	if mapping.is_empty():
		return empty_text
	var nonzero: Array = []
	var zero_names: Array = []
	for raw_key in _ordered_ids(mapping.keys()):
		var rid: String = str(raw_key)
		var v: Variant = mapping.get(rid)
		var shown: String = region_name(rid) if REGION_NAMES.has(rid) else rid
		if _is_num(v) and int(v) != 0:
			nonzero.append("%s %s%s" % [shown, _num_str(v), unit])
		else:
			zero_names.append(shown)
	var text: String = " ｜ ".join(nonzero) if not nonzero.is_empty() else "全部为 0"
	if not zero_names.is_empty():
		text += "（其余 %d 区为 0）" % zero_names.size()
	return text


static func _dict_brief(mapping: Dictionary, empty_text: String = "未记录（空字典）") -> String:
	if mapping.is_empty():
		return empty_text
	var parts: Array = []
	for key in mapping.keys():
		parts.append("%s=%s" % [str(key), str(mapping[key])])
	return " ｜ ".join(parts)


static func _date_label(clock: Dictionary) -> String:
	var year: int = int(clock.get("year", 0))
	var month: int = int(clock.get("month", 0))
	var day: int = int(clock.get("day", 0))
	var ytext: String = "公元前 %d 年" % (-year) if year <= 0 else "公元 %d 年" % year
	return "%s %d 月 %d 日" % [ytext, month, day]


static func _season(month: int) -> String:
	if month >= 1 and month <= 3:
		return "春"
	if month >= 4 and month <= 6:
		return "夏"
	if month >= 7 and month <= 9:
		return "秋"
	if month >= 10 and month <= 12:
		return "冬"
	return "未知"


## 未接/不可用投影：shell 在 session 未注入、factory 失败、ReadModel 缺字段时调用。
static func unavailable(reason: String) -> Dictionary:
	var why: String = reason.strip_edges()
	if why.is_empty():
		why = "未注入 N1 会话（N1ReadModel 不可用）"
	return {
		"ok": false,
		"reason": why,
		"meta": {},
		"clock": {},
		"pages": {
			"overview": {"ok": false, "reason": why},
			"granary": {"ok": false, "reason": why},
			"finance": {"ok": false, "reason": why},
		},
	}


## 把 N1ReadModel 快照投影为三页纯数据。read_model 不是字典或缺核心字段 → 返回 unavailable 结构（带原因）。
static func project(read_model: Variant) -> Dictionary:
	if not (read_model is Dictionary):
		return unavailable("ReadModel 快照无数据：session.read_model() 未返回字典")
	var rm: Dictionary = read_model as Dictionary
	for key in ["available", "clock", "headline", "granary", "finance"]:
		if not rm.has(key):
			return unavailable("ReadModel 快照缺少字段：%s" % key)
	var avail: Dictionary = _dict(rm.get("available"))
	var meta: Dictionary = _dict(rm.get("meta"))
	var clock: Dictionary = _dict(rm.get("clock"))
	var headline: Dictionary = _dict(rm.get("headline"))
	var granary: Dictionary = _dict(rm.get("granary"))
	var finance: Dictionary = _dict(rm.get("finance"))
	var fiscal: Dictionary = _dict(finance.get("fiscal"))
	var clock_view: Dictionary = {
		"year": int(clock.get("year", 0)),
		"month": int(clock.get("month", 0)),
		"day": int(clock.get("day", 0)),
		"days_elapsed": int(clock.get("days_elapsed", 0)),
		"date_label": _date_label(clock),
		"season": _season(int(clock.get("month", 0))),
		"field": "N1ReadModel.clock",
	}
	var meta_view: Dictionary = {
		"source": str(meta.get("source", "未提供")),
		"fixture": bool(meta.get("fixture", false)),
		"read_only": bool(meta.get("read_only", false)),
		"seed": meta.get("seed"),
		"nation_id": str(meta.get("nation_id", "")),
		"session_schema_version": meta.get("session_schema_version"),
		"rule_versions": _dict(meta.get("rule_versions")),
	}
	return {
		"ok": true,
		"reason": "",
		"meta": meta_view,
		"clock": clock_view,
		"pages": {
			"overview": _build_overview(rm, avail, headline, granary, fiscal),
			"granary": _build_granary(avail, granary, fiscal),
			"finance": _build_finance(avail, finance, fiscal, headline),
		},
	}


# ------------------------------------------------------------------ 国势总览


static func _build_overview(rm: Dictionary, avail: Dictionary, headline: Dictionary, granary: Dictionary, fiscal: Dictionary) -> Dictionary:
	var policy: Dictionary = _dict(fiscal.get("policy"))
	var poll: Dictionary = _dict(fiscal.get("monthly_poll"))
	var poll_rows: Array = []
	for raw in poll.values():
		if raw is Dictionary:
			poll_rows.append(raw)
	var corvee_start: Dictionary = _dict(fiscal.get("corvee_adult_males_year_start"))
	var metrics: Array = []
	metrics.append(_row("国库现金", "%s 钱" % _num_str(headline.get("treasury_cash_qian")), "N1ReadModel.headline.treasury_cash_qian", "真实规则 · W4-01 财政"))
	metrics.append(_row("国库粮（headline）", "%s he" % _num_str(headline.get("treasury_grain_total")), "N1ReadModel.headline.treasury_grain_total", "真实规则 · = finance.fiscal.treasury_grain_he（W4-01 口径）"))
	if bool(granary.get("available", false)):
		metrics.append(_row("粮仓库存合计", "%s he" % _num_str(granary.get("total_stock")), "N1ReadModel.granary.total_stock", "真实规则 · W3 仓储账本（granary_read_view）"))
	metrics.append(_row("民间现金合计", "%s 钱" % _num_str(headline.get("private_cash_qian_total")), "N1ReadModel.headline.private_cash_qian_total", "真实规则 · W4-01 财政"))
	if poll.is_empty():
		metrics.append(_row("户数合计（当月评定）", "未提供（当月尚未评定）", "finance.fiscal.monthly_poll[*].household_count", "monthly_poll 为空：每月 15 日评定后才产生"))
		metrics.append(_row("成年男合计（当月评定）", "未提供（当月尚未评定）", "finance.fiscal.monthly_poll[*].adult_count", "monthly_poll 为空：每月 15 日评定后才产生"))
	else:
		metrics.append(_row("户数合计（页面汇总）", "%s 户" % _num_str(_sum(poll_rows, "household_count")), "finance.fiscal.monthly_poll[*].household_count", "页面汇总（非规则字段）· 逐区相加"))
		metrics.append(_row("成年男合计（页面汇总）", "%s 人" % _num_str(_sum(poll_rows, "adult_count")), "finance.fiscal.monthly_poll[*].adult_count", "页面汇总（非规则字段）· 逐区相加"))
	metrics.append(_row("年初徭役成年男（页面汇总）", "%s 人" % _num_str(_poll_total_from_map(corvee_start)), "finance.fiscal.corvee_adult_males_year_start", "页面汇总（非规则字段）· 年初锁定值逐区相加"))
	metrics.append(_row("欠税（截至当前）", "%s 钱" % _num_str(headline.get("tax_arrears_qian_asof")), "N1ReadModel.headline.tax_arrears_qian_asof", "真实规则 · W4-01 财政"))

	var fiscal_summary: Array = []
	if poll.is_empty():
		fiscal_summary.append(_row("当月赋税评定", "未提供（monthly_poll 为空：当日未到或未做每月 15 日评定）", "finance.fiscal.monthly_poll", "真实字段为空字典，不伪造 0"))
	else:
		var nonzero_count: int = 0
		for row in poll_rows:
			var any_nonzero: bool = false
			for k in ["adult_count", "household_count", "base_due_qian", "collectible_due_qian", "gross_paid_qian", "net_treasury_qian", "fee_qian", "unpaid_qian", "waived_qian", "deferred_qian"]:
				if _is_num((row as Dictionary).get(k)) and int((row as Dictionary).get(k)) != 0:
					any_nonzero = true
			if any_nonzero:
				nonzero_count += 1
		fiscal_summary.append(_row("当月赋税评定", "%d 区有评定行，%d 区非零" % [poll_rows.size(), nonzero_count], "finance.fiscal.monthly_poll", "真实规则 · W4-01 当月评定"))
		fiscal_summary.append(_row("当月应征合计（页面汇总）", "%s 钱" % _num_str(_sum(poll_rows, "base_due_qian")), "finance.fiscal.monthly_poll[*].base_due_qian", "页面汇总（非规则字段）"))
		fiscal_summary.append(_row("当月可征合计（页面汇总）", "%s 钱" % _num_str(_sum(poll_rows, "collectible_due_qian")), "finance.fiscal.monthly_poll[*].collectible_due_qian", "页面汇总（非规则字段）"))
		fiscal_summary.append(_row("当月实收合计（页面汇总）", "%s 钱" % _num_str(_sum(poll_rows, "gross_paid_qian")), "finance.fiscal.monthly_poll[*].gross_paid_qian", "页面汇总（非规则字段）"))
		fiscal_summary.append(_row("当月入库合计（页面汇总）", "%s 钱" % _num_str(_sum(poll_rows, "net_treasury_qian")), "finance.fiscal.monthly_poll[*].net_treasury_qian", "页面汇总（非规则字段）"))
		fiscal_summary.append(_row("当月征收成本合计（页面汇总）", "%s 钱" % _num_str(_sum(poll_rows, "fee_qian")), "finance.fiscal.monthly_poll[*].fee_qian", "页面汇总（非规则字段）"))
		fiscal_summary.append(_row("当月欠项合计（页面汇总）", "%s 钱" % _num_str(_sum(poll_rows, "unpaid_qian")), "finance.fiscal.monthly_poll[*].unpaid_qian", "页面汇总（非规则字段）"))
	fiscal_summary.append(_row("田租率", "%s bp（%s%%）" % [_num_str(policy.get("land_rent_bp")), _bp_percent(policy.get("land_rent_bp"))], "finance.fiscal.policy.land_rent_bp", "真实规则 · W4-01 政策"))
	fiscal_summary.append(_row("口赋（每成年男）", "%s 钱" % _num_str(policy.get("poll_per_adult_qian")), "finance.fiscal.policy.poll_per_adult_qian", "真实规则 · W4-01 政策"))
	fiscal_summary.append(_row("征收成本", "%s bp（%s%%）" % [_num_str(policy.get("collection_cost_bp")), _bp_percent(policy.get("collection_cost_bp"))], "finance.fiscal.policy.collection_cost_bp", "真实规则 · W4-01 政策"))
	fiscal_summary.append(_row("账本条数", _num_str(fiscal.get("ledger_count")), "finance.fiscal.ledger_count", "真实规则 · W4-01 账本（last_ledger_entries 窗口为最近 ≤20 条）"))
	fiscal_summary.append(_row("田租结算条数", _num_str(fiscal.get("rent_settled_count")), "finance.fiscal.rent_settled_count", "真实规则 · W4-01 账本"))

	var unavailable_metrics: Array = []
	var officials: Dictionary = _dict(rm.get("officials"))
	unavailable_metrics.append(_row("民心 / 支持", "未接 / 不可用", "N1ReadModel.officials / destiny / ai（available=false）", "%s" % str(officials.get("not_available_reason", "规则层未提供民心/支持字段（W5/W6 未接）"))))
	unavailable_metrics.append(_row("本期税收应征（年初至今）", "未提供（null）", "N1ReadModel.headline.tax_due_qian_ytd", "S08 汇总前规则层为 null，不伪造 0"))
	unavailable_metrics.append(_row("本期税收实收（年初至今）", "未提供（null）", "N1ReadModel.headline.tax_collected_qian_ytd", "S08 汇总前规则层为 null，不伪造 0"))

	var timeline: Array = _arr(rm.get("timeline"))
	var recent: Dictionary = {"mode": "none", "note": "", "rows": []}
	if not timeline.is_empty():
		recent["mode"] = "timeline"
		recent["note"] = "最近 5 条治理回执（N1ReadModel.timeline，新→旧，共 %d 条）" % timeline.size()
		var rows: Array = []
		var start: int = maxi(0, timeline.size() - 5)
		for i in range(timeline.size() - 1, start - 1, -1):
			if not (timeline[i] is Dictionary):
				continue
			var item: Dictionary = timeline[i] as Dictionary
			rows.append(_row("#%s %s" % [str(item.get("receipt_id", "")), str(item.get("kind", "回执"))], "%s ｜ tick=%s ｜ source=%s ｜ actor=%s ｜ cause=%s" % [str(item.get("text", "")), str(item.get("tick", "")), str(item.get("source", "")), str(item.get("actor", "")), str(item.get("cause_code", ""))], "N1ReadModel.timeline[%d]" % i, "真实规则回执"))
		recent["rows"] = rows
	else:
		recent["mode"] = "ledger"
		var ledger: Array = _arr(fiscal.get("last_ledger_entries"))
		recent["note"] = "N1ReadModel.timeline 为空（0 条治理回执：本会话未提交治理意图，页面只读不提交）；改列 W4-01 账本最近 5 条真实记录（新→旧），不推断因果"
		var rows2: Array = []
		var start2: int = maxi(0, ledger.size() - 5)
		for i in range(ledger.size() - 1, start2 - 1, -1):
			if not (ledger[i] is Dictionary):
				continue
			var e: Dictionary = ledger[i] as Dictionary
			var kind: String = str(e.get("kind", ""))
			var detail: Array = ["clock=%s" % str(e.get("clock", ""))]
			if e.has("region_id"):
				detail.append("region=%s(%s)" % [region_name(str(e.get("region_id", ""))), str(e.get("region_id", ""))])
			if e.has("ym"):
				detail.append("ym=%s" % str(e.get("ym", "")))
			if e.has("year") and not e.has("ym"):
				detail.append("year=%s" % str(e.get("year", "")))
			rows2.append(_row("#%s %s" % [str(e.get("seq", "")), kind], "%s ｜ %s" % [str(LEDGER_KIND_LABELS.get(kind, kind)), " ｜ ".join(detail)], "finance.fiscal.last_ledger_entries[%d]" % i, "真实规则 · W4-01 账本条目"))
		recent["rows"] = rows2
		if rows2.is_empty():
			recent["note"] = "timeline 为空，且 W4-01 账本窗口（last_ledger_entries）也为空"

	return {
		"ok": true,
		"reason": "",
		"metrics": metrics,
		"fiscal_summary": fiscal_summary,
		"unavailable": unavailable_metrics,
		"recent": recent,
		"gaps": [
			"民心/支持：规则层未提供（N1ReadModel.officials/destiny/ai.available=false）",
			"本期税收应征/实收（年初至今）：headline.tax_due_qian_ytd / tax_collected_qian_ytd 为 null（S08 再接）",
			"本期财政支出：W4-01 未提供支出汇总字段（S08 再接）",
			"人口/户数/劳力：仅 W4-01 当月评定行（monthly_poll）与徭役年初锁定字段可用；无独立人口视图",
		],
	}


static func _bp_percent(v: Variant) -> String:
	if not _is_num(v):
		return "未提供"
	var bp: float = float(v)
	return "%.1f" % (bp / 100.0)


static func _poll_total_from_map(mapping: Dictionary) -> int:
	var total: int = 0
	for raw in mapping.values():
		if _is_num(raw):
			total += int(raw)
	return total


# ------------------------------------------------------------------ 粮仓 / 田亩


static func _build_granary(avail: Dictionary, granary: Dictionary, fiscal: Dictionary) -> Dictionary:
	var g_avail: bool = bool(avail.get("granary", false))
	if not g_avail or not bool(granary.get("available", false)):
		var why: String = "N1ReadModel.available.granary=false 或 granary.available=false：W3 仓储账本未接入"
		return {"ok": false, "reason": why, "gaps": []}
	var regions: Array = _arr(granary.get("regions"))
	var summary: Array = []
	var cap_total: int = 0
	var loss_total: int = 0
	var stock_from_regions: int = 0
	for raw in regions:
		if raw is Dictionary:
			var r: Dictionary = raw as Dictionary
			if _is_num(r.get("capacity")):
				cap_total += int(r.get("capacity"))
			if _is_num(r.get("loss_ytd")):
				loss_total += int(r.get("loss_ytd"))
			if _is_num(r.get("stock")):
				stock_from_regions += int(r.get("stock"))
	var total_stock: Variant = granary.get("total_stock")
	summary.append(_row("总库存", "%s he" % _num_str(total_stock), "N1ReadModel.granary.total_stock", "真实规则 · W3 仓储账本（granary_read_view）"))
	summary.append(_row("总仓容（页面汇总）", "%s he" % _num_str(cap_total), "N1ReadModel.granary.regions[*].capacity", "页面汇总（非规则字段）· 逐区相加"))
	var ratio_text: String = "未提供（仓容为 0）"
	if cap_total > 0 and _is_num(total_stock):
		ratio_text = "%.1f%%（总库存/总仓容）" % (100.0 * float(total_stock) / float(cap_total))
	summary.append(_row("库存 / 仓容（页面派生）", ratio_text, "N1ReadModel.granary.total_stock ÷ granary.regions[*].capacity", "页面派生比率（非规则字段）"))
	summary.append(_row("区域数", "%d 区" % regions.size(), "N1ReadModel.granary.regions", "真实规则 · 仅返回 W3 有仓储状态的区"))
	summary.append(_row("本年损耗合计（页面汇总）", "%s he" % _num_str(loss_total), "N1ReadModel.granary.regions[*].loss_ytd", "页面汇总（非规则字段）· 逐区相加"))
	var change_null: bool = true
	for raw in regions:
		if raw is Dictionary and (raw as Dictionary).get("stock_change_ytd") != null:
			change_null = false
	summary.append(_row("本年库存净变动", "未提供（stock_change_ytd 为 null）" if change_null else "见分区明细", "N1ReadModel.granary.regions[*].stock_change_ytd", "W3 只读视图该字段为 null；不推算"))
	summary.append(_row("库存与分区合计核对", "一致（%s = %s）" % [_num_str(total_stock), _num_str(stock_from_regions)] if _is_num(total_stock) and int(total_stock) == stock_from_regions else "不一致（total_stock=%s，分区合计=%s）" % [_num_str(total_stock), _num_str(stock_from_regions)], "N1ReadModel.granary.total_stock vs regions[*].stock", "页面核对（非规则字段）"))

	var region_views: Array = []
	var account_keys: Array = ["general", "seed", "relief", "military"]
	var account_labels: Dictionary = {"general": "分账 · 一般", "seed": "分账 · 种子", "relief": "分账 · 赈济", "military": "分账 · 军粮"}
	var per_region_loss: Array = []
	var seed_brief: Array = []
	var military_brief: Array = []
	var relief_brief: Array = []
	var general_brief: Array = []
	for raw in regions:
		if not (raw is Dictionary):
			continue
		var r: Dictionary = raw as Dictionary
		var rid: String = str(r.get("region_id", ""))
		var rname: String = region_name(rid, str(r.get("name", "")))
		var rows: Array = []
		rows.append(_row("库存", "%s he" % _num_str(r.get("stock")), "granary.regions[%s].stock" % rid, "真实规则 · W3"))
		rows.append(_row("仓容", "%s he" % _num_str(r.get("capacity")), "granary.regions[%s].capacity" % rid, "真实规则 · W3"))
		var occ: String = "未提供（仓容为 0）"
		if _is_num(r.get("capacity")) and int(r.get("capacity")) > 0 and _is_num(r.get("stock")):
			occ = "%.1f%%" % (100.0 * float(r.get("stock")) / float(r.get("capacity")))
		rows.append(_row("占用率（页面派生）", occ, "granary.regions[%s].stock ÷ capacity" % rid, "页面派生比率（非规则字段）"))
		var accounts: Dictionary = _dict(r.get("accounts"))
		for key in account_keys:
			rows.append(_row(str(account_labels[key]), "%s he" % _num_str(accounts.get(key)), "granary.regions[%s].accounts.%s" % [rid, key], "真实规则 · W3 分账结存"))
		rows.append(_row("本年损耗", "%s he" % _num_str(r.get("loss_ytd")), "granary.regions[%s].loss_ytd" % rid, "真实规则 · W3 本年损耗事实"))
		rows.append(_row("本年库存变动", "未提供（null）" if r.get("stock_change_ytd") == null else "%s he" % _num_str(r.get("stock_change_ytd")), "granary.regions[%s].stock_change_ytd" % rid, "W3 只读视图该字段为 null"))
		region_views.append({"region_id": rid, "name": rname, "rows": rows})
		per_region_loss.append("%s %s he" % [rname, _num_str(r.get("loss_ytd"))])
		seed_brief.append("%s %s" % [rname, _num_str(accounts.get("seed"))])
		military_brief.append("%s %s" % [rname, _num_str(accounts.get("military"))])
		relief_brief.append("%s %s" % [rname, _num_str(accounts.get("relief"))])
		general_brief.append("%s %s" % [rname, _num_str(accounts.get("general"))])

	var flows: Array = []
	flows.append(_row("本年损耗（真实）", " ｜ ".join(per_region_loss) + "（he）" if not per_region_loss.is_empty() else "未提供（无区域行）", "N1ReadModel.granary.regions[*].loss_ytd", "真实规则 · W3 本年损耗事实"))
	flows.append(_row("本年库存净变动", "未提供（stock_change_ytd=null）", "N1ReadModel.granary.regions[*].stock_change_ytd", "W3 只读视图字段为 null，不推算"))
	flows.append(_row("产出入库", "未提供（字段位保留）", "字段位：W3 分项流水（granary_read_view 未暴露）", "W3 只读视图只返回 stock/capacity/accounts/loss_ytd/stock_change_ytd(null)，无产出入库流水"))
	flows.append(_row("口粮支出", "未提供（字段位保留）", "字段位：W3 口粮消费流水（未暴露）", "W3 只读视图未暴露口粮/消费字段"))
	flows.append(_row("种子支出", "未提供（字段位保留；结存见右）", "字段位：W3 种子流水（未暴露）", "仅分账结存 accounts.seed 可读"))
	flows.append(_row("军粮支出", "未提供（字段位保留；结存见右）", "字段位：W3 军粮流水（未暴露）", "仅分账结存 accounts.military 可读"))
	flows.append(_row("赈济支出", "未提供（字段位保留；结存见右）", "字段位：W3 赈济流水（未暴露）", "仅分账结存 accounts.relief 可读"))
	flows.append(_row("种子结存（真实）", " ｜ ".join(seed_brief) + "（he）" if not seed_brief.is_empty() else "未提供", "N1ReadModel.granary.regions[*].accounts.seed", "真实规则 · W3 分账结存"))
	flows.append(_row("军粮结存（真实）", " ｜ ".join(military_brief) + "（he）" if not military_brief.is_empty() else "未提供", "N1ReadModel.granary.regions[*].accounts.military", "真实规则 · W3 分账结存"))
	flows.append(_row("赈济结存（真实）", " ｜ ".join(relief_brief) + "（he）" if not relief_brief.is_empty() else "未提供", "N1ReadModel.granary.regions[*].accounts.relief", "真实规则 · W3 分账结存"))
	flows.append(_row("一般结存（真实）", " ｜ ".join(general_brief) + "（he）" if not general_brief.is_empty() else "未提供", "N1ReadModel.granary.regions[*].accounts.general", "真实规则 · W3 分账结存"))
	if _is_num(total_stock):
		flows.append(_row("结余（库存合计）", "%s he" % _num_str(total_stock), "N1ReadModel.granary.total_stock", "真实规则 · W3 仓储账本"))

	var poll: Dictionary = _dict(fiscal.get("monthly_poll"))
	var people_rows: Array = []
	if poll.is_empty():
		people_rows.append(_row("当月户数（按区）", "未提供（monthly_poll 为空：当月尚未评定）", "finance.fiscal.monthly_poll[*].household_count", "每月 15 日评定后才有值"))
		people_rows.append(_row("当月成年男（按区）", "未提供（monthly_poll 为空：当月尚未评定）", "finance.fiscal.monthly_poll[*].adult_count", "每月 15 日评定后才有值"))
	else:
		var hh: Array = []
		var ad: Array = []
		for rid in _ordered_ids(poll.keys()):
			var row: Dictionary = _dict(poll.get(rid))
			if int(row.get("household_count", 0)) != 0 or int(row.get("adult_count", 0)) != 0:
				hh.append("%s %s" % [region_name(str(rid)), _num_str(row.get("household_count"))])
				ad.append("%s %s" % [region_name(str(rid)), _num_str(row.get("adult_count"))])
		people_rows.append(_row("当月户数（按区，当月评定）", " ｜ ".join(hh) + "（户）" if not hh.is_empty() else "各区均为 0", "finance.fiscal.monthly_poll[*].household_count", "真实规则 · W4-01 当月评定行（来源 W3 人口）"))
		people_rows.append(_row("当月成年男（按区，当月评定）", " ｜ ".join(ad) + "（人）" if not ad.is_empty() else "各区均为 0", "finance.fiscal.monthly_poll[*].adult_count", "真实规则 · W4-01 当月评定行（来源 W3 人口）"))
	people_rows.append(_row("人均口粮 / 消费摘要", "未提供（字段位保留）", "字段位：W3 人均口粮/消费（只读视图未暴露）", "W3/W4 只读视图无人口粮标准与消费字段，不推算"))
	people_rows.append(_row("田亩 / 地力", "未提供（字段位保留）", "字段位：W3 田亩/地力（N1ReadModel 未包含）", "N1ReadModel.granary 仅含仓储账本，田亩读数未接入"))

	return {
		"ok": true,
		"reason": "",
		"summary": summary,
		"regions": region_views,
		"flows": flows,
		"people": people_rows,
		"gaps": [
			"产出入库 / 口粮支出 / 种子支出 / 军粮支出 / 赈济支出：W3 granary_read_view 未暴露分项流水",
			"stock_change_ytd：W3 只读视图为 null",
			"人均口粮 / 消费摘要：W3 只读视图无消费字段",
			"田亩 / 地力：N1ReadModel 未包含田亩/地力视图（W3 读数未接入）",
		],
	}


# ------------------------------------------------------------------ 财政（W4-01 赋役）


static func _build_finance(avail: Dictionary, finance: Dictionary, fiscal: Dictionary, headline: Dictionary) -> Dictionary:
	var f_avail: bool = bool(avail.get("finance", false))
	var fiscal_ok: bool = bool(fiscal.get("ok", false))
	if not f_avail or not fiscal_ok:
		var why: String = "N1ReadModel.available.finance=false 或 fiscal.ok=false：%s" % str(fiscal.get("message", "W4-01 财政视图不可用"))
		return {"ok": false, "reason": why, "gaps": []}
	var policy: Dictionary = _dict(fiscal.get("policy"))
	var poll: Dictionary = _dict(fiscal.get("monthly_poll"))
	var w4r: Dictionary = _dict(finance.get("w4_report"))

	var policy_rows: Array = []
	policy_rows.append(_row("田租率（land_rent_bp）", "%s bp = %s%%" % [_num_str(policy.get("land_rent_bp")), _bp_percent(policy.get("land_rent_bp"))], "finance.fiscal.policy.land_rent_bp", "真实规则 · W4-01 政策参数"))
	policy_rows.append(_row("口赋（poll_per_adult_qian）", "%s 钱 / 成年男" % _num_str(policy.get("poll_per_adult_qian")), "finance.fiscal.policy.poll_per_adult_qian", "真实规则 · W4-01 政策参数"))
	policy_rows.append(_row("户赋（household_qian）", "%s 钱 / 户" % _num_str(policy.get("household_qian")), "finance.fiscal.policy.household_qian", "真实规则 · W4-01 政策参数"))
	policy_rows.append(_row("征收成本（collection_cost_bp）", "%s bp = %s%%" % [_num_str(policy.get("collection_cost_bp")), _bp_percent(policy.get("collection_cost_bp"))], "finance.fiscal.policy.collection_cost_bp", "真实规则 · W4-01 政策参数"))
	policy_rows.append(_row("徭役（每年每成年男）", "%s 日" % _num_str(policy.get("corvee_days_per_adult_male")), "finance.fiscal.policy.corvee_days_per_adult_male", "真实规则 · W4-01 政策参数"))
	policy_rows.append(_row("徭役月上限（corvee_month_cap_days）", "%s 日" % _num_str(policy.get("corvee_month_cap_days")), "finance.fiscal.policy.corvee_month_cap_days", "真实规则 · W4-01 政策参数"))
	policy_rows.append(_row("每户人口（people_per_household）", "%s 人" % _num_str(policy.get("people_per_household")), "finance.fiscal.policy.people_per_household", "真实规则 · W4-01 政策参数"))
	policy_rows.append(_row("忙月（busy_months）", str(policy.get("busy_months", "未提供")), "finance.fiscal.policy.busy_months", "真实规则 · W4-01 政策参数"))
	policy_rows.append(_row("可役月（corvee_months）", str(policy.get("corvee_months", "未提供")), "finance.fiscal.policy.corvee_months", "真实规则 · W4-01 政策参数"))

	var treasury_rows: Array = []
	treasury_rows.append(_row("国库现金（treasury_cash_qian）", "%s 钱" % _num_str(fiscal.get("treasury_cash_qian")), "finance.fiscal.treasury_cash_qian", "真实规则 · W4-01 财政"))
	treasury_rows.append(_row("国库粮（treasury_grain_he）", "%s he" % _num_str(fiscal.get("treasury_grain_he")), "finance.fiscal.treasury_grain_he", "真实规则 · W4-01 财政（headline.treasury_grain_total 同此字段）"))
	treasury_rows.append(_row("现金费用沉淀（cash_fee_sink_qian）", "%s 钱" % _num_str(fiscal.get("cash_fee_sink_qian")), "finance.fiscal.cash_fee_sink_qian", "真实规则 · W4-01 财政"))
	treasury_rows.append(_row("外部部门现金（external_sector_cash_qian）", "%s 钱" % _num_str(fiscal.get("external_sector_cash_qian")), "finance.fiscal.external_sector_cash_qian", "真实规则 · W4-01 财政"))
	treasury_rows.append(_row("欠税现金（tax_arrears_cash）", "%s 钱" % _num_str(fiscal.get("tax_arrears_cash")), "finance.fiscal.tax_arrears_cash", "真实规则 · W4-01 财政"))
	treasury_rows.append(_row("私人现金分地区（private_cash_qian_by_region）", _map_brief(_dict(fiscal.get("private_cash_qian_by_region")), " 钱", "未提供（空字典）"), "finance.fiscal.private_cash_qian_by_region", "真实规则 · W4-01 财政分地区"))
	treasury_rows.append(_row("徭役成年男（年初锁定）", _map_brief(_dict(fiscal.get("corvee_adult_males_year_start")), " 人"), "finance.fiscal.corvee_adult_males_year_start", "真实规则 · W4-01 徭役年初锁定"))
	treasury_rows.append(_row("徭役使用（corvee_usage）", _map_brief(_dict(fiscal.get("corvee_usage")), " 人日", "未记录（空字典：本会话无 corvee_consume 账本条目）"), "finance.fiscal.corvee_usage", "真实规则 · W4-01"))
	var distress: Dictionary = _dict(fiscal.get("distress"))
	treasury_rows.append(_row("民生压力（distress）", "active=%s ｜ streak=%s ｜ private_vitality_bp=%s ｜ corvee_bp=%s ｜ last_ratio_bp=%s" % [str(distress.get("active", "未提供")), _num_str(distress.get("streak")), _num_str(distress.get("private_vitality_bp")), _num_str(distress.get("corvee_bp")), _num_str(distress.get("last_ratio_bp"))], "finance.fiscal.distress", "真实规则 · W4-01 distress（民生活力，不等同民心/支持）"))
	treasury_rows.append(_row("本期应征（年初至今，headline）", "未提供（null）" if headline.get("tax_due_qian_ytd") == null else "%s 钱" % _num_str(headline.get("tax_due_qian_ytd")), "N1ReadModel.headline.tax_due_qian_ytd", "规则层为 null（S08 汇总前未提供）"))
	treasury_rows.append(_row("本期实收（年初至今，headline）", "未提供（null）" if headline.get("tax_collected_qian_ytd") == null else "%s 钱" % _num_str(headline.get("tax_collected_qian_ytd")), "N1ReadModel.headline.tax_collected_qian_ytd", "规则层为 null（S08 汇总前未提供）"))
	treasury_rows.append(_row("本期支出（年初至今）", "未提供（字段位保留）", "字段位：W4 支出汇总（N1ReadModel 未提供）", "W4-01 只读视图无支出汇总字段（S08 再接）"))

	var poll_fields: Array = ["household_count", "adult_count", "waive_bp", "base_due_qian", "waived_qian", "deferred_qian", "due_deferred_today_qian", "own_due_qian", "collectible_due_qian", "gross_paid_qian", "net_treasury_qian", "fee_qian", "unpaid_qian"]
	var poll_labels: Dictionary = {
		"household_count": "户数",
		"adult_count": "成年男",
		"waive_bp": "减免率（waive_bp）",
		"base_due_qian": "应征（base_due_qian）",
		"waived_qian": "减免（waived_qian）",
		"deferred_qian": "缓缴（deferred_qian）",
		"due_deferred_today_qian": "当日到期缓缴（due_deferred_today_qian）",
		"own_due_qian": "自身应征（own_due_qian）",
		"collectible_due_qian": "可征（collectible_due_qian）",
		"gross_paid_qian": "实收（gross_paid_qian）",
		"net_treasury_qian": "入库（net_treasury_qian）",
		"fee_qian": "征收成本（fee_qian）",
		"unpaid_qian": "欠项（unpaid_qian）",
	}
	var units: Dictionary = {"household_count": " 户", "adult_count": " 人", "waive_bp": " bp"}
	var region_views: Array = []
	var zero_names: Array = []
	var poll_total_rows: Array = []
	var poll_has_values: bool = not poll.is_empty()
	if poll.is_empty():
		var empty_note: String = "未提供（monthly_poll 为空：当月尚未到每月 15 日评定，或尚未评定）"
		poll_total_rows.append(_row("当月赋役合计", empty_note, "finance.fiscal.monthly_poll", "真实字段为空字典；当前月份 current_month=%s" % str(fiscal.get("current_month", ""))))
	else:
		for rid_key in _ordered_ids(poll.keys()):
			var rid: String = str(rid_key)
			var row: Dictionary = _dict(poll.get(rid))
			var has_value: bool = false
			for k in poll_fields:
				if _is_num(row.get(k)) and int(row.get(k)) != 0:
					has_value = true
			if not has_value:
				zero_names.append(region_name(rid))
				continue
			var rows: Array = []
			for k in poll_fields:
				var unit: String = str(units.get(k, " 钱"))
				if k == "waive_bp":
					rows.append(_row(str(poll_labels[k]), "%s bp = %s%%（waive_bp）" % [_num_str(row.get(k)), _bp_percent(row.get(k))], "finance.fiscal.monthly_poll.%s.%s" % [rid, k], "真实规则 · W4-01 当月评定行"))
				elif k == "household_count" or k == "adult_count":
					rows.append(_row(str(poll_labels[k]), "%s%s" % [_num_str(row.get(k)), unit], "finance.fiscal.monthly_poll.%s.%s" % [rid, k], "真实规则 · W4-01 当月评定行（来源 W3 人口）"))
				else:
					rows.append(_row(str(poll_labels[k]), "%s%s" % [_num_str(row.get(k)), unit], "finance.fiscal.monthly_poll.%s.%s" % [rid, k], "真实规则 · W4-01 当月评定行"))
			rows.append(_row("评定时间（assessed_at_clock）", str(row.get("assessed_at_clock", "未提供")), "finance.fiscal.monthly_poll.%s.assessed_at_clock" % rid, "真实规则 · W4-01 当月评定行"))
			region_views.append({"region_id": rid, "name": region_name(rid), "rows": rows})
		var totals_spec: Array = [
			["应征合计", "base_due_qian"],
			["可征合计", "collectible_due_qian"],
			["实收合计", "gross_paid_qian"],
			["入库合计", "net_treasury_qian"],
			["征收成本合计", "fee_qian"],
			["欠项合计", "unpaid_qian"],
			["减免合计", "waived_qian"],
			["缓缴合计", "deferred_qian"],
		]
		var poll_rows: Array = []
		for raw in poll.values():
			if raw is Dictionary:
				poll_rows.append(raw)
		for spec in totals_spec:
			poll_total_rows.append(_row(str(spec[0]) + "（页面汇总）", "%s 钱" % _num_str(_sum(poll_rows, str(spec[1]))), "finance.fiscal.monthly_poll[*].%s" % str(spec[1]), "页面汇总（非规则字段）· 逐区相加"))

	var ledger: Array = _arr(fiscal.get("last_ledger_entries"))
	var ledger_rows: Array = []
	var start: int = maxi(0, ledger.size() - 6)
	for i in range(ledger.size() - 1, start - 1, -1):
		if not (ledger[i] is Dictionary):
			continue
		var e: Dictionary = ledger[i] as Dictionary
		var kind: String = str(e.get("kind", ""))
		var detail: Array = ["clock=%s" % str(e.get("clock", ""))]
		if e.has("region_id"):
			detail.append("region=%s(%s)" % [region_name(str(e.get("region_id", ""))), str(e.get("region_id", ""))])
		if e.has("ym"):
			detail.append("ym=%s" % str(e.get("ym", "")))
		if e.has("year") and not e.has("ym"):
			detail.append("year=%s" % str(e.get("year", "")))
		ledger_rows.append(_row("#%s %s" % [str(e.get("seq", "")), kind], "%s ｜ %s" % [str(LEDGER_KIND_LABELS.get(kind, kind)), " ｜ ".join(detail)], "finance.fiscal.last_ledger_entries[%d]" % i, "真实规则 · W4-01 账本条目"))

	var watch_note: String = "字段说明：last_ledger_entries 仅保留最近 ≤20 条（fiscal_view 默认 ledger_limit）；更早条目不在 fiscal_view 窗口内"
	var waiver_count: int = 0
	var defer_count: int = 0
	var end: int = ledger.size()
	for i in range(0, end):
		if ledger[i] is Dictionary:
			var k: String = str((ledger[i] as Dictionary).get("kind", ""))
			if k == "tax_waiver_apply":
				waiver_count += 1
			elif k == "tax_defer_apply":
				defer_count += 1

	var waiver_rows: Array = []
	if poll.is_empty():
		waiver_rows.append(_row("本月减免 / 缓缴（当月评定）", "未提供（monthly_poll 为空：当月尚未评定）", "finance.fiscal.monthly_poll[*].waived_qian / deferred_qian", "真实字段为空字典"))
	else:
		var poll_rows3: Array = []
		for raw in poll.values():
			if raw is Dictionary:
				poll_rows3.append(raw)
		waiver_rows.append(_row("本月减免合计（页面汇总）", "%s 钱" % _num_str(_sum(poll_rows3, "waived_qian")), "finance.fiscal.monthly_poll[*].waived_qian", "页面汇总（非规则字段）；逐区 waive_bp/waived_qian 见分区明细"))
		waiver_rows.append(_row("本月缓缴合计（页面汇总）", "%s 钱" % _num_str(_sum(poll_rows3, "deferred_qian")), "finance.fiscal.monthly_poll[*].deferred_qian", "页面汇总（非规则字段）；逐区 deferred_qian 见分区明细"))
	waiver_rows.append(_row("最近账本窗口内减免操作（tax_waiver_apply）", "%d 条" % waiver_count, "finance.fiscal.last_ledger_entries[*].kind", "仅统计 last_ledger_entries 最近窗口（当前 %d 条）内条目" % ledger.size()))
	waiver_rows.append(_row("最近账本窗口内缓缴操作（tax_defer_apply）", "%d 条" % defer_count, "finance.fiscal.last_ledger_entries[*].kind", "仅统计 last_ledger_entries 最近窗口（当前 %d 条）内条目" % ledger.size()))

	var report_rows: Array = []
	report_rows.append(_row("报表步骤（step）", str(w4r.get("step", "未提供")), "N1ReadModel.finance.w4_report.step", "真实规则 · W4 报表视图"))
	report_rows.append(_row("w4_schema_version", _num_str(w4r.get("w4_schema_version")), "N1ReadModel.finance.w4_report.w4_schema_version", "真实规则"))
	report_rows.append(_row("ok / day_closed", "ok=%s ｜ day_closed=%s" % [str(w4r.get("ok", "未提供")), str(w4r.get("day_closed", "未提供"))], "N1ReadModel.finance.w4_report.ok / day_closed", "真实规则"))
	report_rows.append(_row("region_ids", "%d 区：%s" % [_arr(w4r.get("region_ids")).size(), ", ".join(_arr(w4r.get("region_ids")))], "N1ReadModel.finance.w4_report.region_ids", "真实规则"))
	report_rows.append(_row("tables_hash", str(w4r.get("tables_hash", "未提供")), "N1ReadModel.finance.w4_report.tables_hash", "真实规则 · W4 表哈希"))
	report_rows.append(_row("current_month / ledger_count", "current_month=%s ｜ ledger_count=%s" % [str(fiscal.get("current_month", "未提供")), _num_str(fiscal.get("ledger_count"))], "finance.fiscal.current_month / ledger_count", "真实规则 · W4-01"))

	return {
		"ok": true,
		"reason": "",
		"policy": policy_rows,
		"treasury": treasury_rows,
		"poll_empty": poll.is_empty(),
		"regions": region_views,
		"zero_regions_text": "、".join(zero_names) if not zero_names.is_empty() else "",
		"zero_regions_count": zero_names.size(),
		"totals": poll_total_rows,
		"ledger": ledger_rows,
		"ledger_note": "列最近 6 条（新→旧），来源 finance.fiscal.last_ledger_entries；仅展示规则账本条目，不推断因果。" + watch_note,
		"waiver": waiver_rows,
		"report": report_rows,
		"gaps": [
			"本期税收应征/实收（年初至今，headline）：tax_due_qian_ytd / tax_collected_qian_ytd 为 null（S08 再接）",
			"支出汇总：W4-01 只读视图未提供（字段位保留）",
			"减免/缓缴历史流水：fiscal_view 未提供聚合流水；仅 last_ledger_entries 最近窗口内的 tax_waiver_apply / tax_defer_apply 条目可见（字段未提供的部分不编造）",
			"工料/工程/市场/物价：W4 其他工作包未接入 N1ReadModel（available.works/market=false）",
		],
	}
