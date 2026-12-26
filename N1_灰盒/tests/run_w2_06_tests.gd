extends SceneTree
## N1 · W2-06 自动测试（headless）。
## 运行：Godot --headless --path N1_灰盒 --script res://tests/run_w2_06_tests.gd
## 覆盖：W1 空年 3 年内存冒烟、性能统计 helper、可读性静态/运行期断言。

const Helpers = preload("res://tests/w1_test_helpers.gd")
const DataCatalog = preload("res://godot/scripts/core/data_catalog.gd")
const RulesCore = preload("res://godot/scripts/core/rules_core.gd")
const TickEngine = preload("res://godot/scripts/core/tick_engine.gd")
const PerfStats = preload("res://tests/helpers/perf_stats.gd")
const GameShellScene = preload("res://godot/scripts/ui/shell/game_shell.gd")
const W2ViewProvider = preload("res://godot/scripts/readmodel/w2_view_provider.gd")
const N1Theme = preload("res://godot/scripts/ui/theme/n1_theme.gd")
const LayerRenderer = preload("res://godot/scripts/ui/map/map_layer_renderer.gd")
const MapPreview = preload("res://godot/scripts/ui/map_preview_screen.gd")

var _passed: int = 0
var _failed: int = 0


func _initialize() -> void:
	_run()


func _frames(n: int) -> void:
	for _i in range(n):
		await process_frame


func _check(ok: bool, label: String, detail: String = "") -> void:
	if ok:
		_passed += 1
		print("  PASS  %s" % label)
	else:
		_failed += 1
		print("  FAIL  %s%s" % [label, (" — " + detail) if detail != "" else ""])


func _read(rel_path: String) -> String:
	var f: FileAccess = FileAccess.open(ProjectSettings.globalize_path(rel_path), FileAccess.READ)
	if f == null:
		return ""
	return f.get_as_text()


