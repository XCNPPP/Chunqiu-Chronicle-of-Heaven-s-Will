extends RefCounted
## N1 年度摘要 / 时间线 / 键状态（N1 收口 M1 / S04，只读 helper）。
## 按 lead 分工落在 ai/ 内：不修改 S02 文件（core/readmodel/w4），只读 session 只读视图或 snapshot 纯字典。
## 所有输出都是深拷贝的纯 JSON 值（Dictionary/Array/String/int/float/bool/null），不含墙钟时间戳、UUID、随机数。
## 口径（与 S04 报告一致）：
##   - 日期用 session 时钟：days_elapsed 为自 start_year-01-01 起的已过天数；年份取 clock.year。
##   - 年度窗口默认按自然年：receipt tick.days_elapsed ∈ [start_elapsed, end_elapsed)；
##     财政账本 seq ∈ (start_seq, end_seq]；W3 核心账本 fact_id ∈ (start_fact, end_fact]。
##   - 给了起始状态（key_state 的产物）才能算 key_changes / causes（真实 diff）；
##     未给起始状态时只给截至当前时刻的回执/时间线/结束态，key_changes 与 causes 为空数组。
##   - 时间线按 (days_elapsed, source_rank[回执=0, 账本=1], 原始顺序) 升序；limit>0 且总数超出时
##     保留最新 limit 条（仍升序、seq 保留全局序号 1..total），limit<=0 不截断。

const SCHEMA_SUMMARY := "n1_year_summary_v1"
const SCHEMA_TIMELINE := "n1_timeline_v1"
const KNOWN_INTENT_KINDS: Array = ["tax_policy_set", "tax_waiver_apply", "tax_defer_apply"]
## 这三类财政账本行与 intent 一一对应，时间线里由回执事件代表（避免同一动作重复出现）。
const LEDGER_KINDS_OWNED_BY_INTENT: Array = ["tax_policy_set", "tax_waiver_apply", "tax_defer_apply"]
const GRANARY_W3_KINDS: Array = ["store", "withdrawal", "spoilage_loss", "disaster", "relief_refill_shortfall"]
const GRANARY_W3_NOTE := "W3 核心账本粮仓类事实带 qty_he/reason/loss_rate_reasons 等字段（字段名随 kind 不同）"

const KNOWN_LIMITATIONS: Array = [
	"M1 仅覆盖 W4-01 三类 intent：tax_policy_set / tax_waiver_apply / tax_defer_apply；不涉及议事、官员任免、预算、托梦、外交。",
	"W4 的 run_day 返回值不提供 year_finished 事件；年界仅按 days_elapsed 360 与 clock.year（-770 → -769）判定，不伪造系统事件。",
	"财政账本的 monthly_poll_collect / monthly_poll_assess 行只带 region_id/ym 等定位字段，不携带金额字段；税政/减免/递延的具体参数只在回执 effect 与账本 changes 中有。",
	"distress 的 ratio/streak/private_vitality_bp/corvee_bp 变化在财政账本行中没有原因字段，causes 中标记为「字段未提供」。",
	"W3 核心账本事实仅用于 causes 的证据引用，不作为时间线系统事件展开（量级过大）；时间线系统事件只来自财政账本中非 intent 拥有类的行。",
	"时间线 limit>0 时截断尾部之外的旧事件（保留最新 limit 条）；limit<=0 不截断。",
	"summary 只由确定性数据派生：不含墙钟时间戳、随机 UUID、随机数；request_id/receipt_id 均为确定性序号。",
	"未提供起始状态时无法计算 key_changes/causes（返回空数组），只能给出结束态与截至当前时刻的回执/时间线。",
]


## ---------- 对外：快照/只读源 ----------

## 统一取快照：Dictionary 视为快照纯字典并深拷贝；对象需有 snapshot() 只读方法。
static func snapshot_of(source) -> Dictionary:
	if typeof(source) == TYPE_DICTIONARY:
		return (source as Dictionary).duplicate(true)
	if source != null and source.has_method("snapshot"):
		var snap: Variant = source.snapshot()
		if typeof(snap) == TYPE_DICTIONARY:
			return (snap as Dictionary).duplicate(true)
	return {}


## summary_from_snapshot：从快照纯字典（或 session）重建年度摘要，等价于 build_year_summary。
static func summary_from_snapshot(snapshot, starting_state: Dictionary = {}, options: Dictionary = {}) -> Dictionary:
	return build_year_summary(snapshot, starting_state, options)


## timeline_from_snapshot：从快照纯字典（或 session）重建时间线。
static func timeline_from_snapshot(snapshot, limit: int = 50) -> Dictionary:
	return timeline_view(snapshot, limit)


## canonical：数字归一化后的规范 JSON 串（int 与等值 float 视为相同；键排序），用于一致性比对。
static func canonical(value) -> String:
	return JSON.stringify(_norm_numbers(value), "", true)


static func _norm_numbers(value):
	if typeof(value) == TYPE_INT:
		return float(value)
	if typeof(value) == TYPE_DICTIONARY:
		var d: Dictionary = {}
		for k in (value as Dictionary).keys():
			d[k] = _norm_numbers((value as Dictionary)[k])
		return d
	if typeof(value) == TYPE_ARRAY:
		var a: Array = []
		for item in (value as Array):
			a.append(_norm_numbers(item))
		return a
	return value


