class_name N1LiveSession
extends RefCounted
## N1 灰盒 S02 会话门面：在 W4-01 会话之上叠加 receipts、handlers/specs 注册与只读模型出口。
## 唯一经济/税务状态所有者是私有 _w4（W4Session）；本类不新建第二套模拟，不做每帧整份深拷贝。
## 内部不暴露 get_session 之类的对象；只提供受限薄委托（执行/只读深拷贝出口）。

const W4Session = preload("res://godot/scripts/economy/w4_session.gd")
const N1ReadModel = preload("res://godot/scripts/readmodel/n1_read_model.gd")
const ValueUtils = preload("res://godot/scripts/core/value_utils.gd")

const SESSION_SCHEMA_VERSION := 1
const MAX_RECEIPTS := 1000

var _w4: RefCounted = null
var _config: Dictionary = {}
var _receipts: Array = []
var _next_receipt_no: int = 0
var _handlers: Dictionary = {}   # kind -> Callable
var _specs: Array = []           # [{kind,description,actor:[...],payload_schema:{...},source}]
var _last_error: Dictionary = {"ok": true, "code": "OK", "message": ""}
var _modules: Dictionary = {}        # 模块名 -> 模块实例（按 attach 顺序遍历，保证确定性）
var _restored: bool = false
var _pending_modules: Dictionary = {}  # 恢复路径：模块快照状态，attach_module 时消费


static func _fail(code: String, message: String) -> Dictionary:
	return {"ok": false, "code": code, "message": message, "session": null}


static func _dup_config(config: Dictionary) -> Dictionary:
	return config.duplicate(true)


## JSON 往返会把整数变成整值 float；而 W4 from_snapshot_w4 的 canonical_text/哈希对 int/float 敏感。
## 归一化：先把所有整值 float 转回 int，再用「create_w4 + 重演 journal」得到类型正确的快照作模板，
## 对账把真 float（仅 policy 标量）恢复回去。整值 float 的判断用 ValueUtils.is_integral（排除 NaN/inf/超大）。
static func _deep_intify(value):
	match typeof(value):
		TYPE_DICTIONARY:
			for k in (value as Dictionary).keys():
				(value as Dictionary)[k] = _deep_intify((value as Dictionary)[k])
			return value
		TYPE_ARRAY:
			for i in range((value as Array).size()):
				(value as Array)[i] = _deep_intify((value as Array)[i])
			return value
		TYPE_FLOAT:
			if ValueUtils.is_integral(value):
				return int(value)
			return value
		_:
			return value


## 以 node_tmpl（类型正确的快照）为准，把 node_int（全 int 化后）中应为 float 的叶恢复为 float。
## 结构完全一致（同源 journal 重演），逐叶对账；模板为 float 而节点为 int 时补回 float。
static func _reconcile_types(node_int, node_tmpl):
	match typeof(node_tmpl):
		TYPE_DICTIONARY:
			if typeof(node_int) != TYPE_DICTIONARY:
				return node_int
			for k in (node_tmpl as Dictionary).keys():
				if (node_int as Dictionary).has(k):
					(node_int as Dictionary)[k] = _reconcile_types((node_int as Dictionary)[k], (node_tmpl as Dictionary)[k])
			return node_int
		TYPE_ARRAY:
			if typeof(node_int) != TYPE_ARRAY:
				return node_int
			for i in range((node_tmpl as Array).size()):
				if i < (node_int as Array).size():
					(node_int as Array)[i] = _reconcile_types((node_int as Array)[i], (node_tmpl as Array)[i])
			return node_int
		TYPE_FLOAT:
			if typeof(node_int) == TYPE_INT:
				return float(node_int)
			return node_int
		_:
			return node_int


