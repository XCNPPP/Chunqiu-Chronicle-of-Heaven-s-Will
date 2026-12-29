extends SceneTree
## W2-05 自动测试：只读守卫、词表/注释边界、5 类只读控件、负向树、哈希/快照与真实壳交互不变量。
## 只读夹具；不写存档、不发网络、不推进规则。无头运行：
##   Godot…console.exe --headless --path N1_灰盒 --script res://tests/run_w2_05_tests.gd

const Guard = preload("res://tests/helpers/readonly_guard.gd")
const W2ViewProvider = preload("res://godot/scripts/readmodel/w2_view_provider.gd")
const FIXTURE_HASHES := {
	# 以仓库 .gitattributes(*.json eol=lf) 的 LF 提交字节为准；旧值误用 CRLF 字节哈希。
	"w2_demo_view.json": "c1c9b8f2b38911c9d6216c0490925dac9db35e7a01b6ca2fb614f60b28b2d0f7",
	"w2_stress_view.json": "21243596cf4d24a01ca626c4a14bd4d936b57d46647b8e8b0d33a81322ded4f7",
}
const EXPECTED_ACTIONS: Array[String] = [
	"nav_page", "layer_toggle", "scroll_view", "clear_selection", "retry_fixture_load",
]
const FORBIDDEN_TERMS: Array[String] = [
	"建造", "拆除", "升级", "征兵", "训练", "出征", "出兵", "调税", "加派", "定价",
	"采购", "调拨", "任免", "举荐", "赏赐", "惩处", "迁都", "立君", "推进时间", "存档",
	"读档", "保存", "读取存档", "联网", "发送对话", "祭祀", "占卜", "托梦",
]

var _passed: int = 0
var _failed: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _frames(count: int = 2) -> void:
	for i in range(count):
		await process_frame


func _check(name: String, ok: bool, detail: String = "") -> void:
	if ok:
		_passed += 1
		print("  PASS  %s" % name)
	else:
		_failed += 1
		print("  FAIL  %s%s" % [name, (" — " + detail) if detail != "" else ""])


func _descendants(node: Node, include_internal: bool = true) -> Array:
	var out: Array = []
	_collect_descendants(node, out, include_internal)
	return out


func _collect_descendants(node: Node, out: Array, include_internal: bool) -> void:
	out.append(node)
	for child in node.get_children(include_internal):
		_collect_descendants(child, out, include_internal)


func _new_shell(loader: Callable = Callable()) -> Control:
	var shell: Control = (load("res://godot/main.tscn") as PackedScene).instantiate() as Control
	if loader.is_valid():
		shell.call("set_fixture_loader", loader)
	root.add_child(shell)
	await _frames(4)
	return shell


func _free_shell(shell: Control) -> void:
	if shell != null and is_instance_valid(shell):
		shell.queue_free()
	await _frames(3)


func _all_group_tokens() -> Array:
	var out: Array = []
	for group_def in Guard.STATIC_TOKEN_GROUPS:
		for token in group_def["tokens"]:
			if not out.has(str(token)):
				out.append(str(token))
	return out


func _tokens_of(hits: Array) -> Array:
	var out: Array = []
	for hit in hits:
		out.append(str((hit as Dictionary).get("token", "")))
	return out


func _has_violation(violations: Array, key: String, value: String) -> bool:
	for item in violations:
		if str((item as Dictionary).get(key, "")) == value:
			return true
	return false


func _has_term(violations: Array, term: String) -> bool:
	for item in violations:
		if str((item as Dictionary).get("term", "")) == term:
			return true
	return false


func _find_button_by_text(node: Node, text: String) -> BaseButton:
	if node is BaseButton and (node as BaseButton).text == text:
		return node as BaseButton
	for child in node.get_children():
		var found: BaseButton = _find_button_by_text(child, text)
		if found != null:
			return found
	return null


func _canonical(value: Variant) -> String:
	return JSON.stringify(value, "", true)


func _strip_visible_layers(view_data: Dictionary) -> String:
	var copy: Dictionary = view_data.duplicate(true)
	copy.erase("visible_layers")
	return _canonical(copy)


func _meta_buttons(node: Node, action: String) -> Array:
	var out: Array = []
	for n in _descendants(node):
		if n is BaseButton and str(n.get_meta(Guard.ACTION_META_KEY, "")) == action:
			out.append(n)
	return out


func _false_count(layer_state: Dictionary) -> int:
	var count: int = 0
	for value in layer_state.values():
		if not bool(value):
			count += 1
	return count


func _mouse_button(pos: Vector2, button: int, pressed: bool) -> InputEventMouseButton:
	var ev: InputEventMouseButton = InputEventMouseButton.new()
	ev.position = pos
	ev.global_position = pos
	ev.button_index = button
	ev.pressed = pressed
	if button == MOUSE_BUTTON_LEFT:
		ev.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	return ev


func _mouse_motion(pos: Vector2, left_held: bool) -> InputEventMouseMotion:
	var ev: InputEventMouseMotion = InputEventMouseMotion.new()
	ev.position = pos
	ev.global_position = pos
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT if left_held else 0
	return ev


func _wheel(pos: Vector2, up: bool) -> InputEventMouseButton:
	var ev: InputEventMouseButton = _mouse_button(pos, MOUSE_BUTTON_WHEEL_UP if up else MOUSE_BUTTON_WHEEL_DOWN, true)
	ev.factor = 1.0
	return ev


# ------------------------------------------------------------------ 1. 契约常量与分组

func _test_contract_contract() -> void:
	print("\n[1] 契约常量：5 类白名单 / 28 个禁止词 / 静态词表分组覆盖")
	_check("ALLOWED_ACTIONS 与文档 5 类一致", Guard.ALLOWED_ACTIONS == EXPECTED_ACTIONS, str(Guard.ALLOWED_ACTIONS))
	_check("ACTION_META_KEY/META_KEY 均为 n1_readonly_action", Guard.ACTION_META_KEY == "n1_readonly_action" and Guard.META_KEY == Guard.ACTION_META_KEY, str(Guard.ACTION_META_KEY))
	var terms_ok: bool = Guard.FORBIDDEN_TEXT_TERMS.size() == FORBIDDEN_TERMS.size()
	for term in FORBIDDEN_TERMS:
		if not Guard.FORBIDDEN_TEXT_TERMS.has(term):
			terms_ok = false
	_check("禁止词 28 项齐全且无多余（与 02 红线逐项一致）", terms_ok and Guard.FORBIDDEN_TEXT_TERMS.size() == 28, "count=%d" % Guard.FORBIDDEN_TEXT_TERMS.size())
	_check("BANNED_WORDS 与 FORBIDDEN_TEXT_TERMS 为同一份 28 词表", Guard.BANNED_WORDS == Guard.FORBIDDEN_TEXT_TERMS and Guard.BANNED_WORDS.size() == 28, "banned=%d" % Guard.BANNED_WORDS.size())
	var all_tokens: Array = _all_group_tokens()
	var required_tokens: Array[String] = [
		"apply_effect", "upsert_annotation", "ensure_year", "record_decision", "transition_to_next_year", "next_year", "consume_once",
		"add_resource", "set_resource", "modify_resource", "write_text", "save_snapshot", "load_snapshot",
		"advance_clock_day", "restore_checkpoint", "from_snapshot", "advance_one_day",
		"save_game", "load_game", "save_state", "load_state", "SAVE_PATH", "FileAccess.WRITE", "FileAccess.READ_WRITE", "FileAccess.WRITE_READ",
		"FileAccess.open", "DirAccess.open", "DirAccess.make_dir_recursive", "DirAccess.remove",
		"remove_absolute", "make_dir_recursive_absolute", "copy_absolute", "rename_absolute",
		"store_string", "store_line", "store_var", "store_buffer",
		"OS.execute", "OS.create_process", "OS.shell_open", "OS.kill", "ResourceSaver.save", "ConfigFile",
		"HTTPRequest", "HTTPClient", "WebSocketPeer", "WebSocketClient", "StreamPeerTCP", "StreamPeerTLS",
		"OnlineBrain", "LlmProtocol", "DreamChat", "API_KEY", "RulesCore", "SaveStore", "StateStore",
		"GameClock", "RngStreams", "TickEngine", "DataCatalog", "BootDiagnostics",
	]
	var missing: Array = []
	for token in required_tokens:
		if not all_tokens.has(token):
			missing.append(token)
	_check("文档列出的静态禁止 token 全在分组中", missing.is_empty(), str(missing))
	var dupes_ok: bool = true
	for group_def in Guard.STATIC_TOKEN_GROUPS:
		var seen: Array = []
		for token in group_def["tokens"]:
			if seen.has(str(token)):
				dupes_ok = false
			seen.append(str(token))
	_check("分组内无重复 token", dupes_ok)
	_check("四个分组都存在", Guard.STATIC_TOKEN_GROUPS.size() == 4, str(Guard.STATIC_TOKEN_GROUPS.size()))
	var node_btn: Button = Button.new()
	var set_ok: bool = Guard.set_action(node_btn, "nav_page")
	_check("set_action 只接受白名单动作", str(node_btn.get_meta(Guard.META_KEY, "")) == "nav_page")
	var set_bad: bool = Guard.set_action(node_btn, "not_allowed")
	_check("set_action 拒绝非白名单且不改写旧值，返回 bool", set_ok and not set_bad and str(node_btn.get_meta(Guard.META_KEY, "")) == "nav_page")
	_check("authorize_node 是 set_action 的布尔别名", Guard.authorize_node(node_btn, "layer_toggle") and str(node_btn.get_meta(Guard.ACTION_META_KEY, "")) == "layer_toggle")
	node_btn.free()


