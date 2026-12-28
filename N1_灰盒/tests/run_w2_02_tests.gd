extends SceneTree
## W2-02 自动测试：只读夹具/schema → 分级渲染器 → MapView 适配 → 预览页图例/图层开关/错误兜底。
## 不读写规则/存档/网络；只用 user:// 临时文件测试“实体上限”错误，测试后删除。

const W2ViewProvider = preload("res://godot/scripts/readmodel/w2_view_provider.gd")
const MapLayerRenderer = preload("res://godot/scripts/ui/map/map_layer_renderer.gd")
const MapView = preload("res://godot/scripts/ui/map/map_view.gd")
const DataCatalog = preload("res://godot/scripts/core/data_catalog.gd")
const SchemaValidator = preload("res://godot/scripts/core/schema_validator.gd")

const SCHEMA_PATH := "res://data/schema/w2_view_model.schema.json"
const LAYERS := ["terrain", "water", "roads", "factions", "economy", "settlements", "projects", "flows", "military", "season", "labels"]
const KINDS := ["region", "town", "village", "official", "field", "mine", "workshop", "pasture", "project", "convoy", "caravan", "army"]

var _passed: int = 0
var _failed: int = 0
var _normal: Dictionary = {}
var _stress: Dictionary = {}
var _schema: Dictionary = {}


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


func _run() -> void:
	print("== W2-02 测试 ==")
	await _test_schema_and_provider()
	await _test_renderer_model()
	await _test_map_view_integration()
	await _test_preview_page()
	await _test_provider_errors()
	print("")
	print("== W2-02 合计：%d 通过，%d 失败 ==" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)


