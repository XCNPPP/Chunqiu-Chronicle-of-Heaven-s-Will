extends SceneTree
## W3-08 v1 可解释报表 / 独立克隆 Runner 测试：真实 v4/v6/v7 快照、R1-R8、哈希、错误码、AC-11 B/C/D。
const EconomyLoader = preload("res://godot/scripts/economy/economy_loader.gd")
const EconomySession = preload("res://godot/scripts/economy/economy_session.gd")
const DataCatalog = preload("res://godot/scripts/core/data_catalog.gd")
const ReportBuilder = preload("res://godot/scripts/economy/report_builder.gd")
const ScenarioRunner = preload("res://godot/scripts/economy/scenario_runner.gd")

var passed: int = 0
var failed: int = 0
var t4: Dictionary = {}
var t6: Dictionary = {}
var t7: Dictionary = {}
var clock: Dictionary = {}
var reg: Dictionary = {}
const SCOPE_A: Dictionary = {"kind": "nation", "from_ym": "-770-01", "to_ym": "-770-02"}

func _initialize() -> void: call_deferred("_run")

func ck(name: String, cond: bool, detail: String = "") -> void:
	if cond: passed += 1; print("  PASS  " + name)
	else: failed += 1; print("  FAIL  " + name + (" :: " + detail if detail != "" else ""))

func ok(name: String, r: Dictionary) -> bool:
	var good: bool = bool(r.get("ok", false))
	var detail: String = ""
	if not good:
		detail = "code=%s msg=%s err=%s path=%s" % [str(r.get("code", "")), str(r.get("message", "")), str(r.get("error", "")), str(r.get("field_path", ""))]
	ck(name, good, detail)
	return good

func _err(name: String, r: Dictionary, code: String, path: String = "") -> bool:
	var good: bool = typeof(r) == TYPE_DICTIONARY and not bool(r.get("ok", true)) and str(r.get("code", "")) == code
	if path != "":
		good = good and str(r.get("field_path", "")) == path
	ck(name, good, "code=%s want=%s path=%s want_path=%s msg=%s" % [str(r.get("code", "")), code, str(r.get("field_path", "")), path, str(r.get("message", r.get("error", "")))])
	return good

func _sha(s: String) -> String:
	var ctx: HashingContext = HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(s.to_utf8_buffer())
	return ctx.finish().hex_encode()

func _canon(v: Variant) -> String:
	return EconomyLoader.canonical_text(v)

func _scope(from_ym: String = "-770-01", to_ym: String = "-770-02", kind: String = "nation") -> Dictionary:
	return {"kind": kind, "from_ym": from_ym, "to_ym": to_ym}

func _build(snap: Dictionary, view: Variant, scope: Dictionary, source: String = "actual") -> Dictionary:
	return ReportBuilder.build(snap, view, scope, source)

func _newv6(seed_v: int = 42) -> RefCounted:
	var r: Dictionary = EconomySession.create_v6(seed_v, clock, reg, "QIN", t6, {})
	return r.get("session", null)

func _newv7(seed_v: int = 42) -> RefCounted:
	var r: Dictionary = EconomySession.create_v7(seed_v, clock, reg, "QIN", t7, {})
	return r.get("session", null)

func _find_old(snap: Dictionary, kind: String, pred: Callable = Callable()) -> Dictionary:
	var led: Array = (snap["economy"] as Dictionary)["ledger"] as Array
	for fv in led:
		if typeof(fv) != TYPE_DICTIONARY: continue
		var f: Dictionary = fv as Dictionary
		if str(f.get("kind", "")) == kind and (not pred.is_valid() or bool(pred.call(f))): return f
	return {}

func _find_old_idx(snap: Dictionary, kind: String) -> int:
	var led: Array = (snap["economy"] as Dictionary)["ledger"] as Array
	for i in range(led.size()):
		if typeof(led[i]) == TYPE_DICTIONARY and str((led[i] as Dictionary).get("kind", "")) == kind: return i
	return -1

func _find_v6(snap: Dictionary, kind: String, pred: Callable = Callable()) -> Dictionary:
	var ex: Dictionary = snap["w3_extra"] as Dictionary
	var led: Array = (ex["v6"] as Dictionary)["ledger"] as Array
	for fv in led:
		if typeof(fv) != TYPE_DICTIONARY: continue
		var f: Dictionary = fv as Dictionary
		if str(f.get("kind", "")) == kind and (not pred.is_valid() or bool(pred.call(f))): return f
	return {}

func _find_v6_idx(snap: Dictionary, kind: String) -> int:
	var ex: Dictionary = snap["w3_extra"] as Dictionary
	var led: Array = (ex["v6"] as Dictionary)["ledger"] as Array
	for i in range(led.size()):
		if typeof(led[i]) == TYPE_DICTIONARY and str((led[i] as Dictionary).get("kind", "")) == kind: return i
	return -1

func _v6_led(snap: Dictionary) -> Array:
	return ((snap["w3_extra"] as Dictionary)["v6"] as Dictionary)["ledger"] as Array

func _old_led(snap: Dictionary) -> Array:
	return (snap["economy"] as Dictionary)["ledger"] as Array

func _section(e: Dictionary, name: String) -> Dictionary:
	return (e["sections"] as Dictionary).get(name, {}) as Dictionary

func _row_for(rows: Array, rid: String, acc: String, crop: String) -> Dictionary:
	for rv in rows:
		var r: Dictionary = rv as Dictionary
		if str(r.get("region_id", "")) == rid and str(r.get("account", "")) == acc and str(r.get("crop_id", "")) == crop: return r
	return {}

