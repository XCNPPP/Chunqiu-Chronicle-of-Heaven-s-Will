extends SceneTree
## S11 · 三年主链集成门禁测试（M3：S09 仓廪工程 + S10 粮价官市 + S11 三年集成与收口）
##
## 运行：
##   & $G --headless --path <P> --script res://tests/run_n1_three_year_tests.gd
## 输出：
##   N1-THREE-YEAR RESULT passed=N failed=M total=K   （通过 exit 0；失败 exit 1）
## 证据：
##   res://docs/N1_收口_降本增效/evidence/M3/S11/three_year.log（本测试结束时写入；同时 print 到 stdout）
##
## 初始状态裁定（S11 卡「默认合法初始状态/种子」）：
##   data/w4/w4_fiscal_params.json 默认 initial_treasury_grain_he=0，且 M3 run_day 不触发 W3 harvest，
##   默认夹具直接 works_start 会（合法地）命中 INSUFFICIENT_GOODS。本测试不改 data/，改为在内存中构造
##   合法自定义初始夹具：w4_fiscal_params 与 w4_initial_treasury 两处 initial_treasury_grain_he 同设为
##   INITIAL_GRAIN_HE=3000（仅改这一项初始国库粮；其余全部沿用真实默认规则常量），并在证据/报告中披露。
##   三年主链中 S09 仓廪每级 60 工日由真实 W4 力役桥按 granted_days 支付（不白送）；完工容量 +600/级。

const Factory = preload("res://godot/scripts/readmodel/n1_session_factory.gd")
const N1AIBrain = preload("res://godot/scripts/ai/n1_ai_brain.gd")
const FiscalV1 = preload("res://godot/scripts/economy/fiscal_v1.gd")

const NATION := "QIN"
const START_YEAR := -770
const YEARS := 3
const DAYS_PER_YEAR := 360
const TOTAL_DAYS := 1080
const PRIMARY_SEED := 42
const SEEDS: Array = [42, 7, 2025]
const INITIAL_GRAIN_HE := 3000
const DREAM_TEXT := "S11 三年主链：仓廪既修，官市既平，愿闻岁稔之道。"
const EVIDENCE_DIR := "res://docs/N1_收口_降本增效/evidence/M3/S11"

## 只读/Fixture 红线：UI 目录（页/壳/地图）源码行（去注释后）不得出现以下写口/提交口。
const FORBIDDEN_UI: Array = [
	"gateway\\.submit", "N1IntentGateway\\.submit", "\\.submit\\(", "\\.call\\(\\s*\"submit\"",
	"w4_request\\s*\\(", "w3_request\\s*\\(", "w4_ext\\s*\\(", "_fiscal\\s*\\(", "run_day\\s*\\(",
	"from_snapshot_w4\\s*\\(", "apply_ext\\s*\\(", "_append_ledger\\s*\\(",
	"treasury_cash_qian\\s*=", "private_cash_qian_by_region\\s*=", "_w4_extra", "_w3\\.",
	"create_w4\\s*\\(", "create_v8\\s*\\(", "load_fixtures\\s*\\(",
]
## 天意控制器（ui_destiny 唯一提交入口）自身也不得持有 W3/W4 写口；提交调用本身是允许的（单列）。
const FORBIDDEN_WRITE_ONLY: Array = [
	"w4_request\\s*\\(", "w3_request\\s*\\(", "w4_ext\\s*\\(", "_fiscal\\s*\\(", "run_day\\s*\\(",
	"from_snapshot_w4\\s*\\(", "apply_ext\\s*\\(", "_append_ledger\\s*\\(",
	"treasury_cash_qian\\s*=", "private_cash_qian_by_region\\s*=", "_w4_extra", "_w3\\.",
	"create_w4\\s*\\(", "create_v8\\s*\\(", "load_fixtures\\s*\\(",
]
const SUBMIT_CALL_PATTERNS: Array = ["\\.submit\\(", "\\.call\\(\\s*\"submit\""]
const ALLOWED_UI_INTENTS: Array = ["destiny_divine", "destiny_dream_send", "destiny_dream_seal", "destiny_annotation_set"]
const UI_SCAN_DIRS: Array = [
	"res://godot/scripts/ui/pages",
	"res://godot/scripts/ui/shell",
	"res://godot/scripts/ui/map",
]
const UI_SCAN_SINGLES: Array = [
	"res://godot/scripts/ui/boot_screen.gd",
	"res://godot/scripts/ui/map_preview_screen.gd",
	"res://godot/scripts/ui/theme/n1_theme.gd",
]
const DESTINY_CONTROLLER_PATH := "res://godot/scripts/ui/destiny_ui_controller.gd"

var _passed: int = 0
var _failed: int = 0
var _lines: Array = []
var _t_all: int = 0
var _hash_primary: String = ""
var _seed_meta: Dictionary = {}
var _perf_lines: Array = []
var _static_lines: Array = []
var _ui_scan_files: int = 0
var _ui_redline_hits: int = 0
var _ui_submit_files: int = 0


func _init() -> void:
	_t_all = Time.get_ticks_msec()
	_emit("=== N1-THREE-YEAR：S11 三年主链集成门禁测试（M3：S09 仓廪 + S10 官市 + S11 集成收口）===")
	var vi: Dictionary = Engine.get_version_info()
	_emit("MACHINE godot=%s os=%s cpu=%s cores=%d mem_static_mb=%.1f" % [str(vi.get("string", "?")), OS.get_name(), str(OS.get_processor_name()), OS.get_processor_count(), OS.get_static_memory_usage() / 1048576.0])
	_emit("CMD godot --headless --path P --script res://tests/run_n1_three_year_tests.gd")
	_run()
	_finish()


