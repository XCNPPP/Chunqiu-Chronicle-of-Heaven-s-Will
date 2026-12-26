extends Control
## 2D 地图视口（W2-01 相机/输入 + W2-02 只读图层 + W2-03 拾取/选中状态机）。
## 只发 UI 坐标/只读实体 id 信号；不触碰规则写接口、存档或网络；不改夹具/规则状态。
## W2-03 命中只用于本地高亮与只读详情卡，绝不成为治理入口或状态写入入口。

const MapCamera = preload("res://godot/scripts/ui/map/map_camera.gd")
const MapLayerRenderer = preload("res://godot/scripts/ui/map/map_layer_renderer.gd")
const MapPicker = preload("res://godot/scripts/ui/map/map_picker.gd")

const TILE_PX: int = 32
const PLACEHOLDER_COLS: int = 56
const PLACEHOLDER_ROWS: int = 32
const DRAG_THRESHOLD_PX: float = 4.0
const KEY_PAN_SCREEN_PX: float = 48.0

const C_BG := Color("#07121b")
const C_GRID := Color(0.04, 0.06, 0.08, 0.22)
const C_RIVER := Color("#315f78")
const C_RIVER_EDGE := Color("#274f66")
const C_MOUNTAIN := Color("#5f5a52")
const C_MOUNTAIN_SNOW := Color("#8d8981")
const C_FOREST := Color("#294a3d")
const C_FOREST_DARK := Color("#213e33")
const C_FIELD_A := Color("#6d6240")
const C_FIELD_B := Color("#776b47")
const C_MEADOW_A := Color("#405844")
const C_MEADOW_B := Color("#3a5140")
const C_ROAD := Color("#7a694d")

## 占位聚落标记（仅占位视觉；不是正式实体/夹具；W2-02 起由夹具与渲染器接管）。
const PLACEHOLDER_MARKERS: Array[Dictionary] = [
	{"col": 15, "row": 10, "color": Color("#d6ad63")},
	{"col": 37, "row": 12, "color": Color("#b95b4d")},
	{"col": 20, "row": 23, "color": Color("#4e918d")},
	{"col": 44, "row": 25, "color": Color("#d6ad63")},
	{"col": 33, "row": 19, "color": Color("#9b7fc2")},
]

signal map_clicked(screen_pos: Vector2, world_pos: Vector2)
signal map_hovered(screen_pos: Vector2, world_pos: Vector2)
signal view_changed()
signal entity_hovered(entity_id: String, screen_pos: Vector2)
signal entity_hover_cleared()
signal entity_selected(entity_id: String)
signal selection_cleared()

var camera
var _view_data: Dictionary = {}
var _layer_renderer = null
var _press_active: bool = false
var _dragging: bool = false
var _press_pos: Vector2 = Vector2.ZERO
var _last_pos: Vector2 = Vector2.ZERO
var _hover_id: String = ""
var _selected_id: String = ""
var _pointer_inside: bool = false
var _last_screen_pos: Vector2 = Vector2.ZERO


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_ALL
	clip_contents = true
	mouse_default_cursor_shape = Control.CURSOR_CROSS
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	custom_minimum_size = Vector2(320, 180)
	camera = MapCamera.new(Vector2(PLACEHOLDER_COLS * TILE_PX, PLACEHOLDER_ROWS * TILE_PX), Vector2.ZERO, MapCamera.DEFAULT_ZOOM_LEVEL)
	camera.view_changed.connect(_on_camera_view_changed)


func _ready() -> void:
	if not resized.is_connected(_on_resized):
		resized.connect(_on_resized)
	if not visibility_changed.is_connected(_on_visibility_changed):
		visibility_changed.connect(_on_visibility_changed)
	if not mouse_exited.is_connected(_on_mouse_exited):
		mouse_exited.connect(_on_mouse_exited)
	_on_resized()


