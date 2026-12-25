extends Node
## 本地模型议政脑：支持 LM Studio（OpenAI 兼容接口）与 Ollama 原生接口。
## 一次年度议政只发一次请求（解析失败重试一次）。
## 它只返回 JSON 意愿；所有选项合法性、数值、结果仍由规则层裁决。

signal plan_ready(plan: Dictionary)
signal plan_failed(message: String)

const Content = preload("res://src/content.gd")
const Rules = preload("res://src/rules.gd")
const OfflineBrain = preload("res://src/offline_brain.gd")
const LlmProtocol = preload("res://src/llm_protocol.gd")

var _http: HTTPRequest
var _state_snapshot: Dictionary = {}
var _tiers: Dictionary = {}
var _advice_index: int = 0
var _model: String = ""
var _base_url: String = LlmProtocol.DEFAULT_BASE_URL
var _api_mode: String = "openai"
var _dream_text: String = ""
var _offline_plan: Dictionary = {}
var _messages: Array = []
var _attempt: int = 0
var _last_raw: String = ""
var _failed_reason: String = ""


func _ready() -> void:
	_http = HTTPRequest.new()
	_http.timeout = 45.0
	add_child(_http)
	_http.request_completed.connect(_on_request_completed)


func request_plan(
	state: Dictionary,
	tiers: Dictionary,
	advice_index: int,
	base_url: String,
	model: String,
	api_mode: String = "openai",
	dream_text: String = ""
) -> void:
	_state_snapshot = state.duplicate(true)
	_tiers = tiers.duplicate(true)
	_advice_index = advice_index
	_model = model.strip_edges()
	_api_mode = "ollama" if api_mode == "ollama" else "openai"
	_base_url = LlmProtocol.normalize_base(base_url)
	_dream_text = _short(dream_text, 120)
	_offline_plan = OfflineBrain.choose(_state_snapshot, _tiers, _advice_index)
	_attempt = 0
	_last_raw = ""
	_failed_reason = ""
	_messages = [
		{"role": "system", "content": _system_prompt()},
		{"role": "user", "content": _user_prompt()},
	]
	_send()


func _system_prompt() -> String:
	return "你是春秋时期一国之君，正在主持年度议政。天意通过龟卜给了方向，筮卜给了变法建议；你仍须结合国势、祖制与自己的秉性自主决断。\n" + \
		"你只能从每类列出的候选中选一个 id，不得发明动作，不得输出资源数值，不得改变规则。\n" + \
		"天意不是绝对命令：与天意合则顺，越常度则须给出理由；「凶」只表示天意淡薄、不加持，不是诅咒。\n" + \
		"若朱批被转给你，可简短回应；朱批不改变数值。\n" + \
		"若附有「托梦印记」，那是天意亲口封存的一句劝告；你可采纳、权衡或拒绝，它不具强制力，也不能改变合法性。\n" + \
		"只输出一个合法 JSON 对象，不要 Markdown，不要解释 JSON 之外的文字。\n" + \
		"字段格式：{\"military\":{\"option\":\"合法id\",\"reason\":\"不超过80字\",\"omen_reading\":\"不超过40字\"}," + \
		"\"diplomacy\":{...},\"economy\":{...},\"education\":{...}," + \
		"\"reform\":{\"option\":\"合法id\",\"reason\":\"不超过100字\"},\"annotation_reply\":\"若不可见可留空，不超过100字\"}。\n" + \
		"理由要古雅、具体，结合本年国情；不要编造系统未给的数据。"


func _signed(value: int) -> String:
	return ("+%d" % value) if value > 0 else str(value)


func _describe_effects(effects: Dictionary) -> String:
	var parts: Array[String] = []
	if int(effects.get("grain", 0)) != 0:
		parts.append("粮%s" % _signed(int(effects.get("grain", 0))))
	if int(effects.get("military", 0)) != 0:
		parts.append("兵%s" % _signed(int(effects.get("military", 0))))
	if int(effects.get("support", 0)) != 0:
		parts.append("民心%s" % _signed(int(effects.get("support", 0))))
	if int(effects.get("rival_growth", 0)) != 0:
		parts.append("对手霸势增速%s/年" % _signed(int(effects.get("rival_growth", 0))))
	if parts.is_empty():
		return "无即时数值增减"
	return "，".join(parts)


