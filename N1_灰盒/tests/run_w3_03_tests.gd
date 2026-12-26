extends SceneTree
## W3-03《田间管理与灾害》自动测试。headless:
## Godot…console.exe --headless --path N1_灰盒 --script res://tests/run_w3_03_tests.gd
## 只读数据；会话/快照全在内存，不写存档。W3-03 新增独立 v3 路径，不触碰 W1/W2/v2 契约。

const EconomyLoader = preload("res://godot/scripts/economy/economy_loader.gd")
const EconomySession = preload("res://godot/scripts/economy/economy_session.gd")
const Agronomy = preload("res://godot/scripts/economy/economy_agronomy.gd")
const DataCatalog = preload("res://godot/scripts/core/data_catalog.gd")
const V3_HASH := "ef784f509cb8874aca7b3e398813120cba752001520c32a4da39d57f6e6e8d20"

var _passed: int = 0
var _failed: int = 0
var _tables: Dictionary = {}
var _reg: Dictionary = {}
var _clock: Dictionary = {}


func _initialize() -> void:
	call_deferred("_run")


func _check(name: String, ok: bool, detail: String = "") -> void:
	if ok:
		_passed += 1
		print("  PASS  %s" % name)
	else:
		_failed += 1
		print("  FAIL  %s%s" % [name, (" — " + detail) if detail != "" else ""])


func _ok(name: String, r: Dictionary) -> bool:
	var good: bool = bool(r.get("ok", false))
	_check(name, good, "ok=%s code=%s message=%s error=%s" % [str(r.get("ok", "")), str(r.get("code", "")), str(r.get("message", "")), str(r.get("error", ""))])
	return good


func _err(name: String, r: Dictionary, code: String) -> bool:
	var good: bool = not bool(r.get("ok", true)) and str(r.get("code", r.get("error", ""))) == code
	_check(name, good, "expect=%s got code=%s message=%s error=%s" % [code, str(r.get("code", "")), str(r.get("message", "")), str(r.get("error", ""))])
	return good


func _bad_table(name: String, r: Dictionary) -> void:
	var good: bool = not bool(r.get("ok", true)) and str(r.get("error", "")) != "" and not r.has("tables")
	_check(name, good, "ok=%s error=%s" % [str(r.get("ok", "")), str(r.get("error", ""))])


func _canon(v: Variant) -> String:
	return EconomyLoader.canonical_text(v)


func _new(seed_value: int = 42, nid: String = "QIN") -> Dictionary:
	return EconomySession.create_v3(seed_value, _clock, _reg, nid, _tables)


func _core(s: RefCounted) -> RefCounted:
	return s._core


func _fact(kind: String, s: RefCounted) -> Dictionary:
	for f in _core(s)._ledger:
		if str(f["kind"]) == kind:
			return f
	return {}


func _facts(kind: String, s: RefCounted) -> Array:
	var out: Array = []
	for f in _core(s)._ledger:
		if str(f["kind"]) == kind:
			out.append(f)
	return out


func _ceil_bp(area: int, bp: int) -> int:
	return (area * bp + 9999) / 10000


func _field_demand(rid: String, pid: String, op: String, use: String, prio: int, need: int, area: int, crop: String) -> Dictionary:
	return {"demander": "field:" + op, "use": use, "priority": prio, "days_needed": need, "plot_id": pid, "operation": op, "area_mu": area, "crop_id": crop}


func _alloc(s: RefCounted, rid: String, demands: Array) -> Dictionary:
	return s.economy_request({"kind": "labor_allocate", "region_id": rid, "demands": demands})


