extends Node3D
# Renders one toon character from 4 sides (sun fixed) and saves the shots, for checking the shading.

var camera: Camera3D
var frame := 0
var outlines := OS.get_cmdline_user_args().has("--outlines")

func _ready() -> void:
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.4, 0.5, 0.6)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.5, 0.5, 0.55)
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -35, 0)
	add_child(sun)
	var character: Node3D = load("res://models/avatar_d.glb").instantiate()
	var rig := HikariToonRig.new()
	rig.outlines = outlines
	character.add_child(rig)
	add_child(character)
	if OS.get_cmdline_user_args().has("--noprocess"):
		rig.set_process(false)
		rig.set_script(null)
	camera = Camera3D.new()
	add_child(camera)

func _process(_delta: float) -> void:
	var side := frame / 10
	if side >= 4:
		get_tree().quit()
		return
	var angle := side * PI * 0.5
	camera.position = Vector3(sin(angle) * 2.2, 1.3, cos(angle) * 2.2)
	camera.look_at(Vector3(0, 1.0, 0))
	if frame % 10 == 9:
		get_viewport().get_texture().get_image().save_png("/tmp/toon_side_%d_%s.png" % [side, "o" if outlines else "n"])
	frame += 1
