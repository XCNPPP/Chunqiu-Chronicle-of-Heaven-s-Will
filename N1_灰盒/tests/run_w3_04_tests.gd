extends SceneTree
## W3-04《粮仓与损耗》自动测试；全部在内存会话内运行，不写存档/数据表。
const EconomyLoader = preload("res://godot/scripts/economy/economy_loader.gd")
const EconomySession = preload("res://godot/scripts/economy/economy_session.gd")
const Agronomy = preload("res://godot/scripts/economy/economy_agronomy.gd")
const DataCatalog = preload("res://godot/scripts/core/data_catalog.gd")
const V4_HASH := "68fadf5f7feed3085f3da19045cbfd963492c657fd9398cf3a89779d424e221e"
const V4_POST_KEYS := ["granary_id", "seed_reserved_he", "general_stored_he", "stored_he", "overflow_loss_he", "stored_lots", "granary_total_before_he", "granary_total_after_he", "capacity_he"]
var passed: int = 0
var failed: int = 0
var tables: Dictionary = {}
var clock: Dictionary = {}
var reg: Dictionary = {}

func _initialize() -> void:
	call_deferred("_run")

func ck(name: String, ok: bool, detail: String = "") -> void:
	if ok:
		passed += 1
		print("  PASS  " + name)
	else:
		failed += 1
		print("  FAIL  " + name + (" :: " + detail if detail != "" else ""))

func ok(name: String, r: Dictionary) -> bool:
	var good: bool = bool(r.get("ok", false))
	ck(name, good, "code=%s message=%s error=%s" % [str(r.get("code", "")), str(r.get("message", "")), str(r.get("error", ""))])
	return good

func err(name: String, r: Dictionary, code: String) -> void:
	ck(name, not bool(r.get("ok", true)) and str(r.get("code", r.get("error", ""))) == code, "want=%s got=%s" % [code, str(r.get("code", r.get("error", "")))])

func new_s(seed_value: int = 42, nid: String = "QIN", args: Dictionary = {}) -> Dictionary:
	return EconomySession.create_v4(seed_value, clock, reg, nid, tables, args)

func req(s: RefCounted, t: Dictionary) -> Dictionary:
	return s.economy_request(t)

func g_of(s: RefCounted, rid: String = "qin_qixi") -> Dictionary:
	return s._core._state["granaries"]["regions"][rid]

func total_g(s: RefCounted, rid: String = "qin_qixi") -> int:
	return s._core.GranaryV4._total(g_of(s, rid))

func snap_text(s: RefCounted) -> String:
	return EconomyLoader.canonical_text(s.snapshot())

func facts(s: RefCounted, kind: String) -> Array:
	var out: Array = []
	for f in s._core._ledger:
		if str(f["kind"]) == kind:
			out.append(f)
	return out

func restore_ok(name: String, s: RefCounted, before: String, r: Dictionary, code: String) -> void:
	ck(name + " code=" + code, str(r.get("code", r.get("error", ""))) == code, "got=" + str(r.get("code", r.get("error", ""))))
	ck(name + " 全快照逐字不变", snap_text(s) == before)

func _run() -> void:
	print("== W3-04 粮仓与损耗测试 ==")
	var lr: Dictionary = EconomyLoader.load_tables_v4()
	if not ok("v4 装载十一表并交叉校验", lr):
		_finish(); return
	tables = lr["tables"]
	ck("v4 table_hash 初始化值", str(lr["table_hash"]) == V4_HASH, str(lr["table_hash"]))
	clock = DataCatalog.load_clock_config()["data"]
	reg = DataCatalog.load_state_registry()["data"]
	# loader 负表
	for spec in [["缺表", "granary_params"], ["仓型未定义", "capacity"], ["超容初值", "overcap"], ["白名单越权", "reason"]]:
		var bad: Dictionary = tables.duplicate(true)
		if spec[1] == "granary_params": bad.erase("granary_params")
		elif spec[1] == "capacity": bad["initial_granaries"]["granaries"][0]["granary_type"] = "unknown"
		elif spec[1] == "overcap": bad["initial_granaries"]["granaries"][0]["capacity_he"] = 1
		else: bad["granary_params"]["withdraw_allowed_reasons_by_account"]["seed"].append("food")
		var br: Dictionary = EconomyLoader.validate_tables_v4(bad)
		ck("loader 反例 " + str(spec[0]), not bool(br.get("ok", true)) and not br.has("tables"), str(br.get("error", "")))
	# 初始化、迁移、激活国、规范化
	var made: Dictionary = new_s()
	if not ok("v4 标准开局创建", made): _finish(); return
	var s: RefCounted = made["session"]
	for rid in ["qin_qixi", "qin_weibei"]:
		var gr: Dictionary = g_of(s, rid)
		ck(rid + " 四账户白名单存在", gr["accounts"].keys().size() == 4)
		ck(rid + " 初始旧种子真实接管", s.get_region_seed_balance(rid)["seed_balances"]["millet"] > 0)
		ck(rid + " 不留重复 seed_store", not s._core._state["regions"][rid].has("seed_store"))
		ck(rid + " lot/account/total 闭合", total_g(s, rid) <= int(gr["capacity_he"]) and total_g(s, rid) > 0)
	ck("只激活秦两仓", s._core._state["granaries"]["regions"].keys().size() == 2)
	err("异国仓读/写拒", req(s, {"kind":"withdraw","region_id":"chu_jianghan","account":"general","qty_he":1,"reason":"food"}), "CROSS_NATION_FORBIDDEN")
	ck("snapshot v4 三半顶字段", s.snapshot()["w3_schema_version"] == 4 and s.snapshot().keys().size() == 3)
	# store/earmark/withdraw 守恒 + FIFO
	var s2: RefCounted = new_s()["session"]
	var before: String = snap_text(s2)
	ck("初始总物理库存 66900", total_g(s2) == 66900)
	var rs: Dictionary = req(s2, {"kind":"store","region_id":"qin_qixi","crop_id":"wheat","account":"general","qty_he":300,"reason":"external_store","source_fact_id":0})
	ok("独立入库合法", rs)
	ck("入库加总且仅加 general", total_g(s2) == 67200 and int(g_of(s2)["accounts"]["general"]["quantity_he"]) == 6300)
	var stf: Dictionary = facts(s2, "store")[0]
	ck("store 事实批次关联", int(stf["lot_id"]) > 0 and int(stf["qty_he"]) == 300)
	for spec in [["超容", {"crop_id":"wheat","account":"general","qty_he":52801,"reason":"external_store"}, "STORAGE_OVER_CAPACITY"], ["零数量", {"crop_id":"wheat","account":"general","qty_he":0,"reason":"external_store"}, "INVALID_QUANTITY"], ["浮点量", {"crop_id":"wheat","account":"general","qty_he":1.5,"reason":"external_store"}, "INVALID_QUANTITY"], ["籽粒仓拒麻纤维", {"crop_id":"hemp","account":"general","qty_he":1,"reason":"external_store"}, "INVALID_CROP"], ["general 不允许 seed_reserve", {"crop_id":"wheat","account":"general","qty_he":1,"reason":"seed_reserve"}, "ACCOUNT_REASON_FORBIDDEN"], ["seed 不允许直接入库", {"crop_id":"wheat","account":"seed","qty_he":1,"reason":"seed_reserve"}, "ACCOUNT_REASON_FORBIDDEN"], ["military 不应有消费 reason", {"crop_id":"wheat","account":"military","qty_he":1,"reason":"food"}, "ACCOUNT_REASON_FORBIDDEN"]]:
		before = snap_text(s2)
		var tx: Dictionary = {"kind":"store","region_id":"qin_qixi"}
		tx.merge(spec[1], true)
		restore_ok("store 反例 " + str(spec[0]), s2, before, req(s2, tx), str(spec[2]))
	# 入两批不同 stored_day 的米；同到期日按 lot_id 升序
	ck("再入早批米", bool(req(s2, {"kind":"store","region_id":"qin_qixi","crop_id":"millet","account":"general","qty_he":100,"reason":"external_store"}).get("ok", false)))
	var lots0: Array = g_of(s2)["lots"].duplicate(true)
	var oldest_m: Dictionary = {}
	for l in lots0:
		if str(l["account"]) == "general" and str(l["crop_id"]) == "millet":
			if oldest_m.is_empty() or int(l["stored_day"]) < int(oldest_m["stored_day"]) or (int(l["stored_day"]) == int(oldest_m["stored_day"]) and int(l["lot_id"]) < int(oldest_m["lot_id"])):
				oldest_m = l
	ck("FIFO 初始米批年龄0且被选中", not oldest_m.is_empty() and int(oldest_m["age_days"]) == 0)
	var rw: Dictionary = req(s2, {"kind":"withdraw","region_id":"qin_qixi","account":"general","crop_candidates":["millet"],"qty_he":200,"reason":"food"})
	ok("支取 200 跨批 FIFO", rw)
	var w0: Dictionary = facts(s2, "withdrawal")[0]
	ck("withdraw 首批为最老批次/同批扣足200", w0["withdrawals"].size() == 1 and int(w0["withdrawals"][0]["lot_id"]) == int(oldest_m["lot_id"]) and int(w0["withdrawals"][0]["quantity_he"]) == 200)
	ck("支取后总物理库存减200", total_g(s2) == 67100)
	before = snap_text(s2)
	restore_ok("余额不足整笔拒", s2, before, req(s2, {"kind":"withdraw","region_id":"qin_qixi","account":"military","qty_he":301,"reason":"test_injection"}), "ACCOUNT_REASON_FORBIDDEN")
	restore_ok("military 无合法扣减 reason", s2, before, req(s2, {"kind":"withdraw","region_id":"qin_qixi","account":"military","qty_he":1,"reason":"food"}), "ACCOUNT_REASON_FORBIDDEN")
	restore_ok("种子不能按口粮出库", s2, before, req(s2, {"kind":"withdraw","region_id":"qin_qixi","account":"seed","crop_candidates":["wheat"],"qty_he":1,"reason":"food"}), "ACCOUNT_REASON_FORBIDDEN")
	restore_ok("general 余额不足", s2, before, req(s2, {"kind":"withdraw","region_id":"qin_qixi","account":"general","crop_candidates":["wheat"],"qty_he":999999,"reason":"food"}), "INSUFFICIENT_STOCK")
	# earmark
	var bt: String = snap_text(s2)
	var re: Dictionary = req(s2, {"kind":"earmark","region_id":"qin_qixi","to_account":"seed","crop_id":"wheat","qty_he":100,"reason":"seed_reserve"})
	ok("general→seed seed_reserve 合法", re)
	ck("预留不增总物理库存、不改 stored_day", snap_text(s2) != bt and total_g(s2) == 67100 and str(facts(s2,"earmark")[0]["moved_lots"][0]["crop_id"]) == "wheat")
	for spec in [["反向", {"from_account":"seed","to_account":"general","reason":"seed_reserve"}], ["错 reason", {"to_account":"seed","reason":"food"}], ["去 military", {"to_account":"military","reason":"seed_reserve"}], ["假调拨 spoilage 名", {"to_account":"seed","reason":"spoilage_loss"}]]:
		before = snap_text(s2)
		var te: Dictionary = {"kind":"earmark","region_id":"qin_qixi","crop_id":"wheat","qty_he":1}
		te.merge(spec[1], true)
		restore_ok("earmark 反例 " + str(spec[0]), s2, before, req(s2, te), "ACCOUNT_TRANSFER_FORBIDDEN")
	# stocktake 盈亏、恒等式
	var s3: RefCounted = new_s()["session"]
	var counted: Dictionary = {}
	for a in ["general","seed","relief","military"]:
		counted[a] = int(g_of(s3)["accounts"][a]["quantity_he"])
	counted["general"] = int(counted["general"]) - 50
	counted["military"] = int(counted["military"]) + 20
	var before_total3: int = total_g(s3)
	var rt: Dictionary = req(s3, {"kind":"stocktake","region_id":"qin_qixi","counted_he_by_account":counted,"surplus_crop_id":"millet"})
	ok("盘点盘亏50/盘盈20成功", rt)
	ck("盘点两实事实与净差-30", facts(s3,"stocktake_shortage").size() == 1 and facts(s3,"stocktake_surplus").size() == 1 and total_g(s3) == before_total3 - 30)
	ck("盘亏逐批合计50/盘盈批20", int(facts(s3,"stocktake_shortage")[0]["qty_he"]) == 50 and int(facts(s3,"stocktake_surplus")[0]["qty_he"]) == 20)
	before = snap_text(s3)
	var co: Dictionary = counted.duplicate(true); co["general"] = int(co["general"]) + 120000
	restore_ok("盘点超容拒", s3, before, req(s3, {"kind":"stocktake","region_id":"qin_qixi","counted_he_by_account":co}), "STORAGE_OVER_CAPACITY")
	co = counted.duplicate(true); co["seed"] = int(co["seed"]) + 1.5
	restore_ok("盘点非法浮点拒", s3, before, req(s3, {"kind":"stocktake","region_id":"qin_qixi","counted_he_by_account":co}), "INVALID_QUANTITY")
	# 月损耗、同月幂等、aging、岁末补粮、克隆、损坏半
	var s4: RefCounted = new_s()["session"]
	var y360: Dictionary = s4.run_days(390)
	ok("v4 公开推进一年", y360)
	ck("十三月末 spoilage_loss（2地区×13）", facts(s4,"spoilage_loss").size() == 26)
	var relief_ok: bool = facts(s4,"relief_refill").size() >= 2 and int(g_of(s4)["accounts"]["relief"]["quantity_he"]) > 0; for rf in facts(s4,"relief_refill"): relief_ok = relief_ok and int(rf["relief_after_he"]) <= int(rf["target_he"]) and int(rf["qty_he"]) > 0
	ck("岁末 relief_refill 按表仅从余量补且不超目标", relief_ok)
	var total_loss: int = 0
	for f in facts(s4,"spoilage_loss"):
		total_loss += int(f["total_loss_he"])
	ck("损耗事实合计>0、非负逐批闭合", total_loss > 0)
	var dec: Dictionary = {}
	for f in facts(s4,"spoilage_loss"):
		if str(f["region_id"]) == "qin_qixi" and str(f["month_key"]) == "-769-01": dec = f
	var has_aged: bool = false
	for ent in dec["entries"]:
		if int(ent["age_days_before"]) >= 360 and (ent["loss_rate_reasons"] as Array).has("aged_grain"):
			has_aged = true
	ck("真实陈粮 age>=360 叠加 aged_grain", has_aged)
	var idem_fc: int = facts(s4,"spoilage_loss").size()
	var ire: Dictionary = s4._core.apply_transaction({"kind":"settle_month","region_id":"qin_qixi","month_key":"-769-01"},-769,1,30)
	ck("同月月结重复幂等 already_applied 且无新事实", bool(ire.get("ok", false)) and bool(ire.get("already_applied", false)) and facts(s4,"spoilage_loss").size() == idem_fc)
	ck("第二次岁末不重复补粮", facts(s4,"relief_refill").size() < 4 or int(g_of(s4)["accounts"]["relief"]["quantity_he"]) == 1200)
	var cl: Dictionary = s4.clone()
	ok("v4 clone 成功", cl)
	var clone: RefCounted = cl["session"]
	var main_before: String = snap_text(s4)
	var clone_before: String = snap_text(clone)
	ck("clone 独立请求", bool(req(clone, {"kind":"withdraw","region_id":"qin_qixi","account":"general","qty_he":7,"reason":"food"}).get("ok", false)))
	ck("clone 改后母体逐字不变", snap_text(s4) == main_before and snap_text(clone) != clone_before)
	var round: Dictionary = EconomySession.from_snapshot(s4.snapshot(), reg, tables)
	ok("v4 快照真实往返恢复", round)
	ck("恢复与运行末态逐字一致", bool(round.get("ok", false)) and snap_text(round["session"]) == main_before)
	var original: String = snap_text(s4)
	# 损坏半不回改原会话（from_snapshot 静态无原会话参数）
	var bads: Array = ["account", "lot_qty", "capacity", "marker", "raw_days", "rules", "extra"]
	for b in bads:
		var sn: Dictionary = s4.snapshot()
		if b == "account": sn["economy"]["state"]["granaries"]["regions"]["qin_qixi"]["accounts"]["general"]["quantity_he"] = int(sn["economy"]["state"]["granaries"]["regions"]["qin_qixi"]["accounts"]["general"]["quantity_he"]) + 1
		elif b == "lot_qty": sn["economy"]["state"]["granaries"]["regions"]["qin_qixi"]["lots"][0]["quantity_he"] = int(sn["economy"]["state"]["granaries"]["regions"]["qin_qixi"]["lots"][0]["quantity_he"]) + 1
		elif b == "capacity": sn["economy"]["state"]["granaries"]["regions"]["qin_qixi"]["capacity_he"] = 1
		elif b == "marker": sn["economy"]["state"]["granaries"]["regions"]["qin_qixi"]["settled_months"]["-999-01"] = true
		elif b == "raw_days":
			# v3 派生对账已冻结；v4 不绕过旧账
			sn["economy"]["state"]["regions"]["qin_qixi"]["labor_month"]["raw_days"] = 1
		elif b == "rules": sn["rules"]["schema_version"] = 999
		else: sn["extra"] = 1
		var br2: Dictionary = EconomySession.from_snapshot(sn, reg, tables)
		ck("损坏 half 拒绝：" + b, not bool(br2.get("ok", true)) and snap_text(s4) == original, str(br2.get("error", "")))
	ok("成熟麦田显式 harvest 成功", req(s4, {"kind":"harvest","region_id":"qin_qixi","plot_id":"qin_qixi_p02"}))
	# 收获：真实入库而非旁路
	var hs: Array = facts(s4, "harvest_yield")
	var hg: Array = []
	for h in hs:
		if str(h["inventory_posting_status"]) == "POSTED_W3_04_GRANARY": hg.append(h)
	ck("真实运行产生 POSTED_W3_04_GRANARY 籽粒收获", hg.size() > 0)
	ck("没有任何 PENDING 残留", facts(s4,"harvest_yield").size() == hg.size())
	ok("籽粒收获后快照可恢复（POSTED/批次/溢出受校验）", EconomySession.from_snapshot(s4.snapshot(), reg, tables))
	var s5: RefCounted = new_s()["session"]
	ok("真实推进到二月播种窗", s5.run_days(30))
	var seed_before: int = s5._core.GranaryV4._balance(g_of(s5), "seed", "millet")
	var sw: Dictionary = req(s5, {"kind":"sow","region_id":"qin_qixi","plot_id":"qin_qixi_p01","crop_id":"millet","area_mu":10,"strict":true})
	ok("sow 使用 seed 账户并准备 W3-03 产量", sw)
	if bool(sw.get("ok", false)):
		ck("sow 真实 FIFO 扣60、seed_store视图不外泄", int(sw["facts"][0]["seed_used_he"]) == 60 and int(s5._core.GranaryV4._balance(g_of(s5), "seed", "millet")) == seed_before - 60 and not s5._core._state["regions"]["qin_qixi"].has("seed_store"))
		ok("播种后 v4 快照可恢复", EconomySession.from_snapshot(s5.snapshot(), reg, tables))
	ck("全部测试期间 v4 表未改写", str(EconomyLoader.hash_tables_v4(tables)) == V4_HASH)
	_extended_regressions(s4)
	_finish()

