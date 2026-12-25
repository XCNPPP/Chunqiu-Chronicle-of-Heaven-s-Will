extends Control
## W2-02 页面：只读 2D 占位地图 + 图例/图层开关 + 占位标识。
## 数据只来自 W2ViewProvider（手写夹具，fixture=true/read_only=true）；不读写规则、存档、网络。
## 右上图例覆叠层拦截鼠标事件（W2-01 回归合同）；图层开关只改 MapView 的本地显示，不改任何规则或夹具源数据。

const MapView = preload("res://godot/scripts/ui/map/map_view.gd")
const W2ViewProvider = preload("res://godot/scripts/readmodel/w2_view_provider.gd")

const C_BG := Color("#091019")
const C_PANEL_DEEP := Color("#0b1520")
const C_GOLD := Color("#d8b36a")
const C_GOLD_DIM := Color("#9d8559")
const C_TEXT := Color("#e7e2d6")
const C_DIM := Color("#93a0af")
const C_GREY := Color("#6f7d8c")


class Backdrop:
	extends Control

	func _draw() -> void:
		var w: float = size.x
		var h: float = size.y
		draw_rect(Rect2(0, 0, w, h), Color("#091019"))
		draw_circle(Vector2(w * 0.84, h * 0.20), min(w, h) * 0.34, Color(0.62, 0.46, 0.24, 0.045))
		draw_circle(Vector2(w * 0.05, h * 0.98), min(w, h) * 0.30, Color(0.16, 0.28, 0.36, 0.14))


var _map_view
var _legend_overlay: PanelContainer
var _legend_vbox: VBoxContainer
var _source_label: Label
var _fixture_label: Label
var _zoom_label: Label
var _center_label: Label
var _hover_label: Label
var _click_label: Label
var _layer_buttons: Dictionary = {}
var _current_fixture: String = ""
var _provider_error: String = ""


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = _make_theme()
	_build_ui()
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


func _build_ui() -> void:
	var backdrop: Backdrop = Backdrop.new()
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var margin: MarginContainer = MarginContainer.new()
	add_child(margin)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 32)
	margin.add_theme_constant_override("margin_right", 32)
	margin.add_theme_constant_override("margin_top", 16)
	margin.add_theme_constant_override("margin_bottom", 12)

	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 7)
	margin.add_child(col)

	var title_row: HBoxContainer = HBoxContainer.new()
	col.add_child(title_row)
	title_row.add_child(_label("春秋 · 天意纪", 30, C_GOLD))
	var title_spacer: Control = Control.new()
	title_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title_row.add_child(title_spacer)
	title_row.add_child(_label("N1 灰盒 · W2-02", 14, C_GOLD_DIM))

	var sub_row: HBoxContainer = HBoxContainer.new()
	col.add_child(sub_row)
	sub_row.add_child(_label("2D 灰盒地图 · 图层与图例占位", 16, C_TEXT))
	var sub_spacer: Control = Control.new()
	sub_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sub_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sub_row.add_child(sub_spacer)
	_fixture_label = _label("界面占位 · 非真实数据", 13, C_GOLD_DIM)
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

	var map_host: Control = Control.new()
	map_host.name = "MapHost"
	map_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	map_host.size_flags_vertical = Control.SIZE_EXPAND_FILL
	map_host.clip_contents = true
	map_panel.add_child(map_host)

	_map_view = MapView.new()
	_map_view.name = "MapView"
	map_host.add_child(_map_view)
	_map_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_map_view.map_hovered.connect(_on_map_hovered)
	_map_view.map_clicked.connect(_on_map_clicked)
	_map_view.view_changed.connect(_on_map_view_changed)

	# 图例/图层覆叠层：STOP 拦截鼠标，完全不透传给地图（W2-01 回归 + D-W2-06）。
	_legend_overlay = PanelContainer.new()
	_legend_overlay.name = "LegendOverlay"
	_legend_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_legend_overlay.add_theme_stylebox_override("panel", _legend_style())
	map_host.add_child(_legend_overlay)
	_legend_overlay.anchor_left = 1.0
	_legend_overlay.anchor_right = 1.0
	_legend_overlay.anchor_top = 0.0
	_legend_overlay.anchor_bottom = 0.0
	_legend_overlay.offset_left = -344.0
	_legend_overlay.offset_right = -14.0
	_legend_overlay.offset_top = 14.0
	_legend_overlay.offset_bottom = 14.0
	_legend_overlay.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_legend_overlay.grow_vertical = Control.GROW_DIRECTION_END

	_legend_vbox = VBoxContainer.new()
	_legend_vbox.name = "LegendContent"
	_legend_vbox.add_theme_constant_override("separation", 3)
	_legend_vbox.mouse_filter = Control.MOUSE_FILTER_STOP
	_legend_overlay.add_child(_legend_vbox)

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

	var footer: Label = _label("只读浏览 · 无治理操作入口 · 图层开关只改本地显示，不读写规则/存档/网络 · W2-02 占位夹具页，正式外壳留 W2-04。", 12, C_GREY)
	col.add_child(footer)


