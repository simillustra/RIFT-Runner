extends RefCounted
class_name HeroRigBuilder
## RR-004 D7.3 shared, offline and transactional asset assembly; strict same-rig by default.
## Hero-specific wrappers provide identity, file manifests and preview choices.

const ACTOR_PATH := "res://game/scenes/characters/character_actor.tscn"
const HIP_BONE := &"mixamorig_Hips"
const COMMON_FILES := {
	"locomotion/walk.fbx": "walk",
	"locomotion/move_forward.fbx": "move_forward",
	"locomotion/move_backward.fbx": "move_backward",
	"locomotion/move_left.fbx": "move_left",
	"locomotion/move_right.fbx": "move_right",
	"locomotion/sprint.fbx": "sprint",
	"traversal/jump_start.fbx": "jump_start",
	"traversal/rising.fbx": "rising",
	"traversal/falling.fbx": "falling",
	"traversal/falling_low.fbx": "falling_low",
	"traversal/landing.fbx": "landing",
	"traversal/slide.fbx": "slide",
	"traversal/dodge.fbx": "dodge",
	"combat/combat_idle.fbx": "combat_idle",
	"combat/attack_light.fbx": "attack_light",
	"combat/attack_heavy.fbx": "attack_heavy",
	"combat/attack_combo.fbx": "attack_combo",
	"combat/hit_react.fbx": "hit_react",
	"combat/stagger.fbx": "stagger",
	"combat/death.fbx": "death",
}
const LOOPING := ["idle", "walk", "move_forward", "move_backward", "move_left", "move_right", "sprint", "falling", "combat_idle"]


## Return a detached manifest with the hero-specific idle casing and ability.
static func standard_clip_files(idle_file: String, ability: String) -> Dictionary:
	var files := COMMON_FILES.duplicate()
	files["locomotion/" + idle_file] = "idle"
	files["combat/" + ability + ".fbx"] = ability
	return files


## The caller owns the returned actor. On unavailable/invalid assets a playable
## no-rig actor is returned, with actionable errors; no partial rig is attached.
static func create_actor(errors: PackedStringArray, asset_root: String, model_file: String, hero: CharacterDefinition, profile: AnimationProfile, visual_name: String, required_files: Dictionary, optional_files: Dictionary = {}, hidden_equipment_materials: PackedStringArray = PackedStringArray(), retarget_source_only_bones: PackedStringArray = PackedStringArray()) -> CharacterActor:
	var actor_scene := load(ACTOR_PATH) as PackedScene
	if actor_scene == null:
		errors.append("CharacterActor scene could not load: " + ACTOR_PATH)
		return null
	var instance := actor_scene.instantiate()
	var actor := instance as CharacterActor
	if actor == null:
		if instance != null:
			instance.free()
		errors.append("CharacterActor scene has an invalid root type.")
		return null
	if hero == null or profile == null or hero.character_id != profile.profile_id:
		errors.append("Hero definition/profile failed typed runtime load or have mismatched IDs.")
		return actor
	actor.definition = hero
	var model_path := asset_root.path_join(model_file)
	if not ResourceLoader.exists(model_path, "PackedScene"):
		errors.append("Hero model missing or not imported: " + model_path)
		return actor
	var model_scene := load(model_path) as PackedScene
	if model_scene == null:
		errors.append("Hero model could not load: " + model_path)
		return actor
	var model_instance := model_scene.instantiate()
	var rig := model_instance as Node3D
	if rig == null:
		if model_instance != null:
			model_instance.free()
		errors.append("Hero model must instantiate a Node3D.")
		return actor
	rig.name = visual_name
	var skeleton := _one_skeleton(rig)
	if skeleton == null or skeleton.find_bone(HIP_BONE) < 0:
		errors.append("Hero must contain one Skeleton3D with the Mixamo hips bone.")
		rig.free()
		return actor

	# A dedicated player avoids identically named imported Mixamo animation stacks.
	# Remove source players so that only the dedicated player drives the skeleton.
	for node: Node in rig.find_children("*", "AnimationPlayer", true, false):
		node.free()
	var player := AnimationPlayer.new()
	player.name = "AnimationPlayer"
	player.root_node = NodePath("..")
	rig.add_child(player)
	var library := AnimationLibrary.new()
	for file_variant: Variant in required_files.keys():
		var file_name := String(file_variant)
		var path := asset_root.path_join("animations").path_join(file_name)
		if not _add_source_clip(path, StringName(required_files[file_variant]), rig, skeleton, library, errors, retarget_source_only_bones):
			rig.free()
			return actor
	for file_variant: Variant in optional_files.keys():
		var file_name := String(file_variant)
		var path := asset_root.path_join("animations").path_join(file_name)
		if not FileAccess.file_exists(path) and not ResourceLoader.exists(path, "PackedScene"):
			continue
		if not _add_source_clip(path, StringName(optional_files[file_variant]), rig, skeleton, library, errors, retarget_source_only_bones):
			rig.free()
			return actor
	# Canonical move alias keeps existing graph/profile contracts intact.
	# Godot 4.4.1 caches animation tracks by Resource identity. A shared
	# Resource under two keys causes duplicate mixer-cache diagnostics.
	if not library.has_animation(&"move_forward") or library.add_animation(&"move", library.get_animation(&"move_forward").duplicate() as Animation) != OK:
		errors.append("Could not register canonical move alias.")
		rig.free()
		return actor
	if player.add_animation_library(&"", library) != OK:
		errors.append("Could not attach hero animation library.")
		rig.free()
		return actor
	var rig_errors := AnimationRigValidator.validate_rig(rig, player, skeleton, profile, StringName("humanoid_" + String(hero.character_id)))
	if not rig_errors.is_empty():
		errors.append_array(rig_errors)
		rig.free()
		return actor

	# Model origin is at the feet; actor capsule is centered at its origin.
	var capsule := actor.get_node("CollisionShape3D") as CollisionShape3D
	var shape := capsule.shape as CapsuleShape3D
	rig.position.y = capsule.position.y - shape.height * 0.5
	hide_equipment_meshes(rig, hidden_equipment_materials)
	actor.add_child(rig)
	var tree := AnimationTree.new()
	tree.name = "AnimationTree"
	tree.active = false
	rig.add_child(tree)
	tree.anim_player = tree.get_path_to(player)
	tree.root_node = tree.get_path_to(rig)
	var integration := actor.get_node("AnimationIntegration") as CharacterAnimationIntegration
	integration.animation_profile = profile
	integration.animation_player_path = integration.get_path_to(player)
	integration.animation_tree_path = integration.get_path_to(tree)
	(actor.get_node("VisualPlaceholder") as MeshInstance3D).visible = false
	return actor


