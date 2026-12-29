extends "res://godot/scripts/ui/pages/page_base.gd"
## S07 天意闭环页（挂在「国策与议政」council 页，真实规则投影 + 天意交互面板）。
##
## 边界：
##  - 页面只读渲染 session.read_model(["destiny","ai","clock","meta"]) 的投影；不直接改任何状态。
##  - 天意交互（占卜/托梦/封存/批注）只经 `destiny_ui_controller.gd` → N1IntentGateway(actor="ui_destiny") 提交；
##    本页不出现任何税率/政策/任免/预算编辑控件（无治理输入）。
##  - destiny 模块未接入（或会话不可用）时，退回 W2-04 占位结构（由 council_page.gd 提供占位文案）。
##  - 输入控件仅用于天意密谈文本/批注短评/天意档位与对象选择（UI 只读边界内允许的天意操作）。

const ControllerScript = preload("res://godot/scripts/ui/destiny_ui_controller.gd")
const TIER_OPTION_LABELS: Array = ["大吉（5 点，+20%）", "中吉（4 点，+15%）", "小吉（3 点，+10%）", "不吉（2 点，+5%）", "凶（1 点，+0%）"]

var _n1_session: Variant = null
var _controller = null
var _flash: String = ""
var _flash_ok: bool = true
var _tier_selectors: Dictionary = {}
var _points_label: Label = null
var _dream_input: LineEdit = null
var _comment_input: LineEdit = null
var _target_select: OptionButton = null
var _mood_select: OptionButton = null
var _target_ids: Array = []


# ── 占位文案钩子（由 council_page.gd 覆写；保持 W2-04 契约关键词） ──

func _ribbon_text() -> String:
	return "占位页 · 国策包、四时祭祀、议政纪要与天意交互待 W6/W7 接入 · 本页不展示真实国策或纪要"


func _structure_title() -> String:
	return "国策与议政占位结构"


func _structure_subtitle() -> String:
	return "国君带着百官议政、取舍、留档；天意可托梦密谈与批注，但不直接替代规则。"


func _structure_rows() -> Array:
	return [["国君年度目标", "待 W6 接入（占位）"], ["季度国策包", "待 W6 接入（占位）"], ["四时祭祀", "待 W6/W7 接入（占位）"], ["议政纪要 / 公开史册", "待 W6 接入（占位）"], ["天意占卜 / 托梦 / 批注", "待 W7 接入（占位）"], ["言行核对与后果", "待 W6 接入（占位）"]]


func _boundary_title() -> String:
	return "本页占位边界"


func _boundary_rows() -> Array:
	return [["数据来源", "占位夹具未提供国策表、纪要或对话正文"], ["展示规则", "只列占位结构；不编造国策、祭辞或议政文本"], ["禁止入口", "无国策选择、祭祀、占卜、托梦、批注或降灾按钮"], ["操作边界", "无模型调用、无论文/纪要把关入口、无状态写回"]]


# ── shell 注入（会话对象只留在页面实例内部，不经 shell_context 传递） ──

func set_n1_runtime(p_session: Variant) -> void:
	_n1_session = p_session
	_controller = null
	if _n1_session != null and typeof(_n1_session) == TYPE_OBJECT and is_instance_valid(_n1_session):
		if _n1_session.has_method("read_model"):
			_controller = ControllerScript.create(_n1_session)


func set_page_data(data: Dictionary, context: Dictionary) -> void:
	_flash = ""
	super.set_page_data(data, context)


# ── 数据入口 ──

