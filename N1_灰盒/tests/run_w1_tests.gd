extends SceneTree
## N1 · W1 自动测试。运行：
##   Godot --headless --path <N1_灰盒> --script res://tests/run_w1_tests.gd
## 测试只使用 user://n1_greybox_test_* 临时存档，结束即清理，不碰正式存档。

const Helpers = preload("res://tests/w1_test_helpers.gd")
const ValueUtils = preload("res://godot/scripts/core/value_utils.gd")
const GameClock = preload("res://godot/scripts/core/game_clock.gd")
const RngStreams = preload("res://godot/scripts/core/rng_streams.gd")
const StateStore = preload("res://godot/scripts/core/state_store.gd")
const DataCatalog = preload("res://godot/scripts/core/data_catalog.gd")
const RulesCore = preload("res://godot/scripts/core/rules_core.gd")
const TickEngine = preload("res://godot/scripts/core/tick_engine.gd")
const SaveStore = preload("res://godot/scripts/core/save_store.gd")

const SCHEMA_KEYS := [
	"state", "effect_record", "decision_record", "region", "plot", "crop", "livestock",
	"good", "project", "office", "official", "policy_atom", "event", "minutes",
]

var _passed: int = 0
var _failed: int = 0
var _group: String = ""


func _initialize() -> void:
	print("== N1 · W1 自动测试 ==")
	_test_catalog()
	_test_clock()
	_test_rng()
	_test_effects()
	_test_tick_engine()
	_test_save_store()
	_test_canonical_empty_years()
	print("")
	print("== W1 合计：%d 通过，%d 失败 ==" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)


func _begin(name: String) -> void:
	_group = name
	print("\n[%s]" % name)


func _check(ok: bool, label: String, detail: String = "") -> void:
	if ok:
		_passed += 1
		print("  PASS  %s" % label)
	else:
		_failed += 1
		print("  FAIL  %s%s" % [label, (" — " + detail) if detail != "" else ""])


func _check_rejected(result: Dictionary, label: String, contains: String = "") -> void:
	var ok: bool = not bool(result.get("ok", false))
	var detail: String = str(result.get("error", ""))
	if contains != "":
		ok = ok and detail.contains(contains)
	_check(ok, label, "结果=%s" % str(result))


func _core(seed_v: int = 42, raw_registry: Dictionary = {}) -> RefCounted:
	var registry: Dictionary = raw_registry if not raw_registry.is_empty() else Helpers.test_registry()
	var created: Dictionary = RulesCore.create(seed_v, Helpers.clock_cfg(), registry, "TEST")
	if not bool(created.get("ok", false)):
		_check(false, "测试夹具创建 RulesCore", str(created))
		return null
	return created["rules"]


# ---------------------------------------------------------------- 数据契约

func _test_catalog() -> void:
	_begin("数据契约 / schema")
	var clk: Dictionary = DataCatalog.load_clock_config()
	_check(bool(clk.get("ok", false)) and int(clk["data"]["start_year"]) == -770 and int(clk["data"]["end_year"]) == -768, "clock.json 读取且起止年份正确")
	var reg: Dictionary = DataCatalog.load_state_registry()
	_check(bool(reg.get("ok", false)) and typeof(reg["data"].get("resources", null)) == TYPE_DICTIONARY and (reg["data"]["resources"] as Dictionary).is_empty(), "state_buckets.json 读取（W1 官方注册表为空，等待 W3–W5 填键）")
	var man: Dictionary = DataCatalog.load_schema_manifest()
	_check(bool(man.get("ok", false)) and (man["data"]["schemas"] as Dictionary).size() == 14, "schema manifest 登记 14 份契约")
	var samples: Dictionary = Helpers.valid_samples()
	for key in SCHEMA_KEYS:
		var sr: Dictionary = DataCatalog.load_schema(key)
		var ok_file: bool = bool(sr.get("ok", false))
		var result: Dictionary = DataCatalog.validate(key, samples.get(key, null))
		_check(ok_file and bool(result.get("ok", false)), "合法样本通过 %s" % key, str(result.get("errors", "加载失败")))

	# 规则必须真的会拒绝坏数据，而不是摆设。
	var bad_state: Dictionary = (samples["state"] as Dictionary).duplicate(true)
	bad_state["extra"] = 1
	var r1: Dictionary = DataCatalog.validate("state", bad_state)
	_check(not bool(r1["ok"]) and (r1["errors"] as Array).size() > 0, "state 拒绝额外字段")
	var miss_state: Dictionary = (samples["state"] as Dictionary).duplicate(true)
	miss_state.erase("flags")
	_check(not bool(DataCatalog.validate("state", miss_state)["ok"]), "state 拒绝缺少必填字段")
	var bad_plot: Dictionary = (samples["plot"] as Dictionary).duplicate(true)
	bad_plot["soil_grade"] = 99
	_check(not bool(DataCatalog.validate("plot", bad_plot)["ok"]), "plot 拒绝越界 soil_grade")
	var bad_crop: Dictionary = (samples["crop"] as Dictionary).duplicate(true)
	bad_crop.erase("yield_per_mu")
	_check(not bool(DataCatalog.validate("crop", bad_crop)["ok"]), "crop 拒绝缺少产量字段")
	var bad_official: Dictionary = (samples["official"] as Dictionary).duplicate(true)
	bad_official["capabilities"]["civil"] = 101
	_check(not bool(DataCatalog.validate("official", bad_official)["ok"]), "official 拒绝能力值超过 100")
	var bad_policy: Dictionary = (samples["policy_atom"] as Dictionary).duplicate(true)
	bad_policy["catalog_no"] = 200
	_check(not bool(DataCatalog.validate("policy_atom", bad_policy)["ok"]), "policy_atom 拒绝 catalog_no 不在 1..164")
	var bad_effect: Dictionary = (samples["effect_record"] as Dictionary).duplicate(true)
	bad_effect["before"] = "ten"
	_check(not bool(DataCatalog.validate("effect_record", bad_effect)["ok"]), "effect_record 拒绝错误的 before 类型")
	var bad_decision: Dictionary = (samples["decision_record"] as Dictionary).duplicate(true)
	bad_decision["tick"]["day"] = 31
	_check(not bool(DataCatalog.validate("decision_record", bad_decision)["ok"]), "decision_record 拒绝非法日期 day=31")
	_check(not bool(DataCatalog.validate("region", {"id": "x"})["ok"]), "region 拒绝缺字段")
	_check(not bool(DataCatalog.validate("no_such_schema", {})["ok"]), "未知 schema 返回明确失败")

	# JSON 读回后整数会变成整值 float，契约应接受。
	var float_state: Dictionary = (samples["state"] as Dictionary).duplicate(true)
	float_state["seed"] = 42.0
	float_state["resources"]["grain"] = 10.0
	_check(bool(DataCatalog.validate("state", float_state)["ok"]), "schema 接受 JSON 读回的整值 float")