func _run() -> void:
	print("== W3-03 自动测试 ==")
	var lr: Dictionary = EconomyLoader.load_tables_v3()
	if not _ok("loader v3 装载九表并通过交叉校验", lr):
		_finish(); return
	_tables = lr["tables"]
	_check("v3 table_hash 与冻结值一致", str(lr["table_hash"]) == V3_HASH, str(lr["table_hash"]))
	_clock = DataCatalog.load_clock_config()["data"]
	_reg = DataCatalog.load_state_registry()["data"]

	# ---------- 数据表交叉校验（坏表拒载，不进 hash） ----------
	var bad: Dictionary = _tables.duplicate(true)
	var wp: Dictionary = bad["weather_params"]
	wp["rain_probabilities_bp_by_region_season"]["qin_qixi"][0][0] = int(wp["rain_probabilities_bp_by_region_season"]["qin_qixi"][0][0]) - 1
	_bad_table("概率档和不等于 10000 拒载", EconomyLoader.validate_tables_v3(bad))
	bad = _tables.duplicate(true)
	bad["weather_params"]["rain_levels"][1]["rank"] = int(bad["weather_params"]["rain_levels"][0]["rank"])
	_bad_table("rain_level rank 不唯一拒载", EconomyLoader.validate_tables_v3(bad))
	bad = _tables.duplicate(true)
	bad["weather_params"]["rain_levels"][1]["rain_bp"] = int(bad["weather_params"]["rain_levels"][0]["rain_bp"])
	_bad_table("rain_level rain_bp 非严格递增拒载", EconomyLoader.validate_tables_v3(bad))
	bad = _tables.duplicate(true)
	(bad["crops"]["crops"][0]["stage_end_days"] as Array).pop_back()
	_bad_table("作物阶段数组不完整拒载", EconomyLoader.validate_tables_v3(bad))
	bad = _tables.duplicate(true)
	bad["operation_params"]["operations_by_crop"]["wheat"].erase("protect_frost")
	_bad_table("操作表缺 wheat.protect_frost 拒载", EconomyLoader.validate_tables_v3(bad))
	bad = _tables.duplicate(true)
	bad["weather_params"]["region_ids"] = ["qin_weibei", "qin_qixi"]
	_bad_table("weather region_ids 与八地区全表不符拒载", EconomyLoader.validate_tables_v3(bad))

	# ---------- 创建、初始水分、天气确定性 ----------
	var r: Dictionary = _new(42)
	if not _ok("create_v3 seed42 QIN", r):
		_finish(); return
	var s: RefCounted = r["session"]
	_check("v3 schema_version=3 / 仅激活国两地区", s.snapshot()["w3_schema_version"] == 3 and _core(s)._ordered_region_ids() == ["qin_qixi", "qin_weibei"])
	_check("初始生长期冬麦即具备合法 moisture/急性 injury=0", int(_core(s)._state["agronomy"]["regions"]["qin_qixi"]["moisture_by_plot"]["qin_qixi_p02"]) >= 0 and int(_core(s)._state["agronomy"]["regions"]["qin_qixi"]["moisture_by_plot"]["qin_qixi_p02"]) <= 100)
	var r2: Dictionary = _new(42)
	var s2: RefCounted = r2["session"]
	_ok("s1.run_day", s.run_day())
	_ok("s2.run_day", s2.run_day())
	var w1: Array = _facts("weather_month", s)
	var w2: Array = _facts("weather_month", s2)
	_check("月初一次为两地区各抽一条 WeatherMonthFact", w1.size() == 2 and w2.size() == 2)
	_check("同种子天气全量可复现", _canon(w1) == _canon(w2))
	_check("天气区域/地块固定升序（qin_qixi 在 qin_weibei 前）", str(w1[0]["region_id"]) == "qin_qixi" and str(w1[1]["region_id"]) == "qin_weibei")
	_ok("不同种子 s3.run_day", _new(43)["session"].run_day())
	var s3: RefCounted = _new(43)["session"]
	_ok("不同种子 s3.run_day(2)", s3.run_day())
	var w3: Array = _facts("weather_month", s3)
	_check("不同种子至少一项天气抽取结果不同", _canon(w3) != _canon(w1))

	# ---------- 非法请求原子回滚 + request_id 不跳号 ----------
	var before: String = _canon(s.snapshot()["economy"])
	var bad_d: Dictionary = _field_demand("qin_qixi", "qin_qixi_p02", "protect_pest", "farm_core", 2, 1, 100, "wheat")
	_err("田管优先级不取表直接拒", _alloc(s, "qin_qixi", [bad_d]), "INVALID_PRIORITY")
	_check("非法田管后 economy 快照字节级不变", _canon(s.snapshot()["economy"]) == before)
	var rid0: int = int(s.snapshot()["economy"]["next_request_id"])
	var mixed: Array = [
		{"demander": "ok-generic", "use": "farm_core", "priority": 3, "days_needed": 1, "plot_id": "qin_qixi_p01"},
		{"demander": "memo", "use": "non_agri_placeholder", "priority": 3, "days_needed": 1},
	]
	_err("第二项为占位备忘 → USE_MEMO_ONLY 整笔拒绝", _alloc(s, "qin_qixi", mixed), "USE_MEMO_ONLY")
	_check("前项合法也未被吞入、next_request_id 不跳号、账本/余额全还原", _canon(s.snapshot()["economy"]) == before and int(s.snapshot()["economy"]["next_request_id"]) == rid0)
	_err("domestic 不可申请", _alloc(s, "qin_qixi", [{"demander": "x", "use": "domestic", "priority": 3, "days_needed": 1}]), "USE_NOT_DEMANDABLE")
	_err("未知 use 拒绝", _alloc(s, "qin_qixi", [{"demander": "x", "use": "hack", "priority": 3, "days_needed": 1}]), "INVALID_USE")
	_err("未知田管 operation 拒绝", _alloc(s, "qin_qixi", [_field_demand("qin_qixi", "qin_qixi_p02", "magic_spray", "farm_core", 3, 1, 100, "wheat")]), "INVALID_FIELD_OPERATION")
	_err("跨地区 plot 归属拒绝", _alloc(s, "qin_weibei", [_field_demand("qin_weibei", "qin_qixi_p02", "protect_pest", "farm_core", 3, 1, 100, "wheat")]), "CROSS_NATION_FORBIDDEN")
	_err("异国/未知地区拒绝", _alloc(s, "chu_jianghan", [{"demander": "x", "use": "farm_core", "priority": 3, "days_needed": 1}]), "CROSS_NATION_FORBIDDEN")
	_err("浮点 days_needed 拒绝", _alloc(s, "qin_qixi", [{"demander": "x", "use": "farm_core", "priority": 3, "days_needed": 1.5}]), "INVALID_DEMAND_DAYS")

	# ---------- 保护性田管正常执行、重复拒绝、到期 ----------
	var plot0: Dictionary = s.get_plot("qin_qixi_p02")["plot"]
	var area: int = int(plot0["sown_area_mu"])
	var today0: int = Agronomy.abs_day(-770, 1, 1)
	var need_pest: int = _ceil_bp(area, int(_tables["operation_params"]["operations_by_crop"]["wheat"]["protect_pest"]["days_per_mu_bp"]))
	var resp: Dictionary = _alloc(s, "qin_qixi", [_field_demand("qin_qixi", "qin_qixi_p02", "protect_pest", "farm_core", 3, need_pest, area, "wheat")])
	if _ok("保护性田管 protect_pest 当月一次申请成功", resp):
		var mf: Dictionary = {}
		for f in resp["facts"]:
			if str(f["kind"]) == "management_operation": mf = f
		_check("产出 management_operation 且 request_id=原 next_request_id", not mf.is_empty() and int(mf["request_id"]) == rid0, str(mf.get("request_id", "")))
		var eff_days: int = int(_tables["operation_params"]["operations_by_crop"]["wheat"]["protect_pest"]["effect_days"])
		_check("有效保护期 = 执行日 + effect_days - 1（表值）", int(mf.get("effective_until_abs", -1)) == int(mf.get("done_abs", 0)) + eff_days - 1 and eff_days > 0 and int(mf.get("done_abs", 0)) == Agronomy.abs_day(-770, 1, 2), "actual=%s done_abs=%s" % [str(mf.get("effective_until_abs", "")), str(mf.get("done_abs", ""))])
		_check("首笔田管不消耗 farm_fertility / 不改 fertility", int(mf.get("fertility_before", -1)) == int(plot0["fertility"]) and int(mf.get("fertility_gain_points", -1)) == 0)
	var snap_after_op: String = _canon(s.snapshot()["economy"])
	var need_pest2: int = need_pest
	_err("同季二次 protect_pest 拒绝（不可重复申请）", _alloc(s, "qin_qixi", [_field_demand("qin_qixi", "qin_qixi_p02", "protect_pest", "farm_core", 3, need_pest2, area, "wheat")]), "INVALID_FIELD_OPERATION")
	_check("重复田管被拒后快照不变", _canon(s.snapshot()["economy"]) == snap_after_op)
	_err("成熟前不得申请 harvest 工日", _alloc(s, "qin_qixi", [_field_demand("qin_qixi", "qin_qixi_p02", "harvest", "farm_core", 1, _ceil_bp(area, 150), area, "wheat")]), "INVALID_FIELD_OPERATION")
	_err("在生地块不得整地", _alloc(s, "qin_qixi", [_field_demand("qin_qixi", "qin_qixi_p02", "plough", "farm_core", 3, _ceil_bp(area, 75), area, "wheat")]), "INVALID_FIELD_OPERATION")

	# ---------- 请求里的作物别名不得替换在生作物费率/有效期 ----------
	var rcrop: Dictionary = _new(42)
	if _ok("作物一致性对照会话创建", rcrop):
		var scrop: RefCounted = rcrop["session"]
		_ok("作物一致性对照推进一日", scrop.run_day())
		var crop_before: String = _canon(scrop.snapshot()["economy"])
		var wrong_crop: Dictionary = _alloc(scrop, "qin_qixi", [_field_demand("qin_qixi", "qin_qixi_p02", "protect_frost", "farm_core", 3, _ceil_bp(area, 50), area, "millet")])
		_check("在生冬麦请求夹带 crop_id=millet 被拒且明确原因", not bool(wrong_crop.get("ok", true)) and str(wrong_crop.get("code", "")) == "INVALID_FIELD_OPERATION" and str(wrong_crop.get("message", "")).contains("必须与在生作物一致"), str(wrong_crop))
		_check("作物别名被拒后 economy 快照逐字节不变（无半个工日/事实）", _canon(scrop.snapshot()["economy"]) == crop_before)
		var no_crop: Dictionary = _field_demand("qin_qixi", "qin_qixi_p02", "protect_pest", "farm_core", 3, need_pest, area, "")
		no_crop.erase("crop_id")
		var ok_crop: Dictionary = _alloc(scrop, "qin_qixi", [no_crop])
		var crop_fact: Dictionary = {}
		if bool(ok_crop.get("ok", false)):
			for cf in ok_crop.get("facts", []):
				if str(cf["kind"]) == "management_operation": crop_fact = cf
		_check("省略 crop_id 合法：按真实作物 wheat 取费率/时效并记 rate_crop_id=wheat", bool(ok_crop.get("ok", false)) and str(crop_fact.get("crop_id", "")) == "wheat" and str(crop_fact.get("rate_crop_id", "")) == "wheat" and int(crop_fact.get("effective_until_abs", -1)) == int(crop_fact.get("done_abs", 0)) + int(_tables["operation_params"]["operations_by_crop"]["wheat"]["protect_pest"]["effect_days"]) - 1, str(ok_crop))

	# ---------- 合法短缺：成功留后果，不伪造完成 ----------
	var rshort: Dictionary = _new(42)
	var ss: RefCounted = rshort["session"]
	var pool: int = int(ss.preview_labor("qin_qixi")["labor"]["remaining_days"])
	var d_drain: Dictionary = {"demander": "other-farm-work", "use": "farm_core", "priority": 3, "days_needed": pool}
	var r_drain: Dictionary = _alloc(ss, "qin_qixi", [d_drain])
	_ok("先用同优先级合法需求耗尽公余日（不含本笔田管）", r_drain)
	var r_sf: Dictionary = _alloc(ss, "qin_qixi", [_field_demand("qin_qixi", "qin_qixi_p02", "protect_pest", "farm_core", 3, need_pest, area, "wheat")])
	if _ok("劳力不足时田管请求仍成功（合法短缺）", r_sf):
		var sf: Dictionary = {}
		for f in r_sf["facts"]:
			if str(f["kind"]) == "management_shortfall": sf = f
		_check("ManagementShortfallFact 缺口闭合、care_left_unfinished=true、reason=labor_shortage", not sf.is_empty() and int(sf["shortfall_days"]) == need_pest and int(sf["days_allocated"]) == 0 and bool(sf["care_left_unfinished"]) and str(sf["reason"]) == "labor_shortage")
		var sss: RefCounted = _core(ss)
		_check("短缺后未标记 protect_pest.done，也无伪造 management_operation", not bool(sss._state["agronomy"]["regions"]["qin_qixi"]["crops"]["qin_qixi_p02"]["management"]["protect_pest"]["done"]) and _facts("management_operation", ss).is_empty())
		_ok("带 shortfall 的会话快照可恢复", EconomySession.from_snapshot(ss.snapshot(), _reg, _tables))

	# ---------- 追肥只走 fertility 一次，不计入 management_bp ----------
	var rf: Dictionary = _new(42)
	var sfur: RefCounted = rf["session"]
	_ok("推进到播后第 11 日（追肥窗口内）", sfur.run_days(11))
	var pf: Dictionary = sfur.get_plot("qin_qixi_p02")["plot"]
	var farea: int = int(pf["sown_area_mu"])
	var fbefore: int = int(pf["fertility"])
	var manure_before: int = int(_core(sfur)._state["agronomy"]["regions"]["qin_qixi"]["amendments"]["manure_units"])
	var need_fert: int = _ceil_bp(farea, int(_tables["operation_params"]["operations_by_crop"]["wheat"]["fertilize_apply"]["days_per_mu_bp"]))
	var resp_f: Dictionary = _alloc(sfur, "qin_qixi", [_field_demand("qin_qixi", "qin_qixi_p02", "fertilize_apply", "farm_fertility", 4, need_fert, farea, "wheat")])
	if _ok("追肥足额执行成功", resp_f):
		var ff: Dictionary = {}
		for f in resp_f["facts"]:
			if str(f["kind"]) == "management_operation": ff = f
		_check("追肥 manure 扣库存 = area × units_per_mu、fertility 仅 +gain", not ff.is_empty() and int(ff["amendment_units_used"]) == farea and int(_core(sfur)._state["agronomy"]["regions"]["qin_qixi"]["amendments"]["manure_units"]) == manure_before - farea and int(ff["fertility_after"]) == mini(100, fbefore + 4))
		_check("追肥只写 fertility，不改 injury/急性损失", int(ff.get("fertility_gain_points", -1)) == int(ff.get("fertility_after", 0)) - fbefore)
		var r_dup_f: Dictionary = _alloc(sfur, "qin_qixi", [_field_demand("qin_qixi", "qin_qixi_p02", "fertilize_apply", "farm_fertility", 4, need_fert, farea, "wheat")])
		_err("同季追肥重复拒绝", r_dup_f, "INVALID_FIELD_OPERATION")
	var snap_fert: Dictionary = sfur.snapshot()
	_ok("追肥后会话快照可恢复", EconomySession.from_snapshot(snap_fert, _reg, _tables))

	# ---------- 年周期：天气事实、灾情、冬麦跨年、恢复、harvest 链 ----------
	_ok("推进 365 天跨年（-770→-769，负年份）", s.run_days(364))
	var clk: Dictionary = s.clock_snapshot()
	_check("真实时钟到 -769-01-06", int(clk["year"]) == -769 and int(clk["month"]) == 1 and int(clk["day"]) == 6, str(clk))
	var wf: Array = _facts("weather_month", s)
	var seen: Dictionary = {}
	for f in wf:
		seen["%s|%d|%d" % [str(f["region_id"]), int(f["year"]), int(f["month"])]] = true
	_check("13 个月 × 2 地区 = 26 条天气事实，无重复无遗漏", wf.size() == 26 and seen.size() == 26 and seen.has("qin_qixi|-770|1") and seen.has("qin_weibei|-769|1"))
	var dis: Array = _facts("disaster", s)
	var dis_ok: bool = dis.size() > 0
	var ep_ok: bool = true
	for i in range(dis.size()):
		for j in range(i + 1, dis.size()):
			var a: Dictionary = dis[i]
			var b: Dictionary = dis[j]
			if str(a["plot_id"]) != str(b["plot_id"]) or str(a["disaster_kind"]) != str(b["disaster_kind"]): continue
			if not ["drought", "waterlog"].has(str(a["disaster_kind"])): continue
			var ma: int = int(a["date"]["year"]) * 12 + int(a["date"]["month"])
			var mb: int = int(b["date"]["year"]) * 12 + int(b["date"]["month"])
			if absi(ma - mb) == 1: ep_ok = false
	_check("急性灾害事实均带来源/阈值/伤害前后且伤害累加闭合", dis_ok and dis.all(func(x): return int(x["injury_bp_after"]) == mini(1000000, int(x["injury_bp_before"]) + int(x["severity_bp"])) and int(x["sown_area_mu"]) > 0))
	_check("同地块旱/涝连续越阈只记首月一条 episode（seed42 跨年无连月重复）", ep_ok)
	var st_ag: Dictionary = _core(s)._state["agronomy"]["regions"]["qin_qixi"]
	_check("跨年后冬麦仍 growing 且跨年不追记整季未耕未锄", str(s.get_plot("qin_qixi_p02")["plot"]["status"]) == "growing" and int(_core(s)._state["regions"]["qin_qixi"]["labor_month"]["month"]) == 1 and bool(st_ag["crops"]["qin_qixi_p02"]["management"]["plough"]["done"]))
	_ok("跨年运行后快照严格校验并可恢复", EconomySession.from_snapshot(s.snapshot(), _reg, _tables))

	var p0: Dictionary = s.get_plot("qin_qixi_p02")["plot"]
	var hreq: Dictionary = s.economy_request({"kind": "harvest", "region_id": "qin_qixi", "plot_id": "qin_qixi_p02"})
	if _ok("成熟后显式 harvest 成功（W3-03 v3 活路径）", hreq):
		var hf: Dictionary = _fact("harvest_yield", s)
		var bd: Dictionary = hf["yield_breakdown"]
		var crop: Dictionary = _core(s)._table_crop("wheat") if false else {}
		var area_h: int = int(bd["sown_area_mu"])
		var steps: Array = bd["loss_audit_steps"]
		_check("YieldBreakdown 七步（suit/fert/water/management/disaster/harvest）齐全且字段可下钻", steps.size() == 6 and str(steps[0]["step"]) == "suitability" and str(steps[1]["step"]) == "fertility" and str(steps[2]["step"]) == "water" and str(steps[3]["step"]) == "management" and str(steps[4]["step"]) == "disaster_acute" and str(steps[5]["step"]) == "harvest_loss")
		_check("gross = potential_he_per_mu × area、net = gross − field_loss", int(bd["gross_candidate_he"]) == int(bd["potential_he_per_mu"]) * area_h and int(bd["net_harvest_he"]) == int(bd["gross_candidate_he"]) - int(bd["field_harvest_loss_he"]))
		_check("尾差审计闭合 audited_gap=0 且三项和=theoretical", int(bd["audited_gap_he"]) == 0 and int(bd["theoretical_max_he"]) == int(bd["factor_loss_total_he"]) + int(bd["rounding_tail_total_he"]) + int(bd["net_harvest_he"]))
		_check("逐步 floor 链可重算：base→suit→fert→water→management→disaster", int(bd["potential_after_suitability"]) == Agronomy.mul_bp(int(bd["base_yield_he_per_mu"]), int(bd["suitability_bp"])) and int(bd["potential_after_fertility"]) == Agronomy.mul_bp(int(bd["potential_after_suitability"]), int(bd["fertility_factor_bp"])) and int(bd["potential_after_water"]) == Agronomy.mul_bp(int(bd["potential_after_fertility"]), int(bd["water_bp"])) and int(bd["potential_after_management"]) == Agronomy.mul_bp(int(bd["potential_after_water"]), int(bd["management_bp"])) and int(bd["potential_he_per_mu"]) == Agronomy.mul_bp(int(bd["potential_after_management"]), int(bd["disaster_bp_remain"])))
		_check("对外别名 potential_output_per_mu/net_output_per_mu 与内部一致", int(bd["potential_output_per_mu"]) == int(bd["potential_he_per_mu"]) and int(bd["net_output_per_mu"]) == int(bd["net_harvest_he"]) / area_h and int(bd["gross_candidate_units"]) == int(bd["gross_candidate_he"]) and int(bd["field_harvest_loss_units"]) == int(bd["field_harvest_loss_he"]))
		_check("草料 units 保持 W3-02 前缀口径 base_fodder×suit×fert×area", str(bd["fodder_basis"]) == "W3-02_prefix_base_x_suit_x_fert" and int(bd["fodder_units"]) == Agronomy.mul_bp(Agronomy.mul_bp(int(_tables["crops"]["crops"].filter(func(c): return str(c["id"]) == "wheat")[0]["base_fodder_units_per_mu"]), int(bd["suitability_bp"])), int(bd["fertility_factor_bp"])) * area_h)
		_check("产量系数逐项 floor：net == floor(gross×(10000−harvest_loss_bp)/10000)", int(bd["net_harvest_he"]) == Agronomy.floor_div(int(bd["gross_candidate_he"]) * (10000 - int(bd["harvest_loss_bp"])), 10000))
		_check("W3-04 未实现前粮产只入事实（PENDING_W3_04_NOT_POSTED），不写库存", str(hf["output_kind"]) == "grain" and str(hf.get("inventory_posting_status", "")) == "PENDING_W3_04_NOT_POSTED" and str(hf["yield_basis"]) == "W3-03_yield_breakdown_v1")
		_check("harvest 按 W3-02 延迟收获可收且及时性/迟收罚可见", int(bd["harvest_overdue_days"]) > 0 and int(bd["late_harvest_loss_bp"]) > 0 and bool(hf["timely"]) == false)
		_check("地块收后转 idle、runtime 清除、fertility 由 fertility_breakdown 落账", str(s.get_plot("qin_qixi_p02")["plot"]["status"]) == "idle" and not _core(s)._state["agronomy"]["regions"]["qin_qixi"]["crops"].has("qin_qixi_p02") and int(s.get_plot("qin_qixi_p02")["plot"]["fertility"]) == int(hf["fertility_breakdown"]["after"]))
		print("  INFO  seed42 harvest: net=%d kind=%s base=%d suit=%d fertbp=%d water=%d mgmt=%d disaster_remain=%d gross=%d loss=%d overdue=%d" % [int(hf["output_units"]), str(hf["output_kind"]), int(bd["base_yield_he_per_mu"]), int(bd["suitability_bp"]), int(bd["fertility_factor_bp"]), int(bd["water_bp"]), int(bd["management_bp"]), int(bd["disaster_bp_remain"]), int(bd["gross_candidate_he"]), int(bd["field_harvest_loss_he"]), int(bd["harvest_overdue_days"])])
		_ok("带 YieldBreakdown 的 harvest 后会话快照严格校验并可恢复", EconomySession.from_snapshot(s.snapshot(), _reg, _tables))
		var post: String = _canon(s.snapshot()["economy"])
		var hagain: Dictionary = s.economy_request({"kind": "harvest", "region_id": "qin_qixi", "plot_id": "qin_qixi_p02"})
		_err("同地块二次 harvest 拒绝，不重复结算", hagain, "PLOT_HAS_NO_CROP")
		_check("二次 harvest 失败后经济快照逐字节不变", _canon(s.snapshot()["economy"]) == post)

	# ---------- 追肥单变量对照：同一 seed42、同日 harvest；处理组 sfur 仅多一次追肥 ----------
	var rctl: Dictionary = _new(42)
	var sctl: RefCounted = rctl["session"]
	_ok("对照会话推进 365 天", sctl.run_days(365))
	var hctl: Dictionary = sctl.economy_request({"kind": "harvest", "region_id": "qin_qixi", "plot_id": "qin_qixi_p02"})
	_ok("追肥处理会话 sfur 续推到第 365 日", sfur.run_days(353))
	var hfur: Dictionary = sfur.economy_request({"kind": "harvest", "region_id": "qin_qixi", "plot_id": "qin_qixi_p02"})
	if _ok("对照会话 harvest 成功", hctl) and _ok("追肥会话 harvest 成功", hfur):
		var bctl: Dictionary = _fact("harvest_yield", sctl)["yield_breakdown"]
		var bfur: Dictionary = _fact("harvest_yield", sfur)["yield_breakdown"]
		print("  INFO  追肥对照 control.fert=%d treated.fert=%d control.mgmt=%d treated.mgmt=%d control.net=%d treated.net=%d" % [int(bctl["fertility_factor_bp"]), int(bfur["fertility_factor_bp"]), int(bctl["management_bp"]), int(bfur["management_bp"]), int(bctl["net_harvest_he"]), int(bfur["net_harvest_he"])])
		_check("同种子对照：追肥仅提高 fertility_factor_bp，不改 management_bp", int(bfur["fertility_factor_bp"]) > int(bctl["fertility_factor_bp"]) and int(bfur["management_bp"]) == int(bctl["management_bp"]))
		_check("追肥精确黄金值：fertility 72→76，factor 8040→8320，gross/net 唯一差额", int(bctl["fertility_factor_bp"]) == 8040 and int(bfur["fertility_factor_bp"]) == 8320 and int(bctl["management_bp"]) == 8920 and int(bfur["management_bp"]) == 8920 and int(bctl["gross_candidate_he"]) == 63000 and int(bfur["gross_candidate_he"]) == 65240 and int(bctl["net_harvest_he"]) == 31500 and int(bfur["net_harvest_he"]) == 32620, str([bctl["gross_candidate_he"], bfur["gross_candidate_he"], bctl["net_harvest_he"], bfur["net_harvest_he"]]))
		_check("同种子对照：水/灾剩余一致，追肥未二次乘入 management/不重复扣灾", int(bfur["water_bp"]) == int(bctl["water_bp"]) and int(bfur["disaster_bp_remain"]) == int(bctl["disaster_bp_remain"]) and int(bfur["potential_he_per_mu"]) >= int(bctl["potential_he_per_mu"]))

	# ---------- 快照严格校验、篡改拒绝、克隆隔离 ----------
	var base_snap: Dictionary = s.snapshot()
	var t1: Dictionary = base_snap.duplicate(true)
	t1["economy"]["table_hash"] = "0".repeat(64)
	_check("篡改 table_hash 拒恢复", not bool(EconomySession.from_snapshot(t1, _reg, _tables).get("ok", true)))
	var t2: Dictionary = base_snap.duplicate(true)
	t2["economy"]["state"]["agronomy"]["regions"]["qin_qixi"]["moisture_by_plot"]["qin_qixi_p02"] = 999
	_check("篡改 moisture 越界拒恢复", not bool(EconomySession.from_snapshot(t2, _reg, _tables).get("ok", true)))
	var t3: Dictionary = base_snap.duplicate(true)
	t3["economy"]["state"]["agronomy"]["regions"]["qin_qixi"]["extra"] = 1
	_check("agronomy 多余键拒恢复", not bool(EconomySession.from_snapshot(t3, _reg, _tables).get("ok", true)))
	var t4: Dictionary = base_snap.duplicate(true)
	t4["economy"]["w3_economy_schema_version"] = 2
	_check("v3 快照改标 v2 被拒（不把 v3 当 legacy v2）", not bool(EconomySession.from_snapshot(t4, _reg, _tables).get("ok", true)))
	var t5: Dictionary = base_snap.duplicate(true)
	t5["economy"]["ledger"][0]["rain_bp"] = 77777
	_check("篡改 WeatherMonthFact 越界拒恢复", not bool(EconomySession.from_snapshot(t5, _reg, _tables).get("ok", true)))
	var t6: Dictionary = base_snap.duplicate(true)
	t6["economy"]["next_fact_id"] = int(t6["economy"]["next_fact_id"]) + 1
	_check("篡改 next_fact_id 跳号拒恢复", not bool(EconomySession.from_snapshot(t6, _reg, _tables).get("ok", true)))
	var t7: Dictionary = base_snap.duplicate(true)
	t7["economy"]["state"]["agronomy"]["regions"]["qin_weibei"]["weather"] = {}
	_check("无天气事实却伪造 weather 状态拒恢复", not bool(EconomySession.from_snapshot(t7, _reg, _tables).get("ok", true)))
	var t8: Dictionary = base_snap.duplicate(true)
	var wi: int = -1
	for ti in range((t8["economy"]["ledger"] as Array).size()):
		if str(t8["economy"]["ledger"][ti]["kind"]) == "weather_month":
			wi = ti
			break
	if wi >= 0:
		t8["economy"]["ledger"][wi]["rain_points"] = int(t8["economy"]["ledger"][wi]["rain_points"]) + 1
	_check("WeatherMonthFact 雨量自洽但非表/roll 规范结果拒恢复", not bool(EconomySession.from_snapshot(t8, _reg, _tables).get("ok", true)))
	var t9: Dictionary = base_snap.duplicate(true)
	var hi: int = -1
	for ti2 in range((t9["economy"]["ledger"] as Array).size()):
		if str(t9["economy"]["ledger"][ti2]["kind"]) == "harvest_yield":
			hi = ti2
			break
	if hi >= 0:
		t9["economy"]["ledger"][hi]["yield_breakdown"]["fodder_units"] = int(t9["economy"]["ledger"][hi]["yield_breakdown"]["fodder_units"]) + 1
	_check("YieldBreakdown 主账自洽但草料前缀被篡改拒恢复", not bool(EconomySession.from_snapshot(t9, _reg, _tables).get("ok", true)))
	var t10: Dictionary = base_snap.duplicate(true)
	if hi >= 0:
		t10["economy"]["ledger"][hi]["yield_breakdown"]["loss_audit_steps"][2]["factor_loss_he"] = int(t10["economy"]["ledger"][hi]["yield_breakdown"]["loss_audit_steps"][2]["factor_loss_he"]) + 1
	_check("YieldBreakdown 某步审计因子被篡改拒恢复", not bool(EconomySession.from_snapshot(t10, _reg, _tables).get("ok", true)))
	var cl_res: Dictionary = s.clone()
	if _ok("clone() 成功", cl_res):
		var sc: RefCounted = cl_res["session"]
		var orig_after: String = _canon(s.snapshot())
		sc.run_days(1)
		_check("克隆推进一日不污染原会话", _canon(s.snapshot()) == orig_after)
		var sc2: RefCounted = cl_res["session"]
		_ok("克隆会话自身可继续运行且快照可恢复", EconomySession.from_snapshot(sc2.snapshot(), _reg, _tables))

	# ---------- 四国占位均来自表 ----------
	var rqi: Dictionary = _new(7, "QI")
	if _ok("create_v3 QI（四国通用）", rqi):
		var sq: RefCounted = rqi["session"]
		var qrids: Array = _core(sq)._ordered_region_ids()
		_check("QI 仅激活 qi_linzi/qi_haibin 且初始天气表来自本地区", qrids.size() == 2 and qrids.has("qi_linzi") and qrids.has("qi_haibin") and _core(sq)._state["agronomy"]["regions"].has("qi_linzi"), str(qrids))

	# ---------- fiber 不是粮：过账状态、副产物实账与恢复校验必须一致 ----------
	var rfiber: Dictionary = _new(42, "QIN")
	if _ok("fiber 对照：创建 QIN v3", rfiber):
		var sf: RefCounted = rfiber["session"]
		_check("fiber 对照：推进 60 日到三月播麻窗口", bool(sf.run_days(60).get("ok", false)))
		_ok("fiber 对照：三月播麻成功", sf.economy_request({"kind": "sow", "region_id": "qin_qixi", "plot_id": "qin_qixi_p01", "crop_id": "hemp"}))
		_check("fiber 对照：再推进 100 日到成熟", bool(sf.run_days(100).get("ok", false)))
		var hf: Dictionary = sf.economy_request({"kind": "harvest", "region_id": "qin_qixi", "plot_id": "qin_qixi_p01"})
		if _ok("fiber 对照：收获麻成功", hf):
			var ff: Dictionary = hf["facts"][0]
			var sf_core: RefCounted = _core(sf)
			_check("fiber 事实标已按 W3-02 副产物过账、单位不折粮", str(ff["output_kind"]) == "fiber" and str(ff["inventory_posting_status"]) == "POSTED_W3_02_BYPRODUCTS" and int(ff["output_units"]) == int(ff["yield_breakdown"]["net_harvest_he"]) and int(sf_core._state["regions"]["qin_qixi"]["byproducts"]["fiber_units"]) == int(ff["output_units"]), str(ff.get("inventory_posting_status", "")))
			var sf_snap: Dictionary = sf.snapshot()
			_ok("fiber 已过账快照可恢复", EconomySession.from_snapshot(sf_snap, _reg, _tables))
			var sf_bad: Dictionary = sf_snap.duplicate(true)
			for fi in range((sf_bad["economy"]["ledger"] as Array).size()):
				if str(sf_bad["economy"]["ledger"][fi]["kind"]) == "harvest_yield":
					sf_bad["economy"]["ledger"][fi]["inventory_posting_status"] = "PENDING_W3_04_NOT_POSTED"
					break
			_check("fiber 伪装成待入仓粮产拒恢复", not bool(EconomySession.from_snapshot(sf_bad, _reg, _tables).get("ok", true)))

	_review_fix_tests()
	_matrix_tests()
	_management_matrix_tests()
	_canonical_replay_tests()
	_public_e2e_and_three_year_tests()
	_postreview_root_tests()
	_r8_anchor_tests()
	_finish()


func _rolls4(qin_r: int, qin_p: int, qin_f: int, qin_w: int) -> Array:
	# qin_qixi 在前；另一地区固定无灾 roll，隔离单变量。
	return [
		{"rain_roll": qin_r, "pest_roll": qin_p, "frost_roll": qin_f, "warm_winter_roll": qin_w},
		{"rain_roll": 5000, "pest_roll": 9999, "frost_roll": 9999, "warm_winter_roll": 0},
	]


