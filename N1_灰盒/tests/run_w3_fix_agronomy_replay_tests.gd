extends SceneTree
## W3 修复回归：v6/v7/v8 月结粪肥（livestock_month，v6 独立账本）与 core 农艺事实交错重演。
## 覆盖 GranaryV4.replay_and_verify(c, y, m, d, v6_ledger) 与 core._replay_agronomy_v3(ledger, v6_ledger)。
## 运行：
##   Godot_console.exe --headless --path <N1_灰盒> --script res://tests/run_w3_fix_agronomy_replay_tests.gd

const EconomyLoader = preload("res://godot/scripts/economy/economy_loader.gd")
const EconomySession = preload("res://godot/scripts/economy/economy_session.gd")
const DataCatalog = preload("res://godot/scripts/core/data_catalog.gd")
const GranaryV4 = preload("res://godot/scripts/economy/granary_v4.gd")
const Bridge = preload("res://godot/scripts/economy/w3_v8_bridge.gd")

const SEED := 42
const REG := "qin_qixi"
const PLOT := "qin_qixi_p02"

var passed: int = 0
var failed: int = 0
var tables: Dictionary = {}
var clock: Dictionary = {}
var reg: Dictionary = {}

func _initialize() -> void:
	call_deferred("_run")

func ck(name: String, cond: bool, detail: String = "") -> void:
	if cond:
		passed += 1
		print("  PASS  " + name)
	else:
		failed += 1
		print("  FAIL  " + name + (" :: " + detail if detail != "" else ""))

func ok(name: String, r: Dictionary) -> bool:
	var good: bool = bool(r.get("ok", false))
	ck(name, good, "code=%s message=%s error=%s" % [str(r.get("code", "")), str(r.get("message", "")), str(r.get("error", ""))])
	return good

func _finish() -> void:
	print("W3-FIX-AGRONOMY-REPLAY RESULT passed=%d failed=%d total=%d" % [passed, failed, passed + failed])
	quit(0 if failed == 0 else 1)

func _livestock_only(ledger: Array) -> Array:
	var out: Array = []
	for f in ledger:
		if typeof(f) == TYPE_DICTIONARY and str(f.get("kind", "")) == "livestock_month":
			out.append(f)
	return out

func _non_livestock_only(ledger: Array) -> Array:
	var out: Array = []
	for f in ledger:
		if typeof(f) == TYPE_DICTIONARY and str(f.get("kind", "")) != "livestock_month":
			out.append(f)
	return out

func _first_live_index(ledger: Array, fid: int) -> int:
	for i in range(ledger.size()):
		if typeof(ledger[i]) == TYPE_DICTIONARY:
			var fd: Dictionary = ledger[i]
			if str(fd.get("kind", "")) == "livestock_month" and int(fd.get("fact_id", -1)) == fid:
				return i
	return -1

func _ceil_bp(area: int, bp: int) -> int:
	return (area * bp + 9999) / 10000

func _field_demand(rid: String, pid: String, op: String, use: String, prio: int, need: int, area: int, crop: String) -> Dictionary:
	return {"demander": "field:" + op, "use": use, "priority": prio, "days_needed": need, "plot_id": pid, "operation": op, "area_mu": area, "crop_id": crop}

func _alloc(s: RefCounted, rid: String, demands: Array) -> Dictionary:
	return s.economy_request({"kind": "labor_allocate", "region_id": rid, "demands": demands})

func _pub_field_op(s: RefCounted, rid: String, pid: String, op: String, crop_id: String) -> Dictionary:
	var def: Dictionary = tables["operation_params"]["operations_by_crop"][crop_id][op]
	var gp: Dictionary = s.get_plot(pid)
	var area: int = int(gp["plot"]["area_mu"])
	if str(gp["plot"]["status"]) == "growing":
		area = int(gp["plot"]["sown_area_mu"])
	var need: int = _ceil_bp(area, int(def["days_per_mu_bp"]))
	return _alloc(s, rid, [_field_demand(rid, pid, op, str(def["use"]), int(def["priority"]), need, area, crop_id)])

