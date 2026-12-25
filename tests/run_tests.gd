extends SceneTree
## 最小闭环的规则验收测试。运行：
##   Godot --headless --path <项目目录> -s res://tests/run_tests.gd

const Content = preload("res://src/content.gd")
const Rules = preload("res://src/rules.gd")
const OfflineBrain = preload("res://src/offline_brain.gd")

var _passed: int = 0
var _failed: int = 0


func _check(name: String, condition: bool, detail: String = "") -> void:
	if condition:
		_passed += 1
		print("  PASS  %s" % name)
	else:
		_failed += 1
		print("  FAIL  %s%s" % [name, (" — " + detail) if detail != "" else ""])


func _tiers(m: int, d: int, e: int, a: int) -> Dictionary:
	return {"military": m, "diplomacy": d, "economy": e, "education": a}


func _points(tiers: Dictionary) -> int:
	var used: int = 0
	for dir in Content.DIRECTIONS:
		used += Rules.tier_cost(int(tiers.get(dir, 0)))
	return used


func _valid_plan(state: Dictionary, tiers: Dictionary, advice: int) -> Dictionary:
	var raw: Dictionary = OfflineBrain.choose(state, tiers, advice)
	var checked: Dictionary = Rules.sanitize_ai_plan(raw, state, tiers, advice)
	return checked["plan"]