## 替换相机（供测试/后续夹具使用）。会解除旧相机连接并同步当前视口尺寸。
func set_camera(new_camera) -> void:
	if new_camera == null:
		return
	if camera != null and camera.view_changed.is_connected(_on_camera_view_changed):
		camera.view_changed.disconnect(_on_camera_view_changed)
	camera = new_camera
	camera.view_changed.connect(_on_camera_view_changed)
	cancel_drag()
	_clear_hover()
	camera.set_viewport_size(size)
	queue_redraw()
	view_changed.emit()


## W2-02：接入只读视图模型（夹具/适配层产物）。reset_camera=true 时按夹具 default_view 重置相机。
func set_view_data(view_data: Dictionary, reset_camera: bool = true) -> void:
	_reset_interaction_state()
	_view_data = view_data.duplicate(true)
	_layer_renderer = MapLayerRenderer.new(_view_data)
	if reset_camera:
		var map: Dictionary = _view_data.get("map", {}) as Dictionary
		var dv: Dictionary = map.get("default_view", {}) as Dictionary
		var tile_px: int = int(map.get("tile_px", TILE_PX))
		var world_size: Vector2 = Vector2(float(int(map.get("cols", PLACEHOLDER_COLS)) * tile_px), float(int(map.get("rows", PLACEHOLDER_ROWS)) * tile_px))
		var center: Vector2 = Vector2(float(dv.get("center_x", world_size.x * 0.5)), float(dv.get("center_y", world_size.y * 0.5)))
		var new_camera = MapCamera.new(world_size, center, int(dv.get("zoom_level", 1)))
		set_camera(new_camera)
	_sync_feedback()
	queue_redraw()
	view_changed.emit()


## 回到 W2-01 的内置占位色块（无夹具数据时的兜底/自测路径）。
func clear_view_data(reset_camera: bool = true) -> void:
	_reset_interaction_state()
	_view_data = {}
	_layer_renderer = null
	if reset_camera:
		var new_camera = MapCamera.new(Vector2(PLACEHOLDER_COLS * TILE_PX, PLACEHOLDER_ROWS * TILE_PX), Vector2.ZERO, MapCamera.DEFAULT_ZOOM_LEVEL)
		set_camera(new_camera)
	_sync_feedback()
	queue_redraw()
	view_changed.emit()


func has_view_data() -> bool:
	return not _view_data.is_empty()


func get_view_data() -> Dictionary:
	var copy: Dictionary = _view_data.duplicate(true)
	if _layer_renderer != null:
		copy["visible_layers"] = _active_layers_dict()
	return copy


func _active_layers_dict() -> Dictionary:
	var out: Dictionary = {}
	if _layer_renderer == null:
		return out
	for lid in _layer_renderer.layer_ids():
		out[lid] = _layer_renderer.is_layer_visible(lid)
	return out


func set_layer_visible(layer_id: String, visible: bool) -> bool:
	if _layer_renderer == null:
		return false
	var ok: bool = bool(_layer_renderer.set_layer_visible(layer_id, visible))
	if ok:
		_refresh_hover_after_view_change()
		queue_redraw()
		view_changed.emit()
	return ok


func has_layer(layer_id: String) -> bool:
	if _layer_renderer == null:
		return false
	return bool(_layer_renderer.has_layer(layer_id))


func is_layer_visible(layer_id: String) -> bool:
	if _layer_renderer == null:
		return false
	return bool(_layer_renderer.is_layer_visible(layer_id))


func reset_layers() -> void:
	if _layer_renderer != null:
		_layer_renderer.reset_layers()
		_refresh_hover_after_view_change()
		queue_redraw()
		view_changed.emit()


func renderer_info() -> Dictionary:
	if _layer_renderer == null:
		return {}
	return {
		"layer_order": _layer_renderer.layer_ids(),
		"hidden_layers": _layer_renderer.hidden_layers(),
		"entity_count": _layer_renderer.entity_count(),
		"kind_counts": _layer_renderer.count_by_kind(),
		"season": _layer_renderer.season_key(),
		"season_weather_text": _layer_renderer.season_weather_text(),
		"feedback": _layer_renderer.get_feedback_info(),
	}


