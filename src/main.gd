extends Control
## 《天意纪》第一版：一位国君、四事一法、三年之期。
## 界面只做呈现和收集意愿；合法性、结算、存档结构均以规则层为准。

const Content = preload("res://src/content.gd")
const Rules = preload("res://src/rules.gd")
const OfflineBrain = preload("res://src/offline_brain.gd")
const OnlineBrain = preload("res://src/online_brain.gd")
const DragonFlash = preload("res://src/dragon_flash.gd")
const DreamChat = preload("res://src/dream_chat.gd")
const LlmProtocol = preload("res://src/llm_protocol.gd")

const SAVE_PATH := "user://meow_chunqiu_save.json"
const EXPORT_PATH := "user://天意录.md"
const AI_SETTINGS_PATH := "user://meow_chunqiu_ai.json"
const NATION_ORDER: Array[String] = ["qin", "jin", "qi", "chu"]
const DIR_ORDER: Array[String] = ["military", "diplomacy", "economy", "education"]
const RATING_ORDER: Array[String] = ["满意", "尚可", "离谱"]

const C_BG := Color("#0e141d")
const C_PANEL := Color("#151d29")
const C_PANEL_2 := Color("#1a2433")
const C_BORDER := Color("#2a3648")
const C_BORDER_GOLD := Color("#6e5837")
const C_GOLD := Color("#d6a85a")
const C_GOLD_BRIGHT := Color("#f0c87a")
const C_GOLD_DIM := Color("#a48556")
const C_TEXT := Color("#ede5d8")
const C_MUTED := Color("#9ba5b2")
const C_DIM := Color("#758192")
const C_GREEN := Color("#8fb190")
const C_RED := Color("#d07a6a")
const C_BLUE := Color("#78a5b3")
const C_DARK := Color("#1a1309")


class InkBackground extends Control:
	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		resized.connect(queue_redraw)

	func _draw() -> void:
		var w: float = size.x
		var h: float = size.y
		# 淡淡的日轮与云气
		draw_circle(Vector2(w * 0.80, h * 0.20), 170.0, Color(0.80, 0.58, 0.30, 0.032))
		draw_circle(Vector2(w * 0.80, h * 0.20), 102.0, Color(0.86, 0.64, 0.34, 0.050))
		draw_arc(Vector2(w * 0.80, h * 0.20), 136.0, -1.2, 1.4, 40, Color(0.86, 0.68, 0.42, 0.10), 1.5, true)
		# 远山三重
		for layer in range(3):
			var pts: PackedVector2Array = PackedVector2Array()
			var base_y: float = h * (0.78 + 0.055 * layer)
			var amp: float = (52.0 - 11.0 * layer) * (h / 800.0)
			var freq: float = 2.2 + 0.65 * layer
			var shift: float = layer * 0.9
			for i in range(49):
				var u: float = float(i) / 48.0
				var ridge: float = sin(u * PI * freq + shift) * amp + sin(u * PI * (freq * 0.47) + layer * 2.1) * amp * 0.36
				pts.append(Vector2(u * w, base_y - ridge))
			pts.append(Vector2(w, h))
			pts.append(Vector2(0, h))
			var fill: Color = Color(0.045 + 0.012 * layer, 0.060 + 0.012 * layer, 0.086 + 0.014 * layer, 0.76 - 0.17 * layer)
			draw_colored_polygon(pts, fill)
		# 底部水纹
		for i in range(4):
			var pts2: PackedVector2Array = PackedVector2Array()
			for j in range(41):
				var u2: float = float(j) / 40.0
				var y: float = h * (0.88 + i * 0.03) + sin(u2 * TAU * (1.6 + i * 0.4) + i * 1.7) * (4.0 + i * 1.5)
				pts2.append(Vector2(u2 * w, y))
			draw_polyline(pts2, Color(0.56, 0.62, 0.66, 0.055 + i * 0.01), 1.2, true)


var state: Dictionary = {}
var game_active: bool = false
var mode: String = "setup"
var _tiers: Dictionary = {}
var _advice_index: int = 1
var _forecast: Dictionary = {}
var _current_plan: Dictionary = {}
var _last_archive: Dictionary = {}
var _plan_note: String = ""
var _online_busy: bool = false
var _ollama_models: Array[String] = []
var _saved_model: String = ""
var _model_probing: bool = false
var _dream_sealed: String = ""
var _dream_reaction: String = ""
var _dream_transcript: Array = []
var _dream_busy: bool = false
var _dream_pending_opening: bool = false
var _dream_draft: String = ""
var _dream_input: LineEdit
var _dream_send_button: Button
var _dream_node: Node

var _font: SystemFont
var _root_margin: MarginContainer
var _hud: PanelContainer
var _year_label: Label
var _stat_captions: Dictionary = {}
var _stat_labels: Dictionary = {}
var _notice_label: Label
var _scroll: ScrollContainer
var _scene: VBoxContainer
var _tray: PanelContainer
var _archive_button: Button
var _ollama_toggle: CheckButton
var _model_option: OptionButton
var _ollama_url_edit: LineEdit
var _ollama_status_label: Label
var _ollama_refresh_button: Button
var _modal_layer: Control
var _modal_title: Label
var _modal_body: Label
var _modal_scroll: ScrollContainer
var _modal_confirm: Button
var _online_node: Node
var _model_list_http: HTTPRequest


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	get_window().min_size = Vector2i(1180, 760)
	randomize()
	_build_theme()
	_build_background()
	_build_ui()
	_build_modal()
	_online_node = OnlineBrain.new()
	add_child(_online_node)
	_online_node.plan_ready.connect(_on_online_plan_ready)
	_online_node.plan_failed.connect(_on_online_failed)
	_dream_node = DreamChat.new()
	add_child(_dream_node)
	_dream_node.reply_ready.connect(_on_dream_reply)
	_dream_node.reply_failed.connect(_on_dream_failed)
	_model_list_http = HTTPRequest.new()
	_model_list_http.timeout = 4.0
	add_child(_model_list_http)
	_model_list_http.request_completed.connect(_on_models_request_completed)
	_load_ollama_settings()
	_resume_or_setup()


func _build_theme() -> void:
	_font = SystemFont.new()
	_font.font_names = PackedStringArray(["Microsoft YaHei UI", "Microsoft YaHei", "SimHei", "KaiTi", "Noto Sans CJK SC", "PingFang SC", "sans-serif"])
	var t: Theme = Theme.new()
	t.default_font = _font
	t.default_font_size = 16
	theme = t


func _build_background() -> void:
	var gradient: Gradient = Gradient.new()
	gradient.colors = PackedColorArray([Color("#1a2535"), Color("#111823"), Color("#0b1017")])
	gradient.offsets = PackedFloat32Array([0.0, 0.52, 1.0])
	var tex: GradientTexture2D = GradientTexture2D.new()
	tex.gradient = gradient
	tex.width = 256
	tex.height = 256
	tex.fill_from = Vector2(0.0, 0.0)
	tex.fill_to = Vector2(0.85, 1.0)
	var base: TextureRect = TextureRect.new()
	base.texture = tex
	base.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	base.stretch_mode = TextureRect.STRETCH_SCALE
	base.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	base.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(base)
	var ink: InkBackground = InkBackground.new()
	ink.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(ink)


func _build_ui() -> void:
	_root_margin = MarginContainer.new()
	_root_margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root_margin.add_theme_constant_override("margin_left", 34)
	_root_margin.add_theme_constant_override("margin_right", 34)
	_root_margin.add_theme_constant_override("margin_top", 20)
	_root_margin.add_theme_constant_override("margin_bottom", 16)
	add_child(_root_margin)
	var root_vbox: VBoxContainer = VBoxContainer.new()
	root_vbox.add_theme_constant_override("separation", 8)
	root_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_root_margin.add_child(root_vbox)
	_build_hud(root_vbox)

	_notice_label = Label.new()
	_notice_label.visible = false
	_notice_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_notice_label.add_theme_font_size_override("font_size", 13)
	_notice_label.add_theme_color_override("font_color", C_GOLD_BRIGHT)
	_notice_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root_vbox.add_child(_notice_label)

	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	root_vbox.add_child(_scroll)

	var pad: MarginContainer = MarginContainer.new()
	pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pad.add_theme_constant_override("margin_left", 10)
	pad.add_theme_constant_override("margin_top", 6)
	pad.add_theme_constant_override("margin_right", 14)
	pad.add_theme_constant_override("margin_bottom", 18)
	_scroll.add_child(pad)
	_scene = VBoxContainer.new()
	_scene.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scene.add_theme_constant_override("separation", 15)
	pad.add_child(_scene)

	_build_tray(root_vbox)


func _build_hud(parent: VBoxContainer) -> void:
	_hud = PanelContainer.new()
	_hud.add_theme_stylebox_override("panel", _style(C_PANEL, C_BORDER, 14, 1, 18, 12, 18, 12))
	parent.add_child(_hud)
	var hbox: HBoxContainer = HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 12)
	_hud.add_child(hbox)
	var title_col: VBoxContainer = VBoxContainer.new()
	title_col.custom_minimum_size = Vector2(236, 0)
	title_col.add_theme_constant_override("separation", 2)
	hbox.add_child(title_col)
	var title: Label = _make_label("春秋 · 天意纪", 27, C_GOLD_BRIGHT, false, false)
	title_col.add_child(title)
	_year_label = _make_label("待立国", 13, C_MUTED, false, false)
	title_col.add_child(_year_label)
	var spacer: Control = Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hbox.add_child(spacer)
	_stat_captions["grain"] = "仓廪"
	_stat_captions["military"] = "甲兵"
	_stat_captions["support"] = "民心"
	_stat_captions["power"] = "国势"
	_stat_captions["rival"] = "对手霸势"
	for key in ["grain", "military", "support", "power", "rival"]:
		var stat_panel: PanelContainer = PanelContainer.new()
		stat_panel.custom_minimum_size = Vector2(112, 0)
		stat_panel.add_theme_stylebox_override("panel", _style(Color("#101823"), Color("#263447"), 9, 1, 11, 6, 11, 6))
		hbox.add_child(stat_panel)
		var col: VBoxContainer = VBoxContainer.new()
		col.add_theme_constant_override("separation", 0)
		stat_panel.add_child(col)
		var cap: Label = _make_label(str(_stat_captions[key]), 11, C_DIM, false, false)
		col.add_child(cap)
		_stat_captions[key + "_label"] = cap
		var value: Label = _make_label("—", 22, C_TEXT, false, false)
		col.add_child(value)
		_stat_labels[key] = value


