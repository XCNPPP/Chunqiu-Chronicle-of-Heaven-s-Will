extends SceneTree
## 存档/续接验收：用真实主场景跑一年，释放后重新进入，检查“岁末实录、批注、下一年”均可续接。
## 运行：Godot --headless --path <项目目录> -s res://tests/test_resume.gd

const Rules = preload("res://src/rules.gd")
const Content = preload("res://src/content.gd")
const SAVE_ABS := "user://meow_chunqiu_save.json"

var _passed: int = 0
var _failed: int = 0
var _had_original: bool = false
var _original: String = ""


func _initialize() -> void:
	call_deferred("_run")


func _frames(n: int = 2) -> void:
	for i in range(n):
		await process_frame


func _wait(sec: float) -> void:
	await create_timer(sec).timeout


func _check(name: String, ok: bool, detail: String = "") -> void:
	if ok:
		_passed += 1
		print("  PASS  %s" % name)
	else:
		_failed += 1
		print("  FAIL  %s%s" % [name, (" — " + detail) if detail != "" else ""])


func _backup() -> void:
	var abs_path: String = ProjectSettings.globalize_path(SAVE_ABS)
	_had_original = FileAccess.file_exists(abs_path)
	if _had_original:
		var f: FileAccess = FileAccess.open(abs_path, FileAccess.READ)
		_original = f.get_as_text()
		f.close()
		DirAccess.remove_absolute(abs_path)


func _restore() -> void:
	var abs_path: String = ProjectSettings.globalize_path(SAVE_ABS)
	if _had_original:
		var f: FileAccess = FileAccess.open(abs_path, FileAccess.WRITE)
		if f != null:
			f.store_string(_original)
			f.close()
	else:
		DirAccess.remove_absolute(abs_path)


func _run() -> void:
	_backup()
	var packed: PackedScene = load("res://main.tscn")
	# ── 第一次进入：新开晋国，走完第一年 ──
	var m1: Control = packed.instantiate()
	root.add_child(m1)
	await _wait(0.25)
	_check("首次启动进入立国页", str(m1.mode) == "setup")
	m1._start_new_game("jin")
	await _wait(0.08)
	_check("立国后进入龟卜页", str(m1.mode) == "divination" and int(m1.state["year"]) == -518)
	m1._tiers = {"military": 3, "diplomacy": 3, "economy": 3, "education": 2}
	m1._advice_index = 1
	m1._render_scene(true)
	await _frames(2)
	m1._on_divination()
	await _frames(2)
	_check("落卜后进入预期页", str(m1.mode) == "divination_result")
	m1._enter_govern_offline()
	await _frames(2)
	_check("离线议政可进入议事页", str(m1.mode) == "govern")
	m1._on_commit()
	await _frames(3)
	var first_gap: int = int(m1._last_archive.get("gap", -1))
	_check("落印后进入岁末实录", str(m1.mode) == "report" and int(m1.state["year"]) == -517 and first_gap >= 0)
	# 模拟玩家把一条满意度批注转给国君，并手动落盘（等价于点保存批注按钮）。
	Rules.upsert_annotation(m1.state, -518, "satisfied", "今年稳，来年也要稳。", true)
	m1._save_state()
	m1.queue_free()
	await _frames(2)

	# ── 第二次进入：应续接在岁末实录，且归档、批注都在 ──
	var m2: Control = packed.instantiate()
	root.add_child(m2)
	await _wait(0.3)
	_check("二次启动续接在岁末实录", str(m2.mode) == "report")
	_check("续接后资源与年份一致", int(m2.state["year"]) == -517 and int(m2.state["grain"]) > 0)
	_check("续接后上一年档案仍在（gap 一致）", int(m2._last_archive.get("gap", -1)) == first_gap)
	_check("续接后批注待办仍在", Rules.pending_annotations(m2.state).size() == 1 and str(m2.state["annotations"][0]["text"]).contains("来年也要稳"))
	# 进入下一年
	m2._on_next_after_report()
	await _frames(3)
	_check("岁末后进入新一年龟卜页", str(m2.mode) == "divination" and int(m2.state["year"]) == -517)
	_check("新一年天意重置为最多 15 点、筮卜默认中档", m2._tier_points_used() == 4 and m2._tier_points_used() <= Content.TOTAL_MANDATE_POINTS and int(m2._advice_index) == 1 and not bool(m2.state.get("report_open", false)))
	m2.queue_free()
	await _frames(2)

	# ── 第三次进入：应停在新一年的龟卜页，而不是回到去年的报告 ──
	var m3: Control = packed.instantiate()
	root.add_child(m3)
	await _wait(0.3)
	_check("三次启动停在新一年（不重复去年报告）", str(m3.mode) == "divination" and int(m3.state["year"]) == -517)
	_check("新一年仍可读到待办批注", Rules.pending_annotations(m3.state).size() == 1)
	m3.queue_free()
	await _frames(2)

	_restore()
	print("")
	print("== 续接结果：%d 通过，%d 失败 ==" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)