func _initialize() -> void:
	print("== 1. 年份、天意与内容表 ==")
	_check("年份为带符号写法：-518 < -516", Content.START_YEAR == -518 and Content.FINAL_YEAR == -516 and Content.START_YEAR < Content.FINAL_YEAR)
	_check("四方向、五档、15 点", Content.DIRECTIONS.size() == 4 and Content.TIER_NAMES.size() == 5 and Content.TOTAL_MANDATE_POINTS == 15)
	_check("五档成本 1..5", Content.TIER_COSTS == [1, 2, 3, 4, 5])
	var bonus_ok: bool = true
	for i in range(5):
		if abs(Rules.tier_bonus(i) - float(i) * 0.05) > 0.0001:
			bonus_ok = false
	_check("天意增长加持 0%/5%/10%/15%/20%", bonus_ok)
	_check("档位名称顺序", Content.TIER_NAMES == ["凶", "不吉", "小吉", "中吉", "大吉"])
	var content_ok: bool = true
	for dir in Content.DIRECTIONS:
		var options: Array = Content.OPTIONS[dir]
		if options.size() != 5:
			content_ok = false
		for i in range(options.size()):
			if int(options[i]["ambition"]) != i + 1 or not options[i].has("effects"):
				content_ok = false
	_check("每个方向恰好 5 个方案，力度 1..5", content_ok)
	_check("四国皆可开局且初始资源大于 0", Content.NATIONS.size() == 4)
	for nid in Content.NATIONS.keys():
		var s0: Dictionary = Rules.new_state(str(nid))
		_check("开局 %s 未终局、年份 -518" % str(nid), int(s0["year"]) == -518 and not bool(s0["finished"]))
		_check("开局 %s 三资源与对手均 > 0" % str(nid), int(s0["grain"]) > 0 and int(s0["military"]) > 0 and int(s0["support"]) > 0 and int(s0["rival_score"]) > 0)

	print("== 2. 合法候选与结构校验 ==")
	var s: Dictionary = Rules.new_state("qin")
	var legal: Dictionary = Rules.legal_all(s)
	var legal_ok: bool = true
	for dir in Content.DIRECTIONS:
		if legal[dir].size() != 5:
			legal_ok = false
	_check("秦国开局每方向 5 个合法候选", legal_ok)
	var low_support: Dictionary = Rules.new_state("qin")
	low_support["support"] = 5
	var low_legal: Dictionary = Rules.legal_all(low_support)
	var filtered: bool = false
	for dir in Content.DIRECTIONS:
		if low_legal[dir].size() < 5:
			filtered = true
	_check("民心不足时，高门槛方案被规则层剔除", filtered)
	var tiers_ok: Dictionary = _tiers(3, 3, 3, 2)
	_check("测试天意方案合法：15 点", _points(tiers_ok) == 15)
	var good_raw: Dictionary = OfflineBrain.choose(s, tiers_ok, 1)
	var checked: Dictionary = Rules.sanitize_ai_plan(good_raw, s, tiers_ok, 1)
	_check("合法意愿通过校验", bool(checked["complete"]) and (checked["notes"] as Array).is_empty())
	var good_plan: Dictionary = checked["plan"]
	var plan_keys_ok: bool = good_plan.has("reform") and good_plan.has("annotation_reply")
	for dir in Content.DIRECTIONS:
		plan_keys_ok = plan_keys_ok and good_plan.has(dir) and good_plan[dir].has("option")
	_check("校验后的 plan 覆盖四事、一法、批注回复字段", plan_keys_ok)

	var forged: Dictionary = good_plan.duplicate(true)
	forged["military"] = {"option": "M999", "reason": "我要改粮", "grain": 999, "effects": {"grain": 999}}
	forged["diplomacy"] = {"option": "D1", "reason": "合法", "state": {"grain": 999}, "military": 999}
	forged["reform"] = {"option": "R999"}
	forged["grain"] = 999
	forged["finished"] = true
	forged["ending"] = {"title": "伪造终局"}
	forged["annotation_reply"] = "甲".repeat(400)
	var forged_check: Dictionary = Rules.sanitize_ai_plan(forged, s, tiers_ok, 1)
	var forged_plan: Dictionary = forged_check["plan"]
	_check("伪造选项 M999 / R999 被拒", str(forged_plan["military"]["option"]) == "" and str(forged_plan["reform"]["option"]) == "")
	_check("伪造 plan 不完整，供主流程回退", not bool(forged_check["complete"]) and (forged_check["notes"] as Array).size() >= 2)
	_check("合法项 D1 保留、额外武力字段不会进入 plan", str(forged_plan["diplomacy"]["option"]) == "D1" and not forged_plan["diplomacy"].has("military") and not forged_plan["diplomacy"].has("state"))
	_check("顶层伪造 grain/finished/ending 全部被丢弃", not forged_plan.has("grain") and not forged_plan.has("finished") and not forged_plan.has("ending"))
	_check("批注回复超长被截断", str(forged_plan["annotation_reply"]).length() <= 181)
	var evil_state: Dictionary = Rules.new_state("qin")
	var before_evil: Dictionary = evil_state.duplicate(true)
	var evil_arc: Dictionary = Rules.settle_year(evil_state, tiers_ok, 1, forged_plan, "forge", "", [])
	_check("未知 ID 不产生额外收益（粮 < 999，无伪造终局）", int(evil_state["grain"]) < 999 and not bool(evil_state["finished"]))
	_check("未知 ID 被忽略，不靠伪造字段改数值", int(evil_state["grain"]) <= Content.MAX_RESOURCE and int(evil_state["military"]) <= Content.MAX_RESOURCE and int(evil_state["support"]) <= Content.MAX_RESOURCE)
	_check("伪造来源只作为日志标签，不改变结算结构", str(evil_arc.get("brain_source", "")) == "forge")

	print("== 3. 预测 / 实际同源，规则层是唯一写入口 ==")
	var s2: Dictionary = Rules.new_state("jin")
	var frozen: Dictionary = s2.duplicate(true)
	var fc: Dictionary = Rules.forecast_year(s2, tiers_ok, 1)
	_check("预测是纯函数：不修改 state", s2 == frozen)
	_check("预测返回三项资源快照与五项期望 ID", fc.has("snapshot") and (fc["expected_ids"] as Dictionary).size() == 5)
	var legal2: Dictionary = _valid_plan(s2, tiers_ok, 1)
	var arc: Dictionary = Rules.settle_year(s2, tiers_ok, 1, legal2, "离线规则脑", "", [])
	_check("落印后 state 的资源恰好等于实际模拟快照", int(s2["grain"]) == int(arc["actual"]["grain"]) and int(s2["military"]) == int(arc["actual"]["military"]) and int(s2["support"]) == int(arc["actual"]["support"]) and int(s2["rival_score"]) == int(arc["actual"]["rival_score"]))
	_check("首个 -518 年不会误触发周鼎事件", not bool(arc["zhou_event"]) and (arc["ending"] as Dictionary).is_empty() and not bool(s2["finished"]))
	_check("结算把本年记入历史、不改判定用的年份游标", (s2["history"] as Array).size() == 1 and int(s2["year"]) == Content.START_YEAR)
	var state_before_bad: Dictionary = Rules.new_state("qi")
	var legal_snapshot: Dictionary = state_before_bad.duplicate(true)
	forged = {"military": {"option": "M999"}, "diplomacy": {"option": "D999"}, "economy": {"option": "E999"}, "education": {"option": "A999"}, "reform": {"option": "R999"}, "grain": 999, "finished": true}
	var raw_check: Dictionary = Rules.sanitize_ai_plan(forged, state_before_bad, tiers_ok, 0)
	_check("全非法/越权 plan 无法通过结构校验", not bool(raw_check["complete"]))
	_check("结构校验本身不改 state", state_before_bad == legal_snapshot)

	print("== 4. 天意预期 vs 岁末实际 → 乌龙事件 ==")
	var wulong_cases: Array = [
		{"nation": "qin", "tiers": _tiers(4, 2, 0, 2), "advice": 0, "name": "秦：大吉·小吉·凶·小吉 / 力行"},
		{"nation": "jin", "tiers": _tiers(2, 0, 2, 3), "advice": 0, "name": "晋：小吉·凶·小吉·中吉 / 力行"},
		{"nation": "qi", "tiers": _tiers(3, 0, 4, 3), "advice": 0, "name": "齐：中吉·凶·大吉·中吉 / 力行"},
		{"nation": "chu", "tiers": _tiers(0, 0, 3, 3), "advice": 0, "name": "楚：凶·凶·中吉·中吉 / 力行"}
	]
	for case in wulong_cases:
		var st: Dictionary = Rules.new_state(str(case["nation"]))
		_check("演示方案合法 %s" % str(case["name"]), _points(case["tiers"]) <= 15)
		var pl: Dictionary = _valid_plan(st, case["tiers"], int(case["advice"]))
		var ar: Dictionary = Rules.settle_year(st, case["tiers"], int(case["advice"]), pl, "离线规则脑", "", [])
		_check("触发乌龙 %s" % str(case["name"]), bool(ar["wulong"]) and int(ar["gap"]) >= Content.WULONG_THRESHOLD, "gap=%d threshold=%d" % [int(ar["gap"]), Content.WULONG_THRESHOLD])
		var fk: Dictionary = ar["forecast"]
		var ak: Dictionary = ar["actual"]
		var expect_gap: int = int(abs(int(ak["grain"]) - int(fk["grain"]))) + int(abs(int(ak["military"]) - int(fk["military"]))) + int(abs(int(ak["support"]) - int(fk["support"])))
		_check("偏差公式只取粮/兵/民三项绝对差 %s" % str(case["name"]), int(ar["gap"]) == expect_gap)
		_check("预测快照已封存在 archive %s" % str(case["name"]), (ar["forecast"] as Dictionary).has("grain") and (ar["actual"] as Dictionary).has("grain"))
	var calm_state: Dictionary = Rules.new_state("qin")
	var calm_pl: Dictionary = _valid_plan(calm_state, tiers_ok, 1)
	var calm_arc: Dictionary = Rules.settle_year(calm_state, tiers_ok, 1, calm_pl, "离线规则脑", "", [])
	_check("坦然从命时不记乌龙", not bool(calm_arc["wulong"]) and int(calm_arc["gap"]) < Content.WULONG_THRESHOLD)

	print("== 5. 有因果链的偏差事件 ==")
	var ev_state: Dictionary = Rules.new_state("chu")
	ev_state["support"] = 30
	var ev_ids: Dictionary = {"military": "M1", "diplomacy": "D1", "economy": "E5", "education": "A1", "reform": "R3"}
	var ev_sim: Dictionary = Rules.simulate_year(ev_state, ev_ids, _tiers(0, 0, 0, 0), 2)
	var heavy: bool = false
	for e in ev_sim["special_events"]:
		if str(e.get("id", "")) == "heavy_tax":
			heavy = true
			_check("急敛失民带因由与后果", str(e.get("cause", "")).contains("横征急敛") and str(e.get("consequence", "")).contains("民心"))
	_check("民心 30 时横征急敛触发『急敛失民』", heavy)
	var ev_state2: Dictionary = Rules.new_state("chu")
	ev_state2["support"] = 60
	var ev_sim2: Dictionary = Rules.simulate_year(ev_state2, ev_ids, _tiers(0, 0, 0, 0), 2)
	var heavy2: bool = false
	for e in ev_sim2["special_events"]:
		if str(e.get("id", "")) == "heavy_tax":
			heavy2 = true
	_check("民心 60 时同一方案不触发，证明来自国情冲突而非纯随机", not heavy2)

	print("== 6. 批注：满意度 + 文字；转给国君后读到并清除待办 ==")
	var ann_state: Dictionary = Rules.new_state("jin")
	var a1: Dictionary = Rules.upsert_annotation(ann_state, -518, "satisfied", "今年粮仓尚稳，但太急着扩军。", true)
	_check("新增一条批注并分配 ID", int(a1["id"]) == 1 and (ann_state["annotations"] as Array).size() == 1)
	_check("已转国君且未读的批注进入待办", Rules.pending_annotations(ann_state).size() == 1)
	var a2: Dictionary = Rules.upsert_annotation(ann_state, -518, "mixed", "改口：扩军有度便好。", false)
	_check("同一年再次批注是修改而非叠加", int(a2["id"]) == 1 and (ann_state["annotations"] as Array).size() == 1 and str(a2["rating"]) == "mixed" and not bool(a2["shared"]))
	_check("改成本人不转交后，待办清空", Rules.pending_annotations(ann_state).is_empty())
	Rules.upsert_annotation(ann_state, -518, "mixed", "改口：扩军有度便好。", true)
	var pending: Array = Rules.pending_annotations(ann_state).duplicate(true)
	_check("再次转交后重新待办", pending.size() == 1)
	var ann_plan: Dictionary = _valid_plan(ann_state, tiers_ok, 1)
	ann_plan["annotation_reply"] = "寡人已阅：扩军只备边，不再滥征。"
	var ann_year: int = int(ann_state["year"])
	Rules.settle_year(ann_state, tiers_ok, 1, ann_plan, "离线规则脑", "", pending)
	Rules.mark_annotations_read(ann_state, pending, str(ann_plan["annotation_reply"]), ann_year)
	_check("国君读过后：待办为空、seen=true、回复与年份已保存", Rules.pending_annotations(ann_state).is_empty() and bool(ann_state["annotations"][0]["seen"]) and str(ann_state["annotations"][0]["reply"]).contains("扩军只备边") and int(ann_state["annotations"][0]["reply_year"]) == ann_year)
	Rules.upsert_annotation(ann_state, -518, "mixed", "改口：扩军有度便好。", true)
	_check("修改旧批注会重置 seen/reply，来年国君重新读到", not bool(ann_state["annotations"][0]["seen"]) and str(ann_state["annotations"][0]["reply"]) == "" and Rules.pending_annotations(ann_state).size() == 1)

	print("== 7. 三年闭环与终局 ==")
	for nid in Content.NATIONS.keys():
		var run_state: Dictionary = Rules.new_state(str(nid))
		var annual_gaps: Array = []
		var done_at: int = -1
		var last_ending: Dictionary = {}
		for i in range(3):
			var plan3: Dictionary = _valid_plan(run_state, tiers_ok, 1)
			var arc3: Dictionary = Rules.settle_year(run_state, tiers_ok, 1, plan3, "离线规则脑", "", Rules.pending_annotations(run_state))
			annual_gaps.append(int(arc3["gap"]))
			if bool(run_state.get("finished", false)):
				done_at = i + 1
				last_ending = run_state.get("ending", {})
				break
			run_state["year"] = int(run_state["year"]) + 1
		_check("%s 连续跑到第三年才终局" % str(nid), done_at == 3)
		_check("%s 终局是周鼎南迁事件且不是资源崩溃" % str(nid), bool(run_state.get("finished", false)) and not last_ending.is_empty() and bool(last_ending.get("zhou_reached", false)) and ["hegemon", "hold", "junior"].has(str(last_ending.get("kind", ""))), str(last_ending))
		_check("%s 终局年份为公元前 516 年" % str(nid), int(last_ending.get("year", 0)) == -516)
		_check("%s 三年史册完整（3 条档案）" % str(nid), (run_state["history"] as Array).size() == 3, "gaps=%s history=%d ending=%s" % [str(annual_gaps), (run_state["history"] as Array).size(), str(last_ending)])
		var summary: String = Rules.build_share_summary(run_state)
		_check("%s 战报摘要含终局与三年" % str(nid), summary.contains(str(last_ending.get("title", ""))) and summary.contains("518") and summary.contains("516"))
		var md: String = Rules.export_archive_markdown(run_state)
		_check("%s 《天意录》导出含公元前年份与终局" % str(nid), md.contains("公元前518年") and md.contains("公元前516年") and md.contains(str(last_ending.get("title", ""))))

	print("")
	print("== 结果：%d 通过，%d 失败 ==" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)
