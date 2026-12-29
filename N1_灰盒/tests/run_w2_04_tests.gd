extends SceneTree
## W2-04 自动测试：入口/8 页/导航/键盘/只读红线和状态保留/错误恢复/空态/诊断/文档合同。
## 只读夹具；不写存档、不发网络、不推进规则。无头运行：
##   Godot…console.exe --headless --path N1_灰盒 --script res://tests/run_w2_04_tests.gd

const W2ViewProvider = preload("res://godot/scripts/readmodel/w2_view_provider.gd")
const BootDiagnostics = preload("res://godot/scripts/readmodel/boot_diagnostics.gd")
const PAGE_IDS: Array[String] = ["overview", "map", "granary", "finance", "officials", "council", "history", "settings"]
const EXPECTED_HASH := {
	# 以仓库 .gitattributes(*.json eol=lf) 的 LF 提交字节为准；旧值误用 CRLF 字节哈希。
	"w2_demo_view.json": "c1c9b8f2b38911c9d6216c0490925dac9db35e7a01b6ca2fb614f60b28b2d0f7",
	"w2_stress_view.json": "21243596cf4d24a01ca626c4a14bd4d936b57d46647b8e8b0d33a81322ded4f7",
}
const FORBIDDEN_BUTTON_WORDS: Array[String] = [
	"建造", "征兵", "调税", "任免", "出兵", "征税", "颁布", "保存", "删除", "执行",
	"下一回合", "推进", "读档", "存档", "宣战", "结盟", "开仓", "拨款", "定价", "对话", "祈雨",
]

var _passed: int = 0
var _failed: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _frames(count: int = 2) -> void:
	for i in range(count):
		await process_frame


func _wait(seconds: float) -> void:
	await create_timer(seconds).timeout


func _check(name: String, ok: bool, detail: String = "") -> void:
	if ok:
		_passed += 1
		print("  PASS  %s" % name)
	else:
		_failed += 1
		print("  FAIL  %s%s" % [name, (" — " + detail) if detail != "" else ""])


func _new_shell(loader: Callable = Callable()) -> Control:
	var shell: Control = (load("res://godot/main.tscn") as PackedScene).instantiate() as Control
	if loader.is_valid():
		shell.call("set_fixture_loader", loader)
	root.add_child(shell)
	await _frames(3)
	return shell


func _free_shell(shell: Control) -> void:
	if shell != null and is_instance_valid(shell):
		shell.queue_free()
	await _frames(3)


func _labels_text(node: Node) -> String:
	var out: String = ""
	if node is Label or node is Button:
		out += str(node.get("text")) + "\n"
	for child in node.get_children():
		out += _labels_text(child)
	return out


func _collect_descendants(node: Node, out: Array) -> void:
	out.append(node)
	for child in node.get_children():
		_collect_descendants(child, out)


func _descendants(node: Node) -> Array:
	var out: Array = []
	_collect_descendants(node, out)
	return out


func _page_title(page: Control) -> String:
	var title: Label = page.find_child("PageTitle", true, false) as Label
	if title == null:
		title = page.find_child("MapPageTitle", true, false) as Label
	return title.text if title != null else ""


func _visible_page_ids(shell: Control) -> Array:
	var out: Array = []
	var pages: Dictionary = shell.call("get_pages") as Dictionary
	for pid in pages.keys():
		if (pages[pid] as Control).visible:
			out.append(pid)
	return out


func _active_nav_ids(shell: Control) -> Array:
	var out: Array = []
	for pid in PAGE_IDS:
		var btn: Button = shell.call("get_nav_button", pid) as Button
		if btn != null and bool(btn.call("is_active")):
			out.append(pid)
	return out


func _enabled_nav_count(shell: Control) -> int:
	var n: int = 0
	for pid in PAGE_IDS:
		var btn: Button = shell.call("get_nav_button", pid) as Button
		if btn != null and not btn.disabled:
			n += 1
	return n


func _all_pages_ok(shell: Control) -> bool:
	return bool(shell.call("is_fixture_ok")) and (shell.call("get_pages") as Dictionary).size() == 8


func _key_event(keycode: int, pressed: bool) -> InputEventKey:
	var ev: InputEventKey = InputEventKey.new()
	ev.keycode = keycode
	ev.physical_keycode = keycode
	ev.pressed = pressed
	return ev


func _tap_key(keycode: int) -> void:
	root.push_input(_key_event(keycode, true))
	await _frames(1)
	root.push_input(_key_event(keycode, false))
	await _frames(2)


func _mouse_button(pos: Vector2, button: int, pressed: bool) -> InputEventMouseButton:
	var ev: InputEventMouseButton = InputEventMouseButton.new()
	ev.position = pos
	ev.button_index = button
	ev.pressed = pressed
	if button == MOUSE_BUTTON_LEFT:
		ev.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	return ev


func _motion(pos: Vector2) -> InputEventMouseMotion:
	var ev: InputEventMouseMotion = InputEventMouseMotion.new()
	ev.position = pos
	return ev


func _get_preview(shell: Control) -> Control:
	var map_page: Control = shell.call("get_map_page") as Control
	if map_page == null:
		return null
	return map_page.call("get_map_preview") as Control


func _get_map_view(shell: Control) -> Control:
	var preview: Control = _get_preview(shell)
	if preview == null:
		return null
	return preview.call("get_map_view") as Control


