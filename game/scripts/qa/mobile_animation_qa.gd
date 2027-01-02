extends Node3D
class_name MobileAnimationQa
## Dedicated offline QA scene; never part of gameplay boot unless exported by
## the isolated QA preparation script. Touch controls also work with a mouse.
const BENCHMARK_DURATION := 60
const SOAK_DURATION := 300
const WARMUP_SECONDS := 10
const REPORT_DIR := "user://animation_qa"

@onready var preview: DirectionalAnimationPreview = $Preview
@onready var status: Label = $CanvasLayer/Screen/Status
@onready var controls: HBoxContainer = $CanvasLayer/Screen/Controls
@onready var hero_buttons: HBoxContainer = $CanvasLayer/Screen/Heroes
var sampler := AnimationBenchmarkSampler.new()
var _last_tick: int = 0
var _ui_elapsed: float = 0.0
var _view: int = 0
var _duration: int = BENCHMARK_DURATION
var _last_report: Dictionary = {}
var _last_report_path: String = ""
var _asset_error: bool = false
var _smoke: bool = false

func _ready() -> void:
	preview.disable_preview_overlay()
	_smoke = OS.get_cmdline_user_args().has("--qa-smoke")
	for index: int in range(DirectionalAnimationPreview.HEROES.size()):
		var button := hero_buttons.get_child(index) as Button
		button.pressed.connect(_select_hero.bind(index))
	(controls.get_node("Start") as Button).pressed.connect(_start.bind(BENCHMARK_DURATION))
	(controls.get_node("Soak") as Button).pressed.connect(_start.bind(SOAK_DURATION))
	(controls.get_node("Cancel") as Button).pressed.connect(_cancel.bind("operator_cancelled"))
	(controls.get_node("Previous") as Button).pressed.connect(_step.bind(-1))
	(controls.get_node("Next") as Button).pressed.connect(_step.bind(1))
	(controls.get_node("Orbit") as Button).pressed.connect(_orbit)
	_asset_error = not preview.is_preview_ready()
	_refresh()
	if _smoke:
		call_deferred("_run_smoke")

func _select_hero(index: int) -> void:
	if sampler.is_running():
		return
	_asset_error = not preview.select_hero(index)
	_last_report = {}
	_last_report_path = ""
	_refresh()

func _step(offset: int) -> void:
	if not sampler.is_running():
		preview.step_stage(offset)
		_refresh()

func _orbit() -> void:
	if not sampler.is_running():
		_view += 1
		preview.set_view_angle(_view)
		_refresh()

func _start(duration: int) -> void:
	if sampler.is_running() or not preview.is_preview_ready():
		return
	_duration = duration
	_last_report = {}
	_last_report_path = ""
	preview.reset_sequence()
	_view = 0
	preview.set_view_angle(_view)
	sampler.begin(WARMUP_SECONDS, duration)
	_last_tick = Time.get_ticks_usec()
	_refresh()

func _process(delta: float) -> void:
	if _smoke:
		return
	if not sampler.is_running():
		preview.advance_current_stage(delta)
		return
	var now := Time.get_ticks_usec()
	var interval := now - _last_tick
	_last_tick = now
	# Advance one actual rendered-frame animation step. Metrics use monotonic
	# interval instead of capped engine delta, so stalls remain visible.
	preview.advance_preview(delta)
	if interval > 0:
		sampler.record_frame(interval, preview.last_update_usec(), preview.current_stage(),
			int(Performance.get_monitor(Performance.MEMORY_STATIC)),
			int(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)),
			int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)))
	if not sampler.is_running():
		_finish()
		return
	_ui_elapsed += delta
	if _ui_elapsed >= 0.25:
		_ui_elapsed = 0.0
		_refresh()

func _cancel(reason: String) -> void:
	if sampler.is_running():
		sampler.cancel(reason)
		_finish()

func _notification(what: int) -> void:
	# Background/suspend time isn't an animation benchmark. Persist a marked
	# incomplete report (and require a fresh warm-up) rather than hide it.
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		if is_node_ready() and sampler.is_running():
			_cancel("application_interrupted")

