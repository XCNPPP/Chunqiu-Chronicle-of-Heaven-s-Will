extends SceneTree
## S10 最小粮价与官市 独立门禁测试（T2，test-market）。
## 只写测试与测试证据，不改业务代码。离线、无网络、无真实大模型调用。
## 运行：godot --headless --path <工程根> --script res://tests/run_n1_market_tests.gd
## 输出：N1-MARKET RESULT passed=N failed=M total=T，exit 0 iff failed==0。
## 覆盖：M3/02 §12 测试矩阵 38 项（m01..m38），经官方工厂 build_wired_m3 / build_wired_m3_full /
## build_wired_m2_default / restore_wired_m3 与 Gateway 走真实契约；模块级校验另有直调 handler 的断言。

const Factory = preload("res://godot/scripts/readmodel/n1_session_factory.gd")
const Market = preload("res://godot/scripts/w4/w4_market_min.gd")

const REG_QX := "qin_qixi"
const REG_WB := "qin_weibei"
const SEED := 42
const NATION := "QIN"
const DEF_YEAR := -770
const UNKNOWN_RID := "no_such_region"

const MKT_STATE_KEYS := [
	"schema_version", "region_ids", "price_bp_by_region", "price_last_month_bp_by_region",
	"market_stock_by_region", "month_ops_by_region", "last_monthly_change_bp",
	"last_monthly_year_month", "monthly_price_history", "fee_memo_qian", "ledger",
	"next_seq", "idem",
]
const MKT_READ_FIELDS := [
	"available", "source", "schema_version", "goods", "price_bp_by_region",
	"price_last_month_bp_by_region", "market_stock_by_region", "stock_ref_grain_he",
	"monthly_op_grain", "month_ops_by_region", "last_monthly_change_bp",
	"last_monthly_year_month", "private_cash_by_region", "treasury_cash_qian",
	"fee_memo_qian", "monthly_price_history", "constants", "ledger_count", "idempotency_keys",
]
const EFFECT_KEYS := [
	"kind", "side", "region_id", "good", "quantity", "price_bp", "gross_qian", "fee_qian",
	"year_month", "treasury_cash_before", "treasury_cash_after", "private_cash_before",
	"private_cash_after", "market_stock_before", "market_stock_after", "month_net_after",
	"fee_direction",
]
const EXPECTED_CONSTANTS := {
	"base_unit_price_qian_per_he": 4,
	"initial_price_bp": 10000,
	"price_floor_bp": 5000,
	"price_ceiling_bp": 20000,
	"max_monthly_step_bp": 2000,
	"buy_trigger_max_bp": 9000,
	"sell_trigger_min_bp": 11500,
	"monthly_net_limit_he": 200,
	"fee_bp": 200,
	"window_day_min": 1,
	"window_day_max": 29,
	"quantity_min": 1,
	"quantity_max": 200,
}

var _pass := 0
var _fail := 0
var _fail_list: Array = []
var _fx_cache: Dictionary = {}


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
func _advance_to(s, y: int, m: int, d: int, guard_max: int = 1400) -> bool:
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


## 构造 M3 会话。t_cash/p_cash/grain 为 -1 时用默认真实夹具；>=0 时按契约在两张 W4 表同步覆盖初值（规则常量不动）。
func _fresh(t_cash: int = -1, p_cash: int = -1, grain: int = -1, full: bool = false) -> Dictionary:
	var fx: Dictionary = Factory.load_fixtures()
	if not bool(fx.get("ok", false)):
		return {"ok": false, "fx": fx}
	var changed := false
	var w4t: Dictionary = (fx["w4_tables"] as Dictionary).duplicate(true)
	if t_cash >= 0:
		w4t["w4_fiscal_params"]["initial_treasury_cash_qian"] = t_cash
		w4t["w4_initial_treasury"]["initial_treasury_cash_qian"] = t_cash
		changed = true
	if p_cash >= 0:
		w4t["w4_fiscal_params"]["initial_private_cash_qian_per_region"] = p_cash
		w4t["w4_initial_treasury"]["initial_private_cash_qian_per_region"] = p_cash
		changed = true
	if grain >= 0:
		w4t["w4_fiscal_params"]["initial_treasury_grain_he"] = grain
		w4t["w4_initial_treasury"]["initial_treasury_grain_he"] = grain
		changed = true
	if changed:
		fx["w4_tables"] = w4t
	var built: Dictionary = Factory.build_wired_m3(fx, SEED, NATION, full)
	built["fx"] = fx
	return built


func _snap(s) -> Dictionary:
	return s.snapshot()


func _mv(s) -> Dictionary:
	var snap: Dictionary = s.snapshot()
	var mods: Dictionary = snap.get("modules", {})
	var mk: Dictionary = mods.get("market", {})
	var v = mk.get("market_v1", {})
	return v if typeof(v) == TYPE_DICTIONARY else {}


func _state_core(s) -> String:
	var snap: Dictionary = s.snapshot()
	return _canon({"economy": snap.get("economy", {}), "modules": snap.get("modules", {})})


func _journal(s) -> Array:
	var snap: Dictionary = s.snapshot()
	return (snap["economy"] as Dictionary)["w4_extra"]["journal"]


func _fv(s) -> Dictionary:
	return s.fiscal_view()


func _tr(s) -> int:
	return int(_fv(s).get("treasury_cash_qian", -1))


func _priv(s, REG: String = REG_QX) -> int:
	var pm: Dictionary = _fv(s).get("private_cash_qian_by_region", {})
	return int(pm.get(REG, -1))


func _price(s, REG: String = REG_QX) -> int:
	var p: Dictionary = _mv(s).get("price_bp_by_region", {})
	return int(p.get(REG, -1))


func _stock(s, REG: String = REG_QX) -> int:
	var st: Dictionary = _mv(s).get("market_stock_by_region", {})
	return int(st.get(REG, -1))


func _fee(s) -> int:
	return int(_mv(s).get("fee_memo_qian", -1))


func _led(s) -> Array:
	var l = _mv(s).get("ledger", [])
	return l if typeof(l) == TYPE_ARRAY else []


func _hist(s) -> Array:
	var h = _mv(s).get("monthly_price_history", [])
	return h if typeof(h) == TYPE_ARRAY else []


func _ops(s, REG: String = REG_QX) -> Dictionary:
	var m: Dictionary = _mv(s).get("month_ops_by_region", {})
	var o = m.get(REG, {})
	return o if typeof(o) == TYPE_DICTIONARY else {}


func _idem(s) -> Dictionary:
	var m = _mv(s).get("idem", {})
	return m if typeof(m) == TYPE_DICTIONARY else {}


func _bay(q: int, key: String, REG: String = REG_QX) -> Dictionary:
	return {"region_id": REG, "good": "grain", "quantity": q, "client_key": key}


func _sub(gw, kind: String, payload: Variant, req_id: String, actor: String = "ai") -> Dictionary:
	return gw.submit(actor, {"request_id": req_id, "kind": kind, "payload": payload})


func _buy(gw, q: int, key: String, req_id: String, actor: String = "ai", REG: String = REG_QX) -> Dictionary:
	return _sub(gw, "market_buy", _bay(q, key, REG), req_id, actor)


func _sell(gw, q: int, key: String, req_id: String, actor: String = "ai", REG: String = REG_QX) -> Dictionary:
	return _sub(gw, "market_sell", _bay(q, key, REG), req_id, actor)


## 以当前快照改市场单地区字段后走官方 restore_wired_m3（不改 fiscal/W4 状态，哈希重演校验通过）。
func _with_price(s, fx: Dictionary, price: int, REG: String = REG_QX) -> Dictionary:
	var snap: Dictionary = s.snapshot()
	(snap["modules"]["market"]["market_v1"]["price_bp_by_region"] as Dictionary)[REG] = price
	return Factory.restore_wired_m3(snap, fx)


func _with_map(s, fx: Dictionary, field: String, REG: String, value) -> Dictionary:
	var snap: Dictionary = s.snapshot()
	(snap["modules"]["market"]["market_v1"][field] as Dictionary)[REG] = value
	return Factory.restore_wired_m3(snap, fx)


func _ok_restore(rb: Dictionary, label: String) -> bool:
	_ok(bool(rb.get("ok", false)), label, _canon({"code": rb.get("code", ""), "message": rb.get("message", "")}))
	return bool(rb.get("ok", false))


func _use(rb: Dictionary, old):
	return rb["session"] if bool(rb.get("ok", false)) else old


func _gw(rb: Dictionary, old):
	return rb["gateway"] if bool(rb.get("ok", false)) else old


# ================================================================
# m01 初始状态与夹具
# ================================================================
func _m01() -> void:
	print("[n1m] m01 初始价与夹具正确性")
	var b: Dictionary = _fresh()
	_ok(bool(b.get("ok", false)), "m01.1 build_wired_m3 默认夹具成功")
	var s = b["session"]
	var module = b["market_module"]
	_ok(s.module_names() == ["officials", "budget", "works", "market"], "m01.2 M3 非满载 attach 顺序 officials→budget→works→market", str(s.module_names()))
	for m in ["intent_specs", "handlers", "handle_intent", "on_day", "month_end_update", "snapshot_state", "restore_state", "read_model_fragment", "apply_ext"]:
		_ok(module.has_method(m), "m01.3 market 模块方法存在: " + str(m))
	# intent specs
	var specs: Array = module.intent_specs()
	_ok(specs.size() == 2, "m01.4 意图 specs 恰 2 条", str(specs.size()))
	var kinds: Array = []
	for sp in specs:
		kinds.append(str((sp as Dictionary).get("kind", "")))
		_ok((sp as Dictionary).get("actor", []) == ["ai", "offline"], "m01.5 " + str(sp.get("kind", "")) + " actor 仅 ai/offline", _canon(sp.get("actor", [])))
		_ok(str(sp.get("source", "")) == "w4_market_min", "m01.6 " + str(sp.get("kind", "")) + " source=w4_market_min", str(sp.get("source", "")))
		var sc: Dictionary = sp.get("payload_schema", {})
		_ok((sc.get("required", []) as Array) == ["region_id", "good", "quantity", "client_key"], "m01.7 " + str(sp.get("kind", "")) + " required 四键", _canon(sc.get("required", [])))
		_ok(sc.get("additionalProperties", true) == false, "m01.8 " + str(sp.get("kind", "")) + " additionalProperties=false")
		var props: Dictionary = sc.get("properties", {})
		_ok((props.get("good", {}) as Dictionary).get("enum", []) == ["grain"], "m01.9 " + str(sp.get("kind", "")) + " good enum=[grain]")
		_ok(int((props.get("quantity", {}) as Dictionary).get("minimum", -1)) == 1 and int((props.get("quantity", {}) as Dictionary).get("maximum", -1)) == 200, "m01.10 " + str(sp.get("kind", "")) + " quantity 1..200")
		_ok(int((props.get("client_key", {}) as Dictionary).get("minLength", -1)) == 1 and int((props.get("client_key", {}) as Dictionary).get("maxLength", -1)) == 64, "m01.11 " + str(sp.get("kind", "")) + " client_key 1..64")
	_ok(kinds.has("market_buy") and kinds.has("market_sell"), "m01.12 意图 kind = market_buy/market_sell", _canon(kinds))
	# state
	var snap: Dictionary = s.snapshot()
	var mk: Dictionary = snap["modules"]["market"]
	_ok(mk.keys() == ["market_v1"], "m01.13 modules.market 只含 market_v1", _canon(mk.keys()))
	var mv: Dictionary = mk["market_v1"]
	var ks: Array = mv.keys()
	ks.sort()
	var exp: Array = MKT_STATE_KEYS.duplicate()
	exp.sort()
	_ok(ks == exp, "m01.14 market_v1 字段集合与 schema 完全一致（13 键）", _canon(ks))
	_ok(int(mv["schema_version"]) == 1, "m01.15 schema_version=1")
	_ok((mv["region_ids"] as Array).size() == 8, "m01.16 默认 8 地区", str((mv["region_ids"] as Array).size()))
	var fv: Dictionary = _fv(s)
	var priv_keys: Array = (fv["private_cash_qian_by_region"] as Dictionary).keys()
	priv_keys.sort()
	var rids: Array = (mv["region_ids"] as Array).duplicate()
	rids.sort()
	_ok(priv_keys == rids and (mv["region_ids"] as Array) == rids, "m01.17 region_ids = fiscal 地区键（排序确定）", _canon(rids))
	var prices: Dictionary = mv["price_bp_by_region"]
	var stocks: Dictionary = mv["market_stock_by_region"]
	var lastp: Dictionary = mv["price_last_month_bp_by_region"]
	var chg: Dictionary = mv["last_monthly_change_bp"]
	for REG in rids:
		_ok(int(prices.get(REG, -1)) == 10000, "m01.18 初始价 10000bp: " + str(REG), str(prices.get(REG, "missing")))
		_ok(int(stocks.get(REG, -1)) == 1000, "m01.19 初始官市库存 1000 合: " + str(REG), str(stocks.get(REG, "missing")))
		_ok(int(lastp.get(REG, -1)) == 10000, "m01.20 初始上月价 10000: " + str(REG))
		_ok(int(chg.get(REG, -1)) == 0, "m01.21 初始月变动 0: " + str(REG))
		var op: Dictionary = mv["month_ops_by_region"][REG]
		_ok(str(op.get("year_month", "")) == "-770/01" and int(op.get("buy_qty", -1)) == 0 and int(op.get("sell_qty", -1)) == 0 and int(op.get("net_qty", -1)) == 0, "m01.22 初始 month_ops 为当月零值: " + str(REG), _canon(op))
	_ok(str(mv["last_monthly_year_month"]) == "", "m01.23 初始 last_monthly_year_month 为空", str(mv["last_monthly_year_month"]))
	_ok((mv["monthly_price_history"] as Array).is_empty(), "m01.24 初始价格历史为空")
	_ok(int(mv["fee_memo_qian"]) == 0, "m01.25 初始 fee_memo=0")
	_ok((mv["ledger"] as Array).is_empty(), "m01.26 初始 ledger 为空")
	_ok(int(mv["next_seq"]) == 1, "m01.27 初始 next_seq=1")
	_ok((mv["idem"] as Dictionary).is_empty(), "m01.28 初始 idem 为空")
	_ok(int(fv.get("treasury_cash_qian", -1)) == 200000, "m01.29 默认夹具国库现金 200000", str(fv.get("treasury_cash_qian", "missing")))
	_ok(int(fv.get("private_cash_qian_by_region", {}).get(REG_QX, -1)) == 100000, "m01.30 默认夹具民间现金 100000", str(fv.get("private_cash_qian_by_region", {}).get(REG_QX, "missing")))
	# on_day non-30 no-op
	var before: String = _state_core(s)
	var od: Dictionary = module.on_day(s)
	_ok(bool(od.get("ok", false)) and _state_core(s) == before, "m01.31 非 30 日 on_day 为 no-op", _canon(od))
	# full wiring order
	var bf: Dictionary = _fresh(-1, -1, -1, true)
	_ok(bool(bf.get("ok", false)), "m01.32 build_wired_m3_full 成功", str(bf.get("code", "")))
	if bool(bf.get("ok", false)):
		_ok(bf["session"].module_names() == ["officials", "budget", "works", "market", "destiny", "ai"], "m01.33 满载 attach 顺序 officials→budget→works→market→destiny→ai", str(bf["session"].module_names()))
		_ok(bf["session"].read_model().has("market"), "m01.34 满载 ReadModel 有顶层 market 段")


