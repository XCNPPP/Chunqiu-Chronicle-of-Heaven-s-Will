extends "res://godot/scripts/ui/pages/page_base.gd"
## S07 国史 / 秘录页（挂在 history 页）：因果时间线 + 占卜预测与岁末实绩对照 + 四祭纪要 + 批注账本 + 国君纪要引用。
## 纯只读渲染 session.read_model(...) 的投影；不出现任何编辑控件（本页全程无输入）。

const TIMELINE_LIMIT: int = 26

var _n1_session: Variant = null


# ── 占位文案钩子（由 history_page.gd 覆写；保持 W2-04 契约关键词） ──

func _ribbon_text() -> String:
	return "占位页 · 国史 / 秘录、因果时间线、纪要引用与降灾待 W6/W7 接入 · 本页不展示真实史册或秘录"


func _structure_title() -> String:
	return "国史 / 秘录占位结构"


func _structure_subtitle() -> String:
	return "国史按年记因果，秘录存未公开的暗线；密谈与批注只作心证，不替代规则。"


func _structure_rows() -> Array:
	return [["编年", "待 W6 接入（占位）"], ["纪要", "待 W6 接入（占位）"], ["预言与事后对照", "待 W6/W7 接入（占位）"], ["降灾记录", "待 W6 接入（占位）"], ["天意密谈 / 批注", "待 W7 接入（占位）"], ["国君与天意关系摘要", "待 W6 接入（占位）"]]


func _boundary_title() -> String:
	return "本页占位边界"


func _boundary_rows() -> Array:
	return [["数据来源", "占位夹具未提供编年、纪要或秘录正文"], ["展示规则", "只列占位结构；不编造年份、人物、事件或预言"], ["禁止入口", "无编年 / 秘录切换、祈福、降灾或降灾结算"], ["操作边界", "无模型调用、无纪要把关入口、无状态写回"]]


func set_n1_runtime(p_session: Variant) -> void:
	_n1_session = p_session


func _bundle() -> Dictionary:
	if _n1_session == null or typeof(_n1_session) != TYPE_OBJECT or not is_instance_valid(_n1_session):
		return {}
	if not _n1_session.has_method("read_model"):
		return {}
	var rm_v: Variant = _n1_session.call("read_model", ["destiny", "timeline", "clock", "meta", "ai"])
	if typeof(rm_v) != TYPE_DICTIONARY:
		return {}
	var rm: Dictionary = rm_v
	var d_v: Variant = rm.get("destiny", {})
	if typeof(d_v) != TYPE_DICTIONARY or not bool((d_v as Dictionary).get("available", false)):
		return {}
	return rm


func _rebuild_page() -> void:
	var rm: Dictionary = _bundle()
	if rm.is_empty():
		_render_placeholder()
		return
	_render_history(rm)


func _render_placeholder() -> void:
	var col: VBoxContainer = _begin_scroll_page()
	add_page_header(col, "只读骨架 · 占位数据")
	add_placeholder_ribbon(col, _ribbon_text())
	var columns: HBoxContainer = HBoxContainer.new()
	columns.name = "PlaceholderColumns"
	columns.add_theme_constant_override("separation", 14)
	col.add_child(columns)
	var left: VBoxContainer = VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 1.32
	columns.add_child(left)
	var left_body: VBoxContainer = add_card(left, _structure_title(), _structure_subtitle(), "结构占位")
	for row in _structure_rows():
		var pair: Array = row as Array
		if pair.size() >= 2:
			add_row(left_body, str(pair[0]), str(pair[1]), UI.C_TEXT, 122.0)
	var right: VBoxContainer = VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.size_flags_stretch_ratio = 0.86
	columns.add_child(right)
	var right_body: VBoxContainer = add_card(right, _boundary_title(), "", "只读")
	for row2 in _boundary_rows():
		var pair2: Array = row2 as Array
		if pair2.size() >= 2:
			add_row(right_body, str(pair2[0]), str(pair2[1]), UI.C_DIM, 92.0)
	add_note(col, "本页只显示占位结构与夹具已有信息；不调用规则结算、不读取真实存档、不连接模型，也没有任何治理操作。")


# ────────────────────────────────────────────────────────────
# 真实国史 / 秘录渲染
# ────────────────────────────────────────────────────────────

