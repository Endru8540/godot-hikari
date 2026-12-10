extends Node3D
# Close-ups of a toon face from the front, from slightly above and from slightly below, to check that the eyes
# and brows show through the bangs (hikari_see_through, stencil 2 written by the hair). Saves /tmp/eyes_*.png.

const VIEWS := [Vector3(0.0, 0.0, -1.0), Vector3(0.0, 0.35, -1.0), Vector3(0.0, -0.3, -1.0), Vector3(0.5, 0.1, -1.0)]

var camera: Camera3D
var frame := 0

func _ready() -> void:
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.4, 0.5, 0.6)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.5, 0.5, 0.55)
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, -20, 0)
	add_child(sun)
	var character: Node3D = load("res://models/avatar_d.glb").instantiate()
	var rig := HikariToonRig.new()
	rig.outlines = true
	character.add_child(rig)
	add_child(character)
	camera = Camera3D.new()
	camera.fov = 30.0
	add_child(camera)

func _process(_delta: float) -> void:
	var view := frame / 10
	if view >= VIEWS.size():
		get_tree().quit()
		return
	var head := _find_head()
	camera.position = head + VIEWS[view].normalized() * 0.75
	camera.look_at(head)
	if frame % 10 == 9:
		var method := str(ProjectSettings.get_setting("rendering/renderer/rendering_method"))
		get_viewport().get_texture().get_image().save_png("/tmp/eyes_%s_%d.png" % [method, view])
	frame += 1

func _find_head() -> Vector3:
	for skeleton in find_children("*", "Skeleton3D", true, false):
		var bone := (skeleton as Skeleton3D).find_bone("J_Bip_C_Head")
		if bone >= 0:
			return (skeleton as Skeleton3D).global_transform * (skeleton as Skeleton3D).get_bone_global_pose(bone).origin + Vector3(0, 0.06, 0)
	return Vector3(0, 1.45, 0)
