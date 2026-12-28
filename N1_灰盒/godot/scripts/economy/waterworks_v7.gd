extends RefCounted
## W3-07 水利工程 v1（L1 标量资产，无等级/升级）。只由 EconomySession 的 v7 入口装配。

const Loader = preload("res://godot/scripts/economy/economy_loader.gd")
const KINDS := ["canal", "pond", "dyke", "well"]
const BENEFIT_KEYS := ["irrigation_points", "drainage_points", "drought_buffer_bp", "waterlog_drain_bp", "dyke_protection_bp"]
const TEMPLATE_KEYS := ["design_irrigation_points", "design_drainage_points", "design_drought_buffer_bp", "design_waterlog_drain_bp", "design_dyke_protection_bp", "service_labor_days", "service_grain_he", "service_recovery_points", "service_desilt_bp", "neglect_decay_points", "neglect_silt_add_bp", "build_labor_days", "build_grain_he"]

var _session: RefCounted = null
var _rules: RefCounted = null
var _core: RefCounted = null
var _tables: Dictionary = {}
var _hash_v7: String = ""
var _hash_v6: String = ""
var _state: Dictionary = {}
var _ledger: Array = []
var _next_fact_id: int = 1


static func _fail(code: String, msg: String, extra: Dictionary = {}) -> Dictionary:
	var out: Dictionary = {"ok": false, "code": code, "message": msg, "error": code + "：" + msg, "facts": []}
	for k in extra.keys(): out[k] = extra[k]
	return out

static func _is_int(v: Variant) -> bool:
	return typeof(v) == TYPE_INT or (typeof(v) == TYPE_FLOAT and float(v) == floor(float(v)))

static func _ord(y: int, m: int) -> int:
	return y * 12 + (m - 1)

static func _is_sorted_unique(arr: Array) -> bool:
	if arr.is_empty(): return false
	for i in range(arr.size()):
		if typeof(arr[i]) != TYPE_STRING or str(arr[i]) == "": return false
		if i > 0 and str(arr[i - 1]) >= str(arr[i]): return false
	return true

func checkpoint() -> Dictionary:
	return {"state": _state.duplicate(true), "ledger": _ledger.duplicate(true), "next_fact_id": _next_fact_id}

func restore_checkpoint(cp: Dictionary) -> void:
	_state = (cp["state"] as Dictionary).duplicate(true)
	_ledger = (cp["ledger"] as Array).duplicate(true)
	_next_fact_id = int(cp["next_fact_id"])

func init_genesis(session: RefCounted, rules: RefCounted, core: RefCounted, tables: Dictionary, hash_v7: String, hash_v6: String) -> Dictionary:
	_session = session
	_rules = rules
	_core = core
	_tables = tables
	_hash_v7 = hash_v7
	_hash_v6 = hash_v6
	_state = {"assets": {}, "engineering_budget_spent_he": {}, "next_build_seq": 1, "idempotency": {}, "service_done": {}}
	_ledger = []
	_next_fact_id = 1
	var ck: Dictionary = _rules.clock_snapshot()
	var start_year: int = int(ck["start_year"])
	var ord: int = _ord(start_year, 1)
	var active: Dictionary = {}
	for rid in _ordered_rids(): active[rid] = true
	for rid2 in active.keys():
		_state["engineering_budget_spent_he"][rid2] = {}
		_state["service_done"][rid2] = {}
	for rowv in tables["initial_waterworks"]["assets"]:
		var row: Dictionary = rowv as Dictionary
		var rid: String = str(row["region_id"])
		if not active.has(rid): continue
		var bp: Array = (row["benefit_plot_ids"] as Array).duplicate()
		bp.sort()
		var aid: String = str(row["asset_id"])
		_state["assets"][aid] = {"asset_id": aid, "region_id": rid, "kind": str(row["kind"]), "benefit_plot_ids": bp, "condition": int(row["condition"]), "silt_bp": int(row["silt_bp"]), "breached": false, "debt_labor_days": 0, "debt_grain_he": 0, "built_ym": ord, "last_service_year": start_year - 1}
	return {"ok": true, "error": "", "code": "OK"}

func snapshot_extra() -> Dictionary:
	return {"state": _state.duplicate(true), "ledger": _ledger.duplicate(true), "next_fact_id": _next_fact_id, "tables_hash": _hash_v7}

func tables_hash_v7() -> String: return _hash_v7
func tables_hash_v6() -> String: return _hash_v6

func _ordered_rids() -> Array:
	var r: Array = []
	for rid in _core._state["regions"].keys(): r.append(str(rid))
	r.sort()
	return r

func _now() -> Dictionary: return _rules.clock_snapshot()

func _template(kind: String) -> Dictionary:
	return _tables["waterworks_params"]["kind_templates"][kind]

func _append(f: Dictionary) -> Dictionary:
	var out: Dictionary = {"fact_id": _next_fact_id, "kind": str(f["kind"]), "after_old_fact_id": int(f.get("after_old_fact_id", 0))}
	var keys: Array = f.keys()
	keys.sort()
	for k in keys:
		if k == "fact_id" or k == "kind" or k == "after_old_fact_id": continue
		out[k] = f[k]
	_next_fact_id += 1
	_ledger.append(out)
	return out

func _assets_of(rid: String) -> Array:
	var out: Array = []
	for aid in _state["assets"].keys():
		if str((_state["assets"][aid] as Dictionary)["region_id"]) == rid: out.append(str(aid))
	out.sort()
	return out