func _test_schema_and_provider() -> void:
	print("-- schema / provider --")
	var raw_schema: Dictionary = DataCatalog.read_json(SCHEMA_PATH)
	_check("W2 视图 schema 可读取", bool(raw_schema.get("ok", false)), str(raw_schema.get("error", "")))
	_schema = raw_schema.get("data", {}) as Dictionary
	var manifest: Dictionary = DataCatalog.load_schema_manifest()
	var manifest_schemas: Dictionary = (manifest.get("data", {}) as Dictionary).get("schemas", {}) as Dictionary
	_check("manifest 登记 W2 视图 schema（W1 14 份仍在 + w2_view_model = 15）", bool(manifest.get("ok", false)) and manifest_schemas.size() == 15 and manifest_schemas.has("w2_view_model") and manifest_schemas.has("state"), str(manifest.get("error", "")))
	var normal_res: Dictionary = W2ViewProvider.load_normal()
	var stress_res: Dictionary = W2ViewProvider.load_stress()
	_check("普通夹具加载成功", bool(normal_res.get("ok", false)), str(normal_res.get("error", "")))
	_check("压力夹具加载成功", bool(stress_res.get("ok", false)), str(stress_res.get("error", "")))
	if not bool(normal_res.get("ok", false)) or not bool(stress_res.get("ok", false)):
		return
	_normal = normal_res
	_stress = stress_res
	var nd: Dictionary = normal_res["data"] as Dictionary
	var sd: Dictionary = stress_res["data"] as Dictionary
	_check("普通夹具 fixture=true / read_only=true / schema_version=1", bool(nd.get("fixture", false)) and bool(nd.get("read_only", false)) and int(nd.get("schema_version", -1)) == 1)
	_check("压力夹具 fixture=true / read_only=true", bool(sd.get("fixture", false)) and bool(sd.get("read_only", false)))
	_check("两份夹具均含 generated_note（生成方式/非正式数据说明）", str(nd.get("generated_note", "")).length() >= 8 and str(sd.get("generated_note", "")).length() >= 8)
	_check("普通夹具 116 个实体、压力夹具 236 个实体", (nd["entities"] as Array).size() == 116 and (sd["entities"] as Array).size() == 236, "%d/%d" % [(nd["entities"] as Array).size(), (sd["entities"] as Array).size()])
	_check("实体数不超过 D-W2-02 硬上限 260", (nd["entities"] as Array).size() <= 260 and (sd["entities"] as Array).size() <= 260)
	var normal_layers: Array = (nd["legend"] as Dictionary)["layers"] as Array
	var normal_kinds: Array = (nd["legend"] as Dictionary)["kinds"] as Array
	_check("普通夹具图例 11 层、12 类标记", normal_layers.size() == 11 and normal_kinds.size() == 12, "%d/%d" % [normal_layers.size(), normal_kinds.size()])
	var layer_ok: bool = true
	for i in range(LAYERS.size()):
		if str((normal_layers[i] as Dictionary).get("id", "")) != LAYERS[i]:
			layer_ok = false
	_check("图例图层顺序与渲染顺序一致（terrain→…→labels）", layer_ok)
	var kinds_ok: bool = true
	for k in KINDS:
		var found: bool = false
		for kd in normal_kinds:
			if str((kd as Dictionary).get("kind", "")) == k:
				found = true
				if not str((kd as Dictionary).get("color", "")).begins_with("#") or str((kd as Dictionary).get("symbol", "")) == "":
					kinds_ok = false
		if not found:
			kinds_ok = false
	_check("12 类实体在夹具图例中均有颜色与形状符号", kinds_ok)
	# ID 唯一、网格坐标合法、kind 已知。
	var ids: Dictionary = {}
	var coords_ok: bool = true
	var kinds_known: bool = true
	for e in nd["entities"] as Array:
		var ent: Dictionary = e as Dictionary
		var eid: String = str(ent.get("id", ""))
		if ids.has(eid):
			ids["__dup__"] = true
		ids[eid] = true
		var gx: int = int(ent.get("grid_x", -1))
		var gy: int = int(ent.get("grid_y", -1))
		if gx < 0 or gx >= 56 or gy < 0 or gy >= 32:
			coords_ok = false
		if not KINDS.has(str(ent.get("kind", ""))):
			kinds_known = false
	_check("普通夹具实体 id 唯一、格坐标在 56×32 内、kind 合法", not ids.has("__dup__") and coords_ok and kinds_known)
	var expected_layer_by_kind: Dictionary = {
		"region": "factions", "town": "settlements", "village": "settlements", "official": "settlements",
		"field": "economy", "mine": "economy", "workshop": "economy", "pasture": "economy",
		"project": "projects", "convoy": "flows", "caravan": "flows", "army": "military",
	}
	var layer_field_ok: bool = true
	for dataset in [nd, sd]:
		for e in dataset["entities"] as Array:
			var ent: Dictionary = e as Dictionary
			if str(ent.get("layer", "")) != str(expected_layer_by_kind.get(str(ent.get("kind", "")), "")):
				layer_field_ok = false
	_check("normal 116 + stress 236 实体均显式带 layer 且与 kind 映射一致", layer_field_ok)
	var map: Dictionary = nd["map"] as Dictionary
	var dv: Dictionary = map.get("default_view", {}) as Dictionary
	_check("夹具地图 56×32、32px、默认视图 (896,512,1×)", int(map.get("cols", 0)) == 56 and int(map.get("rows", 0)) == 32 and int(map.get("tile_px", 0)) == 32 and int(dv.get("center_x", 0)) == 896 and int(dv.get("center_y", 0)) == 512 and int(dv.get("zoom_level", 0)) == 1)
	_check("夹具来源为相对 data/fixtures 路径，不暴露绝对路径", str(normal_res.get("source_path", "")).begins_with("data/fixtures/") and not str(normal_res.get("source_path", "")).contains(":\\"))
	_check("普通与压力夹具 status_strip/pages 存在且为占位", (nd.get("status_strip", {}) as Dictionary).size() > 0 and ((nd.get("pages", {}) as Dictionary).get("items", []) as Array).size() == 8 and ((sd.get("pages", {}) as Dictionary).get("items", []) as Array).size() == 8)
	# 错误夹具（直接 schema 校验）：fixture=false、read_only=false、缺字段、坏枚举、网格越界。
	var validator: SchemaValidator = SchemaValidator.new()
	var bad1: Dictionary = nd.duplicate(true)
	bad1["fixture"] = false
	_check("schema 拒绝 fixture=false", not validator.validate(_schema, bad1).is_empty())
	var bad2: Dictionary = nd.duplicate(true)
	bad2["read_only"] = false
	_check("schema 拒绝 read_only=false", not validator.validate(_schema, bad2).is_empty())
	var bad3: Dictionary = nd.duplicate(true)
	(bad3["map"] as Dictionary).erase("cols")
	_check("schema 拒绝缺少 map.cols", not validator.validate(_schema, bad3).is_empty())
	var bad4: Dictionary = nd.duplicate(true)
	((bad4["entities"] as Array)[0] as Dictionary)["kind"] = "dragon"
	_check("schema 拒绝未知实体 kind", not validator.validate(_schema, bad4).is_empty())
	var bad5: Dictionary = nd.duplicate(true)
	((bad5["entities"] as Array)[0] as Dictionary)["grid_x"] = 56
	_check("schema 拒绝越界 grid_x", not validator.validate(_schema, bad5).is_empty())
	var bad6: Dictionary = nd.duplicate(true)
	(bad6["legend"] as Dictionary)["layers"] = ((bad6["legend"] as Dictionary)["layers"] as Array).slice(0, 5)
	_check("schema 拒绝图例缺少图层", not validator.validate(_schema, bad6).is_empty())
	var bad_note: Dictionary = nd.duplicate(true)
	bad_note.erase("generated_note")
	_check("schema 拒绝缺少 generated_note", not validator.validate(_schema, bad_note).is_empty())


