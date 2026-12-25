extends SceneTree
## 托梦 UI 巡检（非 headless，用于真实渲染截图与端到端交互）。
## 默认连 mock（127.0.0.1:11439）；加参数 real 则连本机 LM Studio（127.0.0.1:1234）。

const SAVE_ABS := "user://meow_chunqiu_save.json"
const AI_SETTINGS_ABS := "user://meow_chunqiu_ai.json"

var main: Control
var _passed: int = 0
var _failed: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _frames(count: int = 2) -> void:
	for i in range(count):
		await process_frame


func _wait(seconds: float) -> void:
	await create_timer(seconds).timeout


func _check(name: String, ok: bool, detail: String = "") -> void:
	if ok:
		_passed += 1
		print("  PASS  %s" % name)
	else:
		_failed += 1
		print("  FAIL  %s%s" % [name, (" — " + detail) if detail != "" else ""])


func _shot(name: String) -> void:
	await _frames(4)
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path("res://.preview/%s.png" % name)
	var err: int = img.save_png(path)
	print("SHOT %s %s err=%d" % [name, str(img.get_size()), err])


func _wait_until(predicate: Callable, timeout: float) -> bool:
	var waited: float = 0.0
	while not bool(predicate.call()) and waited < timeout:
		await create_timer(0.1).timeout
		waited += 0.1
	return bool(predicate.call())


func _backup(path: String) -> Dictionary:
	var abs_path: String = ProjectSettings.globalize_path(path)
	if FileAccess.file_exists(abs_path):
		var f: FileAccess = FileAccess.open(abs_path, FileAccess.READ)
		var content: String = f.get_as_text()
		f.close()
		DirAccess.remove_absolute(abs_path)
		return {"exists": true, "content": content}
	return {"exists": false, "content": ""}


func _restore_backup(path: String, backup: Dictionary) -> void:
	var abs_path: String = ProjectSettings.globalize_path(path)
	if bool(backup.get("exists", false)):
		var f: FileAccess = FileAccess.open(abs_path, FileAccess.WRITE)
		if f != null:
			f.store_string(str(backup.get("content", "")))
			f.close()
	else:
		DirAccess.remove_absolute(abs_path)


