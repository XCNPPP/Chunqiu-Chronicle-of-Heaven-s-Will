extends SceneTree
## 开发期画面巡检：真实运行主场景，逐屏截图并走完一局。
## 不替代规则测试；只验证“能启动、能点、能结算、能进终局”以及画面布局。

const SAVE_ABS := "user://meow_chunqiu_save.json"

var main: Control
var _original_save_exists: bool = false
var _original_save: String = ""


func _initialize() -> void:
	call_deferred("_run")


func _frames(count: int = 2) -> void:
	for i in range(count):
		await process_frame


func _shot(name: String) -> void:
	await _frames(3)
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path("res://.preview/%s.png" % name)
	var err: int = img.save_png(path)
	print("SHOT %s %s err=%d" % [name, str(img.get_size()), err])


func _wait(seconds: float) -> void:
	await create_timer(seconds).timeout


func _run() -> void:
	var save_abs: String = ProjectSettings.globalize_path(SAVE_ABS)
	_original_save_exists = FileAccess.file_exists(save_abs)
	if _original_save_exists:
		var f0: FileAccess = FileAccess.open(save_abs, FileAccess.READ)
		_original_save = f0.get_as_text()
		f0.close()
		DirAccess.remove_absolute(save_abs)
	root.size = Vector2i(1280, 820)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://.preview"))
	main = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await _wait(0.4)
	await _shot("01_setup")

	main._start_new_game("chu")
	await _wait(0.15)
	await _shot("02_divination")

	# 第一年：军事、外交立“凶”，经济、教育立“中吉”，采“力行”之筮。
	# 这是楚平王野心与天意错位的合法配置，用来验证“偏差较大 → 乌龙 → 暗龙一闪”。
	main._tiers = {"military": 0, "diplomacy": 0, "economy": 3, "education": 3}
	main._advice_index = 0
	main._render_scene(true)
	await _shot("03_divination_chosen")
	main._on_divination()
	await _wait(0.15)
	await _shot("04_forecast")
	main._enter_govern_offline()
	await _wait(0.15)
	await _shot("05_govern")
	main._on_commit()
	await _wait(0.15)
	await _shot("06_report_top")
	print("YEAR1 wulong=%s gap=%s ending=%s" % [str(main._last_archive.get("wulong")), str(main._last_archive.get("gap")), str(main._last_archive.get("ending"))])
	# 龙在落印后 0.32 秒出现、约 1.2 秒时横过画面中央；抓这一个中间帧。
	await _wait(1.0)
	await _shot("07_wulong_dragon")
	await _wait(1.2)
	main._open_archive()
	await _wait(0.15)
	await _shot("08_archive_modal")
	main._hide_modal()
	await _wait(0.1)

	var guard: int = 0
	while not bool(main.state.get("finished", false)) and guard < 4:
		guard += 1
		if main.mode != "report":
			main.mode = "report"
		main._on_next_after_report()
		await _wait(0.12)
		# 中吉·中吉·中吉·小吉，共 15 点；第二年起沿用，验证能连续走到第三年。
		main._tiers = {"military": 3, "diplomacy": 3, "economy": 3, "education": 2}
		main._advice_index = 1
		main._render_scene(true)
		main._on_divination()
		await _wait(0.1)
		main._enter_govern_offline()
		await _wait(0.12)
		main._on_commit()
		await _wait(0.15)
		print("EXTRA_YEAR guard=%d year=%s wulong=%s gap=%s finished=%s ending=%s" % [guard, str(main._last_archive.get("year")), str(main._last_archive.get("wulong")), str(main._last_archive.get("gap")), str(main.state.get("finished")), str(main.state.get("ending"))])
		await _wait(2.1)
		if main.mode == "report":
			await _shot("09_report_year_%d" % (int(main._last_archive.get("year", 0))))
	if main.mode == "report":
		main._on_next_after_report()
		await _wait(0.2)
	if main.mode == "final":
		await _shot("10_final")
		print("FINAL title=%s" % str(main.state.get("ending", {}).get("title", "")))
	else:
		print("NO_FINAL mode=%s year=%s" % [main.mode, str(main.state.get("year"))])
	await _wait(0.2)
	# 清理巡检存档，避免用户第一次打开时落入测试局。
	if _original_save_exists:
		var f1: FileAccess = FileAccess.open(save_abs, FileAccess.WRITE)
		if f1 != null:
			f1.store_string(_original_save)
			f1.close()
	else:
		DirAccess.remove_absolute(save_abs)
	quit()