# ================================================================
# m02 常量与静态辅助
# ================================================================
func _m02() -> void:
	print("[n1m] m02 常量/公式 helper")
	var b: Dictionary = _fresh()
	var s = b["session"]
	var rm: Dictionary = s.read_model()
	_ok(rm.has("market"), "m02.1 ReadModel 含顶层 market 段")
	var constants: Dictionary = rm.get("market", {}).get("constants", {})
	_ok(_canon(constants) == _canon(EXPECTED_CONSTANTS), "m02.2 constants 13 键与文档一致", _canon(constants))
	_ok(int(constants.get("base_unit_price_qian_per_he", -1)) == 4, "m02.3 基准价 4 钱/合")
	_ok(int(constants.get("fee_bp", -1)) == 200, "m02.4 手续费 200bp")
	# data file consistency
	var df = JSON.parse_string(FileAccess.get_file_as_string("res://data/w4/w4_market_v1.json"))
	_ok(typeof(df) == TYPE_DICTIONARY and int((df as Dictionary).get("schema_version", -1)) == 1, "m02.5 data/w4/w4_market_v1.json schema_version=1")
	if typeof(df) == TYPE_DICTIONARY:
		var dc: Dictionary = (df as Dictionary).get("constants", {})
		var all_match := true
		for k in EXPECTED_CONSTANTS.keys():
			if int(dc.get(k, -999999)) != int(EXPECTED_CONSTANTS[k]):
				all_match = false
		_ok(all_match, "m02.6 数据表 constants 与文档一致")
		var gh_raw: Array = dc.get("grain_harvest_index_bp_by_month", [])
		# JSON 解析后数字为 float，先归一为 int 再与文档常量表比较（数值比较，非类型比较）
		var gh: Array = []
		for gv in gh_raw:
			gh.append(int(gv))
		_ok(gh == [11000, 11000, 8000, 8000, 8000, 8000, 8000, 11000, 11000, 11000, 11000, 11000], "m02.7 月度收获指数表 12 项符合文档", _canon(gh))
		_ok(int(dc.get("history_max_entries", -1)) == 96, "m02.8 history_max_entries=96")
	# helpers
	_ok(Market.clamp_price_bp(4999) == 5000 and Market.clamp_price_bp(5000) == 5000, "m02.9 clamp 下界 5000", str(Market.clamp_price_bp(4999)))
	_ok(Market.clamp_price_bp(20001) == 20000 and Market.clamp_price_bp(20000) == 20000, "m02.10 clamp 上界 20000", str(Market.clamp_price_bp(20001)))
	_ok(Market.clamp_price_bp(10000) == 10000, "m02.11 clamp 区间内不变")
	_ok(Market.price_value_qian(100, 8900, 4) == 356, "m02.12 price_value 100合@8900=356", str(Market.price_value_qian(100, 8900, 4)))
	_ok(Market.fee_qian(356, 200) == 8, "m02.13 fee 356→8（ceil）", str(Market.fee_qian(356, 200)))
	_ok(Market.price_value_qian(200, 12200, 4) == 976, "m02.14 price_value 200合@12200=976", str(Market.price_value_qian(200, 12200, 4)))
	_ok(Market.fee_qian(976, 200) == 20, "m02.15 fee 976→20（ceil）", str(Market.fee_qian(976, 200)))
	_ok(Market.price_value_qian(1, 5000, 4) == 2, "m02.16 price_value 1合@5000=2")
	_ok(Market.fee_qian(1, 200) == 1, "m02.17 fee 1→1（ceil 最小 1）")
	_ok(Market.price_value_qian(10, 11500, 4) == 46, "m02.18 price_value 10合@11500=46")
	_ok(Market.fee_qian(46, 200) == 1, "m02.19 fee 46→1")
	_ok(Market.ceil_div_nonneg(9, 4) == 3 and Market.ceil_div_nonneg(8, 4) == 2 and Market.ceil_div_nonneg(0, 4) == 0, "m02.20 ceil_div_nonneg 非负向上取整")
	_ok(Market.ceil_div_signed(-1, 10000) == 0 and Market.ceil_div_signed(1, 2) == 1 and Market.ceil_div_signed(-1, 2) == 0 and Market.ceil_div_signed(-3, 2) == -1, "m02.21 ceil_div_signed 向 +inf 取整", str(Market.ceil_div_signed(-3, 2)))
	# formula bad args（compute_next_price 形参为强类型 int，非整数调用在解析/类型层即被拒绝；
	# 此处校验实现内部的整值判定 helper，其余参数守卫由 bad2/bad3 覆盖）
	_ok(Market._is_int_like("x") == false and Market._is_int_like(1.5) == false and Market._is_int_like(10000.0) == true, "m02.22 非整值参数判定：字符串/小数拒绝、整值 float 接受", str([Market._is_int_like("x"), Market._is_int_like(1.5), Market._is_int_like(10000.0)]))
	var bad2: Dictionary = Market.compute_next_price(10000, 10000, 10000, 10000, -1, 1000, 0)
	_ok(not bool(bad2.get("ok", true)) and str(bad2.get("code", "")) == "MARKET_FORMULA_BAD_ARGS", "m02.23 compute_next_price 负库存拒绝")
	var bad3: Dictionary = Market.compute_next_price(10000, 10000, 10000, 10000, 1000, 0, 0)
	_ok(not bool(bad3.get("ok", true)) and str(bad3.get("code", "")) == "MARKET_FORMULA_BAD_ARGS", "m02.24 compute_next_price stock_ref<=0 拒绝")


# ================================================================
# m03 价格越界快照 restore fail-closed
# ================================================================
func _m03() -> void:
	print("[n1m] m03 越界价 restore fail-closed")
	var b: Dictionary = _fresh()
	var s = b["session"]
	var fx: Dictionary = b["fx"]
	var cases: Array = [
		["price_bp_by_region", 4999, "现价 4999"],
		["price_bp_by_region", 20001, "现价 20001"],
		["price_last_month_bp_by_region", 4999, "上月价 4999"],
		["price_last_month_bp_by_region", 20001, "上月价 20001"],
	]
	for c in cases:
		var rb: Dictionary = _with_map(s, fx, str(c[0]), REG_QX, int(c[1]))
		_ok(not bool(rb.get("ok", true)) and str(rb.get("code", "")) == "MARKET_STATE_CORRUPT", "m03 越界价 restore 拒绝(" + str(c[2]) + ") code=MARKET_STATE_CORRUPT", _canon({"ok": rb.get("ok", false), "code": rb.get("code", ""), "msg": rb.get("message", "")}))
	# 边界值合法
	for p in [5000, 20000]:
		var rb2: Dictionary = _with_price(s, fx, int(p))
		_ok(bool(rb2.get("ok", false)) and _price(rb2["session"]) == int(p), "m03 边界价 restore 合法(" + str(p) + ")", _canon({"ok": rb2.get("ok", false), "code": rb2.get("code", "")}))
	# 失败 restore 不污染原会话
	var before: String = _state_core(s)
	var rbf: Dictionary = _with_map(s, fx, "price_bp_by_region", REG_QX, 4999)
	_ok(not bool(rbf.get("ok", true)) and _state_core(s) == before, "m03 失败 restore 不改原会话状态")


# ================================================================
# m04/m05/m06 触发价边界
# ================================================================
func _m04_05_06() -> void:
	print("[n1m] m04/m05/m06 触发阈值边界")
	# m04 官买 9000 成功
	var b: Dictionary = _fresh()
	var fx: Dictionary = b["fx"]
	var s = b["session"]
	var rb: Dictionary = _with_price(s, fx, 9000)
	_ok_restore(rb, "m04.1 restore 价 9000 成功")
	s = _use(rb, s)
	var gw = _gw(rb, b["gateway"])
	_ok(_price(s) == 9000, "m04.2 restore 后价格 9000", str(_price(s)))
	var rc: Dictionary = _buy(gw, 10, "m04a", "m04-r1")
	_ok(bool(rc.get("ok", false)) and str(rc.get("status", "")) == "effective" and str(rc.get("code", "")) == "OK", "m04.3 价 9000 官买成功 receipt effective", _canon({"ok": rc.get("ok", false), "status": rc.get("status", ""), "code": rc.get("code", "")}))
	_ok(int((rc.get("effect", {}) as Dictionary).get("price_bp", -1)) == 9000, "m04.4 effect.price_bp=9000")
	# m04 官买 9001 拒绝
	var b2: Dictionary = _fresh()
	var rb2: Dictionary = _with_price(b2["session"], b2["fx"], 9001)
	s = _use(rb2, b2["session"])
	gw = _gw(rb2, b2["gateway"])
	var before: String = _state_core(s)
	var rj: Dictionary = _buy(gw, 10, "m04b", "m04-r2")
	_ok(not bool(rj.get("ok", true)) and str(rj.get("code", "")) == "MARKET_PRICE_NOT_TRIGGERED", "m04.5 价 9001 官买拒绝 MARKET_PRICE_NOT_TRIGGERED", str(rj.get("code", "")))
	_ok(str(rj.get("status", "")) == "rejected" and str(rj.get("source", "")) == "gateway", "m04.6 拒绝收据 status=rejected/source=gateway", _canon({"status": rj.get("status", ""), "source": rj.get("source", "")}))
	_ok(rj.get("effect", "x") == "" and (rj.get("before", {"a": 1}) as Dictionary).is_empty() and (rj.get("after", {"a": 1}) as Dictionary).is_empty() and (rj.get("result", {"a": 1}) as Dictionary).is_empty(), "m04.7 拒绝收据 effect/before/after/result 空形")
	_ok(_state_core(s) == before, "m04.8 9001 拒绝前后状态深比较不变")
	# 直接 handler 同判
	var hres: Dictionary = b2["market_module"].handle_intent("ai", "market_buy", _bay(10, "m04c"), {})
	_ok(not bool(hres.get("ok", true)) and str(hres.get("code", "")) == "MARKET_PRICE_NOT_TRIGGERED", "m04.9 直接 handler 9001 同样拒绝", str(hres.get("code", "")))
	# 下界价 5000 官买成功
	var b3: Dictionary = _fresh()
	var rb3: Dictionary = _with_price(b3["session"], b3["fx"], 5000)
	s = _use(rb3, b3["session"])
	gw = _gw(rb3, b3["gateway"])
	var rc3: Dictionary = _buy(gw, 1, "m04d", "m04-r3")
	var ef3: Dictionary = rc3.get("effect", {}) if typeof(rc3.get("effect", {})) == TYPE_DICTIONARY else {}
	_ok(bool(rc3.get("ok", false)) and int(ef3.get("gross_qian", -1)) == 2 and int(ef3.get("fee_qian", -1)) == 1, "m04.10 价 5000 下界官买 1 合：gross=2 fee=1 成交", _canon(ef3))
	_ok(_tr(s) == 200000 - 1 and _priv(s) == 100000 + 1 and _stock(s) == 1001, "m04.11 下界成交账目 T−1/P+1/S+1", _canon({"T": _tr(s), "P": _priv(s), "S": _stock(s)}))
	# m05 平粜 11500 成功
	var b4: Dictionary = _fresh()
	var rb4: Dictionary = _with_price(b4["session"], b4["fx"], 11500)
	s = _use(rb4, b4["session"])
	gw = _gw(rb4, b4["gateway"])
	var rs: Dictionary = _sell(gw, 10, "m05a", "m05-r1")
	var efs: Dictionary = rs.get("effect", {}) if typeof(rs.get("effect", {})) == TYPE_DICTIONARY else {}
	_ok(bool(rs.get("ok", false)) and str(rs.get("status", "")) == "effective" and str(rs.get("code", "")) == "OK", "m05.1 价 11500 平粜成功", _canon({"ok": rs.get("ok", false), "code": rs.get("code", "")}))
	_ok(int(efs.get("gross_qian", -1)) == 46 and int(efs.get("fee_qian", -1)) == 1 and int(efs.get("price_bp", -1)) == 11500, "m05.2 10合@11500 gross=46 fee=1", _canon(efs))
	_ok(_tr(s) == 200000 + 47 and _priv(s) == 100000 - 47 and _stock(s) == 990, "m05.3 平粜账目 T+47/P−47/S−10", _canon({"T": _tr(s), "P": _priv(s), "S": _stock(s)}))
	# m05 平粜 11499 拒绝
	var b5: Dictionary = _fresh()
	var rb5: Dictionary = _with_price(b5["session"], b5["fx"], 11499)
	s = _use(rb5, b5["session"])
	gw = _gw(rb5, b5["gateway"])
	before = _state_core(s)
	var rjs: Dictionary = _sell(gw, 10, "m05b", "m05-r2")
	_ok(not bool(rjs.get("ok", true)) and str(rjs.get("code", "")) == "MARKET_PRICE_NOT_TRIGGERED", "m05.4 价 11499 平粜拒绝 MARKET_PRICE_NOT_TRIGGERED", str(rjs.get("code", "")))
	_ok(_state_core(s) == before, "m05.5 11499 拒绝前后状态不变")
	# 上界价 20000 平粜成功
	var b6: Dictionary = _fresh()
	var rb6: Dictionary = _with_price(b6["session"], b6["fx"], 20000)
	s = _use(rb6, b6["session"])
	gw = _gw(rb6, b6["gateway"])
	var rs6: Dictionary = _sell(gw, 1, "m05c", "m05-r3")
	var ef6: Dictionary = rs6.get("effect", {}) if typeof(rs6.get("effect", {})) == TYPE_DICTIONARY else {}
	_ok(bool(rs6.get("ok", false)) and int(ef6.get("gross_qian", -1)) == 8 and int(ef6.get("fee_qian", -1)) == 1, "m05.6 价 20000 上界平粜 1 合：gross=8 fee=1", _canon(ef6))
	# m06 初始价 10000 双向拒
	var b7: Dictionary = _fresh()
	var s7 = b7["session"]
	var gw7 = b7["gateway"]
	before = _state_core(s7)
	var rbu: Dictionary = _buy(gw7, 10, "m06a", "m06-r1")
	var rse: Dictionary = _sell(gw7, 10, "m06b", "m06-r2")
	_ok(not bool(rbu.get("ok", true)) and str(rbu.get("code", "")) == "MARKET_PRICE_NOT_TRIGGERED", "m06.1 价 10000 官买拒绝", str(rbu.get("code", "")))
	_ok(not bool(rse.get("ok", true)) and str(rse.get("code", "")) == "MARKET_PRICE_NOT_TRIGGERED", "m06.2 价 10000 平粜拒绝", str(rse.get("code", "")))
	_ok(_state_core(s7) == before, "m06.3 10000 双向拒后状态不变")


# ================================================================
# m07 品类/地区/actor/字段顺序
# ================================================================
func _m07() -> void:
	print("[n1m] m07 品类/actor/payload 校验顺序")
	var b: Dictionary = _fresh()
	var s = b["session"]
	var module = b["market_module"]
	var gw = b["gateway"]
	var before: String = _state_core(s)
	# handler 级 unsupported good
	var r1: Dictionary = module.handle_intent("ai", "market_buy", {"region_id": REG_QX, "good": "salt", "quantity": 10, "client_key": "m07a"}, {})
	_ok(not bool(r1.get("ok", true)) and str(r1.get("code", "")) == "UNSUPPORTED_GOOD", "m07.1 handler 级 good=salt → UNSUPPORTED_GOOD", str(r1.get("code", "")))
	# gateway 级 good=salt 先被 schema 拦
	var r2: Dictionary = _sub(gw, "market_buy", {"region_id": REG_QX, "good": "salt", "quantity": 10, "client_key": "m07b"}, "m07-r2")
	_ok(not bool(r2.get("ok", true)) and str(r2.get("code", "")) == "INVALID_PAYLOAD", "m07.2 gateway 级 good=salt → INVALID_PAYLOAD（schema 先拦）", str(r2.get("code", "")))
	# actor 兜底
	var r3: Dictionary = module.handle_intent("ui_destiny", "market_buy", _bay(10, "m07c"), {})
	_ok(not bool(r3.get("ok", true)) and str(r3.get("code", "")) == "MARKET_ACTOR_NOT_ALLOWED", "m07.3 handler actor=ui_destiny → MARKET_ACTOR_NOT_ALLOWED", str(r3.get("code", "")))
	var r4: Dictionary = _buy(gw, 10, "m07d", "m07-r4", "ui_destiny")
	_ok(not bool(r4.get("ok", true)) and str(r4.get("code", "")) == "UNKNOWN_INTENT", "m07.4 gateway actor=ui_destiny → UNKNOWN_INTENT", str(r4.get("code", "")))
	var r5: Dictionary = _buy(gw, 10, "m07e", "m07-r5", "system")
	_ok(not bool(r5.get("ok", true)) and str(r5.get("code", "")) == "UNKNOWN_INTENT", "m07.5 gateway actor=system → UNKNOWN_INTENT", str(r5.get("code", "")))
	# payload 形态
	var r6: Dictionary = module.handle_intent("ai", "market_buy", "not_dict", {})
	_ok(not bool(r6.get("ok", true)) and str(r6.get("code", "")) == "MARKET_INVALID_PAYLOAD", "m07.6 handler 非字典 payload → MARKET_INVALID_PAYLOAD", str(r6.get("code", "")))
	var r7: Dictionary = module.handle_intent("ai", "market_unknown", _bay(10, "m07f"), {})
	_ok(not bool(r7.get("ok", true)) and str(r7.get("code", "")) == "MARKET_INVALID_KIND", "m07.7 handler 未知 kind → MARKET_INVALID_KIND", str(r7.get("code", "")))
	# 顺序：地区先于品类；品类先于数量
	var r8: Dictionary = module.handle_intent("ai", "market_buy", {"region_id": UNKNOWN_RID, "good": "salt", "quantity": 0, "client_key": "m07g"}, {})
	_ok(str(r8.get("code", "")) == "UNKNOWN_REGION", "m07.8 校验顺序：未知地区先于 good/quantity → UNKNOWN_REGION", str(r8.get("code", "")))
	var r9: Dictionary = module.handle_intent("ai", "market_buy", {"region_id": REG_QX, "good": "salt", "quantity": 0, "client_key": "m07h"}, {})
	_ok(str(r9.get("code", "")) == "UNSUPPORTED_GOOD", "m07.9 校验顺序：good 先于 quantity → UNSUPPORTED_GOOD", str(r9.get("code", "")))
	# client_key
	var r10: Dictionary = module.handle_intent("ai", "market_buy", {"region_id": REG_QX, "good": "grain", "quantity": 10, "client_key": ""}, {})
	_ok(str(r10.get("code", "")) == "MARKET_INVALID_PAYLOAD", "m07.10 空 client_key → MARKET_INVALID_PAYLOAD", str(r10.get("code", "")))
	var long_key: String = "k".repeat(65)
	var r11: Dictionary = module.handle_intent("ai", "market_buy", {"region_id": REG_QX, "good": "grain", "quantity": 10, "client_key": long_key}, {})
	_ok(str(r11.get("code", "")) == "MARKET_INVALID_PAYLOAD", "m07.11 65 字符 client_key → MARKET_INVALID_PAYLOAD", str(r11.get("code", "")))
	_ok(_state_core(s) == before, "m07.12 以上直接 handler 拒绝均不改变状态")
	# gateway payload 缺键/多键
	var r12: Dictionary = _sub(gw, "market_buy", {"region_id": REG_QX, "good": "grain", "quantity": 10}, "m07-r12")
	_ok(not bool(r12.get("ok", true)) and str(r12.get("code", "")) == "INVALID_PAYLOAD", "m07.13 gateway 缺 client_key → INVALID_PAYLOAD", str(r12.get("code", "")))
	var r13: Dictionary = _sub(gw, "market_buy", {"region_id": REG_QX, "good": "grain", "quantity": 10, "client_key": "m07i", "extra": 1}, "m07-r13")
	_ok(not bool(r13.get("ok", true)) and str(r13.get("code", "")) == "INVALID_PAYLOAD", "m07.14 gateway 多余字段 → INVALID_PAYLOAD", str(r13.get("code", "")))
	_ok(_state_core(s) == before, "m07.15 gateway schema 拒绝后状态不变")
	# offline actor 合法（m07 附）
	var b2: Dictionary = _fresh()
	var rb2: Dictionary = _with_price(b2["session"], b2["fx"], 9000)
	var s2 = _use(rb2, b2["session"])
	var gw2 = _gw(rb2, b2["gateway"])
	var ro: Dictionary = _buy(gw2, 5, "m07off", "m07-r14", "offline")
	_ok(bool(ro.get("ok", false)) and str(ro.get("actor", "")) == "offline" and str(ro.get("status", "")) == "effective", "m07.16 actor=offline 官买成功", _canon({"ok": ro.get("ok", false), "code": ro.get("code", ""), "actor": ro.get("actor", "")}))