func _general_available(rid: String) -> int:
	if not _core._check_region(rid).get("ok", false):
		return 0
	return int(_core.GranaryV4._balance(_core.GranaryV4._g(_core, rid), "general"))

func waterworks_grain_balance(rid: Variant) -> Dictionary:
	if typeof(rid) != TYPE_STRING or not _state["engineering_budget_spent_he"].has(str(rid)):
		return _fail("WATERWORKS_UNKNOWN_REGION", "未知或非激活地区")
	return {"ok": true, "code": "OK", "error": "", "region_id": str(rid), "general_available_he": _general_available(str(rid))}

func _labor_available(rid: String) -> int:
	var pr: Dictionary = _session.preview_labor(rid)
	if not bool(pr.get("ok", false)): return 0
	var lb: Dictionary = pr.get("labor", {})
	return int(lb.get("remaining_days", 0))

func _budget_remaining(rid: String, year: int) -> int:
	var b: int = int(_tables["waterworks_params"]["engineering_budget_he_by_region"][rid])
	var s: int = int((_state["engineering_budget_spent_he"][rid] as Dictionary).get(str(year), 0))
	return b - s

func _asset_region(rid: String, pid: String) -> bool:
	for rd in _tables["initial_lands"]["regions"]:
		if str(rd["region_id"]) != rid: continue
		for p in rd["plots"]:
			if str(p["id"]) == pid: return true
	return false

## 只读纯函数预留：供未来 W3-01 统一排程合并；当前不自行跨调用排程。
func build_waterworks_demands(region_id: String, year: int, month: int) -> Array:
	if not _state["engineering_budget_spent_he"].has(region_id): return []
	if int(month) != int(_tables["waterworks_params"]["maintenance_window_month"]): return []
	var total: int = 0
	for aid in _assets_of(region_id):
		var a: Dictionary = _state["assets"][aid]
		total += int(_template(str(a["kind"]))["service_labor_days"]) + int(a["debt_labor_days"])
	if total <= 0: return []
	return [{"demander": "w3_07_waterworks", "use": "water_corvee", "priority": 2, "days_needed": total}]

func _service_result(facts: Array) -> Dictionary:
	if facts.is_empty(): return _fail("WATERWORKS_SERVICE_EMPTY_BATCH", "岁修事实批次为空，不能生成岁修结果")
	var rows: Array = []
	var fs: Array = facts.duplicate(true)
	fs.sort_custom(func(a, b): return str(a.get("asset_id", "")) < str(b.get("asset_id", "")))
	for f in fs:
		rows.append({"asset_id": str(f["asset_id"]), "fact_id": int(f["fact_id"]), "labor_allocated_days": int(f["labor_allocated_days"]), "grain_allocated_he": int(f["grain_allocated_he"]), "condition_after": int(f["condition_after"]), "silt_bp_after": int(f["silt_bp_after"]), "breached_after": bool(f["breached_after"]), "labor_shortfall_days": int(f["labor_shortfall_days"]), "grain_shortfall_he": int(f["grain_shortfall_he"])})
	return {"service_key": str(facts[0]["service_key"]), "assets": rows}

func _service_facts(key: String) -> Array:
	var out: Array = []
	for f in _ledger:
		if str(f["kind"]) == "waterwork_service" and str(f.get("service_key", "")) == key: out.append(f)
	return out

func _service_idem(rid: String, year: int) -> Dictionary:
	var key: String = "svc:%s:%d" % [rid, year]
	var fs: Array = _service_facts(key)
	var ro: Dictionary = _service_result(fs)
	if not bool(ro.get("ok", true)):
		return ro
	return {"ok": true, "code": "OK", "error": "", "kind": "waterwork_service", "service_key": key, "idempotent": true, "fact_id": int(fs[0]["fact_id"]) if fs.size() > 0 else 0, "facts": fs.duplicate(true), "result": ro, "result_digest": Loader._sha256(Loader.canonical_text(ro))}

