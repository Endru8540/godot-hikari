extends Node3D
# Retargeted animation check: the VRoid avatar (humanoid copy) playing Quaternius UAL clips. Saves /tmp/fx_<TAG>_anim_<clip>.png.
const CLIPS := ["Idle", "Walk", "Jog_Fwd", "Sprint", "Jump_Start"]
var player: AnimationPlayer
var index := -1
var frame := 0
var character: Node3D

func _ready() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.6, 0.7, 0.85)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.6, 0.6, 0.65)
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, 30, 0)
	add_child(sun)
	var g := MeshInstance3D.new()
	g.mesh = PlaneMesh.new()
	(g.mesh as PlaneMesh).size = Vector2(10, 10)
	add_child(g)
	character = BenchCharacter.make()
	add_child(character)
	player = character.get_meta("animation_player")
	var sk: Skeleton3D = character.get_meta("skeleton")
	print("ANIM skeleton ", sk.name, " bones ", sk.get_bone_count(), " head ", sk.find_bone("Head"), " clips ", player.get_animation_list().size())
	var a := player.get_animation("ual/Jog_Fwd")
	print("ANIM track0 ", a.track_get_path(0), " tracks ", a.get_track_count(), " length ", a.length)
	var cam := Camera3D.new()
	cam.position = Vector3(1.6, 1.0, 1.9)
	add_child(cam)
	cam.look_at(Vector3(0, 0.85, 0))

func _process(_d: float) -> void:
	frame += 1
	if index < 0 or frame > 20:
		if index >= 0:
			get_viewport().get_texture().get_image().save_png("/tmp/fx_%s_anim_%s.png" % [OS.get_environment("TAG"), CLIPS[index]])
		index += 1
		frame = 0
		if index >= CLIPS.size():
			get_tree().quit()
			return
		player.play("ual/" + CLIPS[index])
		player.seek(0.35, true)
		player.pause()
