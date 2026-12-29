extends SceneTree
## N1 M2 批集成门禁（lead）：
## 官方装配（Factory.build_wired_m2）：W4-min + 官员模块 + 预算模块 + Gateway 同一会话。
## 覆盖：意图目录、只读投影合入、治理意图落账、一年运行不变量、JSON 往返续跑一致、确定性。
## 输出 `N1-M2 INTEGRATION RESULT passed=N failed=M total=T`，exit 0 iff failed==0。

const Factory = preload("res://godot/scripts/readmodel/n1_session_factory.gd")

var _pass := 0
var _fail := 0


func _ok(cond: bool, name: String, detail: String = "") -> void:
	if cond:
		_pass += 1
	else:
		_fail += 1
		print("FAIL " + name + (" :: " + detail if detail != "" else ""))


func _submit(gateway, actor: String, req_id: String, kind: String, payload: Dictionary) -> Dictionary:
	return gateway.submit(actor, {"request_id": req_id, "kind": kind, "payload": payload})


func _sum_dict(d: Dictionary) -> int:
	var s := 0
	for k in d.keys():
		s += int(d[k])
	return s


func _cash_total(rm: Dictionary) -> int:
	var f: Dictionary = rm.get("finance", {}).get("fiscal", {})
	var priv: Dictionary = f.get("private_cash_qian_by_region", {})
	return int(f.get("treasury_cash_qian", 0)) + _sum_dict(priv) + int(f.get("external_sector_cash_qian", 0)) + int(f.get("cash_fee_sink_qian", 0))


## 键序无关的规范串（JSON 往返会把 int 变 float，这里统一按浮点文本比较）。
func _canon(v: Variant) -> String:
	match typeof(v):
		TYPE_DICTIONARY:
			var ks: Array = (v as Dictionary).keys()
			ks.sort()
			var parts: Array = []
			for k in ks:
				parts.append(str(k) + ":" + _canon((v as Dictionary)[k]))
			return "{" + ",".join(parts) + "}"
		TYPE_ARRAY:
			var ap: Array = []
			for x in (v as Array):
				ap.append(_canon(x))
			return "[" + ",".join(ap) + "]"
		TYPE_INT, TYPE_FLOAT:
			return "%.4f" % float(v)
		TYPE_BOOL:
			return "true" if bool(v) else "false"
		_:
			return str(v)


func _core_fingerprint(rm: Dictionary) -> Dictionary:
	var f: Dictionary = rm.get("finance", {}).get("fiscal", {})
	var b: Dictionary = rm.get("finance", {}).get("budget", {})
	var off: Dictionary = rm.get("officials", {})
	return {
		"cash_total": _cash_total(rm),
		"treasury": int(f.get("treasury_cash_qian", 0)),
		"priv": _sum_dict(f.get("private_cash_qian_by_region", {})),
		"ext": int(f.get("external_sector_cash_qian", 0)),
		"sink": int(f.get("cash_fee_sink_qian", 0)),
		"budget_reserve": _sum_dict(b.get("reserve_balance", {})),
		"budget_extra": _canon(b.get("extra", {})),
		"budget_paid_ytd": _canon(b.get("paid_this_year", {})),
		"budget_arrears": _canon(b.get("arrears", {})),
		"budget_claims": _canon(b.get("claimed", {})),
		"budget_settled": str(b.get("last_settled_year_month", "")),
		"officials_exec": _canon(off.get("execution_modifiers", {})),
		"officials_appointments": _canon(off.get("appointments", {})),
		"clock": _canon(rm.get("clock", {})),
	}


func _find_kind(kinds: Array, want: String) -> bool:
	for k in kinds:
		if str(k) == want:
			return true
	return false


