extends Control
## W2-04 只读主界面骨架：GameShell 是唯一夹具加载入口；这里不读规则/存档/网络，不生成真实治理数据。
## 玩家只能：切换 8 个只读页面、在地图页平移/缩放/开关本地图层/悬停/点选/清除；没有任何治理操作。

const UI = preload("res://godot/scripts/ui/theme/n1_theme.gd")
const W2ViewProvider = preload("res://godot/scripts/readmodel/w2_view_provider.gd")
## W2-05 归位：只预加载 readmodel 的纯数据诊断器（旧名 BootDiagnostics 不再出现在 UI 代码）。
const BootReadout = preload("res://godot/scripts/readmodel/boot_diagnostics.gd")
const NavButton = preload("res://godot/scripts/ui/shell/nav_button.gd")
const OverviewPage = preload("res://godot/scripts/ui/pages/overview_page.gd")
const MapPage = preload("res://godot/scripts/ui/pages/map_page.gd")
const GranaryPage = preload("res://godot/scripts/ui/pages/granary_page.gd")
const FinancePage = preload("res://godot/scripts/ui/pages/finance_page.gd")
const OfficialsPage = preload("res://godot/scripts/ui/pages/officials_page.gd")
const CouncilPage = preload("res://godot/scripts/ui/pages/council_page.gd")
const HistoryPage = preload("res://godot/scripts/ui/pages/history_page.gd")
const SettingsPage = preload("res://godot/scripts/ui/pages/settings_page.gd")
## S03：N1 真实只读会话装配器与纯数据投影 helper（页面只拿纯数据，不拿会话对象）。
const SessionFactory = preload("res://godot/scripts/readmodel/n1_session_factory.gd")
const N1UiReader = preload("res://godot/scripts/readmodel/n1_ui_reader.gd")

signal page_changed(page_id: String)
signal fixture_reloaded(ok: bool)

const DEFAULT_PAGE_ID := "map"
const PAGE_IDS: Array[String] = ["overview", "map", "granary", "finance", "officials", "council", "history", "settings"]
## S03：真实规则投影三页的页首摘要（N1 未接时前面拼「未接 / 不可用 + 原因」）。
const N1_PAGE_SUMMARIES := {
	"overview": "真实规则只读投影（N1ReadModel · W4-01 财政 + W3 仓储）；顶栏与侧栏保留 W2 壳层占位，不是真实读数。",
	"granary": "真实规则只读投影（N1ReadModel.granary · W3 仓储账本）；未提供字段保留字段位并标注原因。",
	"finance": "真实规则只读投影（N1ReadModel.finance · W4-01 赋役）；未提供字段保留字段位并标注原因。",
}
## S07：天意（W7）模块在会话中可用时，council / history 两页改由真实规则投影（天意闭环 / 因果时间线）。
## 文本保留 W2-04 契约关键词（国策与议政/纪要/W6/W7/占位；国史/秘录/W6/W7/占位），占位声明仍明示未接项。
const DESTINY_PAGE_SUMMARIES := {
	"council": "国策与议政：国策包 / 议政纪要待 W6 接入（占位）；天意占卜 / 托梦 / 封存 / 批注 / 四祭（W7）为真实规则投影 —— 写入只经网关（ui_destiny），不改 W3/W4 数值。",
	"history": "国史与秘录：编年与因果时间线（W7 真实规则投影）；人物列传 / 议政卷宗待 W5→W6 接入（占位）—— 纪要引用与四时祭祀逐条可溯源。",
}
const PAGE_SCRIPTS := {
	"overview": OverviewPage,
	"map": MapPage,
	"granary": GranaryPage,
	"finance": FinancePage,
	"officials": OfficialsPage,
	"council": CouncilPage,
	"history": HistoryPage,
	"settings": SettingsPage,
}
const PAGE_TITLES := {
	"overview": "国势总览",
	"map": "地图",
	"granary": "粮仓 / 田亩",
	"finance": "财政",
	"officials": "官员",
	"council": "国策与议政",
	"history": "国史 / 秘录",
	"settings": "设置",
}


class Backdrop:
	extends Control

	func _draw() -> void:
		var w: float = size.x
		var h: float = size.y
		draw_rect(Rect2(0, 0, w, h), UI.C_BG)
		draw_circle(Vector2(w * 0.88, h * 0.12), min(w, h) * 0.36, Color(0.62, 0.46, 0.24, 0.04))
		draw_circle(Vector2(w * 0.04, h * 0.98), min(w, h) * 0.34, Color(0.16, 0.28, 0.36, 0.10))