## ---------- 对外：键状态（真实关键字段） ----------

## key_state：从快照/会话提取真实关键字段的深拷贝纯字典（用于 diff、摘要起止态、读档比对）。
static func key_state(source) -> Dictionary:
	var snap: Dictionary = snapshot_of(source)
	if snap.is_empty():
		return {}
	var fz: Dictionary = _fiscal_of(snap)
	var w3e: Dictionary = _w3_economy_of(snap)
	var clock: Dictionary = _clock_of(snap)
	var st: Dictionary = {}
	st["seed"] = int(snap.get("seed", 0))
	st["nation_id"] = str(snap.get("nation_id", ""))
	st["clock"] = {
		"year": int(clock.get("year", 0)),
		"month": int(clock.get("month", 0)),
		"day": int(clock.get("day", 0)),
		"days_elapsed": int(clock.get("days_elapsed", 0)),
		"start_year": int(clock.get("start_year", 0)),
		"end_year": int(clock.get("end_year", 0)),
		"finished": bool(clock.get("finished", false)),
	}
	st["treasury_cash_qian"] = int(fz.get("treasury_cash_qian", 0))
	st["treasury_grain_he"] = int(fz.get("treasury_grain_he", 0))
	st["cash_fee_sink_qian"] = int(fz.get("cash_fee_sink_qian", 0))
	st["external_sector_cash_qian"] = int(fz.get("external_sector_cash_qian", 0))
	var arrears: Dictionary = fz.get("tax_arrears_cash", {})
	var arrears_total: int = 0
	var arrears_keys: Array = arrears.keys()
	arrears_keys.sort()
	for k in arrears_keys:
		arrears_total += int(arrears[k])
	st["tax_arrears_total"] = arrears_total
	var pc: Dictionary = fz.get("private_cash_qian_by_region", {})
	var pc_keys: Array = pc.keys()
	pc_keys.sort()
	var private_by_region: Dictionary = {}
	var private_total: int = 0
	for k in pc_keys:
		private_by_region[str(k)] = int(pc[k])
		private_total += int(pc[k])
	st["private_cash_qian_by_region"] = private_by_region
	st["private_cash_qian_total"] = private_total
	var policy: Dictionary = fz.get("policy", {})
	var policy_copy: Dictionary = {}
	var policy_keys: Array = policy.keys()
	policy_keys.sort()
	for k in policy_keys:
		policy_copy[str(k)] = policy[k]
	st["policy"] = policy_copy
	var dist: Dictionary = fz.get("distress", {})
	st["distress"] = {
		"active": bool(dist.get("active", false)),
		"corvee_bp": int(dist.get("corvee_bp", 0)),
		"last_ratio_bp": int(dist.get("last_ratio_bp", 0)),
		"private_vitality_bp": int(dist.get("private_vitality_bp", 0)),
		"streak": int(dist.get("streak", 0)),
	}
	var corvee: Dictionary = fz.get("corvee", {})
	# adult_males_year_start 在快照容器里是 { "<year>": { region_id: 成年男丁数 } }；取 clock.year 对应的年份，
	# 没有则取最大年份键（跨年后仍能给出最近一次锁定的年初男丁）。
	var adult_map: Variant = corvee.get("adult_males_year_start", {})
	var adult: Dictionary = {}
	if typeof(adult_map) == TYPE_DICTIONARY and not (adult_map as Dictionary).is_empty():
		var am: Dictionary = adult_map
		var cur_year_key: String = str(int(clock.get("year", 0)))
		if am.has(cur_year_key):
			adult = am[cur_year_key] if typeof(am[cur_year_key]) == TYPE_DICTIONARY else {}
		else:
			var ykeys: Array = am.keys()
			ykeys.sort()
			var last_key: Variant = ykeys[ykeys.size() - 1]
			if typeof(am[last_key]) == TYPE_DICTIONARY:
				adult = am[last_key]
			else:
				adult = am
	var adult_keys: Array = adult.keys()
	adult_keys.sort()
	var adults: Dictionary = {}
	for k in adult_keys:
		adults[str(k)] = _as_int(adult[k])
	st["corvee_adult_males_year_start"] = adults
	var granaries: Dictionary = _granary_of(snap)
	var g_keys: Array = granaries.keys()
	g_keys.sort()
	var g_regions: Dictionary = {}
	var total_stock: int = 0
	var total_cap: int = 0
	for rid in g_keys:
		var rg: Dictionary = granaries[rid]
		var stock: int = 0
		var acc: Dictionary = rg.get("accounts", {})
		var acc_keys: Array = acc.keys()
		acc_keys.sort()
		for ak in acc_keys:
			stock += int((acc[ak] as Dictionary).get("quantity_he", 0))
		var cap: int = int(rg.get("capacity_he", 0))
		g_regions[str(rid)] = {"stock": stock, "capacity": cap}
		total_stock += stock
		total_cap += cap
	st["granary"] = {"total_stock": total_stock, "total_capacity": total_cap, "regions": g_regions}
	var fl: Array = fz.get("ledger", [])
	st["fiscal_ledger_seq"] = int((fl[fl.size() - 1] as Dictionary).get("seq", 0)) if fl.size() > 0 else 0
	var wl: Array = w3e.get("ledger", [])
	st["w3_core_ledger_fact_seq"] = int((wl[wl.size() - 1] as Dictionary).get("fact_id", 0)) if wl.size() > 0 else 0
	st["receipts_count"] = (snap.get("receipts", []) as Array).size()
	st["next_receipt_no"] = int(snap.get("next_receipt_no", 1))
	return st


