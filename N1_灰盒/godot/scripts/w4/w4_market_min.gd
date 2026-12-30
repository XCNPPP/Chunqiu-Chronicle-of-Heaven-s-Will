extends RefCounted
## S10 最小粮价与官市（W4-05 N1-min）：意图 market_buy（官买）+ market_sell（平粜）+ 月末价格更新 + 幂等 + 快照。
## 主契约：docs/N1_收口_降本增效/M3/02_S10_粮价官市接口设计.md。
## 不写 class_name；模块名固定 "market"；状态在 modules["market"]["market_v1"]。
## 财政改动只经 session.w4_ext("market", "trade", args)；民间/国库现金读 session.fiscal_view()。
## 不写 W3、不写 W4 财政容器（除经 w4_ext 的现金字段）、不读 W4-03/W4-06、不读 W3 收成（用静态季节基准代理）。

const FiscalV1 = preload("res://godot/scripts/economy/fiscal_v1.gd")

const SCHEMA_VERSION := 1
const DATA_PATH := "res://data/w4/w4_market_v1.json"

const BASE_UNIT_PRICE_QIAN_PER_HE := 4
const INITIAL_PRICE_BP := 10000
const PRICE_FLOOR_BP := 5000
const PRICE_CEILING_BP := 20000
const MAX_MONTHLY_STEP_BP := 2000
const BUY_TRIGGER_MAX_BP := 9000
const SELL_TRIGGER_MIN_BP := 11500
const QUANTITY_MIN := 1
const QUANTITY_MAX := 200
const WINDOW_DAY_MIN := 1
const WINDOW_DAY_MAX := 29
const FEE_BP := 200
const MONTHLY_NET_LIMIT_HE := 200
const STOCK_REF_GRAIN_HE := 1000
const INITIAL_MARKET_STOCK_HE := 1000
const DEMAND_BASE_BP := 10000
const HARVEST_ELASTICITY_BP := 1000
const UNIT_OFFICIAL_IMPULSE_BP_PER_HE := 1
const IMPULSE_CLAMP_BP := 500
const STOCK_PRESSURE_CLAMP_BP := 500
const HISTORY_MAX_ENTRIES := 96
const GRAIN_HARVEST_INDEX_BP_BY_MONTH: Array = [11000, 11000, 8000, 8000, 8000, 8000, 8000, 11000, 11000, 11000, 11000, 11000]

const DEFAULT_CONSTANTS: Dictionary = {
	"base_unit_price_qian_per_he": BASE_UNIT_PRICE_QIAN_PER_HE,
	"initial_price_bp": INITIAL_PRICE_BP,
	"price_floor_bp": PRICE_FLOOR_BP,
	"price_ceiling_bp": PRICE_CEILING_BP,
	"max_monthly_step_bp": MAX_MONTHLY_STEP_BP,
	"buy_trigger_max_bp": BUY_TRIGGER_MAX_BP,
	"sell_trigger_min_bp": SELL_TRIGGER_MIN_BP,
	"quantity_min": QUANTITY_MIN,
	"quantity_max": QUANTITY_MAX,
	"window_day_min": WINDOW_DAY_MIN,
	"window_day_max": WINDOW_DAY_MAX,
	"fee_bp": FEE_BP,
	"monthly_net_limit_he": MONTHLY_NET_LIMIT_HE,
	"stock_ref_grain_he": STOCK_REF_GRAIN_HE,
	"initial_market_stock_he": INITIAL_MARKET_STOCK_HE,
	"demand_base_bp": DEMAND_BASE_BP,
	"harvest_elasticity_bp": HARVEST_ELASTICITY_BP,
	"unit_official_impulse_bp_per_he": UNIT_OFFICIAL_IMPULSE_BP_PER_HE,
	"impulse_clamp_bp": IMPULSE_CLAMP_BP,
	"stock_pressure_clamp_bp": STOCK_PRESSURE_CLAMP_BP,
	"history_max_entries": HISTORY_MAX_ENTRIES,
}

var _session = null
var _region_ids: Array = []
var _c: Dictionary = {}
var _harvest_index_by_month: Array = []
var _price_bp: Dictionary = {}
var _price_last_month_bp: Dictionary = {}
var _market_stock: Dictionary = {}
var _month_ops: Dictionary = {}
var _last_monthly_change_bp: Dictionary = {}
var _last_monthly_year_month: String = ""
var _monthly_price_history: Array = []
var _fee_memo_qian: int = 0
var _ledger: Array = []
var _next_seq: int = 1
var _idem: Dictionary = {}


func _init() -> void:
	pass


# ================================================================
# 接入
# ================================================================

static func create(p_session) -> Dictionary:
	if p_session == null or not (p_session is Object):
		return {"ok": false, "code": "BAD_SESSION", "message": "需要提供 N1LiveSession", "module": null}
	for m in ["w4_ext", "clock_snapshot", "fiscal_view", "read_model"]:
		if not (p_session as Object).has_method(str(m)):
			return {"ok": false, "code": "BAD_SESSION", "message": "session 缺少方法: " + str(m), "module": null}
	var cres: Dictionary = _load_constants()
	if not bool(cres.get("ok", false)):
		return {"ok": false, "code": "MARKET_DATA_INVALID", "message": str(cres.get("message", "")), "module": null}
	var c: Dictionary = cres["constants"]
	var harvest: Array = cres["harvest_index"]
	var region_ids: Array = []
	var fv: Dictionary = p_session.fiscal_view()
	var pr = fv.get("private_cash_qian_by_region", {})
	if typeof(pr) == TYPE_DICTIONARY:
		for k in (pr as Dictionary).keys():
			region_ids.append(str(k))
	region_ids.sort()
	var mod = load("res://godot/scripts/w4/w4_market_min.gd").new()
	mod._session = p_session
	mod._c = c.duplicate(true)
	mod._harvest_index_by_month = harvest.duplicate()
	mod._region_ids = region_ids.duplicate()
	var clock: Dictionary = p_session.clock_snapshot()
	var init_ym: String = FiscalV1.ym_key(int(clock.get("year", 0)), int(clock.get("month", 0)))
	for rid in mod._region_ids:
		var rs: String = str(rid)
		mod._price_bp[rs] = int(c["initial_price_bp"])
		mod._price_last_month_bp[rs] = int(c["initial_price_bp"])
		mod._market_stock[rs] = int(c["initial_market_stock_he"])
		mod._month_ops[rs] = {"year_month": init_ym, "buy_qty": 0, "sell_qty": 0, "net_qty": 0}
		mod._last_monthly_change_bp[rs] = 0
	mod._last_monthly_year_month = ""
	mod._monthly_price_history = []
	mod._fee_memo_qian = 0
	mod._ledger = []
	mod._next_seq = 1
	mod._idem = {}
	return {"ok": true, "code": "OK", "message": "", "module": mod}


