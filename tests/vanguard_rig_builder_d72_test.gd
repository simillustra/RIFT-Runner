extends SceneTree
## CI-safe synthetic checks. No real FBX assets are required or committed.
var failures: int = 0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var errors := PackedStringArray()
	var actor := VanguardRigBuilder.create_actor(errors, "res://tests/no_vanguard_assets")
	_check(actor != null and not errors.is_empty(), "missing source pack returns actionable diagnostic")
	if actor == null:
		quit(1)
		return
	_check(actor.definition != null and actor.definition.character_id == &"vanguard", "fallback preserves Vanguard definition")
	root.add_child(actor)
	_check(not (actor.get_node("AnimationIntegration") as CharacterAnimationIntegration).is_integration_enabled(), "no-rig actor remains playable without partial integration")
	actor.queue_free()
	await process_frame

	_verify_mesh_filter()

	var source_root := Node3D.new()
	var source_skeleton := Skeleton3D.new()
	source_skeleton.name = "SourceSkeleton"
	source_skeleton.add_bone("mixamorig_Hips")
	source_root.add_child(source_skeleton)
	var target_root := Node3D.new()
	var target_skeleton := Skeleton3D.new()
	target_skeleton.name = "TargetSkeleton"
	target_skeleton.add_bone("mixamorig_Hips")
	target_skeleton.set_bone_rest(0, Transform3D(Basis.IDENTITY, Vector3(0.1, 1.0, 0.2)))
	target_root.add_child(target_skeleton)
	var original := Animation.new()
	original.length = 1.0
	var track := original.add_track(Animation.TYPE_POSITION_3D)
	original.track_set_path(track, NodePath("SourceSkeleton:mixamorig_Hips"))
	original.position_track_insert_key(track, 0.0, Vector3(1.0, 1.0, 2.0))
	original.position_track_insert_key(track, 1.0, Vector3(5.0, 1.5, 8.0))
	errors = PackedStringArray()
	var clip := VanguardRigBuilder.copy_clip(original, source_root, source_skeleton, target_root, target_skeleton, &"sprint", errors)
	_check(clip != null and errors.is_empty(), "skeletal clip copies successfully")
	if clip != null:
		_check(clip.track_get_path(0) == NodePath("TargetSkeleton:mixamorig_Hips"), "copied track is remapped to intended skeleton")
		_check(clip.loop_mode == Animation.LOOP_LINEAR, "sprint configured to loop")
		_check((clip.track_get_key_value(0, 1) as Vector3).is_equal_approx(Vector3(0.1, 1.5, 0.2)), "horizontal displacement removed; vertical pose retained")
		_check(original.track_get_path(0) == NodePath("SourceSkeleton:mixamorig_Hips") and (original.track_get_key_value(0, 1) as Vector3).is_equal_approx(Vector3(5.0, 1.5, 8.0)), "source animation remains immutable")
	var one_shot := VanguardRigBuilder.copy_clip(original, source_root, source_skeleton, target_root, target_skeleton, &"attack_heavy", errors)
	_check(one_shot != null and one_shot.loop_mode == Animation.LOOP_NONE, "attack remains one-shot")
	original.track_set_path(track, NodePath("SourceSkeleton:Nonexistent"))
	_check(VanguardRigBuilder.copy_clip(original, source_root, source_skeleton, target_root, target_skeleton, &"idle", errors) == null, "missing bone rejected")
	original.track_set_path(track, NodePath("SourceSkeleton:mixamorig_Hips"))
	var method_track := original.add_track(Animation.TYPE_METHOD)
	original.track_set_path(method_track, NodePath("."))
	original.track_insert_key(method_track, 0.0, {"method": "unsafe", "args": []})
	_check(VanguardRigBuilder.copy_clip(original, source_root, source_skeleton, target_root, target_skeleton, &"idle", errors) == null, "non-pose callback tracks rejected")
	source_root.free()
	target_root.free()

	var profile := load("res://game/resources/animation_profiles/vanguard_production_profile.tres") as AnimationProfile
	_check(profile != null, "production profile loads as AnimationProfile")
	if profile == null:
		quit(1)
		return
	var graph := CharacterAnimationGraph.create_state_machine(profile)
	_check(graph != null, "production graph created")
	if graph == null:
		quit(1)
		return
	var blend := graph.get_node(CharacterAnimationGraph.STATE_MOVE) as AnimationNodeBlendSpace2D
	var expected := [&"idle", &"move_forward", &"move_backward", &"move_left", &"move_right"]
	for i: int in range(expected.size()):
		_check((blend.get_blend_point_node(i) as AnimationNodeAnimation).animation == expected[i], "production blend point resolves " + String(expected[i]))
	var fallback := load("res://game/resources/animation_profiles/vanguard_profile.tres") as AnimationProfile
	_check(fallback.get_directional_clip(&"move_left") == &"move", "old hero profiles retain move fallback")
	print("RR-004 D7.2 synthetic: %d failure(s)" % failures)
	quit(0 if failures == 0 else 1)

func _check(condition: bool, description: String) -> void:
	if condition:
		print("PASS: " + description)
	else:
		failures += 1
		push_error("FAIL: " + description)


func _verify_mesh_filter() -> void:
	var rig := Node3D.new()
	# Reproduce the supplied FBX's misleading labels independently of importer.
	var body := _mesh_fixture(rig, "Erika_Archer_Arrow_Mesh", ["Akai_MAT1"])
	var bow := _mesh_fixture(rig, "Erika_Archer_Body_Mesh", ["Bow_MAT"])
	var arrow := _mesh_fixture(rig, "Erika_Archer_Eyes_Mesh", ["Arrow_MAT"])
	var eyes := _mesh_fixture(rig, "Erika_Archer_Bow_Mesh", ["EyeSpec_MAT1"])
	var mixed := _mesh_fixture(rig, "Mixed", ["Bow_MAT", "Body_MAT1"])
	var unknown := _mesh_fixture(rig, "Unclassified_Arrow", [""])
	var unmatched := _mesh_fixture(rig, "Similar", ["Bow_MAT_extra"])
	HeroRigBuilder.hide_equipment_meshes(rig, PackedStringArray(VanguardRigBuilder.EQUIPMENT_MATERIALS))
	_check(body.visible and eyes.visible, "mislabelled body and eye meshes remain visible")
	_check(not bow.visible and not arrow.visible, "actual bow and arrow materials are hidden")
	_check(mixed.visible, "mixed equipment and body mesh is preserved")
	_check(unknown.visible and unmatched.visible, "unknown and similar material names are preserved")
	rig.free()

func _mesh_fixture(parent: Node3D, label: String, materials: Array[String]) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.name = label
	var mesh := ArrayMesh.new()
	for material_name: String in materials:
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3.ZERO, Vector3.RIGHT, Vector3.UP])
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var material := StandardMaterial3D.new()
		material.resource_name = material_name
		mesh.surface_set_material(mesh.get_surface_count() - 1, material)
	instance.mesh = mesh
	parent.add_child(instance)
	return instance
