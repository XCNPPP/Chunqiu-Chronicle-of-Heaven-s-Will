extends Button
## W2-04 左侧只读导航按钮：只负责页面切换（pressed 信号），不读写规则/存档/网络。

const UI = preload("res://godot/scripts/ui/theme/n1_theme.gd")

var page_id: String = ""
var page_title: String = ""
var _index_label: Label
var _title_label: Label
var _badge_label: Label
var _accent: ColorRect
var _active: bool = false


func _init() -> void:
	toggle_mode = true
	focus_mode = Control.FOCUS_ALL
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	custom_minimum_size = Vector2(0, 46)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	clip_contents = true
	text = ""
	set_meta("n1_readonly_action", "nav_page")
	# 去掉 Button 自带文本/图标的内边距影响：视觉完全由子节点控制。
	add_theme_stylebox_override("normal", _style(false, false, false))
	add_theme_stylebox_override("hover", _style(true, false, false))
	add_theme_stylebox_override("pressed", _style(false, true, false))
	add_theme_stylebox_override("hover_pressed", _style(true, true, false))
	add_theme_stylebox_override("focus", _style(false, false, true))
	add_theme_stylebox_override("disabled", _style(false, false, false))

	var margin: MarginContainer = MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_theme_constant_override("margin_right", 10)
	margin.add_theme_constant_override("margin_top", 6)
	margin.add_theme_constant_override("margin_bottom", 6)
	add_child(margin)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var row: HBoxContainer = HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 10)
	margin.add_child(row)

	_index_label = UI.label("01", UI.FONT_SMALL, UI.C_GOLD_DIM)
	_index_label.custom_minimum_size = Vector2(26, 0)
	_index_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_index_label)

	_title_label = UI.label("页面", UI.FONT_BODY, UI.C_TEXT)
	_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_title_label)

	_badge_label = UI.label("只读", UI.FONT_SMALL, UI.C_GREY)
	_badge_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_badge_label)

	_accent = ColorRect.new()
	_accent.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_accent.color = Color(0, 0, 0, 0)
	_accent.anchor_left = 0.0
	_accent.anchor_right = 0.0
	_accent.anchor_top = 0.0
	_accent.anchor_bottom = 1.0
	_accent.offset_left = 0.0
	_accent.offset_right = 3.0
	_accent.offset_top = 6.0
	_accent.offset_bottom = -6.0
	add_child(_accent)


func _style(hover: bool, pressed: bool, focus: bool) -> StyleBoxFlat:
	var bg: Color = Color(0, 0, 0, 0)
	var border: Color = Color(0, 0, 0, 0)
	if pressed:
		bg = UI.C_NAV_ACTIVE
		border = Color(0.82, 0.69, 0.44, 0.62)
	elif hover:
		bg = UI.C_NAV_HOVER
		border = Color(0.72, 0.59, 0.37, 0.35)
	if focus:
		border = Color(0.94, 0.83, 0.58, 0.85)
		if bg.a == 0.0:
			bg = Color(0.10, 0.16, 0.23, 0.55)
	return UI.style_box(bg, border, 7, 1, 0.0, 0.0)


func set_page(page_id_value: String, title_value: String, index_value: int) -> void:
	page_id = page_id_value
	page_title = title_value
	_index_label.text = "%02d" % index_value
	_title_label.text = title_value


func set_active(active: bool) -> void:
	_active = active
	set_pressed_no_signal(active)
	_accent.color = UI.C_GOLD if active else Color(0, 0, 0, 0)
	_title_label.add_theme_color_override("font_color", Color("#ffe3a5") if active else UI.C_TEXT)
	_badge_label.add_theme_color_override("font_color", UI.C_GOLD if active else UI.C_GREY)


func is_active() -> bool:
	return _active


func get_page_id() -> String:
	return page_id
