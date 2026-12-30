extends SceneTree
## S09 最小仓廪工程 独立门禁测试（T1，test-works）。
## 只写测试与测试证据，不改业务代码。离线、无网络、无真实大模型调用。
## 运行：godot --headless --path <工程根> --script res://tests/run_n1_works_tests.gd
## 输出：N1-WORKS RESULT passed=N failed=M total=T，exit 0 iff failed==0。
## 覆盖：M3/01 §12 测试矩阵 28 项（t01..t28），全部经官方工厂 build_wired_m3 / restore_wired_m3 与 Gateway 走真实契约。

const Factory = preload("res://godot/scripts/readmodel/n1_session_factory.gd")

const RID_QX := "qin_qixi"
const RID2 := "qin_weibei"
const SEED := 42
const NATION := "QIN"
const DEF_YEAR := -770
const EXPECTED_CONSTANTS := {
	"cost_budget_qian_per_level": 200,
	"cost_grain_he_per_level": 120,
	"workdays_per_level": 60,
	"capacity_bonus_he_per_level": 600,
	"max_level": 3,
	"window_day_min": 1,
	"window_day_max": 15,
}

var _pass := 0
var _fail := 0
var _fail_list: Array = []
var _fx_default: Dictionary = {}


func _ok(cond: bool, name: String, detail: String = "") -> void:
	if cond:
		_pass += 1
	else:
		_fail += 1
		var line: String = "FAIL " + name + (" :: " + detail if detail != "" else "")
		_fail_list.append(line)
		print(line)


func _scene_local(q: Variant) -> String:
	match typeof(q):
		TYPE_DICTIONARY:
			var ks: Array = (q as Dictionary).keys()
			ks.sort()
			var parts: Array = []
			for k in ks:
				parts.append(str(k) + ":" + _scene_local((q as Dictionary)[k]))
			return "{" + ",".join(parts) + "}"
		TYPE_ARRAY:
			var ap: Array = []
			for x in (q as Array):
				ap.append(_scene_local(x))
			return "[" + ",".join(ap) + "]"
		TYPE_INT, TYPE_FLOAT:
			return "%.4f" % float(q)
		TYPE_BOOL:
			return "true" if bool(q) else "false"
		_:
			return str(q)
func _canon(v: Variant) -> String:
	return _scene_local(v)


func _ymd(s) -> String:
	var ck: Dictionary = s.clock_snapshot()
	return "%d-%02d-%02d" % [int(ck.get("year", 0)), int(ck.get("month", 0)), int(ck.get("day", 0))]


func _is_at(s, y: int, m: int, d: int) -> bool:
	var ck: Dictionary = s.clock_snapshot()
	return int(ck.get("year", 0)) == y and int(ck.get("month", 0)) == m and int(ck.get("day", 0)) == d


## 逐日推进到指定日期（含目标日当天已跑完其 on_day）。
func _advance_to(s, y: int, m: int, d: int, guard_max: int = 1300) -> bool:
	var guard := 0
	while guard < guard_max:
		if _is_at(s, y, m, d):
			return true
		var before: String = _ymd(s)
		var r: Dictionary = s.run_day()
		if not bool(r.get("ok", false)):
			print("[advance] run_day failed at ", before, " -> ", _canon(r))
			return false
		guard += 1
	print("[advance] unreachable target ", y, "-", m, "-", d, " now at ", _ymd(s))
	return false


## 构造 M3 会话：grain<=0 用默认真实夹具（initial_treasury_grain_he=0）；
## grain>0 时按契约构造合法自定义初始夹具（只改两处 initial_treasury_grain_he，规则常量不动）。
func _fresh(grain: int = 3000) -> Dictionary:
	var fx: Dictionary = Factory.load_fixtures()
	if not bool(fx.get("ok", false)):
		return {"ok": false, "fx": fx}
	if grain > 0:
		var w4t: Dictionary = (fx["w4_tables"] as Dictionary).duplicate(true)
		w4t["w4_fiscal_params"]["initial_treasury_grain_he"] = grain
		w4t["w4_initial_treasury"]["initial_treasury_grain_he"] = grain
		fx["w4_tables"] = w4t
	var built: Dictionary = Factory.build_wired_m3(fx, SEED, NATION)
	built["fx"] = fx
	return built


func _state_core(s) -> String:
	var snap: Dictionary = s.snapshot()
	return _canon({"economy": snap.get("economy", {}), "modules": snap.get("modules", {})})


func _wv(s) -> Dictionary:
	var snap: Dictionary = s.snapshot()
	var mods: Dictionary = snap.get("modules", {})
	var w: Dictionary = mods.get("works", {})
	var v = w.get("works_v1", {})
	return v if typeof(v) == TYPE_DICTIONARY else {}


func _wledger(s) -> Array:
	return _wv(s).get("ledger", [])


func _wevents(s) -> Array:
	return _wv(s).get("events", [])


func _count_wkind(s, kind: String) -> int:
	var n := 0
	for e in _wledger(s):
		if typeof(e) == TYPE_DICTIONARY and str((e as Dictionary).get("kind", "")) == kind:
			n += 1
	return n


func _entries_wkind(s, kind: String) -> Array:
	var out: Array = []
	for e in _wledger(s):
		if typeof(e) == TYPE_DICTIONARY and str((e as Dictionary).get("kind", "")) == kind:
			out.append(e)
	return out


func _last_wkind(s, kind: String) -> Dictionary:
	var led: Array = _wledger(s)
	for i in range(led.size() - 1, -1, -1):
		var e = led[i]
		if typeof(e) == TYPE_DICTIONARY and str((e as Dictionary).get("kind", "")) == kind:
			return e
	return {}


func _fv(s) -> Dictionary:
	return s.fiscal_view()


func _grain(s) -> int:
	return int(_fv(s).get("treasury_grain_he", 0))


func _fiscal_ledger(s) -> Array:
	var w4 = s._w4
	var st: Dictionary = w4._fiscal()
	return st.get("ledger", [])


func _count_fiscal_kind(s, kind: String) -> int:
	var n := 0
	for e in _fiscal_ledger(s):
		if typeof(e) == TYPE_DICTIONARY and str((e as Dictionary).get("kind", "")) == kind:
			n += 1
	return n


func _receipts_of(s, kind: String) -> Array:
	var out: Array = []
	for rc in s.receipts_view():
		if typeof(rc) == TYPE_DICTIONARY and str((rc as Dictionary).get("kind", "")) == kind:
			out.append(rc)
	return out


func _ok_receipts_of(s, kind: String) -> Array:
	var out: Array = []
	for rc in _receipts_of(s, kind):
		if bool((rc as Dictionary).get("ok", false)):
			out.append(rc)
	return out


func _ws(gw, key: String, req_id: String, rid: String = RID_QX, ptype: String = "granary", actor: String = "ai") -> Dictionary:
	return gw.submit(actor, {"request_id": req_id, "kind": "works_start", "payload": {"region_id": rid, "project_type": ptype, "client_key": key}})


func _works_payload(rid: String = RID_QX, ptype: String = "granary", key: String = "k") -> Dictionary:
	return {"region_id": rid, "project_type": ptype, "client_key": key}


func _sum_dict(d: Dictionary) -> int:
	var s := 0
	for k in d.keys():
		s += int(d[k])
	return s


func _granary_caps(gv: Dictionary) -> Dictionary:
	var out := {}
	for r in gv.get("regions", []):
		if typeof(r) == TYPE_DICTIONARY:
			out[str((r as Dictionary).get("region_id", ""))] = int((r as Dictionary).get("capacity", 0))
	return out


func _granary_stocks(gv: Dictionary) -> Dictionary:
	var out := {}
	for r in gv.get("regions", []):
		if typeof(r) == TYPE_DICTIONARY:
			out[str((r as Dictionary).get("region_id", ""))] = int((r as Dictionary).get("stock", 0))
	return out


# ================================================================
# t01 夹具常量与默认常量（§4）
# ================================================================
func _t01() -> void:
	print("[n1w] t01 夹具常量与默认常量")
	var fx: Dictionary = Factory.load_fixtures()
	_ok(bool(fx.get("ok", false)), "t01.1 load_fixtures ok", str(fx.get("error", "")))
	var fiscal_params: Dictionary = fx.get("w4_tables", {}).get("w4_fiscal_params", {})
	var initial_treasury: Dictionary = fx.get("w4_tables", {}).get("w4_initial_treasury", {})
	_ok(int(fiscal_params.get("initial_treasury_grain_he", -1)) == 0, "t01.2 默认夹具 fiscal_params 初始国库粮=0", str(fiscal_params.get("initial_treasury_grain_he", "missing")))
	_ok(int(initial_treasury.get("initial_treasury_grain_he", -1)) == 0, "t01.3 默认夹具 initial_treasury 初始国库粮=0", str(initial_treasury.get("initial_treasury_grain_he", "missing")))
	var b: Dictionary = Factory.build_wired_m3(fx, SEED, NATION)
	_ok(bool(b.get("ok", false)), "t01.4 build_wired_m3 ok", str(b.get("code", "")))
	var s = b["session"]
	_ok(s.module_names() == ["officials", "budget", "works", "market"], "t01.5 模块接入顺序 officials→budget→works→market", _canon(s.module_names()))
	var rm: Dictionary = s.read_model()
	var constants: Dictionary = rm.get("works", {}).get("constants", {})
	_ok(_canon(constants) == _canon(EXPECTED_CONSTANTS), "t01.6 works 真实常量 200钱/120粮/60工日/600容量/3级/1-15日", _canon(constants))
	_ok(int(rm.get("works", {}).get("schema_version", -1)) == 1, "t01.7 works 段 schema_version=1", str(rm.get("works", {}).get("schema_version", "missing")))
	var spec: Dictionary = s.intent_spec("works_start")
	_ok(not spec.is_empty(), "t01.8 intent spec works_start 存在", _canon(spec))
	_ok(_canon(spec.get("actor", [])) == _canon(["ai", "offline"]), "t01.9 works_start 仅允许 ai/offline", _canon(spec.get("actor", [])))
	var ps: Dictionary = spec.get("payload_schema", {})
	_ok(_canon(ps.get("required", [])) == _canon(["region_id", "project_type", "client_key"]), "t01.10 payload required 三字段", _canon(ps.get("required", [])))
	_ok(bool(ps.get("additionalProperties", true)) == false, "t01.11 payload additionalProperties=false", str(ps.get("additionalProperties", "missing")))
	var props: Dictionary = ps.get("properties", {})
	var keys: Array = props.keys()
	keys.sort()
	_ok(_canon(keys) == _canon(["client_key", "project_type", "region_id"]), "t01.12 payload 只允许三字段", _canon(keys))
	_ok(_canon(props.get("project_type", {}).get("enum", [])) == _canon(["granary"]), "t01.13 project_type enum 仅 granary", _canon(props.get("project_type", {})))
	var wm = b["works_module"]
	_ok(wm.handlers().keys() == ["works_start"], "t01.14 works 模块只暴露 works_start 一个意图", _canon(wm.handlers().keys()))


# ================================================================
# t02 默认夹具开工 → INSUFFICIENT_GOODS（状态不变）
# ================================================================
func _t02() -> void:
	print("[n1w] t02 默认夹具(grain=0)开工 → INSUFFICIENT_GOODS 且状态不变")
	var b: Dictionary = _fresh(0)
	var s = b["session"]
	var gw = b["gateway"]
	var budget = b["budget_module"]
	var core_before: String = _state_core(s)
	var rc: Dictionary = _ws(gw, "def-k1", "def-r1")
	_ok(not bool(rc.get("ok", true)), "t02.1 默认夹具开工被拒", _canon({"code": rc.get("code", ""), "status": rc.get("status", "")}))
	_ok(str(rc.get("code", "")) == "INSUFFICIENT_GOODS", "t02.2 错误码 INSUFFICIENT_GOODS", str(rc.get("code", "")))
	_ok(str(rc.get("status", "")) == "rejected" and str(rc.get("source", "")) == "gateway", "t02.3 网关拒绝收据 status=rejected/source=gateway", _canon({"status": rc.get("status", ""), "source": rc.get("source", "")}))
	_ok(rc.get("effect", "x") == "" and (rc.get("before", {"a": 1}) as Dictionary).is_empty() and (rc.get("after", {"a": 1}) as Dictionary).is_empty(), "t02.4 拒绝收据 effect/before/after 为空形", _canon({"effect": rc.get("effect", ""), "before": rc.get("before", {}), "after": rc.get("after", {})}))
	_ok(_state_core(s) == core_before, "t02.5 拒绝前后 economy/modules（预算/国库粮/works）不变", "state changed")
	_ok(_grain(s) == 0, "t02.6 国库粮仍为 0", str(_grain(s)))
	_ok(int(budget.public_works_available(RID_QX)) == 1200, "t02.7 公共工程额度仍 1200", str(budget.public_works_available(RID_QX)))
	_ok(_wledger(s).is_empty() and _wevents(s).is_empty() and (_wv(s).get("idem", {}) as Dictionary).is_empty(), "t02.8 works 账本/事件/幂等表为空", _canon(_wv(s)))
	_ok(int((_wv(s).get("next_project_seq", -1))) == 1, "t02.9 被拒不消耗 project 序号", str(_wv(s).get("next_project_seq", "missing")))
	_ok((_wv(s).get("active_by_region", {}) as Dictionary).get(RID_QX, {"x": 1}) == {}, "t02.10 无 active", _canon(_wv(s).get("active_by_region", {}).get(RID_QX, "missing")))


# ================================================================
# t03 真实常量路径（60/200/120）与自定义夹具只改初始粮
# ================================================================
func _t03() -> void:
	print("[n1w] t03 真实常量 60/200/120 成功路径 + 自定义夹具仅改初始粮")
	var w4d: Dictionary = (_fx_default.get("w4_tables", {}) as Dictionary).duplicate(true)
	var custom: Dictionary = _fresh(3000)
	_ok(bool(custom.get("ok", false)), "t03.1 自定义初始粮夹具构建会话 ok", str(custom.get("code", "")))
	var fx_custom: Dictionary = custom["fx"]
	var w4c: Dictionary = (fx_custom.get("w4_tables", {}) as Dictionary).duplicate(true)
	# 把自定义夹具的初始粮改回默认值后，其余 W4 表应与默认完全一致（证明只改了两处初始粮）
	w4c["w4_fiscal_params"]["initial_treasury_grain_he"] = w4d["w4_fiscal_params"]["initial_treasury_grain_he"]
	w4c["w4_initial_treasury"]["initial_treasury_grain_he"] = w4d["w4_initial_treasury"]["initial_treasury_grain_he"]
	_ok(_canon(w4c.get("w4_fiscal_params", {})) == _canon(w4d.get("w4_fiscal_params", {})), "t03.2 自定义夹具 fiscal_params 仅改 initial_treasury_grain_he", "diff")
	_ok(_canon(w4c.get("w4_initial_treasury", {})) == _canon(w4d.get("w4_initial_treasury", {})), "t03.3 自定义夹具 initial_treasury 仅改 initial_treasury_grain_he", "diff")
	var other_keys_equal := true
	var kd: Array = w4d.keys()
	for k in kd:
		if str(k) == "w4_fiscal_params" or str(k) == "w4_initial_treasury":
			continue
		if _canon(w4d[k]) != _canon((fx_custom.get("w4_tables", {}) as Dictionary).get(k, null)):
			other_keys_equal = false
	if (fx_custom.get("w4_tables", {}) as Dictionary).size() != w4d.size():
		other_keys_equal = false
	_ok(other_keys_equal, "t03.4 自定义夹具其余 W4 表（含预算默认值）与默认一致", "diff")
	var s = custom["session"]
	var gw = custom["gateway"]
	_ok(_grain(s) == 3000, "t03.5 自定义夹具初始国库粮=3000", str(_grain(s)))
	var rm: Dictionary = s.read_model()
	_ok(_canon(rm.get("works", {}).get("constants", {})) == _canon(EXPECTED_CONSTANTS), "t03.6 成功路径规则常量仍为真实 60/200/120", _canon(rm.get("works", {}).get("constants", {})))
	var rc: Dictionary = _ws(gw, "real-k1", "real-r1")
	_ok(bool(rc.get("ok", false)) and str(rc.get("code", "")) == "WORKS_STARTED", "t03.7 真实常量下开工成功 WORKS_STARTED", _canon({"ok": rc.get("ok", ""), "code": rc.get("code", "")}))
	var eff: Dictionary = rc.get("effect", {})
	_ok(int(eff.get("cost_budget_qian", -1)) == 200, "t03.8 扣预算 200 钱/级", str(eff.get("cost_budget_qian", "missing")))
	_ok(int(eff.get("cost_grain_he", -1)) == 120, "t03.9 扣国库粮 120 合/级", str(eff.get("cost_grain_he", "missing")))
	_ok(int(eff.get("work_required", -1)) == 60, "t03.10 每级 60 工日", str(eff.get("work_required", "missing")))
	var bef: Dictionary = rc.get("before", {})
	var aft: Dictionary = rc.get("after", {})
	_ok(int(bef.get("treasury_grain_he", -1)) - int(aft.get("treasury_grain_he", -1)) == 120, "t03.11 before/after 国库粮差=120", _canon({"b": bef.get("treasury_grain_he", ""), "a": aft.get("treasury_grain_he", "")}))
	_ok(int(bef.get("budget_available", -1)) - int(aft.get("budget_available", -1)) == 200, "t03.12 before/after 预算可用差=200", _canon({"b": bef.get("budget_available", ""), "a": aft.get("budget_available", "")}))
	_ok(int(eff.get("work_required", 0)) == int(EXPECTED_CONSTANTS["workdays_per_level"]) and int(eff.get("cost_budget_qian", 0)) == int(EXPECTED_CONSTANTS["cost_budget_qian_per_level"]) and int(eff.get("cost_grain_he", 0)) == int(EXPECTED_CONSTANTS["cost_grain_he_per_level"]), "t03.13 扣费/工日与真实常量文件一致", _canon(eff))