## ---------- 对外：年度摘要 ----------

## build_year_summary：从 session 只读视图（session.read_model + session.snapshot 只读纯数据）或快照纯字典
## 生成确定性的年度摘要。starting_state 为 key_state() 产物（起始时刻）；options 可带 "year" / "start_days_elapsed"。
static func build_year_summary(source, starting_state: Dictionary = {}, options: Dictionary = {}) -> Dictionary:
	var snap: Dictionary = snapshot_of(source)
	if snap.is_empty():
		return {
			"schema": SCHEMA_SUMMARY, "ok": false, "code": "BAD_SOURCE",
			"message": "source 既不是快照字典，也不是带 snapshot() 的会话对象",
		}
	var ending: Dictionary = key_state(snap)
	var end_clock: Dictionary = ending.get("clock", {})
	var start_clock: Dictionary = starting_state.get("clock", {})
	var start_year_clock: int = int(end_clock.get("start_year", 0))
	var end_elapsed: int = int(end_clock.get("days_elapsed", 0))
	var end_year_field: int = int(end_clock.get("year", 0))
	var end_month: int = int(end_clock.get("month", 0))
	var end_day: int = int(end_clock.get("day", 0))
	var natural_year: int = end_year_field
	if end_month == 1 and end_day == 1 and end_elapsed % 360 == 0:
		natural_year = end_year_field - 1
	var has_clock: bool = not starting_state.is_empty() and starting_state.has("clock")
	var starting_provided: bool = has_clock
	var start_elapsed: int = end_elapsed
	if options.has("start_days_elapsed"):
		start_elapsed = int(options["start_days_elapsed"])
		starting_provided = true
	elif has_clock:
		start_elapsed = int(start_clock.get("days_elapsed", 0))
	else:
		start_elapsed = (natural_year - start_year_clock) * 360
	var year: int = natural_year
	if options.has("year"):
		year = int(options["year"])
	elif has_clock:
		year = int(start_clock.get("year", natural_year))
	elif end_month == 1 and end_day == 1 and end_elapsed % 360 == 0:
		year = end_year_field - 1
	else:
		year = end_year_field
	var days_run: int = end_elapsed - start_elapsed
	if days_run < 0:
		days_run = 0

	var summary: Dictionary = {
		"schema": SCHEMA_SUMMARY,
		"ok": true,
		"seed": int(ending.get("seed", 0)),
		"nation_id": str(ending.get("nation_id", "")),
		"year": year,
		"days_run": days_run,
		"span": {
			"start_days_elapsed": start_elapsed,
			"end_days_elapsed": end_elapsed,
			"starting_state_provided": starting_provided,
			"start_clock": {"year": int(start_clock.get("year", 0)), "month": int(start_clock.get("month", 0)), "day": int(start_clock.get("day", 0)), "days_elapsed": int(start_clock.get("days_elapsed", 0))} if has_clock else {},
			"end_clock": ending.get("clock", {}),
		},
		"starting_state": starting_state.duplicate(true) if has_clock else {},
		"ending_state": ending.duplicate(true),
	}

	# ---- 回执窗口 ----
	var receipts_all: Array = snap.get("receipts", [])
	var window_receipts: Array = []
	for r in receipts_all:
		if typeof(r) != TYPE_DICTIONARY:
			continue
		var tick: Dictionary = (r as Dictionary).get("tick", {})
		var t_elapsed: int = int(tick.get("days_elapsed", -1))
		var in_window: bool = false
		if starting_provided:
			in_window = t_elapsed >= start_elapsed and t_elapsed < end_elapsed
		else:
			in_window = int(tick.get("year", 0)) == year
		if in_window:
			window_receipts.append((r as Dictionary).duplicate(true))
	# 稳定排序：days_elapsed 升序，其次 receipt_id
	var idx: int = 1
	while idx < window_receipts.size():
		var cur: Dictionary = window_receipts[idx]
		var j: int = idx - 1
		while j >= 0 and _receipt_before(cur, window_receipts[j]):
			window_receipts[j + 1] = window_receipts[j]
			j -= 1
		window_receipts[j + 1] = cur
		idx += 1

	var first_submissions: int = 0
	var replays: int = 0
	var accepted: int = 0
	var rejected: int = 0
	var by_status: Dictionary = {}
	var by_kind: Dictionary = {}
	var receipt_ids: Array = []
	var accepted_ids: Array = []
	var rejected_ids: Array = []
	var rejected_items: Array = []
	var items: Array = []
	var policy_first_ids: Array = []
	var relief_ids: Array = []
	for rec in window_receipts:
		var status: String = str(rec.get("status", ""))
		var kind: String = str(rec.get("kind", ""))
		var ok_flag: bool = bool(rec.get("ok", false))
		var replay: bool = bool(rec.get("idempotent_replay", false))
		var rid: String = str(rec.get("receipt_id", ""))
		var tick: Dictionary = rec.get("tick", {})
		by_status[status] = int(by_status.get(status, 0)) + 1
		if not by_kind.has(kind):
			by_kind[kind] = {"first_submissions": 0, "replays": 0, "accepted": 0, "rejected": 0, "receipt_ids": [], "request_ids": []}
		var bk: Dictionary = by_kind[kind]
		bk["receipt_ids"].append(rid)
		bk["request_ids"].append(str(rec.get("request_id", "")))
		receipt_ids.append(rid)
		if replay:
			replays += 1
			bk["replays"] = int(bk.get("replays", 0)) + 1
		else:
			first_submissions += 1
			bk["first_submissions"] = int(bk.get("first_submissions", 0)) + 1
			if ok_flag:
				accepted += 1
				bk["accepted"] = int(bk.get("accepted", 0)) + 1
				accepted_ids.append(rid)
				if kind == "tax_policy_set":
					policy_first_ids.append(rid)
				elif kind == "tax_waiver_apply" or kind == "tax_defer_apply":
					relief_ids.append(rid)
			elif status == "rejected":
				rejected += 1
				bk["rejected"] = int(bk.get("rejected", 0)) + 1
				rejected_ids.append(rid)
		var item: Dictionary = {
			"receipt_id": rid,
			"request_id": str(rec.get("request_id", "")),
			"kind": kind,
			"actor": str(rec.get("actor", "")),
			"status": status,
			"ok": ok_flag,
			"code": str(rec.get("code", "")),
			"message": str(rec.get("message", "")),
			"year": int(tick.get("year", 0)),
			"month": int(tick.get("month", 0)),
			"day": int(tick.get("day", 0)),
			"days_elapsed": int(tick.get("days_elapsed", 0)),
			"idempotent_replay": replay,
			"effect": _copy_json_value(rec.get("effect", {})),
		}
		items.append(item)
		if status == "rejected":
			rejected_items.append({
				"receipt_id": rid,
				"request_id": str(rec.get("request_id", "")),
				"kind": kind,
				"code": str(rec.get("code", "")),
				"message": str(rec.get("message", "")),
				"date": _date_str(int(tick.get("year", 0)), int(tick.get("month", 0)), int(tick.get("day", 0))),
				"days_elapsed": int(tick.get("days_elapsed", 0)),
			})
	var by_kind_keys: Array = by_kind.keys()
	by_kind_keys.sort()
	var items_sorted: Array = []
	for k in by_kind_keys:
		items_sorted.append({"kind": k, "first_submissions": int((by_kind[k] as Dictionary).get("first_submissions", 0)), "replays": int((by_kind[k] as Dictionary).get("replays", 0)), "accepted": int((by_kind[k] as Dictionary).get("accepted", 0)), "rejected": int((by_kind[k] as Dictionary).get("rejected", 0))})
	summary["intents_submitted"] = window_receipts.size()
	summary["first_submissions"] = first_submissions
	summary["idempotent_replays"] = replays
	summary["accepted_intents"] = accepted
	summary["rejected_intents"] = rejected
	summary["accepted_receipt_ids"] = accepted_ids.duplicate()
	summary["rejected_receipt_ids"] = rejected_ids.duplicate()
	summary["receipts"] = {
		"total": window_receipts.size(),
		"first_submissions": first_submissions,
		"idempotent_replays": replays,
		"by_status": by_status,
		"by_kind": by_kind,
		"by_kind_summary": items_sorted,
		"receipt_ids": receipt_ids.duplicate(),
		"rejected": rejected_items.duplicate(true),
		"items": items.duplicate(true),
	}
	summary["rejected_receipts"] = rejected_items.duplicate(true)

	# ---- key_changes + causes（仅当有起始状态） ----
	var key_changes: Array = []
	var causes: Array = []
	if starting_provided:
		var flat_start: Dictionary = _flatten(starting_state)
		var flat_end: Dictionary = _flatten(ending)
		var change_keys: Array = flat_end.keys()
		change_keys.sort()
		# 窗口证据
		var end_seq: int = int(ending.get("fiscal_ledger_seq", 0))
		var start_seq: int = int(starting_state.get("fiscal_ledger_seq", 0))
		var end_fact: int = int(ending.get("w3_core_ledger_fact_seq", 0))
		var start_fact: int = int(starting_state.get("w3_core_ledger_fact_seq", 0))
		var fz_all: Array = _fiscal_of(snap).get("ledger", [])
		var fz_rows: Array = []
		for row in fz_all:
			if typeof(row) != TYPE_DICTIONARY:
				continue
			var seq: int = int((row as Dictionary).get("seq", 0))
			if seq > start_seq and seq <= end_seq:
				fz_rows.append(row)
		var w3_all: Array = _w3_economy_of(snap).get("ledger", [])
		var w3_facts: Array = []
		for fact in w3_all:
			if typeof(fact) != TYPE_DICTIONARY:
				continue
			var fid: int = int((fact as Dictionary).get("fact_id", 0))
			if fid > start_fact and fid <= end_fact:
				w3_facts.append(fact)
		var evidence: Dictionary = {
			"fiscal_rows": fz_rows,
			"w3_facts": w3_facts,
			"policy_receipt_ids": policy_first_ids,
			"relief_receipt_ids": relief_ids,
		}
		for key in change_keys:
			var from_v: Variant = flat_start.get(key, null)
			var to_v: Variant = flat_end[key]
			if not _value_changed(from_v, to_v):
				continue
			var change: Dictionary = {
				"key": str(key),
				"label": _label_for(str(key)),
				"from": from_v,
				"to": to_v,
			}
			if typeof(from_v) == TYPE_BOOL or typeof(to_v) == TYPE_BOOL:
				change["delta"] = null
				change["direction"] = "changed"
			else:
				var delta: Variant = _num_delta(from_v, to_v)
				change["delta"] = delta
				change["direction"] = "up" if _to_float(to_v) > _to_float(from_v) else "down"
			key_changes.append(change)
			causes.append(_cause_for(str(key), evidence))
	# 兜底：key_changes 与 causes 一一对应
	summary["key_changes"] = key_changes.duplicate(true)
	summary["causes"] = causes.duplicate(true)
	summary["known_limitations"] = KNOWN_LIMITATIONS.duplicate()
	summary["timeline_summary"] = {
		"receipt_events": window_receipts.size(),
		"note": "时间线系统事件来自财政账本；完整时间线请调用 timeline_view(source, limit)。",
	}
	return summary


