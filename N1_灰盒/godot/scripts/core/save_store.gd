extends RefCounted
## N1 独立存档（user://n1_greybox/）。独立于根目录 v0.2 的 user://meow_chunqiu_save.json。
## 原子写：写临时文件 → 旧主档轮为 .bak → 临时文件改名为主档；读档失败时回退 .bak。

const ValueUtils = preload("res://godot/scripts/core/value_utils.gd")
const RulesCore = preload("res://godot/scripts/core/rules_core.gd")

const SAVE_FORMAT := "n1_greybox_save"
const SAVE_VERSION := 1
const DEFAULT_DIR := "user://n1_greybox"
const DEFAULT_SLOT := "save_slot_1"

var _base_dir: String = DEFAULT_DIR


func _init(base_dir: String = DEFAULT_DIR) -> void:
	_base_dir = base_dir


func base_dir() -> String:
	return _base_dir


func _is_valid_slot(slot: String) -> bool:
	if slot.is_empty() or slot.length() > 64:
		return false
	var rx: RegEx = RegEx.new()
	if rx.compile("^[A-Za-z0-9_-]+$") != OK:
		return false
	if rx.search(slot) == null:
		return false
	# Windows 保留设备名不能作为文件名（大小写不敏感）。
	var lowered: String = slot.to_lower()
	if lowered in ["con", "prn", "aux", "nul"]:
		return false
	for prefix in ["com", "lpt"]:
		if lowered.length() == 4 and lowered.begins_with(prefix) and lowered.substr(3, 1) >= "1" and lowered.substr(3, 1) <= "9":
			return false
	return true


func path_for(slot: String) -> String:
	return "%s/%s.json" % [_base_dir, slot]


func _backup_for(slot: String) -> String:
	return "%s/%s.bak.json" % [_base_dir, slot]


func _temp_for(slot: String) -> String:
	return "%s/%s.tmp.json" % [_base_dir, slot]


func _corrupt_for(slot: String) -> String:
	return "%s/%s.corrupt.json" % [_base_dir, slot]


func _abs(path: String) -> String:
	return ProjectSettings.globalize_path(path)


func save_snapshot(slot: String, snapshot: Dictionary, raw_registry: Dictionary = {}) -> Dictionary:
	if not _is_valid_slot(slot):
		return {"ok": false, "error": "非法存档槽名（只允许字母/数字/_/-，1..64 字符）"}
	# 先校验快照本身；坏快照绝不写盘，也绝不碰现有主档/备份。
	var precheck: Dictionary = RulesCore.from_snapshot(snapshot, raw_registry)
	if not bool(precheck.get("ok", false)):
		return {"ok": false, "error": "拒绝保存非法快照：%s" % str(precheck.get("error", "快照校验失败"))}
	var dir_abs: String = _abs(_base_dir)
	if not DirAccess.dir_exists_absolute(dir_abs):
		var mk: int = DirAccess.make_dir_recursive_absolute(dir_abs)
		if mk != OK:
			return {"ok": false, "error": "无法创建存档目录：%s" % dir_abs}
	var envelope: Dictionary = {
		"save_format": SAVE_FORMAT,
		"save_version": SAVE_VERSION,
		"saved_at": Time.get_datetime_string_from_system(true),
		"snapshot": snapshot,
	}
	var text: String = JSON.stringify(envelope, "  ", false, true)
	var tmp_abs: String = _abs(_temp_for(slot))
	var main_abs: String = _abs(path_for(slot))
	var bak_abs: String = _abs(_backup_for(slot))

	var f: FileAccess = FileAccess.open(tmp_abs, FileAccess.WRITE)
	if f == null:
		return {"ok": false, "error": "无法写临时存档：%s" % tmp_abs}
	f.store_string(text)
	f.flush()
	f.close()
	if not FileAccess.file_exists(tmp_abs):
		return {"ok": false, "error": "临时存档未落盘"}
	# 在轮换旧主档/备份之前，先确认临时文件可被完整解析并通过快照校验。
	var tmp_check: Dictionary = _try_load_file(tmp_abs, raw_registry)
	if not bool(tmp_check.get("ok", false)):
		if FileAccess.file_exists(tmp_abs):
			DirAccess.remove_absolute(tmp_abs)
		return {"ok": false, "error": "临时存档校验失败，保留旧主档：%s" % str(tmp_check.get("error", "未知错误"))}

	# 旧主档只有在自身有效时才轮为备份；坏主档不能覆盖可能仍可用的旧备份。
	if FileAccess.file_exists(main_abs):
		var main_valid: Dictionary = _try_load_file(main_abs, raw_registry)
		if bool(main_valid.get("ok", false)):
			if FileAccess.file_exists(bak_abs):
				DirAccess.remove_absolute(bak_abs)
			var to_bak: int = DirAccess.rename_absolute(main_abs, bak_abs)
			if to_bak != OK:
				DirAccess.remove_absolute(tmp_abs)
				return {"ok": false, "error": "旧主档转为备份失败（错误码 %d）" % to_bak}
		else:
			# 主档已坏但旧备份可能仍好：只把坏主档挪到诊断文件，绝不动备份。
			var corrupt_abs: String = _abs(_corrupt_for(slot))
			if FileAccess.file_exists(corrupt_abs):
				DirAccess.remove_absolute(corrupt_abs)
			var to_corrupt: int = DirAccess.rename_absolute(main_abs, corrupt_abs)
			if to_corrupt != OK:
				var rm_bad: int = DirAccess.remove_absolute(main_abs)
				if rm_bad != OK:
					DirAccess.remove_absolute(tmp_abs)
					return {"ok": false, "error": "无法移走已损坏的旧主档（错误码 %d）" % rm_bad}
	var to_main: int = DirAccess.rename_absolute(tmp_abs, main_abs)
	if to_main != OK:
		# 尽量恢复旧主档，避免因为本次写失败而失去可读档。
		if not FileAccess.file_exists(main_abs) and FileAccess.file_exists(bak_abs):
			DirAccess.rename_absolute(bak_abs, main_abs)
		if FileAccess.file_exists(tmp_abs):
			DirAccess.remove_absolute(tmp_abs)
		return {"ok": false, "error": "临时存档替换主档失败（错误码 %d）" % to_main}

	if not FileAccess.file_exists(main_abs):
		return {"ok": false, "error": "主存档写入后不存在"}
	return {"ok": true, "error": "", "path": path_for(slot), "backup": _backup_for(slot)}


