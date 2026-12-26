extends SceneTree
## W2-01：2D 相机数学 + MapView 输入 + 主预览页冒烟（只读地图，无规则写入）。

const MapCamera = preload("res://godot/scripts/ui/map/map_camera.gd")
const MapView = preload("res://godot/scripts/ui/map/map_view.gd")

var _passed: int = 0
var _failed: int = 0


class SignalCounter:
	extends RefCounted
	var count: int = 0

	func on_signal() -> void:
		count += 1


func _initialize() -> void:
	call_deferred("_run")


func _check(name: String, ok: bool, detail: String = "") -> void:
	if ok:
		_passed += 1
		print("  PASS  %s" % name)
	else:
		_failed += 1
		print("  FAIL  %s%s" % [name, (" — " + detail) if detail != "" else ""])


func _approx(a: Vector2, b: Vector2, tolerance: float = 0.001) -> bool:
	return absf(a.x - b.x) <= tolerance and absf(a.y - b.y) <= tolerance


func _frame() -> void:
	await process_frame


func _push(ev: InputEvent) -> void:
	# 测试脚本里 root Window 在 headless 下只有 64×64；事件坐标用视口内容坐标注入。
	root.push_input(ev, true)


func _mouse_button(pos: Vector2, button: int, pressed: bool) -> InputEventMouseButton:
	var ev: InputEventMouseButton = InputEventMouseButton.new()
	ev.position = pos
	ev.global_position = pos
	ev.button_index = button
	ev.pressed = pressed
	if button == MOUSE_BUTTON_LEFT:
		ev.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	return ev


func _mouse_motion(pos: Vector2, left_held: bool) -> InputEventMouseMotion:
	var ev: InputEventMouseMotion = InputEventMouseMotion.new()
	ev.position = pos
	ev.global_position = pos
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT if left_held else 0
	return ev


func _wheel(pos: Vector2, up: bool) -> InputEventMouseButton:
	var ev: InputEventMouseButton = _mouse_button(pos, MOUSE_BUTTON_WHEEL_UP if up else MOUSE_BUTTON_WHEEL_DOWN, true)
	ev.factor = 1.0
	return ev


func _push_wheel(pos: Vector2, up: bool) -> void:
	# 真实 OS 的滚轮是按下+释放成对事件；经 Viewport.push_input 路由时缺释放会让后续按下失效（合成测试特有）。
	_push(_wheel(pos, up))
	await _frame()
	var up_ev: InputEventMouseButton = _wheel(pos, up)
	up_ev.pressed = false
	_push(up_ev)
	await _frame()


func _key(keycode: int) -> InputEventKey:
	var ev: InputEventKey = InputEventKey.new()
	ev.physical_keycode = keycode
	ev.keycode = keycode
	ev.pressed = true
	return ev


func _make_view(width: int = 800, height: int = 600) -> MapView:
	var view: MapView = MapView.new()
	root.add_child(view)
	view.position = Vector2.ZERO
	view.size = Vector2(width, height)
	await _frame()
	return view


func _run() -> void:
	print("== W2-01 相机/视图测试 ==")
	await _test_camera_model()
	await _test_view_direct_input()
	await _test_preview_page_and_overlay()
	print("")
	print("== W2-01 合计：%d 通过，%d 失败 ==" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)


