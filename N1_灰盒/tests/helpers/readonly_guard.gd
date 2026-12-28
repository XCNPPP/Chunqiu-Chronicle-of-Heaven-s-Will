extends RefCounted
## W2-05 只读红线守卫：可重复执行、可被 QA 复核的只读边界检查。
## 只读取文件、遍历控件与计算哈希；不写夹具、不写存档、不调用规则写入、不联网。
## 静态扫描：先剥 # 注释、保留字符串，再按整词匹配；误报/漏报的边界见 docs/W2-05/05_接口与测试约定.md。

const ACTION_META_KEY := "n1_readonly_action"
const META_KEY := ACTION_META_KEY
const ALLOWED_ACTIONS: Array[String] = [
	"nav_page", "layer_toggle", "scroll_view", "clear_selection", "retry_fixture_load",
]
const SCROLL_ACTION := "scroll_view"

const BANNED_WORDS: Array[String] = [
	"建造", "拆除", "升级", "征兵", "训练", "出征", "出兵", "调税", "加派", "定价",
	"采购", "调拨", "任免", "举荐", "赏赐", "惩处", "迁都", "立君", "推进时间", "存档",
	"读档", "保存", "读取存档", "联网", "发送对话", "祭祀", "占卜", "托梦",
]
const FORBIDDEN_TEXT_TERMS: Array[String] = [
	"建造", "拆除", "升级", "征兵", "训练", "出征", "出兵", "调税", "加派", "定价",
	"采购", "调拨", "任免", "举荐", "赏赐", "惩处", "迁都", "立君", "推进时间", "存档",
	"读档", "保存", "读取存档", "联网", "发送对话", "祭祀", "占卜", "托梦",
]

# token 分组：每组只列一次，避免同一命中在多组里重复计数。
const STATIC_TOKEN_GROUPS: Array[Dictionary] = [
	{
		"group": "rule_write",
		"tokens": [
			"apply_effect", "upsert_annotation", "ensure_year", "record_decision", "transition_to_next_year",
			"settle_year", "advance_day", "run_day", "run_years", "start_new_year",
			"next_year", "consume_once", "add_resource", "set_resource", "modify_resource", "write_text",
			"advance_clock_day", "restore_checkpoint", "from_snapshot", "advance_one_day",
		],
	},
	{
		"group": "save_file",
		"tokens": [
			"save_snapshot", "load_snapshot", "save_game", "load_game", "save_state", "load_state", "SAVE_PATH",
			"FileAccess.WRITE", "FileAccess.READ_WRITE", "FileAccess.WRITE_READ",
			"FileAccess.open", "FileAccess.store_string", "FileAccess.store_line", "FileAccess.store_var",
			"FileAccess.store_buffer", "FileAccess.store_pascal_string", "FileAccess.store_csv_line",
			"FileAccess.store_32", "FileAccess.store_64", "FileAccess.store_double",
			"DirAccess.open", "DirAccess.make_dir_recursive", "DirAccess.remove",
			"make_dir_recursive_absolute", "remove_absolute", "copy_absolute", "copy_dir_absolute",
			"rename_absolute", "store_string", "store_line", "store_var", "store_buffer",
			"store_pascal_string", "store_csv_line", "store_32", "store_64", "store_double",
			"OS.execute", "OS.create_process", "OS.shell_open", "OS.kill", "OS.execute_with_pipe",
			"ResourceSaver.save", "ConfigFile",
		],
	},
	{
		"group": "network_model",
		"tokens": [
			"HTTPRequest", "HTTPClient", "WebSocketPeer", "WebSocketClient", "StreamPeerTCP", "StreamPeerTLS",
			"TCPServer", "UDPServer", "PacketPeerUDP", "OnlineBrain", "LlmProtocol", "DreamChat",
			"API_KEY", "api_key",
		],
	},
	{
		"group": "kernel_class",
		"tokens": [
			"RulesCore", "SaveStore", "StateStore", "GameClock", "RngStreams", "TickEngine",
			"DataCatalog", "BootDiagnostics",
		],
	},
]