# ================================================================
# t04 0→1→2→3 全流程 + 满级后 MAX_LEVEL
# ================================================================
func _t04() -> void:
	print("[n1w] t04 0→1→2→3 全流程 + 满级后 MAX_LEVEL")
	var b: Dictionary = _fresh(3000)
	var s = b["session"]
	var gw = b["gateway"]
	var rc1: Dictionary = _ws(gw, "flow-k1", "flow-r1")
	_ok(bool(rc1.get("ok", false)) and int(rc1.get("effect", {}).get("level_before", -1)) == 0 and int(rc1.get("effect", {}).get("level_target", -1)) == 1, "t04.1 1 级开工 ok（0→1）", _canon(rc1.get("effect", {})))
	var r1: Dictionary = s.run_day()
	_ok(bool(r1.get("ok", false)) and (r1.get("module_errors", []) as Array).is_empty(), "t04.2 1 级完工 run_day 无 module_errors", _canon(r1.get("module_errors", [])))
	_ok(int(_wv(s).get("levels", {}).get(RID_QX, -1)) == 1 and int(_wv(s).get("capacity_bonus", {}).get(RID_QX, -1)) == 600, "t04.3 等级 1 容量加成 600", _canon({"levels": _wv(s).get("levels", {}), "cap": _wv(s).get("capacity_bonus", {})}))
	_ok(_advance_to(s, DEF_YEAR, 2, 1), "t04.4 推进到 2/1", _ymd(s))
	var rc2: Dictionary = _ws(gw, "flow-k2", "flow-r2")
	_ok(bool(rc2.get("ok", false)) and int(rc2.get("effect", {}).get("level_before", -1)) == 1 and int(rc2.get("effect", {}).get("level_target", -1)) == 2, "t04.5 2 级开工 ok（1→2）", _canon(rc2.get("effect", {})))
	var r2: Dictionary = s.run_day()
	_ok(bool(r2.get("ok", false)) and (r2.get("module_errors", []) as Array).is_empty(), "t04.6 2 级完工 run_day ok", _canon(r2.get("module_errors", [])))
	_ok(int(_wv(s).get("levels", {}).get(RID_QX, -1)) == 2 and int(_wv(s).get("capacity_bonus", {}).get(RID_QX, -1)) == 1200, "t04.7 等级 2 容量加成 1200", _canon({"levels": _wv(s).get("levels", {}), "cap": _wv(s).get("capacity_bonus", {})}))
	_ok(_advance_to(s, DEF_YEAR, 10, 1), "t04.8 推进到 10/1", _ymd(s))
	var rc3: Dictionary = _ws(gw, "flow-k3", "flow-r3")
	_ok(bool(rc3.get("ok", false)) and int(rc3.get("effect", {}).get("level_before", -1)) == 2 and int(rc3.get("effect", {}).get("level_target", -1)) == 3, "t04.9 3 级开工 ok（2→3）", _canon(rc3.get("effect", {})))
	var r3: Dictionary = s.run_day()
	_ok(bool(r3.get("ok", false)) and (r3.get("module_errors", []) as Array).is_empty(), "t04.10 3 级完工 run_day ok", _canon(r3.get("module_errors", [])))
	_ok(int(_wv(s).get("levels", {}).get(RID_QX, -1)) == 3 and int(_wv(s).get("capacity_bonus", {}).get(RID_QX, -1)) == 1800, "t04.11 满级 3 容量加成 1800", _canon({"levels": _wv(s).get("levels", {}), "cap": _wv(s).get("capacity_bonus", {})}))
	var core_before: String = _state_core(s)
	var rc4: Dictionary = _ws(gw, "flow-k4", "flow-r4")
	_ok(not bool(rc4.get("ok", true)) and str(rc4.get("code", "")) == "MAX_LEVEL", "t04.12 满级后再开工 → MAX_LEVEL", _canon({"ok": rc4.get("ok", ""), "code": rc4.get("code", "")}))
	_ok(_state_core(s) == core_before, "t04.13 MAX_LEVEL 拒绝不改状态", "changed")
	var bv: Dictionary = b["budget_module"].budget_view()
	_ok(int((bv.get("claimed", {}) as Dictionary).get(RID_QX, -1)) == 600, "t04.14 三级共认领预算 600", str((bv.get("claimed", {}) as Dictionary).get(RID_QX, "missing")))
	_ok(_grain(s) == 3000 - 360, "t04.15 三级共扣国库粮 360", str(_grain(s)))
	_ok(_count_wkind(s, "works_start") == 3 and _count_wkind(s, "works_completed") == 3, "t04.16 works 账本 3 开工 + 3 完工", _canon({"start": _count_wkind(s, "works_start"), "done": _count_wkind(s, "works_completed")}))


# ================================================================
# t05 有 active 再开工 → ALREADY_ACTIVE
# ================================================================
func _t05() -> void:
	print("[n1w] t05 有 active 再开工 → ALREADY_ACTIVE")
	var b: Dictionary = _fresh(3000)
	var s = b["session"]
	var gw = b["gateway"]
	var rc1: Dictionary = _ws(gw, "act-k1", "act-r1")
	_ok(bool(rc1.get("ok", false)), "t05.1 首次开工 ok", _canon({"code": rc1.get("code", "")}))
	var core_before: String = _state_core(s)
	var rc2: Dictionary = _ws(gw, "act-k2", "act-r2")
	_ok(not bool(rc2.get("ok", true)) and str(rc2.get("code", "")) == "ALREADY_ACTIVE", "t05.2 在建再开工 → ALREADY_ACTIVE", _canon({"ok": rc2.get("ok", ""), "code": rc2.get("code", ""), "status": rc2.get("status", "")}))
	_ok(_state_core(s) == core_before, "t05.3 ALREADY_ACTIVE 拒绝不改状态", "changed")
	_ok(rc2.get("effect", "x") == "" and (rc2.get("before", {"a": 1}) as Dictionary).is_empty(), "t05.4 拒绝收据 effect/before 为空形", _canon({"effect": rc2.get("effect", ""), "before": rc2.get("before", {})}))
	_ok(_count_wkind(s, "works_start") == 1, "t05.5 works_start 账本仍 1 条", str(_count_wkind(s, "works_start")))
	_ok(_count_fiscal_kind(s, "works_grain_deduct") == 1 and _grain(s) == 2880, "t05.6 扣粮 1 次且国库粮仍 2880", _canon({"cnt": _count_fiscal_kind(s, "works_grain_deduct"), "grain": _grain(s)}))
	_ok(int(b["budget_module"].budget_view().get("claimed", {}).get(RID_QX, -1)) == 200, "t05.7 预算认领仍 200", str(b["budget_module"].budget_view().get("claimed", {}).get(RID_QX, "missing")))
	_ok(_ok_receipts_of(s, "works_start").size() == 1 and _receipts_of(s, "works_start").size() == 2, "t05.8 works_start 收据：成功 1 条 + 网关拒绝收据 1 条", _canon({"ok": _ok_receipts_of(s, "works_start").size(), "all": _receipts_of(s, "works_start").size()}))


# ================================================================
# t06 16 日窗口关闭 → WORKS_WINDOW_CLOSED
# ================================================================
func _t06() -> void:
	print("[n1w] t06 16 日窗口关闭 → WORKS_WINDOW_CLOSED")
	var b: Dictionary = _fresh(3000)
	var s = b["session"]
	var gw = b["gateway"]
	_ok(_advance_to(s, DEF_YEAR, 1, 16), "t06.1 推进到 1/16", _ymd(s))
	var core_before: String = _state_core(s)
	var rc: Dictionary = _ws(gw, "win-k1", "win-r1")
	_ok(not bool(rc.get("ok", true)) and str(rc.get("code", "")) == "WORKS_WINDOW_CLOSED", "t06.2 16 日开工 → WORKS_WINDOW_CLOSED", _canon({"ok": rc.get("ok", ""), "code": rc.get("code", ""), "status": rc.get("status", "")}))
	_ok(_state_core(s) == core_before, "t06.3 窗口拒绝不改状态", "changed")
	_ok((_wv(s).get("active_by_region", {}) as Dictionary).get(RID_QX, {"x": 1}) == {} and _wledger(s).is_empty(), "t06.4 无 active 且 works 账本空", _canon(_wv(s)))
	# 直调 handler 同判（不经 gateway schema）→ 同码
	var hres: Dictionary = s.call_handler("works_start", "ai", _works_payload(RID_QX, "granary", "win-k2"), {})
	_ok(not bool(hres.get("ok", true)) and str(hres.get("code", "")) == "WORKS_WINDOW_CLOSED", "t06.5 直接 handler 在 16 日也 → WORKS_WINDOW_CLOSED", str(hres.get("code", "")))
	# 15 日边界仍可开工（新会话）
	var b2: Dictionary = _fresh(3000)
	var s2 = b2["session"]
	_ok(_advance_to(s2, DEF_YEAR, 1, 15), "t06.6 另一会话推进到 1/15", _ymd(s2))
	var rc15: Dictionary = _ws(b2["gateway"], "win15-k1", "win15-r1")
	_ok(bool(rc15.get("ok", false)) and str(rc15.get("code", "")) == "WORKS_STARTED", "t06.7 15 日边界可开工", _canon({"ok": rc15.get("ok", ""), "code": rc15.get("code", "")}))


# ================================================================
# t07 未知地区 → UNKNOWN_REGION
# ================================================================
func _t07() -> void:
	print("[n1w] t07 未知地区 → UNKNOWN_REGION")
	var b: Dictionary = _fresh(3000)
	var s = b["session"]
	var gw = b["gateway"]
	var core_before: String = _state_core(s)
	var rc: Dictionary = _ws(gw, "unk-k1", "unk-r1", "no_such_region")
	_ok(not bool(rc.get("ok", true)) and str(rc.get("code", "")) == "UNKNOWN_REGION", "t07.1 未知地区 → UNKNOWN_REGION", _canon({"ok": rc.get("ok", ""), "code": rc.get("code", ""), "status": rc.get("status", "")}))
	_ok(_state_core(s) == core_before, "t07.2 UNKNOWN_REGION 拒绝不改状态", "changed")
	var hres: Dictionary = s.call_handler("works_start", "ai", _works_payload("no_such_region", "granary", "unk-k2"), {})
	_ok(not bool(hres.get("ok", true)) and str(hres.get("code", "")) == "UNKNOWN_REGION", "t07.3 直接 handler 同码", str(hres.get("code", "")))
	_ok(_wledger(s).is_empty() and _grain(s) == 3000, "t07.4 无账本且国库粮仍 3000", _canon({"ledger": _wledger(s).size(), "grain": _grain(s)}))


# ================================================================
# t08 非法 project_type → INVALID_PROJECT_TYPE / 网关 schema INVALID_PAYLOAD
# ================================================================
func _t08() -> void:
	print("[n1w] t08 非法 project_type：网关 schema=INVALID_PAYLOAD / handler=INVALID_PROJECT_TYPE")
	var b: Dictionary = _fresh(3000)
	var s = b["session"]
	var gw = b["gateway"]
	var core_before: String = _state_core(s)
	var rc_gw: Dictionary = _ws(gw, "badtype-k1", "badtype-r1", RID_QX, "road")
	_ok(not bool(rc_gw.get("ok", true)) and str(rc_gw.get("code", "")) == "INVALID_PAYLOAD", "t08.1 网关层 project_type=road → schema INVALID_PAYLOAD", _canon({"ok": rc_gw.get("ok", ""), "code": rc_gw.get("code", "")}))
	_ok(_state_core(s) == core_before, "t08.2 网关 schema 拒绝不改状态", "changed")
	var hres: Dictionary = s.call_handler("works_start", "ai", _works_payload(RID_QX, "road", "badtype-k2"), {})
	_ok(not bool(hres.get("ok", true)) and str(hres.get("code", "")) == "INVALID_PROJECT_TYPE", "t08.3 直接 handler project_type=road → INVALID_PROJECT_TYPE", str(hres.get("code", "")))
	_ok(hres.get("status", "") == "rejected", "t08.4 handler 拒绝 status=rejected", str(hres.get("status", "")))
	_ok(str(hres.get("effect", "x")) == "" and (hres.get("before", {"a": 1}) as Dictionary).is_empty() and (hres.get("after", {"a": 1}) as Dictionary).is_empty(), "t08.5 handler 拒绝 effect/before/after 空形", _canon(hres))
	_ok(_state_core(s) == core_before, "t08.6 handler 拒绝后状态仍不变", "changed")
	# 空 project_type 也走网关 schema
	var rc_empty: Dictionary = _ws(gw, "badtype-k3", "badtype-r3", RID_QX, "")
	_ok(not bool(rc_empty.get("ok", true)) and str(rc_empty.get("code", "")) == "INVALID_PAYLOAD", "t08.7 空 project_type → 网关 INVALID_PAYLOAD", str(rc_empty.get("code", "")))
	# handler actor 兜底：非 ai/offline 直接调 → WORKS_ACTOR_NOT_ALLOWED
	var hres_actor: Dictionary = s.call_handler("works_start", "ui_destiny", _works_payload(RID_QX, "granary", "badtype-k4"), {})
	_ok(not bool(hres_actor.get("ok", true)) and str(hres_actor.get("code", "")) == "WORKS_ACTOR_NOT_ALLOWED", "t08.8 handler 直接调 actor=ui_destiny → WORKS_ACTOR_NOT_ALLOWED", str(hres_actor.get("code", "")))
	# 其余非法字段（缺 region_id / 多余字段）→ 网关 INVALID_PAYLOAD
	var rc_extra: Dictionary = gw.submit("ai", {"request_id": "badtype-r5", "kind": "works_start", "payload": {"region_id": RID_QX, "project_type": "granary", "client_key": "badtype-k5", "extra": 1}})
	_ok(not bool(rc_extra.get("ok", true)) and str(rc_extra.get("code", "")) == "INVALID_PAYLOAD", "t08.9 多余字段 → 网关 INVALID_PAYLOAD", str(rc_extra.get("code", "")))
	_ok(_state_core(s) == core_before, "t08.10 全部非法开工后状态不变", "changed")


# ================================================================
# t09 预算不足 INSUFFICIENT_BUDGET / 国库粮不足 INSUFFICIENT_GOODS（状态不变）
# ================================================================
func _t09() -> void:
	print("[n1w] t09 预算不足 INSUFFICIENT_BUDGET / 国库粮不足 INSUFFICIENT_GOODS")
	# (a) 预算不足：先用合法公共 API claim_public_works 占掉 1100，余 100 < 200
	var b: Dictionary = _fresh(3000)
	var s = b["session"]
	var gw = b["gateway"]
	var budget = b["budget_module"]
	var pre: Dictionary = budget.claim_public_works(RID_QX, 1100)
	_ok(bool(pre.get("ok", false)), "t09.0 预置：claim_public_works(1100) ok", str(pre.get("code", "")))
	_ok(int(budget.public_works_available(RID_QX)) == 100, "t09.1 预置后可用额度=100", str(budget.public_works_available(RID_QX)))
	var core_before: String = _state_core(s)
	var rc: Dictionary = _ws(gw, "bud-k1", "bud-r1")
	_ok(not bool(rc.get("ok", true)) and str(rc.get("code", "")) == "INSUFFICIENT_BUDGET", "t09.2 预算 100<200 → INSUFFICIENT_BUDGET", _canon({"ok": rc.get("ok", ""), "code": rc.get("code", ""), "status": rc.get("status", "")}))
	_ok(_state_core(s) == core_before, "t09.3 预算不足拒绝前后状态不变", "changed")
	_ok(int(budget.public_works_available(RID_QX)) == 100 and int(budget.budget_view().get("claimed", {}).get(RID_QX, -1)) == 1100, "t09.4 预算可用仍 100、已认领仍 1100", _canon({"avail": budget.public_works_available(RID_QX), "claimed": budget.budget_view().get("claimed", {})}))
	_ok(_grain(s) == 3000 and _wledger(s).is_empty() and (_wv(s).get("active_by_region", {}) as Dictionary).get(RID_QX, {"x": 1}) == {}, "t09.5 预算不足时国库粮仍 3000、works 账本空、无 active", _canon({"grain": _grain(s), "ledger": _wledger(s).size()}))
	_ok(_count_fiscal_kind(s, "works_grain_deduct") == 0, "t09.6 预算不足未写扣粮财政账本", str(_count_fiscal_kind(s, "works_grain_deduct")))
	# (b) 国库粮不足（默认夹具 0）
	var b0: Dictionary = _fresh(0)
	var s0 = b0["session"]
	var core0: String = _state_core(s0)
	var rc0: Dictionary = _ws(b0["gateway"], "goods-k1", "goods-r1")
	_ok(not bool(rc0.get("ok", true)) and str(rc0.get("code", "")) == "INSUFFICIENT_GOODS", "t09.7 国库粮 0<120 → INSUFFICIENT_GOODS", _canon({"ok": rc0.get("ok", ""), "code": rc0.get("code", "")}))
	_ok(_state_core(s0) == core0, "t09.8 国库粮不足拒绝前后状态不变", "changed")
	_ok(int(b0["budget_module"].public_works_available(RID_QX)) == 1200 and int(b0["budget_module"].budget_view().get("claimed", {}).get(RID_QX, 0)) == 0, "t09.9 国库粮不足时预算未被认领", _canon(b0["budget_module"].budget_view().get("claimed", {})))
	_ok(_grain(s0) == 0 and _wledger(s0).is_empty() and (_wv(s0).get("idem", {}) as Dictionary).is_empty(), "t09.10 国库粮不足时粮仍 0、works 账本/幂等空", _canon(_wv(s0)))
	_ok(_count_fiscal_kind(s0, "works_grain_deduct") == 0, "t09.11 国库粮不足未写扣粮财政账本", str(_count_fiscal_kind(s0, "works_grain_deduct")))
	# (c) 边界：粮 100（<120）拒；粮 120（=120）成功且扣到 0
	var b100: Dictionary = _fresh(100)
	var rc100: Dictionary = _ws(b100["gateway"], "goods-k2", "goods-r2")
	_ok(not bool(rc100.get("ok", true)) and str(rc100.get("code", "")) == "INSUFFICIENT_GOODS" and _grain(b100["session"]) == 100, "t09.12 国库粮 100<120 → INSUFFICIENT_GOODS，粮仍 100", _canon({"code": rc100.get("code", ""), "grain": _grain(b100["session"])}))
	var b120: Dictionary = _fresh(120)
	var rc120: Dictionary = _ws(b120["gateway"], "goods-k3", "goods-r3")
	_ok(bool(rc120.get("ok", false)) and str(rc120.get("code", "")) == "WORKS_STARTED" and _grain(b120["session"]) == 0, "t09.13 国库粮 120 恰好可开工，扣后国库粮 0", _canon({"code": rc120.get("code", ""), "grain": _grain(b120["session"])}))
	_ok(int(rc120.get("effect", {}).get("grain_deduct", {}).get("treasury_grain_after", -1)) == 0, "t09.14 恰好 120 时 effect.grain_deduct.treasury_grain_after=0", _canon(rc120.get("effect", {})))


# ================================================================
# t10 成功后同地区再开工（无 client_key 复用）→ ALREADY_ACTIVE，状态不变
# ================================================================
func _t10() -> void:
	print("[n1w] t10 成功开工后同地区再开工（新 key）→ ALREADY_ACTIVE 且不重复扣")
	var b: Dictionary = _fresh(3000)
	var s = b["session"]
	var gw = b["gateway"]
	var rc1: Dictionary = _ws(gw, "re-k1", "re-r1")
	_ok(bool(rc1.get("ok", false)), "t10.1 首次开工 ok", str(rc1.get("code", "")))
	_ok(_grain(s) == 2880 and int(b["budget_module"].budget_view().get("claimed", {}).get(RID_QX, -1)) == 200, "t10.2 首次开工后粮 2880/认领 200", _canon({"grain": _grain(s), "claimed": b["budget_module"].budget_view().get("claimed", {})}))
	var core_before: String = _state_core(s)
	var rc2: Dictionary = _ws(gw, "re-k2", "re-r2")
	_ok(not bool(rc2.get("ok", true)) and str(rc2.get("code", "")) == "ALREADY_ACTIVE", "t10.3 新 key 再开工 → ALREADY_ACTIVE", _canon({"ok": rc2.get("ok", ""), "code": rc2.get("code", "")}))
	_ok(_state_core(s) == core_before, "t10.4 ALREADY_ACTIVE 拒绝前后状态不变（无二次扣款/扣粮）", "changed")
	_ok(_grain(s) == 2880 and int(b["budget_module"].budget_view().get("claimed", {}).get(RID_QX, -1)) == 200, "t10.5 粮 2880、认领 200 均未变", _canon({"grain": _grain(s), "claimed": b["budget_module"].budget_view().get("claimed", {})}))
	_ok(_count_wkind(s, "works_start") == 1 and _count_fiscal_kind(s, "works_grain_deduct") == 1, "t10.6 works_start 账本 1 条、扣粮财政账本 1 条", _canon({"ws": _count_wkind(s, "works_start"), "gd": _count_fiscal_kind(s, "works_grain_deduct")}))
	_ok(_ok_receipts_of(s, "works_start").size() == 1 and _receipts_of(s, "works_start").size() == 2, "t10.7 works_start 收据：成功仍 1 条（另有 1 条 ALREADY_ACTIVE 拒绝收据）", _canon({"ok": _ok_receipts_of(s, "works_start").size(), "all": _receipts_of(s, "works_start").size()}))


