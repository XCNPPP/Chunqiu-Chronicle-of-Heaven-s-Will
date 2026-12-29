class_name N1AIPrompt
extends RefCounted
## S06 AI 国君提示词与工具 schema 构建器（纯静态，无副作用）。
## 工具冻结为 4 个：observe_state / submit_intent / query_receipts / end_period。
## submit_intent 的 kind enum 动态来自 gateway.allowed_kinds("ai")，禁止列出未实现 kind。

const TOOL_OBSERVE := "observe_state"
const TOOL_SUBMIT := "submit_intent"
const TOOL_QUERY := "query_receipts"
const TOOL_END := "end_period"
const MAX_PACKAGE := 4
const MAX_REASON := 200
const TOOL_NAMES: Array = [TOOL_OBSERVE, TOOL_SUBMIT, TOOL_QUERY, TOOL_END]

const SEASONS: Dictionary = {1: "spring", 4: "summer", 7: "autumn", 10: "winter"}
const SEASON_LABEL: Dictionary = {1: "春", 4: "夏", 7: "秋", 10: "冬"}


static func season_of(month: int) -> String:
	return str(SEASONS.get(month, "q" + str(month)))


static func season_label(month: int) -> String:
	return str(SEASON_LABEL.get(month, str(month) + "月"))


static func _join(arr: Array) -> String:
	var parts: Array = []
	for a in arr:
		parts.append(str(a))
	return ", ".join(parts)


static func build_system_prompt(season: String, allowed_kinds: Array) -> String:
	var kinds := _join(allowed_kinds)
	return ("你是春秋时期的诸侯国国君 AI 幕僚，职责是在一季之初观察国势并提出治理意图。\n" \
		+ "硬性规则：\n" \
		+ "1. 只允许通过工具调用（function call）行动；自然语言输出永不执行、视为无效。\n" \
		+ "2. 可用工具仅 4 个：observe_state（只读）、submit_intent（提交意图）、query_receipts（查回执）、end_period（结束本季）。\n" \
		+ "3. submit_intent 的 kind 只能是以下白名单：%s。其他 kind 一律拒绝。\n" \
		+ "4. 每条 submit_intent 的 reason 不超过 %d 字；意图包最多 %d 条，逐条提交、逐条拿回执。\n" \
		+ "5. 单季预算：最多 4 次模型调用或 6 个工具回合，先到者停；超限走离线兜底。\n" \
		+ "6. 决策完成后必须调用 end_period 给出本季判断/得失/情绪/下季计划。\n" \
		+ "7. 不越权：不读取文件、不联网、不直接改数值；一切变更只经 submit_intent。\n" \
		+ "本季为 %s。请基于国势摘要决策。") % [kinds, MAX_REASON, MAX_PACKAGE, season]


static func build_state_text(rm: Dictionary) -> String:
	var clock: Dictionary = rm.get("clock", {}) if rm.get("clock") is Dictionary else {}
	var hl: Dictionary = rm.get("headline", {}) if rm.get("headline") is Dictionary else {}
	var fin: Dictionary = rm.get("finance", {}) if rm.get("finance") is Dictionary else {}
	var fiscal: Dictionary = fin.get("fiscal", {}) if fin.get("fiscal") is Dictionary else {}
	var gran: Dictionary = rm.get("granary", {}) if rm.get("granary") is Dictionary else {}
	var lines: Array = []
	lines.append("日期：%s-%s-%s（已过 %s 日）" % [str(clock.get("year", "?")), str(clock.get("month", "?")), str(clock.get("day", "?")), str(clock.get("days_elapsed", "?"))])
	lines.append("国库现金：%s 钱" % str(hl.get("treasury_cash_qian", "?")))
	lines.append("国库粮（总）：%s" % str(hl.get("treasury_grain_total", "?")))
	lines.append("民间现金合计：%s 钱" % str(hl.get("private_cash_qian_total", "?")))
	lines.append("税负欠缴（截至当前）：%s 钱" % str(hl.get("tax_arrears_qian_asof", "?")))
	lines.append("粮仓总库存：%s / 总仓容：%s" % [str(gran.get("total_stock", "?")), str(gran.get("total_capacity", "?"))])
	var policy: Dictionary = fiscal.get("policy", {}) if fiscal.get("policy") is Dictionary else {}
	lines.append("现行税政：口赋 %s / 户赋 %s" % [str(policy.get("poll_per_adult_qian", "?")), str(policy.get("household_qian", "?"))])
	var distress: Dictionary = fiscal.get("distress", {}) if fiscal.get("distress") is Dictionary else {}
	lines.append("民困告警：%s" % ("是" if bool(distress.get("active", false)) else "否"))
	return "\n".join(lines)