func _user_prompt() -> String:
	var s: Dictionary = _state_snapshot
	var ruler: Dictionary = s.get("brain", {})
	var lines: Array[String] = []
	lines.append("【当前】公元前%d年（%s），%s国君%s。" % [abs(int(s.get("year", Content.START_YEAR))), "开局之年" if int(s.get("year", 0)) == int(Content.START_YEAR) else "新一年", str(s.get("nation", "")), str(s.get("ruler", ""))])
	lines.append("国势：粮=%d，兵=%d，民心=%d，国势分=%d；对手%s霸势=%d；新法等级=%d。" % [int(s.get("grain", 0)), int(s.get("military", 0)), int(s.get("support", 0)), Rules.power(s), str(s.get("rival_name", "强邻")), int(s.get("rival_score", 0)), int(s.get("reform_level", 0))])
	lines.append("你的秉性：%s；你重：%s。" % [str(ruler.get("style", "持重")), _weights_text(ruler.get("weights", {}))])
	lines.append("")
	lines.append("【本年天意（龟卜）】")
	var bonus_by_dir: Dictionary = {}
	for dir in Content.DIRECTIONS:
		var tier_idx: int = clampi(int(_tiers.get(dir, 0)), 0, 4)
		var bonus: float = Rules.tier_bonus(tier_idx)
		bonus_by_dir[dir] = bonus
		lines.append("◇ %s：%s（期望力度约%d级；该方向产出增长+%d%%）" % [str(Content.DIRECTION_INFO[dir]["label"]), Rules.tier_name(tier_idx), Rules.tier_ambition(tier_idx), int(round(bonus * 100.0))])
		var legal: Array = Rules.legal_all(s)[dir]
		for option in legal:
			var eff: Dictionary = Rules.effective_effects(option, dir, bonus)
			lines.append("  - id=%s；%s；常度%d级；%s" % [str(option["id"]), str(option["name"]), int(option["ambition"]), _describe_effects(eff)])
	lines.append("")
	var advice: Dictionary = Content.REFORM_ADVICE[clampi(_advice_index, 0, 2)]
	lines.append("【筮卜（仅作参考，可采纳、可调整）】%s · %s：%s。候选：" % [str(advice["grade"]), str(advice["name"]), str(advice["meaning"])])
	for option in Rules.legal_reform(s):
		lines.append("  - id=%s；%s；%s" % [str(option["id"]), str(option["name"]), str(option["desc"])])
	lines.append("")
	var pending: Array = Rules.pending_annotations(s)
	if not pending.is_empty():
		lines.append("【转给你的天意朱批（只可动心，不可改数）】")
		for ann in pending:
			lines.append("  - 天意批曰「%s」：%s" % [str(ann.get("rating", "尚可")), str(ann.get("text", ""))])
	else:
		lines.append("【天意朱批】本年无可转达之批注。")
	lines.append("")
	if not _dream_text.is_empty():
		lines.append("【托梦印记（天意昨夜入梦封存的一句嘱托，只可动心，不可改数）】")
		lines.append("  「%s」" % _dream_text)
		lines.append("  （可采纳、权衡或拒绝；无论是否听从，都只能从合法的候选 id 中选。）")
	else:
		lines.append("【托梦印记】本年天意未封存托梦嘱托。")
	lines.append("")
	lines.append("请从上述每类候选中各选一个 id，输出规定的 JSON。")
	return "\n".join(lines)


func _weights_text(weights: Dictionary) -> String:
	var ordered: Array = [
		["grain", "粮"], ["military", "兵"], ["support", "民心"], ["rival", "抑敌"]
	]
	var parts: Array[String] = []
	for pair in ordered:
		parts.append("%s%.2f" % [pair[1], float(weights.get(pair[0], 0.0))])
	return "，".join(parts)


