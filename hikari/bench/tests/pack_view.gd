extends Node3D
# Quick look at one stylized_trees pack tree (PACK_TREE) in a plain lit scene. Saves /tmp/pack_<tree>.png.
var frames := 0
func _ready() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.45, 0.65, 0.95)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.6, 0.7, 0.9)
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-45, -40, 0)
	sun.shadow_enabled = true
	add_child(sun)
	var t: Node3D = load("res://stylized_trees/trees/%s.tscn" % OS.get_environment("PACK_TREE")).instantiate()
	add_child(t)
	var cam := Camera3D.new()
	add_child(cam)
	cam.position = Vector3(0, 4, 14)
	cam.look_at(Vector3(0, 4, 0))
	print("PACK ready")
func _process(_d: float) -> void:
	frames += 1
	print("PACK frame ", frames, " ", Time.get_ticks_msec())
	if frames == 12:
		get_viewport().get_texture().get_image().save_png("/tmp/pack_%s.png" % OS.get_environment("PACK_TREE"))
		get_tree().quit()
