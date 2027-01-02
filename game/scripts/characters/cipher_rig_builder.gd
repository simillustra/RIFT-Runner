extends RefCounted
class_name CipherRigBuilder
## RR-004 D7.4 — Cipher reuses the supplied Phantom pose clips via explicit
## same-name rest-relative retargeting. The distinct Overclock clip is native.

const ASSET_ROOT := "res://game/assets/characters/cipher"
const MODEL_FILE := "model/cipher.fbx"
const PROFILE_PATH := "res://game/resources/animation_profiles/cipher_production_profile.tres"
const HERO_PATH := "res://game/resources/characters/heroes/cipher.tres"
const OPTIONAL_FILES := {
	"locomotion/change_direction.fbx": "change_direction",
	"locomotion/jump_start.fbx": "jump_start_alt",
}
const SOURCE_ONLY_BONES := ["mixamorig_LeftEye", "mixamorig_RightEye"]

static func create_actor(errors: PackedStringArray, asset_root: String = ASSET_ROOT) -> CharacterActor:
	# The copied Phantom Phase Shift FBX is deliberately excluded.
	return HeroRigBuilder.create_actor(errors, asset_root, MODEL_FILE, load(HERO_PATH) as CharacterDefinition, load(PROFILE_PATH) as AnimationProfile, "CipherVisual", HeroRigBuilder.standard_clip_files("idle.fbx", "ability_overclock"), OPTIONAL_FILES, PackedStringArray(), PackedStringArray(SOURCE_ONLY_BONES))