func _send() -> void:
	var payload: Dictionary
	if _api_mode == "openai":
		var schema: Dictionary = {
			"name": "chunqiu_annual_plan",
			"strict": true,
			"schema": _plan_json_schema(),
		}
		payload = LlmProtocol.chat_payload(_model, _messages, "openai", true, schema, 0.55, 1200)
	else:
		payload = LlmProtocol.chat_payload(_model, _messages, "ollama", true, {}, 0.55, 1200)
	var err: int = _http.request(
		LlmProtocol.chat_url(_base_url, _api_mode),
		["Content-Type: application/json"],
		HTTPClient.METHOD_POST,
		JSON.stringify(payload)
	)
	if err != OK:
		plan_failed.emit("无法发起本地模型请求（错误码 %d）。请确认 LM Studio / Ollama 已启动。" % err)


func _plan_json_schema() -> Dictionary:
	var properties: Dictionary = {}
	var legal: Dictionary = Rules.legal_all(_state_snapshot)
	for dir in Content.DIRECTIONS:
		var ids: Array = []
		for option in legal[dir]:
			ids.append(str(option["id"]))
		properties[dir] = {
			"type": "object",
			"properties": {
				"option": {"type": "string", "enum": ids},
				"reason": {"type": "string"},
				"omen_reading": {"type": "string"},
			},
			"required": ["option", "reason", "omen_reading"],
			"additionalProperties": false,
		}
	var reform_ids: Array = []
	for opt in Rules.legal_reform(_state_snapshot):
		reform_ids.append(str(opt["id"]))
	properties["reform"] = {
		"type": "object",
		"properties": {
			"option": {"type": "string", "enum": reform_ids},
			"reason": {"type": "string"},
		},
		"required": ["option", "reason"],
		"additionalProperties": false,
	}
	properties["annotation_reply"] = {"type": "string"}
	return {
		"type": "object",
		"properties": properties,
		"required": ["military", "diplomacy", "economy", "education", "reform", "annotation_reply"],
		"additionalProperties": false,
	}


