extends "res://godot/scripts/ui/pages/page_base.gd"
## W2-04 文本页公共骨架：只把页面合同里的占位结构画出来；不读文件、不调规则、不编造数值。
## 子类只提供本页独有的结构行/边界行/提示语，每页仍是独立 page 脚本。



func _ribbon_text() -> String:
	return "占位结构 · 待后续工作包接入真实数据 · 不展示真实收益/数值"


func _structure_title() -> String:
	return "结构占位"


func _structure_subtitle() -> String:
	return "以下为页面合同要求的只读结构，不包含真实数据。"


func _structure_rows() -> Array:
	return []


func _boundary_title() -> String:
	return "本页占位边界"


func _boundary_rows() -> Array:
	return [
		["数据来源", "占位夹具仅提供页标题与摘要，未提供本页明细"],
		["展示规则", "只显示占位结构；不编造数值、不推断正式数据"],
		["只读边界", "无编辑、保存、治理或网络入口"],
	]


func _rebuild_page() -> void:
	var col: VBoxContainer = _begin_scroll_page()
	add_page_header(col, "只读骨架 · 占位数据")
	add_placeholder_ribbon(col, _ribbon_text())

	var columns: HBoxContainer = HBoxContainer.new()
	columns.name = "PlaceholderColumns"
	columns.add_theme_constant_override("separation", 14)
	col.add_child(columns)

	var left: VBoxContainer = VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 1.32
	columns.add_child(left)
	var left_body: VBoxContainer = add_card(left, _structure_title(), _structure_subtitle(), "结构占位")
	for row in _structure_rows():
		var pair: Array = row as Array
		if pair.size() >= 2:
			add_row(left_body, str(pair[0]), str(pair[1]), UI.C_TEXT, 122.0)

	var right: VBoxContainer = VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.size_flags_stretch_ratio = 0.86
	columns.add_child(right)
	var right_body: VBoxContainer = add_card(right, _boundary_title(), "", "只读")
	for row in _boundary_rows():
		var pair2: Array = row as Array
		if pair2.size() >= 2:
			add_row(right_body, str(pair2[0]), str(pair2[1]), UI.C_DIM, 92.0)

	add_note(col, "本页只显示占位结构与夹具已有信息；不调用规则结算、不读取真实存档、不连接模型，也没有任何治理操作。")
