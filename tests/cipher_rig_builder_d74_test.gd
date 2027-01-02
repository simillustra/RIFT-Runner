extends SceneTree
## CI-safe manifest and shared factory regression; no owner assets required.
var failures: int = 0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var errors := PackedStringArray()
	var actor := CipherRigBuilder.create_actor(errors, "res://tests/no_cipher_assets")
	_check(actor != null and not errors.is_empty(), "missing pack returns fallback with diagnostic")
	if actor == null:
		quit(1)
		return
	_check(actor.definition != null and actor.definition.character_id == &"cipher", "fallback retains Cipher identity")
	root.add_child(actor)
	_check(not (actor.get_node("AnimationIntegration") as CharacterAnimationIntegration).is_integration_enabled(), "missing pack cannot mount partial rig")
	actor.queue_free()
	await process_frame

	var manifest := HeroRigBuilder.standard_clip_files("idle.fbx", "ability_overclock")
	_check(manifest.size() == 22, "22 required source files")
	_check(manifest["locomotion/idle.fbx"] == "idle", "Cipher idle path retains supplied case")
	_check(manifest["combat/ability_overclock.fbx"] == "ability_overclock", "Cipher ability uses exact Overclock clip")
	_check(manifest["traversal/jump_start.fbx"] == "jump_start" and CipherRigBuilder.OPTIONAL_FILES["locomotion/jump_start.fbx"] == "jump_start_alt", "two jump-start files are disambiguated by path")
	_check(CipherRigBuilder.OPTIONAL_FILES["locomotion/change_direction.fbx"] == "change_direction", "extra direction clip retained as a distinct identifier")
	_check(not manifest.has("combat/ability_phase_shift.fbx") and not CipherRigBuilder.OPTIONAL_FILES.has("combat/ability_phase_shift.fbx"), "foreign Phase Shift excluded")
	var vanguard := HeroRigBuilder.standard_clip_files("Idle.fbx", "ability_bulwark")
	_check(vanguard.size() == 22 and vanguard.has("locomotion/Idle.fbx") and vanguard.has("combat/ability_bulwark.fbx"), "Vanguard manifest preserves original paths and ability")
	var available := PackedStringArray()
	for clip: Variant in manifest.values():
		available.append(String(clip))
	available.append("move")
	var profile := load(CipherRigBuilder.PROFILE_PATH) as AnimationProfile
	_check(profile != null, "production profile loads as AnimationProfile")
	if profile == null:
		quit(1)
		return
	_check(profile.validate(available).is_empty(), "Cipher production profile maps the required library")
	_check(profile.profile_id == &"cipher" and profile.rig_profile_id == &"humanoid_cipher", "Cipher profile preserves distinct identity")
	var graph := CharacterAnimationGraph.create_state_machine(profile)
	_check(graph != null, "production graph created")
	if graph == null:
		quit(1)
		return
	var blend := graph.get_node(CharacterAnimationGraph.STATE_MOVE) as AnimationNodeBlendSpace2D
	var expected := [&"idle", &"move_forward", &"move_backward", &"move_left", &"move_right"]
	for i: int in range(expected.size()):
		_check((blend.get_blend_point_node(i) as AnimationNodeAnimation).animation == expected[i], "Cipher blend point " + String(expected[i]))
	_check(not HeroRigBuilder.LOOPING.has("ability_overclock") and not HeroRigBuilder.LOOPING.has("jump_start_alt") and not HeroRigBuilder.LOOPING.has("change_direction"), "Cipher special and optional clips remain one-shot")
	_test_retarget()
	print("RR-004 D7.4 synthetic: %d failure(s)" % failures)
	quit(0 if failures == 0 else 1)