# ---------------------------------------------------------------- 时钟

func _test_clock() -> void:
	_begin("游戏时钟 / 四季 / 360 日年")
	var c = GameClock.new(-770, -768)
	_check(c.year == -770 and c.month == 1 and c.day == 1 and c.days_elapsed == 0 and not c.finished, "初始：-770 年 1 月 1 日，未结束")
	_check(c.total_days() == 1080, "三整年 = 1080 游戏日")
	_check(c.season() == "春" and c.season_month_name() == "孟", "1 月 = 孟春")
	c.advance_one_day()
	_check(c.year == -770 and c.month == 1 and c.day == 2 and c.days_elapsed == 1, "推进一天：1 月 2 日，已过 1 日")

	var c2 = GameClock.new(-770, -768)
	var r29: Dictionary = {}
	for i in range(29):
		r29 = c2.advance_one_day()
	_check(c2.month == 1 and c2.day == 30 and not bool(r29["month_changed"]), "1 月 30 日尚未换月")
	var r30: Dictionary = c2.advance_one_day()
	_check(c2.year == -770 and c2.month == 2 and c2.day == 1 and bool(r30["month_changed"]), "第 30 日结束换到 2 月 1 日")
	_check(not bool(r30["season_changed"]) and not bool(r30["quarter_changed"]), "1 月末不触发季末标记")

	var c3 = GameClock.new(-770, -768)
	var last: Dictionary = {}
	for i in range(90):
		last = c3.advance_one_day()
	_check(c3.year == -770 and c3.month == 4 and c3.day == 1, "90 日后为 4 月 1 日（进入夏）")
	_check(bool(last["season_changed"]) and bool(last["quarter_changed"]) and c3.season() == "夏", "3 月末触发季末 + 季度切换，进入夏")

	var c4 = GameClock.new(-770, -768)
	var y1: Dictionary = {}
	for i in range(360):
		y1 = c4.advance_one_day()
	_check(c4.year == -769 and c4.month == 1 and c4.day == 1 and c4.days_elapsed == 360, "360 日后进入 -769 年 1 月 1 日")
	_check(bool(y1["year_finished"]) and bool(y1["year_changed"]) and int(y1["completed_year"]) == -770 and not bool(y1["run_finished"]), "第一年结束标记正确且未终局")

	var c5 = GameClock.new(-770, -768)
	var finished_years: Array = []
	var last_day: Dictionary = {}
	for i in range(1080):
		last_day = c5.advance_one_day()
		if bool(last_day["year_finished"]):
			finished_years.append(int(last_day["completed_year"]))
	_check(finished_years == [-770, -769, -768], "三年依次结算 -770/-769/-768", str(finished_years))
	_check(bool(last_day["run_finished"]) and c5.finished and c5.year == -767 and c5.month == 1 and c5.day == 1 and c5.days_elapsed == 1080, "末年最后一日触发终局标记")
	var after_finish: Dictionary = c5.advance_one_day()
	_check_rejected(after_finish, "终局后拒绝再推进", "已结束")
	_check(c5.days_elapsed == 1080, "终局后的推进不改变状态")

	var c6 = GameClock.new(-770, -768)
	c6.restore({"start_year": -770, "end_year": -768, "year": -770, "month": 2, "day": 15, "days_elapsed": 44, "finished": false})
	var mid: Dictionary = c6.snapshot()
	var c7 = GameClock.new(-770, -768)
	_check(bool(c7.restore(mid)["ok"]) and c7.snapshot() == mid, "合法时钟快照可恢复到一致状态")
	var bad_date: Dictionary = mid.duplicate(true)
	bad_date["day"] = 16
	var keep: Dictionary = c6.snapshot()
	_check_rejected(c6.restore(bad_date), "坏日期/天数不一致被拒绝", "不一致")
	_check(c6.snapshot() == keep, "恢复失败不污染当前时钟")
	var bad_finished: Dictionary = mid.duplicate(true)
	bad_finished["finished"] = true
	_check_rejected(c6.restore(bad_finished), "finished 与进度不一致被拒绝", "不一致")

	_check(not bool(GameClock.validate_config({"start_year": -768, "end_year": -770})["ok"]), "时钟配置拒绝 start > end")
	_check(not bool(GameClock.validate_config({"start_year": -770, "end_year": -768, "days_per_month": 31})["ok"]), "时钟配置拒绝非 30 日/月")
	_check(not bool(GameClock.validate_config({"start_year": "x", "end_year": -768})["ok"]), "时钟配置拒绝非整数年份")