## W2-03 只读反馈：悬停/选中实体 id、当前可见层、有效性/隐藏层状态。
func get_hovered_entity_id() -> String:
	return _hover_id


func get_hovered_id() -> String:
	return _hover_id


func get_selected_entity_id() -> String:
	return _selected_id


func get_selected_id() -> String:
	return _selected_id


func get_active_layers() -> Dictionary:
	if _layer_renderer == null:
		return {}
	return _active_layers_dict()


func get_feedback_info() -> Dictionary:
	if _layer_renderer == null:
		return {"hovered_entity_id": _hover_id, "selected_entity_id": _selected_id, "hovered_found": false, "selected_found": false}
	return _layer_renderer.get_feedback_info()


## 查找当前视图中某实体（深拷贝）；不存在返回 {}。只读查询。
func get_entity_by_id(entity_id: String) -> Dictionary:
	if entity_id.is_empty():
		return {}
	for raw in _view_data.get("entities", []) as Array:
		if raw is Dictionary and str((raw as Dictionary).get("id", "")) == entity_id:
			return (raw as Dictionary).duplicate(true)
	return {}


## 只能设为当前视图已有的实体 id；未知/空 id 返回 false 且不改变现有状态。
func set_selected_entity(entity_id: String) -> bool:
	if entity_id.is_empty() or _layer_renderer == null or get_entity_by_id(entity_id).is_empty():
		return false
	_clear_hover()
	if _selected_id != entity_id:
		_selected_id = entity_id
		_sync_feedback()
		entity_selected.emit(entity_id)
	else:
		_sync_feedback()
	return true


## 清除选中与悬停（按钮/点空白/Esc 共用）；不改相机、夹具或图层可见性。
func clear_selection() -> void:
	var had_selection: bool = not _selected_id.is_empty()
	var had_hover: bool = not _hover_id.is_empty()
	if not had_selection and not had_hover:
		return
	_selected_id = ""
	_hover_id = ""
	_sync_feedback()
	if had_selection:
		selection_cleared.emit()
	if had_hover:
		entity_hover_cleared.emit()


## 清除悬停（不移除选中）。
func clear_hover() -> void:
	_clear_hover()


## Esc 顺序：有选中→清选中与悬停；只有悬停→清悬停；都没有→不处理。
func handle_escape() -> bool:
	if not _selected_id.is_empty():
		clear_selection()
		return true
	if not _hover_id.is_empty():
		_clear_hover()
		return true
	return false


func _sync_feedback() -> void:
	if _layer_renderer != null:
		_layer_renderer.set_hovered_entity(_hover_id)
		_layer_renderer.set_selected_entity(_selected_id)
	queue_redraw()


func _clear_hover() -> void:
	if _hover_id.is_empty():
		return
	_hover_id = ""
	_sync_feedback()
	entity_hover_cleared.emit()


func _reset_interaction_state() -> void:
	cancel_drag()
	_pointer_inside = false
	var had_selection: bool = not _selected_id.is_empty()
	var had_hover: bool = not _hover_id.is_empty()
	_selected_id = ""
	_hover_id = ""
	if had_selection:
		selection_cleared.emit()
	if had_hover:
		entity_hover_cleared.emit()


func _refresh_hover_after_view_change() -> void:
	if _layer_renderer == null or _view_data.is_empty() or not _pointer_inside or _dragging:
		_clear_hover()
		return
	_update_hover_at(_last_screen_pos)


func map_tile_px() -> int:
	if _layer_renderer != null:
		return int(_layer_renderer.tile_px())
	return TILE_PX


func _on_resized() -> void:
	if camera != null:
		camera.set_viewport_size(size)
	queue_redraw()


