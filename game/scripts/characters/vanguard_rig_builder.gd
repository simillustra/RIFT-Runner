extends RefCounted
class_name VanguardRigBuilder
## RR-004 D7.2. Explicit, one-time, off-tree assembly of an owner-supplied rig.
## No change to the shared actor if any asset or contract fails. No source mutation.

const ASSET_ROOT := "res://game/assets/characters/vanguard"
const MODEL_FILE := "model/vanguard.fbx"
const PROFILE_PATH := "res://game/resources/animation_profiles/vanguard_production_profile.tres"
const HERO_PATH := "res://game/resources/characters/heroes/vanguard.tres"
const HIP_BONE := HeroRigBuilder.HIP_BONE
const LOOPING := HeroRigBuilder.LOOPING
# Mesh labels in this FBX are swapped; only confirmed accessory materials are safe.
const EQUIPMENT_MATERIALS := ["Bow_MAT", "Arrow_MAT"]

static func create_actor(errors: PackedStringArray, asset_root: String = ASSET_ROOT) -> CharacterActor:
	return HeroRigBuilder.create_actor(errors, asset_root, MODEL_FILE, load(HERO_PATH) as CharacterDefinition, load(PROFILE_PATH) as AnimationProfile, "VanguardVisual", HeroRigBuilder.standard_clip_files("Idle.fbx", "ability_bulwark"), {}, PackedStringArray(EQUIPMENT_MATERIALS))


## Kept for compatibility with D7.2 tests and callers.
static func copy_clip(source: Animation, source_root: Node, source_skeleton: Skeleton3D, rig: Node3D, skeleton: Skeleton3D, name: StringName, errors: PackedStringArray) -> Animation:
	return HeroRigBuilder.copy_clip(source, source_root, source_skeleton, rig, skeleton, name, errors)