func _test_renderer_model() -> void:
	print("-- renderer model --")
	if _normal.is_empty():
		return
	var nd: Dictionary = _normal["data"] as Dictionary
	var renderer = MapLayerRenderer.new(nd)
	_check("渲染器图层顺序 11 层", renderer.layer_ids() == LAYERS, str(renderer.layer_ids()))
	var reversed_view: Dictionary = nd.duplicate(true)
	((reversed_view["legend"] as Dictionary)["layers"] as Array).reverse()
	var reversed_renderer = MapLayerRenderer.new(reversed_view)
	_check("渲染器固定层序不受夹具 legend.layers 反转影响", reversed_renderer.layer_ids() == LAYERS, str(reversed_renderer.layer_ids()))
	var all_layers: bool = true
	for lid in LAYERS:
		if not renderer.has_layer(lid) or not renderer.is_layer_visible(lid):
			all_layers = false
	_check("初始化全部图层存在且可见", all_layers)
	_check("未知图层切换被拒绝", renderer.set_layer_visible("dragon", false) == false)
	_check("关闭 water 成功且进入隐藏列表", renderer.set_layer_visible("water", false) and not renderer.is_layer_visible("water"))
	_check("再关闭 labels", renderer.set_layer_visible("labels", false) and renderer.hidden_layers() == ["water", "labels"], str(renderer.hidden_layers()))
	renderer.reset_layers()
	_check("reset_layers 恢复全部可见", renderer.hidden_layers().is_empty())
	_check("实体总数 116、类型 12 种、计数和一致", renderer.entity_count() == 116 and (renderer.count_by_kind() as Dictionary).size() == 12 and _sum_dict(renderer.count_by_kind()) == 116, str(renderer.count_by_kind()))
	var mappings: Dictionary = {"region": "factions", "town": "settlements", "field": "economy", "project": "projects", "convoy": "flows", "army": "military"}
	var map_ok: bool = true
	for k in mappings.keys():
		if renderer.layer_of_kind(k) != mappings[k]:
			map_ok = false
	_check("自定义实体归层正确（region/town/field/project/convoy/army）", map_ok)
	var entity_layer_ok: bool = true
	for e in nd["entities"] as Array:
		var ent0: Dictionary = e as Dictionary
		if renderer.layer_of_entity(ent0) != str(mappings.get(str(ent0.get("kind", "")), str(ent0.get("layer", "")))):
			entity_layer_ok = false
	_check("渲染器按实体显式 layer 读取（不再按 kind 静默推导）", entity_layer_ok)
	var labels_ok: bool = true
	var colors_ok: bool = true
	for k in KINDS:
		if renderer.kind_label(k).is_empty():
			labels_ok = false
		var c: Color = renderer.kind_color(k)
		if c.a <= 0.0:
			colors_ok = false
	_check("12 类 kind 都有非空标签与有效颜色", labels_ok and colors_ok)
	_check("渲染器读取 tile_px=32", renderer.tile_px() == 32)
	# 图层开关不改夹具源数据。
	var before_src: Dictionary = nd.duplicate(true)
	renderer.set_layer_visible("terrain", false)
	renderer.set_layer_visible("water", false)
	renderer.set_layer_visible("labels", false)
	renderer.reset_layers()
	_check("图层开关不修改调用方传入的夹具数据", nd == before_src)
	var stress_r = MapLayerRenderer.new(_stress["data"] as Dictionary)
	_check("压力渲染器 236 实体、类型计数和 236", stress_r.entity_count() == 236 and _sum_dict(stress_r.count_by_kind()) == 236, str(stress_r.count_by_kind()))
	var kind_counts: Dictionary = stress_r.count_by_kind()
	_check("压力夹具包含 140 田块、12 工程、8 军队、8 粮队、8 商旅", int(kind_counts.get("field", -1)) == 140 and int(kind_counts.get("project", -1)) == 12 and int(kind_counts.get("army", -1)) == 8 and int(kind_counts.get("convoy", -1)) == 8 and int(kind_counts.get("caravan", -1)) == 8, str(kind_counts))
	# W2-02-02 / W2-02-06：初始 1× 基准视口（W2-01 实测地图区 1214×556，中心 (896,512)）内的可见非地形标记数。
	var stress_data: Dictionary = _stress["data"] as Dictionary
	var visible_markers: int = _count_visible_markers(stress_data, Vector2(896, 512), 1, Vector2(1214, 556))
	_check("压力夹具初始 1× 视口可见非地形标记 ≥220（实为 %d）" % visible_markers, visible_markers >= 220)
	# W2-02-06：四季覆盖色与天气徽标文字由夹具/渲染器驱动；不需要玩家改季节控件。
	var seasons: Dictionary = (nd.get("map", {}) as Dictionary).get("seasons", {}) as Dictionary
	var season_ok: bool = true
	for skey in ["spring", "summer", "autumn", "winter"]:
		var sd: Dictionary = seasons.get(skey, {}) as Dictionary
		if sd.is_empty() or str(sd.get("overlay_color", "")) == "" or float(sd.get("overlay_alpha", 0.0)) <= 0.0 or str(sd.get("weather", "")) == "":
			season_ok = false
	_check("夹具含春夏秋冬四季覆盖色与天气字样", season_ok)
	var season_winter: Dictionary = nd.duplicate(true)
	(season_winter["map"] as Dictionary)["season"] = "winter"
	var season_r = MapLayerRenderer.new(season_winter)
	_check("季候层由夹具 season 驱动（winter → 冬·细雪「雪」）", season_r.season_key() == "winter" and season_r.season_weather_text() == "冬 · 细雪「雪」", season_r.season_weather_text())
	_check("关闭 season 图层只改本地可见性，不改季候键", season_r.set_layer_visible("season", false) and season_r.season_key() == "winter" and not season_r.is_layer_visible("season"))
	# 全部图层关闭后仍可复位。
	for lid in LAYERS:
		stress_r.set_layer_visible(lid, false)
	_check("全部图层可关闭", (stress_r.hidden_layers() as Array).size() == 11)
	stress_r.reset_layers()
	_check("全部图层可复位", (stress_r.hidden_layers() as Array).is_empty())