func _find_hover_screen(map_view: Control) -> Vector2:
	var avoids: Array = []
	var legend: Control = map_view.get_parent().find_child("LegendOverlay", true, false) as Control
	if legend != null:
		avoids.append(Rect2(legend.global_position - map_view.global_position, legend.size).grow(4.0))
	var card: Control = map_view.get_parent().find_child("DetailCard", true, false) as Control
	if card != null and card.visible:
		avoids.append(Rect2(card.global_position - map_view.global_position, card.size).grow(4.0))
	var y: int = 22
	while y < int(map_view.size.y) - 18:
		var x: int = 22
		while x < int(map_view.size.x) - 18:
			var sp: Vector2 = Vector2(float(x), float(y))
			var blocked: bool = false
			for a in avoids:
				if (a as Rect2).has_point(sp):
					blocked = true
					break
			if not blocked:
				var pick: Dictionary = map_view.call("_pick_at", sp) as Dictionary
				if bool(pick.get("hit", false)):
					return sp
			x += 12
		y += 12
	return Vector2.ZERO


func _only_primitive_data(value: Variant, depth: int = 0) -> bool:
	if depth > 8:
		return false
	if value == null or value is String or value is StringName or value is int or value is float or value is bool:
		return true
	if value is Array:
		for v in value:
			if not _only_primitive_data(v, depth + 1):
				return false
		return true
	if value is Dictionary:
		for k in value.keys():
			if not (k is String or k is StringName or k is int):
				return false
			if not _only_primitive_data(value[k], depth + 1):
				return false
		return true
	return false


func _run() -> void:
	root.size = Vector2i(1280, 720)
	await _test_default_shell_and_layout()
	await _test_page_contracts()
	await _test_navigation_and_keyboard()
	await _test_map_reuse_and_persistence()
	await _test_error_empty_and_recovery()
	await _test_diagnostics_and_static_redlines()
	print("")
	print("== W2-04 合计：%d 通过，%d 失败 ==" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)


# ------------------------------------------------------------------ 入口与布局

func _test_default_shell_and_layout() -> void:
	print("\n[1] 入口、8 页、默认 map、布局与主题")
	var project_text: String = FileAccess.get_file_as_string("res://project.godot")
	_check("project.godot 的 main_scene 指向 main.tscn", project_text.contains('run/main_scene="res://godot/main.tscn"'))
	var main_scene: PackedScene = load("res://godot/main.tscn") as PackedScene
	var shell: Control = await _new_shell()
	_check("主入口加载 GameShell 脚本", shell != null and shell.get_script().resource_path.ends_with("godot/scripts/ui/shell/game_shell.gd"))
	_check("默认加载 normal 夹具成功、默认页为 map", _all_pages_ok(shell) and str(shell.call("get_current_page_id")) == "map")
	_check("8 个页面 ID 与顺序固定", shell.call("get_page_ids") == PAGE_IDS, str(shell.call("get_page_ids")))
	_check("8 个导航按钮可用且仅 map 高亮", _enabled_nav_count(shell) == 8 and _active_nav_ids(shell) == ["map"], str(_active_nav_ids(shell)))
	_check("只显示一个页面且为 map", _visible_page_ids(shell) == ["map"], str(_visible_page_ids(shell)))
	var fixture: Dictionary = W2ViewProvider.load_normal()["data"] as Dictionary
	# 页面标题来自夹具 pages.items。
	var by_id: Dictionary = {}
	for raw in (fixture["pages"] as Dictionary)["items"] as Array:
		if raw is Dictionary:
			by_id[str((raw as Dictionary).get("id", ""))] = raw
	var all_titles: bool = true
	var detail: String = ""
	for pid in PAGE_IDS:
		var page: Control = shell.call("get_page", pid) as Control
		var title: String = _page_title(page)
		var expected: String = str((by_id[pid] as Dictionary).get("title", ""))
		if title != expected or title.is_empty():
			all_titles = false
			detail += "%s:%s!=%s; " % [pid, title, expected]
	_check("8 页标题逐一对应夹具 pages.items.title", all_titles, detail)
	var strip: Dictionary = fixture["status_strip"] as Dictionary
	var top_texts: Dictionary = shell.call("get_topbar_texts") as Dictionary
	var top_ok: bool = str(top_texts.get("nation", "")) == str(strip.get("nation", "")) and str(top_texts.get("date", "")) == str(strip.get("year_label", ""))
	var metrics: Array = top_texts.get("metrics", []) as Array
	var fixture_metrics: Array = strip.get("metrics", []) as Array
	top_ok = top_ok and metrics.size() == fixture_metrics.size()
	for i in range(mini(metrics.size(), fixture_metrics.size())):
		var m: Dictionary = metrics[i] as Dictionary
		var fm: Dictionary = fixture_metrics[i] as Dictionary
		if str(m.get("label", "")) != str(fm.get("label", "")) or str(m.get("value", "")) != str(fm.get("value", "")) or str(m.get("unit", "")) != str(fm.get("unit", "")) or str(m.get("trend", "")) != str(fm.get("trend", "")):
			top_ok = false
	_check("顶部国号/岁时/4 指标逐字段取自夹具 status_strip", top_ok and metrics.size() == 4, str(top_texts))
	var status_texts: Dictionary = shell.call("get_status_texts") as Dictionary
	var status_all: String = "%s | %s | %s" % [str(status_texts.get("fixture", "")), str(status_texts.get("source", "")), str(status_texts.get("readonly", ""))]
	_check("底部状态栏包含夹具路径、fixture=true、只读与无治理入口", status_all.contains("data/fixtures/w2_demo_view.json") and status_all.contains("fixture=true") and status_all.contains("只读") and status_all.contains("无建造"))
	var topbar: Control = shell.find_child("TopBar", true, false) as Control
	var sidebar: Control = shell.find_child("Sidebar", true, false) as Control
	var statusbar: Control = shell.find_child("StatusBar", true, false) as Control
	var page_area: Control = shell.find_child("PageArea", true, false) as Control
	_check("布局尺寸：TopBar≈66、Sidebar=208、StatusBar≈30", topbar != null and absf(topbar.size.y - 66.0) <= 2.0 and sidebar != null and absf(sidebar.size.x - 208.0) <= 1.0 and statusbar != null and absf(statusbar.size.y - 30.0) <= 2.0, "top=%s side=%s status=%s" % [str(topbar.size) if topbar != null else "null", str(sidebar.size) if sidebar != null else "null", str(statusbar.size) if statusbar != null else "null"])
	_check("外壳无重叠：侧栏在最左、页面区在右、状态栏在底", sidebar != null and page_area != null and statusbar != null and absf(sidebar.position.x) <= 0.5 and absf(page_area.position.x - sidebar.size.x) <= 1.0 and page_area.get_global_rect().end.x <= 1281.0 and statusbar.get_global_rect().end.y <= 721.0, "page=%s status=%s" % [str(page_area.get_global_rect()) if page_area != null else "null", str(statusbar.get_global_rect()) if statusbar != null else "null"])
	var nav_all_inside: bool = true
	for pid in PAGE_IDS:
		var btn: Button = shell.call("get_nav_button", pid) as Button
		if btn == null or not btn.is_visible_in_tree() or btn.get_global_rect().position.y < topbar.get_global_rect().end.y - 1.0 or btn.get_global_rect().end.y > statusbar.get_global_rect().position.y + 1.0:
			nav_all_inside = false
	_check("8 个导航按钮都在首屏内、不与顶栏/底栏重叠", nav_all_inside)
	var theme: Theme = shell.theme
	var font: SystemFont = theme.default_font as SystemFont if theme != null else null
	_check("主题字体优先 Microsoft YaHei 且含 CJK 回退", font != null and font.font_names.has("Microsoft YaHei") and font.font_names.size() >= 3, str(font.font_names) if font != null else "null")
	# 外壳自有区域的字号 >=14。
	var shell_owned_min_ok: bool = true
	var min_size_found: int = 999
	var min_text: String = ""
	for area in [topbar, sidebar, statusbar]:
		if area == null:
			continue
		for n in _descendants(area):
			if n is Label:
				var fs: int = (n as Label).get_theme_font_size("font_size")
				if fs < min_size_found:
					min_size_found = fs
					min_text = (n as Label).text
				if fs < 14:
					shell_owned_min_ok = false
	_check("顶栏/侧栏/状态栏所有标签字号 ≥14", shell_owned_min_ok, "min=%d %s" % [min_size_found, min_text])
	_check("TopBar 只读徽标存在", shell.find_child("TopReadOnlyPill", true, false) != null)
	await _free_shell(shell)