# ================================================================
# m08 数量校验
# ================================================================
func _m08() -> void:
	print("[n1m] m08 数量 0/201/非整数 / 1 与 200")
	var b: Dictionary = _fresh()
	var rb: Dictionary = _with_price(b["session"], b["fx"], 9000)
	var s = _use(rb, b["session"])
	var module = b["market_module"]
	var gw = _gw(rb, b["gateway"])
	var before: String = _state_core(s)
	# handler 级：整数类型/范围
	var qbad: Array = [0, 201, -1, 100.0, "5", true, null]
	for q in qbad:
		var res: Dictionary = module.handle_intent("ai", "market_buy", {"region_id": REG_QX, "good": "grain", "quantity": q, "client_key": "m08h_" + str(q)}, {})
		_ok(not bool(res.get("ok", true)) and str(res.get("code", "")) == "INVALID_QUANTITY", "m08.1 handler 非法 quantity=" + str(q) + " → INVALID_QUANTITY", str(res.get("code", "")))
	# gateway 级：schema 拦（0/201/非整数/字符串/布尔）
	for q in [0, 201, 1.5, "5", true]:
		var ply: Dictionary = {"region_id": REG_QX, "good": "grain", "quantity": q, "client_key": "m08g_" + str(q)}
		var res2: Dictionary = _sub(gw, "market_buy", ply, "m08-gr_" + str(q))
		_ok(not bool(res2.get("ok", true)) and str(res2.get("code", "")) == "INVALID_PAYLOAD", "m08.2 gateway 非法 quantity=" + str(q) + " → INVALID_PAYLOAD", str(res2.get("code", "")))
	_ok(_state_core(s) == before, "m08.3 全部非法数量拒绝不改变状态")
	# 边界 1 合成功
	var r1: Dictionary = _buy(gw, 1, "m08k1", "m08-r1")
	var e1: Dictionary = r1.get("effect", {}) if typeof(r1.get("effect", {})) == TYPE_DICTIONARY else {}
	_ok(bool(r1.get("ok", false)) and int(e1.get("gross_qian", -1)) == 4 and int(e1.get("fee_qian", -1)) == 1, "m08.4 quantity=1 成交（gross=4 fee=1）", _canon(e1))
	_ok(_tr(s) == 200000 - 3 and _priv(s) == 100000 + 3 and _stock(s) == 1001 and int(_ops(s).get("net_qty", -1)) == 1, "m08.5 quantity=1 账目 T−3/P+3/S+1/net=1")
	# 边界 200 合成功（新会话）
	var b2: Dictionary = _fresh()
	var rb2: Dictionary = _with_price(b2["session"], b2["fx"], 9000)
	var s2 = _use(rb2, b2["session"])
	var gw2 = _gw(rb2, b2["gateway"])
	var r2: Dictionary = _buy(gw2, 200, "m08k2", "m08-r2")
	var e2: Dictionary = r2.get("effect", {}) if typeof(r2.get("effect", {})) == TYPE_DICTIONARY else {}
	_ok(bool(r2.get("ok", false)) and int(e2.get("gross_qian", -1)) == 720 and int(e2.get("fee_qian", -1)) == 15, "m08.6 quantity=200 成交（gross=720 fee=15）", _canon(e2))
	_ok(_tr(s2) == 200000 - 705 and _priv(s2) == 100000 + 705 and _stock(s2) == 1200 and int(_ops(s2).get("net_qty", -1)) == 200, "m08.7 quantity=200 账目 T−705/P+705/S+200/net=200")


# ================================================================
# m09 交易窗口 1–29 / 30 拒绝
# ================================================================
func _m09() -> void:
	print("[n1m] m09 操作日 29 成功 / 30 拒绝")
	var b: Dictionary = _fresh()
	var fx: Dictionary = b["fx"]
	var s = b["session"]
	var adv: bool = _advance_to(s, DEF_YEAR, 1, 29)
	_ok(adv and _ymd(s) == "-770-01-29", "m09.1 推进到 -770-01-29", _ymd(s))
	var rb: Dictionary = _with_price(s, fx, 9000)
	_ok_restore(rb, "m09.2 29 日 restore 价 9000 成功")
	s = _use(rb, s)
	var gw = _gw(rb, b["gateway"])
	var r29: Dictionary = _buy(gw, 5, "m09a", "m09-r1")
	_ok(bool(r29.get("ok", false)) and str(r29.get("status", "")) == "effective", "m09.3 29 日官买 5 合成功", _canon({"ok": r29.get("ok", false), "code": r29.get("code", "")}))
	var rd: Dictionary = s.run_day()
	_ok(bool(rd.get("ok", false)) and _ymd(s) == "-770-01-30", "m09.4 推进到 30 日（月底月更已跑）", _ymd(s))
	var before: String = _state_core(s)
	var r30: Dictionary = _buy(gw, 5, "m09b", "m09-r2")
	_ok(not bool(r30.get("ok", true)) and str(r30.get("code", "")) == "MARKET_WINDOW_CLOSED", "m09.5 30 日官买拒绝 MARKET_WINDOW_CLOSED", str(r30.get("code", "")))
	var r30s: Dictionary = _sell(gw, 5, "m09c", "m09-r3")
	_ok(not bool(r30s.get("ok", true)) and str(r30s.get("code", "")) == "MARKET_WINDOW_CLOSED", "m09.6 30 日平粜同样 MARKET_WINDOW_CLOSED（窗口先于价格）", str(r30s.get("code", "")))
	_ok(_state_core(s) == before, "m09.7 30 日拒绝前后状态不变")
	# 直接调用的是「当前（restore 后、已到 30 日）会话」的 market 模块，而非初始构建的旧模块实例
	var module_now = rb.get("market_module", b["market_module"])
	var hres: Dictionary = module_now.handle_intent("ai", "market_buy", _bay(5, "m09d"), {})
	_ok(str(hres.get("code", "")) == "MARKET_WINDOW_CLOSED", "m09.8 直接 handler 30 日同拒", str(hres.get("code", "")))


# ================================================================
# m10 未知地区
# ================================================================
func _m10() -> void:
	print("[n1m] m10 未知地区")
	var b: Dictionary = _fresh()
	var rb: Dictionary = _with_price(b["session"], b["fx"], 9000)
	var s = _use(rb, b["session"])
	var gw = _gw(rb, b["gateway"])
	var before: String = _state_core(s)
	var r1: Dictionary = _buy(gw, 10, "m10a", "m10-r1", "ai", UNKNOWN_RID)
	_ok(not bool(r1.get("ok", true)) and str(r1.get("code", "")) == "UNKNOWN_REGION", "m10.1 gateway 未知地区 → UNKNOWN_REGION", str(r1.get("code", "")))
	var r2: Dictionary = b["market_module"].handle_intent("ai", "market_buy", _bay(10, "m10b", UNKNOWN_RID), {})
	_ok(str(r2.get("code", "")) == "UNKNOWN_REGION", "m10.2 handler 未知地区 → UNKNOWN_REGION", str(r2.get("code", "")))
	var r3: Dictionary = _buy(gw, 10, "m10c", "m10-r3", "ai", "")
	_ok(str(r3.get("code", "")) == "INVALID_PAYLOAD", "m10.3 gateway region_id=\"\" → INVALID_PAYLOAD（minLength 1）", str(r3.get("code", "")))
	var r4: Dictionary = b["market_module"].handle_intent("ai", "market_buy", _bay(10, "m10d", ""), {})
	_ok(str(r4.get("code", "")) == "UNKNOWN_REGION", "m10.4 handler region_id=\"\" → UNKNOWN_REGION", str(r4.get("code", "")))
	_ok(_state_core(s) == before, "m10.5 未知地区拒绝前后状态不变")


# ================================================================
# m11/m12 月净额 200 上限（买/卖）
# ================================================================
func _m11_12() -> void:
	print("[n1m] m11/m12 月度净额 200 边界")
	# m11 官买 200 后拒 1
	var b: Dictionary = _fresh()
	var rb: Dictionary = _with_price(b["session"], b["fx"], 9000)
	var s = _use(rb, b["session"])
	var gw = _gw(rb, b["gateway"])
	var r200: Dictionary = _buy(gw, 200, "m11a", "m11-r1")
	_ok(bool(r200.get("ok", false)), "m11.1 官买 200 合（恰好上限）成功", str(r200.get("code", "")))
	var op: Dictionary = _ops(s)
	_ok(int(op.get("buy_qty", -1)) == 200 and int(op.get("sell_qty", -1)) == 0 and int(op.get("net_qty", -1)) == 200 and str(op.get("year_month", "")) == "-770/01", "m11.2 month_ops buy=200/sell=0/net=200", _canon(op))
	var before: String = _state_core(s)
	var r201: Dictionary = _buy(gw, 1, "m11b", "m11-r2")
	_ok(not bool(r201.get("ok", true)) and str(r201.get("code", "")) == "MONTHLY_LIMIT_EXCEEDED", "m11.3 同月再买 1 → MONTHLY_LIMIT_EXCEEDED", str(r201.get("code", "")))
	_ok(_state_core(s) == before, "m11.4 月限额拒绝前后状态不变")
	_ok(_fee(s) == 15 and _led(s).size() == 1 and int(_ops(s).get("net_qty", -1)) == 200, "m11.5 拒绝不改 fee/ledger/ops")
	# m12 平粜 200 后拒 1
	var b2: Dictionary = _fresh()
	var rb2: Dictionary = _with_price(b2["session"], b2["fx"], 11500)
	var s2 = _use(rb2, b2["session"])
	var gw2 = _gw(rb2, b2["gateway"])
	var rs200: Dictionary = _sell(gw2, 200, "m12a", "m12-r1")
	_ok(bool(rs200.get("ok", false)) and _stock(s2) == 800, "m12.1 平粜 200 合成功、库存 1000→800", _canon({"ok": rs200.get("ok", false), "stock": _stock(s2)}))
	var op2: Dictionary = _ops(s2)
	_ok(int(op2.get("buy_qty", -1)) == 0 and int(op2.get("sell_qty", -1)) == 200 and int(op2.get("net_qty", -1)) == -200, "m12.2 month_ops buy=0/sell=200/net=-200", _canon(op2))
	var before2: String = _state_core(s2)
	var rs201: Dictionary = _sell(gw2, 1, "m12b", "m12-r2")
	_ok(not bool(rs201.get("ok", true)) and str(rs201.get("code", "")) == "MONTHLY_LIMIT_EXCEEDED", "m12.3 同月再卖 1 → MONTHLY_LIMIT_EXCEEDED", str(rs201.get("code", "")))
	_ok(_state_core(s2) == before2, "m12.4 月限额拒绝前后状态不变")
	_ok(_stock(s2) == 800 and _led(s2).size() == 1, "m12.5 拒绝不改库存/ledger")


# ================================================================
# m13 买卖合并净额
# ================================================================
func _m13() -> void:
	print("[n1m] m13 买卖合并计入月净额")
	var b: Dictionary = _fresh()
	var fx: Dictionary = b["fx"]
	var rb0: Dictionary = _with_price(b["session"], fx, 9000)
	var s = _use(rb0, b["session"])
	var gw = _gw(rb0, b["gateway"])
	var r: Dictionary = _buy(gw, 150, "m13b150", "m13-r1")
	_ok(bool(r.get("ok", false)) and int(_ops(s).get("net_qty", -1)) == 150, "m13.1 买 150 → net=150", _canon(_ops(s)))
	# 同月改价到 11500（保留本月 ops），再卖
	var rb1: Dictionary = _with_price(s, fx, 11500)
	_ok_restore(rb1, "m13.2 同月改价 11500 restore 成功")
	s = _use(rb1, s)
	gw = _gw(rb1, gw)
	_ok(int(_ops(s).get("net_qty", -1)) == 150 and int(_ops(s).get("buy_qty", -1)) == 150, "m13.3 restore 后保留本月已买 150", _canon(_ops(s)))
	var rs1: Dictionary = _sell(gw, 100, "m13s100", "m13-r2")
	_ok(bool(rs1.get("ok", false)) and int(_ops(s).get("net_qty", -1)) == 50, "m13.4 卖 100 → net=50（150−100）", _canon(_ops(s)))
	var rs2: Dictionary = _sell(gw, 200, "m13s200", "m13-r3")
	_ok(bool(rs2.get("ok", false)) and int(_ops(s).get("net_qty", -1)) == -150, "m13.5 再卖 200 → net=-150（|net|≤200）", _canon(_ops(s)))
	var before: String = _state_core(s)
	var rs3: Dictionary = _sell(gw, 60, "m13s60", "m13-r4")
	_ok(not bool(rs3.get("ok", true)) and str(rs3.get("code", "")) == "MONTHLY_LIMIT_EXCEEDED", "m13.6 再卖 60 → net=-210 超限拒绝", str(rs3.get("code", "")))
	_ok(_state_core(s) == before, "m13.7 超限拒绝前后状态不变")
	var rs4: Dictionary = _sell(gw, 50, "m13s50", "m13-r5")
	_ok(bool(rs4.get("ok", false)) and int(_ops(s).get("net_qty", -1)) == -200, "m13.8 卖 50 → net=-200 恰好边界成功", _canon(_ops(s)))
	var rs5: Dictionary = _sell(gw, 1, "m13s1", "m13-r6")
	_ok(not bool(rs5.get("ok", true)) and str(rs5.get("code", "")) == "MONTHLY_LIMIT_EXCEEDED", "m13.9 再卖 1 → net=-201 超限拒绝", str(rs5.get("code", "")))
	var op: Dictionary = _ops(s)
	_ok(int(op.get("buy_qty", -1)) == 150 and int(op.get("sell_qty", -1)) == 350 and int(op.get("net_qty", -1)) == -200, "m13.10 ops buy=150/sell=350/net=-200", _canon(op))
	_ok(_stock(s) == 1000 + 150 - 350 and _led(s).size() == 4, "m13.11 库存=800、成交 ledger=4 条", _canon({"stock": _stock(s), "led": _led(s).size()}))


# ================================================================
# m14 跨月重置
# ================================================================
func _m14() -> void:
	print("[n1m] m14 跨月重置与跨月惰性归零")
	var b: Dictionary = _fresh()
	var fx: Dictionary = b["fx"]
	var rb: Dictionary = _with_price(b["session"], fx, 9000)
	var s = _use(rb, b["session"])
	var gw = _gw(rb, b["gateway"])
	var r: Dictionary = _buy(gw, 200, "m14a", "m14-r1")
	_ok(bool(r.get("ok", false)) and int(_ops(s).get("net_qty", -1)) == 200, "m14.1 1 月买 200（net=200）成功")
	var adv: bool = _advance_to(s, DEF_YEAR, 2, 1)
	_ok(adv and _ymd(s) == "-770-02-01", "m14.2 推进到 -770-02-01", _ymd(s))
	_ok(_price(s) == 9000, "m14.3 月底月更后价=9000（base 9000/stock 1200/net 200/gh 11000）", str(_price(s)))
	var op: Dictionary = _ops(s)
	_ok(str(op.get("year_month", "")) == "-770/02" and int(op.get("buy_qty", -1)) == 0 and int(op.get("sell_qty", -1)) == 0 and int(op.get("net_qty", -1)) == 0, "m14.4 月初 month_ops 重置为 -770/02 零值", _canon(op))
	var r2: Dictionary = _buy(gw, 1, "m14b", "m14-r2")
	_ok(bool(r2.get("ok", false)) and int(_ops(s).get("net_qty", -1)) == 1, "m14.5 新月再买 1 合成功（限额重置）", _canon({"ok": r2.get("ok", false), "code": r2.get("code", ""), "ops": _ops(s)}))
	_ok(_hist(s).size() == 8 and str(_mv(s).get("last_monthly_year_month", "")) == "-770/01", "m14.6 月更历史 8 条、last_monthly_year_month=-770/01")
	# 惰性重置：快照里塞入上一月 net=200 的 ops，当前月买 200 应记 net=200（而非 400）
	var b2: Dictionary = _fresh()
	var rb2: Dictionary = _with_price(b2["session"], b2["fx"], 9000)
	var s2 = _use(rb2, b2["session"])
	var gw2 = _gw(rb2, b2["gateway"])
	var stale: Dictionary = {"year_month": "-769/12", "buy_qty": 200, "sell_qty": 0, "net_qty": 200}
	var rb3: Dictionary = _with_map(s2, b2["fx"], "month_ops_by_region", REG_QX, stale)
	_ok_restore(rb3, "m14.7 写入陈旧 month_ops(-769/12 net=200) restore 成功")
	s2 = _use(rb3, s2)
	gw2 = _gw(rb3, gw2)
	var r3: Dictionary = _buy(gw2, 200, "m14c", "m14-r3")
	_ok(bool(r3.get("ok", false)) and int(_ops(s2).get("net_qty", -1)) == 200 and str(_ops(s2).get("year_month", "")) == "-770/01", "m14.8 陈旧年月 ops 视作 0（按 year_month 惰性重置）→ net=200", _canon({"ok": r3.get("ok", false), "code": r3.get("code", ""), "ops": _ops(s2)}))


