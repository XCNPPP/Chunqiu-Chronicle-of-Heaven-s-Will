extends SceneTree
## N1 S05 最小官员系统测试（run_n1_officials_tests）。
## 覆盖：appoint/dismiss 正常与错误、重复任免、未知 ID、次数上限、client_key 幂等/冲突、
## 缺员系数 0.80、系数值域、同税政不同主官→实征/欠项/入库差异且守恒、贪墨确定性两种场景、
## 缺员对实征影响、ReadModel 片段字段与深拷贝、ui_destiny 无官员意图、JSON 往返续跑一致、
## 读档不重复贪墨、旧 W4-01 快照（无 officials state）拒绝、静态扫描无 submit(。
## 输出固定格式 `N1-OFFICIALS RESULT passed=<n> failed=<n> total=<n>`，failed=0 时 exit 0。

const Support = preload("res://tests/test_n1_contract_support.gd")
const N1LiveSession = preload("res://godot/scripts/core/n1_live_session.gd")
const W4MinSession = preload("res://godot/scripts/w4/w4_min_session.gd")
const W5MinSession = preload("res://godot/scripts/w5/w5_min_session.gd")
const N1IntentGateway = preload("res://godot/scripts/core/n1_intent_gateway.gd")
const FiscalV1 = preload("res://godot/scripts/economy/fiscal_v1.gd")

const FINANCE_REGIONS := ["jin_fenghui", "jin_jinbeiyuan", "qi_haibin", "qi_linzi", "chu_jianghan", "chu_yunmeng"]
const GOVERNOR_REGIONS := ["qin_qixi", "qin_weibei"]

var _passed := 0
var _failed := 0
var _total := 0
var _fx: Dictionary = {}


func _initialize() -> void:
	call_deferred("_run")


func _ok(cond: bool, label: String, detail: String = "") -> void:
	_total += 1
	if cond:
		_passed += 1
	else:
		_failed += 1
		print("  [FAIL] ", label, "  ", detail)


func _finish() -> void:
	print("N1-OFFICIALS RESULT passed=%d failed=%d total=%d" % [_passed, _failed, _total])
	quit(0 if _failed == 0 else 1)


func _build(config: Dictionary) -> Dictionary:
	var sc: Dictionary = N1LiveSession.create(config)
	if not sc.get("ok", false):
		return {"ok": false, "message": str(sc.get("message", ""))}
	var session = sc["session"]
	var mm: Dictionary = W4MinSession.create(session)
	if not mm.get("ok", false):
		return {"ok": false, "message": str(mm.get("message", ""))}
	var att: Dictionary = session.attach_handlers(mm["module"].handlers(), mm["module"].intent_specs())
	if not att.get("ok", false):
		return {"ok": false, "message": str(att.get("message", ""))}
	var om: Dictionary = W5MinSession.create(session)
	if not om.get("ok", false):
		return {"ok": false, "message": str(om.get("message", ""))}
	var officials = om["module"]
	var att2: Dictionary = session.attach_module("officials", officials)
	if not att2.get("ok", false):
		return {"ok": false, "message": str(att2.get("message", ""))}
	var att3: Dictionary = session.attach_handlers(officials.handlers(), officials.intent_specs())
	if not att3.get("ok", false):
		return {"ok": false, "message": str(att3.get("message", ""))}
	var gw: Dictionary = N1IntentGateway.create(session)
	if not gw.get("ok", false):
		return {"ok": false, "message": str(gw.get("message", ""))}
	return {"ok": true, "session": session, "gateway": gw["gateway"], "officials": officials}


func _submit(gw, kind: String, payload: Dictionary, request_id: String) -> Dictionary:
	return gw.submit("ai", {"request_id": request_id, "kind": kind, "payload": payload})


func _total_cash(fv: Dictionary) -> int:
	var t := int(fv["treasury_cash_qian"]) + int(fv["cash_fee_sink_qian"]) + int(fv["external_sector_cash_qian"])
	for rid in fv["private_cash_qian_by_region"]:
		t += int(fv["private_cash_qian_by_region"][rid])
	return t


func _sum_int_dict(d) -> int:
	var t := 0
	for k in d:
		t += int(d[k])
	return t


func _gross_for_region(fv: Dictionary, region: String) -> int:
	var poll: Dictionary = fv.get("monthly_poll", {})
	if poll.has(region):
		return int(poll[region]["gross_paid_qian"])
	return 0