func _build_tray(parent: VBoxContainer) -> void:
	_tray = PanelContainer.new()
	_tray.add_theme_stylebox_override("panel", _style(Color("#121a25"), Color("#263143"), 12, 1, 14, 9, 14, 9))
	_tray.visible = false
	parent.add_child(_tray)
	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 5)
	_tray.add_child(vbox)
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	vbox.add_child(row)
	_archive_button = _make_button("天意录（0）", false, 14, 34)
	_archive_button.custom_minimum_size.x = 126
	_archive_button.pressed.connect(_open_archive)
	row.add_child(_archive_button)
	var power_hint: Label = _make_label("离线规则脑就绪", 12, C_DIM, false, false)
	power_hint.name = "PowerHint"
	row.add_child(power_hint)
	var spacer: Control = Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)
	var brain_label: Label = _make_label("议政脑", 12, C_DIM, false, false)
	brain_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(brain_label)
	_ollama_toggle = CheckButton.new()
	_ollama_toggle.text = "LM Studio 国君"
	_ollama_toggle.tooltip_text = "开启后，由所选本地 LM Studio 模型扮演国君：临朝议政与托梦密谈会调用它。连接失败或输出不合法会自动改用离线规则脑。"
	_ollama_toggle.add_theme_font_size_override("font_size", 13)
	_ollama_toggle.add_theme_color_override("font_color", C_TEXT)
	_ollama_toggle.add_theme_color_override("font_hover_color", C_GOLD_BRIGHT)
	_ollama_toggle.add_theme_color_override("font_pressed_color", C_GOLD_BRIGHT)
	_ollama_toggle.add_theme_color_override("font_hover_pressed_color", C_GOLD_BRIGHT)
	_ollama_toggle.add_theme_color_override("font_focus_color", C_GOLD_BRIGHT)
	_ollama_toggle.toggled.connect(_on_ollama_toggle)
	row.add_child(_ollama_toggle)
	_model_option = OptionButton.new()
	_model_option.custom_minimum_size = Vector2(190, 34)
	_model_option.add_theme_font_size_override("font_size", 13)
	_model_option.add_theme_color_override("font_color", C_TEXT)
	_model_option.add_theme_color_override("font_hover_color", C_GOLD_BRIGHT)
	_model_option.add_theme_color_override("font_pressed_color", C_GOLD_BRIGHT)
	_model_option.add_theme_color_override("font_focus_color", C_GOLD_BRIGHT)
	_model_option.add_theme_color_override("font_disabled_color", C_DIM)
	_model_option.add_theme_stylebox_override("normal", _style(Color("#0e1621"), Color("#334155"), 8, 1, 10, 5, 10, 5))
	_model_option.add_theme_stylebox_override("hover", _style(Color("#172334"), C_BORDER_GOLD, 8, 1, 10, 5, 10, 5))
	_model_option.add_theme_stylebox_override("pressed", _style(Color("#0e1621"), C_GOLD, 8, 1, 10, 5, 10, 5))
	_model_option.add_theme_stylebox_override("disabled", _style(Color("#10161f"), Color("#222c3a"), 8, 1, 10, 5, 10, 5))
	_model_option.add_item("离线规则脑")
	_model_option.disabled = true
	_model_option.item_selected.connect(_on_model_selected)
	row.add_child(_model_option)
	_ollama_refresh_button = _make_button("刷新", false, 13, 34)
	_ollama_refresh_button.custom_minimum_size.x = 66
	_ollama_refresh_button.pressed.connect(_on_refresh_models)
	row.add_child(_ollama_refresh_button)
	_ollama_url_edit = LineEdit.new()
	_ollama_url_edit.custom_minimum_size = Vector2(190, 34)
	_ollama_url_edit.text = LlmProtocol.DEFAULT_BASE_URL
	_ollama_url_edit.placeholder_text = "LM Studio 地址（…/v1）"
	_ollama_url_edit.add_theme_font_size_override("font_size", 12)
	_ollama_url_edit.add_theme_color_override("font_color", C_TEXT)
	_ollama_url_edit.add_theme_color_override("font_placeholder_color", C_DIM)
	_ollama_url_edit.add_theme_color_override("caret_color", C_GOLD)
	_ollama_url_edit.add_theme_stylebox_override("normal", _style(Color("#0e1621"), Color("#334155"), 8, 1, 10, 5, 10, 5))
	_ollama_url_edit.add_theme_stylebox_override("focus", _style(Color("#101a28"), C_GOLD_DIM, 8, 1, 10, 5, 10, 5))
	_ollama_url_edit.text_submitted.connect(_on_url_submitted)
	row.add_child(_ollama_url_edit)
	_ollama_status_label = _make_label("正在探测本机 LM Studio…（不联网也可游玩）", 11, C_DIM, false, false)
	_ollama_status_label.clip_text = true
	vbox.add_child(_ollama_status_label)


func _build_modal() -> void:
	_modal_layer = Control.new()
	_modal_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_modal_layer.visible = false
	_modal_layer.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_modal_layer)
	var dim: ColorRect = ColorRect.new()
	dim.color = Color(0.015, 0.02, 0.03, 0.78)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_modal_layer.add_child(dim)
	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_modal_layer.add_child(center)
	var panel: PanelContainer = PanelContainer.new()
	panel.custom_minimum_size = Vector2(850, 610)
	panel.add_theme_stylebox_override("panel", _style(Color("#161f2d"), C_BORDER_GOLD, 16, 1, 24, 20, 24, 18))
	center.add_child(panel)
	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	panel.add_child(vbox)
	_modal_title = _make_label("《天意录》", 25, C_GOLD_BRIGHT, false, false)
	vbox.add_child(_modal_title)
	var line: ColorRect = ColorRect.new()
	line.color = Color("#3a3b40")
	line.custom_minimum_size = Vector2(0, 1)
	vbox.add_child(line)
	_modal_scroll = ScrollContainer.new()
	_modal_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_modal_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vbox.add_child(_modal_scroll)
	_modal_body = _make_label("", 14, C_TEXT, true, true)
	_modal_body.add_theme_constant_override("line_spacing", 4)
	_modal_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_modal_scroll.add_child(_modal_body)
	var bottom: HBoxContainer = HBoxContainer.new()
	vbox.add_child(bottom)
	var spacer: Control = Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom.add_child(spacer)
	_modal_confirm = _make_button("合卷", true, 15, 40)
	_modal_confirm.custom_minimum_size.x = 140
	_modal_confirm.pressed.connect(_hide_modal)
	bottom.add_child(_modal_confirm)


func _style(bg: Color, border: Color, radius: int = 12, border_w: int = 1, ml: int = 16, mt: int = 12, mr: int = 16, mb: int = 12) -> StyleBoxFlat:
	var s: StyleBoxFlat = StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.border_width_left = border_w
	s.border_width_top = border_w
	s.border_width_right = border_w
	s.border_width_bottom = border_w
	s.corner_radius_top_left = radius
	s.corner_radius_top_right = radius
	s.corner_radius_bottom_left = radius
	s.corner_radius_bottom_right = radius
	s.content_margin_left = ml
	s.content_margin_top = mt
	s.content_margin_right = mr
	s.content_margin_bottom = mb
	return s


func _make_label(text: String, font_size: int = 16, color: Color = C_TEXT, wrap: bool = true, expand: bool = true) -> Label:
	var label: Label = Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	if wrap:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.add_theme_constant_override("line_spacing", 3)
	if expand:
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return label


func _make_button(text: String, primary: bool = false, font_size: int = 16, min_height: float = 44.0) -> Button:
	var b: Button = Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, min_height)
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.add_theme_font_size_override("font_size", font_size)
	b.focus_mode = Control.FOCUS_ALL
	if primary:
		b.add_theme_stylebox_override("normal", _style(Color("#d1a355"), Color("#edc67a"), 10, 1, 22, 10, 22, 10))
		b.add_theme_stylebox_override("hover", _style(Color("#e4b86a"), Color("#ffe1a3"), 10, 1, 22, 10, 22, 10))
		b.add_theme_stylebox_override("pressed", _style(Color("#b68b42"), Color("#d9b064"), 10, 1, 22, 10, 22, 10))
		b.add_theme_stylebox_override("focus", _style(Color("#e4b86a"), Color("#fff0c4"), 10, 2, 22, 10, 22, 10))
		b.add_theme_stylebox_override("disabled", _style(Color("#5b513c"), Color("#6b5d42"), 10, 1, 22, 10, 22, 10))
		b.add_theme_color_override("font_color", C_DARK)
		b.add_theme_color_override("font_hover_color", C_DARK)
		b.add_theme_color_override("font_pressed_color", Color("#120d06"))
		b.add_theme_color_override("font_focus_color", C_DARK)
		b.add_theme_color_override("font_disabled_color", Color("#9b927f"))
	else:
		b.add_theme_stylebox_override("normal", _style(Color("#1a2433"), Color("#38465a"), 10, 1, 18, 9, 18, 9))
		b.add_theme_stylebox_override("hover", _style(Color("#233247"), C_BORDER_GOLD, 10, 1, 18, 9, 18, 9))
		b.add_theme_stylebox_override("pressed", _style(Color("#121a26"), C_GOLD, 10, 1, 18, 9, 18, 9))
		b.add_theme_stylebox_override("focus", _style(Color("#223044"), C_GOLD_BRIGHT, 10, 2, 18, 9, 18, 9))
		b.add_theme_stylebox_override("disabled", _style(Color("#121924"), Color("#243040"), 10, 1, 18, 9, 18, 9))
		b.add_theme_color_override("font_color", C_TEXT)
		b.add_theme_color_override("font_hover_color", C_GOLD_BRIGHT)
		b.add_theme_color_override("font_pressed_color", C_GOLD_BRIGHT)
		b.add_theme_color_override("font_focus_color", C_GOLD_BRIGHT)
		b.add_theme_color_override("font_disabled_color", C_DIM)
	return b


func _make_toggle_button(text: String, font_size: int = 14, min_height: float = 38.0) -> Button:
	var b: Button = Button.new()
	b.text = text
	b.toggle_mode = true
	b.custom_minimum_size = Vector2(0, min_height)
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.add_theme_font_size_override("font_size", font_size)
	b.add_theme_stylebox_override("normal", _style(Color("#1a2433"), Color("#38465a"), 10, 1, 18, 8, 18, 8))
	b.add_theme_stylebox_override("hover", _style(Color("#233247"), C_BORDER_GOLD, 10, 1, 18, 8, 18, 8))
	b.add_theme_stylebox_override("pressed", _style(Color("#d1a355"), Color("#edc67a"), 10, 1, 18, 8, 18, 8))
	b.add_theme_stylebox_override("hover_pressed", _style(Color("#e2b568"), Color("#ffe1a3"), 10, 1, 18, 8, 18, 8))
	b.add_theme_stylebox_override("focus", _style(Color("#223044"), C_GOLD_BRIGHT, 10, 2, 18, 8, 18, 8))
	b.add_theme_color_override("font_color", C_TEXT)
	b.add_theme_color_override("font_hover_color", C_GOLD_BRIGHT)
	b.add_theme_color_override("font_pressed_color", C_DARK)
	b.add_theme_color_override("font_hover_pressed_color", C_DARK)
	b.add_theme_color_override("font_focus_color", C_TEXT)
	return b


func _card(parent: Node, bg: Color = C_PANEL, border: Color = C_BORDER, ml: int = 18, mt: int = 16, mr: int = 18, mb: int = 16) -> VBoxContainer:
	var panel: PanelContainer = PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", _style(bg, border, 12, 1, ml, mt, mr, mb))
	parent.add_child(panel)
	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", 8)
	panel.add_child(vbox)
	return vbox


func _badge(text: String, bg: Color, fg: Color, font_size: int = 13) -> PanelContainer:
	var p: PanelContainer = PanelContainer.new()
	p.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	p.add_theme_stylebox_override("panel", _style(bg, bg.lightened(0.18), 20, 1, 11, 4, 11, 4))
	var l: Label = _make_label(text, font_size, fg, false, false)
	p.add_child(l)
	return p


func _signed(value: int) -> String:
	return ("+%d" % value) if value > 0 else str(value)


func _add_hero(parent: Node, kicker: String, title: String, subtitle: String) -> void:
	var wrap: VBoxContainer = VBoxContainer.new()
	wrap.add_theme_constant_override("separation", 5)
	wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(wrap)
	var k: Label = _make_label(kicker, 13, C_GOLD, false, false)
	wrap.add_child(k)
	var t: Label = _make_label(title, 30, C_TEXT, true, true)
	wrap.add_child(t)
	if subtitle != "":
		var s: Label = _make_label(subtitle, 15, C_MUTED, true, true)
		wrap.add_child(s)


func _clear_scene() -> void:
	for child in _scene.get_children():
		_scene.remove_child(child)
		child.queue_free()


func _render_scene(reset_scroll: bool = false) -> void:
	var keep_scroll: int = _scroll.scroll_vertical
	_clear_scene()
	_update_hud()
	_update_tray()
	match mode:
		"setup":
			_build_setup()
		"divination":
			_build_divination()
		"divination_result":
			_build_divination_result()
		"govern":
			_build_govern()
		"report":
			_build_report()
		"final":
			_build_final()
		_:
			_build_setup()
	_scroll.set_deferred("scroll_vertical", 0 if reset_scroll else keep_scroll)
	if mode == "report":
		_maybe_play_dragon()


