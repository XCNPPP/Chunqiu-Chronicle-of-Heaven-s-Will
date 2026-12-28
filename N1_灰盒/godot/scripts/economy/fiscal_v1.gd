## W4-01 赋役 · 财政容器（纯函数/静态，不继承任何类）。
## 只 preload value_utils.gd；不依赖 w4_bridge / w4_session，保持自包含。

const ValueUtils = preload("res://godot/scripts/core/value_utils.gd")

const TOP_KEYS := ["policy", "treasury_grain_he", "treasury_cash_qian", "private_cash_qian_by_region", "cash_fee_sink_qian", "external_sector_cash_qian", "defense_points_by_region", "rent_settled", "monthly_poll", "waivers", "deferrals", "tax_arrears_cash", "corvee", "distress", "ledger", "seq"]
const POLICY_KEYS := ["land_rent_bp", "poll_per_adult_qian", "household_qian", "collection_cost_bp", "corvee_days_per_adult_male", "corvee_month_cap_days", "people_per_household", "busy_months", "corvee_months"]
const POLICY_RANGES := {
	"land_rent_bp": [0, 3000],
	"poll_per_adult_qian": [0, 20],
	"household_qian": [0, 100],
	"collection_cost_bp": [0, 2000],
	"corvee_days_per_adult_male": [0, 60],
	"corvee_month_cap_days": [0, 10],
	"people_per_household": [1, 20],
}
const POLL_ROW_KEYS := ["adult_count", "household_count", "waive_bp", "base_due_qian", "waived_qian", "deferred_qian", "due_deferred_today_qian", "own_due_qian", "collectible_due_qian", "gross_paid_qian", "net_treasury_qian", "fee_qian", "unpaid_qian", "assessed_at_clock"]
const RENT_KEYS := ["region_id", "crop_id", "general_stored_he", "rent_due_he", "rent_paid_he", "general_shortfall_he", "capacity_shortfall_he", "shortfall_he", "rent_year", "clock", "w3_general_fact_id", "bridge_id"]
const GRAIN_CROP_IDS := ["broomcorn", "millet", "rice", "soybean", "wheat"]
const CORVEE_KINDS := ["road", "granary", "wall"]
const DEFERRAL_KEYS := ["deferral_id", "source_month", "defer_months", "due_month", "status", "amount_qian", "paid_qian", "frozen_at_clock"]
const DEFERRAL_STATUSES := ["scheduled", "pending", "settled", "arrears"]


# ---- 整数 / 时间工具 ----

static func _ceil_div(a: int, b: int) -> int:
	return (a + b - 1) / b


static func _floor_div(a: int, b: int) -> int:
	return a / b


static func _is_int(v: Variant) -> bool:
	return ValueUtils.is_integral(v)


static func ym_key(year: int, month: int) -> String:
	return "%d/%02d" % [year, month]


static func clock_str(clock: Dictionary) -> String:
	return "%d-%02d-%02d" % [int(clock["year"]), int(clock["month"]), int(clock["day"])]


static func effective_treasury_grain_capacity_he(_state: Dictionary, _params: Dictionary) -> int:
	return 3000


# ---- 失败/成功形态 ----

static func _fail(code: String, msg: String) -> Dictionary:
	return {"ok": false, "code": code, "message": msg, "error": msg}


static func _payload_fail(msg: String) -> Dictionary:
	return _fail("W4_INVALID_PAYLOAD", msg)


static func _range_fail(msg: String) -> Dictionary:
	return _fail("W4_VALUE_OUT_OF_RANGE", msg)


static func _integrity_fail(msg: String) -> Dictionary:
	return _fail("W4_SNAPSHOT_INTEGRITY", msg)


static func _month_frozen() -> Dictionary:
	return _fail("W4_MONTH_FROZEN", "目标月已评税或窗口已关闭")


static func _duplicate_fail() -> Dictionary:
	return _fail("W4_DUPLICATE_REQUEST", "该城该源月已有减免或缓征")


static func _defer_target_invalid() -> Dictionary:
	return _fail("W4_DEFER_TARGET_INVALID", "defer_months 必须 1..3 且 month+defer_months<=12")


# ---- 3.1 build_initial_state ----

static func build_initial_state(params: Dictionary, initial: Dictionary, region_ids: Array) -> Dictionary:
	var state := {}
	var policy := {}
	for k in POLICY_KEYS:
		var v = params[k]
		if typeof(v) == TYPE_ARRAY:
			var arr: Array = []
			for x in (v as Array):
				arr.append(int(x))
			policy[k] = arr
		else:
			policy[k] = v
	state["policy"] = policy
	state["treasury_grain_he"] = int(initial["initial_treasury_grain_he"])
	state["treasury_cash_qian"] = int(initial["initial_treasury_cash_qian"])
	state["cash_fee_sink_qian"] = 0
	state["external_sector_cash_qian"] = 0
	var priv := {}
	var defense := {}
	var arrears := {}
	for rid in region_ids:
		priv[rid] = int(initial["initial_private_cash_qian_per_region"])
		defense[rid] = 0
		arrears[rid] = 0
	state["private_cash_qian_by_region"] = priv
	state["defense_points_by_region"] = defense
	state["tax_arrears_cash"] = arrears
	state["rent_settled"] = {}
	state["monthly_poll"] = {}
	state["waivers"] = {}
	state["deferrals"] = {}
	state["corvee"] = {"adult_males_year_start": {}, "usage": {}, "_corvee_requests": []}
	state["distress"] = {"streak": 0, "active": false, "corvee_bp": 10000, "private_vitality_bp": 10000, "last_ratio_bp": 10000}
	state["ledger"] = []
	state["seq"] = 0
	return state


# ---- 3.2 validate_container ----

