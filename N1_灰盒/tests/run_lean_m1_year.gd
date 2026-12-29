extends SceneTree
## N1 收口 M1 / S04：离线规则脑跑完一个真实年（360 日），打印年度摘要与时间线并退出。
## 用法：
##   & $godot --headless --path <N1_灰盒> --script res://tests/run_lean_m1_year.gd
##   & $godot --headless --path <N1_灰盒> --script res://tests/run_lean_m1_year.gd -- --seed=7 --timeline=8 --json-out=<abs path>
## 参数（命令行 `-- --key=value` 优先，环境变量回退）：
##   --seed=N        种子，默认 42；环境变量 N1_YEAR_SEED
##   --timeline=N    时间线打印条数，默认 12（limit<=0 打印全部）；环境变量 N1_YEAR_TIMELINE
##   --json-out=PATH 把年末摘要 JSON 写到 PATH（绝对路径；不写仓库内默认文件）；环境变量 N1_YEAR_JSON_OUT
## 无真实 LLM / 网络 / 随机数依赖；所有数字来自真实规则层与回执。

const Factory = preload("res://godot/scripts/readmodel/n1_session_factory.gd")
const OfflineBrain = preload("res://godot/scripts/ai/n1_offline_brain.gd")
const YearSummary = preload("res://godot/scripts/ai/n1_year_summary.gd")

const DEFAULT_SEED := 42
const YEAR_DAYS := 360
const TIMELINE_MAX_PRINT_CHARS := 220