# ================================================================
# 常量表
# ================================================================

static func _is_int_like(v) -> bool:
	if typeof(v) == TYPE_INT:
		return true
	if typeof(v) == TYPE_FLOAT:
		return v == floor(v) and abs(v) < 9007199254740992.0
	return false


static func _intify_all(v):
	if typeof(v) == TYPE_FLOAT and v == floor(v) and abs(v) < 9007199254740992.0:
		return int(v)
	if typeof(v) == TYPE_DICTIONARY:
		var out: Dictionary = {}
		for k in (v as Dictionary).keys():
			out[k] = _intify_all((v as Dictionary)[k])
		return out
	if typeof(v) == TYPE_ARRAY:
		var arr: Array = []
		for x in (v as Array):
			arr.append(_intify_all(x))
		return arr
	return v


static func _sres(code: String, message: String) -> Dictionary:
	return {"ok": false, "code": code, "message": message}


static func _load_constants() -> Dictionary:
	var c: Dictionary = DEFAULT_CONSTANTS.duplicate(true)
	var harvest: Array = GRAIN_HARVEST_INDEX_BP_BY_MONTH.duplicate()
	if not FileAccess.file_exists(DATA_PATH):
		return {"ok": true, "constants": c, "harvest_index": harvest, "message": ""}
	var f := FileAccess.open(DATA_PATH, FileAccess.READ)
	if f == null:
		return {"ok": false, "constants": c, "harvest_index": harvest, "message": "常数表打开失败: " + DATA_PATH}
	var text: String = f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return {"ok": false, "constants": c, "harvest_index": harvest, "message": "常数表 JSON 解析失败"}
	var data: Dictionary = parsed
	if not _is_int_like(data.get("schema_version", null)) or int(data.get("schema_version", 0)) != 1:
		return {"ok": false, "constants": c, "harvest_index": harvest, "message": "常数表 schema_version != 1"}
	var incoming = data.get("constants", {})
	if typeof(incoming) == TYPE_DICTIONARY:
		for k in DEFAULT_CONSTANTS.keys():
			if not (incoming as Dictionary).has(k):
				continue
			var v = (incoming as Dictionary)[k]
			if not _is_int_like(v):
				continue
			var n: int = int(v)
			if n < 0:
				continue
			c[k] = n
		var garr = (incoming as Dictionary).get("grain_harvest_index_bp_by_month", null)
		if typeof(garr) == TYPE_ARRAY and (garr as Array).size() == 12:
			var ok_arr: bool = true
			var arr: Array = []
			for x in (garr as Array):
				if not _is_int_like(x):
					ok_arr = false
					break
				arr.append(clampi(int(x), 7000, 13000))
			if ok_arr:
				harvest = arr
	# 最小合法保证（避免死循环 / 零成本 / 除零）
	if int(c["quantity_min"]) < 1:
		c["quantity_min"] = QUANTITY_MIN
	if int(c["quantity_max"]) < int(c["quantity_min"]):
		c["quantity_max"] = int(c["quantity_min"])
	if int(c["window_day_min"]) < 1:
		c["window_day_min"] = WINDOW_DAY_MIN
	if int(c["window_day_max"]) < int(c["window_day_min"]):
		c["window_day_max"] = int(c["window_day_min"])
	if int(c["stock_ref_grain_he"]) < 1:
		c["stock_ref_grain_he"] = STOCK_REF_GRAIN_HE
	if int(c["history_max_entries"]) < 1:
		c["history_max_entries"] = HISTORY_MAX_ENTRIES
	return {"ok": true, "constants": c, "harvest_index": harvest, "message": ""}


# ================================================================
# 纯算术 helper（无状态）
# ================================================================

## 真下取整（向 -∞）：对 GDScript `/`（向零截断）与真 floor 语义都正确。
static func _floor_div_signed(a: int, b: int) -> int:
	var q: int = int(a / b)
	var r: int = a - q * b
	if r != 0 and ((r < 0) != (b < 0)):
		q -= 1
	return q


static func ceil_div_signed(a: int, b: int) -> int:
	return -_floor_div_signed(-a, b)


static func ceil_div_nonneg(a: int, b: int) -> int:
	return int((a + b - 1) / b)


static func price_value_qian(quantity: int, price_bp: int, base_unit_price_qian: int = 4) -> int:
	return ceil_div_nonneg(quantity * base_unit_price_qian * price_bp, 10000)


static func fee_qian(gross_qian: int, fee_bp: int = 200) -> int:
	return ceil_div_nonneg(gross_qian * fee_bp, 10000)


static func clamp_price_bp(v: int, floor_bp: int = 5000, ceiling_bp: int = 20000) -> int:
	return clampi(v, floor_bp, ceiling_bp)