# ================================================================
# t11 校验顺序（设计 §6.2 固定顺序）：第 10 步预算额度先于第 11 步国库粮；拒绝不得产生部分副作用
# ================================================================
func _t11() -> void:
	print("[n1w] t11 校验顺序：预算/粮都不足 → 先报 INSUFFICIENT_BUDGET（第 10 步先于第 11 步），不产生部分副作用")
	var b: Dictionary = _fresh(0)
	var s = b["session"]
	var gw = b["gateway"]
	var budget = b["budget_module"]
	var pre: Dictionary = budget.claim_public_works(RID_QX, 1100)
	_ok(bool(pre.get("ok", false)), "t11.1 预置预算 claim(1100) ok", str(pre.get("code", "")))
	var core_before: String = _state_core(s)
	var rc: Dictionary = _ws(gw, "ord-k1", "ord-r1")
	_ok(not bool(rc.get("ok", true)) and str(rc.get("code", "")) == "INSUFFICIENT_BUDGET", "t11.2 预算/粮都不足 → INSUFFICIENT_BUDGET（§6.2 第 10 步先于第 11 步）", _canon({"ok": rc.get("ok", ""), "code": rc.get("code", ""), "status": rc.get("status", "")}))
	_ok(_state_core(s) == core_before, "t11.3 拒绝后状态不变", "changed")
	_ok(int(budget.public_works_available(RID_QX)) == 100 and _grain(s) == 0, "t11.4 预算可用仍 100、粮仍 0", _canon({"avail": budget.public_works_available(RID_QX), "grain": _grain(s)}))
	_ok(_wledger(s).is_empty() and (_wv(s).get("active_by_region", {}) as Dictionary).get(RID_QX, {"x": 1}) == {}, "t11.5 works 未写入任何账本/active", _canon(_wv(s)))
	# 预算足、粮不足 → 第 11 步才报 INSUFFICIENT_GOODS，且不改预算/粮/works
	var b2: Dictionary = _fresh(0)
	var s2 = b2["session"]
	var core2: String = _state_core(s2)
	var rc2: Dictionary = _ws(b2["gateway"], "ord-k2", "ord-r2")
	_ok(not bool(rc2.get("ok", true)) and str(rc2.get("code", "")) == "INSUFFICIENT_GOODS" and _grain(s2) == 0 and int(b2["budget_module"].public_works_available(RID_QX)) == 1200 and int(b2["budget_module"].budget_view().get("claimed", {}).get(RID_QX, -1)) == 0, "t11.6 预算足/粮 0 → INSUFFICIENT_GOODS，预算未认领、粮仍 0", _canon({"code": rc2.get("code", ""), "avail": b2["budget_module"].public_works_available(RID_QX), "claimed": b2["budget_module"].budget_view().get("claimed", {}), "grain": _grain(s2)}))
	_ok(_state_core(s2) == core2 and _wledger(s2).is_empty() and _count_fiscal_kind(s2, "works_grain_deduct") == 0, "t11.7 粮不足拒绝前后状态不变、无账本", "changed")


# ================================================================
# t12 成功：预算/粮/账本/收据/读模型 一致（§5-§7）
# ================================================================
func _t12() -> void:
	print("[n1w] t12 成功开工：预算/国库粮/财政账本/works 账本/收据/读模型 一致")
	var b: Dictionary = _fresh(3000)
	var s = b["session"]
	var gw = b["gateway"]
	var budget = b["budget_module"]
	var cash_before: int = int(_fv(s).get("treasury_cash_qian", 0))
	var ledger_count_before: int = int(_fv(s).get("ledger_count", 0))
	var rc: Dictionary = _ws(gw, "rec-k1", "rec-r1")
	_ok(bool(rc.get("ok", false)) and str(rc.get("code", "")) == "WORKS_STARTED" and str(rc.get("status", "")) == "submitted", "t12.1 收据 ok/status=submitted/code=WORKS_STARTED", _canon({"ok": rc.get("ok", ""), "status": rc.get("status", ""), "code": rc.get("code", "")}))
	var eff: Dictionary = rc.get("effect", {})
	_ok(str(eff.get("kind", "")) == "works_start" and str(eff.get("region_id", "")) == RID_QX and str(eff.get("project_type", "")) == "granary", "t12.2 effect 基本字段", _canon(eff))
	_ok(str(eff.get("project_id", "")) == "wrk-000001", "t12.3 project_id=wrk-000001", str(eff.get("project_id", "")))
	_ok(int(eff.get("level_before", -1)) == 0 and int(eff.get("level_target", -1)) == 1 and int(eff.get("work_required", -1)) == 60, "t12.4 level_before=0/level_target=1/work_required=60", _canon({"lb": eff.get("level_before", ""), "lt": eff.get("level_target", ""), "wr": eff.get("work_required", "")}))
	_ok(int(eff.get("cost_budget_qian", -1)) == 200 and int(eff.get("cost_grain_he", -1)) == 120, "t12.5 cost 200 钱 / 120 合", _canon({"b": eff.get("cost_budget_qian", ""), "g": eff.get("cost_grain_he", "")}))
	var bc: Dictionary = eff.get("budget_claim", {})
	_ok(str(bc.get("category", "")) == "public_works" and int(bc.get("claimed_qian", -1)) == 200 and int(bc.get("available_after", -1)) == 1000, "t12.6 effect.budget_claim 一致", _canon(bc))
	var gd: Dictionary = eff.get("grain_deduct", {})
	_ok(str(gd.get("account", "")) == "fiscal_v1.treasury_grain_he" and int(gd.get("amount_he", -1)) == 120 and int(gd.get("treasury_grain_after", -1)) == 2880, "t12.7 effect.grain_deduct 一致", _canon(gd))
	var st: Dictionary = eff.get("started_tick", {})
	_ok(int(st.get("year", 0)) == DEF_YEAR and int(st.get("month", 0)) == 1 and int(st.get("day", 0)) == 1, "t12.8 started_tick = 1/1", _canon(st))
	var bef: Dictionary = rc.get("before", {})
	var aft: Dictionary = rc.get("after", {})
	_ok(int(bef.get("window_day", -1)) == 1 and int(bef.get("budget_available", -1)) == 1200 and int(bef.get("treasury_grain_he", -1)) == 3000 and bef.get("active", true) == false, "t12.9 before 快照一致", _canon(bef))
	_ok(int(aft.get("budget_available", -1)) == 1000 and int(aft.get("treasury_grain_he", -1)) == 2880 and aft.get("active", false) == true and str(aft.get("project_id", "")) == "wrk-000001", "t12.10 after 快照一致", _canon(aft))
	_ok(int(aft.get("levels", {}).get(RID_QX, -1)) == 0, "t12.11 开工不升级（level 仍 0）", _canon(aft.get("levels", {})))
	var rres: Dictionary = rc.get("result", {})
	_ok(bool(rres.get("ok", false)) and str(rres.get("code", "")) == "WORKS_STARTED" and rres.get("works_started", false) == true and str(rres.get("project_id", "")) == "wrk-000001" and str(rres.get("region_id", "")) == RID_QX, "t12.12 result 摘要一致", _canon(rres))
	_ok(int(rres.get("level_target", -1)) == 1 and int(rres.get("work_required", -1)) == 60 and int(rres.get("budget_available_after", -1)) == 1000 and int(rres.get("treasury_grain_after", -1)) == 2880, "t12.13 result 数值一致", _canon(rres))
	# 预算模块
	var bv: Dictionary = budget.budget_view()
	_ok(int((bv.get("claimed", {}) as Dictionary).get(RID_QX, -1)) == 200, "t12.14 budget_view.claimed=200", _canon(bv.get("claimed", {})))
	_ok(int(budget.public_works_available(RID_QX)) == 1000, "t12.15 public_works_available=1000", str(budget.public_works_available(RID_QX)))
	var bl: Array = bv.get("ledger", [])
	var blast: Dictionary = bl[bl.size() - 1] if bl.size() > 0 else {}
	_ok(str(blast.get("kind", "")) == "claim_public_works" and str(blast.get("region_id", "")) == RID_QX and int(blast.get("amount_qian", -1)) == 200 and int(blast.get("remaining", -1)) == 1000, "t12.16 预算账本 claim_public_works 200 余 1000", _canon(blast))
	# 财务
	_ok(_grain(s) == 2880, "t12.17 fiscal_view.treasury_grain_he=2880", str(_grain(s)))
	_ok(int(_fv(s).get("treasury_cash_qian", -1)) == cash_before, "t12.18 不另扣 treasury_cash_qian", str(_fv(s).get("treasury_cash_qian", "missing")))
	_ok(int(_fv(s).get("ledger_count", 0)) - ledger_count_before == 1, "t12.19 财政账本 +1 条", str(int(_fv(s).get("ledger_count", 0)) - ledger_count_before))
	var fl: Array = _fiscal_ledger(s)
	var flast: Dictionary = fl[fl.size() - 1] if fl.size() > 0 else {}
	_ok(str(flast.get("kind", "")) == "works_grain_deduct" and str(flast.get("region_id", "")) == RID_QX and int(flast.get("amount_he", -1)) == 120 and int(flast.get("treasury_grain_after", -1)) == 2880 and int(flast.get("seq", -1)) == int(gd.get("ledger_seq", -2)), "t12.20 财政账本 works_grain_deduct 与 effect 一致", _canon(flast))
	# works 账本
	var wl: Array = _wledger(s)
	var wlast: Dictionary = wl[wl.size() - 1] if wl.size() > 0 else {}
	_ok(str(wlast.get("kind", "")) == "works_start" and int(wlast.get("seq", -1)) == 1 and str(wlast.get("project_id", "")) == "wrk-000001" and int(wlast.get("cost_budget_qian", -1)) == 200 and int(wlast.get("cost_grain_he", -1)) == 120 and int(wlast.get("treasury_grain_after", -1)) == 2880 and int(wlast.get("budget_claimed_after", -1)) == 200, "t12.21 works 账本 works_start 明细一致", _canon(wlast))
	_ok(int(_last_wkind(s, "works_start").get("budget_claimed_after", -1)) == 200 and int(budget.budget_view().get("claimed", {}).get(RID_QX, -1)) == 200, "t12.22 works 账本 budget_claimed_after=200 与预算视图 claimed=200 一致", _canon({"entry": _last_wkind(s, "works_start").get("budget_claimed_after", "missing"), "view": budget.budget_view().get("claimed", {})}))
	# ReadModel
	var rm: Dictionary = s.read_model()
	_ok(int(rm.get("headline", {}).get("works_public_works_remaining_qian_total", -1)) == _sum_dict(rm.get("works", {}).get("public_works_remaining", {})) and _sum_dict(rm.get("works", {}).get("public_works_remaining", {})) == 9400, "t12.23 headline 公共工程剩余合计=9400 且等于明细和", _canon(rm.get("headline", {}).get("works_public_works_remaining_qian_total", "missing")))
	_ok(int(rm.get("works", {}).get("public_works_remaining", {}).get(RID_QX, -1)) == 1000, "t12.24 ReadModel works.public_works_remaining[RID_QX]=1000", _canon(rm.get("works", {}).get("public_works_remaining", {})))
	_ok(int(rm.get("finance", {}).get("fiscal", {}).get("treasury_grain_he", -1)) == 2880, "t12.25 ReadModel finance.fiscal.treasury_grain_he=2880", _canon(rm.get("finance", {}).get("fiscal", {}).get("treasury_grain_he", "missing")))
	_ok(int(rm.get("finance", {}).get("budget", {}).get("public_works_available", {}).get(RID_QX, -1)) == 1000 and int(rm.get("finance", {}).get("budget", {}).get("claimed", {}).get(RID_QX, -1)) == 200, "t12.26 ReadModel finance.budget.claimed/public_works_available 一致", _canon({"claimed": rm.get("finance", {}).get("budget", {}).get("claimed", {}), "avail": rm.get("finance", {}).get("budget", {}).get("public_works_available", {})}))
	_ok(int(rm.get("headline", {}).get("treasury_grain_total", -1)) == 2880, "t12.27 headline 国库粮合计=2880", str(rm.get("headline", {}).get("treasury_grain_total", "missing")))
	_ok(_canon(rm.get("finance", {}).get("works", {})) == _canon(rm.get("works", {})), "t12.28 finance.works 与顶层 works 段一致", "diff")
	var rcnt: int = _receipts_of(s, "works_start").size()
	_ok(rcnt == 1 and str(rc.get("receipt_id", "")) == "rcpt-000001", "t12.29 收据 rcpt-000001 且 works_start 成功收据 1 条", _canon({"cnt": rcnt, "rid": rc.get("receipt_id", "")}))
	_ok(str(rc.get("actor", "")) == "ai" and str(rc.get("kind", "")) == "works_start" and str(rc.get("source", "")) == "gateway" and str(rc.get("request_id", "")) == "rec-r1", "t12.30 收据 actor/kind/source/request_id 一致", _canon({"actor": rc.get("actor", ""), "kind": rc.get("kind", ""), "source": rc.get("source", ""), "request_id": rc.get("request_id", "")}))
	_ok(str(rc.get("idempotent_replay", "x")) == "false", "t12.31 首次提交 idempotent_replay=false", str(rc.get("idempotent_replay", "missing")))
	_ok(_canon(rc.get("tick", {})) == _canon(s.clock_snapshot()), "t12.32 收据 tick = 提交时 clock", _canon(rc.get("tick", {})) + " vs " + _canon(s.clock_snapshot()))


# ================================================================
# t13 收据三时相 + 幂等/序号
# ================================================================
func _t13() -> void:
	print("[n1w] t13 收据三时相 before/after/result 与回放形态")
	var b: Dictionary = _fresh(3000)
	var s = b["session"]
	var gw = b["gateway"]
	var rc1: Dictionary = _ws(gw, "rcpt-k1", "rcpt-r1")
	_ok(bool(rc1.get("ok", false)) and str(rc1.get("status", "")) == "submitted", "t13.1 首单 ok/status=submitted", _canon({"ok": rc1.get("ok", ""), "status": rc1.get("status", "")}))
	_ok(str(rc1.get("code", "")) == "WORKS_STARTED" and str(rc1.get("source", "")) == "gateway" and str(rc1.get("actor", "")) == "ai", "t13.2 code/source/actor", _canon({"code": rc1.get("code", ""), "source": rc1.get("source", ""), "actor": rc1.get("actor", "")}))
	_ok((rc1.get("before", {}) as Dictionary).size() > 0 and (rc1.get("after", {}) as Dictionary).size() > 0 and (rc1.get("result", {}) as Dictionary).size() > 0, "t13.3 三时相 before/after/result 非空", _canon({"b": (rc1.get("before", {}) as Dictionary).size(), "a": (rc1.get("after", {}) as Dictionary).size(), "r": (rc1.get("result", {}) as Dictionary).size()}))
	_ok(str(rc1.get("message", "")) != "" and rc1.get("message", "") != null, "t13.4 收据 message 非空", str(rc1.get("message", "")))
	var rid1: String = str(rc1.get("receipt_id", ""))
	var ok_fmt: bool = rid1.begins_with("rcpt-") and rid1.length() == 11 and rid1.substr(5).is_valid_int()
	_ok(ok_fmt, "t13.5 收据号格式 rcpt-NNNNNN", rid1)
	_ok(rc1.has("payload_digest") and str(rc1.get("payload_digest", "")) != "", "t13.6 收据带 payload_digest", str(rc1.get("payload_digest", "missing")))
	var rc2: Dictionary = _ws(gw, "rcpt-k2", "rcpt-r2", RID2)
	_ok(bool(rc2.get("ok", false)) and str(rc2.get("effect", {}).get("project_id", "")) == "wrk-000002", "t13.7 第二地区开工 ok 且 project_id=wrk-000002", _canon({"ok": rc2.get("ok", ""), "pid": rc2.get("effect", {}).get("project_id", "")}))
	_ok(str(rc2.get("receipt_id", "")) == "rcpt-000002", "t13.8 第二张收据 rcpt-000002（单调递增）", str(rc2.get("receipt_id", "")))
	_ok(_receipts_of(s, "works_start").size() == 2 and bool(_receipts_of(s, "works_start")[1].get("ok", false)), "t13.9 收据账本保留 2 条成功收据", str(_receipts_of(s, "works_start").size()))
	_ok(int(b["budget_module"].budget_view().get("claimed", {}).get(RID2, -1)) == 200 and int(b["budget_module"].public_works_available(RID2)) == 1000, "t13.10 第二地区预算认领 200/余 1000", _canon({"c": b["budget_module"].budget_view().get("claimed", {}), "a": b["budget_module"].public_works_available(RID2)}))
	_ok(_grain(s) == 3000 - 240 and _count_fiscal_kind(s, "works_grain_deduct") == 2, "t13.11 两次扣粮共 240、财政账本 2 条", _canon({"grain": _grain(s), "cnt": _count_fiscal_kind(s, "works_grain_deduct")}))
	_ok(_wevents(s).is_empty() and _count_wkind(s, "works_completed") == 0, "t13.12 开工不触发完工事件", _canon({"events": _wevents(s).size(), "done": _count_wkind(s, "works_completed")}))