const READMODEL_BOOT_PATH_SUFFIX := "godot/scripts/readmodel/boot_diagnostics.gd"
const READMODEL_DIR_PREFIX := "godot/scripts/readmodel/"
const READMODEL_BOOT_ALLOWED_CLASSES: Array[String] = [
	"DataCatalog", "RulesCore", "GameClock", "RngStreams",
]
const READMODEL_OTHER_ALLOWED_CLASSES: Array[String] = [
	"DataCatalog", "SchemaValidator", "W2ViewProvider",
]
const READMODEL_SAVE_STORE := "SaveStore"
const READMODEL_SAVE_STORE_ALLOWED := "SaveStore.DEFAULT_DIR"
# 这些单词在 UI 里可能是本地显示方法名，不能全局禁；但 readmodel 白名单类
# (GameClock/RngStreams/StateStore) 上的 reset/restore/restore_state 属于写状态，readmodel 内必禁。
const READMODEL_ONLY_WRITE_TOKENS: Array[String] = ["reset", "restore", "restore_state"]


# ------------------------------------------------------------------ 动作元数据

static func set_action(node: Node, action: String) -> bool:
	if node != null and ALLOWED_ACTIONS.has(action):
		node.set_meta(ACTION_META_KEY, action)
		return true
	return false


static func authorize_node(node: Node, action: String) -> bool:
	return set_action(node, action)


# ------------------------------------------------------------------ 运行时控件扫描

static func classify_kind(node: Node) -> String:
	if node == null:
		return "other"
	if node is ScrollContainer:
		return "scroll_container"
	if node is ScrollBar:
		return "scroll_bar"
	if _is_forbidden_interactive(node):
		return "forbidden_node"
	if node is BaseButton:
		return "button"
	return "other"


static func is_interactive_node(node: Node) -> bool:
	var kind: String = classify_kind(node)
	return kind != "other"


static func _is_forbidden_interactive(node: Node) -> bool:
	# SpinBox 内部可编辑 LineEdit；两者都禁止。Slider 的两个方向子类都由 Slider 覆盖。
	if node is LineEdit or node is TextEdit or node is SpinBox or node is Slider:
		return true
	if node is SplitContainer or node is Tree or node is ItemList:
		return true
	if node is TabBar or node is TabContainer or node is PopupMenu or node is MenuBar:
		return true
	# 这些 BaseButton 子类会弹选择/取色面板；必须在“BaseButton 归纳按钮”之前拦下。
	if node is ColorPicker or node is ColorPickerButton or node is OptionButton or node is MenuButton:
		return true
	if node is RichTextLabel:
		var rtl: RichTextLabel = node as RichTextLabel
		if rtl.get_signal_connection_list("meta_clicked").size() > 0:
			return true
	return false


static func _path_from(root_node: Node, node: Node) -> String:
	if root_node == null or node == null:
		return ""
	if root_node == node:
		return "."
	if root_node.is_ancestor_of(node):
		return str(root_node.get_path_to(node))
	return str(node.get_path())


static func _collect_descendant_label_text(node: Node, parts: Array) -> void:
	for child in node.get_children(true):
		if child is BaseButton or child is ScrollContainer or child is ScrollBar:
			continue
		if child is Label:
			parts.append((child as Label).text)
		elif child is RichTextLabel:
			parts.append((child as RichTextLabel).text)
		else:
			_collect_descendant_label_text(child, parts)


## 交互控件自身可见/可读的文字：text、tooltip、placeholder、accessible name、name。
## 对 Button 额外收拢其纯显示子标签（NavButton 的可见文字放在 Label 子节点里）。
## BaseButton 本身没有 text 属性（TextureButton 就没有）；安全经 get() 取值。
static func _safe_button_text(btn: BaseButton) -> String:
	if btn == null:
		return ""
	var value: Variant = btn.get("text")
	return "" if value == null else str(value)