func _destiny_bundle() -> Dictionary:
	if _n1_session == null or typeof(_n1_session) != TYPE_OBJECT or not is_instance_valid(_n1_session):
		return {}
	if not _n1_session.has_method("read_model"):
		return {}
	var rm_v: Variant = _n1_session.call("read_model", ["destiny", "ai", "clock", "meta"])
	if typeof(rm_v) != TYPE_DICTIONARY:
		return {}
	var rm: Dictionary = rm_v
	var d_v: Variant = rm.get("destiny", {})
	if typeof(d_v) != TYPE_DICTIONARY or not bool((d_v as Dictionary).get("available", false)):
		return {}
	return {"destiny": d_v, "ai": rm.get("ai", {}) if rm.get("ai", {}) is Dictionary else {}, "clock": rm.get("clock", {}) if rm.get("clock", {}) is Dictionary else {}, "meta": rm.get("meta", {}) if rm.get("meta", {}) is Dictionary else {}}


func _rebuild_page() -> void:
	var bundle: Dictionary = _destiny_bundle()
	if bundle.is_empty():
		_render_placeholder()
		return
	_render_destiny(bundle)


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
# 真实天意闭环渲染
# ────────────────────────────────────────────────────────────

func _render_destiny(bundle: Dictionary) -> void:
	var destiny: Dictionary = bundle["destiny"]
	var rules: Dictionary = destiny.get("rules", {}) if destiny.get("rules", {}) is Dictionary else {}
	var cur: Dictionary = destiny.get("current", {}) if destiny.get("current", {}) is Dictionary else {}
	var dreams: Dictionary = destiny.get("dreams", {}) if destiny.get("dreams", {}) is Dictionary else {}
	var col: VBoxContainer = _begin_scroll_page()
	add_page_header(col, "天意 · S07 天意闭环（真实规则投影 · 写入只经网关）")
	add_note(col, "天意（W7）已接入真实规则：占卜 / 托梦 / 封存 / 批注只经 Gateway（actor=ui_destiny）写入天意模块；本页无税率 / 政策 / 任免 / 预算编辑控件。", UI.C_GOLD_DIM)
	if _flash != "":
		add_note(col, _flash, UI.C_GREEN if _flash_ok else UI.C_RED)

	_render_divination_card(col, destiny, rules, cur)
	_render_dream_card(col, destiny, rules, dreams)
	_render_annotation_card(col, destiny, rules)
	_render_rites_card(col, destiny, rules)
	_render_minutes_card(col, destiny)

	add_note(col, "占位声明：国策包与议政纪要待 W6 接入（占位）；天意闭环（W7）为真实规则投影。岁末成长修正只经 W4 扩展守恒划转，不改 W3/W4 冻结公式。", UI.C_GREY)


func _dir_label(rules: Dictionary, d: String) -> String:
	var labels: Dictionary = rules.get("direction_labels", {}) if rules.get("direction_labels", {}) is Dictionary else {}
	return str(labels.get(d, d))


