extends "res://godot/scripts/ui/pages/page_base.gd"
## S03 国势总览：读数来自 game_shell 注入的纯数据投影（shell_context.n1，源自真实 N1ReadModel）。
## 页面不持有会话对象、不调用 gateway、不写规则；未注入/失败时显示「未接/不可用 + 原因」，不伪造 0。
## W2-04 遗留边界：顶栏仍由夹具 status_strip 驱动（壳层兼容保留），本页只读展示真实规则投影。


func _n1() -> Dictionary:
	var v: Variant = shell_context.get("n1", {})
	return (v as Dictionary) if v is Dictionary else {}


func _line(r: Dictionary) -> String:
	var text: String = "%s ｜ 来源 %s" % [str(r.get("value", "未提供")), str(r.get("field", "未提供"))]
	var note: String = str(r.get("note", ""))
	if not note.is_empty():
		text += " ｜ " + note
	return text


func _add_real_card(parent: VBoxContainer, title_text: String, card_name: String, rows: Array, subtitle_text: String = "") -> void:
	var card: VBoxContainer = add_card(parent, title_text, subtitle_text)
	card.name = card_name
	if rows.is_empty():
		add_row(card, "记录", "暂无（字段为空或未提供）", UI.C_DIM, 110.0)
		return
	for raw in rows:
		if raw is Dictionary:
			var r: Dictionary = raw as Dictionary
			var shown_value: String = str(r.get("value", "未提供"))
			var color: Color = UI.C_TEXT
			if shown_value.contains("未提供") or shown_value.contains("未接") or shown_value.contains("不可用"):
				color = UI.C_WARN
			add_row(card, str(r.get("label", "读数")), _line(r), color, 190.0)


func _rebuild_page() -> void:
	var col: VBoxContainer = _begin_scroll_page()
	add_page_header(col, "N1 收口 · 只读外壳 · 真实规则投影")
	var n1: Dictionary = _n1()
	var pages: Dictionary = (n1.get("pages", {}) as Dictionary) if (n1.get("pages") is Dictionary) else {}
	var ov: Dictionary = (pages.get("overview", {}) as Dictionary) if (pages.get("overview") is Dictionary) else {}
	var ok: bool = bool(n1.get("ok", false)) and bool(ov.get("ok", false))
	var strip: Dictionary = page_data.get("status_strip", {}) as Dictionary

	if not ok:
		var reason: String = str(ov.get("reason", n1.get("reason", "未注入 N1 会话（N1ReadModel 不可用）")))
		add_placeholder_ribbon(col, "占位总览 · 未接 / 不可用：%s · 保留占位结构与数据边界，不展示编造读数" % reason)
		var down: VBoxContainer = add_card(col, "真实数据不可用（未接）", "页面只接收 game_shell 注入的只读投影（shell_context.n1）。")
		down.name = "OverviewUnavailable"
		add_row(down, "原因", reason, UI.C_WARN, 110.0)
		add_row(down, "数据来源", "N1ReadModel 不可用（会话未注入或装配/读取失败）", UI.C_TEXT, 110.0)
		add_row(down, "处理", "保持只读，不伪造 0；会话恢复后由 game_shell 刷新投影", UI.C_TEXT, 110.0)
		var placeholder: VBoxContainer = add_card(col, "占位总览结构（字段位保留）", "以下为 W3–W7 规则域占位字段，未接入前不显示编造数值。")
		placeholder.name = "OverviewPlaceholder"
		add_row(placeholder, "仓廪 / 粮仓", "未接（W3 仓储账本）", UI.C_DIM, 110.0)
		add_row(placeholder, "田亩 / 地力", "未接（W3 田亩读数）", UI.C_DIM, 110.0)
		add_row(placeholder, "工坊 / 工程", "未接（W4 工料/工程，available.works=false）", UI.C_DIM, 110.0)
		add_row(placeholder, "戍卒 / 军务", "未接（W5+ 未接入）", UI.C_DIM, 110.0)
		add_row(placeholder, "民心 / 支持", "未接（N1ReadModel.officials/destiny/ai.available=false）", UI.C_DIM, 110.0)
		_add_boundary_card(col, strip)
		add_note(col, "只读外壳不读取真实存档、不调用模型、不写回规则；真实投影不可用时不展示任何虚构读数。")
		return

	var clock: Dictionary = (n1.get("clock", {}) as Dictionary) if (n1.get("clock") is Dictionary) else {}
	var meta: Dictionary = (n1.get("meta", {}) as Dictionary) if (n1.get("meta") is Dictionary) else {}
	add_placeholder_ribbon(col, "真实规则 · 国势总览读数来自 N1ReadModel（live session 只读投影）· 页面不提交任何治理意图、不写规则状态")

	var time_card: VBoxContainer = add_card(col, "岁时与数据来源（N1ReadModel.clock / meta）", "每个数值下方标注读取路径；真实规则来源见注记。")
	time_card.name = "OverviewClock"
	add_row(time_card, "日期", "%s ｜ 来源 N1ReadModel.clock（year/month/day）" % str(clock.get("date_label", "未提供")), UI.C_TEXT, 110.0)
	add_row(time_card, "季", "%s ｜ 来源 N1ReadModel.clock.month=%s（月份派生）" % [str(clock.get("season", "未提供")), str(clock.get("month", "?"))], UI.C_TEXT, 110.0)
	add_row(time_card, "已过日数", "%s 日 ｜ 来源 N1ReadModel.clock.days_elapsed" % str(clock.get("days_elapsed", "未提供")), UI.C_TEXT, 110.0)
	add_row(time_card, "国别 / 种子", "%s ｜ seed=%s ｜ 来源 meta.nation_id / meta.seed" % [str(meta.get("nation_id", "未提供")), str(meta.get("seed", "未提供"))], UI.C_TEXT, 110.0)
	add_row(time_card, "数据来源", "%s ｜ fixture=%s ｜ read_only=%s ｜ 来源 meta.source / meta.fixture / meta.read_only" % [str(meta.get("source", "未提供")), str(meta.get("fixture", "未提供")), str(meta.get("read_only", "未提供"))], UI.C_TEXT, 110.0)
	add_row(time_card, "规则版本", "%s ｜ 来源 meta.rule_versions" % _kv_brief(meta.get("rule_versions")), UI.C_TEXT, 110.0)

	_add_real_card(col, "国势读数（真实规则）", "OverviewReadings", (ov.get("metrics", []) as Array) if (ov.get("metrics") is Array) else [], "读数逐项标注来源路径与规则口径；页面汇总项已明确标注为非规则字段。")
	_add_real_card(col, "财政小结（W4-01 赋税）", "OverviewFiscal", (ov.get("fiscal_summary", []) as Array) if (ov.get("fiscal_summary") is Array) else [], "本期为当月评定（每月 15 日产生）与最近账本；年初至今应征/实收在 headline 为 null 时标未提供。")
	_add_real_card(col, "未接 / 不可用指标（字段缺口）", "OverviewUnavailableMetrics", (ov.get("unavailable", []) as Array) if (ov.get("unavailable") is Array) else [], "规则层没有的字段如实标未接/未提供并给出原因，不以 0 冒充。")

	var recent: Dictionary = (ov.get("recent", {}) as Dictionary) if (ov.get("recent") is Dictionary) else {}
	var recent_card: VBoxContainer = add_card(col, "最近要闻（timeline / 规则账本）", "N1ReadModel.timeline 为治理回执；为空时改列 W4-01 账本最近记录。")
	recent_card.name = "OverviewRecent"
	add_row(recent_card, "来源说明", str(recent.get("note", "暂无")), UI.C_DIM, 110.0)
	var recent_rows: Array = (recent.get("rows", []) as Array) if (recent.get("rows") is Array) else []
	if recent_rows.is_empty():
		add_row(recent_card, "最近 5 条", "暂无（timeline 与账本窗口均为空）", UI.C_DIM, 110.0)
	for raw in recent_rows:
		if raw is Dictionary:
			var r: Dictionary = raw as Dictionary
			add_row(recent_card, str(r.get("label", "记录")), _line(r), UI.C_TEXT, 190.0)

	_add_boundary_card(col, strip)
	add_note(col, "字段缺口：" + "；".join(_str_array(ov.get("gaps"))))
	add_note(col, "数据来源路径：N1ReadModel（live session 只读）；页面不调用 gateway、不写规则状态、不读 W2 演示夹具假值（顶栏为 W2 壳层兼容保留）。")