# ================================================================
# t14 同 client_key 同 digest 幂等（网关层/模块层），不二次扣，不重复完工/进度
# ================================================================
func _t14() -> void:
	print("[n1w] t14 同 client_key 同 digest 幂等：网关回放 + 模块回放（换 request_id）+ 跨日跨等级回放")
	var b: Dictionary = _fresh(3000)
	var s = b["session"]
	var gw = b["gateway"]
	var budget = b["budget_module"]
	var env: Dictionary = {"request_id": "idem-r1", "kind": "works_start", "payload": _works_payload(RID_QX, "granary", "idem-k1")}
	var rc1: Dictionary = gw.submit("ai", env)
	_ok(bool(rc1.get("ok", false)) and str(rc1.get("code", "")) == "WORKS_STARTED" and str(rc1.get("effect", {}).get("project_id", "")) == "wrk-000001", "t14.1 首单成功", _canon({"ok": rc1.get("ok", ""), "code": rc1.get("code", "")}))
	var core1: String = _state_core(s)
	# (a) 网关层回放：同 actor+request_id+kind+payload → 新收据 idempotent_replay=true
	var rc2: Dictionary = gw.submit("ai", env)
	_ok(bool(rc2.get("ok", false)) and rc2.get("idempotent_replay", false) == true and str(rc2.get("code", "")) == "WORKS_STARTED" and str(rc2.get("status", "")) == "submitted", "t14.2 网关同 request_id 回放：ok/idempotent_replay=true/submitted", _canon({"ok": rc2.get("ok", ""), "ir": rc2.get("idempotent_replay", ""), "status": rc2.get("status", ""), "code": rc2.get("code", "")}))
	_ok(str(rc2.get("receipt_id", "x")) != str(rc1.get("receipt_id", "y")), "t14.3 回放生成新收据号", _canon({"r1": rc1.get("receipt_id", ""), "r2": rc2.get("receipt_id", "")}))
	_ok(_state_core(s) == core1, "t14.4 网关回放不改 economy/modules（不二次扣）", "changed")
	# (b) 换 request_id、同 client_key + 同 payload → gateway 放行到 handler，handler 模块级幂等回放
	var rc3: Dictionary = gw.submit("ai", {"request_id": "idem-r2", "kind": "works_start", "payload": _works_payload(RID_QX, "granary", "idem-k1")})
	_ok(bool(rc3.get("ok", false)) and rc3.get("idempotent_replay", false) == false and str(rc3.get("code", "")) == "WORKS_STARTED" and str(rc3.get("status", "")) == "submitted", "t14.5 同 client_key 新 request_id：网关新收据、ok/submitted", _canon({"ok": rc3.get("ok", ""), "ir": rc3.get("idempotent_replay", ""), "code": rc3.get("code", ""), "status": rc3.get("status", "")}))
	var eff3: Dictionary = rc3.get("effect", {})
	_ok(eff3.get("idempotent_replay", false) == true and str(eff3.get("project_id", "")) == "wrk-000001" and str(eff3.get("region_id", "")) == RID_QX, "t14.6 effect.idempotent_replay=true 且回放原 project_id", _canon(eff3))
	_ok(str(rc3.get("result", {}).get("project_id", "")) == "wrk-000001" and int(rc3.get("result", {}).get("budget_available_after", -1)) == 1000 and int(rc3.get("result", {}).get("treasury_grain_after", -1)) == 2880, "t14.7 result 回放首次结果（原预算/粮快照）", _canon(rc3.get("result", {})))
	_ok((rc3.get("before", {"a": 1}) as Dictionary).is_empty() and (rc3.get("after", {"a": 1}) as Dictionary).is_empty() and str(rc3.get("effect", {}).get("idempotent_replay", "")) == "true", "t14.8 模块回放 effect.idempotent_replay=true、before/after 为空形", _canon({"before": rc3.get("before", {}), "after": rc3.get("after", {}), "effect": rc3.get("effect", {})}))
	_ok(_state_core(s) == core1, "t14.9 模块回放不改 economy/modules", "changed")
	_ok(_count_wkind(s, "works_start") == 1 and _count_fiscal_kind(s, "works_grain_deduct") == 1 and _grain(s) == 2880, "t14.10 账本 1 条、扣粮 1 次、粮 2880", _canon({"ws": _count_wkind(s, "works_start"), "gd": _count_fiscal_kind(s, "works_grain_deduct"), "grain": _grain(s)}))
	_ok(int(budget.budget_view().get("claimed", {}).get(RID_QX, -1)) == 200 and int(budget.public_works_available(RID_QX)) == 1000, "t14.11 预算认领仍 200/余 1000", _canon({"c": budget.budget_view().get("claimed", {}), "a": budget.public_works_available(RID_QX)}))
	_ok((_wv(s).get("idem", {}) as Dictionary).size() == 1 and (_wv(s).get("idem", {}) as Dictionary).has("idem-k1"), "t14.12 works.idem 仅 1 条 idem-k1", _canon((_wv(s).get("idem", {}) as Dictionary).keys()))
	_ok(_wledger(s).size() == 1 and int(_wv(s).get("next_project_seq", -1)) == 2, "t14.13 works 账本 1 条且 project 序号只前进 1", _canon({"led": _wledger(s).size(), "nps": _wv(s).get("next_project_seq", "")}))
	_ok(_wevents(s).is_empty() and _count_wkind(s, "works_completed") == 0, "t14.14 回放不触发完工/升级", _canon({"events": _wevents(s).size(), "done": _count_wkind(s, "works_completed")}))
	# (c) 跨日/跨等级后仍可回放（幂等检查先于窗口/等级/active 校验）
	var r1: Dictionary = s.run_day()
	_ok(bool(r1.get("ok", false)) and int(_wv(s).get("levels", {}).get(RID_QX, -1)) == 1, "t14.15 推进 1 日完工升到 1 级", _canon({"ok": r1.get("ok", ""), "levels": _wv(s).get("levels", {})}))
	_ok(_advance_to(s, DEF_YEAR, 1, 20), "t14.16 推进到 1/20（窗口外）", _ymd(s))
	var core2: String = _state_core(s)
	var rc4: Dictionary = gw.submit("ai", {"request_id": "idem-r3", "kind": "works_start", "payload": _works_payload(RID_QX, "granary", "idem-k1")})
	_ok(bool(rc4.get("ok", false)) and str(rc4.get("code", "")) == "WORKS_STARTED" and rc4.get("effect", {}).get("idempotent_replay", false) == true and str(rc4.get("result", {}).get("project_id", "")) == "wrk-000001", "t14.17 窗口外+已升级后同 key 仍回放成功", _canon({"ok": rc4.get("ok", ""), "code": rc4.get("code", ""), "eff": rc4.get("effect", {})}))
	_ok(_state_core(s) == core2, "t14.18 跨日回放不改状态", "changed")
	_ok(int(_wv(s).get("levels", {}).get(RID_QX, -1)) == 1 and _count_wkind(s, "works_start") == 1 and _count_wkind(s, "works_completed") == 1 and _wevents(s).size() == 1, "t14.19 回放不重复完工：等级 1、开工 1、完工 1、事件 1", _canon({"lv": _wv(s).get("levels", {}), "ws": _count_wkind(s, "works_start"), "wc": _count_wkind(s, "works_completed"), "ev": _wevents(s).size()}))
	_ok(int(budget.budget_view().get("claimed", {}).get(RID_QX, -1)) == 200 and _grain(s) == 2880 and _count_wkind(s, "works_completed") == 1, "t14.20 跨日回放不追加扣款/扣粮/完工账本", _canon({"claimed": budget.budget_view().get("claimed", {}), "grain": _grain(s)}))


# ================================================================
# t15 同 client_key 异 payload → IDEMPOTENCY_CONFLICT（模块层 + 网关层）
# ================================================================
func _t15() -> void:
	print("[n1w] t15 同 client_key 异 payload → IDEMPOTENCY_CONFLICT（模块层 + 网关层）")
	var b: Dictionary = _fresh(3000)
	var s = b["session"]
	var gw = b["gateway"]
	var rc1: Dictionary = _ws(gw, "conf-k1", "conf-r1", RID_QX)
	_ok(bool(rc1.get("ok", false)), "t15.1 首单 ok", str(rc1.get("code", "")))
	var core1: String = _state_core(s)
	# (a) 模块层：同 client_key、不同地区（digest 不同）
	var rc2: Dictionary = _ws(gw, "conf-k1", "conf-r2", RID2)
	_ok(not bool(rc2.get("ok", true)) and str(rc2.get("code", "")) == "IDEMPOTENCY_CONFLICT" and str(rc2.get("status", "")) == "rejected", "t15.2 模块层同 key 异 payload → IDEMPOTENCY_CONFLICT/rejected", _canon({"ok": rc2.get("ok", ""), "code": rc2.get("code", ""), "status": rc2.get("status", "")}))
	_ok(_state_core(s) == core1, "t15.3 模块层冲突拒绝不改状态", "changed")
	_ok(str(rc2.get("effect", "x")) == "" and (rc2.get("before", {"a": 1}) as Dictionary).is_empty() and (rc2.get("after", {"a": 1}) as Dictionary).is_empty(), "t15.4 冲突拒绝收据空形", _canon({"effect": rc2.get("effect", ""), "before": rc2.get("before", {}), "after": rc2.get("after", {})}))
	_ok(_count_wkind(s, "works_start") == 1 and _grain(s) == 2880 and int(b["budget_module"].budget_view().get("claimed", {}).get(RID_QX, -1)) == 200, "t15.5 冲突不二次扣粮/认领预算", _canon({"ws": _count_wkind(s, "works_start"), "grain": _grain(s), "claimed": b["budget_module"].budget_view().get("claimed", {})}))
	_ok(not (_wv(s).get("idem", {}) as Dictionary).get("conf-k1", {}).get("digest", "").is_empty() and str((_wv(s).get("idem", {}) as Dictionary).get("conf-k1", {}).get("digest", "")) == "works_start|" + RID_QX + "|granary", "t15.6 幂等记录 digest 仍为首次内容", str((_wv(s).get("idem", {}) as Dictionary).get("conf-k1", {}).get("digest", "")))
	_ok((_wv(s).get("active_by_region", {}) as Dictionary).get(RID2, {"x": 1}) == {} and _wv(s).get("levels", {}).get(RID2, -1) == 0, "t15.7 另一地区未被写入", _canon(_wv(s).get("active_by_region", {})))
	_ok((_wv(s).get("idem", {}) as Dictionary).size() == 1, "t15.8 works.idem 仍 1 条", str((_wv(s).get("idem", {}) as Dictionary).size()))
	# (b) 网关层：同 actor+request_id、不同 payload → 网关直接拒 IDEMPOTENCY_CONFLICT
	var b2: Dictionary = _fresh(3000)
	var s2 = b2["session"]
	var gw2 = b2["gateway"]
	var g1: Dictionary = gw2.submit("ai", {"request_id": "gw-conf-1", "kind": "works_start", "payload": _works_payload(RID_QX, "granary", "gwk1")})
	_ok(bool(g1.get("ok", false)), "t15.9 网关层首单 ok", str(g1.get("code", "")))
	var core2: String = _state_core(s2)
	var g2: Dictionary = gw2.submit("ai", {"request_id": "gw-conf-1", "kind": "works_start", "payload": _works_payload(RID2, "granary", "gwk2")})
	_ok(not bool(g2.get("ok", true)) and str(g2.get("code", "")) == "IDEMPOTENCY_CONFLICT" and str(g2.get("status", "")) == "rejected" and str(g2.get("source", "")) == "gateway", "t15.10 网关同 request_id 异 payload → IDEMPOTENCY_CONFLICT/rejected/gateway", _canon({"ok": g2.get("ok", ""), "code": g2.get("code", ""), "status": g2.get("status", ""), "source": g2.get("source", "")}))
	_ok(_state_core(s2) == core2, "t15.11 网关冲突拒绝不改状态", "changed")
	_ok(_count_wkind(s2, "works_start") == 1 and _count_fiscal_kind(s2, "works_grain_deduct") == 1 and int(b2["budget_module"].budget_view().get("claimed", {}).get(RID_QX, -1)) == 200, "t15.12 网关冲突无二次扣", _canon({"ws": _count_wkind(s2, "works_start"), "gd": _count_fiscal_kind(s2, "works_grain_deduct"), "claimed": b2["budget_module"].budget_view().get("claimed", {})}))
	_ok((_wv(s2).get("active_by_region", {}) as Dictionary).get(RID2, {"x": 1}) == {} and _grain(s2) == 2880, "t15.13 网关冲突后 RID2 未开工、粮 2880", _canon({"active2": _wv(s2).get("active_by_region", {}).get(RID2, "missing"), "grain": _grain(s2)}))
	_ok(g2.get("idempotent_replay", "x") == false, "t15.14 网关冲突收据 idempotent_replay=false", str(g2.get("idempotent_replay", "missing")))
	_ok(_count_wkind(s2, "works_start") == 1 and (_wv(s2).get("idem", {}) as Dictionary).size() == 1, "t15.15 网关冲突未写入模块幂等表", _canon((_wv(s2).get("idem", {}) as Dictionary).keys()))


# ================================================================
# t16 非农忙推进：进度只来自 granted_days、不超过可消费工日、力役账本一致
# ================================================================
func _t16() -> void:
	print("[n1w] t16 非农忙月推进：g = granted_days，usage/账本/快照一致，60 完工")
	var b: Dictionary = _fresh(3000)
	var s = b["session"]
	var gw = b["gateway"]
	var rc0: Dictionary = _ws(gw, "prog-k1", "prog-r1")
	_ok(bool(rc0.get("ok", false)), "t16.1 1/1 开工 ok", str(rc0.get("code", "")))
	var usage_before: Dictionary = _fv(s).get("corvee_usage", {})
	_ok(usage_before.is_empty(), "t16.2 开工前本年度力役 usage 为空", _canon(usage_before))
	var wal: Dictionary = _wv(s).get("active_by_region", {}).get(RID_QX, {})
	_ok(typeof(wal) == TYPE_DICTIONARY and int(wal.get("work_done", -1)) == 0 and int(wal.get("work_required", -1)) == 60 and int(wal.get("level_target", -1)) == 1 and str(wal.get("project_id", "")) == "wrk-000001", "t16.3 active 项目进度 0/60、target 1", _canon(wal))
	var r: Dictionary = s.run_day()
	_ok(bool(r.get("ok", false)), "t16.4 run_day(1 月 2 日) ok", _canon(r))
	_ok((r.get("module_errors", []) as Array).is_empty(), "t16.5 run_day 无 module_errors", _canon(r.get("module_errors", [])))
	_ok(_is_at(s, DEF_YEAR, 1, 2), "t16.6 时钟到 1/2", _ymd(s))
	var prog: Array = _entries_wkind(s, "works_progress")
	_ok(prog.size() == 1, "t16.7 works_progress 账本 1 条", str(prog.size()))
	var pe: Dictionary = prog[0] if prog.size() > 0 else {}
	var g: int = int(pe.get("granted_days", -1))
	_ok(g > 0 and g <= 60, "t16.8 进度 g=granted_days>0 且不超过本级所需 60 工日", str(g))
	_ok(g == 60, "t16.9 真实规则下 1/2 一次可授予整级 60 工日（月额度足）", str(g))
	_ok(int(pe.get("requested_days", -1)) == 60 and int(pe.get("work_done", -1)) == g and int(pe.get("work_required", -1)) == 60, "t16.10 works_progress.requested_days=60、work_done=granted_days、work_required=60", _canon(pe))
	_ok(str(pe.get("project_id", "")) == "wrk-000001" and int(pe.get("year", 0)) == DEF_YEAR and int(pe.get("month", 0)) == 1 and int(pe.get("day", 0)) == 2 and pe.has("w3_bridge_id") and pe.has("w3_request_id"), "t16.11 accounts 字段（project/日期/bridge id）一致", _canon(pe))
	_ok(int(pe.get("seq", -1)) == 2 and str(pe.get("kind", "")) == "works_progress", "t16.12 账本 seq=2 kind=works_progress", _canon({"seq": pe.get("seq", ""), "kind": pe.get("kind", "")}))
	var us_after: Dictionary = _fv(s).get("corvee_usage", {})
	var rec: Dictionary = us_after.get(RID_QX, {})
	_ok(int(rec.get("used_year", -1)) == g and int(rec.get("used_month_by_month", {}).get("1", -1)) == g, "t16.13 fiscal corvee_usage = works_progress.granted_days（年/1月）", _canon(us_after))
	var fdi = s._w4._fiscal()
	var fl: Array = fdi.get("ledger", [])
	var flast: Dictionary = fl[fl.size() - 1] if fl.size() > 0 else {}
	_ok(str(flast.get("kind", "")) == "corvee_consume" and int(flast.get("granted_days", -1)) == g and int(flast.get("requested_days", -1)) == 60 and str(flast.get("work_kind", "")) == "granary" and int(flast.get("quota_days", -1)) >= g, "t16.14 财政账本 corvee_consume 与 granted_days 一致", _canon(flast))
	var crs_raw = fdi.get("corvee", {}).get("_corvee_requests", [])
	var crs: Array = crs_raw if typeof(crs_raw) == TYPE_ARRAY else []
	_ok(typeof(crs_raw) == TYPE_ARRAY and crs.size() >= 1 and str(crs[crs.size() - 1].get("work_kind", "")) == "granary", "t16.15 corvee_requests 记录 work_kind=granary", str(crs.size()))
	_ok(int(_wv(s).get("levels", {}).get(RID_QX, -1)) == 1 and int(_wv(s).get("capacity_bonus", {}).get(RID_QX, -1)) == 600 and (_wv(s).get("active_by_region", {}) as Dictionary).get(RID_QX, {"x": 1}) == {}, "t16.16 g=60 完工：等级 1 容量 600 active 清空", _canon({"lv": _wv(s).get("levels", {}), "cb": _wv(s).get("capacity_bonus", {}), "active": _wv(s).get("active_by_region", {})}))
	_ok(_count_wkind(s, "works_completed") == 1 and _wevents(s).size() == 1, "t16.17 完工账本 1 条、事件 1 条", _canon({"wc": _count_wkind(s, "works_completed"), "ev": _wevents(s).size()}))
	var ce: Dictionary = _last_wkind(s, "works_completed")
	var evs16: Array = _wevents(s)
	var ev0_rid: String = str((evs16[0] as Dictionary).get("receipt_id", "x")) if evs16.size() == 1 else "x"
	_ok(evs16.size() == 1 and str(ce.get("kind", "")) == "works_completed" and int(ce.get("level", -1)) == 1 and int(ce.get("capacity_bonus_he", -1)) == 600 and str(ce.get("project_id", "")) == "wrk-000001" and str(ce.get("receipt_id", "")) == ev0_rid, "t16.18 完工账本与事件 receipt_id 关联", _canon(ce))
	var rm: Dictionary = s.read_model()
	_ok(int(rm.get("works", {}).get("ledger_count", -1)) == _wledger(s).size() and int(rm.get("works", {}).get("events_count", -1)) == 1 and int(rm.get("works", {}).get("last_event_seq", -1)) == 1, "t16.19 ReadModel works 计数与快照一致", _canon({"lc": rm.get("works", {}).get("ledger_count", ""), "ec": rm.get("works", {}).get("events_count", ""), "last": rm.get("works", {}).get("last_event_seq", "")}))
	_ok((rm.get("works", {}).get("active", ["x"]) as Array).is_empty() and int(rm.get("headline", {}).get("works_active_count", -1)) == 0 and int(rm.get("headline", {}).get("works_capacity_bonus_total_he", -1)) == 600, "t16.20 ReadModel active 空、headline active_count=0、容量总加成 600", _canon({"active": rm.get("works", {}).get("active", []), "h": rm.get("headline", {})}))
	_ok(_wledger(s).size() == 3, "t16.21 works 账本 3 条（开工/进度/完工）", str(_wledger(s).size()))


