extends RefCounted
## W2-03 纯逻辑拾取器：只读视图模型 + 相机只读快照 + 可见层集合 + 屏幕/世界点 → 唯一命中。
## 不继承 Control、不读节点树、不碰文件/存档/网络/规则写接口；不修改任何输入。
## 坐标契约：实体在世界中的锚点为地图格中心 ((grid_x + 0.5) * tile_px, (grid_y + 0.5) * tile_px)，
## 与 W2-02 MapLayerRenderer 的标记坐标一致；没有网格字段时兼容直接给 x/y 世界像素。

const PICK_RADIUS_WORLD: float = 12.0
const TILE_PX_DEFAULT: int = 32

## 自上而下：canonical 11 层逆序（labels/season 等无实体层自然跳过）。
const LAYER_PRIORITY: Array[String] = [
	"labels", "season", "military", "flows", "projects", "settlements",
	"economy", "factions", "roads", "water", "terrain",
]


static func pick_entity(view: Dictionary, camera_snapshot: Dictionary, visible_layers: Variant, screen_pos: Vector2) -> Dictionary:
	if not (is_finite(screen_pos.x) and is_finite(screen_pos.y)):
		return _miss(screen_pos, Vector2.ZERO)
	var camera: Dictionary = _parse_camera(camera_snapshot)
	if camera.is_empty():
		return _miss(screen_pos, Vector2.ZERO)
	var viewport: Vector2 = camera["viewport"]
	if screen_pos.x < 0.0 or screen_pos.y < 0.0 or screen_pos.x > viewport.x or screen_pos.y > viewport.y:
		return _miss(screen_pos, Vector2.ZERO)
	var world_pos: Vector2 = (screen_pos - viewport * 0.5) / float(camera["zoom"]) + camera["center"]
	return pick_at_world(view, camera_snapshot, visible_layers, world_pos)


static func pick_at_world(view: Dictionary, camera_snapshot: Dictionary, visible_layers: Variant, world_pos: Vector2) -> Dictionary:
	if not (is_finite(world_pos.x) and is_finite(world_pos.y)):
		return _miss(Vector2.ZERO, world_pos)
	var camera: Dictionary = _parse_camera(camera_snapshot)
	if camera.is_empty():
		return _miss(Vector2.ZERO, world_pos)
	var world_size: Vector2 = camera["world_size"]
	if world_pos.x < 0.0 or world_pos.y < 0.0 or world_pos.x > world_size.x or world_pos.y > world_size.y:
		return _miss(Vector2.ZERO, world_pos)
	var map: Dictionary = view.get("map", {}) as Dictionary
	var tile_px: float = _number(map.get("tile_px", TILE_PX_DEFAULT), float(TILE_PX_DEFAULT))
	if tile_px <= 0.0:
		return _miss(Vector2.ZERO, world_pos)
	var entities: Array = view.get("entities", []) as Array
	var best_entity: Dictionary = {}
	var best_layer_rank: int = 999999
	var best_distance: float = INF
	var best_index: int = -1
	for i in range(entities.size()):
		var raw: Variant = entities[i]
		if not (raw is Dictionary):
			continue
		var ent: Dictionary = raw as Dictionary
		var eid: String = str(ent.get("id", ""))
		if eid.is_empty():
			continue
		var layer: String = str(ent.get("layer", ""))
		var layer_rank: int = _layer_rank(layer)
		if layer_rank < 0:
			continue
		if not _layer_visible(visible_layers, layer):
			continue
		var anchor: Variant = _entity_world_pos(ent, tile_px)
		if anchor == null:
			continue
		var dist: float = world_pos.distance_to(anchor as Vector2)
		if dist > PICK_RADIUS_WORLD + 0.000001:
			continue
		var better: bool = false
		if layer_rank < best_layer_rank:
			better = true
		elif layer_rank == best_layer_rank:
			if dist < best_distance - 0.000001:
				better = true
			elif absf(dist - best_distance) <= 0.000001 and i > best_index:
				better = true
		if better:
			best_entity = ent
			best_layer_rank = layer_rank
			best_distance = dist
			best_index = i
	if best_entity.is_empty():
		return _miss(Vector2.ZERO, world_pos)
	return {
		"hit": true,
		"entity": best_entity.duplicate(true),
		"entity_id": str(best_entity.get("id", "")),
		"kind": str(best_entity.get("kind", "")),
		"layer": str(best_entity.get("layer", "")),
		"screen_pos": world_to_screen(world_pos, camera_snapshot),
		"world_pos": world_pos,
		"distance": best_distance,
	}


## 供 UI/测试统一换算；无效快照返回 ZERO。
static func screen_to_world(screen_pos: Vector2, camera_snapshot: Dictionary) -> Vector2:
	var camera: Dictionary = _parse_camera(camera_snapshot)
	if camera.is_empty():
		return Vector2.ZERO
	return (screen_pos - (camera["viewport"] as Vector2) * 0.5) / float(camera["zoom"]) + (camera["center"] as Vector2)