static func _node_scan_text(node: Node) -> String:
	var parts: Array[String] = []
	if node is Control:
		var ctl: Control = node as Control
		parts.append(str(ctl.name))
		if not ctl.tooltip_text.is_empty():
			parts.append(ctl.tooltip_text)
		if not ctl.accessibility_name.is_empty():
			parts.append(ctl.accessibility_name)
	if node is BaseButton:
		var btn: BaseButton = node as BaseButton
		var button_text: String = _safe_button_text(btn)
		if not button_text.is_empty():
			parts.append(button_text)
		_collect_descendant_label_text(btn, parts)
	elif node is LineEdit:
		var le: LineEdit = node as LineEdit
		if not le.text.is_empty():
			parts.append(le.text)
		if not le.placeholder_text.is_empty():
			parts.append(le.placeholder_text)
	elif node is TextEdit:
		var te: TextEdit = node as TextEdit
		if not te.text.is_empty():
			parts.append(te.text)
		var te_placeholder: Variant = te.get("placeholder_text")
		if te_placeholder != null and not str(te_placeholder).is_empty():
			parts.append(str(te_placeholder))
	elif node is SpinBox:
		var sb: SpinBox = node as SpinBox
		var inner: LineEdit = sb.get_line_edit()
		if inner != null:
			if not inner.text.is_empty():
				parts.append(inner.text)
			if not inner.placeholder_text.is_empty():
				parts.append(inner.placeholder_text)
	elif not (node is Control):
		parts.append(str(node.name))
	return "\n".join(parts)


static func _inventory_text(node: Node) -> String:
	var parts: Array[String] = []
	if node is BaseButton:
		var btn: BaseButton = node as BaseButton
		var button_text: String = _safe_button_text(btn)
		if not button_text.is_empty():
			parts.append(button_text)
		_collect_descendant_label_text(btn, parts)
	return " ".join(parts).strip_edges()


static func _append_text_violations(root_node: Node, node: Node, class_name_str: String, violations: Array, stats: Dictionary) -> void:
	var collected: String = _node_scan_text(node)
	if collected.strip_edges().is_empty():
		return
	# scan_tree（运行态树）与 scan_controls_text（仅文本）的 stats 结构不同；
	# 只有调用方提供了计数槽时才累计，违规清单两边共用。
	if stats.has("texts_scanned"):
		stats["texts_scanned"] = int(stats["texts_scanned"]) + 1
	var lower: String = collected.to_lower()
	var path: String = _path_from(root_node, node)
	for term in FORBIDDEN_TEXT_TERMS:
		var needle: String = str(term).to_lower()
		var pos: int = lower.find(needle)
		while pos != -1:
			violations.append({
				"path": path, "class": class_name_str, "term": str(term), "reason": "banned_word",
			})
			stats["violations"] = int(stats.get("violations", 0)) + 1
			pos = lower.find(needle, pos + needle.length())


static func scan_controls_text(root: Node) -> Dictionary:
	var violations: Array = []
	var stats: Dictionary = {"interactive_controls": 0, "texts_scanned": 0, "violations": 0}
	if root != null:
		_scan_controls_text_recursive(root, root, violations, stats)
	return {
		"violations": violations,
		"interactive_controls": int(stats["interactive_controls"]),
		"texts_scanned": int(stats["texts_scanned"]),
	}


static func _scan_controls_text_recursive(root_node: Node, node: Node, violations: Array, stats: Dictionary) -> void:
	var kind: String = classify_kind(node)
	if kind == "button" or kind == "forbidden_node":
		stats["interactive_controls"] = int(stats["interactive_controls"]) + 1
		_append_text_violations(root_node, node, node.get_class(), violations, stats)
	# 只有 ScrollContainer 需要连同内部子节点（H/V 原生 ScrollBar）一起递归；
	# 其它控件只递归公开子节点，跳过 RichTextLabel/OptionButton 等的内部实现子节点。
	var scan_children: Array = node.get_children(true) if node is ScrollContainer else node.get_children()
	for child in scan_children:
		_scan_controls_text_recursive(root_node, child, violations, stats)


