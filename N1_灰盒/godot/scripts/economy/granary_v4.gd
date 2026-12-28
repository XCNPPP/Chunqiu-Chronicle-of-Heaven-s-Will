extends RefCounted
const EconomyLoader = preload("res://godot/scripts/economy/economy_loader.gd")
const Agronomy = preload("res://godot/scripts/economy/economy_agronomy.gd")
const ACCOUNTS := ["general", "seed", "relief", "military"]


static func _is_int(v: Variant) -> bool:
	return typeof(v) == TYPE_INT

static func _fields(o: Dictionary, allowed: Array, required: Array) -> String:
	for k in o.keys():
		if typeof(k) != TYPE_STRING or not allowed.has(str(k)):
			return "未知字段：%s" % str(k)
	for k in required:
		if not o.has(k):
			return "缺少字段：%s" % str(k)
	return ""

static func _text(v: Variant, max_len: int = 96) -> bool:
	return typeof(v) == TYPE_STRING and str(v).strip_edges() != "" and str(v).length() <= max_len

static func _p(c: RefCounted) -> Dictionary:
	return c._tables["granary_params"]

static func _g(c: RefCounted, rid: String) -> Dictionary:
	return c._state["granaries"]["regions"][rid]

static func _sort_lots(g: Dictionary) -> void:
	var lots: Array = g["lots"]
	lots.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a["stored_day"]) == int(b["stored_day"]):
			return int(a["lot_id"]) < int(b["lot_id"])
		return int(a["stored_day"]) < int(b["stored_day"]))

static func _rebuild(g: Dictionary) -> void:
	var sums: Dictionary = {}
	for a in ACCOUNTS:
		sums[a] = 0
	for l in g["lots"]:
		sums[str(l["account"])] = int(sums[str(l["account"])]) + int(l["quantity_he"])
	for a in ACCOUNTS:
		g["accounts"][a]["quantity_he"] = int(sums[a])

static func _total(g: Dictionary) -> int:
	var s: int = 0
	for a in ACCOUNTS:
		s += int(g["accounts"][a]["quantity_he"])
	return s

static func init_v4(c: RefCounted, nation_id: String, tables_input: Variant) -> Dictionary:
	var tr: Dictionary = EconomyLoader.validate_tables_v4(tables_input)
	if not bool(tr.get("ok", false)):
		return {"ok": false, "error": str(tr.get("error", "数据表校验失败"))}
	var t: Dictionary = tr["tables"]
	var built: RefCounted = load("res://godot/scripts/economy/economy_core.gd").new()
	built._setup(t, str(tr["table_hash"]), 4)
	var err: String = built._build_initial_state_v2(nation_id, -770, 1)
	if err != "":
		return {"ok": false, "error": err}
	built._init_agronomy_state()
	built._state["granaries"] = {"version": 1, "regions": {}}
	var initial_day: int = Agronomy.abs_day(-770, 1, 1)
	for row in t["initial_granaries"]["granaries"]:
		var rid: String = str(row["region_id"])
		if not built._state["regions"].has(rid):
			continue
		var reg: Dictionary = built._state["regions"][rid]
		var seed_row: Dictionary = {}
		for il in t["initial_lands"]["regions"]:
			if str(il["region_id"]) == rid:
				seed_row = il["seed_store"]
		var g: Dictionary = {"granary_id": str(row["granary_id"]), "granary_type": str(row["granary_type"]), "capacity_he": int(row["capacity_he"]), "accounts": {}, "lots": [], "spoilage_carries": {}, "settled_months": {}, "last_settled_ym": -1000000000, "relief_years": {}}
		for a in ACCOUNTS:
			g["accounts"][a] = {"quantity_he": 0}
		for a2 in ["general", "relief", "military"]:
			var q: int = int(row["accounts"][a2])
			if q > 0:
				_add_lot(built, g, a2, "millet", q, initial_day, 0, 0)
		var crops: Array = []
		for cd in t["crops"]["crops"]:
			crops.append(str(cd["id"]))
		crops.sort()
		for cid in crops:
			var sq: int = int(seed_row[cid])
			if sq > 0:
				_add_lot(built, g, "seed", str(cid), sq, initial_day, 0, 0)
		_rebuild(g)
		reg.erase("seed_store")
		built._state["granaries"]["regions"][rid] = g
	var se: String = validate_v4_state(built, built._state)
	if se != "":
		return {"ok": false, "error": se}
	return {"ok": true, "error": "", "core": built, "table_hash": str(tr["table_hash"])}

static func _add_lot(c: RefCounted, g: Dictionary, account: String, crop: String, qty: int, stored_day: int, source_fact_id: int, age_days: int) -> int:
	var lid: int = c._next_lot_id
	c._next_lot_id += 1
	(g["lots"] as Array).append({"lot_id": lid, "crop_id": crop, "account": account, "quantity_he": qty, "stored_day": stored_day, "source_fact_id": source_fact_id, "age_days": age_days})
	return lid

static func _fifo_lots(g: Dictionary, account: String, crop: String = "") -> Array:
	var out: Array = []
	for l in g["lots"]:
		if str(l["account"]) == account and (crop == "" or str(l["crop_id"]) == crop):
			out.append(l)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a["stored_day"]) == int(b["stored_day"]):
			return int(a["lot_id"]) < int(b["lot_id"])
		return int(a["stored_day"]) < int(b["stored_day"]))
	return out

static func _balance(g: Dictionary, account: String, crop: String = "") -> int:
	var s: int = 0
	for l in g["lots"]:
		if str(l["account"]) == account and (crop == "" or str(l["crop_id"]) == crop):
			s += int(l["quantity_he"])
	return s

## 按候选作物顺序逐批 FIFO 消耗；仅在所有余额检查通过后调用。返回逐批移动记录。
static func _consume_in_place(c: RefCounted, g: Dictionary, account: String, candidates: Array, qty: int, explicit_order: bool = true) -> Array:
	var moved: Array = []
	var remain: int = qty
	# 默认全账户按(stored_day, lot_id)全局FIFO；仅调用方显式指定作物候选顺序时才逐作物排序。
	var ordered: Array = []
	if explicit_order:
		for cid in candidates:
			ordered.append_array(_fifo_lots(g, account, str(cid)))
	else:
		for l0 in g["lots"]:
			if str(l0["account"]) == account and (candidates as Array).has(str(l0["crop_id"])):
				ordered.append(l0)
		ordered.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			if int(a["stored_day"]) == int(b["stored_day"]):
				return int(a["lot_id"]) < int(b["lot_id"])
			return int(a["stored_day"]) < int(b["stored_day"]))
		for l in ordered:
			if remain <= 0:
				break
			var take: int = mini(remain, int(l["quantity_he"]))
			if take <= 0:
				continue
			l["quantity_he"] = int(l["quantity_he"]) - take
			remain -= take
			moved.append({"lot_id": int(l["lot_id"]), "crop_id": str(l["crop_id"]), "quantity_he": take, "stored_day": int(l["stored_day"]), "age_days": int(l["age_days"]), "source_fact_id": int(l["source_fact_id"])})
		_drop_empty(g)
		return moved
	for cid in candidates:
		for l in _fifo_lots(g, account, str(cid)):
			if remain <= 0:
				break
			var take: int = mini(remain, int(l["quantity_he"]))
			if take <= 0:
				continue
			l["quantity_he"] = int(l["quantity_he"]) - take
			remain -= take
			moved.append({"lot_id": int(l["lot_id"]), "crop_id": str(l["crop_id"]), "quantity_he": take, "stored_day": int(l["stored_day"]), "age_days": int(l["age_days"]), "source_fact_id": int(l["source_fact_id"])})
	_drop_empty(g)
	return moved

static func _drop_empty(g: Dictionary) -> void:
	var kept: Array = []
	var dead: Dictionary = {}
	for l in g["lots"]:
		if int(l["quantity_he"]) > 0:
			kept.append(l)
		else:
			dead[str(int(l["lot_id"]))] = true
	for k in dead.keys():
		g["spoilage_carries"].erase(k)
	g["lots"] = kept
	_rebuild(g)

static func _txn_store(c: RefCounted, t: Dictionary, y: int, m: int, d: int) -> Dictionary:
	var ferr: String = _fields(t, ["kind", "region_id", "granary_id", "crop_id", "account", "qty_he", "reason", "source_fact_id"], ["kind", "region_id", "crop_id", "account", "qty_he", "reason"])
	if ferr != "": return c._fail("INVALID_ARGUMENT", ferr)
	var rc: Dictionary = c._check_region(t["region_id"])
	if not bool(rc.ok): return rc
	if typeof(t["account"]) != TYPE_STRING or not ACCOUNTS.has(str(t["account"])): return c._fail("INVALID_ACCOUNT", "未知库存账户")
	if not _is_int(t["qty_he"]) or int(t["qty_he"]) <= 0 or int(t["qty_he"]) > 1000000000: return c._fail("INVALID_QUANTITY", "qty_he 必须为正整数")
	if not _text(t["crop_id"]) or t["crop_id"] == "hemp": return c._fail("INVALID_CROP", "粮仓只收籽粒作物，不收麻纤维/草料")
	var crop: Dictionary = c._crop_or_error(str(t["crop_id"]))
	if crop.is_empty() or str(crop["output_kind"]) != "grain": return c._fail("INVALID_CROP", "未知或非籽粒作物")
	var rid: String = str(t["region_id"])
	var g: Dictionary = _g(c, rid)
	if t.has("granary_id") and (typeof(t["granary_id"]) != TYPE_STRING or str(t["granary_id"]) != str(g["granary_id"])): return c._fail("WRONG_GRANARY", "granary_id 不属于地区")
	var account: String = str(t["account"])
	var allowed: Array = _p(c)["store_allowed_reasons_by_account"][account]
	if typeof(t["reason"]) != TYPE_STRING or not allowed.has(str(t["reason"])): return c._fail("ACCOUNT_REASON_FORBIDDEN", "store/%s 不允许 reason=%s" % [account, str(t["reason"])])
	if t.has("source_fact_id") and not _is_int(t["source_fact_id"]): return c._fail("INVALID_ARGUMENT", "source_fact_id 必须为整数")
	var qty: int = int(t["qty_he"])
	if _total(g) + qty > int(g["capacity_he"]): return c._fail("STORAGE_OVER_CAPACITY", "独立入库超容：现存 %d + 入库 %d > 容量 %d" % [_total(g), qty, int(g["capacity_he"])])
	var today_abs: int = Agronomy.abs_day(y, m, d)
	var expected_fact_id: int = c._next_fact_id
	var lid: int = _add_lot(c, g, account, str(t["crop_id"]), qty, today_abs, expected_fact_id, 0)
	_rebuild(g)
	var fact: Dictionary = c._append_fact({"kind": "store", "date": c._date_dict(y, m, d), "region_id": rid, "granary_id": str(g["granary_id"]), "crop_id": str(t["crop_id"]), "account": account, "qty_he": qty, "reason": str(t["reason"]), "source_fact_id": int(t.get("source_fact_id", 0)), "lot_id": lid, "total_before_he": _total(g) - qty, "total_after_he": _total(g)})
	return c._ok([fact])