func _do_service(rid: String, year: int) -> Dictionary:
	var key: String = "svc:%s:%d" % [rid, year]
	if (_state["idempotency"] as Dictionary).has(key): return _service_idem(rid, year)
	var ck: Dictionary = _now()
	var y: int = int(ck["year"]); var m: int = int(ck["month"]); var d: int = int(ck["day"])
	var aids: Array = _assets_of(rid)
	if aids.is_empty(): return _fail("WATERWORKS_NO_ASSETS", "地区无水利资产，不能岁修：%s" % rid)
	var need_l: Array = []; var need_g: Array = []; var total_l: int = 0
	for aid in aids:
		var a: Dictionary = _state["assets"][aid]
		var t: Dictionary = _template(str(a["kind"]))
		var nl: int = int(t["service_labor_days"]) + int(a["debt_labor_days"])
		var ng: int = int(t["service_grain_he"]) + int(a["debt_grain_he"])
		need_l.append(nl); need_g.append(ng); total_l += nl
	var lab_fid: int = 0; var lab_req: int = 0; var pool: int = 0
	if total_l > 0:
		var lr: Dictionary = _session._waterworks_internal_labor_allocate({"kind": "labor_allocate", "region_id": rid, "demands": [{"demander": "w3_07_waterworks", "use": "water_corvee", "priority": 2, "days_needed": total_l}]})
		if not bool(lr.get("ok", false)):
			return _fail("WATERWORKS_SERVICE_LABOR_FAILED", "岁修工日申请失败：%s" % str(lr.get("message", lr.get("error", ""))))
		var lf: Dictionary = {}
		for ff in lr.get("facts", []):
			if str(ff.get("kind", "")) == "labor_allocation": lf = ff; break
		if lf.is_empty(): return _fail("WATERWORKS_SERVICE_LABOR_FAILED", "岁修 labor_allocate 无 labor_allocation 事实")
		lab_fid = int(lf["fact_id"]); lab_req = int(lf.get("request_id", 0)); pool = int(lf.get("days_allocated", 0))
	var remain_l: int = pool
	var made: Array = []
	for i in range(aids.size()):
		var aid2: String = str(aids[i])
		var a2: Dictionary = _state["assets"][aid2]
		var tpl: Dictionary = _template(str(a2["kind"]))
		var nl2: int = int(need_l[i]); var ng2: int = int(need_g[i])
		var alloc_l: int = mini(nl2, remain_l); remain_l -= alloc_l
		var short_l: int = nl2 - alloc_l
		var brem: int = _budget_remaining(rid, year)
		var gav: int = _general_available(rid)
		var alloc_g: int = mini(ng2, mini(maxi(brem, 0), maxi(gav, 0)))
		var short_g: int = ng2 - alloc_g
		var grain_fid: int = 0
		if alloc_g > 0:
			var wr: Dictionary = _session._waterworks_internal_withdraw({"kind": "withdraw", "region_id": rid, "account": "general", "reason": "engineering", "qty_he": alloc_g})
			if not bool(wr.get("ok", false)):
				return _fail("WATERWORKS_SERVICE_GRAIN_FAILED", "岁修工程粮支取失败：%s" % str(wr.get("message", wr.get("error", ""))))
			var wfs: Array = wr.get("facts", [])
			if wfs.is_empty(): return _fail("WATERWORKS_SERVICE_GRAIN_FAILED", "岁修 withdraw 无事实")
			grain_fid = int(wfs[0]["fact_id"])
			_state["engineering_budget_spent_he"][rid][str(year)] = int((_state["engineering_budget_spent_he"][rid] as Dictionary).get(str(year), 0)) + alloc_g
		var dl: int = int(alloc_l * 10000 / nl2) if nl2 > 0 else 10000
		var dg: int = int(alloc_g * 10000 / ng2) if ng2 > 0 else 10000
		var done_bp: int = mini(10000, mini(dl, dg))
		var recovery: int = int(int(tpl["service_recovery_points"]) * done_bp / 10000)
		var desilt: int = int(int(tpl["service_desilt_bp"]) * done_bp / 10000)
		var cb: int = int(a2["condition"]); var sb: int = int(a2["silt_bp"])
		var breach_b: bool = bool(a2["breached"])
		var debt_lb: int = int(a2["debt_labor_days"]); var debt_gb: int = int(a2["debt_grain_he"])
		var cond1: int = mini(100, cb + recovery)
		var silt1: int = maxi(0, sb - desilt)
		var unmet: int = 10000 - done_bp
		var cond2: int = maxi(0, cond1 - int(int(tpl["neglect_decay_points"]) * unmet / 10000))
		var silt2: int = mini(10000, silt1 + int(int(tpl["neglect_silt_add_bp"]) * unmet / 10000))
		var breach_a: bool = false
		var triggered: bool = false
		var cond_a: int = cond2
		if str(a2["kind"]) == "dyke":
			if not breach_b:
				if cond2 < int(_tables["waterworks_params"]["dyke_breach_condition_points"]):
					breach_a = true; triggered = true
			else:
				if done_bp == 10000:
					breach_a = false
					cond_a = maxi(cond2, int(_tables["waterworks_params"]["breach_repair_condition_floor"]))
				else:
					breach_a = true
		a2["condition"] = cond_a; a2["silt_bp"] = silt2; a2["breached"] = breach_a
		a2["debt_labor_days"] = short_l; a2["debt_grain_he"] = short_g; a2["last_service_year"] = year
		var f: Dictionary = _append({"kind": "waterwork_service", "year": y, "month": m, "day": d, "region_id": rid, "asset_id": aid2, "service_key": key, "labor_fact_id": lab_fid, "labor_request_id": lab_req, "labor_required_days": nl2, "labor_allocated_days": alloc_l, "labor_shortfall_days": short_l, "grain_withdraw_fact_id": grain_fid, "grain_required_he": ng2, "grain_allocated_he": alloc_g, "grain_shortfall_he": short_g, "condition_before": cb, "condition_after": cond_a, "silt_bp_before": sb, "silt_bp_after": silt2, "debt_labor_before": debt_lb, "debt_labor_after": short_l, "debt_grain_before": debt_gb, "debt_grain_after": short_g, "breached_before": breach_b, "breached_after": breach_a, "breach_triggered": triggered, "after_old_fact_id": _core._ledger.size()})
		made.append(f)
	if made.is_empty(): return _fail("WATERWORKS_SERVICE_EMPTY_BATCH", "岁修未生成任何水利事实")
	var ro: Dictionary = _service_result(made)
	var ph: String = Loader._sha256(Loader.canonical_text({"kind": "waterwork_service", "region_id": rid, "year": year}))
	var rdg: String = Loader._sha256(Loader.canonical_text(ro))
	var min_fid: int = int(made[0]["fact_id"])
	for ff2 in made: min_fid = mini(min_fid, int(ff2["fact_id"]))
	_state["idempotency"][key] = {"payload_hash": ph, "result_digest": rdg, "fact_id": min_fid}
	_state["service_done"][rid][str(year)] = true
	return {"ok": true, "code": "OK", "error": "", "kind": "waterwork_service", "service_key": key, "idempotent": false, "fact_id": min_fid, "facts": made.duplicate(true), "result": ro, "result_digest": rdg}

