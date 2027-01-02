extends Node3D
class_name DirectionalAnimationPreview
## QA-only treadmill. Drives the same runtime controller with authored movement
## snapshots; it does not simulate physical jumps, collision or foot locking.
const HEROES: Array[String] = ["Vanguard", "Phantom", "Cipher"]
const STAGES := [
	"Idle", "Forward", "Backward", "Left", "Right",
	"Forward-left", "Forward-right", "Backward-left", "Backward-right",
	"Slow forward", "Stop", "JumpStart / Rising", "Falling", "Landing",
	"Forward", "HitReact / recovery", "Ledge fall", "Landing / Idle",
]
const DURATIONS := [1.0, 2.0, 2.0, 2.0, 2.0, 2.0, 2.0, 2.0, 2.0, 1.5, 1.0, 0.6, 0.5, 0.5, 1.0, 1.2, 0.5, 1.0]

var _hero_index: int = 0
var _stage_index: int = 0
var _elapsed: float = 0.0
var _paused: bool = false
var _actor: CharacterActor
var _movement: CharacterMovementController
var _controller: CharacterAnimationController
var _last_update_usec: int = 0
@onready var _status: Label = $CanvasLayer/Status

func _ready() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--hero="):
			var index := HEROES.find(arg.trim_prefix("--hero=").capitalize())
			if index >= 0:
				_hero_index = index
	_load_hero(_hero_index)

func _load_hero(index: int) -> void:
	if is_instance_valid(_actor):
		_actor.free()
	_actor = null
	_controller = null
	_movement = null
	_hero_index = index
	_stage_index = 0
	_elapsed = 0.0
	_paused = false
	var errors := PackedStringArray()
	match _hero_index:
		0: _actor = VanguardRigBuilder.create_actor(errors)
		1: _actor = PhantomRigBuilder.create_actor(errors)
		2: _actor = CipherRigBuilder.create_actor(errors)
	if _actor == null or not errors.is_empty():
		if _actor != null:
			_actor.free()
		_actor = null
		_status.text = HEROES[_hero_index] + " unavailable: " + "; ".join(errors) + "\n1/2/3 select hero"
		return
	add_child(_actor)
	_movement = _actor.get_node("MovementController") as CharacterMovementController
	_movement.set_physics_process(false)
	_controller = (_actor.get_node("AnimationIntegration") as CharacterAnimationIntegration).get_runtime_controller()
	if _controller == null or not _controller._initialized:
		_status.text = "Animation controller unavailable."
		_controller = null
		return
	_controller.set_process(false)
	print("D7.5 preview ready: " + HEROES[_hero_index])
	_apply_stage(0.0)

func _process(delta: float) -> void:
	advance_preview(delta)

func advance_preview(delta: float) -> void:
	if _controller == null or _paused:
		return
	_elapsed += delta
	if _elapsed >= float(DURATIONS[_stage_index]):
		_select_stage(1)
	_apply_stage(delta)

func _apply_stage(delta: float) -> void:
	var speed := _controller.animation_profile.reference_move_speed
	var direction := Vector2.ZERO
	var vertical := 0.0
	var grounded := true
	match _stage_index:
		1, 14, 15: direction = Vector2(0, 1)
		2: direction = Vector2(0, -1)
		3: direction = Vector2(-1, 0)
		4: direction = Vector2(1, 0)
		5: direction = Vector2(-1, 1).normalized()
		6: direction = Vector2(1, 1).normalized()
		7: direction = Vector2(-1, -1).normalized()
		8: direction = Vector2(1, -1).normalized()
		9: direction = Vector2(0, 0.25)
		11:
			grounded = false
			vertical = 4.0
		12, 16:
			grounded = false
			vertical = -3.0
	_actor.velocity = Vector3(direction.x * speed, vertical, -direction.y * speed)
	_movement.is_grounded = grounded
	var before := Time.get_ticks_usec()
	_controller.update_animation(delta)
	_last_update_usec = Time.get_ticks_usec() - before
	var playback := CharacterAnimationGraph.get_playback(_controller.animation_tree)
	var actual := playback.get_current_node() if playback != null else &"Unavailable"
	var blend: Vector2 = _controller.animation_tree.get(String(CharacterAnimationGraph.MOVE_BLEND_PARAMETER_PATH))
	_status.text = "%s | %s%s\nState: %s | Blend: (%.2f, %.2f)\n1/2/3 hero  Left/Right stage  Space pause  R restart" % [
		HEROES[_hero_index], STAGES[_stage_index], " (paused)" if _paused else "", actual, blend.x, blend.y,
	]

func _select_stage(offset: int) -> void:
	_stage_index = posmod(_stage_index + offset, STAGES.size())
	_elapsed = 0.0
	if _stage_index == 15 and _controller != null:
		_controller.play_hit_react(0.35)

func _unhandled_key_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	var key := event as InputEventKey
	match key.keycode:
		KEY_1: _load_hero(0)
		KEY_2: _load_hero(1)
		KEY_3: _load_hero(2)
		KEY_LEFT, KEY_RIGHT:
			if _controller != null:
				_select_stage(-1 if key.keycode == KEY_LEFT else 1)
				_apply_stage(1.0 / 60.0)
		KEY_SPACE:
			_paused = not _paused
			if _controller != null:
				_apply_stage(0.0)
		KEY_R: _load_hero(_hero_index)

## QA API; the mobile harness disables autonomous processing and drives this
## same production rig/controller explicitly. No authoritative gameplay writes.
func select_hero(index: int) -> bool:
	if index < 0 or index >= HEROES.size():
		return false
	_load_hero(index)
	return is_preview_ready()

func is_preview_ready() -> bool:
	return _controller != null and is_instance_valid(_actor)

func current_hero() -> String:
	return HEROES[_hero_index]

func current_stage() -> int:
	return _stage_index

func current_stage_name() -> String:
	return STAGES[_stage_index]

func last_update_usec() -> int:
	return _last_update_usec

func step_stage(offset: int) -> void:
	if is_preview_ready():
		_select_stage(offset)
		_apply_stage(1.0 / 60.0)

func reset_sequence() -> void:
	_stage_index = 0
	_elapsed = 0.0
	_paused = false
	if is_preview_ready():
		_apply_stage(0.0)

func disable_preview_overlay() -> void:
	$CanvasLayer.hide()
	set_process(false)
	set_process_unhandled_key_input(false)

func set_view_angle(index: int) -> void:
	var camera := $Camera3D as Camera3D
	var angle := deg_to_rad(float(posmod(index, 4)) * 90.0 + 28.0)
	camera.position = Vector3(sin(angle) * 5.3, 0.9, cos(angle) * 5.3)
	camera.look_at(Vector3(0, 0.08, 0))

func advance_current_stage(delta: float) -> void:
	if is_preview_ready():
		_apply_stage(delta)
