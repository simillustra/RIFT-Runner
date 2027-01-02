extends SceneTree
## CI-safe manifest and shared factory regression; no owner assets required.
var failures: int = 0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var errors := PackedStringArray()
	var actor := PhantomRigBuilder.create_actor(errors, "res://tests/no_phantom_assets")
	_check(actor != null and not errors.is_empty(), "missing pack returns fallback with diagnostic")
	if actor == null:
		quit(1)
		return
	_check(actor.definition != null and actor.definition.character_id == &"phantom", "fallback retains Phantom identity")
	root.add_child(actor)
	_check(not (actor.get_node("AnimationIntegration") as CharacterAnimationIntegration).is_integration_enabled(), "missing pack cannot mount partial rig")
	actor.queue_free()
	await process_frame

	var manifest := HeroRigBuilder.standard_clip_files("idle.fbx", "ability_phase_shift")
	_check(manifest.size() == 22, "22 required source files")
	_check(manifest["locomotion/idle.fbx"] == "idle", "Phantom idle path retains supplied case")
	_check(manifest["combat/ability_phase_shift.fbx"] == "ability_phase_shift", "Phantom ability uses exact Phase Shift clip")
	_check(manifest["traversal/jump_start.fbx"] == "jump_start" and PhantomRigBuilder.OPTIONAL_FILES["locomotion/jump_start.fbx"] == "jump_start_alt", "two jump-start files are disambiguated by path")
	_check(PhantomRigBuilder.OPTIONAL_FILES["locomotion/change_direction.fbx"] == "change_direction", "extra direction clip retained as a distinct identifier")
	var vanguard := HeroRigBuilder.standard_clip_files("Idle.fbx", "ability_bulwark")
	_check(vanguard.size() == 22 and vanguard.has("locomotion/Idle.fbx") and vanguard.has("combat/ability_bulwark.fbx"), "Vanguard manifest preserves original paths and ability")
	var available := PackedStringArray()
	for clip: Variant in manifest.values():
		available.append(String(clip))
	available.append("move")
	var profile := load(PhantomRigBuilder.PROFILE_PATH) as AnimationProfile
	_check(profile != null, "production profile loads as AnimationProfile")
	if profile == null:
		quit(1)
		return
	_check(profile.validate(available).is_empty(), "Phantom production profile maps the required library")
	_check(profile.profile_id == &"phantom" and profile.rig_profile_id == &"humanoid_phantom", "Phantom profile preserves distinct identity")
	var graph := CharacterAnimationGraph.create_state_machine(profile)
	_check(graph != null, "production graph created")
	if graph == null:
		quit(1)
		return
	var blend := graph.get_node(CharacterAnimationGraph.STATE_MOVE) as AnimationNodeBlendSpace2D
	var expected := [&"idle", &"move_forward", &"move_backward", &"move_left", &"move_right"]
	for i: int in range(expected.size()):
		_check((blend.get_blend_point_node(i) as AnimationNodeAnimation).animation == expected[i], "Phantom blend point " + String(expected[i]))
	_check(not HeroRigBuilder.LOOPING.has("ability_phase_shift") and not HeroRigBuilder.LOOPING.has("jump_start_alt") and not HeroRigBuilder.LOOPING.has("change_direction"), "Phantom special and optional clips remain one-shot")
	print("RR-004 D7.3 synthetic: %d failure(s)" % failures)
	quit(0 if failures == 0 else 1)

func _check(condition: bool, description: String) -> void:
	if condition:
		print("PASS: " + description)
	else:
		failures += 1
		push_error("FAIL: " + description)