func _on_camera_view_changed() -> void:
	queue_redraw()
	view_changed.emit()


func _on_visibility_changed() -> void:
	if not is_visible_in_tree():
		cancel_drag()
		_pointer_inside = false
		_clear_hover()


func _notification(what: int) -> void:
	if what == NOTIFICATION_FOCUS_EXIT or what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		cancel_drag()
		_clear_hover()


func _on_mouse_exited() -> void:
	_pointer_inside = false
	if not _press_active and not _dragging:
		_clear_hover()


## 取消正在进行的拖动/按压；用于失焦、切页/隐藏、相机替换等。
func cancel_drag() -> void:
	_press_active = false
	_dragging = false
	_press_pos = Vector2.ZERO
	_last_pos = Vector2.ZERO


func is_dragging() -> bool:
	return _dragging


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		_handle_mouse_button(event as InputEventMouseButton)
	elif event is InputEventMouseMotion:
		_handle_mouse_motion(event as InputEventMouseMotion)
	elif event is InputEventKey:
		_handle_key(event as InputEventKey)


func _handle_mouse_button(mb: InputEventMouseButton) -> void:
	if mb.button_index == MOUSE_BUTTON_LEFT:
		if mb.pressed:
			_press_active = true
			_dragging = false
			_press_pos = mb.position
			_last_pos = mb.position
			_last_screen_pos = mb.position
			_pointer_inside = true
			grab_focus()
			# 进入按压/可能的拖动：立刻取消旧 hover；已锁定选中保持。
			_clear_hover()
			accept_event()
		elif _press_active:
			var release_pos: Vector2 = mb.position
			_last_screen_pos = release_pos
			_pointer_inside = true
			if _dragging:
				# 若最后一次移动后才收到释放，把剩余的位移也补上。
				var tail: Vector2 = release_pos - _last_pos
				if tail != Vector2.ZERO:
					camera.pan_by_screen_delta(tail)
				_last_pos = release_pos
				_update_hover_at(release_pos)
			else:
				var total: Vector2 = release_pos - _press_pos
				if total.length() > DRAG_THRESHOLD_PX:
					# 极端情况：按下与释放之间没有中间移动事件，按拖动处理。
					camera.pan_by_screen_delta(total)
					_update_hover_at(release_pos)
				else:
					map_clicked.emit(release_pos, camera.screen_to_world(release_pos))
					var hit: Dictionary = _pick_at(release_pos)
					if bool(hit.get("hit", false)):
						var hit_id: String = str(hit.get("entity_id", ""))
						if not hit_id.is_empty():
							# 再次点击已选中实体保持选中；hover 已在按下时清除。
							if _selected_id != hit_id:
								_selected_id = hit_id
								_sync_feedback()
								entity_selected.emit(hit_id)
							else:
								_sync_feedback()
					else:
						clear_selection()
						_clear_hover()
			_press_active = false
			_dragging = false
			accept_event()
		return
	if mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
		camera.zoom_at_screen_pos(mb.position, 1)
		_last_screen_pos = mb.position
		_pointer_inside = true
		if not _dragging:
			_update_hover_at(mb.position)
		accept_event()
	elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
		camera.zoom_at_screen_pos(mb.position, -1)
		_last_screen_pos = mb.position
		_pointer_inside = true
		if not _dragging:
			_update_hover_at(mb.position)
		accept_event()


func _handle_mouse_motion(mm: InputEventMouseMotion) -> void:
	_last_screen_pos = mm.position
	_pointer_inside = true
	if _press_active:
		if not _dragging:
			var total: Vector2 = mm.position - _press_pos
			if total.length() > DRAG_THRESHOLD_PX:
				_dragging = true
				_clear_hover()
				camera.pan_by_screen_delta(total)
				_last_pos = mm.position
		else:
			var delta: Vector2 = mm.position - _last_pos
			if delta != Vector2.ZERO:
				camera.pan_by_screen_delta(delta)
			_last_pos = mm.position
		accept_event()
	else:
		map_hovered.emit(mm.position, camera.screen_to_world(mm.position))
		_update_hover_at(mm.position)


