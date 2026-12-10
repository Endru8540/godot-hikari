extends Node3D
# Close-up of one character under the sun, for the Hikari character shadow. Characters are on render layer 2.
# Saves /tmp/char_shadow_<tag>.png after 40 frames. Usage: godot --path . res://tests/char_shadow.tscn -- <tag>

var frame := 0
var tag := "x"

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		tag = args[0]
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.45, 0.55, 0.7)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.35, 0.35, 0.4)
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-35, 140, 0)
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_max_distance = 60.0
	add_child(sun)
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(40, 40)
	ground.mesh = plane
	add_child(ground)
	var character: Node3D = load("res://models/avatar_d.glb").instantiate()
	character.rotation.y = PI
	character.add_child(HikariToonRig.new())
	add_child(character)
	_set_layer(character)
	var box := MeshInstance3D.new()
	box.mesh = BoxMesh.new()
	box.position = Vector3(1.6, 0.5, -0.5)
	add_child(box)
	var cam := Camera3D.new()
	cam.position = Vector3(0.6, 1.3, 2.4)
	cam.fov = 45
	add_child(cam)
	cam.look_at(Vector3(0, 0.9, 0))

func _set_layer(node: Node) -> void:
	if node is VisualInstance3D:
		(node as VisualInstance3D).layers |= 2
	for child in node.get_children():
		_set_layer(child)

func _process(_delta: float) -> void:
	frame += 1
	if frame == 40:
		get_viewport().get_texture().get_image().save_png("/tmp/char_shadow_%s.png" % tag)
		get_tree().quit()
