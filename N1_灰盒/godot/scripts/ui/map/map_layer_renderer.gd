extends RefCounted
## W2-02 占位地图分级渲染器（只读视图模型 → 单一 CanvasItem._draw 批量绘制）。
## 不读文件、不写状态、不连网络；图层开关只影响本地显示。
## 所有颜色/形状/标签均来自夹具（fixture=true, read_only=true），不是正式美术/规则/历史地理。

const LAYER_IDS: Array[String] = [
	"terrain", "water", "roads", "factions", "economy", "settlements",
	"projects", "flows", "military", "season", "labels",
]

const KIND_TO_LAYER := {
	"region": "factions",
	"town": "settlements",
	"village": "settlements",
	"official": "settlements",
	"field": "economy",
	"mine": "economy",
	"workshop": "economy",
	"pasture": "economy",
	"project": "projects",
	"convoy": "flows",
	"caravan": "flows",
	"army": "military",
}

const C_INK := Color("#08131b")
const C_LABEL := Color("#f1e8d2")
const C_LABEL_SHADOW := Color(0.03, 0.05, 0.07, 0.92)
const C_ALERT := Color("#ff6b57")
const C_TERRAIN_EDGE := Color(0.04, 0.07, 0.09, 0.95)
## W2-06 可读性基线：季候徽标 14px；地图标签 1×/2×/3× 分别为 14/16/18px。
## 每个实体独立取字号，region 与 town/field 等不再共用被分支改写的局部 fs。
const SEASON_BADGE_FONT_PX := 14
const LABEL_FONT_BY_ZOOM: Array[int] = [14, 16, 18]

var _data: Dictionary
var _map: Dictionary
var _entities: Array
var _seasons: Dictionary
var _layers: Dictionary = {}
var _layer_order: Array[String] = []
var _kind_specs: Dictionary = {}
var _faction_colors: Dictionary = {}
var _terrain_palette: Dictionary = {}
var _water_palette: Dictionary = {}
var _road_palette: Dictionary = {}
var _tile_px: int = 32
var _cols: int = 0
var _rows: int = 0
var _season_key: String = "spring"
var _hover_id: String = ""
var _selected_id: String = ""
var _entity_by_id: Dictionary = {}


func _init(view_data: Dictionary) -> void:
	_data = view_data
	_map = _data.get("map", {}) as Dictionary
	_entities = _data.get("entities", []) as Array
	_entity_by_id.clear()
	for e in _entities:
		if e is Dictionary:
			var ent_id: String = str((e as Dictionary).get("id", ""))
			if not ent_id.is_empty():
				_entity_by_id[ent_id] = e as Dictionary
	_tile_px = int(_map.get("tile_px", 32))
	_cols = int(_map.get("cols", 0))
	_rows = int(_map.get("rows", 0))
	_season_key = str(_map.get("season", "spring"))
	_seasons = _map.get("seasons", {}) as Dictionary
	# 绘制层序是渲染器固定契约，不随夹具/图例数组顺序漂移（provider 还会拒绝乱序夹具）。
	_layer_order = LAYER_IDS.duplicate()
	for lid in _layer_order:
		_layers[lid] = true
	var legend: Dictionary = _data.get("legend", {}) as Dictionary
	for entry in legend.get("kinds", []) as Array:
		var k: Dictionary = entry as Dictionary
		var kind: String = str(k.get("kind", ""))
		if kind.is_empty():
			continue
		_kind_specs[kind] = {
			"label": str(k.get("label", kind)),
			"symbol": str(k.get("symbol", "·")),
			"color": _parse_color(str(k.get("color", "#d7d2c2"))),
		}
	for f in _map.get("factions", []) as Array:
		var fd: Dictionary = f as Dictionary
		_faction_colors[str(fd.get("id", ""))] = _parse_color(str(fd.get("color", "#999999")))
	for key in ["terrain_palette", "water_palette", "road_palette"]:
		var pal: Dictionary = _map.get(key, {}) as Dictionary
		var out: Dictionary = {}
		for k in pal.keys():
			var item: Dictionary = pal[k] as Dictionary
			var copy: Dictionary = item.duplicate(true)
			copy["color_value"] = _parse_color(str(item.get("color", "#777777")))
			if item.has("bank_color"):
				copy["bank_color_value"] = _parse_color(str(item.get("bank_color", "#9db6b3")))
			out[str(k)] = copy
		match key:
			"terrain_palette":
				_terrain_palette = out
			"water_palette":
				_water_palette = out
			"road_palette":
				_road_palette = out