## 从归一化后的 economy 快照，用 create_w4 + 重演 journal 构造类型正确的快照模板。
## 与 W4Session.from_snapshot_w4 步骤 8 的重演完全一致（不含 initial_args）。失败返回空字典作哨兵。
## 成功返回 {"snapshot": 正确类型的 w4_snapshot(), "steps": [每步 w4_request 的 before/after policy 模板]}。
## steps 与成功 w4_request journal 条目一一对应，供 receipts 数值类型对账（policy 标量 float→int 的时序差异）。
static func _replay_template(eco: Dictionary, config: Dictionary) -> Dictionary:
	var w3: Dictionary = eco["w3"]
	var rules: Dictionary = w3["rules"]
	var made: Dictionary = W4Session.create_w4(
		int(rules["seed"]), rules["clock_config"], config["raw_registry"],
		str(config["nation_id"]), config["w3_tables_v7"], config["w4_tables_raw"])
	if not made.get("ok", false):
		return {}
	var tmp: RefCounted = made["session"]
	var steps: Array = []
	for e in eco["w4_extra"]["journal"]:
		var r: Dictionary
		match str(e["op"]):
			"run_day":
				r = tmp.run_day()
			"w3_request":
				r = tmp.w3_request(str(e["kind"]), (e["payload"] as Dictionary).duplicate(true))
			"w4_request":
				var wk: String = str(e["kind"])
				var is_tax_kind: bool = W4Session.W4_KINDS_V1.has(wk)
				var before_policy: Dictionary = {}
				if is_tax_kind:
					before_policy = (tmp.fiscal_view()["policy"] as Dictionary).duplicate(true)
				r = tmp.w4_request(wk, (e["payload"] as Dictionary).duplicate(true))
				if is_tax_kind:
					var after_policy: Dictionary = (tmp.fiscal_view()["policy"] as Dictionary).duplicate(true)
					steps.append({"before_policy": before_policy, "after_policy": after_policy})
			"w4_ext":
				r = tmp.w4_ext(str(e["kind"]), str(e["payload"]["kind"]), (e["payload"]["args"] as Dictionary).duplicate(true))
		if not r.get("ok", false):
			return {}
	return {"snapshot": tmp.w4_snapshot(), "steps": steps}


## 用重演得到的正确类型 policy 模板，把 receipts 里被 JSON 往返 int 化的 policy 标量恢复为 float。
## 只碰 policy 字段（fiscal 视图里唯一的 float 来源），其余字段不动。
static func _reconcile_receipt(r: Dictionary, step: Dictionary) -> void:
	if typeof(r.get("before")) == TYPE_DICTIONARY:
		var b: Dictionary = r["before"]
		if typeof(b.get("policy")) == TYPE_DICTIONARY:
			_reconcile_types(b["policy"], step.get("before_policy", {}))
	if typeof(r.get("after")) == TYPE_DICTIONARY:
		var a: Dictionary = r["after"]
		if typeof(a.get("policy")) == TYPE_DICTIONARY:
			_reconcile_types(a["policy"], step.get("after_policy", {}))
	if typeof(r.get("effect")) == TYPE_DICTIONARY:
		var ef: Dictionary = r["effect"]
		if typeof(ef.get("policy")) == TYPE_DICTIONARY:
			_reconcile_types(ef["policy"], step.get("after_policy", {}))
	if typeof(r.get("result")) == TYPE_DICTIONARY:
		var rs: Dictionary = r["result"]
		if typeof(rs.get("policy")) == TYPE_DICTIONARY:
			_reconcile_types(rs["policy"], step.get("after_policy", {}))


