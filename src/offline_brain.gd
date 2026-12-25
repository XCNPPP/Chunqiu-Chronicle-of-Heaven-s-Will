extends RefCounted
## 离线议政脑：没有 Ollama 也能跑通闭环的“规则国君”。
## 它根据国情、秉性、天意与批注，从合法候选里选 ID；只产出意愿与理由，不碰状态。

const Content = preload("res://src/content.gd")
const Rules = preload("res://src/rules.gd")


static func choose(state: Dictionary, tiers: Dictionary, advice_index: int) -> Dictionary:
	var legal: Dictionary = Rules.legal_all(state)
	var ruler: Dictionary = state.get("brain", {})
	var plan: Dictionary = {}
	for dir in Content.DIRECTIONS:
		var tier_idx: int = clampi(int(tiers.get(dir, 0)), 0, 4)
		var bonus: float = Rules.tier_bonus(tier_idx)
		var pick: Dictionary = _pick_policy(state, ruler, legal[dir], dir, tier_idx, bonus)
		var option: Dictionary = pick["option"]
		plan[dir] = {
			"option": str(option["id"]),
			"reason": _policy_reason(state, dir, option, tier_idx),
			"omen_reading": _omen_reading(tier_idx, option),
		}
	var reform_pick: Dictionary = _pick_reform(state, ruler, advice_index)
	var reform: Dictionary = reform_pick["option"]
	plan["reform"] = {
		"option": str(reform["id"]),
		"reason": _reform_reason(state, advice_index, reform),
	}
	plan["annotation_reply"] = _annotation_reply(state)
	return plan


static func _weights_for(state: Dictionary, ruler: Dictionary) -> Dictionary:
	var w: Dictionary = ruler.get("weights", {}).duplicate(true)
	if int(state.get("grain", 0)) < 30:
		w["grain"] = float(w.get("grain", 1.0)) + 0.30
	if int(state.get("support", 0)) < 34:
		w["support"] = float(w.get("support", 1.0)) + 0.32
	if int(state.get("military", 0)) < 26:
		w["military"] = float(w.get("military", 1.0)) + 0.25
	if Rules.power(state) < int(state.get("rival_score", 0)) - 6:
		w["rival"] = float(w.get("rival", 1.0)) + 0.22
	return w


static func _effect_utility(effects: Dictionary, weights: Dictionary) -> float:
	var u: float = 0.0
	u += float(effects.get("grain", 0)) * float(weights.get("grain", 1.0))
	u += float(effects.get("military", 0)) * float(weights.get("military", 1.0))
	u += float(effects.get("support", 0)) * float(weights.get("support", 1.0))
	# effects.rival_growth 为负是有利：压低对手增速。
	u += -float(effects.get("rival_growth", 0)) * float(weights.get("rival", 1.0))
	return u


static func _jitter(state: Dictionary, key: String) -> float:
	var raw: String = "%s|%s|%s" % [str(state.get("seed", 1)), str(state.get("year", 0)), key]
	var h: int = hash(raw)
	return float(posmod(h, 2001)) / 1000.0 - 1.0


static func _pick_policy(state: Dictionary, ruler: Dictionary, options: Array, direction: String, tier_idx: int, bonus: float) -> Dictionary:
	var weights: Dictionary = _weights_for(state, ruler)
	var want: int = Rules.tier_ambition(tier_idx)
	var ideal: float = float(ruler.get("ideal_ambition", 2.5))
	var amb_pen: float = float(ruler.get("ambition_penalty", 0.6))
	var respect: float = float(ruler.get("turtle_respect", 0.45))
	# 天意越高越有约束力；凶则是“神意淡薄”，并非诅咒。
	var omen_step: float = respect * (0.60 + 0.40 * float(want) / 5.0) * 4.2
	var best: Dictionary = options[0]
	var best_score: float = -1e18
	for option in options:
		var amb: int = int(option.get("ambition", 1))
		var eff: Dictionary = Rules.effective_effects(option, direction, bonus)
		var score: float = _effect_utility(eff, weights)
		score -= float(abs(amb - want)) * omen_step
		score -= float(abs(float(amb) - ideal)) * amb_pen
		score += _jitter(state, direction + ":" + str(option.get("id", ""))) * 0.20
		if score > best_score + 0.0001:
			best_score = score
			best = option
	return {"option": best, "score": best_score}