func _render_divination_card(col: VBoxContainer, destiny: Dictionary, rules: Dictionary, cur: Dictionary) -> void:
	var year: int = int(destiny.get("clock_year", 0))
	var status_note: String = "本年已占卜（不重复、不结转）" if bool(cur.get("divined", false)) else "本年尚未占卜"
	var body: VBoxContainer = add_card(col, "年度占卜 · %d 年" % year, "四方向各 1..5 档（凶=1 点 … 大吉=5 点），总点数 ≤15（不必用完、不结转）；加成 0/5/10/15/20%；本年一次；凶=无加持非诅咒。", status_note)
	var dirs: Array = rules.get("directions", ["military", "diplomacy", "economy", "education"]) if rules.get("directions", []) is Array else ["military", "diplomacy", "economy", "education"]
	if bool(cur.get("divined", false)):
		add_row(body, "本年占卜", "%s（已记录 · 预测 id %s）" % ["已完成", str(cur.get("forecast_id", ""))], UI.C_GREEN, 130.0)
		var tier_names: Dictionary = cur.get("tier_names", {}) if cur.get("tier_names", {}) is Dictionary else {}
		var tiers: Dictionary = cur.get("tiers", {}) if cur.get("tiers", {}) is Dictionary else {}
		var mods: Dictionary = cur.get("modifiers", {}) if cur.get("modifiers", {}) is Dictionary else {}
		for d in dirs:
			var ds: String = str(d)
			add_row(body, _dir_label(rules, ds), "%s（%d 点，加成 +%d%%）" % [str(tier_names.get(ds, "?")), int(tiers.get(ds, 0)), int(int(mods.get(ds, 0)) / 100)], UI.C_TEXT, 170.0)
		add_row(body, "点数", "%d / %d（余 %d 点不用，不结转）" % [int(cur.get("points_used", 0)), int(cur.get("points_pool", 15)), int(cur.get("points_left", 0))], UI.C_TEXT, 130.0)
		add_row(body, "加成合计", "+%d%%（岁末经规则读取 modifiers 并守恒划转，预测与实绩对照见「国史 / 秘录」）" % int(cur.get("total_bonus_percent", 0)), UI.C_GOLD, 130.0)
		add_row(body, "成长修正口径", str(rules.get("growth_model", "")), UI.C_DIM, 130.0)
		var tick: Dictionary = cur.get("tick", {}) if cur.get("tick", {}) is Dictionary else {}
		if not tick.is_empty():
			var tick_key: String = str(tick.get("key", ""))
			if tick_key.is_empty():
				tick_key = "tick:%d-%02d-%02d" % [int(tick.get("year", 0)), int(tick.get("month", 0)), int(tick.get("day", 0))]
			add_row(body, "记录时点", "%d 年 %d 月 %d 日（%s）" % [int(tick.get("year", 0)), int(tick.get("month", 0)), int(tick.get("day", 0)), tick_key], UI.C_DIM, 130.0)
		return
	# 未占卜：四方向档位选择 + 提交（只经控制器 → Gateway）
	_tier_selectors = {}
	var grid: HBoxContainer = HBoxContainer.new()
	grid.add_theme_constant_override("separation", 14)
	body.add_child(grid)
	for d2 in dirs:
		var ds2: String = str(d2)
		var cell: VBoxContainer = VBoxContainer.new()
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cell.add_theme_constant_override("separation", 4)
		grid.add_child(cell)
		cell.add_child(UI.label(_dir_label(rules, ds2), UI.FONT_SUB, UI.C_DIM))
		var ob: OptionButton = OptionButton.new()
		ob.name = "TierSelect_" + ds2
		ob.add_theme_font_size_override("font_size", UI.FONT_SUB)
		for i in range(TIER_OPTION_LABELS.size()):
			var tier_value: int = 5 - i
			ob.add_item("%s" % str(TIER_OPTION_LABELS[i]), tier_value)
		ob.select(TIER_OPTION_LABELS.size() - 1)
		ob.item_selected.connect(func(_idx): _update_points_label())
		cell.add_child(ob)
		_tier_selectors[ds2] = ob
	_points_label = UI.label("已分配点数：4 / 15（可不必用完；超过 15 点将被规则拒绝）", UI.FONT_SUB, UI.C_WARN)
	_points_label.name = "PointsLabel"
	body.add_child(_points_label)
	var act_row: HBoxContainer = HBoxContainer.new()
	act_row.add_theme_constant_override("separation", 12)
	body.add_child(act_row)
	var btn: Button = Button.new()
	btn.name = "BtnDivine"
	btn.text = "占卜（本年度一次）"
	btn.add_theme_font_size_override("font_size", UI.FONT_SUB)
	btn.pressed.connect(_on_divine_pressed)
	act_row.add_child(btn)
	act_row.add_child(UI.label("占卜只写天意模块（不改钱粮）；岁末（跨年 1/1）由规则经 W4 扩展守恒划转。", UI.FONT_SMALL, UI.C_DIM))