# ------------------------------------------------------------------ 2. 注释、字符串、词边界与 readmodel 豁免

func _test_static_source_scan() -> void:
	print("\n[2] 源码扫描：注释不误报、字符串保留、整词边界、readmodel 豁免")
	var src: String = "# 注释 RulesCore\nvar a := \"# 字符串里的 keep_me\" # 尾注释 HTTPRequest\nvar b := 'it\\'s # keep_too'\nvar c := \"\"\"\n多行 keep_multi # 不是注释\n\"\"\"\nvar d := 1 # 行尾 RulesCore\n"
	var stripped: String = Guard.strip_gd_comments(src)
	_check("strip：注释里的 RulesCore/HTTPRequest 被去掉", not stripped.contains("RulesCore") and not stripped.contains("HTTPRequest"))
	_check("strip：单行双引号里的 # 与多行字符串保留", stripped.contains("# 字符串里的 keep_me") and stripped.contains("keep_multi # 不是注释"))
	_check("strip：单引号字符串里的转义引号/# 保留", stripped.contains("keep_too"))
	_check("strip：保留换行数供行号定位", stripped.count("\n") == src.count("\n"), "%d vs %d" % [stripped.count("\n"), src.count("\n")])

	var sample: String = "\"\"\"docstring: apply_effect 与 RulesCore 只在字符串\"\"\"\n# 注释 ensure_year HTTPRequest BootDiagnostics\nfunc _demo():\n\tvar s := \"调用 apply_effect 与 HTTPRequest、SaveStore.save_snapshot\"\n\tvar t := 'save_snapshot 与 record_decision'\n\tRulesCore.apply_effect({})\n\trules.upsert_annotation({})\n\tvar u = rules.next_year\n\tvar p := SAVE_PATH\n\tvar w = WebSocketClient.new()\n\tvar f = FileAccess.open(\"user://x\", FileAccess.WRITE)\n\tvar r := HTTPRequest.new()\n\tvar k := API_KEY\n"
	var hits: Array = Guard.scan_source_text("godot/scripts/ui/__samples__/bad.gd", sample)
	var tokens: Array = _tokens_of(hits)
	for want in ["apply_effect", "upsert_annotation", "next_year", "SAVE_PATH", "WebSocketClient", "RulesCore", "HTTPRequest", "SaveStore", "save_snapshot", "record_decision", "FileAccess.WRITE", "API_KEY"]:
		_check("UI 负样命中 %s" % want, tokens.has(want), str(tokens))
	_check("只出现在注释的 ensure_year / BootDiagnostics 不报", not tokens.has("ensure_year") and not tokens.has("BootDiagnostics"), str(tokens))
	var apply_lines: Array = []
	for hit in hits:
		if str(hit["token"]) == "apply_effect":
			apply_lines.append(int(hit["line"]))
	_check("多行字符串内命中行号正确", apply_lines.has(1) and apply_lines.has(4), str(apply_lines))

	var boundary_src: String = "var my_apply_effect_x = 1\nvar apply_effect = 2\nvar httprequest = 3\n"
	var boundary_hits: Array = Guard.scan_source_text("godot/scripts/ui/__samples__/boundary.gd", boundary_src)
	var apply_hits: Array = []
	for hit in boundary_hits:
		if str(hit["token"]) == "apply_effect":
			apply_hits.append(hit)
	_check("整词边界：my_apply_effect_x 不误报，apply_effect 命中 1 次", apply_hits.size() == 1 and int(apply_hits[0]["line"]) == 2, str(boundary_hits))
	_check("大小写敏感：httprequest 不当作 HTTPRequest", not _tokens_of(boundary_hits).has("HTTPRequest"))

	var scene_hits: Array = Guard.scan_source_text("godot/scenes/__samples__/bad.tscn", "[node name=\"HTTPRequest\" type=\"Node\"]\n")
	_check("场景文件命中 HTTPRequest", _tokens_of(scene_hits).has("HTTPRequest"), str(scene_hits))
	var unknown_hits: Array = Guard.scan_source_text("docs/not_code.md", "RulesCore apply_effect")
	_check("非 UI/场景/readmodel 路径不归本守卫扫描", unknown_hits.is_empty())

	var boot_ok_src: String = "const DataCatalog = preload(\"res://godot/scripts/core/data_catalog.gd\")\nconst RulesCore = preload(\"res://godot/scripts/core/rules_core.gd\")\nconst GameClock = preload(\"res://godot/scripts/core/game_clock.gd\")\nconst RngStreams = preload(\"res://godot/scripts/core/rng_streams.gd\")\nconst SaveStore = preload(\"res://godot/scripts/core/save_store.gd\")\nvar x = RulesCore.create()\nvar d = SaveStore.DEFAULT_DIR\n"
	var boot_ok_hits: Array = Guard.scan_source_text("godot/scripts/readmodel/boot_diagnostics.gd", boot_ok_src)
	_check("boot_diagnostics 只读豁免与 DEFAULT_DIR 常量不报", boot_ok_hits.is_empty(), str(boot_ok_hits))
	var boot_bad_src: String = "const SaveStore = preload(\"res://godot/scripts/core/save_store.gd\")\nvar d = SaveStore.DEFAULT_DIR\nSaveStore.save_snapshot({})\nvar f = FileAccess.open(\"user://x\", FileAccess.WRITE)\n"
	var boot_bad_hits: Array = Guard.scan_source_text("godot/scripts/readmodel/boot_diagnostics.gd", boot_bad_src)
	var boot_bad_tokens: Array = _tokens_of(boot_bad_hits)
	_check("boot_diagnostics 写入 SaveStore 仍报 SaveStore + save_snapshot", boot_bad_tokens.has("SaveStore") and boot_bad_tokens.has("save_snapshot"), str(boot_bad_hits))
	_check("boot_diagnostics 任何 FileAccess 写模式仍报", boot_bad_tokens.has("FileAccess.WRITE"), str(boot_bad_hits))
	_check("boot_diagnostics 的 SaveStore.DEFAULT_DIR 不误报", boot_bad_tokens.count("SaveStore") == 1, str(boot_bad_hits))
	var other_read_src: String = "const DataCatalog = preload(\"a\")\nconst SchemaValidator = preload(\"b\")\nconst W2ViewProvider = preload(\"c\")\nvar v = DataCatalog.read_json(\"x\")\nvar r = RulesCore.create()\n"
	var other_hits: Array = Guard.scan_source_text("godot/scripts/readmodel/other_readmodel.gd", other_read_src)
	_check("其它 readmodel 允许 DataCatalog/SchemaValidator/W2ViewProvider，但 RulesCore 违规", _tokens_of(other_hits).has("RulesCore") and not _tokens_of(other_hits).has("DataCatalog"), str(other_hits))

	# QA 复核补强：即使完全不用类名 token，load(".../core/xxx.gd") 路径字面量也必须被拦下。
	var load_samples: Array = [
		{"name": "rules_core.gd + advance_clock_day", "src": "var m = load(\"res://godot/scripts/core/rules_core.gd\").new()\nm.advance_clock_day()\n"},
		{"name": "rules_core.gd + restore_checkpoint", "src": "var m = preload(\"res://godot/scripts/core/rules_core.gd\").new()\nm.restore_checkpoint({})\n"},
		{"name": "game_clock.gd + reset", "src": "var c = load(\"res://godot/scripts/core/game_clock.gd\").new()\nc.reset()\n"},
		{"name": "state_store.gd + restore_state", "src": "var s = load(\"res://godot/scripts/core/state_store.gd\").new()\ns.restore_state({}, [])\n"},
	]
	for load_sample in load_samples:
		var load_hits: Array = Guard.scan_source_text("godot/scripts/ui/__samples__/path_load.gd", str(load_sample["src"]))
		_check("路径字符串加载内核被拦截：%s" % str(load_sample["name"]), _tokens_of(load_hits).has("core_path_load"), str(load_hits))
	var comment_path_src: String = "# load(\"res://godot/scripts/core/rules_core.gd\")\nvar x = 1\n"
	var comment_path_hits: Array = Guard.scan_source_text("godot/scripts/ui/__samples__/comment_path.gd", comment_path_src)
	_check("注释中的内核路径字面量不误报", _tokens_of(comment_path_hits).is_empty(), str(comment_path_hits))
	var extra_bad_src: String = "func _f():\n\tFileAccess.open(\"user://x\", 2)\n\tOS.execute(\"cmd\", [])\n\tOS.shell_open(\"x\")\n\tDirAccess.open(\"user://\").remove_absolute(\"x\")\n\tDirAccess.open(\"user://\").make_dir_recursive_absolute(\"d\")\n\tDirAccess.open(\"user://\").copy_absolute(\"a\", \"b\")\n\tDirAccess.open(\"user://\").rename_absolute(\"a\", \"b\")\n\tResourceSaver.save(null, \"x\")\n\tConfigFile.new().save(\"x\")\n"
	var extra_bad_tokens: Array = _tokens_of(Guard.scan_source_text("godot/scripts/ui/__samples__/io_bad.gd", extra_bad_src))
	var extra_required: Array = ["FileAccess.open", "OS.execute", "OS.shell_open", "remove_absolute", "make_dir_recursive_absolute", "copy_absolute", "rename_absolute", "ResourceSaver.save", "ConfigFile"]
	var extra_missing: Array = []
	for token in extra_required:
		if not extra_bad_tokens.has(token):
			extra_missing.append(token)
	_check("数字 FileAccess 模式/外部进程/目录写/ResourceSaver/ConfigFile 均命中", extra_missing.is_empty(), "missing=%s tokens=%s" % [str(extra_missing), str(extra_bad_tokens)])
	var boot_write_src: String = "const GameClock = preload(\"res://godot/scripts/core/game_clock.gd\")\nconst RngStreams = preload(\"res://godot/scripts/core/rng_streams.gd\")\nvar c = GameClock.new().reset()\nvar r = RngStreams.new().restore({})\nvar x = 1\nx.restore_state({}, [])\n"
	var boot_write_tokens: Array = _tokens_of(Guard.scan_source_text("godot/scripts/readmodel/boot_diagnostics.gd", boot_write_src))
	_check("readmodel 白名单类上的 reset/restore/restore_state 写调用命中", boot_write_tokens.has("reset") and boot_write_tokens.has("restore") and boot_write_tokens.has("restore_state"), str(boot_write_tokens))


