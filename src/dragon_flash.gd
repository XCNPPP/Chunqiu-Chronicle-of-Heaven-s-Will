extends Control
## 岁末彩蛋：一条墨色乌龙自天穹一闪而过。纯绘制、无外部素材。

const DURATION := 1.95

var _elapsed: float = 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	queue_redraw()


func _process(delta: float) -> void:
	_elapsed += delta
	queue_redraw()
	if _elapsed >= DURATION:
		queue_free()


func _draw() -> void:
	if _elapsed >= DURATION:
		return
	var k: float = clampf(minf(size.x / 1180.0, size.y / 760.0), 0.70, 1.55)
	var fade_in: float = clampf(_elapsed / 0.16, 0.0, 1.0)
	var fade_out: float = clampf((DURATION - _elapsed) / 0.36, 0.0, 1.0)
	var veil_alpha: float = fade_in * fade_out
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.012, 0.016, 0.026, 0.52 * veil_alpha))

	var t: float = clampf((_elapsed - 0.06) / (DURATION - 0.30), 0.0, 1.0)
	var eased: float = t * t * (3.0 - 2.0 * t)
	var head_pos: Vector2 = Vector2(lerpf(-size.x * 0.22, size.x * 1.18, eased), size.y * 0.24 + eased * size.y * 0.12)
	var body_length: float = size.x * 0.64
	var count: int = 62
	var phase: float = _elapsed * 7.5
	var points: Array[Vector2] = []
	var radii: Array[float] = []
	var twinkle: float = 0.86 + 0.14 * sin(_elapsed * 8.0)

	for i in range(count + 1):
		var u: float = float(i) / float(count)
		var seg_x: float = head_pos.x - u * body_length
		var wave: float = sin(u * TAU * 2.15 - phase) * (20.0 + 34.0 * u) * k
		var arc_down: float = u * size.y * 0.095
		var tail_curl: float = -pow(u, 4.0) * 36.0 * k
		var seg_y: float = head_pos.y + arc_down + wave + tail_curl
		points.append(Vector2(seg_x, seg_y))
		var radius: float = (2.0 + 21.0 * pow(1.0 - u, 0.68)) * k
		radius *= 0.88 + 0.12 * sin(u * PI * 7.0 + phase * 0.6)
		radii.append(radius)

	# 身后淡淡的墨云与金屑
	for i in range(count + 1):
		var u: float = float(i) / float(count)
		var p: Vector2 = points[i]
		var r: float = radii[i]
		if u > 0.42 and i % 3 == 0:
			draw_circle(p + Vector2(-r * 0.8, r * 0.75), r * 2.4, Color(0.03, 0.035, 0.055, 0.11 * fade_in))
		if i % 9 == 0:
			var wisp_x: float = p.x - (8.0 + u * 26.0) * k
			var wisp_y: float = p.y - r - (14.0 + 18.0 * u) * k + sin(phase * 0.7 + i) * 6.0 * k
			draw_circle(Vector2(wisp_x, wisp_y), (1.2 + 1.6 * u) * k, Color(0.84, 0.66, 0.33, 0.30 * twinkle * fade_in))

	# 墨色龙身：从尾向头叠画，靠近头部处更粗
	for i in range(count, -1, -1):
		var u: float = float(i) / float(count)
		var p: Vector2 = points[i]
		var r: float = radii[i]
		var edge_glow: Color = Color(0.70, 0.50, 0.21, 0.10 * fade_in)
		draw_circle(p, r + 7.0 * k, edge_glow)
		draw_circle(p, r, Color(0.032, 0.038, 0.055, 0.98 * fade_in))
		draw_circle(p + Vector2(0, -r * 0.25), r * 0.72, Color(0.055, 0.063, 0.085, 0.72 * fade_in))

	# 背脊：若有若无的暗金脊线
	var spine: PackedVector2Array = PackedVector2Array()
	for i in range(0, count * 3 / 4 + 1):
		var u: float = float(i) / float(count)
		var p: Vector2 = points[i]
		spine.append(p + Vector2(0, -radii[i] * 0.48))
	draw_polyline(spine, Color(0.78, 0.59, 0.30, 0.28 * fade_in), 1.5 * k, true)

	# 背鳍
	for i in [18, 26, 34, 42]:
		var p: Vector2 = points[i]
		var r: float = radii[i]
		var u: float = float(i) / float(count)
		var fin_h: float = (17.0 - 7.0 * u) * k
		var fin: PackedVector2Array = PackedVector2Array([
			p + Vector2(-r * 0.35, -r * 0.72),
			p + Vector2(-5.0 * k, -r - fin_h),
			p + Vector2(r * 0.65, -r * 0.62),
		])
		draw_colored_polygon(fin, Color(0.025, 0.030, 0.046, 0.95 * fade_in))
		draw_polyline(PackedVector2Array([fin[0], fin[1], fin[2]]), Color(0.72, 0.55, 0.28, 0.45 * fade_in), 1.2 * k, true)

	# 两只向后探出的龙爪
	_draw_leg(points[21], radii[21], k, fade_in, Vector2(-1, 0.88), 1.0, phase)
	_draw_leg(points[37], radii[37], k, fade_in, Vector2(-0.9, 0.95), 0.84, phase + 1.3)

	# 尾端墨气与须
	var tail: Vector2 = points[count]
	for wisp in range(3):
		var curve: PackedVector2Array = PackedVector2Array()
		for j in range(14):
			var u: float = float(j) / 13.0
			var px: float = tail.x - u * (86.0 + 28.0 * wisp) * k
			var py: float = tail.y + sin(u * PI * 2.0 + phase + wisp * 1.7) * (9.0 + 7.0 * wisp) * k + u * (wisp - 1) * 22.0 * k
			curve.append(Vector2(px, py))
		draw_polyline(curve, Color(0.03, 0.036, 0.055, (0.60 - 0.13 * wisp) * fade_in), (5.0 - wisp) * k, true)

	# 龙首
	_draw_head(head_pos, k, fade_in, phase)