# ================================================================
# t17 农忙不抢力役（与无工程对照）；非农忙按 granted_days 推进
# ================================================================
func _t17() -> void:
	print("[n1w] t17 农忙(3–9 月)不扣不加力役（对照无工程）；10 月非农忙按 granted_days 推进完工")
	var bA: Dictionary = _fresh(3000)
	var bB: Dictionary = _fresh(3000)
	var sA = bA["session"]
	var sB = bB["session"]
	var gwA = bA["gateway"]
	_ok(_advance_to(sA, DEF_YEAR, 3, 1), "t17.1 A 推进到 3/1", _ymd(sA))
	_ok(_advance_to(sB, DEF_YEAR, 3, 1), "t17.2 B 推进到 3/1", _ymd(sB))
	var rcA: Dictionary = _ws(gwA, "busy-k1", "busy-r1")
	_ok(bool(rcA.get("ok", false)) and str(rcA.get("code", "")) == "WORKS_STARTED", "t17.3 A 在农忙月 3/1 开工 ok", _canon({"ok": rcA.get("ok", ""), "code": rcA.get("code", "")}))
	_ok(_canon(_fv(sA).get("corvee_usage", {})) == _canon(_fv(sB).get("corvee_usage", {})), "t17.4 3/1 开工后 A 与 B corvee_usage 相同（开工不扣力役）", _canon(_fv(sA).get("corvee_usage", {})))
	var flA_before: int = int(_fv(sA).get("ledger_count", 0))
	var flB_before: int = int(_fv(sB).get("ledger_count", 0))
	_ok(_advance_to(sA, DEF_YEAR, 4, 1), "t17.5 A 推进到 4/1", _ymd(sA))
	_ok(_advance_to(sB, DEF_YEAR, 4, 1), "t17.6 B 推进到 4/1", _ymd(sB))
	_ok(_canon(_fv(sA).get("corvee_usage", {})) == _canon(_fv(sB).get("corvee_usage", {})), "t17.7 整月 3 月（农忙）后 A 与 B corvee_usage 完全相同（无工程对照不抢力役）", _canon({"A": _fv(sA).get("corvee_usage", {}), "B": _fv(sB).get("corvee_usage", {})}))
	_ok(_fv(sA).get("corvee_usage", {}) == {}, "t17.8 农忙月后 A 的 corvee_usage 仍为空", _canon(_fv(sA).get("corvee_usage", {})))
	var actA: Dictionary = _wv(sA).get("active_by_region", {}).get(RID_QX, {})
	_ok(int(actA.get("work_done", -1)) == 0 and int(_wv(sA).get("levels", {}).get(RID_QX, -1)) == 0, "t17.9 农忙月不推进：work_done 仍 0、等级 0", _canon(actA))
	_ok(_count_wkind(sA, "works_start") == 1 and _count_wkind(sA, "works_progress") == 0 and _count_wkind(sA, "works_completed") == 0, "t17.10 农忙月 works 账本仅 1 条 works_start", _canon({"ws": _count_wkind(sA, "works_start"), "wp": _count_wkind(sA, "works_progress"), "wc": _count_wkind(sA, "works_completed")}))
	_ok(int(_fv(sA).get("ledger_count", 0)) - flA_before == int(_fv(sB).get("ledger_count", 0)) - flB_before, "t17.11 农忙月 A 与 B 财政账本增量相同（工程未额外写力役账）", _canon({"dA": int(_fv(sA).get("ledger_count", 0)) - flA_before, "dB": int(_fv(sB).get("ledger_count", 0)) - flB_before}))
	_ok(_count_fiscal_kind(sA, "works_grain_deduct") == 1 and _grain(sA) == 2880 and _grain(sB) == 3000, "t17.12 农忙月只扣了开工时 1 次 120 粮（A=2880，B=3000）", _canon({"A": _grain(sA), "B": _grain(sB), "gd": _count_fiscal_kind(sA, "works_grain_deduct")}))
	_ok(_advance_to(sA, DEF_YEAR, 9, 30), "t17.13 A 推进到 9/30（4–9 月农忙）", _ymd(sA))
	_ok(_advance_to(sB, DEF_YEAR, 9, 30), "t17.14 B 推进到 9/30", _ymd(sB))
	# 9/30 run_day → clock 10/1，on_day 以推进后的 clock 调用（设计 §8.2）
	var r101: Dictionary = sA.run_day()
	_ok(bool(r101.get("ok", false)) and _is_at(sA, DEF_YEAR, 10, 1) and _is_at(sB, DEF_YEAR, 9, 30), "t17.15 run_day 从 9/30 进入 10/1（非农忙月首日）", _canon({"clock": _ymd(sA), "ok": r101.get("ok", false)}))
	_ok((r101.get("module_errors", []) as Array).is_empty(), "t17.16 进入非农忙月首日 on_day 力役请求成功：module_errors 为空（不得为 W4_LABOR_BRIDGE_REJECTED/STALE_LABOR_MONTH）", _canon(r101.get("module_errors", [])))
	_ok(_advance_to(sB, DEF_YEAR, 10, 1), "t17.17 B 推进到 10/1", _ymd(sB))
	_ok(_advance_to(sA, DEF_YEAR, 10, 2), "t17.18 A 推进到 10/2（非农忙第 2 日）", _ymd(sA))
	var prog: Array = _entries_wkind(sA, "works_progress")
	var pe: Dictionary = prog[prog.size() - 1] if prog.size() > 0 else {}
	var g: int = int(pe.get("granted_days", -1))
	var pe_month: int = int(pe.get("month", -1))
	var pe_day: int = int(pe.get("day", -1))
	_ok(prog.size() == 1 and g == 60 and int(pe.get("requested_days", -1)) == 60 and int(pe.get("work_done", -1)) == 60 and pe_month == 10 and pe_day in [1, 2], "t17.19 非农忙月内（10/1 或 10/2）按 granted_days=60 推进并到 60/60 恰 1 条", _canon({"n": prog.size(), "g": g, "p": pe}))
	_ok(int(_wv(sA).get("levels", {}).get(RID_QX, -1)) == 1 and int(_wv(sA).get("capacity_bonus", {}).get(RID_QX, -1)) == 600 and (_wv(sA).get("active_by_region", {}).get(RID_QX, {}) as Dictionary).is_empty(), "t17.20 完工升至 1 级容量 600 且 active 清空", _canon({"lv": _wv(sA).get("levels", {}), "cb": _wv(sA).get("capacity_bonus", {}), "act": _wv(sA).get("active_by_region", {})}))
	var recA: Dictionary = _fv(sA).get("corvee_usage", {}).get(RID_QX, {})
	_ok(int(recA.get("used_year", -1)) == g and int(recA.get("used_month_by_month", {}).get("10", -1)) == g and int(recA.get("used_month_by_month", {}).get("3", 0)) == 0, "t17.21 A 力役 usage：10 月=granted_days，3 月=0", _canon(recA))
	_ok(_fv(sB).get("corvee_usage", {}) == {}, "t17.22 B（无工程）力役 usage 全年为空", _canon(_fv(sB).get("corvee_usage", {})))
	var ev17: Array = _wevents(sA)
	var ev17_month: int = int((ev17[0] as Dictionary).get("tick", {}).get("month", -1)) if ev17.size() == 1 else -1
	var ev17_day: int = int((ev17[0] as Dictionary).get("tick", {}).get("day", -1)) if ev17.size() == 1 else -1
	_ok(_count_wkind(sA, "works_completed") == 1 and ev17.size() == 1 and ev17_month == 10 and ev17_day == pe_day, "t17.23 完工事件 1 条且 tick 在 10 月、与进度同日（10/1 或 10/2）", _canon(ev17))
	_ok(_count_wkind(sA, "works_start") == 1 and int(bA["budget_module"].budget_view().get("claimed", {}).get(RID_QX, -1)) == 200 and _count_fiscal_kind(sA, "corvee_consume") == 1, "t17.24 开工/预算/力役账本各恰 1 条（无重复扣）", _canon({"ws": _count_wkind(sA, "works_start"), "claimed": bA["budget_module"].budget_view().get("claimed", {}), "cc": _count_fiscal_kind(sA, "corvee_consume")}))
	_ok(int(_wv(sB).get("next_seq", -1)) == 1 and _wledger(sB).is_empty(), "t17.25 B（无工程）works 账本始终为空", _canon(_wv(sB)))


# ================================================================
# t18 完工容量 +600/级：等级/进度快照 + granary 投影一致
# ================================================================
func _t18() -> void:
	print("[n1w] t18 完工容量 +600/级、等级/进度快照、granary 投影一致")
	var b: Dictionary = _fresh(3000)
	var s = b["session"]
	var gw = b["gateway"]
	var gv0: Dictionary = s.granary_read_view()
	var caps0: Dictionary = _granary_caps(gv0)
	var stocks0: Dictionary = _granary_stocks(gv0)
	var rm0: Dictionary = s.read_model()
	var _rc: Dictionary = _ws(gw, "cap-k1", "cap-r1")
	_ok(bool(_rc.get("ok", false)), "t18.1 开工 ok", str(_rc.get("code", "")))
	var _r: Dictionary = s.run_day()
	_ok(bool(_r.get("ok", false)), "t18.2 run_day 完工 ok", _canon({"ok": _r.get("ok", ""), "code": _r.get("code", "")}))
	_ok(int(_wv(s).get("levels", {}).get(RID_QX, -1)) == 1 and int(_wv(s).get("capacity_bonus", {}).get(RID_QX, -1)) == 600, "t18.3 works_v1 等级 1、容量加成 600", _canon({"lv": _wv(s).get("levels", {}), "cb": _wv(s).get("capacity_bonus", {})}))
	_ok((_wv(s).get("active_by_region", {}) as Dictionary).get(RID_QX, {"x": 1}) == {} and _wevents(s).size() == 1, "t18.4 active 清空、事件 1", _canon({"active": _wv(s).get("active_by_region", {}), "ev": _wevents(s).size()}))
	_ok(int(_wv(s).get("capacity_bonus", {}).get(RID2, -1)) == 0 and int(_wv(s).get("levels", {}).get(RID2, -1)) == 0, "t18.5 其他地区等级/容量不受影响", _canon({"lv": _wv(s).get("levels", {}), "cb": _wv(s).get("capacity_bonus", {})}))
	var rm: Dictionary = s.read_model()
	_ok(int(rm.get("works", {}).get("levels_by_region", {}).get(RID_QX, -1)) == 1, "t18.6 ReadModel works.levels_by_region=1", _canon(rm.get("works", {}).get("levels_by_region", {})))
	_ok(int(rm.get("works", {}).get("capacity_bonus_by_region", {}).get(RID_QX, -1)) == 600, "t18.7 ReadModel works.capacity_bonus_by_region=600", _canon(rm.get("works", {}).get("capacity_bonus_by_region", {})))
	_ok(int(rm.get("granary", {}).get("granary_capacity_bonus_by_region", {}).get(RID_QX, -1)) == 600, "t18.8 ReadModel granary.granary_capacity_bonus_by_region=600", _canon(rm.get("granary", {}).get("granary_capacity_bonus_by_region", {})))
	_ok(_canon(rm.get("granary", {}).get("granary_capacity_bonus_by_region", {})) == _canon(rm.get("works", {}).get("granary_capacity_bonus_by_region", {})) and _canon(rm.get("works", {}).get("granary_capacity_bonus_by_region", {})) == _canon(rm.get("works", {}).get("capacity_bonus_by_region", {})), "t18.9 granary 段与 works 段容量加成投影一致", "diff")
	_ok(int(rm.get("finance", {}).get("works", {}).get("capacity_bonus_by_region", {}).get(RID_QX, -1)) == 600, "t18.10 finance.works 子块容量加成=600", _canon(rm.get("finance", {}).get("works", {}).get("capacity_bonus_by_region", {})))
	_ok(int(rm.get("headline", {}).get("works_capacity_bonus_total_he", -1)) == 600, "t18.11 headline works_capacity_bonus_total_he=600", str(rm.get("headline", {}).get("works_capacity_bonus_total_he", "missing")))
	_ok(int(rm.get("headline", {}).get("works_capacity_bonus_total_he", -1)) == _sum_dict(rm.get("works", {}).get("capacity_bonus_by_region", {})), "t18.12 headline 容量总加成=明细和", "diff")
	_ok(int(rm.get("headline", {}).get("works_active_count", -1)) == 0 and (rm.get("works", {}).get("active", ["x"]) as Array).is_empty(), "t18.13 headline active_count=0 且 works.active 空", _canon({"h": rm.get("headline", {}).get("works_active_count", ""), "a": rm.get("works", {}).get("active", [])}))
	var gv1: Dictionary = s.granary_read_view()
	_ok(_canon(_granary_caps(gv1)) == _canon(caps0), "t18.14 S09 不改写 granary 真实 capacity（before/after 相同）", _canon({"before": caps0, "after": _granary_caps(gv1)}))
	_ok(_canon(_granary_stocks(gv1)) == _canon(stocks0), "t18.15 S09 不改写 granary 库存（before/after 相同）", _canon({"before": stocks0, "after": _granary_stocks(gv1)}))
	_ok(_canon(_granary_caps(gv1)) == _canon(_granary_caps(gv0)) and _canon(rm0.get("granary", {}).get("regions", [])) == _canon(rm.get("granary", {}).get("regions", [])), "t18.16 granary.regions 投影在完工前后不变（加成只走单独字段）", "diff")
	_ok(int(rm.get("works", {}).get("capacity_bonus_by_region", {}).get(RID_QX, -1)) == 600 * int(rm.get("works", {}).get("levels_by_region", {}).get(RID_QX, -1)), "t18.17 capacity_bonus = 600 × levels", "diff")


# ================================================================
# t19 完工系统收据/事件：唯一、不重复、跨日不重复
# ================================================================
func _t19() -> void:
	print("[n1w] t19 完工系统收据/事件唯一，后续 run_day 不重复完工")
	var b: Dictionary = _fresh(3000)
	var s = b["session"]
	var gw = b["gateway"]
	var _rc: Dictionary = _ws(gw, "done-k1", "done-r1")
	_ok(bool(_rc.get("ok", false)), "t19.1 开工 ok", str(_rc.get("code", "")))
	var r: Dictionary = s.run_day()
	_ok(bool(r.get("ok", false)), "t19.2 run_day 完工 ok", str(r.get("code", "")))
	var crs: Array = _receipts_of(s, "works_completed")
	_ok(crs.size() == 1, "t19.3 works_completed 收据恰 1 条", str(crs.size()))
	var cr: Dictionary = crs[0] if crs.size() > 0 else {}
	_ok(bool(cr.get("ok", false)) and str(cr.get("status", "")) == "effective" and str(cr.get("code", "")) == "WORKS_COMPLETED", "t19.4 完工收据 ok/effective/WORKS_COMPLETED", _canon({"ok": cr.get("ok", ""), "status": cr.get("status", ""), "code": cr.get("code", "")}))
	_ok(str(cr.get("actor", "")) == "system" and str(cr.get("source", "")) == "rule" and str(cr.get("request_id", "x")) == "", "t19.5 完工收据 actor=system/source=rule/无 request_id", _canon({"actor": cr.get("actor", ""), "source": cr.get("source", ""), "request_id": cr.get("request_id", "")}))
	_ok(str(cr.get("receipt_id", "")) == "rcpt-000002", "t19.6 完工收据号 rcpt-000002（在开工收据之后）", str(cr.get("receipt_id", "")))
	var eff: Dictionary = cr.get("effect", {})
	_ok(str(eff.get("kind", "")) == "works_completed" and str(eff.get("region_id", "")) == RID_QX and str(eff.get("project_id", "")) == "wrk-000001" and int(eff.get("level", -1)) == 1 and int(eff.get("capacity_bonus_he", -1)) == 600, "t19.7 effect 字段一致", _canon(eff))
	_ok(int(eff.get("level_before", -1)) == 0 and int(eff.get("capacity_bonus_before", -1)) == 0 and cr.get("before", {}).get("active", false) == true and cr.get("after", {}).get("active", true) == false, "t19.8 before/after active 与 level 一致", _canon({"eff": eff, "b": cr.get("before", {}), "a": cr.get("after", {})}))
	_ok(int(cr.get("after", {}).get("level", -1)) == 1 and int(cr.get("after", {}).get("capacity_bonus", -1)) == 600 and int(cr.get("before", {}).get("level", -1)) == 0, "t19.9 before level 0 / after level 1 容量 600", _canon({"b": cr.get("before", {}), "a": cr.get("after", {})}))
	_ok(int(cr.get("result", {}).get("level", -1)) == 1 and int(cr.get("result", {}).get("capacity_bonus_he", -1)) == 600, "t19.10 result.level=1/capacity_bonus_he=600", _canon(cr.get("result", {})))
	var evs: Array = _wevents(s)
	_ok(evs.size() == 1 and str(evs[0].get("kind", "")) == "works_completed" and str(evs[0].get("receipt_id", "")) == str(cr.get("receipt_id", "y")) and str(evs[0].get("project_id", "")) == "wrk-000001", "t19.11 事件 1 条且 receipt_id 关联完工收据", _canon(evs))
	var ev0: Dictionary = evs[0] if evs.size() == 1 else {}
	var ev0_tick: Dictionary = ev0.get("tick", {})
	_ok(evs.size() == 1 and int(ev0_tick.get("year", 0)) == DEF_YEAR and int(ev0_tick.get("month", 0)) == 1 and int(ev0_tick.get("day", 0)) == 2, "t19.12 事件 tick = 1/2", _canon(evs))
	_ok(evs.size() == 1 and int(ev0.get("seq", -1)) == 1 and int(ev0.get("level", -1)) == 1 and int(ev0.get("capacity_bonus_he", -1)) == 600, "t19.13 事件 seq=1/level=1/capacity_bonus_he=600", _canon(evs))
	var total_rc_before: int = s.receipts_view().size()
	for i in range(5):
		var rr: Dictionary = s.run_day()
		if not bool(rr.get("ok", false)):
			_ok(false, "t19.14 后续 run_day 失败", _canon(rr))
			break
	_ok(_receipts_of(s, "works_completed").size() == 1, "t19.14 再跑 5 日完工收据仍 1 条", str(_receipts_of(s, "works_completed").size()))
	_ok(s.receipts_view().size() == total_rc_before, "t19.15 再跑 5 日不新增任何收据", str(s.receipts_view().size() - total_rc_before))
	_ok(_count_wkind(s, "works_completed") == 1 and _wevents(s).size() == 1 and _count_wkind(s, "works_start") == 1, "t19.16 完工/开工/事件计数不增（无重复完工）", _canon({"wc": _count_wkind(s, "works_completed"), "ws": _count_wkind(s, "works_start"), "ev": _wevents(s).size()}))
	_ok(int(_wv(s).get("levels", {}).get(RID_QX, -1)) == 1 and int(_wv(s).get("capacity_bonus", {}).get(RID_QX, -1)) == 600, "t19.17 等级/容量不变", _canon({"lv": _wv(s).get("levels", {}), "cb": _wv(s).get("capacity_bonus", {})}))
	_ok(int(b["budget_module"].budget_view().get("claimed", {}).get(RID_QX, -1)) == 200 and _grain(s) == 2880 and _count_wkind(s, "works_completed") == 1, "t19.18 完工后无额外扣款/扣粮", _canon({"claimed": b["budget_module"].budget_view().get("claimed", {}), "grain": _grain(s)}))


# ================================================================
# t20 快照 JSON 往返恢复；读档不重扣预算/粮、不重复完工
# ================================================================
func _t20() -> void:
	print("[n1w] t20 快照 JSON 往返 → restore_wired_m3；读档不重扣预算/粮、不重复完工")
	var b: Dictionary = _fresh(3000)
	var s = b["session"]
	var gw = b["gateway"]
	var _rc: Dictionary = _ws(gw, "rt-k1", "rt-r1")
	_ok(bool(_rc.get("ok", false)), "t20.1 开工 ok", str(_rc.get("code", "")))
	var _r: Dictionary = s.run_day()
	_ok(bool(_r.get("ok", false)) and int(_wv(s).get("levels", {}).get(RID_QX, -1)) == 1, "t20.2 1 级完工 ok", _canon({"ok": _r.get("ok", ""), "lv": _wv(s).get("levels", {})}))
	var snap: Dictionary = s.snapshot()
	if snap.has("modules") and snap["modules"].has("works") and snap["modules"]["works"].has("works_v1"):
		snap["modules"]["works"]["works_v1"]["next_seq"] = snap["modules"]["works"]["works_v1"].get("next_seq", 0)
	var core_orig: String = _canon(snap)
	var wv_orig: String = _canon(_wv(s))
	var rm_orig: Dictionary = s.read_model()
	var fv_orig: Dictionary = _fv(s)
	var claimed_orig: Dictionary = b["budget_module"].budget_view().get("claimed", {})
	var txt: String = JSON.stringify(snap)
	_ok(txt.length() > 100 and txt.contains("works_v1"), "t20.3 snapshot JSON 序列化成功且含 works_v1", str(txt.length()))
	var parsed = JSON.parse_string(txt)
	_ok(typeof(parsed) == TYPE_DICTIONARY, "t20.4 JSON.parse_string 回读为字典", str(typeof(parsed)))
	var rr: Dictionary = Factory.restore_wired_m3(parsed, b["fx"])
	_ok(bool(rr.get("ok", false)) and rr.has("session") and rr.has("works_module") and rr.has("gateway"), "t20.5 restore_wired_m3 成功并接线 works/gateway", _canon({"ok": rr.get("ok", ""), "code": rr.get("code", ""), "keys": rr.keys()}))
	if not (bool(rr.get("ok", false)) and rr.has("session")):
		_ok(false, "t20.x 恢复失败，后续跳过", _canon(rr))
		return
	var rs = rr["session"]
	var rw = rr["works_module"]
	_ok(_canon(rs.snapshot()) == core_orig, "t20.6 恢复后整会话快照与原件一致（模块状态/经济状态逐项）", "diff")
	_ok(_canon(_wv(rs)) == wv_orig, "t20.7 works_v1 状态逐项一致", "diff")
	_ok(rs.module_names() == ["officials", "budget", "works", "market"], "t20.8 恢复后模块顺序 officials→budget→works→market", _canon(rs.module_names()))
	_ok(_canon(rs.read_model()) == _canon(rm_orig), "t20.9 恢复后 ReadModel 与原件一致", "diff")
	_ok(_canon(_fv(rs)) == _canon(fv_orig), "t20.10 恢复后 fiscal_view 与原件一致", "diff")
	_ok(_canon(rr["budget_module"].budget_view().get("claimed", {})) == _canon(claimed_orig) and int(rr["budget_module"].budget_view().get("claimed", {}).get(RID_QX, -1)) == 200, "t20.11 读档后预算认领仍 200（不重扣）", _canon(rr["budget_module"].budget_view().get("claimed", {})))
	_ok(_grain(rs) == 2880 and _count_fiscal_kind(rs, "works_grain_deduct") == 1, "t20.12 读档后国库粮 2880、扣粮账本 1 条（不重扣）", _canon({"grain": _grain(rs), "gd": _count_fiscal_kind(rs, "works_grain_deduct")}))
	_ok(_count_wkind(rs, "works_start") == 1 and _count_wkind(rs, "works_completed") == 1 and _wevents(rs).size() == 1, "t20.13 读档后开工/完工/事件各 1 条（不重复完工）", _canon({"ws": _count_wkind(rs, "works_start"), "wc": _count_wkind(rs, "works_completed"), "ev": _wevents(rs).size()}))
	_ok(_receipts_of(rs, "works_start").size() == 1 and _receipts_of(rs, "works_completed").size() == 1 and rs.receipts_view().size() == 2, "t20.14 读档后收据账本 2 条且无新增", _canon({"ws": _receipts_of(rs, "works_start").size(), "wc": _receipts_of(rs, "works_completed").size(), "all": rs.receipts_view().size()}))
	_ok(int(_wv(rs).get("levels", {}).get(RID_QX, -1)) == 1 and int(_wv(rs).get("capacity_bonus", {}).get(RID_QX, -1)) == 600 and (_wv(rs).get("active_by_region", {}) as Dictionary).get(RID_QX, {"x": 1}) == {}, "t20.15 读档后等级/容量/active 保持", _canon({"lv": _wv(rs).get("levels", {}), "cb": _wv(rs).get("capacity_bonus", {}), "act": _wv(rs).get("active_by_region", {})}))
	_ok(int(rw.snapshot_state().get("works_v1", {}).get("next_project_seq", -1)) == 2, "t20.16 读档后 next_project_seq 保留为 2（不重置）", str(rw.snapshot_state().get("works_v1", {}).get("next_project_seq", "missing")))
	var r2: Dictionary = rs.run_day()
	_ok(bool(r2.get("ok", false)) and _count_wkind(rs, "works_completed") == 1 and _wevents(rs).size() == 1, "t20.17 读档后 run_day 不重复完工", _canon({"ok": r2.get("ok", ""), "wc": _count_wkind(rs, "works_completed"), "ev": _wevents(rs).size()}))
	_ok(_grain(rs) == 2880 and _count_fiscal_kind(rs, "works_grain_deduct") == 1 and int(rr["budget_module"].budget_view().get("claimed", {}).get(RID_QX, -1)) == 200, "t20.18 读档后推进一日仍不重扣预算/粮", _canon({"grain": _grain(rs), "gd": _count_fiscal_kind(rs, "works_grain_deduct"), "claimed": rr["budget_module"].budget_view().get("claimed", {})}))
	_ok(_canon(rs.read_model().get("works", {})) == _canon(rm_orig.get("works", {})), "t20.19 读档后 ReadModel works 段与原件一致（不被读档污染）", "diff")