# ------------------------------------------------------------------ 3. 控件文字扫描边界

func _test_controls_text_scan() -> void:
	print("\n[3] 控件文字：只扫描交互控件的 text/placeholder/name/tooltip，普通 Label 不误报")
	var holder: Control = Control.new()
	holder.name = "TextScanRoot"
	var btn: Button = Button.new()
	btn.name = "BadTextButton"
	btn.text = "出兵远征"
	btn.tooltip_text = "征兵说明"
	Guard.set_action(btn, "nav_page")
	holder.add_child(btn)
	var le: LineEdit = LineEdit.new()
	le.name = "DraftField"
	le.placeholder_text = "保存草稿"
	holder.add_child(le)
	var cb: CheckBox = CheckBox.new()
	cb.name = "TaxCheck"
	cb.text = "调税"
	Guard.set_action(cb, "layer_toggle")
	holder.add_child(cb)
	# 普通 Label 与它自己的 tooltip 都不应被算作交互控件文字。
	var plain: Label = Label.new()
	plain.name = "PlainNote"
	plain.text = "这里写着存档与征税，只是说明标签"
	plain.tooltip_text = "征兵与对话"
	holder.add_child(plain)
	# 合法文本与英文普通文本不应触发。
	var good: Button = Button.new()
	good.name = "MapNav"
	good.text = "地图"
	Guard.set_action(good, "nav_page")
	holder.add_child(good)
	root.add_child(holder)
	await _frames(2)
	var res: Dictionary = Guard.scan_controls_text(holder)
	var terms: Array = []
	for item in res["violations"]:
		terms.append(str(item["term"]))
	_check("按钮 text 命中 出兵", terms.has("出兵"), str(terms))
	_check("按钮 tooltip 命中 征兵", terms.has("征兵"), str(terms))
	_check("LineEdit placeholder 命中 保存", terms.has("保存"), str(terms))
	_check("CheckBox text 命中 调税", terms.has("调税"), str(terms))
	_check("普通 Label 的 存档/征税/征兵/对话 不报", not terms.has("存档") and not terms.has("征税") and not terms.has("征兵与对话") and not terms.has("对话"), str(terms))
	_check("合法按钮与说明文本不报违规", int(res["interactive_controls"]) == 4 and int(res["texts_scanned"]) == 4, str(res))
	_check("Label 文本不在扫描结果路径中", not _has_violation(res["violations"], "path", "PlainNote"))
	holder.queue_free()
	await _frames(2)


# ------------------------------------------------------------------ 4. scan_tree 负向树