func _parse_color(value: String) -> Color:
	return Color.from_string(value, Color("#999999"))


# ---------------- 公共查询/图层开关（无 IO，不改夹具源数据） ----------------

func layer_ids() -> Array[String]:
	return _layer_order.duplicate()


func has_layer(layer_id: String) -> bool:
	return _layers.has(layer_id)


func is_layer_visible(layer_id: String) -> bool:
	return bool(_layers.get(layer_id, false))


func set_layer_visible(layer_id: String, visible: bool) -> bool:
	if not _layers.has(layer_id):
		return false
	_layers[layer_id] = visible
	return true


func reset_layers() -> void:
	for lid in _layers.keys():
		_layers[lid] = true


## W2-03：悬停/选中实体 id（空串清除）。只影响最上层反馈绘制，不改变图层/夹具。
func set_hovered_entity(entity_id: String) -> void:
	_hover_id = entity_id


func get_hovered_entity_id() -> String:
	return _hover_id


func set_selected_entity(entity_id: String) -> void:
	_selected_id = entity_id


func get_selected_entity_id() -> String:
	return _selected_id


func get_feedback_info() -> Dictionary:
	var hover_info: Dictionary = _feedback_state(_hover_id)
	var select_info: Dictionary = _feedback_state(_selected_id)
	return {
		"hovered_entity_id": _hover_id,
		"selected_entity_id": _selected_id,
		"hovered_found": bool(hover_info.get("found", false)),
		"selected_found": bool(select_info.get("found", false)),
		"hovered_layer": str(hover_info.get("layer", "")),
		"selected_layer": str(select_info.get("layer", "")),
		"hovered_drawable": bool(hover_info.get("drawable", false)),
		"selected_drawable": bool(select_info.get("drawable", false)),
		"hovered_layer_hidden": bool(hover_info.get("found", false)) and not bool(hover_info.get("drawable", false)),
		"selected_layer_hidden": bool(select_info.get("found", false)) and not bool(select_info.get("drawable", false)),
	}


func _feedback_state(entity_id: String) -> Dictionary:
	if entity_id.is_empty() or not _entity_by_id.has(entity_id):
		return {"found": false, "drawable": false, "layer": "", "entity": {}}
	var ent: Dictionary = _entity_by_id[entity_id] as Dictionary
	var lid: String = layer_of_entity(ent)
	var drawable: bool = bool(_layers.get(lid, false))
	return {"found": true, "drawable": drawable, "layer": lid, "entity": ent}


func hidden_layers() -> Array[String]:
	var out: Array[String] = []
	for lid in _layer_order:
		if not bool(_layers[lid]):
			out.append(lid)
	return out


func entity_count() -> int:
	return _entities.size()


func tile_px() -> int:
	return _tile_px


## 当前占位的季候键（夹具驱动；只读；W2-02 无玩家改季节控件）。
func season_key() -> String:
	return _season_key


## 当季天气徽标文字（仅占位；W2-02 四时测试与 UI 文案核对用）。
func season_weather_text() -> String:
	var sd: Dictionary = _seasons.get(_season_key, {}) as Dictionary
	if sd.is_empty():
		return ""
	var label: String = str(sd.get("label", ""))
	var weather: String = str(sd.get("weather", ""))
	var symbol: String = str(sd.get("weather_symbol", ""))
	if label == "" or weather == "":
		return weather
	return "%s · %s%s" % [label, weather, ("「%s」" % symbol) if symbol != "" else ""]


func count_by_kind() -> Dictionary:
	var counts: Dictionary = {}
	for e in _entities:
		var k: String = str((e as Dictionary).get("kind", ""))
		counts[k] = int(counts.get(k, 0)) + 1
	return counts


func kind_label(kind: String) -> String:
	return str((_kind_specs.get(kind, {}) as Dictionary).get("label", kind))


func kind_color(kind: String) -> Color:
	return (_kind_specs.get(kind, {}) as Dictionary).get("color", Color("#d7d2c2"))


func layer_of_kind(kind: String) -> String:
	# 仅作分类查询/兼容旧诊断；实际绘制只认实体显式声明的 layer 字段。
	return str(KIND_TO_LAYER.get(kind, ""))


func layer_of_entity(ent: Dictionary) -> String:
	return str(ent.get("layer", ""))


func _layer_visible_for_entity(ent: Dictionary) -> bool:
	var lid: String = layer_of_entity(ent)
	if lid.is_empty():
		return false
	return bool(_layers.get(lid, false))