# ================================================================
# t21 读档续建/续完：中断点(1/2, work_done=25) → 恢复续跑到完工，与不中断对照一致
# ================================================================
func _resume_scenario(monthly_cap: int, do_restore: bool) -> Dictionary:
	var b: Dictionary = _fresh(3000)
	if not bool(b.get("ok", false)):
		return {"ok": false, "error": "build failed"}
	var s = b["session"]
	var gw = b["gateway"]
	var drain: int = monthly_cap - 25
	var er: Dictionary = s.w4_ext("works", "corvee_consume", {"region_id": RID_QX, "days": drain})
	if not bool(er.get("ok", false)):
		return {"ok": false, "error": "drain failed: " + str(er.get("code", "")) + " " + str(er.get("message", ""))}
	var drain_granted: int = int(er.get("granted_days", -1))
	var st: Dictionary = _ws(gw, "res-k1", "res-r1")
	if not bool(st.get("ok", false)):
		return {"ok": false, "error": "start failed: " + str(st.get("code", ""))}
	var r: Dictionary = s.run_day()
	if not bool(r.get("ok", false)):
		return {"ok": false, "error": "run_day failed: " + _canon(r)}
	var mid_snap: Dictionary = s.snapshot()
	var mid_act: Dictionary = mid_snap.get("modules", {}).get("works", {}).get("works_v1", {}).get("active_by_region", {}).get(RID_QX, {})
	var mid_work_done: int = int(mid_act.get("work_done", -1))
	var mid_clock: String = _ymd(s)
	var cur = s
	if do_restore:
		var txt: String = JSON.stringify(mid_snap)
		var parsed = JSON.parse_string(txt)
		var rr: Dictionary = Factory.restore_wired_m3(parsed, b["fx"])
		if not bool(rr.get("ok", false)):
			return {"ok": false, "error": "restore failed: " + str(rr.get("code", "")) + " " + str(rr.get("message", ""))}
		cur = rr["session"]
	var days_after := 0
	var done := false
	for i in range(80):
		if int(_wv(cur).get("levels", {}).get(RID_QX, 0)) >= 1:
			done = true
			break
		var r2: Dictionary = cur.run_day()
		if not bool(r2.get("ok", false)):
			return {"ok": false, "error": "resume run_day failed at " + _ymd(cur) + ": " + _canon(r2)}
		days_after += 1
	if int(_wv(cur).get("levels", {}).get(RID_QX, 0)) >= 1:
		done = true
	return {
		"ok": true,
		"session": cur,
		"drain_granted": drain_granted,
		"mid_work_done": mid_work_done,
		"mid_clock": mid_clock,
		"days_after": days_after,
		"done": done,
		"restored": do_restore,
		"budget_module": b["budget_module"],
	}


func _t21() -> void:
	print("[n1w] t21 读档续建/续完：中断点 work_done=25 → 恢复续跑，与不中断对照一致")
	var probe_b: Dictionary = _fresh(3000)
	var probe: Dictionary = probe_b["session"].w4_ext("works", "corvee_consume", {"region_id": RID_QX, "days": 999999})
	_ok(bool(probe.get("ok", false)) and int(probe.get("granted_days", -1)) > 60, "t21.1 探测月力役额度 >60", _canon({"ok": probe.get("ok", ""), "g": probe.get("granted_days", "")}))
	var monthly_cap: int = int(probe.get("granted_days", 0))
	var ctrl: Dictionary = _resume_scenario(monthly_cap, false)
	_ok(bool(ctrl.get("ok", false)), "t21.2 对照（不中断）场景构建成功", str(ctrl.get("error", "")))
	var resm: Dictionary = _resume_scenario(monthly_cap, true)
	_ok(bool(resm.get("ok", false)), "t21.3 读档（中断恢复）场景构建成功", str(resm.get("error", "")))
	if not (bool(ctrl.get("ok", false)) and bool(resm.get("ok", false))):
		return
	var sC = ctrl["session"]
	var sR = resm["session"]
	_ok(int(ctrl.get("mid_work_done", -1)) == 25 and int(resm.get("mid_work_done", -1)) == 25, "t21.4 中断点 work_done=25（两场景相同）", _canon({"C": ctrl.get("mid_work_done", ""), "R": resm.get("mid_work_done", "")}))
	_ok(str(resm.get("mid_clock", "")) == "%d-01-02" % DEF_YEAR, "t21.5 中断点时钟 1/2", str(resm.get("mid_clock", "")))
	_ok(ctrl.get("done", false) == true and resm.get("done", false) == true, "t21.6 两场景均续到完工", _canon({"C": ctrl.get("done", ""), "R": resm.get("done", ""), "dR": resm.get("days_after", "")}))
	_ok(_is_at(sC, DEF_YEAR, 2, 1) and _is_at(sR, DEF_YEAR, 2, 1), "t21.7 两场景均在 2/1 完工", _canon({"C": _ymd(sC), "R": _ymd(sR)}))
	_ok(int(resm.get("days_after", -1)) == 29, "t21.8 读档后最快 29 天续到 2/1 完工（1/2→2/1）", str(resm.get("days_after", "")))
	_ok(int(resm.get("drain_granted", -1)) == monthly_cap - 25 and int(ctrl.get("drain_granted", -1)) == monthly_cap - 25, "t21.9 中断点前消费力役 = 月额度-25", _canon({"R": resm.get("drain_granted", ""), "cap": monthly_cap}))
	_ok(_canon(_wv(sR)) == _canon(_wv(sC)), "t21.10 续完：读档会话 works_v1 与不中断对照逐项一致", "diff")
	_ok(_canon(sR.snapshot().get("economy", {})) == _canon(sC.snapshot().get("economy", {})), "t21.11 续完：经济状态（含 W4/力役/粮）与对照一致", "diff")
	_ok(_canon(sR.snapshot().get("modules", {}).get("budget", {})) == _canon(sC.snapshot().get("modules", {}).get("budget", {})), "t21.12 续完：预算模块状态与对照一致", "diff")
	_ok(int(_wv(sR).get("levels", {}).get(RID_QX, -1)) == 1 and int(_wv(sR).get("capacity_bonus", {}).get(RID_QX, -1)) == 600 and (_wv(sR).get("active_by_region", {}) as Dictionary).get(RID_QX, {"x": 1}) == {}, "t21.13 读档续完：等级 1 容量 600 active 清空", _canon({"lv": _wv(sR).get("levels", {}), "cb": _wv(sR).get("capacity_bonus", {})}))
	var progsR: Array = _entries_wkind(sR, "works_progress")
	_ok(progsR.size() == 2 and int(progsR[0].get("granted_days", -1)) == 25 and int(progsR[0].get("work_done", -1)) == 25 and int(progsR[0].get("requested_days", -1)) == 60, "t21.14 读档后首条进度=中断点前（25/60）", _canon(progsR))
	_ok(progsR.size() == 2 and int(progsR[1].get("granted_days", -1)) == 35 and int(progsR[1].get("work_done", -1)) == 60 and int(progsR[1].get("requested_days", -1)) == 35 and int(progsR[1].get("month", -1)) == 2, "t21.15 读档后续建进度=25+35=60（2 月首日）", _canon(progsR[1] if progsR.size() == 2 else {}))
	var seq_ok := true
	for i in range(_wledger(sR).size()):
		if int(_wledger(sR)[i].get("seq", -1)) != i + 1:
			seq_ok = false
	_ok(seq_ok and _count_wkind(sR, "works_start") == 1 and _count_wkind(sR, "works_completed") == 1, "t21.16 续完：账本 seq 连续、开工 1、完工 1（无重复）", _canon({"n": _wledger(sR).size(), "ws": _count_wkind(sR, "works_start"), "wc": _count_wkind(sR, "works_completed")}))
	_ok(_count_fiscal_kind(sR, "works_grain_deduct") == 1 and _grain(sR) == 2880 and int(resm["budget_module"].budget_view().get("claimed", {}).get(RID_QX, -1)) == 200, "t21.17 续完：只扣 1 次粮 120（粮 2880）、认领预算 200（不重扣）", _canon({"gd": _count_fiscal_kind(sR, "works_grain_deduct"), "grain": _grain(sR), "claimed": resm["budget_module"].budget_view().get("claimed", {})}))
	var usageR: Dictionary = _fv(sR).get("corvee_usage", {}).get(RID_QX, {})
	_ok(int(usageR.get("used_year", -1)) == monthly_cap + 35 and int(usageR.get("used_month_by_month", {}).get("1", -1)) == monthly_cap and int(usageR.get("used_month_by_month", {}).get("2", -1)) == 35, "t21.18 续完：力役 usage = (月额度-25)+25 于 1 月 + 35 于 2 月", _canon(usageR))
	var crsR: Array = _receipts_of(sR, "works_completed")
	_ok(crsR.size() == 1 and str(crsR[0].get("actor", "")) == "system" and str(crsR[0].get("code", "")) == "WORKS_COMPLETED" and str(crsR[0].get("project_id", "")) == "" and int(crsR[0].get("effect", {}).get("level", -1)) == 1, "t21.19 读档续完：完工系统收据 1 条 level=1", _canon(crsR))
	_ok(_canon(sR.read_model().get("works", {})) == _canon(sC.read_model().get("works", {})) and _canon(sR.read_model().get("granary", {})) == _canon(sC.read_model().get("granary", {})) and _canon(sR.read_model().get("headline", {})) == _canon(sC.read_model().get("headline", {})), "t21.20 续完：ReadModel works/granary/headline 与对照一致", "diff")
	_ok(_count_wkind(sR, "works_progress") == 2 and _count_fiscal_kind(sR, "corvee_consume") == int((sR._w4._fiscal().get("corvee", {}).get("_corvee_requests", []) as Array).size()), "t21.21 续完：力役请求/账本条数一致",
		_canon({"prog": _count_wkind(sR, "works_progress"), "cc": _count_fiscal_kind(sR, "corvee_consume"), "req": (sR._w4._fiscal().get("corvee", {}).get("_corvee_requests", []) as Array).size()}))


# ================================================================
# t22 未完工跨年保留 work_done（12/1 开工→12/2 得 25→跨年 1/1 续 35 完工）
# ================================================================
func _t22() -> void:
	print("[n1w] t22 未完工跨年保留 work_done：12 月留 25 工日余量，跨年后 1 月续完 35")
	var probe_b: Dictionary = _fresh(3000)
	var probe: Dictionary = probe_b["session"].w4_ext("works", "corvee_consume", {"region_id": RID_QX, "days": 999999})
	_ok(bool(probe.get("ok", false)) and int(probe.get("granted_days", -1)) > 60, "t22.1 探测月力役额度 >60", str(probe.get("granted_days", "")))
	var month_cap: int = int(probe.get("granted_days", 0))
	var b: Dictionary = _fresh(3000)
	var s = b["session"]
	var gw = b["gateway"]
	_ok(_advance_to(s, DEF_YEAR, 12, 1), "t22.2 推进到 -770/12/1", _ymd(s))
	var r121: Dictionary = s.run_day()
	_ok(bool(r121.get("ok", false)) and _is_at(s, DEF_YEAR, 12, 2) and (r121.get("module_errors", []) as Array).is_empty(), "t22.3 无工程 run_day 12/1→12/2 ok 且 module_errors 为空", _canon({"clock": _ymd(s), "me": r121.get("module_errors", [])}))
	var drain: int = month_cap - 25
	var er: Dictionary = s.w4_ext("works", "corvee_consume", {"region_id": RID_QX, "days": drain})
	_ok(bool(er.get("ok", false)) and int(er.get("granted_days", -1)) == drain, "t22.4 12/2 先消费 12 月额度-25 工日", _canon(er))
	var rc: Dictionary = _ws(gw, "yr-k1", "yr-r1")
	_ok(bool(rc.get("ok", false)) and str(rc.get("code", "")) == "WORKS_STARTED", "t22.5 12/2 开工 ok（窗口日 2 ≤ 15）", _canon({"ok": rc.get("ok", ""), "code": rc.get("code", "")}))
	var r: Dictionary = s.run_day()
	_ok(bool(r.get("ok", false)) and _is_at(s, DEF_YEAR, 12, 3) and (r.get("module_errors", []) as Array).is_empty(), "t22.6 run_day → 12/3 且无 module_errors", _canon({"clock": _ymd(s), "me": r.get("module_errors", [])}))
	var act: Dictionary = _wv(s).get("active_by_region", {}).get(RID_QX, {})
	_ok(int(act.get("work_done", -1)) == 25 and int(act.get("work_required", -1)) == 60 and str(act.get("project_id", "")) == "wrk-000001" and int(_wv(s).get("levels", {}).get(RID_QX, -1)) == 0, "t22.7 12/3 进度 25/60 未完工、等级仍 0", _canon(act))
	var pe: Dictionary = _last_wkind(s, "works_progress")
	_ok(str(pe.get("kind", "")) == "works_progress" and int(pe.get("granted_days", -1)) == 25 and int(pe.get("requested_days", -1)) == 60 and int(pe.get("work_done", -1)) == 25 and int(pe.get("year", 0)) == DEF_YEAR and int(pe.get("month", 0)) == 12 and int(pe.get("day", 0)) == 3, "t22.8 进度账本 12/3 granted=25 requested=60 work_done=25", _canon(pe))
	var u12: Dictionary = _fv(s).get("corvee_usage", {}).get(RID_QX, {})
	_ok(int(u12.get("used_year", -1)) == month_cap and int(u12.get("used_month_by_month", {}).get("12", -1)) == month_cap, "t22.9 12 月力役 usage=月额度（drain+25）", _canon(u12))
	_ok(_advance_to(s, DEF_YEAR, 12, 30), "t22.10 推进到 12/30（封账日）", _ymd(s))
	var act30: Dictionary = _wv(s).get("active_by_region", {}).get(RID_QX, {})
	_ok(int(act30.get("work_done", -1)) == 25 and int(_wv(s).get("levels", {}).get(RID_QX, -1)) == 0 and _count_wkind(s, "works_completed") == 0 and _wevents(s).size() == 0, "t22.11 跨年前（12/30）work_done 保留 25、未完工", _canon({"act": act30, "wc": _count_wkind(s, "works_completed"), "ev": _wevents(s).size()}))
	var abr30: Dictionary = _wv(s).get("active_by_region", {})
	var others_empty := true
	for rk in abr30.keys():
		if str(rk) != RID_QX and not (abr30[rk] as Dictionary).is_empty():
			others_empty = false
	_ok(int(act30.get("work_done", -1)) == 25 and str(act30.get("project_id", "")) == "wrk-000001" and int(act30.get("level_target", -1)) == 1 and str(act30.get("status", "")) == "active" and int(act30.get("work_required", -1)) == 60 and others_empty and (abr30.get(RID_QX, {}) as Dictionary).size() > 0, "t22.12 active 记录保留（work_done/level_target/project_id/work_required 完整，其他地区为空）", _canon(act30))
	var rnew: Dictionary = s.run_day()
	_ok(bool(rnew.get("ok", false)) and _is_at(s, DEF_YEAR + 1, 1, 1), "t22.13 run_day 跨年到 -769/1/1 ok", _ymd(s))
	_ok((rnew.get("module_errors", []) as Array).is_empty(), "t22.14 跨入新年首日 on_day 力役请求成功：module_errors 为空（不得为 W4_LABOR_BRIDGE_REJECTED/STALE_LABOR_MONTH）", _canon(rnew.get("module_errors", [])))
	var act101: Dictionary = _wv(s).get("active_by_region", {}).get(RID_QX, {})
	_ok(int(act101.get("work_done", -1)) in [25, 60], "t22.15 跨年后首个 on_day 不丢工：work_done ∈ {25（首日被拒/跳过未推进）, 60（首日已续完）}", _canon(act101))
	var rnew2: Dictionary = s.run_day()
	_ok(bool(rnew2.get("ok", false)) and _is_at(s, DEF_YEAR + 1, 1, 2), "t22.16 run_day → -769/1/2", _ymd(s))
	var pe2: Array = _entries_wkind(s, "works_progress")
	var pe_last: Dictionary = pe2[pe2.size() - 1] if pe2.size() > 0 else {}
	_ok(pe2.size() == 2 and int(pe_last.get("granted_days", -1)) == 35 and int(pe_last.get("requested_days", -1)) == 35 and int(pe_last.get("work_done", -1)) == 60 and int(pe_last.get("year", 0)) == DEF_YEAR + 1 and int(pe_last.get("month", 0)) == 1 and int(pe_last.get("day", 0)) in [1, 2], "t22.17 跨年后 1 月（1/1 或 1/2）续 35 工日到 60/60（保留 25 未丢）恰 2 条进度", _canon(pe_last))
	var act_after: Dictionary = _wv(s).get("active_by_region", {})
	var act_after_is_empty: bool = act_after.has(RID_QX) and typeof(act_after.get(RID_QX)) == TYPE_DICTIONARY and (act_after.get(RID_QX) as Dictionary).is_empty()
	_ok(int(_wv(s).get("levels", {}).get(RID_QX, -1)) == 1 and int(_wv(s).get("capacity_bonus", {}).get(RID_QX, -1)) == 600 and act_after_is_empty, "t22.18 跨年完工：等级 1 容量 600 active 清空", _canon({"lv": _wv(s).get("levels", {}), "cb": _wv(s).get("capacity_bonus", {}), "act": _wv(s).get("active_by_region", {})}))
	var evs: Array = _wevents(s)
	_ok(evs.size() == 1 and str(evs[0].get("kind", "")) == "works_completed" and int(evs[0].get("tick", {}).get("year", 0)) == DEF_YEAR + 1 and int(evs[0].get("tick", {}).get("month", 0)) == 1 and int(evs[0].get("tick", {}).get("day", 0)) in [1, 2] and int(evs[0].get("level", -1)) == 1 and int(evs[0].get("capacity_bonus_he", -1)) == 600, "t22.19 完工事件 1 条 tick = -769/1（1/1 或 1/2）、level=1、capacity_bonus_he=600", _canon(evs))
	_ok(_count_wkind(s, "works_completed") == 1 and _count_wkind(s, "works_start") == 1 and _count_fiscal_kind(s, "works_grain_deduct") == 1 and _grain(s) == 2880, "t22.20 跨年无重复扣粮/开工/完工", _canon({"wc": _count_wkind(s, "works_completed"), "ws": _count_wkind(s, "works_start"), "gd": _count_fiscal_kind(s, "works_grain_deduct"), "grain": _grain(s)}))
	var u_new: Dictionary = _fv(s).get("corvee_usage", {})
	_ok(int(u_new.get(RID_QX, {}).get("used_year", -1)) == 35 and int(u_new.get(RID_QX, {}).get("used_month_by_month", {}).get("1", -1)) == 35 and int(_fv(s).get("corvee_adult_males_year_start", {}).get(RID_QX, 0)) > 0, "t22.21 新年力役额度刷新后只计 35（去年 25 不占新年额度），prev-year 25+35=60", _canon(_fv(s).get("corvee_usage", {})))
	var rm22: Dictionary = s.read_model()
	_ok((rm22.get("works", {}).get("active", ["x"]) as Array).is_empty() and int(rm22.get("granary", {}).get("granary_capacity_bonus_by_region", {}).get(RID_QX, -1)) == 600 and int(rm22.get("works", {}).get("levels_by_region", {}).get(RID_QX, -1)) == 1 and int(rm22.get("works", {}).get("capacity_bonus_by_region", {}).get(RID_QX, -1)) == 600, "t22.22 ReadModel 跨年后等级/容量/active 投影一致", _canon({"rm_w": rm22.get("works", {}), "rm_g": rm22.get("granary", {})}))


