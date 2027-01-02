extends RefCounted
class_name HeroPoseRetargeter
## RR-004 D7.4. Explicit, limited same-name humanoid rest-relative retargeting.
## All target bones must exist in source with the same hierarchy. Only named
## source-only leaves may be discarded. No inferred skeleton topology.

static func compatible(source: Skeleton3D, target: Skeleton3D, allowed_source_only: PackedStringArray) -> bool:
	if source == null or target == null or target.get_bone_count() == 0:
		return false
	for i: int in range(source.get_bone_count()):
		var name := source.get_bone_name(i)
		var j := target.find_bone(name)
		if j < 0:
			if not allowed_source_only.has(String(name)) or source.get_bone_parent(i) < 0 or not source.get_bone_children(i).is_empty():
				return false
			continue
		var sp := source.get_bone_parent(i)
		var tp := target.get_bone_parent(j)
		if (sp < 0) != (tp < 0):
			return false
		if sp >= 0 and source.get_bone_name(sp) != target.get_bone_name(tp):
			return false
		if not _valid_rest(source.get_bone_rest(i)) or not _valid_rest(target.get_bone_rest(j)):
			return false
	for j: int in range(target.get_bone_count()):
		if source.find_bone(target.get_bone_name(j)) < 0:
			return false
	return true


static func _valid_rest(rest: Transform3D) -> bool:
	return rest.is_finite() and rest.basis.determinant() > 0.000001


## Converts local source pose keys relative to each bone's rest transform.
## A global-rest rotational frame change transfers the local rotation delta.
## Translation deltas are moved between parent rest frames and scaled by
## the target/source bone offset length, keeping target limb proportions.
## Scale is relative to each rest scale; this does not change skeleton rests.
static func retarget_track(clip: Animation, track: int, source: Skeleton3D, source_bone: int, target: Skeleton3D, target_bone: int) -> bool:
	var sr := source.get_bone_rest(source_bone)
	var tr := target.get_bone_rest(target_bone)
	if not _valid_rest(sr) or not _valid_rest(tr):
		return false
	var sg := source.get_bone_global_rest(source_bone).basis.orthonormalized().get_rotation_quaternion()
	var tg := target.get_bone_global_rest(target_bone).basis.orthonormalized().get_rotation_quaternion()
	var alignment := (tg.inverse() * sg).normalized()
	var srq := sr.basis.orthonormalized().get_rotation_quaternion()
	var trq := tr.basis.orthonormalized().get_rotation_quaternion()
	var sp := source.get_bone_parent(source_bone)
	var tp := target.get_bone_parent(target_bone)
	var source_parent := Basis.IDENTITY if sp < 0 else source.get_bone_global_rest(sp).basis.orthonormalized()
	var target_parent := Basis.IDENTITY if tp < 0 else target.get_bone_global_rest(tp).basis.orthonormalized()
	var parent_alignment := target_parent.inverse() * source_parent
	var ratio := tr.origin.length() / sr.origin.length() if sr.origin.length() > 0.00001 and tr.origin.length() > 0.00001 else 1.0
	var source_scale := sr.basis.get_scale()
	var target_scale := tr.basis.get_scale()
	for k: int in range(clip.track_get_key_count(track)):
		match clip.track_get_type(track):
			Animation.TYPE_ROTATION_3D:
				var value: Quaternion = clip.track_get_key_value(track, k)
				if not value.is_finite() or value.length_squared() < 0.000001:
					return false
				var delta := srq.inverse() * value.normalized()
				var result := (trq * alignment * delta * alignment.inverse()).normalized()
				if not result.is_finite():
					return false
				clip.track_set_key_value(track, k, result)
			Animation.TYPE_POSITION_3D:
				var value: Vector3 = clip.track_get_key_value(track, k)
				var result := tr.origin + parent_alignment * (value - sr.origin) * ratio
				if not result.is_finite():
					return false
				clip.track_set_key_value(track, k, result)
			Animation.TYPE_SCALE_3D:
				var value: Vector3 = clip.track_get_key_value(track, k)
				if source_scale.x <= 0.000001 or source_scale.y <= 0.000001 or source_scale.z <= 0.000001:
					return false
				var result := target_scale * (value / source_scale)
				if not result.is_finite():
					return false
				clip.track_set_key_value(track, k, result)
			_:
				return false
	return true
