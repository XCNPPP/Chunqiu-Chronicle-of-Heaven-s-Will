extends SceneTree
## S07 最小天意闭环截图（非 headless，windowed 1280×720）。
## 运行：godot --path N1_灰盒 --resolution 1280x720 --script res://tests/capture_lean_s07.gd
##
## 流程说明（真实 session / 真实规则，不用 mock、不编辑图片）：
##  - 入口 main.tscn → game_shell；默认会话（M1）就绪后，用 N1SessionFactory.build_wired_m2(夹具, seed=42, "QIN")
##    装配真实 M2 会话，并挂载 destiny（W7）与 ai（S06）模块，注入 shell.set_n1_session(session)。
##  - 天意写入只经 N1IntentGateway.submit(actor="ui_destiny")（与 destiny_ui_controller.gd 相同的网关入口；
##    request_id 由本脚本确定性给出 cap:42:<op>:<n>，规则回执记录实际 ID）。
##  - 推进用真实规则 session.run_days()；S06 纪要由 N1AIBrain(protocol=null).run_quarter() 产出（离线规则兜底，不联网）。
##  - 截图滚动只设置已存在页面里 PageScroll.scroll_vertical（不改页面/壳层节点与数据）。

const Factory = preload("res://godot/scripts/readmodel/n1_session_factory.gd")
const Destiny = preload("res://godot/scripts/core/n1_destiny_state.gd")
const N1IntentGateway = preload("res://godot/scripts/core/n1_intent_gateway.gd")
const N1AISession = preload("res://godot/scripts/ai/n1_ai_session.gd")
const N1AIBrain = preload("res://godot/scripts/ai/n1_ai_brain.gd")

const EVIDENCE_DIR := "res://docs/N1_收口_降本增效/evidence/M2/S07"
const YEAR0 := -770
const DREAM_TEXT := "敬天勤民，量入为出；岁末当以实绩验之。"
const ANNOT_COMMENT := "占卜既成，宜量入为出、以实绩验之。"


func _initialize() -> void:
	call_deferred("_run")


func _frames(count: int = 3) -> void:
	for i in range(count):
		await process_frame


func _shot(shot_name: String) -> void:
	await _frames(4)
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path("%s/%s.png" % [EVIDENCE_DIR, shot_name])
	var err: int = img.save_png(path)
	var size: Vector2i = img.get_size()
	print("SHOT %s size=%dx%d err=%d path=%s" % [shot_name, size.x, size.y, err, path])


func _find_label(page: Control, needle: String, prefix_only: bool = false) -> Label:
	if page == null:
		return null
	var labels: Array = page.find_children("*", "Label", true, false)
	for l in labels:
		var lb: Label = l as Label
		if lb == null or not lb.is_visible_in_tree():
			continue
		var t: String = lb.text
		if prefix_only:
			if t.begins_with(needle):
				return lb
		elif t.contains(needle):
			return lb
	return null


## 只设置现有 PageScroll 的滚动偏移，把 target 控件滚到视口上方（留 12px 边距）。
func _scroll_to_node(page: Control, target: Control, tag: String) -> String:
	if page == null:
		return "target=%s FAIL no_page" % tag
	var scroll: ScrollContainer = page.find_child("PageScroll", true, false) as ScrollContainer
	if scroll == null:
		return "target=%s FAIL no_PageScroll" % tag
	if target == null:
		return "target=%s FAIL no_target" % tag
	var bar: VScrollBar = scroll.get_v_scroll_bar()
	var cur: int = scroll.scroll_vertical
	var rel_y: float = target.global_position.y - scroll.global_position.y
	var want: int = int(round(rel_y + float(cur) - 12.0))
	var max_scroll: int = int(floor(max(0.0, bar.max_value - bar.page)))
	var applied: int = clampi(want, 0, max_scroll)
	scroll.scroll_vertical = applied
	await _frames(4)
	print("SCROLL target=%s want=%d applied=%d actual=%d max=%d page=%s" % [tag, want, applied, scroll.scroll_vertical, max_scroll, page.name])
	return "target=%s scroll=%d/%d" % [tag, scroll.scroll_vertical, max_scroll]


func _scroll_top(page: Control) -> Control:
	return null


