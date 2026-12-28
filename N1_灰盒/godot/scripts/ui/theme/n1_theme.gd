extends RefCounted
## W2-04 统一只读外壳主题：深炭蓝底、金铜重点、暖白正文、冷灰辅助色；仅代码绘制，无外部素材。

const C_BG := Color("#091019")
const C_PANEL := Color("#101b28")
const C_PANEL_DEEP := Color("#0b1520")
const C_PANEL_INSET := Color("#0d1925")
const C_GOLD := Color("#d8b36a")
const C_GOLD_DIM := Color("#9d8559")
const C_GOLD_BORDER := Color(0.80, 0.67, 0.43, 0.48)
const C_TEXT := Color("#e7e2d6")
const C_DIM := Color("#93a0af")
const C_GREY := Color("#6f7d8c")
const C_GREEN := Color("#8bc79a")
const C_RED := Color("#e08d7e")
const C_WARN := Color("#f0c674")
const C_NAV_HOVER := Color("#1a2b3d")
const C_NAV_ACTIVE := Color("#3a2e1f")

const FONT_BRAND := 26
const FONT_PAGE_TITLE := 26
const FONT_SECTION := 20
const FONT_BODY := 16
const FONT_SUB := 15
const FONT_SMALL := 14

const FONT_NAMES := ["Microsoft YaHei", "Noto Sans CJK SC", "SimSun", "sans-serif"]


static func make_font() -> SystemFont:
	var f: SystemFont = SystemFont.new()
	f.font_names = PackedStringArray(FONT_NAMES)
	f.allow_system_fallback = true
	f.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_DISABLED
	return f


static func style_box(bg: Color, border: Color = Color(0, 0, 0, 0), radius: int = 10, border_width: int = 1, margin_x: float = 0.0, margin_y: float = 0.0) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_width)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = margin_x
	sb.content_margin_right = margin_x
	sb.content_margin_top = margin_y
	sb.content_margin_bottom = margin_y
	return sb


static func make_theme() -> Theme:
	var t: Theme = Theme.new()
	t.default_font = make_font()
	t.default_font_size = FONT_BODY
	t.set_color("font_color", "Label", C_TEXT)
	t.set_color("font_color", "Button", C_TEXT)
	t.set_color("font_hover_color", "Button", Color("#fff0cf"))
	t.set_color("font_pressed_color", "Button", Color("#fff0cf"))
	t.set_color("font_focus_color", "Button", Color("#fff0cf"))
	t.set_color("font_disabled_color", "Button", C_GREY)
	t.set_stylebox("normal", "Button", style_box(Color("#182636"), Color(0.72, 0.59, 0.37, 0.48), 8, 1, 14.0, 8.0))
	t.set_stylebox("hover", "Button", style_box(Color("#22384c"), Color(0.82, 0.69, 0.44, 0.72), 8, 1, 14.0, 8.0))
	t.set_stylebox("pressed", "Button", style_box(Color("#4a3a24"), Color(0.90, 0.78, 0.52, 0.85), 8, 1, 14.0, 8.0))
	t.set_stylebox("focus", "Button", style_box(Color(0, 0, 0, 0), Color(0.94, 0.83, 0.58, 0.92), 8, 1, 14.0, 8.0))
	t.set_stylebox("hover_pressed", "Button", style_box(Color("#4a3a24"), Color(0.94, 0.83, 0.58, 0.95), 8, 1, 14.0, 8.0))
	t.set_stylebox("disabled", "Button", style_box(Color("#121c27"), Color(0.35, 0.39, 0.44, 0.35), 8, 1, 14.0, 8.0))
	return t


static func label(text: String, font_size: int = FONT_BODY, color: Color = C_TEXT) -> Label:
	var l: Label = Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


static func wrap_label(text: String, font_size: int = FONT_BODY, color: Color = C_TEXT) -> Label:
	var l: Label = label(text, font_size, color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l


static func kicker(text: String) -> Label:
	return label(text, FONT_SMALL, C_GOLD_DIM)


static func page_title(text: String) -> Label:
	return label(text, FONT_PAGE_TITLE, C_GOLD)


static func section_title(text: String) -> Label:
	return label(text, FONT_SECTION, C_GOLD)


static func make_rule(color: Color = Color(0.82, 0.68, 0.42, 0.30)) -> ColorRect:
	var r: ColorRect = ColorRect.new()
	r.color = color
	r.custom_minimum_size = Vector2(0, 1)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


static func spacer(expand: bool = true) -> Control:
	var c: Control = Control.new()
	if expand:
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


static func card_style(bg: Color = C_PANEL, border: Color = C_GOLD_BORDER, radius: int = 10, margin_x: float = 18.0, margin_y: float = 14.0) -> StyleBoxFlat:
	return style_box(bg, border, radius, 1, margin_x, margin_y)


static func pill(text: String, fg: Color = C_GOLD, bg: Color = Color(0.17, 0.13, 0.08, 0.85), border: Color = Color(0.72, 0.59, 0.37, 0.48)) -> PanelContainer:
	var p: PanelContainer = PanelContainer.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_theme_stylebox_override("panel", style_box(bg, border, 8, 1, 10.0, 3.0))
	var l: Label = label(text, FONT_SMALL, fg)
	l.name = "PillLabel"
	p.add_child(l)
	return p
