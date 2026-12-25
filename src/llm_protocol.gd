extends RefCounted
## 本地模型协议的小工具：
## - LM Studio / 通用 OpenAI 兼容服务：/v1/models、/v1/chat/completions
## - Ollama 原生服务：/api/tags、/api/chat
## 只负责组装请求与拆响应，不判断游戏意愿是否合法。

const DEFAULT_BASE_URL := "http://127.0.0.1:1234/v1"


static func normalize_base(raw: String, default_url: String = DEFAULT_BASE_URL) -> String:
	var result: String = raw.strip_edges()
	if result.is_empty():
		result = default_url
	if not result.begins_with("http://") and not result.begins_with("https://"):
		result = "http://" + result
	while result.ends_with("/"):
		result = result.left(result.length() - 1)
	return result


static func openai_base(base_url: String) -> String:
	var result: String = normalize_base(base_url)
	if result.ends_with("/v1"):
		return result
	var marker: int = result.find("/v1/")
	if marker >= 0:
		return result.substr(0, marker + 3)
	return result + "/v1"


static func models_url(base_url: String, api_mode: String) -> String:
	if api_mode == "openai":
		return openai_base(base_url) + "/models"
	return normalize_base(base_url) + "/api/tags"


static func chat_url(base_url: String, api_mode: String) -> String:
	if api_mode == "openai":
		return openai_base(base_url) + "/chat/completions"
	return normalize_base(base_url) + "/api/chat"


static func provider_label(base_url: String, api_mode: String) -> String:
	if api_mode == "openai":
		if base_url.contains("127.0.0.1:1234") or base_url.contains("localhost:1234"):
			return "LM Studio"
		return "OpenAI 兼容"
	return "Ollama"


static func chat_payload(
	model: String,
	messages: Array,
	api_mode: String,
	json_mode: bool,
	json_schema: Dictionary,
	temperature: float,
	max_tokens: int
) -> Dictionary:
	if api_mode == "openai":
		var payload: Dictionary = {
			"model": model,
			"messages": messages,
			"stream": false,
			"temperature": temperature,
			"max_tokens": max_tokens,
		}
		if json_mode and not json_schema.is_empty():
			# LM Studio 只接受 json_schema / text；它不接受 json_object。
			payload["response_format"] = {
				"type": "json_schema",
				"json_schema": json_schema,
			}
		return payload
	var payload_ollama: Dictionary = {
		"model": model,
		"messages": messages,
		"stream": false,
		"options": {
			"temperature": temperature,
			"num_predict": max_tokens,
		},
	}
	if json_mode:
		payload_ollama["format"] = "json"
	return payload_ollama


static func extract_content(response: Variant, api_mode: String) -> String:
	if not (response is Dictionary):
		return ""
	var data: Dictionary = response
	var message: Variant = null
	if api_mode == "openai":
		var choices: Variant = data.get("choices", [])
		if choices is Array and not (choices as Array).is_empty() and choices[0] is Dictionary:
			message = (choices[0] as Dictionary).get("message", null)
	else:
		message = data.get("message", null)
	if message is Dictionary:
		return str((message as Dictionary).get("content", ""))
	return ""


static func extract_models(parsed: Variant, api_mode: String) -> Array[String]:
	var names: Array[String] = []
	if not (parsed is Dictionary):
		return names
	var data: Dictionary = parsed
	if api_mode == "openai":
		var rows: Variant = data.get("data", [])
		if rows is Array:
			for row in rows:
				if row is Dictionary:
					var id: String = str((row as Dictionary).get("id", ""))
					if id != "" and not names.has(id):
						names.append(id)
	else:
		var rows_ollama: Variant = data.get("models", [])
		if rows_ollama is Array:
			for row in rows_ollama:
				if row is Dictionary:
					var name: String = str((row as Dictionary).get("name", ""))
					if name != "" and not names.has(name):
						names.append(name)
	return names