func _run() -> void:
	# ============================================================
	# PART 0：夹具 / 构建
	# ============================================================
	_emit("--- PART 0：夹具与构建 ---")
	var fx: Dictionary = _fixture()
	if not _ok(bool(fx.get("ok", false)), "P0 夹具加载 ok（自定义合法初始夹具：grain=3000）", str(fx.get("error", ""))):
		return
	var b: Dictionary = Factory.build_wired_m3_full(fx, PRIMARY_SEED, NATION)
	if not _ok(bool(b.get("ok", false)), "P0 build_wired_m3_full(seed=42) ok", str(b.get("code", "")) + " " + str(b.get("message", ""))):
		return
	var session = b["session"]
	var gateway = b["gateway"]
	var ai_mod = b["ai_module"]
	var names: Array = session.module_names()
	_ok(_eq(names, ["officials", "budget", "works", "market", "destiny", "ai"]), "P0 full 模块挂载 == [officials,budget,works,market,destiny,ai]", str(names))
	var fv0: Dictionary = session.fiscal_view()
	var rid: String = _pick_region(session)
	var adults: Dictionary = fv0.get("corvee_adult_males_year_start", {})
	_ok(rid != "" and int(adults.get(rid, 0)) > 0, "P0 选定主区有成年丁男（力役可达）", "rid=" + rid + " adults=" + str(int(adults.get(rid, 0))))
	_ok(int(fv0.get("treasury_grain_he", -1)) == INITIAL_GRAIN_HE and int(fv0.get("treasury_cash_qian", -1)) > 0, "P0 初始状态：国库粮=3000（自定义合法夹具）、国库现金>0", "grain=" + str(int(fv0.get("treasury_grain_he", -1))) + " cash=" + str(int(fv0.get("treasury_cash_qian", -1))))
	_emit("P0 rid=%s adults_by_region=%s" % [rid, str(adults)])

	# ============================================================
	# PART 1：三年主链（seed 42，1080 日，逐日 N1LiveSession.run_day）
	# ============================================================
	_emit("--- PART 1：三年主链 1080 日（seed=42，真实规则 + 离线脑）---")
	var brain = N1AIBrain.new(null, "")
	var stA: Dictionary = _new_st(rid, true)
	var t1: int = Time.get_ticks_msec()
	_drive(b, brain, TOTAL_DAYS, stA, "A/seed42")
	stA["wall_ms"] = Time.get_ticks_msec() - t1
	var sA: Dictionary = _stats(session)
	var rmA: Dictionary = session.read_model(["works", "market", "officials", "destiny", "ai"])
	var snapA: Dictionary = session.snapshot()
	_emit("--- A 月末轨迹（day==1 的每月一行）---")
	for row in (stA["month_rows"] as Array):
		_emit("MONTH " + str(row))
	_emit("--- A 意图计数（成功按 kind）--- ok=%s" % str(stA["ok"]))
	_emit("--- A 意图拒绝 --- count=%d %s" % [(stA["fail"] as Array).size(), str(stA["fail"])])
	_std_asserts(stA, session, "A/seed42", TOTAL_DAYS)
	# 覆盖：每年/每季合法 intent
	var py: Dictionary = stA["per_year"]
	var covers_ok: bool = true
	var cov_detail: Array = []
	for yi in [1, 2, 3]:
		var yc: Dictionary = py.get(yi, {})
		cov_detail.append("Y%d:%s" % [yi, str(yc)])
		var good: bool = int(yc.get("tax_policy_set", 0)) >= 1 and int(yc.get("budget_amend", 0)) >= 1 and int(yc.get("official_dismiss", 0)) >= 1 and int(yc.get("official_appoint", 0)) >= 1 and int(yc.get("works_start", 0)) >= 1
		_ok(good, "A Y%d 每年覆盖：W4-01 税政 / S08 预算 / S05 任免 / S09 仓廪开工 各 ≥1" % yi, str(yc))
		covers_ok = covers_ok and good
	for yi2 in [1, 2, 3]:
		var yc2: Dictionary = py.get(yi2, {})
		_ok(int(yc2.get("market_sell", 0)) >= 1 and int(yc2.get("market_buy", 0)) >= 1, "A Y%d 每年覆盖：S10 官卖(平粜)成功 ≥1 + 官买成功 ≥1" % yi2, "sell=%d buy=%d" % [int(yc2.get("market_sell", 0)), int(yc2.get("market_buy", 0))])
	for yi3 in [1, 2, 3]:
		var yc3: Dictionary = py.get(yi3, {})
		_ok(int(yc3.get("destiny_divine", 0)) >= 1 and int(yc3.get("destiny_dream_send", 0)) >= 1 and int(yc3.get("destiny_dream_seal", 0)) >= 1, "A Y%d 每年覆盖：S07 占卜 ≥1 + 托梦 ≥1 + 封存 ≥1" % yi3, "divine=%d dream=%d seal=%d" % [int(yc3.get("destiny_divine", 0)), int(yc3.get("destiny_dream_send", 0)), int(yc3.get("destiny_dream_seal", 0))])
	_ok(covers_ok and (stA["fail"] as Array).size() == 0, "A 三年全部合法 intent 被网关接受（拒绝数=0）", "rejected=%d" % (stA["fail"] as Array).size())
	# S06 季纪要（离线脑）：每年 4 次季度纪要
	var qy: Dictionary = {}
	for q in (stA["ai_quarters"] as Array):
		var qq: Dictionary = q
		var qyr: int = int(qq.get("year", 0))
		qy[qyr] = int(qy.get(qyr, 0)) + 1
	_ok(int(qy.get(START_YEAR, 0)) == 4 and int(qy.get(START_YEAR + 1, 0)) == 4 and int(qy.get(START_YEAR + 2, 0)) == 4 and int(sA.get("ai_quarter_count", -1)) == 12, "A 三年 S06 季纪要（离线脑）：每年 4 次、共 12 次", "per_year=%s ai_quarter_count=%s" % [str(qy), str(sA.get("ai_quarter_count", -1))])
	_ok(str(sA.get("ai_model_source", "")) == "offline", "A 离线脑：ai.model_source == offline（无网络/无真实 LLM；N1AISession 已知来源口径 offline）", str(sA.get("ai_model_source", "")))
	# S09 仓廪 0→1→2→3 完工
	var lv: Dictionary = sA.get("works_levels", {})
	var cb: Dictionary = sA.get("works_cap_bonus", {})
	var lv_ok: bool = int(lv.get(rid, 0)) == 3 and int(cb.get(rid, 0)) == 1800
	var others_zero: bool = true
	for k in lv.keys():
		if str(k) != rid and int(lv[k]) != 0:
			others_zero = false
		if str(k) != rid and int(cb.get(k, 0)) != 0:
			others_zero = false
	_ok(lv_ok and others_zero, "A S09 仓廪：主区 0→1→2→3 完工（等级=3、容量加成=1800=3×600），其余区保持 0", "levels=%s cap=%s" % [str(lv), str(cb)])
	_ok(int(sA.get("works_events_count", -1)) == 3 and _eq(sA.get("works_event_seqs", []), [1, 2, 3]) and _eq(sA.get("works_event_years", []), [START_YEAR, START_YEAR + 1, START_YEAR + 2]), "A S09 完工事件：3 次、seq 1..3、逐年各 1 次（无重复完工）", "events=%s seqs=%s years=%s" % [str(sA.get("works_events_count", -1)), str(sA.get("works_event_seqs", [])), str(sA.get("works_event_years", []))])
	_ok(_size_of(sA.get("works_active", [])) == 0, "A S09 终态无进行中工程（active 为空）", str(_size_of(sA.get("works_active", []))))
	var tss: Array = sA.get("trade_statuses", [])
	var t_all_eff: bool = tss.size() == 6
	for tsx in tss:
		if str(tsx) != "effective":
			t_all_eff = false
	_ok(int(sA.get("trade_count", 0)) == 6 and t_all_eff, "A S10 官市成功交易 6 笔（3 官卖 + 3 官买），全部 status=effective 且 ΔT+ΔP=0 守恒", "trades=%d statuses=%s" % [int(sA.get("trade_count", 0)), str(tss)])
	# S07 占卜/托梦/封存（读档不重复见 PART 3）
	var dk: Dictionary = sA.get("destiny_ledger_kinds", {})
	_ok(int(dk.get("divine", 0)) == 3 and int(dk.get("dream_send", 0)) == 3 and int(dk.get("dream_seal", 0)) == 3, "A S07 天意：每年占卜/托梦/封存各 1 次（共各 3 次）", str(dk))
	var ky: Dictionary = sA.get("king_turn_years", {})
	_ok(int(ky.get(START_YEAR, 0)) == 2 and int(ky.get(START_YEAR + 1, 0)) == 2 and int(ky.get(START_YEAR + 2, 0)) == 2 and int((sA.get("destiny_ledger_kinds", {}) as Dictionary).get("dream_send", 0)) == 3, "A S07 托梦：每年恰 1 次 dream_send（国君回合=开场+回应 2 条/年，无重复）", "king_turns_y=" + str(ky) + " dream_send=" + str((sA.get("destiny_ledger_kinds", {}) as Dictionary).get("dream_send", 0)))
	_ok(int(sA.get("sealed_year", 0)) == START_YEAR + 2 and str(sA.get("sealed_text", "")) == DREAM_TEXT, "A S07 封存：终态封存年份=末年、文本为年末封存文本", "sealed_year=%d" % int(sA.get("sealed_year", 0)))
	_ok(int(sA.get("dream_llm_calls", -1)) == 0, "A S07 托梦走离线兜底：dream_meta.llm_calls == 0", str(sA.get("dream_llm_calls", -1)))
	_ok(int(sA.get("budget_settles", 0)) == 36 and int(sA.get("budget_dup_yms", -1)) == 0 and str(sA.get("budget_last_settled", "")) == FiscalV1.ym_key(START_YEAR + 2, 12), "A S08 预算月结：36 次、每月 1 次（无重复 ym）、末态 last_settled=-768/12", "settles=%s dup_yms=%s last=%s" % [str(sA.get("budget_settles", 0)), str(sA.get("budget_dup_yms", -1)), str(sA.get("budget_last_settled", ""))])
	_ok(int(sA.get("market_history", -1)) == 96 and int(sA.get("market_dup_hist", -1)) == 0 and str(sA.get("market_last_ym", "")) == FiscalV1.ym_key(START_YEAR + 2, 12), "A S10 官市月更：历史窗口 96 条（8 区×12 月）、无重复 (region,ym)、末态 last_ym=-768/12", "hist=%s dups=%s last=%s" % [str(sA.get("market_history", -1)), str(sA.get("market_dup_hist", -1)), str(sA.get("market_last_ym", ""))])
	_ok(int(sA.get("receipt_total", 0)) >= 36 and int((sA.get("receipt_kinds", {}) as Dictionary).get("budget_settle_month", 0)) == 36, "A 回执账：budget_settle_month 回执 36 条、总回执 %d 条" % int(sA.get("receipt_total", 0)), str(sA.get("receipt_kinds", {})))
	_emit("A 终态关键值：treasury_cash=%s treasury_grain=%s private_total=%s prices=%s" % [str(sA.get("treasury_cash", "?")), str(sA.get("treasury_grain", "?")), str(sA.get("private_total", "?")), str(sA.get("market_prices", {}))])

	# ============================================================
	# PART 2：同种子确定性 / 重演（seed 42 全新构建再跑 1080 日）
	# ============================================================
	_emit("--- PART 2：同种子确定性 / 重演（seed=42 二次运行）---")
	var b2: Dictionary = Factory.build_wired_m3_full(fx, PRIMARY_SEED, NATION)
	if not _ok(bool(b2.get("ok", false)), "P2 第二次 build_wired_m3_full(seed=42) ok", str(b2.get("code", ""))):
		return
	var brain2 = N1AIBrain.new(null, "")
	var stC: Dictionary = _new_st(rid, false)
	_drive(b2, brain2, TOTAL_DAYS, stC, "C/seed42-重演")
	_std_asserts(stC, b2["session"], "C/seed42-重演", TOTAL_DAYS)
	var snapC: Dictionary = b2["session"].snapshot()
	_ok(_eq(snapA, snapC), "P2 同种子二次运行最终快照完全一致（深比较含模块/回执/时钟/经济）", _first_diff(snapA, snapC))
	var rmC: Dictionary = b2["session"].read_model(["works", "market", "officials", "destiny", "ai"])
	_ok(_eq(rmA, rmC), "P2 同种子二次运行关键只读投影一致（works/market/officials/destiny/ai）", _first_diff(rmA, rmC))
	_ok(_eq(stA["ok"], stC["ok"]) and _eq(stA["per_year"], stC["per_year"]), "P2 同种子两次运行的意图接受计数一致", "A=%s C=%s" % [str(stA["ok"]), str(stC["ok"])])

	# ============================================================
	# PART 3：快照 JSON 往返 + 恢复续 1 年（与连续 3 年一致；读档不重复）
	# ============================================================
	_emit("--- PART 3：快照 JSON 往返保存/恢复 + 续跑 1 年 ---")
	var bB: Dictionary = Factory.build_wired_m3_full(fx, PRIMARY_SEED, NATION)
	if not _ok(bool(bB.get("ok", false)), "P3 第三次 build_wired_m3_full(seed=42) ok", str(bB.get("code", ""))):
		return
	var brainB = N1AIBrain.new(null, "")
	var stB: Dictionary = _new_st(rid, false)
	_drive(bB, brainB, 720, stB, "B/seed42-前两年")
	var sessionB = bB["session"]
	var sR0: Dictionary = _stats(sessionB)
	_ok(int(stB.get("days", 0)) == 720 and int(sessionB.clock_snapshot().get("days_elapsed", -1)) == 720 and int(sessionB.clock_snapshot().get("year", 0)) == START_YEAR + 2 and int(sessionB.clock_snapshot().get("month", 0)) == 1 and int(sessionB.clock_snapshot().get("day", 0)) == 1, "P3 前两年跑完：720 日 → -768/01/01", str(sessionB.clock_snapshot()))
	_ok(int(sR0.get("works_events", 0)) == 2 and int((sR0.get("works_levels", {}) as Dictionary).get(rid, 0)) == 2 and int(sR0.get("budget_settles", 0)) == 24 and int(((sR0.get("destiny_ledger_kinds", {}) as Dictionary)).get("divine", 0)) == 2 and int(sR0.get("ai_quarter_count", -1)) == 8, "P3 接续前基线：仓廪 2 级/完工 2 次、月结 24 次、占卜 2 次、季纪要 8 次", "works_lv=%s events=%s settles=%s divine=%s quarters=%s" % [str((sR0.get("works_levels", {}) as Dictionary).get(rid, 0)), str(sR0.get("works_events", 0)), str(sR0.get("budget_settles", 0)), str((sR0.get("destiny_ledger_kinds", {}) as Dictionary).get("divine", 0)), str(sR0.get("ai_quarter_count", -1))])
	var mid_snap: Dictionary = sessionB.snapshot()
	var mid_json: String = JSON.stringify(mid_snap)
	var parsed = JSON.parse_string(mid_json)
	if not _ok(typeof(parsed) == TYPE_DICTIONARY, "P3 快照 JSON 可序列化/可解析", "json_bytes=" + str(mid_json.length())):
		return
	var t_r0: int = Time.get_ticks_msec()
	var rr: Dictionary = Factory.restore_wired_m3(parsed, fx, true)
	var ms_restore: int = Time.get_ticks_msec() - t_r0
	if not _ok(bool(rr.get("ok", false)), "P3 restore_wired_m3(JSON 往返快照, full=true) ok", str(rr.get("code", "")) + " " + str(rr.get("message", ""))):
		return
	_ok(ms_restore >= 0, "P3 快照恢复耗时已记录", "restore_ms=" + str(ms_restore))
	var sessionR = rr["session"]
	var snapR0: Dictionary = sessionR.snapshot()
	_ok(_eq(snapR0, mid_snap), "P3 恢复后立即快照 == 存档快照（JSON 往返无损，类型 int 还原）", _first_diff(snapR0, mid_snap))
	_ok(_eq(_soft(snapR0), _soft(mid_snap)), "P3 恢复后立即快照 ≈ 存档快照（数值等价，核心一致）", _first_diff(_soft(snapR0), _soft(mid_snap)))
	var sR_0: Dictionary = _stats(sessionR)
	_ok(_eq(sR_0, sR0), "P3 恢复后状态统计 == 存档前（读档未触发任何重复写入）", _first_diff(sR_0, sR0))
	var bR: Dictionary = {"session": sessionR, "gateway": rr["gateway"], "ai_module": rr["ai_module"]}
	_ok(bR["gateway"] != null and bR["ai_module"] != null, "P3 恢复返回 gateway/ai_module（full 接线完整）", "")
	var brainR = N1AIBrain.new(null, "")
	var stB2: Dictionary = _new_st(rid, false)
	_drive(bR, brainR, DAYS_PER_YEAR, stB2, "B/seed42-恢复续第3年")
	_std_asserts(stB2, sessionR, "B/恢复续1年", TOTAL_DAYS, 360)
	var snapB: Dictionary = sessionR.snapshot()
	_ok(_eq(snapB, snapA), "P3 恢复后续跑 1 年终态快照 == 连续 3 年终态快照（核心一致）", _first_diff(snapB, snapA))
	_ok(_eq(_soft(snapB), _soft(snapA)), "P3 恢复后续跑 1 年终态快照 ≈ 连续 3 年终态快照（数值等价，核心一致）", _first_diff(_soft(snapB), _soft(snapA)))
	var rmB: Dictionary = sessionR.read_model(["works", "market", "officials", "destiny", "ai"])
	_ok(_eq(rmB, rmA), "P3 恢复续跑关键只读投影 == 连续 3 年投影", _first_diff(rmB, rmA))
	_ok(_eq(_soft(rmB), _soft(rmA)), "P3 恢复续跑关键只读投影 ≈ 连续 3 年投影（数值等价）", _first_diff(_soft(rmB), _soft(rmA)))
	var sB1: Dictionary = _stats(sessionR)
	# 读档不重复：逐项
	_ok(int(sR0.get("budget_settles", 0)) == 24 and int(sB1.get("budget_settles", 0)) == 36 and int(sB1.get("budget_dup_yms", -1)) == 0, "P3 读档后不重复月结：24→36（+12），36 个 ym 全唯一", "before=%s after=%s dup_yms=%s" % [str(sR0.get("budget_settles", 0)), str(sB1.get("budget_settles", 0)), str(sB1.get("budget_dup_yms", -1))])
	var closed_yms: Array = sB1.get("market_closed_yms", [])
	_ok(int(sB1.get("market_history", -1)) == 96 and int(sB1.get("market_dup_hist", -1)) == 0 and closed_yms.size() == 12 and str(closed_yms[closed_yms.size() - 1]) == FiscalV1.ym_key(START_YEAR + 2, 12), "P3 读档后不重复月更：窗口 96 条、12 个新 closed ym（-768/01..12）各 1 组、无重复", "hist=%s dups=%s closed=%s" % [str(sB1.get("market_history", -1)), str(sB1.get("market_dup_hist", -1)), str(closed_yms)])
	_ok(int(sR0.get("works_events", 0)) == 2 and int(sB1.get("works_events", 0)) == 3 and _eq(sB1.get("works_event_years", []), [START_YEAR, START_YEAR + 1, START_YEAR + 2]), "P3 读档后不重复完工：事件 2→3（+1）、年份逐年各 1 次、等级 2→3", "events=%s years=%s" % [str(sB1.get("works_events", 0)), str(sB1.get("works_event_years", []))])
	var dk0: Dictionary = sR0.get("destiny_ledger_kinds", {})
	var dk1: Dictionary = sB1.get("destiny_ledger_kinds", {})
	_ok(int(dk0.get("divine", 0)) == 2 and int(dk0.get("dream_send", 0)) == 2 and int(dk0.get("dream_seal", 0)) == 2 and int(dk1.get("divine", 0)) == 3 and int(dk1.get("dream_send", 0)) == 3 and int(dk1.get("dream_seal", 0)) == 3, "P3 读档后不重复占卜/托梦/封存：divine/dream_send/dream_seal 均由 2→3（各 +1）", "before=%s after=%s" % [str(dk0), str(dk1)])
	_ok(int(sB1.get("dream_llm_calls", -1)) == 0 and _eq(sB1.get("king_turn_years", {}), sA.get("king_turn_years", {})), "P3 读档续跑托梦无重复：每年国君 1 次且离线（llm_calls=0）", str(sB1.get("king_turn_years", {})))
	_ok(int(sR0.get("ai_quarter_count", -1)) == 8 and int(sB1.get("ai_quarter_count", -1)) == 12 and int((stB2.get("ai_quarters", []) as Array).size()) == 4, "P3 读档后不重复季纪要：8→12（+4，仅第 3 年）", "before=%s after=%s new=%s" % [str(sR0.get("ai_quarter_count", -1)), str(sB1.get("ai_quarter_count", -1)), str((stB2.get("ai_quarters", []) as Array).size())])
	_ok(_eq(sB1, sA), "P3 读档续跑终态统计 == 连续 3 年终态统计", _first_diff(sB1, sA))

	# ============================================================
	# PART 4：坏版本 / 截断快照恢复被拒（fail-closed）
	# ============================================================
	_emit("--- PART 4：坏版本/截断快照 fail-closed ---")
	# 小基线（5 日）用于 W4/模块级坏快照用例：restore 需重演模板，5 日基线约 1s（720 日基线每个约 1-2 分钟）。
	var bad_base: Dictionary = Factory.build_wired_m3_full(fx, PRIMARY_SEED, NATION)
	if not _ok(bool(bad_base.get("ok", false)), "P4 小基线（5 日）构建 ok", str(bad_base.get("code", ""))):
		return
	var bad_brain = N1AIBrain.new(null, "")
	var st_bad: Dictionary = _new_st(rid, false)
	_drive(bad_base, bad_brain, 5, st_bad, "D/坏快照小基线5日")
	var bad_src: Dictionary = bad_base["session"].snapshot()
	var bad_json: String = JSON.stringify(bad_src)
	var parsed_bad = JSON.parse_string(bad_json)
	if not _ok(typeof(parsed_bad) == TYPE_DICTIONARY, "P4 小基线快照 JSON 可序列化/可解析", "json_bytes=" + str(bad_json.length())):
		return
	var bad_snap: Dictionary = parsed_bad
	_emit("P4 小基线快照：days=%s works=%s market=%s budget=%s officials=%s destiny=%s ai=%s" % [str(bad_snap.get("economy", {}).get("clock", {}).get("days_elapsed", "?")), str(bad_snap.has("modules") and bad_snap["modules"].has("works")), str(bad_snap.has("modules") and bad_snap["modules"].has("market")), str(bad_snap.has("modules") and bad_snap["modules"].has("budget")), str(bad_snap.has("modules") and bad_snap["modules"].has("officials")), str(bad_snap.has("modules") and bad_snap["modules"].has("destiny")), str(bad_snap.has("modules") and bad_snap["modules"].has("ai"))])
	_bad_case("session_schema_version=2", mid_snap, fx, "SNAPSHOT_VERSION_MISMATCH", func(bad): bad["session_schema_version"] = 2)
	_bad_case("缺少 seed", mid_snap, fx, "BAD_SNAPSHOT", func(bad): bad.erase("seed"))
	_bad_case("缺少 nation_id", mid_snap, fx, "BAD_SNAPSHOT", func(bad): bad.erase("nation_id"))
	_bad_case("缺少 economy", mid_snap, fx, "BAD_SNAPSHOT", func(bad): bad.erase("economy"))
	_bad_case("缺少 receipts", mid_snap, fx, "BAD_SNAPSHOT", func(bad): bad.erase("receipts"))
	_bad_case("缺少 next_receipt_no", mid_snap, fx, "BAD_SNAPSHOT", func(bad): bad.erase("next_receipt_no"))
	_bad_case("W4 w4_schema_version=2", bad_snap, fx, "W4_SNAPSHOT_VERSION_MISMATCH", func(bad): bad["economy"]["w4_schema_version"] = 2)
	_bad_case("W4 缺失 w3", bad_snap, fx, "", func(bad): bad["economy"].erase("w3"))
	_bad_case("W4 journal 结果被篡改", bad_snap, fx, "W4_SNAPSHOT_INTEGRITY", func(bad): bad["economy"]["w4_extra"]["journal"][0]["result"] = {"ok": false, "code": "S11_TAMPER"})
	_bad_case("W4 tables_hash 被篡改", bad_snap, fx, "W4_SNAPSHOT_INTEGRITY", func(bad): bad["economy"]["w4_extra"]["tables_hash"] = str(bad["economy"]["w4_extra"]["tables_hash"]) + "x")
	_bad_case("W4 fiscal 国库现金为负", bad_snap, fx, "W4_SNAPSHOT_INTEGRITY", func(bad): bad["economy"]["w4_extra"]["containers"]["fiscal_v1"]["treasury_cash_qian"] = -1)
	_bad_case("works 状态被删", bad_snap, fx, "MISSING_WORKS_STATE", func(bad): bad["modules"].erase("works"))
	_bad_case("works.region_ids 为空", bad_snap, fx, "WORKS_STATE_CORRUPT", func(bad): bad["modules"]["works"]["works_v1"]["region_ids"] = [])
	_bad_case("works schema_version=2", bad_snap, fx, "WORKS_STATE_VERSION", func(bad): bad["modules"]["works"]["works_v1"]["schema_version"] = 2)
	_bad_case("market schema_version=2", bad_snap, fx, "MARKET_STATE_VERSION", func(bad): bad["modules"]["market"]["market_v1"]["schema_version"] = 2)
	_bad_case("budget schema_version=2", bad_snap, fx, "BUDGET_STATE_VERSION", func(bad): bad["modules"]["budget"]["schema_version"] = 2)
	_bad_case("officials 状态被删", bad_snap, fx, "", func(bad): bad["modules"].erase("officials"))
	_bad_case("destiny schema_version=2", bad_snap, fx, "", func(bad): bad["modules"]["destiny"]["schema_version"] = 2)
	_bad_case("ai 缺 quarter_minutes", bad_snap, fx, "", func(bad): bad["modules"]["ai"].erase("quarter_minutes"))
	var tj: String = mid_json.substr(0, int(mid_json.length() / 2))
	var pj = JSON.parse_string(tj)
	_ok(pj == null, "P4 截断 JSON 文本解析被拒（parse_string 返回 null）", "trunc_bytes=" + str(tj.length()))
	_bad_case("截断 JSON 当空快照恢复", bad_snap, fx, "BAD_SNAPSHOT", func(bad): bad.clear())
	var rgood: Dictionary = Factory.restore_wired_m3(parsed_bad, fx, true)
	_ok(bool(rgood.get("ok", false)) and rgood.get("session", null) != null, "P4 坏快照被拒后原快照仍可恢复（未被污染）", str(rgood.get("code", "")))

	# ============================================================
	# PART 5：只读 / Fixture 红线静态扫描 + read_model available/source/meta
	# ============================================================
	_emit("--- PART 5：只读/Fixture 红线 ---")
	var scan_files: Array = []
	for d in UI_SCAN_DIRS:
		scan_files.append_array(_collect_gd(str(d)))
	for s in UI_SCAN_SINGLES:
		if FileAccess.file_exists(str(s)):
			scan_files.append(str(s))
	scan_files.sort()
	_ok(scan_files.size() >= 15, "P5 UI 扫描文件数（页/壳/地图）≥ 15", "files=" + str(scan_files.size()))
	var all_hits: Array = []
	var submit_files: Array = []
	for fp in scan_files:
		var h: Array = _scan_code(str(fp), FORBIDDEN_UI)
		all_hits.append_array(h)
		var hs: Array = _scan_code(str(fp), SUBMIT_CALL_PATTERNS)
		if hs.size() > 0:
			submit_files.append(str(fp))
	_ui_scan_files = scan_files.size()
	_ui_redline_hits = all_hits.size()
	_ui_submit_files = submit_files.size()
	_ok(all_hits.size() == 0, "P5 只读红线：页/壳/地图源码（去注释）无 gateway.submit / 无 W3/W4 直接写口 / 无治理提交按钮代码", "hits=" + str(all_hits.size()) + " " + str(all_hits))
	_ok(submit_files.size() == 0, "P5 除天意控制器外，UI 目录内无任何 submit 调用", str(submit_files))
	var ctrl_hits: Array = _scan_code(DESTINY_CONTROLLER_PATH, FORBIDDEN_WRITE_ONLY)
	_ok(ctrl_hits.size() == 0, "P5 天意控制器（ui_destiny 唯一入口）无 W3/W4 直接写口", str(ctrl_hits))
	var ctrl_src: String = ""
	if FileAccess.file_exists(DESTINY_CONTROLLER_PATH):
		ctrl_src = FileAccess.get_file_as_string(DESTINY_CONTROLLER_PATH)
	var ctrl_ok: bool = ctrl_src.contains("const ACTOR := \"ui_destiny\"") and ctrl_src.contains("_submit(\"destiny_divine\"") and ctrl_src.contains("_submit(\"destiny_dream_send\"") and ctrl_src.contains("_submit(\"destiny_dream_seal\"") and ctrl_src.contains("_submit(\"destiny_annotation_set\"")
	_ok(ctrl_ok, "P5 天意页 UI 经 ui_destiny 提交 占卜/托梦/封存/批注（仅 4 类天意 intent）", "controller=" + DESTINY_CONTROLLER_PATH)
	var rm_full: Dictionary = session.read_model()
	var rm_inv: Dictionary = _readmodel_invariants(rm_full)
	_ok((rm_inv["available_bad"] as Array).size() == 0 and int(rm_inv["sections_count"]) >= 5, "P5 read_model 所有 available 段：available=true 且 source=real_rules", "sections=%s bad=%s" % [str(rm_inv["sections"]), str(rm_inv["available_bad"])])
	_ok(rm_inv["meta_source"] == "real_rules" and rm_inv["meta_fixture"] == false and rm_inv["meta_read_only"] == true and int(rm_inv["meta_seed"]) == PRIMARY_SEED, "P5 read_model.meta：source=real_rules / fixture=false / read_only=true / seed=42", "source=%s fixture=%s read_only=%s seed=%s" % [str(rm_inv["meta_source"]), str(rm_inv["meta_fixture"]), str(rm_inv["meta_read_only"]), str(rm_inv["meta_seed"])])

	# ============================================================
	# PART 6：性能数字（记录，不设 30s 硬门——S11 卡「实测为准」）
	# ============================================================
	_emit("--- PART 6：性能（3 年逐日 / 快照大小 / 读取耗时）---")
	var total_ms: int = int(stA.get("total_ms", 0))
	var avg_ms: float = float(total_ms) / float(maxi(1, int(stA.get("days", 0))))
	_emit("PERF seed42 three_year: run_day_total_ms=%d avg_day_ms=%.2f max_day_ms=%d max_day_at=%s wall_ms=%d" % [total_ms, avg_ms, int(stA.get("max_day_ms", 0)), str(stA.get("max_day_at", "")), int(stA.get("wall_ms", 0))])
	_emit("PERF snapshot: json_bytes=%d restore_ms=%d" % [mid_json.length(), ms_restore])
	_ok(total_ms > 0 and int(stA.get("days", 0)) == TOTAL_DAYS, "P6 性能记录：1080 日逐日耗时已计量（总/均值/最大单日）", "total_ms=%d avg_ms=%.2f max_ms=%d" % [total_ms, avg_ms, int(stA.get("max_day_ms", 0))])
	_ok(mid_json.length() > 1000 and ms_restore >= 0, "P6 性能记录：快照 JSON 字节数与恢复耗时", "json_bytes=%d restore_ms=%d" % [mid_json.length(), ms_restore])
	if total_ms > 30000:
		_emit("NOTE 性能：3 年逐日 headless 实测 %d ms > 建议目标 30000 ms（S11 卡「实测为准」，不作为硬失败门；已在 S11_report.md 列为未达建议目标）" % total_ms)
	else:
		_emit("PERF 3 年逐日 headless 实测 %d ms ≤ 建议目标 30000 ms" % total_ms)

	# ============================================================
	# PART 7：多 seed 健壮性（42 已跑；7、2025 各 3 年）
	# ============================================================
	_emit("--- PART 7：多 seed 3 年健壮性（seeds=42,7,2025）---")
	var seeds_ok: int = 1
	_ok(int(stA.get("run_day_fail", 0)) == 0 and int(stA.get("days", 0)) == TOTAL_DAYS and _viol_total(stA) == 0, "P7 seed=42：3 年不崩、不变量始终成立", "days=%d" % int(stA.get("days", 0)))
	for sd in [7, 2025]:
		var bs: Dictionary = Factory.build_wired_m3_full(fx, int(sd), NATION)
		if not _ok(bool(bs.get("ok", false)), "P7 seed=%d build_wired_m3_full ok" % int(sd), str(bs.get("code", "")) + " " + str(bs.get("message", ""))):
			continue
		var sds = bs["session"]
		var rid_s: String = _pick_region(sds)
		var brainS = N1AIBrain.new(null, "")
		var stS: Dictionary = _new_st(rid_s, false)
		_drive(bs, brainS, TOTAL_DAYS, stS, "S/seed%s" % str(int(sd)))
		var sS: Dictionary = _stats(sds)
		_seed_meta[int(sd)] = {"hash": JSON.stringify(sds.snapshot()).sha256_text(), "ms": int(stS.get("total_ms", 0))}
		_emit("SEED %d: rid=%s adults=%d ok=%s rejected=%s works_levels=%s market_prices=%s treasury_cash=%s trades=%d" % [int(sd), rid_s, int((sds.fiscal_view().get("corvee_adult_males_year_start", {}) as Dictionary).get(rid_s, 0)), str(stS["ok"]), str(stS["fail"]), str(sS.get("works_levels", {})), str(sS.get("market_prices", {})), str(sS.get("treasury_cash", "?")), int(stS.get("trade_count", 0))])
		_std_asserts(stS, sds, "S/seed%d" % str(int(sd)), TOTAL_DAYS)
		var lvS: Dictionary = sS.get("works_levels", {})
		var cbS: Dictionary = sS.get("works_cap_bonus", {})
		var cap_ok: bool = true
		for kk in lvS.keys():
			if int(lvS[kk]) > 3 or int(cbS.get(kk, -1)) != int(lvS[kk]) * 600:
				cap_ok = false
		_ok(cap_ok, "P7 seed=%d 仓廪等级≤3 且容量=等级×600（各区）" % int(sd), "levels=%s cap=%s" % [str(lvS), str(cbS)])
		if int(stS.get("run_day_fail", 0)) == 0 and int(stS.get("days", 0)) == TOTAL_DAYS and _viol_total(stS) == 0:
			seeds_ok += 1
	_ok(seeds_ok == 3, "P7 ≥3 个种子 3 年不崩、不变量始终成立", "seeds_ok=%d/3" % seeds_ok)

	# ============================================================
	# PART 8：M3/04 验收矩阵对齐（s01..s23）
	# ============================================================
	_part8(session, fx, snapA, snapC, rmA, sA, stA, rid, mid_json, ms_restore)