static func world_to_screen(world_pos: Vector2, camera_snapshot: Dictionary) -> Vector2:
	var camera: Dictionary = _parse_camera(camera_snapshot)
	if camera.is_empty():
		return Vector2.ZERO
	return (world_pos - (camera["center"] as Vector2)) * float(camera["zoom"]) + (camera["viewport"] as Vector2) * 0.5


## 纯查询：根据 legend.kinds 返回 {kind,label,symbol,color}；未知 kind 原样回退，不崩。
static func entity_style_for_kind(legend_kinds: Variant, kind: String) -> Dictionary:
	if legend_kinds is Array:
		for item in legend_kinds as Array:
			if not (item is Dictionary):
				continue
			var kd: Dictionary = item as Dictionary
			if str(kd.get("kind", "")) == kind:
				return {
					"kind": kind,
					"label": str(kd.get("label", kind)),
					"symbol": str(kd.get("symbol", "·")),
					"color": str(kd.get("color", "#d7d2c2")),
				}
	return {"kind": kind, "label": kind, "symbol": "·", "color": "#d7d2c2"}


static func _miss(screen_pos: Vector2, world_pos: Vector2) -> Dictionary:
	return {
		"hit": false,
		"entity": {},
		"entity_id": "",
		"kind": "",
		"layer": "",
		"screen_pos": screen_pos,
		"world_pos": world_pos,
		"distance": -1.0,
	}


static func _layer_rank(layer: String) -> int:
	return LAYER_PRIORITY.find(layer)


static func _layer_visible(visible_layers: Variant, layer: String) -> bool:
	if visible_layers is Dictionary:
		return bool((visible_layers as Dictionary).get(layer, false))
	if visible_layers is Array:
		return (visible_layers as Array).has(layer)
	return false


static func _entity_world_pos(ent: Dictionary, tile_px: float) -> Variant:
	# 与 W2-02 渲染器一致：grid_x/grid_y → 格中心世界像素。兼容直接给 x/y 的调用方。
	if ent.has("grid_x") or ent.has("grid_y"):
		var gx: Variant = _coerce_number(ent.get("grid_x", null))
		var gy: Variant = _coerce_number(ent.get("grid_y", null))
		if gx == null or gy == null:
			return null
		return Vector2((float(gx) + 0.5) * tile_px, (float(gy) + 0.5) * tile_px)
	if ent.has("x") or ent.has("y"):
		var px: Variant = _coerce_number(ent.get("x", null))
		var py: Variant = _coerce_number(ent.get("y", null))
		if px == null or py == null:
			return null
		return Vector2(float(px), float(py))
	return null


static func _parse_camera(camera_snapshot: Dictionary) -> Dictionary:
	if camera_snapshot.is_empty():
		return {}
	var center_v: Variant = _to_vec2(camera_snapshot.get("center_world_px", null))
	var viewport_v: Variant = _to_vec2(camera_snapshot.get("viewport_size_px", null))
	if center_v == null or viewport_v == null:
		return {}
	var zoom_v: Variant = _coerce_number(camera_snapshot.get("zoom_level", null))
	if zoom_v == null:
		return {}
	var zoom: float = float(zoom_v)
	if zoom <= 0.0 or zoom_level_not_integer(zoom):
		return {}
	var viewport: Vector2 = viewport_v as Vector2
	if viewport.x <= 0.0 or viewport.y <= 0.0:
		return {}
	var world_size: Vector2
	if camera_snapshot.has("world_size_px"):
		var ws_v: Variant = _to_vec2(camera_snapshot.get("world_size_px", null))
		if ws_v == null:
			return {}
		world_size = ws_v as Vector2
	else:
		world_size = Vector2(100000000.0, 100000000.0)
	return {"center": center_v as Vector2, "viewport": viewport, "zoom": zoom, "world_size": world_size}


static func zoom_level_not_integer(zoom: float) -> bool:
	return absf(zoom - round(zoom)) > 0.000001


static func _to_vec2(value: Variant) -> Variant:
	if typeof(value) == TYPE_VECTOR2:
		var v: Vector2 = value as Vector2
		if is_finite(v.x) and is_finite(v.y):
			return v
		return null
	if typeof(value) == TYPE_VECTOR2I:
		var vi: Vector2i = value as Vector2i
		return Vector2(float(vi.x), float(vi.y))
	if value is Array:
		var arr: Array = value as Array
		if arr.size() == 2:
			var nx: Variant = _coerce_number(arr[0])
			var ny: Variant = _coerce_number(arr[1])
			if nx != null and ny != null:
				return Vector2(float(nx), float(ny))
	return null


static func _coerce_number(value: Variant) -> Variant:
	if typeof(value) == TYPE_INT:
		return float(int(value))
	if typeof(value) == TYPE_FLOAT:
		var f: float = float(value)
		if is_finite(f):
			return f
	return null


static func _number(value: Variant, fallback: float) -> float:
	var n: Variant = _coerce_number(value)
	return float(n) if n != null else fallback
