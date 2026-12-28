extends RefCounted
## W3-08 v1 独立克隆反事实 Runner（仅 v6）。
## 只通过公开 run_day/run_days/economy_request 与受控白名单干预推进；
## 原快照/控制克隆/实验克隆三者互不共享可写引用，失败不返回半份实验结论。

const EconomyLoader = preload("res://godot/scripts/economy/economy_loader.gd")
const EconomySession = preload("res://godot/scripts/economy/economy_session.gd")
const EconomyReportBuilder = preload("res://godot/scripts/economy/report_builder.gd")
const DataCatalog = preload("res://godot/scripts/core/data_catalog.gd")

const ALLOWED_PUBLIC_OPS := ["labor_allocate", "sow", "harvest", "set_fallow", "transfer_people", "hidden_attachment", "set_livestock"]

static func _sha256_text(text: String) -> String:
	var ctx: HashingContext = HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(text.to_utf8_buffer())
	return ctx.finish().hex_encode()

static func _hash_snapshot(snap: Dictionary) -> String:
	return _sha256_text(EconomyLoader.canonical_text(snap))

static func _fail(code: String, message: String, stage: String, step_index: int = -1, extra: Dictionary = {}) -> Dictionary:
	var out: Dictionary = {
		"ok": false,
		"code": code,
		"error": code + "：" + message,
		"message": message,
		"stage": stage,
		"original_unchanged": true,
	}
	if step_index >= 0:
		out["step_index"] = step_index
	for k in extra.keys():
		out[k] = extra[k]
	return out

static func _clone_clock(c: Dictionary) -> Dictionary:
	return {"year": int(c["year"]), "month": int(c["month"]), "day": int(c["day"])}

## 白名单干预规范化：支持
##   {"op":"economy_request","args":{...}}
##   {"op":"economy_request","txn":{...}}
##   {"op":"set_livestock","args":{...}}
##   {"kind":"sow", ...}（无 op 时按 kind）
## 只允许冻结 v6 公开旧事务与 set_livestock；禁止 store/earmark/withdraw/settle_month/stocktake 等写请求。
static func _normalize_intervention(spec: Variant) -> Dictionary:
	if typeof(spec) != TYPE_ARRAY:
		return {"ok": false, "message": "intervention_spec 必须为有序步骤数组", "step_index": -1}
	var arr: Array = spec as Array
	if arr.is_empty():
		return {"ok": false, "message": "intervention_spec 至少需要 1 个合法公开步骤（不提供空对照伪装反事实）", "step_index": -1}
	var out: Array = []
	for i in range(arr.size()):
		if typeof(arr[i]) != TYPE_DICTIONARY:
			return {"ok": false, "message": "干预步骤必须为字典", "step_index": i}
		var step: Dictionary = arr[i] as Dictionary
		var op_in: String = str(step.get("op", ""))
		var txn: Dictionary = {}
		if step.has("args") and typeof(step["args"]) == TYPE_DICTIONARY:
			txn = (step["args"] as Dictionary).duplicate(true)
		elif step.has("txn") and typeof(step["txn"]) == TYPE_DICTIONARY:
			txn = (step["txn"] as Dictionary).duplicate(true)
		elif step.has("request") and typeof(step["request"]) == TYPE_DICTIONARY:
			txn = (step["request"] as Dictionary).duplicate(true)
		else:
			txn = step.duplicate(true)
			txn.erase("op")
		if txn.has("op"):
			txn.erase("op")
		var kind_in: String = str(txn.get("kind", ""))
		var op: String = op_in
		if op == "":
			op = kind_in
		elif op == "economy_request":
			op = kind_in
		else:
			if kind_in == "":
				txn["kind"] = op
			elif kind_in != op:
				return {"ok": false, "message": "步骤 op=%s 与 args.kind=%s 不一致" % [op, kind_in], "step_index": i}
		if op == "":
			return {"ok": false, "message": "干预步骤缺少 op/kind", "step_index": i}
		if op == "economy_request":
			return {"ok": false, "message": "economy_request 包装必须携带 args/txn/request 中的具体 kind", "step_index": i}
		if kind_in != "" and kind_in != op:
			return {"ok": false, "message": "步骤 op=%s 与 kind=%s 不一致" % [op, kind_in], "step_index": i}
		if not ALLOWED_PUBLIC_OPS.has(op):
			return {"ok": false, "message": "干预 op=%s 不在 v6 合法公开白名单" % op, "step_index": i}
		txn["kind"] = op
		# 禁止控制字段/内部阶段伪装进入业务请求；公开请求本身仍由 economy_request 完整校验。
		for banned in ["control", "stage_control", "force", "skip_stage", "rng", "ledger", "state", "fact_id"]:
			if txn.has(banned):
				return {"ok": false, "message": "干预参数禁止携带内部字段：%s" % banned, "step_index": i}
		out.append({"op": op, "txn": txn})
	return {"ok": true, "steps": out}

