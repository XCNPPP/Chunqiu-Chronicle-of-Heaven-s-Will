extends RefCounted
## N1 日推进器。固定阶段顺序；每个工作包只在对应阶段挂处理器，不由各系统各推各的钟。
## 每“日”：8 个阶段依次执行 → 时钟推进一天。阶段看到的是当日（推进前）的日期与边界标记。

const ValueUtils = preload("res://godot/scripts/core/value_utils.gd")

const STAGES := [
	"production",       # 1 生产：田、畜、工、矿等
	"consumption",      # 2 消耗：口粮、种子、饲料、役畜等
	"disaster",         # 3 灾害：天气、虫害、疫病、火灾等
	"finance",          # 4 财政：赋税、支出、库银、俸禄等
	"officials",        # 5 官员：任免、考绩、贪墨、执行偏差等（主要按季/月）
	"ai_decision",      # 6 AI 国君：年度/季度议政、调整国策包
	"settlement",       # 7 结算：仓储损耗、账实、资金/物资过账
	"minutes",          # 8 纪要：季末/岁末议政纪要、史册与批评
]

var _rules: RefCounted
var _handlers: Dictionary = {}  # stage(String) -> Callable(rules, context) -> Variant
var _days_run: int = 0


func _init(rules: RefCounted) -> void:
	_rules = rules


func register_stage(stage: String, handler: Callable) -> Dictionary:
	if not STAGES.has(stage):
		return {"ok": false, "error": "未知 tick 阶段：%s" % stage}
	if not handler.is_valid():
		return {"ok": false, "error": "阶段处理器无效"}
	_handlers[stage] = handler
	return {"ok": true, "error": ""}


func clear_stage(stage: String) -> void:
	_handlers.erase(stage)


func days_run() -> int:
	return _days_run


func _context(clock: Dictionary) -> Dictionary:
	var m: int = int(clock["month"])
	var d: int = int(clock["day"])
	return {
		"clock": clock.duplicate(true),
		"is_month_end": d == 30,
		"is_season_end": d == 30 and m % 3 == 0,
		"is_year_end": m == 12 and d == 30,
	}


## 推进一个游戏日。任何阶段返回 {"ok": false, ...} 时中止且不推进时钟。
func run_day() -> Dictionary:
	var before: Dictionary = _rules.clock_snapshot()
	if bool(before.get("finished", false)):
		return {"ok": false, "error": "本局已结束：不能推进", "days_run": _days_run}
	var ctx: Dictionary = _context(before)
	for stage in STAGES:
		if _handlers.has(stage):
			var handler: Callable = _handlers[stage]
			var result: Variant = handler.call(_rules, ctx)
			if typeof(result) == TYPE_DICTIONARY and not bool((result as Dictionary).get("ok", true)):
				return {
					"ok": false,
					"error": "阶段 %s 返回失败" % stage,
					"stage": stage,
					"detail": (result as Dictionary).duplicate(true),
					"days_run": _days_run,
				}
	var advance: Dictionary = _rules.advance_clock_day()
	if not bool(advance.get("ok", false)):
		return {"ok": false, "error": str(advance.get("error", "时钟推进失败")), "days_run": _days_run}
	_days_run += 1
	return {
		"ok": true,
		"error": "",
		"day": before,
		"clock": advance["clock"],
		"month_changed": advance["month_changed"],
		"season_changed": advance["season_changed"],
		"quarter_changed": advance["quarter_changed"],
		"year_finished": advance["year_finished"],
		"completed_year": advance["completed_year"],
		"run_finished": advance["run_finished"],
		"stages": STAGES.duplicate(),
		"days_run": _days_run,
	}


func run_days(count: int) -> Dictionary:
	if count < 0:
		return {"ok": false, "error": "count 不能为负数", "days_run": 0}
	var ran: int = 0
	var years_finished: int = 0
	for i in range(count):
		var r: Dictionary = run_day()
		if not bool(r.get("ok", false)):
			return {
				"ok": false,
				"error": str(r.get("error", "推进失败")),
				"days_run": ran,
				"years_finished": years_finished,
				"clock": _rules.clock_snapshot(),
			}
		ran += 1
		if bool(r.get("year_finished", false)):
			years_finished += 1
	return {
		"ok": true,
		"error": "",
		"days_run": ran,
		"years_finished": years_finished,
		"clock": _rules.clock_snapshot(),
		"finished": bool(_rules.clock_snapshot().get("finished", false)),
	}


## 推进 N 个完整年（以跨过岁末的最后一天为一年完成）。到终年即停，不越过终局。
func run_years(count: int) -> Dictionary:
	if count < 0:
		return {"ok": false, "error": "count 不能为负数", "days_run": 0, "years_completed": 0}
	var ran: int = 0
	var years_completed: int = 0
	while years_completed < count:
		if bool(_rules.clock_snapshot().get("finished", false)):
			break
		var r: Dictionary = run_day()
		if not bool(r.get("ok", false)):
			return {
				"ok": false,
				"error": str(r.get("error", "推进失败")),
				"days_run": ran,
				"years_completed": years_completed,
				"clock": _rules.clock_snapshot(),
			}
		ran += 1
		if bool(r.get("year_finished", false)):
			years_completed += 1
	return {
		"ok": true,
		"error": "",
		"days_run": ran,
		"years_completed": years_completed,
		"clock": _rules.clock_snapshot(),
		"finished": bool(_rules.clock_snapshot().get("finished", false)),
		"finished_early": years_completed < count,
	}