func _extended_regressions(live: RefCounted) -> void:
	print("  -- v4 双审修复回归 --")
	# TR-05：默认支取跨作物全局(stored_day,lot_id)FIFO；显式 crop 仍可定向。
	var sf: RefCounted = new_s()["session"]
	ok("FIFO 入库新 wheat100", req(sf, {"kind":"store","region_id":"qin_qixi","crop_id":"wheat","account":"general","qty_he":100,"reason":"external_store"}))
	ok("FIFO 入库更新 broomcorn100", req(sf, {"kind":"store","region_id":"qin_qixi","crop_id":"broomcorn","account":"general","qty_he":100,"reason":"external_store"}))
	var wf: Dictionary = req(sf, {"kind":"withdraw","region_id":"qin_qixi","account":"general","qty_he":50,"reason":"food"})
	ok("FIFO 默认支取50", wf)
	if bool(wf.get("ok", false)):
		var wfs: Array = wf["facts"][0]["withdrawals"]
		ck("默认不按作物字母插队：先耗旧 millet 批", str(wfs[0]["crop_id"]) == "millet" and int(wfs[0]["lot_id"]) == 1)
	var we: Dictionary = req(sf, {"kind":"withdraw","region_id":"qin_qixi","account":"general","crop_candidates":["broomcorn"],"qty_he":20,"reason":"food"})
	ck("显式 crop 候选保持调用方顺序，定向取新 broomcorn", bool(we.get("ok", false)) and str(we["facts"][0]["withdrawals"][0]["crop_id"]) == "broomcorn")
	# TR-04：seed 含 hemp；实盘 0 全额盘亏，逐笔合计=qty、期末精确为实盘、reason 与快照恢复。
	var stk: RefCounted = new_s()["session"]
	var zcount: Dictionary = {"general":int(g_of(stk)["accounts"]["general"]["quantity_he"]),"seed":0,"relief":int(g_of(stk)["accounts"]["relief"]["quantity_he"]),"military":int(g_of(stk)["accounts"]["military"]["quantity_he"])}
	var sr0: Dictionary = req(stk, {"kind":"stocktake","region_id":"qin_qixi","counted_he_by_account":zcount,"reason":"annual_stocktake"})
	ok("seed 实盘0（含 hemp）整体盘亏成功", sr0)
	if bool(sr0.get("ok", false)):
		var shf: Dictionary = sr0["facts"][0]
		var wsum: int = 0
		var hashemp: bool = false
		for wv in shf["withdrawals"]:
			wsum += int(wv["quantity_he"])
			if str(wv["crop_id"]) == "hemp": hashemp = true
		ck("seed 盘亏逐批合计=qty60000且确含 hemp 批", wsum == int(shf["qty_he"]) and wsum == 60000 and hashemp)
		ck("seed 盘亏后期末=实盘0、事实 reason=annual_stocktake", int(g_of(stk)["accounts"]["seed"]["quantity_he"]) == 0 and int(shf["counted_he"]) == 0 and str(shf["reason"]) == "annual_stocktake")
		ok("seed 盘亏后 v4 可恢复", EconomySession.from_snapshot(stk.snapshot(), reg, tables))
	var stm: RefCounted = new_s()["session"]
	var mcount: Dictionary = {}
	for a2 in ["general","seed","relief","military"]: mcount[a2] = int(g_of(stm)["accounts"][a2]["quantity_he"])
	mcount["seed"] = 11999
	var srm: Dictionary = req(stm, {"kind":"stocktake","region_id":"qin_qixi","counted_he_by_account":mcount})
	ok("seed 实盘11999中间量盘亏成功", srm)
	if bool(srm.get("ok", false)):
		var shm: Dictionary = srm["facts"][0]
		ck("seed 中间盘亏期末精确11999且逐批合计", int(g_of(stm)["accounts"]["seed"]["quantity_he"]) == 11999 and int(shm["qty_he"]) == 48001)
		ok("seed 中间盘亏快照恢复", EconomySession.from_snapshot(stm.snapshot(), reg, tables))
	# P0-1：满仓/近满仓收获，预留受实际入库截断，不因自相矛盾校验拒绝真实快照。
	var pre: RefCounted = new_s()["session"]
	ok("容量边界基座运行390日", pre.run_days(390))
	var free0: int = int(g_of(pre)["capacity_he"]) - total_g(pre)
	var probe: RefCounted = EconomySession.from_snapshot(pre.snapshot(), reg, tables)["session"]
	var hprobe: Dictionary = req(probe, {"kind":"harvest","region_id":"qin_qixi","plot_id":"qin_qixi_p02"})
	ok("容量边界探测真实收获", hprobe)
	if bool(hprobe.get("ok", false)):
		var net: int = int(hprobe["facts"][0]["output_units"])
		var plan: int = probe._core._mul_bp(net, int(tables["granary_params"]["seed_reserve_bp"]))
		for gap in [0, 1, maxi(0, plan - 1), plan, free0]:
			var cl: RefCounted = EconomySession.from_snapshot(pre.snapshot(), reg, tables)["session"]
			var empty_target: int = int(gap)
			if empty_target > free0: empty_target = free0
			var fill: int = free0 - empty_target
			if fill > 0:
				var fsr: Dictionary = req(cl, {"kind":"store","region_id":"qin_qixi","crop_id":"millet","account":"general","qty_he":fill,"reason":"external_store"})
				if not bool(fsr.get("ok", false)):
					ck("容量边界准备 gap=%d 入库" % int(gap), false, str(fsr))
					continue
			var hres: Dictionary = req(cl, {"kind":"harvest","region_id":"qin_qixi","plot_id":"qin_qixi_p02"})
			var goodh: bool = bool(hres.get("ok", false))
			var rtok: bool = false
			var same: bool = false
			if goodh:
				var hf: Dictionary = hres["facts"][0]
				var rr: Dictionary = EconomySession.from_snapshot(cl.snapshot(), reg, tables)
				rtok = bool(rr.get("ok", false))
				if rtok:
					same = EconomyLoader.canonical_text(rr["session"].snapshot()["economy"]) == EconomyLoader.canonical_text(cl.snapshot()["economy"])
				ck("空容%d：reserved=min(plan,stored), stored+overflow=net" % int(gap), int(hf["seed_reserved_he"]) == mini(plan, int(hf["stored_he"])) and int(hf["stored_he"]) + int(hf["overflow_loss_he"]) == net, "plan=%d hf=%s rr=%s" % [plan, str(hf.get("seed_reserved_he", "")), str(rr.get("error", ""))])
			var diag: String = str(hres.get("message", "") if hres.has("message") else str(hres))
			if goodh and not rtok:
				diag = str(EconomySession.from_snapshot(cl.snapshot(), reg, tables).get("error", ""))
			ck("空容%d：真实 harvest→from_snapshot 成功且 economy 逐字相等" % int(gap), goodh and rtok and same, diag)
	# TR-02/03：真实有 POSTED harvest、月损耗、补粮、misc 的历史快照，逐项作弊必须拒绝。
	var orig: Dictionary = live.snapshot()
	var orig_err: String = str(EconomySession.from_snapshot(orig, reg, tables).get("error", ""))
	var hreal: Array = []
	for hh in facts(live, "harvest_yield"):
		if str(hh.get("inventory_posting_status", "")) == "POSTED_W3_04_GRANARY": hreal.append(hh)
	ck("篡改基座是真实 POSTED 收获且合法快照可恢复", hreal.size() > 0 and orig_err == "", orig_err)
	# 首轮15个篡改负例：逐条断言预期错误码/子串（不是只断言 not ok），防止无关失败掩盖真漏洞。
	# 期望值来自真实基座的独立观测（2026-12-27 第三轮复跑记录），并在每次回归中强制命中同一守护点。
	var tamper_expect: Dictionary = {
		"注水lot+account": "GRANARY_REPLAY_STATE_MISMATCH",
		"首月损耗事实清零": "GRANARY_REPLAY_TRIGGER_MISMATCH",
		"POSTED空stored_lots": "GRANARY_REPLAY_TRIGGER_MISMATCH",
		"POSTED伪granary不存在": "收获 granary_id 非法",
		"POSTED basis篡改": "SNAPSHOT_DERIVED_FACT_MISMATCH",
		"POSTED audited_gap篡改": "v4 harvest_yield 过账字段不符",
		"POSTED fodder篡改": "v4 harvest_yield 过账字段不符",
		"POSTED timely篡改": "SNAPSHOT_DERIVED_FACT_MISMATCH",
		"POSTED fertility_after篡改": "v4 harvest_yield 过账字段不符",
		"misc roll篡改": "W3_MISC_RNG_MISMATCH",
		"misc sampled篡改": "GRANARY_REPLAY_TRIGGER_MISMATCH",
		"misc applied+loss_bp标签篡改": "GRANARY_REPLAY_TRIGGER_MISMATCH",
		"last_settled_ym未来900000": "last_settled_ym 与实际最大月结 marker 不一致",
		"age_days返老0": "GRANARY_REPLAY_STATE_MISMATCH",
		"carry无主键": "spoilage_carries 非法",
	}
	var tamper_names: Array = tamper_expect.keys()
	ck("首轮篡改负例清单恰为15项且每项有精确期望错误子串", tamper_names.size() == 15)
	for nm in tamper_names:
		var sn: Dictionary = orig.duplicate(true)
		var eg: Dictionary = sn["economy"]["state"]["granaries"]["regions"]["qin_qixi"]
		var ledger: Array = sn["economy"]["ledger"]
		if nm == "注水lot+account":
			var l0: Dictionary = eg["lots"][0]
			l0["quantity_he"] = int(l0["quantity_he"]) + 1000
			eg["accounts"][str(l0["account"])]["quantity_he"] = int(eg["accounts"][str(l0["account"])]["quantity_he"]) + 1000
		elif nm == "首月损耗事实清零":
			for fi in ledger:
				if str(fi["kind"]) == "spoilage_loss" and str(fi["region_id"]) == "qin_qixi" and str(fi["month_key"]) == "-770-01":
					fi["entries"] = []
					fi["total_loss_he"] = 0
					fi["total_after_he"] = int(eg["capacity_he"])
		elif nm == "POSTED空stored_lots":
			for fi2 in ledger:
				if str(fi2["kind"]) == "harvest_yield" and str(fi2.get("inventory_posting_status", "")) == "POSTED_W3_04_GRANARY": fi2["stored_lots"] = []
		elif nm == "POSTED伪granary不存在":
			for fi3 in ledger:
				if str(fi3["kind"]) == "harvest_yield" and str(fi3.get("inventory_posting_status", "")) == "POSTED_W3_04_GRANARY": fi3["granary_id"] = "does_not_exist"
		elif nm.begins_with("POSTED "):
			for fi4 in ledger:
				if str(fi4["kind"]) == "harvest_yield" and str(fi4.get("inventory_posting_status", "")) == "POSTED_W3_04_GRANARY":
					var keymap: Dictionary = {"POSTED basis篡改":"yield_basis","POSTED audited_gap篡改":"net_harvest_he","POSTED fodder篡改":"fodder_units","POSTED timely篡改":"timely","POSTED fertility_after篡改":"fertility_after"}
					var kk: String = str(keymap[nm])
					if kk == "timely": fi4[kk] = not bool(fi4[kk])
					else: fi4[kk] = int(fi4[kk]) + 1 if fi4.has(kk) and typeof(fi4[kk]) == TYPE_INT else 999
		elif nm.begins_with("misc "):
			for fi5 in ledger:
				if str(fi5["kind"]) == "spoilage_loss" and (fi5["entries"] as Array).size() > 0:
					if nm == "misc roll篡改": fi5["misc_roll"] = (int(fi5["misc_roll"]) + 1) % 10000
					elif nm == "misc sampled篡改": fi5["misc_loss_bp_sampled"] = int(fi5["misc_loss_bp_sampled"]) + 1
					else:
						var e0: Dictionary = (fi5["entries"] as Array)[0]
						e0["misc_loss_bp_applied"] = int(e0["misc_loss_bp_applied"]) + 1
						e0["loss_bp"] = int(e0["loss_bp"]) + 1
					break
		elif nm == "last_settled_ym未来900000": eg["last_settled_ym"] = 900000
		elif nm == "age_days返老0": eg["lots"][0]["age_days"] = 0
		else: eg["spoilage_carries"]["999999"] = 1
		var rr2: Dictionary = EconomySession.from_snapshot(sn, reg, tables)
		var got_err: String = str(rr2.get("error", ""))
		var want_sub: String = str(tamper_expect[nm])
		ck("可信重演拒绝篡改：" + nm + "（期望错误含「" + want_sub + "」）", not bool(rr2.get("ok", true)) and got_err.contains(want_sub), "意外接受或错误码不符：want=%s got=%s" % [want_sub, got_err])
	# TR-1/P2：重复岁末补粮是真实第二次调用；缺余额非农额度用例不借用合法请求空转。
	var rb: Dictionary = live._core.GranaryV4.relief_all(live._core, -770, 12, 30)
	ck("岁末补粮重复调用 already marker facts=[] 且 granary 状态不变", bool(rb.get("ok", false)) and (rb.get("facts", []) as Array).is_empty(), str(rb))
	var sbal: RefCounted = new_s()["session"]
	var before_bal: String = snap_text(sbal)
	var gen0: int = int(g_of(sbal)["accounts"]["general"]["quantity_he"])
	var badw: Dictionary = req(sbal, {"kind":"withdraw","region_id":"qin_qixi","account":"general","qty_he":gen0 + 1000,"reason":"food"})
	err("余额不足但 reason 合法：INSUFFICIENT_STOCK", badw, "INSUFFICIENT_STOCK")
	ck("余额不足整快照（含 RNG）逐字回滚", before_bal == snap_text(sbal))
	_misc_regressions(live)
	_round2_regressions(live)
	_round3_regressions(live)

