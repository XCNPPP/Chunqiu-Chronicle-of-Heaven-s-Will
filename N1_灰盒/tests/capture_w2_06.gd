extends SceneTree
## W2-06-03 最终视觉证据采集（必须非 headless 真实渲染 1280×720，经根视口原样抓图，不裁剪/不后期）。
## 推荐命令：& <Godot console exe> --path N1_灰盒 --script res://tests/capture_w2_06.gd
## 全部截图由本脚本在最终代码上生成到 W2-06 evidence/；只读操作，不改夹具源文件、不写存档、不发网络。
## 四季由 w2_demo_view.json 的内存副本改 map.season 驱动；错误态/恢复由注入测试 loader 驱动（见输出 TEST_SOURCE 标记）。

const W2ViewProvider = preload("res://godot/scripts/readmodel/w2_view_provider.gd")
const MapPicker = preload("res://godot/scripts/ui/map/map_picker.gd")
const EVIDENCE_DIR := "res://docs/W2_2D灰盒地图与只读界面/steps/W2-06_性能可读性与验收证据/evidence"
const PAGE_IDS: Array[String] = ["overview", "map", "granary", "finance", "officials", "council", "history", "settings"]
const SEASON_KEYS: Array[String] = ["spring", "summer", "autumn", "winter"]
const DETAIL_KINDS: Array[String] = ["town", "field", "project", "army"]
const LAYERS_OFF: Array[String] = ["water", "settlements", "labels"]
const EXPECTED_SIZE := Vector2i(1280, 720)

var _shell: Control
var _passed: int = 0
var _failed: int = 0
var _shots: Array = []


func _initialize() -> void:
	call_deferred("_run")


func _frames(count: int = 2) -> void:
	for _i in range(count):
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
	var size_ok: bool = img.get_size() == EXPECTED_SIZE
	print("SHOT %s size=%s err=%d path=%s" % [name, str(img.get_size()), err, path])
	_shots.append(name)
	_check("截图 %s 为 1280×720 且写盘成功" % name, err == 0 and size_ok, str(img.get_size()))


func _normal_loader() -> Callable:
	return func() -> Dictionary:
		return W2ViewProvider.load_normal()


func _stress_loader() -> Callable:
	return func() -> Dictionary:
		return W2ViewProvider.load_stress()


func _season_loader(season_key: String) -> Callable:
	return func() -> Dictionary:
		var base: Dictionary = W2ViewProvider.load_normal()
		if not bool(base.get("ok", false)):
			return base
		var data: Dictionary = (base["data"] as Dictionary).duplicate(true)
		var map: Dictionary = data["map"] as Dictionary
		map["season"] = season_key
		return {
			"ok": true,
			"fixture": true,
			"data": data,
			"source_path": "data/fixtures/w2_demo_view.json · 测试内存副本 season=%s" % season_key,
		}


func _replace_shell(loader: Callable) -> void:
	if _shell != null and is_instance_valid(_shell):
		_shell.queue_free()
		await _frames(3)
	var shell: Control = (load("res://godot/main.tscn") as PackedScene).instantiate() as Control
	if loader.is_valid():
		shell.call("set_fixture_loader", loader)
	root.add_child(shell)
	_shell = shell
	await _wait(0.45)


func _map_parts(shell: Control) -> Dictionary:
	var page: Control = shell.call("get_map_page") as Control
	if page == null:
		return {}
	var preview: Control = page.call("get_map_preview") as Control
	if preview == null:
		return {}
	var map_view: Control = preview.call("get_map_view") as Control
	return {"page": page, "preview": preview, "map_view": map_view}


func _legend_scroll(preview: Control) -> ScrollContainer:
	return preview.find_child("LegendScroll", true, false) as ScrollContainer


func _scroll_legend(preview: Control, to_bottom: bool) -> void:
	var scroll: ScrollContainer = _legend_scroll(preview)
	if scroll != null:
		scroll.set_deferred("scroll_vertical", 1000000 if to_bottom else 0)
		await _frames(4)
		await _wait(0.12)


func _rect_in_map_local(map_view: Control, control: Control) -> Rect2:
	var origin: Vector2 = map_view.get_global_transform().affine_inverse() * control.global_position
	return Rect2(origin, control.size)


func _motion(pos: Vector2) -> InputEventMouseMotion:
	var ev: InputEventMouseMotion = InputEventMouseMotion.new()
	ev.position = pos
	ev.global_position = pos
	return ev