## 契约 §2 create：config 至少 seed/clock_config/raw_registry/nation_id/w3_tables_v7/w4_tables_raw，
## initial_args 缺省 {}。缺字段/类型错返回 ok:false，不崩。
static func create(config: Dictionary) -> Dictionary:
	if typeof(config) != TYPE_DICTIONARY:
		return _fail("BAD_CONFIG", "config 必须为 Dictionary")
	for k in ["seed", "clock_config", "raw_registry", "nation_id", "w3_tables_v7", "w4_tables_raw"]:
		if not config.has(k):
			return _fail("MISSING_CONFIG", "缺少配置项: " + k)
	if typeof(config["seed"]) != TYPE_INT and typeof(config["seed"]) != TYPE_FLOAT:
		return _fail("BAD_CONFIG", "seed 必须为数值")
	if typeof(config["nation_id"]) != TYPE_STRING or str(config["nation_id"]) == "":
		return _fail("BAD_CONFIG", "nation_id 必须为非空字符串")
	for k in ["clock_config", "raw_registry", "w3_tables_v7", "w4_tables_raw"]:
		if typeof(config[k]) != TYPE_DICTIONARY:
			return _fail("BAD_CONFIG", k + " 必须为 Dictionary")
	var made: Dictionary = W4Session.create_w4(
		int(config["seed"]), config["clock_config"], config["raw_registry"],
		str(config["nation_id"]), config["w3_tables_v7"], config["w4_tables_raw"],
		config.get("initial_args", {}))
	if not made.get("ok", false):
		return _fail(str(made.get("code", "CREATE_FAILED")), str(made.get("message", made.get("error", ""))))
	var s: N1LiveSession = new()
	s._w4 = made["session"]
	s._config = _dup_config(config)
	s._receipts = []
	s._next_receipt_no = 0
	s._handlers = {}
	s._specs = []
	s._last_error = {"ok": true, "code": "OK", "message": ""}
	s._modules = {}
	s._restored = false
	s._pending_modules = {}
	return {"ok": true, "code": "OK", "message": "", "session": s}


## 契约 §2 from_snapshot：校验 session_schema_version/seed/nation_id 与 config 一致后重建 W4。
## 不改传入字典；坏档/缺字段/版本不匹配返回 ok:false 不抛错。
static func from_snapshot(data: Dictionary, config: Dictionary) -> Dictionary:
	if typeof(data) != TYPE_DICTIONARY:
		return _fail("BAD_SNAPSHOT", "data 必须为 Dictionary")
	if int(data.get("session_schema_version", -1)) != SESSION_SCHEMA_VERSION:
		return _fail("SNAPSHOT_VERSION_MISMATCH", "session_schema_version 必须为 1")
	if not config.has("seed") or int(config["seed"]) != int(data.get("seed", -999999)):
		return _fail("SNAPSHOT_SEED_MISMATCH", "seed 与 config 不一致")
	if not config.has("nation_id") or str(config["nation_id"]) != str(data.get("nation_id", "")):
		return _fail("SNAPSHOT_NATION_MISMATCH", "nation_id 与 config 不一致")
	if typeof(data.get("economy", null)) != TYPE_DICTIONARY:
		return _fail("BAD_SNAPSHOT", "economy 缺失或非字典")
	if typeof(data.get("receipts", null)) != TYPE_ARRAY:
		return _fail("BAD_SNAPSHOT", "receipts 缺失或非数组")
	var nrn_type: int = typeof(data.get("next_receipt_no", null))
	if nrn_type != TYPE_INT and nrn_type != TYPE_FLOAT:
		return _fail("BAD_SNAPSHOT", "next_receipt_no 缺失或非整数")
	# JSON 往返把整数变整值 float：先 intify，再按重演模板恢复真 float（policy 标量），保证 W4 哈希/重演比对通过。
	# 全程对 data 深拷贝后归一化，不改传入字典。
	var work: Dictionary = data.duplicate(true)
	var eco: Dictionary = _deep_intify(work["economy"])
	var tmpl: Dictionary = _replay_template(eco, config)
	if tmpl.is_empty():
		return _fail("SNAPSHOT_RESTORE_FAILED", "快照重演模板构建失败，无法归一化数值类型")
	_reconcile_types(eco, tmpl["snapshot"])
	var made: Dictionary = W4Session.from_snapshot_w4(
		eco, config["raw_registry"], str(config["nation_id"]),
		config["w3_tables_v7"], config["w4_tables_raw"])
	if not made.get("ok", false):
		return _fail(str(made.get("code", "SNAPSHOT_RESTORE_FAILED")), str(made.get("message", made.get("error", ""))))
	var s: N1LiveSession = new()
	s._w4 = made["session"]
	s._config = _dup_config(config)
	s._receipts = []
	var receipts_norm: Array = _deep_intify(work["receipts"])
	# receipts 里的 before/after/effect/result 同样被 JSON 往返 int 化；用重演得到的每个
	# 成功 w4_request 步骤的 before_policy/after_policy 模板恢复其中 policy 标量的 float。
	# 成功 handler 调用（ok 且非幂等重放）按顺序消耗一个 step；幂等重放按 request_id 复用原 step；
	# 被拒 receipt（before/after/effect/result 为空）不消耗 step。
	var steps: Array = tmpl["steps"]
	var step_idx: int = 0
	var rid_to_step: Dictionary = {}
	for r in receipts_norm:
		if typeof(r) != TYPE_DICTIONARY:
			continue
		var rd: Dictionary = r
		if not bool(rd.get("ok", false)):
			s._receipts.append(rd.duplicate(true))
			continue
		# M2 模块的新意图（官员/预算等）与 system receipt 不占 W4 税种 w4_request 的 policy 步骤。
		if not W4Session.W4_KINDS_V1.has(str(rd.get("kind", ""))):
			s._receipts.append(rd.duplicate(true))
			continue
		var step: Dictionary = {}
		if bool(rd.get("idempotent_replay", false)):
			step = rid_to_step.get(str(rd.get("request_id", "")), {})
		else:
			if step_idx < steps.size():
				step = steps[step_idx]
			rid_to_step[str(rd.get("request_id", ""))] = step
			step_idx += 1
		if not step.is_empty():
			_reconcile_receipt(rd, step)
		s._receipts.append(rd.duplicate(true))
	s._next_receipt_no = int(work["next_receipt_no"])
	s._handlers = {}
	s._specs = []
	s._last_error = {"ok": true, "code": "OK", "message": ""}
	s._modules = {}
	s._restored = true
	if typeof(work.get("modules")) == TYPE_DICTIONARY:
		s._pending_modules = _deep_intify((work["modules"] as Dictionary).duplicate(true))
	else:
		s._pending_modules = {}
	return {"ok": true, "code": "OK", "message": "", "session": s}