## 纯函数：按 §6 计算全部信号与 new_price_bp（§6.2 步骤 3–11）。
static func compute_next_price(base_bp: int, demand_idx_bp: int, supply_idx_bp: int, harvest_index_bp: int, market_stock_he: int, stock_ref_he: int, net_official_buy_qty: int, constants: Dictionary = {}) -> Dictionary:
	var inputs: Array = [base_bp, demand_idx_bp, supply_idx_bp, harvest_index_bp, market_stock_he, stock_ref_he, net_official_buy_qty]
	for v in inputs:
		if not _is_int_like(v):
			return {"ok": false, "code": "MARKET_FORMULA_BAD_ARGS", "message": "compute_next_price 参数必须为整数"}
	var base: int = int(base_bp)
	var demand_i: int = int(demand_idx_bp)
	var supply_i: int = int(supply_idx_bp)
	var harvest_i: int = int(harvest_index_bp)
	var stock: int = int(market_stock_he)
	var stock_ref: int = int(stock_ref_he)
	var net_buy: int = int(net_official_buy_qty)
	if stock < 0:
		return {"ok": false, "code": "MARKET_FORMULA_BAD_ARGS", "message": "market_stock_he 不得为负"}
	if stock_ref <= 0:
		return {"ok": false, "code": "MARKET_FORMULA_BAD_ARGS", "message": "stock_ref_he 必须为正"}
	var c: Dictionary = DEFAULT_CONSTANTS if typeof(constants) != TYPE_DICTIONARY or (constants as Dictionary).is_empty() else constants
	var elasticity: int = int(c.get("harvest_elasticity_bp", HARVEST_ELASTICITY_BP))
	var impulse_unit: int = int(c.get("unit_official_impulse_bp_per_he", UNIT_OFFICIAL_IMPULSE_BP_PER_HE))
	var idxs_gap: int = clampi(demand_i - supply_i, -3000, 3000)
	var harvest_gap: int = clampi(harvest_i - 10000, -3000, 3000)
	var term_harvest: int = ceil_div_signed(-harvest_gap * elasticity, 10000)
	var stock_pressure: int = clampi(-ceil_div_signed((stock - stock_ref) * 500, maxi(1, stock_ref)), -500, 500)
	var official_impulse: int = clampi(net_buy * impulse_unit, -500, 500)
	var target: int = clampi(10000 + idxs_gap + term_harvest + stock_pressure + official_impulse, 5000, 20000)
	var raw_step: int = target - base
	var step: int = clampi(raw_step, -2000, 2000)
	var new_price: int = clampi(base + step, 5000, 20000)
	return {
		"ok": true,
		"base_price_bp": base,
		"demand_idx_bp": demand_i,
		"supply_idx_bp": supply_i,
		"idxs_gap_bp": idxs_gap,
		"grain_harvest_index_bp": harvest_i,
		"harvest_gap_bp": harvest_gap,
		"term_harvest_bp": term_harvest,
		"stock_pressure_bp": stock_pressure,
		"official_impulse_bp": official_impulse,
		"target_bp": target,
		"raw_step_bp": raw_step,
		"step_bp": step,
		"new_price_bp": new_price,
	}


# ================================================================
# 意图 specs / handlers（gateway）
# ================================================================

func intent_specs() -> Array:
	var base_schema: Dictionary = {
		"type": "object",
		"required": ["region_id", "good", "quantity", "client_key"],
		"additionalProperties": false,
		"properties": {
			"region_id": {"type": "string", "minLength": 1},
			"good": {"type": "string", "enum": ["grain"]},
			"quantity": {"type": "integer", "minimum": 1, "maximum": 200},
			"client_key": {"type": "string", "minLength": 1, "maxLength": 64},
		},
	}
	return [{
		"kind": "market_buy",
		"description": "官买：粮价 ≤ 9000 时以国库现金按市价向民间收购粮食（每月 1–29 日，量 1–200 合，手续费 200bp）",
		"actor": ["ai", "offline"],
		"source": "w4_market_min",
		"payload_schema": base_schema,
	}, {
		"kind": "market_sell",
		"description": "平粜：粮价 ≥ 11500 时向民间出售官市存粮以平抑粮价（每月 1–29 日，量 1–200 合，手续费 200bp）",
		"actor": ["ai", "offline"],
		"source": "w4_market_min",
		"payload_schema": base_schema,
	}]


func handlers() -> Dictionary:
	return {
		"market_buy": Callable(self, "_handle_market_buy"),
		"market_sell": Callable(self, "_handle_market_sell"),
	}


func handle_intent(actor, kind, payload, context) -> Dictionary:
	if str(kind) == "market_buy":
		return _handle_market_buy(actor, payload, context)
	if str(kind) == "market_sell":
		return _handle_market_sell(actor, payload, context)
	return _rej("MARKET_INVALID_KIND", "未知意图 kind: " + str(kind))


func _rej(code: String, message: String) -> Dictionary:
	return {"ok": false, "code": code, "message": message, "status": "rejected", "effect": "", "before": {}, "after": {}, "result": {}}


func _replay(client_key: String, digest: String, side: String, rid: String, good: String, quantity: int) -> Dictionary:
	var rec: Dictionary = _idem[client_key]
	var first_result: Dictionary = (rec.get("result", {}) as Dictionary).duplicate(true)
	var kind: String = "market_buy" if side == "buy" else "market_sell"
	return {
		"ok": true,
		"code": "OK",
		"message": "幂等回放",
		"status": "effective",
		"effect": {"idempotent_replay": true, "kind": kind, "region_id": rid, "good": good, "quantity": quantity},
		"before": {},
		"after": {},
		"result": first_result,
	}


func _handle_market_buy(actor, payload, context) -> Dictionary:
	return _handle_trade("buy", actor, payload, context)


func _handle_market_sell(actor, payload, context) -> Dictionary:
	return _handle_trade("sell", actor, payload, context)