func _collectible_total(fv: Dictionary) -> int:
	var t := 0
	var poll: Dictionary = fv.get("monthly_poll", {})
	for rid in poll:
		t += int(poll[rid]["collectible_due_qian"])
	return t


func _check_poll_invariants(fv: Dictionary) -> bool:
	var poll: Dictionary = fv.get("monthly_poll", {})
	if poll.is_empty():
		return true
	for rid in poll:
		var r: Dictionary = poll[rid]
		if int(r["gross_paid_qian"]) + int(r["unpaid_qian"]) != int(r["collectible_due_qian"]):
			return false
		if int(r["fee_qian"]) + int(r["net_treasury_qian"]) != int(r["gross_paid_qian"]):
			return false
	return true


func _misappropriate_entries(officials) -> Array:
	var out: Array = []
	for e in officials.snapshot_state()["ledger"]:
		if str((e as Dictionary).get("kind", "")) == "official_misappropriate":
			out.append(e)
	return out


## 推进直到模块已结算 target 月（last_monthly_ym == target_ym），返回该月 fiscal_view；失败返回 {}。
func _settle_month(session, officials, target_year: int, target_month: int) -> Dictionary:
	var target_ym := FiscalV1.ym_key(target_year, target_month)
	for _i in range(400):
		var c: Dictionary = session.clock_snapshot()
		var y := int(c["year"])
		var m := int(c["month"])
		if y > target_year or (y == target_year and m > target_month):
			break
		session.run_days(1)
		if str(officials.snapshot_state()["last_monthly_ym"]) == target_ym:
			return session.fiscal_view()
	return {}


func _officials_office_id(officials, id: String) -> String:
	for o in officials.snapshot_state()["officials"]:
		if str((o as Dictionary).get("id", "")) == id:
			return str((o as Dictionary).get("office_id", ""))
	return ""


# ======================================================================================
# 测试
# ======================================================================================

func _t01_create() -> void:
	var w := _build(Support.make_config(_fx))
	_ok(w.get("ok", false), "t01 session+officials 装配成功", str(w.get("message", "")))
	if not w.get("ok", false):
		return
	var officials = w["officials"]
	var specs: Array = officials.intent_specs()
	var kinds: Array = []
	for s in specs:
		kinds.append(str((s as Dictionary).get("kind", "")))
	_ok(kinds.has("official_appoint") and kinds.has("official_dismiss"), "t01 intent_specs 含两种意图")
	var hs: Dictionary = officials.handlers()
	_ok(hs.has("official_appoint") and hs.has("official_dismiss"), "t01 handlers 含两种 handler")
	# 初始任职校验
	_ok(_officials_office_id(officials, "o_ganduo") == "finance_minister", "t01 o_ganduo 初始为治粟内史")
	_ok(_officials_office_id(officials, "o_duzhi") == "region_governor", "t01 o_duzhi 初始为郡守")


