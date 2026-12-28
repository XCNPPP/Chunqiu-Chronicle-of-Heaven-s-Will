extends Control
## W2-03 页面：只读 2D 占位地图 + 悬停 tooltip + 点选锁定详情卡。
## 数据只来自 W2ViewProvider 的 fixture=true/read_only=true 手动夹具；不读写规则状态、存档、网络。
## 交互只改 UI 本地状态（悬停/选中/图层显隐），不改任何夹具源数据，不提供治理操作入口。

const MapView = preload("res://godot/scripts/ui/map/map_view.gd")
const MapPicker = preload("res://godot/scripts/ui/map/map_picker.gd")
const W2ViewProvider = preload("res://godot/scripts/readmodel/w2_view_provider.gd")

const C_BG := Color("#091019")
const C_PANEL_DEEP := Color("#0b1520")
const C_GOLD := Color("#d8b36a")
const C_GOLD_DIM := Color("#9d8559")
const C_TEXT := Color("#e7e2d6")
const C_DIM := Color("#93a0af")
const C_GREY := Color("#6f7d8c")
const C_WARN := Color("#f0c674")

const DETAIL_CARD_WIDTH := 388.0
const DETAIL_CARD_MARGIN := 14.0
const DETAIL_CARD_PADDING := 14.0
const DETAIL_CONTENT_WIDTH := 340.0
const TOOLTIP_MARGIN := 8.0
## W2-06 可读性字号：图例标题 20px，其余图例文字统一 14px（不删项、不缩字）。
const LEGEND_TITLE_FONT_PX := 20
const LEGEND_BODY_FONT_PX := 14


class Backdrop:
	extends Control

	func _draw() -> void:
		var w: float = size.x
		var h: float = size.y
		draw_rect(Rect2(0, 0, w, h), Color("#091019"))
		draw_circle(Vector2(w * 0.84, h * 0.20), min(w, h) * 0.34, Color(0.62, 0.46, 0.24, 0.045))
		draw_circle(Vector2(w * 0.05, h * 0.98), min(w, h) * 0.30, Color(0.16, 0.28, 0.36, 0.14))


var _map_host: Control
var _map_view
var _legend_overlay: PanelContainer
var _legend_scroll: ScrollContainer
var _legend_vbox: VBoxContainer
var _legend_error_vbox: VBoxContainer
var _source_label: Label
var _fixture_label: Label
var _zoom_label: Label
var _center_label: Label
var _hover_label: Label
var _click_label: Label
var _layer_buttons: Dictionary = {}
var _current_fixture: String = ""
var _provider_error: String = ""
var _fixture_data: Dictionary = {}
## W2-04 嵌入开关：true 时去掉重复的大品牌页头/页脚，由 GameShell 注入夹具结果；独立场景仍为 false。
var embed_mode: bool = false
var _pending_fixture_result: Dictionary = {}

var _detail_card: PanelContainer
var _detail_scroll: ScrollContainer
var _detail_vbox: VBoxContainer
var _detail_hidden_warning: Label
var _selected_detail_id: String = ""
var _tooltip_panel: PanelContainer
var _tooltip_label: Label
var _hover_entity_id: String = ""
var _tooltip_screen_pos: Vector2 = Vector2.ZERO


func _ready() -> void:
	if embed_mode:
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		size_flags_vertical = Control.SIZE_EXPAND_FILL
		custom_minimum_size = Vector2(0, 260)
	else:
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	set_process_unhandled_key_input(true)
	theme = _make_theme()
	_build_ui()
	if not _pending_fixture_result.is_empty():
		_apply_fixture(_pending_fixture_result)
	elif not embed_mode:
		_apply_fixture(W2ViewProvider.load_normal())
	call_deferred("_refresh_camera_labels")


func _make_theme() -> Theme:
	var t: Theme = Theme.new()
	var f: SystemFont = SystemFont.new()
	f.font_names = PackedStringArray(["Microsoft YaHei", "Noto Sans CJK SC", "SimSun", "sans-serif"])
	f.allow_system_fallback = true
	f.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_DISABLED
	t.default_font = f
	t.default_font_size = 16
	return t


func _label(text: String, font_size: int, color: Color) -> Label:
	var label: Label = Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func _panel_style(bg: Color, border: Color, radius: int, content_margin: float = 1.0) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = content_margin
	sb.content_margin_right = content_margin
	sb.content_margin_top = content_margin
	sb.content_margin_bottom = content_margin
	return sb


func _legend_style() -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = Color(0.045, 0.082, 0.12, 0.96)
	sb.border_color = Color(0.72, 0.59, 0.37, 0.52)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(8)
	sb.content_margin_left = 13
	sb.content_margin_right = 13
	sb.content_margin_top = 10
	sb.content_margin_bottom = 10
	return sb


func _detail_style() -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = Color(0.045, 0.080, 0.118, 0.97)
	sb.border_color = Color(0.82, 0.69, 0.44, 0.66)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(10)
	sb.content_margin_left = DETAIL_CARD_PADDING
	sb.content_margin_right = DETAIL_CARD_PADDING
	sb.content_margin_top = DETAIL_CARD_PADDING
	sb.content_margin_bottom = DETAIL_CARD_PADDING
	return sb


func _tooltip_style() -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = Color(0.035, 0.060, 0.086, 0.97)
	sb.border_color = Color(0.82, 0.69, 0.44, 0.68)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	return sb