# ---------------------------------------------------------------- 确定性随机

func _test_rng() -> void:
	_begin("确定性分域随机流")
	var r1 = RngStreams.new(12345)
	var r2 = RngStreams.new(12345)
	var r3 = RngStreams.new(54321)
	var same: bool = true
	var diff_weather: bool = false
	for i in range(10):
		var a: int = r1.get_stream("weather").randi_range(-100000, 100000)
		var b: int = r2.get_stream("weather").randi_range(-100000, 100000)
		var c: int = r3.get_stream("weather").randi_range(-100000, 100000)
		same = same and a == b
		diff_weather = diff_weather or a != c
	_check(same, "同种子同域产生同一序列")
	_check(diff_weather, "不同种子产生不同序列")
	_check(r1.domain_seed("weather") == r2.domain_seed("weather") and r1.domain_seed("weather") != r1.domain_seed("pest"), "域种子稳定且相互区分")
	_check(r1.domain_seed("weather") >= 0 and r1.domain_seed("weather") <= 0x7FFFFFFF, "派生种子在 31 位正数范围")
	_check(r1.get_stream("not_a_domain") == null, "未知随机域返回 null")
	_check(r1.restore({"not_a_domain": {"seed": 1, "state": "1"}})["ok"] == false, "restore 拒绝未知随机域")
	_check(r1.restore({"weather": {"seed": -1, "state": "1"}})["ok"] == false, "restore 拒绝越界 seed")
	_check(r1.restore({"weather": {"seed": 1, "state": "abc"}})["ok"] == false, "restore 拒绝非数字 state")

	var a1 = RngStreams.new(777)
	var a2 = RngStreams.new(777)
	for i in range(5):
		a1.get_stream("weather").randi()
	var and_a: int = a1.get_stream("pest").randi()
	var and_b: int = a2.get_stream("pest").randi()
	_check(and_a == and_b, "天气域多抽不影响虫害域（分域独立）")

	var r = RngStreams.new(99)
	r.get_stream("weather").randi()
	r.get_stream("weather").randi()
	r.get_stream("pest").randi()
	var snap: Dictionary = r.snapshot()
	_check(typeof(snap["weather"]["state"]) == TYPE_STRING, "RNG 64 位 state 以十进制字符串保存")
	_check(typeof(snap["weather"]["seed"]) == TYPE_INT, "域 seed 以整数保存")
	var expected: Array = []
	for i in range(6):
		expected.append(r.get_stream("weather").randi())
	var expected_pest: int = r.get_stream("pest").randi()
	var restored = RngStreams.new(99)
	_check(bool(restored.restore(snap)["ok"]), "RNG 快照可恢复")
	var got: Array = []
	for i in range(6):
		got.append(restored.get_stream("weather").randi())
	_check(got == expected, "恢复后天气域序列与未存档前一致")
	_check(restored.get_stream("pest").randi() == expected_pest, "恢复后虫害域序列也一致")
	_check(restored.snapshot() == r.snapshot(), "继续抽取后两边 RNG 状态完全一致")

	var snap_json: Dictionary = JSON.parse_string(JSON.stringify(snap))
	var restored_json = RngStreams.new(99)
	_check(bool(restored_json.restore(snap_json)["ok"]), "经 JSON 往返后仍能恢复 RNG")
	var got2: Array = []
	for i in range(6):
		got2.append(restored_json.get_stream("weather").randi())
	_check(got2 == expected, "经 JSON 往返后天气域序列仍一致（无 64 位精度丢失）")


# ---------------------------------------------------------------- 状态写入闸 / 规则内核

