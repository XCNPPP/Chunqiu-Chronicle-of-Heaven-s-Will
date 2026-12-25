extends SceneTree
## 真机验收（手动运行）：需要 LM Studio 服务已在 127.0.0.1:1234 开启并载入模型。
## 运行：Godot --headless --path <项目目录> -s res://tests/test_lmstudio.gd -- <模型id>
## 验证真实模型能回议政 JSON、能托梦对谈，且任何回复都不会直接改游戏状态。

const OnlineBrain = preload("res://src/online_brain.gd")
const DreamChat = preload("res://src/dream_chat.gd")
const Rules = preload("res://src/rules.gd")

var _passed: int = 0
var _failed: int = 0
const BASE_URL := "http://127.0.0.1:1234/v1"


func _initialize() -> void:
	call_deferred("_run")


func _check(name: String, ok: bool, detail: String = "") -> void:
	if ok:
		_passed += 1
		print("  PASS  %s" % name)
	else:
		_failed += 1
		print("  FAIL  %s%s" % [name, (" — " + detail) if detail != "" else ""])


func _model() -> String:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.size() > 0 and args[0].strip_edges() != "":
		return args[0].strip_edges()
	return "qwen3vl-4b-instruct"


func _wait_dict(result: Dictionary, timeout: float) -> void:
	var waited: float = 0.0
	while result.is_empty() and waited < timeout:
		await create_timer(0.1).timeout
		waited += 0.1


func _run() -> void:
	var model: String = _model()
	print("LM Studio 真机验收：%s / %s" % [BASE_URL, model])
	var st: Dictionary = Rules.new_state("qin")
	var before: Dictionary = st.duplicate(true)
	var tiers: Dictionary = {"military": 2, "diplomacy": 2, "economy": 2, "education": 2}

	# 1) 议政（带封存托梦）。
	var brain: Node = OnlineBrain.new()
	root.add_child(brain)
	await process_frame
	var plan_result: Dictionary = {}
	brain.plan_ready.connect(func(p: Dictionary) -> void: plan_result["plan"] = p)
	brain.plan_failed.connect(func(m: String) -> void: plan_result["error"] = m)
	var sw: int = Time.get_ticks_msec()
	brain.request_plan(st, tiers, 1, BASE_URL, model, "openai", "轻徭薄赋，先安农时")
	await _wait_dict(plan_result, 55.0)
	var plan: Dictionary = plan_result.get("plan", {})
	var plan_seconds: float = float(Time.get_ticks_msec() - sw) / 1000.0
	_check("真实模型议政在时限内返回", not plan.is_empty(), str(plan_result))
	if not plan.is_empty():
		print("  plan engine=%s time=%.1fs" % [str(plan.get("engine", "")), plan_seconds])
		for dir in ["military", "diplomacy", "economy", "education"]:
			var item: Dictionary = plan.get(dir, {})
			print("    %s=%s reason=%s" % [dir, str(item.get("option", "")), str(item.get("reason", ""))])
		print("    reform=%s reason=%s" % [str(plan.get("reform", {}).get("option", "")), str(plan.get("reform", {}).get("reason", ""))])
		print("    annotation_reply=%s" % str(plan.get("annotation_reply", "")))
		_check("真实模型走 LM Studio 路径且未整份回退", str(plan.get("engine", "")).contains("LM Studio"), str(plan.get("engine", "")))
		_check("真实模型五项选择全部通过规则校验", bool(Rules.sanitize_ai_plan(plan, st, tiers, 1)["complete"]), str(plan.get("warnings", [])))
		_check("真实模型没有把越权数值字段带进意愿", not plan.has("grain") and not plan.has("military_count"))
	brain.queue_free()
	await process_frame

	# 2) 托梦首句与一轮回应。
	var chat: Node = DreamChat.new()
	root.add_child(chat)
	await process_frame
	var dream_result: Dictionary = {}
	chat.reply_ready.connect(func(t: String) -> void: dream_result["text"] = t)
	chat.reply_failed.connect(func(m: String) -> void: dream_result["error"] = m)
	sw = Time.get_ticks_msec()
	chat.request_reply(st, tiers, 1, "", [], BASE_URL, model, "openai", true)
	await _wait_dict(dream_result, 75.0)
	var opening: String = str(dream_result.get("text", ""))
	print("  dream opening(%.1fs): %s" % [float(Time.get_ticks_msec() - sw) / 1000.0, opening])
	_check("真实模型托梦首句返回正文", not opening.strip_edges().is_empty() and str(dream_result.get("error", "")) == "", str(dream_result))

	dream_result.clear()
	var transcript: Array = [
		{"role": "king", "text": opening},
		{"role": "user", "text": "寡人今年想轻徭薄赋、先安农时；可兵备也不能荒废。依你之见，该先顾哪一头？"},
	]
	sw = Time.get_ticks_msec()
	chat.request_reply(st, tiers, 1, "轻徭薄赋，先安农时", transcript, BASE_URL, model, "openai", false)
	await _wait_dict(dream_result, 75.0)
	var reply: String = str(dream_result.get("text", ""))
	print("  dream reply(%.1fs): %s" % [float(Time.get_ticks_msec() - sw) / 1000.0, reply])
	_check("真实模型托梦对谈返回正文", not reply.strip_edges().is_empty() and str(dream_result.get("error", "")) == "", str(dream_result))
	_check("真实模型托梦台词不直接改变粮、兵、民心或年份", int(st["grain"]) == int(before["grain"]) and int(st["military"]) == int(before["military"]) and int(st["support"]) == int(before["support"]) and int(st["year"]) == int(before["year"]))
	chat.queue_free()
	await process_frame

	print("")
	print("== LM Studio 真机验收：%d 通过，%d 失败 ==" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)