# ================================================================
# t23 坏 schema / 坏版本快照恢复被拒，且无半初始化会话
# ================================================================
func _try_restore(snap_bad: Dictionary, fx: Dictionary) -> Dictionary:
	return Factory.restore_wired_m3(snap_bad, fx)


func _t23() -> void:
	print("[n1w] t23 坏 schema/坏版本快照恢复被拒（一次性校验，无半初始化会话）")
	var b: Dictionary = _fresh(3000)
	var s = b["session"]
	var fx: Dictionary = b["fx"]
	var _rc: Dictionary = _ws(b["gateway"], "bad-k1", "bad-r1")
	_ok(bool(_rc.get("ok", false)), "t23.0 基线会话开工 ok", str(_rc.get("code", "")))
	var _r: Dictionary = s.run_day()
	_ok(bool(_r.get("ok", false)) and int(_wv(s).get("levels", {}).get(RID_QX, -1)) == 1, "t23.0b 基线会话 1 级完工", _canon(_wv(s).get("levels", {})))
	var base: Dictionary = s.snapshot()
	var good: Dictionary = _try_restore(base.duplicate(true), fx)
	_ok(bool(good.get("ok", false)), "t23.1 未损坏快照恢复 ok（对照）", str(good.get("code", "")))
	# (a) 缺 works 模块状态
	var c1: Dictionary = base.duplicate(true)
	(c1["modules"] as Dictionary).erase("works")
	var r1: Dictionary = _try_restore(c1, fx)
	_ok(not bool(r1.get("ok", true)) and str(r1.get("code", "")) == "MISSING_WORKS_STATE" and not r1.has("session"), "t23.2 缺 modules.works → MISSING_WORKS_STATE 且无 session", _canon({"ok": r1.get("ok", ""), "code": r1.get("code", ""), "has_session": r1.has("session")}))
	# (b) works_v1 非字典
	var c2: Dictionary = base.duplicate(true)
	c2["modules"]["works"]["works_v1"] = 5
	var r2: Dictionary = _try_restore(c2, fx)
	_ok(not bool(r2.get("ok", true)) and str(r2.get("code", "")) == "WORKS_STATE_CORRUPT" and not r2.has("session"), "t23.3 works_v1 非字典 → WORKS_STATE_CORRUPT 且无 session", _canon({"ok": r2.get("ok", ""), "code": r2.get("code", ""), "has_session": r2.has("session")}))
	# (c) schema_version 不支持
	var c3: Dictionary = base.duplicate(true)
	c3["modules"]["works"]["works_v1"]["schema_version"] = 2
	var r3: Dictionary = _try_restore(c3, fx)
	_ok(not bool(r3.get("ok", true)) and str(r3.get("code", "")) == "WORKS_STATE_VERSION" and not r3.has("session"), "t23.4 schema_version=2 → WORKS_STATE_VERSION 且无 session", _canon({"ok": r3.get("ok", ""), "code": r3.get("code", ""), "has_session": r3.has("session")}))
	var c3b: Dictionary = base.duplicate(true)
	c3b["modules"]["works"]["works_v1"].erase("schema_version")
	var r3b: Dictionary = _try_restore(c3b, fx)
	_ok(not bool(r3b.get("ok", true)) and str(r3b.get("code", "")) == "WORKS_STATE_VERSION", "t23.5 缺 schema_version → WORKS_STATE_VERSION", str(r3b.get("code", "")))
	# (d) levels 越界
	var c4: Dictionary = base.duplicate(true)
	c4["modules"]["works"]["works_v1"]["levels"][RID_QX] = -1
	var r4: Dictionary = _try_restore(c4, fx)
	_ok(not bool(r4.get("ok", true)) and str(r4.get("code", "")) == "WORKS_STATE_CORRUPT", "t23.6 levels 负值 → WORKS_STATE_CORRUPT", str(r4.get("code", "")))
	var c4b: Dictionary = base.duplicate(true)
	c4b["modules"]["works"]["works_v1"]["levels"][RID_QX] = 4
	var r4b: Dictionary = _try_restore(c4b, fx)
	_ok(not bool(r4b.get("ok", true)) and str(r4b.get("code", "")) == "WORKS_STATE_CORRUPT", "t23.7 levels 超过 max_level → WORKS_STATE_CORRUPT", str(r4b.get("code", "")))
	# (e) capacity_bonus 与 levels 不一致
	var c5: Dictionary = base.duplicate(true)
	c5["modules"]["works"]["works_v1"]["capacity_bonus"][RID_QX] = 1200
	var r5: Dictionary = _try_restore(c5, fx)
	_ok(not bool(r5.get("ok", true)) and str(r5.get("code", "")) == "WORKS_STATE_CORRUPT", "t23.8 capacity_bonus 与 levels 不一致 → WORKS_STATE_CORRUPT", str(r5.get("code", "")))
	# (f) ledger seq 不连续
	var c6: Dictionary = base.duplicate(true)
	c6["modules"]["works"]["works_v1"]["ledger"][0]["seq"] = 9
	var r6: Dictionary = _try_restore(c6, fx)
	_ok(not bool(r6.get("ok", true)) and str(r6.get("code", "")) == "WORKS_STATE_CORRUPT", "t23.9 ledger seq 不连续 → WORKS_STATE_CORRUPT", str(r6.get("code", "")))
	# (g) next_seq 与 ledger 长度不一致
	var c7: Dictionary = base.duplicate(true)
	c7["modules"]["works"]["works_v1"]["next_seq"] = 99
	var r7: Dictionary = _try_restore(c7, fx)
	_ok(not bool(r7.get("ok", true)) and str(r7.get("code", "")) == "WORKS_STATE_CORRUPT", "t23.10 next_seq 与 ledger 长度不一致 → WORKS_STATE_CORRUPT", str(r7.get("code", "")))
	# (h) active_by_region 缺地区
	var c8: Dictionary = base.duplicate(true)
	(c8["modules"]["works"]["works_v1"]["active_by_region"] as Dictionary).erase(RID2)
	var r8: Dictionary = _try_restore(c8, fx)
	_ok(not bool(r8.get("ok", true)) and str(r8.get("code", "")) == "WORKS_STATE_CORRUPT", "t23.11 active_by_region 缺地区 → WORKS_STATE_CORRUPT", str(r8.get("code", "")))
	# (i) active 项 work_done 越界（=work_required）
	var sA_b: Dictionary = _fresh(3000)
	var sA = sA_b["session"]
	var _rcA: Dictionary = _ws(sA_b["gateway"], "badA-k1", "badA-r1")
	var baseA: Dictionary = sA.snapshot()
	var c9: Dictionary = baseA.duplicate(true)
	c9["modules"]["works"]["works_v1"]["active_by_region"][RID_QX]["work_done"] = 60
	var r9: Dictionary = _try_restore(c9, sA_b["fx"])
	_ok(bool(_rcA.get("ok", false)) and not bool(r9.get("ok", true)) and str(r9.get("code", "")) == "WORKS_STATE_CORRUPT", "t23.12 active work_done=60 越界 → WORKS_STATE_CORRUPT", str(r9.get("code", "")))
	# (j) active level_target 与 levels 不一致
	var c10: Dictionary = baseA.duplicate(true)
	c10["modules"]["works"]["works_v1"]["active_by_region"][RID_QX]["level_target"] = 2
	var r10: Dictionary = _try_restore(c10, sA_b["fx"])
	_ok(not bool(r10.get("ok", true)) and str(r10.get("code", "")) == "WORKS_STATE_CORRUPT", "t23.13 active level_target≠levels+1 → WORKS_STATE_CORRUPT", str(r10.get("code", "")))
	# (k) active work_required 非 60
	var c11: Dictionary = baseA.duplicate(true)
	c11["modules"]["works"]["works_v1"]["active_by_region"][RID_QX]["work_required"] = 30
	var r11: Dictionary = _try_restore(c11, sA_b["fx"])
	_ok(not bool(r11.get("ok", true)) and str(r11.get("code", "")) == "WORKS_STATE_CORRUPT", "t23.14 active work_required≠60 → WORKS_STATE_CORRUPT", str(r11.get("code", "")))
	# (l) active status 非 active / project_type 非 granary
	var c12: Dictionary = baseA.duplicate(true)
	c12["modules"]["works"]["works_v1"]["active_by_region"][RID_QX]["status"] = "done"
	var r12: Dictionary = _try_restore(c12, sA_b["fx"])
	_ok(not bool(r12.get("ok", true)) and str(r12.get("code", "")) == "WORKS_STATE_CORRUPT", "t23.15 active status≠active → WORKS_STATE_CORRUPT", str(r12.get("code", "")))
	var c13: Dictionary = baseA.duplicate(true)
	c13["modules"]["works"]["works_v1"]["active_by_region"][RID_QX]["project_type"] = "road"
	var r13: Dictionary = _try_restore(c13, sA_b["fx"])
	_ok(not bool(r13.get("ok", true)) and str(r13.get("code", "")) == "WORKS_STATE_CORRUPT", "t23.16 active project_type≠granary → WORKS_STATE_CORRUPT", str(r13.get("code", "")))
	# (m) region_ids 空 / 重复
	var c14: Dictionary = base.duplicate(true)
	c14["modules"]["works"]["works_v1"]["region_ids"] = []
	var r14: Dictionary = _try_restore(c14, fx)
	_ok(not bool(r14.get("ok", true)) and str(r14.get("code", "")) == "WORKS_STATE_CORRUPT" and not r14.has("session"), "t23.17 region_ids 空 → WORKS_STATE_CORRUPT", str(r14.get("code", "")))
	var c15: Dictionary = base.duplicate(true)
	(c15["modules"]["works"]["works_v1"]["region_ids"] as Array).append(RID_QX)
	var r15: Dictionary = _try_restore(c15, fx)
	_ok(not bool(r15.get("ok", true)) and str(r15.get("code", "")) == "WORKS_STATE_CORRUPT", "t23.18 region_ids 重复 → WORKS_STATE_CORRUPT", str(r15.get("code", "")))
	# (n) events 非数组 / ledger 条目非字典 / idem 条目非字典
	var c16: Dictionary = base.duplicate(true)
	c16["modules"]["works"]["works_v1"]["events"] = {}
	var r16: Dictionary = _try_restore(c16, fx)
	_ok(not bool(r16.get("ok", true)) and str(r16.get("code", "")) == "WORKS_STATE_CORRUPT", "t23.19 events 非数组 → WORKS_STATE_CORRUPT", str(r16.get("code", "")))
	# (o) 被拒恢复不改传入快照（纯函数性）
	var c17: Dictionary = base.duplicate(true)
	c17["modules"]["works"]["works_v1"]["schema_version"] = 2
	var before_bad: String = _canon(c17)
	var r17: Dictionary = _try_restore(c17, fx)
	_ok(not bool(r17.get("ok", true)) and _canon(c17) == before_bad, "t23.20 坏快照恢复被拒且不改动传入字典", str(r17.get("code", "")))
	# (p) 校验通过后才提交：模块直调 restore_state 失败不改模块既有状态
	var wm = sA_b["works_module"]
	var good_state: Dictionary = wm.snapshot_state()
	var bad_state: Dictionary = (good_state as Dictionary).duplicate(true)
	bad_state["works_v1"]["active_by_region"][RID_QX]["work_done"] = 60
	var dres: Dictionary = wm.restore_state(bad_state)
	_ok(not bool(dres.get("ok", true)) and str(dres.get("code", "")) == "WORKS_STATE_CORRUPT" and _canon(wm.snapshot_state()) == _canon(good_state), "t23.21 坏状态直调 restore_state 被拒且原状态不变（一次性提交）", _canon(dres))