# ------------------------------------------------------------------ 8 页文本、只读控件

func _test_page_contracts() -> void:
	print("\n[2] 8 页内容合同、字体、只读控件边界")
	var shell: Control = await _new_shell()
	var fixture: Dictionary = W2ViewProvider.load_normal()["data"] as Dictionary
	var keywords: Dictionary = {
		"overview": ["国势总览", "仓廪", "田亩", "工坊", "戍卒", "只读"],
		"granary": ["粮仓", "田亩", "W3", "占位"],
		"finance": ["财政", "W4", "占位"],
		"officials": ["官员", "考绩", "派系", "W5", "占位"],
		"council": ["国策与议政", "纪要", "W6", "W7", "占位"],
		"history": ["国史", "秘录", "W6", "W7", "占位"],
		"settings": ["模型设置", "模型端点", "模型名", "在线议政", "API Key", "不读取", "不保存", "不显示", "关于 / 启动诊断", "W1 契约 14/14", "全量 15/15", "时钟", "状态写入闸"],
	}
	for pid in PAGE_IDS:
		if pid == "map":
			continue
		var ok: bool = bool(shell.call("navigate_to", pid))
		await _frames(2)
		var page: Control = shell.call("get_page", pid) as Control
		var text: String = _labels_text(page)
		var has_all: bool = ok and _visible_page_ids(shell) == [pid] and page.visible
		for kw in keywords[pid]:
			if not text.contains(kw):
				has_all = false
				print("    missing kw %s in %s" % [kw, pid])
		_check("页面 %s 非空且含合同关键词/占位声明/W 接入标记" % pid, has_all)
		var controls: Array = _descendants(page)
		var editable_buttons: Array = []
		var illegal_editors: Array = []
		for n in controls:
			if n is BaseButton:
				editable_buttons.append(n)
			if n is LineEdit or n is TextEdit or n is SpinBox or n is OptionButton or n is HSlider or n is VSlider or n is CheckButton or n is CheckBox:
				illegal_editors.append(n)
		_check("页面 %s 无按钮/可编辑控件（设置只读、无治理入口）" % pid, editable_buttons.is_empty() and illegal_editors.is_empty(), "buttons=%d editors=%d" % [editable_buttons.size(), illegal_editors.size()])
		# 本页标签字号 >=14；并确认不会出现空标题/裸键名占位符。
		var min_fs: int = 999
		var min_t: String = ""
		var bad_marker: bool = false
		for n in controls:
			if n is Label:
				var fs: int = (n as Label).get_theme_font_size("font_size")
				if fs < min_fs:
					min_fs = fs
					min_t = (n as Label).text
				if (n as Label).text.contains("TODO") or (n as Label).text.contains("{") and (n as Label).text.contains("}"):
					bad_marker = true
		_check("页面 %s 字号 ≥14 且无 TODO/未替换模板" % pid, min_fs >= 14 and not bad_marker, "min=%d %s" % [min_fs, min_t])
		var title: Label = page.find_child("PageTitle", true, false) as Label
		_check("页面 %s 标题在视口内可见" % pid, title != null and title.is_visible_in_tree() and title.text.strip_edges() != "" and title.get_global_rect().end.x <= 1281.0 and title.get_global_rect().end.y <= 721.0)
	# 总览显示真实夹具计数，不写死伪造数字。
	shell.call("navigate_to", "overview")
	await _frames(2)
	var overview_text: String = _labels_text(shell.call("get_page", "overview") as Control)
	var counts: Dictionary = _counts_from_fixture(fixture)
	_check("总览显示由夹具计算的 116 实体 / 12 类 / 11 层", overview_text.contains(str(counts["entities"])) and overview_text.contains(str(counts["kinds"])) and overview_text.contains(str(counts["layers"])), str(counts))
	# 设置页的只读诊断与 BootDiagnostics.collect() 的纯数据一致；不存在可聚焦输入控件。
	shell.call("navigate_to", "settings")
	await _frames(2)
	var settings_page: Control = shell.call("get_page", "settings") as Control
	var settings_text: String = _labels_text(settings_page)
	var diag: Dictionary = shell.call("get_diagnostics") as Dictionary
	var diag_rows: Array = diag.get("rows", []) as Array
	var diag_match: bool = bool(diag.get("ok", false)) and diag_rows.size() >= 6
	for raw in diag_rows:
		if raw is Dictionary:
			var row: Dictionary = raw as Dictionary
			if not settings_text.contains(str(row.get("label", ""))) or not settings_text.contains(str(row.get("value", ""))):
				diag_match = false
				print("    diag row not rendered: %s" % str(row.get("label", "")))
	_check("设置页逐行渲染纯数据诊断（≥6 行）", diag_match)
	_check("设置页只读无输入且不出现获取 API Key 的控件", not settings_text.contains("保存设置") and not settings_text.contains("获取模型列表") and _descendants(settings_page).filter(func(n): return n is LineEdit or n is TextEdit or n is OptionButton or n is SpinBox).is_empty())
	var scroll: ScrollContainer = settings_page.find_child("PageScroll", true, false) as ScrollContainer
	_check("长页使用内容区 ScrollContainer（不滚动顶栏/侧栏/页脚）", scroll != null and scroll.vertical_scroll_mode == ScrollContainer.SCROLL_MODE_AUTO and scroll.horizontal_scroll_mode == ScrollContainer.SCROLL_MODE_DISABLED)
	# 地图页只允许 W2-03 已有 CheckBox（图例）与隐藏的清除按钮；无输入框/下拉/数值控件。
	shell.call("navigate_to", "map")
	await _frames(2)
	var map_page: Control = shell.call("get_page", "map") as Control
	var bad_controls: Array = []
	var buttons_count: int = 0
	var checkbox_count: int = 0
	for n in _descendants(map_page):
		if n is LineEdit or n is TextEdit or n is OptionButton or n is SpinBox or n is HSlider or n is VSlider or n is CheckButton:
			bad_controls.append(n)
		if n is CheckBox:
			checkbox_count += 1
		elif n is Button:
			buttons_count += 1
			if (n as Button).text != "清除选择":
				bad_controls.append(n)
	_check("地图页只保留 W2-03 的 11 个图例 CheckBox（清除按钮仅在选中后出现）", checkbox_count == 11 and buttons_count <= 1 and bad_controls.is_empty(), "checkboxes=%d buttons=%d bad=%d" % [checkbox_count, buttons_count, bad_controls.size()])
	await _free_shell(shell)


