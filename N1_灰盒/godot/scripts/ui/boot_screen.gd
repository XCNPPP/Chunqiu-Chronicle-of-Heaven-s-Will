extends Control
## N1 W1 启动屏：只展示工程底座是否就绪；不含任何玩法操作。
## W1 的验收对象是核心规则/时钟/存档/测试，不是本画面的美术。

const DataCatalog = preload("res://godot/scripts/core/data_catalog.gd")
const RulesCore = preload("res://godot/scripts/core/rules_core.gd")
const SaveStore = preload("res://godot/scripts/core/save_store.gd")

const C_INK := Color("#0a111a")
const C_PANEL := Color("#101b28")
const C_GOLD := Color("#d8b36a")
const C_GOLD_DIM := Color("#9d8559")
const C_TEXT := Color("#e7e2d6")
const C_DIM := Color("#93a0af")
const C_GREEN := Color("#90c79a")
const C_RED := Color("#e28b7d")


class Backdrop:
	extends Control

	func _draw() -> void:
		var w: float = size.x
		var h: float = size.y
		draw_rect(Rect2(0, 0, w, h), Color("#091019"))
		draw_circle(Vector2(w * 0.82, h * 0.26), min(w, h) * 0.34, Color(0.62, 0.46, 0.24, 0.06))
		draw_circle(Vector2(w * 0.82, h * 0.26), min(w, h) * 0.21, Color(0.78, 0.58, 0.30, 0.035))
		draw_circle(Vector2(w * 0.04, h * 1.02), min(w, h) * 0.32, Color(0.16, 0.28, 0.36, 0.18))
		for i in range(1, 6):
			var y: float = h - 16.0 - float(i) * 16.0
			draw_line(Vector2(w * 0.05, y), Vector2(w * 0.95, y + 28.0), Color(0.55, 0.45, 0.30, 0.035), 1.0)


var _boot: Dictionary = {}


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = _make_theme()
	_boot = _boot_core()
	_build_ui()


func _make_theme() -> Theme:
	var t: Theme = Theme.new()
	var f: SystemFont = SystemFont.new()
	f.font_names = PackedStringArray(["Microsoft YaHei", "Noto Sans CJK SC", "SimSun", "sans-serif"])
	f.allow_system_fallback = true
	f.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_DISABLED
	t.default_font = f
	t.default_font_size = 16
	return t


func _boot_core() -> Dictionary:
	var clock_res: Dictionary = DataCatalog.load_clock_config()
	if not bool(clock_res.get("ok", false)):
		return {"ok": false, "error": "时钟配置读取失败：" + str(clock_res.get("error", "未知错误"))}
	var reg_res: Dictionary = DataCatalog.load_state_registry()
	if not bool(reg_res.get("ok", false)):
		return {"ok": false, "error": "状态桶配置读取失败：" + str(reg_res.get("error", "未知错误"))}
	var manifest_res: Dictionary = DataCatalog.load_schema_manifest()
	if not bool(manifest_res.get("ok", false)):
		return {"ok": false, "error": "schema 清单读取失败：" + str(manifest_res.get("error", "未知错误"))}
	var created: Dictionary = RulesCore.create(20261226, clock_res["data"], reg_res["data"], "N1_BOOT")
	if not bool(created.get("ok", false)):
		return {"ok": false, "error": "规则核心初始化失败：" + str(created.get("error", "未知错误"))}
	var manifest_schemas: Dictionary = manifest_res["data"]["schemas"]
	return {
		"ok": true,
		"rules": created["rules"],
		"clock": clock_res["data"],
		"schemas": manifest_schemas,
	}


