extends RefCounted
## N1 离线规则脑（N1 收口 M1 / S04）：纯确定性规则，无模型、无网络、无随机数、无墙钟。
## 分工：本类只读事实（session.read_model 只读视图的深拷贝）并按固定策略生成 intent；
## 一切变更意图只经 gateway.submit(ACTOR, request) 提交，由网关/规则层裁决；
## 本类不持有任何规则状态、不直接写任何规则值、不调用规则内部函数。
## 决策时点：时钟 month ∈ {1, 4, 7, 10} 且 day == 1（在每日推进之前调用 on_day）。
## 策略（全部由真实事实驱动，上限 YEAR_MAX_INTENTS 次提交 / 年）：
##   1) 岁首（1 月 1 日）税政：若 国库现金 * 10 < 民间现金合计 * 3（国库相对偏薄）且现行税政尚未处于加压档，
##      则提交 tax_policy_set：poll_per_adult_qian=2、household_qian=8。
##   2) 季首（4/7/10 月 1 日）减免：若规则层已宣告 distress.active（上月实征比例跌破阈值），
##      对私库现金最薄的地区（并列取 region_id 升序最小者）提交当月 tax_waiver_apply：
##      tax_type=poll_household、waive_bp=3000。
##   3) 秋末（10 月 1 日）递延：若粮仓总库存 * 10000 < 总仓容 * 5180（跌破仓容 51.80%），
##      对同一地区提交 tax_defer_apply：month=12、defer_months=1。
##      规则限定 month + defer_months <= 12，故该边界申请会被规则层以 W4_DEFER_TARGET_INVALID 拒绝；
##      这是真实规则裁决（拒绝回执留痕、系统继续），不是脑伪造的拒绝。
## request_id / client_key 统一为 offline:<seed>:<year>:m<month>_<tag>（tag ∈ policy/waiver/defer），
## 只含 [A-Za-z0-9_.:-]，确定性可复现；策略保证同一次运行内 request_id 不重复
## （每月 tag 带月份），不产生意外幂等重放。

const ACTOR := "offline"
const READ_SECTIONS: Array = ["meta", "clock", "headline", "granary", "finance"]
const YEAR_MAX_INTENTS := 4
const DECISION_MONTHS: Array = [1, 4, 7, 10]
const WAIVER_MONTHS: Array = [4, 7, 10]
const DEFER_MONTH := 10
const WAIVER_BP := 3000
const TAX_TYPE := "poll_household"
const DEFER_TARGET_MONTH := 12
const DEFER_MONTHS := 1
const STRESS_POLL_PER_ADULT := 2
const STRESS_HOUSEHOLD := 8
const POLICY_TREASURY_FACTOR := 10
const POLICY_PRIVATE_FACTOR := 3
const GRANARY_STRESS_NUM := 5180
const GRANARY_STRESS_DEN := 10000

## 本次运行内已提交过的 request_id（仅用于避免同一运行内重复提交；不是规则状态）。
var _submitted_request_ids: Dictionary = {}
## 每年已提交次数（key = str(clock.year)）。
var _year_counts: Dictionary = {}


## 每日推进之前调用：只读检查当天是否决策日；是则按策略生成 intent 并逐个经 gateway.submit 提交。
## 返回 {decision: bool, date: {year, month, day, days_elapsed}, submitted: [回执深拷贝], skipped: [...]}。
func on_day(session, gateway) -> Dictionary:
	var out: Dictionary = {"decision": false, "date": {}, "submitted": [], "skipped": []}
	if session == null or gateway == null:
		return out
	var rm: Dictionary = session.read_model(READ_SECTIONS)
	var clock: Dictionary = rm.get("clock", {})
	var month: int = int(clock.get("month", 0))
	var day: int = int(clock.get("day", 0))
	var year: int = int(clock.get("year", 0))
	out["date"] = {
		"year": year,
		"month": month,
		"day": day,
		"days_elapsed": int(clock.get("days_elapsed", 0)),
	}
	if day != 1 or not DECISION_MONTHS.has(month):
		return out
	out["decision"] = true
	var ykey: String = str(year)
	var used: int = int(_year_counts.get(ykey, 0))
	var requests: Array = build_requests(rm, used)
	for req in requests:
		var rid: String = str(req.get("request_id", ""))
		if _submitted_request_ids.has(rid):
			out["skipped"].append({"request_id": rid, "reason": "already_submitted_in_run"})
			continue
		if used >= YEAR_MAX_INTENTS:
			out["skipped"].append({"request_id": rid, "reason": "year_cap_reached"})
			continue
		var receipt: Variant = gateway.submit(ACTOR, req)
		_submitted_request_ids[rid] = true
		used += 1
		_year_counts[ykey] = used
		if typeof(receipt) == TYPE_DICTIONARY:
			out["submitted"].append((receipt as Dictionary).duplicate(true))
	return out


