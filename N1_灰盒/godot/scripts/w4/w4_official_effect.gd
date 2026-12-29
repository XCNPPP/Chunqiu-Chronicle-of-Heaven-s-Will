extends RefCounted
## W4 官员扩展（S05）：官员系统对财政容器的确定性机械改动入口。
## 经 W4Session.w4_ext("officials", kind, args) 调用，写入 journal 以便 from_snapshot_w4 逐条重演。
## 只做纯机械划转，保持 FiscalV1.validate_container 全不变量；策略数值（执行系数、目标实征、截留额）
## 一律由调用方（w5_min_session）在 args 给全，本脚本不读模块状态、不做策略判断。
##
## 支持 kind：
##  - tax_exec_adjust : args {year, month, adjustments: [{region_id, target_gross_qian}]}
##      把各 region 本期实征降到 target_gross（仅降不升）；差额 delta 退补民户现金、国库同额减、
##      欠项（tax_arrears_cash）同额增；行内 gross/unpaid/net 同步修正，守恒。
##  - misappropriate   : args {siphon_qian, official_id, year, month}
##      国库 → external_sector_cash_qian（官囊/吏弊损失），截留额取 min(请求额, 国库现金)。

const FiscalV1 = preload("res://godot/scripts/economy/fiscal_v1.gd")


func _init() -> void:
	pass


func apply_ext(w4_session, kind: String, args: Dictionary) -> Dictionary:
	if typeof(args) != TYPE_DICTIONARY:
		return {"ok": false, "code": "W5_EXT_BAD_ARGS", "message": "args 必须为 Dictionary"}
	match kind:
		"tax_exec_adjust":
			return _tax_exec_adjust(w4_session, args)
		"misappropriate":
			return _misappropriate(w4_session, args)
		_:
			return {"ok": false, "code": "W5_EXT_UNKNOWN_KIND", "message": "官员扩展未知 kind: " + kind}


## 税赋执行落地调整：仅降不升；delta = 现 gross − target_gross（>0 才改）。
## 守恒：private_cash +delta，treasury −delta，arrears +delta（欠项为应收，非现金）；fee 不变。
func _tax_exec_adjust(w4_session, args: Dictionary) -> Dictionary:
	var state: Dictionary = w4_session._fiscal()
	var clock: Dictionary = w4_session.clock_snapshot()
	var year := int(args.get("year", 0))
	var month := int(args.get("month", 0))
	var adjustments: Array = args.get("adjustments", [])
	if adjustments.is_empty():
		return {"ok": true, "code": "OK", "message": "无调整", "regions_changed": 0, "total_delta_qian": 0}
	var ym := FiscalV1.ym_key(year, month)
	var poll: Dictionary = state.get("monthly_poll", {})
	var month_map: Dictionary = poll.get(ym, {})
	if month_map.is_empty():
		return {"ok": false, "code": "W5_EXT_NO_POLL", "message": "财政容器无该月税行: " + ym}
	var regions_changed := 0
	var total_delta := 0
	for adj in adjustments:
		if typeof(adj) != TYPE_DICTIONARY:
			continue
		var rid := str((adj as Dictionary).get("region_id", ""))
		var target := int((adj as Dictionary).get("target_gross_qian", 0))
		if rid == "" or not month_map.has(rid):
			continue
		var row: Dictionary = month_map[rid]
		var cur := int(row["gross_paid_qian"])
		var delta := cur - target
		if delta <= 0:
			continue
		# 差额由国库净入库承担，不得使 net_treasury_qian 变负（fee 已作为征收成本固化，不再回退）。
		delta = mini(delta, int(row["net_treasury_qian"]))
		if delta <= 0:
			continue
		row["gross_paid_qian"] = cur - delta
		row["unpaid_qian"] = int(row["unpaid_qian"]) + delta
		row["net_treasury_qian"] = int(row["net_treasury_qian"]) - delta
		var pc: Dictionary = state["private_cash_qian_by_region"]
		pc[rid] = int(pc[rid]) + delta
		state["treasury_cash_qian"] = int(state["treasury_cash_qian"]) - delta
		var ar: Dictionary = state["tax_arrears_cash"]
		ar[rid] = int(ar[rid]) + delta
		regions_changed += 1
		total_delta += delta
	_append_ledger(state, "official_tax_exec_adjust", clock, {"ym": ym, "regions_changed": regions_changed, "total_delta_qian": total_delta})
	return {"ok": true, "code": "OK", "message": "", "regions_changed": regions_changed, "total_delta_qian": total_delta}


## 贪墨截留：国库 → 官囊/吏弊损失（external_sector_cash_qian）；截留额取 min(请求额, 国库现金)。
func _misappropriate(w4_session, args: Dictionary) -> Dictionary:
	var state: Dictionary = w4_session._fiscal()
	var clock: Dictionary = w4_session.clock_snapshot()
	var official_id := str(args.get("official_id", ""))
	var siphon := int(args.get("siphon_qian", 0))
	if siphon <= 0:
		return {"ok": true, "code": "OK", "message": "无截留", "siphon_qian": 0, "official_id": official_id}
	var treasury := int(state["treasury_cash_qian"])
	var actual := mini(siphon, treasury)
	if actual <= 0:
		return {"ok": true, "code": "OK", "message": "国库无现金可截留", "siphon_qian": 0, "official_id": official_id}
	state["treasury_cash_qian"] = treasury - actual
	state["external_sector_cash_qian"] = int(state["external_sector_cash_qian"]) + actual
	_append_ledger(state, "official_misappropriate", clock, {"official_id": official_id, "siphon_qian": actual, "loss_account": "official_misappropriation"})
	return {"ok": true, "code": "OK", "message": "", "siphon_qian": actual, "official_id": official_id}


## 财政账本追加（复刻 FiscalV1._append_ledger 的机械逻辑；FiscalV1 该函数为私有，不能在外部调用）。
static func _append_ledger(state: Dictionary, kind: String, clock: Dictionary, detail: Dictionary) -> Dictionary:
	var seq := int(state["seq"]) + 1
	var entry := {
		"seq": seq,
		"kind": kind,
		"clock": FiscalV1.clock_str(clock),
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