## ---------- 对外：时间线 ----------

## timeline_view(source, limit=50)：只读时间线（深拷贝纯 JSON）。
## 事件来源：网关回执（intent 事件，who=actor） + 财政账本非 intent 行（系统事件，who="system"）。
## 排序：(days_elapsed asc, 回执优先于账本, 原始顺序)；limit 截断策略见文件头。
static func timeline_view(source, limit: int = 50) -> Dictionary:
	var snap: Dictionary = snapshot_of(source)
	if snap.is_empty():
		return {"schema": SCHEMA_TIMELINE, "ok": false, "code": "BAD_SOURCE", "total": 0, "returned": 0, "limit": limit, "truncated": false, "truncated_count": 0, "items": []}
	var clock: Dictionary = _clock_of(snap)
	var start_year: int = int(clock.get("start_year", 0))
	var raw: Array = []
	var order: int = 0
	for r in snap.get("receipts", []):
		if typeof(r) != TYPE_DICTIONARY:
			continue
		var rec: Dictionary = r
		var tick: Dictionary = rec.get("tick", {})
		var kind: String = str(rec.get("kind", ""))
		var actor: String = str(rec.get("actor", ""))
		var ev: Dictionary = {
			"source": "gateway_receipt",
			"event": "intent",
			"kind": kind,
			"who": actor,
			"who_label": _who_label(actor),
			"year": int(tick.get("year", 0)),
			"month": int(tick.get("month", 0)),
			"day": int(tick.get("day", 0)),
			"days_elapsed": int(tick.get("days_elapsed", 0)),
			"status": str(rec.get("status", "")),
			"ok": bool(rec.get("ok", false)),
			"code": str(rec.get("code", "")),
			"message": str(rec.get("message", "")),
			"request_id": str(rec.get("request_id", "")),
			"receipt_id": str(rec.get("receipt_id", "")),
			"idempotent_replay": bool(rec.get("idempotent_replay", false)),
			"effect": _copy_json_value(rec.get("effect", {})),
		}
		ev["summary"] = _receipt_summary(ev)
		raw.append({"sort": [int(tick.get("days_elapsed", 0)), 0, order], "ev": ev})
		order += 1
	var fz: Dictionary = _fiscal_of(snap)
	for row in fz.get("ledger", []):
		if typeof(row) != TYPE_DICTIONARY:
			continue
		var kind2: String = str((row as Dictionary).get("kind", ""))
		if LEDGER_KINDS_OWNED_BY_INTENT.has(kind2):
			continue
		var ry: int = int(row.get("year", 0))
		var rm: int = int(row.get("month", 0))
		var rd: int = int(row.get("day", 0))
		var elapsed: int = (ry - start_year) * 360 + (rm - 1) * 30 + (rd - 1)
		if elapsed < 0:
			elapsed = 0
		var system_ev: Dictionary = {
			"source": "rule_ledger",
			"event": "system",
			"kind": kind2,
			"who": "system",
			"who_label": "系统账本",
			"year": ry,
			"month": rm,
			"day": rd,
			"days_elapsed": elapsed,
			"status": "recorded",
			"ok": true,
			"code": "LEDGER",
			"ledger_seq": int(row.get("seq", 0)),
			"detail": (row as Dictionary).duplicate(true),
		}
		system_ev["summary"] = _ledger_summary(system_ev)
		raw.append({"sort": [elapsed, 1, order], "ev": system_ev})
		order += 1
	# 稳定插入排序
	var i: int = 1
	while i < raw.size():
		var cur: Dictionary = raw[i]
		var j: int = i - 1
		while j >= 0 and _raw_less(cur, raw[j]):
			raw[j + 1] = raw[j]
			j -= 1
		raw[j + 1] = cur
		i += 1
	var total: int = raw.size()
	var truncated: bool = false
	var truncated_count: int = 0
	var start_index: int = 0
	if limit > 0 and total > limit:
		start_index = total - limit
		truncated = true
		truncated_count = total - limit
	var items: Array = []
	var receipt_events: int = 0
	var system_events: int = 0
	for k in range(start_index, total):
		var src: Dictionary = raw[k]
		var ev_out: Dictionary = (src["ev"] as Dictionary).duplicate(true)
		ev_out["seq"] = k + 1
		items.append(ev_out)
		if str(ev_out.get("source", "")) == "gateway_receipt":
			receipt_events += 1
		else:
			system_events += 1
	return {
		"schema": SCHEMA_TIMELINE,
		"ok": true,
		"total": total,
		"returned": items.size(),
		"limit": limit,
		"limit_unlimited": limit <= 0,
		"truncated": truncated,
		"truncated_count": truncated_count,
		"order": "days_elapsed_asc,source(gateway_receipt before rule_ledger),original_order",
		"truncation_policy": "limit<=0 不截断；limit>0 且 total>limit 时保留最新 limit 条（按 days_elapsed 升序排列，seq 保留全局序号 1..total）",
		"receipt_events": receipt_events,
		"system_events": system_events,
		"items": items,
	}


