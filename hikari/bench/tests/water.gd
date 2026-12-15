extends Node3D
# Hikari water: the lake ring of the bench seen from several views, with the sun in front (glints) and behind,
# with TAA. Saves /tmp/water_<TAG>_<view>.png. WATER_FRAMES sets frames per view (default 30).

var views := [
	# name, camera position, look target, sun rotation (degrees)
	["front_sun", Vector3(0, 2.2, 8.0), Vector3(0, 0.0, -2.0), Vector3(-13, 180, 0)],
	["back_sun", Vector3(0, 2.2, 8.0), Vector3(0, 0.0, -2.0), Vector3(-40, 20, 0)],
	["close", Vector3(5.2, 1.2, 5.2), Vector3(7.5, -0.6, 2.0), Vector3(-35, 150, 0)],
	["high", Vector3(0, 9.0, 12.0), Vector3(0, -0.5, 0), Vector3(-30, 200, 0)],
	["low", Vector3(1.5, 0.25, 7.0), Vector3(-5.0, -0.1, 4.5), Vector3(-25, 120, 0)],
	["top", Vector3(0.5, 2.6, 7.6), Vector3(0.0, -1.0, 6.0), Vector3(-50, 30, 0)],
	["glitter", Vector3(-7.0, 1.0, 0.5), Vector3(-5.0, -0.2, -6.0), Vector3(-14, 163, 0)],
]

var frame := 0
var view_index := -1
var frames_per_view := 30
var cam: Camera3D
var sun: DirectionalLight3D


func _ready() -> void:
	if OS.get_environment("WATER_FRAMES") != "":
		frames_per_view = OS.get_environment("WATER_FRAMES").to_int()
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = Sky.new()
	env.sky.sky_material = ProceduralSkyMaterial.new()
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.6
	env.glow_enabled = true
	if ClassDB.class_has_integer_constant("Environment", "TONE_MAPPER_HIKARI"):
		env.tonemap_mode = ClassDB.class_get_integer_constant("Environment", "TONE_MAPPER_HIKARI")
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	sun = DirectionalLight3D.new()
	sun.shadow_enabled = true
	add_child(sun)
	cam = Camera3D.new()
	cam.fov = 60
	add_child(cam)
	get_viewport().use_taa = OS.get_environment("NO_TAA") != "1"

	var lake := BenchLake.build(self, Color(0.55, 0.6, 0.5))
	# WATER_PARAMS="uniform=value,...": overrides for tuning.
	var water := lake[1] as HikariWater
	for pair in OS.get_environment("WATER_PARAMS").split(",", false):
		var kv := pair.split("=")
		water.material.set_shader_parameter(kv[0], str_to_var(kv[1]))
	if OS.get_environment("WATER_VIEWS") != "":
		var only := OS.get_environment("WATER_VIEWS").split(",")
		views = views.filter(func(v): return only.has(v[0]))
	# Things to reflect: characters on the island, a few boxes on the far shore and in the water.
	var character: Node3D = (load("res://models/avatar_d.glb") as PackedScene).instantiate()
	character.add_child(HikariToonRig.new())
	character.position = Vector3(0, 0, 3.0)
	add_child(character)
	for i in 8:
		var b := MeshInstance3D.new()
		b.mesh = BoxMesh.new()
		var a := TAU * i / 8.0
		b.position = Vector3(cos(a) * 10.5, 0.6, sin(a) * 10.5)
		b.scale = Vector3(1.2, 1.2 + (i % 3) * 0.8, 1.2)
		var m := StandardMaterial3D.new()
		m.albedo_color = Color.from_hsv(float(i) / 8.0, 0.55, 0.85)
		b.material_override = m
		add_child(b)
	var rock := MeshInstance3D.new()
	rock.mesh = SphereMesh.new()
	rock.position = Vector3(6.8, -0.7, 1.5)
	rock.scale = Vector3(1.4, 1.0, 1.2)
	add_child(rock)


func _process(_delta: float) -> void:
	if frame % frames_per_view == 0:
		if view_index >= 0:
			get_viewport().get_texture().get_image().save_png("/tmp/water_%s_%s.png" % [OS.get_environment("TAG"), views[view_index][0]])
		view_index += 1
		if view_index >= views.size():
			get_tree().quit()
			return
		var v: Array = views[view_index]
		cam.position = v[1]
		cam.look_at(v[2])
		sun.rotation_degrees = v[3]
	frame += 1