func _sum_dict(d: Dictionary) -> int:
	var total: int = 0
	for k in d.keys():
		total += int(d[k])
	return total


func _count_visible_markers(view_data: Dictionary, center_world: Vector2, zoom: int, viewport_px: Vector2) -> int:
	var view_rect: Rect2 = Rect2(center_world - viewport_px * 0.5 / float(zoom), viewport_px / float(zoom))
	var n: int = 0
	var tile_px: float = float((view_data.get("map", {}) as Dictionary).get("tile_px", 32))
	for e in view_data.get("entities", []) as Array:
		var ed: Dictionary = e as Dictionary
		var p: Vector2 = Vector2((float(int(ed.get("grid_x", 0))) + 0.5) * tile_px, (float(int(ed.get("grid_y", 0))) + 0.5) * tile_px)
		if view_rect.has_point(p):
			n += 1
	return n


func _test_map_view_integration() -> void:
	print("-- MapView integration --")
	if _normal.is_empty():
		return
	var nd: Dictionary = _normal["data"] as Dictionary
	var view: MapView = MapView.new()
	root.add_child(view)
	view.position = Vector2.ZERO
	view.size = Vector2(900, 600)
	await _frame()
	await _frame()
	_check("W2-02 前 MapView 无视图数据", view.has_view_data() == false)
	view.set_view_data(nd, true)
	_check("MapView 接收夹具后 has_view_data=true", view.has_view_data())
	var info: Dictionary = view.renderer_info()
	_check("MapView 渲染信息：116 实体、11 层、无隐藏层", int(info.get("entity_count", -1)) == 116 and (info.get("layer_order", []) as Array).size() == 11 and (info.get("hidden_layers", []) as Array).is_empty(), str(info))
	_check("夹具 default_view 生效：(896,512) 1×", view.camera.zoom_level == 1 and _approx(view.camera.center_world_px, Vector2(896, 512)), str(view.camera.snapshot_state()))
	_check("MapView.has_layer 对已知/未知图层返回 true/false", view.has_layer("water") and view.has_layer("labels") and not view.has_layer("dragon"))
	_check("MapView.set_layer_visible 关闭 water 返回 true 且状态生效", view.set_layer_visible("water", false) and not view.is_layer_visible("water"))
	_check("MapView 未知图层切换返回 false", view.set_layer_visible("dragon", false) == false)
	view.set_layer_visible("labels", false)
	var hidden: Array = view.renderer_info().get("hidden_layers", []) as Array
	_check("MapView 隐藏列表为 water, labels", hidden == ["water", "labels"], str(hidden))
	view.reset_layers()
	_check("MapView.reset_layers 恢复全部可见", (view.renderer_info().get("hidden_layers", []) as Array).is_empty())
	# 返回副本：修改 view_data 不影响内部渲染数据。
	var copy_data: Dictionary = view.get_view_data()
	(copy_data["entities"] as Array).clear()
	_check("get_view_data 返回深拷贝，清空副本不影响 MapView", int(view.renderer_info().get("entity_count", -1)) == 116)
	# 切换压力夹具。
	view.set_view_data(_stress["data"] as Dictionary, true)
	_check("MapView 切换压力夹具后 236 实体", int(view.renderer_info().get("entity_count", -1)) == 236 and view.camera.zoom_level == 1 and _approx(view.camera.center_world_px, Vector2(896, 512)))
	# 绘制路径在三种缩放下不出现脚本错误（headless 也执行 _draw）。
	for z in [1, 2, 3]:
		if z > 1:
			view.camera.zoom_at_screen_pos(Vector2(450, 300), 1)
		view.set_layer_visible("labels", false)
		view.set_layer_visible("labels", true)
		await _frame()
	_check("压力夹具在 3× 下可绘制且相机档位为 3×", view.camera.zoom_level == 3)
	view.clear_view_data(true)
	_check("clear_view_data 回到 W2-01 占位兜底", view.has_view_data() == false and view.renderer_info().is_empty() and view.has_layer("labels") == false)
	_check("占位兜底相机恢复 (1792×1024, 896,512,1×)", view.camera.zoom_level == 1 and _approx(view.camera.center_world_px, Vector2(896, 512)) and view.camera.world_size_px == Vector2(1792, 1024))
	view.queue_free()
	await _frame()


