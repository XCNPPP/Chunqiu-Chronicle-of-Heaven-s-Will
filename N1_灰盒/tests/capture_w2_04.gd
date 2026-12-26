extends SceneTree
## W2-04 页面证据采集（非 headless，1280×720）：8 页 + 切页保留 + 设置诊断 + 错误态/恢复。
## 只注入内存里的测试 loader；不改真实夹具、不写存档、不发网络。

const EVIDENCE_DIR := "res://docs/W2_2D灰盒地图与只读界面/steps/W2-04_只读主界面骨架/evidence"
const W2ViewProvider = preload("res://godot/scripts/readmodel/w2_view_provider.gd")
const PAGE_IDS: Array[String] = ["overview", "map", "granary", "finance", "officials", "council", "history", "settings"]

var _shell: Control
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


func _shot(name: String) -> void:
	await _frames(4)
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path("%s/%s.png" % [EVIDENCE_DIR, name])
	var err: int = img.save_png(path)
	print("SHOT %s %s err=%d" % [name, str(img.get_size()), err])


func _new_shell_with_loader(loader: Callable) -> Control:
	var shell: Control = (load("res://godot/main.tscn") as PackedScene).instantiate() as Control
	if loader.is_valid():
		shell.call("set_fixture_loader", loader)
	root.add_child(shell)
	return shell


