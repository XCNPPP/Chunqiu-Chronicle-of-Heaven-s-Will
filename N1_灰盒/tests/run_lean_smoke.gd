extends SceneTree
## S01 快测入口（降本收口 · 三层测试第 1 层：秒级/十秒级）。
## 运行：Godot --headless --path <N1_灰盒> --script res://tests/run_lean_smoke.gd
## 末行固定为：LEAN-SMOKE RESULT passed=%d failed=%d total=%d；全过 exit 0，有失败 exit 1。
## 覆盖：
##   - W4-01 主要赋役/税改 intent（tax_policy_set）：1 个正向 + 拒绝（同 client_key 不同 payload）；
##   - W4-01 621 门禁的可选子集：幂等重放、未知 kind、缺 client_key（零副作用）；
##   - W1 静默空年：无处理器 run_years(1) 完成 360 日且无副作用；
##   - 核心快照往返 1 例：snapshot → RulesCore.from_snapshot → 逐字一致；restore_checkpoint；
##   - W2-01 相机：创建 / 平移 / 缩放 / 往返；
##   - W2-02 provider：普通/压力夹具加载、图例层序。
## 边界：快测通过 != 全量门禁通过；每个 Sxx 仍必须跑本步相关全量测试；
##       里程碑全量回归走 tools/run_lean_baseline.ps1 -All。
## 本入口只做断言与调用既有公开 API，不复制旧测试源码、不改旧测试断言。

const DataCatalog = preload("res://godot/scripts/core/data_catalog.gd")
const RulesCore = preload("res://godot/scripts/core/rules_core.gd")
const TickEngine = preload("res://godot/scripts/core/tick_engine.gd")
const MapCamera = preload("res://godot/scripts/ui/map/map_camera.gd")
const W2ViewProvider = preload("res://godot/scripts/readmodel/w2_view_provider.gd")
const EconomyLoader = preload("res://godot/scripts/economy/economy_loader.gd")
const W4Bridge = preload("res://godot/scripts/economy/w4_bridge.gd")
const W4Session = preload("res://godot/scripts/economy/w4_session.gd")

const LAYER_ORDER := ["terrain", "water", "roads", "factions", "economy", "settlements", "projects", "flows", "military", "season", "labels"]

var passed: int = 0
var failed: int = 0
var fail_lines: Array = []
var t_start: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	t_start = Time.get_ticks_msec()
	_smoke_w4_01()
	_smoke_w1_and_snapshot()
	_smoke_w2_01_camera()
	_smoke_w2_02_provider()
	var dt: int = Time.get_ticks_msec() - t_start
	print("")
	if failed > 0:
		print("LEAN-SMOKE FAIL LIST (%d):" % failed)
		for l in fail_lines:
			print(l)
	print("LEAN-SMOKE elapsed_ms=%d" % dt)
	print("LEAN-SMOKE RESULT passed=%d failed=%d total=%d" % [passed, failed, passed + failed])
	quit(0 if failed == 0 else 1)


# ============================================================ 断言助手

func _s(v: Variant) -> String:
	var t: int = typeof(v)
	if t == TYPE_DICTIONARY or t == TYPE_ARRAY:
		return EconomyLoader.canonical_text(v)
	return str(v)


func _ck(name: String, cond: bool, detail: String = "") -> void:
	if cond:
		passed += 1
		print("  PASS  %s" % name)
	else:
		failed += 1
		var line: String = "FAIL  %s" % name
		if detail != "":
			line += " | " + detail
		fail_lines.append(line)
		print("  " + line)


func _approx(a: Vector2, b: Vector2, eps: float = 0.001) -> bool:
	return absf(a.x - b.x) <= eps and absf(a.y - b.y) <= eps


# ============================================================ W4-01

