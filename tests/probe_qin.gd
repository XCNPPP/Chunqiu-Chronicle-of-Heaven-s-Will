extends SceneTree
## 临时平衡探针：秦国国君对龟卜的敬畏强度，怎样影响“天意预期 vs 实际”的偏离。

const Content = preload("res://src/content.gd")
const Rules = preload("res://src/rules.gd")
const OfflineBrain = preload("res://src/offline_brain.gd")


func _initialize() -> void:
	for respect in [0.38, 0.32, 0.27, 0.22, 0.17, 0.12]:
		var best_gap: int = 0
		var best: Dictionary = {}
		var count20: int = 0
		var count16: int = 0
		for m in range(5):
			for d in range(5):
				for e in range(5):
					for a in range(5):
						for advice in range(3):
							var tiers: Dictionary = {"military": m, "diplomacy": d, "economy": e, "education": a}
							var state: Dictionary = Rules.new_state("qin")
							state["brain"]["turtle_respect"] = float(respect)
							var plan: Dictionary = OfflineBrain.choose(state, tiers, advice)
							var arc: Dictionary = Rules.settle_year(state, tiers, advice, plan, "offline", "", [])
							var gap: int = int(arc["gap"])
							if gap >= 20:
								count20 += 1
							if gap >= 16:
								count16 += 1
							if gap > best_gap:
								best_gap = gap
								best = {"m": m, "d": d, "e": e, "a": a, "adv": advice}
		print("respect=%.2f max=%d >=16:%d >=20:%d best=%s" % [float(respect), best_gap, count16, count20, str(best)])
	quit()