func _t02_appoint_dismiss() -> void:
	var w := _build(Support.make_config(_fx))
	if not w.get("ok", false):
		_ok(false, "t02 装配", str(w.get("message", "")))
		return
	var gw = w["gateway"]
	var officials = w["officials"]
	# 正常任命（同官替换）
	var r1 := _submit(gw, "official_appoint", {"official_id": "o_zhangzhi", "office_id": "finance_minister", "client_key": "ap1"}, "r1")
	_ok(r1.get("ok", false) and str(r1.get("status", "")) == "effective", "t02 正常任命成功", str(r1.get("code", "")))
	_ok(_officials_office_id(officials, "o_zhangzhi") == "finance_minister", "t02 o_zhangzhi 就任治粟内史")
	_ok(_officials_office_id(officials, "o_ganduo") == "", "t02 o_ganduo 被替换后无职")
	# 正常罢免
	var r2 := _submit(gw, "official_dismiss", {"official_id": "o_zhangzhi", "reason": "测试罢免", "client_key": "dm1"}, "r2")
	_ok(r2.get("ok", false), "t02 正常罢免成功", str(r2.get("code", "")))
	_ok(_officials_office_id(officials, "o_zhangzhi") == "", "t02 o_zhangzhi 罢免后无职")
	# 再次任命（此时已 2 次变更）
	var r3 := _submit(gw, "official_appoint", {"official_id": "o_ganduo", "office_id": "finance_minister", "client_key": "ap2"}, "r3")
	_ok(r3.get("ok", false), "t02 第 3 次变更（任命 o_ganduo）成功", str(r3.get("code", "")))
	# 第 4 次变更 → 超限
	var r4 := _submit(gw, "official_dismiss", {"official_id": "o_ganduo", "reason": "超限", "client_key": "dm2"}, "r4")
	_ok(not r4.get("ok", false) and str(r4.get("code", "")) == "OFFICIAL_CHANGE_LIMIT", "t02 第 4 次变更超限拒绝 OFFICIAL_CHANGE_LIMIT", str(r4.get("code", "")))
	# 未知官方
	var r5 := _submit(gw, "official_appoint", {"official_id": "o_none", "office_id": "finance_minister", "client_key": "ap3"}, "r5")
	_ok(not r5.get("ok", false) and str(r5.get("code", "")) == "OFFICIAL_NOT_FOUND", "t02 未知 official_id → OFFICIAL_NOT_FOUND", str(r5.get("code", "")))
	# 未知官职
	var r6 := _submit(gw, "official_appoint", {"official_id": "o_zhangzhi", "office_id": "o_none", "client_key": "ap4"}, "r6")
	_ok(not r6.get("ok", false) and str(r6.get("code", "")) == "OFFICE_NOT_FOUND", "t02 未知 office_id → OFFICE_NOT_FOUND", str(r6.get("code", "")))
	# 已在任
	var r7 := _submit(gw, "official_appoint", {"official_id": "o_ganduo", "office_id": "military_commander", "client_key": "ap5"}, "r7")
	_ok(not r7.get("ok", false) and str(r7.get("code", "")) == "OFFICIAL_ALREADY_APPOINTED", "t02 已在任 → OFFICIAL_ALREADY_APPOINTED", str(r7.get("code", "")))
	# 未任职罢免
	var r8 := _submit(gw, "official_dismiss", {"official_id": "o_zhangzhi", "reason": "无职", "client_key": "dm3"}, "r8")
	_ok(not r8.get("ok", false) and str(r8.get("code", "")) == "OFFICIAL_NOT_APPOINTED", "t02 未任职罢免 → OFFICIAL_NOT_APPOINTED", str(r8.get("code", "")))


func _t03_idempotency() -> void:
	var w := _build(Support.make_config(_fx))
	if not w.get("ok", false):
		_ok(false, "t03 装配", str(w.get("message", "")))
		return
	var gw = w["gateway"]
	var officials = w["officials"]
	var r1 := _submit(gw, "official_appoint", {"official_id": "o_zhangzhi", "office_id": "finance_minister", "client_key": "ck1"}, "req1")
	_ok(r1.get("ok", false), "t03 首次任命成功", str(r1.get("code", "")))
	var n1: int = _appoint_count(officials)
	# 同 client_key 同内容回放（不同 request_id，绕开 gateway request_id 幂等）
	var r2 := _submit(gw, "official_appoint", {"official_id": "o_zhangzhi", "office_id": "finance_minister", "client_key": "ck1"}, "req2")
	_ok(r2.get("ok", false), "t03 同 client_key 同内容回放成功", str(r2.get("code", "")))
	_ok(_appoint_count(officials) == n1, "t03 回放不重复变更（appoint 计数不变）")
	# 同 client_key 不同内容 → 冲突
	var r3 := _submit(gw, "official_appoint", {"official_id": "o_zhangzhi", "office_id": "military_commander", "client_key": "ck1"}, "req3")
	_ok(not r3.get("ok", false) and str(r3.get("code", "")) == "OFFICIAL_IDEMPOTENCY_CONFLICT", "t03 同 client_key 异内容 → OFFICIAL_IDEMPOTENCY_CONFLICT", str(r3.get("code", "")))
	# client_key 为空（绕过 gateway schema，直调 handler）
	var h = officials.handlers()["official_appoint"]
	var r4: Dictionary = h.call("ai", {"official_id": "o_zhangzhi", "office_id": "finance_minister", "client_key": ""}, {})
	_ok(not r4.get("ok", false) and str(r4.get("code", "")) == "OFFICIAL_BAD_CLIENT_KEY", "t03 空 client_key → OFFICIAL_BAD_CLIENT_KEY", str(r4.get("code", "")))


func _appoint_count(officials) -> int:
	var total := 0
	for y in officials.snapshot_state()["change_count_by_year"]:
		total += int(officials.snapshot_state()["change_count_by_year"][y].get("appoint", 0))
	return total


