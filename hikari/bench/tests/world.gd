extends Node3D
# W-1 check: HikariWorld streaming BenchWorld. Waits until the start is loaded, then views from the ground, from a
# hill and from the air, then teleports 12 km (floating origin). Prints timings and node counts; with rendering,
# saves /tmp/fx_<TAG>_world_<view>.png. Run: godot --path hikari/bench res://tests/world.tscn

var VIEWS := [
	["ground", Vector3(40, 0, 40), 1.7, Vector3(0.3, -0.05, 1.0)],
	["hill", Vector3(300, 0, 520), 30.0, Vector3(1.0, -0.15, 0.4)],
	["meadow", Vector3(330, 0, 470), 1.7, Vector3(1.0, -0.12, 0.3)],
	["cliff", Vector3(352, 0, -142), 5.0, Vector3(0.7, -0.02, -0.7)],
	["hillside", Vector3(372, 0, -163), 1.8, Vector3(0.7, -0.3, -0.7)],
	["path", Vector3(-14, 0, 20), 1.8, Vector3(0.62, -0.18, -0.78)],
	["lake", Vector3(-320, 0, 330), 1.7, Vector3(0.0, -0.18, 1.0)],
	["lake_air", Vector3(-320, 0, 250), 60.0, Vector3(0.0, -0.45, 1.0)],
	["edge", Vector3(150, 0, 430), 2.2, Vector3(-0.6, -0.1, -0.8)],
	["air", Vector3(40, 0, -400), 220.0, Vector3(0.2, -0.35, 1.0)],
	["fly", Vector3(40, 0, -900), 120.0, Vector3(0.3, -0.27, 1.0)],
	["far", Vector3(12040, 0, 3040), 1.7, Vector3(-0.4, -0.04, 1.0)],
]
var world: HikariWorld
var source: BenchWorld
var cam: Camera3D
var grass: BenchGrass
var view_index := -1
var wait := 0.0
var settled_frames := 0
var t0 := 0


func _ready() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = Sky.new()
	var sky_material := ShaderMaterial.new()
	sky_material.shader = load("res://hikari_toon/hikari_sky.gdshader")
	env.sky.sky_material = sky_material
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	if ClassDB.class_has_integer_constant("Environment", "TONE_MAPPER_HIKARI"):
		env.tonemap_mode = ClassDB.class_get_integer_constant("Environment", "TONE_MAPPER_HIKARI")
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 120.0
	add_child(sun)
	var atmosphere := HikariAtmosphere.new()
	atmosphere.sun = sun
	atmosphere.world_environment = we
	atmosphere.time_of_day = float(OS.get_environment("WORLD_TOD")) if OS.get_environment("WORLD_TOD") != "" else 10.5
	atmosphere.haze_distance = 3500.0
	add_child(atmosphere)
	print("WORLD sun dir ", atmosphere.sun_direction())
	cam = Camera3D.new()
	cam.far = 5000.0
	add_child(cam)
	source = BenchWorld.new()
	var begin := Time.get_ticks_usec()
	source.build_node(0, Vector2i(0, 0), 64.0).free()
	print("WORLD leaf build ms ", (Time.get_ticks_usec() - begin) / 1000.0)
	begin = Time.get_ticks_usec()
	source.build_node(1, Vector2i(0, 0), 128.0).free()
	print("WORLD level-1 build ms ", (Time.get_ticks_usec() - begin) / 1000.0)
	begin = Time.get_ticks_usec()
	source.build_node(4, Vector2i(0, 0), 1024.0).free()
	print("WORLD level-4 build ms ", (Time.get_ticks_usec() - begin) / 1000.0)
	world = HikariWorld.new()
	world.source = source
	world.focus = cam
	add_child(world)
	var lakes := BenchWater.new()
	lakes.world = world
	lakes.level = BenchWorld.WATER_LEVEL
	add_child(lakes)
	lakes.visible = OS.get_environment("WATER_HIDE") == ""
	for kv in OS.get_environment("WORLD_SET").split(";", false):
		var parts: PackedStringArray = kv.split("=")
		ProjectSettings.set_setting(parts[0], str_to_var(parts[1]))
	if OS.get_environment("WORLD_PT") != "":
		ProjectSettings.set_setting("rendering/hikari/effects/path_tracing/mode", int(OS.get_environment("WORLD_PT")))
		if OS.get_environment("WORLD_PT_DIV") != "":
			ProjectSettings.set_setting("rendering/hikari/effects/path_tracing/resolution_divisor", int(OS.get_environment("WORLD_PT_DIV")))
		print("WORLD path tracing mode ", ProjectSettings.get_setting("rendering/hikari/effects/path_tracing/mode"))
	if OS.get_environment("WATER_DEBUG") != "":
		lakes.material.set_shader_parameter("debug_view", int(OS.get_environment("WATER_DEBUG")))
	grass = BenchGrass.new()
	grass.world = world
	grass.source = source
	grass.focus = cam
	add_child(grass)
	_next_view()


func _next_view() -> void:
	if view_index == -1 and OS.get_environment("WORLD_EXTRA") != "":
		# Extra views: "name:x,z,height,dx,dy,dz;..." (absolute position, height above the ground, look direction).
		for item in OS.get_environment("WORLD_EXTRA").split(";"):
			var parts := item.split(":")
			var f := parts[1].split_floats(",")
			VIEWS.append([parts[0], Vector3(f[0], 0, f[1]), f[2], Vector3(f[3], f[4], f[5])])
	view_index += 1
	var only := OS.get_environment("WORLD_VIEWS")
	while view_index < VIEWS.size() and only != "" and not only.split(",").has(VIEWS[view_index][0]):
		view_index += 1
	if view_index >= VIEWS.size():
		get_tree().quit()
		return
	var v: Array = VIEWS[view_index]
	var a: Vector3 = v[1]
	var abs_pos := Vector3(a.x, source.height_at(a.x, a.z) + float(v[2]), a.z)
	cam.position = world.to_global_position(abs_pos)
	var dir: Vector3 = v[3]
	cam.basis = Basis.looking_at(dir.normalized(), Vector3.UP)
	wait = 0.0
	settled_frames = 0
	t0 = Time.get_ticks_msec()


func _process(delta: float) -> void:
	wait += delta
	if world.is_settled() and wait > 0.5:
		settled_frames += 1
	if settled_frames == 1:
		print("WORLD view %s settled in %.2f s: %s origin %s" % [VIEWS[view_index][0], (Time.get_ticks_msec() - t0) / 1000.0, world.stats, world.origin])
	if settled_frames >= 12:
		if DisplayServer.get_name() != "headless":
			get_viewport().get_texture().get_image().save_png("/tmp/fx_%s_world_%s.png" % [OS.get_environment("TAG"), VIEWS[view_index][0]])
		_next_view()
	elif wait > 120.0:
		print("WORLD view %s TIMEOUT %s" % [VIEWS[view_index][0], world.stats])
		_next_view()