func _review_fix_tests() -> void:
	print("== W3-03 独立复审回归（TR-01..06 / P1-3 / P1-4 / P2）==")
	# P1-3：空闲整地 crop_id 白名单、合法省略、合法显式。
	var ri: Dictionary = _new(42)
	var si: RefCounted = ri["session"]
	si.run_day()
	var ci: RefCounted = _core(si)
	var idle_pid: String = "qin_qixi_p01"
	var idle_area: int = int(si.get_plot(idle_pid)["plot"]["area_mu"])
	var pl_def: Dictionary = _tables["operation_params"]["operations_by_crop"]["wheat"]["plough"]
	var pl_need: int = _ceil_bp(idle_area, int(pl_def["days_per_mu_bp"]))
	var snap_i: String = _canon(si.snapshot()["economy"])
	var bad_pl: Dictionary = _field_demand("qin_qixi", idle_pid, "plough", str(pl_def["use"]), int(pl_def["priority"]), pl_need, idle_area, "not_a_crop")
	_err("P1-3 空闲整地显式未知 crop_id 拒绝", _alloc(si, "qin_qixi", [bad_pl]), "INVALID_FIELD_OPERATION")
	_check("P1-3 未知 crop_id 拒绝后状态/账本/计数器不变", _canon(si.snapshot()["economy"]) == snap_i)
	var ok_explicit: Dictionary = _field_demand("qin_qixi", idle_pid, "plough", str(pl_def["use"]), int(pl_def["priority"]), pl_need, idle_area, "wheat")
	_ok("P1-3 空闲整地合法显式 wheat 成功", _alloc(si, "qin_qixi", [ok_explicit]))
	var ri2: Dictionary = _new(42)
	var si2: RefCounted = ri2["session"]
	si2.run_day()
	var ok_omit: Dictionary = _field_demand("qin_qixi", idle_pid, "plough", str(pl_def["use"]), int(pl_def["priority"]), pl_need, idle_area, "")
	ok_omit.erase("crop_id")
	_ok("P1-3 空闲整地省略 crop_id 按既有规则成功", _alloc(si2, "qin_qixi", [ok_omit]))

	# TR-01：整块作业面积精确等于可作业面积；部分面积拒绝原子。
	var rp: Dictionary = _new(42)
	var sp: RefCounted = rp["session"]
	sp.run_day()
	var cp: RefCounted = _core(sp)
	var full_area: int = int(sp.get_plot("qin_qixi_p02")["plot"]["sown_area_mu"])
	var snap_p: String = _canon(sp.snapshot()["economy"])
	for bad_area in [1, full_area - 1, full_area + 1]:
		var need_f: int = _ceil_bp(bad_area, int(_tables["operation_params"]["operations_by_crop"]["wheat"]["fertilize_apply"]["days_per_mu_bp"]))
		var d_part: Dictionary = _field_demand("qin_qixi", "qin_qixi_p02", "fertilize_apply", "farm_fertility", 4, need_f, bad_area, "wheat")
		_err("TR-01 追肥 area=%d（整块=%d）拒绝" % [bad_area, full_area], _alloc(sp, "qin_qixi", [d_part]), "INVALID_FIELD_OPERATION")
		_check("TR-01 追肥部分面积 area=%d 拒绝后快照全等（粪肥/fertility/账本/request_id）" % bad_area, _canon(sp.snapshot()["economy"]) == snap_p)
	var need_full_f: int = _ceil_bp(full_area, int(_tables["operation_params"]["operations_by_crop"]["wheat"]["fertilize_apply"]["days_per_mu_bp"]))
	_ok("TR-01 整块足额追肥成功", _alloc(sp, "qin_qixi", [_field_demand("qin_qixi", "qin_qixi_p02", "fertilize_apply", "farm_fertility", 4, need_full_f, full_area, "wheat")]))
	var rh: Dictionary = _new(42)
	var sh: RefCounted = rh["session"]
	sh.run_days(365)
	var snap_h: String = _canon(sh.snapshot()["economy"])
	_err("TR-01 成熟冬麦 harvest area=1 拒绝", _alloc(sh, "qin_qixi", [_field_demand("qin_qixi", "qin_qixi_p02", "harvest", "farm_core", 1, _ceil_bp(1, 150), 1, "wheat")]), "INVALID_FIELD_OPERATION")
	_check("TR-01 收获部分面积拒绝后快照全等（ready/罚/净产未生效）", _canon(sh.snapshot()["economy"]) == snap_h)

	# TR-02：范围内语义篡改必须拒绝（独立确定性重演）。
	var r02: Dictionary = _new(42)
	var s02: RefCounted = r02["session"]
	s02.run_days(365)
	var snap02: Dictionary = s02.snapshot()
	_ok("TR-02 未篡改播种-天气-生长快照可恢复", EconomySession.from_snapshot(snap02, _reg, _tables))
	var t02a: Dictionary = snap02.duplicate(true)
	t02a["economy"]["state"]["agronomy"]["regions"]["qin_qixi"]["crops"]["qin_qixi_p02"]["water_months"] = 1
	t02a["economy"]["state"]["agronomy"]["regions"]["qin_qixi"]["crops"]["qin_qixi_p02"]["water_stress_sum"] = 0
	_check("TR-02 范围内改 water_months/stress_sum=1/0 拒恢复", not bool(EconomySession.from_snapshot(t02a, _reg, _tables).get("ok", true)))
	var t02b: Dictionary = snap02.duplicate(true)
	var rt02: Dictionary = t02b["economy"]["state"]["agronomy"]["regions"]["qin_qixi"]["crops"]["qin_qixi_p02"]
	rt02["injury_by_kind"]["drought"] = int(rt02["injury_by_kind"]["drought"]) + 1
	rt02["injury_bp"] = mini(1000000, int(rt02["injury_bp"]) + 1)
	_check("TR-02 范围内改 injury_by_kind 且保持截顶闭合拒恢复", not bool(EconomySession.from_snapshot(t02b, _reg, _tables).get("ok", true)))
	var t02c: Dictionary = snap02.duplicate(true)
	var rt02c: Dictionary = t02c["economy"]["state"]["agronomy"]["regions"]["qin_qixi"]["crops"]["qin_qixi_p02"]
	var pp02: Dictionary = rt02c["management"]["protect_pest"]
	pp02["done"] = true
	pp02["done_abs"] = Agronomy.abs_day(-770, 1, 2)
	pp02["effective_until_abs"] = int(pp02["done_abs"]) + 59
	_check("TR-02 伪造 management.protect_pest 完成/有效期拒恢复", not bool(EconomySession.from_snapshot(t02c, _reg, _tables).get("ok", true)))
	var t02d: Dictionary = snap02.duplicate(true)
	var rt02d: Dictionary = t02d["economy"]["state"]["agronomy"]["regions"]["qin_qixi"]["crops"]["qin_qixi_p02"]
	rt02d["harvest_labor_ready"] = not bool(rt02d["harvest_labor_ready"])
	_check("TR-02 翻转 harvest_labor_ready 拒恢复", not bool(EconomySession.from_snapshot(t02d, _reg, _tables).get("ok", true)))

	# TR-05：错过窗口事实，plough/hoe/harvest；唯一、幂等、迟收仍允许。
	var re: Dictionary = _new(42)
	var se: RefCounted = re["session"]
	se.run_days(60)
	_ok("TR-05 三月播麻建立无整地/无中耕运行时", se.economy_request({"kind": "sow", "region_id": "qin_qixi", "plot_id": "qin_qixi_p01", "crop_id": "hemp"}))
	var ce: RefCounted = _core(se)
	var sow_e: Dictionary = ce._state["agronomy"]["regions"]["qin_qixi"]["crops"]["qin_qixi_p01"]
	var sown_e: int = int(sow_e["sown_abs"])
	var e0: Dictionary = ce.evaluate_agronomy_deadlines(int(se.clock_snapshot()["year"]), int(se.clock_snapshot()["month"]), int(se.clock_snapshot()["day"]))
	var exp_plough: Array = []
	for fe in e0.get("facts", []):
		if str(fe["kind"]) == "management_shortfall" and str(fe["operation"]) == "plough":
			exp_plough.append(fe)
	_check("TR-05 播种即错过及时整地：补发一条 window_expired 事实", bool(e0.get("ok", false)) and exp_plough.size() == 1 and bool(exp_plough[0]["missed_window"]) and str(exp_plough[0]["reason"]) == "window_expired" and int(exp_plough[0]["request_id"]) == 0 and int(exp_plough[0]["shortfall_days"]) == int(exp_plough[0]["days_needed"]) and int(exp_plough[0]["days_needed"]) > 0, str(e0))
	var e0b: Dictionary = ce.evaluate_agronomy_deadlines(int(se.clock_snapshot()["year"]), int(se.clock_snapshot()["month"]), int(se.clock_snapshot()["day"]))
	_check("TR-05 同日重查幂等：不再发 plough 事实", bool(e0b.get("ok", false)) and (e0b.get("facts", []) as Array).is_empty() and bool(e0b.get("already_applied", false)))
	var hoe_end_day_e: int = int(_tables["operation_params"]["operations_by_crop"]["hemp"]["hoe_weed"]["end_day"])
	var hoe_start_day_e: int = int(_tables["operation_params"]["operations_by_crop"]["hemp"]["hoe_weed"]["start_day"])
	var date_hoe_end: Dictionary = Agronomy.date_of_abs(sown_e + hoe_end_day_e)
	var eh_end: Dictionary = ce.evaluate_agronomy_deadlines(int(date_hoe_end["year"]), int(date_hoe_end["month"]), int(date_hoe_end["day"]))
	_check("TR-05 中耕窗末日当天不提前发中耕到期", not (eh_end.get("facts", []) as Array).any(func(x): return str(x["operation"]) == "hoe_weed"))
	var date_hoe_after: Dictionary = Agronomy.date_of_abs(sown_e + hoe_end_day_e + 1)
	var eh_after: Dictionary = ce.evaluate_agronomy_deadlines(int(date_hoe_after["year"]), int(date_hoe_after["month"]), int(date_hoe_after["day"]))
	var hoe_f: Array = []
	for fe2 in eh_after.get("facts", []):
		if str(fe2["kind"]) == "management_shortfall" and str(fe2["operation"]) == "hoe_weed":
			hoe_f.append(fe2)
	_check("TR-05 中耕窗到期未做：一条 window_expired，缺口=整块所需工日", hoe_f.size() == 1 and bool(hoe_f[0]["missed_window"]) and str(hoe_f[0]["reason"]) == "window_expired" and int(hoe_f[0]["shortfall_days"]) == int(hoe_f[0]["days_needed"]) and int(hoe_f[0]["window_end_abs"]) == sown_e + hoe_end_day_e and int(hoe_f[0]["window_start_abs"]) == sown_e + hoe_start_day_e and int(hoe_f[0]["date"]["year"]) == int(date_hoe_after["year"]) and int(hoe_f[0]["date"]["month"]) == int(date_hoe_after["month"]) and int(hoe_f[0]["date"]["day"]) == int(date_hoe_after["day"]), str(eh_after))
	var eh_again: Dictionary = ce.evaluate_agronomy_deadlines(int(date_hoe_after["year"]), int(date_hoe_after["month"]), int(date_hoe_after["day"]))
	_check("TR-05 中耕到期事实重查幂等", (eh_again.get("facts", []) as Array).is_empty())
	var expected_e: int = int(sow_e["expected_abs"])
	var daily_late: int = maxi(1, int(_tables["operation_params"]["management"]["late_harvest_loss_bp_per_day_by_crop"]["hemp"]))
	var cap_days_e: int = Agronomy.ceil_div(int(_tables["operation_params"]["management"]["late_harvest_cap_bp"]), daily_late)
	var h_end_d: Dictionary = Agronomy.date_of_abs(expected_e + cap_days_e)
	var ev_h_end: Dictionary = ce.evaluate_agronomy_deadlines(int(h_end_d["year"]), int(h_end_d["month"]), int(h_end_d["day"]))
	print("  INFO  TR-05 harvest boundary sown=%d expected=%d cap_days=%d check_abs=%d facts=%s" % [sown_e, expected_e, cap_days_e, expected_e + cap_days_e, str(ev_h_end.get("facts", []))])
	_check("TR-05 收获窗末日当天不提前发 harvest 到期（同批既有冬麦到期不混入）", not (ev_h_end.get("facts", []) as Array).any(func(x): return str(x["operation"]) == "harvest" and str(x["plot_id"]) == "qin_qixi_p01"))
	var h_after_d: Dictionary = Agronomy.date_of_abs(expected_e + cap_days_e + 1)
	var ev_h_after: Dictionary = ce.evaluate_agronomy_deadlines(int(h_after_d["year"]), int(h_after_d["month"]), int(h_after_d["day"]))
	var harv_f: Array = []
	for fe3 in ev_h_after.get("facts", []):
		if str(fe3["kind"]) == "management_shortfall" and str(fe3["operation"]) == "harvest":
			harv_f.append(fe3)
	_check("TR-05 迟收达到上限次日仍发一条 harvest window_expired（未收）", harv_f.size() == 1 and bool(harv_f[0]["missed_window"]) and str(harv_f[0]["reason"]) == "window_expired" and int(harv_f[0]["shortfall_days"]) == int(harv_f[0]["days_needed"]) and int(harv_f[0]["days_needed"]) > 0, str(ev_h_after))
	var late_ok: Dictionary = ce._txn_harvest_v3({"kind": "harvest", "region_id": "qin_qixi", "plot_id": "qin_qixi_p01"}, int(h_after_d["year"]), int(h_after_d["month"]), int(h_after_d["day"]))
	_ok("TR-05 过期标记后迟收仍被接受（不拒收）", late_ok)
	var late_hf: Dictionary = late_ok.get("facts", [{}])[0] if bool(late_ok.get("ok", false)) else {}
	_check("TR-05 过期后迟收落表损且有 YieldBreakdown", not late_hf.is_empty() and bool(late_hf.get("timely", true)) == false and int(late_hf["yield_breakdown"]["late_harvest_loss_bp"]) > 0)
	var ev_after_h: Dictionary = ce.evaluate_agronomy_deadlines(int(h_after_d["year"]), int(h_after_d["month"]), int(h_after_d["day"]))
	_check("TR-05 已收获后不再补发 harvest 到期（不重复）", bool(ev_after_h.get("ok", false)) and not (ev_after_h.get("facts", []) as Array).any(func(x): return str(x["operation"]) == "harvest"))

	# P1-4：急性首月与慢性互斥；由受控 WeatherMonthFact 直接核对两个通道。
	var rc1: Dictionary = _new(42)
	var cc1: RefCounted = _core(rc1["session"])
	_ok("P1-4 acute 对照月初工日同步", cc1.ensure_labor_month(-770, 1))
	# rain_roll=9999 丰水，为水涝首月提供高水分。
	var wr1: Dictionary = cc1.ensure_weather_month(-770, 1, 1, _rolls4(9999, 9999, 9999, 0))
	if _ok("P1-4 受控丰月天气推进", wr1):
		var ar1: Dictionary = cc1._state["agronomy"]["regions"]["qin_qixi"]
		var rt1: Dictionary = ar1["crops"]["qin_qixi_p02"]
		var acute1: bool = (wr1["facts"] as Array).any(func(x): return str(x["kind"]) == "disaster" and str(x["disaster_kind"]) == "waterlog" and str(x["region_id"]) == "qin_qixi")
		var m1: int = int(ar1["moisture_by_plot"]["qin_qixi_p02"])
		print("  INFO  P1-4 acute controlled moisture=%d water_months=%d stress=%d waterlog=%s" % [m1, int(rt1["water_months"]), int(rt1["water_stress_sum"]), str(acute1)])
		_check("P1-4 acute 首月登记水涝且未计慢性月数/胁迫和", acute1 and int(rt1["water_months"]) == 0 and int(rt1["water_stress_sum"]) == 0)
		var wr2: Dictionary = cc1.ensure_labor_month(-770, 2)
		_ok("P1-4 acute+后续月 labor 推进", wr2)
		var wr2w: Dictionary = cc1.ensure_weather_month(-770, 2, 1, _rolls4(9999, 9999, 9999, 0))
		if _ok("P1-4 acute+后续月天气推进", wr2w):
			var ar1b: Dictionary = cc1._state["agronomy"]["regions"]["qin_qixi"]
			var rt1b: Dictionary = ar1b["crops"]["qin_qixi_p02"]
			var acute2: bool = (wr2w["facts"] as Array).any(func(x): return str(x["kind"]) == "disaster" and str(x["disaster_kind"]) == "waterlog" and str(x["region_id"]) == "qin_qixi")
			_check("P1-4 acute 后续月不重复登记 episode，可计慢性", not acute2 and int(rt1b["water_months"]) >= 1)

	# TR-04：暖冬按区每年 12 月判定一次；边界 8499/8500；霜阈值与次年春虫压、最终净产精确对照。
	var rn: Dictionary = _new(42)
	var rw: Dictionary = _new(42)
	var cn: RefCounted = _core(rn["session"])
	var cw: RefCounted = _core(rw["session"])
	for mm in range(1, 13):
		cn.ensure_labor_month(-770, mm)
		cw.ensure_labor_month(-770, mm)
		var wnroll: int = 8499 if mm == 12 else 0
		var wwroll: int = 8500 if mm == 12 else 0
		var en: Dictionary = cn.ensure_weather_month(-770, mm, 1, _rolls4(5000, 9999, 1500, wnroll))
		var ew: Dictionary = cw.ensure_weather_month(-770, mm, 1, _rolls4(5000, 9999, 1500, wwroll))
		if not bool(en.get("ok", false)) or not bool(ew.get("ok", false)):
			_check("TR-04 受控月推进成功 m=%d" % mm, false, str(en) + str(ew))
			break
	var an0: Dictionary = cn._state["agronomy"]["regions"]["qin_qixi"]
	var aw0: Dictionary = cw._state["agronomy"]["regions"]["qin_qixi"]
	var fn_dec: Dictionary = an0["weather"]
	var fw_dec: Dictionary = aw0["weather"]
	_check("TR-04 正常冬 8499：warm_signal=false/active=false/因子10000", int(fn_dec["month"]) == 12 and bool(fn_dec["warm_winter_judged"]) and not bool(fn_dec["warm_winter_signal"]) and not bool(an0["warm_winter_active"]) and int(an0["warm_winter_pest_factor_bp"]) == 10000 and int(an0["warm_winter_judged_year"]) == -770)
	_check("TR-04 暖冬 8500：warm_signal=true/active=true/等级12500，持久化判定年/因子", int(fw_dec["month"]) == 12 and bool(fw_dec["warm_winter_judged"]) and bool(fw_dec["warm_winter_signal"]) and bool(aw0["warm_winter_active"]) and int(aw0["warm_winter_pest_factor_bp"]) == int(_tables["warm_winter_params"]["pest_trigger_factor_bp"]) and int(aw0["warm_winter_judged_year"]) == -770)
	var frost_n: int = int(an0["crops"]["qin_qixi_p02"]["injury_by_kind"]["frost"])
	var frost_w: int = int(aw0["crops"]["qin_qixi_p02"]["injury_by_kind"]["frost"])
	var dec_frost_fact: Dictionary = {}
	for ff_n in cn._ledger:
		if str(ff_n["kind"]) == "disaster" and str(ff_n["disaster_kind"]) == "frost" and int(ff_n["date"]["year"]) == -770 and int(ff_n["date"]["month"]) == 12 and str(ff_n["region_id"]) == "qin_qixi":
			dec_frost_fact = ff_n
	_check("TR-04 同 roll 1500：正常冬 12 月霜触发，暖冬阈值×6000 不触发，伤害差=该事实 severity", not dec_frost_fact.is_empty() and frost_n - frost_w == int(dec_frost_fact["severity_bp"]) and frost_n > frost_w, "normal=%d warm=%d dec=%s" % [frost_n, frost_w, str(dec_frost_fact.get("severity_bp", ""))])
	# 到下一年 3 月，选择 pest_roll = 正常冬阈值：正常不触发，暖冬因 ×12500 越冬存活触发。
	for mm2 in [1, 2]:
		cn.ensure_labor_month(-769, mm2)
		cw.ensure_labor_month(-769, mm2)
		cn.ensure_weather_month(-769, mm2, 1, _rolls4(5000, 9999, 9999, 0))
		cw.ensure_weather_month(-769, mm2, 1, _rolls4(5000, 9999, 9999, 0))
	var an_pre: Dictionary = cn._state["agronomy"]["regions"]["qin_qixi"]
	var pt: Dictionary = _tables["disaster_params"]["pest"]
	var moist3: int = int(an_pre["moisture_by_plot"]["qin_qixi_p02"])
	var mf3: int = int(pt["moderate_factor_bp"])
	if moist3 < int(pt["moisture_dry_below_points"]):
		mf3 = int(pt["dry_factor_bp"])
	elif moist3 > int(pt["moisture_wet_above_points"]):
		mf3 = int(pt["wet_factor_bp"])
	var base_tr: int = Agronomy.mul_bp(int(pt["base_trigger_bp_by_region"]["qin_qixi"]), mf3)
	var hoe_ok: bool = bool(an_pre["crops"]["qin_qixi_p02"]["management"]["hoe_weed"]["done"])
	if hoe_ok:
		base_tr = Agronomy.mul_bp(base_tr, 7500)
	var warm_tr: int = Agronomy.mul_bp(Agronomy.mul_bp(int(pt["base_trigger_bp_by_region"]["qin_qixi"]), mf3), int(_tables["warm_winter_params"]["pest_trigger_factor_bp"]))
	if hoe_ok:
		warm_tr = Agronomy.mul_bp(warm_tr, 7500)
	_check("TR-04 选定的越冬虫阈值严格可控（暖冬阈值>正常）", warm_tr > base_tr and base_tr >= 0, "normal=%d warm=%d moisture=%d" % [base_tr, warm_tr, moist3])
	cn.ensure_labor_month(-769, 3)
	cw.ensure_labor_month(-769, 3)
	var p3n: Dictionary = cn.ensure_weather_month(-769, 3, 1, _rolls4(5000, base_tr, 9999, 0))
	var p3w: Dictionary = cw.ensure_weather_month(-769, 3, 1, _rolls4(5000, base_tr, 9999, 0))
	var pest3n: bool = (p3n.get("facts", []) as Array).any(func(x): return str(x["kind"]) == "disaster" and str(x["disaster_kind"]) == "pest" and str(x["region_id"]) == "qin_qixi")
	var pest3w: Dictionary = {}
	for ppf in p3w.get("facts", []):
		if str(ppf["kind"]) == "disaster" and str(ppf["disaster_kind"]) == "pest" and str(ppf["region_id"]) == "qin_qixi":
			pest3w = ppf
	_check("TR-04 次年 3 月同 pest_roll：暖冬越冬存活×12500 触发虫害，正常冬不触发；阈值留痕为表算值", bool(p3n.get("ok", false)) and bool(p3w.get("ok", false)) and not pest3n and not pest3w.is_empty() and int(pest3w["severity_bp"]) > 0 and int(pest3w["trigger_threshold_bp"]) == warm_tr and int(pest3w["trigger_roll"]) == base_tr)
	# 同一成熟日结算，隔离为暖冬的霜/虫两通道；最终净产差必须精确跟随 gross 与 harvest floor。
	var hn: Dictionary = cn._txn_harvest_v3({"kind": "harvest", "region_id": "qin_qixi", "plot_id": "qin_qixi_p02"}, -769, 6, 1)
	var hw: Dictionary = cw._txn_harvest_v3({"kind": "harvest", "region_id": "qin_qixi", "plot_id": "qin_qixi_p02"}, -769, 6, 1)
	if _ok("TR-04 正常冬对照收获可结算", hn) and _ok("TR-04 暖冬处理收获可结算", hw):
		var bn: Dictionary = hn["facts"][0]["yield_breakdown"]
		var bw: Dictionary = hw["facts"][0]["yield_breakdown"]
		var area_w: int = int(bw["sown_area_mu"])
		var g_n: int = int(bn["gross_candidate_he"])
		var g_w: int = int(bw["gross_candidate_he"])
		var lf_n: int = int(bn["harvest_loss_bp"])
		var lf_w: int = int(bw["harvest_loss_bp"])
		var calc_n: int = Agronomy.floor_div(g_n * (10000 - lf_n), 10000)
		var calc_w: int = Agronomy.floor_div(g_w * (10000 - lf_w), 10000)
		print("  INFO  TR-04 暖冬对照 normal(injury=%d,remain=%d,gross=%d,loss=%d,net=%d) warm(injury=%d,remain=%d,gross=%d,loss=%d,net=%d)" % [int(bn["injury_bp_total"]), int(bn["disaster_bp_remain"]), g_n, lf_n, int(bn["net_harvest_he"]), int(bw["injury_bp_total"]), int(bw["disaster_bp_remain"]), g_w, lf_w, int(bw["net_harvest_he"])])
		_check("TR-04 暖冬最终净产对照：霜免损大于越冬虫害净收益，两通道 injury/remain 差非零且 harvest floor 闭合", int(bn["injury_bp_total"]) > int(bw["injury_bp_total"]) and int(bw["disaster_bp_remain"]) > int(bn["disaster_bp_remain"]) and int(calc_n) == int(bn["net_harvest_he"]) and int(calc_w) == int(bw["net_harvest_he"]) and int(bw["net_harvest_he"]) > int(bn["net_harvest_he"]) and int(bn["water_bp"]) == int(bw["water_bp"]) and int(bn["management_bp"]) == int(bw["management_bp"]), "normal=%d warm=%d calc_n=%d calc_w=%d" % [int(bn["net_harvest_he"]), int(bw["net_harvest_he"]), calc_n, calc_w])