static func scan_tree(root_node: Node, root: Node = null) -> Dictionary:
	var top: Node = root_node if root == null else root
	var stats: Dictionary = {
		"interactive_count": 0, "scroll_count": 0, "scrollbar_count": 0, "violations": 0,
	}
	var inventory: Array = []
	var violations: Array = []
	if top != null:
		_scan_tree_recursive(top, top, root_node, false, inventory, violations, stats)
	var action_counts: Dictionary = {}
	for action_key in ALLOWED_ACTIONS:
		action_counts[action_key] = 0
	for item in inventory:
		var act: String = str((item as Dictionary).get("action", ""))
		if action_counts.has(act):
			action_counts[act] = int(action_counts[act]) + 1
	return {
		"interactive_count": int(stats["interactive_count"]),
		"scroll_count": int(stats["scroll_count"]),
		"scrollbar_count": int(stats["scrollbar_count"]),
		"action_counts": action_counts,
		"inventory": inventory,
		"violations": violations,
		"ok": violations.is_empty(),
	}


static func _scan_tree_recursive(root_node: Node, node: Node, path_root: Node, scroll_parent_tagged: bool, inventory: Array, violations: Array, stats: Dictionary) -> void:
	var kind: String = classify_kind(node)
	var children_scroll_ok: bool = scroll_parent_tagged
	if kind == "scroll_container":
		stats["scroll_count"] = int(stats["scroll_count"]) + 1
		var sc_action: String = str(node.get_meta(ACTION_META_KEY, ""))
		var sc_valid: bool = ALLOWED_ACTIONS.has(sc_action) and sc_action == "scroll_view"
		var sc_path: String = _path_from(path_root, node)
		if not sc_valid:
			violations.append({
				"path": sc_path, "class": node.get_class(),
				"reason": "untagged_scroll_container" if sc_action == "" else "forbidden_action",
				"action": sc_action, "expected": "scroll_view",
			})
			stats["violations"] = int(stats["violations"]) + 1
		else:
			inventory.append({"action": sc_action, "kind": "scroll_container", "path": sc_path, "text": ""})
		children_scroll_ok = sc_valid
	elif kind == "scroll_bar":
		if not scroll_parent_tagged:
			var sb_path: String = _path_from(path_root, node)
			violations.append({
				"path": sb_path, "class": node.get_class(), "reason": "forbidden_scrollbar",
				"action": "",
			})
			stats["violations"] = int(stats["violations"]) + 1
		else:
			stats["scrollbar_count"] = int(stats["scrollbar_count"]) + 1
	elif kind == "button":
		stats["interactive_count"] = int(stats["interactive_count"]) + 1
		var action: String = str(node.get_meta(ACTION_META_KEY, ""))
		var node_path: String = _path_from(path_root, node)
		if ALLOWED_ACTIONS.has(action) and action != "scroll_view":
			inventory.append({"action": action, "kind": "button", "path": node_path, "text": _inventory_text(node)})
		else:
			var reason: String = "untagged_interactive" if action == "" else "forbidden_action"
			if action == "scroll_view":
				reason = "forbidden_action"
			violations.append({
				"path": node_path, "class": node.get_class(), "reason": reason,
				"action": action, "expected": "one of %s except scroll_view" % str(ALLOWED_ACTIONS),
			})
			stats["violations"] = int(stats["violations"]) + 1
		_append_text_violations(path_root, node, node.get_class(), violations, stats)
		children_scroll_ok = false
	elif kind == "forbidden_node":
		stats["interactive_count"] = int(stats["interactive_count"]) + 1
		var forbidden_path: String = _path_from(path_root, node)
		violations.append({
			"path": forbidden_path, "class": node.get_class(), "reason": "forbidden_node",
			"action": str(node.get_meta(ACTION_META_KEY, "")),
		})
		stats["violations"] = int(stats["violations"]) + 1
		_append_text_violations(path_root, node, node.get_class(), violations, stats)
		children_scroll_ok = false
	# 只有 ScrollContainer 的内部子节点（H/V 原生 ScrollBar）需要纳入扫描；
	# 其它控件只递归公开子节点，跳过 RichTextLabel/OptionButton 等的内部实现子节点。
	var scan_children: Array = node.get_children(true) if node is ScrollContainer else node.get_children()
	for child in scan_children:
		_scan_tree_recursive(root_node, child, path_root, children_scroll_ok, inventory, violations, stats)


