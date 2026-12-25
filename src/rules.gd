extends RefCounted
## 规则层：生成合法候选、校验意愿、结算状态。
## LLM / 离线规则脑只输出“选哪个、为什么”，绝不直接写资源。

const Content = preload("res://src/content.gd")


static func new_state(nation_id: String, seed_value: int = 1) -> Dictionary:
	var nation: Dictionary = Content.NATIONS[nation_id].duplicate(true)
	return {
		"nation_id": nation_id,
		"name": str(nation["name"]),
		"ruler": str(nation["ruler"]),
		"epithet": str(nation["epithet"]),
		"persona": str(nation["persona"]),
		"intro": str(nation["intro"]),
		"brain": nation["brain"].duplicate(true),
		"rival_name": str(nation["rival_name"]),
		"rival_score": int(nation["rival_score"]),
		"grain": int(nation["grain"]),
		"military": int(nation["military"]),
		"support": int(nation["support"]),
		"reform_level": 0,
		"year": Content.START_YEAR,
		"start_year": Content.START_YEAR,
		"final_year": Content.FINAL_YEAR,
		"seed": seed_value,
		"history": [],
		"annotations": [],
		"next_annotation_id": 1,
		"finished": false,
		"ending": {},
	}


static func power(res: Dictionary) -> int:
	var g: float = float(res.get("grain", 0))
	var m: float = float(res.get("military", 0))
	var s: float = float(res.get("support", 0))
	return roundi(g * float(Content.POWER_WEIGHTS["grain"]) + m * float(Content.POWER_WEIGHTS["military"]) + s * float(Content.POWER_WEIGHTS["support"]))


static func tier_cost(tier_idx: int) -> int:
	return Content.TIER_COSTS[clampi(tier_idx, 0, 4)]


static func tier_bonus(tier_idx: int) -> float:
	return 0.05 * float(clampi(tier_idx, 0, 4))


static func tier_ambition(tier_idx: int) -> int:
	return clampi(tier_idx, 0, 4) + 1


static func tier_constraint(tier_idx: int) -> float:
	return float(clampi(tier_idx, 0, 4) + 1) / 5.0


static func tier_name(tier_idx: int) -> String:
	return Content.TIER_NAMES[clampi(tier_idx, 0, 4)]


static func validate_alloc(tiers: Dictionary) -> Dictionary:
	var used: int = 0
	for dir in Content.DIRECTIONS:
		if not tiers.has(dir):
			return {"ok": false, "used": used, "remaining": Content.TOTAL_MANDATE_POINTS - used, "message": "尚有方向没有领受天意。"}
		var t: int = int(tiers[dir])
		if t < 0 or t > 4:
			return {"ok": false, "used": used, "remaining": Content.TOTAL_MANDATE_POINTS - used, "message": "天意等第不合法。"}
		used += Content.TIER_COSTS[t]
	if used > Content.TOTAL_MANDATE_POINTS:
		return {"ok": false, "used": used, "remaining": 0, "message": "天意点超出十五点，不能降下互相矛盾的重命。"}
	return {
		"ok": true,
		"used": used,
		"remaining": Content.TOTAL_MANDATE_POINTS - used,
		"message": "可用 %d 点，尚余 %d 点；未用点数岁末清零。" % [used, Content.TOTAL_MANDATE_POINTS - used],
	}


static func legal_options(state: Dictionary, direction: String) -> Array:
	var out: Array = []
	for option in Content.OPTIONS[direction]:
		if int(state.get("grain", 0)) < int(option.get("min_grain", 0)):
			continue
		if int(state.get("military", 0)) < int(option.get("min_military", 0)):
			continue
		if int(state.get("support", 0)) < int(option.get("min_support", 0)):
			continue
		out.append(option)
	return out