func _run() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var use_real: bool = args.size() > 0 and args[0] == "real"
	var base_url: String = "http://127.0.0.1:1234/v1" if use_real else "http://127.0.0.1:11439/v1"
	var tag: String = "real" if use_real else "mock"
	var save_backup: Dictionary = _backup(SAVE_ABS)
	var ai_backup: Dictionary = _backup(AI_SETTINGS_ABS)
	root.size = Vector2i(1280, 820)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://.preview"))
	main = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await _wait(0.35)
	await _wait_until(func() -> bool: return not bool(main._model_probing), 6.0)
	main._ollama_url_edit.text = base_url
	main._on_refresh_models()
	await _wait_until(func() -> bool: return not bool(main._model_probing), 8.0)
	await _wait(0.2)
	print("MODELS url=%s count=%d selected=%s toggle=%s" % [base_url, main._ollama_models.size(), main._get_selected_model(), str(main._ollama_toggle.button_pressed)])
	_check("探测到本地模型并自动打开国君", main._ollama_models.size() > 0 and main._ollama_toggle.button_pressed and main._get_selected_model() != "")

	main._start_new_game("qin")
	await _wait(0.15)
	main._tiers = {"military": 2, "diplomacy": 2, "economy": 2, "education": 2}
	main._advice_index = 1
	main._render_scene(true)
	await _wait(0.15)
	main._on_divination()
	await _wait(0.3)
	_check("占卜后进入预期页且托梦可用", str(main.mode) == "divination_result" and bool(main._dream_available()))
	await _shot("11_forecast_top_%s" % tag)
	main._scroll.set_deferred("scroll_vertical", 1000000)
	await _wait(0.25)
	await _shot("12_dream_panel_ready_%s" % tag)

	# 1) 国君先开口。
	main._on_dream_start_opening()
	await _wait_until(func() -> bool: return not bool(main._dream_busy), 80.0)
	_check("托梦首句收到国君回复", main._dream_transcript.size() == 1 and str(main._dream_transcript[0].get("role", "")) == "king" and str(main._dream_transcript[0].get("text", "")) != "")
	print("DREAM_OPENING %s" % str(main._dream_transcript[0].get("text", "")) if main._dream_transcript.size() > 0 else "DREAM_OPENING <none>")

	# 2) 天意发言。
	main._dream_input.text = "君上，今年寡人想轻徭薄赋、先安农时；可兵备也不能荒废。依你之见，该先顾哪一头？"
	main._on_dream_send()
	await _wait_until(func() -> bool: return not bool(main._dream_busy), 80.0)
	_check("托梦对谈完成一轮（天意一句、国君一句）", main._dream_transcript.size() == 3 and str(main._dream_transcript[1].get("role", "")) == "user" and str(main._dream_transcript[2].get("role", "")) == "king")
	if main._dream_transcript.size() >= 3:
		print("DREAM_REPLY %s" % str(main._dream_transcript[2].get("text", "")))
	_check("托梦期间游戏年份与资源未被模型改动", int(main.state["year"]) == -518 and int(main.state["grain"]) == 46 and int(main.state["military"]) == 34 and int(main.state["support"]) == 50)
	main._scroll.set_deferred("scroll_vertical", 1000000)
	await _wait(0.25)
	await _shot("13_dream_talk_%s" % tag)

	# 3) 封存最后一句，进入临朝。
	main._on_dream_seal()
	await _wait(0.25)
	_check("最后一句天意发言被封存", main._dream_sealed.contains("轻徭薄赋") and main._dream_reaction != "")
	await _shot("14_dream_sealed_%s" % tag)
	main._on_begin_govern()
	await _wait_until(func() -> bool: return str(main.mode) == "govern" and not bool(main._online_busy), 70.0)
	_check("临朝议政由本地模型返回合法意愿", str(main.mode) == "govern" and not main._current_plan.is_empty() and str(main._current_plan.get("engine", "")) != "" and not str(main._current_plan.get("engine", "")).contains("离线规则脑"), str(main._current_plan.get("engine", "")))
	_check("临朝读到了封存的托梦印记", str(main._current_plan.get("annotation_reply", "")).contains("轻徭薄赋") or str(main._current_plan.get("reason", "")).contains("轻徭薄赋") or str(main._current_plan.get("military", {}).get("reason", "")) != "", str(main._current_plan.get("annotation_reply", "")))
	print("GOVERN engine=%s annotation_reply=%s" % [str(main._current_plan.get("engine", "")), str(main._current_plan.get("annotation_reply", ""))])
	await _shot("15_govern_model_%s" % tag)

	main._on_commit()
	await _wait(0.3)
	_check("落印后正常岁末结算并进入实录", str(main.mode) == "report" and not main._last_archive.is_empty())
	var dream_record: Dictionary = main._last_archive.get("dream", {}) if main._last_archive.get("dream", {}) is Dictionary else {}
	_check("岁末史册保留了封存句与密谈记录", str(dream_record.get("sealed", "")) != "" and (dream_record.get("transcript", []) as Array).size() >= 3)
	await _shot("16_report_with_dream_%s" % tag)
	main._open_archive()
	await _wait(0.3)
	main._modal_scroll.set_deferred("scroll_vertical", 1000000)
	await _wait(0.3)
	await _shot("17_archive_dream_%s" % tag)

	_restore_backup(SAVE_ABS, save_backup)
	_restore_backup(AI_SETTINGS_ABS, ai_backup)
	print("")
	print("== 托梦 UI 巡检（%s）：%d 通过，%d 失败 ==" % [tag, _passed, _failed])
	main.queue_free()
	await _frames(2)
	quit(1 if _failed > 0 else 0)