static func build_tools(allowed_kinds: Array) -> Array:
	var kinds: Array = []
	for k in allowed_kinds:
		kinds.append(str(k))
	var package_schema: Dictionary = {
		"type": "array",
		"maxItems": MAX_PACKAGE,
		"items": {
			"type": "object",
			"properties": {
				"kind": {"type": "string", "enum": kinds.duplicate(), "description": "意图类型（白名单）"},
				"payload": {"type": "object", "description": "意图载荷，按各 kind 契约"},
				"reason": {"type": "string", "description": "决策理由，≤%d 字" % MAX_REASON},
			},
			"required": ["kind", "payload"],
			"additionalProperties": false,
		},
		"description": "可选意图包，1..%d 条，逐条提交" % MAX_PACKAGE,
	}
	return [
		{"type": "function", "function": {
			"name": TOOL_OBSERVE,
			"description": "重新读取当前完整国势（只读，不改变状态）。",
			"parameters": {"type": "object", "properties": {}, "additionalProperties": false},
		}},
		{"type": "function", "function": {
			"name": TOOL_SUBMIT,
			"description": "提交治理意图：单条（kind+payload）或意图包（package，1..%d 条），逐条走 Gateway 拿回执。" % MAX_PACKAGE,
			"parameters": {
				"type": "object",
				"properties": {
					"kind": {"type": "string", "enum": kinds.duplicate(), "description": "单条意图类型（白名单）"},
					"payload": {"type": "object", "description": "意图载荷，按 kind 契约"},
					"reason": {"type": "string", "description": "决策理由，≤%d 字" % MAX_REASON},
					"package": package_schema,
				},
				"additionalProperties": false,
			},
		}},
		{"type": "function", "function": {
			"name": TOOL_QUERY,
			"description": "查询本季已提交意图的回执（只读）。",
			"parameters": {"type": "object", "properties": {"limit": {"type": "integer", "minimum": 1, "maximum": 50}}, "additionalProperties": false},
		}},
		{"type": "function", "function": {
			"name": TOOL_END,
			"description": "结束本季决策：给出本季目标/判断/得失/情绪/下季计划。",
			"parameters": {
				"type": "object",
				"properties": {
					"goals": {"type": "string"},
					"judgment": {"type": "string"},
					"tradeoffs": {"type": "string"},
					"mood": {"type": "string"},
					"next_plan": {"type": "string"},
				},
				"additionalProperties": false,
			},
		}},
	]


static func build_user_prompt(season: String, year: int, month: int, state_text: String, receipts: Array, rejections: Array) -> String:
	var lines: Array = []
	lines.append("%s（%d 年 %d 月）开局。以下是当前国势：\n%s" % [season_label(month), year, month, state_text])
	if not receipts.is_empty():
		var parts: Array = []
		for r in receipts:
			if r is Dictionary:
				parts.append("%s(%s):%s" % [str(r.get("kind", "?")), str(r.get("receipt_id", "?")), str(r.get("code", "?"))])
		lines.append("本季已成功提交回执：" + ", ".join(parts))
	if not rejections.is_empty():
		var parts2: Array = []
		for r in rejections:
			if r is Dictionary:
				parts2.append("%s:%s" % [str(r.get("kind", "?")), str(r.get("code", "?"))])
		lines.append("本季被拒：" + ", ".join(parts2))
	lines.append("请决策：用 submit_intent 提交意图，最后用 end_period 结束。")
	return "\n".join(lines)