func _handle_trade(side: String, actor, payload, context) -> Dictionary:
	# 1. payload 类型
	if typeof(payload) != TYPE_DICTIONARY:
		return _rej("MARKET_INVALID_PAYLOAD", "payload 必须为 Dictionary")
	var pl: Dictionary = payload
	# actor 兜底（gateway 路径已由 spec.actor 把关）
	if str(actor) != "ai" and str(actor) != "offline":
		return _rej("MARKET_ACTOR_NOT_ALLOWED", "market 交易仅允许 ai/offline")
	var rid: String = str(pl.get("region_id", ""))
	# 2. 地区
	if not _region_ids.has(rid):
		return _rej("UNKNOWN_REGION", "未知地区: " + rid)
	# 3. 品类
	var good: String = str(pl.get("good", ""))
	if good != "grain":
		return _rej("UNSUPPORTED_GOOD", "仅支持 grain 品类")
	# 4. 数量类型
	var qv = pl.get("quantity", null)
	if typeof(qv) != TYPE_INT:
		return _rej("INVALID_QUANTITY", "quantity 必须为整数")
	var quantity: int = int(qv)
	# 5. 数量范围
	if quantity < 1 or quantity > 200:
		return _rej("INVALID_QUANTITY", "quantity 必须在 1..200")
	# 6. client_key
	var client_key: String = str(pl.get("client_key", ""))
	if client_key == "" or client_key.length() > 64:
		return _rej("MARKET_INVALID_PAYLOAD", "client_key 必须非空且 ≤64")
	# 7. 模块级幂等（在状态相关校验之前）
	var digest: String = ("market_buy" if side == "buy" else "market_sell") + "|" + rid + "|" + good + "|" + str(quantity)
	if _idem.has(client_key):
		var rec = _idem[client_key]
		if typeof(rec) == TYPE_DICTIONARY and str((rec as Dictionary).get("digest", "")) == digest:
			return _replay(client_key, digest, side, rid, good, quantity)
		return _rej("IDEMPOTENCY_CONFLICT", "client_key 冲突：同 key 不同内容")
	# 8. 交易窗口
	var clock: Dictionary = _session.clock_snapshot()
	var day: int = int(clock.get("day", 0))
	if day < 1 or day > 29:
		return _rej("MARKET_WINDOW_CLOSED", "官市交易仅限每月 1–29 日")
	# 9. 价格触发
	var price_bp: int = int(_price_bp.get(rid, INITIAL_PRICE_BP))
	if side == "buy" and price_bp > int(_c["buy_trigger_max_bp"]):
		return _rej("MARKET_PRICE_NOT_TRIGGERED", "官买触发需价格 ≤ 9000")
	if side == "sell" and price_bp < int(_c["sell_trigger_min_bp"]):
		return _rej("MARKET_PRICE_NOT_TRIGGERED", "平粜触发需价格 ≥ 11500")
	# gross / fee
	var gross: int = price_value_qian(quantity, price_bp, int(_c["base_unit_price_qian_per_he"]))
	var fee: int = fee_qian(gross, int(_c["fee_bp"]))
	# 10. 月净额（跨月惰性归零）
	var year: int = int(clock.get("year", 0))
	var month: int = int(clock.get("month", 0))
	var ym: String = FiscalV1.ym_key(year, month)
	var ops = _month_ops.get(rid, {})
	var buy_qty: int = 0
	var sell_qty: int = 0
	if typeof(ops) == TYPE_DICTIONARY and str((ops as Dictionary).get("year_month", "")) == ym:
		buy_qty = int((ops as Dictionary).get("buy_qty", 0))
		sell_qty = int((ops as Dictionary).get("sell_qty", 0))
	var net_before: int = buy_qty - sell_qty
	var net_after: int = net_before + (quantity if side == "buy" else -quantity)
	if absi(net_after) > int(_c["monthly_net_limit_he"]):
		return _rej("MONTHLY_LIMIT_EXCEEDED", "本月官市净变动超上限 200 合")
	# 余额读取（民间现金 / 国库现金 / 官市库存）
	var fv: Dictionary = _session.fiscal_view()
	var priv_map = fv.get("private_cash_qian_by_region", {})
	var P: int = 0
	if typeof(priv_map) == TYPE_DICTIONARY:
		P = int((priv_map as Dictionary).get(rid, 0))
	var T: int = int(fv.get("treasury_cash_qian", 0))
	var S: int = int(_market_stock.get(rid, INITIAL_MARKET_STOCK_HE))
	# 11. 民间现金（买卖都查）
	if P < gross + fee:
		return _rej("INSUFFICIENT_PRIVATE_CASH", "民间现金不足")
	# 12. 国库现金（仅 buy）
	if side == "buy" and T < gross + fee:
		return _rej("INSUFFICIENT_FUNDS", "国库现金不足")
	# 13. 官市库存（仅 sell）
	if side == "sell" and S < quantity:
		return _rej("INSUFFICIENT_GOODS", "官市库存不足")
	# 14. 执行（经 w4_ext，失败自动回滚财政）
	var args: Dictionary = {
		"region_id": rid, "good": "grain", "side": side, "quantity": quantity,
		"price_bp": price_bp, "gross_qian": gross, "fee_qian": fee,
	}
	var eres: Dictionary = _session.w4_ext("market", "trade", args)
	if not bool(eres.get("ok", false)):
		return _rej(str(eres.get("code", "MARKET_EXT_BAD_ARGS")), str(eres.get("message", "官市成交失败")))
	var T_after: int = int(eres.get("treasury_cash_after", T))
	var P_after: int = int(eres.get("private_cash_after", P))
	var S_after: int = S + quantity if side == "buy" else S - quantity
	var buy_after: int = buy_qty + (quantity if side == "buy" else 0)
	var sell_after: int = sell_qty + (quantity if side == "sell" else 0)
	# 提交模块状态
	_market_stock[rid] = S_after
	_month_ops[rid] = {"year_month": ym, "buy_qty": buy_after, "sell_qty": sell_after, "net_qty": net_after}
	_fee_memo_qian += fee
	var kind: String = "market_buy" if side == "buy" else "market_sell"
	_append_ledger(kind, clock, rid, {
		"good": good, "quantity": quantity, "price_bp": price_bp, "gross_qian": gross, "fee_qian": fee,
		"year_month": ym, "treasury_before": T, "treasury_after": T_after,
		"private_before": P, "private_after": P_after, "stock_before": S, "stock_after": S_after,
		"net_after": net_after,
	})
	var effect: Dictionary = {
		"kind": kind, "side": side, "region_id": rid, "good": good, "quantity": quantity,
		"price_bp": price_bp, "gross_qian": gross, "fee_qian": fee, "year_month": ym,
		"treasury_cash_before": T, "treasury_cash_after": T_after,
		"private_cash_before": P, "private_cash_after": P_after,
		"market_stock_before": S, "market_stock_after": S_after,
		"month_net_after": net_after, "fee_direction": "treasury_retained_implicit",
	}
	var before: Dictionary = {"treasury_cash_qian": T, "private_cash_qian": P, "market_stock_he": S, "month_net_qty": net_before}
	var after: Dictionary = {"treasury_cash_qian": T_after, "private_cash_qian": P_after, "market_stock_he": S_after, "month_net_qty": net_after}
	var result: Dictionary = {
		"ok": true, "code": "OK", "side": side, "region_id": rid, "good": good, "quantity": quantity,
		"price_bp": price_bp, "gross_qian": gross, "fee_qian": fee, "year_month": ym,
	}
	_idem[client_key] = {"digest": digest, "result": result.duplicate(true)}
	return {
		"ok": true, "code": "OK", "message": ("官买成交" if side == "buy" else "平粜成交"),
		"status": "effective", "effect": effect, "before": before, "after": after, "result": result,
	}


