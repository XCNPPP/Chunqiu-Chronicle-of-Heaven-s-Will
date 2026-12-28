extends RefCounted
## W2-06 性能统计纯函数。
## 无场景树、无全局状态；headless 单测直接对同一 helper 计算。

const P95_LIMIT_MS: float = 33.3
const AVG_FPS_MIN: float = 30.0
const AVG_FPS_TARGET: float = 60.0
const LONG_FRAME_MS: float = 250.0
const SPIKE_FRAME_MS: float = 100.0
const MEMORY_GROWTH_PCT: float = 0.05
const MEMORY_GROWTH_FLOOR: int = 2 * 1024 * 1024


static func _sanitize_nonneg(value: float) -> float:
	if not is_finite(value) or value < 0.0:
		return 0.0
	return value


static func round_to(value: float, digits: int = 3) -> float:
	if not is_finite(value):
		return 0.0
	var d: int = clampi(digits, 0, 9)
	var factor: float = pow(10.0, float(d))
	return round(value * factor) / factor


static func nearest_rank_ms(values: Array, percentile: float) -> float:
	if values.is_empty():
		return 0.0
	var sorted_values: Array[float] = []
	for v in values:
		sorted_values.append(_sanitize_nonneg(float(v)))
	sorted_values.sort()
	var n: int = sorted_values.size()
	var p: float = clampf(percentile, 0.0, 1.0)
	var rank: int = clampi(int(ceil(p * float(n))), 1, n)
	return sorted_values[rank - 1]


static func distribution(frame_ms: Array) -> Dictionary:
	var values: Array[float] = []
	var sum_ms: float = 0.0
	var long_frames: int = 0
	var spike_frames: int = 0
	var over_p95_limit: int = 0
	for v in frame_ms:
		if typeof(v) != TYPE_INT and typeof(v) != TYPE_FLOAT:
			continue
		var fv: float = float(v)
		if not is_finite(fv) or fv < 0.0:
			continue
		values.append(fv)
		sum_ms += fv
		if fv > LONG_FRAME_MS:
			long_frames += 1
		elif fv >= SPIKE_FRAME_MS:
			spike_frames += 1
		if fv > P95_LIMIT_MS:
			over_p95_limit += 1
	var n: int = values.size()
	if n == 0:
		return {
			"frames": 0, "sum_ms": 0.0, "avg_ms": 0.0, "p50_ms": 0.0,
			"p95_ms": 0.0, "p99_ms": 0.0, "max_ms": 0.0,
			"long_frames_gt_250ms": 0, "spike_frames_100_to_250ms": 0,
			"frames_over_p95_limit": 0,
		}
	var sorted_values: Array[float] = values.duplicate()
	sorted_values.sort()
	return {
		"frames": n,
		"sum_ms": round_to(sum_ms, 3),
		"avg_ms": round_to(sum_ms / float(n), 3),
		"p50_ms": round_to(nearest_rank_ms(sorted_values, 0.50), 3),
		"p95_ms": round_to(nearest_rank_ms(sorted_values, 0.95), 3),
		"p99_ms": round_to(nearest_rank_ms(sorted_values, 0.99), 3),
		"max_ms": round_to(sorted_values[n - 1], 3),
		"long_frames_gt_250ms": long_frames,
		"spike_frames_100_to_250ms": spike_frames,
		"frames_over_p95_limit": over_p95_limit,
	}


static func one_second_buckets(bucket_counts: Array) -> Dictionary:
	if bucket_counts.is_empty():
		return {"eligible_buckets": 0, "min_fps": 0.0, "min_bucket_index": -1, "zero_buckets": 0}
	var min_fps: float = INF
	var min_index: int = -1
	var zero_buckets: int = 0
	for i in range(bucket_counts.size()):
		var c: int = int(bucket_counts[i])
		if c <= 0:
			zero_buckets += 1
		var fps: float = float(maxi(c, 0))
		if fps < min_fps:
			min_fps = fps
			min_index = i
	return {
		"eligible_buckets": bucket_counts.size(),
		"min_fps": round_to(min_fps, 3),
		"min_bucket_index": min_index,
		"zero_buckets": zero_buckets,
	}


static func memory_verdict(start_bytes: int, preheat_bytes: int, quarter_bytes: Array, end_bytes: int) -> Dictionary:
	var baseline: int = maxi(preheat_bytes, 0)
	var growth: int = end_bytes - baseline
	var pct_limit: int = int(ceil(float(baseline) * MEMORY_GROWTH_PCT))
	var growth_limit: int = maxi(pct_limit, MEMORY_GROWTH_FLOOR)
	var growth_ok: bool = growth <= growth_limit
	var points: Array[int] = [baseline]
	for b in quarter_bytes:
		points.append(int(b))
	var monotonic_rising: bool = false
	var enough_quarters: bool = quarter_bytes.size() >= 4
	if enough_quarters:
		monotonic_rising = true
		for i in range(points.size() - 1):
			if points[i + 1] <= points[i]:
				monotonic_rising = false
				break
	var growth_pct: float = 0.0
	if baseline > 0:
		growth_pct = float(growth) * 100.0 / float(baseline)
	return {
		"start_bytes": start_bytes,
		"preheat_baseline_bytes": baseline,
		"end_bytes": end_bytes,
		"growth_bytes": growth,
		"growth_limit_bytes": growth_limit,
		"growth_pct": round_to(growth_pct, 3),
		"quarter_points_bytes": quarter_bytes.duplicate(),
		"trend_points_bytes": points,
		"quarter_points_valid": enough_quarters,
		"monotonic_rising": monotonic_rising,
		"growth_ok": growth_ok,
		"ok": enough_quarters and growth_ok and not monotonic_rising,
	}


static func verdict(avg_fps: float, p95_ms: float, long_frames: int, script_errors: int, memory: Dictionary) -> Dictionary:
	var avg_value: float = avg_fps if is_finite(avg_fps) else 0.0
	var p95_value: float = p95_ms if is_finite(p95_ms) else INF
	var checks: Dictionary = {
		"avg_fps_ge_30": avg_value >= AVG_FPS_MIN,
		"p95_le_33_3ms": p95_value <= P95_LIMIT_MS,
		"long_frames_zero": long_frames == 0,
		"script_errors_zero": script_errors == 0,
		"memory_ok": bool(memory.get("ok", false)),
	}
	var overall: bool = true
	for k in checks.keys():
		if not bool(checks[k]):
			overall = false
	return {
		"avg_fps": round_to(avg_value, 3),
		"target_avg_fps_60_hit": avg_value >= AVG_FPS_TARGET,
		"p95_ms": round_to(p95_value, 3),
		"long_frames_gt_250ms": long_frames,
		"script_errors": script_errors,
		"checks": checks,
		"ok": overall,
	}