# ---------------- 渲染入口 ----------------

func render(canvas: CanvasItem, camera, font: Font = null) -> void:
	if canvas == null or camera == null:
		return
	var vis_world: Rect2 = camera.visible_world_rect()
	var viewport: Vector2 = camera.viewport_size_px
	for lid in _layer_order:
		if lid == "labels":
			continue
		if not bool(_layers.get(lid, true)):
			continue
		match lid:
			"terrain":
				_draw_terrain(canvas, camera, vis_world)
			"water":
				_draw_water(canvas, camera, vis_world)
				_draw_ferries(canvas, camera)
				_draw_markers_for_layer(canvas, camera, "water", viewport)
			"roads":
				_draw_roads(canvas, camera, vis_world)
			"factions":
				_draw_factions(canvas, camera, vis_world)
				_draw_markers_for_layer(canvas, camera, "factions", viewport)
			"season":
				_draw_season(canvas, camera, font)
			_:
				_draw_markers_for_layer(canvas, camera, lid, viewport)
	if bool(_layers.get("labels", true)):
		_draw_labels(canvas, camera, font, viewport)
	# W2-03：反馈层画在所有数据层（含 labels）之上，不改变 11 层顺序。
	_draw_feedback(canvas, camera, viewport)


func _draw_feedback(canvas: CanvasItem, camera, viewport: Vector2) -> void:
	var s: float = float(camera.zoom_level)
	if not _selected_id.is_empty():
		var sel_info: Dictionary = _feedback_state(_selected_id)
		if bool(sel_info.get("drawable", false)):
			_draw_feedback_entity(canvas, camera, viewport, sel_info["entity"] as Dictionary, s, true)
	if not _hover_id.is_empty() and _hover_id != _selected_id:
		var hov_info: Dictionary = _feedback_state(_hover_id)
		if bool(hov_info.get("drawable", false)):
			_draw_feedback_entity(canvas, camera, viewport, hov_info["entity"] as Dictionary, s, false)


func _draw_feedback_entity(canvas: CanvasItem, camera, viewport: Vector2, ent: Dictionary, s: float, selected: bool) -> void:
	var p: Vector2 = _tile_center_screen(camera, int(ent.get("grid_x", 0)), int(ent.get("grid_y", 0)))
	if p.x < -40.0 * s or p.y < -40.0 * s or p.x > viewport.x + 40.0 * s or p.y > viewport.y + 40.0 * s:
		return
	if selected:
		# 选中：金色强描边 + 底光 + 外圈细线，确保压在 labels 上仍清晰。
		canvas.draw_circle(p, 16.5 * s, Color(0.86, 0.70, 0.40, 0.18))
		canvas.draw_arc(p, 16.0 * s, 0.0, TAU, 48, Color("#f1c56d"), maxf(2.2, 2.6 * s), true)
		canvas.draw_arc(p, 19.0 * s, 0.0, TAU, 48, Color(0.95, 0.80, 0.48, 0.50), maxf(1.0, 1.2 * s), true)
		for i in range(4):
			var a: float = PI * 0.5 * float(i) + PI * 0.25
			var d: Vector2 = Vector2(cos(a), sin(a))
			canvas.draw_line(p + d * 20.0 * s, p + d * 23.0 * s, Color("#f6d18a"), maxf(1.6, 2.0 * s), true)
	else:
		# 悬停：较细的浅色描边/底光，弱于选中。
		canvas.draw_circle(p, 14.0 * s, Color(0.78, 0.89, 0.95, 0.11))
		canvas.draw_arc(p, 13.8 * s, 0.0, TAU, 36, Color("#d6ebf2"), maxf(1.3, 1.7 * s), true)


func _tile_ranges(camera) -> Dictionary:
	var vis: Rect2 = camera.visible_world_rect()
	var from_col: int = clampi(int(floor(vis.position.x / float(_tile_px))), 0, maxi(0, _cols - 1))
	var to_col: int = clampi(int(ceil(vis.end.x / float(_tile_px))), 0, _cols)
	var from_row: int = clampi(int(floor(vis.position.y / float(_tile_px))), 0, maxi(0, _rows - 1))
	var to_row: int = clampi(int(ceil(vis.end.y / float(_tile_px))), 0, _rows)
	return {"c0": from_col, "c1": to_col, "r0": from_row, "r1": to_row}