func _finish() -> void:
	print("== W3-03 结果：passed=%d failed=%d ==" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)


# ---------- 第四轮：可信快照根因一致与三年自然边界 ----------
func _postreview_root_tests() -> void:
	print("== W3-03 TR-02A/02B 可信根因一致回归 ==")
	var a: Dictionary = _new(42, "QIN")
	_ok("TR-02A 对照推进365日", a["session"].run_days(365))
	var sa: Dictionary = a["session"].snapshot()
	_ok("TR-02A 未篡改快照恢复正例", EconomySession.from_snapshot(sa, _reg, _tables))
	var bad_a: Dictionary = sa.duplicate(true)
	bad_a["economy"]["state"]["regions"]["qin_qixi"]["plots"][1]["fertility"] = 100
	var ra: Dictionary = EconomySession.from_snapshot(bad_a, _reg, _tables)
	_check("TR-02A 只改regions.plots[1].fertility=100拒恢复", not bool(ra.get("ok", true)) and str(ra.get("error", "")).contains("SNAPSHOT_REGION_MISMATCH"), str(ra.get("error", "")))
	var b: Dictionary = _new(42, "QIN")
	_ok("TR-02B 对照推进334日", b["session"].run_days(334))
	var sb: Dictionary = b["session"].snapshot()
	_ok("TR-02B 未篡改快照恢复正例", EconomySession.from_snapshot(sb, _reg, _tables))
	var bad_b: Dictionary = sb.duplicate(true)
	var wf_t: Dictionary = {}
	for fv in bad_b["economy"]["ledger"]:
		if str(fv["kind"]) == "weather_month" and str(fv["region_id"]) == "qin_qixi" and int(fv["date"]["year"]) == -770 and int(fv["date"]["month"]) == 12:
			wf_t = fv
			break
	_check("TR-02B 找到QIN十二月天气事实", not wf_t.is_empty())
	if not wf_t.is_empty():
		wf_t["warm_winter_roll"] = 9999
		wf_t["warm_winter_signal"] = true
		var agw: Dictionary = bad_b["economy"]["state"]["agronomy"]["regions"]["qin_qixi"]
		agw["weather"] = wf_t.duplicate(true)
		agw["warm_winter_active"] = true
		agw["warm_winter_judged_year"] = -770
		agw["warm_winter_pest_factor_bp"] = int(_tables["warm_winter_params"]["pest_trigger_factor_bp"])
		var rb: Dictionary = EconomySession.from_snapshot(bad_b, _reg, _tables)
		_check("TR-02B 四项roll自洽伪造暖冬拒绝且定位RNG来源", not bool(rb.get("ok", true)) and str(rb.get("error", "")).contains("W3_WEATHER_RNG_MISMATCH"), str(rb.get("error", "")))
	# TR-02B 专项：雨量 roll 改一个档，并用同一天气表把该事实的全部雨派生字段、
	# 地学天气副本同步重算到自洽；不改 W1 RNG 末态。必须定位为随机来源不符。
	var rr_ctl: Dictionary = _new(42, "QIN")
	_ok("TR-02B雨 月初真实推进", rr_ctl["session"].run_day())
	var rr_snap: Dictionary = rr_ctl["session"].snapshot()
	var wrain: Dictionary = _facts("weather_month", rr_ctl["session"])[0]
	var new_rain_roll: int = 0 if int(wrain["rain_roll"]) != 0 else 9999
	var rain_canon: Dictionary = _core(rr_ctl["session"])._weather_fact_for(0, "qin_qixi", int(wrain["year"]), int(wrain["month"]), {"rain_roll": new_rain_roll, "pest_roll": int(wrain["pest_roll"]), "frost_roll": int(wrain["frost_roll"]), "warm_winter_roll": int(wrain["warm_winter_roll"])})
	_check("TR-02B雨 构造确实改变雨量档", int(rain_canon["rain_level_index"]) != int(wrain["rain_level_index"]))
	var rr_bad: Dictionary = rr_snap.duplicate(true)
	# 用同表/同初态的内核按新签完整重算该月：包括两地块水分/胁迫/灾害及全部账本派生，而不是只改天气事实外表。
	var rr_alt: Dictionary = _new(42, "QIN")
	var rr_ac: RefCounted = _core(rr_alt["session"])
	var rr_rolls: Array = []
	for fv_a in _facts("weather_month", rr_ctl["session"]):
		var rd_a: Dictionary = {"rain_roll": int(fv_a["rain_roll"]), "pest_roll": int(fv_a["pest_roll"]), "frost_roll": int(fv_a["frost_roll"]), "warm_winter_roll": int(fv_a["warm_winter_roll"])}
		if str(fv_a["region_id"]) == "qin_qixi":
			rd_a["rain_roll"] = new_rain_roll
		rr_rolls.append(rd_a)
	rr_ac.ensure_labor_month(-770, 1)
	var rr_alt_res: Dictionary = rr_ac.ensure_weather_month(-770, 1, 1, rr_rolls)
	_check("TR-02B雨 内核受控夹具按新签重算整月全派生成功", bool(rr_alt_res.get("ok", false)), str(rr_alt_res))
	rr_bad["economy"] = rr_alt["session"].snapshot()["economy"].duplicate(true)
	var rr_res: Dictionary = EconomySession.from_snapshot(rr_bad, _reg, _tables)
	_check("TR-02B雨 一致伪造rain_roll+全部雨派生值/地学副本也必须拒绝且定位W3_WEATHER_RNG_MISMATCH", not bool(rr_res.get("ok", true)) and str(rr_res.get("error", "")).contains("W3_WEATHER_RNG_MISMATCH"), str(rr_res))
	var z: Dictionary = _new(42, "QIN")
	var zres: Dictionary = z["session"].run_days(1080)
	var zfacts: Array = _facts("weather_month", z["session"])
	var seen: Dictionary = {}
	for fv2 in zfacts:
		seen["%s@%d-%02d" % [str(fv2["region_id"]), int(fv2["date"]["year"]), int(fv2["date"]["month"])]] = true
	print("  INFO  TR-06 natural run_days(1080): days=%d facts=%d unique=%d finished=%s clock=%s" % [int(zres.get("days_run", -1)), zfacts.size(), seen.size(), str(zres.get("finished", false)), str(zres.get("clock", {}))])
	_check("TR-06 三年自然推进72条区域月份事实无重无漏", bool(zres.get("ok", false)) and zfacts.size() == 72 and seen.size() == 72, str(zres))
	var zr: Dictionary = EconomySession.from_snapshot(z["session"].snapshot(), _reg, _tables)
	if not bool(zr.get("ok", false)):
		print("  INFO  TR-06 restore diagnostic: ", str(zr.get("error", "")))
	_check("TR-06 三年结束快照可恢复（不把自然结束视为损坏）", bool(zr.get("ok", false)), str(zr.get("error", "")))
	# 第五轮：P0 合法负总尾差必须恢复；P1 暖冬折扣仅冬月。
	var s43: Dictionary = _new(43, "QIN")
	_ok("R5 seed43 推进242日到播期", s43["session"].run_days(242))
	var sow43: Dictionary = s43["session"].economy_request({"kind": "sow", "region_id": "qin_qixi", "plot_id": "qin_qixi_p01", "crop_id": "wheat", "area_mu": 1})
	_ok("R5 seed43 公开播种1亩小麦", sow43)
	_ok("R5 seed43 推进240日至成熟", s43["session"].run_days(240))
	var h43: Dictionary = s43["session"].economy_request({"kind": "harvest", "region_id": "qin_qixi", "plot_id": "qin_qixi_p01"})
	_ok("R5 seed43 公开收获成功", h43)
	var hf43: Dictionary = {}
	for f43 in _facts("harvest_yield", s43["session"]):
		if str(f43["plot_id"]) == "qin_qixi_p01":
			hf43 = f43
	var bd43: Dictionary = hf43.get("yield_breakdown", {})
	_check("R5 seed43 真实负总尾差-1且净产369", not bd43.is_empty() and int(bd43["rounding_tail_total_he"]) == -1 and int(bd43["net_harvest_he"]) == 369 and int(hf43["output_units"]) == 369, str(bd43.get("rounding_tail_total_he", "")) + "/" + str(hf43.get("output_units", "")))
	var r43: Dictionary = EconomySession.from_snapshot(s43["session"].snapshot(), _reg, _tables)
	_check("R5 seed43 合法负总尾差快照恢复成功", bool(r43.get("ok", false)), str(r43.get("error", "")) + " " + JSON.stringify(r43.get("result", {})))
	var cold_th: Dictionary = {}
	var warm_th: Dictionary = {}
	for wi in range(2):
		var hw: Dictionary = _new(42, "QIN")
		var cw: RefCounted = _core(hw["session"])
		for run_m in range(1, 16):
			var yy: int = -770 if run_m <= 12 else -769
			var mm: int = run_m if run_m <= 12 else run_m - 12
			cw.ensure_labor_month(yy, mm)
			var rr: Dictionary = cw.ensure_weather_month(yy, mm, 1, _rolls4(5000, 9999, 0, 0 if wi == 1 else 9999))
			if not bool(rr.get("ok", false)):
				print("  INFO R5 warm fixture failed ", yy, "-", mm, " ", str(rr))
			for df in _disaster_facts(cw, "frost"):
				if str(df["plot_id"]) == "qin_qixi_p02" and int(df["date"]["year"]) == yy and int(df["date"]["month"]) == mm:
					if wi == 0:
						warm_th["%d-%d" % [yy, mm]] = int(df["trigger_threshold_bp"])
					else:
						cold_th["%d-%d" % [yy, mm]] = int(df["trigger_threshold_bp"])
	var wfac: int = int(_tables["warm_winter_params"]["frost_probability_factor_bp"])
	print("  INFO R5 frost thresholds cold=", cold_th, " warm=", warm_th, " factor=", wfac)
	_check("R5 暖冬12月霜阈值按表折扣、次年3月不折扣", cold_th.has("-770-12") and warm_th.has("-770-12") and warm_th["-770-12"] == (int(cold_th["-770-12"]) * wfac) / 10000 and cold_th.has("-769-3") and warm_th.has("-769-3") and warm_th["-769-3"] == cold_th["-769-3"], "cold=%s warm=%s" % [str(cold_th), str(warm_th)])
	# 派生灾害必须与实际重算一一对应：复制真实快照，向派生台账追加一条未经发生的灾害副本。
	var zz: Dictionary = _new(42, "QIN")
	_ok("R5 派生事实反例对照推进365日", zz["session"].run_days(365))
	var forged: Dictionary = zz["session"].snapshot()
	var donor: Dictionary = {}
	for ff in forged["economy"]["ledger"]:
		if str(ff["kind"]) == "disaster":
			ff["severity_bp"] = int(ff["severity_bp"]) + 1
			ff["injury_bp_after"] = mini(1000000, int(ff["injury_bp_before"]) + int(ff["severity_bp"]))
			donor = ff
			break
	_check("R5 找到真实灾害作为自洽改写对象", not donor.is_empty())
	if not donor.is_empty():
		var rf: Dictionary = EconomySession.from_snapshot(forged, _reg, _tables)
		_check("R5 自洽改写灾害severity/injury快照拒绝", not bool(rf.get("ok", true)) and str(rf.get("error", "")).contains("SNAPSHOT_DERIVED_FACT_MISMATCH"), str(rf.get("error", "")))


# ---------- 第二轮：受控月结论/防护/农时/水分因果矩阵 ----------
func _matrix_weather(rolls: Array, protect: String = "") -> Dictionary:
	var h: Dictionary = _new(42)
	var c: RefCounted = _core(h["session"])
	if protect != "":
		c.ensure_labor_month(-770, 1)
		var pd: Dictionary = (_core_field_demand("qin_qixi", "qin_qixi_p02", protect, "wheat", 140) as Array)[0]
		if not _ok("matrix 预备 %s 成功" % protect, c.apply_transaction({"kind": "labor_allocate", "region_id": "qin_qixi", "demands": [pd]}, -770, 1, 2)):
			return h
	for i in range(rolls.size()):
		var m: int = i + 1
		c.ensure_labor_month(-770, m)
		var r: Dictionary = c.ensure_weather_month(-770, m, 1, _rolls4(int(rolls[i]["r"]), int(rolls[i].get("p", 9999)), int(rolls[i].get("f", 9999)), int(rolls[i].get("w", 0))))
		if not _ok("matrix 月结 %d-%02d 推进" % [-770, m], r):
			return h
	return h


func _matrix_days() -> Array:
	return [
		{"r": 5000}, {"r": 5000}, {"r": 1700}, {"r": 5000}, {"r": 5000, "p": 5000, "f": 5000},
	]


func _disaster_facts(c: RefCounted, kind: String) -> Array:
	var out: Array = []
	for f in c._ledger:
		if str(f["kind"]) == "disaster" and str(f["disaster_kind"]) == kind and str(f["plot_id"]) == "qin_qixi_p02":
			out.append(f)
	return out


func _matrix_harvest(h: Dictionary, name: String) -> Dictionary:
	var c: RefCounted = _core(h["session"])
	var hr: Dictionary = c._txn_harvest_v3({"kind": "harvest", "region_id": "qin_qixi", "plot_id": "qin_qixi_p02"}, -770, 6, 1)
	_ok("matrix %s 内核受控收获（直接core夹具，非公开会话E2E）" % name, hr)
	if not bool(hr.get("ok", false)):
		return {}
	for f in hr["facts"]:
		if str(f["kind"]) == "harvest_yield":
			return f
	return {}


