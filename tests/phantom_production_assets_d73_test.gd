extends SceneTree
## Owner-only real asset gate. Explicit invocation fails if any source is absent.
var failures: int = 0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var errors := PackedStringArray()
	var actor := PhantomRigBuilder.create_actor(errors)
	_check(actor != null and errors.is_empty(), "real Phantom rig assembled: " + "; ".join(errors))
	if actor == null or not errors.is_empty():
		if actor != null:
			actor.free()
		quit(1)
		return
	var rig := actor.get_node("PhantomVisual") as Node3D
	var player := rig.get_node("AnimationPlayer") as AnimationPlayer
	var tree := rig.get_node("AnimationTree") as AnimationTree
	_check(player.get_animation_list().size() == 25, "22 required and 2 supplied extra source clips plus canonical move alias")
	_check(player.has_animation(&"ability_phase_shift") and not player.has_animation(&"ability_bulwark"), "Phantom has its own ability clip")
	_check(player.has_animation(&"jump_start_alt") and player.has_animation(&"change_direction") and player.get_animation(&"jump_start") != player.get_animation(&"jump_start_alt"), "both jump clips and change direction are registered independently")
	_check(actor.definition.character_id == &"phantom", "actor retains Phantom identity")
	var skeletons := rig.find_children("*", "Skeleton3D", true, false)
	_check(skeletons.size() == 1, "one real Skeleton3D")
	print("PHANTOM_BONES: ", (skeletons[0] as Skeleton3D).get_bone_count())
	print("PHANTOM_MESHES: ", rig.find_children("*", "MeshInstance3D", true, false).size())
	for name: String in player.get_animation_list():
		var clip := player.get_animation(name)
		_check(clip.length > 0.0 and clip.get_track_count() > 0, "non-empty animation " + name)
		print("CLIP ", name, " duration=", clip.length, " tracks=", clip.get_track_count())
		var expected_loop := HeroRigBuilder.LOOPING.has(name) or name == "move"
		_check((clip.loop_mode == Animation.LOOP_LINEAR) == expected_loop, "loop policy " + name)
		var drift_free := true
		for track: int in range(clip.get_track_count()):
			if clip.track_get_type(track) == Animation.TYPE_POSITION_3D and String(clip.track_get_path(track)).ends_with(":mixamorig_Hips"):
				var first: Vector3 = clip.track_get_key_value(track, 0)
				for key: int in range(clip.track_get_key_count(track)):
					var pose: Vector3 = clip.track_get_key_value(track, key)
					if not is_equal_approx(pose.x, first.x) or not is_equal_approx(pose.z, first.z):
						drift_free = false
						break
		_check(drift_free, "no horizontal hips drift " + name)
	root.add_child(actor)
	var movement := actor.get_node("MovementController") as CharacterMovementController
	movement.set_physics_process(false)
	movement.is_grounded = true
	actor.velocity = Vector3.ZERO
	await process_frame
	await process_frame
	var integration := actor.get_node("AnimationIntegration") as CharacterAnimationIntegration
	var controller := integration.get_runtime_controller()
	_check(integration.is_integration_enabled() and tree.active and controller != null, "real actor shared animation controller activated")
	if controller != null:
		var velocity_before := actor.velocity
		var position_before := actor.position
		controller.update_animation(0.016)
		_check(actor.velocity == velocity_before and actor.position == position_before and movement.is_grounded, "presentation does not mutate movement")
		controller.play_hit_react()
		controller.update_animation(0.016)
		_check(controller.get_current_state() == CharacterAnimationGraph.STATE_HIT_REACT, "existing combat reaction routes to real HitReact")
	# Confirm the imported animation actually changes a skeleton pose without
	# displacing the actor. This is headless pose evidence, not visual sign-off.
	tree.active = false
	if controller != null:
		controller.set_process(false)
	var skeleton := rig.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	player.play(&"ability_phase_shift")
	player.seek(0.0, true)
	var initial: Array[Quaternion] = []
	for index: int in range(skeleton.get_bone_count()):
		initial.append(skeleton.get_bone_pose_rotation(index))
	player.seek(player.get_animation(&"ability_phase_shift").length * 0.5, true)
	var changed := false
	for index: int in range(skeleton.get_bone_count()):
		if not initial[index].is_equal_approx(skeleton.get_bone_pose_rotation(index)):
			changed = true
			break
	_check(changed, "Phase Shift animation playback changes actual skeletal pose")
	actor.queue_free()
	await process_frame
	print("RR-004 D7.3 real assets: %d failure(s)" % failures)
	quit(0 if failures == 0 else 1)

func _check(condition: bool, description: String) -> void:
	if condition:
		print("PASS: " + description)
	else:
		failures += 1
		push_error("FAIL: " + description)