func _tile_screen_rect(camera, cx: int, cy: int, zoom: int) -> Rect2:
	var p: Vector2 = camera.world_to_screen(Vector2(float(cx * _tile_px), float(cy * _tile_px)))
	var ts: float = float(_tile_px * zoom)
	return Rect2(Vector2(round(p.x), round(p.y)), Vector2(ts, ts))


func _draw_terrain(canvas: CanvasItem, camera, vis: Rect2) -> void:
	var r: Dictionary = _tile_ranges(camera)
	if int(r["c1"]) <= int(r["c0"]) or int(r["r1"]) <= int(r["r0"]):
		return
	var rows: Array = _map.get("terrain_rows", []) as Array
	var zoom: int = int(camera.zoom_level)
	for cy in range(int(r["r0"]), int(r["r1"])):
		if cy >= rows.size():
			continue
		var row: String = str(rows[cy])
		for cx in range(int(r["c0"]), int(r["c1"])):
			if cx >= row.length():
				continue
			var tile: Dictionary = _terrain_palette.get(row[cx], {}) as Dictionary
			if tile.is_empty():
				continue
			var col: Color = tile["color_value"] as Color
			# 极轻微斑驳（固定图案、无随机/时间依赖）。
			var n: int = (cx * 73856093) ^ (cy * 19349663) ^ (cx * cy * 83492791)
			if (n & 7) == 0:
				col = col.lightened(0.035)
			elif (n & 7) == 3:
				col = col.darkened(0.035)
			canvas.draw_rect(_tile_screen_rect(camera, cx, cy, zoom), col)


func _draw_water(canvas: CanvasItem, camera, vis: Rect2) -> void:
	var r: Dictionary = _tile_ranges(camera)
	if int(r["c1"]) <= int(r["c0"]) or int(r["r1"]) <= int(r["r0"]):
		return
	var rows: Array = _map.get("water_rows", []) as Array
	var zoom: int = int(camera.zoom_level)
	var ts: float = float(_tile_px * zoom)
	for cy in range(int(r["r0"]), int(r["r1"])):
		if cy >= rows.size():
			continue
		var row: String = str(rows[cy])
		for cx in range(int(r["c0"]), int(r["c1"])):
			if cx >= row.length():
				continue
			var code: String = row[cx]
			var tile: Dictionary = _water_palette.get(code, {}) as Dictionary
			if tile.is_empty():
				continue
			var rect: Rect2 = _tile_screen_rect(camera, cx, cy, zoom)
			var base: Color = tile["color_value"] as Color
			var bank: Color = tile.get("bank_color_value", Color("#9db6b3")) as Color
			canvas.draw_rect(rect, base)
			# 邻格非水时画岸线；不沿着水内格画缝。
			var edges: Array = []
			if cx == 0 or _water_code_at(cx - 1, cy).is_empty():
				edges.append([rect.position, Vector2(rect.position.x, rect.end.y)])
			if cx == _cols - 1 or _water_code_at(cx + 1, cy).is_empty():
				edges.append([Vector2(rect.end.x, rect.position.y), rect.end])
			if cy == 0 or _water_code_at(cx, cy - 1).is_empty():
				edges.append([rect.position, Vector2(rect.end.x, rect.position.y)])
			if cy == _rows - 1 or _water_code_at(cx, cy + 1).is_empty():
				edges.append([Vector2(rect.position.x, rect.end.y), rect.end])
			for edge in edges:
				canvas.draw_line(edge[0] as Vector2, edge[1] as Vector2, Color(bank, 0.86), maxf(1.0, 1.5 * float(zoom)))


func _water_code_at(cx: int, cy: int) -> String:
	if cx < 0 or cy < 0 or cx >= _cols or cy >= _rows:
		return ""
	var rows: Array = _map.get("water_rows", []) as Array
	if cy >= rows.size():
		return ""
	var row: String = str(rows[cy])
	if cx >= row.length():
		return ""
	return "" if row[cx] == "." else row[cx]