var _fixture_loader: Callable = Callable()
var _fixture_ok: bool = false
var _fixture_error: String = ""
var _fixture_result: Dictionary = {}
var _fixture_data: Dictionary = {}
var _fixture_source: String = ""
var _diagnostics: Dictionary = {}
var _pages: Dictionary = {}
var _nav_buttons: Dictionary = {}
var _current_page_id: String = ""
var _topbar_nation: Label
var _topbar_date: Label
var _metrics_box: HBoxContainer
var _metrics_empty_label: Label
var _status_fixture: Label
var _status_source: Label
var _status_readonly: Label
var _page_area: Control
var _page_host: Control
var _error_overlay: Control
var _error_text: Label
var _retry_button: Button
## S03：真实 N1 只读会话（仅 shell 持有）与其纯数据投影（下发给三页）。
var _n1_session: Variant = null
var _n1_view: Dictionary = {}
var _n1_ok: bool = false
var _n1_error: String = ""
var _page_data_raw: Dictionary = {}
var _page_fixture_summary: Dictionary = {}
var _n1_destiny_ok: bool = false


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = UI.make_theme()
	_diagnostics = BootReadout.collect()
	if _n1_session == null and _n1_view.is_empty():
		_init_n1_default()
	_build_shell()
	_load_fixture()


# ---------------------------------------------------------------- 公共只读查询 / 测试注入


func set_fixture_loader(loader: Callable) -> void:
	_fixture_loader = loader
	if is_inside_tree():
		_load_fixture()


func reload_fixture() -> void:
	if is_inside_tree():
		_load_fixture()


func is_fixture_ok() -> bool:
	return _fixture_ok


func get_fixture_error() -> String:
	return _fixture_error


func get_current_page_id() -> String:
	return _current_page_id


func get_page_ids() -> Array:
	return PAGE_IDS.duplicate()


func get_page(page_id: String) -> Control:
	return _pages.get(page_id) as Control


func get_pages() -> Dictionary:
	return _pages.duplicate()


func get_nav_button(page_id: String) -> Button:
	return _nav_buttons.get(page_id) as Button


func get_map_page() -> Control:
	return _pages.get("map") as Control


func get_diagnostics() -> Dictionary:
	return _diagnostics.duplicate(true)


# ---------------------------------------------------------------- S03 真实只读投影注入 / 刷新


## 默认入口：用共享装配器构建真实 N1 会话（失败时三页显示未接 + 原因）。
func _init_n1_default() -> void:
	# 默认入口保持 M1 口径（build_wired_default）：三页真实投影 + W2 其余页占位；旧 M1/W2 UI 门禁以该装配为基线。
	# M2 全量试看（W4-min + 官员 + 预算 + 天意 + AI 模块，含 council/history 真实投影与天意交互）用命令行用户参数显式开启：
	#   godot --path N1_灰盒 -- --n1-m2
	var want_m2: bool = OS.get_cmdline_user_args().has("--n1-m2")
	var result_v: Variant = null
	if want_m2:
		result_v = SessionFactory.build_wired_m2_full_default()
		if typeof(result_v) != TYPE_DICTIONARY or not bool((result_v as Dictionary).get("ok", false)):
			var fail_msg: String = str((result_v as Dictionary).get("message", "")) if result_v is Dictionary else ""
			push_warning("N1 全量 M2 装配失败，退回 M1 最小装配: " + fail_msg)
			result_v = SessionFactory.build_wired_default()
	else:
		result_v = SessionFactory.build_wired_default()
	var result: Dictionary = (result_v as Dictionary) if result_v is Dictionary else {}
	if bool(result.get("ok", false)) and result.get("session") != null:
		_n1_session = result.get("session")
		_rebuild_n1_view()
		return
	_n1_session = null
	_n1_destiny_ok = false
	var code: String = str(result.get("code", ""))
	var message: String = str(result.get("message", "N1SessionFactory.build_wired_default 未返回 ok"))
	if message.strip_edges().is_empty():
		message = "未提供原因"
	var code_part: String = ("[%s] " % code) if not code.is_empty() else ""
	_n1_error = "N1 会话装配失败（factory）%s%s" % [code_part, message]
	_n1_view = N1UiReader.unavailable(_n1_error)
	_n1_ok = false


func _rebuild_n1_view() -> void:
	if _n1_session == null or not is_instance_valid(_n1_session):
		_n1_ok = false
		_n1_destiny_ok = false
		_n1_error = "未注入 N1 会话（N1ReadModel 不可用）"
		_n1_view = N1UiReader.unavailable(_n1_error)
		return
	if not _n1_session.has_method("read_model"):
		_n1_ok = false
		_n1_destiny_ok = false
		_n1_error = "注入对象未提供 read_model()（ReadModel 快照无数据）"
		_n1_view = N1UiReader.unavailable(_n1_error)
		return
	var snap_v: Variant = _n1_session.call("read_model")
	var projected: Dictionary = N1UiReader.project(snap_v)
	_n1_view = projected
	_n1_ok = bool(projected.get("ok", false))
	_n1_error = "" if _n1_ok else str(projected.get("reason", "ReadModel 投影不可用"))
	_n1_destiny_ok = _probe_destiny_available()


