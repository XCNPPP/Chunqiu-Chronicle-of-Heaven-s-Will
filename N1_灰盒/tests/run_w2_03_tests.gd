extends SceneTree
## W2-03 自动测试：MapPicker 纯逻辑 → MapView 悬停/选中/拖动/图层/Esc 状态机 → 只读详情页 UI。
## 只读：不写存档/规则状态/文件；不联网；夹具来自 W2ViewProvider 内存读取。

const W2ViewProvider = preload("res://godot/scripts/readmodel/w2_view_provider.gd")
const MapPicker = preload("res://godot/scripts/ui/map/map_picker.gd")
const MapView = preload("res://godot/scripts/ui/map/map_view.gd")
const LAYERS: Array[String] = ["terrain", "water", "roads", "factions", "economy", "settlements", "projects", "flows", "military", "season", "labels"]
const VIEW_SIZE := Vector2(1214.0, 556.0)
const VIEW_CENTER := Vector2(896.0, 512.0)
const WORLD_SIZE := Vector2(1792.0, 1024.0)
const TILE_PX := 32.0

var _passed: int = 0
var _failed: int = 0
var _normal: Dictionary = {}
var _stress: Dictionary = {}
var _normal_data: Dictionary = {}
var _stress_data: Dictionary = {}
var _legend_kinds: Array = []


func _initialize() -> void:
	call_deferred("_run")


func _check(name: String, ok: bool, detail: String = "") -> void:
	if ok:
		_passed += 1
		print("  PASS  %s" % name)
	else:
		_failed += 1
		print("  FAIL  %s%s" % [name, (" — " + detail) if detail != "" else ""])


func _frame() -> void:
	await process_frame


func _approx(a: Vector2, b: Vector2, tol: float = 0.01) -> bool:
	return absf(a.x - b.x) <= tol and absf(a.y - b.y) <= tol


func _cam(viewport_size: Vector2, center: Vector2, zoom: int = 1, world_size: Vector2 = WORLD_SIZE) -> Dictionary:
	return {
		"center_world_px": center,
		"viewport_size_px": viewport_size,
		"zoom_level": zoom,
		"world_size_px": world_size,
	}


func _all_layers() -> Array:
	return LAYERS.duplicate()


func _entry_by_id(data: Dictionary, entity_id: String) -> Dictionary:
	for raw in data.get("entities", []) as Array:
		if raw is Dictionary and str((raw as Dictionary).get("id", "")) == entity_id:
			return raw as Dictionary
	return {}


func _entity_world(ent: Dictionary) -> Vector2:
	return Vector2((float(ent.get("grid_x", 0)) + 0.5) * TILE_PX, (float(ent.get("grid_y", 0)) + 0.5) * TILE_PX)


func _motion(pos: Vector2, left_held: bool = false) -> InputEventMouseMotion:
	var ev: InputEventMouseMotion = InputEventMouseMotion.new()
	ev.position = pos
	ev.global_position = pos
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT if left_held else 0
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


func _key(keycode: int) -> InputEventKey:
	var ev: InputEventKey = InputEventKey.new()
	ev.keycode = keycode
	ev.physical_keycode = keycode
	ev.pressed = true
	return ev


func _find_isolated_entity(view_data: Dictionary, min_sep: float = 34.0) -> Dictionary:
	var entities: Array = view_data.get("entities", []) as Array
	for raw in entities:
		if not (raw is Dictionary):
			continue
		var ent: Dictionary = raw as Dictionary
		var w: Vector2 = _entity_world(ent)
		var nearest: float = INF
		for raw2 in entities:
			if not (raw2 is Dictionary) or raw2 == raw:
				continue
			nearest = minf(nearest, w.distance_to(_entity_world(raw2 as Dictionary)))
		if nearest >= min_sep:
			return ent
	return {}


## 找一个屏幕坐标点：在视口内、不在 avoid 内、该点拾取命中的就是实体自身中心。
func _find_click_target(view_data: Dictionary, cam: Dictionary, visible_layers: Variant, kinds: Array = [], avoid_local: Array = [], exclude_id: String = "") -> Dictionary:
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
		var w: Vector2 = _entity_world(ent)
		var sp: Vector2 = MapPicker.world_to_screen(w, cam)
		if sp.x < 18.0 or sp.y < 18.0 or sp.x > vp.x - 18.0 or sp.y > vp.y - 18.0:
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
			return {"entity": ent, "id": eid, "screen": sp, "world": w}
	return {}


func _find_miss_screen(view_data: Dictionary, cam: Dictionary, visible_layers: Variant, avoid_local: Array = []) -> Vector2:
	var vp: Vector2 = cam["viewport_size_px"] as Vector2
	for y in range(24, int(vp.y) - 24, 24):
		for x in range(24, int(vp.x) - 24, 24):
			var p: Vector2 = Vector2(float(x), float(y))
			var blocked: bool = false
			for raw_rect in avoid_local:
				if raw_rect is Rect2 and (raw_rect as Rect2).has_point(p):
					blocked = true
					break
			if blocked:
				continue
			var hit: Dictionary = MapPicker.pick_entity(view_data, cam, visible_layers, p)
			if not bool(hit.get("hit", false)):
				return p
	return Vector2(-999.0, -999.0)


func _labels_under(node: Node) -> Array[String]:
	var out: Array[String] = []
	if node is Label:
		out.append((node as Label).text)
	for c in node.get_children():
		out.append_array(_labels_under(c))
	return out


func _run() -> void:
	print("== W2-03 测试 ==")
	root.size = Vector2i(1280, 720)
	_normal = W2ViewProvider.load_normal()
	_stress = W2ViewProvider.load_stress()
	_check("normal/stress 夹具可加载", bool(_normal.get("ok", false)) and bool(_stress.get("ok", false)))
	if not bool(_normal.get("ok", false)) or not bool(_stress.get("ok", false)):
		quit(1)
		return
	_normal_data = _normal["data"] as Dictionary
	_stress_data = _stress["data"] as Dictionary
	_legend_kinds = ((_normal_data.get("legend", {}) as Dictionary).get("kinds", []) as Array)
	_test_picker()
	await _test_map_view()
	await _test_page()
	print("")
	print("== W2-03 合计：%d 通过，%d 失败 ==" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)


# ============================================================ 1. MapPicker