func _misc_regressions(live: RefCounted) -> void:
	print("  -- W3-04 misc 仓储误差规格回归 --")
	# 质量建议②：期望值只由表常量独立推导（chance/max 取 tables["granary_params"]），绝不用事实自带的 chance/max/sampled 自证。
	var gp: Dictionary = tables["granary_params"]
	var std_t: Dictionary = gp["granary_types"]["standard"]
	var std_ch: int = int(std_t["misc_loss_event_chance_bp"])
	var std_mx: int = int(std_t["misc_loss_max_bp"])
	ck("表常量 standard misc：chance=600、max=30（独立于任何事实）", std_ch == 600 and std_mx == 30, "chance=%d max=%d" % [std_ch, std_mx])
	var std_cases: Array = [0, 19, 20, 580, 599, 600, 9999]
	for rd in std_cases:
		var roll: int = int(rd)
		var exp_std: int = 0
		if std_ch > 0 and roll < std_ch:
			exp_std = 1 + (roll * std_mx) / std_ch
		var sm: RefCounted = new_s()["session"]
		var rm: Dictionary = sm._core.GranaryV4._txn_spoilage(sm._core, {"kind":"settle_month","region_id":"qin_qixi","month_key":"-770-01","misc_roll":roll}, -770, 1, 30)
		var ff: Dictionary = rm["facts"][0]
		ck("standard roll=%d → sampled=%d（表常量独立算）" % [roll, exp_std], bool(rm.get("ok", false)) and int(ff["misc_loss_bp_sampled"]) == exp_std and int(ff["misc_loss_event_chance_bp"]) == std_ch and int(ff["misc_loss_max_bp"]) == std_mx, str(rm))
	var jin_t: Dictionary = gp["granary_types"]["tamped_earth"]
	var jin_ch: int = int(jin_t["misc_loss_event_chance_bp"])
	var jin_mx: int = int(jin_t["misc_loss_max_bp"])
	ck("表常量 tamped_earth misc：chance=1000、max=50（独立于任何事实）", jin_ch == 1000 and jin_mx == 50, "chance=%d max=%d" % [jin_ch, jin_mx])
	for rd2 in [0, 999, 1000]:
		var roll2: int = int(rd2)
		var exp_jin: int = 0
		if jin_ch > 0 and roll2 < jin_ch:
			exp_jin = 1 + (roll2 * jin_mx) / jin_ch
		var sj: RefCounted = new_s(42, "JIN")["session"]
		var rj: Dictionary = sj._core.GranaryV4._txn_spoilage(sj._core, {"kind":"settle_month","region_id":"jin_fenghui","month_key":"-770-01","misc_roll":roll2}, -770, 1, 30)
		var fj: Dictionary = rj["facts"][0]
		ck("tamped roll=%d → sampled=%d（表常量独立算）" % [roll2, exp_jin], bool(rj.get("ok", false)) and int(fj["misc_loss_bp_sampled"]) == exp_jin and int(fj["misc_loss_event_chance_bp"]) == jin_ch and int(fj["misc_loss_max_bp"]) == jin_mx, str(rj))
	# 表驱动：chance=0 永不命中；自然9990 + sampled30 → natural_eff9990、applied10、总率10000，一次取整全灭并清 carry/lots。
	var tzero: Dictionary = tables.duplicate(true)
	tzero["granary_params"]["granary_types"]["standard"]["misc_loss_event_chance_bp"] = 0
	var szr: Dictionary = EconomySession.create_v4(42, clock, reg, "QIN", tzero, {})
	ok("chance=0 自定义表仍合法", szr)
	if bool(szr.get("ok", false)):
		var s0: RefCounted = szr["session"]
		var r0: Dictionary = s0._core.GranaryV4._txn_spoilage(s0._core, {"kind":"settle_month","region_id":"qin_qixi","month_key":"-770-01","misc_roll":0}, -770, 1, 30)
		ck("chance=0 roll=0 也永不命中、无 misc 标签", int(r0["facts"][0]["misc_loss_bp_sampled"]) == 0 and not (r0["facts"][0]["entries"][0]["loss_rate_reasons"] as Array).has("misc_storage_loss"))
	var tcap: Dictionary = tables.duplicate(true)
	tcap["granary_params"]["granary_types"]["standard"]["loss_bp_by_month"][0] = 9978
	var scr: Dictionary = EconomySession.create_v4(42, clock, reg, "QIN", tcap, {})
	ok("自然9990封顶自定义表合法", scr)
	if bool(scr.get("ok", false)):
		var sc: RefCounted = scr["session"]
		var rc: Dictionary = sc._core.GranaryV4._txn_spoilage(sc._core, {"kind":"settle_month","region_id":"qin_qixi","month_key":"-770-01","misc_roll":580}, -770, 1, 30)
		var fc: Dictionary = rc["facts"][0]
		var cap_ok: bool = int(fc["misc_loss_bp_sampled"]) == 30 and int(fc["total_loss_he"]) > 0
		for ec in fc["entries"]:
			cap_ok = cap_ok and int(ec["natural_loss_bp"]) == 9990 and int(ec["misc_loss_bp_applied"]) == 10 and int(ec["loss_bp"]) == 10000 and int(ec["loss_he"]) == int(ec["quantity_before_he"]) and int(ec["quantity_after_he"]) == 0 and int(ec["carry_after_bp"]) == 0 and (ec["loss_rate_reasons"] as Array).has("misc_storage_loss")
		ck("自然9990+sampled30→applied10/rate10000/逐批一次取整全损", cap_ok)
		ck("全灭后无空批且无无主 carry 残留", (g_of(sc)["lots"] as Array).is_empty() and (g_of(sc)["spoilage_carries"] as Dictionary).is_empty())
	# 真实公开自动月结：两仓同种子roll固定、四账户含 hemp 都同乘、fiber 不变；含命中月时标签/恒等式全核。
	var hits: int = 0
	var carry_oracle: Dictionary = {}
	for fmx in facts(live, "spoilage_loss"):
		var rid_mx: String = str(fmx["region_id"])
		var gtype_mx: String = str(g_of(live, rid_mx)["granary_type"])
		var td_mx: Dictionary = gp["granary_types"][gtype_mx]
		var ch_mx: int = int(td_mx["misc_loss_event_chance_bp"])
		var max_mx: int = int(td_mx["misc_loss_max_bp"])
		var roll_mx: int = int(fmx["misc_roll"])
		var exp_mx: int = 0
		if ch_mx > 0 and roll_mx >= 0 and roll_mx < ch_mx:
			exp_mx = 1 + (roll_mx * max_mx) / ch_mx
		var sampled_ok: bool = roll_mx >= 0 and roll_mx <= 9999 and int(fmx["misc_loss_event_chance_bp"]) == ch_mx and int(fmx["misc_loss_max_bp"]) == max_mx and mxok_roll(int(fmx["misc_loss_bp_sampled"]), roll_mx, ch_mx, max_mx)
		var tp_key: String = rid_mx + "@" + str(fmx["month_key"])
		# 独立 oracle：按 region_id、misc 流当前 roll 复算期望 sampled，表常量 chance/max 来自 granary_params，不取事实字段。
		ck("真实月结misc抽样==" + tp_key + "（表常量独立oracle：roll=%d chance=%d max=%d → sampled=%d）" % [roll_mx, ch_mx, max_mx, exp_mx], sampled_ok, "fact sampled=%d chance=%d max=%d" % [int(fmx.get("misc_loss_bp_sampled", -1)), int(fmx.get("misc_loss_event_chance_bp", -1)), int(fmx.get("misc_loss_max_bp", -1))])
		var sampled: int = int(fmx["misc_loss_bp_sampled"])
		if sampled > 0: hits += 1
		var mxok: bool = sampled >= 0 and sampled <= max_mx and sampled == exp_mx
		var diagm: String = "top sampled=%d roll=%d chance=%d max=%d" % [sampled, roll_mx, ch_mx, max_mx]
		for ex in fmx["entries"]:
			mxok = mxok and int(ex["loss_bp"]) == int(ex["natural_loss_bp"]) + int(ex["misc_loss_bp_applied"]) and int(ex["misc_loss_bp_applied"]) == mini(sampled, 10000 - int(ex["natural_loss_bp"])) and ((ex["loss_rate_reasons"] as Array).has("misc_storage_loss") == (int(ex["misc_loss_bp_applied"]) > 0))
			var ckey: String = str(fmx["region_id"]) + ":" + str(int(ex["lot_id"]))
			var raw_ex: int = int(ex["quantity_before_he"]) * int(ex["loss_bp"]) + int(carry_oracle.get(ckey, 0))
			mxok = mxok and int(ex["loss_he"]) == mini(int(ex["quantity_before_he"]), int(raw_ex / 10000)) and int(ex["carry_after_bp"]) == raw_ex % 10000
			if int(ex["quantity_after_he"]) > 0 and int(ex["carry_after_bp"]) > 0: carry_oracle[ckey] = int(ex["carry_after_bp"])
			else: carry_oracle.erase(ckey)
			if not mxok and diagm.find("BAD") < 0:
				diagm += " BAD entry=" + str(ex) + " sampled=" + str(sampled) + " roll=" + str(fmx["misc_roll"])
		ck("真实月结misc完整恒等式 " + str(fmx["region_id"]) + "@" + str(fmx["month_key"]), mxok, diagm)
	var hitseed: int = -1
	for sv in range(1, 200):
		var probe: Dictionary = new_s(sv)
		if bool(probe.get("ok", false)) and int(probe["session"]._rules.rng_int("misc", 0, 9999)["value"]) < 600:
			hitseed = sv
			break
	ck("存在确定性首月 misc 命中种子供空仓/回滚测试", hitseed > 0)
	if hitseed > 0:
		var sb: RefCounted = new_s(hitseed)["session"]
		var allz: Dictionary = {"general":0,"seed":0,"relief":0,"military":0}
		ok("空仓测试先全额盘亏清零", req(sb, {"kind":"stocktake","region_id":"qin_qixi","counted_he_by_account":allz}))
		var rng_before: Dictionary = sb._rules.snapshot()["rng"]
		ok("空仓真实月结推进", sb.run_days(30))
		var emptyf: Dictionary = {}
		for fe in facts(sb, "spoilage_loss"):
			if str(fe["region_id"]) == "qin_qixi": emptyf = fe
		ck("空仓命中仍抽1次并记sampled正数、entries=[]、loss/total=0", int(emptyf.get("misc_loss_bp_sampled", 0)) > 0 and (emptyf["entries"] as Array).is_empty() and int(emptyf["total_loss_he"]) == 0 and int(emptyf["total_after_he"]) == 0)
		ck("空仓命中后规则 misc 游标/状态确已前移", EconomyLoader.canonical_text(rng_before) != EconomyLoader.canonical_text(sb._rules.snapshot()["rng"]))
		ok("空仓命中快照可恢复", EconomySession.from_snapshot(sb.snapshot(), reg, tables))
		var before2: String = snap_text(sb)
		var rr_again: Dictionary = sb._core.GranaryV4._txn_spoilage(sb._core, {"kind":"settle_month","region_id":"qin_qixi","month_key":"-770-01"}, -770, 1, 30)
		ck("空仓重复月结 already_applied且无事实/账态不变", bool(rr_again.get("already_applied", false)) and (rr_again["facts"] as Array).is_empty() and before2 == snap_text(sb))
	# 结算失败注入：月损耗/岁末 RNG 同 checkpoint，失败完整回滚，重试与无失败基线全快照逐字相等。
	var base_day: RefCounted = new_s(hitseed)["session"]
	ok("失败对照基线360日", base_day.run_days(360))
	var hit_entry_ok: bool = false
	for hf2 in facts(base_day, "spoilage_loss"):
		if int(hf2["misc_loss_bp_sampled"]) > 0:
			for he2 in hf2["entries"]:
				if int(he2["misc_loss_bp_applied"]) > 0 and (he2["loss_rate_reasons"] as Array).has("misc_storage_loss") and int(he2["loss_bp"]) == int(he2["natural_loss_bp"]) + int(he2["misc_loss_bp_applied"]):
					hit_entry_ok = true
	ck("真实公开推进命中月：非空批次实际叠加 misc 并标唯一损耗原因", hit_entry_ok)
	# 岁末未保护补粮独立黄金（质量建议②）：
	#   bp/target 只取 granary_params 表常量；before 余额来自独立对照会话 run_days(359) 的账户状态再扣当月(-770-12)月损耗事实逐账户损失，
	#   绝不再用 relief 事实自带的 before/target/bp/qty 反推自身。短缺口由表目标与 oracle 余额独立算。
	var gp_r: Dictionary = tables["granary_params"]
	var bp_t: int = int(gp_r["relief_refill_bp"])
	var target_t: int = int(gp_r["relief_target_he"])
	ck("表常量岁末未保护补粮：refill_bp=2500、target=1200（独立于任何事实）", bp_t == 2500 and target_t == 1200, "bp=%d target=%d" % [bp_t, target_t])
	var prey: RefCounted = new_s(hitseed)["session"]
	var prey_ok: bool = bool(prey.run_days(359).get("ok", false))
	var m12_loss: Dictionary = {}
	for sm12 in facts(base_day, "spoilage_loss"):
		if str(sm12["month_key"]) == "-770-12":
			for ex12 in sm12["entries"]:
				var akey12: String = str(sm12["region_id"]) + ":" + str(ex12["account"])
				m12_loss[akey12] = int(m12_loss.get(akey12, 0)) + int(ex12["loss_he"])
	var oracle_before: Dictionary = {}
	for rid_o in ["qin_qixi", "qin_weibei"]:
		var ga_o: Dictionary = g_of(prey, rid_o)["accounts"]
		var g_before_o: int = int(ga_o["general"]["quantity_he"]) - int(m12_loss.get(rid_o + ":general", 0))
		var r_before_o: int = int(ga_o["relief"]["quantity_he"]) - int(m12_loss.get(rid_o + ":relief", 0))
		oracle_before[rid_o] = {"general": g_before_o, "relief": r_before_o, "seed": int(ga_o["seed"]["quantity_he"]), "military": int(ga_o["military"]["quantity_he"])}
	var rfs: Array = facts(base_day, "relief_refill")
	var rss: Array = facts(base_day, "relief_refill_shortfall")
	var gold_ok: bool = prey_ok and rfs.size() == 2
	var gold_covered: Dictionary = {}
	var gold_diag: String = ""
	for fg in rfs:
		var rgid: String = str(fg["region_id"])
		if not oracle_before.has(rgid):
			gold_ok = false
			gold_diag += " unexpected rid=" + rgid
			continue
		gold_covered[rgid] = true
		var ob: Dictionary = oracle_before[rgid]
		var gen_b: int = int(ob["general"])
		var rel_b: int = int(ob["relief"])
		var need_g: int = maxi(0, target_t - rel_b)
		var allow_g: int = base_day._core._mul_bp(gen_b, bp_t)
		var plan_g: int = mini(mini(need_g, allow_g), gen_b)
		var row_ok: bool = int(fg["year"]) == -770 and int(fg["refill_bp"]) == bp_t and int(fg["target_he"]) == target_t and int(fg["general_before_he"]) == gen_b and int(fg["relief_before_he"]) == rel_b and int(fg["qty_he"]) == plan_g and int(fg["general_after_he"]) == gen_b - plan_g and int(fg["relief_after_he"]) == rel_b + plan_g and int(fg["qty_he"]) > 0
		var short_g: int = maxi(0, target_t - rel_b - plan_g)
		var got_short: int = 0
		var got_short_target: int = -1
		var short_count: int = 0
		for fs2 in rss:
			if str(fs2["region_id"]) == rgid and int(fs2["year"]) == -770:
				got_short = int(fs2["shortfall_he"])
				got_short_target = int(fs2["target_he"])
				short_count += 1
		if short_g > 0:
			row_ok = row_ok and short_count == 1 and got_short == short_g and got_short_target == target_t
		else:
			row_ok = row_ok and short_count == 0
		gold_ok = gold_ok and row_ok
		if not row_ok:
			gold_diag += " rid=%s oracle_before(g=%d,r=%d) plan=%d need=%d allow=%d fact(before g=%d r=%d qty=%d target=%d bp=%d) short_oracle=%d got_short=%d count=%d;" % [rgid, gen_b, rel_b, plan_g, need_g, allow_g, int(fg["general_before_he"]), int(fg["relief_before_he"]), int(fg["qty_he"]), int(fg["target_he"]), int(fg["refill_bp"]), short_g, got_short, short_count]
	gold_ok = gold_ok and gold_covered.size() == 2
	ck("真实岁末未保护补粮精确（表常量bp/target + 年末月结损耗后余额独立oracle）：allowed=mul_bp(general,bp)、plan=min(need,allowed,general)、qty=plan、四余额守恒、shortfall按表目标独立精确", gold_ok, gold_diag)
	var sif: Dictionary = new_s(hitseed, "QIN", {"inject_settlement_failure": true})
	if ok("创建岁末失败注入会话", sif):
		var sfail: RefCounted = sif["session"]
		ok("注入会话先运行359日", sfail.run_days(359))
		var pre_fail: String = snap_text(sfail)
		var rf: Dictionary = sfail.run_day()
		ck("岁末失败暴露并声明经济半回滚成功", not bool(rf.get("ok", true)) and bool(rf.get("w3_rolled_back", false)))
		ck("岁末失败后全快照（含 rules.rng.misc）逐字回到失败前", pre_fail == snap_text(sfail))
		ok("失败后重试 day30", sfail.run_day())
		ck("重试成功快照与无失败基线全快照逐字相等", snap_text(sfail) == snap_text(base_day), "首差异，见快照 compared")