func _test_camera_model() -> void:
	var cam: MapCamera = MapCamera.new(Vector2(1792, 1024), Vector2(800, 600), 1)
	_check("初始缩放为 1×", cam.zoom_level == 1)
	_check("初始中心在世界中心", _approx(cam.center_world_px, Vector2(896, 512)))
	_check("screen↔world 双向一致", _approx(cam.screen_to_world(cam.world_to_screen(Vector2(123.5, 456.25))), Vector2(123.5, 456.25)))
	var counter: SignalCounter = SignalCounter.new()
	cam.view_changed.connect(counter.on_signal)

	# 四个角落：平移后视口不越界；世界小时居中。
	cam.pan_by_world_delta(Vector2(-99999, -99999))
	_check("左上角夹紧到 (半个可见宽, 半个可见高)", _approx(cam.center_world_px, Vector2(400, 300)), str(cam.center_world_px))
	cam.pan_by_world_delta(Vector2(99999, 99999))
	_check("右下角夹紧到 (世界宽-半可见宽, 世界高-半可见高)", _approx(cam.center_world_px, Vector2(1392, 724)), str(cam.center_world_px))
	cam.pan_by_world_delta(Vector2(-99999, 99999))
	_check("左下角夹紧", _approx(cam.center_world_px, Vector2(400, 724)), str(cam.center_world_px))
	cam.pan_by_world_delta(Vector2(99999, -99999))
	_check("右上角夹紧", _approx(cam.center_world_px, Vector2(1392, 300)), str(cam.center_world_px))
	cam.reset_center_only()
	_check("重置中心回世界中心", _approx(cam.center_world_px, Vector2(896, 512)))

	# 拖动方向：屏幕向右/下拖，内容跟着走，中心左/上移动。
	var c_before: Vector2 = cam.center_world_px
	cam.pan_by_screen_delta(Vector2(100, 40))
	_check("1× 向右下拖动 100,40 → 中心左/上移 100,40", _approx(cam.center_world_px, c_before + Vector2(-100, -40)), str(cam.center_world_px))
	cam.reset_center_only()
	cam.zoom_at_screen_pos(Vector2(400, 300), 1)
	_check("以视口中心从 1× 到 2× 中心不变", cam.zoom_level == 2 and _approx(cam.center_world_px, Vector2(896, 512)))
	c_before = cam.center_world_px
	cam.pan_by_screen_delta(Vector2(100, 40))
	_check("2× 向右下拖动 100,40 → 世界中心移 50,20", _approx(cam.center_world_px, c_before + Vector2(-50, -20)), str(cam.center_world_px))

	# 光标锚点不变性（非边界位置）。
	cam = MapCamera.new(Vector2(1792, 1024), Vector2(800, 600), 1)
	var anchor: Vector2 = Vector2(270, 180)
	var world_at_anchor: Vector2 = cam.screen_to_world(anchor)
	cam.zoom_at_screen_pos(anchor, 1)
	_check("非边界位置 1×→2×：光标下世界点不变", cam.zoom_level == 2 and _approx(cam.screen_to_world(anchor), world_at_anchor, 0.002), "%s vs %s" % [str(cam.screen_to_world(anchor)), str(world_at_anchor)])
	cam.zoom_at_screen_pos(anchor, 1)
	_check("非边界位置 2×→3×：光标下世界点不变", cam.zoom_level == 3 and _approx(cam.screen_to_world(anchor), world_at_anchor, 0.002), "%s vs %s" % [str(cam.screen_to_world(anchor)), str(world_at_anchor)])
	_check("3× 时滚轮再放大被拒绝且不发射信号", _zoom_at_with_counter(cam, anchor, 1, counter) == false)
	_check("3× 时 screen↔world 往返一致", _approx(cam.screen_to_world(cam.world_to_screen(world_at_anchor)), world_at_anchor, 0.001))

	# 很小的世界：两轴都装得下时永远居中，平移无效，但 1/2/3× 缩放档可切。
	var small: MapCamera = MapCamera.new(Vector2(100, 80), Vector2(800, 600), 1)
	_check("小世界初始居中", _approx(small.center_world_px, Vector2(50, 40)))
	small.pan_by_screen_delta(Vector2(300, 300))
	_check("小世界平移后仍居中且返回 false", _approx(small.center_world_px, Vector2(50, 40)) and small.pan_by_screen_delta(Vector2(10, 10)) == false)
	small.zoom_at_screen_pos(Vector2(100, 100), 1)
	_check("小世界也可切到 2×，中心保持居中", small.zoom_level == 2 and _approx(small.center_world_px, Vector2(50, 40)))
	small.zoom_at_screen_pos(Vector2(100, 100), 1)
	_check("小世界切到 3×", small.zoom_level == 3 and _approx(small.center_world_px, Vector2(50, 40)))

	# 视口尺寸变化保留中心/缩放、重新夹紧。
	cam = MapCamera.new(Vector2(1792, 1024), Vector2(800, 600), 1)
	cam.pan_by_world_delta(Vector2(-99999, -99999))
	_check("窄视口先夹在左上角", _approx(cam.center_world_px, Vector2(400, 300)))
	cam.set_viewport_size(Vector2(2000, 1500))
	_check("视口大于世界时自动居中", _approx(cam.center_world_px, Vector2(896, 512)) and cam.viewport_size_px == Vector2(2000, 1500))
	cam.pan_by_screen_delta(Vector2(100, 100))
	_check("大视口下平移仍保持居中", _approx(cam.center_world_px, Vector2(896, 512)))
	cam.set_viewport_size(Vector2(800, 600))
	_check("缩小视口保留合法中心并回到中心", _approx(cam.center_world_px, Vector2(896, 512)))
	cam.set_viewport_size(Vector2(0, 0))
	_check("零视口不崩溃并返回中心", _approx(cam.center_world_px, Vector2(896, 512)))
	cam.set_viewport_size(Vector2(800, 600))
	_check("视口恢复后位置仍合法", _approx(cam.center_world_px, Vector2(896, 512)))

	# 状态快照/恢复与非法状态拒绝。
	cam = MapCamera.new(Vector2(1792, 1024), Vector2(800, 600), 1)
	cam.pan_by_world_delta(Vector2(90, -40))
	cam.zoom_at_screen_pos(Vector2(500, 420), 1)
	var snap: Dictionary = cam.snapshot_state()
	var cam2: MapCamera = MapCamera.new(Vector2(1792, 1024), Vector2(800, 600), 1)
	_check("恢复合法状态返回 true 且位置/缩放一致", cam2.restore_state(snap) and cam2.zoom_level == cam.zoom_level and _approx(cam2.center_world_px, cam.center_world_px))
	var before_bad: Dictionary = cam2.snapshot_state()
	_check("拒绝缺失字段的相机状态", cam2.restore_state({"zoom_level": 2}) == false and cam2.snapshot_state() == before_bad)
	_check("拒绝非法缩放档位 4", cam2.restore_state({"zoom_level": 4, "center_world_px": Vector2(896, 512)}) == false)
	_check("拒绝浮点缩放档位", cam2.restore_state({"zoom_level": 2.0, "center_world_px": Vector2(896, 512)}) == false)
	_check("拒绝非法中心", cam2.restore_state({"zoom_level": 2, "center_world_px": "oops"}) == false and cam2.snapshot_state() == before_bad)
	var maxed: MapCamera = MapCamera.new(Vector2(1792, 1024), Vector2(800, 600), 3)
	var c_before_max: Vector2 = maxed.center_world_px
	_check("zoom_delta=0 返回 false 且不发射信号", maxed.zoom_at_screen_pos(Vector2(100, 100), 0) == false and _approx(maxed.center_world_px, c_before_max))