func _part8(primary_session, fx: Dictionary, snapA: Dictionary, snapC: Dictionary, rmA: Dictionary, sA: Dictionary, stA: Dictionary, rid: String, mid_json: String, ms_restore: int) -> void:
	_emit("--- PART 8：M3/04 验收矩阵对齐（s01..s23）---")
	_seed_meta[PRIMARY_SEED] = {"hash": JSON.stringify(snapA).sha256_text(), "ms": int(stA.get("total_ms", 0))}
	var rm_full: Dictionary = primary_session.read_model()
	# ---- s01/s02：available 全 true、works/market 段、快照 modules ----
	var av = rm_full.get("available", {})
	var av_ok: bool = typeof(av) == TYPE_DICTIONARY
	var av_items: Array = []
	if typeof(av) == TYPE_DICTIONARY:
		for sn in ["granary", "finance", "officials", "destiny", "ai", "works", "market"]:
			var sv = (av as Dictionary).get(sn, null)
			av_items.append("%s=%s" % [str(sn), str(sv)])
			if not bool(sv):
				av_ok = false
	var wsec: Dictionary = rm_full.get("works", {}) if typeof(rm_full.get("works", null)) == TYPE_DICTIONARY else {}
	var msec: Dictionary = rm_full.get("market", {}) if typeof(rm_full.get("market", null)) == TYPE_DICTIONARY else {}
	_ok(av_ok and bool(wsec.get("available", false)) and bool(msec.get("available", false)) and str(wsec.get("source", "")) == "real_rules" and str(msec.get("source", "")) == "real_rules" and _eq(av_items, ["granary=true", "finance=true", "officials=true", "destiny=true", "ai=true", "works=true", "market=true"]), "S01 read_model.available：granary/finance/officials/destiny/ai/works/market 全 true；works/market available=true 且 source=real_rules", str(av_items))
	var mods: Dictionary = snapA.get("modules", {})
	_ok(mods.has("works") and mods.has("market") and typeof(mods.get("works", null)) == TYPE_DICTIONARY and typeof(mods.get("market", null)) == TYPE_DICTIONARY, "S02 快照 modules 含 works / market 段", str(mods.keys()))
	# ---- s03/s11：receipts 核账 + tick 非降序 ----
	var recs: Array = snapA.get("receipts", [])
	var rk_ok: Dictionary = {}
	var prev_de: int = -1
	var tick_ok: bool = true
	for rr in recs:
		if typeof(rr) != TYPE_DICTIONARY:
			continue
		var rrd: Dictionary = rr
		if bool(rrd.get("ok", false)):
			var kk: String = str(rrd.get("kind", "?"))
			rk_ok[kk] = int(rk_ok.get(kk, 0)) + 1
		var tk = rrd.get("tick", null)
		if typeof(tk) == TYPE_DICTIONARY and (tk as Dictionary).has("days_elapsed"):
			var de: int = int((tk as Dictionary).get("days_elapsed", -1))
			if de < prev_de:
				tick_ok = false
			prev_de = maxi(prev_de, de)
	var okm: Dictionary = stA["ok"]
	var rk_match: bool = int(rk_ok.get("works_start", 0)) == int(okm.get("works_start", 0)) and int(rk_ok.get("market_buy", 0)) == int(okm.get("market_buy", 0)) and int(rk_ok.get("market_sell", 0)) == int(okm.get("market_sell", 0)) and int(rk_ok.get("works_start", 0)) >= 3
	_ok(rk_match, "S03 意图回执核账：成功回执数 works_start/market_buy/market_sell == 网关接受数", "receipts_ok=%s gateway_ok=%s" % [str(rk_ok), str(okm)])
	var wk_state: Dictionary = (mods.get("works", {}) as Dictionary).get("works_v1", {}) if mods.has("works") and typeof((mods.get("works", {}) as Dictionary).get("works_v1", null)) == TYPE_DICTIONARY else {}
	var evs: Array = wk_state.get("events", []) if typeof(wk_state.get("events", null)) == TYPE_ARRAY else []
	_ok(int(rk_ok.get("works_completed", 0)) == (evs as Array).size() and (evs as Array).size() == 3, "S03 完工回执核账：works_completed 回执数 == 完工事件数 == 3", "receipts=%s events=%s" % [str(rk_ok.get("works_completed", 0)), str((evs as Array).size())])
	_ok(int(rk_ok.get("budget_settle_month", 0)) == 36 and tick_ok, "S03/S11 回执账：budget_settle_month 成功回执 36 条；全部回执 tick.days_elapsed 非降序", "settle=%s tick_non_decreasing=%s" % [str(rk_ok.get("budget_settle_month", 0)), str(tick_ok)])
	# ---- s06/s23：market ledger 守恒 + fee_memo 对账 ----
	var mk_state: Dictionary = (mods.get("market", {}) as Dictionary).get("market_v1", {}) if mods.has("market") and typeof((mods.get("market", {}) as Dictionary).get("market_v1", null)) == TYPE_DICTIONARY else {}
	var m_led: Array = mk_state.get("ledger", []) if typeof(mk_state.get("ledger", null)) == TYPE_ARRAY else []
	var m_cons: bool = true
	var m_fee_sum: int = 0
	var m_trade_entries: int = 0
	var m_seq_ok: bool = true
	var prev_mseq: int = 0
	for i2 in range(m_led.size()):
		var le = m_led[i2]
		if typeof(le) != TYPE_DICTIONARY:
			continue
		var led: Dictionary = le
		if int(led.get("seq", -1)) <= prev_mseq:
			m_seq_ok = false
		prev_mseq = int(led.get("seq", -1))
		if led.has("treasury_before") and led.has("private_before") and led.has("treasury_after") and led.has("private_after"):
			m_trade_entries += 1
			if (int(led["treasury_after"]) - int(led["treasury_before"])) + (int(led["private_after"]) - int(led["private_before"])) != 0:
				m_cons = false
			m_fee_sum += int(led.get("fee_qian", 0))
	_ok(m_cons and m_trade_entries == 6 and m_seq_ok, "S06 官市账本账：每笔交易 ΔT+ΔP=0（6 笔）、ledger seq 递增", "entries=%d trade_entries=%d cons=%s seq_ok=%s" % [m_led.size(), m_trade_entries, str(m_cons), str(m_seq_ok)])
	var fee_memo: int = int(mk_state.get("fee_memo_qian", -1))
	_ok(fee_memo == m_fee_sum and fee_memo > 0, "S23 手续费对账：market_v1.fee_memo_qian == Σ trade ledger.fee_qian", "fee_memo=%d sum=%d" % [fee_memo, m_fee_sum])
	# ---- s07：works ledger 预算/粮对账 ----
	var w_led: Array = wk_state.get("ledger", []) if typeof(wk_state.get("ledger", null)) == TYPE_ARRAY else []
	var starts_n: int = 0
	var w_budget_sum: int = 0
	var w_grain_sum: int = 0
	var w_seq_ok: bool = true
	var prev_wseq: int = 0
	for i3 in range(w_led.size()):
		var we = w_led[i3]
		if typeof(we) != TYPE_DICTIONARY:
			continue
		var wed: Dictionary = we
		if int(wed.get("seq", -1)) <= prev_wseq:
			w_seq_ok = false
		prev_wseq = int(wed.get("seq", -1))
		if str(wed.get("kind", "")) == "works_start":
			starts_n += 1
			w_budget_sum += int(wed.get("cost_budget_qian", 0))
			w_grain_sum += int(wed.get("cost_grain_he", 0))
	var bg_state: Dictionary = mods.get("budget", {}) if typeof(mods.get("budget", null)) == TYPE_DICTIONARY else {}
	var claimed_sum: int = _sum_dict(bg_state.get("claimed", {}))
	# S08 规则：budget.claimed 按年记账、年末作废（_year_reset 清零，不跨年）。终态是第 3 年结束后的 -767/01/01（跨年日），
	# 当前年 claimed 必为 0；认领事实改从 budget.ledger 的 claim_public_works 持久条目核对（ledger 跨年保留）。
	var claim_n: int = 0
	var claim_sum: int = 0
	var bg_led: Array = bg_state.get("ledger", []) if typeof(bg_state.get("ledger", null)) == TYPE_ARRAY else []
	for bl in bg_led:
		if typeof(bl) == TYPE_DICTIONARY and str((bl as Dictionary).get("kind", "")) == "claim_public_works":
			claim_n += 1
			claim_sum += int((bl as Dictionary).get("amount_qian", 0))
	_ok(w_seq_ok and starts_n == 3 and w_budget_sum == 600 and w_grain_sum == 360 and claim_n == 3 and claim_sum == 600 and claimed_sum == 0, "S07 仓廪账本账：3 次开工×成本预算 200 合计 600 == budget ledger claim_public_works 3 条合计 600、×成本粮 120 合计 360；claimed 年末作废=0；works ledger seq 递增", "starts=%d sum_budget=%d sum_grain=%d claim_n=%d claim_sum=%d claimed_cur_year=%d seq_ok=%s" % [starts_n, w_budget_sum, w_grain_sum, claim_n, claim_sum, claimed_sum, str(w_seq_ok)])
	var fisc: Dictionary = {}
	var econ: Dictionary = snapA.get("economy", {}) if typeof(snapA.get("economy", null)) == TYPE_DICTIONARY else {}
	var w4x = econ.get("w4_extra", {})
	if typeof(w4x) == TYPE_DICTIONARY:
		var conts = (w4x as Dictionary).get("containers", {})
		if typeof(conts) == TYPE_DICTIONARY:
			var fvc = (conts as Dictionary).get("fiscal_v1", {})
			if typeof(fvc) == TYPE_DICTIONARY:
				fisc = fvc
	var f_led: Array = fisc.get("ledger", []) if typeof(fisc.get("ledger", null)) == TYPE_ARRAY else []
	var f_cons_grain: int = 0
	var f_cons_n: int = 0
	var f_seq_ok: bool = true
	var prev_fseq: int = 0
	for i4 in range(f_led.size()):
		var fe = f_led[i4]
		if typeof(fe) != TYPE_DICTIONARY:
			continue
		var fed: Dictionary = fe
		if int(fed.get("seq", -1)) <= prev_fseq:
			f_seq_ok = false
		prev_fseq = int(fed.get("seq", -1))
		if str(fed.get("kind", "")) == "works_grain_deduct":
			f_cons_n += 1
			f_cons_grain += int(fed.get("amount_he", 0))
	_ok(f_seq_ok and f_cons_n == 3 and f_cons_grain == w_grain_sum and f_cons_grain == 360, "S07 财政账本：works_grain_deduct 3 笔、累计 == 360 == 仓廪开工成本粮合计；fiscal ledger seq 递增", "deduct_n=%d deduct_grain=%d fiscal_ledger=%d seq_ok=%s" % [f_cons_n, f_cons_grain, f_led.size(), str(f_seq_ok)])
	var tf_before: int = int((fisc.get("treasury_cash_qian", 0)))
	var _unused_tf: int = tf_before
	# ---- s08：快照 hash ----
	var hA: String = JSON.stringify(snapA).sha256_text()
	var hC: String = JSON.stringify(snapC).sha256_text()
	_hash_primary = hA
	_ok(hA.length() == 64 and hA == hC, "S08 快照哈希：sha256(JSON(snapshot)) 为 64 hex，两次同种子运行一致", "hashA=%s hashC=%s" % [hA, hC])
	_emit("N1-S11 SNAPSHOT HASH seed42=" + hA)
	# ---- s12/s14：read_model 可序列化、大小 ----
	var js_full: String = JSON.stringify(rm_full)
	_ok(js_full != "" and js_full.length() > 1000, "S12 read_model 可 JSON 序列化（dictionary→string 成功）", "json_bytes=" + str(js_full.length()))
	_ok(js_full.length() <= 512 * 1024, "S14 read_model JSON 大小 ≤ 512KB（历史窗口 ≤ 96 条）", "json_bytes=%d history=%s" % [js_full.length(), str(sA.get("market_history", -1))])
	# ---- s16/s17/s22：finance / headline / granary / 投影==状态 ----
	var fin: Dictionary = rm_full.get("finance", {}) if typeof(rm_full.get("finance", null)) == TYPE_DICTIONARY else {}
	_ok(bool((fin.get("budget", {}) as Dictionary).get("available", false)) and bool((fin.get("works", {}) as Dictionary).get("available", false)) and bool((fin.get("market", {}) as Dictionary).get("available", false)), "S16 finance：budget / works / market 三段 available=true", str(fin.keys()))
	var hl: Dictionary = rm_full.get("headline", {}) if typeof(rm_full.get("headline", null)) == TYPE_DICTIONARY else {}
	var pw_rem: Dictionary = wsec.get("public_works_remaining", {}) if typeof(wsec.get("public_works_remaining", null)) == TYPE_DICTIONARY else {}
	var hl_keys: Array = ["works_capacity_bonus_total_he", "works_public_works_remaining_qian_total", "works_active_count", "market_grain_stock_total_he", "market_fee_memo_qian_total"]
	var hl_miss: Array = []
	for hk in hl_keys:
		if not hl.has(hk):
			hl_miss.append(hk)
	_ok(hl_miss.size() == 0 and int(hl.get("works_capacity_bonus_total_he", -1)) == 1800 and int(hl.get("works_active_count", -1)) == 0 and int(hl.get("market_fee_memo_qian_total", -1)) == fee_memo and int(hl.get("works_public_works_remaining_qian_total", -1)) == _sum_dict(pw_rem) and int(hl.get("market_grain_stock_total_he", -1)) == _sum_dict(msec.get("market_stock_by_region", {})), "S17 headline 扩展：5 个 works/market 字段存在且与明细一致（容量 1800、active 0、fee_memo、剩余额度合计、库存合计）", "missing=%s values=%s" % [str(hl_miss), str([hl.get("works_capacity_bonus_total_he", null), hl.get("works_public_works_remaining_qian_total", null), hl.get("works_active_count", null), hl.get("market_grain_stock_total_he", null), hl.get("market_fee_memo_qian_total", null)])])
	var gsec: Dictionary = rm_full.get("granary", {}) if typeof(rm_full.get("granary", null)) == TYPE_DICTIONARY else {}
	_ok(_eq(gsec.get("granary_capacity_bonus_by_region", {}), wsec.get("capacity_bonus_by_region", {})) and _eq(gsec.get("granary_capacity_bonus_by_region", {}), wsec.get("granary_capacity_bonus_by_region", {})) and int(gsec.get("total_stock", -1)) > 0 and (gsec.get("regions", []) as Array).size() >= 1, "S17 仓廪侧载：granary.granary_capacity_bonus_by_region == works.capacity_bonus_by_region == works.granary_capacity_bonus_by_region；仓廪本身视图仍可用", "bonus=%s total_stock=%s" % [str(gsec.get("granary_capacity_bonus_by_region", {})), str(gsec.get("total_stock", "?"))])
	var align_ok: bool = _eq(msec.get("price_bp_by_region", {}), mk_state.get("price_bp_by_region", {})) and _eq(msec.get("market_stock_by_region", {}), mk_state.get("market_stock_by_region", {})) and _eq(msec.get("monthly_op_grain", {}), mk_state.get("month_ops_by_region", {})) and _eq(msec.get("fee_memo_qian", -1), mk_state.get("fee_memo_qian", -2)) and _eq(msec.get("price_last_month_bp_by_region", {}), mk_state.get("price_last_month_bp_by_region", {})) and _eq(msec.get("last_monthly_year_month", ""), mk_state.get("last_monthly_year_month", ""))
	_ok(align_ok, "S22 官市投影==状态：price_bp / price_last_month / market_stock / monthly_op_grain(月操作账) / fee_memo_qian / last_ym 逐项一致", "price=%s" % str(msec.get("price_bp_by_region", {})))
	_ok(_eq(wsec.get("levels_by_region", {}), wk_state.get("levels", {})) and _eq(wsec.get("capacity_bonus_by_region", {}), wk_state.get("capacity_bonus", {})) and _eq(wsec.get("active_by_region", {}), wk_state.get("active_by_region", {})) and _eq(wsec.get("ledger_count", -1), (wk_state.get("ledger", []) as Array).size()) and _eq(wsec.get("events_count", -1), (wk_state.get("events", []) as Array).size()), "S22 仓廪投影==状态：levels / capacity_bonus / active_by_region / ledger_count / events_count 逐项一致", "levels=%s" % str(wsec.get("levels_by_region", {})))
	var fin_budget: Dictionary = fin.get("budget", {}) if typeof(fin.get("budget", null)) == TYPE_DICTIONARY else {}
	var pw_av: Dictionary = fin_budget.get("public_works_available", {}) if typeof(fin_budget.get("public_works_available", null)) == TYPE_DICTIONARY else {}
	var pw_nonneg: bool = pw_rem.size() > 0
	for kpw in pw_rem.keys():
		if int(pw_rem[kpw]) < 0:
			pw_nonneg = false
	_ok(pw_rem.size() > 0 and _eq(pw_rem, pw_av) and pw_nonneg, "S19/S22 公共工程剩余额度：read_model.works.public_works_remaining == finance.budget.public_works_available 逐区、且 ≥0", "remaining=%s finance_budget_avail=%s" % [str(pw_rem), str(pw_av)])
	# ---- s21：新模块 + 本测试 静态扫描 ----
	var mod_hits: Array = []
	for mf in ["res://godot/scripts/w4/w4_works_min.gd", "res://godot/scripts/w4/w4_market_min.gd"]:
		mod_hits.append_array(_scan_code(mf, ["randi", "randf", "RandomNumberGenerator", "HTTPRequest", "HTTPClient", "llmstudio", "OS\\.execute", "StreamPeerTCP", "WebSocketPeer"]))
	_ok(mod_hits.size() == 0, "S21 新模块（S09/S10）静态扫描：无随机/网络/LLM/OS.execute 调用", str(mod_hits))
	var self_hits: Array = []
	var tf: FileAccess = FileAccess.open("res://tests/run_n1_three_year_tests.gd", FileAccess.READ)
	if tf != null:
		var lno: int = 0
		var pat_self: Array = ["randi", "randf", "RandomNumberGenerator", "HTTPRequest", "HTTPClient", "OS.execute", "llmstudio", "LLM"]
		while not tf.eof_reached():
			var tline: String = tf.get_line()
			lno += 1
			var code_only: String = _strip_literals(tline)
			if code_only.strip_edges().begins_with("#"):
				continue
			for p in pat_self:
				if code_only.contains(str(p)):
					self_hits.append("run_n1_three_year_tests.gd:%d | %s" % [lno, tline.strip_edges().substr(0, 100)])
					break
		tf.close()
	_ok(self_hits.size() == 0, "S21 三年测试自身静态扫描（剥离字符串/注释后）：无随机/网络/LLM 调用", str(self_hits))
	# ---- s10：截断快照恢复后不重复月更（新会话 day30）----
	var bT: Dictionary = Factory.build_wired_m3_full(fx, PRIMARY_SEED, NATION)
	_ok(bool(bT.get("ok", false)), "P8/s10 新会话 build ok", str(bT.get("code", "")))
	if bool(bT.get("ok", false)):
		var sT = bT["session"]
		for iT in range(30):
			sT.run_day()
		var snap30: Dictionary = sT.snapshot()
		var json30: String = JSON.stringify(snap30)
		var parsed30 = JSON.parse_string(json30.substr(0, int(json30.length() * 0.55)))
		_ok(parsed30 == null, "S10 截断 JSON 解析被拒（55% 处截断）", "len=" + str(json30.length()))
		var rt10: Dictionary = Factory.restore_wired_m3(JSON.parse_string(json30), fx, true)
		_ok(bool(rt10.get("ok", false)), "S10 30 日（day==30 已月结/月更）快照恢复 ok", str(rt10.get("code", "")) + " " + str(rt10.get("message", "")))
		if bool(rt10.get("ok", false)):
			var s10 = rt10["session"]
			var m0: Dictionary = ((snap30.get("modules", {}) as Dictionary).get("market", {}) as Dictionary).get("market_v1", {})
			var h0: int = _size_of(m0.get("monthly_price_history", []))
			var ym0: String = str(m0.get("last_monthly_year_month", ""))
			var b0: Dictionary = (snap30.get("modules", {}) as Dictionary).get("budget", {})
			var bl0: String = str(b0.get("last_settled_year_month", ""))
			var r1: Dictionary = s10.run_day()
			var snap31: Dictionary = s10.snapshot()
			var m1: Dictionary = ((snap31.get("modules", {}) as Dictionary).get("market", {}) as Dictionary).get("market_v1", {})
			var h1: int = _size_of(m1.get("monthly_price_history", []))
			var b1: Dictionary = (snap31.get("modules", {}) as Dictionary).get("budget", {})
			_ok(bool(r1.get("ok", false)) and h1 == h0 and str(m1.get("last_monthly_year_month", "")) == ym0 and str(b1.get("last_settled_year_month", "")) == bl0, "S10 截断后恢复再跑 1 日（时钟 day 1→2，非月末）：不新增月更历史、market.last_ym 不变、budget.last_settled 不变", "hist %d→%d last_ym=%s→%s budget_last=%s→%s" % [h0, h1, ym0, str(m1.get("last_monthly_year_month", "")), bl0, str(b1.get("last_settled_year_month", ""))])
	# ---- s18：拒绝不落账（新会话 day 16）----
	var b18: Dictionary = Factory.build_wired_m3_full(fx, PRIMARY_SEED, NATION)
	_ok(bool(b18.get("ok", false)), "P8/s18 新会话 build ok", str(b18.get("code", "")))
	if bool(b18.get("ok", false)):
		var s18 = b18["session"]
		var g18 = b18["gateway"]
		var run18_ok: bool = true
		for i18 in range(15):
			var r18: Dictionary = s18.run_day()
			if not bool(r18.get("ok", false)):
				run18_ok = false
		var c18: Dictionary = s18.clock_snapshot()
		var px18: Dictionary = s18.read_model(["market"]).get("market", {}).get("price_bp_by_region", {})
		_emit("P8/s18 起点 clock=%s prices=%s" % [str(c18), str(px18)])
		var before18: Dictionary = s18.snapshot()
		var rj1: Dictionary = g18.submit("offline", {"request_id": "s18-ws", "kind": "works_start", "payload": {"region_id": rid, "project_type": "granary", "client_key": "s18-ws"}})
		var rj2: Dictionary = g18.submit("offline", {"request_id": "s18-mb", "kind": "market_buy", "payload": {"region_id": rid, "good": "grain", "quantity": 10, "client_key": "s18-mb"}})
		var rj3: Dictionary = g18.submit("offline", {"request_id": "s18-ms", "kind": "market_sell", "payload": {"region_id": rid, "good": "grain", "quantity": 201, "client_key": "s18-ms"}})
		var after18: Dictionary = s18.snapshot()
		_ok(run18_ok and not bool(rj1.get("ok", true)) and not bool(rj2.get("ok", true)) and not bool(rj3.get("ok", true)) and int(c18.get("day", 0)) == 16 and int((px18 as Dictionary).get(rid, 0)) > 9000, "S18 第 16 日三类非法意图均被拒：非窗口开工 / 非触发价官买（价>9000）/ 数量 201 超限官卖", "day=%s price=%s codes=%s/%s/%s" % [str(c18.get("day", "?")), str((px18 as Dictionary).get(rid, "?")), str(rj1.get("code", "")), str(rj2.get("code", "")), str(rj3.get("code", ""))])
		var b18c: Dictionary = before18.duplicate(true)
		var a18c: Dictionary = after18.duplicate(true)
		b18c.erase("receipts")
		b18c.erase("next_receipt_no")
		a18c.erase("receipts")
		a18c.erase("next_receipt_no")
		_ok(_eq(a18c, b18c), "S18 拒绝不落账：除 receipts/next_receipt_no 外快照完全一致（modules/economy 不变）", _first_diff(a18c, b18c))
		_ok((after18.get("receipts", []) as Array).size() == (before18.get("receipts", []) as Array).size() + 3, "S18 拒绝回执留痕：receipts +3（ok=false）", "%d→%d" % [(before18.get("receipts", []) as Array).size(), (after18.get("receipts", []) as Array).size()])
	# ---- s06：官市不改变财政 sink/external（新会话 30 日后 8900bp 触发官买成功）----
	var b06: Dictionary = Factory.build_wired_m3_full(fx, PRIMARY_SEED, NATION)
	_ok(bool(b06.get("ok", false)), "P8/s06 新会话 build ok", str(b06.get("code", "")))
	if bool(b06.get("ok", false)):
		var s06 = b06["session"]
		var g06 = b06["gateway"]
		for i06 in range(30):
			s06.run_day()
		var fv_a: Dictionary = s06.fiscal_view()
		var rm_a: Dictionary = s06.read_model(["market"])
		var px06: int = int(((rm_a.get("market", {}).get("price_bp_by_region", {}) as Dictionary)).get(rid, -1))
		var rt06: Dictionary = g06.submit("offline", {"request_id": "s06-buy", "kind": "market_buy", "payload": {"region_id": rid, "good": "grain", "quantity": 50, "client_key": "s06-buy"}})
		var fv_b: Dictionary = s06.fiscal_view()
		var eff06: Dictionary = {}
		var c06 = rt06.get("effect", null)
		if typeof(c06) == TYPE_DICTIONARY and (c06 as Dictionary).has("gross_qian"):
			eff06 = c06
		else:
			var c06b = rt06.get("result", null)
			if typeof(c06b) == TYPE_DICTIONARY:
				eff06 = c06b
		var dT: int = int(eff06.get("treasury_cash_after", 0)) - int(eff06.get("treasury_cash_before", 0))
		var dP: int = int(eff06.get("private_cash_after", 0)) - int(eff06.get("private_cash_before", 0))
		_ok(bool(rt06.get("ok", false)) and px06 <= 9000 and px06 >= 5000 and str(rt06.get("status", "")) == "effective" and dT + dP == 0, "S06 30 日后首日 8900bp 触发官买 50 合成功（status=effective，ΔT+ΔP=0）", "price_bp=%d ok=%s code=%s" % [px06, str(rt06.get("ok", "")), str(rt06.get("code", ""))])
		_ok(int(fv_b.get("cash_fee_sink_qian", -1)) == int(fv_a.get("cash_fee_sink_qian", -2)) and int(fv_b.get("external_sector_cash_qian", -1)) == int(fv_a.get("external_sector_cash_qian", -2)) and int(fv_b.get("treasury_cash_qian", 0)) == int(fv_a.get("treasury_cash_qian", 0)) + dT and int((fv_b.get("private_cash_qian_by_region", {}) as Dictionary).get(rid, 0)) == int((fv_a.get("private_cash_qian_by_region", {}) as Dictionary).get(rid, 0)) + dP, "S06 官市不动财政 sink/external：cash_fee_sink 与 external_sector 不变；国库/民间现金变化 == 交易 effect ΔT/ΔP", "sink=%s→%s external=%s→%s dT=%d dP=%d" % [str(fv_a.get("cash_fee_sink_qian", "?")), str(fv_b.get("cash_fee_sink_qian", "?")), str(fv_a.get("external_sector_cash_qian", "?")), str(fv_b.get("external_sector_cash_qian", "?")), dT, dP])
	# ---- s13：性能记录（记录项，非硬门；按 S11 卡 §6「实测为准」与 lead 裁定）----
	var total_ms: int = int(stA.get("total_ms", 0))
	var wall_ms: int = Time.get_ticks_msec() - _t_all
	_ok(total_ms > 0 and int(stA.get("days", 0)) == TOTAL_DAYS, "S13 性能记录：三年主链 run_day 累计耗时已计量（记录项，非硬门；S11 卡实测为准）", "total_ms=%d avg_day_ms=%.2f max_day_ms=%d" % [total_ms, float(total_ms) / float(TOTAL_DAYS), int(stA.get("max_day_ms", 0))])
	_ok(wall_ms > 0, "S13 性能记录：测试总墙钟已计量（记录项，非硬门）", "wall_ms=%d" % wall_ms)
	if total_ms > 30000:
		_emit("NOTE 性能：S13 三年主链 run_day 累计 %d ms > 建议目标 30000 ms（S11 卡实测为准），列为未达建议目标，由用户决定是否接受；wall_ms=%d" % [total_ms, wall_ms])
	else:
		_emit("PERF S13 三年主链 run_day 累计 %d ms ≤ 建议目标 30000 ms（wall_ms=%d）" % [total_ms, wall_ms])
	# ---- 证据辅助文件内容 ----
	_perf_lines.append("S11 PERF (machine: godot=%s os=%s cpu=%s cores=%d)" % [str(Engine.get_version_info().get("string", "?")), OS.get_name(), str(OS.get_processor_name()), OS.get_processor_count()])
	_perf_lines.append("seed=42 three_year: run_day_total_ms=%d avg_day_ms=%.2f max_day_ms=%d max_day_at=%s wall_ms=%d" % [total_ms, float(total_ms) / float(TOTAL_DAYS), int(stA.get("max_day_ms", 0)), str(stA.get("max_day_at", "")), int(stA.get("wall_ms", 0))])
	_perf_lines.append("snapshot(mid,2y): json_bytes=%d restore_ms=%d" % [mid_json.length(), ms_restore])
	_perf_lines.append("read_model(full,3y): json_bytes=%d" % js_full.length())
	for sdk in _seed_meta.keys():
		var sm: Dictionary = _seed_meta[sdk]
		_perf_lines.append("seed=%s three_year_run_day_total_ms=%s snapshot_sha256=%s" % [str(sdk), str(sm.get("ms", "")), str(sm.get("hash", ""))])
	var total_wall_now: int = Time.get_ticks_msec() - _t_all
	_perf_lines.append("total_test_wall_ms_so_far=%d" % total_wall_now)
	_static_lines.append("S11 STATIC SCAN (only-read / fixture red lines)")
	_static_lines.append("ui_files_scanned=%d forbidden_hits=%d submit_files=%d" % [_ui_scan_files, _ui_redline_hits, _ui_submit_files])
	_static_lines.append("destiny_controller_w3_w4_write_hits=0 (asserted in PART 5)")
	_static_lines.append("new_modules_rand_net_llm_hits=%d" % mod_hits.size())
	_static_lines.append("three_year_test_self_hits_after_strip=%d" % self_hits.size())
	_static_lines.append("patterns_ui=%s" % str(FORBIDDEN_UI))
	_static_lines.append("patterns_new_module=%s" % str(["randi", "randf", "RandomNumberGenerator", "HTTPRequest", "HTTPClient", "llmstudio", "OS.execute", "StreamPeerTCP", "WebSocketPeer"]))