## S07：只读探测会话是否有天意（W7）模块可用（不写任何状态）。
func _probe_destiny_available() -> bool:
	if _n1_session == null or not is_instance_valid(_n1_session):
		return false
	if not _n1_session.has_method("read_model"):
		return false
	var ok_call: Variant = null
	# read_model(sections) 失败时可能返回 null 或非字典；这里完全容错。
	ok_call = _n1_session.call("read_model", ["destiny"])
	if typeof(ok_call) != TYPE_DICTIONARY:
		return false
	var d_v: Variant = (ok_call as Dictionary).get("destiny", {})
	if typeof(d_v) != TYPE_DICTIONARY:
		return false
	return bool((d_v as Dictionary).get("available", false))


## 测试/宿主注入会话（session 对象只留在 shell；页面只拿投影后的纯数据）。
## session=null 时 error_message 作为未接原因显示在三页。
func set_n1_session(session: Variant, error_message: String = "") -> void:
	if session == null:
		_n1_session = null
		_n1_ok = false
		_n1_destiny_ok = false
		_n1_error = error_message.strip_edges() if not error_message.strip_edges().is_empty() else "未注入 N1 会话（N1ReadModel 不可用）"
		_n1_view = N1UiReader.unavailable(_n1_error)
	else:
		_n1_session = session
		_rebuild_n1_view()
	_apply_n1_to_pages()


## 重新读取 session.read_model() 并刷新三页（只读，不推进时钟、不写规则）。
func refresh_n1_view() -> void:
	_rebuild_n1_view()
	_apply_n1_to_pages()


func is_n1_ok() -> bool:
	return _n1_ok


func get_n1_error() -> String:
	return _n1_error


func get_n1_view() -> Dictionary:
	return _n1_view.duplicate(true)


func get_n1_session() -> Variant:
	return _n1_session


func _apply_n1_to_pages() -> void:
	for pid in ["overview", "granary", "finance"]:
		if not _pages.has(pid):
			continue
		var page: Control = _pages[pid] as Control
		if page == null or not is_instance_valid(page):
			continue
		var raw_v: Variant = _page_data_raw.get(pid, {})
		var raw: Dictionary = (raw_v as Dictionary) if raw_v is Dictionary else {}
		var data_copy: Dictionary = raw.duplicate(true)
		data_copy["summary"] = _n1_page_summary(pid)
		if pid == "overview":
			data_copy["status_strip"] = (_fixture_data.get("status_strip", {}) as Dictionary).duplicate(true)
		page.set_page_data(data_copy, _make_context())
	# S07：council（天意闭环）/ history（因果时间线）两页——session 只留在页面实例内部，不进 shell_context。
	for pid2 in ["council", "history"]:
		if not _pages.has(pid2):
			continue
		var page2: Control = _pages[pid2] as Control
		if page2 == null or not is_instance_valid(page2):
			continue
		if page2.has_method("set_n1_runtime"):
			page2.call("set_n1_runtime", _n1_session)
		var raw_v2: Variant = _page_data_raw.get(pid2, {})
		var raw2: Dictionary = (raw_v2 as Dictionary) if raw_v2 is Dictionary else {}
		var data_copy2: Dictionary = raw2.duplicate(true)
		if _n1_destiny_ok and _n1_ok:
			data_copy2["summary"] = str(DESTINY_PAGE_SUMMARIES.get(pid2, data_copy2.get("summary", "")))
		elif _page_fixture_summary.has(pid2):
			data_copy2["summary"] = str(_page_fixture_summary[pid2])
		page2.set_page_data(data_copy2, _make_context())


## S03：三页页首摘要改由真实 N1 投影状态决定（不再沿用 W2 夹具的「数据未接入」占位文案）。
func _n1_page_summary(pid: String) -> String:
	var base: String = str(N1_PAGE_SUMMARIES.get(pid, ""))
	if base.is_empty():
		return ""
	if _n1_ok:
		return base
	return "未接 / 不可用：%s（%s）" % [base, _n1_error]