func _update_hud() -> void:
	if not game_active or state.is_empty():
		_year_label.text = "待立国"
		for key in _stat_labels.keys():
			_stat_labels[key].text = "—"
		(_stat_captions["rival_label"] as Label).text = "对手霸势"
		return
	var display_year: int = int(state.get("year", Content.START_YEAR))
	var phase_text: String = "春祀问卜"
	if mode == "divination_result":
		phase_text = "卜辞已录"
	elif mode == "govern":
		phase_text = "临朝议政"
	elif mode == "report":
		phase_text = "岁末复盘"
		display_year = int(_last_archive.get("year", display_year))
	elif mode == "final":
		phase_text = "终局"
		display_year = int(state.get("ending", {}).get("year", int(state.get("year", display_year)) - 1))
	_year_label.text = "公元前%d年 · %s" % [abs(display_year), phase_text]
	(_stat_labels["grain"] as Label).text = str(int(state.get("grain", 0)))
	(_stat_labels["military"] as Label).text = str(int(state.get("military", 0)))
	(_stat_labels["support"] as Label).text = str(int(state.get("support", 0)))
	(_stat_labels["power"] as Label).text = str(Rules.power(state))
	(_stat_labels["rival"] as Label).text = "%s %d" % [str(state.get("rival_name", "对手")), int(state.get("rival_score", 0))]
	(_stat_captions["rival_label"] as Label).text = "对手霸势"
	(_stat_captions["rival_label"] as Label).modulate = Color.WHITE
	# 国君名与国名放在年份提示的 tooltip 里，顶部保持克制。
	_year_label.tooltip_text = "%s · %s · %s" % [str(state.get("name", "")), str(state.get("ruler", "")), str(state.get("epithet", ""))]
	(_stat_labels["rival"] as Label).add_theme_font_size_override("font_size", 19 if str(state.get("rival_name", "对手")).length() > 1 else 21)


func _update_tray() -> void:
	_tray.visible = game_active and not state.is_empty()
	if not _tray.visible:
		return
	var count: int = state.get("annotations", []).size()
	_archive_button.text = "天意录（%d）" % count
	var hint: Label = _tray.find_child("PowerHint", true, false) as Label
	if hint != null:
		if _ollama_toggle != null and _ollama_toggle.button_pressed and not _ollama_models.is_empty():
			hint.text = "LM Studio 国君已开启（失败自动回退离线）"
		else:
			hint.text = "离线规则脑就绪 · 不联网也可玩"


func _set_notice(text: String) -> void:
	if _notice_label == null:
		return
	_notice_label.text = text
	_notice_label.visible = text.strip_edges() != ""


func _default_tiers() -> Dictionary:
	var tiers: Dictionary = {}
	for dir in DIR_ORDER:
		tiers[dir] = 0
	return tiers


func _tier_points_used() -> int:
	var used: int = 0
	for dir in DIR_ORDER:
		used += Rules.tier_cost(int(_tiers.get(dir, 0)))
	return used


# ───────────────────────── 立国 ─────────────────────────

func _build_setup() -> void:
	_add_hero(_scene, "天意在上 · 国君在朝 · 君执其要", "你定其兆，国君谋其政",
		"这不是操作三位下属，而是与一位有自己秉性的国君共治一国。你以龟卜定方向、以筮卜提建议；他有权从合法之议中加权、偏离，甚至让你在岁末对不上账。")
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 13)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scene.add_child(row)
	for nid in NATION_ORDER:
		var nation: Dictionary = Content.NATIONS[nid]
		var card: VBoxContainer = _card(row, Color("#161f2c"), Color("#2d3a4d"), 16, 16, 16, 16)
		var panel: PanelContainer = card.get_parent()
		panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
		card.add_child(_make_label(str(nation["epithet"]), 12, C_GOLD, false, false))
		var name_row: HBoxContainer = HBoxContainer.new()
		name_row.add_theme_constant_override("separation", 8)
		card.add_child(name_row)
		name_row.add_child(_make_label(str(nation["name"]), 30, C_TEXT, false, false))
		var ruler_name: Label = _make_label(str(nation["ruler"]), 14, C_MUTED, false, false)
		ruler_name.size_flags_vertical = Control.SIZE_SHRINK_END
		name_row.add_child(ruler_name)
		card.add_child(_make_label(str(nation["persona"]), 14, C_GOLD_BRIGHT, false, false))
		card.add_child(_make_label(str(nation["intro"]), 14, C_MUTED, true, true))
		var spacer: Control = Control.new()
		spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
		card.add_child(spacer)
		var stat_line: String = "粮与仓 %d  ·  兵 %d  ·  民心 %d" % [int(nation["grain"]), int(nation["military"]), int(nation["support"])]
		card.add_child(_make_label(stat_line, 13, C_TEXT, false, false))
		card.add_child(_make_label("强邻：%s %d" % [str(nation["rival_name"]), int(nation["rival_score"])], 12, C_DIM, false, false))
		var btn: Button = _make_button("以此国立国", true, 15, 40)
		btn.pressed.connect(_start_new_game.bind(nid))
		card.add_child(btn)
	var tips_row: HBoxContainer = HBoxContainer.new()
	tips_row.add_theme_constant_override("separation", 13)
	_scene.add_child(tips_row)
	for tip in [
		["你来定兆", "四事各选一档天意，共 15 点，可不用完、不结转。筮卜只问变法一题，三档而已。"],
		["他来落子", "国君只从合法候选里选 ID 并说明理由；AI 不能写资源、不能改规则、不能发明动作。"],
		["入梦再谈", "占定天意后，可入梦与本地模型扮演的国君不限轮数密谈；只把封存的一句带入临朝，动心不改数。"],
		["天意会走样", "岁首先记“天意预期”，岁末才见“天命实际”。三项偏差合计达到 %d，史官记一条乌龙事件。" % Content.WULONG_THRESHOLD],
	]:
		var tip_card: VBoxContainer = _card(tips_row, Color("#131b26"), Color("#253144"), 16, 13, 16, 13)
		(tip_card.get_parent() as PanelContainer).size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tip_card.add_child(_make_label(str(tip[0]), 16, C_GOLD_BRIGHT, false, false))
		tip_card.add_child(_make_label(str(tip[1]), 13, C_MUTED, true, true))
	var foot: HBoxContainer = HBoxContainer.new()
	foot.add_theme_constant_override("separation", 12)
	_scene.add_child(foot)
	var foot_label: Label = _make_label("结局已在史册里：公元前516年冬，王子朝奉周之典籍、礼器奔楚。周之典籍礼器离周，此局终。", 14, C_DIM, true, true)
	foot.add_child(foot_label)


func _start_new_game(nation_id: String) -> void:
	var seed_value: int = int(randi()) & 0x7fffffff
	if seed_value == 0:
		seed_value = 1
	state = Rules.new_state(nation_id, seed_value)
	game_active = true
	mode = "divination"
	_tiers = _default_tiers()
	_advice_index = 1
	_forecast = {}
	_current_plan = {}
	_last_archive = {}
	_plan_note = ""
	_online_busy = false
	_dream_sealed = ""
	_dream_reaction = ""
	_dream_transcript = []
	_dream_busy = false
	_dream_pending_opening = false
	_dream_draft = ""
	_set_notice("立国于公元前518年。先观天意；占定后还能托梦与国君夜谈，再命他临朝议政。")
	_save_state()
	_render_scene(true)


# ───────────────────────── 春祀 · 龟卜与筮卜 ─────────────────────────

func _build_divination() -> void:
	_add_hero(_scene, "春祀 · 贞问天意", "灼龟观兆，择四事之吉凶",
		"天意是国君议政时最重的一束光，却不是绳索。十五点不必尽用，也不得留到下一年。凶只是神意淡薄、不加持，绝非诅咒。")
	var used: int = _tier_points_used()
	var remaining: int = Content.TOTAL_MANDATE_POINTS - used
	var points_card: VBoxContainer = _card(_scene, Color("#171f2c"), C_BORDER_GOLD, 20, 13, 20, 13)
	var points_row: HBoxContainer = HBoxContainer.new()
	points_row.add_theme_constant_override("separation", 12)
	points_card.add_child(points_row)
	points_row.add_child(_badge("天意点", Color("#5d4727"), C_GOLD_BRIGHT, 14))
	var used_label: Label = _make_label("已用 %d / 15  ·  尚余 %d" % [used, remaining], 22, C_TEXT, false, false)
	points_row.add_child(used_label)
	var points_spacer: Control = Control.new()
	points_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	points_row.add_child(points_spacer)
	points_row.add_child(_make_label("凶/不吉/小吉/中吉/大吉 = 1/2/3/4/5点 → 本项正增长 +0%/+5%/+10%/+15%/+20%", 12, C_MUTED, false, false))
	for dir in DIR_ORDER:
		_build_divination_direction(dir)
	_build_divination_reform()
	var action_row: HBoxContainer = HBoxContainer.new()
	action_row.add_theme_constant_override("separation", 10)
	_scene.add_child(action_row)
	var hint: Label = _make_label("卦成之后，先录“天意预期”；国君如何落子，岁末方才见分晓。", 13, C_DIM, true, true)
	action_row.add_child(hint)
	var divinate_btn: Button = _make_button("焚香问卜 · 录下天意", true, 18, 50)
	divinate_btn.custom_minimum_size.x = 300
	divinate_btn.pressed.connect(_on_divination)
	action_row.add_child(divinate_btn)


func _build_divination_direction(dir: String) -> void:
	var info: Dictionary = Content.DIRECTION_INFO[dir]
	var tier_idx: int = clampi(int(_tiers.get(dir, 0)), 0, 4)
	var bonus: float = Rules.tier_bonus(tier_idx)
	var color: Color = info.get("color", C_BORDER)
	var card: VBoxContainer = _card(_scene, Color("#161f2c"), Color("#2d3a4d"), 18, 14, 18, 14)
	var header: HBoxContainer = HBoxContainer.new()
	header.add_theme_constant_override("separation", 11)
	card.add_child(header)
	header.add_child(_badge(str(info.get("glyph", "·")), color.darkened(0.25), C_TEXT, 19))
	var title_col: VBoxContainer = VBoxContainer.new()
	title_col.add_theme_constant_override("separation", 2)
	title_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title_col)
	title_col.add_child(_make_label("%s · %s" % [str(info.get("label", dir)), str(info.get("motto", ""))], 19, C_TEXT, false, false))
	title_col.add_child(_make_label("本项天意：%s  ·  耗 %d 点  ·  正向产出增长 +%d%%" % [Rules.tier_name(tier_idx), Rules.tier_cost(tier_idx), int(round(bonus * 100.0))], 12, C_GOLD, false, false))
	var options_row: HBoxContainer = HBoxContainer.new()
	options_row.add_theme_constant_override("separation", 8)
	card.add_child(options_row)
	for idx in range(5):
		var selected: bool = idx == tier_idx
		var b: Button = _make_button("%s\n%d点  +%d%%" % [Rules.tier_name(idx), Rules.tier_cost(idx), int(round(Rules.tier_bonus(idx) * 100.0))], selected, 14, 56)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		b.tooltip_text = "期望力度约 %d 级；若国君循此意，%s的正向产出按 +%d%% 折算。" % [Rules.tier_ambition(idx), str(info.get("label", "")), int(round(Rules.tier_bonus(idx) * 100.0))]
		b.pressed.connect(_on_tier_pressed.bind(dir, idx))
		options_row.add_child(b)


