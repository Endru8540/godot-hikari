class_name HikariRetarget
extends RefCounted
## Bakes humanoid animations from one skeleton onto another at load time (for example the CC0 Quaternius Universal
## Animation Library onto a VRoid avatar), with no reimport of either model.
##
## Each target bone takes the source bone's rotation away from its rest pose, in world space, applied on top of the
## target's own rest pose (and turned around when the two models face opposite ways), so differing bone axes,
## proportions and rest poses do not matter. The hips' motion is scaled by the ratio of hip heights.

## Source bone name -> target bone name, for Godot's humanoid profile names (an importer-retargeted source) to VRoid.
static func vroid_map() -> Dictionary:
	var m := {"Hips": "J_Bip_C_Hips", "Spine": "J_Bip_C_Spine", "Chest": "J_Bip_C_Chest", "UpperChest": "J_Bip_C_UpperChest", "Neck": "J_Bip_C_Neck", "Head": "J_Bip_C_Head"}
	for side in [["Left", "L"], ["Right", "R"]]:
		var s: String = side[0]
		var v: String = side[1]
		for pair in [["Shoulder", "Shoulder"], ["UpperArm", "UpperArm"], ["LowerArm", "LowerArm"], ["Hand", "Hand"], ["UpperLeg", "UpperLeg"], ["LowerLeg", "LowerLeg"], ["Foot", "Foot"], ["Toes", "ToeBase"],
				["ThumbMetacarpal", "Thumb1"], ["ThumbProximal", "Thumb2"], ["ThumbDistal", "Thumb3"]]:
			m[s + pair[0]] = "J_Bip_%s_%s" % [v, pair[1]]
		for finger in [["Index", "Index"], ["Middle", "Middle"], ["Ring", "Ring"], ["Little", "Little"]]:
			for k in 3:
				m[s + finger[0] + ["Proximal", "Intermediate", "Distal"][k]] = "J_Bip_%s_%s%d" % [v, finger[1], k + 1]
	return m


