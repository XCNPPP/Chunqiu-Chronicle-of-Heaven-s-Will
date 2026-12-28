extends SceneTree
## W2-03 页面视觉证据（非 headless，1280×720 实际渲染）。
## 通过 MapView._gui_input 真实走悬停→点击→详情卡→换夹具→隐藏所选层→清除后悬停；
## 不写存档/规则状态/网络。

const W2ViewProvider = preload("res://godot/scripts/readmodel/w2_view_provider.gd")
const MapPicker = preload("res://godot/scripts/ui/map/map_picker.gd")
const EVIDENCE := "res://docs/W2_2D灰盒地图与只读界面/steps/W2-03_点选与悬停只读详情/evidence"
const TILE_PX := 32.0

var _page: Node
var _map_view
var _overlay: Control
var _host: Control
var _card: PanelContainer
var _tooltip: PanelContainer
var _passed: int = 0
var _failed: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _frames(n: int = 2) -> void:
	for i in range(n):
		await process_frame


func _check(name: String, ok: bool, detail: String = "") -> void:
	if ok:
		_passed += 1
		print("  PASS  %s" % name)
	else:
		_failed += 1
		print("  FAIL  %s — %s" % [name, detail])


func _shot(name: String) -> void:
	await _frames(4)
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path("%s/%s.png" % [EVIDENCE, name])
	var err: int = img.save_png(path)
	_check("截图 %s（%s，err=%d）" % [name, str(img.get_size()), err], err == 0 and img.get_size() == Vector2i(1280, 720), str(img.get_size()))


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


func _entity_world(ent: Dictionary) -> Vector2:
	return Vector2((float(ent.get("grid_x", 0)) + 0.5) * TILE_PX, (float(ent.get("grid_y", 0)) + 0.5) * TILE_PX)


func _find_target(view_data: Dictionary, cam: Dictionary, visible_layers: Variant, kinds: Array = [], avoid_local: Array = [], exclude_id: String = "") -> Dictionary:
	var vp: Vector2 = cam["viewport_size_px"] as Vector2
	for raw in view_data.get("entities", []) as Array:
		if not (raw is Dictionary):
			continue
		var ent: Dictionary = raw as Dictionary
		var eid: String = str(ent.get("id", ""))
		if eid.is_empty() or eid == exclude_id:
			continue
		if not kinds.is_empty() and not kinds.has(str(ent.get("kind", ""))):
			continue
		var sp: Vector2 = MapPicker.world_to_screen(_entity_world(ent), cam)
		if sp.x < 24.0 or sp.y < 24.0 or sp.x > vp.x - 24.0 or sp.y > vp.y - 24.0:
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


func _click(pos: Vector2) -> void:
	_map_view._gui_input(_button(pos, MOUSE_BUTTON_LEFT, true))
	_map_view._gui_input(_button(pos, MOUSE_BUTTON_LEFT, false))


func _overlay_rect() -> Rect2:
	return Rect2(_overlay.position, _overlay.size)