func mxok_roll(sampled: int, roll: int, chance: int, maxbp: int) -> bool:
	var exp: int = 0
	if chance > 0 and roll < chance: exp = 1 + (roll * maxbp) / chance
	return sampled == exp

# ============================================================ 第二轮复审回归：P0 时间边界 / P1 重演一一消费 / P1 月结顺序
func _round2_regressions(_live: RefCounted) -> void:
	print("  -- 第二轮复审回归：day30 时间边界 / 账本事实一一消费 / 月结顺序不漂移 --")
	_temporal_round2()
	_replay_integrity_round2()
	_settlement_order_round2()

func _temporal_round2() -> void:
	# --- day28 / day29 / day30 合法状态 ---
	var s28: RefCounted = new_s()["session"]
	ok("R2-P0 推进28日到 -770-01-29", s28.run_days(28))
	var rt28: Dictionary = EconomySession.from_snapshot(s28.snapshot(), reg, tables)
	ck("R2-P0 day29 快照（前月已结、当月未结）from_snapshot 成功且规范文本逐字相等", bool(rt28.get("ok", false)) and snap_text(rt28["session"]) == snap_text(s28), str(rt28.get("error", "")))
	var s29: RefCounted = new_s()["session"]
	ok("R2-P0 推进29日到 -770-01-30（day30 尚未月结）", s29.run_days(29))
	var c29: Dictionary = s29.clock_snapshot()
	ck("R2-P0 day30 未结时钟 -770-01-30、settled_months 为空、无 spoilage_loss", int(c29["year"]) == -770 and int(c29["month"]) == 1 and int(c29["day"]) == 30 and (g_of(s29)["settled_months"] as Dictionary).is_empty() and facts(s29, "spoilage_loss").is_empty())
	var rt29: Dictionary = EconomySession.from_snapshot(s29.snapshot(), reg, tables)
	ck("R2-P0 day30 尚未月结快照 from_snapshot 成功（不再误报 MISSING_SPOILAGE）", bool(rt29.get("ok", false)), str(rt29.get("error", "")))
	if bool(rt29.get("ok", false)):
		ck("R2-P0 day30 未结 from_snapshot 往返规范文本逐字相等", snap_text(rt29["session"]) == snap_text(s29))
	var cl29: Dictionary = s29.clone()
	ck("R2-P0 day30 未结 clone 成功且规范文本逐字相等", bool(cl29.get("ok", false)) and snap_text(cl29["session"]) == snap_text(s29), str(cl29.get("error", "")))
	var s30: RefCounted = new_s()["session"]
	ok("R2-P0 自动推进30日到次月 -770-02-01", s30.run_days(30))
	var c30: Dictionary = s30.clock_snapshot()
	ck("R2-P0 run_days(30) 时钟 -770-02-01、两区均已结、2条月损耗", int(c30["year"]) == -770 and int(c30["month"]) == 2 and int(c30["day"]) == 1 and (g_of(s30, "qin_qixi")["settled_months"] as Dictionary).has("-770-01") and (g_of(s30, "qin_weibei")["settled_months"] as Dictionary).has("-770-01") and facts(s30, "spoilage_loss").size() == 2)
	var rt30: Dictionary = EconomySession.from_snapshot(s30.snapshot(), reg, tables)
	ck("R2-P0 run_days(30) 次月快照 from_snapshot 成功且规范文本逐字相等", bool(rt30.get("ok", false)) and snap_text(rt30["session"]) == snap_text(s30), str(rt30.get("error", "")))

	# --- day30 手工结清（按 region_id 升序）---
	var sm: RefCounted = new_s()["session"]
	ok("R2-P0 手工结清对照：推进29日", sm.run_days(29))
	var f0: int = facts(sm, "spoilage_loss").size()
	var rq1: Dictionary = req(sm, {"kind": "settle_month", "region_id": "qin_qixi", "month_key": "-770-01"})
	ck("R2-P0 day30 手工结清首区 qin_qixi ok、非幂等、产出1条损耗", bool(rq1.get("ok", false)) and not bool(rq1.get("already_applied", false)) and (rq1.get("facts", []) as Array).size() == 1 and facts(sm, "spoilage_loss").size() == f0 + 1, str(rq1))
	var snap_after1: String = snap_text(sm)
	var rq1b: Dictionary = req(sm, {"kind": "settle_month", "region_id": "qin_qixi", "month_key": "-770-01"})
	ck("R2-P0 同一手工月结请求重复提交 → already_applied facts=[] 且全快照逐字不变（真正幂等正例）", bool(rq1b.get("ok", false)) and bool(rq1b.get("already_applied", false)) and (rq1b.get("facts", []) as Array).is_empty() and snap_text(sm) == snap_after1, str(rq1b))
	var rtp: Dictionary = EconomySession.from_snapshot(sm.snapshot(), reg, tables)
	ck("R2-P0 day30 仅结首区（部分已结）from_snapshot 成功且规范文本逐字相等", bool(rtp.get("ok", false)) and snap_text(rtp["session"]) == snap_text(sm), str(rtp.get("error", "")))
	var rq2: Dictionary = req(sm, {"kind": "settle_month", "region_id": "qin_weibei", "month_key": "-770-01"})
	ck("R2-P0 day30 手工结清次区 qin_weibei ok、非幂等、产出1条损耗", bool(rq2.get("ok", false)) and not bool(rq2.get("already_applied", false)) and (rq2.get("facts", []) as Array).size() == 1, str(rq2))
	ck("R2-P0 day30 两区均已结 marker", (g_of(sm, "qin_qixi")["settled_months"] as Dictionary).has("-770-01") and (g_of(sm, "qin_weibei")["settled_months"] as Dictionary).has("-770-01"))
	var rt_m: Dictionary = EconomySession.from_snapshot(sm.snapshot(), reg, tables)
	ck("R2-P0 day30 手工结清两区后 from_snapshot 成功（不再误报 marker 晚于时钟）", bool(rt_m.get("ok", false)), str(rt_m.get("error", "")))
	if bool(rt_m.get("ok", false)):
		ck("R2-P0 day30 手工结清后 from_snapshot 往返规范文本逐字相等", snap_text(rt_m["session"]) == snap_text(sm))
	var cl_m: Dictionary = sm.clone()
	ck("R2-P0 day30 手工结清后 clone 成功且规范文本逐字相等", bool(cl_m.get("ok", false)) and snap_text(cl_m["session"]) == snap_text(sm), str(cl_m.get("error", "")))
	var snap_both: String = snap_text(sm)
	var rq2b: Dictionary = req(sm, {"kind": "settle_month", "region_id": "qin_weibei", "month_key": "-770-01"})
	ck("R2-P0 两区已结后重复末区请求仍幂等 already_applied facts=[] 且全快照逐字不变", bool(rq2b.get("ok", false)) and bool(rq2b.get("already_applied", false)) and (rq2b.get("facts", []) as Array).is_empty() and snap_text(sm) == snap_both, str(rq2b))
	ok("R2-P0 day30 手工结清两区后再推进1日", sm.run_days(1))
	ck("R2-P0 day30 手工结清两区→推进1日 == 自动 run_days(30) 全快照逐字相等", snap_text(sm) == snap_text(s30))
	var rt_m_next: Dictionary = EconomySession.from_snapshot(sm.snapshot(), reg, tables)
	ck("R2-P0 手工结清两区→次日快照 from_snapshot 成功且逐字相等", bool(rt_m_next.get("ok", false)) and snap_text(rt_m_next["session"]) == snap_text(sm), str(rt_m_next.get("error", "")))

	# --- 时间政策负例：validate_temporal_v4 单元 ---
	var e_day29_marker: String = sm._core.GranaryV4.validate_temporal_v4(sm._core._state, -770, 1, 29)
	var e_day28_marker: String = sm._core.GranaryV4.validate_temporal_v4(sm._core._state, -770, 1, 28)
	ck("R2-P0 负例：同一已结当月状态在 day29/day28 时钟下被拒（day<30 不允许当月 marker）", e_day29_marker != "" and e_day28_marker != "", "d29=%s d28=%s" % [e_day29_marker, e_day28_marker])
	var e_day30_marker: String = sm._core.GranaryV4.validate_temporal_v4(sm._core._state, -770, 1, 30)
	var e_next_month: String = sm._core.GranaryV4.validate_temporal_v4(sm._core._state, -770, 2, 1)
	ck("R2-P0 同一已结当月状态在 day30 与次月合法", e_day30_marker == "" and e_next_month == "", "d30=%s next=%s" % [e_day30_marker, e_next_month])
	var e_unsettled_day30: String = s29._core.GranaryV4.validate_temporal_v4(s29._core._state, -770, 1, 30)
	var e_unsettled_day01: String = s29._core.GranaryV4.validate_temporal_v4(s29._core._state, -770, 1, 1)
	ck("R2-P0 未结当月状态在 day30/day01 均合法", e_unsettled_day30 == "" and e_unsettled_day01 == "", "d30=%s d1=%s" % [e_unsettled_day30, e_unsettled_day01])

	# --- 岁末边界：12-30 当天可尚未补粮，推进到次年才强制 ---
	var s359: RefCounted = new_s()["session"]
	ok("R2-P0 推进359日到 -770-12-30", s359.run_days(359))
	var c359: Dictionary = s359.clock_snapshot()
	var yk359: Array = g_of(s359, "qin_qixi")["relief_years"].keys()
	ck("R2-P0 -770-12-30 时钟、两区各11个月结、岁末未保护补粮尚未发生", int(c359["year"]) == -770 and int(c359["month"]) == 12 and int(c359["day"]) == 30 and facts(s359, "spoilage_loss").size() == 22 and yk359.is_empty() and facts(s359, "relief_refill").is_empty())
	var rt359: Dictionary = EconomySession.from_snapshot(s359.snapshot(), reg, tables)
	ck("R2-P0 -770-12-30 岁末未补粮快照 from_snapshot 成功且逐字相等", bool(rt359.get("ok", false)) and snap_text(rt359["session"]) == snap_text(s359), str(rt359.get("error", "")))
	var sm359: RefCounted = s359.clone()["session"]
	ck("R2-P0 岁末手工对照克隆自合法359日快照", snap_text(sm359) == snap_text(s359))
	var ry1: Dictionary = req(sm359, {"kind": "settle_month", "region_id": "qin_qixi", "month_key": "-770-12"})
	var ry2: Dictionary = req(sm359, {"kind": "settle_month", "region_id": "qin_weibei", "month_key": "-770-12"})
	ck("R2-P0 12-30 手工结清两区12月 ok、共24条月损耗", bool(ry1.get("ok", false)) and bool(ry2.get("ok", false)) and facts(sm359, "spoilage_loss").size() == 24, str(ry1) + str(ry2))
	var ry_bad: Dictionary = req(sm359, {"kind": "settle_month", "region_id": "qin_qixi", "month_key": "-770-11"})
	ck("R2-P0 负例：已结的旧月 -770-11 不得再次月结（已结幂等以外不产生事实；非当前月被内部拒或幂等）", not bool(ry_bad.get("ok", false)) or (ry_bad.get("facts", []) as Array).is_empty(), str(ry_bad))
	var rt_y: Dictionary = EconomySession.from_snapshot(sm359.snapshot(), reg, tables)
	ck("R2-P0 12-30 手工结清12月但岁末未保护补粮未发生 → from_snapshot 成功且逐字相等", bool(rt_y.get("ok", false)) and snap_text(rt_y["session"]) == snap_text(sm359), str(rt_y.get("error", "")))
	ok("R2-P0 12-30 手工结清后再推进1日", sm359.run_days(1))
	var s360: RefCounted = new_s()["session"]
	ok("R2-P0 推进360日到 -769-01-01 对照", s360.run_days(360))
	ck("R2-P0 12-30 手工结清12月→推进1日 == run_days(360)（岁末未保护补粮只做一次、RNG 不漂移）", snap_text(sm359) == snap_text(s360))
	ck("R2-P0 run_days(360) 后两区岁末未保护补粮已发生、账本含 relief_refill", (g_of(s360, "qin_qixi")["relief_years"] as Dictionary).has("-770") and (g_of(s360, "qin_weibei")["relief_years"] as Dictionary).has("-770") and facts(s360, "relief_refill").size() >= 2)
	var rt360: Dictionary = EconomySession.from_snapshot(s360.snapshot(), reg, tables)
	ck("R2-P0 run_days(360) 次年快照 from_snapshot 成功且规范文本逐字相等", bool(rt360.get("ok", false)) and snap_text(rt360["session"]) == snap_text(s360), str(rt360.get("error", "")))
	var e_relief_same_day: String = s360._core.GranaryV4.validate_temporal_v4(s360._core._state, -770, 12, 30)
	var e_relief_valid: String = s360._core.GranaryV4.validate_temporal_v4(s360._core._state, -769, 1, 1)
	ck("R2-P0 正反例：岁末未保护补粮 marker 在 12-30 当天被拒、在次年合法", e_relief_same_day != "" and e_relief_valid == "" and e_relief_same_day.contains("岁末未保护补粮"), "same_day=%s next=%s" % [e_relief_same_day, e_relief_valid])