static func _new_fact_ids(before_snap: Dictionary, after_snap: Dictionary) -> Array:
	var ids: Array = []
	var old_before: Array = ((before_snap.get("economy", {}) as Dictionary).get("ledger", []) as Array)
	var old_after: Array = ((after_snap.get("economy", {}) as Dictionary).get("ledger", []) as Array)
	if old_after.size() >= old_before.size():
		for i in range(old_before.size(), old_after.size()):
			var f: Dictionary = old_after[i] as Dictionary
			ids.append(int(f.get("fact_id", 0)))
	var ex_b: Dictionary = ((before_snap.get("w3_extra", {}) as Dictionary).get("v6", {}) as Dictionary)
	var ex_a: Dictionary = ((after_snap.get("w3_extra", {}) as Dictionary).get("v6", {}) as Dictionary)
	var v_before: Array = (ex_b.get("ledger", []) as Array)
	var v_after: Array = (ex_a.get("ledger", []) as Array)
	if v_after.size() >= v_before.size():
		for i in range(v_before.size(), v_after.size()):
			var f2: Dictionary = v_after[i] as Dictionary
			ids.append(int(f2.get("fact_id", 0)))
	return ids

static func run_v6(snapshot: Variant, tables_or_view: Variant, intervention_spec: Variant, horizon_days: Variant, report_scope: Variant) -> Dictionary:
	if typeof(snapshot) != TYPE_DICTIONARY:
		return _fail("E_SCENARIO_SCHEMA_UNSUPPORTED", "快照必须为字典", "validate_schema")
	var snap_in: Dictionary = snapshot as Dictionary
	if typeof(snap_in.get("w3_schema_version", null)) != TYPE_INT or int(snap_in.get("w3_schema_version", -1)) != 6:
		return _fail("E_SCENARIO_SCHEMA_UNSUPPORTED", "ScenarioRunner 仅接受 w3_schema_version==6 的规范 v6 快照", "validate_schema")
	if typeof(report_scope) != TYPE_DICTIONARY:
		return _fail("E_REPORT_SCOPE_INVALID", "report_scope 必须为字典", "validate_report_scope")
	if typeof(horizon_days) != TYPE_INT or int(horizon_days) < 1:
		return _fail("E_SCENARIO_INTERVENTION_REJECTED", "horizon_days 必须为 >=1 的整数", "validate_horizon")

	# 复制只读输入视图并独立核对完整 v6 表哈希；不保留调用方可变引用。
	var tv0: Dictionary = EconomyReportBuilder._get_tables_view(tables_or_view)
	if tv0.is_empty():
		return _fail("E_SCENARIO_REPLAY_REJECTED", "tables_or_view 必须为只读视图/tables+tables_hash 字典", "validate_tables_view")
	var tables: Dictionary = (tv0["tables"] as Dictionary).duplicate(true)
	var view_hash: String = str(tv0["tables_hash"])
	var calc_hash: String = _sha256_text(EconomyLoader.canonical_text(tables))
	if view_hash != calc_hash:
		return _fail("E_REPORT_TABLES_HASH_MISMATCH", "tables_or_view.tables_hash 与规范重算不一致", "validate_tables_hash", -1, {"field_path": "tables_or_view.tables_hash"})
	var ex0: Variant = snap_in.get("w3_extra", null)
	if typeof(ex0) != TYPE_DICTIONARY:
		return _fail("E_SCENARIO_SCHEMA_UNSUPPORTED", "v6 缺少 w3_extra", "validate_schema")
	var v6_box0: Variant = (ex0 as Dictionary).get("v6", null)
	if typeof(v6_box0) != TYPE_DICTIONARY:
		return _fail("E_SCENARIO_SCHEMA_UNSUPPORTED", "v6 缺少 w3_extra.v6 容器", "validate_schema")
	var v6_snap_hash_field: Variant = (v6_box0 as Dictionary).get("tables_hash", null)
	if typeof(v6_snap_hash_field) != TYPE_STRING or str(v6_snap_hash_field) != calc_hash:
		return _fail("E_REPORT_TABLES_HASH_MISMATCH", "w3_extra.v6.tables_hash 与完整集不一致", "validate_tables_hash", -1, {"field_path": "w3_extra.v6.tables_hash"})

	# 深冻结副本；原入参从不传入规则层，也不暴露可写引用。
	var orig: Dictionary = snap_in.duplicate(true)
	var h_original: String = _hash_snapshot(orig)
	var h_input_before: String = _hash_snapshot(snap_in)

	var raw_res: Dictionary = DataCatalog.load_state_registry()
	if typeof(raw_res) != TYPE_DICTIONARY or typeof(raw_res.get("data", null)) != TYPE_DICTIONARY:
		return _fail("E_SCENARIO_V6_REPLAY_UNAVAILABLE", "无法取得 W1 原始状态 registry，v6 重演不可用", "validate_original", -1, {"original_hash": h_original})
	var raw_registry: Dictionary = (raw_res["data"] as Dictionary).duplicate(true)

	var norm: Dictionary = _normalize_intervention(intervention_spec)
	if not bool(norm.get("ok", false)):
		return _fail("E_SCENARIO_INTERVENTION_REJECTED", str(norm.get("message", "干预步骤非法")), "validate_intervention", int(norm.get("step_index", -1)), {"original_hash": h_original})
	var norm_steps: Array = norm["steps"] as Array

	# 前置：使用冻结 v6 规则层 from_snapshot_v6 可信重演验证原快照，不通过则不运行任何步骤。
	var check_res: Dictionary = EconomySession.from_snapshot_v6(orig.duplicate(true), raw_registry.duplicate(true), tables.duplicate(true))
	if typeof(check_res) != TYPE_DICTIONARY or not bool(check_res.get("ok", false)):
		var check_code: String = str(check_res.get("code", "")) if typeof(check_res) == TYPE_DICTIONARY else ""
		var check_msg: String = str(check_res.get("error", "v6 可信重演失败")) if typeof(check_res) == TYPE_DICTIONARY else "v6 可信重演失败"
		return _fail("E_SCENARIO_REPLAY_REJECTED", "原快照未通过 from_snapshot_v6 可信重演：%s（%s）" % [check_msg, check_code], "validate_original", -1, {"original_hash": h_original, "detail_code": check_code})

	# 在运行前验证报表范围与 source；runner 报告 source 固定 scenario。
	var scope: Dictionary = (report_scope as Dictionary).duplicate(true)
	var pre_scope: Dictionary = _pre_report_scope(orig, scope)
	var pre_report_res: Dictionary = EconomyReportBuilder.build(orig.duplicate(true), tv0.duplicate(true), pre_scope.duplicate(true), "scenario")
	if not bool(pre_report_res.get("ok", false)):
		var pc: String = str(pre_report_res.get("code", "E_REPORT_RECONCILE_MISMATCH"))
		var pe: String = str(pre_report_res.get("error", pre_report_res.get("message", "报告范围/原快照校验失败")))
		return _fail(pc, "原快照报表预校验失败：%s" % pe, "validate_report_scope", -1, {"original_hash": h_original})
	var pre_report_text: String = EconomyReportBuilder.to_json(pre_report_res["report"] as Dictionary)

	# 控制/实验分别从同一可信快照经 from_snapshot_v6 建立独立克隆。
	var ctrl_res: Dictionary = EconomySession.from_snapshot_v6(orig.duplicate(true), raw_registry.duplicate(true), tables.duplicate(true))
	if not bool(ctrl_res.get("ok", false)):
		return _fail("E_SCENARIO_V6_REPLAY_UNAVAILABLE", "控制克隆 from_snapshot_v6 失败：%s" % str(ctrl_res.get("error", "")), "clone_control", -1, {"original_hash": h_original})
	var exp_res: Dictionary = EconomySession.from_snapshot_v6(orig.duplicate(true), raw_registry.duplicate(true), tables.duplicate(true))
	if not bool(exp_res.get("ok", false)):
		return _fail("E_SCENARIO_V6_REPLAY_UNAVAILABLE", "实验克隆 from_snapshot_v6 失败：%s" % str(exp_res.get("error", "")), "clone_experiment", -1, {"original_hash": h_original})
	var ctrl: RefCounted = ctrl_res["session"]
	var exp: RefCounted = exp_res["session"]
	var control_initial_hash: String = _hash_snapshot(ctrl.snapshot())
	var experiment_initial_hash: String = _hash_snapshot(exp.snapshot())

	# 按有序步骤在实验克隆上执行白名单公开请求。
	var steps_out: Array = []
	for i in range(norm_steps.size()):
		var ns: Dictionary = norm_steps[i] as Dictionary
		var txn: Dictionary = (ns["txn"] as Dictionary).duplicate(true)
		var before_clock: Dictionary = _clone_clock(exp.clock_snapshot())
		var before_snap: Dictionary = exp.snapshot()
		var rr: Dictionary = exp.economy_request(txn)
		if typeof(rr) != TYPE_DICTIONARY or not bool(rr.get("ok", false)):
			var rmsg: String = str(rr.get("message", rr.get("error", "规则拒绝"))) if typeof(rr) == TYPE_DICTIONARY else "规则拒绝"
			var rcode: String = str(rr.get("code", "")) if typeof(rr) == TYPE_DICTIONARY else ""
			return _fail("E_SCENARIO_INTERVENTION_REJECTED", "第 %d 步干预被规则拒绝：%s（%s）" % [i, rmsg, rcode], "apply_intervention", i, {
				"original_hash": h_original,
				"control_hash": control_initial_hash,
				"experiment_hash": _hash_snapshot(exp.snapshot()),
				"detail_code": rcode,
				"failed_op": str(ns["op"]),
			})
		var after_clock: Dictionary = _clone_clock(exp.clock_snapshot())
		var after_snap: Dictionary = exp.snapshot()
		steps_out.append({
			"step_index": i,
			"op": str(ns["op"]),
			"normalized_args": txn.duplicate(true),
			"before_clock": before_clock,
			"after_clock": after_clock,
			"result_ok": true,
			"fact_ids_added": _new_fact_ids(before_snap, after_snap),
		})

	# 控制/实验分别推进 horizon_days，只调用公开 run_days。
	var hz: int = int(horizon_days)
	var ctrl_run: Dictionary = ctrl.run_days(hz)
	if typeof(ctrl_run) != TYPE_DICTIONARY or not bool(ctrl_run.get("ok", false)):
		var cm: String = str(ctrl_run.get("message", ctrl_run.get("error", "控制克隆运行失败"))) if typeof(ctrl_run) == TYPE_DICTIONARY else "控制克隆运行失败"
		return _fail("E_SCENARIO_REPLAY_REJECTED", "控制克隆推进失败：%s" % cm, "run_control", -1, {"original_hash": h_original, "control_hash": _hash_snapshot(ctrl.snapshot())})
	var exp_run: Dictionary = exp.run_days(hz)
	if typeof(exp_run) != TYPE_DICTIONARY or not bool(exp_run.get("ok", false)):
		var em: String = str(exp_run.get("message", exp_run.get("error", "实验克隆运行失败"))) if typeof(exp_run) == TYPE_DICTIONARY else "实验克隆运行失败"
		return _fail("E_SCENARIO_REPLAY_REJECTED", "实验克隆推进失败：%s" % em, "run_horizon", -1, {"original_hash": h_original, "control_hash": _hash_snapshot(ctrl.snapshot()), "experiment_hash": _hash_snapshot(exp.snapshot())})

	var control_snap: Dictionary = ctrl.snapshot()
	var experiment_snap: Dictionary = exp.snapshot()
	var control_hash: String = _hash_snapshot(control_snap)
	var experiment_hash: String = _hash_snapshot(experiment_snap)
	var any_added: bool = false
	for st in steps_out:
		if ((st as Dictionary).get("fact_ids_added", []) as Array).size() > 0: any_added = true
	if control_hash == experiment_hash or not any_added:
		return _fail("E_SCENARIO_NO_EFFECT", "干预为空或无效果：控制/实验规范快照哈希相同，或全部步骤未新增任何事实；不得作为成功反事实返回", "check_effect", -1, {
			"original_hash": h_original,
			"control_hash": control_hash,
			"experiment_hash": experiment_hash,
		})

	# 结束报告只由 Builder 从各自快照生成，source 固定 scenario。
	var cr: Dictionary = EconomyReportBuilder.build(control_snap.duplicate(true), tv0.duplicate(true), scope.duplicate(true), "scenario")
	if not bool(cr.get("ok", false)):
		var crc: String = str(cr.get("code", "E_REPORT_RECONCILE_MISMATCH"))
		return _fail(crc, "控制克隆报告失败：%s" % str(cr.get("error", cr.get("message", ""))), "report_control", -1, {"original_hash": h_original, "control_hash": control_hash, "experiment_hash": experiment_hash})
	var er: Dictionary = EconomyReportBuilder.build(experiment_snap.duplicate(true), tv0.duplicate(true), scope.duplicate(true), "scenario")
	if not bool(er.get("ok", false)):
		var erc: String = str(er.get("code", "E_REPORT_RECONCILE_MISMATCH"))
		return _fail(erc, "实验克隆报告失败：%s" % str(er.get("error", er.get("message", ""))), "report_experiment", -1, {"original_hash": h_original, "control_hash": control_hash, "experiment_hash": experiment_hash})
	var control_report: Dictionary = cr["report"] as Dictionary
	var experiment_report: Dictionary = er["report"] as Dictionary
	if str(control_report.get("source", "")) != "scenario" or str(experiment_report.get("source", "")) != "scenario":
		return _fail("E_REPORT_SOURCE_INVALID", "ScenarioRunner 报告 source 必须为 scenario", "report_experiment", -1, {"original_hash": h_original, "control_hash": control_hash, "experiment_hash": experiment_hash})

	# 测试复审 P1-2：任何“新增账本事实”都不等于有反事实效果；最终两份 Builder 报告的所有语义章节
	# 去掉事实编号/历史管理流水（纯账本元数据）后必须至少有一节不同（diff_sections 非空）。
	# 去→回、加→减等净零往返即使历史账本哈希不同、事实编号变动也一律拒。
	var diff_sections: Array = []
	var csecs: Dictionary = control_report.get("sections", {}) as Dictionary
	var esecs: Dictionary = experiment_report.get("sections", {}) as Dictionary
	var sec_keys: Array = []
	for sk in csecs.keys(): sec_keys.append(str(sk))
	for sk in esecs.keys():
		if not sec_keys.has(str(sk)): sec_keys.append(str(sk))
	sec_keys.sort()
	for sk in sec_keys:
		if not csecs.has(sk) or not esecs.has(sk) or EconomyLoader.canonical_text(_semantic_view(csecs[sk])) != EconomyLoader.canonical_text(_semantic_view(esecs[sk])):
			diff_sections.append(str(sk))
	if diff_sections.is_empty():
		return _fail("E_SCENARIO_NO_EFFECT", "干预无报告语义效果：控制/实验全部章节一致（不得仅凭历史账本哈希不同视为有效反事实）", "check_effect", -1, {
			"original_hash": h_original,
			"control_hash": control_hash,
			"experiment_hash": experiment_hash,
		})

	# 后置不变量：原入参/原冻结副本哈希不变；原快照重报表与运行前逐字相同。
	if _hash_snapshot(snap_in) != h_input_before or _hash_snapshot(orig) != h_original or control_initial_hash != h_original or experiment_initial_hash != h_original:
		return _fail("E_SCENARIO_REPLAY_REJECTED", "反事实运行后原快照/原输入哈希发生变化", "postcondition", -1, {"original_hash": h_original, "control_hash": control_hash, "experiment_hash": experiment_hash})
	var post_report_res: Dictionary = EconomyReportBuilder.build(orig.duplicate(true), tv0.duplicate(true), pre_scope.duplicate(true), "scenario")
	if not bool(post_report_res.get("ok", false)) or EconomyReportBuilder.to_json(post_report_res["report"] as Dictionary) != pre_report_text:
		return _fail("E_SCENARIO_REPLAY_REJECTED", "运行后原快照报表与运行前不逐字一致", "postcondition", -1, {"original_hash": h_original, "control_hash": control_hash, "experiment_hash": experiment_hash})

	var exp_id_seed: Dictionary = {
		"original_hash": h_original,
		"control_hash": control_hash,
		"experiment_hash": experiment_hash,
		"horizon_days": hz,
		"steps": steps_out,
	}
	var experiment_id: String = "w3-exp-" + _sha256_text(EconomyLoader.canonical_text(exp_id_seed)).substr(0, 16)
	return {
		"ok": true,
		"experiment_id": experiment_id,
		"validation": "from_snapshot_v6",
		"original_hash": h_original,
		"control_hash": control_hash,
		"experiment_hash": experiment_hash,
		"horizon_days": hz,
		"steps": steps_out,
		"diff_sections": diff_sections,
		"control_report": control_report,
		"experiment_report": experiment_report,
	}

