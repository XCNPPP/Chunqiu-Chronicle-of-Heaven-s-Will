extends SceneTree
## S03 真实投影三页截图（非 headless，windowed 1280×720）。
## 运行：godot --path N1_灰盒 --resolution 1280x720 --script res://tests/capture_lean_m1.gd
## 用默认入口 main.tscn → game_shell（内部 N1SessionFactory.build_wired_default() 真实会话）；
## 通过真实规则 run_days 推进时钟后 shell.refresh_n1_view() 重读 N1ReadModel；不编辑图片、不写规则。
## 第二轮的滚动截图只设置已存在页面里的 ScrollContainer.scroll_vertical（PageScroll），不增删改任何页面/壳层节点或数据。

const EVIDENCE_DIR := "res://docs/N1_收口_降本增效/evidence/M1/S03"
## [page_id, 截图名, 滚动目标卡片节点名（空=首屏顶部）]
const SHOTS := [
	["overview", "s03_overview_initial_-770-01-01", ""],
	["granary", "s03_granary_initial_-770-01-01", ""],
	["granary", "s03_granary_initial_-770-01-01_regions", "GranaryRegion_qin_qixi"],
	["finance", "s03_finance_initial_-770-01-01", ""],
	["finance", "s03_finance_initial_-770-01-01_treasury", "FinanceTreasury"],
	["overview", "s03_overview_-770-01-17_after_poll", ""],
	["granary", "s03_granary_-770-01-17_after_poll", ""],
	["granary", "s03_granary_-770-01-17_after_poll_regions", "GranaryRegion_qin_qixi"],
	["granary", "s03_granary_-770-01-17_after_poll_people", "GranaryPeople"],
	["finance", "s03_finance_-770-01-17_after_poll", ""],
	["finance", "s03_finance_-770-01-17_after_poll_treasury", "FinanceTreasury"],
	["finance", "s03_finance_-770-01-17_after_poll_region_qin_qixi", "FinanceRegion_qin_qixi"],
	["finance", "s03_finance_-770-01-17_after_poll_totals", "FinanceTotals"],
	["finance", "s03_finance_-770-01-17_after_poll_ledger", "FinanceLedger"],
	["overview", "s03_overview_-769-01-01_year_end", ""],
	["granary", "s03_granary_-769-01-01_year_end", ""],
	["granary", "s03_granary_-769-01-01_year_end_regions", "GranaryRegion_qin_qixi"],
	["finance", "s03_finance_-769-01-01_year_end", ""],
	["finance", "s03_finance_-769-01-01_year_end_treasury", "FinanceTreasury"],
	["finance", "s03_finance_-769-01-01_year_end_poll_empty", "FinancePollEmpty"],
	["finance", "s03_finance_-769-01-01_year_end_totals", "FinanceTotals"],
	["finance", "s03_finance_-769-01-01_year_end_ledger", "FinanceLedger"],
]


func _initialize() -> void:
	call_deferred("_run")


func _frames(count: int = 3) -> void:
	for i in range(count):
		await process_frame


func _shot(name: String) -> void:
	await _frames(4)
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path("%s/%s.png" % [EVIDENCE_DIR, name])
	var err: int = img.save_png(path)
	var size: Vector2i = img.get_size()
	print("SHOT %s size=%dx%d err=%d path=%s" % [name, size.x, size.y, err, path])


## 只设置现有 PageScroll 的滚动偏移，把已命名卡片滚到视口上方（留 8px 边距）；不改页面/壳层代码与数据。
func _scroll_to(page: Control, target_name: String) -> String:
	if page == null:
		return "target=%s FAIL no_page" % target_name
	var scroll: ScrollContainer = page.find_child("PageScroll", true, false) as ScrollContainer
	var target: Control = page.find_child(target_name, true, false) as Control
	if scroll == null:
		return "target=%s FAIL no_PageScroll" % target_name
	if target == null:
		return "target=%s FAIL no_target" % target_name
	var bar: VScrollBar = scroll.get_v_scroll_bar()
	var cur: int = scroll.scroll_vertical
	var rel_y: float = target.global_position.y - scroll.global_position.y
	var want: int = int(round(rel_y + float(cur) - 8.0))
	var max_scroll: int = int(floor(max(0.0, bar.max_value - bar.page)))
	var applied: int = clampi(want, 0, max_scroll)
	scroll.scroll_vertical = applied
	await _frames(4)
	var actual: int = scroll.scroll_vertical
	var actual_max: int = int(floor(max(0.0, bar.max_value - bar.page)))
	print("SCROLL target=%s want=%d applied=%d actual=%d max=%d page=%s" % [target_name, want, applied, actual, actual_max, page.name])
	return "target=%s scroll=%d/%d" % [target_name, actual, actual_max]


func _capture_page(shell: Control, pid: String, shot_name: String, scroll_target: String = "") -> void:
	var ok_nav: bool = bool(shell.call("navigate_to", pid))
	await _frames(2)
	var view: Dictionary = shell.call("get_n1_view")
	var clock: Dictionary = view.get("clock", {})
	var page: Control = shell.call("get_page", pid) as Control
	var scroll_note: String = "target=top scroll=0"
	if not scroll_target.is_empty():
		scroll_note = await _scroll_to(page, scroll_target)
	else:
		# 回到首屏顶部，避免复用同一页面时残留上一张滚动截图的位置。
		var top_scroll: ScrollContainer = page.find_child("PageScroll", true, false) as ScrollContainer if page != null else null
		if top_scroll != null:
			top_scroll.scroll_vertical = 0
			await _frames(3)
			scroll_note = "target=top scroll=%d" % top_scroll.scroll_vertical
	print("SHOT_PAGE %s navigate=%s date=%s %s" % [shot_name, str(ok_nav), str(clock.get("date_label", "")), scroll_note])
	await _shot(shot_name)


func _run() -> void:
	root.size = Vector2i(1280, 720)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(EVIDENCE_DIR))
	var shell: Control = (load("res://godot/main.tscn") as PackedScene).instantiate() as Control
	root.add_child(shell)
	await _frames(6)
	print("SHELL n1_ok=%s err=%s page=%s" % [str(shell.call("is_n1_ok")), str(shell.call("get_n1_error")), str(shell.call("get_current_page_id"))])
	if not bool(shell.call("is_n1_ok")):
		print("CAPTURE ABORT: n1 not ok: %s" % str(shell.call("get_n1_error")))
		shell.queue_free()
		await _frames(2)
		quit(2)
		return
	var sess: Variant = shell.call("get_n1_session")
	for spec in SHOTS:
		await _capture_page(shell, str(spec[0]), str(spec[1]), str(spec[2]))
		var name: String = str(spec[1])
		if name == "s03_finance_initial_-770-01-01_treasury":
			var r1: Dictionary = sess.call("run_days", 16)
			print("RUN_DAYS 16 ok=%s clock=%s" % [str(r1.get("ok")), str(r1.get("clock"))])
			shell.call("refresh_n1_view")
			await _frames(3)
		elif name == "s03_finance_-770-01-17_after_poll_ledger":
			var r2: Dictionary = sess.call("run_days", 344)
			print("RUN_DAYS 344 ok=%s clock=%s" % [str(r2.get("ok")), str(r2.get("clock"))])
			shell.call("refresh_n1_view")
			await _frames(3)
	var final_view: Dictionary = shell.call("get_n1_view")
	print("FINAL date=%s cash_field=%s" % [str(final_view.get("clock", {}).get("date_label", "")), str(final_view.get("meta", {}).get("source", ""))])
	shell.queue_free()
	await _frames(3)
	quit(0)