# ================================================================
# m15–m18 三类不足
# ================================================================
func _m15_18() -> void:
	print("[n1m] m15–m18 民间现金/国库现金/官市库存不足")
	# m15 民间现金不足（买）
	var b: Dictionary = _fresh(200000, 100)
	var rb: Dictionary = _with_price(b["session"], b["fx"], 9000)
	var s = _use(rb, b["session"])
	var gw = _gw(rb, b["gateway"])
	var before: String = _state_core(s)
	var r1: Dictionary = _buy(gw, 100, "m15a", "m15-r1")
	_ok(not bool(r1.get("ok", true)) and str(r1.get("code", "")) == "INSUFFICIENT_PRIVATE_CASH", "m15.1 民间现金 100 < 368 官买 100 拒（INSUFFICIENT_PRIVATE_CASH）", str(r1.get("code", "")))
	_ok(_state_core(s) == before, "m15.2 民间现金不足拒绝前后状态深比较不变")
	# 边界 P=368 恰好成功
	var b2: Dictionary = _fresh(200000, 368)
	var rb2: Dictionary = _with_price(b2["session"], b2["fx"], 9000)
	var s2 = _use(rb2, b2["session"])
	var gw2 = _gw(rb2, b2["gateway"])
	var r2: Dictionary = _buy(gw2, 100, "m15b", "m15-r2")
	_ok(bool(r2.get("ok", false)) and _priv(s2) == 368 + 352 and _tr(s2) == 200000 - 352, "m15.3 边界 P=368 官买 100 成功（P+352/T−352）", _canon({"ok": r2.get("ok", false), "code": r2.get("code", ""), "P": _priv(s2), "T": _tr(s2)}))
	# m16 国库现金不足（买）
	var b3: Dictionary = _fresh(367, 100000)
	var rb3: Dictionary = _with_price(b3["session"], b3["fx"], 9000)
	var s3 = _use(rb3, b3["session"])
	var gw3 = _gw(rb3, b3["gateway"])
	before = _state_core(s3)
	var r3: Dictionary = _buy(gw3, 100, "m16a", "m16-r1")
	_ok(not bool(r3.get("ok", true)) and str(r3.get("code", "")) == "INSUFFICIENT_FUNDS", "m16.1 国库 367 < 368 官买 100 拒（INSUFFICIENT_FUNDS）", str(r3.get("code", "")))
	_ok(_tr(s3) == 367 and _priv(s3) == 100000, "m16.2 拒绝前后 T/P 不变（深比较）", _canon({"T": _tr(s3), "P": _priv(s3)}))
	_ok(_state_core(s3) == before, "m16.3 国库现金不足拒绝前后状态深比较不变")
	# 边界 T=368 恰好成功
	var b4: Dictionary = _fresh(368, 100000)
	var rb4: Dictionary = _with_price(b4["session"], b4["fx"], 9000)
	var s4 = _use(rb4, b4["session"])
	var gw4 = _gw(rb4, b4["gateway"])
	var r4: Dictionary = _buy(gw4, 100, "m16b", "m16-r2")
	_ok(bool(r4.get("ok", false)) and _tr(s4) == 16 and _priv(s4) == 100000 + 352, "m16.4 边界 T=368 官买 100 成功（T→16）", _canon({"ok": r4.get("ok", false), "code": r4.get("code", ""), "T": _tr(s4), "P": _priv(s4)}))
	# 平粜不查国库现金：T=0 也可成交
	var b5: Dictionary = _fresh(0, 100000)
	var rb5: Dictionary = _with_price(b5["session"], b5["fx"], 11500)
	var s5 = _use(rb5, b5["session"])
	var gw5 = _gw(rb5, b5["gateway"])
	var r5: Dictionary = _sell(gw5, 100, "m16c", "m16-r3")
	_ok(bool(r5.get("ok", false)) and _tr(s5) == 470, "m16.5 国库 T=0 时平粜 100 仍成功（仅 buy 查 T），T→470", _canon({"ok": r5.get("ok", false), "code": r5.get("code", ""), "T": _tr(s5)}))
	# m17 官市库存不足（卖）
	var b6: Dictionary = _fresh()
	var snap6: Dictionary = b6["session"].snapshot()
	(snap6["modules"]["market"]["market_v1"]["price_bp_by_region"] as Dictionary)[REG_QX] = 11500
	(snap6["modules"]["market"]["market_v1"]["market_stock_by_region"] as Dictionary)[REG_QX] = 50
	var rb6: Dictionary = Factory.restore_wired_m3(snap6, b6["fx"])
	_ok_restore(rb6, "m17.1 编辑价格 11500/库存 50 restore 成功")
	var s6 = _use(rb6, b6["session"])
	var gw6 = _gw(rb6, b6["gateway"])
	before = _state_core(s6)
	var r6: Dictionary = _sell(gw6, 51, "m17a", "m17-r1")
	_ok(not bool(r6.get("ok", true)) and str(r6.get("code", "")) == "INSUFFICIENT_GOODS", "m17.2 库存 50 < 51 平粜 51 拒（INSUFFICIENT_GOODS）", str(r6.get("code", "")))
	_ok(_state_core(s6) == before and _stock(s6) == 50, "m17.3 库存不足拒绝前后状态深比较不变")
	# 边界 51 恰好成功 → 库存 0，再卖 1 拒
	var snap7: Dictionary = b6["session"].snapshot()
	(snap7["modules"]["market"]["market_v1"]["price_bp_by_region"] as Dictionary)[REG_QX] = 11500
	(snap7["modules"]["market"]["market_v1"]["market_stock_by_region"] as Dictionary)[REG_QX] = 51
	var rb7: Dictionary = Factory.restore_wired_m3(snap7, b6["fx"])
	var s7 = _use(rb7, b6["session"])
	var gw7 = _gw(rb7, b6["gateway"])
	var r7: Dictionary = _sell(gw7, 51, "m17b", "m17-r2")
	_ok(bool(r7.get("ok", false)) and _stock(s7) == 0, "m17.4 边界库存 51 平粜 51 成功 → 库存 0", _canon({"ok": r7.get("ok", false), "code": r7.get("code", ""), "stock": _stock(s7)}))
	var r8: Dictionary = _sell(gw7, 1, "m17c", "m17-r3")
	_ok(not bool(r8.get("ok", true)) and str(r8.get("code", "")) == "INSUFFICIENT_GOODS", "m17.5 库存 0 再卖 1 → INSUFFICIENT_GOODS", str(r8.get("code", "")))
	# m18 平粜民间现金不足（卖）
	var b8: Dictionary = _fresh(200000, 469)
	var rb8: Dictionary = _with_price(b8["session"], b8["fx"], 11500)
	var s8 = _use(rb8, b8["session"])
	var gw8 = _gw(rb8, b8["gateway"])
	before = _state_core(s8)
	var r9: Dictionary = _sell(gw8, 100, "m18a", "m18-r1")
	_ok(not bool(r9.get("ok", true)) and str(r9.get("code", "")) == "INSUFFICIENT_PRIVATE_CASH", "m18.1 民间现金 469 < 470 平粜 100 拒（INSUFFICIENT_PRIVATE_CASH）", str(r9.get("code", "")))
	_ok(_state_core(s8) == before, "m18.2 平粜民间现金不足拒绝前后状态深比较不变")
	# 边界 470 恰好成功
	var b9: Dictionary = _fresh(200000, 470)
	var rb9: Dictionary = _with_price(b9["session"], b9["fx"], 11500)
	var s9 = _use(rb9, b9["session"])
	var gw9 = _gw(rb9, b9["gateway"])
	var r10: Dictionary = _sell(gw9, 100, "m18b", "m18-r2")
	_ok(bool(r10.get("ok", false)) and _priv(s9) == 0 and _tr(s9) == 200470 and _stock(s9) == 900, "m18.3 边界 P=470 平粜 100 成功（P→0/T+470/S 900）", _canon({"ok": r10.get("ok", false), "code": r10.get("code", ""), "P": _priv(s9), "T": _tr(s9), "S": _stock(s9)}))


# ================================================================
# m19 官买成交账目 + ledger + journal
# ================================================================
func _m19() -> void:
	print("[n1m] m19 官买成功账目（8900bp/100 合 官方例）")
	var b: Dictionary = _fresh()
	var rb: Dictionary = _with_price(b["session"], b["fx"], 8900)
	var s = _use(rb, b["session"])
	var gw = _gw(rb, b["gateway"])
	var jn0: int = _journal(s).size()
	var r: Dictionary = _buy(gw, 100, "m19a", "m19-r1")
	var ef: Dictionary = r.get("effect", {}) if typeof(r.get("effect", {})) == TYPE_DICTIONARY else {}
	_ok(bool(r.get("ok", false)) and str(r.get("status", "")) == "effective" and str(r.get("code", "")) == "OK" and str(r.get("message", "")) == "官买成交", "m19.1 官买 receipt effective/OK/官买成交", _canon({"ok": r.get("ok", false), "status": r.get("status", ""), "code": r.get("code", ""), "msg": r.get("message", "")}))
	_ok(int(ef.get("gross_qian", -1)) == 356 and int(ef.get("fee_qian", -1)) == 8, "m19.2 gross=356 fee=8（ceil）", _canon({"gross": ef.get("gross_qian", -1), "fee": ef.get("fee_qian", -1)}))
	_ok(int(ef.get("treasury_cash_before", -1)) == 200000 and int(ef.get("treasury_cash_after", -1)) == 199652, "m19.3 国库 200000→199652（−348）", _canon({"b": ef.get("treasury_cash_before", -1), "a": ef.get("treasury_cash_after", -1)}))
	_ok(int(ef.get("private_cash_before", -1)) == 100000 and int(ef.get("private_cash_after", -1)) == 100348, "m19.4 民间 100000→100348（+348）", _canon({"b": ef.get("private_cash_before", -1), "a": ef.get("private_cash_after", -1)}))
	_ok(int(ef.get("market_stock_before", -1)) == 1000 and int(ef.get("market_stock_after", -1)) == 1100, "m19.5 库存 1000→1100", _canon({"b": ef.get("market_stock_before", -1), "a": ef.get("market_stock_after", -1)}))
	_ok(int(ef.get("month_net_after", -99)) == 100 and str(ef.get("year_month", "")) == "-770/01", "m19.6 month_net_after=100/year_month=-770/01")
	_ok(_tr(s) == 199652 and _priv(s) == 100348 and _stock(s) == 1100, "m19.7 成交后 fiscal/库存与 effect 一致", _canon({"T": _tr(s), "P": _priv(s), "S": _stock(s)}))
	var led: Array = _led(s)
	_ok(led.size() == 1, "m19.8 市场 ledger 1 条")
	if led.size() == 1:
		var le: Dictionary = led[0]
		_ok(int(le.get("seq", -1)) == 1 and str(le.get("kind", "")) == "market_buy" and str(le.get("region_id", "")) == REG_QX and str(le.get("good", "")) == "grain", "m19.9 ledger 条目 seq=1/kind=market_buy/region/good", _canon(le))
		_ok(int(le.get("year", -1)) == -770 and int(le.get("month", -1)) == 1 and int(le.get("day", -1)) == 1 and str(le.get("year_month", "")) == "-770/01", "m19.10 ledger 日期字段 -770/01/01")
		_ok(int(le.get("quantity", -1)) == 100 and int(le.get("price_bp", -1)) == 8900 and int(le.get("gross_qian", -1)) == 356 and int(le.get("fee_qian", -1)) == 8, "m19.11 ledger 数量/价/毛额/费")
		_ok(int(le.get("treasury_before", -1)) == 200000 and int(le.get("treasury_after", -1)) == 199652 and int(le.get("private_before", -1)) == 100000 and int(le.get("private_after", -1)) == 100348, "m19.12 ledger T/P before/after")
		_ok(int(le.get("stock_before", -1)) == 1000 and int(le.get("stock_after", -1)) == 1100 and int(le.get("net_after", -1)) == 100, "m19.13 ledger S before/after/net_after")
	_ok(int(_mv(s).get("next_seq", -1)) == 2 and _fee(s) == 8, "m19.14 next_seq=2、fee_memo=8")
	_ok(int(_mv(s).get("fee_memo_qian", -1)) == 8, "m19.15 fee_memo_qian 8")
	var idem: Dictionary = _idem(s)
	_ok(idem.has("m19a") and str((idem["m19a"] as Dictionary).get("digest", "")) == "market_buy|" + REG_QX + "|grain|100", "m19.16 模块 idem[client_key] digest 正确", _canon(idem))
	_ok(_journal(s).size() == jn0 + 1, "m19.17 成功成交写 1 条 w4_ext journal", str(_journal(s).size()))
	var je: Dictionary = _journal(s).back() if _journal(s).size() > 0 else {}
	_ok(str(je.get("op", "")) == "w4_ext" and str(je.get("kind", "")) == "market" and str((je.get("payload", {}) as Dictionary).get("kind", "")) == "trade", "m19.18 journal op=w4_ext/kind=market/payload.kind=trade", _canon(je))
	var ja: Dictionary = je.get("payload", {}).get("args", {}) if typeof(je.get("payload", {})) == TYPE_DICTIONARY else {}
	_ok(int(ja.get("quantity", -1)) == 100 and str(ja.get("side", "")) == "buy" and int(ja.get("price_bp", -1)) == 8900 and int(ja.get("gross_qian", -1)) == 356 and int(ja.get("fee_qian", -1)) == 8, "m19.19 journal args 数量/side/价/毛额/费", _canon(ja))
	# 守恒
	_ok((_tr(s) - 200000) + (_priv(s) - 100000) == 0, "m19.20 ΔT+ΔP=0 守恒", str((_tr(s) - 200000) + (_priv(s) - 100000)))


# ================================================================
# m20 平粜成功账目
# ================================================================
func _m20() -> void:
	print("[n1m] m20 平粜成功账目（12200bp/200 合 官方例）")
	var b: Dictionary = _fresh()
	var rb: Dictionary = _with_price(b["session"], b["fx"], 12200)
	var s = _use(rb, b["session"])
	var gw = _gw(rb, b["gateway"])
	var r: Dictionary = _sell(gw, 200, "m20a", "m20-r1")
	var ef: Dictionary = r.get("effect", {}) if typeof(r.get("effect", {})) == TYPE_DICTIONARY else {}
	_ok(bool(r.get("ok", false)) and str(r.get("status", "")) == "effective" and str(r.get("code", "")) == "OK" and str(r.get("message", "")) == "平粜成交", "m20.1 平粜 receipt effective/OK/平粜成交", _canon({"ok": r.get("ok", false), "status": r.get("status", ""), "code": r.get("code", ""), "msg": r.get("message", "")}))
	_ok(int(ef.get("gross_qian", -1)) == 976 and int(ef.get("fee_qian", -1)) == 20, "m20.2 gross=976 fee=20（ceil）", _canon({"gross": ef.get("gross_qian", -1), "fee": ef.get("fee_qian", -1)}))
	_ok(int(ef.get("treasury_cash_before", -1)) == 200000 and int(ef.get("treasury_cash_after", -1)) == 200996, "m20.3 国库 200000→200996（+996）", _canon({"b": ef.get("treasury_cash_before", -1), "a": ef.get("treasury_cash_after", -1)}))
	_ok(int(ef.get("private_cash_before", -1)) == 100000 and int(ef.get("private_cash_after", -1)) == 99004, "m20.4 民间 100000→99004（−996）", _canon({"b": ef.get("private_cash_before", -1), "a": ef.get("private_cash_after", -1)}))
	_ok(int(ef.get("market_stock_before", -1)) == 1000 and int(ef.get("market_stock_after", -1)) == 800, "m20.5 库存 1000→800", _canon({"b": ef.get("market_stock_before", -1), "a": ef.get("market_stock_after", -1)}))
	_ok(int(ef.get("month_net_after", 99)) == -200, "m20.6 month_net_after=-200", str(ef.get("month_net_after", "missing")))
	_ok(_tr(s) == 200996 and _priv(s) == 99004 and _stock(s) == 800, "m20.7 成交后 fiscal/库存与 effect 一致")
	_ok(_led(s).size() == 1 and str((_led(s)[0] as Dictionary).get("kind", "")) == "market_sell" and int((_led(s)[0] as Dictionary).get("net_after", 99)) == -200, "m20.8 ledger kind=market_sell/net_after=-200", _canon(_led(s)))
	_ok((_tr(s) - 200000) + (_priv(s) - 100000) == 0, "m20.9 ΔT+ΔP=0 守恒", str((_tr(s) - 200000) + (_priv(s) - 100000)))