func _build_divination_reform() -> void:
	var card: VBoxContainer = _card(_scene, Color("#161d29"), Color("#3b3548"), 18, 14, 18, 14)
	var head: HBoxContainer = HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	card.add_child(head)
	head.add_child(_badge("筮", Color("#4a354c"), Color("#eadff0"), 19))
	var head_col: VBoxContainer = VBoxContainer.new()
	head_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head_col.add_theme_constant_override("separation", 2)
	head.add_child(head_col)
	head_col.add_child(_make_label("筮卜 · 变法之议", 19, C_TEXT, false, false))
	head_col.add_child(_make_label("九档暂并为三档：元吉 / 无咎 / 凶。筮卜只是谏议；国君可以采纳，也可以自行其是。", 12, C_MUTED, false, false))
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	card.add_child(row)
	for i in range(3):
		var advice: Dictionary = Content.REFORM_ADVICE[i]
		var option: Dictionary = Content.REFORM_OPTIONS[i]
		var selected: bool = i == _advice_index
		var opt_card: VBoxContainer = _card(row, Color("#1e2637") if selected else Color("#141b27"), C_BORDER_GOLD if selected else Color("#2d3749"), 14, 11, 14, 11)
		var panel: PanelContainer = opt_card.get_parent()
		panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
		var grade_color: Color = C_GOLD_BRIGHT if i == 0 else (C_GREEN if i == 1 else C_RED)
		opt_card.add_child(_make_label(str(advice["grade"]), 24, grade_color, false, false))
		opt_card.add_child(_make_label(str(advice["name"]), 15, C_TEXT, false, false))
		opt_card.add_child(_make_label("%s · %s" % [str(advice["meaning"]), str(advice["note"])], 12, C_MUTED, false, false))
		var delta_text: String = "变法进度 %s；眼下 %s" % [_signed(int(option.get("reform_delta", 0))), Rules.format_effects(option.get("effects", {}))]
		opt_card.add_child(_make_label(delta_text, 12, C_MUTED, true, true))
		var spacer: Control = Control.new()
		spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
		opt_card.add_child(spacer)
		var btn: Button = _make_button("已采此筮" if selected else "采此筮", selected, 14, 36)
		btn.pressed.connect(_on_advice_pressed.bind(i))
		opt_card.add_child(btn)


func _on_tier_pressed(dir: String, idx: int) -> void:
	var old_idx: int = int(_tiers.get(dir, 0))
	if old_idx == idx:
		return
	var new_used: int = _tier_points_used() - Rules.tier_cost(old_idx) + Rules.tier_cost(idx)
	if new_used > Content.TOTAL_MANDATE_POINTS:
		var remain: int = Content.TOTAL_MANDATE_POINTS - _tier_points_used()
		_set_notice("天意点不足：改立「%s」需多用 %d 点，现仅余 %d 点。" % [Rules.tier_name(idx), Rules.tier_cost(idx) - Rules.tier_cost(old_idx), remain])
		return
	_tiers[dir] = idx
	_set_notice("")
	_render_scene(false)


func _on_advice_pressed(index: int) -> void:
	_advice_index = clampi(index, 0, 2)
	_set_notice("")
	_render_scene(false)


func _on_divination() -> void:
	var check: Dictionary = Rules.validate_alloc(_tiers)
	if not bool(check.get("ok", false)):
		_set_notice(str(check.get("message", "天意分配合法性未通过。")))
		return
	_forecast = Rules.forecast_year(state, _tiers, _advice_index)
	_current_plan = {}
	_online_busy = false
	_set_notice("")
	mode = "divination_result"
	_render_scene(true)


# ───────────────────────── 天意预期 ─────────────────────────

func _build_divination_result() -> void:
	var snapshot: Dictionary = _forecast.get("snapshot", {})
	_add_hero(_scene, "卜辞已录 · 天意预期", "先记预期，岁末对账",
		"到岁末，史官以实际粮、兵、民心与此处预期比对；三项绝对偏差之和达到 %d，记一条乌龙事件。" % Content.WULONG_THRESHOLD)
	var omen_card: VBoxContainer = _card(_scene, Color("#171f2c"), C_BORDER_GOLD, 18, 14, 18, 14)
	var parts: Array[String] = []
	for dir in DIR_ORDER:
		var info: Dictionary = Content.DIRECTION_INFO[dir]
		parts.append("%s %s" % [str(info["label"]), Rules.tier_name(int(_tiers.get(dir, 0)))])
	var advice: Dictionary = Content.REFORM_ADVICE[_advice_index]
	omen_card.add_child(_make_label("本年天意", 12, C_GOLD, false, false))
	omen_card.add_child(_make_label("  ·  ".join(parts), 18, C_TEXT, true, true))
	omen_card.add_child(_make_label("筮卜：%s · %s（%s）" % [str(advice["grade"]), str(advice["name"]), str(advice["meaning"])], 14, C_MUTED, false, false))
	omen_card.add_child(_make_label("预期基准：国君顺着四兆所期的力度而行，并采纳筮卜建议。实际如何，要看国君如何从合法候选里落子。", 13, C_DIM, true, true))
	_build_stat_cards_row(_scene, state, snapshot)
	_build_dream_section()
	if _online_busy:
		var waiting: VBoxContainer = _card(_scene, Color("#1a2333"), Color("#5a4c36"), 18, 12, 18, 12)
		waiting.add_child(_make_label("国君正在斟酌卜辞与国情……", 16, C_GOLD_BRIGHT, false, false))
		waiting.add_child(_make_label("本地模型（LM Studio）议政中。模型只提交选择的候选 ID 与理由，规则层随后校验。", 13, C_MUTED, true, true))
	else:
		var explain: VBoxContainer = _card(_scene, Color("#131b26"), Color("#273448"), 18, 11, 18, 11)
		explain.add_child(_make_label("下一步：命国君议政。离线规则脑会按“国情 + 秉性 + 天意”自选；若已开启 LM Studio 国君，则由所选本地模型扮演国君，并把已经封存的托梦嘱托一并读到。", 13, C_MUTED, true, true))
	var action_row: HBoxContainer = HBoxContainer.new()
	action_row.add_theme_constant_override("separation", 10)
	_scene.add_child(action_row)
	var back_btn: Button = _make_button("重占一卦（调整天意）", false, 14, 44)
	back_btn.disabled = _online_busy or _dream_busy
	back_btn.pressed.connect(_on_back_to_divination)
	action_row.add_child(back_btn)
	var spacer: Control = Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	action_row.add_child(spacer)
	var govern_btn: Button = _make_button("临朝听政 · 命国君议之", true, 18, 50)
	govern_btn.custom_minimum_size.x = 310
	govern_btn.disabled = _online_busy or _dream_busy
	govern_btn.pressed.connect(_on_begin_govern)
	action_row.add_child(govern_btn)


# ───────────────────────── 托梦密谈 ─────────────────────────

func _dream_available() -> bool:
	return (
		_ollama_toggle != null
		and _ollama_toggle.button_pressed
		and not _ollama_models.is_empty()
		and _get_selected_model() != ""
	)


func _short_dream_text(text: String, max_length: int) -> String:
	var cleaned: String = text.strip_edges().replace("\r", " ").replace("\n", " ")
	while cleaned.find("  ") >= 0:
		cleaned = cleaned.replace("  ", " ")
	if cleaned.length() > max_length:
		cleaned = cleaned.substr(0, max_length) + "…"
	return cleaned


func _build_dream_section() -> void:
	_dream_input = null
	_dream_send_button = null
	var card: VBoxContainer = _card(_scene, Color("#161b29"), Color("#4a4567"), 18, 15, 18, 15)
	var head: HBoxContainer = HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	card.add_child(head)
	head.add_child(_badge("梦", Color("#2b2d4c"), Color("#d7d0f2"), 17))
	var title_col: VBoxContainer = VBoxContainer.new()
	title_col.add_theme_constant_override("separation", 2)
	title_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title_col)
	title_col.add_child(_make_label("托梦密谈 · 岁前与国君夜谈", 19, C_TEXT, false, false))
	title_col.add_child(_make_label("占定天意后、临朝议政前，可入梦与国君不限轮数对谈。只有你最后封存的一句会带入临朝；它只动心，不改数、不改规则、不增候选。", 13, C_MUTED, true, true))

	var seal_panel: PanelContainer = PanelContainer.new()
	seal_panel.add_theme_stylebox_override("panel", _style(
		Color("#111826"),
		Color("#5b4c78") if _dream_sealed != "" else Color("#2b3344"),
		10, 1, 14, 10, 14, 10
	))
	card.add_child(seal_panel)
	var seal_box: VBoxContainer = VBoxContainer.new()
	seal_box.add_theme_constant_override("separation", 4)
	seal_panel.add_child(seal_box)
	if _dream_sealed != "":
		seal_box.add_child(_make_label("已封存的托梦嘱托 · 将带入今年临朝议政", 12, C_GOLD_BRIGHT, false, false))
		seal_box.add_child(_make_label("「%s」" % _dream_sealed, 16, C_TEXT, true, true))
		if _dream_reaction != "":
			seal_box.add_child(_make_label("国君在梦中的反应：%s" % _short_dream_text(_dream_reaction, 160), 13, C_MUTED, true, true))
	else:
		seal_box.add_child(_make_label("尚未封存托梦嘱托", 12, C_GOLD_DIM, false, false))
		seal_box.add_child(_make_label("先与国君密谈，再把想带进临朝的那句话封存；不托梦、不封存也能直接临朝。密谈本身不改数值。", 13, C_MUTED, true, true))

	if _dream_transcript.is_empty():
		if _dream_busy and _dream_pending_opening:
			card.add_child(_make_label("（国君披衣起身，望向榻前，正要开口……）", 14, C_DIM, true, true))
		else:
			card.add_child(_make_label("夜尚未深。点「请国君先开口」，或直接在下面说第一句话。", 14, C_DIM, true, true))
	else:
		for turn in _dream_transcript:
			if turn is Dictionary:
				var role: String = str(turn.get("role", ""))
				var said: String = str(turn.get("text", "")).strip_edges()
				if said != "":
					_add_dream_bubble(card, role, said)
	if _dream_busy and not _dream_pending_opening:
		card.add_child(_make_label("国君正在斟酌你的话……", 13, C_GOLD_BRIGHT, true, true))

	var status_text: String = ""
	var status_color: Color = C_DIM
	if _dream_busy:
		status_text = "国君正在斟酌……（本地模型通常几秒内应答；勿关游戏，稍候片刻。）"
		status_color = C_GOLD_BRIGHT
	elif not _dream_available():
		status_text = "托梦尚未接通：请在底栏确认 LM Studio 已启动、已刷新模型并打开「LM Studio 国君」。也可以不托梦，直接临朝听政。"
		status_color = C_GOLD_DIM
	else:
		status_text = "托梦已通：所选本地模型正扮作国君。对话不限轮数；封存哪一句由你决定，国君是否听从由规则与秉性共同裁决。"
		status_color = C_MUTED
	card.add_child(_make_label(status_text, 12, status_color, true, true))

	var input_row: HBoxContainer = HBoxContainer.new()
	input_row.add_theme_constant_override("separation", 8)
	card.add_child(input_row)
	_dream_input = LineEdit.new()
	_dream_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_dream_input.custom_minimum_size = Vector2(0, 42)
	_dream_input.max_length = 300
	_dream_input.placeholder_text = "对国君说一句…（回车发送）"
	_dream_input.text = _dream_draft
	_dream_input.editable = _dream_available() and not _dream_busy
	_dream_input.add_theme_font_size_override("font_size", 14)
	_dream_input.add_theme_color_override("font_color", C_TEXT)
	_dream_input.add_theme_color_override("font_placeholder_color", C_DIM)
	_dream_input.add_theme_color_override("caret_color", C_GOLD)
	_dream_input.add_theme_stylebox_override("normal", _style(Color("#0e1621"), Color("#334155"), 8, 1, 12, 7, 12, 7))
	_dream_input.add_theme_stylebox_override("focus", _style(Color("#101a28"), C_GOLD_DIM, 8, 1, 12, 7, 12, 7))
	_dream_input.add_theme_stylebox_override("read_only", _style(Color("#10161f"), Color("#222c3a"), 8, 1, 12, 7, 12, 7))
	_dream_input.text_changed.connect(_on_dream_draft_changed)
	_dream_input.text_submitted.connect(_on_dream_submit)
	input_row.add_child(_dream_input)
	_dream_send_button = _make_button("入梦陈词", false, 14, 42)
	_dream_send_button.custom_minimum_size.x = 108
	_dream_send_button.disabled = not _dream_available() or _dream_busy
	_dream_send_button.pressed.connect(_on_dream_send)
	input_row.add_child(_dream_send_button)

	var action_row: HBoxContainer = HBoxContainer.new()
	action_row.add_theme_constant_override("separation", 8)
	card.add_child(action_row)
	var open_btn: Button = _make_button("请国君先开口", false, 13, 38)
	open_btn.disabled = not _dream_available() or _dream_busy
	open_btn.visible = _dream_transcript.is_empty()
	open_btn.pressed.connect(_on_dream_start_opening)
	action_row.add_child(open_btn)
	var spacer: Control = Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	action_row.add_child(spacer)
	var seal_btn: Button = _make_button("封存此句 · 带入临朝", true, 13, 38)
	seal_btn.disabled = _dream_busy or _dream_transcript.is_empty()
	seal_btn.pressed.connect(_on_dream_seal)
	action_row.add_child(seal_btn)
	if _dream_sealed != "":
		var withdraw_btn: Button = _make_button("撤回封存", false, 13, 38)
		withdraw_btn.disabled = _dream_busy
		withdraw_btn.pressed.connect(_on_dream_withdraw_seal)
		action_row.add_child(withdraw_btn)
	card.add_child(_make_label("模型只演国君的语气与态度；任何“改粮草、加兵力、跳过条件”的托梦或梦话，规则层都不认。史册只留你封存后带入临朝的那一句与临朝前的密谈。", 11, C_DIM, true, true))