func _test_perf_stats() -> void:
	print("\n[性能统计 helper · nearest-rank / 桶 / 内存 / 判定]")
	var seq: Array = []
	for i in range(1, 21):
		seq.append(float(i))
	_check(is_equal_approx(PerfStats.nearest_rank_ms(seq, 0.95), 19.0), "p95 nearest-rank：20 个数取升序第 19 个（19ms）", str(PerfStats.nearest_rank_ms(seq, 0.95)))
	_check(is_equal_approx(PerfStats.nearest_rank_ms(seq, 0.50), 10.0), "p50：升序第 10 个（10ms）")
	_check(is_equal_approx(PerfStats.nearest_rank_ms(seq, 0.99), 20.0), "p99：升序第 20 个（20ms）")
	_check(is_equal_approx(PerfStats.nearest_rank_ms([50, 10, 40, 20, 30], 0.95), 50.0), "p95 输入乱序也先排序（50ms）")
	_check(is_equal_approx(PerfStats.nearest_rank_ms([], 0.95), 0.0), "空数组 nearest-rank 返回 0，不崩")
	var dirty: Array = [NAN, INF, -5.0, 10.0, 30.0]
	_check(is_equal_approx(PerfStats.nearest_rank_ms(dirty, 0.95), 30.0), "脏值非有限/负数清洗为 0 后排序")

	var clean: Array = []
	for i in range(100):
		clean.append(16.0)
	clean.append(200.0)
	var clean_d: Dictionary = PerfStats.distribution(clean)
	_check(int(clean_d["frames"]) == 101 and is_equal_approx(float(clean_d["avg_ms"]), PerfStats.round_to((1600.0 + 200.0) / 101.0, 3)), "分布均值按原始帧时计算", str(clean_d))
	_check(is_equal_approx(float(clean_d["p95_ms"]), 16.0) and is_equal_approx(float(clean_d["max_ms"]), 200.0), "101 帧中 1 个 200ms：p95=16（nearest-rank 第 96 帧），max=200")
	_check(int(clean_d["spike_frames_100_to_250ms"]) == 1 and int(clean_d["long_frames_gt_250ms"]) == 0, "200ms 计入 100–250ms 尖峰；不计长帧")
	var bad_frames: Array = []
	for i in range(90):
		bad_frames.append(10.0)
	for i in range(10):
		bad_frames.append(50.0)
	bad_frames.append(300.0)
	var bad_d: Dictionary = PerfStats.distribution(bad_frames)
	_check(is_equal_approx(float(bad_d["p95_ms"]), 50.0) and int(bad_d["frames_over_p95_limit"]) == 11, "101 帧中 11 帧 >33.3ms：p95=50、超线帧=11", str(bad_d))
	_check(int(bad_d["long_frames_gt_250ms"]) == 1 and is_equal_approx(float(bad_d["max_ms"]), 300.0), "300ms 计入长卡顿")
	var empty_d: Dictionary = PerfStats.distribution([])
	_check(int(empty_d["frames"]) == 0 and is_equal_approx(float(empty_d["avg_ms"]), 0.0), "空帧列表分布返回零值，不崩")
	var ignored_d: Dictionary = PerfStats.distribution([16.0, NAN, -2.0, "x", 20.0])
	_check(int(ignored_d["frames"]) == 2 and is_equal_approx(float(ignored_d["max_ms"]), 20.0), "分布忽略 NaN/负数/非数值")

	var buckets: Dictionary = PerfStats.one_second_buckets([60, 61, 0, 59, 30])
	_check(int(buckets["eligible_buckets"]) == 5 and is_equal_approx(float(buckets["min_fps"]), 0.0) and int(buckets["min_bucket_index"]) == 2 and int(buckets["zero_buckets"]) == 1, "1 秒桶最低 FPS：5 桶中第 3 桶 0 帧 → 0，零桶计数=1", str(buckets))
	var buckets2: Dictionary = PerfStats.one_second_buckets([59, 60, 58, 61])
	_check(is_equal_approx(float(buckets2["min_fps"]), 58.0) and int(buckets2["min_bucket_index"]) == 2 and int(buckets2["zero_buckets"]) == 0, "1 秒桶最低 FPS：取最小真实桶帧数 58")
	var buckets0: Dictionary = PerfStats.one_second_buckets([])
	_check(int(buckets0["eligible_buckets"]) == 0 and is_equal_approx(float(buckets0["min_fps"]), 0.0), "空桶列表返回零值，不崩")

	var base_mb: int = 100 * 1024 * 1024
	var good_mem: Dictionary = PerfStats.memory_verdict(base_mb, base_mb, [base_mb - 1048576, base_mb + 1048576, base_mb - 262144, base_mb + 1048576], base_mb + 1048576)
	_check(bool(good_mem["ok"]) and bool(good_mem["growth_ok"]) and not bool(good_mem["monotonic_rising"]), "内存：预热后→结束 +1MiB 且四点不单调上升 → 通过", str(good_mem))
	var mono_mem: Dictionary = PerfStats.memory_verdict(base_mb, base_mb, [base_mb + 100, base_mb + 200, base_mb + 300, base_mb + 400], base_mb + 400)
	_check(bool(mono_mem["growth_ok"]) and bool(mono_mem["monotonic_rising"]) and not bool(mono_mem["ok"]), "内存：四点连续单调上升，即使增幅小也判失败")
	var huge_mem: Dictionary = PerfStats.memory_verdict(base_mb, base_mb, [base_mb + 1, base_mb + 5, base_mb - 1, base_mb + 6 * 1024 * 1024], base_mb + 6 * 1024 * 1024)
	_check(not bool(huge_mem["growth_ok"]) and not bool(huge_mem["ok"]) and int(huge_mem["growth_limit_bytes"]) == 5 * 1024 * 1024, "内存：100MiB 基线增长 6MiB > max(5%=5MiB,2MiB) 判失败")
	var small_base: int = 20 * 1024 * 1024
	var floor_mem: Dictionary = PerfStats.memory_verdict(small_base, small_base, [small_base + 10, small_base + 20, small_base - 10, small_base + 1500000], small_base + 1500000)
	_check(bool(floor_mem["ok"]) and int(floor_mem["growth_limit_bytes"]) == 2 * 1024 * 1024, "内存：小基线时 2MiB 下限生效（+1.5MiB 通过）", str(floor_mem))
	var no_quarters: Dictionary = PerfStats.memory_verdict(base_mb, base_mb, [base_mb + 10], base_mb + 10)
	_check(not bool(no_quarters["ok"]) and not bool(no_quarters["quarter_points_valid"]), "内存：缺失 15/30/45/60 四点不判通过")

	var good_verdict: Dictionary = PerfStats.verdict(60.0, 20.0, 0, 0, good_mem)
	_check(bool(good_verdict["ok"]) and bool(good_verdict["target_avg_fps_60_hit"]), "判定：avg60、p95 20ms、长帧0、错误0、内存通过 → 总通过且达 60 目标", str(good_verdict))
	var min_verdict: Dictionary = PerfStats.verdict(30.0, 33.3, 0, 0, good_mem)
	_check(bool(min_verdict["ok"]) and not bool(min_verdict["target_avg_fps_60_hit"]), "判定：avg=30 与 p95=33.3 边界值视为达标，未达 60 目标")
	_check(not bool(PerfStats.verdict(29.99, 20.0, 0, 0, good_mem)["ok"]), "判定：avg<30 失败")
	_check(not bool(PerfStats.verdict(60.0, 33.301, 0, 0, good_mem)["ok"]), "判定：p95>33.3 失败")
	_check(not bool(PerfStats.verdict(60.0, 20.0, 1, 0, good_mem)["ok"]), "判定：存在 >250ms 长帧失败")
	_check(not bool(PerfStats.verdict(60.0, 20.0, 0, 1, good_mem)["ok"]), "判定：存在脚本错误失败")
	_check(not bool(PerfStats.verdict(60.0, 20.0, 0, 0, mono_mem)["ok"]), "判定：内存不通过则总判定失败")
	_check(not bool(PerfStats.verdict(NAN, 20.0, 0, 0, good_mem)["ok"]) and not bool(PerfStats.verdict(60.0, NAN, 0, 0, good_mem)["ok"]), "判定：NaN 指标不判通过")


