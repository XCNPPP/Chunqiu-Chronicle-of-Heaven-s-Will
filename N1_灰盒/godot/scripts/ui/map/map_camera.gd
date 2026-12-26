extends RefCounted
## 2D 地图相机：纯数学、无节点依赖、可单测。
## 只描述“世界像素 ↔ 视口屏幕像素”的平移/缩放；不读写任何游戏规则状态。
## 坐标约定：世界左上角 (0, 0)，世界坐标单位为像素；屏幕坐标为地图视口内局部像素。
## 缩放档位固定为 1× / 2× / 3×（整数），不提供旋转、倾斜、自由浮点缩放。

signal view_changed

const ZOOM_LEVELS: Array[int] = [1, 2, 3]
const DEFAULT_ZOOM_LEVEL: int = 1
const MAX_WORLD_DIM: float = 100000000.0

## 世界像素尺寸（cols * tile_px, rows * tile_px）
var world_size_px: Vector2 = Vector2.ZERO
## 地图视口尺寸（屏幕像素）
var viewport_size_px: Vector2 = Vector2.ZERO
## 视口中心对应的世界像素
var center_world_px: Vector2 = Vector2.ZERO
## 整数缩放档位：1、2、3
var zoom_level: int = DEFAULT_ZOOM_LEVEL


func _init(p_world_size_px: Vector2 = Vector2.ZERO, p_viewport_size_px: Vector2 = Vector2.ZERO, p_zoom_level: int = DEFAULT_ZOOM_LEVEL, p_center_world_px: Variant = null) -> void:
	world_size_px = _sanitize_size(p_world_size_px)
	viewport_size_px = _sanitize_size(p_viewport_size_px)
	zoom_level = _clamp_zoom(p_zoom_level)
	if p_center_world_px == null:
		center_world_px = world_size_px * 0.5
	else:
		var coerced: Variant = _coerce_vector(p_center_world_px)
		center_world_px = (coerced as Vector2) if coerced != null else world_size_px * 0.5
	_clamp_center()


func _clamp_zoom(level: int) -> int:
	return maxi(int(ZOOM_LEVELS[0]), mini(int(ZOOM_LEVELS[ZOOM_LEVELS.size() - 1]), level))


func _sanitize_size(value: Vector2) -> Vector2:
	var x: float = value.x if is_finite(value.x) else 0.0
	var y: float = value.y if is_finite(value.y) else 0.0
	return Vector2(min(max(x, 0.0), MAX_WORLD_DIM), min(max(y, 0.0), MAX_WORLD_DIM))


func _coerce_vector(value: Variant) -> Variant:
	## 接受 Vector2 或 [x, y]（便于 UI 状态序列化/测试），拒绝非有限值与布尔。
	if typeof(value) == TYPE_VECTOR2:
		var v: Vector2 = value as Vector2
		if is_finite(v.x) and is_finite(v.y):
			return v
		return null
	if typeof(value) == TYPE_ARRAY:
		var arr: Array = value as Array
		if arr.size() == 2 and (typeof(arr[0]) == TYPE_INT or typeof(arr[0]) == TYPE_FLOAT) and (typeof(arr[1]) == TYPE_INT or typeof(arr[1]) == TYPE_FLOAT):
			var fx: float = float(arr[0])
			var fy: float = float(arr[1])
			if is_finite(fx) and is_finite(fy):
				return Vector2(fx, fy)
	return null


func visible_world_size() -> Vector2:
	return viewport_size_px / float(zoom_level)


func visible_world_rect() -> Rect2:
	var vis: Vector2 = visible_world_size()
	return Rect2(center_world_px - vis * 0.5, vis)


func _clamp_axis(axis_center: float, axis_viewport: float, axis_world: float, zoom: int) -> float:
	if axis_world <= 0.0:
		return 0.0
	if axis_viewport <= 0.0:
		return axis_world * 0.5
	var visible: float = axis_viewport / float(zoom)
	if axis_world <= visible:
		# 世界在该轴上小于视口：始终居中，不出现可拖动的空白。
		return axis_world * 0.5
	var min_center: float = visible * 0.5
	var max_center: float = axis_world - visible * 0.5
	return min(max(axis_center, min_center), max_center)


## 把相机夹紧到合法范围：世界小于视口时居中，否则视口不得越出世界边界。
## 返回是否发生了夹紧修正；不会发射 view_changed（由调用方统一通知）。
func _clamp_center() -> bool:
	var old_zoom: int = zoom_level
	zoom_level = _clamp_zoom(zoom_level)
	var old_center: Vector2 = center_world_px
	center_world_px = Vector2(
		_clamp_axis(center_world_px.x, viewport_size_px.x, world_size_px.x, zoom_level),
		_clamp_axis(center_world_px.y, viewport_size_px.y, world_size_px.y, zoom_level)
	)
	return zoom_level != old_zoom or center_world_px != old_center


