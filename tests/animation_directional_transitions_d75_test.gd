extends SceneTree
## CI uses animated synthetic bones; --real-assets requires all owner packs.
## Both drive the actual AnimationTree at a deterministic fixed timestep.
const HEROES: Array[String] = ["vanguard", "phantom", "cipher"]
const DIRECTIONS: Array[Vector2] = [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]
const DIRECTION_STATES: Array[StringName] = [&"move_forward", &"move_backward", &"move_left", &"move_right"]
const DT := 1.0 / 60.0
var failures := 0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var real := OS.get_cmdline_user_args().has("--real-assets")
	for hero: String in HEROES:
		var profile := load("res://game/resources/animation_profiles/%s_production_profile.tres" % hero) as AnimationProfile
		_check(profile != null, hero + " production profile loads")
		if profile == null:
			continue
		var errors := PackedStringArray()
		var actor: CharacterBody3D
		if real:
			match hero:
				"vanguard": actor = VanguardRigBuilder.create_actor(errors)
				"phantom": actor = PhantomRigBuilder.create_actor(errors)
				"cipher": actor = CipherRigBuilder.create_actor(errors)
		else:
			actor = _fixture(profile)
		_check(actor != null and errors.is_empty(), hero + " actor assembled: " + "; ".join(errors))
		if actor == null or not errors.is_empty():
			if actor != null:
				actor.free()
			continue
		root.add_child(actor)
		var movement := actor.get_node("MovementController") as CharacterMovementController
		movement.set_physics_process(false)
		movement.is_grounded = true
		var controller: CharacterAnimationController
		if real:
			controller = (actor.get_node("AnimationIntegration") as CharacterAnimationIntegration).get_runtime_controller()
		else:
			controller = actor.get_node("AnimationController") as CharacterAnimationController
		_check(controller != null and controller._initialized, hero + " runtime controller initialized")
		if controller == null or not controller._initialized:
			actor.free()
			continue
		controller.set_process(false)
		var skeletons := actor.find_children("*", "Skeleton3D", true, false)
		_check(skeletons.size() == 1, hero + " one animated skeleton")
		if skeletons.size() == 1:
			_exercise(hero, actor, movement, controller, skeletons[0] as Skeleton3D, profile, real)
		actor.free()
		await process_frame
	print("RR-004 D7.5 %s: %d failure(s)" % ["real assets" if real else "animated fixtures", failures])
	quit(0 if failures == 0 else 1)

func _fixture(profile: AnimationProfile) -> CharacterBody3D:
	var actor := CharacterBody3D.new()
	var movement := CharacterMovementController.new()
	movement.name = "MovementController"
	actor.add_child(movement)
	var skeleton := Skeleton3D.new()
	skeleton.name = "Skeleton"
	skeleton.add_bone("PoseProbe")
	actor.add_child(skeleton)
	var player := AnimationPlayer.new()
	player.name = "AnimationPlayer"
	actor.add_child(player)
	var library := AnimationLibrary.new()
	var seen := PackedStringArray()
	for value: Variant in profile.state_clips.values():
		var clip_name := StringName(value)
		if seen.has(String(clip_name)):
			continue
		seen.append(String(clip_name))
		var clip := Animation.new()
		clip.length = 2.0
		clip.loop_mode = Animation.LOOP_LINEAR
		var track := clip.add_track(Animation.TYPE_ROTATION_3D)
		clip.track_set_path(track, NodePath("Skeleton:PoseProbe"))
		var angle := float(seen.size()) * 0.1
		clip.rotation_track_insert_key(track, 0.0, Quaternion(Vector3.UP, angle))
		clip.rotation_track_insert_key(track, 1.0, Quaternion(Vector3.UP, angle + 0.35))
		clip.rotation_track_insert_key(track, 2.0, Quaternion(Vector3.UP, angle))
		library.add_animation(clip_name, clip)
	player.add_animation_library(&"", library)
	var tree := AnimationTree.new()
	tree.name = "AnimationTree"
	tree.anim_player = NodePath("../AnimationPlayer")
	actor.add_child(tree)
	var controller := CharacterAnimationController.new()
	controller.name = "AnimationController"
	controller.movement_controller = movement
	controller.animation_player = player
	controller.animation_tree = tree
	controller.animation_profile = profile
	actor.add_child(controller)
	return actor

