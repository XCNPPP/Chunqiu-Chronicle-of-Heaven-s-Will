extends RefCounted
## W3-08 v1 可解释报表 Builder：纯只读、确定性、整数口径。
## 只读 snapshot 与 tables_or_view 的深副本；不调用会话、不写账本、不推进 RNG/时钟。

const EconomyLoader = preload("res://godot/scripts/economy/economy_loader.gd")
const REPORT_VERSION := "w3-report-v1"
const ACCOUNTS := ["general", "seed", "relief", "military"]
const CROPS := ["millet", "broomcorn", "soybean", "wheat", "rice", "hemp"]
const ANIMALS := ["pig", "cattle", "chicken", "horse", "dog", "sheep"]
const V6_LEDGER_KINDS := ["opening_food", "livestock_month", "diet_month", "cattle_bonus_harvest", "livestock_adjust"]
const OLD_LEDGER_KINDS := ["store", "earmark", "withdrawal", "harvest_yield", "spoilage_loss", "overflow_loss", "relief_refill", "relief_refill_shortfall", "stocktake_shortage", "stocktake_surplus", "weather_month", "labor_allocation", "management_operation", "management_shortfall", "disaster", "fallow_recovery", "fallow_start", "birth", "death", "age_move", "sow", "transfer", "hidden", "return"]
const WITHDRAW_REASONS := {"general": ["food", "feed", "engineering"], "seed": ["seeding"], "relief": ["relief_food"], "military": []}

static func _fail(code: String, message: String, field_path: String = "") -> Dictionary:
	var out: Dictionary = {"ok": false, "code": code, "message": message, "diagnostics": [message]}
	if field_path != "":
		out["field_path"] = field_path
	return out

static func _sha256_text(text: String) -> String:
	var ctx: HashingContext = HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(text.to_utf8_buffer())
	return ctx.finish().hex_encode()

static func _keys_exact(d: Dictionary, keys: Array) -> bool:
	if d.size() != keys.size():
		return false
	for k in keys:
		if not d.has(k):
			return false
	return true

static func _is_int(v: Variant) -> bool:
	return typeof(v) == TYPE_INT

static func _is_str(v: Variant) -> bool:
	return typeof(v) == TYPE_STRING

static func _is_bool(v: Variant) -> bool:
	return typeof(v) == TYPE_BOOL

static func _is_dict(v: Variant) -> bool:
	return typeof(v) == TYPE_DICTIONARY

static func _is_arr(v: Variant) -> bool:
	return typeof(v) == TYPE_ARRAY

static func _valid_crop(v: Variant) -> bool:
	return _is_str(v) and CROPS.has(v)

static func _bad_field(prefix: String, field: String, msg: String = "字段类型/枚举非法") -> Dictionary:
	return _fail("E_REPORT_SNAPSHOT_MALFORMED", "%s：%s" % [msg, field], "%s.%s" % [prefix, field])

static func _clock_ord(snap: Dictionary) -> Dictionary:
	var rules: Variant = snap.get("rules", null)
	if not _is_dict(rules):
		return _fail("E_REPORT_SNAPSHOT_MALFORMED", "rules 必须为字典", "rules")
	var clock: Variant = (rules as Dictionary).get("clock", null)
	if not _is_dict(clock):
		return _fail("E_REPORT_SNAPSHOT_MALFORMED", "rules.clock 缺失或非字典", "rules.clock")
	var c: Dictionary = clock as Dictionary
	if not c.has("year") or not _is_int(c["year"]) or not c.has("month") or not _is_int(c["month"]):
		return _fail("E_REPORT_SNAPSHOT_MALFORMED", "rules.clock.year/month 必须为整数", "rules.clock")
	var m: int = int(c["month"])
	if m < 1 or m > 12:
		return _fail("E_REPORT_SNAPSHOT_MALFORMED", "rules.clock.month 越界", "rules.clock.month")
	return {"ok": true, "ord": _ord(int(c["year"]), m)}

static func _check_fact_date_shape(f: Dictionary, prefix: String) -> Dictionary:
	if f.has("date"):
		if not _is_dict(f["date"]):
			return _bad_field(prefix, "date", "date 必须为字典")
		var d: Dictionary = f["date"] as Dictionary
		for k in ["year", "month", "day"]:
			if not d.has(k) or not _is_int(d[k]):
				return _bad_field(prefix, "date.%s" % k, "date 子字段必须为整数")
		if int(d["month"]) < 1 or int(d["month"]) > 12 or int(d["day"]) < 1 or int(d["day"]) > 30:
			return _bad_field(prefix, "date", "date 月/日越界")
	for k in ["year", "month", "day"]:
		if f.has(k) and not _is_int(f[k]):
			return _bad_field(prefix, str(k), "年月日必须为整数")
	if f.has("year") and f.has("month"):
		var mm: int = int(f["month"])
		if mm < 1 or mm > 12:
			return _bad_field(prefix, "month", "month 越界")
	return {"ok": true}

static func _validate_old_ledger(econ: Dictionary, ver: int) -> Dictionary:
	var led: Array = econ["ledger"] as Array
	var seen_auto: Dictionary = {}
	for i in range(led.size()):
		var f: Dictionary = led[i] as Dictionary
		var fid: int = int(f.get("fact_id", i + 1))
		var p: String = "economy.ledger[%d]" % fid
		if not _is_int(f.get("fact_id", null)) or fid != i + 1:
			return _fail("E_REPORT_RECONCILE_MISMATCH", "旧账本 fact_id 必须从 1 连续唯一递增", p + ".fact_id")
		if not _is_str(f.get("kind", null)):
			return _bad_field(p, "kind")
		var kind: String = str(f["kind"])
		if not OLD_LEDGER_KINDS.has(kind):
			return _fail("E_REPORT_UNSUPPORTED_FACT_KIND", "旧账本出现未支持 kind=%s" % kind, p + ".kind")
		# 测试复审 P1-1：v6/v7 旧账只允许冻结 v6 规范来源，禁止把 v4-only 事实
		# （盘盈/盘亏/earmark）或旧 initial/test_injection 入库混入生产报告。
		if ver >= 6 and ["earmark", "stocktake_shortage", "stocktake_surplus"].has(kind):
			return _fail("E_REPORT_UNSUPPORTED_FACT_KIND", "v%d 旧账不允许 v4-only kind=%s（禁 earmark/stocktake_*）" % [ver, kind], p + ".kind")
		var dshape: Dictionary = _check_fact_date_shape(f, p)
		if not bool(dshape.get("ok", false)): return dshape
		if f.has("region_id") and not _is_str(f["region_id"]):
			return _bad_field(p, "region_id")
		if kind == "store":
			if not _is_str(f.get("account", null)) or not ACCOUNTS.has(f["account"]): return _bad_field(p, "account", "store account 非法")
			if not _valid_crop(f.get("crop_id", null)): return _bad_field(p, "crop_id", "store crop_id 枚举非法")
			if not _is_int(f.get("qty_he", null)): return _bad_field(p, "qty_he", "store qty_he 必须为整数")
			if int(f["qty_he"]) < 0: return _fail("E_REPORT_RECONCILE_MISMATCH", "store qty_he 不得为负", p + ".qty_he")
			if not _is_str(f.get("reason", null)): return _bad_field(p, "reason", "store reason 必须为字符串")
			if str(f["reason"]) != "external_store":
				return _fail("E_REPORT_UNSUPPORTED_FACT_KIND", "store reason=%s 不允许作为生产流水（禁 initial/test_injection）" % str(f["reason"]), p + ".reason")
			if ver >= 6 and str(f.get("account", "")) != "general":
				return _fail("E_REPORT_UNSUPPORTED_FACT_KIND", "v%d store 仅允许 general/external_store，实得 account=%s" % [ver, str(f.get("account", ""))], p + ".account")
			if ver >= 6 and (not f.has("source_fact_id") or not _is_int(f["source_fact_id"]) or int(f["source_fact_id"]) < 0):
				return _bad_field(p, "source_fact_id", "v6/v7 store source_fact_id 必须为非负整数")
			if f.has("source_fact_id") and (not _is_int(f["source_fact_id"]) or int(f["source_fact_id"]) < 0): return _bad_field(p, "source_fact_id", "store source_fact_id 必须为非负整数")
		elif kind == "harvest_yield":
			if not _valid_crop(f.get("crop_id", null)): return _fail("E_REPORT_RECONCILE_MISMATCH", "harvest_yield crop_id 枚举非法", p + ".crop_id")
			if not _is_str(f.get("output_kind", null)) or not ["grain", "fiber"].has(str(f["output_kind"])): return _fail("E_REPORT_RECONCILE_MISMATCH", "harvest_yield output_kind 非法", p + ".output_kind")
			for k in ["output_units", "seed_reserved_he"]:
				if not f.has(k) or not _is_int(f[k]): return _fail("E_REPORT_RECONCILE_MISMATCH", "harvest_yield %s 必须为整数" % k, "%s.%s" % [p, k])
				if int(f[k]) < 0: return _fail("E_REPORT_RECONCILE_MISMATCH", "harvest_yield %s 不得为负" % k, "%s.%s" % [p, k])
			if f.has("seed_used_he"): return _fail("E_REPORT_RECONCILE_MISMATCH", "旧 harvest_yield 不得使用 seed_used_he", p + ".seed_used_he")
			if f.has("v3_net") or f.has("v3_net_harvest_he"): return _fail("E_REPORT_RECONCILE_MISMATCH", "旧 harvest_yield 不得含 v3_net* 字段", p + ".v3_net_harvest_he")
			if not _is_dict(f.get("yield_breakdown", null)): return _fail("E_REPORT_RECONCILE_MISMATCH", "harvest_yield 缺少 yield_breakdown", p + ".yield_breakdown")
			var yb: Dictionary = f["yield_breakdown"] as Dictionary
			for k in ["gross_candidate_he", "field_harvest_loss_he", "net_harvest_he", "sown_area_mu"]:
				if not yb.has(k) or not _is_int(yb[k]): return _fail("E_REPORT_RECONCILE_MISMATCH", "yield_breakdown 字段 %s 必须为整数" % k, "%s.yield_breakdown.%s" % [p, k])
			for k in ["stored_he", "general_stored_he", "overflow_loss_he", "stored_units", "stored_lots"]:
				if f.has(k) and k != "stored_lots" and not _is_int(f[k]): return _fail("E_REPORT_RECONCILE_MISMATCH", "harvest_yield %s 必须为整数" % k, "%s.%s" % [p, k])
			if str(f["output_kind"]) == "grain":
				if not _is_str(f.get("inventory_posting_status", null)) or str(f.get("inventory_posting_status", "")) != "POSTED_W3_04_GRANARY":
					return _fail("E_REPORT_RECONCILE_MISMATCH", "籽粒 harvest_yield 必须 POSTED", p + ".inventory_posting_status")
		elif kind == "withdrawal":
			if not _is_str(f.get("account", null)) or not ACCOUNTS.has(f["account"]): return _bad_field(p, "account", "withdrawal account 非法")
			if not _is_str(f.get("reason", null)): return _bad_field(p, "reason", "withdrawal reason 必须为字符串")
			var acct: String = str(f["account"])
			if not (WITHDRAW_REASONS.get(acct, []) as Array).has(str(f["reason"])):
				return _fail("E_REPORT_UNSUPPORTED_FACT_KIND", "withdrawal/%s 不允许 reason=%s" % [acct, str(f["reason"])], p + ".reason")
			if ver >= 6 and not ((acct == "general" and str(f["reason"]) == "food") or (acct == "relief" and str(f["reason"]) == "relief_food") or (ver >= 7 and acct == "general" and str(f["reason"]) == "engineering")):
				return _fail("E_REPORT_UNSUPPORTED_FACT_KIND", "v%d 旧账 withdrawal 仅允许 general/food、relief/relief_food%s，实得 %s/%s" % [ver, "或 v7 受控水账 general/engineering" if ver >= 7 else "", acct, str(f["reason"])], p + ".reason")
			if not _is_arr(f.get("withdrawals", null)): return _bad_field(p, "withdrawals", "withdrawals 必须为数组")
			var wsum: int = 0
			var wl: Array = f["withdrawals"] as Array
			for j in range(wl.size()):
				if not _is_dict(wl[j]): return _bad_field(p, "withdrawals[%d]" % j)
				var w: Dictionary = wl[j] as Dictionary
				if not _valid_crop(w.get("crop_id", null)): return _bad_field(p, "withdrawals[%d].crop_id" % j, "withdrawal crop_id 枚举非法")
				if not _is_int(w.get("quantity_he", null)): return _bad_field(p, "withdrawals[%d].quantity_he" % j, "withdrawal quantity_he 必须为整数")
				if int(w["quantity_he"]) < 0: return _fail("E_REPORT_RECONCILE_MISMATCH", "withdrawal quantity_he 不得为负", "%s.withdrawals[%d].quantity_he" % [p, j])
				wsum += int(w["quantity_he"])
			if f.has("qty_he"):
				if not _is_int(f["qty_he"]) or int(f["qty_he"]) < 0: return _bad_field(p, "qty_he", "withdrawal qty_he 必须为非负整数")
				if int(f["qty_he"]) != wsum: return _fail("E_REPORT_RECONCILE_MISMATCH", "withdrawal 条目合计与 qty_he 不一致", p + ".qty_he")
		elif kind == "earmark":
			if not _is_str(f.get("from_account", null)) or not ACCOUNTS.has(f["from_account"]): return _bad_field(p, "from_account")
			if not _is_str(f.get("to_account", null)) or not ACCOUNTS.has(f["to_account"]): return _bad_field(p, "to_account")
			var to_a: String = str(f["to_account"])
			var allowed_reason: String = "seed_reserve" if to_a == "seed" else ("relief_refill" if to_a == "relief" else "")
			if allowed_reason == "" or str(f.get("from_account", "")) != "general": return _fail("E_REPORT_RECONCILE_MISMATCH", "earmark 账户方向非法", p + ".to_account")
			if not _is_str(f.get("reason", null)) or str(f["reason"]) != allowed_reason: return _fail("E_REPORT_UNSUPPORTED_FACT_KIND", "earmark reason 非法", p + ".reason")
			if not _is_arr(f.get("moved_lots", null)): return _bad_field(p, "moved_lots")
			var ml: Array = f["moved_lots"] as Array
			for j in range(ml.size()):
				if not _is_dict(ml[j]): return _bad_field(p, "moved_lots[%d]" % j)
				var m: Dictionary = ml[j] as Dictionary
				if not _valid_crop(m.get("crop_id", null)): return _bad_field(p, "moved_lots[%d].crop_id" % j, "earmark crop_id 枚举非法")
				if not _is_int(m.get("quantity_he", null)) or int(m["quantity_he"]) < 0: return _bad_field(p, "moved_lots[%d].quantity_he" % j, "earmark quantity_he 必须为非负整数")
		elif kind == "sow":
			if not _valid_crop(f.get("crop_id", null)): return _bad_field(p, "crop_id", "sow crop_id 枚举非法")
			if not _is_int(f.get("seed_used_he", null)) or int(f["seed_used_he"]) < 0: return _bad_field(p, "seed_used_he", "sow seed_used_he 必须为非负整数")
		elif kind == "spoilage_loss":
			if not _is_arr(f.get("entries", null)): return _bad_field(p, "entries")
			var el: Array = f["entries"] as Array
			for j in range(el.size()):
				if not _is_dict(el[j]): return _bad_field(p, "entries[%d]" % j)
				var e: Dictionary = el[j] as Dictionary
				if not _is_str(e.get("account", null)) or not ACCOUNTS.has(e["account"]): return _bad_field(p, "entries[%d].account" % j)
				if not _valid_crop(e.get("crop_id", null)): return _bad_field(p, "entries[%d].crop_id" % j, "spoilage crop_id 枚举非法")
				if not _is_int(e.get("loss_he", null)) or int(e["loss_he"]) < 0: return _bad_field(p, "entries[%d].loss_he" % j, "spoilage loss_he 必须为非负整数")
		elif kind == "relief_refill":
			if not _is_arr(f.get("refill_lots", null)): return _bad_field(p, "refill_lots")
			var rl: Array = f["refill_lots"] as Array
			for j in range(rl.size()):
				if not _is_dict(rl[j]): return _bad_field(p, "refill_lots[%d]" % j)
				var rle: Dictionary = rl[j] as Dictionary
				if not _valid_crop(rle.get("crop_id", null)): return _bad_field(p, "refill_lots[%d].crop_id" % j, "relief_refill crop_id 枚举非法")
				if not _is_int(rle.get("quantity_he", null)) or int(rle["quantity_he"]) < 0: return _bad_field(p, "refill_lots[%d].quantity_he" % j, "relief_refill quantity_he 必须为非负整数")
		# v6/v7 自动事实唯一性：同类同键不得重复（与 from_snapshot_v6 审计一致）。
		if ver >= 6:
			var dk: String = ""
			if kind == "spoilage_loss":
				dk = "spoilage_loss|%s|%s" % [str(f.get("region_id", "")), str(f.get("month_key", ""))]
			elif kind == "relief_refill" or kind == "relief_refill_shortfall":
				dk = "%s|%s|%s" % [kind, str(f.get("region_id", "")), str(f.get("year", ""))]
			elif kind == "weather_month":
				dk = "weather_month|%s|%s|%s" % [str(f.get("region_id", "")), str(f.get("year", "")), str(f.get("month", ""))]
			if dk != "":
				if seen_auto.has(dk):
					return _fail("E_REPORT_RECONCILE_MISMATCH", "v%d 旧账出现重复自动事实：%s" % [ver, dk], p + ".fact_id")
				seen_auto[dk] = fid
	return {"ok": true}

