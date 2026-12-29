extends "res://godot/scripts/ui/pages/page_base.gd"
## S06 AI 国君只读状态页：展示当前来源/模型/开关、最近一次纪要、回执、拒绝与兜底原因。
## 只读：不提供输入框/提交按钮，不调用 gateway.submit，不写状态。
## 数据来源：优先 page_data.ai（独立投影），否则 shell_context.n1.pages.ai（若 reader 未来扩展）。


func _rebuild_page() -> void:
	var root := _begin_scroll_page()
	add_page_header(root, "AI 国君状态（只读）")
	var ai: Dictionary = _ai()
	if ai.is_empty() or not bool(ai.get("available", false)):
		add_placeholder_ribbon(root, "AI 国君模块未接入（只读投影）")
		add_note(root, "本页仅展示 AI 决策来源、纪要、回执与兜底记录；不提供任何操作入口。", UI.C_TEXT)
		return

	var src_card := add_card(root, "当前来源 / 模型", "", "最近一次有效决策的来源")
	add_row(src_card, "国别", _safe_text(ai.get("ruler", ""), "未知"))
	add_row(src_card, "模型来源", _safe_text(ai.get("model_source", ""), "offline"))
	add_row(src_card, "本年度兜底次数", _safe_text(ai.get("fallback_this_year", 0), "0"))

	var mins: Array = ai.get("public_minutes", []) if ai.get("public_minutes") is Array else []
	if not mins.is_empty():
		var last: Dictionary = mins[-1] if mins[-1] is Dictionary else {}
		var mc := add_card(root, "最近一次纪要", "", "季度决策纪要（结构化）")
		add_row(mc, "年份/月份", "%s 年 %d 月" % [_safe_text(last.get("year", "?"), "?"), int(last.get("month", 0))])
		add_row(mc, "季节", _safe_text(last.get("season", ""), "?"))
		add_row(mc, "来源", _safe_text(last.get("source", ""), "?"))
		add_row(mc, "目标", _safe_text(last.get("goals", ""), "—"))
		add_row(mc, "判断", _safe_text(last.get("judgment", ""), "—"))
		add_row(mc, "情绪", _safe_text(last.get("mood", ""), "—"))
		add_row(mc, "下季计划", _safe_text(last.get("next_plan", ""), "—"))
		add_row(mc, "兜底原因", _safe_text(last.get("fallback_reason", ""), "无"))
		var refs: Array = last.get("receipt_refs", []) if last.get("receipt_refs") is Array else []
		add_row(mc, "关联回执", _join(refs) if not refs.is_empty() else "无")
	else:
		add_card(root, "最近一次纪要", "", "尚无季度纪要")

	var recs: Array = ai.get("last_receipts", []) if ai.get("last_receipts") is Array else []
	var rc := add_card(root, "最近回执", "", "最近一次有效决策产生的回执")
	if recs.is_empty():
		add_row(rc, "回执", "无")
	else:
		for r in recs:
			if r is Dictionary:
				add_row(rc, str(r.get("kind", "?")), "%s (%s)" % [str(r.get("receipt_id", "?")), str(r.get("code", "?"))])

	var log: Array = ai.get("rejection_log", []) if ai.get("rejection_log") is Array else []
	var lc := add_card(root, "拒绝 / 兜底记录", "", "最近被拒绝或触发兜底的事件")
	if log.is_empty():
		add_row(lc, "记录", "无")
	else:
		for ev in log:
			if ev is Dictionary:
				add_row(lc, str(ev.get("kind", ev.get("tool", "?"))), "%s / %s" % [str(ev.get("code", "")), str(ev.get("reason", ""))])


func _ai() -> Dictionary:
	if page_data is Dictionary and page_data.get("ai") is Dictionary:
		return page_data["ai"]
	if shell_context is Dictionary:
		var n1: Variant = shell_context.get("n1", {})
		if n1 is Dictionary:
			var pages: Dictionary = n1.get("pages", {}) if n1.get("pages") is Dictionary else {}
			if pages.get("ai") is Dictionary:
				return pages["ai"]
	return {}


func _join(arr: Array) -> String:
	var parts: Array = []
	for a in arr:
		parts.append(str(a))
	return ", ".join(parts)