func _t04_exec_modifiers() -> void:
	var w := _build(Support.make_config(_fx))
	if not w.get("ok", false):
		_ok(false, "t04 装配", str(w.get("message", "")))
		return
	var officials = w["officials"]
	var frag: Dictionary = officials.read_model_fragment()["officials"]
	var em: Dictionary = frag["execution_modifiers"]
	# 系数值域 0.75–1.25 → bp 7500..12500
	var in_range := true
	for rid in em:
		var bp: int = int(em[rid]["bp"])
		if bp < 7500 or bp > 12500:
			in_range = false
	_ok(in_range, "t04 全部地区执行系数 bp 在 [7500,12500]", "")
	# 具体主官
	_ok(int(em["jin_fenghui"]["bp"]) == 9800, "t04 治粟内史 o_ganduo 执行系数 9800", str(em["jin_fenghui"]["bp"]))
	_ok(int(em["qin_qixi"]["bp"]) == 11500, "t04 郡守 o_duzhi 执行系数 11500", str(em["qin_qixi"]["bp"]))
	# 缺员系数：罢免 o_ganduo 后 finance 区缺员 0.80
	var _d := _submit(w["gateway"], "official_dismiss", {"official_id": "o_ganduo", "reason": "测试缺员", "client_key": "dv1"}, "dv1")
	var em2: Dictionary = officials.read_model_fragment()["officials"]["execution_modifiers"]
	_ok(int(em2["jin_fenghui"]["bp"]) == 8000, "t04 缺员（无治粟内史）→ finance 区 0.80（8000）", str(em2["jin_fenghui"]["bp"]))
	_ok(int(em2["qin_qixi"]["bp"]) == 11500, "t04 缺员不影响郡守辖区（仍 11500）", str(em2["qin_qixi"]["bp"]))


func _t05_read_model() -> void:
	var w := _build(Support.make_config(_fx))
	if not w.get("ok", false):
		_ok(false, "t05 装配", str(w.get("message", "")))
		return
	var officials = w["officials"]
	var frag: Dictionary = officials.read_model_fragment()["officials"]
	_ok(bool(frag.get("available", false)), "t05 officials.available == true")
	_ok(str(frag.get("source", "")) == "real_rules", "t05 officials.source == real_rules")
	_ok((frag["officials"] as Array).size() == 8, "t05 官员 8 名", str((frag["officials"] as Array).size()))
	_ok((frag["offices"] as Array).size() == 6, "t05 官职 6 个", str((frag["offices"] as Array).size()))
	_ok((frag["factions"] as Array).size() == 2, "t05 派系 2 个", str((frag["factions"] as Array).size()))
	var ap: Dictionary = frag["appointments"]
	_ok(str(ap.get("finance_minister", "")) == "o_ganduo", "t05 appointments 治粟内史=o_ganduo")
	_ok(str(ap.get("region_governor", "")) == "o_duzhi", "t05 appointments 郡守=o_duzhi")
	# 深拷贝：改返回片段不影响内部状态
	(frag["officials"] as Array)[0]["name"] = "被篡改"
	(frag["appointments"] as Dictionary)["finance_minister"] = "被篡改"
	var frag2: Dictionary = officials.read_model_fragment()["officials"]
	_ok(str(frag2["appointments"]["finance_minister"]) == "o_ganduo", "t05 深拷贝（改返回片段不影响内部 appointments）")
	_ok(str((frag2["officials"] as Array)[0]["name"]) != "被篡改", "t05 深拷贝（改返回片段不影响内部 officials）")
	# headline_extra
	var he: Dictionary = officials.read_model_fragment()["headline_extra"]
	_ok(he.has("officials_dynamic"), "t05 headline_extra.officials_dynamic 存在")