## ---- 时间推进（薄委托） ----

func run_day() -> Dictionary:
	var r: Dictionary = _w4.run_day()
	if not r.get("ok", false):
		_last_error = {"ok": false, "code": str(r.get("code", "RUN_DAY_FAILED")), "message": str(r.get("message", r.get("error", "")))}
		return r
	var merrs: Array = []
	for mname in _modules.keys():
		var m = _modules[mname]
		if typeof(m) == TYPE_OBJECT and m.has_method("on_day"):
			var mr = m.on_day(self)
			if typeof(mr) != TYPE_DICTIONARY or not bool((mr as Dictionary).get("ok", false)):
				var md: Dictionary = mr if typeof(mr) == TYPE_DICTIONARY else {}
				merrs.append({"module": str(mname), "code": str(md.get("code", "MODULE_DAY_FAILED")), "message": str(md.get("message", ""))})
	if merrs.size() > 0:
		var out: Dictionary = r.duplicate(true)
		out["module_errors"] = merrs
		return out
	return r


func run_days(count: int) -> Dictionary:
	if count < 0:
		_last_error = {"ok": false, "code": "W4_VALUE_OUT_OF_RANGE", "message": "run_days 天数不能为负", "error": "W4_VALUE_OUT_OF_RANGE：run_days 天数不能为负"}
		return {"ok": false, "days_run": 0, "clock": _w4.clock_snapshot(), "error": str(_last_error["error"])}
	var days_run: int = 0
	for i in range(count):
		var r: Dictionary = run_day()
		if not r.get("ok", false):
			_last_error = {"ok": false, "code": str(r.get("code", "RUN_DAYS_FAILED")), "message": str(r.get("message", r.get("error", "")))}
			return {"ok": false, "days_run": days_run, "clock": _w4.clock_snapshot(), "error": str(r.get("error", r.get("message", "")))}
		days_run += 1
	return {"ok": true, "days_run": days_run, "clock": _w4.clock_snapshot(), "error": ""}


func clock_snapshot() -> Dictionary:
	return _w4.clock_snapshot()


## ---- 快照 ----