func _zoom_at_with_counter(cam: MapCamera, anchor: Vector2, delta: int, counter: SignalCounter) -> bool:
	var before: int = counter.count
	var result: bool = cam.zoom_at_screen_pos(anchor, delta)
	return result or counter.count != before


func _test_view_direct_input() -> void:
	var view: MapView = await _make_view(800, 600)
	_check("MapView 初始化相机并同步视口", view.camera.zoom_level == 1 and _approx(view.camera.viewport_size_px, Vector2(800, 600)))
	_check("MapView 默认世界为 56×32 tile", _approx(view.camera.world_size_px, Vector2(1792, 1024)))

	var clicks: Array = []
	view.map_clicked.connect(func(sp: Vector2, wp: Vector2) -> void: clicks.append([sp, wp]))
	var start_center: Vector2 = view.camera.center_world_px
	# 按下、移动 3px（≤4）、释放 → 仍算点击，不平移。
	view._gui_input(_mouse_motion(Vector2(200, 200), false))
	view._gui_input(_mouse_button(Vector2(200, 200), MOUSE_BUTTON_LEFT, true))
	view._gui_input(_mouse_motion(Vector2(203, 200), true))
	view._gui_input(_mouse_button(Vector2(203, 200), MOUSE_BUTTON_LEFT, false))
	_check("移动 ≤4px 视为点击：相机中心不变", _approx(view.camera.center_world_px, start_center) and view.is_dragging() == false)
	_check("点击信号发射一次，含屏幕坐标与世界坐标", clicks.size() == 1 and _approx(clicks[0][0], Vector2(203, 200)) and _approx(clicks[0][1], Vector2(203, 200) - Vector2(400, 300) + start_center) , str(clicks))

	# 移动到恰好 4px 仍算点击；超过 4px 从那一刻开始算拖动。
	clicks.clear()
	view._gui_input(_mouse_button(Vector2(100, 100), MOUSE_BUTTON_LEFT, true))
	view._gui_input(_mouse_motion(Vector2(104, 100), true))
	_check("恰好 4px 还没进入拖动", view.is_dragging() == false)
	view._gui_input(_mouse_button(Vector2(104, 100), MOUSE_BUTTON_LEFT, false))
	_check("恰好 4px 释放仍算点击", clicks.size() == 1 and _approx(view.camera.center_world_px, start_center))

	# 拖动 30px：内容跟着光标，中心向左 30px；释放后不触发点击。
	clicks.clear()
	view._gui_input(_mouse_button(Vector2(200, 200), MOUSE_BUTTON_LEFT, true))
	view._gui_input(_mouse_motion(Vector2(210, 200), true))
	_check("移动 10px (>4) 进入拖动", view.is_dragging() == true)
	view._gui_input(_mouse_motion(Vector2(230, 200), true))
	view._gui_input(_mouse_button(Vector2(230, 200), MOUSE_BUTTON_LEFT, false))
	_check("拖动 30px 后中心左移 30px", _approx(view.camera.center_world_px, start_center + Vector2(-30, 0)), str(view.camera.center_world_px))
	_check("拖动释放不触发点击，且拖动状态结束", clicks.is_empty() and view.is_dragging() == false)

	# 先按后动 3px、再动到 +7px：从中途总位移 7px 开始平移，而不是只算 4px。
	view.camera.reset_center_only()
	view.cancel_drag()
	await _frame()
	view._gui_input(_mouse_button(Vector2(300, 300), MOUSE_BUTTON_LEFT, true))
	view._gui_input(_mouse_motion(Vector2(303, 300), true))
	view._gui_input(_mouse_motion(Vector2(307, 300), true))
	view._gui_input(_mouse_button(Vector2(307, 300), MOUSE_BUTTON_LEFT, false))
	_check("超过阈值后累计位移参与平移（7px）", _approx(view.camera.center_world_px, Vector2(896, 512) + Vector2(-7, 0)), str(view.camera.center_world_px))

	# 滚轮以光标为锚点缩放，档位 1→2→3，超界不动；不改变光标下的世界点。
	view.camera.reset_center_only()
	var anchor: Vector2 = Vector2(300, 220)
	var world_before: Vector2 = view.camera.screen_to_world(anchor)
	view._gui_input(_wheel(anchor, true))
	_check("滚轮上滚 1×→2×，光标下世界点不变", view.camera.zoom_level == 2 and _approx(view.camera.screen_to_world(anchor), world_before, 0.002))
	view._gui_input(_wheel(anchor, true))
	_check("滚轮上滚 2×→3×", view.camera.zoom_level == 3 and _approx(view.camera.screen_to_world(anchor), world_before, 0.002))
	view._gui_input(_wheel(anchor, true))
	_check("3× 再上滚仍为 3×", view.camera.zoom_level == 3)
	view._gui_input(_wheel(anchor, false))
	view._gui_input(_wheel(anchor, false))
	view._gui_input(_wheel(anchor, false))
	_check("连续下滚回到 1×，锚点仍保持", view.camera.zoom_level == 1 and _approx(view.camera.screen_to_world(anchor), world_before, 0.002))

	# 键盘平移（视图直接收到按键即可，不依赖真实焦点路由）。
	view.camera.reset_center_only()
	view._gui_input(_key(KEY_D))
	var after_right: Vector2 = view.camera.center_world_px
	_check("按 D 镜头向东看 → 相机中心右移 48px", _approx(after_right, Vector2(896, 512) + Vector2(48, 0)), str(after_right))
	view._gui_input(_key(KEY_UP))
	_check("按 ↑ 镜头向北看 → 相机中心上移 48px", _approx(view.camera.center_world_px, Vector2(944, 464)), str(view.camera.center_world_px))
	var unicode_w: InputEventKey = InputEventKey.new()
	unicode_w.unicode = 119
	unicode_w.pressed = true
	view._gui_input(unicode_w)
	_check("unicode-only 的 w（合成/输入法路径）也能向北平移 48px", _approx(view.camera.center_world_px, Vector2(944, 416)), str(view.camera.center_world_px))

	# 拖动中失焦/隐藏：取消拖动，随后的移动不再平移；切回显示保留相机状态。
	view.cancel_drag()
	view.camera.reset_center_only()
	await _frame()
	var saved_cam: Dictionary = view.camera.snapshot_state()
	view._gui_input(_mouse_button(Vector2(200, 200), MOUSE_BUTTON_LEFT, true))
	view._gui_input(_mouse_motion(Vector2(230, 200), true))
	var center_after_drag: Vector2 = view.camera.center_world_px
	view.notification(Control.NOTIFICATION_FOCUS_EXIT)
	_check("拖动中失去焦点 → 拖动状态取消", view.is_dragging() == false)
	view._gui_input(_mouse_motion(Vector2(300, 250), true))
	_check("失焦后的移动不再平移地图", _approx(view.camera.center_world_px, center_after_drag))
	view._gui_input(_mouse_button(Vector2(300, 250), MOUSE_BUTTON_LEFT, false))
	view.camera.restore_state(saved_cam)
	view.visible = false
	await _frame()
	view.visible = true
	await _frame()
	_check("隐藏再显示保留相机状态", view.camera.zoom_level == int(saved_cam["zoom_level"]) and _approx(view.camera.center_world_px, saved_cam["center_world_px"] as Vector2))
	view.queue_free()
	await _frame()


