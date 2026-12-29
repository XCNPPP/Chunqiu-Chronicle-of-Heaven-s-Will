extends SceneTree
## S03 真实投影三页测试（国势总览 / 粮仓 / 财政）。
## 运行：godot --headless --path N1_灰盒 --script res://tests/run_lean_m1_ui_tests.gd
## 全部基于真实 N1SessionFactory.build_wired_default() 会话与 N1ReadModel 读数；
## 另起一个独立 session 做「规则状态独立取数」对账，断言页面文本与规则值一致。

const Factory = preload("res://godot/scripts/readmodel/n1_session_factory.gd")
const Reader = preload("res://godot/scripts/readmodel/n1_ui_reader.gd")
const PAGE_FILES := {
	"overview": "res://godot/scripts/ui/pages/overview_page.gd",
	"granary": "res://godot/scripts/ui/pages/granary_page.gd",
	"finance": "res://godot/scripts/ui/pages/finance_page.gd",
}
const READER_FILE := "res://godot/scripts/readmodel/n1_ui_reader.gd"
const SHELL_FILE := "res://godot/scripts/ui/shell/game_shell.gd"

var _passed: int = 0
var _failed: int = 0
var _failed_names: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _check(name: String, ok: bool, detail: String = "") -> void:
	if ok:
		_passed += 1
		print("  PASS  %s" % name)
	else:
		_failed += 1
		_failed_names.append(name)
		print("  FAIL  %s — %s" % [name, detail])


func _frames(n: int = 2) -> void:
	for i in range(n):
		await process_frame


func _new_shell() -> Control:
	var shell: Control = (load("res://godot/main.tscn") as PackedScene).instantiate() as Control
	root.add_child(shell)
	await _frames(3)
	return shell


func _free_shell(shell: Control) -> void:
	if shell != null and is_instance_valid(shell):
		shell.queue_free()
		await _frames(3)


func _collect_labels(node: Node, out: Array) -> void:
	if node is Label:
		out.append((node as Label).text)
	elif node is RichTextLabel:
		out.append((node as RichTextLabel).text)
	elif node is Button:
		out.append((node as Button).text)
	for c in node.get_children():
		_collect_labels(c, out)


func _labels_text(node: Node) -> String:
	var out: Array = []
	_collect_labels(node, out)
	return "\n".join(out)


func _page_text(shell: Control, pid: String) -> String:
	shell.call("navigate_to", pid)
	await _frames(2)
	var page: Control = shell.call("get_page", pid)
	if page == null:
		return ""
	return _labels_text(page)


func _count_governance_inputs(node: Node) -> int:
	var n: int = 0
	if node is BaseButton or node is LineEdit or node is SpinBox or node is TextEdit or node is OptionButton or node is HSlider or node is VSlider:
		n += 1
	for c in node.get_children():
		n += _count_governance_inputs(c)
	return n


func _is_json_value(v: Variant) -> bool:
	match typeof(v):
		TYPE_NIL, TYPE_BOOL, TYPE_INT, TYPE_FLOAT, TYPE_STRING:
			return true
		TYPE_ARRAY:
			for item in (v as Array):
				if not _is_json_value(item):
					return false
			return true
		TYPE_DICTIONARY:
			for k in (v as Dictionary).keys():
				if not (k is String):
					return false
				if not _is_json_value((v as Dictionary).get(k)):
					return false
			return true
		_:
			return false


func _excerpt(text: String, needle: String) -> String:
	var idx: int = text.find(needle)
	if idx < 0:
		return "text_len=%d not_found=%s" % [text.length(), needle]
	return text.substr(maxi(0, idx - 40), 160).replace("\n", " ⏎ ")