# ================================================================
# 每日钩子：月末价格更新（幂等）
# ================================================================

func on_day(session) -> Dictionary:
	var clock: Dictionary = session.clock_snapshot()
	if int(clock.get("day", 0)) != 30:
		return {"ok": true}
	return month_end_update(session)


func month_end_update(session) -> Dictionary:
	var clock: Dictionary = session.clock_snapshot()
	var year: int = int(clock.get("year", 0))
	var month: int = int(clock.get("month", 0))
	var ym: String = FiscalV1.ym_key(year, month)
	if ym == _last_monthly_year_month:
		return {"ok": true}
	# 下月
	var nm: int = month + 1
	var ny: int = year
	if nm > 12:
		nm = 1
		ny = year + 1
	var ym_next: String = FiscalV1.ym_key(ny, nm)
	var gh: int = int(_harvest_index_by_month[nm - 1])
	var pv: int = 10000
	var fv: Dictionary = session.fiscal_view()
	if typeof(fv) == TYPE_DICTIONARY:
		var dis = fv.get("distress", {})
		if typeof(dis) == TYPE_DICTIONARY:
			pv = int((dis as Dictionary).get("private_vitality_bp", 10000))
	var demand_idx: int = clampi(int(_c["demand_base_bp"]) + (pv - 10000), 7000, 13000)
	var supply_idx: int = clampi(10000 + (gh - 10000), 7000, 13000)
	var stock_ref: int = int(_c["stock_ref_grain_he"])
	for rid in _region_ids:
		var rs: String = str(rid)
		var base: int = int(_price_bp.get(rs, INITIAL_PRICE_BP))
		var stock: int = int(_market_stock.get(rs, INITIAL_MARKET_STOCK_HE))
		var net_buy: int = 0
		var ops = _month_ops.get(rs, {})
		if typeof(ops) == TYPE_DICTIONARY and str((ops as Dictionary).get("year_month", "")) == ym:
			net_buy = int((ops as Dictionary).get("buy_qty", 0)) - int((ops as Dictionary).get("sell_qty", 0))
		var r: Dictionary = compute_next_price(base, demand_idx, supply_idx, gh, stock, stock_ref, net_buy, _c)
		if not bool(r.get("ok", false)):
			return r
		var new_bp: int = int(r["new_price_bp"])
		_price_last_month_bp[rs] = base
		_price_bp[rs] = new_bp
		_last_monthly_change_bp[rs] = new_bp - base
		_month_ops[rs] = {"year_month": ym_next, "buy_qty": 0, "sell_qty": 0, "net_qty": 0}
		_monthly_price_history.append({
			"seq": _monthly_price_history.size() + 1,
			"closed_year_month": ym,
			"year_month_updated_for": ym_next,
			"region_id": rs,
			"base_price_bp": base,
			"new_price_bp": new_bp,
			"step_bp": int(r["step_bp"]),
			"target_bp": int(r["target_bp"]),
			"demand_idx_bp": int(r["demand_idx_bp"]),
			"supply_idx_bp": int(r["supply_idx_bp"]),
			"grain_harvest_index_bp": int(r["grain_harvest_index_bp"]),
			"idxs_gap_bp": int(r["idxs_gap_bp"]),
			"harvest_gap_bp": int(r["harvest_gap_bp"]),
			"term_harvest_bp": int(r["term_harvest_bp"]),
			"stock_pressure_bp": int(r["stock_pressure_bp"]),
			"official_impulse_bp": int(r["official_impulse_bp"]),
			"net_official_buy_qty": net_buy,
			"market_stock_he": stock,
		})
	while _monthly_price_history.size() > int(_c["history_max_entries"]):
		_monthly_price_history.pop_front()
	_last_monthly_year_month = ym
	return {"ok": true}


func _append_ledger(kind: String, clock: Dictionary, rid: String, detail: Dictionary) -> Dictionary:
	var entry: Dictionary = {
		"seq": _next_seq,
		"kind": kind,
		"clock": FiscalV1.clock_str(clock),
		"year": int(clock.get("year", 0)),
		"month": int(clock.get("month", 0)),
		"day": int(clock.get("day", 0)),
		"region_id": rid,
	}
	for k in detail.keys():
		if not entry.has(k):
			entry[k] = detail[k]
	_next_seq += 1
	_ledger.append(entry)
	return entry


# ================================================================
# apply_ext（被 w4_ext 在全新实例上调用；必须无状态、确定性）
# ================================================================

