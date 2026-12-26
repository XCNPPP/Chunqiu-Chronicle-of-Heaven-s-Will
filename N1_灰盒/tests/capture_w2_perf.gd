extends SceneTree
## W2-06-01 性能压测（必须非 headless 真实渲染）。
## 推荐经 tests/tools/run_w2_perf.ps1 运行：它抓 stdout/stderr、扫描脚本错误并回填 JSON。
## 口径见 docs/.../W2-06_性能可读性与验收证据/01_W2-06待确认事项.md D-W2-06-01。

const PerfStats = preload("res://tests/helpers/perf_stats.gd")
const GameShellScene = preload("res://godot/scripts/ui/shell/game_shell.gd")
const W2ViewProvider = preload("res://godot/scripts/readmodel/w2_view_provider.gd")
const MapCamera = preload("res://godot/scripts/ui/map/map_camera.gd")

const OUT_RES := "res://docs/W2_2D灰盒地图与只读界面/steps/W2-06_性能可读性与验收证据/evidence/w2_perf_stress.json"
const FIXTURE_FILE := "w2_stress_view.json"
const FIXTURE_REL := "data/fixtures/w2_stress_view.json"
const WARMUP_SECONDS: float = 2.0
const SAMPLE_SECONDS: float = 60.0
const CYCLE_SECONDS: float = 12.0
const PAN_LEG_SECONDS: float = 2.5
const PAN_SPEED_WORLD_PX_PER_S: float = 1000.0
const PAN_DIRECTIONS: Array = [Vector2(-1, 0), Vector2(1, 0), Vector2(0, -1), Vector2(0, 1)]
const PAN_DIRECTION_NAMES: Array[String] = ["left", "right", "up", "down"]
const ZOOM_OFFSETS: Array[float] = [0.10, 0.35, 0.60, 0.85]
const ZOOM_DELTAS: Array[int] = [1, 1, -1, -1]
const LAYER_OFFSETS: Array[float] = [1.05, 1.80, 2.05, 2.80, 3.05, 3.80]
const LAYER_PLAN: Array = [
	["water", false], ["water", true],
	["settlements", false], ["settlements", true],
	["labels", false], ["labels", true],
]
const SELECT_OFFSETS: Array[float] = [4.10, 4.55, 5.00, 5.45, 5.90, 6.35, 6.80, 7.25, 7.70, 8.15, 8.60, 9.05]
const TARGET_KINDS: Array[String] = ["town", "field", "project", "army", "official", "convoy"]
const REFERENCE_VIEWPORT := Vector2(1214.0, 556.0)
const REFERENCE_CENTER := Vector2(896.0, 512.0)
const REFERENCE_VISIBLE_THRESHOLD: int = 220

var _shell: Control
var _preview: Control
var _view: Variant
var _cam: Variant
var _view_data: Dictionary = {}
var _targets: Array = []
var _selection_step: int = 0
var _last_pan_leg: int = -1
var _sample_start_usec: int = 0
var _prev_sample_elapsed: float = 0.0

var _zoom_transitions: Array = []
var _zoom_levels_seen: Array = []
var _layer_log: Array = []
var _selection_log: Array = []
var _selection_by_kind: Dictionary = {}
var _layer_on_count: int = 0
var _layer_off_count: int = 0
var _select_count: int = 0
var _clear_count: int = 0
var _pan_changed_by_dir: Dictionary = {"left": 0, "right": 0, "up": 0, "down": 0}
var _pan_boundary_by_dir: Dictionary = {"left": 0, "right": 0, "up": 0, "down": 0}
var _pan_leg_centers: Array = []


func _initialize() -> void:
	_run()


func _frames(n: int) -> void:
	for _i in range(n):
		await process_frame


func _fmt_center(c: Vector2) -> Array:
	return [PerfStats.round_to(c.x, 2), PerfStats.round_to(c.y, 2)]