func _test_retarget() -> void:
	var source_root := Node3D.new()
	var source := Skeleton3D.new()
	source.name = "SourceSkeleton"
	source_root.add_child(source)
	source.add_bone("mixamorig_Hips")
	source.add_bone("Spine")
	source.set_bone_parent(1, 0)
	source.set_bone_rest(0, Transform3D(Basis.IDENTITY, Vector3(0, 1, 0)))
	source.set_bone_rest(1, Transform3D(Basis.IDENTITY, Vector3(0, 1, 0)))
	source.add_bone("mixamorig_LeftEye")
	source.set_bone_parent(2, 1)
	var target_root := Node3D.new()
	var target := Skeleton3D.new()
	target.name = "TargetSkeleton"
	target_root.add_child(target)
	target.add_bone("mixamorig_Hips")
	target.add_bone("Spine")
	target.set_bone_parent(1, 0)
	target.set_bone_rest(0, Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(0, 2, 0)))
	target.set_bone_rest(1, Transform3D(Basis.IDENTITY, Vector3(0, 2, 0)))
	var allow := PackedStringArray(CipherRigBuilder.SOURCE_ONLY_BONES)
	_check(HeroPoseRetargeter.compatible(source, target, allow), "known source-only eye leaf permitted")
	_check(not HeroPoseRetargeter.compatible(source, target, PackedStringArray()), "unapproved extra bone rejected")
	source.add_bone("Unapproved")
	source.set_bone_parent(3, 0)
	_check(not HeroPoseRetargeter.compatible(source, target, allow), "unknown source-only bone rejected even with eye allowlist")
	source.clear_bones()
	source.add_bone("mixamorig_Hips")
	source.set_bone_rest(0, Transform3D(Basis.IDENTITY, Vector3(0, 1, 0)))
	source.add_bone("Spine")
	source.set_bone_parent(1, 0)
	source.set_bone_rest(1, Transform3D(Basis.IDENTITY, Vector3(0, 1, 0)))
	source.add_bone("mixamorig_LeftEye")
	source.set_bone_parent(2, 1)
	source.add_bone("UnapprovedChild")
	source.set_bone_parent(3, 2)
	_check(not HeroPoseRetargeter.compatible(source, target, allow), "source-only non-leaf and unknown descendant rejected")
	source.clear_bones()
	source.add_bone("mixamorig_Hips")
	source.set_bone_rest(0, Transform3D(Basis.IDENTITY, Vector3(0, 1, 0)))
	source.add_bone("Spine")
	source.set_bone_rest(1, Transform3D(Basis.IDENTITY, Vector3(0, 1, 0)))
	_check(not HeroPoseRetargeter.compatible(source, target, allow), "shared bone hierarchy mismatch rejected")
	source.set_bone_parent(1, 0)
	_check(HeroPoseRetargeter.compatible(source, target, allow), "same-name hierarchy accepted")
	source.add_bone("mixamorig_LeftEye")
	source.set_bone_parent(2, 1)

	var original := Animation.new()
	original.length = 1.0
	var position_track := original.add_track(Animation.TYPE_POSITION_3D)
	original.track_set_path(position_track, NodePath("SourceSkeleton:mixamorig_Hips"))
	original.position_track_insert_key(position_track, 0.0, Vector3(0, 1, 0))
	original.position_track_insert_key(position_track, 1.0, Vector3(3, 1.5, 4))
	var rotation_track := original.add_track(Animation.TYPE_ROTATION_3D)
	original.track_set_path(rotation_track, NodePath("SourceSkeleton:Spine"))
	original.rotation_track_insert_key(rotation_track, 0.0, Quaternion.IDENTITY)
	original.rotation_track_insert_key(rotation_track, 1.0, Quaternion(Vector3.RIGHT, PI * 0.25))
	var eye_track := original.add_track(Animation.TYPE_ROTATION_3D)
	original.track_set_path(eye_track, NodePath("SourceSkeleton:mixamorig_LeftEye"))
	original.rotation_track_insert_key(eye_track, 0.0, Quaternion.IDENTITY)
	var errors := PackedStringArray()
	var clip := HeroRigBuilder.copy_clip(original, source_root, source, target_root, target, &"idle", errors, allow)
	_check(clip != null and errors.is_empty(), "rest-relative pose clip copies successfully")
	if clip != null:
		_check(clip.get_track_count() == 2, "only explicitly missing eye pose track dropped")
		var start: Vector3 = clip.track_get_key_value(0, 0)
		var end: Vector3 = clip.track_get_key_value(0, 1)
		_check(start.is_equal_approx(Vector3(0, 2, 0)) and end.is_equal_approx(Vector3(0, 3, 0)), "target rest translation and proportional vertical delta retained; horizontal root motion locked")
		var q0: Quaternion = clip.track_get_key_value(1, 0)
		var q1: Quaternion = clip.track_get_key_value(1, 1)
		_check(q0.is_equal_approx(Quaternion.IDENTITY), "source rest rotation maps to target local rest rotation")
		var expected := Quaternion(Vector3.BACK, PI * 0.25)
		_check(absf(q1.dot(expected)) > 0.999, "rotation delta transformed into target global-rest frame")
	_check(original.get_track_count() == 3 and (original.track_get_key_value(0, 1) as Vector3).is_equal_approx(Vector3(3, 1.5, 4)), "original source clip remains unchanged")
	errors = PackedStringArray()
	_check(HeroRigBuilder.copy_clip(original, source_root, source, target_root, target, &"idle", errors) == null, "strict existing copy path rejects missing eye track")
	source_root.free()
	target_root.free()

func _check(condition: bool, description: String) -> void:
	if condition:
		print("PASS: " + description)
	else:
		failures += 1
		push_error("FAIL: " + description)