func _smoke_w4_01() -> void:
	print("[lean-smoke] W4-01 税改 intent 冒烟（快测子集，不等于 621 全量门禁）")
	var clk: Dictionary = DataCatalog.load_clock_config()
	var reg: Dictionary = DataCatalog.load_state_registry()
	var lt: Dictionary = EconomyLoader.load_tables_v7()
	var lw: Dictionary = W4Bridge.load_w4_tables()
	var ready: bool = bool(clk.get("ok", false)) and bool(reg.get("ok", false)) and bool(lt.get("ok", false)) and bool(lw.get("ok", false))
	_ck("W4 fixtures 加载：clock / registry / w3 tables / w4 tables", ready, "clk=%s reg=%s lt=%s lw=%s [%s %s]" % [str(clk.get("ok", false)), str(reg.get("ok", false)), str(lt.get("ok", false)), str(lw.get("ok", false)), str(lt.get("error", "")), str(lw.get("error", ""))])
	if not ready:
		return
	var created: Dictionary = W4Session.create_w4(42, clk["data"], reg["data"], "QIN", lt["tables"], lw["tables"], {})
	_ck("W4 会话 create_w4 成功", bool(created.get("ok", false)), "code=%s msg=%s" % [str(created.get("code", "")), str(created.get("message", ""))])
	if not bool(created.get("ok", false)):
		return
	var sess: Variant = created["session"]
	var p1: Dictionary = {"household_qian": 6, "client_key": "smoke-k1"}
	var snap0: String = EconomyLoader.canonical_text(sess.w4_snapshot())
	var r1: Dictionary = sess.w4_request("tax_policy_set", p1)
	_ck("tax_policy_set 正向：ok + code=OK", bool(r1.get("ok", false)) and str(r1.get("code", "")) == "OK", "code=%s msg=%s" % [str(r1.get("code", "")), str(r1.get("message", ""))])
	_ck("tax_policy_set 正向：kind=tax_policy_set 且 policy.household_qian=6", str(r1.get("kind", "")) == "tax_policy_set" and int((r1.get("policy", {}) as Dictionary).get("household_qian", -1)) == 6, _s(r1))
	var snap1: String = EconomyLoader.canonical_text(sess.w4_snapshot())
	_ck("tax_policy_set 正向：快照发生变更（effect 已写入）", snap1 != snap0, "snapshot unchanged")
	# 拒绝：同 client_key 不同 payload
	var r_dup: Dictionary = sess.w4_request("tax_policy_set", {"household_qian": 7, "client_key": "smoke-k1"})
	_ck("tax_policy_set 拒绝：同 client_key 不同 payload -> W4_DUPLICATE_REQUEST", (not bool(r_dup.get("ok", true))) and str(r_dup.get("code", "")) == "W4_DUPLICATE_REQUEST", "ok=%s code=%s msg=%s" % [str(r_dup.get("ok", true)), str(r_dup.get("code", "")), str(r_dup.get("message", ""))])
	_ck("tax_policy_set 拒绝后零副作用（快照逐字不变）", EconomyLoader.canonical_text(sess.w4_snapshot()) == snap1, "snapshot changed")
	# 门禁可选子集：幂等重放
	var r1_again: Dictionary = sess.w4_request("tax_policy_set", {"household_qian": 6, "client_key": "smoke-k1"})
	_ck("幂等重放：同 payload 返回相同结果且快照不变", EconomyLoader.canonical_text(r1_again) == EconomyLoader.canonical_text(r1) and EconomyLoader.canonical_text(sess.w4_snapshot()) == snap1, "replay=%s" % _s(r1_again))
	# 门禁可选子集：未知 kind
	var r_kind: Dictionary = sess.w4_request("smoke_unknown_kind", {"client_key": "smoke-k2"})
	_ck("未知 kind 被拒 -> W4_INVALID_KIND 且零副作用", (not bool(r_kind.get("ok", true))) and str(r_kind.get("code", "")) == "W4_INVALID_KIND" and EconomyLoader.canonical_text(sess.w4_snapshot()) == snap1, "ok=%s code=%s" % [str(r_kind.get("ok", true)), str(r_kind.get("code", ""))])
	# 门禁可选子集：缺 client_key
	var r_nokey: Dictionary = sess.w4_request("tax_policy_set", {"household_qian": 6})
	_ck("缺 client_key 被拒 -> W4_INVALID_PAYLOAD 且零副作用", (not bool(r_nokey.get("ok", true))) and str(r_nokey.get("code", "")) == "W4_INVALID_PAYLOAD" and EconomyLoader.canonical_text(sess.w4_snapshot()) == snap1, "ok=%s code=%s" % [str(r_nokey.get("ok", true)), str(r_nokey.get("code", ""))])


# ============================================================ W1 + 核心快照往返

