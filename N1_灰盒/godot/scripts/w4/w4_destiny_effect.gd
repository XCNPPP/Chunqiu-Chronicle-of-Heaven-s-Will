extends RefCounted
## W4 天意扩展（S07）：天意岁末成长修正对财政容器的确定性、守恒机械改动入口。
## 经 W4Session.w4_ext("destiny", kind, args) 调用，写入 journal（op=w4_ext）以便 from_snapshot_w4 逐条重演。
## 不改任何 W3/W4 冻结公式：只把「本年累计征收损耗池 cash_fee_sink_qian」（已被 W4 实际扣除、属国库口径的成本池）
## 按天意加成率划转回补——国库（treasury_cash_qian）与民户（private_cash_qian_by_region）。
## 守恒：cash_fee_sink_qian 减少额 == treasury_cash_qian 增加额 + private_cash_qian_by_region 增加额；
## 不变量：treasury / sink / private 各值均保持非负整数；FiscalV1.validate_container 由 w4_ext 在成功后校验。
## 全部策略数值（各方向加成 bp、受益方）由调用方（n1_destiny_state）在 args 中给全；本脚本不读模块状态、不做策略判断。
##
## 支持 kind：
##  - growth_apply : args {year:int, parts:[{direction:String, bp:int(0..2000), recipient:"treasury"|"private"}]}
##      对每个 part：requested = floor(sink_before * bp / 10000)；实际划转 amt = min(requested, 剩余 sink)。
##      recipient=="treasury" → treasury_cash_qian += amt；
##      recipient=="private"  → 按 region_id 升序均分（余数给靠前区域）private_cash_qian_by_region[rid] += share。
##      sink 扣减 amt。写财政账本条目 kind="destiny_growth_apply"，返回划转明细。

const FiscalV1 = preload("res://godot/scripts/economy/fiscal_v1.gd")

const MAX_BP := 2000
const KINDS: Array = ["growth_apply"]


func _init() -> void:
	pass


func apply_ext(w4_session, kind: String, args: Dictionary) -> Dictionary:
	if typeof(args) != TYPE_DICTIONARY:
		return {"ok": false, "code": "W4_DESTINY_EXT_BAD_ARGS", "message": "args 必须为 Dictionary"}
	match kind:
		"growth_apply":
			return _growth_apply(w4_session, args)
		_:
			return {"ok": false, "code": "W4_DESTINY_EXT_UNKNOWN_KIND", "message": "天意扩展未知 kind: " + kind}


## 岁末成长划转：征收损耗池 → 国库 / 民户（守恒）。先整体校验再落账，任何非法参数不产生任何改动。
func _growth_apply(w4_session, args: Dictionary) -> Dictionary:
	var state: Dictionary = w4_session._fiscal()
	var clock: Dictionary = w4_session.clock_snapshot()
	var year := int(args.get("year", 0))
	var parts_v: Variant = args.get("parts", null)
	if typeof(parts_v) != TYPE_ARRAY:
		return {"ok": false, "code": "W4_DESTINY_EXT_BAD_ARGS", "message": "parts 必须为数组"}
	var parts: Array = parts_v as Array
	# ---- 1) 校验（不写任何状态） ----
	var clean: Array = []
	for p in parts:
		if typeof(p) != TYPE_DICTIONARY:
			return {"ok": false, "code": "W4_DESTINY_EXT_BAD_ARGS", "message": "parts 元素必须为字典"}
		var pd: Dictionary = p
		var direction := str(pd.get("direction", ""))
		if direction == "":
			return {"ok": false, "code": "W4_DESTINY_EXT_BAD_ARGS", "message": "part.direction 不能为空"}
		var bp_v: Variant = pd.get("bp", null)
		if typeof(bp_v) != TYPE_INT and typeof(bp_v) != TYPE_FLOAT:
			return {"ok": false, "code": "W4_DESTINY_EXT_BAD_ARGS", "message": "part.bp 必须为整数"}
		var bp := int(bp_v)
		if float(bp_v) != float(bp) or bp < 0 or bp > MAX_BP:
			return {"ok": false, "code": "W4_DESTINY_EXT_BAD_BP", "message": "part.bp 必须为 0..%d 的整数" % MAX_BP}
		var recipient := str(pd.get("recipient", ""))
		if recipient != "treasury" and recipient != "private":
			return {"ok": false, "code": "W4_DESTINY_EXT_BAD_RECIPIENT", "message": "part.recipient 必须为 treasury 或 private"}
		clean.append({"direction": direction, "bp": bp, "recipient": recipient})
	# ---- 2) 计算并落账 ----
	var sink_before := int(state["cash_fee_sink_qian"])
	var remaining := sink_before
	var results: Array = []
	var total := 0
	var region_ids: Array = (state["private_cash_qian_by_region"] as Dictionary).keys()
	region_ids.sort()
	for part in clean:
		var direction := str(part["direction"])
		var bp := int(part["bp"])
		var recipient := str(part["recipient"])
		var requested := 0
		if bp > 0 and sink_before > 0:
			requested = (sink_before * bp) / 10000
		var amt := mini(requested, remaining)
		if amt < 0:
			amt = 0
		var actual_recipient := recipient
		if amt > 0:
			if recipient == "treasury":
				state["treasury_cash_qian"] = int(state["treasury_cash_qian"]) + amt
			else:
				if region_ids.is_empty():
					# 极端：无区域时退化入国库（仍守恒）
					state["treasury_cash_qian"] = int(state["treasury_cash_qian"]) + amt
					actual_recipient = "treasury"
				else:
					var pc: Dictionary = state["private_cash_qian_by_region"]
					var n: int = region_ids.size()
					var base: int = amt / n
					var rem: int = amt % n
					for i in range(n):
						var rid: String = str(region_ids[i])
						var share: int = base + (1 if i < rem else 0)
						pc[rid] = int(pc[rid]) + share
			remaining -= amt
			total += amt
		results.append({
			"direction": direction,
			"bp": bp,
			"recipient": actual_recipient,
			"requested_qian": requested,
			"amount_qian": amt,
			"capped": amt < requested,
		})
	state["cash_fee_sink_qian"] = remaining
	# ---- 3) 财政账本 ----
	if total > 0 or parts.size() > 0:
		_append_ledger(state, "destiny_growth_apply", clock, {
			"year": year,
			"sink_before": sink_before,
			"sink_after": remaining,
			"total_qian": total,
			"parts": results.duplicate(true),
		})
	return {
		"ok": true,
		"code": "OK",
		"message": "",
		"year": year,
		"total_qian": total,
		"sink_before": sink_before,
		"sink_after": remaining,
		"parts": results,
	}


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