static func validate_container(state: Variant, params: Dictionary, region_ids: Array) -> Dictionary:
	if typeof(state) != TYPE_DICTIONARY:
		return _integrity_fail("state 必须为字典")
	var st: Dictionary = state
	if not _exact_keys(st, TOP_KEYS):
		return _integrity_fail("顶层键必须精确等于 TOP_KEYS")
	var policy = st["policy"]
	if typeof(policy) != TYPE_DICTIONARY or not _exact_keys(policy, POLICY_KEYS):
		return _integrity_fail("policy 键必须精确 POLICY_KEYS")
	for k in POLICY_KEYS:
		if k == "busy_months" or k == "corvee_months":
			continue
		if not _is_int(policy[k]):
			return _integrity_fail("policy.%s 必须为整数" % k)
		if not _policy_in_range(k, int(policy[k])):
			return _integrity_fail("policy.%s 越界" % k)
	if not _valid_month_partition(policy.get("busy_months"), policy.get("corvee_months")):
		return _integrity_fail("policy 月份表必须升序无重复、互不相交且并集 1..12")
	for k in ["treasury_grain_he", "treasury_cash_qian", "cash_fee_sink_qian", "external_sector_cash_qian"]:
		if not _is_nonneg_int(st[k]):
			return _integrity_fail("%s 必须为非负整数" % k)
	for k in ["private_cash_qian_by_region", "defense_points_by_region", "tax_arrears_cash"]:
		if not _valid_region_dict(st[k], region_ids):
			return _integrity_fail("%s 区域键集合必须精确等于 region_ids 且值非负整数" % k)
	var e1 := _validate_rent_settled(st["rent_settled"], region_ids)
	if e1 != "":
		return _integrity_fail(e1)
	var e2 := _validate_monthly_poll(st["monthly_poll"], region_ids)
	if e2 != "":
		return _integrity_fail(e2)
	var e3 := _validate_waivers(st["waivers"], region_ids)
	if e3 != "":
		return _integrity_fail(e3)
	var e4 := _validate_deferrals(st["deferrals"], region_ids)
	if e4 != "":
		return _integrity_fail(e4)
	var e5 := _validate_corvee(st["corvee"], region_ids)
	if e5 != "":
		return _integrity_fail(e5)
	var e6 := _validate_distress(st["distress"], params)
	if e6 != "":
		return _integrity_fail(e6)
	var e7 := _validate_ledger(st)
	if e7 != "":
		return _integrity_fail(e7)
	return {"ok": true, "code": "OK", "message": "", "error": ""}


static func _exact_keys(d: Variant, keys: Array) -> bool:
	if typeof(d) != TYPE_DICTIONARY:
		return false
	var dd: Dictionary = d
	if dd.size() != keys.size():
		return false
	for k in keys:
		if not dd.has(k):
			return false
	return true


static func _is_nonneg_int(v: Variant) -> bool:
	return _is_int(v) and int(v) >= 0


static func _policy_in_range(key: String, val: int) -> bool:
	var r: Array = POLICY_RANGES[key]
	return val >= int(r[0]) and val <= int(r[1])


static func _valid_region_dict(v: Variant, region_ids: Array) -> bool:
	if typeof(v) != TYPE_DICTIONARY:
		return false
	var dd: Dictionary = v
	if not _exact_keys(dd, region_ids):
		return false
	for rid in region_ids:
		if not _is_nonneg_int(dd[rid]):
			return false
	return true


static func _valid_months(m: Variant) -> bool:
	if typeof(m) != TYPE_ARRAY:
		return false
	var prev := 0
	for v in m:
		if not _is_int(v):
			return false
		var n := int(v)
		if n < 1 or n > 12 or n <= prev:
			return false
		prev = n
	return true


static func _valid_month_partition(busy: Variant, corvee: Variant) -> bool:
	if not _valid_months(busy) or not _valid_months(corvee):
		return false
	var seen := {}
	for v in busy:
		seen[int(v)] = true
	for v in corvee:
		if seen.has(int(v)):
			return false
		seen[int(v)] = true
	if seen.size() != 12:
		return false
	for i in range(1, 13):
		if not seen.has(i):
			return false
	return true


static func _is_clock_str(v: Variant) -> bool:
	return typeof(v) == TYPE_STRING and not (v as String).is_empty()


static func _is_positive_int_str_key(v: Variant) -> bool:
	if typeof(v) != TYPE_STRING:
		return false
	var s: String = v
	if s.is_empty() or not s.is_valid_int():
		return false
	return s.to_int() >= 1


static func _validate_rent_settled(v: Variant, region_ids: Array) -> String:
	if typeof(v) != TYPE_DICTIONARY:
		return "rent_settled 必须为字典"
	var dd: Dictionary = v
	for fid_s in dd:
		if not _is_positive_int_str_key(fid_s):
			return "rent_settled 键必须为字符串化正整数"
		var rec = dd[fid_s]
		if typeof(rec) != TYPE_DICTIONARY or not _exact_keys(rec, RENT_KEYS):
			return "rent_settled 记录键必须精确 RENT_KEYS"
		if typeof(rec["region_id"]) != TYPE_STRING or not region_ids.has(rec["region_id"]):
			return "rent_settled region_id 非法"
		if typeof(rec["crop_id"]) != TYPE_STRING or not GRAIN_CROP_IDS.has(rec["crop_id"]):
			return "rent_settled crop_id 非法"
		for k in ["general_stored_he", "rent_due_he", "rent_paid_he", "general_shortfall_he", "capacity_shortfall_he", "shortfall_he", "w3_general_fact_id", "bridge_id"]:
			if not _is_nonneg_int(rec[k]):
				return "rent_settled %s 必须为非负整数" % k
		if not _is_int(rec["rent_year"]):
			return "rent_settled rent_year 必须为整数"
		if not _is_clock_str(rec["clock"]):
			return "rent_settled clock 必须为 Y-MM-DD 非空字符串"
		if int(rec["rent_paid_he"]) + int(rec["shortfall_he"]) != int(rec["rent_due_he"]):
			return "rent_paid_he+shortfall_he != rent_due_he"
		if int(rec["general_shortfall_he"]) + int(rec["capacity_shortfall_he"]) != int(rec["shortfall_he"]):
			return "general_shortfall_he+capacity_shortfall_he != shortfall_he"
	return ""


static func _validate_poll_row(row: Variant) -> bool:
	if typeof(row) != TYPE_DICTIONARY or not _exact_keys(row, POLL_ROW_KEYS):
		return false
	for k in POLL_ROW_KEYS:
		if k == "assessed_at_clock":
			if not _is_clock_str(row[k]):
				return false
		else:
			if not _is_nonneg_int(row[k]):
				return false
	var base_due := int(row["base_due_qian"])
	var waived := int(row["waived_qian"])
	var deferred := int(row["deferred_qian"])
	var due_def_today := int(row["due_deferred_today_qian"])
	var own_due := int(row["own_due_qian"])
	var collectible := int(row["collectible_due_qian"])
	var gross := int(row["gross_paid_qian"])
	var unpaid := int(row["unpaid_qian"])
	var fee := int(row["fee_qian"])
	var net := int(row["net_treasury_qian"])
	var waive_bp := int(row["waive_bp"])
	if own_due != base_due - waived:
		return false
	if deferred > own_due:
		return false
	if collectible != own_due - deferred + due_def_today:
		return false
	if gross + unpaid != collectible:
		return false
	if fee + net != gross:
		return false
	if waived > base_due:
		return false
	if waive_bp < 0 or waive_bp > 10000:
		return false
	return true