func _run() -> void:
	print("== W3-08 可解释报表 v1 测试 ==")
	var l4: Dictionary = EconomyLoader.load_tables_v4()
	var l6: Dictionary = EconomyLoader.load_tables_v6()
	var l7: Dictionary = EconomyLoader.load_tables_v7()
	if not ok("v4 装载十一表", l4): _finish(); return
	if not ok("v6 装载十五表", l6): _finish(); return
	if not ok("v7 装载十七表", l7): _finish(); return
	t4 = l4["tables"]; t6 = l6["tables"]; t7 = l7["tables"]
	clock = DataCatalog.load_clock_config()["data"]
	reg = DataCatalog.load_state_registry()["data"]

	# ===================== 真实夹具 =====================
	var c4: Dictionary = EconomySession.create_v4(42, clock, reg, "QIN", t4, {})
	if not ok("夹具：create_v4", c4): _finish(); return
	var s4: RefCounted = c4["session"]
	var eng: Dictionary = s4.economy_request({"kind": "withdraw", "region_id": "qin_qixi", "account": "general", "reason": "engineering", "qty_he": 100})
	if not ok("夹具：v4 既有 general/engineering 支取成功", eng): _finish(); return
	if not ok("夹具：v4 run_days(330)", s4.run_days(330)): _finish(); return
	if not ok("夹具：v4 公开 harvest qin_qixi_p02", s4.economy_request({"kind": "harvest", "region_id": "qin_qixi", "plot_id": "qin_qixi_p02"})): _finish(); return
	if not ok("夹具：v4 run_days(30)", s4.run_days(30)): _finish(); return
	var snap4: Dictionary = s4.snapshot()
	var view4: Dictionary = s4.economy_report_view()
	var scope4: Dictionary = _scope("-770-01", "-769-01")
	var eng_fid: int = 0
	for fv in _old_led(snap4):
		var f: Dictionary = fv as Dictionary
		if str(f.get("kind", "")) == "withdrawal" and str(f.get("region_id", "")) == "qin_qixi" and str(f.get("reason", "")) == "engineering":
			eng_fid = int(f.get("fact_id", 0)); break
	ck("夹具：v4 有 engineering withdrawal 事实", eng_fid > 0)
	var v4_has_rf: bool = _find_old(snap4, "relief_refill").size() > 0
	ck("夹具：v4 run360 有岁末未保护补粮事实", v4_has_rf)

	var s6b: RefCounted = _newv6(42)
	var snap0: Dictionary = s6b.snapshot()
	var view0: Dictionary = s6b.economy_report_view()
	var s6h: RefCounted = _newv6(42)
	if not ok("夹具：v6 run_days(330)", s6h.run_days(330)): _finish(); return
	var hv: Dictionary = s6h.economy_request({"kind": "harvest", "region_id": "qin_qixi", "plot_id": "qin_qixi_p02"})
	if not ok("夹具：v6 公开 harvest qin_qixi_p02", hv): _finish(); return
	var snap6: Dictionary = s6h.snapshot()
	var view6: Dictionary = s6h.economy_report_view()
	var scope6: Dictionary = _scope("-770-01", "-770-12")
	var s6d: RefCounted = _newv6(42)
	if not ok("夹具：v6 run_days(30) 供 D", s6d.run_days(30)): _finish(); return
	var snap1: Dictionary = s6d.snapshot()
	var view1: Dictionary = s6d.economy_report_view()
	var s6z: RefCounted = _newv6(42)
	if not ok("夹具：零奖励 set_livestock qixi cattle=0", s6z.set_livestock("qin_qixi", "cattle", 0)): _finish(); return
	if not ok("夹具：零奖励 set_livestock weibei cattle=0", s6z.set_livestock("qin_weibei", "cattle", 0)): _finish(); return
	if not ok("夹具：零奖励 run_days(330)", s6z.run_days(330)): _finish(); return
	if not ok("夹具：零奖励 harvest p02", s6z.economy_request({"kind": "harvest", "region_id": "qin_qixi", "plot_id": "qin_qixi_p02"})): _finish(); return
	var snap6z: Dictionary = s6z.snapshot()
	var view6z: Dictionary = s6z.economy_report_view()
	var s7: RefCounted = _newv7(42)
	if not ok("夹具：v7 create + run_days(30)", s7.run_days(30)): _finish(); return
	var snap7: Dictionary = s7.snapshot()
	var view7: Dictionary = s7.economy_report_view()
	var scope7: Dictionary = _scope("-770-01", "-770-02")

	# ===================== 1. v4 矩阵 =====================
	print("-- [1] v4 冻结矩阵 --")
	var snap4_before: String = _canon(snap4)
	var view4_before: String = _canon(view4)
	var b4a: Dictionary = _build(snap4, view4, scope4, "actual")
	var b4b: Dictionary = _build(snap4, view4, scope4, "actual")
	if ok("v4 真实快照生成报告", b4a):
		var e4: Dictionary = b4a["report"] as Dictionary
		ck("v4 report_version=w3-report-v1", str(e4.get("report_version", "")) == "w3-report-v1")
		ck("v4 schema_version=4", int(e4.get("schema_version", 0)) == 4)
		ck("v4 source=actual", str(e4.get("source", "")) == "actual")
		ck("v4 snapshot_hash=sha256(canonical(snapshot))", str(e4.get("snapshot_hash", "")) == _sha(_canon(snap4)))
		ck("v4 tables_hash=视图表哈希=独立表哈希", str(e4.get("tables_hash", "")) == str(view4["tables_hash"]) and str(e4.get("tables_hash", "")) == EconomyLoader.hash_tables_v4(t4))
		ck("v4 scope 规范：regions 升序且四字段", e4["scope"] == {"kind": "nation", "region_ids": ["qin_qixi", "qin_weibei"], "from_ym": "-770-01", "to_ym": "-769-01"}, str(e4.get("scope", {})))
		var s4e: Dictionary = e4["sections"] as Dictionary
		ck("v4 sections 恰为 8 章", s4e.keys().size() == 8)
		ck("v4 R1/R2/R3/R8 status=ok", str(_section(e4, "city_overview").get("status", "")) == "ok" and str(_section(e4, "grain_flow").get("status", "")) == "ok" and str(_section(e4, "yield_bridge").get("status", "")) == "ok" and str(_section(e4, "shortage_analysis").get("status", "")) == "ok")
		for na in ["diet_month", "livestock_month", "opening_and_bonus_ledger", "waterworks_summary"]:
			var sec_na: Dictionary = _section(e4, na)
			ck("v4 R[%s] not_applicable 且带原因、非空壳" % na, str(sec_na.get("status", "")) == "not_applicable" and str(sec_na.get("reason", "")) != "" and sec_na.keys().size() == 2)
		# R1
		var r1_4: Dictionary = _section(e4, "city_overview")
		var r1regs4: Array = r1_4.get("regions", []) as Array
		ck("v4 R1 两城按 region_id 升序", r1regs4.size() == 2 and str((r1regs4[0] as Dictionary)["region_id"]) == "qin_qixi" and str((r1regs4[1] as Dictionary)["region_id"]) == "qin_weibei")
		ck("v4 R1 原有四账余额与快照一致", int(((r1regs4[0] as Dictionary)["granary"] as Dictionary)["accounts"]["general"]) == int((((snap4["economy"] as Dictionary)["state"] as Dictionary)["granaries"]["regions"]["qin_qixi"]["accounts"]["general"] as Dictionary)["quantity_he"]))
		# R2
		var r2_4: Dictionary = _section(e4, "grain_flow")
		var rows2_4: Array = r2_4["rows"] as Array
		ck("v4 R2 四账×六作物×两城=48 行", rows2_4.size() == 48)
		ck("v4 R2 accounts_order 固定四账", r2_4["accounts_order"] == ["general", "seed", "relief", "military"])
		ck("v4 R2 对外统一称岁末未保护补粮", str(r2_4["relief_refill_label"]) == "岁末未保护补粮")
		var erow4: Dictionary = _row_for(rows2_4, "qin_qixi", "general", "millet")
		ck("v4 R2 engineering 支取如实列入 general 流水并单列", erow4.size() > 0 and (erow4["engineering_withdrawals"] as Array).size() >= 1 and int((erow4["engineering_withdrawals"] as Array)[0]["fact_id"]) == eng_fid and int((erow4["engineering_withdrawals"] as Array)[0]["qty_he"]) == 100 and str((erow4["engineering_withdrawals"] as Array)[0]["label"]).contains("工程支取"))
		var found_out_eng: bool = false
		for ov in erow4["outflows"]:
			if int((ov as Dictionary)["fact_id"]) == eng_fid and str((ov as Dictionary)["kind"]) == "withdrawal": found_out_eng = true
		ck("v4 R2 engineering 同时计入 general 账户流出", found_out_eng)
		var rf_row_ok: bool = false
		var rf_row_seen: bool = false
		for rv in rows2_4:
			var rr: Dictionary = rv as Dictionary
			for iv in rr["inflows"]:
				if str((iv as Dictionary).get("kind", "")) == "relief_refill":
					rf_row_seen = true
					rf_row_ok = str(rr["relief_refill_label"]) == "岁末未保护补粮"
		ck("v4 R2 relief_refill 真实流水带岁末未保护补粮标签", rf_row_seen and rf_row_ok and v4_has_rf)
		for rv2 in rows2_4:
			if str((rv2 as Dictionary)["account"]) == "relief": ck("v4 R2 relief 行标签正确", str((rv2 as Dictionary)["relief_refill_label"]) == "岁末未保护补粮"); break
		# R3
		var r3_4: Dictionary = _section(e4, "yield_bridge")
		var rows3_4: Array = r3_4["rows"] as Array
		ck("v4 R3 真实 v4 run360 含 harvest 行", rows3_4.size() > 0)
		var first_h4: Dictionary = _find_old(snap4, "harvest_yield")
		var found3: bool = false
		for rv3 in rows3_4:
			if int((rv3 as Dictionary)["fact_id"]) == int(first_h4.get("fact_id", -1)):
				found3 = true
				var row3: Dictionary = rv3 as Dictionary
				ck("v4 R3 使用真实 output_units / seed_reserved_he / yield_breakdown", int(row3["output_units"]) == int(first_h4["output_units"]) and int(row3["seed_reserved_he"]) == int(first_h4["seed_reserved_he"]) and int(row3["yield_breakdown"]["net_harvest_he"]) == int(first_h4["yield_breakdown"]["net_harvest_he"]) and not row3.has("v3_net_harvest_he"))
		ck("v4 R3 字段映射不把 v3_net* 当旧 harvest 字段", found3 and r3_4["field_mapping"] == {"net_output": "output_units", "seed_reserved": "seed_reserved_he", "field_loss_bridge": "yield_breakdown"})
		# R8
		var r8_4: Dictionary = _section(e4, "shortage_analysis")
		var old_only: bool = true
		for fv in r8_4.get("findings", []):
			var fs: String = str((fv as Dictionary).get("source_section", ""))
			if not ["city_overview", "grain_flow", "yield_bridge"].has(fs): old_only = false
		ck("v4 R8 只引用 R1/R2/R3 旧域可得章节", old_only)
		ck("v4 Builder 两次同参 JSON 逐字相同", ReportBuilder.to_json(e4) == ReportBuilder.to_json(b4b["report"] as Dictionary))
		ck("v4 Builder 两次同参 Markdown 逐字相同", ReportBuilder.to_markdown(e4) == ReportBuilder.to_markdown(b4b["report"] as Dictionary))
		ck("v4 to_json 可回解析且含全部章节键", (JSON.parse_string(ReportBuilder.to_json(e4)) as Dictionary).has("sections") and str(e4.get("source", "")) == "actual")
		ck("v4 Builder 不修改快照与视图入参", _canon(snap4) == snap4_before and _canon(view4) == view4_before)
		# source scenario 透传
		var b4s: Dictionary = _build(snap4, view4, scope4, "scenario")
		ck("v4 source=scenario 时外壳与 snapshot_hash 正确", bool(b4s.get("ok", false)) and str((b4s["report"] as Dictionary)["source"]) == "scenario" and str((b4s["report"] as Dictionary)["snapshot_hash"]) == str(e4["snapshot_hash"]))
		# scope region 规范化/筛选
		var sc_r: Dictionary = {"kind": "region", "region_ids": ["qin_weibei", "qin_qixi"], "from_ym": "-770-01", "to_ym": "-769-01"}
		var b4r: Dictionary = _build(snap4, view4, sc_r, "actual")
		if ok("v4 region 范围报告", b4r):
			var er: Dictionary = b4r["report"] as Dictionary
			ck("region_ids 规范化升序去重", er["scope"]["region_ids"] == ["qin_qixi", "qin_weibei"])
			ck("region 范围含两城：R1 两城、R2 48 行", (_section(er, "city_overview")["regions"] as Array).size() == 2 and (_section(er, "grain_flow")["rows"] as Array).size() == 48)
		var b4one: Dictionary = _build(snap4, view4, {"kind": "region", "region_ids": ["qin_qixi"], "from_ym": "-770-01", "to_ym": "-769-01"}, "actual")
		if ok("v4 单 region 范围报告", b4one):
			var eo: Dictionary = b4one["report"] as Dictionary
			ck("单 region 仅输出该城且 scope 规范", (_section(eo, "city_overview")["regions"] as Array).size() == 1 and str(((_section(eo, "city_overview")["regions"] as Array)[0] as Dictionary)["region_id"]) == "qin_qixi" and (_section(eo, "grain_flow")["rows"] as Array).size() == 24)

	# ===================== 2. 错误码 / 输入校验 (v4) =====================
	print("-- [2] Builder 输入/哈希/结构错误码 --")
	_err("未知版本 v5 拒 E_REPORT_SCHEMA_UNSUPPORTED", _build({"w3_schema_version": 5}, view4, scope4), "E_REPORT_SCHEMA_UNSUPPORTED")
	_err("v1 不在报表目标拒 SCHEMA_UNSUPPORTED", _build({"w3_schema_version": 1}, view4, scope4), "E_REPORT_SCHEMA_UNSUPPORTED")
	_err("非整型版本拒 SCHEMA_UNSUPPORTED", _build({"w3_schema_version": "4"}, view4, scope4), "E_REPORT_SCHEMA_UNSUPPORTED")
	for sv in [["v4 夹带 w3_extra", (func(): var d: Dictionary = snap4.duplicate(true); d["w3_extra"] = {}; return d).call()], ["v6 缺 w3_extra", (func(): var d: Dictionary = snap6.duplicate(true); d.erase("w3_extra"); return d).call()]]:
		_err("容器规则：" + str(sv[0]) + " 拒 SCHEMA_UNSUPPORTED", _build(sv[1], view6 if str(sv[0]).begins_with("v6") else view4, scope4 if str(sv[0]).begins_with("v4") else scope6), "E_REPORT_SCHEMA_UNSUPPORTED")
	_err("v6 夹带未知 w3_extra 容器拒 SCHEMA_UNSUPPORTED", _build((func(): var d: Dictionary = snap6.duplicate(true); d["w3_extra"]["unknown"] = {}; return d).call(), view6, scope6), "E_REPORT_SCHEMA_UNSUPPORTED")
	_err("v7 缺 waterworks_v1 容器拒 SCHEMA_UNSUPPORTED", _build((func(): var d: Dictionary = snap7.duplicate(true); d["w3_extra"].erase("waterworks_v1"); return d).call(), view7, scope7), "E_REPORT_SCHEMA_UNSUPPORTED")
	_err("v7 缺 v6 容器拒 SCHEMA_UNSUPPORTED", _build((func(): var d: Dictionary = snap7.duplicate(true); d["w3_extra"].erase("v6"); return d).call(), view7, scope7), "E_REPORT_SCHEMA_UNSUPPORTED")
	_err("v7 夹带未知容器拒 SCHEMA_UNSUPPORTED", _build((func(): var d: Dictionary = snap7.duplicate(true); d["w3_extra"]["bogus"] = {}; return d).call(), view7, scope7), "E_REPORT_SCHEMA_UNSUPPORTED")
	_err("Builder 拒绝活的 EconomySession 句柄", _build(snap6, s6h, scope6), "E_REPORT_SCHEMA_UNSUPPORTED")
	# source / scope
	_err("source 非法拒 SOURCE_INVALID", _build(snap4, view4, scope4, "forecast"), "E_REPORT_SOURCE_INVALID")
	var bad_scopes: Array = [
		["scope.kind 非法", {"kind": "city", "from_ym": "-770-01", "to_ym": "-770-02"}],
		["scope 年月非法", {"kind": "nation", "from_ym": "-770-13", "to_ym": "-770-02"}],
		["scope from>to", {"kind": "nation", "from_ym": "-770-03", "to_ym": "-770-02"}],
		["scope year 非字符串", {"kind": "nation", "from_ym": 770, "to_ym": "-770-02"}],
		["scope region_ids 空", {"kind": "region", "region_ids": [], "from_ym": "-770-01", "to_ym": "-770-02"}],
		["scope region_ids 未知地区", {"kind": "region", "region_ids": ["nowhere"], "from_ym": "-770-01", "to_ym": "-770-02"}],
		["scope 带未知字段", {"kind": "nation", "from_ym": "-770-01", "to_ym": "-770-02", "x": 1}],
		["scope 年负号前导零 -0770 非规范", {"kind": "nation", "from_ym": "-0770-01", "to_ym": "-769-01"}],
		["scope 年带加号 +770 非规范", {"kind": "nation", "from_ym": "+770-01", "to_ym": "-769-01"}],
		["scope 年正数前导零 0770 非规范", {"kind": "nation", "from_ym": "0770-01", "to_ym": "-769-01"}],
		["scope 月份非两位 -770-1 非规范", {"kind": "nation", "from_ym": "-770-1", "to_ym": "-769-01"}],
		["scope 历史期末非快照当前月拒绝混时点", {"kind": "nation", "from_ym": "-770-01", "to_ym": "-770-02"}],
		["scope 期末晚于快照当前月拒绝未来", {"kind": "nation", "from_ym": "-770-01", "to_ym": "-769-02"}],
	]
	for bs in bad_scopes:
		_err("scope 校验：" + str(bs[0]), _build(snap4, view4, bs[1], "actual"), "E_REPORT_SCOPE_INVALID")
	# 表哈希 / 结构
	_err("v4 视图 tables_hash 错拒且 field_path", _build(snap4, {"tables": view4["tables"], "tables_hash": "0".repeat(64)}, scope4), "E_REPORT_TABLES_HASH_MISMATCH", "tables_or_view.tables_hash")
	_err("v4 视图 tables 缺表拒", _build(snap4, {"tables": (func(): var tb: Dictionary = view4["tables"].duplicate(true); tb.erase("granary_params"); return tb).call(), "tables_hash": view4["tables_hash"]}, scope4), "E_REPORT_TABLES_HASH_MISMATCH", "tables_or_view.tables")
	_err("v4 快照 economy.table_hash 不一致拒", _build((func(): var d: Dictionary = snap4.duplicate(true); d["economy"]["table_hash"] = "f".repeat(64); return d).call(), view4, scope4), "E_REPORT_TABLES_HASH_MISMATCH", "economy.table_hash")
	_err("v4 快照 next_fact_id 不匹配拒", _build((func(): var d: Dictionary = snap4.duplicate(true); d["economy"]["next_fact_id"] = 999999; return d).call(), view4, scope4), "E_REPORT_SNAPSHOT_MALFORMED", "economy.next_fact_id")
	_err("v4 快照缺 rules.seed 拒", _build((func(): var d: Dictionary = snap4.duplicate(true); d["rules"].erase("seed"); return d).call(), view4, scope4), "E_REPORT_SNAPSHOT_MALFORMED")
	_err("v4 范围内出现未知旧事实 kind 拒 UNSUPPORTED_FACT_KIND", _build((func(): var d: Dictionary = snap4.duplicate(true); var a: Array = d["economy"]["ledger"]; a.append({"fact_id": a.size() + 1, "kind": "mystery_kind", "region_id": "qin_qixi", "date": {"year": -770, "month": 1, "day": 1}}); d["economy"]["next_fact_id"] = a.size() + 1; return d).call(), view4, scope4), "E_REPORT_UNSUPPORTED_FACT_KIND")
	# 严格类型/枚举/reason（审查 P1-3）
	var bad_store_crop: Dictionary = snap4.duplicate(true)
	# 真实 v4 run330+harvest+run30 快照可能没有 store 事实；这里显式追加一条结构完整 store 作严格校验靶，改坏字段后必须在结构扫描阶段即被拒，不进入对账。
	var bsc_a: Array = bad_store_crop["economy"]["ledger"] as Array
	var bsc_i: int = bsc_a.size()
	bsc_a.append({"fact_id": bsc_i + 1, "kind": "store", "region_id": "qin_qixi", "date": {"year": -769, "month": 1, "day": 1}, "account": "general", "crop_id": "millet", "qty_he": 1, "reason": "external_store", "source_fact_id": 0})
	bad_store_crop["economy"]["next_fact_id"] = bsc_a.size() + 1
	bsc_a[bsc_i]["crop_id"] = "magic_crop"
	_err("store crop_id 非法枚举拒 SNAPSHOT_MALFORMED crop_id", _build(bad_store_crop, view4, scope4), "E_REPORT_SNAPSHOT_MALFORMED", "economy.ledger[%d].crop_id" % (bsc_i + 1))
	var bad_store_qty: Dictionary = snap4.duplicate(true)
	var bsq_a: Array = bad_store_qty["economy"]["ledger"] as Array
	var bsq_i: int = bsq_a.size()
	bsq_a.append({"fact_id": bsq_i + 1, "kind": "store", "region_id": "qin_qixi", "date": {"year": -769, "month": 1, "day": 1}, "account": "general", "crop_id": "millet", "qty_he": 1, "reason": "external_store", "source_fact_id": 0})
	bad_store_qty["economy"]["next_fact_id"] = bsq_a.size() + 1
	bsq_a[bsq_i]["qty_he"] = "100"
	_err("store qty_he 字符串数字不被 int() 强转，拒 SNAPSHOT_MALFORMED qty_he", _build(bad_store_qty, view4, scope4), "E_REPORT_SNAPSHOT_MALFORMED", "economy.ledger[%d].qty_he" % (bsq_i + 1))
	var bad_store_reason: Dictionary = snap4.duplicate(true)
	var bsr_a: Array = bad_store_reason["economy"]["ledger"] as Array
	var bsr_i: int = bsr_a.size()
	bsr_a.append({"fact_id": bsr_i + 1, "kind": "store", "region_id": "qin_qixi", "date": {"year": -769, "month": 1, "day": 1}, "account": "general", "crop_id": "millet", "qty_he": 1, "reason": "test_injection", "source_fact_id": 0})
	bad_store_reason["economy"]["next_fact_id"] = bsr_a.size() + 1
	_err("store reason=test_injection 不得当生产流水，拒 UNSUPPORTED_FACT_KIND reason", _build(bad_store_reason, view4, scope4), "E_REPORT_UNSUPPORTED_FACT_KIND", "economy.ledger[%d].reason" % (bsr_i + 1))
	var bad_demand: Dictionary = snap6.duplicate(true)
	var bd_i: int = _find_v6_idx(bad_demand, "diet_month")
	if bd_i >= 0:
		var bd_f: Dictionary = (bad_demand["w3_extra"]["v6"]["ledger"] as Array)[bd_i] as Dictionary
		bd_f["demand_he"] = str(int(bd_f["demand_he"]))
		_err("diet_month.demand_he 字符串不被强转，拒 SNAPSHOT_MALFORMED demand_he", _build(bad_demand, view6, scope6), "E_REPORT_SNAPSHOT_MALFORMED", "w3_extra.v6.ledger[%d].demand_he" % int((bad_demand["w3_extra"]["v6"]["ledger"] as Array)[bd_i]["fact_id"]))
	var bad_after_old: Dictionary = snap6.duplicate(true)
	var bao_i: int = _find_v6_idx(bad_after_old, "cattle_bonus_harvest")
	var bao_fid: int = 0
	if bao_i >= 0:
		var bao_f: Dictionary = (bad_after_old["w3_extra"]["v6"]["ledger"] as Array)[bao_i] as Dictionary
		bao_fid = int(bao_f["fact_id"])
		bao_f.erase("after_old_fact_id")
		_err("cattle_bonus_harvest 缺 after_old_fact_id 拒 SNAPSHOT_MALFORMED after_old_fact_id", _build(bad_after_old, view6, scope6), "E_REPORT_SNAPSHOT_MALFORMED", "w3_extra.v6.ledger[%d].after_old_fact_id" % bao_fid)
	var bad_after_val: Dictionary = snap6.duplicate(true)
	if bao_i >= 0:
		var bav_f: Dictionary = (bad_after_val["w3_extra"]["v6"]["ledger"] as Array)[bao_i] as Dictionary
		bav_f["after_old_fact_id"] = 999999
		_err("cattle_bonus_harvest after_old_fact_id 与配对事实不等拒 RECONCILE", _build(bad_after_val, view6, scope6), "E_REPORT_RECONCILE_MISMATCH", "w3_extra.v6.ledger[%d].after_old_fact_id" % bao_fid)
	var bad_bonus_store_reason: Dictionary = snap6.duplicate(true)
	if bao_i >= 0:
		var bsr_f: Dictionary = (bad_bonus_store_reason["w3_extra"]["v6"]["ledger"] as Array)[bao_i] as Dictionary
		var bsr_sid: int = int(bsr_f["store_fact_id"])
		for stv in (bad_bonus_store_reason["economy"]["ledger"] as Array):
			if int((stv as Dictionary).get("fact_id", -1)) == bsr_sid:
				(stv as Dictionary)["reason"] = "initial"
				break
		_err("cattle_bonus_harvest 配对 store.reason=initial（非 external_store）拒旧账白名单 UNSUPPORTED", _build(bad_bonus_store_reason, view6, scope6), "E_REPORT_UNSUPPORTED_FACT_KIND", "economy.ledger[%d].reason" % bsr_sid)
	var bad_acct_keys: Dictionary = snap6.duplicate(true)
	bad_acct_keys["economy"]["state"]["granaries"]["regions"]["qin_qixi"]["accounts"]["bogus_account"] = {"quantity_he": 0}
	_err("granary.accounts 多出未知账户键拒 RECONCILE accounts", _build(bad_acct_keys, view6, scope6), "E_REPORT_RECONCILE_MISMATCH", "economy.state.granaries.regions.qin_qixi.accounts")

	# ===================== 3. v6 报告矩阵 =====================
	print("-- [3] v6 R1-R6/R8 与 v7 not_available --")
	var snap6_before: String = _canon(snap6)
	var view6_before: String = _canon(view6)
	var b6: Dictionary = _build(snap6, view6, scope6, "actual")
	var e6: Dictionary = {}
	if ok("v6 真实混合快照（330日+harvest）生成报告", b6):
		e6 = b6["report"] as Dictionary
		ck("v6 report_version/schema/source", str(e6.get("report_version", "")) == "w3-report-v1" and int(e6.get("schema_version", 0)) == 6 and str(e6.get("source", "")) == "actual")
		ck("v6 tables_hash == 视图 == 容器 v6.tables_hash", str(e6["tables_hash"]) == str(view6["tables_hash"]) and str(e6["tables_hash"]) == str(snap6["w3_extra"]["v6"]["tables_hash"]))
		ck("v6 snapshot_hash 正确", str(e6["snapshot_hash"]) == _sha(_canon(snap6)))
		ck("v6 R1~R6/R8 status=ok", ["city_overview", "grain_flow", "yield_bridge", "diet_month", "livestock_month", "opening_and_bonus_ledger", "shortage_analysis"].all(func(k): return str(_section(e6, k).get("status", "")) == "ok"))
		var r7_6: Dictionary = _section(e6, "waterworks_summary")
		ck("v6 R7=not_applicable 且带原因", str(r7_6.get("status", "")) == "not_applicable" and str(r7_6.get("reason", "")) != "")
		# R1
		var r1_6: Dictionary = _section(e6, "city_overview")
		var regs1: Array = r1_6["regions"] as Array
		ck("v6 R1 两城升序", regs1.size() == 2 and str((regs1[0] as Dictionary)["region_id"]) == "qin_qixi" and str((regs1[1] as Dictionary)["region_id"]) == "qin_weibei")
		var latest_d: Dictionary = _find_v6(snap6, "diet_month", func(f): return str(f.get("region_id", "")) == "qin_qixi")
		var last_d: Dictionary = {}
		for fv in _v6_led(snap6):
			var fd: Dictionary = fv as Dictionary
			if str(fd.get("kind", "")) == "diet_month" and str(fd.get("region_id", "")) == "qin_qixi": last_d = fd
		ck("v6 R1 diet_latest.month 取事实年月而非 as_of", str(((regs1[0] as Dictionary)["diet_latest"] as Dictionary).get("month", "")) == "%d-%02d" % [int(last_d.get("year", 0)), int(last_d.get("month", 0))])
		var lh6: Dictionary = (regs1[0] as Dictionary)["latest_harvest"] as Dictionary
		ck("v6 R1 latest_harvest 有真实收获摘要", int(lh6.get("fact_id", 0)) > 0 and str(lh6.get("crop_id", "")) == "wheat" and int(lh6.get("output_units", 0)) > 0 and int(lh6.get("sown_area_mu", 0)) > 0)
		ck("v6 R1 livestock_latest 含六畜与三项战略资源", ((regs1[0] as Dictionary)["livestock_latest"] as Dictionary).get("heads", {}).size() == 6 and ((regs1[0] as Dictionary)["livestock_latest"] as Dictionary).has("strategic_resources"))
		ck("v6 R1 diet_latest 同时展示 satiety 与 diet_health 不合成", ((regs1[0] as Dictionary)["diet_latest"] as Dictionary).has("satiety_after") and ((regs1[0] as Dictionary)["diet_latest"] as Dictionary).has("diet_health_after") and not ((regs1[0] as Dictionary)["diet_latest"] as Dictionary).has("average_health"))
		# R2
		var r2_6: Dictionary = _section(e6, "grain_flow")
		ck("v6 R2 四账×六作物×两城=48 行且 accounts_order 固定", (r2_6["rows"] as Array).size() == 48 and r2_6["accounts_order"] == ["general", "seed", "relief", "military"])
		var rows2_6: Array = r2_6["rows"] as Array
		var bad_sort: bool = false
		var ri: int = 0
		for rv in rows2_6:
			ck("v6 R2 每行四账固定标签与平衡（row %d）" % ri, str((rv as Dictionary)["relief_refill_label"]) == "岁末未保护补粮" and int((rv as Dictionary)["closing_he"]) >= 0 and (rv as Dictionary).has("batch_losses")); ri += 1
			if ri >= 3: break
		for rv in rows2_6:
			var rr: Dictionary = rv as Dictionary
			if str(rr["region_id"]) == "qin_qixi" and str(rr["account"]) == "general" and str(rr["crop_id"]) == "millet":
				bad_sort = (rr["batch_losses"] as Array).size() > 0 and str((rr["batch_losses"] as Array)[0]["kind"]) == "spoilage_loss"
		ck("v6 R2 批次损耗有真实 spoilage_loss 条目且 opening_he 取报告期初", bad_sort)
		var general_row6: Dictionary = _row_for(rows2_6, "qin_qixi", "general", "millet")
		var bal_track: int = int(general_row6["opening_he"])
		for iv in general_row6["inflows"]: bal_track += int((iv as Dictionary)["qty_he"])
		for ov in general_row6["outflows"]: bal_track -= int((ov as Dictionary)["qty_he"])
		ck("v6 R2 general/millet 期初+流入-流出=期末", bal_track == int(general_row6["closing_he"]))
		# R3
		var r3_6: Dictionary = _section(e6, "yield_bridge")
		var rows3_6: Array = r3_6["rows"] as Array
		var hf6: Dictionary = _find_old(snap6, "harvest_yield", func(f): return str(f.get("region_id", "")) == "qin_qixi" and str(f.get("crop_id", "")) == "wheat")
		ck("v6 R3 含收获行，旧 harvest 字段映射为 output_units/seed_reserved_he/yield_breakdown", rows3_6.size() >= 1 and hf6.size() > 0 and r3_6["field_mapping"] == {"net_output": "output_units", "seed_reserved": "seed_reserved_he", "field_loss_bridge": "yield_breakdown"})
		var r3match: bool = false
		for rv in rows3_6:
			var r3: Dictionary = rv as Dictionary
			if int(r3["fact_id"]) == int(hf6.get("fact_id", -1)):
				r3match = int(r3["output_units"]) == int(hf6["output_units"]) and int(r3["seed_reserved_he"]) == int(hf6["seed_reserved_he"]) and int(r3["yield_breakdown"]["gross_candidate_he"]) == int(hf6["yield_breakdown"]["gross_candidate_he"]) and not r3.has("v3_net_harvest_he") and str(r3["seed_field_note"]).contains("seed_used_he")
		ck("v6 R3 真实 harvest 字段值逐项一致且不使用 v3_net*/seed_used_he 当旧字段", r3match)
		ck("v6 R3 输出不把牛粮加成重复计入籽粒产量", not (r3_6 as Dictionary).has("cattle_bonus_harvest"))
		# R4
		var r4: Dictionary = _section(e6, "diet_month")
		var rows4: Array = r4["rows"] as Array
		ck("v6 R4 diet_month 行数=两城×11月=22", rows4.size() == 22 and int(r4["target_meat_bp"]) == 500)
		var sorted4: bool = true
		var low_health_full: bool = false
		var prev4: Dictionary = {}
		for rv in rows4:
			var r: Dictionary = rv as Dictionary
			if prev4.size() > 0 and (str(prev4["region_id"]) > str(r["region_id"]) or (str(prev4["region_id"]) == str(r["region_id"]) and int(prev4["fact_id"]) >= int(r["fact_id"]))): sorted4 = false
			prev4 = r
			if int(r["actual_food_total_he"]) + int(r["deficit_he"]) != int(r["demand_he"]) or int(r["actual_meat_he"]) != int(r["planned_meat_he"]) + int(r["extra_meat_he"]) or int(r["grain_he"]) + int(r["actual_meat_he"]) != int(r["actual_food_total_he"]) or int(r["meat_share_bp"]) != (int(r["actual_meat_he"]) * 10000 / int(r["demand_he"]) if int(r["demand_he"]) > 0 else 0): sorted4 = false
			if int(r["deficit_he"]) == 0 and int(r["diet_health_after"]) < 100 and int(r["satiety_after"]) >= 90: low_health_full = true
		ck("v6 R4 行按城/月/fact_id 升序且 P/G/X/T/缺口/肉占比字段闭合", sorted4)
		ck("v6 R4 有真实全粟米/低 diet_health 但 satiety 高、缺额为0 的样例（不平均、不推导死亡）", low_health_full and rows4.any(func(x): return str((x as Dictionary)["low_score_note"]).contains("不推导死亡")))
		# R5
		var r5: Dictionary = _section(e6, "livestock_month")
		var rows5: Array = r5["rows"] as Array
		ck("v6 R5 livestock_month 行数=22，六畜列头固定", rows5.size() == 22 and r5["expected_columns"] == ["pig", "cattle", "chicken", "horse", "dog", "sheep"])
		var pure_ok: bool = true
		for rv in rows5:
			var r: Dictionary = rv as Dictionary
			if (r["heads"] as Dictionary).keys().size() != 6: pure_ok = false
			for banned in ["deaths", "mortality", "forage", "disease", "breeding", "slaughter"]:
				if r.has(banned) and (typeof(r[banned]) == TYPE_ARRAY and not (r[banned] as Array).is_empty() or typeof(r[banned]) == TYPE_INT and int(r[banned]) != 0 or typeof(r[banned]) == TYPE_BOOL and bool(r[banned])): pure_ok = false
			if int(r["meat_after_production_he"]) > 2400: pure_ok = false
		ck("v6 R5 纯头数、无草料/死亡/疫病/繁殖/屠宰生产字段且肉池不超上限", pure_ok)
		# R4/R5 跨表肉池闭合
		var pool5: Dictionary = {}
		for rv in rows5:
			var r: Dictionary = rv as Dictionary
			pool5["%s|%d|%d" % [str(r["region_id"]), int(r["year"]), int(r["month"])]] = int(r["meat_after_production_he"])
		var cross_ok: bool = true
		for rv in rows4:
			var rd: Dictionary = rv as Dictionary
			var k: String = "%s|%d|%d" % [str(rd["region_id"]), int(rd["year"]), int(rd["month"])]
			if not pool5.has(k) or int(pool5[k]) != int(rd["meat_stock_before_he"]): cross_ok = false
		ck("v6 R4 meat_stock_before_he 与 R5 meat_after_production_he 跨表逐月闭合", cross_ok)
		ck("v6 R5 输出非空 cattle_bonus_harvest 且含 bp 与 harvest_fact_id/store_fact_id", (r5["cattle_bonus_harvest"] as Array).size() >= 1 and ((r5["cattle_bonus_harvest"] as Array)[0] as Dictionary).has("bp"))
		ck("v6 R5 无已作废 old-W3-06 分组字段（仅六畜纯头数）", str(r5.get("forbidden_legacy_fields_note", "")).contains("不输出") and rows5.size() > 0)
		# R6
		var r6: Dictionary = _section(e6, "opening_and_bonus_ledger")
		var opens: Array = r6["opening_food"] as Array
		var bons: Array = r6["cattle_bonus_harvest"] as Array
		var opens_paired: bool = opens.size() == 2
		var opens_closure: bool = true
		for ov in opens:
			var od: Dictionary = ov as Dictionary
			if int(od["topup_he"]) > 0:
				opens_paired = opens_paired and int(od["store_fact_id"]) > 0 and str(od["pair_status"]) == "paired"
				var osf: Dictionary = _find_old(snap6, "store", func(f): return int(f.get("fact_id", -1)) == int(od["store_fact_id"]))
				opens_closure = opens_closure and osf.size() > 0 and int(osf.get("source_fact_id", -1)) == 0 and int(osf.get("qty_he", 0)) == int(od["topup_he"])
			else:
				opens_paired = opens_paired and int(od["store_fact_id"]) == 0 and str(od["pair_status"]) == "zero_value_retained"
			opens_closure = opens_closure and int(od["topup_he"]) + int(od["shortfall_he"]) == int(od["raw_need_he"]) and int(od["before_food_he"]) + int(od["topup_he"]) == int(od["target_he"]) - int(od["shortfall_he"])
		ck("v6 R6 opening_food genesis 两城全量保留、source_fact_id=0 的旧 store 配对且算术闭合", opens_paired and opens_closure and bool(r6["zero_value_facts_retained"]))
		ck("v6 R6 牛粮配对存在且字段 bp->bonus->room->stored/overflow 完整", bons.size() >= 1 and (bons[0] as Dictionary).has("bp") and (bons[0] as Dictionary).has("v3_net_harvest_he") and (bons[0] as Dictionary).has("room_before_he") and (bons[0] as Dictionary).has("stored_he") and (bons[0] as Dictionary).has("overflow_he"))
		var b0: Dictionary = bons[0] as Dictionary
		var hf_b: Dictionary = _find_old(snap6, "harvest_yield", func(f): return int(f.get("fact_id", -1)) == int(b0["harvest_fact_id"]))
		ck("v6 R6 牛粮与旧 harvest/store 真实配对、v3_net_harvest_he=旧 output_units", hf_b.size() > 0 and int(b0["v3_net_harvest_he"]) == int(hf_b["output_units"]) and int(b0["store_fact_id"]) > 0 and str(b0["pair_status"]) == "paired")
		ck("v6 R6 命名不与岁末未保护补粮混淆", str(r6["naming_note"]).contains("岁末未保护补粮") and str((r6["opening_food"] as Array)[0].get("label", "")).contains("opening_food"))
		# R7 / R8
		var r8: Dictionary = _section(e6, "shortage_analysis")
		ck("v6 R8 status=ok 且 findings 每条带源章节/fact_id/差值", str(r8.get("status", "")) == "ok" and (r8.get("findings", []) as Array).size() > 0 and (r8["findings"] as Array).all(func(x): return (x as Dictionary).has("source_section") and (x as Dictionary).has("fact_id") and (x as Dictionary).has("field_delta")))
		ck("v6 R8 不引用不存在的 R7/未来章节", (r8["findings"] as Array).all(func(x): return ["city_overview", "grain_flow", "yield_bridge", "diet_month", "livestock_month", "opening_and_bonus_ledger"].has(str((x as Dictionary)["source_section"]))))
		var diet_find: bool = (r8["findings"] as Array).any(func(x): return str((x as Dictionary)["source_section"]) == "diet_month")
		ck("v6 R8 对低分/缺额膳食给出 diet_month 依据", diet_find)
		var b6b: Dictionary = _build(snap6, view6, scope6, "actual")
		ck("v6 两次同参 JSON/Markdown 逐字相同", bool(b6b.get("ok", false)) and ReportBuilder.to_json(e6) == ReportBuilder.to_json(b6b["report"] as Dictionary) and ReportBuilder.to_markdown(e6) == ReportBuilder.to_markdown(b6b["report"] as Dictionary))
		ck("v6 Builder 不改快照/视图入参", _canon(snap6) == snap6_before and _canon(view6) == view6_before)
		ck("v6 R1/R2/R3 与 v7 旧域规则共有（有 city/grain/yield 三章）", _section(e6, "city_overview").size() > 0 and _section(e6, "grain_flow").size() > 0 and _section(e6, "yield_bridge").size() > 0)
	# 零值牛粮 bp=0 仍展示
	var b6z: Dictionary = _build(snap6z, view6z, scope6, "actual")
	if ok("v6 零牛粮 bp=0 快照生成报告", b6z):
		var ez: Dictionary = b6z["report"] as Dictionary
		var r6z: Dictionary = _section(ez, "opening_and_bonus_ledger")
		var zbon: Array = r6z["cattle_bonus_harvest"] as Array
		var zf: Array = zbon.filter(func(x): return int((x as Dictionary)["bp"]) == 0)
		ck("v6 R6 bp=0 牛粮事实保留可见且 stored_he/store_fact_id=0", zf.size() >= 1 and int((zf[0] as Dictionary)["bonus_he"]) == 0 and int((zf[0] as Dictionary)["stored_he"]) == 0 and int((zf[0] as Dictionary)["store_fact_id"]) == 0 and str((zf[0] as Dictionary)["pair_status"]) == "zero_value_retained")
		var r5z: Dictionary = _section(ez, "livestock_month")
		ck("v6 R5 bp=0 牛粮也在 livestock_month.cattle_bonus_harvest 列示", (r5z.get("cattle_bonus_harvest", []) as Array).any(func(x): return int((x as Dictionary).get("bp", -1)) == 0))
		ck("v6 R6 全零 stored bonus 仍通过旧 harvest 引用与其余配对封闭", bool(r6z.get("zero_value_facts_retained", false)))
	# 低分/全陈粮指标字段独立展示：从真实 diet 行检查 old_grain/freshness 字段存在
	var any_fresh: bool = false
	var freshness_fields_ok: bool = false
	if not e6.is_empty():
		freshness_fields_ok = true
		for rv in _section(e6, "diet_month")["rows"]:
			var r: Dictionary = rv as Dictionary
			if not r.has("old_grain_he") or not r.has("freshness_ratio_bp") or not r.has("grain_crop_kinds") or not r.has("diet_health_freshness_points") or int(r["old_grain_he"]) < 0 or int(r["freshness_ratio_bp"]) < 0 or int(r["freshness_ratio_bp"]) > 10000 or int(r["old_grain_he"]) > int(r["grain_he"]): freshness_fields_ok = false
			if (r["grain_crop_kinds"] as Array).size() == 1 or int(r["diet_health_diversity_points"]) < 20: any_fresh = true
	ck("v6 R4 展示陈粮/新鲜度与品类单一独立字段而不合成平均分", any_fresh and freshness_fields_ok)

	# v7
	var b7: Dictionary = _build(snap7, view7, scope7, "actual")
	if ok("v7 合法快照生成报告（不拒收）", b7):
		var e7: Dictionary = b7["report"] as Dictionary
		ck("v7 schema_version=7 且 report_version=w3-report-v1", int(e7.get("schema_version", 0)) == 7 and str(e7.get("report_version", "")) == "w3-report-v1")
		ck("v7 tables_hash=完整 v7 哈希（非 v6 子集）", str(e7["tables_hash"]) == str(view7["tables_hash"]) and str(e7["tables_hash"]) == EconomyLoader.hash_tables_v7(t7) and str(e7["tables_hash"]) != str(snap7["w3_extra"]["v6"]["tables_hash"]))
		ck("v7 R7=not_available 非 0/空对象、带冻结原因", _section(e7, "waterworks_summary") == {"status": "not_available", "reason": "W3_07_REPORT_SECTION_NOT_IMPLEMENTED_IN_W3_08_V1"})
		ck("v7 旧域章节 R1-R6/R8 正常（status=ok）", ["city_overview", "grain_flow", "yield_bridge", "diet_month", "livestock_month", "opening_and_bonus_ledger", "shortage_analysis"].all(func(k): return str(_section(e7, k).get("status", "")) == "ok"))
		ck("v7 报告 source/快照哈希/scope 正确", str(e7.get("source", "")) == "actual" and str(e7.get("snapshot_hash", "")) == _sha(_canon(snap7)) and e7["scope"]["region_ids"] == ["qin_qixi", "qin_weibei"])
		ck("v7 无假 R7 数值字段（不输出 rows/资产/受益数字）", not _section(e7, "waterworks_summary").has("rows") and not _section(e7, "waterworks_summary").has("assets"))

	# ===================== 4. v6/v7 表哈希与篡改 =====================
	print("-- [4] v6/v7 双哈希独立与 field_path --")
	_err("v6 视图 hash 错拒 field_path", _build(snap6, {"tables": view6["tables"], "tables_hash": "0".repeat(64)}, scope6), "E_REPORT_TABLES_HASH_MISMATCH", "tables_or_view.tables_hash")
	_err("v6 改表内容但不更新 hash 拒 field_path", _build(snap6, (func(): var tb: Dictionary = view6["tables"].duplicate(true); tb["diet_params"]["adult_male_monthly_ration_he"] = int(tb["diet_params"]["adult_male_monthly_ration_he"]) + 1; return {"tables": tb, "tables_hash": view6["tables_hash"]}).call(), scope6), "E_REPORT_TABLES_HASH_MISMATCH", "tables_or_view.tables_hash")
	_err("v6 改容器 w3_extra.v6.tables_hash 拒 field_path", _build((func(): var d: Dictionary = snap6.duplicate(true); d["w3_extra"]["v6"]["tables_hash"] = "1".repeat(64); return d).call(), view6, scope6), "E_REPORT_TABLES_HASH_MISMATCH", "w3_extra.v6.tables_hash")
	_err("v6 缺表拒 tables_hash 路径", _build(snap6, {"tables": (func(): var tb: Dictionary = view6["tables"].duplicate(true); tb.erase("livestock_params"); return tb).call(), "tables_hash": view6["tables_hash"]}, scope6), "E_REPORT_TABLES_HASH_MISMATCH", "tables_or_view.tables")
	_err("v7 视图 hash 错拒 field_path", _build(snap7, {"tables": view7["tables"], "tables_hash": "0".repeat(64)}, scope7), "E_REPORT_TABLES_HASH_MISMATCH", "tables_or_view.tables_hash")
	_err("v7 容器 waterworks_v1.tables_hash 错拒 field_path", _build((func(): var d: Dictionary = snap7.duplicate(true); d["w3_extra"]["waterworks_v1"]["tables_hash"] = "2".repeat(64); return d).call(), view7, scope7), "E_REPORT_TABLES_HASH_MISMATCH", "w3_extra.waterworks_v1.tables_hash")
	_err("v7 容器 v6.tables_hash 错拒 field_path", _build((func(): var d: Dictionary = snap7.duplicate(true); d["w3_extra"]["v6"]["tables_hash"] = "3".repeat(64); return d).call(), view7, scope7), "E_REPORT_TABLES_HASH_MISMATCH", "w3_extra.v6.tables_hash")
	_err("v7 两哈希互为替代（waterworks_v1 填 v6 子集 hash）拒", _build((func(): var d: Dictionary = snap7.duplicate(true); d["w3_extra"]["waterworks_v1"]["tables_hash"] = str(d["w3_extra"]["v6"]["tables_hash"]); return d).call(), view7, scope7), "E_REPORT_TABLES_HASH_MISMATCH", "w3_extra.waterworks_v1.tables_hash")
	_err("v7 两哈希互为替代（v6 填完整 v7 hash）拒", _build((func(): var d: Dictionary = snap7.duplicate(true); d["w3_extra"]["v6"]["tables_hash"] = str(d["w3_extra"]["waterworks_v1"]["tables_hash"]); return d).call(), view7, scope7), "E_REPORT_TABLES_HASH_MISMATCH", "w3_extra.v6.tables_hash")
	# 改 v6 子集表但只重算完整 v7 hash 与任务 hash，独立重算 v6 子集仍应拒
	var t7_full_bad: Dictionary = view7["tables"].duplicate(true)
	t7_full_bad["diet_params"]["adult_male_monthly_ration_he"] = int(t7_full_bad["diet_params"]["adult_male_monthly_ration_he"]) + 1
	var h7_bad: String = _sha(_canon(t7_full_bad))
	var snap7_badfull: Dictionary = snap7.duplicate(true)
	snap7_badfull["w3_extra"]["waterworks_v1"]["tables_hash"] = h7_bad
	_err("v7 改 v6 子集表并伪造完整 v7 两 hash 后，v6 冻结子集独立重算仍拒", _build(snap7_badfull, {"tables": t7_full_bad, "tables_hash": h7_bad}, scope7), "E_REPORT_TABLES_HASH_MISMATCH", "w3_extra.v6.tables_hash")

	# ===================== 5. v6 对账/字段负例 =====================
	print("-- [5] v6 报表对账与真实字段负例 --")
	var bad_h_seed: Dictionary = snap6.duplicate(true)
	var hi: int = _find_old_idx(bad_h_seed, "harvest_yield")
	if hi >= 0:
		var hfact: Dictionary = (bad_h_seed["economy"]["ledger"] as Array)[hi] as Dictionary
		var val_seed: Variant = hfact["seed_reserved_he"]
		hfact.erase("seed_reserved_he"); hfact["seed_used_he"] = val_seed
	_err("旧 harvest 留种字段改成 seed_used_he 拒 RECONCILE_MISMATCH", _build(bad_h_seed, view6, scope6), "E_REPORT_RECONCILE_MISMATCH")
	var bad_h_net: Dictionary = snap6.duplicate(true)
	var hi2: int = _find_old_idx(bad_h_net, "harvest_yield")
	if hi2 >= 0:
		var hf2: Dictionary = (bad_h_net["economy"]["ledger"] as Array)[hi2] as Dictionary
		var val_net: Variant = hf2["output_units"]
		hf2.erase("output_units"); hf2["v3_net_harvest_he"] = val_net
	_err("旧 harvest 无 output_units 仅改名 v3_net_harvest_he 拒 RECONCILE_MISMATCH", _build(bad_h_net, view6, scope6), "E_REPORT_RECONCILE_MISMATCH")
	var bad_r2: Dictionary = snap6.duplicate(true)
	bad_r2["economy"]["state"]["granaries"]["regions"]["qin_qixi"]["accounts"]["general"]["quantity_he"] = int(bad_r2["economy"]["state"]["granaries"]["regions"]["qin_qixi"]["accounts"]["general"]["quantity_he"]) + 1
	_err("v6 旧仓账余额与批次重算不一致拒 RECONCILE_MISMATCH", _build(bad_r2, view6, scope6), "E_REPORT_RECONCILE_MISMATCH")
	var bad_r4: Dictionary = snap6.duplicate(true)
	var di: int = _find_v6_idx(bad_r4, "diet_month")
	if di >= 0:
		var df: Dictionary = (bad_r4["w3_extra"]["v6"]["ledger"] as Array)[di] as Dictionary
		df["meat_eaten_he"] = int(df["meat_eaten_he"]) + 1
	_err("diet_month meat_eaten_he 与重算不一致拒 RECONCILE_MISMATCH", _build(bad_r4, view6, scope6), "E_REPORT_RECONCILE_MISMATCH")
	var bad_r5: Dictionary = snap6.duplicate(true)
	var li: int = _find_v6_idx(bad_r5, "livestock_month")
	if li >= 0:
		var lf: Dictionary = (bad_r5["w3_extra"]["v6"]["ledger"] as Array)[li] as Dictionary
		lf["meat_after_production_he"] = int(lf["meat_after_production_he"]) + 1
	_err("livestock_month 肉池/肉产重算不闭合拒 RECONCILE_MISMATCH", _build(bad_r5, view6, scope6), "E_REPORT_RECONCILE_MISMATCH")
	var bad_r6: Dictionary = snap6.duplicate(true)
	var bi: int = _find_v6_idx(bad_r6, "cattle_bonus_harvest")
	if bi >= 0:
		var bf: Dictionary = (bad_r6["w3_extra"]["v6"]["ledger"] as Array)[bi] as Dictionary
		bf["store_fact_id"] = 0
	_err("cattle_bonus_harvest 错配/丢失 store_fact_id 拒 RECONCILE_MISMATCH", _build(bad_r6, view6, scope6), "E_REPORT_RECONCILE_MISMATCH")
	var bad_r6o: Dictionary = snap6.duplicate(true)
	var oi: int = _find_v6_idx(bad_r6o, "opening_food")
	if oi >= 0:
		var of: Dictionary = (bad_r6o["w3_extra"]["v6"]["ledger"] as Array)[oi] as Dictionary
		of["shortfall_he"] = int(of["shortfall_he"]) + 1
	_err("opening_food 算术不闭合拒 RECONCILE_MISMATCH", _build(bad_r6o, view6, scope6), "E_REPORT_RECONCILE_MISMATCH")
	# R4 引用的 withdrawal 明细严格重算负例 A1-A4（运行态测试复审 P1-1）
	var a1i: int = -1
	var a2i: int = -1
	for i in range((snap6["w3_extra"]["v6"]["ledger"] as Array).size()):
		var df0: Dictionary = (snap6["w3_extra"]["v6"]["ledger"] as Array)[i] as Dictionary
		if str(df0.get("kind", "")) == "diet_month" and str(df0.get("region_id", "")) == "qin_qixi" and int(df0.get("month", 0)) == 1: a1i = i
		if str(df0.get("kind", "")) == "diet_month" and str(df0.get("region_id", "")) == "qin_qixi" and int(df0.get("month", 0)) == 2: a2i = i
	var a1fid: int = int((snap6["w3_extra"]["v6"]["ledger"] as Array)[a1i].get("fact_id", 0)) if a1i >= 0 else 0
	var a1: Dictionary = snap6.duplicate(true)
	if a1i >= 0:
		var a1f: Dictionary = (a1["w3_extra"]["v6"]["ledger"] as Array)[a1i] as Dictionary
		a1f["grain_crop_kinds"] = ["hemp", "millet"]; a1f["diet_health_after"] = 76
		a1["economy"]["state"]["regions"]["qin_qixi"]["diet_health"] = 76
		_err("A1 虚构可食种类含 hemp（同步伪造 health=76）拒 RECONCILE grain_crop_kinds", _build(a1, view6, scope6), "E_REPORT_RECONCILE_MISMATCH", "w3_extra.v6.ledger[%d].grain_crop_kinds" % a1fid)
	var a2: Dictionary = snap6.duplicate(true)
	if a1i >= 0:
		var a2f: Dictionary = (a2["w3_extra"]["v6"]["ledger"] as Array)[a1i] as Dictionary
		a2f["grain_crop_kinds"] = ["millet", "millet"]; a2f["diet_health_after"] = 76
		a2["economy"]["state"]["regions"]["qin_qixi"]["diet_health"] = 76
		_err("A2 重复项当两种作物（同步伪造 health=76）拒 RECONCILE grain_crop_kinds", _build(a2, view6, scope6), "E_REPORT_RECONCILE_MISMATCH", "w3_extra.v6.ledger[%d].grain_crop_kinds" % a1fid)
	var a3: Dictionary = snap6.duplicate(true)
	if a1i >= 0:
		var a3f: Dictionary = (a3["w3_extra"]["v6"]["ledger"] as Array)[a1i] as Dictionary
		a3f["old_grain_he"] = 1374; a3f["diet_health_after"] = 65
		a3["economy"]["state"]["regions"]["qin_qixi"]["diet_health"] = 65
		_err("A3 自报 old_grain_he=1374 但批次 age_days=0（同步伪造 health=65）拒 RECONCILE old_grain_he", _build(a3, view6, scope6), "E_REPORT_RECONCILE_MISMATCH", "w3_extra.v6.ledger[%d].old_grain_he" % a1fid)
	var a4: Dictionary = snap6.duplicate(true)
	if a1i >= 0:
		var a4f: Dictionary = (a4["w3_extra"]["v6"]["ledger"] as Array)[a1i] as Dictionary
		a4f["grain_general_he"] = 0; a4f["grain_relief_he"] = int(a4f["grain_he"])
		_err("A4 把 general 支取金额改称全来自 relief 拒 RECONCILE grain_general_he", _build(a4, view6, scope6), "E_REPORT_RECONCILE_MISMATCH", "w3_extra.v6.ledger[%d].grain_general_he" % a1fid)
	var a5: Dictionary = snap6.duplicate(true)
	if a1i >= 0:
		var a5f: Dictionary = (a5["w3_extra"]["v6"]["ledger"] as Array)[a1i] as Dictionary
		var wids0: Array = (a5f["withdrawal_fact_ids"] as Array).duplicate()
		if wids0.size() > 0: (a5f["withdrawal_fact_ids"] as Array).append(wids0[0])
		_err("A5 diet_month 重复引用同一 withdrawal fact_id 拒 RECONCILE withdrawal_fact_ids", _build(a5, view6, scope6), "E_REPORT_RECONCILE_MISMATCH", "w3_extra.v6.ledger[%d].withdrawal_fact_ids" % a1fid)
	var a6: Dictionary = snap6.duplicate(true)
	if a1i >= 0 and a2i >= 0:
		var wids1: Array = ((snap6["w3_extra"]["v6"]["ledger"] as Array)[a1i] as Dictionary)["withdrawal_fact_ids"] as Array
		((a6["w3_extra"]["v6"]["ledger"] as Array)[a2i] as Dictionary)["withdrawal_fact_ids"] = wids1.duplicate()
		_err("A6 同一 withdrawal 被第二个月 diet_month 重复引用拒 RECONCILE withdrawal_fact_ids", _build(a6, view6, scope6), "E_REPORT_RECONCILE_MISMATCH", "w3_extra.v6.ledger[%d].withdrawal_fact_ids" % int((snap6["w3_extra"]["v6"]["ledger"] as Array)[a2i].get("fact_id", 0)))
	# 缺字段/坏引用
	var bad_missing: Dictionary = snap6.duplicate(true)
	bad_missing["economy"].erase("next_fact_id")
	_err("v6 economy 缺 next_fact_id 拒 SNAPSHOT_MALFORMED", _build(bad_missing, view6, scope6), "E_REPORT_SNAPSHOT_MALFORMED")
	var bad_kind: Dictionary = snap6.duplicate(true)
	bad_kind["w3_extra"]["v6"]["ledger"].append({"fact_id": (bad_kind["w3_extra"]["v6"]["ledger"] as Array).size() + 1, "kind": "unknown_v6_fact", "region_id": "qin_qixi", "year": -770, "month": 1, "day": 1})
	bad_kind["w3_extra"]["v6"]["next_fact_id"] = (bad_kind["w3_extra"]["v6"]["ledger"] as Array).size() + 1
	_err("v6 范围未知 kind 拒 UNSUPPORTED_FACT_KIND", _build(bad_kind, view6, scope6), "E_REPORT_UNSUPPORTED_FACT_KIND")

	# ===================== 6. Runner =====================
	print("-- [6] ScenarioRunner AC-11 B/C/D、隔离与非法干预 --")
	var h_orig: String = _sha(_canon(snap0))
	var snap0_text_before: String = _canon(snap0)
	var view0_text_before: String = _canon(view0)
	var step_b: Array = [{"op": "economy_request", "args": {"kind": "set_fallow", "region_id": "qin_qixi", "plot_id": "qin_qixi_p01"}}]
	var res_b: Dictionary = ScenarioRunner.run_v6(snap0, view0, step_b, 30, SCOPE_A)
	var res_c: Dictionary = ScenarioRunner.run_v6(snap0, view0, [{"op": "economy_request", "args": {"kind": "set_livestock", "region_id": "qin_qixi", "animal": "pig", "count": 20}}], 30, SCOPE_A)
	var res_d: Dictionary = ScenarioRunner.run_v6(snap1, view1, [{"op": "economy_request", "args": {"kind": "sow", "region_id": "qin_qixi", "plot_id": "qin_qixi_p01", "crop_id": "millet", "area_mu": 1}}], 30, _scope("-770-02", "-770-03"))
	for item in [["B set_fallow", res_b], ["C set_livestock", res_c], ["D sow", res_d]]:
		var nm: String = str(item[0]); var rr: Dictionary = item[1] as Dictionary
		var want_orig: String = _sha(_canon(snap1)) if nm.begins_with("D") else h_orig
		if ok("Runner 案例 " + nm, rr):
			ck("Runner %s：validation/原哈希/scenario source/步骤记录正确" % nm, str(rr.get("validation", "")) == "from_snapshot_v6" and str(rr.get("original_hash", "")) == want_orig and str(rr.get("control_report", {}).get("source", "")) == "scenario" and str(rr.get("experiment_report", {}).get("source", "")) == "scenario" and (rr.get("steps", []) as Array).size() == 1 and bool((rr.get("steps", []) as Array)[0].get("result_ok", false)) and ((rr.get("steps", []) as Array)[0].get("fact_ids_added", []) as Array).size() >= 1)
			ck("Runner %s：steps 含前后时钟/规范化参数/结果，且控制≠实验哈希" % nm, (rr["steps"][0] as Dictionary).has("before_clock") and (rr["steps"][0] as Dictionary).has("after_clock") and (rr["steps"][0] as Dictionary).has("normalized_args") and str(rr.get("control_hash", "")) != str(rr.get("experiment_hash", "")) and str(rr.get("experiment_id", "")).begins_with("w3-exp-"))
			ck("Runner %s：失败未返回半份结论的字段集完整" % nm, rr.has("control_report") and rr.has("experiment_report") and rr.has("horizon_days") and not rr.has("partial") and str(rr.get("control_report", {}).get("report_version", "")) == "w3-report-v1" and str(rr.get("experiment_report", {}).get("report_version", "")) == "w3-report-v1")
	ck("Runner B 步骤 op/kind 正确", bool(res_b.get("ok", false)) and str((res_b["steps"][0] as Dictionary)["normalized_args"]["kind"]) == "set_fallow" and str((res_b["steps"][0] as Dictionary)["op"]) == "set_fallow")
	ck("Runner C 步骤 op/kind 正确", bool(res_c.get("ok", false)) and str((res_c["steps"][0] as Dictionary)["normalized_args"]["kind"]) == "set_livestock" and str((res_c["steps"][0] as Dictionary)["op"]) == "set_livestock")
	ck("Runner D 步骤 op/kind 正确", bool(res_d.get("ok", false)) and str((res_d["steps"][0] as Dictionary)["normalized_args"]["kind"]) == "sow" and str((res_d["steps"][0] as Dictionary)["op"]) == "sow")
	ck("Runner 成功案例必有 control_hash != experiment_hash", bool(res_b.get("ok", false)) and bool(res_c.get("ok", false)) and bool(res_d.get("ok", false)) and str(res_b["control_hash"]) != str(res_b["experiment_hash"]) and str(res_c["control_hash"]) != str(res_c["experiment_hash"]) and str(res_d["control_hash"]) != str(res_d["experiment_hash"]))
	var r_empty: Dictionary = ScenarioRunner.run_v6(snap0, view0, [], 30, SCOPE_A)
	_err("Runner 空干预数组拒 E_SCENARIO_INTERVENTION_REJECTED", r_empty, "E_SCENARIO_INTERVENTION_REJECTED")
	ck("Runner 空干预在 validate_intervention 拒、无报告、原快照不变", str(r_empty.get("stage", "")) == "validate_intervention" and not r_empty.has("experiment_report") and not r_empty.has("control_report") and bool(r_empty.get("original_unchanged", false)) and _canon(snap0) == snap0_text_before)
	var r_noop: Dictionary = ScenarioRunner.run_v6(snap0, view0, [{"op": "economy_request", "args": {"kind": "set_livestock", "region_id": "qin_qixi", "animal": "pig", "count": 32}}], 30, SCOPE_A)
	_err("Runner 同值 set_livestock(pig=32) 无效果拒 E_SCENARIO_NO_EFFECT", r_noop, "E_SCENARIO_NO_EFFECT")
	ck("Runner 无效果不返回半份报告且原快照不变", str(r_noop.get("stage", "")) == "check_effect" and not r_noop.has("experiment_report") and not r_noop.has("control_report") and bool(r_noop.get("original_unchanged", false)) and _canon(snap0) == snap0_text_before)
	ck("Runner 运行后原快照与 tables 视图逐字未变", _canon(snap0) == snap0_text_before and _canon(view0) == view0_text_before and _sha(_canon(snap0)) == h_orig)
	# 独立重算控制/实验，验证不共享可变引用
	if bool(res_b.get("ok", false)):
		var ctrl_r: Dictionary = EconomySession.from_snapshot_v6(snap0.duplicate(true), reg.duplicate(true), t6.duplicate(true))
		var exp_r: Dictionary = EconomySession.from_snapshot_v6(snap0.duplicate(true), reg.duplicate(true), t6.duplicate(true))
		if ok("Runner 隔离：独立 from_snapshot_v6 建控制克隆", ctrl_r) and ok("Runner 隔离：独立 from_snapshot_v6 建实验克隆", exp_r):
			var cc: RefCounted = ctrl_r["session"]; var ce: RefCounted = exp_r["session"]
			ck("Runner 隔离：控制克隆初始哈希=原哈希，实验初始=原哈希", _sha(_canon(cc.snapshot())) == h_orig and _sha(_canon(ce.snapshot())) == h_orig)
			ck("Runner 隔离：实验请求成功", ok("Runner 隔离：独立实验 set_fallow", ce.economy_request({"kind": "set_fallow", "region_id": "qin_qixi", "plot_id": "qin_qixi_p01"})))
			ck("Runner 隔离：独立控制 run_days(30) 成功", ok("Runner 隔离：独立控制 run_days", cc.run_days(30)))
			ck("Runner 隔离：独立实验 run_days(30) 成功", ok("Runner 隔离：独立实验 run_days", ce.run_days(30)))
			ck("Runner 隔离：独立重算 control_hash 相等", _sha(_canon(cc.snapshot())) == str(res_b["control_hash"]))
			ck("Runner 隔离：独立重算 experiment_hash 相等", _sha(_canon(ce.snapshot())) == str(res_b["experiment_hash"]))
			ck("Runner 隔离：实验/控制快照不同，独立快照仍不共享", _canon(cc.snapshot()) != _canon(ce.snapshot()) and _sha(_canon(snap0)) == h_orig)
	# 反事实报告不能当实际报告
	var actual0_res: Dictionary = _build(snap0, view0, _scope("-770-01", "-770-01"), "actual")
	ck("Runner 报告 source 强制 scenario 不入 actual", bool(res_b.get("ok", false)) and str(res_b["control_report"]["source"]) == "scenario" and str(res_b["experiment_report"]["source"]) == "scenario" and bool(actual0_res.get("ok", false)) and str((actual0_res.get("report", {}) as Dictionary).get("source", "")) == "actual")
	# 非法版本/参数/白名单
	_err("Runner 拒 v4 快照 E_SCENARIO_SCHEMA_UNSUPPORTED", ScenarioRunner.run_v6(snap4, view4, step_b, 5, scope4), "E_SCENARIO_SCHEMA_UNSUPPORTED")
	_err("Runner 拒 v7 快照 E_SCENARIO_SCHEMA_UNSUPPORTED", ScenarioRunner.run_v6(snap7, view7, step_b, 5, scope7), "E_SCENARIO_SCHEMA_UNSUPPORTED")
	_err("Runner 拒 horizon=0 E_SCENARIO_INTERVENTION_REJECTED", ScenarioRunner.run_v6(snap0, view0, step_b, 0, SCOPE_A), "E_SCENARIO_INTERVENTION_REJECTED")
	_err("Runner 拒 horizon 非整数 E_SCENARIO_INTERVENTION_REJECTED", ScenarioRunner.run_v6(snap0, view0, step_b, "5", SCOPE_A), "E_SCENARIO_INTERVENTION_REJECTED")
	_err("Runner 拒非法 report_scope E_REPORT_SCOPE_INVALID", ScenarioRunner.run_v6(snap0, view0, step_b, 5, {"kind": "nation", "from_ym": "-770-02", "to_ym": "-770-01"}), "E_REPORT_SCOPE_INVALID")
	_err("Runner 拒绝视图 tables_hash 不一致", ScenarioRunner.run_v6(snap0, {"tables": view0["tables"], "tables_hash": "0".repeat(64)}, step_b, 5, SCOPE_A), "E_REPORT_TABLES_HASH_MISMATCH", "tables_or_view.tables_hash")
	_err("Runner 拒绝 intervention 非数组", ScenarioRunner.run_v6(snap0, view0, {"op": "set_fallow"}, 5, SCOPE_A), "E_SCENARIO_INTERVENTION_REJECTED")
	for badop in ["store", "earmark", "withdraw", "settle_month", "stocktake", "run_days", "run_day", "_stage_production"]:
		var rbadop: Dictionary = ScenarioRunner.run_v6(snap0, view0, [{"op": badop, "args": {"region_id": "qin_qixi"}}], 5, SCOPE_A)
		_err("Runner 白名单拒 op=%s" % badop, rbadop, "E_SCENARIO_INTERVENTION_REJECTED")
		ck("Runner 拒 op=%s 带 step_index=0 且不返回报告" % badop, int(rbadop.get("step_index", -1)) == 0 and not rbadop.has("experiment_report") and not rbadop.has("control_report") and bool(rbadop.get("original_unchanged", false)))
	_err("Runner 拒干预携带内部字段 rng", ScenarioRunner.run_v6(snap0, view0, [{"op": "set_fallow", "args": {"region_id": "qin_qixi", "plot_id": "qin_qixi_p01", "rng": 1}}], 5, SCOPE_A), "E_SCENARIO_INTERVENTION_REJECTED")
	_err("Runner 拒步骤 op 与 kind 不一致", ScenarioRunner.run_v6(snap0, view0, [{"op": "set_fallow", "args": {"kind": "sow", "region_id": "qin_qixi", "plot_id": "qin_qixi_p01"}}], 5, SCOPE_A), "E_SCENARIO_INTERVENTION_REJECTED")
	_err("Runner 拒绝合法 op 但规则越界（set_livestock pig=999）", ScenarioRunner.run_v6(snap0, view0, [{"op": "economy_request", "args": {"kind": "set_livestock", "region_id": "qin_qixi", "animal": "pig", "count": 999}}], 5, SCOPE_A), "E_SCENARIO_INTERVENTION_REJECTED")
	var nth: Dictionary = ScenarioRunner.run_v6(snap0, view0, [{"op": "economy_request", "args": {"kind": "set_fallow", "region_id": "qin_qixi", "plot_id": "qin_qixi_p01"}}, {"op": "economy_request", "args": {"kind": "set_livestock", "region_id": "qin_qixi", "animal": "pig", "count": 999}}], 5, SCOPE_A)
	_err("Runner 第 n 步非法整次失败 E_SCENARIO_INTERVENTION_REJECTED", nth, "E_SCENARIO_INTERVENTION_REJECTED")
	ck("Runner 第 n 步非法：step_index=1、失败不返回半份实验报告、原输入不变", int(nth.get("step_index", -1)) == 1 and not nth.has("experiment_report") and not nth.has("control_report") and not nth.has("steps") and bool(nth.get("original_unchanged", false)) and str(nth.get("stage", "")) == "apply_intervention" and _canon(snap0) == snap0_text_before and _canon(view0) == view0_text_before)
	# 原快照被篡改时 fail-closed 在运行任何步骤之前
	var bad_snap: Dictionary = snap0.duplicate(true)
	var obi: int = _find_old_idx(bad_snap, "store")
	if obi >= 0:
		(bad_snap["economy"]["ledger"] as Array)[obi]["qty_he"] = int((bad_snap["economy"]["ledger"] as Array)[obi]["qty_he"]) + 1
		var rbadsnap: Dictionary = ScenarioRunner.run_v6(bad_snap, view0, step_b, 5, SCOPE_A)
		_err("Runner 原快照不可信重演失败 E_SCENARIO_REPLAY_REJECTED", rbadsnap, "E_SCENARIO_REPLAY_REJECTED")
		ck("Runner 原快照失败在 validate_original、无半份报告", str(rbadsnap.get("stage", "")) == "validate_original" and not rbadsnap.has("experiment_report") and not rbadsnap.has("control_report"))
	# Runner 接受等价步骤 shorthand（无 op 的 kind）
	var rshort: Dictionary = ScenarioRunner.run_v6(snap1, view1, [{"kind": "sow", "region_id": "qin_qixi", "plot_id": "qin_qixi_p01", "crop_id": "millet", "area_mu": 1}], 30, _scope("-770-02", "-770-03"))
	ck("Runner 接受公开 kind 简写 steps 且与显式 op 一致", bool(rshort.get("ok", false)) and str((rshort["steps"][0] as Dictionary)["op"]) == "sow")
	# markdown 基本语义
	if not e6.is_empty():
		var md6: String = ReportBuilder.to_markdown(e6)
		ck("v6 Markdown 由同一 envelope 生成、含 R1-R8 章节与解释性标签", md6.contains("grain_flow") and md6.contains("岁末未保护补粮") and md6.contains("opening_and_bonus_ledger") and md6.contains("not_available") and md6.length() > 1000)
	var r8t1: Dictionary = ReportBuilder.analyze_shortage(e6, e6.get("scope", {}))
	var r8t2: Dictionary = ReportBuilder.analyze_shortage(e6, e6.get("scope", {}))
	ck("analyze_shortage 是纯函数（同 envelope 两次结果规范文本相同）", _canon(r8t1) == _canon(r8t2))

	# ===================== 7. 第二轮设计复审 P1：R6 锚点与 R5 羊毛闭包 =====================
	print("-- [7] 第二轮设计复审：R6 opening 锚点/reason、R5 羊毛人口需求与跨月链 --")
	var d_open_missing: Dictionary = snap6.duplicate(true)
	var of_missing: Dictionary = _v6_fact_ref(d_open_missing, "opening_food")
	var of_missing_id: int = int(of_missing.get("fact_id", -1))
	of_missing.erase("after_old_fact_id")
	_err("R6 opening_food 缺 after_old_fact_id 拒 SNAPSHOT_MALFORMED", _build(d_open_missing, view6, scope6), "E_REPORT_SNAPSHOT_MALFORMED", "w3_extra.v6.ledger[%d].after_old_fact_id" % of_missing_id)
	var d_open_wrong: Dictionary = snap6.duplicate(true)
	var of_wrong: Dictionary = _v6_fact_ref(d_open_wrong, "opening_food")
	var of_wrong_id: int = int(of_wrong.get("fact_id", -1))
	of_wrong["after_old_fact_id"] = 999999
	_err("R6 opening_food after_old_fact_id 错锚 999999 拒 RECONCILE", _build(d_open_wrong, view6, scope6), "E_REPORT_RECONCILE_MISMATCH", "w3_extra.v6.ledger[%d].after_old_fact_id" % of_wrong_id)
	var d_open_reason: Dictionary = snap6.duplicate(true)
	var of_reason: Dictionary = _v6_fact_ref(d_open_reason, "opening_food")
	var of_reason_id: int = int(of_reason.get("fact_id", -1))
	of_reason["reason"] = "nonsense"
	_err("R6 opening_food reason=nonsense 拒 RECONCILE", _build(d_open_reason, view6, scope6), "E_REPORT_RECONCILE_MISMATCH", "w3_extra.v6.ledger[%d].reason" % of_reason_id)

	var d_wn: Dictionary = snap6.duplicate(true)
	var f_wn: Dictionary = _v6_fact_ref(d_wn, "livestock_month", "qin_qixi", 11)
	var wn_id: int = int(f_wn.get("fact_id", -1))
	var wb0: int = int(f_wn.get("wool_stock_before_winter_units", 0))
	f_wn["winter_wool_need_units"] = 1
	f_wn["winter_wool_consumed_units"] = mini(wb0, 1)
	f_wn["winter_wool_shortfall_units"] = 1 - mini(wb0, 1)
	f_wn["wool_stock_after_units"] = wb0 - mini(wb0, 1)
	_err("R5 冬月 wool need 篡改为 1 并同步 consumed/shortfall/after 仍被人口重算拒", _build(d_wn, view6, scope6), "E_REPORT_RECONCILE_MISMATCH", "w3_extra.v6.ledger[%d].winter_wool_need_units" % wn_id)
	for bad_nw in ["winter_wool_need_units", "winter_wool_consumed_units", "winter_wool_shortfall_units"]:
		var d_nw: Dictionary = snap6.duplicate(true)
		var f_nw: Dictionary = _v6_fact_ref(d_nw, "livestock_month", "qin_qixi", 1)
		var nw_id: int = int(f_nw.get("fact_id", -1))
		f_nw[bad_nw] = 1
		_err("R5 非冬季 %s 非 0 拒 RECONCILE" % bad_nw, _build(d_nw, view6, scope6), "E_REPORT_RECONCILE_MISMATCH", "w3_extra.v6.ledger[%d].%s" % [nw_id, bad_nw])
	var d_wb: Dictionary = snap6.duplicate(true)
	var f_wb: Dictionary = _v6_fact_ref(d_wb, "livestock_month", "qin_qixi", 11)
	var wb_id: int = int(f_wb.get("fact_id", -1))
	f_wb["wool_stock_before_winter_units"] = int(f_wb["wool_stock_before_winter_units"]) + 1
	_err("R5 羊毛月初存量与上月月末+新增不闭合拒 RECONCILE", _build(d_wb, view6, scope6), "E_REPORT_RECONCILE_MISMATCH", "w3_extra.v6.ledger[%d].wool_stock_before_winter_units" % wb_id)
	var d_wa: Dictionary = snap6.duplicate(true)
	var f_wa: Dictionary = _v6_fact_ref(d_wa, "livestock_month", "qin_qixi", 1)
	var wa_id: int = int(f_wa.get("fact_id", -1))
	f_wa["wool_stock_after_units"] = int(f_wa["wool_stock_after_units"]) + 1
	_err("R5 羊毛月末存量与月初+新增-民用扣减不闭合拒 RECONCILE", _build(d_wa, view6, scope6), "E_REPORT_RECONCILE_MISMATCH", "w3_extra.v6.ledger[%d].wool_stock_after_units" % wa_id)
	var d_wf: Dictionary = snap6.duplicate(true)
	d_wf["w3_extra"]["v6"]["state"]["regions"]["qin_qixi"]["strategic_resources"]["wool_units"] = int(d_wf["w3_extra"]["v6"]["state"]["regions"]["qin_qixi"]["strategic_resources"]["wool_units"]) + 1
	_err("R5 最终羊毛库存与末月月末羊毛不闭合拒 RECONCILE", _build(d_wf, view6, scope6), "E_REPORT_RECONCILE_MISMATCH", "w3_extra.v6.state.regions.qin_qixi.strategic_resources.wool_units")

	# ===================== 8. 第二轮测试复审 P1：Builder 旧账伪造与反向引用 =====================
	print("-- [8] 第二轮测试复审：旧账来源/反向引用/批次对账 --")
	var d_init: Dictionary = snap6.duplicate(true)
	var init_id: int = (d_init["economy"]["ledger"] as Array).size() + 1
	(d_init["economy"]["ledger"] as Array).append({"fact_id": init_id, "kind": "store", "region_id": "qin_qixi", "date": {"year": -770, "month": 1, "day": 1}, "account": "general", "crop_id": "wheat", "qty_he": 1000, "reason": "initial", "source_fact_id": 0})
	d_init["economy"]["next_fact_id"] = init_id + 1
	d_init["economy"]["state"]["granaries"]["regions"]["qin_qixi"]["accounts"]["general"]["quantity_he"] = int(d_init["economy"]["state"]["granaries"]["regions"]["qin_qixi"]["accounts"]["general"]["quantity_he"]) + 1000
	_err("旧账追加 store(reason=initial) 拒 UNSUPPORTED_FACT_KIND reason", _build(d_init, view6, scope6), "E_REPORT_UNSUPPORTED_FACT_KIND", "economy.ledger[%d].reason" % init_id)
	var d_stock: Dictionary = snap6.duplicate(true)
	var stock_id: int = (d_stock["economy"]["ledger"] as Array).size() + 1
	(d_stock["economy"]["ledger"] as Array).append({"fact_id": stock_id, "kind": "stocktake_surplus", "region_id": "qin_qixi", "date": {"year": -770, "month": 1, "day": 1}, "qty_he": 777})
	d_stock["economy"]["next_fact_id"] = stock_id + 1
	d_stock["economy"]["state"]["granaries"]["regions"]["qin_qixi"]["accounts"]["general"]["quantity_he"] = int(d_stock["economy"]["state"]["granaries"]["regions"]["qin_qixi"]["accounts"]["general"]["quantity_he"]) + 777
	_err("旧账追加 stocktake_surplus qty777 拒 UNSUPPORTED_FACT_KIND kind", _build(d_stock, view6, scope6), "E_REPORT_UNSUPPORTED_FACT_KIND", "economy.ledger[%d].kind" % stock_id)
	var d_unref_lots: Dictionary = snap6.duplicate(true)
	var unref_lots_id: int = _append_unreferenced_withdraw(d_unref_lots, false)
	_err("旧账追加未引用 withdrawal 且账户同步但 lots 未同步拒 RECONCILE lots", _build(d_unref_lots, view6, scope6), "E_REPORT_RECONCILE_MISMATCH", "economy.state.granaries.regions.qin_qixi.lots")
	var d_unref: Dictionary = snap6.duplicate(true)
	var unref_id: int = _append_unreferenced_withdraw(d_unref, true)
	_err("旧账追加未引用 withdrawal（账户与 lots 同步）R4 反向引用拒", _build(d_unref, view6, scope6), "E_REPORT_RECONCILE_MISMATCH", "economy.ledger[%d]" % unref_id)
	var d_unref2: Dictionary = snap6.duplicate(true)
	var unref2_id: int = _append_unreferenced_withdraw(d_unref2, true)
	var _unref2_id2: int = _append_unreferenced_withdraw(d_unref2, true)
	_err("旧账追加两条未引用 withdrawal 仍逐条反向引用拒", _build(d_unref2, view6, scope6), "E_REPORT_RECONCILE_MISMATCH", "economy.ledger[%d]" % unref2_id)

	# ===================== 9. 第二轮测试复审 P1：Runner 语义效果判据 =====================
	print("-- [9] 第二轮测试复审：Runner 净零往返/同值两步无报告语义效果拒 --")
	var st32: Dictionary = {"op": "economy_request", "args": {"kind": "set_livestock", "region_id": "qin_qixi", "animal": "pig", "count": 32}}
	var st21: Dictionary = {"op": "economy_request", "args": {"kind": "set_livestock", "region_id": "qin_qixi", "animal": "pig", "count": 21}}
	var st40: Dictionary = {"op": "economy_request", "args": {"kind": "set_livestock", "region_id": "qin_qixi", "animal": "pig", "count": 40}}
	var r_rt1: Dictionary = ScenarioRunner.run_v6(snap0, view0, [st21, st32], 30, SCOPE_A)
	_err("Runner 去→回 pig 21→32 净零往返拒 E_SCENARIO_NO_EFFECT", r_rt1, "E_SCENARIO_NO_EFFECT")
	ck("Runner 去→回：历史哈希可不同但 diff_sections 为空在 check_effect 拒、无报告原输入不变", str(r_rt1.get("stage", "")) == "check_effect" and str(r_rt1.get("control_hash", "")) != str(r_rt1.get("experiment_hash", "")) and str(r_rt1.get("message", "")).contains("报告语义") and not r_rt1.has("experiment_report") and not r_rt1.has("control_report") and bool(r_rt1.get("original_unchanged", false)) and _canon(snap0) == snap0_text_before, "stage=%s msg=%s" % [str(r_rt1.get("stage", "")), str(r_rt1.get("message", ""))])
	var r_rt2: Dictionary = ScenarioRunner.run_v6(snap0, view0, [st40, st32], 30, SCOPE_A)
	_err("Runner 加→减 pig 40→32 净零往返拒 E_SCENARIO_NO_EFFECT", r_rt2, "E_SCENARIO_NO_EFFECT")
	ck("Runner 加→减：历史哈希不同但报告无章节差异被语义判据拒、无报告原输入不变", str(r_rt2.get("stage", "")) == "check_effect" and str(r_rt2.get("control_hash", "")) != str(r_rt2.get("experiment_hash", "")) and str(r_rt2.get("message", "")).contains("报告语义") and not r_rt2.has("experiment_report") and not r_rt2.has("control_report") and bool(r_rt2.get("original_unchanged", false)) and _canon(snap0) == snap0_text_before)
	var r_same2: Dictionary = ScenarioRunner.run_v6(snap0, view0, [st32, st32], 30, SCOPE_A)
	_err("Runner 同值两步 pig 32→32→32 无新增事实拒 E_SCENARIO_NO_EFFECT", r_same2, "E_SCENARIO_NO_EFFECT")
	ck("Runner 同值两步：any_added 判据仍保留（check_effect、无报告、原输入不变）", str(r_same2.get("stage", "")) == "check_effect" and not r_same2.has("experiment_report") and not r_same2.has("control_report") and bool(r_same2.get("original_unchanged", false)) and _canon(snap0) == snap0_text_before)
	ck("Runner 成功反事实报告携带非空 diff_sections", bool(res_c.get("ok", false)) and res_c.has("diff_sections") and (res_c.get("diff_sections", []) as Array).size() > 0 and bool(res_b.get("ok", false)) and (res_b.get("diff_sections", []) as Array).size() > 0)
	ck("Runner 净零负例后原快照/tables 仍逐字未变", _canon(snap0) == snap0_text_before and _canon(view0) == view0_text_before and _sha(_canon(snap0)) == h_orig)

	_finish()

