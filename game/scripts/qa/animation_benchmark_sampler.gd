extends RefCounted
class_name AnimationBenchmarkSampler
## RR-004 D7.6: bounded, clock-independent QA measurements.
## The caller supplies monotonic frame intervals (not engine delta).
const MAX_SAMPLES := 120000
const STAGE_COUNT := 18
const SCHEMA_VERSION := 1

var _frames := PackedFloat64Array()
var _animation := PackedFloat64Array()
var _stage_counts := PackedInt32Array()
var _warmup_usec: int = 0
var _target_usec: int = 0
var _warmup_elapsed: int = 0
var _elapsed: int = 0
var _peak_static: int = 0
var _peak_video: int = 0
var _peak_draw_calls: int = 0
var _reason: String = ""
var _started: bool = false
var _finished: bool = false

func begin(warmup_seconds: int = 10, duration_seconds: int = 60) -> bool:
	if warmup_seconds < 0 or warmup_seconds > 60 or duration_seconds < 1 or duration_seconds > 300:
		return false
	_frames.clear()
	_animation.clear()
	_stage_counts.resize(STAGE_COUNT)
	_stage_counts.fill(0)
	_warmup_usec = warmup_seconds * 1000000
	_target_usec = duration_seconds * 1000000
	_warmup_elapsed = 0
	_elapsed = 0
	_peak_static = 0
	_peak_video = 0
	_peak_draw_calls = 0
	_reason = ""
	_started = true
	_finished = false
	return true

func is_running() -> bool:
	return _started and not _finished

func is_warming_up() -> bool:
	return is_running() and _warmup_elapsed < _warmup_usec

func progress_seconds() -> float:
	return float(_elapsed) / 1000000.0

func record_frame(interval_usec: int, animation_usec: int, stage: int, static_bytes: int = 0, video_bytes: int = 0, draw_calls: int = 0) -> void:
	if not is_running():
		return
	if interval_usec <= 0 or animation_usec < 0 or stage < 0 or stage >= STAGE_COUNT:
		cancel("invalid_sample")
		return
	# Exclude the entire warm-up-crossing interval; never attribute a
	# partial frame to the timed sample.
	if _warmup_elapsed < _warmup_usec:
		_warmup_elapsed += interval_usec
		return
	_frames.append(float(interval_usec) / 1000.0)
	_animation.append(float(animation_usec) / 1000.0)
	_stage_counts[stage] += 1
	_elapsed += interval_usec
	_peak_static = maxi(_peak_static, static_bytes)
	_peak_video = maxi(_peak_video, video_bytes)
	_peak_draw_calls = maxi(_peak_draw_calls, draw_calls)
	if _elapsed >= _target_usec:
		_finished = true
	elif _frames.size() >= MAX_SAMPLES:
		cancel("sample_capacity_reached")

func cancel(reason: String) -> void:
	if is_running():
		_reason = reason if not reason.is_empty() else "cancelled"
		_finished = true

func result() -> Dictionary:
	var count := _frames.size()
	var stages_seen := 0
	for stage_count: int in _stage_counts:
		if stage_count > 0:
			stages_seen += 1
	var status := "not_started"
	if _started:
		status = "running" if not _finished else "complete"
		if _finished and (not _reason.is_empty() or stages_seen != STAGE_COUNT):
			status = "incomplete"
	var reason := _reason
	if _finished and reason.is_empty() and stages_seen != STAGE_COUNT:
		reason = "stage_coverage_incomplete"
	var sorted_frames := _frames.duplicate()
	sorted_frames.sort()
	var sorted_animation := _animation.duplicate()
	sorted_animation.sort()
	var slow_33 := 0
	var slow_50 := 0
	for frame_ms: float in _frames:
		if frame_ms > 33.333333:
			slow_33 += 1
		if frame_ms > 50.0:
			slow_50 += 1
	return {
		"schema_version": SCHEMA_VERSION,
		"status": status,
		"reason": reason,
		"warmup_seconds": float(_warmup_usec) / 1000000.0,
		"target_seconds": float(_target_usec) / 1000000.0,
		"measured_seconds": progress_seconds(),
		"sample_count": count,
		"average_fps": float(count) * 1000000.0 / float(_elapsed) if _elapsed > 0 else 0.0,
		"p50_frame_ms": _percentile(sorted_frames, 0.50),
		"p95_frame_ms": _percentile(sorted_frames, 0.95),
		"p99_frame_ms": _percentile(sorted_frames, 0.99),
		"max_frame_ms": _percentile(sorted_frames, 1.0),
		"frames_over_33_33_ms": slow_33,
		"frames_over_50_ms": slow_50,
		"p95_animation_update_ms": _percentile(sorted_animation, 0.95),
		"max_animation_update_ms": _percentile(sorted_animation, 1.0),
		"peak_engine_static_bytes": _peak_static,
		"peak_video_bytes": _peak_video if _peak_video > 0 else null,
		"peak_draw_calls": _peak_draw_calls if _peak_draw_calls > 0 else null,
		"stages_seen": stages_seen,
		"stage_counts": Array(_stage_counts),
	}

static func _percentile(sorted: PackedFloat64Array, fraction: float) -> float:
	if sorted.is_empty():
		return 0.0
	return sorted[clampi(ceili(float(sorted.size()) * fraction) - 1, 0, sorted.size() - 1)]