static func _txn_earmark(c: RefCounted, t: Dictionary, y: int, m: int, d: int) -> Dictionary:
	var ferr: String = _fields(t, ["kind", "region_id", "granary_id", "from_account", "to_account", "crop_id", "qty_he", "reason"], ["kind", "region_id", "to_account", "qty_he", "reason"])
	if ferr != "": return c._fail("INVALID_ARGUMENT", ferr)
	var rc: Dictionary = c._check_region(t["region_id"])
	if not bool(rc.ok): return rc
	var rid: String = str(t["region_id"])
	var g: Dictionary = _g(c, rid)
	if t.has("granary_id") and (typeof(t["granary_id"]) != TYPE_STRING or str(t["granary_id"]) != str(g["granary_id"])): return c._fail("WRONG_GRANARY", "granary_id 不属于地区")
	var from: String = str(t.get("from_account", "general"))
	var to: String = str(t["to_account"])
	var allowed: Dictionary = _p(c)["earmark_allowed"]
	if from != "general" or not allowed.has(to) or str(t["reason"]) != str(allowed[to]): return c._fail("ACCOUNT_TRANSFER_FORBIDDEN", "earmark 只允许 general→seed(seed_reserve) 或 general→relief(relief_refill)")
	if not _is_int(t["qty_he"]) or int(t["qty_he"]) <= 0: return c._fail("INVALID_QUANTITY", "qty_he 必须为正整数")
	var candidates: Array = []
	if t.has("crop_id") and t["crop_id"] != "":
		if not _text(t["crop_id"]): return c._fail("INVALID_CROP", "crop_id 非法")
		candidates.append(str(t["crop_id"]))
	else:
		for cd in c._tables["crops"]["crops"]:
			if str(cd["output_kind"]) == "grain": candidates.append(str(cd["id"]))
		candidates.sort()
	var qty: int = int(t["qty_he"])
	if _balance(g, from, str(candidates[0]) if candidates.size() == 1 else "") < qty: return c._fail("INSUFFICIENT_STOCK", "可供预留库存不足")
	# 多作物总额检查（_consume 按每作物 FIFO 消耗；只有全部可满足才改动）。
	var avail: int = 0
	for cid in candidates: avail += _balance(g, from, str(cid))
	if avail < qty: return c._fail("INSUFFICIENT_STOCK", "可供预留库存不足")
	var before_total: int = _total(g)
	var explicit_crop: bool = t.has("crop_id") and t["crop_id"] != ""
	var moved: Array = _consume_in_place(c, g, from, candidates, qty, explicit_crop)
	if moved.size() == 0: return c._fail("INSUFFICIENT_STOCK", "无可预留批次")
	var expected_fact_id: int = c._next_fact_id
	var lots_out: Array = []
	for mv in moved:
		var nlid: int = _add_lot(c, g, to, str(mv["crop_id"]), int(mv["quantity_he"]), int(mv["stored_day"]), int(mv["source_fact_id"]), int(mv["age_days"]))
		lots_out.append({"from_lot_id": int(mv["lot_id"]), "lot_id": nlid, "crop_id": str(mv["crop_id"]), "quantity_he": int(mv["quantity_he"])})
	_rebuild(g)
	var fact: Dictionary = c._append_fact({"kind": "earmark", "date": c._date_dict(y, m, d), "region_id": rid, "granary_id": str(g["granary_id"]), "from_account": from, "to_account": to, "crop_candidates": candidates.duplicate(), "selection": "explicit_crop_order" if explicit_crop else "all_fifo", "qty_he": qty, "reason": str(t["reason"]), "moved_lots": lots_out, "total_before_he": before_total, "total_after_he": _total(g)})
	return c._ok([fact])

static func _txn_withdraw(c: RefCounted, t: Dictionary, y: int, m: int, d: int) -> Dictionary:
	var ferr: String = _fields(t, ["kind", "region_id", "granary_id", "account", "crop_candidates", "crop_id", "qty_he", "reason"], ["kind", "region_id", "account", "qty_he", "reason"])
	if ferr != "": return c._fail("INVALID_ARGUMENT", ferr)
	var rc: Dictionary = c._check_region(t["region_id"])
	if not bool(rc.ok): return rc
	var rid: String = str(t["region_id"])
	var g: Dictionary = _g(c, rid)
	if t.has("granary_id") and (typeof(t["granary_id"]) != TYPE_STRING or str(t["granary_id"]) != str(g["granary_id"])): return c._fail("WRONG_GRANARY", "granary_id 不属于地区")
	if typeof(t["account"]) != TYPE_STRING or not ACCOUNTS.has(str(t["account"])): return c._fail("INVALID_ACCOUNT", "未知库存账户")
	var account: String = str(t["account"])
	var allowed: Array = _p(c)["withdraw_allowed_reasons_by_account"][account]
	if typeof(t["reason"]) != TYPE_STRING or not allowed.has(str(t["reason"])): return c._fail("ACCOUNT_REASON_FORBIDDEN", "withdraw/%s 不允许 reason=%s" % [account, str(t["reason"])])
	if not _is_int(t["qty_he"]) or int(t["qty_he"]) <= 0: return c._fail("INVALID_QUANTITY", "qty_he 必须为正整数")
	var raw_cands: Variant = t.get("crop_candidates", null)
	if raw_cands == null and t.has("crop_id"): raw_cands = [t["crop_id"]]
	var candidates: Array = []
	if raw_cands != null:
		if typeof(raw_cands) != TYPE_ARRAY or (raw_cands as Array).is_empty() or (raw_cands as Array).size() > 16: return c._fail("INVALID_ARGUMENT", "crop_candidates 必须为非空作物数组")
		for cidv in raw_cands:
			if typeof(cidv) != TYPE_STRING or (candidates as Array).has(str(cidv)): return c._fail("INVALID_CROP", "候选作物非法或重复")
			var cr: Dictionary = c._crop_or_error(str(cidv))
			if cr.is_empty() or (str(cr["output_kind"]) != "grain" and not (account == "seed" and str(cidv) == "hemp")): return c._fail("INVALID_CROP", "只能出库籽粒作物（seed 可用 hemp 种子）")
			candidates.append(str(cidv))
	else:
		for cd in c._tables["crops"]["crops"]:
			if str(cd["output_kind"]) == "grain" or account == "seed": candidates.append(str(cd["id"]))
		candidates.sort()
	var avail: int = 0
	for cid2 in candidates: avail += _balance(g, account, str(cid2))
	if avail < int(t["qty_he"]): return c._fail("INSUFFICIENT_STOCK", "库存不足，必须整笔拒绝")
	var before: int = _total(g)
	var explicit_order: bool = raw_cands != null
	var moved: Array = _consume_in_place(c, g, account, candidates, int(t["qty_he"]), explicit_order)
	var fact: Dictionary = c._append_fact({"kind": "withdrawal", "date": c._date_dict(y, m, d), "region_id": rid, "granary_id": str(g["granary_id"]), "account": account, "reason": str(t["reason"]), "crop_candidates": candidates, "selection": "explicit_crop_order" if explicit_order else "all_fifo", "qty_he": int(t["qty_he"]), "withdrawals": moved, "total_before_he": before, "total_after_he": _total(g)})
	return c._ok([fact])

static func _txn_sow(c: RefCounted, t: Dictionary, y: int, m: int, d: int) -> Dictionary:
	# 仅适配冻结的 W3-03 苗桶：在调用栈内提供只读快照的旧 seed_store 视图，成功后真实 FIFO 扣 seed lots，旧键不外泄。
	var rc0: Dictionary = c._check_region(t.get("region_id", null))
	if not bool(rc0.ok): return c._txn_sow_v3(t, y, m, d)
	var rid: String = str(t["region_id"])
	var reg: Dictionary = c._state["regions"][rid]
	var g: Dictionary = _g(c, rid)
	var view: Dictionary = {}
	for cd in c._tables["crops"]["crops"]:
		view[str(cd["id"])] = _balance(g, "seed", str(cd["id"]))
	reg["seed_store"] = view
	var res: Dictionary = c._txn_sow_v3(t, y, m, d)
	reg.erase("seed_store")
	if not bool(res.get("ok", false)): return res
	var fact: Dictionary = res["facts"][0]
	var cid: String = str(fact["crop_id"])
	var used: int = int(fact["seed_used_he"])
	var moved: Array = _consume_in_place(c, g, "seed", [cid], used)
	if moved.size() == 0 and used > 0: return c._fail("STATE_CORRUPT", "种子实扣失败")
	return res