func _test_effects() -> void:
	_begin("状态写入闸 / 审计 / 规则内核")
	var c0: Dictionary = RulesCore.create(-1, Helpers.clock_cfg(), Helpers.test_registry(), "TEST")
	_check_rejected(c0, "create 拒绝负种子", "seed")
	var c1: Dictionary = RulesCore.create(2147483648, Helpers.clock_cfg(), Helpers.test_registry(), "TEST")
	_check_rejected(c1, "create 拒绝超过 2^31-1 的种子", "seed")
	var c2: Dictionary = RulesCore.create(1, Helpers.clock_cfg(-768, -770), Helpers.test_registry(), "TEST")
	_check_rejected(c2, "create 拒绝非法时钟", "start_year")
	var dup_reg: Dictionary = Helpers.test_registry()
	dup_reg["flags"]["grain"] = {"initial": false}
	var c3: Dictionary = RulesCore.create(1, Helpers.clock_cfg(), dup_reg, "TEST")
	_check_rejected(c3, "注册表拒绝资源键/旗标键重名", "同时出现")
	var bad_reg: Dictionary = Helpers.test_registry()
	bad_reg["resources"]["grain"]["initial"] = 99
	var c4: Dictionary = RulesCore.create(1, Helpers.clock_cfg(), bad_reg, "TEST")
	_check_rejected(c4, "注册表拒绝 initial 越界", "越界")

	var core: RefCounted = _core(42)
	var view0: Dictionary = core.get_view()
	_check(view0["resources"]["grain"] == 10 and view0["resources"]["coin"] == 5 and view0["flags"]["seeded"] == false, "初始值与注册表一致")
	_check(view0["effect_count"] == 0 and view0["decision_count"] == 0, "初始审计/决策记录为空")
	_check(typeof(view0["resources"]["grain"]) == TYPE_INT, "读取视图中的资源是整数")
	(view0["resources"] as Dictionary)["grain"] = 9999
	_check(core.get_view()["resources"]["grain"] == 10, "修改 get_view 副本不能改真实状态")

	var e1: Dictionary = core.apply_effect({"source_id": "W1_TEST", "source_kind": "policy", "bucket": "resource", "key": "grain", "op": "add", "value": 5, "note": "测试加粮", "tick": {"year": 9999}})
	_check(bool(e1.get("ok", false)), "合法资源加法成功")
	_check(int(e1.get("before", -1)) == 10 and int(e1.get("after", -1)) == 15 and int(e1.get("applied", -1)) == 5 and not bool(e1.get("clamped", true)), "加法 before/after/applied/clamped 正确")
	_check(int(e1["record"]["tick"]["year"]) == -770 and int(e1["record"]["tick"]["days_elapsed"]) == 0, "tick 由规则内核填写，调用方伪造无效")
	_check(str(e1["record"]["source_id"]) == "W1_TEST" and str(e1["record"]["note"]) == "测试加粮" and int(e1["record"]["effect_id"]) == 1, "审计记录保留来源/备注/连续编号")
	_check(core.get_view()["resources"]["grain"] == 15, "成功效果确实写入状态")

	var e2: Dictionary = core.apply_effect({"source_id": "W1_TEST", "bucket": "resource", "key": "grain", "op": "add", "value": 100})
	_check(bool(e2.get("ok", false)) and int(e2.get("after", -1)) == 20 and int(e2.get("applied", -1)) == 5 and bool(e2.get("clamped", false)), "超上限被夹取到 max=20 且 applied 只记实际变化")
	_check(int(e2["record"]["requested"]) == 100 and int(e2["record"]["after"]) == 20, "审计区分 requested 与 after（夹取留痕）")
	var e3: Dictionary = core.apply_effect({"source_id": "W1_TEST", "bucket": "resource", "key": "coin", "op": "set", "value": -50})
	_check(bool(e3.get("ok", false)) and int(e3.get("after", -1)) == 0 and int(e3.get("applied", -1)) == -5 and bool(e3.get("clamped", false)), "set -50 被夹取到 min=0，applied=-5")
	var e4: Dictionary = core.apply_effect({"source_id": "W1_TEST", "bucket": "resource", "key": "grain", "op": "add", "value": -100})
	_check(bool(e4.get("ok", false)) and int(e4.get("after", -1)) == 0 and int(e4.get("applied", -1)) == -20 and bool(e4.get("clamped", false)), "负超额被夹到 0，applied=-20")

	var ef: Dictionary = core.apply_effect({"source_id": "W1_TEST", "source_kind": "official", "bucket": "flag", "key": "seeded", "op": "set_flag", "value": true})
	_check(bool(ef.get("ok", false)) and bool(ef.get("before", true)) == false and bool(ef.get("after", false)) == true and bool(ef.get("applied", false)) == true and not bool(ef.get("clamped", true)), "旗标 set_flag 成功，before/after/applied 正确")
	var ef2: Dictionary = core.apply_effect({"source_id": "W1_TEST", "bucket": "flag", "key": "seeded", "op": "set_flag", "value": true})
	_check(bool(ef2.get("ok", false)) and bool(ef2.get("applied", true)) == false, "旗标重复赋同值成功但 applied=false")
	_check(core.get_view()["flags"]["seeded"] == true, "旗标值确实写入状态")

	var before_grain: int = int(core.get_view()["resources"]["grain"])
	var before_count: int = int(core.get_view()["effect_count"])
	var reject_cases: Array = [
		{"label": "缺 source_id", "effect": {"bucket": "resource", "key": "grain", "op": "add", "value": 1}, "contains": "source_id"},
		{"label": "未知资源键", "effect": {"source_id": "T", "bucket": "resource", "key": "missing", "op": "add", "value": 1}, "contains": "未注册"},
		{"label": "资源非法操作", "effect": {"source_id": "T", "bucket": "resource", "key": "grain", "op": "mul", "value": 2}, "contains": "add 或 set"},
		{"label": "资源非整数", "effect": {"source_id": "T", "bucket": "resource", "key": "grain", "op": "add", "value": 1.5}, "contains": "整数"},
		{"label": "资源用布尔当数字", "effect": {"source_id": "T", "bucket": "resource", "key": "grain", "op": "add", "value": true}, "contains": "整数"},
		{"label": "未知 bucket", "effect": {"source_id": "T", "bucket": "oops", "key": "grain", "op": "add", "value": 1}, "contains": "bucket"},
		{"label": "旗标用错操作", "effect": {"source_id": "T", "bucket": "flag", "key": "seeded", "op": "add", "value": true}, "contains": "set_flag"},
		{"label": "旗标值非布尔", "effect": {"source_id": "T", "bucket": "flag", "key": "seeded", "op": "set_flag", "value": 1}, "contains": "布尔"},
		{"label": "未知旗标", "effect": {"source_id": "T", "bucket": "flag", "key": "missing", "op": "set_flag", "value": true}, "contains": "未注册"},
	]
	var all_rejected: bool = true
	for case_v in reject_cases:
		var rr: Dictionary = core.apply_effect(case_v["effect"])
		if bool(rr.get("ok", true)) or not str(rr.get("error", "")).contains(str(case_v["contains"])):
			all_rejected = false
			print("    未按预期拒绝：%s → %s" % [str(case_v["label"]), str(rr.get("error", ""))])
	_check(all_rejected, "9 类非法效果全部被拒（含错误原因）")
	_check(int(core.get_view()["resources"]["grain"]) == before_grain, "拒绝效果不改变真实状态")
	_check(int(core.get_view()["effect_count"]) == before_count + reject_cases.size(), "拒绝效果也逐条入审计账本")
	var ledger: Array = core.snapshot()["ledger"]
	var seq_ok: bool = true
	for i in range(ledger.size()):
		if int(ledger[i]["effect_id"]) != i + 1:
			seq_ok = false
	_check(seq_ok, "审计 effect_id 从 1 连续递增")
	ledger.append({"effect_id": 999})
	_check((core.snapshot()["ledger"] as Array).size() == before_count + reject_cases.size(), "修改 snapshot 里的账本副本不影响内核")

	var d1: Dictionary = core.record_decision("court", "W1_TEST", "春朝议定：先修沟洫。", {"season": "春"})
	_check(bool(d1.get("ok", false)) and int(d1["decision"]["seq"]) == 1 and str(d1["decision"]["summary"]).contains("沟洫"), "record_decision 追加决策记录")
	_check(int(d1["decision"]["tick"]["year"]) == -770 and int(core.get_view()["decision_count"]) == 1, "决策记录带当前 tick 并计数")
	_check_rejected(core.record_decision("", "W1_TEST", "x"), "决策拒绝空 kind", "kind")
	_check_rejected(core.record_decision("court", "", "x"), "决策拒绝空 source_id", "source_id")
	_check_rejected(core.record_decision("court", "W1_TEST", "   "), "决策拒绝空白 summary", "summary")
	_check(int(core.get_view()["decision_count"]) == 1, "被拒决策不入记录")

	var rr_unknown: Dictionary = core.rng_int("not_a_domain", 0, 1)
	_check_rejected(rr_unknown, "rng_int 拒绝未知域", "未知随机域")
	_check_rejected(core.rng_int("weather", 5, 1), "rng_int 拒绝 from > to", "from")
	var rr_fixed: Dictionary = core.rng_int("weather", 1, 1)
	_check(bool(rr_fixed.get("ok", false)) and int(rr_fixed.get("value", -1)) == 1, "rng_int 闭区间边界可用")
	var rf: Dictionary = core.rng_float("weather")
	_check(bool(rf.get("ok", false)) and float(rf["value"]) >= 0.0 and float(rf["value"]) < 1.0, "rng_float 返回 [0,1)")
	var snap: Dictionary = core.snapshot()
	_check(snap.has("state") and snap.has("clock") and snap.has("rng") and snap.has("ledger") and snap.has("decisions"), "规则快照字段齐全")

	# 恢复后校验：seed 不一致、键缺失、余量越界、账本不连续都必须被拒。
	var loaded: Dictionary = RulesCore.from_snapshot(snap, Helpers.test_registry())
	_check(bool(loaded.get("ok", false)), "合法快照可恢复")
	if bool(loaded.get("ok", false)):
		_check(loaded["rules"].snapshot() == snap, "恢复后的内核快照与原件一致")
	var bad_seed: Dictionary = snap.duplicate(true)
	bad_seed["state"]["seed"] = 43
	_check_rejected(RulesCore.from_snapshot(bad_seed, Helpers.test_registry()), "from_snapshot 拒绝 state.seed 与运行不一致", "不一致")
	var bad_keys: Dictionary = snap.duplicate(true)
	(bad_keys["state"]["resources"] as Dictionary).erase("grain")
	_check_rejected(RulesCore.from_snapshot(bad_keys, Helpers.test_registry()), "from_snapshot 拒绝状态键缺失", "键集合")
	var bad_bounds: Dictionary = snap.duplicate(true)
	bad_bounds["state"]["resources"]["grain"] = 21
	_check_rejected(RulesCore.from_snapshot(bad_bounds, Helpers.test_registry()), "from_snapshot 拒绝资源越过注册上限", "越界")
	var bad_ledger: Dictionary = snap.duplicate(true)
	(bad_ledger["ledger"] as Array).pop_front()
	_check_rejected(RulesCore.from_snapshot(bad_ledger, Helpers.test_registry()), "from_snapshot 拒绝账本编号不连续", "不连续")

	# 恢复后的内核能继续合法写入，且效果编号接着走。
	if bool(loaded.get("ok", false)):
		var cont: RefCounted = loaded["rules"]
		var next: Dictionary = cont.apply_effect({"source_id": "W1_TEST", "bucket": "resource", "key": "coin", "op": "add", "value": 3})
		_check(bool(next.get("ok", false)) and int(next.get("effect_id", -1)) == snap["ledger"].size() + 1, "恢复后新效果编号接着原账本")