func _test_w1_three_year_smoke() -> void:
	print("\n[W1 空年冒烟 · 内存运行 3 年/1080 日]")
	var save_dir_path: String = "user://n1_greybox"
	var before_list: Array = _dir_signature(save_dir_path)
	var clk: Dictionary = DataCatalog.load_clock_config()
	var reg: Dictionary = DataCatalog.load_state_registry()
	_check(bool(clk.get("ok", false)) and bool(reg.get("ok", false)), "官方 clock/state_buckets 可读")
	var created: Dictionary = RulesCore.create(20261226, clk["data"], reg["data"], "N1_W2_06_SMOKE")
	_check(bool(created.get("ok", false)), "规则内核可在内存创建（不写档）", str(created))
	if not bool(created.get("ok", false)):
		return
	var core: RefCounted = created["rules"]
	var eng: RefCounted = TickEngine.new(core)
	var result: Dictionary = eng.run_years(3)
	_check(bool(result.get("ok", false)), "空年 run_years(3) 返回 ok", str(result))
	_check(int(result.get("days_run", -1)) == 1080, "空年冒烟真实推进 1080 日", str(result))
	_check(bool(result.get("finished", false)) and int(result.get("years_completed", -1)) == 3, "三年跑到终局（finished=true，years_completed=3）", str(result))
	var clock: Dictionary = core.clock_snapshot()
	_check(bool(clock.get("finished", false)) and int(clock.get("days_elapsed", -1)) == 1080 and int(clock.get("year", 0)) == -767 and int(clock.get("month", 0)) == 1 and int(clock.get("day", 0)) == 1, "三年 1080 日后达到终局时钟态（-767-01-01，finished=true）", str(clock))
	var view: Dictionary = core.get_view()
	_check((view["resources"] as Dictionary).is_empty() and (view["flags"] as Dictionary).is_empty() and int(view.get("effect_count", -1)) == 0, "空年不伪造资源/标记/效果")
	var after_list: Array = _dir_signature(save_dir_path)
	_check(before_list == after_list, "空年冒烟不创建/写入/改动 user://n1_greybox 存档目录", "%s vs %s" % [str(before_list), str(after_list)])


func _dir_signature(path: String) -> Array:
	var out: Array = []
	var dir: DirAccess = DirAccess.open(path)
	if dir == null:
		return out
	for name in dir.get_files():
		var f: FileAccess = FileAccess.open(path.path_join(name), FileAccess.READ)
		if f != null:
			var bytes: PackedByteArray = f.get_buffer(f.get_length())
			out.append("%s:%d:%d" % [name, bytes.size(), hash(bytes)])
		else:
			out.append("%s:?" % name)
	out.sort()
	return out