func _test_preview_page() -> void:
	print("-- preview page --")
	if _normal.is_empty():
		return
	var scene: PackedScene = load("res://godot/scenes/map_preview.tscn") as PackedScene
	var page: Node = scene.instantiate()
	root.add_child(page)
	await _frame()
	await _frame()
	await _frame()
	var map_view: MapView = page.find_child("MapView", true, false) as MapView
	var overlay: Control = page.find_child("LegendOverlay", true, false) as Control
	_check("W2-02 入口页含 MapView 与 LegendOverlay", map_view != null and overlay != null)
	if map_view == null or overlay == null:
		page.queue_free()
		await _frame()
		return
	_check("入口页加载普通夹具：116 实体、has_view_data", map_view.has_view_data() and int(map_view.renderer_info().get("entity_count", -1)) == 116)
	_check("入口页默认相机 (896,512) 1×", map_view.camera.zoom_level == 1 and _approx(map_view.camera.center_world_px, Vector2(896, 512)))
	_check("图例覆叠层仍拦截鼠标（STOP）", overlay.mouse_filter == Control.MOUSE_FILTER_STOP)
	_check("地图仍占主区域（1280×720 基准：宽>1000、高>450）", map_view.size.x > 1000 and map_view.size.y > 450, str(map_view.size))
	var buttons: Dictionary = page.get("_layer_buttons") as Dictionary
	_check("图例含 11 个图层开关，名称/ID 齐全", buttons.size() == 11 and buttons.has("water") and buttons.has("labels"), str(buttons.keys()))
	var all_on: bool = true
	for lid in LAYERS:
		var cb = buttons.get(lid)
		if cb == null or not (cb is CheckBox) or not (cb as CheckBox).button_pressed:
			all_on = false
			break
	_check("11 个图层开关初始全部选中", all_on)
	# 真实切换：取消 water。
	if buttons.has("water"):
		var water_cb: CheckBox = buttons["water"] as CheckBox
		water_cb.button_pressed = false
		await _frame()
		_check("取消勾选 water → MapView 隐藏 water 图层", not map_view.is_layer_visible("water"))
		_check("取消 water 后其余图层仍可见", map_view.is_layer_visible("terrain") and map_view.is_layer_visible("labels"))
		water_cb.button_pressed = true
		await _frame()
		_check("重新勾选 water → MapView 恢复可见", map_view.is_layer_visible("water"))
	# 全关→全开。
	for lid in LAYERS:
		(buttons[lid] as CheckBox).button_pressed = false
	await _frame()
	var hidden_count: int = 0
	for lid in LAYERS:
		if not map_view.is_layer_visible(lid):
			hidden_count += 1
	_check("11 个开关全部取消 → MapView 11 层全部隐藏", hidden_count == 11)
	for lid in LAYERS:
		(buttons[lid] as CheckBox).button_pressed = true
	await _frame()
	_check("11 个开关全部恢复 → MapView 全部可见", (map_view.renderer_info().get("hidden_layers", []) as Array).is_empty())
	# 图例：12 类形状 + 颜色；每行一个色块 + 标签。
	var kind_rows: Array = page.find_children("KindLegend_*", "HBoxContainer", true, false)
	_check("图例含 12 类实体标记（形状+颜色）", kind_rows.size() == 12, str(kind_rows.size()))
	var kind_rows_ok: bool = true
	var seen_kinds: Dictionary = {}
	for row in kind_rows:
		var rh: HBoxContainer = row as HBoxContainer
		if rh.get_child_count() != 2 or not (rh.get_child(0) is ColorRect) or not (rh.get_child(1) is Label):
			kind_rows_ok = false
			continue
		var c: Color = (rh.get_child(0) as ColorRect).color
		if c.a <= 0.0:
			kind_rows_ok = false
		seen_kinds[str(rh.name)] = true
	_check("每类图例都有色块+文字标签，且 12 类无重复", kind_rows_ok and seen_kinds.size() == 12)
	var source_note: Label = page.find_child("SourceNote", true, false) as Label
	var source_text: String = source_note.text if source_note != null else ""
	_check("界面显著标注：占位夹具 / fixture=true / read_only=true / 来源路径", source_text.contains("fixture=true") and source_text.contains("read_only=true") and source_text.contains("w2_demo_view.json"), source_text)
	var fixture_label: Label = page.get("_fixture_label") as Label
	_check("页眉有占位/非真实数据标识", fixture_label != null and fixture_label.text.contains("占位") and fixture_label.text.contains("fixture=true"), fixture_label.text if fixture_label != null else "")
	# 切换到压力夹具 → 236 实体；再切回普通。
	var switch_ok: bool = bool(page.call("load_fixture_by_name", "stress"))
	await _frame()
	await _frame()
	_check("页面切换到压力夹具：236 实体、相机重置 (896,512)", switch_ok and int(map_view.renderer_info().get("entity_count", -1)) == 236 and _approx(map_view.camera.center_world_px, Vector2(896, 512)) and map_view.camera.zoom_level == 1)
	var stress_buttons: Dictionary = page.get("_layer_buttons") as Dictionary
	var stress_buttons_ok: bool = stress_buttons.size() == 11
	for lid in LAYERS:
		if not (stress_buttons[lid] as CheckBox).button_pressed:
			stress_buttons_ok = false
	_check("切换压力夹具后图层开关重建且默认全部选中", stress_buttons_ok)
	var stress_note: Label = page.find_child("SourceNote", true, false) as Label
	_check("切换后来源标注更新为压力夹具", stress_note != null and stress_note.text.contains("w2_stress_view.json"), stress_note.text if stress_note != null else "")
	var back_ok: bool = bool(page.call("load_fixture_by_name", "normal"))
	await _frame()
	await _frame()
	_check("切回普通夹具：116 实体、来源恢复", back_ok and int(map_view.renderer_info().get("entity_count", -1)) == 116 and (page.find_child("SourceNote", true, false) as Label).text.contains("w2_demo_view.json"))
	# 错误夹具名：失败但不崩溃；页面显示失败标识；随后仍可恢复普通夹具。
	var bad_name_ok: bool = bool(page.call("load_fixture_by_name", "does_not_exist"))
	await _frame()
	_check("未知夹具名返回 false、清空地图数据、页眉显示加载失败", bad_name_ok == false and map_view.has_view_data() == false and (page.get("_fixture_label") as Label).text.contains("加载失败"))
	var recover_ok: bool = bool(page.call("load_fixture_by_name", "normal"))
	await _frame()
	await _frame()
	_check("错误后可恢复普通夹具", recover_ok and map_view.has_view_data() and int(map_view.renderer_info().get("entity_count", -1)) == 116)
	page.queue_free()
	await _frame()