# ---------------------------------------------------------------- 日推进 / 阶段顺序 / 空年

func _test_tick_engine() -> void:
	_begin("日推进器 / 固定阶段顺序 / 空年")
	var core: RefCounted = _core(42)
	var engine: RefCounted = TickEngine.new(core)
	_check(TickEngine.STAGES == ["production", "consumption", "disaster", "finance", "officials", "ai_decision", "settlement", "minutes"], "阶段常量顺序与契约完全一致")
	_check_rejected(engine.register_stage("nope", func(_r, _c): return {"ok": true}), "注册未知阶段被拒绝", "未知 tick 阶段")
	var order: Array = []
	var calls: Array = []
	for stage in TickEngine.STAGES:
		_check(bool(engine.register_stage(stage, Helpers.record_handler(order, calls, stage)).get("ok", false)), "注册阶段 %s" % stage)
	var rd: Dictionary = engine.run_day()
	_check(bool(rd.get("ok", false)), "run_day 成功")
	_check(order == TickEngine.STAGES, "八个阶段按生产→消耗→灾害→财政→官员→AI 议政→结算→纪要顺序执行", str(order))
	_check(calls.size() == 8 and (calls[0]["clock"] as Dictionary)["day"] == 1 and str(calls[0]["stage"]) == "production" and str(calls[7]["stage"]) == "minutes", "阶段看到推进前当日日期；首阶段 production、末阶段 minutes")
	_check(core.clock_snapshot()["day"] == 2 and core.clock_snapshot()["days_elapsed"] == 1 and engine.days_run() == 1, "全部阶段完成后时钟才推进一天")
	_check(bool(rd["month_changed"]) == false and bool(rd["season_changed"]) == false and bool(rd["year_finished"]) == false, "普通日无边界标志")

	# 边界：1 月 30 日阶段看到的 ctx 标记
	order = []
	calls = []
	var core_b: RefCounted = _core(42)
	var eng_b: RefCounted = TickEngine.new(core_b)
	for stage in TickEngine.STAGES:
		eng_b.register_stage(stage, Helpers.record_handler(order, calls, stage))
	var rd_b: Dictionary = {}
	for i in range(30):
		rd_b = eng_b.run_day()
	_check(bool(rd_b.get("month_changed", false)), "第 30 日结束后 month_changed=true")
	_check(calls.size() == 240, "30 日 × 8 阶段 = 240 次阶段调用")
	var last_ctx: Dictionary = calls[239]
	_check(bool(last_ctx["is_month_end"]) and not bool(last_ctx["is_season_end"]) and not bool(last_ctx["is_year_end"]) and str(last_ctx["stage"]) == "minutes", "1 月 30 日 ctx：is_month_end=true、非季末/年末，最后阶段 minutes")
	_check((last_ctx["clock"] as Dictionary)["day"] == 30 and core_b.clock_snapshot()["month"] == 2 and core_b.clock_snapshot()["day"] == 1, "边界阶段看到的是 1 月 30 日，推进后为 2 月 1 日")

	# 阶段失败必须中止且不推进时钟
	var core_f: RefCounted = _core(42)
	var eng_f: RefCounted = TickEngine.new(core_f)
	var fail_order: Array = []
	eng_f.register_stage("production", Helpers.record_handler(fail_order, [], "production"))
	eng_f.register_stage("finance", Helpers.fail_handler(fail_order, "finance"))
	eng_f.register_stage("minutes", Helpers.record_handler(fail_order, [], "minutes"))
	var rf: Dictionary = eng_f.run_day()
	_check_rejected(rf, "阶段返回 ok=false 时 run_day 失败", "阶段 finance")
	_check(str(rf.get("stage", "")) == "finance" and fail_order == ["production", "finance"], "失败阶段之后的阶段不执行（含 minutes）")
	_check(core_f.clock_snapshot()["days_elapsed"] == 0 and core_f.clock_snapshot()["day"] == 1 and eng_f.days_run() == 0, "阶段失败不推进时钟、不增加天数")

	# 无处理器的空年（W1 验收）
	var core_e: RefCounted = _core(7)
	var eng_e: RefCounted = TickEngine.new(core_e)
	var y2: Dictionary = eng_e.run_years(2)
	_check(bool(y2.get("ok", false)) and int(y2.get("days_run", -1)) == 720 and int(y2.get("years_completed", -1)) == 2, "空年 run_years(2) 完成 2 年 / 720 日")
	_check(int(y2["clock"]["year"]) == -768 and int(y2["clock"]["month"]) == 1 and int(y2["clock"]["day"]) == 1 and not bool(y2.get("finished", true)) and not bool(y2.get("finished_early", true)), "跑完两年后停在 -768 年 1 月 1 日，尚未终局")
	_check(int(core_e.get_view()["effect_count"]) == 0 and int(core_e.get_view()["decision_count"]) == 0, "空年没有任何领域副作用或伪决策")
	var y3: Dictionary = eng_e.run_years(1)
	_check(bool(y3.get("ok", false)) and int(y3.get("days_run", -1)) == 360 and int(y3.get("years_completed", -1)) == 1 and bool(y3.get("finished", false)), "再跑 1 年完成终局（共 3 年 / 1080 日）")
	_check(int(y3["clock"]["year"]) == -767 and int(y3["clock"]["days_elapsed"]) == 1080 and eng_e.days_run() == 1080, "终局时钟在 -767 年 1 月 1 日且 days_elapsed=1080")
	var extra: Dictionary = eng_e.run_years(1)
	_check(bool(extra.get("ok", false)) and int(extra.get("days_run", -1)) == 0 and bool(extra.get("finished_early", false)), "已终局后 run_years 立即止步不越过终局")
	var after: Dictionary = eng_e.run_day()
	_check_rejected(after, "已终局后 run_day 失败", "已结束")
	_check(not bool(eng_e.run_days(-1).get("ok", true)), "run_days 拒绝负天数")
	_check(not bool(eng_e.run_years(-1).get("ok", true)), "run_years 拒绝负年数")

	var core_s: RefCounted = _core(8)
	var eng_s: RefCounted = TickEngine.new(core_s)
	var over: Dictionary = eng_s.run_days(2000)
	_check(not bool(over.get("ok", true)) and int(over.get("days_run", -1)) == 1080 and int(over.get("years_finished", -1)) == 3, "run_days 超出终局时在 1080 日后停下并返回失败")
	_check(bool(core_s.clock_snapshot()["finished"]), "超量运行不会绕过终局标记")


