extends SceneTree
## W1 验收取证：加载独立主场景并保存一张 1280×720 的启动画面。
## 运行（非 headless）：
##   godot --path N1_灰盒 --script res://tests/capture_w1_boot.gd

const SHOT_PATH := "res://docs/evidence/w1_boot.png"


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://docs/evidence"))
	root.size = Vector2i(1280, 720)
	var packed: PackedScene = load("res://godot/main.tscn")
	if packed == null:
		push_error("W1 capture: 无法加载 main.tscn")
		quit(1)
		return
	var main: Node = packed.instantiate()
	root.add_child(main)
	for i in range(6):
		await process_frame
	await create_timer(0.25).timeout
	var img: Image = root.get_texture().get_image()
	if img == null:
		push_error("W1 capture: 无法取得根视口截图")
		quit(1)
		return
	var abs_path: String = ProjectSettings.globalize_path(SHOT_PATH)
	var err: int = img.save_png(abs_path)
	print("W1_BOOT_SHOT %s size=%s err=%d" % [SHOT_PATH, str(img.get_size()), err])
	main.queue_free()
	await process_frame
	quit(0 if err == OK else 1)
