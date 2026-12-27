extends SceneTree
## W3-07 水利工程 v1 测试：独立 v7 容器/账本/完整单时间线重演，复用冻结 W3-01～06。
const EconomyLoader = preload("res://godot/scripts/economy/economy_loader.gd")
const EconomySession = preload("res://godot/scripts/economy/economy_session.gd")
const DataCatalog = preload("res://godot/scripts/core/data_catalog.gd")
var passed: int = 0
var failed: int = 0
var tables: Dictionary = {}
var tables_v6: Dictionary = {}
var clock: Dictionary = {}
var reg: Dictionary = {}
var hash_v7: String = ""
var hash_v6: String = ""

func _initialize() -> void: call_deferred("_run")
func ck(name: String, cond: bool, detail: String = "") -> void:
	if cond: passed += 1; print("  PASS  " + name)
	else: failed += 1; print("  FAIL  " + name + (" :: " + detail if detail != "" else ""))
func ok(name: String, r: Dictionary) -> bool:
	var good: bool = bool(r.get("ok", false))
	ck(name, good, "code=%s msg=%s err=%s" % [str(r.get("code", "")), str(r.get("message", "")), str(r.get("error", ""))])
	return good
func exact_err(r: Dictionary, want: String) -> bool:
	return not bool(r.get("ok", true)) and str(r.get("code", "")) == want and str(r.get("error", "")).begins_with(want + "：")
func rejected(name: String, r: Dictionary) -> bool:
	var good: bool = not bool(r.get("ok", true)) and str(r.get("code", "")) != "" and str(r.get("error", "")).begins_with(str(r.get("code", "")) + "：")
	ck(name, good, "code=%s msg=%s err=%s" % [str(r.get("code", "")), str(r.get("message", "")), str(r.get("error", ""))])
	return good
func newv(seed_v: int = 42, nid: String = "QIN", args: Dictionary = {}) -> Dictionary:
	return EconomySession.create_v7(seed_v, clock, reg, nid, tables, args)
func canon(s: RefCounted) -> String: return EconomyLoader.canonical_text(s.snapshot())
func keys_eq(d: Dictionary, arr: Array) -> bool:
	var a: Array = d.keys(); a.sort()
	var b: Array = arr.duplicate(); b.sort()
	return a == b
func wfacts(s: RefCounted, kind: String) -> Array:
	var out: Array = []
	for f in s._water._ledger:
		if str(f["kind"]) == kind: out.append(f)
	return out
func ofacts(s: RefCounted, kind: String) -> Array:
	var out: Array = []
	for f in s._core._ledger:
		if str(f["kind"]) == kind: out.append(f)
	return out
func vfacts(s: RefCounted, kind: String) -> Array:
	var out: Array = []
	for f in s._v6._ledger:
		if str(f["kind"]) == kind: out.append(f)
	return out
func ofact_id(s: RefCounted, fid: int) -> Dictionary:
	for f in s._core._ledger:
		if int(f["fact_id"]) == fid: return f
	return {}
func wfact_region_year(s: RefCounted, region: String, year: int) -> Dictionary:
	for f in s._water._ledger:
		if str(f["kind"]) == "waterwork_service" and str(f["region_id"]) == region and int(f["year"]) == year: return f
	return {}
func build_base(rid: String, kind: String, plots: Array, key: String) -> Dictionary:
	return {"kind": "waterwork_build", "region_id": rid, "waterwork_kind": kind, "plot_ids": plots, "client_key": key}