static func _txn_harvest(c: RefCounted, t: Dictionary, y: int, m: int, d: int) -> Dictionary:
	var res: Dictionary = c._txn_harvest_v3(t, y, m, d)
	if not bool(res.get("ok", false)): return res
	var fact: Dictionary = res["facts"][0]
	if str(fact["output_kind"]) != "grain":
		return res
	var rid: String = str(fact["region_id"])
	var g: Dictionary = _g(c, rid)
	var net: int = int(fact["output_units"])
	var cid: String = str(fact["crop_id"])
	var today_abs: int = int(fact["harvest_abs_day"])
	return c._ok(_post_harvest(c, g, fact, rid, cid, net, today_abs, int(fact["fact_id"]), y, m, d))

static func _post_harvest(c: RefCounted, g: Dictionary, fact: Dictionary, rid: String, cid: String, net: int, today_abs: int, harvest_id: int, y: int, m: int, d: int) -> Array:
	var total_before: int = _total(g)
	var empty_space: int = maxi(0, int(g["capacity_he"]) - total_before)
	var stored: int = mini(net, empty_space)
	var overflow: int = net - stored
	var reserve_plan: int = c._mul_bp(net, int(_p(c)["seed_reserve_bp"]))
	var reserved: int = mini(reserve_plan, stored)
	var general_stored: int = stored - reserved
	var lots_out: Array = []
	if reserved > 0:
		var lid0: int = _add_lot(c, g, "seed", cid, reserved, today_abs, harvest_id, 0)
		lots_out.append({"account": "seed", "lot_id": lid0, "quantity_he": reserved})
	if general_stored > 0:
		var lid1: int = _add_lot(c, g, "general", cid, general_stored, today_abs, harvest_id, 0)
		lots_out.append({"account": "general", "lot_id": lid1, "quantity_he": general_stored})
	_rebuild(g)
	# W3-03 的籽粒事实原在 _txn_harvest_v3 中先落为 PENDING；同一内核事务内立即过账，持久快照绝不留下 PENDING。
	fact["inventory_posting_status"] = "POSTED_W3_04_GRANARY"
	fact["granary_id"] = str(g["granary_id"])
	fact["seed_reserved_he"] = reserved
	fact["general_stored_he"] = general_stored
	fact["stored_he"] = stored
	fact["overflow_loss_he"] = overflow
	fact["stored_lots"] = lots_out
	fact["granary_total_before_he"] = total_before
	fact["granary_total_after_he"] = _total(g)
	fact["capacity_he"] = int(g["capacity_he"])
	if harvest_id >= 1 and harvest_id <= c._ledger.size():
		c._ledger[harvest_id - 1] = fact.duplicate(true)
	var facts: Array = [fact]
	if overflow > 0:
		var of: Dictionary = c._append_fact({"kind": "overflow_loss", "date": c._date_dict(y, m, d), "region_id": rid, "granary_id": str(g["granary_id"]), "crop_id": cid, "quantity_he": overflow, "net_harvest_he": net, "stored_he": stored, "capacity_before_he": total_before, "capacity_he": int(g["capacity_he"]), "total_before_he": total_before, "source_fact_id": harvest_id, "reason": "harvest_over_capacity"})
		facts.append(of)
	return facts

static func _txn_spoilage(c: RefCounted, t: Dictionary, y: int, m: int, d: int) -> Dictionary:
	var ferr: String = _fields(t, ["kind", "region_id", "granary_id", "month_key", "misc_roll"], ["kind", "region_id", "month_key"])
	if ferr != "": return c._fail("INVALID_ARGUMENT", ferr)
	var rc: Dictionary = c._check_region(t["region_id"])
	if not bool(rc.ok): return rc
	var rid: String = str(t["region_id"])
	var g: Dictionary = _g(c, rid)
	if t.has("granary_id") and (typeof(t["granary_id"]) != TYPE_STRING or str(t["granary_id"]) != str(g["granary_id"])): return c._fail("WRONG_GRANARY", "granary_id 不属于地区")
	var mk: String = str(t.get("month_key", ""))
	if mk != "%d-%02d" % [y, m]: return c._fail("INVALID_MONTH_KEY", "month_key 必须为当前 %d-%02d" % [y, m])
	if d != 30: return c._fail("MONTH_NOT_ENDED", "月末结算只能在 day=30")
	var idem: String = "settle_month|%s|%s" % [rid, mk]
	if (g["settled_months"] as Dictionary).has(mk):
		if not c._idempotency_keys.has(idem): return c._fail("STATE_CORRUPT", "月结 marker 与幂等键不一致")
		return {"ok": true, "code": "OK", "message": "", "facts": [], "already_applied": true}
	if c._idempotency_keys.has(idem): return c._fail("STATE_CORRUPT", "月结幂等键无 marker")
	if not t.has("misc_roll") or not _is_int(t["misc_roll"]) or int(t["misc_roll"]) < 0 or int(t["misc_roll"]) > 9999: return c._fail("INVALID_MISC_ROLL", "misc_roll 必须为 0..9999 整数")
	var target_ym: int = y * 12 + m
	if target_ym < int(g["last_settled_ym"]): return c._fail("STALE_SETTLEMENT_MONTH", "月结不能回退")
	var td: Dictionary = _p(c)["granary_types"][str(g["granary_type"])]
	var misc_roll: int = int(t["misc_roll"])
	var misc_chance: int = int(td["misc_loss_event_chance_bp"])
	var misc_max: int = int(td["misc_loss_max_bp"])
	var misc_sampled: int = 0
	if misc_chance > 0 and misc_roll < misc_chance:
		misc_sampled = 1 + (misc_roll * misc_max) / misc_chance
	_sort_lots(g)
	var entries: Array = []
	var total_loss: int = 0
	var expected_fact_id: int = c._next_fact_id
	var today_abs: int = Agronomy.abs_day(y, m, d)
	for l in g["lots"]:
		if int(l["quantity_he"]) <= 0: continue
		var age_before: int = int(l["age_days"])
		var natural: int = int(td["loss_bp_by_month"][m - 1])
		var reasons: Array = ["month_end_spoilage", "season_base"]
		if (td["rodent_months"] as Array).has(m):
			natural += int(td["rodent_loss_bp"])
			reasons.append("rodent_season")
		if age_before >= int(td["aged_after_months"]) * int(_p(c)["days_per_month"]):
			natural += int(td["aged_extra_loss_bp"])
			reasons.append("aged_grain")
		var natural_eff: int = mini(10000, natural)
		var misc_applied: int = mini(misc_sampled, 10000 - natural_eff)
		var rate: int = natural_eff + misc_applied
		if misc_applied > 0:
			reasons.append("misc_storage_loss")
		var raw: int = int(l["quantity_he"]) * rate + int(g["spoilage_carries"].get(str(int(l["lot_id"])), 0))
		var loss: int = raw / 10000
		if loss > int(l["quantity_he"]): loss = int(l["quantity_he"])
		var after_qty: int = int(l["quantity_he"]) - loss
		var rem: int = raw % 10000
		l["quantity_he"] = after_qty
		l["age_days"] = age_before + int(_p(c)["days_per_month"])
		if after_qty > 0 and rem > 0:
			g["spoilage_carries"][str(int(l["lot_id"]))] = rem
		else:
			g["spoilage_carries"].erase(str(int(l["lot_id"])))
		entries.append({"lot_id": int(l["lot_id"]), "crop_id": str(l["crop_id"]), "account": str(l["account"]), "quantity_before_he": int(l["quantity_he"]) + loss, "natural_loss_bp": natural_eff, "misc_loss_bp_applied": misc_applied, "loss_bp": rate, "loss_rate_reasons": reasons, "age_days_before": age_before, "age_days_after": int(l["age_days"]), "loss_he": loss, "quantity_after_he": after_qty, "carry_after_bp": rem})
		total_loss += loss
	_drop_empty(g)
	var fact: Dictionary = c._append_fact({"kind": "spoilage_loss", "date": c._date_dict(y, m, d), "region_id": rid, "granary_id": str(g["granary_id"]), "month_key": mk, "settled_abs_day": today_abs, "reason": "month_end_spoilage", "misc_roll": misc_roll, "misc_loss_event_chance_bp": misc_chance, "misc_loss_max_bp": misc_max, "misc_loss_bp_sampled": misc_sampled, "entries": entries, "total_loss_he": total_loss})
	g["settled_months"][mk] = true
	g["last_settled_ym"] = target_ym
	c._idempotency_keys[idem] = true
	_rebuild(g)
	fact["total_after_he"] = _total(g)
	if expected_fact_id >= 1 and expected_fact_id <= c._ledger.size():
		c._ledger[expected_fact_id - 1] = fact.duplicate(true)
	return c._ok([fact])

## 岁末只从 general 的可用余量按表定 bp 补 relief，不挤占其他账户。
static func relief_all(c: RefCounted, y: int, m: int, d: int) -> Dictionary:
	var facts: Array = []
	for rid in c._ordered_region_ids():
		var r: Dictionary = _relief_one(c, str(rid), y, m, d)
		if not bool(r.get("ok", false)): return r
		facts.append_array(r.get("facts", []))
	return c._ok(facts)