func _add_dream_bubble(parent: Node, role: String, text: String) -> void:
	var is_user: bool = role == "user"
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	parent.add_child(row)
	var tag: Label = _make_label("天意" if is_user else "国君", 12, C_GOLD if is_user else C_BLUE, false, false)
	tag.custom_minimum_size.x = 46
	tag.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	row.add_child(tag)
	var bubble: PanelContainer = PanelContainer.new()
	bubble.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bubble.add_theme_stylebox_override("panel", _style(
		Color("#172033") if is_user else Color("#141c29"),
		Color("#5a4c36") if is_user else Color("#2e3b4e"),
		10, 1, 13, 9, 13, 9
	))
	row.add_child(bubble)
	bubble.add_child(_make_label(text, 15, C_TEXT if is_user else Color("#e6e0d6"), true, true))


func _on_dream_draft_changed(new_text: String) -> void:
	_dream_draft = new_text


func _on_dream_submit(_new_text: String) -> void:
	_on_dream_send()


func _on_dream_start_opening() -> void:
	if _dream_busy:
		return
	if not _dream_available():
		_set_notice("托梦尚未接通：先在底栏开启 LM Studio 国君并选中模型。")
		_render_scene(false)
		return
	_dream_busy = true
	_dream_pending_opening = true
	_set_notice("")
	_render_scene(false)
	_dream_node.request_reply(
		state, _tiers, _advice_index, _dream_sealed, _dream_transcript,
		_normalize_ollama_url(), _get_selected_model(), "openai", true
	)


func _on_dream_send() -> void:
	if _dream_busy:
		return
	if not _dream_available():
		_set_notice("托梦尚未接通：先在底栏开启 LM Studio 国君并选中模型。也可直接临朝，不托梦也能游玩。")
		_render_scene(false)
		return
	var text: String = ""
	if _dream_input != null and is_instance_valid(_dream_input):
		text = _dream_input.text.strip_edges()
	if text.is_empty():
		text = _dream_draft.strip_edges()
	if text.is_empty():
		_set_notice("先写一句要对国君说的话，再点「入梦陈词」。")
		return
	_dream_transcript.append({"role": "user", "text": _short_dream_text(text, 300)})
	_dream_draft = ""
	_dream_busy = true
	_dream_pending_opening = false
	_set_notice("")
	_render_scene(false)
	_dream_node.request_reply(
		state, _tiers, _advice_index, _dream_sealed, _dream_transcript,
		_normalize_ollama_url(), _get_selected_model(), "openai", false
	)


func _on_dream_reply(text: String) -> void:
	_dream_busy = false
	_dream_pending_opening = false
	if text.strip_edges() != "":
		_dream_transcript.append({"role": "king", "text": _short_dream_text(text, 600)})
	_set_notice("")
	_render_scene(false)


func _on_dream_failed(message: String) -> void:
	_dream_busy = false
	_dream_pending_opening = false
	_set_notice("托梦未成：%s" % message)
	_render_scene(false)


func _on_dream_seal() -> void:
	if _dream_busy:
		return
	var last_user_idx: int = -1
	for i in range(_dream_transcript.size() - 1, -1, -1):
		var turn: Variant = _dream_transcript[i]
		if turn is Dictionary and str((turn as Dictionary).get("role", "")) == "user" and str((turn as Dictionary).get("text", "")).strip_edges() != "":
			last_user_idx = i
			break
	if last_user_idx < 0:
		_set_notice("还没有你对国君说过的话可封存。先在下面说一句，再点封存。")
		return
	_dream_sealed = _short_dream_text(str((_dream_transcript[last_user_idx] as Dictionary).get("text", "")), 100)
	_dream_reaction = ""
	for j in range(last_user_idx + 1, _dream_transcript.size()):
		var later: Variant = _dream_transcript[j]
		if later is Dictionary and str((later as Dictionary).get("role", "")) == "king" and str((later as Dictionary).get("text", "")).strip_edges() != "":
			_dream_reaction = _short_dream_text(str((later as Dictionary).get("text", "")), 200)
			break
	_set_notice("已封存：「%s」。临朝议政时，这句话会随卜辞交给国君；只动心，不改数。" % _dream_sealed)
	_render_scene(false)


func _on_dream_withdraw_seal() -> void:
	if _dream_busy:
		return
	_dream_sealed = ""
	_dream_reaction = ""
	_set_notice("已撤回封存：本年临朝不再带入托梦嘱托；先前的密谈仍留在史册。你可以在下方重新说、重新封存。")
	_render_scene(false)


func _on_back_to_divination() -> void:
	if _online_busy or _dream_busy:
		return
	_forecast = {}
	_current_plan = {}
	mode = "divination"
	_set_notice("")
	_render_scene(true)


func _build_stat_cards_row(parent: Node, before: Dictionary, after: Dictionary) -> void:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(row)
	var before_power: int = Rules.power(before)
	var entries: Array = [
		["仓廪", int(before.get("grain", 0)), int(after.get("grain", 0)), false],
		["甲兵", int(before.get("military", 0)), int(after.get("military", 0)), false],
		["民心", int(before.get("support", 0)), int(after.get("support", 0)), false],
		["国势", before_power, int(after.get("power", Rules.power(after))), false],
		["%s霸势" % str(state.get("rival_name", "对手")), int(before.get("rival_score", 0)), int(after.get("rival_score", 0)), true],
	]
	for entry in entries:
		var caption: String = str(entry[0])
		var before_v: int = int(entry[1])
		var after_v: int = int(entry[2])
		var inverse: bool = bool(entry[3])
		var panel: PanelContainer = PanelContainer.new()
		panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		panel.add_theme_stylebox_override("panel", _style(Color("#141c29"), Color("#2b374a"), 11, 1, 14, 11, 14, 11))
		row.add_child(panel)
		var vbox: VBoxContainer = VBoxContainer.new()
		vbox.add_theme_constant_override("separation", 2)
		panel.add_child(vbox)
		vbox.add_child(_make_label(caption, 12, C_DIM, false, false))
		vbox.add_child(_make_label(str(after_v), 29, C_TEXT, false, false))
		var delta: int = after_v - before_v
		var good_delta: bool = (delta < 0) if inverse else (delta > 0)
		var delta_color: Color = C_GREEN if good_delta else (C_RED if delta != 0 else C_DIM)
		vbox.add_child(_make_label("前值 %d  →  %s" % [before_v, _signed(delta)], 12, delta_color, false, false))


# ───────────────────────── 国君议政 ─────────────────────────

func _on_begin_govern() -> void:
	if _online_busy or _dream_busy:
		return
	var use_online: bool = _ollama_toggle.button_pressed and not _ollama_models.is_empty()
	if use_online:
		var model_name: String = _get_selected_model()
		if model_name == "":
			_set_notice("尚未选择 LM Studio 模型，本年改用离线规则脑。")
			_enter_govern_offline()
			return
		_online_busy = true
		_plan_note = ""
		_set_notice("")
		_render_scene(false)
		_online_node.request_plan(state, _tiers, _advice_index, _ollama_url_edit.text, model_name, "openai", _dream_sealed)
		return
	_enter_govern_offline()


func _enter_govern_offline() -> void:
	_current_plan = OfflineBrain.choose(state, _tiers, _advice_index)
	_current_plan["engine"] = "离线规则脑"
	_current_plan["warnings"] = []
	_plan_note = ""
	_online_busy = false
	_set_notice("")
	mode = "govern"
	_render_scene(true)


func _on_online_plan_ready(plan: Dictionary) -> void:
	_online_busy = false
	_current_plan = plan.duplicate(true)
	var warnings: Array = _current_plan.get("warnings", [])
	var fallback_note: String = str(_current_plan.get("fallback_note", ""))
	if not warnings.is_empty():
		_plan_note = "；".join(warnings)
	elif fallback_note != "":
		_plan_note = fallback_note
	else:
		_plan_note = ""
	_set_notice("")
	mode = "govern"
	_render_scene(true)


func _on_online_failed(message: String) -> void:
	_online_busy = false
	_current_plan = OfflineBrain.choose(state, _tiers, _advice_index)
	_current_plan["engine"] = "离线规则脑（LM Studio 未就绪后补位）"
	_current_plan["warnings"] = [message]
	_plan_note = message
	_set_notice("LM Studio 国君未成功应答，本年已改用离线规则脑。")
	mode = "govern"
	_render_scene(true)


func _build_govern() -> void:
	_add_hero(_scene, "临朝听政 · 国君议政", "他择定了四事与一法",
		"国君从合法候选中选 ID，并说明理由与对天意的理解。你可以看到他的算法，但落印之后，岁末只认结算结果。")
	var top_row: HBoxContainer = HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 10)
	_scene.add_child(top_row)
	var engine: String = str(_current_plan.get("engine", "离线规则脑"))
	top_row.add_child(_badge(engine, Color("#2a3447"), C_GOLD_BRIGHT, 13))
	var source_hint: String = "议政来源：模型只提交意愿；选项合法性、资源增减与终局判定均由规则层完成。"
	top_row.add_child(_make_label(source_hint, 12, C_DIM, true, true))
	if _plan_note != "":
		var note_card: VBoxContainer = _card(_scene, Color("#211d1b"), Color("#6c5334"), 16, 10, 16, 10)
		note_card.add_child(_make_label("校验说明", 12, C_GOLD, false, false))
		note_card.add_child(_make_label(_plan_note, 13, Color("#e8d3ae"), true, true))
	var grid: GridContainer = GridContainer.new()
	grid.columns = 2
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 13)
	grid.add_theme_constant_override("v_separation", 13)
	_scene.add_child(grid)
	for dir in DIR_ORDER:
		_build_plan_card(grid, dir)
	_build_reform_plan_card()
	var reply: String = str(_current_plan.get("annotation_reply", "")).strip_edges()
	if reply != "":
		var reply_card: VBoxContainer = _card(_scene, Color("#1a1d2b"), Color("#4a4567"), 18, 14, 18, 14)
		reply_card.add_child(_make_label("国君对朱批的回话", 12, Color("#b6a6e0"), false, false))
		reply_card.add_child(_make_label("“%s”" % reply, 15, C_TEXT, true, true))
	var action_row: HBoxContainer = HBoxContainer.new()
	action_row.add_theme_constant_override("separation", 10)
	_scene.add_child(action_row)
	var hint: Label = _make_label("落印之后不可收回。岁末，史官将他的选择与天意预期逐项对账。", 13, C_DIM, true, true)
	action_row.add_child(hint)
	var commit_btn: Button = _make_button("落印颁行 · 岁末验之", true, 18, 50)
	commit_btn.custom_minimum_size.x = 310
	commit_btn.pressed.connect(_on_commit)
	action_row.add_child(commit_btn)