func _test_scan_tree_negative() -> void:
	print("\n[4] scan_tree 负向树：未标记/伪造动作/禁用节点/越界滚动条/按钮内停用词")
	var gadget: Control = Control.new()
	gadget.name = "GadgetRoot"
	gadget.size = Vector2(1000, 700)

	var ok_btn: Button = Button.new()
	ok_btn.name = "OkMapButton"
	ok_btn.text = "地图"
	Guard.set_action(ok_btn, "nav_page")
	gadget.add_child(ok_btn)

	var untagged: CheckBox = CheckBox.new()
	untagged.name = "UntaggedCheck"
	untagged.text = "地形"
	gadget.add_child(untagged)

	var bad_action_btn: Button = Button.new()
	bad_action_btn.name = "BadActionButton"
	bad_action_btn.text = "出征"
	bad_action_btn.set_meta(Guard.META_KEY, "conquer")
	gadget.add_child(bad_action_btn)

	var line_edit: LineEdit = LineEdit.new()
	line_edit.name = "ForgedLineEdit"
	line_edit.text = "保存"
	line_edit.set_meta(Guard.META_KEY, "nav_page")
	gadget.add_child(line_edit)

	var allowed_scroll: ScrollContainer = ScrollContainer.new()
	allowed_scroll.name = "AllowedScroll"
	allowed_scroll.size = Vector2(300, 160)
	if not Guard.ALLOWED_ACTIONS.has("scroll_view"):
		pass
	Guard.set_action(allowed_scroll, "scroll_view")
	gadget.add_child(allowed_scroll)
	var sc_child: Label = Label.new()
	sc_child.name = "ScrollChild"
	sc_child.text = "普通内容"
	allowed_scroll.add_child(sc_child)

	var untagged_scroll: ScrollContainer = ScrollContainer.new()
	untagged_scroll.name = "UntaggedScroll"
	untagged_scroll.size = Vector2(300, 160)
	gadget.add_child(untagged_scroll)
	var sc_child2: Label = Label.new()
	sc_child2.name = "ScrollChild2"
	sc_child2.text = "普通内容二"
	untagged_scroll.add_child(sc_child2)

	var standalone_bar: VScrollBar = VScrollBar.new()
	standalone_bar.name = "StandaloneBar"
	gadget.add_child(standalone_bar)

	var clickable_rtl: RichTextLabel = RichTextLabel.new()
	clickable_rtl.name = "ClickableRich"
	clickable_rtl.text = "[url=go]点我[/url]"
	clickable_rtl.bbcode_enabled = true
	clickable_rtl.meta_clicked.connect(func(_meta: Variant) -> void: pass)
	gadget.add_child(clickable_rtl)

	var plain_label: Label = Label.new()
	plain_label.name = "PlainLabelWithBannedWord"
	plain_label.text = "征兵"
	gadget.add_child(plain_label)

	root.add_child(gadget)
	await _frames(5)
	var res: Dictionary = Guard.scan_tree(gadget, root)
	var violations: Array = res["violations"]
	_check("scan_tree 的 interactive_count = 5（合法按钮1 + 未标CheckBox1 + 伪动作按钮1 + LineEdit1 + 富文本1）", int(res["interactive_count"]) == 5, str(res["interactive_count"]))
	_check("scan_tree 的 scroll_count = 2（已标 + 未标 ScrollContainer）", int(res["scroll_count"]) == 2, str(res["scroll_count"]))
	_check("scan_tree 的 scrollbar_count = 2（只计已标 ScrollContainer 内部两条）", int(res["scrollbar_count"]) == 2, str(res["scrollbar_count"]))
	_check("未标 CheckBox 违规 untagged_interactive", _has_violation(violations, "class", "CheckBox") and _has_violation(violations, "reason", "untagged_interactive"))
	_check("伪动作按钮违规 forbidden_action", _has_violation(violations, "class", "Button") and _has_violation(violations, "reason", "forbidden_action"))
	_check("LineEdit 即使带合法 meta 仍为 forbidden_node", _has_violation(violations, "class", "LineEdit") and _has_violation(violations, "reason", "forbidden_node"))
	_check("可点击 RichTextLabel 为 forbidden_node", _has_violation(violations, "class", "RichTextLabel") and _has_violation(violations, "reason", "forbidden_node"))
	_check("未标 ScrollContainer 违规", _has_violation(violations, "class", "ScrollContainer"))
	var bar_violation_count: int = 0
	for item in violations:
		if str(item["class"]).ends_with("ScrollBar"):
			bar_violation_count += 1
	_check("未标 ScrollContainer 的内部滚动条 + 独立滚动条都违规 forbidden_scrollbar", bar_violation_count >= 3 and _has_violation(violations, "reason", "forbidden_scrollbar"), "scrollbar_violations=%d" % bar_violation_count)
	_check("合法标记按钮与合法 ScrollContainer 进入 inventory", (res["inventory"] as Array).size() == 2, str(res["inventory"]))
	_check("按钮内停用词 出征 命中 banned_word", _has_term(violations, "出征") and _has_violation(violations, "reason", "banned_word"), str(violations))
	_check("LineEdit 占位/文本 保存 命中 banned_word", _has_term(violations, "保存") and _has_violation(violations, "reason", "banned_word"), str(violations))
	_check("普通 Label 的 征兵 不报", not _has_term(violations, "征兵"), str(violations))
	_check("scan_tree 结果为 fail", not bool(res["ok"]))
	_check("classify_kind 与 is_interactive_node 可用", Guard.classify_kind(line_edit) == "forbidden_node" and Guard.is_interactive_node(ok_btn) and not Guard.is_interactive_node(plain_label) and not Guard.is_interactive_node(sc_child))
	_check("合法 ScrollContainer 的滚动条不计为违规", not _has_violation(violations, "path", "GadgetRoot/AllowedScroll/_v_scroll") and not _has_violation(violations, "path", "GadgetRoot/AllowedScroll/_h_scroll"))
	gadget.queue_free()
	await _frames(3)


func _test_guard_hardening_runtime() -> void:
	print("\n[4a] QA 回归：TextureButton 安全扫描、ProgressBar/RichTextLabel 不误报、ColorPickerButton/OptionButton 拦截")
	var hard: Control = Control.new()
	hard.name = "HardRoot"
	root.add_child(hard)
	var tex_tip: TextureButton = TextureButton.new()
	tex_tip.name = "TextureTipButton"
	tex_tip.tooltip_text = "征兵"
	Guard.set_action(tex_tip, "nav_page")
	hard.add_child(tex_tip)
	var tex_label: TextureButton = TextureButton.new()
	tex_label.name = "TextureLabelButton"
	Guard.set_action(tex_label, "nav_page")
	var tex_child: Label = Label.new()
	tex_child.text = "出兵"
	tex_label.add_child(tex_child)
	hard.add_child(tex_label)
	var progress: ProgressBar = ProgressBar.new()
	progress.name = "ReadonlyProgress"
	progress.value = 50
	hard.add_child(progress)
	await _frames(4)
	var hard_res: Dictionary = Guard.scan_tree(hard, root)
	var hard_tokens_terms: Array = []
	for item in hard_res["violations"]:
		if str(item.get("reason", "")) == "banned_word":
			hard_tokens_terms.append(str(item.get("term", "")))
	_check("TextureButton.tooltip 与子 Label 的禁用词均被命中，且不取不存在的 text 属性", hard_tokens_terms.has("征兵") and hard_tokens_terms.has("出兵") and int(hard_res["interactive_count"]) == 2, "%s terms=%s" % [str(hard_tokens_terms), str(hard_res)])
	_check("只读 ProgressBar 归为非交互显示控件、不误报", Guard.classify_kind(progress) == "other" and not _has_violation(hard_res["violations"], "class", "ProgressBar"), str(hard_res["violations"]))
	hard.queue_free()
	await _frames(2)

	var rtl_root: Control = Control.new()
	rtl_root.name = "RtlRoot"
	root.add_child(rtl_root)
	var plain_rtl: RichTextLabel = RichTextLabel.new()
	plain_rtl.name = "PlainReadonlyRich"
	plain_rtl.text = "征兵与存档只是只读说明"
	plain_rtl.bbcode_enabled = false
	plain_rtl.custom_minimum_size = Vector2(120, 36)
	rtl_root.add_child(plain_rtl)
	await _frames(4)
	var rtl_res: Dictionary = Guard.scan_tree(rtl_root, root)
	_check("普通 RichTextLabel（无 meta_clicked）不因内部 VScrollBar 误报 forbidden_scrollbar", bool(rtl_res["ok"]) and (rtl_res["violations"] as Array).is_empty() and int(rtl_res["scrollbar_count"]) == 0 and int(rtl_res["interactive_count"]) == 0, str(rtl_res))
	rtl_root.queue_free()
	await _frames(2)

	var forbid_root: Control = Control.new()
	forbid_root.name = "ForbidRoot"
	root.add_child(forbid_root)
	var color_btn: ColorPickerButton = ColorPickerButton.new()
	color_btn.name = "PickColor"
	Guard.set_action(color_btn, "nav_page")
	forbid_root.add_child(color_btn)
	var opt_btn: OptionButton = OptionButton.new()
	opt_btn.name = "PickOption"
	opt_btn.add_item("方案")
	Guard.set_action(opt_btn, "nav_page")
	forbid_root.add_child(opt_btn)
	var menu_btn: MenuButton = MenuButton.new()
	menu_btn.name = "PickMenu"
	menu_btn.get_popup().add_item("征兵")
	Guard.set_action(menu_btn, "nav_page")
	forbid_root.add_child(menu_btn)
	await _frames(4)
	var forbid_res: Dictionary = Guard.scan_tree(forbid_root, root)
	var forbid_reasons: Array = []
	for item in forbid_res["violations"]:
		forbid_reasons.append(str(item.get("reason", "")))
	_check("ColorPickerButton/OptionButton/MenuButton 即使打合法按钮标签也先判 forbidden_node", Guard.classify_kind(color_btn) == "forbidden_node" and Guard.classify_kind(opt_btn) == "forbidden_node" and Guard.classify_kind(menu_btn) == "forbidden_node" and forbid_reasons.count("forbidden_node") == 3 and int(forbid_res["interactive_count"]) == 3, str(forbid_res["violations"]))
	forbid_root.queue_free()
	await _frames(2)