# ---------------------------------------------------------------- 独立存档 / 备份恢复

func _test_save_store() -> void:
	_begin("独立存档 / JSON 往返 / 损坏回退")
	var def_store = SaveStore.new()
	_check(def_store.base_dir() == SaveStore.DEFAULT_DIR and SaveStore.DEFAULT_DIR.contains("n1_greybox") and SaveStore.DEFAULT_DIR != "user://", "默认存档目录独立于 v0.2（user://n1_greybox）")
	_check(SaveStore.DEFAULT_SLOT != "meow_chunqiu_save", "默认槽名与 v0.2 存档文件名不同")

	var tmp_dir: String = "user://n1_greybox_test_%d_%d" % [Time.get_ticks_usec(), randi() % 100000]
	var tmp_abs: String = ProjectSettings.globalize_path(tmp_dir)
	Helpers.remove_tree(tmp_abs)
	var store = SaveStore.new(tmp_dir)

	var core_a: RefCounted = _core(1001)
	core_a.apply_effect({"source_id": "SAVE_TEST", "bucket": "resource", "key": "grain", "op": "add", "value": 3})
	core_a.apply_effect({"source_id": "SAVE_TEST", "bucket": "flag", "key": "seeded", "op": "set_flag", "value": true})
	var eng_a: RefCounted = TickEngine.new(core_a)
	eng_a.run_days(40)
	core_a.rng_int("weather", 1, 100)
	core_a.rng_int("pest", 1, 100)
	core_a.record_decision("court", "SAVE_TEST", "第一次存档前的决策", {"tag": "a"})
	var snap_a: Dictionary = core_a.snapshot()

	_check_rejected(store.save_snapshot("../evil", snap_a), "拒绝路径穿越槽名", "非法存档槽名")
	_check_rejected(store.load_snapshot("bad slot", Helpers.test_registry()), "读档同样拒绝非法槽名", "非法存档槽名")

	var save_a: Dictionary = store.save_snapshot("slot_a", snap_a)
	_check(bool(save_a.get("ok", false)) and FileAccess.file_exists(ProjectSettings.globalize_path(store.path_for("slot_a"))), "第一次保存写出主档")
	_check(not FileAccess.file_exists(ProjectSettings.globalize_path("%s/slot_a.tmp.json" % tmp_dir)), "保存成功后不遗留 .tmp 临时文件")
	var raw_text: String = FileAccess.get_file_as_string(ProjectSettings.globalize_path(store.path_for("slot_a")))
	_check(raw_text.contains("n1_greybox_save") and raw_text.contains("\"snapshot\""), "存档信封 save_format/snapshot 正确")
	var load_a: Dictionary = store.load_snapshot("slot_a", Helpers.test_registry())
	_check(bool(load_a.get("ok", false)) and not bool(load_a.get("recovered_from_backup", true)) and str(load_a.get("source", "")) == "main", "正常读主档成功")
	var rules_loaded: RefCounted = load_a["rules"]
	_check(rules_loaded.snapshot() == snap_a, "主档读回后完整快照与保存前完全一致（含 RNG/账本/决策/时钟）", _first_diff(snap_a, rules_loaded.snapshot()))
	_check(typeof(rules_loaded.get_view()["resources"]["grain"]) == TYPE_INT and int(rules_loaded.get_view()["resources"]["grain"]) == 13, "JSON 读回后资源恢复为 int 13")
	_check(rules_loaded.clock_snapshot()["days_elapsed"] == 40 and rules_loaded.get_view()["decision_count"] == 1, "读回后时钟天数与决策记录保留")

	# 从同一快照分叉：继续跑应产生相同结果（含 RNG 抽取）
	var weather_next_a: int = core_a.rng_int("weather", 1, 100)["value"]
	var weather_next_b: int = rules_loaded.rng_int("weather", 1, 100)["value"]
	_check(weather_next_a == weather_next_b, "读档后下一个天气随机数与未存档分支一致")
	TickEngine.new(core_a).run_days(1)
	TickEngine.new(rules_loaded).run_days(1)
	_check(core_a.snapshot() == rules_loaded.snapshot(), "读档后继续推进一天，两分支状态仍完全一致", _first_diff(core_a.snapshot(), rules_loaded.snapshot()))

	# 继续改状态并保存 B：旧主档 A 轮为备份
	core_a.apply_effect({"source_id": "SAVE_TEST", "bucket": "resource", "key": "coin", "op": "add", "value": 2})
	TickEngine.new(core_a).run_days(30)
	var snap_b: Dictionary = core_a.snapshot()
	_check(bool(store.save_snapshot("slot_a", snap_b).get("ok", false)), "第二次保存成功（主档变 B）")
	_check(FileAccess.file_exists(ProjectSettings.globalize_path("%s/slot_a.bak.json" % tmp_dir)), "第二次保存把旧主档轮为备份")
	var main_b: Dictionary = store.load_snapshot("slot_a", Helpers.test_registry())
	_check(bool(main_b.get("ok", false)) and str(main_b.get("source", "")) == "main" and main_b["rules"].snapshot() == snap_b, "正常读取到最新 B")

	# 摧毁主档 JSON → 自动回退到 A 备份
	Helpers.write_text(ProjectSettings.globalize_path(store.path_for("slot_a")), "{这不是 JSON!!")
	var recovered: Dictionary = store.load_snapshot("slot_a", Helpers.test_registry())
	_check(bool(recovered.get("ok", false)) and bool(recovered.get("recovered_from_backup", false)) and str(recovered.get("source", "")) == "backup", "主档损坏时自动读取备份并标记 recovered_from_backup")
	# 备份里是保存 B 之前的“上一版本”，此处 A 与 B 差 1 天 + 1 条效果 + 30 天；恢复后应等于 A 当时状态而非损坏的 B。
	_check(recovered.get("rules") != null and recovered["rules"].snapshot()["clock"]["days_elapsed"] == 40, "备份恢复到上一版进度（A 的 40 天），不把损坏主档当成功")
	_check(bool(recovered.get("rules") != null) and int(recovered["rules"].get_view()["resources"]["coin"]) == 5, "备份恢复到上一版资源（coin=5）")

	# 备份也坏 / 没有主档 → 明确失败
	Helpers.write_text(ProjectSettings.globalize_path("%s/slot_a.bak.json" % tmp_dir), "not-json")
	var both_bad: Dictionary = store.load_snapshot("slot_a", Helpers.test_registry())
	_check_rejected(both_bad, "主档与备份都坏时读档失败", "主存档")
	_check(not bool(store.load_snapshot("no_such_slot", Helpers.test_registry()).get("ok", true)), "不存在的槽位读档失败")

	# 首次保存（无备份）后主档损坏 → 失败且不崩
	_check(bool(store.save_snapshot("slot_b", snap_a).get("ok", false)), "新槽首次保存成功（无旧备份）")
	Helpers.write_text(ProjectSettings.globalize_path(store.path_for("slot_b")), "broken")
	var b_bad: Dictionary = store.load_snapshot("slot_b", Helpers.test_registry())
	_check_rejected(b_bad, "无备份的损坏主档读档失败", "主存档")

	Helpers.remove_tree(tmp_abs)
	print("  INFO  临时存档目录已清理")