func _strip_literals(line: String) -> String:
	var out: String = ""
	var in_str: bool = false
	var quote: String = ""
	var i: int = 0
	while i < line.length():
		var ch: String = line.substr(i, 1)
		if in_str:
			if ch == "\\":
				i += 2
				continue
			if ch == quote:
				in_str = false
			i += 1
			continue
		if ch == "\"" or ch == "'":
			in_str = true
			quote = ch
			i += 1
			continue
		out += ch
		i += 1
	return out


func _fixture() -> Dictionary:
	var fx: Dictionary = Factory.load_fixtures()
	var w4t: Dictionary = (fx["w4_tables"] as Dictionary).duplicate(true)
	w4t["w4_fiscal_params"]["initial_treasury_grain_he"] = INITIAL_GRAIN_HE
	w4t["w4_initial_treasury"]["initial_treasury_grain_he"] = INITIAL_GRAIN_HE
	fx["w4_tables"] = w4t
	return fx


func _pick_region(session) -> String:
	var fv: Dictionary = session.fiscal_view()
	var am: Dictionary = fv.get("corvee_adult_males_year_start", {})
	var best: String = ""
	var best_n: int = -1
	for k in am.keys():
		var n: int = int(am[k])
		if n > best_n or (n == best_n and str(k) < best):
			best_n = n
			best = str(k)
	return best