func _init() -> void:
	var fx: Dictionary = Factory.load_fixtures()
	_ok(bool(fx.get("ok", false)), "I1 夹具加载", str(fx.get("error", "")))
	if not bool(fx.get("ok", false)):
		_finish()
		return

	# ---- I2/I3 装配与意图目录 ----
	var built: Dictionary = Factory.build_wired_m2(fx, 42, "QIN")
	_ok(bool(built.get("ok", false)), "I2 build_wired_m2", str(built.get("code", "")) + " " + str(built.get("message", "")))
	if not bool(built.get("ok", false)):
		_finish()
		return
	var session = built["session"]
	var gateway = built["gateway"]
	_ok(built.has("officials_module") and built.has("budget_module") and built.has("module"), "I2 返回三模块")
	var kinds: Array = session.allowed_intent_kinds("ai")
	for want in ["tax_policy_set", "tax_waiver_apply", "tax_defer_apply", "official_appoint", "official_dismiss", "budget_amend", "budget_release_reserve"]:
		_ok(_find_kind(kinds, want), "I3 ai 意图目录含 " + want, str(kinds))
	var kinds_ai: Array = session.allowed_intent_kinds("ai")
	var kinds_dest: Array = session.allowed_intent_kinds("ui_destiny")
	_ok(not kinds_dest.has("budget_amend") and not kinds_dest.has("official_appoint"), "I3 ui_destiny 无预算/官员意图", str(kinds_dest))
	_ok(kinds_ai.has("official_appoint") and kinds_ai.has("budget_amend"), "I3 ai 可治理官员与预算")
	_ok(not kinds.has("w4_no_such_kind"), "I3 目录不含未知意图")

	# ---- I4 只读投影合入 ----
	var rm0: Dictionary = session.read_model()
	_ok(bool(rm0.get("officials", {}).get("available", false)), "I4 read_model.officials.available")
	_ok(typeof(rm0["officials"].get("officials", null)) == TYPE_ARRAY and (rm0["officials"]["officials"] as Array).size() == 8, "I4 officials 列表 8 人")
	_ok(typeof(rm0["officials"].get("execution_modifiers", null)) == TYPE_DICTIONARY and (rm0["officials"]["execution_modifiers"] as Dictionary).size() == 8, "I4 execution_modifiers 8 区")
	_ok(bool(rm0.get("finance", {}).get("budget", {}).get("available", false)), "I4 finance.budget.available")
	_ok(str(rm0["finance"]["budget"].get("source", "")) == "real_rules", "I4 budget.source")
	_ok(typeof(rm0["finance"]["budget"].get("reserve_balance", null)) == TYPE_DICTIONARY, "I4 budget.reserve_balance")
	_ok(rm0.get("headline", {}).has("officials_dynamic"), "I4 headline.officials_dynamic 合入")
	_ok(rm0.get("headline", {}).has("budget_reserve_qian") and rm0["headline"].has("budget_arrears_qian_total"), "I4 headline 预算两字段合入")
	_ok(int(rm0["meta"]["rule_versions"].get("w5", -1)) == 1, "I4 rule_versions.w5==1")
	_ok(int(rm0["meta"]["rule_versions"].get("w4_schema", -1)) == 1, "I4 rule_versions.w4_schema==1")
	_ok(int(rm0["meta"]["rule_versions"].get("w6", -1)) == 0, "I4 rule_versions.w6 仍为 0（M2 批未接 AI）")
	_ok(bool(rm0.get("available", {}).get("officials", false)), "I4 available.officials")
	_ok(bool(rm0.get("available", {}).get("finance", false)) and bool(rm0.get("available", {}).get("granary", false)), "I4 available 财政/粮仓仍 true")
	var rm_sec: Dictionary = session.read_model(["officials", "meta"])
	_ok(rm_sec.has("officials") and not rm_sec.has("granary") and not rm_sec.has("finance"), "I4 sections 切片只返回请求 section")
	_ok(bool(rm_sec.get("officials", {}).get("available", false)), "I4 sections 切片内 officials 仍可用")
	_ok(str(rm_sec.get("meta", {}).get("rule_versions", {}).get("w5", "x")) == "1", "I4 sections 切片 meta.rule_versions.w5==1")
	var cash0: int = _cash_total(rm0)
	# 初始 8 名官员均在各职在任：先罢免丞相 o_baiqia，再验证任命/重复任命被拒。
	var r_dis: Dictionary = _submit(gateway, "ai", "m2-dismiss-1", "official_dismiss", {"official_id": "o_baiqia", "reason": "m2 集成复核", "client_key": "m2-ck-dis-1"})
	_ok(bool(r_dis.get("ok", false)), "I5a official_dismiss 成功", str(r_dis.get("code", "")) + " " + str(r_dis.get("message", "")))
	var rm_dis: Dictionary = session.read_model()
	_ok(str(rm_dis["officials"].get("appointments", {}).get("chancellor", "")) != "o_baiqia", "I5a 罢免后 chancellor 空缺", str(rm_dis["officials"].get("appointments", {})))

	# ---- I5 意图经 Gateway 落账（正向 + 负向） ----
	var r_app: Dictionary = _submit(gateway, "ai", "m2-appoint-1", "official_appoint", {"official_id": "o_baiqia", "office_id": "chancellor", "client_key": "m2-ck-app-1"})
	_ok(bool(r_app.get("ok", false)), "I5 official_appoint 成功", str(r_app.get("code", "")) + " " + str(r_app.get("message", "")))
	_ok(str(r_app.get("status", "")) == "effective", "I5 appoint status=effective", str(r_app.get("status", "")))
	var r_app_dup: Dictionary = _submit(gateway, "ai", "m2-appoint-2", "official_appoint", {"official_id": "o_duzhi", "office_id": "chancellor", "client_key": "m2-ck-app-2"})
	_ok(not bool(r_app_dup.get("ok", false)), "I5 重复任命同一职位被拒", str(r_app_dup.get("code", "")))
	var r_app_dest: Dictionary = _submit(gateway, "ui_destiny", "m2-appoint-3", "official_appoint", {"official_id": "o_duzhi", "office_id": "finance_minister", "client_key": "m2-ck-app-3"})
	_ok(not bool(r_app_dest.get("ok", false)) and str(r_app_dest.get("code", "")) == "UNKNOWN_INTENT", "I5 ui_destiny 提交官员任命被拒（不在其 catalog → UNKNOWN_INTENT）", str(r_app_dest.get("code", "")))
	var r_bud: Dictionary = _submit(gateway, "offline", "m2-budget-1", "budget_amend", {"region_id": "qin_qixi", "category": "public_works", "amount_qian": 250, "client_key": "m2-ck-bud-1"})
	_ok(bool(r_bud.get("ok", false)), "I5 budget_amend(offline) 成功", str(r_bud.get("code", "")) + " " + str(r_bud.get("message", "")))
	var r_rev_bad: Dictionary = _submit(gateway, "offline", "m2-budget-2", "budget_release_reserve", {"region_id": "qin_qixi", "to_category": "military", "amount_qian": 50, "client_key": "m2-ck-bud-2"})
	_ok(not bool(r_rev_bad.get("ok", false)), "I5 期初释放预备费被拒（余额 0）", str(r_rev_bad.get("code", "")))
	var r_bud_big: Dictionary = _submit(gateway, "offline", "m2-budget-3", "budget_amend", {"region_id": "qin_qixi", "category": "military", "amount_qian": 999999, "client_key": "m2-ck-bud-3"})
	_ok(not bool(r_bud_big.get("ok", false)), "I5 超额追加被拒", str(r_bud_big.get("code", "")))
	_ok(_cash_total(session.read_model()) == cash0, "I5 治理意图后现金总额守恒", "%d vs %d" % [_cash_total(session.read_model()), cash0])
	var rm1: Dictionary = session.read_model()
	_ok(str(rm1["officials"].get("appointments", {}).get("chancellor", "")) == "o_baiqia", "I5 任命落账 chancellor=o_baiqia", str(rm1["officials"].get("appointments", {})))
	_ok(int(rm1["finance"]["budget"].get("extra", {}).get("qin_qixi", {}).get("public_works", -1)) == 250, "I5 预算追加落账 extra.public_works=250")
	_ok(bool(rm1["officials"]["execution_modifiers"].get("qin_qixi", {}).get("bp", 0)) != false, "I5 exec modifier 存在")

	# ---- I6 运行 359 天到 -770/12/30（12 次月结，且在年重置之前） ----
	var rr: Dictionary = session.run_days(359)
	_ok(typeof(rr) == TYPE_DICTIONARY and bool(rr.get("ok", false)), "I6 run_days(359) 成功", str(rr))
	var clk: Dictionary = session.clock_snapshot()
	_ok(int(clk.get("year", 0)) == -770 and int(clk.get("month", 0)) == 12 and int(clk.get("day", 0)) == 30, "I6 时钟到 -770/12/30", str(clk))
	var rm2: Dictionary = session.read_model()
	var bud: Dictionary = rm2["finance"]["budget"]
	_ok(str(bud.get("last_settled_year_month", "")).ends_with("/12"), "I6 月末已月结 12 月", str(bud.get("last_settled_year_month", "")))
	var paid_sum := 0
	var arr_sum := 0
	for rid in bud.get("region_ids", []):
		paid_sum += _sum_dict(bud.get("paid_this_year", {}).get(str(rid), {})) - int(bud.get("paid_this_year", {}).get(str(rid), {}).get("reserve", 0))
		arr_sum += _sum_dict(bud.get("arrears", {}).get(str(rid), {}))
	# 每区年应发 = 四类 base 各 200/300/100/100 ×12 = 8400；已付 + 欠项 == 8400 × 8（extra 未付作废、不欠）
	_ok(paid_sum + arr_sum == 8400 * 8, "I6 已付+欠项 == 年度应发四类合计 67200", "paid=%d arrears=%d" % [paid_sum, arr_sum])
	_ok(int(bud["reserve_balance"].get("qin_qixi", 0)) > 0, "I6 有预备费存入", str(bud["reserve_balance"]))
	var temp: Dictionary = rm2["finance"]["fiscal"]
	for rid in temp.get("private_cash_qian_by_region", {}).keys():
		_ok(int(temp["private_cash_qian_by_region"][rid]) >= 0, "I6 私仓非负 " + str(rid))
	_ok(int(temp.get("treasury_cash_qian", -1)) >= 0, "I6 国库非负", str(temp.get("treasury_cash_qian", "")))
	_ok(_cash_total(rm2) == cash0, "I6 一年运行后现金总额守恒", "%d vs %d" % [_cash_total(rm2), cash0])
	_ok(int(rm2["headline"].get("budget_reserve_qian", -1)) == _sum_dict(bud["reserve_balance"]), "I6 headline.budget_reserve_qian 与预算余额一致")
	_ok(int(rm2["headline"].get("budget_arrears_qian_total", -1)) == arr_sum, "I6 headline.budget_arrears_qian_total 与欠项合计一致", "%s vs %d" % [str(rm2["headline"].get("budget_arrears_qian_total", "")), arr_sum])
	_ok(typeof(rm2["headline"].get("officials_dynamic", null)) == TYPE_STRING, "I6 officials_dynamic 仍为字符串")
	var recs: Array = session.receipts_view()
	var has_budget_settle := false
	var has_officials_receipt := false
	for rc in recs:
		var kind_s := str((rc as Dictionary).get("kind", ""))
		if kind_s == "budget_settle_month":
			has_budget_settle = true
		if kind_s == "official_appoint":
			has_officials_receipt = true
	_ok(has_budget_settle, "I6 receipts 含 budget_settle_month")
	_ok(has_officials_receipt, "I6 receipts 含 official_appoint")

	# ---- I7 JSON 往返恢复后续跑 30 天（跨年），与原会话结果一致 ----
	# 先走 1 天进入 -769/1/1（新年度、预算窗口 1–15 日内），再做往返与治理。
	var r_step: Dictionary = session.run_day()
	_ok(bool(r_step.get("ok", false)), "I7 跨年推进 1 天成功", str(r_step))
	var clk_new: Dictionary = session.clock_snapshot()
	_ok(int(clk_new.get("year", 0)) == -769 and int(clk_new.get("month", 0)) == 1 and int(clk_new.get("day", 0)) == 1, "I7 已进入 -769/1/1", str(clk_new))
	_ok(int(session.read_model()["finance"]["budget"].get("paid_this_year", {}).get("qin_qixi", {}).get("official_salary", -1)) == 0, "I7 新年 paid_this_year 归零")
	var snap: Dictionary = session.snapshot()
	var js: String = JSON.stringify(snap)
	var back = JSON.parse_string(js)
	_ok(typeof(back) == TYPE_DICTIONARY, "I7 snapshot JSON 往返可解析")
	var rest: Dictionary = Factory.restore_wired_m2(back, fx)
	_ok(bool(rest.get("ok", false)), "I7 restore_wired_m2 成功", str(rest.get("code", "")) + " " + str(rest.get("message", "")))
	if bool(rest.get("ok", false)):
		var rsession = rest["session"]
		var rgw = rest["gateway"]
		_ok(_find_kind(rsession.allowed_intent_kinds("ai"), "budget_amend"), "I7 恢复后意图目录含 budget_amend")
		var fpa: Dictionary = _core_fingerprint(session.read_model())
		var fpb: Dictionary = _core_fingerprint(rsession.read_model())
		_ok(str(fpa) == str(fpb), "I7 恢复瞬间指纹一致")
		_ok(int(fpa.get("cash_total", 0)) == cash0, "I7 恢复瞬间现金总额守恒")
		# 恢复后的 gateway 仍可治理：新年 1/1 释放预备费
		var r_rel: Dictionary = _submit(rgw, "ai", "m2-budget-rel-1", "budget_release_reserve", {"region_id": "qin_qixi", "to_category": "ritual", "amount_qian": 40, "client_key": "m2-ck-rel-1"})
		_ok(bool(r_rel.get("ok", false)), "I7 恢复后可释放预备费", str(r_rel.get("code", "")))
		var r_ok_a: Dictionary = _submit(gateway, "ai", "m2-budget-rel-2", "budget_release_reserve", {"region_id": "qin_qixi", "to_category": "ritual", "amount_qian": 40, "client_key": "m2-ck-rel-2"})
		_ok(bool(r_ok_a.get("ok", false)), "I7 原会话可释放预备费", str(r_ok_a.get("code", "")))
		var ra: Dictionary = session.run_days(30)
		var rb: Dictionary = rsession.run_days(30)
		_ok(bool(ra.get("ok", false)) and bool(rb.get("ok", false)), "I7 两会话各续跑 30 天成功")
		var fpa2: Dictionary = _core_fingerprint(session.read_model())
		var fpb2: Dictionary = _core_fingerprint(rsession.read_model())
		_ok(str(fpa2) == str(fpb2), "I7 续跑 30 天后指纹一致", "A=%s B=%s" % [str(fpa2), str(fpb2)])
		_ok(int(fpa2.get("cash_total", 0)) == cash0, "I7 续跑 30 天后现金总额守恒")
		var clk2: Dictionary = session.clock_snapshot()
		_ok(int(clk2.get("year", 0)) == -769 and int(clk2.get("month", 0)) == 2 and int(clk2.get("day", 0)) == 1, "I7 续跑 30 天后到 -769/2/1", str(clk2))

	# ---- I8 确定性：同种子两次构造各自运行 60 天，结果逐字段一致 ----
	var b_a: Dictionary = Factory.build_wired_m2(fx, 42, "QIN")
	var b_b: Dictionary = Factory.build_wired_m2(fx, 42, "QIN")
	_ok(bool(b_a.get("ok", false)) and bool(b_b.get("ok", false)), "I8 两次构造成功")
	if bool(b_a.get("ok", false)) and bool(b_b.get("ok", false)):
		for b in [b_a, b_b]:
			var s = b["session"]
			var g = b["gateway"]
			_submit(g, "ai", "det-a", "official_appoint", {"official_id": "o_duzhi", "office_id": "region_governor", "client_key": "det-ck-1"})
			_submit(g, "offline", "det-b", "budget_amend", {"region_id": "qin_weibei", "category": "relief", "amount_qian": 80, "client_key": "det-ck-2"})
			s.run_days(60)
		var fa: Dictionary = _core_fingerprint(b_a["session"].read_model())
		var fb: Dictionary = _core_fingerprint(b_b["session"].read_model())
		_ok(str(fa) == str(fb), "I8 同种子两次运行 60 天指纹一致")
		_ok(int(fa.get("cash_total", 0)) == cash0, "I8 确定性会话现金总额守恒")

	_finish()


func _finish() -> void:
	print("N1-M2 INTEGRATION RESULT passed=%d failed=%d total=%d" % [_pass, _fail, _pass + _fail])
	quit(0 if _fail == 0 else 1)