func _test_readability_static() -> void:
	print("\n[可读性静态断言 · 字号下限 / 滚动区域 / 禁止缩字号与假数据]")
	_check(int(N1Theme.FONT_BODY) >= 14, "N1Theme.FONT_BODY >= 14", str(N1Theme.FONT_BODY))
	_check(int(N1Theme.FONT_PAGE_TITLE) >= 20 and int(N1Theme.FONT_SECTION) >= 20, "页面标题/小节标题字号 >= 20", "%d/%d" % [N1Theme.FONT_PAGE_TITLE, N1Theme.FONT_SECTION])
	_check(int(N1Theme.FONT_SMALL) >= 14 and int(N1Theme.FONT_SUB) >= 14, "小字/副标题下限均为 14px（无 <14 正文字号）")
	_check(int(N1Theme.FONT_BRAND) >= 20, "品牌标题字号 >= 20", str(N1Theme.FONT_BRAND))
	var theme_src: String = _read("res://godot/scripts/ui/theme/n1_theme.gd")
	_check(not theme_src.is_empty() and theme_src.contains("FONT_BODY := 16") and theme_src.contains("FONT_SMALL := 14"), "主题源码实际常量：BODY=16、SMALL=14（防只改常量注释）")
	_check(theme_src.contains("SystemFont") and theme_src.contains("Microsoft YaHei"), "中文字体走 SystemFont 回退链")
	_check(int(MapPreview.LEGEND_BODY_FONT_PX) >= 14 and int(MapPreview.LEGEND_TITLE_FONT_PX) >= 20, "地图图例正文 >=14px、标题 >=20px", "%d/%d" % [MapPreview.LEGEND_BODY_FONT_PX, MapPreview.LEGEND_TITLE_FONT_PX])
	_check(int(LayerRenderer.SEASON_BADGE_FONT_PX) >= 14, "地图季节徽标字号 >=14px", str(LayerRenderer.SEASON_BADGE_FONT_PX))
	var min_label_px: int = 999
	for px in LayerRenderer.LABEL_FONT_BY_ZOOM:
		min_label_px = mini(min_label_px, int(px))
	_check(LayerRenderer.LABEL_FONT_BY_ZOOM.size() == 3 and min_label_px >= 14 and int(LayerRenderer.LABEL_FONT_BY_ZOOM[0]) == 14 and int(LayerRenderer.LABEL_FONT_BY_ZOOM[2]) >= 18, "地图标记字号三档均 >=14px，且低档为 14", str(LayerRenderer.LABEL_FONT_BY_ZOOM))
	var renderer_src: String = _read("res://godot/scripts/ui/map/map_layer_renderer.gd")
	_check(renderer_src.contains("const SEASON_BADGE_FONT_PX := 14") and renderer_src.contains("const LABEL_FONT_BY_ZOOM: Array[int] = [14, 16, 18]"), "渲染器源码实际字号常量 = 14 / [14,16,18]")
	var preview_src: String = _read("res://godot/scripts/ui/map_preview_screen.gd")
	_check(preview_src.contains("const LEGEND_BODY_FONT_PX := 14") and preview_src.contains("const LEGEND_TITLE_FONT_PX := 20"), "预览源码实际图例字号常量 = 14 / 20")
	_check(preview_src.contains("_legend_scroll.name = \"LegendScroll\"") and preview_src.contains("_legend_scroll.set_meta(\"n1_readonly_action\", \"scroll_view\")"), "图例内容位于带 scroll_view 元数据的 LegendScroll")
	_check(preview_src.contains("_legend_scroll.add_child(_legend_vbox)") and not preview_src.contains("_legend_vbox.clip_contents = true"), "图例 vbox 放入滚动容器而不是靠裁剪藏内容")
	_check(preview_src.contains("scroll_horizontal_enabled = false") or preview_src.contains("horizontal_scroll_mode"), "图例滚动容器可纵向滚动（配置存在）")
	var shell_src: String = _read("res://godot/scripts/ui/shell/game_shell.gd")
	_check(shell_src.contains("const UI = preload(\"res://godot/scripts/ui/theme/n1_theme.gd\")") and shell_src.contains("theme = UI.make_theme()"), "GameShell 统一应用 N1Theme（八页继承外壳主题）")
	# 数值单位与不单靠颜色：只读页面的关键单位/趋势文字仍需存在（静态检查外壳与总览页）。
	var overview_src: String = _read("res://godot/scripts/ui/pages/overview_page.gd")
	_check(overview_src.contains("占位总览") and overview_src.contains("status_strip") and overview_src.contains("只读外壳"), "总览页保留占位总览/只读外壳与夹具读数来源声明（静态）")
	_check(shell_src.contains("占位") and shell_src.contains("只读"), "占位徽标/只读说明仍由 GameShell 持续显示")
	# W2-02 固定 11 层与 UI 只改本地层的约束不能被可读性改动破坏。
	_check(LayerRenderer.LAYER_IDS == ["terrain", "water", "roads", "factions", "economy", "settlements", "projects", "flows", "military", "season", "labels"], "渲染器 11 层固定顺序未变")


