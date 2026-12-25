extends SceneTree
## 开发期探针：穷举四方向天意（每种 1～5 点）与三档筮卜，观察离线脑的偏离分布。

const Content = preload("res://src/content.gd")
const Rules = preload("res://src/rules.gd")
const OfflineBrain = preload("res://src/offline_brain.gd")


func _initialize() -> void:
	for nation_id in Content.NATIONS.keys():
		var rows: Array = []
		for m in range(5):
			for d in range(5):
				for e in range(5):
					for a in range(5):
						for advice in range(3):
							var tiers: Dictionary = {"military": m, "diplomacy": d, "economy": e, "education": a}
							var state: Dictionary = Rules.new_state(str(nation_id))
							var plan: Dictionary = OfflineBrain.choose(state, tiers, advice)
							var arc: Dictionary = Rules.settle_year(state, tiers, advice, plan, "offline", "", [])
							rows.append({"gap": int(arc["gap"]), "m": m, "d": d, "e": e, "a": a, "adv": advice})
		rows.sort_custom(func(x, y): return int(x["gap"]) > int(y["gap"]))
		var counts: Dictionary = {}
		for th in [12, 14, 16, 18, 19, 20, 22]:
			var n: int = 0
			for r in rows:
				if int(r["gap"]) >= th:
					n += 1
			counts[str(th)] = n
		print("== %s max=%d counts>=%s" % [str(nation_id), int(rows[0]["gap"]), str(counts)])
		for i in range(6):
			var r: Dictionary = rows[i]
			print("   gap=%d tiers=(%d,%d,%d,%d) adv=%d" % [int(r["gap"]), int(r["m"]), int(r["d"]), int(r["e"]), int(r["a"]), int(r["adv"])])
		# 找每个国家最均衡三档的推荐演示（贴近全1/2/3/4档的中位配置）
		for adv in range(3):
			var best: Dictionary = {}
			var best_score: float = -1e9
			for r in rows:
				if int(r["adv"]) != adv:
					continue
				var penalty: int = abs(int(r["m"]) - 2) + abs(int(r["d"]) - 2) + abs(int(r["e"]) - 2) + abs(int(r["a"]) - 2)
				var score: float = float(r["gap"]) - float(penalty) * 1.5
				if score > best_score:
					best_score = score
					best = r
			print("   adv=%d 适中演示: gap=%d tiers=(%d,%d,%d,%d)" % [adv, int(best["gap"]), int(best["m"]), int(best["d"]), int(best["e"]), int(best["a"])])
	quit()