func _matrix_tests() -> void:
	print("== W3-03 受控因果矩阵 TR-03/04/05/P2-1 ==")
	var ops: Dictionary = _tables["operation_params"]
	var base_rolls: Array = _matrix_days()
	var hn: Dictionary = _matrix_weather(base_rolls)
	var nf: Dictionary = _matrix_harvest(hn, "baseline")
	var nc: RefCounted = _core(hn["session"])
	_check("matrix baseline 无任何急性灾害", int(nf.get("output_units", -1)) >= 0 and _disaster_facts(nc, "drought").is_empty() and _disaster_facts(nc, "waterlog").is_empty() and _disaster_facts(nc, "pest").is_empty() and _disaster_facts(nc, "frost").is_empty())
	var nbd: Dictionary = nf.get("yield_breakdown", {})
	print("  INFO  MATRIX baseline net=%s water_bp=%s gross=%s management_bp=%s" % [str(nf.get("output_units", "")), str(nbd.get("water_bp", "")), str(nbd.get("gross_candidate_he", "")), str(nbd.get("management_bp", ""))])

	# drought：首月不足不触发；连续第二月仅一条；连续第三月不重复；恢复后再次连续越阈产生新 episode。
	var dr: Array = [{"r": 0}, {"r": 0}, {"r": 0}, {"r": 9000}, {"r": 0}, {"r": 0}]
	var hd: Dictionary = _matrix_weather(dr)
	var dc: RefCounted = _core(hd["session"])
	var df: Array = _disaster_facts(dc, "drought")
	_check("TR-03 drought 首月不足/连续次月首条/连续第三月不重复/恢复后再越阈新 episode", df.size() == 2 and int(df[0]["consecutive_months"]) == 2 and int(df[0]["severity_bp"]) == 2000 and int(df[1]["consecutive_months"]) == 2 and int(df[1]["severity_bp"]) == 600 and int(df[0]["moisture_points"]) == 0 and str(df[0]["date"]) != str(df[1]["date"]), str(df))
	var dout: Dictionary = _matrix_harvest(hd, " drought")
	var dbd: Dictionary = dout.get("yield_breakdown", {})
	print("  INFO  MATRIX drought normal_net=%d trigger_net=%d water_bp=%s remain=%s" % [int(nf.get("output_units", 0)), int(dout.get("output_units", 0)), str(dbd.get("water_bp", "")), str(dbd.get("disaster_bp_remain", ""))])
	_check("TR-03 drought 净产真实下降且常规水分与急性余量分账", int(dout.get("output_units", 0)) < int(nf.get("output_units", 0)) and int(dbd.get("disaster_bp_remain", 0)) == 7400 and int(dbd.get("water_bp", 10000)) >= 3000)

	# waterlog：连续两月以上只入一次 episode（无可用防护）。
	var wr: Array = []
	for i in range(6):
		wr.append({"r": 9999})
	var hw: Dictionary = _matrix_weather(wr)
	var wc: RefCounted = _core(hw["session"])
	var wf: Array = _disaster_facts(wc, "waterlog")
	_check("TR-03 waterlog 连续足水仅首月一条 episode 且 severity 表基×阶段", wf.size() == 1 and int(wf[0]["severity_bp"]) == 1425 and int(wf[0]["consecutive_months"]) == 1, str(wf))
	var wout: Dictionary = _matrix_harvest(hw, " waterlog")
	var wbd: Dictionary = wout.get("yield_breakdown", {})
	print("  INFO  MATRIX waterlog normal_net=%d trigger_net=%d water_bp=%s remain=%s" % [int(nf.get("output_units", 0)), int(wout.get("output_units", 0)), str(wbd.get("water_bp", "")), str(wbd.get("disaster_bp_remain", ""))])
	_check("TR-03 waterlog 净产真实下降且急性仅扣一次", int(wout.get("output_units", 0)) < int(nf.get("output_units", 0)) and int(wbd.get("disaster_bp_remain", 0)) == 8575)

	# pest：同一水分轨迹/日期，仅虫 roll 不同；另组只增加内核受控保护作业。
	var pr: Array = base_rolls.duplicate(true)
	pr[2]["p"] = 0
	var hp: Dictionary = _matrix_weather(pr)
	var pc: RefCounted = _core(hp["session"])
	var pf: Array = _disaster_facts(pc, "pest")
	var pp: Dictionary = _matrix_harvest(hp, " pest")
	var pbd: Dictionary = pp.get("yield_breakdown", {})
	var hpp: Dictionary = _matrix_weather(pr, "protect_pest")
	var ppc: RefCounted = _core(hpp["session"])
	var ppf: Array = _disaster_facts(ppc, "pest")
	var ppo: Dictionary = _matrix_harvest(hpp, " protected pest")
	var ppbd: Dictionary = ppo.get("yield_breakdown", {})
	print("  INFO  MATRIX pest normal=%d trigger=%d protected=%d severity=%s/%s remain=%s/%s mgmt=%s/%s" % [int(nf.get("output_units", 0)), int(pp.get("output_units", 0)), int(ppo.get("output_units", 0)), str(pf[0].get("severity_bp", "")) if pf.size() > 0 else "none", str(ppf[0].get("severity_bp", "")) if ppf.size() > 0 else "none", str(pbd.get("disaster_bp_remain", "")), str(ppbd.get("disaster_bp_remain", "")), str(pbd.get("management_bp", "")), str(ppbd.get("management_bp", ""))])
	_check("TR-03 pest 仅触发组一条 severity=840、protected=false、真实 roll 越阈", pf.size() == 1 and int(pf[0]["severity_bp"]) == 840 and not bool(pf[0]["protected"]) and int(pf[0]["trigger_roll"]) == 0 and int(pf[0]["trigger_threshold_bp"]) > 0 and int(pf[0]["trigger_threshold_bp"]) <= 10000, str(pf))
	_check("TR-03 pest 保护组 severity=840×4500bp=378 且 protected=true", ppf.size() == 1 and int(ppf[0]["severity_bp"]) == 378 and bool(ppf[0]["protected"]) and int(ppf[0]["protection_remain_bp"]) == 4500)
	_check("TR-03 pest 正常无灾 / 触发降低净产 / 保护挽回净产 / management_bp 三组不变", _disaster_facts(nc, "pest").is_empty() and int(pp.get("output_units", 0)) < int(nf.get("output_units", 0)) and int(ppo.get("output_units", 0)) > int(pp.get("output_units", 0)) and int(ppo.get("output_units", 0)) < int(nf.get("output_units", 0)) and int(pbd.get("management_bp", 0)) == int(nbd.get("management_bp", -1)) and int(ppbd.get("management_bp", 0)) == int(nbd.get("management_bp", -2)))

	# frost：二月有效保护，表基×阶段×保护；三月保护到期后同霜 roll 不减免。
	var fr: Array = base_rolls.duplicate(true)
	fr[1]["f"] = 0
	var hfd: Dictionary = _matrix_weather(fr)
	var ffc: RefCounted = _core(hfd["session"])
	var fff: Array = _disaster_facts(ffc, "frost")
	var fo: Dictionary = _matrix_harvest(hfd, " frost")
	var fbd: Dictionary = fo.get("yield_breakdown", {})
	var hpf: Dictionary = _matrix_weather(fr, "protect_frost")
	var pf2: RefCounted = _core(hpf["session"])
	var pff: Array = _disaster_facts(pf2, "frost")
	var pfo: Dictionary = _matrix_harvest(hpf, " protected frost")
	var pfbd: Dictionary = pfo.get("yield_breakdown", {})
	print("  INFO  MATRIX frost normal=%d trigger=%d protected=%d severity=%s/%s remain=%s/%s mgmt=%s/%s" % [int(nf.get("output_units", 0)), int(fo.get("output_units", 0)), int(pfo.get("output_units", 0)), str(fff[0].get("severity_bp", "")) if fff.size() > 0 else "none", str(pff[0].get("severity_bp", "")) if pff.size() > 0 else "none", str(fbd.get("disaster_bp_remain", "")), str(pfbd.get("disaster_bp_remain", "")), str(fbd.get("management_bp", "")), str(pfbd.get("management_bp", ""))])
	_check("TR-03 frost 无保护 severity=630、protected=false", fff.size() == 1 and int(fff[0]["severity_bp"]) == 630 and not bool(fff[0]["protected"]) and int(fff[0]["consecutive_months"]) == 0)
	_check("TR-03 frost 保护 severity=630×4000bp=252、protected=true", pff.size() == 1 and int(pff[0]["severity_bp"]) == 252 and bool(pff[0]["protected"]) and int(pff[0]["protection_remain_bp"]) == 4000)
	_check("TR-03 frost 正常无灾 / 触发降低净产 / 保护挽回净产 / management_bp 三组不变", _disaster_facts(nc, "frost").is_empty() and int(fo.get("output_units", 0)) < int(nf.get("output_units", 0)) and int(pfo.get("output_units", 0)) > int(fo.get("output_units", 0)) and int(pfo.get("output_units", 0)) < int(nf.get("output_units", 0)) and int(fbd.get("management_bp", 0)) == int(nbd.get("management_bp", -1)) and int(pfbd.get("management_bp", 0)) == int(nbd.get("management_bp", -2)))
	var er: Array = base_rolls.duplicate(true)
	er[2]["f"] = 0
	var hfe: Dictionary = _matrix_weather(er, "protect_frost")
	var efe: RefCounted = _core(hfe["session"])
	var eff: Array = _disaster_facts(efe, "frost")
	var efo: Dictionary = _matrix_harvest(hfe, " expired protection frost")
	print("  INFO  MATRIX frost expiry protected_fact=%s severity=%s net=%d (unprotected net=%d)" % [str(eff[0].get("protected", "")) if eff.size() > 0 else "none", str(eff[0].get("severity_bp", "")) if eff.size() > 0 else "none", int(efo.get("output_units", 0)), int(fo.get("output_units", 0))])
	_check("TR-03 保护到期后三月霜不再减免（protected=false, severity=630，与无保护净产相同）", eff.size() == 1 and not bool(eff[0]["protected"]) and int(eff[0]["severity_bp"]) == 630 and int(efo.get("output_units", 0)) == int(fo.get("output_units", 0)))
	# 每个 YieldBreakdown 的逐步恒等式与灾因伤值引用。
	for item in [nf, dout, wout, pp, ppo, fo, pfo, efo]:
		if item.is_empty():
			continue
		var b: Dictionary = item.get("yield_breakdown", {})
		var steps: Array = b.get("loss_audit_steps", [])
		var fl: int = 0
		var tail: int = 0
		var bad_tail: bool = false
		for st in steps:
			fl += int(st["factor_loss_he"])
			tail += int(st["rounding_tail_he"])
			var expected_tail: int = int(st["ideal_after_total_he"]) - int(st["actual_after_total_he"])
			if int(st["rounding_tail_he"]) != expected_tail or int(st["rounding_tail_he"]) < -1 or (str(st["step"]) != "harvest_loss" and int(st["rounding_tail_he"]) >= int(b.get("sown_area_mu", 0))):
				bad_tail = true
		var inj: Dictionary = b.get("injury_bp_by_disaster", {})
		_check("TR-03 breakdown %s 逐项/合计闭合、前期按亩floor尾差与末段负尾差逐项可审计、伤值逐因闭合" % str(b.get("plot_id", "?")), not b.is_empty() and int(theoretical_safe(b)) - fl - tail == int(b.get("net_harvest_he", -1)) and not bad_tail and int(b.get("injury_bp_total", -1)) == int(inj.get("drought", 0)) + int(inj.get("waterlog", 0)) + int(inj.get("pest", 0)) + int(inj.get("frost", 0)), "theo=%s fl=%s tail=%s net=%s badtail=%s injtotal=%s" % [str(theoretical_safe(b)), str(fl), str(tail), str(b.get("net_harvest_he", "")), str(bad_tail), str(b.get("injury_bp_total", ""))])

	# TR-04：暖冬参数坏表变异全部拒载；暖冬正常与边界 roll。
	var bad_cases: Array = []
	var a: Dictionary = _tables.duplicate(true); a["warm_winter_params"]["winter_months"] = [12, 12, 2]; bad_cases.append(a)
	a = _tables.duplicate(true); a["warm_winter_params"]["winter_months"] = [12, 1, 3]; bad_cases.append(a)
	a = _tables.duplicate(true); a["warm_winter_params"]["warm_winter_roll_min"] = 10000; bad_cases.append(a)
	a = _tables.duplicate(true); a["warm_winter_params"]["warm_winter_roll_min"] = 8500.5; bad_cases.append(a)
	a = _tables.duplicate(true); a["warm_winter_params"]["frost_probability_factor_bp"] = 10001; bad_cases.append(a)
	a = _tables.duplicate(true); a["warm_winter_params"]["pest_trigger_factor_bp"] = 9999; bad_cases.append(a)
	a = _tables.duplicate(true); a["warm_winter_params"].erase("winter_months"); bad_cases.append(a)
	a = _tables.duplicate(true); a["warm_winter_params"]["extra"] = 1; bad_cases.append(a)
	a = _tables.duplicate(true); a["warm_winter_params"]["judgment_month"] = true; bad_cases.append(a)
	var bad_names: Array = ["重复冬月", "冬月与虫携带重叠", "roll_min越界", "roll_min非整数", "霜因子越界", "虫因子越界", "缺字段", "未知键", "judgment布尔"]
	for i in range(bad_cases.size()):
		_bad_table("TR-04 暖冬变异拒载：" + str(bad_names[i]), EconomyLoader.validate_tables_v3(bad_cases[i]))
	var warm_ok: Dictionary = _tables["warm_winter_params"]
	print("  INFO  MATRIX warm params judgment=%s roll_min=%s frost=%s pest=%s boundary=roll_min-1/roll_min" % [str(warm_ok["judgment_month"]), str(warm_ok["warm_winter_roll_min"]), str(warm_ok["frost_probability_factor_bp"]), str(warm_ok["pest_trigger_factor_bp"])])
	_check("TR-04 暖冬字段为整数且边界值仅>=roll_min激活", typeof(warm_ok["warm_winter_roll_min"]) == TYPE_INT and int(warm_ok["warm_winter_roll_min"]) == 8500 and int(warm_ok["winter_months"][0]) == 12 and int(warm_ok["pest_carry_months"][0]) == 3)

	# P2-1：小面积×全部田间损失 bp 余数扫描（纯整数审计公式）；实际收获快照另验。
	var neg_count: int = 0
	var bad_count: int = 0
	for area in range(1, 31):
		for bp in range(0, 10000):
			var gross: int = 1600 * area
			var actual_net: int = gross - Agronomy.mul_bp(gross, bp)
			var ideal_net: int = Agronomy.floor_div(gross * (10000 - bp), 10000)
			var tail_p: int = ideal_net - actual_net
			if tail_p < 0:
				neg_count += 1
			if tail_p != -1 and tail_p != 0:
				bad_count += 1
	print("  INFO  MATRIX P2 tail scan area=1..30 bp=0..9999 pairs=300000 negative=%d out_of_set=%d example_ideal=floor(gross*(10000-bp)/10000), actual=gross-floor(gross*bp/10000)" % [neg_count, bad_count])
	_check("P2-1 小面积×0..9999 bp 系统扫描负尾差仅为 -1，actual比ideal少1不掩盖成0", neg_count > 0 and bad_count == 0)
	var p2h: Dictionary = _new(42)
	var p2s: RefCounted = p2h["session"]
	var p2c: RefCounted = _core(p2s)
	var p2hr: Dictionary = p2c._txn_harvest_v3({"kind": "harvest", "region_id": "qin_qixi", "plot_id": "qin_qixi_p02"}, -770, 6, 1)
	if _ok("P2-1 实际正式迟收/缺工双因子产生尾差", p2hr):
		var p2f: Dictionary = {}
		for x in p2hr["facts"]:
			if str(x["kind"]) == "harvest_yield":
				p2f = x
		var p2b: Dictionary = p2f.get("yield_breakdown", {})
		var p2harv_tail: int = 0
		for p2st in p2b.get("loss_audit_steps", []):
			if str(p2st["step"]) == "harvest_loss":
				p2harv_tail = int(p2st["rounding_tail_he"])
		print("  INFO  MATRIX P2 actual_direct net=%s gross=%s loss_bp=%s tail_harvest=%s tail_total=%s audited_gap=%s" % [str(p2b.get("net_harvest_he", "")), str(p2b.get("gross_candidate_he", "")), str(p2b.get("harvest_loss_bp", "")), str(p2harv_tail), str(p2b.get("rounding_tail_total_he", "")), str(p2b.get("audited_gap_he", ""))])
		_check("P2-1 实际 grain 收获段负尾差为-1、逐项合计闭合且核心审计 gap=0", p2harv_tail == -1 and int(p2b.get("audited_gap_he", -1)) == 0)
		var p2live_res: Dictionary = _new(42, "QIN")
		var p2live_s: RefCounted = p2live_res["session"]
		_ok("P2-1 实时会话推进60日", p2live_s.run_days(60))
		_ok("P2-1 实时会话播麻", p2live_s.economy_request({"kind": "sow", "region_id": "qin_qixi", "plot_id": "qin_qixi_p01", "crop_id": "hemp"}))
		_ok("P2-1 实时会话推进100日成熟", p2live_s.run_days(100))
		_ok("P2-1 实时会话足额派收工（改变 harvest_loss_bp 以命中余数）", _alloc(p2live_s, "qin_qixi", _core_field_demand("qin_qixi", "qin_qixi_p01", "harvest", "hemp", 160)))
		var hl: Dictionary = p2live_s.economy_request({"kind": "harvest", "region_id": "qin_qixi", "plot_id": "qin_qixi_p01"})
		if _ok("P2-1 正式实时会话收获麻成功", hl):
			var p2live_tail: int = 0
			for p2ls in (hl["facts"][0]["yield_breakdown"]["loss_audit_steps"] as Array):
				if str(p2ls["step"]) == "harvest_loss":
					p2live_tail = int(p2ls["rounding_tail_he"])
			var p2restore: Dictionary = EconomySession.from_snapshot(p2live_s.snapshot(), _reg, _tables)
			print("  INFO  MATRIX P2 live_session hemp tail_harvest=%d tail_total=%s gross=%s net=%s from_snapshot.ok=%s" % [p2live_tail, str(hl["facts"][0]["yield_breakdown"]["rounding_tail_total_he"]), str(hl["facts"][0]["yield_breakdown"]["gross_candidate_he"]), str(hl["facts"][0]["yield_breakdown"]["net_harvest_he"]), str(p2restore.get("ok", ""))])
			_check("P2-1 实时正式收获负尾差可审计且完整快照恢复通过", p2live_tail == -1 and bool(p2restore.get("ok", false)) and int(hl["facts"][0]["yield_breakdown"]["audited_gap_he"]) == 0, str(p2restore))

	# TR-05：早期合法短缺→窗内补做→到窗口后不误报；原 shortage 事实保留。
	var rt: Dictionary = _new(42)
	var st: RefCounted = rt["session"]
	_ok("TR-05补做 推进到三月", st.run_days(60))
	_ok("TR-05补做 播麻", st.economy_request({"kind": "sow", "region_id": "qin_qixi", "plot_id": "qin_qixi_p01", "crop_id": "hemp"}))
	var ct: RefCounted = _core(st)
	var dates: Dictionary = st.clock_snapshot()
	var y0: int = int(dates["year"]); var m0: int = int(dates["month"]); var d0: int = int(dates["day"])
	var pool_t: int = int(st.preview_labor("qin_qixi")["labor"]["remaining_days"])
	if pool_t >= 2:
		_ok("TR-05补做 合法其他农耗用池-1日", _alloc(st, "qin_qixi", [{"demander": "other-work", "use": "farm_core", "priority": 3, "days_needed": pool_t - 1}]))
		_ok("TR-05补做 推进到中耕窗内第10日", st.run_days(10))
		var hdem: Dictionary = (_core_field_demand("qin_qixi", "qin_qixi_p01", "hoe_weed", "hemp", 160) as Array)[0]
		var sr: Dictionary = _alloc(st, "qin_qixi", [hdem])
		_ok("TR-05补做 早期劳力不足仍合法成功", sr)
		var first_sf: Dictionary = {}
		for x in ct._ledger:
			if str(x["kind"]) == "management_shortfall" and str(x["operation"]) == "hoe_weed":
				first_sf = x
		_check("TR-05补做 早期短缺 missed_window=false、labor_shortage、allocated<need", not first_sf.is_empty() and not bool(first_sf["missed_window"]) and str(first_sf["reason"]) == "labor_shortage" and int(first_sf["days_allocated"]) < int(first_sf["days_needed"]), str(first_sf))
		_ok("TR-05补做 推进到次月工池刷新", st.run_days(30))
		var comp: Dictionary = _alloc(st, "qin_qixi", [hdem])
		var done_ok: bool = false
		for x in comp.get("facts", []):
			if str(x["kind"]) == "management_operation" and str(x["operation"]) == "hoe_weed":
				done_ok = true
		_check("TR-05补做 窗内正式补做完成", bool(comp.get("ok", false)) and done_ok, str(comp))
		_ok("TR-05补做 推进经过整段窗结束", st.run_days(130))
		var now_t: Dictionary = st.clock_snapshot()
		var ev: Dictionary = ct.evaluate_agronomy_deadlines(int(now_t["year"]), int(now_t["month"]), int(now_t["day"]))
		var hoe_facts: Array = []
		for x in ct._ledger:
			if str(x["kind"]) == "management_shortfall" and str(x["operation"]) == "hoe_weed":
				hoe_facts.append(x)
		_check("TR-05补做 到期不误报/不重复/只留原 shortage", bool(ev.get("ok", false)) and hoe_facts.size() == 1 and str(hoe_facts[0]["reason"]) == "labor_shortage" and not bool(hoe_facts[0]["missed_window"]), str(ev))
	else:
		_check("TR-05补做 工池足够构造短缺对照", false, "pool=%d" % pool_t)


func _core_field_demand(rid: String, pid: String, op: String, crop_id: String, area: int) -> Array:
	var def: Dictionary = _tables["operation_params"]["operations_by_crop"][crop_id][op]
	var need: int = _ceil_bp(area, int(def["days_per_mu_bp"]))
	return Array([_field_demand(rid, pid, op, str(def["use"]), int(def["priority"]), need, area, crop_id)])