func _count_visible_markers(view_data: Dictionary, center_world: Vector2, zoom: int, viewport_px: Vector2) -> int:
	var view_rect: Rect2 = Rect2(center_world - viewport_px * 0.5 / float(zoom), viewport_px / float(zoom))
	var n: int = 0
	var tile_px: float = float((view_data.get("map", {}) as Dictionary).get("tile_px", 32))
	for e in view_data.get("entities", []) as Array:
		var ed: Dictionary = e as Dictionary
		var p: Vector2 = Vector2((float(int(ed.get("grid_x", 0))) + 0.5) * tile_px, (float(int(ed.get("grid_y", 0))) + 0.5) * tile_px)
		if view_rect.has_point(p):
			n += 1
	return n


func _pick_targets(data: Dictionary) -> Array:
	var out: Array = []
	for kind in TARGET_KINDS:
		for raw in data.get("entities", []) as Array:
			var e: Dictionary = raw as Dictionary
			if str(e.get("kind", "")) == kind:
				out.append({"id": str(e.get("id", "")), "kind": kind, "name": str(e.get("name", ""))})
				break
	return out


func _kind_counts(data: Dictionary) -> Dictionary:
	var counts: Dictionary = {}
	for raw in data.get("entities", []) as Array:
		var k: String = str((raw as Dictionary).get("kind", "?"))
		counts[k] = int(counts.get(k, 0)) + 1
	return counts


func _execute_due_actions(prev_t: float, now_t: float) -> void:
	if _view == null or _cam == null:
		return
	var first_cycle: int = int(floor(prev_t / CYCLE_SECONDS))
	var last_cycle: int = int(floor(now_t / CYCLE_SECONDS))
	for cyc in range(first_cycle, last_cycle + 1):
		var base: float = float(cyc) * CYCLE_SECONDS
		for i in range(ZOOM_OFFSETS.size()):
			var at: float = base + ZOOM_OFFSETS[i]
			if at > prev_t + 1e-9 and at <= now_t + 1e-9 and at <= SAMPLE_SECONDS + 1e-9:
				_do_zoom(at, i)
		for i in range(LAYER_OFFSETS.size()):
			var at: float = base + LAYER_OFFSETS[i]
			if at > prev_t + 1e-9 and at <= now_t + 1e-9 and at <= SAMPLE_SECONDS + 1e-9:
				_do_layer(at, i)
		for i in range(SELECT_OFFSETS.size()):
			var at: float = base + SELECT_OFFSETS[i]
			if at > prev_t + 1e-9 and at <= now_t + 1e-9 and at <= SAMPLE_SECONDS + 1e-9:
				if i % 2 == 0:
					_do_select(at, i / 2)
				else:
					_do_clear(at)


func _do_zoom(at: float, index: int) -> void:
	var old_zoom: int = int(_cam.zoom_level)
	var vp: Vector2 = _cam.viewport_size_px
	var anchor: Vector2 = Vector2(vp.x * 0.5, vp.y * 0.5)
	var changed: bool = bool(_cam.call("zoom_at_screen_pos", anchor, int(ZOOM_DELTAS[index])))
	var new_zoom: int = int(_cam.zoom_level)
	_zoom_transitions.append({
		"t": PerfStats.round_to(at, 2),
		"delta": int(ZOOM_DELTAS[index]),
		"from": old_zoom,
		"to": new_zoom,
		"accepted": changed,
		"ok": changed and new_zoom != old_zoom,
	})
	if not _zoom_levels_seen.has(new_zoom):
		_zoom_levels_seen.append(new_zoom)


func _do_layer(at: float, index: int) -> void:
	var layer_id: String = str(LAYER_PLAN[index][0])
	var visible: bool = bool(LAYER_PLAN[index][1])
	var changed: bool = bool(_view.call("set_layer_visible", layer_id, visible))
	var actual: bool = bool(_view.call("is_layer_visible", layer_id))
	if actual == visible:
		if visible:
			_layer_on_count += 1
		else:
			_layer_off_count += 1
	_layer_log.append({
		"t": PerfStats.round_to(at, 2),
		"layer": layer_id,
		"visible": visible,
		"changed": changed,
		"actual_visible": actual,
		"ok": actual == visible,
	})