static func _validate_monthly_poll(v: Variant, region_ids: Array) -> String:
	if typeof(v) != TYPE_DICTIONARY:
		return "monthly_poll 必须为字典"
	var dd: Dictionary = v
	for ym in dd:
		if typeof(ym) != TYPE_STRING or (ym as String).is_empty():
			return "monthly_poll ym 键必须为非空字符串"
		var per_region = dd[ym]
		if typeof(per_region) != TYPE_DICTIONARY:
			return "monthly_poll[ym] 必须为 region→行 字典"
		for rid in per_region.keys():
			if typeof(rid) != TYPE_STRING or not region_ids.has(rid):
				return "monthly_poll[ym] 区域键必须 ∈ region_ids"
			if not _validate_poll_row(per_region[rid]):
				return "monthly_poll 行非法（ym=%s rid=%s）" % [ym, rid]
	return ""


static func _validate_waivers(v: Variant, region_ids: Array) -> String:
	if typeof(v) != TYPE_DICTIONARY:
		return "waivers 必须为字典"
	for ym in v:
		if typeof(ym) != TYPE_STRING or (ym as String).is_empty():
			return "waivers ym 键必须为非空字符串"
		var per_region = v[ym]
		if typeof(per_region) != TYPE_DICTIONARY:
			return "waivers[ym] 必须为 region→记录 字典"
		for rid in per_region.keys():
			if typeof(rid) != TYPE_STRING or not region_ids.has(rid):
				return "waivers[ym] 区域键必须 ∈ region_ids"
			var rec = per_region[rid]
			if typeof(rec) != TYPE_DICTIONARY or not _exact_keys(rec, ["poll_household_bp"]):
				return "waivers 记录键必须精确 {poll_household_bp}"
			if not _is_int(rec["poll_household_bp"]) or int(rec["poll_household_bp"]) < 0 or int(rec["poll_household_bp"]) > 10000:
				return "waivers poll_household_bp 必须 0..10000 整数"
	return ""


static func _validate_deferrals(v: Variant, region_ids: Array) -> String:
	if typeof(v) != TYPE_DICTIONARY:
		return "deferrals 必须为字典"
	var seen_ids := {}
	for due_ym in v:
		if typeof(due_ym) != TYPE_STRING or (due_ym as String).is_empty():
			return "deferrals due_ym 键必须为非空字符串"
		var per_region = v[due_ym]
		if typeof(per_region) != TYPE_DICTIONARY:
			return "deferrals[due_ym] 必须为 region→记录 字典"
		for rid in per_region.keys():
			if typeof(rid) != TYPE_STRING or not region_ids.has(rid):
				return "deferrals[due_ym] 区域键必须 ∈ region_ids"
			var rec = per_region[rid]
			if typeof(rec) != TYPE_DICTIONARY or not _exact_keys(rec, ["poll_household"]):
				return "deferrals 记录键必须精确 {poll_household}"
			var lst = rec["poll_household"]
			if typeof(lst) != TYPE_ARRAY:
				return "deferrals poll_household 必须为数组"
			for entry in lst:
				if typeof(entry) != TYPE_DICTIONARY or not _exact_keys(entry, DEFERRAL_KEYS):
					return "deferral 条目键必须精确 8 键"
				if typeof(entry["deferral_id"]) != TYPE_STRING or (entry["deferral_id"] as String).is_empty():
					return "deferral_id 必须非空字符串"
				if seen_ids.has(entry["deferral_id"]):
					return "deferral_id 必须全局唯一"
				seen_ids[entry["deferral_id"]] = true
				if typeof(entry["source_month"]) != TYPE_STRING or (entry["source_month"] as String).is_empty():
					return "source_month 必须非空字符串"
				if typeof(entry["due_month"]) != TYPE_STRING or (entry["due_month"] as String).is_empty():
					return "due_month 必须非空字符串"
				if str(entry["due_month"]) != str(due_ym):
					return "due_month 必须等于外层键"
				if not _is_int(entry["defer_months"]) or int(entry["defer_months"]) < 1 or int(entry["defer_months"]) > 3:
					return "defer_months 必须 1..3"
				if typeof(entry["status"]) != TYPE_STRING or not DEFERRAL_STATUSES.has(entry["status"]):
					return "status 非法"
				if not _is_nonneg_int(entry["amount_qian"]) or not _is_nonneg_int(entry["paid_qian"]):
					return "amount_qian/paid_qian 必须非负整数"
				if int(entry["paid_qian"]) > int(entry["amount_qian"]):
					return "paid_qian 不能超过 amount_qian"
				var st := str(entry["status"])
				var frozen = entry["frozen_at_clock"]
				if typeof(frozen) != TYPE_STRING:
					return "frozen_at_clock 必须为字符串"
				if st == "scheduled":
					if (frozen as String) != "":
						return "scheduled 必须 frozen_at_clock 为空"
				else:
					if (frozen as String).is_empty():
						return "非 scheduled 必须 frozen_at_clock 非空"
	return ""


static func _validate_corvee(v: Variant, region_ids: Array) -> String:
	if typeof(v) != TYPE_DICTIONARY or not _exact_keys(v, ["adult_males_year_start", "usage", "_corvee_requests"]):
		return "corvee 必须精确 3 键"
	var am = v["adult_males_year_start"]
	if typeof(am) != TYPE_DICTIONARY:
		return "corvee.adult_males_year_start 必须为字典"
	for year in am:
		if typeof(year) != TYPE_STRING or (year as String).is_empty():
			return "corvee 年键必须非空字符串"
		var per_region = am[year]
		if typeof(per_region) != TYPE_DICTIONARY:
			return "corvee.adult_males_year_start[year] 必须为字典"
		for rid in per_region:
			if typeof(rid) != TYPE_STRING or not region_ids.has(rid):
				return "corvee 未知 region 键"
			if not _is_nonneg_int(per_region[rid]):
				return "corvee.adult_males_year_start 值必须非负整数"
	var usage = v["usage"]
	if typeof(usage) != TYPE_DICTIONARY:
		return "corvee.usage 必须为字典"
	for year in usage:
		if typeof(year) != TYPE_STRING or (year as String).is_empty():
			return "corvee 年键必须非空字符串"
		var per_region = usage[year]
		if typeof(per_region) != TYPE_DICTIONARY:
			return "corvee.usage[year] 必须为字典"
		for rid in per_region:
			if typeof(rid) != TYPE_STRING or not region_ids.has(rid):
				return "corvee 未知 region 键"
			var rec = per_region[rid]
			if typeof(rec) != TYPE_DICTIONARY or not _exact_keys(rec, ["used_year", "used_month_by_month"]):
				return "corvee.usage 记录键必须精确 {used_year, used_month_by_month}"
			if not _is_nonneg_int(rec["used_year"]):
				return "used_year 必须非负整数"
			var um = rec["used_month_by_month"]
			if typeof(um) != TYPE_DICTIONARY:
				return "used_month_by_month 必须为字典"
			var total := 0
			for m in um:
				if not _is_nonneg_int(um[m]):
					return "used_month_by_month 值必须非负整数"
				total += int(um[m])
			if total != int(rec["used_year"]):
				return "used_year 必须等于 used_month_by_month 各值之和"
	if typeof(v["_corvee_requests"]) != TYPE_ARRAY:
		return "_corvee_requests 必须为数组"
	return ""