func _handle_key(event: InputEventKey) -> void:
	if not event.pressed or event.echo:
		return
	var keycode: int = event.physical_keycode if event.physical_keycode != 0 else event.keycode
	if keycode == KEY_ESCAPE:
		if handle_escape():
			accept_event()
		return
	var dir: Vector2 = Vector2.ZERO
	match keycode:
		KEY_W, KEY_UP:
			dir.y = -1.0
		KEY_S, KEY_DOWN:
			dir.y = 1.0
		KEY_A, KEY_LEFT:
			dir.x = -1.0
		KEY_D, KEY_RIGHT:
			dir.x = 1.0
		_:
			# 某些输入法/合成输入（例如 UIA SendKeys 发送单个字母）只带 unicode、不带 keycode；
			# 对 WASD 做一层小写字符兜底，不改变正常物理键路径。
			if event.unicode > 0:
				match char(event.unicode).to_lower():
					"w":
						dir.y = -1.0
					"s":
						dir.y = 1.0
					"a":
						dir.x = -1.0
					"d":
						dir.x = 1.0
	if dir == Vector2.ZERO:
		return
	# 键盘每步移动固定的屏幕像素，感觉不随缩放档位变化。
	camera.pan_by_world_delta(dir.normalized() * KEY_PAN_SCREEN_PX / float(camera.zoom_level))
	if _pointer_inside and not _dragging:
		_update_hover_at(_last_screen_pos)
	accept_event()


func _pick_at(screen_pos: Vector2) -> Dictionary:
	if _layer_renderer == null or _view_data.is_empty() or camera == null:
		return {}
	return MapPicker.pick_entity(_view_data, camera.pick_view_snapshot(), _active_layers_dict(), screen_pos)


func _update_hover_at(screen_pos: Vector2) -> void:
	_last_screen_pos = screen_pos
	if _layer_renderer == null or _view_data.is_empty() or camera == null:
		_clear_hover()
		return
	var hit: Dictionary = _pick_at(screen_pos)
	if bool(hit.get("hit", false)):
		var hit_id: String = str(hit.get("entity_id", ""))
		_hover_id = hit_id
		_sync_feedback()
		entity_hovered.emit(hit_id, screen_pos)
	else:
		_clear_hover()