func apply_ext(w4_session, kind: String, args: Dictionary) -> Dictionary:
	match str(kind):
		"trade":
			var rid: String = str(args.get("region_id", ""))
			var good: String = str(args.get("good", ""))
			var side: String = str(args.get("side", ""))
			var qv = args.get("quantity", null)
			var pv = args.get("price_bp", null)
			var gv = args.get("gross_qian", null)
			var fv2 = args.get("fee_qian", null)
			if good != "grain" or (side != "buy" and side != "sell"):
				return {"ok": false, "code": "MARKET_EXT_BAD_ARGS", "message": "trade 参数非法"}
			if not _is_int_like(qv) or int(qv) <= 0:
				return {"ok": false, "code": "MARKET_EXT_BAD_ARGS", "message": "quantity 必须为正整数"}
			if not _is_int_like(pv) or not _is_int_like(gv) or not _is_int_like(fv2):
				return {"ok": false, "code": "MARKET_EXT_BAD_ARGS", "message": "price_bp/gross_qian/fee_qian 必须为整数"}
			var q: int = int(qv)
			var price_bp: int = int(pv)
			var gross: int = int(gv)
			var fee: int = int(fv2)
			if gross < 0 or fee < 0 or fee > gross:
				return {"ok": false, "code": "MARKET_EXT_BAD_ARGS", "message": "gross/fee 非法"}
			var state: Dictionary = w4_session._fiscal()
			var priv_map = state.get("private_cash_qian_by_region", {})
			if typeof(priv_map) != TYPE_DICTIONARY or not (priv_map as Dictionary).has(rid):
				return {"ok": false, "code": "MARKET_EXT_BAD_ARGS", "message": "未知地区: " + rid}
			var T: int = int(state.get("treasury_cash_qian", 0))
			var P: int = int((priv_map as Dictionary).get(rid, 0))
			var clock: Dictionary = w4_session.clock_snapshot()
			var T_after: int = T
			var P_after: int = P
			if side == "buy":
				var delta: int = gross - fee
				if T < delta:
					return {"ok": false, "code": "INSUFFICIENT_FUNDS", "message": "国库现金不足"}
				T_after = T - delta
				P_after = P + delta
			else:
				var delta2: int = gross + fee
				if P < delta2:
					return {"ok": false, "code": "INSUFFICIENT_PRIVATE_CASH", "message": "民间现金不足"}
				T_after = T + delta2
				P_after = P - delta2
			state["treasury_cash_qian"] = T_after
			(priv_map as Dictionary)[rid] = P_after
			var lkind: String = "market_buy" if side == "buy" else "market_sell"
			FiscalV1._append_ledger(state, lkind, clock, {
				"region_id": rid, "good": good, "quantity": q, "price_bp": price_bp,
				"gross_qian": gross, "fee_qian": fee, "side": side,
				"treasury_cash_after": T_after, "private_cash_after": P_after,
			})
			return {
				"ok": true, "code": "OK", "message": "", "side": side, "region_id": rid, "good": good,
				"quantity": q, "price_bp": price_bp, "gross_qian": gross, "fee_qian": fee,
				"treasury_cash_before": T, "treasury_cash_after": T_after,
				"private_cash_before": P, "private_cash_after": P_after,
				"ledger_seq": int(state["seq"]),
			}
		_:
			return {"ok": false, "code": "MARKET_EXT_UNKNOWN_KIND", "message": "未知 ext kind: " + str(kind)}


# ================================================================
# 快照 / 恢复
# ================================================================

func snapshot_state() -> Dictionary:
	return {
		"market_v1": {
			"schema_version": SCHEMA_VERSION,
			"region_ids": _region_ids.duplicate(),
			"price_bp_by_region": _price_bp.duplicate(true),
			"price_last_month_bp_by_region": _price_last_month_bp.duplicate(true),
			"market_stock_by_region": _market_stock.duplicate(true),
			"month_ops_by_region": _month_ops.duplicate(true),
			"last_monthly_change_bp": _last_monthly_change_bp.duplicate(true),
			"last_monthly_year_month": _last_monthly_year_month,
			"monthly_price_history": _monthly_price_history.duplicate(true),
			"fee_memo_qian": _fee_memo_qian,
			"ledger": _ledger.duplicate(true),
			"next_seq": _next_seq,
			"idem": _idem.duplicate(true),
		},
	}