func _button(pos: Vector2, button: int, pressed: bool) -> InputEventMouseButton:
	var ev: InputEventMouseButton = InputEventMouseButton.new()
	ev.position = pos
	ev.global_position = pos
	ev.button_index = button
	ev.pressed = pressed
	if button == MOUSE_BUTTON_LEFT:
		ev.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	return ev


func _find_target(view_data: Dictionary, cam: Dictionary, visible_layers: Variant, kinds: Array, avoid_local: Array, min_x: float = 0.0) -> Dictionary:
	var vp: Vector2 = cam["viewport_size_px"] as Vector2
	var tile_px: float = float((view_data.get("map", {}) as Dictionary).get("tile_px", 32.0))
	for raw in view_data.get("entities", []) as Array:
		if not (raw is Dictionary):
			continue
		var ent: Dictionary = raw as Dictionary
		var eid: String = str(ent.get("id", ""))
		if eid.is_empty():
			continue
		if not kinds.is_empty() and not kinds.has(str(ent.get("kind", ""))):
			continue
		var world: Vector2 = Vector2((float(ent.get("grid_x", 0)) + 0.5) * tile_px, (float(ent.get("grid_y", 0)) + 0.5) * tile_px)
		var sp: Vector2 = MapPicker.world_to_screen(world, cam)
		if sp.x < max(24.0, min_x) or sp.y < 24.0 or sp.x > vp.x - 24.0 or sp.y > vp.y - 24.0:
			continue
		var blocked: bool = false
		for raw_rect in avoid_local:
			if raw_rect is Rect2 and (raw_rect as Rect2).has_point(sp):
				blocked = true
				break
		if blocked:
			continue
		var hit: Dictionary = MapPicker.pick_entity(view_data, cam, visible_layers, sp)
		if bool(hit.get("hit", false)) and str(hit.get("entity_id", "")) == eid:
			return {"entity": ent, "id": eid, "screen": sp}
	return {}


func _run_pages() -> void:
	await _replace_shell(_normal_loader())
	_check("默认夹具加载成功并进入 GameShell 地图页", bool(_shell.call("is_fixture_ok")) and str(_shell.call("get_current_page_id")) == "map")
	_check("8 个页面与 8 个导航按钮就绪", (_shell.call("get_pages") as Dictionary).size() == 8 and (_shell.call("get_page_ids") as Array).size() == 8)
	await _shot("w2_shell_map")

	var parts: Dictionary = _map_parts(_shell)
	var preview: Control = parts["preview"] as Control
	await _scroll_legend(preview, true)
	_check("图例内部滚到底后来源说明可见", _legend_scroll(preview) != null and (_legend_scroll(preview).scroll_vertical > 0))
	await _shot("w2_legend_scrolled")
	await _scroll_legend(preview, false)

	for pid in PAGE_IDS:
		if pid == "map":
			continue
		var ok: bool = bool(_shell.call("navigate_to", pid))
		await _wait(0.20)
		_check("页面可切换：%s" % pid, ok and str(_shell.call("get_current_page_id")) == pid and _page_title(pid) != "")
		await _shot("w2_shell_%s" % pid)
		if pid == "settings":
			var settings_page: Control = _shell.call("get_page", pid) as Control
			var scroll: ScrollContainer = settings_page.find_child("PageScroll", true, false) as ScrollContainer
			if scroll != null:
				var vbar: VScrollBar = scroll.get_v_scroll_bar()
				_check("设置页在 720 高首屏完整显示（PageScroll 无需滚动）", vbar.max_value <= scroll.size.y + 0.5, "content=%.1f viewport=%.1f" % [vbar.max_value, scroll.size.y])