## 容错取整：快照字段可能是 int/float/bool/嵌套字典（如 {locked: 1030}）/数字字符串。
static func _as_int(v: Variant, fallback: int = 0) -> int:
	if typeof(v) == TYPE_INT:
		return int(v)
	if typeof(v) == TYPE_FLOAT:
		return int(v)
	if typeof(v) == TYPE_BOOL:
		return 1 if bool(v) else 0
	if typeof(v) == TYPE_DICTIONARY:
		var d: Dictionary = v
		for k in ["value", "locked", "quantity_he", "count"]:
			if d.has(k) and (typeof(d[k]) == TYPE_INT or typeof(d[k]) == TYPE_FLOAT):
				return int(d[k])
	if typeof(v) == TYPE_STRING and (v as String).is_valid_int():
		return int(v)
	return fallback


## ---------- 内部：快照导航 ----------

static func _fiscal_of(snap: Dictionary) -> Dictionary:
	var eco: Dictionary = snap.get("economy", {})
	var extra: Dictionary = eco.get("w4_extra", {})
	var containers: Dictionary = extra.get("containers", {})
	var fz: Variant = containers.get("fiscal_v1", {})
	if typeof(fz) != TYPE_DICTIONARY:
		return {}
	return fz


static func _w3_economy_of(snap: Dictionary) -> Dictionary:
	var eco: Dictionary = snap.get("economy", {})
	var w3: Dictionary = eco.get("w3", {})
	var w3e: Variant = w3.get("economy", {})
	if typeof(w3e) != TYPE_DICTIONARY:
		return {}
	return w3e


