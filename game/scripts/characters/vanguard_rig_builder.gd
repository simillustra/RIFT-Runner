extends RefCounted
class_name VanguardRigBuilder
## RR-004 D7.2. Explicit, one-time, off-tree assembly of an owner-supplied rig.
## No change to the shared actor if any asset or contract fails. No source mutation.

const ASSET_ROOT := "res://game/assets/characters/vanguard"
const MODEL_FILE := "model/vanguard.fbx"
const PROFILE_PATH := "res://game/resources/animation_profiles/vanguard_production_profile.tres"
const HERO_PATH := "res://game/resources/characters/heroes/vanguard.tres"
const ACTOR_PATH := "res://game/scenes/characters/character_actor.tscn"
const HIP_BONE := &"mixamorig_Hips"
const CLIPS := {
	"Idle.fbx": "idle",
	"walk.fbx": "walk",
	"move_forward.fbx": "move_forward",
	"move_backward.fbx": "move_backward",
	"move_left.fbx": "move_left",
	"move_right.fbx": "move_right",
	"sprint.fbx": "sprint",
	"jump_start.fbx": "jump_start",
	"rising.fbx": "rising",
	"falling.fbx": "falling",
	"falling_low.fbx": "falling_low",
	"landing.fbx": "landing",
	"slide.fbx": "slide",
	"dodge.fbx": "dodge",
	"combat_idle.fbx": "combat_idle",
	"attack_light.fbx": "attack_light",
	"attack_heavy.fbx": "attack_heavy",
	"attack_combo.fbx": "attack_combo",
	"ability_bulwark.fbx": "ability_bulwark",
	"hit_react.fbx": "hit_react",
	"stagger.fbx": "stagger",
	"death.fbx": "death",
}
const LOCOMOTION := ["idle", "walk", "move_forward", "move_backward", "move_left", "move_right", "sprint"]
const TRAVERSAL := ["jump_start", "rising", "falling", "falling_low", "landing", "slide", "dodge"]
const LOOPING := ["idle", "walk", "move_forward", "move_backward", "move_left", "move_right", "sprint", "falling", "combat_idle"]


## The caller owns the returned actor. On unavailable/invalid assets a playable
## no-rig actor is returned, with actionable errors; no partial rig is attached.
static func create_actor(errors: PackedStringArray, asset_root: String = ASSET_ROOT) -> CharacterActor:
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
	# Load scripted resources at runtime, after class registration (Godot 4.4.1).
	var hero := load(HERO_PATH) as CharacterDefinition
	var profile := load(PROFILE_PATH) as AnimationProfile
	if hero == null or profile == null or hero.character_id != profile.profile_id:
		errors.append("Vanguard definition or production profile did not load with its expected script type.")
		return actor
	actor.definition = hero
	var model_path := asset_root.path_join(MODEL_FILE)
	if not ResourceLoader.exists(model_path, "PackedScene"):
		errors.append("Vanguard model missing or not imported: " + model_path)
		return actor
	var model_scene := load(model_path) as PackedScene
	if model_scene == null:
		errors.append("Vanguard model could not load: " + model_path)
		return actor
	var rig := model_scene.instantiate() as Node3D
	if rig == null:
		errors.append("Vanguard model must instantiate a Node3D.")
		return actor
	rig.name = "VanguardVisual"
	var skeleton := _one_skeleton(rig)
	if skeleton == null or skeleton.find_bone(HIP_BONE) < 0:
		errors.append("Vanguard must contain one Skeleton3D with the Mixamo hips bone.")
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
	for file_variant: Variant in CLIPS.keys():
		var file_name := String(file_variant)
		var clip_name := String(CLIPS[file_name])
		var category := "combat"
		if LOCOMOTION.has(clip_name):
			category = "locomotion"
		elif TRAVERSAL.has(clip_name):
			category = "traversal"
		var path := asset_root.path_join("animations").path_join(category).path_join(file_name)
		if not _add_source_clip(path, StringName(clip_name), rig, skeleton, library, errors):
			rig.free()
			return actor
	# Canonical move alias keeps existing graph/profile contracts intact.
	if library.add_animation(&"move", library.get_animation(&"move_forward")) != OK:
		errors.append("Could not register canonical move alias.")
		rig.free()
		return actor
	if player.add_animation_library(&"", library) != OK:
		errors.append("Could not attach Vanguard animation library.")
		rig.free()
		return actor
	var rig_errors := AnimationRigValidator.validate_rig(rig, player, skeleton, profile, &"humanoid_vanguard")
	if not rig_errors.is_empty():
		errors.append_array(rig_errors)
		rig.free()
		return actor

	# Model origin is at the feet; actor capsule is centered at its origin.
	var capsule := actor.get_node("CollisionShape3D") as CollisionShape3D
	var shape := capsule.shape as CapsuleShape3D
	rig.position.y = capsule.position.y - shape.height * 0.5
	for mesh: Node in rig.find_children("*", "MeshInstance3D", true, false):
		if "Bow" in String(mesh.name) or "Arrow" in String(mesh.name):
			(mesh as MeshInstance3D).visible = false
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


static func _add_source_clip(path: String, name: StringName, rig: Node3D, skeleton: Skeleton3D, library: AnimationLibrary, errors: PackedStringArray) -> bool:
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
	if not _same_hierarchy(source_skeleton, skeleton) or players.size() != 1:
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
	var clip := copy_clip(source_clip, source_root, source_skeleton, rig, skeleton, name, errors)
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
static func copy_clip(source: Animation, source_root: Node, source_skeleton: Skeleton3D, rig: Node3D, skeleton: Skeleton3D, name: StringName, errors: PackedStringArray) -> Animation:
	if source == null or source_root == null or source_skeleton == null or skeleton == null or source.length <= 0.0 or source.get_track_count() == 0:
		errors.append("Empty or invalid source clip: " + String(name))
		return null
	var clip := source.duplicate(true) as Animation
	clip.resource_name = String(name)
	clip.loop_mode = Animation.LOOP_LINEAR if LOOPING.has(String(name)) else Animation.LOOP_NONE
	var skeleton_path := String(rig.get_path_to(skeleton))
	for index: int in range(clip.get_track_count()):
		var path := clip.track_get_path(index)
		var track_type := clip.track_get_type(index)
		var bone := String(path.get_subname(0)) if path.get_subname_count() == 1 else ""
		var target_bone := skeleton.find_bone(bone)
		var source_node := source_root.get_node_or_null(NodePath(String(path).get_slice(":", 0)))
		if track_type not in [Animation.TYPE_POSITION_3D, Animation.TYPE_ROTATION_3D, Animation.TYPE_SCALE_3D] or source_node != source_skeleton or source_skeleton.find_bone(bone) < 0 or target_bone < 0 or clip.track_get_key_count(index) == 0:
			errors.append("Unresolved or non-pose track in %s: %s" % [String(name), String(path)])
			return null
		clip.track_set_path(index, NodePath(skeleton_path + ":" + bone))
		if bone == String(HIP_BONE) and track_type == Animation.TYPE_POSITION_3D:
			var rest := skeleton.get_bone_rest(target_bone).origin
			for key: int in range(clip.track_get_key_count(index)):
				var value: Vector3 = clip.track_get_key_value(index, key)
				clip.track_set_key_value(index, key, Vector3(rest.x, value.y, rest.z))
	return clip