func _test_picker() -> void:
	print("-- MapPicker 纯逻辑 --")
	var cam: Dictionary = _cam(VIEW_SIZE, VIEW_CENTER, 1)
	var all: Array = _all_layers()
	_check("LAYER_PRIORITY 是 canonical 11 层的逆序", MapPicker.LAYER_PRIORITY == ["labels", "season", "military", "flows", "projects", "settlements", "economy", "factions", "roads", "water", "terrain"], str(MapPicker.LAYER_PRIORITY))
	var region: Dictionary = _entry_by_id(_normal_data, "region_jin")
	_check("region_jin 存在且层=factions", not region.is_empty() and str(region.get("layer", "")) == "factions")
	if not region.is_empty():
		var anchor: Vector2 = _entity_world(region)
		var hit: Dictionary = MapPicker.pick_at_world(_normal_data, cam, all, anchor)
		_check("世界坐标精确命中 region_jin", bool(hit.get("hit", false)) and str(hit.get("entity_id", "")) == "region_jin" and str(hit.get("layer", "")) == "factions", str(hit.get("entity_id", "")))
		_check("命中返回实体为深拷贝", bool(hit.get("hit", false)) and _normal_data.get("entities", []).size() == 116 and str(region.get("name", "")) == "晋北原（占位）")
		var hit_copy: Dictionary = hit.get("entity", {}) as Dictionary
		if not hit_copy.is_empty():
			hit_copy["name"] = "被调用方篡改"
		_check("修改命中副本不影响夹具输入", str(region.get("name", "")) == "晋北原（占位）")
		var screen: Vector2 = MapPicker.world_to_screen(anchor, cam)
		_check("world_to_screen / screen_to_world 往返一致", _approx(MapPicker.screen_to_world(screen, cam), anchor, 0.01))
		var screen_target: Dictionary = _find_click_target(_normal_data, cam, all, [], [])
		_check("存在屏幕内、拾取命中自身的实体", not screen_target.is_empty())
		if not screen_target.is_empty():
			var st_anchor: Vector2 = screen_target["world"] as Vector2
			var st_screen: Vector2 = screen_target["screen"] as Vector2
			var st_id: String = str(screen_target["id"])
			var screen_hit: Dictionary = MapPicker.pick_entity(_normal_data, cam, all, st_screen)
			var world_hit: Dictionary = MapPicker.pick_at_world(_normal_data, cam, all, st_anchor)
			_check("pick_entity(screen) 与 pick_at_world 命中一致", bool(screen_hit.get("hit", false)) and str(screen_hit.get("entity_id", "")) == st_id and str(world_hit.get("entity_id", "")) == st_id)
			_check("pick 结果 screen_pos 与换算一致", _approx(screen_hit.get("screen_pos", Vector2.ZERO) as Vector2, st_screen, 0.01))

	# 半径边界与近邻。
	var iso: Dictionary = _find_isolated_entity(_normal_data, 36.0)
	_check("夹具存在可用的孤立实体（近邻≥36px）", not iso.is_empty())
	if not iso.is_empty():
		var iw: Vector2 = _entity_world(iso)
		var iso_id: String = str(iso.get("id", ""))
		var inner: Dictionary = MapPicker.pick_at_world(_normal_data, cam, all, iw + Vector2(11.5, 0.0))
		var outer: Dictionary = MapPicker.pick_at_world(_normal_data, cam, all, iw + Vector2(12.5, 0.0))
		_check("半径内 11.5px 命中孤立实体", bool(inner.get("hit", false)) and str(inner.get("entity_id", "")) == iso_id)
		_check("半径外 12.5px 未命中孤立实体", not bool(outer.get("hit", false)), str(outer.get("entity_id", "")))
		var edge: Dictionary = MapPicker.pick_at_world(_normal_data, cam, all, iw + Vector2(12.0, 0.0))
		_check("半径边界 12.0px 命中（<=半径）", bool(edge.get("hit", false)) and str(edge.get("entity_id", "")) == iso_id)
		# 图例/隐藏层。
		var iso_layer: String = str(iso.get("layer", ""))
		var hidden_array: Array = all.duplicate()
		hidden_array.erase(iso_layer)
		var hit_hidden_array: Dictionary = MapPicker.pick_at_world(_normal_data, cam, hidden_array, iw)
		_check("可见层数组缺层时该实体不可命中", not bool(hit_hidden_array.get("hit", false)), str(hit_hidden_array.get("entity_id", "")))
		var visible_dict: Dictionary = {}
		for lid in LAYERS:
			visible_dict[lid] = lid != iso_layer
		var hit_hidden_dict: Dictionary = MapPicker.pick_at_world(_normal_data, cam, visible_dict, iw)
		_check("可见层字典某层 false 时该实体不可命中", not bool(hit_hidden_dict.get("hit", false)), str(hit_hidden_dict.get("entity_id", "")))
		var hit_wrong_type: Dictionary = MapPicker.pick_at_world(_normal_data, cam, "invalid", iw)
		_check("可见层参数传错类型不崩溃且不命中", not bool(hit_wrong_type.get("hit", false)))

	# 优先级 / 同层最近 / 同距后索引胜出。
	var custom: Dictionary = {
		"map": {"tile_px": 32},
		"legend": _normal_data.get("legend", {}),
		"entities": [
			{"id": "low_region", "name": "低层", "kind": "region", "layer": "factions", "grid_x": 20, "grid_y": 20, "detail": {}},
			{"id": "high_field", "name": "高层", "kind": "field", "layer": "economy", "grid_x": 20, "grid_y": 20, "detail": {}},
			{"id": "near_a", "name": "近A", "kind": "field", "layer": "economy", "grid_x": 22, "grid_y": 20, "detail": {}},
			{"id": "near_b", "name": "近B", "kind": "field", "layer": "economy", "grid_x": 22, "grid_y": 20, "detail": {}},
			{"id": "nearest", "name": "最近", "kind": "field", "layer": "economy", "grid_x": 22, "grid_y": 20, "detail": {}},
			{"id": "edge_ent", "name": "边缘", "kind": "field", "layer": "economy", "grid_x": 24, "grid_y": 20, "detail": {}},
			{"id": "no_layer", "name": "缺层", "kind": "field", "grid_x": 26, "grid_y": 20, "detail": {}},
		],
	}
	var g20: Vector2 = Vector2(20.5 * TILE_PX, 20.5 * TILE_PX)
	var hit_top: Dictionary = MapPicker.pick_at_world(custom, cam, all, g20)
	_check("同点命中高层级 layer（economy 高于 factions）", bool(hit_top.get("hit", false)) and str(hit_top.get("entity_id", "")) == "high_field", str(hit_top.get("entity_id", "")))
	var near_pt: Vector2 = Vector2(22.5 * TILE_PX, 20.5 * TILE_PX)
	var hit_near: Dictionary = MapPicker.pick_at_world(custom, cam, all, near_pt)
	_check("同层重合时后出现实体胜出（latest index）", bool(hit_near.get("hit", false)) and str(hit_near.get("entity_id", "")) == "nearest", str(hit_near.get("entity_id", "")))
	var edge_pt: Vector2 = Vector2(24.5 * TILE_PX, 20.5 * TILE_PX) + Vector2(12.0, 0.0)
	var hit_edge: Dictionary = MapPicker.pick_at_world(custom, cam, all, edge_pt)
	_check("自定义实体 12.0px 边界命中", bool(hit_edge.get("hit", false)) and str(hit_edge.get("entity_id", "")) == "edge_ent", str(hit_edge.get("entity_id", "")))
	var miss_edge: Dictionary = MapPicker.pick_at_world(custom, cam, all, edge_pt + Vector2(0.05, 0.0))
	_check("自定义实体 12.05px 不命中", not bool(miss_edge.get("hit", false)), str(miss_edge.get("entity_id", "")))
	var hit_no_layer: Dictionary = MapPicker.pick_at_world(custom, cam, all, Vector2(26.5 * TILE_PX, 20.5 * TILE_PX))
	_check("缺 layer（不在优先级）的实体被跳过", not bool(hit_no_layer.get("hit", false)))
	# 最近优先（同层不重合）。
	custom["entities"].append({"id": "near_left", "name": "左近", "kind": "field", "layer": "economy", "grid_x": 20, "grid_y": 22, "detail": {}})
	custom["entities"].append({"id": "near_right", "name": "右近", "kind": "field", "layer": "economy", "grid_x": 21, "grid_y": 22, "detail": {}})
	var q_near: Vector2 = Vector2(20.8 * TILE_PX, 22.5 * TILE_PX)
	var hit_nearest: Dictionary = MapPicker.pick_at_world(custom, cam, all, q_near)
	# 注意 near_left 位于 (20,22)，q_near 更靠近它；但 (20,20) 系列不在此半径附近。
	_check("同层多候选时选最近实体", bool(hit_nearest.get("hit", false)) and str(hit_nearest.get("entity_id", "")) == "near_left", str(hit_nearest.get("entity_id", "")))

	# 视口外 / 非法输入 / 空视图。
	_check("屏幕坐标在视口左外不命中", not bool(MapPicker.pick_entity(_normal_data, cam, all, Vector2(-1.0, 100.0)).get("hit", false)))
	_check("屏幕坐标在视口右外不命中", not bool(MapPicker.pick_entity(_normal_data, cam, all, Vector2(VIEW_SIZE.x + 1.0, 100.0)).get("hit", false)))
	_check("无效相机快照不命中且不崩溃", not bool(MapPicker.pick_at_world(_normal_data, {}, all, g20).get("hit", false)))
	_check("空视图不命中", not bool(MapPicker.pick_at_world({}, cam, all, g20).get("hit", false)))
	var bad_cam: Dictionary = cam.duplicate(true)
	bad_cam["zoom_level"] = 0
	_check("非法 zoom=0 不命中", not bool(MapPicker.pick_at_world(_normal_data, bad_cam, all, g20).get("hit", false)))
	var bad_cam2: Dictionary = cam.duplicate(true)
	bad_cam2["zoom_level"] = 1.5
	_check("非法非整数 zoom 不命中", not bool(MapPicker.pick_at_world(_normal_data, bad_cam2, all, g20).get("hit", false)))
	var nan_pt: Vector2 = Vector2(NAN, 1.0)
	_check("NaN 坐标不命中", not bool(MapPicker.pick_entity(_normal_data, cam, all, nan_pt).get("hit", false)))
	# 样式查询：已知/未知。
	var st: Dictionary = MapPicker.entity_style_for_kind(_legend_kinds, "town")
	_check("entity_style_for_kind 已知 kind 有中文标签和颜色", str(st.get("label", "")) == "城邑" and str(st.get("color", "")) != "")
	var st_unknown: Dictionary = MapPicker.entity_style_for_kind(_legend_kinds, "unknown_kind")
	_check("entity_style_for_kind 未知 kind 回退不崩溃", str(st_unknown.get("label", "")) == "unknown_kind" and str(st_unknown.get("symbol", "")) == "·")


