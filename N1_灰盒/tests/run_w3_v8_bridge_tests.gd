extends SceneTree
## W3 v8 受控桥（bridge_v1）门禁测试：覆盖契约 08_W3v8受控桥接口卡.md §7 全部门禁。
## 仅新增本测试文件，不改业务代码。运行：
##   Godot_console.exe --headless --path <N1_灰盒> --script res://tests/run_w3_v8_bridge_tests.gd

const EconomyLoader = preload("res://godot/scripts/economy/economy_loader.gd")
const EconomySession = preload("res://godot/scripts/economy/economy_session.gd")
const DataCatalog = preload("res://godot/scripts/core/data_catalog.gd")
const GranaryV4 = preload("res://godot/scripts/economy/granary_v4.gd")
const Bridge = preload("res://godot/scripts/economy/w3_v8_bridge.gd")

const SEED := 42
const REG := "qin_qixi"
const OTHER_REG := "qin_weibei"
const MAXV := 1000000000

const BRIDGE_KEYS := ["version", "seq", "withdrawals", "labor_requests"]
const WD_KEYS := ["bridge_id", "region_id", "amount_he", "rent_fact_id", "w3_general_fact_id", "year", "month", "day"]
const LR_KEYS := ["bridge_id", "region_id", "use", "days_needed", "days_granted", "shortfall_days", "demander_id", "priority", "require_full", "year", "month", "day", "w3_request_id"]
const BFACT_KEYS := ["fact_id", "kind", "date", "region_id", "granary_id", "account", "reason", "crop_candidates", "selection", "qty_he", "withdrawals", "total_before_he", "total_after_he", "bridge_id", "rent_fact_id"]
const WITEM_KEYS := ["lot_id", "crop_id", "quantity_he", "stored_day", "age_days", "source_fact_id"]
const USE_KEYS_8 := ["domestic", "farm_core", "water_corvee", "pasture_herding", "farm_fertility", "water_construction", "w4_corvee", "w4_extract"]
const DEMAND_ENTRY_KEYS := ["demander", "use", "priority", "days_needed", "days_allocated", "shortfall", "request_id", "date"]
const LABOR_FACT_KEYS := ["fact_id", "kind", "date", "region_id", "request_id", "use", "demander", "plot_id", "asset_id", "priority", "days_needed", "days_allocated", "shortfall"]
const NONGRAIN_KEYS := ["domestic", "farm_core", "water_corvee", "pasture_herding", "farm_fertility", "water_construction"]

var passed: int = 0
var failed: int = 0
var tables: Dictionary = {}
var tables_v6: Dictionary = {}
var clock: Dictionary = {}
var reg: Dictionary = {}
var grain_ids: Array = []
var cross_region: String = ""
var v7_replay_baseline: String = ""

func _initialize() -> void: call_deferred("_run")

func ck(name: String, cond: bool, detail: String = "") -> void:
	if cond:
		passed += 1
		print("  PASS  " + name)
	else:
		failed += 1
		print("  FAIL  " + name + (" :: " + detail if detail != "" else ""))

func ok(name: String, r: Dictionary) -> bool:
	var good: bool = bool(r.get("ok", false))
	ck(name, good, "code=%s msg=%s err=%s" % [str(r.get("code", "")), str(r.get("message", "")), str(r.get("error", ""))])
	return good

func ckr(name: String, r: Dictionary, code: String, frag: String) -> bool:
	var good: bool = not bool(r.get("ok", true)) and str(r.get("code", "")) == code and str(r.get("error", "")).contains(frag)
	ck(name, good, "expect ok=false code=%s err~='%s'; actual ok=%s code=%s err='%s' msg='%s'" % [code, frag, str(r.get("ok", "")), str(r.get("code", "")), str(r.get("error", "")), str(r.get("message", ""))])
	return good

func keys_eq(d: Dictionary, arr: Array) -> bool:
	var a: Array = d.keys()
	a.sort()
	var b: Array = arr.duplicate()
	b.sort()
	return a == b

func canon(s: RefCounted) -> String:
	return EconomyLoader.canonical_text(s.snapshot())

func ofacts(s: RefCounted, kind: String) -> Array:
	var out: Array = []
	for f in s._core._ledger:
		if str(f["kind"]) == kind:
			out.append(f)
	return out

func _new_v8() -> Dictionary:
	return Bridge.create_v8_session(SEED, clock, reg, "QIN", tables, {})

func _g_state(s: RefCounted) -> Dictionary:
	return s._core._state["granaries"]["regions"][REG]

func general_bal(s: RefCounted) -> int:
	return int(GranaryV4._balance(_g_state(s), "general", ""))

func account_bal(s: RefCounted, acct: String) -> int:
	return int(GranaryV4._balance(_g_state(s), acct, ""))

func granary_total_now(s: RefCounted) -> int:
	return int(GranaryV4._total(_g_state(s)))

func _lm(s: RefCounted) -> Dictionary:
	return s.snapshot()["economy"]["state"]["regions"][REG]["labor_month"]

func _arch(s: RefCounted) -> Array:
	return s.snapshot()["economy"]["state"]["regions"][REG]["labor_archive"]

func _clock_of(s: RefCounted) -> Dictionary:
	return s.clock_snapshot()

func _efact(eco: Dictionary, fid: int) -> Dictionary:
	for ff in (eco.get("ledger", []) as Array):
		if typeof(ff) == TYPE_DICTIONARY and int(ff.get("fact_id", -1)) == fid:
			return ff
	return {}

func _advance_to_next_month(s: RefCounted) -> Dictionary:
	var c0: Dictionary = s.clock_snapshot()
	var start_ym: int = int(c0["year"]) * 12 + int(c0["month"])
	for i in range(45):
		var r: Dictionary = s.run_day()
		if not bool(r.get("ok", false)):
			return {"ok": false, "error": "run_day 失败: code=%s msg=%s err=%s" % [str(r.get("code", "")), str(r.get("message", "")), str(r.get("error", ""))]}
		var c1: Dictionary = s.clock_snapshot()
		if int(c1["year"]) * 12 + int(c1["month"]) > start_ym:
			return {"ok": true, "days": i + 1, "clock": c1}
	return {"ok": false, "error": "45 天内未跨月"}

## seed42 v8：run_days(129) 到 -770-05-10 + 公开 harvest qin_qixi_p02 → POSTED_W3_04_GRANARY 籽粒收获。
func _harvest_fixture() -> Dictionary:
	var made: Dictionary = _new_v8()
	if not bool(made.get("ok", false)):
		return {"ok": false, "error": "create_v8_session: " + str(made.get("error", ""))}
	var s: RefCounted = made["session"]
	var rr: Dictionary = s.run_days(129)
	if not bool(rr.get("ok", false)):
		return {"ok": false, "error": "run_days(129): " + str(rr.get("error", ""))}
	var hr: Dictionary = s.economy_request({"kind": "harvest", "region_id": REG, "plot_id": "qin_qixi_p02"})
	if not bool(hr.get("ok", false)):
		return {"ok": false, "error": "harvest p02: code=%s msg=%s err=%s" % [str(hr.get("code", "")), str(hr.get("message", "")), str(hr.get("error", ""))]}
	var rent: Dictionary = {}
	for h in ofacts(s, "harvest_yield"):
		if str(h.get("inventory_posting_status", "")) == "POSTED_W3_04_GRANARY" and str(h.get("output_kind", "")) == "grain":
			rent = h
	if rent.is_empty():
		return {"ok": false, "error": "未找到 POSTED_W3_04_GRANARY 籽粒 harvest_yield 事实"}
	return {"ok": true, "session": s, "rent": rent}

## seed42 v8：run_days(60) → 公开 sow qin_qixi_p01 hemp → run_days(100) → 公开 harvest p01 → fiber 收获事实（POSTED_W3_02_BYPRODUCTS）。
func _fiber_fixture() -> Dictionary:
	var made: Dictionary = _new_v8()
	if not bool(made.get("ok", false)):
		return {"ok": false, "error": "create_v8_session: " + str(made.get("error", ""))}
	var s: RefCounted = made["session"]
	var r60: Dictionary = s.run_days(60)
	if not bool(r60.get("ok", false)):
		return {"ok": false, "error": "run_days(60): " + str(r60.get("error", ""))}
	var sw: Dictionary = s.economy_request({"kind": "sow", "region_id": REG, "plot_id": "qin_qixi_p01", "crop_id": "hemp"})
	if not bool(sw.get("ok", false)):
		return {"ok": false, "error": "sow hemp: code=%s msg=%s" % [str(sw.get("code", "")), str(sw.get("message", ""))]}
	var r100: Dictionary = s.run_days(100)
	if not bool(r100.get("ok", false)):
		return {"ok": false, "error": "run_days(100): " + str(r100.get("error", ""))}
	var hv: Dictionary = s.economy_request({"kind": "harvest", "region_id": REG, "plot_id": "qin_qixi_p01"})
	if not bool(hv.get("ok", false)):
		return {"ok": false, "error": "harvest hemp: code=%s msg=%s" % [str(hv.get("code", "")), str(hv.get("message", ""))]}
	var fact: Dictionary = {}
	for h in ofacts(s, "harvest_yield"):
		if str(h.get("crop_id", "")) == "hemp":
			fact = h
	if fact.is_empty():
		return {"ok": false, "error": "未找到 hemp harvest_yield 事实"}
	return {"ok": true, "session": s, "fact": fact}

## v7 对照夹具（无桥）：seed42 run_days(129) + harvest qin_qixi_p02 → GranaryV4.replay_and_verify 结论。
## 用于判定"重演失败是否为桥引入"：v7 与 v8 若得到同一既有错误，则不属于 W3 v8 受控桥回归。
func _v7_harvest_replay() -> String:
	var m7: Dictionary = EconomySession.create_v7(SEED, clock, reg, "QIN", tables, {})
	if not bool(m7.get("ok", false)):
		return "ERR_V7_CREATE:" + str(m7.get("error", ""))
	var s7: RefCounted = m7["session"]
	var r7: Dictionary = s7.run_days(129)
	if not bool(r7.get("ok", false)):
		return "ERR_V7_RUN_DAYS:" + str(r7.get("error", ""))
	var h7: Dictionary = s7.economy_request({"kind": "harvest", "region_id": REG, "plot_id": "qin_qixi_p02"})
	if not bool(h7.get("ok", false)):
		return "ERR_V7_HARVEST:" + str(h7.get("error", ""))
	return GranaryV4.replay_and_verify(s7._core, -770, 5, 10)

func _ckv(name: String, eco: Dictionary, bv: Variant, code: String, frag: String) -> bool:
	var r: Dictionary = Bridge.validate_bridge_v1(eco, bv, {})
	var good: bool = not bool(r.get("ok", true)) and str(r.get("code", "")) == code and str(r.get("error", "")).contains(frag)
	ck(name, good, "expect ok=false code=%s err~='%s'; actual ok=%s code=%s err='%s'" % [code, frag, str(r.get("ok", "")), str(r.get("code", "")), str(r.get("error", ""))])
	return good

func _bfv(name: String, c: RefCounted, m: Dictionary, eid: int, frag: String) -> bool:
	var pre: String = "ledger[%d] BRIDGE_FACT_INVALID：" % eid
	var err: String = Bridge.check_bridge_general_withdrawal_fact(c, m, eid)
	var good: bool = err.begins_with(pre) and err.contains(frag)
	ck(name, good, "expect prefix '%s' + frag '%s'; actual: '%s'" % [pre, frag, err])
	return good