func _update_points_label() -> void:
	if _points_label == null or not is_instance_valid(_points_label):
		return
	var total: int = 0
	for d in _tier_selectors.keys():
		var ob: OptionButton = _tier_selectors[d] as OptionButton
		if ob != null:
			total += int(ob.get_selected_id())
	_points_label.text = "已分配点数：%d / 15（可不必用完；超过 15 点将被规则拒绝）" % total
	_points_label.add_theme_color_override("font_color", UI.C_WARN if total > 15 else UI.C_TEXT)


func _on_divine_pressed() -> void:
	if _controller == null:
		_flash = "天意控制器未就绪"
		_flash_ok = false
		_rebuild_page()
		return
	var bundle: Dictionary = _destiny_bundle()
	if bundle.is_empty():
		return
	var year: int = int((bundle["destiny"] as Dictionary).get("clock_year", 0))
	var tiers: Dictionary = {}
	for d in ["military", "diplomacy", "economy", "education"]:
		var ob: OptionButton = _tier_selectors.get(d, null) as OptionButton
		tiers[d] = int(ob.get_selected_id()) if ob != null else 1
	var receipt: Dictionary = _controller.call("divine", year, int(tiers["military"]), int(tiers["diplomacy"]), int(tiers["economy"]), int(tiers["education"]))
	_flash = "[%s] %s" % [str(receipt.get("code", "")), str(receipt.get("message", ""))]
	_flash_ok = str(receipt.get("status", "")) == "effective"
	_rebuild_page()


func _render_dream_card(col: VBoxContainer, destiny: Dictionary, rules: Dictionary, dreams: Dictionary) -> void:
	var turn_count: int = int(dreams.get("turn_count", 0))
	var sealed: Dictionary = dreams.get("sealed", {}) if dreams.get("sealed", {}) is Dictionary else {}
	var mode_text: String = "LLM 协议（未接时规则占位）" if str(dreams.get("reply_mode", "rule_fallback")) == "llm" else "规则占位（未注入 LLM 协议，确定性）"
	var body: VBoxContainer = add_card(col, "托梦密谈 · 国君开场 → 天意发一段 → 国君回一句",
		"可反复发问直到封存；国君回应经规则状态机。托梦只是密谈消息，不改钱粮、不当命令执行；国君回应方式：%s。" % mode_text,
		"回合 %d · LLM 调用 %d · 规则兜底 %d" % [turn_count, int(dreams.get("llm_calls", 0)), int(dreams.get("fallback_replies", 0))])
	var turns: Array = dreams.get("turns", []) if dreams.get("turns", []) is Array else []
	if turns.is_empty():
		add_note(body, "尚无密谈：发出第一段天意密谈时，规则会自动先加国君开场一句、再记天意发言、再由国君回应一句。", UI.C_DIM)
	else:
		var start_i: int = maxi(0, turns.size() - 6)
		for i in range(start_i, turns.size()):
			if not (turns[i] is Dictionary):
				continue
			var t: Dictionary = turns[i]
			var sp: String = str(t.get("speaker", ""))
			var color: Color = UI.C_GOLD if sp == "destiny" else (UI.C_DIM if sp == "king" else UI.C_TEXT)
			if sp == "king":
				color = UI.C_TEXT
			add_row(body, "%s · %s" % [str(t.get("speaker_label", sp)), str(t.get("source_label", ""))], str(t.get("text", "")), color, 210.0)
	if not sealed.is_empty():
		add_row(body, "已封存末句", "「%s」（%d 年封存 · 只动心不增数，带入国君下期事实简报）" % [str(sealed.get("text", "")), int(sealed.get("year", 0))], UI.C_GOLD, 210.0)
	else:
		add_row(body, "封存状态", "尚未封存（可封存的只有当前最后一条天意密谈）", UI.C_DIM, 210.0)
	var input_row: HBoxContainer = HBoxContainer.new()
	input_row.add_theme_constant_override("separation", 10)
	body.add_child(input_row)
	_dream_input = LineEdit.new()
	_dream_input.name = "DreamInput"
	_dream_input.placeholder_text = "天意对国君说一段（≤200 字，只记密谈不改数值）"
	_dream_input.max_length = 300
	_dream_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_dream_input.add_theme_font_size_override("font_size", UI.FONT_SUB)
	_dream_input.text_submitted.connect(func(_t): _on_dream_send_pressed())
	input_row.add_child(_dream_input)
	var send_btn: Button = Button.new()
	send_btn.name = "BtnDreamSend"
	send_btn.text = "发出托梦"
	send_btn.add_theme_font_size_override("font_size", UI.FONT_SUB)
	send_btn.pressed.connect(_on_dream_send_pressed)
	input_row.add_child(send_btn)
	var seal_row: HBoxContainer = HBoxContainer.new()
	seal_row.add_theme_constant_override("separation", 10)
	body.add_child(seal_row)
	var seal_btn: Button = Button.new()
	seal_btn.name = "BtnDreamSeal"
	seal_btn.text = "封存末句"
	seal_btn.add_theme_font_size_override("font_size", UI.FONT_SUB)
	seal_btn.disabled = not bool(dreams.get("can_seal", false))
	seal_btn.pressed.connect(_on_dream_seal_pressed)
	seal_row.add_child(seal_btn)
	seal_row.add_child(UI.label("封存的是最后一条天意密谈（文本必须与之一致）；封存后带入国君下期事实简报，只动心不增数。", UI.FONT_SMALL, UI.C_DIM))