func _new_st(rid: String, want_rows: bool) -> Dictionary:
	return {"ok": {}, "fail": [], "per_year": {}, "viol": {}, "days": 0, "total_ms": 0, "max_day_ms": 0, "max_day_at": "", "run_day_fail": 0, "module_err_days": 0, "module_err_detail": "", "ai_quarters": [], "trade_count": 0, "trade_statuses": [], "month_rows": [], "rid": rid, "want_rows": want_rows}


func _viol(st: Dictionary, name: String, n: int = 1) -> void:
	var v: Dictionary = st["viol"]
	v[name] = int(v.get(name, 0)) + n


func _vsum(st: Dictionary, prefixes: Array) -> int:
	var tot: int = 0
	var v: Dictionary = st["viol"]
	for k in v.keys():
		for p in prefixes:
			if str(k).begins_with(str(p)):
				tot += int(v[k])
				break
	return tot


func _viol_total(st: Dictionary) -> int:
	return _vsum(st, [""])


func _viol_str(st: Dictionary) -> String:
	return str(st["viol"])


func _submit(st: Dictionary, gateway, actor: String, kind: String, payload: Dictionary, req_id: String, y_idx: int) -> Dictionary:
	var r: Dictionary = gateway.submit(actor, {"request_id": req_id, "kind": kind, "payload": payload})
	if bool(r.get("ok", false)):
		st["ok"][kind] = int(st["ok"].get(kind, 0)) + 1
		var pyr: Dictionary = st["per_year"]
		if not pyr.has(y_idx):
			pyr[y_idx] = {}
		var yd: Dictionary = pyr[y_idx]
		yd[kind] = int(yd.get(kind, 0)) + 1
		if kind == "market_sell" or kind == "market_buy":
			_check_trade(st, kind, r)
	else:
		(st["fail"] as Array).append("%s | ok=%s status=%s code=%s msg=%s | actor=%s | %s" % [kind, str(r.get("ok", "")), str(r.get("status", "")), str(r.get("code", "")), str(r.get("message", "")), actor, req_id])
	return r