func _draw_roads(canvas: CanvasItem, camera, vis: Rect2) -> void:
	var r: Dictionary = _tile_ranges(camera)
	var rows: Array = _map.get("road_rows", []) as Array
	var zoom: int = int(camera.zoom_level)
	for cy in range(int(r["r0"]), int(r["r1"])):
		if cy >= rows.size():
			continue
		var row: String = str(rows[cy])
		for cx in range(int(r["c0"]), int(r["c1"])):
			if cx >= row.length():
				continue
			var code: String = row[cx]
			if code == ".":
				continue
			var tile: Dictionary = _road_palette.get(code, {}) as Dictionary
			if tile.is_empty():
				continue
			var color: Color = tile["color_value"] as Color
			var width: float = float(tile.get("width_px", 3.0)) * float(zoom)
			var p: Vector2 = _tile_center_screen(camera, cx, cy)
			# 只连右/下邻格，避免重复；路网四邻接已由夹具连通性保证（见生成脚本/测试）。
			for d in [Vector2i(1, 0), Vector2i(0, 1)]:
				var nx: int = cx + d.x
				var ny: int = cy + d.y
				if nx < 0 or ny < 0 or nx >= _cols or ny >= _rows:
					continue
				if ny >= rows.size() or nx >= str(rows[ny]).length():
					continue
				var ncode: String = str(rows[ny])[nx]
				if ncode == ".":
					continue
				var ntile: Dictionary = _road_palette.get(ncode, {}) as Dictionary
				var ncolor: Color = ntile.get("color_value", color) as Color
				# 桥段用更亮的桥色；其余用道路色。
				var seg_color: Color = ncolor if code == "b" or ncode == "b" else color
				var seg_width: float = width * (1.15 if code == "b" or ncode == "b" else 1.0)
				canvas.draw_line(p, _tile_center_screen(camera, nx, ny), seg_color, seg_width)
			canvas.draw_circle(p, maxf(1.4, 1.65 * float(zoom)), color)


func _draw_factions(canvas: CanvasItem, camera, vis: Rect2) -> void:
	var r: Dictionary = _tile_ranges(camera)
	var rows: Array = _map.get("territory_rows", []) as Array
	var zoom: int = int(camera.zoom_level)
	var ts: float = float(_tile_px * zoom)
	for cy in range(int(r["r0"]), int(r["r1"])):
		if cy >= rows.size():
			continue
		var row: String = str(rows[cy])
		for cx in range(int(r["c0"]), int(r["c1"])):
			if cx >= row.length():
				continue
			var code: String = row[cx]
			if not _faction_colors.has(code):
				continue
			var color: Color = _faction_colors[code] as Color
			var rect: Rect2 = _tile_screen_rect(camera, cx, cy, zoom)
			canvas.draw_rect(rect, Color(color, 0.105))
			# 只画与异色邻格相邻的边界线（比每格网格更克制）。
			if cx + 1 >= _cols or _territory_at(cx + 1, cy) != code:
				canvas.draw_line(Vector2(rect.end.x, rect.position.y), rect.end, Color(color, 0.72), maxf(1.0, 1.6 * float(zoom)))
			if cy + 1 >= _rows or _territory_at(cx, cy + 1) != code:
				canvas.draw_line(Vector2(rect.position.x, rect.end.y), rect.end, Color(color, 0.72), maxf(1.0, 1.6 * float(zoom)))
	# 势力色小旗（不额外写文字，标签在 labels 层统一画）。
	for f in _map.get("factions", []) as Array:
		var fd: Dictionary = f as Dictionary
		# 小色块仅在图例/页面已有；地图上不猜测位置。


func _territory_at(cx: int, cy: int) -> String:
	if cx < 0 or cy < 0 or cx >= _cols or cy >= _rows:
		return ""
	var rows: Array = _map.get("territory_rows", []) as Array
	if cy >= rows.size():
		return ""
	var row: String = str(rows[cy])
	return row[cx] if cx < row.length() else ""


func _draw_season(canvas: CanvasItem, camera, font: Font = null) -> void:
	var sd: Dictionary = _seasons.get(_season_key, {}) as Dictionary
	if sd.is_empty():
		return
	var c: Color = _parse_color(str(sd.get("overlay_color", "#ffffff")))
	var alpha: float = float(sd.get("overlay_alpha", 0.0))
	if alpha > 0.0:
		canvas.draw_rect(Rect2(Vector2.ZERO, camera.viewport_size_px), Color(c, clampf(alpha, 0.0, 0.3)))
	# 季节天气标记：左下角的小徽标（占位、非正式天象/历法数据）。
	# 季候层位于 labels/选中层之前，因此文字与选中态总在其上方，不会被徽标压住。
	var label: String = str(sd.get("label", ""))
	var weather: String = str(sd.get("weather", ""))
	var symbol: String = str(sd.get("weather_symbol", ""))
	var text: String = ""
	if label != "" and weather != "":
		text = "%s · %s%s" % [label, weather, ("「%s」" % symbol) if symbol != "" else ""]
	elif weather != "":
		text = weather
	if text.is_empty():
		return
	var f: Font = font if font != null else ThemeDB.fallback_font
	var fs: int = SEASON_BADGE_FONT_PX
	var ts: Vector2 = f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
	var pad_x: float = 9.0
	var pad_y: float = 5.0
	var badge_size: Vector2 = Vector2(ts.x + pad_x * 2.0, ts.y + pad_y * 2.0)
	var badge: Rect2 = Rect2(Vector2(12.0, camera.viewport_size_px.y - badge_size.y - 12.0), badge_size)
	canvas.draw_rect(badge, Color(0.035, 0.065, 0.10, 0.86))
	canvas.draw_rect(badge, Color(c, 0.72), false, 1.0)
	canvas.draw_string(f, Vector2(badge.position.x + pad_x, badge.position.y + pad_y + f.get_ascent(fs)), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.95, 0.92, 0.84, 0.96))