func _build_plan_card(parent: Node, dir: String) -> void:
	var info: Dictionary = Content.DIRECTION_INFO[dir]
	var entry: Dictionary = _current_plan.get(dir, {})
	var opt_id: String = str(entry.get("option", ""))
	var opt_name: String = "—"
	var opt_amb: int = 0
	var effects_text: String = "无"
	var option: Variant = Rules.option_by_id(dir, opt_id)
	if option != null:
		var opt: Dictionary = option
		opt_name = str(opt.get("name", "—"))
		opt_amb = int(opt.get("ambition", 0))
		var eff: Dictionary = Rules.effective_effects(opt, dir, Rules.tier_bonus(int(_tiers.get(dir, 0))))
		effects_text = Rules.format_effects(eff)
	var card: VBoxContainer = _card(parent, Color("#161f2c"), Color("#2e3b4e"), 16, 13, 16, 13)
	(card.get_parent() as PanelContainer).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	(card.get_parent() as PanelContainer).size_flags_vertical = Control.SIZE_EXPAND_FILL
	var header: HBoxContainer = HBoxContainer.new()
	header.add_theme_constant_override("separation", 9)
	card.add_child(header)
	header.add_child(_badge(str(info["glyph"]), Color(info["color"]).darkened(0.24), C_TEXT, 17))
	var title_col: VBoxContainer = VBoxContainer.new()
	title_col.add_theme_constant_override("separation", 1)
	title_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title_col)
	title_col.add_child(_make_label("%s · %s" % [str(info["label"]), opt_name], 18, C_TEXT, false, false))
	title_col.add_child(_make_label("天意「%s」 · 选力度 %d 级" % [Rules.tier_name(int(_tiers.get(dir, 0))), opt_amb], 12, C_GOLD, false, false))
	var reason: String = str(entry.get("reason", "")).strip_edges()
	card.add_child(_make_label("“%s”" % reason if reason != "" else "（国君未附理由）", 15, Color("#e9dfd0"), true, true))
	var reading: String = str(entry.get("omen_reading", "")).strip_edges()
	if reading != "":
		card.add_child(_make_label("对天意的理解：%s" % reading, 13, C_MUTED, true, true))
	card.add_child(_make_label("此议之效（按天意折算）：%s" % effects_text, 12, C_DIM, true, true))


func _build_reform_plan_card() -> void:
	var entry: Dictionary = _current_plan.get("reform", {})
	var reform_id: String = str(entry.get("option", ""))
	var option: Variant = Rules.reform_by_id(reform_id)
	var opt: Dictionary = option if option != null else {}
	var advice: Dictionary = Content.REFORM_ADVICE[_advice_index]
	var card: VBoxContainer = _card(_scene, Color("#171d29"), Color("#3b3548"), 18, 14, 18, 14)
	var head: HBoxContainer = HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	card.add_child(head)
	head.add_child(_badge("法", Color("#4a354c"), Color("#eadff0"), 17))
	var title_col: VBoxContainer = VBoxContainer.new()
	title_col.add_theme_constant_override("separation", 2)
	title_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title_col)
	title_col.add_child(_make_label("筮卜 · 变法：%s" % str(opt.get("name", "—")), 18, C_TEXT, false, false))
	title_col.add_child(_make_label("筮卜曰「%s」——%s：%s。国君%s了筮卜的建议。" % [str(advice["grade"]), str(advice["name"]), str(advice["meaning"]), "采纳" if reform_id == str(Content.REFORM_OPTIONS[_advice_index]["id"]) else "没有完全采纳"], 12, C_GOLD, true, true))
	var reason: String = str(entry.get("reason", "")).strip_edges()
	card.add_child(_make_label("“%s”" % reason if reason != "" else "（国君未附理由）", 15, Color("#e9dfd0"), true, true))
	if not opt.is_empty():
		card.add_child(_make_label("%s  ·  变法进度 %s  ·  眼下 %s" % [str(opt.get("desc", "")), _signed(int(opt.get("reform_delta", 0))), Rules.format_effects(opt.get("effects", {}))], 12, C_DIM, true, true))


func _on_commit() -> void:
	if _online_busy or _dream_busy:
		return
	var check: Dictionary = Rules.sanitize_ai_plan(_current_plan, state, _tiers, _advice_index)
	var validated: Dictionary = check.get("plan", {})
	var notes: Array = check.get("notes", []).duplicate()
	if not bool(check.get("complete", false)):
		# 理论上现代码路径不会走到；仍以离线脑逐项补位，绝不让非法 ID 进入结算。
		var fallback: Dictionary = OfflineBrain.choose(state, _tiers, _advice_index)
		for dir in DIR_ORDER:
			if str(validated.get(dir, {}).get("option", "")) == "":
				validated[dir] = fallback[dir]
		if str(validated.get("reform", {}).get("option", "")) == "":
			validated["reform"] = fallback["reform"]
		var second: Dictionary = Rules.sanitize_ai_plan(validated, state, _tiers, _advice_index)
		validated = second.get("plan", {})
		notes.append_array(second.get("notes", []))
		if not bool(second.get("complete", false)):
			_set_notice("议政意愿仍不完整，无法落印。请重新进入临朝听政。")
			mode = "divination_result"
			_render_scene(true)
			return
	var source: String = str(_current_plan.get("engine", "离线规则脑"))
	var note_parts: Array[String] = []
	if _plan_note != "":
		note_parts.append(_plan_note)
	for n in notes:
		note_parts.append(str(n))
	var note: String = "；".join(note_parts)
	var pending_before: Array = Rules.pending_annotations(state).duplicate(true)
	var year: int = int(state.get("year", Content.START_YEAR))
	var dream_record: Dictionary = {}
	if _dream_sealed.strip_edges() != "" or _dream_reaction.strip_edges() != "" or not _dream_transcript.is_empty():
		dream_record = {
			"sealed": _dream_sealed.strip_edges(),
			"reaction": _dream_reaction.strip_edges(),
			"transcript": _dream_transcript.duplicate(true),
		}
	var archive: Dictionary = Rules.settle_year(state, _tiers, _advice_index, validated, source, note, pending_before, dream_record)
	Rules.mark_annotations_read(state, pending_before, str(validated.get("annotation_reply", "")), year)
	state["year"] = year + 1
	state["report_open"] = true
	_current_plan = validated
	_forecast = archive.get("forecast", {})
	_last_archive = archive
	_plan_note = ""
	_online_busy = false
	mode = "report"
	_set_notice("")
	_save_state()
	_render_scene(true)


# ───────────────────────── 岁末复盘与批注 ─────────────────────────

func _build_report() -> void:
	var archive: Dictionary = _last_archive
	var year: int = int(archive.get("year", 0))
	var is_wulong: bool = bool(archive.get("wulong", false))
	var gap: int = int(archive.get("gap", 0))
	_add_hero(_scene, "岁末 · 史官实录", "公元前%d年 · 岁末大计" % abs(year),
		"天意预期先已封存，今以岁末实际对账。四事与一法，是国君的选择；偏得大不大，是史官要记的事。")
	if is_wulong:
		var banner: VBoxContainer = _card(_scene, Color("#291817"), Color("#9b4d3d"), 20, 16, 20, 16)
		var h: HBoxContainer = HBoxContainer.new()
		h.add_theme_constant_override("separation", 14)
		banner.add_child(h)
		h.add_child(_badge("乌龙事件", Color("#8e3a2f"), Color("#fff0db"), 16))
		var col: VBoxContainer = VBoxContainer.new()
		col.add_theme_constant_override("separation", 3)
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(col)
		col.add_child(_make_label("乌黑之龙，自天穹一闪而过。", 24, Color("#f2d6b0"), false, false))
		col.add_child(_make_label("天意预期与岁末实录，偏差合计 %d（达到阈值 %d）。卜辞并非戏言，只是国君没有照“天意所料”的路子走。" % [gap, Content.WULONG_THRESHOLD], 14, Color("#e2c7b8"), true, true))
	else:
		var calm: VBoxContainer = _card(_scene, Color("#14211f"), Color("#35564c"), 20, 12, 20, 12)
		var h2: HBoxContainer = HBoxContainer.new()
		h2.add_theme_constant_override("separation", 12)
		calm.add_child(h2)
		h2.add_child(_badge("与卜相符", Color("#234a3c"), Color("#d6f0df"), 14))
		h2.add_child(_make_label("本年偏差合计 %d，未及乌龙阈值 %d。天意预期与岁末实录大体相合。" % [gap, Content.WULONG_THRESHOLD], 14, Color("#b7d3c6"), true, true))
	if not archive.get("ending", {}).is_empty():
		var ending: Dictionary = archive.get("ending", {})
		var end_card: VBoxContainer = _card(_scene, Color("#1c1b21"), C_BORDER_GOLD, 18, 13, 18, 13)
		end_card.add_child(_make_label("本年触发终局：%s" % str(ending.get("title", "")), 18, C_GOLD_BRIGHT, false, false))
		end_card.add_child(_make_label(str(ending.get("reason", "")), 14, C_MUTED, true, true))

	_build_stat_cards_row(_scene, archive.get("state_before", {}), archive.get("actual", {}))
	_build_report_comparison(archive)
	_build_report_causes(archive)
	_build_report_plan_log(archive)
	_build_report_annotation(year)

	var action_row: HBoxContainer = HBoxContainer.new()
	action_row.add_theme_constant_override("separation", 10)
	_scene.add_child(action_row)
	var hint: Label = _make_label("可在上方落一条批注（满意 / 尚可 / 离谱）；批注不改变数值。转给国君的批注，要待下一年临朝时才会被他读到并回应。", 13, C_DIM, true, true)
	action_row.add_child(hint)
	var next_text: String = "观终局" if bool(state.get("finished", false)) else "进入公元前%d年" % abs(int(state.get("year", year + 1)))
	var next_btn: Button = _make_button(next_text + ("  →" if not bool(state.get("finished", false)) else ""), true, 17, 48)
	next_btn.custom_minimum_size.x = 240
	next_btn.pressed.connect(_on_next_after_report)
	action_row.add_child(next_btn)


func _build_report_comparison(archive: Dictionary) -> void:
	var f: Dictionary = archive.get("forecast", {})
	var a: Dictionary = archive.get("actual", {})
	var card: VBoxContainer = _card(_scene, Color("#161f2c"), Color("#2e3b4e"), 18, 14, 18, 14)
	card.add_child(_make_label("天意预期  vs  岁末实际", 17, C_TEXT, false, false))
	var grid: GridContainer = GridContainer.new()
	grid.columns = 4
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 9)
	card.add_child(grid)
	for header in ["项目", "天意预期", "岁末实际", "偏差"]:
		grid.add_child(_grid_label(header, 12, C_DIM))
	var rows: Array = [
		["仓廪", int(f.get("grain", 0)), int(a.get("grain", 0))],
		["甲兵", int(f.get("military", 0)), int(a.get("military", 0))],
		["民心", int(f.get("support", 0)), int(a.get("support", 0))],
		["国势", int(f.get("power", 0)), int(a.get("power", 0))],
		["%s霸势" % str(state.get("rival_name", "对手")), int(f.get("rival_score", 0)), int(a.get("rival_score", 0))],
	]
	for row in rows:
		var d: int = int(row[2]) - int(row[1])
		grid.add_child(_grid_label(str(row[0]), 14, C_TEXT, false, false))
		grid.add_child(_grid_label(str(int(row[1])), 14, C_MUTED))
		grid.add_child(_grid_label(str(int(row[2])), 15, C_TEXT))
		grid.add_child(_grid_label(_signed(d), 15, C_RED if d != 0 else C_DIM))
	card.add_child(_make_label("偏差合计只计粮、兵、民心三项的绝对值。", 12, C_DIM, false, false))