func _build_ui() -> void:
	var backdrop: Backdrop = Backdrop.new()
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var margin: MarginContainer = MarginContainer.new()
	add_child(margin)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 56)
	margin.add_theme_constant_override("margin_right", 56)
	margin.add_theme_constant_override("margin_top", 40)
	margin.add_theme_constant_override("margin_bottom", 32)

	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	margin.add_child(col)

	var brand: Label = _label("春秋 · 天意纪", 38, C_GOLD)
	col.add_child(brand)

	var sub: HBoxContainer = HBoxContainer.new()
	sub.add_theme_constant_override("separation", 14)
	col.add_child(sub)
	sub.add_child(_label("天意在上，国君在朝，君执其要", 16, C_TEXT))
	sub.add_child(_spacer())
	sub.add_child(_label("N1 灰盒", 15, C_GOLD_DIM))

	var rule: ColorRect = ColorRect.new()
	rule.color = Color(0.82, 0.68, 0.42, 0.28)
	rule.custom_minimum_size = Vector2(0, 1)
	col.add_child(rule)
	col.add_child(_spacer(12))

	var kicker: Label = _label("W1 · 工程底座与数据契约", 15, C_GOLD)
	col.add_child(kicker)
	col.add_child(_label("先让规则、时钟、状态与存档站稳；玩法从 W2 起按已确认清单逐包接入。", 20, C_TEXT))
	col.add_child(_spacer(8))

	var card: PanelContainer = PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_theme_stylebox_override("panel", _card_style())
	col.add_child(card)

	var inner: VBoxContainer = VBoxContainer.new()
	inner.add_theme_constant_override("separation", 12)
	card.add_child(inner)

	var card_title_row: HBoxContainer = HBoxContainer.new()
	inner.add_child(card_title_row)
	var card_title: Label = _label("启动自检", 22, C_GOLD)
	card_title_row.add_child(card_title)
	card_title_row.add_child(_spacer())
	var ok: bool = bool(_boot.get("ok", false))
	var badge: Label = _label("● 就绪" if ok else "● 未就绪", 16, C_GREEN if ok else C_RED)
	card_title_row.add_child(badge)

	if not ok:
		var err: Label = _label(str(_boot.get("error", "未知错误")), 16, C_RED)
		err.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		inner.add_child(err)
		_build_footer(col)
		return

	var rules: RefCounted = _boot["rules"]
	var clock: Dictionary = rules.clock_snapshot()
	var view: Dictionary = rules.get_view()
	var schemas: Dictionary = _boot["schemas"]
	var schema_files: int = 0
	for key in schemas.keys():
		if DataCatalog.read_json(DataCatalog.SCHEMA_DIR + str(schemas[key])).get("ok", false):
			schema_files += 1

	var grid: GridContainer = GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 26)
	grid.add_theme_constant_override("v_separation", 9)
	inner.add_child(grid)
	_grid_row(grid, "数据契约", "%d / %d 份 schema 可读取 · 引擎不直接写状态" % [schema_files, schemas.size()])
	_grid_row(grid, "时钟", "%s · %s · 每年 360 日（12 月 × 30 日）" % [_year_label(int(clock["year"])), _month_label(int(clock["month"])), ])
	_grid_row(grid, "状态写入闸", "已生效 · 资源 %d 项 · 标记 %d 项 · 审计记录 %d 条" % [(view["resources"] as Dictionary).size(), (view["flags"] as Dictionary).size(), int(view.get("effect_count", 0))])
	_grid_row(grid, "确定性随机", "固定种子 · 天气/虫害/疫病/官员失误等分域独立")
	_grid_row(grid, "存档", "独立目录 %s（与 v0.2 原型隔离）" % SaveStore.DEFAULT_DIR)
	_grid_row(grid, "当前范围", "W1 底座：空年可运行 · 未做地图/经济/官员/AI 国君玩法")

	var note: Label = _label("这是可运行的技术基线，不是可玩 Demo。W2 才会出现 2D 活地图与只读界面；在 W1 里没有任何玩家操作入口。", 14, C_DIM)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	inner.add_child(note)

	_build_footer(col)


func _build_footer(col: VBoxContainer) -> void:
	col.add_child(_spacer())
	var line: ColorRect = ColorRect.new()
	line.color = Color(0.82, 0.68, 0.42, 0.18)
	line.custom_minimum_size = Vector2(0, 1)
	col.add_child(line)
	var footer: HBoxContainer = HBoxContainer.new()
	col.add_child(footer)
	var left: Label = _label("独立工程 N1_灰盒 · 当前分支 n1-greybox", 13, C_DIM)
	footer.add_child(left)
	footer.add_child(_spacer())
	var right: Label = _label("v0.2.0 原型保留在 main · 不覆盖旧存档", 13, C_DIM)
	footer.add_child(right)


func _grid_row(grid: GridContainer, key: String, value: String) -> void:
	var k: Label = _label(key, 15, C_DIM)
	k.custom_minimum_size = Vector2(118, 0)
	grid.add_child(k)
	var v: Label = _label(value, 16, C_TEXT)
	v.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_child(v)


func _label(text: String, font_size: int, color: Color) -> Label:
	var l: Label = Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	return l


func _spacer(height: int = 0) -> Control:
	var s: Control = Control.new()
	if height > 0:
		s.custom_minimum_size = Vector2(0, height)
	else:
		s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return s


func _card_style() -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = Color(C_PANEL, 0.95)
	sb.border_color = Color(0.66, 0.52, 0.32, 0.5)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(12)
	sb.content_margin_left = 28
	sb.content_margin_right = 28
	sb.content_margin_top = 24
	sb.content_margin_bottom = 24
	sb.shadow_color = Color(0, 0, 0, 0.25)
	sb.shadow_size = 8
	return sb


func _year_label(year: int) -> String:
	if year <= 0:
		return "公元前%d年" % abs(year)
	return "公元%d年" % year


func _month_label(month: int) -> String:
	var seasons: Array = ["春", "夏", "秋", "冬"]
	var idx: int = (month - 1) / 3
	var in_season: int = (month - 1) % 3
	var names: Array = ["孟", "仲", "季"]
	return "%s·%s月" % [seasons[idx], names[in_season]]