func _button_style(bg: Color, border: Color, pressed: bool = false) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = bg if not pressed else Color("#4a3a24")
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 5
	sb.content_margin_bottom = 5
	return sb


func _build_ui() -> void:
	if not embed_mode:
		var backdrop: Backdrop = Backdrop.new()
		backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(backdrop)
		backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var margin: MarginContainer = MarginContainer.new()
	add_child(margin)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 0 if embed_mode else 32)
	margin.add_theme_constant_override("margin_right", 0 if embed_mode else 32)
	margin.add_theme_constant_override("margin_top", 0 if embed_mode else 16)
	margin.add_theme_constant_override("margin_bottom", 0 if embed_mode else 12)

	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 6 if embed_mode else 7)
	margin.add_child(col)

	if not embed_mode:
		var title_row: HBoxContainer = HBoxContainer.new()
		col.add_child(title_row)
		title_row.add_child(_label("春秋 · 天意纪", 30, C_GOLD))
		var title_spacer: Control = Control.new()
		title_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		title_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		title_row.add_child(title_spacer)
		title_row.add_child(_label("N1 灰盒 · W2-03", 14, C_GOLD_DIM))

		var sub_row: HBoxContainer = HBoxContainer.new()
		col.add_child(sub_row)
		sub_row.add_child(_label("2D 灰盒地图 · 点选与只读详情", 16, C_TEXT))
		var sub_spacer: Control = Control.new()
		sub_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sub_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		sub_row.add_child(sub_spacer)
		_fixture_label = _label("界面占位 · 非真实数据", 14, C_GOLD_DIM)
		sub_row.add_child(_fixture_label)

		var rule: ColorRect = ColorRect.new()
		rule.color = Color(0.82, 0.68, 0.42, 0.30)
		rule.custom_minimum_size = Vector2(0, 1)
		rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_child(rule)

	var map_panel: PanelContainer = PanelContainer.new()
	map_panel.name = "MapPanel"
	map_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	map_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	map_panel.add_theme_stylebox_override("panel", _panel_style(C_PANEL_DEEP, Color(0.80, 0.67, 0.43, 0.55), 10, 1.0))
	col.add_child(map_panel)

	_map_host = Control.new()
	_map_host.name = "MapHost"
	_map_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_map_host.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_map_host.clip_contents = true
	map_panel.add_child(_map_host)

	_map_view = MapView.new()
	_map_view.name = "MapView"
	_map_host.add_child(_map_view)
	_map_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_map_view.map_hovered.connect(_on_map_hovered)
	_map_view.map_clicked.connect(_on_map_clicked)
	_map_view.view_changed.connect(_on_map_view_changed)
	_map_view.entity_hovered.connect(_on_entity_hovered)
	_map_view.entity_hover_cleared.connect(_on_entity_hover_cleared)
	_map_view.entity_selected.connect(_on_entity_selected)
	_map_view.selection_cleared.connect(_on_selection_cleared)

	# 图例/图层覆叠层：STOP 拦截鼠标，完全不透传给地图（W2-01 回归 + D-W2-06）。
	_legend_overlay = PanelContainer.new()
	_legend_overlay.name = "LegendOverlay"
	_legend_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_legend_overlay.add_theme_stylebox_override("panel", _legend_style())
	_map_host.add_child(_legend_overlay)
	_legend_overlay.anchor_left = 1.0
	_legend_overlay.anchor_right = 1.0
	_legend_overlay.anchor_top = 0.0
	_legend_overlay.anchor_bottom = 1.0
	_legend_overlay.offset_left = -344.0
	_legend_overlay.offset_right = -14.0
	_legend_overlay.offset_top = 14.0
	_legend_overlay.offset_bottom = -14.0
	_legend_overlay.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_legend_overlay.grow_vertical = Control.GROW_DIRECTION_END

	# W2-06：字号提升后图例内容变高，用只读 ScrollContainer 包住全部图例项。
	# 条目全部保留、字号不缩；滚动容器是 W2-05 白名单里的合法 scroll_view。
	_legend_scroll = ScrollContainer.new()
	_legend_scroll.name = "LegendScroll"
	_legend_scroll.set_meta("n1_readonly_action", "scroll_view")
	_legend_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_legend_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_legend_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_legend_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_legend_scroll.mouse_filter = Control.MOUSE_FILTER_STOP
	_legend_overlay.add_child(_legend_scroll)

	_legend_vbox = VBoxContainer.new()
	_legend_vbox.name = "LegendContent"
	_legend_vbox.add_theme_constant_override("separation", 4)
	_legend_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_legend_vbox.mouse_filter = Control.MOUSE_FILTER_STOP
	_legend_scroll.add_child(_legend_vbox)

	_build_detail_card()
	_build_tooltip()
	_map_host.resized.connect(_on_map_host_resized)

	# 地图视口下方的只读信息条。
	var info_row: HBoxContainer = HBoxContainer.new()
	info_row.name = "MapInfoRow"
	info_row.add_theme_constant_override("separation", 18)
	col.add_child(info_row)
	_zoom_label = _label("缩放 1×", 14, C_GOLD)
	_center_label = _label("中心 —", 14, C_DIM)
	_hover_label = _label("光标：移入地图查看", 14, C_DIM)
	_click_label = _label("点击：尚未点击", 14, C_DIM)
	info_row.add_child(_zoom_label)
	info_row.add_child(_center_label)
	info_row.add_child(_hover_label)
	var info_spacer: Control = Control.new()
	info_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info_row.add_child(info_spacer)
	info_row.add_child(_click_label)

	if not embed_mode:
		var footer: Label = _label("只读浏览 · 无治理操作入口 · 悬停看名称，点击锁定详卡；点空白 / Esc / 清除选择取消 · 图层开关只改本地显示 · W2-03 占位夹具页，正式外壳留 W2-04。", LEGEND_BODY_FONT_PX, C_GREY)
		col.add_child(footer)