func _init() -> void:
	var opts: Dictionary = _parse_opts()
	var seed: int = int(opts["seed"])
	var timeline_limit: int = int(opts["timeline"])
	var json_out: String = str(opts["json_out"])
	var built: Dictionary = Factory.build_wired_default(seed)
	if not bool(built.get("ok", false)):
		print("LEAN_M1_YEAR RESULT ok=false seed=%d code=%s message=%s" % [seed, str(built.get("code", "")), str(built.get("message", ""))])
		quit(1)
		return
	var session: Object = built["session"]
	var gateway: Object = built["gateway"]
	var brain: RefCounted = OfflineBrain.new()
	var start_state: Dictionary = YearSummary.key_state(session)
	var start_clock: Dictionary = start_state.get("clock", {})
	var submitted_total: int = 0
	var decision_days: int = 0
	for i in range(YEAR_DAYS):
		var step: Dictionary = brain.on_day(session, gateway)
		if bool(step.get("decision", false)):
			decision_days += 1
		submitted_total += (step.get("submitted", []) as Array).size()
		session.run_day()
	var summary: Dictionary = YearSummary.build_year_summary(session, start_state, {"year": int(start_clock.get("year", 0))})
	var timeline_all: Dictionary = YearSummary.timeline_view(session, 0)

	print("LEAN_M1_YEAR seed=%d nation=%s days_expected=%d days_run=%d brain_submitted=%d decision_days=%d" % [
		seed, str(built.get("nation_id", "")), YEAR_DAYS, int(summary.get("days_run", -1)), submitted_total, decision_days,
	])
	var sc: Dictionary = start_state.get("clock", {})
	var ec: Dictionary = summary.get("ending_state", {}).get("clock", {})
	print("  clock: start=%d-%02d-%02d elapsed=%d -> end=%d-%02d-%02d elapsed=%d finished=%s" % [
		int(sc.get("year", 0)), int(sc.get("month", 0)), int(sc.get("day", 0)), int(sc.get("days_elapsed", 0)),
		int(ec.get("year", 0)), int(ec.get("month", 0)), int(ec.get("day", 0)), int(ec.get("days_elapsed", 0)),
		str(bool(ec.get("finished", false))),
	])
	var es: Dictionary = summary.get("ending_state", {})
	var policy: Dictionary = es.get("policy", {})
	var dist: Dictionary = es.get("distress", {})
	var gran: Dictionary = es.get("granary", {})
	print("  ending_state: treasury_cash_qian=%d private_cash_qian_total=%d treasury_grain_he=%d granary_total_stock=%d granary_total_capacity=%d tax_arrears_total=%d cash_fee_sink_qian=%d" % [
		int(es.get("treasury_cash_qian", 0)), int(es.get("private_cash_qian_total", 0)), int(es.get("treasury_grain_he", 0)),
		int(gran.get("total_stock", 0)), int(gran.get("total_capacity", 0)), int(es.get("tax_arrears_total", 0)), int(es.get("cash_fee_sink_qian", 0)),
	])
	print("  policy: poll_per_adult_qian=%s household_qian=%s land_rent_bp=%s | distress: active=%s streak=%d last_ratio_bp=%d corvee_bp=%d private_vitality_bp=%d" % [
		str(policy.get("poll_per_adult_qian", "")), str(policy.get("household_qian", "")), str(policy.get("land_rent_bp", "")),
		str(dist.get("active", false)), int(dist.get("streak", 0)), int(dist.get("last_ratio_bp", 0)), int(dist.get("corvee_bp", 0)), int(dist.get("private_vitality_bp", 0)),
	])
	print("  intents: submitted=%d first_submissions=%d accepted=%d rejected=%d idempotent_replays=%d" % [
		int(summary.get("intents_submitted", 0)), int(summary.get("first_submissions", 0)),
		int(summary.get("accepted_intents", 0)), int(summary.get("rejected_intents", 0)), int(summary.get("idempotent_replays", 0)),
	])
	var by_kind: Dictionary = summary.get("receipts", {}).get("by_kind", {})
	for k in (by_kind.keys() as Array):
		var bk: Dictionary = by_kind[k]
		print("  kind %s: first=%d accepted=%d rejected=%d replays=%d receipts=%s" % [
			str(k), int(bk.get("first_submissions", 0)), int(bk.get("accepted", 0)), int(bk.get("rejected", 0)), int(bk.get("replays", 0)), JSON.stringify(bk.get("receipt_ids", [])),
		])
	for rj in (summary.get("rejected_receipts", []) as Array):
		var rjd: Dictionary = rj
		print("  REJECTED %s %s kind=%s code=%s msg=%s" % [
			str(rjd.get("receipt_id", "")), str(rjd.get("date", "")), str(rjd.get("kind", "")), str(rjd.get("code", "")), str(rjd.get("message", "")),
		])
	var changes: Array = summary.get("key_changes", [])
	print("  key_changes (%d):" % changes.size())
	for c in changes:
		var cd: Dictionary = c
		print("    - %s [%s]: %s -> %s (delta=%s, %s)" % [
			str(cd.get("key", "")), str(cd.get("label", "")), str(cd.get("from", "")), str(cd.get("to", "")), str(cd.get("delta", "")), str(cd.get("direction", "")),
		])
	var causes: Array = summary.get("causes", [])
	print("  causes (%d):" % causes.size())
	for cs in causes:
		var csd: Dictionary = cs
		var fz: Dictionary = csd.get("fiscal_ledger", {})
		var w3: Dictionary = csd.get("w3_core_ledger", {})
		print("    - %s family=%s ref_type=%s reason_field=%s receipts=%s fiscal=%s(seq %s..%s) w3=%s(fact %s..%s)" % [
			str(csd.get("key", "")), str(csd.get("family", "")), str(csd.get("ref_type", "")), str(csd.get("reason_field", "")),
			JSON.stringify(csd.get("receipt_ids", [])),
			JSON.stringify(fz.get("kinds", {})), str(fz.get("seq_first", null)), str(fz.get("seq_last", null)),
			JSON.stringify(w3.get("kinds", {})), str(w3.get("fact_id_first", null)), str(w3.get("fact_id_last", null)),
		])
	# 打印策略：全部回执事件（intent，<=4 条）+ 最近 N 条系统账本事件（--timeline=N，N<=0 打印全部）。
	# 完整时间线始终由 YearSummary.timeline_view(session, limit) 提供，截断策略见 S04_report。
	print("  timeline: total=%d receipt_events=%d system_events=%d | printing all receipt events + last %d system events" % [
		int(timeline_all.get("total", 0)), int(timeline_all.get("receipt_events", 0)), int(timeline_all.get("system_events", 0)), timeline_limit,
	])
	var sys_events: Array = []
	for ev in (timeline_all.get("items", []) as Array):
		var evd: Dictionary = ev
		if str(evd.get("source", "")) == "gateway_receipt":
			print("    " + _ev_line(evd))
		elif str(evd.get("source", "")) == "rule_ledger":
			sys_events.append(evd)
	var sys_start: int = 0
	if timeline_limit > 0 and sys_events.size() > timeline_limit:
		sys_start = sys_events.size() - timeline_limit
	for i in range(sys_start, sys_events.size()):
		print("    " + _ev_line(sys_events[i]))
	if json_out != "":
		var f: FileAccess = FileAccess.open(json_out, FileAccess.WRITE)
		if f == null:
			print("LEAN_M1_YEAR WARN json-out 写入失败: ", json_out)
		else:
			f.store_string(JSON.stringify(summary, "  ", true))
			f.close()
			print("  json-out: ", json_out)
	print("LEAN_M1_YEAR RESULT ok=true seed=%d days_run=%d accepted=%d rejected=%d" % [
		seed, int(summary.get("days_run", 0)), int(summary.get("accepted_intents", 0)), int(summary.get("rejected_intents", 0)),
	])
	quit(0)


func _parse_opts() -> Dictionary:
	var out: Dictionary = {
		"seed": _env_int("N1_YEAR_SEED", DEFAULT_SEED),
		"timeline": _env_int("N1_YEAR_TIMELINE", 12),
		"json_out": OS.get_environment("N1_YEAR_JSON_OUT"),
	}
	for arg in OS.get_cmdline_user_args():
		var a: String = str(arg)
		if a.begins_with("--seed="):
			out["seed"] = int(a.substr(7))
		elif a.begins_with("--timeline="):
			out["timeline"] = int(a.substr(11))
		elif a.begins_with("--json-out="):
			out["json_out"] = a.substr(11)
	return out


func _env_int(name: String, fallback: int) -> int:
	var v: String = OS.get_environment(name)
	if v == "":
		return fallback
	if not v.is_valid_int():
		return fallback
	return int(v)


func _ev_line(evd: Dictionary) -> String:
	var line: String = "#%d %s" % [int(evd.get("seq", 0)), str(evd.get("summary", ""))]
	if line.length() > TIMELINE_MAX_PRINT_CHARS:
		line = line.substr(0, TIMELINE_MAX_PRINT_CHARS) + "…"
	return line
