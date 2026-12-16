extends "res://tests/fx_buffers.gd"
# HikariAtmosphere: the kit sky, sun color and haze at several hours, the camera turned toward the sun.
# Saves /tmp/fx_<TAG>_tod_*.png.

var atmosphere: HikariAtmosphere
var cam: Camera3D
const HOURS := {"tod_0700": 7.0, "tod_1200": 12.0, "tod_1600": 16.0, "tod_1800": 18.0, "tod_1830": 18.3, "tod_1900": 19.0}


func _ready() -> void:
	MODES = HOURS.keys()
	FRAMES_PER_MODE = 8
	super()
	var we := find_children("*", "WorldEnvironment", false, false)[0] as WorldEnvironment
	var sky_material := ShaderMaterial.new()
	sky_material.shader = load("res://hikari_toon/hikari_sky.gdshader")
	we.environment.sky.sky_material = sky_material
	we.environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	if ClassDB.class_has_integer_constant("Environment", "TONE_MAPPER_HIKARI"):
		we.environment.tonemap_mode = ClassDB.class_get_integer_constant("Environment", "TONE_MAPPER_HIKARI")
	atmosphere = HikariAtmosphere.new()
	atmosphere.sun = find_children("*", "DirectionalLight3D", false, false)[0]
	atmosphere.world_environment = we
	add_child(atmosphere)
	if OS.get_environment("TOD_HAZE") != "":
		atmosphere.haze = OS.get_environment("TOD_HAZE").to_float()
	if OS.get_environment("TOD_ONLY") != "":
		MODES = Array(OS.get_environment("TOD_ONLY").split(","))
	ProjectSettings.set_setting("rendering/hikari/effects/sun_rays/enabled", true)
	get_viewport().use_taa = true
	cam = get_viewport().get_camera_3d()
	for i in 30:
		var b := MeshInstance3D.new()
		b.mesh = BoxMesh.new()
		b.position = Vector3(sin(i * 2.4) * (15.0 + i * 3.0), 2.0, -cos(i * 2.4) * (15.0 + i * 3.0))
		b.scale = Vector3(2, 4, 2)
		add_child(b)


func _set_mode(mode: String) -> void:
	atmosphere.time_of_day = HOURS[mode]
	var dir := atmosphere.sun_direction()
	var flat := Vector3(dir.x, 0.0, dir.z).normalized()
	cam.position = Vector3(0, 1.6, 0) - flat * 6.0
	cam.look_at(cam.position + flat * 10.0 + Vector3(0, 2.2, 0))
