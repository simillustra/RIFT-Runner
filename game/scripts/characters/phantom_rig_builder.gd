extends RefCounted
class_name PhantomRigBuilder
## RR-004 D7.3 — owner-supplied Phantom pack. All assembly is shared.

const ASSET_ROOT := "res://game/assets/characters/phantom"
const MODEL_FILE := "model/phantom.fbx"
const PROFILE_PATH := "res://game/resources/animation_profiles/phantom_production_profile.tres"
const HERO_PATH := "res://game/resources/characters/heroes/phantom.tres"
const OPTIONAL_FILES := {
	"locomotion/change_direction.fbx": "change_direction",
	"locomotion/jump_start.fbx": "jump_start_alt",
}

static func create_actor(errors: PackedStringArray, asset_root: String = ASSET_ROOT) -> CharacterActor:
	# Canonical jump_start always uses traversal/jump_start.fbx. The distinct
	# locomotion version is retained under its own optional clip name.
	return HeroRigBuilder.create_actor(errors, asset_root, MODEL_FILE, load(HERO_PATH) as CharacterDefinition, load(PROFILE_PATH) as AnimationProfile, "PhantomVisual", HeroRigBuilder.standard_clip_files("idle.fbx", "ability_phase_shift"), OPTIONAL_FILES)