static func _validate_v6_ledger(ex6: Dictionary) -> Dictionary:
	var led: Array = ex6["ledger"] as Array
	for i in range(led.size()):
		var f: Dictionary = led[i] as Dictionary
		var fid: int = int(f.get("fact_id", i + 1))
		var p: String = "w3_extra.v6.ledger[%d]" % fid
		if not _is_int(f.get("fact_id", null)) or fid != i + 1:
			return _fail("E_REPORT_RECONCILE_MISMATCH", "v6 账本 fact_id 必须从 1 连续唯一递增", p + ".fact_id")
		if not _is_str(f.get("kind", null)): return _bad_field(p, "kind")
		var kind: String = str(f["kind"])
		if not V6_LEDGER_KINDS.has(kind): return _fail("E_REPORT_UNSUPPORTED_FACT_KIND", "v6 账本出现未支持 kind=%s" % kind, p + ".kind")
		if not _is_str(f.get("region_id", null)): return _bad_field(p, "region_id")
		var dshape: Dictionary = _check_fact_date_shape(f, p)
		if not bool(dshape.get("ok", false)): return dshape
		if ["opening_food", "cattle_bonus_harvest"].has(kind) and not f.has("after_old_fact_id"):
			return _bad_field(p, "after_old_fact_id", "opening_food/cattle_bonus_harvest 必须带原始整数 after_old_fact_id")
		if f.has("after_old_fact_id") and not _is_int(f["after_old_fact_id"]):
			return _bad_field(p, "after_old_fact_id", "after_old_fact_id 必须为整数")
		if kind == "opening_food":
			for k in ["D", "before_food_he", "room_he", "target_he", "raw_need_he", "topup_he", "shortfall_he", "store_fact_id"]:
				if not f.has(k) or not _is_int(f[k]): return _bad_field(p, k, "opening_food 字段必须为整数")
			if not _valid_crop(f.get("crop_id", null)): return _bad_field(p, "crop_id", "opening_food crop_id 枚举非法")
			if not _is_str(f.get("account", null)) or not ACCOUNTS.has(f["account"]): return _bad_field(p, "account", "opening_food account 非法")
			if not _is_str(f.get("reason", null)):
				return _bad_field(p, "reason", "opening_food reason 必须为字符串")
			if str(f["reason"]) != "external_store":
				return _fail("E_REPORT_RECONCILE_MISMATCH", "opening_food reason 必须严格为 external_store", p + ".reason")
		elif kind == "cattle_bonus_harvest":
			for k in ["harvest_fact_id", "store_fact_id", "bp", "v3_net_harvest_he", "room_before_he", "bonus_he", "stored_he", "overflow_he", "after_old_fact_id", "year", "month", "day"]:
				if not f.has(k) or not _is_int(f[k]): return _bad_field(p, k, "cattle_bonus_harvest 字段必须为整数")
			if not _valid_crop(f.get("crop_id", null)): return _bad_field(p, "crop_id", "cattle_bonus_harvest crop_id 枚举非法")
		elif kind == "diet_month":
			for k in ["year", "month", "day", "demand_he", "grain_general_he", "grain_relief_he", "grain_he", "old_grain_he", "meat_stock_before_he", "meat_eaten_he", "meat_stock_after_he", "satiety_before", "satiety_after", "diet_health_before", "diet_health_after"]:
				if not f.has(k) or not _is_int(f[k]): return _bad_field(p, k, "diet_month 字段必须为整数")
			if not _is_arr(f.get("grain_crop_kinds", null)): return _bad_field(p, "grain_crop_kinds", "grain_crop_kinds 必须为数组")
			for ckv in (f["grain_crop_kinds"] as Array):
				if not _valid_crop(ckv): return _bad_field(p, "grain_crop_kinds", "grain_crop_kinds 含非法作物")
			if not _is_arr(f.get("withdrawal_fact_ids", null)): return _bad_field(p, "withdrawal_fact_ids", "withdrawal_fact_ids 必须为数组")
			for widv in (f["withdrawal_fact_ids"] as Array):
				if not _is_int(widv): return _bad_field(p, "withdrawal_fact_ids", "withdrawal_fact_ids 必须只含整数")
		elif kind == "livestock_month":
			for k in ["year", "month", "day", "labor_fact_id", "labor_request_id", "labor_required_days", "labor_allocated_days", "labor_sat_bp", "hunt_roll", "hunt_raw_he", "hunt_meat_he", "pork_meat_he", "egg_meat_he", "mutton_meat_he", "meat_production_he", "meat_before_production_he", "meat_overflow_he", "meat_after_production_he", "cattle_hide_added_units", "arrow_feather_added_units", "wool_added_units", "wool_stock_before_winter_units", "winter_wool_need_units", "winter_wool_consumed_units", "winter_wool_shortfall_units", "wool_stock_after_units", "manure_base_units", "manure_added_units", "amendments_manure_before_units", "amendments_manure_after_units", "cattle_harvest_bonus_bp", "dog_governance_points"]:
				if not f.has(k) or not _is_int(f[k]): return _bad_field(p, k, "livestock_month 字段必须为整数")
			if not f.has("labor_shortfall_flag") or not _is_bool(f["labor_shortfall_flag"]): return _bad_field(p, "labor_shortfall_flag", "labor_shortfall_flag 必须为布尔")
			if not _is_dict(f.get("heads_snapshot", null)) or not _keys_exact(f["heads_snapshot"] as Dictionary, ANIMALS): return _bad_field(p, "heads_snapshot", "heads_snapshot 必须恰含六畜")
			var hs: Dictionary = f["heads_snapshot"] as Dictionary
			for a in ANIMALS:
				if not _is_int(hs[a]): return _bad_field(p, "heads_snapshot.%s" % a, "头数必须为整数")
				if int(hs[a]) < 0: return _fail("E_REPORT_RECONCILE_MISMATCH", "头数不得为负", "%s.heads_snapshot.%s" % [p, a])
		elif kind == "livestock_adjust":
			# W3-06 真实事实只带 date{year,month,day} 与 day_index，没有顶层 year/month/day。
			if not f.has("date") or not _is_dict(f["date"]):
				return _bad_field(p, "date", "livestock_adjust 缺 date 对象")
			for k in ["count_before", "count_after"]:
				if not f.has(k) or not _is_int(f[k]): return _bad_field(p, k, "livestock_adjust 字段必须为整数")
			if not _is_str(f.get("animal", null)) or not ANIMALS.has(f["animal"]): return _bad_field(p, "animal", "livestock_adjust animal 枚举非法")
	return {"ok": true}

static func _canonical(v: Variant) -> String:
	return EconomyLoader.canonical_text(v)

static func _ord(year: int, month: int) -> int:
	return year * 12 + (month - 1)

static func _parse_ym(s: Variant) -> int:
	if typeof(s) != TYPE_STRING:
		return -2147483647
	var re: RegEx = RegEx.new()
	# 规范年写法：0 或 -?非零首位，不允许前导零（如 -0770）、加号、正数前导零。
	re.compile("^(0|-?[1-9][0-9]*)-([0-9]{2})$")
	var m: RegExMatch = re.search(str(s))
	if m == null:
		return -2147483647
	var y: int = int(m.get_string(1))
	var mo: int = int(m.get_string(2))
	if mo < 1 or mo > 12:
		return -2147483647
	return _ord(y, mo)

static func _fmt_ym(o: int) -> String:
	var y: int = int(floor(float(o) / 12.0))
	return "%d-%02d" % [y, o - y * 12 + 1]

static func _get_tables_view(tables_or_view: Variant) -> Dictionary:
	if typeof(tables_or_view) == TYPE_DICTIONARY:
		var d: Dictionary = tables_or_view as Dictionary
		if typeof(d.get("tables", null)) != TYPE_DICTIONARY or typeof(d.get("tables_hash", null)) != TYPE_STRING:
			return {}
		return {"tables": d["tables"], "tables_hash": str(d["tables_hash"])}
	if typeof(tables_or_view) == TYPE_OBJECT:
		var o: Object = tables_or_view as Object
		var tv: Variant = o.get("tables")
		var hv: Variant = o.get("tables_hash")
		if typeof(tv) != TYPE_DICTIONARY or typeof(hv) != TYPE_STRING:
			return {}
		return {"tables": tv, "tables_hash": str(hv)}
	return {}

static func _fail_table(field_path: String, msg: String) -> Dictionary:
	return _fail("E_REPORT_TABLES_HASH_MISMATCH", msg, field_path)

## 只读报表视图导出：独立于旧 report_view() 的原始 {rules,economy} 字典。
## 注意：这是 DTO 数据，不含可变会话句柄；调用方只读使用。

static func build(snapshot: Dictionary, tables_or_view: Variant, scope: Dictionary, source: String) -> Dictionary:
	if typeof(snapshot) != TYPE_DICTIONARY:
		return _fail("E_REPORT_SCHEMA_UNSUPPORTED", "snapshot 必须为字典", "snapshot")
	var snap: Dictionary = (snapshot as Dictionary).duplicate(true)
	if typeof(scope) != TYPE_DICTIONARY:
		return _fail("E_REPORT_SCOPE_INVALID", "scope 必须为字典", "scope")
	if typeof(source) != TYPE_STRING or not ["actual", "scenario"].has(str(source)):
		return _fail("E_REPORT_SOURCE_INVALID", "source 仅允许 actual|scenario", "source")
	if not snap.has("w3_schema_version") or typeof(snap["w3_schema_version"]) != TYPE_INT:
		return _fail("E_REPORT_SCHEMA_UNSUPPORTED", "缺失或非法 w3_schema_version", "w3_schema_version")
	var ver: int = int(snap["w3_schema_version"])
	if ver < 4 or ver > 7:
		return _fail("E_REPORT_SCHEMA_UNSUPPORTED", "不支持的 w3_schema_version=%d" % ver, "w3_schema_version")
	var tv: Dictionary = _get_tables_view(tables_or_view)
	if tv.is_empty():
		return _fail("E_REPORT_SCHEMA_UNSUPPORTED", "tables_or_view 必须为只读视图/tables+tables_hash 字典", "tables_or_view")
	var tables: Dictionary = (tv["tables"] as Dictionary).duplicate(true)
	var view_hash: String = str(tv["tables_hash"])
	var top_keys: Array = ["w3_schema_version", "rules", "economy"]
	if ver >= 6:
		top_keys.append("w3_extra")
	if not _keys_exact(snap, top_keys):
		return _fail("E_REPORT_SCHEMA_UNSUPPORTED", "快照顶层字段与版本不匹配", "snapshot")
	if ver == 4 and snap.has("w3_extra"):
		return _fail("E_REPORT_SCHEMA_UNSUPPORTED", "v4 不得携带 w3_extra", "w3_extra")
	if typeof(snap["rules"]) != TYPE_DICTIONARY or typeof(snap["economy"]) != TYPE_DICTIONARY:
		return _fail("E_REPORT_SCHEMA_UNSUPPORTED", "rules/economy 必须为字典", "snapshot")
	var extra_v6: Dictionary = {}
	var extra_ww: Dictionary = {}
	if ver >= 6:
		if typeof(snap["w3_extra"]) != TYPE_DICTIONARY:
			return _fail("E_REPORT_SCHEMA_UNSUPPORTED", "w3_extra 必须为字典", "w3_extra")
		var ex: Dictionary = snap["w3_extra"] as Dictionary
		var exkeys: Array = ["v6"]
		if ver == 7:
			exkeys.append("waterworks_v1")
		if not _keys_exact(ex, exkeys):
			return _fail("E_REPORT_SCHEMA_UNSUPPORTED", "w3_extra 容器集合非法", "w3_extra")
		if typeof(ex["v6"]) != TYPE_DICTIONARY:
			return _fail("E_REPORT_SCHEMA_UNSUPPORTED", "w3_extra.v6 必须为字典", "w3_extra.v6")
		extra_v6 = ex["v6"] as Dictionary
		if not _keys_exact(extra_v6, ["state", "ledger", "rng", "next_fact_id", "tables_hash"]) or typeof(extra_v6["state"]) != TYPE_DICTIONARY or typeof(extra_v6["ledger"]) != TYPE_ARRAY or typeof(extra_v6["rng"]) != TYPE_DICTIONARY or typeof(extra_v6["tables_hash"]) != TYPE_STRING or typeof(extra_v6["next_fact_id"]) != TYPE_INT:
			return _fail("E_REPORT_SCHEMA_UNSUPPORTED", "w3_extra.v6 容器结构非法", "w3_extra.v6")
		if int(extra_v6["next_fact_id"]) != (extra_v6["ledger"] as Array).size() + 1:
			return _fail("E_REPORT_SNAPSHOT_MALFORMED", "w3_extra.v6 next_fact_id 与 ledger 不匹配", "w3_extra.v6.next_fact_id")
		if ver == 7:
			if typeof(ex["waterworks_v1"]) != TYPE_DICTIONARY:
				return _fail("E_REPORT_SCHEMA_UNSUPPORTED", "w3_extra.waterworks_v1 必须为字典", "w3_extra.waterworks_v1")
			extra_ww = ex["waterworks_v1"] as Dictionary
			if not _keys_exact(extra_ww, ["state", "ledger", "next_fact_id", "tables_hash"]) or typeof(extra_ww["state"]) != TYPE_DICTIONARY or typeof(extra_ww["ledger"]) != TYPE_ARRAY or typeof(extra_ww["tables_hash"]) != TYPE_STRING or typeof(extra_ww["next_fact_id"]) != TYPE_INT:
				return _fail("E_REPORT_SCHEMA_UNSUPPORTED", "w3_extra.waterworks_v1 容器结构非法", "w3_extra.waterworks_v1")
			if int(extra_ww["next_fact_id"]) != (extra_ww["ledger"] as Array).size() + 1:
				return _fail("E_REPORT_SNAPSHOT_MALFORMED", "waterworks_v1 next_fact_id 与 ledger 不匹配", "w3_extra.waterworks_v1.next_fact_id")
	# 表键集合与版本精确匹配
	var expected_keys: Array = EconomyLoader.V4_TABLE_KEYS
	if ver == 6:
		expected_keys = EconomyLoader.V6_TABLE_KEYS
	elif ver == 7:
		expected_keys = EconomyLoader.V7_TABLE_KEYS
	if not _keys_exact(tables, expected_keys):
		return _fail("E_REPORT_TABLES_HASH_MISMATCH", "表集合与版本不匹配或缺少表", "tables_or_view.tables")
	var calc_hash: String = ""
	if ver == 4:
		calc_hash = EconomyLoader.hash_tables_v4(tables)
	elif ver == 6:
		calc_hash = EconomyLoader.hash_tables_v6(tables)
	else:
		calc_hash = EconomyLoader.hash_tables_v7(tables)
	if view_hash != calc_hash:
		return _fail_table("tables_or_view.tables_hash", "tables_or_view.tables_hash 与规范重算不一致")
	if ver == 6:
		if str(extra_v6["tables_hash"]) != calc_hash:
			return _fail_table("w3_extra.v6.tables_hash", "v6 容器 tables_hash 不一致")
	elif ver == 7:
		if str(extra_ww["tables_hash"]) != calc_hash:
			return _fail_table("w3_extra.waterworks_v1.tables_hash", "v7 完整表哈希不一致")
		var sub: Dictionary = {}
		for k in EconomyLoader.V6_TABLE_KEYS:
			sub[k] = tables[k]
		var v6calc: String = EconomyLoader.hash_tables_v6(sub)
		if str(extra_v6["tables_hash"]) != v6calc:
			return _fail_table("w3_extra.v6.tables_hash", "v6 冻结子集 tables_hash 不一致")
	# 快照结构（必须能在不重演的情况下安全读取）
	var econ: Dictionary = snap["economy"] as Dictionary
	if ver == 4 and (not _is_str(econ.get("table_hash", null)) or str(econ.get("table_hash", "")) != calc_hash):
		return _fail_table("economy.table_hash", "v4 快照 economy.table_hash 与表集合不一致")
	for k in ["state", "ledger", "next_fact_id", "next_lot_id", "next_request_id", "idempotency_keys", "remainder_carries", "table_hash"]:
		if not econ.has(k):
			return _fail("E_REPORT_SNAPSHOT_MALFORMED", "economy 缺少键 %s" % k, "economy.%s" % k)
	if typeof(econ["state"]) != TYPE_DICTIONARY or typeof(econ["ledger"]) != TYPE_ARRAY:
		return _fail("E_REPORT_SNAPSHOT_MALFORMED", "economy.state/ledger 类型非法", "economy")
	if not _is_int(econ["next_fact_id"]) or int(econ["next_fact_id"]) != (econ["ledger"] as Array).size() + 1:
		return _fail("E_REPORT_SNAPSHOT_MALFORMED", "economy next_fact_id 与 ledger 不匹配", "economy.next_fact_id")
	var state: Dictionary = econ["state"] as Dictionary
	if typeof(state.get("regions", null)) != TYPE_DICTIONARY or typeof(state.get("granaries", null)) != TYPE_DICTIONARY:
		return _fail("E_REPORT_SNAPSHOT_MALFORMED", "economy.state 缺少 regions/granaries", "economy.state")
	if typeof((state["granaries"] as Dictionary).get("regions", null)) != TYPE_DICTIONARY:
		return _fail("E_REPORT_SNAPSHOT_MALFORMED", "granaries.regions 缺失", "economy.state.granaries")
	if typeof(snap["rules"]) != TYPE_DICTIONARY or not (snap["rules"] as Dictionary).has("seed"):
		return _fail("E_REPORT_SNAPSHOT_MALFORMED", "rules 缺少 seed", "rules")
	# 规范 scope
	var scope_n: Dictionary = {}
	var scope_r: Dictionary = _normalize_scope(scope, state)
	if not bool(scope_r.get("ok", false)):
		return scope_r
	scope_n = scope_r["scope"]
	var rids: Array = scope_n["region_ids"]
	var ckr: Dictionary = _clock_ord(snap)
	if not bool(ckr.get("ok", false)):
		return ckr
	if int(scope_n["to_ord"]) != int(ckr["ord"]):
		return _fail("E_REPORT_SCOPE_INVALID", "W3-08 v1 仅支持 scope.to_ym 等于快照当前月的报告；历史/未来期末的完整旧人口/劳力状态未只读重算，拒绝返回混时点数据", "scope.to_ym")
	# 结构/引用预检
	if ver >= 6:
		for rid in rids:
			if not (extra_v6["state"] as Dictionary).get("regions", {}).has(rid):
				return _fail("E_REPORT_SNAPSHOT_MALFORMED", "v6 容器缺少地区 %s" % str(rid), "w3_extra.v6.state.regions")
	# 旧账本基础形状、严格类型/枚举、连续唯一 id 与全部事实校验
	var all_old: Array = econ["ledger"] as Array
	for i in range(all_old.size()):
		if typeof(all_old[i]) != TYPE_DICTIONARY:
			return _fail("E_REPORT_SNAPSHOT_MALFORMED", "旧账本事实必须为字典", "economy.ledger[%d]" % i)
	var old_check: Dictionary = _validate_old_ledger(econ, ver)
	if not bool(old_check.get("ok", false)): return old_check
	if ver >= 6:
		var vl: Array = extra_v6["ledger"] as Array
		for i in range(vl.size()):
			if typeof(vl[i]) != TYPE_DICTIONARY:
				return _fail("E_REPORT_SNAPSHOT_MALFORMED", "v6 ledger 必须为字典", "w3_extra.v6.ledger[%d]" % i)
		var v6_check: Dictionary = _validate_v6_ledger(extra_v6)
		if not bool(v6_check.get("ok", false)): return v6_check
		for i in range(vl.size()):
			var vf: Dictionary = vl[i] as Dictionary
			if not vf.has("fact_id") or typeof(vf["fact_id"]) != TYPE_INT or not vf.has("kind"):
				return _fail("E_REPORT_SNAPSHOT_MALFORMED", "v6 事实缺少 fact_id/kind", "w3_extra.v6.ledger[%d]" % i)
			if not V6_LEDGER_KINDS.has(str(vf["kind"])):
				if _fact_in_scope(vf, rids, scope_n["from_ord"], scope_n["to_ord"]):
					return _fail("E_REPORT_UNSUPPORTED_FACT_KIND", "范围内 v6 ledger 出现未支持 kind=%s" % str(vf["kind"]), "w3_extra.v6.ledger[%d].kind" % i)
	# 生成章节：先重算四账流水，再由 R2 期末余额汇总同一 scope 的 R1 四账
	var sections: Dictionary = {}
	var r2: Dictionary = _build_r2(snap, state, tables, rids, scope_n, ver)
	if not bool(r2.get("ok", false)): return r2
	sections["grain_flow"] = r2["section"]
	var r1: Dictionary = _build_r1(snap, state, extra_v6, rids, scope_n, ver, r2["section"]["rows"] as Array)
	if not bool(r1.get("ok", false)): return r1
	sections["city_overview"] = r1["section"]
	var r3: Dictionary = _build_r3(snap, econ, state, rids, scope_n, ver)
	if not bool(r3.get("ok", false)): return r3
	sections["yield_bridge"] = r3["section"]
	if ver == 4:
		for k in ["diet_month", "livestock_month", "opening_and_bonus_ledger", "waterworks_summary"]:
			sections[k] = {"status": "not_applicable", "reason": "W3_05_06_07_NOT_APPLICABLE_TO_V4"}
	else:
		var r4: Dictionary = _build_r4(snap, extra_v6, tables, rids, scope_n, ver)
		if not bool(r4.get("ok", false)): return r4
		sections["diet_month"] = r4["section"]
		var r5: Dictionary = _build_r5(snap, extra_v6, tables, rids, scope_n, ver)
		if not bool(r5.get("ok", false)): return r5
		sections["livestock_month"] = r5["section"]
		var r6: Dictionary = _build_r6(snap, econ, extra_v6, rids, scope_n, ver)
		if not bool(r6.get("ok", false)): return r6
		sections["opening_and_bonus_ledger"] = r6["section"]
		# 跨表/状态闭合：R4 与 R5 的肉池、最终 v6 状态
		var rr: Dictionary = _check_v6_closures(snap, state, extra_v6, rids, ver)
		if not bool(rr.get("ok", false)): return rr
		sections["waterworks_summary"] = ({"status": "not_available", "reason": "W3_07_REPORT_SECTION_NOT_IMPLEMENTED_IN_W3_08_V1"} if ver == 7 else {"status": "not_applicable", "reason": "W3_07_NOT_APPLICABLE_TO_V6"})
	var snap_hash: String = _sha256_text(_canonical(snap))
	var scope_pub: Dictionary = {
		"kind": str(scope_n["kind"]),
		"region_ids": (scope_n["region_ids"] as Array).duplicate(true),
		"from_ym": str(scope_n["from_ym"]),
		"to_ym": str(scope_n["to_ym"]),
	}
	var envelope: Dictionary = {
		"report_version": REPORT_VERSION, "schema_version": ver, "tables_hash": calc_hash,
		"snapshot_hash": snap_hash, "scope": scope_pub, "source": str(source), "sections": sections, "warnings": [],
	}
	# R8 纯函数：基于同一 envelope 已可用章节
	var r8: Dictionary = analyze_shortage(envelope, scope_pub)
	envelope["sections"]["shortage_analysis"] = r8
	if _canonical(snapshot) != _canonical(snap):
		return _fail("E_REPORT_RECONCILE_MISMATCH", "Builder 不得修改入参", "snapshot")
	return {"ok": true, "report": envelope}

