extends "res://godot/scripts/ui/pages/page_base.gd"
## S03 财政：只读展示真实 N1ReadModel.finance.fiscal（W4-01 赋役视图）与 finance.w4_report。
## 页面不持有会话对象、不调用 gateway、不写规则；W4-01 未提供的细项保留字段位并标注「未提供」，不编造。


func _n1() -> Dictionary:
	var v: Variant = shell_context.get("n1", {})
	return (v as Dictionary) if v is Dictionary else {}


func _line(r: Dictionary) -> String:
	var text: String = "%s ｜ 来源 %s" % [str(r.get("value", "未提供")), str(r.get("field", "未提供"))]
	var note: String = str(r.get("note", ""))
	if not note.is_empty():
		text += " ｜ " + note
	return text


func _rows(parent: VBoxContainer, rows: Array, left_width: float = 230.0) -> void:
	if rows.is_empty():
		add_row(parent, "记录", "暂无（字段为空或未提供）", UI.C_DIM, left_width)
		return
	for raw in rows:
		if raw is Dictionary:
			var r: Dictionary = raw as Dictionary
			var shown_value: String = str(r.get("value", "未提供"))
			var color: Color = UI.C_TEXT
			if shown_value.contains("未提供") or shown_value.contains("未接") or shown_value.contains("不可用"):
				color = UI.C_WARN
			add_row(parent, str(r.get("label", "项目")), _line(r), color, left_width)


func _named(card: VBoxContainer, node_name: String) -> VBoxContainer:
	card.name = node_name
	return card


