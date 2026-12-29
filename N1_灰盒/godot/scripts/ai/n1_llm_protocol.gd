class_name N1LLMProtocol
extends RefCounted
## S06 最小 OpenAI 兼容 / LM Studio 薄封装（同步 HTTPClient，headless 可用）。
## 只做一件事：POST {base_url}/chat/completions，返回解析后的 JSON 或错误字典。
## 断网/端点错/模型名错/401/500/超时 → {ok:false, code, message}，不抛、不崩。
## 默认端点 http://127.0.0.1:1234/v1（本地 LM Studio）；API key 仅来自调用方 config，不落仓库。

const DEFAULT_BASE_URL := "http://127.0.0.1:1234/v1"
const DEFAULT_MODEL := "lmstudio"
const DEFAULT_TIMEOUT_SEC := 10.0
const MIN_TIMEOUT_SEC := 8.0
const MAX_TIMEOUT_SEC := 12.0
const CONNECT_TIMEOUT_SEC := 4.0

var base_url: String = DEFAULT_BASE_URL
var model: String = DEFAULT_MODEL
var api_key: String = ""
var timeout_sec: float = DEFAULT_TIMEOUT_SEC


## config 可含 base_url / model / api_key / timeout_sec。
func configure(cfg: Dictionary) -> void:
	if cfg.has("base_url"):
		base_url = _trim_trailing_slash(str(cfg["base_url"]))
	if cfg.has("model"):
		model = str(cfg["model"])
	if cfg.has("api_key"):
		api_key = str(cfg["api_key"])
	if cfg.has("timeout_sec"):
		timeout_sec = clampf(float(cfg["timeout_sec"]), MIN_TIMEOUT_SEC, MAX_TIMEOUT_SEC)


## 主请求：返回 {ok, code, message, status_code, result}。
func request(messages: Array, tools: Array = []) -> Dictionary:
	var body: Dictionary = {
		"model": model,
		"messages": messages,
		"temperature": 0.0,
		"stream": false,
	}
	if not tools.is_empty():
		body["tools"] = tools
		body["tool_choice"] = "auto"
	return _post(base_url + "/chat/completions", JSON.stringify(body))


## 健康检查：GET 宿主根 /health（mock / LM Studio 运维探测用）。
func health_check() -> Dictionary:
	return _http_get(_root_url() + "/health")


func _post(url: String, body: String) -> Dictionary:
	return _do(HTTPClient.METHOD_POST, url, body)


func _http_get(url: String) -> Dictionary:
	return _do(HTTPClient.METHOD_GET, url, "")


func _do(method: int, url: String, body: String) -> Dictionary:
	var parsed: Dictionary = _parse_url(url)
	if not bool(parsed.get("ok", false)):
		return {"ok": false, "code": "BAD_URL", "message": str(parsed.get("reason", "无法解析 URL")), "status_code": 0, "result": {}}
	var http := HTTPClient.new()
	var cerr := http.connect_to_host(str(parsed["host"]), int(parsed["port"]))
	if cerr != OK:
		return {"ok": false, "code": "NETWORK_ERROR", "message": "connect_to_host err=%d" % cerr, "status_code": 0, "result": {}}
	var conn_deadline := Time.get_ticks_msec() + int(CONNECT_TIMEOUT_SEC * 1000.0)
	while http.get_status() == HTTPClient.STATUS_RESOLVING or http.get_status() == HTTPClient.STATUS_CONNECTING:
		http.poll()
		if Time.get_ticks_msec() > conn_deadline:
			http.close()
			return {"ok": false, "code": "TIMEOUT", "message": "连接超时", "status_code": 0, "result": {}}
		OS.delay_msec(5)
	if http.get_status() != HTTPClient.STATUS_CONNECTED:
		http.close()
		return {"ok": false, "code": "NETWORK_ERROR", "message": "连接失败 status=%d" % http.get_status(), "status_code": 0, "result": {}}
	var headers := PackedStringArray(["Content-Type: application/json", "Accept: application/json"])
	if not api_key.is_empty():
		headers.append("Authorization: Bearer " + api_key)
	var rerr := http.request(method, str(parsed["path"]), headers, body)
	if rerr != OK:
		http.close()
		return {"ok": false, "code": "NETWORK_ERROR", "message": "request err=%d" % rerr, "status_code": 0, "result": {}}
	var resp_deadline := Time.get_ticks_msec() + int(timeout_sec * 1000.0)
	while not http.has_response():
		http.poll()
		if Time.get_ticks_msec() > resp_deadline:
			http.close()
			return {"ok": false, "code": "TIMEOUT", "message": "响应超时（%.1fs）" % timeout_sec, "status_code": 0, "result": {}}
		if http.get_status() == HTTPClient.STATUS_DISCONNECTED:
			http.close()
			return {"ok": false, "code": "NETWORK_ERROR", "message": "连接被对端关闭", "status_code": 0, "result": {}}
		OS.delay_msec(5)
	var status_code := http.get_response_code()
	var buf := PackedByteArray()
	while http.get_status() == HTTPClient.STATUS_BODY:
		http.poll()
		var chunk := http.read_response_body_chunk()
		if chunk.size() > 0:
			buf.append_array(chunk)
		elif http.get_status() != HTTPClient.STATUS_BODY:
			break
		else:
			OS.delay_msec(2)
		if Time.get_ticks_msec() > resp_deadline:
			http.close()
			return {"ok": false, "code": "TIMEOUT", "message": "读响应超时", "status_code": status_code, "result": {}}
	http.close()
	var text := buf.get_string_from_utf8()
	if status_code >= 400:
		return {"ok": false, "code": "HTTP_%d" % status_code, "message": _brief(text), "status_code": status_code, "result": {}}
	var parsed_json: Variant = JSON.parse_string(text)
	if parsed_json == null or typeof(parsed_json) != TYPE_DICTIONARY:
		return {"ok": false, "code": "BAD_RESPONSE", "message": "响应不是合法 JSON", "status_code": status_code, "result": {}}
	return {"ok": true, "code": "OK", "message": "", "status_code": status_code, "result": (parsed_json as Dictionary)}


func _brief(text: String) -> String:
	var t := text.strip_edges()
	if t.length() > 200:
		t = t.substr(0, 200)
	return t


func _root_url() -> String:
	var parsed := _parse_url(base_url)
	if not bool(parsed.get("ok", false)):
		return base_url
	return "http://%s:%d" % [str(parsed["host"]), int(parsed["port"])]


func _trim_trailing_slash(s: String) -> String:
	var t := s.strip_edges()
	while t.ends_with("/"):
		t = t.substr(0, t.length() - 1)
	return t


func _parse_url(url: String) -> Dictionary:
	var u := _trim_trailing_slash(url)
	var rest := u
	if u.begins_with("http://"):
		rest = u.substr(7)
	elif u.begins_with("https://"):
		return {"ok": false, "reason": "不支持 https（本地 LM Studio 为明文）"}
	else:
		return {"ok": false, "reason": "仅支持 http:// 前缀"}
	var host_port := rest
	var path := "/"
	var slash := rest.find("/")
	if slash >= 0:
		host_port = rest.substr(0, slash)
		path = rest.substr(slash)
	var host := host_port
	var port := 80
	var colon := host_port.rfind(":")
	if colon >= 0:
		host = host_port.substr(0, colon)
		port = int(host_port.substr(colon + 1))
	if host.is_empty():
		return {"ok": false, "reason": "host 为空"}
	return {"ok": true, "host": host, "port": port, "path": path}