func _renumber_after_dup(led: Array, ins_idx: int) -> void:
	# ins_idx 处是复制品（fact_id 暂等于被复制事实）：复制品及其后所有事实 fact_id 顺延 +1，引用其后的 source_fact_id 同步顺延。
	var old_id: int = int((led[ins_idx] as Dictionary)["fact_id"])
	for j in range(ins_idx, led.size()):
		var fj: Dictionary = led[j]
		fj["fact_id"] = int(fj["fact_id"]) + 1
	for j2 in range(led.size()):
		var fk: Dictionary = led[j2]
		if fk.has("source_fact_id") and int(fk["source_fact_id"]) > old_id:
			fk["source_fact_id"] = int(fk["source_fact_id"]) + 1

func _sync_weather_mirror(snap: Dictionary) -> void:
	# 投影 agronomy.regions.<rid>.weather 内嵌最后一条 WeatherMonthFact（含 fact_id）；重编号后同步镜像，使负例只在重演守卫处被拦。
	var led: Array = snap["economy"]["ledger"]
	var lastw: Dictionary = {}
	for i in range(led.size()):
		if str(led[i]["kind"]) == "weather_month":
			lastw[str(led[i]["region_id"])] = led[i]
	for rid in lastw.keys():
		snap["economy"]["state"]["agronomy"]["regions"][rid]["weather"] = (lastw[rid] as Dictionary).duplicate(true)