# ------------------------------------------------------------------ 源码静态扫描

static func strip_gd_comments(source: String) -> String:
	var out: String = ""
	var i: int = 0
	var n: int = source.length()
	while i < n:
		var c: String = source[i]
		if c == "\"" or c == "'":
			var triple: bool = i + 2 < n and source[i + 1] == c and source[i + 2] == c
			if triple:
				out += c.repeat(3)
				i += 3
				while i < n:
					if source[i] == "\\":
						var take: int = mini(2, n - i)
						out += source.substr(i, take)
						i += take
					elif i + 2 < n and source[i] == c and source[i + 1] == c and source[i + 2] == c:
						out += c.repeat(3)
						i += 3
						break
					else:
						out += source[i]
						i += 1
			else:
				out += c
				i += 1
				while i < n:
					var ch: String = source[i]
					if ch == "\\" and i + 1 < n:
						out += ch + source[i + 1]
						i += 2
					elif ch == c:
						out += ch
						i += 1
						break
					elif ch == "\n":
						out += ch
						i += 1
						break
					else:
						out += ch
						i += 1
			continue
		if c == "#":
			while i < n and source[i] != "\n":
				i += 1
			continue
		out += c
		i += 1
	return out


static func _is_ident_char_at(text: String, idx: int) -> bool:
	if idx < 0 or idx >= text.length():
		return false
	var code: int = text.unicode_at(idx)
	return (code >= 48 and code <= 57) or (code >= 65 and code <= 90) or (code >= 97 and code <= 122) or code == 95


static func _collect_token_hits(text: String, token: String) -> Array:
	var hits: Array = []
	if token.is_empty():
		return hits
	var idx: int = text.find(token)
	while idx != -1:
		var after: int = idx + token.length()
		var before_ok: bool = not _is_ident_char_at(text, idx - 1)
		var after_ok: bool = not _is_ident_char_at(text, after)
		if before_ok and after_ok:
			hits.append(idx)
		idx = text.find(token, idx + token.length())
	return hits


static func _line_of(text: String, index: int) -> int:
	return text.substr(0, index).count("\n") + 1


static func _normalize_rel(rel_path: String) -> String:
	return rel_path.replace("\\", "/").trim_prefix("/")


static func _mode_for_path(rel_path: String) -> String:
	var rel: String = _normalize_rel(rel_path)
	if rel == "godot/main.tscn" or rel == "project.godot":
		return "entry"
	if rel.begins_with("godot/scripts/readmodel/"):
		if rel.ends_with(READMODEL_BOOT_PATH_SUFFIX):
			return "readmodel_boot"
		return "readmodel_other"
	if rel.begins_with("godot/scripts/ui/"):
		return "ui"
	if rel.begins_with("godot/scenes/"):
		return "scene"
	return "other"


static func _is_save_store_default_dir(text: String, idx: int) -> bool:
	if not text.substr(idx, READMODEL_SAVE_STORE_ALLOWED.length()) == READMODEL_SAVE_STORE_ALLOWED:
		return false
	return not _is_ident_char_at(text, idx + READMODEL_SAVE_STORE_ALLOWED.length())


## boot_diagnostics 只为读取 SaveStore.DEFAULT_DIR 常量而绑定脚本别名；别名声明本身不算写入。
## 任何其他 SaveStore 用法（SaveStore.new / SaveStore.save_snapshot / 传给变量等）仍会命中。
static func _is_allowed_boot_save_store_alias(text: String, idx: int) -> bool:
	if idx < 6 or text.substr(idx - 6, 6) != "const ":
		return false
	var rest: String = text.substr(idx + READMODEL_SAVE_STORE.length())
	return rest.begins_with(" = preload(")