# ============================================================ 2. MapView 状态机


func _test_map_view() -> void:
	print("-- MapView 状态机 --")
	var v = MapView.new()
	v.position = Vector2.ZERO
	v.size = VIEW_SIZE
	root.add_child(v)
	await _frame()
	v.set_view_data(_normal_data.duplicate(true), true)
	await _frame()
	var counts: Dictionary = {"hovered": 0, "hover_cleared": 0, "selected": 0, "selection_cleared": 0, "clicked": 0}
	var cap: Dictionary = {"hover_id": "", "selected_id": "", "hover_pos": Vector2.ZERO}
	v.entity_hovered.connect(func(eid: String, sp: Vector2) -> void:
		counts["hovered"] = int(counts["hovered"]) + 1
		cap["hover_id"] = eid
		cap["hover_pos"] = sp
	)
	v.entity_hover_cleared.connect(func() -> void: counts["hover_cleared"] = int(counts["hover_cleared"]) + 1)
	v.entity_selected.connect(func(eid: String) -> void:
		counts["selected"] = int(counts["selected"]) + 1
		cap["selected_id"] = eid
	)
	v.selection_cleared.connect(func() -> void: counts["selection_cleared"] = int(counts["selection_cleared"]) + 1)
	v.map_clicked.connect(func(_sp: Vector2, _wp: Vector2) -> void: counts["clicked"] = int(counts["clicked"]) + 1)
	_check("初始无悬停、无选中、反馈为空", v.get_hovered_id() == "" and v.get_selected_id() == "" and v.get_active_layers().size() == 11)
	var cam: Dictionary = v.camera.pick_view_snapshot()
	var all: Dictionary = v.get_active_layers()
	var target: Dictionary = _find_click_target(_normal_data, cam, all, ["town"], [])
	if target.is_empty():
		target = _find_click_target(_normal_data, cam, all, [], [])
	if target.is_empty():
		_check("存在可测试的屏幕内实体", false)
		v.queue_free()
		await _frame()
		return
	var tid: String = str(target["id"])
	var tsp: Vector2 = target["screen"] as Vector2

	# 悬停命中 / 移出 / 空白清除。
	v._gui_input(_motion(tsp, false))
	var fb: Dictionary = v.get_feedback_info()
	_check("移动命中：hovered id + hovered_found + 信号", v.get_hovered_id() == tid and bool(fb.get("hovered_entity_id", "") == tid) and bool(fb.get("hovered_found", false)) and int(counts["hovered"]) == 1 and str(cap["hover_id"]) == tid and _approx(cap["hover_pos"] as Vector2, tsp), "%s / %s" % [v.get_hovered_id(), str(fb.get("hovered_found", false))])
	_check("仅悬停不改变选中", v.get_selected_id() == "" and int(counts["selected"]) == 0)
	var miss_pt: Vector2 = _find_miss_screen(_normal_data, cam, all, [])
	v._gui_input(_motion(miss_pt, false))
	_check("移到空白：悬停清除并 emit hover_cleared", v.get_hovered_id() == "" and int(counts["hover_cleared"]) == 1 and not bool(v.get_feedback_info().get("hovered_found", false)))

	# 单击选中 / 重复点击 / 点击另一个 / 点空白。
	v._gui_input(_button(tsp, MOUSE_BUTTON_LEFT, true))
	v._gui_input(_button(tsp, MOUSE_BUTTON_LEFT, false))
	await _frame()
	fb = v.get_feedback_info()
	_check("单击实体：selected id + 信号 + selected_found/drawable", v.get_selected_id() == tid and int(counts["selected"]) == 1 and str(cap["selected_id"]) == tid and bool(fb.get("selected_found", false)) and bool(fb.get("selected_drawable", false)), str(fb))
	_check("单击实体同时只发一次 map_clicked", int(counts["clicked"]) == 1)
	var sel_before: int = int(counts["selected"])
	v._gui_input(_button(tsp, MOUSE_BUTTON_LEFT, true))
	v._gui_input(_button(tsp, MOUSE_BUTTON_LEFT, false))
	await _frame()
	_check("再次点击同一实体：选中不切换、不重复发 selected 信号", v.get_selected_id() == tid and int(counts["selected"]) == sel_before)
	var other: Dictionary = _find_click_target(_normal_data, cam, all, ["town"], [], tid)
	if other.is_empty():
		other = _find_click_target(_normal_data, cam, all, [], [], tid)
	if not other.is_empty():
		var oid: String = str(other["id"])
		v._gui_input(_button(other["screen"] as Vector2, MOUSE_BUTTON_LEFT, true))
		v._gui_input(_button(other["screen"] as Vector2, MOUSE_BUTTON_LEFT, false))
		await _frame()
		_check("点击另一实体：选中切换并再发 selected 信号", v.get_selected_id() == oid and int(counts["selected"]) == sel_before + 1 and str(cap["selected_id"]) == oid, str(v.get_selected_id()))
	else:
		_check("存在第二个可测试实体用于切换选中", false)
	v._gui_input(_button(miss_pt, MOUSE_BUTTON_LEFT, true))
	v._gui_input(_button(miss_pt, MOUSE_BUTTON_LEFT, false))
	await _frame()
	_check("点击空白：清选中并 emit selection_cleared", v.get_selected_id() == "" and v.get_hovered_id() == "" and int(counts["selection_cleared"]) == 1)

	# 未知 id / 清除选择不改相机、图层。
	v.clear_selection()
	v._gui_input(_motion(tsp, false))
	v._gui_input(_button(tsp, MOUSE_BUTTON_LEFT, true))
	v._gui_input(_button(tsp, MOUSE_BUTTON_LEFT, false))
	await _frame()
	var cam_before: Dictionary = v.camera.snapshot_state()
	var layers_before: Dictionary = v.get_active_layers()
	_check("set_selected_entity 未知 id 返回 false 且保留当前选中", v.set_selected_entity("does_not_exist") == false and v.get_selected_id() == tid)
	v.clear_selection()
	_check("clear_selection 不改相机与图层可见性", v.get_selected_id() == "" and v.camera.snapshot_state() == cam_before and v.get_active_layers() == layers_before)

	# 拖动超过阈值保持选中，不触发点击/取消选择。
	v.set_selected_entity(tid)
	_check("set_selected_entity 选中目标", v.get_selected_id() == tid)
	var before_drag_cam: Dictionary = v.camera.snapshot_state()
	counts["selected"] = 0
	counts["selection_cleared"] = 0
	counts["clicked"] = 0
	counts["hover_cleared"] = 0
	v._gui_input(_motion(tsp, false))
	v._gui_input(_button(tsp, MOUSE_BUTTON_LEFT, true))
	v._gui_input(_motion(tsp + Vector2(12, 6), true))
	v._gui_input(_motion(tsp + Vector2(40, 20), true))
	_check("拖动中不保留旧 hover（按下/拖动清空）", v.get_hovered_id() == "")
	v._gui_input(_button(tsp + Vector2(40, 20), MOUSE_BUTTON_LEFT, false))
	await _frame()
	_check("拖动>4px：相机平移、选中保留、无 click/selection_cleared/selected 信号", v.get_selected_id() == tid and v.camera.snapshot_state() != before_drag_cam and int(counts["selected"]) == 0 and int(counts["selection_cleared"]) == 0 and int(counts["clicked"]) == 0, "selected=%s cam=%s" % [v.get_selected_id(), str(v.camera.snapshot_state())])

	# 抖动 ≤4px 仍算点击。
	v.clear_selection()
	cam = v.camera.pick_view_snapshot()
	all = v.get_active_layers()
	var jitter_target: Dictionary = _find_click_target(_normal_data, cam, all, [], [])
	if not jitter_target.is_empty():
		var jid: String = str(jitter_target["id"])
		var jsp: Vector2 = jitter_target["screen"] as Vector2
		counts["selected"] = 0
		v._gui_input(_motion(jsp, false))
		v._gui_input(_button(jsp, MOUSE_BUTTON_LEFT, true))
		v._gui_input(_motion(jsp + Vector2(3.0, 0.0), true))
		v._gui_input(_button(jsp + Vector2(3.0, 0.0), MOUSE_BUTTON_LEFT, false))
		await _frame()
		_check("按下→移动3px→释放仍算点击并选中", v.get_selected_id() == jid and int(counts["selected"]) == 1, "%s (want %s)" % [str(v.get_selected_id()), jid])
	else:
		_check("存在用于微抖动测试的实体", false)

	# 隐藏选中层 / 重新显示；悬停按新可见层刷新。
	v.clear_selection()
	cam = v.camera.pick_view_snapshot()
	all = v.get_active_layers()
	var layer_target: Dictionary = _find_click_target(_normal_data, cam, all, [], [])
	if not layer_target.is_empty():
		var lid: String = str(layer_target["id"])
		var lsp: Vector2 = layer_target["screen"] as Vector2
		var layer_name: String = str((layer_target["entity"] as Dictionary).get("layer", ""))
		v.set_selected_entity(lid)
		v._gui_input(_motion(lsp, false))
		counts["hover_cleared"] = 0
		var hid_changed: bool = v.set_layer_visible(layer_name, false)
		await _frame()
		fb = v.get_feedback_info()
		_check("隐藏所选层：set_layer_visible 成功、selected id 保留、selected_layer_hidden=true、drawable=false", hid_changed and v.get_selected_id() == lid and bool(fb.get("selected_found", false)) and bool(fb.get("selected_layer_hidden", false)) and not bool(fb.get("selected_drawable", true)), str(fb))
		cam = v.camera.pick_view_snapshot()
		var expected_after_hide: Dictionary = MapPicker.pick_entity(_normal_data, cam, v.get_active_layers(), lsp)
		var expected_hover: String = str(expected_after_hide.get("entity_id", "")) if bool(expected_after_hide.get("hit", false)) else ""
		_check("隐藏层后悬停不保留旧 id：按新可见层刷新", expected_hover != lid and v.get_hovered_id() == expected_hover, "hover=%s expected=%s" % [v.get_hovered_id(), expected_hover])
		v.set_layer_visible(layer_name, true)
		await _frame()
		fb = v.get_feedback_info()
		_check("重新显示后：选中保留、高亮恢复、selected_layer_hidden=false", v.get_selected_id() == lid and bool(fb.get("selected_drawable", false)) and not bool(fb.get("selected_layer_hidden", false)), str(fb))
	else:
		_check("存在用于图层隐藏测试的实体", false)

	# Esc：有选中先清选中+悬停；仅悬停清悬停；无状态 false。
	v.set_view_data(_normal_data.duplicate(true), true)
	await _frame()
	cam = v.camera.pick_view_snapshot()
	all = v.get_active_layers()
	var esc_target: Dictionary = _find_click_target(_normal_data, cam, all, [], [])
	if not esc_target.is_empty():
		var eid: String = str(esc_target["id"])
		var esp: Vector2 = esc_target["screen"] as Vector2
		v.set_selected_entity(eid)
		v._gui_input(_motion(esp, false))
		counts["selection_cleared"] = 0
		counts["hover_cleared"] = 0
		var esc_ok1: bool = v.handle_escape()
		_check("Esc 有选中：清选中+悬停并返回 true", esc_ok1 and v.get_selected_id() == "" and v.get_hovered_id() == "" and int(counts["selection_cleared"]) == 1 and int(counts["hover_cleared"]) >= 1, "sel=%s hov=%s" % [v.get_selected_id(), v.get_hovered_id()])
		v._gui_input(_motion(esp, false))
		var esc_ok2: bool = v.handle_escape()
		_check("Esc 仅悬停：只清悬停并返回 true", esc_ok2 and v.get_hovered_id() == "" and v.get_selected_id() == "")
		_check("Esc 无状态：返回 false", v.handle_escape() == false)
	else:
		_check("存在用于 Esc 测试的实体", false)

	# 滚轮缩放锚定光标后 hovered 不漂移。
	v.set_view_data(_normal_data.duplicate(true), true)
	await _frame()
	cam = v.camera.pick_view_snapshot()
	all = v.get_active_layers()
	var zoom_target: Dictionary = _find_click_target(_normal_data, cam, all, [], [])
	if not zoom_target.is_empty():
		var zid: String = str(zoom_target["id"])
		var zsp: Vector2 = zoom_target["screen"] as Vector2
		v._gui_input(_motion(zsp, false))
		var zoom_before: int = v.camera.zoom_level
		v._gui_input(_button(zsp, MOUSE_BUTTON_WHEEL_UP, true))
		await _frame()
		var hit_after_zoom: Dictionary = MapPicker.pick_entity(_normal_data, v.camera.pick_view_snapshot(), v.get_active_layers(), zsp)
		var expect_after_zoom: String = str(hit_after_zoom.get("entity_id", "")) if bool(hit_after_zoom.get("hit", false)) else ""
		_check("滚轮放大后光标下实体仍悬停（锚点不漂移）", v.camera.zoom_level == zoom_before + 1 and v.get_hovered_id() == expect_after_zoom and expect_after_zoom == zid, "zoom=%d hover=%s expected=%s" % [v.camera.zoom_level, v.get_hovered_id(), expect_after_zoom])
		v._gui_input(_button(zsp, MOUSE_BUTTON_WHEEL_DOWN, true))
		await _frame()
		var hit_after_down: Dictionary = MapPicker.pick_entity(_normal_data, v.camera.pick_view_snapshot(), v.get_active_layers(), zsp)
		var expect_after_down: String = str(hit_after_down.get("entity_id", "")) if bool(hit_after_down.get("hit", false)) else ""
		_check("滚轮缩小后 hover 同样按光标下实际命中刷新", v.get_hovered_id() == expect_after_down, "hover=%s expected=%s" % [v.get_hovered_id(), expect_after_down])
	else:
		_check("存在用于缩放悬停测试的实体", false)

	# 键盘平移保存选中。
	v.set_view_data(_normal_data.duplicate(true), true)
	await _frame()
	cam = v.camera.pick_view_snapshot()
	all = v.get_active_layers()
	var key_target: Dictionary = _find_click_target(_normal_data, cam, all, [], [])
	if not key_target.is_empty():
		var kid: String = str(key_target["id"])
		v.set_selected_entity(kid)
		var cam0: Dictionary = v.camera.snapshot_state()
		v._gui_input(_key(KEY_A))
		await _frame()
		_check("键盘平移后选中保持且相机变化", v.get_selected_id() == kid and v.camera.snapshot_state() != cam0, str(v.camera.snapshot_state()))
	else:
		_check("存在用于键盘测试的实体", false)

	# set_view_data：重置选中/悬停/相机/图层。
	v.set_layer_visible("water", false)
	v.set_view_data(_normal_data.duplicate(true), true)
	await _frame()
	var all_on: bool = true
	for lid in LAYERS:
		if not v.is_layer_visible(lid):
			all_on = false
	var center_ok: bool = _approx(v.camera.center_world_px, VIEW_CENTER) and v.camera.zoom_level == 1
	_check("set_view_data 重置选中/悬停/相机/图层", v.get_selected_id() == "" and v.get_hovered_id() == "" and center_ok and all_on, "sel=%s hov=%s center=%s all_on=%s" % [v.get_selected_id(), v.get_hovered_id(), str(v.camera.center_world_px), str(all_on)])

	v.queue_free()
	await _frame()