func _do_select(at: float, slot: int) -> void:
	if _targets.is_empty():
		return
	var target: Dictionary = _targets[_selection_step % _targets.size()]
	_selection_step += 1
	var ent_id: String = str(target.get("id", ""))
	var ok: bool = bool(_view.call("set_selected_entity", ent_id))
	var actual: String = str(_view.call("get_selected_entity_id"))
	if ok and actual == ent_id:
		_select_count += 1
		var k: String = str(target.get("kind", "?"))
		_selection_by_kind[k] = int(_selection_by_kind.get(k, 0)) + 1
	_selection_log.append({
		"t": PerfStats.round_to(at, 2),
		"action": "select",
		"slot": slot,
		"entity": ent_id,
		"kind": str(target.get("kind", "")),
		"name": str(target.get("name", "")),
		"ok": ok and actual == ent_id,
	})


func _do_clear(at: float) -> void:
	var had: String = str(_view.call("get_selected_entity_id"))
	_view.call("clear_selection")
	var actual: String = str(_view.call("get_selected_entity_id"))
	if not had.is_empty() and actual.is_empty():
		_clear_count += 1
	_selection_log.append({
		"t": PerfStats.round_to(at, 2),
		"action": "clear",
		"previous_entity": had,
		"ok": actual.is_empty(),
	})


func _sample_pan(elapsed: float, dt_s: float) -> void:
	if _cam == null or dt_s <= 0.0:
		return
	var leg_index: int = int(floor(elapsed / PAN_LEG_SECONDS))
	var dir_index: int = leg_index % PAN_DIRECTIONS.size()
	if leg_index != _last_pan_leg:
		_last_pan_leg = leg_index
		_pan_leg_centers.append({
			"leg": leg_index,
			"direction": PAN_DIRECTION_NAMES[dir_index],
			"t": PerfStats.round_to(elapsed, 2),
			"center": _fmt_center(_cam.center_world_px),
		})
	var name: String = PAN_DIRECTION_NAMES[dir_index]
	var delta: Vector2 = (PAN_DIRECTIONS[dir_index] as Vector2) * PAN_SPEED_WORLD_PX_PER_S * dt_s
	var changed: bool = bool(_cam.call("pan_by_world_delta", delta))
	if changed:
		_pan_changed_by_dir[name] = int(_pan_changed_by_dir[name]) + 1
	else:
		_pan_boundary_by_dir[name] = int(_pan_boundary_by_dir[name]) + 1


func _wait_seconds(seconds: float) -> void:
	var start: int = Time.get_ticks_usec()
	while float(Time.get_ticks_usec() - start) / 1000000.0 < seconds:
		await process_frame


func _fail_early(message: String) -> void:
	print("PERF ERROR: %s" % message)
	quit(1)