static func _is_allowed_boot_save_store_occurrence(text: String, idx: int) -> bool:
	return _is_save_store_default_dir(text, idx) or _is_allowed_boot_save_store_alias(text, idx)


## 扫描一段源码，返回违规命中：{token,line,group}。mode 依据相对路径判断。
static func scan_source_text(rel_path: String, source: String) -> Array:
	var mode: String = _mode_for_path(rel_path)
	var violations: Array = []
	if mode == "other":
		return violations
	var text: String = strip_gd_comments(source)
	# UI/场景/入口文件不得用字符串路径加载内核脚本。即使绕开类名 token，
	# load("res://godot/scripts/core/...") 也会在此命中。
	if mode == "ui" or mode == "scene" or mode == "entry":
		var core_path_needle: String = "godot/scripts/core/"
		var core_idx: int = text.find(core_path_needle)
		while core_idx != -1:
			violations.append({"token": "core_path_load", "line": _line_of(text, core_idx), "group": "kernel_class"})
			core_idx = text.find(core_path_needle, core_idx + core_path_needle.length())
	for group_def in STATIC_TOKEN_GROUPS:
		var group_name: String = str(group_def["group"])
		for token_value in group_def["tokens"]:
			var token: String = str(token_value)
			if group_name == "kernel_class":
				if mode == "readmodel_boot":
					if READMODEL_BOOT_ALLOWED_CLASSES.has(token) or READMODEL_OTHER_ALLOWED_CLASSES.has(token):
						continue
					if token == READMODEL_SAVE_STORE:
						# 仅允许 SaveStore.DEFAULT_DIR；裸 SaveStore / SaveStore.save_snapshot 仍算违规。
						for idx in _collect_token_hits(text, token):
							if _is_allowed_boot_save_store_occurrence(text, int(idx)):
								continue
							violations.append({"token": token, "line": _line_of(text, int(idx)), "group": group_name})
						continue
				elif mode == "readmodel_other":
					if READMODEL_OTHER_ALLOWED_CLASSES.has(token):
						continue
			for idx in _collect_token_hits(text, token):
				violations.append({"token": token, "line": _line_of(text, int(idx)), "group": group_name})
	if mode == "readmodel_boot" or mode == "readmodel_other":
		for token in READMODEL_ONLY_WRITE_TOKENS:
			for idx in _collect_token_hits(text, token):
				violations.append({"token": token, "line": _line_of(text, int(idx)), "group": "rule_write"})
	violations.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a["line"]) == int(b["line"]):
			return str(a["token"]) < str(b["token"])
		return int(a["line"]) < int(b["line"])
	)
	return violations


static func _derive_rel_from_abs(abs_path: String) -> String:
	var normalized: String = abs_path.replace("\\", "/")
	for marker in ["godot/scripts/", "godot/scenes/"]:
		var pos: int = normalized.find(marker)
		if pos != -1:
			return normalized.substr(pos)
	if normalized.ends_with("/godot/main.tscn"):
		return "godot/main.tscn"
	if normalized.ends_with("/project.godot"):
		return "project.godot"
	return ""


static func scan_source_file(abs_path: String) -> Array:
	if not FileAccess.file_exists(abs_path):
		return [{"token": "<read_error>", "line": 0, "group": "io"}]
	var rel: String = _derive_rel_from_abs(abs_path)
	if rel.is_empty():
		return [{"token": "<unmapped_path>", "line": 0, "group": "io"}]
	if _mode_for_path(rel) == "other":
		return [{"token": "<unmapped_path>", "line": 0, "group": "io"}]
	var file: FileAccess = FileAccess.open(abs_path, FileAccess.READ)
	if file == null:
		return [{"token": "<read_error>", "line": 0, "group": "io"}]
	var source: String = file.get_as_text()
	file.close()
	return scan_source_text(rel, source)