func _draw_ferries(canvas: CanvasItem, camera) -> void:
	if not bool(_layers.get("water", true)):
		return
	var zoom: int = int(camera.zoom_level)
	var boat: Color = (_road_palette.get("b", {}) as Dictionary).get("color_value", Color("#cfb07a")) as Color
	for f in _map.get("ferries", []) as Array:
		var fd: Dictionary = f as Dictionary
		var wx: float = (float(int(fd.get("grid_x", 0))) + 0.5) * float(_tile_px)
		var wy: float = (float(int(fd.get("grid_y", 0))) + 0.5) * float(_tile_px)
		var p: Vector2 = camera.world_to_screen(Vector2(wx, wy))
		var half_w: float = 9.0 * float(zoom)
		var half_h: float = 4.0 * float(zoom)
		# 两根短桩 + 一条船影（占位渡口，不画船夫/航行）。
		canvas.draw_line(p + Vector2(-half_w, -half_h), p + Vector2(-half_w, half_h), C_INK, 2.0 * float(zoom))
		canvas.draw_line(p + Vector2(half_w, -half_h), p + Vector2(half_w, half_h), C_INK, 2.0 * float(zoom))
		canvas.draw_rect(Rect2(p + Vector2(-half_w * 0.65, -2.0 * float(zoom)), Vector2(half_w * 1.3, 4.0 * float(zoom))), boat)
		canvas.draw_line(p + Vector2(-half_w * 0.65, 0), p + Vector2(half_w * 0.65, 0), C_INK, 1.0 * float(zoom))


func _tile_center_screen(camera, cx: int, cy: int) -> Vector2:
	return camera.world_to_screen(Vector2((float(cx) + 0.5) * float(_tile_px), (float(cy) + 0.5) * float(_tile_px)))


func _draw_markers_for_layer(canvas: CanvasItem, camera, layer_id: String, viewport: Vector2) -> void:
	var zoom: int = int(camera.zoom_level)
	var s: float = float(zoom)
	for e in _entities:
		var ent: Dictionary = e as Dictionary
		if layer_of_entity(ent) != layer_id:
			continue
		var p: Vector2 = _tile_center_screen(camera, int(ent.get("grid_x", 0)), int(ent.get("grid_y", 0)))
		if p.x < -40.0 * s or p.y < -40.0 * s or p.x > viewport.x + 40.0 * s or p.y > viewport.y + 40.0 * s:
			continue
		_draw_entity_marker(canvas, ent, p, s)