static func _relief_one(c: RefCounted, rid: String, y: int, m: int, d: int) -> Dictionary:
	var g: Dictionary = _g(c, rid)
	var yk: String = str(y)
	if (g["relief_years"] as Dictionary).has(yk):
		var idem0: String = "relief_refill|%s|%s" % [rid, yk]
		if not c._idempotency_keys.has(idem0): return c._fail("STATE_CORRUPT", "补粮 marker 与幂等键不一致")
		return c._ok([])
	var target: int = int(_p(c)["relief_target_he"])
	var before_relief: int = _balance(g, "relief")
	var gen: int = _balance(g, "general")
	var need: int = maxi(0, target - before_relief)
	var bp: int = int(_p(c)["relief_refill_bp"])
	var allowed: int = c._mul_bp(gen, bp)
	var plan: int = mini(mini(need, allowed), gen)
	var candidates: Array = []
	for cd in c._tables["crops"]["crops"]:
		if str(cd["output_kind"]) == "grain": candidates.append(str(cd["id"]))
	candidates.sort()
	var out: Array = []
	var qty: int = 0
	if plan > 0:
		var moved: Array = _consume_in_place(c, g, "general", candidates, plan, false)
		for mv in moved:
			qty += int(mv["quantity_he"])
			var nlid: int = _add_lot(c, g, "relief", str(mv["crop_id"]), int(mv["quantity_he"]), int(mv["stored_day"]), int(mv["source_fact_id"]), int(mv["age_days"]))
			out.append({"lot_id": nlid, "crop_id": str(mv["crop_id"]), "quantity_he": int(mv["quantity_he"])})
		_rebuild(g)
	var facts: Array = []
	if qty > 0:
		facts.append(c._append_fact({"kind": "relief_refill", "date": c._date_dict(y, m, d), "region_id": rid, "granary_id": str(g["granary_id"]), "year": y, "from_account": "general", "to_account": "relief", "refill_bp": bp, "general_before_he": gen, "general_after_he": gen - qty, "relief_before_he": before_relief, "relief_after_he": before_relief + qty, "target_he": target, "qty_he": qty, "refill_lots": out, "reason": "relief_refill"}))
	var shortage: int = maxi(0, target - before_relief - qty)
	if shortage > 0:
		facts.append(c._append_fact({"kind": "relief_refill_shortfall", "date": c._date_dict(y, m, d), "region_id": rid, "granary_id": str(g["granary_id"]), "year": y, "target_he": target, "shortfall_he": shortage, "reason": "available_general_or_rate_limit", "relief_after_he": before_relief + qty}))
	g["relief_years"][yk] = true
	c._idempotency_keys["relief_refill|%s|%s" % [rid, yk]] = true
	return c._ok(facts)

static func _txn_stocktake(c: RefCounted, t: Dictionary, y: int, m: int, d: int) -> Dictionary:
	var ferr: String = _fields(t, ["kind", "region_id", "granary_id", "counted_he_by_account", "surplus_crop_id", "reason"], ["kind", "region_id", "counted_he_by_account"])
	if ferr != "": return c._fail("INVALID_ARGUMENT", ferr)
	var rc: Dictionary = c._check_region(t["region_id"])
	if not bool(rc.ok): return rc
	var rid: String = str(t["region_id"])
	var g: Dictionary = _g(c, rid)
	if t.has("granary_id") and (typeof(t["granary_id"]) != TYPE_STRING or str(t["granary_id"]) != str(g["granary_id"])): return c._fail("WRONG_GRANARY", "granary_id 不属于地区")
	var counted: Variant = t["counted_he_by_account"]
	if typeof(counted) != TYPE_DICTIONARY or not c._has_exact_keys(counted, ACCOUNTS): return c._fail("INVALID_ARGUMENT", "counted_he_by_account 必须恰含四账户")
	var ct: int = 0
	for a in ACCOUNTS:
		if not _is_int(counted[a]) or int(counted[a]) < 0 or int(counted[a]) > 1000000000: return c._fail("INVALID_QUANTITY", "实盘数必须为非负整数")
		ct += int(counted[a])
	if ct > int(g["capacity_he"]): return c._fail("STORAGE_OVER_CAPACITY", "实盘总量超过仓容")
	var scrop: String = str(t.get("surplus_crop_id", _p(c)["default_stocktake_crop_id"]))
	var cr: Dictionary = c._crop_or_error(scrop)
	if cr.is_empty() or str(cr["output_kind"]) != "grain": return c._fail("INVALID_CROP", "盘盈作物必须为籽粒作物")
	if t.has("reason") and not _text(t["reason"], 96): return c._fail("INVALID_ARGUMENT", "reason 非法")
	var today_abs: int = Agronomy.abs_day(y, m, d)
	var facts: Array = []
	for a2 in ACCOUNTS:
		var book: int = _balance(g, str(a2))
		var actual: int = int(counted[a2])
		if actual < book:
			var q: int = book - actual
			var expected_fact_id: int = c._next_fact_id
			# 盘亏按该账户内全部实物批次统一全局 FIFO；seed 同时含 grain 与 hemp，不得漏扣。
			var actual_crops: Array = []
			for la in g["lots"]:
				if str(la["account"]) == str(a2) and not actual_crops.has(str(la["crop_id"])):
					actual_crops.append(str(la["crop_id"]))
			actual_crops.sort()
			var moved: Array = _consume_in_place(c, g, str(a2), actual_crops, q, false)
			var short: Dictionary = c._append_fact({"kind": "stocktake_shortage", "date": c._date_dict(y, m, d), "region_id": rid, "granary_id": str(g["granary_id"]), "account": str(a2), "counted_he": actual, "book_before_he": book, "qty_he": q, "variance_he": -q, "withdrawals": moved, "reason": str(t.get("reason", "stocktake_shortage"))})
			facts.append(short)
		elif actual > book:
			var q2: int = actual - book
			var expected_id: int = c._next_fact_id
			var lid: int = _add_lot(c, g, str(a2), scrop, q2, today_abs, expected_id, 0)
			_rebuild(g)
			facts.append(c._append_fact({"kind": "stocktake_surplus", "date": c._date_dict(y, m, d), "region_id": rid, "granary_id": str(g["granary_id"]), "account": str(a2), "crop_id": scrop, "counted_he": actual, "book_before_he": book, "qty_he": q2, "variance_he": q2, "lot_id": lid, "reason": str(t.get("reason", "stocktake_surplus"))}))
	return c._ok(facts)

static func dispatch(c: RefCounted, kind: String, t: Dictionary, y: int, m: int, d: int) -> Dictionary:
	match kind:
		"store": return _txn_store(c, t, y, m, d)
		"earmark": return _txn_earmark(c, t, y, m, d)
		"withdraw": return _txn_withdraw(c, t, y, m, d)
		"stocktake": return _txn_stocktake(c, t, y, m, d)
		"settle_month": return _txn_spoilage(c, t, y, m, d)
		"sow": return _txn_sow(c, t, y, m, d)
		"harvest": return _txn_harvest(c, t, y, m, d)
		"set_fallow": return c._txn_set_fallow(t, y, m, d)
		"labor_allocate", "transfer_people", "hidden_attachment": return c.apply_transaction_legacy(t, y, m, d)
	return c._fail("UNKNOWN_TRANSACTION_KIND", "未支持 W3-04 事务类型：%s" % kind)

