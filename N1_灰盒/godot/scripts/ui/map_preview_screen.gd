extends Control
## W2-01 页面预览：只读 2D 占位地图 + 镜头/输入自测。
## 这里没有建造、征兵、调税、任免、出兵或任何治理按钮；也不读写游戏规则状态。
## W2-04 的 GameShell 会接管正式入口；本页在 W2-01~03 作为地图视口的可视测试页。

const MapView = preload("res://godot/scripts/ui/map/map_view.gd")

const C_BG := Color("#091019")
const C_PANEL := Color("#101b28")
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
var _zoom_label: Label
var _center_label: Label
var _hover_label: Label
var _click_label: Label


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = _make_theme()
	_build_ui()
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
	sb.bg_color = Color(0.045, 0.082, 0.12, 0.94)
	sb.border_color = Color(0.72, 0.59, 0.37, 0.48)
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

	# 顶栏：品牌与工序标识。
	var title_row: HBoxContainer = HBoxContainer.new()
	col.add_child(title_row)
	title_row.add_child(_label("春秋 · 天意纪", 30, C_GOLD))
	var title_spacer: Control = Control.new()
	title_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title_row.add_child(title_spacer)
	title_row.add_child(_label("N1 灰盒 · W2-01", 14, C_GOLD_DIM))

	var sub_row: HBoxContainer = HBoxContainer.new()
	col.add_child(sub_row)
	sub_row.add_child(_label("2D 灰盒地图 · 镜头与输入自测", 16, C_TEXT))
	var sub_spacer: Control = Control.new()
	sub_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sub_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sub_row.add_child(sub_spacer)
	sub_row.add_child(_label("只读占位图 · 非正式地图数据", 13, C_DIM))

	var rule: ColorRect = ColorRect.new()
	rule.color = Color(0.82, 0.68, 0.42, 0.30)
	rule.custom_minimum_size = Vector2(0, 1)
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(rule)

	# 地图容器：占满中间；PanelContainer 只画外框，内容区由 _map_host 填满。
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

	# 图例/提示叠层：mouse_filter=STOP，拦截此区域内的鼠标事件，不透传给地图。
	var legend: PanelContainer = PanelContainer.new()
	legend.name = "LegendOverlay"
	legend.mouse_filter = Control.MOUSE_FILTER_STOP
	legend.add_theme_stylebox_override("panel", _legend_style())
	map_host.add_child(legend)
	legend.anchor_left = 1.0
	legend.anchor_right = 1.0
	legend.anchor_top = 0.0
	legend.anchor_bottom = 0.0
	legend.offset_left = -292.0
	legend.offset_right = -14.0
	legend.offset_top = 14.0
	legend.offset_bottom = 166.0
	legend.grow_horizontal = Control.GROW_DIRECTION_BEGIN

	var legend_col: VBoxContainer = VBoxContainer.new()
	legend_col.add_theme_constant_override("separation", 4)
	legend_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	legend.add_child(legend_col)
	legend_col.add_child(_label("只读占位地图", 14, C_GOLD))
	legend_col.add_child(_label("拖拽 / WASD / 方向键：平移", 13, C_TEXT))
	legend_col.add_child(_label("滚轮：1× · 2× · 3×（以光标为锚点）", 13, C_TEXT))
	legend_col.add_child(_label("边界自动夹紧；此面板拦截鼠标事件", 12, C_DIM))
	legend_col.add_child(_label("色块仅为占位，不代表正式地形或势力", 12, C_GREY))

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

	var footer: Label = _label("只读浏览 · 无任何治理操作入口 · W2-01 仅交付镜头、坐标信号与占位渲染；拾取/详情卡留 W2-03，外壳与 8 页留 W2-04。", 12, C_GREY)
	col.add_child(footer)


func _grid_of(world_pos: Vector2) -> Vector2i:
	return Vector2i(int(floor(world_pos.x / float(MapView.TILE_PX))), int(floor(world_pos.y / float(MapView.TILE_PX))))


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