static func _normalize_scope(scope: Dictionary, state: Dictionary) -> Dictionary:
	for k in scope.keys():
		if not ["kind", "region_ids", "from_ym", "to_ym"].has(str(k)):
			return _fail("E_REPORT_SCOPE_INVALID", "scope 含未知字段 %s" % str(k), "scope")
	if not scope.has("kind") or not ["region", "nation", "all"].has(str(scope["kind"])):
		return _fail("E_REPORT_SCOPE_INVALID", "scope.kind 非法", "scope.kind")
	if typeof(scope.get("from_ym", null)) != TYPE_STRING or typeof(scope.get("to_ym", null)) != TYPE_STRING:
		return _fail("E_REPORT_SCOPE_INVALID", "scope.from_ym/to_ym 必须为 YYYY-MM 字符串", "scope")
	var fo: int = _parse_ym(scope["from_ym"])
	var to: int = _parse_ym(scope["to_ym"])
	if fo == -2147483647 or to == -2147483647 or fo > to:
		return _fail("E_REPORT_SCOPE_INVALID", "scope 年月非法或 from_ym>to_ym", "scope")
	var regs: Dictionary = state["regions"] as Dictionary
	var active: Array = regs.keys()
	active.sort()
	var chosen: Array = []
	var kind: String = str(scope["kind"])
	if kind == "region":
		if typeof(scope.get("region_ids", null)) != TYPE_ARRAY or (scope["region_ids"] as Array).is_empty():
			return _fail("E_REPORT_SCOPE_INVALID", "kind=region 需要非空 region_ids", "scope.region_ids")
		var seen: Dictionary = {}
		for rv in scope["region_ids"]:
			if typeof(rv) != TYPE_STRING or str(rv) == "" or not regs.has(str(rv)):
				return _fail("E_REPORT_SCOPE_INVALID", "scope.region_ids 含未知或非法地区", "scope.region_ids")
			if not seen.has(str(rv)):
				seen[str(rv)] = true
				chosen.append(str(rv))
		chosen.sort()
	else:
		chosen = active.duplicate()
	return {"ok": true, "scope": {"kind": kind, "region_ids": chosen, "from_ym": str(scope["from_ym"]), "to_ym": str(scope["to_ym"]), "from_ord": fo, "to_ord": to}}

static func _ym_of_fact(f: Dictionary) -> int:
	if f.has("date") and typeof(f["date"]) == TYPE_DICTIONARY:
		var d: Dictionary = f["date"] as Dictionary
		if d.has("year") and d.has("month"):
			return _ord(int(d["year"]), int(d["month"]))
	if f.has("year") and f.has("month"):
		return _ord(int(f["year"]), int(f["month"]))
	return -2147483647

static func _rid_of_fact(f: Dictionary) -> String:
	for k in ["region_id", "to_region_id", "from_region_id"]:
		if f.has(k) and typeof(f[k]) == TYPE_STRING:
			return str(f[k])
	return ""

static func _fact_in_scope(f: Dictionary, rids: Array, from_ord: int, to_ord: int) -> bool:
	var rid: String = _rid_of_fact(f)
	if not rids.has(rid):
		return false
	var o: int = _ym_of_fact(f)
	if o == -2147483647:
		return true
	return o >= from_ord and o <= to_ord

static func _sum_cohorts(cohorts: Variant) -> int:
	if typeof(cohorts) != TYPE_ARRAY:
		return 0
	var t: int = 0
	for c in (cohorts as Array):
		if typeof(c) != TYPE_DICTIONARY:
			continue
		var d: Dictionary = c as Dictionary
		for k in ["count", "qty", "population", "heads", "male", "female"]:
			if d.has(k) and typeof(d[k]) == TYPE_INT:
				t += int(d[k]); break
	return t

static func _latest_v6_fact(ledger: Array, kind: String, rid: String, to_ord: int) -> Dictionary:
	var out: Dictionary = {}
	for f in ledger:
		if typeof(f) != TYPE_DICTIONARY or str(f.get("kind", "")) != kind or str(f.get("region_id", "")) != rid:
			continue
		var o: int = _ym_of_fact(f)
		if o == -2147483647 or o <= to_ord:
			out = f as Dictionary
	return out

static func _build_r1(snap: Dictionary, state: Dictionary, ex6: Dictionary, rids: Array, scope: Dictionary, ver: int, r2_rows: Array) -> Dictionary:
	var regions: Array = []
	var as_of: String = str(scope["to_ym"])
	var gl: Dictionary = ((state["granaries"] as Dictionary)["regions"] as Dictionary)
	for rid in rids:
		if not (state["regions"] as Dictionary).has(rid):
			return _fail("E_REPORT_SNAPSHOT_MALFORMED", "state.regions 缺少 %s" % str(rid), "economy.state.regions")
		var reg: Dictionary = state["regions"][rid] as Dictionary
		var g: Dictionary = gl.get(rid, {}) as Dictionary
		# R1 期末四账与 R2 同一 scope.to_ord 的 closing 余额一致（均来自账本只读重算）
		var acct: Dictionary = {}
		for a in ACCOUNTS: acct[a] = 0
		for rv in r2_rows:
			if typeof(rv) != TYPE_DICTIONARY: continue
			var rr: Dictionary = rv as Dictionary
			if str(rr.get("region_id", "")) == str(rid) and acct.has(str(rr.get("account", ""))):
				acct[str(rr["account"])] = int(acct[str(rr["account"])]) + int(rr.get("closing_he", 0))
		var lots: Array = g.get("lots", []) as Array
		var plots: Array = []
		if typeof(reg.get("plots", null)) == TYPE_ARRAY:
			for p in (reg["plots"] as Array):
				if typeof(p) == TYPE_DICTIONARY:
					plots.append({"plot_id": str(p.get("id", "")), "area_mu": int(p.get("area_mu", 0)), "kind": str(p.get("kind", "")), "cultivable": bool(p.get("cultivable", false)), "status": str(p.get("status", "")), "crop_id": str(p.get("crop_id", "")), "fertility": int(p.get("fertility", 0)), "sown_area_mu": int(p.get("sown_area_mu", 0))})
		# 最近一季产量摘要来自旧 harvest_yield
		var latest_h: Dictionary = {}
		var econ_led: Array = ((snap["economy"] as Dictionary)["ledger"] as Array)
		for f in econ_led:
			if typeof(f) == TYPE_DICTIONARY and str(f.get("kind", "")) == "harvest_yield" and str(f.get("region_id", "")) == str(rid):
				var o: int = _ym_of_fact(f as Dictionary)
				if o == -2147483647 or o <= int(scope["to_ord"]):
					latest_h = f as Dictionary
		var diet_latest: Dictionary = {}
		var live_latest: Dictionary = {}
		if ver >= 6:
			diet_latest = _latest_v6_fact(ex6["ledger"] as Array, "diet_month", str(rid), int(scope["to_ord"]))
			live_latest = _latest_v6_fact(ex6["ledger"] as Array, "livestock_month", str(rid), int(scope["to_ord"]))
		var ww: Dictionary = {}
		if ver >= 6 and typeof((ex6["state"] as Dictionary).get("regions", {}).get(rid, null)) == TYPE_DICTIONARY:
			ww = (ex6["state"]["regions"][rid] as Dictionary)
		var row: Dictionary = {
			"region_id": str(rid), "name": str(reg.get("name", "")), "as_of_ym": as_of,
			"population": reg.get("cohorts", []).duplicate(true) if typeof(reg.get("cohorts", null)) == TYPE_ARRAY else [],
			"total_population": _sum_cohorts(reg.get("cohorts", [])),
			"labor_month": (reg.get("labor_month", {}) as Dictionary).duplicate(true),
			"plots": plots, "granary": {"capacity_he": int(g.get("capacity_he", 0)), "accounts": acct, "total_he": 0, "lot_count": lots.size()},
			"latest_harvest": ({"fact_id": int(latest_h.get("fact_id", 0)), "crop_id": str(latest_h.get("crop_id", "")), "output_units": int(latest_h.get("output_units", 0)), "sown_area_mu": int(latest_h.get("sown_area_mu", 0))} if not latest_h.is_empty() else {"status": "not_available", "reason": "NO_HARVEST_FACT_IN_SCOPE"}),
		}
		var tot: int = 0
		for a in ACCOUNTS: tot += int(acct[a])
		row["granary"]["total_he"] = tot
		if ver >= 6:
			var diet_month: String = as_of
			if not diet_latest.is_empty():
				var do: int = _ym_of_fact(diet_latest)
				if do != -2147483647: diet_month = _fmt_ym(do)
			var live_month: String = as_of
			if not live_latest.is_empty():
				var lo: int = _ym_of_fact(live_latest)
				if lo != -2147483647: live_month = _fmt_ym(lo)
			row["diet_latest"] = ({"status": "ok", "fact_id": int(diet_latest.get("fact_id", 0)), "month": diet_month, "satiety_after": int(diet_latest.get("satiety_after", 0)), "diet_health_after": int(diet_latest.get("diet_health_after", 0)), "meat_stock_after_he": int(diet_latest.get("meat_stock_after_he", 0))} if not diet_latest.is_empty() else {"status": "not_available", "reason": "NO_DIET_MONTH_FACT_IN_SCOPE"})
			row["livestock_latest"] = ({"status": "ok", "fact_id": int(live_latest.get("fact_id", 0)), "month": live_month, "heads": (live_latest.get("heads_snapshot", {}) as Dictionary).duplicate(true), "meat_after_production_he": int(live_latest.get("meat_after_production_he", 0)), "meat_stock_after_he": int(diet_latest.get("meat_stock_after_he", live_latest.get("meat_after_production_he", 0))), "strategic_resources": (ww.get("strategic_resources", {}) as Dictionary).duplicate(true)} if not live_latest.is_empty() else {"status": "not_available", "reason": "NO_LIVESTOCK_MONTH_FACT_IN_SCOPE"})
		regions.append(row)
	return {"ok": true, "section": {"status": "ok", "regions": regions}}

static func _bal_key(rid: String, a: String, c: String) -> String:
	return "%s|%s|%s" % [rid, a, c]

static func _bal_add(bal: Dictionary, rid: String, a: String, c: String, q: int) -> void:
	var k: String = _bal_key(rid, a, c)
	bal[k] = int(bal.get(k, 0)) + q

static func _bal_get(bal: Dictionary, rid: String, a: String, c: String) -> int:
	return int(bal.get(_bal_key(rid, a, c), 0))

static func _init_balances(state: Dictionary, tables: Dictionary, rids: Array) -> Dictionary:
	var bal: Dictionary = {}
	var ig: Array = ((tables["initial_granaries"] as Dictionary).get("granaries", []) as Array)
	var seeds_by_rid: Dictionary = {}
	for il in ((tables["initial_lands"] as Dictionary).get("regions", []) as Array):
		if typeof(il) == TYPE_DICTIONARY:
			seeds_by_rid[str(il.get("region_id", ""))] = il.get("seed_store", {}) as Dictionary
	for row in ig:
		if typeof(row) != TYPE_DICTIONARY: continue
		var rid: String = str(row.get("region_id", ""))
		if not rids.has(rid): continue
		var accts: Dictionary = row.get("accounts", {}) as Dictionary
		for a in ["general", "relief", "military"]:
			var q: int = int(accts.get(a, 0))
			if q > 0: _bal_add(bal, rid, a, "millet", q)
		var sd: Dictionary = seeds_by_rid.get(rid, {}) as Dictionary
		var crops: Array = sd.keys(); crops.sort()
		for cid in crops:
			var sq: int = int(sd[cid])
			if sq > 0: _bal_add(bal, rid, "seed", str(cid), sq)
	return bal

static func _apply_old_fact(bal: Dictionary, f: Dictionary, verify: bool) -> String:
	var kind: String = str(f.get("kind", ""))
	var rid: String = _rid_of_fact(f)
	var mc: String = "millet"
	if kind == "store":
		var a: String = str(f.get("account", "")); var c: String = str(f.get("crop_id", mc)); var q: int = int(f.get("qty_he", 0))
		if not ACCOUNTS.has(a) or q < 0: return "store 字段非法"
		_bal_add(bal, rid, a, c, q)
	elif kind == "harvest_yield":
		if str(f.get("output_kind", "")) != "grain": return ""
		if str(f.get("inventory_posting_status", "")) != "POSTED_W3_04_GRANARY": return "harvest_yield 未过账"
		var cid: String = str(f.get("crop_id", "")); var net: int = int(f.get("output_units", 0))
		if not f.has("seed_reserved_he") or f.has("seed_used_he"):
			return "harvest_yield 必须使用 seed_reserved_he，不得使用 seed_used_he"
		if f.has("v3_net") or f.has("v3_net_harvest_he"):
			return "旧 harvest_yield 不接受 v3_net* 字段；净产字段为 output_units"
		var sr: int = int(f["seed_reserved_he"])
		var gs: int = int(f.get("general_stored_he", int(f.get("stored_he", 0)) - sr))
		var st: int = int(f.get("stored_he", sr + gs))
		var ov: int = int(f.get("overflow_loss_he", net - st))
		if sr < 0 or gs < 0 or st != sr + gs or st + ov != net or net < 0 or ov < 0:
			return "harvest_yield 入库/留种/溢出不闭合"
		_bal_add(bal, rid, "seed", cid, sr); _bal_add(bal, rid, "general", cid, gs)
		if f.has("yield_breakdown") and typeof(f["yield_breakdown"]) == TYPE_DICTIONARY:
			var yb: Dictionary = f["yield_breakdown"] as Dictionary
			for k in ["gross_candidate_he", "field_harvest_loss_he", "net_harvest_he", "sown_area_mu"]:
				if not yb.has(k) or typeof(yb[k]) != TYPE_INT:
					return "harvest_yield yield_breakdown 缺少整数字段 %s" % k
			if int(yb["gross_candidate_he"]) - int(yb["field_harvest_loss_he"]) != int(yb["net_harvest_he"]) or int(yb["net_harvest_he"]) != net:
				return "harvest_yield 产量桥不闭合"
		else:
			return "harvest_yield 缺少 yield_breakdown"
	elif kind == "sow":
		var cid2: String = str(f.get("crop_id", "")); var used: int = int(f.get("seed_used_he", 0))
		if used < 0: return "sow seed_used_he 非法"
		_bal_add(bal, rid, "seed", cid2, -used)
	elif kind == "withdrawal":
		var a2: String = str(f.get("account", ""))
		for w in (f.get("withdrawals", []) as Array):
			if typeof(w) == TYPE_DICTIONARY:
				_bal_add(bal, rid, a2, str(w.get("crop_id", mc)), -int(w.get("quantity_he", 0)))
	elif kind == "earmark":
		var fa: String = str(f.get("from_account", "")); var ta: String = str(f.get("to_account", ""))
		for w in (f.get("moved_lots", []) as Array):
			if typeof(w) == TYPE_DICTIONARY:
				var q2: int = int(w.get("quantity_he", 0)); var c2: String = str(w.get("crop_id", mc))
				_bal_add(bal, rid, fa, c2, -q2); _bal_add(bal, rid, ta, c2, q2)
	elif kind == "spoilage_loss":
		for e in (f.get("entries", []) as Array):
			if typeof(e) == TYPE_DICTIONARY:
				_bal_add(bal, rid, str(e.get("account", "")), str(e.get("crop_id", mc)), -int(e.get("loss_he", 0)))
	elif kind == "relief_refill":
		for e in (f.get("refill_lots", []) as Array):
			if typeof(e) == TYPE_DICTIONARY:
				var q3: int = int(e.get("quantity_he", 0)); var c3: String = str(e.get("crop_id", mc))
				_bal_add(bal, rid, "general", c3, -q3); _bal_add(bal, rid, "relief", c3, q3)
	elif kind == "stocktake_shortage":
		var a3: String = str(f.get("account", ""))
		if f.has("withdrawals"):
			for w in (f.get("withdrawals", []) as Array):
				if typeof(w) == TYPE_DICTIONARY:
					_bal_add(bal, rid, a3, str(w.get("crop_id", mc)), -int(w.get("quantity_he", 0)))
		elif f.has("deficits"):
			for w in (f.get("deficits", []) as Array):
				if typeof(w) == TYPE_DICTIONARY:
					_bal_add(bal, rid, a3, str(w.get("crop_id", mc)), -int(w.get("deficit_he", w.get("quantity_he", 0))))
	elif kind == "stocktake_surplus":
		var a4: String = str(f.get("account", ""))
		if f.has("surpluses"):
			for w in (f.get("surpluses", []) as Array):
				if typeof(w) == TYPE_DICTIONARY:
					_bal_add(bal, rid, a4, str(w.get("crop_id", mc)), int(w.get("surplus_he", w.get("quantity_he", 0))))
		else:
			_bal_add(bal, rid, a4, str(f.get("crop_id", mc)), int(f.get("qty_he", f.get("quantity_he", 0))))
	elif kind == "overflow_loss" or kind == "relief_refill_shortfall":
		pass
	return ""

