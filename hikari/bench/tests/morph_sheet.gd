extends Node3D
# Renders the face with each blend shape at 1.0 in turn and saves /tmp/morph_<index>.png, to find out which
# shape is which (the sample model's shapes have no names).
var frame := 0
var face: MeshInstance3D
var camera: Camera3D
func _ready() -> void:
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.8, 0.85, 0.9)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.7, 0.7, 0.7)
	add_child(env)
	var character: Node3D = load("res://models/avatar_d.glb").instantiate()
	character.add_child(HikariToonRig.new())
	add_child(character)
	for mi in character.find_children("*", "MeshInstance3D", true, false):
		if (mi as MeshInstance3D).mesh.get_blend_shape_count() > 0:
			face = mi
	camera = Camera3D.new()
	camera.fov = 20.0
	camera.position = Vector3(0, 1.42, -0.75)
	add_child(camera)
	camera.look_at(Vector3(0, 1.40, 0))
func _process(_d: float) -> void:
	var shape := frame / 3
	if shape > face.mesh.get_blend_shape_count():
		get_tree().quit()
		return
	if frame % 3 == 0:
		for b in face.mesh.get_blend_shape_count():
			face.set_blend_shape_value(b, 1.0 if b == shape else 0.0)
	if frame % 3 == 2:
		get_viewport().get_texture().get_image().save_png("/tmp/morph_%d.png" % shape)
	frame += 1