func get_topbar_texts() -> Dictionary:
	var metrics: Array = []
	if _metrics_box != null:
		for chip in _metrics_box.get_children():
			var value_label: Label = chip.find_child("TopMetricValue", true, false) as Label
			var label_label: Label = chip.find_child("TopMetricLabel", true, false) as Label
			var unit_label: Label = chip.find_child("TopMetricUnit", true, false) as Label
			var trend_label: Label = chip.find_child("TopMetricTrend", true, false) as Label
			if value_label != null:
				metrics.append({
					"label": label_label.text if label_label != null else "",
					"value": value_label.text,
					"unit": unit_label.text if unit_label != null else "",
					"trend": trend_label.text if trend_label != null else "",
				})
	return {
		"nation": _topbar_nation.text if _topbar_nation != null else "",
		"date": _topbar_date.text if _topbar_date != null else "",
		"metrics": metrics,
	}


func get_status_texts() -> Dictionary:
	return {
		"fixture": _status_fixture.text if _status_fixture != null else "",
		"source": _status_source.text if _status_source != null else "",
		"readonly": _status_readonly.text if _status_readonly != null else "",
	}


func navigate_to(page_id: String) -> bool:
	if not _fixture_ok or not _pages.has(page_id):
		return false
	if _current_page_id == page_id:
		_sync_nav()
		return true
	if not _current_page_id.is_empty() and _pages.has(_current_page_id):
		var old_page: Control = _pages[_current_page_id] as Control
		if old_page.has_method("on_page_hidden"):
			old_page.call("on_page_hidden")
		old_page.visible = false
	var page: Control = _pages[page_id] as Control
	page.visible = true
	page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_current_page_id = page_id
	_sync_nav()
	page_changed.emit(page_id)
	return true


# ---------------------------------------------------------------- 夹具加载：唯一入口


func _default_loader() -> Dictionary:
	return W2ViewProvider.load_normal()


func _load_fixture() -> void:
	_dispose_pages()
	_page_data_raw.clear()
	_fixture_ok = false
	_fixture_error = ""
	_fixture_result = {}
	_fixture_data = {}
	_fixture_source = ""
	_current_page_id = ""
	_metrics_box.visible = false

	var result: Dictionary
	if _fixture_loader.is_valid():
		var raw: Variant = _fixture_loader.call()
		if raw is Dictionary:
			result = raw as Dictionary
		else:
			result = {"ok": false, "error": "夹具加载器没有返回字典"}
	else:
		result = _default_loader()

	var error: String = _validate_loader_result(result)
	if not error.is_empty():
		_enter_error_state(error)
		fixture_reloaded.emit(false)
		return

	_fixture_ok = true
	_fixture_result = result.duplicate(true)
	_fixture_data = (result.get("data", {}) as Dictionary).duplicate(true)
	_fixture_source = str(result.get("source_path", "")).strip_edges()
	if _fixture_source.is_empty():
		_fixture_source = "（注入夹具）"
	_build_pages()
	_update_topbar()
	_update_status_bar()
	_nav_buttons_update_enabled(true)
	_error_overlay.visible = false
	if not navigate_to(DEFAULT_PAGE_ID):
		_enter_error_state("无法打开默认地图页")
		fixture_reloaded.emit(false)
		return
	fixture_reloaded.emit(true)


func _validate_loader_result(result: Dictionary) -> String:
	if not bool(result.get("ok", false)):
		var e: String = str(result.get("error", "夹具读取失败（未提供原因）")).strip_edges()
		return e if not e.is_empty() else "夹具读取失败（未提供原因）"
	if not bool(result.get("fixture", false)):
		return "非占位夹具：fixture 必须为 true"
	var data: Variant = result.get("data")
	if not (data is Dictionary):
		return "夹具结果缺少 data"
	var d: Dictionary = data as Dictionary
	if not (d.get("entities") is Array):
		return "夹具缺少 entities 数组"
	if not (d.get("legend") is Dictionary):
		return "夹具缺少 legend"
	if not (d.get("pages") is Dictionary) or not ((d["pages"] as Dictionary).get("items") is Array):
		return "夹具缺少 pages.items"
	var by_id: Dictionary = {}
	for item in (d["pages"] as Dictionary)["items"] as Array:
		if item is Dictionary:
			by_id[str((item as Dictionary).get("id", ""))] = item
	for pid in PAGE_IDS:
		if not by_id.has(pid):
			return "夹具 pages.items 缺少页面：%s" % pid
	if not (d.get("status_strip") is Dictionary):
		return "夹具缺少 status_strip"
	return ""


func _enter_error_state(message: String) -> void:
	_fixture_ok = false
	_fixture_error = message
	_fixture_data = {}
	_fixture_result = {}
	_fixture_source = ""
	_current_page_id = ""
	_metrics_box.visible = false
	_topbar_nation.text = "—（占位）"
	_topbar_date.text = "—（占位）"
	_status_fixture.text = "夹具：读取失败（只读）"
	_status_source.text = "数据来源：无"
	_status_readonly.text = "未进入任何页面，未写回夹具"
	_nav_buttons_update_enabled(false)
	_sync_nav()
	if _error_text != null:
		_error_text.text = message
	_error_overlay.visible = true