func _draw_entity_marker(canvas: CanvasItem, ent: Dictionary, p: Vector2, s: float) -> void:
	var kind: String = str(ent.get("kind", ""))
	var color: Color = kind_color(kind)
	var w: float = maxf(1.0, 1.2 * s)
	match kind:
		"region":
			var pts: PackedVector2Array = PackedVector2Array([p + Vector2(0, -11) * s, p + Vector2(11, 0) * s, p + Vector2(0, 11) * s, p + Vector2(-11, 0) * s])
			canvas.draw_colored_polygon(pts, Color(color, 0.16))
			_draw_closed_outline(canvas, pts, color, 2.0 * s)
			var inner: PackedVector2Array = PackedVector2Array([p + Vector2(0, -4.5) * s, p + Vector2(4.5, 0) * s, p + Vector2(0, 4.5) * s, p + Vector2(-4.5, 0) * s])
			canvas.draw_colored_polygon(inner, color)
		"town":
			var r: Rect2 = Rect2(p - Vector2(6.0, 6.0) * s, Vector2(12.0, 12.0) * s)
			canvas.draw_rect(r.grow(1.4 * s), C_INK)
			canvas.draw_rect(r, color)
			canvas.draw_rect(Rect2(p - Vector2(2.0, 2.0) * s, Vector2(4.0, 4.0) * s), C_INK)
		"village":
			canvas.draw_circle(p, 5.3 * s, C_INK)
			canvas.draw_circle(p, 4.0 * s, color)
			canvas.draw_circle(p, 1.2 * s, C_INK)
		"field":
			var pts2: PackedVector2Array = PackedVector2Array([p + Vector2(0, -3.3) * s, p + Vector2(3.3, 0) * s, p + Vector2(0, 3.3) * s, p + Vector2(-3.3, 0) * s])
			canvas.draw_colored_polygon(pts2, C_INK)
			var pts3: PackedVector2Array = PackedVector2Array([p + Vector2(0, -2.1) * s, p + Vector2(2.1, 0) * s, p + Vector2(0, 2.1) * s, p + Vector2(-2.1, 0) * s])
			canvas.draw_colored_polygon(pts3, color)
		"project":
			var pr: Rect2 = Rect2(p - Vector2(6.0, 6.0) * s, Vector2(12.0, 12.0) * s)
			canvas.draw_rect(pr.grow(1.4 * s), C_INK)
			canvas.draw_rect(pr, Color(color, 0.32))
			canvas.draw_rect(pr.grow(-1.2 * s), Color("#ffe0ba"), false, maxf(1.2, 1.6 * s))
			canvas.draw_rect(Rect2(p - Vector2(2.8, 2.8) * s, Vector2(5.6, 5.6) * s), color)
			# 进度条（仅占位进度；夹紧 0..100）。
			var prg: float = clampf(float(ent.get("progress", 0.0)), 0.0, 100.0) / 100.0
			var bar_w: float = 18.0 * s
			var bar_h: float = 3.0 * s
			var bar_pos: Vector2 = p + Vector2(-bar_w * 0.5, 9.0 * s)
			canvas.draw_rect(Rect2(bar_pos - Vector2(1.0, 1.0) * s, Vector2(bar_w + 2.0 * s, bar_h + 2.0 * s)), C_INK)
			canvas.draw_rect(Rect2(bar_pos, Vector2(bar_w, bar_h)), Color(0.12, 0.16, 0.19, 0.95))
			if prg > 0.0:
				canvas.draw_rect(Rect2(bar_pos, Vector2(bar_w * prg, bar_h)), color)
		"mine":
			var tri: PackedVector2Array = PackedVector2Array([p + Vector2(0, -6.5) * s, p + Vector2(6.0, 4.8) * s, p + Vector2(-6.0, 4.8) * s])
			canvas.draw_colored_polygon(tri, color)
			_draw_closed_outline(canvas, tri, C_INK, maxf(1.2, 1.4 * s))
			canvas.draw_colored_polygon(PackedVector2Array([p + Vector2(0, -1.8) * s, p + Vector2(2.2, 2.2) * s, p + Vector2(-2.2, 2.2) * s]), C_INK)
		"workshop":
			var dia: PackedVector2Array = PackedVector2Array([p + Vector2(0, -6.2) * s, p + Vector2(6.2, 0) * s, p + Vector2(0, 6.2) * s, p + Vector2(-6.2, 0) * s])
			_draw_closed_outline(canvas, dia, C_INK, maxf(1.8, 2.6 * s))
			canvas.draw_colored_polygon(dia, color)
			var dia2: PackedVector2Array = PackedVector2Array([p + Vector2(0, -2.0) * s, p + Vector2(2.0, 0) * s, p + Vector2(0, 2.0) * s, p + Vector2(-2.0, 0) * s])
			canvas.draw_colored_polygon(dia2, C_INK)
		"pasture":
			canvas.draw_circle(p, 5.8 * s, C_INK)
			canvas.draw_circle(p, 4.5 * s, color)
			canvas.draw_arc(p, 2.4 * s, 0.0, TAU, 12, C_INK, maxf(1.0, 1.2 * s))
		"convoy":
			var arrow: PackedVector2Array = PackedVector2Array([p + Vector2(-5.8, -4.4) * s, p + Vector2(6.0, 0) * s, p + Vector2(-5.8, 4.4) * s])
			_draw_closed_outline(canvas, arrow, C_INK, maxf(1.6, 2.4 * s))
			canvas.draw_colored_polygon(arrow, color)
			canvas.draw_circle(p + Vector2(-1.2, 0) * s, maxf(1.0, 1.25 * s), C_INK)
		"caravan":
			var hex: PackedVector2Array = _regular_polygon(p, 5.6 * s, 6, PI / 6.0)
			_draw_closed_outline(canvas, hex, C_INK, maxf(1.6, 2.2 * s))
			canvas.draw_colored_polygon(hex, color)
			canvas.draw_rect(Rect2(p - Vector2(1.5, 1.5) * s, Vector2(3.0, 3.0) * s), C_INK)
		"army":
			var shield: PackedVector2Array = PackedVector2Array([p + Vector2(-5.4, -5.5) * s, p + Vector2(5.4, -5.5) * s, p + Vector2(5.4, 1.2) * s, p + Vector2(0, 6.5) * s, p + Vector2(-5.4, 1.2) * s])
			canvas.draw_colored_polygon(shield, color)
			_draw_closed_outline(canvas, shield, C_INK, maxf(1.2, 1.4 * s))
			canvas.draw_line(p + Vector2(-2.4, -0.5) * s, p + Vector2(0, 2.0) * s, C_INK, maxf(1.2, 1.4 * s))
			canvas.draw_line(p + Vector2(2.4, -0.5) * s, p + Vector2(0, 2.0) * s, C_INK, maxf(1.2, 1.4 * s))
		"official":
			var orr: Rect2 = Rect2(p - Vector2(3.6, 5.6) * s, Vector2(7.2, 11.2) * s)
			canvas.draw_rect(orr.grow(1.2 * s), C_INK)
			canvas.draw_rect(orr, color)
			canvas.draw_rect(Rect2(p + Vector2(-2.6, -3.6) * s, Vector2(5.2, 2.0) * s), C_INK)
			canvas.draw_line(p + Vector2(0, 0) * s, p + Vector2(0, 4.4) * s, C_INK, maxf(1.0, 1.2 * s))
		_:
			canvas.draw_circle(p, 4.0 * s, C_INK)
			canvas.draw_circle(p, 3.0 * s, color)
	if bool(ent.get("alert", false)):
		canvas.draw_arc(p, 11.5 * s, 0.0, TAU, 20, C_ALERT, maxf(1.4, 1.8 * s))