func _test_legend_scroll_runtime() -> void:
	print("\n[图例滚动运行期 · GameShell 1280×720 stress]")
	root.size = Vector2i(1280, 720)
	await _frames(2)
	var shell: Control = GameShellScene.new()
	root.add_child(shell)
	await _frames(2)
	shell.call("set_fixture_loader", func() -> Dictionary: return W2ViewProvider.load_stress())
	await _frames(3)
	var page: Control = shell.call("get_map_page") as Control
	var preview: Control = page.call("get_map_preview") as Control if page != null else null
	_check(preview != null, "GameShell 地图页可取得嵌入预览")
	if preview != null:
		var scroll: ScrollContainer = preview.find_child("LegendScroll", true, false) as ScrollContainer
		_check(scroll != null, "嵌入预览存在 LegendScroll")
		if scroll != null:
			_check(str(scroll.get_meta("n1_readonly_action", "")) == "scroll_view", "LegendScroll 保留 scroll_view 只读白名单元数据")
			_check(scroll.vertical_scroll_mode != ScrollContainer.SCROLL_MODE_DISABLED, "LegendScroll 纵向滚动模式未禁用")
			var vbar: VScrollBar = scroll.get_v_scroll_bar()
			var overflow: bool = vbar.max_value > vbar.page + 0.5
			_check(vbar.max_value >= vbar.page - 0.5 and vbar.page > 0.0, "1280×720 外壳图例滚动区量程有效（内容未被裁剪丢失）", "max=%.1f page=%.1f" % [vbar.max_value, vbar.page])
			if not overflow:
				# headless 字体度量与真实 Windows 渲染不同：720 高时内容刚好放得下。
				# 临时压缩根窗口高度制造溢出，验证同一 LegendScroll 能滚到底（真实 720 的溢出由非 headless 证据证明）。
				root.size = Vector2i(1280, 640)
				await _frames(3)
				vbar = scroll.get_v_scroll_bar()
				overflow = vbar.max_value > vbar.page + 0.5
				_check(overflow, "图例可视高度受压时 LegendScroll 正确进入滚动（max > page）", "max=%.1f page=%.1f" % [vbar.max_value, vbar.page])
			if overflow:
				scroll.scroll_vertical = 100000
				await _frames(2)
				var bottom_delta: float = absf(float(scroll.scroll_vertical) - float(vbar.max_value - vbar.page))
				_check(scroll.scroll_vertical > 0 and bottom_delta <= 2.0, "LegendScroll 能滚到底部（末项/来源说明可达）", "scroll=%d target=%.1f" % [scroll.scroll_vertical, vbar.max_value - vbar.page])
				scroll.scroll_vertical = 0
				await _frames(1)
			_check(preview.get_global_rect().encloses(scroll.get_global_rect()), "图例滚动区在外壳预览矩形内，不越界", "%s in %s" % [str(scroll.get_global_rect()), str(preview.get_global_rect())])
			_check(scroll.horizontal_scroll_mode == ScrollContainer.SCROLL_MODE_DISABLED, "图例不发生横向滚动/溢出", str(scroll.horizontal_scroll_mode))
	root.remove_child(shell)
	shell.queue_free()
	await _frames(1)


func _run() -> void:
	print("== N1 · W2-06 自动测试（headless）==")
	_test_perf_stats()
	_test_w1_three_year_smoke()
	_test_readability_static()
	await _test_legend_scroll_runtime()
	print("\n== W2-06 合计：%d 通过，%d 失败 ==" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)