func restore_state(state: Dictionary) -> Dictionary:
	# 1. 外层
	if typeof(state) != TYPE_DICTIONARY or not state.has("market_v1"):
		return _sres("MISSING_MARKET_STATE", "market 模块状态缺失")
	var mv = state["market_v1"]
	if typeof(mv) != TYPE_DICTIONARY:
		return _sres("MARKET_STATE_CORRUPT", "market_v1 必须为字典")
	var w: Dictionary = mv
	# 2. 版本
	if not _is_int_like(w.get("schema_version", null)) or int(w.get("schema_version", 0)) != SCHEMA_VERSION:
		return _sres("MARKET_STATE_VERSION", "market 状态 schema_version 不支持")
	# 3. region_ids
	var rv = w.get("region_ids", null)
	if typeof(rv) != TYPE_ARRAY or (rv as Array).is_empty():
		return _sres("MARKET_STATE_CORRUPT", "market 状态 region_ids 为空")
	var region_ids: Array = []
	var seen: Dictionary = {}
	for x in (rv as Array):
		if typeof(x) != TYPE_STRING or str(x) == "":
			return _sres("MARKET_STATE_CORRUPT", "market 状态 region_ids 必须为非空字符串数组")
		var rs: String = str(x)
		if seen.has(rs):
			return _sres("MARKET_STATE_CORRUPT", "market 状态 region_ids 重复: " + rs)
		seen[rs] = true
		region_ids.append(rs)
	var price_floor: int = int(_c["price_floor_bp"])
	var price_ceiling: int = int(_c["price_ceiling_bp"])
	var init_price: int = int(_c["initial_price_bp"])
	var init_stock: int = int(_c["initial_market_stock_he"])
	var net_limit: int = int(_c["monthly_net_limit_he"])
	# 4. 价格/库存/月操作/月变动（缺地区键补初值；越界拒绝）
	var pb_raw = w.get("price_bp_by_region", null)
	var plb_raw = w.get("price_last_month_bp_by_region", null)
	var st_raw = w.get("market_stock_by_region", null)
	var mo_raw = w.get("month_ops_by_region", null)
	var lmc_raw = w.get("last_monthly_change_bp", null)
	if typeof(pb_raw) != TYPE_DICTIONARY or typeof(plb_raw) != TYPE_DICTIONARY or typeof(st_raw) != TYPE_DICTIONARY or typeof(mo_raw) != TYPE_DICTIONARY or typeof(lmc_raw) != TYPE_DICTIONARY:
		return _sres("MARKET_STATE_CORRUPT", "价格/库存/月操作/月变动 必须为字典")
	var price_bp: Dictionary = {}
	var price_last: Dictionary = {}
	var stock: Dictionary = {}
	var month_ops: Dictionary = {}
	var monthly_change: Dictionary = {}
	var cur_ym: String = ""
	if _session != null:
		var ck: Dictionary = _session.clock_snapshot()
		cur_ym = FiscalV1.ym_key(int(ck.get("year", 0)), int(ck.get("month", 0)))
	for rid in region_ids:
		var rs: String = str(rid)
		var pv2 = (pb_raw as Dictionary).get(rs, null)
		if pv2 == null:
			price_bp[rs] = init_price
		else:
			if not _is_int_like(pv2):
				return _sres("MARKET_STATE_CORRUPT", "price_bp 必须为整数: " + rs)
			var pi: int = int(pv2)
			if pi < price_floor or pi > price_ceiling:
				return _sres("MARKET_STATE_CORRUPT", "price_bp 越界: " + rs)
			price_bp[rs] = pi
		var plv = (plb_raw as Dictionary).get(rs, null)
		if plv == null:
			price_last[rs] = init_price
		else:
			if not _is_int_like(plv):
				return _sres("MARKET_STATE_CORRUPT", "price_last_month_bp 必须为整数: " + rs)
			var pli: int = int(plv)
			if pli < price_floor or pli > price_ceiling:
				return _sres("MARKET_STATE_CORRUPT", "price_last_month_bp 越界: " + rs)
			price_last[rs] = pli
		var stv = (st_raw as Dictionary).get(rs, null)
		if stv == null:
			stock[rs] = init_stock
		else:
			if not _is_int_like(stv):
				return _sres("MARKET_STATE_CORRUPT", "market_stock 必须为整数: " + rs)
			var si: int = int(stv)
			if si < 0:
				return _sres("MARKET_STATE_CORRUPT", "market_stock 为负: " + rs)
			stock[rs] = si
		var mov = (mo_raw as Dictionary).get(rs, null)
		if mov == null:
			month_ops[rs] = {"year_month": cur_ym, "buy_qty": 0, "sell_qty": 0, "net_qty": 0}
		else:
			if typeof(mov) != TYPE_DICTIONARY:
				return _sres("MARKET_STATE_CORRUPT", "month_ops 项必须为字典: " + rs)
			var mo: Dictionary = mov
			var m_ym: String = str(mo.get("year_month", ""))
			var bq = mo.get("buy_qty", null)
			var sq = mo.get("sell_qty", null)
			var nq = mo.get("net_qty", null)
			if not _is_int_like(bq) or not _is_int_like(sq) or not _is_int_like(nq):
				return _sres("MARKET_STATE_CORRUPT", "month_ops 数量必须为整数: " + rs)
			var b_i: int = int(bq)
			var s_i: int = int(sq)
			var n_i: int = int(nq)
			if b_i < 0 or s_i < 0:
				return _sres("MARKET_STATE_CORRUPT", "month_ops 数量为负: " + rs)
			if n_i != b_i - s_i:
				return _sres("MARKET_STATE_CORRUPT", "month_ops net 与买卖不一致: " + rs)
			if absi(n_i) > net_limit:
				return _sres("MARKET_STATE_CORRUPT", "month_ops net 越界: " + rs)
			month_ops[rs] = {"year_month": m_ym, "buy_qty": b_i, "sell_qty": s_i, "net_qty": n_i}
		var lmv = (lmc_raw as Dictionary).get(rs, null)
		if lmv == null:
			monthly_change[rs] = 0
		else:
			if not _is_int_like(lmv):
				return _sres("MARKET_STATE_CORRUPT", "last_monthly_change_bp 必须为整数: " + rs)
			monthly_change[rs] = int(lmv)
	# last_monthly_year_month / fee_memo_qian
	var lym = w.get("last_monthly_year_month", "")
	var last_monthly_ym: String = str(lym)
	var fm = w.get("fee_memo_qian", 0)
	if not _is_int_like(fm):
		return _sres("MARKET_STATE_CORRUPT", "fee_memo_qian 必须为整数")
	var fee_memo: int = int(fm)
	if fee_memo < 0:
		return _sres("MARKET_STATE_CORRUPT", "fee_memo_qian 为负")
	# history（超限拒绝，不静默裁剪）
	var hr = w.get("monthly_price_history", [])
	if typeof(hr) != TYPE_ARRAY:
		return _sres("MARKET_STATE_CORRUPT", "monthly_price_history 必须为数组")
	var history: Array = []
	for ev in (hr as Array):
		if typeof(ev) != TYPE_DICTIONARY:
			return _sres("MARKET_STATE_CORRUPT", "history 条目必须为字典")
		history.append(_intify_all((ev as Dictionary).duplicate(true)))
	if history.size() > int(_c["history_max_entries"]):
		return _sres("MARKET_STATE_CORRUPT", "history 条目数超限")
	# ledger（seq 连续）
	var lgr = w.get("ledger", null)
	if typeof(lgr) != TYPE_ARRAY:
		return _sres("MARKET_STATE_CORRUPT", "ledger 必须为数组")
	var ledger: Array = []
	for i in range((lgr as Array).size()):
		var le = (lgr as Array)[i]
		if typeof(le) != TYPE_DICTIONARY:
			return _sres("MARKET_STATE_CORRUPT", "ledger 条目必须为字典")
		var led: Dictionary = (le as Dictionary).duplicate(true)
		if not _is_int_like(led.get("seq", null)) or int(led.get("seq", 0)) != i + 1:
			return _sres("MARKET_STATE_CORRUPT", "ledger seq 不连续")
		ledger.append(_intify_all(led))
	var next_seq_v = w.get("next_seq", null)
	if not _is_int_like(next_seq_v):
		return _sres("MARKET_STATE_CORRUPT", "next_seq 必须为整数")
	var next_seq: int = int(next_seq_v)
	if next_seq != ledger.size() + 1:
		return _sres("MARKET_STATE_CORRUPT", "next_seq 与 ledger 长度不一致")
	# idem
	var idem_raw = w.get("idem", {})
	if idem_raw == null:
		idem_raw = {}
	if typeof(idem_raw) != TYPE_DICTIONARY:
		return _sres("MARKET_STATE_CORRUPT", "idem 必须为字典")
	var idem: Dictionary = {}
	for k in (idem_raw as Dictionary).keys():
		var rec = (idem_raw as Dictionary)[k]
		if typeof(rec) != TYPE_DICTIONARY:
			return _sres("MARKET_STATE_CORRUPT", "idem 条目必须为字典")
		idem[str(k)] = _intify_all((rec as Dictionary).duplicate(true))
	# 5. 一次性提交（校验全部通过后才修改既有状态）
	_region_ids = region_ids
	_price_bp = price_bp
	_price_last_month_bp = price_last
	_market_stock = stock
	_month_ops = month_ops
	_last_monthly_change_bp = monthly_change
	_last_monthly_year_month = last_monthly_ym
	_fee_memo_qian = fee_memo
	_monthly_price_history = history
	_ledger = ledger
	_next_seq = next_seq
	_idem = idem
	return {"ok": true, "code": "OK", "message": ""}