func _build_pages() -> void:
	var context: Dictionary = _make_context()
	var items_by_id: Dictionary = {}
	for item in (_fixture_data["pages"] as Dictionary)["items"] as Array:
		if item is Dictionary:
			items_by_id[str((item as Dictionary).get("id", ""))] = item
	for pid in PAGE_IDS:
		var raw_page: Dictionary = items_by_id.get(pid, {}) as Dictionary
		var data_copy: Dictionary = raw_page.duplicate(true)
		_page_fixture_summary[pid] = str(raw_page.get("summary", ""))
		if N1_PAGE_SUMMARIES.has(pid):
			data_copy["summary"] = _n1_page_summary(pid)
		if pid == "overview":
			data_copy["status_strip"] = (_fixture_data.get("status_strip", {}) as Dictionary).duplicate(true)
		if (pid == "council" or pid == "history") and _n1_destiny_ok and _n1_ok:
			data_copy["summary"] = str(DESTINY_PAGE_SUMMARIES.get(pid, data_copy.get("summary", "")))
		_page_data_raw[pid] = data_copy.duplicate(true)
		var page: Control = (PAGE_SCRIPTS[pid] as Script).new() as Control
		page.name = "Page_" + pid
		page.visible = false
		if (pid == "council" or pid == "history") and page.has_method("set_n1_runtime"):
			page.call("set_n1_runtime", _n1_session)
		page.set_page_data(data_copy, context)
		_page_host.add_child(page)
		page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_pages[pid] = page
		if pid == "map":
			var map_page: Control = page as Control
			if map_page.has_method("set_fixture_result"):
				var applied: bool = bool(map_page.call("set_fixture_result", _fixture_result))
				if not applied:
					page.visible = false
					_enter_error_state("地图页无法应用夹具")
					return
	_update_nav_titles()


func _make_context() -> Dictionary:
	var data: Dictionary = _fixture_data
	var entities: Array = data.get("entities", []) as Array
	var kind_counts: Dictionary = {}
	for item in entities:
		if item is Dictionary:
			var kind: String = str((item as Dictionary).get("kind", ""))
			if not kind.is_empty():
				kind_counts[kind] = int(kind_counts.get(kind, 0)) + 1
	var layers: Array = (data.get("legend", {}) as Dictionary).get("layers", []) as Array
	var pages: Array = (data.get("pages", {}) as Dictionary).get("items", []) as Array
	return {
		"counts": {
			"entities": entities.size(),
			"kinds": kind_counts.size(),
			"layers": layers.size(),
			"pages": pages.size(),
		},
		"kind_counts": kind_counts,
		"source_path": _fixture_source,
		"diagnostics": _diagnostics.duplicate(true),
		"status_strip": (data.get("status_strip", {}) as Dictionary).duplicate(true),
		"n1": _n1_view.duplicate(true),
	}


func _dispose_pages() -> void:
	for pid in _pages.keys():
		var page: Control = _pages[pid] as Control
		if is_instance_valid(page):
			if page.get_parent() != null:
				page.get_parent().remove_child(page)
			page.queue_free()
	_pages.clear()
	_current_page_id = ""


# ---------------------------------------------------------------- 顶部国势条 / 指标