func _on_request_completed(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS:
		plan_failed.emit("连接本地模型失败（结果码 %d）。请确认 LM Studio / Ollama 在运行；也可改用「离线规则脑」。" % result)
		return
	if response_code != 200:
		plan_failed.emit("本地模型返回 HTTP %d：%s" % [response_code, _short(body.get_string_from_utf8(), 180)])
		return
	var response: Variant = JSON.parse_string(body.get_string_from_utf8())
	if not (response is Dictionary):
		plan_failed.emit("本地模型响应不是 JSON 对象。")
		return
	var content: String = LlmProtocol.extract_content(response, _api_mode)
	if content.strip_edges().is_empty():
		_failed_reason = "响应缺少正文"
		_retry_or_fail()
		return
	_last_raw = content
	var parsed: Variant = _parse_json_object(content)
	if not (parsed is Dictionary):
		_failed_reason = "不是合法 JSON 对象"
		_retry_or_fail()
		return
	var validation: Dictionary = _validate_plan(parsed)
	if not validation.get("warnings", []).is_empty():
		# 个别字段无效时，离线脑补位并明确告知；不把不合法的 ID 交给规则层。
		var plan: Dictionary = validation["plan"]
		plan["engine"] = "%s:%s（部分补位）" % [LlmProtocol.provider_label(_base_url, _api_mode), _model]
		plan_ready.emit(plan)
		return
	var ok_plan: Dictionary = validation["plan"]
	ok_plan["engine"] = "%s:%s" % [LlmProtocol.provider_label(_base_url, _api_mode), _model]
	plan_ready.emit(ok_plan)


func _retry_or_fail() -> void:
	if _attempt < 1:
		_attempt += 1
		_messages.append({"role": "assistant", "content": _last_raw})
		_messages.append({"role": "user", "content": "上次输出未通过校验：%s。请重新只输出一个 JSON 对象，所有 option 必须是候选中的 id，不要 Markdown。" % _failed_reason})
		_send()
		return
	var offline_note: String = "本地模型连续两次未给出合法议政 JSON（%s），本年由离线规则脑代为议政。" % _failed_reason
	_offline_plan["engine"] = "离线规则脑（模型输出无效后补位）"
	_offline_plan["fallback_note"] = offline_note
	plan_ready.emit(_offline_plan)


func _parse_json_object(content: String) -> Variant:
	var text: String = content.strip_edges()
	var fence_start: int = text.find("```")
	if fence_start >= 0:
		var first_newline: int = text.find("\n", fence_start)
		var fence_end: int = text.rfind("```")
		if first_newline >= 0 and fence_end > first_newline:
			text = text.substr(first_newline + 1, fence_end - first_newline - 1).strip_edges()
	# 模型可能返回非 JSON；用 JSON.new().parse 取错误码即可，避免在控制台刷解析错误。
	var json: JSON = JSON.new()
	if json.parse(text) == OK:
		return json.data
	# 有些小模型会在 JSON 前后加一句“臣谨奏”。只取出最外层花括号内的一段再试一次；
	# 仍不合法就交给重试/离线兜底，绝不把半截内容送进规则层。
	var start: int = text.find("{")
	var end: int = text.rfind("}")
	if start >= 0 and end > start:
		var trimmed: String = text.substr(start, end - start + 1)
		var json2: JSON = JSON.new()
		if json2.parse(trimmed) == OK:
			return json2.data
	return null


func _validate_plan(candidate: Variant) -> Dictionary:
	var parsed: Dictionary = candidate if candidate is Dictionary else {}
	var plan: Dictionary = {"annotation_reply": "", "warnings": []}
	var warnings: Array = []
	var legal: Dictionary = Rules.legal_all(_state_snapshot)
	for dir in Content.DIRECTIONS:
		var raw: Variant = parsed.get(dir, null)
		var id: String = ""
		var reason: String = ""
		var reading: String = ""
		if raw is Dictionary:
			id = str(raw.get("option", ""))
			reason = _short(str(raw.get("reason", "")), 180)
			reading = _short(str(raw.get("omen_reading", "")), 80)
		if _find_option(legal[dir], id).is_empty():
			warnings.append("%s：模型给了非法或缺失的选项，改用离线脑" % str(Content.DIRECTION_INFO[dir]["label"]))
			plan[dir] = _offline_plan[dir]
		else:
			plan[dir] = {"option": id, "reason": reason if not reason.is_empty() else "臣依国情择此。", "omen_reading": reading if not reading.is_empty() else "天意已览，度力而行。"}
	var reform_raw: Variant = parsed.get("reform", null)
	var reform_id: String = ""
	var reform_reason: String = ""
	if reform_raw is Dictionary:
		reform_id = str(reform_raw.get("option", ""))
		reform_reason = _short(str(reform_raw.get("reason", "")), 220)
	if _find_option(Rules.legal_reform(_state_snapshot), reform_id).is_empty():
		warnings.append("变法：模型给了非法或缺失的选项，改用离线脑")
		plan["reform"] = _offline_plan["reform"]
	else:
		plan["reform"] = {"option": reform_id, "reason": reform_reason if not reform_reason.is_empty() else "臣审时度势，择此新法。"}
	var reply: String = _short(str(parsed.get("annotation_reply", "")), 240)
	plan["annotation_reply"] = reply
	plan["warnings"] = warnings
	return {"plan": plan, "warnings": warnings}


func _find_option(options: Array, id: String) -> Dictionary:
	for option in options:
		if str(option.get("id", "")) == id:
			return option
	return {}


func _short(text: String, max_length: int) -> String:
	var cleaned: String = text.strip_edges().replace("\r", " ").replace("\n", " ")
	while cleaned.find("  ") >= 0:
		cleaned = cleaned.replace("  ", " ")
	if cleaned.length() > max_length:
		cleaned = cleaned.substr(0, max_length) + "…"
	return cleaned
