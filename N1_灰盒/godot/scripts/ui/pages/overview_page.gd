extends "res://godot/scripts/ui/pages/page_base.gd"
## W2-04 国势总览只读占位页：指标只取夹具 status_strip 的占位读数；不读规则、不编造数值。



func _metric_color(trend: String) -> Color:
	if trend.contains("上升") or trend.contains("增"):
		return UI.C_GREEN
	if trend.contains("下降") or trend.contains("歉") or trend.contains("减"):
		return UI.C_RED
	return UI.C_DIM


func _rebuild_page() -> void:
	var col: VBoxContainer = _begin_scroll_page()
	add_page_header(col, "只读主界面 · W2-04 骨架")
	add_placeholder_ribbon(col, "占位总览 · 只读外壳；读数来自夹具 status_strip，仅界面占位，不是实际规则结算")

	var strip: Dictionary = page_data.get("status_strip", {}) as Dictionary
	if strip.is_empty():
		strip = shell_context.get("status_strip", {}) as Dictionary
	var metrics: Array = strip.get("metrics", []) as Array

	var columns: HBoxContainer = HBoxContainer.new()
	columns.name = "OverviewColumns"
	columns.add_theme_constant_override("separation", 14)
	col.add_child(columns)

	var left: VBoxContainer = VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 1.20
	columns.add_child(left)
	var readings: VBoxContainer = add_card(left, "国势读数（占位）", _safe_text(strip.get("summary", ""), "占位夹具未提供 status_strip；安全空态，不展示虚构读数。"), "图谱占位")
	readings.name = "OverviewReadings"
	if metrics.is_empty():
		add_row(readings, "读数", "—（占位夹具未提供）", UI.C_DIM, 88.0)
	else:
		for item in metrics:
			if not (item is Dictionary):
				continue
			var md: Dictionary = item as Dictionary
			var label: String = str(md.get("label", "读数"))
			var value: String = str(md.get("value", "—"))
			var unit: String = str(md.get("unit", ""))
			var trend: String = str(md.get("trend", "—"))
			var text: String = "%s %s" % [value, unit]
			text += "   ·   %s" % trend
			add_row(readings, label, text.strip_edges(), _metric_color(trend), 88.0)

	var right: VBoxContainer = VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.size_flags_stretch_ratio = 0.82
	columns.add_child(right)
	var counts: Dictionary = shell_context.get("counts", {}) as Dictionary
	var boundary: VBoxContainer = add_card(right, "页面与数据边界", "", "只读")
	boundary.name = "OverviewBoundary"
	add_row(boundary, "当前页", "国势总览 · 只读壳（默认页由 GameShell 固定）", UI.C_TEXT, 88.0)
	add_row(boundary, "页面", "%d 个只读页面壳" % int(counts.get("pages", 0)), UI.C_TEXT, 88.0)
	add_row(boundary, "全图实体", "%d 个占位标记 / %d 类" % [int(counts.get("entities", 0)), int(counts.get("kinds", 0))], UI.C_TEXT, 88.0)
	add_row(boundary, "图层", "%d 层固定层序（地图页可本地显隐）" % int(counts.get("layers", 0)), UI.C_TEXT, 88.0)
	add_row(boundary, "玩家权限", "只读浏览：无建造/征兵/调税/任免/出兵入口", UI.C_GOLD, 88.0)

	add_note(col, "只读外壳不读取真实存档、不调用模型、不写回规则。后续页面将按 W3–W7 逐步接入，当前只展示占位结构与边界。")