## 抓一张：pid 页面，先回到顶部（或滚动到指定文本/命名控件），再截图。
func _capture(shell: Control, pid: String, shot_name: String, needle: String = "", needle_prefix_only: bool = false, node_name: String = "") -> void:
	var ok_nav: bool = bool(shell.call("navigate_to", pid))
	await _frames(4)
	var page: Control = shell.call("get_page", pid) as Control
	var scroll: ScrollContainer = page.find_child("PageScroll", true, false) as ScrollContainer if page != null else null
	var scroll_note: String = "target=top scroll=0"
	if scroll != null:
		scroll.scroll_vertical = 0
		await _frames(2)
	var target: Control = null
	var tag: String = ""
	if node_name != "":
		target = page.find_child(node_name, true, false) as Control if page != null else null
		tag = "node:" + node_name
	elif needle != "":
		target = _find_label(page, needle, needle_prefix_only)
		tag = "text:" + needle
	if target != null:
		scroll_note = await _scroll_to_node(page, target, tag)
	elif tag != "":
		scroll_note = "target=%s FAIL not_found" % tag
	print("SHOT_PAGE %s navigate=%s %s" % [shot_name, str(ok_nav), scroll_note])
	await _shot(shot_name)


func _run() -> void:
	root.size = Vector2i(1280, 720)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(EVIDENCE_DIR))
	var shell: Control = (load("res://godot/main.tscn") as PackedScene).instantiate() as Control
	root.add_child(shell)
	await _frames(8)
	print("SHELL n1_ok=%s err=%s page=%s" % [str(shell.call("is_n1_ok")), str(shell.call("get_n1_error")), str(shell.call("get_current_page_id"))])
	if not bool(shell.call("is_n1_ok")):
		print("CAPTURE ABORT: shell default n1 not ok: %s" % str(shell.call("get_n1_error")))
		shell.queue_free()
		await _frames(2)
		quit(2)
		return
	# ── 装配真实 M2 会话 + destiny + ai（与测试 _mk 相同的 attach 次序） ──
	var fx: Dictionary = Factory.load_fixtures()
	var res: Dictionary = Factory.build_wired_m2(fx, 42, "QIN")
	if not bool(res.get("ok", false)):
		print("CAPTURE ABORT: build_wired_m2 failed: %s" % str(res.get("code", "")))
		shell.queue_free()
		await _frames(2)
		quit(2)
		return
	var session = res["session"]
	var dm: Dictionary = Destiny.create(session)
	var dmod = dm["module"]
	session.attach_module("destiny", dmod)
	session.attach_handlers(dmod.handlers(), dmod.intent_specs())
	var ai_mk: Dictionary = N1AISession.create({"seed": 42, "nation_id": "QIN"})
	var ai_mod = ai_mk.get("module", null)
	session.attach_module("ai", ai_mod)
	var gw_res: Dictionary = N1IntentGateway.create(session)
	var gateway = gw_res.get("gateway", null)
	shell.call("set_n1_session", session)
	await _frames(4)
	print("SET_SESSION n1_ok=%s" % str(shell.call("is_n1_ok")))

	var seq := {}
	# ── 1) 占卜界面（未占卜：四方向档位 + 占卜按钮） ──
	await _capture(shell, "council", "s07_01_destiny_divination_form", "年度占卜 ·")
	var r_dv: Dictionary = gateway.submit("ui_destiny", {"request_id": "cap:42:divine:1", "kind": "destiny_divine", "payload": {"year": YEAR0, "military": 5, "diplomacy": 4, "economy": 3, "education": 2}})
	print("SUBMIT destiny_divine ok=%s code=%s receipt=%s" % [str(r_dv.get("ok", false)), str(r_dv.get("code", "")), str(r_dv.get("receipt_id", ""))])
	shell.call("refresh_n1_view")
	await _frames(4)
	await _capture(shell, "council", "s07_02_destiny_divined", "年度占卜 ·")

	# ── 2) 托梦密谈（国君开场 + 天意一段 + 国君回一句，规则占位） ──
	var r_dm: Dictionary = gateway.submit("ui_destiny", {"request_id": "cap:42:dream:1", "kind": "destiny_dream_send", "payload": {"text": DREAM_TEXT}})
	print("SUBMIT destiny_dream_send ok=%s code=%s reply_source=%s turns=%s" % [str(r_dm.get("ok", false)), str(r_dm.get("code", "")), str(r_dm.get("king_reply_source", "")), str(r_dm.get("transcript_turns", 0))])
	shell.call("refresh_n1_view")
	await _frames(4)
	await _capture(shell, "council", "s07_03_destiny_dream_transcript", "托梦密谈 · 国君开场")

	# ── 3) 封存末句 ──
	var r_sl: Dictionary = gateway.submit("ui_destiny", {"request_id": "cap:42:seal:1", "kind": "destiny_dream_seal", "payload": {"year": YEAR0, "text": DREAM_TEXT}})
	print("SUBMIT destiny_dream_seal ok=%s code=%s" % [str(r_sl.get("ok", false)), str(r_sl.get("code", ""))])
	shell.call("refresh_n1_view")
	await _frames(4)
	await _capture(shell, "council", "s07_04_destiny_dream_sealed", "已封存末句")

	# ── 4) 批注（占卜预测） ──
	var r_an: Dictionary = gateway.submit("ui_destiny", {"request_id": "cap:42:annotation:1", "kind": "destiny_annotation_set", "payload": {"target_kind": "divine_forecast", "target_id": "divine:-770", "mood": 1, "comment": ANNOT_COMMENT}})
	print("SUBMIT destiny_annotation_set ok=%s code=%s" % [str(r_an.get("ok", false)), str(r_an.get("code", ""))])
	shell.call("refresh_n1_view")
	await _frames(4)
	await _capture(shell, "council", "s07_05_destiny_annotation", "天意批注 · 记入账本")

	# ── 5) 国君季度纪要（S06 run_quarter，protocol=null 离线规则兜底；事实简报含天意段） ──
	var brain: RefCounted = N1AIBrain.new(null, "")
	var minutes: Dictionary = brain.run_quarter(session, gateway, ai_mod, YEAR0, 1)
	print("AI_QUARTER minutes_id=%s source=%s ok=%s" % [str(minutes.get("minutes_id", "")), str(minutes.get("source", "")), str(minutes.get("ok", ""))])
	shell.call("refresh_n1_view")
	await _frames(4)
	await _capture(shell, "council", "s07_06_destiny_ai_minutes_ref", "国君纪要引用（S06")

	# ── 6) 推进到 3 月 30 日（季末）→ 春祈（四时祭祀） ──
	var rr1: Dictionary = session.run_days(89)
	print("RUN_DAYS 89 ok=%s clock=%s" % [str(rr1.get("ok", false)), str(rr1.get("clock", {}))])
	shell.call("refresh_n1_view")
	await _frames(4)
	await _capture(shell, "council", "s07_07_destiny_rites_spring", "四时祭祀 · 司祭系统回执")

	# ── 7) 推进到年末（第 360 日 → 次年 1/1）→ 岁末结算（守恒划转） ──
	var rr2: Dictionary = session.run_days(271)
	print("RUN_DAYS 271 ok=%s clock=%s" % [str(rr2.get("ok", false)), str(rr2.get("clock", {}))])
	shell.call("refresh_n1_view")
	await _frames(4)
	await _capture(shell, "council", "s07_08_destiny_year_settlement", "岁末结算")

	# ── 8) 国史 / 秘录（因果时间线 + 预测对照 + 四祭 + 批注） ──
	await _capture(shell, "history", "s07_09_chronicle_timeline", "", false, "PageTitle")
	await _capture(shell, "history", "s07_10_chronicle_timeline_divine", "destiny_")
	await _capture(shell, "history", "s07_11_chronicle_prediction_vs_actual", "占卜预测 vs 岁末实际摘要")
	await _capture(shell, "history", "s07_12_chronicle_rites", "四时祭祀纪要")
	await _capture(shell, "history", "s07_13_chronicle_annotations", "天意批注账本")

	# ── 9) 总览页年末状态（真实投影，天意已入 headline） ──
	await _capture(shell, "overview", "s07_14_overview_year_end", "", false, "PageTitle")

	var rm_final: Dictionary = session.read_model(["destiny", "ai", "timeline", "headline", "clock", "finance"])
	var dz: Dictionary = rm_final.get("destiny", {})
	var hl: Dictionary = rm_final.get("headline", {}) if rm_final.get("headline", {}) is Dictionary else {}
	var ck: Dictionary = rm_final.get("clock", {}) if rm_final.get("clock", {}) is Dictionary else {}
	var last_review: Dictionary = {}
	var rvs: Array = dz.get("reviews", []) if dz.get("reviews", []) is Array else []
	if not rvs.is_empty():
		last_review = rvs[rvs.size() - 1]
	var g: Dictionary = last_review.get("growth", {}) if last_review.get("growth", {}) is Dictionary else {}
	print("FINAL clock=%s-%s-%s headline_divined=%s headline_bonus_bp=%s rite_count=%s reviews=%s annotations=%s minutes_refs=%s timeline=%s review_growth qian=%s treasury_delta=%s private_delta=%s sink_delta=%s" % [
		str(ck.get("year", "")), str(ck.get("month", "")), str(ck.get("day", "")),
		str(hl.get("destiny_divined", "")),
		str(hl.get("destiny_bonus_bp_sum", "")),
		str(dz.get("rite_count", 0)),
		str(dz.get("review_count", 0)),
		str(dz.get("annotation_count", 0)),
		str((dz.get("ai_minutes_refs", []) as Array).size()),
		str((rm_final.get("timeline", []) as Array).size()),
		str(g.get("total_qian", 0)), str(g.get("treasury_delta_qian", 0)), str(g.get("private_delta_qian", 0)), str(g.get("sink_delta_qian", 0)),
	])
	await _frames(2)
	shell.queue_free()
	await _frames(3)
	quit(0)
