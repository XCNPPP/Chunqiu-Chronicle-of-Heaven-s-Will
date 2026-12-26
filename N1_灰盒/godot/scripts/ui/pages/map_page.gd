extends "res://godot/scripts/ui/pages/page_base.gd"
## W2-04 地图页：把 W2-03 的只读地图作为嵌入组件挂进 GameShell。
## 夹具由 GameShell 注入；页面切换只隐藏节点，不重建、不清空选中/相机/图层，不读取规则/存档/网络。

const MapPreviewScreen = preload("res://godot/scripts/ui/map_preview_screen.gd")

var _title_label: Label
var _summary_label: Label
var _status_pill: PanelContainer
var _status_pill_label: Label
var _preview: Control


func _rebuild_page() -> void:
	if _preview == null:
		_build_once()
	_update_header()


func _build_once() -> void:
	mouse_filter = Control.MOUSE_FILTER_PASS
	# 与其他 7 页保持同一页边距；地图页不整体滚动，只让嵌入的地图/图例使用剩余高度。
	var margin: MarginContainer = MarginContainer.new()
	margin.name = "MapPageMargin"
	margin.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(margin)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 22)
	margin.add_theme_constant_override("margin_right", 22)
	margin.add_theme_constant_override("margin_top", 14)
	margin.add_theme_constant_override("margin_bottom", 8)
	var body: VBoxContainer = VBoxContainer.new()
	body.name = "MapPageBody"
	body.add_theme_constant_override("separation", 4)
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	margin.add_child(body)

	var header: HBoxContainer = HBoxContainer.new()
	header.name = "MapPageHeader"
	header.add_theme_constant_override("separation", 10)
	body.add_child(header)

	var title_col: VBoxContainer = VBoxContainer.new()
	title_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_col.add_theme_constant_override("separation", 0)
	header.add_child(title_col)

	_title_label = UI.label("地图", UI.FONT_PAGE_TITLE, UI.C_GOLD)
	_title_label.name = "MapPageTitle"
	title_col.add_child(_title_label)
	_summary_label = UI.wrap_label("", UI.FONT_SMALL, UI.C_DIM)
	_summary_label.name = "MapPageSummary"
	title_col.add_child(_summary_label)

	_status_pill = UI.pill("W2 占位")
	_status_pill.name = "MapPageStatusBadge"
	_status_pill.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	header.add_child(_status_pill)
	_status_pill_label = _status_pill.get_node_or_null("PillLabel") as Label

	_preview = MapPreviewScreen.new()
	_preview.name = "MapPreviewEmbed"
	_preview.embed_mode = true
	_preview.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_preview.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(_preview)


func _update_header() -> void:
	if _title_label == null:
		return
	_title_label.text = _safe_text(page_data.get("title", ""), "地图")
	_summary_label.text = _safe_text(page_data.get("summary", ""), "占位地图：W2-02 的图层与图例；真实数据适配尚未接入。")
	if _status_pill_label != null:
		_status_pill_label.text = _status_text()


## 由 GameShell 在夹具加载完成后注入；返回是否成功应用到地图视口。
func set_fixture_result(result: Dictionary) -> bool:
	if _preview == null:
		_build_once()
		_update_header()
	return _preview.set_fixture_result(result)


func on_page_hidden() -> void:
	if _preview != null and _preview.has_method("on_page_hidden"):
		_preview.call("on_page_hidden")


func get_map_preview() -> Control:
	return _preview


func get_view_state() -> Dictionary:
	if _preview != null and _preview.has_method("get_read_state"):
		return _preview.call("get_read_state") as Dictionary
	return {}