func _finish() -> void:
	_last_report = sampler.result()
	_last_report["hero"] = preview.current_hero()
	_last_report["stage_names"] = DirectionalAnimationPreview.STAGES
	_last_report["build_commit"] = str(ProjectSettings.get_setting("qa/build_commit", "unrecorded"))
	_last_report["asset_manifest_sha256"] = str(ProjectSettings.get_setting("qa/asset_manifest_sha256", "unrecorded"))
	_last_report["godot_version"] = Engine.get_version_info()["string"]
	_last_report["platform"] = OS.get_name()
	_last_report["os_version"] = OS.get_version()
	_last_report["device_model"] = OS.get_model_name()
	_last_report["renderer"] = RenderingServer.get_current_rendering_method()
	_last_report["gpu"] = RenderingServer.get_video_adapter_name()
	_last_report["display_driver"] = DisplayServer.get_name()
	_last_report["viewport"] = str(get_viewport().get_visible_rect().size)
	_last_report["refresh_hz"] = DisplayServer.screen_get_refresh_rate()
	_last_report["visual_acceptance"] = "not_reviewed"
	_last_report["device_acceptance"] = "not_reviewed"
	_last_report["measurement_scope"] = "single_hero_animation_treadmill_not_full_game"
	_last_report["headless"] = DisplayServer.get_name() == "headless"
	_last_report["timestamp_utc"] = Time.get_datetime_string_from_system(true)
	_last_report_path = _save_report(_last_report)
	_refresh()

func _save_report(report: Dictionary) -> String:
	if DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(REPORT_DIR)) != OK:
		push_error("Could not create QA report directory.")
		return ""
	var stamp := Time.get_datetime_string_from_system(true).replace(":", "-")
	var path := "%s/%s-%s-%d.json" % [REPORT_DIR, preview.current_hero().to_lower(), stamp, Time.get_ticks_usec()]
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_error("Could not save QA report: " + path)
		return ""
	file.store_string(JSON.stringify(report, "\t"))
	file.close()
	print("D76_REPORT " + path)
	print("D76_REPORT_JSON " + JSON.stringify(report))
	return path

func _refresh() -> void:
	var running := sampler.is_running()
	for button: Node in hero_buttons.get_children():
		(button as Button).disabled = running
	for button: Node in controls.get_children():
		(button as Button).disabled = running or _asset_error
	(controls.get_node("Cancel") as Button).disabled = not running
	if _asset_error:
		status.text = "Required local hero pack unavailable. Select another hero or import the owner assets."
		return
	var header := "%s · %s" % [preview.current_hero(), preview.current_stage_name()]
	if running:
		var timing := "Warming up (%ds)" % WARMUP_SECONDS if sampler.is_warming_up() else "%.1f / %ds measured" % [sampler.progress_seconds(), _duration]
		status.text = "%s\n%s · %d FPS (live display; final metrics saved)" % [header, timing, Engine.get_frames_per_second()]
	elif not _last_report.is_empty():
		var saved := _last_report_path if not _last_report_path.is_empty() else "SAVE FAILED — see log"
		status.text = "%s · %s\n%.1f FPS · p95 %.2f ms · %d/18 stages\n%s" % [header, _last_report["status"], _last_report["average_fps"], _last_report["p95_frame_ms"], _last_report["stages_seen"], saved]
	else:
		status.text = header + "\nReview poses with Previous / Next / View; start timed run when ready."

func _run_smoke() -> void:
	# Explicit owner-only packaged-resource check, not a performance result.
	var ok := true
	for index: int in range(DirectionalAnimationPreview.HEROES.size()):
		_select_hero(index)
		if not preview.is_preview_ready():
			ok = false
			continue
		for stage: int in range(AnimationBenchmarkSampler.STAGE_COUNT):
			preview.step_stage(1)
		print("D76_PACKAGED_HERO " + preview.current_hero())
	print("D76_PACKAGED_SMOKE " + ("PASS" if ok else "FAIL"))
	get_tree().quit(0 if ok else 1)