func _counts_from_fixture(fixture: Dictionary) -> Dictionary:
	var kinds: Dictionary = {}
	for raw in fixture.get("entities", []) as Array:
		if raw is Dictionary:
			var k: String = str((raw as Dictionary).get("kind", ""))
			if not k.is_empty():
				kinds[k] = true
	return {
		"entities": (fixture.get("entities", []) as Array).size(),
		"kinds": kinds.size(),
		"layers": ((fixture.get("legend", {}) as Dictionary).get("layers", []) as Array).size(),
	}


# ------------------------------------------------------------------ 导航/键盘

func _test_navigation_and_keyboard() -> void:
	print("\n[3] 点击导航、当前页高亮、Tab/Enter/Space、Esc 作用域")
	var shell: Control = await _new_shell()
	var changed: Array = []
	shell.connect("page_changed", func(pid: String) -> void: changed.append(pid))
	# 导航点击（Button.pressed 信号走真实绑定）；空过当前页不重复发信号。
	for pid in PAGE_IDS:
		var btn: Button = shell.call("get_nav_button", pid) as Button
		if pid == "map":
			# 从 overview 回到 map，确保发生页面切换。
			shell.call("navigate_to", "overview")
			await _frames(1)
		btn.emit_signal("pressed")
		await _frames(2)
		var is_current: bool = str(shell.call("get_current_page_id")) == pid
		var active_ok: bool = _active_nav_ids(shell) == [pid]
		var pages_ok: bool = _visible_page_ids(shell) == [pid]
		_check("点击导航 %s → 当前页/高亮/唯一可见页一致" % pid, is_current and active_ok and pages_ok, "cur=%s active=%s visible=%s" % [str(shell.call("get_current_page_id")), str(_active_nav_ids(shell)), str(_visible_page_ids(shell))])
	# 再点一次当前页按钮：不应重复发出 page_changed。
	(shell.call("get_nav_button", "settings") as Button).emit_signal("pressed")
	await _frames(2)
	_check("page_changed 只随实际切换发出且无重复", changed == PAGE_IDS, str(changed))
	# 按钮焦点模式：8 个导航都可键盘聚焦，且唯一可 Tab 的壳内按钮是导航。
	var all_nav_focusable: bool = true
	for pid in PAGE_IDS:
		var btn: Button = shell.call("get_nav_button", pid) as Button
		if btn == null or btn.focus_mode != Control.FOCUS_ALL or btn.disabled:
			all_nav_focusable = false
	_check("8 个导航按钮 focus_mode=ALL 且可用", all_nav_focusable)
	# Tab：从 overview 出发，焦点应移动到另一个导航按钮。
	var nav_overview: Button = shell.call("get_nav_button", "overview") as Button
	shell.call("navigate_to", "council")
	await _frames(1)
	nav_overview.grab_focus()
	await _frames(2)
	var focus0: Control = root.gui_get_focus_owner()
	_check("导航按钮可获取焦点", focus0 == nav_overview)
	await _tap_key(KEY_TAB)
	var focus1: Control = root.gui_get_focus_owner()
	var focus_page: String = str(focus1.get("page_id")) if focus1 != null else ""
	_check("Tab 将焦点移到另一个导航按钮（不落到地图/输入控件）", focus1 is Button and focus1 != nav_overview and PAGE_IDS.has(focus_page) and not (focus1 is LineEdit), "focus=%s page=%s" % [str(focus1), focus_page])
	# Enter 激活当前焦点按钮（overview），并验证当前页/高亮。
	if focus1 is Button and PAGE_IDS.has(focus_page) and focus_page != "overview":
		nav_overview.grab_focus()
		await _frames(2)
		await _tap_key(KEY_ENTER)
		_check("Enter 激活焦点导航按钮（overview）", str(shell.call("get_current_page_id")) == "overview", str(shell.call("get_current_page_id")))
	else:
		_check("Enter 激活焦点导航按钮（overview）", false, "焦点未落在可用于测试的导航按钮")
	# Space 激活另一个导航按钮（council）：先聚焦，再 Space。
	var nav_council: Button = shell.call("get_nav_button", "council") as Button
	nav_council.grab_focus()
	await _frames(2)
	await _tap_key(KEY_SPACE)
	_check("Space 激活焦点导航按钮（council）", str(shell.call("get_current_page_id")) == "council", str(shell.call("get_current_page_id")))
	# Esc 在非地图页不清地图选中；地图页再按 W2-03 的逻辑清除。
	shell.call("navigate_to", "map")
	await _frames(2)
	var map_view: Control = _get_map_view(shell)
	map_view.set_selected_entity("town_jin")
	await _frames(2)
	shell.call("navigate_to", "finance")
	await _frames(2)
	await _tap_key(KEY_ESCAPE)
	_check("非地图页 Esc 不清地图选中", str(map_view.get_selected_id()) == "town_jin" and str(shell.call("get_current_page_id")) == "finance")
	shell.call("navigate_to", "map")
	await _frames(2)
	map_view.grab_focus()
	await _frames(2)
	map_view.clear_hover()
	await _frames(1)
	await _tap_key(KEY_ESCAPE)
	await _frames(2)
	_check("地图页 Esc 仍按 W2-03 清除选中/详情卡", str(map_view.get_selected_id()) == "" and not _detail_card_visible(_get_preview(shell)))
	await _free_shell(shell)