static func _clock_of(snap: Dictionary) -> Dictionary:
	var eco: Dictionary = snap.get("economy", {})
	var w3: Dictionary = eco.get("w3", {})
	var rules: Dictionary = w3.get("rules", {})
	var c: Variant = rules.get("clock", {})
	if typeof(c) != TYPE_DICTIONARY:
		return {}
	return c


static func _granary_of(snap: Dictionary) -> Dictionary:
	var w3e: Dictionary = _w3_economy_of(snap)
	var state: Dictionary = w3e.get("state", {})
	var granaries: Dictionary = state.get("granaries", {})
	var regions: Variant = granaries.get("regions", {})
	if typeof(regions) != TYPE_DICTIONARY:
		return {}
	return regions


## ---------- 内部：扁平化与 diff ----------

static func _flatten(state: Dictionary) -> Dictionary:
	var m: Dictionary = {}
	for k in ["treasury_cash_qian", "treasury_grain_he", "cash_fee_sink_qian", "external_sector_cash_qian", "private_cash_qian_total", "tax_arrears_total"]:
		if state.has(k):
			m[k] = state[k]
	var policy: Dictionary = state.get("policy", {})
	var p_keys: Array = policy.keys()
	p_keys.sort()
	for k in p_keys:
		m["policy." + str(k)] = policy[k]
	var dist: Dictionary = state.get("distress", {})
	for k in ["active", "corvee_bp", "last_ratio_bp", "private_vitality_bp", "streak"]:
		if dist.has(k):
			m["distress." + k] = dist[k]
	var gran: Dictionary = state.get("granary", {})
	m["granary.total_stock"] = int(gran.get("total_stock", 0))
	m["granary.total_capacity"] = int(gran.get("total_capacity", 0))
	var g_regions: Dictionary = gran.get("regions", {})
	var g_keys: Array = g_regions.keys()
	g_keys.sort()
	for rid in g_keys:
		var rg: Dictionary = g_regions[rid]
		m["granary.regions." + str(rid) + ".stock"] = int(rg.get("stock", 0))
		m["granary.regions." + str(rid) + ".capacity"] = int(rg.get("capacity", 0))
	var pc: Dictionary = state.get("private_cash_qian_by_region", {})
	var pc_keys: Array = pc.keys()
	pc_keys.sort()
	for k in pc_keys:
		m["private_cash_qian_by_region." + str(k)] = int(pc[k])
	var adults: Dictionary = state.get("corvee_adult_males_year_start", {})
	var a_keys: Array = adults.keys()
	a_keys.sort()
	for k in a_keys:
		m["corvee_adult_males_year_start." + str(k)] = int(adults[k])
	return m


static func _value_changed(from_v: Variant, to_v: Variant) -> bool:
	if typeof(from_v) == TYPE_BOOL or typeof(to_v) == TYPE_BOOL:
		return bool(from_v) != bool(to_v)
	if TYPE_INT == typeof(from_v) or TYPE_FLOAT == typeof(from_v):
		if TYPE_INT == typeof(to_v) or TYPE_FLOAT == typeof(to_v):
			return float(from_v) != float(to_v)
	if from_v == null and to_v == null:
		return false
	if from_v == null or to_v == null:
		return true
	return str(from_v) != str(to_v)