func _build_topbar() -> Control:
	var top: PanelContainer = PanelContainer.new()
	top.name = "TopBar"
	# D-W2-04-02：1280×720 基线下顶部状态带保持精简（约 64px），把高度留给只读内容。
	top.custom_minimum_size = Vector2(0, 66)
	top.mouse_filter = Control.MOUSE_FILTER_STOP
	var sb: StyleBoxFlat = UI.style_box(Color("#0c1824"), Color(0.82, 0.68, 0.42, 0.26), 0, 0)
	sb.border_width_bottom = 1
	sb.border_color = Color(0.82, 0.68, 0.42, 0.26)
	top.add_theme_stylebox_override("panel", sb)

	var margin: MarginContainer = MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 16)
	margin.add_theme_constant_override("margin_right", 14)
	margin.add_theme_constant_override("margin_top", 5)
	margin.add_theme_constant_override("margin_bottom", 5)
	top.add_child(margin)
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	margin.add_child(row)

	var brand: VBoxContainer = VBoxContainer.new()
	brand.name = "Brand"
	brand.custom_minimum_size = Vector2(196, 0)
	brand.add_theme_constant_override("separation", 0)
	row.add_child(brand)
	brand.add_child(UI.label("春秋 · 天意纪", UI.FONT_BRAND, UI.C_GOLD))
	brand.add_child(UI.label("N1 灰盒 · 只读骨架", UI.FONT_SMALL, UI.C_GOLD_DIM))

	row.add_child(_top_separator())
	var nation: VBoxContainer = VBoxContainer.new()
	nation.name = "TopNation"
	nation.custom_minimum_size = Vector2(96, 0)
	nation.add_theme_constant_override("separation", 0)
	row.add_child(nation)
	nation.add_child(UI.label("国号 · 占位", UI.FONT_SMALL, UI.C_DIM))
	_topbar_nation = UI.label("秦（占位）", 18, UI.C_TEXT)
	_topbar_nation.name = "TopNationValue"
	nation.add_child(_topbar_nation)

	row.add_child(_top_separator())
	var date: VBoxContainer = VBoxContainer.new()
	date.name = "TopDate"
	date.add_theme_constant_override("separation", 0)
	row.add_child(date)
	date.add_child(UI.label("岁时 · 占位", UI.FONT_SMALL, UI.C_DIM))
	_topbar_date = UI.label("公元前 770 年 · 春（占位）", UI.FONT_SUB, UI.C_TEXT)
	_topbar_date.name = "TopDateValue"
	date.add_child(_topbar_date)

	row.add_child(_top_separator())
	_metrics_box = HBoxContainer.new()
	_metrics_box.name = "TopMetrics"
	_metrics_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_metrics_box.add_theme_constant_override("separation", 7)
	row.add_child(_metrics_box)

	var pill: PanelContainer = UI.pill("只读")
	pill.name = "TopReadOnlyPill"
	pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(pill)
	return top


func _top_separator() -> ColorRect:
	var sep: ColorRect = ColorRect.new()
	sep.color = Color(0.80, 0.70, 0.50, 0.15)
	sep.custom_minimum_size = Vector2(1, 0)
	sep.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return sep


func _clear_metrics() -> void:
	for child in _metrics_box.get_children():
		_metrics_box.remove_child(child)
		child.queue_free()


func _update_topbar() -> void:
	var strip: Dictionary = _fixture_data.get("status_strip", {}) as Dictionary
	_topbar_nation.text = _safe_text(strip.get("nation", ""), "—（占位）")
	_topbar_date.text = _safe_text(strip.get("year_label", ""), "—（占位）")
	var metrics: Array = strip.get("metrics", []) as Array
	_clear_metrics()
	_metrics_box.visible = true
	if metrics.is_empty():
		var none_label: Label = UI.label("—（占位夹具未提供读数）", UI.FONT_SMALL, UI.C_DIM)
		none_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_metrics_box.add_child(none_label)
		return
	for idx in range(metrics.size()):
		if not (metrics[idx] is Dictionary):
			continue
		var md: Dictionary = metrics[idx] as Dictionary
		var chip: PanelContainer = PanelContainer.new()
		chip.name = "TopMetric_%d" % idx
		chip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		chip.add_theme_stylebox_override("panel", UI.style_box(Color("#0d1b29"), Color(0.55, 0.62, 0.70, 0.25), 7, 1, 8.0, 3.0))
		_metrics_box.add_child(chip)
		var col: VBoxContainer = VBoxContainer.new()
		col.add_theme_constant_override("separation", 0)
		col.mouse_filter = Control.MOUSE_FILTER_IGNORE
		chip.add_child(col)
		var r1: HBoxContainer = HBoxContainer.new()
		r1.add_theme_constant_override("separation", 6)
		r1.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_child(r1)
		var label: Label = UI.label(str(md.get("label", "读数")), UI.FONT_SMALL, UI.C_DIM)
		label.name = "TopMetricLabel"
		r1.add_child(label)
		r1.add_child(UI.spacer(true))
		var trend: String = str(md.get("trend", "—"))
		var trend_color: Color = UI.C_GREEN if (trend.contains("上升") or trend.contains("增")) else (UI.C_RED if (trend.contains("下降") or trend.contains("歉") or trend.contains("减")) else UI.C_DIM)
		var trend_label: Label = UI.label(trend, UI.FONT_SMALL, trend_color)
		trend_label.name = "TopMetricTrend"
		r1.add_child(trend_label)
		var r2: HBoxContainer = HBoxContainer.new()
		r2.add_theme_constant_override("separation", 4)
		r2.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_child(r2)
		var value_label: Label = UI.label(str(md.get("value", "—")), 18, UI.C_TEXT)
		value_label.name = "TopMetricValue"
		r2.add_child(value_label)
		var unit_label: Label = UI.label(str(md.get("unit", "（占位）")), UI.FONT_SMALL, UI.C_DIM)
		unit_label.name = "TopMetricUnit"
		unit_label.size_flags_vertical = Control.SIZE_SHRINK_END
		r2.add_child(unit_label)