func _run() -> void:
	print("== W3-07 水利工程 v1 测试 ==")
	var lr: Dictionary = EconomyLoader.load_tables_v7()
	if not ok("v7 装载十七表并交叉校验", lr): _finish(); return
	tables = lr["tables"]
	hash_v7 = str(lr["table_hash"])
	hash_v6 = EconomyLoader.hash_tables_v6(tables)
	ck("v7 tables_hash 64 位且确定可复算", hash_v7.length() == 64 and hash_v7 == EconomyLoader.hash_tables_v7(tables), hash_v7)
	ck("v6 冻结子集 hash 独立重算且与 v7 完整 hash 区分", hash_v6.length() == 64 and hash_v6 == EconomyLoader.hash_tables_v6(tables) and hash_v6 != hash_v7, "v6=" + hash_v6 + " v7=" + hash_v7)
	ck("v7 完整表集 hash 可按 v7 算法独立复算，且不等于冻结 v6 子集 hash", hash_v7 == EconomyLoader.hash_tables_v7(tables) and hash_v7 != hash_v6)
	print("  INFO  v7 tables_hash=", hash_v7)
	print("  INFO  v6 subset hash=", hash_v6)
	var wp: Dictionary = tables["waterworks_params"]
	ck("水利定稿常量：窗口2月/预算6000/上限6/初值80/决口30/修复60", int(wp["maintenance_window_month"]) == 2 and int(wp["engineering_budget_he_by_region"]["qin_qixi"]) == 6000 and int(wp["max_assets_per_region"]) == 6 and int(wp["initial_new_condition"]) == 80 and int(wp["dyke_breach_condition_points"]) == 30 and int(wp["breach_repair_condition_floor"]) == 60)
	ck("四类模板精确：canal/pond/dyke/well 且无等级/升级字段", keys_eq(wp["kind_templates"], ["canal", "pond", "dyke", "well"]) and int(wp["kind_templates"]["canal"]["design_irrigation_points"]) == 24 and int(wp["kind_templates"]["pond"]["design_drought_buffer_bp"]) == 500 and int(wp["kind_templates"]["dyke"]["design_dyke_protection_bp"]) == 800 and int(wp["kind_templates"]["well"]["build_grain_he"]) == 500 and not wp["kind_templates"]["canal"].has("level"))
	for spec in [["缺参数表", "missing"], ["缺 canal 模板", "template"], ["资产上限0", "cap"], ["初值 condition=101", "cond"], ["初值 plot_ids 为空", "plots"], ["初值未知 region", "rid"], ["初值重复 asset_id", "dup"]]:
		var bad: Dictionary = tables.duplicate(true)
		var tag: String = str(spec[1])
		if tag == "missing": bad.erase("waterworks_params")
		elif tag == "template": bad["waterworks_params"]["kind_templates"].erase("canal")
		elif tag == "cap": bad["waterworks_params"]["max_assets_per_region"] = 0
		elif tag == "cond": bad["initial_waterworks"]["assets"][0]["condition"] = 101
		elif tag == "plots": bad["initial_waterworks"]["assets"][0]["benefit_plot_ids"] = []
		elif tag == "rid": bad["initial_waterworks"]["assets"][0]["region_id"] = "nowhere"
		elif tag == "dup": bad["initial_waterworks"]["assets"].append((bad["initial_waterworks"]["assets"][0] as Dictionary).duplicate(true))
		ck("loader v7 反例 " + str(spec[0]) + " 拒载", not bool(EconomyLoader.validate_tables_v7(bad).get("ok", true)))
	for pspec in [["非耕地 qin_weibei_p03", ["qin_weibei_p03"]], ["跨区 qin_qixi_p01", ["qin_qixi_p01"]], ["同区重复 qin_weibei_p01", ["qin_weibei_p01", "qin_weibei_p01"]], ["不存在 qin_weibei_p99", ["qin_weibei_p99"]]]:
		var badp: Dictionary = tables.duplicate(true)
		badp["initial_waterworks"]["assets"][0]["benefit_plot_ids"] = (pspec[1] as Array).duplicate()
		var lpr: Dictionary = EconomyLoader.validate_tables_v7(badp)
		ck("loader v7 反例 初值受益地块" + str(pspec[0]) + " 拒载且专用错误", not bool(lpr.get("ok", true)) and str(lpr.get("error", "")).begins_with("WATERWORKS_INITIAL_PLOTS_INVALID"), str(lpr.get("error", "")))
	var badz: Dictionary = tables.duplicate(true)
	var keep_rows: Array = []
	for zr in badz["initial_waterworks"]["assets"]:
		if not str(zr["region_id"]).begins_with("qin_"):
			keep_rows.append(zr)
	badz["initial_waterworks"]["assets"] = keep_rows
	var lzr: Dictionary = EconomyLoader.validate_tables_v7(badz)
	ck("loader v7 反例 删去 qin_* 两地区全部初始资产（剩6）拒载且专用错误", not bool(lzr.get("ok", true)) and str(lzr.get("error", "")).begins_with("WATERWORKS_INITIAL_ASSETS_MISSING"), str(lzr.get("error", "")))
	clock = DataCatalog.load_clock_config()["data"]
	reg = DataCatalog.load_state_registry()["data"]
	var l6: Dictionary = EconomyLoader.load_tables_v6()
	tables_v6 = l6["tables"]

	# ---------- A. v7 外层/初值/标量受益 ----------
	var made: Dictionary = newv()
	if not ok("create_v7 seed42 QIN", made): _finish(); return
	var s: RefCounted = made["session"]
	var sx: Dictionary = s.snapshot()
	ck("v7 外层字段恰为 w3_schema_version/rules/economy/w3_extra 且版本=7", keys_eq(sx, ["w3_schema_version", "rules", "economy", "w3_extra"]) and int(sx["w3_schema_version"]) == 7)
	ck("v7 w3_extra 恰含 v6 与 waterworks_v1", keys_eq(sx["w3_extra"], ["v6", "waterworks_v1"]))
	ck("waterworks_v1 容器四键：state/ledger/next_fact_id/tables_hash", keys_eq(sx["w3_extra"]["waterworks_v1"], ["state", "ledger", "next_fact_id", "tables_hash"]))
	ck("waterworks state 五键且初态资产=2/账本空/next_fact_id=1", keys_eq(sx["w3_extra"]["waterworks_v1"]["state"], ["assets", "engineering_budget_spent_he", "next_build_seq", "idempotency", "service_done"]) and (sx["w3_extra"]["waterworks_v1"]["state"]["assets"] as Dictionary).size() == 2 and (sx["w3_extra"]["waterworks_v1"]["ledger"] as Array).is_empty() and int(sx["w3_extra"]["waterworks_v1"]["next_fact_id"]) == 1)
	ck("外层/容器两处 tables_hash 分别等于 v7 与 v6 冻结子集，不互替", str(sx["w3_extra"]["waterworks_v1"]["tables_hash"]) == hash_v7 and str(sx["w3_extra"]["v6"]["tables_hash"]) == hash_v6 and hash_v7 != hash_v6)
	var aw: Dictionary = s._water._state["assets"]
	ck("仅激活国两地区初值资产入账：qin_qixi canal86/900、qin_weibei well78/400，未引入他国资产", keys_eq(aw, ["ww_qin_qixi_canal", "ww_qin_weibei_well"]) and int(aw["ww_qin_qixi_canal"]["condition"]) == 86 and int(aw["ww_qin_qixi_canal"]["silt_bp"]) == 900 and int(aw["ww_qin_weibei_well"]["condition"]) == 78 and int(aw["ww_qin_weibei_well"]["silt_bp"]) == 400 and not aw.has("ww_jin_jinbeiyuan_pond"))
	var akeys: Array = (aw["ww_qin_qixi_canal"] as Dictionary).keys(); akeys.sort()
	ck("初始资产字段规范：benefit_plot_ids 升序、built_ym=-9240、last_service_year=-771、无 level/升级键", aw["ww_qin_qixi_canal"]["benefit_plot_ids"] == ["qin_qixi_p01", "qin_qixi_p02"] and int(aw["ww_qin_qixi_canal"]["built_ym"]) == -9240 and int(aw["ww_qin_qixi_canal"]["last_service_year"]) == -771 and not (aw["ww_qin_qixi_canal"] as Dictionary).has("level") and akeys == ["asset_id", "benefit_plot_ids", "breached", "built_ym", "condition", "debt_grain_he", "debt_labor_days", "kind", "last_service_year", "region_id", "silt_bp"])
	var bqq: Dictionary = s.water_benefit_for_plot("qin_qixi_p01", -770, 1)
	ck("qixi_p01 初始标量受益 canal：18/4/156/0/0，source=canal", bool(bqq.get("ok", false)) and int(bqq["irrigation_points"]) == 18 and int(bqq["drainage_points"]) == 4 and int(bqq["drought_buffer_bp"]) == 156 and int(bqq["waterlog_drain_bp"]) == 0 and int(bqq["dyke_protection_bp"]) == 0 and bqq["source_asset_ids"] == ["ww_qin_qixi_canal"], str(bqq))
	var bqq2: Dictionary = s.water_benefit_for_plot("qin_qixi_p02", -770, 1)
	ck("qixi_p02 同时受 canal 受益 18/4/156", bool(bqq2.get("ok", false)) and int(bqq2["irrigation_points"]) == 18 and int(bqq2["drought_buffer_bp"]) == 156)
	var bwq: Dictionary = s.water_benefit_for_plot("qin_weibei_p01", -770, 1)
	ck("weibei_p01 初始标量受益 well：8/0/224/0/0，source=well", bool(bwq.get("ok", false)) and int(bwq["irrigation_points"]) == 8 and int(bwq["drought_buffer_bp"]) == 224 and int(bwq["drainage_points"]) == 0 and bwq["source_asset_ids"] == ["ww_qin_weibei_well"], str(bwq))
	ck("受益查询未知地块拒 WATER_BENEFIT_UNKNOWN_PLOT", exact_err(s.water_benefit_for_plot("no_such_plot", -770, 1), "WATER_BENEFIT_UNKNOWN_PLOT"))
	ck("受益查询非当前月拒 WATER_BENEFIT_NOT_CURRENT_MONTH", exact_err(s.water_benefit_for_plot("qin_qixi_p01", -769, 1), "WATER_BENEFIT_NOT_CURRENT_MONTH"))

	# ---------- B. 新建：校验/幂等/shortage/预算恢复 ----------
	var g0: String = canon(s)
	ck("plot_ids 空数组拒（strict 缺省）", exact_err(s.waterworks_request(build_base("qin_qixi", "dyke", [], "bad_empty")), "WATERWORKS_INVALID_PLOTS") and canon(s) == g0)
	ck("plot_ids 原始重复拒（即使指向同一合法地块）", exact_err(s.waterworks_request(build_base("qin_qixi", "dyke", ["qin_qixi_p01", "qin_qixi_p01"], "bad_dup")), "WATERWORKS_INVALID_PLOTS") and canon(s) == g0)
	ck("plot_ids 非可耕地 qixi_p03 拒", exact_err(s.waterworks_request(build_base("qin_qixi", "dyke", ["qin_qixi_p03"], "bad_marsh")), "WATERWORKS_INVALID_PLOTS") and canon(s) == g0)
	ck("plot_ids 跨地区 qin_weibei_p01 拒", exact_err(s.waterworks_request(build_base("qin_qixi", "dyke", ["qin_weibei_p01"], "bad_regionplot")), "WATERWORKS_INVALID_PLOTS") and canon(s) == g0)
	ck("plot_ids 非数组拒", exact_err(s.waterworks_request({"kind": "waterwork_build", "region_id": "qin_qixi", "waterwork_kind": "dyke", "plot_ids": "qin_qixi_p01", "client_key": "bad_type"}), "WATERWORKS_INVALID_PLOTS") and canon(s) == g0)
	ck("未知 waterwork_kind 拒 WATERWORKS_INVALID_KIND", exact_err(s.waterworks_request(build_base("qin_qixi", "reservoir", ["qin_qixi_p01"], "bad_kind")), "WATERWORKS_INVALID_KIND") and canon(s) == g0)
	ck("非法 client_key（空格）拒 WATERWORKS_INVALID_CLIENT_KEY", exact_err(s.waterworks_request(build_base("qin_qixi", "dyke", ["qin_qixi_p01"], "bad key!")), "WATERWORKS_INVALID_CLIENT_KEY") and canon(s) == g0)
	ck("未激活/未知地区 qin_weibei 之外的 jin_jinbeiyuan 拒 WATERWORKS_UNKNOWN_REGION", exact_err(s.waterworks_request(build_base("jin_jinbeiyuan", "dyke", ["jin_jinbeiyuan_p01"], "bad_inactive")), "WATERWORKS_UNKNOWN_REGION") and canon(s) == g0)
	ck("未知地区拒 WATERWORKS_UNKNOWN_REGION", exact_err(s.waterworks_request(build_base("nowhere", "dyke", ["nowhere_p01"], "bad_unknown")), "WATERWORKS_UNKNOWN_REGION") and canon(s) == g0)
	ck("未知请求 kind 拒 WATERWORKS_UNKNOWN_KIND", exact_err(s.waterworks_request({"kind": "waterwork_upgrade", "region_id": "qin_qixi"}), "WATERWORKS_UNKNOWN_KIND") and canon(s) == g0)
	ck("请求带未知字段拒 WATERWORKS_INVALID_ARGUMENT", exact_err(s.waterworks_request({"kind": "waterwork_build", "region_id": "qin_qixi", "waterwork_kind": "dyke", "plot_ids": ["qin_qixi_p01"], "client_key": "bad_field", "level": 2}), "WATERWORKS_INVALID_ARGUMENT") and canon(s) == g0)
	ck("v7 公开旧入口拒绝 seed 工程粮支取", exact_err(s.economy_request({"kind": "withdraw", "region_id": "qin_qixi", "account": "seed", "reason": "engineering", "qty_he": 1}), "V6_EXTERNAL_OLD_TXN_FORBIDDEN") and canon(s) == g0)
	ck("v7 公开旧入口拒绝 relief 工程粮支取", exact_err(s.economy_request({"kind": "withdraw", "region_id": "qin_qixi", "account": "relief", "reason": "engineering", "qty_he": 1}), "V6_EXTERNAL_OLD_TXN_FORBIDDEN") and canon(s) == g0)
	ck("v7 公开旧入口拒绝 military 工程粮支取", exact_err(s.economy_request({"kind": "withdraw", "region_id": "qin_qixi", "account": "military", "reason": "engineering", "qty_he": 1}), "V6_EXTERNAL_OLD_TXN_FORBIDDEN") and canon(s) == g0)
	ck("v7 公开旧入口拒绝 general 非 engineering 支取（原因非白名单）", exact_err(s.economy_request({"kind": "withdraw", "region_id": "qin_qixi", "account": "general", "reason": "ordinary", "qty_he": 1}), "V6_EXTERNAL_OLD_TXN_FORBIDDEN") and canon(s) == g0)
	ck("v7 公开旧入口拒绝真实 stocktake（盘亏/盘盈统一入口）", exact_err(s.economy_request({"kind": "stocktake", "region_id": "qin_qixi"}), "V6_EXTERNAL_OLD_TXN_FORBIDDEN") and canon(s) == g0)
	ck("v7 公开旧入口拒绝 store", exact_err(s.economy_request({"kind": "store", "region_id": "qin_qixi", "account": "general", "crop_id": "wheat", "qty_he": 1, "reason": "external_store"}), "V6_EXTERNAL_OLD_TXN_FORBIDDEN") and canon(s) == g0)

	var oldn0: int = s._core._ledger.size()
	var rb1: Dictionary = s.waterworks_request(build_base("qin_qixi", "dyke", ["qin_qixi_p02", "qin_qixi_p01"], "water_1"))
	if not ok("首次水建 qixi dyke 原始倒序 plot_ids 规范化成功", rb1): _finish(); return
	var bf1: Dictionary = rb1["fact"]
	ck("首次水建返回 waterwork_build/非幂等、asset_id=ww_qin_qixi_dyke_0001、benefit 升序去重", str(rb1.get("kind", "")) == "waterwork_build" and bool(rb1.get("idempotent", true)) == false and str(bf1["asset_id"]) == "ww_qin_qixi_dyke_0001" and bf1["benefit_plot_ids"] == ["qin_qixi_p01", "qin_qixi_p02"])
	ck("首次水建成本/预算/新资产初值正确：1800工日/1700粮/预算6000→4300/condition80/silt0", int(bf1["labor_days_spent"]) == 1800 and int(bf1["grain_he_spent"]) == 1700 and int(bf1["budget_before_he"]) == 6000 and int(bf1["budget_after_he"]) == 4300 and int(bf1["condition_after"]) == 80 and int(bf1["silt_bp_after"]) == 0 and int(bf1["after_old_fact_id"]) == oldn0 + 2)
	var a1: Dictionary = s._water._state["assets"]["ww_qin_qixi_dyke_0001"]
	ck("新资产落 state：condition80/silt0/未决口/无欠账/built_ym=-9240/last_service_year=-771、无等级", int(a1["condition"]) == 80 and int(a1["silt_bp"]) == 0 and bool(a1["breached"]) == false and int(a1["debt_labor_days"]) == 0 and int(a1["debt_grain_he"]) == 0 and int(a1["built_ym"]) == -9240 and int(a1["last_service_year"]) == -771 and not a1.has("level"))
	var lf1: Dictionary = ofact_id(s, int(bf1["labor_fact_id"]))
	var wf1: Dictionary = ofact_id(s, int(bf1["grain_withdraw_fact_id"]))
	ck("水建旧账配对：labor_allocation(use water_construction,1800) + withdrawal(general/engineering,1700)", s._core._ledger.size() == oldn0 + 2 and str(lf1.get("kind", "")) == "labor_allocation" and str(lf1.get("use", "")) == "water_construction" and int(lf1.get("days_allocated", -1)) == 1800 and int(lf1.get("request_id", -1)) == int(bf1["labor_request_id"]) and str(wf1.get("kind", "")) == "withdrawal" and str(wf1.get("account", "")) == "general" and str(wf1.get("reason", "")) == "engineering" and int(wf1.get("qty_he", -1)) == 1700)
	ck("初次水建后水账1条、next_fact_id=2、idempotency bld:water_1 指向 fact_id=1", s._water._ledger.size() == 1 and int(s._water._next_fact_id) == 2 and s._water._state["idempotency"].has("bld:water_1") and int(s._water._state["idempotency"]["bld:water_1"]["fact_id"]) == int(bf1["fact_id"]))
	var g1: String = canon(s)
	var rb1b: Dictionary = s.waterworks_request(build_base("qin_qixi", "dyke", ["qin_qixi_p01", "qin_qixi_p02"], "water_1"))
	ck("同 key 同 payload（显式 strict=false+升序）幂等回旧结果，快照逐字不变", bool(rb1b.get("ok", false)) and bool(rb1b.get("idempotent", false)) and int(rb1b.get("fact_id", -1)) == int(bf1["fact_id"]) and str(rb1b.get("result_digest", "")) == str(rb1.get("result_digest", "")) and canon(s) == g1)
	ck("同 key 不同 payload（kind 变化）拒 WATERWORKS_IDEMPOTENCY_CONFLICT，快照不变", exact_err(s.waterworks_request(build_base("qin_qixi", "well", ["qin_qixi_p01"], "water_1")), "WATERWORKS_IDEMPOTENCY_CONFLICT") and canon(s) == g1)
	var c1: Dictionary = s.clone()
	ck("首次水建后 clone/from_snapshot_waterworks 成功且规范文本逐字相等", bool(c1.get("ok", false)) and canon(c1["session"]) == g1, str(c1.get("error", "")))
	var c1d: Dictionary = EconomySession.from_snapshot_waterworks(s.snapshot(), reg, tables)
	ck("首次水建后 from_snapshot_waterworks 直接恢复成功", bool(c1d.get("ok", false)) and canon(c1d["session"]) == g1, str(c1d.get("error", "")))

	if not ok("第二次水建 qixi dyke（key water_2）", s.waterworks_request(build_base("qin_qixi", "dyke", ["qin_qixi_p01"], "water_2"))): _finish(); return
	if not ok("第三次水建 qixi dyke（key water_3）", s.waterworks_request(build_base("qin_qixi", "dyke", ["qin_qixi_p02"], "water_3"))): _finish(); return
	ck("三座新 dyke 后 qixi 资产=4、预算已用5100、next_build_seq=4", s._water._assets_of("qin_qixi").size() == 4 and int(s._water._state["engineering_budget_spent_he"]["qin_qixi"]["-770"]) == 5100 and int(s._water._state["next_build_seq"]) == 4)
	var g2: String = canon(s)
	var rs0: Dictionary = s.waterworks_request({"kind": "waterwork_build", "region_id": "qin_qixi", "waterwork_kind": "dyke", "plot_ids": ["qin_qixi_p01"], "strict": true, "client_key": "water_strict"})
	ck("strict=true 预算余900不足dyke1700 拒 WATERWORKS_BUILD_INSUFFICIENT，不落缺口语义且快照不变", exact_err(rs0, "WATERWORKS_BUILD_INSUFFICIENT") and canon(s) == g2)
	ck("strict=true 拒后不占用 key（water_strict 未入索引）", not s._water._state["idempotency"].has("bld:water_strict"))
	var oldn1: int = s._core._ledger.size()
	var rs: Dictionary = s.waterworks_request(build_base("qin_qixi", "dyke", ["qin_qixi_p01"], "water_short"))
	if not ok("strict 缺省/ false 预算不足合法 shortfall 成功", rs): _finish(); return
	var sf: Dictionary = rs["fact"]
	ck("shortfall 记 kind=waterwork_build_shortfall/strict=false/原因GRAIN_OR_BUDGET_SHORTFALL/预算余900", str(rs.get("kind", "")) == "waterwork_build_shortfall" and bool(sf["strict"]) == false and (sf["reason_codes"] as Array).has("GRAIN_OR_BUDGET_SHORTFALL") and int(sf["budget_remaining_he"]) == 900 and int(sf["labor_days_required"]) == 1800 and int(sf["grain_he_required"]) == 1700)
	ck("shortfall 不建资产/不写旧账/不占预算：资产仍4、旧账不变、预算5100、水账+1", s._water._assets_of("qin_qixi").size() == 4 and s._core._ledger.size() == oldn1 and int(s._water._state["engineering_budget_spent_he"]["qin_qixi"]["-770"]) == 5100 and s._water._ledger.size() == 4 and sf["after_old_fact_id"] == oldn1)
	var gs: String = canon(s)
	var rs2: Dictionary = s.waterworks_request(build_base("qin_qixi", "dyke", ["qin_qixi_p01"], "water_short"))
	ck("shortfall 同 key 同 payload 幂等回旧 shortfall，快照不变", bool(rs2.get("ok", false)) and bool(rs2.get("idempotent", false)) and int(rs2.get("fact_id", -1)) == int(sf["fact_id"]) and str(rs2.get("result_digest", "")) == str(rs.get("result_digest", "")) and canon(s) == gs)
	ck("shortfall key 不同 payload 冲突拒 WATERWORKS_IDEMPOTENCY_CONFLICT", exact_err(s.waterworks_request(build_base("qin_qixi", "well", ["qin_qixi_p01"], "water_short")), "WATERWORKS_IDEMPOTENCY_CONFLICT") and canon(s) == gs)
	var cs: Dictionary = s.clone()
	ck("shortfall 后 clone 成功且规范文本逐字相等", bool(cs.get("ok", false)) and canon(cs["session"]) == gs, str(cs.get("error", "")))
	if not ok("运行 360 日跨年到 -769-01-01（预算按年恢复）", s.run_days(360)): _finish(); return
	var ck2: Dictionary = s.clock_snapshot()
	ck("跨年后时钟 -769-01-01、qixi -770 已用预算6000（三堤+渠岁修用尽余900）、-769 剩余6000", int(ck2["year"]) == -769 and int(ck2["month"]) == 1 and int(ck2["day"]) == 1 and int(s._water._state["engineering_budget_spent_he"]["qin_qixi"]["-770"]) == 6000 and int(s._water._budget_remaining("qin_qixi", -769)) == 6000)
	ck("跨年后预算恢复但 general 已耗竭：同 key 同 payload 仍回旧 shortfall，不因预算恢复而偷建成", bool(s.waterworks_request(build_base("qin_qixi", "dyke", ["qin_qixi_p01"], "water_short")).get("idempotent", false)) == true and s._water._assets_of("qin_qixi").size() == 4 and int(s._water.waterworks_grain_balance("qin_qixi").get("general_available_he", -1)) == 0)
	var sr: RefCounted = s.clone()["session"]
	sr._core.ensure_labor_month(-769, 1)
	var rr: Dictionary = sr._core.apply_transaction({"kind": "store", "region_id": "qin_qixi", "account": "general", "crop_id": "wheat", "qty_he": 5000, "reason": "external_store"}, -769, 1, 1)
	ck("受控恢复资源夹具：旧域直接入库 general 5000 成功（不用于快照正例）", bool(rr.get("ok", false)), str(rr.get("error", "")))
	ck("资源恢复后同 key 同 payload 仍回旧 shortfall，不偷建成", bool(sr.waterworks_request(build_base("qin_qixi", "dyke", ["qin_qixi_p01"], "water_short")).get("idempotent", false)) == true and sr._water._assets_of("qin_qixi").size() == 4)
	var rnew: Dictionary = sr.waterworks_request(build_base("qin_qixi", "well", ["qin_qixi_p01"], "water_new"))
	ck("资源恢复后新 key 才建成 well，asset_id 序号接续 0004、预算 -769 用500", bool(rnew.get("ok", false)) and str(rnew.get("kind", "")) == "waterwork_build" and str(rnew["fact"]["asset_id"]) == "ww_qin_qixi_well_0004" and sr._water._assets_of("qin_qixi").size() == 5 and int(sr._water._state["engineering_budget_spent_he"]["qin_qixi"]["-769"]) == 500, str(rnew.get("error", "")))
	var gfin: String = canon(s)
	var cfin: Dictionary = s.clone()
	ck("360日+跨年服务+shortfall+恢复新建后 clone 成功且逐字相等", bool(cfin.get("ok", false)) and canon(cfin["session"]) == gfin, str(cfin.get("error", "")))

	# ---------- C. 岁修：自动阶段/满额/幂等/窗口 ----------
	var sv0: RefCounted = newv()["session"]
	var gsv0: String = canon(sv0)
	ck("非窗口（-770-01-01）手调 service 拒 WATERWORKS_SERVICE_OUT_OF_WINDOW 且快照不变", exact_err(sv0.waterworks_request({"kind": "waterwork_service", "region_id": "qin_qixi", "year": -770}), "WATERWORKS_SERVICE_OUT_OF_WINDOW") and canon(sv0) == gsv0)
	var sv: RefCounted = newv()["session"]
	if not ok("公开 run_days(30) 到 -770-02-01 自动触发岁修", sv.run_days(30)): _finish(); return
	var ckv: Dictionary = sv.clock_snapshot()
	ck("岁修触发时钟 -770-02-01", int(ckv["year"]) == -770 and int(ckv["month"]) == 2 and int(ckv["day"]) == 1)
	ck("满工满粮岁修每地区1批：总2条 waterwork_service，service_key 为 svc:rid:-770", wfacts(sv, "waterwork_service").size() == 2 and sv._water._state["service_done"]["qin_qixi"].has("-770") and sv._water._state["service_done"]["qin_weibei"].has("-770") and sv._water._state["idempotency"].has("svc:qin_qixi:-770") and sv._water._state["idempotency"].has("svc:qin_weibei:-770"))
	var fqq: Dictionary = wfact_region_year(sv, "qin_qixi", -770)
	ck("qixi 岁修数值：cond98/silt0/recovery12/desilt1200/无short/无债务/无决口", int(fqq.get("labor_required_days", -1)) == 280 and int(fqq.get("labor_allocated_days", -1)) == 280 and int(fqq.get("labor_shortfall_days", -1)) == 0 and int(fqq.get("grain_required_he", -1)) == 260 and int(fqq.get("grain_allocated_he", -1)) == 260 and int(fqq.get("grain_shortfall_he", -1)) == 0 and int(fqq.get("condition_after", -1)) == 98 and int(fqq.get("silt_bp_after", -1)) == 0 and int(fqq.get("debt_labor_after", -1)) == 0 and int(fqq.get("debt_grain_after", -1)) == 0 and bool(fqq.get("breach_triggered", true)) == false and bool(fqq.get("breached_after", true)) == false, str(fqq))
	var fwq: Dictionary = wfact_region_year(sv, "qin_weibei", -770)
	ck("weibei 岁修数值：cond78→88、silt400→0、需求110/80满额、无债务/决口", int(fwq.get("labor_required_days", -1)) == 110 and int(fwq.get("labor_allocated_days", -1)) == 110 and int(fwq.get("grain_required_he", -1)) == 80 and int(fwq.get("grain_allocated_he", -1)) == 80 and int(fwq.get("condition_after", -1)) == 88 and int(fwq.get("silt_bp_after", -1)) == 0 and bool(fwq.get("breach_triggered", true)) == false, str(fwq))
	var sv_lab: Dictionary = ofact_id(sv, int(fqq.get("labor_fact_id", 0)))
	var sv_grain: Dictionary = ofact_id(sv, int(fqq.get("grain_withdraw_fact_id", 0)))
	ck("岁修绑定真实旧账：labor_allocation use=water_corvee + withdrawal general/engineering", str(sv_lab.get("kind", "")) == "labor_allocation" and str(sv_lab.get("use", "")) == "water_corvee" and int(sv_lab.get("days_allocated", -1)) == 280 and str(sv_grain.get("kind", "")) == "withdrawal" and str(sv_grain.get("account", "")) == "general" and str(sv_grain.get("reason", "")) == "engineering" and int(sv_grain.get("qty_he", -1)) == 260)
	var bq_after: Dictionary = sv.water_benefit_for_plot("qin_qixi_p01", -770, 2)
	ck("岁修后本月受益按新 condition/silt 更新：qixi 23/5/196", int(bq_after["irrigation_points"]) == 23 and int(bq_after["drainage_points"]) == 5 and int(bq_after["drought_buffer_bp"]) == 196, str(bq_after))
	var bw_after: Dictionary = sv.water_benefit_for_plot("qin_weibei_p01", -770, 2)
	ck("岁修后 weibei well 受益 10/264", int(bw_after["irrigation_points"]) == 10 and int(bw_after["drought_buffer_bp"]) == 264, str(bw_after))
	var gsv_a: String = canon(sv)
	var idem_a: Dictionary = sv.waterworks_request({"kind": "waterwork_service", "region_id": "qin_qixi", "year": -770})
	ck("已结岁修重复手调幂等：ok/idempotent=true/fact_id同批最小、facts同批、快照逐字不变（不重抽/不重复发事实）", bool(idem_a.get("ok", false)) and bool(idem_a.get("idempotent", false)) and int(idem_a.get("fact_id", -1)) == int(fqq["fact_id"]) and (idem_a.get("facts", []) as Array).size() == 1 and canon(sv) == gsv_a and wfacts(sv, "waterwork_service").size() == 2)
	var idem_b: Dictionary = sv.waterworks_request({"kind": "waterwork_service", "region_id": "qin_weibei", "year": -770})
	ck("已结岁修逆序手调 weibei 幂等且不改事实/顺序/快照", bool(idem_b.get("ok", false)) and bool(idem_b.get("idempotent", false)) and canon(sv) == gsv_a and wfacts(sv, "waterwork_service").size() == 2)
	ck("岁修错年请求拒 WATERWORKS_SERVICE_OUT_OF_WINDOW", exact_err(sv.waterworks_request({"kind": "waterwork_service", "region_id": "qin_qixi", "year": -771}), "WATERWORKS_SERVICE_OUT_OF_WINDOW") and canon(sv) == gsv_a)
	if not ok("再运行360日到 -769-02-01，第二年岁修自动触发", sv.run_days(360)): _finish(); return
	var csv: Dictionary = sv.clock_snapshot()
	ck("第二年岁修时钟 -769-02-01、服务事实共4条（两年各2地区）", int(csv["year"]) == -769 and int(csv["month"]) == 2 and int(csv["day"]) == 1 and wfacts(sv, "waterwork_service").size() == 4)
	var sq2: Dictionary = wfact_region_year(sv, "qin_qixi", -769)
	var sw2: Dictionary = wfact_region_year(sv, "qin_weibei", -769)
	ck("第二年岁修因 general 耗竭合法粮短缺：qixi 需粮260得0缺260、工280足额、cond98→90/silt900", int(sq2.get("grain_required_he", -1)) == 260 and int(sq2.get("grain_allocated_he", -1)) == 0 and int(sq2.get("grain_shortfall_he", -1)) == 260 and int(sq2.get("labor_allocated_days", -1)) == 280 and int(sq2.get("condition_after", -1)) == 90 and int(sq2.get("silt_bp_after", -1)) == 900, str(sq2))
	ck("第二年岁修 weibei：需粮80得0缺80、工110足额、cond88→80/silt900", int(sw2.get("grain_required_he", -1)) == 80 and int(sw2.get("grain_allocated_he", -1)) == 0 and int(sw2.get("grain_shortfall_he", -1)) == 80 and int(sw2.get("labor_allocated_days", -1)) == 110 and int(sw2.get("condition_after", -1)) == 80 and int(sw2.get("silt_bp_after", -1)) == 900, str(sw2))
	var bq2: Dictionary = sv.water_benefit_for_plot("qin_qixi_p01", -769, 2)
	var bw2: Dictionary = sv.water_benefit_for_plot("qin_weibei_p01", -769, 2)
	ck("两年岁修后标量受益随合法短缺衰减：qixi 19/4/163、weibei 8/218", int(bq2["irrigation_points"]) == 19 and int(bq2["drainage_points"]) == 4 and int(bq2["drought_buffer_bp"]) == 163 and int(bw2["irrigation_points"]) == 8 and int(bw2["drought_buffer_bp"]) == 218, str(bq2) + "/" + str(bw2))
	var csv_s: String = canon(sv)
	var csv_c: Dictionary = sv.clone()
	ck("两年自动岁修+月结历史 clone 成功且规范文本逐字相等（不重复抽/不重复发事实）", bool(csv_c.get("ok", false)) and canon(csv_c["session"]) == csv_s, str(csv_c.get("error", "")))

	# ---------- D. 岁修 shortage 受控规则夹具（期初直接设定资产欠账/状态，公开 run_days 自动触发，不用于快照正例） ----------
	var sc: RefCounted = newv()["session"]
	sc._water._state["assets"]["ww_qin_qixi_canal"]["condition"] = 50
	sc._water._state["assets"]["ww_qin_qixi_canal"]["silt_bp"] = 1000
	sc._water._state["assets"]["ww_qin_qixi_canal"]["debt_labor_days"] = 50000
	sc._water._state["assets"]["ww_qin_qixi_canal"]["debt_grain_he"] = 10000
	sc._water._state["assets"]["ww_qin_weibei_well"]["condition"] = 50
	sc._water._state["assets"]["ww_qin_weibei_well"]["silt_bp"] = 1000
	sc._water._state["assets"]["ww_qin_weibei_well"]["debt_labor_days"] = 40000
	sc._water._state["assets"]["ww_qin_weibei_well"]["debt_grain_he"] = 10000
	if not ok("短缺夹具：公开 run_days(30) 到 -770-02-01 自动触发首次岁修（受控债务）", sc.run_days(30)): _finish(); return
	var sq: Dictionary = wfact_region_year(sc, "qin_qixi", -770)
	var swq: Dictionary = wfact_region_year(sc, "qin_weibei", -770)
	ck("qixi 岁修欠账短缺：需工50280 得45662 缺4618；需粮10260 得6000 缺4260", int(sq.get("labor_required_days", -1)) == 50280 and int(sq.get("labor_allocated_days", -1)) == 45662 and int(sq.get("labor_shortfall_days", -1)) == 4618 and int(sq.get("grain_required_he", -1)) == 10260 and int(sq.get("grain_allocated_he", -1)) == 6000 and int(sq.get("grain_shortfall_he", -1)) == 4260, str(sq))
	ck("qixi 短缺仍更新状态且不虚报完成：cond50→54、silt1000→672、debt_labor=4618/debt_grain=4260、未决口", int(sq.get("condition_after", -1)) == 54 and int(sq.get("silt_bp_after", -1)) == 672 and int(sq.get("debt_labor_after", -1)) == 4618 and int(sq.get("debt_grain_after", -1)) == 4260 and bool(sq.get("breach_triggered", true)) == false and bool(sq.get("breached_after", true)) == false, str(sq))
	ck("weibei 岁修欠账短缺：需工40110 得35994 缺4116；需粮10080 得6000 缺4080", int(swq.get("labor_required_days", -1)) == 40110 and int(swq.get("labor_allocated_days", -1)) == 35994 and int(swq.get("labor_shortfall_days", -1)) == 4116 and int(swq.get("grain_required_he", -1)) == 10080 and int(swq.get("grain_allocated_he", -1)) == 6000 and int(swq.get("grain_shortfall_he", -1)) == 4080, str(swq))
	ck("weibei 短缺状态：cond50→52、silt1000→364、debt_labor=4116/debt_grain=4080", int(swq.get("condition_after", -1)) == 52 and int(swq.get("silt_bp_after", -1)) == 364 and int(swq.get("debt_labor_after", -1)) == 4116 and int(swq.get("debt_grain_after", -1)) == 4080, str(swq))
	ck("短缺岁修不超预算：qixi/weibei -770 已用均6000；旧 withdraw facts 为 engineering 6000", int(sc._water._state["engineering_budget_spent_he"]["qin_qixi"]["-770"]) == 6000 and int(sc._water._state["engineering_budget_spent_he"]["qin_weibei"]["-770"]) == 6000 and int(ofact_id(sc, int(sq.get("grain_withdraw_fact_id", 0))).get("qty_he", -1)) == 6000 and str(ofact_id(sc, int(sq.get("grain_withdraw_fact_id", 0))).get("reason", "")) == "engineering")
	ck("短缺岁修旧 labor_allocation 按所得发：qixi 45662/weibei 35994", int(ofact_id(sc, int(sq.get("labor_fact_id", 0))).get("days_allocated", -1)) == 45662 and int(ofact_id(sc, int(swq.get("labor_fact_id", 0))).get("days_allocated", -1)) == 35994)

	# ---------- E. 决口阈值与足额修复（两个受控期初夹具，公开 run_days 首次岁修自动触发） ----------
	var br: RefCounted = newv()["session"]
	if not ok("决口夹具：先建 qixi dyke（key breach_dyke）", br.waterworks_request(build_base("qin_qixi", "dyke", ["qin_qixi_p01"], "breach_dyke"))): _finish(); return
	var bid: String = "ww_qin_qixi_dyke_0001"
	br._water._state["assets"][bid]["condition"] = 18
	br._water._state["assets"][bid]["silt_bp"] = 0
	br._water._state["assets"][bid]["debt_labor_days"] = 50000
	br._water._state["assets"][bid]["debt_grain_he"] = 0
	if not ok("决口夹具：公开 run_days(30) 触发 -770 首次岁修（受控欠工）", br.run_days(30)): _finish(); return
	var bdy: Dictionary = {}
	for f in wfacts(br, "waterwork_service"):
		if str(f["asset_id"]) == bid and int(f["year"]) == -770: bdy = f; break
	ck("dyke condition18+欠工短缺→岁修后 cond28<30 触发决口（breach_triggered/breached_after=true）", not bdy.is_empty() and int(bdy.get("condition_before", -1)) == 18 and int(bdy.get("condition_after", -1)) == 28 and bool(bdy.get("breach_triggered", false)) == true and bool(bdy.get("breached_before", true)) == false and bool(bdy.get("breached_after", false)) == true and int(bdy.get("labor_shortfall_days", 0)) == 4958 and int(bdy.get("grain_shortfall_he", -1)) == 0, str(bdy))
	var bq_breach: Dictionary = br.water_benefit_for_plot("qin_qixi_p01", -770, 2)
	ck("决口 dyke 受益贡献归零，同月 canal 已 cond98 贡献 23/5/196", int(bq_breach.get("dyke_protection_bp", -1)) == 0 and int(bq_breach.get("waterlog_drain_bp", -1)) == 0 and int(bq_breach.get("drainage_points", -1)) == 5 and int(bq_breach.get("irrigation_points", -1)) == 23, str(bq_breach))
	var br2: RefCounted = newv()["session"]
	if not ok("修复夹具：先建 qixi dyke（key breach_repair）", br2.waterworks_request(build_base("qin_qixi", "dyke", ["qin_qixi_p01"], "breach_repair"))): _finish(); return
	br2._water._state["assets"][bid]["breached"] = true
	br2._water._state["assets"][bid]["condition"] = 18
	br2._water._state["assets"][bid]["silt_bp"] = 0
	br2._water._state["assets"]["ww_qin_qixi_canal"]["condition"] = 100
	br2._water._state["assets"]["ww_qin_qixi_canal"]["silt_bp"] = 0
	if not ok("修复夹具：公开 run_days(30) 触发 -770 首次岁修（足额工粮）", br2.run_days(30)): _finish(); return
	var bdy2: Dictionary = {}
	for f in wfacts(br2, "waterwork_service"):
		if str(f["asset_id"]) == bid and int(f["year"]) == -770: bdy2 = f; break
	ck("足额修复：breached_before true→breached_after false、breach_triggered=false、cond=max(30,60)=60、债务清0", not bdy2.is_empty() and bool(bdy2.get("breached_before", false)) == true and bool(bdy2.get("breached_after", true)) == false and bool(bdy2.get("breach_triggered", true)) == false and int(bdy2.get("condition_after", -1)) == 60 and int(bdy2.get("labor_shortfall_days", -1)) == 0 and int(bdy2.get("grain_shortfall_he", -1)) == 0 and int(bdy2.get("debt_labor_after", -1)) == 0, str(bdy2))
	var bq_repair: Dictionary = br2.water_benefit_for_plot("qin_qixi_p01", -770, 2)
	ck("修复后 dyke 按 cond60 恢复部分受益：drainage=16/waterlog=390/dyke_protection=480（canal仍24/6/200）", int(bq_repair.get("irrigation_points", -1)) == 24 and int(bq_repair.get("drought_buffer_bp", -1)) == 200 and int(bq_repair.get("drainage_points", -1)) == 16 and int(bq_repair.get("waterlog_drain_bp", -1)) == 390 and int(bq_repair.get("dyke_protection_bp", -1)) == 480, str(bq_repair))

	# ---------- F. 混合真实历史 + clone/续跑 + 完整重演 ----------
	var mx: RefCounted = newv()["session"]
	if not ok("混合历史：手工 farm_core 配工 qin_qixi_p01", mx.economy_request({"kind": "labor_allocate", "region_id": "qin_qixi", "demands": [{"demander": "independent_review", "use": "farm_core", "priority": 1, "days_needed": 10, "plot_id": "qin_qixi_p01"}]})): _finish(); return
	if not ok("混合历史：transfer_people qin_qixi→qin_weibei farmers age20 male qty1", mx.economy_request({"kind": "transfer_people", "from_region": "qin_qixi", "to_region": "qin_weibei", "class_id": "farmers", "age_bucket": 20, "qty": 1, "sex": "male", "reason": "mixed_history"})): _finish(); return
	if not ok("混合历史：hidden_attachment qin_qixi crafts age20 male qty1 attach", mx.economy_request({"kind": "hidden_attachment", "region_id": "qin_qixi", "class_id": "crafts", "age_bucket": 20, "qty": 1, "sex": "male", "direction": "attach", "reason": "mixed_history"})): _finish(); return
	if not ok("混合历史：set_livestock qin_qixi pig=40", mx.set_livestock("qin_qixi", "pig", 40)): _finish(); return
	if not ok("混合历史：run_days(11) 到 -770-01-12", mx.run_days(11)): _finish(); return
	if not ok("混合历史：qin_qixi_p02 追肥 fertilize_apply", mx.economy_request({"kind": "labor_allocate", "region_id": "qin_qixi", "demands": [{"demander": "field:fertilize_apply", "use": "farm_fertility", "priority": 4, "days_needed": 2, "plot_id": "qin_qixi_p02", "operation": "fertilize_apply", "area_mu": 140, "crop_id": "wheat"}]})): _finish(); return
	if not ok("混合历史：qin_qixi_p02 防虫 protect_pest", mx.economy_request({"kind": "labor_allocate", "region_id": "qin_qixi", "demands": [{"demander": "field:protect_pest", "use": "farm_core", "priority": 3, "days_needed": 1, "plot_id": "qin_qixi_p02", "operation": "protect_pest", "area_mu": 140, "crop_id": "wheat"}]})): _finish(); return
	if not ok("混合历史：qin_qixi_p01 set_fallow", mx.economy_request({"kind": "set_fallow", "region_id": "qin_qixi", "plot_id": "qin_qixi_p01"})): _finish(); return
	var rmw: Dictionary = mx.waterworks_request(build_base("qin_qixi", "well", ["qin_qixi_p02", "qin_qixi_p01"], "mixed_well_1"))
	if not ok("混合历史：反序 plot_ids 建井 waterwork_build（key mixed_well_1）", rmw): _finish(); return
	ck("混合历史前段：水建1/旧管理2/调人1/隐藏1/休耕1/v6调头1，水井受益地块规范化", wfacts(mx, "waterwork_build").size() == 1 and rmw["fact"]["benefit_plot_ids"] == ["qin_qixi_p01", "qin_qixi_p02"] and ofacts(mx, "management_operation").size() == 2 and ofacts(mx, "transfer").size() == 1 and ofacts(mx, "hidden").size() == 1 and ofacts(mx, "fallow_start").size() == 1 and vfacts(mx, "livestock_adjust").size() == 1)
	var cm_mid: Dictionary = mx.clone()
	ck("混合历史中段（水建/田管/调人/隐藏/休耕后）clone 成功且规范文本逐字相等", bool(cm_mid.get("ok", false)) and canon(cm_mid["session"]) == canon(mx), str(cm_mid.get("error", "")))
	if not bool(cm_mid.get("ok", false)): _finish(); return
	if not ok("混合历史：run_days(118) 到 -770-05-10（含首年岁修 Feb1）", mx.run_days(118)): _finish(); return
	if not ok("混合历史：普通 harvest qin_qixi_p02", mx.economy_request({"kind": "harvest", "region_id": "qin_qixi", "plot_id": "qin_qixi_p02"})): _finish(); return
	ck("混合历史首 harvest 后旧 harvest_yield=1、v6 cattle_bonus=1、POSTED", ofacts(mx, "harvest_yield").size() == 1 and vfacts(mx, "cattle_bonus_harvest").size() == 1 and str(ofacts(mx, "harvest_yield")[0]["inventory_posting_status"]) == "POSTED_W3_04_GRANARY")
	if not ok("混合历史：run_days(111) 到 -770-09-01", mx.run_days(111)): _finish(); return
	if not ok("混合历史：公开 sow wheat qin_qixi_p01 area_mu=1", mx.economy_request({"kind": "sow", "region_id": "qin_qixi", "plot_id": "qin_qixi_p01", "crop_id": "wheat", "area_mu": 1})): _finish(); return
	if not ok("混合历史：run_days(240) 跨岁末与次年岁修到 -769-05-01", mx.run_days(240)): _finish(); return
	if not ok("混合历史：播种后普通 harvest qin_qixi_p01", mx.economy_request({"kind": "harvest", "region_id": "qin_qixi", "plot_id": "qin_qixi_p01"})): _finish(); return
	var mck: Dictionary = mx.clock_snapshot()
	ck("混合历史终态时钟 -769-05-01、旧 sow=1/harvest_yield=2/cattle_bonus=2、v6 月结各32", int(mck["year"]) == -769 and int(mck["month"]) == 5 and int(mck["day"]) == 1 and ofacts(mx, "sow").size() == 1 and ofacts(mx, "harvest_yield").size() == 2 and ofacts(mx, "management_operation").size() == 2 and vfacts(mx, "cattle_bonus_harvest").size() == 2 and vfacts(mx, "livestock_month").size() == 32 and vfacts(mx, "diet_month").size() == 32)
	ck("混合历史水利终态：水建1条、服务6条（两地区两年+新井）、水账7条、next_fact_id=8、无shortfall", wfacts(mx, "waterwork_build").size() == 1 and wfacts(mx, "waterwork_service").size() == 6 and wfacts(mx, "waterwork_build_shortfall").size() == 0 and mx._water._ledger.size() == 7 and int(mx._water._next_fact_id) == 8 and mx._water._state["service_done"]["qin_qixi"].has("-770") and mx._water._state["service_done"]["qin_qixi"].has("-769") and mx._water._state["service_done"]["qin_weibei"].has("-770") and mx._water._state["service_done"]["qin_weibei"].has("-769"))
	var mx_before: String = canon(mx)
	var cm_fin: Dictionary = mx.clone()
	ck("混合历史最终快照 clone 恢复成功且规范文本逐字相等", bool(cm_fin.get("ok", false)) and canon(cm_fin["session"]) == mx_before, str(cm_fin.get("error", "")))
	if not bool(cm_fin.get("ok", false)): _finish(); return
	var cf_direct: Dictionary = EconomySession.from_snapshot_waterworks(mx.snapshot(), reg, tables)
	ck("混合历史最终快照 from_snapshot_waterworks 直接恢复成功且逐字相等", bool(cf_direct.get("ok", false)) and canon(cf_direct["session"]) == mx_before, str(cf_direct.get("error", "")))
	var sxn: Dictionary = mx.snapshot(); var fsn: Dictionary = cm_fin["session"].snapshot()
	ck("混合历史 clone 的 rules/双账/v6 state/RNG/water state/两 tables_hash 逐字一致", EconomyLoader.canonical_text(sxn["rules"]) == EconomyLoader.canonical_text(fsn["rules"]) and EconomyLoader.canonical_text(sxn["economy"]["ledger"]) == EconomyLoader.canonical_text(fsn["economy"]["ledger"]) and EconomyLoader.canonical_text(sxn["w3_extra"]["v6"]["ledger"]) == EconomyLoader.canonical_text(fsn["w3_extra"]["v6"]["ledger"]) and EconomyLoader.canonical_text(sxn["w3_extra"]["v6"]["state"]) == EconomyLoader.canonical_text(fsn["w3_extra"]["v6"]["state"]) and EconomyLoader.canonical_text(sxn["w3_extra"]["v6"]["rng"]) == EconomyLoader.canonical_text(fsn["w3_extra"]["v6"]["rng"]) and EconomyLoader.canonical_text(sxn["w3_extra"]["waterworks_v1"]["state"]) == EconomyLoader.canonical_text(fsn["w3_extra"]["waterworks_v1"]["state"]) and EconomyLoader.canonical_text(sxn["w3_extra"]["waterworks_v1"]["ledger"]) == EconomyLoader.canonical_text(fsn["w3_extra"]["waterworks_v1"]["ledger"]) and str(sxn["w3_extra"]["waterworks_v1"]["tables_hash"]) == str(fsn["w3_extra"]["waterworks_v1"]["tables_hash"]) and str(sxn["w3_extra"]["v6"]["tables_hash"]) == str(fsn["w3_extra"]["v6"]["tables_hash"]))
	var rmx_o: Dictionary = mx.run_days(30)
	var rmx_c: Dictionary = cm_fin["session"].run_days(30)
	ck("混合历史 clone 续跑30日与不中断逐字一致（时钟/全快照/两账/RNG/水账）", bool(rmx_o.get("ok", false)) and bool(rmx_c.get("ok", false)) and canon(mx) == canon(cm_fin["session"]) and EconomyLoader.canonical_text(mx.snapshot()["w3_extra"]["v6"]["rng"]) == EconomyLoader.canonical_text(cm_fin["session"].snapshot()["w3_extra"]["v6"]["rng"]) and EconomyLoader.canonical_text(mx.snapshot()["w3_extra"]["waterworks_v1"]["ledger"]) == EconomyLoader.canonical_text(cm_fin["session"].snapshot()["w3_extra"]["waterworks_v1"]["ledger"]), str(rmx_o.get("error", "")) + "/" + str(rmx_c.get("error", "")))

	# ---------- G. 版本互拒/迁移资格（不伪实现） ----------
	var sp: Dictionary = mx.snapshot().duplicate(true)
	var s6: RefCounted = EconomySession.create_v6(42, clock, reg, "QIN", tables_v6)["session"]
	var r6_reject: Dictionary = EconomySession.from_snapshot_waterworks(s6.snapshot(), reg, tables)
	ck("from_snapshot_waterworks 拒纯 v6 快照 SNAPSHOT_VERSION_MISMATCH", exact_err(r6_reject, "SNAPSHOT_VERSION_MISMATCH"), str(r6_reject.get("error", "")))
	var rv6_reject: Dictionary = EconomySession.from_snapshot_v6(sp, reg, tables_v6)
	ck("冻结 from_snapshot_v6 拒纯 v7 快照 SNAPSHOT_VERSION_MISMATCH", exact_err(rv6_reject, "SNAPSHOT_VERSION_MISMATCH"), str(rv6_reject.get("error", "")))
	var l4: Dictionary = EconomyLoader.load_tables_v4()
	var t4: Dictionary = l4["tables"]
	var s4res: Dictionary = EconomySession.create_v4(42, clock, reg, "QIN", t4)
	ck("create_v4 初始会话可用（用于版本互拒资格验证）", bool(s4res.get("ok", false)), str(s4res.get("error", "")))
	var r4_reject: Dictionary = EconomySession.from_snapshot_waterworks(s4res["session"].snapshot(), reg, tables)
	ck("from_snapshot_waterworks 拒 v4 快照 SNAPSHOT_VERSION_MISMATCH", exact_err(r4_reject, "SNAPSHOT_VERSION_MISMATCH"), str(r4_reject.get("error", "")))
	var rfut: Dictionary = mx.snapshot().duplicate(true); rfut["w3_schema_version"] = 8
	ck("未来 v8 快照直拒，不伪迁移 SNAPSHOT_VERSION_MISMATCH", exact_err(EconomySession.from_snapshot_waterworks(rfut, reg, tables), "SNAPSHOT_VERSION_MISMATCH"))
	ck("migrate_v4_to_v6 拒 v7 快照", exact_err(EconomySession.migrate_snapshot_v4_to_v6(mx.snapshot(), reg, tables_v6), "SNAPSHOT_VERSION_MISMATCH"))
	ck("migrate_v6_to_v7 拒 v7 快照（不重复迁移）", exact_err(EconomySession.migrate_snapshot_v6_to_v7(mx.snapshot(), reg, tables), "SNAPSHOT_VERSION_MISMATCH"))
	var s6_early: RefCounted = EconomySession.create_v6(42, clock, reg, "QIN", tables_v6)["session"]
	if not ok("迁移正例：纯 v6 运行10日到 -770-01-11（早于首个岁修阶段）", s6_early.run_days(10)): _finish(); return
	var v6src: Dictionary = s6_early.snapshot().duplicate(true)
	var mig: Dictionary = EconomySession.migrate_snapshot_v6_to_v7(v6src, reg, tables)
	if not ok("v6 纯合法历史（窗口前）migrate_snapshot_v6_to_v7 成功", mig): _finish(); return
	var mig_s: RefCounted = mig["session"]; var mig_snap: Dictionary = mig_s.snapshot()
	ck("迁移后版本=7、w3_extra 恰含 v6+waterworks_v1、保留源 rules/economy/v6 容器规范文本", int(mig_snap["w3_schema_version"]) == 7 and keys_eq(mig_snap["w3_extra"], ["v6", "waterworks_v1"]) and EconomyLoader.canonical_text(mig_snap["rules"]) == EconomyLoader.canonical_text(v6src["rules"]) and EconomyLoader.canonical_text(mig_snap["economy"]) == EconomyLoader.canonical_text(v6src["economy"]) and EconomyLoader.canonical_text(mig_snap["w3_extra"]["v6"]) == EconomyLoader.canonical_text(v6src["w3_extra"]["v6"]))
	ck("迁移不伪造 v7 历史：初值水资产2条、水账空、next_fact_id=1，且迁移快照可重演", (mig_snap["w3_extra"]["waterworks_v1"]["state"]["assets"] as Dictionary).size() == 2 and (mig_snap["w3_extra"]["waterworks_v1"]["ledger"] as Array).is_empty() and int(mig_snap["w3_extra"]["waterworks_v1"]["next_fact_id"]) == 1 and bool(EconomySession.from_snapshot_waterworks(mig_snap, reg, tables).get("ok", false)))
	var s6_late: RefCounted = EconomySession.create_v6(42, clock, reg, "QIN", tables_v6)["session"]
	if not ok("迁移负例：纯 v6 运行31日到 -770-02-01（已到首个岁修阶段）", s6_late.run_days(31)): _finish(); return
	var late_r: Dictionary = EconomySession.migrate_snapshot_v6_to_v7(s6_late.snapshot(), reg, tables)
	ck("窗口后 v6 快照拒迁移 WATERWORKS_MIGRATION_NOT_ELIGIBLE", exact_err(late_r, "WATERWORKS_MIGRATION_NOT_ELIGIBLE"), str(late_r.get("error", "")))
	var mig4: Dictionary = EconomySession.migrate_snapshot_v4_to_v6(s4res["session"].snapshot(), reg, tables_v6)
	ck("v4 纯 genesis → v6 迁移正例成功（旧账空/时钟-770-01-01），产物版本=6", bool(mig4.get("ok", false)) and int(mig4["session"].snapshot()["w3_schema_version"]) == 6, str(mig4.get("error", "")))
	var v4_entry_reject: Dictionary = EconomySession.from_snapshot(mx.snapshot(), reg, t4)
	ck("旧通用/from_snapshot_v4 公开入口拒纯 v7 快照，不误接受 w3_extra", not bool(v4_entry_reject.get("ok", true)), str(v4_entry_reject.get("error", "")))
	var bad_buf: Dictionary = tables.duplicate(true)
	bad_buf["disaster_params"]["reserved_w3_07_buffers"]["drought_buffer_bp_by_region"]["qin_qixi"] = 1
	var bad_buf_res: Dictionary = EconomyLoader.validate_tables_v7(bad_buf)
	ck("W3-07 预留缓冲 disaster.reserved_w3_07_buffers 非零被 loader 拒", not bool(bad_buf_res.get("ok", true)) and str(bad_buf_res.get("error", "")).contains("reserved_w3_07_buffers"), str(bad_buf_res.get("error", "")))
	ck("非零 reserved_w3_07_buffers 表集传入 from_snapshot_waterworks 被拒 W3_V7_TABLES_INVALID", exact_err(EconomySession.from_snapshot_waterworks(mx.snapshot(), reg, bad_buf), "W3_V7_TABLES_INVALID"))

	# ---------- H. 显式前置审计/专用错误码负例（基于混合最终合法快照） ----------
	var base: Dictionary = mx.snapshot().duplicate(true)
	var dver: Dictionary = base.duplicate(true); dver["w3_schema_version"] = 6
	ck("篡改版本=6 → SNAPSHOT_VERSION_MISMATCH", exact_err(EconomySession.from_snapshot_waterworks(dver, reg, tables), "SNAPSHOT_VERSION_MISMATCH"))
	var dkey: Dictionary = base.duplicate(true); dkey["w3_extra"]["extra"] = {}
	ck("w3_extra 增键 → SNAPSHOT_VERSION_MISMATCH", exact_err(EconomySession.from_snapshot_waterworks(dkey, reg, tables), "SNAPSHOT_VERSION_MISMATCH"))
	var dmiss: Dictionary = base.duplicate(true); dmiss["w3_extra"].erase("waterworks_v1")
	ck("缺 waterworks_v1 容器 → SNAPSHOT_VERSION_MISMATCH", exact_err(EconomySession.from_snapshot_waterworks(dmiss, reg, tables), "SNAPSHOT_VERSION_MISMATCH"))
	var dh1: Dictionary = base.duplicate(true); dh1["w3_extra"]["waterworks_v1"]["tables_hash"] = hash_v6
	ck("waterworks hash 篡为 v6 hash → WATERWORKS_TABLES_HASH_MISMATCH", exact_err(EconomySession.from_snapshot_waterworks(dh1, reg, tables), "WATERWORKS_TABLES_HASH_MISMATCH"))
	var dh2: Dictionary = base.duplicate(true); dh2["w3_extra"]["v6"]["tables_hash"] = hash_v7
	ck("v6 子集 hash 篡为 v7 hash → WATERWORKS_TABLES_HASH_MISMATCH", exact_err(EconomySession.from_snapshot_waterworks(dh2, reg, tables), "WATERWORKS_TABLES_HASH_MISMATCH"))
	var dh3: Dictionary = base.duplicate(true); dh3["w3_extra"]["waterworks_v1"]["tables_hash"] = "0000000000000000000000000000000000000000000000000000000000000000"
	ck("waterworks hash 置零 → WATERWORKS_TABLES_HASH_MISMATCH", exact_err(EconomySession.from_snapshot_waterworks(dh3, reg, tables), "WATERWORKS_TABLES_HASH_MISMATCH"))
	var bad_h6: Dictionary = tables.duplicate(true)
	bad_h6["diet_params"]["diversity_points_per_crop"] = int(bad_h6["diet_params"]["diversity_points_per_crop"]) - 1
	var bh6_res: Dictionary = EconomySession.from_snapshot_waterworks(base, reg, bad_h6)
	ck("修改 v6 冻结子集合法表值：仅重算 v7 hash 仍拒，code+field_path 指 w3_extra.v6.tables_hash", exact_err(bh6_res, "WATERWORKS_TABLES_HASH_MISMATCH") and str(bh6_res.get("field_path", "")) == "w3_extra.v6.tables_hash", str(bh6_res.get("error", "")))
	var bad_h7: Dictionary = tables.duplicate(true)
	bad_h7["waterworks_params"]["max_assets_per_region"] = int(bad_h7["waterworks_params"]["max_assets_per_region"]) - 1
	var bh7_res: Dictionary = EconomySession.from_snapshot_waterworks(base, reg, bad_h7)
	ck("修改 waterworks_params 合法表值：两哈希独立重算，field_path 指 w3_extra.waterworks_v1.tables_hash", exact_err(bh7_res, "WATERWORKS_TABLES_HASH_MISMATCH") and str(bh7_res.get("field_path", "")) == "w3_extra.waterworks_v1.tables_hash", str(bh7_res.get("error", "")))
	var dst: Dictionary = base.duplicate(true); dst["w3_extra"]["waterworks_v1"]["state"]["extra"] = 1
	ck("water state 增键 → SNAPSHOT_VERSION_MISMATCH", exact_err(EconomySession.from_snapshot_waterworks(dst, reg, tables), "SNAPSHOT_VERSION_MISMATCH"))
	var danchor: Dictionary = base.duplicate(true); danchor["w3_extra"]["waterworks_v1"]["ledger"][0]["after_old_fact_id"] = "bad"
	ck("水账 after_old_fact_id 非整数 → V7_REPLAY_ANCHOR_MISMATCH", exact_err(EconomySession.from_snapshot_waterworks(danchor, reg, tables), "V7_REPLAY_ANCHOR_MISMATCH"))
	var dapp: Dictionary = base.duplicate(true); var dl0: Array = dapp["w3_extra"]["waterworks_v1"]["ledger"]
	dl0.append({"fact_id": dl0.size() + 1, "kind": "waterwork_fake", "after_old_fact_id": 0}); dapp["w3_extra"]["waterworks_v1"]["next_fact_id"] = dl0.size() + 1
	ck("水账尾追加未知 kind 且 next+1 → V7_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT", exact_err(EconomySession.from_snapshot_waterworks(dapp, reg, tables), "V7_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT"))
	var ddup: Dictionary = base.duplicate(true); var dl1: Array = ddup["w3_extra"]["waterworks_v1"]["ledger"]
	dl1.append((dl1[dl1.size() - 1] as Dictionary).duplicate(true)); ddup["w3_extra"]["waterworks_v1"]["next_fact_id"] = dl1.size() + 1
	ck("水账尾复制最后一条且 next+1 → V7_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT", exact_err(EconomySession.from_snapshot_waterworks(ddup, reg, tables), "V7_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT"))
	var dswap: Dictionary = base.duplicate(true); var dl2: Array = dswap["w3_extra"]["waterworks_v1"]["ledger"]; var tmp = dl2[0]; dl2[0] = dl2[1]; dl2[1] = tmp
	ck("水账前两条换序 → 逐条/fact_id 审计拒 V7_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT", exact_err(EconomySession.from_snapshot_waterworks(dswap, reg, tables), "V7_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT"))
	var didx: Dictionary = base.duplicate(true); didx["w3_extra"]["waterworks_v1"]["state"]["idempotency"].erase("bld:mixed_well_1")
	ck("删除 build 幂等索引键 → WATERWORKS_IDEMPOTENCY_INDEX_MISMATCH", exact_err(EconomySession.from_snapshot_waterworks(didx, reg, tables), "WATERWORKS_IDEMPOTENCY_INDEX_MISMATCH"))
	var ddig: Dictionary = base.duplicate(true); ddig["w3_extra"]["waterworks_v1"]["state"]["idempotency"]["bld:mixed_well_1"]["result_digest"] = "deadbeef"
	ck("篡改幂等 result_digest → WATERWORKS_IDEMPOTENCY_INDEX_MISMATCH", exact_err(EconomySession.from_snapshot_waterworks(ddig, reg, tables), "WATERWORKS_IDEMPOTENCY_INDEX_MISMATCH"))
	var dph: Dictionary = base.duplicate(true); dph["w3_extra"]["waterworks_v1"]["state"]["idempotency"]["bld:mixed_well_1"]["payload_hash"] = "deadbeef"
	ck("篡改幂等索引 payload_hash → WATERWORKS_IDEMPOTENCY_INDEX_MISMATCH", exact_err(EconomySession.from_snapshot_waterworks(dph, reg, tables), "WATERWORKS_IDEMPOTENCY_INDEX_MISMATCH"))
	var dsidx: Dictionary = base.duplicate(true)
	dsidx["w3_extra"]["waterworks_v1"]["state"]["idempotency"]["svc:qin_qixi:-770"]["fact_id"] = int(dsidx["w3_extra"]["waterworks_v1"]["state"]["idempotency"]["svc:qin_qixi:-770"]["fact_id"]) + 1
	ck("篡改 service 索引 fact_id（非本批最小）→ WATERWORKS_IDEMPOTENCY_INDEX_MISMATCH", exact_err(EconomySession.from_snapshot_waterworks(dsidx, reg, tables), "WATERWORKS_IDEMPOTENCY_INDEX_MISMATCH"))
	var dfph: Dictionary = base.duplicate(true)
	for f in dfph["w3_extra"]["waterworks_v1"]["ledger"]:
		if str(f["kind"]) == "waterwork_build": f["payload_hash"] = "deadbeef"; break
	ck("篡改 build 事实 payload_hash（索引未同步）→ WATERWORKS_IDEMPOTENCY_INDEX_MISMATCH", exact_err(EconomySession.from_snapshot_waterworks(dfph, reg, tables), "WATERWORKS_IDEMPOTENCY_INDEX_MISMATCH"))
	var dfkey: Dictionary = base.duplicate(true)
	for f in dfkey["w3_extra"]["waterworks_v1"]["ledger"]:
		if str(f["kind"]) == "waterwork_build": f["client_key"] = "other_key"; break
	ck("篡改 build 事实 client_key → WATERWORKS_IDEMPOTENCY_INDEX_MISMATCH", exact_err(EconomySession.from_snapshot_waterworks(dfkey, reg, tables), "WATERWORKS_IDEMPOTENCY_INDEX_MISMATCH"))
	var dord: Dictionary = base.duplicate(true)
	for f in dord["w3_extra"]["waterworks_v1"]["ledger"]:
		if str(f["kind"]) == "waterwork_build": f["benefit_plot_ids"] = ["qin_qixi_p02", "qin_qixi_p01"]; break
	ck("篡改 build benefit_plot_ids 为非升序 → WATERWORKS_IDEMPOTENCY_INDEX_MISMATCH", exact_err(EconomySession.from_snapshot_waterworks(dord, reg, tables), "WATERWORKS_IDEMPOTENCY_INDEX_MISMATCH"))
	var dcond: Dictionary = base.duplicate(true); dcond["w3_extra"]["waterworks_v1"]["state"]["assets"]["ww_qin_qixi_canal"]["condition"] = 55
	rejected("篡改资产 condition（不改账/索引）→ 前置审计或重演拒", EconomySession.from_snapshot_waterworks(dcond, reg, tables))
	var dsilt: Dictionary = base.duplicate(true); dsilt["w3_extra"]["waterworks_v1"]["state"]["assets"]["ww_qin_qixi_canal"]["silt_bp"] = 123
	rejected("篡改资产 silt_bp → 拒", EconomySession.from_snapshot_waterworks(dsilt, reg, tables))
	var ddebt: Dictionary = base.duplicate(true); ddebt["w3_extra"]["waterworks_v1"]["state"]["assets"]["ww_qin_qixi_canal"]["debt_labor_days"] = 7
	rejected("篡改资产 debt_labor_days → 拒", EconomySession.from_snapshot_waterworks(ddebt, reg, tables))
	var dbud: Dictionary = base.duplicate(true); dbud["w3_extra"]["waterworks_v1"]["state"]["engineering_budget_spent_he"]["qin_qixi"]["-770"] = 123
	rejected("篡改 engineering_budget_spent_he → 拒", EconomySession.from_snapshot_waterworks(dbud, reg, tables))
	var dbym: Dictionary = base.duplicate(true)
	dbym["w3_extra"]["waterworks_v1"]["state"]["assets"]["ww_qin_qixi_canal"]["built_ym"] = int(dbym["w3_extra"]["waterworks_v1"]["state"]["assets"]["ww_qin_qixi_canal"]["built_ym"]) + 1
	rejected("篡改初值资产 built_ym → 拒（不得凭不一致 state 恢复）", EconomySession.from_snapshot_waterworks(dbym, reg, tables))
	var dlsy: Dictionary = base.duplicate(true)
	dlsy["w3_extra"]["waterworks_v1"]["state"]["assets"]["ww_qin_qixi_canal"]["last_service_year"] = int(dlsy["w3_extra"]["waterworks_v1"]["state"]["assets"]["ww_qin_qixi_canal"]["last_service_year"]) + 1
	rejected("篡改初值资产 last_service_year → 拒", EconomySession.from_snapshot_waterworks(dlsy, reg, tables))
	var dbym2: Dictionary = base.duplicate(true)
	dbym2["w3_extra"]["waterworks_v1"]["state"]["assets"]["ww_qin_qixi_well_0001"]["built_ym"] = int(dbym2["w3_extra"]["waterworks_v1"]["state"]["assets"]["ww_qin_qixi_well_0001"]["built_ym"]) + 1
	rejected("篡改新建资产 built_ym → 拒", EconomySession.from_snapshot_waterworks(dbym2, reg, tables))
	var dlsy2: Dictionary = base.duplicate(true)
	dlsy2["w3_extra"]["waterworks_v1"]["state"]["assets"]["ww_qin_qixi_well_0001"]["last_service_year"] = int(dlsy2["w3_extra"]["waterworks_v1"]["state"]["assets"]["ww_qin_qixi_well_0001"]["last_service_year"]) + 1
	rejected("篡改新建资产 last_service_year → 拒", EconomySession.from_snapshot_waterworks(dlsy2, reg, tables))
	var danch: Dictionary = base.duplicate(true)
	for f in danch["w3_extra"]["waterworks_v1"]["ledger"]:
		if str(f["kind"]) == "waterwork_build": f["after_old_fact_id"] = int(f["after_old_fact_id"]) + 1; break
	rejected("篡改 build after_old_fact_id 为邻近合法整数 → 逐条绑定拒", EconomySession.from_snapshot_waterworks(danch, reg, tables))
	# 单独删除一条 service 事实会让批内其它事实/索引不一致；用末条批次单资产年份更明确
	var dlast: Dictionary = base.duplicate(true)
	# 仅保留完整批次：删除 2 条 qixi -769 批次（canal + 井）之外不便于批审计，改用 qin_weibei -769 的单资产批次
	var wl2: Array = []
	for f in dlast["w3_extra"]["waterworks_v1"]["ledger"]:
		if not (str(f.get("service_key", "")) == "svc:qin_weibei:-769"): wl2.append(f)
	for i in range(wl2.size()): wl2[i]["fact_id"] = i + 1
	dlast["w3_extra"]["waterworks_v1"]["ledger"] = wl2
	dlast["w3_extra"]["waterworks_v1"]["next_fact_id"] = wl2.size() + 1
	dlast["w3_extra"]["waterworks_v1"]["state"]["idempotency"].erase("svc:qin_weibei:-769")
	dlast["w3_extra"]["waterworks_v1"]["state"]["service_done"]["qin_weibei"].erase("-769")
	ck("删除末批 service 事实/索引/服务完成标记并重编号 → V7_REPLAY_MISSING_FACT", exact_err(EconomySession.from_snapshot_waterworks(dlast, reg, tables), "V7_REPLAY_MISSING_FACT"))
	var dold: Dictionary = base.duplicate(true); var oldl: Array = dold["economy"]["ledger"]
	var old_store: Dictionary = {}
	for f in oldl:
		if str(f.get("kind", "")) == "store": old_store = (f as Dictionary).duplicate(true); break
	if old_store.is_empty(): old_store = {"kind": "store", "account": "general", "region_id": "qin_qixi", "qty_he": 1}
	old_store["fact_id"] = oldl.size() + 1; old_store["reason"] = "test_injection"
	oldl.append(old_store)
	ck("旧账尾追加 store reason=test_injection → V6_REPLAY_STORE_REASON_FORBIDDEN", exact_err(EconomySession.from_snapshot_waterworks(dold, reg, tables), "V6_REPLAY_STORE_REASON_FORBIDDEN"))
	var dstock: Dictionary = base.duplicate(true); var oldl2: Array = dstock["economy"]["ledger"]
	oldl2.append({"fact_id": oldl2.size() + 1, "kind": "stocktake_surplus", "region_id": "qin_qixi"})
	ck("旧账尾追加 stocktake_surplus → V6_REPLAY_STOCKTAKE_SURPLUS_FORBIDDEN", exact_err(EconomySession.from_snapshot_waterworks(dstock, reg, tables), "V6_REPLAY_STOCKTAKE_SURPLUS_FORBIDDEN"))
	var dstock2: Dictionary = base.duplicate(true); var oldl3: Array = dstock2["economy"]["ledger"]
	oldl3.append({"fact_id": oldl3.size() + 1, "kind": "stocktake_shortage", "region_id": "qin_qixi"})
	ck("旧账尾追加 stocktake_shortage → V6_REPLAY_STOCKTAKE_FORBIDDEN", exact_err(EconomySession.from_snapshot_waterworks(dstock2, reg, tables), "V6_REPLAY_STOCKTAKE_FORBIDDEN"))
	var dpend: Dictionary = base.duplicate(true); var oldl4: Array = dpend["economy"]["ledger"]; var pend_ok: bool = false
	for f in oldl4:
		if str(f.get("kind", "")) == "harvest_yield" and str(f.get("inventory_posting_status", "")) == "POSTED_W3_04_GRANARY":
			f["inventory_posting_status"] = "PENDING_GRANARY"; pend_ok = true; break
	ck("真实 harvest_yield 改回 PENDING → GRANARY_REPLAY_UNPOSTED_GRAIN_HARVEST", pend_ok and exact_err(EconomySession.from_snapshot_waterworks(dpend, reg, tables), "GRANARY_REPLAY_UNPOSTED_GRAIN_HARVEST"))
	var dstate: Dictionary = base.duplicate(true); dstate["w3_extra"]["waterworks_v1"]["state"]["assets"]["ww_qin_qixi_canal"]["condition"] = 55
	var drs: Dictionary = EconomySession.from_snapshot_waterworks(dstate, reg, tables)
	rejected("资产 condition 篡改（二次确认）→ V7/WATERWORKS 专用 code", drs)
	var dfact: Dictionary = base.duplicate(true)
	for f in dfact["w3_extra"]["waterworks_v1"]["ledger"]:
		if str(f["kind"]) == "waterwork_service" and int(f["year"]) == -770 and str(f["region_id"]) == "qin_qixi":
			f["condition_after"] = int(f["condition_after"]) - 1; break
	# 同步重算受影响批次的 result_digest，让 audit 通过而进入逐事实重演比对
	var wsfacts: Array = []
	for f in dfact["w3_extra"]["waterworks_v1"]["ledger"]:
		if str(f.get("service_key", "")) == "svc:qin_qixi:-770": wsfacts.append(f)
	dfact["w3_extra"]["waterworks_v1"]["state"]["idempotency"]["svc:qin_qixi:-770"]["result_digest"] = EconomyLoader._sha256(EconomyLoader.canonical_text(mx._water._service_result(wsfacts)))
	ck("篡改岁修事实 condition_after 且同步索引 digest → V7_REPLAY_FACT_MISMATCH", exact_err(EconomySession.from_snapshot_waterworks(dfact, reg, tables), "V7_REPLAY_FACT_MISMATCH"))

	# ---------- I. 运行期原子回滚 ----------
	var sf0: RefCounted = newv()["session"]
	var gsf0: String = canon(sf0)
	var sf_old_n: int = sf0._core._ledger.size()
	var sf_water_n: int = sf0._water._ledger.size()
	ck("原子回滚：无效 key 的新建请求拒且水账/旧账/RNG/快照逐字不变", exact_err(sf0.waterworks_request(build_base("qin_qixi", "dyke", ["qin_qixi_p01"], "bad key")), "WATERWORKS_INVALID_CLIENT_KEY") and canon(sf0) == gsf0 and sf0._water._ledger.size() == sf_water_n and sf0._core._ledger.size() == sf_old_n)
	var okb: Dictionary = sf0.waterworks_request(build_base("qin_qixi", "dyke", ["qin_qixi_p01"], "atomic_ok"))
	var gsf1: String = canon(sf0)
	ck("原子回滚：一次成功新建后，同 key 异 payload 冲突被拒且快照逐字不变", bool(okb.get("ok", false)) and exact_err(sf0.waterworks_request(build_base("qin_qixi", "well", ["qin_qixi_p01"], "atomic_ok")), "WATERWORKS_IDEMPOTENCY_CONFLICT") and canon(sf0) == gsf1)
	ck("原子回滚：新 key 无效 kind 被拒且快照逐字不变（不占 key/不写账）", exact_err(sf0.waterworks_request(build_base("qin_qixi", "badkind", ["qin_qixi_p01"], "fresh_x")), "WATERWORKS_INVALID_KIND") and canon(sf0) == gsf1 and not sf0._water._state["idempotency"].has("bld:fresh_x"))
	var sfi: RefCounted = newv(42, "QIN", {"inject_settlement_failure": true})["session"]
	var rfi: Dictionary = sfi.run_days(360)
	ck("inject_settlement_failure 岁末故障：run_days 返回失败（非 ok）", not bool(rfi.get("ok", true)), str(rfi.get("code", "")))
	var fi_ok: Dictionary = EconomySession.from_snapshot_waterworks(sfi.snapshot(), reg, tables)
	ck("故障注入回滚后快照仍是合法 v7 单时间线（可恢复/规范文本一致）", bool(fi_ok.get("ok", false)) and canon(fi_ok["session"]) == canon(sfi), str(fi_ok.get("error", "")))
	# ---------- J. v7 公开直接工程粮支取被拒；工程粮仅 W3-07 受控上下文可用且受年预算 ----------
	var ndw: RefCounted = newv()["session"]
	if not ok("工程粮支取守门夹具：先推进5日到 -770-01-06", ndw.run_days(5)): _finish(); return
	var gdw0: String = canon(ndw)
	var oldn_dw: int = ndw._core._ledger.size()
	var gbal0: int = int(ndw._water.waterworks_grain_balance("qin_qixi")["general_available_he"])
	var dw_bad: Dictionary = ndw.economy_request({"kind": "withdraw", "region_id": "qin_qixi", "account": "general", "reason": "test_injection", "qty_he": 10})
	ck("非 engineering 的 general 支取在 v7 公开入口仍拒 V6_EXTERNAL_OLD_TXN_FORBIDDEN 且零副作用", exact_err(dw_bad, "V6_EXTERNAL_OLD_TXN_FORBIDDEN") and canon(ndw) == gdw0)
	var dw_ok: Dictionary = ndw.economy_request({"kind": "withdraw", "region_id": "qin_qixi", "account": "general", "reason": "engineering", "qty_he": 6000})
	ck("v7 公开直接 withdraw(general, engineering, 6000) 拒 WATERWORKS_ENGINEERING_WITHDRAW_FORBIDDEN 且快照/旧账/水账/预算/余额零副作用", exact_err(dw_ok, "WATERWORKS_ENGINEERING_WITHDRAW_FORBIDDEN") and canon(ndw) == gdw0 and ndw._core._ledger.size() == oldn_dw and (ndw._water._ledger as Array).is_empty() and (ndw._water._state["engineering_budget_spent_he"]["qin_qixi"] as Dictionary).is_empty() and int(ndw._water.waterworks_grain_balance("qin_qixi")["general_available_he"]) == gbal0, str(dw_ok.get("error", "")))
	if not ok("公开直接请求被拒后，同会话新建 well 仍按 W3-07 受控路径成功（500 粮/预算）", ndw.waterworks_request(build_base("qin_qixi", "well", ["qin_qixi_p01"], "after_reject_build"))): _finish(); return
	if not ok("公开直接请求被拒后，同会话继续 run_days(25) 到 -770-02-01 自动岁修", ndw.run_days(25)): _finish(); return
	var spent_qx: int = int((ndw._water._state["engineering_budget_spent_he"]["qin_qixi"] as Dictionary).get("-770", 0))
	var spent_qw: int = int((ndw._water._state["engineering_budget_spent_he"]["qin_weibei"] as Dictionary).get("-770", 0))
	var sum_qx: int = 0; var sum_qw: int = 0
	for ewf in ofacts(ndw, "withdrawal"):
		if str(ewf.get("reason", "")) == "engineering":
			if str(ewf.get("region_id", "")) == "qin_qixi": sum_qx += int(ewf["qty_he"])
			if str(ewf.get("region_id", "")) == "qin_weibei": sum_qw += int(ewf["qty_he"])
	var srv_grain_qx: int = 0
	for esf in wfacts(ndw, "waterwork_service"):
		if str(esf.get("region_id", "")) == "qin_qixi" and int(esf.get("year", 0)) == -770: srv_grain_qx += int(esf["grain_allocated_he"])
	var budget_cap: int = int(tables["waterworks_params"]["engineering_budget_he_by_region"]["qin_qixi"])
	ck("公开直接请求被拒后，新建+岁修工程粮全部即时入预算且逐地区账实/预算/额度守恒", spent_qx == 500 + srv_grain_qx and spent_qx == sum_qx and spent_qw == sum_qw and srv_grain_qx > 0 and spent_qw > 0 and spent_qx <= budget_cap and spent_qw <= budget_cap and sum_qx + sum_qw <= 2 * budget_cap, "spent_qx=%d sum_qx=%d srv_grain_qx=%d spent_qw=%d sum_qw=%d" % [spent_qx, sum_qx, srv_grain_qx, spent_qw, sum_qw])

	# P1-3 空批次/空资产防御：不索引越界、不崩溃，返回专用错误（公开正常流程仍走 loader 强制每区至少1项）
	var dz: RefCounted = newv()["session"]
	ck("防御：空岁修批次 _service_result([]) 返 WATERWORKS_SERVICE_EMPTY_BATCH 不崩溃", exact_err(dz._water._service_result([]), "WATERWORKS_SERVICE_EMPTY_BATCH"))
	ck("防御：_service_idem 无岁修事实返 WATERWORKS_SERVICE_EMPTY_BATCH 不索引[0]", exact_err(dz._water._service_idem("qin_qixi", -770), "WATERWORKS_SERVICE_EMPTY_BATCH"))
	dz._water._state["assets"] = {}
	ck("防御：空资产 _do_service 返 WATERWORKS_NO_ASSETS 不崩溃", exact_err(dz._water.stage_annual_service("qin_qixi", -770), "WATERWORKS_NO_ASSETS"))

	# ---------- K. 公开入口禁止伪造内部保留 demander（W3-06 岁牧 / W3-07 岁修、新建） ----------
	var rsv: RefCounted = newv()["session"]
	if not ok("保留 demander 守门夹具：先推进1日进入正常工日月份", rsv.run_days(1)): _finish(); return
	var grsv0: String = canon(rsv)
	var rsnap0: Dictionary = rsv.snapshot()
	var rold0: int = rsv._core._ledger.size(); var rv60: int = rsv._v6._ledger.size(); var rw0: int = rsv._water._ledger.size()
	var rs_guard_specs: Array = [
		["岁修 water_corvee", [{"demander": "w3_07_waterworks", "use": "water_corvee", "priority": 2, "days_needed": 10}]],
		["新建 water_construction", [{"demander": "w3_07_waterworks", "use": "water_construction", "priority": 5, "days_needed": 10}]],
		["岁牧 pasture_herding", [{"demander": "w3_06_livestock", "use": "pasture_herding", "priority": 3, "days_needed": 10}]],
		["混合数组后项潜伏保留名", [{"demander": "independent_review", "use": "farm_core", "priority": 1, "days_needed": 1, "plot_id": "qin_qixi_p01"}, {"demander": "w3_07_waterworks", "use": "water_corvee", "priority": 2, "days_needed": 5}]],
	]
	for rgspec in rs_guard_specs:
		var rg_res: Dictionary = rsv.economy_request({"kind": "labor_allocate", "region_id": "qin_qixi", "demands": (rgspec[1] as Array).duplicate(true)})
		ck("v7 公开 labor_allocate 拒内部保留 demander（%s）→ V7_RESERVED_DEMANDER_FORBIDDEN 且 facts 为空/整快照与双账/RNG/时钟/哈希逐字不变" % str(rgspec[0]), exact_err(rg_res, "V7_RESERVED_DEMANDER_FORBIDDEN") and (rg_res.get("facts", null) is Array) and (rg_res.get("facts", []) as Array).is_empty() and canon(rsv) == grsv0 and rsv._core._ledger.size() == rold0 and rsv._v6._ledger.size() == rv60 and rsv._water._ledger.size() == rw0 and EconomyLoader.canonical_text(rsv._rules.snapshot()) == EconomyLoader.canonical_text(rsnap0["rules"]) and str(rsv._v6_tables_hash) == str(rsnap0["w3_extra"]["v6"]["tables_hash"]) and str(rsv._v7_hash_v6) == str(rsnap0["w3_extra"]["v6"]["tables_hash"]) and str(rsv._v7_hash_full) == str(rsnap0["w3_extra"]["waterworks_v1"]["tables_hash"]), str(rg_res.get("error", "")) + " :: " + str(rg_res.get("facts", [])))
	var rr_helper: Dictionary = rsv.request_labor_allocation("qin_qixi", [{"demander": "w3_06_livestock", "use": "pasture_herding", "priority": 3, "days_needed": 2}])
	ck("v7 公开 request_labor_allocation 辅助入口同样拒绝保留 demander 且零副作用", exact_err(rr_helper, "V7_RESERVED_DEMANDER_FORBIDDEN") and canon(rsv) == grsv0)
	if not ok("保留 demander 被拒后，同会话 W3-07 受控新建仍成功（内部 guard 可用）", rsv.waterworks_request(build_base("qin_qixi", "well", ["qin_qixi_p01"], "after_reserved_reject"))): _finish(); return
	if not ok("保留 demander 被拒后，同会话推进到 -770-02-01 自动岁修仍成功", rsv.run_days(29)): _finish(); return
	var rsv_las: Array = ofacts(rsv, "labor_allocation")
	var rsv_cnt_build_lab: int = 0; var rsv_cnt_corvee_lab: int = 0; var rsv_cnt_pasture_lab: int = 0
	for rsv_lf in rsv_las:
		if str(rsv_lf.get("demander", "")) == "w3_07_waterworks" and str(rsv_lf.get("use", "")) == "water_construction": rsv_cnt_build_lab += 1
		if str(rsv_lf.get("demander", "")) == "w3_07_waterworks" and str(rsv_lf.get("use", "")) == "water_corvee": rsv_cnt_corvee_lab += 1
		if str(rsv_lf.get("demander", "")) == "w3_06_livestock" and str(rsv_lf.get("use", "")) == "pasture_herding": rsv_cnt_pasture_lab += 1
	var rsv_eng_withdrawals: int = 0
	for rsv_wf in ofacts(rsv, "withdrawal"):
		if str(rsv_wf.get("reason", "")) == "engineering": rsv_eng_withdrawals += 1
	ck("保留 demander 被拒后，受控新建与岁修及 v6 岁牧/膳食均正常过账", rsv_cnt_build_lab == 1 and rsv_cnt_corvee_lab == 2 and rsv_cnt_pasture_lab == 2 and rsv_eng_withdrawals == 4 and ofacts(rsv, "withdrawal").size() == 6 and wfacts(rsv, "waterwork_build").size() == 1 and wfacts(rsv, "waterwork_service").size() == 3 and vfacts(rsv, "livestock_month").size() == 2 and vfacts(rsv, "diet_month").size() == 2, "build=%d corvee=%d pasture=%d eng_wd=%d all_wd=%d wb=%d ws=%d lm=%d dm=%d" % [rsv_cnt_build_lab, rsv_cnt_corvee_lab, rsv_cnt_pasture_lab, rsv_eng_withdrawals, ofacts(rsv, "withdrawal").size(), wfacts(rsv, "waterwork_build").size(), wfacts(rsv, "waterwork_service").size(), vfacts(rsv, "livestock_month").size(), vfacts(rsv, "diet_month").size()])

	_finish()

func _finish() -> void:
	print("W3-07 RESULT passed=%d failed=%d total=%d" % [passed, failed, passed + failed])
	quit(1 if failed > 0 else 0)
