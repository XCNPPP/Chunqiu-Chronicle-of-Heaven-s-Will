extends "res://godot/scripts/ui/pages/page_base.gd"
## S03 粮仓 / 田亩：只读展示真实 N1ReadModel.granary（W3 仓储账本经 granary_read_view 投影）。
## 页面不持有会话对象、不调用 gateway、不写规则；未提供字段保留字段位并标注缺口原因，不凭空推算。


func _n1() -> Dictionary:
	var v: Variant = shell_context.get("n1", {})
	return (v as Dictionary) if v is Dictionary else {}


func _line(r: Dictionary) -> String:
	var text: String = "%s ｜ 来源 %s" % [str(r.get("value", "未提供")), str(r.get("field", "未提供"))]
	var note: String = str(r.get("note", ""))
	if not note.is_empty():
		text += " ｜ " + note
	return text


func _rows(parent: VBoxContainer, rows: Array, left_width: float = 200.0) -> void:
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


func _rebuild_page() -> void:
	var col: VBoxContainer = _begin_scroll_page()
	add_page_header(col, "N1 收口 · 粮仓 / 田亩（只读）")
	var n1: Dictionary = _n1()
	var pages: Dictionary = (n1.get("pages", {}) as Dictionary) if (n1.get("pages") is Dictionary) else {}
	var gp: Dictionary = (pages.get("granary", {}) as Dictionary) if (pages.get("granary") is Dictionary) else {}
	var ok: bool = bool(n1.get("ok", false)) and bool(gp.get("ok", false))

	if not ok:
		var reason: String = str(gp.get("reason", n1.get("reason", "未注入 N1 会话（N1ReadModel 不可用）")))
		add_placeholder_ribbon(col, "粮仓 / 田亩 · 字段缺口占位（W3）· 未接 / 不可用：%s" % reason)
		var down: VBoxContainer = add_card(col, "真实粮仓数据不可用（未接）", "页面只接收 game_shell 注入的只读投影（shell_context.n1）。")
		down.name = "GranaryUnavailable"
		add_row(down, "原因", reason, UI.C_WARN, 150.0)
		add_row(down, "数据来源", "N1ReadModel.granary 不可用（会话未注入或读取失败）", UI.C_TEXT, 150.0)
		add_row(down, "处理", "保持只读，不伪造 0；会话恢复后由 game_shell 刷新投影", UI.C_TEXT, 150.0)
		var placeholder: VBoxContainer = add_card(col, "粮仓与田亩占位结构", "以下为 W3/W4 将接入的字段位；未接入前不展示编造数值。")
		placeholder.name = "GranaryPlaceholder"
		add_row(placeholder, "库存与仓容", "未接 / 不可用（占位）", UI.C_DIM, 150.0)
		add_row(placeholder, "田亩与地力", "未接（W3 田亩读数，占位）", UI.C_DIM, 150.0)
		add_row(placeholder, "作物与口粮", "未接（W3 消费字段，占位）", UI.C_DIM, 150.0)
		add_row(placeholder, "水利与岁修", "未接（W3 水利字段，占位）", UI.C_DIM, 150.0)
		add_row(placeholder, "损耗与陈粮", "未接（W3 损耗字段，占位）", UI.C_DIM, 150.0)
		add_row(placeholder, "种粮/赈济/军粮", "未接（W3/W4 分账字段，占位）", UI.C_DIM, 150.0)
		add_note(col, "只读边界：不出现征收、开仓、调配或任何治理按钮；不读 W2 演示夹具假值。")
		return

	add_placeholder_ribbon(col, "粮仓 / 田亩 · 真实规则（W3 仓储账本，经 W4 granary_read_view 投影）· 字段缺口占位：未提供字段保留字段位并标注原因")
	_rows(_named(add_card(col, "仓储总览（N1ReadModel.granary）", "总库存/分区数值来自 W3 仓储账本；页面汇总与派生比率已逐项标注为非规则字段。"), "GranarySummary"), (gp.get("summary", []) as Array) if (gp.get("summary") is Array) else [])

	var regions: Array = (gp.get("regions", []) as Array) if (gp.get("regions") is Array) else []
	if regions.is_empty():
		var none_card: VBoxContainer = add_card(col, "分地区仓储明细", "N1ReadModel.granary.regions 为空。")
		none_card.name = "GranaryRegions"
		add_row(none_card, "分区", "未提供（无区域行）", UI.C_WARN, 150.0)
	for raw in regions:
		if raw is Dictionary:
			var rv: Dictionary = raw as Dictionary
			var card: VBoxContainer = add_card(col, "粮仓分区 · %s（%s）" % [str(rv.get("name", "")), str(rv.get("region_id", ""))], "读数来自 N1ReadModel.granary.regions[%s]。" % str(rv.get("region_id", "")))
			card.name = "GranaryRegion_" + str(rv.get("region_id", ""))
			_rows(card, (rv.get("rows", []) as Array) if (rv.get("rows") is Array) else [])

	_rows(_named(add_card(col, "本年变动 / 主要去向（真实字段 + 缺口占位）", "只显示 W3 只读视图真实暴露的字段；产出入库/口粮/种子/军粮/赈济分项流水未暴露，保留字段位、不凭空计算。"), "GranaryFlows"), (gp.get("flows", []) as Array) if (gp.get("flows") is Array) else [])
	_rows(_named(add_card(col, "人口 / 消费摘要（W4-01 当月评定 + W3 缺口）", "户数/成年男来自 W4-01 monthly_poll（来源 W3 人口）；人均口粮/消费与田亩地力字段位保留。"), "GranaryPeople"), (gp.get("people", []) as Array) if (gp.get("people") is Array) else [])

	add_note(col, "字段缺口：" + "；".join(_str_array(gp.get("gaps"))))
	add_note(col, "数据来源路径：N1ReadModel.granary（W3 仓储账本只读投影）；页面不调用 gateway、不写规则状态、不读 W2 演示夹具假值。")


func _named(card: VBoxContainer, node_name: String) -> VBoxContainer:
	card.name = node_name
	return card


func _str_array(v: Variant) -> Array:
	var out: Array = []
	if v is Array:
		for item in v as Array:
			out.append(str(item))
	return out