func _smoke_w1_and_snapshot() -> void:
	print("[lean-smoke] W1 静默空年 + 核心快照往返")
	var clk: Dictionary = DataCatalog.load_clock_config()
	var reg: Dictionary = DataCatalog.load_state_registry()
	var ready: bool = bool(clk.get("ok", false)) and bool(reg.get("ok", false))
	_ck("W1 fixtures 加载：clock / registry", ready, "clk=%s reg=%s" % [str(clk.get("ok", false)), str(reg.get("ok", false))])
	if not ready:
		return
	var created: Dictionary = RulesCore.create(20261226, clk["data"], reg["data"], "N1_BOOT")
	_ck("RulesCore.create 成功", bool(created.get("ok", false)), _s(created.get("error", created)))
	if not bool(created.get("ok", false)):
		return
	var core: RefCounted = created["rules"]
	var eng: RefCounted = TickEngine.new(core)
	var r1y: Dictionary = eng.run_years(1)
	_ck("W1 空年：run_years(1) 完成 1 年 / 360 日", bool(r1y.get("ok", false)) and int(r1y.get("days_run", -1)) == 360 and int(r1y.get("years_completed", -1)) == 1, _s(r1y))
	var ck1: Dictionary = core.clock_snapshot()
	_ck("W1 空年：时钟到 -769-01-01 且 days_elapsed=360", int(ck1.get("year", 0)) == -769 and int(ck1.get("month", 0)) == 1 and int(ck1.get("day", 0)) == 1 and int(ck1.get("days_elapsed", -1)) == 360, _s(ck1))
	var view: Dictionary = core.get_view()
	_ck("W1 空年：无副作用（effect_count=0、resources/flags 为空）", int(view.get("effect_count", -1)) == 0 and (view.get("resources", {}) as Dictionary).is_empty() and (view.get("flags", {}) as Dictionary).is_empty(), _s(view))
	var snap: Dictionary = core.snapshot()
	var rebuilt: Dictionary = RulesCore.from_snapshot(snap, reg["data"])
	var rb_rules: Variant = rebuilt.get("rules", null)
	var rb_text: String = ""
	if rb_rules != null:
		rb_text = EconomyLoader.canonical_text(rb_rules.snapshot())
	_ck("核心快照往返：from_snapshot 成功且快照逐字一致", bool(rebuilt.get("ok", false)) and rb_text == EconomyLoader.canonical_text(snap), "err=%s" % _s(rebuilt.get("error", rebuilt)))
	var restored: Dictionary = core.restore_checkpoint(snap)
	_ck("核心快照往返：restore_checkpoint 成功且时钟不变", bool(restored.get("ok", false)) and int(core.clock_snapshot()["days_elapsed"]) == 360, _s(restored))


# ============================================================ W2-01 相机

func _smoke_w2_01_camera() -> void:
	print("[lean-smoke] W2-01 相机创建/缩放/平移")
	var cam: MapCamera = MapCamera.new(Vector2(1792, 1024), Vector2(800, 600), 1)
	_ck("相机创建：1x 且中心在世界中心 (896,512)", cam.zoom_level == 1 and _approx(cam.center_world_px, Vector2(896, 512)), "zoom=%d center=%s" % [cam.zoom_level, str(cam.center_world_px)])
	var moved: bool = cam.pan_by_screen_delta(Vector2(100, 40))
	_ck("1x 平移：屏幕拖动 (100,40) -> 中心 (796,472)", moved and _approx(cam.center_world_px, Vector2(796, 472)), "moved=%s center=%s" % [str(moved), str(cam.center_world_px)])
	cam.reset_center_only()
	var zoomed: bool = cam.zoom_at_screen_pos(Vector2(400, 300), 1)
	_ck("缩放：视口中心 1x->2x 且中心不变", zoomed and cam.zoom_level == 2 and _approx(cam.center_world_px, Vector2(896, 512)), "zoomed=%s zoom=%d center=%s" % [str(zoomed), cam.zoom_level, str(cam.center_world_px)])
	var moved2: bool = cam.pan_by_screen_delta(Vector2(100, 40))
	_ck("2x 平移：屏幕拖动 (100,40) -> 中心 (846,492)", moved2 and _approx(cam.center_world_px, Vector2(846, 492)), "moved=%s center=%s" % [str(moved2), str(cam.center_world_px)])
	var p: Vector2 = Vector2(123.5, 456.25)
	var back: Vector2 = cam.screen_to_world(cam.world_to_screen(p))
	_ck("screen<->world 往返一致", _approx(back, p), str(back))


# ============================================================ W2-02 provider

func _smoke_w2_02_provider() -> void:
	print("[lean-smoke] W2-02 provider 加载/层序")
	var normal: Dictionary = W2ViewProvider.load_normal()
	var stress: Dictionary = W2ViewProvider.load_stress()
	_ck("provider 普通/压力夹具加载成功", bool(normal.get("ok", false)) and bool(stress.get("ok", false)), "normal=%s stress=%s" % [str(normal.get("error", "")), str(stress.get("error", ""))])
	if not bool(normal.get("ok", false)):
		return
	var nd: Dictionary = normal["data"] as Dictionary
	var legend: Dictionary = nd.get("legend", {}) as Dictionary
	var layers: Array = legend.get("layers", []) as Array
	_ck("图例 11 层", layers.size() == 11, str(layers.size()))
	var order_ok: bool = layers.size() == LAYER_ORDER.size()
	if order_ok:
		for i in range(LAYER_ORDER.size()):
			if str((layers[i] as Dictionary).get("id", "")) != LAYER_ORDER[i]:
				order_ok = false
	_ck("图例图层顺序 = terrain->...->labels（与渲染顺序一致）", order_ok, str(layers))
	var entities: Array = nd.get("entities", []) as Array
	_ck("普通夹具 116 个实体", entities.size() == 116, str(entities.size()))