func _draw_leg(base: Vector2, radius: float, k: float, alpha: float, direction: Vector2, scale_leg: float, phase: float) -> void:
	var start: Vector2 = base + direction * (radius * 0.55)
	var knee: Vector2 = start + Vector2(-18.0, 25.0) * k * scale_leg
	var ankle: Vector2 = knee + Vector2(12.0, 22.0) * k * scale_leg
	var swing: float = sin(phase * 1.1 + base.x * 0.01) * 4.0 * k
	ankle.x += swing
	var leg_pts: PackedVector2Array = PackedVector2Array([
		start, knee, ankle
	])
	draw_polyline(leg_pts, Color(0.03, 0.035, 0.052, 0.96 * alpha), 7.0 * k * scale_leg, true)
	draw_circle(knee, 5.0 * k * scale_leg, Color(0.035, 0.04, 0.06, 0.96 * alpha))
	draw_line(leg_pts[0], leg_pts[1], Color(0.65, 0.48, 0.24, 0.20 * alpha), 1.4 * k, true)
	for claw in range(3):
		var tip: Vector2 = ankle + Vector2((claw - 1) * 9.0, 14.0) * k * scale_leg
		tip.x += direction.x * 4.0 * k
		draw_line(ankle, tip, Color(0.04, 0.04, 0.06, 0.94 * alpha), 2.6 * k * scale_leg, true)
		draw_circle(tip, 1.6 * k * scale_leg, Color(0.82, 0.64, 0.34, 0.72 * alpha))