# ================================================================
# m21 手续费账目（不写 sink）
# ================================================================
func _m21() -> void:
	print("[n1m] m21 手续费去向 treasury_retained_implicit")
	# 买
	var b: Dictionary = _fresh()
	var rb: Dictionary = _with_price(b["session"], b["fx"], 8900)
	var s = _use(rb, b["session"])
	var gw = _gw(rb, b["gateway"])
	var fv0: Dictionary = _fv(s)
	var r: Dictionary = _buy(gw, 100, "m21a", "m21-r1")
	var ef: Dictionary = r.get("effect", {}) if typeof(r.get("effect", {})) == TYPE_DICTIONARY else {}
	_ok(str(ef.get("fee_direction", "")) == "treasury_retained_implicit", "m21.1 买 effect.fee_direction=treasury_retained_implicit", str(ef.get("fee_direction", "")))
	_ok(_tr(s) - 200000 == -(356 - 8) and _priv(s) - 100000 == 356 - 8, "m21.2 买：T 减 gross−fee、P 加 gross−fee", _canon({"dT": _tr(s) - 200000, "dP": _priv(s) - 100000}))
	_ok(_tr(s) - 200000 + _priv(s) - 100000 == 0, "m21.3 买：ΔT+ΔP=0")
	var fv1: Dictionary = _fv(s)
	_ok(int(fv1.get("cash_fee_sink_qian", -1)) == int(fv0.get("cash_fee_sink_qian", -2)) and int(fv1.get("cash_fee_sink_qian", -1)) == 0, "m21.4 买：cash_fee_sink 不变（不写 sink）", _canon({"b": fv0.get("cash_fee_sink_qian", "x"), "a": fv1.get("cash_fee_sink_qian", "x")}))
	_ok(int(fv1.get("external_sector_cash_qian", -1)) == int(fv0.get("external_sector_cash_qian", -2)), "m21.5 买：external_sector 不变")
	_ok(_fee(s) == 8 and int(ef.get("fee_qian", -1)) == 8, "m21.6 买：fee_memo=8 等于 effect.fee_qian")
	# 卖
	var b2: Dictionary = _fresh()
	var rb2: Dictionary = _with_price(b2["session"], b2["fx"], 12200)
	var s2 = _use(rb2, b2["session"])
	var gw2 = _gw(rb2, b2["gateway"])
	var fv20: Dictionary = _fv(s2)
	var r2: Dictionary = _sell(gw2, 200, "m21b", "m21-r2")
	var ef2: Dictionary = r2.get("effect", {}) if typeof(r2.get("effect", {})) == TYPE_DICTIONARY else {}
	_ok(str(ef2.get("fee_direction", "")) == "treasury_retained_implicit", "m21.7 卖 effect.fee_direction=treasury_retained_implicit", str(ef2.get("fee_direction", "")))
	_ok(_tr(s2) - 200000 == 976 + 20 and _priv(s2) - 100000 == -(976 + 20), "m21.8 卖：T 加 gross+fee、P 减 gross+fee", _canon({"dT": _tr(s2) - 200000, "dP": _priv(s2) - 100000}))
	_ok(_tr(s2) - 200000 + _priv(s2) - 100000 == 0, "m21.9 卖：ΔT+ΔP=0")
	var fv21: Dictionary = _fv(s2)
	_ok(int(fv21.get("cash_fee_sink_qian", -1)) == int(fv20.get("cash_fee_sink_qian", -2)), "m21.10 卖：cash_fee_sink 不变（不写 sink）")
	_ok(_fee(s2) == 20 and int(ef2.get("fee_qian", -1)) == 20, "m21.11 卖：fee_memo=20")
	# 快照不含财政字段
	var mv: Dictionary = _mv(s2)
	_ok(not mv.has("private_cash_by_region") and not mv.has("treasury_cash_qian") and not mv.has("cash_fee_sink_qian"), "m21.12 market_v1 快照不含 private_cash/treasury/fee_sink 顶层键")
	# ReadModel headline fee total 一致
	var rm: Dictionary = s2.read_model()
	_ok(int(rm.get("headline", {}).get("market_fee_memo_qian_total", -1)) == _fee(s2), "m21.13 headline.market_fee_memo_qian_total = fee_memo", _canon({"h": rm.get("headline", {}).get("market_fee_memo_qian_total", "x"), "fee": _fee(s2)}))


# ================================================================
# m22 receipt/effect/timeline
# ================================================================
func _m22() -> void:
	print("[n1m] m22 receipt/effect/timeline 全字段")
	var b: Dictionary = _fresh()
	var rb: Dictionary = _with_price(b["session"], b["fx"], 9000)
	var s = _use(rb, b["session"])
	var gw = _gw(rb, b["gateway"])
	var r: Dictionary = _buy(gw, 50, "m22a", "m22-r1")
	var ef: Dictionary = r.get("effect", {}) if typeof(r.get("effect", {})) == TYPE_DICTIONARY else {}
	# effect 字段集合
	var ek: Array = ef.keys()
	ek.sort()
	var exp: Array = EFFECT_KEYS.duplicate()
	exp.sort()
	_ok(ek == exp, "m22.1 effect 字段集合与文档 17 键一致", _canon(ek))
	_ok(str(r.get("request_id", "")) == "m22-r1" and str(r.get("actor", "")) == "ai" and str(r.get("kind", "")) == "market_buy", "m22.2 receipt request_id/actor/kind")
	_ok(typeof(r.get("tick", null)) == TYPE_DICTIONARY and int(r.get("tick", {}).get("year", 0)) == -770 and int(r.get("tick", {}).get("month", 0)) == 1 and int(r.get("tick", {}).get("day", 0)) == 1, "m22.3 receipt tick = -770/01/01", _canon(r.get("tick", {})))
	_ok(bool(r.get("ok", false)) and str(r.get("status", "")) == "effective" and str(r.get("code", "")) == "OK", "m22.4 receipt ok/status/code")
	_ok(str(r.get("source", "")) == "gateway" and bool(r.get("idempotent_replay", true)) == false and str(r.get("payload_digest", "")) != "", "m22.5 receipt source=gateway/idempotent_replay=false/payload_digest 非空")
	_ok(int(ef.get("gross_qian", -1)) == 180 and int(ef.get("fee_qian", -1)) == 4 and int(ef.get("price_bp", -1)) == 9000 and int(ef.get("quantity", -1)) == 50, "m22.6 effect gross=180 fee=4 price=9000 q=50")
	_ok(str(ef.get("kind", "")) == "market_buy" and str(ef.get("side", "")) == "buy" and str(ef.get("good", "")) == "grain" and str(ef.get("region_id", "")) == REG_QX and str(ef.get("year_month", "")) == "-770/01", "m22.7 effect kind/side/good/region/year_month")
	var before: Dictionary = r.get("before", {})
	var exp_b: Dictionary = {"treasury_cash_qian": 200000, "private_cash_qian": 100000, "market_stock_he": 1000, "month_net_qty": 0}
	_ok(_canon(before) == _canon(exp_b), "m22.8 receipt before 四字段精确", _canon(before))
	var afterd: Dictionary = r.get("after", {})
	var exp_a: Dictionary = {"treasury_cash_qian": 199824, "private_cash_qian": 100176, "market_stock_he": 1050, "month_net_qty": 50}
	_ok(_canon(afterd) == _canon(exp_a), "m22.9 receipt after 四字段精确", _canon(afterd))
	var result: Dictionary = r.get("result", {})
	_ok(bool(result.get("ok", false)) and str(result.get("code", "")) == "OK" and str(result.get("side", "")) == "buy" and str(result.get("region_id", "")) == REG_QX and int(result.get("quantity", -1)) == 50 and int(result.get("price_bp", -1)) == 9000 and int(result.get("gross_qian", -1)) == 180 and int(result.get("fee_qian", -1)) == 4 and str(result.get("year_month", "")) == "-770/01", "m22.10 result 字段精确", _canon(result))
	# receipts_view + timeline
	var rv: Array = s.receipts_view()
	_ok(rv.size() == 1 and str((rv[0] as Dictionary).get("receipt_id", "")) == str(r.get("receipt_id", "")), "m22.11 receipts_view 记录该 receipt", _canon({"n": rv.size(), "id": r.get("receipt_id", "")}))
	var rm: Dictionary = s.read_model()
	var tl: Array = rm.get("timeline", [])
	var found := false
	for e in tl:
		if typeof(e) == TYPE_DICTIONARY and str((e as Dictionary).get("receipt_id", "")) == str(r.get("receipt_id", "")):
			found = true
			_ok(str((e as Dictionary).get("kind", "")) == "market_buy" and str((e as Dictionary).get("source", "")) == "gateway" and str((e as Dictionary).get("actor", "")) == "ai", "m22.12 timeline 条目 kind/source/actor", _canon({"kind": e.get("kind", ""), "source": e.get("source", ""), "actor": e.get("actor", "")}))
			_ok(str((e as Dictionary).get("visibility", "")) == "public" and typeof((e as Dictionary).get("tick", null)) == TYPE_DICTIONARY, "m22.13 timeline 条目 visibility=public/tick 存在")
	_ok(found, "m22.14 timeline 含该 receipt_id 条目")
	# market ledger 与 receipt 对齐
	_ok(_led(s).size() == 1 and int((_led(s)[0] as Dictionary).get("seq", -1)) == 1, "m22.15 ledger seq=1")
	_ok(_journal(s).size() == 1, "m22.16 w4 journal 1 条")


# ================================================================
# m23 模块级幂等（client_key）
# ================================================================
func _m23() -> void:
	print("[n1m] m23 同 client_key 同 digest 幂等 / 异 payload 冲突")
	var b: Dictionary = _fresh()
	var rb: Dictionary = _with_price(b["session"], b["fx"], 9000)
	var s = _use(rb, b["session"])
	var gw = _gw(rb, b["gateway"])
	var r1: Dictionary = _buy(gw, 100, "m23k", "m23-r1")
	_ok(bool(r1.get("ok", false)), "m23.1 首次官买 100 成功")
	var st1: String = _state_core(s)
	var res1: Dictionary = r1.get("result", {})
	var r2: Dictionary = _buy(gw, 100, "m23k", "m23-r2")
	var ef2: Dictionary = r2.get("effect", {}) if typeof(r2.get("effect", {})) == TYPE_DICTIONARY else {}
	_ok(bool(r2.get("ok", false)) and str(r2.get("status", "")) == "effective" and str(r2.get("code", "")) == "OK", "m23.2 幂等回放 receipt 仍 effective/OK", _canon({"ok": r2.get("ok", false), "status": r2.get("status", ""), "code": r2.get("code", "")}))
	_ok(bool(ef2.get("idempotent_replay", false)) == true and str(ef2.get("kind", "")) == "market_buy" and int(ef2.get("quantity", -1)) == 100 and str(ef2.get("region_id", "")) == REG_QX, "m23.3 回放 effect.idempotent_replay=true/kind/quantity/region", _canon(ef2))
	_ok(_canon(r2.get("result", {})) == _canon(res1), "m23.4 回放 result 与首次一致（深拷贝）")
	_ok((r2.get("before", {"a": 1}) as Dictionary).is_empty() and (r2.get("after", {"a": 1}) as Dictionary).is_empty(), "m23.5 回放 before/after 为空")
	_ok(bool(r2.get("idempotent_replay", true)) == false and str(r2.get("message", "")) == "幂等回放", "m23.6 gateway 层 receipt.idempotent_replay=false（模块层回放）message=幂等回放", str(r2.get("message", "")))
	_ok(_state_core(s) == st1, "m23.7 回放不改状态（深比较）")
	_ok(_led(s).size() == 1 and _fee(s) == 8 and _idem(s).size() == 1, "m23.8 回放不二次成交（ledger=1/fee=8/idem=1）", _canon({"led": _led(s).size(), "fee": _fee(s), "idem": _idem(s).size()}))
	# 同 key 异 payload
	var r3: Dictionary = _buy(gw, 101, "m23k", "m23-r3")
	_ok(not bool(r3.get("ok", true)) and str(r3.get("code", "")) == "IDEMPOTENCY_CONFLICT", "m23.9 同 key 改 quantity → IDEMPOTENCY_CONFLICT", str(r3.get("code", "")))
	var r4: Dictionary = _buy(gw, 100, "m23k", "m23-r4", "ai", REG_WB)
	_ok(not bool(r4.get("ok", true)) and str(r4.get("code", "")) == "IDEMPOTENCY_CONFLICT", "m23.10 同 key 换地区 → IDEMPOTENCY_CONFLICT", str(r4.get("code", "")))
	var r5: Dictionary = _sell(gw, 100, "m23k", "m23-r5")
	_ok(not bool(r5.get("ok", true)) and str(r5.get("code", "")) == "IDEMPOTENCY_CONFLICT", "m23.11 同 key 换方向 → IDEMPOTENCY_CONFLICT（冲突先于价格触发）", str(r5.get("code", "")))
	_ok(_state_core(s) == st1, "m23.12 冲突拒绝不改状态")


# ================================================================
# m24 gateway request_id 幂等
# ================================================================
func _m24() -> void:
	print("[n1m] m24 gateway request_id 幂等/冲突/actor 作用域")
	var b: Dictionary = _fresh()
	var rb: Dictionary = _with_price(b["session"], b["fx"], 9000)
	var s = _use(rb, b["session"])
	var gw = _gw(rb, b["gateway"])
	var r1: Dictionary = _buy(gw, 10, "m24k1", "m24-r1")
	_ok(bool(r1.get("ok", false)), "m24.1 首次 submit 成功")
	var st1: String = _state_core(s)
	var r2: Dictionary = _sub(gw, "market_buy", _bay(10, "m24k1"), "m24-r1")
	_ok(bool(r2.get("ok", false)) and bool(r2.get("idempotent_replay", false)) == true, "m24.2 同 request_id 同 payload → gateway 幂等回放 idempotent_replay=true", _canon({"ok": r2.get("ok", false), "replay": r2.get("idempotent_replay", false), "code": r2.get("code", "")}))
	_ok(_state_core(s) == st1 and _led(s).size() == 1 and _fee(s) == 1, "m24.3 gateway 回放不二次执行（ledger=1/fee=1）", _canon({"led": _led(s).size(), "fee": _fee(s)}))
	var r3: Dictionary = _sub(gw, "market_buy", _bay(11, "m24k1"), "m24-r1")
	_ok(not bool(r3.get("ok", true)) and str(r3.get("code", "")) == "IDEMPOTENCY_CONFLICT", "m24.4 同 request_id 异 payload → IDEMPOTENCY_CONFLICT", str(r3.get("code", "")))
	_ok(_state_core(s) == st1, "m24.5 gateway 冲突不改状态")
	# actor 作用域：offline 同 request_id 视为新请求（客户端 key 换新）
	var r4: Dictionary = _buy(gw, 12, "m24k2", "m24-r1", "offline")
	_ok(bool(r4.get("ok", false)) and str(r4.get("actor", "")) == "offline" and bool(r4.get("idempotent_replay", true)) == false, "m24.6 同 request_id 不同 actor(offline) 按新请求执行", _canon({"ok": r4.get("ok", false), "actor": r4.get("actor", ""), "code": r4.get("code", "")}))
	_ok(_led(s).size() == 2 and int(_ops(s).get("net_qty", -1)) == 22, "m24.7 第二笔正常入账 net=22", _canon(_ops(s)))