func _v6_fact_ref(snap: Dictionary, kind: String, rid: String = "", month: int = 0) -> Dictionary:
	for fv in ((snap.get("w3_extra", {}) as Dictionary).get("v6", {}) as Dictionary).get("ledger", []) as Array:
		if typeof(fv) != TYPE_DICTIONARY: continue
		var f: Dictionary = fv as Dictionary
		if str(f.get("kind", "")) != kind: continue
		if rid != "" and str(f.get("region_id", "")) != rid: continue
		if month != 0 and int(f.get("month", 0)) != month: continue
		return f
	return {}

func _append_unreferenced_withdraw(snap: Dictionary, sync_lots: bool) -> int:
	var led: Array = snap["economy"]["ledger"] as Array
	var src: Dictionary = {}
	for fv in led:
		if typeof(fv) == TYPE_DICTIONARY and str(fv.get("kind", "")) == "withdrawal" and str(fv.get("account", "")) == "general" and str(fv.get("reason", "")) == "food":
			src = fv as Dictionary
			break
	if src.is_empty(): return -1
	var rid: String = str(src["region_id"])
	var g: Dictionary = snap["economy"]["state"]["granaries"]["regions"][rid] as Dictionary
	var acc: Dictionary = g["accounts"]["general"] as Dictionary
	var lots: Array = g["lots"] as Array
	var crop: String = "wheat"
	for lv in lots:
		if typeof(lv) == TYPE_DICTIONARY and str(lv.get("account", "")) == "general" and int(lv.get("quantity_he", 0)) >= 1000:
			crop = str(lv["crop_id"])
			break
	var nf: Dictionary = src.duplicate(true)
	var fid: int = led.size() + 1
	var before: int = int(acc["quantity_he"])
	nf["fact_id"] = fid
	nf["qty_he"] = 1000
	nf["crop_candidates"] = [crop]
	nf["withdrawals"] = [{"crop_id": crop, "quantity_he": 1000, "age_days": 0, "lot_id": 0, "source_fact_id": 0, "stored_day": 0}]
	nf["total_before_he"] = before
	nf["total_after_he"] = before - 1000
	led.append(nf)
	snap["economy"]["next_fact_id"] = fid + 1
	acc["quantity_he"] = before - 1000
	if sync_lots:
		var rem: int = 1000
		for i in range(lots.size() - 1, -1, -1):
			var lot: Dictionary = lots[i] as Dictionary
			if str(lot.get("account", "")) != "general" or str(lot.get("crop_id", "")) != crop: continue
			var take: int = mini(rem, int(lot.get("quantity_he", 0)))
			lot["quantity_he"] = int(lot.get("quantity_he", 0)) - take
			rem -= take
			if rem <= 0: break
	return fid

func _finish() -> void:
	print("== W3-08 RESULT passed=%d failed=%d total=%d ==" % [passed, failed, passed + failed])
	quit(0 if failed == 0 else 1)