func _draw_head(head: Vector2, k: float, alpha: float, phase: float) -> void:
	var ink: Color = Color(0.028, 0.033, 0.05, 0.99 * alpha)
	var rim: Color = Color(0.78, 0.60, 0.31, 0.55 * alpha)
	# 后脑与颊
	var skull: PackedVector2Array = PackedVector2Array([
		head + Vector2(44, -10) * k,
		head + Vector2(26, -24) * k,
		head + Vector2(4, -28) * k,
		head + Vector2(-17, -20) * k,
		head + Vector2(-22, -3) * k,
		head + Vector2(-8, 16) * k,
		head + Vector2(19, 17) * k,
		head + Vector2(38, 9) * k,
	])
	draw_colored_polygon(skull, ink)
	# 头顶墨冠
	var crown: PackedVector2Array = PackedVector2Array([
		head + Vector2(6, -26) * k,
		head + Vector2(-12, -42) * k,
		head + Vector2(-2, -24) * k,
		head + Vector2(-26, -34) * k,
		head + Vector2(-15, -15) * k,
	])
	draw_colored_polygon(crown, Color(0.04, 0.045, 0.067, 0.96 * alpha))

	# 鹿角般的双角，向后上方伸展
	for side in [0, 1]:
		var offset: Vector2 = Vector2(0, side * 9.0) * k
		var horn: PackedVector2Array = PackedVector2Array([
			head + Vector2(-10, -21) * k + offset,
			head + Vector2(-36, -54) * k + offset,
			head + Vector2(-52, -62) * k + offset,
			head + Vector2(-72, -57) * k + offset,
		])
		draw_polyline(horn, Color(0.035, 0.038, 0.055, 0.98 * alpha), 4.2 * k, true)
		draw_polyline(horn, Color(0.75, 0.58, 0.31, 0.42 * alpha), 1.2 * k, true)
		var branch: PackedVector2Array = PackedVector2Array([
			head + Vector2(-36, -54) * k + offset,
			head + Vector2(-44, -72) * k + offset,
		])
		draw_polyline(branch, Color(0.04, 0.04, 0.06, 0.95 * alpha), 3.0 * k, true)
		draw_circle(head + Vector2(-72, -57) * k + offset, 2.0 * k, Color(0.84, 0.66, 0.35, 0.62 * alpha))

	# 长须：从吻部探出，随风摆动
	var wobble: float = sin(phase * 0.8) * 6.0 * k
	var w1: PackedVector2Array = PackedVector2Array()
	var w2: PackedVector2Array = PackedVector2Array()
	for i in range(13):
		var u: float = float(i) / 12.0
		w1.append(head + Vector2(36.0 + u * 82.0, -10.0 - sin(u * PI * 0.8) * 27.0 + u * (wobble / k)) * k)
		w2.append(head + Vector2(36.0 + u * 74.0, 8.0 + sin(u * PI * 0.85) * 22.0 + u * (wobble / k) * 0.7) * k)
	draw_polyline(w1, Color(0.04, 0.045, 0.065, 0.92 * alpha), 2.4 * k, true)
	draw_polyline(w2, Color(0.04, 0.045, 0.065, 0.92 * alpha), 2.0 * k, true)
	draw_polyline(w1, Color(0.8, 0.63, 0.34, 0.22 * alpha), 1.0 * k, true)

	# 吻部、口线与鼻
	draw_line(head + Vector2(18, 7) * k, head + Vector2(41, 4) * k, Color(0.78, 0.60, 0.32, 0.64 * alpha), 2.1 * k, true)
	draw_circle(head + Vector2(38, -4) * k, 2.2 * k, Color(0.75, 0.58, 0.31, 0.34 * alpha))

	# 金睛：一闪而过时最亮的一点
	var eye_glow: Color = Color(1.0, 0.72, 0.26, 0.22 * alpha)
	draw_circle(head + Vector2(13, -11) * k, 11.0 * k, eye_glow)
	draw_circle(head + Vector2(13, -11) * k, 4.4 * k, Color(1.0, 0.81, 0.38, 0.98 * alpha))
	draw_circle(head + Vector2(14, -12) * k, 1.8 * k, Color(1.0, 0.96, 0.78, alpha))
	# 眉骨
	draw_polyline(PackedVector2Array([head + Vector2(4, -18) * k, head + Vector2(19, -20) * k, head + Vector2(28, -16) * k]), Color(0.70, 0.52, 0.26, 0.42 * alpha), 2.0 * k, true)