func _build_detail_card() -> void:
	_detail_card = PanelContainer.new()
	_detail_card.name = "DetailCard"
	_detail_card.mouse_filter = Control.MOUSE_FILTER_STOP
	_detail_card.add_theme_stylebox_override("panel", _detail_style())
	_detail_card.custom_minimum_size = Vector2(DETAIL_CARD_WIDTH, 80.0)
	_detail_card.position = Vector2(DETAIL_CARD_MARGIN, DETAIL_CARD_MARGIN)
	_detail_card.visible = false
	_map_host.add_child(_detail_card)

	_detail_scroll = ScrollContainer.new()
	_detail_scroll.name = "DetailScroll"
	_detail_scroll.set_meta("n1_readonly_action", "scroll_view")
	_detail_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_detail_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_detail_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_detail_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_detail_scroll.mouse_filter = Control.MOUSE_FILTER_STOP
	_detail_card.add_child(_detail_scroll)

	_detail_vbox = VBoxContainer.new()
	_detail_vbox.name = "DetailContent"
	_detail_vbox.add_theme_constant_override("separation", 5)
	_detail_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_detail_vbox.custom_minimum_size = Vector2(DETAIL_CONTENT_WIDTH, 0)
	_detail_vbox.mouse_filter = Control.MOUSE_FILTER_PASS
	_detail_scroll.add_child(_detail_vbox)


func _build_tooltip() -> void:
	_tooltip_panel = PanelContainer.new()
	_tooltip_panel.name = "EntityTooltip"
	_tooltip_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tooltip_panel.add_theme_stylebox_override("panel", _tooltip_style())
	_tooltip_panel.visible = false
	_map_host.add_child(_tooltip_panel)

	_tooltip_label = _label("", 14, C_TEXT)
	_tooltip_label.name = "EntityTooltipLabel"
	_tooltip_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tooltip_panel.add_child(_tooltip_label)


func _apply_fixture(result: Dictionary) -> bool:
	_hide_tooltip()
	_hide_detail_card()
	if not bool(result.get("ok", false)):
		_provider_error = str(result.get("error", "未知夹具错误"))
		_current_fixture = ""
		_fixture_data = {}
		_map_view.clear_view_data(true)
		_populate_provider_error(_provider_error)
		if _fixture_label != null:
			_fixture_label.text = "占位夹具加载失败"
		_click_label.text = "夹具加载失败"
		return false
	var data: Dictionary = result["data"] as Dictionary
	_provider_error = ""
	_current_fixture = str(result.get("source_path", ""))
	_fixture_data = data
	_map_view.set_view_data(data, true)
	_populate_legend(data, _current_fixture)
	if _fixture_label != null:
		_fixture_label.text = "占位夹具 · fixture=true · 只读"
	_hover_label.text = "光标：移入地图查看"
	_click_label.text = "点击：尚未点击"
	_hide_detail_card()
	_hide_tooltip()
	_refresh_camera_labels()
	_layout_detail_card()
	queue_redraw()
	return true


## 切换夹具（测试/自测页用）：normal 或 stress；不会写任何文件/规则状态。
func load_fixture_by_name(name: String) -> bool:
	var result: Dictionary
	if name == "stress":
		result = W2ViewProvider.load_stress()
	elif name == "normal":
		result = W2ViewProvider.load_normal()
	else:
		result = {"ok": false, "error": "未知夹具名称：%s" % name}
	return _apply_fixture(result)


## W2-04 嵌入模式：由 GameShell 注入已经加载/校验过的夹具结果，本页不再自己读文件。
func set_fixture_result(result: Dictionary) -> bool:
	_pending_fixture_result = result.duplicate(true)
	if not is_inside_tree():
		return false
	return _apply_fixture(_pending_fixture_result)


## 只读状态快照：供 GameShell/测试核对跨页保留，不暴露任何 setter 给玩家。
func get_read_state() -> Dictionary:
	if _map_view == null:
		return {}
	var cam: Variant = _map_view.camera
	return {
		"selected_id": str(_map_view.get_selected_id()),
		"hovered_id": str(_map_view.get_hovered_id()),
		"zoom_level": int(cam.zoom_level) if cam != null else 1,
		"center_world_px": (cam.center_world_px as Vector2) if cam != null else Vector2.ZERO,
		"active_layers": _map_view.get_active_layers(),
	}


func get_map_view() -> Control:
	return _map_view


## 页面切走时由 GameShell 调用：清 hover/取消拖动/隐藏提示，但保留选中、详情卡、相机与图层状态。
func on_page_hidden() -> void:
	if _map_view != null:
		_map_view.clear_hover()
		_map_view.cancel_drag()
	_hide_tooltip()