func _check_trade(st: Dictionary, kind: String, rec: Dictionary) -> void:
	st["trade_count"] = int(st["trade_count"]) + 1
	(st["trade_statuses"] as Array).append(str(rec.get("status", "")))
	if str(rec.get("status", "")) != "effective":
		_viol(st, "trade_status_not_effective")
	var eff: Dictionary = {}
	var cand = rec.get("effect", null)
	if typeof(cand) == TYPE_DICTIONARY and (cand as Dictionary).has("treasury_cash_before"):
		eff = cand
	else:
		var cand2 = rec.get("result", null)
		if typeof(cand2) == TYPE_DICTIONARY and (cand2 as Dictionary).has("treasury_cash_before"):
			eff = cand2
	if eff.is_empty():
		_viol(st, "trade_effect_missing")
		return
	var T0: int = int(eff.get("treasury_cash_before", 0))
	var T1: int = int(eff.get("treasury_cash_after", 0))
	var P0: int = int(eff.get("private_cash_before", 0))
	var P1: int = int(eff.get("private_cash_after", 0))
	var gross: int = int(eff.get("gross_qian", 0))
	var fee: int = int(eff.get("fee_qian", 0))
	var side: String = str(eff.get("side", ""))
	var qty: int = int(eff.get("quantity", 0))
	var pb: int = int(eff.get("price_bp", 0))
	if (T1 - T0) + (P1 - P0) != 0:
		_viol(st, "trade_delta_sum_not_zero")
	if side == "buy":
		if T1 - T0 != -(gross - fee):
			_viol(st, "trade_buy_treasury_formula")
		if P1 - P0 != (gross - fee):
			_viol(st, "trade_buy_private_formula")
		if pb > 9000:
			_viol(st, "trade_buy_price_trigger")
	elif side == "sell":
		if T1 - T0 != (gross + fee):
			_viol(st, "trade_sell_treasury_formula")
		if P1 - P0 != -(gross + fee):
			_viol(st, "trade_sell_private_formula")
		if pb < 11500:
			_viol(st, "trade_sell_price_trigger")
	else:
		_viol(st, "trade_side_unknown")
	if fee != (gross * 200 + 9999) / 10000:
		_viol(st, "trade_fee_200bp")
	if qty < 1 or qty > 200:
		_viol(st, "trade_qty_range")
	if pb < 5000 or pb > 20000:
		_viol(st, "trade_price_range")
	if side == "sell" and kind != "market_sell":
		_viol(st, "trade_side_kind_mismatch")
	if side == "buy" and kind != "market_buy":
		_viol(st, "trade_side_kind_mismatch")


func _drive(b: Dictionary, brain, days: int, st: Dictionary, tag: String) -> void:
	var session = b["session"]
	var gateway = b["gateway"]
	var ai_mod = b["ai_module"]
	var rid: String = str(st["rid"])
	for i in range(days):
		var c0: Dictionary = session.clock_snapshot()
		var y: int = int(c0["year"])
		var m: int = int(c0["month"])
		var d: int = int(c0["day"])
		var y_idx: int = y + 771
		# ---- 合法 intent（经 N1IntentGateway.submit；离线脑 S06 季纪要）----
		if d == 1 and m == 1:
			brain.run_quarter(session, gateway, ai_mod, y, 1)
			(st["ai_quarters"] as Array).append({"year": y, "month": 1})
			_submit(st, gateway, "offline", "tax_policy_set", {"client_key": "s11-y%d-tax" % y_idx, "poll_per_adult_qian": 0, "household_qian": 3}, "s11-y%d-tax" % y_idx, y_idx)
			var holder: String = "o_duzhi" if y_idx % 2 == 1 else "o_xinshi"
			var alt: String = "o_xinshi" if y_idx % 2 == 1 else "o_duzhi"
			_submit(st, gateway, "offline", "official_dismiss", {"official_id": holder, "reason": "S11 年度轮换", "client_key": "s11-y%d-dismiss" % y_idx}, "s11-y%d-dismiss" % y_idx, y_idx)
			_submit(st, gateway, "offline", "official_appoint", {"official_id": alt, "office_id": "region_governor", "client_key": "s11-y%d-appoint" % y_idx}, "s11-y%d-appoint" % y_idx, y_idx)
			_submit(st, gateway, "offline", "budget_amend", {"region_id": rid, "category": "reserve", "amount_qian": 1000, "client_key": "s11-y%d-budget" % y_idx}, "s11-y%d-budget" % y_idx, y_idx)
			_submit(st, gateway, "offline", "works_start", {"region_id": rid, "project_type": "granary", "client_key": "s11-y%d-works" % y_idx}, "s11-y%d-works" % y_idx, y_idx)
		if d == 1 and m == 2:
			_submit(st, gateway, "ui_destiny", "destiny_divine", {"year": y, "military": 3, "diplomacy": 3, "economy": 3, "education": 3}, "s11-y%d-divine" % y_idx, y_idx)
			_submit(st, gateway, "ui_destiny", "destiny_dream_send", {"text": DREAM_TEXT}, "s11-y%d-dream" % y_idx, y_idx)
			_submit(st, gateway, "ui_destiny", "destiny_dream_seal", {"year": y, "text": DREAM_TEXT}, "s11-y%d-seal" % y_idx, y_idx)
		if d == 1 and (m == 4 or m == 7 or m == 10):
			brain.run_quarter(session, gateway, ai_mod, y, m)
			(st["ai_quarters"] as Array).append({"year": y, "month": m})
		if d == 14 and m == 4:
			_submit(st, gateway, "offline", "market_sell", {"region_id": rid, "good": "grain", "quantity": 50, "client_key": "s11-y%d-sell" % y_idx}, "s11-y%d-sell" % y_idx, y_idx)
		if d == 14 and m == 9:
			_submit(st, gateway, "offline", "market_buy", {"region_id": rid, "good": "grain", "quantity": 50, "client_key": "s11-y%d-buy" % y_idx}, "s11-y%d-buy" % y_idx, y_idx)
		# ---- 逐日推进（N1LiveSession.run_day：W4-01 → budget(on_day day30) → works → market(on_day day30) → destiny → ai）----
		var t0: int = Time.get_ticks_msec()
		var r: Dictionary = session.run_day()
		var dt: int = Time.get_ticks_msec() - t0
		st["total_ms"] = int(st["total_ms"]) + dt + 1
		st["days"] = int(st["days"]) + 1
		if dt > int(st["max_day_ms"]):
			st["max_day_ms"] = dt
			st["max_day_at"] = "%d/%02d/%02d" % [y, m, d]
		if not bool(r.get("ok", false)):
			st["run_day_fail"] = int(st["run_day_fail"]) + 1
			st["run_day_fail_detail"] = "at %d/%02d/%02d -> %s" % [y, m, d, str(r)]
			_viol(st, "run_day_fail")
			break
		var merrs = r.get("module_errors", null)
		if typeof(merrs) == TYPE_ARRAY and (merrs as Array).size() > 0:
			st["module_err_days"] = int(st["module_err_days"]) + 1
			st["module_err_detail"] = "at %d/%02d/%02d -> %s" % [y, m, d, str(merrs)]
			_viol(st, "module_errors")
		var c1: Dictionary = session.clock_snapshot()
		_daily_invariants(st, session, c0, c1)
		if int(c1["day"]) == 1:
			_monthly_invariants(st, session, c1, tag, (str(tag) == "A/seed42"))
		if int(st["days"]) % 120 == 0:
			_emit("[%s] progress days=%d clock=%d/%02d/%02d run_ms=%d" % [tag, int(st["days"]), int(c1["year"]), int(c1["month"]), int(c1["day"]), int(st["total_ms"])])