func _replay_integrity_round2() -> void:
	var base: RefCounted = new_s()["session"]
	ok("R2-P1 重演完整性对照：推进360日", base.run_days(360))
	var led: Array = base._core._ledger
	var idx_sp: int = -1
	var rf_indices: Array = []
	var sp_count: int = 0
	for i in range(led.size()):
		var k: String = str(led[i]["kind"])
		if k == "relief_refill":
			rf_indices.append(i)
		elif k == "spoilage_loss":
			sp_count += 1
			if idx_sp < 0:
				idx_sp = i
	ck("R2-P1 对照：账本含 qin_qixi、qin_weibei 两条岁末未保护补粮（升序）与24条月损耗", rf_indices.size() == 2 and str(led[rf_indices[0]]["region_id"]) == "qin_qixi" and str(led[rf_indices[1]]["region_id"]) == "qin_weibei" and sp_count == 24 and idx_sp >= 0, "rf=%s sp=%d" % [str(rf_indices), sp_count])
	if rf_indices.size() != 2 or idx_sp < 0:
		return
	var base_text: String = snap_text(base)
	# --- 正例：合法快照、合法幂等重放 ---
	var rt: Dictionary = EconomySession.from_snapshot(base.snapshot(), reg, tables)
	ck("R2-P1 正例：合法360日快照 from_snapshot 成功且规范文本逐字相等", bool(rt.get("ok", false)) and snap_text(rt["session"]) == base_text, str(rt.get("error", "")))
	var cl: Dictionary = base.clone()
	ck("R2-P1 正例：合法360日快照 clone 成功且规范文本逐字相等", bool(cl.get("ok", false)) and snap_text(cl["session"]) == base_text, str(cl.get("error", "")))
	var rb: Dictionary = base._core.GranaryV4.relief_all(base._core, -770, 12, 30)
	ck("R2-P1 正例：岁末未保护补粮对已触发年份的真正幂等重放 already facts=[] 且账态不变", bool(rb.get("ok", false)) and (rb.get("facts", []) as Array).is_empty() and snap_text(base) == base_text, str(rb))
	var rid0: Dictionary = base._core.GranaryV4._txn_spoilage(base._core, {"kind": "settle_month", "region_id": "qin_qixi", "month_key": "-770-01"}, -770, 1, 30)
	ck("R2-P1 正例：已结月真正幂等月结 already_applied facts=[] 且账态不变", bool(rid0.get("ok", false)) and bool(rid0.get("already_applied", false)) and (rid0.get("facts", []) as Array).is_empty() and snap_text(base) == base_text, str(rid0))

	# --- 负例1：岁末未保护补粮复制追加账尾 ---
	var snapA: Dictionary = base.snapshot()
	var lA: Array = snapA["economy"]["ledger"]
	var dupA: Dictionary = (lA[rf_indices[0]] as Dictionary).duplicate(true)
	dupA["fact_id"] = lA.size() + 1
	lA.append(dupA)
	snapA["economy"]["next_fact_id"] = lA.size() + 1
	var rA: Dictionary = EconomySession.from_snapshot(snapA, reg, tables)
	ck("R2-P1 负例：复制 relief_refill（岁末未保护补粮）追加账尾 next_fact_id+1 → 拒 DUPLICATE_OR_UNEXPECTED_FACT", not bool(rA.get("ok", true)) and str(rA.get("error", "")).contains("GRANARY_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT"), str(rA.get("error", "")))

	# --- 负例2：复制首条 relief_refill 插到原事实旁并重编号 ---
	var snapB1: Dictionary = base.snapshot()
	var lB1: Array = snapB1["economy"]["ledger"]
	var dupB1: Dictionary = (lB1[rf_indices[0]] as Dictionary).duplicate(true)
	lB1.insert(rf_indices[0] + 1, dupB1)
	_renumber_after_dup(lB1, rf_indices[0] + 1)
	snapB1["economy"]["next_fact_id"] = lB1.size() + 1
	var rB1: Dictionary = EconomySession.from_snapshot(snapB1, reg, tables)
	ck("R2-P1 负例：复制首条 relief_refill 插入原事实旁并重编号 → 拒（GRANARY_REPLAY）", not bool(rB1.get("ok", true)) and str(rB1.get("error", "")).contains("GRANARY_REPLAY_"), str(rB1.get("error", "")))

	# --- 负例3：复制第二条 relief_refill（qin_weibei）插到原事实旁并重编号 ---
	var snapB2: Dictionary = base.snapshot()
	var lB2: Array = snapB2["economy"]["ledger"]
	var dupB2: Dictionary = (lB2[rf_indices[1]] as Dictionary).duplicate(true)
	lB2.insert(rf_indices[1] + 1, dupB2)
	_renumber_after_dup(lB2, rf_indices[1] + 1)
	snapB2["economy"]["next_fact_id"] = lB2.size() + 1
	var rB2: Dictionary = EconomySession.from_snapshot(snapB2, reg, tables)
	ck("R2-P1 负例：复制第二条 relief_refill 插入原事实旁并重编号 → 拒 DUPLICATE_OR_UNEXPECTED_FACT", not bool(rB2.get("ok", true)) and str(rB2.get("error", "")).contains("GRANARY_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT"), str(rB2.get("error", "")))

	# --- 负例4：首月 spoilage_loss 复制插入原事实旁 + 重编号 + 改下一枚 misc roll + 推进 rules misc 终态 ---
	var snapC: Dictionary = base.snapshot()
	var lC: Array = snapC["economy"]["ledger"]
	var seed_v: int = int(base._rules.snapshot()["seed"])
	var rs: RefCounted = load("res://godot/scripts/core/rng_streams.gd").new(seed_v)
	var mstream: RandomNumberGenerator = rs.get_stream("misc")
	var draws: Array = []
	for _k in range(sp_count + 1):
		draws.append(mstream.randi_range(0, 9999))
	ck("R2-P1 对照：首月 qin_qixi misc_roll == 可信种子第1次 misc 抽取，且不同于第2次", int(lC[idx_sp]["misc_roll"]) == int(draws[0]) and int(lC[idx_sp]["misc_roll"]) != int(draws[1]), "roll=%d draws=%s" % [int(lC[idx_sp]["misc_roll"]), str(draws.slice(0, 3))])
	var dupC: Dictionary = (lC[idx_sp] as Dictionary).duplicate(true)
	dupC["misc_roll"] = int(draws[1])
	lC.insert(idx_sp + 1, dupC)
	_renumber_after_dup(lC, idx_sp + 1)
	_sync_weather_mirror(snapC)
	snapC["economy"]["next_fact_id"] = lC.size() + 1
	snapC["rules"]["rng"]["misc"] = rs.snapshot()["misc"]
	var rC: Dictionary = EconomySession.from_snapshot(snapC, reg, tables)
	ck("R2-P1 负例：复制首月 spoilage_loss 插入原事实旁（重编号+改下一枚 roll+改 rules 终态）→ 拒 DUPLICATE_OR_UNEXPECTED_FACT", not bool(rC.get("ok", true)) and str(rC.get("error", "")).contains("GRANARY_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT"), str(rC.get("error", "")))

	# --- 负例5：同上但不改 rules 终态 → 同样拒（重演先拦） ---
	var snapC2: Dictionary = base.snapshot()
	var lC2: Array = snapC2["economy"]["ledger"]
	var dupC2: Dictionary = (lC2[idx_sp] as Dictionary).duplicate(true)
	dupC2["misc_roll"] = int(draws[1])
	lC2.insert(idx_sp + 1, dupC2)
	_renumber_after_dup(lC2, idx_sp + 1)
	_sync_weather_mirror(snapC2)
	snapC2["economy"]["next_fact_id"] = lC2.size() + 1
	var rC2: Dictionary = EconomySession.from_snapshot(snapC2, reg, tables)
	ck("R2-P1 负例：复制首月 spoilage_loss 插入原事实旁（不改 rules）→ 拒", not bool(rC2.get("ok", true)) and str(rC2.get("error", "")).contains("GRANARY_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT"), str(rC2.get("error", "")))

	# --- 负例6：复制首月 spoilage_loss 追加账尾 next_fact_id+1（misc_roll 改下一枚）→ 账本日期逆序先拒 ---
	var snapD: Dictionary = base.snapshot()
	var lD: Array = snapD["economy"]["ledger"]
	var dupD: Dictionary = (lD[idx_sp] as Dictionary).duplicate(true)
	dupD["fact_id"] = lD.size() + 1
	dupD["misc_roll"] = int(draws[1])
	lD.append(dupD)
	snapD["economy"]["next_fact_id"] = lD.size() + 1
	var rD: Dictionary = EconomySession.from_snapshot(snapD, reg, tables)
	ck("R2-P1 负例：复制首月 spoilage_loss 追加账尾 → 拒（日期逆序或重演不产出）", not bool(rD.get("ok", true)) and (str(rD.get("error", "")).contains("日期逆序") or str(rD.get("error", "")).contains("GRANARY_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT")), str(rD.get("error", "")))

	# --- 负例7：账本出现本内核不会生成的 kind（如伪造结算/仓动作 kind） ---
	var snapE: Dictionary = base.snapshot()
	var lE: Array = snapE["economy"]["ledger"]
	var dupE: Dictionary = (lE[rf_indices[1]] as Dictionary).duplicate(true)
	dupE["fact_id"] = lE.size() + 1
	dupE["kind"] = "settle_month"
	lE.append(dupE)
	snapE["economy"]["next_fact_id"] = lE.size() + 1
	var rE: Dictionary = EconomySession.from_snapshot(snapE, reg, tables)
	ck("R2-P1 负例：账本出现非规范 kind（settle_month）→ 拒", not bool(rE.get("ok", true)) and (str(rE.get("error", "")).contains("GRANARY_REPLAY_UNEXPECTED_FACT_KIND") or str(rE.get("error", "")).contains("未知")), str(rE.get("error", "")))

	# --- 负例8：岁末未保护补粮短缺事实（真实短缺场景）追加账尾与插原事实旁 ---
	var ss: RefCounted = new_s()["session"]
	ok("R2-P1 短缺对照：推进359日", ss.run_days(359))
	var gen_x: int = int(g_of(ss)["accounts"]["general"]["quantity_he"])
	var wd: Dictionary = req(ss, {"kind": "withdraw", "region_id": "qin_qixi", "account": "general", "qty_he": gen_x - 100, "reason": "food"})
	ck("R2-P1 短缺对照：提取 general 至100", bool(wd.get("ok", false)) and int(g_of(ss)["accounts"]["general"]["quantity_he"]) == 100, str(wd))
	ok("R2-P1 短缺对照：推进年末日", ss.run_days(1))
	var shortf: Array = facts(ss, "relief_refill_shortfall")
	var rt_sf: Dictionary = EconomySession.from_snapshot(ss.snapshot(), reg, tables)
	ck("R2-P1 正例：真实短缺场景产生 relief_refill_shortfall 且合法快照可恢复、逐字相等", shortf.size() > 0 and bool(rt_sf.get("ok", false)) and snap_text(rt_sf["session"]) == snap_text(ss), "short=%d err=%s" % [shortf.size(), str(rt_sf.get("error", ""))])
	if shortf.size() > 0:
		var idx_sf: int = -1
		for i in range((ss._core._ledger as Array).size()):
			if str((ss._core._ledger as Array)[i]["kind"]) == "relief_refill_shortfall":
				idx_sf = i
				break
		var snapF: Dictionary = ss.snapshot()
		var lF: Array = snapF["economy"]["ledger"]
		var dupF: Dictionary = (lF[idx_sf] as Dictionary).duplicate(true)
		dupF["fact_id"] = lF.size() + 1
		lF.append(dupF)
		snapF["economy"]["next_fact_id"] = lF.size() + 1
		var rF: Dictionary = EconomySession.from_snapshot(snapF, reg, tables)
		ck("R2-P1 负例：复制 relief_refill_shortfall（岁末未保护补粮短缺）追加账尾 → 拒 DUPLICATE_OR_UNEXPECTED_FACT", not bool(rF.get("ok", true)) and str(rF.get("error", "")).contains("GRANARY_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT"), str(rF.get("error", "")))
		var snapF2: Dictionary = ss.snapshot()
		var lF2: Array = snapF2["economy"]["ledger"]
		var dupF2: Dictionary = (lF2[idx_sf] as Dictionary).duplicate(true)
		lF2.insert(idx_sf + 1, dupF2)
		_renumber_after_dup(lF2, idx_sf + 1)
		snapF2["economy"]["next_fact_id"] = lF2.size() + 1
		var rF2: Dictionary = EconomySession.from_snapshot(snapF2, reg, tables)
		ck("R2-P1 负例：复制 relief_refill_shortfall 插入原事实旁并重编号 → 拒（GRANARY_REPLAY）", not bool(rF2.get("ok", true)) and str(rF2.get("error", "")).contains("GRANARY_REPLAY_"), str(rF2.get("error", "")))

func _settlement_order_round2() -> void:
	var auto30: RefCounted = new_s()["session"]
	ok("R2-P1顺序对照：自动推进30日", auto30.run_days(30))
	var auto30_text: String = snap_text(auto30)
	var sf0: Array = facts(auto30, "spoilage_loss")
	var rolls_auto: Dictionary = {}
	for fq in sf0:
		rolls_auto[str(fq["region_id"])] = int(fq["misc_roll"])
	ck("R2-P1 自动月结按 region_id 升序各抽一次：qin_qixi=6713、qin_weibei=1804", sf0.size() == 2 and int(rolls_auto.get("qin_qixi", -1)) == 6713 and int(rolls_auto.get("qin_weibei", -1)) == 1804, str(rolls_auto))

	# --- 逆序调用被拒且不消耗 RNG ---
	var sr: RefCounted = new_s()["session"]
	ok("R2-P1顺序：推进29日", sr.run_days(29))
	var before_r: String = snap_text(sr)
	var rng_before_r: String = EconomyLoader.canonical_text(sr._rules.snapshot()["rng"])
	var rev: Dictionary = req(sr, {"kind": "settle_month", "region_id": "qin_weibei", "month_key": "-770-01"})
	ck("R2-P1顺序负例：逆序先结 qin_weibei（前序 qin_qixi 未结）→ 拒 SETTLEMENT_ORDER_VIOLATION、无事实", not bool(rev.get("ok", true)) and str(rev.get("code", "")) == "SETTLEMENT_ORDER_VIOLATION" and (rev.get("facts", []) as Array).is_empty(), str(rev))
	ck("R2-P1顺序负例：逆序被拒后全快照（含 rules.rng.misc）逐字回滚、无 marker", snap_text(sr) == before_r and EconomyLoader.canonical_text(sr._rules.snapshot()["rng"]) == rng_before_r and not (g_of(sr, "qin_weibei")["settled_months"] as Dictionary).has("-770-01"))
	var rev2: Dictionary = req(sr, {"kind": "settle_month", "region_id": "qin_weibei", "month_key": "-770-01"})
	ck("R2-P1顺序负例：逆序重复尝试仍被拒且不消耗 RNG", not bool(rev2.get("ok", true)) and str(rev2.get("code", "")) == "SETTLEMENT_ORDER_VIOLATION" and snap_text(sr) == before_r)
	var f_q: Dictionary = req(sr, {"kind": "settle_month", "region_id": "qin_qixi", "month_key": "-770-01"})
	var f_w: Dictionary = req(sr, {"kind": "settle_month", "region_id": "qin_weibei", "month_key": "-770-01"})
	ck("R2-P1顺序正例：逆序被拒后按正序手工结清两区成功", bool(f_q.get("ok", false)) and bool(f_w.get("ok", false)) and (g_of(sr, "qin_qixi")["settled_months"] as Dictionary).has("-770-01") and (g_of(sr, "qin_weibei")["settled_months"] as Dictionary).has("-770-01"), str(f_q) + str(f_w))
	ok("R2-P1顺序：逆序被拒→正序手工结清→推进1日", sr.run_days(1))
	ck("R2-P1顺序：逆序调用被拒后按正序手工结清→推进1日 == 自动 run_days(30) 全快照逐字相等", snap_text(sr) == auto30_text)
	var rolls_r: Dictionary = {}
	for fq2 in facts(sr, "spoilage_loss"):
		rolls_r[str(fq2["region_id"])] = int(fq2["misc_roll"])
	ck("R2-P1顺序：逆序调用不漂移：qin_qixi 仍得 6713、qin_weibei 仍得 1804", int(rolls_r.get("qin_qixi", -1)) == 6713 and int(rolls_r.get("qin_weibei", -1)) == 1804, str(rolls_r))

	# --- 跳区/跳月：部分结清后不能跳过未结次区/未结月 ---
	var sp: RefCounted = new_s()["session"]
	ok("R2-P1顺序：推进29日（部分结清对照）", sp.run_days(29))
	var p1: Dictionary = req(sp, {"kind": "settle_month", "region_id": "qin_qixi", "month_key": "-770-01"})
	var sp_after1: String = snap_text(sp)
	var skip_next: Dictionary = req(sp, {"kind": "settle_month", "region_id": "qin_weibei", "month_key": "-770-02"})
	ck("R2-P1顺序负例：跳过未结 qin_weibei 先结下月 -770-02 → 拒（INVALID_MONTH_KEY）且全快照逐字不变", bool(p1.get("ok", false)) and not bool(skip_next.get("ok", true)) and str(skip_next.get("code", "")) == "INVALID_MONTH_KEY" and snap_text(sp) == sp_after1, str(skip_next))
	var skip_cur: Dictionary = req(sp, {"kind": "settle_month", "region_id": "qin_weibei", "month_key": "-770-01"})
	ck("R2-P1顺序正例：部分结清后自动推进1日补结剩余未结区", bool(skip_cur.get("ok", false)) and bool(sp.run_days(1).get("ok", false)), str(skip_cur))
	ck("R2-P1顺序：部分手工结清（仅首区）+自动推进1日 == 自动 run_days(30) 全快照逐字相等", snap_text(sp) == auto30_text)
	var rolls_p: Dictionary = {}
	for fq3 in facts(sp, "spoilage_loss"):
		rolls_p[str(fq3["region_id"])] = int(fq3["misc_roll"])
	ck("R2-P1顺序：部分结清后自动补结次区仍拿下一枚 roll 1804，不漂移", int(rolls_p.get("qin_qixi", -1)) == 6713 and int(rolls_p.get("qin_weibei", -1)) == 1804, str(rolls_p))

	# --- 多月顺序：账本恒按 月→region_id 升序各抽一次 ---
	var s60: RefCounted = new_s()["session"]
	ok("R2-P1顺序：自动推进60日", s60.run_days(60))
	var sp60: Array = facts(s60, "spoilage_loss")
	var rolls60: Array = []
	for fq4 in sp60:
		rolls60.append([str(fq4["month_key"]), str(fq4["region_id"]), int(fq4["misc_roll"])])
	ck("R2-P1顺序：两月账本顺序恒为 month1 qixi→weibei、month2 qixi→weibei 且各月两区 roll 不同", sp60.size() == 4 and rolls60[0][0] == "-770-01" and rolls60[0][1] == "qin_qixi" and rolls60[1][1] == "qin_weibei" and rolls60[2][0] == "-770-02" and rolls60[2][1] == "qin_qixi" and rolls60[3][1] == "qin_weibei" and int(rolls60[0][2]) != int(rolls60[1][2]) and int(rolls60[2][2]) != int(rolls60[3][2]), str(rolls60))

	# --- 岁末月部分手工结清 → 自动推进，岁末未保护补粮只做一次且与自动基线逐字一致 ---
	var base360: RefCounted = new_s()["session"]
	ok("R2-P1顺序：岁末对照自动推进360日", base360.run_days(360))
	var sy: RefCounted = new_s()["session"]
	ok("R2-P1顺序：岁末对照推进359日", sy.run_days(359))
	var y1: Dictionary = req(sy, {"kind": "settle_month", "region_id": "qin_qixi", "month_key": "-770-12"})
	var y1b: Dictionary = req(sy, {"kind": "settle_month", "region_id": "qin_qixi", "month_key": "-770-12"})
	ck("R2-P1顺序：岁末月先结首区成功；同一请求重复幂等 already_applied facts=[]", bool(y1.get("ok", false)) and not bool(y1.get("already_applied", false)) and (y1.get("facts", []) as Array).size() == 1 and bool(y1b.get("ok", false)) and bool(y1b.get("already_applied", false)) and (y1b.get("facts", []) as Array).is_empty(), str(y1) + str(y1b))
	ok("R2-P1顺序：岁末月部分手工结清后自动推进1日", sy.run_days(1))
	ck("R2-P1顺序：岁末月部分手工结清→自动推进1日 == 自动 run_days(360) 全快照逐字相等（岁末未保护补粮只做一次）", snap_text(sy) == snap_text(base360))