func _clear_legend_children() -> void:
	for c in _legend_vbox.get_children():
		_legend_vbox.remove_child(c)
		c.queue_free()
	_layer_buttons.clear()


func _detach_legend_error_box() -> void:
	if _legend_error_vbox != null and is_instance_valid(_legend_error_vbox):
		if _legend_error_vbox.get_parent() != null:
			_legend_error_vbox.get_parent().remove_child(_legend_error_vbox)
		_legend_error_vbox.queue_free()
	_legend_error_vbox = null


## 普通/压测夹具：图例内容放进带 scroll_view 标签的垂直滚动容器，铺满右侧图例列并保持面板内滚动。
func _show_legend_scroll_layout() -> void:
	_detach_legend_error_box()
	if _legend_scroll.get_parent() != _legend_overlay:
		if _legend_scroll.get_parent() != null:
			_legend_scroll.get_parent().remove_child(_legend_scroll)
		_legend_overlay.add_child(_legend_scroll)
	_legend_overlay.anchor_bottom = 1.0
	_legend_overlay.offset_bottom = -14.0


## 夹具错误态：不挂 ScrollContainer（W2-05 守卫口径：错误态 scroll_count/scrollbar_count 仍为 0），
## 使用紧凑的只读错误文本列，保持与原来一致的右上角提示卡观感。
func _show_legend_error_layout() -> void:
	if _legend_scroll.get_parent() == _legend_overlay:
		_legend_overlay.remove_child(_legend_scroll)
	_detach_legend_error_box()
	_legend_error_vbox = VBoxContainer.new()
	_legend_error_vbox.name = "LegendErrorContent"
	_legend_error_vbox.add_theme_constant_override("separation", 4)
	_legend_error_vbox.mouse_filter = Control.MOUSE_FILTER_STOP
	_legend_overlay.add_child(_legend_error_vbox)
	_legend_overlay.anchor_bottom = 0.0
	_legend_overlay.offset_bottom = 14.0


func _populate_provider_error(message: String) -> void:
	_clear_legend_children()
	_show_legend_error_layout()
	_legend_error_vbox.add_child(_label("图层与图例不可用", LEGEND_TITLE_FONT_PX, C_GOLD))
	var err: Label = _label("夹具加载失败：%s" % message, LEGEND_BODY_FONT_PX, Color("#ffb4a8"))
	err.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	err.custom_minimum_size = Vector2(300, 0)
	_legend_error_vbox.add_child(err)