# ================================================================
# m25 月更一次 / 历史 / 跨年 / 截断
# ================================================================
func _m25() -> void:
	print("[n1m] m25 月底月更一次、历史字段、跨年")
	var b: Dictionary = _fresh()
	var s = b["session"]
	var module = b["market_module"]
	var rids: Array = _mv(s)["region_ids"]
	var ridx: int = rids.find(REG_QX)
	var adv: bool = _advance_to(s, DEF_YEAR, 1, 30)
	_ok(adv and _ymd(s) == "-770-01-30", "m25.1 推进到 -770-01-30（月更已触发）", _ymd(s))
	var mv: Dictionary = _mv(s)
	_ok(str(mv["last_monthly_year_month"]) == "-770/01", "m25.2 last_monthly_year_month=-770/01", str(mv["last_monthly_year_month"]))
	_ok(_hist(s).size() == 8, "m25.3 首次月更历史 8 条（每地区 1 条）", str(_hist(s).size()))
	_ok(_price(s) == 8900, "m25.4 默认序列 1 月末价 8900", str(_price(s)))
	_ok(int(mv["price_last_month_bp_by_region"][REG_QX]) == 10000, "m25.5 price_last_month=10000")
	_ok(int(mv["last_monthly_change_bp"][REG_QX]) == -1100, "m25.6 last_monthly_change=-1100", str(mv["last_monthly_change_bp"][REG_QX]))
	_ok(_stock(s) == 1000 and _fee(s) == 0 and _led(s).is_empty(), "m25.7 月更不动库存/fee/ledger")
	var op: Dictionary = _ops(s)
	_ok(str(op.get("year_month", "")) == "-770/02" and int(op.get("buy_qty", -1)) == 0 and int(op.get("sell_qty", -1)) == 0 and int(op.get("net_qty", -1)) == 0, "m25.8 月更后 ops 重置为 -770/02 零值", _canon(op))
	var h: Array = _hist(s)
	if h.size() == 8:
		var e: Dictionary = h[ridx]
		var exp_e: Dictionary = {
			"seq": ridx + 1, "closed_year_month": "-770/01", "year_month_updated_for": "-770/02",
			"region_id": REG_QX, "base_price_bp": 10000, "new_price_bp": 8900, "step_bp": -1100,
			"target_bp": 8900, "demand_idx_bp": 10000, "supply_idx_bp": 11000,
			"grain_harvest_index_bp": 11000, "idxs_gap_bp": -1000, "harvest_gap_bp": 1000,
			"term_harvest_bp": -100, "stock_pressure_bp": 0, "official_impulse_bp": 0,
			"net_official_buy_qty": 0, "market_stock_he": 1000,
		}
		_ok(_canon(e) == _canon(exp_e), "m25.9 月更历史条目全字段精确（" + REG_QX + "）", _canon(e))
		_ok(str((h[0] as Dictionary).get("region_id", "")) == str(rids[0]) and int((h[0] as Dictionary).get("seq", -1)) == 1, "m25.10 历史按 region_ids 顺序、seq 从 1 起", _canon(h[0]))
	# 同月重复不二次
	var st: String = _state_core(s)
	var od: Dictionary = module.on_day(s)
	_ok(bool(od.get("ok", false)) and _state_core(s) == st and _hist(s).size() == 8, "m25.11 同月重复 on_day 不二次月更", _canon({"n": _hist(s).size(), "ok": od.get("ok", false)}))
	var mu: Dictionary = module.month_end_update(s)
	_ok(bool(mu.get("ok", false)) and _state_core(s) == st, "m25.12 同月重复 month_end_update 直接调用为 no-op", _canon(mu))
	# 跨月推进（day30 → 下月 day1 不再触发月更）
	var rd: Dictionary = s.run_day()
	_ok(bool(rd.get("ok", false)) and _ymd(s) == "-770-02-01", "m25.13 30 日之后 run_day 到 -770-02-01", _ymd(s))
	_ok(_hist(s).size() == 8 and _price(s) == 8900 and str(_mv(s)["last_monthly_year_month"]) == "-770/01", "m25.14 月初不重复月更（历史仍 8、价 8900）")
	# 连续月序列
	_advance_to(s, DEF_YEAR, 2, 30)
	_ok(_hist(s).size() == 16 and _price(s) == 10900 and int(_mv(s)["price_last_month_bp_by_region"][REG_QX]) == 8900 and int(_mv(s)["last_monthly_change_bp"][REG_QX]) == 2000, "m25.15 2 月末价 10900（步长夹紧 +2000）", _canon({"price": _price(s), "last": _mv(s)["price_last_month_bp_by_region"][REG_QX], "chg": _mv(s)["last_monthly_change_bp"][REG_QX], "hist": _hist(s).size()}))
	var h16: Array = _hist(s)
	if h16.size() == 16:
		var e2: Dictionary = h16[8 + ridx]
		_ok(int(e2.get("base_price_bp", -1)) == 8900 and int(e2.get("new_price_bp", -1)) == 10900 and int(e2.get("step_bp", -9)) == 2000 and int(e2.get("target_bp", -1)) == 12200 and int(e2.get("grain_harvest_index_bp", -1)) == 8000 and int(e2.get("supply_idx_bp", -1)) == 8000, "m25.16 2 月历史条目：base 8900/new 10900/step 2000/target 12200/gh 8000", _canon(e2))
		_ok(str(e2.get("closed_year_month", "")) == "-770/02" and str(e2.get("year_month_updated_for", "")) == "-770/03" and int(e2.get("seq", -1)) == 8 + ridx + 1, "m25.17 2 月历史条目 closed/updated_for/seq", _canon(e2))
	_advance_to(s, DEF_YEAR, 3, 30)
	_ok(_hist(s).size() == 24 and _price(s) == 12200, "m25.18 3 月末价 12200", str(_price(s)))
	_advance_to(s, DEF_YEAR, 4, 30)
	_ok(_hist(s).size() == 32 and _price(s) == 12200 and int(_mv(s)["last_monthly_change_bp"][REG_QX]) == 0, "m25.19 4 月末价 12200（步长 0）", str(_price(s)))
	_advance_to(s, DEF_YEAR, 5, 30)
	_ok(_hist(s).size() == 40 and _price(s) == 12200, "m25.20 5 月末价 12200（文档默认序列 8900/10900/12200/12200）", str(_price(s)))
	# 到 12 月末（跨年）
	var t0: int = Time.get_ticks_msec()
	var adv2: bool = _advance_to(s, DEF_YEAR, 12, 30)
	var elapsed: int = Time.get_ticks_msec() - t0
	_ok(adv2 and _ymd(s) == "-770-12-30", "m25.21 推进到 -770-12-30", _ymd(s))
	_ok(_hist(s).size() == 96 and str(_mv(s)["last_monthly_year_month"]) == "-770/12", "m25.22 12 月末历史 96 条（12×8）、last= -770/12", _canon({"hist": _hist(s).size(), "last": _mv(s)["last_monthly_year_month"]}))
	var h96: Array = _hist(s)
	var last_e: Dictionary = h96[96 - 8 + ridx] if h96.size() >= 96 else {}
	_ok(str(last_e.get("closed_year_month", "")) == "-770/12" and str(last_e.get("year_month_updated_for", "")) == "-769/01", "m25.23 跨年月更历史 closed=-770/12、updated_for=-769/01", _canon({"c": last_e.get("closed_year_month", ""), "u": last_e.get("year_month_updated_for", "")}))
	_ok(str(_ops(s).get("year_month", "")) == "-769/01", "m25.24 跨年月更后 ops.year_month=-769/01", str(_ops(s).get("year_month", "")))
	_ok(_price(s) == 8900, "m25.25 跨年序列末价 8900", str(_price(s)))
	# 下一月月更触发截断（保持 96）
	var rd2: Dictionary = s.run_day()
	_ok(bool(rd2.get("ok", false)) and _ymd(s) == "-769-01-01", "m25.26 跨年后到 -769-01-01", _ymd(s))
	_advance_to(s, -769, 1, 30)
	var h2: Array = _hist(s)
	_ok(h2.size() == 96, "m25.27 历史超 96 截断（pop_front）保持 96", str(h2.size()))
	if h2.size() == 96:
		_ok(str((h2[0] as Dictionary).get("closed_year_month", "")) == "-770/02", "m25.28 截断后历史首条 closed_year_month=-770/02", str((h2[0] as Dictionary).get("closed_year_month", "")))
	_ok(elapsed < 30000, "m25.29 性能：推进 11 个月（约 330 日）耗时合理", str(elapsed) + "ms")


# ================================================================
# m26/m27 公式默认序列 / 步长夹紧
# ================================================================
func _m26_27() -> void:
	print("[n1m] m26/m27 月更公式默认序列与步长夹紧")
	var f1: Dictionary = Market.compute_next_price(10000, 10000, 11000, 11000, 1000, 1000, 0)
	_ok(bool(f1.get("ok", false)) and int(f1.get("new_price_bp", -1)) == 8900 and int(f1.get("step_bp", 99)) == -1100 and int(f1.get("target_bp", -1)) == 8900, "m26.1 步1：base 10000/gh 11000 → target 8900/new 8900/step −1100", _canon(f1))
	_ok(int(f1.get("idxs_gap_bp", 9)) == -1000 and int(f1.get("term_harvest_bp", 9)) == -100 and int(f1.get("stock_pressure_bp", 9)) == 0 and int(f1.get("official_impulse_bp", 9)) == 0, "m26.2 步1 中间项 idxs_gap=-1000/term=-100/pressure=0/impulse=0")
	var f2: Dictionary = Market.compute_next_price(8900, 10000, 8000, 8000, 1000, 1000, 0)
	_ok(bool(f2.get("ok", false)) and int(f2.get("target_bp", -1)) == 12200 and int(f2.get("step_bp", 99)) == 2000 and int(f2.get("new_price_bp", -1)) == 10900 and int(f2.get("raw_step_bp", 0)) == 3300, "m26.3 步2：base 8900/gh 8000 → target 12200/raw 3300/step 夹紧 2000/new 10900", _canon(f2))
	var f3: Dictionary = Market.compute_next_price(10900, 10000, 8000, 8000, 1000, 1000, 0)
	_ok(bool(f3.get("ok", false)) and int(f3.get("new_price_bp", -1)) == 12200 and int(f3.get("step_bp", 99)) == 1300, "m26.4 步3：base 10900 → step 1300/new 12200", _canon(f3))
	var f4: Dictionary = Market.compute_next_price(12200, 10000, 8000, 8000, 1000, 1000, 0)
	_ok(bool(f4.get("ok", false)) and int(f4.get("new_price_bp", -1)) == 12200 and int(f4.get("step_bp", 99)) == 0, "m26.5 步4：base 12200 → step 0/new 12200", _canon(f4))
	# 夹紧项
	var fimp: Dictionary = Market.compute_next_price(10000, 10000, 10000, 10000, 1000, 1000, 1000)
	_ok(int(fimp.get("official_impulse_bp", 9)) == 500 and int(fimp.get("target_bp", -1)) == 10500, "m26.6 official_impulse 夹紧 ±500", _canon(fimp))
	var fsp: Dictionary = Market.compute_next_price(10000, 10000, 10000, 10000, 5000, 1000, 0)
	_ok(int(fsp.get("stock_pressure_bp", 9)) == -500 and int(fsp.get("target_bp", -1)) == 9500, "m26.7 stock_pressure 夹紧 ±500（库存 5000）", _canon(fsp))
	var fsp2: Dictionary = Market.compute_next_price(10000, 10000, 10000, 10000, 0, 1000, 0)
	_ok(int(fsp2.get("stock_pressure_bp", 9)) == 500 and int(fsp2.get("target_bp", -1)) == 10500, "m26.8 stock_pressure 下限库存 0 → +500", _canon(fsp2))
	var fgap: Dictionary = Market.compute_next_price(10000, 10000, 15000, 10000, 1000, 1000, 0)
	_ok(int(fgap.get("idxs_gap_bp", 9)) == -3000, "m26.9 idxs_gap 夹紧 −3000（supply 口径用 supply_idx 入参）", _canon(fgap))
	var fh: Dictionary = Market.compute_next_price(10000, 10000, 10000, 20000, 1000, 1000, 0)
	_ok(int(fh.get("harvest_gap_bp", 9)) == 3000 and int(fh.get("term_harvest_bp", 9)) == -300, "m26.10 harvest_gap 夹紧 +3000 → term −300", _canon(fh))
	# m27 步长夹紧
	var c1: Dictionary = Market.compute_next_price(5000, 10000, 8000, 8000, 1000, 1000, 0)
	_ok(int(c1.get("target_bp", -1)) == 12200 and int(c1.get("raw_step_bp", 0)) == 7200 and int(c1.get("step_bp", 99)) == 2000 and int(c1.get("new_price_bp", -1)) == 7000, "m27.1 base 5000 → raw 7200/step +2000/new 7000", _canon(c1))
	var c2: Dictionary = Market.compute_next_price(20000, 10000, 8000, 8000, 1000, 1000, 0)
	_ok(int(c2.get("target_bp", -1)) == 12200 and int(c2.get("raw_step_bp", 0)) == -7800 and int(c2.get("step_bp", 99)) == -2000 and int(c2.get("new_price_bp", -1)) == 18000, "m27.2 base 20000 → raw −7800/step −2000/new 18000", _canon(c2))


# ================================================================
# m28 确定性（同种子同结果）+ 连续守恒
# ================================================================
func _m28() -> void:
	print("[n1m] m28 同种子确定性")
	var res: Array = []
	for i in range(2):
		var b: Dictionary = _fresh()
		var fx: Dictionary = b["fx"]
		var rb: Dictionary = _with_price(b["session"], fx, 9000)
		var s = _use(rb, b["session"])
		var gw = _gw(rb, b["gateway"])
		_buy(gw, 100, "m28a", "m28-r1")
		_advance_to(s, DEF_YEAR, 2, 1)
		var rb2: Dictionary = _with_price(s, fx, 11500)
		s = _use(rb2, s)
		gw = _gw(rb2, gw)
		_sell(gw, 40, "m28b", "m28-r2")
		res.append(_canon({"mv": _mv(s), "fv": _fv(s)}))
	_ok(res.size() == 2 and str(res[0]) == str(res[1]), "m28.1 同种子两独立会话同操作序列 → market+fiscal 状态完全一致")
	# 确定性结果的具体值（可复现）：买 100@9000（1月），月更后 8950，2月卖 40@11500
	var b3: Dictionary = _fresh()
	var fx3: Dictionary = b3["fx"]
	var rb3: Dictionary = _with_price(b3["session"], fx3, 9000)
	var s3 = _use(rb3, b3["session"])
	var gw3 = _gw(rb3, b3["gateway"])
	var t0: int = _tr(s3)
	var p0: int = _priv(s3)
	_buy(gw3, 100, "m28c", "m28-r1")
	_ok((_tr(s3) - t0) + (_priv(s3) - p0) == 0, "m28.2 单笔官买 ΔT+ΔP=0", str((_tr(s3) - t0) + (_priv(s3) - p0)))
	_advance_to(s3, DEF_YEAR, 2, 1)
	_ok(_price(s3) == 8950, "m28.3 1 月买 100 后月底价 8950（base 9000/stock 1100/net 100）", str(_price(s3)))
	var t1: int = _tr(s3)
	var p1: int = _priv(s3)
	var rin: Dictionary = _with_price(s3, fx3, 11500)
	s3 = _use(rin, s3)
	gw3 = _gw(rin, gw3)
	var rs: Dictionary = _sell(gw3, 40, "m28d", "m28-r2")
	var ef: Dictionary = rs.get("effect", {}) if typeof(rs.get("effect", {})) == TYPE_DICTIONARY else {}
	_ok(bool(rs.get("ok", false)) and int(ef.get("gross_qian", -1)) == 184 and int(ef.get("fee_qian", -1)) == 4, "m28.4 2 月卖 40@11500：gross=184 fee=4", _canon(ef))
	_ok((_tr(s3) - t1) + (_priv(s3) - p1) == 0, "m28.5 单笔平粜 ΔT+ΔP=0", str((_tr(s3) - t1) + (_priv(s3) - p1)))
	_ok(_led(s3).size() == 2 and _fee(s3) == 12, "m28.6 两笔成交 ledger=2/fee_memo=12", _canon({"led": _led(s3).size(), "fee": _fee(s3)}))


# ================================================================
# m29 读档不重复月更
# ================================================================
func _m29() -> void:
	print("[n1m] m29 读档续月不重复月更")
	var b: Dictionary = _fresh()
	var fx: Dictionary = b["fx"]
	var s = b["session"]
	_advance_to(s, DEF_YEAR, 1, 30)
	var snap: Dictionary = s.snapshot()
	var mv0: String = _canon(snap["modules"]["market"])
	var rb: Dictionary = Factory.restore_wired_m3(snap, fx)
	_ok_restore(rb, "m29.1 月更后快照 restore 成功")
	var s2 = _use(rb, s)
	_ok(_canon(_mv(s2)) == _canon(snap["modules"]["market"]["market_v1"]), "m29.2 restore 后市场状态与快照完全一致（不重跑月更）")
	_ok(_hist(s2).size() == 8 and _price(s2) == 8900 and str(_mv(s2)["last_monthly_year_month"]) == "-770/01", "m29.3 已月更历史 8/价 8900/last=-770/01 保持")
	# 读档后同日再触发 on_day 不二次
	var module2 = rb["market_module"]
	var before: String = _state_core(s2)
	var od: Dictionary = module2.on_day(s2)
	_ok(bool(od.get("ok", false)) and _state_core(s2) == before, "m29.4 读档后同日 on_day 不二次月更", _canon(od))
	var rd: Dictionary = s2.run_day()
	_ok(bool(rd.get("ok", false)) and _ymd(s2) == "-770-02-01" and _hist(s2).size() == 8 and _price(s2) == 8900, "m29.5 读档续月到 -770-02-01 不重复月更（历史 8/价 8900）", _canon({"ymd": _ymd(s2), "hist": _hist(s2).size(), "price": _price(s2)}))
	_ok(_canon(snap["modules"]["market"]) == mv0, "m29.6 原快照未被 restore 修改")


# ================================================================
# m30 快照 JSON 往返
# ================================================================
func _m30() -> void:
	print("[n1m] m30 快照 JSON 往返同价/同状态")
	var b: Dictionary = _fresh()
	var fx: Dictionary = b["fx"]
	var rb0: Dictionary = _with_price(b["session"], fx, 8900)
	var s = _use(rb0, b["session"])
	var gw = _gw(rb0, b["gateway"])
	_buy(gw, 100, "m30a", "m30-r1")
	_advance_to(s, DEF_YEAR, 1, 30)
	var snap: Dictionary = s.snapshot()
	_ok(_hist(s).size() == 8 and _price(s) == 8950, "m30.1 成交+月更后历史 8、价 8950", _canon({"hist": _hist(s).size(), "price": _price(s)}))
	var js: String = JSON.stringify(snap)
	var parsed = JSON.parse_string(js)
	_ok(typeof(parsed) == TYPE_DICTIONARY, "m30.2 JSON.stringify→parse 成功")
	var rb: Dictionary = Factory.restore_wired_m3(parsed, fx)
	_ok_restore(rb, "m30.3 JSON 往返快照 restore 成功")
	var s2 = _use(rb, s)
	_ok(_canon(_mv(s2)) == _canon(snap["modules"]["market"]["market_v1"]), "m30.4 JSON 往返后 market_v1 全状态一致（价/库存/ops/历史/fee/ledger/idem）")
	_ok(_price(s2) == 8950 and _stock(s2) == 1100 and _fee(s2) == 8 and _led(s2).size() == 1 and _idem(s2).size() == 1, "m30.5 JSON 往返后关键值 price 8950/stock 1100/fee 8/ledger 1/idem 1", _canon({"price": _price(s2), "stock": _stock(s2), "fee": _fee(s2), "led": _led(s2).size(), "idem": _idem(s2).size()}))
	_ok(_tr(s2) == _tr(s) and _priv(s2) == _priv(s), "m30.6 JSON 往返后 fiscal 现金 T/P 一致", _canon({"T": _tr(s2), "P": _priv(s2)}))
	_ok(_canon(_fv(s2)) == _canon(_fv(s)), "m30.7 JSON 往返后 fiscal_view 完全一致")
	_ok(str(_mv(s2)["last_monthly_year_month"]) == "-770/01" and _hist(s2).size() == 8, "m30.8 JSON 往返后 last_monthly_year_month/历史条数一致")
	# 读档后续月
	var gw2 = _gw(rb, gw)
	var rd: Dictionary = s2.run_day()
	_ok(bool(rd.get("ok", false)) and _ymd(s2) == "-770-02-01" and _price(s2) == 8950, "m30.9 读档续月到 -770-02-01（价 8950、不重复月更）", _canon({"ymd": _ymd(s2), "price": _price(s2)}))
	var rbuy: Dictionary = _buy(gw2, 150, "m30b", "m30-r2")
	_ok(bool(rbuy.get("ok", false)) and int(_ops(s2).get("net_qty", -1)) == 150 and str(_ops(s2).get("year_month", "")) == "-770/02", "m30.10 读档后新月（-770/02）ops 归零，卖/买卖 150 成功 net=150", _canon({"ok": rbuy.get("ok", false), "code": rbuy.get("code", ""), "ops": _ops(s2)}))