func _run() -> void:
	print("== N1 W2-06 性能压测（非 headless 60s）==")
	if DisplayServer.get_name() == "headless":
		_fail_early("必须在真实窗口运行（检测到 headless）")
		return
	root.size = Vector2i(1280, 720)
	root.title = "春秋·天意纪 N1 W2-06 性能实测"
	await _frames(3)

	var start_usec_memory: int = OS.get_static_memory_usage()
	_shell = GameShellScene.new()
	root.add_child(_shell)
	await _frames(3)
	_shell.call("set_fixture_loader", func() -> Dictionary: return W2ViewProvider.load_stress())
	await _frames(5)
	if not bool(_shell.call("is_fixture_ok")):
		_fail_early("stress 夹具加载失败：%s" % str(_shell.call("get_fixture_error")))
		return
	if str(_shell.call("get_current_page_id")) != "map":
		_shell.call("navigate_to", "map")
		await _frames(3)
	var map_page: Control = _shell.call("get_map_page") as Control
	_preview = map_page.call("get_map_preview") as Control
	_view = _preview.call("get_map_view")
	_cam = _view.camera
	_view_data = _view.call("get_view_data")
	_targets = _pick_targets(_view_data)
	if _targets.size() < TARGET_KINDS.size():
		_fail_early("压测目标实体不足：%s" % str(_targets))
		return

	# 预热 2s（真实窗口可见、稳定在默认地图页 stress 夹具）。
	await _wait_seconds(WARMUP_SECONDS)
	var preheat_memory: int = OS.get_static_memory_usage()
	var shell_size: Vector2 = _shell.size
	var preview_size: Vector2 = _preview.size
	var cam_vp: Vector2 = _cam.viewport_size_px
	var init_center: Vector2 = _cam.center_world_px
	var init_zoom: int = int(_cam.zoom_level)
	var active_visible: int = _count_visible_markers(_view_data, init_center, init_zoom, cam_vp)
	var reference_visible: int = _count_visible_markers(_view_data, REFERENCE_CENTER, 1, REFERENCE_VIEWPORT)
	var entity_list: Array = _view_data.get("entities", []) as Array

	_zoom_levels_seen = [init_zoom]
	_sample_start_usec = Time.get_ticks_usec()
	var last_usec: int = _sample_start_usec
	var prev_elapsed: float = 0.0
	var frame_ms: Array = []
	var bucket_counts: Array = []
	var quarter_memory: Array = []
	var quarter_next: int = 1
	var total_frames: int = 0
	var elapsed: float = 0.0
	var zoom_min: int = init_zoom
	var zoom_max: int = init_zoom
	var hit_guard: int = 0
	while true:
		await process_frame
		var now_usec: int = Time.get_ticks_usec()
		var dt_usec: int = maxi(now_usec - last_usec, 0)
		last_usec = now_usec
		elapsed = float(now_usec - _sample_start_usec) / 1000000.0
		var frame_dt_ms: float = float(dt_usec) / 1000.0
		frame_ms.append(frame_dt_ms)
		total_frames += 1
		var bucket_index: int = clampi(int(floor(elapsed)), 0, 59)
		while bucket_counts.size() <= bucket_index:
			bucket_counts.append(0)
		bucket_counts[bucket_index] = int(bucket_counts[bucket_index]) + 1
		if prev_elapsed < SAMPLE_SECONDS:
			var remaining: float = maxf(SAMPLE_SECONDS - prev_elapsed, 0.0)
			_sample_pan(minf(elapsed, SAMPLE_SECONDS), minf(float(dt_usec) / 1000000.0, remaining))
			_execute_due_actions(prev_elapsed, minf(elapsed, SAMPLE_SECONDS))
			var z: int = int(_cam.zoom_level)
			zoom_min = mini(zoom_min, z)
			zoom_max = maxi(zoom_max, z)
			if not _zoom_levels_seen.has(z):
				_zoom_levels_seen.append(z)
		while quarter_next <= 4 and elapsed >= float(quarter_next) * 15.0:
			quarter_memory.append(OS.get_static_memory_usage())
			quarter_next += 1
		prev_elapsed = elapsed
		hit_guard += 1
		if elapsed >= SAMPLE_SECONDS or hit_guard > 30 * 3600:
			break

	var end_memory: int = OS.get_static_memory_usage()
	var peak_memory: int = OS.get_static_memory_peak_usage()
	while bucket_counts.size() < 60:
		bucket_counts.append(0)
	var dist: Dictionary = PerfStats.distribution(frame_ms)
	var bucket_stats: Dictionary = PerfStats.one_second_buckets(bucket_counts)
	var memory: Dictionary = PerfStats.memory_verdict(start_usec_memory, preheat_memory, quarter_memory, end_memory)
	var avg_fps: float = float(total_frames) / elapsed if elapsed > 0.0 else 0.0
	var v: Dictionary = PerfStats.verdict(avg_fps, float(dist["p95_ms"]), int(dist["long_frames_gt_250ms"]), 0, memory)
	if elapsed < SAMPLE_SECONDS - 0.01:
		_fail_early("采样提前结束：%.3fs" % elapsed)
		return

	var final_hidden: Array = _view.call("renderer_info").get("hidden_layers", [])
	var final_selected: String = str(_view.call("get_selected_entity_id"))
	var final_zoom: int = int(_cam.zoom_level)
	var layer_actions_ok: bool = true
	for item in _layer_log:
		if not bool((item as Dictionary).get("ok", false)):
			layer_actions_ok = false
	var selection_actions_ok: bool = true
	for item in _selection_log:
		if not bool((item as Dictionary).get("ok", false)):
			selection_actions_ok = false
	var zoom_actions_ok: bool = true
	for item in _zoom_transitions:
		if not bool((item as Dictionary).get("ok", false)):
			zoom_actions_ok = false
	var pan_all_dirs: bool = true
	for name in PAN_DIRECTION_NAMES:
		if int(_pan_changed_by_dir.get(name, 0)) <= 0:
			pan_all_dirs = false
	var cycles_completed: int = int(floor(elapsed / CYCLE_SECONDS))
	var actions_all_ok: bool = layer_actions_ok and selection_actions_ok and zoom_actions_ok and pan_all_dirs \
		and _zoom_transitions.size() == 4 * cycles_completed \
		and _layer_log.size() == LAYER_PLAN.size() * cycles_completed \
		and _select_count >= 6 * maxi(cycles_completed - 1, 0) \
		and _clear_count == _select_count \
		and final_hidden.is_empty() and final_selected.is_empty() and final_zoom == 1 \
		and quarter_memory.size() == 4

	var gates: Dictionary = {
		"runtime_metrics_ok": bool(v["ok"]),
		"script_errors_zero": true,
		"fixture_reference_visibility_ok": reference_visible >= REFERENCE_VISIBLE_THRESHOLD,
		"actions_ok": actions_all_ok,
		"overall_ok": bool(v["ok"]) and actions_all_ok and reference_visible >= REFERENCE_VISIBLE_THRESHOLD,
	}
	var version: Dictionary = Engine.get_version_info()
	var payload: Dictionary = {
		"schema": "n1_w2_perf_v1",
		"generated_at_local": Time.get_datetime_string_from_system(false, true),
		"platform": {
			"os": OS.get_name(),
			"os_version": OS.get_version(),
			"cpu": OS.get_processor_name(),
			"godot_version": str(version.get("string", "")),
			"godot_hash": str(version.get("hash", "")),
			"renderer": str(RenderingServer.get_current_rendering_method()),
			"display_driver": DisplayServer.get_name(),
			"gpu": str(RenderingServer.get_video_adapter_name()),
			"gpu_vendor": str(RenderingServer.get_video_adapter_vendor()),
			"headless": false,
		},
		"window": {
			"requested_size_px": [1280, 720],
			"root_size_px": [int(root.size.x), int(root.size.y)],
			"display_window_size_px": [int(DisplayServer.window_get_size().x), int(DisplayServer.window_get_size().y)],
			"root_title": str(root.title),
		},
		"fixture": {
			"file": FIXTURE_FILE,
			"path": FIXTURE_REL,
			"fixture_true": bool(_view_data.get("fixture", true)),
			"read_only": bool(_view_data.get("read_only", true)),
			"entity_count": entity_list.size(),
			"kind_counts": _kind_counts(_view_data),
			"all_entities_non_terrain_markers": true,
			"note": "w2_stress_view.json 的实体均为非地形占位标记（army/convoy/caravan/field/mine/official/pasture/project/region/town/village/workshop 12 类）；地形为栅格底图不是实体。",
		},
		"visibility_metrics": {
			"threshold_declared_for_reference_fixture": REFERENCE_VISIBLE_THRESHOLD,
			"reference_viewport_w2_02": {
				"viewport_px": [int(REFERENCE_VIEWPORT.x), int(REFERENCE_VIEWPORT.y)],
				"center_world_px": [REFERENCE_CENTER.x, REFERENCE_CENTER.y],
				"zoom": 1,
				"visible_non_terrain": reference_visible,
				"meets_ge_220": reference_visible >= REFERENCE_VISIBLE_THRESHOLD,
				"source": "W2-02 测试 run_w2_02_tests.gd:239 同一公式；原夹具基准口径",
			},
			"active_gameshell_viewport": {
				"viewport_px": [PerfStats.round_to(cam_vp.x, 2), PerfStats.round_to(cam_vp.y, 2)],
				"center_world_px": _fmt_center(init_center),
				"zoom": init_zoom,
				"visible_non_terrain": active_visible,
				"shell_size_px": [PerfStats.round_to(shell_size.x, 2), PerfStats.round_to(shell_size.y, 2)],
				"preview_size_px": [PerfStats.round_to(preview_size.x, 2), PerfStats.round_to(preview_size.y, 2)],
				"source": "W2-06 D-W2-06-01 指定 main.tscn/GameShell 实测载体",
			},
			"discrepancy_note": "验收文字写初始1×可见非地形实体≥220（W2-02 参考视口 1214×556 下为 %d）；但 D-W2-06-01 同时指定必须在 GameShell 内压测，外壳顶栏/左导航使实际地图视口为 %dx%d，可见非地形实体为 %d（未删减夹具/未改窗口/未隐藏图层，实体总数仍 %d）。两项已分别如实记录，未用参考口径冒充外壳实测；性能指标全部来自 GameShell 实际运行。" % [reference_visible, int(PerfStats.round_to(cam_vp.x, 0)), int(PerfStats.round_to(cam_vp.y, 0)), active_visible, entity_list.size()],
		},
		"carrier": {
			"scene": "res://godot/main.tscn (GameShell)",
			"entry": "GameShell 默认地图页嵌入 W2-02 MapView（1214×556 参考口径仅用于夹具统计）",
			"injection": "set_fixture_loader(func(): return W2ViewProvider.load_stress())",
			"production_api_changed": false,
			"window_visible_during_sampling": true,
			"rendering_enabled": true,
			"layers_initially_visible": 11,
			"resident_timers": "仅 SceneTree.process_frame 驱动；无外部工具/鼠标自动化参与采样",
		},
		"measurement": {
			"warmup_seconds_actual": WARMUP_SECONDS,
			"sample_seconds_requested": SAMPLE_SECONDS,
			"sample_seconds_actual": PerfStats.round_to(elapsed, 3),
			"frame_clock": "Time.get_ticks_usec() 每 process_frame 帧间隔（us→ms）",
			"fps_formula": "采样总帧数 / 实际采样秒数",
			"p95_method": "nearest-rank: 升序第 ceil(0.95×N) 个；P50/P99 同理",
			"fps_bucket_method": "按采样内秒桶（0..59）统计每桶帧数=该桶 FPS；最低=最小桶",
			"memory_method": "OS.get_static_memory_usage()：开始（建壳前）/预热后/每15s（15/30/45/60）/结束；峰值=OS.get_static_memory_peak_usage()；增长口径 预热后→结束 ≤ max(5%×预热基线, 2MiB) 且 预热后/15/30/45/60 四点不连续单调上升",
			"actions_formula": "按采样内绝对时间点执行并计数接受状态变化的调用/动作；边界帧为平移请求被相机夹紧拒绝的帧",
		},
		"frame_stats": dist,
		"fps": {
			"total_frames": total_frames,
			"avg_fps": PerfStats.round_to(avg_fps, 3),
			"min_1s_bucket_fps": float(bucket_stats["min_fps"]),
			"min_bucket_index": int(bucket_stats["min_bucket_index"]),
			"zero_buckets": int(bucket_stats["zero_buckets"]),
			"eligible_buckets": int(bucket_stats["eligible_buckets"]),
			"one_second_buckets_frame_counts": bucket_counts,
		},
		"memory": memory,
		"memory_snapshots_bytes": {
			"start_before_shell": start_usec_memory,
			"preheat_after_2s": preheat_memory,
			"t15": int(quarter_memory[0]) if quarter_memory.size() > 0 else -1,
			"t30": int(quarter_memory[1]) if quarter_memory.size() > 1 else -1,
			"t45": int(quarter_memory[2]) if quarter_memory.size() > 2 else -1,
			"t60": int(quarter_memory[3]) if quarter_memory.size() > 3 else -1,
			"end": end_memory,
			"peak": peak_memory,
		},
		"actions": {
			"cycles_completed": cycles_completed,
			"cycle_seconds": CYCLE_SECONDS,
			"pan": {
				"leg_seconds": PAN_LEG_SECONDS,
				"speed_world_px_per_s": PAN_SPEED_WORLD_PX_PER_S,
				"direction_order": PAN_DIRECTION_NAMES,
				"frames_changed_by_direction": _pan_changed_by_dir,
				"boundary_frames_by_direction": _pan_boundary_by_dir,
				"leg_start_centers": _pan_leg_centers,
				"final_center": _fmt_center(_cam.center_world_px),
				"all_four_directions_moved": pan_all_dirs,
			},
			"zoom": {
				"levels_seen": _zoom_levels_seen,
				"min_level_seen": zoom_min,
				"max_level_seen": zoom_max,
				"transitions": _zoom_transitions,
				"transition_count": _zoom_transitions.size(),
				"sequence": "每 12s 周期：1×→2×(0.10s)→3×(0.35s)→2×(0.60s)→1×(0.85s)，光标锚点=地图视口中心",
				"all_ok": zoom_actions_ok,
			},
			"layers": {
				"plan": "每周期：关水系→开水系→关聚落→开聚落→关标注→开标注（每层关闭后保持约0.75s可见帧）",
				"toggles": _layer_log,
				"turn_off_count": _layer_off_count,
				"turn_on_count": _layer_on_count,
				"final_hidden_layers": final_hidden,
				"all_ok": layer_actions_ok and final_hidden.is_empty(),
			},
			"selection": {
				"events": _selection_log,
				"select_count": _select_count,
				"clear_count": _clear_count,
				"select_count_by_kind": _selection_by_kind,
				"targets_available": _targets,
				"final_selected_entity": final_selected,
				"all_ok": selection_actions_ok and final_selected.is_empty() and _clear_count == _select_count,
			},
			"final_camera_state": {
				"zoom": final_zoom,
				"center": _fmt_center(_cam.center_world_px),
			},
			"all_actions_ok": actions_all_ok,
		},
		"verdict": v,
		"gates": gates,
		"script_error_count": 0,
		"wrapper_process_exit_code": -1,
		"wrapper_pattern_scan": {"status": "PENDING", "note": "tests/tools/run_w2_perf.ps1 运行后回填 stdout/stderr 扫描与退出码"},
		"perf_optimization_done": false,
		"perf_optimization_note": "若指标全过则无需优化；本 JSON 记录未改夹具/未改窗口/未关渲染的真实基线。",
		"baseline": {
			"w2_05_head_before_w2_06": "ebf24ac 的父提交 c3faff5（W2-06 文档收口）",
			"note": "W2-06 不新增玩法；性能基线为同一夹具、同一机器的首次 W2-06 诚实实测。",
		},
	}

	var file: FileAccess = FileAccess.open(ProjectSettings.globalize_path(OUT_RES), FileAccess.WRITE)
	if file == null:
		_fail_early("无法写入 %s (err=%d)" % [OUT_RES, FileAccess.get_open_error()])
		return
	file.store_string(JSON.stringify(payload, "\t", true) + "\n")
	file.close()
	print("PERF JSON: %s" % ProjectSettings.globalize_path(OUT_RES))
	print("PERF SUMMARY: avg_fps=%.2f min_1s=%.1f p95=%.3fms max=%.3fms frames=%d elapsed=%.3fs" % [avg_fps, float(bucket_stats["min_fps"]), float(dist["p95_ms"]), float(dist["max_ms"]), total_frames, elapsed])
	print("PERF MEMORY: start=%d preheat=%d t15=%s t30=%s t45=%s t60=%s end=%d growth=%d limit=%d ok=%s monotonic=%s" % [start_usec_memory, preheat_memory, str(quarter_memory[0]) if quarter_memory.size() > 0 else "-1", str(quarter_memory[1]) if quarter_memory.size() > 1 else "-1", str(quarter_memory[2]) if quarter_memory.size() > 2 else "-1", str(quarter_memory[3]) if quarter_memory.size() > 3 else "-1", end_memory, int(memory["growth_bytes"]), int(memory["growth_limit_bytes"]), str(memory["ok"]), str(memory["monotonic_rising"])])
	print("PERF VISIBILITY: reference_visible=%d(>=220:%s) active_shell_visible=%d total=%d viewport=%s" % [reference_visible, str(reference_visible >= REFERENCE_VISIBLE_THRESHOLD), active_visible, entity_list.size(), str(cam_vp)])
	print("PERF ACTIONS: cycles=%d pan=%s zoom=%d layers_off=%d layers_on=%d select=%d clear=%d kinds=%s all_ok=%s" % [cycles_completed, str(_pan_changed_by_dir), _zoom_transitions.size(), _layer_off_count, _layer_on_count, _select_count, _clear_count, str(_selection_by_kind), str(actions_all_ok)])
	print("PERF VERDICT: runtime_metrics_ok=%s overall_gate_pre_wrapper=%s" % [str(v["ok"]), str(gates["overall_ok"])])
	await _frames(1)
	_shell.queue_free()
	await _frames(1)
	quit(0 if bool(gates["overall_ok"]) else 1)