func _populate_legend(data: Dictionary, source_path: String) -> void:
	_show_legend_scroll_layout()
	_clear_legend_children()
	var legend: Dictionary = data.get("legend", {}) as Dictionary
	var head: HBoxContainer = HBoxContainer.new()
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_legend_vbox.add_child(head)
	var head_title: Label = _label("图层与图例", LEGEND_TITLE_FONT_PX, C_GOLD)
	head.add_child(head_title)
	var head_spacer: Control = Control.new()
	head_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_child(head_spacer)
	var badge: Label = _label("W2 占位", LEGEND_BODY_FONT_PX, C_GOLD_DIM)
	head.add_child(badge)

	var hint: Label = _label("只切换本地显示，不改规则状态。", LEGEND_BODY_FONT_PX, C_DIM)
	_legend_vbox.add_child(hint)

	_legend_vbox.add_child(_label("显示图层", LEGEND_BODY_FONT_PX, C_GOLD_DIM))
	var layer_grid: GridContainer = GridContainer.new()
	layer_grid.name = "LayerToggleGrid"
	layer_grid.columns = 2
	layer_grid.add_theme_constant_override("h_separation", 8)
	layer_grid.add_theme_constant_override("v_separation", 0)
	layer_grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_legend_vbox.add_child(layer_grid)
	for entry in legend.get("layers", []) as Array:
		var ld: Dictionary = entry as Dictionary
		var lid: String = str(ld.get("id", ""))
		if not _map_view.has_layer(lid):
			continue
		var cb: CheckBox = CheckBox.new()
		cb.name = "LayerToggle_%s" % lid
		cb.set_meta("n1_readonly_action", "layer_toggle")
		cb.text = str(ld.get("label", lid))
		cb.button_pressed = true
		cb.focus_mode = Control.FOCUS_NONE
		cb.add_theme_font_size_override("font_size", LEGEND_BODY_FONT_PX)
		cb.add_theme_color_override("font_color", C_TEXT)
		cb.add_theme_color_override("font_hover_color", Color("#fff0cf"))
		cb.add_theme_color_override("font_pressed_color", C_TEXT)
		cb.add_theme_color_override("font_hover_pressed_color", Color("#fff0cf"))
		# 图例顶部已常驻说明“只切换本地显示，不改规则状态”；不启用 CheckBox 原生 tooltip，
		# 避免它横跨图例行遮挡正文（qa-w2-03 P2）。
		cb.tooltip_text = ""
		cb.toggled.connect(_on_layer_toggled.bind(lid))
		layer_grid.add_child(cb)
		_layer_buttons[lid] = cb

	_legend_vbox.add_child(_label("季候色（占位）", LEGEND_BODY_FONT_PX, C_GOLD_DIM))
	var seasons: Dictionary = (data.get("map", {}) as Dictionary).get("seasons", {}) as Dictionary
	var season_grid: GridContainer = GridContainer.new()
	season_grid.name = "SeasonLegendGrid"
	season_grid.columns = 2
	season_grid.add_theme_constant_override("h_separation", 8)
	season_grid.add_theme_constant_override("v_separation", 0)
	season_grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_legend_vbox.add_child(season_grid)
	for skey in ["spring", "summer", "autumn", "winter"]:
		var sd: Dictionary = seasons.get(skey, {}) as Dictionary
		if sd.is_empty():
			continue
		var srow: HBoxContainer = HBoxContainer.new()
		srow.add_theme_constant_override("separation", 5)
		srow.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var swatch: ColorRect = ColorRect.new()
		swatch.color = Color.from_string(str(sd.get("overlay_color", "#999999")), Color("#999999"))
		swatch.custom_minimum_size = Vector2(12, 12)
		swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
		srow.add_child(swatch)
		var slabel: String = "%s·%s" % [str(sd.get("label", skey)), str(sd.get("weather", ""))]
		var sl: Label = _label(slabel, LEGEND_BODY_FONT_PX, C_TEXT)
		sl.tooltip_text = "%s 覆色 %s（占位，仅视觉效果）" % [str(sd.get("name", skey)), str(sd.get("overlay_color", ""))]
		srow.add_child(sl)
		season_grid.add_child(srow)

	_legend_vbox.add_child(_label("标记图例（形状 + 颜色）", LEGEND_BODY_FONT_PX, C_GOLD_DIM))
	var kind_grid: GridContainer = GridContainer.new()
	kind_grid.name = "KindLegendGrid"
	kind_grid.columns = 2
	kind_grid.add_theme_constant_override("h_separation", 8)
	kind_grid.add_theme_constant_override("v_separation", 2)
	kind_grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_legend_vbox.add_child(kind_grid)
	for entry in legend.get("kinds", []) as Array:
		var kd: Dictionary = entry as Dictionary
		var kind: String = str(kd.get("kind", ""))
		var row: HBoxContainer = HBoxContainer.new()
		row.name = "KindLegend_%s" % kind
		row.add_theme_constant_override("separation", 5)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.tooltip_text = "%s · 形状“%s” + 颜色 %s（占位）" % [str(kd.get("label", kind)), str(kd.get("symbol", "·")), str(kd.get("color", ""))]
		var swatch: ColorRect = ColorRect.new()
		swatch.color = Color.from_string(str(kd.get("color", "#d7d2c2")), Color("#d7d2c2"))
		swatch.custom_minimum_size = Vector2(12, 12)
		swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(swatch)
		var kl: Label = _label("%s  %s" % [str(kd.get("symbol", "·")), str(kd.get("label", kind))], LEGEND_BODY_FONT_PX, C_TEXT)
		row.add_child(kl)
		kind_grid.add_child(row)

	_source_label = _label("数据：%s · fixture=true · read_only=true" % source_path, LEGEND_BODY_FONT_PX, C_GREY)
	_source_label.name = "SourceNote"
	_source_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_source_label.custom_minimum_size = Vector2(0, 0)
	_source_label.tooltip_text = str(data.get("notice", ""))
	_legend_vbox.add_child(_source_label)


func _on_layer_toggled(pressed: bool, layer_id: String) -> void:
	if _map_view == null:
		return
	_map_view.set_layer_visible(layer_id, pressed)
	_refresh_detail_hidden_state()


func _grid_of(world_pos: Vector2) -> Vector2i:
	var tp: float = float(_map_view.map_tile_px())
	return Vector2i(int(floor(world_pos.x / tp)), int(floor(world_pos.y / tp)))


func _on_map_hovered(_screen_pos: Vector2, world_pos: Vector2) -> void:
	var g: Vector2i = _grid_of(world_pos)
	_hover_label.text = "光标：格 (%d, %d)" % [g.x, g.y]


func _on_map_clicked(_screen_pos: Vector2, world_pos: Vector2) -> void:
	var g: Vector2i = _grid_of(world_pos)
	_click_label.text = "点击：格 (%d, %d)" % [g.x, g.y]


func _on_map_view_changed() -> void:
	_refresh_camera_labels()
	_refresh_detail_hidden_state()


func _refresh_camera_labels() -> void:
	if _map_view == null or _map_view.camera == null:
		return
	if _zoom_label != null:
		_zoom_label.text = "缩放 %d×" % int(_map_view.camera.zoom_level)
	if _center_label != null:
		var c: Vector2 = _map_view.camera.center_world_px
		_center_label.text = "中心 (%.0f, %.0f)" % [c.x, c.y]


# ---------------------------------------------------------------- W2-03 查询/详情


func _find_entity(entity_id: String) -> Dictionary:
	if entity_id.is_empty():
		return {}
	for raw in _fixture_data.get("entities", []) as Array:
		if raw is Dictionary and str((raw as Dictionary).get("id", "")) == entity_id:
			return (raw as Dictionary).duplicate(true)
	return {}


func _legend_kinds() -> Array:
	return (_fixture_data.get("legend", {}) as Dictionary).get("kinds", []) as Array


func _kind_info_for(kind: String) -> Dictionary:
	return MapPicker.entity_style_for_kind(_legend_kinds(), kind)


