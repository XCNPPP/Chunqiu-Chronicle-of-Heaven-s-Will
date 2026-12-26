extends Control
## W1 启动自检的纯展示层：只渲染只读诊断器给出的纯数据，不再接触任何内核对象。
## 背景：boot_diagnostics.gd 负责做一次只读自检并把结果压成字符串/数字；这里只负责画出来。

const ThemeKit = preload("res://godot/scripts/ui/theme/n1_theme.gd")
## W2-05 归位：BootDiagnostics 的诊断实现在 readmodel；展示层只保留纯数据读取别名。
const BootReadout = preload("res://godot/scripts/readmodel/boot_diagnostics.gd")

const C_BG := Color("#091019")
const C_PANEL := Color("#101b28")
const C_GOLD := Color("#d8b36a")
const C_GOLD_DIM := Color("#9d8559")
const C_TEXT := Color("#e7e2d6")
const C_DIM := Color("#93a0af")
const C_GREEN := Color("#8bc79a")
const C_RED := Color("#e08d7e")
const C_GREY := Color("#6f7d8c")

var _boot_data: Dictionary = {}
var _built: bool = false


class Backdrop:
	extends Control

	func _draw() -> void:
		var w: float = size.x
		var h: float = size.y
		draw_rect(Rect2(0, 0, w, h), Color("#091019"))
		draw_circle(Vector2(w * 0.84, h * 0.20), min(w, h) * 0.34, Color(0.62, 0.46, 0.24, 0.045))
		draw_circle(Vector2(w * 0.05, h * 0.98), min(w, h) * 0.30, Color(0.16, 0.28, 0.36, 0.14))


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = ThemeKit.make_theme()
	if _boot_data.is_empty():
		_boot_data = BootReadout.collect()
	_build_ui()


## 被测试/外部注入纯数据时使用；只接受字典，不接触任何对象。
func apply_boot_data(data: Dictionary) -> void:
	_boot_data = data.duplicate(true)
	if is_inside_tree():
		_build_ui()


func _build_ui() -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	_built = true

	var backdrop: Backdrop = Backdrop.new()
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var margin: MarginContainer = MarginContainer.new()
	add_child(margin)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 56)
	margin.add_theme_constant_override("margin_right", 56)
	margin.add_theme_constant_override("margin_top", 46)
	margin.add_theme_constant_override("margin_bottom", 28)

	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	margin.add_child(col)

	col.add_child(ThemeKit.label("春秋 · 天意纪", 40, C_GOLD))
	col.add_child(ThemeKit.label("天意在上，国君在朝，君执其要", 17, C_TEXT))

	var sub_row: HBoxContainer = HBoxContainer.new()
	col.add_child(sub_row)
	sub_row.add_child(ThemeKit.label("W1 · 工程底座与数据契约", 15, C_GOLD_DIM))
	sub_row.add_child(ThemeKit.spacer(true))
	sub_row.add_child(ThemeKit.label("N1 灰盒", 14, C_GOLD_DIM))
	col.add_child(ThemeKit.make_rule())

	col.add_child(ThemeKit.label("先让规则、时钟、状态与存档站稳，玩法从 W2 起按已确认清单逐包接入。", 17, C_TEXT))

	var ok: bool = bool(_boot_data.get("ok", false))
	var rows: Array = _boot_data.get("rows", []) as Array if _boot_data.get("rows", []) is Array else []
	var card: PanelContainer = PanelContainer.new()
	card.name = "BootCard"
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_theme_stylebox_override("panel", ThemeKit.card_style(ThemeKit.C_PANEL, Color(0.78, 0.64, 0.38, 0.42), 14, 26.0, 18.0))
	col.add_child(card)

	var inner: VBoxContainer = VBoxContainer.new()
	inner.add_theme_constant_override("separation", 8)
	card.add_child(inner)

	var head: HBoxContainer = HBoxContainer.new()
	inner.add_child(head)
	head.add_child(ThemeKit.label("启动自检", 23, C_GOLD))
	head.add_child(ThemeKit.spacer(true))
	if ok:
		head.add_child(ThemeKit.label("● 就绪", 15, C_GREEN))
	else:
		head.add_child(ThemeKit.label("● 未就绪", 15, C_RED))

	var grid: GridContainer = GridContainer.new()
	grid.name = "BootRows"
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 34)
	grid.add_theme_constant_override("v_separation", 7)
	inner.add_child(grid)
	for raw in rows:
		if not (raw is Dictionary):
			continue
		var row: Dictionary = raw as Dictionary
		var left: Label = ThemeKit.label(str(row.get("label", "")), 16, C_DIM)
		left.custom_minimum_size = Vector2(112, 0)
		grid.add_child(left)
		var right: Label = ThemeKit.wrap_label(str(row.get("value", "")), 16, C_TEXT if ok else C_RED)
		right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(right)

	if not ok:
		var err: Label = ThemeKit.wrap_label("启动自检未通过：%s" % str(_boot_data.get("error", "未知错误")), 15, ThemeKit.C_WARN)
		err.name = "BootError"
		inner.add_child(err)

	if ok:
		inner.add_child(ThemeKit.label("这是可运行的技术基线，不是可玩 Demo。W2 起才会出现 2D 活地图、只读外壳与详情页。", 15, C_DIM))
	else:
		inner.add_child(ThemeKit.label("这是只读错误态：没有修改数据，也没有写入存档；请修复后重新启动。", 15, C_DIM))

	var foot: HBoxContainer = HBoxContainer.new()
	col.add_child(foot)
	foot.add_child(ThemeKit.label("独立工程 N1_灰盒 · 当前分支 n1-greybox", 14, C_GREY))
	foot.add_child(ThemeKit.spacer(true))
	foot.add_child(ThemeKit.label("v0.2.0 原型保留在 main · 不覆盖旧存档", 14, C_GREY))