static func _one_skeleton(rig: Node) -> Skeleton3D:
	var skeletons := rig.find_children("*", "Skeleton3D", true, false)
	return skeletons[0] as Skeleton3D if skeletons.size() == 1 else null


static func _same_hierarchy(source: Skeleton3D, target: Skeleton3D) -> bool:
	if source == null or source.get_bone_count() != target.get_bone_count():
		return false
	for index: int in range(source.get_bone_count()):
		var target_index := target.find_bone(source.get_bone_name(index))
		if target_index < 0:
			return false
		var parent := source.get_bone_parent(index)
		var target_parent := target.get_bone_parent(target_index)
		if (parent < 0) != (target_parent < 0):
			return false
		if parent >= 0 and source.get_bone_name(parent) != target.get_bone_name(target_parent):
			return false
	return true


static func _add_source_clip(path: String, name: StringName, rig: Node3D, skeleton: Skeleton3D, library: AnimationLibrary, errors: PackedStringArray, retarget_source_only_bones: PackedStringArray) -> bool:
	if not ResourceLoader.exists(path, "PackedScene"):
		errors.append("Missing or unimported animation: " + path)
		return false
	var source_scene := load(path) as PackedScene
	if source_scene == null:
		errors.append("Could not load animation: " + path)
		return false
	var source := source_scene.instantiate()
	var source_skeleton := _one_skeleton(source)
	var players := source.find_children("*", "AnimationPlayer", true, false)
	var compatible := _same_hierarchy(source_skeleton, skeleton) if retarget_source_only_bones.is_empty() else HeroPoseRetargeter.compatible(source_skeleton, skeleton, retarget_source_only_bones)
	if not compatible or players.size() != 1:
		errors.append("Incompatible skeleton hierarchy or ambiguous player: " + path)
		source.free()
		return false
	var source_player := players[0] as AnimationPlayer
	var names := source_player.get_animation_list()
	var candidates := PackedStringArray()
	for clip_name: String in names:
		if clip_name != "RESET":
			candidates.append(clip_name)
	if candidates.size() != 1:
		errors.append("Expected exactly one non-RESET animation: " + path)
		source.free()
		return false
	var source_clip := source_player.get_animation(candidates[0])
	var source_root := source_player.get_node_or_null(source_player.root_node)
	var clip := copy_clip(source_clip, source_root, source_skeleton, rig, skeleton, name, errors, retarget_source_only_bones)
	source.free()
	if clip == null:
		return false
	if library.add_animation(name, clip) != OK:
		errors.append("Cannot register clip: " + String(name))
		return false
	return true


