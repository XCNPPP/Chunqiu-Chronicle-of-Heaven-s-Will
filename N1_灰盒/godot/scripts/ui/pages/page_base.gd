extends Control
## W2-04 只读页面的公共骨架：所有页面只接收纯数据（page_data + shell_context），不加载夹具、不写状态。
## 默认字号：正文 16、辅助/标签 14、页面标题 26、卡片标题 20；不新增 <14px 的正文。

const UI = preload("res://godot/scripts/ui/theme/n1_theme.gd")

var page_data: Dictionary = {}
var shell_context: Dictionary = {}
var _built: bool = false


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_PASS
	if not _built:
		_rebuild_page()


func _rebuild_page() -> void:
	pass


func set_page_data(data: Dictionary, context: Dictionary) -> void:
	page_data = data.duplicate(true) if data != null else {}
	shell_context = context.duplicate(true) if context != null else {}
	if not is_inside_tree():
		return
	_rebuild_page()


func _clear_page_children() -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()


func _safe_text(value: Variant, fallback: String = "") -> String:
	if value == null or typeof(value) == TYPE_NIL:
		return fallback
	var text: String = str(value)
	if text.strip_edges().is_empty():
		return fallback
	return text


func _status_text(fallback: String = "W2 占位") -> String:
	return _safe_text(page_data.get("status", ""), fallback)


## 半透明/无主题继承的页面底色：地图页不需要它，文本页用统一的滚动容器。返回页面内容列。
func _begin_scroll_page() -> VBoxContainer:
	_clear_page_children()
	_built = true
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.name = "PageScroll"
	scroll.set_meta("n1_readonly_action", "scroll_view")
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(scroll)
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var margin: MarginContainer = MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.size_flags_vertical = Control.SIZE_EXPAND_FILL
	margin.add_theme_constant_override("margin_left", 22)
	margin.add_theme_constant_override("margin_right", 22)
	margin.add_theme_constant_override("margin_top", 18)
	margin.add_theme_constant_override("margin_bottom", 22)
	scroll.add_child(margin)

	var col: VBoxContainer = VBoxContainer.new()
	col.name = "PageContent"
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 12)
	margin.add_child(col)
	return col


## 页面标题区：kicker + 夹具 status 徽标 / 标题 / 摘要 / 分隔线。标题与摘要均来自夹具。
func add_page_header(parent: VBoxContainer, kicker_text: String = "只读骨架 · 占位数据") -> void:
	var head: HBoxContainer = HBoxContainer.new()
	parent.add_child(head)
	head.add_child(UI.kicker(kicker_text))
	head.add_child(UI.spacer(true))
	var badge: PanelContainer = UI.pill(_status_text())
	badge.name = "PageStatusBadge"
	head.add_child(badge)

	var title: Label = UI.page_title(_safe_text(page_data.get("title", ""), "（未提供页面标题）"))
	title.name = "PageTitle"
	parent.add_child(title)

	var summary: Label = UI.wrap_label(_safe_text(page_data.get("summary", ""), "（未提供页面摘要；安全空态）"), UI.FONT_BODY, UI.C_DIM)
	summary.name = "PageSummary"
	parent.add_child(summary)
	parent.add_child(UI.make_rule())


## 加一张带标题的只读卡片，返回正文容器。
func add_card(parent: VBoxContainer, title_text: String, subtitle_text: String = "", small_note: String = "") -> VBoxContainer:
	var card: PanelContainer = PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.mouse_filter = Control.MOUSE_FILTER_PASS
	card.add_theme_stylebox_override("panel", UI.card_style())
	parent.add_child(card)
	var body: VBoxContainer = VBoxContainer.new()
	body.add_theme_constant_override("separation", 8)
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_child(body)
	if not title_text.is_empty():
		var title_row: HBoxContainer = HBoxContainer.new()
		body.add_child(title_row)
		title_row.add_child(UI.section_title(title_text))
		title_row.add_child(UI.spacer(true))
		if not small_note.is_empty():
			title_row.add_child(UI.label(small_note, UI.FONT_SMALL, UI.C_GOLD_DIM))
	if not subtitle_text.is_empty():
		body.add_child(UI.wrap_label(subtitle_text, UI.FONT_SMALL, UI.C_DIM))
	return body


func add_row(parent: VBoxContainer, left_text: String, right_text: String, right_color: Color = UI.C_TEXT, left_width: float = 150.0) -> void:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	parent.add_child(row)
	var left: Label = UI.label(left_text, UI.FONT_SUB, UI.C_DIM)
	left.custom_minimum_size = Vector2(left_width, 0)
	left.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	row.add_child(left)
	var right: Label = UI.wrap_label(right_text, UI.FONT_BODY, right_color)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	row.add_child(right)


func add_divider(parent: VBoxContainer) -> void:
	var line: ColorRect = ColorRect.new()
	line.color = Color(0.70, 0.72, 0.76, 0.14)
	line.custom_minimum_size = Vector2(0, 1)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(line)


func add_note(parent: VBoxContainer, text: String, color: Color = UI.C_GREY) -> void:
	parent.add_child(UI.wrap_label(text, UI.FONT_SMALL, color))


## 占位语义的醒目声明（供每个页面在摘要下重复强调，避免被误当真实数据）。
func add_placeholder_ribbon(parent: VBoxContainer, text: String = "占位结构 · 待后续工作包接入真实数据 · 不展示真实收益/数值") -> void:
	var p: PanelContainer = PanelContainer.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p.add_theme_stylebox_override("panel", UI.style_box(Color(0.13, 0.11, 0.075, 0.72), Color(0.72, 0.59, 0.37, 0.42), 8, 1, 12.0, 7.0))
	parent.add_child(p)
	p.add_child(UI.wrap_label(text, UI.FONT_SMALL, UI.C_GOLD))