static func _validate_distress(v: Variant, params: Dictionary) -> String:
	if typeof(v) != TYPE_DICTIONARY or not _exact_keys(v, ["streak", "active", "corvee_bp", "private_vitality_bp", "last_ratio_bp"]):
		return "distress 必须精确 5 键"
	if not _is_nonneg_int(v["streak"]):
		return "distress.streak 必须非负整数"
	var streak := int(v["streak"])
	if typeof(v["active"]) != TYPE_BOOL:
		return "distress.active 必须 bool"
	var cb = v["corvee_bp"]
	var pv = v["private_vitality_bp"]
	var lr = v["last_ratio_bp"]
	if not _is_int(cb) or int(cb) < 7000 or int(cb) > 10000:
		return "corvee_bp 必须 7000..10000"
	if not _is_int(pv) or int(pv) < 7000 or int(pv) > 10000:
		return "private_vitality_bp 必须 7000..10000"
	if not _is_int(lr) or int(lr) < 0 or int(lr) > 10000:
		return "last_ratio_bp 必须 0..10000"
	var step := int(params["distress_step_bp"])
	if streak == 0:
		if v["active"] != false:
			return "streak==0 时 active 必须 false"
		if int(cb) != 10000 or int(pv) != 10000:
			return "streak==0 时两 bp 必须 10000"
	else:
		if v["active"] != true:
			return "streak>0 时 active 必须 true"
		var expected := maxi(7000, 10000 - step * streak)
		if int(cb) != expected or int(pv) != expected:
			return "streak>0 时两 bp 必须 == max(7000, 10000 - step*streak) 且相等"
	return ""


static func _validate_ledger(st: Dictionary) -> String:
	var ledger = st["ledger"]
	if typeof(ledger) != TYPE_ARRAY:
		return "ledger 必须为数组"
	var seq = st["seq"]
	if not _is_int(seq):
		return "state.seq 必须为整数"
	if int(seq) != (ledger as Array).size():
		return "state.seq 必须等于 ledger.size()"
	for i in range((ledger as Array).size()):
		var entry = (ledger as Array)[i]
		if typeof(entry) != TYPE_DICTIONARY:
			return "ledger 条目必须为字典"
		if not _is_int(entry.get("seq", null)) or int(entry["seq"]) != i + 1:
			return "ledger 条目 seq 必须 == i+1"
		if typeof(entry.get("kind", null)) != TYPE_STRING or (entry["kind"] as String).is_empty():
			return "ledger 条目 kind 必须非空字符串"
		if not _is_clock_str(entry.get("clock", null)):
			return "ledger 条目 clock 必须 Y-MM-DD 非空字符串"
		for k in ["year", "month", "day"]:
			if not _is_int(entry.get(k, null)):
				return "ledger 条目 %s 必须为整数" % k
	return ""


# ---- 3.3 _append_ledger ----

static func _append_ledger(state: Dictionary, kind: String, clock: Dictionary, detail: Dictionary) -> Dictionary:
	var seq := int(state["seq"]) + 1
	var entry := {
		"seq": seq,
		"kind": kind,
		"clock": clock_str(clock),
		"year": int(clock["year"]),
		"month": int(clock["month"]),
		"day": int(clock["day"]),
	}
	for k in detail:
		if not entry.has(k):
			entry[k] = detail[k]
	state["seq"] = seq
	(state["ledger"] as Array).append(entry)
	return entry


# ---- 3.4 tax_policy_set ----

static func tax_policy_set(state: Dictionary, params: Dictionary, payload: Variant, clock: Dictionary) -> Dictionary:
	if typeof(payload) != TYPE_DICTIONARY:
		return _payload_fail("payload 必须为字典")
	var pl: Dictionary = payload
	var provided: Array = []
	for k in pl:
		if k == "client_key":
			continue
		if not POLICY_KEYS.has(k):
			return _payload_fail("未知 policy 键: " + str(k))
		provided.append(k)
	if provided.is_empty():
		return _payload_fail("至少需要一个 POLICY_KEY")
	var changes := {}
	for k in provided:
		var val = pl[k]
		if k == "busy_months" or k == "corvee_months":
			if typeof(val) != TYPE_ARRAY:
				return _payload_fail("policy.%s 必须为数组" % k)
			if not _valid_months(val):
				return _range_fail("policy.%s 元素必须 1..12 且严格升序" % k)
		else:
			if not _is_int(val):
				return _payload_fail("policy.%s 必须为整数" % k)
			if not _policy_in_range(k, int(val)):
				return _range_fail("policy.%s 越界" % k)
	var busy = state["policy"]["busy_months"]
	var corvee = state["policy"]["corvee_months"]
	if pl.has("busy_months"):
		busy = pl["busy_months"]
	if pl.has("corvee_months"):
		corvee = pl["corvee_months"]
	if not _valid_month_partition(busy, corvee):
		return _range_fail("busy 与 corvee 合并后必须互不相交且并集 1..12")
	for k in provided:
		var val = pl[k]
		if typeof(val) == TYPE_ARRAY:
			var arr: Array = []
			for x in (val as Array):
				arr.append(int(x))
			state["policy"][k] = arr
			changes[k] = arr
		else:
			state["policy"][k] = int(val)
			changes[k] = int(val)
	_append_ledger(state, "tax_policy_set", clock, {"changes": changes})
	return {"ok": true, "code": "OK", "message": "", "error": "", "kind": "tax_policy_set",
		"policy": (state["policy"] as Dictionary).duplicate(true)}


# ---- 3.5 tax_waiver_apply ----