func _regular_polygon(center: Vector2, radius: float, sides: int, rotation: float) -> PackedVector2Array:
	var pts: PackedVector2Array = PackedVector2Array()
	for i in range(sides):
		var a: float = rotation + TAU * float(i) / float(sides)
		pts.append(center + Vector2(cos(a), sin(a)) * radius)
	return pts


func _draw_closed_outline(canvas: CanvasItem, pts: PackedVector2Array, color: Color, width: float) -> void:
	if pts.size() < 2:
		return
	var closed: PackedVector2Array = PackedVector2Array()
	for p in pts:
		closed.append(p)
	closed.append(pts[0])
	canvas.draw_polyline(closed, color, width)


func _draw_labels(canvas: CanvasItem, camera, font: Font, viewport: Vector2) -> void:
	if font == null:
		return
	var zoom: int = int(camera.zoom_level)
	var s: float = float(zoom)
	var fs: int = label_font_px(zoom)
	for e in _entities:
		var ent: Dictionary = e as Dictionary
		var text: String = str(ent.get("label", ""))
		if text.is_empty():
			continue
		var kind: String = str(ent.get("kind", ""))
		if not _layer_visible_for_entity(ent):
			continue
		var p: Vector2 = _tile_center_screen(camera, int(ent.get("grid_x", 0)), int(ent.get("grid_y", 0)))
		if p.x < -80.0 or p.y < -40.0 or p.x > viewport.x + 40.0 or p.y > viewport.y + 40.0:
			continue
		var pos: Vector2 = p + Vector2(10.0 * s, -8.0 * s)
		match kind:
			"region":
				pos = p + Vector2(14.0 * s, -10.0 * s)
			"town":
				pos = p + Vector2(9.0 * s, 4.0 * s)
			"project":
				pos = p + Vector2(10.0 * s, 4.0 * s)
			_:
				pos = p + Vector2(9.0 * s, 4.0 * s)
		var col: Color = C_LABEL
		if kind == "region":
			col = Color("#efd699")
		elif kind == "project":
			col = Color("#ffd0a0")
		elif kind == "town":
			col = Color("#f4ead6")
		canvas.draw_string(font, pos + Vector2(1.2, 1.2), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, C_LABEL_SHADOW)
		canvas.draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)


func label_font_px(zoom: int) -> int:
	return LABEL_FONT_BY_ZOOM[clampi(zoom - 1, 0, LABEL_FONT_BY_ZOOM.size() - 1)]