func stage_annual_service(rid: String, year: int) -> Dictionary:
	if not _state["engineering_budget_spent_he"].has(rid): return _fail("WATERWORKS_UNKNOWN_REGION", "未知或非激活地区：%s" % rid)
	var key: String = "svc:%s:%d" % [rid, year]
	if (_state["idempotency"] as Dictionary).has(key): return _service_idem(rid, year)
	return _do_service(rid, year)

func stage_annual_service_all(year: int) -> Dictionary:
	for rid in _ordered_rids():
		var r: Dictionary = stage_annual_service(rid, year)
		if not bool(r.get("ok", false)): return r
	return {"ok": true, "code": "OK", "error": ""}

func _build_payload_hash(rid: String, kind: String, plots: Array, strict_flag: bool) -> String:
	var p: Array = plots.duplicate(); p.sort()
	return Loader._sha256(Loader.canonical_text({"kind": "waterwork_build", "region_id": rid, "waterwork_kind": kind, "plot_ids": p, "strict": strict_flag}))

func _build_result_from_fact(f: Dictionary) -> Dictionary:
	var o: Dictionary = {"kind": str(f["kind"]), "fact_id": int(f["fact_id"]), "region_id": str(f["region_id"]), "client_key": str(f["client_key"]), "payload_hash": str(f["payload_hash"]), "kind_of_asset": str(f["kind_of_asset"]), "benefit_plot_ids": (f["benefit_plot_ids"] as Array).duplicate()}
	if str(f["kind"]) == "waterwork_build":
		o["asset_id"] = str(f["asset_id"]); o["built_ym"] = _ord(int(f["year"]), int(f["month"]))
		o["labor_days_spent"] = int(f["labor_days_spent"]); o["grain_he_spent"] = int(f["grain_he_spent"])
		o["budget_before_he"] = int(f["budget_before_he"]); o["budget_after_he"] = int(f["budget_after_he"])
		o["condition_after"] = int(f["condition_after"]); o["silt_bp_after"] = int(f["silt_bp_after"])
	else:
		o["labor_days_required"] = int(f["labor_days_required"]); o["labor_days_available_precheck"] = int(f["labor_days_available_precheck"])
		o["grain_he_required"] = int(f["grain_he_required"]); o["grain_he_available_precheck"] = int(f["grain_he_available_precheck"])
		o["budget_remaining_he"] = int(f["budget_remaining_he"]); o["reason_codes"] = (f["reason_codes"] as Array).duplicate(); o["strict"] = false
	return o

func _build_idem(f: Dictionary) -> Dictionary:
	var ro: Dictionary = _build_result_from_fact(f)
	return {"ok": true, "code": "OK", "error": "", "kind": str(f["kind"]), "idempotent": true, "fact_id": int(f["fact_id"]), "fact": f.duplicate(true), "result": ro, "result_digest": Loader._sha256(Loader.canonical_text(ro))}

func _validate_plots(rid: String, raw: Variant) -> Dictionary:
	if typeof(raw) != TYPE_ARRAY: return _fail("WATERWORKS_INVALID_PLOTS", "plot_ids 必须为非空数组")
	var arr: Array = raw as Array
	if arr.is_empty(): return _fail("WATERWORKS_INVALID_PLOTS", "plot_ids 不得为空")
	var seen: Dictionary = {}; var norm: Array = []
	for pv in arr:
		if typeof(pv) != TYPE_STRING or str(pv) == "": return _fail("WATERWORKS_INVALID_PLOTS", "plot_ids 元素必须为非空字符串")
		if seen.has(str(pv)): return _fail("WATERWORKS_INVALID_PLOTS", "plot_ids 原始输入重复：%s" % str(pv))
		seen[str(pv)] = true
		if not _asset_region(rid, str(pv)): return _fail("WATERWORKS_INVALID_PLOTS", "plot_id 不属于本地区：%s" % str(pv))
		var p: Dictionary = _core._plot_by_id(rid, str(pv))
		if p.is_empty() or not bool(p["cultivable"]): return _fail("WATERWORKS_INVALID_PLOTS", "plot_id 非可耕地：%s" % str(pv))
		norm.append(str(pv))
	norm.sort()
	return {"ok": true, "code": "OK", "normalized": norm}

func _client_key_ok(k: String) -> bool:
	if k.length() < 1 or k.length() > 64: return false
	for ch in k:
		if "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_.:-".find(ch) < 0: return false
	return true