func _t06_tax_diff() -> void:
	var cfg_a := Support.make_config(_fx)
	var w_a := _build(cfg_a)
	var w_b := _build(Support.make_config(_fx))
	if not w_a.get("ok", false) or not w_b.get("ok", false):
		_ok(false, "t06 装配", "%s | %s" % [str(w_a.get("message", "")), str(w_b.get("message", ""))])
		return
	# A：郡守杜挚（bp 11500，无降）；B：任辛石为郡守（bp 9050<10000，拖累 qin 两区实征）
	var rb := _submit(w_b["gateway"], "official_appoint", {"official_id": "o_xinshi", "office_id": "region_governor", "client_key": "t6b"}, "t6b")
	_ok(rb.get("ok", false), "t06 B 任辛石为郡守成功", str(rb.get("code", "")))
	var fv_a := _settle_month(w_a["session"], w_a["officials"], -770, 1)
	var fv_b := _settle_month(w_b["session"], w_b["officials"], -770, 1)
	_ok(not fv_a.is_empty() and not fv_b.is_empty(), "t06 两会话均完成月 1 结算")
	var ta := int(fv_a["treasury_cash_qian"])
	var tb := int(fv_b["treasury_cash_qian"])
	_ok(tb < ta, "t06 低执行主官国库实征更少", "ta=%d tb=%d" % [ta, tb])
	# 守恒
	_ok(_total_cash(fv_a) == _total_cash(fv_b), "t06 两会话总现金守恒一致", "%d vs %d" % [_total_cash(fv_a), _total_cash(fv_b)])
	# 差异量 = 2 个郡守辖区 gross 差 = 国库差 = 欠项差 = 民户现金差
	var drag := 0
	for rid in GOVERNOR_REGIONS:
		drag += _gross_for_region(fv_a, rid) - _gross_for_region(fv_b, rid)
	_ok(drag > 0, "t06 执行差异导致实征差异 drag>0", str(drag))
	_ok(ta - tb == drag, "t06 国库差 == drag", "%d vs %d" % [ta - tb, drag])
	var arrears_diff := _sum_int_dict(fv_b["tax_arrears_cash"]) - _sum_int_dict(fv_a["tax_arrears_cash"])
	_ok(arrears_diff == drag, "t06 欠项差 == drag", "%d vs %d" % [arrears_diff, drag])
	var priv_diff := _sum_int_dict(fv_b["private_cash_qian_by_region"]) - _sum_int_dict(fv_a["private_cash_qian_by_region"])
	_ok(priv_diff == drag, "t06 民户现金差 == drag", "%d vs %d" % [priv_diff, drag])
	# 治粟内史辖区（空区）实征不变
	for rid in FINANCE_REGIONS:
		_ok(_gross_for_region(fv_a, rid) == _gross_for_region(fv_b, rid), "t06 治粟辖区 %s 实征不变" % rid)
	# 行不变量
	_ok(_check_poll_invariants(fv_a) and _check_poll_invariants(fv_b), "t06 月税行不变量守恒")


func _t07_corruption() -> void:
	var w := _build(Support.make_config(_fx))
	if not w.get("ok", false):
		_ok(false, "t07 装配", str(w.get("message", "")))
		return
	var session = w["session"]
	var officials = w["officials"]
	# 月份 1–4 应无贪墨
	for m in range(1, 5):
		_settle_month(session, officials, -770, m)
		_ok(_misappropriate_entries(officials).size() == 0, "t07 月 %d 无贪墨" % m)
	# 月 5 应贪墨
	var fv5 := _settle_month(session, officials, -770, 5)
	var mes: Array = _misappropriate_entries(officials)
	_ok(mes.size() == 1, "t07 月 5 发生贪墨（恰 1 条）", str(mes.size()))
	if mes.size() == 1:
		var e: Dictionary = mes[0]
		var siphon: int = int(e.get("siphon_qian", 0))
		var collectible := _collectible_total(fv5)
		var cap := FiscalV1._floor_div(collectible * 500, 10000)
		_ok(siphon > 0, "t07 截留额 > 0", str(siphon))
		_ok(siphon <= cap, "t07 截留 ≤ 该期应收 5%", "siphon=%d cap=%d" % [siphon, cap])
		_ok(siphon == cap, "t07 截留恰等于 5% 上限（国库非约束）", "siphon=%d cap=%d" % [siphon, cap])
		# 去向有账：国库→external_sector
		_ok(int(fv5["external_sector_cash_qian"]) == siphon, "t07 去向 external_sector == 截留额", "%d vs %d" % [int(fv5["external_sector_cash_qian"]), siphon])
	# 月 6 无新增贪墨
	_settle_month(session, officials, -770, 6)
	_ok(_misappropriate_entries(officials).size() == 1, "t07 月 6 无新增贪墨（仍 1 条）", str(_misappropriate_entries(officials).size()))