# ================================================================
# t24 ReadModel：字段/一致性/深拷贝/works 段 available/source
# ================================================================
func _t24() -> void:
	print("[n1w] t24 ReadModel works 段字段、与账本/投影一致、深拷贝")
	var b: Dictionary = _fresh(3000)
	var s = b["session"]
	var gw = b["gateway"]
	var rm0: Dictionary = s.read_model()
	_ok(bool(rm0.get("available", {}).get("works", false)) == true, "t24.1 M3 会话 available.works=true", _canon(rm0.get("available", {})))
	_ok(bool(rm0.get("available", {}).get("granary", false)) == true and bool(rm0.get("available", {}).get("finance", false)) == true, "t24.2 available.granary/finance=true", _canon(rm0.get("available", {})))
	var w0: Dictionary = rm0.get("works", {})
	_ok(not w0.is_empty() and str(w0.get("source", "")) == "real_rules" and w0.get("available", false) == true, "t24.3 works 段 available=true/source=real_rules", _canon({"src": w0.get("source", ""), "av": w0.get("available", "")}))
	_ok(int(w0.get("levels_by_region", {}).get(RID_QX, -1)) == 0 and int(w0.get("capacity_bonus_by_region", {}).get(RID_QX, -1)) == 0 and int(w0.get("granary_capacity_bonus_by_region", {}).get(RID_QX, -1)) == 0, "t24.4 初始等级 0、容量加成 0", _canon(w0.get("capacity_bonus_by_region", {})))
	_ok(_canon(w0.get("levels_by_region", {}).keys()) == _canon(_wv(s).get("levels", {}).keys()), "t24.5 levels_by_region 覆盖全部 8 地区", _canon(w0.get("levels_by_region", {}).keys()))
	_ok((w0.get("active", ["x"]) as Array).is_empty() and int(rm0.get("headline", {}).get("works_active_count", -1)) == 0 and int(rm0.get("headline", {}).get("works_capacity_bonus_total_he", -1)) == 0, "t24.6 初始 active 空、headline works_* 为 0", _canon(rm0.get("headline", {})))
	_ok(int(w0.get("public_works_remaining", {}).get(RID_QX, -1)) == 1200 and int(rm0.get("headline", {}).get("works_public_works_remaining_qian_total", -1)) == _sum_dict(w0.get("public_works_remaining", {})), "t24.7 public_works_remaining[RID_QX]=1200 且 headline 合计=明细和", _canon({"r": w0.get("public_works_remaining", {}), "h": rm0.get("headline", {}).get("works_public_works_remaining_qian_total", "")}))
	_ok(int(w0.get("ledger_count", -1)) == 0 and int(w0.get("events_count", -1)) == 0 and int(w0.get("last_event_seq", -1)) == 0 and int(w0.get("idempotency_keys", -1)) == 0, "t24.8 初始 ledger_count/events_count/last_event_seq/idempotency_keys=0", _canon({"lc": w0.get("ledger_count", ""), "ec": w0.get("events_count", ""), "ls": w0.get("last_event_seq", ""), "ik": w0.get("idempotency_keys", "")}))
	var rc: Dictionary = _ws(gw, "rm-k1", "rm-r1")
	_ok(bool(rc.get("ok", false)), "t24.9 开工 ok", str(rc.get("code", "")))
	var rm1: Dictionary = s.read_model()
	var w1: Dictionary = rm1.get("works", {})
	var act1: Array = w1.get("active", [])
	_ok(act1.size() == 1 and str(act1[0].get("region_id", "")) == RID_QX and str(act1[0].get("status", "")) == "active" and int(act1[0].get("work_done", -1)) == 0 and int(act1[0].get("work_required", -1)) == 60 and int(act1[0].get("level_target", -1)) == 1 and str(act1[0].get("project_id", "")) == "wrk-000001", "t24.10 开工后 works.active 1 项字段完整", _canon(act1))
	_ok(int(w1.get("public_works_remaining", {}).get(RID_QX, -1)) == 1000 and int(rm1.get("headline", {}).get("works_active_count", -1)) == 1 and int(rm1.get("headline", {}).get("works_public_works_remaining_qian_total", -1)) == 9400, "t24.11 开工后 public_works_remaining=1000、headline active_count=1 合计 9400", _canon({"r": w1.get("public_works_remaining", {}), "h": rm1.get("headline", {})}))
	_ok(int(w1.get("ledger_count", -1)) == _wledger(s).size() and int(w1.get("idempotency_keys", -1)) == 1 and int(w1.get("last_event_seq", -1)) == 0, "t24.12 works 计数与账本/幂等/事件一致", _canon({"lc": w1.get("ledger_count", ""), "ik": w1.get("idempotency_keys", ""), "ls": w1.get("last_event_seq", ""), "n": _wledger(s).size()}))
	_ok(_canon(rm1.get("finance", {}).get("works", {})) == _canon(w1), "t24.13 finance.works 子块与顶层 works 段一致", "diff")
	var _r: Dictionary = s.run_day()
	_ok(bool(_r.get("ok", false)), "t24.14 run_day 完工 ok", str(_r.get("code", "")))
	var rm2: Dictionary = s.read_model()
	var w2: Dictionary = rm2.get("works", {})
	_ok(int(w2.get("levels_by_region", {}).get(RID_QX, -1)) == 1 and int(w2.get("capacity_bonus_by_region", {}).get(RID_QX, -1)) == 600 and int(w2.get("granary_capacity_bonus_by_region", {}).get(RID_QX, -1)) == 600, "t24.15 完工后 ReadModel 等级 1/容量 600", _canon({"lv": w2.get("levels_by_region", {}), "cb": w2.get("capacity_bonus_by_region", {})}))
	_ok((w2.get("active", ["x"]) as Array).is_empty() and int(rm2.get("headline", {}).get("works_active_count", -1)) == 0 and int(rm2.get("headline", {}).get("works_capacity_bonus_total_he", -1)) == 600, "t24.16 完工后 active 空、headline 容量总加成 600", _canon({"a": w2.get("active", []), "h": rm2.get("headline", {})}))
	_ok(int(w2.get("ledger_count", -1)) == 3 and int(w2.get("events_count", -1)) == 1 and int(w2.get("last_event_seq", -1)) == 1 and int(w2.get("idempotency_keys", -1)) == 1, "t24.17 完工后 ledger_count=3/events=1/last_event_seq=1/idem=1", _canon({"lc": w2.get("ledger_count", ""), "ec": w2.get("events_count", ""), "ls": w2.get("last_event_seq", ""), "ik": w2.get("idempotency_keys", "")}))
	_ok(rm2.get("meta", {}).get("read_only", false) == true, "t24.18 meta.read_only=true", _canon(rm2.get("meta", {})))
	var tl: Array = rm2.get("timeline", [])
	var tl_ok := tl.size() >= 2
	for it in tl:
		if typeof(it) != TYPE_DICTIONARY or str(it.get("kind", "")) == "" or str(it.get("receipt_id", "")) == "" or not it.has("tick") or not it.has("visibility"):
			tl_ok = false
	_ok(tl_ok, "t24.19 timeline 条目含 tick/kind/receipt_id/visibility", str(tl.size()))
	# 深拷贝
	var rmA: Dictionary = s.read_model()
	rmA["works"]["levels_by_region"][RID_QX] = 99
	rmA["works"]["capacity_bonus_by_region"][RID_QX] = 12345
	rmA["works"]["active"].append({"region_id": "hack"})
	rmA["granary"]["granary_capacity_bonus_by_region"][RID_QX] = 7
	rmA["granary"]["regions"][0]["capacity"] = -1
	rmA["finance"]["works"]["levels_by_region"][RID_QX] = 77
	rmA["finance"]["works"]["active"].append({"x": 1})
	rmA["headline"]["works_capacity_bonus_total_he"] = -1
	rmA["headline"]["works_active_count"] = 9
	rmA["timeline"].clear()
	var rmB: Dictionary = s.read_model()
	_ok(int(rmB.get("works", {}).get("levels_by_region", {}).get(RID_QX, -1)) == 1 and int(rmB.get("works", {}).get("capacity_bonus_by_region", {}).get(RID_QX, -1)) == 600, "t24.20 深拷贝：改读模型 works.levels/capacity 不影响后续 read_model", _canon({"lv": rmB.get("works", {}).get("levels_by_region", {}), "cb": rmB.get("works", {}).get("capacity_bonus_by_region", {})}))
	_ok((rmB.get("works", {}).get("active", ["x"]) as Array).is_empty() and int(rmB.get("works", {}).get("capacity_bonus_by_region", {}).get(RID_QX, -1)) == 600, "t24.21 深拷贝：改 works.active 数组不影响后续 read_model", _canon(rmB.get("works", {}).get("active", [])))
	_ok(int(rmB.get("granary", {}).get("granary_capacity_bonus_by_region", {}).get(RID_QX, -1)) == 600 and int(rmB.get("granary", {}).get("regions", [{"capacity": 0}])[0].get("capacity", -1)) != -1, "t24.22 深拷贝：改 granary 段不影响后续 read_model", _canon({"gc": rmB.get("granary", {}).get("granary_capacity_bonus_by_region", {}), "r0": rmB.get("granary", {}).get("regions", []).slice(0, 1)}))
	_ok(int(rmB.get("finance", {}).get("works", {}).get("levels_by_region", {}).get(RID_QX, -1)) == 1 and (rmB.get("finance", {}).get("works", {}).get("active", ["x"]) as Array).is_empty(), "t24.23 深拷贝：改 finance.works 不影响后续 read_model", _canon(rmB.get("finance", {}).get("works", {})))
	_ok(int(rmB.get("headline", {}).get("works_capacity_bonus_total_he", -1)) == 600 and int(rmB.get("headline", {}).get("works_active_count", -1)) == 0, "t24.24 深拷贝：改 headline works_* 不影响后续 read_model", _canon(rmB.get("headline", {})))
	_ok(rmB.get("timeline", []).size() >= 2, "t24.25 深拷贝：清空返回的 timeline 不影响后续 read_model", str(rmB.get("timeline", []).size()))
	# 与账本/快照一致
	var wl: Array = _wledger(s)
	_ok(int(rmB.get("works", {}).get("ledger_count", -1)) == wl.size() and int(rmB.get("works", {}).get("ledger_count", -1)) == 3, "t24.26 ReadModel works.ledger_count=账本长度=3", _canon({"rm": rmB.get("works", {}).get("ledger_count", ""), "led": wl.size()}))
	_ok(_canon(rmB.get("works", {}).get("levels_by_region", {})) == _canon(_wv(s).get("levels", {})) and _canon(rmB.get("works", {}).get("capacity_bonus_by_region", {})) == _canon(_wv(s).get("capacity_bonus", {})), "t24.27 ReadModel works 投影与 works_v1 快照逐项一致", "diff")
	_ok(_canon(rmB.get("works", {}).get("constants", {})) == _canon(EXPECTED_CONSTANTS), "t24.28 ReadModel works.constants 与真实常量一致", _canon(rmB.get("works", {}).get("constants", {})))
	# 入参 sections 过滤：只有 works 时也至少包含 works
	var rmW: Dictionary = s.read_model(["works"])
	_ok(_canon(rmW.get("works", {})) == _canon(rmB.get("works", {})), "t24.29 read_model([\"works\"]) 返回的 works 段与全量一致", "diff")
	_ok(_canon(rmB.get("granary", {}).get("granary_capacity_bonus_by_region", {})) == _canon(rmB.get("finance", {}).get("works", {}).get("granary_capacity_bonus_by_region", {})), "t24.30 granary 投影与 finance.works 投影一致", "diff")
	_ok(_canon(rmB.get("finance", {}).get("works", {}).get("active", [])) == _canon(rmB.get("works", {}).get("active", [])), "t24.31 finance.works.active 与 works.active 一致", _canon(rmB.get("finance", {}).get("works", {}).get("active", [])))
	_ok(int(rmB.get("granary", {}).get("granary_capacity_bonus_by_region", {}).get(RID_QX, -1)) == 600 and (rmB.get("works", {}).get("granary_capacity_bonus_by_region", {}) as Dictionary).size() == 8, "t24.32 granary_capacity_bonus_by_region 覆盖 8 地区且 [RID_QX]=600", _canon(rmB.get("works", {}).get("granary_capacity_bonus_by_region", {})))
	_ok(not rmB.has("writes") and not rmB.get("meta", {}).has("writes") and not rmB.get("meta", {}).has("write_handler"), "t24.33 ReadModel 无写入口/write_handler 字段", _canon(rmB.get("meta", {})))


# ================================================================
# t25 M2 旧工厂入口行为不变：无 works 段/works 字段，无 works_start 意图
# ================================================================
func _t25() -> void:
	print("[n1w] t25 M2 旧工厂入口行为不变：无 works 模块/段/意图")
	var fx: Dictionary = Factory.load_fixtures()
	var m2: Dictionary = Factory.build_wired_m2(fx, SEED, NATION)
	_ok(bool(m2.get("ok", false)), "t25.1 build_wired_m2 ok", str(m2.get("code", "")))
	_ok(not m2.has("works_module") and m2.has("budget_module") and m2.has("officials_module") and m2.has("gateway"), "t25.2 build_wired_m2 返回不含 works_module（旧入口结构不变）", _canon(m2.keys()))
	var s2 = m2["session"]
	_ok(s2.module_names() == ["officials", "budget"], "t25.3 M2 会话模块顺序 officials→budget（无 works）", _canon(s2.module_names()))
	_ok(not s2.has_module("works") and not s2.has_handler("works_start"), "t25.4 M2 会话无 works 模块、无 works_start handler", _canon({"has_mod": s2.has_module("works"), "has_h": s2.has_handler("works_start")}))
	_ok(s2.allowed_intent_kinds("ai").find("works_start") == -1, "t25.5 M2 ai 意图目录不含 works_start", _canon(s2.allowed_intent_kinds("ai")))
	var rm2: Dictionary = s2.read_model()
	_ok(not rm2.has("works"), "t25.6 M2 ReadModel 无顶层 works 段", _canon(rm2.keys()))
	_ok(bool(rm2.get("available", {}).get("works", true)) == false, "t25.7 M2 available.works=false", _canon(rm2.get("available", {})))
	_ok(not (rm2.get("granary", {}) as Dictionary).has("granary_capacity_bonus_by_region"), "t25.8 M2 granary 段无 granary_capacity_bonus_by_region", _canon(rm2.get("granary", {}).keys()))
	_ok(not (rm2.get("finance", {}) as Dictionary).has("works"), "t25.9 M2 finance 段无 works 子块", _canon(rm2.get("finance", {}).keys()))
	_ok(not (rm2.get("headline", {}) as Dictionary).has("works_capacity_bonus_total_he") and not (rm2.get("headline", {}) as Dictionary).has("works_active_count") and not (rm2.get("headline", {}) as Dictionary).has("works_public_works_remaining_qian_total"), "t25.10 M2 headline 无 works_* 字段", _canon(rm2.get("headline", {}).keys()))
	var gw2 = m2["gateway"]
	var rc: Dictionary = _ws(gw2, "m2-k1", "m2-r1")
	_ok(not bool(rc.get("ok", true)) and str(rc.get("code", "")) == "UNKNOWN_INTENT" and str(rc.get("status", "")) == "rejected", "t25.11 M2 网关提交 works_start → UNKNOWN_INTENT", _canon({"ok": rc.get("ok", ""), "code": rc.get("code", ""), "status": rc.get("status", "")}))
	_ok(not (s2.snapshot().get("modules", {}) as Dictionary).has("works"), "t25.12 M2 快照 modules 不含 works", _canon((s2.snapshot().get("modules", {}) as Dictionary).keys()))
	_ok(int(budget_avail(s2)) >= 0, "t25.13 M2 会话仍可正常读用预算模块", str(budget_avail(s2)))
	# M2 full 入口：destiny/ai 存在仍无 works
	var m2f: Dictionary = Factory.build_wired_m2_full(fx, SEED, NATION)
	_ok(bool(m2f.get("ok", false)) and (m2f["session"] as Object).has_method("module_names") and not (m2f["session"].module_names() as Array).has("works") and (m2f["session"].module_names() as Array).has("destiny"), "t25.14 build_wired_m2_full 仍无 works（旧全量入口不变）", _canon(m2f["session"].module_names() if bool(m2f.get("ok", false)) else m2f))
	var rm2f: Dictionary = m2f["session"].read_model() if bool(m2f.get("ok", false)) else {}
	_ok(not rm2f.has("works") and bool(rm2f.get("available", {}).get("works", true)) == false, "t25.15 M2 full ReadModel 亦无 works 段", _canon(rm2f.get("available", {})))
	# M2 快照恢复（旧入口 restore_wired_m2）仍 ok 且无 works
	var snap2: Dictionary = s2.snapshot()
	var r2: Dictionary = Factory.restore_wired_m2(snap2, fx)
	_ok(bool(r2.get("ok", false)) and r2.has("session") and not (r2["session"].snapshot().get("modules", {}) as Dictionary).has("works") and (r2["session"].module_names() as Array) == ["officials", "budget"], "t25.16 restore_wired_m2 仍 ok 且无 works", _canon({"ok": r2.get("ok", ""), "code": r2.get("code", "")}))
	var m3: Dictionary = Factory.build_wired_m3(fx, SEED, NATION)
	_ok(bool(m3.get("ok", false)) and m3.has("works_module") and (m3["session"].module_names() as Array).has("works"), "t25.17 build_wired_m3 才带 works_module", _canon(m3.keys()))
	_ok(not (m2.keys() as Array).has("works_module") and (m3.keys() as Array).has("works_module"), "t25.18 新旧入口返回键集区分", _canon(m3.keys()))


func budget_avail(s) -> int:
	var rm: Dictionary = s.read_model()
	var avail: Dictionary = rm.get("finance", {}).get("budget", {}).get("public_works_available", {})
	return int(avail.get(RID_QX, -1))


# ================================================================
# t26 UI 只读静态扫描：ui 代码不出现 works_start/works_v1/gateway.submit
# ================================================================
func _scan_files(dir_path: String, out: Array) -> void:
	var d: DirAccess = DirAccess.open(dir_path)
	if d == null:
		return
	d.list_dir_begin()
	var n: String = d.get_next()
	while n != "":
		if d.current_is_dir():
			if n != "." and n != "..":
				_scan_files(dir_path + "/" + n, out)
		else:
			out.append(dir_path + "/" + n)
		n = d.get_next()
	d.list_dir_end()


func _t26() -> void:
	print("[n1w] t26 UI 只读静态扫描（ui 代码不出现 works 写入口）")
	var files: Array = []
	_scan_files("res://godot/scripts/ui", files)
	var scanned: int = 0
	var hits: Array = []
	var tokens: Array = ["works_start", "works_v1", "gateway.submit(", "claim_public_works", "corvee_consume", "call_handler("]
	for f in files:
		var fs: String = str(f)
		if fs.ends_with(".uid"):
			continue
		scanned += 1
		var txt: String = FileAccess.get_file_as_string(fs)
		for tk in tokens:
			if txt.contains(str(tk)):
				hits.append(fs + " :: " + str(tk))
	_ok(files.size() > 0 and scanned >= 10, "t26.1 扫描到 ui 文本文件 ≥10", str(files.size()))
	_ok(hits.is_empty(), "t26.2 godot/scripts/ui/** 不含 works 写入口/直接会话写调用", _canon(hits))
	print("[n1w] t26 ui scanned=%d hits=%d" % [scanned, hits.size()])
	var b: Dictionary = _fresh(3000)
	var rm: Dictionary = b["session"].read_model()
	_ok(rm.get("meta", {}).get("read_only", false) == true and not rm.has("call_handler") and not rm.has("submit"), "t26.3 ReadModel 只读：meta.read_only=true、无 submit/call_handler 入口", _canon(rm.get("meta", {})))
	_ok(not (b["session"] as Object).has_method("write_works") and not (b["session"] as Object).has_method("set_works"), "t26.4 会话无写 works 的旁路方法（写只走 intent）", "n/a")


# ================================================================
# t27 默认真实夹具/真实常量最终确认（grain=0 被拒不落账；常量 60/200/120）
# ================================================================
func _t27() -> void:
	print("[n1w] t27 默认真实夹具最终确认：grain=0 拒绝无副作用，常量 60/200/120 未被替换")
	var fx: Dictionary = Factory.load_fixtures()
	var fixture_grain: int = int(fx.get("w4_tables", {}).get("w4_fiscal_params", {}).get("initial_treasury_grain_he", -1))
	_ok(fixture_grain == 0 and int(fx.get("w4_tables", {}).get("w4_initial_treasury", {}).get("initial_treasury_grain_he", -1)) == 0, "t27.1 默认真实夹具初始国库粮=0（两处）", str(fixture_grain))
	_ok(Factory.build_wired_m3_default(SEED, NATION).get("ok", false) == true, "t27.2 build_wired_m3_default ok", "n/a")
	var b: Dictionary = _fresh(0)
	var s = b["session"]
	var gw = b["gateway"]
	var rm: Dictionary = s.read_model()
	_ok(_canon(rm.get("works", {}).get("constants", {})) == _canon(EXPECTED_CONSTANTS), "t27.3 默认真实常量 200/120/60/600/3/1-15", _canon(rm.get("works", {}).get("constants", {})))
	var core_before: String = _state_core(s)
	var budget_before: Dictionary = b["budget_module"].budget_view()
	var rc: Dictionary = _ws(gw, "final-k1", "final-r1")
	_ok(not bool(rc.get("ok", true)) and str(rc.get("code", "")) == "INSUFFICIENT_GOODS", "t27.4 默认夹具(粮 0)直接开工 → INSUFFICIENT_GOODS（预期）", _canon({"ok": rc.get("ok", ""), "code": rc.get("code", "")}))
	_ok(_state_core(s) == core_before, "t27.5 拒绝前后状态不变", "changed")
	_ok(_canon(b["budget_module"].budget_view()) == _canon(budget_before), "t27.6 预算视图完全不变（未认领）", "diff")
	var w: Dictionary = _wv(s)
	_ok(_wledger(s).is_empty() and _wevents(s).is_empty() and (w.get("idem", {}) as Dictionary).is_empty() and (w.get("active_by_region", {}) as Dictionary).get(RID_QX, {"x": 1}) == {} and int(w.get("next_seq", -1)) == 1, "t27.7 works 状态完全未变", _canon(w))
	_ok(_count_fiscal_kind(s, "works_grain_deduct") == 0 and _count_fiscal_kind(s, "corvee_consume") == 0 and _count_fiscal_kind(s, "works_grain_deduct") == 0, "t27.8 无新增扣粮/力役财政账本", "n/a")
	var r: Dictionary = s.run_day()
	_ok(bool(r.get("ok", false)) and (r.get("module_errors", []) as Array).is_empty() and _grain(s) == 0, "t27.9 无工程 run_day 正常无 module_errors，粮仍 0", _canon({"ok": r.get("ok", ""), "merr": r.get("module_errors", []), "grain": _grain(s)}))
	_ok(_grain(s) == 0 and int(_wv(s).get("levels", {}).get(RID_QX, -1)) == 0, "t27.10 最终：粮 0、等级 0（默认夹具不能靠 run_day 自发开工）", _canon({"grain": _grain(s), "lv": _wv(s).get("levels", {})}))


# ================================================================
# t28 证据完整性（离线、无网络/无大模型依赖声明检查）
# ================================================================
func _t28() -> void:
	print("[n1w] t28 证据文件完整性与离线约束静态检查")
	var root: String = ProjectSettings.globalize_path("res://")
	if not root.ends_with("/"):
		root += "/"
	var base: String = root + "docs/N1_收口_降本增效/evidence/M3/S09/"
	var req: Array = ["impl_summary.md", "test_summary.md", "test_works.log", "regression.log", "ui_scan.txt"]
	for fn in req:
		var p: String = base + str(fn)
		var exists: bool = FileAccess.file_exists(p)
		var sz: int = FileAccess.get_file_as_string(p).length() if exists else -1
		_ok(exists and sz > 0, "t28 证据文件存在且非空: " + str(fn), p + " size=" + str(sz))
	var gw = _fresh(3000)["gateway"]
	var gw_src: String = FileAccess.get_file_as_string("res://godot/scripts/core/n1_intent_gateway.gd")
	var works_src: String = FileAccess.get_file_as_string("res://godot/scripts/w4/w4_works_min.gd")
	var net_tokens: Array = ["HTTP" + "Request", "HTTP" + "Client", "WebSocket" + "Peer", "StreamPeer" + "TCP", "OS." + "execute", "LL" + "M", "open" + "ai", "lm" + "studio"]
	var hits: Array = []
	for tk in net_tokens:
		if gw_src.contains(str(tk)) or works_src.contains(str(tk)):
			hits.append(str(tk))
	_ok(hits.is_empty(), "t28.x works/gateway 实现无网络/无大模型依赖（离线可跑）", _canon(hits))
	var self_src: String = FileAccess.get_file_as_string("res://tests/run_n1_works_tests.gd")
	var self_hits: Array = []
	for tk in net_tokens:
		if self_src.contains(str(tk)):
			self_hits.append(str(tk))
	_ok(self_hits.is_empty(), "t28.y 测试脚本自身无网络/无大模型调用", _canon(self_hits))
	_ok(gw.has_method("submit"), "t28.z gateway 可用（已构造会话）", "n/a")


func _run_all() -> void:
	_fx_default = Factory.load_fixtures()
	_t01()
	_t02()
	_t03()
	_t04()
	_t05()
	_t06()
	_t07()
	_t08()
	_t09()
	_t10()
	_t11()
	_t12()
	_t13()
	_t14()
	_t15()
	_t16()
	_t17()
	_t18()
	_t19()
	_t20()
	_t21()
	_t22()
	_t23()
	_t24()
	_t25()
	_t26()
	_t27()
	_t28()


func _init() -> void:
	_run_all()
	print("N1-WORKS RESULT passed=%d failed=%d total=%d" % [_pass, _fail, _pass + _fail])
	quit(1 if _fail > 0 else 0)