func _exercise(hero: String, actor: CharacterBody3D, movement: CharacterMovementController, controller: CharacterAnimationController, skeleton: Skeleton3D, profile: AnimationProfile, real: bool) -> void:
	var tree := controller.animation_tree
	var player := controller.animation_player
	var graph := tree.tree_root as AnimationNodeStateMachine
	var playback := CharacterAnimationGraph.get_playback(tree)
	var blend := graph.get_node(CharacterAnimationGraph.STATE_MOVE) as AnimationNodeBlendSpace2D
	_check(playback != null and blend != null and CharacterAnimationGraph.validate_state_machine(graph).is_empty(), hero + " graph and actual playback resolve")
	if playback == null or blend == null:
		return
	var mapped := PackedStringArray()
	for index: int in range(1, 5):
		var node := blend.get_blend_point_node(index) as AnimationNodeAnimation
		var expected := profile.get_directional_clip(DIRECTION_STATES[index - 1])
		_check(node != null and node.animation == expected and player.has_animation(expected), hero + " correct directional clip " + String(expected))
		if node != null:
			mapped.append(String(node.animation))
	_check(mapped.size() == 4 and not mapped.has("move") and not mapped.has("idle") and mapped[0] != mapped[1] and mapped[0] != mapped[2] and mapped[0] != mapped[3] and mapped[1] != mapped[2] and mapped[1] != mapped[3] and mapped[2] != mapped[3], hero + " four distinct directional clips")
	if real:
		_check(player.get_animation(&"move") != player.get_animation(&"move_forward"), hero + " canonical move alias has independent mixer cache identity")
	var invalid := profile.duplicate() as AnimationProfile
	invalid.state_clips = profile.state_clips.duplicate()
	invalid.state_clips.erase(&"move_right")
	_check(not invalid.validate(player.get_animation_list()).is_empty(), hero + " production profile rejects absent lateral mapping")
	var origin := actor.position
	var speed := profile.reference_move_speed
	_sample(actor, movement, controller, Vector3.ZERO, true, 10)
	_expect(hero, controller, playback, CharacterAnimationGraph.STATE_IDLE, "initial Idle")
	var poses: Array[PackedFloat32Array] = []
	for index: int in range(4):
		# Blend convention is +Y forward, whereas Vector2.UP uses -Y.
		var direction := Vector2(DIRECTIONS[index].x, -DIRECTIONS[index].y)
		var velocity := Vector3(direction.x, 0.0, -direction.y) * speed
		_sample(actor, movement, controller, velocity, true, 24)
		_expect(hero, controller, playback, CharacterAnimationGraph.STATE_MOVE, "direction " + String(DIRECTION_STATES[index]))
		_check(_blend(tree).is_equal_approx(direction), hero + " correct cardinal blend " + str(direction))
		var first := _pose(skeleton)
		_sample(actor, movement, controller, velocity, true, 12)
		var second := _pose(skeleton)
		_check(first != second and _finite_pose(second), hero + " actual skeletal motion and finite pose " + String(DIRECTION_STATES[index]))
		poses.append(first)
	_check(poses[0] != poses[1] and poses[0] != poses[2] and poses[0] != poses[3] and poses[1] != poses[2] and poses[1] != poses[3] and poses[2] != poses[3], hero + " distinct sampled directional poses")
	for x: float in [-1.0, 1.0]:
		for y: float in [-1.0, 1.0]:
			var diagonal := Vector2(x, y)
			_sample(actor, movement, controller, Vector3(x, 0, -y).normalized() * speed, true, 10)
			_check(_blend(tree).is_equal_approx(diagonal * 0.5), hero + " diagonal projected inside blend diamond " + str(diagonal))
	actor.rotation.y = PI / 2.0
	_sample(actor, movement, controller, actor.basis * Vector3(0, 0, -speed), true, 12)
	_check(_blend(tree).is_equal_approx(Vector2(0, 1)), hero + " rotated actor uses facing-local blend")
	actor.rotation.y = 0.0
	_sample(actor, movement, controller, Vector3(0, 0, -speed * 0.25), true, 12)
	_check(_blend(tree).is_equal_approx(Vector2(0, 0.25)), hero + " low speed blends toward idle")
	# Check actual elapsed animation time rather than only Player.speed_scale.
	if not real:
		var before := playback.get_current_play_position()
		_sample(actor, movement, controller, Vector3(0, 0, -speed * 0.25), true, 6)
		var elapsed := fposmod(playback.get_current_play_position() - before, 2.0)
		_check(absf(elapsed - 6.0 * DT * profile.playback_rate_min) < 0.025, hero + " actual tree clock uses bounded locomotion rate")
	if not real:
		var before := playback.get_current_play_position()
		_sample(actor, movement, controller, Vector3(0, 0, -speed * 4.0), true, 6)
		var elapsed := fposmod(playback.get_current_play_position() - before, 2.0)
		_check(absf(elapsed - 6.0 * DT * profile.playback_rate_max) < 0.025, hero + " actual tree clock clamps high-speed playback")
	var between := (profile.idle_enter_speed + profile.idle_exit_speed) * 0.5
	_sample(actor, movement, controller, Vector3(between, 0, 0), true, 1)
	_expect(hero, controller, playback, CharacterAnimationGraph.STATE_MOVE, "hysteresis retains Move")
	_sample(actor, movement, controller, Vector3.ZERO, true, 12)
	_expect(hero, controller, playback, CharacterAnimationGraph.STATE_IDLE, "stop returns Idle")
	_sample(actor, movement, controller, Vector3(between, 0, 0), true, 1)
	_expect(hero, controller, playback, CharacterAnimationGraph.STATE_IDLE, "hysteresis retains Idle")
	_sample(actor, movement, controller, Vector3(0, 5, -speed), false, 1)
	_expect(hero, controller, playback, CharacterAnimationGraph.STATE_JUMP_START, "jump launch")
	_sample(actor, movement, controller, Vector3(0, 3, -speed), false, 12)
	_expect(hero, controller, playback, CharacterAnimationGraph.STATE_RISING, "rising")
	_sample(actor, movement, controller, Vector3(0, -2, -speed), false, 1)
	_expect(hero, controller, playback, CharacterAnimationGraph.STATE_FALLING, "falling")
	_sample(actor, movement, controller, Vector3(0, 0, -speed), true, 1)
	_expect(hero, controller, playback, CharacterAnimationGraph.STATE_LANDING, "landing")
	_sample(actor, movement, controller, Vector3(0, 5, -speed), false, 1)
	_expect(hero, controller, playback, CharacterAnimationGraph.STATE_JUMP_START, "re-jump interrupts landing directly")
	_sample(actor, movement, controller, Vector3(0, -2, -speed), false, 1)
	_expect(hero, controller, playback, CharacterAnimationGraph.STATE_FALLING, "short jump skips rising without stale hold")
	controller.play_hit_react(0.12)
	_sample(actor, movement, controller, Vector3(0, -2, -speed), false, 1)
	_expect(hero, controller, playback, CharacterAnimationGraph.STATE_HIT_REACT, "airborne hit interrupts directly")
	_sample(actor, movement, controller, Vector3(0, -2, -speed), false, 12)
	_expect(hero, controller, playback, CharacterAnimationGraph.STATE_FALLING, "airborne hit recovers directly to falling")
	_sample(actor, movement, controller, Vector3.ZERO, true, 12)
	_expect(hero, controller, playback, CharacterAnimationGraph.STATE_IDLE, "landing recovers to idle")
	_sample(actor, movement, controller, Vector3(0, -1, 0), false, 1)
	_expect(hero, controller, playback, CharacterAnimationGraph.STATE_FALLING, "ledge fall does not invent jump")
	_sample(actor, movement, controller, Vector3.ZERO, true, 12)
	controller.play_hit_react(0.12)
	_sample(actor, movement, controller, Vector3(0, 0, -speed), true, 1)
	_expect(hero, controller, playback, CharacterAnimationGraph.STATE_HIT_REACT, "ground hit interrupts")
	_sample(actor, movement, controller, Vector3(0, 0, -speed), true, 12)
	_expect(hero, controller, playback, CharacterAnimationGraph.STATE_MOVE, "ground hit recovers to moving")
	_check(actor.position.is_equal_approx(origin) and actor.velocity.is_equal_approx(Vector3(0, 0, -speed)) and movement.is_grounded, hero + " pose playback never changes authoritative movement")
	_check(_finite_pose(_pose(skeleton)), hero + " finite skeleton after rapid transitions")
	if real:
		for clip_name: StringName in [&"move_forward", &"move_backward", &"move_left", &"move_right", &"jump_start", &"rising", &"falling", &"landing", &"hit_react"]:
			var clip := player.get_animation(clip_name)
			print("CLIP_TIMING %s %s %.3fs" % [hero, clip_name, clip.length])
		var ability_name := {"vanguard": &"ability_bulwark", "phantom": &"ability_phase_shift", "cipher": &"ability_overclock"}
		var ability_clip := player.get_animation(StringName(ability_name[hero]))
		_check(ability_clip != null and ability_clip.length > 0.0, hero + " signature ability clip duration measured")
		if ability_clip != null:
			print("CLIP_TIMING %s %s %.3fs (source duration, not gameplay timing)" % [hero, ability_name[hero], ability_clip.length])
		_measure_feet(hero, actor, movement, controller, skeleton, speed)