static func _build_r2(snap: Dictionary, state: Dictionary, tables: Dictionary, rids: Array, scope: Dictionary, ver: int) -> Dictionary:
	var econ: Dictionary = snap["economy"] as Dictionary
	var led: Array = econ["ledger"] as Array
	var bal: Dictionary = _init_balances(state, tables, rids)
	var opening: Dictionary = bal.duplicate(true)
	var from_ord: int = int(scope["from_ord"])
	var to_ord: int = int(scope["to_ord"])
	var rows_map: Dictionary = {}
	for rid in rids:
		for a in ACCOUNTS:
			for c in CROPS:
				var row: Dictionary = {"region_id": str(rid), "account": a, "crop_id": c, "opening_he": int(opening.get(_bal_key(str(rid), a, c), 0)), "inflows": [], "outflows": [], "closing_he": 0, "engineering_withdrawals": [], "batch_losses": [], "relief_refill_label": "岁末未保护补粮"}
				rows_map[_bal_key(str(rid), a, c)] = row
	# 按 fact_id 升序逐条应用；只报告范围内流水，但为期末对账重放全部历史事实
	var ordered: Array = led.duplicate(true)
	ordered.sort_custom(func(x, y): return int(x.get("fact_id", 0)) < int(y.get("fact_id", 0)))
	for fv in ordered:
		if typeof(fv) != TYPE_DICTIONARY: continue
		var f: Dictionary = fv as Dictionary
		var rid: String = _rid_of_fact(f)
		if not rids.has(rid): continue
		var o: int = _ym_of_fact(f)
		if o != -2147483647 and o > int(scope["to_ord"]): continue
		var before: Dictionary = bal.duplicate(true)
		var er: String = _apply_old_fact(bal, f, true)
		if er != "":
			return _fail("E_REPORT_RECONCILE_MISMATCH", er, "economy.ledger[%d]" % int(f.get("fact_id", 0)))
		if o == -2147483647 or o < from_ord:
			opening = bal.duplicate(true)
		if o != -2147483647 and (o < int(scope["from_ord"]) or o > int(scope["to_ord"])):
			continue
		var kind: String = str(f.get("kind", ""))
		# 记录差额
		for a in ACCOUNTS:
			for c in CROPS:
				var k: String = _bal_key(rid, a, c)
				var d: int = int(bal.get(k, 0)) - int(before.get(k, 0))
				if d > 0 and rows_map.has(k):
					(rows_map[k]["inflows"] as Array).append({"fact_id": int(f.get("fact_id", 0)), "kind": kind, "qty_he": d})
				elif d < 0 and rows_map.has(k):
					(rows_map[k]["outflows"] as Array).append({"fact_id": int(f.get("fact_id", 0)), "kind": kind, "qty_he": -d})
					if a == "general" and kind == "withdrawal" and str(f.get("reason", "")) == "engineering":
						(rows_map[k]["engineering_withdrawals"] as Array).append({"fact_id": int(f.get("fact_id", 0)), "qty_he": -d, "label": "工程支取（既有 general 用途）"})
				elif d == 0 and kind in ["spoilage_loss", "overflow_loss", "relief_refill_shortfall"] and rows_map.has(k):
					pass
		if kind == "spoilage_loss":
			for e in (f.get("entries", []) as Array):
				if typeof(e) == TYPE_DICTIONARY:
					var ek: String = _bal_key(rid, str(e.get("account", "")), str(e.get("crop_id", "millet")))
					if rows_map.has(ek):
						(rows_map[ek]["batch_losses"] as Array).append({"fact_id": int(f.get("fact_id", 0)), "kind": kind, "account": str(e.get("account", "")), "crop_id": str(e.get("crop_id", "millet")), "loss_he": int(e.get("loss_he", 0)), "entry": (e as Dictionary).duplicate(true)})
		elif kind == "overflow_loss":
			var ok2: String = _bal_key(rid, "general", str(f.get("crop_id", "millet")))
			if rows_map.has(ok2):
				(rows_map[ok2]["batch_losses"] as Array).append({"fact_id": int(f.get("fact_id", 0)), "kind": kind, "account": "general", "crop_id": str(f.get("crop_id", "millet")), "loss_he": int(f.get("quantity_he", 0)), "source_fact_id": int(f.get("source_fact_id", 0)), "reason": str(f.get("reason", ""))})
	# 期末余额填入行并按当前快照对账（仅当 to_ym 等于快照时钟月）
	var gl: Dictionary = (state["granaries"] as Dictionary)["regions"] as Dictionary
	var check_now: bool = true
	var rules_c: Dictionary = snap["rules"] as Dictionary
	if rules_c.has("clock") and typeof(rules_c["clock"]) == TYPE_DICTIONARY:
		var cl: Dictionary = rules_c["clock"] as Dictionary
		if cl.has("year") and cl.has("month") and _ord(int(cl["year"]), int(cl["month"])) != int(scope["to_ord"]):
			check_now = false
	# 测试复审 P1-1：R2 不只核对 accounts 汇总，还必须与 granaries.lots 逐账户/逐作物批次合计一致，
	# 防止“改 accounts 余额 + 伪造一条旧账事实”把账本重放与汇总配平却不动真实批次。
	var lot_bal: Dictionary = {}
	if check_now:
		for rid_l in rids:
			var g_l: Dictionary = gl.get(rid_l, {}) as Dictionary
			if not _is_arr(g_l.get("lots", null)):
				return _fail("E_REPORT_SNAPSHOT_MALFORMED", "granary.lots 必须为数组", "economy.state.granaries.regions.%s.lots" % str(rid_l))
			var lots_l: Array = g_l["lots"] as Array
			for li in range(lots_l.size()):
				if not _is_dict(lots_l[li]):
					return _bad_field("economy.state.granaries.regions.%s.lots[%d]" % [str(rid_l), li], "lot", "lot 必须为字典")
				var lotd: Dictionary = lots_l[li] as Dictionary
				var la: String = str(lotd.get("account", ""))
				var lc: String = str(lotd.get("crop_id", ""))
				if not ACCOUNTS.has(la):
					return _bad_field("economy.state.granaries.regions.%s.lots[%d]" % [str(rid_l), li], "account", "lot account 非法")
				if not _valid_crop(lc):
					return _bad_field("economy.state.granaries.regions.%s.lots[%d]" % [str(rid_l), li], "crop_id", "lot crop_id 枚举非法")
				if not _is_int(lotd.get("quantity_he", null)):
					return _bad_field("economy.state.granaries.regions.%s.lots[%d]" % [str(rid_l), li], "quantity_he", "lot quantity_he 必须为整数")
				if int(lotd["quantity_he"]) < 0:
					return _fail("E_REPORT_RECONCILE_MISMATCH", "lot quantity_he 不得为负", "economy.state.granaries.regions.%s.lots[%d].quantity_he" % [str(rid_l), li])
				var lk: String = _bal_key(str(rid_l), la, lc)
				lot_bal[lk] = int(lot_bal.get(lk, 0)) + int(lotd["quantity_he"])
	var rows: Array = []
	for rid in rids:
		for a in ACCOUNTS:
			# 该区域/账户的作物余额总和用于核对快照 accounts 汇总
			var acct_sum: int = 0
			for c in CROPS:
				var k2: String = _bal_key(str(rid), a, c)
				var row2: Dictionary = rows_map[k2]
				row2["opening_he"] = int(opening.get(k2, 0))
				var q0: int = _bal_get(bal, str(rid), a, c)
				if q0 < 0:
					return _fail("E_REPORT_RECONCILE_MISMATCH", "区域 %s 账户 %s 作物 %s 余额为负" % [str(rid), a, c], "economy.state.granaries.regions.%s.accounts.%s" % [str(rid), a])
				if check_now:
					var lsum: int = int(lot_bal.get(k2, 0))
					if q0 != lsum:
						return _fail("E_REPORT_RECONCILE_MISMATCH", "区域 %s 账户 %s 作物 %s：旧账重放期末余额 %d 与 granary.lots 批次合计 %d 不一致（拒绝仅修改 accounts/伪造事实配平）" % [str(rid), a, c, q0, lsum], "economy.state.granaries.regions.%s.lots" % str(rid))
				row2["closing_he"] = q0
				acct_sum += q0
				rows.append(row2)
			if check_now:
				var g: Dictionary = gl.get(rid, {}) as Dictionary
				if not _is_dict(g.get("accounts", null)):
					return _fail("E_REPORT_SNAPSHOT_MALFORMED", "granary.accounts 必须为字典", "economy.state.granaries.regions.%s.accounts" % str(rid))
				var acct_raw: Dictionary = g["accounts"] as Dictionary
				var akeys: Array = acct_raw.keys(); akeys.sort()
				var want_akeys: Array = ACCOUNTS.duplicate(); want_akeys.sort()
				if akeys != want_akeys:
					return _fail("E_REPORT_RECONCILE_MISMATCH", "granary.accounts 键必须恰为四账（含 seed/military，无未知账户）", "economy.state.granaries.regions.%s.accounts" % str(rid))
				if not _is_dict(acct_raw.get(a, null)) or not _is_int((acct_raw[a] as Dictionary).get("quantity_he", null)):
					return _fail("E_REPORT_SNAPSHOT_MALFORMED", "granary 账户缺少整型 quantity_he", "economy.state.granaries.regions.%s.accounts.%s.quantity_he" % [str(rid), a])
				if int((acct_raw[a] as Dictionary)["quantity_he"]) != acct_sum:
					return _fail("E_REPORT_RECONCILE_MISMATCH", "区域 %s 账户 %s 期末余额与批次重算不一致" % [str(rid), a], "economy.state.granaries.regions.%s.accounts.%s.quantity_he" % [str(rid), a])
	return {"ok": true, "section": {"status": "ok", "accounts_order": ACCOUNTS, "rows": rows, "relief_refill_label": "岁末未保护补粮"}}

static func _build_r3(snap: Dictionary, econ: Dictionary, state: Dictionary, rids: Array, scope: Dictionary, ver: int) -> Dictionary:
	var rows: Array = []
	var led: Array = econ["ledger"] as Array
	for fv in led:
		if typeof(fv) != TYPE_DICTIONARY: continue
		var f: Dictionary = fv as Dictionary
		if str(f.get("kind", "")) != "harvest_yield": continue
		if not _fact_in_scope(f, rids, int(scope["from_ord"]), int(scope["to_ord"])): continue
		var cid: String = str(f.get("crop_id", ""))
		if not f.has("output_units") or typeof(f["output_units"]) != TYPE_INT:
			return _fail("E_REPORT_RECONCILE_MISMATCH", "旧 harvest_yield 缺少顶层 output_units（不得把 v3_net* 当旧字段）", "economy.ledger[%d].output_units" % int(f.get("fact_id", 0)))
		if not f.has("seed_reserved_he") or typeof(f["seed_reserved_he"]) != TYPE_INT or f.has("seed_used_he"):
			return _fail("E_REPORT_RECONCILE_MISMATCH", "旧 harvest_yield 留种字段必须为 seed_reserved_he，不得使用 seed_used_he", "economy.ledger[%d].seed_reserved_he" % int(f.get("fact_id", 0)))
		if not f.has("yield_breakdown") or typeof(f["yield_breakdown"]) != TYPE_DICTIONARY:
			return _fail("E_REPORT_RECONCILE_MISMATCH", "旧 harvest_yield 缺少 yield_breakdown", "economy.ledger[%d].yield_breakdown" % int(f.get("fact_id", 0)))
		var yb: Dictionary = f["yield_breakdown"] as Dictionary
		for k in ["gross_candidate_he", "field_harvest_loss_he", "net_harvest_he", "sown_area_mu"]:
			if not yb.has(k) or typeof(yb[k]) != TYPE_INT:
				return _fail("E_REPORT_RECONCILE_MISMATCH", "yield_breakdown 缺少整数字段 %s" % k, "economy.ledger[%d].yield_breakdown.%s" % [int(f.get("fact_id", 0)), k])
		var out_u: int = int(f["output_units"])
		if int(yb["gross_candidate_he"]) - int(yb["field_harvest_loss_he"]) != int(yb["net_harvest_he"]) or int(yb["net_harvest_he"]) != out_u:
			return _fail("E_REPORT_RECONCILE_MISMATCH", "收获产量桥不闭合", "economy.ledger[%d].yield_breakdown" % int(f.get("fact_id", 0)))
		if str(f.get("output_kind", "")) == "grain" and str(f.get("inventory_posting_status", "")) != "POSTED_W3_04_GRANARY":
			return _fail("E_REPORT_RECONCILE_MISMATCH", "籽粒 harvest_yield 尚未过账", "economy.ledger[%d].inventory_posting_status" % int(f.get("fact_id", 0)))
		var r: Dictionary = {
			"fact_id": int(f.get("fact_id", 0)), "region_id": str(f.get("region_id", "")), "plot_id": str(f.get("plot_id", "")), "crop_id": cid,
			"output_kind": str(f.get("output_kind", "")), "date": (f.get("date", {}).duplicate(true) if typeof(f.get("date", null)) == TYPE_DICTIONARY else {"year": int(f.get("year", 0)), "month": int(f.get("month", 0)), "day": int(f.get("day", 0))}),
			"output_units": out_u, "seed_reserved_he": int(f["seed_reserved_he"]), "seed_field_note": "旧 harvest_yield 留种字段为 seed_reserved_he；seed_used_he 仅属于旧 sow 用种字段",
			"yield_breakdown": {"gross_candidate_he": int(yb["gross_candidate_he"]), "field_harvest_loss_he": int(yb["field_harvest_loss_he"]), "net_harvest_he": int(yb["net_harvest_he"]), "sown_area_mu": int(yb["sown_area_mu"])},
			"stored_he": int(f.get("stored_he", 0)), "overflow_loss_he": int(f.get("overflow_loss_he", 0)), "seed_inventory_added_he": int(f.get("seed_reserved_he", 0)), "general_stored_he": int(f.get("general_stored_he", 0)),
		}
		rows.append(r)
	rows.sort_custom(func(x, y): return int(x["fact_id"]) < int(y["fact_id"]))
	return {"ok": true, "section": {"status": "ok", "rows": rows, "field_mapping": {"net_output": "output_units", "seed_reserved": "seed_reserved_he", "field_loss_bridge": "yield_breakdown"}}}