static func tax_waiver_apply(state: Dictionary, params: Dictionary, payload: Variant, clock: Dictionary) -> Dictionary:
	if typeof(payload) != TYPE_DICTIONARY:
		return _payload_fail("payload 必须为字典")
	var pl: Dictionary = payload
	if not _exact_keys(pl, ["region", "tax_type", "year", "month", "waive_bp", "client_key"]):
		return _payload_fail("payload 键必须精确 {region,tax_type,year,month,waive_bp,client_key}")
	var region = pl["region"]
	var tax_type = pl["tax_type"]
	var year = pl["year"]
	var month = pl["month"]
	var waive_bp = pl["waive_bp"]
	var region_ids := _region_ids_of(state)
	if typeof(region) != TYPE_STRING or not region_ids.has(region):
		return _range_fail("region 必须为合法区域")
	if typeof(tax_type) != TYPE_STRING or tax_type != "poll_household":
		return _range_fail("tax_type 必须为 poll_household")
	if not _is_int(year) or int(year) != int(clock["year"]):
		return _range_fail("year 必须等于 clock.year")
	if not _is_int(waive_bp) or int(waive_bp) < 0 or int(waive_bp) > 10000:
		return _range_fail("waive_bp 必须 0..10000 整数")
	if not _is_int(month) or int(month) < 1 or int(month) > 12:
		return _range_fail("month 必须 1..12 整数")
	var ym := ym_key(int(year), int(month))
	if int(month) < int(clock["month"]) or (int(month) == int(clock["month"]) and int(clock["day"]) > 14):
		return _month_frozen()
	if (state["monthly_poll"] as Dictionary).has(ym) and (state["monthly_poll"][ym] as Dictionary).has(region):
		return _month_frozen()
	if _has_deferral_for_source(state, region, ym):
		return _duplicate_fail()
	var waivers: Dictionary = state["waivers"]
	if waivers.has(ym) and (waivers[ym] as Dictionary).has(region):
		return _duplicate_fail()
	if not waivers.has(ym):
		waivers[ym] = {}
	(waivers[ym] as Dictionary)[region] = {"poll_household_bp": int(waive_bp)}
	_append_ledger(state, "tax_waiver_apply", clock, {
		"region_id": region, "tax_type": "poll_household", "target_month": ym, "waive_bp": int(waive_bp),
	})
	return {"ok": true, "code": "OK", "message": "", "error": "", "kind": "tax_waiver_apply",
		"region_id": region, "tax_type": "poll_household", "target_month": ym, "waive_bp": int(waive_bp)}


# ---- 3.6 tax_defer_apply ----

static func tax_defer_apply(state: Dictionary, params: Dictionary, payload: Variant, clock: Dictionary) -> Dictionary:
	if typeof(payload) != TYPE_DICTIONARY:
		return _payload_fail("payload 必须为字典")
	var pl: Dictionary = payload
	if not _exact_keys(pl, ["region", "tax_type", "year", "month", "defer_months", "client_key"]):
		return _payload_fail("payload 键必须精确 {region,tax_type,year,month,defer_months,client_key}")
	var region = pl["region"]
	var tax_type = pl["tax_type"]
	var year = pl["year"]
	var month = pl["month"]
	var defer_months = pl["defer_months"]
	var region_ids := _region_ids_of(state)
	if typeof(region) != TYPE_STRING or not region_ids.has(region):
		return _range_fail("region 必须为合法区域")
	if typeof(tax_type) != TYPE_STRING or tax_type != "poll_household":
		return _range_fail("tax_type 必须为 poll_household")
	if not _is_int(year) or int(year) != int(clock["year"]):
		return _range_fail("year 必须等于 clock.year")
	if not _is_int(month) or int(month) < 1 or int(month) > 12:
		return _range_fail("month 必须 1..12 整数")
	if not _is_int(defer_months):
		return _payload_fail("defer_months 必须为整数")
	var dm := int(defer_months)
	if dm < 1 or dm > 3 or int(month) + dm > 12:
		return _defer_target_invalid()
	var ym := ym_key(int(year), int(month))
	if int(month) < int(clock["month"]) or (int(month) == int(clock["month"]) and int(clock["day"]) > 14):
		return _month_frozen()
	if (state["monthly_poll"] as Dictionary).has(ym) and (state["monthly_poll"][ym] as Dictionary).has(region):
		return _month_frozen()
	if _has_deferral_for_source(state, region, ym):
		return _duplicate_fail()
	var due_ym := ym_key(int(year), int(month) + dm)
	var deferral_id := "d_%04d" % (int(state["seq"]) + 1)
	var entry := {
		"deferral_id": deferral_id,
		"source_month": ym,
		"defer_months": dm,
		"due_month": due_ym,
		"status": "scheduled",
		"amount_qian": 0,
		"paid_qian": 0,
		"frozen_at_clock": "",
	}
	var deferrals: Dictionary = state["deferrals"]
	if not deferrals.has(due_ym):
		deferrals[due_ym] = {}
	var per_region: Dictionary = deferrals[due_ym]
	if not per_region.has(region):
		per_region[region] = {}
	var rec: Dictionary = per_region[region]
	if not rec.has("poll_household"):
		rec["poll_household"] = []
	(rec["poll_household"] as Array).append(entry.duplicate(true))
	_append_ledger(state, "tax_defer_apply", clock, {
		"region_id": region, "tax_type": "poll_household", "target_month": ym,
		"defer_months": dm, "due_month": due_ym, "deferral_id": deferral_id,
	})
	return {"ok": true, "code": "OK", "message": "", "error": "", "kind": "tax_defer_apply",
		"region_id": region, "tax_type": "poll_household", "target_month": ym,
		"defer_months": dm, "due_month": due_ym, "deferral": entry.duplicate(true)}


# ---- 3.7 auto_tax_stage ----