func _sample(actor: CharacterBody3D, movement: CharacterMovementController, controller: CharacterAnimationController, velocity: Vector3, grounded: bool, frames: int) -> void:
	actor.velocity = velocity
	movement.is_grounded = grounded
	for frame: int in range(frames):
		controller.update_animation(DT)

func _expect(hero: String, controller: CharacterAnimationController, playback: AnimationNodeStateMachinePlayback, expected: StringName, description: String) -> void:
	_check(controller.get_current_state() == expected and playback.get_current_node() == expected, "%s %s (requested=%s, actual=%s)" % [hero, description, controller.get_current_state(), playback.get_current_node()])

func _blend(tree: AnimationTree) -> Vector2:
	return tree.get(String(CharacterAnimationGraph.MOVE_BLEND_PARAMETER_PATH))

func _pose(skeleton: Skeleton3D) -> PackedFloat32Array:
	var values := PackedFloat32Array()
	for index: int in range(skeleton.get_bone_count()):
		var rotation := skeleton.get_bone_pose_rotation(index)
		var position := skeleton.get_bone_pose_position(index)
		values.append_array(PackedFloat32Array([rotation.x, rotation.y, rotation.z, rotation.w, position.x, position.y, position.z]))
	return values

func _finite_pose(values: PackedFloat32Array) -> bool:
	for value: float in values:
		if not is_finite(value):
			return false
	return true