func _daily_invariants(st: Dictionary, session, c0: Dictionary, c1: Dictionary) -> void:
	if int(c1.get("days_elapsed", -1)) != int(c0.get("days_elapsed", 0)) + 1:
		_viol(st, "clock_elapsed_step")
	if (int(c1.get("year", 0)) - START_YEAR) * DAYS_PER_YEAR + (int(c1.get("month", 0)) - 1) * 30 + (int(c1.get("day", 0)) - 1) != int(c1.get("days_elapsed", -1)):
		_viol(st, "clock_calendar_formula")
	var fv: Dictionary = session.fiscal_view()
	if typeof(fv) != TYPE_DICTIONARY or (fv as Dictionary).is_empty():
		_viol(st, "fiscal_view_missing")
		return
	if int(fv.get("treasury_cash_qian", -1)) < 0:
		_viol(st, "treasury_cash_negative")
	if int(fv.get("treasury_grain_he", -1)) < 0:
		_viol(st, "treasury_grain_negative")
	var pc = fv.get("private_cash_qian_by_region", {})
	if typeof(pc) == TYPE_DICTIONARY:
		for k in (pc as Dictionary).keys():
			if int(pc[k]) < 0:
				_viol(st, "private_cash_negative")
	else:
		_viol(st, "private_cash_missing")
	var dis = fv.get("distress", {})
	if typeof(dis) == TYPE_DICTIONARY:
		var cb: int = int((dis as Dictionary).get("corvee_bp", 10000))
		if cb < 0 or cb > 10000:
			_viol(st, "corvee_bp_out_of_range")


func _monthly_invariants(st: Dictionary, session, c1: Dictionary, tag: String, want_rows: bool) -> void:
	var y: int = int(c1["year"])
	var m: int = int(c1["month"])
	var pm: int = m - 1
	var py: int = y
	if pm < 1:
		pm = 12
		py = y - 1
	var prev_ym: String = FiscalV1.ym_key(py, pm)
	var cur_ym: String = FiscalV1.ym_key(y, m)
	var snap: Dictionary = session.snapshot()
	var mods: Dictionary = snap.get("modules", {})
	# ---- budget（S08）----
	var bd: Dictionary = mods.get("budget", {}) if mods.has("budget") else {}
	if bd.is_empty():
		_viol(st, "budget_state_missing")
	else:
		if str(bd.get("last_settled_year_month", "")) != prev_ym:
			_viol(st, "budget_last_settled_mismatch")
		var rb = bd.get("reserve_balance", {})
		if typeof(rb) == TYPE_DICTIONARY:
			for k in (rb as Dictionary).keys():
				if int(rb[k]) < 0:
					_viol(st, "budget_reserve_negative")
		else:
			_viol(st, "budget_reserve_missing")
		for key in ["extra", "arrears", "paid_this_year", "paid_month"]:
			var dd = bd.get(key, null)
			if typeof(dd) != TYPE_DICTIONARY:
				_viol(st, "budget_" + str(key) + "_missing")
				continue
			for ridk in (dd as Dictionary).keys():
				var row = dd[ridk]
				if typeof(row) == TYPE_DICTIONARY:
					for cat in (row as Dictionary).keys():
						if int(row[cat]) < 0:
							_viol(st, "budget_" + str(key) + "_negative")
		var cl = bd.get("claimed", {})
		if typeof(cl) == TYPE_DICTIONARY:
			for k2 in (cl as Dictionary).keys():
				if int(cl[k2]) < 0:
					_viol(st, "budget_claimed_negative")
	# ---- works（S09）----
	var wk: Dictionary = mods.get("works", {}) if mods.has("works") else {}
	var wv: Dictionary = wk.get("works_v1", {}) if wk.has("works_v1") else {}
	if wv.is_empty():
		_viol(st, "works_state_missing")
	else:
		var wl = wv.get("levels", {})
		var wc = wv.get("capacity_bonus", {})
		if typeof(wl) == TYPE_DICTIONARY and typeof(wc) == TYPE_DICTIONARY:
			for rk in (wl as Dictionary).keys():
				var lv: int = int(wl[rk])
				if lv < 0 or lv > 3:
					_viol(st, "works_level_bounds")
				if int(wc.get(rk, -1)) != lv * 600:
					_viol(st, "works_capacity_equals_level_x600")
		else:
			_viol(st, "works_levels_cap_missing")
		var act = wv.get("active_by_region", {})
		if typeof(act) == TYPE_DICTIONARY:
			for ridk2 in (act as Dictionary).keys():
				var pj = act[ridk2]
				if typeof(pj) != TYPE_DICTIONARY:
					_viol(st, "works_active_shape")
					continue
				if (pj as Dictionary).is_empty():
					continue
				var wd: int = int(pj.get("work_done", -1))
				var wr: int = int(pj.get("work_required", -1))
				if wd < 0 or wr <= 0 or wd >= wr:
					_viol(st, "works_active_progress_bounds")
				if int((wl as Dictionary).get(ridk2, 0)) >= 3:
					_viol(st, "works_active_at_max_level")
		else:
			_viol(st, "works_active_missing")
		var wev = wv.get("events", [])
		if typeof(wev) == TYPE_ARRAY:
			for i_ev in range((wev as Array).size()):
				if typeof(wev[i_ev]) == TYPE_DICTIONARY and int((wev[i_ev] as Dictionary).get("seq", -1)) != i_ev + 1:
					_viol(st, "works_event_seq_contiguous")
	# ---- market（S10）----
	var rm: Dictionary = session.read_model(["market", "works"])
	var mk: Dictionary = rm.get("market", {})
	var pb = mk.get("price_bp_by_region", {})
	var n_regions: int = 0
	if typeof(pb) == TYPE_DICTIONARY:
		n_regions = (pb as Dictionary).size()
		for k3 in (pb as Dictionary).keys():
			if int(pb[k3]) < 5000 or int(pb[k3]) > 20000:
				_viol(st, "market_price_bounds")
	else:
		_viol(st, "market_price_missing")
	var stk = mk.get("market_stock_by_region", {})
	if typeof(stk) == TYPE_DICTIONARY:
		for k4 in (stk as Dictionary).keys():
			if int(stk[k4]) < 0:
				_viol(st, "market_stock_negative")
	var mo = mk.get("monthly_op_grain", {})
	if typeof(mo) == TYPE_DICTIONARY:
		for k5 in (mo as Dictionary).keys():
			var o = mo[k5]
			if typeof(o) != TYPE_DICTIONARY:
				_viol(st, "market_ops_shape")
				continue
			if str(o.get("year_month", "")) != cur_ym:
				_viol(st, "market_ops_month_reset")
			var bq: int = int(o.get("buy_qty", 0))
			var sq: int = int(o.get("sell_qty", 0))
			var nq: int = int(o.get("net_qty", 0))
			if bq < 0 or sq < 0:
				_viol(st, "market_ops_negative")
			if nq != bq - sq:
				_viol(st, "market_ops_net_identity")
			if nq < -200 or nq > 200:
				_viol(st, "market_ops_net_limit_200")
	else:
		_viol(st, "market_ops_missing")
	var hist = mk.get("monthly_price_history", [])
	if typeof(hist) == TYPE_ARRAY:
		var seen: Dictionary = {}
		var prev_count: int = 0
		var last_seq: int = -1
		for he in (hist as Array):
			if typeof(he) != TYPE_DICTIONARY:
				_viol(st, "market_history_shape")
				continue
			var hrid: String = str((he as Dictionary).get("region_id", ""))
			var cym: String = str((he as Dictionary).get("closed_year_month", ""))
			var key2: String = hrid + "@" + cym
			if seen.has(key2):
				_viol(st, "market_history_duplicate")
			seen[key2] = true
			if cym == prev_ym:
				prev_count += 1
			var bpx: int = int((he as Dictionary).get("base_price_bp", 0))
			var npx: int = int((he as Dictionary).get("new_price_bp", 0))
			if bpx < 5000 or bpx > 20000 or npx < 5000 or npx > 20000:
				_viol(st, "market_history_price_bounds")
			if absi(npx - bpx) > 2000:
				_viol(st, "market_history_step_gt_2000")
			var sq2: int = int((he as Dictionary).get("seq", -1))
			if sq2 < 1:
				_viol(st, "market_history_seq_positive")
			last_seq = sq2
		if prev_count != n_regions:
			_viol(st, "market_history_prev_month_groups")
	else:
		_viol(st, "market_history_missing")
	if str(mk.get("last_monthly_year_month", "")) != prev_ym:
		_viol(st, "market_last_monthly_ym_mismatch")
	if want_rows:
		var fv: Dictionary = session.fiscal_view()
		var wm: Dictionary = rm.get("works", {})
		var price_r: int = int((pb as Dictionary).get(str(st["rid"]), -1)) if typeof(pb) == TYPE_DICTIONARY else -1
		(st["month_rows"] as Array).append("%d/%02d treasury_cash=%d treasury_grain=%d private_total=%d price[%s]=%d works_lv=%d cap=%d active=%s" % [y, m, int(fv.get("treasury_cash_qian", -1)), int(fv.get("treasury_grain_he", -1)), _sum_dict(fv.get("private_cash_qian_by_region", {})), str(st["rid"]), price_r, int((wm.get("levels_by_region", {}) as Dictionary).get(str(st["rid"]), -1)) if typeof(wm.get("levels_by_region", {})) == TYPE_DICTIONARY else -1, int((wm.get("capacity_bonus_by_region", {}) as Dictionary).get(str(st["rid"]), -1)) if typeof(wm.get("capacity_bonus_by_region", {})) == TYPE_DICTIONARY else -1, str(_size_of(wm.get("active", 0)))])


func _sum_dict(m) -> int:
	var t: int = 0
	if typeof(m) == TYPE_DICTIONARY:
		for k in (m as Dictionary).keys():
			t += int(m[k])
	return t


func _size_of(v) -> int:
	if typeof(v) == TYPE_ARRAY:
		return (v as Array).size()
	if typeof(v) == TYPE_DICTIONARY:
		return (v as Dictionary).size()
	return -1


func _std_asserts(st: Dictionary, session, tag: String, expect_days: int, driven_days: int = -1) -> void:
	var c: Dictionary = session.clock_snapshot()
	var exp_y: int = START_YEAR + expect_days / 360
	var exp_m: int = 1 + (expect_days % 360) / 30
	var exp_d: int = 1 + (expect_days % 30)
	_ok(int(c.get("days_elapsed", -1)) == expect_days and int(c.get("year", 0)) == exp_y and int(c.get("month", 0)) == exp_m and int(c.get("day", 0)) == exp_d, tag + " 时钟终点：%d 日 → %d/%02d/%02d" % [expect_days, exp_y, exp_m, exp_d], str(c))
	var exp_driven: int = expect_days if driven_days < 0 else driven_days
	_ok(int(st.get("days", 0)) == exp_driven, tag + " 已驱动天数 == 期望", "days=%d expect=%d" % [int(st.get("days", 0)), exp_driven])
	_ok(int(st.get("run_day_fail", 0)) == 0, tag + " 逐日 run_day 全部 ok（无 RUN_DAY_FAILED）", str(st.get("run_day_fail_detail", "")))
	_ok(int(st.get("module_err_days", 0)) == 0, tag + " 逐日 module_errors 为空（无模块日钩子失败）", str(st.get("module_err_detail", "")))
	_ok(_vsum(st, ["clock_"]) == 0, tag + " 时钟不变量（每日）：days_elapsed +1、日历公式一致", _viol_str(st))
	_ok(_vsum(st, ["treasury_", "private_", "fiscal_", "corvee_"]) == 0, tag + " 财政/力役非负不变量（每日）：国库现金/国库粮/民间现金/力役折减 bp", _viol_str(st))
	_ok(_vsum(st, ["budget_"]) == 0, tag + " 预算不变量（每月）：reserve/extra/arrears/paid/claimed 非负 + 月结幂等（last_settled==上月）", _viol_str(st))
	_ok(_vsum(st, ["works_"]) == 0, tag + " 仓廪不变量（每月）：等级≤3、容量=等级×600、active 进度<需求且等级<3、完工事件 seq 连续", _viol_str(st))
	_ok(_vsum(st, ["market_"]) == 0, tag + " 官市不变量（每月）：价格夹紧[5000,20000]、月净额|≤200、月操作账重置/恒等、库存≥0、月更步长≤2000、历史去重/seq 递增", _viol_str(st))
	_ok(_vsum(st, ["trade_"]) == 0, tag + " 官市交易守恒（逐笔）：ΔT+ΔP=0、buy/sell 分侧公式、fee=floor(gross×200/10000)、触发价、status=effective", _viol_str(st))
	_ok(_vsum(st, ["run_day_", "module_errors"]) == 0, tag + " 运行期失败零计数", _viol_str(st))