func _do_build(r: Dictionary) -> Dictionary:
	var rid: String = str(r["region_id"])
	var kind: String = str(r["waterwork_kind"])
	var ckey: String = str(r["client_key"])
	var strict_flag: bool = bool(r.get("strict", false))
	if not _state["engineering_budget_spent_he"].has(rid): return _fail("WATERWORKS_UNKNOWN_REGION", "未知或非激活地区：%s" % rid)
	if not KINDS.has(kind): return _fail("WATERWORKS_INVALID_KIND", "未知水利资产类型：%s" % kind)
	if not _client_key_ok(ckey): return _fail("WATERWORKS_INVALID_CLIENT_KEY", "client_key 非法")
	var pr: Dictionary = _validate_plots(rid, r.get("plot_ids", null))
	if not bool(pr.get("ok", false)): return pr
	var norm: Array = pr["normalized"]
	var ph: String = _build_payload_hash(rid, kind, norm, strict_flag)
	var ikey: String = "bld:" + ckey
	if (_state["idempotency"] as Dictionary).has(ikey):
		var en: Dictionary = _state["idempotency"][ikey]
		if str(en.get("payload_hash", "")) != ph: return _fail("WATERWORKS_IDEMPOTENCY_CONFLICT", "同一 client_key 不同 payload")
		var f0: Dictionary = {}
		for f in _ledger:
			if int(f["fact_id"]) == int(en.get("fact_id", 0)): f0 = f; break
		if f0.is_empty(): return _fail("WATERWORKS_IDEMPOTENCY_INDEX_MISMATCH", "build 索引指向不存在事实")
		return _build_idem(f0)
	if _assets_of(rid).size() >= int(_tables["waterworks_params"]["max_assets_per_region"]):
		return _fail("WATERWORKS_ASSET_LIMIT", "地区资产数已达上限")
	var tpl: Dictionary = _template(kind)
	var need_l: int = int(tpl["build_labor_days"]); var need_g: int = int(tpl["build_grain_he"])
	var av_l: int = _labor_available(rid); var av_g: int = _general_available(rid); var brem: int = _budget_remaining(rid, int(_now()["year"]))
	var ls: bool = av_l < need_l
	var gs: bool = av_g < need_g or brem < need_g
	if ls or gs:
		if strict_flag: return _fail("WATERWORKS_BUILD_INSUFFICIENT", "新建资源不足（strict=true）")
		var reasons: Array = []
		if ls: reasons.append("LABOR_SHORTFALL")
		if gs: reasons.append("GRAIN_OR_BUDGET_SHORTFALL")
		var ck: Dictionary = _now()
		var sf: Dictionary = _append({"kind": "waterwork_build_shortfall", "year": int(ck["year"]), "month": int(ck["month"]), "day": int(ck["day"]), "region_id": rid, "client_key": ckey, "payload_hash": ph, "kind_of_asset": kind, "benefit_plot_ids": norm.duplicate(), "labor_days_required": need_l, "labor_days_available_precheck": av_l, "grain_he_required": need_g, "grain_he_available_precheck": av_g, "budget_remaining_he": brem, "reason_codes": reasons, "strict": false, "after_old_fact_id": _core._ledger.size()})
		var ro: Dictionary = _build_result_from_fact(sf)
		_state["idempotency"][ikey] = {"payload_hash": ph, "result_digest": Loader._sha256(Loader.canonical_text(ro)), "fact_id": int(sf["fact_id"])}
		return {"ok": true, "code": "OK", "error": "", "kind": "waterwork_build_shortfall", "idempotent": false, "fact_id": int(sf["fact_id"]), "fact": sf.duplicate(true), "result": ro, "result_digest": Loader._sha256(Loader.canonical_text(ro))}
	# 足额：两次旧写；失败由上层 waterworks_request 整笔回滚，同时这里返回原子失败。
	var lr: Dictionary = _session._waterworks_internal_labor_allocate({"kind": "labor_allocate", "region_id": rid, "demands": [{"demander": "w3_07_waterworks", "use": "water_construction", "priority": 5, "days_needed": need_l}]})
	if not bool(lr.get("ok", false)): return _fail("WATERWORKS_BUILD_ATOMIC_FAIL", "新建工日申请失败")
	var lf: Dictionary = {}
	for ff in lr.get("facts", []):
		if str(ff.get("kind", "")) == "labor_allocation": lf = ff; break
	if lf.is_empty() or int(lf.get("days_allocated", 0)) != need_l: return _fail("WATERWORKS_BUILD_ATOMIC_FAIL", "新建工日未足额分配")
	var wr: Dictionary = _session._waterworks_internal_withdraw({"kind": "withdraw", "region_id": rid, "account": "general", "reason": "engineering", "qty_he": need_g})
	if not bool(wr.get("ok", false)): return _fail("WATERWORKS_BUILD_ATOMIC_FAIL", "新建工程粮支取失败")
	var wf: Dictionary = (wr.get("facts", []) as Array)[0] if (wr.get("facts", []) as Array).size() > 0 else {}
	if wf.is_empty() or int(wf.get("qty_he", -1)) != need_g: return _fail("WATERWORKS_BUILD_ATOMIC_FAIL", "新建工程粮未足额支取")
	var ck2: Dictionary = _now()
	var seq: int = int(_state["next_build_seq"])
	var aid: String = "ww_%s_%s_%04d" % [rid, kind, seq]
	while (_state["assets"] as Dictionary).has(aid):
		seq += 1; aid = "ww_%s_%s_%04d" % [rid, kind, seq]
	_state["next_build_seq"] = seq + 1
	_state["engineering_budget_spent_he"][rid][str(ck2["year"])] = int((_state["engineering_budget_spent_he"][rid] as Dictionary).get(str(ck2["year"]), 0)) + need_g
	_state["assets"][aid] = {"asset_id": aid, "region_id": rid, "kind": kind, "benefit_plot_ids": norm.duplicate(), "condition": int(_tables["waterworks_params"]["initial_new_condition"]), "silt_bp": 0, "breached": false, "debt_labor_days": 0, "debt_grain_he": 0, "built_ym": _ord(int(ck2["year"]), int(ck2["month"])), "last_service_year": int(ck2["year"]) - 1}
	var f: Dictionary = _append({"kind": "waterwork_build", "year": int(ck2["year"]), "month": int(ck2["month"]), "day": int(ck2["day"]), "region_id": rid, "asset_id": aid, "kind_of_asset": kind, "benefit_plot_ids": norm.duplicate(), "client_key": ckey, "payload_hash": ph, "labor_fact_id": int(lf["fact_id"]), "labor_request_id": int(lf.get("request_id", 0)), "labor_days_spent": need_l, "grain_withdraw_fact_id": int(wf["fact_id"]), "grain_he_spent": need_g, "budget_before_he": brem, "budget_after_he": brem - need_g, "condition_after": int(_tables["waterworks_params"]["initial_new_condition"]), "silt_bp_after": 0, "after_old_fact_id": _core._ledger.size()})
	var ro2: Dictionary = _build_result_from_fact(f)
	_state["idempotency"][ikey] = {"payload_hash": ph, "result_digest": Loader._sha256(Loader.canonical_text(ro2)), "fact_id": int(f["fact_id"])}
	return {"ok": true, "code": "OK", "error": "", "kind": "waterwork_build", "idempotent": false, "fact_id": int(f["fact_id"]), "fact": f.duplicate(true), "result": ro2, "result_digest": Loader._sha256(Loader.canonical_text(ro2))}