# ================================================================
# m31 读档不绕过限购/幂等保留
# ================================================================
func _m31() -> void:
	print("[n1m] m31 读档不重复执行、限购/幂等保留")
	var b: Dictionary = _fresh()
	var fx: Dictionary = b["fx"]
	var rb0: Dictionary = _with_price(b["session"], fx, 9000)
	var s = _use(rb0, b["session"])
	var gw = _gw(rb0, b["gateway"])
	var r1: Dictionary = _buy(gw, 200, "m31a", "m31-r1")
	_ok(bool(r1.get("ok", false)) and int(_ops(s).get("net_qty", -1)) == 200 and _fee(s) == 15, "m31.1 1 月买 200 成功 net=200/fee=15")
	var snap: Dictionary = s.snapshot()
	var parsed = JSON.parse_string(JSON.stringify(snap))
	var rb: Dictionary = Factory.restore_wired_m3(parsed, fx)
	_ok_restore(rb, "m31.2 JSON 往返 restore 成功")
	var s2 = _use(rb, s)
	var gw2 = _gw(rb, gw)
	_ok(_canon(_mv(s2)) == _canon(snap["modules"]["market"]["market_v1"]), "m31.3 读档后 market_v1 与快照一致")
	var before: String = _state_core(s2)
	var r2: Dictionary = _buy(gw2, 1, "m31b", "m31-r2")
	_ok(not bool(r2.get("ok", true)) and str(r2.get("code", "")) == "MONTHLY_LIMIT_EXCEEDED", "m31.4 读档后同月再买 1 → MONTHLY_LIMIT_EXCEEDED（限购不绕过）", str(r2.get("code", "")))
	_ok(_state_core(s2) == before, "m31.5 限购拒绝不改状态")
	var r3: Dictionary = _buy(gw2, 200, "m31a", "m31-r3")
	var ef3: Dictionary = r3.get("effect", {}) if typeof(r3.get("effect", {})) == TYPE_DICTIONARY else {}
	_ok(bool(r3.get("ok", false)) and bool(ef3.get("idempotent_replay", false)) == true and _canon(r3.get("result", {})) == _canon(r1.get("result", {})), "m31.6 读档后同 key 回放幂等（不重复扣/成交），result 同首次", _canon(ef3))
	_ok(_led(s2).size() == 1 and _fee(s2) == 15 and _stock(s2) == 1200, "m31.7 读档 + 回放后 ledger=1/fee=15/stock=1200（未二次执行）", _canon({"led": _led(s2).size(), "fee": _fee(s2), "stock": _stock(s2)}))
	var r4: Dictionary = _buy(gw2, 199, "m31a", "m31-r4")
	_ok(not bool(r4.get("ok", true)) and str(r4.get("code", "")) == "IDEMPOTENCY_CONFLICT", "m31.8 读档后同 key 异 payload → IDEMPOTENCY_CONFLICT", str(r4.get("code", "")))
	_ok(_state_core(s2) == before, "m31.9 冲突拒绝不改状态")
	# 读档续月：逐日推进到 day30 月更一次，新月可买（run_day 每次只推进 1 日）
	var rdok: bool = _advance_to(s2, DEF_YEAR, 1, 30)
	_ok(rdok and _ymd(s2) == "-770-01-30" and _hist(s2).size() == 8 and _price(s2) == 9000, "m31.10 读档后推进到 1 月 30 日月更一次（历史 8、价 9000）", _canon({"ymd": _ymd(s2), "hist": _hist(s2).size(), "price": _price(s2)}))
	var rd2ok: bool = _advance_to(s2, DEF_YEAR, 2, 1)
	_ok(rd2ok and _ymd(s2) == "-770-02-01" and _hist(s2).size() == 8, "m31.11 续月到 -770-02-01 不重复月更", _ymd(s2))
	var r5: Dictionary = _buy(gw2, 1, "m31c", "m31-r5")
	_ok(bool(r5.get("ok", false)) and int(_ops(s2).get("net_qty", -1)) == 1 and str(_ops(s2).get("year_month", "")) == "-770/02", "m31.12 新月买 1 成功、限购重置 net=1", _canon({"ok": r5.get("ok", false), "code": r5.get("code", ""), "ops": _ops(s2)}))


# ================================================================
# m32 坏快照 fail-closed
# ================================================================
func _m32() -> void:
	print("[n1m] m32 坏版本/坏数据 restore fail-closed")
	var b: Dictionary = _fresh()
	var fx: Dictionary = b["fx"]
	var rb0: Dictionary = _with_price(b["session"], fx, 9000)
	var s = _use(rb0, b["session"])
	var gw = _gw(rb0, b["gateway"])
	_buy(gw, 10, "m32a", "m32-r1")
	var base: Dictionary = s.snapshot()
	var rb_ok: Dictionary = Factory.restore_wired_m3(base, fx)
	_ok(bool(rb_ok.get("ok", false)), "m32.0 基线快照 restore 成功")
	var cases: Array = []
	# a) 缺 market 模块状态
	var c1: Dictionary = base.duplicate(true)
	c1["modules"].erase("market")
	cases.append([c1, "MISSING_MARKET_STATE", "modules 缺 market"])
	var c2: Dictionary = base.duplicate(true)
	c2["modules"]["market"] = {}
	cases.append([c2, "MISSING_MARKET_STATE", "modules.market 为空字典"])
	var c3: Dictionary = base.duplicate(true)
	c3["modules"]["market"] = {"not_market_v1": {}}
	cases.append([c3, "MISSING_MARKET_STATE", "modules.market 缺 market_v1"])
	var c4: Dictionary = base.duplicate(true)
	c4["modules"]["market"]["market_v1"]["schema_version"] = 2
	cases.append([c4, "MARKET_STATE_VERSION", "schema_version=2"])
	var c5: Dictionary = base.duplicate(true)
	c5["modules"]["market"]["market_v1"]["schema_version"] = "1"
	cases.append([c5, "MARKET_STATE_VERSION", "schema_version=\"1\""])
	var c6: Dictionary = base.duplicate(true)
	c6["modules"]["market"]["market_v1"]["region_ids"] = []
	cases.append([c6, "MARKET_STATE_CORRUPT", "region_ids=[]"])
	var c7: Dictionary = base.duplicate(true)
	var dup: Array = (base["modules"]["market"]["market_v1"]["region_ids"] as Array).duplicate()
	dup.append(dup[0])
	c7["modules"]["market"]["market_v1"]["region_ids"] = dup
	cases.append([c7, "MARKET_STATE_CORRUPT", "region_ids 重复"])
	var c8: Dictionary = base.duplicate(true)
	c8["modules"]["market"]["market_v1"]["price_bp_by_region"][REG_QX] = 4999
	cases.append([c8, "MARKET_STATE_CORRUPT", "price 4999"])
	var c9: Dictionary = base.duplicate(true)
	c9["modules"]["market"]["market_v1"]["price_bp_by_region"][REG_QX] = 20001
	cases.append([c9, "MARKET_STATE_CORRUPT", "price 20001"])
	var c10: Dictionary = base.duplicate(true)
	c10["modules"]["market"]["market_v1"]["price_bp_by_region"][REG_QX] = "10000"
	cases.append([c10, "MARKET_STATE_CORRUPT", "price 字符串"])
	var c11: Dictionary = base.duplicate(true)
	c11["modules"]["market"]["market_v1"]["price_last_month_bp_by_region"][REG_QX] = 20001
	cases.append([c11, "MARKET_STATE_CORRUPT", "price_last 20001"])
	var c12: Dictionary = base.duplicate(true)
	c12["modules"]["market"]["market_v1"]["market_stock_by_region"][REG_QX] = -1
	cases.append([c12, "MARKET_STATE_CORRUPT", "stock=-1"])
	var c13: Dictionary = base.duplicate(true)
	c13["modules"]["market"]["market_v1"]["month_ops_by_region"][REG_QX] = {"year_month": "-770/01", "buy_qty": 10, "sell_qty": 0, "net_qty": 9}
	cases.append([c13, "MARKET_STATE_CORRUPT", "month_ops net 与买卖不一致"])
	var c14: Dictionary = base.duplicate(true)
	c14["modules"]["market"]["market_v1"]["month_ops_by_region"][REG_QX] = {"year_month": "-770/01", "buy_qty": 201, "sell_qty": 0, "net_qty": 201}
	cases.append([c14, "MARKET_STATE_CORRUPT", "month_ops net 超限 201"])
	var c15: Dictionary = base.duplicate(true)
	c15["modules"]["market"]["market_v1"]["month_ops_by_region"][REG_QX] = {"year_month": "-770/01", "buy_qty": -1, "sell_qty": 0, "net_qty": -1}
	cases.append([c15, "MARKET_STATE_CORRUPT", "month_ops 负数"])
	var c16: Dictionary = base.duplicate(true)
	c16["modules"]["market"]["market_v1"]["fee_memo_qian"] = -1
	cases.append([c16, "MARKET_STATE_CORRUPT", "fee_memo=-1"])
	var c17: Dictionary = base.duplicate(true)
	c17["modules"]["market"]["market_v1"]["ledger"] = {"seq": 1}
	cases.append([c17, "MARKET_STATE_CORRUPT", "ledger 非数组"])
	var c18: Dictionary = base.duplicate(true)
	c18["modules"]["market"]["market_v1"]["ledger"] = [{"seq": 2}]
	cases.append([c18, "MARKET_STATE_CORRUPT", "ledger seq 非从 1 连续"])
	var c19: Dictionary = base.duplicate(true)
	c19["modules"]["market"]["market_v1"]["ledger"] = []
	cases.append([c19, "MARKET_STATE_CORRUPT", "next_seq 与 ledger 长度不一致"])
	var c20: Dictionary = base.duplicate(true)
	c20["modules"]["market"]["market_v1"]["next_seq"] = 99
	cases.append([c20, "MARKET_STATE_CORRUPT", "next_seq=99 不一致"])
	var c21: Dictionary = base.duplicate(true)
	c21["modules"]["market"]["market_v1"]["idem"] = []
	cases.append([c21, "MARKET_STATE_CORRUPT", "idem 非字典"])
	var c22: Dictionary = base.duplicate(true)
	var hist_big: Array = []
	for i in range(97):
		hist_big.append({"seq": i + 1, "region_id": REG_QX})
	c22["modules"]["market"]["market_v1"]["monthly_price_history"] = hist_big
	cases.append([c22, "MARKET_STATE_CORRUPT", "history 97 条超限"])
	var c23: Dictionary = base.duplicate(true)
	c23["modules"]["market"]["market_v1"]["monthly_price_history"] = ["not_dict"]
	cases.append([c23, "MARKET_STATE_CORRUPT", "history 条目非字典"])
	var c24: Dictionary = base.duplicate(true)
	c24["modules"]["market"]["market_v1"] = "broken"
	cases.append([c24, "MARKET_STATE_CORRUPT", "market_v1 非字典"])
	var idx := 1
	for c in cases:
		var snap: Dictionary = c[0]
		var exp: String = str(c[1])
		var label: String = str(c[2])
		var before_in: String = _canon(snap)
		var rr: Dictionary = Factory.restore_wired_m3(snap, fx)
		_ok(not bool(rr.get("ok", true)) and str(rr.get("code", "")) == exp, "m32.%d 坏快照拒绝[%s] → %s" % [idx, label, exp], _canon({"ok": rr.get("ok", false), "code": rr.get("code", ""), "msg": rr.get("message", "")}))
		_ok(_canon(snap) == before_in, "m32.%d 坏快照输入不被修改[%s]" % [idx, label])
		idx += 1
	# 原会话不受失败 restore 影响
	var before_s: String = _state_core(s)
	var rr2: Dictionary = Factory.restore_wired_m3(c4, fx)
	_ok(not bool(rr2.get("ok", true)) and _state_core(s) == before_s, "m32.99 失败 restore 不污染原会话状态")
	# 缺地区键补初值（合法宽容）
	var c25: Dictionary = base.duplicate(true)
	(c25["modules"]["market"]["market_v1"]["price_bp_by_region"] as Dictionary).erase(REG_QX)
	(c25["modules"]["market"]["market_v1"]["market_stock_by_region"] as Dictionary).erase(REG_QX)
	var rb25: Dictionary = Factory.restore_wired_m3(c25, fx)
	_ok(bool(rb25.get("ok", false)) and _price(rb25["session"]) == 10000 and _stock(rb25["session"]) == 1000, "m32.100 缺地区键 restore 成功并补初值（价 10000/库存 1000）", _canon({"ok": rb25.get("ok", false), "code": rb25.get("code", ""), "price": _price(rb25["session"]) if bool(rb25.get("ok", false)) else -1}))