# ---------------------------------------------------------------- 左侧导航 / 页面区 / 状态条


func _build_sidebar() -> Control:
	var side: PanelContainer = PanelContainer.new()
	side.name = "Sidebar"
	# D-W2-04-02 确认值：左侧固定导航 208px。
	side.custom_minimum_size = Vector2(208, 0)
	side.mouse_filter = Control.MOUSE_FILTER_STOP
	var sb: StyleBoxFlat = UI.style_box(Color("#0d1824"), Color(0.80, 0.67, 0.43, 0.22), 0, 0, 0.0, 0.0)
	sb.border_width_right = 1
	sb.border_color = Color(0.80, 0.67, 0.43, 0.22)
	side.add_theme_stylebox_override("panel", sb)

	var margin: MarginContainer = MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 10)
	margin.add_theme_constant_override("margin_right", 10)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_bottom", 8)
	side.add_child(margin)
	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 5)
	margin.add_child(col)

	col.add_child(UI.label("导航 · 只读", UI.FONT_SMALL, UI.C_GOLD_DIM))
	col.add_child(UI.label("8 个页面壳 · 点击切换", UI.FONT_SMALL, UI.C_GREY))
	col.add_child(UI.make_rule(Color(0.70, 0.72, 0.76, 0.14)))

	var nav_col: VBoxContainer = VBoxContainer.new()
	nav_col.name = "NavButtons"
	nav_col.add_theme_constant_override("separation", 3)
	col.add_child(nav_col)
	for i in range(PAGE_IDS.size()):
		var pid: String = PAGE_IDS[i]
		var btn: Button = NavButton.new() as Button
		btn.name = "Nav_" + pid
		btn.call("set_page", pid, str(PAGE_TITLES[pid]), i + 1)
		btn.disabled = true
		btn.pressed.connect(_on_nav_pressed.bind(pid))
		nav_col.add_child(btn)
		_nav_buttons[pid] = btn

	col.add_child(UI.make_rule(Color(0.70, 0.72, 0.76, 0.14)))
	col.add_child(UI.wrap_label("只读夹具：不写规则、不读存档、不连接模型或网络。", UI.FONT_SMALL, UI.C_GREY))
	col.add_child(UI.wrap_label("无建造 / 征兵 / 调税 / 任免 / 出兵入口。", UI.FONT_SMALL, UI.C_GOLD_DIM))
	return side


func _build_page_area() -> Control:
	_page_area = Control.new()
	_page_area.name = "PageArea"
	_page_area.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_page_area.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_page_area.mouse_filter = Control.MOUSE_FILTER_PASS

	_page_host = Control.new()
	_page_host.name = "PageHost"
	_page_host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_page_area.add_child(_page_host)
	_page_host.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_error_overlay = Control.new()
	_error_overlay.name = "FixtureErrorOverlay"
	_error_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_error_overlay.visible = false
	_page_area.add_child(_error_overlay)
	_error_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var dim: ColorRect = ColorRect.new()
	dim.color = Color(0.035, 0.060, 0.085, 0.93)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_error_overlay.add_child(dim)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var center: CenterContainer = CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_PASS
	_error_overlay.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var card: PanelContainer = PanelContainer.new()
	card.name = "FixtureErrorCard"
	card.custom_minimum_size = Vector2(700, 0)
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	card.add_theme_stylebox_override("panel", UI.card_style(Color("#111e2b"), UI.C_GOLD_BORDER, 12, 26.0, 22.0))
	center.add_child(card)
	var body: VBoxContainer = VBoxContainer.new()
	body.add_theme_constant_override("separation", 12)
	card.add_child(body)
	var title: Label = UI.section_title("占位夹具读取失败")
	title.add_theme_font_size_override("font_size", 24)
	title.name = "FixtureErrorTitle"
	body.add_child(title)
	_error_text = UI.wrap_label("W2 只读外壳未能读取或校验占位夹具。", UI.FONT_BODY, UI.C_TEXT)
	_error_text.name = "FixtureErrorText"
	body.add_child(_error_text)
	body.add_child(UI.wrap_label("当前没有进入地图或任何只读页面，也没有使用旧数据；不会写回夹具、规则或存档。", UI.FONT_SMALL, UI.C_DIM))
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	body.add_child(row)
	_retry_button = Button.new()
	_retry_button.name = "FixtureRetryButton"
	_retry_button.set_meta("n1_readonly_action", "retry_fixture_load")
	_retry_button.text = "重试读取夹具"
	_retry_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_retry_button.pressed.connect(_on_retry_pressed)
	row.add_child(_retry_button)
	row.add_child(UI.spacer(true))
	row.add_child(UI.label("只读 · W2-04", UI.FONT_SMALL, UI.C_GOLD_DIM))
	return _page_area


