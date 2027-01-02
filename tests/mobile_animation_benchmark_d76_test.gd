extends SceneTree
## Pure deterministic samples; no device FPS claims and no sleeps.
var failures := 0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var sampler := AnimationBenchmarkSampler.new()
	_check(sampler.result()["status"] == "not_started", "initial status is not started")
	_check(not sampler.begin(-1, 60) and not sampler.begin(10, 301), "invalid measurement window rejected")
	_check(sampler.begin(1, 1) and sampler.is_warming_up(), "valid warmup and sample window")
	sampler.record_frame(600000, 999999, 0, 999999, 999999, 999999)
	sampler.record_frame(500000, 999999, 0, 999999, 999999, 999999)
	_check(not sampler.is_warming_up() and sampler.progress_seconds() == 0.0, "warmup including crossing frame excluded")
	# 18 stages; 17 x 50ms + 1 x 150ms = 1s, 18 FPS, p95/p99=150ms.
	for stage: int in range(18):
		sampler.record_frame(150000 if stage == 17 else 50000, 2000 if stage == 17 else 1000, stage, 1024 + stage, 0, 0)
	var report := sampler.result()
	_check(not sampler.is_running() and report["status"] == "complete", "full window and coverage complete")
	_check(report["sample_count"] == 18 and report["measured_seconds"] == 1.0, "measured sample duration and count exact")
	_check(is_equal_approx(report["average_fps"], 18.0), "FPS uses frame count / monotonic elapsed")
	_check(report["p50_frame_ms"] == 50.0 and report["p95_frame_ms"] == 150.0 and report["p99_frame_ms"] == 150.0 and report["max_frame_ms"] == 150.0, "nearest-rank frame percentiles correct")
	_check(report["frames_over_33_33_ms"] == 18 and report["frames_over_50_ms"] == 1, "hitch thresholds count strict exceedances")
	_check(report["p95_animation_update_ms"] == 2.0 and report["max_animation_update_ms"] == 2.0, "animation CPU sample measured separately")
	_check(report["peak_engine_static_bytes"] == 1041, "peak memory excludes warmup")
	_check(report["peak_video_bytes"] == null and report["peak_draw_calls"] == null, "unsupported video/draw values null not false measurements")
	_check(report["stages_seen"] == 18 and report["stage_counts"].size() == 18 and report["stage_counts"][17] == 1, "all transition stages measured")
	sampler.record_frame(1000000, 1, 0)
	_check(sampler.result()["sample_count"] == 18, "post-completion sample ignored")
	_check(sampler.begin(0, 1) and not sampler.is_warming_up(), "fresh zero-warmup run")
	sampler.record_frame(1000000, 100, 0, 100, 200, 30)
	report = sampler.result()
	_check(report["status"] == "incomplete" and report["reason"] == "stage_coverage_incomplete", "missing sequence stages cannot pass")
	_check(report["peak_video_bytes"] == 200 and report["peak_draw_calls"] == 30, "available GPU metrics recorded")
	_check(sampler.begin(0, 1), "restart after incomplete run")
	sampler.record_frame(10000, 100, 0)
	sampler.cancel("application_interrupted")
	report = sampler.result()
	_check(report["status"] == "incomplete" and report["reason"] == "application_interrupted", "lifecycle interruption invalidates run")
	_check(sampler.begin(0, 1), "restart after interruption")
	sampler.record_frame(0, 0, 0)
	_check(sampler.result()["reason"] == "invalid_sample", "nonpositive interval rejected")
	_check(sampler.begin(0, 1), "restart after bad metric")
	sampler.record_frame(1000, 0, 18)
	_check(sampler.result()["reason"] == "invalid_sample", "invalid stage rejected")
	_check(sampler.begin(0, 1), "restart clears stale report")
	_check(sampler.result()["sample_count"] == 0 and sampler.result()["stages_seen"] == 0, "no previous sample or stage leaks")
	var scene := load("res://game/scenes/qa/mobile_animation_qa.tscn") as PackedScene
	_check(scene != null, "mobile QA scene resource loads")
	if scene != null:
		var qa := scene.instantiate() as MobileAnimationQa
		_check(qa != null, "mobile QA scene typed root")
		if qa != null:
			root.add_child(qa)
			var has_pack := ResourceLoader.exists(VanguardRigBuilder.ASSET_ROOT.path_join(VanguardRigBuilder.MODEL_FILE), "PackedScene")
			_check(qa.preview != null and qa.preview.is_preview_ready() == has_pack, "QA scene handles available or absent owner pack")
			_check(qa.controls.get_node("Start") is Button and qa.controls.get_node("Soak") is Button and qa.controls.get_node("Cancel") is Button, "touch controls exist")
			_check((qa.controls.get_node("Start") as Button).disabled == not has_pack, "missing assets block false benchmark; valid assets enable Start")
			# Exercise real JSON serialization and disk write in an explicitly incomplete
			# headless test. Delete only this newly created report after reading.
			qa.sampler.begin(0, 1)
			qa.sampler.record_frame(10000, 100, 0)
			qa._cancel("automated_test")
			var path := qa._last_report_path
			_check(not path.is_empty() and FileAccess.file_exists(path), "QA report written to user storage")
			if FileAccess.file_exists(path):
				var saved: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
				_check(saved is Dictionary and saved.get("status") == "incomplete" and saved.get("headless") == true and saved.get("device_acceptance") == "not_reviewed", "saved report cannot claim device acceptance")
				DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
			qa.free()
	_check(ProjectSettings.get_setting("application/run/main_scene") == "res://game/scenes/bootstrap.tscn", "normal gameplay boot unchanged")
	print("RR-004 D7.6 sampler/QA source-only: %d failure(s)" % failures)
	quit(0 if failures == 0 else 1)

func _check(condition: bool, description: String) -> void:
	if condition:
		print("PASS: " + description)
	else:
		failures += 1
		push_error("FAIL: " + description)