static func _to_float(v: Variant) -> float:
	if TYPE_INT == typeof(v) or TYPE_FLOAT == typeof(v):
		return float(v)
	return 0.0


static func _num_delta(from_v: Variant, to_v: Variant) -> Variant:
	if TYPE_INT == typeof(from_v) and TYPE_INT == typeof(to_v):
		return int(to_v) - int(from_v)
	return float(to_v) - float(from_v)


static func _label_for(key: String) -> String:
	if key == "treasury_cash_qian":
		return "国库现金（千钱）"
	if key == "treasury_grain_he":
		return "国库粮（禾石）"
	if key == "cash_fee_sink_qian":
		return "现金费用沉没（千钱）"
	if key == "external_sector_cash_qian":
		return "外部部门现金（千钱）"
	if key == "private_cash_qian_total":
		return "民间现金合计（千钱）"
	if key == "tax_arrears_total":
		return "欠税合计（千钱）"
	if key.begins_with("policy."):
		return "税政." + key.substr(7)
	if key.begins_with("distress."):
		return "民生压力." + key.substr(9)
	if key.begins_with("granary.regions."):
		return "粮仓分地区." + key.substr(16)
	if key.begins_with("granary."):
		return "粮仓." + key.substr(8)
	if key.begins_with("private_cash_qian_by_region."):
		return "民间现金（分地区）." + key.substr(28)
	if key.begins_with("corvee_adult_males_year_start."):
		return "年初成年男丁（分地区）." + key.substr(30)
	return key


## ---------- 内部：causes ----------

## 关键变化 → 规则证据（财政账本窗口 + W3 核心账本窗口 + 回执）。
static func _cause_for(key: String, ev: Dictionary) -> Dictionary:
	var family: String = "poll"
	var fiscal_wanted: Array = []
	var want_granary: bool = false
	if key.begins_with("policy."):
		family = "tax_policy_set"
		fiscal_wanted = ["tax_policy_set"]
	elif key.begins_with("distress."):
		family = "distress"
		fiscal_wanted = ["monthly_poll_collect", "monthly_poll_assess"]
	elif key.begins_with("corvee_adult_males_year_start."):
		family = "corvee_lock_year"
		fiscal_wanted = ["corvee_lock_year"]
	elif key.begins_with("granary."):
		family = "granary"
		fiscal_wanted = ["rent_settled"]
		want_granary = true
	elif key == "treasury_grain_he":
		family = "granary"
		fiscal_wanted = ["rent_settled"]
		want_granary = true
	elif key == "treasury_cash_qian" or key == "cash_fee_sink_qian" or key == "external_sector_cash_qian":
		family = "treasury_cash"
		fiscal_wanted = ["monthly_poll_collect", "monthly_poll_assess"]
	elif key == "tax_arrears_total":
		family = "tax_arrears"
		fiscal_wanted = ["monthly_poll_collect", "monthly_poll_assess"]
	elif key.begins_with("private_cash_qian"):
		family = "private_cash"
		fiscal_wanted = ["monthly_poll_collect", "monthly_poll_assess"]

	var fz_kinds: Dictionary = {}
	var fz_first: int = 0
	var fz_last: int = 0
	var fz_count: int = 0
	for row in ev.get("fiscal_rows", []):
		if typeof(row) != TYPE_DICTIONARY:
			continue
		var rk: String = str(row.get("kind", ""))
		if not fiscal_wanted.has(rk):
			continue
		fz_kinds[rk] = int(fz_kinds.get(rk, 0)) + 1
		var seq: int = int(row.get("seq", 0))
		if fz_count == 0:
			fz_first = seq
		fz_last = seq
		fz_count += 1
	var w3_kinds: Dictionary = {}
	var w3_first: int = 0
	var w3_last: int = 0
	var w3_count: int = 0
	if want_granary:
		for fact in ev.get("w3_facts", []):
			if typeof(fact) != TYPE_DICTIONARY:
				continue
			var fk: String = str(fact.get("kind", ""))
			if not GRANARY_W3_KINDS.has(fk):
				continue
			w3_kinds[fk] = int(w3_kinds.get(fk, 0)) + 1
			var fid: int = int(fact.get("fact_id", 0))
			if w3_count == 0:
				w3_first = fid
			w3_last = fid
			w3_count += 1

	var ref_type: String = "fiscal_ledger"
	var reason_field: String = "字段未提供"
	var note: String = ""
	var receipt_ids: Array = []
	if family == "tax_policy_set":
		receipt_ids = (ev.get("policy_receipt_ids", []) as Array).duplicate()
		if fz_count > 0:
			ref_type = "fiscal_ledger"
			reason_field = "provided"
			note = "财政账本 tax_policy_set 行带 changes 字段（新税政参数）；同回执 effect.policy 给出整表。"
		elif receipt_ids.size() > 0:
			ref_type = "receipt"
			reason_field = "provided"
			note = "回执 effect.policy 给出税政整表；窗口内未找到 tax_policy_set 账本行。"
		else:
			ref_type = "字段未提供"
			note = "窗口内无 tax_policy_set 回执/账本行。"
	elif family == "corvee_lock_year":
		if fz_count > 0:
			ref_type = "fiscal_ledger"
			reason_field = "provided"
			note = "财政账本 corvee_lock_year 行带 locked 字段（各地区年初成年男丁锁定值）。"
		else:
			ref_type = "字段未提供"
			note = "窗口内未找到 corvee_lock_year 账本行。"
	elif family == "granary":
		receipt_ids = (ev.get("relief_receipt_ids", []) as Array).duplicate()
		if w3_count > 0:
			ref_type = "w3_core_ledger"
			reason_field = "provided"
			note = "W3 核心账本粮仓类事实（store/withdrawal/spoilage_loss/disaster/relief_refill_shortfall）：" + GRANARY_W3_NOTE + "。"
		else:
			ref_type = "字段未提供"
			note = "窗口内 W3 核心账本没有粮仓类事实；财政账本窗口内亦无 rent_settled 行。"
	else:
		# 国库现金 / 费用沉没 / 外部部门现金 / 民间现金 / 欠税 / distress
		receipt_ids = (ev.get("relief_receipt_ids", []) as Array).duplicate()
		if fz_count > 0:
			ref_type = "fiscal_ledger"
			note = "窗口内财政账本有 " + _kinds_text(fz_kinds) + " 行（定位字段 region_id/ym/year/month/day 等），但账本行不含金额/比率字段；变化来源只能指到账本聚合行与回执，diff 本身来自起止 key_state（fiscal_view 只读字段）。"
			if receipt_ids.size() > 0:
				note += " 同期已接受回执：" + ", ".join(receipt_ids) + "。"
		else:
			ref_type = "字段未提供"
			note = "窗口内未找到 fiscal 账本行。"
	return {
		"key": key,
		"label": _label_for(key),
		"family": family,
		"ref_type": ref_type,
		"receipt_ids": receipt_ids,
		"fiscal_ledger": {
			"kinds": fz_kinds,
			"seq_first": fz_first if fz_count > 0 else null,
			"seq_last": fz_last if fz_count > 0 else null,
			"count": fz_count,
		},
		"w3_core_ledger": {
			"kinds": w3_kinds,
			"fact_id_first": w3_first if w3_count > 0 else null,
			"fact_id_last": w3_last if w3_count > 0 else null,
			"count": w3_count,
		},
		"reason_field": reason_field,
		"note": note,
	}