static func auto_tax_stage(state: Dictionary, params: Dictionary, projections: Variant, clock: Dictionary, region_ids: Array) -> Dictionary:
	if typeof(projections) != TYPE_DICTIONARY:
		return _payload_fail("projections 必须为字典")
	var ym := ym_key(int(clock["year"]), int(clock["month"]))
	var day_s := clock_str(clock)
	var rows := {}
	var newly_assessed: Array = []
	for rid in region_ids:
		if (state["monthly_poll"] as Dictionary).has(ym) and (state["monthly_poll"][ym] as Dictionary).has(rid):
			continue
		var proj = projections.get(rid, null)
		if typeof(proj) != TYPE_DICTIONARY:
			return _payload_fail("projections 缺 " + str(rid))
		var policy: Dictionary = state["policy"]
		var adult := int(proj["adult_count"])
		var household := _ceil_div(int(proj["regular_total"]), int(policy["people_per_household"]))
		var base_due := adult * int(policy["poll_per_adult_qian"]) + household * int(policy["household_qian"])
		var waive_bp := int(((state["waivers"] as Dictionary).get(ym, {}) as Dictionary).get(rid, {}).get("poll_household_bp", 0))
		var waived := _floor_div(base_due * waive_bp, 10000)
		var own_due := base_due - waived
		var defer_entry = _find_scheduled_deferral(state, rid, ym)
		var deferred := 0
		var own_today := own_due
		if defer_entry != null:
			defer_entry["amount_qian"] = own_due
			defer_entry["status"] = "pending"
			defer_entry["frozen_at_clock"] = day_s
			deferred = own_due
			own_today = 0
		var due_deferred_today := _sum_pending_deferrals(state, rid, ym)
		var collectible := own_today + due_deferred_today
		var row := {
			"adult_count": adult, "household_count": household, "waive_bp": waive_bp,
			"base_due_qian": base_due, "waived_qian": waived, "deferred_qian": deferred,
			"due_deferred_today_qian": due_deferred_today, "own_due_qian": own_due,
			"collectible_due_qian": collectible, "gross_paid_qian": 0, "net_treasury_qian": 0,
			"fee_qian": 0, "unpaid_qian": 0, "assessed_at_clock": day_s,
		}
		if not (state["monthly_poll"] as Dictionary).has(ym):
			state["monthly_poll"][ym] = {}
		(state["monthly_poll"][ym] as Dictionary)[rid] = row
		_append_ledger(state, "monthly_poll_assess", clock, {"region_id": rid, "ym": ym})
		newly_assessed.append(rid)
	for rid in newly_assessed:
		var row: Dictionary = state["monthly_poll"][ym][rid]
		var collectible := int(row["collectible_due_qian"])
		var own_due_qian := int(row["own_due_qian"])
		var deferred_qian := int(row["deferred_qian"])
		var own_today := own_due_qian - deferred_qian
		var cash := int(state["private_cash_qian_by_region"][rid])
		var gross := mini(collectible, cash)
		var fee := _ceil_div(gross * int(state["policy"]["collection_cost_bp"]), 10000)
		var net := gross - fee
		state["private_cash_qian_by_region"][rid] = cash - gross
		state["treasury_cash_qian"] = int(state["treasury_cash_qian"]) + net
		state["cash_fee_sink_qian"] = int(state["cash_fee_sink_qian"]) + fee
		var remaining := gross
		var pay := mini(remaining, own_today)
		remaining -= pay
		var pend := _pending_deferrals_sorted(state, rid, ym)
		for entry in pend:
			var need := int(entry["amount_qian"]) - int(entry["paid_qian"])
			pay = mini(remaining, need)
			entry["paid_qian"] = int(entry["paid_qian"]) + pay
			remaining -= pay
			if int(entry["paid_qian"]) >= int(entry["amount_qian"]):
				entry["status"] = "settled"
			else:
				entry["status"] = "arrears"
		var unpaid := collectible - gross
		if unpaid > 0:
			state["tax_arrears_cash"][rid] = int(state["tax_arrears_cash"][rid]) + unpaid
		row["gross_paid_qian"] = gross
		row["net_treasury_qian"] = net
		row["fee_qian"] = fee
		row["unpaid_qian"] = unpaid
		row["assessed_at_clock"] = day_s
		if collectible > 0:
			var ratio := _floor_div(gross * 10000, collectible)
			state["distress"]["last_ratio_bp"] = ratio
			if ratio < int(params["distress_threshold_bp"]):
				state["distress"]["streak"] = int(state["distress"]["streak"]) + 1
				state["distress"]["active"] = true
				var bp := maxi(7000, 10000 - int(params["distress_step_bp"]) * int(state["distress"]["streak"]))
				state["distress"]["corvee_bp"] = bp
				state["distress"]["private_vitality_bp"] = bp
			else:
				state["distress"]["streak"] = 0
				state["distress"]["active"] = false
				state["distress"]["corvee_bp"] = 10000
				state["distress"]["private_vitality_bp"] = 10000
		else:
			state["distress"]["streak"] = 0
			state["distress"]["active"] = false
			state["distress"]["corvee_bp"] = 10000
			state["distress"]["private_vitality_bp"] = 10000
			state["distress"]["last_ratio_bp"] = 10000
		_append_ledger(state, "monthly_poll_collect", clock, {"region_id": rid, "ym": ym})
		rows[rid] = row.duplicate(true)
	return {"ok": true, "code": "OK", "message": "", "error": "", "rows": rows}


static func _find_scheduled_deferral(state: Dictionary, rid: String, ym: String):
	for due_ym in (state["deferrals"] as Dictionary):
		var per_region: Dictionary = state["deferrals"][due_ym]
		if not per_region.has(rid):
			continue
		var lst: Array = per_region[rid].get("poll_household", [])
		for entry in lst:
			if str(entry.get("source_month", "")) == ym and str(entry.get("status", "")) == "scheduled":
				return entry
	return null


static func _sum_pending_deferrals(state: Dictionary, rid: String, ym: String) -> int:
	var total := 0
	var per_region: Dictionary = (state["deferrals"] as Dictionary).get(ym, {})
	if per_region.has(rid):
		var lst: Array = per_region[rid].get("poll_household", [])
		for entry in lst:
			if str(entry.get("status", "")) == "pending":
				total += int(entry.get("amount_qian", 0))
	return total


static func _pending_deferrals_sorted(state: Dictionary, rid: String, ym: String) -> Array:
	var out: Array = []
	var per_region: Dictionary = (state["deferrals"] as Dictionary).get(ym, {})
	if per_region.has(rid):
		var lst: Array = per_region[rid].get("poll_household", [])
		for entry in lst:
			if str(entry.get("status", "")) == "pending":
				out.append(entry)
	out.sort_custom(func(a, b):
		var ka: String = str(a.get("source_month", "")) + "|" + str(a.get("deferral_id", ""))
		var kb: String = str(b.get("source_month", "")) + "|" + str(b.get("deferral_id", ""))
		return ka < kb
	)
	return out


# ---- 3.8 corvee_lock_year ----

static func corvee_lock_year(state: Dictionary, projections: Variant, year: int, region_ids: Array, clock: Dictionary) -> Dictionary:
	if typeof(projections) != TYPE_DICTIONARY:
		return _payload_fail("projections 必须为字典")
	var key := str(year)
	var ams: Dictionary = state["corvee"]["adult_males_year_start"]
	if not ams.has(key):
		ams[key] = {}
	var locked := {}
	for rid in region_ids:
		if (ams[key] as Dictionary).has(rid):
			continue
		var proj = projections.get(rid, null)
		if typeof(proj) != TYPE_DICTIONARY:
			return _payload_fail("projections 缺 " + str(rid))
		locked[rid] = int(proj["adult_males_16_59"])
		(ams[key] as Dictionary)[rid] = int(proj["adult_males_16_59"])
	if locked.is_empty():
		return {"ok": true, "code": "OK", "message": "", "error": "", "replayed": true, "locked": {}}
	_append_ledger(state, "corvee_lock_year", clock, {"year": year, "locked": locked.duplicate(true)})
	return {"ok": true, "code": "OK", "message": "", "error": "", "replayed": false, "locked": locked}