func request(req: Variant) -> Dictionary:
	if typeof(req) != TYPE_DICTIONARY: return _fail("WATERWORKS_INVALID_ARGUMENT", "请求必须为字典")
	var r: Dictionary = req as Dictionary
	var k: String = str(r.get("kind", ""))
	if k == "waterwork_service":
		if not Loader._has_exact_keys(r, ["kind", "region_id", "year"]): return _fail("WATERWORKS_INVALID_ARGUMENT", "waterwork_service 字段非法")
		if typeof(r["region_id"]) != TYPE_STRING or not _is_int(r["year"]): return _fail("WATERWORKS_INVALID_ARGUMENT", "region_id/year 类型非法")
		var rid: String = str(r["region_id"]); var yr: int = int(r["year"])
		var key: String = "svc:%s:%d" % [rid, yr]
		if (_state["idempotency"] as Dictionary).has(key): return _service_idem(rid, yr)
		if not _state["engineering_budget_spent_he"].has(rid): return _fail("WATERWORKS_UNKNOWN_REGION", "未知或非激活地区")
		var ck: Dictionary = _now()
		if yr != int(ck["year"]) or int(ck["month"]) != int(_tables["waterworks_params"]["maintenance_window_month"]) or int(ck["day"]) != 1:
			return _fail("WATERWORKS_SERVICE_OUT_OF_WINDOW", "岁修只能在本年窗口月首日自动阶段触发")
		return _do_service(rid, yr)
	if k == "waterwork_build":
		var allowed: Array = ["kind", "region_id", "waterwork_kind", "plot_ids", "strict", "client_key"]
		for kk in r.keys():
			if not allowed.has(str(kk)): return _fail("WATERWORKS_INVALID_ARGUMENT", "waterwork_build 含未知字段：%s" % str(kk))
		for reqk in ["region_id", "waterwork_kind", "plot_ids", "client_key"]:
			if not r.has(reqk): return _fail("WATERWORKS_INVALID_ARGUMENT", "缺少字段：%s" % reqk)
		if typeof(r["region_id"]) != TYPE_STRING or typeof(r["waterwork_kind"]) != TYPE_STRING or typeof(r["client_key"]) != TYPE_STRING: return _fail("WATERWORKS_INVALID_ARGUMENT", "字段类型非法")
		if r.has("strict") and typeof(r["strict"]) != TYPE_BOOL: return _fail("WATERWORKS_INVALID_ARGUMENT", "strict 必须为布尔")
		if not r.has("strict"): r = r.duplicate(true); r["strict"] = false
		return _do_build(r)
	return _fail("WATERWORKS_UNKNOWN_KIND", "未知水利请求 kind：%s" % k)

func water_benefit_for_plot(plot_id: Variant, year: Variant, month: Variant) -> Dictionary:
	if typeof(plot_id) != TYPE_STRING or str(plot_id) == "": return _fail("WATER_BENEFIT_UNKNOWN_PLOT", "plot_id 非法")
	if not _is_int(year) or not _is_int(month): return _fail("WATER_BENEFIT_NOT_CURRENT_MONTH", "年月必须为整数")
	var ck: Dictionary = _now()
	if int(year) != int(ck["year"]) or int(month) != int(ck["month"]):
		return _fail("WATER_BENEFIT_NOT_CURRENT_MONTH", "受益查询仅支持当前时钟年月")
	var pid: String = str(plot_id)
	var owner: String = ""
	for rid in _ordered_rids():
		if not _core._plot_by_id(rid, pid).is_empty(): owner = rid; break
	if owner == "": return _fail("WATER_BENEFIT_UNKNOWN_PLOT", "未知 plot_id")
	var out: Dictionary = {}
	for k in BENEFIT_KEYS: out[k] = 0
	out["source_asset_ids"] = []
	out["plot_id"] = pid; out["year"] = int(year); out["month"] = int(month); out["ok"] = true; out["code"] = "OK"; out["error"] = ""
	var cur_ord: int = _ord(int(year), int(month))
	for aid in _assets_of(owner):
		var a: Dictionary = _state["assets"][aid]
		if not (a["benefit_plot_ids"] as Array).has(pid): continue
		if int(a["built_ym"]) > cur_ord: continue
		var factor: int = 0
		if not bool(a["breached"]):
			factor = int(clampi(int(a["condition"]), 0, 100) * 100 * (10000 - clampi(int(a["silt_bp"]), 0, 10000)) / 10000)
		var t: Dictionary = _template(str(a["kind"]))
		out["irrigation_points"] += int(int(t["design_irrigation_points"]) * factor / 10000)
		out["drainage_points"] += int(int(t["design_drainage_points"]) * factor / 10000)
		out["drought_buffer_bp"] += int(int(t["design_drought_buffer_bp"]) * factor / 10000)
		out["waterlog_drain_bp"] += int(int(t["design_waterlog_drain_bp"]) * factor / 10000)
		out["dyke_protection_bp"] += int(int(t["design_dyke_protection_bp"]) * factor / 10000)
		(out["source_asset_ids"] as Array).append(aid)
	var caps: Dictionary = _tables["waterworks_params"]["effective_caps"]
	for k2 in BENEFIT_KEYS: out[k2] = mini(int(caps[k2]), int(out[k2]))
	(out["source_asset_ids"] as Array).sort()
	return out