func _run() -> void:
	root.size = Vector2i(1280, 720)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(EVIDENCE))
	_page = (load("res://godot/scenes/map_preview.tscn") as PackedScene).instantiate()
	root.add_child(_page)
	await _frames(5)
	_map_view = _page.find_child("MapView", true, false)
	_overlay = _page.find_child("LegendOverlay", true, false) as Control
	_host = _page.find_child("MapHost", true, false) as Control
	_card = _page.find_child("DetailCard", true, false) as PanelContainer
	_tooltip = _page.find_child("EntityTooltip", true, false) as PanelContainer
	_check("页面 1280×720 基线：地图主区/图例/卡片/tooltip 存在", _map_view != null and _overlay != null and _host != null and _card != null and _tooltip != null and _map_view.size.x > 1000.0 and _map_view.size.y > 450.0, str(_map_view.size) if _map_view != null else "no map")

	var normal_data: Dictionary = W2ViewProvider.load_normal()["data"] as Dictionary
	var cam: Dictionary = _map_view.camera.pick_view_snapshot()
	var all: Dictionary = _map_view.get_active_layers()
	var avoid: Array = [_overlay_rect().grow(8.0)]
	var hover_target: Dictionary = _find_target(normal_data, cam, all, ["town"], avoid)
	if hover_target.is_empty():
		hover_target = _find_target(normal_data, cam, all, [], avoid)
	_check("找到不被图例遮挡的悬停目标", not hover_target.is_empty())
	if hover_target.is_empty():
		await _finish()
		return
	var hover_ent: Dictionary = hover_target["entity"] as Dictionary
	var hover_id: String = str(hover_target["id"])
	var hover_screen: Vector2 = hover_target["screen"] as Vector2
	_map_view._gui_input(_motion(hover_screen))
	await _frames(2)
	var tooltip_text: String = (_tooltip.find_child("EntityTooltipLabel", true, false) as Label).text
	_check("悬停只显示 tooltip、不选中", _tooltip.visible and not _card.visible and _map_view.get_hovered_id() == hover_id and _map_view.get_selected_id() == "" and tooltip_text.contains(str(hover_ent.get("name", ""))) and tooltip_text.contains("占位"), tooltip_text)
	print("HOVER id=%s text=%s tooltip_rect=%s" % [hover_id, tooltip_text, str(Rect2(_tooltip.position, _tooltip.size))])
	await _shot("w2_03_hover_tooltip")

	# 真实按放（≤4px）锁定详情卡。
	_click(hover_screen)
	await _frames(3)
	var title: Label = _card.find_child("DetailTitle", true, false) as Label
	var card_rect: Rect2 = _card.get_rect()
	_check("点击锁定详情卡：tooltip 消失、标题=实体名、卡片位于地图内", _card.visible and not _tooltip.visible and title != null and title.text == str(hover_ent.get("name", "")) and not card_rect.intersects(_overlay_rect().grow(-1.0)) and card_rect.end.x <= _host.size.x + 0.01 and card_rect.end.y <= _host.size.y + 0.01, str(card_rect))
	print("SELECT id=%s title=%s category=%s owner=%s anchor=%s card_rect=%s" % [hover_id, title.text if title != null else "", (_card.find_child("DetailCategory", true, false) as Label).text if _card.find_child("DetailCategory", true, false) != null else "", (_card.find_child("DetailOwner", true, false) as Label).text if _card.find_child("DetailOwner", true, false) != null else "", (_card.find_child("DetailAnchor", true, false) as Label).text if _card.find_child("DetailAnchor", true, false) != null else "", str(card_rect)])
	await _shot("w2_03_detail_normal")

	# 官员无 owner_id：通过锚点回退所属。
	var fallback_ent: Dictionary = {}
	for raw in normal_data.get("entities", []) as Array:
		if raw is Dictionary:
			var e: Dictionary = raw as Dictionary
			if str(e.get("kind", "")) == "official" and str(e.get("owner_id", "")).is_empty() and not str(e.get("anchor_id", "")).is_empty():
				fallback_ent = e
				break
	if not fallback_ent.is_empty():
		_map_view.set_selected_entity(str(fallback_ent.get("id", "")))
		await _frames(3)
		var fo_owner: Label = _card.find_child("DetailOwner", true, false) as Label
		var fo_anchor: Label = _card.find_child("DetailAnchor", true, false) as Label
		_check("官员无 owner_id 时回退显示所属与锚点名", _card.visible and fo_owner != null and fo_owner.text.strip_edges().length() > 4 and not fo_owner.text.contains("—（占位）") and fo_anchor != null and not fo_anchor.text.contains("—（占位）"), (fo_owner.text if fo_owner != null else "null") + " / " + (fo_anchor.text if fo_anchor != null else "null"))
		print("FALLBACK_OWNER id=%s owner=%s anchor=%s" % [str(fallback_ent.get("id", "")), fo_owner.text if fo_owner != null else "", fo_anchor.text if fo_anchor != null else ""])
		await _shot("w2_03_detail_owner_fallback")
	else:
		_check("normal 夹具中存在无 owner_id 的官员", false)

	# 隐藏所选实体所在图层：卡片保留、警告、无高亮。
	_map_view.set_selected_entity(hover_id)
	await _frames(2)
	var layer: String = str(hover_ent.get("layer", ""))
	var cb: CheckBox = (_page.get("_layer_buttons") as Dictionary).get(layer) as CheckBox
	if cb != null:
		cb.button_pressed = false
		await _frames(3)
		var warn: Label = _card.find_child("DetailHiddenWarning", true, false) as Label
		var fb: Dictionary = _map_view.get_feedback_info()
		_check("隐藏所选层：详情卡保留、显示图层隐藏提示、地图高亮隐藏", _card.visible and _map_view.get_selected_id() == hover_id and warn != null and warn.visible and warn.text.contains("图层已隐藏") and bool(fb.get("selected_layer_hidden", false)) and not bool(fb.get("selected_drawable", true)), str(fb))
		print("LAYER_HIDDEN layer=%s warning=%s" % [layer, warn.text if warn != null else ""])
		await _shot("w2_03_selected_layer_hidden")
		cb.button_pressed = true
		await _frames(3)
	else:
		_check("存在 settlements 图层开关", false)

	# 压测夹具：选一个不被详情卡未来位置/图例遮挡的实体。
	var switched_stress: bool = bool(_page.call("load_fixture_by_name", "stress"))
	await _frames(4)
	var stress_data: Dictionary = W2ViewProvider.load_stress()["data"] as Dictionary
	var cam2: Dictionary = _map_view.camera.pick_view_snapshot()
	var stress_avoid: Array = [_overlay_rect().grow(8.0), Rect2(10.0, 10.0, 408.0, 450.0)]
	var st: Dictionary = _find_target(stress_data, cam2, _map_view.get_active_layers(), ["field", "official", "project", "town", "village"], stress_avoid)
	if st.is_empty():
		st = _find_target(stress_data, cam2, _map_view.get_active_layers(), [], stress_avoid)
	_check("stress 夹具切换成功并找到可点目标", switched_stress and not st.is_empty())
	if not st.is_empty():
		_click(st["screen"] as Vector2)
		await _frames(3)
		var st_title: Label = _card.find_child("DetailTitle", true, false) as Label
		_check("stress 选中：详情卡显示、无 tooltip、卡片未遮图例", _card.visible and not _tooltip.visible and st_title != null and st_title.text == str((st["entity"] as Dictionary).get("name", "")) and not _card.get_rect().intersects(_overlay_rect().grow(-1.0)), st_title.text if st_title != null else "")
		print("STRESS_SELECT id=%s title=%s card_rect=%s" % [str(st["id"]), st_title.text if st_title != null else "", str(_card.get_rect())])
		await _shot("w2_03_detail_stress")
	else:
		await _shot("w2_03_detail_stress")

	# 回到 normal，点击清除选择，再悬停另一实体 → 卡片隐藏、tooltip 可见。
	var back_ok: bool = bool(_page.call("load_fixture_by_name", "normal"))
	await _frames(4)
	var normal_data2: Dictionary = W2ViewProvider.load_normal()["data"] as Dictionary
	var cam3: Dictionary = _map_view.camera.pick_view_snapshot()
	var t3: Dictionary = _find_target(normal_data2, cam3, _map_view.get_active_layers(), ["town"], [_overlay_rect().grow(8.0)])
	if t3.is_empty():
		t3 = _find_target(normal_data2, cam3, _map_view.get_active_layers(), [], [_overlay_rect().grow(8.0)])
	_check("回到 normal 并选中实体", back_ok and not t3.is_empty())
	if not t3.is_empty():
		_click(t3["screen"] as Vector2)
		await _frames(3)
		var clear_btn: Button = _card.find_child("DetailClearButton", true, false) as Button
		if clear_btn != null:
			clear_btn.emit_signal("pressed")
			await _frames(3)
			_check("清除选择：卡片/选中清零", not _card.visible and _map_view.get_selected_id() == "")
			var t4: Dictionary = _find_target(normal_data2, cam3, _map_view.get_active_layers(), [], [_overlay_rect().grow(8.0)], str(t3["id"]))
			if t4.is_empty():
				t4 = _find_target(normal_data2, cam3, _map_view.get_active_layers(), ["field", "region", "town"], [_overlay_rect().grow(8.0)], str(t3["id"]))
			if not t4.is_empty():
				_map_view._gui_input(_motion(t4["screen"] as Vector2))
				await _frames(2)
				_check("清除后悬停另一实体：只出现 tooltip，无卡片、无选中", _tooltip.visible and not _card.visible and _map_view.get_selected_id() == "" and _map_view.get_hovered_id() == str(t4["id"]), "hov=%s sel=%s" % [_map_view.get_hovered_id(), _map_view.get_selected_id()])
				print("CLEARED_HOVER id=%s text=%s tooltip_rect=%s" % [str(t4["id"]), (_tooltip.find_child("EntityTooltipLabel", true, false) as Label).text, str(Rect2(_tooltip.position, _tooltip.size))])
				await _shot("w2_03_cleared_then_hover")
			else:
				_check("存在清除后的悬停目标", false)
		else:
			_check("详情卡含清除选择按钮", false)

	# 坏夹具错误态：沿用页面的只读错误呈现，确保不崩、无残留选中/卡片。
	_page.call("_apply_fixture", {"ok": false, "error": "坏夹具演示：缺少必填字段（不写文件）"})
	await _frames(4)
	_check("坏夹具错误态：错误提示出现、地图清空、无残留选中/卡片/tooltip",
		_map_view.get_selected_id() == "" and _map_view.get_hovered_id() == "" and not _card.visible and not _tooltip.visible and str(_page.get("_provider_error")).contains("坏夹具演示"))
	_check("坏夹具错误态：错误信息显示在图例区", (_page.get("_fixture_label") as Label) != null and (_page.get("_fixture_label") as Label).text.contains("加载失败"))
	await _shot("w2_03_bad_fixture_error")

	await _finish()


func _finish() -> void:
	print("")
	print("== W2-03 截图巡检：%d 通过，%d 失败 ==" % [_passed, _failed])
	if _page != null:
		_page.queue_free()
	await _frames(2)
	quit(1 if _failed > 0 else 0)