func _run_map_states() -> void:
	# 三档缩放：fresh GameShell + normal 夹具，1×→2×→3×（光标锚定在地图视口中心）。
	await _replace_shell(_normal_loader())
	var parts: Dictionary = _map_parts(_shell)
	var preview: Control = parts["preview"] as Control
	var map_view: Control = parts["map_view"] as Control
	_check("地图三档采集起点：1× / 中心 (896,512)", int(map_view.camera.zoom_level) == 1 and (map_view.camera.center_world_px as Vector2).distance_to(Vector2(896.0, 512.0)) < 0.01, str(map_view.camera.pick_view_snapshot()))
	await _shot("w2_map_zoom1")
	var anchor: Vector2 = map_view.size * 0.5
	map_view.camera.zoom_at_screen_pos(anchor, 1)
	await _frames(4)
	_check("地图缩放至 2×", int(map_view.camera.zoom_level) == 2)
	await _shot("w2_map_zoom2")
	map_view.camera.zoom_at_screen_pos(anchor, 1)
	await _frames(4)
	_check("地图缩放至 3×", int(map_view.camera.zoom_level) == 3)
	await _shot("w2_map_zoom3")

	# 图层关闭：经图例真实 CheckBox 切换，再抓图。
	await _replace_shell(_normal_loader())
	parts = _map_parts(_shell)
	preview = parts["preview"] as Control
	map_view = parts["map_view"] as Control
	var buttons: Dictionary = preview.get("_layer_buttons") as Dictionary
	var off_ok: bool = true
	for layer_id in LAYERS_OFF:
		var cb: CheckBox = buttons.get(layer_id) as CheckBox
		if cb == null:
			off_ok = false
			continue
		cb.button_pressed = false
	await _frames(4)
	var active: Dictionary = map_view.get_active_layers()
	for layer_id in LAYERS_OFF:
		if bool(active.get(layer_id, true)):
			off_ok = false
	_check("仅经本地图层开关关闭 water/settlements/labels，仍只读", off_ok, str(active))
	await _shot("w2_layers_off")

	# 悬停 tooltip：真实地图 _gui_input 鼠标移动；不选中、无详情卡。
	await _replace_shell(_normal_loader())
	parts = _map_parts(_shell)
	preview = parts["preview"] as Control
	map_view = parts["map_view"] as Control
	var overlay: Control = preview.find_child("LegendOverlay", true, false) as Control
	var tooltip: PanelContainer = preview.find_child("EntityTooltip", true, false) as PanelContainer
	var card: PanelContainer = preview.find_child("DetailCard", true, false) as PanelContainer
	var legend_rect: Rect2 = _rect_in_map_local(map_view, overlay).grow(8.0)
	var normal_data: Dictionary = W2ViewProvider.load_normal()["data"] as Dictionary
	var cam: Dictionary = map_view.camera.pick_view_snapshot()
	var target: Dictionary = _find_target(normal_data, cam, map_view.get_active_layers(), ["town"], [legend_rect], 80.0)
	if target.is_empty():
		target = _find_target(normal_data, cam, map_view.get_active_layers(), [], [legend_rect], 80.0)
	_check("找到可用于悬停的真实实体", not target.is_empty())
	if not target.is_empty():
		var hover_pos: Vector2 = target["screen"] as Vector2
		map_view._gui_input(_motion(hover_pos))
		await _frames(3)
		var hover_label: Label = tooltip.find_child("EntityTooltipLabel", true, false) as Label
		_check("悬停只出现 tooltip：无选中、无详情卡", tooltip.visible and not card.visible and str(map_view.get_hovered_id()) == str(target["id"]) and str(map_view.get_selected_id()) == "" and hover_label != null and hover_label.text.contains("占位"), hover_label.text if hover_label != null else "")
		print("HOVER id=%s name=%s screen=%s" % [str(target["id"]), str((target["entity"] as Dictionary).get("name", "")), str(hover_pos)])
		await _shot("w2_hover_tooltip")


func _run_details() -> void:
	for kind in DETAIL_KINDS:
		await _replace_shell(_normal_loader())
		var parts: Dictionary = _map_parts(_shell)
		var preview: Control = parts["preview"] as Control
		var map_view: Control = parts["map_view"] as Control
		var overlay: Control = preview.find_child("LegendOverlay", true, false) as Control
		var card: PanelContainer = preview.find_child("DetailCard", true, false) as PanelContainer
		var avoid: Array = [_rect_in_map_local(map_view, overlay).grow(10.0)]
		var normal_data: Dictionary = W2ViewProvider.load_normal()["data"] as Dictionary
		var cam: Dictionary = map_view.camera.pick_view_snapshot()
		var target: Dictionary = _find_target(normal_data, cam, map_view.get_active_layers(), [kind], avoid, 420.0)
		if target.is_empty():
			target = _find_target(normal_data, cam, map_view.get_active_layers(), [kind], avoid, 0.0)
		_check("找到可见且未被图例遮挡的 %s 实体" % kind, not target.is_empty())
		if target.is_empty():
			continue
		var pos: Vector2 = target["screen"] as Vector2
		map_view._gui_input(_motion(pos))
		await _frames(1)
		map_view._gui_input(_button(pos, MOUSE_BUTTON_LEFT, true))
		map_view._gui_input(_button(pos, MOUSE_BUTTON_LEFT, false))
		await _frames(4)
		var title: Label = card.find_child("DetailTitle", true, false) as Label
		var expected_name: String = str((target["entity"] as Dictionary).get("name", ""))
		_check("%s 点选打开只读详情卡（%s）" % [kind, expected_name], card.visible and title != null and title.text.contains(expected_name) and str(map_view.get_selected_id()) == str(target["id"]), title.text if title != null else "")
		print("DETAIL kind=%s id=%s name=%s card_rect=%s" % [kind, str(target["id"]), expected_name, str(card.get_rect())])
		await _shot("w2_detail_%s" % kind)


