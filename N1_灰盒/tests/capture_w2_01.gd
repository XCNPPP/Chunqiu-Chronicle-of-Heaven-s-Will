extends SceneTree
## W2-01 渲染截图：真实窗口（非 headless）渲染 1280×720 预览页 → 1×/2×/3× 三张证据图。

const EVIDENCE_DIR := "res://docs/W2_2D灰盒地图与只读界面/evidence"
const MapView = preload("res://godot/scripts/ui/map/map_view.gd")


func _initialize() -> void:
	call_deferred("_run")


func _shot(name: String) -> void:
	for i in range(4):
		await process_frame
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path("%s/%s.png" % [EVIDENCE_DIR, name])
	var err: int = img.save_png(path)
	print("SHOT %s %s err=%d path=%s" % [name, str(img.get_size()), err, path])


func _run() -> void:
	root.size = Vector2i(1280, 720)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(EVIDENCE_DIR))
	var page: Control = (load("res://godot/scenes/map_preview.tscn") as PackedScene).instantiate() as Control
	root.add_child(page)
	for i in range(8):
		await process_frame
	var map_view: MapView = page.find_child("MapView", true, false) as MapView
	print("WINDOW root=%s page=%s map=%s zoom=%d center=%s" % [str(root.size), str(page.size), str(map_view.size), map_view.camera.zoom_level, str(map_view.camera.center_world_px)])
	await _shot("w2_map_w2-01_zoom1")

	var anchor: Vector2 = Vector2(map_view.size.x * 0.55, map_view.size.y * 0.45)
	map_view.camera.zoom_at_screen_pos(anchor, 1)
	print("ZOOM2 zoom=%d center=%s" % [map_view.camera.zoom_level, str(map_view.camera.center_world_px)])
	await _shot("w2_map_w2-01_zoom2")

	map_view.camera.zoom_at_screen_pos(anchor, 1)
	print("ZOOM3 zoom=%d center=%s" % [map_view.camera.zoom_level, str(map_view.camera.center_world_px)])
	await _shot("w2_map_w2-01_zoom3")

	page.queue_free()
	await process_frame
	quit(0)
