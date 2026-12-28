extends "res://godot/scripts/ui/pages/page_base.gd"
## W2-04 设置只读占位页：只展示模型占位状态与启动诊断；没有输入框、开关、保存/连接按钮或网络调用。



func _rebuild_page() -> void:
	var col: VBoxContainer = _begin_scroll_page()
	add_page_header(col, "只读设置 · W2-04 骨架")
	add_placeholder_ribbon(col, "设置只读占位 · 不连接模型/网络、不读取/保存/显示 API Key、无输入框或可写配置")

	var columns: HBoxContainer = HBoxContainer.new()
	columns.name = "SettingsColumns"
	columns.add_theme_constant_override("separation", 14)
	col.add_child(columns)

	var left: VBoxContainer = VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 0.78
	columns.add_child(left)
	var model: VBoxContainer = add_card(left, "模型设置（只读占位）", "", "禁止编辑")
	model.name = "SettingsModelCard"
	add_row(model, "模型端点", "（占位）未接入", UI.C_DIM, 104.0)
	add_row(model, "模型名", "（占位）未选择模型", UI.C_DIM, 104.0)
	add_row(model, "在线议政", "关闭（占位）", UI.C_DIM, 104.0)
	add_row(model, "API Key", "不读取 · 不保存 · 不显示", UI.C_GOLD, 104.0)
	add_note(model, "本页没有输入框、开关、连接、保存或测试网络按钮。", UI.C_GREY)

	var right: VBoxContainer = VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.size_flags_stretch_ratio = 1.22
	columns.add_child(right)
	var diag: Dictionary = shell_context.get("diagnostics", {}) as Dictionary
	var diag_body: VBoxContainer = add_card(right, "关于 / 启动诊断", "W1 工程底座真实只读自检；只展示诊断数据，不持有规则对象。", "只读")
	diag_body.name = "SettingsDiagnostics"
	if bool(diag.get("ok", false)):
		var rows: Array = diag.get("rows", []) as Array
		for item in rows:
			if item is Dictionary:
				var rd: Dictionary = item as Dictionary
				add_row(diag_body, str(rd.get("label", "诊断")), str(rd.get("value", "—")), UI.C_DIM, 104.0)
	else:
		add_row(diag_body, "自检失败", _safe_text(diag.get("error", "启动诊断不可用")), UI.C_RED, 104.0)

	var counts: Dictionary = shell_context.get("counts", {}) as Dictionary
	var source_path: String = _safe_text(shell_context.get("source_path", ""), "（注入夹具）")
	add_note(col, "当前夹具：%s · %d 实体 · 范围：W2 只读壳；未接入规则/模型/存档。" % [source_path, int(counts.get("entities", 0))])
