extends RefCounted
## N1 游戏日历：固定一年 12 月 × 30 日 = 360 日，四季各 3 月。
## 这是游戏化农时历，不是历史真实历法；真实历法换算留给表现层以后考虑。

const ValueUtils = preload("res://godot/scripts/core/value_utils.gd")

const DAYS_PER_MONTH := 30
const MONTHS_PER_YEAR := 12
const DAYS_PER_YEAR := 360
const SEASONS := ["春", "夏", "秋", "冬"]
const SEASON_MONTH_NAMES := ["孟", "仲", "季"]

var start_year: int = -770
var end_year: int = -768
var year: int = -770
var month: int = 1
var day: int = 1
var days_elapsed: int = 0
var finished: bool = false


func _init(p_start_year: int = -770, p_end_year: int = -768) -> void:
	# 若初始值非法，保留可构造性但让调用方通过 validate_config 先拒绝。
	start_year = p_start_year
	end_year = p_end_year
	reset()


static func validate_config(clock_config: Dictionary) -> Dictionary:
	if typeof(clock_config) != TYPE_DICTIONARY:
		return {"ok": false, "error": "时钟配置必须是字典"}
	for key in ["start_year", "end_year"]:
		if not clock_config.has(key) or not ValueUtils.is_integral(clock_config[key]):
			return {"ok": false, "error": "时钟配置 %s 必须为整数" % key}
	var sy: int = int(clock_config["start_year"])
	var ey: int = int(clock_config["end_year"])
	if sy > ey:
		return {"ok": false, "error": "start_year 不能大于 end_year"}
	if abs(sy) > 100000 or abs(ey) > 100000:
		return {"ok": false, "error": "年份超出允许范围（±100000）"}
	for key in ["days_per_month", "months_per_year"]:
		if clock_config.has(key) and not ValueUtils.is_integral(clock_config[key]):
			return {"ok": false, "error": "时钟配置 %s 必须为整数" % key}
	if clock_config.has("days_per_month") and int(clock_config["days_per_month"]) != DAYS_PER_MONTH:
		return {"ok": false, "error": "W1 历法固定为每月 30 日"}
	if clock_config.has("months_per_year") and int(clock_config["months_per_year"]) != MONTHS_PER_YEAR:
		return {"ok": false, "error": "W1 历法固定为每年 12 月"}
	return {"ok": true, "error": "", "start_year": sy, "end_year": ey}


func reset() -> void:
	year = start_year
	month = 1
	day = 1
	days_elapsed = 0
	finished = false


func total_days() -> int:
	return (end_year - start_year + 1) * DAYS_PER_YEAR


func is_finished() -> bool:
	return finished


func season_index() -> int:
	return int((month - 1) / 3)  # 0=春 1=夏 2=秋 3=冬


func season() -> String:
	return SEASONS[season_index()]


func season_month_index() -> int:
	return ((month - 1) % 3) + 1  # 1=孟 2=仲 3=季


func season_month_name() -> String:
	return SEASON_MONTH_NAMES[season_month_index() - 1]


func snapshot() -> Dictionary:
	return {
		"start_year": start_year,
		"end_year": end_year,
		"year": year,
		"month": month,
		"day": day,
		"days_elapsed": days_elapsed,
		"finished": finished,
	}


## 把时钟推进一个“日”。返回本日完成前后的事件标记。
## 语义：year/month/day 始终指向“下一天”；日期推进过最后一天时 finished=true。
func advance_one_day() -> Dictionary:
	if finished:
		return {"ok": false, "error": "本局已结束：不能推进"}
	var before: Dictionary = snapshot()
	var completed_year: int = year
	var completed_month: int = month
	var month_changed: bool = false
	var season_changed: bool = false
	var quarter_changed: bool = false
	var year_finished: bool = false
	var run_finished: bool = false

	if day < DAYS_PER_MONTH:
		day += 1
	else:
		day = 1
		month_changed = true
		if completed_month % 3 == 0:
			season_changed = true
			quarter_changed = true
		if completed_month == MONTHS_PER_YEAR:
			month = 1
			year_finished = true
			year += 1
			if year > end_year:
				run_finished = true
				finished = true
		else:
			month = completed_month + 1

	days_elapsed += 1
	return {
		"ok": true,
		"error": "",
		"before": before,
		"clock": snapshot(),
		"month_changed": month_changed,
		"season_changed": season_changed,
		"quarter_changed": quarter_changed,
		"year_changed": year_finished,
		"year_finished": year_finished,
		"completed_year": completed_year,
		"run_finished": run_finished,
	}


## 从存档字典恢复。任何非法日期/进度组合都拒绝，且不改动当前对象。
func restore(data: Dictionary) -> Dictionary:
	if typeof(data) != TYPE_DICTIONARY:
		return {"ok": false, "error": "clock 必须是字典"}
	for key in ["start_year", "end_year", "year", "month", "day", "days_elapsed"]:
		if not data.has(key) or not ValueUtils.is_integral(data[key]):
			return {"ok": false, "error": "clock.%s 必须为整数" % key}
	if typeof(data.get("finished", null)) != TYPE_BOOL:
		return {"ok": false, "error": "clock.finished 必须为布尔值"}
	var sy: int = int(data["start_year"])
	var ey: int = int(data["end_year"])
	var y: int = int(data["year"])
	var m: int = int(data["month"])
	var d: int = int(data["day"])
	var elapsed: int = int(data["days_elapsed"])
	var fin: bool = bool(data["finished"])
	if sy > ey:
		return {"ok": false, "error": "clock.start_year 大于 end_year"}
	if m < 1 or m > MONTHS_PER_YEAR or d < 1 or d > DAYS_PER_MONTH:
		return {"ok": false, "error": "clock 月/日越界"}
	var total: int = (ey - sy + 1) * DAYS_PER_YEAR
	if elapsed < 0 or elapsed > total:
		return {"ok": false, "error": "clock.days_elapsed 越界"}
	var exp_year: int = sy + int(elapsed / DAYS_PER_YEAR)
	var rem: int = elapsed % DAYS_PER_YEAR
	var exp_month: int = int(rem / DAYS_PER_MONTH) + 1
	var exp_day: int = (rem % DAYS_PER_MONTH) + 1
	if y != exp_year or m != exp_month or d != exp_day:
		return {"ok": false, "error": "clock 日期与 days_elapsed 不一致"}
	if fin != (elapsed == total):
		return {"ok": false, "error": "clock.finished 与 days_elapsed 不一致"}
	if sy != start_year or ey != end_year:
		return {"ok": false, "error": "clock 起止年份与当前运行不一致"}

	year = y
	month = m
	day = d
	days_elapsed = elapsed
	finished = fin
	return {"ok": true, "error": ""}