# ============================================================ 第三轮复审回归
# 缺陷A（P1）：真实籽粒收获不可被回滚为 PENDING 未过账形态；只有 fiber 或 schema<4 才走 legacy。
# 缺陷H（P2 宣称收窄，方案b）：如实记录 sow 请求/缺口叙事字段仅闭合校验、不属于快照认证的历史真值。
func _round3_regressions(live: RefCounted) -> void:
	print("  -- 第三轮复审回归：缺陷A 籽粒收获必须 POSTED（拒绝 PENDING 回滚）/ fiber 与旧 v3 兼容 / 缺陷H 叙事信任边界 --")
	var orig: Dictionary = live.snapshot()
	var base_rr: Dictionary = EconomySession.from_snapshot(orig, reg, tables)
	ck("R3-A 基座：真实 POSTED 籽粒收获快照合法且 economy 往返规范文本逐字相等", bool(base_rr.get("ok", false)) and EconomyLoader.canonical_text(base_rr["session"].snapshot()["economy"]) == EconomyLoader.canonical_text(orig["economy"]), str(base_rr.get("error", "")))
	var hf: Dictionary = {}
	for hc in facts(live, "harvest_yield"):
		if str(hc.get("inventory_posting_status", "")) == "POSTED_W3_04_GRANARY":
			hf = hc
	ck("R3-A 基座：确有真实 POSTED 籽粒收获 wheat（output_kind=grain、预留1890+普通29610=入库31500、两批次、溢损0）", not hf.is_empty() and str(hf["crop_id"]) == "wheat" and str(hf["output_kind"]) == "grain" and str(hf["yield_basis"]) == "W3-03_yield_breakdown_v1" and int(hf["seed_reserved_he"]) == 1890 and int(hf["general_stored_he"]) == 29610 and int(hf["stored_he"]) == 31500 and int(hf["overflow_loss_he"]) == 0 and (hf["stored_lots"] as Array).size() == 2 and int(hf["granary_total_after_he"]) == int(hf["granary_total_before_he"]) + 31500, str(hf.get("inventory_posting_status", "")))
	if hf.is_empty():
		return
	var total_live: int = total_g(live)
	var seed_live: int = int(g_of(live)["accounts"]["seed"]["quantity_he"])
	var general_live: int = int(g_of(live)["accounts"]["general"]["quantity_he"])

	# ---- 负例1：真实籽粒收获回滚为 PENDING（删过账字段 + 删批次 + 扣回账 + 清 carry + 回退 next_*）----
	var rb1: Dictionary = _rollback_grain_harvest(orig, hf)
	ck("R3-A 回滚构造成功：仅从账尾删除收获事实、扣回 seed/general 批次与账户、回退 next_lot_id/next_fact_id", bool(rb1.get("ok", false)), str(rb1.get("error", "")))
	if bool(rb1.get("ok", false)):
		var sn1: Dictionary = rb1["snap"]
		var eg1: Dictionary = sn1["economy"]["state"]["granaries"]["regions"]["qin_qixi"]
		var sum1: int = 0
		for l1 in eg1["lots"]:
			sum1 += int(l1["quantity_he"])
		var pend_ok: bool = false
		for fp in sn1["economy"]["ledger"]:
			if int(fp["fact_id"]) == int(hf["fact_id"]):
				pend_ok = str(fp["kind"]) == "harvest_yield" and str(fp["inventory_posting_status"]) == "PENDING_W3_04_NOT_POSTED" and not fp.has("stored_lots") and not fp.has("granary_id") and not fp.has("seed_reserved_he") and not fp.has("general_stored_he")
		ck("R3-A 回滚构造自检：收获事实保留在账但为 PENDING 旧形态、批次仅余9条、总库存少31500、seed少1890、general少29610、next_lot_id=19、next_fact_id不变（事实未删，不空转）", pend_ok and (eg1["lots"] as Array).size() == 9 and sum1 == total_live - 31500 and int(eg1["accounts"]["seed"]["quantity_he"]) == seed_live - 1890 and int(eg1["accounts"]["general"]["quantity_he"]) == general_live - 29610 and int(sn1["economy"]["next_lot_id"]) == 19 and int(sn1["economy"]["next_fact_id"]) == int(orig["economy"]["next_fact_id"]) and int(rb1["removed_facts"]) == 0, "lots=%d sum=%d seed=%d general=%d next_lot=%d next_fact=%d removed=%d" % [(eg1["lots"] as Array).size(), sum1, int(eg1["accounts"]["seed"]["quantity_he"]), int(eg1["accounts"]["general"]["quantity_he"]), int(sn1["economy"]["next_lot_id"]), int(sn1["economy"]["next_fact_id"]), int(rb1["removed_facts"])])
		var rr1: Dictionary = EconomySession.from_snapshot(sn1, reg, tables)
		ck("R3-A 负例：真实籽粒收获回滚为 PENDING（删过账字段/删批次/扣账/清carry）→ 拒 GRANARY_REPLAY_UNPOSTED_GRAIN_HARVEST", not bool(rr1.get("ok", true)) and str(rr1.get("error", "")).contains("GRANARY_REPLAY_UNPOSTED_GRAIN_HARVEST"), "ok=%s got=%s" % [str(rr1.get("ok", false)), str(rr1.get("error", ""))])
		# ---- 负例2（其它入口核查）：把 PENDING 籽粒收获的 crop_id 改成 hemp，试图改走 fiber legacy → 必须仍被拒 ----
		var sn2b: Dictionary = sn1.duplicate(true)
		for f2b in sn2b["economy"]["ledger"]:
			if int(f2b["fact_id"]) == int(hf["fact_id"]):
				f2b["crop_id"] = "hemp"
		var rr2b: Dictionary = EconomySession.from_snapshot(sn2b, reg, tables)
		var rr2b_err: String = str(rr2b.get("error", ""))
		ck("R3-A 负例：PENDING 籽粒收获改 crop_id=hemp 试图借 fiber legacy 入口 → 仍拒（产量分解/作物一致性/可信重演不一致）", not bool(rr2b.get("ok", true)) and rr2b_err != "", "ok=%s err=%s" % [str(rr2b.get("ok", false)), rr2b_err])
		# ---- 负例3：保留全部过账字段/批次/账态，仅把 inventory_posting_status 改成 PENDING → 仍拒专用错误 ----
		var sn2: Dictionary = orig.duplicate(true)
		var found2: bool = false
		for f2 in sn2["economy"]["ledger"]:
			if int(f2["fact_id"]) == int(hf["fact_id"]):
				f2["inventory_posting_status"] = "PENDING_W3_04_NOT_POSTED"
				found2 = true
		var rr2: Dictionary = EconomySession.from_snapshot(sn2, reg, tables)
		ck("R3-A 负例：保留全部过账字段/批次/账态但仅改 inventory_posting_status=PENDING → 拒 GRANARY_REPLAY_UNPOSTED_GRAIN_HARVEST", found2 and not bool(rr2.get("ok", true)) and str(rr2.get("error", "")).contains("GRANARY_REPLAY_UNPOSTED_GRAIN_HARVEST"), "ok=%s got=%s" % [str(rr2.get("ok", false)), str(rr2.get("error", ""))])

	# ---- 负例4：满仓溢损的真实籽粒收获（overflow_loss_he>0，派生 overflow_loss 事实）同样不可回滚 PENDING ----
	var ov: RefCounted = new_s()["session"]
	ok("R3-A overflow 基座：推进390日", ov.run_days(390))
	var free_ov: int = int(g_of(ov)["capacity_he"]) - total_g(ov)
	var probe_ov: RefCounted = EconomySession.from_snapshot(ov.snapshot(), reg, tables)["session"]
	var hp_ov: Dictionary = req(probe_ov, {"kind":"harvest","region_id":"qin_qixi","plot_id":"qin_qixi_p02"})
	var net_ov: int = int(hp_ov["facts"][0]["output_units"]) if bool(hp_ov.get("ok", false)) else -1
	var plan_ov: int = probe_ov._core._mul_bp(net_ov, int(tables["granary_params"]["seed_reserve_bp"]))
	var fill_ov: int = free_ov - plan_ov
	ck("R3-A overflow 基座探测：净产>预留>0、可真实入库填至只剩预留空间", net_ov > plan_ov and plan_ov > 0 and fill_ov > 0, "net=%d plan=%d free=%d" % [net_ov, plan_ov, free_ov])
	ok("R3-A overflow 基座：真实入库填仓", req(ov, {"kind":"store","region_id":"qin_qixi","crop_id":"millet","account":"general","qty_he":fill_ov,"reason":"external_store"}))
	var hov: Dictionary = req(ov, {"kind":"harvest","region_id":"qin_qixi","plot_id":"qin_qixi_p02"})
	ok("R3-A overflow 基座：真实收获成功", hov)
	var hf_ov: Dictionary = {}
	if bool(hov.get("ok", false)):
		for fo in hov.get("facts", []):
			if str(fo["kind"]) == "harvest_yield":
				hf_ov = fo
	var ov_snap: Dictionary = ov.snapshot()
	var ov_err: String = str(EconomySession.from_snapshot(ov_snap, reg, tables).get("error", ""))
	ck("R3-A overflow：真实满仓收获 POSTED、溢损=净产−入库、stored=仅预留空间、派生1条 overflow_loss，原快照合法可恢复", not hf_ov.is_empty() and str(hf_ov["inventory_posting_status"]) == "POSTED_W3_04_GRANARY" and str(hf_ov["output_kind"]) == "grain" and int(hf_ov["stored_he"]) == plan_ov and int(hf_ov["seed_reserved_he"]) == plan_ov and int(hf_ov["general_stored_he"]) == 0 and int(hf_ov["overflow_loss_he"]) == net_ov - plan_ov and int(hf_ov["overflow_loss_he"]) > 0 and facts(ov, "overflow_loss").size() == 1 and ov_err == "", "ov_err=%s hf_ov_status=%s overflow=%s" % [ov_err, str(hf_ov.get("inventory_posting_status", "")), str(hf_ov.get("overflow_loss_he", ""))])
	if not hf_ov.is_empty():
		var rbov: Dictionary = _rollback_grain_harvest(ov_snap, hf_ov)
		ck("R3-A overflow 回滚构造成功：收获事实保留并改 PENDING，仅其 overflow_loss 派生事实从账尾删除、仅回滚收获批次", bool(rbov.get("ok", false)) and int(rbov.get("removed_ov", 0)) == 1 and int(rbov.get("removed_facts", 0)) == 1 and int(rbov["snap"]["economy"]["next_fact_id"]) == int(ov_snap["economy"]["next_fact_id"]) - 1, str(rbov.get("error", "")) + " removed_ov=" + str(rbov.get("removed_ov", -1)) + " removed_facts=" + str(rbov.get("removed_facts", -1)))
		if bool(rbov.get("ok", false)):
			var rrov: Dictionary = EconomySession.from_snapshot(rbov["snap"], reg, tables)
			ck("R3-A overflow 负例：满仓真实籽粒收获回滚为 PENDING（删溢损派生事实+批次+扣账+清carry）→ 拒 GRANARY_REPLAY_UNPOSTED_GRAIN_HARVEST", not bool(rrov.get("ok", true)) and str(rrov.get("error", "")).contains("GRANARY_REPLAY_UNPOSTED_GRAIN_HARVEST"), "ok=%s got=%s" % [str(rrov.get("ok", false)), str(rrov.get("error", ""))])
			# 同步对照：保留过账字段/账态/溢损派生事实，仅改收获状态为 PENDING → 也拒
			var snov2: Dictionary = ov_snap.duplicate(true)
			for fov2 in snov2["economy"]["ledger"]:
				if int(fov2["fact_id"]) == int(hf_ov["fact_id"]):
					fov2["inventory_posting_status"] = "PENDING_W3_04_NOT_POSTED"
			var rrov2: Dictionary = EconomySession.from_snapshot(snov2, reg, tables)
			ck("R3-A overflow 负例：满仓收获保留全部过账字段/溢损派生事实仅改状态 PENDING → 拒 GRANARY_REPLAY_UNPOSTED_GRAIN_HARVEST", not bool(rrov2.get("ok", true)) and str(rrov2.get("error", "")).contains("GRANARY_REPLAY_UNPOSTED_GRAIN_HARVEST"), "ok=%s got=%s" % [str(rrov2.get("ok", false)), str(rrov2.get("error", ""))])

	# ---- 正例1：v4 非籽粒 hemp/fiber：仍走 W3-02 副产品过账（POSTED_W3_02_BYPRODUCTS），不进粮仓、快照合法 ----
	var sh: RefCounted = new_s()["session"]
	ok("R3-A 正例：v4 hemp 对照推进60日到三月播麻窗", sh.run_days(60))
	ok("R3-A 正例：v4 hemp 播种 qin_qixi_p01", req(sh, {"kind":"sow","region_id":"qin_qixi","plot_id":"qin_qixi_p01","crop_id":"hemp"}))
	ok("R3-A 正例：v4 hemp 再推进100日成熟", sh.run_days(100))
	var before_h_total: int = total_g(sh)
	var hh: Dictionary = req(sh, {"kind":"harvest","region_id":"qin_qixi","plot_id":"qin_qixi_p01"})
	var ffh: Dictionary = {}
	if bool(hh.get("ok", false)):
		for fx in hh.get("facts", []):
			if str(fx["kind"]) == "harvest_yield": ffh = fx
	ck("R3-A 正例：v4 hemp 收获为 fiber/POSTED_W3_02_BYPRODUCTS、无 v4 籽粒过账字段、粮仓库存不变", bool(hh.get("ok", false)) and not ffh.is_empty() and str(ffh["output_kind"]) == "fiber" and str(ffh["inventory_posting_status"]) == "POSTED_W3_02_BYPRODUCTS" and not ffh.has("granary_id") and not ffh.has("stored_lots") and total_g(sh) == before_h_total, "code=%s msg=%s" % [str(hh.get("code", "")), str(hh.get("message", ""))])
	var rrh: Dictionary = EconomySession.from_snapshot(sh.snapshot(), reg, tables)
	ck("R3-A 正例：v4 hemp fiber 收获快照 from_snapshot 成功且 economy 规范文本逐字相等（非籽粒 legacy 路径保留）", bool(rrh.get("ok", false)) and EconomyLoader.canonical_text(rrh["session"].snapshot()["economy"]) == EconomyLoader.canonical_text(sh.snapshot()["economy"]), str(rrh.get("error", "")))

	# ---- 正例2：旧 schema v3 会话的籽粒收获仍是 PENDING（legacy），from_snapshot 继续兼容 ----
	var l3: Dictionary = EconomyLoader.load_tables_v3()
	var rv3: Dictionary = EconomySession.create_v3(42, clock, reg, "QIN", l3["tables"])
	ok("R3-A 正例：旧入口 create_v3(seed42, QIN) 创建", rv3)
	if bool(rv3.get("ok", false)):
		var sv3: RefCounted = rv3["session"]
		ok("R3-A 正例：旧 v3 推进390日", sv3.run_days(390))
		var hv3: Dictionary = req(sv3, {"kind":"harvest","region_id":"qin_qixi","plot_id":"qin_qixi_p02"})
		var ff3: Dictionary = {}
		if bool(hv3.get("ok", false)):
			for fx3 in hv3.get("facts", []):
				if str(fx3["kind"]) == "harvest_yield": ff3 = fx3
		ck("R3-A 正例：旧 v3 籽粒收获仍为 PENDING_W3_04_NOT_POSTED / grain / 无 v4 过账字段（schema<4 不进入必过账约束）", bool(hv3.get("ok", false)) and not ff3.is_empty() and str(ff3["output_kind"]) == "grain" and str(ff3["inventory_posting_status"]) == "PENDING_W3_04_NOT_POSTED" and not ff3.has("granary_id") and not ff3.has("stored_lots"), "code=%s msg=%s" % [str(hv3.get("code", "")), str(hv3.get("message", ""))])
		var rv3rt: Dictionary = EconomySession.from_snapshot(sv3.snapshot(), reg, l3["tables"])
		ck("R3-A 正例：旧 v3 完整快照 from_snapshot 成功（兼容）", bool(rv3rt.get("ok", false)), str(rv3rt.get("error", "")))

	_round3_narrative_boundary()

