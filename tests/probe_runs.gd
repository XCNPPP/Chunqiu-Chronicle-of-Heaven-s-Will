extends SceneTree
## 临时平衡探针：几套合法（≤15 点）天意方案下，离线国君连跑三年的结局。

const Content = preload("res://src/content.gd")
const Rules = preload("res://src/rules.gd")
const OfflineBrain = preload("res://src/offline_brain.gd")


func _initialize() -> void:
	var schemes: Array = [
		{"label": "大吉·中吉·小吉·小吉", "tiers": {"military": 4, "diplomacy": 3, "economy": 2, "education": 2}, "adv": 1},
		{"label": "中吉·中吉·中吉·小吉", "tiers": {"military": 3, "diplomacy": 3, "economy": 3, "education": 2}, "adv": 1},
		{"label": "小吉·中吉·中吉·中吉", "tiers": {"military": 2, "diplomacy": 3, "economy": 3, "education": 3}, "adv": 1},
		{"label": "中吉·小吉·大吉·小吉", "tiers": {"military": 3, "diplomacy": 2, "economy": 4, "education": 2}, "adv": 1},
		{"label": "小吉·小吉·大吉·中吉", "tiers": {"military": 2, "diplomacy": 2, "economy": 4, "education": 3}, "adv": 2},
	]
	for nation_id in Content.NATIONS.keys():
		for scheme in schemes:
			var tiers: Dictionary = scheme["tiers"]
			var cost: int = 0
			for dir in Content.DIRECTIONS:
				cost += Rules.tier_cost(int(tiers[dir]))
			if cost > Content.TOTAL_MANDATE_POINTS:
				print("ILLEGAL %s %s cost=%d" % [str(nation_id), str(scheme["label"]), cost])
				continue
			var state: Dictionary = Rules.new_state(str(nation_id))
			var gaps: Array = []
			var wulongs: int = 0
			for y in range(3):
				var plan: Dictionary = OfflineBrain.choose(state, tiers, int(scheme["adv"]))
				var arc: Dictionary = Rules.settle_year(state, tiers, int(scheme["adv"]), plan, "offline", "", [])
				gaps.append(int(arc["gap"]))
				if bool(arc["wulong"]):
					wulongs += 1
				state["year"] = int(state["year"]) + 1
			var ending: Dictionary = state.get("ending", {})
			print("%s %s cost=%d | gaps=%s wulong=%d | %s %s | g/m/s=%d/%d/%d p=%d vs r=%d" % [str(nation_id), str(scheme["label"]), cost, str(gaps), wulongs, str(ending.get("title", "?")), str(ending.get("seal", "?")), int(state["grain"]), int(state["military"]), int(state["support"]), Rules.power(state), int(state["rival_score"])])
	quit()