func _apply_fixture(result: Dictionary) -> bool:
	if not bool(result.get("ok", false)):
		_provider_error = str(result.get("error", "未知夹具错误"))
		_current_fixture = ""
		_map_view.clear_view_data(true)
		_populate_provider_error(_provider_error)
		_fixture_label.text = "占位夹具加载失败"
		return false
	var data: Dictionary = result["data"] as Dictionary
	_provider_error = ""
	_current_fixture = str(result.get("source_path", ""))
	_map_view.set_view_data(data, true)
	_populate_legend(data, _current_fixture)
	_fixture_label.text = "占位夹具 · fixture=true · 只读"
	_hover_label.text = "光标：移入地图查看"
	_click_label.text = "点击：尚未点击"
	_refresh_camera_labels()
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


func _clear_legend_children() -> void:
	for c in _legend_vbox.get_children():
		_legend_vbox.remove_child(c)
		c.queue_free()
	_layer_buttons.clear()


func _populate_provider_error(message: String) -> void:
	_clear_legend_children()
	_legend_vbox.add_child(_label("图层与图例不可用", 14, C_GOLD))
	var err: Label = _label("夹具加载失败：%s" % message, 12, Color("#ffb4a8"))
	err.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	err.custom_minimum_size = Vector2(300, 0)
	_legend_vbox.add_child(err)


func _populate_legend(data: Dictionary, source_path: String) -> void:
	_clear_legend_children()
	var legend: Dictionary = data.get("legend", {}) as Dictionary
	# 标题行。
	var head: HBoxContainer = HBoxContainer.new()
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_legend_vbox.add_child(head)
	var head_title: Label = _label("图层与图例", 15, C_GOLD)
	head.add_child(head_title)
	var head_spacer: Control = Control.new()
	head_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_child(head_spacer)
	var badge: Label = _label("W2 占位", 11, C_GOLD_DIM)
	head.add_child(badge)

	var hint: Label = _label("只切换本地显示，不改规则状态。", 12, C_DIM)
	_legend_vbox.add_child(hint)

	_legend_vbox.add_child(_label("显示图层", 12, C_GOLD_DIM))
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
		cb.text = str(ld.get("label", lid))
		cb.button_pressed = true
		cb.focus_mode = Control.FOCUS_NONE
		cb.add_theme_font_size_override("font_size", 12)
		cb.add_theme_color_override("font_color", C_TEXT)
		cb.add_theme_color_override("font_hover_color", Color("#fff0cf"))
		cb.add_theme_color_override("font_pressed_color", C_TEXT)
		cb.add_theme_color_override("font_hover_pressed_color", Color("#fff0cf"))
		cb.tooltip_text = "仅切换本地显示：%s（不改规则/数据/存档）" % str(ld.get("label", lid))
		cb.toggled.connect(_on_layer_toggled.bind(lid))
		layer_grid.add_child(cb)
		_layer_buttons[lid] = cb

	# 季节色图例（占位）：四种覆盖色 + 当季天气字样，与地图左下角当季徽标对应。
	_legend_vbox.add_child(_label("季候色（占位）", 12, C_GOLD_DIM))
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
		swatch.custom_minimum_size = Vector2(10, 10)
		swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
		srow.add_child(swatch)
		var slabel: String = "%s·%s" % [str(sd.get("label", skey)), str(sd.get("weather", ""))]
		var sl: Label = _label(slabel, 12, C_TEXT)
		sl.tooltip_text = "%s 覆色 %s（占位，仅视觉效果）" % [str(sd.get("name", skey)), str(sd.get("overlay_color", ""))]
		srow.add_child(sl)
		season_grid.add_child(srow)

	_legend_vbox.add_child(_label("标记图例（形状 + 颜色）", 12, C_GOLD_DIM))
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
		swatch.custom_minimum_size = Vector2(10, 10)
		swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(swatch)
		var kl: Label = _label("%s  %s" % [str(kd.get("symbol", "·")), str(kd.get("label", kind))], 12, C_TEXT)
		row.add_child(kl)
		kind_grid.add_child(row)

	_source_label = _label("数据：%s · fixture=true · read_only=true" % source_path, 11, C_GREY)
	_source_label.name = "SourceNote"
	_source_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_source_label.custom_minimum_size = Vector2(300, 0)
	_source_label.tooltip_text = str(data.get("notice", ""))
	_legend_vbox.add_child(_source_label)


func _on_layer_toggled(pressed: bool, layer_id: String) -> void:
	if _map_view == null:
		return
	_map_view.set_layer_visible(layer_id, pressed)


func _grid_of(world_pos: Vector2) -> Vector2i:
	var tp: float = float(_map_view.map_tile_px())
	return Vector2i(int(floor(world_pos.x / tp)), int(floor(world_pos.y / tp)))


func _on_map_hovered(_screen_pos: Vector2, world_pos: Vector2) -> void:
	var g: Vector2i = _grid_of(world_pos)
	_hover_label.text = "光标：格 (%d, %d)" % [g.x, g.y]


func _on_map_clicked(_screen_pos: Vector2, world_pos: Vector2) -> void:
	var g: Vector2i = _grid_of(world_pos)
	_click_label.text = "点击：格 (%d, %d) · 仅发坐标" % [g.x, g.y]


func _on_map_view_changed() -> void:
	_refresh_camera_labels()


func _refresh_camera_labels() -> void:
	if _map_view == null or _map_view.camera == null:
		return
	if _zoom_label != null:
		_zoom_label.text = "缩放 %d×" % int(_map_view.camera.zoom_level)
	if _center_label != null:
		var c: Vector2 = _map_view.camera.center_world_px
		_center_label.text = "中心 (%.0f, %.0f)" % [c.x, c.y]