func _detail_card_visible(preview: Control) -> bool:
	if preview == null:
		return false
	var card: Control = preview.find_child("DetailCard", true, false) as Control
	return card != null and card.visible


func _tooltip_visible(preview: Control) -> bool:
	if preview == null:
		return false
	var tip = preview.find_child("EntityTooltip", true, false)
	return tip != null and tip.visible


# ------------------------------------------------------------------ 地图复用与状态保留

func _test_map_reuse_and_persistence() -> void:
	print("\n[4] 地图页复用 W2-03、切页保留相机/图层/选中/详情卡")
	var shell: Control = await _new_shell()
	var map_page: Control = shell.call("get_map_page") as Control
	var preview: Control = map_page.call("get_map_preview") as Control
	var map_view: Control = preview.call("get_map_view") as Control
	var map_views: int = 0
	for n in _descendants(shell):
		if n.get_script() != null and str(n.get_script().resource_path).ends_with("godot/scripts/ui/map/map_view.gd"):
			map_views += 1
	_check("只挂载一个 W2-03 MapPreview/ MapView，嵌入模式为 true", preview != null and bool(preview.get("embed_mode")) and map_views == 1, "map_views=%d" % map_views)
	_check("嵌入地图隐藏 W2-03 独立品牌页头/页脚（页面高度节省）", preview.find_child("MapPageHeader", true, false) == null and preview.find_child("Backdrop", true, false) == null)
	# 设置一个可验证的地图状态：zoom 2 + 平移 + 关 labels + 选中 town_jin + hover。
	map_view.camera.zoom_at_screen_pos(Vector2(map_view.size.x * 0.40, map_view.size.y * 0.55), 1)
	map_view.camera.pan_by_world_delta(Vector2(26.0, -14.0))
	map_view.set_layer_visible("labels", false)
	await _frames(3)
	map_view.set_selected_entity("town_jin")
	await _frames(3)
	var hover_screen: Vector2 = _find_hover_screen(map_view)
	var has_hover: bool = hover_screen != Vector2.ZERO
	if has_hover:
		map_view._gui_input(_motion(hover_screen))
	await _frames(2)
	var before: Dictionary = preview.call("get_read_state") as Dictionary
	_check("切页前：zoom=2、labels 隐藏、town_jin 选中、详情卡可见、存在 hover", int(before.get("zoom_level", 0)) == 2 and not bool((before.get("active_layers", {}) as Dictionary).get("labels", true)) and str(before.get("selected_id", "")) == "town_jin" and _detail_card_visible(preview) and has_hover and str(map_view.get_hovered_id()) != "", str(before))
	# 点导航离开：悬停/tooltip 清除；相机/图层/选中/卡片保留。
	var officials_btn: Button = shell.call("get_nav_button", "officials") as Button
	officials_btn.emit_signal("pressed")
	await _frames(3)
	_check("切到非地图页：离开时清 hover/tooltip、旧地图隐藏", str(shell.call("get_current_page_id")) == "officials" and not map_page.visible and str(map_view.get_hovered_id()) == "" and not _tooltip_visible(preview))
	# 连续切页再回来。
	shell.call("navigate_to", "history")
	await _frames(2)
	shell.call("navigate_to", "map")
	await _frames(3)
	var after: Dictionary = preview.call("get_read_state") as Dictionary
	var camera_same: bool = (after.get("center_world_px", Vector2.ZERO) as Vector2).distance_to(before.get("center_world_px", Vector2.ZERO)) < 0.01
	var layers_same: bool = (after.get("active_layers", {}) as Dictionary) == (before.get("active_layers", {}) as Dictionary) and not bool((after.get("active_layers", {}) as Dictionary).get("labels", true))
	_check("返回地图：zoom/中心/active_layers 完整保留", map_page.visible and int(after.get("zoom_level", 0)) == 2 and camera_same and layers_same, str(after))
	_check("返回地图：选中 ID、详情卡保留、hover 与 tooltip 不残留", str(after.get("selected_id", "")) == "town_jin" and _detail_card_visible(preview) and str(map_view.get_hovered_id()) == "" and not _tooltip_visible(preview))
	# 拖动中切页：取消拖动，不卡住；切回后释放事件不改变选中。
	var press_pos: Vector2 = Vector2(map_view.size.x * 0.35, map_view.size.y * 0.60)
	map_view._gui_input(_mouse_button(press_pos, MOUSE_BUTTON_LEFT, true))
	map_view._gui_input(_motion(press_pos + Vector2(40.0, 16.0)))
	await _frames(2)
	_check("地图页拖动中状态成立（用于测试切页清理）", bool(map_view.call("is_dragging")))
	shell.call("navigate_to", "council")
	await _frames(3)
	shell.call("navigate_to", "map")
	await _frames(3)
	map_view._gui_input(_mouse_button(press_pos + Vector2(42.0, 18.0), MOUSE_BUTTON_LEFT, false))
	await _frames(2)
	_check("拖动中切页会取消拖动；切回释放不误选/不改选中/无残留提示", not bool(map_view.call("is_dragging")) and str(map_view.get_selected_id()) == "town_jin" and not _tooltip_visible(preview))
	# 重载夹具：默认回 map、旧选择/相机重置；stress 236 实体。
	shell.call("set_fixture_loader", func() -> Dictionary: return W2ViewProvider.load_stress())
	await _frames(4)
	_check("重载 stress 夹具后：回默认 map、8 页仍在、旧状态清空", _all_pages_ok(shell) and str(shell.call("get_current_page_id")) == "map")
	var map_view2: Control = _get_map_view(shell)
	_check("重载后相机/选中/图层重置（无旧选中残留）", map_view2 != null and str(map_view2.get_selected_id()) == "" and int(map_view2.camera.zoom_level) == 1, "zoom=%d sel=%s" % [int(map_view2.camera.zoom_level) if map_view2 != null else -1, str(map_view2.get_selected_id()) if map_view2 != null else ""])
	_check("重载后地图页拿到的是 stress 数据（236 实体）", map_view2 != null and (map_view2.call("get_view_data") as Dictionary).get("entities", []).size() == 236)
	await _free_shell(shell)