## Copies, validates and remaps only skeletal pose tracks. Horizontal pelvis
## displacement is locked at target rest; the vertical pose and rotations remain.
## Does not modify the imported resource or create gameplay/event tracks.
static func copy_clip(source: Animation, source_root: Node, source_skeleton: Skeleton3D, rig: Node3D, skeleton: Skeleton3D, name: StringName, errors: PackedStringArray, retarget_source_only_bones: PackedStringArray = PackedStringArray()) -> Animation:
	if source == null or source_root == null or source_skeleton == null or skeleton == null or source.length <= 0.0 or source.get_track_count() == 0:
		errors.append("Empty or invalid source clip: " + String(name))
		return null
	var use_retarget := not retarget_source_only_bones.is_empty()
	if use_retarget and not HeroPoseRetargeter.compatible(source_skeleton, skeleton, retarget_source_only_bones):
		errors.append("Retarget hierarchy rejected: " + String(name))
		return null
	var clip := source.duplicate(true) as Animation
	clip.resource_name = String(name)
	clip.loop_mode = Animation.LOOP_LINEAR if LOOPING.has(String(name)) else Animation.LOOP_NONE
	var skeleton_path := String(rig.get_path_to(skeleton))
	for index: int in range(clip.get_track_count() - 1, -1, -1):
		var path := clip.track_get_path(index)
		var track_type := clip.track_get_type(index)
		var bone := String(path.get_subname(0)) if path.get_subname_count() == 1 else ""
		var target_bone := skeleton.find_bone(bone)
		var source_bone := source_skeleton.find_bone(bone)
		var source_node := source_root.get_node_or_null(NodePath(String(path).get_slice(":", 0)))
		if track_type not in [Animation.TYPE_POSITION_3D, Animation.TYPE_ROTATION_3D, Animation.TYPE_SCALE_3D] or source_node != source_skeleton or source_bone < 0 or clip.track_get_key_count(index) == 0:
			errors.append("Unresolved or non-pose track in %s: %s" % [String(name), String(path)])
			return null
		if target_bone < 0:
			if use_retarget and retarget_source_only_bones.has(bone):
				# compatible() already verified this named bone is a source-only leaf.
				clip.remove_track(index)
				continue
			errors.append("Missing target bone in %s: %s" % [String(name), bone])
			return null
		if use_retarget and not HeroPoseRetargeter.retarget_track(clip, index, source_skeleton, source_bone, skeleton, target_bone):
			errors.append("Invalid rest-relative pose in %s: %s" % [String(name), bone])
			return null
		clip.track_set_path(index, NodePath(skeleton_path + ":" + bone))
		if bone == String(HIP_BONE) and track_type == Animation.TYPE_POSITION_3D:
			var rest := skeleton.get_bone_rest(target_bone).origin
			for key: int in range(clip.track_get_key_count(index)):
				var value: Vector3 = clip.track_get_key_value(index, key)
				clip.track_set_key_value(index, key, Vector3(rest.x, value.y, rest.z))
	if clip.get_track_count() == 0:
		errors.append("No target pose tracks remain: " + String(name))
		return null
	return clip


## Imported FBX node labels can be unrelated to their skin geometry. Hide
## only meshes whose EVERY active surface is an explicitly approved equipment
## material. Unknown, empty or mixed body/equipment surfaces stay visible.
static func hide_equipment_meshes(rig: Node3D, equipment_materials: PackedStringArray) -> void:
	if rig == null or equipment_materials.is_empty():
		return
	for node: Node in rig.find_children("*", "MeshInstance3D", true, false):
		var instance := node as MeshInstance3D
		if instance.mesh == null or instance.mesh.get_surface_count() == 0:
			continue
		var equipment_only := true
		for surface: int in range(instance.mesh.get_surface_count()):
			var material := instance.get_active_material(surface)
			if material == null or not equipment_materials.has(material.resource_name):
				equipment_only = false
				break
		if equipment_only:
			instance.visible = false