static func validate_v4_state(c: RefCounted, state: Variant) -> String:
	if typeof(state) != TYPE_DICTIONARY:
		return "state 必须为字典"
	var st: Dictionary = state as Dictionary
	if not c._has_exact_keys(st, ["active_nation_id", "regions", "agronomy", "granaries"]):
		return "state 字段不符（v4 应为 active_nation_id/regions/agronomy/granaries）"
	if typeof(st["granaries"]) != TYPE_DICTIONARY or not c._has_exact_keys(st["granaries"], ["version", "regions"]) or not _is_int(st["granaries"]["version"]) or int(st["granaries"]["version"]) != 1:
		return "granaries 顶层字段非法"
	if typeof(st["granaries"]["regions"]) != TYPE_DICTIONARY or typeof(st["regions"]) != TYPE_DICTIONARY:
		return "granaries.regions/state.regions 必须为字典"
	var rids: Array = c._ordered_region_ids()
	if not c._has_exact_keys(st["granaries"]["regions"], rids):
		return "granaries.regions 必须且仅含激活国 2 地区"
	if not c._has_exact_keys(st["regions"], rids):
		return "state.regions 必须且仅含激活国 2 地区"
	# 将 v4 已接管的 seed 账户还原成 v3 校验视图；实际 v4 地区不得保留会重复计库的 seed_store。
	var view: Dictionary = {"active_nation_id": st["active_nation_id"], "regions": {}, "agronomy": st["agronomy"]}
	for rid0 in rids:
		var rv: Variant = st["regions"].get(rid0, null)
		if typeof(rv) != TYPE_DICTIONARY:
			return "state.regions.%s 必须为字典" % rid0
		if (rv as Dictionary).has("seed_store"):
			return "v4 地区不得保留重复的 seed_store"
		var r1: Dictionary = (rv as Dictionary).duplicate(true)
		var seed_view: Dictionary = {}
		for cd in c._tables["crops"]["crops"]:
			seed_view[str(cd["id"])] = 0
		var gv0: Variant = st["granaries"]["regions"].get(rid0, null)
		if typeof(gv0) == TYPE_DICTIONARY and typeof((gv0 as Dictionary).get("lots", null)) == TYPE_ARRAY:
			for lv in (gv0 as Dictionary)["lots"]:
				if typeof(lv) == TYPE_DICTIONARY and str((lv as Dictionary).get("account", "")) == "seed" and seed_view.has(str((lv as Dictionary).get("crop_id", ""))) and _is_int((lv as Dictionary).get("quantity_he", null)):
					seed_view[str((lv as Dictionary)["crop_id"])] = int(seed_view[str((lv as Dictionary)["crop_id"])]) + int((lv as Dictionary)["quantity_he"])
		r1["seed_store"] = seed_view
		view["regions"][rid0] = r1
	var base_err: String = c._validate_state_v3(view)
	if base_err != "":
		return base_err
	var crops: Array = []
	for cd2 in c._tables["crops"]["crops"]:
		crops.append(str(cd2["id"]))
	var init_by_rid: Dictionary = {}
	for row in c._tables["initial_granaries"]["granaries"]:
		init_by_rid[str(row["region_id"])] = row
	var all_lids: Dictionary = {}
	var all_lot_keys: Dictionary = {}
	for rid in rids:
		var g: Variant = st["granaries"]["regions"][rid]
		if typeof(g) != TYPE_DICTIONARY or not c._has_exact_keys(g, ["granary_id", "granary_type", "capacity_he", "accounts", "lots", "spoilage_carries", "settled_months", "last_settled_ym", "relief_years"]):
			return "granaries.%s 字段不符" % rid
		var gd: Dictionary = g as Dictionary
		var row0: Dictionary = init_by_rid[rid]
		if typeof(gd["granary_id"]) != TYPE_STRING or str(gd["granary_id"]) != str(row0["granary_id"]) or str(gd["granary_type"]) != str(row0["granary_type"]) or not _is_int(gd["capacity_he"]) or int(gd["capacity_he"]) != int(row0["capacity_he"]):
			return "granary %s 身份/仓型/静态容量被篡改" % rid
		if typeof(gd["accounts"]) != TYPE_DICTIONARY or not c._has_exact_keys(gd["accounts"], ACCOUNTS):
			return "granary %s.accounts 必须恰含四账户" % rid
		for a in ACCOUNTS:
			var av: Variant = gd["accounts"][a]
			if typeof(av) != TYPE_DICTIONARY or not c._has_exact_keys(av, ["quantity_he"]) or not _is_int(av["quantity_he"]) or int(av["quantity_he"]) < 0 or int(av["quantity_he"]) > 1000000000:
				return "granary %s.accounts.%s 非法或为 float/负值" % [rid, str(a)]
		if typeof(gd["lots"]) != TYPE_ARRAY:
			return "granary %s.lots 必须为数组" % rid
		for a2 in ACCOUNTS:
			var check: Dictionary = {"lots": gd["lots"], "accounts": {"general": {"quantity_he": 0}, "seed": {"quantity_he": 0}, "relief": {"quantity_he": 0}, "military": {"quantity_he": 0}}}
			_rebuild(check)
			if int((check["accounts"] as Dictionary)[a2]["quantity_he"]) != int(gd["accounts"][a2]["quantity_he"]):
				return "granary %s.accounts.%s 与批次合计不闭合" % [rid, a2]
		if _total(gd) > int(gd["capacity_he"]):
			return "granary %s 总库存超过容量" % rid
		for lv2 in gd["lots"]:
			if typeof(lv2) != TYPE_DICTIONARY or not c._has_exact_keys(lv2, ["lot_id", "crop_id", "account", "quantity_he", "stored_day", "source_fact_id", "age_days"]):
				return "granary %s lot 字段不符" % rid
			var l: Dictionary = lv2 as Dictionary
			if not _is_int(l["lot_id"]) or int(l["lot_id"]) < 1 or int(l["lot_id"]) >= int(c._next_lot_id) or all_lids.has(int(l["lot_id"])):
				return "lot_id 重复/越界或非整数"
			all_lids[int(l["lot_id"])] = true
			all_lot_keys[str(int(l["lot_id"]))] = true
			if typeof(l["crop_id"]) != TYPE_STRING or not crops.has(str(l["crop_id"])) or (str(l["crop_id"]) == "hemp" and str(l["account"]) != "seed") or typeof(l["account"]) != TYPE_STRING or not ACCOUNTS.has(str(l["account"])):
				return "lot 作物/账户非法"
			if not _is_int(l["quantity_he"]) or int(l["quantity_he"]) <= 0 or int(l["quantity_he"]) > 1000000000 or not _is_int(l["stored_day"]) or not _is_int(l["source_fact_id"]) or not _is_int(l["age_days"]) or int(l["age_days"]) < 0 or int(l["age_days"]) % int(_p(c)["days_per_month"]) != 0:
				return "lot 数量/日期/龄非法（不允许 float/非正批次）"
			var stored_abs: int = int(l["stored_day"])
			if stored_abs < Agronomy.abs_day(-770, 1, 1) or stored_abs > Agronomy.abs_day(100000, 12, 30):
				return "lot stored_day 越界"
		if typeof(gd["spoilage_carries"]) != TYPE_DICTIONARY or typeof(gd["settled_months"]) != TYPE_DICTIONARY or typeof(gd["relief_years"]) != TYPE_DICTIONARY:
			return "granary %s 余数/月结/岁末容器非法" % rid
		for ck in gd["spoilage_carries"].keys():
			if typeof(ck) != TYPE_STRING or not all_lot_keys.has(str(ck)) or not _is_int(gd["spoilage_carries"][ck]) or int(gd["spoilage_carries"][ck]) <= 0 or int(gd["spoilage_carries"][ck]) > 9999:
				return "granary %s.spoilage_carries 非法" % rid
		# 此处 all_lot_keys 是跨仓集合；必须逐仓验证键属于本仓存活批次。
		var local_keys: Dictionary = {}
		for lv3 in gd["lots"]:
			local_keys[str(int((lv3 as Dictionary)["lot_id"]))] = true
		for ck2 in gd["spoilage_carries"].keys():
			if not local_keys.has(str(ck2)):
				return "granary %s.spoilage_carries 存在无主/非规范/已清空批次余数：%s" % [rid, str(ck2)]
		for k in gd["settled_months"].keys():
			if typeof(k) != TYPE_STRING or typeof(gd["settled_months"][k]) != TYPE_BOOL or not bool(gd["settled_months"][k]):
				return "granary %s.settled_months 非法" % rid
			if parse_month_key(str(k)) == -2147483647:
				return "granary %s.settled_months 非规范月键：%s" % [rid, str(k)]
			if not c._idempotency_keys.has("settle_month|%s|%s" % [rid, str(k)]):
				return "granary %s 月结 marker 无幂等键" % rid
		for k2 in gd["relief_years"].keys():
			if typeof(k2) != TYPE_STRING or typeof(gd["relief_years"][k2]) != TYPE_BOOL or not bool(gd["relief_years"][k2]):
				return "granary %s.relief_years 非法" % rid
			if not c._idempotency_keys.has("relief_refill|%s|%s" % [rid, str(k2)]):
				return "granary %s 补粮 marker 无幂等键" % rid
		if not _is_int(gd["last_settled_ym"]) or int(gd["last_settled_ym"]) < -1000000000:
			return "granary %s.last_settled_ym 非法" % rid
		var max_ym: int = -1000000000
		for k3 in gd["settled_months"].keys():
			max_ym = maxi(max_ym, parse_month_key(str(k3)))
		if int(gd["last_settled_ym"]) != max_ym:
			return "granary %s.last_settled_ym 与实际最大月结 marker 不一致" % rid
	return ""

## 反解规范月键 %d-%02d；不合法返回 INT_MIN。
static func parse_month_key(mk: String) -> int:
	var parts: PackedStringArray = mk.substr(1).split("-", true) if mk.begins_with("-") else mk.split("-", true)
	if parts.size() != 2:
		return -2147483647
	var ys: String = ("-" + parts[0]) if mk.begins_with("-") else parts[0]
	var ms: String = parts[1]
	if ys == "" or ms.length() != 2 or not ms.is_valid_int():
		return -2147483647
	if ys.begins_with("-"):
		if ys.length() < 2 or ys.substr(1).begins_with("0"):
			return -2147483647
	else:
		if ys.length() != 1 and ys.begins_with("0"):
			return -2147483647
	if not ys.is_valid_int():
		return -2147483647
	var y: int = int(ys)
	var m: int = int(ms)
	if y < -100000 or y > 100000 or m < 1 or m > 12 or mk != "%d-%02d" % [y, m]:
		return -2147483647
	return y * 12 + m

## 快照时钟关系：已月结键不晚于当前月；day<30 时当前月尚未月结（day==30 当天可尚未月结，也可已手工结清当月）。
## 岁末未保护补粮只在年末日推进后才发生：marker 年份的 12-30 必须严格早于当前绝对日，12-30 当天可尚未补粮。
static func validate_temporal_v4(state: Dictionary, y: int, m: int, d: int) -> String:
	var cur: int = y * 12 + m
	var today_abs: int = Agronomy.abs_day(y, m, d)
	for rid in state["granaries"]["regions"].keys():
		var g: Dictionary = state["granaries"]["regions"][rid]
		var last: int = int(g["last_settled_ym"])
		if last > cur or (d < 30 and last == cur):
			return "granary %s.last_settled_ym 晚于时钟允许的月结边界" % str(rid)
		for mk in g["settled_months"].keys():
			var pm: int = parse_month_key(str(mk))
			if pm > cur or (d < 30 and pm == cur):
				return "granary %s 月结 marker 晚于/超出时钟：%s" % [str(rid), str(mk)]
		for yk in g["relief_years"].keys():
			if typeof(yk) != TYPE_STRING or not str(yk).is_valid_int():
				return "granary %s.relief_years 非规范年份：%s" % [str(rid), str(yk)]
			var ry: int = int(str(yk))
			if str(ry) != str(yk) or ry < -100000 or ry > 100000:
				return "granary %s.relief_years 非规范年份：%s" % [str(rid), str(yk)]
			if Agronomy.abs_day(ry, 12, 30) >= today_abs:
				return "granary %s 岁末未保护补粮 marker 早于/等于年末日推进：%s" % [str(rid), str(yk)]
	return ""