func _try_load_file(abs_path: String, raw_registry: Dictionary) -> Dictionary:
	if not FileAccess.file_exists(abs_path):
		return {"ok": false, "error": "存档不存在：%s" % abs_path}
	var f: FileAccess = FileAccess.open(abs_path, FileAccess.READ)
	if f == null:
		return {"ok": false, "error": "无法读取存档：%s" % abs_path}
	var text: String = f.get_as_text()
	f.close()
	var parser: JSON = JSON.new()
	var perr: int = parser.parse(text)
	if perr != OK:
		return {"ok": false, "error": "存档 JSON 解析失败（第 %d 行）：%s" % [parser.get_error_line(), parser.get_error_message()]}
	if typeof(parser.data) != TYPE_DICTIONARY:
		return {"ok": false, "error": "存档顶层不是 JSON 对象"}
	var env: Dictionary = parser.data as Dictionary
	if str(env.get("save_format", "")) != SAVE_FORMAT:
		return {"ok": false, "error": "存档 save_format 不匹配"}
	if not ValueUtils.is_integral(env.get("save_version", null)) or int(env["save_version"]) != SAVE_VERSION:
		return {"ok": false, "error": "存档 save_version 不支持"}
	if typeof(env.get("snapshot", null)) != TYPE_DICTIONARY:
		return {"ok": false, "error": "存档缺少 snapshot 字典"}
	var restored: Dictionary = RulesCore.from_snapshot(env["snapshot"], raw_registry)
	if not bool(restored.get("ok", false)):
		return {"ok": false, "error": str(restored.get("error", "快照校验失败"))}
	return {
		"ok": true,
		"error": "",
		"rules": restored["rules"],
		"snapshot": env["snapshot"],
		"saved_at": str(env.get("saved_at", "")),
	}


func load_snapshot(slot: String, raw_registry: Dictionary) -> Dictionary:
	if not _is_valid_slot(slot):
		return {"ok": false, "error": "非法存档槽名（只允许字母/数字/_/-，1..64 字符）"}
	var main_abs: String = _abs(path_for(slot))
	var main_res: Dictionary = _try_load_file(main_abs, raw_registry)
	if bool(main_res.get("ok", false)):
		return {
			"ok": true,
			"error": "",
			"rules": main_res["rules"],
			"recovered_from_backup": false,
			"source": "main",
			"saved_at": main_res.get("saved_at", ""),
		}
	var bak_abs: String = _abs(_backup_for(slot))
	var bak_res: Dictionary = _try_load_file(bak_abs, raw_registry)
	if bool(bak_res.get("ok", false)):
		return {
			"ok": true,
			"error": str(main_res.get("error", "主存档读取失败")),
			"rules": bak_res["rules"],
			"recovered_from_backup": true,
			"source": "backup",
			"saved_at": bak_res.get("saved_at", ""),
		}
	return {
		"ok": false,
		"error": "主存档：%s；备份：%s" % [str(main_res.get("error", "未知错误")), str(bak_res.get("error", "未知错误"))],
		"recovered_from_backup": false,
	}