func _build_statusbar() -> Control:
	var bar: PanelContainer = PanelContainer.new()
	bar.name = "StatusBar"
	bar.custom_minimum_size = Vector2(0, 30)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb: StyleBoxFlat = UI.style_box(Color("#0a141f"), Color(0.80, 0.67, 0.43, 0.22), 0, 0)
	sb.border_width_top = 1
	sb.border_color = Color(0.80, 0.67, 0.43, 0.22)
	bar.add_theme_stylebox_override("panel", sb)
	var margin: MarginContainer = MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_right", 14)
	margin.add_theme_constant_override("margin_top", 5)
	margin.add_theme_constant_override("margin_bottom", 5)
	bar.add_child(margin)
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	margin.add_child(row)
	_status_fixture = UI.label("夹具：待加载", UI.FONT_SMALL, UI.C_DIM)
	_status_fixture.name = "StatusFixture"
	row.add_child(_status_fixture)
	row.add_child(UI.spacer(true))
	_status_source = UI.label("数据来源：占位夹具 · 只读", UI.FONT_SMALL, UI.C_DIM)
	_status_source.name = "StatusSource"
	row.add_child(_status_source)
	var sep: ColorRect = ColorRect.new()
	sep.color = Color(0.70, 0.72, 0.76, 0.22)
	sep.custom_minimum_size = Vector2(1, 18)
	sep.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(sep)
	_status_readonly = UI.label("只读模式：无建造/征兵/调税/任免/出兵入口", UI.FONT_SMALL, UI.C_GOLD_DIM)
	_status_readonly.name = "StatusReadonly"
	row.add_child(_status_readonly)
	return bar


func _update_status_bar() -> void:
	if _fixture_ok:
		_status_fixture.text = "占位夹具：%s · fixture=true" % _fixture_source
		_status_source.text = "数据来源：占位夹具（只读）· 无网络/模型/存档"
		_status_readonly.text = "只读模式：无建造/征兵/调税/任免/出兵入口"
	else:
		_status_fixture.text = "夹具：读取失败（只读）"
		_status_source.text = "数据来源：无"
		_status_readonly.text = "未进入任何页面，未写回夹具"


func _nav_buttons_update_enabled(enabled: bool) -> void:
	for pid in _nav_buttons.keys():
		var btn: Button = _nav_buttons[pid] as Button
		if btn != null:
			btn.disabled = not enabled


func _update_nav_titles() -> void:
	var by_id: Dictionary = {}
	for item in (_fixture_data.get("pages", {}) as Dictionary).get("items", []) as Array:
		if item is Dictionary:
			by_id[str((item as Dictionary).get("id", ""))] = item
	for i in range(PAGE_IDS.size()):
		var pid: String = PAGE_IDS[i]
		var title: String = str(PAGE_TITLES[pid])
		if by_id.has(pid):
			var d: Dictionary = by_id[pid] as Dictionary
			title = _safe_text(d.get("title", ""), title)
		var btn: Button = _nav_buttons[pid] as Button
		if btn != null:
			btn.call("set_page", pid, title, i + 1)


func _sync_nav() -> void:
	for pid in _nav_buttons.keys():
		var btn: Button = _nav_buttons[pid] as Button
		if btn != null:
			btn.call("set_active", _fixture_ok and pid == _current_page_id)


func _on_nav_pressed(page_id: String) -> void:
	if _fixture_ok:
		navigate_to(page_id)


func _on_retry_pressed() -> void:
	reload_fixture()


# ---------------------------------------------------------------- 组装 / 文本工具


func _build_shell() -> void:
	var backdrop: Backdrop = Backdrop.new()
	backdrop.name = "ShellBackdrop"
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var root: VBoxContainer = VBoxContainer.new()
	root.name = "ShellRoot"
	root.add_theme_constant_override("separation", 0)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	root.add_child(_build_topbar())

	var body: HBoxContainer = HBoxContainer.new()
	body.name = "ShellBody"
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 0)
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(body)
	body.add_child(_build_sidebar())
	body.add_child(_build_page_area())

	root.add_child(_build_statusbar())


func _safe_text(value: Variant, fallback: String = "") -> String:
	if value == null or typeof(value) == TYPE_NIL:
		return fallback
	var t: String = str(value)
	return t if not t.strip_edges().is_empty() else fallback