func _measure_feet(hero: String, actor: CharacterBody3D, movement: CharacterMovementController, controller: CharacterAnimationController, skeleton: Skeleton3D, speed: float) -> void:
	var left := skeleton.find_bone("mixamorig_LeftFoot")
	var right := skeleton.find_bone("mixamorig_RightFoot")
	_check(left >= 0 and right >= 0, hero + " both foot bones available for diagnostic sampling")
	if left < 0 or right < 0:
		return
	for index: int in range(4):
		var direction := Vector2(DIRECTIONS[index].x, -DIRECTIONS[index].y)
		var velocity := Vector3(direction.x, 0, -direction.y) * speed
		_sample(actor, movement, controller, velocity, true, 12)
		var minimum := INF
		var maximum := -INF
		var usable := true
		for frame: int in range(120):
			_sample(actor, movement, controller, velocity, true, 1)
			for bone: int in [left, right]:
				var foot := skeleton.global_transform * skeleton.get_bone_global_pose(bone).origin
				usable = usable and foot.is_finite()
				minimum = minf(minimum, foot.y)
				maximum = maxf(maximum, foot.y)
		_check(usable, hero + " finite foot positions " + String(DIRECTION_STATES[index]))
		print("FOOT_SAMPLE %s %s world_y_min=%.4f world_y_max=%.4f (not slip/contact acceptance)" % [hero, DIRECTION_STATES[index], minimum, maximum])

func _check(condition: bool, description: String) -> void:
	if condition:
		print("PASS: " + description)
	else:
		failures += 1
		push_error("FAIL: " + description)