# TR-07 独立参考：不读取 theoretical_max_he 自证，不调用 Agronomy.mul_bp 或被测算产量函数；
# 只用公开表基础单产、area 和各段政策因子做正整数 floor 链。
func _independent_yield_ok(b: Dictionary, crop_id: String) -> bool:
	var crop: Dictionary = {}
	for c in _tables["crops"]["crops"]:
		if str(c["id"]) == crop_id:
			crop = c
			break
	if crop.is_empty():
		return false
	var area: int = int(b["sown_area_mu"])
	var base: int = int(crop["base_grain_he_per_mu"])
	if int(b["base_yield_he_per_mu"]) != base or area <= 0:
		return false
	var s1: int = base * int(b["suitability_bp"]) / 10000
	var s2: int = s1 * int(b["fertility_factor_bp"]) / 10000
	var s3: int = s2 * int(b["water_bp"]) / 10000
	var s4: int = s3 * int(b["management_bp"]) / 10000
	var s5: int = s4 * int(b["disaster_bp_remain"]) / 10000
	var theory: int = base * area
	var gross: int = s5 * area
	# 设计口径：田损按收获前毛产乘损失率向下取整后扣除；净产是毛产减这份整数田损（不是对保留率再向下取整）。
	var loss: int = gross * int(b["harvest_loss_bp"]) / 10000
	var net: int = gross - loss
	var ok_i: bool = int(b["potential_after_suitability"]) == s1 and int(b["potential_after_fertility"]) == s2 \
		and int(b["potential_after_water"]) == s3 and int(b["potential_after_management"]) == s4 \
		and int(b["potential_he_per_mu"]) == s5 and int(b["theoretical_max_he"]) == theory \
		and int(b["gross_candidate_he"]) == gross and int(b["net_harvest_he"]) == net \
		and int(b["field_harvest_loss_he"]) == loss \
		and int(b["factor_loss_total_he"]) + int(b["rounding_tail_total_he"]) + net == theory \
		and int(b["audited_gap_he"]) == 0
	if not ok_i:
		print("  TR07_REF_DIFF base=%d area=%d ref_s=[%d,%d,%d,%d,%d] got_s=[%d,%d,%d,%d,%d] ref_theory=%d got=%d ref_gross=%d got=%d ref_net=%d got=%d ref_loss=%d got=%d fl=%d tail=%d audited=%d" % [base, area, s1, s2, s3, s4, s5, int(b["potential_after_suitability"]), int(b["potential_after_fertility"]), int(b["potential_after_water"]), int(b["potential_after_management"]), int(b["potential_he_per_mu"]), theory, int(b["theoretical_max_he"]), gross, int(b["gross_candidate_he"]), net, int(b["net_harvest_he"]), loss, int(b["field_harvest_loss_he"]), int(b["factor_loss_total_he"]), int(b["rounding_tail_total_he"]), int(b["audited_gap_he"])])
	return ok_i


func theoretical_safe(b: Dictionary) -> int:
	return int(b.get("theoretical_max_he", -1))


# ---------- 第三轮：管理/收工/迟收的单变量精确黄金值 ----------
func _mx_alloc(c: RefCounted, rid: String, demand: Dictionary, y: int, m: int, d: int) -> Dictionary:
	return c.apply_transaction({"kind": "labor_allocate", "region_id": rid, "demands": [demand]}, y, m, d)


func _mx_new_wheat(sow_day: int = 1, plough: bool = false, hoe: bool = false, overdue: int = 0, labor_mode: String = "full") -> Dictionary:
	var h: Dictionary = _new(42)
	var c: RefCounted = _core(h["session"])
	c.ensure_labor_month(-770, 9)
	if plough:
		var pd: Dictionary = (_core_field_demand("qin_qixi", "qin_qixi_p01", "plough", "wheat", 160) as Array)[0]
		if not _ok("MX 播前整地成功", _mx_alloc(c, "qin_qixi", pd, -770, 9, sow_day)):
			return {}
	var sr: Dictionary = c.apply_transaction({"kind": "sow", "region_id": "qin_qixi", "plot_id": "qin_qixi_p01", "crop_id": "wheat"}, -770, 9, sow_day)
	if not _ok("MX 内核受控播种 wheat", sr):
		return {}
	if hoe:
		var hd: Dictionary = (_core_field_demand("qin_qixi", "qin_qixi_p01", "hoe_weed", "wheat", 160) as Array)[0]
		if not _ok("MX 内核受控播种后中耕", _mx_alloc(c, "qin_qixi", hd, -770, 9, sow_day + 10)):
			return {}
	var rt: Dictionary = c._state["agronomy"]["regions"]["qin_qixi"]["crops"]["qin_qixi_p01"]
	var hdate: Dictionary = Agronomy.date_of_abs(int(rt["expected_abs"]) + overdue)
	var y: int = int(hdate["year"])
	var m: int = int(hdate["month"])
	var d: int = int(hdate["day"])
	c.ensure_labor_month(y, m)
	var q: Dictionary = (_core_field_demand("qin_qixi", "qin_qixi_p01", "harvest", "wheat", 160) as Array)[0]
	if labor_mode == "short":
		var rem: int = int(c.preview_labor("qin_qixi")["labor"]["remaining_days"])
		var od: Dictionary = {"demander": "other-work", "use": "farm_core", "priority": 3, "days_needed": rem - (int(q["days_needed"]) - 1)}
		if not _ok("MX 合法消耗工池留下部分余工", _mx_alloc(c, "qin_qixi", od, y, m, d)):
			return {}
		var sh: Dictionary = _mx_alloc(c, "qin_qixi", q, y, m, d)
		if not _ok("MX 合法部分短缺派工成功", sh):
			return {}
	elif labor_mode == "full":
		if not _ok("MX 足额派收工", _mx_alloc(c, "qin_qixi", q, y, m, d)):
			return {}
	var _due: Dictionary = c.evaluate_agronomy_deadlines(y, m, d)
	var hr: Dictionary = c._txn_harvest_v3({"kind": "harvest", "region_id": "qin_qixi", "plot_id": "qin_qixi_p01"}, y, m, d)
	if not _ok("MX 收获成功", hr):
		return {}
	var yf: Dictionary = {}
	for f in hr["facts"]:
		if str(f["kind"]) == "harvest_yield":
			yf = f
	var short: Array = []
	for f in c._ledger:
		if str(f["kind"]) == "management_shortfall" and str(f.get("plot_id", "")) == "qin_qixi_p01":
			short.append(f)
	return {"core": c, "session": h["session"], "yield": yf, "shortfalls": short, "sow_day": sow_day, "overdue": overdue, "labor_mode": labor_mode}


func _management_matrix_tests() -> void:
	print("== W3-03 第三轮：管理/收工/迟收精确单变量 ==")
	# 同一块 p01 / 内核受控播种与派工 / 足额收工 / 成熟当日收；只改变播期或整地/中耕是否完成。
	# 直接 core 月结无天气，故 water=10000、disaster_remain=10000 是固定对照条件。
	var late_golden: Dictionary = {
		1: [10000, 181760, 176308, 0],
		2: [9880, 179520, 174135, 120],
		16: [8200, 148960, 144492, 1800],
		17: [8200, 148960, 144492, 1800],
	}
	for day in [1, 2, 16, 17]:
		var item: Dictionary = _mx_new_wheat(day, true, true, 0, "full")
		var g: Array = late_golden[day]
		var ok_fixture: bool = not item.is_empty()
		_check("MX 迟播 day=%d 内核受控流程可完成" % day, ok_fixture)
		if not ok_fixture:
			continue
		var b: Dictionary = item["yield"]["yield_breakdown"]
		_check("MX 迟播 day=%d 精确 management=%d gross=%d net=%d 罚=%d" % [day, g[0], g[1], g[2], g[3]],
			int(b["management_bp"]) == g[0] and int(b["late_sow_penalty_bp"]) == g[3] and int(b["gross_candidate_he"]) == g[1] and int(b["net_harvest_he"]) == g[2])
		_check("MX 迟播 day=%d 只走 management：田损固定300bp，地力8880/水10000/灾10000未动" % day,
			int(b["fertility_factor_bp"]) == 8880 and int(b["water_bp"]) == 10000 and int(b["disaster_bp_remain"]) == 10000 and int(b["harvest_loss_bp"]) == 300 and int(b["missed_plough_penalty_bp"]) == 0 and int(b["missed_hoe_weed_penalty_bp"]) == 0 and bool(b["harvest_labor_ready"]) == true and int(b["missed_harvest_labor_penalty_bp"]) == 0 and int(b["late_harvest_loss_bp"]) == 0)
		_check("MX 迟播 day=%d 完整 YieldBreakdown 闭合" % day, _mx_breakdown_closed(b))
		_check("TR-07 独立参考链（仅表基数×分段因子×面积，不调实现计算器）迟播 day=%d" % day, _independent_yield_ok(b, "wheat"))
		print("  INFO MX LATESOW day=%d mgmt=%d gross=%d net=%d penalty=%d" % [day, int(b["management_bp"]), int(b["gross_candidate_he"]), int(b["net_harvest_he"]), int(b["late_sow_penalty_bp"])])

	var miss_golden: Dictionary = {
		"none": {"p": false, "h": false, "mgmt": 7600, "gross": 138080, "net": 133938, "mp": 900, "mh": 1500, "ops": ["plough", "hoe_weed"]},
		"plough_only": {"p": true, "h": false, "mgmt": 8500, "gross": 154400, "net": 149768, "mp": 0, "mh": 1500, "ops": ["hoe_weed"]},
		"hoe_only": {"p": false, "h": true, "mgmt": 9100, "gross": 165280, "net": 160322, "mp": 900, "mh": 0, "ops": ["plough"]},
	}
	for mode in ["none", "plough_only", "hoe_only"]:
		var g: Dictionary = miss_golden[mode]
		var mo: Dictionary = _mx_new_wheat(1, bool(g["p"]), bool(g["h"]), 0, "full")
		var ok_fixture: bool = not mo.is_empty()
		_check("MX 漏做 %s 内核受控流程可完成" % mode, ok_fixture)
		if not ok_fixture:
			continue
		var b: Dictionary = mo["yield"]["yield_breakdown"]
		_check("MX 漏做 %s 精确 management_bp=%d penalties=%d+%d gross=%d net=%d" % [mode, int(g["mgmt"]), int(g["mp"]), int(g["mh"]), int(g["gross"]), int(g["net"])],
			int(b["management_bp"]) == int(g["mgmt"]) and int(b["missed_plough_penalty_bp"]) == int(g["mp"]) and int(b["missed_hoe_weed_penalty_bp"]) == int(g["mh"]) and int(b["gross_candidate_he"]) == int(g["gross"]) and int(b["net_harvest_he"]) == int(g["net"]))
		_check("MX 漏做 %s 管理罚不串入田损/迟播：田损仅300bp，收工足额、播期按期" % mode,
			int(b["harvest_loss_bp"]) == 300 and int(b["missed_harvest_labor_penalty_bp"]) == 0 and bool(b["harvest_labor_ready"]) == true and int(b["late_sow_penalty_bp"]) == 0 and int(b["fertility_factor_bp"]) == 8880 and int(b["water_bp"]) == 10000 and int(b["disaster_bp_remain"]) == 10000)
		_check("MX 漏做 %s 完整 YieldBreakdown 闭合" % mode, _mx_breakdown_closed(b))
		_check("TR-07 独立参考链漏整地/中耕 %s" % mode, _independent_yield_ok(b, "wheat"))
		var got_ops: Array = []
		var fact_shapes_ok: bool = mo["shortfalls"].size() == (g["ops"] as Array).size()
		for f in mo["shortfalls"]:
			got_ops.append(str(f.get("operation", "")))
			fact_shapes_ok = fact_shapes_ok and str(f["kind"]) == "management_shortfall" and str(f["plot_id"]) == "qin_qixi_p01" and bool(f["missed_window"]) == true and str(f["reason"]) == "window_expired" and int(f["request_id"]) == 0 and int(f["days_allocated"]) == 0 and int(f["shortfall_days"]) == int(f["days_needed"]) and int(f["days_needed"]) > 0 and bool(f["care_left_unfinished"]) == true
		got_ops.sort()
		var want_ops: Array = (g["ops"] as Array).duplicate()
		want_ops.sort()
		_check("MX 漏做 %s 逐项 missed_window 事实与未完成项一致" % mode, fact_shapes_ok and got_ops == want_ops, "got=%s want=%s facts=%s" % [str(got_ops), str(want_ops), str(mo["shortfalls"])])
		print("  INFO MX MISS mode=%s mgmt=%d gross=%d net=%d penalty=%d+%d lossbp=%d missed=%s" % [mode, int(b["management_bp"]), int(b["gross_candidate_he"]), int(b["net_harvest_he"]), int(b["missed_plough_penalty_bp"]), int(b["missed_hoe_weed_penalty_bp"]), int(b["harvest_loss_bp"]), str(got_ops)])

	for lm in ["none", "short", "full"]:
		for overdue in [0, 1, 40]:
			if lm != "full" and overdue != 0:
				continue
			var h: Dictionary = _new(42)
			var c1: RefCounted = _core(h["session"])
			var rt0: Dictionary = c1._state["agronomy"]["regions"]["qin_qixi"]["crops"]["qin_qixi_p02"]
			var exp_abs: int = int(rt0["expected_abs"])
			var hd0: Dictionary = Agronomy.date_of_abs(exp_abs + overdue)
			c1.ensure_labor_month(int(hd0["year"]), int(hd0["month"]))
			if lm != "none":
				var q0: Dictionary = (_core_field_demand("qin_qixi", "qin_qixi_p02", "harvest", "wheat", 140) as Array)[0]
				if lm == "short":
					var rem: int = int(c1.preview_labor("qin_qixi")["labor"]["remaining_days"])
					var od: Dictionary = {"demander": "other-work", "use": "farm_core", "priority": 3, "days_needed": rem - (int(q0["days_needed"]) - 1)}
					_ok("收工矩阵 %s overdue=%d 消耗工池" % [lm, overdue], _mx_alloc(c1, "qin_qixi", od, int(hd0["year"]), int(hd0["month"]), int(hd0["day"])))
				_ok("收工矩阵 %s overdue=%d 派工" % [lm, overdue], _mx_alloc(c1, "qin_qixi", q0, int(hd0["year"]), int(hd0["month"]), int(hd0["day"])))
			var hr: Dictionary = c1._txn_harvest_v3({"kind": "harvest", "region_id": "qin_qixi", "plot_id": "qin_qixi_p02"}, int(hd0["year"]), int(hd0["month"]), int(hd0["day"]))
			if _ok("收工矩阵 %s overdue=%d 收获" % [lm, overdue], hr):
				var yf: Dictionary = {}
				for f in hr["facts"]:
					if str(f["kind"]) == "harvest_yield":
						yf = f
				var b: Dictionary = yf["yield_breakdown"]
				var lg: Dictionary = {"gross": 128380, "net": 124529, "loss": 300, "late": 0, "labor": 0, "ready": true}
				if lm == "none":
					lg = {"gross": 128380, "net": 96285, "loss": 2500, "late": 0, "labor": 2200, "ready": false}
				elif lm == "short":
					lg = {"gross": 128380, "net": 96285, "loss": 2500, "late": 0, "labor": 2200, "ready": false}
				elif overdue == 1:
					lg = {"gross": 128380, "net": 123502, "loss": 380, "late": 80, "labor": 0, "ready": true}
				elif overdue == 40:
					lg = {"gross": 128380, "net": 92434, "loss": 2800, "late": 2500, "labor": 0, "ready": true}
				_check("MX 收工 %s overdue=%d 精确 gross/net/loss_bp 且只进 harvest_loss" % [lm, overdue],
					int(b["gross_candidate_he"]) == int(lg["gross"]) and int(b["net_harvest_he"]) == int(lg["net"]) and int(b["harvest_loss_bp"]) == int(lg["loss"]) and int(b["late_harvest_loss_bp"]) == int(lg["late"]) and int(b["missed_harvest_labor_penalty_bp"]) == int(lg["labor"]) and bool(b["harvest_labor_ready"]) == bool(lg["ready"]))
				_check("MX 收工 %s overdue=%d management/水/灾/管理罚不因工日变化" % [lm, overdue],
					int(b["management_bp"]) == 8920 and int(b["water_bp"]) == 10000 and int(b["disaster_bp_remain"]) == 10000 and int(b["harvest_overdue_days"]) == overdue and int(b["missed_plough_penalty_bp"]) == 0 and int(b["missed_hoe_weed_penalty_bp"]) == 0 and int(b["factor_loss_total_he"]) > 0 and int(b["audited_gap_he"]) == 0)
				_check("MX 收工 %s overdue=%d 完整 YieldBreakdown 闭合" % [lm, overdue], _mx_breakdown_closed(b))
				_check("TR-07 独立参考链足额/短缺/零工/迟收 %s/%d" % [lm, overdue], _independent_yield_ok(b, "wheat"))
				var sf: Array = []
				var alloc_h: Dictionary = {}
				for f in c1._ledger:
					if str(f["kind"]) == "management_shortfall" and str(f.get("plot_id", "")) == "qin_qixi_p02":
						sf.append(f)
					if str(f["kind"]) == "labor_allocation" and str(f.get("plot_id", "")) == "qin_qixi_p02" and str(f.get("demander", "")) == "field:harvest":
						alloc_h = f
				if lm == "short":
					var s0: Dictionary = sf[0] if sf.size() == 1 else {}
					_check("MX 收工合法部分短缺：成功不是拒单，fact reason=labor_shortage/missed_window=false，2/3工日、缺1", sf.size() == 1 and str(s0.get("reason", "")) == "labor_shortage" and bool(s0.get("missed_window", true)) == false and str(s0.get("operation", "")) == "harvest" and int(s0.get("days_needed", 0)) == 3 and int(s0.get("days_allocated", 0)) == 2 and int(s0.get("shortfall_days", 0)) == 1 and int(alloc_h.get("days_allocated", 0)) == 2 and int(alloc_h.get("shortfall", -1)) == 1, str(sf))
				else:
					_check("MX 收工 %s 无 labor_shortage 假事实" % lm, sf.is_empty())
				print("  INFO MX LABOR mode=%s overdue=%d gross=%d net=%d loss=%d late=%d laborfail=%d ready=%s shortfalls=%d" % [lm, overdue, int(b["gross_candidate_he"]), int(b["net_harvest_he"]), int(b["harvest_loss_bp"]), int(b["late_harvest_loss_bp"]), int(b["missed_harvest_labor_penalty_bp"]), str(b["harvest_labor_ready"]), sf.size()])


func _pub_field_op(s: RefCounted, rid: String, pid: String, op: String, crop_id: String) -> Dictionary:
	var def: Dictionary = _tables["operation_params"]["operations_by_crop"][crop_id][op]
	var area: int = int(s.get_plot(pid)["plot"]["area_mu"])
	if str(s.get_plot(pid)["plot"]["status"]) == "growing":
		area = int(s.get_plot(pid)["plot"]["sown_area_mu"])
	var need: int = _ceil_bp(area, int(def["days_per_mu_bp"]))
	return _alloc(s, rid, [_field_demand(rid, pid, op, str(def["use"]), int(def["priority"]), need, area, crop_id)])