static func _kinds_text(kinds: Dictionary) -> String:
	var ks: Array = kinds.keys()
	ks.sort()
	var parts: Array = []
	for k in ks:
		parts.append(str(k) + "×" + str(int(kinds[k])))
	return "、".join(parts)


## ---------- 内部：排序与描述 ----------

static func _receipt_before(a: Dictionary, b: Dictionary) -> bool:
	var ta: Dictionary = a.get("tick", {})
	var tb: Dictionary = b.get("tick", {})
	var ea: int = int(ta.get("days_elapsed", 0))
	var eb: int = int(tb.get("days_elapsed", 0))
	if ea != eb:
		return ea < eb
	return str(a.get("receipt_id", "")) < str(b.get("receipt_id", ""))


static func _raw_less(a: Dictionary, b: Dictionary) -> bool:
	var sa: Array = a.get("sort", [0, 0, 0])
	var sb: Array = b.get("sort", [0, 0, 0])
	for k in range(3):
		if int(sa[k]) != int(sb[k]):
			return int(sa[k]) < int(sb[k])
	return false


static func _date_str(y: int, m: int, d: int) -> String:
	return "%d-%02d-%02d" % [y, m, d]


static func _who_label(actor: String) -> String:
	if actor == "offline":
		return "offline_ai"
	if actor == "system":
		return "系统账本"
	return actor


static func _copy_json_value(v: Variant) -> Variant:
	if typeof(v) == TYPE_DICTIONARY:
		return (v as Dictionary).duplicate(true)
	if typeof(v) == TYPE_ARRAY:
		return (v as Array).duplicate(true)
	return v


static func _receipt_summary(ev: Dictionary) -> String:
	var d: String = _date_str(int(ev.get("year", 0)), int(ev.get("month", 0)), int(ev.get("day", 0)))
	var s: String = "%s [tick %d] %s %s(actor=%s, who=%s) status=%s code=%s" % [
		d, int(ev.get("days_elapsed", 0)), str(ev.get("kind", "")), "回执",
		str(ev.get("who", "")), str(ev.get("who_label", "")),
		str(ev.get("status", "")), str(ev.get("code", "")),
	]
	if bool(ev.get("idempotent_replay", false)):
		s += " replay=true"
	if str(ev.get("message", "")) != "":
		s += " msg=" + str(ev.get("message", ""))
	var eff: Variant = ev.get("effect", {})
	if typeof(eff) == TYPE_DICTIONARY and not (eff as Dictionary).is_empty():
		s += " effect=" + JSON.stringify(eff)
	return s


static func _ledger_summary(ev: Dictionary) -> String:
	var d: String = _date_str(int(ev.get("year", 0)), int(ev.get("month", 0)), int(ev.get("day", 0)))
	var region_part: String = ""
	var detail: Dictionary = ev.get("detail", {})
	if detail.has("region_id"):
		region_part = " region=" + str(detail.get("region_id", ""))
	return "%s [tick %d] 系统账本 %s%s (seq=%s, who=%s)" % [
		d, int(ev.get("days_elapsed", 0)), str(ev.get("kind", "")), region_part,
		str(ev.get("ledger_seq", "")), str(ev.get("who_label", "")),
	]