func _t08_corruption_absent() -> void:
	# 高廉洁主官（张挚 integrity=75）→ 不贪墨
	var w := _build(Support.make_config(_fx))
	if not w.get("ok", false):
		_ok(false, "t08 装配", str(w.get("message", "")))
		return
	var _r := _submit(w["gateway"], "official_appoint", {"official_id": "o_zhangzhi", "office_id": "finance_minister", "client_key": "t8"}, "t8")
	for m in range(1, 7):
		_settle_month(w["session"], w["officials"], -770, m)
	_ok(_misappropriate_entries(w["officials"]).size() == 0, "t08 高廉洁主官 6 个月均无贪墨", str(_misappropriate_entries(w["officials"]).size()))


func _t09_vacancy_tax() -> void:
	# 罢免治粟内史与郡守 → 全境缺员 0.80，实征低于正常
	var w_a := _build(Support.make_config(_fx))
	var w_b := _build(Support.make_config(_fx))
	if not w_a.get("ok", false) or not w_b.get("ok", false):
		_ok(false, "t09 装配")
		return
	# A 正常；B 罢免治粟内史 + 郡守（2 次变更）
	var _d1 := _submit(w_b["gateway"], "official_dismiss", {"official_id": "o_ganduo", "reason": "测试", "client_key": "v1"}, "v1")
	var _d2 := _submit(w_b["gateway"], "official_dismiss", {"official_id": "o_duzhi", "reason": "测试", "client_key": "v2"}, "v2")
	var fv_a := _settle_month(w_a["session"], w_a["officials"], -770, 1)
	var fv_b := _settle_month(w_b["session"], w_b["officials"], -770, 1)
	var ta := int(fv_a["treasury_cash_qian"])
	var tb := int(fv_b["treasury_cash_qian"])
	_ok(tb < ta, "t09 缺员实征低于正常", "normal=%d vacant=%d" % [ta, tb])
	_ok(_total_cash(fv_a) == _total_cash(fv_b), "t09 缺员场景现金仍守恒", "%d vs %d" % [_total_cash(fv_a), _total_cash(fv_b)])
	_ok(_check_poll_invariants(fv_b), "t09 缺员场景月税行不变量守恒")


func _t10_ui_destiny() -> void:
	var w := _build(Support.make_config(_fx))
	if not w.get("ok", false):
		_ok(false, "t10 装配", str(w.get("message", "")))
		return
	var specs: Array = w["officials"].intent_specs()
	for s in specs:
		var actors: Array = (s as Dictionary).get("actor", [])
		_ok(not actors.has("ui_destiny"), "t10 官员意图不含 ui_destiny actor", str(actors))
	# ui_destiny 提交官员意图应被 gateway 拒绝（actor 白名单）
	var r: Dictionary = w["gateway"].submit("ui_destiny", {"request_id": "ud1", "kind": "official_appoint", "payload": {"official_id": "o_zhangzhi", "office_id": "finance_minister", "client_key": "ud1"}})
	_ok(not r.get("ok", false), "t10 ui_destiny 提交官员意图被拒绝", str(r.get("code", "")))