func _rebuild_page() -> void:
	var col: VBoxContainer = _begin_scroll_page()
	add_page_header(col, "N1 收口 · 财政 · W4-01 赋役（只读）")
	var n1: Dictionary = _n1()
	var pages: Dictionary = (n1.get("pages", {}) as Dictionary) if (n1.get("pages") is Dictionary) else {}
	var fp: Dictionary = (pages.get("finance", {}) as Dictionary) if (pages.get("finance") is Dictionary) else {}
	var ok: bool = bool(n1.get("ok", false)) and bool(fp.get("ok", false))

	if not ok:
		var reason: String = str(fp.get("reason", n1.get("reason", "未注入 N1 会话（N1ReadModel 不可用）")))
		add_placeholder_ribbon(col, "财政 · W4 · 字段缺口占位 · 未接 / 不可用：%s" % reason)
		var down: VBoxContainer = add_card(col, "真实财政数据不可用（未接）", "页面只接收 game_shell 注入的只读投影（shell_context.n1）。")
		down.name = "FinanceUnavailable"
		add_row(down, "原因", reason, UI.C_WARN, 150.0)
		add_row(down, "数据来源", "N1ReadModel.finance.fiscal 不可用（会话未注入或读取失败）", UI.C_TEXT, 150.0)
		add_row(down, "处理", "保持只读，不伪造 0；会话恢复后由 game_shell 刷新投影", UI.C_TEXT, 150.0)
		var placeholder: VBoxContainer = add_card(col, "财政与预算占位结构", "以下为 W4/W5 将接入的字段位；未接入前不展示编造数值。")
		placeholder.name = "FinancePlaceholder"
		add_row(placeholder, "收入结构", "未接 / 不可用（田租 / 口赋 / 户赋 待 W4-01 视图，占位）", UI.C_DIM, 150.0)
		add_row(placeholder, "支出结构", "未接（官俸 / 军费 / 工程 / 祭祀 / 赈济，占位）", UI.C_DIM, 150.0)
		add_row(placeholder, "国库与仓廪", "未接（W3/W4，占位）", UI.C_DIM, 150.0)
		add_row(placeholder, "预算与欠俸", "未接（W4/W5，占位）", UI.C_DIM, 150.0)
		add_row(placeholder, "工料与工程", "未接（W4，占位）", UI.C_DIM, 150.0)
		add_row(placeholder, "物价与市场", "未接（W4，占位）", UI.C_DIM, 150.0)
		add_note(col, "只读边界：无加税、征役、拨款或任何治理操作；不读 W2 演示夹具假值。")
		return

	add_placeholder_ribbon(col, "财政 · 赋役（W4-01）· 字段缺口占位（W4）· 真实规则只读投影：税率/应征/实收/入库/欠项/减免/缓缴逐项标注字段路径")
	_rows(_named(add_card(col, "政策参数（finance.fiscal.policy）", "W4-01 赋役政策参数，逐项标注读取路径。"), "FinancePolicy"), (fp.get("policy", []) as Array) if (fp.get("policy") is Array) else [])
	_rows(_named(add_card(col, "国库与资金（finance.fiscal）", "含 headline 年初至今字段的未提供状态、徭役锁定/使用与 distress；未提供字段保留字段位。"), "FinanceTreasury"), (fp.get("treasury", []) as Array) if (fp.get("treasury") is Array) else [])

	var regions: Array = (fp.get("regions", []) as Array) if (fp.get("regions") is Array) else []
	var zero_count: int = int(fp.get("zero_regions_count", 0))
	var zero_text: String = str(fp.get("zero_regions_text", ""))
	if bool(fp.get("poll_empty", true)) or (regions.is_empty() and zero_count == 0):
		var none_card: VBoxContainer = add_card(col, "本期赋役 · 分地区（fiscal.monthly_poll）", "当月尚未评定（每月 15 日产生评定与征收行）。")
		none_card.name = "FinancePollEmpty"
		add_row(none_card, "分地区赋役", "未提供（monthly_poll 为空：当月尚未评定） ｜ 来源 finance.fiscal.monthly_poll", UI.C_WARN, 230.0)
	else:
		for raw in regions:
			if raw is Dictionary:
				var rv: Dictionary = raw as Dictionary
				var card: VBoxContainer = add_card(col, "本期赋役 · %s（%s）" % [str(rv.get("name", "")), str(rv.get("region_id", ""))], "读数来自 N1ReadModel.finance.fiscal.monthly_poll.%s（当月评定行）。" % str(rv.get("region_id", "")))
				card.name = "FinanceRegion_" + str(rv.get("region_id", ""))
				_rows(card, (rv.get("rows", []) as Array) if (rv.get("rows") is Array) else [])
		if zero_count > 0:
			var zero_card: VBoxContainer = add_card(col, "其余分区（当月评定为 0）", "以下分区在 W4-01 当月评定行中所有金额与户口均为 0（真实字段值，不是未提供）。")
			zero_card.name = "FinanceZeroRegions"
			add_row(zero_card, "%d 区" % zero_count, "%s ｜ 来源 finance.fiscal.monthly_poll[*]（全字段为 0）" % zero_text, UI.C_TEXT, 230.0)

	_rows(_named(add_card(col, "本期合计（页面汇总 monthly_poll）", "合计由当月评定行逐区相加，已标注为页面汇总（非规则字段）；未减少任何规则值。"), "FinanceTotals"), (fp.get("totals", []) as Array) if (fp.get("totals") is Array) else [])

	var ledger_card: VBoxContainer = add_card(col, "本期变化原因（W4-01 账本 last_ledger_entries）", str(fp.get("ledger_note", "账本条目来自 fiscal.last_ledger_entries，不推断因果。")))
	ledger_card.name = "FinanceLedger"
	_rows(ledger_card, (fp.get("ledger", []) as Array) if (fp.get("ledger") is Array) else [], 180.0)

	_rows(_named(add_card(col, "减免 / 缓缴（当月评定字段 + 账本窗口）", "减免/缓缴历史流水未在 fiscal_view 中聚合：字段未提供（W4-01 视图范围外）；仅展示当月评定行字段与 last_ledger_entries 窗口内可见的操作条目，不编造。"), "FinanceWaiver"), (fp.get("waiver", []) as Array) if (fp.get("waiver") is Array) else [])
	_rows(_named(add_card(col, "W4 报表视图（finance.w4_report）", "只读展示 w4_report 元数据（步骤、schema、表哈希、区域数）。"), "FinanceReport"), (fp.get("report", []) as Array) if (fp.get("report") is Array) else [])

	add_note(col, "字段缺口：" + "；".join(_str_array(fp.get("gaps"))))
	add_note(col, "数据来源路径：N1ReadModel.finance.fiscal / finance.w4_report（W4-01 赋役只读投影）；页面不调用 gateway、不写规则状态、不读 W2 演示夹具假值。")


func _str_array(v: Variant) -> Array:
	var out: Array = []
	if v is Array:
		for item in v as Array:
			out.append(str(item))
	return out
