class_name N1AISession
extends RefCounted
## S06 AI 国君持久模块：最小 ai_memory + 季度纪要 quarter_minutes + read_model 投影。
## 满足 N1LiveSession 模块契约：snapshot_state / restore_state / on_day / read_model_fragment / intent_specs。
## 本模块不注册任何 intent（kind 均由 W4/W5 模块经 gateway 暴露），故 intent_specs() 返回空。
## 数据来源只经 AI brain 写入；本模块不调用 gateway.submit，不提供任何输入/按钮工具。

const SCHEMA_VERSION := 1
const ACTOR := "ai"

const _KNOWN_MODEL_SOURCES := ["offline", "lmstudio", "lmstudio_fallback"]


var _seed: int = 0
var _nation_id: String = ""
var _model_source: String = "offline"   # 最近一次有效决策的来源（映射为 read_model 口径）
var _fallback_this_year: int = 0
var _ai_memory: Array = []               # 最小记忆：每季一条，最多 12 条（一年四季 × 3 年）
var _quarter_minutes: Array = []         # 结构化纪要，追加式
var _last_receipts: Array = []           # 最近一次（有效）决策产生的回执快照，最多 8 条
var _rejection_log: Array = []           # 拒绝/兜底事件日志，最多 20 条
var _last_error: String = ""


static func create(config: Dictionary) -> Dictionary:
	var m := new()
	if config.has("seed"):
		m._seed = int(config["seed"])
	if config.has("nation_id"):
		m._nation_id = str(config["nation_id"])
	return {"ok": true, "module": m, "code": "OK", "message": ""}


## 记录一季纪要。由 AI brain 在每季决策结束时调用（唯一写入入口）。
func record_quarter(minutes: Dictionary, receipts: Array = [], rejections: Array = []) -> void:
	var entry: Dictionary = {
		"year": int(minutes.get("year", 0)),
		"month": int(minutes.get("month", 0)),
		"season": str(minutes.get("season", "")),
		"source": str(minutes.get("source", "")),
		"goals": str(minutes.get("goals", "")),
		"judgment": str(minutes.get("judgment", "")),
		"tradeoffs": str(minutes.get("tradeoffs", "")),
		"expectations": str(minutes.get("expectations", "")),
		"actuals": str(minutes.get("actuals", "")),
		"mood": str(minutes.get("mood", "")),
		"next_plan": str(minutes.get("next_plan", "")),
		"receipt_refs": _as_str_array(minutes.get("receipt_refs", [])),
		"rejections": _as_str_array(minutes.get("rejections", [])),
		"fallback_reason": str(minutes.get("fallback_reason", "")),
		"llm_calls": int(minutes.get("llm_calls", 0)),
		"tool_rounds": int(minutes.get("tool_rounds", 0)),
	}
	_quarter_minutes.append(entry)
	var mem: Dictionary = {
		"year": int(entry["year"]),
		"season": str(entry["season"]),
		"mood": str(entry["mood"]),
		"next_plan": str(entry["next_plan"]),
		"source": str(entry["source"]),
		"receipt_count": int(entry["receipt_refs"].size()),
		"fallback": str(entry["fallback_reason"]),
	}
	_ai_memory.append(mem)
	if _ai_memory.size() > 12:
		_ai_memory = _ai_memory.slice(_ai_memory.size() - 12)
	if not receipts.is_empty():
		_last_receipts = []
		for r in receipts:
			if r is Dictionary:
				_last_receipts.append(r)
			if _last_receipts.size() >= 8:
				break
	_model_source = _map_source(str(entry["source"]))
	if str(entry["fallback_reason"]) != "":
		_fallback_this_year += 1
	for r in rejections:
		if r is Dictionary:
			_append_rejection(r)
	_last_error = ""


## 外部（brain 或测试）登记一次未落入纪要的拒绝/兜底事件。
func log_rejection(ev: Dictionary) -> void:
	_append_rejection(ev)


func _append_rejection(ev: Dictionary) -> void:
	var item: Dictionary = {
		"kind": str(ev.get("kind", "")),
		"code": str(ev.get("code", "")),
		"reason": str(ev.get("reason", "")),
		"tool": str(ev.get("tool", "")),
		"request_id": str(ev.get("request_id", "")),
	}
	_rejection_log.append(item)
	if _rejection_log.size() > 20:
		_rejection_log = _rejection_log.slice(_rejection_log.size() - 20)


func _as_str_array(v) -> Array:
	var out: Array = []
	if v is Array:
		for x in v:
			out.append(str(x))
	return out


## read_model 口径：offline_brain→offline；llm:<m>→lmstudio；fallback:<reason>→lmstudio_fallback。
func _map_source(source: String) -> String:
	if source == "offline_brain":
		return "offline"
	if source.begins_with("llm:"):
		return "lmstudio"
	if source.begins_with("fallback:"):
		return "lmstudio_fallback"
	return "offline"


# ── 模块契约 ──────────────────────────────────────────────
func snapshot_state() -> Dictionary:
	return {
		"schema_version": SCHEMA_VERSION,
		"seed": _seed,
		"nation_id": _nation_id,
		"model_source": _model_source,
		"fallback_this_year": _fallback_this_year,
		"ai_memory": _deep_copy(_ai_memory),
		"quarter_minutes": _deep_copy(_quarter_minutes),
		"last_receipts": _deep_copy(_last_receipts),
		"rejection_log": _deep_copy(_rejection_log),
	}


func restore_state(state: Dictionary) -> Dictionary:
	if not (state is Dictionary):
		return {"ok": false, "message": "restore_state 需要字典"}
	for k in ["seed", "nation_id", "model_source", "fallback_this_year", "ai_memory", "quarter_minutes", "last_receipts", "rejection_log"]:
		if not state.has(k):
			return {"ok": false, "message": "缺少字段 " + k}
	_seed = int(state["seed"])
	_nation_id = str(state["nation_id"])
	_model_source = str(state["model_source"])
	_fallback_this_year = int(state["fallback_this_year"])
	_ai_memory = _deep_copy(state["ai_memory"])
	_quarter_minutes = _deep_copy(state["quarter_minutes"])
	_last_receipts = _deep_copy(state["last_receipts"])
	_rejection_log = _deep_copy(state["rejection_log"])
	return {"ok": true, "message": ""}


func on_day(_session) -> Dictionary:
	# AI 国君只在季度决策点行动；日常逐日不做事。这里仅重置年度兜底计数标记（由 brain 驱动，不自行决策）。
	return {"ok": true}


func intent_specs() -> Array:
	return []


func read_model_fragment(_sections: Array = []) -> Dictionary:
	var fragment: Dictionary = {
		"ai": {
			"available": true,
			"source": "real_rules",
			"schema_version": SCHEMA_VERSION,
			"ruler": _nation_id,
			"model_source": _model_source,
			"last_receipts": _deep_copy(_last_receipts),
			"public_minutes": _deep_copy(_quarter_minutes),
			"fallback_this_year": _fallback_this_year,
			"rejection_log": _deep_copy(_rejection_log),
			"last_error": _last_error,
		},
		"headline_extra": {
			"ai_model_source": _model_source,
			"ai_fallback_this_year": _fallback_this_year,
		},
	}
	return fragment


func _deep_copy(v) -> Variant:
	var j := JSON.stringify(v)
	if j == null or j == "":
		return v
	var p: Variant = JSON.parse_string(j)
	return p if p != null else v