func _grid_label(text: String, font_size: int, color: Color, numeric_expand: bool = true, wrap: bool = false) -> Label:
	var l: Label = _make_label(text, font_size, color, wrap, numeric_expand)
	if wrap:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	else:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return l


func _build_report_causes(archive: Dictionary) -> void:
	var devs: Array = archive.get("deviations", [])
	var events: Array = archive.get("special_events", [])
	if devs.is_empty() and events.is_empty():
		return
	var card: VBoxContainer = _card(_scene, Color("#171d29"), Color("#3a3445"), 18, 13, 18, 13)
	card.add_child(_make_label("这条因果链，如何走到岁末", 17, C_TEXT, false, false))
	for dev in devs:
		var gap: int = int(dev.get("ambition_gap", 0))
		var mark: String = "◆ " if bool(dev.get("deviated", false)) else "· "
		var color: Color = C_GOLD_BRIGHT if bool(dev.get("deviated", false)) else C_DIM
		card.add_child(_make_label("%s%s｜天意「%s」：卜意所料「%s」，国君实取「%s」%s" % [mark, str(dev.get("label", "")), str(dev.get("tier_name", "")), str(dev.get("expected", "")), str(dev.get("actual", "")), "（%s 级）" % _signed(gap) if gap != 0 else ""], 13, color, true, true))
	if not events.is_empty():
		for ev in events:
			card.add_child(_make_label("因果偏差 · %s：因由是%s；后果是%s。" % [str(ev.get("title", "")), str(ev.get("cause", "")), str(ev.get("consequence", ""))], 13, C_MUTED, true, true))


func _build_report_plan_log(archive: Dictionary) -> void:
	var plan: Dictionary = archive.get("plan", {})
	var card: VBoxContainer = _card(_scene, Color("#141c27"), Color("#283548"), 18, 13, 18, 13)
	card.add_child(_make_label("国君议政纪要", 17, C_TEXT, false, false))
	for dir in DIR_ORDER:
		var info: Dictionary = Content.DIRECTION_INFO[dir]
		var entry: Dictionary = plan.get(dir, {})
		var option_name: String = "—"
		var opt: Variant = Rules.option_by_id(dir, str(entry.get("option", "")))
		if opt != null:
			option_name = str((opt as Dictionary).get("name", "—"))
		var line: String = "%s · %s：%s" % [str(info["label"]), option_name, str(entry.get("reason", "")).strip_edges()]
		card.add_child(_make_label(line, 14, Color("#e3d9ca"), true, true))
		var reading: String = str(entry.get("omen_reading", "")).strip_edges()
		if reading != "":
			card.add_child(_make_label("    对天意的理解：%s" % reading, 12, C_DIM, true, true))
	var r_entry: Dictionary = plan.get("reform", {})
	var r_opt: Variant = Rules.reform_by_id(str(r_entry.get("option", "")))
	var r_name: String = str((r_opt as Dictionary).get("name", "—")) if r_opt != null else "—"
	card.add_child(_make_label("变法 · %s：%s" % [r_name, str(r_entry.get("reason", "")).strip_edges()], 14, Color("#e3d9ca"), true, true))


func _build_report_annotation(year: int) -> void:
	var existing: Dictionary = Rules.annotation_for_year(state, year)
	var card: VBoxContainer = _card(_scene, Color("#171d2a"), Color("#4c415e"), 20, 16, 20, 16)
	var head: HBoxContainer = HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	card.add_child(head)
	head.add_child(_badge("天意批注", Color("#533b5d"), Color("#f0e4f7"), 14))
	head.add_child(_make_label("满意度调查 · 只写给你自己，也可是写给国君的话", 13, Color("#b9a9d6"), false, false))
	card.add_child(_make_label("回看这一年，你满意吗？可选「满意 / 尚可 / 离谱」，再留一句批语。批注不修改粮、兵、民心；若转给国君，他将在下一年临朝时读到，并在议政时回应。", 13, C_MUTED, true, true))
	var selected: Dictionary = {"value": str(existing.get("rating", "尚可"))}
	var rating_row: HBoxContainer = HBoxContainer.new()
	rating_row.add_theme_constant_override("separation", 8)
	card.add_child(rating_row)
	var group: ButtonGroup = ButtonGroup.new()
	for rating in RATING_ORDER:
		var b: Button = _make_toggle_button(str(rating), 14, 38)
		b.button_group = group
		b.button_pressed = (str(rating) == str(selected["value"]))
		b.custom_minimum_size.x = 98
		b.pressed.connect(_on_rating_selected.bind(selected, str(rating)))
		rating_row.add_child(b)
	var rating_hint: Label = _make_label("满意：合乎期待   尚可：有得有失   离谱：完全跑偏", 12, C_DIM, true, true)
	card.add_child(rating_hint)
	var text_edit: TextEdit = TextEdit.new()
	text_edit.custom_minimum_size = Vector2(0, 84)
	text_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	text_edit.placeholder_text = "写一句留给这一年的批注……（可留空）"
	text_edit.text = str(existing.get("text", ""))
	text_edit.add_theme_font_size_override("font_size", 14)
	text_edit.add_theme_color_override("font_color", C_TEXT)
	text_edit.add_theme_color_override("font_placeholder_color", C_DIM)
	text_edit.add_theme_color_override("caret_color", C_GOLD)
	text_edit.add_theme_color_override("selection_color", Color(0.72, 0.55, 0.29, 0.35))
	text_edit.add_theme_stylebox_override("normal", _style(Color("#0e141d"), Color("#3c4a5f"), 8, 1, 10, 8, 10, 8))
	text_edit.add_theme_stylebox_override("focus", _style(Color("#101925"), C_GOLD_DIM, 8, 1, 10, 8, 10, 8))
	card.add_child(text_edit)
	var bottom: HBoxContainer = HBoxContainer.new()
	bottom.add_theme_constant_override("separation", 12)
	card.add_child(bottom)
	var shared_box: CheckBox = CheckBox.new()
	shared_box.text = "转给国君阅读（下一年临朝时回应；不改数值）"
	shared_box.button_pressed = bool(existing.get("shared", false))
	shared_box.add_theme_font_size_override("font_size", 13)
	shared_box.add_theme_color_override("font_color", C_TEXT)
	shared_box.add_theme_color_override("font_hover_color", C_GOLD_BRIGHT)
	shared_box.add_theme_color_override("font_pressed_color", C_GOLD_BRIGHT)
	shared_box.add_theme_color_override("font_focus_color", C_GOLD_BRIGHT)
	bottom.add_child(shared_box)
	var status_label: Label = _make_label("", 12, C_GOLD, false, false)
	if not existing.is_empty():
		status_label.text = "已落印，可修改后再落印。"
	bottom.add_child(status_label)
	var spacer: Control = Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom.add_child(spacer)
	var save_btn: Button = _make_button("落印批注", true, 14, 38)
	save_btn.custom_minimum_size.x = 132
	save_btn.pressed.connect(_on_save_annotation.bind(year, selected, text_edit, shared_box, status_label))
	bottom.add_child(save_btn)


func _on_rating_selected(selected: Dictionary, rating: String) -> void:
	selected["value"] = rating


func _on_save_annotation(year: int, selected: Dictionary, text_edit: TextEdit, shared_box: CheckBox, status_label: Label) -> void:
	var text: String = text_edit.text.strip_edges()
	if text.length() > 160:
		text = text.substr(0, 160)
		text_edit.text = text
	var ann: Dictionary = Rules.upsert_annotation(state, year, str(selected.get("value", "尚可")), text, shared_box.button_pressed)
	status_label.text = "已收入《天意录》 · %s" % ("已转给国君" if bool(ann["shared"]) else "仅留给自己")
	_save_state()
	_update_tray()
	_set_notice("批注已落印。它不会改动数值；转给国君的批注会在下一年临朝时被读到。")


func _on_next_after_report() -> void:
	state["report_open"] = false
	if bool(state.get("finished", false)):
		_set_notice("")
		_save_state()
		mode = "final"
		_render_scene(true)
		return
	_tiers = _default_tiers()
	_advice_index = 1
	_forecast = {}
	_current_plan = {}
	_last_archive = {}
	_plan_note = ""
	_online_busy = false
	_dream_sealed = ""
	_dream_reaction = ""
	_dream_transcript = []
	_dream_busy = false
	_dream_pending_opening = false
	_dream_draft = ""
	_set_notice("新年伊始。天意点重置为 15 点；托梦嘱托不跨年。去年的朱批若已转给国君，会在这次临朝时被他读到。")
	_save_state()
	mode = "divination"
	_render_scene(true)


func _maybe_play_dragon() -> void:
	if _last_archive.is_empty() or not bool(_last_archive.get("wulong", false)):
		return
	var year: int = int(_last_archive.get("year", 0))
	if int(state.get("dragon_played_year", -99999)) == year:
		return
	state["dragon_played_year"] = year
	_save_state()
	get_tree().create_timer(0.32).timeout.connect(_spawn_dragon)


func _spawn_dragon() -> void:
	if not is_inside_tree():
		return
	var flash: Control = DragonFlash.new()
	add_child(flash)
	move_child(flash, get_child_count() - 1)


# ───────────────────────── 终局 ─────────────────────────

func _build_final() -> void:
	var ending: Dictionary = state.get("ending", {})
	if ending.is_empty():
		_add_hero(_scene, "终局", "史册尚未合上", "本局没有可读取的结局，可能尚未完成三年。")
		return
	var zhou_reached: bool = bool(ending.get("zhou_reached", false))
	var win: bool = bool(ending.get("win", false))
	var seal_text: String = str(ending.get("seal", "终"))
	var title: String = str(ending.get("title", "终局"))
	var reason: String = str(ending.get("reason", ""))
	var kicker: String = "终局 · 周鼎南迁" if zhou_reached else "终局 · 国祚中断"
	_add_hero(_scene, kicker, "公元前%d年 · %s" % [abs(int(ending.get("year", 0))), title],
		"周之典籍礼器离周，此为一局之终。" if zhou_reached else "国未及三年而倾，史官仍记其政。")
	var hero_card: PanelContainer = PanelContainer.new()
	hero_card.add_theme_stylebox_override("panel", _style(Color("#1c1a20"), C_BORDER_GOLD, 14, 1, 24, 22, 24, 22))
	_scene.add_child(hero_card)
	var h: HBoxContainer = HBoxContainer.new()
	h.add_theme_constant_override("separation", 22)
	hero_card.add_child(h)
	var seal: PanelContainer = PanelContainer.new()
	seal.custom_minimum_size = Vector2(94, 94)
	seal.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	seal.add_theme_stylebox_override("panel", _style(Color("#9a3e33") if win else Color("#5a3238"), Color("#d5a35a"), 8, 2, 4, 4, 4, 4))
	h.add_child(seal)
	var seal_label: Label = _make_label(seal_text, 50, Color("#fff0d8"), false, false)
	seal_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	seal_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	seal.add_child(seal_label)
	var col: VBoxContainer = VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 8)
	h.add_child(col)
	col.add_child(_make_label(title, 36, C_TEXT, true, true))
	col.add_child(_make_label(reason, 17, C_GOLD_BRIGHT if win else C_MUTED, true, true))
	var context_text: String = "公元前516年冬，王子朝奉周之典籍、礼器以奔楚——周之典籍礼器离开周室，此局至此而终。" if zhou_reached else "公元前%d年，社稷先于三年之期而倾。天意与人事，都记在下面。" % abs(int(ending.get("year", 0)))
	col.add_child(_make_label(context_text, 14, C_MUTED, true, true))
	col.add_child(_make_label("国君：%s · %s  ｜  国风：%s" % [str(state.get("ruler", "")), str(state.get("name", "")), str(state.get("persona", ""))], 13, C_DIM, true, true))
	var first_before: Dictionary = {}
	if not state.get("history", []).is_empty():
		first_before = state["history"][0].get("state_before", {})
	_build_stat_cards_row(_scene, first_before, state)
	_build_final_ledger()
	var action_row: HBoxContainer = HBoxContainer.new()
	action_row.add_theme_constant_override("separation", 10)
	_scene.add_child(action_row)
	var archive_btn: Button = _make_button("阅《天意录》", false, 15, 44)
	archive_btn.pressed.connect(_open_archive)
	action_row.add_child(archive_btn)
	var copy_btn: Button = _make_button("复制战报摘要", false, 15, 44)
	copy_btn.pressed.connect(_on_copy_summary)
	action_row.add_child(copy_btn)
	var export_btn: Button = _make_button("导出《天意录》", false, 15, 44)
	export_btn.pressed.connect(_on_export_archive)
	action_row.add_child(export_btn)
	var spacer: Control = Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	action_row.add_child(spacer)
	var restart_btn: Button = _make_button("再开一局 · 换一位国君", true, 16, 46)
	restart_btn.pressed.connect(_on_restart)
	action_row.add_child(restart_btn)