func _first_diff(a: Variant, b: Variant, path: String = "$") -> String:
	if typeof(a) != typeof(b):
		# int 与 float 的整值差异不视为问题，但测试期望结构一致；这里只报告真正的类型差。
		if not (ValueUtils.is_integral(a) and ValueUtils.is_integral(b)):
			return "%s 类型不同: %s vs %s" % [path, type_string(typeof(a)), type_string(typeof(b))]
	if a is Dictionary and b is Dictionary:
		var da: Dictionary = a as Dictionary
		var db: Dictionary = b as Dictionary
		for k in da.keys():
			if not db.has(k):
				return "%s 缺少键 %s" % [path, str(k)]
			var d: String = _first_diff(da[k], db[k], "%s.%s" % [path, str(k)])
			if d != "":
				return d
		for k in db.keys():
			if not da.has(k):
				return "%s 多出键 %s" % [path, str(k)]
		return ""
	if a is Array and b is Array:
		var aa: Array = a as Array
		var bb: Array = b as Array
		if aa.size() != bb.size():
			return "%s 长度不同: %d vs %d" % [path, aa.size(), bb.size()]
		for i in range(aa.size()):
			var d: String = _first_diff(aa[i], bb[i], "%s[%d]" % [path, i])
			if d != "":
				return d
		return ""
	if a != b:
		return "%s 值不同: %s vs %s" % [path, str(a), str(b)]
	return ""