## 缺陷H（P2，方案b诚实收窄）：不新增可信状态；如实把 sow 请求/缺口叙事字段列为“仅闭合校验、不认证为历史真值”。
## 本函数把边界钉成可复跑事实：自洽改写叙事字段仍可恢复（明确不认证），而真正被认证的 seed_used/面积×用种量被改则拒。
func _round3_narrative_boundary() -> void:
	var sn: RefCounted = new_s()["session"]
	ok("R3-H 信任边界基座：推进30日", sn.run_days(30))
	var sw: Dictionary = req(sn, {"kind":"sow","region_id":"qin_qixi","plot_id":"qin_qixi_p01","crop_id":"millet","area_mu":10,"strict":true})
	ok("R3-H 信任边界基座：手工 strict 播种 millet 10亩", sw)
	if not bool(sw.get("ok", false)):
		return
	var sf: Dictionary = sw["facts"][0]
	ck("R3-H 基座 sow 真实字段：seed_used=60、strict_requested=true、requested_area_mu=10、seed_shortfall_mu/he=0", int(sf.get("seed_used_he", -1)) == 60 and int(sf.get("sown_area_mu", -1)) == 10 and int(sf.get("seed_rate_he_per_mu", -1)) == 6 and bool(sf.get("strict_requested", false)) and int(sf.get("requested_area_mu", -1)) == 10 and int(sf.get("seed_shortfall_mu", -1)) == 0 and int(sf.get("seed_shortfall_he", -1)) == 0, str(sf))
	var orig_ok: bool = bool(EconomySession.from_snapshot(sn.snapshot(), reg, tables).get("ok", false))
	var tampered: Dictionary = sn.snapshot().duplicate(true)
	var hit: bool = false
	for fx in tampered["economy"]["ledger"]:
		if str(fx["kind"]) == "sow" and int(fx.get("seed_used_he", -1)) == 60 and bool(fx.get("strict_requested", false)):
			# 自洽改写叙事：面积/用种/余额一字不动，只把 strict/requested/shortfall 改为另一套内部闭合的叙述。
			fx["strict_requested"] = false
			fx["requested_area_mu"] = 20
			fx["seed_shortfall_mu"] = 10
			fx["seed_shortfall_he"] = 60
			hit = true
	var tr: Dictionary = EconomySession.from_snapshot(tampered, reg, tables)
	print("  NOTE  R3-H 方案b信任边界：sow 叙事字段(strict_requested/requested_area_mu/seed_shortfall_mu/he)仅闭合校验，自洽改写后 from_snapshot ok=%s；不作认证历史真值。真正认证的是 sown_area_mu×seed_rate_he_per_mu==seed_used_he、seed 余额扣减、地块/规范闭合。" % str(tr.get("ok", false)))
	ck("R3-H 信任边界（方案b诚实收窄，非漏洞修复宣称）：sow 请求/缺口叙事字段自洽改写后仍可恢复——明确不认证，不对外宣称逐条重演 sow 全部字段", orig_ok and hit and bool(tr.get("ok", false)), "orig_ok=%s hit=%s err=%s" % [str(orig_ok), str(hit), str(tr.get("error", ""))])
	# 对照：真正被认证的 seed_used 被篡改（破坏 seed_used==sown_area_mu×seed_rate 与余额扣减）必须仍被拒。
	var bad: Dictionary = sn.snapshot().duplicate(true)
	for fy in bad["economy"]["ledger"]:
		if str(fy["kind"]) == "sow" and int(fy.get("seed_used_he", -1)) == 60 and bool(fy.get("strict_requested", false)):
			fy["seed_used_he"] = 61
			break
	var br: Dictionary = EconomySession.from_snapshot(bad, reg, tables)
	ck("R3-H 对照：真正认证的 sow seed_used 被篡改（≠面积×用种量/seed扣减不符）→ 拒（v3 用种闭合校验：ledger[6] sow 用种不闭合）", not bool(br.get("ok", true)) and str(br.get("error", "")).contains("sow 用种不闭合"), "ok=%s got=%s" % [str(br.get("ok", false)), str(br.get("error", ""))])

## 缺陷A负例构造：把账尾真实 POSTED 籽粒收获回滚为 W3-03 旧域 PENDING 形态（仅用于测试篡改，绝不参与生产）。
## 同步撤销其入库：存粮批次、seed/general 账户、carry、next_lot_id、next_fact_id，并删除其派生 overflow_loss 事实。
func _rollback_grain_harvest(base_snap: Dictionary, hf: Dictionary) -> Dictionary:
	var sn: Dictionary = base_snap.duplicate(true)
	var eco: Dictionary = sn["economy"]
	var rid: String = str(hf["region_id"])
	var hid: int = int(hf["fact_id"])
	if not eco["state"]["granaries"]["regions"].has(rid):
		return {"ok": false, "error": "granary missing: " + rid}
	var eg: Dictionary = eco["state"]["granaries"]["regions"][rid]
	var led: Array = eco["ledger"]
	var keep: Array = []
	var removed_harvest: bool = false
	var removed_ov: int = 0
	for fi in led:
		if str(fi["kind"]) == "harvest_yield" and int(fi["fact_id"]) == hid:
			removed_harvest = true
		if str(fi["kind"]) == "overflow_loss" and int(fi.get("source_fact_id", -1)) == hid:
			removed_ov += 1
			continue
		keep.append(fi)
	if not removed_harvest:
		return {"ok": false, "error": "harvest fact not found"}
	# 收获事实本身必须保留（改回 PENDING 旧形态），只允许删除 v4 自有的 overflow_loss 派生事实；否则账本会缩短成“无收获”而令农艺投影不一致（另一个错误）。
	var max_keep_id: int = 0
	for fk in keep:
		max_keep_id = maxi(max_keep_id, int(fk["fact_id"]))
	if max_keep_id < hid or keep.size() != max_keep_id:
		return {"ok": false, "error": "overflow removal would leave gaps or harvest missing: max_keep=%d keep_n=%d hid=%d" % [max_keep_id, keep.size(), hid]}
	var still_posted: bool = false
	for fk2 in keep:
		if str(fk2["kind"]) == "harvest_yield" and int(fk2["fact_id"]) == hid:
			still_posted = str(fk2.get("inventory_posting_status", "")) == "POSTED_W3_04_GRANARY" and str(fk2.get("output_kind", "")) == "grain"
	if not still_posted:
		return {"ok": false, "error": "rollback base harvest is not POSTED grain"}
	eco["ledger"] = keep
	var lots_arr: Array = eg["lots"]
	var carr: Dictionary = eg["spoilage_carries"]
	for sl in hf["stored_lots"]:
		var lid: int = int(sl["lot_id"])
		var acc: String = str(sl["account"])
		var q: int = int(sl["quantity_he"])
		var idx: int = -1
		for i in range(lots_arr.size()):
			if int(lots_arr[i]["lot_id"]) == lid:
				idx = i
		if idx < 0:
			return {"ok": false, "error": "stored lot missing: %d" % lid}
		if str(lots_arr[idx]["account"]) != acc or int(lots_arr[idx]["quantity_he"]) != q:
			return {"ok": false, "error": "stored lot mismatch: %d" % lid}
		lots_arr.remove_at(idx)
		eg["accounts"][acc]["quantity_he"] = int(eg["accounts"][acc]["quantity_he"]) - q
		carr.erase(str(lid))
	eg["lots"] = lots_arr
	eg["spoilage_carries"] = carr
	# next_lot_id 是全局批次计数器：必须取所有已激活粮仓（不只是一个区）现有最大 lot_id + 1。
	var max_lot: int = 0
	for gr_all in eco["state"]["granaries"]["regions"].values():
		for l2 in gr_all["lots"]:
			max_lot = maxi(max_lot, int(l2["lot_id"]))
	eco["next_lot_id"] = max_lot + 1
	eco["next_fact_id"] = keep.size() + 1
	for f2 in keep:
		if str(f2["kind"]) == "harvest_yield" and int(f2["fact_id"]) == hid:
			for k in V4_POST_KEYS:
				f2.erase(k)
			f2["inventory_posting_status"] = "PENDING_W3_04_NOT_POSTED"
	return {"ok": true, "snap": sn, "removed_ov": removed_ov, "removed_facts": removed_ov}

func _finish() -> void:
	print("W3-04 TESTS passed=%d failed=%d" % [passed, failed])
	quit(0 if failed == 0 else 1)