# ================================================================
# m33/m34 ReadModel 字段/深拷贝/finance/headline
# ================================================================
func _m33_34() -> void:
	print("[n1m] m33/m34 ReadModel market 字段、深拷贝、finance/headline")
	var b: Dictionary = _fresh()
	var fx: Dictionary = b["fx"]
	var rb: Dictionary = _with_price(b["session"], fx, 8900)
	var s = _use(rb, b["session"])
	var gw = _gw(rb, b["gateway"])
	_buy(gw, 100, "m33a", "m33-r1")
	_advance_to(s, DEF_YEAR, 1, 30)
	var mv: Dictionary = _mv(s)
	var fv: Dictionary = _fv(s)
	var rm: Dictionary = s.read_model()
	_ok(rm.has("market"), "m33.1 ReadModel 顶层含 market 段")
	var m: Dictionary = rm.get("market", {})
	_ok(bool(m.get("available", false)) == true and str(m.get("source", "")) == "real_rules", "m33.2 market.available=true/source=real_rules", _canon({"available": m.get("available", "x"), "source": m.get("source", "x")}))
	_ok(int(m.get("schema_version", -1)) == 1 and (m.get("goods", []) as Array) == ["grain"], "m33.3 schema_version=1/goods=[grain]")
	var mk: Array = m.keys()
	mk.sort()
	var expk: Array = MKT_READ_FIELDS.duplicate()
	expk.sort()
	_ok(mk == expk, "m33.4 market 段字段集合与文档 19 项一致", _canon(mk))
	_ok(_canon(m.get("price_bp_by_region", {})) == _canon(mv["price_bp_by_region"]), "m33.5 price_bp_by_region 与快照一致")
	_ok(_canon(m.get("price_last_month_bp_by_region", {})) == _canon(mv["price_last_month_bp_by_region"]), "m33.6 price_last_month_bp_by_region 与快照一致")
	_ok(_canon(m.get("market_stock_by_region", {})) == _canon(mv["market_stock_by_region"]), "m33.7 market_stock_by_region 与快照一致")
	_ok(int(m.get("stock_ref_grain_he", -1)) == 1000, "m33.8 stock_ref_grain_he=1000")
	_ok(_canon(m.get("monthly_op_grain", {})) == _canon(mv["month_ops_by_region"]) and _canon(m.get("month_ops_by_region", {})) == _canon(mv["month_ops_by_region"]), "m33.9 monthly_op_grain 与 month_ops_by_region 同值且等于快照")
	_ok(_canon(m.get("last_monthly_change_bp", {})) == _canon(mv["last_monthly_change_bp"]) and str(m.get("last_monthly_year_month", "")) == str(mv["last_monthly_year_month"]), "m33.10 last_monthly_change_bp/last_monthly_year_month 与快照一致")
	_ok(_canon(m.get("private_cash_by_region", {})) == _canon(fv["private_cash_qian_by_region"]), "m33.11 private_cash_by_region 来自 fiscal_view")
	_ok(int(m.get("treasury_cash_qian", -1)) == int(fv["treasury_cash_qian"]), "m33.12 treasury_cash_qian 来自 fiscal_view")
	_ok(int(m.get("fee_memo_qian", -1)) == int(mv["fee_memo_qian"]) and int(m.get("fee_memo_qian", -1)) == 8, "m33.13 fee_memo_qian=8 与快照一致", str(m.get("fee_memo_qian", "x")))
	_ok(_canon(m.get("monthly_price_history", [])) == _canon(mv["monthly_price_history"]), "m33.14 monthly_price_history 与快照一致")
	_ok(_canon(m.get("constants", {})) == _canon(EXPECTED_CONSTANTS), "m33.15 constants 13 键一致")
	_ok(int(m.get("ledger_count", -1)) == (mv["ledger"] as Array).size() and int(m.get("ledger_count", -1)) == 1, "m33.16 ledger_count=1", str(m.get("ledger_count", "x")))
	_ok(int(m.get("idempotency_keys", -1)) == (mv["idem"] as Dictionary).size() and int(m.get("idempotency_keys", -1)) == 1, "m33.17 idempotency_keys=1", str(m.get("idempotency_keys", "x")))
	_ok(bool(rm.get("available", {}).get("market", false)) == true, "m33.18 available.market=true")
	# 深拷贝：改返回值不影响后续 read_model
	var orig: String = _canon(m)
	m["price_bp_by_region"][REG_QX] = 1
	m["market_stock_by_region"][REG_QX] = 0
	m["month_ops_by_region"][REG_QX]["net_qty"] = 999
	m["monthly_op_grain"][REG_QX]["buy_qty"] = 999
	m["monthly_price_history"].clear()
	m["fee_memo_qian"] = 999999
	m["treasury_cash_qian"] = 1
	m["private_cash_by_region"][REG_QX] = 1
	m["constants"]["initial_price_bp"] = 1
	m["goods"].append("salt")
	m["ledger_count"] = 999
	m["idempotency_keys"] = 999
	(rm.get("finance", {}) as Dictionary).get("market", {})["price_bp_by_region"][REG_QX] = 2
	(rm.get("headline", {}) as Dictionary)["market_fee_memo_qian_total"] = 777
	var rm2: Dictionary = s.read_model()
	_ok(_canon(rm2.get("market", {})) == orig, "m33.19 改返回值（market 各层）不影响后续 read_model（深拷贝）")
	_ok(_price(s) == 8950 and _stock(s) == 1100 and _fee(s) == 8, "m33.20 改返回值不影响会话状态", _canon({"price": _price(s), "stock": _stock(s), "fee": _fee(s)}))
	_ok(_canon(rm2.get("market", {}).get("price_bp_by_region", {})) == _canon(mv["price_bp_by_region"]), "m33.21 再次 read_model price 与快照一致")
	# m34 finance/headline
	var fin: Dictionary = rm2.get("finance", {})
	_ok(fin.has("market"), "m34.1 finance.market 段存在")
	_ok(_canon(fin.get("market", {})) == _canon(rm2.get("market", {})), "m34.2 finance.market 与顶层 market 完全一致")
	var hd: Dictionary = rm2.get("headline", {})
	var stock_sum := 0
	for REG in (mv["market_stock_by_region"] as Dictionary).keys():
		stock_sum += int(mv["market_stock_by_region"][REG])
	_ok(int(hd.get("market_grain_stock_total_he", -1)) == stock_sum, "m34.3 headline.market_grain_stock_total_he = 各州库存合计", _canon({"h": hd.get("market_grain_stock_total_he", "x"), "sum": stock_sum}))
	_ok(int(hd.get("market_fee_memo_qian_total", -1)) == 8, "m34.4 headline.market_fee_memo_qian_total=8")
	_ok(int(hd.get("treasury_cash_qian", -1)) == int(fv["treasury_cash_qian"]) and int(hd.get("treasury_grain_total", -2)) == 0, "m34.5 headline 核心 treasury 字段保持（未被 market_extra 覆盖）", _canon({"T": hd.get("treasury_cash_qian", "x"), "grain": hd.get("treasury_grain_total", "x")}))
	var priv_sum := 0
	for REG in (fv["private_cash_qian_by_region"] as Dictionary).keys():
		priv_sum += int(fv["private_cash_qian_by_region"][REG])
	_ok(int(hd.get("private_cash_qian_total", -1)) == priv_sum, "m34.6 headline.private_cash_qian_total = 各州民间现金合计", _canon({"h": hd.get("private_cash_qian_total", "x"), "sum": priv_sum}))
	_ok(hd.has("tax_due_qian_ytd") and hd.get("tax_due_qian_ytd") == null and hd.has("tax_collected_qian_ytd") and hd.get("tax_collected_qian_ytd") == null and hd.has("tax_arrears_qian_asof"), "m34.7 headline 核心税项字段保持（null/存在）")
	_ok(typeof(rm2.get("available", {})) == TYPE_DICTIONARY and rm2.get("available", {}).has("works") and rm2.get("available", {}).has("officials") and rm2.get("available", {}).has("market"), "m34.8 available 含 market 及其他模块键")


# ================================================================
# m35 不碰国库粮 / W3 / 只动财政指定字段
# ================================================================
func _m35() -> void:
	print("[n1m] m35 不碰国库粮/W3、只改财政现金")
	var b: Dictionary = _fresh()
	var rb: Dictionary = _with_price(b["session"], b["fx"], 9000)
	var s = _use(rb, b["session"])
	var gw = _gw(rb, b["gateway"])
	var snap0: Dictionary = s.snapshot()
	var fv0: Dictionary = _fv(s)
	var gran0: String = _canon(s.granary_read_view())
	var r: Dictionary = _buy(gw, 30, "m35a", "m35-r1")
	_ok(bool(r.get("ok", false)), "m35.1 官买 30 成功")
	var snap1: Dictionary = s.snapshot()
	var fv1: Dictionary = _fv(s)
	_ok(int(fv1.get("treasury_grain_he", -1)) == int(fv0.get("treasury_grain_he", -2)) and int(fv1.get("treasury_grain_he", -1)) == 0, "m35.2 国库粮 treasury_grain_he 不变（0）", _canon({"b": fv0.get("treasury_grain_he", "x"), "a": fv1.get("treasury_grain_he", "x")}))
	_ok(_canon(s.granary_read_view()) == gran0, "m35.3 W3 粮仓只读视图不变（granary_read_view 深比较）")
	_ok(_canon(snap1["economy"]["w3"]) == _canon(snap0["economy"]["w3"]), "m35.4 W3 持久化状态（economy.w3）不变")
	_ok(_canon(fv1.get("policy", {})) == _canon(fv0.get("policy", {})) and _canon(fv1.get("distress", {})) == _canon(fv0.get("distress", {})) and _canon(fv1.get("monthly_poll", {})) == _canon(fv0.get("monthly_poll", {})), "m35.5 财政 policy/distress/monthly_poll 不变")
	# 财政只变 treasury_cash_qian 与对应地区 private_cash
	_ok(_tr(s) != int(fv0["treasury_cash_qian"]) and _priv(s) != int(fv0["private_cash_qian_by_region"][REG_QX]), "m35.6 只有 T 与对应地区 P 变化")
	var others_same := true
	for REG in (fv0["private_cash_qian_by_region"] as Dictionary).keys():
		if str(REG) != REG and int(fv1["private_cash_qian_by_region"][REG]) != int(fv0["private_cash_qian_by_region"][REG]):
			others_same = false
	_ok(others_same, "m35.7 其他地区民间现金不变")
	# 月更不碰财政
	var s2 = b["session"]
	_advance_to(s2, DEF_YEAR, 1, 30)
	# 注意：s2 是另一会话（未改价），月更在 day30 由 run_day 触发（含 W4 日常结算），故直接再调 month_end_update 验证其本身不改财政
	var before_eco: String = _canon(s2.snapshot()["economy"])
	var module2 = b["market_module"]
	var mu: Dictionary = module2.month_end_update(s2)
	_ok(bool(mu.get("ok", true)), "m35.8 直接调用 month_end_update（已月更月）返回 ok")
	var before2: Dictionary = s2.snapshot()
	var before_fv: String = _canon(_fv(s2))
	# 新月份同月重复 no-op 不改财政
	_ok(_canon(s2.snapshot()["economy"]) == before_eco, "m35.9 month_end_update 不改 economy/fiscal")


# ================================================================
# m36 拒绝无 journal 泄漏
# ================================================================
func _m36() -> void:
	print("[n1m] m36 拒绝不泄漏 journal/ledger/idem、只新增 receipt")
	var b: Dictionary = _fresh()
	var rb: Dictionary = _with_price(b["session"], b["fx"], 9000)
	var s = _use(rb, b["session"])
	var gw = _gw(rb, b["gateway"])
	_buy(gw, 200, "m36ok", "m36-r0")
	# 此时净额已满；以下各类拒绝
	var before_eco: String = _canon(s.snapshot()["economy"])
	var before_mod: String = _canon(s.snapshot()["modules"])
	var jn: int = _journal(s).size()
	var rc0: int = s.receipts_view().size()
	var r1: Dictionary = _buy(gw, 1, "m36a", "m36-r1")  # 月限额
	var r2: Dictionary = _sub(gw, "market_buy", {"region_id": REG_QX, "good": "salt", "quantity": 1, "client_key": "m36b"}, "m36-r2")  # schema
	var r3: Dictionary = _buy(gw, 1, "m36c", "m36-r3", "ai", UNKNOWN_RID)  # 未知地区
	var r4: Dictionary = _sub(gw, "market_buy", {"region_id": REG_QX, "good": "grain", "quantity": 0, "client_key": "m36d"}, "m36-r4")  # 数量
	var r5: Dictionary = _buy(gw, 1, "m36ok", "m36-r5", "ai", REG_WB)  # 幂等冲突
	_ok(str(r1.get("code", "")) == "MONTHLY_LIMIT_EXCEEDED" and str(r2.get("code", "")) == "INVALID_PAYLOAD" and str(r3.get("code", "")) == "UNKNOWN_REGION" and str(r4.get("code", "")) == "INVALID_PAYLOAD" and str(r5.get("code", "")) == "IDEMPOTENCY_CONFLICT", "m36.1 五类拒绝码正确", _canon([r1.get("code", ""), r2.get("code", ""), r3.get("code", ""), r4.get("code", ""), r5.get("code", "")]))
	_ok(not bool(r1.get("ok", true)) and not bool(r2.get("ok", true)) and not bool(r3.get("ok", true)) and not bool(r4.get("ok", true)) and not bool(r5.get("ok", true)), "m36.2 五类均 ok=false")
	_ok(_canon(s.snapshot()["economy"]) == before_eco, "m36.3 拒绝后 economy 完全不变（无 journal 泄漏）")
	_ok(_canon(s.snapshot()["modules"]) == before_mod, "m36.4 拒绝后 modules 完全不变（无 ledger/idem 泄漏）")
	_ok(_journal(s).size() == jn and _led(s).size() == 1 and _idem(s).size() == 1 and _fee(s) == 15, "m36.5 journal/ledger/idem/fee 不变", _canon({"jn": _journal(s).size(), "led": _led(s).size(), "idem": _idem(s).size(), "fee": _fee(s)}))
	_ok(s.receipts_view().size() == rc0 + 5, "m36.6 5 条拒绝各记录 1 条 receipt（receipts 是审计审计，不是状态）", _canon({"before": rc0, "after": s.receipts_view().size()}))
	# 模块直调非法不改变状态
	var before_mod2: String = _canon(s.snapshot()["modules"])
	var module = b["market_module"]
	module.handle_intent("ai", "market_buy", {"region_id": REG_QX, "good": "salt", "quantity": 1, "client_key": "m36e"}, {})
	module.handle_intent("ai", "market_buy", {"region_id": UNKNOWN_RID, "good": "grain", "quantity": 1, "client_key": "m36f"}, {})
	module.handle_intent("ai", "market_buy", {"region_id": REG_QX, "good": "grain", "quantity": 0, "client_key": "m36g"}, {})
	_ok(_canon(s.snapshot()["modules"]) == before_mod2 and _journal(s).size() == jn, "m36.7 模块直调拒绝不改 modules/journal")


# ================================================================
# m37 离线/静态扫描
# ================================================================
func _m37() -> void:
	print("[n1m] m37 静态扫描：离线、无随机/网络/大模型")
	var tokens: Array = [
		"rand" + "i(", "rand" + "f(", "RandomNumber" + "Generator",
		"HTTP" + "Request", "HTTP" + "Client", "WebSocket" + "Peer", "StreamPeer" + "TCP",
		"OS." + "execute", "http" + "://", "https" + "://", "lm" + "studio", "open" + "ai", "LL" + "M",
	]
	var files: Array = [
		"res://godot/scripts/w4/w4_market_min.gd",
		"res://godot/scripts/core/n1_intent_gateway.gd",
		"res://tests/run_n1_market_tests.gd",
	]
	for f in files:
		var src: String = FileAccess.get_file_as_string(str(f))
		_ok(src.length() > 0, "m37.1 源文件可读非空: " + str(f), str(src.length()))
		var hits: Array = []
		for tk in tokens:
			if src.contains(str(tk)):
				hits.append(str(tk))
		_ok(hits.is_empty(), "m37.2 无随机/网络/大模型依赖: " + str(f), _canon(hits))
	var mkt_src: String = FileAccess.get_file_as_string("res://godot/scripts/w4/w4_market_min.gd")
	_ok(mkt_src.contains("month_end_update") and mkt_src.contains("compute_next_price") and mkt_src.contains("treasury_retained_implicit"), "m37.3 market 实现含月更/公式/手续费去向关键字")
	var b: Dictionary = _fresh()
	var module = b["market_module"]
	var a1: Dictionary = module.handle_intent("ai", "market_buy", _bay(1, "m37a"), {})
	var a2: Dictionary = module.handle_intent("ai", "market_buy", _bay(1, "m37b"), {})
	_ok(_canon(a1) == _canon(a2), "m37.4 同状态同日同参数两次调用结果确定一致（无随机）", _canon({"c1": a1.get("code", ""), "c2": a2.get("code", "")}))


# ================================================================
# m38 回归/整体可用（详full回归见 regression.log）
# ================================================================
func _m38() -> void:
	print("[n1m] m38 回归：既有入口/新入口共存")
	var b: Dictionary = _fresh()
	var s = b["session"]
	_ok(s.has_module("market") and s.has_module("works") and s.has_module("budget") and s.has_module("officials"), "m38.1 M3 默认会话含 officials/budget/works/market")
	_ok(s.intent_specs().size() > 0, "m38.2 会话注册了意图 specs")
	var kinds: Array = s.allowed_intent_kinds("ai")
	_ok(kinds.has("market_buy") and kinds.has("market_sell") and kinds.has("works_start"), "m38.3 ai actor 可用 market_buy/market_sell/works_start", _canon(kinds))
	var off_kinds: Array = s.allowed_intent_kinds("offline")
	_ok(off_kinds.has("market_buy") and off_kinds.has("market_sell"), "m38.4 offline actor 可用 market_buy/market_sell", _canon(off_kinds))
	# M2 旧会话无 market 段、available 不含 market
	var b2: Dictionary = Factory.build_wired_m2_default()
	_ok(bool(b2.get("ok", false)), "m38.5 build_wired_m2_default 成功", str(b2.get("code", "")))
	var s2 = b2["session"]
	_ok(not s2.has_module("market") and s2.module_names() == ["officials", "budget"], "m38.6 M2 旧会话模块只有 officials/budget（无 market）", str(s2.module_names()))
	var rm2: Dictionary = s2.read_model()
	_ok(not rm2.has("market"), "m38.7 M2 旧会话 ReadModel 无顶层 market 段", _canon(rm2.keys()))
	_ok(bool(rm2.get("available", {}).get("market", false)) == false and (rm2.get("available", {}) as Dictionary).has("market"), "m38.8 M2 旧会话 available.market=false", _canon(rm2.get("available", {}).get("market", "missing")))
	_ok(not (rm2.get("finance", {}) as Dictionary).has("market"), "m38.9 M2 旧会话 finance 无 market 键")
	_ok(rm2.get("headline", {}).get("market_grain_stock_total_he", null) == null, "m38.10 M2 旧会话 headline 无 market 附加字段")
	# M2 旧会话无法提交 market 意图
	var gw2 = b2["gateway"]
	var rm2r: Dictionary = _buy(gw2, 1, "m38m2", "m38-r1")
	_ok(not bool(rm2r.get("ok", true)) and str(rm2r.get("code", "")) == "UNKNOWN_INTENT", "m38.11 M2 旧会话提交 market_buy → UNKNOWN_INTENT", str(rm2r.get("code", "")))
	# M3 默认会话市场可用
	var rm3: Dictionary = s.read_model()
	_ok(rm3.has("market") and bool(rm3.get("available", {}).get("market", false)) == true, "m38.12 M3 会话 ReadModel 有 market 且 available=true")


# ================================================================
# 入口
# ================================================================
func _run_all() -> void:
	var t0: int = Time.get_ticks_msec()
	_m01()
	_m02()
	_m03()
	_m04_05_06()
	_m07()
	_m08()
	_m09()
	_m10()
	_m11_12()
	_m13()
	_m14()
	_m15_18()
	_m19()
	_m20()
	_m21()
	_m22()
	_m23()
	_m24()
	_m25()
	_m26_27()
	_m28()
	_m29()
	_m30()
	_m31()
	_m32()
	_m33_34()
	_m35()
	_m36()
	_m37()
	_m38()
	var total_ms: int = Time.get_ticks_msec() - t0
	# 文档对 S10 测试本身未设耗时上限；此处仅作本机运行预算参考（全套 ~60s）
	_ok(total_ms < 180000, "perf.1 全套测试总耗时在运行预算内（<180s）", str(total_ms) + "ms")
	print("[n1m] total elapsed=", total_ms, "ms")


func _init() -> void:
	_run_all()
	print("N1-MARKET RESULT passed=%d failed=%d total=%d" % [_pass, _fail, _pass + _fail])
	if _fail > 0:
		print("[n1m] failure list:")
		for fl in _fail_list:
			print("  " + str(fl))
	quit(0 if _fail == 0 else 1)