func _last_destiny_text() -> String:
	var bundle: Dictionary = _destiny_bundle()
	if bundle.is_empty():
		return ""
	var dreams: Dictionary = (bundle["destiny"] as Dictionary).get("dreams", {}) if (bundle["destiny"] as Dictionary).get("dreams", {}) is Dictionary else {}
	return str(dreams.get("last_destiny_text", ""))


func _on_dream_send_pressed() -> void:
	if _controller == null or _dream_input == null or not is_instance_valid(_dream_input):
		return
	var text: String = _dream_input.text.strip_edges()
	var receipt: Dictionary = _controller.call("dream_send", text)
	_flash = "[%s] %s" % [str(receipt.get("code", "")), str(receipt.get("message", ""))]
	_flash_ok = str(receipt.get("status", "")) == "effective"
	_rebuild_page()


func _on_dream_seal_pressed() -> void:
	if _controller == null:
		return
	var bundle: Dictionary = _destiny_bundle()
	if bundle.is_empty():
		return
	var year: int = int((bundle["destiny"] as Dictionary).get("clock_year", 0))
	var last_text: String = _last_destiny_text()
	var receipt: Dictionary = _controller.call("dream_seal", year, last_text)
	_flash = "[%s] %s" % [str(receipt.get("code", "")), str(receipt.get("message", ""))]
	_flash_ok = str(receipt.get("status", "")) == "effective"
	_rebuild_page()