func _test_negative_flow() -> void:
	print("\n[4b] 负向流程：未标按钮→打标仍禁用→改合法文本通过；未标/错标 ScrollContainer 原因码精确")
	var flow_root: Control = Control.new()
	flow_root.name = "FlowRoot"
	root.add_child(flow_root)
	var recruit_btn: Button = Button.new()
	recruit_btn.name = "RecruitButton"
	recruit_btn.text = "征兵"
	flow_root.add_child(recruit_btn)
	await _frames(2)
	var r1: Dictionary = Guard.scan_tree(flow_root, root)
	_check("未打标 Button('征兵') 同时报 untagged_interactive 与 banned_word", _has_violation(r1["violations"], "path", "RecruitButton") and _has_violation(r1["violations"], "reason", "untagged_interactive") and _has_violation(r1["violations"], "reason", "banned_word") and _has_term(r1["violations"], "征兵"), str(r1["violations"]))
	_check("未打标按钮 2 条违规（未授权 + 禁用词），interactive_count=1", (r1["violations"] as Array).size() == 2 and int(r1["interactive_count"]) == 1, str(r1["violations"]))
	Guard.set_action(recruit_btn, "nav_page")
	await _frames(1)
	var r2: Dictionary = Guard.scan_tree(flow_root, root)
	_check("打标合法 nav_page 后仍因禁用词违规（只余 banned_word 1 条）", (r2["violations"] as Array).size() == 1 and _has_violation(r2["violations"], "reason", "banned_word") and _has_term(r2["violations"], "征兵"), str(r2["violations"]))
	recruit_btn.text = "国势总览"
	await _frames(1)
	var r3: Dictionary = Guard.scan_tree(flow_root, root)
	_check("合法标签 + 合法文本后通过：ok=true、violations=[]、inventory 1 条", bool(r3["ok"]) and (r3["violations"] as Array).is_empty() and (r3["inventory"] as Array).size() == 1, str(r3))
	recruit_btn.queue_free()
	var sc_bad: ScrollContainer = ScrollContainer.new()
	sc_bad.name = "BadScroll"
	sc_bad.size = Vector2(120, 80)
	Guard.set_action(sc_bad, "nav_page")
	flow_root.add_child(sc_bad)
	await _frames(3)
	var r4: Dictionary = Guard.scan_tree(flow_root, root)
	var bad_sc_reason: String = ""
	for item in r4["violations"]:
		if str(item.get("path", "")) == "BadScroll":
			bad_sc_reason = str(item.get("reason", ""))
	_check("ScrollContainer 带错动作 nav_page → forbidden_action", bad_sc_reason == "forbidden_action", str(r4["violations"]))
	var bad_sc_bars: int = 0
	for item in r4["violations"]:
		if str(item.get("reason", "")) == "forbidden_scrollbar":
			bad_sc_bars += 1
	_check("错标 ScrollContainer 内部 ScrollBar 不放行 → forbidden_scrollbar", bad_sc_bars >= 2, "bars=%d %s" % [bad_sc_bars, str(r4["violations"])])
	sc_bad.set_meta(Guard.ACTION_META_KEY, "")
	await _frames(1)
	var r5: Dictionary = Guard.scan_tree(flow_root, root)
	var sc_empty_reason: String = ""
	for item in r5["violations"]:
		if str(item.get("path", "")) == "BadScroll":
			sc_empty_reason = str(item.get("reason", ""))
	_check("未标 ScrollContainer（空 meta）→ untagged_scroll_container", sc_empty_reason == "untagged_scroll_container", str(r5["violations"]))
	flow_root.queue_free()
	await _frames(3)


# ------------------------------------------------------------------ 5. 哈希与快照

func _write_text(path: String, text: String) -> void:
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string(text)
		f.close()


func _test_hash_and_snapshot() -> void:
	print("\n[5] 哈希/快照工具：文件、目录、变更检测与不存在边界")
	for fname in FIXTURE_HASHES.keys():
		var abs_path: String = ProjectSettings.globalize_path("res://data/fixtures/" + str(fname))
		var actual: String = Guard.sha256_file(abs_path)
		_check("真实夹具 SHA-256 符合预期：%s" % str(fname), actual == str(FIXTURE_HASHES[fname]), actual)
	var project_root: String = ProjectSettings.globalize_path("res://").replace("\\", "/").rstrip("/")
	var temp_root: String = OS.get_temp_dir().replace("\\", "/").rstrip("/").path_join("n1_w2_05_%d" % Time.get_ticks_usec())
	var sub_dir: String = temp_root + "/sub"
	DirAccess.make_dir_recursive_absolute(sub_dir)
	var file_a: String = temp_root + "/a.txt"
	var file_b: String = sub_dir + "/b.txt"
	_write_text(file_a, "hello")
	_write_text(file_b, "guard!")
	_check("file_exists 对存在/不存在路径正确", Guard.file_exists(file_a) and not Guard.file_exists(temp_root + "/missing.txt"))
	_check("sha256_file 不存在路径返回空串", Guard.sha256_file(temp_root + "/missing.txt") == "")
	var hashes: Dictionary = Guard.hash_paths([file_a, file_b])
	_check("hash_paths 键保留原路径并逐文件求 SHA-256", hashes.size() == 2 and str(hashes[file_a]) == Guard.sha256_file(file_a) and str(hashes[file_b]) == Guard.sha256_file(file_b))
	var snap1: Dictionary = Guard.snapshot_dir(temp_root)
	_check("snapshot_dir 存在时列出全部两层文件及大小/哈希", bool(snap1["exists"]) and (snap1["files"] as Array).size() == 2 and int((snap1["files"] as Array)[0]["size"]) == 5, str(snap1))
	var copy1: Dictionary = snap1.duplicate(true)
	_check("snapshots_equal 对相同快照为 true", Guard.snapshots_equal(snap1, copy1))
	_write_text(file_a, "hello!")
	var snap2: Dictionary = Guard.snapshot_dir(temp_root)
	_check("内容变化后快照不相等", not Guard.snapshots_equal(snap1, snap2))
	DirAccess.remove_absolute(file_a)
	_check("删除文件后 file_exists 为 false 且快照数量下降", not Guard.file_exists(file_a) and (Guard.snapshot_dir(temp_root)["files"] as Array).size() == 1)
	var missing: Dictionary = Guard.snapshot_dir(temp_root + "/nope")
	_check("不存在目录的快照为 {exists:false, files:[]}", not bool(missing["exists"]) and (missing["files"] as Array).is_empty())
	_check("不存在的快照与空目录快照不相等", not Guard.snapshots_equal(missing, snap1))
	DirAccess.remove_absolute(file_b)
	DirAccess.remove_absolute(sub_dir)
	DirAccess.remove_absolute(temp_root)
	_check("临时目录清理完成", not Guard.file_exists(temp_root))


# ------------------------------------------------------------------ 6. 真实 GameShell 树扫描与交互不变量

func _action_counts(san: Dictionary) -> Dictionary:
	var counts: Dictionary = {}
	for item in san["inventory"]:
		var action: String = str((item as Dictionary).get("action", ""))
		counts[action] = int(counts.get(action, 0)) + 1
	return counts