static func _collect_exemptions_for_readmodel(rel_path: String, source: String) -> Dictionary:
	var mode: String = _mode_for_path(rel_path)
	if mode != "readmodel_boot" and mode != "readmodel_other":
		return {}
	var text: String = strip_gd_comments(source)
	var allowed_tokens: Array = READMODEL_BOOT_ALLOWED_CLASSES.duplicate()
	for extra in READMODEL_OTHER_ALLOWED_CLASSES:
		if not allowed_tokens.has(extra):
			allowed_tokens.append(extra)
	var hits: Array = []
	for token_value in allowed_tokens:
		var token: String = str(token_value)
		if mode == "readmodel_other" and not READMODEL_OTHER_ALLOWED_CLASSES.has(token):
			continue
		for idx in _collect_token_hits(text, token):
			hits.append({"token": token, "line": _line_of(text, int(idx)), "group": "kernel_class"})
	# boot_diagnostics 里的 SaveStore 只允许 DEFAULT_DIR 常量用法。
	if mode == "readmodel_boot":
		for idx in _collect_token_hits(text, READMODEL_SAVE_STORE):
			if _is_save_store_default_dir(text, int(idx)):
				hits.append({"token": READMODEL_SAVE_STORE_ALLOWED, "line": _line_of(text, int(idx)), "group": "kernel_class"})
	if hits.is_empty():
		return {}
	hits.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a["line"]) == int(b["line"]):
			return str(a["token"]) < str(b["token"])
		return int(a["line"]) < int(b["line"])
	)
	var names: Array = []
	for hit in hits:
		if not names.has(str(hit["token"])):
			names.append(str(hit["token"]))
	return {"file": _normalize_rel(rel_path), "allowed": names, "hits": hits}


static func _list_files_recursive(abs_dir: String, extensions: Array) -> Array:
	var result: Array = []
	if not DirAccess.dir_exists_absolute(abs_dir):
		return result
	_collect_files_recursive(abs_dir, extensions, result)
	result.sort()
	return result


static func _collect_files_recursive(abs_dir: String, extensions: Array, result: Array) -> void:
	var d: DirAccess = DirAccess.open(abs_dir)
	if d == null:
		return
	d.list_dir_begin()
	var name: String = d.get_next()
	while name != "":
		if name != "." and name != "..":
			var full: String = abs_dir.path_join(name).replace("\\", "/")
			if d.current_is_dir():
				_collect_files_recursive(full, extensions, result)
			else:
				if extensions.is_empty() or extensions.has(full.get_extension().to_lower()):
					result.append(full)
		name = d.get_next()
	d.list_dir_end()


## 全仓只读红线扫描：UI 脚本/场景、readmodel 脚本；只读文件、不写任何东西。
static func scan_project(project_root: String = "") -> Dictionary:
	var root_abs: String = project_root
	if root_abs.is_empty():
		root_abs = ProjectSettings.globalize_path("res://")
	elif root_abs.begins_with("res://"):
		root_abs = ProjectSettings.globalize_path(root_abs)
	root_abs = root_abs.replace("\\", "/").rstrip("/")
	var ui_paths: Array = _list_files_recursive(root_abs + "/godot/scripts/ui", ["gd"])
	var scene_paths: Array = _list_files_recursive(root_abs + "/godot/scenes", ["gd", "tscn"])
	var readmodel_paths: Array = _list_files_recursive(root_abs + "/godot/scripts/readmodel", ["gd"])
	var entry_candidates: Array = [root_abs + "/godot/main.tscn", root_abs + "/project.godot"]
	var entry_paths: Array = []
	for candidate_value in entry_candidates:
		var candidate: String = str(candidate_value)
		if FileAccess.file_exists(candidate):
			entry_paths.append(candidate)
	var all_paths: Array = []
	all_paths.append_array(ui_paths)
	all_paths.append_array(scene_paths)
	all_paths.append_array(readmodel_paths)
	all_paths.append_array(entry_paths)
	var violations: Array = []
	var exemptions: Array = []
	var read_error_count: int = 0
	for path_value in all_paths:
		var path: String = str(path_value)
		var rel: String = path.substr(root_abs.length() + 1)
		var file: FileAccess = FileAccess.open(path, FileAccess.READ)
		if file == null:
			read_error_count += 1
			violations.append({"file": rel, "token": "<read_error>", "line": 1, "group": "io"})
			continue
		var source: String = file.get_as_text()
		file.close()
		var hits: Array = scan_source_text(rel, source)
		for hit in hits:
			var entry: Dictionary = (hit as Dictionary).duplicate(true)
			entry["file"] = rel
			violations.append(entry)
		var ex: Dictionary = _collect_exemptions_for_readmodel(rel, source)
		if not ex.is_empty():
			exemptions.append(ex)
	var baseline_ok: bool = not ui_paths.is_empty() and not scene_paths.is_empty() and not readmodel_paths.is_empty() and entry_paths.size() == entry_candidates.size()
	return {
		"ok": violations.is_empty() and baseline_ok,
		"baseline_ok": baseline_ok,
		"files_scanned": all_paths.size(),
		"ui_files": ui_paths.size(),
		"scene_files": scene_paths.size(),
		"readmodel_files": readmodel_paths.size(),
		"entry_files": entry_paths.size(),
		"violations": violations,
		"exemptions": exemptions,
	}