## Runner 原快照预校验/后置重报表的 scope 适配：W3-08 Builder v1 仅支持期末=当前月。
## 仅在原 scope 自身语法/区间合法时，将超出原快照当前月的 from/to 截到当前月；最终控制/实验报告仍使用调用方原 scope。
static func _pre_report_scope(orig: Dictionary, scope: Dictionary) -> Dictionary:
	var out: Dictionary = scope.duplicate(true)
	if not out.has("from_ym") or not out.has("to_ym"): return out
	var fo: int = EconomyReportBuilder._parse_ym(out.get("from_ym", null))
	var to: int = EconomyReportBuilder._parse_ym(out.get("to_ym", null))
	var ckr: Dictionary = EconomyReportBuilder._clock_ord(orig)
	if not bool(ckr.get("ok", false)): return out
	var cur: int = int(ckr["ord"])
	if fo != -2147483647 and to != -2147483647 and fo <= to:
		if to > cur:
			out["to_ym"] = EconomyReportBuilder._fmt_ym(cur)
		if fo > cur:
			out["from_ym"] = EconomyReportBuilder._fmt_ym(cur)
	return out

## 报告语义比较投影：剔除会随历史/重放编号漂移、但不代表期末结果差异的元数据。
## 仅比较 Builder 已产出的各章节；不改变 Builder 报告本身（控制/实验报告仍保留原始 fact_id 等审计信息）。
## 去掉的只是章节内的事实主键/引用编号与“阶段B调整流水”列表；所有余额、批次、人口、膳食、六畜、
## 缺口与产出等结果字段都保留。净零往返即便多写了两条历史调整事实，也不会被误判为有效反事实。
static func _semantic_view(v: Variant) -> Variant:
	match typeof(v):
		TYPE_DICTIONARY:
			var out: Dictionary = {}
			for k in (v as Dictionary).keys():
				var ks: String = str(k)
				if ks == "fact_id" or ks.ends_with("_fact_id") or ks.ends_with("_fact_ids") or ks == "livestock_adjust_events":
					continue
				out[k] = _semantic_view(v[k])
			return out
		TYPE_ARRAY:
			var arr: Array = []
			for item in (v as Array):
				arr.append(_semantic_view(item))
			return arr
		_:
			return v