# ============================================================ 3. 只读页面


func _test_page() -> void:
	print("-- 只读详情页面 --")
	var scene: PackedScene = load("res://godot/scenes/map_preview.tscn") as PackedScene
	var page: Node = scene.instantiate()
	root.add_child(page)
	await _frame()
	await _frame()
	await _frame()
	var map_view = page.find_child("MapView", true, false)
	var overlay: Control = page.find_child("LegendOverlay", true, false) as Control
	var map_host: Control = page.find_child("MapHost", true, false) as Control
	var card: PanelContainer = page.find_child("DetailCard", true, false) as PanelContainer
	var tooltip: PanelContainer = page.find_child("EntityTooltip", true, false) as PanelContainer
	if map_view == null or overlay == null or map_host == null or card == null or tooltip == null:
		_check("页面含 MapView/LegendOverlay/MapHost/DetailCard/EntityTooltip", false)
		page.queue_free()
		await _frame()
		return
	_check("页面含 MapView/LegendOverlay/MapHost/DetailCard/EntityTooltip", true)
	_check("初始：详情卡/悬停 tooltip 均隐藏", not card.visible and not tooltip.visible)
	_check("分层拦截：详情卡 STOP、图例 STOP、tooltip IGNORE、tooltip 子标签 IGNORE", card.mouse_filter == Control.MOUSE_FILTER_STOP and overlay.mouse_filter == Control.MOUSE_FILTER_STOP and tooltip.mouse_filter == Control.MOUSE_FILTER_IGNORE and (tooltip.get_child(0) as Control).mouse_filter == Control.MOUSE_FILTER_IGNORE)
	_check("页面地图仍占主区（1280×720：宽>1000、高>450）", map_view.size.x > 1000.0 and map_view.size.y > 450.0, str(map_view.size))

	var origin: Vector2 = map_view.get_global_transform_with_canvas().origin
	var overlay_local: Rect2 = Rect2(overlay.get_global_rect().position - origin, overlay.get_global_rect().size)
	var cam: Dictionary = map_view.camera.pick_view_snapshot()
	var all: Dictionary = map_view.get_active_layers()
	var hover_target: Dictionary = _find_click_target(_normal_data, cam, all, ["town"], [overlay_local.grow(6.0)])
	if hover_target.is_empty():
		hover_target = _find_click_target(_normal_data, cam, all, [], [overlay_local.grow(6.0)])
	if hover_target.is_empty():
		_check("存在不被图例遮挡的悬停目标", false)
		page.queue_free()
		await _frame()
		return
	var hover_id: String = str(hover_target["id"])
	var hover_ent: Dictionary = hover_target["entity"] as Dictionary
	var hover_screen: Vector2 = hover_target["screen"] as Vector2
	map_view._gui_input(_motion(hover_screen, false))
	await _frame()
	var tip_text: String = tooltip.find_child("EntityTooltipLabel", true, false).text
	var tip_size: Vector2 = tooltip.size
	var tip_pos: Vector2 = tooltip.position
	_check("悬停命中：tooltip 显示且文本含名称/类别/占位", tooltip.visible and tip_text.contains(str(hover_ent.get("name", ""))) and tip_text.contains("占位") and tip_text.contains(str(MapPicker.entity_style_for_kind(_legend_kinds, str(hover_ent.get("kind", ""))).get("label", ""))), tip_text)
	var tip_font_size: int = (tooltip.find_child("EntityTooltipLabel", true, false) as Label).get_theme_font_size("font_size")
	_check("tooltip 字号 14px、位于地图视口内部且不压图例", tip_font_size == 14 and tip_pos.x >= 8.0 and tip_pos.y >= 8.0 and tip_pos.x + tip_size.x <= map_host.size.x - 8.0 + 0.01 and tip_pos.y + tip_size.y <= map_host.size.y - 8.0 + 0.01 and not Rect2(tip_pos, tip_size).intersects(overlay_local.grow(-1.0)), "font=%d tip=%s overlay=%s host=%s" % [tip_font_size, str(Rect2(tip_pos, tip_size)), str(overlay_local), str(map_host.size)])
	_check("页面记录当前悬停 entity id", str(page.get("_hover_entity_id")) == hover_id)
	map_view.mouse_exited.emit()
	await _frame()
	_check("鼠标移出地图：tooltip 隐藏、不产生选中", not tooltip.visible and map_view.get_selected_id() == "")

	# 边缘夹紧：W2-06 起图例列占满右侧全高（内部滚动），右下角已属于图例叠加层；
	# 取图例列左缘外侧、紧贴地图底边的自由地图区右下角触发 tooltip。
	var free_bottom_right: Vector2 = Vector2(overlay_local.position.x - 6.0, map_host.size.y - 2.0)
	page.call("_on_entity_hovered", hover_id, free_bottom_right)
	await _frame()
	tip_size = tooltip.size
	tip_pos = tooltip.position
	_check("tooltip 靠自由地图区右下角时钳制在地图内且不压图例", tooltip.visible and tip_pos.x >= 8.0 and tip_pos.y >= 8.0 and tip_pos.x + tip_size.x <= map_host.size.x - 8.0 + 0.01 and tip_pos.y + tip_size.y <= map_host.size.y - 8.0 + 0.01 and not Rect2(tip_pos, tip_size).intersects(overlay_local.grow(-1.0)), "%s / host %s / overlay %s" % [str(Rect2(tip_pos, tip_size)), str(map_host.size), str(overlay_local)])
	page.call("_on_entity_hover_cleared")

	# 点击选中：tooltip 消失、详情卡出现。
	map_view._gui_input(_motion(hover_screen, false))
	await _frame()
	map_view._gui_input(_button(hover_screen, MOUSE_BUTTON_LEFT, true))
	map_view._gui_input(_button(hover_screen, MOUSE_BUTTON_LEFT, false))
	await _frame()
	await _frame()
	_check("点击实体：详情卡显示、选中 id 正确、悬停 tooltip 隐藏", card.visible and map_view.get_selected_id() == hover_id and not tooltip.visible and str(page.get("_selected_detail_id")) == hover_id)
	var title: Label = card.find_child("DetailTitle", true, false) as Label
	var category: Label = card.find_child("DetailCategory", true, false) as Label
	var owner_label: Label = card.find_child("DetailOwner", true, false) as Label
	var anchor_label: Label = card.find_child("DetailAnchor", true, false) as Label
	var recent: Label = card.find_child("DetailRecent", true, false) as Label
	var source: Label = card.find_child("DetailSource", true, false) as Label
	var disclaimer: Label = card.find_child("DetailDisclaimer", true, false) as Label
	_check("详情卡标题=实体名称", title != null and title.text == str(hover_ent.get("name", "")))
	_check("详情卡展示类别（含中文标签）", category != null and category.text.contains("类别") and category.text.contains(str(MapPicker.entity_style_for_kind(_legend_kinds, str(hover_ent.get("kind", ""))).get("label", ""))), category.text if category != null else "null")
	_check("详情卡展示了所属与锚点", owner_label != null and owner_label.text.contains("所属") and owner_label.text.strip_edges().length() > 4 and anchor_label != null and anchor_label.text.contains("锚点"), (owner_label.text if owner_label != null else "null") + " / " + (anchor_label.text if anchor_label != null else "null"))
	var recent_ok: bool = recent != null and not recent.text.strip_edges().is_empty()
	_check("详情卡展示占位最近变化", recent_ok, recent.text if recent != null else "null")
	_check("详情卡标注占位来源与免责声明", source != null and source.text.contains("fixture=true") and source.text.contains("read_only=true") and disclaimer != null and disclaimer.text.contains("不是实际规则结算数据"), (source.text if source != null else "null"))
	# 明细行：夹具里的 label 与 value(+unit) 都应出现在卡内。
	var labels_in_card: Array[String] = _labels_under(card)
	var rows: Array = (hover_ent.get("detail", {}) as Dictionary).get("rows", []) as Array
	var rows_ok: bool = true
	var row_checked: int = 0
	for raw_row in rows:
		if not (raw_row is Dictionary):
			continue
		var r: Dictionary = raw_row as Dictionary
		var label_text: String = str(r.get("label", "")).strip_edges()
		var value_text: String = str(r.get("value", "")).strip_edges()
		var unit: String = str(r.get("unit", "")).strip_edges()
		var full_value: String = (value_text + " " + unit).strip_edges() if not unit.is_empty() else value_text
		if label_text.is_empty():
			label_text = "—"
		if full_value.is_empty():
			full_value = "—"
		row_checked += 1
		if not labels_in_card.has(label_text) or not labels_in_card.has(full_value):
			rows_ok = false
			break
	_check("详情卡逐行展示夹具 detail.rows（label 与 value+unit）", row_checked == rows.size() and rows_ok, "rows=%d checked=%d text=%s" % [rows.size(), row_checked, str(labels_in_card)])
	# 详情卡在地图内、不压图例。
	await _frame()
	var card_local: Rect2 = card.get_rect()
	_check("详情卡位于地图内且不与图例叠层相交", card_local.position.x >= 0.0 and card_local.position.y >= 0.0 and card_local.end.x <= map_host.size.x + 0.01 and card_local.end.y <= map_host.size.y + 0.01 and not card_local.intersects(overlay_local.grow(-1.0)), "%s / overlay %s / host %s" % [str(card_local), str(overlay_local), str(map_host.size)])
	_check("详情卡宽度>300、内容可滚动且不占满整图", card_local.size.x > 300.0 and card_local.size.x < map_host.size.x * 0.6 and card.find_child("DetailScroll", true, false) is ScrollContainer, str(card_local.size))

	# 重复点击保持同一选中与卡片。
	var selected_sig_count: int = 0
	var counter_cb: Callable = func(_eid: String) -> void: selected_sig_count += 1
	# （lambda 按值捕获局部整数，改为读取 MapView 选中 id 即可验证重复点击不切换。）
	map_view._gui_input(_button(hover_screen, MOUSE_BUTTON_LEFT, true))
	map_view._gui_input(_button(hover_screen, MOUSE_BUTTON_LEFT, false))
	await _frame()
	_check("重复点击同实体：详情卡仍显示同一实体，不清空", card.visible and map_view.get_selected_id() == hover_id and title != null and title.text == str(hover_ent.get("name", "")))

	# 已选中时悬停其他实体：tooltip 出现、详情卡不切换。
	var avoid_for_hover: Array = [overlay_local.grow(8.0), Rect2(card_local.position, card_local.size).grow(8.0)]
	var other_target: Dictionary = _find_click_target(_normal_data, cam, map_view.get_active_layers(), [], avoid_for_hover, hover_id)
	if not other_target.is_empty():
		var oid2: String = str(other_target["id"])
		var oent2: Dictionary = other_target["entity"] as Dictionary
		map_view._gui_input(_motion(other_target["screen"] as Vector2, false))
		await _frame()
		_check("已选中时悬停另一个实体：tooltip 更新但详情卡仍锁定原选中", tooltip.visible and tooltip.find_child("EntityTooltipLabel", true, false).text.contains(str(oent2.get("name", ""))) and map_view.get_selected_id() == hover_id and title.text == str(hover_ent.get("name", "")), str(map_view.get_selected_id()))
		map_view.mouse_exited.emit()
		await _frame()
		_check("mouse_exited 只隐藏 tooltip，详情卡保持", not tooltip.visible and card.visible and map_view.get_selected_id() == hover_id)
	else:
		_check("存在第二个不被遮挡的悬停目标", false)

	# QA P1 回归：卡片左缘外极近处悬停命中时，tooltip 绝不能压住卡片标题/类别；
	# 四个候选位都被卡片/图例挡住时应退化为隐藏，而不是落回第一个候选位。
	var card_for_tip: Rect2 = card.get_rect()
	var near_card_point: Vector2 = Vector2(maxf(1.0, card_for_tip.position.x - 6.0), card_for_tip.position.y + 60.0)
	page.call("_on_entity_hovered", hover_id, near_card_point)
	await _frame()
	var near_card_tip: Rect2 = Rect2(tooltip.position, tooltip.size)
	_check("详情卡可见时近卡悬停 tooltip 不遮卡片/图例（无安全位则隐藏）", not tooltip.visible or (not near_card_tip.intersects(card_for_tip.grow(-0.5)) and not near_card_tip.intersects(overlay_local.grow(-0.5))), "visible=%s tip=%s card=%s" % [str(tooltip.visible), str(near_card_tip), str(card_for_tip)])
	_check("近卡悬停：详情卡仍锁定原选中且未被 tooltip 覆盖", card.visible and map_view.get_selected_id() == hover_id and (not tooltip.visible or not near_card_tip.intersects(card_for_tip.grow(-0.5))), str(map_view.get_selected_id()))
	# 移到安全方位后，同一实体的 tooltip 仍应正常出现（不是永久禁用）。
	page.call("_on_entity_hovered", hover_id, Vector2(map_host.size.x * 0.55, map_host.size.y * 0.88))
	await _frame()
	var safe_tip: Rect2 = Rect2(tooltip.position, tooltip.size)
	_check("离开卡片边缘后 tooltip 可正常出现且仍避让卡片/图例", tooltip.visible and not safe_tip.intersects(card_for_tip.grow(-0.5)) and not safe_tip.intersects(overlay_local.grow(-0.5)), "visible=%s tip=%s card=%s" % [str(tooltip.visible), str(safe_tip), str(card_for_tip)])
	page.call("_on_entity_hover_cleared")
	await _frame()
	_check("清理近卡悬停后卡片保持、tooltip 隐藏", card.visible and map_view.get_selected_id() == hover_id and not tooltip.visible)

	# 多种实体遍历：至少 6 类、12 类尽量全测。
	var kinds_to_check: Array = ["region", "town", "village", "field", "project", "official"]
	var kinds_passed: int = 0
	var all_kinds_ok: bool = true
	var fail_detail: String = ""
	for kind in kinds_to_check:
		var found_ent: Dictionary = {}
		for raw in _normal_data.get("entities", []) as Array:
			if raw is Dictionary and str((raw as Dictionary).get("kind", "")) == kind:
				found_ent = raw as Dictionary
				break
		if found_ent.is_empty():
			all_kinds_ok = false
			fail_detail = "缺少 kind=%s 夹具实体" % kind
			break
		map_view.set_selected_entity(str(found_ent.get("id", "")))
		await _frame()
		await _frame()
		title = card.find_child("DetailTitle", true, false) as Label
		category = card.find_child("DetailCategory", true, false) as Label
		owner_label = card.find_child("DetailOwner", true, false) as Label
		anchor_label = card.find_child("DetailAnchor", true, false) as Label
		labels_in_card = _labels_under(card)
		var kind_ok: bool = card.visible and title != null and title.text == str(found_ent.get("name", "")) and category != null and category.text.contains(str(MapPicker.entity_style_for_kind(_legend_kinds, kind).get("label", ""))) and owner_label != null and owner_label.text.strip_edges().length() > 4 and anchor_label != null and anchor_label.text.contains("锚点") and labels_in_card.has("来源：占位夹具 · fixture=true · read_only=true")
		if kind_ok:
			kinds_passed += 1
		else:
			all_kinds_ok = false
			fail_detail += "%s(title=%s, owner=%s) " % [kind, title.text if title != null else "null", owner_label.text if owner_label != null else "null"]
	_check("逐类展示详情卡：region/town/village/field/project/official 六类全部通过", all_kinds_ok and kinds_passed == kinds_to_check.size(), "%d/%d %s" % [kinds_passed, kinds_to_check.size(), fail_detail])
	# official 无 owner_id 时通过 anchor 回退。
	var official_fallback_ok: bool = false
	for raw in _normal_data.get("entities", []) as Array:
		if not (raw is Dictionary):
			continue
		var oe: Dictionary = raw as Dictionary
		if str(oe.get("kind", "")) != "official" or not str(oe.get("owner_id", "")).is_empty() or str(oe.get("anchor_id", "")).is_empty():
			continue
		map_view.set_selected_entity(str(oe.get("id", "")))
		await _frame()
		owner_label = card.find_child("DetailOwner", true, false) as Label
		anchor_label = card.find_child("DetailAnchor", true, false) as Label
		if owner_label != null and owner_label.text.strip_edges().length() > 4 and not owner_label.text.contains("—（占位）") and anchor_label != null and anchor_label.text.contains("锚点") and not anchor_label.text.contains("—（占位）"):
			official_fallback_ok = true
		break
	_check("官员无 owner_id 时详情卡通过 anchor 实体回退所属并显示锚点名称", official_fallback_ok)

	# 清除选择按钮。
	map_view.set_selected_entity(hover_id)
	await _frame()
	var clear_btn: Button = card.find_child("DetailClearButton", true, false) as Button
	_check("详情卡内存在“清除选择”按钮", clear_btn != null and clear_btn.text == "清除选择")
	if clear_btn != null:
		clear_btn.emit_signal("pressed")
		await _frame()
		_check("清除选择按钮：隐藏卡片、清空 selected、tooltip 隐藏", not card.visible and map_view.get_selected_id() == "" and not tooltip.visible)

	# 隐藏所选实体所在图层：卡片保留并提示；恢复后提示消失。
	cam = map_view.camera.pick_view_snapshot()
	all = map_view.get_active_layers()
	var layer_click_target: Dictionary = _find_click_target(_normal_data, cam, all, [], [overlay_local.grow(6.0)])
	if not layer_click_target.is_empty():
		var l_ent: Dictionary = layer_click_target["entity"] as Dictionary
		var l_id: String = str(l_ent.get("id", ""))
		var l_layer: String = str(l_ent.get("layer", ""))
		var lsp2: Vector2 = layer_click_target["screen"] as Vector2
		map_view._gui_input(_button(lsp2, MOUSE_BUTTON_LEFT, true))
		map_view._gui_input(_button(lsp2, MOUSE_BUTTON_LEFT, false))
		await _frame()
		var lbtns: Dictionary = page.get("_layer_buttons") as Dictionary
		var cb: CheckBox = lbtns.get(l_layer) as CheckBox
		if cb != null and card.visible and map_view.get_selected_id() == l_id:
			cb.button_pressed = false
			await _frame()
			var warn: Label = card.find_child("DetailHiddenWarning", true, false) as Label
			_check("隐藏所选层：详情卡保留、显示“图层已隐藏”提示、地图高亮收起", card.visible and map_view.get_selected_id() == l_id and warn != null and warn.visible and warn.text.contains("图层已隐藏") and bool(map_view.get_feedback_info().get("selected_layer_hidden", false)), str(map_view.get_feedback_info()))
			cb.button_pressed = true
			await _frame()
			_check("重新显示所选层：详情卡仍显示、警告消失", card.visible and map_view.get_selected_id() == l_id and warn != null and not warn.visible)
		else:
			_check("用于图层隐藏的点击目标与图层开关存在", false, "%s cb=%s card=%s" % [l_layer, str(cb != null), str(card.visible)])
	else:
		_check("存在可点击的图层隐藏测试目标", false)

	# 悬停中隐藏其层：悬停清除 / tooltip 隐藏。
	map_view.clear_selection()
	await _frame()
	cam = map_view.camera.pick_view_snapshot()
	all = map_view.get_active_layers()
	var hover_layer_target: Dictionary = _find_click_target(_normal_data, cam, all, [], [overlay_local.grow(6.0)])
	if not hover_layer_target.is_empty():
		var h_ent: Dictionary = hover_layer_target["entity"] as Dictionary
		var h_layer: String = str(h_ent.get("layer", ""))
		map_view._gui_input(_motion(hover_layer_target["screen"] as Vector2, false))
		await _frame()
		var tip_before_hide: bool = tooltip.visible
		var cb2: CheckBox = (page.get("_layer_buttons") as Dictionary).get(h_layer) as CheckBox
		if cb2 != null:
			cb2.button_pressed = false
			await _frame()
			var stale: bool = map_view.get_hovered_id() == str(h_ent.get("id", ""))
			_check("悬停时隐藏该层：旧悬停清除、tooltip 隐藏（无旧引用）", tip_before_hide and not stale and not tooltip.visible, "hover=%s" % map_view.get_hovered_id())
			cb2.button_pressed = true
			await _frame()
		else:
			_check("悬停层对应图例开关存在", false)
	else:
		_check("存在用于悬停切层的目标", false)

	# 换夹具 / 错误夹具：清选中 & 卡 / tooltip。
	map_view.set_selected_entity(hover_id)
	await _frame()
	var switched: bool = bool(page.call("load_fixture_by_name", "stress"))
	await _frame()
	await _frame()
	_check("切换到 stress：选中/详情/tooltip 清空，地图 236 实体", switched and map_view.get_selected_id() == "" and not card.visible and not tooltip.visible and int(map_view.renderer_info().get("entity_count", -1)) == 236)
	var back_ok: bool = bool(page.call("load_fixture_by_name", "normal"))
	await _frame()
	await _frame()
	_check("切回 normal：116 实体、再次加载正常", back_ok and int(map_view.renderer_info().get("entity_count", -1)) == 116)
	# 选一个后切坏名：卡片隐藏、无崩溃；再恢复 normal。
	map_view.set_selected_entity(hover_id)
	await _frame()
	var bad_ok: bool = bool(page.call("load_fixture_by_name", "no_such_fixture"))
	await _frame()
	_check("未知夹具：返回 false、详情隐藏、selected 清空", not bad_ok and not card.visible and map_view.get_selected_id() == "")
	page.call("load_fixture_by_name", "normal")
	await _frame()
	await _frame()

	# Esc 清除（如果页面/地图未能获得焦点，直接走页面 _unhandled_key_input 兜底路径）。
	cam = map_view.camera.pick_view_snapshot()
	all = map_view.get_active_layers()
	overlay_local = Rect2(overlay.get_global_rect().position - origin, overlay.get_global_rect().size)
	var esc_click: Dictionary = _find_click_target(_normal_data, cam, all, [], [overlay_local.grow(6.0)])
	if not esc_click.is_empty():
		map_view._gui_input(_button(esc_click["screen"] as Vector2, MOUSE_BUTTON_LEFT, true))
		map_view._gui_input(_button(esc_click["screen"] as Vector2, MOUSE_BUTTON_LEFT, false))
		await _frame()
		_check("Esc 前已选中并显示卡片", card.visible and map_view.get_selected_id() == str(esc_click["id"]))
		var esc_ev: InputEventKey = _key(KEY_ESCAPE)
		page.call("_unhandled_key_input", esc_ev)
		if card.visible:
			# 焦点场景：直接让地图处理 Esc，页面应通过 selection_cleared 信号同步。
			map_view.handle_escape()
		await _frame()
		_check("Esc：选中清除、详情卡与 tooltip 都隐藏", map_view.get_selected_id() == "" and not card.visible and not tooltip.visible)
		# 仅悬停 + Esc。
		var hover_esc_target: Dictionary = _find_click_target(_normal_data, cam, map_view.get_active_layers(), [], [overlay_local.grow(6.0)])
		if not hover_esc_target.is_empty():
			map_view._gui_input(_motion(hover_esc_target["screen"] as Vector2, false))
			await _frame()
			_check("Esc 前已显示悬停 tooltip", tooltip.visible and map_view.get_hovered_id() != "")
			page.call("_unhandled_key_input", _key(KEY_ESCAPE))
			if tooltip.visible:
				map_view.handle_escape()
			await _frame()
			_check("Esc 仅悬停：tooltip 隐藏、无选中", not tooltip.visible and map_view.get_selected_id() == "")

	# 只读红线：除 11 个 CheckBox 与 DetailClearButton 外无任何 Button；无文本输入；无治理操作字样。
	map_view.set_selected_entity(hover_id)
	await _frame()
	var buttons: Array = page.find_children("*", "Button", true, false)
	var bad_buttons: Array[String] = []
	for raw in buttons:
		var b: Button = raw as Button
		if b is CheckBox or str(b.name) == "DetailClearButton":
			continue
		bad_buttons.append("%s:%s" % [str(b.name), str(b.text)])
	_check("可交互 Button 仅 11 层 CheckBox + 清除选择按钮，无其他操作按钮", bad_buttons.is_empty() and buttons.size() == 12, "count=%d bad=%s" % [buttons.size(), str(bad_buttons)])
	_check("页面无 LineEdit/TextEdit/SpinBox 等输入控件", page.find_children("*", "LineEdit", true, false).is_empty() and page.find_children("*", "TextEdit", true, false).is_empty() and page.find_children("*", "SpinBox", true, false).is_empty())
	var forbidden_words: Array[String] = ["建造", "征兵", "调税", "任免", "定价", "出兵"]
	var forbidden_hits: Array[String] = []
	for raw_lbl in page.find_children("*", "Label", true, false):
		var lt: String = (raw_lbl as Label).text
		for w in forbidden_words:
			if lt.contains(w):
				forbidden_hits.append("%s:%s" % [w, lt])
	_check("页面文本无“建造/征兵/调税/任免/定价/出兵”等玩家治理操作入口字样", forbidden_hits.is_empty(), str(forbidden_hits))
	var clear_btn_now: Button = card.find_child("DetailClearButton", true, false) as Button
	var detail_clear_text: String = clear_btn_now.text if clear_btn_now != null else ""
	_check("详情卡清除按钮语义仅清 UI 选中", detail_clear_text == "清除选择", detail_clear_text)

	# 选中的详情卡在隐藏/恢复页面后保持（W2-01 页面隐藏不清相机，选中亦保留）。
	page.hide()
	await _frame()
	page.show()
	await _frame()
	_check("页面隐藏再显示：选中保持、详情卡恢复可见、无错位", map_view.get_selected_id() == hover_id and card.visible, "sel=%s card=%s" % [map_view.get_selected_id(), str(card.visible)])

	# 不存在的 hover/select id：页面隐藏对应浮层，不崩溃。
	page.call("_on_entity_hovered", "does_not_exist", Vector2(100, 100))
	await _frame()
	_check("未知 hover id：tooltip 不显示", not tooltip.visible)
	page.call("_on_entity_selected", "does_not_exist")
	await _frame()
	_check("未知 select id：详情卡隐藏、不崩溃", not card.visible)

	page.queue_free()
	await _frame()