func _run_stress_and_seasons() -> void:
	await _replace_shell(_stress_loader())
	_check("注入 stress 夹具成功（测试 loader，不改源文件）", bool(_shell.call("is_fixture_ok")) and str(_shell.call("get_current_page_id")) == "map")
	var parts: Dictionary = _map_parts(_shell)
	var preview: Control = parts["preview"] as Control
	var map_view: Control = parts["map_view"] as Control
	var view_data: Dictionary = map_view.get_view_data() as Dictionary
	_check("stress 为 236 实体 / 12 类，1× 默认加载", (view_data.get("entities", []) as Array).size() == 236 and int(map_view.camera.zoom_level) == 1, str((view_data.get("entities", []) as Array).size()))
	print("TEST_SOURCE stress: W2ViewProvider.load_stress() via injected read-only loader; fixture file unchanged")
	await _shot("w2_stress")
	await _scroll_legend(preview, true)
	await _shot("w2_stress_legend_scrolled")

	for key in SEASON_KEYS:
		print("TEST_SOURCE season=%s: in-memory copy of data/fixtures/w2_demo_view.json with map.season changed; source fixture on disk unchanged" % key)
		await _replace_shell(_season_loader(key))
		_check("四季内存副本夹具加载：%s" % key, bool(_shell.call("is_fixture_ok")))
		parts = _map_parts(_shell)
		preview = parts["preview"] as Control
		# 四季截图展示季节徽标/配色与图例首屏；图例滚到底的来源说明由 w2_legend_scrolled / w2_stress_legend_scrolled 单独取证。
		await _scroll_legend(preview, false)
		await _shot("w2_season_%s" % key)


func _run_error_and_recovery() -> void:
	var calls: Array = [0]
	var loader: Callable = func() -> Dictionary:
		calls[0] = int(calls[0]) + 1
		if int(calls[0]) == 1:
			return {"ok": false, "error": "模拟加载失败：W2-06 错误态注入测试（不写文件）"}
		return W2ViewProvider.load_normal()
	print("TEST_SOURCE error/recovered: injected test loader returns failure on first call then W2ViewProvider.load_normal(); fixture files unchanged")
	await _replace_shell(loader)
	var overlay: Control = _shell.find_child("FixtureErrorOverlay", true, false) as Control
	_check("注入错误后进入只读错误态：无页面、无旧读数、错误层可见", not bool(_shell.call("is_fixture_ok")) and (_shell.call("get_pages") as Dictionary).is_empty() and overlay != null and overlay.visible and str(_shell.call("get_current_page_id")) == "")
	await _shot("w2_error_fixture")
	_shell.call("reload_fixture")
	await _wait(0.40)
	_check("重试后恢复 normal 夹具默认地图页、错误层隐藏", bool(_shell.call("is_fixture_ok")) and str(_shell.call("get_current_page_id")) == "map" and (_shell.call("get_pages") as Dictionary).size() == 8 and overlay != null and not overlay.visible)
	await _shot("w2_error_recovered")


func _page_title(pid: String) -> String:
	var page: Control = _shell.call("get_page", pid) as Control
	if page == null:
		return ""
	var title: Label = page.find_child("PageTitle", true, false) as Label
	return title.text if title != null else ""


func _run() -> void:
	root.size = EXPECTED_SIZE
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(EVIDENCE_DIR))
	print("== W2-06 最终截图采集：非 headless，1280×720，根视口原样抓图 ==")
	await _run_pages()
	await _run_map_states()
	await _run_details()
	await _run_stress_and_seasons()
	await _run_error_and_recovery()
	if _shell != null and is_instance_valid(_shell):
		_shell.queue_free()
		await _frames(3)
	print("SHOTS_TOTAL=%d" % _shots.size())
	print("SHOTS=%s" % ",".join(_shots))
	print("== W2-06 截图巡检：%d 通过，%d 失败 ==" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)