func _run() -> void:
	print("== W3 修复回归：agronomy 重演 × v6 livestock_month 粪肥链 ==")
	var lr: Dictionary = EconomyLoader.load_tables_v7()
	if not ok("T00 v7 表装载", lr):
		_finish()
		return
	tables = lr["tables"]
	clock = DataCatalog.load_clock_config()["data"]
	reg = DataCatalog.load_state_registry()["data"]

	# ============================================================ F1. v7 seed42 harvest + v6 ledger replay
	print("-- F1. v7 seed42 run_days(129)+harvest p02：传 v6 账本重演 --")
	var m7: Dictionary = EconomySession.create_v7(SEED, clock, reg, "QIN", tables, {})
	if not ok("F1 create_v7 seed42 QIN", m7):
		_finish()
		return
	var s7: RefCounted = m7["session"]
	if not ok("F1 v7 run_days(129)", s7.run_days(129)):
		_finish()
		return
	var c7: Dictionary = s7.clock_snapshot()
	ck("F1 时钟 = -770-05-10", int(c7["year"]) == -770 and int(c7["month"]) == 5 and int(c7["day"]) == 10, str(c7))
	if not ok("F1 v7 harvest qin_qixi_p02", s7.economy_request({"kind": "harvest", "region_id": REG, "plot_id": PLOT})):
		_finish()
		return
	var vl7: Array = s7._v6._ledger
	var live7: Array = _livestock_only(vl7)
	ck("F1 v6 账本含 8 条 livestock_month（1~4 月末 × 2 地区）", live7.size() == 8, "count=%d" % live7.size())
	var e7: String = GranaryV4.replay_and_verify(s7._core, -770, 5, 10, vl7)
	ck("F1 v7 传 v6 账本：GranaryV4.replay_and_verify == 空串", e7 == "", e7)
	var e7_old: String = GranaryV4.replay_and_verify(s7._core, -770, 5, 10)
	ck("F1 旧调用（不传 v6 账本，默认兼容）仍返回 SNAPSHOT_AGRONOMY_MISMATCH", e7_old.begins_with("SNAPSHOT_AGRONOMY_MISMATCH"), e7_old)
	var e7_nl: String = GranaryV4.replay_and_verify(s7._core, -770, 5, 10, _non_livestock_only(vl7))
	ck("F1 v6 账本中非 livestock_month 条目被忽略（结果同旧调用）", e7_nl == e7_old, "nl='%s' old='%s'" % [e7_nl, e7_old])

	# ============================================================ F2. v8 same fixture + bridge validation
	print("-- F2. v8 同夹具传 v6 账本重演 + bridge 校验 --")
	var m8: Dictionary = Bridge.create_v8_session(SEED, clock, reg, "QIN", tables, {})
	if not ok("F2 create_v8_session seed42 QIN", m8):
		_finish()
		return
	var s8: RefCounted = m8["session"]
	if not ok("F2 v8 run_days(129)", s8.run_days(129)):
		_finish()
		return
	if not ok("F2 v8 harvest qin_qixi_p02", s8.economy_request({"kind": "harvest", "region_id": REG, "plot_id": PLOT})):
		_finish()
		return
	var e8: String = GranaryV4.replay_and_verify(s8._core, -770, 5, 10, s8._v6._ledger)
	ck("F2 v8 传 v6 账本：GranaryV4.replay_and_verify == 空串", e8 == "", e8)
	var e8_old: String = GranaryV4.replay_and_verify(s8._core, -770, 5, 10)
	ck("F2 v8 旧调用（不传 v6 账本）仍返回 SNAPSHOT_AGRONOMY_MISMATCH", e8_old.begins_with("SNAPSHOT_AGRONOMY_MISMATCH"), e8_old)
	var vv: Dictionary = s8._bridge.validate_v8_session()
	ok("F2 validate_v8_session() 通过", vv)

	# ============================================================ F3. tampered v6 ledger negatives
	print("-- F3. 篡改 v6 账本负例 --")
	var li3: int = _first_live_index(vl7, 3)
	ck("F3 定位 fact_id=3 的 livestock_month（qin_qixi -770-01-30, 3000+22=3022）", li3 >= 0 and str(vl7[li3]["region_id"]) == REG and int(vl7[li3]["amendments_manure_before_units"]) == 3000 and int(vl7[li3]["manure_added_units"]) == 22 and int(vl7[li3]["amendments_manure_after_units"]) == 3022, "idx=%d fact=%s" % [li3, str(vl7[li3]) if li3 >= 0 else "missing"])
	if li3 >= 0:
		var ta: Array = vl7.duplicate(true)
		ta[li3]["amendments_manure_after_units"] = int(ta[li3]["amendments_manure_after_units"]) + 1
		var ea: String = GranaryV4.replay_and_verify(s7._core, -770, 5, 10, ta)
		ck("F3-a after+1（after != before+added）→ INVALID 且带 fact_id/region", ea.begins_with("SNAPSHOT_LIVESTOCK_AMENDMENTS_INVALID") and ea.contains("fact_id=3") and ea.contains("region=qin_qixi") and ea.contains("after 必须等于 before+added"), ea)

		var tb: Array = vl7.duplicate(true)
		tb[li3]["manure_added_units"] = int(tb[li3]["manure_added_units"]) + 1
		var eb: String = GranaryV4.replay_and_verify(s7._core, -770, 5, 10, tb)
		ck("F3-b added+1（after != before+added）→ INVALID", eb.begins_with("SNAPSHOT_LIVESTOCK_AMENDMENTS_INVALID") and eb.contains("fact_id=3") and eb.contains("after 必须等于 before+added"), eb)

		var tc: Array = vl7.duplicate(true)
		tc.remove_at(li3)
		var ec: String = GranaryV4.replay_and_verify(s7._core, -770, 5, 10, tc)
		ck("F3-c 删除 fact_id=3（链断）→ 拒（MISMATCH 链断或农艺不符）", ec.begins_with("SNAPSHOT_LIVESTOCK_AMENDMENTS_MISMATCH") or ec.begins_with("SNAPSHOT_AGRONOMY_MISMATCH"), ec)

		var td: Array = vl7.duplicate(true)
		var b0: int = int(td[li3]["amendments_manure_before_units"])
		var a0: int = int(td[li3]["amendments_manure_after_units"])
		td[li3]["amendments_manure_before_units"] = b0 - 1
		td[li3]["amendments_manure_after_units"] = a0 - 1
		var ed: String = GranaryV4.replay_and_verify(s7._core, -770, 5, 10, td)
		ck("F3-d before/after 同步-1（链内自洽但与当前重演值不一致）→ MISMATCH", ed.begins_with("SNAPSHOT_LIVESTOCK_AMENDMENTS_MISMATCH") and ed.contains("fact_id=3") and ed.contains("region=qin_qixi") and ed.contains("当前重演值=3000") and ed.contains("事实 before=2999"), ed)

		var te: Array = vl7.duplicate(true)
		te[li3]["month"] = 3
		te[li3]["day"] = 30
		var ee: String = GranaryV4.replay_and_verify(s7._core, -770, 5, 10, te)
		ck("F3-e 首条 livestock_month 日期改为 3-30 造成日期逆序 → INVALID 日期逆序", ee.begins_with("SNAPSHOT_LIVESTOCK_AMENDMENTS_INVALID") and ee.contains("日期逆序"), ee)

		var li7: int = _first_live_index(vl7, 7)
		if li7 >= 0:
			var tf: Array = vl7.duplicate(true)
			tf[li7]["month"] = 1
			tf[li7]["day"] = 30
			var ef: String = GranaryV4.replay_and_verify(s7._core, -770, 5, 10, tf)
			ck("F3-f 第二条 qin_qixi livestock_month 月份改为 1 月 → INVALID 同月重复", ef.begins_with("SNAPSHOT_LIVESTOCK_AMENDMENTS_INVALID") and ef.contains("同月重复"), ef)

		var tg: Array = vl7.duplicate(true)
		tg[li3]["manure_added_units"] = -1
		var eg: String = GranaryV4.replay_and_verify(s7._core, -770, 5, 10, tg)
		ck("F3-g added=-1 → INVALID 非负整数", eg.begins_with("SNAPSHOT_LIVESTOCK_AMENDMENTS_INVALID") and eg.contains("非负整数"), eg)

		var tg2: Array = vl7.duplicate(true)
		tg2[li3]["amendments_manure_before_units"] = 3000.5
		var eg2: String = GranaryV4.replay_and_verify(s7._core, -770, 5, 10, tg2)
		ck("F3-g2 before 为浮点 3000.5 → INVALID 非负整数", eg2.begins_with("SNAPSHOT_LIVESTOCK_AMENDMENTS_INVALID") and eg2.contains("非负整数"), eg2)

		var th: Array = vl7.duplicate(true)
		th[li3]["region_id"] = "nope_region"
		var eh: String = GranaryV4.replay_and_verify(s7._core, -770, 5, 10, th)
		ck("F3-h region_id 不在重演地区 → INVALID 不属于重演地区", eh.begins_with("SNAPSHOT_LIVESTOCK_AMENDMENTS_INVALID") and eh.contains("不属于重演地区"), eh)

	# ============================================================ F4. interleaving with month-ends + fertilize on day 30
	print("-- F4. 多个月末 + 日 30 施肥消耗粪肥 + 再跨月末 + 收获：交错重演 --")
	var m4: Dictionary = EconomySession.create_v7(SEED, clock, reg, "QIN", tables, {})
	if not ok("F4 create_v7 seed42 QIN", m4):
		_finish()
		return
	var s4: RefCounted = m4["session"]
	if not ok("F4 run_days(31) → 时钟 2-2（已跨 1-30 月末）", s4.run_days(31)):
		_finish()
		return
	var c4a: Dictionary = s4.clock_snapshot()
	ck("F4a 时钟 = -770-02-02", int(c4a["year"]) == -770 and int(c4a["month"]) == 2 and int(c4a["day"]) == 2, str(c4a))
	ck("F4a 1-30 月结后 qin_qixi 粪肥=3022（3000+22）", int(s4._core._state["agronomy"]["regions"][REG]["amendments"]["manure_units"]) == 3022, "manure=%d" % int(s4._core._state["agronomy"]["regions"][REG]["amendments"]["manure_units"]))
	if not ok("F4 sow millet on qin_qixi_p01 @2-2", s4.economy_request({"kind": "sow", "region_id": REG, "plot_id": "qin_qixi_p01", "crop_id": "millet"})):
		_finish()
		return
	if not ok("F4 run_days(28) → 时钟 2-30（日 30；2 月月结在 tick 中尚未执行）", s4.run_days(28)):
		_finish()
		return
	var c4b: Dictionary = s4.clock_snapshot()
	ck("F4b 时钟 = -770-02-30", int(c4b["year"]) == -770 and int(c4b["month"]) == 2 and int(c4b["day"]) == 30, str(c4b))
	ck("F4b 到达 2-30 后 qin_qixi 粪肥仍为 3022（2 月月结尚未执行）", int(s4._core._state["agronomy"]["regions"][REG]["amendments"]["manure_units"]) == 3022, "manure=%d" % int(s4._core._state["agronomy"]["regions"][REG]["amendments"]["manure_units"]))
	var rf: Dictionary = _pub_field_op(s4, REG, "qin_qixi_p01", "fertilize_apply", "millet")
	if not ok("F4 时钟日 30 公开 labor_allocate(fertilize_apply millet p01) 成功", rf):
		_finish()
		return
	var op4: Dictionary = {}
	for f in (rf.get("facts", []) as Array):
		if str(f.get("kind", "")) == "management_operation" and str(f.get("operation", "")) == "fertilize_apply":
			op4 = f
	ck("F4 日 30 施肥 management_operation：amendment=manure、扣 160、days_needed=days_allocated=2 无短缺", not op4.is_empty() and str(op4.get("amendment", "")) == "manure" and int(op4.get("amendment_units_used", -1)) == 160 and int(op4.get("days_needed", -1)) == 2 and int(op4.get("days_allocated", -1)) == 2, str(op4))
	ck("F4 施肥后粪肥 3022-160=2862（在 2-30 月结 +22 之前）", int(s4._core._state["agronomy"]["regions"][REG]["amendments"]["manure_units"]) == 2862, "manure=%d" % int(s4._core._state["agronomy"]["regions"][REG]["amendments"]["manure_units"]))
	if not ok("F4 run_days(70) → 时钟 5-10（跨 2-30/3-30/4-30 三个月末）", s4.run_days(70)):
		_finish()
		return
	var c4c: Dictionary = s4.clock_snapshot()
	ck("F4c 时钟 = -770-05-10", int(c4c["year"]) == -770 and int(c4c["month"]) == 5 and int(c4c["day"]) == 10, str(c4c))
	if not ok("F4 harvest qin_qixi_p02 @5-10", s4.economy_request({"kind": "harvest", "region_id": REG, "plot_id": PLOT})):
		_finish()
		return
	var vl4: Array = s4._v6._ledger
	var live4: Array = _livestock_only(vl4)
	ck("F4 livestock_month 条数 = 8（4 个月末 × 2 地区）", live4.size() == 8, "count=%d" % live4.size())
	var q2: Dictionary = {}
	for lv in live4:
		if str(lv.get("region_id", "")) == REG and int(lv.get("year", 0)) == -770 and int(lv.get("month", 0)) == 2:
			q2 = lv
	ck("F4 2-30 qin_qixi livestock_month before=2862 added=22 after=2884（真实顺序：日 30 施肥在前、月结在后）", not q2.is_empty() and int(q2.get("amendments_manure_before_units", -1)) == 2862 and int(q2.get("manure_added_units", -1)) == 22 and int(q2.get("amendments_manure_after_units", -1)) == 2884 and int(q2.get("month", 0)) == 2 and int(q2.get("day", 0)) == 30, str(q2))
	ck("F4 终态 qin_qixi 粪肥 = 2862+22+22+22 = 2928", int(s4._core._state["agronomy"]["regions"][REG]["amendments"]["manure_units"]) == 2928, "manure=%d" % int(s4._core._state["agronomy"]["regions"][REG]["amendments"]["manure_units"]))
	var e4: String = GranaryV4.replay_and_verify(s4._core, -770, 5, 10, vl4)
	ck("F4 多个月末 + 日 30 施肥 + 再跨月末 + 收获：传 v6 账本重演 == 空串", e4 == "", e4)
	var e4_old: String = GranaryV4.replay_and_verify(s4._core, -770, 5, 10)
	ck("F4 不传 v6 账本仍返回 SNAPSHOT_AGRONOMY_MISMATCH（默认兼容）", e4_old.begins_with("SNAPSHOT_AGRONOMY_MISMATCH"), e4_old)

	_finish()