# ---------------------------------------------------------------- 官方配置空年

func _test_canonical_empty_years() -> void:
	_begin("官方配置：静默跑两年（W1 验收）")
	var clk: Dictionary = DataCatalog.load_clock_config()
	var reg: Dictionary = DataCatalog.load_state_registry()
	_check(bool(clk.get("ok", false)) and bool(reg.get("ok", false)), "官方 clock/state_buckets 可读取")
	var created: Dictionary = RulesCore.create(20261226, clk["data"], reg["data"], "N1_BOOT")
	_check(bool(created.get("ok", false)), "官方空注册表可创建规则内核（W1 尚未填资源键）", str(created))
	if not bool(created.get("ok", false)):
		return
	var core: RefCounted = created["rules"]
	var eng: RefCounted = TickEngine.new(core)
	var r2: Dictionary = eng.run_years(2)
	_check(bool(r2.get("ok", false)) and int(r2.get("days_run", -1)) == 720 and int(r2.get("years_completed", -1)) == 2 and not bool(r2.get("finished", true)), "官方配置无处理器静默跑完 2 个空年（720 日）无错误")
	_check(int(core.clock_snapshot()["year"]) == -768 and int(core.clock_snapshot()["month"]) == 1 and int(core.clock_snapshot()["day"]) == 1, "两年后时钟：-768 年 1 月 1 日")
	var view: Dictionary = core.get_view()
	_check((view["resources"] as Dictionary).is_empty() and (view["flags"] as Dictionary).is_empty() and int(view["effect_count"]) == 0, "空年不伪造资源值/效果")
	var r3: Dictionary = eng.run_years(1)
	_check(bool(r3.get("ok", false)) and bool(r3.get("finished", false)) and int(r3["clock"]["days_elapsed"]) == 1080, "官方三年（-770..-768）可跑到终局")
	var raw_save: Dictionary = core.snapshot()
	var scene: PackedScene = load("res://godot/main.tscn")
	_check(scene != null, "主场景 res://godot/main.tscn 可加载")
	if scene != null:
		var node: Node = scene.instantiate()
		_check(node != null, "主场景可实例化")
		if node != null:
			node.free()
	_check(raw_save.has("clock_config") and int(raw_save["clock_config"]["end_year"]) == -768, "快照内嵌时钟起止配置")