## 公开的夹紧入口。内部一律调用 _clamp_center()，避免和 GDScript 内建 clamp(x, min, max) 同名解析冲突。
func clamp() -> bool:
	return _clamp_center()


func world_to_screen(world_pos: Vector2) -> Vector2:
	return (world_pos - center_world_px) * float(zoom_level) + viewport_size_px * 0.5


func screen_to_world(screen_pos: Vector2) -> Vector2:
	return (screen_pos - viewport_size_px * 0.5) / float(zoom_level) + center_world_px


## 鼠标拖动地图：屏幕像素位移会按当前缩放换算成世界位移；向右/下拖动使内容跟随光标。
func pan_by_screen_delta(screen_delta: Vector2) -> bool:
	if not (is_finite(screen_delta.x) and is_finite(screen_delta.y)):
		return false
	return pan_by_world_delta(-screen_delta / float(zoom_level))


## 直接平移相机中心（世界像素）；供键盘平移与内部复用。
func pan_by_world_delta(world_delta: Vector2) -> bool:
	if not (is_finite(world_delta.x) and is_finite(world_delta.y)):
		return false
	var before_center: Vector2 = center_world_px
	var before_zoom: int = zoom_level
	center_world_px += world_delta
	_clamp_center()
	var changed: bool = before_center != center_world_px or before_zoom != zoom_level
	if changed:
		view_changed.emit()
	return changed


## 以光标下的世界点为锚点缩放；zoom_delta 为整数步进（通常 +1/-1）。
## 未被边界夹紧/未进入小世界居中时，缩放前后同一屏幕点对应同一个世界点（误差 0）。
## 若世界在某一轴贴边或小于视口，clamp() 会修正中心；此时以边界夹紧优先，锚点会按夹紧量偏移。
func zoom_at_screen_pos(anchor_screen: Vector2, zoom_delta: int) -> bool:
	if not (is_finite(anchor_screen.x) and is_finite(anchor_screen.y)):
		return false
	if zoom_delta == 0:
		return false
	var old_zoom: int = zoom_level
	var new_zoom: int = _clamp_zoom(old_zoom + zoom_delta)
	if new_zoom == old_zoom:
		return false
	var anchor_world: Vector2 = screen_to_world(anchor_screen)
	var viewport_center: Vector2 = viewport_size_px * 0.5
	zoom_level = new_zoom
	center_world_px = anchor_world - (anchor_screen - viewport_center) / float(new_zoom)
	_clamp_center()
	view_changed.emit()
	return true


## 视口尺寸变化（例如窗口 resize）：保留当前中心和缩放，再夹紧到新边界。
func set_viewport_size(new_viewport_size: Vector2) -> bool:
	var sanitized: Vector2 = _sanitize_size(new_viewport_size)
	if sanitized == viewport_size_px:
		return false
	viewport_size_px = sanitized
	_clamp_center()
	view_changed.emit()
	return true


func reset_center_only() -> bool:
	var before: Vector2 = center_world_px
	center_world_px = world_size_px * 0.5
	_clamp_center()
	if center_world_px != before:
		view_changed.emit()
		return true
	return false


## 仅作 UI 状态/测试的轻量快照，不写游戏存档。
func snapshot_state() -> Dictionary:
	return {
		"center_world_px": center_world_px,
		"zoom_level": zoom_level,
	}


## 拾取器/只读查询用的纯数据快照：包含换算式所需的视口/世界尺寸，不包含任何可写状态。
func pick_view_snapshot() -> Dictionary:
	return {
		"center_world_px": center_world_px,
		"zoom_level": zoom_level,
		"viewport_size_px": viewport_size_px,
		"world_size_px": world_size_px,
	}


## 恢复 UI 相机状态；非法输入返回 false 且不改变当前状态。
## 恢复后会按当前视口/世界尺寸重新夹紧。
func restore_state(snapshot: Dictionary) -> bool:
	if not snapshot.has("zoom_level") or not snapshot.has("center_world_px"):
		return false
	var raw_zoom: Variant = snapshot["zoom_level"]
	if typeof(raw_zoom) != TYPE_INT:
		return false
	var new_zoom: int = int(raw_zoom)
	if new_zoom < int(ZOOM_LEVELS[0]) or new_zoom > int(ZOOM_LEVELS[ZOOM_LEVELS.size() - 1]):
		return false
	var coerced: Variant = _coerce_vector(snapshot["center_world_px"])
	if coerced == null:
		return false
	var old_zoom: int = zoom_level
	var old_center: Vector2 = center_world_px
	zoom_level = new_zoom
	center_world_px = coerced as Vector2
	_clamp_center()
	var changed: bool = zoom_level != old_zoom or center_world_px != old_center
	if changed:
		view_changed.emit()
	return true