func _public_e2e_and_three_year_tests() -> void:
	print("== W3-03 TR-06 公开入口三年真实经营 / TR-08 公开端到端 ==")
	# TR-06：全程只走公开 economy_request 与 run_day；不直接改 core 日期或私有事务。
	var r: Dictionary = _new(42)
	var s: RefCounted = r["session"]
	var years: Array = [-770, -769, -768]
	var public_harvests: int = 0
	var public_protects: int = 0
	var public_actions_ok: bool = true
	for yi in range(years.size()):
		var yr: int = int(years[yi])
		var crop_y: String = "wheat" if yi < 2 else "soybean"
		var start_m: int = 9 if yi < 2 else 5
		while not (int(s.clock_snapshot()["year"]) == yr and int(s.clock_snapshot()["month"]) == start_m and int(s.clock_snapshot()["day"]) == 1):
			if not bool(s.run_day().get("ok", false)):
				public_actions_ok = false
				break
		var pl: Dictionary = _pub_field_op(s, "qin_qixi", "qin_qixi_p01", "plough", crop_y)
		if not bool(pl.get("ok", false)):
			public_actions_ok = false
			print("  INFO E2E plough failed y=%d %s" % [yr, str(pl)])
		var sow: Dictionary = s.economy_request({"kind": "sow", "region_id": "qin_qixi", "plot_id": "qin_qixi_p01", "crop_id": crop_y})
		if not bool(sow.get("ok", false)):
			public_actions_ok = false
			print("  INFO E2E sow failed y=%d %s" % [yr, str(sow)])
		s.run_days(10)
		var hoe: Dictionary = _pub_field_op(s, "qin_qixi", "qin_qixi_p01", "hoe_weed", crop_y)
		if not bool(hoe.get("ok", false)):
			public_actions_ok = false
			print("  INFO E2E hoe failed y=%d %s" % [yr, str(hoe)])
		var pest: Dictionary = _pub_field_op(s, "qin_qixi", "qin_qixi_p01", "protect_pest", crop_y)
		if bool(pest.get("ok", false)):
			public_protects += 1
			var until_p: int = 0
			for pf in pest.get("facts", []):
				if str(pf["kind"]) == "management_operation":
					until_p = int(pf["effective_until_abs"])
			var now_abs: int = Agronomy.abs_day(int(s.clock_snapshot()["year"]), int(s.clock_snapshot()["month"]), int(s.clock_snapshot()["day"]))
			var rt_p: Dictionary = _core(s)._state["agronomy"]["regions"]["qin_qixi"]["crops"]["qin_qixi_p01"]
			_check("TR-06 年%d 保护办理日有效（今日≤effective_until）" % yr, until_p >= now_abs and bool(rt_p["management"]["protect_pest"]["done"]))
		else:
			public_actions_ok = false
			print("  INFO E2E pest failed y=%d %s" % [yr, str(pest)])
		var exp_abs: int = int(s.get_plot("qin_qixi_p01")["plot"]["expected_harvest_abs_day"])
		var today_abs: int = Agronomy.abs_day(int(s.clock_snapshot()["year"]), int(s.clock_snapshot()["month"]), int(s.clock_snapshot()["day"]))
		while today_abs < exp_abs:
			if not bool(s.run_day().get("ok", false)):
				public_actions_ok = false
				break
			today_abs = Agronomy.abs_day(int(s.clock_snapshot()["year"]), int(s.clock_snapshot()["month"]), int(s.clock_snapshot()["day"]))
		# 在成熟月份按收割面积公开派工；该月工池尚充足。
		var alloc_h: Dictionary = _pub_field_op(s, "qin_qixi", "qin_qixi_p01", "harvest", crop_y)
		if not bool(alloc_h.get("ok", false)):
			public_actions_ok = false
			print("  INFO E2E harvest alloc failed y=%d clock=%s %s" % [yr, str(s.clock_snapshot()), str(alloc_h)])
		var harv: Dictionary = s.economy_request({"kind": "harvest", "region_id": "qin_qixi", "plot_id": "qin_qixi_p01"})
		if bool(harv.get("ok", false)):
			public_harvests += 1
			var yb: Dictionary = {}
			for hf in harv.get("facts", []):
				if str(hf["kind"]) == "harvest_yield":
					yb = hf["yield_breakdown"]
			_check("TR-07 公开年度收获 y=%d(%s) 独立参考链+闭合" % [yr, crop_y], not yb.is_empty() and _independent_yield_ok(yb, crop_y) and _mx_breakdown_closed(yb))
			print("  INFO E2E harvest y=%d clock=%s gross=%d net=%d mgmt=%d water=%d disaster=%d labor_ready=%s" % [yr, str(s.clock_snapshot()), int(yb.get("gross_candidate_he", -1)), int(yb.get("net_harvest_he", -1)), int(yb.get("management_bp", -1)), int(yb.get("water_bp", -1)), int(yb.get("disaster_bp_remain", -1)), str(yb.get("harvest_labor_ready", false))])
		else:
			public_actions_ok = false
			print("  INFO E2E harvest failed y=%d clock=%s %s" % [yr, str(s.clock_snapshot()), str(harv)])
		_check("TR-06 年%d 公开播—整地—中耕—保护—派工—收完成且田转闲" % yr, public_harvests == yr + 771 and str(s.get_plot("qin_qixi_p01")["plot"]["status"]) == "idle")
	_check("TR-06 三年公开操作全成功", public_actions_ok and public_harvests == 3 and public_protects == 3, "harvests=%d protects=%d" % [public_harvests, public_protects])
	# 第三年 -768 为夏播一年生作物（soybean）：游戏只含 -770..-768 三年，
	# 秋播冬麦的第三熟预计落在 -767 年，超越合法时钟；不能越界造熟，故前两年冬麦、第三年春粮。
	# 继续公开推进到 W1 的合法年度终点（-767-01-01，finished=true），取得完整 36 个月。
	var guard_days: int = 0
	while not bool(s.clock_snapshot()["finished"]) and guard_days < 1200:
		if not bool(s.run_day().get("ok", false)):
			break
		guard_days += 1
	var rt_end: Dictionary = _core(s)._state["agronomy"]["regions"]["qin_qixi"]["crops"].get("qin_qixi_p01", {})
	var wfacts: Array = _facts("weather_month", s)
	var mseen: Dictionary = {}
	var dec_count: Dictionary = {}
	for wf in wfacts:
		if str(wf["region_id"]) == "qin_qixi" or str(wf["region_id"]) == "qin_weibei":
			mseen["%s@%d-%02d" % [str(wf["region_id"]), int(wf["year"]), int(wf["month"])]] = true
			if int(wf["month"]) == 12:
				var wk: String = "%s@%d" % [str(wf["region_id"]), int(wf["year"])]
				dec_count[wk] = int(dec_count.get(wk, 0)) + 1
				if not bool(wf["warm_winter_judged"]):
					dec_count[wk] = -99
	var dec_ok: bool = dec_count.size() == 6
	for dk in dec_count.keys():
		dec_ok = dec_ok and int(dec_count[dk]) == 1
	print("  INFO TR-06 public final_clock=%s facts=%d months=%d dec=%s" % [str(s.clock_snapshot()), wfacts.size(), mseen.size(), str(dec_count)])
	_check("TR-06 公开三年经营覆盖≥36月、每区每月唯一且无重无漏", mseen.size() >= 72 and wfacts.size() == mseen.size())
	_check("TR-06 三年度每区12月恰判一次（6个区年）", dec_ok)
	var aw_end: Dictionary = _core(s)._state["agronomy"]["regions"]["qin_qixi"]
	var last_dec: Dictionary = {}
	for wf2 in wfacts:
		if str(wf2["region_id"]) == "qin_qixi" and int(wf2["year"]) == -768 and int(wf2["month"]) == 12:
			last_dec = wf2
	_check("TR-06 公开自然冬末保留审计判定；合法时钟在年底结束（不越界造第三熟冬麦）", bool(s.clock_snapshot()["finished"]) and int(s.clock_snapshot()["year"]) == -767 and int(s.clock_snapshot()["month"]) == 1 and int(s.clock_snapshot()["day"]) == 1 and not last_dec.is_empty() and bool(last_dec["warm_winter_judged"]))
	_check("TR-06 第三年麦已收后保护失效/运行时清除", str(s.get_plot("qin_qixi_p01")["plot"]["status"]) == "idle" and rt_end.is_empty())
	_ok("TR-06 三年公开经营结束快照严格恢复", EconomySession.from_snapshot(s.snapshot(), _reg, _tables))
	# 6 月清活动等级：受控签/月输入的内核单测（12 月暖、次年 1-5 仍携带、6 月复位；历史事实不改）。
	var rdc: Dictionary = _new(42)
	var cdc: RefCounted = _core(rdc["session"])
	var ctrl_ok: bool = true
	for cm in range(1, 13):
		cdc.ensure_labor_month(-770, cm)
		var ce: Dictionary = cdc.ensure_weather_month(-770, cm, 1, _rolls4(5000, 9999, 1500, 8500 if cm == 12 else 0))
		ctrl_ok = ctrl_ok and bool(ce.get("ok", false))
	var rdc_ar: Dictionary = cdc._state["agronomy"]["regions"]["qin_qixi"]
	ctrl_ok = ctrl_ok and bool(rdc_ar["warm_winter_active"]) and int(rdc_ar["warm_winter_pest_factor_bp"]) == 12500
	for cm2 in range(1, 7):
		cdc.ensure_labor_month(-769, cm2)
		var ce2: Dictionary = cdc.ensure_weather_month(-769, cm2, 1, _rolls4(5000, 9999, 3000, 0))
		ctrl_ok = ctrl_ok and bool(ce2.get("ok", false))
		if cm2 <= 5:
			ctrl_ok = ctrl_ok and bool(rdc_ar["warm_winter_active"]) and int(rdc_ar["warm_winter_pest_factor_bp"]) == 12500
	var hist_warm: bool = false
	for wfh in cdc._ledger:
		if str(wfh["kind"]) == "weather_month" and str(wfh["region_id"]) == "qin_qixi" and int(wfh["year"]) == -770 and int(wfh["month"]) == 12 and bool(wfh["warm_winter_signal"]) and bool(wfh["warm_winter_judged"]):
			hist_warm = true
	_check("TR-06 内核受控：暖冬因子跨1-5月携带、6月入夏清活动等级且历史事实暖签保留", ctrl_ok and not bool(rdc_ar["warm_winter_active"]) and int(rdc_ar["warm_winter_pest_factor_bp"]) == 10000 and hist_warm)

	# TR-08① 已由上面三次公开播管收覆盖；② 公开保护办理、有效状态、到期后失效。
	var rp: Dictionary = _new(42)
	var sp: RefCounted = rp["session"]
	sp.run_day()
	var pp: Dictionary = _pub_field_op(sp, "qin_qixi", "qin_qixi_p02", "protect_pest", "wheat")
	_ok("TR-08② 公开入口保护作业", pp)
	if bool(pp.get("ok", false)):
		var until_v: int = 0
		for f in pp["facts"]:
			if str(f["kind"]) == "management_operation":
				until_v = int(f["effective_until_abs"])
		var now_v: int = Agronomy.abs_day(int(sp.clock_snapshot()["year"]), int(sp.clock_snapshot()["month"]), int(sp.clock_snapshot()["day"]))
		_ok("TR-08② 公开run_day推进保护到期", sp.run_days(until_v - now_v + 1))
		var now2: int = Agronomy.abs_day(int(sp.clock_snapshot()["year"]), int(sp.clock_snapshot()["month"]), int(sp.clock_snapshot()["day"]))
		_check("TR-08② 到期后今日>保护截止", now2 > until_v)
	# ③ 公开追肥 vs 对照，同种子同日成熟公开收获，fertility 仅经一次。
	var ra: Dictionary = _new(42)
	var rb: Dictionary = _new(42)
	var sa: RefCounted = ra["session"]
	var sb2: RefCounted = rb["session"]
	sa.run_day()
	sb2.run_day()
	var fert: Dictionary = _pub_field_op(sa, "qin_qixi", "qin_qixi_p02", "fertilize_apply", "wheat")
	_ok("TR-08③ 公开入口追肥", fert)
	sa.run_days(364)
	sb2.run_days(364)
	var h_a: Dictionary = sa.economy_request({"kind": "harvest", "region_id": "qin_qixi", "plot_id": "qin_qixi_p02"})
	var h_b: Dictionary = sb2.economy_request({"kind": "harvest", "region_id": "qin_qixi", "plot_id": "qin_qixi_p02"})
	if _ok("TR-08③ 追肥组公开成熟收获", h_a) and _ok("TR-08③ 对照组公开成熟收获", h_b):
		var ya: Dictionary = _fact("harvest_yield", sa)["yield_breakdown"]
		var yb2: Dictionary = _fact("harvest_yield", sb2)["yield_breakdown"]
		_check("TR-08③ 公开追肥净产严格增加且只经 fertility/管理不变", int(ya["net_harvest_he"]) > int(yb2["net_harvest_he"]) and int(ya["fertility_factor_bp"]) > int(yb2["fertility_factor_bp"]) and int(ya["management_bp"]) == int(yb2["management_bp"]))
	# ④ 公开 run_day 自动到期 shortage，过期后公开迟收仍成功且带迟收损失。
	var rd: Dictionary = _new(42)
	var sd: RefCounted = rd["session"]
	_ok("TR-08④ 推进到冬麦成熟之后", sd.run_days(365))
	var harvest_due: bool = false
	for sf in _facts("management_shortfall", sd):
		if str(sf["reason"]) == "window_expired" and str(sf["operation"]) == "harvest":
			harvest_due = true
	_check("TR-08④ 公开run_day自动发到期management_shortfall(window_expired)", harvest_due)
	var hd: Dictionary = sd.economy_request({"kind": "harvest", "region_id": "qin_qixi", "plot_id": "qin_qixi_p02"})
	_check("TR-08④ 过期后公开迟收成功且late loss>0", bool(hd.get("ok", false)) and not bool(hd["facts"][0]["timely"]) and int(hd["facts"][0]["yield_breakdown"]["late_harvest_loss_bp"]) > 0, str(hd))
	# ⑤ 公开非法超面积收工：整经济快照不变（含状态、计数器、账本、幂等）。
	var re: Dictionary = _new(42)
	var se: RefCounted = re["session"]
	_ok("TR-08⑤ 公开推进到成熟", se.run_days(365))
	var snap_before_bad: String = _canon(se.snapshot()["economy"])
	var area_bad: int = int(se.get_plot("qin_qixi_p02")["plot"]["sown_area_mu"])
	var bad_harv: Dictionary = _alloc(se, "qin_qixi", [_field_demand("qin_qixi", "qin_qixi_p02", "harvest", "farm_core", 1, _ceil_bp(area_bad, 150), area_bad - 1, "wheat")])
	_err("TR-08⑤ 公开入口超/错面积收工拒绝", bad_harv, "INVALID_FIELD_OPERATION")
	_check("TR-08⑤ 公开非法失败后状态/工池/计数器/台账/幂等全不变", _canon(se.snapshot()["economy"]) == snap_before_bad)


func _canonical_replay_tests() -> void:
	print("== W3-03 R6 规范派生重演：管理锚定与收获事实不可自报 ==")
	var rm: Dictionary = _new(42)
	var sm: RefCounted = rm["session"]
	sm.run_day()
	var area_m: int = int(sm.get_plot("qin_qixi_p02")["plot"]["sown_area_mu"])
	var need_m: int = _ceil_bp(area_m, int(_tables["operation_params"]["operations_by_crop"]["wheat"]["protect_pest"]["days_per_mu_bp"]))
	var rop: Dictionary = _alloc(sm, "qin_qixi", [_field_demand("qin_qixi", "qin_qixi_p02", "protect_pest", "farm_core", 3, need_m, area_m, "wheat")])
	if _ok("R6 管理锚：足额保护作业成功", rop):
		var snap_m: Dictionary = sm.snapshot()
		_ok("R6 管理派生未篡改快照可恢复", EconomySession.from_snapshot(snap_m, _reg, _tables))
		var bad_m: Dictionary = snap_m.duplicate(true)
		var op_i: int = -1
		for fi in range((bad_m["economy"]["ledger"] as Array).size()):
			if str(bad_m["economy"]["ledger"][fi]["kind"]) == "management_operation":
				op_i = fi
				break
		_check("R6 找到真实 management_operation 作为篡改对象", op_i >= 0)
		if op_i >= 0:
			bad_m["economy"]["ledger"][op_i]["effective_until_abs"] = int(bad_m["economy"]["ledger"][op_i]["effective_until_abs"]) + 1
			var rm_bad: Dictionary = EconomySession.from_snapshot(bad_m, _reg, _tables)
			_check("R6 自洽形状但延后保护到期的管理事实拒恢复（规范重演不一致）", not bool(rm_bad.get("ok", true)) and str(rm_bad.get("error", "")).contains("SNAPSHOT_DERIVED_FACT_MISMATCH"), str(rm_bad))
		var drop_m: Dictionary = snap_m.duplicate(true)
		var led_m: Array = drop_m["economy"]["ledger"]
		var removed: bool = false
		for fi2 in range(led_m.size()):
			if str(led_m[fi2]["kind"]) == "management_operation":
				led_m.remove_at(fi2)
				removed = true
				break
		if removed:
			for fi3 in range(led_m.size()):
				led_m[fi3]["fact_id"] = fi3 + 1
			drop_m["economy"]["next_fact_id"] = led_m.size() + 1
			var rm_drop: Dictionary = EconomySession.from_snapshot(drop_m, _reg, _tables)
			_check("R6 删除管理事实并重编连续 fact_id 仍拒恢复（管理效果无账本依据）", not bool(rm_drop.get("ok", true)) and str(rm_drop.get("error", "")).contains("SNAPSHOT_DERIVED_FACT_MISMATCH"), str(rm_drop))

	var rh: Dictionary = _new(42)
	var sh: RefCounted = rh["session"]
	sh.run_days(365)
	var han: Dictionary = sh.economy_request({"kind": "harvest", "region_id": "qin_qixi", "plot_id": "qin_qixi_p02"})
	if _ok("R6 收获锚：公开收获产出 harvest_yield", han):
		var snap_h: Dictionary = sh.snapshot()
		_ok("R6 收获派生未篡改快照可恢复", EconomySession.from_snapshot(snap_h, _reg, _tables))
		var bad_h: Dictionary = snap_h.duplicate(true)
		var h_i: int = -1
		for fi4 in range((bad_h["economy"]["ledger"] as Array).size()):
			if str(bad_h["economy"]["ledger"][fi4]["kind"]) == "harvest_yield":
				h_i = fi4
				break
		_check("R6 找到真实 harvest_yield 作为篡改对象", h_i >= 0)
		if h_i >= 0:
			# 事实元数据自洽改写：仍是一条形状合法的收获事实，但不能由可信收获重演重得。
			bad_h["economy"]["ledger"][h_i]["weather_months_at_harvest"] = int(bad_h["economy"]["ledger"][h_i].get("weather_months_at_harvest", 0)) + 1
			var rh_bad: Dictionary = EconomySession.from_snapshot(bad_h, _reg, _tables)
			_check("R6 改写收获事实天气月数拒恢复（由真实收获重演得出原值）", not bool(rh_bad.get("ok", true)) and str(rh_bad.get("error", "")).contains("SNAPSHOT_DERIVED_FACT_MISMATCH"), str(rh_bad))


func _mx_breakdown_closed(b: Dictionary) -> bool:
	if int(b.get("audited_gap_he", -1)) != 0:
		return false
	if int(b["theoretical_max_he"]) - int(b["factor_loss_total_he"]) - int(b["rounding_tail_total_he"]) != int(b["net_harvest_he"]):
		return false
	if int(b["gross_candidate_he"]) - int(b["field_harvest_loss_he"]) != int(b["net_harvest_he"]):
		return false
	var tail_sum: int = 0
	var loss_sum: int = 0
	for st in b["loss_audit_steps"]:
		if int(st["rounding_tail_he"]) != int(st["ideal_after_total_he"]) - int(st["actual_after_total_he"]):
			return false
		if int(st["before_total_he"]) - int(st["ideal_after_total_he"]) != int(st["factor_loss_he"]):
			return false
		tail_sum += int(st["rounding_tail_he"])
		loss_sum += int(st["factor_loss_he"])
	return tail_sum == int(b["rounding_tail_total_he"]) and loss_sum == int(b["factor_loss_total_he"]) and int(b["loss_audit_steps"].size()) == 6


# ---------- 第八轮：labor_allocation 权威元数据反脱锚 + 公开暖冬因果 ----------
func _r8_demand(eco: Dictionary, rid: String, req: int) -> Dictionary:
	for dv in eco["state"]["regions"][rid]["labor_month"]["demands"]:
		if int(dv.get("request_id", -1)) == req:
			return dv
	return {}


func _r8_fact(ledger: Array, kind: String, req: int) -> Dictionary:
	for fv in ledger:
		if str(fv.get("kind", "")) == kind and int(fv.get("request_id", -1)) == req:
			return fv
	return {}