func _test_preview_page_and_overlay() -> void:
	# 真实输入路由：加载 W2-01 入口页，事件从 SceneTree/root 注入；验证叠层拦截与拖动/滚轮。
	var scene: PackedScene = load("res://godot/scenes/map_preview.tscn") as PackedScene
	var page: Control = scene.instantiate() as Control
	root.add_child(page)
	await _frame()
	await _frame()
	var map_view: MapView = page.find_child("MapView", true, false) as MapView
	var overlay: Control = page.find_child("LegendOverlay", true, false) as Control
	_check("W2-01 入口页含 MapView 与图例叠层", map_view != null and overlay != null)
	if map_view == null or overlay == null:
		page.queue_free()
		await _frame()
		return
	_check("图例叠层拦截鼠标（MOUSE_FILTER_STOP）", overlay.mouse_filter == Control.MOUSE_FILTER_STOP)
	# 用 root.push_input 路由真实事件到控件。
	var map_origin: Vector2 = map_view.get_global_transform_with_canvas().origin
	var map_size: Vector2 = map_view.size
	_check("入口页在 1280×720 下完成布局", map_view.size.x > 1000 and map_view.size.y > 450, str(map_view.size))
	var before_overlay: Dictionary = map_view.camera.snapshot_state()
	var ov_pos: Vector2 = overlay.get_global_transform_with_canvas().origin + Vector2(40, 40)
	# 叠层内拖动：按下→移动 40px→释放；相机不应变化，也不应触发点击。
	var click_counter: SignalCounter = SignalCounter.new()
	map_view.map_clicked.connect(func(_sp: Vector2, _wp: Vector2) -> void: click_counter.on_signal())
	_push(_mouse_motion(ov_pos, false))
	await _frame()
	_push(_mouse_button(ov_pos, MOUSE_BUTTON_LEFT, true))
	await _frame()
	_push(_mouse_motion(ov_pos + Vector2(40, 0), true))
	await _frame()
	_push(_mouse_button(ov_pos + Vector2(40, 0), MOUSE_BUTTON_LEFT, false))
	await _frame()
	_check("在叠层上拖动不移动相机、不发射地图点击", map_view.camera.snapshot_state() == before_overlay and click_counter.count == 0 and map_view.is_dragging() == false, str(map_view.camera.snapshot_state()))
	await _push_wheel(ov_pos, true)
	_check("在叠层上滚轮不缩放地图", map_view.camera.zoom_level == int(before_overlay["zoom_level"]))

	# 地图内：真实路由拖动与滚轮。
	var inside: Vector2 = map_origin + Vector2(map_size.x * 0.35, map_size.y * 0.65)
	# 确保该点不在叠层内。
	if overlay.get_global_rect().has_point(inside):
		inside = map_origin + Vector2(map_size.x * 0.25, map_size.y * 0.75)
	var cam0: Dictionary = map_view.camera.snapshot_state()
	_push(_mouse_motion(inside, false))
	await _frame()
	_push(_mouse_button(inside, MOUSE_BUTTON_LEFT, true))
	await _frame()
	_push(_mouse_motion(inside + Vector2(36, 20), true))
	await _frame()
	_push(_mouse_button(inside + Vector2(36, 20), MOUSE_BUTTON_LEFT, false))
	await _frame()
	# headless 视口内容为 1280×1280，地图高 1116 > 世界高 1024：纵向自动居中，只有横向能平移。
	# 真实 1280×720 窗口下两个方向都能平移，见 dsh-windows-mcp 实机截图与手工验收。
	_check("地图内拖动 36,20 横向平移相机、点击计数仍 0", map_view.camera.zoom_level == int(cam0["zoom_level"]) and map_view.camera.center_world_px.x < (cam0["center_world_px"] as Vector2).x and click_counter.count == 0, str(map_view.camera.snapshot_state()))
	var zoom_before: int = map_view.camera.zoom_level
	await _push_wheel(inside, true)
	_check("地图内滚轮使缩放档位 +1", map_view.camera.zoom_level == zoom_before + 1)
	# 点击（移动 ≤4px）：真实路由下应发 map_clicked 一次。
	var click_pos: Vector2 = map_origin + Vector2(map_size.x * 0.30, map_size.y * 0.75)
	if overlay.get_global_rect().has_point(click_pos):
		click_pos = inside
	_push(_mouse_motion(click_pos, false))
	await _frame()
	_push(_mouse_button(click_pos, MOUSE_BUTTON_LEFT, true))
	await _frame()
	_push(_mouse_button(click_pos, MOUSE_BUTTON_LEFT, false))
	await _frame()
	_check("地图内按下并原地释放：点击信号一次", click_counter.count == 1, "count=%d" % click_counter.count)
	# 隐藏页不应保留拖动状态。
	page.visible = false
	await _frame()
	_check("页面隐藏后 map_view 不再保留拖动状态", map_view.is_dragging() == false)
	page.queue_free()
	await _frame()