static func _build_r4(snap: Dictionary, ex6: Dictionary, tables: Dictionary, rids: Array, scope: Dictionary, ver: int) -> Dictionary:
	var diet: Dictionary = tables["diet_params"] as Dictionary
	if not diet.has("adult_male_monthly_ration_he") or not diet.has("opening_food_months") or not diet.has("meat_target_bp") or not diet.has("meat_points_max") or not diet.has("freshness_points_max") or not diet.has("stale_after_days") or not diet.has("diversity_points_per_crop") or not diet.has("max_edible_crop_kinds") or not diet.has("satiety_loss_full_gap_points") or not diet.has("satiety_recovery_points"):
		return _fail("E_REPORT_SNAPSHOT_MALFORMED", "diet_params 缺少报表所需字段", "tables.diet_params")
	var target_bp: int = int(diet["meat_target_bp"])
	var mmax: int = int(diet["meat_points_max"])
	var stale_days: int = int(diet["stale_after_days"])
	if not _is_arr(diet.get("edible_crops", null)) or (diet["edible_crops"] as Array).is_empty():
		return _fail("E_REPORT_SNAPSHOT_MALFORMED", "diet_params.edible_crops 必须为非空可食作物表", "tables.diet_params")
	var edible: Array = diet["edible_crops"] as Array
	var old_led: Array = (snap["economy"] as Dictionary)["ledger"] as Array
	var old_by_id: Dictionary = {}
	for ofv in old_led:
		if typeof(ofv) == TYPE_DICTIONARY:
			var of: Dictionary = ofv as Dictionary
			old_by_id[int(of.get("fact_id", 0))] = of
	var used_withdrawals: Dictionary = {}
	var rows: Array = []
	var led: Array = ex6["ledger"] as Array
	for fv in led:
		if typeof(fv) != TYPE_DICTIONARY: continue
		var f: Dictionary = fv as Dictionary
		if str(f.get("kind", "")) != "diet_month": continue
		if not _fact_in_scope(f, rids, int(scope["from_ord"]), int(scope["to_ord"])): continue
		for k in ["demand_he", "grain_general_he", "grain_relief_he", "grain_he", "old_grain_he", "meat_stock_before_he", "meat_eaten_he", "meat_stock_after_he", "satiety_before", "satiety_after", "diet_health_before", "diet_health_after", "grain_crop_kinds", "withdrawal_fact_ids"]:
			if not f.has(k):
				return _fail("E_REPORT_RECONCILE_MISMATCH", "diet_month 缺少字段 %s" % k, "w3_extra.v6.ledger[%d].%s" % [int(f.get("fact_id", 0)), k])
		var D: int = int(f["demand_he"])
		var gg: int = int(f["grain_general_he"]); var gr: int = int(f["grain_relief_he"]); var G: int = int(f["grain_he"])
		var old: int = int(f["old_grain_he"]); var before: int = int(f["meat_stock_before_he"])
		var M_fact: int = int(f["meat_eaten_he"]); var after: int = int(f["meat_stock_after_he"])
		var sb: int = int(f["satiety_before"]); var sa: int = int(f["satiety_after"])
		var hb: int = int(f["diet_health_before"]); var ha: int = int(f["diet_health_after"])
		if D < 0 or gg < 0 or gr < 0 or G < 0 or old < 0 or before < 0 or M_fact < 0 or after < 0 or G != gg + gr or old > G or G > D or after != before - M_fact or sb < 0 or sb > 100 or sa < 0 or sa > 100 or hb < 0 or hb > 100 or ha < 0 or ha > 100:
			return _fail("E_REPORT_RECONCILE_MISMATCH", "diet_month 基础字段不闭合", "w3_extra.v6.ledger[%d]" % int(f.get("fact_id", 0)))
		if typeof(f["grain_crop_kinds"]) != TYPE_ARRAY or typeof(f["withdrawal_fact_ids"]) != TYPE_ARRAY:
			return _fail("E_REPORT_RECONCILE_MISMATCH", "diet_month 列表字段类型非法", "w3_extra.v6.ledger[%d]" % int(f.get("fact_id", 0)))
		# R4 严格按引用的真实 withdrawal 明细重算：作物唯一可食集合、账户/用途金额、陈粮与年龄
		var calc_general: int = 0
		var calc_relief: int = 0
		var calc_old: int = 0
		var kinds_map: Dictionary = {}
		var seen_local: Dictionary = {}
		var dfid: int = int(f.get("fact_id", 0))
		var dyear: int = int(f.get("year", 0))
		var dmonth: int = int(f.get("month", 0))
		for widv in (f["withdrawal_fact_ids"] as Array):
			var wid: int = int(widv)
			if seen_local.has(wid):
				return _fail("E_REPORT_RECONCILE_MISMATCH", "diet_month 重复引用同一 withdrawal fact_id=%d" % wid, "w3_extra.v6.ledger[%d].withdrawal_fact_ids" % dfid)
			seen_local[wid] = true
			if used_withdrawals.has(wid):
				return _fail("E_REPORT_RECONCILE_MISMATCH", "同一 withdrawal fact_id=%d 被多个 diet_month 重复引用（%d 与 %d）" % [wid, int(used_withdrawals[wid]), dfid], "w3_extra.v6.ledger[%d].withdrawal_fact_ids" % dfid)
			used_withdrawals[wid] = dfid
			if not old_by_id.has(wid):
				return _fail("E_REPORT_RECONCILE_MISMATCH", "diet_month withdrawal_fact_ids 引用不存在 fact_id=%d" % wid, "w3_extra.v6.ledger[%d].withdrawal_fact_ids" % dfid)
			var wf: Dictionary = old_by_id[wid] as Dictionary
			if str(wf.get("kind", "")) != "withdrawal" or str(wf.get("region_id", "")) != str(f.get("region_id", "")):
				return _fail("E_REPORT_RECONCILE_MISMATCH", "diet_month 支取引用不是同地区 withdrawal fact_id=%d" % wid, "w3_extra.v6.ledger[%d].withdrawal_fact_ids" % dfid)
			if _ym_of_fact(wf) != _ord(dyear, dmonth):
				return _fail("E_REPORT_RECONCILE_MISMATCH", "diet_month 引用的 withdrawal fact_id=%d 非同一月份" % wid, "w3_extra.v6.ledger[%d].withdrawal_fact_ids" % dfid)
			var wacct: String = str(wf.get("account", ""))
			var wreason: String = str(wf.get("reason", ""))
			if not ((wacct == "general" and wreason == "food") or (wacct == "relief" and wreason == "relief_food")):
				return _fail("E_REPORT_RECONCILE_MISMATCH", "diet_month 引用的 withdrawal 账户/用途必须为 general/food 或 relief/relief_food", "w3_extra.v6.ledger[%d].withdrawal_fact_ids" % dfid)
			var wentries: Array = wf.get("withdrawals", []) as Array
			for j in range(wentries.size()):
				var wd: Dictionary = wentries[j] as Dictionary
				var cid: String = str(wd.get("crop_id", ""))
				if not edible.has(cid):
					return _fail("E_REPORT_RECONCILE_MISMATCH", "diet_month 支取明细作物 %s 不是可食五谷（禁 hemp/虚构）" % cid, "economy.ledger[%d].withdrawals[%d].crop_id" % [wid, j])
				if not wd.has("age_days") or not _is_int(wd["age_days"]) or int(wd["age_days"]) < 0:
					return _fail("E_REPORT_RECONCILE_MISMATCH", "diet_month 支取明细缺少可复算 age_days（不允许用事实自报陈粮）", "economy.ledger[%d].withdrawals[%d].age_days" % [wid, j])
				var qty: int = int(wd.get("quantity_he", 0))
				if qty < 0:
					return _fail("E_REPORT_RECONCILE_MISMATCH", "diet_month 支取明细 quantity_he 不得为负", "economy.ledger[%d].withdrawals[%d].quantity_he" % [wid, j])
				kinds_map[cid] = true
				if wacct == "general": calc_general += qty
				else: calc_relief += qty
				if int(wd["age_days"]) > stale_days: calc_old += qty
		var calc_kinds: Array = kinds_map.keys()
		calc_kinds.sort()
		var fact_kinds: Array = f["grain_crop_kinds"] as Array
		if fact_kinds != calc_kinds:
			return _fail("E_REPORT_RECONCILE_MISMATCH", "diet_month grain_crop_kinds=%s 与 withdrawal 明细唯一可食作物集合 %s 不一致" % [str(fact_kinds), str(calc_kinds)], "w3_extra.v6.ledger[%d].grain_crop_kinds" % dfid)
		if calc_general != gg or calc_relief != gr or calc_general + calc_relief != G:
			return _fail("E_REPORT_RECONCILE_MISMATCH", "diet_month grain_general_he/grain_relief_he/grain_he 与 withdrawal 明细账户金额不一致", "w3_extra.v6.ledger[%d].grain_general_he" % dfid)
		if calc_old != old:
			return _fail("E_REPORT_RECONCILE_MISMATCH", "diet_month old_grain_he=%d 与明细 age_days>stale_after_days(%d) 重算的 %d 不一致" % [old, stale_days, calc_old], "w3_extra.v6.ledger[%d].old_grain_he" % dfid)
		var kinds: Array = f["grain_crop_kinds"] as Array
		var P: int = 0
		var G_need: int = 0
		var gap: int = 0
		var X: int = 0
		var M: int = 0
		var T: int = 0
		var deficit: int = 0
		var loss: int = 0
		var fresh: int = 0
		var share_bp: int = 0
		var div: int = 0
		var meat_pts: int = 0
		var ha_calc: int = hb
		var sa_calc: int = sb
		if D > 0:
			P = mini(before, (D * target_bp + 9999) / 10000)
			G_need = D - P
			gap = D - P - G
			X = mini(before - P, maxi(0, gap))
			M = P + X
			T = G + M
			deficit = D - T
			if T == D:
				sa_calc = mini(100, sb + int(diet["satiety_recovery_points"]))
			else:
				loss = (deficit * int(diet["satiety_loss_full_gap_points"]) + D - 1) / D
				sa_calc = maxi(0, sb - loss)
			div = mini(int(diet["diversity_points_per_crop"]) * int(diet["max_edible_crop_kinds"]), int(diet["diversity_points_per_crop"]) * kinds.size())
			fresh = 0
			if G > 0:
				fresh = int(diet["freshness_points_max"]) - (old * int(diet["freshness_points_max"]) + G - 1) / G
			share_bp = (M * 10000) / D
			meat_pts = mini(mmax, (share_bp * mmax) / target_bp)
			ha_calc = div + fresh + meat_pts
		else:
			M = 0; T = 0; sa_calc = sb; ha_calc = hb
		if D == 0 and M_fact != 0:
			return _fail("E_REPORT_RECONCILE_MISMATCH", "D=0 时 meat_eaten_he 必须为 0", "w3_extra.v6.ledger[%d].meat_eaten_he" % int(f.get("fact_id", 0)))
		if M != M_fact or ha_calc != ha or sa_calc != sa:
			return _fail("E_REPORT_RECONCILE_MISMATCH", "diet_month 重算的肉食/饱食/膳食健康与事实不一致", "w3_extra.v6.ledger[%d]" % int(f.get("fact_id", 0)))
		var row: Dictionary = {
			"fact_id": int(f.get("fact_id", 0)), "region_id": str(f.get("region_id", "")), "year": int(f.get("year", 0)), "month": int(f.get("month", 0)), "day": int(f.get("day", 0)),
			"demand_he": D, "withdrawal_fact_ids": (f["withdrawal_fact_ids"] as Array).duplicate(true),
			"grain_general_he": gg, "grain_relief_he": gr, "grain_he": G, "old_grain_he": old,
			"grain_crop_kinds": kinds.duplicate(true), "meat_stock_before_he": before, "meat_eaten_he": M_fact,
			"meat_stock_after_he": after, "satiety_before": sb, "satiety_after": sa, "diet_health_before": hb, "diet_health_after": ha,
			"planned_meat_he": P, "g_need_he": G_need, "gap_after_planned_meat_he": gap, "extra_meat_he": X,
			"actual_meat_he": M, "actual_food_total_he": T, "deficit_he": deficit, "satiety_loss_points": loss,
			"freshness_ratio_bp": ((G - old) * 10000 / G if G > 0 else 0),
			"meat_share_bp": share_bp, "diet_health_diversity_points": div, "diet_health_freshness_points": fresh, "diet_health_meat_points": meat_pts,
			"satiety_delta": sa - sb, "diet_health_delta": ha - hb, "low_score_note": "低 satiety/diet_health 仅投影事实，不推导死亡、逃荒、疾病或劳力下降",
		}
		rows.append(row)
	rows.sort_custom(func(x, y):
		if str(x["region_id"]) != str(y["region_id"]): return str(x["region_id"]) < str(y["region_id"])
		if int(x["year"]) != int(y["year"]): return int(x["year"]) < int(y["year"])
		if int(x["month"]) != int(y["month"]): return int(x["month"]) < int(y["month"])
		return int(x["fact_id"]) < int(y["fact_id"]))
	# 同一城相邻月指标的 before 应衔接上一月 after
	var prev_by_rid: Dictionary = {}
	for r in rows:
		var rid: String = str(r["region_id"])
		if prev_by_rid.has(rid):
			var pr: Dictionary = prev_by_rid[rid]
			if int(r["satiety_before"]) != int(pr["satiety_after"]) or int(r["diet_health_before"]) != int(pr["diet_health_after"]):
				return _fail("E_REPORT_RECONCILE_MISMATCH", "diet_month 相邻期指标 before/after 不衔接", "w3_extra.v6.ledger[%d].satiety_before" % int(r["fact_id"]))
		prev_by_rid[rid] = r
	# 测试复审 P1-1：R4 反向断言——scope 内每条旧账口粮 withdrawal 必须被恰好一份 diet_month 引用一次
	# （used_withdrawals 已保证至多一次且引用合法），不允许追加未被引用的 withdrawal 混入账本配平。
	# v7 另有合法的 W3-07 水账岁修/新建 general/engineering 支取（非口粮），必须被 waterworks_v1.ledger
	# 的 grain_withdraw_fact_id 恰好引用；v6 不产生 engineering，仍按非规范来源直接拒绝。
	var v7_eng_refs: Dictionary = {}
	if ver >= 7:
		var ww_ex: Dictionary = ((snap.get("w3_extra", {}) as Dictionary).get("waterworks_v1", {}) as Dictionary)
		for wwfv in (ww_ex.get("ledger", []) as Array):
			if typeof(wwfv) == TYPE_DICTIONARY:
				var eng_fid: int = int((wwfv as Dictionary).get("grain_withdraw_fact_id", 0))
				if eng_fid > 0: v7_eng_refs[eng_fid] = true
	for ofv2 in old_led:
		if typeof(ofv2) != TYPE_DICTIONARY: continue
		var of2: Dictionary = ofv2 as Dictionary
		if str(of2.get("kind", "")) != "withdrawal": continue
		if not _fact_in_scope(of2, rids, int(scope["from_ord"]), int(scope["to_ord"])): continue
		var wfid2: int = int(of2.get("fact_id", 0))
		var wacct2: String = str(of2.get("account", ""))
		var wreason2: String = str(of2.get("reason", ""))
		if ver >= 7 and wacct2 == "general" and wreason2 == "engineering":
			if not v7_eng_refs.has(wfid2):
				return _fail("E_REPORT_RECONCILE_MISMATCH", "v7 旧账 general/engineering withdrawal fact_id=%d 未被任何 waterworks_v1.ledger 事实引用（禁伪造工程支取）" % wfid2, "economy.ledger[%d]" % wfid2)
			continue
		if not ((wacct2 == "general" and wreason2 == "food") or (wacct2 == "relief" and wreason2 == "relief_food")):
			return _fail("E_REPORT_RECONCILE_MISMATCH", "旧账 withdrawal fact_id=%d 的账户/用途必须为 general/food 或 relief/relief_food，实得 %s/%s" % [wfid2, wacct2, wreason2], "economy.ledger[%d].reason" % wfid2)
		if not used_withdrawals.has(wfid2):
			return _fail("E_REPORT_RECONCILE_MISMATCH", "旧账 withdrawal fact_id=%d 未被任何 diet_month 恰引用一次（禁止追加未引用口粮支取）" % wfid2, "economy.ledger[%d]" % wfid2)
	return {"ok": true, "section": {"status": "ok", "rows": rows, "target_meat_bp": target_bp, "metric_note": "satiety 与 diet_health 分列，不合成平均健康度；低分不自动扣人口/劳力，不推导死亡/逃荒/疾病"}}