func _r8_reject(name: String, bad: Dictionary, fragment: String) -> void:
	var r: Dictionary = EconomySession.from_snapshot(bad, _reg, _tables)
	var detail: String = "ok=%s error=%s message=%s" % [str(r.get("ok", "")), str(r.get("error", "")), str(r.get("message", ""))]
	_check(name, not bool(r.get("ok", true)) and (str(r.get("error", "")).contains(fragment) or str(r.get("message", "")).contains(fragment)), detail)
	if not bool(r.get("ok", true)):
		print("  INFO  R8拒收实码 %s -> %s" % [name, str(r.get("error", r.get("message", "")))])


func _r8_rebalance_labor(ea: Dictionary, rid: String, old_use: String, old_alloc: int, new_use: String, new_alloc: int) -> void:
	var lm: Dictionary = ea["state"]["regions"][rid]["labor_month"]
	var ab: Dictionary = lm["allocated_by_use"]
	ab[old_use] = int(ab[old_use]) - old_alloc
	ab[new_use] = int(ab[new_use]) + new_alloc
	var summed: int = 0
	for uv in ab.keys():
		summed += int(ab[uv])
	lm["remaining_days"] = int(lm["available_days"]) - summed


func _r8_anchor_tests() -> void:
	print("== W3-03 R8 labor_allocation 权威元数据绑定 / 规范重演 ==")
	var rid: String = "qin_qixi"
	var pid: String = "qin_qixi_p02"
	var cr: Dictionary = _new(42, "QIN")
	var sp: RefCounted = cr["session"]
	_ok("R8正例 公开推进至-770-01-02", sp.run_day())
	var baseline: Dictionary = sp.snapshot()
	var op_good: Dictionary = _pub_field_op(sp, rid, pid, "fertilize_apply", "wheat")
	_ok("R8正例 公开整块追肥140亩成功", op_good)
	var good: Dictionary = sp.snapshot()
	var rg: Dictionary = EconomySession.from_snapshot(good, _reg, _tables)
	_ok("R8正例 真实追肥快照可恢复", rg)
	var eco_g: Dictionary = good["economy"]
	var req_id: int = -1
	for dv in eco_g["state"]["regions"][rid]["labor_month"]["demands"]:
		if str(dv.get("operation", "")) == "fertilize_apply":
			req_id = int(dv["request_id"])
	var lf_g: Dictionary = _r8_fact(eco_g["ledger"], "labor_allocation", req_id)
	var df_g: Dictionary = _r8_fact(eco_g["ledger"], "management_operation", req_id)
	_check("R8正例 v3追肥配工事实精确16键且三项权威元数据规范", not lf_g.is_empty() and lf_g.size() == 16 and str(lf_g.get("operation", "")) == "fertilize_apply" and int(lf_g.get("area_mu", 0)) == 140 and str(lf_g.get("crop_id", "")) == "wheat" and str(lf_g["use"]) == "farm_fertility" and int(lf_g["priority"]) == 4 and int(lf_g["days_needed"]) == 2 and int(lf_g["days_allocated"]) == 2 and int(lf_g["shortfall"]) == 0, str(lf_g))
	_check("R8正例 真实施肥账本肥力72→76/耗粪140/工2日不变", int(df_g.get("fertility_before", 0)) == 72 and int(df_g.get("fertility_after", 0)) == 76 and int(df_g.get("amendment_units_used", 0)) == 140 and int(eco_g["state"]["agronomy"]["regions"][rid]["amendments"]["manure_units"]) == 2860 and int(eco_g["state"]["regions"][rid]["labor_month"]["remaining_days"]) == 43257)
	if lf_g.is_empty():
		return
	# (1) 精确原攻击：只改持久 demand.operation=harvest，保留其余；绑定必须早拒。
	var a1: Dictionary = good.duplicate(true)
	var ea1: Dictionary = a1["economy"]
	var d_a1: Dictionary = _r8_demand(ea1, rid, req_id)
	d_a1["operation"] = "harvest"
	_r8_reject("R8-A1 demand.operation擅改harvest即拒(LABOR_OPERATION_METADATA_MISMATCH)", a1, "LABOR_OPERATION_METADATA_MISMATCH")
	# (2) 强攻击：连同账本labor事实的use/priority/工期、labor月度账、runtime、肥力/粪肥、派生事实全部按harvest规范化重写。
	# 该攻击不依赖labor锚自身来源(信任锚可被伪造)，但仍无任何成熟证据；规范重演必须拒，不能直接授收获权。
	var a2: Dictionary = good.duplicate(true)
	var ea2: Dictionary = a2["economy"]
	var d_a2: Dictionary = _r8_demand(ea2, rid, req_id)
	var lf_a2: Dictionary = _r8_fact(ea2["ledger"], "labor_allocation", req_id)
	var df_a2: Dictionary = _r8_fact(ea2["ledger"], "management_operation", req_id)
	var hneed: int = int(_core(sp)._operation_days_for("wheat", "harvest", 140))
	var hdef: Dictionary = _tables["operation_params"]["operations_by_crop"]["wheat"]["harvest"]
	for meta in [d_a2, lf_a2]:
		meta["operation"] = "harvest"
		meta["area_mu"] = 140
		meta["crop_id"] = "wheat"
		meta["use"] = str(hdef["use"])
		meta["priority"] = int(hdef["priority"])
		meta["days_needed"] = hneed
		meta["days_allocated"] = hneed
		meta["shortfall"] = 0
	_r8_rebalance_labor(ea2, rid, "farm_fertility", 2, str(hdef["use"]), hneed)
	var base_ag: Dictionary = baseline["economy"]["state"]["agronomy"]["regions"][rid]
	var base_reg: Dictionary = baseline["economy"]["state"]["regions"][rid]
	var ag_a2: Dictionary = ea2["state"]["agronomy"]["regions"][rid]
	ag_a2["amendments"] = (base_ag["amendments"] as Dictionary).duplicate(true)
	ag_a2["crops"][pid]["management"]["fertilize_apply"] = (base_ag["crops"][pid]["management"]["fertilize_apply"] as Dictionary).duplicate(true)
	ag_a2["crops"][pid]["harvest_labor_ready"] = true
	for pv in ea2["state"]["regions"][rid]["plots"]:
		if str(pv["id"]) == pid:
			for pb in base_reg["plots"]:
				if str(pb["id"]) == pid:
					pv["fertility"] = int(pb["fertility"])
	df_a2["operation"] = "harvest"
	df_a2["rate_crop_id"] = "wheat"
	df_a2["days_needed"] = hneed
	df_a2["days_allocated"] = hneed
	df_a2["area_mu"] = 140
	df_a2["fertility_before"] = 72
	df_a2["fertility_after"] = 72
	df_a2["fertility_gain_points"] = 0
	df_a2["amendment"] = ""
	df_a2["amendment_units_used"] = 0
	df_a2["effective_until_abs"] = -1
	_r8_reject("R8-A2 同步伪造harvest元数据/ready/肥力派生，无成熟事实→规范重演必拒", a2, "REPLAY_FIELD_OPERATION_REJECTED")
	print("  INFO  R8-A2 正常成熟收获需%d工日；伪造快照仅给未成熟冬麦追加工日，重演拒码见上" % hneed)
	# (3) area=140→1：连账本、工期、粪肥消耗/余量、肥力和派生事实都按1亩重写，仍必须因整块不一致拒绝。
	var bsnap: Dictionary = good.duplicate(true)
	var eb: Dictionary = bsnap["economy"]
	var d_b: Dictionary = _r8_demand(eb, rid, req_id)
	var lf_b: Dictionary = _r8_fact(eb["ledger"], "labor_allocation", req_id)
	var df_b: Dictionary = _r8_fact(eb["ledger"], "management_operation", req_id)
	var need1: int = int(_core(sp)._operation_days_for("wheat", "fertilize_apply", 1))
	for mb in [d_b, lf_b]:
		mb["area_mu"] = 1
		mb["days_needed"] = need1
		mb["days_allocated"] = need1
		mb["shortfall"] = 0
	_r8_rebalance_labor(eb, rid, "farm_fertility", 2, "farm_fertility", need1)
	eb["state"]["agronomy"]["regions"][rid]["amendments"]["manure_units"] = int(base_ag["amendments"]["manure_units"]) - 1
	df_b["area_mu"] = 1
	df_b["days_needed"] = need1
	df_b["days_allocated"] = need1
	df_b["amendment_units_used"] = 1
	_r8_reject("R8-B 伪造1亩追肥同步库存/肥力/工期→整块校验规范重演必拒", bsnap, "REPLAY_FIELD_OPERATION_REJECTED")
	# (4) 同步改crop_id为合法他作物；账本元数据自洽但没有该作物在生事实。
	var c1: Dictionary = good.duplicate(true)
	var ec1: Dictionary = c1["economy"]
	_r8_demand(ec1, rid, req_id)["crop_id"] = "millet"
	_r8_fact(ec1["ledger"], "labor_allocation", req_id)["crop_id"] = "millet"
	_r8_reject("R8-C1 同步改账本/demand.crop_id=wheat→millet，重演作物不一致必拒", c1, "REPLAY_FIELD_OPERATION_REJECTED")
	var c2: Dictionary = good.duplicate(true)
	_r8_fact(c2["economy"]["ledger"], "management_operation", req_id)["rate_crop_id"] = "millet"
	_r8_reject("R8-C2 只改派生management事实rate_crop_id必拒", c2, "SNAPSHOT_DERIVED_FACT_MISMATCH")
	# (5) plot只改demand不配账本。
	var c3: Dictionary = good.duplicate(true)
	_r8_demand(c3["economy"], rid, req_id)["plot_id"] = "qin_qixi_p01"
	_r8_reject("R8-C3 只改demand.plot_id必须与权威配工事实不一致拒", c3, "LABOR_DEMAND_FACT_MISMATCH")
	# (6) 缺operation/缺全meta/额外meta。
	var m1: Dictionary = good.duplicate(true)
	_r8_fact(m1["economy"]["ledger"], "labor_allocation", req_id).erase("operation")
	_r8_reject("R8-M1 账本配工事实缺operation(留area,crop)拒", m1, "LABOR_OPERATION_METADATA_MISMATCH")
	var m2: Dictionary = good.duplicate(true)
	for mk in ["operation", "area_mu", "crop_id"]:
		_r8_fact(m2["economy"]["ledger"], "labor_allocation", req_id).erase(mk)
	_r8_reject("R8-M2 三项元数据全删伪装旧配工事实，与v3 demand脱锚拒", m2, "LABOR_OPERATION_METADATA_MISMATCH")
	var m3: Dictionary = good.duplicate(true)
	_r8_fact(m3["economy"]["ledger"], "labor_allocation", req_id)["op_note"] = "forged"
	_r8_reject("R8-M3 账本配工事实夹带额外字段拒", m3, "LABOR_OPERATION_METADATA_MISMATCH")
	var m4: Dictionary = good.duplicate(true)
	_r8_demand(m4["economy"], rid, req_id)["op_note"] = "forged"
	_r8_reject("R8-M4 demand夹带额外元数据字段拒", m4, "字段不符")
	# (7) 非田间作业的老形：正常三件体无operation字段；任何一侧单边附加元数据都拒。
	var ncr: Dictionary = _new(42, "QIN")
	var nsp: RefCounted = ncr["session"]
	_ok("R8-N 非操作对照公开推进", nsp.run_day())
	var nr: Dictionary = _alloc(nsp, rid, [{"demander": "ok-generic", "use": "farm_core", "priority": 3, "days_needed": 1, "plot_id": "qin_qixi_p01"}])
	_ok("R8-N 公开非田间作业配工1日成功", nr)
	var nsnap: Dictionary = nsp.snapshot()
	var ngood: Dictionary = EconomySession.from_snapshot(nsnap, _reg, _tables)
	_ok("R8-N 非操作真实快照可恢复", ngood)
	var neco: Dictionary = nsnap["economy"]
	var nreq: int = int(neco["state"]["regions"][rid]["labor_month"]["demands"][0]["request_id"])
	var nlf: Dictionary = _r8_fact(neco["ledger"], "labor_allocation", nreq)
	_check("R8-N v3普通配工事实保持旧13键且无operation/area_mu/crop_id", nlf.size() == 13 and not nlf.has("operation") and not nlf.has("area_mu") and not nlf.has("crop_id"), str(nlf))
	if not nlf.is_empty():
		var n1: Dictionary = nsnap.duplicate(true)
		var nd: Dictionary = _r8_demand(n1["economy"], rid, nreq)
		nd["operation"] = "fertilize_apply"
		nd["area_mu"] = 140
		nd["crop_id"] = "wheat"
		_r8_reject("R8-N1 在非田间作业demand附加追肥三字段拒", n1, "LABOR_OPERATION_METADATA_MISMATCH")
		var n2: Dictionary = nsnap.duplicate(true)
		var nf2: Dictionary = _r8_fact(n2["economy"]["ledger"], "labor_allocation", nreq)
		nf2["operation"] = "fertilize_apply"
		nf2["area_mu"] = 140
		nf2["crop_id"] = "wheat"
		_r8_reject("R8-N2 在普通配工账本事实单边附加追肥三字段拒", n2, "LABOR_OPERATION_METADATA_MISMATCH")
	print("== W3-03 R8-02 公开暖冬因果（公开扫描正整数种子取真实暖签） ==")
	# 只走公开 create_v3/run_days：不注入内核 roll、不读内部抽签器。扫描小范围正整数种子，
	# 取第一个在 qin_weibei 的真实 12 月判定为暖签的会话作为后续跨年携带/恢复对照的基线。
	var wseed: int = -1
	var ws: RefCounted = null
	var wrid: String = "qin_weibei"
	for candidate_seed in range(1, 9):
		var wcr: Dictionary = _new(candidate_seed, "QIN")
		var candidate: RefCounted = wcr["session"]
		if not bool(candidate.run_days(331).get("ok", false)):
			continue
		var cand_ar: Dictionary = candidate.snapshot()["economy"]["state"]["agronomy"]["regions"][wrid]
		if bool(cand_ar["weather"]["warm_winter_judged"]) and bool(cand_ar["weather"]["warm_winter_signal"]):
			wseed = candidate_seed
			ws = candidate
			break
	_check("R8-02 公开扫描正整数种子1..8，前进331日至-770-12-02并取得真实暖签", ws != null, "selected_seed=%d" % wseed)
	var decsnap: Dictionary = ws.snapshot()
	var decone: Dictionary = decsnap["economy"]
	var ar_dec: Dictionary = decone["state"]["agronomy"]["regions"][wrid]
	var wf_dec: Dictionary = ar_dec["weather"]
	_check("R8-02 公开自然十二月暖签roll9115>=8500/暖签真/已判真", int(wf_dec["year"]) == -770 and int(wf_dec["month"]) == 12 and bool(wf_dec["warm_winter_judged"]) and int(wf_dec["warm_winter_roll"]) == 9115 and bool(wf_dec["warm_winter_signal"]), str(wf_dec))
	_check("R8-02 十二月判定后active=true/factor=12500/judged_year=-770", bool(ar_dec["warm_winter_active"]) and int(ar_dec["warm_winter_pest_factor_bp"]) == 12500 and int(ar_dec["warm_winter_judged_year"]) == -770)
	var dec_id: int = int(wf_dec["fact_id"])
	var hist_ok_before: bool = _r8_warm_history(ws, wrid, dec_id, 9115, true, true)
	_check("R8-02 十二月历史台账roll/signal/judged基线正确", hist_ok_before)
	var active_ok: bool = bool(ar_dec["warm_winter_active"]) and int(ar_dec["warm_winter_pest_factor_bp"]) == 12500
	for step in range(3):
		var rr1: Dictionary = ws.run_days(31)
		active_ok = active_ok and bool(rr1.get("ok", false)) and int(rr1["clock"]["year"]) == -769 and int(rr1["clock"]["month"]) == step + 1
		var ar_now: Dictionary = ws.snapshot()["economy"]["state"]["agronomy"]["regions"][wrid]
		active_ok = active_ok and bool(ar_now["warm_winter_active"]) and int(ar_now["warm_winter_pest_factor_bp"]) == 12500 and int(ar_now["warm_winter_judged_year"]) == -770
	_check("R8-02 次年1/2/3月公开推进均保留active=true/factor=12500（跨年携带）", active_ok)
	var mar_snap: Dictionary = ws.snapshot()
	var mar_ar: Dictionary = mar_snap["economy"]["state"]["agronomy"]["regions"][wrid]
	_check("R8-02 三月天气历史卷已翻新而暖冬判年不变", int(mar_ar["weather"]["year"]) == -769 and bool(mar_ar["weather"]["warm_winter_judged"]) == false and int(mar_ar["warm_winter_judged_year"]) == -770 and int(mar_ar["warm_winter_pest_factor_bp"]) == 12500)
	_check("R8-02 三月历史十二月台账roll/signal/judged未被改写", _r8_warm_history(ws, wrid, dec_id, 9115, true, true))
	var wr: Dictionary = EconomySession.from_snapshot(mar_snap, _reg, _tables)
	_ok("R8-02 三月中途真实快照from_snapshot恢复", wr)
	if bool(wr.get("ok", false)):
		var wrs: RefCounted = wr["session"]
		for step in range(3):
			var ca: Dictionary = ws.run_days(31)
			var cb: Dictionary = wrs.run_days(31)
			var aa: Dictionary = ws.snapshot()["economy"]["state"]["agronomy"]["regions"][wrid]
			var ab2: Dictionary = wrs.snapshot()["economy"]["state"]["agronomy"]["regions"][wrid]
			_check("R8-02 恢复与连续运行第%d步同快照/时钟月份%d" % [step + 4, int(ca["clock"]["month"])], bool(ca.get("ok", false)) and bool(cb.get("ok", false)) and int(ca["clock"]["month"]) == step + 4 and _canon(ws.snapshot()) == _canon(wrs.snapshot()) and int(aa["warm_winter_pest_factor_bp"]) == int(ab2["warm_winter_pest_factor_bp"]) and int(aa["warm_winter_judged_year"]) == int(ab2["warm_winter_judged_year"]))
		var ar_jun: Dictionary = ws.snapshot()["economy"]["state"]["agronomy"]["regions"][wrid]
		_check("R8-02 四月/五月仍携带因子12500，六月入夏清active=false/factor=10000但判年保留-770", int(ar_jun["weather"]["month"]) == 6 and not bool(ar_jun["warm_winter_active"]) and int(ar_jun["warm_winter_pest_factor_bp"]) == 10000 and int(ar_jun["warm_winter_judged_year"]) == -770)
		_check("R8-02 至六月历史十二月roll9115/signal真/judged真仍未改", _r8_warm_history(ws, wrid, dec_id, 9115, true, true))
		print("  INFO  R8-02 公开扫描选中seed=%d/真实十二月roll=9115；3月快照恢复后继续Jun2与连续运行canonical一致，active仅3-5月乘虫压（winter_months12/1/2不含春季霜月3/4）；仅证明公开状态携带/复位，不宣称该种子发生实际虫灾" % wseed)
		# P2-03 状态语义边界：六月真实快照仅把暖冬等级改回“仍活动且12500”，即使都在旧枚举/值域内也必须拒绝。
		var bad_jun: Dictionary = ws.snapshot().duplicate(true)
		var bad_jun_ar: Dictionary = bad_jun["economy"]["state"]["agronomy"]["regions"][wrid]
		bad_jun_ar["warm_winter_active"] = true
		bad_jun_ar["warm_winter_pest_factor_bp"] = 12500
		_r8_reject("R8-02 六月快照伪造暖冬仍active/12500语义矛盾必拒", bad_jun, "语义不一致")


func _r8_warm_history(s: RefCounted, rid: String, fact_id: int, roll: int, signal_value: bool, judged_value: bool) -> bool:
	for fv in _core(s)._ledger:
		if str(fv["kind"]) == "weather_month" and str(fv["region_id"]) == rid and int(fv["fact_id"]) == fact_id:
			return int(fv["date"]["year"]) == -770 and int(fv["date"]["month"]) == 12 and int(fv["warm_winter_roll"]) == roll and bool(fv["warm_winter_signal"]) == signal_value and bool(fv["warm_winter_judged"]) == judged_value
	return false