static func legal_all(state: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for dir in Content.DIRECTIONS:
		out[dir] = legal_options(state, dir)
	return out


static func option_by_id(direction: String, option_id: String) -> Variant:
	for option in Content.OPTIONS[direction]:
		if str(option["id"]) == option_id:
			return option
	return null


static func reform_by_id(reform_id: String) -> Variant:
	for option in Content.REFORM_OPTIONS:
		if str(option["id"]) == reform_id:
			return option
	return null


## 第一版筮卜三案始终合法；规则层仍以显式函数收口，方便以后加限制。
static func legal_reform(_state: Dictionary) -> Array:
	return Content.REFORM_OPTIONS


static func effective_effects(option: Dictionary, direction: String, bonus: float) -> Dictionary:
	var eff: Dictionary = option.get("effects", {}).duplicate(true)
	var field: String = str(Content.BOOST_FIELD.get(direction, ""))
	if field != "" and bonus > 0.0 and float(eff.get(field, 0)) > 0.0:
		eff[field] = roundi(float(eff[field]) * (1.0 + bonus))
	return eff


static func format_effects(effects: Dictionary) -> String:
	var parts: Array[String] = []
	for key in Content.EFFECT_ORDER:
		var v: int = int(effects.get(key, 0))
		if v == 0:
			continue
		var sign_str: String = "+" if v > 0 else ""
		parts.append("%s %s%d" % [str(Content.EFFECT_LABELS[key]), sign_str, v])
	if parts.is_empty():
		return "无增减"
	return " · ".join(parts)


static func expected_plan_ids(state: Dictionary, tiers: Dictionary, advice_index: int) -> Dictionary:
	var legal: Dictionary = legal_all(state)
	var ids: Dictionary = {}
	for dir in Content.DIRECTIONS:
		var want: int = tier_ambition(int(tiers.get(dir, 0)))
		var best_id: String = ""
		var best_diff: int = 999
		var best_ambition: int = 999
		for option in legal[dir]:
			var diff: int = int(abs(int(option["ambition"]) - want))
			var amb: int = int(option["ambition"])
			if diff < best_diff or (diff == best_diff and amb < best_ambition):
				best_diff = diff
				best_ambition = amb
				best_id = str(option["id"])
		ids[dir] = best_id
	ids["reform"] = str(Content.REFORM_OPTIONS[clampi(advice_index, 0, 2)]["id"])
	return ids


static func _apply_effects(res: Dictionary, effects: Dictionary) -> void:
	res["grain"] = float(res["grain"]) + float(effects.get("grain", 0))
	res["military"] = float(res["military"]) + float(effects.get("military", 0))
	res["support"] = float(res["support"]) + float(effects.get("support", 0))


static func _clamp_resources(res: Dictionary, reform_level: int, rival_score: int) -> Dictionary:
	var g: int = clampi(roundi(float(res["grain"])), 0, Content.MAX_RESOURCE)
	var m: int = clampi(roundi(float(res["military"])), 0, Content.MAX_RESOURCE)
	var s: int = clampi(roundi(float(res["support"])), 0, Content.MAX_RESOURCE)
	var r: int = clampi(roundi(float(rival_score)), 0, Content.MAX_RESOURCE)
	var lvl: int = clampi(reform_level, 0, Content.MAX_REFORM_LEVEL)
	var out: Dictionary = {
		"grain": g,
		"military": m,
		"support": s,
		"rival_score": r,
		"reform_level": lvl,
	}
	out["power"] = power(out)
	return out


## 纯结算函数：不改 state。预测和实际都走这里。
static func simulate_year(state: Dictionary, ids: Dictionary, tiers: Dictionary, advice_index: int) -> Dictionary:
	var res: Dictionary = {
		"grain": float(state.get("grain", 0)),
		"military": float(state.get("military", 0)),
		"support": float(state.get("support", 0)),
	}
	var logs: Array = []
	var special_events: Array = []
	var choice_effects: Dictionary = {}
	var rival_growth_mod: int = 0

	var reform: Variant = reform_by_id(str(ids.get("reform", "")))
	if reform == null:
		reform = Content.REFORM_OPTIONS[2]
	var reform_dict: Dictionary = reform
	var old_level: int = int(state.get("reform_level", 0))
	var new_level: int = clampi(old_level + int(reform_dict.get("reform_delta", 0)), 0, Content.MAX_REFORM_LEVEL)
	var reform_eff: Dictionary = reform_dict.get("effects", {}).duplicate(true)
	_apply_effects(res, reform_eff)
	logs.append({
		"kind": "reform",
		"title": "筮卜 · %s" % str(reform_dict["name"]),
		"text": "国君采「%s」：%s 变法进程 %d → %d。眼下 %s。" % [
			str(reform_dict["name"]), str(reform_dict.get("desc", "")), old_level, new_level, format_effects(reform_eff)
		],
		"effects": reform_eff.duplicate(true),
	})

	if str(reform_dict["id"]) == "R1" and int(state.get("support", 0)) < 35:
		res["support"] = float(res["support"]) - 4.0
		var ev: Dictionary = {
			"id": "reform_rush",
			"title": "令下而民疑",
			"cause": "岁首民心仅 %d，骤行厉法" % int(state.get("support", 0)),
			"consequence": "民观望不耕，民心再 -4",
			"effects": {"support": -4},
		}
		special_events.append(ev)
		logs.append({"kind": "event", "title": "偏差事件 · 令下而民疑", "text": "因由：%s。后果：%s。" % [str(ev["cause"]), str(ev["consequence"])]})

	for dir in Content.DIRECTIONS:
		var option_id: String = str(ids.get(dir, ""))
		var option: Variant = option_by_id(dir, option_id)
		if option == null:
			continue
		var opt: Dictionary = option
		var tier_idx: int = clampi(int(tiers.get(dir, 0)), 0, 4)
		var bonus: float = tier_bonus(tier_idx)
		var eff: Dictionary = effective_effects(opt, dir, bonus)
		_apply_effects(res, eff)
		rival_growth_mod += int(eff.get("rival_growth", 0))
		choice_effects[dir] = {
			"option": str(opt["id"]),
			"name": str(opt["name"]),
			"ambition": int(opt["ambition"]),
			"tier": tier_idx,
			"bonus": bonus,
			"base_effects": opt["effects"].duplicate(true),
			"effective_effects": eff.duplicate(true),
		}
		var pct: int = roundi(bonus * 100.0)
		logs.append({
			"kind": "policy",
			"direction": dir,
			"title": "%s · %s" % [str(Content.DIRECTION_INFO[dir]["label"]), str(opt["name"])],
			"text": "龟卜「%s」：%s增长加持 +%d%%，本项按此折算；国君选「%s」（力度 %d）：%s。" % [
				tier_name(tier_idx), str(Content.DIRECTION_INFO[dir]["label"]), pct,
				str(opt["name"]), int(opt["ambition"]), format_effects(eff)
			],
			"effects": eff.duplicate(true),
		})

	# 有因果链的偏差事件：由“政策 × 国情”触发，不凭空抽风。
	if str(ids.get("economy", "")) == "E5" and int(state.get("support", 0)) < 35:
		res["support"] = float(res["support"]) - 3.0
		var ev: Dictionary = {
			"id": "heavy_tax",
			"title": "急敛失民",
			"cause": "民本未固（岁首民心 %d），仍行横征急敛" % int(state.get("support", 0)),
			"consequence": "国人逃亡，民心再 -3",
			"effects": {"support": -3},
		}
		special_events.append(ev)
		logs.append({"kind": "event", "title": "偏差事件 · 急敛失民", "text": "因由：%s。后果：%s。" % [str(ev["cause"]), str(ev["consequence"])]})

	if (str(ids.get("military", "")) == "M4" or str(ids.get("military", "")) == "M5") and float(res["grain"]) < 15.0:
		res["military"] = float(res["military"]) - 2.0
		res["support"] = float(res["support"]) - 3.0
		var ev: Dictionary = {
			"id": "over_arm",
			"title": "穷兵而粮不继",
			"cause": "大兴甲兵后，府库余粮已不足十五",
			"consequence": "军心浮动：兵 -2、民心 -3",
			"effects": {"military": -2, "support": -3},
		}
		special_events.append(ev)
		logs.append({"kind": "event", "title": "偏差事件 · 穷兵而粮不继", "text": "因由：%s。后果：%s。" % [str(ev["cause"]), str(ev["consequence"])]})

	var defense_extra: int = 0
	if float(res["military"]) < 18.0:
		defense_extra = 2
		res["support"] = float(res["support"]) - 2.0
		var ev: Dictionary = {
			"id": "weak_defense",
			"title": "边备废弛",
			"cause": "扩军与外事之后，甲兵不足十八",
			"consequence": "邻国窥边：彼势增速额外 +2，民心 -2",
			"effects": {"rival_growth": 2, "support": -2},
		}
		special_events.append(ev)
		logs.append({"kind": "event", "title": "偏差事件 · 边备废弛", "text": "因由：%s。后果：%s。" % [str(ev["cause"]), str(ev["consequence"])]})

	# 岁计：常岁收成、口粮与军粮、甲兵折耗、民心疲敝、新法红利。
	var army_for_food: int = max(0, roundi(float(res["military"])))
	var consumption: int = Content.CONSUMPTION_BASE + int(floor(float(army_for_food) / float(Content.CONSUMPTION_PER_MILITARY)))
	var reform_income: int = new_level * Content.REFORM_INCOME_PER_LEVEL
	var grain_delta: int = Content.BASE_HARVEST - consumption + reform_income
	res["grain"] = float(res["grain"]) + float(grain_delta)
	res["military"] = float(res["military"]) - float(Content.MILITARY_ATTRITION)
	res["support"] = float(res["support"]) - float(Content.SUPPORT_FATIGUE)
	logs.append({
		"kind": "baseline",
		"title": "岁计 · 仓廪与府库",
		"text": "常岁入仓 +%d；军粮与口粮 -%d（%d 兵按每八人一石计）；新法红利 +%d；甲兵折耗 -%d；民心疲敝 -%d。" % [
			Content.BASE_HARVEST, consumption, army_for_food, reform_income, Content.MILITARY_ATTRITION, Content.SUPPORT_FATIGUE
		],
		"grain_net": grain_delta,
	})

	# 脚本对手：按规则自动增长；外交与部分军事选择可压低其增速。
	var rival_growth: int = max(0, Content.BASE_RIVAL_GROWTH + rival_growth_mod + defense_extra)
	var new_rival: int = clampi(int(state.get("rival_score", 0)) + rival_growth, 0, Content.MAX_RESOURCE)
	logs.append({
		"kind": "rival",
		"title": "%s · 霸势滋长" % str(state.get("rival_name", "对手")),
		"text": "%s今年霸势 +%d（常势 +%d，受外交与军事牵制 %d%s）。" % [
			str(state.get("rival_name", "对手")), rival_growth, Content.BASE_RIVAL_GROWTH,
			rival_growth_mod, "；边备废弛 +%d" % defense_extra if defense_extra > 0 else ""
		],
	})

	var snapshot: Dictionary = _clamp_resources(res, new_level, new_rival)
	return {
		"snapshot": snapshot,
		"choice_effects": choice_effects,
		"logs": logs,
		"special_events": special_events,
		"rival_growth": rival_growth,
		"rival_growth_mod": rival_growth_mod,
		"defense_extra": defense_extra,
		"reform_income": reform_income,
		"consumption": consumption,
		"harvest": Content.BASE_HARVEST,
	}


static func forecast_year(state: Dictionary, tiers: Dictionary, advice_index: int) -> Dictionary:
	var expected_ids: Dictionary = expected_plan_ids(state, tiers, advice_index)
	var sim: Dictionary = simulate_year(state, expected_ids, tiers, advice_index)
	sim["expected_ids"] = expected_ids
	return sim


static func sanitize_ai_plan(raw: Dictionary, state: Dictionary, _tiers: Dictionary, _advice_index: int) -> Dictionary:
	var legal: Dictionary = legal_all(state)
	var out: Dictionary = {}
	var notes: Array[String] = []
	for dir in Content.DIRECTIONS:
		var entry: Variant = raw.get(dir, {})
		var opt_id: String = ""
		var reason: String = ""
		var reading: String = ""
		if typeof(entry) == TYPE_DICTIONARY:
			var d: Dictionary = entry
			opt_id = str(d.get("option", ""))
			reason = _clean_text(str(d.get("reason", "")), 90)
			reading = _clean_text(str(d.get("omen_reading", "")), 70)
		elif typeof(entry) == TYPE_STRING:
			opt_id = str(entry)
		var valid: bool = false
		for option in legal[dir]:
			if str(option["id"]) == opt_id:
				valid = true
				break
		if not valid:
			var label: String = str(Content.DIRECTION_INFO[dir]["label"])
			notes.append("%s：候选「%s」不在合法白名单，已交回离线议政补定。" % [label, opt_id if opt_id != "" else "（空）"])
			opt_id = ""
		out[dir] = {"option": opt_id, "reason": reason, "omen_reading": reading}

	var r_entry: Variant = raw.get("reform", {})
	var r_id: String = ""
	var r_reason: String = ""
	if typeof(r_entry) == TYPE_DICTIONARY:
		var rd: Dictionary = r_entry
		r_id = str(rd.get("option", ""))
		r_reason = _clean_text(str(rd.get("reason", "")), 110)
	elif typeof(r_entry) == TYPE_STRING:
		r_id = str(r_entry)
	if reform_by_id(r_id) == null:
		notes.append("变法：候选「%s」不在合法白名单，已交回离线议政补定。" % (r_id if r_id != "" else "（空）"))
		r_id = ""
	out["reform"] = {"option": r_id, "reason": r_reason}
	out["annotation_reply"] = _clean_text(str(raw.get("annotation_reply", "")), 180)
	return {"plan": out, "notes": notes, "complete": notes.is_empty()}


static func _clean_text(text: String, max_len: int) -> String:
	var cleaned: String = text.strip_edges()
	cleaned = cleaned.replace("\r", " ").replace("\n", " ").replace("\t", " ")
	while cleaned.find("  ") >= 0:
		cleaned = cleaned.replace("  ", " ")
	if cleaned.length() > max_len:
		cleaned = cleaned.substr(0, max_len) + "…"
	return cleaned


static func pending_annotations(state: Dictionary) -> Array:
	var out: Array = []
	for ann in state.get("annotations", []):
		if bool(ann.get("shared", false)) and not bool(ann.get("seen", false)):
			out.append(ann)
	return out


static func mark_annotations_read(state: Dictionary, annotations: Array, reply: String, reply_year: int) -> void:
	var ids: Dictionary = {}
	for ann in annotations:
		ids[int(ann.get("id", -1))] = true
	for ann in state.get("annotations", []):
		if ids.has(int(ann.get("id", -2))):
			ann["seen"] = true
			ann["reply"] = reply
			ann["reply_year"] = reply_year


static func add_annotation(state: Dictionary, year: int, rating: String, text: String, shared: bool) -> Dictionary:
	var ann: Dictionary = {
		"id": int(state.get("next_annotation_id", 1)),
		"year": year,
		"rating": rating,
		"text": _clean_text(text, 160),
		"shared": shared,
		"seen": false,
		"reply": "",
		"reply_year": 0,
	}
	state["next_annotation_id"] = int(ann["id"]) + 1
	if not state.has("annotations"):
		state["annotations"] = []
	state["annotations"].append(ann)
	return ann


static func annotation_for_year(state: Dictionary, year: int) -> Dictionary:
	for ann in state.get("annotations", []):
		if int(ann.get("year", -1)) == year:
			return ann
	return {}


## 每年只留一条批注：重复落印是修改，不另记一条。
static func upsert_annotation(state: Dictionary, year: int, rating: String, text: String, shared: bool) -> Dictionary:
	var existing: Dictionary = annotation_for_year(state, year)
	if existing.is_empty():
		return add_annotation(state, year, rating, text, shared)
	existing["rating"] = rating
	existing["text"] = _clean_text(text, 160)
	existing["shared"] = shared
	existing["seen"] = false
	existing["reply"] = ""
	existing["reply_year"] = 0
	return existing


static func _option_name(direction: String, option_id: String) -> String:
	var opt: Variant = option_by_id(direction, option_id)
	return str(opt["name"]) if opt != null else "—"


static func _signed_int(value: int) -> String:
	return ("+%d" % value) if value > 0 else str(value)


static func export_archive_markdown(state: Dictionary) -> String:
	var lines: Array[String] = []
	lines.append("# 《天意录》· 春秋议政记")
	lines.append("")
	lines.append("- 国君：%s（%s）" % [str(state.get("ruler", "")), str(state.get("name", ""))])
	lines.append("- 国风：%s" % str(state.get("persona", "")))
	if not state.get("ending", {}).is_empty():
		lines.append("- 结局：%s" % str(state.get("ending", {}).get("title", "")))
	var wulong_count: int = 0
	for archive in state.get("history", []):
		if bool(archive.get("wulong", false)):
			wulong_count += 1
	lines.append("- 乌龙事件：%d 次" % wulong_count)
	lines.append("")
	for archive in state.get("history", []):
		var year: int = int(archive.get("year", 0))
		var f: Dictionary = archive.get("forecast", {})
		var a: Dictionary = archive.get("actual", {})
		var tiers: Dictionary = archive.get("tiers", {})
		lines.append("## 公元前%d年" % abs(year))
		lines.append("")
		var omen_parts: Array[String] = []
		for dir in Content.DIRECTIONS:
			omen_parts.append("%s=%s" % [str(Content.DIRECTION_INFO[dir]["label"]), tier_name(int(tiers.get(dir, 0)))])
		lines.append("- 天意：" + "、".join(omen_parts))
		lines.append("- 筮卜：%s（建议%s）" % [str(Content.REFORM_ADVICE[clampi(int(archive.get("advice_index", 0)), 0, 2)]["grade"]), str(Content.REFORM_ADVICE[clampi(int(archive.get("advice_index", 0)), 0, 2)]["name"])])
		lines.append("- 天意预期：粮 %d、兵 %d、民心 %d；国势 %d；%s霸势 %d" % [int(f.get("grain", 0)), int(f.get("military", 0)), int(f.get("support", 0)), int(f.get("power", 0)), str(state.get("rival_name", "对手")), int(f.get("rival_score", 0))])
		lines.append("- 岁末实际：粮 %d、兵 %d、民心 %d；国势 %d；%s霸势 %d" % [int(a.get("grain", 0)), int(a.get("military", 0)), int(a.get("support", 0)), int(a.get("power", 0)), str(state.get("rival_name", "对手")), int(a.get("rival_score", 0))])
		lines.append("- 偏差合计：%d（阈值 %d）%s" % [int(archive.get("gap", 0)), Content.WULONG_THRESHOLD, " → **乌龙事件**" if bool(archive.get("wulong", false)) else ""])
		lines.append("- 议政来源：%s" % str(archive.get("brain_source", "离线规则脑")))
		if str(archive.get("brain_note", "")) != "":
			lines.append("  > %s" % str(archive.get("brain_note", "")))
		var dream_record: Dictionary = archive.get("dream", {})
		if not dream_record.is_empty() and (
			str(dream_record.get("sealed", "")) != ""
			or str(dream_record.get("reaction", "")) != ""
			or not (dream_record.get("transcript", []) as Array).is_empty()
		):
			lines.append("")
			lines.append("### 托梦密谈（岁前）")
			if str(dream_record.get("sealed", "")) != "":
				lines.append("- 封存的一句印记：%s" % str(dream_record.get("sealed", "")))
			if str(dream_record.get("reaction", "")) != "":
				lines.append("- 国君在梦中的回应：%s" % str(dream_record.get("reaction", "")))
			var dream_turns: Array = dream_record.get("transcript", [])
			if dream_turns.is_empty():
				lines.append("- 此后未再深谈，只留此一句入梦。")
			else:
				for turn in dream_turns:
					if not (turn is Dictionary):
						continue
					var speaker: String = "天意" if str(turn.get("role", "")) == "user" else "国君"
					var said: String = str(turn.get("text", "")).strip_edges()
					if said != "":
						lines.append("- **%s**：%s" % [speaker, said])
			lines.append("  > 托梦只影响国君的议政选择与说法，不改变资源、合法性或结算公式。")
		lines.append("")
		lines.append("### 国君四议")
		for dir in Content.DIRECTIONS:
			var entry: Dictionary = archive.get("plan", {}).get(dir, {})
			var opt_name: String = _option_name(dir, str(entry.get("option", "")))
			lines.append("- **%s · %s**：%s" % [str(Content.DIRECTION_INFO[dir]["label"]), opt_name, str(entry.get("reason", ""))])
			if str(entry.get("omen_reading", "")) != "":
				lines.append("  - 对天意的理解：%s" % str(entry.get("omen_reading", "")))
		var reform_entry: Dictionary = archive.get("plan", {}).get("reform", {})
		var reform_option: Variant = reform_by_id(str(reform_entry.get("option", "")))
		lines.append("- **变法 · %s**：%s" % [str(reform_option["name"]) if reform_option != null else "—", str(reform_entry.get("reason", ""))])
		if str(archive.get("annotation_reply", "")) != "":
			lines.append("")
			lines.append("> 国君对天意朱批的回话：%s" % str(archive.get("annotation_reply", "")))
		if bool(archive.get("wulong", false)):
			lines.append("")
			lines.append("> **乌龙事件**：乌黑的龙自天穹一闪而过——卜辞所期与岁末实录，竟相去甚远。")
			var devs: Array = archive.get("deviations", [])
			for dev in devs:
				if bool(dev.get("deviated", false)):
					lines.append("- %s：卜意所料「%s」，国君实取「%s」（偏离 %s 级）" % [str(dev.get("label", "")), str(dev.get("expected", "")), str(dev.get("actual", "")), _signed_int(int(dev.get("ambition_gap", 0)))])
		lines.append("")
		lines.append("### 岁末实录")
		for log in archive.get("logs", []):
			lines.append("- %s：%s" % [str(log.get("title", "")), str(log.get("text", ""))])
		var ann: Dictionary = {}
		for candidate in state.get("annotations", []):
			if int(candidate.get("year", -1)) == year:
				ann = candidate
				break
		lines.append("")
		if ann.is_empty():
			lines.append("### 天意批注（满意度）")
			lines.append("（本年未落印）")
		else:
			lines.append("### 天意批注（满意度）")
			lines.append("- 评：**%s**%s" % [str(ann.get("rating", "尚可")), "（曾转给国君）" if bool(ann.get("shared", false)) else "（留作私览）"])
			if str(ann.get("text", "")) != "":
				lines.append("- 批语：%s" % str(ann.get("text", "")))
			if str(ann.get("reply", "")) != "":
				lines.append("- 国君回话：%s" % str(ann.get("reply", "")))
		lines.append("")
		lines.append("")
	return "\n".join(lines)


## 适合直接粘到聊天框的短战报。
static func build_share_summary(state: Dictionary) -> String:
	var wulong_years: Array[String] = []
	for archive in state.get("history", []):
		if bool(archive.get("wulong", false)):
			wulong_years.append("前%d" % abs(int(archive.get("year", 0))))
	var ending_title: String = str(state.get("ending", {}).get("title", "未终局"))
	var lines: Array[String] = []
	lines.append("【《天意录》战报】%s·%s → %s" % [str(state.get("name", "")), str(state.get("ruler", "")), ending_title])
	if not state.get("ending", {}).is_empty():
		lines.append(str(state.get("ending", {}).get("reason", "")))
	lines.append("岁末：粮%d / 兵%d / 民心%d ｜ 国势%d vs %s%d" % [int(state.get("grain", 0)), int(state.get("military", 0)), int(state.get("support", 0)), power(state), str(state.get("rival_name", "对手")), int(state.get("rival_score", 0))])
	lines.append("乌龙：%s" % ("、".join(wulong_years) if not wulong_years.is_empty() else "无"))
	for archive in state.get("history", []):
		var note: String = "乌龙" if bool(archive.get("wulong", false)) else "相符"
		lines.append("前%d：粮%d→预期%d/实%d｜兵%d→预期%d/实%d｜民心%d→预期%d/实%d（%s，偏差%d）" % [
			abs(int(archive.get("year", 0))), int(archive.get("state_before", {}).get("grain", 0)), int(archive.get("forecast", {}).get("grain", 0)), int(archive.get("actual", {}).get("grain", 0)),
			int(archive.get("state_before", {}).get("military", 0)), int(archive.get("forecast", {}).get("military", 0)), int(archive.get("actual", {}).get("military", 0)),
			int(archive.get("state_before", {}).get("support", 0)), int(archive.get("forecast", {}).get("support", 0)), int(archive.get("actual", {}).get("support", 0)),
			note, int(archive.get("gap", 0))
		])
	var last_sealed: String = ""
	for archive in state.get("history", []):
		var sealed: String = str(archive.get("dream", {}).get("sealed", "")).strip_edges()
		if sealed != "":
			last_sealed = sealed
	if last_sealed != "":
		lines.append("末次托梦印记：「%s」（只动心，不增数）" % last_sealed)
	lines.append("")
	lines.append("—— 天意在上，国君在朝。")
	return "\n".join(lines)


static func evaluate_ending(state: Dictionary, snapshot: Dictionary) -> Dictionary:
	var g: int = int(snapshot.get("grain", 0))
	var m: int = int(snapshot.get("military", 0))
	var s: int = int(snapshot.get("support", 0))
	var year: int = int(state.get("year", 0))
	var reached_zhou: bool = year >= int(state.get("final_year", Content.FINAL_YEAR))
	if g <= 0:
		return {
			"kind": "famine", "win": false, "title": "仓廪崩竭", "seal": "亡",
			"reason": "粮尽而国人离散，社稷不守。",
			"year": year, "zhou_reached": reached_zhou,
		}
	if s <= 0:
		return {
			"kind": "unrest", "win": false, "title": "民心尽失", "seal": "亡",
			"reason": "国人逐君，社稷倾覆。",
			"year": year, "zhou_reached": reached_zhou,
		}
	if m <= 0:
		return {
			"kind": "army", "win": false, "title": "甲兵尽散", "seal": "亡",
			"reason": "兵备全失，邻国并之，社稷倾覆。",
			"year": year, "zhou_reached": reached_zhou,
		}
	if not reached_zhou:
		return {}
	var p: int = int(snapshot.get("power", power(snapshot)))
	var r: int = int(snapshot.get("rival_score", 0))
	if p >= r + 5:
		return {
			"kind": "hegemon", "win": true, "title": "霸业初成", "seal": "胜",
			"reason": "周鼎南迁之际，你的国势已压过对手，诸侯侧目。",
			"year": year, "zhou_reached": true,
		}
	if p >= r - 2:
		return {
			"kind": "hold", "win": true, "title": "守国成功", "seal": "成",
			"reason": "乱世之中，存国而保民，已属不易。",
			"year": year, "zhou_reached": true,
		}
	return {
		"kind": "junior", "win": false, "title": "屈居人下", "seal": "败",
		"reason": "国尚存，而霸势落于人后；天命未改，来日方长。",
		"year": year, "zhou_reached": true,
	}


## 校验并结算一年。state 的资源只在这里被修改。
static func settle_year(
	state: Dictionary,
	tiers: Dictionary,
	advice_index: int,
	plan: Dictionary,
	brain_source: String,
	brain_note: String,
	pending_before: Array,
	dream_record: Dictionary = {}
) -> Dictionary:
	var year: int = int(state["year"])
	var before: Dictionary = {
		"grain": int(state["grain"]),
		"military": int(state["military"]),
		"support": int(state["support"]),
		"rival_score": int(state["rival_score"]),
		"reform_level": int(state["reform_level"]),
	}
	var expected_ids: Dictionary = expected_plan_ids(state, tiers, advice_index)
	var forecast_sim: Dictionary = simulate_year(state, expected_ids, tiers, advice_index)
	var actual_ids: Dictionary = {}
	for dir in Content.DIRECTIONS:
		actual_ids[dir] = str(plan.get(dir, {}).get("option", ""))
	actual_ids["reform"] = str(plan.get("reform", {}).get("option", ""))
	var actual_sim: Dictionary = simulate_year(state, actual_ids, tiers, advice_index)
	var f: Dictionary = forecast_sim["snapshot"]
	var a: Dictionary = actual_sim["snapshot"]
	var gap: int = int(abs(int(a["grain"]) - int(f["grain"]))) \
		+ int(abs(int(a["military"]) - int(f["military"]))) \
		+ int(abs(int(a["support"]) - int(f["support"])))
	var wulong: bool = gap >= Content.WULONG_THRESHOLD

	var deviations: Array = []
	for dir in Content.DIRECTIONS:
		var exp_opt: Variant = option_by_id(dir, str(expected_ids.get(dir, "")))
		var act_opt: Variant = option_by_id(dir, str(actual_ids.get(dir, "")))
		var exp_name: String = str(exp_opt["name"]) if exp_opt != null else "—"
		var act_name: String = str(act_opt["name"]) if act_opt != null else "—"
		var act_amb: int = int(act_opt["ambition"]) if act_opt != null else 0
		deviations.append({
			"label": str(Content.DIRECTION_INFO[dir]["label"]),
			"tier_name": tier_name(int(tiers.get(dir, 0))),
			"expected": exp_name,
			"actual": act_name,
			"ambition_gap": act_amb - tier_ambition(int(tiers.get(dir, 0))),
			"deviated": str(expected_ids.get(dir, "")) != str(actual_ids.get(dir, "")),
		})
	var exp_r: Variant = reform_by_id(str(expected_ids.get("reform", "")))
	var act_r: Variant = reform_by_id(str(actual_ids.get("reform", "")))
	deviations.append({
		"label": "变法",
		"tier_name": str(Content.REFORM_ADVICE[clampi(advice_index, 0, 2)]["grade"]),
		"expected": str(exp_r["name"]) if exp_r != null else "—",
		"actual": str(act_r["name"]) if act_r != null else "—",
		"ambition_gap": 0,
		"deviated": str(expected_ids.get("reform", "")) != str(actual_ids.get("reform", "")),
	})

	var logs: Array = actual_sim["logs"].duplicate(true)
	var zhou_event: bool = year >= int(state.get("final_year", Content.FINAL_YEAR))
	if zhou_event:
		logs.append({
			"kind": "history",
			"title": "王周失鼎 · 典籍礼器南迁",
			"text": "冬，王子朝奉周之典籍、礼器以奔楚。洛邑钟鼓失其旧序，礼崩乐坏至此昭然。本局至此终。",
		})

	var archive: Dictionary = {
		"year": year,
		"state_before": before.duplicate(true),
		"tiers": tiers.duplicate(true),
		"advice_index": advice_index,
		"expected_ids": expected_ids.duplicate(true),
		"actual_ids": actual_ids.duplicate(true),
		"forecast": f.duplicate(true),
		"actual": a.duplicate(true),
		"gap": gap,
		"wulong": wulong,
		"deviations": deviations,
		"logs": logs,
		"special_events": actual_sim["special_events"].duplicate(true),
		"choice_effects": actual_sim["choice_effects"].duplicate(true),
		"forecast_sim": forecast_sim.duplicate(true),
		"actual_sim": actual_sim.duplicate(true),
		"plan": plan.duplicate(true),
		"brain_source": brain_source,
		"brain_note": brain_note,
		"annotations_read": pending_before.duplicate(true),
		"annotation_reply": str(plan.get("annotation_reply", "")),
		"dream": dream_record.duplicate(true),
		"zhou_event": zhou_event,
	}

	# 唯一的状态写入口。
	state["grain"] = int(a["grain"])
	state["military"] = int(a["military"])
	state["support"] = int(a["support"])
	state["rival_score"] = int(a["rival_score"])
	state["reform_level"] = int(a["reform_level"])

	var ending: Dictionary = evaluate_ending(state, a)
	if not ending.is_empty():
		state["finished"] = true
		state["ending"] = ending.duplicate(true)
		archive["ending"] = ending.duplicate(true)
	else:
		archive["ending"] = {}
	if state.has("history"):
		state["history"].append(archive)
	else:
		state["history"] = [archive]
	return archive