static func _build_r5(snap: Dictionary, ex6: Dictionary, tables: Dictionary, rids: Array, scope: Dictionary, ver: int) -> Dictionary:
	var live: Dictionary = tables["livestock_params"] as Dictionary
	for k in ["meat_he_per_head_month", "hunt_meat_he_per_dog_max", "hunt_roll_max", "meat_storage_cap_he", "winter_wool_units_per_person_month", "winter_months", "manure_units_per_100_head_month", "cattle_harvest_bonus_bp_per_head", "cattle_harvest_bonus_cap_bp", "dog_governance_points_per_dog", "dog_governance_cap_points", "cattle_hide_units_per_head_month", "arrow_feather_units_per_chicken_month", "wool_units_per_sheep_month"]:
		if not live.has(k):
			return _fail("E_REPORT_SNAPSHOT_MALFORMED", "livestock_params 缺少 %s" % k, "tables.livestock_params")
	var led: Array = ex6["ledger"] as Array
	# P1-2：冬季羊毛需求必须由当月全部人口重算，并核对逐月羊毛库存链与最终库存。
	# 先按城聚合全部（不受 scope 过滤）livestock_month，验证首月/连续性/库存链。
	var old_all: Array = (snap["economy"] as Dictionary).get("ledger", []) as Array
	var state_all: Dictionary = snap["economy"]["state"] as Dictionary
	var all_rids: Array = []
	for rk in (state_all["regions"] as Dictionary).keys(): all_rids.append(str(rk))
	all_rids.sort()
	var lms_by_rid: Dictionary = {}
	for fv in led:
		if typeof(fv) != TYPE_DICTIONARY: continue
		var lf: Dictionary = fv as Dictionary
		if str(lf.get("kind", "")) != "livestock_month": continue
		var lrid: String = str(lf.get("region_id", ""))
		if not lms_by_rid.has(lrid): lms_by_rid[lrid] = []
		(lms_by_rid[lrid] as Array).append(lf)
	var init_wool: Dictionary = {}
	if typeof(tables.get("initial_livestock", null)) == TYPE_DICTIONARY:
		for rv in ((tables["initial_livestock"] as Dictionary).get("livestock", []) as Array):
			if typeof(rv) == TYPE_DICTIONARY:
				init_wool[str((rv as Dictionary).get("region_id", ""))] = int((rv as Dictionary).get("initial_wool_units", -1))
	for wrid in all_rids:
		var flist: Array = lms_by_rid.get(wrid, []) as Array
		flist.sort_custom(func(a, b):
			var ao: int = _ord(int(a["year"]), int(a["month"]))
			var bo: int = _ord(int(b["year"]), int(b["month"]))
			if ao != bo: return ao < bo
			return int(a["fact_id"]) < int(b["fact_id"]))
		var prev_after: int = int(init_wool.get(wrid, -1))
		if prev_after < 0:
			return _fail("E_REPORT_RECONCILE_MISMATCH", "initial_livestock 缺少地区 %s 的 initial_wool_units" % wrid, "tables.initial_livestock")
		var prev_ord: int = -2147483647
		for lfv in flist:
			var lf2: Dictionary = lfv as Dictionary
			var ly: int = int(lf2["year"]); var lmo: int = int(lf2["month"])
			var lord: int = _ord(ly, lmo)
			if prev_ord != -2147483647 and lord != prev_ord + 1:
				return _fail("E_REPORT_RECONCILE_MISMATCH", "livestock_month 月份不连续或重复：%s %d-%02d" % [wrid, ly, lmo], "w3_extra.v6.ledger[%d].month" % int(lf2.get("fact_id", 0)))
			prev_ord = lord
			var popr: Dictionary = _wool_population_at_livestock(old_all, state_all, wrid, ly, lmo)
			if not bool(popr.get("ok", false)):
				return _fail("E_REPORT_RECONCILE_MISMATCH", str(popr.get("error", "人口逆推失败")), "w3_extra.v6.ledger[%d].winter_wool_need_units" % int(lf2.get("fact_id", 0)))
			var winter_m: bool = (live["winter_months"] as Array).has(lmo)
			var need_calc: int = int(popr["population"]) * int(live["winter_wool_units_per_person_month"]) if winter_m else 0
			if int(lf2.get("winter_wool_need_units", -1)) != need_calc:
				return _fail("E_REPORT_RECONCILE_MISMATCH", "livestock_month winter_wool_need_units 必须等于当月全部人口×系数（冬月=%d，当月人口=%d）" % [need_calc, int(popr["population"])], "w3_extra.v6.ledger[%d].winter_wool_need_units" % int(lf2.get("fact_id", 0)))
			if not winter_m and (int(lf2.get("winter_wool_need_units", -1)) != 0 or int(lf2.get("winter_wool_consumed_units", -1)) != 0 or int(lf2.get("winter_wool_shortfall_units", -1)) != 0):
				return _fail("E_REPORT_RECONCILE_MISMATCH", "非冬季 winter_wool_need/consumed/shortfall 必须全为 0", "w3_extra.v6.ledger[%d].winter_wool_need_units" % int(lf2.get("fact_id", 0)))
			var wb_fact: int = int(lf2.get("wool_stock_before_winter_units", -1))
			var wadded_fact: int = int(lf2.get("wool_added_units", -1))
			if wb_fact != prev_after + wadded_fact:
				return _fail("E_REPORT_RECONCILE_MISMATCH", "livestock_month wool_stock_before_winter_units 与上月 wool_stock_after_units+wool_added_units 不闭合", "w3_extra.v6.ledger[%d].wool_stock_before_winter_units" % int(lf2.get("fact_id", 0)))
			var consumed_calc: int = mini(wb_fact, need_calc)
			var after_calc: int = wb_fact - consumed_calc
			if int(lf2.get("winter_wool_consumed_units", -1)) != consumed_calc:
				return _fail("E_REPORT_RECONCILE_MISMATCH", "livestock_month winter_wool_consumed_units 必须等于 min(月初含新增, 当月经重算需求)", "w3_extra.v6.ledger[%d].winter_wool_consumed_units" % int(lf2.get("fact_id", 0)))
			if int(lf2.get("winter_wool_shortfall_units", -1)) != need_calc - consumed_calc:
				return _fail("E_REPORT_RECONCILE_MISMATCH", "livestock_month winter_wool_shortfall_units 与重算需求不闭合", "w3_extra.v6.ledger[%d].winter_wool_shortfall_units" % int(lf2.get("fact_id", 0)))
			if int(lf2.get("wool_stock_after_units", -1)) != after_calc:
				return _fail("E_REPORT_RECONCILE_MISMATCH", "livestock_month wool_stock_after_units 与月初+新增-民用扣减不闭合", "w3_extra.v6.ledger[%d].wool_stock_after_units" % int(lf2.get("fact_id", 0)))
			prev_after = after_calc
		var wrs: Dictionary = ((ex6["state"]["regions"] as Dictionary).get(wrid, {}) as Dictionary).get("strategic_resources", {}) as Dictionary
		if typeof(wrs.get("wool_units", null)) != TYPE_INT or int(wrs["wool_units"]) != prev_after:
			return _fail("E_REPORT_RECONCILE_MISMATCH", "v6 state %s 最终 wool_units 与逐月库存链末值不一致" % wrid, "w3_extra.v6.state.regions.%s.strategic_resources.wool_units" % wrid)
	var rows: Array = []
	var bonuses: Array = []
	var adjusts: Array = []
	for fv in led:
		if typeof(fv) != TYPE_DICTIONARY: continue
		var f: Dictionary = fv as Dictionary
		var kind: String = str(f.get("kind", ""))
		if kind == "cattle_bonus_harvest" and _fact_in_scope(f, rids, int(scope["from_ord"]), int(scope["to_ord"])):
			bonuses.append(f.duplicate(true))
		elif kind == "livestock_adjust" and _fact_in_scope(f, rids, int(scope["from_ord"]), int(scope["to_ord"])):
			var adjdate: Dictionary = f.get("date", {}) as Dictionary
			adjusts.append({"fact_id": int(f.get("fact_id", 0)), "region_id": str(f.get("region_id", "")), "year": int(adjdate.get("year", 0)), "month": int(adjdate.get("month", 0)), "day": int(adjdate.get("day", 0)), "animal": str(f.get("animal", "")), "count_before": int(f.get("count_before", 0)), "count_after": int(f.get("count_after", 0)), "effective_stage": "阶段B公开调整，不冒充日30块内调整"})
		elif kind != "livestock_month" or not _fact_in_scope(f, rids, int(scope["from_ord"]), int(scope["to_ord"])):
			continue
		else:
			for k in ["heads_snapshot", "labor_fact_id", "labor_request_id", "labor_required_days", "labor_allocated_days", "labor_sat_bp", "labor_shortfall_flag", "hunt_roll", "hunt_raw_he", "hunt_meat_he", "pork_meat_he", "egg_meat_he", "mutton_meat_he", "meat_production_he", "meat_before_production_he", "meat_overflow_he", "meat_after_production_he", "cattle_hide_added_units", "arrow_feather_added_units", "wool_added_units", "wool_stock_before_winter_units", "winter_wool_need_units", "winter_wool_consumed_units", "winter_wool_shortfall_units", "wool_stock_after_units", "manure_base_units", "manure_added_units", "amendments_manure_before_units", "amendments_manure_after_units", "cattle_harvest_bonus_bp", "dog_governance_points"]:
				if not f.has(k):
					return _fail("E_REPORT_RECONCILE_MISMATCH", "livestock_month 缺少字段 %s" % k, "w3_extra.v6.ledger[%d].%s" % [int(f.get("fact_id", 0)), k])
			var heads: Dictionary = f["heads_snapshot"] as Dictionary
			if not _keys_exact(heads, ANIMALS):
				return _fail("E_REPORT_RECONCILE_MISMATCH", "livestock_month.heads_snapshot 必须恰含六畜", "w3_extra.v6.ledger[%d].heads_snapshot" % int(f.get("fact_id", 0)))
			for a in ANIMALS:
				if typeof(heads[a]) != TYPE_INT or int(heads[a]) < 0:
					return _fail("E_REPORT_RECONCILE_MISMATCH", "livestock_month 头数必须为非负整数", "w3_extra.v6.ledger[%d].heads_snapshot.%s" % [int(f.get("fact_id", 0)), a])
			var req: int = int(f["labor_required_days"]); var alc: int = int(f["labor_allocated_days"]); var sat: int = int(f["labor_sat_bp"])
			if req > 0 and (alc < 0 or alc > req or sat != mini(10000, (alc * 10000) / req)):
				return _fail("E_REPORT_RECONCILE_MISMATCH", "livestock_month 缺工折算 labor_sat_bp 不闭合", "w3_extra.v6.ledger[%d].labor_sat_bp" % int(f.get("fact_id", 0)))
			if bool(f["labor_shortfall_flag"]) != (alc < req):
				return _fail("E_REPORT_RECONCILE_MISMATCH", "livestock_month labor_shortfall_flag 与配工不符", "w3_extra.v6.ledger[%d].labor_shortfall_flag" % int(f.get("fact_id", 0)))
			var coef: Dictionary = live["meat_he_per_head_month"] as Dictionary
			var pork: int = (int(heads["pig"]) * int(coef["pig"]) * sat) / 10000
			var egg: int = (int(heads["chicken"]) * int(coef["chicken"]) * sat) / 10000
			var mutton: int = (int(heads["sheep"]) * int(coef["sheep"]) * sat) / 10000
			var hd: int = int(heads["dog"])
			var roll: int = int(f["hunt_roll"])
			if roll < 0 or roll > int(live["hunt_roll_max"]):
				return _fail("E_REPORT_RECONCILE_MISMATCH", "livestock_month hunt_roll 越界", "w3_extra.v6.ledger[%d].hunt_roll" % int(f.get("fact_id", 0)))
			var hunt_raw: int = (hd * int(live["hunt_meat_he_per_dog_max"]) * roll) / int(live["hunt_roll_max"])
			var hunt: int = (hunt_raw * sat) / 10000
			var prod: int = pork + egg + mutton + hunt
			var mb: int = int(f["meat_before_production_he"]); var ma: int = int(f["meat_after_production_he"]); var mo: int = int(f["meat_overflow_he"])
			if mb < 0 or ma < 0 or mo < 0 or pork != int(f["pork_meat_he"]) or egg != int(f["egg_meat_he"]) or mutton != int(f["mutton_meat_he"]) or hunt_raw != int(f["hunt_raw_he"]) or hunt != int(f["hunt_meat_he"]) or prod != int(f["meat_production_he"]) or ma != mini(int(live["meat_storage_cap_he"]), mb + prod) or mo != mb + prod - ma:
				return _fail("E_REPORT_RECONCILE_MISMATCH", "livestock_month 肉产/肉池溢出/肉肉上限不闭合", "w3_extra.v6.ledger[%d].meat_after_production_he" % int(f.get("fact_id", 0)))
			var hide_add: int = (int(heads["cattle"]) * int(live["cattle_hide_units_per_head_month"]) * sat) / 10000
			var feather_add: int = (int(heads["chicken"]) * int(live["arrow_feather_units_per_chicken_month"]) * sat) / 10000
			var wool_add: int = (int(heads["sheep"]) * int(live["wool_units_per_sheep_month"]) * sat) / 10000
			var wb: int = int(f["wool_stock_before_winter_units"]); var wn: int = int(f["winter_wool_need_units"]); var wc: int = int(f["winter_wool_consumed_units"]); var ws: int = int(f["winter_wool_shortfall_units"]); var wa: int = int(f["wool_stock_after_units"])
			if hide_add != int(f["cattle_hide_added_units"]) or feather_add != int(f["arrow_feather_added_units"]) or wool_add != int(f["wool_added_units"]):
				return _fail("E_REPORT_RECONCILE_MISMATCH", "livestock_month 战略资源产出不闭合", "w3_extra.v6.ledger[%d].wool_added_units" % int(f.get("fact_id", 0)))
			if bool(f.get("labor_shortfall_flag", false)) != (alc < req):
				return _fail("E_REPORT_RECONCILE_MISMATCH", "livestock_month 缺工标记不闭合", "w3_extra.v6.ledger[%d].labor_shortfall_flag" % int(f.get("fact_id", 0)))
			var winter: bool = (live["winter_months"] as Array).has(int(f.get("month", 0)))
			if (not winter and (wn != 0 or wc != 0 or ws != 0 or wa != wb)) or (winter and (wc != mini(wb, wn) or ws != wn - wc or wa != wb - wc)):
				return _fail("E_REPORT_RECONCILE_MISMATCH", "livestock_month 冬季羊毛非食用资源短缺字段不闭合", "w3_extra.v6.ledger[%d].winter_wool_shortfall_units" % int(f.get("fact_id", 0)))
			var mc: Dictionary = live["manure_units_per_100_head_month"] as Dictionary
			var msum: int = 0
			for a2 in ["pig", "cattle", "chicken", "horse", "dog", "sheep"]: msum += int(heads[a2]) * int(mc[a2])
			var mbase: int = msum / 100
			var madd: int = (mbase * sat) / 10000
			if mbase != int(f["manure_base_units"]) or madd != int(f["manure_added_units"]) or int(f["amendments_manure_after_units"]) != int(f["amendments_manure_before_units"]) + madd:
				return _fail("E_REPORT_RECONCILE_MISMATCH", "livestock_month 粪肥/改良不闭合", "w3_extra.v6.ledger[%d].manure_added_units" % int(f.get("fact_id", 0)))
			var cbp: int = mini(int(live["cattle_harvest_bonus_cap_bp"]), (int(heads["cattle"]) * int(live["cattle_harvest_bonus_bp_per_head"]) * sat) / 10000)
			var dpts: int = mini(int(live["dog_governance_cap_points"]), (hd * int(live["dog_governance_points_per_dog"]) * sat) / 10000)
			if cbp != int(f["cattle_harvest_bonus_bp"]) or dpts != int(f["dog_governance_points"]):
				return _fail("E_REPORT_RECONCILE_MISMATCH", "livestock_month 牛粮 bp 或狗治理点不闭合", "w3_extra.v6.ledger[%d].cattle_harvest_bonus_bp" % int(f.get("fact_id", 0)))
			rows.append({
				"fact_id": int(f.get("fact_id", 0)), "region_id": str(f.get("region_id", "")), "year": int(f.get("year", 0)), "month": int(f.get("month", 0)), "day": int(f.get("day", 0)),
				"heads": heads.duplicate(true), "heads_columns": ANIMALS.duplicate(), "pure_heads_note": "六畜纯头数，无草料/年龄性别/死亡/疫病/繁殖/屠宰字段",
				"labor_fact_id": int(f["labor_fact_id"]), "labor_request_id": int(f["labor_request_id"]), "labor_required_days": req, "labor_allocated_days": alc, "labor_sat_bp": sat, "labor_shortfall_flag": bool(f["labor_shortfall_flag"]),
				"hunt_roll": roll, "hunt_raw_he": hunt_raw, "hunt_meat_he": hunt, "pork_meat_he": pork, "egg_meat_he": egg, "mutton_meat_he": mutton, "meat_production_he": prod,
				"meat_before_production_he": mb, "meat_overflow_he": mo, "meat_after_production_he": ma,
				"cattle_hide_added_units": hide_add, "arrow_feather_added_units": feather_add, "wool_added_units": wool_add,
				"wool_stock_before_winter_units": wb, "winter_wool_need_units": wn, "winter_wool_consumed_units": wc, "winter_wool_shortfall_units": ws, "wool_stock_after_units": wa,
				"non_food_wool_shortage_note": "冬季羊毛 shortage 属非食用资源短缺，不混作饥饿",
				"manure_base_units": mbase, "manure_added_units": madd, "amendments_manure_before_units": int(f["amendments_manure_before_units"]), "amendments_manure_after_units": int(f["amendments_manure_after_units"]),
				"cattle_harvest_bonus_bp": cbp, "dog_governance_points": dpts,
			})
	rows.sort_custom(func(x, y):
		if str(x["region_id"]) != str(y["region_id"]): return str(x["region_id"]) < str(y["region_id"])
		if int(x["year"]) != int(y["year"]): return int(x["year"]) < int(y["year"])
		if int(x["month"]) != int(y["month"]): return int(x["month"]) < int(y["month"])
		return int(x["fact_id"]) < int(y["fact_id"]))
	bonuses.sort_custom(func(x, y): return int(x["fact_id"]) < int(y["fact_id"]))
	adjusts.sort_custom(func(x, y): return int(x["fact_id"]) < int(y["fact_id"]))
	return {"ok": true, "section": {"status": "ok", "rows": rows, "livestock_adjust_events": adjusts, "cattle_bonus_harvest": bonuses, "expected_columns": ANIMALS.duplicate(), "forbidden_legacy_fields_note": "不输出已作废的草料/死亡/疫病/分年龄性别六畜字段"}}

## 按月末状态倒推某城某月 livestock 月结时点的全部人口（regular+hidden+refugee）。
## 月末人口事实中 birth/death/age_move 在 v6 月结之后（岁末），transfer/hidden/return 在月结前；
## 因此倒推只撤销“晚于目标月”的全部人口事实，以及目标月内岁末 birth/death/age_move。
static func _wool_population_at_livestock(old_led: Array, state: Dictionary, rid: String, target_y: int, target_m: int) -> Dictionary:
	var reg: Dictionary = (state["regions"] as Dictionary).get(rid, {}) as Dictionary
	if reg.is_empty() or typeof(reg.get("cohorts", null)) != TYPE_ARRAY:
		return {"ok": false, "error": "state.regions.%s.cohorts 缺失" % rid}
	var cohorts: Dictionary = {}
	var age_len: int = 61
	for cv in (reg["cohorts"] as Array):
		if typeof(cv) != TYPE_DICTIONARY: return {"ok": false, "error": "cohorts 结构非法"}
		var c: Dictionary = cv as Dictionary
		var key: String = str(c.get("class_id", "")) + "|" + str(c.get("status", ""))
		if not _is_arr(c.get("male_age_counts", null)) or not _is_arr(c.get("female_age_counts", null)): return {"ok": false, "error": "cohorts 年龄数组缺失"}
		age_len = (c["male_age_counts"] as Array).size()
		if (c["female_age_counts"] as Array).size() != age_len: return {"ok": false, "error": "cohorts 年龄数组长度不一致"}
		cohorts[key] = {"class_id": str(c["class_id"]), "status": str(c["status"]), "male_age_counts": (c["male_age_counts"] as Array).duplicate(), "female_age_counts": (c["female_age_counts"] as Array).duplicate()}
	var target_ord: int = _ord(target_y, target_m)
	for li in range(old_led.size() - 1, -1, -1):
		if typeof(old_led[li]) != TYPE_DICTIONARY: continue
		var f: Dictionary = old_led[li] as Dictionary
		var fk: String = str(f.get("kind", ""))
		if not ["transfer", "hidden", "return", "birth", "death", "age_move"].has(fk): continue
		var fy: int = 0; var fm: int = 0
		if typeof(f.get("date", null)) == TYPE_DICTIONARY:
			fy = int((f["date"] as Dictionary).get("year", 0)); fm = int((f["date"] as Dictionary).get("month", 0))
		else:
			fy = int(f.get("year", 0)); fm = int(f.get("month", 0))
		var ford: int = _ord(fy, fm)
		var after_point: bool = ford > target_ord or (ford == target_ord and ["birth", "death", "age_move"].has(fk))
		if not after_point: continue
		if not _is_int(f.get("age_bucket", null)) or not _is_int(f.get("qty", null)): continue
		var cls: String = str(f.get("class_id", "")); var sex: String = str(f.get("sex", ""))
		var age: int = int(f["age_bucket"]); var qty: int = int(f["qty"])
		if not ["male", "female"].has(sex) or age < 0 or age >= age_len: return {"ok": false, "error": "人口事实 %s fact_id=%s 年龄/性别字段非法" % [fk, str(f.get("fact_id", "?"))]}
		var okrev: bool = true
		match fk:
			"transfer":
				if str(f.get("region_id", "")) == rid:
					okrev = _wool_pop_adjust(cohorts, cls, str(f.get("status", "")), sex, age, qty, age_len)
				elif str(f.get("to_region_id", "")) == rid:
					okrev = _wool_pop_adjust(cohorts, cls, str(f.get("status", "")), sex, age, -qty, age_len)
			"hidden", "return":
				if str(f.get("region_id", "")) != rid: continue
				okrev = _wool_pop_adjust(cohorts, cls, str(f.get("to_status", "")), sex, age, -qty, age_len)
				if okrev: okrev = _wool_pop_adjust(cohorts, cls, str(f.get("from_status", "")), sex, age, qty, age_len)
			"birth":
				if str(f.get("region_id", "")) != rid: continue
				okrev = _wool_pop_adjust(cohorts, cls, str(f.get("status", "")), sex, age, -qty, age_len)
			"death":
				if str(f.get("region_id", "")) != rid: continue
				okrev = _wool_pop_adjust(cohorts, cls, str(f.get("status", "")), sex, age, qty, age_len)
			"age_move":
				if str(f.get("region_id", "")) != rid: continue
				if not _is_int(f.get("to_bucket", null)): return {"ok": false, "error": "age_move 缺 to_bucket"}
				var tb: int = int(f["to_bucket"])
				if tb < 0 or tb >= age_len: return {"ok": false, "error": "age_move to_bucket 越界"}
				okrev = _wool_pop_adjust(cohorts, cls, str(f.get("status", "")), sex, tb, -qty, age_len)
				if okrev: okrev = _wool_pop_adjust(cohorts, cls, str(f.get("status", "")), sex, age, qty, age_len)
		if not okrev:
			return {"ok": false, "error": "人口事实 %s fact_id=%s 无法从月末人口倒推（出现负数/越界）" % [fk, str(f.get("fact_id", "?"))]}
	var total: int = 0
	for cv2 in cohorts.values():
		var cd: Dictionary = cv2 as Dictionary
		for sexv in ["male", "female"]:
			for av in (cd[sexv + "_age_counts"] as Array):
				if not _is_int(av) or int(av) < 0: return {"ok": false, "error": "倒推人口 %s 出现负数/非整数" % rid}
				total += int(av)
	return {"ok": true, "population": total}