# ---- 3.9 corvee_caps ----

static func corvee_caps(state: Dictionary, params: Dictionary, region: String, year: int, month: int) -> Dictionary:
	var ams: Dictionary = state["corvee"]["adult_males_year_start"]
	var per_region: Dictionary = ams.get(str(year), {})
	if not per_region.has(region):
		return _fail("W4_CORVEE_NOT_ELIGIBLE", "该年该城未锁定丁男")
	var adult := int(per_region[region])
	var policy: Dictionary = state["policy"]
	var annual_base := adult * int(policy["corvee_days_per_adult_male"])
	var monthly_base := adult * int(policy["corvee_month_cap_days"])
	var bp := int(state["distress"]["corvee_bp"])
	var annual_cap := _floor_div(annual_base * bp, 10000)
	var monthly_cap := _floor_div(monthly_base * bp, 10000)
	var usage: Dictionary = (state["corvee"]["usage"] as Dictionary).get(str(year), {}).get(region, {})
	var used_year := int(usage.get("used_year", 0))
	var used_month := int(usage.get("used_month_by_month", {}).get(str(month), 0))
	var remaining_year := maxi(0, annual_cap - used_year)
	var remaining_month := maxi(0, monthly_cap - used_month)
	return {"ok": true, "code": "OK", "message": "", "error": "",
		"adult_males": adult, "annual_base": annual_base, "monthly_base": monthly_base,
		"corvee_bp": bp, "annual_cap": annual_cap, "monthly_cap": monthly_cap,
		"used_year": used_year, "used_month": used_month,
		"remaining_year": remaining_year, "remaining_month": remaining_month}


# ---- 3.10 corvee_consume_for_works ----

static func corvee_consume_for_works(state: Dictionary, params: Dictionary, region: String, requested_days: Variant, work_kind: String, clock: Dictionary, allocate: Callable) -> Dictionary:
	var region_ids := _region_ids_of(state)
	if typeof(region) != TYPE_STRING or not region_ids.has(region):
		return _range_fail("region 必须为合法区域")
	if not _is_int(requested_days) or int(requested_days) <= 0:
		return _range_fail("requested_days 必须为正整数")
	var rd := int(requested_days)
	if typeof(work_kind) != TYPE_STRING or not CORVEE_KINDS.has(work_kind):
		return _payload_fail("work_kind 必须为 road/granary/wall")
	var year := int(clock["year"])
	var month := int(clock["month"])
	var policy: Dictionary = state["policy"]
	if not (policy["corvee_months"] as Array).has(month):
		return _fail("W4_WORKS_SEASON_CLOSED", "农忙月不可请力役")
	var caps := corvee_caps(state, params, region, year, month)
	if not caps.ok:
		return {"ok": false, "code": "W4_CORVEE_NOT_ELIGIBLE", "message": str(caps.message), "error": str(caps.error)}
	var quota := mini(rd, mini(int(caps["remaining_year"]), int(caps["remaining_month"])))
	var granted := 0
	var bridge_id := 0
	var w3_request_id := 0
	if quota > 0:
		var r = allocate.call(region, "w4_corvee", quota, "w4_corvee", 6, false)
		if typeof(r) != TYPE_DICTIONARY or not bool(r.get("ok", false)):
			var code := str(r.get("code", "W4_LABOR_BRIDGE_REJECTED")) if typeof(r) == TYPE_DICTIONARY else "W4_LABOR_BRIDGE_REJECTED"
			var msg := str(r.get("message", r.get("error", ""))) if typeof(r) == TYPE_DICTIONARY else "劳力桥返回非法"
			return _fail(code, msg)
		if not _is_int(r.get("days_granted", null)) or int(r["days_granted"]) < 0 or int(r["days_granted"]) > quota:
			return _fail("W4_LABOR_BRIDGE_REJECTED", "days_granted 必须 0..quota 整数")
		granted = int(r["days_granted"])
		bridge_id = int(r.get("bridge_id", 0))
		w3_request_id = int(r.get("w3_request_id", 0))
	var usage_root: Dictionary = state["corvee"]["usage"]
	if not usage_root.has(str(year)):
		usage_root[str(year)] = {}
	var per_region: Dictionary = usage_root[str(year)]
	if not per_region.has(region):
		per_region[region] = {"used_year": 0, "used_month_by_month": {}}
	var rec: Dictionary = per_region[region]
	rec["used_year"] = int(rec["used_year"]) + granted
	var um: Dictionary = rec["used_month_by_month"]
	um[str(month)] = int(um.get(str(month), 0)) + granted
	var shortfall := rd - granted
	(state["corvee"]["_corvee_requests"] as Array).append({
		"seq": int(state["seq"]) + 1,
		"region_id": region, "work_kind": work_kind, "requested_days": rd,
		"quota_days": quota, "granted_days": granted, "shortfall_days": shortfall,
		"w3_bridge_id": bridge_id, "w3_request_id": w3_request_id,
		"year": year, "month": month, "clock": clock_str(clock),
	})
	_append_ledger(state, "corvee_consume", clock, {
		"region_id": region, "work_kind": work_kind, "requested_days": rd,
		"quota_days": quota, "granted_days": granted, "shortfall_days": shortfall,
		"w3_bridge_id": bridge_id, "w3_request_id": w3_request_id,
	})
	return {"ok": true, "code": "OK", "message": "", "error": "",
		"granted_days": granted, "shortfall_days": shortfall, "quota_days": quota,
		"w3_bridge_id": bridge_id, "w3_request_id": w3_request_id}


# ---- 3.11 on_harvest_yield ----