func _placeholder_tile_color(cx: int, cy: int, cols: int, rows: int) -> Color:
	# 纯视觉占位：用确定的图案让 1×/2×/3× 平移缩放“看得见”，不是正式地形/历史地图。
	# 一条从北向南蜿蜒的河带。
	if cy >= 3 and cy <= rows - 4:
		var river_x: float = float(cols) * 0.54 + sin(float(cy) * 0.33) * 3.5 + sin(float(cy) * 0.12) * 2.4
		var dist: int = absi(cx - int(round(river_x)))
		if dist == 0:
			return C_RIVER
		if dist == 1:
			return C_RIVER_EDGE
	# 西北山地（占位椭圆）。
	var mdx: float = float(cx) - float(cols) * 0.17
	var mdy: float = float(cy) - float(rows) * 0.20
	if (mdx * mdx) / 46.0 + (mdy * mdy) / 22.0 + sin(float(cx + cy) * 0.9) * 0.8 < 1.0:
		return C_MOUNTAIN_SNOW if ((cx * 7 + cy * 3) % 11 == 0) else C_MOUNTAIN
	# 东北森林带（占位）。
	if cx > int(cols * 0.70) and cy < int(rows * 0.46) and ((cx * 5 + cy * 11) % 7 < 4):
		return C_FOREST_DARK if ((cx + cy) % 3 == 0) else C_FOREST
	# 东南农田（占位棋盘）。
	if cx > int(cols * 0.50) and cy > int(rows * 0.55):
		return C_FIELD_A if ((cx / 2 + cy / 2) % 2 == 0) else C_FIELD_B
	# 西南/中部草地（低对比斑驳）。
	var n: int = (cx * 73856093) ^ (cy * 19349663) ^ (cx * cy * 83492791)
	return C_MEADOW_B if (n & 3) == 0 else C_MEADOW_A


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), C_BG)
	if camera == null:
		return
	if _layer_renderer != null:
		_layer_renderer.render(self, camera, get_theme_default_font())
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.80, 0.67, 0.43, 0.28), false, 1.0)
		return
	var zoom: int = int(camera.zoom_level)
	var tile_screen: float = float(TILE_PX * zoom)
	var cols: int = maxi(1, int(ceil(camera.world_size_px.x / float(TILE_PX))))
	var rows: int = maxi(1, int(ceil(camera.world_size_px.y / float(TILE_PX))))
	var vis_world: Rect2 = camera.visible_world_rect()
	var from_col: int = clampi(int(floor(vis_world.position.x / float(TILE_PX))), 0, cols - 1)
	var to_col: int = clampi(int(ceil(vis_world.end.x / float(TILE_PX))), 0, cols)
	var from_row: int = clampi(int(floor(vis_world.position.y / float(TILE_PX))), 0, rows - 1)
	var to_row: int = clampi(int(ceil(vis_world.end.y / float(TILE_PX))), 0, rows)
	if to_col > from_col and to_row > from_row:
		for cy in range(from_row, to_row):
			for cx in range(from_col, to_col):
				var top_left: Vector2 = camera.world_to_screen(Vector2(float(cx * TILE_PX), float(cy * TILE_PX)))
				top_left = Vector2(round(top_left.x), round(top_left.y))
				draw_rect(Rect2(top_left, Vector2(tile_screen, tile_screen)), _placeholder_tile_color(cx, cy, cols, rows))
		# 淡网格：让缩放档位与平移边界肉眼可辨。
		var grid_top_left: Vector2 = camera.world_to_screen(Vector2(float(from_col * TILE_PX), float(from_row * TILE_PX)))
		var grid_origin: Vector2 = Vector2(round(grid_top_left.x), round(grid_top_left.y))
		var grid_w: float = float(to_col - from_col) * tile_screen
		var grid_h: float = float(to_row - from_row) * tile_screen
		for gx in range(0, to_col - from_col + 1):
			var lx: float = grid_origin.x + float(gx) * tile_screen
			draw_line(Vector2(lx, grid_origin.y), Vector2(lx, grid_origin.y + grid_h), C_GRID, 1.0)
		for gy in range(0, to_row - from_row + 1):
			var ly: float = grid_origin.y + float(gy) * tile_screen
			draw_line(Vector2(grid_origin.x, ly), Vector2(grid_origin.x + grid_w, ly), C_GRID, 1.0)
		# 占位聚落标记（世界空间锚定，随镜头移动/缩放）。
		for marker in PLACEHOLDER_MARKERS:
			var col: int = int(marker["col"])
			var row: int = int(marker["row"])
			if col >= cols or row >= rows:
				continue
			var mworld: Vector2 = Vector2((float(col) + 0.5) * TILE_PX, (float(row) + 0.5) * TILE_PX)
			var mscreen: Vector2 = camera.world_to_screen(mworld)
			var half: float = 5.0 * float(zoom)
			var mrect: Rect2 = Rect2(mscreen - Vector2(half, half), Vector2(half * 2.0, half * 2.0))
			draw_rect(mrect, Color(0.05, 0.07, 0.08, 0.85))
			draw_rect(mrect.grow(-1.5), marker["color"] as Color, true)
			draw_circle(mscreen, max(1.5, 1.6 * float(zoom)), Color("#f1ddaf"))
	# 视口外框：标出地图控件边界（不是游戏边框）。
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.80, 0.67, 0.43, 0.28), false, 1.0)