## 快照自有容器审计（索引/账本/服务批/资产状态基本形态）；完整日历重演由 session 的 v7 重演器负责。
func audit_extra(extra: Variant) -> Dictionary:
	if typeof(extra) != TYPE_DICTIONARY: return _fail("SNAPSHOT_VERSION_MISMATCH", "waterworks_v1 容器必须为字典")
	var ex: Dictionary = extra as Dictionary
	if not Loader._has_exact_keys(ex, ["state", "ledger", "next_fact_id", "tables_hash"]): return _fail("SNAPSHOT_VERSION_MISMATCH", "waterworks_v1 字段非法")
	if typeof(ex["state"]) != TYPE_DICTIONARY or typeof(ex["ledger"]) != TYPE_ARRAY or not _is_int(ex["next_fact_id"]) or typeof(ex["tables_hash"]) != TYPE_STRING: return _fail("SNAPSHOT_VERSION_MISMATCH", "waterworks_v1 容器字段类型非法")
	if str(ex["tables_hash"]) != _hash_v7: return _fail("WATERWORKS_TABLES_HASH_MISMATCH", "waterworks_v1.tables_hash 不一致", {"field_path": "w3_extra.waterworks_v1.tables_hash"})
	var st: Dictionary = ex["state"] as Dictionary
	if not Loader._has_exact_keys(st, ["assets", "engineering_budget_spent_he", "next_build_seq", "idempotency", "service_done"]): return _fail("SNAPSHOT_VERSION_MISMATCH", "waterworks state 字段非法")
	if typeof(st["assets"]) != TYPE_DICTIONARY or typeof(st["engineering_budget_spent_he"]) != TYPE_DICTIONARY or typeof(st["idempotency"]) != TYPE_DICTIONARY or typeof(st["service_done"]) != TYPE_DICTIONARY or not _is_int(st["next_build_seq"]) or int(st["next_build_seq"]) < 1:
		return _fail("SNAPSHOT_VERSION_MISMATCH", "waterworks state 类型非法")
	var led: Array = ex["ledger"] as Array
	if int(ex["next_fact_id"]) != led.size() + 1: return _fail("V7_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT", "waterworks next_fact_id 必须等于 ledger.size()+1")
	if typeof(st["idempotency"]) != TYPE_DICTIONARY: return _fail("WATERWORKS_IDEMPOTENCY_INDEX_MISMATCH", "idempotency 必须为字典")
	var seen_build: Dictionary = {}; var svc_facts: Dictionary = {}
	for i in range(led.size()):
		var fv: Variant = led[i]
		if typeof(fv) != TYPE_DICTIONARY: return _fail("V7_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT", "waterworks 账[%d] 非字典" % i)
		var f: Dictionary = fv as Dictionary
		if not _is_int(f.get("fact_id", null)) or int(f["fact_id"]) != i + 1: return _fail("V7_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT", "waterworks fact_id 不连续")
		if not _is_int(f.get("after_old_fact_id", null)): return _fail("V7_REPLAY_ANCHOR_MISMATCH", "waterworks 事实 after_old_fact_id 非法")
		var k: String = str(f.get("kind", ""))
		if not ["waterwork_service", "waterwork_build", "waterwork_build_shortfall"].has(k): return _fail("V7_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT", "waterworks 未知 kind：%s" % k)
		if k == "waterwork_build" or k == "waterwork_build_shortfall":
			if typeof(f.get("client_key", null)) != TYPE_STRING or typeof(f.get("payload_hash", null)) != TYPE_STRING: return _fail("WATERWORKS_IDEMPOTENCY_INDEX_MISMATCH", "build 事实缺 client_key/payload_hash")
			if typeof(f.get("benefit_plot_ids", null)) != TYPE_ARRAY or not _is_sorted_unique(f["benefit_plot_ids"]): return _fail("WATERWORKS_IDEMPOTENCY_INDEX_MISMATCH", "build benefit_plot_ids 非规范升序/非空")
			var ik: String = "bld:" + str(f["client_key"])
			if seen_build.has(ik): return _fail("WATERWORKS_IDEMPOTENCY_INDEX_MISMATCH", "同一 build key 多条事实")
			seen_build[ik] = f
			if k == "waterwork_build_shortfall" and bool(f.get("strict", true)) != false: return _fail("WATERWORKS_IDEMPOTENCY_INDEX_MISMATCH", "shortfall strict 必须为 false")
		else:
			if typeof(f.get("service_key", null)) != TYPE_STRING: return _fail("WATERWORKS_IDEMPOTENCY_INDEX_MISMATCH", "service 事实缺 service_key")
			if not svc_facts.has(str(f["service_key"])): svc_facts[str(f["service_key"])] = []
			(svc_facts[str(f["service_key"])] as Array).append(f)
	var idx: Dictionary = st["idempotency"]
	var used: Dictionary = {}
	for key in idx.keys():
		var ent: Variant = idx[key]
		if typeof(ent) != TYPE_DICTIONARY: return _fail("WATERWORKS_IDEMPOTENCY_INDEX_MISMATCH", "索引项非字典")
		var e: Dictionary = ent as Dictionary
		if not Loader._has_exact_keys(e, ["payload_hash", "result_digest", "fact_id"]): return _fail("WATERWORKS_IDEMPOTENCY_INDEX_MISMATCH", "索引项字段非法")
		if typeof(e["payload_hash"]) != TYPE_STRING or typeof(e["result_digest"]) != TYPE_STRING or not _is_int(e["fact_id"]): return _fail("WATERWORKS_IDEMPOTENCY_INDEX_MISMATCH", "索引项类型非法")
		var ks: String = str(key)
		if ks.begins_with("bld:"):
			if not seen_build.has(ks): return _fail("WATERWORKS_IDEMPOTENCY_INDEX_MISMATCH", "孤立 build 索引：%s" % ks)
			var bf: Dictionary = seen_build[ks]
			if int(e["fact_id"]) != int(bf["fact_id"]): return _fail("WATERWORKS_IDEMPOTENCY_INDEX_MISMATCH", "build 索引 fact_id 错指")
			if str(e["payload_hash"]) != str(bf["payload_hash"]): return _fail("WATERWORKS_IDEMPOTENCY_INDEX_MISMATCH", "build 索引 payload_hash 不符")
			var sflag: bool = false
			var strict_ok: bool = false
			if str(bf["kind"]) == "waterwork_build":
				var ph_f: String = _build_payload_hash(str(bf["region_id"]), str(bf["kind_of_asset"]), bf["benefit_plot_ids"], false)
				var ph_t: String = _build_payload_hash(str(bf["region_id"]), str(bf["kind_of_asset"]), bf["benefit_plot_ids"], true)
				strict_ok = str(bf["payload_hash"]) == ph_f or str(bf["payload_hash"]) == ph_t
			else:
				strict_ok = str(bf["payload_hash"]) == _build_payload_hash(str(bf["region_id"]), str(bf["kind_of_asset"]), bf["benefit_plot_ids"], false)
			if not strict_ok: return _fail("WATERWORKS_IDEMPOTENCY_INDEX_MISMATCH", "build 事实 payload_hash 不可按规范 payload 重算")
			if str(e["result_digest"]) != Loader._sha256(Loader.canonical_text(_build_result_from_fact(bf))): return _fail("WATERWORKS_IDEMPOTENCY_INDEX_MISMATCH", "build 索引 result_digest 不符")
			used[ks] = true
		elif ks.begins_with("svc:"):
			if not svc_facts.has(ks): return _fail("WATERWORKS_IDEMPOTENCY_INDEX_MISMATCH", "孤立 service 索引：%s" % ks)
			var sfs: Array = svc_facts[ks]
			var mf: int = int(sfs[0]["fact_id"])
			for sf in sfs: mf = mini(mf, int(sf["fact_id"]))
			if int(e["fact_id"]) != mf: return _fail("WATERWORKS_IDEMPOTENCY_INDEX_MISMATCH", "service 索引 fact_id 不是本批最小")
			var s0: Dictionary = sfs[0]
			var exp_ph: String = Loader._sha256(Loader.canonical_text({"kind": "waterwork_service", "region_id": str(s0["region_id"]), "year": int(s0["year"])}))
			if str(e["payload_hash"]) != exp_ph: return _fail("WATERWORKS_IDEMPOTENCY_INDEX_MISMATCH", "service 索引 payload_hash 不符")
			if str(e["result_digest"]) != Loader._sha256(Loader.canonical_text(_service_result(sfs))): return _fail("WATERWORKS_IDEMPOTENCY_INDEX_MISMATCH", "service 索引 result_digest 不符")
			used[ks] = true
		else:
			return _fail("WATERWORKS_IDEMPOTENCY_INDEX_MISMATCH", "未知索引键：%s" % ks)
	for kb in seen_build.keys():
		if not used.has(kb): return _fail("WATERWORKS_IDEMPOTENCY_INDEX_MISMATCH", "build 事实缺索引：%s" % kb)
	for ks2 in svc_facts.keys():
		if not used.has(ks2): return _fail("WATERWORKS_IDEMPOTENCY_INDEX_MISMATCH", "service 事实缺索引：%s" % ks2)
	var exp_done: Dictionary = {}
	for rid0 in _ordered_rids():
		exp_done[rid0] = {}
	for sk in svc_facts.keys():
		var parts: Array = str(sk).split(":")
		if parts.size() != 3 or parts[0] != "svc": return _fail("WATERWORKS_IDEMPOTENCY_INDEX_MISMATCH", "service_key 格式非法")
		if not exp_done.has(parts[1]): exp_done[parts[1]] = {}
		exp_done[parts[1]][parts[2]] = true
	if Loader.canonical_text(st["service_done"]) != Loader.canonical_text(exp_done): return _fail("WATERWORKS_IDEMPOTENCY_INDEX_MISMATCH", "service_done 与岁修批不一致")
	return {"ok": true, "code": "OK", "error": ""}
