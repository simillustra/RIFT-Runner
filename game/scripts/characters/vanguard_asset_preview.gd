extends Node3D
## RR-004 D7.2 local visual inspection. This QA-only scene is not the game boot path.
var _actor: CharacterActor
var _player: AnimationPlayer
var _clips := PackedStringArray()
var _selected: int = 0
@onready var _status: Label = $CanvasLayer/Status

func _ready() -> void:
	var errors := PackedStringArray()
	_actor = VanguardRigBuilder.create_actor(errors)
	if _actor == null or not errors.is_empty():
		if _actor != null:
			_actor.free()
		_actor = null
		_status.text = "Vanguard pack unavailable: " + "; ".join(errors)
		return
	# Preview direct clip poses rather than competing with the gameplay tree.
	var integration := _actor.get_node("AnimationIntegration") as CharacterAnimationIntegration
	integration.animation_player_path = NodePath("MissingPreviewPlayer")
	integration.animation_tree_path = NodePath("MissingPreviewTree")
	add_child(_actor)
	(_actor.get_node("MovementController") as CharacterMovementController).set_physics_process(false)
	_player = _actor.get_node("VanguardVisual/AnimationPlayer") as AnimationPlayer
	_clips = _player.get_animation_list()
	_select(0)

func _unhandled_key_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo or _player == null:
		return
	var key_event := event as InputEventKey
	match key_event.keycode:
		KEY_RIGHT:
			_select(1)
		KEY_LEFT:
			_select(-1)
		KEY_R:
			_select(0)

func _select(direction: int) -> void:
	if _clips.is_empty():
		return
	_selected = posmod(_selected + direction, _clips.size())
	var clip := _clips[_selected]
	_player.stop()
	_player.play(clip)
	_status.text = "%s · %.2fs · %d/%d\n← / → Previous / next clip     R Replay" % [
		clip, _player.get_animation(clip).length, _selected + 1, _clips.size()
	]