# ------------------------------------------------------------------ 错误/空态/恢复

func _test_error_empty_and_recovery() -> void:
	print("\n[5] 错误态、坏结果、重试恢复、空态")
	var loader_state: Dictionary = {"result": {"ok": false, "error": "模拟读取失败：测试注入（不写文件）"}}
	var scripted_loader: Callable = func(): return loader_state["result"]
	var shell: Control = await _new_shell(scripted_loader)
	_check("错误态：fixture_ok=false、0 页、current 为空、8 个导航全部禁用", not bool(shell.call("is_fixture_ok")) and (shell.call("get_pages") as Dictionary).size() == 0 and str(shell.call("get_current_page_id")) == "" and _enabled_nav_count(shell) == 0)
	_check("错误态：覆盖层可见、页面宿主无旧页、错误文案=注入原因", _error_overlay_visible(shell) and _page_host_empty(shell) and str(shell.call("get_fixture_error")) == "模拟读取失败：测试注入（不写文件）" and _labels_text(shell).contains("占位夹具读取失败"))
	var err_top: Dictionary = shell.call("get_topbar_texts") as Dictionary
	_check("错误态不残留旧国势读数：国号/岁时为占位破折号、指标为空", str(err_top.get("nation", "")).contains("—") and str(err_top.get("date", "")).contains("—") and (err_top.get("metrics", []) as Array).is_empty(), str(err_top))
	var err_status: Dictionary = shell.call("get_status_texts") as Dictionary
	_check("错误态底栏显示读取失败/数据来源无/未进入任何页面", str(err_status.get("fixture", "")).contains("读取失败") and str(err_status.get("source", "")).contains("无") and str(err_status.get("readonly", "")).contains("未进入任何页面"), str(err_status))
	_check("错误态 navigate_to 全部拒绝；重试按钮文案存在且唯一", not bool(shell.call("navigate_to", "map")) and not bool(shell.call("navigate_to", "settings")))
	var retry_btn: Button = shell.find_child("FixtureRetryButton", true, false) as Button
	_check("错误态重试按钮存在且为“重试读取夹具”", retry_btn != null and retry_btn.text == "重试读取夹具" and not retry_btn.disabled)
	# 依次注入坏结果：fixture=false、缺 data、缺 entities、pages 缺页、loader 返回非字典。
	var normal: Dictionary = W2ViewProvider.load_normal()
	var bad_results: Array = []
	bad_results.append({"name": "fixture=false", "result": {"ok": true, "fixture": false, "data": normal["data"]}, "expect": "fixture 必须为 true"})
	bad_results.append({"name": "缺 data", "result": {"ok": true, "fixture": true, "data": "bad"}, "expect": "缺少 data"})
	var no_entities: Dictionary = normal.duplicate(true)
	(no_entities["data"] as Dictionary).erase("entities")
	bad_results.append({"name": "缺 entities", "result": no_entities, "expect": "缺少 entities 数组"})
	var missing_page: Dictionary = normal.duplicate(true)
	var items: Array = ((missing_page["data"] as Dictionary)["pages"] as Dictionary)["items"] as Array
	var kept: Array = []
	for raw in items:
		if raw is Dictionary and str((raw as Dictionary).get("id", "")) != "history":
			kept.append(raw)
	((missing_page["data"] as Dictionary)["pages"] as Dictionary)["items"] = kept
	bad_results.append({"name": "pages 缺页", "result": missing_page, "expect": "缺少页面：history"})
	bad_results.append({"name": "loader 返回非字典", "result": "not-a-dictionary", "expect": "没有返回字典"})
	for b in bad_results:
		loader_state["result"] = b["result"]
		shell.call("reload_fixture")
		await _frames(3)
		var msg: String = str(shell.call("get_fixture_error"))
		_check("坏结果 `%s` 被拒绝并进入错误态" % str(b["name"]), not bool(shell.call("is_fixture_ok")) and (shell.call("get_pages") as Dictionary).size() == 0 and _error_overlay_visible(shell) and _enabled_nav_count(shell) == 0 and msg.contains(str(b["expect"])), msg)
	# 重试恢复：loader 切到有效 stress；点击重试按钮走真实按钮信号。
	loader_state["result"] = W2ViewProvider.load_stress()
	retry_btn.emit_signal("pressed")
	await _frames(4)
	_check("点重试后恢复：默认 map、8 页、导航启用、错误覆盖层消失", _all_pages_ok(shell) and str(shell.call("get_current_page_id")) == "map" and _enabled_nav_count(shell) == 8 and not _error_overlay_visible(shell) and str(shell.call("get_fixture_error")) == "")
	var strip_stress: Dictionary = (W2ViewProvider.load_stress()["data"] as Dictionary)["status_strip"] as Dictionary
	var top_stress: Dictionary = shell.call("get_topbar_texts") as Dictionary
	_check("恢复后顶栏读取 stress 夹具国号/岁时而非错误值", str(top_stress.get("nation", "")) == str(strip_stress.get("nation", "")) and not str(top_stress.get("nation", "")).contains("—") and str(top_stress.get("date", "")) == str(strip_stress.get("year_label", "")))
	# 空态：合法外形的 loader 但业务数据全空（不经过 schema 校验；验证 UI 防御，不冒充真实夹具）。
	var empty_result: Dictionary = W2ViewProvider.load_normal()
	var empty_data: Dictionary = empty_result["data"] as Dictionary
	empty_data["entities"] = []
	empty_data["status_strip"] = {}
	var empty_items: Array = []
	for pid in PAGE_IDS:
		empty_items.append({"id": pid})
	(empty_data["pages"] as Dictionary)["items"] = empty_items
	loader_state["result"] = empty_result
	shell.call("reload_fixture")
	await _frames(4)
	var empty_text: String = _labels_text(shell)
	_check("空态（空实体/空指标/空页面文案）不崩并维持只读骨架", _all_pages_ok(shell) and str(shell.call("get_current_page_id")) == "map" and not _error_overlay_visible(shell) and empty_text.contains("（未提供页面标题）") and empty_text.contains("（未提供页面摘要；安全空态）"), "ok=%s cur=%s" % [str(shell.call("is_fixture_ok")), str(shell.call("get_current_page_id"))])
	_check("空态顶栏安全回退：无指标时 metrics 为空且不崩", (shell.call("get_topbar_texts") as Dictionary).get("metrics", []).is_empty() and _visible_page_ids(shell) == ["map"])
	var empty_map: Control = _get_map_view(shell)
	_check("空态地图仍可用（0 实体，无选中），未假造实体", empty_map != null and str(empty_map.get_selected_id()) == "")
	await _free_shell(shell)