## 纯策略函数：根据只读模型（read_model 输出）产出待提交的 intent 信封列表。
## 不产生任何副作用；used_this_year 为当年已提交次数（用于年度预算上限）。
static func build_requests(rm: Dictionary, used_this_year: int = 0) -> Array:
	var requests: Array = []
	var clock: Dictionary = rm.get("clock", {})
	var month: int = int(clock.get("month", 0))
	var day: int = int(clock.get("day", 0))
	var year: int = int(clock.get("year", 0))
	if day != 1 or not DECISION_MONTHS.has(month):
		return requests
	var meta: Dictionary = rm.get("meta", {})
	var seed: int = int(meta.get("seed", 0))
	var headline: Dictionary = rm.get("headline", {})
	var granary: Dictionary = rm.get("granary", {})
	var finance: Dictionary = rm.get("finance", {})
	var fiscal: Dictionary = finance.get("fiscal", {})
	var policy: Dictionary = fiscal.get("policy", {})
	var distress: Dictionary = fiscal.get("distress", {})
	var cash_by_region: Dictionary = fiscal.get("private_cash_qian_by_region", {})
	var remaining: int = YEAR_MAX_INTENTS - used_this_year

	# 1) 岁首税政：国库现金相对民间现金偏薄 → 提高口赋 / 户赋（已处于加压档则不重复提交）。
	if month == 1 and remaining > 0:
		var treasury: int = int(headline.get("treasury_cash_qian", 0))
		var private_total: int = int(headline.get("private_cash_qian_total", 0))
		var already_stressed: bool = int(policy.get("poll_per_adult_qian", 0)) == STRESS_POLL_PER_ADULT \
			and int(policy.get("household_qian", 0)) == STRESS_HOUSEHOLD
		if not already_stressed and treasury * POLICY_TREASURY_FACTOR < private_total * POLICY_PRIVATE_FACTOR:
			var rid: String = _rid(seed, year, month, "policy")
			requests.append({
				"request_id": rid,
				"kind": "tax_policy_set",
				"payload": {
					"client_key": rid,
					"poll_per_adult_qian": STRESS_POLL_PER_ADULT,
					"household_qian": STRESS_HOUSEHOLD,
				},
			})
			remaining -= 1

	# 2) 季首减免：规则层已宣告 distress.active → 为当月口赋 / 户赋申请边界减免（waive_bp=3000）。
	if WAIVER_MONTHS.has(month) and bool(distress.get("active", false)) and remaining > 0:
		var wregion: String = _thinnest_cash_region(cash_by_region)
		if wregion != "":
			var rid: String = _rid(seed, year, month, "waiver")
			requests.append({
				"request_id": rid,
				"kind": "tax_waiver_apply",
				"payload": {
					"client_key": rid,
					"region": wregion,
					"tax_type": TAX_TYPE,
					"year": year,
					"month": month,
					"waive_bp": WAIVER_BP,
				},
			})
			remaining -= 1

	# 3) 秋末递延：粮仓库存跌破仓容 51.80% → 为 12 月口赋 / 户赋申请 1 个月递延（边界申请，由规则层裁决）。
	if month == DEFER_MONTH and remaining > 0 and _granary_stressed(granary):
		var dregion: String = _thinnest_cash_region(cash_by_region)
		if dregion != "":
			var rid: String = _rid(seed, year, month, "defer")
			requests.append({
				"request_id": rid,
				"kind": "tax_defer_apply",
				"payload": {
					"client_key": rid,
					"region": dregion,
					"tax_type": TAX_TYPE,
					"year": year,
					"month": DEFER_TARGET_MONTH,
					"defer_months": DEFER_MONTHS,
				},
			})
			remaining -= 1

	return requests


## 确定性 request_id / client_key：offline:<seed>:<year>:m<month>_<tag>。
static func _rid(seed: int, year: int, month: int, tag: String) -> String:
	return "offline:%d:%d:m%d_%s" % [seed, year, month, tag]


## 私库现金最薄的地区；并列时取 region_id 升序最小者（确定性）。
static func _thinnest_cash_region(cash_by_region: Dictionary) -> String:
	var best_region: String = ""
	var best_cash: int = 0
	var keys: Array = cash_by_region.keys()
	keys.sort()
	for k in keys:
		var rid: String = str(k)
		var cash: int = int(cash_by_region[k])
		if best_region == "" or cash < best_cash:
			best_region = rid
			best_cash = cash
	return best_region


## 粮仓压力：总库存 / 总仓容 低于 GRANARY_STRESS_NUM / GRANARY_STRESS_DEN。
static func _granary_stressed(granary: Dictionary) -> bool:
	var total_stock: int = int(granary.get("total_stock", 0))
	var capacity: int = 0
	for r in granary.get("regions", []):
		if typeof(r) == TYPE_DICTIONARY:
			capacity += int((r as Dictionary).get("capacity", 0))
	if capacity <= 0:
		return false
	return total_stock * GRANARY_STRESS_DEN < capacity * GRANARY_STRESS_NUM