func _owner_display(entity: Dictionary) -> String:
	var owner_id: String = str(entity.get("owner_id", "")).strip_edges()
	if owner_id.is_empty():
		var anchor_id: String = str(entity.get("anchor_id", "")).strip_edges()
		if not anchor_id.is_empty():
			var anchor: Dictionary = _find_entity(anchor_id)
			if not anchor.is_empty():
				owner_id = str(anchor.get("owner_id", "")).strip_edges()
	if owner_id.is_empty():
		return "—（占位）"
	for raw in ((_fixture_data.get("map", {}) as Dictionary).get("factions", []) as Array):
		if raw is Dictionary:
			var f: Dictionary = raw as Dictionary
			if str(f.get("id", "")) == owner_id or str(f.get("name", "")) == owner_id:
				var nm: String = str(f.get("name", ""))
				return nm if not nm.is_empty() else owner_id
	return "%s（占位）" % owner_id


func _anchor_display(entity: Dictionary) -> String:
	var anchor_id: String = str(entity.get("anchor_id", "")).strip_edges()
	if anchor_id.is_empty():
		return "锚点：—（占位）"
	var anchor: Dictionary = _find_entity(anchor_id)
	if anchor.is_empty():
		return "锚点：%s（未找到，占位）" % anchor_id
	return "锚点：%s" % str(anchor.get("name", anchor_id))


func _detail_recent_text(entity: Dictionary) -> String:
	var detail: Dictionary = entity.get("detail", {}) as Dictionary
	var recent: Variant = detail.get("recent", null)
	if recent is String:
		var s: String = str(recent).strip_edges()
		return s if not s.is_empty() else "—（占位）"
	if recent is Array:
		var parts: PackedStringArray = PackedStringArray()
		for item in recent as Array:
			if item is String and not str(item).strip_edges().is_empty():
				parts.append(str(item).strip_edges())
		return "\n".join(parts) if parts.size() > 0 else "—（占位）"
	return "—（占位）"


func _clear_detail_content() -> void:
	if _detail_vbox == null:
		return
	for c in _detail_vbox.get_children():
		_detail_vbox.remove_child(c)
		c.queue_free()
	_detail_hidden_warning = null


func _add_detail_row(label_text: String, value_text: String, value_color: Color = C_TEXT) -> void:
	var row: HBoxContainer = HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 8)
	var l: Label = _label(label_text, 14, C_DIM)
	l.custom_minimum_size = Vector2(80, 0)
	row.add_child(l)
	var v: Label = _label(value_text, 14, value_color)
	v.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	v.custom_minimum_size = Vector2(252, 0)
	row.add_child(v)
	_detail_vbox.add_child(row)


func _add_detail_divider() -> void:
	var line: ColorRect = ColorRect.new()
	line.color = Color(0.72, 0.59, 0.37, 0.24)
	line.custom_minimum_size = Vector2(DETAIL_CONTENT_WIDTH, 1)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_detail_vbox.add_child(line)