func _render_annotation_card(col: VBoxContainer, destiny: Dictionary, rules: Dictionary) -> void:
	var targets: Array = destiny.get("annotation_targets", []) if destiny.get("annotation_targets", []) is Array else []
	var anns: Array = destiny.get("annotations", []) if destiny.get("annotations", []) is Array else []
	var body: VBoxContainer = add_card(col, "天意批注 · 记入账本并进入国君下期记忆", "批注对象必须真实存在（季度纪要 / 回执 / 占卜预测）；mood：-1 不悦、0 平、+1 嘉许；短评 ≤140 字。批注不改数值。", "已记 %d 条" % int(destiny.get("annotation_count", 0)))
	if targets.is_empty():
		add_note(body, "暂无可批注对象：需要先有国君纪要、回执或占卜记录。", UI.C_DIM)
	else:
		var form: HBoxContainer = HBoxContainer.new()
		form.add_theme_constant_override("separation", 10)
		body.add_child(form)
		_target_select = OptionButton.new()
		_target_select.name = "AnnotTargetSelect"
		_target_select.add_theme_font_size_override("font_size", UI.FONT_SMALL)
		_target_select.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_target_ids = []
		for t in targets:
			if not (t is Dictionary):
				continue
			var td: Dictionary = t
			_target_ids.append({"kind": str(td.get("kind", "")), "id": str(td.get("id", ""))})
			_target_select.add_item("%s · %s" % [str(td.get("kind", "")), str(td.get("id", ""))], _target_ids.size() - 1)
		form.add_child(_target_select)
		_mood_select = OptionButton.new()
		_mood_select.name = "AnnotMoodSelect"
		_mood_select.add_theme_font_size_override("font_size", UI.FONT_SMALL)
		_mood_select.add_item("嘉许（+1）", 1)
		_mood_select.add_item("平（0）", 0)
		_mood_select.add_item("不悦（-1）", -1)
		_mood_select.select(0)
		form.add_child(_mood_select)
		_comment_input = LineEdit.new()
		_comment_input.name = "AnnotCommentInput"
		_comment_input.placeholder_text = "批注短评（≤140 字）"
		_comment_input.max_length = 140
		_comment_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_comment_input.add_theme_font_size_override("font_size", UI.FONT_SMALL)
		_comment_input.text_submitted.connect(func(_t): _on_annotation_pressed())
		form.add_child(_comment_input)
		var abtn: Button = Button.new()
		abtn.name = "BtnAnnotation"
		abtn.text = "记入批注"
		abtn.add_theme_font_size_override("font_size", UI.FONT_SMALL)
		abtn.pressed.connect(_on_annotation_pressed)
		form.add_child(abtn)
		var hint: String = "可批注对象：%d 个（示例：%s）" % [targets.size(), str((targets[0] as Dictionary).get("label", ""))] if targets[0] is Dictionary else "可批注对象：%d 个" % targets.size()
		add_note(body, hint, UI.C_GREY)
	if anns.is_empty():
		add_note(body, "尚无批注。", UI.C_DIM)
	else:
		var astart: int = maxi(0, anns.size() - 5)
		for i in range(astart, anns.size()):
			if anns[i] is Dictionary:
				var a: Dictionary = anns[i]
				add_row(body, "批注 #%d · %s" % [int(a.get("seq", 0)), str(a.get("mood_label", ""))], "%s：%s（%d 年 %d 月 %d 日）" % [str(a.get("target_label", "")), str(a.get("comment", "")), int(a.get("year", 0)), int(a.get("month", 0)), int(a.get("day", 0))], UI.C_TEXT, 250.0)


func _on_annotation_pressed() -> void:
	if _controller == null or _target_select == null or not is_instance_valid(_target_select) or _mood_select == null or not is_instance_valid(_mood_select) or _comment_input == null or not is_instance_valid(_comment_input):
		return
	var idx: int = int(_target_select.get_selected_id())
	if idx < 0 or idx >= _target_ids.size():
		_flash = "未选择批注对象"
		_flash_ok = false
		_rebuild_page()
		return
	var tgt: Dictionary = _target_ids[idx]
	var receipt: Dictionary = _controller.call("annotation_set", str(tgt.get("kind", "")), str(tgt.get("id", "")), int(_mood_select.get_selected_id()), _comment_input.text.strip_edges())
	_flash = "[%s] %s" % [str(receipt.get("code", "")), str(receipt.get("message", ""))]
	_flash_ok = str(receipt.get("status", "")) == "effective"
	_rebuild_page()