# ================================================================
# 只读投影
# ================================================================

func read_model_fragment(sections: Array = []) -> Dictionary:
	var rids: Array = _region_ids.duplicate()
	rids.sort()
	var price_bp: Dictionary = {}
	var price_last: Dictionary = {}
	var stock: Dictionary = {}
	var month_ops: Dictionary = {}
	var monthly_change: Dictionary = {}
	var stock_total: int = 0
	for rid in rids:
		var rs: String = str(rid)
		price_bp[rs] = int(_price_bp.get(rs, INITIAL_PRICE_BP))
		price_last[rs] = int(_price_last_month_bp.get(rs, INITIAL_PRICE_BP))
		var sv: int = int(_market_stock.get(rs, INITIAL_MARKET_STOCK_HE))
		stock[rs] = sv
		stock_total += sv
		var mo = _month_ops.get(rs, {})
		if typeof(mo) == TYPE_DICTIONARY:
			month_ops[rs] = (mo as Dictionary).duplicate(true)
		else:
			month_ops[rs] = {"year_month": "", "buy_qty": 0, "sell_qty": 0, "net_qty": 0}
		monthly_change[rs] = int(_last_monthly_change_bp.get(rs, 0))
	# 财政只读投影（不来自 market_v1）
	var fv: Dictionary = _session.fiscal_view() if _session != null else {}
	var private_cash: Dictionary = {}
	var treasury: int = 0
	if typeof(fv) == TYPE_DICTIONARY:
		treasury = int(fv.get("treasury_cash_qian", 0))
		var pc = fv.get("private_cash_qian_by_region", {})
		if typeof(pc) == TYPE_DICTIONARY:
			private_cash = (pc as Dictionary).duplicate(true)
	var constants_subset: Dictionary = {
		"base_unit_price_qian_per_he": int(_c["base_unit_price_qian_per_he"]),
		"initial_price_bp": int(_c["initial_price_bp"]),
		"price_floor_bp": int(_c["price_floor_bp"]),
		"price_ceiling_bp": int(_c["price_ceiling_bp"]),
		"max_monthly_step_bp": int(_c["max_monthly_step_bp"]),
		"buy_trigger_max_bp": int(_c["buy_trigger_max_bp"]),
		"sell_trigger_min_bp": int(_c["sell_trigger_min_bp"]),
		"monthly_net_limit_he": int(_c["monthly_net_limit_he"]),
		"fee_bp": int(_c["fee_bp"]),
		"window_day_min": int(_c["window_day_min"]),
		"window_day_max": int(_c["window_day_max"]),
		"quantity_min": int(_c["quantity_min"]),
		"quantity_max": int(_c["quantity_max"]),
	}
	var market: Dictionary = {
		"available": true,
		"source": "real_rules",
		"schema_version": SCHEMA_VERSION,
		"goods": ["grain"],
		"price_bp_by_region": price_bp.duplicate(true),
		"price_last_month_bp_by_region": price_last.duplicate(true),
		"market_stock_by_region": stock.duplicate(true),
		"stock_ref_grain_he": int(_c["stock_ref_grain_he"]),
		"monthly_op_grain": month_ops.duplicate(true),
		"month_ops_by_region": month_ops.duplicate(true),
		"last_monthly_change_bp": monthly_change.duplicate(true),
		"last_monthly_year_month": _last_monthly_year_month,
		"private_cash_by_region": private_cash.duplicate(true),
		"treasury_cash_qian": treasury,
		"fee_memo_qian": _fee_memo_qian,
		"monthly_price_history": _monthly_price_history.duplicate(true),
		"constants": constants_subset,
		"ledger_count": _ledger.size(),
		"idempotency_keys": _idem.size(),
	}
	var headline_extra: Dictionary = {
		"market_grain_stock_total_he": stock_total,
		"market_fee_memo_qian_total": _fee_memo_qian,
	}
	return {"market": market, "headline_extra": headline_extra}
