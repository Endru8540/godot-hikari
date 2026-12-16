class_name BenchCharacter
extends RefCounted
## The VRoid avatar ready for gameplay: Hikari toon shading and animations from the CC0 Quaternius Universal
## Animation Library (models/anim), baked onto the avatar's own skeleton at load (HikariRetarget), in an
## AnimationPlayer as the "ual" library: Idle, Walk, Jog_Fwd, Sprint, Jump_Start, Jump, Jump_Land, Roll.

const AVATAR := "res://models/avatar_d.glb"
const ANIMATIONS := "res://models/anim/ual_standard.glb"
const CLIPS := ["Idle", "Walk", "Jog_Fwd", "Sprint", "Jump_Start", "Jump", "Jump_Land", "Roll"]

static var _library: AnimationLibrary


static func make() -> Node3D:
	var character: Node3D = (load(AVATAR) as PackedScene).instantiate()
	var skeleton := _find_skeleton(character)
	character.add_child(HikariToonRig.new())
	if _library == null:
		_library = _bake(skeleton, character.get_path_to(skeleton))
	var player := AnimationPlayer.new()
	player.name = "AnimationPlayer"
	character.add_child(player)
	player.root_node = NodePath("..")
	player.add_animation_library("ual", _library)
	character.set_meta("animation_player", player)
	character.set_meta("skeleton", skeleton)
	return character


static func _bake(p_target: Skeleton3D, p_path: NodePath) -> AnimationLibrary:
	var begin := Time.get_ticks_msec()
	var source: Node = (load(ANIMATIONS) as PackedScene).instantiate()
	var source_player: AnimationPlayer = source.find_child("AnimationPlayer", true, false)
	var source_skeleton := _find_skeleton(source)
	var map := HikariRetarget.vroid_map()
	var library := AnimationLibrary.new()
	for clip: String in CLIPS:
		if source_player.has_animation(clip):
			library.add_animation(clip, HikariRetarget.bake(source_player.get_animation(clip), source_skeleton, p_target, map, p_path))
	source.free()
	print("BenchCharacter: %d clips baked in %d ms" % [library.get_animation_list().size(), Time.get_ticks_msec() - begin])
	return library


static func _find_skeleton(p_node: Node) -> Skeleton3D:
	if p_node is Skeleton3D:
		return p_node
	for child in p_node.get_children():
		var found := _find_skeleton(child)
		if found:
			return found
	return null
