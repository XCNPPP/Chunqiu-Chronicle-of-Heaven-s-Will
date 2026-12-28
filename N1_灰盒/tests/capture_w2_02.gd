extends SceneTree
## W2-02 页面截图（非 headless）：普通夹具、2×、压力夹具、压力夹具关 water+labels。
## 只实例化只读预览页，不读规则、不写存档。

const EVIDENCE_DIR := "res://docs/W2_2D灰盒地图与只读界面/evidence"
const W2ViewProvider = preload("res://godot/scripts/readmodel/w2_view_provider.gd")
var _page: Node


func _initialize() -> void:
	call_deferred("_run")


func _frames(count: int = 3) -> void:
	for i in range(count):
		await process_frame


func _shot(name: String) -> void:
	await _frames(3)
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path("%s/%s.png" % [EVIDENCE_DIR, name])
	var err: int = img.save_png(path)
	print("SHOT %s %s err=%d" % [name, str(img.get_size()), err])


func _run() -> void:
	root.size = Vector2i(1280, 720)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(EVIDENCE_DIR))
	_page = (load("res://godot/scenes/map_preview.tscn") as PackedScene).instantiate()
	root.add_child(_page)
	await _frames(5)
	var map_view = _page.find_child("MapView", true, false)
	print("NORMAL entities=%d hidden=%s zoom=%s center=%s" % [int(map_view.renderer_info().get("entity_count", -1)), str(map_view.renderer_info().get("hidden_layers", [])), str(map_view.camera.zoom_level), str(map_view.camera.center_world_px)])
	await _shot("w2_02_normal_1x")
	# 2×：模拟视口中心上滚一档（只动 UI 相机，不碰夹具）。
	map_view.camera.zoom_at_screen_pos(map_view.size * 0.5, 1)
	await _frames(3)
	print("ZOOM2 zoom=%s center=%s" % [str(map_view.camera.zoom_level), str(map_view.camera.center_world_px)])
	await _shot("w2_02_normal_2x")
	# 四季：仅由测试数据副本改 map.season 驱动，没有玩家改季节的控件。
	for skey in ["spring", "summer", "autumn", "winter"]:
		var res: Dictionary = W2ViewProvider.load_normal()
		var season_data: Dictionary = (res["data"] as Dictionary).duplicate(true)
		(season_data["map"] as Dictionary)["season"] = skey
		(season_data["map"] as Dictionary)["id"] = "%s · season=%s（测试驱动）" % [str((season_data["map"] as Dictionary).get("id", "w2_demo_map")), skey]
		_page.call("_apply_fixture", {"ok": true, "data": season_data, "source_path": "data/fixtures/w2_demo_view.json · 四季测试副本 · season=%s" % skey})
		await _frames(4)
		print("SEASON %s weather=%s" % [skey, map_view.renderer_info().get("season_weather_text", "?")])
		await _shot("w2_02_season_%s" % skey)
	# 压力夹具：通过页面按钮逻辑切换（重建开关，相机回默认）。
	_page.call("load_fixture_by_name", "stress")
	await _frames(5)
	print("STRESS entities=%d hidden=%s zoom=%s center=%s" % [int(map_view.renderer_info().get("entity_count", -1)), str(map_view.renderer_info().get("hidden_layers", [])), str(map_view.camera.zoom_level), str(map_view.camera.center_world_px)])
	await _shot("w2_02_stress_1x")
	# 关闭 water 与 labels：验证图层独立开关和地图即时重绘。
	var buttons: Dictionary = _page.get("_layer_buttons") as Dictionary
	(buttons["water"] as CheckBox).button_pressed = false
	(buttons["labels"] as CheckBox).button_pressed = false
	await _frames(4)
	print("STRESS_OFF hidden=%s" % str(map_view.renderer_info().get("hidden_layers", [])))
	await _shot("w2_02_stress_water_labels_off")
	(buttons["water"] as CheckBox).button_pressed = true
	(buttons["labels"] as CheckBox).button_pressed = true
	await _frames(2)
	_page.queue_free()
	await _frames(2)
	quit(0)