func _test_shell_runtime() -> void:
	print("\n[6] 真实 GameShell：8 页/11 层/拖动/滚轮/选中/清除全交互 + 错误态重试 + 不变量")
	var shell: Control = await _new_shell()
	_check("GameShell 启动成功且夹具有效", shell != null and bool(shell.call("is_fixture_ok")))
	var san: Dictionary = Guard.scan_tree(shell, root)
	var violations: Array = san["violations"]
	_check("真实 GameShell 扫描 ok、violations 为空", bool(san["ok"]) and violations.is_empty(), str(violations))
	# 详情卡是懒构建：默认态只有 8 导航 + 11 图层 + 1 隐藏重试 = 20 个动作控件，
	# 滚动容器为 7 个页滚动 + 1 个已建但隐藏的 DetailScroll + W2-06 的图例 LegendScroll = 9；
	# 选中实体后才生成清除按钮（22 / 9）；清除后回到 21 / 9。
	_check("初始 GameShell interactive_count=20（8 导航+11 图层+重试）", int(san["interactive_count"]) == 20, str(san["interactive_count"]))
	_check("初始 GameShell scroll_count=9（7 PageScroll + 已建但隐藏的 DetailScroll + W2-06 LegendScroll）", int(san["scroll_count"]) == 9, str(san["scroll_count"]))
	_check("初始 GameShell scrollbar_count=18（9×2 内部滚动条）", int(san["scrollbar_count"]) == 18, str(san["scrollbar_count"]))
	var counts: Dictionary = _action_counts(san)
	_check("初始动作计数 nav_page=8 / layer_toggle=11 / retry_fixture_load=1 / scroll_view=9（含 W2-06 图例）", int(counts.get("nav_page", 0)) == 8 and int(counts.get("layer_toggle", 0)) == 11 and int(counts.get("clear_selection", 0)) == 0 and int(counts.get("retry_fixture_load", 0)) == 1 and int(counts.get("scroll_view", 0)) == 9, str(counts))
	# W2-06：图例滚动容器也在白名单内且可真实纵向滚动。
	var legend_scroll: ScrollContainer = shell.find_child("LegendScroll", true, false) as ScrollContainer
	_check("W2-06 LegendScroll 存在且带 scroll_view 元数据", legend_scroll != null and str(legend_scroll.get_meta(Guard.ACTION_META_KEY, "")) == "scroll_view")
	print("CONTROLS_INITIAL counts=%s scroll=%d scrollbars=%d" % [str(counts), int(san["scroll_count"]), int(san["scrollbar_count"])])
	for item in san["inventory"]:
		var inv: Dictionary = item as Dictionary
		print("INVENTORY %s | %s | %s" % [str(inv.get("action", "")), str(inv.get("path", "")), str(inv.get("text", ""))])
	var txt: Dictionary = Guard.scan_controls_text(shell)
	_check("真实 GameShell 初始交互控件文字扫描 0 违规", (txt["violations"] as Array).is_empty() and int(txt["interactive_controls"]) == 20, str(txt))

	var map_page: Control = shell.call("get_map_page") as Control
	var preview: Control = map_page.call("get_map_preview") as Control
	var map_view: Control = preview.call("get_map_view") as Control
	var fixture_paths: Array = [
		ProjectSettings.globalize_path("res://data/fixtures/w2_demo_view.json"),
		ProjectSettings.globalize_path("res://data/fixtures/w2_stress_view.json"),
	]
	var user_dir: String = ProjectSettings.globalize_path("user://n1_greybox")
	var old_save_path: String = ProjectSettings.globalize_path("user://meow_chunqiu_save.json")
	var hashes_before: Dictionary = Guard.hash_paths(fixture_paths)
	var user_before: Dictionary = Guard.snapshot_dir(user_dir)
	var old_save_existed_before: bool = Guard.file_exists(old_save_path)
	var old_save_hash_before: String = Guard.sha256_file(old_save_path) if old_save_existed_before else ""
	var view_before: String = _canonical(map_view.call("get_view_data"))
	var view_source_before: String = _strip_visible_layers(map_view.call("get_view_data") as Dictionary)
	var diag_before: String = _canonical(shell.call("get_diagnostics"))
	var topbar_before: String = _canonical(shell.call("get_topbar_texts"))
	var normal_provider_before: String = _canonical(W2ViewProvider.load_normal()["data"])
	var stress_provider_before: String = _canonical(W2ViewProvider.load_stress()["data"])

	# 交互 1：真实 pressed 信号逐个切换 8 个页面，每页都扫描。
	var page_ids: Array = shell.call("get_page_ids") as Array
	_check("GameShell 暴露 8 个页面", page_ids.size() == 8, str(page_ids))
	var pages_ok: bool = true
	var pages_detail: String = ""
	for raw_pid in page_ids:
		var pid: String = str(raw_pid)
		var nav_btn: Button = shell.call("get_nav_button", pid) as Button
		if nav_btn == null:
			pages_ok = false
			pages_detail += "%s:无按钮 " % pid
			continue
		nav_btn.emit_signal("pressed")
		await _frames(2)
		var page_scan: Dictionary = Guard.scan_tree(shell, root)
		if str(shell.call("get_current_page_id")) != pid or not bool(page_scan["ok"]):
			pages_ok = false
			pages_detail += "%s:cur=%s,v=%s " % [pid, str(shell.call("get_current_page_id")), str(page_scan["violations"])]
	_check("逐个点击 8 个导航：每次切到目标页且树扫描全绿", pages_ok, pages_detail)
	var map_btn: Button = shell.call("get_nav_button", "map") as Button
	map_btn.emit_signal("pressed")
	await _frames(2)
	_check("回地图页继续做本地交互", str(shell.call("get_current_page_id")) == "map")

	# 交互 2：11 个图层复选框逐个本地关闭，再逐个恢复。
	var layer_cbs: Array = _meta_buttons(shell, "layer_toggle")
	_check("11 个图层复选框全部带 layer_toggle 元数据", layer_cbs.size() == 11, str(layer_cbs.size()))
	var initial_layers: Dictionary = map_view.call("get_active_layers") as Dictionary
	_check("初始 11 个图层全部可见", initial_layers.size() == 11 and _false_count(initial_layers) == 0, str(initial_layers))
	for raw_cb in layer_cbs:
		var cb_off: BaseButton = raw_cb as BaseButton
		cb_off.set_pressed_no_signal(false)
		cb_off.emit_signal("toggled", false)
		await _frames(1)
	var layers_off: Dictionary = map_view.call("get_active_layers") as Dictionary
	var view_layers_off: String = _strip_visible_layers(map_view.call("get_view_data") as Dictionary)
	_check("逐个关闭 11 层：渲染副本全隐、W2ViewProvider 数据源不变", _false_count(layers_off) == 11 and view_layers_off == view_source_before, str(layers_off))
	var san_layers_off: Dictionary = Guard.scan_tree(shell, root)
	_check("11 层全隐态树扫描全绿（interactive_count=20）", bool(san_layers_off["ok"]) and int(san_layers_off["interactive_count"]) == 20, str(san_layers_off["violations"]))
	for raw_cb in layer_cbs:
		var cb_on: BaseButton = raw_cb as BaseButton
		cb_on.set_pressed_no_signal(true)
		cb_on.emit_signal("toggled", true)
		await _frames(1)
	var layers_on: Dictionary = map_view.call("get_active_layers") as Dictionary
	_check("11 个图层逐个恢复可见，数据源仍不变", _false_count(layers_on) == 0 and _strip_visible_layers(map_view.call("get_view_data") as Dictionary) == view_source_before, str(layers_on))

	# 交互 3：地图拖动 >4px 与滚轮缩放（走 MapView 输入事件，不依赖控件元数据）。
	var camera = map_view.get("camera")
	var cam_before: Dictionary = camera.call("snapshot_state")
	var center_before: Vector2 = camera.get("center_world_px")
	map_view.call("_gui_input", _mouse_button(Vector2(300, 250), MOUSE_BUTTON_LEFT, true))
	map_view.call("_gui_input", _mouse_motion(Vector2(360, 310), true))
	map_view.call("_gui_input", _mouse_motion(Vector2(390, 340), true))
	map_view.call("_gui_input", _mouse_button(Vector2(390, 340), MOUSE_BUTTON_LEFT, false))
	await _frames(2)
	_check("拖动地图平移本地相机、不产生选中", (camera.get("center_world_px") as Vector2) != center_before and str(map_view.call("get_selected_id")) == "",
		"%s -> %s" % [str(center_before), str(camera.get("center_world_px"))])
	var zoom_before: int = int(camera.get("zoom_level"))
	map_view.call("_gui_input", _wheel(Vector2(520, 280), true))
	await _frames(2)
	_check("滚轮放大后缩放档位 +1（1×→2×）", int(camera.get("zoom_level")) == mini(3, zoom_before + 1), "%d -> %d" % [zoom_before, int(camera.get("zoom_level"))])
	_check("相机可恢复交互前快照，结束拖动状态", bool(camera.call("restore_state", cam_before)) and not bool(map_view.call("is_dragging")))
	await _frames(3)
	_check("相机恢复后与初始快照一致", _canonical(camera.call("snapshot_state")) == _canonical(cam_before))

	# 交互 4：地图选中（仅读取/高亮）→ 详情卡、清除按钮、详情滚动。
	map_view.call("set_selected_entity", "town_jin")
	await _frames(3)
	_check("地图选中 town_jin 生效（仅 UI 选中）", str(map_view.call("get_selected_id")) == "town_jin")
	var san_sel: Dictionary = Guard.scan_tree(shell, root)
	var counts_sel: Dictionary = _action_counts(san_sel)
	_check("选中打开详情卡后扫描全绿，interactive_count=21、scroll_count=9、scrollbar_count=18", bool(san_sel["ok"]) and int(san_sel["interactive_count"]) == 21 and int(san_sel["scroll_count"]) == 9 and int(san_sel["scrollbar_count"]) == 18, str(san_sel["violations"]))
	_check("选中后动作计数补齐 clear_selection=1 / scroll_view=9（含 W2-06 图例）", int(counts_sel.get("nav_page", 0)) == 8 and int(counts_sel.get("layer_toggle", 0)) == 11 and int(counts_sel.get("clear_selection", 0)) == 1 and int(counts_sel.get("retry_fixture_load", 0)) == 1 and int(counts_sel.get("scroll_view", 0)) == 9, str(counts_sel))
	print("CONTROLS_SELECTED counts=%s scroll=%d scrollbars=%d" % [str(counts_sel), int(san_sel["scroll_count"]), int(san_sel["scrollbar_count"])])
	var txt_sel: Dictionary = Guard.scan_controls_text(shell)
	_check("选中后交互控件文字扫描 0 违规、interactive_controls=21", (txt_sel["violations"] as Array).is_empty() and int(txt_sel["interactive_controls"]) == 21, str(txt_sel))
	var detail_scroll: ScrollContainer = shell.find_child("DetailScroll", true, false) as ScrollContainer
	_check("DetailScroll 存在且带 scroll_view 元数据", detail_scroll != null and str(detail_scroll.get_meta(Guard.ACTION_META_KEY, "")) == "scroll_view")
	if detail_scroll != null:
		await _frames(2)
		var detail_card: Control = detail_scroll.get_parent() as Control
		var saved_scroll_min: Vector2 = detail_scroll.custom_minimum_size
		var saved_card_size: Vector2 = detail_card.size
		# 正常夹具详情文字较短、恰好不溢出；测试临时把真实详情卡视口压到 110px，
		# 让同一个 DetailScroll 出现真实溢出并经公开 ScrollContainer 属性滚动。
		detail_scroll.custom_minimum_size = Vector2(0, 40)
		detail_card.size = Vector2(detail_card.size.x, 110)
		await _frames(3)
		var vbar: VScrollBar = detail_scroll.get_v_scroll_bar()
		var max_scroll: int = max(0, int(ceil(vbar.max_value - vbar.page)))
		var scroll_ok: bool = false
		print("DETAIL_SCROLL max=%d" % max_scroll)
		if max_scroll > 0:
			detail_scroll.scroll_vertical = 1
			await _frames(2)
			scroll_ok = detail_scroll.scroll_vertical > 0
			print("DETAIL_SCROLL moved_to=%d" % detail_scroll.scroll_vertical)
			detail_scroll.scroll_vertical = 0
			await _frames(1)
		detail_scroll.custom_minimum_size = saved_scroll_min
		detail_card.size = saved_card_size
		preview.call("_layout_detail_card")
		await _frames(2)
		_check("详情滚动容器真实溢出时滚动值增大，恢复后回到初始布局", scroll_ok and max_scroll > 0, "max_scroll=%d" % max_scroll)
		_check("恢复详情卡后滚动值归零、控件仍带 scroll_view", detail_scroll.scroll_vertical == 0 and str(detail_scroll.get_meta(Guard.ACTION_META_KEY, "")) == "scroll_view")
	var clear_btn: Button = shell.find_child("DetailClearButton", true, false) as Button
	_check("找到清除选择按钮", clear_btn != null)
	if clear_btn != null:
		print("CONTROL_CLEAR path=%s" % str(clear_btn.get_path()))
	if clear_btn != null:
		clear_btn.emit_signal("pressed")
		await _frames(3)
	_check("点击清除选择后 selected_id 清空、图层保持全开", str(map_view.call("get_selected_id")) == "" and bool((map_view.call("get_active_layers") as Dictionary).get("labels", false)))
	var san_cleared: Dictionary = Guard.scan_tree(shell, root)
	_check("清除选择后详情按钮移除、详情滚动容器保留，扫描回到 interactive_count=20、scroll_count=9、scrollbar_count=18", bool(san_cleared["ok"]) and int(san_cleared["interactive_count"]) == 20 and int(san_cleared["scroll_count"]) == 9 and int(san_cleared["scrollbar_count"]) == 18, str(san_cleared["violations"]))

	# 交互 5：再切到设置页，确认页面切换也没有写入。
	var settings_btn: Button = shell.call("get_nav_button", "settings") as Button
	settings_btn.emit_signal("pressed")
	await _frames(3)
	_check("点击设置导航后处于设置页", str(shell.call("get_current_page_id")) == "settings")

	var hashes_after: Dictionary = Guard.hash_paths(fixture_paths)
	var user_after: Dictionary = Guard.snapshot_dir(user_dir)
	var view_after: String = _canonical(map_view.call("get_view_data"))
	var diag_after: String = _canonical(shell.call("get_diagnostics"))
	var topbar_after: String = _canonical(shell.call("get_topbar_texts"))
	var normal_provider_after: String = _canonical(W2ViewProvider.load_normal()["data"])
	var stress_provider_after: String = _canonical(W2ViewProvider.load_stress()["data"])
	var old_save_existed_after: bool = Guard.file_exists(old_save_path)
	var old_save_hash_after: String = Guard.sha256_file(old_save_path) if old_save_existed_after else ""
	_check("实际点击后夹具文件 SHA-256 不变", hashes_before == hashes_after, str(hashes_after))
	_check("全部交互后 view_data 恢复初始、无残留图层开关", view_before == view_after)
	_check("W2ViewProvider.load_normal() 数据前后深相等", normal_provider_before == normal_provider_after)
	_check("W2ViewProvider.load_stress() 数据前后深相等", stress_provider_before == stress_provider_after)
	_check("实际点击后启动自检诊断不变", diag_before == diag_after)
	_check("实际点击后顶部国势读数不变", topbar_before == topbar_after)
	_check("实际点击后用户存档目录快照不变", Guard.snapshots_equal(user_before, user_after), str(user_after))
	_check("v0.2 旧存档存在状态与哈希不变（只读哈希、不解析/不打印）", old_save_existed_before == old_save_existed_after and old_save_hash_before == old_save_hash_after, "exists=%s" % str(old_save_existed_after))
	var had_tmp_bak: bool = false
	for f in user_after["files"]:
		var rel: String = str((f as Dictionary).get("path", ""))
		if rel.ends_with(".tmp") or rel.ends_with(".bak"):
			had_tmp_bak = true
	_check("用户存档目录未生成 .tmp/.bak 文件", not had_tmp_bak, str(user_after["files"]))
	print("INVARIANT_FIXTURES_BEFORE %s" % _canonical(hashes_before))
	print("INVARIANT_FIXTURES_AFTER %s" % _canonical(hashes_after))
	print("INVARIANT_USER_DIR %s" % _canonical(user_after))
	print("INVARIANT_OLD_SAVE exists=%s hash=%s" % [str(old_save_existed_after), old_save_hash_after])
	print("INVARIANT_PROVIDER normal_equal=%s stress_equal=%s diag_equal=%s topbar_equal=%s" % [str(normal_provider_before == normal_provider_after), str(stress_provider_before == stress_provider_after), str(diag_before == diag_after), str(topbar_before == topbar_after)])
	# 再扫描一次，确认交互后树仍全绿（没有动态生成未标记控件）。
	var san_after: Dictionary = Guard.scan_tree(shell, root)
	_check("交互后再次扫描仍 ok（无动态生成违规控件，20 动作控件）", bool(san_after["ok"]) and (san_after["violations"] as Array).is_empty() and int(san_after["interactive_count"]) == 20, str(san_after["violations"]))
	await _free_shell(shell)

	# 交互 6：夹具错误态（8 个禁用导航 + 1 个重试按钮）→ 点击重试恢复默认地图。
	var loader_state: Dictionary = {"result": {"ok": false, "error": "模拟读取失败：W2-05 错误态扫描（不写文件）"}}
	var error_loader: Callable = func() -> Dictionary: return loader_state["result"] as Dictionary
	var error_shell: Control = await _new_shell(error_loader)
	var err_scan: Dictionary = Guard.scan_tree(error_shell, root)
	var err_counts: Dictionary = _action_counts(err_scan)
	_check("错误态扫描全绿：interactive_count=9（8 导航+1 重试）、scroll_count=0、scrollbar_count=0", bool(err_scan["ok"]) and int(err_scan["interactive_count"]) == 9 and int(err_scan["scroll_count"]) == 0 and int(err_scan["scrollbar_count"]) == 0, str(err_scan["violations"]))
	print("CONTROLS_ERROR counts=%s scroll=%d scrollbars=%d" % [str(err_counts), int(err_scan["scroll_count"]), int(err_scan["scrollbar_count"])])
	_check("错误态动作计数只有 nav_page=8 与 retry_fixture_load=1", int(err_counts.get("nav_page", 0)) == 8 and int(err_counts.get("retry_fixture_load", 0)) == 1 and int(err_counts.get("clear_selection", 0)) == 0 and int(err_counts.get("layer_toggle", 0)) == 0 and int(err_counts.get("scroll_view", 0)) == 0, str(err_counts))
	var retry_btn: Button = error_shell.find_child("FixtureRetryButton", true, false) as Button
	_check("错误态 FixtureRetryButton 带 retry_fixture_load 元数据", retry_btn != null and str(retry_btn.get_meta(Guard.ACTION_META_KEY, "")) == "retry_fixture_load")
	var err_txt: Dictionary = Guard.scan_controls_text(error_shell)
	_check("错误态交互控件文字扫描 0 违规（含重试按钮）", (err_txt["violations"] as Array).is_empty() and int(err_txt["interactive_controls"]) == 9, str(err_txt))
	loader_state["result"] = W2ViewProvider.load_stress()
	if retry_btn != null:
		retry_btn.emit_signal("pressed")
	await _frames(4)
	_check("点击重试后恢复：夹具有效、默认地图、8 页", bool(error_shell.call("is_fixture_ok")) and str(error_shell.call("get_current_page_id")) == "map" and (error_shell.call("get_pages") as Dictionary).size() == 8)
	var rec_scan: Dictionary = Guard.scan_tree(error_shell, root)
	var rec_counts: Dictionary = _action_counts(rec_scan)
	_check("重试恢复后扫描全绿：20 动作控件、9 滚动（含 W2-06 图例）、18 滚动条、nav=8/layer=11/retry=1", bool(rec_scan["ok"]) and int(rec_scan["interactive_count"]) == 20 and int(rec_scan["scroll_count"]) == 9 and int(rec_scan["scrollbar_count"]) == 18 and int(rec_counts.get("nav_page", 0)) == 8 and int(rec_counts.get("layer_toggle", 0)) == 11 and int(rec_counts.get("retry_fixture_load", 0)) == 1, str(rec_scan["violations"]))
	await _free_shell(error_shell)