## Bakes p_animation (tracks on p_source's bones) for p_target. p_target_path is the skeleton's path from the
## AnimationPlayer's root node. p_fps: samples per second.
static func bake(p_animation: Animation, p_source: Skeleton3D, p_target: Skeleton3D, p_map: Dictionary, p_target_path: NodePath, p_fps := 30.0) -> Animation:
	var source_count := p_source.get_bone_count()
	# Tracks of the source per bone.
	var rot_track := PackedInt32Array()
	var pos_track := PackedInt32Array()
	rot_track.resize(source_count)
	pos_track.resize(source_count)
	rot_track.fill(-1)
	pos_track.fill(-1)
	for t in p_animation.get_track_count():
		var path := p_animation.track_get_path(t)
		var bone := p_source.find_bone(path.get_concatenated_subnames())
		if bone < 0:
			continue
		match p_animation.track_get_type(t):
			Animation.TYPE_ROTATION_3D:
				rot_track[bone] = t
			Animation.TYPE_POSITION_3D:
				pos_track[bone] = t
	# Rest poses, global, and which way each model faces (its left side crossed with up).
	var source_rest := _global_rests(p_source)
	var target_rest := _global_rests(p_target)
	var facing := _facing(p_source, source_rest, p_map, true).signed_angle_to(_facing(p_target, target_rest, p_map, false), Vector3.UP)
	var turn := Quaternion(Vector3.UP, facing)
	var source_hips := p_source.find_bone("Hips")
	var target_hips := p_target.find_bone(p_map.get("Hips", ""))
	var height_ratio := 1.0
	if source_hips >= 0 and target_hips >= 0:
		height_ratio = target_rest[target_hips].origin.y / maxf(source_rest[source_hips].origin.y, 0.001)

	# Target bones in parent-first order (bone indices already are).
	var mapped := {} # target bone -> source bone
	for source_name: String in p_map:
		var s := p_source.find_bone(source_name)
		var d := p_target.find_bone(p_map[source_name])
		if s >= 0 and d >= 0:
			mapped[d] = s
	var target_bones := mapped.keys()
	target_bones.sort()

	var result := Animation.new()
	result.length = p_animation.length
	result.loop_mode = p_animation.loop_mode
	var out_rot := {}
	for d: int in target_bones:
		var track := result.add_track(Animation.TYPE_ROTATION_3D)
		result.track_set_path(track, NodePath(String(p_target_path) + ":" + p_target.get_bone_name(d)))
		out_rot[d] = track
	var hips_track := -1
	if target_hips >= 0 and source_hips >= 0 and pos_track[source_hips] >= 0:
		hips_track = result.add_track(Animation.TYPE_POSITION_3D)
		result.track_set_path(hips_track, NodePath(String(p_target_path) + ":" + p_target.get_bone_name(target_hips)))

	var steps := maxi(1, ceili(p_animation.length * p_fps))
	var source_global: Array[Transform3D] = []
	source_global.resize(source_count)
	var target_global := {}
	for step in steps + 1:
		var time := minf(step / p_fps, p_animation.length)
		# Source pose, global.
		for b in source_count:
			var rest := p_source.get_bone_rest(b)
			var rot := rest.basis.get_rotation_quaternion()
			var pos := rest.origin
			if rot_track[b] >= 0:
				rot = p_animation.rotation_track_interpolate(rot_track[b], time)
			if pos_track[b] >= 0:
				pos = p_animation.position_track_interpolate(pos_track[b], time)
			var local := Transform3D(Basis(rot), pos)
			var parent := p_source.get_bone_parent(b)
			source_global[b] = source_global[parent] * local if parent >= 0 else local
		# Target: world rotation away from rest, applied on the target's rest; locals from the solved parents.
		target_global.clear()
		for d: int in target_bones:
			var s: int = mapped[d]
			var delta := source_global[s].basis.get_rotation_quaternion() * source_rest[s].basis.get_rotation_quaternion().inverse()
			var global_rot := turn * delta * turn.inverse() * target_rest[d].basis.get_rotation_quaternion()
			target_global[d] = global_rot
			var parent_rot := _target_parent_rot(p_target, d, target_global, target_rest)
			result.rotation_track_insert_key(out_rot[d], time, (parent_rot.inverse() * global_rot).normalized())
		if hips_track >= 0:
			var moved := (source_global[source_hips].origin - source_rest[source_hips].origin) * height_ratio
			var parent := p_target.get_bone_parent(target_hips)
			var parent_basis := target_rest[parent].basis if parent >= 0 else Basis()
			result.position_track_insert_key(hips_track, time, p_target.get_bone_rest(target_hips).origin + parent_basis.inverse() * (turn * moved))
	return result


static func _global_rests(p_skeleton: Skeleton3D) -> Array[Transform3D]:
	var list: Array[Transform3D] = []
	list.resize(p_skeleton.get_bone_count())
	for b in p_skeleton.get_bone_count():
		var parent := p_skeleton.get_bone_parent(b)
		list[b] = list[parent] * p_skeleton.get_bone_rest(b) if parent >= 0 else p_skeleton.get_bone_rest(b)
	return list


static func _facing(p_skeleton: Skeleton3D, p_rest: Array[Transform3D], p_map: Dictionary, p_source: bool) -> Vector3:
	var left := p_skeleton.find_bone("LeftUpperLeg" if p_source else p_map.get("LeftUpperLeg", ""))
	var right := p_skeleton.find_bone("RightUpperLeg" if p_source else p_map.get("RightUpperLeg", ""))
	if left < 0 or right < 0:
		return Vector3.FORWARD
	var side := p_rest[left].origin - p_rest[right].origin
	side.y = 0.0
	return side.cross(Vector3.UP).normalized()


# Global rotation of a target bone's parent: solved this frame when the parent is animated, else its rest chain.
static func _target_parent_rot(p_target: Skeleton3D, p_bone: int, p_solved: Dictionary, p_rest: Array[Transform3D]) -> Quaternion:
	var parent := p_target.get_bone_parent(p_bone)
	if parent < 0:
		return Quaternion()
	if p_solved.has(parent):
		return p_solved[parent]
	# An unanimated parent keeps its rest pose relative to its own parent.
	var up := _target_parent_rot(p_target, parent, p_solved, p_rest)
	return up * p_target.get_bone_rest(parent).basis.get_rotation_quaternion()