func _t11_roundtrip() -> void:
	var cfg := Support.make_config(_fx)
	var w := _build(cfg)
	if not w.get("ok", false):
		_ok(false, "t11 装配", str(w.get("message", "")))
		return
	# 任辛石为郡守（bp 9050，每月降执行→每月 tax_exec_adjust），跑到月 5（含 1 次贪墨）
	var _r := _submit(w["gateway"], "official_appoint", {"official_id": "o_xinshi", "office_id": "region_governor", "client_key": "rt1"}, "rt1")
	_ok(_r.get("ok", false), "t11 任辛石为郡守成功", str(_r.get("code", "")))
	var fv5 := _settle_month(w["session"], w["officials"], -770, 5)
	_ok(not fv5.is_empty(), "t11 跑到月 5 完成结算")
	var snap: Dictionary = w["session"].snapshot()
	var before_state: Dictionary = w["officials"].snapshot_state()
	var before_corrupt: int = _misappropriate_entries(w["officials"]).size()
	_ok(before_corrupt == 1, "t11 月 5 已发生 1 次贪墨（往返前）", str(before_corrupt))
	# JSON 往返
	var text := JSON.stringify(snap)
	var parsed = JSON.parse_string(text)
	var restored: Dictionary = N1LiveSession.from_snapshot(parsed, cfg)
	_ok(restored.get("ok", false), "t11 from_snapshot 成功", str(restored.get("code", "")))
	if not restored.get("ok", false):
		return
	var rs = restored["session"]
	# 重新接线
	var mm: Dictionary = W4MinSession.create(rs)
	var _a1: Dictionary = rs.attach_handlers(mm["module"].handlers(), mm["module"].intent_specs())
	var om: Dictionary = W5MinSession.create(rs)
	var _a2: Dictionary = rs.attach_module("officials", om["module"])
	var _a3: Dictionary = rs.attach_handlers(om["module"].handlers(), om["module"].intent_specs())
	var after_state: Dictionary = om["module"].snapshot_state()
	_ok(str(after_state["last_monthly_ym"]) == str(before_state["last_monthly_ym"]), "t11 last_monthly_ym 往返一致", "%s vs %s" % [str(after_state["last_monthly_ym"]), str(before_state["last_monthly_ym"])])
	_ok(str(after_state["appointments"]["region_governor"]) == str(before_state["appointments"]["region_governor"]), "t11 appointments 往返一致")
	_ok(int(after_state["ledger"].size()) == int(before_state["ledger"].size()), "t11 ledger 长度往返一致", "%d vs %d" % [after_state["ledger"].size(), before_state["ledger"].size()])
	_ok(_misappropriate_entries(om["module"]).size() == before_corrupt, "t11 贪墨条目数往返一致", str(_misappropriate_entries(om["module"]).size()))
	# 读档后跑月 6 不重复月 1-5 结算，也不重复月 5 贪墨
	_settle_month(rs, om["module"], -770, 6)
	var after_ledger: Array = om["module"].snapshot_state()["ledger"]
	_ok(after_ledger.size() == before_state["ledger"].size() + 1, "t11 读档后月 6 结算不重复月 1-5（账本仅增 1）", "%d vs %d" % [after_ledger.size(), before_state["ledger"].size()])
	_ok(_misappropriate_entries(om["module"]).size() == before_corrupt, "t11 读档后不重复贪墨（贪墨条目仍 %d 条）" % before_corrupt)


func _t12_old_snapshot_reject() -> void:
	var cfg := Support.make_config(_fx)
	var w := _build(cfg)
	if not w.get("ok", false):
		_ok(false, "t12 装配", str(w.get("message", "")))
		return
	var snap: Dictionary = w["session"].snapshot()
	# 模拟旧 W4-01 快照：移除 modules 键
	snap.erase("modules")
	var restored: Dictionary = N1LiveSession.from_snapshot(snap, cfg)
	_ok(restored.get("ok", false), "t12 旧快照 from_snapshot 成功（modules 可选）", str(restored.get("code", "")))
	if not restored.get("ok", false):
		return
	var om: Dictionary = W5MinSession.create(restored["session"])
	var att: Dictionary = restored["session"].attach_module("officials", om["module"])
	_ok(not att.get("ok", false) and str(att.get("code", "")) == "MISSING_OFFICIALS_STATE", "t12 旧档无 officials state → MISSING_OFFICIALS_STATE", str(att.get("code", "")))
	# 直接 restore_state({}) 也应有明确 code
	var dir_r: Dictionary = om["module"].restore_state({})
	_ok(not dir_r.get("ok", false) and str(dir_r.get("code", "")) == "MISSING_OFFICIALS_STATE", "t12 restore_state({}) → MISSING_OFFICIALS_STATE", str(dir_r.get("code", "")))


func _t13_static_scan() -> void:
	for p in ["res://godot/scripts/w5/w5_min_session.gd", "res://godot/scripts/w4/w4_official_effect.gd"]:
		var f := FileAccess.open(p, FileAccess.READ)
		var text := ""
		if f != null:
			text = f.get_as_text()
			f.close()
		_ok(not text.contains("submit("), "t13 %s 无 submit( 调用" % p)


func _run() -> void:
	_fx = Support.load_fixtures()
	if not _fx.get("ok", false):
		print("N1-OFFICIALS RESULT passed=0 failed=1 total=1")
		quit(1)
		return
	_t01_create()
	_t02_appoint_dismiss()
	_t03_idempotency()
	_t04_exec_modifiers()
	_t05_read_model()
	_t06_tax_diff()
	_t07_corruption()
	_t08_corruption_absent()
	_t09_vacancy_tax()
	_t10_ui_destiny()
	_t11_roundtrip()
	_t12_old_snapshot_reject()
	_t13_static_scan()
	_finish()
