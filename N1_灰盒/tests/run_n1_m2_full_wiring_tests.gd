extends SceneTree
## N1 收口 M2 / S07 主控集成：全量装配（W4-min + S05 官员 + S08 预算 + S07 天意 + S06 AI 模块）门禁。
## 覆盖：
##   F 旧装配器不变（build_wired_default= M1；build_wired_m2 = M2 最小：w5=1/w6=0/w7=0）
##   G 全量装配：available / rule_versions / 意图目录隔离（ui_destiny 4 种；ai 7 种且无 destiny_*）
##   H 默认 Gateway 提交天意意图：占卜生效 / 幂等重放 / 重复占卜被拒 / 非 ui_destiny 被拒
##   I 快照 JSON 往返恢复：可用性/规则版本/天意状态/时间线一致
##   J 365 日闭环：确定性、四祭 4 次、占卜真实影响岁末结算（有/无占卜国库差值 == 守恒划转）
## 用法：& $godot --headless --path <N1_灰盒> --script res://tests/run_n1_m2_full_wiring_tests.gd

const Factory = preload("res://godot/scripts/readmodel/n1_session_factory.gd")

var _pass := 0
var _fail := 0
var _fail_names: Array = []


func _check(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("[PASS] %s" % label)
	else:
		_fail += 1
		_fail_names.append(label)
		print("[FAIL] %s%s" % [label, ("  —  " + detail) if detail != "" else ""])


func _canon(v) -> String:
	return JSON.stringify(v, "", true)


func _init() -> void:
	var t0 := Time.get_ticks_msec()
	print("== M2 全量装配门禁 ==")
	var fx: Dictionary = Factory.load_fixtures()
	_check(bool(fx.get("ok", false)), "F0 夹具加载 ok", str(fx.get("error", "")))

	# ---------------- F 旧装配器语义不变
	print("\n[F] 旧装配器不变")
	var m1: Dictionary = Factory.build_wired_default(42, "QIN")
	_check(bool(m1.get("ok", false)) and m1.get("session") != null, "F1 build_wired_default ok")
	var rm1: Dictionary = m1["session"].read_model()
	_check(int(rm1.get("meta", {}).get("rule_versions", {}).get("w5", -1)) == 0 and int(rm1.get("meta", {}).get("rule_versions", {}).get("w6", -1)) == 0 and int(rm1.get("meta", {}).get("rule_versions", {}).get("w7", -1)) == 0, "F2 M1 默认装配 rule_versions w5/w6/w7 仍为 0", _canon(rm1.get("meta", {}).get("rule_versions", {})))
	var m2: Dictionary = Factory.build_wired_m2(fx, 42, "QIN")
	_check(bool(m2.get("ok", false)), "F3 build_wired_m2 ok")
	var rm2: Dictionary = m2["session"].read_model()
	var rv2: Dictionary = rm2.get("meta", {}).get("rule_versions", {})
	_check(int(rv2.get("w5", -1)) == 1 and int(rv2.get("w6", -1)) == 0 and int(rv2.get("w7", -1)) == 0, "F4 M2 最小装配 w5=1 / w6=0 / w7=0（旧 M2 集成断言保持）", _canon(rv2))
	_check(not bool((rm2.get("destiny", {}) as Dictionary).get("available", true)) and not bool((rm2.get("ai", {}) as Dictionary).get("available", true)), "F5 M2 最小装配 destiny/ai 均不可用")
	var m1y: Dictionary = m1["session"].run_days(360)
	_check(bool(m1y.get("ok", false)) and int(m1["session"].read_model().get("headline", {}).get("treasury_cash_qian", -1)) == 351032, "F6 M1 默认装配 360 日年结国库仍 351032（S03 年结截图同值，未漂移）", str(m1["session"].read_model().get("headline", {}).get("treasury_cash_qian", -1)))

	# ---------------- G 全量装配
	print("\n[G] 全量装配")
	var t1 := Time.get_ticks_msec()
	var full: Dictionary = Factory.build_wired_m2_full_default(42, "QIN")
	_check(bool(full.get("ok", false)) and full.get("session") != null and full.get("gateway") != null, "G1 build_wired_m2_full_default ok", str(full.get("code", "")) + " " + str(full.get("message", "")))
	print("  full build ms=%d" % (Time.get_ticks_msec() - t1))
	_check(full.get("destiny_module") != null and full.get("ai_module") != null and full.get("officials_module") != null and full.get("budget_module") != null, "G2 四个 M2 模块均已装配进返回字典")
	var f_sess = full["session"]
	var rmf: Dictionary = f_sess.read_model()
	var avail: Dictionary = rmf.get("available", {})
	_check(bool(avail.get("finance", false)) and bool(avail.get("granary", false)) and bool(avail.get("officials", false)) and bool(avail.get("destiny", false)) and bool(avail.get("ai", false)), "G3 available：finance/granary/officials/destiny/ai 全 true", _canon(avail))
	_check(not bool(avail.get("market", true)) and not bool(avail.get("works", true)), "G4 未接的 market/works 仍如实 false")
	var rvf: Dictionary = rmf.get("meta", {}).get("rule_versions", {})
	_check(int(rvf.get("w4_schema", -1)) == 1 and int(rvf.get("w5", -1)) == 1 and int(rvf.get("w6", -1)) == 1 and int(rvf.get("w7", -1)) == 1, "G5 rule_versions w4_schema=1 / w5=1 / w6=1 / w7=1", _canon(rvf))
	var kinds_ui: Array = f_sess.allowed_intent_kinds("ui_destiny")
	var exp_ui := ["destiny_annotation_set", "destiny_divine", "destiny_dream_seal", "destiny_dream_send"]
	var k_ui_sorted: Array = kinds_ui.duplicate()
	k_ui_sorted.sort()
	_check(k_ui_sorted == exp_ui, "G6 ui_destiny 仅 4 种 destiny_* 意图", str(k_ui_sorted))
	var kinds_ai: Array = f_sess.allowed_intent_kinds("ai")
	var exp_ai := ["budget_amend", "budget_release_reserve", "official_appoint", "official_dismiss", "tax_defer_apply", "tax_policy_set", "tax_waiver_apply"]
	var k_ai_sorted: Array = kinds_ai.duplicate()
	k_ai_sorted.sort()
	_check(k_ai_sorted == exp_ai, "G7 ai 恰 7 种（税 3 + 官 2 + 预算 2），无 destiny_*", str(k_ai_sorted))
	var spec_div: Dictionary = full["gateway"].intent_spec("destiny_divine")
	_check(_canon(spec_div.get("actor", [])) == _canon(["ui_destiny"]), "G8 destiny_* 意图规格的 actor 白名单只有 ui_destiny", _canon(spec_div.get("actor", [])))
	var k_off_sorted: Array = f_sess.allowed_intent_kinds("offline").duplicate()
	k_off_sorted.sort()
	_check(k_off_sorted == exp_ai, "G9 offline 在网关层可见 7 种税/官/预算意图且不含 destiny_*（离线脑自身只提交 3 税种由离线脑测试守卫）", str(k_off_sorted))

	# ---------------- H 默认 Gateway 提交天意意图
	print("\n[H] 默认 Gateway：天意意图")
	var gw = full["gateway"]
	var before_fiscal: Dictionary = f_sess.fiscal_view()
	var payload_div := {"year": -770, "military": 4, "diplomacy": 4, "economy": 4, "education": 3}
	var r_forbid: Dictionary = gw.submit("ai", {"request_id": "f-forbid-1", "kind": "destiny_divine", "payload": payload_div})
	_check(str(r_forbid.get("status", "")) == "rejected" and str(r_forbid.get("code", "")) == "UNKNOWN_INTENT", "H1 ai 提交 destiny_divine 被拒 UNKNOWN_INTENT（网关层 actor 隔离）", _canon([r_forbid.get("status", ""), r_forbid.get("code", "")]))
	var r_div: Dictionary = gw.submit("ui_destiny", {"request_id": "f-div-1", "kind": "destiny_divine", "payload": payload_div})
	_check(bool(r_div.get("ok", false)) and str(r_div.get("status", "")) == "effective" and str(r_div.get("code", "")) == "OK", "H2 ui_destiny 占卜提交生效", _canon([r_div.get("status", ""), r_div.get("code", ""), r_div.get("message", "")]))
	var after_fiscal: Dictionary = f_sess.fiscal_view()
	_check(int(after_fiscal.get("treasury_cash_qian", -1)) == int(before_fiscal.get("treasury_cash_qian", -2)), "H3 占卜本身不改国库现金（只是预测）")
	var rmh: Dictionary = f_sess.read_model(["destiny"])
	var dest_h: Dictionary = rmh.get("destiny", {})
	_check(bool(dest_h.get("available", false)) and bool(dest_h.get("current", {}).get("divined", false)) and int(dest_h.get("current", {}).get("year", 0)) == -770, "H4 read_model.destiny.current 显示 -770 年已占卜", _canon(dest_h.get("current", {})))
	var rc1 := str(r_div.get("receipt_id", ""))
	var divined_before := _canon(dest_h.get("current", {}))
	var r_replay: Dictionary = gw.submit("ui_destiny", {"request_id": "f-div-1", "kind": "destiny_divine", "payload": payload_div})
	var dest_h2: Dictionary = f_sess.read_model(["destiny"]).get("destiny", {})
	_check(rc1 != "" and bool(r_replay.get("ok", false)) and bool(r_replay.get("idempotent_replay", false)) and _canon(dest_h2.get("current", {})) == divined_before, "H5 同 request_id 幂等重放：标记 idempotent_replay，天意状态未被二次修改", _canon([r_replay.get("receipt_id", ""), r_replay.get("idempotent_replay", "missing"), r_replay.get("code", "")]))
	var r_again: Dictionary = gw.submit("ui_destiny", {"request_id": "f-div-2", "kind": "destiny_divine", "payload": {"year": -770, "military": 1, "diplomacy": 1, "economy": 1, "education": 1}})
	_check(not bool(r_again.get("ok", true)) and str(r_again.get("code", "")) == "ALREADY_DIVINED", "H6 同年重复占卜（新 request_id）被拒 ALREADY_DIVINED", _canon([r_again.get("status", ""), r_again.get("code", "")]))

	# ---------------- I 快照 JSON 往返
	print("\n[I] 快照 JSON 往返恢复")
	var rm_pre: Dictionary = f_sess.read_model()
	var snap: Dictionary = f_sess.snapshot()
	var rt: Variant = JSON.parse_string(JSON.stringify(snap))
	_check(rt is Dictionary, "I1 JSON.stringify→parse 往返为字典")
	var rest: Dictionary = Factory.restore_wired_m2_full_default(rt)
	_check(bool(rest.get("ok", false)) and rest.get("session") != null, "I2 restore_wired_m2_full_default ok", str(rest.get("code", "")) + " " + str(rest.get("message", "")))
	if bool(rest.get("ok", false)):
		var rs = rest["session"]
		var rmr: Dictionary = rs.read_model()
		_check(_canon(rmr.get("available", {})) == _canon(avail), "I3 恢复后 available 一致", _canon(rmr.get("available", {})))
		_check(_canon(rmr.get("meta", {}).get("rule_versions", {})) == _canon(rvf), "I4 恢复后 rule_versions 一致")
		_check(bool(rmr.get("destiny", {}).get("available", false)) and bool(rmr.get("destiny", {}).get("current", {}).get("divined", false)), "I5 恢复后 destiny 可用且占卜状态保留")
		_check(_canon(rmr.get("destiny", {}).get("current", {})) == _canon(dest_h.get("current", {})), "I6 恢复后 destiny.current 与恢复前一致")
		_check(_canon(rmr.get("timeline", [])) == _canon(rm_pre.get("timeline", [])) and (rm_pre.get("timeline", []) as Array).size() >= 1, "I7 恢复后 timeline 与恢复前一致且非空", "len %d vs %d" % [(rmr.get("timeline", []) as Array).size(), (rm_pre.get("timeline", []) as Array).size()])
		var k_ui_rest: Array = rest["gateway"].allowed_kinds("ui_destiny")
		k_ui_rest.sort()
		_check(k_ui_rest == exp_ui, "I8 恢复后 gateway 意图目录仍为 ui_destiny 4 种 destiny_*", str(k_ui_rest))
		var r_rest_again: Dictionary = rest["gateway"].submit("ui_destiny", {"request_id": "f-div-1", "kind": "destiny_divine", "payload": payload_div})
		_check(bool(r_rest_again.get("ok", false)) and bool(r_rest_again.get("idempotent_replay", false)), "I9 恢复后旧 request_id 仍幂等重放（idempotent_replay=true）", _canon([r_rest_again.get("status", ""), r_rest_again.get("idempotent_replay", "missing"), r_rest_again.get("code", "")]))
		var r_rest_dup: Dictionary = rest["gateway"].submit("ui_destiny", {"request_id": "f-div-3", "kind": "destiny_divine", "payload": payload_div})
		_check(str(r_rest_dup.get("code", "")) == "ALREADY_DIVINED", "I10 恢复后不重复占卜（新 request_id 仍 ALREADY_DIVINED）", _canon([r_rest_dup.get("status", ""), r_rest_dup.get("code", "")]))

	# ---------------- J 365 日：确定性 + 占卜真实影响岁末结算
	print("\n[J] 全量会话一年闭环（含预算/官员/天意/AI 模块）")
	var a1: Dictionary = Factory.build_wired_m2_full_default(42, "QIN")
	var a2: Dictionary = Factory.build_wired_m2_full_default(42, "QIN")
	var b1: Dictionary = Factory.build_wired_m2_full_default(42, "QIN")
	var sa = a1["session"]
	var sa2 = a2["session"]
	var sb = b1["session"]
	var rd_a1: Dictionary = sa.run_days(360)
	var rd_a2: Dictionary = sa2.run_days(360)
	# b1：先占卜再跑一年（占卜必须发生在年首、年份 == 当前年）
	var div_b: Dictionary = b1["gateway"].submit("ui_destiny", {"request_id": "f-div-b", "kind": "destiny_divine", "payload": payload_div})
	var rd_b: Dictionary = sb.run_days(360)
	_check(bool(rd_a1.get("ok", false)) and bool(rd_a2.get("ok", false)) and bool(rd_b.get("ok", false)), "J1 三个全量会话各跑 360 日 ok", _canon([rd_a1.get("ok", false), rd_a2.get("ok", false), rd_b.get("ok", false)]))
	var rma1: Dictionary = sa.read_model()
	var rma2: Dictionary = sa2.read_model()
	_check(_canon(rma1.get("headline", {})) == _canon(rma2.get("headline", {})) and _canon(rma1.get("timeline", [])) == _canon(rma2.get("timeline", [])), "J2 同 seed 全量会话跑一年：headline 与 timeline 逐字一致（确定性）")
	_check(int(rma1.get("destiny", {}).get("rite_count", 0)) == 4, "J3 全量会话一年自动四祭 4 次（system/priest 确定性流程）", str(rma1.get("destiny", {}).get("rite_count", -1)))
	_check(int(rma1.get("meta", {}).get("rule_versions", {}).get("w7", -1)) == 1 and int(rma1.get("meta", {}).get("rule_versions", {}).get("w6", -1)) == 1, "J4 一年后 readiness w6=1/w7=1 未降级")
	var base_treasury: int = int(rma1.get("headline", {}).get("treasury_cash_qian", -1))
	_check(bool(div_b.get("ok", false)), "J5 对照组会话先占卜生效", _canon([div_b.get("status", ""), div_b.get("code", ""), div_b.get("message", "")]))
	var rmb: Dictionary = sb.read_model()
	var div_treasury: int = int(rmb.get("headline", {}).get("treasury_cash_qian", -1))
	_check(div_treasury > base_treasury, "J7 有占卜 vs 无占卜岁末结算后国库现金上升（占卜真实影响规则）", "base=%d div=%d delta=%d" % [base_treasury, div_treasury, div_treasury - base_treasury])
	var has_settle_rcpt: bool = false
	var settle_growth_qian: int = 0
	for rc in sb.receipts_view():
		if rc is Dictionary and str((rc as Dictionary).get("kind", "")) == "destiny_year_settlement":
			has_settle_rcpt = true
			var eff: Variant = (rc as Dictionary).get("effect", {})
			if eff is Dictionary:
				settle_growth_qian += int((eff as Dictionary).get("growth_qian", 0))
	_check(has_settle_rcpt and settle_growth_qian > 0, "J8 岁末产生 system 回执 destiny_year_settlement，结转金额 > 0", "growth_qian=%d" % settle_growth_qian)
	var diff_t: int = div_treasury - base_treasury
	var review_growth: Dictionary = {}
	var dest_rmb: Dictionary = rmb.get("destiny", {})
	for rv in (dest_rmb.get("reviews", []) as Array):
		if rv is Dictionary and int((rv as Dictionary).get("year", 0)) == -770:
			review_growth = ((rv as Dictionary).get("growth", {}) as Dictionary)
	var g_t: int = int(review_growth.get("treasury_delta_qian", 0))
	var g_p: int = int(review_growth.get("private_delta_qian", 0))
	var g_all: int = int(review_growth.get("total_qian", 0))
	_check(diff_t > 0 and g_t == diff_t and g_all == settle_growth_qian and g_all == g_t + g_p, "J9 守恒对账：结算 total=%d == 国库+%d + 民户+%d，且国库增量 == 与无占卜对照的差值 %d" % [g_all, g_t, g_p, diff_t], "growth=%s" % _canon(review_growth))

	var elapsed := Time.get_ticks_msec() - t0
	print("\nM2-FULL-WIRING RESULT passed=%d failed=%d total=%d elapsed_ms=%d" % [_pass, _fail, _pass + _fail, elapsed])
	if not _fail_names.is_empty():
		print("  FAILED: %s" % str(_fail_names))
	quit(0 if _fail == 0 else 1)