static func check_fact(c: RefCounted, f: Dictionary, expected_id: int, rid: String) -> String:
	var kind: String = str(f["kind"])
	var date: Dictionary = f["date"]
	if kind == "harvest_yield":
		# 缺陷A（第三轮复审）：schema>=4 时籽粒收获必须已完成 W3-04 过账，绝不允许把真实籽粒收获回滚成 PENDING/旧域形态绕过入库与库存对账。
		# 仅非籽粒作物（hemp/fiber，其库存仍归 W3-02 副产品、过账状态为 POSTED_W3_02_BYPRODUCTS）走冻结 v3 校验；旧 schema<4 不进入本函数。
		if c._schema_version >= 4:
			var cr0: Dictionary = c._crop_or_error(str(f.get("crop_id", "")))
			if cr0.is_empty():
				return "ledger[%d] GRANARY_REPLAY_UNPOSTED_GRAIN_HARVEST：v4 harvest_yield 作物未知，不能按非籽粒旧域放行" % expected_id
			if str(cr0["output_kind"]) == "grain" and str(f.get("inventory_posting_status", "")) != "POSTED_W3_04_GRANARY":
				return "ledger[%d] GRANARY_REPLAY_UNPOSTED_GRAIN_HARVEST：v4 籽粒收获必须为 POSTED_W3_04_GRANARY 且过账字段完整，拒绝 PENDING/未过账形态" % expected_id
		if str(f.get("inventory_posting_status", "")) == "POSTED_W3_04_GRANARY":
			var allowed: Array = ["fact_id", "kind", "yield_basis", "date", "region_id", "plot_id", "crop_id", "timely", "sown_abs_day", "expected_harvest_abs_day", "harvest_abs_day", "sown_area_mu", "plot_area_mu", "output_kind", "output_units", "output_breakdown", "yield_breakdown", "fertility_breakdown", "inventory_posting_status", "same_crop_streak_before", "same_crop_streak_after", "granary_id", "seed_reserved_he", "general_stored_he", "stored_he", "overflow_loss_he", "stored_lots", "granary_total_before_he", "granary_total_after_he", "capacity_he"]
			if not c._has_exact_keys(f, allowed): return "ledger[%d] v4 harvest_yield 过账字段不符" % expected_id
			var cid: String = str(f["crop_id"])
			var cr: Dictionary = c._crop_or_error(cid)
			if cr.is_empty() or str(cr["output_kind"]) != "grain": return "ledger[%d] v4 POSTED 收获必须为籽粒" % expected_id
			for key in ["output_units", "sown_area_mu", "plot_area_mu", "same_crop_streak_before", "same_crop_streak_after", "seed_reserved_he", "general_stored_he", "stored_he", "overflow_loss_he", "granary_total_before_he", "granary_total_after_he", "capacity_he"]:
				if not _is_int(f[key]) or int(f[key]) < 0: return "ledger[%d] v4 harvest 数值字段非法：%s" % [expected_id, key]
			if int(f["seed_reserved_he"]) + int(f["general_stored_he"]) != int(f["stored_he"]) or int(f["stored_he"]) + int(f["overflow_loss_he"]) != int(f["output_units"]) or int(f["granary_total_after_he"]) != int(f["granary_total_before_he"]) + int(f["stored_he"]) or int(f["granary_total_after_he"]) > int(f["capacity_he"]):
				return "ledger[%d] v4 收获入仓/超容溢损不闭合" % expected_id
			var plan: int = c._mul_bp(int(f["output_units"]), int(_p(c)["seed_reserve_bp"]))
			if int(f["seed_reserved_he"]) != mini(plan, int(f["stored_he"])): return "ledger[%d] 收获预留须为 min(计划,实际入库)" % expected_id
			if typeof(f["stored_lots"]) != TYPE_ARRAY or (f["stored_lots"] as Array).size() > 2: return "ledger[%d] stored_lots 非法" % expected_id
			if str(f["granary_id"]) == "" or str(f["granary_id"]) != "granary_" + rid: return "ledger[%d] 收获 granary_id 非法" % expected_id
			return ""
		if c._schema_version < 3: return "ledger[%d] 未知 harvest_yield" % expected_id
		return c._check_v3_fact(f, expected_id, rid)
	if kind == "overflow_loss":
		var req: Array = ["fact_id", "kind", "date", "region_id", "granary_id", "crop_id", "quantity_he", "net_harvest_he", "stored_he", "capacity_before_he", "capacity_he", "total_before_he", "source_fact_id", "reason"]
		if not c._has_exact_keys(f, req): return "ledger[%d] overflow_loss 字段不符" % expected_id
		if not _is_int(f["quantity_he"]) or int(f["quantity_he"]) <= 0 or int(f["quantity_he"]) != int(f["net_harvest_he"]) - int(f["stored_he"]) or int(f["stored_he"]) != int(f["capacity_he"]) - int(f["total_before_he"]) or str(f["reason"]) != "harvest_over_capacity": return "ledger[%d] overflow_loss 不闭合" % expected_id
		return ""
	if kind == "store":
		var req2: Array = ["fact_id", "kind", "date", "region_id", "granary_id", "crop_id", "account", "qty_he", "reason", "source_fact_id", "lot_id", "total_before_he", "total_after_he"]
		if not c._has_exact_keys(f, req2) or not _is_int(f["qty_he"]) or int(f["qty_he"]) <= 0 or not _is_int(f["total_before_he"]) or not _is_int(f["total_after_he"]) or int(f["total_after_he"]) != int(f["total_before_he"]) + int(f["qty_he"]): return "ledger[%d] store 字段/闭合非法" % expected_id
		return ""
	if kind == "earmark":
		if not c._has_exact_keys(f, ["fact_id", "kind", "date", "region_id", "granary_id", "from_account", "to_account", "crop_candidates", "selection", "qty_he", "reason", "moved_lots", "total_before_he", "total_after_he"]) or not _is_int(f["qty_he"]) or int(f["qty_he"]) <= 0 or int(f["total_before_he"]) != int(f["total_after_he"]) or str(f["from_account"]) != "general" or not ["seed", "relief"].has(str(f["to_account"])): return "ledger[%d] earmark 字段/守恒非法" % expected_id
		if str(_p(c)["earmark_allowed"].get(str(f["to_account"]), "")) != str(f["reason"]): return "ledger[%d] earmark reason 非白名单" % expected_id
		return ""
	if kind == "withdrawal":
		if not c._has_exact_keys(f, ["fact_id", "kind", "date", "region_id", "granary_id", "account", "reason", "crop_candidates", "selection", "qty_he", "withdrawals", "total_before_he", "total_after_he"]) or not _is_int(f["qty_he"]) or int(f["qty_he"]) <= 0 or not _is_int(f["total_before_he"]) or not _is_int(f["total_after_he"]) or int(f["total_after_he"]) != int(f["total_before_he"]) - int(f["qty_he"]): return "ledger[%d] withdrawal 字段/守恒非法" % expected_id
		if not (_p(c)["withdraw_allowed_reasons_by_account"][str(f["account"])] as Array).has(str(f["reason"])): return "ledger[%d] withdrawal reason 非白名单" % expected_id
		var sum: int = 0
		for mv in f["withdrawals"]:
			if typeof(mv) != TYPE_DICTIONARY or not _is_int(mv.get("quantity_he", null)) or int(mv["quantity_he"]) <= 0: return "ledger[%d] withdrawal 批次非法" % expected_id
			sum += int(mv["quantity_he"])
		if sum != int(f["qty_he"]): return "ledger[%d] withdrawal 逐批不闭合" % expected_id
		return ""
	if kind == "spoilage_loss":
		if not c._has_exact_keys(f, ["fact_id", "kind", "date", "region_id", "granary_id", "month_key", "settled_abs_day", "reason", "misc_roll", "misc_loss_event_chance_bp", "misc_loss_max_bp", "misc_loss_bp_sampled", "entries", "total_loss_he", "total_after_he"]) or not _is_int(f["total_loss_he"]) or int(f["total_loss_he"]) < 0 or not _is_int(f["total_after_he"]) or typeof(f["entries"]) != TYPE_ARRAY or str(f["reason"]) != "month_end_spoilage": return "ledger[%d] spoilage_loss 字段非法" % expected_id
		if not _is_int(f["misc_roll"]) or int(f["misc_roll"]) < 0 or int(f["misc_roll"]) > 9999 or not _is_int(f["misc_loss_bp_sampled"]) or int(f["misc_loss_bp_sampled"]) < 0: return "ledger[%d] spoilage misc 审计字段非法" % expected_id
		var ss: int = 0
		for e in f["entries"]:
			if typeof(e) != TYPE_DICTIONARY or not _is_int(e.get("quantity_before_he", null)) or not _is_int(e.get("quantity_after_he", null)) or not _is_int(e.get("loss_bp", null)) or not _is_int(e.get("loss_he", null)) or int(e["quantity_before_he"]) <= 0 or int(e["quantity_after_he"]) < 0 or int(e["quantity_before_he"]) - int(e["quantity_after_he"]) != int(e["loss_he"]): return "ledger[%d] spoilage_loss 批次不闭合" % expected_id
			ss += int(e["loss_he"])
		if ss != int(f["total_loss_he"]): return "ledger[%d] spoilage_loss 合计不闭合" % expected_id
		return ""
	if kind == "relief_refill":
		if not c._has_exact_keys(f, ["fact_id", "kind", "date", "region_id", "granary_id", "year", "from_account", "to_account", "refill_bp", "general_before_he", "general_after_he", "relief_before_he", "relief_after_he", "target_he", "qty_he", "refill_lots", "reason"]) or str(f["from_account"]) != "general" or str(f["to_account"]) != "relief" or not _is_int(f["qty_he"]) or int(f["qty_he"]) <= 0 or int(f["general_before_he"]) - int(f["general_after_he"]) != int(f["qty_he"]) or int(f["relief_after_he"]) - int(f["relief_before_he"]) != int(f["qty_he"]) or int(f["relief_after_he"]) > int(f["target_he"]) or int(f["qty_he"]) > c._mul_bp(int(f["general_before_he"]), int(f["refill_bp"])): return "ledger[%d] relief_refill 越目标/挤占/不闭合" % expected_id
		return ""
	if kind == "relief_refill_shortfall":
		if not c._has_exact_keys(f, ["fact_id", "kind", "date", "region_id", "granary_id", "year", "target_he", "shortfall_he", "reason", "relief_after_he"]) or not _is_int(f["shortfall_he"]) or int(f["shortfall_he"]) <= 0 or int(f["target_he"]) - int(f["relief_after_he"]) != int(f["shortfall_he"]): return "ledger[%d] relief_refill_shortfall 不闭合" % expected_id
		return ""
	if kind == "stocktake_surplus":
		if not c._has_exact_keys(f, ["fact_id", "kind", "date", "region_id", "granary_id", "account", "crop_id", "counted_he", "book_before_he", "qty_he", "variance_he", "lot_id", "reason"]) or not _is_int(f["qty_he"]) or int(f["qty_he"]) <= 0 or int(f["counted_he"]) - int(f["book_before_he"]) != int(f["variance_he"]) or int(f["variance_he"]) != int(f["qty_he"]): return "ledger[%d] stocktake_surplus 不闭合" % expected_id
		return ""
	if kind == "stocktake_shortage":
		if not c._has_exact_keys(f, ["fact_id", "kind", "date", "region_id", "granary_id", "account", "counted_he", "book_before_he", "qty_he", "variance_he", "withdrawals", "reason"]) or not _is_int(f["qty_he"]) or int(f["qty_he"]) <= 0 or int(f["counted_he"]) - int(f["book_before_he"]) != int(f["variance_he"]) or -int(f["qty_he"]) != int(f["variance_he"]): return "ledger[%d] stocktake_shortage 不闭合" % expected_id
		return ""
	return "ledger[%d] 未知 v4 kind：%s" % [expected_id, kind]