func snapshot() -> Dictionary:
	var mods: Dictionary = {}
	for mname in _modules.keys():
		var m = _modules[mname]
		if typeof(m) == TYPE_OBJECT and m.has_method("snapshot_state"):
			mods[str(mname)] = (m.snapshot_state() as Dictionary).duplicate(true)
	return {
		"session_schema_version": SESSION_SCHEMA_VERSION,
		"seed": int(_config["seed"]),
		"nation_id": str(_config["nation_id"]),
		"economy": _w4.w4_snapshot(),
		"receipts": _receipts.duplicate(true),
		"next_receipt_no": _next_receipt_no,
		"modules": mods,
	}


## ---- receipts ----

func record_receipt(receipt: Dictionary) -> Dictionary:
	_next_receipt_no += 1
	var r: Dictionary = receipt.duplicate(true)
	r["receipt_id"] = "rcpt-%06d" % _next_receipt_no
	_receipts.append(r)
	while _receipts.size() > MAX_RECEIPTS:
		_receipts.pop_front()
	return r.duplicate(true)


func receipts_view() -> Array:
	var out: Array = []
	for r in _receipts:
		out.append((r as Dictionary).duplicate(true))
	return out


## 规则自动结算（官员贪墨/预算月结等）留痕：actor=system、request_id 空、ok=true。
func record_rule_receipt(kind: String, code: String, message: String, effect, before: Dictionary, after: Dictionary, result: Dictionary, source: String = "rule") -> Dictionary:
	var rc: Dictionary = {}
	rc["request_id"] = ""
	rc["actor"] = "system"
	rc["kind"] = kind
	rc["tick"] = _w4.clock_snapshot()
	rc["ok"] = true
	rc["status"] = "effective"
	rc["code"] = code
	rc["message"] = message
	if typeof(effect) == TYPE_DICTIONARY or typeof(effect) == TYPE_ARRAY:
		rc["effect"] = (effect as Variant).duplicate(true)
	elif effect == null:
		rc["effect"] = ""
	else:
		rc["effect"] = str(effect)
	rc["before"] = before.duplicate(true)
	rc["after"] = after.duplicate(true)
	rc["result"] = result.duplicate(true)
	rc["idempotent_replay"] = false
	rc["source"] = source
	rc["payload_digest"] = ""
	return record_receipt(rc)


## ---- 模块接入（M2：官员/预算；后续 S09/S10） ----

## 模块对象约定：
##  handlers() / intent_specs() / snapshot_state() / restore_state(state)->{ok,message}
##  on_day(session)->{ok,code?,message?} / read_model_fragment(sections)->Dictionary
## attach_module 在恢复路径上会把快照里的模块状态交给 module.restore_state（int 已归一化）。
func attach_module(module_name: String, module) -> Dictionary:
	if typeof(module_name) != TYPE_STRING or str(module_name) == "" or str(module_name).contains(":"):
		return {"ok": false, "code": "BAD_MODULE", "message": "模块名必须为非空字符串"}
	if typeof(module) != TYPE_OBJECT or not module.has_method("snapshot_state"):
		return {"ok": false, "code": "BAD_MODULE", "message": "模块必须提供 snapshot_state()"}
	if _modules.has(str(module_name)):
		return {"ok": false, "code": "MODULE_DUPLICATE", "message": "模块已接入: " + str(module_name)}
	if _restored:
		var st: Dictionary = {}
		if _pending_modules.has(str(module_name)) and typeof(_pending_modules[str(module_name)]) == TYPE_DICTIONARY:
			st = (_pending_modules[str(module_name)] as Dictionary).duplicate(true)
		if module.has_method("restore_state"):
			var rr = module.restore_state(st)
			if typeof(rr) != TYPE_DICTIONARY or not bool((rr as Dictionary).get("ok", false)):
				var rd: Dictionary = rr if typeof(rr) == TYPE_DICTIONARY else {}
				return {"ok": false, "code": str(rd.get("code", "MODULE_RESTORE_FAILED")), "message": str(rd.get("message", "模块状态恢复失败: " + str(module_name)))}
	_modules[str(module_name)] = module
	return {"ok": true, "code": "OK", "message": ""}


func has_module(module_name: String) -> bool:
	return _modules.has(str(module_name))