func _populate_detail_card(entity: Dictionary) -> void:
	_clear_detail_content()
	var kind: String = str(entity.get("kind", ""))
	var kind_info: Dictionary = _kind_info_for(kind)
	var detail: Dictionary = entity.get("detail", {}) as Dictionary

	var title_label: Label = _label(str(entity.get("name", "（未命名占位）")), 22, C_GOLD)
	title_label.name = "DetailTitle"
	title_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title_label.custom_minimum_size = Vector2(DETAIL_CONTENT_WIDTH, 0)
	_detail_vbox.add_child(title_label)

	var cat_row: HBoxContainer = HBoxContainer.new()
	cat_row.name = "DetailCategoryRow"
	cat_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cat_row.add_theme_constant_override("separation", 6)
	var swatch: ColorRect = ColorRect.new()
	swatch.color = Color.from_string(str(kind_info.get("color", "#d7d2c2")), Color("#d7d2c2"))
	swatch.custom_minimum_size = Vector2(10, 10)
	swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cat_row.add_child(swatch)
	var cat_label: Label = _label("类别：%s %s" % [str(kind_info.get("symbol", "·")), str(kind_info.get("label", kind))], 14, C_TEXT)
	cat_label.name = "DetailCategory"
	cat_row.add_child(cat_label)
	_detail_vbox.add_child(cat_row)

	var owner_label: Label = _label("所属：%s" % _owner_display(entity), 14, C_TEXT)
	owner_label.name = "DetailOwner"
	owner_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	owner_label.custom_minimum_size = Vector2(DETAIL_CONTENT_WIDTH, 0)
	_detail_vbox.add_child(owner_label)

	var anchor_label: Label = _label(_anchor_display(entity), 14, C_DIM)
	anchor_label.name = "DetailAnchor"
	anchor_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	anchor_label.custom_minimum_size = Vector2(DETAIL_CONTENT_WIDTH, 0)
	_detail_vbox.add_child(anchor_label)

	_detail_hidden_warning = _label("该实体所在图层已隐藏：占位详情仍保留，地图高亮已收起。", 14, C_WARN)
	_detail_hidden_warning.name = "DetailHiddenWarning"
	_detail_hidden_warning.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail_hidden_warning.custom_minimum_size = Vector2(DETAIL_CONTENT_WIDTH, 0)
	_detail_hidden_warning.visible = false
	_detail_vbox.add_child(_detail_hidden_warning)

	var subtitle: Label = _label(str(detail.get("subtitle", "—（占位）")), 14, C_DIM)
	subtitle.name = "DetailSubtitle"
	subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	subtitle.custom_minimum_size = Vector2(DETAIL_CONTENT_WIDTH, 0)
	_detail_vbox.add_child(subtitle)

	_add_detail_divider()
	var rows_title: Label = _label("占位明细", 14, C_GOLD)
	rows_title.name = "DetailRowsTitle"
	_detail_vbox.add_child(rows_title)
	var rows: Array = detail.get("rows", []) as Array
	var shown_rows: int = 0
	for raw_row in rows:
		if not (raw_row is Dictionary):
			continue
		var r: Dictionary = raw_row as Dictionary
		var label_text: String = str(r.get("label", "—")).strip_edges()
		if label_text.is_empty():
			label_text = "—"
		var value_text: String = str(r.get("value", "—")).strip_edges()
		if value_text.is_empty():
			value_text = "—"
		var unit: String = str(r.get("unit", "")).strip_edges()
		if not unit.is_empty():
			value_text = "%s %s" % [value_text, unit]
		_add_detail_row(label_text, value_text)
		shown_rows += 1
	if shown_rows == 0:
		_add_detail_row("明细", "—（占位）", C_DIM)

	_add_detail_divider()
	var recent_title: Label = _label("最近变化（占位）", 14, C_GOLD)
	_detail_vbox.add_child(recent_title)
	var recent_label: Label = _label(_detail_recent_text(entity), 14, C_DIM)
	recent_label.name = "DetailRecent"
	recent_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	recent_label.custom_minimum_size = Vector2(DETAIL_CONTENT_WIDTH, 0)
	_detail_vbox.add_child(recent_label)

	var source_label: Label = _label("来源：占位夹具 · fixture=true · read_only=true", 14, C_GREY)
	source_label.name = "DetailSource"
	source_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	source_label.custom_minimum_size = Vector2(DETAIL_CONTENT_WIDTH, 0)
	_detail_vbox.add_child(source_label)

	var disclaimer: Label = _label("以上为界面占位字段，不是实际规则结算数据。", 14, C_GREY)
	disclaimer.name = "DetailDisclaimer"
	disclaimer.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	disclaimer.custom_minimum_size = Vector2(DETAIL_CONTENT_WIDTH, 0)
	_detail_vbox.add_child(disclaimer)

	var bottom_row: HBoxContainer = HBoxContainer.new()
	bottom_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_detail_vbox.add_child(bottom_row)
	var bottom_spacer: Control = Control.new()
	bottom_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bottom_row.add_child(bottom_spacer)
	var clear_button: Button = Button.new()
	clear_button.name = "DetailClearButton"
	clear_button.set_meta("n1_readonly_action", "clear_selection")
	clear_button.text = "清除选择"
	clear_button.focus_mode = Control.FOCUS_NONE
	clear_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	clear_button.add_theme_font_size_override("font_size", 14)
	clear_button.add_theme_color_override("font_color", C_GOLD)
	clear_button.add_theme_color_override("font_hover_color", Color("#fff0cf"))
	clear_button.add_theme_color_override("font_pressed_color", C_GOLD)
	clear_button.add_theme_stylebox_override("normal", _button_style(Color("#302719"), Color(0.72, 0.59, 0.37, 0.55)))
	clear_button.add_theme_stylebox_override("hover", _button_style(Color("#40331f"), Color(0.90, 0.75, 0.48, 0.85)))
	clear_button.add_theme_stylebox_override("pressed", _button_style(Color("#4a3a24"), Color(0.90, 0.75, 0.48, 0.85), true))
	clear_button.pressed.connect(_on_clear_selection)
	bottom_row.add_child(clear_button)


func _hide_detail_card() -> void:
	_selected_detail_id = ""
	if _detail_card != null:
		_detail_card.visible = false
	_clear_detail_content()
	_detail_hidden_warning = null


func _layout_detail_card() -> void:
	if _detail_card == null or not _detail_card.visible or _map_host == null:
		return
	var host_h: float = _map_host.size.y
	var max_outer_h: float = maxf(160.0, host_h - DETAIL_CARD_MARGIN * 2.0)
	var max_inner_h: float = maxf(60.0, max_outer_h - DETAIL_CARD_PADDING * 2.0)
	var content_h: float = 0.0
	if _detail_vbox != null:
		content_h = _detail_vbox.get_combined_minimum_size().y
	var inner_h: float = clampf(content_h, 72.0, max_inner_h)
	if _detail_scroll != null:
		_detail_scroll.custom_minimum_size = Vector2(0, inner_h)
	_detail_card.size = Vector2(DETAIL_CARD_WIDTH, inner_h + DETAIL_CARD_PADDING * 2.0)
	_detail_card.position = Vector2(DETAIL_CARD_MARGIN, DETAIL_CARD_MARGIN)


func _on_map_host_resized() -> void:
	_layout_detail_card()
	if _tooltip_panel != null and _tooltip_panel.visible:
		_position_tooltip(_tooltip_screen_pos)