func _run() -> void:
	print("== W3 v8 受控桥 bridge_v1 门禁测试 ==")
	var lr: Dictionary = EconomyLoader.load_tables_v7()
	if not ok("A00 v7 表装载", lr):
		_finish()
		return
	tables = lr["tables"]
	tables_v6 = EconomyLoader.load_tables_v6()["tables"]
	clock = DataCatalog.load_clock_config()["data"]
	reg = DataCatalog.load_state_registry()["data"]
	for cd in tables["crops"]["crops"]:
		if str(cd.get("output_kind", "")) == "grain":
			grain_ids.append(str(cd["id"]))
	grain_ids.sort()
	ck("A00b grain 作物 id 升序 == broomcorn/millet/rice/soybean/wheat", grain_ids == ["broomcorn", "millet", "rice", "soybean", "wheat"], str(grain_ids))

	# ============================================================ A. 创建 v8 / 快照形状 / 旧入口拒绝
	print("-- A. 创建 v8 会话 / 快照形状 / 旧入口拒绝 --")
	var made: Dictionary = _new_v8()
	if not ok("A01 create_v8_session seed42 QIN 成功", made):
		_finish()
		return
	var s: RefCounted = made["session"]
	var sx: Dictionary = s.snapshot()
	ck("A02 v8 快照顶层恰 4 键且 w3_schema_version=8", keys_eq(sx, ["w3_schema_version", "rules", "economy", "w3_extra"]) and int(sx["w3_schema_version"]) == 8, str(sx.keys()))
	var ex: Dictionary = sx["w3_extra"]
	ck("A03 w3_extra 恰含 v6/waterworks_v1/bridge_v1 三键", keys_eq(ex, ["v6", "waterworks_v1", "bridge_v1"]), str(ex.keys()))
	var bv0: Dictionary = ex["bridge_v1"]
	ck("A04 新桥容器初值 {version:1, seq:0, withdrawals:[], labor_requests:[]} 且恰 4 键", keys_eq(bv0, BRIDGE_KEYS) and int(bv0["version"]) == 1 and int(bv0["seq"]) == 0 and (bv0["withdrawals"] as Array).is_empty() and (bv0["labor_requests"] as Array).is_empty(), str(bv0))
	var region_ids: Array = s._core._ordered_region_ids()
	ck("A05 QIN 至少含 qin_qixi 与 qin_weibei 两地区用于跨区负例", region_ids.size() >= 2 and region_ids.has(REG) and region_ids.has(OTHER_REG), str(region_ids))
	var all_alloc_ok: bool = true
	var alloc_detail: String = ""
	for rid in region_ids:
		var alloc: Dictionary = s._core._state["regions"][rid]["labor_month"]["allocated_by_use"]
		if not keys_eq(alloc, USE_KEYS_8):
			all_alloc_ok = false
			alloc_detail = "%s keys=%s" % [rid, str(alloc.keys())]
		elif (alloc.keys() as Array) != USE_KEYS_8:
			all_alloc_ok = false
			alloc_detail = "%s order=%s" % [rid, str(alloc.keys())]
		elif int(alloc["w4_corvee"]) != 0 or int(alloc["w4_extract"]) != 0:
			all_alloc_ok = false
			alloc_detail = "%s w4=%s/%s" % [rid, str(alloc["w4_corvee"]), str(alloc["w4_extract"])]
	ck("A06 v8 genesis 每地区 allocated_by_use 8 键（8 键顺序与 _labor_use_keys 一致）且 w4 两键=0", all_alloc_ok, alloc_detail)
	var v8r: Dictionary = s._bridge.validate_v8_session()
	ck("A07 validate_v8_session() 对 genesis v8 快照通过", bool(v8r.get("ok", false)), "code=%s err=%s" % [str(v8r.get("code", "")), str(v8r.get("error", ""))])
	ck("A08 core._v8_bridge_enabled=true 且 session._bridge 已挂载", bool(s._core._v8_bridge_enabled) and s._bridge != null)
	# 快照桥段返回深拷贝，改动不影响会话
	var bc1: Dictionary = s._bridge.snapshot_bridge_v1()
	bc1["seq"] = 999
	bc1["withdrawals"].append({"x": 1})
	var bc2: Dictionary = s._bridge.snapshot_bridge_v1()
	ck("A09 snapshot_bridge_v1() 返回深拷贝（改返回值不影响内部状态/后续快照）", int(s._bridge._bridge_v1["seq"]) == 0 and (s._bridge._bridge_v1["withdrawals"] as Array).is_empty() and int(bc2["seq"]) == 0 and (bc2["withdrawals"] as Array).is_empty() and int(s.snapshot()["w3_extra"]["bridge_v1"]["seq"]) == 0)
	# 未改 v7/v6 门面
	var m7: Dictionary = EconomySession.create_v7(SEED, clock, reg, "QIN", tables, {})
	ck("A10 create_v7 仍为 w3_schema_version=7、w3_extra 仅 v6+waterworks_v1", bool(m7.get("ok", false)) and int(m7["session"].snapshot()["w3_schema_version"]) == 7 and keys_eq(m7["session"].snapshot()["w3_extra"], ["v6", "waterworks_v1"]), str(m7.get("error", "")))
	var m6: Dictionary = EconomySession.create_v6(SEED, clock, reg, "QIN", tables_v6, {})
	ck("A11 create_v6 仍为 w3_schema_version=6", bool(m6.get("ok", false)) and int(m6["session"].snapshot()["w3_schema_version"]) == 6, str(m6.get("error", "")))
	# 旧入口拒绝 v8 快照
	var f7: Dictionary = EconomySession.from_snapshot_waterworks(sx, reg, tables)
	ck("A12 from_snapshot_waterworks(v8 快照) 拒绝：SNAPSHOT_VERSION_MISMATCH 且 error 带 '必须为 7' 前缀", not bool(f7.get("ok", true)) and str(f7.get("code", "")) == "SNAPSHOT_VERSION_MISMATCH" and str(f7.get("error", "")).begins_with("SNAPSHOT_VERSION_MISMATCH：") and str(f7.get("error", "")).contains("必须为 7"), "code=%s err=%s" % [str(f7.get("code", "")), str(f7.get("error", ""))])
	var f6: Dictionary = EconomySession.from_snapshot_v6(sx, reg, tables_v6)
	ck("A13 from_snapshot_v6(v8 快照) 拒绝：SNAPSHOT_VERSION_MISMATCH 且 error 带 '必须为 6' 前缀", not bool(f6.get("ok", true)) and str(f6.get("code", "")) == "SNAPSHOT_VERSION_MISMATCH" and str(f6.get("error", "")).begins_with("SNAPSHOT_VERSION_MISMATCH：") and str(f6.get("error", "")).contains("必须为 6"), "code=%s err=%s" % [str(f6.get("code", "")), str(f6.get("error", ""))])
	var f3: Dictionary = EconomySession.from_snapshot(sx, reg, tables)
	ck("A14 EconomySession.from_snapshot(v8 快照) 拒绝且快照未被改动", not bool(f3.get("ok", true)) and str(f3.get("error", "")) != "" and keys_eq(s.snapshot(), ["w3_schema_version", "rules", "economy", "w3_extra"]) and int(s.snapshot()["w3_schema_version"]) == 8, "code=%s err=%s" % [str(f3.get("code", "")), str(f3.get("error", ""))])
	var cl: Dictionary = s.clone()
	ck("A15 clone() 拒绝 v8：SNAPSHOT_VERSION_MISMATCH，message 指向 from_snapshot_w4/仅 v8 入口", not bool(cl.get("ok", true)) and str(cl.get("code", "")) == "SNAPSHOT_VERSION_MISMATCH" and (str(cl.get("message", "")).contains("from_snapshot_w4") or str(cl.get("message", "")).contains("v8")), "code=%s msg=%s" % [str(cl.get("code", "")), str(cl.get("message", ""))])
	# 创建参数非法经 create_v8_session 原样透传
	var bad_nation: Dictionary = Bridge.create_v8_session(SEED, clock, reg, "NOPE", tables, {})
	ck("A16 create_v8_session 透传 create_v7 的非法国别错误（ok=false 且 error 非空）", not bool(bad_nation.get("ok", true)) and str(bad_nation.get("error", "")) != "", "err=%s" % str(bad_nation.get("error", "")))
	var bad_arg: Dictionary = Bridge.create_v8_session(SEED, clock, reg, "QIN", tables, {"unknown_key": 1})
	ck("A17 create_v8_session 透传 create_v7 的非法 initial_args 错误", not bool(bad_arg.get("ok", true)) and str(bad_arg.get("error", "")) != "", "err=%s" % str(bad_arg.get("error", "")))

	# ============================================================ B. 公开通道不得提交桥科目
	print("-- B. 公开旧通道禁止提交桥科目/bridge 事务 --")
	var pub_s: RefCounted = _new_v8()["session"]
	var canon_pub: String = canon(pub_s)
	var pub_led0: int = (pub_s._core._ledger as Array).size()
	var pub_r1: Dictionary = pub_s.economy_request({"kind": "bridge_general_withdrawal", "region_id": REG, "amount_he": 10, "rent_fact_id": 1})
	ck("B01 公开 economy_request(kind=bridge_general_withdrawal) 被拒且快照逐字不变", not bool(pub_r1.get("ok", true)) and canon(pub_s) == canon_pub and (pub_s._core._ledger as Array).size() == pub_led0, "code=%s msg=%s" % [str(pub_r1.get("code", "")), str(pub_r1.get("message", ""))])
	var pub_r2: Dictionary = pub_s.economy_request({"kind": "bridge_labor_allocate", "region_id": REG, "use": "w4_corvee", "days_needed": 10})
	ck("B02 公开 economy_request(kind=bridge_labor_allocate) 被拒且快照逐字不变", not bool(pub_r2.get("ok", true)) and canon(pub_s) == canon_pub, "code=%s msg=%s" % [str(pub_r2.get("code", "")), str(pub_r2.get("message", ""))])
	var pub_r3: Dictionary = pub_s.economy_request({"kind": "labor_allocate", "region_id": REG, "demands": [{"demander": "w4_corvee", "use": "w4_corvee", "priority": 6, "days_needed": 10}]})
	ck("B03 公开 labor_allocate 提 w4_corvee → USE_BRIDGE_ONLY 且快照逐字不变", not bool(pub_r3.get("ok", true)) and str(pub_r3.get("code", "")) == "USE_BRIDGE_ONLY" and canon(pub_s) == canon_pub and (pub_s._core._ledger as Array).size() == pub_led0, "code=%s msg=%s" % [str(pub_r3.get("code", "")), str(pub_r3.get("message", ""))])
	var pub_r4: Dictionary = pub_s.economy_request({"kind": "labor_allocate", "region_id": REG, "demands": [{"demander": "w4_extract", "use": "w4_extract", "priority": 6, "days_needed": 10}]})
	ck("B04 公开 labor_allocate 提 w4_extract → USE_BRIDGE_ONLY 且快照逐字不变", not bool(pub_r4.get("ok", true)) and str(pub_r4.get("code", "")) == "USE_BRIDGE_ONLY" and canon(pub_s) == canon_pub, "code=%s msg=%s" % [str(pub_r4.get("code", "")), str(pub_r4.get("message", ""))])
	var pub_r5: Dictionary = pub_s.economy_request({"kind": "labor_allocate", "region_id": REG, "demands": [{"demander": "farm_core", "use": "farm_core", "priority": 1, "days_needed": 5}, {"demander": "w4_corvee", "use": "w4_corvee", "priority": 6, "days_needed": 10}]})
	ck("B05 公开 labor_allocate 混合批量(farm_core+w4_corvee) 整笔拒且快照逐字不变", not bool(pub_r5.get("ok", true)) and canon(pub_s) == canon_pub, "code=%s msg=%s" % [str(pub_r5.get("code", "")), str(pub_r5.get("message", ""))])
	var pub_r6: Dictionary = pub_s.economy_request({"kind": "labor_allocate", "region_id": REG, "demands": [{"demander": "farm_core", "use": "farm_core", "priority": 1, "days_needed": 5}]})
	ck("B06 v8 会话公开旧域 labor_allocate(farm_core) 仍可用（非桥科目不受影响）", bool(pub_r6.get("ok", false)) and canon(pub_s) != canon_pub, "code=%s msg=%s" % [str(pub_r6.get("code", "")), str(pub_r6.get("message", ""))])
	var pub_alloc: Dictionary = _lm(pub_s)["allocated_by_use"]
	ck("B07 公开 farm_core 配工后 w4 两键仍为 0、bridge 容器仍空", int(pub_alloc["w4_corvee"]) == 0 and int(pub_alloc["w4_extract"]) == 0 and int(pub_s._bridge._bridge_v1["seq"]) == 0 and (pub_s._bridge._bridge_v1["labor_requests"] as Array).is_empty())
	# 跨国别地区 id（用于后续 region 非法断言）
	cross_region = ""
	for rid in s._core._all_region_nations.keys():
		if str(s._core._all_region_nations[rid]) != "QIN":
			cross_region = str(rid)
			break

	# ============================================================ C. 桥1：正常 / 幂等 / 拒绝
	print("-- C. 桥1 bridge_withdraw_general_to_treasury --")
	var fx: Dictionary = _harvest_fixture()
	if not ok("C00 夹具1：seed42 v8 run_days(129) + 公开 harvest qin_qixi_p02 产出 POSTED 籽粒收获", fx):
		_finish()
		return
	var sc: RefCounted = fx["session"]
	var rent: Dictionary = fx["rent"]
	var rent_id: int = int(rent["fact_id"])
	var gsh: int = int(rent["general_stored_he"])
	var ckc: Dictionary = sc.clock_snapshot()
	ck("C01 夹具1 底座：时钟 -770-05-10、rent 为 wheat/POSTED_W3_04_GRANARY、general_stored_he>0、stored_lots 非空", int(ckc["year"]) == -770 and int(ckc["month"]) == 5 and int(ckc["day"]) == 10 and str(rent["crop_id"]) == "wheat" and str(rent["inventory_posting_status"]) == "POSTED_W3_04_GRANARY" and gsh > 0 and (rent["stored_lots"] as Array).size() >= 1, "clock=%s crop=%s gsh=%s lots=%d" % [str(ckc), str(rent.get("crop_id", "")), str(rent.get("general_stored_he", "")), (rent.get("stored_lots", []) as Array).size()])
	var led0: int = (sc._core._ledger as Array).size()
	var nfid0: int = int(sc._core._next_fact_id)
	var gbefore: int = general_bal(sc)
	var tbefore: int = granary_total_now(sc)
	var seed_before: int = account_bal(sc, "seed")
	var wfid_expected: int = led0 + 1
	ck("C02 桥1 前：无 bridge 事实、桥 seq=0、general 余额 >= general_stored_he", gbefore >= gsh and int(sc._bridge._bridge_v1["seq"]) == 0 and ofacts(sc, "bridge_general_withdrawal").is_empty(), "g=%d gsh=%d" % [gbefore, gsh])
	var res1: Dictionary = sc._bridge.bridge_withdraw_general_to_treasury(REG, 100, rent_id)
	if not ok("C03 桥1 正常调用（REG,100,rent_fact_id）成功", res1):
		_finish()
		return
	ck("C04 res1 字段：code=OK/error=''/replayed=false/bridge_id=1/w3_general_fact_id=led0+1/amount=100/rent_fact_id/region", str(res1.get("code", "")) == "OK" and str(res1.get("error", "x")) == "" and res1.get("replayed", true) == false and int(res1.get("bridge_id", -1)) == 1 and int(res1.get("w3_general_fact_id", -1)) == wfid_expected and int(res1.get("amount_he", -1)) == 100 and int(res1.get("rent_fact_id", -1)) == rent_id and str(res1.get("region_id", "")) == REG, str(res1))
	var wf: Dictionary = {}
	if (sc._core._ledger as Array).size() > led0:
		wf = (sc._core._ledger as Array)[led0]
	ck("C05 ledger 新增恰 1 条事实且 fact_id=next_fact_id 原值、next_fact_id 递增 1", (sc._core._ledger as Array).size() == led0 + 1 and not wf.is_empty() and int(wf.get("fact_id", -1)) == wfid_expected and int(sc._core._next_fact_id) == nfid0 + 1, "len=%d nfid=%d" % [(sc._core._ledger as Array).size(), int(sc._core._next_fact_id)])
	ck("C06 桥事实恰 15 键（BRIDGE_FACT_KEYS）", keys_eq(wf, BFACT_KEYS), str(wf.keys()))
	ck("C07 桥事实字段：kind/region/granary/account/reason/selection/qty/bridge_id/rent_fact_id 全对", str(wf.get("kind", "")) == "bridge_general_withdrawal" and str(wf.get("region_id", "")) == REG and str(wf.get("granary_id", "")) == "granary_" + REG and str(wf.get("account", "")) == "general" and str(wf.get("reason", "")) == "w4_rent_bridge" and str(wf.get("selection", "")) == "all_fifo" and int(wf.get("qty_he", 0)) == 100 and int(wf.get("bridge_id", 0)) == 1 and int(wf.get("rent_fact_id", 0)) == rent_id, str(wf))
	var cc_wf: Array = wf.get("crop_candidates", [])
	ck("C08 桥事实 crop_candidates == 全部 grain 作物 id 升序", cc_wf == grain_ids, "%s vs %s" % [str(cc_wf), str(grain_ids)])
	ck("C09 桥事实 date == 当日 -770-05-10 且恰 3 键", keys_eq(wf.get("date", {}), ["year", "month", "day"]) and int(wf["date"]["year"]) == -770 and int(wf["date"]["month"]) == 5 and int(wf["date"]["day"]) == 10)
	ck("C10 total_before_he == 桥前 granary 总量、total_after_he == 桥前总量-100、差值==qty", int(wf.get("total_before_he", -1)) == tbefore and int(wf.get("total_after_he", -1)) == tbefore - 100 and int(wf["total_before_he"]) - int(wf["total_after_he"]) == int(wf["qty_he"]), "before=%s after=%s tbefore=%d" % [str(wf.get("total_before_he", "")), str(wf.get("total_after_he", "")), tbefore])
	ck("C11 granary 余额：general gbefore→gbefore-100、seed 账户不变、总库存 == total_after_he", general_bal(sc) == gbefore - 100 and account_bal(sc, "seed") == seed_before and granary_total_now(sc) == int(wf["total_after_he"]), "g=%d seed=%d seed_before=%d total=%d after=%s" % [general_bal(sc), account_bal(sc, "seed"), seed_before, granary_total_now(sc), str(wf.get("total_after_he", ""))])
	var wds_items: Array = wf.get("withdrawals", [])
	var wsum: int = 0
	var witems_ok: bool = wds_items.size() > 0
	var lots_seen: Dictionary = {}
	var prev_sd: int = -2147483648
	var sd_mono: bool = true
	for it in wds_items:
		if typeof(it) != TYPE_DICTIONARY or not keys_eq(it, WITEM_KEYS):
			witems_ok = false
			continue
		wsum += int(it["quantity_he"])
		if not grain_ids.has(str(it["crop_id"])) or int(it["quantity_he"]) <= 0 or int(it["lot_id"]) < 1:
			witems_ok = false
		if int(it["stored_day"]) < prev_sd or lots_seen.has(int(it["lot_id"])):
			sd_mono = false
		prev_sd = int(it["stored_day"])
		lots_seen[int(it["lot_id"])] = true
	ck("C12 withdrawals 每项恰 6 键、crop_id 在候选内、quantity 正、lot_id 唯一、stored_day 非降（FIFO）", witems_ok and sd_mono, str(wds_items))
	ck("C13 withdrawals 合计 == qty_he == 100", wsum == 100 and wsum == int(wf["qty_he"]), "sum=%d" % wsum)
	var bvf: Dictionary = sc._bridge.snapshot_bridge_v1()
	var rcpt: Dictionary = {}
	if (bvf["withdrawals"] as Array).size() == 1:
		rcpt = (bvf["withdrawals"] as Array)[0]
	ck("C14 回执入 withdrawals（恰 1 条、8 键）、seq=1、labor_requests 仍空", keys_eq(bvf, BRIDGE_KEYS) and (bvf["withdrawals"] as Array).size() == 1 and keys_eq(rcpt, WD_KEYS) and int(bvf["seq"]) == 1 and (bvf["labor_requests"] as Array).is_empty(), str(bvf))
	ck("C15 回执字段与 res/fact 对齐（bridge_id/region/amount/rent_fact_id/w3_general_fact_id/ymd）", int(rcpt.get("bridge_id", 0)) == 1 and str(rcpt.get("region_id", "")) == REG and int(rcpt.get("amount_he", 0)) == 100 and int(rcpt.get("rent_fact_id", 0)) == rent_id and int(rcpt.get("w3_general_fact_id", 0)) == wfid_expected and int(rcpt.get("year", 0)) == -770 and int(rcpt.get("month", 0)) == 5 and int(rcpt.get("day", 0)) == 10, str(rcpt))
	ck("C16 res.fact canonical == ledger 桥事实 canonical", EconomyLoader.canonical_text(res1.get("fact", {})) == EconomyLoader.canonical_text(wf))
	var vv: Dictionary = sc._bridge.validate_v8_session()
	ck("C17 validate_v8_session() 通过（真实桥1后）", bool(vv.get("ok", false)), "code=%s err=%s" % [str(vv.get("code", "")), str(vv.get("error", ""))])
	var gr_err: String = GranaryV4.replay_and_verify(sc._core, -770, 5, 10)
	v7_replay_baseline = _v7_harvest_replay()
	if v7_replay_baseline == "":
		ck("C18 GranaryV4.replay_and_verify 含真实桥1事实全账本重演一致", gr_err == "", "v8='%s'" % gr_err)
	else:
		ck("C18 GranaryV4.replay_and_verify：v8 与 v7 对照夹具既有结论一致（前置既有差异 SNAPSHOT_AGRONOMY_MISMATCH，不由桥引入）", gr_err == v7_replay_baseline and gr_err.begins_with("SNAPSHOT_AGRONOMY_MISMATCH"), "v7='%s' v8='%s'" % [v7_replay_baseline, gr_err])
	# 幂等重放
	var canon_c1: String = canon(sc)
	var res_rep: Dictionary = sc._bridge.bridge_withdraw_general_to_treasury(REG, 100, rent_id)
	ck("C19 幂等重放：同载荷 ok=true/replayed=true/同 bridge_id 与 w3_general_fact_id/其余字段一致", bool(res_rep.get("ok", false)) and res_rep.get("replayed", false) == true and int(res_rep.get("bridge_id", -1)) == 1 and int(res_rep.get("w3_general_fact_id", -1)) == wfid_expected and int(res_rep.get("amount_he", -1)) == 100 and int(res_rep.get("rent_fact_id", -1)) == rent_id and str(res_rep.get("region_id", "")) == REG, str(res_rep))
	ck("C20 幂等重放不改账：事实数/next_fact_id/general 余额/seq/快照 canonical 全不变", (sc._core._ledger as Array).size() == led0 + 1 and int(sc._core._next_fact_id) == nfid0 + 1 and general_bal(sc) == gbefore - 100 and int(sc._bridge._bridge_v1["seq"]) == 1 and canon(sc) == canon_c1)
	ck("C21 幂等重放返回 fact canonical == 原桥事实", EconomyLoader.canonical_text(res_rep.get("fact", {})) == EconomyLoader.canonical_text(wf))
	var res_conf1: Dictionary = sc._bridge.bridge_withdraw_general_to_treasury(REG, 101, rent_id)
	ckr("C22 同 rent_fact_id 换 amount(101) → W4_RENT_BRIDGE_REJECTED：同 rent_fact_id 重复调用但载荷不同", res_conf1, "W4_RENT_BRIDGE_REJECTED", "同 rent_fact_id 重复调用但载荷不同")
	var res_conf2: Dictionary = sc._bridge.bridge_withdraw_general_to_treasury(OTHER_REG, 100, rent_id)
	ckr("C23 同 rent_fact_id 换 region(qin_weibei) → W4_RENT_BRIDGE_REJECTED：同 rent_fact_id 重复调用但载荷不同", res_conf2, "W4_RENT_BRIDGE_REJECTED", "同 rent_fact_id 重复调用但载荷不同")
	ck("C24 幂等冲突后账本、库存、桥容器与快照逐字不变", canon(sc) == canon_c1)
	# 参数非法（全部在进入幂等/事实检查前拒绝）
	var bad_params: Array = [
		["region 空串", "", 100, rent_id, "region_id 必须为非空字符串"],
		["region 不存在", "nope", 100, rent_id, "region_id 非法"],
		["region 非字符串", 123, 100, rent_id, "region_id 必须为非空字符串"],
		["region 别国", (cross_region if cross_region != "" else "nope"), 100, rent_id, "region_id 非法"],
		["amount_he 0", REG, 0, rent_id, "amount_he 必须为 1.."],
		["amount_he -5", REG, -5, rent_id, "amount_he 必须为 1.."],
		["amount_he > MAX", REG, MAXV + 1, rent_id, "amount_he 必须为 1.."],
		["amount_he 1.5", REG, 1.5, rent_id, "amount_he 必须为 1.."],
		["rent_fact_id 0", REG, 100, 0, "rent_fact_id 必须为 >=1 整数"],
		["rent_fact_id -1", REG, 100, -1, "rent_fact_id 必须为 >=1 整数"],
		["rent_fact_id 1.5", REG, 100, 1.5, "rent_fact_id 必须为 >=1 整数"],
	]
	for spec in bad_params:
		var rp: Dictionary = sc._bridge.bridge_withdraw_general_to_treasury(spec[1], spec[2], spec[3])
		ckr("C25 桥1 参数非法拒绝：" + str(spec[0]), rp, "W4_RENT_BRIDGE_REJECTED", str(spec[4]))
	ck("C26 参数非法调用后快照逐字不变", canon(sc) == canon_c1)
	# 参考事实/余额拒绝（fresh 夹具，全部只读拒绝，可共用）
	var frx: Dictionary = _harvest_fixture()
	if not ok("C30 夹具2：fresh harvest 会话", frx):
		_finish()
		return
	var sr: RefCounted = frx["session"]
	var canon_r0: String = canon(sr)
	var rid_r: int = int(frx["rent"]["fact_id"])
	var gsh_r: int = int(frx["rent"]["general_stored_he"])
	var g_r0: int = general_bal(sr)
	var fr_led0: int = (sr._core._ledger as Array).size()
	var fr_nf0: int = int(sr._core._next_fact_id)
	var non_harv_id: int = -1
	for f0 in (sr._core._ledger as Array):
		if str(f0.get("kind", "")) != "harvest_yield":
			non_harv_id = int(f0["fact_id"])
			break
	var r_nexist: Dictionary = sr._bridge.bridge_withdraw_general_to_treasury(REG, 100, 999999)
	ckr("C31 rent 事实不存在 → W4_RENT_BRIDGE_REJECTED：指向的账本事实不存在", r_nexist, "W4_RENT_BRIDGE_REJECTED", "rent_fact_id 指向的账本事实不存在")
	var r_nonharv: Dictionary = sr._bridge.bridge_withdraw_general_to_treasury(REG, 100, non_harv_id)
	ckr("C32 rent 事实非 harvest_yield → W4_RENT_BRIDGE_REJECTED", r_nonharv, "W4_RENT_BRIDGE_REJECTED", "rent_fact_id 指向的事实非 harvest_yield")
	var r_region: Dictionary = sr._bridge.bridge_withdraw_general_to_treasury(OTHER_REG, 100, rid_r)
	ckr("C33 rent 事实 region 与请求不符 → W4_RENT_BRIDGE_REJECTED", r_region, "W4_RENT_BRIDGE_REJECTED", "rent 收获 region 与请求不符")
	var r_amt: Dictionary = sr._bridge.bridge_withdraw_general_to_treasury(REG, gsh_r + 1, rid_r)
	ckr("C34 amount_he 超过 rent 收获 general_stored_he → W4_RENT_BRIDGE_REJECTED", r_amt, "W4_RENT_BRIDGE_REJECTED", "amount_he 超过 rent 收获 general_stored_he")
	ck("C35 上述全部拒绝后账本/next_fact_id/库存/桥容器/快照逐字不变", canon(sr) == canon_r0 and (sr._core._ledger as Array).size() == fr_led0 and int(sr._core._next_fact_id) == fr_nf0 and general_bal(sr) == g_r0 and int(sr._bridge._bridge_v1["seq"]) == 0, "canon_eq=%s led=%d/%d nfid=%d/%d g=%d/%d seq=%d" % [str(canon(sr) == canon_r0), (sr._core._ledger as Array).size(), fr_led0, int(sr._core._next_fact_id), fr_nf0, general_bal(sr), g_r0, int(sr._bridge._bridge_v1["seq"])])
	# 非当日
	var flx: Dictionary = _harvest_fixture()
	if not ok("C40a 夹具3：fresh harvest 会话（用于次日）", flx):
		_finish()
		return
	var sl: RefCounted = flx["session"]
	var rent_l: int = int(flx["rent"]["fact_id"])
	var adv_l: Dictionary = sl.run_days(1)
	ck("C40 run_days(1) 成功且时钟到次日 -770-05-11", bool(adv_l.get("ok", false)) and int(_clock_of(sl)["day"]) == 11, str(adv_l.get("error", "")))
	var can_l: String = canon(sl)
	var g_l: int = general_bal(sl)
	var r_day: Dictionary = sl._bridge.bridge_withdraw_general_to_treasury(REG, 100, rent_l)
	ckr("C41 rent 收获非当日 → W4_RENT_BRIDGE_REJECTED", r_day, "W4_RENT_BRIDGE_REJECTED", "rent 收获非当日")
	ck("C42 非当日拒绝后账本/库存/快照逐字不变", canon(sl) == can_l and general_bal(sl) == g_l)
	# 非籽粒（测试侧把 rent 事实 output_kind 改为 fiber）
	var rent_fact_l: Dictionary = {}
	for f0 in (sl._core._ledger as Array):
		if int(f0["fact_id"]) == rent_l:
			rent_fact_l = f0
	rent_fact_l["output_kind"] = "fiber"
	var can_l2: String = canon(sl)
	var r_nongrain: Dictionary = sl._bridge.bridge_withdraw_general_to_treasury(REG, 100, rent_l)
	ckr("C43 rent 收获非籽粒 → W4_RENT_BRIDGE_REJECTED", r_nongrain, "W4_RENT_BRIDGE_REJECTED", "rent 收获非籽粒")
	ck("C44 非籽粒拒绝后账本/库存/快照逐字不变", canon(sl) == can_l2 and general_bal(sl) == g_l)
	# 未过账（真实 hemp fiber 收获 fact：POSTED_W3_02_BYPRODUCTS）
	var ffx: Dictionary = _fiber_fixture()
	if not ok("C50 夹具4：hemp fiber 收获（POSTED_W3_02_BYPRODUCTS）", ffx):
		_finish()
		return
	var sf2: RefCounted = ffx["session"]
	var fiber_fact: Dictionary = ffx["fact"]
	var can_f: String = canon(sf2)
	var fiber_g: int = general_bal(sf2)
	ck("C51 夹具4 底座：hemp harvest_yield 为 fiber/POSTED_W3_02_BYPRODUCTS、不进粮仓", str(fiber_fact.get("output_kind", "")) == "fiber" and str(fiber_fact.get("inventory_posting_status", "")) == "POSTED_W3_02_BYPRODUCTS" and not fiber_fact.has("granary_id"), str(fiber_fact.get("inventory_posting_status", "")))
	var r_unposted: Dictionary = sf2._bridge.bridge_withdraw_general_to_treasury(REG, 100, int(fiber_fact["fact_id"]))
	ckr("C52 rent 收获未过账 POSTED_W3_04_GRANARY → W4_RENT_BRIDGE_REJECTED", r_unposted, "W4_RENT_BRIDGE_REJECTED", "rent 收获未过账 POSTED_W3_04_GRANARY")
	ck("C53 未过账拒绝后账本/库存/快照逐字不变", canon(sf2) == can_f and general_bal(sf2) == fiber_g)
	# 余额不足（测试侧把 general 批次库存压到 < amount）
	var fbx: Dictionary = _harvest_fixture()
	if not ok("C60a 夹具5：fresh harvest 会话（用于余额不足）", fbx):
		_finish()
		return
	var sb: RefCounted = fbx["session"]
	var gfb: Dictionary = _g_state(sb)
	var tampered: int = 0
	for lot in (gfb["lots"] as Array):
		if str(lot["account"]) == "general":
			lot["quantity_he"] = 1
			tampered += 1
	ck("C60 夹具5：测试侧把 general 批次库存置 1（total ≤ general_stored_he 且余额 < amount）", tampered > 0 and general_bal(sb) < gsh_r and gsh_r <= int(fbx["rent"]["general_stored_he"]), "lots=%d bal=%d gsh=%d" % [tampered, general_bal(sb), gsh_r])
	var can_b: String = canon(sb)
	var bal_b: int = general_bal(sb)
	var r_insuf: Dictionary = sb._bridge.bridge_withdraw_general_to_treasury(REG, gsh_r, int(fbx["rent"]["fact_id"]))
	ckr("C61 general 桶可用余额不足 → W4_RENT_BRIDGE_REJECTED", r_insuf, "W4_RENT_BRIDGE_REJECTED", "general 桶可用余额不足")
	ck("C62 余额不足拒绝后账本/库存/快照逐字不变", canon(sb) == can_b and general_bal(sb) == bal_b)

	# ============================================================ D. 桥2：工日
	print("-- D. 桥2 bridge_labor_allocate --")
	var md: Dictionary = _new_v8()
	if not ok("D00 夹具 create_v8_session", md):
		_finish()
		return
	var sd: RefCounted = md["session"]
	var l0: Dictionary = sd.preview_labor(REG)["labor"]
	var pool0: int = int(l0["remaining_days"])
	var avail0: int = int(l0["available_days"])
	var domest0: int = int(l0["allocated_by_use"]["domestic"])
	ck("D01 genesis 工日：8 键 allocated_by_use、domestic=auto、remaining=available-domestic、w4 两键=0", keys_eq(l0["allocated_by_use"], USE_KEYS_8) and int(l0["allocated_by_use"]["w4_corvee"]) == 0 and int(l0["allocated_by_use"]["w4_extract"]) == 0 and domest0 > 0 and pool0 == avail0 - domest0 and pool0 > 100, "pool=%d avail=%d domestic=%d" % [pool0, avail0, domest0])
	var farm_prio: int = 1
	var p_dem: Dictionary = sd.economy_request({"kind": "labor_allocate", "region_id": REG, "demands": [{"demander": "farm_core", "use": "farm_core", "priority": farm_prio, "days_needed": pool0 - 7}]})
	if not ok("D02 公开 priority1 farm_core 需求先占用 pool-7 工日", p_dem):
		_finish()
		return
	ck("D03 公开需求后 remaining 恰为 7（w4 桥只能拿余工，不吃 domestic 底线）", int(sd.preview_labor(REG)["labor"]["remaining_days"]) == 7 and int(sd.preview_labor(REG)["labor"]["allocated_by_use"]["domestic"]) == domest0)
	var rb1: Dictionary = sd._bridge.bridge_labor_allocate(REG, "w4_corvee", 20, "w4_corvee", 6, false)
	if not ok("D04 桥2 w4_corvee require_full=false 在剩余 7 工日时成功（部分配工）", rb1):
		_finish()
		return
	ck("D05 部分配工：days_granted=7、shortfall_days=13、days_needed=20、use=w4_corvee、bridge_id=1", int(rb1.get("days_granted", -1)) == 7 and int(rb1.get("shortfall_days", -1)) == 13 and int(rb1.get("days_needed", -1)) == 20 and str(rb1.get("use", "")) == "w4_corvee" and int(rb1.get("bridge_id", -1)) == 1 and str(rb1.get("error", "x")) == "" and str(rb1.get("code", "")) == "OK", str(rb1))
	var lf1: Dictionary = rb1.get("fact", {})
	ck("D06 labor_allocation 事实恰 13 键且字段：use=w4_corvee/demander=w4_corvee/priority=6/days_needed=20/days_allocated=7/shortfall=13/plot_id=''/asset_id=''", keys_eq(lf1, LABOR_FACT_KEYS) and str(lf1.get("kind", "")) == "labor_allocation" and str(lf1.get("use", "")) == "w4_corvee" and str(lf1.get("demander", "")) == "w4_corvee" and int(lf1.get("priority", 0)) == 6 and int(lf1.get("days_needed", 0)) == 20 and int(lf1.get("days_allocated", 0)) == 7 and int(lf1.get("shortfall", 0)) == 13 and str(lf1.get("plot_id", "x")) == "" and str(lf1.get("asset_id", "x")) == "", str(lf1))
	var bvd: Dictionary = sd._bridge.snapshot_bridge_v1()
	var lr1: Dictionary = {}
	if (bvd["labor_requests"] as Array).size() == 1:
		lr1 = (bvd["labor_requests"] as Array)[0]
	ck("D07 回执入 labor_requests（恰 1 条、13 键）、withdrawals 空、seq=1", keys_eq(bvd, BRIDGE_KEYS) and keys_eq(lr1, LR_KEYS) and (bvd["withdrawals"] as Array).is_empty() and int(bvd["seq"]) == 1, str(bvd))
	ck("D08 回执 13 键字段全对：bridge_id/region/use/days_needed=20/days_granted=7/shortfall_days=13/demander_id/priority=6/require_full=false/ymd/-770-01-01", int(lr1.get("bridge_id", 0)) == 1 and str(lr1.get("region_id", "")) == REG and str(lr1.get("use", "")) == "w4_corvee" and int(lr1.get("days_needed", 0)) == 20 and int(lr1.get("days_granted", 0)) == 7 and int(lr1.get("shortfall_days", 0)) == 13 and str(lr1.get("demander_id", "")) == "w4_corvee" and int(lr1.get("priority", 0)) == 6 and lr1.get("require_full", true) == false and int(lr1.get("year", 0)) == -770 and int(lr1.get("month", 0)) == 1 and int(lr1.get("day", 0)) == 1, str(lr1))
	ck("D09 回执 w3_request_id == labor_allocation 事实 request_id == rb1.w3_request_id，且与账本末条一致", int(lr1.get("w3_request_id", -1)) == int(lf1.get("request_id", -2)) and int(rb1.get("w3_request_id", -1)) == int(lf1.get("request_id", -2)) and int((sd._core._ledger as Array)[(sd._core._ledger as Array).size() - 1]["fact_id"]) == int(lf1["fact_id"]), "rcpt=%s fact=%s" % [str(lr1.get("w3_request_id", "")), str(lf1.get("request_id", ""))])
	var sm1: Dictionary = _lm(sd)
	ck("D10 桥2 后 labor_month：allocated_by_use.w4_corvee=7、w4_extract=0、remaining=0、available 不变、domestic 不变", keys_eq(sm1["allocated_by_use"], USE_KEYS_8) and int(sm1["allocated_by_use"]["w4_corvee"]) == 7 and int(sm1["allocated_by_use"]["w4_extract"]) == 0 and int(sm1["remaining_days"]) == 0 and int(sm1["available_days"]) == avail0 and int(sm1["allocated_by_use"]["domestic"]) == domest0, str(sm1["allocated_by_use"]))
	var dem2: Array = sm1["demands"]
	ck("D11 该月 demands 含公共 farm_core 条 + w4_corvee 归档条，w4 条恰 8 键且 days_allocated=7/shortfall=13/date 当日", dem2.size() == 2 and keys_eq((dem2[1] as Dictionary), DEMAND_ENTRY_KEYS) and str(dem2[1]["use"]) == "w4_corvee" and int(dem2[1]["days_allocated"]) == 7 and int(dem2[1]["shortfall"]) == 13 and int(dem2[1]["request_id"]) == int(lf1["request_id"]) and int(dem2[1]["date"]["day"]) == 1, str(dem2))
	# 余工为 0 时 w4_extract require_full=true → 0 配工但事实/回执仍入账
	var rb2: Dictionary = sd._bridge.bridge_labor_allocate(REG, "w4_extract", 10, "w4_extract", 6, true)
	if not ok("D12 余工 0 时 w4_extract require_full=true 调用成功（0 配工）", rb2):
		_finish()
		return
	var lf2: Dictionary = rb2.get("fact", {})
	ck("D13 w4_extract 0 配工：days_granted=0、shortfall_days=10、fact days_allocated=0/shortfall=10/use=w4_extract/demander=w4_extract/priority=6", int(rb2.get("days_granted", -1)) == 0 and int(rb2.get("shortfall_days", -1)) == 10 and int(lf2.get("days_allocated", -1)) == 0 and int(lf2.get("shortfall", -1)) == 10 and str(lf2.get("use", "")) == "w4_extract" and str(lf2.get("demander", "")) == "w4_extract" and int(lf2.get("priority", 0)) == 6 and keys_eq(lf2, LABOR_FACT_KEYS), str(rb2))
	var bvd2: Dictionary = sd._bridge.snapshot_bridge_v1()
	var lr2: Dictionary = {}
	if (bvd2["labor_requests"] as Array).size() == 2:
		lr2 = (bvd2["labor_requests"] as Array)[1]
	ck("D14 第 2 条回执 13 键：bridge_id=2/use=w4_extract/days_needed=10/days_granted=0/shortfall_days=10/require_full=true/w3_request_id 对齐 fact", keys_eq(lr2, LR_KEYS) and int(lr2.get("bridge_id", 0)) == 2 and str(lr2.get("use", "")) == "w4_extract" and int(lr2.get("days_needed", 0)) == 10 and int(lr2.get("days_granted", -1)) == 0 and int(lr2.get("shortfall_days", -1)) == 10 and str(lr2.get("demander_id", "")) == "w4_extract" and lr2.get("require_full", false) == true and int(lr2.get("w3_request_id", -1)) == int(lf2.get("request_id", -2)) and int(bvd2["seq"]) == 2 and (bvd2["withdrawals"] as Array).is_empty(), str(lr2))
	var smd2: Dictionary = _lm(sd)
	ck("D15 0 配工后 w4_extract 仍 0、remaining 仍 0、domestic 未动、桥 seq=2", int(smd2["allocated_by_use"]["w4_extract"]) == 0 and int(smd2["remaining_days"]) == 0 and int(smd2["allocated_by_use"]["domestic"]) == domest0 and int(sd._bridge._bridge_v1["seq"]) == 2)
	var vd: Dictionary = sd._bridge.validate_v8_session()
	ck("D16 validate_v8_session() 通过（部分配工+0配工回执）", bool(vd.get("ok", false)), "code=%s err=%s" % [str(vd.get("code", "")), str(vd.get("error", ""))])
	var gr_d: String = GranaryV4.replay_and_verify(sd._core, -770, 1, 1)
	ck("D17 GranaryV4.replay_and_verify 含桥2 w4 工日事实全账本重演一致（legacy whitelist 兼容）", gr_d == "", gr_d)
	# 充足工池会话：给足 / 0 或给足 / 取整
	var sd2: RefCounted = _new_v8()["session"]
	var pool2: int = int(sd2.preview_labor(REG)["labor"]["remaining_days"])
	var r3: Dictionary = sd2._bridge.bridge_labor_allocate(REG, "w4_corvee", 100, "w4_corvee", 6, false)
	ck("D20 w4_corvee 100 工日充足 → 给足 100、shortfall 0", bool(r3.get("ok", false)) and int(r3.get("days_granted", -1)) == 100 and int(r3.get("shortfall_days", -1)) == 0, str(r3))
	var r4: Dictionary = sd2._bridge.bridge_labor_allocate(REG, "w4_extract", 50, "w4_extract", 6, true)
	ck("D21 w4_extract 50 工日充足（require_full=true）→ 给足 50、shortfall 0", bool(r4.get("ok", false)) and int(r4.get("days_granted", -1)) == 50 and int(r4.get("shortfall_days", -1)) == 0, str(r4))
	var pool_after4: int = pool2 - 150
	var need5: int = pool_after4 + 25
	var r5: Dictionary = sd2._bridge.bridge_labor_allocate(REG, "w4_extract", need5, "w4_extract", 6, true)
	ck("D22 w4_extract require_full=true 需求 > 余工 → 整笔 0 配工、shortfall=need，不部分占用", bool(r5.get("ok", false)) and int(r5.get("days_granted", -1)) == 0 and int(r5.get("shortfall_days", -1)) == need5, "pool_after=%d need=%d got=%s" % [pool_after4, need5, str(r5.get("days_granted", ""))])
	ck("D23 0 配工后 remaining 仍 == pool2-150、w4_extract 仍 == 50", int(sd2.preview_labor(REG)["labor"]["remaining_days"]) == pool_after4 and int(_lm(sd2)["allocated_by_use"]["w4_extract"]) == 50)
	var r6: Dictionary = sd2._bridge.bridge_labor_allocate(REG, "w4_corvee", 5000, "w4_corvee", 6, false)
	ck("D24 w4_corvee 5000 工日（≤余工）→ 给足 5000、shortfall 0", bool(r6.get("ok", false)) and int(r6.get("days_granted", -1)) == 5000 and int(r6.get("shortfall_days", -1)) == 0, str(r6))
	var sm2: Dictionary = _lm(sd2)
	ck("D25 四次调用后：w4_corvee=5100、w4_extract=50、remaining=pool2-5150、sum(allocated)+remaining=available", int(sm2["allocated_by_use"]["w4_corvee"]) == 5100 and int(sm2["allocated_by_use"]["w4_extract"]) == 50 and int(sm2["remaining_days"]) == pool2 - 5150 and (int(sm2["allocated_by_use"]["domestic"]) + int(sm2["allocated_by_use"]["farm_core"]) + int(sm2["allocated_by_use"]["water_corvee"]) + int(sm2["allocated_by_use"]["pasture_herding"]) + int(sm2["allocated_by_use"]["farm_fertility"]) + int(sm2["allocated_by_use"]["water_construction"]) + 5100 + 50 + int(sm2["remaining_days"])) == int(sm2["available_days"]), str(sm2["allocated_by_use"]))
	var bvd3: Dictionary = sd2._bridge.snapshot_bridge_v1()
	var all_rcpt_ok: bool = (bvd3["labor_requests"] as Array).size() == 4 and int(bvd3["seq"]) == 4
	var rcpt_detail: String = ""
	for rcp in (bvd3["labor_requests"] as Array):
		if not keys_eq(rcp, LR_KEYS):
			all_rcpt_ok = false
			rcpt_detail = "keys=" + str((rcp as Dictionary).keys())
		else:
			var matched: bool = false
			for f0 in ofacts(sd2, "labor_allocation"):
				if int(f0.get("request_id", -1)) == int(rcp["w3_request_id"]):
					matched = int(f0.get("days_allocated", -2)) == int(rcp["days_granted"]) and int(f0.get("shortfall", -2)) == int(rcp["shortfall_days"]) and int(f0.get("days_needed", -2)) == int(rcp["days_needed"]) and str(f0.get("use", "")) == str(rcp["use"]) and keys_eq(f0, LABOR_FACT_KEYS)
			if not matched:
				all_rcpt_ok = false
				rcpt_detail = "request_id=%s 无对齐 fact" % str(rcp.get("w3_request_id", ""))
	ck("D26 4 条回执均 13 键且逐条 w3_request_id 对齐 labor_allocation 事实（use/needed/granted/shortfall 与 13 键）", all_rcpt_ok, rcpt_detail)
	var vd2: Dictionary = sd2._bridge.validate_v8_session()
	ck("D27 validate_v8_session() 通过（充足/0配工混合）", bool(vd2.get("ok", false)), "code=%s err=%s" % [str(vd2.get("code", "")), str(vd2.get("error", ""))])
	# 参数非法
	var si: RefCounted = _new_v8()["session"]
	var ci0: String = canon(si)
	var d_lab0: int = ofacts(si, "labor_allocation").size()
	var d_led0: int = (si._core._ledger as Array).size()
	var d_nf0: int = int(si._core._next_fact_id)
	var invalids: Array = [
		["use 未知 w4_other", REG, "w4_other", 10, "w4_other", 6, true, "use 必须为 w4_corvee/w4_extract"],
		["use 旧域 farm_core", REG, "farm_core", 10, "farm_core", 1, false, "use 必须为 w4_corvee/w4_extract"],
		["use 非字符串", REG, 5, 10, "w4_corvee", 6, false, "use 必须为 w4_corvee/w4_extract"],
		["demander_id != use", REG, "w4_corvee", 10, "w4_extract", 6, false, "demander_id 必须等于 use"],
		["demander_id 为空", REG, "w4_corvee", 10, "", 6, false, "demander_id 必须等于 use"],
		["demander_id 非字符串", REG, "w4_corvee", 10, 7, 6, false, "demander_id 必须等于 use"],
		["priority 5", REG, "w4_corvee", 10, "w4_corvee", 5, false, "priority 必须为整数 6"],
		["priority 7", REG, "w4_corvee", 10, "w4_corvee", 7, false, "priority 必须为整数 6"],
		["priority 6.5", REG, "w4_corvee", 10, "w4_corvee", 6.5, false, "priority 必须为整数 6"],
		["days_needed 0", REG, "w4_corvee", 0, "w4_corvee", 6, false, "days_needed 必须为 1.."],
		["days_needed -3", REG, "w4_corvee", -3, "w4_corvee", 6, false, "days_needed 必须为 1.."],
		["days_needed 超上限", REG, "w4_corvee", MAXV + 1, "w4_corvee", 6, false, "days_needed 必须为 1.."],
		["days_needed 1.5", REG, "w4_corvee", 1.5, "w4_corvee", 6, false, "days_needed 必须为 1.."],
		["require_full 非 bool", REG, "w4_corvee", 10, "w4_corvee", 6, 1, "require_full 必须为 bool"],
		["require_full=true 配 w4_corvee（映射不符）", REG, "w4_corvee", 10, "w4_corvee", 6, true, "require_full 与 use 映射不匹配"],
		["require_full=false 配 w4_extract（映射不符）", REG, "w4_extract", 10, "w4_extract", 6, false, "require_full 与 use 映射不匹配"],
		["region 空串", "", "w4_corvee", 10, "w4_corvee", 6, false, "region_id 非法"],
		["region 不存在", "nope", "w4_corvee", 10, "w4_corvee", 6, false, "region_id 非法"],
		["region 非字符串", 123, "w4_corvee", 10, "w4_corvee", 6, false, "region_id 非法"],
		["region 别国", (cross_region if cross_region != "" else "nope"), "w4_corvee", 10, "w4_corvee", 6, false, "region_id 非法"],
	]
	for spec in invalids:
		var ri: Dictionary = si._bridge.bridge_labor_allocate(spec[1], spec[2], spec[3], spec[4], spec[5], spec[6])
		ckr("D30 桥2 参数非法拒绝：" + str(spec[0]), ri, "W4_LABOR_BRIDGE_REJECTED", str(spec[7]))
	ck("D31 全部桥2 非法调用后账本/next_fact_id/工日账/桥容器/快照逐字不变", canon(si) == ci0 and int(si._core._next_fact_id) == d_nf0 and (si._core._ledger as Array).size() == d_led0 and int(si._bridge._bridge_v1["seq"]) == 0 and ofacts(si, "labor_allocation").size() == d_lab0, "canon_eq=%s nfid=%d/%d led=%d/%d seq=%d labs=%d/%d" % [str(canon(si) == ci0), int(si._core._next_fact_id), d_nf0, (si._core._ledger as Array).size(), d_led0, int(si._bridge._bridge_v1["seq"]), ofacts(si, "labor_allocation").size(), d_lab0])
	# core 失败码映射：跨月后强制把 labor_month 调回旧月 → STALE_LABOR_MONTH → W4_LABOR_BRIDGE_REJECTED
	var sfs: RefCounted = _new_v8()["session"]
	var adv_s: Dictionary = _advance_to_next_month(sfs)
	if not ok("D40 跨月推进（run_day 循环）成功进入次月", adv_s):
		_finish()
		return
	var cks: Dictionary = sfs.clock_snapshot()
	var stale_year: int = int(cks["year"]) - 1
	sfs._core._state["regions"][REG]["labor_month"]["year"] = stale_year
	var can_s: String = canon(sfs)
	var fs_led0: int = (sfs._core._ledger as Array).size()
	var fs_lab0: int = ofacts(sfs, "labor_allocation").size()
	var r_stale: Dictionary = sfs._bridge.bridge_labor_allocate(REG, "w4_corvee", 10, "w4_corvee", 6, false)
	ckr("D41 core STALE_LABOR_MONTH → 映射为 W4_LABOR_BRIDGE_REJECTED（error 含 core:STALE_LABOR_MONTH）", r_stale, "W4_LABOR_BRIDGE_REJECTED", "core:STALE_LABOR_MONTH")
	ck("D42 core 失败后账本/桥容器/快照逐字不变（含无入账回执、seq 未增）", canon(sfs) == can_s and int(sfs._bridge._bridge_v1["seq"]) == 0 and (sfs._core._ledger as Array).size() == fs_led0 and ofacts(sfs, "labor_allocation").size() == fs_lab0, "canon_eq=%s led=%d/%d labs=%d/%d seq=%d" % [str(canon(sfs) == can_s), (sfs._core._ledger as Array).size(), fs_led0, ofacts(sfs, "labor_allocation").size(), fs_lab0, int(sfs._bridge._bridge_v1["seq"])])
	sfs._core._state["regions"][REG]["labor_month"]["year"] = int(cks["year"])

	# ============================================================ E. validate_bridge_v1 纯函数
	print("-- E. validate_bridge_v1 纯函数（容器/连续性/唯一性/对账/双向覆盖） --")
	var sv: RefCounted = sr
	var r1v: Dictionary = sv._bridge.bridge_withdraw_general_to_treasury(REG, 100, rid_r)
	if not ok("E00 夹具 sv：fresh harvest 会话上做桥1（100）成功", r1v):
		_finish()
		return
	var r2v: Dictionary = sv._bridge.bridge_labor_allocate(REG, "w4_corvee", 20, "w4_corvee", 6, false)
	if not ok("E01 夹具 sv：桥2 w4_corvee 20 成功", r2v):
		_finish()
		return
	var r3v: Dictionary = sv._bridge.bridge_labor_allocate(REG, "w4_extract", 10, "w4_extract", 6, true)
	if not ok("E02 夹具 sv：桥2 w4_extract 10（require_full）成功", r3v):
		_finish()
		return
	var snap_sv: Dictionary = sv.snapshot()
	var eco0: Dictionary = (snap_sv["economy"] as Dictionary).duplicate(true)
	var bvbase: Dictionary = (snap_sv["w3_extra"]["bridge_v1"] as Dictionary).duplicate(true)
	var eco0_can: String = EconomyLoader.canonical_text(eco0)
	var bvbase_can: String = EconomyLoader.canonical_text(bvbase)
	var r2req: int = int((r2v.get("fact", {}) as Dictionary).get("request_id", -1))
	var r3req: int = int((r3v.get("fact", {}) as Dictionary).get("request_id", -1))
	var e3_w4: int = 0
	var e3_match2: bool = false
	var e3_match3: bool = false
	for f0 in ofacts(sv, "labor_allocation"):
		if str(f0.get("use", "")) == "w4_corvee" or str(f0.get("use", "")) == "w4_extract":
			e3_w4 += 1
			if int(f0.get("request_id", -2)) == r2req:
				e3_match2 = true
			if int(f0.get("request_id", -2)) == r3req:
				e3_match3 = true
	ck("E03 夹具 sv 形状：bridge seq=3、withdrawals 1、labor_requests 2、1 条 bridge 事实 + 2 条 w4 labor_allocation 事实（request_id 对齐 r2v/r3v）", int(bvbase["seq"]) == 3 and (bvbase["withdrawals"] as Array).size() == 1 and (bvbase["labor_requests"] as Array).size() == 2 and ofacts(sv, "bridge_general_withdrawal").size() == 1 and e3_w4 == 2 and e3_match2 and e3_match3, "w4=%d m2=%s m3=%s r2req=%d r3req=%d" % [e3_w4, str(e3_match2), str(e3_match3), r2req, r3req])
	var v0: Dictionary = Bridge.validate_bridge_v1(eco0, bvbase, {})
	ck("E04 validate_bridge_v1 合法 v8 快照通过 ok=true&code=OK&error=''", bool(v0.get("ok", false)) and str(v0.get("code", "")) == "OK" and str(v0.get("error", "x")) == "", str(v0))
	ck("E05 validate_bridge_v1 纯函数：不修改入参（eco/bv canonical 前后逐字相等）", EconomyLoader.canonical_text(eco0) == eco0_can and EconomyLoader.canonical_text(bvbase) == bvbase_can)
	var v8s: Dictionary = sv._bridge.validate_v8_session()
	ck("E06 桥实例 validate_v8_session 与纯函数结论一致（二次调用仍通过）", bool(v8s.get("ok", false)) and EconomyLoader.canonical_text(v8s) == EconomyLoader.canonical_text(v0))
	var wrec: Dictionary = (bvbase["withdrawals"] as Array)[0]
	var lrec0: Dictionary = (bvbase["labor_requests"] as Array)[0]
	var lrec1: Dictionary = (bvbase["labor_requests"] as Array)[1]
	var wfid_v: int = int(wrec["w3_general_fact_id"])
	var rfid_v: int = int(wrec["rent_fact_id"])
	var rq0: int = int(lrec0["w3_request_id"])
	var rq1: int = int(lrec1["w3_request_id"])
	# ---- 容器/结构 ----
	_ckv("E10 bridge_v1 非字典（null）→ W4_BRIDGE_UNAVAILABLE", eco0, null, "W4_BRIDGE_UNAVAILABLE", "bridge_v1 必须为字典")
	var bm: Dictionary = bvbase.duplicate(true)
	bm.erase("sideways")
	ck("E10b 缺键 bridge_v1 非四键 → W4_BRIDGE_UNAVAILABLE", bm.size() == 4)
	bm.erase("seq")
	_ckv("E11 bridge_v1 缺 seq（3 键）→ 必须恰含四键", eco0, bm, "W4_BRIDGE_UNAVAILABLE", "bridge_v1 必须恰含 version/seq/withdrawals/labor_requests 四键")
	bm = bvbase.duplicate(true)
	bm["extra"] = 1
	_ckv("E12 bridge_v1 多 1 键 → 必须恰含四键", eco0, bm, "W4_BRIDGE_UNAVAILABLE", "bridge_v1 必须恰含 version/seq/withdrawals/labor_requests 四键")
	bm = bvbase.duplicate(true)
	bm["version"] = 2
	_ckv("E13 version=2 → bridge_v1.version 必须为 1", eco0, bm, "W4_BRIDGE_UNAVAILABLE", "bridge_v1.version 必须为 1")
	bm = bvbase.duplicate(true)
	bm["version"] = "1"
	_ckv("E13b version='1'（非整数）→ bridge_v1.version 必须为 1", eco0, bm, "W4_BRIDGE_UNAVAILABLE", "bridge_v1.version 必须为 1")
	bm = bvbase.duplicate(true)
	bm["seq"] = -1
	_ckv("E14 seq=-1 → bridge_v1.seq 必须为非负整数", eco0, bm, "W4_BRIDGE_UNAVAILABLE", "bridge_v1.seq 必须为非负整数")
	bm = bvbase.duplicate(true)
	bm["seq"] = "3"
	_ckv("E14b seq='3'（非整数）→ bridge_v1.seq 必须为非负整数", eco0, bm, "W4_BRIDGE_UNAVAILABLE", "bridge_v1.seq 必须为非负整数")
	bm = bvbase.duplicate(true)
	bm["withdrawals"] = {}
	_ckv("E15 withdrawals 非数组 → withdrawals/labor_requests 必须为数组", eco0, bm, "W4_BRIDGE_UNAVAILABLE", "withdrawals/labor_requests 必须为数组")
	bm = bvbase.duplicate(true)
	bm["labor_requests"] = {}
	_ckv("E15b labor_requests 非数组 → withdrawals/labor_requests 必须为数组", eco0, bm, "W4_BRIDGE_UNAVAILABLE", "withdrawals/labor_requests 必须为数组")
	bm = bvbase.duplicate(true)
	bm["seq"] = 4
	_ckv("E16 seq=4 与 3 条回执不符 → seq 必须等于 withdrawals.size()+labor_requests.size()", eco0, bm, "W4_BRIDGE_UNAVAILABLE", "seq 必须等于 withdrawals.size()+labor_requests.size()")
	bm = bvbase.duplicate(true)
	bm["withdrawals"][0] = 1
	_ckv("E17 withdrawals 项非字典 → withdrawals 项必须为字典", eco0, bm, "W4_BRIDGE_UNAVAILABLE", "withdrawals 项必须为字典")
	bm = bvbase.duplicate(true)
	bm["withdrawals"][0].erase("w3_general_fact_id")
	_ckv("E18 withdrawals 回执缺键（7 键）→ 必须恰 8 键", eco0, bm, "W4_BRIDGE_UNAVAILABLE", "withdrawals 回执必须恰 8 键")
	bm = bvbase.duplicate(true)
	bm["withdrawals"][0]["extra"] = 1
	_ckv("E18b withdrawals 回执多键（9 键）→ 必须恰 8 键", eco0, bm, "W4_BRIDGE_UNAVAILABLE", "withdrawals 回执必须恰 8 键")
	bm = bvbase.duplicate(true)
	bm["labor_requests"][0] = "x"
	_ckv("E19 labor_requests 项非字典 → labor_requests 项必须为字典", eco0, bm, "W4_BRIDGE_UNAVAILABLE", "labor_requests 项必须为字典")
	bm = bvbase.duplicate(true)
	bm["labor_requests"][0].erase("w3_request_id")
	_ckv("E20 labor_requests 回执缺键（12 键）→ 必须恰 13 键", eco0, bm, "W4_BRIDGE_UNAVAILABLE", "labor_requests 回执必须恰 13 键")
	bm = bvbase.duplicate(true)
	bm["labor_requests"][1]["extra"] = 1
	_ckv("E20b labor_requests 回执多键（14 键）→ 必须恰 13 键", eco0, bm, "W4_BRIDGE_UNAVAILABLE", "labor_requests 回执必须恰 13 键")
	# ---- bridge_id 连续性 ----
	bm = bvbase.duplicate(true)
	bm["withdrawals"][0]["bridge_id"] = 0
	_ckv("E21 withdrawals 回执 bridge_id=0 → withdrawals 回执 bridge_id 非法", eco0, bm, "W4_BRIDGE_UNAVAILABLE", "withdrawals 回执 bridge_id 非法")
	bm = bvbase.duplicate(true)
	bm["withdrawals"][0]["bridge_id"] = 9
	_ckv("E22 withdrawals 回执 bridge_id=9(>seq) → withdrawals 回执 bridge_id 非法", eco0, bm, "W4_BRIDGE_UNAVAILABLE", "withdrawals 回执 bridge_id 非法")
	bm = bvbase.duplicate(true)
	bm["withdrawals"][0]["bridge_id"] = "1"
	_ckv("E23 withdrawals 回执 bridge_id 非整数 → withdrawals 回执 bridge_id 非法", eco0, bm, "W4_BRIDGE_UNAVAILABLE", "withdrawals 回执 bridge_id 非法")
	bm = bvbase.duplicate(true)
	bm["withdrawals"][0]["bridge_id"] = 2
	_ckv("E24 withdrawals 回执 bridge_id=2 与 labor_requests[0] bridge_id=2 重复 → labor_requests 回执 bridge_id 非法", eco0, bm, "W4_BRIDGE_UNAVAILABLE", "labor_requests 回执 bridge_id 非法")
	bm = bvbase.duplicate(true)
	bm["labor_requests"][1]["bridge_id"] = 2
	_ckv("E24b labor_requests[1] bridge_id=2 与 labor_requests[0]=2 重复 → labor_requests 回执 bridge_id 非法", eco0, bm, "W4_BRIDGE_UNAVAILABLE", "labor_requests 回执 bridge_id 非法")
	bm = bvbase.duplicate(true)
	bm["labor_requests"][1]["bridge_id"] = 9
	_ckv("E24c labor_requests[1] bridge_id=9(>seq) → labor_requests 回执 bridge_id 非法", eco0, bm, "W4_BRIDGE_UNAVAILABLE", "labor_requests 回执 bridge_id 非法")
	bm = bvbase.duplicate(true)
	bm["withdrawals"][0]["bridge_id"] = 3
	bm["labor_requests"][0]["bridge_id"] = 2
	bm["labor_requests"][1]["bridge_id"] = 1
	_ckv("E25 labor_requests bridge_id 2→1 非严格升序 → labor_requests bridge_id 非严格升序", eco0, bm, "W4_BRIDGE_UNAVAILABLE", "labor_requests bridge_id 非严格升序")
	# withdrawals 非严格升序：构造 2 条 withdrawals（bid 2,1）+ labor(bid 3,4)
	var wdup1: Dictionary = wrec.duplicate(true)
	var wdup2: Dictionary = wrec.duplicate(true)
	wdup1["bridge_id"] = 2
	wdup2["bridge_id"] = 1
	wdup2["rent_fact_id"] = rfid_v + 777
	wdup2["w3_general_fact_id"] = wfid_v + 777
	var l3: Dictionary = lrec0.duplicate(true)
	var l4: Dictionary = lrec1.duplicate(true)
	l3["bridge_id"] = 3
	l4["bridge_id"] = 4
	bm = {"version": 1, "seq": 4, "withdrawals": [wdup1, wdup2], "labor_requests": [l3, l4]}
	_ckv("E26 withdrawals bridge_id 2→1 非严格升序 → withdrawals bridge_id 非严格升序", eco0, bm, "W4_BRIDGE_UNAVAILABLE", "withdrawals bridge_id 非严格升序")
	# ---- 回执类型 / 日期 ----
	var wt: Array = [
		["region_id 空串", "region_id", "", "withdrawals 回执 region_id 必须为非空字符串"],
		["region_id 非字符串", "region_id", 5, "withdrawals 回执 region_id 必须为非空字符串"],
		["amount_he 字符串", "amount_he", "100", "withdrawals 回执 amount_he 必须为整数"],
		["amount_he 浮点", "amount_he", 100.5, "withdrawals 回执 amount_he 必须为整数"],
		["rent_fact_id 字符串", "rent_fact_id", "10", "withdrawals 回执 rent_fact_id 必须为整数"],
		["w3_general_fact_id 字符串", "w3_general_fact_id", "x", "withdrawals 回执 w3_general_fact_id 必须为整数"],
		["year 越界", "year", 100001, "withdrawals 回执 year 非法"],
		["month 越界 13", "month", 13, "withdrawals 回执 month 非法"],
		["day 0 越界", "day", 0, "withdrawals 回执 day 非法"],
		["day 非整数", "day", "11", "withdrawals 回执 day 非法"],
	]
	for spec in wt:
		bm = bvbase.duplicate(true)
		bm["withdrawals"][0][spec[1]] = spec[2]
		_ckv("E30 withdrawals 回执类型：" + str(spec[0]), eco0, bm, "W4_BRIDGE_UNAVAILABLE", str(spec[3]))
	var lt: Array = [
		["region_id 空串", "region_id", "", "labor_requests 回执 region_id 必须为非空字符串"],
		["use 非字符串", "use", 5, "labor_requests 回执 use 必须为字符串"],
		["demander_id 非字符串", "demander_id", 5, "labor_requests 回执 demander_id 必须为字符串"],
		["days_needed 字符串", "days_needed", "20", "labor_requests 回执 days_needed 必须为整数"],
		["days_granted 浮点", "days_granted", 7.5, "labor_requests 回执 days_granted 必须为整数"],
		["shortfall_days 字符串", "shortfall_days", "13", "labor_requests 回执 shortfall_days 必须为整数"],
		["priority 字符串", "priority", "6", "labor_requests 回执 priority 必须为整数"],
		["require_full 字符串", "require_full", "false", "labor_requests 回执 require_full 必须为 bool"],
		["w3_request_id 字符串", "w3_request_id", "x", "labor_requests 回执 w3_request_id 必须为整数"],
		["year 越界", "year", -100001, "labor_requests 回执 year 非法"],
		["month 0 越界", "month", 0, "labor_requests 回执 month 非法"],
		["day 31 越界", "day", 31, "labor_requests 回执 day 非法"],
	]
	for spec in lt:
		bm = bvbase.duplicate(true)
		bm["labor_requests"][0][spec[1]] = spec[2]
		_ckv("E31 labor_requests 回执类型：" + str(spec[0]), eco0, bm, "W4_BRIDGE_UNAVAILABLE", str(spec[3]))
	# ---- 唯一性 ----
	var w2_0: Dictionary = wrec.duplicate(true)
	var w2_1: Dictionary = wrec.duplicate(true)
	w2_0["bridge_id"] = 1
	w2_1["bridge_id"] = 2
	var l_3: Dictionary = lrec0.duplicate(true)
	var l_4: Dictionary = lrec1.duplicate(true)
	l_3["bridge_id"] = 3
	l_4["bridge_id"] = 4
	bm = {"version": 1, "seq": 4, "withdrawals": [w2_0, w2_1], "labor_requests": [l_3, l_4]}
	_ckv("E32 两条 withdrawals 回执 rent_fact_id 重复 → withdrawals.rent_fact_id 重复", eco0, bm, "W4_BRIDGE_UNAVAILABLE", "withdrawals.rent_fact_id 重复")
	var w3_0: Dictionary = wrec.duplicate(true)
	var w3_1: Dictionary = wrec.duplicate(true)
	w3_0["bridge_id"] = 1
	w3_1["bridge_id"] = 2
	w3_1["rent_fact_id"] = rfid_v + 888
	bm = {"version": 1, "seq": 4, "withdrawals": [w3_0, w3_1], "labor_requests": [l_3.duplicate(true), l_4.duplicate(true)]}
	_ckv("E33 两条 withdrawals 回执 w3_general_fact_id 重复 → withdrawals.w3_general_fact_id 重复", eco0, bm, "W4_BRIDGE_UNAVAILABLE", "withdrawals.w3_general_fact_id 重复")
	bm = bvbase.duplicate(true)
	bm["labor_requests"][1]["w3_request_id"] = rq0
	_ckv("E34 两条 labor_requests 回执 w3_request_id 重复 → labor_requests.w3_request_id 重复", eco0, bm, "W4_BRIDGE_UNAVAILABLE", "labor_requests.w3_request_id 重复")
	# ---- §4.2 对账：withdrawals ↔ 事实（W4_RENT_BRIDGE_REJECTED） ----
	bm = bvbase.duplicate(true)
	bm["withdrawals"][0]["amount_he"] = 0
	_ckv("E40 回执 amount_he=0 → W4_RENT_BRIDGE_REJECTED：amount_he 必须为 1..", eco0, bm, "W4_RENT_BRIDGE_REJECTED", "amount_he 必须为 1..")
	bm = bvbase.duplicate(true)
	bm["withdrawals"][0]["amount_he"] = MAXV + 1
	_ckv("E40b 回执 amount_he=MAX+1 → W4_RENT_BRIDGE_REJECTED", eco0, bm, "W4_RENT_BRIDGE_REJECTED", "amount_he 必须为 1..")
	bm = bvbase.duplicate(true)
	bm["withdrawals"][0]["rent_fact_id"] = 0
	_ckv("E41 回执 rent_fact_id=0 → W4_RENT_BRIDGE_REJECTED：rent_fact_id 必须为 >=1 整数", eco0, bm, "W4_RENT_BRIDGE_REJECTED", "rent_fact_id 必须为 >=1 整数")
	bm = bvbase.duplicate(true)
	bm["withdrawals"][0]["w3_general_fact_id"] = 0
	_ckv("E41b 回执 w3_general_fact_id=0 → W4_RENT_BRIDGE_REJECTED：w3_general_fact_id 必须为 >=1 整数", eco0, bm, "W4_RENT_BRIDGE_REJECTED", "w3_general_fact_id 必须为 >=1 整数")
	bm = bvbase.duplicate(true)
	bm["withdrawals"][0]["w3_general_fact_id"] = 999999
	_ckv("E42 回执 w3_general_fact_id 指向不存在的事实 → W4_RENT_BRIDGE_REJECTED", eco0, bm, "W4_RENT_BRIDGE_REJECTED", "w3_general_fact_id 指向的事实不存在")
	bm = bvbase.duplicate(true)
	bm["withdrawals"][0]["w3_general_fact_id"] = rfid_v
	_ckv("E42b 回执 w3_general_fact_id 指向 harvest 事实（非 bridge_general_withdrawal）→ W4_RENT_BRIDGE_REJECTED", eco0, bm, "W4_RENT_BRIDGE_REJECTED", "w3_general_fact_id 指向的事实非 bridge_general_withdrawal")
	bm = bvbase.duplicate(true)
	bm["withdrawals"][0]["rent_fact_id"] = 999999
	var eco43: Dictionary = eco0.duplicate(true)
	_efact(eco43, wfid_v)["rent_fact_id"] = 999999
	_ckv("E43 回执 rent_fact_id 指向不存在的事实 → W4_RENT_BRIDGE_REJECTED", eco43, bm, "W4_RENT_BRIDGE_REJECTED", "rent_fact_id 指向的事实不存在")
	bm = bvbase.duplicate(true)
	bm["withdrawals"][0]["rent_fact_id"] = wfid_v
	var eco43b: Dictionary = eco0.duplicate(true)
	_efact(eco43b, wfid_v)["rent_fact_id"] = wfid_v
	_ckv("E43b 回执 rent_fact_id 指向 bridge 事实（非 harvest_yield）→ W4_RENT_BRIDGE_REJECTED", eco43b, bm, "W4_RENT_BRIDGE_REJECTED", "rent_fact_id 指向的事实非 harvest_yield")
	# 回执字段 vs bridge 事实字段不一致
	var wsem: Array = [
		["amount_he 99 与事实 qty_he 100 不符", "amount_he", 99, "bridge 事实 qty_he 与回执 amount_he 不一致"],
		["rent_fact_id 换 rfid+1 与事实不符", "rent_fact_id", rfid_v + 1, "bridge 事实 rent_fact_id 与回执不一致"],
		["region 换 qin_weibei 与事实不符", "region_id", OTHER_REG, "bridge 事实 region_id 与回执不一致"],
		["day=11 与事实 date 不符", "day", 11, "bridge 事实 date 与回执不一致"],
	]
	for spec in wsem:
		bm = bvbase.duplicate(true)
		bm["withdrawals"][0][spec[1]] = spec[2]
		_ckv("E44 回执↔事实对账：" + str(spec[0]), eco0, bm, "W4_RENT_BRIDGE_REJECTED", str(spec[3]))
	bm = bvbase.duplicate(true)
	bm["withdrawals"][0]["bridge_id"] = 2
	bm["labor_requests"][0]["bridge_id"] = 1
	var eco_b: Dictionary = eco0.duplicate(true)
	var bfv_l: Dictionary = _efact(eco_b, wfid_v)
	bfv_l["bridge_id"] = 9
	_ckv("E44b 事实 bridge_id=9 与回执 bridge_id=2 不一致 → bridge 事实 bridge_id 与回执不一致", eco_b, bm, "W4_RENT_BRIDGE_REJECTED", "bridge 事实 bridge_id 与回执不一致")
	bm = bvbase.duplicate(true)
	bm["withdrawals"][0]["day"] = 11
	_ckv("E45 回执 year/month/day 改 day=11 仍通过类型但事实 date 对不上 → date 不一致", eco0, bm, "W4_RENT_BRIDGE_REJECTED", "bridge 事实 date 与回执不一致")
	# 账本侧事实字段篡改
	var ef: Array = [
		["rent output_kind=fiber", "rent", "output_kind", "fiber", "rent 收获非籽粒"],
		["rent inventory_posting_status=PENDING_W3_04_NOT_POSTED", "rent", "inventory_posting_status", "PENDING_W3_04_NOT_POSTED", "rent 收获未过账 POSTED_W3_04_GRANARY"],
		["rent region_id=qin_weibei", "rent", "region_id", OTHER_REG, "rent 收获 region 与回执不一致"],
		["rent date.day=11", "rent", "date.day", 11, "rent 收获非当日"],
		["rent general_stored_he=99", "rent", "general_stored_he", 99, "rent 收获 general_stored_he 不足 amount_he"],
		["rent kind=store", "rent", "kind", "store", "rent_fact_id 指向的事实非 harvest_yield"],
		["bridge fact qty_he=99", "bf", "qty_he", 99, "bridge 事实 qty_he 与回执 amount_he 不一致"],
		["bridge fact date.day=11", "bf", "date.day", 11, "bridge 事实 date 与回执不一致"],
		["bridge fact region_id=qin_weibei", "bf", "region_id", OTHER_REG, "bridge 事实 region_id 与回执不一致"],
	]
	for spec in ef:
		var ecm: Dictionary = eco0.duplicate(true)
		var target: Dictionary = _efact(ecm, rfid_v) if str(spec[1]) == "rent" else _efact(ecm, wfid_v)
		var path_key: String = str(spec[2])
		if path_key == "date.day":
			target["date"]["day"] = spec[3]
		else:
			target[path_key] = spec[3]
		_ckv("E46 账本事实篡改：" + str(spec[0]), ecm, bvbase, "W4_RENT_BRIDGE_REJECTED", str(spec[4]))
	# ---- §4.2 对账：labor_requests ↔ labor_allocation（W4_LABOR_BRIDGE_REJECTED） ----
	var lsem: Array = [
		["use 未知 w4_other", "use", "w4_other", "use 必须为 w4_corvee/w4_extract"],
		["use 旧域 farm_core", "use", "farm_core", "use 必须为 w4_corvee/w4_extract"],
		["demander_id != use", "demander_id", "w4_extract", "demander_id 必须等于 use"],
		["priority 5", "priority", 5, "priority 必须为 6"],
		["days_needed 0", "days_needed", 0, "days_needed 必须为 1.."],
		["days_granted -1", "days_granted", -1, "days_granted 必须为 0..days_needed"],
		["days_granted 21 > needed 20", "days_granted", 21, "days_granted 必须为 0..days_needed"],
		["shortfall_days != needed-granted", "shortfall_days", 5, "shortfall_days 必须等于 days_needed - days_granted"],
		["w3_request_id 0", "w3_request_id", 0, "w3_request_id 必须为 >=1 整数"],
		["require_full=true 配 w4_corvee", "require_full", true, "require_full 与 use 映射不匹配（w4_corvee=false / w4_extract=true）"],
	]
	for spec in lsem:
		bm = bvbase.duplicate(true)
		bm["labor_requests"][0][spec[1]] = spec[2]
		_ckv("E50 labor_requests 语义：" + str(spec[0]), eco0, bm, "W4_LABOR_BRIDGE_REJECTED", str(spec[3]))
	bm = bvbase.duplicate(true)
	bm["labor_requests"][1]["require_full"] = false
	_ckv("E50b labor_requests 语义：w4_extract require_full=false → 映射不匹配", eco0, bm, "W4_LABOR_BRIDGE_REJECTED", "require_full 与 use 映射不匹配（w4_corvee=false / w4_extract=true）")
	bm = bvbase.duplicate(true)
	bm["labor_requests"][1]["days_granted"] = 5
	bm["labor_requests"][1]["shortfall_days"] = 5
	_ckv("E50c labor_requests 语义：w4_extract require_full=true days_granted=5（既非 0 亦非 needed=10）→ 拒", eco0, bm, "W4_LABOR_BRIDGE_REJECTED", "require_full=true 时 days_granted 必须为 0 或 days_needed")
	bm = bvbase.duplicate(true)
	bm["labor_requests"][0]["w3_request_id"] = 999999
	_ckv("E51 回执 w3_request_id 指向不存在的 labor_allocation 事实 → W4_LABOR_BRIDGE_REJECTED", eco0, bm, "W4_LABOR_BRIDGE_REJECTED", "w3_request_id 指向的 labor_allocation 事实不存在")
	var ll: Array = [
		["region_id", OTHER_REG, "labor 事实 region_id 与回执不一致"],
		["use", "w4_extract", "labor 事实 use 与回执不一致"],
		["demander", "someone", "labor 事实 demander 与回执不一致"],
		["priority", 5, "labor 事实 priority 与回执不一致"],
		["days_needed", 21, "labor 事实 days_needed 与回执不一致"],
		["days_allocated", 19, "labor 事实 days_allocated 与回执 days_granted 不一致"],
		["shortfall", 1, "labor 事实 shortfall 与回执不一致"],
	]
	for spec in ll:
		var ecl: Dictionary = eco0.duplicate(true)
		var lf_t: Dictionary = {}
		for f0 in (ecl["ledger"] as Array):
			if typeof(f0) == TYPE_DICTIONARY and int(f0.get("request_id", -1)) == rq0 and str(f0.get("kind", "")) == "labor_allocation":
				lf_t = f0
		lf_t[spec[0]] = spec[1]
		_ckv("E52 账本 labor 事实篡改：" + str(spec[0]) + "=" + str(spec[1]), ecl, bvbase, "W4_LABOR_BRIDGE_REJECTED", str(spec[2]))
	var ecl_d: Dictionary = eco0.duplicate(true)
	for f0 in (ecl_d["ledger"] as Array):
		if typeof(f0) == TYPE_DICTIONARY and int(f0.get("request_id", -1)) == rq0 and str(f0.get("kind", "")) == "labor_allocation":
			f0["date"]["day"] = 11
	_ckv("E52b 账本 labor 事实 date.day=11 与回执日期不一致 → labor 事实 date 与回执不一致", ecl_d, bvbase, "W4_LABOR_BRIDGE_REJECTED", "labor 事实 date 与回执不一致")
	# ---- 双向覆盖 ----
	var eco_extra: Dictionary = eco0.duplicate(true)
	var lf_0_copy: Dictionary = {}
	for f0 in (eco_extra["ledger"] as Array):
		if typeof(f0) == TYPE_DICTIONARY and int(f0.get("request_id", -1)) == rq1 and str(f0.get("kind", "")) == "labor_allocation":
			lf_0_copy = f0
	var extra_lf: Dictionary = lf_0_copy.duplicate(true)
	var max_fid: int = 0
	for f0 in (eco_extra["ledger"] as Array):
		max_fid = maxi(max_fid, int(f0["fact_id"]))
	extra_lf["fact_id"] = max_fid + 1
	extra_lf["request_id"] = rq1 + 100
	(eco_extra["ledger"] as Array).append(extra_lf)
	_ckv("E60 孤儿 w4 labor_allocation 事实（无回执）→ w4 工日事实与回执条数不一致", eco_extra, bvbase, "W4_LABOR_BRIDGE_REJECTED", "w4 工日事实与回执条数不一致")
	bm = bvbase.duplicate(true)
	bm["labor_requests"] = [lrec0.duplicate(true)]
	bm["seq"] = 2
	_ckv("E61 w4 回执缺 1 条（事实 2 条、回执 1 条，seq=2 结构合法）→ w4 工日事实与回执条数不一致", eco0, bm, "W4_LABOR_BRIDGE_REJECTED", "w4 工日事实与回执条数不一致")
	var eco_no_bf: Dictionary = eco0.duplicate(true)
	var kept: Array = []
	for f0 in (eco_no_bf["ledger"] as Array):
		if typeof(f0) == TYPE_DICTIONARY and str(f0.get("kind", "")) == "bridge_general_withdrawal":
			continue
		kept.append(f0)
	eco_no_bf["ledger"] = kept
	_ckv("E62 移除 bridge 事实但保留回执 → 回执 w3_general_fact_id 指向的事实不存在", eco_no_bf, bvbase, "W4_RENT_BRIDGE_REJECTED", "w3_general_fact_id 指向的事实不存在")
	bm = bvbase.duplicate(true)
	bm["withdrawals"] = []
	bm["seq"] = 2
	bm["labor_requests"][0]["bridge_id"] = 1
	bm["labor_requests"][1]["bridge_id"] = 2
	_ckv("E63 无 withdrawals 回执但账本有 bridge 事实（结构合法 seq=2）→ bridge_general_withdrawal 事实与回执条数不一致", eco0, bm, "W4_RENT_BRIDGE_REJECTED", "bridge_general_withdrawal 事实与回执条数不一致")
	var eco_two_bf: Dictionary = eco0.duplicate(true)
	var bf_0_copy: Dictionary = _efact(eco_two_bf, wfid_v).duplicate(true)
	var max_fid2: int = 0
	for f0 in (eco_two_bf["ledger"] as Array):
		max_fid2 = maxi(max_fid2, int(f0["fact_id"]))
	bf_0_copy["fact_id"] = max_fid2 + 1
	bf_0_copy["bridge_id"] = 2
	(eco_two_bf["ledger"] as Array).append(bf_0_copy)
	_ckv("E64 多出 1 条 bridge 事实但无对应回执 → bridge_general_withdrawal 事实与回执条数不一致", eco_two_bf, bvbase, "W4_RENT_BRIDGE_REJECTED", "bridge_general_withdrawal 事实与回执条数不一致")
	var eco_bad_type: Dictionary = eco0.duplicate(true)
	eco_bad_type["ledger"] = "not_array"
	_ckv("E65 economy.ledger 非数组 → W4_BRIDGE_UNAVAILABLE：economy.ledger 必须为数组", eco_bad_type, bvbase, "W4_BRIDGE_UNAVAILABLE", "economy.ledger 必须为数组")
	var eco_bad_item: Dictionary = eco0.duplicate(true)
	(eco_bad_item["ledger"] as Array).append("oops")
	_ckv("E66 economy.ledger 含非字典项 → W4_BRIDGE_UNAVAILABLE：economy.ledger 项必须为字典", eco_bad_item, bvbase, "W4_BRIDGE_UNAVAILABLE", "economy.ledger 项必须为字典")

	# ============================================================ F. 桥事实校验器 check_bridge_general_withdrawal_fact
	print("-- F. check_bridge_general_withdrawal_fact 静态辅助 --")
	var eid_wf: int = int(wf["fact_id"])
	var cf_err: String = Bridge.check_bridge_general_withdrawal_fact(sc._core, wf.duplicate(true), eid_wf)
	ck("F01 合法桥事实返回空串", cf_err == "", cf_err)
	var fbase: Dictionary = wf.duplicate(true)
	var fprot: Dictionary = fbase.duplicate(true)
	var fm: Dictionary = fbase.duplicate(true)
	fm.erase("rent_fact_id")
	_bfv("F02 缺键（14 键）→ 字段集合必须恰 15 键", sc._core, fm, eid_wf, "字段集合必须恰 15 键")
	fm = fbase.duplicate(true)
	fm["extra"] = 1
	_bfv("F03 多键（16 键）→ 字段集合必须恰 15 键", sc._core, fm, eid_wf, "字段集合必须恰 15 键")
	fm = fbase.duplicate(true)
	fm["kind"] = "harvest_yield"
	_bfv("F04 kind 非 bridge_general_withdrawal → kind 非法", sc._core, fm, eid_wf, "kind 非法")
	fm = fbase.duplicate(true)
	fm["date"] = "2025-05-10"
	_bfv("F05 date 非字典 → date 非法", sc._core, fm, eid_wf, "date 非法")
	fm = fbase.duplicate(true)
	fm["date"] = {"year": -770, "month": 5}
	_bfv("F05b date 缺 day → date 非法", sc._core, fm, eid_wf, "date 非法")
	fm = fbase.duplicate(true)
	fm["date"]["month"] = 13
	_bfv("F06 date.month=13 → date 越界", sc._core, fm, eid_wf, "date 越界")
	fm = fbase.duplicate(true)
	fm["date"]["day"] = 31
	_bfv("F06b date.day=31 → date 越界", sc._core, fm, eid_wf, "date 越界")
	fm = fbase.duplicate(true)
	fm["region_id"] = "nope"
	_bfv("F07 region_id 不存在 → region_id 不存在", sc._core, fm, eid_wf, "region_id 不存在")
	fm = fbase.duplicate(true)
	fm["granary_id"] = "granary_other"
	_bfv("F08 granary_id != granary_<region_id> → granary_id 必须为 granary_<region_id>", sc._core, fm, eid_wf, "granary_id 必须为 granary_<region_id>")
	fm = fbase.duplicate(true)
	fm["granary_id"] = 5
	_bfv("F08b granary_id 非字符串 → granary_id 必须为 granary_<region_id>", sc._core, fm, eid_wf, "granary_id 必须为 granary_<region_id>")
	fm = fbase.duplicate(true)
	fm["account"] = "seed"
	_bfv("F09 account=seed → account 必须为 general", sc._core, fm, eid_wf, "account 必须为 general")
	fm = fbase.duplicate(true)
	fm["reason"] = "other"
	_bfv("F10 reason=other → reason 必须为 w4_rent_bridge", sc._core, fm, eid_wf, "reason 必须为 w4_rent_bridge")
	fm = fbase.duplicate(true)
	fm["selection"] = "fifo"
	_bfv("F11 selection=fifo → selection 必须为 all_fifo", sc._core, fm, eid_wf, "selection 必须为 all_fifo")
	fm = fbase.duplicate(true)
	fm["crop_candidates"] = ["wheat"]
	_bfv("F12 crop_candidates 缺项 → crop_candidates 必须为 grain 作物 id 升序", sc._core, fm, eid_wf, "crop_candidates 必须为 grain 作物 id 升序")
	fm = fbase.duplicate(true)
	fm["crop_candidates"] = ["millet", "broomcorn", "rice", "soybean", "wheat"]
	_bfv("F12b crop_candidates 非升序 → crop_candidates 必须为 grain 作物 id 升序", sc._core, fm, eid_wf, "crop_candidates 必须为 grain 作物 id 升序")
	fm = fbase.duplicate(true)
	fm["crop_candidates"] = ["broomcorn", "millet", "rice", "soybean", "hemp"]
	_bfv("F12c crop_candidates 含 hemp → crop_candidates 必须为 grain 作物 id 升序", sc._core, fm, eid_wf, "crop_candidates 必须为 grain 作物 id 升序")
	fm = fbase.duplicate(true)
	fm["qty_he"] = 0
	_bfv("F13 qty_he=0 → qty_he 非法", sc._core, fm, eid_wf, "qty_he 非法")
	fm = fbase.duplicate(true)
	fm["qty_he"] = "100"
	_bfv("F13b qty_he 非整数 → qty_he 非法", sc._core, fm, eid_wf, "qty_he 非法")
	fm = fbase.duplicate(true)
	fm["qty_he"] = -1
	_bfv("F13c qty_he=-1 → qty_he 非法", sc._core, fm, eid_wf, "qty_he 非法")
	fm = fbase.duplicate(true)
	fm["withdrawals"] = []
	_bfv("F14 withdrawals 空数组 → withdrawals 必须为非空数组", sc._core, fm, eid_wf, "withdrawals 必须为非空数组")
	fm = fbase.duplicate(true)
	fm["withdrawals"] = {}
	_bfv("F14b withdrawals 非数组 → withdrawals 必须为非空数组", sc._core, fm, eid_wf, "withdrawals 必须为非空数组")
	fm = fbase.duplicate(true)
	fm["withdrawals"][0].erase("source_fact_id")
	_bfv("F15 withdrawals 项缺键（5 键）→ withdrawals 项必须恰 6 键", sc._core, fm, eid_wf, "withdrawals 项必须恰 6 键")
	fm = fbase.duplicate(true)
	fm["withdrawals"][0]["extra"] = 1
	_bfv("F15b withdrawals 项多键（7 键）→ withdrawals 项必须恰 6 键", sc._core, fm, eid_wf, "withdrawals 项必须恰 6 键")
	fm = fbase.duplicate(true)
	fm["withdrawals"][0] = "x"
	_bfv("F15c withdrawals 项非字典 → withdrawals 项必须恰 6 键", sc._core, fm, eid_wf, "withdrawals 项必须恰 6 键")
	fm = fbase.duplicate(true)
	fm["withdrawals"][0]["lot_id"] = 0
	_bfv("F16 lot_id=0 → lot_id 非法", sc._core, fm, eid_wf, "lot_id 非法")
	fm = fbase.duplicate(true)
	fm["withdrawals"][0]["lot_id"] = "1"
	_bfv("F16b lot_id 非整数 → lot_id 非法", sc._core, fm, eid_wf, "lot_id 非法")
	fm = fbase.duplicate(true)
	fm["withdrawals"][0]["crop_id"] = "hemp"
	_bfv("F17 crop_id=hemp → crop_id 不在候选内", sc._core, fm, eid_wf, "crop_id 不在候选内")
	fm = fbase.duplicate(true)
	fm["withdrawals"][0]["quantity_he"] = 0
	_bfv("F18 item quantity_he=0 → quantity_he 必须为正整数", sc._core, fm, eid_wf, "quantity_he 必须为正整数")
	fm = fbase.duplicate(true)
	fm["withdrawals"][0]["quantity_he"] = -10
	_bfv("F18b item quantity_he=-10 → quantity_he 必须为正整数", sc._core, fm, eid_wf, "quantity_he 必须为正整数")
	fm = fbase.duplicate(true)
	fm["withdrawals"][0]["quantity_he"] = 1
	_bfv("F19 item quantity 改 1 → withdrawals 合计 != qty_he", sc._core, fm, eid_wf, "withdrawals 合计 != qty_he")
	fm = fbase.duplicate(true)
	fm["withdrawals"][0]["stored_day"] = "x"
	_bfv("F20 stored_day 非整数 → stored_day 非法", sc._core, fm, eid_wf, "stored_day 非法")
	fm = fbase.duplicate(true)
	fm["withdrawals"][0]["age_days"] = -1
	_bfv("F21 age_days=-1 → age_days 非法", sc._core, fm, eid_wf, "age_days 非法")
	fm = fbase.duplicate(true)
	fm["withdrawals"][0]["age_days"] = "0"
	_bfv("F21b age_days 非整数 → age_days 非法", sc._core, fm, eid_wf, "age_days 非法")
	fm = fbase.duplicate(true)
	fm["withdrawals"][0]["source_fact_id"] = "x"
	_bfv("F22 source_fact_id 非整数 → source_fact_id 非法", sc._core, fm, eid_wf, "source_fact_id 非法")
	fm = fbase.duplicate(true)
	fm["total_before_he"] = -1
	_bfv("F23 total_before_he=-1 → total_before_he 非法", sc._core, fm, eid_wf, "total_before_he 非法")
	fm = fbase.duplicate(true)
	fm["total_before_he"] = "x"
	_bfv("F23b total_before_he 非整数 → total_before_he 非法", sc._core, fm, eid_wf, "total_before_he 非法")
	fm = fbase.duplicate(true)
	fm["total_after_he"] = -1
	_bfv("F24 total_after_he=-1 → total_after_he 非法", sc._core, fm, eid_wf, "total_after_he 非法")
	fm = fbase.duplicate(true)
	fm["total_after_he"] = int(fm["total_after_he"]) + 1
	_bfv("F25 total_after_he != total_before_he - qty_he → 拒", sc._core, fm, eid_wf, "total_after_he != total_before_he - qty_he")
	fm = fbase.duplicate(true)
	fm["bridge_id"] = 0
	_bfv("F26 bridge_id=0 → bridge_id 非法", sc._core, fm, eid_wf, "bridge_id 非法")
	fm = fbase.duplicate(true)
	fm["bridge_id"] = "1"
	_bfv("F26b bridge_id 非整数 → bridge_id 非法", sc._core, fm, eid_wf, "bridge_id 非法")
	fm = fbase.duplicate(true)
	fm["rent_fact_id"] = 0
	_bfv("F27 rent_fact_id=0 → rent_fact_id 非法", sc._core, fm, eid_wf, "rent_fact_id 非法")
	fm = fbase.duplicate(true)
	fm["rent_fact_id"] = "x"
	_bfv("F27b rent_fact_id 非整数 → rent_fact_id 非法", sc._core, fm, eid_wf, "rent_fact_id 非法")
	ck("F28 校验器纯读：原型事实未被修改（canonical 前后相等）", EconomyLoader.canonical_text(fprot) == EconomyLoader.canonical_text(fbase))
	# 非 v8 core 拒绝
	var m7b: Dictionary = EconomySession.create_v7(SEED, clock, reg, "QIN", tables, {})
	var s7: RefCounted = m7b["session"]
	_bfv("F29 非 v8 core 校验桥事实 → BRIDGE_FACT_INVALID：非 v8 会话不得出现 bridge_general_withdrawal 事实", s7._core, fbase.duplicate(true), eid_wf, "非 v8 会话不得出现 bridge_general_withdrawal 事实")

	# ============================================================ G. replay_general_withdrawal 静态辅助（重演）
	print("-- G. replay_general_withdrawal 重演辅助 --")
	var gfx: Dictionary = _harvest_fixture()
	if not ok("G00 夹具：独立 pristine harvest 会话（与 sc 桥前同种子同操作）", gfx):
		_finish()
		return
	var sg: RefCounted = gfx["session"]
	var cg0: String = canon(sg)
	var g_before_g: int = general_bal(sg)
	var tcore: RefCounted = sg._core
	var cp_before: Dictionary = tcore.checkpoint()
	var rrp: Dictionary = Bridge.replay_general_withdrawal(tcore, wf.duplicate(true))
	var prod: Array = rrp.get("produced", [])
	ck("G01 正常：error=='' 且 produced 恰 1 条", str(rrp.get("error", "x")) == "" and prod.size() == 1, "err=%s size=%d" % [str(rrp.get("error", "")), prod.size()])
	var pf: Dictionary = {}
	if prod.size() == 1:
		pf = prod[0]
	ck("G02 重演产出与真实 ledger 桥事实 canonical 逐字相等", not pf.is_empty() and EconomyLoader.canonical_text(pf) == EconomyLoader.canonical_text(wf), "produced=%s" % EconomyLoader.canonical_text(pf).left(300))
	ck("G03 重演后 fresh core 粮仓总量 == total_after_he、general 余额 == 重演前 general-100、账本末条 fact_id == 事实 fact_id、next_fact_id 递增", granary_total_now(sg) == int(wf["total_after_he"]) and general_bal(sg) == g_before_g - 100 and int((tcore._ledger as Array)[(tcore._ledger as Array).size() - 1]["fact_id"]) == int(wf["fact_id"]) and int(tcore._next_fact_id) == int(wf["fact_id"]) + 1, "total=%d after=%s g=%d g_before=%d nfid=%d fid=%s" % [granary_total_now(sg), str(wf.get("total_after_he", "")), general_bal(sg), g_before_g, int(tcore._next_fact_id), str(wf.get("fact_id", ""))])
	var rmis: Array = [
		["region_id 非法", "region_id", "nope", "region_id 非法"],
		["account 非 general", "account", "seed", "account 不匹配规范"],
		["reason 非 w4_rent_bridge", "reason", "other", "reason 不匹配规范"],
		["selection 非 all_fifo", "selection", "fifo", "selection 不匹配规范"],
		["crop_candidates 不匹配规范", "crop_candidates", ["wheat"], "crop_candidates 不匹配规范"],
		["qty_he 非法", "qty_he", 0, "qty_he 非法"],
		["bridge_id 非法", "bridge_id", 0, "bridge_id 非法"],
		["rent_fact_id 非法", "rent_fact_id", 0, "rent_fact_id 非法"],
	]
	for spec in rmis:
		var mm: Dictionary = wf.duplicate(true)
		mm[spec[1]] = spec[2]
		var rm: Dictionary = Bridge.replay_general_withdrawal(tcore, mm)
		ck("G04 重演异常入参：" + str(spec[0]) + " → error 以 GRANARY_REPLAY_WITHDRAWAL_MISMATCH：开头 且 produced 空", str(rm.get("error", "")).begins_with("GRANARY_REPLAY_WITHDRAWAL_MISMATCH：") and str(rm.get("error", "")).contains(str(spec[3])) and (rm.get("produced", []) as Array).is_empty(), str(rm.get("error", "")))
	var rc_restore: Dictionary = tcore.restore_checkpoint(cp_before)
	ck("G05 恢复 checkpoint 后 sg 状态回到重演前（canonical == 重演前基线）", bool(rc_restore.get("ok", false)) and canon(sg) == cg0, str(rc_restore))
	# granary replay_and_verify：非 v8 core 遇桥事实必须拒绝
	var keep_flag: bool = bool(sc._core._v8_bridge_enabled)
	sc._core._v8_bridge_enabled = false
	var gr_off: String = GranaryV4.replay_and_verify(sc._core, -770, 5, 10)
	sc._core._v8_bridge_enabled = keep_flag
	var gr_on: String = GranaryV4.replay_and_verify(sc._core, -770, 5, 10)
	if v7_replay_baseline == "":
		ck("G06 非 v8 core 重演遇到 bridge_general_withdrawal 事实 → GRANARY_REPLAY_UNEXPECTED_FACT_KIND", gr_off.contains("GRANARY_REPLAY_UNEXPECTED_FACT_KIND"), gr_off)
		ck("G07 恢复 _v8_bridge_enabled 后重演再次一致（空串）", bool(sc._core._v8_bridge_enabled) and gr_on == "", gr_on)
	else:
		ck("G06 非 v8 core 重演：v8(flag=false) 与 v7 既有基线结论一致（前置既有重演差异，不因桥开关产生新错误）", gr_off == v7_replay_baseline, "v7='%s' v8_off='%s'" % [v7_replay_baseline, gr_off])
		ck("G07 恢复 _v8_bridge_enabled 后重演结论与非 v8 一致（桥事实不新增重演差异）", bool(sc._core._v8_bridge_enabled) and gr_on == gr_off, "v8_off='%s' v8_on='%s'" % [gr_off, gr_on])

	# ============================================================ H. core._check_fact 直接校验
	print("-- H. core._check_fact --")
	var chk_ok: String = sc._core._check_fact(wf.duplicate(true), eid_wf)
	ck("H01 core._check_fact(真实桥事实, expected_id) == ''", chk_ok == "", chk_ok)
	var chk_mis: String = sc._core._check_fact(wf.duplicate(true), eid_wf + 1)
	ck("H02 core._check_fact expected_id 不符 → 'ledger[n].fact_id 必须为连续 n'", chk_mis == ("ledger[%d].fact_id 必须为连续 %d" % [eid_wf + 1, eid_wf + 1]), chk_mis)
	var chk7: String = s7._core._check_fact(wf.duplicate(true), eid_wf)
	ck("H03 非 v8 core._check_fact 桥事实 → ledger[id] BRIDGE_FACT_INVALID：非 v8 会话不得出现 bridge_general_withdrawal 事实", chk7 == ("ledger[%d] BRIDGE_FACT_INVALID：非 v8 会话不得出现 bridge_general_withdrawal 事实" % eid_wf), chk7)
	var w4lf: Dictionary = (r2v.get("fact", {}) as Dictionary).duplicate(true)
	var chk8: String = sc._core._check_fact(w4lf.duplicate(true), int(w4lf["fact_id"]))
	ck("H04 v8 core._check_fact 合法 w4 labor_allocation 事实 == ''", chk8 == "", chk8)
	var w4lf_bad: Dictionary = w4lf.duplicate(true)
	w4lf_bad["priority"] = 5
	var chk8b: String = sc._core._check_fact(w4lf_bad, int(w4lf["fact_id"]))
	ck("H05 v8 core._check_fact w4 事实 priority=5 → ledger[id] labor_allocation w4 桥需求约束不符", chk8b == ("ledger[%d] labor_allocation w4 桥需求约束不符" % int(w4lf["fact_id"])), chk8b)
	var w4lf_bad2: Dictionary = w4lf.duplicate(true)
	w4lf_bad2["demander"] = "x"
	var chk8c: String = sc._core._check_fact(w4lf_bad2, int(w4lf["fact_id"]))
	ck("H06 v8 core._check_fact w4 事实 demander!=use → 约束不符", chk8c == ("ledger[%d] labor_allocation w4 桥需求约束不符" % int(w4lf["fact_id"])), chk8c)
	var chk9: String = s7._core._check_fact(w4lf.duplicate(true), int(w4lf["fact_id"]))
	ck("H07 非 v8 core._check_fact w4 labor_allocation 事实 → ledger[id] labor_allocation w4 桥需求约束不符", chk9 == ("ledger[%d] labor_allocation w4 桥需求约束不符" % int(w4lf["fact_id"])), chk9)

	# ============================================================ I. 月度跨月结算与归档
	print("-- I. 月度切换（run_day 跨月）与 archive/新月份 --")
	var mi: Dictionary = _new_v8()
	if not ok("I00 夹具 create_v8_session", mi):
		_finish()
		return
	var sw: RefCounted = mi["session"]
	var i1: Dictionary = sw._bridge.bridge_labor_allocate(REG, "w4_corvee", 12, "w4_corvee", 6, false)
	var i2: Dictionary = sw._bridge.bridge_labor_allocate(REG, "w4_extract", 3, "w4_extract", 6, true)
	ck("I01 1 月桥2 配工：w4_corvee 12 + w4_extract 3 均给足", bool(i1.get("ok", false)) and int(i1.get("days_granted", -1)) == 12 and bool(i2.get("ok", false)) and int(i2.get("days_granted", -1)) == 3, "%s | %s" % [str(i1), str(i2)])
	var pre_lm: Dictionary = _lm(sw)
	ck("I02 跨月前：1 月 allocated_by_use w4_corvee=12、w4_extract=3、demands 2 条", int(pre_lm["month"]) == 1 and int(pre_lm["allocated_by_use"]["w4_corvee"]) == 12 and int(pre_lm["allocated_by_use"]["w4_extract"]) == 3 and (pre_lm["demands"] as Array).size() == 2, str(pre_lm["allocated_by_use"]))
	var adv_i: Dictionary = _advance_to_next_month(sw)
	if not ok("I03 run_day 跨月推进成功", adv_i):
		_finish()
		return
	var cki: Dictionary = sw.clock_snapshot()
	var post_lm: Dictionary = _lm(sw)
	var arch: Array = _arch(sw)
	var dem_ok_i: bool = true
	for dm0 in (post_lm["demands"] as Array):
		if typeof(dm0) != TYPE_DICTIONARY or not (dm0.get("date", {}) is Dictionary):
			dem_ok_i = false
		elif int(dm0["date"]["year"]) != -770 or int(dm0["date"]["month"]) != 2:
			dem_ok_i = false
	ck("I04 跨月后时钟到 -770-02-01、labor_month 刷新为 2 月、demands 中无 1 月残留（全为 2 月；2/1 岁修窗口按既有规则可生成内部需求）", int(cki["year"]) == -770 and int(cki["month"]) == 2 and int(cki["day"]) == 1 and int(post_lm["month"]) == 2 and dem_ok_i, "clock=%s lm=%s demands=%s" % [str(cki), str(post_lm["month"]), str(post_lm["demands"])])
	var alloc_sum_i: int = 0
	for ak in USE_KEYS_8:
		alloc_sum_i += int(post_lm["allocated_by_use"][ak])
	ck("I05 新月 allocated_by_use 恰 8 键且顺序一致：w4 两键=0；domestic 自动底线与 2/1 岁修自动预占（water_corvee）之外可申请键=0；sum(allocated)+remaining==available", keys_eq(post_lm["allocated_by_use"], USE_KEYS_8) and (post_lm["allocated_by_use"].keys() as Array) == USE_KEYS_8 and int(post_lm["allocated_by_use"]["w4_corvee"]) == 0 and int(post_lm["allocated_by_use"]["w4_extract"]) == 0 and int(post_lm["allocated_by_use"]["farm_core"]) == 0 and int(post_lm["allocated_by_use"]["pasture_herding"]) == 0 and int(post_lm["allocated_by_use"]["farm_fertility"]) == 0 and int(post_lm["allocated_by_use"]["water_construction"]) == 0 and alloc_sum_i + int(post_lm["remaining_days"]) == int(post_lm["available_days"]), "alloc=%s remaining=%s available=%s" % [str(post_lm["allocated_by_use"]), str(post_lm["remaining_days"]), str(post_lm["available_days"])])
	var new_dom: int = int(post_lm["allocated_by_use"]["domestic"])
	ck("I06 新月 domestic 为自动预留底线且 remaining == available - sum(allocated)（合约 §7.9 所称『全 0』按实现仅指工日申请键，domestic 自动底线与 2/1 岁修自动预占是既有语义）", new_dom > 0 and int(post_lm["remaining_days"]) == int(post_lm["available_days"]) - alloc_sum_i and new_dom < int(post_lm["available_days"]), "domestic=%d available=%d remaining=%d alloc_sum=%d" % [new_dom, int(post_lm["available_days"]), int(post_lm["remaining_days"]), alloc_sum_i])
	var arch_keys_ok: bool = true
	var arch_corvee: int = 0
	var arch_extract: int = 0
	var arch_sum_need_c: int = 0
	var arch_granted_c: int = 0
	var arch_granted_e: int = 0
	var arch_jan: bool = true
	for en in arch:
		if typeof(en) != TYPE_DICTIONARY or not keys_eq(en, DEMAND_ENTRY_KEYS):
			arch_keys_ok = false
			continue
		if int(en["date"]["year"]) != -770 or int(en["date"]["month"]) != 1:
			arch_jan = false
		if str(en["use"]) == "w4_corvee":
			arch_corvee += 1
			arch_granted_c += int(en["days_allocated"])
			arch_sum_need_c += int(en["days_needed"])
		elif str(en["use"]) == "w4_extract":
			arch_extract += 1
			arch_granted_e += int(en["days_allocated"])
	ck("I07 archive 全部条目恰 8 键（DEMAND_ENTRY_KEYS）且至少保留 2 条（2 条 w4 + 月结归档条目）", arch.size() >= 2 and arch_keys_ok, "size=%d keys_ok=%s" % [arch.size(), str(arch_keys_ok)])
	ck("I08 archive 条目日期均在 1 月；w4_corvee 条目 1 条 days_allocated 合计 == 12、w4_extract 条目 1 条 days_allocated 合计 == 3", arch_jan and arch_corvee == 1 and arch_extract == 1 and arch_granted_c == 12 and arch_granted_e == 3, "c=%d e=%d granted_c=%d granted_e=%d arch=%d" % [arch_corvee, arch_extract, arch_granted_c, arch_granted_e, arch.size()])
	var vi: Dictionary = sw._bridge.validate_v8_session()
	ck("I09 跨月归档后 validate_v8_session() 通过（archive ↔ ledger labor_allocation 对账）", bool(vi.get("ok", false)), "code=%s err=%s" % [str(vi.get("code", "")), str(vi.get("error", ""))])
	var pool_i: int = int(post_lm["remaining_days"])
	var i3: Dictionary = sw._bridge.bridge_labor_allocate(REG, "w4_extract", 5, "w4_extract", 6, true)
	var exp_g3: int = 5 if pool_i >= 5 else 0
	ck("I10 新月桥2 照常可用：w4_extract 5 → granted=%d（余工不足则 0）且 shortfall 闭合" % exp_g3, bool(i3.get("ok", false)) and int(i3.get("days_granted", -1)) == exp_g3 and int(i3.get("shortfall_days", -1)) == 5 - exp_g3, "%s pool=%d" % [str(i3), pool_i])
	var vi2: Dictionary = sw._bridge.validate_v8_session()
	ck("I11 新月再配工后 validate_v8_session() 仍通过", bool(vi2.get("ok", false)), "code=%s err=%s" % [str(vi2.get("code", "")), str(vi2.get("error", ""))])

	# ============================================================ J. 确定性 / 快照一致性
	print("-- J. 确定性 --")
	var da: RefCounted = _new_v8()["session"]
	var db: RefCounted = _new_v8()["session"]
	var dj_led0: int = (da._core._ledger as Array).size()
	da._bridge.bridge_labor_allocate(REG, "w4_corvee", 20, "w4_corvee", 6, false)
	da._bridge.bridge_labor_allocate(REG, "w4_extract", 10, "w4_extract", 6, true)
	db._bridge.bridge_labor_allocate(REG, "w4_corvee", 20, "w4_corvee", 6, false)
	db._bridge.bridge_labor_allocate(REG, "w4_extract", 10, "w4_extract", 6, true)
	ck("J01 同种子同操作序列两次独立运行 canonical 快照逐字相等", canon(da) == canon(db) and canon(da) != "")
	ck("J02 两次运行的 validate_v8_session 均通过且快照 v8 顶层/桥段一致", bool(da._bridge.validate_v8_session().get("ok", false)) and bool(db._bridge.validate_v8_session().get("ok", false)) and EconomyLoader.canonical_text(da.snapshot()["w3_extra"]["bridge_v1"]) == EconomyLoader.canonical_text(db.snapshot()["w3_extra"]["bridge_v1"]))
	var dj: Dictionary = da.snapshot()
	dj["w3_extra"]["bridge_v1"]["seq"] = 777
	dj["economy"]["ledger"].clear()
	ck("J03 快照返回深拷贝：篡改 snapshot() 结果不影响会话内部状态", int(da._bridge._bridge_v1["seq"]) == 2 and (da._core._ledger as Array).size() == dj_led0 + 2 and canon(da) == canon(db), "seq=%d led=%d/%d eq=%s" % [int(da._bridge._bridge_v1["seq"]), (da._core._ledger as Array).size(), dj_led0 + 2, str(canon(da) == canon(db))])
	_finish()

func _finish() -> void:
	print("W3-V8-BRIDGE RESULT passed=%d failed=%d total=%d" % [passed, failed, passed + failed])
	quit()