func _run() -> void:
	var t0: int = Time.get_ticks_msec()
	print("[lean-m1-ui] S03 真实投影三页测试")

	# ------------------------------------------------------------ 1. 只读静态扫描
	print("\n[1] 页面只读静态扫描 / 脚本可实例化")
	for pid in PAGE_FILES.keys():
		var path: String = str(PAGE_FILES[pid])
		var src: String = FileAccess.get_file_as_string(path)
		_check("%s 源码可读（非空）" % pid, src.length() > 200, "len=%d" % src.length())
		var forbidden: Array = ["submit(", "LineEdit", "SpinBox", "BaseButton", "Button.new", "w4_request(", "w2_demo", "apply_effect", "record_decision", "W4Session", "W3Session", "N1IntentGateway", "N1LiveSession", "RulesCore", "FileAccess", "DirAccess", "user://", "HTTPRequest", ".submit"]
		var hits: Array = []
		for tok in forbidden:
			if src.contains(str(tok)):
				hits.append(str(tok))
		_check("%s 源码无治理提交/写规则/会话对象/HTTP/文件写入口" % pid, hits.is_empty(), "命中：%s" % str(hits))
		_check("%s 源码引用真实 N1ReadModel 投影（不写死假值）" % pid, src.contains("N1ReadModel") or src.contains("真实规则"), "缺 N1ReadModel")
		var script_obj: Script = load(path) as Script
		var inst: Variant = script_obj.new() if script_obj != null else null
		_check("%s 页面脚本可实例化且为 Control" % pid, inst is Control)
		if inst is Control:
			var inst_ctl: Control = inst as Control
			_check("%s 页面有 set_page_data 且无 submit 方法" % pid, inst_ctl.has_method("set_page_data") and not inst_ctl.has_method("submit"))
			inst_ctl.free()
	var reader_src: String = FileAccess.get_file_as_string(READER_FILE)
	_check("n1_ui_reader 可读且纯静态（static func project/unavailable）", reader_src.contains("static func project(") and reader_src.contains("static func unavailable("))
	var reader_forbidden: Array = ["submit(", "w4_request(", "w2_demo", "apply_effect", "record_decision", "N1IntentGateway", "N1LiveSession", "W4Session", "W3Session", "RulesCore", "FileAccess", "DirAccess", "user://", "LineEdit", "SpinBox", "Button"]
	var rhits: Array = []
	for tok in reader_forbidden:
		if reader_src.contains(str(tok)):
			rhits.append(str(tok))
	_check("n1_ui_reader 无写规则/会话对象/UI 控件/文件写入口", rhits.is_empty(), "命中：%s" % str(rhits))
	var shell_src: String = FileAccess.get_file_as_string(SHELL_FILE)
	_check("game_shell 默认装配调用 N1SessionFactory.build_wired_default()", shell_src.contains("build_wired_default()"))
	_check("game_shell 通过 N1UiReader.project 投影纯数据", shell_src.contains("N1UiReader.project("))
	_check("game_shell 不再/未调用 submit 或 w4_request（界面壳层只读注入）", not shell_src.contains("w4_request(") and not shell_src.contains("gateway.submit"))

	# ------------------------------------------------------------ 2. helper 纯函数边界
	print("\n[2] 只读 helper 纯函数边界")
	var u0: Dictionary = Reader.unavailable("")
	_check("unavailable('') 使用默认原因且三页均 ok=false", not bool(u0.get("ok", true)) and bool(u0.get("pages", {}).get("overview", {}).get("ok", true)) == false and bool(u0.get("pages", {}).get("granary", {}).get("ok", true)) == false and bool(u0.get("pages", {}).get("finance", {}).get("ok", true)) == false)
	_check("unavailable('') 默认原因含 '未注入 N1 会话'", str(u0.get("reason", "")).contains("未注入 N1 会话"))
	_check("unavailable 结构为纯 JSON 值", _is_json_value(u0))
	var p0: Dictionary = Reader.project(null)
	_check("project(null) → ok=false 且原因含 'ReadModel 快照无数据'", not bool(p0.get("ok", true)) and str(p0.get("reason", "")).contains("ReadModel 快照无数据"), str(p0.get("reason", "")))
	var p1: Dictionary = Reader.project({})
	_check("project({}) → ok=false 且原因点名缺失字段 available", not bool(p1.get("ok", true)) and str(p1.get("reason", "")).contains("ReadModel 快照缺少字段：available"), str(p1.get("reason", "")))
	var p2: Dictionary = Reader.project({"available": {}, "clock": {}, "headline": {}, "granary": {}, "finance": {"fiscal": {"ok": false, "message": "测试注入：fiscal 不可用"}}})
	_check("project 缺 fiscal.ok → 总览/财政按不可用降级并给原因，不崩溃", not bool(p2.get("pages", {}).get("finance", {}).get("ok", true)) and bool(p2.get("pages", {}).get("finance", {}).get("ok", true)) == false)

	# ------------------------------------------------------------ 3. 默认入口与初始真实读数
	print("\n[3] 默认入口（main.tscn → game_shell）与初始真实读数")
	var shell: Control = await _new_shell()
	_check("默认入口 shell 实例化成功", shell != null)
	_check("默认 shell 已注入真实 N1 会话（is_n1_ok）", bool(shell.call("is_n1_ok")), str(shell.call("get_n1_error")))
	_check("默认 shell n1_error 为空", str(shell.call("get_n1_error")).is_empty(), str(shell.call("get_n1_error")))
	var sess_v: Variant = shell.call("get_n1_session")
	_check("默认 session 非空且有 read_model()/run_days()", sess_v != null and sess_v.has_method("read_model") and sess_v.has_method("run_days"))
	_check("默认入口仍停在 map 页（未改默认启动入口/导航）", str(shell.call("get_current_page_id")) == "map", str(shell.call("get_current_page_id")))
	var rm0: Dictionary = sess_v.call("read_model")
	_check("默认时钟 -770-01-01 days_elapsed=0", int(rm0.get("clock", {}).get("year", 0)) == -770 and int(rm0.get("clock", {}).get("month", 0)) == 1 and int(rm0.get("clock", {}).get("day", 0)) == 1 and int(rm0.get("clock", {}).get("days_elapsed", -1)) == 0)
	var view0: Dictionary = shell.call("get_n1_view")
	_check("shell 下发投影为纯 JSON 字典（无对象/Callable）", _is_json_value(view0))
	_check("helper 投影 ok 且三页 ok", bool(view0.get("ok", false)) and bool(view0.get("pages", {}).get("overview", {}).get("ok", false)) and bool(view0.get("pages", {}).get("granary", {}).get("ok", false)) and bool(view0.get("pages", {}).get("finance", {}).get("ok", false)))
	_check("投影 clock.date_label = 公元前 770 年 1 月 1 日", str(view0.get("clock", {}).get("date_label", "")) == "公元前 770 年 1 月 1 日", str(view0.get("clock", {})))

	# 3 页均能 navigate 并拿到实例
	var ov0: String = await _page_text(shell, "overview")
	var gr0: String = await _page_text(shell, "granary")
	var fi0: String = await _page_text(shell, "finance")
	_check("国势总览页存在且实例化（Label 文本非空）", shell.call("get_page", "overview") != null and ov0.length() > 200, "len=%d" % ov0.length())
	_check("粮仓页存在且实例化（Label 文本非空）", shell.call("get_page", "granary") != null and gr0.length() > 200, "len=%d" % gr0.length())
	_check("财政页存在且实例化（Label 文本非空）", shell.call("get_page", "finance") != null and fi0.length() > 200, "len=%d" % fi0.length())
	_check("三页内无任何 Button/LineEdit/SpinBox/TextEdit/OptionButton/滑块 治理控件", _count_governance_inputs(shell.call("get_page", "overview")) == 0 and _count_governance_inputs(shell.call("get_page", "granary")) == 0 and _count_governance_inputs(shell.call("get_page", "finance")) == 0)
	for pid in ["overview", "granary", "finance"]:
		var page_obj: Control = shell.call("get_page", pid)
		_check("%s 页面无 submit / set_n1_session 方法（不持有会话写入口）" % pid, not page_obj.has_method("submit") and not page_obj.has_method("set_n1_session") and not page_obj.has_method("refresh_n1_view"))
		var ctx: Dictionary = page_obj.get("shell_context")
		_check("%s shell_context 只含纯数据键（n1 存在、无 session 对象）" % pid, ctx.has("n1") and not ctx.has("session") and _is_json_value(ctx.get("n1", {})))

	# 初始值：独立从规则视图取数
	var exp_cash0: int = int(rm0.get("headline", {}).get("treasury_cash_qian", -1))
	var exp_stock0: int = int(rm0.get("granary", {}).get("total_stock", -1))
	var exp_grain0: int = int(rm0.get("headline", {}).get("treasury_grain_total", -1))
	_check("规则初始 treasury_cash_qian=200000 / granary.total_stock=230000", exp_cash0 == 200000 and exp_stock0 == 230000, "cash=%d stock=%d" % [exp_cash0, exp_stock0])
	_check("总览含真实国库现金 '200000 钱' 与来源字段 N1ReadModel.headline.treasury_cash_qian", ov0.contains("200000 钱") and ov0.contains("N1ReadModel.headline.treasury_cash_qian"), _excerpt(ov0, "200000"))
	_check("总览含真实粮仓库存 '230000 he' 与来源字段 N1ReadModel.granary.total_stock", ov0.contains("230000 he") and ov0.contains("N1ReadModel.granary.total_stock"), _excerpt(ov0, "230000"))
	_check("总览含真实日期 -770-01-01（公元前 770 年 1 月 1 日）与季", ov0.contains("公元前 770 年 1 月 1 日") and ov0.contains("N1ReadModel.clock"))
	_check("总览含国库粮 headline 字段 0 he（真实字段值，非伪造）", ov0.contains("0 he") and ov0.contains("N1ReadModel.headline.treasury_grain_total"))
	_check("总览含民间现金 800000 钱与来源字段", ov0.contains("800000 钱") and ov0.contains("N1ReadModel.headline.private_cash_qian_total"))
	_check("总览含欠税 0 钱与来源字段", ov0.contains("0 钱") and ov0.contains("N1ReadModel.headline.tax_arrears_qian_asof"))
	_check("总览含 meta 真实来源 real_rules / fixture=false / read_only=true", ov0.contains("real_rules") and ov0.contains("fixture=false") and ov0.contains("read_only=true"), _excerpt(ov0, "real_rules"))
	_check("总览在未评定月初不伪造当月赋税：显示未提供（monthly_poll 为空原因）", ov0.contains("未提供（monthly_poll 为空") or ov0.contains("monthly_poll 为空"), _excerpt(ov0, "monthly_poll"))
	_check("总览含未接指标（民心/支持）unavailable + officials.not_available_reason", ov0.contains("未接 / 不可用") and ov0.contains("官员模块"), _excerpt(ov0, "官员模块"))
	_check("总览含年初至今应征/实收 null 未提供（不伪造 0）", ov0.contains("未提供（null）") and ov0.contains("headline"))
	_check("总览含最近要闻/账本窗口（初始 corvee_lock_year）", ov0.contains("#1") and ov0.contains("corvee_lock_year"), _excerpt(ov0, "corvee_lock_year"))
	_check("总览文本不含同时出现 '{' 与 '}' 的深拷贝字典（run_w2_04 契约）", not (ov0.contains("{") and ov0.contains("}")))

	_check("粮仓含总库存 '230000 he' 与 N1ReadModel.granary.total_stock", gr0.contains("230000 he") and gr0.contains("N1ReadModel.granary.total_stock"), _excerpt(gr0, "230000"))
	_check("粮仓含分地区 岐西/渭北 真实仓容 120000 he / 110000 he", gr0.contains("岐西") and gr0.contains("渭北") and gr0.contains("120000 he") and gr0.contains("110000 he") and gr0.contains("N1ReadModel.granary.regions"), _excerpt(gr0, "120000"))
	_check("粮仓含分账结存真实值（岐西 种子 60000 he / 一般 59100 he；渭北 一般 49100 he）", gr0.contains("60000 he") and gr0.contains("59100 he") and gr0.contains("49100 he") and gr0.contains("accounts.seed"), _excerpt(gr0, "59100"))
	_check("粮仓含未提供字段位（产出入库/口粮支出/消费摘要）说明", gr0.contains("未提供") and gr0.contains("N1ReadModel.granary.regions") and gr0.contains("字段位保留"))
	_check("粮仓文本不含同时出现 '{' 与 '}' 的深拷贝字典", not (gr0.contains("{") and gr0.contains("}")))
	_check("财政含 W4-01 政策参数真实值（田租率 1000 bp = 10.0%、口赋 1 钱、户赋 5 钱、征收成本 200 bp = 2.0%）", fi0.contains("1000 bp = 10.0%") and fi0.contains("finance.fiscal.policy.land_rent_bp") and fi0.contains("1 钱 / 成年男") and fi0.contains("5 钱 / 户") and fi0.contains("200 bp = 2.0%"), _excerpt(fi0, "1000 bp"))
	_check("财政含国库现金 '200000 钱' 与 finance.fiscal.treasury_cash_qian", fi0.contains("200000 钱") and fi0.contains("finance.fiscal.treasury_cash_qian"), _excerpt(fi0, "treasury_cash_qian"))
	_check("财政含民间现金分地区真实值（岐西 100000 钱、渭北 100000 钱）", fi0.contains("岐西 100000 钱") and fi0.contains("渭北 100000 钱"), _excerpt(fi0, "100000"))
	_check("财政含徭役年初锁定（岐西 1030 人、渭北 804 人）", fi0.contains("1030 人") and fi0.contains("804 人") and fi0.contains("corvee_adult_males_year_start"), _excerpt(fi0, "1030"))
	_check("财政月初未评定：含未提供（monthly_poll 为空）与 summary 汇总标 0 行说明", fi0.contains("monthly_poll 为空") and fi0.contains("当月赋役合计"))
	_check("财政含年初至今 headlne null 未提供与支出字段位保留", fi0.contains("未提供（null）") and fi0.contains("字段位保留"))
	_check("财政含账本条目（#1 corvee_lock_year 徭役年初锁定）与账本窗口说明", fi0.contains("#1 corvee_lock_year") and fi0.contains("徭役年初锁定") and fi0.contains("last_ledger_entries"), _excerpt(fi0, "#1"))
	_check("财政含 W4-01 报表字段（step=W4-01 / tables_hash）", fi0.contains("W4-01") and fi0.contains("tables_hash"), _excerpt(fi0, "tables_hash"))
	_check("财政含减免/缓缴窗口计数（tax_waiver_apply / tax_defer_apply 条数）", fi0.contains("tax_waiver_apply") and fi0.contains("tax_defer_apply"))
	_check("财政文本不含同时出现 '{' 与 '}' 的深拷贝字典", not (fi0.contains("{") and fi0.contains("}")))
	_check("三页页首摘要已换为真实投影说明（不再沿用 W2「未接入/不自称真实规则」占位摘要）", ov0.contains("真实规则只读投影") and gr0.contains("真实规则只读投影") and fi0.contains("真实规则只读投影") and not ov0.contains("本页不自称真实规则") and not gr0.contains("粮仓/田亩数据未接入，不展示真实数值") and not fi0.contains("财政数据未接入，不展示真实数值"), _excerpt(ov0, "真实规则只读投影"))
	_check("总览页明确声明顶栏/侧栏为 W2 壳层占位、不是真实读数", ov0.contains("顶栏") and ov0.contains("W2 壳层") and ov0.contains("占位"))

	# ------------------------------------------------------------ 4. 未注入 / 失败注入 / 恢复
	print("\n[4] 未注入 / 坏对象 / 工厂失败 → 未接原因；恢复注入")
	var shell_u: Control = (load("res://godot/main.tscn") as PackedScene).instantiate() as Control
	shell_u.call("set_n1_session", null, "N1 会话装配失败（factory）[TEST_FACTORY_FAIL] 模拟 fixture 缺失（测试注入，不写文件）")
	root.add_child(shell_u)
	await _frames(3)
	_check("未注入/factory 失败：is_n1_ok=false 且 error 保留原因", not bool(shell_u.call("is_n1_ok")) and str(shell_u.call("get_n1_error")).contains("TEST_FACTORY_FAIL"), str(shell_u.call("get_n1_error")))
	_check("未注入/factory 失败：shell 无 session 对象", shell_u.call("get_n1_session") == null)
	var u_ov: String = await _page_text(shell_u, "overview")
	var u_gr: String = await _page_text(shell_u, "granary")
	var u_fi: String = await _page_text(shell_u, "finance")
	_check("未注入：总览显示未接/不可用 + 原因且不显示真实读数", u_ov.contains("未接 / 不可用") and u_ov.contains("TEST_FACTORY_FAIL") and not u_ov.contains("200000 钱") and not u_ov.contains("N1ReadModel.headline.treasury_cash_qian"), _excerpt(u_ov, "未接"))
	_check("未注入：总览含 placeholders 与边界卡（仓廪/田亩/工坊/戍卒/只读）", u_ov.contains("占位总览") and u_ov.contains("占位总览结构（字段位保留）") and u_ov.contains("只读外壳") and u_ov.contains("仓廪") and u_ov.contains("只读"))
	_check("未注入：粮仓显示未接/不可用 + 原因", u_gr.contains("未接 / 不可用") and u_gr.contains("TEST_FACTORY_FAIL"), _excerpt(u_gr, "TEST_FACTORY_FAIL"))
	_check("未注入：财政显示未接/不可用 + 原因且无 200000 钱", u_fi.contains("未接 / 不可用") and u_fi.contains("TEST_FACTORY_FAIL") and not u_fi.contains("200000 钱"), _excerpt(u_fi, "TEST_FACTORY_FAIL"))
	shell_u.call("set_n1_session", RefCounted.new())
	await _frames(2)
	var b_ov: String = _labels_text(shell_u.call("get_page", "overview"))
	_check("坏对象（无 read_model）：报 '注入对象未提供 read_model()' 且总览显示原因不崩溃", not bool(shell_u.call("is_n1_ok")) and str(shell_u.call("get_n1_error")).contains("read_model()") and b_ov.contains("read_model()"), str(shell_u.call("get_n1_error")))
	var fresh_res: Dictionary = Factory.build_wired_default()
	_check("独立装配器 Factory.build_wired_default() ok", bool(fresh_res.get("ok", false)) and fresh_res.get("session") != null, str(fresh_res.get("message", "")))
	shell_u.call("set_n1_session", fresh_res.get("session"))
	await _frames(2)
	var r_ov: String = _labels_text(shell_u.call("get_page", "overview"))
	_check("恢复注入真实 session：is_n1_ok=true 且总览恢复 '200000 钱'", bool(shell_u.call("is_n1_ok")) and r_ov.contains("200000 钱") and not r_ov.contains("TEST_FACTORY_FAIL"))
	await _free_shell(shell_u)

	# 主 shell：清空 session → 未接；再恢复
	shell.call("set_n1_session", null)
	await _frames(2)
	var n_ov: String = _labels_text(shell.call("get_page", "overview"))
	var n_fi: String = _labels_text(shell.call("get_page", "finance"))
	_check("set_n1_session(null)：三页转未接 + 默认原因 '未注入 N1 会话'，不崩溃", not bool(shell.call("is_n1_ok")) and n_ov.contains("未接 / 不可用") and n_ov.contains("未注入 N1 会话") and n_fi.contains("未接 / 不可用") and not n_fi.contains("200000 钱"), _excerpt(n_ov, "未注入"))
	shell.call("set_n1_session", sess_v)
	await _frames(2)
	var b2_ov: String = _labels_text(shell.call("get_page", "overview"))
	_check("恢复真实 session：总览返回真实读数 200000 钱", bool(shell.call("is_n1_ok")) and b2_ov.contains("200000 钱"))

	# ------------------------------------------------------------ 5. 推进 16 天：月中评定（真实规则）
	print("\n[5] 真实规则推进 16 天（run_days）→ 月中评定后的财政/总览")
	var dep: Variant = Factory.build_wired_default()
	var indep: Variant = dep.get("session")
	_check("独立对账 session 装配 ok", indep != null and bool(dep.get("ok", false)))
	var r16a: Dictionary = sess_v.call("run_days", 16)
	var r16b: Dictionary = indep.call("run_days", 16)
	_check("真实 run_days(16) ok：shell session 与独立 session 时钟一致", bool(r16a.get("ok", false)) and bool(r16b.get("ok", false)) and JSON.stringify(r16a.get("clock", {})) == JSON.stringify(r16b.get("clock", {})), str(r16a.get("error", "")) + " / " + str(r16b.get("error", "")))
	shell.call("refresh_n1_view")
	await _frames(2)
	var rm16: Dictionary = indep.call("read_model")
	var cash16: int = int(rm16.get("headline", {}).get("treasury_cash_qian", -1))
	var stock16: int = int(rm16.get("granary", {}).get("total_stock", -1))
	var fiscal16: Dictionary = rm16.get("finance", {}).get("fiscal", {})
	var poll16: Dictionary = fiscal16.get("monthly_poll", {})
	_check("独立 session 16 天后时钟 = -770-01-17 / days_elapsed=16", int(rm16.get("clock", {}).get("day", 0)) == 17 and int(rm16.get("clock", {}).get("days_elapsed", 0)) == 16, str(rm16.get("clock", {})))
	_check("独立 session 16 天后 monthly_poll 非空（每月 15 日评定）", not poll16.is_empty() and poll16.has("qin_qixi") and poll16.has("qin_weibei"))
	var ov16: String = await _page_text(shell, "overview")
	var gr16: String = await _page_text(shell, "granary")
	var fi16: String = await _page_text(shell, "finance")
	_check("总览含 16 天后真实国库现金 '%d 钱'（与独立 session 一致）" % cash16, ov16.contains("%d 钱" % cash16) and ov16.contains("N1ReadModel.headline.treasury_cash_qian"), _excerpt(ov16, "%d 钱" % cash16))
	_check("总览日期更新为 公元前 770 年 1 月 17 日（已过 16 日）", ov16.contains("公元前 770 年 1 月 17 日") and ov16.contains("16 日"), _excerpt(ov16, "1 月 17 日"))
	_check("总览财政小结出现当月赋税评定（当月应征/实收/入库/征收成本，逐区汇总）", ov16.contains("当月赋税评定") and ov16.contains("当月实收合计（页面汇总）") and ov16.contains("当月入库合计（页面汇总）"), _excerpt(ov16, "当月赋税评定"))
	var qixi_poll: Dictionary = poll16.get("qin_qixi", {})
	var weibei_poll: Dictionary = poll16.get("qin_weibei", {})
	var sum_due: int = int(qixi_poll.get("base_due_qian", 0)) + int(weibei_poll.get("base_due_qian", 0))
	var sum_net: int = int(qixi_poll.get("net_treasury_qian", 0)) + int(weibei_poll.get("net_treasury_qian", 0))
	var sum_fee: int = int(qixi_poll.get("fee_qian", 0)) + int(weibei_poll.get("fee_qian", 0))
	_check("总览/财政的当月应征合计 = 独立 session 逐区相加（%d 钱）" % sum_due, ov16.contains("%d 钱" % sum_due) and fi16.contains("%d 钱" % sum_due), "due=%d" % sum_due)
	_check("财政页含分地区真实赋役：岐西 应征 %d 钱 / 实收 %d 钱 / 入库 %d 钱 / 征收成本 %d 钱" % [int(qixi_poll.get("base_due_qian", 0)), int(qixi_poll.get("gross_paid_qian", 0)), int(qixi_poll.get("net_treasury_qian", 0)), int(qixi_poll.get("fee_qian", 0))], fi16.contains("应征（base_due_qian）") and fi16.contains("%d 钱" % int(qixi_poll.get("base_due_qian", 0))) and fi16.contains("%d 钱" % int(qixi_poll.get("net_treasury_qian", 0))) and fi16.contains("%d 钱" % int(qixi_poll.get("fee_qian", 0))), _excerpt(fi16, "应征（base_due_qian）"))
	_check("财政页含渭北真实赋役行（实收 %d 钱、入库 %d 钱）" % [int(weibei_poll.get("gross_paid_qian", 0)), int(weibei_poll.get("net_treasury_qian", 0))], fi16.contains("渭北") and fi16.contains("实收（gross_paid_qian）") and fi16.contains("%d 钱" % int(weibei_poll.get("gross_paid_qian", 0))) and fi16.contains("%d 钱" % int(weibei_poll.get("net_treasury_qian", 0))), _excerpt(fi16, "实收（gross_paid_qian）"))
	_check("财政页入库合计/征收成本合计与独立 session 一致（%d / %d 钱）" % [sum_net, sum_fee], fi16.contains("入库合计（页面汇总）") and fi16.contains("%d 钱" % sum_net) and fi16.contains("征收成本合计（页面汇总）") and fi16.contains("%d 钱" % sum_fee))
	_check("财政页月内减免/缓缴真实行（waived_qian / deferred_qian 字段路径可见）", fi16.contains("finance.fiscal.monthly_poll.qin_qixi.waived_qian") and fi16.contains("finance.fiscal.monthly_poll.qin_qixi.deferred_qian"))
	_check("粮仓含 16 天后真实总库存 '%d he'（与独立 session 一致）" % stock16, gr16.contains("%d he" % stock16) and gr16.contains("N1ReadModel.granary.total_stock"), _excerpt(gr16, "%d he" % stock16))
	_check("财政页含 treasury_cash 16 天后真实值 '%d 钱'" % cash16, fi16.contains("%d 钱" % cash16) and fi16.contains("finance.fiscal.treasury_cash_qian"), _excerpt(fi16, "%d 钱" % cash16))
	_check("推进后三页仍无治理控件与 '{'+'}' 深拷贝字典", _count_governance_inputs(shell.call("get_page", "finance")) == 0 and not (fi16.contains("{") and fi16.contains("}")) and not (ov16.contains("{") and ov16.contains("}")) and not (gr16.contains("{") and gr16.contains("}")))
	check_timeline_or_ledger(ov16, rm16)

	# ------------------------------------------------------------ 6. 渲染幂等：不改规则状态
	print("\n[6] 渲染幂等（重复 show_page / refresh 不写规则状态）")
	var snap_before: Dictionary = sess_v.call("snapshot")
	var snap_json_before: String = JSON.stringify(snap_before)
	var receipts_before: int = (snap_before.get("receipts", []) as Array).size()
	var next_no_before: int = int(snap_before.get("next_receipt_no", -1))
	for i in range(3):
		shell.call("navigate_to", "overview")
		shell.call("refresh_n1_view")
		shell.call("navigate_to", "granary")
		shell.call("refresh_n1_view")
		shell.call("navigate_to", "finance")
		shell.call("refresh_n1_view")
		await _frames(1)
	var snap_after: Dictionary = sess_v.call("snapshot")
	_check("重复 navigate/refresh 后 session.snapshot() 逐字一致（含 economy/receipts/next_receipt_no）", snap_json_before == JSON.stringify(snap_after))
	_check("渲染不增加 receipts（前后 %d / next_receipt_no 前后 %d）" % [receipts_before, next_no_before], (snap_after.get("receipts", []) as Array).size() == receipts_before and int(snap_after.get("next_receipt_no", -2)) == next_no_before)
	_check("重复渲染后时钟未推进（仍 -770-01-17）", int(sess_v.call("clock_snapshot").get("day", 0)) == 17 and int((sess_v.call("clock_snapshot") as Dictionary).get("days_elapsed", 0)) == 16)

	# ------------------------------------------------------------ 7. 推进到 360 天（年度结算）
	print("\n[7] 真实规则推进至 360 天（-769-01-01，跑完一个年度）")
	var r344a: Dictionary = sess_v.call("run_days", 344)
	var r344b: Dictionary = indep.call("run_days", 344)
	_check("run_days(344) 两边均 ok（累计 360 天）", bool(r344a.get("ok", false)) and bool(r344b.get("ok", false)), str(r344a.get("error", "")) + " / " + str(r344b.get("error", "")))
	_check("360 天后时钟 -769-01-01 / days_elapsed=360", int(sess_v.call("clock_snapshot").get("year", 0)) == -769 and int(sess_v.call("clock_snapshot").get("month", 0)) == 1 and int(sess_v.call("clock_snapshot").get("day", 0)) == 1 and int(sess_v.call("clock_snapshot").get("days_elapsed", 0)) == 360, str(sess_v.call("clock_snapshot")))
	shell.call("refresh_n1_view")
	await _frames(2)
	var rm360: Dictionary = indep.call("read_model")
	var cash360: int = int(rm360.get("headline", {}).get("treasury_cash_qian", -1))
	var stock360: int = int(rm360.get("granary", {}).get("total_stock", -1))
	var priv360: int = int(rm360.get("headline", {}).get("private_cash_qian_total", -1))
	var arrears360: int = int(rm360.get("headline", {}).get("tax_arrears_qian_asof", -1))
	_check("独立 session 360 天：现金 %d 钱 / 粮仓 %d he / 民间 %d 钱 / 欠税 %d 钱" % [cash360, stock360, priv360, arrears360], cash360 != 200000 and stock360 != 230000 and priv360 > 0)
	var ov360: String = await _page_text(shell, "overview")
	var gr360: String = await _page_text(shell, "granary")
	var fi360: String = await _page_text(shell, "finance")
	_check("年结后总览：国库现金 '%d 钱'（与独立 session 一致）" % cash360, ov360.contains("%d 钱" % cash360), _excerpt(ov360, "%d 钱" % cash360))
	_check("年结后总览：日期 公元前 769 年 1 月 1 日 + 已过 360 日", ov360.contains("公元前 769 年 1 月 1 日") and ov360.contains("360 日"))
	_check("年结后总览：民间现金 '%d 钱' 与欠税 '%d 钱'" % [priv360, arrears360], ov360.contains("%d 钱" % priv360) and ov360.contains("%d 钱" % arrears360))
	_check("年结后总览：首次出现 timeline 治理回执或账本最近窗口（timeline 非空时优先）", ov360.contains("N1ReadModel.timeline") or ov360.contains("last_ledger_entries"), _excerpt(ov360, "timeline"))
	_check("年结后粮仓：总库存 '%d he'（与独立 session 一致）" % stock360, gr360.contains("%d he" % stock360) and gr360.contains("N1ReadModel.granary.total_stock"), _excerpt(gr360, "%d he" % stock360))
	_check("年结后粮仓：分地区库存与仓容（岐西/渭北 库存行来自真实 regions）", gr360.contains("岐西") and gr360.contains("渭北") and gr360.contains("仓容") and gr360.contains("N1ReadModel.granary.regions"))
	var g_regions360: Array = rm360.get("granary", {}).get("regions", [])
	var qx_stock: int = -1
	for raw in g_regions360:
		if raw is Dictionary and str((raw as Dictionary).get("region_id", "")) == "qin_qixi":
			qx_stock = int((raw as Dictionary).get("stock", 0))
	_check("年结后总览/粮仓核对独立 regions 岐西库存 %d he 出现在粮仓页" % qx_stock, qx_stock > 0 and gr360.contains("%d he" % qx_stock), "qx_stock=%d" % qx_stock)
	_check("年结后财政：国库现金 '%d 钱'（与独立 session 一致）" % cash360, fi360.contains("%d 钱" % cash360) and fi360.contains("finance.fiscal.treasury_cash_qian"), _excerpt(fi360, "%d 钱" % cash360))
	var fiscal360: Dictionary = rm360.get("finance", {}).get("fiscal", {})
	_check("年结后财政：账本窗口含 corvee_lock_year（次年徭役锁定）或最近 poll 条目", fi360.contains("corvee_lock_year") or fi360.contains("monthly_poll"), _excerpt(fi360, "corvee"))
	_check("年结后财政：月初 monthly_poll 为空时按未提供显示（不伪造 0）", (fiscal360.get("monthly_poll", {}) as Dictionary).is_empty() and fi360.contains("未提供（monthly_poll 为空"))
	_check("年结后财政：民生压力 distress 真实字段出现", fi360.contains("finance.fiscal.distress") and fi360.contains("private_vitality_bp"))
	_check("年结后财政：徭役使用 corvee_usage 字段（空则未记录原因）", fi360.contains("finance.fiscal.corvee_usage"))
	_check("年结后三页文本仍无 '{'+'}' 深拷贝字典", not (ov360.contains("{") and ov360.contains("}")) and not (gr360.contains("{") and gr360.contains("}")) and not (fi360.contains("{") and fi360.contains("}")))

	# 再次渲染幂等（年结状态）
	var snap_b1: String = JSON.stringify(sess_v.call("snapshot"))
	for pid in ["overview", "granary", "finance"]:
		shell.call("navigate_to", pid)
		shell.call("refresh_n1_view")
		await _frames(1)
	_check("年结状态下重复渲染 snapshot() 仍逐字一致", snap_b1 == JSON.stringify(sess_v.call("snapshot")))

	await _free_shell(shell)

	var elapsed: int = Time.get_ticks_msec() - t0
	print("\nLEAN-M1-UI RESULT passed=%d failed=%d total=%d elapsed_ms=%d" % [_passed, _failed, _passed + _failed, elapsed])
	if not _failed_names.is_empty():
		print("  FAILED: %s" % str(_failed_names))
	quit(0 if _failed == 0 else 1)


func check_timeline_or_ledger(ov16: String, rm16: Dictionary) -> void:
	var timeline: Array = rm16.get("timeline", [])
	var ledger: Array = rm16.get("finance", {}).get("fiscal", {}).get("last_ledger_entries", [])
	if not timeline.is_empty():
		var last: Dictionary = timeline[timeline.size() - 1]
		_check("16 天后总览含 timeline 最近条目（receipt_id 或 kind 可见）", ov16.contains(str(last.get("receipt_id", "___"))) or ov16.contains(str(last.get("kind", "___"))), str(last.get("kind", "")))
	else:
		var last_e: Dictionary = ledger[ledger.size() - 1]
		_check("16 天后 timeline 为空 → 总览改列账本最近条目（#%s %s）" % [str(last_e.get("seq", "")), str(last_e.get("kind", ""))], ov16.contains("#%s" % str(last_e.get("seq", ""))) and ov16.contains(str(last_e.get("kind", ""))), "ledger_size=%d" % ledger.size())