func module_names() -> Array:
	return _modules.keys()


## ---- handlers / specs 注册 ----

func attach_handlers(handlers: Dictionary, specs: Array) -> Dictionary:
	var attached: Array = []
	var skipped: Array = []
	for kind in handlers.keys():
		var k: String = str(kind)
		if _handlers.has(k):
			skipped.append(k)
			continue
		var cb: Callable = handlers[kind]
		if typeof(cb) != TYPE_CALLABLE or not cb.is_valid():
			skipped.append(k)
			continue
		_handlers[k] = cb
		attached.append(k)
	for sp in specs:
		if typeof(sp) != TYPE_DICTIONARY or not sp.has("kind"):
			continue
		var k: String = str(sp["kind"])
		if not _spec_has(k):
			_specs.append((sp as Dictionary).duplicate(true))
	return {"ok": true, "code": "OK", "message": "", "attached": attached, "skipped": skipped}


func _spec_has(kind: String) -> bool:
	for sp in _specs:
		if str(sp.get("kind", "")) == kind:
			return true
	return false


func intent_specs() -> Array:
	var out: Array = []
	for sp in _specs:
		out.append((sp as Dictionary).duplicate(true))
	return out


func intent_spec(kind) -> Dictionary:
	for sp in _specs:
		if str(sp.get("kind", "")) == str(kind):
			return (sp as Dictionary).duplicate(true)
	return {}


func allowed_intent_kinds(actor) -> Array:
	var out: Array = []
	for sp in _specs:
		if (sp["actor"] as Array).has(str(actor)):
			out.append(sp["kind"])
	return out


func has_handler(kind: String) -> bool:
	return _handlers.has(kind)


func handler_for(kind) -> Callable:
	return _handlers.get(str(kind), Callable())


## 调用 handler（Gateway 内部用）；无 handler/非 Callable 时返回 REJECTED_INTERNAL 形状。
func call_handler(kind: String, actor: String, payload: Dictionary, context: Dictionary) -> Dictionary:
	var h: Callable = _handlers.get(kind, Callable())
	if not h.is_valid():
		return {"ok": false, "code": "REJECTED_INTERNAL", "message": "无 handler: " + kind, "status": "rejected", "effect": "", "before": {}, "after": {}, "result": {}}
	return h.call(actor, payload, context)


## ---- 受限薄委托（执行 / 只读深拷贝出口，供 Gateway / W4-min / N1ReadModel） ----

func w4_request(kind, payload) -> Dictionary:
	return _w4.w4_request(kind, payload)


func w4_ext(module_name: String, kind: String, args: Dictionary) -> Dictionary:
	return _w4.w4_ext(module_name, kind, args)


func fiscal_view() -> Dictionary:
	return _w4.fiscal_view()


func w4_report_view() -> Dictionary:
	return _w4.w4_report_view()


func granary_read_view() -> Dictionary:
	return _w4.granary_read_view()


func last_error() -> Dictionary:
	return _last_error.duplicate(true)


## ---- 只读模型 ----

func read_model(sections: Array = []) -> Dictionary:
	var mods: Dictionary = {}
	for mname in _modules.keys():
		var m = _modules[mname]
		if typeof(m) == TYPE_OBJECT and m.has_method("read_model_fragment"):
			# 始终取模块全量片段：顶层 section 切片由 N1ReadModel.build 统一完成，
			# 这样 meta.rule_versions / available 在只取部分 section 时仍反映已接入模块。
			var frag = m.read_model_fragment([])
			if typeof(frag) == TYPE_DICTIONARY:
				mods[str(mname)] = (frag as Dictionary).duplicate(true)
	var view: Dictionary = {
		"meta": {"seed": int(_config["seed"]), "nation_id": str(_config["nation_id"])},
		"clock": _w4.clock_snapshot(),
		"fiscal": _w4.fiscal_view(),
		"w4_report": _w4.w4_report_view(),
		"granary": _w4.granary_read_view(),
		"receipts": receipts_view(),
		"modules": mods,
	}
	return N1ReadModel.build(view, sections)