func _refresh_detail_hidden_state() -> void:
	if _detail_hidden_warning == null or _map_view == null:
		return
	var info: Dictionary = _map_view.get_feedback_info()
	var selected_found: bool = bool(info.get("selected_found", false))
	var hidden_layer: bool = false
	if info.has("selected_layer_hidden"):
		hidden_layer = bool(info.get("selected_layer_hidden", false))
	elif info.has("selected_drawable"):
		hidden_layer = selected_found and not bool(info.get("selected_drawable", false))
	_detail_hidden_warning.visible = selected_found and hidden_layer
	_layout_detail_card()


func _show_detail_for(entity_id: String) -> void:
	var entity: Dictionary = _find_entity(entity_id)
	if entity.is_empty():
		_hide_detail_card()
		return
	_hide_tooltip()
	_selected_detail_id = entity_id
	_populate_detail_card(entity)
	if _detail_card != null:
		_detail_card.visible = true
	_refresh_detail_hidden_state()
	_layout_detail_card()
	call_deferred("_layout_detail_card")
	_click_label.text = "已选：%s（只读）" % str(entity.get("name", entity_id))


func _on_entity_selected(entity_id: String) -> void:
	_show_detail_for(entity_id)


func _on_selection_cleared() -> void:
	_hide_detail_card()
	_click_label.text = "点击：未选中"


func _on_clear_selection() -> void:
	if _map_view != null:
		_map_view.clear_selection()
	_hide_detail_card()
	_hide_tooltip()


# ---------------------------------------------------------------- W2-03 悬停 tooltip


func _hide_tooltip() -> void:
	_hover_entity_id = ""
	if _tooltip_panel != null:
		_tooltip_panel.visible = false


func _on_entity_hover_cleared() -> void:
	_hide_tooltip()


func _on_entity_hovered(entity_id: String, screen_pos: Vector2) -> void:
	var entity: Dictionary = _find_entity(entity_id)
	if entity.is_empty():
		_hide_tooltip()
		return
	_hover_entity_id = entity_id
	_tooltip_screen_pos = screen_pos
	var kind: String = str(entity.get("kind", ""))
	var kind_info: Dictionary = _kind_info_for(kind)
	_tooltip_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_tooltip_label.custom_minimum_size = Vector2(0, 0)
	_tooltip_label.text = "%s · %s · 占位" % [str(entity.get("name", entity_id)), str(kind_info.get("label", kind))]
	_tooltip_panel.reset_size()
	var host_w: float = _map_host.size.x
	if _tooltip_panel.size.x > host_w - TOOLTIP_MARGIN * 2.0:
		_tooltip_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_tooltip_label.custom_minimum_size = Vector2(maxf(120.0, host_w - 64.0), 0)
		_tooltip_panel.reset_size()
	_tooltip_panel.visible = true
	_position_tooltip(screen_pos)


func _position_tooltip(screen_pos: Vector2) -> void:
	if _tooltip_panel == null or _map_host == null:
		return
	var vp_size: Vector2 = _map_host.size
	var ts: Vector2 = _tooltip_panel.size
	var max_x: float = maxf(TOOLTIP_MARGIN, vp_size.x - ts.x - TOOLTIP_MARGIN)
	var max_y: float = maxf(TOOLTIP_MARGIN, vp_size.y - ts.y - TOOLTIP_MARGIN)
	var avoid_rects: Array[Rect2] = []
	if _legend_overlay != null and _legend_overlay.visible:
		avoid_rects.append(Rect2(_legend_overlay.position, _legend_overlay.size).grow(6.0))
	# 详情卡可见时同样进入避让集合：卡片左缘外 1–4px 的地图区仍可能命中实体，
	# 不能生成一个压住卡片标题/类别行的 tooltip（qa-w2-03 P1 回归）。
	if _detail_card != null and _detail_card.visible:
		avoid_rects.append(Rect2(_detail_card.position, _detail_card.size).grow(6.0))
	# 优先尝试光标右下；若压到图例/详情卡或出界，依次试左下/右上/左上。
	var candidates: Array[Vector2] = [
		screen_pos + Vector2(16, 18),
		Vector2(screen_pos.x - ts.x - 16.0, screen_pos.y + 18.0),
		Vector2(screen_pos.x + 16.0, screen_pos.y - ts.y - 18.0),
		Vector2(screen_pos.x - ts.x - 16.0, screen_pos.y - ts.y - 18.0),
	]
	var best_pos: Vector2 = Vector2.ZERO
	var found_safe_pos: bool = false
	for cand in candidates:
		var pos: Vector2 = Vector2(clampf(cand.x, TOOLTIP_MARGIN, max_x), clampf(cand.y, TOOLTIP_MARGIN, max_y))
		var blocked: bool = false
		for avoid in avoid_rects:
			if Rect2(pos, ts).intersects(avoid):
				blocked = true
				break
		if not blocked:
			best_pos = pos
			found_safe_pos = true
			break
	if found_safe_pos:
		_tooltip_panel.position = best_pos
		_tooltip_panel.visible = true
	else:
		# 光标紧贴卡片/图例、四个方向都无处安放时宁可隐藏提示，也不遮关键信息。
		_tooltip_panel.visible = false


func _unhandled_key_input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if not (event is InputEventKey):
		return
	var ke: InputEventKey = event as InputEventKey
	if not ke.pressed or ke.echo:
		return
	if ke.keycode != KEY_ESCAPE and ke.physical_keycode != KEY_ESCAPE:
		return
	if _map_view != null and _map_view.handle_escape():
		get_viewport().set_input_as_handled()
