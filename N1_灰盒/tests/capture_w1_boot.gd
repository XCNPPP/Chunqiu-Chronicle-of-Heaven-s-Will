extends SceneTree
## W1 验收取证：加载 W1 归档启动场景并保存一张 1280×720 的启动画面。
## 运行（非 headless）：
##   godot --path N1_灰盒 --script res://tests/capture_w1_boot.gd

const SHOT_PATH := "res://docs/evidence/w1_boot.png"


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://docs/evidence"))
	root.size = Vector2i(1280, 720)
	var packed: PackedScene = load("res://godot/scenes/w1_boot.tscn")
	if packed == null:
		push_error("W1 capture: 无法加载 w1_boot.tscn")
		quit(1)
		return
	var main: Node = packed.instantiate()
	root.add_child(main)
	for i in range(6):
		await process_frame
	await create_timer(0.25).timeout
	# 不是只看 PackedScene 是否非空：脚本解析失败时 packed 仍非空，必须真的挂上脚本并渲染出诊断。
	var main_script: Script = main.get_script() as Script
	var rendered_text: String = _collect_labels_text(main)
	var required_texts: Array[String] = ["就绪", "W1 契约 14/14 可读", "全量 15/15 可读", "每年 360 日", "7 个分域独立"]
	var missing: Array[String] = []
	for token in required_texts:
		if not rendered_text.contains(token):
			missing.append(token)
	if main_script == null or not str(main_script.resource_path).ends_with("godot/scripts/ui/boot_screen.gd") or not missing.is_empty():
		push_error("W1 capture: w1_boot 未挂载脚本或缺少诊断文本；script=%s missing=%s" % [str(main_script.resource_path) if main_script != null else "<null>", str(missing)])
		quit(1)
		return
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


func _collect_labels_text(node: Node) -> String:
	var out: Array[String] = []
	if node is Label:
		out.append((node as Label).text)
	for child in node.get_children():
		var sub: String = _collect_labels_text(child)
		if not sub.is_empty():
			out.append(sub)
	return " ".join(out)