static func _wool_pop_adjust(cohorts: Dictionary, cls: String, status: String, sex: String, age: int, delta: int, age_len: int) -> bool:
	if not ["regular", "hidden", "refugee"].has(status): return false
	var key: String = cls + "|" + status
	if not cohorts.has(key):
		var ma: Array = []; var fa: Array = []
		for i in range(age_len): ma.append(0); fa.append(0)
		cohorts[key] = {"class_id": cls, "status": status, "male_age_counts": ma, "female_age_counts": fa}
	var c: Dictionary = cohorts[key] as Dictionary
	var arr: Array = c[sex + "_age_counts"] as Array
	var nv: int = int(arr[age]) + delta
	if nv < 0 or nv > 2147483647: return false
	arr[age] = nv
	return true

static func _build_r6(snap: Dictionary, econ: Dictionary, ex6: Dictionary, rids: Array, scope: Dictionary, ver: int) -> Dictionary:
	var tables_guard: bool = true
	var old_led: Array = econ["ledger"] as Array
	# 规范 genesis 锚点：旧账本开头连续的开局 store 事实（reason=initial，或 v6 opening topup 的
	# reason=external_store 且 source_fact_id=0）的最大 fact_id；无开局入库时为 0。
	# opening_food 在 genesis 一期所有城 topup 入库完成之后统一锚定该 frontier。
	var canonical_opening_anchor: int = 0
	for ai in range(old_led.size()):
		if typeof(old_led[ai]) != TYPE_DICTIONARY: break
		var aof: Dictionary = old_led[ai] as Dictionary
		if str(aof.get("kind", "")) != "store": break
		var areason: String = str(aof.get("reason", ""))
		var asrc_ok: bool = _is_int(aof.get("source_fact_id", null)) and int(aof.get("source_fact_id", -1)) == 0
		if not asrc_ok or not (areason == "initial" or areason == "external_store"): break
		if not _is_int(aof.get("fact_id", null)) or int(aof["fact_id"]) != ai + 1: break
		canonical_opening_anchor = ai + 1
	var by_id: Dictionary = {}
	for fv in old_led:
		if typeof(fv) == TYPE_DICTIONARY and fv.has("fact_id"):
			by_id[int(fv["fact_id"])] = fv
	var openings: Array = []
	var bonuses: Array = []
	var used_stores: Dictionary = {}
	var led: Array = ex6["ledger"] as Array
	for fv in led:
		if typeof(fv) != TYPE_DICTIONARY: continue
		var f: Dictionary = fv as Dictionary
		var gkind: String = str(f.get("kind", ""))
		# opening/cattle 的锚点校验对所有 v6 事实执行（不受 scope 过滤影响），防止跨范围篡改。
		if gkind == "opening_food":
			if int(f.get("after_old_fact_id", -1)) != canonical_opening_anchor:
				return _fail("E_REPORT_RECONCILE_MISMATCH", "opening_food after_old_fact_id 必须等于 genesis 规范 frontier=%d" % canonical_opening_anchor, "w3_extra.v6.ledger[%d].after_old_fact_id" % int(f.get("fact_id", 0)))
		elif gkind == "cattle_bonus_harvest":
			var gsid: int = int(f.get("store_fact_id", 0))
			var ghid: int = int(f.get("harvest_fact_id", 0))
			var gwant_anchor: int = gsid if gsid > 0 else ghid
			if int(f.get("after_old_fact_id", -1)) != gwant_anchor:
				return _fail("E_REPORT_RECONCILE_MISMATCH", "cattle_bonus_harvest after_old_fact_id 必须等于配对 store（无入库则为 harvest）的规范 frontier", "w3_extra.v6.ledger[%d].after_old_fact_id" % int(f.get("fact_id", 0)))
		if not _fact_in_scope(f, rids, int(scope["from_ord"]), int(scope["to_ord"])): continue
		var kind: String = gkind
		if kind == "opening_food":
			for k in ["D", "before_food_he", "room_he", "target_he", "raw_need_he", "topup_he", "shortfall_he", "crop_id", "account", "reason", "store_fact_id"]:
				if not f.has(k):
					return _fail("E_REPORT_RECONCILE_MISMATCH", "opening_food 缺少字段 %s" % k, "w3_extra.v6.ledger[%d].%s" % [int(f.get("fact_id", 0)), k])
			var D: int = int(f["D"]); var before: int = int(f["before_food_he"]); var room: int = int(f["room_he"]); var target: int = int(f["target_he"]); var raw: int = int(f["raw_need_he"]); var topup: int = int(f["topup_he"]); var short: int = int(f["shortfall_he"])
			if D < 0 or before < 0 or room < 0 or target < 0 or raw < 0 or topup < 0 or short < 0 or target != 5 * D or raw != maxi(0, target - before) or topup != mini(raw, room) or short != maxi(0, target - before - topup):
				return _fail("E_REPORT_RECONCILE_MISMATCH", "opening_food 期初补粮算术不闭合", "w3_extra.v6.ledger[%d]" % int(f.get("fact_id", 0)))
			var sid: int = int(f["store_fact_id"])
			if topup > 0:
				if sid <= 0 or not by_id.has(sid):
					return _fail("E_REPORT_RECONCILE_MISMATCH", "opening_food topup>0 必须配对旧 external_store", "w3_extra.v6.ledger[%d].store_fact_id" % int(f.get("fact_id", 0)))
				var sf: Dictionary = by_id[sid] as Dictionary
				if str(sf.get("kind", "")) != "store" or str(sf.get("region_id", "")) != str(f.get("region_id", "")) or str(sf.get("account", "")) != str(f["account"]) or str(sf.get("crop_id", "")) != str(f["crop_id"]) or str(sf.get("reason", "")) != "external_store" or int(sf.get("qty_he", 0)) != topup:
					return _fail("E_REPORT_RECONCILE_MISMATCH", "opening_food 的 store_fact_id 与旧 external_store 不配对", "w3_extra.v6.ledger[%d].store_fact_id" % int(f.get("fact_id", 0)))
			elif sid != 0:
				return _fail("E_REPORT_RECONCILE_MISMATCH", "opening_food topup=0 时 store_fact_id 必须为 0", "w3_extra.v6.ledger[%d].store_fact_id" % int(f.get("fact_id", 0)))
			if topup > 0:
				var sf0: Dictionary = by_id[sid] as Dictionary
				if int(sf0.get("source_fact_id", -1)) != 0:
					return _fail("E_REPORT_RECONCILE_MISMATCH", "opening_food 配对旧 store 的 source_fact_id 必须为 0", "economy.ledger[%d].source_fact_id" % sid)
				if used_stores.has(sid):
					return _fail("E_REPORT_RECONCILE_MISMATCH", "同一旧 external_store 被多个事实重复配对", "w3_extra.v6.ledger[%d].store_fact_id" % int(f.get("fact_id", 0)))
				used_stores[sid] = true
			openings.append({"fact_id": int(f.get("fact_id", 0)), "region_id": str(f.get("region_id", "")), "D": D, "before_food_he": before, "room_he": room, "target_he": target, "raw_need_he": raw, "topup_he": topup, "shortfall_he": short, "crop_id": str(f["crop_id"]), "account": str(f["account"]), "reason": str(f["reason"]), "store_fact_id": sid, "pair_status": ("paired" if sid > 0 else "zero_value_retained"), "label": "期初补粮（genesis opening_food）"})
		elif kind == "cattle_bonus_harvest":
			for k in ["harvest_fact_id", "store_fact_id", "crop_id", "bp", "v3_net_harvest_he", "room_before_he", "bonus_he", "stored_he", "overflow_he"]:
				if not f.has(k):
					return _fail("E_REPORT_RECONCILE_MISMATCH", "cattle_bonus_harvest 缺少字段 %s" % k, "w3_extra.v6.ledger[%d].%s" % [int(f.get("fact_id", 0)), k])
			var hid: int = int(f["harvest_fact_id"]); var sid2: int = int(f["store_fact_id"])
			if not by_id.has(hid):
				return _fail("E_REPORT_RECONCILE_MISMATCH", "cattle_bonus_harvest.harvest_fact_id 引用不存在", "w3_extra.v6.ledger[%d].harvest_fact_id" % int(f.get("fact_id", 0)))
			var hf: Dictionary = by_id[hid] as Dictionary
			if str(hf.get("kind", "")) != "harvest_yield" or str(hf.get("output_kind", "")) != "grain" or str(hf.get("region_id", "")) != str(f.get("region_id", "")) or str(hf.get("crop_id", "")) != str(f["crop_id"]) or str(hf.get("inventory_posting_status", "")) != "POSTED_W3_04_GRANARY":
				return _fail("E_REPORT_RECONCILE_MISMATCH", "cattle_bonus_harvest 必须引用同城同作物已过账旧 harvest_yield", "w3_extra.v6.ledger[%d].harvest_fact_id" % int(f.get("fact_id", 0)))
			var net: int = int(hf.get("output_units", -1))
			if net < 0 or int(f["v3_net_harvest_he"]) != net:
				return _fail("E_REPORT_RECONCILE_MISMATCH", "cattle_bonus_harvest v3_net_harvest_he 必须等于旧 harvest output_units", "w3_extra.v6.ledger[%d].v3_net_harvest_he" % int(f.get("fact_id", 0)))
			var bp: int = int(f["bp"]); var room_b: int = int(f["room_before_he"]); var bonus: int = int(f["bonus_he"]); var stored: int = int(f["stored_he"]); var over: int = int(f["overflow_he"])
			if bp < 0 or bp > 300 or room_b < 0 or bonus != (net * bp) / 10000 or stored != mini(bonus, room_b) or over != bonus - stored:
				return _fail("E_REPORT_RECONCILE_MISMATCH", "cattle_bonus_harvest 奖励/预入库余容/入库/溢出链不闭合", "w3_extra.v6.ledger[%d]" % int(f.get("fact_id", 0)))
			if stored > 0:
				if sid2 <= 0 or not by_id.has(sid2):
					return _fail("E_REPORT_RECONCILE_MISMATCH", "cattle_bonus_harvest stored>0 必须配对旧 store", "w3_extra.v6.ledger[%d].store_fact_id" % int(f.get("fact_id", 0)))
				var sf2: Dictionary = by_id[sid2] as Dictionary
				if str(sf2.get("kind", "")) != "store" or str(sf2.get("account", "")) != "general" or str(sf2.get("region_id", "")) != str(f.get("region_id", "")) or str(sf2.get("crop_id", "")) != str(f["crop_id"]) or str(sf2.get("reason", "")) != "external_store" or int(sf2.get("qty_he", 0)) != stored or int(sf2.get("source_fact_id", -1)) != hid:
					return _fail("E_REPORT_RECONCILE_MISMATCH", "cattle_bonus_harvest 的 store_fact_id 与旧 store 不配对", "w3_extra.v6.ledger[%d].store_fact_id" % int(f.get("fact_id", 0)))
				if used_stores.has(sid2):
					return _fail("E_REPORT_RECONCILE_MISMATCH", "同一旧 external_store 被多个事实重复配对", "w3_extra.v6.ledger[%d].store_fact_id" % int(f.get("fact_id", 0)))
				used_stores[sid2] = true
			elif sid2 != 0:
				return _fail("E_REPORT_RECONCILE_MISMATCH", "cattle_bonus_harvest stored=0 时 store_fact_id 必须为 0", "w3_extra.v6.ledger[%d].store_fact_id" % int(f.get("fact_id", 0)))
			if int(f.get("after_old_fact_id", -1)) != (sid2 if sid2 > 0 else hid):
				return _fail("E_REPORT_RECONCILE_MISMATCH", "cattle_bonus_harvest after_old_fact_id 与配对 store/harvest 不一致", "w3_extra.v6.ledger[%d].after_old_fact_id" % int(f.get("fact_id", 0)))
			bonuses.append({"fact_id": int(f.get("fact_id", 0)), "region_id": str(f.get("region_id", "")), "year": int(f.get("year", 0)), "month": int(f.get("month", 0)), "day": int(f.get("day", 0)), "harvest_fact_id": hid, "store_fact_id": sid2, "crop_id": str(f["crop_id"]), "bp": bp, "v3_net_harvest_he": net, "room_before_he": room_b, "bonus_he": bonus, "stored_he": stored, "overflow_he": over, "pair_status": ("paired" if stored > 0 else "zero_value_retained"), "zero_value_retained": true, "alias_note": "v3_net_harvest_he 是 v6 别名，等于旧 harvest 顶层 output_units；不是旧 harvest 原字段"})
	openings.sort_custom(func(x, y): return int(x["fact_id"]) < int(y["fact_id"]))
	bonuses.sort_custom(func(x, y): return int(x["fact_id"]) < int(y["fact_id"]))
	# 范围内每条旧 external_store 必须恰有一条 opening_food 或 cattle_bonus_harvest 配对；
	# cattle_bonus_harvest 也必须引用范围内可见的已过账 harvest，避免孤立/重复配对。
	for fv2 in old_led:
		if typeof(fv2) != TYPE_DICTIONARY: continue
		var of2: Dictionary = fv2 as Dictionary
		if str(of2.get("kind", "")) != "store" or str(of2.get("reason", "")) != "external_store": continue
		if not _fact_in_scope(of2, rids, int(scope["from_ord"]), int(scope["to_ord"])): continue
		var stid: int = int(of2.get("fact_id", 0))
		if not used_stores.has(stid):
			return _fail("E_REPORT_RECONCILE_MISMATCH", "范围内旧 external_store 没有一一配对的 opening_food/cattle_bonus_harvest", "economy.ledger[%d]" % stid)
	for fv3 in led:
		if typeof(fv3) != TYPE_DICTIONARY: continue
		var bf3: Dictionary = fv3 as Dictionary
		if str(bf3.get("kind", "")) != "cattle_bonus_harvest": continue
		if not _fact_in_scope(bf3, rids, int(scope["from_ord"]), int(scope["to_ord"])): continue
		var bhid: int = int(bf3.get("harvest_fact_id", 0))
		var hf3: Dictionary = by_id.get(bhid, {}) as Dictionary
		if str(hf3.get("kind", "")) != "harvest_yield" or not _fact_in_scope(hf3, rids, int(scope["from_ord"]), int(scope["to_ord"])):
			return _fail("E_REPORT_RECONCILE_MISMATCH", "cattle_bonus_harvest 引用的旧 harvest 不在报告范围内", "w3_extra.v6.ledger[%d].harvest_fact_id" % int(bf3.get("fact_id", 0)))
	return {"ok": true, "section": {"status": "ok", "opening_food": openings, "cattle_bonus_harvest": bonuses, "zero_value_facts_retained": true, "naming_note": "岁末未保护补粮（relief_refill）不得与 genesis opening_food 混淆命名"}}

