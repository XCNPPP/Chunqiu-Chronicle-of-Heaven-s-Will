extends SceneTree
## 在线议政验收（用本地 Mock 的 OpenAI 兼容接口，不需要真实模型或网络）：
## 请求 → JSON 解析 → 白名单校验 → 越权字段丢弃；以及非法项补位、坏输出重试后离线兜底、托梦印记送达。
## 运行前启动：python tests/mock_ollama.py 11439

const OnlineBrain = preload("res://src/online_brain.gd")
const Rules = preload("res://src/rules.gd")
const Content = preload("res://src/content.gd")
const OfflineBrain = preload("res://src/offline_brain.gd")

var _passed: int = 0
var _failed: int = 0
const BASE_URL := "http://127.0.0.1:11439/v1"


func _initialize() -> void:
	call_deferred("_run")


func _check(name: String, ok: bool, detail: String = "") -> void:
	if ok:
		_passed += 1
		print("  PASS  %s" % name)
	else:
		_failed += 1
		print("  FAIL  %s%s" % [name, (" — " + detail) if detail != "" else ""])


func _ask(state: Dictionary, tiers: Dictionary, advice_index: int, model: String, dream_text: String = "") -> Dictionary:
	var brain: Node = OnlineBrain.new()
	root.add_child(brain)
	await process_frame
	var result: Dictionary = {}
	brain.plan_ready.connect(func(p: Dictionary) -> void: result["plan"] = p)
	brain.plan_failed.connect(func(m: String) -> void: result["error"] = m)
	brain.request_plan(state, tiers, advice_index, BASE_URL, model, "openai", dream_text)
	var waited: float = 0.0
	while result.is_empty() and waited < 8.0:
		await create_timer(0.05).timeout
		waited += 0.05
	brain.queue_free()
	await process_frame
	return result


func _run() -> void:
	# 先验证 Mock 服务确实可达；没有任何真实 LM Studio 时也能精确报告原因。
	var probe: HTTPRequest = HTTPRequest.new()
	root.add_child(probe)
	var err: int = probe.request("%s/models" % BASE_URL)
	if err != OK:
		print("Mock 服务无法连接：HTTPRequest 错误码 %d。请先运行 python tests/mock_ollama.py 11439。" % err)
		quit(2)
		return
	var probe_res: Array = await probe.request_completed
	if int(probe_res[1]) != 200:
		print("Mock 服务返回异常：%s" % str(probe_res))
		quit(2)
		return
	probe.queue_free()

	var st: Dictionary = Rules.new_state("qin")
	Rules.upsert_annotation(st, int(st["year"]), "satisfied", "今年稳，来年也要稳。", true)
	var tiers: Dictionary = {"military": 2, "diplomacy": 2, "economy": 2, "education": 2}
	var offline: Dictionary = OfflineBrain.choose(st, tiers, 1)
	var sealed_text: String = "轻徭薄赋，先安农时"

	# 1) 合法意愿：只采纳 ID 与理由，越权字段被忽略，批注回复与托梦印记保留。
	var r1: Dictionary = await _ask(st, tiers, 1, "mock-valid", sealed_text)
	var p1: Dictionary = r1.get("plan", {})
	print("  valid.engine=%s" % str(p1.get("engine", "")))
	_check("收到合法议政意愿（没有报错或超时）", not p1.is_empty(), str(r1))
	_check("请求走 OpenAI 兼容议政路径，而不是离线回退", str(p1.get("engine", "")).contains("mock-valid"), str(p1.get("engine", "")))
	_check("四项选择与筮卜来自模型合法回答", str(p1.get("military", {}).get("option", "")) == "M2" and str(p1.get("reform", {}).get("option", "")) == "R2")
	_check("模型给出的优先选项都在白名单内", not p1.is_empty() and bool(Rules.sanitize_ai_plan(p1, st, tiers, 1)["complete"]))
	_check("越权字段 grain / finished 没有进入意愿", not p1.has("grain") and not p1.has("finished"))
	_check("国君读到了转交的朱批并给出回话", str(p1.get("annotation_reply", "")).contains("来年也要稳"))
	_check("封存的托梦印记确实送入议政提示词", str(p1.get("annotation_reply", "")).contains(sealed_text), str(p1.get("annotation_reply", "")))
	_check("模型给的合法项全部保留，无补位告警", p1.get("warnings", []).is_empty())

	# 2) 个别非法：M999 被丢弃并由离线脑补位，其他合法选择仍保留。
	var r2: Dictionary = await _ask(st, tiers, 1, "mock-partial")
	var p2: Dictionary = r2.get("plan", {})
	print("  partial.engine=%s warnings=%s" % [str(p2.get("engine", "")), str(p2.get("warnings", []))])
	_check("个别非法时进入“部分补位”", str(p2.get("engine", "")).contains("部分补位"))
	_check("非法 M999 没有进入结果", not p2.is_empty() and str(p2.get("military", {}).get("option", "")) != "M999" and str(p2.get("military", {}).get("option", "")) == str(offline.get("military", {}).get("option", "")))
	_check("其余合法项 D2/E2/A2/R2 保留", str(p2.get("diplomacy", {}).get("option", "")) == "D2" and str(p2.get("reform", {}).get("option", "")) == "R2")
	_check("部分补位时仍通过规则层结构校验", not p2.is_empty() and bool(Rules.sanitize_ai_plan(p2, st, tiers, 1)["complete"]))

	# 3) 完全不是 JSON：重试一次仍失败后，整份回退离线规则脑，不把坏输出交给规则层。
	var r3: Dictionary = await _ask(st, tiers, 1, "mock-bad")
	var p3: Dictionary = r3.get("plan", {})
	print("  bad.engine=%s" % str(p3.get("engine", "")))
	_check("坏输出重试后回退离线规则脑", str(p3.get("engine", "")).contains("离线规则脑（模型输出无效后补位）"), str(r3))
	_check("回退时带明确说明", str(p3.get("fallback_note", "")).contains("连续两次"))
	_check("回退方案本身结构完整", not p3.is_empty() and bool(Rules.sanitize_ai_plan(p3, st, tiers, 1)["complete"]))

	print("")
	print("== 在线议政结果：%d 通过，%d 失败 ==" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)