static func on_harvest_yield(state: Dictionary, params: Dictionary, fact: Variant, ctx: Dictionary) -> Dictionary:
	if typeof(fact) != TYPE_DICTIONARY:
		return _payload_fail("fact 必须为字典")
	var f: Dictionary = fact
	if str(f.get("kind", "")) != "harvest_yield" \
		or str(f.get("output_kind", "")) != "grain" \
		or str(f.get("inventory_posting_status", "")) != "POSTED_W3_04_GRANARY" \
		or not GRAIN_CROP_IDS.has(str(f.get("crop_id", ""))):
		return {"ok": true, "code": "OK", "message": "", "error": "", "skipped": true, "replayed": false}
	var region = f.get("region_id")
	var region_ids := _region_ids_of(state)
	if typeof(region) != TYPE_STRING or not region_ids.has(region):
		return _fail("W4_RENT_BRIDGE_REJECTED", "region_id 非法")
	if not _is_int(f.get("fact_id", null)) or int(f["fact_id"]) < 1:
		return _fail("W4_RENT_BRIDGE_REJECTED", "fact_id 必须为 >=1 整数")
	var fid := int(f["fact_id"])
	var fid_s := str(fid)
	var rent_settled: Dictionary = state["rent_settled"]
	if rent_settled.has(fid_s):
		return {"ok": true, "code": "OK", "message": "", "error": "", "replayed": true, "skipped": false,
			"record": (rent_settled[fid_s] as Dictionary).duplicate(true)}
	if not _is_nonneg_int(f.get("general_stored_he", null)):
		return _fail("W4_RENT_BRIDGE_REJECTED", "general_stored_he 必须非负整数")
	var general_stored := int(f["general_stored_he"])
	var bp := int(state["policy"]["land_rent_bp"])
	var rent_due := _floor_div(general_stored * bp, 10000)
	var gen_avail := mini(rent_due, int(ctx["general_available_he"]))
	var cap_avail := maxi(0, effective_treasury_grain_capacity_he(state, params) - int(state["treasury_grain_he"]))
	var after_general := mini(rent_due, gen_avail)
	var rent_paid := mini(after_general, cap_avail)
	var general_shortfall := rent_due - after_general
	var capacity_shortfall := after_general - rent_paid
	var shortfall := rent_due - rent_paid
	var w3_general_fact_id := 0
	var bridge_id := 0
	if rent_paid > 0:
		var r = ctx["withdraw"].call(region, rent_paid, fid)
		if typeof(r) != TYPE_DICTIONARY or not bool(r.get("ok", false)):
			var code := str(r.get("code", "W4_RENT_BRIDGE_REJECTED")) if typeof(r) == TYPE_DICTIONARY else "W4_RENT_BRIDGE_REJECTED"
			var msg := str(r.get("message", r.get("error", ""))) if typeof(r) == TYPE_DICTIONARY else "withdraw 返回非法"
			return _fail("W4_RENT_BRIDGE_REJECTED", msg)
		if not _is_int(r.get("amount_he", null)) or int(r["amount_he"]) != rent_paid:
			return _fail("W4_RENT_BRIDGE_REJECTED", "amount_he 与 rent_paid 不符")
		if not _is_int(r.get("rent_fact_id", null)) or int(r["rent_fact_id"]) != fid:
			return _fail("W4_RENT_BRIDGE_REJECTED", "rent_fact_id 与 fid 不符")
		if not _is_int(r.get("w3_general_fact_id", null)) or int(r["w3_general_fact_id"]) < 1:
			return _fail("W4_RENT_BRIDGE_REJECTED", "w3_general_fact_id 必须 >=1")
		if not _is_int(r.get("bridge_id", null)) or int(r["bridge_id"]) < 1:
			return _fail("W4_RENT_BRIDGE_REJECTED", "bridge_id 必须 >=1")
		w3_general_fact_id = int(r["w3_general_fact_id"])
		bridge_id = int(r["bridge_id"])
	state["treasury_grain_he"] = int(state["treasury_grain_he"]) + rent_paid
	var crop := str(f.get("crop_id", ""))
	var record := {
		"region_id": region, "crop_id": crop, "general_stored_he": general_stored,
		"rent_due_he": rent_due, "rent_paid_he": rent_paid,
		"general_shortfall_he": general_shortfall, "capacity_shortfall_he": capacity_shortfall,
		"shortfall_he": shortfall, "rent_year": int(ctx["rent_year"]),
		"clock": clock_str(ctx["clock"]), "w3_general_fact_id": w3_general_fact_id, "bridge_id": bridge_id,
	}
	state["rent_settled"][fid_s] = record
	_append_ledger(state, "rent_settled", ctx["clock"], {
		"w3_rent_fact_id": fid, "region_id": region, "crop_id": crop,
		"rent_due_he": rent_due, "rent_paid_he": rent_paid, "shortfall_he": shortfall,
	})
	return {"ok": true, "code": "OK", "message": "", "error": "", "replayed": false, "skipped": false,
		"record": record.duplicate(true)}


# ---- 3.12 fiscal_view ----

static func fiscal_view(state: Dictionary, params: Dictionary, region_ids: Array, clock: Dictionary, ledger_limit: int = 20) -> Dictionary:
	var current_month := ym_key(int(clock["year"]), int(clock["month"]))
	var ledger: Array = state["ledger"]
	var last: Array = []
	var n := int(ledger.size())
	var start := maxi(0, n - ledger_limit)
	for i in range(start, n):
		last.append((ledger[i] as Dictionary).duplicate(true))
	return {
		"ok": true, "code": "OK", "message": "", "error": "",
		"policy": (state["policy"] as Dictionary).duplicate(true),
		"treasury_grain_he": int(state["treasury_grain_he"]),
		"treasury_cash_qian": int(state["treasury_cash_qian"]),
		"private_cash_qian_by_region": (state["private_cash_qian_by_region"] as Dictionary).duplicate(true),
		"cash_fee_sink_qian": int(state["cash_fee_sink_qian"]),
		"external_sector_cash_qian": int(state["external_sector_cash_qian"]),
		"tax_arrears_cash": (state["tax_arrears_cash"] as Dictionary).duplicate(true),
		"corvee_adult_males_year_start": ((state["corvee"]["adult_males_year_start"] as Dictionary).get(str(int(clock["year"])), {}) as Dictionary).duplicate(true),
		"corvee_usage": ((state["corvee"]["usage"] as Dictionary).get(str(int(clock["year"])), {}) as Dictionary).duplicate(true),
		"distress": (state["distress"] as Dictionary).duplicate(true),
		"current_month": current_month,
		"monthly_poll": ((state["monthly_poll"] as Dictionary).get(current_month, {}) as Dictionary).duplicate(true),
		"last_ledger_entries": last,
		"ledger_count": n,
		"rent_settled_count": (state["rent_settled"] as Dictionary).size(),
	}


# ---- 内部通用 ----

static func _region_ids_of(state: Dictionary) -> Array:
	return (state["private_cash_qian_by_region"] as Dictionary).keys()


static func _has_deferral_for_source(state: Dictionary, region: String, ym: String) -> bool:
	for due_ym in (state["deferrals"] as Dictionary):
		var per_region: Dictionary = state["deferrals"][due_ym]
		if not per_region.has(region):
			continue
		var lst: Array = per_region[region].get("poll_household", [])
		for entry in lst:
			if str(entry.get("source_month", "")) == ym:
				return true
	return false