func _str_array(v: Variant) -> Array:
	var out: Array = []
	if v is Array:
		for item in v as Array:
			out.append(str(item))
	return out


func _kv_brief(v: Variant) -> String:
	if not (v is Dictionary):
		return "未提供"
	var d: Dictionary = v as Dictionary
	if d.is_empty():
		return "未记录（空字典）"
	var parts: Array = []
	for k in d.keys():
		parts.append("%s=%s" % [str(k), str(d[k])])
	return " ｜ ".join(parts)


func _add_boundary_card(col: VBoxContainer, strip: Dictionary) -> void:
	var counts: Dictionary = (shell_context.get("counts", {}) as Dictionary) if (shell_context.get("counts") is Dictionary) else {}
	var boundary: VBoxContainer = add_card(col, "页面与数据边界", "", "只读")
	boundary.name = "OverviewBoundary"
	add_row(boundary, "当前页", "国势总览 · 只读壳（默认页由 GameShell 固定）", UI.C_TEXT, 110.0)
	add_row(boundary, "页面", "%d 个只读页面壳" % int(counts.get("pages", 0)), UI.C_TEXT, 110.0)
	add_row(boundary, "全图实体", "%d 个占位标记 / %d 类" % [int(counts.get("entities", 0)), int(counts.get("kinds", 0))], UI.C_TEXT, 110.0)
	add_row(boundary, "图层", "%d 层固定层序（地图页可本地显隐）" % int(counts.get("layers", 0)), UI.C_TEXT, 110.0)
	add_row(boundary, "规则域", "仓廪 / 田亩 / 工坊 / 戍卒 属于 W3–W7 规则域；本页仅国势总览只读投影", UI.C_GOLD, 110.0)
	add_row(boundary, "玩家权限", "只读浏览：无建造/征兵/调税/任免/出兵入口", UI.C_GOLD, 110.0)
	if not strip.is_empty():
		add_row(boundary, "W2 顶栏兼容", "顶栏与状态栏仍由占位夹具 status_strip 驱动（旧测试契约保留），不用于本页真实读数", UI.C_DIM, 110.0)