func _render_history(rm: Dictionary) -> void:
	var destiny: Dictionary = rm.get("destiny", {}) if rm.get("destiny", {}) is Dictionary else {}
	var clock: Dictionary = rm.get("clock", {}) if rm.get("clock", {}) is Dictionary else {}
	var timeline: Array = rm.get("timeline", []) if rm.get("timeline", []) is Array else []
	var col: VBoxContainer = _begin_scroll_page()
	add_page_header(col, "国史与秘录 · 因果时间线（W7 真实规则投影）")
	add_note(col, "编年与因果时间线为真实规则投影（占卜 → 托梦/回执 → 封存 → 国君纪要引用 → 四祭 → 岁末实际摘要，每条带 tick/来源/receipt 或 ledger 引用）；人物列传与议政卷宗待 W5→W6 接入（占位）。", UI.C_GOLD_DIM)

	# 1) 因果时间线
	var tl_body: VBoxContainer = add_card(col, "因果时间线（含天意 / 国君纪要 / 四时祭祀）", "按 days_elapsed 升序合并：回执时间线（gateway/rule_ledger/destiny…）+ 模块 timeline_extra；来源与 receipt_id/ledger 引用逐条可见。", "当前 %d 年 %d 月 %d 日 · 共 %d 条" % [int(clock.get("year", 0)), int(clock.get("month", 0)), int(clock.get("day", 0)), timeline.size()])
	if timeline.is_empty():
		add_note(tl_body, "时间线为空。", UI.C_DIM)
	else:
		var start_i: int = maxi(0, timeline.size() - TIMELINE_LIMIT)
		for i in range(start_i, timeline.size()):
			if not (timeline[i] is Dictionary):
				continue
			var t: Dictionary = timeline[i]
			var tick: Dictionary = t.get("tick", {}) if t.get("tick", {}) is Dictionary else {}
			var kind: String = str(t.get("kind", ""))
			var color: Color = UI.C_GOLD if kind in ["destiny_divine", "destiny_dream_seal", "destiny_review", "destiny_rite", "destiny_annotation", "destiny_dream_send"] else (UI.C_GREEN if kind == "ai_quarter_minutes" else UI.C_TEXT)
			var left: String = "%d年%d月%d日" % [int(tick.get("year", 0)), int(tick.get("month", 0)), int(tick.get("day", 0))]
			var right: String = "[%s · %s] %s" % [kind, str(t.get("source", "")), str(t.get("text", ""))]
			var ref: String = str(t.get("receipt_id", ""))
			if ref != "":
				right += "（%s）" % ref
			add_row(tl_body, left, right, color, 96.0)

	# 2) 预测 vs 实绩
	var reviews: Array = destiny.get("reviews", []) if destiny.get("reviews", []) is Array else []
	var rv_body: VBoxContainer = add_card(col, "占卜预测 vs 岁末实际摘要", "年末按真实规则读取 modifiers：经 W4 扩展从 cash_fee_sink_qian 守恒划转（武备/邦交/经济 → 国库，教化 → 民户）；summary 直接引用会话真实年度摘要（render），预测与实绩逐项对照。", "已结算 %d 年" % reviews.size())
	if reviews.is_empty():
		add_note(rv_body, "尚无岁末结算：占卜后跨年至 1/1 由规则结算并在此对照。", UI.C_DIM)
	else:
		for rv_v in reviews:
			if not (rv_v is Dictionary):
				continue
			var rv: Dictionary = rv_v
			var growth: Dictionary = rv.get("growth", {}) if rv.get("growth", {}) is Dictionary else {}
			add_row(rv_body, "%d 年 · 预测 +%d%%" % [int(rv.get("year", 0)), int(int(rv.get("total_bonus_bp", 0)) / 100)], "实际划转 %d 钱：国库 %+d / 民户 %+d / 征收损耗池 %+d（sink %d→%d）" % [int(growth.get("total_qian", 0)), int(growth.get("treasury_delta_qian", 0)), int(growth.get("private_delta_qian", 0)), int(growth.get("sink_delta_qian", 0)), int(growth.get("sink_before", 0)), int(growth.get("sink_after", 0))], UI.C_GOLD, 140.0)
			var parts: Array = growth.get("parts", []) if growth.get("parts", []) is Array else []
			var rules: Dictionary = destiny.get("rules", {}) if destiny.get("rules", {}) is Dictionary else {}
			var dir_labels: Dictionary = rules.get("direction_labels", {}) if rules.get("direction_labels", {}) is Dictionary else {}
			var total_qian: int = int(growth.get("total_qian", 0))
			for p_v in parts:
				if p_v is Dictionary:
					var p: Dictionary = p_v
					var dir_key: String = str(p.get("direction", ""))
					var dir_label: String = str(dir_labels.get(dir_key, dir_key))
					var recipient: String = str(p.get("recipient", "treasury"))
					var dest_label: String = "国库" if recipient == "treasury" else "民户"
					var bp: int = int(p.get("bp", 0))
					var amt_qian: int = int(p.get("amount_qian", 0))
					var share_pct: int = int(round(float(amt_qian) * 100.0 / float(total_qian))) if total_qian > 0 else 0
					var capped_txt: String = "；受损耗池上限封顶（申请 %d 钱）" % int(p.get("requested_qian", 0)) if bool(p.get("capped", false)) else ""
					add_row(rv_body, "%s（%s，+%d%%）" % [dir_label, dest_label, bp / 100], "划转 %d 钱（占净划转约 %d%%；申请 %d）→ %s%s" % [amt_qian, share_pct, int(p.get("requested_qian", 0)), dest_label, capped_txt], UI.C_DIM, 186.0)
			var actual: Dictionary = rv.get("actual", {}) if rv.get("actual", {}) is Dictionary else {}
			add_row(rv_body, "实际年度摘要", "岁末结算后财政实际读数：国库现金 %d / 民户现金 %d / 征收损耗池 %d（回执 before/after 留痕；不改 W3 年度经济摘要）" % [int(actual.get("treasury_cash_qian", 0)), int(actual.get("private_cash_qian_total", 0)), int(actual.get("cash_fee_sink_qian", 0))], UI.C_GREEN, 140.0)
			add_row(rv_body, "口径与留痕", str(growth.get("model", "")), UI.C_DIM, 140.0)
			add_row(rv_body, "回执", "%s（rule_ledger #%d）" % [str(rv.get("receipt_id", "")), int(rv.get("ledger_seq", 0))], UI.C_GREY, 140.0)

	# 3) 四祭纪要
	var rites: Array = destiny.get("rites", []) if destiny.get("rites", []) is Array else []
	var rite_body: VBoxContainer = add_card(col, "四时祭祀纪要", "司祭系统回执（seasonal_rite 确定性规则，季末 3/6/9/12 月末日）；成本 0（不扣资源），同季幂等。", "共 %d 次" % rites.size())
	if rites.is_empty():
		add_note(rite_body, "尚未到季末。", UI.C_DIM)
	else:
		for r_v in rites:
			if r_v is Dictionary:
				var r: Dictionary = r_v
				var cost_txt: String = str(r.get("cost_note", ""))
				if cost_txt.is_empty():
					cost_txt = "不扣资源（0 成本风味事件）"
				var trace_txt: String = "回执 %s（system/rule）· 天意账本 #%d" % [str(r.get("receipt_id", "")), int(r.get("ledger_seq", 0))]
				add_row(rite_body, "%d 年 %d 月 · %s（%s）" % [int(r.get("year", 0)), int(r.get("month", 0)), str(r.get("rite", "")), cost_txt], "%s —— 纪要留痕：%s" % [str(r.get("text", "")), trace_txt], UI.C_TEXT, 150.0)

	# 4) 批注账本
	var anns: Array = destiny.get("annotations", []) if destiny.get("annotations", []) is Array else []
	var ann_body: VBoxContainer = add_card(col, "天意批注账本", "批注只入账本与国君下期记忆，不改数值。", "共 %d 条" % anns.size())
	if anns.is_empty():
		add_note(ann_body, "尚无批注。", UI.C_DIM)
	else:
		for a_v in anns:
			if a_v is Dictionary:
				var a: Dictionary = a_v
				add_row(ann_body, "%d 年 %d 月 %d 日 · %s" % [int(a.get("year", 0)), int(a.get("month", 0)), int(a.get("day", 0)), str(a.get("mood_label", ""))], "%s：%s" % [str(a.get("target_label", "")), str(a.get("comment", ""))], UI.C_TEXT, 150.0)

	# 5) 国君纪要引用
	var ai: Dictionary = destiny.get("ai", {}) if destiny.get("ai", {}) is Dictionary else {}
	var minutes: Array = destiny.get("ai_minutes_refs", []) if destiny.get("ai_minutes_refs", []) is Array else []
	var ai_body: VBoxContainer = add_card(col, "国君纪要引用（S06）", "天意账本引用国君季度纪要（ai.public_minutes），进入因果时间线。", "纪要 %d 条" % minutes.size())
	if minutes.is_empty():
		add_note(ai_body, "尚无国君纪要引用。", UI.C_DIM)
	else:
		for m_v in minutes:
			if m_v is Dictionary:
				var m: Dictionary = m_v
				add_row(ai_body, "%s · %s" % [str(m.get("minutes_id", "")), str(m.get("source", ""))], "目标「%s」｜情绪「%s」｜下季「%s」｜来源：%s" % [str(m.get("goals", "")), str(m.get("mood", "")), str(m.get("next_plan", "")), "LLM 协议" if str(m.get("source", "")) == "llm" else "离线规则兜底"], UI.C_TEXT, 200.0)

	add_note(col, "占位声明：人物列传 / 议政卷宗待 W5→W6 接入（占位）；天意闭环（W7）为真实规则投影。降灾记录待 W6 接入（占位）。", UI.C_GREY)