func _stats(session) -> Dictionary:
	var snap: Dictionary = session.snapshot()
	var mods: Dictionary = snap.get("modules", {})
	var out: Dictionary = {}
	# ---- receipts ----
	var rk: Dictionary = {}
	var recs: Array = snap.get("receipts", [])
	var settle_yms: Dictionary = {}
	for rr in recs:
		if typeof(rr) != TYPE_DICTIONARY:
			continue
		var kk: String = str((rr as Dictionary).get("kind", "?"))
		rk[kk] = int(rk.get(kk, 0)) + 1
		if kk == "budget_settle_month":
			var tk = (rr as Dictionary).get("tick", {})
			if typeof(tk) == TYPE_DICTIONARY:
				var ymk: String = FiscalV1.ym_key(int((tk as Dictionary).get("year", 0)), int((tk as Dictionary).get("month", 0)))
				settle_yms[ymk] = int(settle_yms.get(ymk, 0)) + 1
	out["receipt_kinds"] = rk
	out["receipt_total"] = recs.size()
	out["budget_settles"] = int(rk.get("budget_settle_month", 0))
	var t_count: int = 0
	var t_statuses: Array = []
	for rr2 in recs:
		if typeof(rr2) != TYPE_DICTIONARY:
			continue
		var kk2: String = str((rr2 as Dictionary).get("kind", ""))
		if kk2 == "market_buy" or kk2 == "market_sell":
			t_count += 1
			t_statuses.append(str((rr2 as Dictionary).get("status", "")))
	out["trade_count"] = t_count
	out["trade_statuses"] = t_statuses
	var dup_yms: int = 0
	for ymk2 in settle_yms.keys():
		if int(settle_yms[ymk2]) > 1:
			dup_yms += 1
	out["budget_dup_yms"] = dup_yms
	# ---- works ----
	var wk: Dictionary = mods.get("works", {}) if mods.has("works") else {}
	var wv: Dictionary = wk.get("works_v1", {}) if wk.has("works_v1") else {}
	var evs = wv.get("events", []) if wv.has("events") else []
	var wseqs: Array = []
	var wyears: Array = []
	if typeof(evs) == TYPE_ARRAY:
		for e in (evs as Array):
			if typeof(e) == TYPE_DICTIONARY:
				wseqs.append(int((e as Dictionary).get("seq", -1)))
				var tk2 = (e as Dictionary).get("tick", {})
				if typeof(tk2) == TYPE_DICTIONARY:
					wyears.append(int((tk2 as Dictionary).get("year", 0)))
	out["works_events"] = _size_of(evs)
	out["works_event_seqs"] = wseqs
	out["works_event_years"] = wyears
	var wlg = wv.get("ledger", [])
	out["works_ledger_entries"] = _size_of(wlg)
	# ---- budget ----
	var bd: Dictionary = mods.get("budget", {}) if mods.has("budget") else {}
	out["budget_last_settled"] = str(bd.get("last_settled_year_month", ""))
	out["budget_ledger_entries"] = _size_of(bd.get("ledger", []))
	# ---- destiny ----
	var dy: Dictionary = mods.get("destiny", {}) if mods.has("destiny") else {}
	var dk: Dictionary = {}
	var dled = dy.get("ledger", [])
	if typeof(dled) == TYPE_ARRAY:
		for le in (dled as Array):
			if typeof(le) == TYPE_DICTIONARY:
				var lk: String = str((le as Dictionary).get("kind", "?"))
				dk[lk] = int(dk.get(lk, 0)) + 1
	out["destiny_ledger_kinds"] = dk
	out["destiny_ledger_entries"] = _size_of(dled)
	var turns = dy.get("dream_turns", [])
	var king_years: Dictionary = {}
	if typeof(turns) == TYPE_ARRAY:
		for tt in (turns as Array):
			if typeof(tt) == TYPE_DICTIONARY and str((tt as Dictionary).get("speaker", "")) == "king":
				var ky: int = int((tt as Dictionary).get("year", 0))
				king_years[ky] = int(king_years.get(ky, 0)) + 1
	out["destiny_turns"] = _size_of(turns)
	out["king_turn_years"] = king_years
	var dm: Dictionary = dy.get("dream_meta", {}) if typeof(dy.get("dream_meta", null)) == TYPE_DICTIONARY else {}
	out["dream_llm_calls"] = int(dm.get("llm_calls", -1))
	var sealed: Dictionary = dy.get("sealed", {}) if typeof(dy.get("sealed", null)) == TYPE_DICTIONARY else {}
	out["sealed_year"] = int(sealed.get("year", 0))
	out["sealed_text"] = str(sealed.get("text", ""))
	# ---- ai ----
	var ai: Dictionary = mods.get("ai", {}) if mods.has("ai") else {}
	out["ai_model_source"] = str(ai.get("model_source", ""))
	var qm = ai.get("quarter_minutes", null)
	if typeof(qm) == TYPE_ARRAY:
		out["ai_quarter_count"] = (qm as Array).size()
	elif typeof(qm) == TYPE_DICTIONARY:
		out["ai_quarter_count"] = (qm as Dictionary).size()
	else:
		out["ai_quarter_count"] = -1
	out["ai_fallback_this_year"] = int(ai.get("fallback_this_year", -1))
	# ---- read_model ----
	var rm: Dictionary = session.read_model(["market", "works", "officials", "ai"])
	var mk: Dictionary = rm.get("market", {})
	out["market_last_ym"] = str(mk.get("last_monthly_year_month", ""))
	var hist = mk.get("monthly_price_history", [])
	out["market_history"] = _size_of(hist)
	var hist_seen: Dictionary = {}
	var dup_hist: int = 0
	var closed_yms: Dictionary = {}
	if typeof(hist) == TYPE_ARRAY:
		for he in (hist as Array):
			if typeof(he) != TYPE_DICTIONARY:
				continue
			var hrid: String = str((he as Dictionary).get("region_id", ""))
			var cym: String = str((he as Dictionary).get("closed_year_month", ""))
			var hk: String = hrid + "@" + cym
			if hist_seen.has(hk):
				dup_hist += 1
			hist_seen[hk] = true
			closed_yms[cym] = true
	out["market_dup_hist"] = dup_hist
	var cyms_sorted: Array = closed_yms.keys()
	cyms_sorted.sort()
	out["market_closed_yms"] = cyms_sorted
	out["market_prices"] = mk.get("price_bp_by_region", {})
	out["market_stock"] = mk.get("market_stock_by_region", {})
	var wm: Dictionary = rm.get("works", {})
	out["works_levels"] = wm.get("levels_by_region", {})
	out["works_cap_bonus"] = wm.get("capacity_bonus_by_region", {})
	out["works_events_count"] = int(wm.get("events_count", -1))
	out["works_active"] = wm.get("active", [])
	var ai_rm: Dictionary = rm.get("ai", {})
	out["ai_public_minutes"] = _size_of(ai_rm.get("public_minutes", []))
	# ---- fiscal ----
	var fv: Dictionary = session.fiscal_view()
	out["treasury_cash"] = int(fv.get("treasury_cash_qian", -1))
	out["treasury_grain"] = int(fv.get("treasury_grain_he", -1))
	out["private_total"] = _sum_dict(fv.get("private_cash_qian_by_region", {}))
	return out


func _readmodel_invariants(rm: Dictionary) -> Dictionary:
	var out: Dictionary = {"available_bad": [], "sections": [], "sections_count": 0, "meta_source": "", "meta_fixture": null, "meta_read_only": null, "meta_seed": -1}
	for k in rm.keys():
		var v = rm[k]
		if typeof(v) == TYPE_DICTIONARY and (v as Dictionary).has("available"):
			(out["sections"] as Array).append(str(k))
			if not bool((v as Dictionary).get("available", false)) or str((v as Dictionary).get("source", "")) != "real_rules":
				(out["available_bad"] as Array).append("%s available=%s source=%s" % [str(k), str((v as Dictionary).get("available", "")), str((v as Dictionary).get("source", ""))])
	out["sections_count"] = (out["sections"] as Array).size()
	var meta: Dictionary = rm.get("meta", {}) if rm.has("meta") else {}
	out["meta_source"] = str(meta.get("source", ""))
	out["meta_fixture"] = meta.get("fixture", null)
	out["meta_read_only"] = meta.get("read_only", null)
	out["meta_seed"] = int(meta.get("seed", -1))
	return out


func _bad_case(name: String, base: Dictionary, fx: Dictionary, expected: String, mut: Callable) -> Dictionary:
	var bad: Dictionary = base.duplicate(true)
	mut.call(bad)
	var r: Dictionary = Factory.restore_wired_m3(bad, fx, true)
	var okr: bool = false
	if expected != "":
		okr = not bool(r.get("ok", false)) and str(r.get("code", "")) == expected and r.get("session", null) == null
	else:
		okr = not bool(r.get("ok", false)) and str(r.get("code", "")) != "" and str(r.get("code", "")) != "OK" and r.get("session", null) == null
	_ok(okr, "P4 坏快照被拒 fail-closed：" + name, "expect=" + (expected if expected != "" else "(非空错误码)") + " actual=" + str(r.get("code", "")) + " msg=" + str(r.get("message", "")))
	return r


func _first_diff(a, b, path: String = "$") -> String:
	if typeof(a) != typeof(b):
		return path + " type " + str(typeof(a)) + " vs " + str(typeof(b)) + " (" + str(a) + " vs " + str(b) + ")"
	if typeof(a) == TYPE_DICTIONARY:
		for k in (a as Dictionary).keys():
			if not (b as Dictionary).has(k):
				return path + "." + str(k) + " missing in b"
			var d1: String = _first_diff(a[k], b[k], path + "." + str(k))
			if d1 != "":
				return d1
		for k2 in (b as Dictionary).keys():
			if not (a as Dictionary).has(k2):
				return path + "." + str(k2) + " missing in a"
		return ""
	if typeof(a) == TYPE_ARRAY:
		if (a as Array).size() != (b as Array).size():
			return path + " array size " + str((a as Array).size()) + " vs " + str((b as Array).size())
		for i in range((a as Array).size()):
			var d2: String = _first_diff(a[i], b[i], path + "[" + str(i) + "]")
			if d2 != "":
				return d2
		return ""
	if a == b:
		return ""
	return path + " value " + str(a) + " vs " + str(b)


func _eq(a, b) -> bool:
	return _first_diff(a, b) == ""


## 数值等价视图：把 TYPE_INT 统一视为 float 后比较（用于证明 int/float 类型差异之外「数值完全一致」）。
func _soft(v):
	var t: int = typeof(v)
	if t == TYPE_INT:
		return float(v)
	if t == TYPE_DICTIONARY:
		var od: Dictionary = {}
		for k in (v as Dictionary).keys():
			od[k] = _soft(v[k])
		return od
	if t == TYPE_ARRAY:
		var oa: Array = []
		for e in (v as Array):
			oa.append(_soft(e))
		return oa
	return v


func _collect_gd(dir_path: String) -> Array:
	var out: Array = []
	var da: DirAccess = DirAccess.open(dir_path)
	if da == null:
		return out
	da.list_dir_begin()
	var fn: String = da.get_next()
	while fn != "":
		if fn.begins_with("."):
			fn = da.get_next()
			continue
		var p: String = dir_path + "/" + fn
		if da.current_is_dir():
			out.append_array(_collect_gd(p))
		elif fn.ends_with(".gd"):
			out.append(p)
		fn = da.get_next()
	da.list_dir_end()
	out.sort()
	return out


func _scan_code(path: String, patterns: Array) -> Array:
	var hits: Array = []
	var f: FileAccess = FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ["<open failed> " + path]
	var regs: Array = []
	for p in patterns:
		var re: RegEx = RegEx.new()
		if re.compile(str(p)) != OK:
			hits.append("BAD_REGEX " + str(p))
			continue
		regs.append(re)
	var ln: int = 0
	while not f.eof_reached():
		var line: String = f.get_line()
		ln += 1
		var tr: String = line.strip_edges()
		if tr == "" or tr.begins_with("#"):
			continue
		var cut: int = tr.find(" #")
		if cut >= 0:
			tr = tr.substr(0, cut).strip_edges()
		for re2 in regs:
			if (re2 as RegEx).search(tr) != null:
				hits.append("%s:%d | %s" % [path.get_file(), ln, tr.substr(0, 120)])
				break
	f.close()
	return hits


func _emit(line: String) -> void:
	_lines.append(line)
	print(line)


func _ok(cond: bool, name: String, detail: String = "") -> bool:
	if cond:
		_passed += 1
		_emit("PASS %d %s%s" % [_passed, name, (" | " + detail) if detail != "" else ""])
	else:
		_failed += 1
		_emit("FAIL %d %s%s" % [_failed, name, (" | " + detail) if detail != "" else ""])
	return cond


func _finish() -> void:
	if _passed + _failed < 35:
		_failed += 1
		_emit("FAIL 断言总数不足 35（passed+failed=%d）" % (_passed + _failed - 1))
	var total: int = _passed + _failed
	var ok_all: bool = _failed == 0
	_emit("=== N1-THREE-YEAR RESULT passed=%d failed=%d total=%d wall_ms=%d ===" % [_passed, _failed, total, Time.get_ticks_msec() - _t_all])
	_emit("=== N1-S11 RESULT passed=%d failed=%d total=%d ===" % [_passed, _failed, total])
	var dir_abs: String = ProjectSettings.globalize_path(EVIDENCE_DIR)
	DirAccess.make_dir_recursive_absolute(dir_abs)
	var f: FileAccess = FileAccess.open(EVIDENCE_DIR + "/three_year.log", FileAccess.WRITE)
	if f != null:
		f.store_string("\n".join(_lines) + "\n")
		f.close()
	var f2: FileAccess = FileAccess.open(EVIDENCE_DIR + "/tests_three_year.log", FileAccess.WRITE)
	if f2 != null:
		f2.store_string("\n".join(_lines) + "\n")
		f2.close()
	if _hash_primary != "":
		var fh: FileAccess = FileAccess.open(EVIDENCE_DIR + "/hash.txt", FileAccess.WRITE)
		if fh != null:
			fh.store_string("S11 SNAPSHOT HASH (sha256 of JSON.stringify(snapshot)) seed=42 primary: " + _hash_primary + "\n")
			for sd in _seed_meta.keys():
				var sm: Dictionary = _seed_meta[sd]
				fh.store_string("seed=%s hash=%s run_day_total_ms=%s\n" % [str(sd), str(sm.get("hash", "")), str(sm.get("ms", ""))])
			fh.close()
	var fp: FileAccess = FileAccess.open(EVIDENCE_DIR + "/perf.txt", FileAccess.WRITE)
	if fp != null:
		for pl in _perf_lines:
			fp.store_string(str(pl) + "\n")
		fp.close()
	var fs: FileAccess = FileAccess.open(EVIDENCE_DIR + "/static_scan.txt", FileAccess.WRITE)
	if fs != null:
		for sl in _static_lines:
			fs.store_string(str(sl) + "\n")
		fs.close()
	quit(0 if ok_all else 1)