static func _check_v6_closures(snap: Dictionary, state: Dictionary, ex6: Dictionary, rids: Array, ver: int) -> Dictionary:
	var led: Array = ex6["ledger"] as Array
	var live_by_rm: Dictionary = {}
	var diet_by_rm: Dictionary = {}
	var last_diet: Dictionary = {}
	var last_live: Dictionary = {}
	for fv in led:
		if typeof(fv) != TYPE_DICTIONARY: continue
		var f: Dictionary = fv as Dictionary
		var rid: String = _rid_of_fact(f)
		if not rids.has(rid): continue
		var key: String = "%s|%d-%02d" % [rid, int(f.get("year", 0)), int(f.get("month", 0))]
		if str(f.get("kind", "")) == "livestock_month":
			live_by_rm[key] = f
			last_live[rid] = f
		elif str(f.get("kind", "")) == "diet_month":
			diet_by_rm[key] = f
			last_diet[rid] = f
	for key in diet_by_rm.keys():
		if not live_by_rm.has(key):
			return _fail("E_REPORT_RECONCILE_MISMATCH", "diet_month 存在但没有同月 livestock_month 肉池来源", "w3_extra.v6.ledger")
		var lf: Dictionary = live_by_rm[key] as Dictionary
		var df: Dictionary = diet_by_rm[key] as Dictionary
		if int(lf.get("meat_after_production_he", -1)) != int(df.get("meat_stock_before_he", -2)):
			return _fail("E_REPORT_RECONCILE_MISMATCH", "R5 肉产后的肉池与 R4 膳食前肉池跨表不闭合", "w3_extra.v6.ledger[%d].meat_stock_before_he" % int(df.get("fact_id", 0)))
		if int(df.get("meat_stock_after_he", -1)) != int(df.get("meat_stock_before_he", 0)) - int(df.get("meat_eaten_he", 0)):
			return _fail("E_REPORT_RECONCILE_MISMATCH", "diet_month 肉池 after 不闭合", "w3_extra.v6.ledger[%d].meat_stock_after_he" % int(df.get("fact_id", 0)))
	# 肉池按城逐月链条：首月期初=0；每月 R5 期初肉池=上月 R4 膳食后肉池；月份不得跳缺；同月必须同时存在 R4/R5
	var months_by_rid: Dictionary = {}
	for fv2 in led:
		if typeof(fv2) != TYPE_DICTIONARY: continue
		var f2: Dictionary = fv2 as Dictionary
		var k2: String = str(f2.get("kind", ""))
		if k2 != "diet_month" and k2 != "livestock_month": continue
		var rid2: String = _rid_of_fact(f2)
		if not rids.has(rid2): continue
		var o2: int = _ord(int(f2.get("year", 0)), int(f2.get("month", 0)))
		if not months_by_rid.has(rid2): months_by_rid[rid2] = {"live": {}, "diet": {}}
		var slot: Dictionary = months_by_rid[rid2] as Dictionary
		var sub: String = "live" if k2 == "livestock_month" else "diet"
		if (slot[sub] as Dictionary).has(o2):
			return _fail("E_REPORT_RECONCILE_MISMATCH", "同城同月存在重复 %s 事实" % k2, "w3_extra.v6.ledger[%d]" % int(f2.get("fact_id", 0)))
		(slot[sub] as Dictionary)[o2] = f2
	for rid3 in months_by_rid.keys():
		var sl3: Dictionary = months_by_rid[rid3] as Dictionary
		var lmap: Dictionary = sl3["live"] as Dictionary
		var dmap: Dictionary = sl3["diet"] as Dictionary
		var all_o: Dictionary = {}
		for oo in lmap.keys(): all_o[int(oo)] = true
		for oo in dmap.keys(): all_o[int(oo)] = true
		var ords: Array = all_o.keys(); ords.sort()
		var prev_o: int = -2147483647
		var prev_after: int = 0
		for oiv in ords:
			var oi: int = int(oiv)
			if not lmap.has(oi) or not dmap.has(oi):
				var present: Dictionary = (lmap.get(oi, dmap.get(oi, {}))) as Dictionary
				return _fail("E_REPORT_RECONCILE_MISMATCH", "同城同月必须同时存在 livestock_month 与 diet_month 肉池事实", "w3_extra.v6.ledger[%d]" % int(present.get("fact_id", 0)))
			var lif: Dictionary = lmap[oi] as Dictionary
			var dif: Dictionary = dmap[oi] as Dictionary
			if prev_o == -2147483647:
				if int(lif.get("meat_before_production_he", -1)) != 0:
					return _fail("E_REPORT_RECONCILE_MISMATCH", "首月 livestock_month.meat_before_production_he 期初肉池必须为 0", "w3_extra.v6.ledger[%d].meat_before_production_he" % int(lif.get("fact_id", 0)))
			else:
				if oi != prev_o + 1:
					return _fail("E_REPORT_RECONCILE_MISMATCH", "同城肉池月份不连续，缺月无法闭合", "w3_extra.v6.ledger[%d].meat_before_production_he" % int(lif.get("fact_id", 0)))
				if int(lif.get("meat_before_production_he", -1)) != prev_after:
					return _fail("E_REPORT_RECONCILE_MISMATCH", "本月 livestock_month.meat_before_production_he 与上月 diet_month.meat_stock_after_he 不闭合", "w3_extra.v6.ledger[%d].meat_before_production_he" % int(lif.get("fact_id", 0)))
			prev_o = oi
			prev_after = int(dif.get("meat_stock_after_he", -1))
	# 最终 state 与最后月结事实闭合
	var est: Dictionary = ex6["state"] as Dictionary
	var regs: Dictionary = est.get("regions", {}) as Dictionary
	var old_regs: Dictionary = state.get("regions", {}) as Dictionary
	for rid in rids:
		if not regs.has(rid):
			return _fail("E_REPORT_RECONCILE_MISMATCH", "v6 容器缺少地区 %s" % str(rid), "w3_extra.v6.state.regions")
		var sr: Dictionary = regs[rid] as Dictionary
		if last_diet.has(rid):
			var ld: Dictionary = last_diet[rid] as Dictionary
			if str(ld.get("region_id", "")) == str(rid):
				if int(sr.get("meat_stock_he", -999999)) != int(ld.get("meat_stock_after_he", -1)):
					return _fail("E_REPORT_RECONCILE_MISMATCH", "v6 state.meat_stock_he 与最后 diet_month 不一致", "%s.regions.%s.meat_stock_he" % ["w3_extra.v6.state", str(rid)])
				# satiety/diet_health 是旧经济 state 的地区字段（v6 规则层写入 core._state）；meat_stock_he 在 v6 容器 state。
				if not old_regs.has(rid):
					return _fail("E_REPORT_RECONCILE_MISMATCH", "economy.state 缺少地区 %s，无法核对 satiety/diet_health" % str(rid), "economy.state.regions")
				var osr: Dictionary = old_regs[rid] as Dictionary
				if int(osr.get("satiety", -101)) != int(ld.get("satiety_after", -102)) or int(osr.get("diet_health", -101)) != int(ld.get("diet_health_after", -102)):
					return _fail("E_REPORT_RECONCILE_MISMATCH", "economy.state 的 satiety/diet_health 与最后 diet_month 不一致", "economy.state.regions.%s" % str(rid))
		if last_live.has(rid):
			var ll: Dictionary = last_live[rid] as Dictionary
			if str(ll.get("region_id", "")) == str(rid):
				var svc: Dictionary = sr.get("services", {}) as Dictionary
				if int(svc.get("cattle_harvest_bonus_bp", -1)) != int(ll.get("cattle_harvest_bonus_bp", -2)) or int(svc.get("dog_governance_points", -1)) != int(ll.get("dog_governance_points", -2)):
					return _fail("E_REPORT_RECONCILE_MISMATCH", "v6 state.services 与最后 livestock_month 不一致", "w3_extra.v6.state.regions.%s.services" % str(rid))
	return {"ok": true}

## R8 简化短缺说明：纯函数，只引用同一 envelope 的可用章节字段与事实 id。
static func analyze_shortage(envelope: Dictionary, scope: Variant = null) -> Dictionary:
	var sections: Dictionary = envelope.get("sections", {}) as Dictionary
	var findings: Array = []
	var bounds: Array = []
	if typeof(scope) == TYPE_DICTIONARY and (scope as Dictionary).has("region_ids"):
		bounds = ((scope as Dictionary)["region_ids"] as Array).duplicate()
	elif typeof(scope) == TYPE_ARRAY:
		bounds = (scope as Array).duplicate()
	var diet: Dictionary = sections.get("diet_month", {}) as Dictionary
	if str(diet.get("status", "")) == "ok":
		for rv in (diet.get("rows", []) as Array):
			if typeof(rv) != TYPE_DICTIONARY: continue
			var r: Dictionary = rv as Dictionary
			var rid: String = str(r.get("region_id", ""))
			if not bounds.is_empty() and not bounds.has(rid): continue
			var fid: int = int(r.get("fact_id", 0))
			if int(r.get("deficit_he", 0)) > 0:
				findings.append({"region_id": rid, "fact_id": fid, "source_section": "diet_month", "tag": "谷类可用不足/肉食不足/总缺口", "value": int(r["deficit_he"]), "unit": "he", "field_delta": {"deficit_he": int(r["deficit_he"]), "grain_he": int(r["grain_he"]), "meat_eaten_he": int(r["meat_eaten_he"])}})
			if int(r.get("deficit_he", 0)) == 0 and int(r.get("gap_after_planned_meat_he", 0)) > 0:
				findings.append({"region_id": rid, "fact_id": fid, "source_section": "diet_month", "tag": "计划肉食外动用储备肉补缺", "value": int(r["gap_after_planned_meat_he"]), "unit": "he", "field_delta": {"gap_after_planned_meat_he": int(r["gap_after_planned_meat_he"]), "extra_meat_he": int(r["extra_meat_he"])}})
			if int(r.get("grain_he", 0)) > 0 and int(r.get("diet_health_freshness_points", 0)) == 0 and int(r.get("grain_he", 0)) == int(r.get("old_grain_he", 0)):
				findings.append({"region_id": rid, "fact_id": fid, "source_section": "diet_month", "tag": "全陈粮/新鲜度低", "value": int(r["old_grain_he"]), "unit": "he", "field_delta": {"freshness_ratio_bp": int(r.get("freshness_ratio_bp", 0)), "diet_health_freshness_points": 0}})
			var kinds: Array = r.get("grain_crop_kinds", []) as Array
			if int(r.get("grain_he", 0)) > 0 and kinds.size() <= 1:
				findings.append({"region_id": rid, "fact_id": fid, "source_section": "diet_month", "tag": "全粟米/品类单一", "value": kinds.size(), "unit": "kinds", "field_delta": {"grain_kinds": kinds.size(), "diet_health_diversity_points": int(r.get("diet_health_diversity_points", 0))}})
			if int(r.get("satiety_delta", 0)) < 0:
				findings.append({"region_id": rid, "fact_id": fid, "source_section": "diet_month", "tag": "satiety 下降", "value": -int(r["satiety_delta"]), "unit": "points", "field_delta": {"satiety_before": int(r["satiety_before"]), "satiety_after": int(r["satiety_after"])}})
			if int(r.get("diet_health_delta", 0)) < 0:
				findings.append({"region_id": rid, "fact_id": fid, "source_section": "diet_month", "tag": "diet_health 下降", "value": -int(r["diet_health_delta"]), "unit": "points", "field_delta": {"diet_health_before": int(r["diet_health_before"]), "diet_health_after": int(r["diet_health_after"])}})
			if int(r.get("grain_he", 0)) + int(r.get("meat_eaten_he", 0)) < int(r.get("demand_he", 0)):
				findings.append({"region_id": rid, "fact_id": fid, "source_section": "diet_month", "tag": "膳食热量不足（低指标不推导劳力/人口后果）", "value": int(r["demand_he"]) - int(r["grain_he"]) - int(r["meat_eaten_he"]), "unit": "he", "field_delta": {"demand_he": int(r["demand_he"]), "actual_food_total_he": int(r["grain_he"]) + int(r["meat_eaten_he"])}})
	var live: Dictionary = sections.get("livestock_month", {}) as Dictionary
	if str(live.get("status", "")) == "ok":
		for rv in (live.get("rows", []) as Array):
			if typeof(rv) != TYPE_DICTIONARY: continue
			var r2: Dictionary = rv as Dictionary
			var rid2: String = str(r2.get("region_id", ""))
			if not bounds.is_empty() and not bounds.has(rid2): continue
			if bool(r2.get("labor_shortfall_flag", false)):
				findings.append({"region_id": rid2, "fact_id": int(r2.get("fact_id", 0)), "source_section": "livestock_month", "tag": "六畜缺工：产出按 labor_sat_bp 缩放，无畜禽死亡", "value": int(r2.get("labor_required_days", 0)) - int(r2.get("labor_allocated_days", 0)), "unit": "labor_days", "field_delta": {"labor_required_days": int(r2.get("labor_required_days", 0)), "labor_allocated_days": int(r2.get("labor_allocated_days", 0)), "labor_sat_bp": int(r2.get("labor_sat_bp", 0))}})
			if int(r2.get("meat_overflow_he", 0)) > 0:
				findings.append({"region_id": rid2, "fact_id": int(r2.get("fact_id", 0)), "source_section": "livestock_month", "tag": "肉池溢出", "value": int(r2["meat_overflow_he"]), "unit": "he", "field_delta": {"meat_overflow_he": int(r2["meat_overflow_he"]), "meat_before_production_he": int(r2.get("meat_before_production_he", 0)), "meat_production_he": int(r2.get("meat_production_he", 0))}})
			if int(r2.get("winter_wool_shortfall_units", 0)) > 0:
				findings.append({"region_id": rid2, "fact_id": int(r2.get("fact_id", 0)), "source_section": "livestock_month", "tag": "冬季羊毛短缺（非食用资源短缺，不混作饥饿）", "value": int(r2["winter_wool_shortfall_units"]), "unit": "wool_units", "field_delta": {"winter_wool_need_units": int(r2.get("winter_wool_need_units", 0)), "winter_wool_consumed_units": int(r2.get("winter_wool_consumed_units", 0))}})
	var flows: Dictionary = sections.get("grain_flow", {}) as Dictionary
	if str(flows.get("status", "")) == "ok":
		for rv in (flows.get("rows", []) as Array):
			if typeof(rv) != TYPE_DICTIONARY: continue
			var fr: Dictionary = rv as Dictionary
			var rid3: String = str(fr.get("region_id", ""))
			if not bounds.is_empty() and not bounds.has(rid3): continue
			for ow in (fr.get("outflows", []) as Array):
				if typeof(ow) != TYPE_DICTIONARY: continue
				var kd: String = str(ow.get("kind", ""))
				if kd == "spoilage_loss":
					findings.append({"region_id": rid3, "fact_id": int(ow.get("fact_id", 0)), "source_section": "grain_flow", "tag": "谷仓月损耗", "value": int(ow.get("qty_he", 0)), "unit": "he", "field_delta": {"outflow_qty_he": int(ow.get("qty_he", 0)), "account": str(fr.get("account", "")), "crop_id": str(fr.get("crop_id", ""))}})
				if kd == "relief_refill":
					findings.append({"region_id": rid3, "fact_id": int(ow.get("fact_id", 0)), "source_section": "grain_flow", "tag": "岁末未保护补粮（容量/用途说明）", "value": int(ow.get("qty_he", 0)), "unit": "he", "field_delta": {"outflow_qty_he": int(ow.get("qty_he", 0))}})
			for ew in (fr.get("engineering_withdrawals", []) as Array):
				if typeof(ew) == TYPE_DICTIONARY:
					findings.append({"region_id": rid3, "fact_id": int(ew.get("fact_id", 0)), "source_section": "grain_flow", "tag": "工程支取（既有 general 用途）", "value": int(ew.get("qty_he", 0)), "unit": "he", "field_delta": {"qty_he": int(ew.get("qty_he", 0))}})
	var yields: Dictionary = sections.get("yield_bridge", {}) as Dictionary
	if str(yields.get("status", "")) == "ok":
		for rv in (yields.get("rows", []) as Array):
			if typeof(rv) != TYPE_DICTIONARY: continue
			var yr: Dictionary = rv as Dictionary
			var rid4: String = str(yr.get("region_id", ""))
			if not bounds.is_empty() and not bounds.has(rid4): continue
			var yb: Dictionary = yr.get("yield_breakdown", {}) as Dictionary
			if int(yb.get("field_harvest_loss_he", 0)) > 0:
				findings.append({"region_id": rid4, "fact_id": int(yr.get("fact_id", 0)), "source_section": "yield_bridge", "tag": "田间收获损失", "value": int(yb["field_harvest_loss_he"]), "unit": "he", "field_delta": {"gross_candidate_he": int(yb.get("gross_candidate_he", 0)), "field_harvest_loss_he": int(yb["field_harvest_loss_he"]), "net_harvest_he": int(yb.get("net_harvest_he", 0))}})
			if int(yr.get("overflow_loss_he", 0)) > 0:
				findings.append({"region_id": rid4, "fact_id": int(yr.get("fact_id", 0)), "source_section": "yield_bridge", "tag": "收获超仓容溢出损失", "value": int(yr["overflow_loss_he"]), "unit": "he", "field_delta": {"overflow_loss_he": int(yr["overflow_loss_he"]), "stored_he": int(yr.get("stored_he", 0))}})
	findings.sort_custom(func(a, b):
		if str(a["region_id"]) != str(b["region_id"]): return str(a["region_id"]) < str(b["region_id"])
		if int(a["fact_id"]) != int(b["fact_id"]): return int(a["fact_id"]) < int(b["fact_id"])
		if str(a["source_section"]) != str(b["source_section"]): return str(a["source_section"]) < str(b["source_section"])
		return str(a["tag"]) < str(b["tag"]))
	return {"status": "ok", "findings": findings, "note": "仅基于同一 envelope 已可用章节的有事实依据分解；事实不足不编造单一原因，不把反事实写成已发生事实", "legacy_consequence_note": "不推导旧作废的营养/逃荒/疾病/人口死亡或畜群死亡"}

static func to_json(envelope: Dictionary) -> String:
	return EconomyLoader.canonical_text(envelope)

static func to_markdown(envelope: Dictionary) -> String:
	var lines: Array = []
	lines.append("# W3 可解释报表")
	lines.append("")
	lines.append("- report_version: %s" % str(envelope.get("report_version", "")))
	lines.append("- schema_version: %d" % int(envelope.get("schema_version", 0)))
	lines.append("- tables_hash: %s" % str(envelope.get("tables_hash", "")))
	lines.append("- snapshot_hash: %s" % str(envelope.get("snapshot_hash", "")))
	lines.append("- source: %s" % str(envelope.get("source", "")))
	var sc: Dictionary = envelope.get("scope", {}) as Dictionary
	lines.append("- scope: kind=%s region_ids=%s from=%s to=%s" % [str(sc.get("kind", "")), ",".join(PackedStringArray(sc.get("region_ids", []) as Array)), str(sc.get("from_ym", "")), str(sc.get("to_ym", ""))])
	var sections: Dictionary = envelope.get("sections", {}) as Dictionary
	var order: Array = ["city_overview", "grain_flow", "yield_bridge", "diet_month", "livestock_month", "opening_and_bonus_ledger", "waterworks_summary", "shortage_analysis"]
	for name in order:
		if not sections.has(name): continue
		var sec: Dictionary = sections[name] as Dictionary
		lines.append("")
		lines.append("## %s" % str(name))
		lines.append("- status: %s" % str(sec.get("status", "")))
		if sec.has("reason"):
			lines.append("- reason: %s" % str(sec["reason"]))
		if sec.has("rows"):
			lines.append("- rows: %d" % (sec["rows"] as Array).size())
		if sec.has("findings"):
			lines.append("- findings: %d" % (sec["findings"] as Array).size())
			for fd in (sec["findings"] as Array):
				if typeof(fd) == TYPE_DICTIONARY:
					lines.append("  - [%s] fact=%d %s value=%d %s" % [str(fd.get("region_id", "")), int(fd.get("fact_id", 0)), str(fd.get("tag", "")), int(fd.get("value", 0)), str(fd.get("unit", ""))])
		if name == "grain_flow": lines.append("- label: 岁末未保护补粮（relief_refill）；工程支取（既有 general 用途）")
		if name == "yield_bridge": lines.append("- 旧 harvest 字段: output_units / seed_reserved_he / yield_breakdown；seed_used_he 仅属旧 sow")
		if name == "diet_month": lines.append("- satiety 与 diet_health 分列；低分不推导死亡/逃荒/疾病/劳力下降")
		if name == "livestock_month": lines.append("- 六畜纯头数；冬季羊毛短缺属非食用资源短缺；缺工无畜禽死亡")
		if name == "opening_and_bonus_ledger": lines.append("- 零值 opening_food 与 bp=0/zero-value cattle_bonus_harvest 保留可见；不把岁末未保护补粮混入期初")
		if name == "waterworks_summary" and str(sec.get("status", "")) == "not_available": lines.append("- W3-08 v1 不输出假 0 的水利投影")
		if name == "shortage_analysis": lines.append("- 仅解释已发生事实，不将反事实写成既成事实")
	lines.append("")
	lines.append("## canonical_json")
	lines.append("```json")
	lines.append(to_json(envelope))
	lines.append("```")
	return "\n".join(PackedStringArray(lines))