func _error_overlay_visible(shell: Control) -> bool:
	var overlay: Control = shell.find_child("FixtureErrorOverlay", true, false) as Control
	return overlay != null and overlay.visible


func _page_host_empty(shell: Control) -> bool:
	var host: Control = shell.find_child("PageHost", true, false) as Control
	return host != null and host.get_child_count() == 0


# ------------------------------------------------------------------ 诊断纯数据与静态红线

func _test_diagnostics_and_static_redlines() -> void:
	print("\n[6] BootDiagnostics 纯数据、boot_screen 解耦、只读静态扫描、夹具哈希")
	var diag: Dictionary = BootDiagnostics.collect()
	_check("BootDiagnostics.collect() 可用且 counts 完整（W1 14/14、全量 15/15、360 日、7 RNG 域）", bool(diag.get("ok", false)) and int((diag.get("counts", {}) as Dictionary).get("w1_schemas_readable", 0)) == 14 and int((diag.get("counts", {}) as Dictionary).get("all_schemas_total", 0)) == 15 and int((diag.get("counts", {}) as Dictionary).get("days_per_year", 0)) == 360 and int((diag.get("counts", {}) as Dictionary).get("rng_domains", 0)) == 7, str(diag.get("error", "")))
	_check("BootDiagnostics 返回只含纯数据（无 Object/RNG/Rules 实例引用）", _only_primitive_data(diag))
	var boot_src: String = FileAccess.get_file_as_string("res://godot/scripts/ui/boot_screen.gd")
	_check("boot_screen 只依赖 BootDiagnostics，不再直接引用 RulesCore/W2ViewProvider/DataCatalog/SaveStore", boot_src.contains("BootDiagnostics") and not boot_src.contains("RulesCore") and not boot_src.contains("W2ViewProvider") and not boot_src.contains("DataCatalog") and not boot_src.contains("SaveStore") and not boot_src.contains("W2ViewProvider.load_"))
	# 真正加载/挂载 W1 归档自检页（不能只做源码字符串检查；防止脚本解析失败的空白场景漏检）。
	var w1_packed: PackedScene = load("res://godot/scenes/w1_boot.tscn") as PackedScene
	var w1_root: Control = null
	if w1_packed != null:
		w1_root = w1_packed.instantiate() as Control
	_check("W1 归档场景 w1_boot.tscn 可加载/实例化", w1_packed != null and w1_root != null)
	if w1_root != null:
		root.add_child(w1_root)
		await _frames(4)
		var w1_script: Script = w1_root.get_script() as Script
		var w1_text: String = _labels_text(w1_root)
		_check("w1_boot 脚本已挂载并显示 W1 自检结果（就绪 / 14/14 / 15/15 / 360 日 / 7 分域）", w1_script != null and str(w1_script.resource_path).ends_with("godot/scripts/ui/boot_screen.gd") and w1_text.contains("就绪") and w1_text.contains("W1 契约 14/14 可读") and w1_text.contains("全量 15/15 可读") and w1_text.contains("每年 360 日") and w1_text.contains("7 个分域独立"), "script=%s" % (str(w1_script.resource_path) if w1_script != null else "<null>"))
		w1_root.queue_free()
		await _frames(2)
	var core_refs_in_pages: bool = false
	var page_scripts: Array[String] = ["overview_page.gd", "map_page.gd", "granary_page.gd", "finance_page.gd", "officials_page.gd", "council_page.gd", "history_page.gd", "settings_page.gd", "page_base.gd"]
	for p in page_scripts:
		var src: String = FileAccess.get_file_as_string("res://godot/scripts/ui/pages/" + p)
		for token in ["RulesCore", "W2ViewProvider", "SaveStore", "HTTPRequest", "HTTPClient", "WebSocket", "FileAccess.open", "DirAccess", "apply_effect", "record_decision", "user://"]:
			if src.contains(token):
				core_refs_in_pages = true
				print("    page %s contains forbidden token %s" % [p, token])
	_check("8 页及 page_base 不直接加载夹具/规则/存档/网络", not core_refs_in_pages)
	var shell_src: String = FileAccess.get_file_as_string("res://godot/scripts/ui/shell/game_shell.gd")
	var shell_forbidden: Array[String] = ["SaveStore", "RulesCore", "apply_effect", "record_decision", "HTTPRequest", "HTTPClient", "WebSocket", "FileAccess.open", "DirAccess", "user://", "OS.execute"]
	var shell_hits: Array = []
	for tok in shell_forbidden:
		if shell_src.contains(tok):
			shell_hits.append(tok)
	_check("GameShell 自身无规则写/存档/网络/文件写 API", shell_hits.is_empty(), str(shell_hits))
	var pages_static: bool = true
	for p in page_scripts:
		var src2: String = FileAccess.get_file_as_string("res://godot/scripts/ui/pages/" + p)
		for token in ["LineEdit.new", "TextEdit.new", "OptionButton.new", "SpinBox.new", "HSlider.new", "VSlider.new"]:
			if src2.contains(token):
				pages_static = false
	_check("页面源码没有构造输入框/下拉/数值编辑控件", pages_static)
	# 页面上所有可见/隐藏按钮文案不含治理/推进/保存动词。
	var shell2: Control = await _new_shell()
	var banned_hits: Array = []
	for n in _descendants(shell2):
		if n is BaseButton:
			var txt: String = str(n.get("text"))
			for w in FORBIDDEN_BUTTON_WORDS:
				if txt.contains(w):
					banned_hits.append(txt)
	_check("全部按钮/复选框文案无治理/保存/推进类动词", banned_hits.is_empty(), str(banned_hits))
	await _free_shell(shell2)
	# 夹具源哈希仍未改变。
	var hashes_ok: bool = true
	for fname in EXPECTED_HASH.keys():
		var h: String = FileAccess.get_sha256("res://data/fixtures/" + str(fname))
		if h != EXPECTED_HASH[fname]:
			hashes_ok = false
			print("    hash mismatch %s = %s" % [str(fname), h])
	_check("normal/stress 夹具 SHA-256 未变", hashes_ok)
	# 主入口文档/版本：W2-04 标识与文档目录存在。
	var manifest_text: String = FileAccess.get_file_as_string("res://project.godot")
	_check("project.godot 版本标记为 W2-04", manifest_text.contains('config/version="0.2.0-w2.04"'))