static func _pick_reform(state: Dictionary, ruler: Dictionary, advice_index: int) -> Dictionary:
	var weights: Dictionary = _weights_for(state, ruler)
	var years_left: int = max(1, int(state.get("final_year", Content.FINAL_YEAR)) - int(state.get("year", Content.START_YEAR)) + 1)
	var shibu: float = float(ruler.get("shibu_respect", 0.30))
	var old_level: int = int(state.get("reform_level", 0))
	var advised_id: String = str(Content.REFORM_OPTIONS[clampi(advice_index, 0, 2)]["id"])
	var best: Dictionary = Content.REFORM_OPTIONS[0]
	var best_score: float = -1e18
	for option in Content.REFORM_OPTIONS:
		var eff: Dictionary = option.get("effects", {})
		var score: float = _effect_utility(eff, weights)
		var gained: int = clampi(old_level + int(option.get("reform_delta", 0)), 0, Content.MAX_REFORM_LEVEL) - old_level
		# 未来红利按 0.6 折现；国君短视或保守时不会为远期收益孤注一掷。
		score += float(gained) * float(Content.REFORM_INCOME_PER_LEVEL) * float(years_left) \
			* float(weights.get("grain", 1.0)) * 0.60
		if str(option.get("id", "")) == advised_id:
			score += shibu * 6.0
		var post_support: int = int(state.get("support", 0)) + int(eff.get("support", 0))
		if post_support < 30:
			score -= float(30 - post_support) * 0.50
		score += _jitter(state, "reform:" + str(option.get("id", ""))) * 0.16
		if score > best_score + 0.0001:
			best_score = score
			best = option
	return {"option": best, "score": best_score}


static func _context_clause(state: Dictionary) -> String:
	var weak: Array[String] = []
	if int(state.get("grain", 0)) < 30:
		weak.append("仓廪不丰")
	if int(state.get("military", 0)) < 28:
		weak.append("甲兵未整")
	if int(state.get("support", 0)) < 36:
		weak.append("民心未固")
	if int(state.get("rival_score", 0)) - Rules.power(state) > 6:
		weak.append("霸势逼人")
	if weak.is_empty():
		return "府库粗安、边鄙无事"
	return "、".join(weak)


static func _policy_reason(state: Dictionary, direction: String, option: Dictionary, tier_idx: int) -> String:
	var tier: String = Rules.tier_name(tier_idx)
	var want: int = Rules.tier_ambition(tier_idx)
	var amb: int = int(option.get("ambition", 1))
	var name: String = str(option.get("name", ""))
	var context: String = _context_clause(state)
	if amb == want:
		return "龟卜曰「%s」，臣奉为绳墨，行「%s」；今%s。" % [tier, name, context]
	if amb > want:
		return "龟卜止于「%s」，然臣观%s，以为机不可失，故越常度而行「%s」。" % [tier, context, name]
	return "龟卜曰「%s」，臣非不欲奋，然%s，故减其力而行「%s」。" % [tier, context, name]


static func _omen_reading(tier_idx: int, option: Dictionary) -> String:
	var tier: String = Rules.tier_name(tier_idx)
	var want: int = Rules.tier_ambition(tier_idx)
	var amb: int = int(option.get("ambition", 1))
	if amb == want:
		return "奉「%s」为绳墨，依力而行。" % tier
	if amb > want:
		return "只读作可乘之势，故越常度而行。"
	return "读作劝勉，然以国力为限，退守其度。"


static func _reform_reason(state: Dictionary, advice_index: int, option: Dictionary) -> String:
	var advice: Dictionary = Content.REFORM_ADVICE[clampi(advice_index, 0, 2)]
	var is_followed: bool = str(option.get("id", "")) == str(Content.REFORM_OPTIONS[clampi(advice_index, 0, 2)]["id"])
	var desc: String = str(option.get("desc", ""))
	if is_followed:
		return "筮卜曰「%s」，臣以为可采，故行「%s」；%s" % [str(advice["grade"]), str(option["name"]), desc]
	return "筮卜曰「%s」，臣审国情（%s），未全从卜，改行「%s」；%s" % [str(advice["grade"]), _context_clause(state), str(option["name"]), desc]


static func _annotation_reply(state: Dictionary) -> String:
	var pending: Array = Rules.pending_annotations(state)
	if pending.is_empty():
		return ""
	var last: Dictionary = pending[pending.size() - 1]
	var text: String = str(last.get("text", ""))
	var rating: String = str(last.get("rating", "尚可"))
	var parts: Array[String] = []
	if pending.size() > 1:
		parts.append("历年天意批注，臣已一并恭览。")
	else:
		parts.append("天意朱批，臣已焚香捧读。")
	var keyword: String = ""
	for kw in ["粮", "仓", "饥", "农", "税", "赋", "民", "兵", "战", "边", "改革", "新法", "卜", "天意"]:
		if text.find(kw) >= 0:
			keyword = kw
			break
	if keyword in ["粮", "仓", "饥", "农"]:
		parts.append("所忧者在仓廪，臣当先固民食。")
	elif keyword in ["税", "赋", "民"]:
		parts.append("所念者在民力，臣不敢过役。")
	elif keyword in ["兵", "战", "边"]:
		parts.append("所警者在兵事，臣已留意边备。")
	elif keyword in ["改革", "新法"]:
		parts.append("所论者在变法，臣当审慎行之。")
	elif keyword in ["卜", "天意"]:
		parts.append("所谕关于天命，臣谨识于心。")
	if rating == "离谱":
		parts.append("臣闻天意不悦，夙夜自省，不敢饰非。")
	elif rating == "满意":
		parts.append("蒙天意嘉许，臣敢不竭股肱之力。")
	else:
		parts.append("天意以为尚可，臣当作警策，未敢自满。")
	var result: String = "".join(parts)
	if result.length() > 170:
		result = result.substr(0, 170) + "…"
	return result