func _test_provider_errors() -> void:
	print("-- provider errors --")
	if _normal.is_empty():
		return
	var missing: Dictionary = W2ViewProvider.load_fixture("res://data/fixtures/no_such_w2_fixture.json")
	_check("缺失夹具文件返回 ok=false 与错误说明", bool(missing.get("ok", true)) == false and not str(missing.get("error", "")).is_empty(), str(missing.get("error", "")))
	# 实体超过 260：写一个临时 user:// 夹具（schema 自身允许 261 项，但 provider 必须拒绝）。
	var over: Dictionary = _normal["data"].duplicate(true)
	var template: Dictionary = ((_normal["data"] as Dictionary)["entities"] as Array)[0].duplicate(true)
	var entities: Array = []
	for i in range(261):
		var copy: Dictionary = template.duplicate(true)
		copy["id"] = "region_over_%03d" % i
		entities.append(copy)
	over["entities"] = entities
	# 保持地图/图例/页面结构不变；region 的 owner_id/label 均可重复。
	var tmp_path: String = "user://w2_over_limit_test.json"
	var f: FileAccess = FileAccess.open(tmp_path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(over))
		f.close()
		var over_res: Dictionary = W2ViewProvider.load_fixture(tmp_path)
		_check("超过 260 实体的夹具被 provider 拒绝", bool(over_res.get("ok", true)) == false and str(over_res.get("error", "")).contains("260"), str(over_res.get("error", "")))
		DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp_path))
	else:
		_check("可创建临时夹具用于上限测试", false, "无法打开临时文件")
	# 错误 schema 夹具（fixture=false）通过临时文件加载也应被 provider 拒绝。
	var wrong_flag: Dictionary = _normal["data"].duplicate(true)
	wrong_flag["fixture"] = false
	var tmp2: String = "user://w2_bad_flag_test.json"
	var f2: FileAccess = FileAccess.open(tmp2, FileAccess.WRITE)
	if f2 != null:
		f2.store_string(JSON.stringify(wrong_flag))
		f2.close()
		var bad_res: Dictionary = W2ViewProvider.load_fixture(tmp2)
		_check("fixture=false 的夹具文件被 provider 拒绝", bool(bad_res.get("ok", true)) == false and str(bad_res.get("error", "")).contains("w2_view_model.schema.json"), str(bad_res.get("error", "")))
		DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp2))
	else:
		_check("可创建临时夹具用于坏标志测试", false, "无法打开临时文件")
	# --- provider 独立读取（深拷贝）与 P1/P2 语义拒绝回归 ---
	var deep_a: Dictionary = W2ViewProvider.load_normal()
	var deep_b: Dictionary = W2ViewProvider.load_normal()
	if bool(deep_a.get("ok", false)) and bool(deep_b.get("ok", false)):
		var baseline_name: String = str(((((deep_a["data"] as Dictionary)["entities"] as Array)[0]) as Dictionary).get("name", ""))
		(((deep_a["data"] as Dictionary)["entities"] as Array)[0] as Dictionary)["name"] = "被调用方篡改"
		var deep_c: Dictionary = W2ViewProvider.load_normal()
		var orig_name_b: String = str(((((deep_b["data"] as Dictionary)["entities"] as Array)[0]) as Dictionary).get("name", ""))
		var orig_name_c: String = str(((((deep_c["data"] as Dictionary)["entities"] as Array)[0]) as Dictionary).get("name", ""))
		_check("provider 每次返回独立新对象，副本被改不影响另一次读取/夹具源", not baseline_name.is_empty() and baseline_name != "被调用方篡改" and orig_name_b == baseline_name and orig_name_c == baseline_name, orig_name_b + " / " + orig_name_c)
	var bad_json: Dictionary = _provider_temp_result("{not valid json")
	_check("provider 拒绝坏 JSON 并返回可读错误", not bool(bad_json.get("ok", true)) and str(bad_json.get("error", "")).contains("JSON"), str(bad_json.get("error", "")))
	var bad_ver: Dictionary = _normal["data"].duplicate(true)
	bad_ver["schema_version"] = 99
	_check_provider_rejects("provider 拒绝 schema_version=99", bad_ver, "w2_view_model.schema.json")
	var missing_layer: Dictionary = _normal["data"].duplicate(true)
	((missing_layer["entities"] as Array)[0] as Dictionary).erase("layer")
	_check_provider_rejects("provider 因实体缺 layer 拒绝", missing_layer, "w2_view_model.schema.json")
	var unknown_kind: Dictionary = _normal["data"].duplicate(true)
	((unknown_kind["entities"] as Array)[0] as Dictionary)["kind"] = "dragon"
	_check_provider_rejects("provider 拒绝未知实体 kind", unknown_kind, "w2_view_model.schema.json")
	var out_of_grid: Dictionary = _normal["data"].duplicate(true)
	((out_of_grid["entities"] as Array)[0] as Dictionary)["grid_x"] = 56
	_check_provider_rejects("provider 拒绝越界 grid_x", out_of_grid, "w2_view_model.schema.json")
	var layer_mismatch: Dictionary = _normal["data"].duplicate(true)
	((layer_mismatch["entities"] as Array)[0] as Dictionary)["layer"] = "economy"
	_check_provider_rejects("provider 拒绝 entity.layer 与 kind 不匹配", layer_mismatch, "layer 与 kind 不匹配")
	var dup_id: Dictionary = _normal["data"].duplicate(true)
	((dup_id["entities"] as Array)[1] as Dictionary)["id"] = str(((dup_id["entities"] as Array)[0] as Dictionary).get("id", ""))
	_check_provider_rejects("provider 拒绝实体 id 重复", dup_id, "实体 id 重复")
	var dup_kind: Dictionary = _normal["data"].duplicate(true)
	var dk_kinds: Array = (dup_kind["legend"] as Dictionary)["kinds"] as Array
	(dk_kinds[1] as Dictionary)["kind"] = str((dk_kinds[0] as Dictionary).get("kind", ""))
	_check_provider_rejects("provider 拒绝图例 kinds 重复", dup_kind, "图例 kinds 必须唯一")
	var dup_layer: Dictionary = _normal["data"].duplicate(true)
	var dl_layers: Array = (dup_layer["legend"] as Dictionary)["layers"] as Array
	(dl_layers[1] as Dictionary)["id"] = str((dl_layers[0] as Dictionary).get("id", ""))
	_check_provider_rejects("provider 拒绝图例 layers 重复/乱序", dup_layer, "图例 layers 必须按固定顺序")
	var reversed_layers: Dictionary = _normal["data"].duplicate(true)
	((reversed_layers["legend"] as Dictionary)["layers"] as Array).reverse()
	_check_provider_rejects("provider 拒绝图例 layers 反转", reversed_layers, "图例 layers 必须按固定顺序")
	var dup_page: Dictionary = _normal["data"].duplicate(true)
	(((dup_page["pages"] as Dictionary)["items"] as Array)[1] as Dictionary)["id"] = "overview"
	_check_provider_rejects("provider 拒绝重复页面 id", dup_page, "pages 页面 id 重复")
	var bad_anchor: Dictionary = _normal["data"].duplicate(true)
	for item in bad_anchor["entities"] as Array:
		var ent_a: Dictionary = item as Dictionary
		if not str(ent_a.get("anchor_id", "")).is_empty():
			ent_a["anchor_id"] = "missing_anchor"
			break
	_check_provider_rejects("provider 拒绝 anchor_id 悬空引用", bad_anchor, "anchor_id 引用未知实体")
	var bad_owner: Dictionary = _normal["data"].duplicate(true)
	((bad_owner["entities"] as Array)[0] as Dictionary)["owner_id"] = "ZZ"
	_check_provider_rejects("provider 拒绝 owner_id 未知势力引用", bad_owner, "owner_id 引用未知势力")
	var self_anchor: Dictionary = _normal["data"].duplicate(true)
	var sa_ent: Dictionary = (self_anchor["entities"] as Array)[0] as Dictionary
	sa_ent["anchor_id"] = str(sa_ent.get("id", ""))
	_check_provider_rejects("provider 拒绝实体 anchor_id 指向自身", self_anchor, "不能指向自身")


func _provider_temp_result(text: String) -> Dictionary:
	var tmp_path: String = "user://w2_neg_%d_%d.json" % [OS.get_process_id(), Time.get_ticks_usec()]
	var f: FileAccess = FileAccess.open(tmp_path, FileAccess.WRITE)
	if f == null:
		return {"ok": true, "error": "无法打开临时夹具"}
	f.store_string(text)
	f.close()
	var res: Dictionary = W2ViewProvider.load_fixture(tmp_path)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp_path))
	return res


func _check_provider_rejects(label: String, data: Variant, keyword: String) -> void:
	var res: Dictionary = _provider_temp_result(JSON.stringify(data))
	var rejected: bool = not bool(res.get("ok", true)) and not str(res.get("error", "")).is_empty()
	if keyword != "":
		rejected = rejected and str(res.get("error", "")).contains(keyword)
	_check(label, rejected, str(res.get("error", "")))


func _approx(a: Vector2, b: Vector2, tol: float = 0.001) -> bool:
	return absf(a.x - b.x) <= tol and absf(a.y - b.y) <= tol
