extends Node3D
# Sky check: clouds and far mountains at a few times of day, looking away from and toward the sun.
# Saves /tmp/sky_<time>_<dir>.png. Run: godot --path hikari/bench res://tests/sky_check.tscn

const ALL_SHOTS := [[10.0, "away"], [10.0, "sun"], [13.0, "up"], [17.4, "sun"], [17.4, "away"], [6.6, "sun"], [21.0, "away"], [18.2, "sun"]]
var SHOTS := ALL_SHOTS.slice(0, int(OS.get_environment("SKY_SHOTS"))) if OS.get_environment("SKY_SHOTS") != "" else ALL_SHOTS
var atmosphere: HikariAtmosphere
var cam: Camera3D
var shot := -1
var frames := 0


func _ready() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = Sky.new()
	var sky_material := ShaderMaterial.new()
	sky_material.shader = load("res://hikari_toon/hikari_sky.gdshader")
	env.sky.sky_material = sky_material
	for pair in OS.get_environment("SKY_PARAMS").split(",", false):
		var kv := pair.split("=")
		sky_material.set_shader_parameter(kv[0], float(kv[1]))
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	if ClassDB.class_has_integer_constant("Environment", "TONE_MAPPER_HIKARI"):
		env.tonemap_mode = ClassDB.class_get_integer_constant("Environment", "TONE_MAPPER_HIKARI")
	env.glow_enabled = true
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	add_child(sun)
	atmosphere = HikariAtmosphere.new()
	atmosphere.sun = sun
	atmosphere.world_environment = we
	atmosphere.haze_distance = 3500.0
	add_child(atmosphere)
	cam = Camera3D.new()
	cam.fov = 70.0
	add_child(cam)
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(400, 400)
	ground.mesh = plane
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.3, 0.5, 0.25)
	ground.material_override = mat
	add_child(ground)
	_next()


func _next() -> void:
	shot += 1
	frames = 0
	if shot >= SHOTS.size():
		get_tree().quit()
		return
	atmosphere.time_of_day = SHOTS[shot][0]
	var sun_dir := atmosphere.sun_direction()
	var flat := Vector3(sun_dir.x, 0.0, sun_dir.z).normalized()
	var look := flat
	match SHOTS[shot][1]:
		"away":
			look = -flat
		"up":
			look = Vector3(flat.z, 0.0, -flat.x)
	look.y = 0.22 if SHOTS[shot][1] != "up" else 0.9
	cam.position = Vector3(0, 2, 0)
	cam.basis = Basis.looking_at(look.normalized(), Vector3.UP if SHOTS[shot][1] != "up" else Vector3.FORWARD)


func _process(_delta: float) -> void:
	frames += 1
	if frames == 24:
		get_viewport().get_texture().get_image().save_png("/tmp/sky_%s_%s.png" % [str(SHOTS[shot][0]), SHOTS[shot][1]])
		_next()