## v4 认证：先由冻结的 W3-03 规范重演认证农艺、天气、灾害与产量；
## 再从十一表可信初态独立重放粮仓，绝不信任候选快照中的库存数值或损耗结果。
static func replay_and_verify(c: RefCounted, y: int, m: int, d: int, v6_ledger: Array = []) -> String:
	# 1) 九表投影上的 W3-03 冻结重演。仅移除 v4 自己追加的过账元数据，不修改实际账本。
	var v3tables: Dictionary = {}
	for key in EconomyLoader.V3_TABLE_KEYS:
		v3tables[key] = c._tables[key]
	var sanitized: Array = []
	var v4_post_keys: Array = ["granary_id", "seed_reserved_he", "general_stored_he", "stored_he", "overflow_loss_he", "stored_lots", "granary_total_before_he", "granary_total_after_he", "capacity_he"]
	for rawf in c._ledger:
		var fs: Dictionary = (rawf as Dictionary).duplicate(true)
		if str(fs.get("kind", "")) == "harvest_yield" and str(fs.get("inventory_posting_status", "")) == "POSTED_W3_04_GRANARY":
			for k in v4_post_keys:
				fs.erase(k)
			fs["inventory_posting_status"] = "PENDING_W3_04_NOT_POSTED"
		sanitized.append(fs)
	var v: RefCounted = load("res://godot/scripts/economy/economy_core.gd").new()
	v._setup(v3tables, EconomyLoader.hash_tables_v3(v3tables), 3)
	v._state = c._state.duplicate(true)
	v._state.erase("granaries")
	var derr: String = v._replay_agronomy_v3(sanitized, v6_ledger)
	if derr != "":
		return derr

	# 2) 同版本内核从可信初态重放所有粮仓动作、月损耗、岁末补粮。
	var built: Dictionary = init_v4(load("res://godot/scripts/economy/economy_core.gd").new(), c.active_nation_id(), c._tables)
	if not bool(built.get("ok", false)):
		return "REPLAY_INIT_FAILED：" + str(built.get("error", ""))
	var t: RefCounted = built["core"]
	var expected: Array = []
	var actual_granary_kinds: Array = ["store", "earmark", "withdrawal", "spoilage_loss", "relief_refill", "relief_refill_shortfall", "stocktake_surplus", "stocktake_shortage", "overflow_loss"]
	var sorted_rids: Array = t._ordered_region_ids()
	sorted_rids.sort()
	for fv in c._ledger:
		var f: Dictionary = fv as Dictionary
		var kind: String = str(f["kind"])
		var fy: int = int(f["date"]["year"])
		var fm: int = int(f["date"]["month"])
		var fd: int = int(f["date"]["day"])
		# 缺陷A：凡 schema>=4 的 harvest_yield，先按作物输出类型判定入口；籽粒（output_kind=grain）只允许 POSTED_W3_04_GRANARY 分支负责入库+产粮+对账，
		# 其余状态一律拒，不允许落进 legacy 白名单被 continue 忽略；非籽粒（fiber）才允许走旧域消费。
		if kind == "harvest_yield" and c._schema_version >= 4:
			var crh: Dictionary = t._crop_or_error(str(f.get("crop_id", "")))
			if crh.is_empty():
				return "GRANARY_REPLAY_UNPOSTED_GRAIN_HARVEST：fact_id=%d harvest_yield 作物未知，拒绝 legacy 放行" % int(f["fact_id"])
			if str(crh["output_kind"]) == "grain" and str(f.get("inventory_posting_status", "")) != "POSTED_W3_04_GRANARY":
				return "GRANARY_REPLAY_UNPOSTED_GRAIN_HARVEST：fact_id=%d v4 籽粒收获（crop=%s）不得为未过账 PENDING/legacy 形态" % [int(f["fact_id"]), str(f["crop_id"])]
		# 1) 前一条触发事实排队的派生事实（收获溢损、同一次岁末的其他仓事实）：只消费、不再触发，必须逐字命中。
		if not expected.is_empty():
			var want: Dictionary = expected.pop_front()
			if EconomyLoader.canonical_text(want) != EconomyLoader.canonical_text(f):
				return "GRANARY_REPLAY_FACT_MISMATCH：账本 fact_id=%d 与规范重演不一致（期望 %s，实得 %s）" % [int(f["fact_id"]), str(want.get("kind", "")), kind]
			continue
		# 2) 粮仓自有事实：每条都必须由一次重演触发并亲自产出自身；空产出（幂等空转/重复事实）或本内核不会生成的 kind 一律拒绝。
		var produced: Array = []
		if kind == "sow":
			var rid_s: String = str(f["region_id"])
			if not t._state["regions"].has(rid_s):
				return "GRANARY_REPLAY_CROSS_NATION"
			var cid_s: String = str(f["crop_id"])
			var g_s: Dictionary = _g(t, rid_s)
			var used: int = int(f["seed_used_he"])
			if int(f["sown_area_mu"]) * int(f["seed_rate_he_per_mu"]) != used or int(f["seed_balance_before_he"]) != _balance(g_s, "seed", cid_s) or used < 0 or used > _balance(g_s, "seed", cid_s):
				return "GRANARY_REPLAY_SOW_MISMATCH：fact_id=%d 种子预留/实扣与可信库存不符" % int(f["fact_id"])
			if used > 0:
				_consume_in_place(t, g_s, "seed", [cid_s], used, true)
			continue
		elif kind == "harvest_yield" and str(f.get("inventory_posting_status", "")) == "POSTED_W3_04_GRANARY":
			t._next_fact_id = int(f["fact_id"])
			var base: Dictionary = {}
			for k2 in f.keys():
				if k2 != "fact_id" and not v4_post_keys.has(k2):
					base[k2] = f[k2]
			base["inventory_posting_status"] = "PENDING_W3_04_NOT_POSTED"
			var af: Dictionary = t._append_fact(base)
			var g_h: Dictionary = _g(t, str(f["region_id"]))
			produced = _post_harvest(t, g_h, af, str(f["region_id"]), str(f["crop_id"]), int(f["output_units"]), int(f["harvest_abs_day"]), int(f["fact_id"]), fy, fm, fd)
		elif kind == "settle_month" or kind == "spoilage_loss":
			# 每仓每未结月按 region_id 升序各结算一次：重演同样强制该顺序，逆序账本或当月重复事实直接拒。
			if typeof(f["region_id"]) != TYPE_STRING or not sorted_rids.has(str(f["region_id"])):
				return "GRANARY_REPLAY_CROSS_NATION"
			var g_pre: Dictionary = _g(t, str(f["region_id"]))
			var mk_pre: String = str(f["month_key"])
			if not (g_pre["settled_months"] as Dictionary).has(mk_pre):
				for rprev in sorted_rids:
					if str(rprev) == str(f["region_id"]):
						break
					if not (_g(t, str(rprev))["settled_months"] as Dictionary).has(mk_pre):
						return "GRANARY_REPLAY_SETTLEMENT_ORDER：月结未按 region_id 升序：%s 早于 %s 结算 %s" % [str(f["region_id"]), str(rprev), mk_pre]
			t._next_fact_id = int(f["fact_id"])
			# 账本对外 kind 为 spoilage_loss；事务入口名是 settle_month。
			var rs: Dictionary = _txn_spoilage(t, {"kind": "settle_month", "region_id": f["region_id"], "granary_id": f["granary_id"], "month_key": f["month_key"], "misc_roll": f["misc_roll"]}, fy, fm, fd)
			if not bool(rs.get("ok", false)):
				return "GRANARY_REPLAY_SETTLE_REJECTED：%s %s" % [str(rs.get("code", "")), str(rs.get("message", ""))]
			produced = rs.get("facts", [])
		elif kind == "relief_refill" or kind == "relief_refill_shortfall":
			# 岁末未保护补粮只以岁末日(12-30)为事实日期；按台账日期核验，不信任候选自述年份。
			if fm != 12 or fd != 30 or not _is_int(f.get("year", null)) or int(f["year"]) != fy:
				return "GRANARY_REPLAY_FACT_DATE_INVALID：岁末未保护补粮事实必须为对应年份的 12-30（fact_id=%d）" % int(f["fact_id"])
			t._next_fact_id = int(f["fact_id"])
			var rr: Dictionary = relief_all(t, fy, fm, fd)
			if not bool(rr.get("ok", false)):
				return "GRANARY_REPLAY_RELIEF_REJECTED：%s" % str(rr.get("message", ""))
			produced = rr.get("facts", [])
		elif actual_granary_kinds.has(kind):
			if kind == "overflow_loss":
				return "GRANARY_REPLAY_ORPHAN_OVERFLOW：fact_id=%d 无对应规范收获过账" % int(f["fact_id"])
			t._next_fact_id = int(f["fact_id"])
			var req: Dictionary = {"kind": kind}
			for kk in ["region_id", "granary_id", "crop_id", "account", "qty_he", "reason", "to_account", "from_account", "crop_candidates", "crop_id"]:
				if f.has(kk):
					req[kk] = f[kk]
			if kind == "store":
				req["source_fact_id"] = f["source_fact_id"]
			elif kind == "earmark":
				req.erase("crop_candidates")
				if str(f["selection"]) != "explicit_crop_order":
					req.erase("crop_id")
			elif kind == "withdrawal":
				req.erase("crop_id")
				if str(f["selection"]) != "explicit_crop_order":
					req.erase("crop_candidates")
			elif kind == "stocktake_shortage" or kind == "stocktake_surplus":
				var ts: RefCounted = t
				var tt_rid: String = str(f["region_id"])
				var tg: Dictionary = _g(ts, tt_rid)
				var counted_req: Dictionary = {}
				for acc in ACCOUNTS:
					counted_req[str(acc)] = _balance(tg, str(acc))
				counted_req[str(f["account"])] = int(counted_req[str(f["account"])]) + int(f["variance_he"])
				req = {"kind": "stocktake", "region_id": tt_rid, "granary_id": f["granary_id"], "counted_he_by_account": counted_req, "reason": f["reason"]}
				if kind == "stocktake_surplus":
					req["surplus_crop_id"] = f["crop_id"]
			var dkind: String = kind
			if kind == "withdrawal": dkind = "withdraw"
			elif kind == "stocktake_shortage" or kind == "stocktake_surplus": dkind = "stocktake"
			var rg: Dictionary = dispatch(t, dkind, req, fy, fm, fd)
			if not bool(rg.get("ok", false)):
				return "GRANARY_REPLAY_ACTION_REJECTED：fact_id=%d %s %s" % [int(f["fact_id"]), kind, str(rg.get("message", ""))]
			produced = rg.get("facts", [])
		elif kind == "bridge_general_withdrawal":
			if not c._v8_bridge_enabled:
				return "GRANARY_REPLAY_UNEXPECTED_FACT_KIND：fact_id=%d kind=%s 非本内核可生成/可认证的旧域事实" % [int(f["fact_id"]), kind]
			t._next_fact_id = int(f["fact_id"])
			var rb: Dictionary = load("res://godot/scripts/economy/w3_v8_bridge.gd").replay_general_withdrawal(t, f)
			if str(rb.get("error", "")) != "":
				return str(rb["error"])
			produced = rb.get("produced", [])
		else:
			# 旧域事实必须落在明确白名单内：它们由 W3-03 冻结重演与 v3 结构校验（_check_fact/_check_v3_fact）消费，不产粮仓事实。
			# 白名单外（含 settle_month/granary/未知 kind 等）在本内核不会生成，一律拒，不能静默当旧事实放行。
			var legacy_kinds: Array = ["labor_allocation", "birth", "death", "age_move", "transfer", "hidden", "return", "fallow_start", "fallow_recovery", "weather_month", "management_operation", "management_shortfall", "disaster", "harvest_yield"]
			if not legacy_kinds.has(kind):
				return "GRANARY_REPLAY_UNEXPECTED_FACT_KIND：fact_id=%d kind=%s 非本内核可生成/可认证的旧域事实" % [int(f["fact_id"]), kind]
			continue
		if produced.is_empty():
			return "GRANARY_REPLAY_DUPLICATE_OR_UNEXPECTED_FACT：fact_id=%d kind=%s 重演未产出一条新事实（重复/幂等空转或非规范事实）" % [int(f["fact_id"]), kind]
		var head: Dictionary = produced[0]
		if EconomyLoader.canonical_text(head) != EconomyLoader.canonical_text(f):
			return "GRANARY_REPLAY_TRIGGER_MISMATCH：fact_id=%d 的规范重演与本条不一致（期望 %s）" % [int(f["fact_id"]), str(head.get("kind", ""))]
		for oi in range(1, produced.size()):
			expected.append((produced[oi] as Dictionary).duplicate(true))
	# 群组事实（双区岁末/收获溢损）必须完整落在候选账本中。
	if not expected.is_empty():
		return "GRANARY_REPLAY_MISSING_FACT：规范重演尚有 %d 条事实未入账" % expected.size()
	# 3) 必须存在的自动月结/岁末，不能靠删除事实逃避。仅依据最终时钟与可信初态。
	#    已发生的强制月结边界恒为 cur_ym-1：day30 当天当月月结可尚未执行（当日已手工结清的当月由账本与状态承载）。
	var cur_ym: int = y * 12 + m
	var boundary: int = cur_ym - 1
	for yy in range(-770, y + 1):
		for mm in range(1, 13):
			var ym: int = yy * 12 + mm
			if ym > boundary:
				break
			var mk4: String = "%d-%02d" % [yy, mm]
			for rid4 in sorted_rids:
				var g4: Dictionary = _g(t, str(rid4))
				if not (g4["settled_months"] as Dictionary).has(mk4):
					var rs4: Dictionary = _txn_spoilage(t, {"kind": "settle_month", "region_id": str(rid4), "granary_id": g4["granary_id"], "month_key": mk4, "misc_roll": 0}, yy, mm, 30)
					if not bool(rs4.get("ok", false)) or not (rs4.get("facts", []) as Array).is_empty():
						return "GRANARY_REPLAY_MISSING_SPOILAGE：缺少 %s %s 月结损耗事实" % [str(rid4), mk4]
	#    岁末未保护补粮只在年末日推进之后才是已发生事实：today_abs 严格晚于该年 12-30（12-30 当天可尚未补粮）。
	var today_abs5: int = Agronomy.abs_day(y, m, d)
	for yy2 in range(-770, y + 1):
		if Agronomy.abs_day(yy2, 12, 30) >= today_abs5:
			break
		var yk4: String = str(yy2)
		for rid5 in sorted_rids:
			var g5: Dictionary = _g(t, str(rid5))
			if not (g5["relief_years"] as Dictionary).has(yk4):
				var rl4: Dictionary = _relief_one(t, str(rid5), yy2, 12, 30)
				if not bool(rl4.get("ok", false)) or not (rl4.get("facts", []) as Array).is_empty():
					return "GRANARY_REPLAY_MISSING_RELIEF：缺少 %s %s 岁末未保护补粮/短缺事实" % [str(rid5), yk4]
	# 4) 最终状态、批号与 marker 必须逐字段一致；余数/pop年代等都在 granaries 对象里。
	if EconomyLoader.canonical_text(t._state["granaries"]) != EconomyLoader.canonical_text(c._state["granaries"]):
		return "GRANARY_REPLAY_STATE_MISMATCH：库存账户/批次/年龄/余数/月结marker 与规范重演不一致"
	if int(t._next_lot_id) != int(c._next_lot_id):
		return "GRANARY_REPLAY_LOT_COUNTER_MISMATCH"
	# next_fact_id 的全账连续性/末值由 from_snapshot 的 ledger.size()+1 与逐条 fact_id 校验覆盖；
	# 重演内核只生成粮仓相关事实，末尾还可能有人口/天气等旧事实，不能直接拿其末值比全局计数器。
	# 幂等键中粮仓部分必须与重演完全一致（人口年结键由旧内核负责）。
	var idem_t: Dictionary = {}
	for kt in t._idempotency_keys.keys():
		if str(kt).begins_with("settle_month|") or str(kt).begins_with("relief_refill|"):
			idem_t[kt] = true
	for ka in c._idempotency_keys.keys():
		if str(ka).begins_with("settle_month|") or str(ka).begins_with("relief_refill|"):
			if not idem_t.has(ka):
				return "GRANARY_REPLAY_IDEMPOTENCY_MISMATCH：多出 %s" % str(ka)
	if idem_t.size() != _count_granary_idem(c._idempotency_keys):
		return "GRANARY_REPLAY_IDEMPOTENCY_MISMATCH：缺少粮仓幂等键"
	return ""

static func _count_granary_idem(keys: Dictionary) -> int:
	var n: int = 0
	for k in keys.keys():
		if str(k).begins_with("settle_month|") or str(k).begins_with("relief_refill|"):
			n += 1
	return n