# ------------------------------------------------------------------ 7. 全项目扫描

func _test_project_scan() -> void:
	print("\n[7] 全项目只读红线扫描：UI 脚本/场景零命中、readmodel 豁免留痕")
	var res: Dictionary = Guard.scan_project("res://")
	var violations: Array = res["violations"]
	print("SCAN_PROJECT ui=%d scene=%d readmodel=%d entry=%d files=%d violations=%d" % [int(res["ui_files"]), int(res["scene_files"]), int(res["readmodel_files"]), int(res["entry_files"]), int(res["files_scanned"]), violations.size()])
	for ex in res["exemptions"]:
		print("SCAN_EXEMPTION file=%s allowed=%s hits=%d" % [str(ex["file"]), str(ex["allowed"]), (ex["hits"] as Array).size()])
	_check("scan_project ok、violations 为空", bool(res["ok"]) and violations.is_empty(), str(violations))
	_check("扫描覆盖 UI/场景/readmodel/入口四类文件且 baseline_ok", bool(res["baseline_ok"]) and int(res["ui_files"]) >= 15 and int(res["scene_files"]) >= 1 and int(res["readmodel_files"]) >= 2 and int(res["entry_files"]) == 2, "ui=%d scene=%d rm=%d entry=%d" % [int(res["ui_files"]), int(res["scene_files"]), int(res["readmodel_files"]), int(res["entry_files"])])
	_check("files_scanned 等于四类之和", int(res["files_scanned"]) == int(res["ui_files"]) + int(res["scene_files"]) + int(res["readmodel_files"]) + int(res["entry_files"]))
	var boot_ex: Dictionary = {}
	var provider_ex: Dictionary = {}
	for ex in res["exemptions"]:
		var file: String = str((ex as Dictionary).get("file", ""))
		if file.ends_with("readmodel/boot_diagnostics.gd"):
			boot_ex = ex as Dictionary
		elif file.ends_with("readmodel/w2_view_provider.gd"):
			provider_ex = ex as Dictionary
	_check("readmodel exemptions 记录 boot_diagnostics.gd 与 w2_view_provider.gd", not boot_ex.is_empty() and not provider_ex.is_empty(), str(res["exemptions"]))
	var boot_allowed: Array = boot_ex.get("allowed", []) as Array
	_check("boot_diagnostics 允许列表包含只读依赖与 SaveStore.DEFAULT_DIR", boot_allowed.has("DataCatalog") and boot_allowed.has("RulesCore") and boot_allowed.has("GameClock") and boot_allowed.has("RngStreams") and boot_allowed.has("SaveStore.DEFAULT_DIR"), str(boot_allowed))
	var provider_allowed: Array = provider_ex.get("allowed", []) as Array
	_check("w2_view_provider 允许列表包含 DataCatalog/SchemaValidator", provider_allowed.has("DataCatalog") and provider_allowed.has("SchemaValidator"), str(provider_allowed))
	_check("UI 源码中不再有 BootDiagnostics 实际命中", not _has_violation(violations, "token", "BootDiagnostics"))
	_check("扫描过程未发现不可读文件", not _has_violation(violations, "token", "<read_error>"))
	var direct_boot: Array = Guard.scan_source_file(ProjectSettings.globalize_path("res://godot/scripts/readmodel/boot_diagnostics.gd"))
	_check("scan_source_file 对已迁移 boot_diagnostics.gd 返回空违规", direct_boot.is_empty(), str(direct_boot))
	var direct_boot_old: Array = Guard.scan_source_file("D:/nonexistent/not_a_file.gd")
	_check("scan_source_file 对不存在文件返回 read_error 违规，不静默放绿", not direct_boot_old.is_empty() and str(direct_boot_old[0].get("token", "")) == "<read_error>", str(direct_boot_old))
	var direct_entry: Array = Guard.scan_source_file(ProjectSettings.globalize_path("res://godot/main.tscn"))
	_check("scan_source_file 可定位入口 main.tscn 且无违规", direct_entry.is_empty(), str(direct_entry))
	var direct_outside: Array = Guard.scan_source_file(ProjectSettings.globalize_path("res://godot/scripts/core/rules_core.gd"))
	_check("scan_source_file 对存在但不在扫描面的 core 文件返回 unmapped_path，不静默放绿", not direct_outside.is_empty() and str(direct_outside[0].get("token", "")) == "<unmapped_path>", str(direct_outside))
	var empty_project: Dictionary = Guard.scan_project("D:/__n1_w2_05_nonexistent_project__")
	_check("空/不存在工程 scan_project 不返回 ok（baseline_ok=false、files=0）", not bool(empty_project["ok"]) and not bool(empty_project["baseline_ok"]) and int(empty_project["files_scanned"]) == 0, str(empty_project))


func _run() -> void:
	root.size = Vector2i(1280, 720)
	await _frames(2)
	_test_contract_contract()
	_test_static_source_scan()
	await _test_controls_text_scan()
	await _test_scan_tree_negative()
	await _test_guard_hardening_runtime()
	await _test_negative_flow()
	_test_hash_and_snapshot()
	await _test_shell_runtime()
	_test_project_scan()
	print("\n== W2-05 合计：%d 通过，%d 失败 ==" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)