# ------------------------------------------------------------------ 哈希与快照

static func sha256_file(abs_path: String) -> String:
	var file: FileAccess = FileAccess.open(abs_path, FileAccess.READ)
	if file == null:
		return ""
	var ctx: HashingContext = HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	while not file.eof_reached():
		var chunk: PackedByteArray = file.get_buffer(65536)
		if chunk.size() > 0:
			ctx.update(chunk)
	file.close()
	return ctx.finish().hex_encode()


static func hash_paths(abs_paths: Array) -> Dictionary:
	var out: Dictionary = {}
	for p in abs_paths:
		out[str(p)] = sha256_file(str(p))
	return out


static func _file_size_bytes(abs_path: String) -> int:
	var file: FileAccess = FileAccess.open(abs_path, FileAccess.READ)
	if file == null:
		return -1
	var length_value: int = file.get_length()
	file.close()
	return length_value


static func _collect_snapshot_files(root_abs: String, current_dir: String, out: Array) -> void:
	var d: DirAccess = DirAccess.open(current_dir)
	if d == null:
		return
	d.list_dir_begin()
	var name: String = d.get_next()
	while name != "":
		if name != "." and name != "..":
			var full: String = current_dir.path_join(name).replace("\\", "/")
			if d.current_is_dir():
				_collect_snapshot_files(root_abs, full, out)
			else:
				var rel: String = full.substr(root_abs.length() + 1)
				out.append({"path": rel, "size": _file_size_bytes(full), "sha256": sha256_file(full)})
		name = d.get_next()
	d.list_dir_end()


static func snapshot_dir(abs_dir: String) -> Dictionary:
	if abs_dir.is_empty():
		return {"exists": false, "files": []}
	var root_abs: String = abs_dir.replace("\\", "/").rstrip("/")
	if not DirAccess.dir_exists_absolute(root_abs):
		return {"exists": false, "files": []}
	var files: Array = []
	_collect_snapshot_files(root_abs, root_abs, files)
	files.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return str(a["path"]) < str(b["path"])
	)
	return {"exists": true, "files": files}


static func _deep_equal(a: Variant, b: Variant) -> bool:
	if typeof(a) != typeof(b):
		return false
	if a is Dictionary:
		var da: Dictionary = a as Dictionary
		var db: Dictionary = b as Dictionary
		if da.size() != db.size():
			return false
		for key in da.keys():
			if not db.has(key):
				return false
			if not _deep_equal(da[key], db[key]):
				return false
		return true
	if a is Array:
		var aa: Array = a as Array
		var ab: Array = b as Array
		if aa.size() != ab.size():
			return false
		for i in range(aa.size()):
			if not _deep_equal(aa[i], ab[i]):
				return false
		return true
	return a == b


static func snapshots_equal(a: Dictionary, b: Dictionary) -> bool:
	return _deep_equal(a, b)


static func file_exists(abs_path: String) -> bool:
	return FileAccess.file_exists(abs_path)