func _run() -> void:
	root.size = Vector2i(1280, 720)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(EVIDENCE_DIR))
	_shell = _new_shell_with_loader(Callable())
	await _wait(0.45)
	_check("主入口进入 GameShell 且默认页为 map", _shell != null and bool(_shell.call("is_fixture_ok")) and str(_shell.call("get_current_page_id")) == "map")
	_check("8 个只读页面已创建", (_shell.call("get_pages") as Dictionary).size() == 8)
	_check("8 个导航按钮可用", _count_enabled_navs(_shell) == 8)

	await _shot("w2_shell_map")
	for pid in PAGE_IDS:
		if pid == "map":
			continue
		var ok: bool = bool(_shell.call("navigate_to", pid))
		await _wait(0.18)
		_check("页面可切换：%s" % pid, ok and str(_shell.call("get_current_page_id")) == pid and _page_title(_shell, pid) != "")
		await _shot("w2_shell_%s" % pid)
		if pid == "settings":
			var settings_page: Control = _shell.call("get_page", pid) as Control
			var scroll: ScrollContainer = settings_page.find_child("PageScroll", true, false) as ScrollContainer
			if scroll != null:
				scroll.set_deferred("scroll_vertical", 1000000)
				await _wait(0.25)
				await _shot("w2_shell_settings_diagnostics")
				scroll.set_deferred("scroll_vertical", 0)
				await _wait(0.15)

	# 地图页可达：默认页快捷回头，初始化一个可控的相机/图层/选中状态。
	_shell.call("navigate_to", "map")
	await _wait(0.2)
	var map_page: Control = _shell.call("get_page", "map") as Control
	var preview: Control = map_page.call("get_map_preview") as Control
	var map_view: Control = preview.call("get_map_view") as Control
	var cam_before: Dictionary = map_view.camera.pick_view_snapshot()
	# 在 map_view 中心滚轮放大到 2×，再轻微平移；这些操作只改变 UI 相机。
	var center_point: Vector2 = map_view.size * 0.5
	map_view.camera.zoom_at_screen_pos(center_point, 1)
	map_view.camera.pan_by_world_delta(Vector2(12.0, -8.0))
	map_view.set_layer_visible("labels", false)
	await _frames(3)
	map_view.set_selected_entity("town_jin")
	await _frames(4)
	var state_before: Dictionary = preview.call("get_read_state") as Dictionary
	_check("切页前地图状态：2×、labels 隐藏、town_jin 选中", int(state_before.get("zoom_level", 0)) == 2 and not bool((state_before.get("active_layers", {}) as Dictionary).get("labels", true)) and str(state_before.get("selected_id", "")) == "town_jin" and _detail_card_visible(preview), str(state_before))

	_shell.call("navigate_to", "officials")
	await _wait(0.2)
	_check("切到非地图页后旧地图页隐藏", not map_page.visible and str(_shell.call("get_current_page_id")) == "officials")
	_shell.call("navigate_to", "map")
	await _wait(0.25)
	var state_after: Dictionary = preview.call("get_read_state") as Dictionary
	_check("切回地图后 zoom/center/active layers/selected_id 保持", int(state_after.get("zoom_level", 0)) == 2 and str(state_after.get("selected_id", "")) == "town_jin" and not bool((state_after.get("active_layers", {}) as Dictionary).get("labels", true)) and (state_after.get("center_world_px", Vector2.ZERO) as Vector2).distance_to(state_before.get("center_world_px", Vector2.ZERO)) < 0.01, str(state_after))
	_check("切回地图后详情卡仍在、hover 无残留", _detail_card_visible(preview) and str(map_view.get_hovered_id()) == "" and str(map_view.get_selected_id()) == "town_jin")
	await _shot("w2_shell_map_selection_persist")

	# 错误态 + 恢复：用新壳的测试 loader 注入失败，不改夹具。
	_shell.queue_free()
	await _frames(3)
	var call_count: Array = [0]
	var recovery_loader: Callable = func() -> Dictionary:
		call_count[0] = int(call_count[0]) + 1
		if int(call_count[0]) == 1:
			return {"ok": false, "error": "模拟加载失败：用于 W2-04 错误态取证（不写文件）"}
		return W2ViewProvider.load_normal()
	var err_shell: Control = _new_shell_with_loader(recovery_loader)
	await _wait(0.35)
	_check("注入失败进入错误态、无页面、无旧成功数字", not bool(err_shell.call("is_fixture_ok")) and (_shell_pages_count(err_shell) == 0) and _error_overlay_visible(err_shell) and str(err_shell.call("get_current_page_id")) == "")
	var top_err: Dictionary = err_shell.call("get_topbar_texts") as Dictionary
	_check("错误态不显示旧夹具读数", str(top_err.get("nation", "")).contains("—") and str(top_err.get("date", "")).contains("—") and (top_err.get("metrics", []) as Array).is_empty(), str(top_err))
	await _shot("w2_shell_error")
	err_shell.call("reload_fixture")
	await _wait(0.35)
	_check("重试成功恢复默认地图与 8 页", bool(err_shell.call("is_fixture_ok")) and str(err_shell.call("get_current_page_id")) == "map" and _shell_pages_count(err_shell) == 8 and not _error_overlay_visible(err_shell))
	await _shot("w2_shell_error_recovered")

	# 诊断纯数据抽查：与设置页显示一致（页面文本包含 W1 自检关键行）。
	var settings: Control = err_shell.call("get_page", "settings") as Control
	_check("设置页含只读模型占位与诊断行", _labels_text(settings).contains("模型端点") and _labels_text(settings).contains("W1") and _labels_text(settings).contains("存档"), "")

	err_shell.queue_free()
	await _frames(2)
	print("")
	print("== W2-04 截图巡检：%d 通过，%d 失败 ==" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)


func _count_enabled_navs(shell: Control) -> int:
	var n: int = 0
	for pid in PAGE_IDS:
		var btn: Button = shell.call("get_nav_button", pid) as Button
		if btn != null and not btn.disabled:
			n += 1
	return n


func _page_title(shell: Control, pid: String) -> String:
	var page: Control = shell.call("get_page", pid) as Control
	if page == null:
		return ""
	var title: Label = page.find_child("PageTitle", true, false) as Label
	return title.text if title != null else ""


func _detail_card_visible(preview: Control) -> bool:
	var card: Control = preview.find_child("DetailCard", true, false) as Control
	return card != null and card.visible


func _shell_pages_count(shell: Control) -> int:
	return (shell.call("get_pages") as Dictionary).size()


func _error_overlay_visible(shell: Control) -> bool:
	var overlay: Control = shell.find_child("FixtureErrorOverlay", true, false) as Control
	return overlay != null and overlay.visible


func _labels_text(node: Node) -> String:
	var out: String = ""
	if node is Label or node is Button:
		out += str(node.get("text")) + "\n"
	for child in node.get_children():
		out += _labels_text(child)
	return out