func _render_rites_card(col: VBoxContainer, destiny: Dictionary, rules: Dictionary) -> void:
	var rites: Array = destiny.get("rites", []) if destiny.get("rites", []) is Array else []
	var reviews: Array = destiny.get("reviews", []) if destiny.get("reviews", []) is Array else []
	var body: VBoxContainer = add_card(col, "四时祭祀 · 司祭系统回执（季末 3/6/9/12 月末日）", "确定性规则 on_day 生成祭辞/纪要；同季幂等、快照往返不重复；成本 0（不扣资源，0 成本风味事件，不动 W4/W3 数值）。", "已记 %d 次" % int(destiny.get("rite_count", 0)))
	if rites.is_empty():
		add_note(body, "尚未到季末：每季末（3/6/9/12 月 30 日）由规则自动生成祭辞与纪要（不扣资源）。", UI.C_DIM)
	else:
		var rstart: int = maxi(0, rites.size() - 3)
		for i in range(rstart, rites.size()):
			if rites[i] is Dictionary:
				var r: Dictionary = rites[i]
				add_row(body, "%d 年 %d 月 · %s" % [int(r.get("year", 0)), int(r.get("month", 0)), str(r.get("rite", ""))], str(r.get("text", "")), UI.C_TEXT, 150.0)
	if not reviews.is_empty():
		add_divider(body)
		var rv: Dictionary = reviews[reviews.size() - 1]
		var growth: Dictionary = rv.get("growth", {}) if rv.get("growth", {}) is Dictionary else {}
		add_row(body, "岁末结算 %d 年" % int(rv.get("year", 0)), "预测加成 +%d%% → 实际守恒划转 %d 钱：国库 %+d / 民户 %+d / 征收损耗池 %+d（sink %d→%d，%s）" % [
			int(int(rv.get("total_bonus_bp", 0)) / 100), int(growth.get("total_qian", 0)), int(growth.get("treasury_delta_qian", 0)), int(growth.get("private_delta_qian", 0)), int(growth.get("sink_delta_qian", 0)),
			int(growth.get("sink_before", 0)), int(growth.get("sink_after", 0)), str(growth.get("model", "")).left(29),
		], UI.C_GOLD, 150.0)
	else:
		add_note(body, "岁末结算：跨年至 1/1 时规则读取本年占卜 modifiers，经 W4 扩展从 cash_fee_sink_qian 守恒划转（武备/邦交/经济→国库，教化→民户）；未占卜则无划转。", UI.C_DIM)


func _render_minutes_card(col: VBoxContainer, destiny: Dictionary) -> void:
	var ai: Dictionary = destiny.get("ai", {}) if destiny.get("ai", {}) is Dictionary else {}
	var minutes: Array = destiny.get("ai_minutes_refs", []) if destiny.get("ai_minutes_refs", []) is Array else []
	var body: VBoxContainer = add_card(col, "国君纪要引用（S06 ai.public_minutes）", "天意账本按 AI 纪要引用回执建立因果链：占卜 → 托梦/封存 → 批注 → 国君纪要引用 → 四祭 → 岁末实际摘要。", "纪要 %d 条" % minutes.size())
	if not bool(ai.get("available", false)):
		add_note(body, "国君纪要（S06 ai 模块）尚未接入本会话：挂载 N1AISession 并跑过季度决策后，这里会引用纪要并出现在国史时间线。", UI.C_DIM)
	elif minutes.is_empty():
		add_note(body, "国君纪要模块已接入，但尚无季度纪要（S06 在每季首日跑一次决策并生成纪要）。", UI.C_DIM)
	else:
		var mstart: int = maxi(0, minutes.size() - 3)
		for i in range(mstart, minutes.size()):
			if minutes[i] is Dictionary:
				var m: Dictionary = minutes[i]
				add_row(body, "%s · %s" % [str(m.get("minutes_id", "")), str(m.get("source", ""))], "目标「%s」｜情绪「%s」｜下季「%s」｜引用回执 %d 条" % [str(m.get("goals", "")), str(m.get("mood", "")), str(m.get("next_plan", "")), (m.get("receipt_refs", []) as Array).size() if m.get("receipt_refs", []) is Array else 0], UI.C_TEXT, 190.0)