func _build_final_ledger() -> void:
	var card: VBoxContainer = _card(_scene, Color("#151d29"), Color("#2d3a4d"), 18, 14, 18, 14)
	card.add_child(_make_label("国史 · 岁岁对账", 17, C_TEXT, false, false))
	var history: Array = state.get("history", [])
	if history.is_empty():
		card.add_child(_make_label("尚无岁末实录。", 14, C_DIM, false, false))
		return
	for i in range(history.size()):
		var archive: Dictionary = history[i]
		var row: HBoxContainer = HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		card.add_child(row)
		row.add_child(_badge("前%d" % abs(int(archive.get("year", 0))), Color("#2a3445"), C_GOLD_BRIGHT, 13))
		row.add_child(_badge("乌龙" if bool(archive.get("wulong", false)) else "相符", Color("#6d342c") if bool(archive.get("wulong", false)) else Color("#2a4a3e"), Color("#ffe4d4") if bool(archive.get("wulong", false)) else Color("#d3eddf"), 12))
		var f: Dictionary = archive.get("forecast", {})
		var a: Dictionary = archive.get("actual", {})
		var text: String = "粮 %d→%d  ·  兵 %d→%d  ·  民心 %d→%d  ·  偏差 %d" % [int(f.get("grain", 0)), int(a.get("grain", 0)), int(f.get("military", 0)), int(a.get("military", 0)), int(f.get("support", 0)), int(a.get("support", 0)), int(archive.get("gap", 0))]
		row.add_child(_make_label(text, 13, C_MUTED, true, true))
		if i < history.size() - 1:
			var sep: ColorRect = ColorRect.new()
			sep.color = Color("#263244")
			sep.custom_minimum_size = Vector2(0, 1)
			card.add_child(sep)


func _on_copy_summary() -> void:
	var text: String = Rules.build_share_summary(state)
	DisplayServer.clipboard_set(text)
	_set_notice("战报摘要已复制到系统剪贴板。")


func _on_export_archive() -> void:
	var text: String = Rules.export_archive_markdown(state)
	var f: FileAccess = FileAccess.open(EXPORT_PATH, FileAccess.WRITE)
	if f == null:
		_set_notice("导出失败：无法写入本地用户目录。")
		return
	f.store_string(text)
	f.close()
	var abs_path: String = ProjectSettings.globalize_path(EXPORT_PATH)
	_show_modal("导出成功 · 《天意录》", "文件已保存至：\n%s\n\n%s" % [abs_path, text])


func _on_restart() -> void:
	state = {}
	game_active = false
	mode = "setup"
	_last_archive = {}
	_current_plan = {}
	_forecast = {}
	_online_busy = false
	_dream_sealed = ""
	_dream_reaction = ""
	_dream_transcript = []
	_dream_busy = false
	_dream_pending_opening = false
	_dream_draft = ""
	_set_notice("")
	_render_scene(true)


# ───────────────────────── 模态与 Ollama ─────────────────────────

func _show_modal(title: String, body: String) -> void:
	_modal_title.text = title
	_modal_body.text = body
	_modal_layer.visible = true
	_modal_layer.move_to_front()
	_modal_scroll.set_deferred("scroll_vertical", 0)
	_modal_confirm.grab_focus()


func _hide_modal() -> void:
	_modal_layer.visible = false


func _open_archive() -> void:
	if state.is_empty():
		return
	_show_modal("《天意录》", Rules.export_archive_markdown(state))


func _normalize_ollama_url() -> String:
	var raw: String = _ollama_url_edit.text if _ollama_url_edit != null else ""
	return LlmProtocol.normalize_base(raw)


func _get_selected_model() -> String:
	if _ollama_models.is_empty() or _model_option == null:
		return ""
	var idx: int = _model_option.selected
	if idx < 0 or idx >= _ollama_models.size():
		return ""
	return _ollama_models[idx]


func _load_ollama_settings() -> void:
	if FileAccess.file_exists(AI_SETTINGS_PATH):
		var f: FileAccess = FileAccess.open(AI_SETTINGS_PATH, FileAccess.READ)
		if f != null:
			var parsed: Variant = JSON.parse_string(f.get_as_text())
			f.close()
			if parsed is Dictionary:
				var data: Dictionary = parsed
				if str(data.get("url", "")) != "":
					_ollama_url_edit.text = str(data["url"])
				_saved_model = str(data.get("model", ""))
	_start_model_probe(false)


func _save_ollama_settings() -> void:
	var f: FileAccess = FileAccess.open(AI_SETTINGS_PATH, FileAccess.WRITE)
	if f == null:
		return
	var data: Dictionary = {"url": _normalize_ollama_url(), "model": _get_selected_model()}
	f.store_string(JSON.stringify(data))
	f.close()


func _on_refresh_models() -> void:
	if _model_probing:
		return
	_ollama_toggle.set_pressed_no_signal(false)
	if game_active:
		_set_notice("正在探测 LM Studio 服务……")
	_start_model_probe(true)


func _on_url_submitted(_new_text: String) -> void:
	_on_refresh_models()


func _start_model_probe(show_notice: bool) -> void:
	if _model_probing:
		return
	_model_probing = true
	_ollama_toggle.disabled = true
	_model_option.disabled = true
	_model_option.clear()
	_model_option.add_item("探测 LM Studio 中…")
	_ollama_status_label.text = "正在探测 %s ……" % LlmProtocol.models_url(_normalize_ollama_url(), "openai")
	var err: int = _model_list_http.request(
		LlmProtocol.models_url(_normalize_ollama_url(), "openai"), [], HTTPClient.METHOD_GET
	)
	if err != OK:
		_model_probing = false
		_set_models_failed("无法发起 LM Studio 探测请求（错误码 %d）。可继续离线游玩。" % err)
		if show_notice:
			_set_notice("LM Studio 探测失败，离线规则脑照常可用。")


func _on_models_request_completed(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	_model_probing = false
	if result != HTTPRequest.RESULT_SUCCESS:
		_set_models_failed("未检测到 LM Studio（连接结果码 %d）。请先启动 LM Studio 服务并载入模型；离线规则脑可用。" % result)
		if game_active:
			_set_notice("未连接 LM Studio；离线规则脑仍可照常游玩。")
		return
	if response_code != 200:
		_set_models_failed("LM Studio 返回 HTTP %d。离线规则脑可用。" % response_code)
		if game_active:
			_set_notice("LM Studio 探测返回异常；离线规则脑仍可用。")
		return
	var parsed: Variant = JSON.parse_string(body.get_string_from_utf8())
	if not (parsed is Dictionary):
		_set_models_failed("LM Studio 响应格式异常。离线规则脑可用。")
		return
	_ollama_models.clear()
	for name in LlmProtocol.extract_models(parsed, "openai"):
		if name != "" and name.to_lower().find("embed") < 0:
			_ollama_models.append(name)
	if _ollama_models.is_empty():
		_set_models_failed("LM Studio 在线，但没有可用对话模型。请先在 LM Studio 载入 GGUF 模型；离线规则脑可用。")
		return
	_model_option.clear()
	for name in _ollama_models:
		_model_option.add_item(name)
	var selected_idx: int = 0
	if _saved_model != "":
		for i in range(_ollama_models.size()):
			if _ollama_models[i] == _saved_model:
				selected_idx = i
				break
	_model_option.select(selected_idx)
	_model_option.disabled = false
	_ollama_toggle.disabled = false
	_ollama_toggle.set_pressed_no_signal(true)
	_ollama_status_label.text = "已探测到 %d 个 LM Studio 对话模型，并自动开启本地国君。临朝议政与托梦密谈都会调用它；失败自动回退离线规则脑。" % _ollama_models.size()
	if game_active:
		_set_notice("已连接 LM Studio，并自动开启本地模型国君。可入梦与国君密谈，或直接命他临朝议政。")
	_update_tray()


func _set_models_failed(message: String) -> void:
	_model_probing = false
	_ollama_models.clear()
	_model_option.clear()
	_model_option.add_item("离线规则脑")
	_model_option.disabled = true
	_ollama_toggle.set_pressed_no_signal(false)
	_ollama_toggle.disabled = true
	_ollama_status_label.text = message
	_update_tray()


func _on_ollama_toggle(pressed: bool) -> void:
	if pressed and _ollama_models.is_empty():
		_ollama_toggle.set_pressed_no_signal(false)
		_set_notice("未检测到 LM Studio 模型，先启动 LM Studio 服务并点击“刷新”。")
		return
	_save_ollama_settings()
	_update_tray()
	if pressed:
		_set_notice("已开启 LM Studio 国君：临朝议政与托梦密谈会调用所选本地模型；连接失败或输出不合法会自动回退离线规则脑。")
	else:
		_set_notice("已关闭本地国君：议政改用离线规则脑；托梦暂停。重新打开开关即可继续。")


func _on_model_selected(_index: int) -> void:
	_save_ollama_settings()
	_update_tray()
	if game_active:
		_set_notice("已切换本地国君模型为：%s。" % _get_selected_model())


# ───────────────────────── 存档与续接 ─────────────────────────

func _save_state() -> void:
	if state.is_empty():
		return
	var f: FileAccess = FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify({"version": 1, "state": state}))
	f.close()


func _load_state() -> bool:
	if not FileAccess.file_exists(SAVE_PATH):
		return false
	var f: FileAccess = FileAccess.open(SAVE_PATH, FileAccess.READ)
	if f == null:
		return false
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if not (parsed is Dictionary):
		return false
	var data: Dictionary = parsed
	var loaded: Variant = data.get("state", null)
	if not (loaded is Dictionary):
		return false
	var candidate: Dictionary = loaded
	if not candidate.has("nation_id") or not candidate.has("year") or not candidate.has("brain"):
		return false
	if not (candidate.get("history", []) is Array):
		return false
	state = candidate
	return true


func _resume_or_setup() -> void:
	if _load_state():
		game_active = true
		_tiers = _default_tiers()
		_advice_index = 1
		_forecast = {}
		_current_plan = {}
		_last_archive = {}
		_plan_note = ""
		_online_busy = false
		_dream_sealed = ""
		_dream_reaction = ""
		_dream_transcript = []
		_dream_busy = false
		_dream_pending_opening = false
		_dream_draft = ""
		var history: Array = state.get("history", [])
		if bool(state.get("report_open", false)) and not history.is_empty():
			_last_archive = history[history.size() - 1]
			mode = "report"
			_set_notice("已接续上次存档：岁末实录尚在案上，可落批注，再入下一年。")
		elif bool(state.get("finished", false)):
			mode = "final"
			_set_notice("已接续上次存档。")
		else:
			mode = "divination"
			_set_notice("已接续上次存档。")
		_render_scene(true)
		return
	game_active = false
	state = {}
	mode = "setup"
	_render_scene(true)
