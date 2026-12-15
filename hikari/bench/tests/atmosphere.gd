extends "res://tests/fx_buffers.gd"
# Hikari atmosphere: the kit sky (hikari_sky.gdshader), height fog with sun scatter and aerial perspective, and sun
# rays, at several times of day. Saves /tmp/fx_<TAG>_atmo_*.png. ATMO_FOG=0 turns the fog off.

var sun: DirectionalLight3D
var env: Environment
var cam: Camera3D
const VIEWS := {
	# sun elevation, sun yaw, camera looks toward the sun
	"atmo_noon": [55.0, 160.0, false],
	"atmo_afternoon": [22.0, 175.0, true],
	"atmo_golden": [8.0, 178.0, true],
	"atmo_sunset": [1.5, 178.0, true],
	"atmo_dusk": [-3.0, 178.0, true],
	"atmo_away": [12.0, 0.0, false],
}


func _ready() -> void:
	MODES = VIEWS.keys()
	FRAMES_PER_MODE = 8
	super()
	sun = find_children("*", "DirectionalLight3D", false, false)[0]
	env = (find_children("*", "WorldEnvironment", false, false)[0] as WorldEnvironment).environment
	cam = get_viewport().get_camera_3d()
	var sky_material := ShaderMaterial.new()
	sky_material.shader = load("res://hikari_toon/hikari_sky.gdshader")
	env.sky.sky_material = sky_material
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.glow_enabled = true
	if ClassDB.class_has_integer_constant("Environment", "TONE_MAPPER_HIKARI"):
		env.tonemap_mode = ClassDB.class_get_integer_constant("Environment", "TONE_MAPPER_HIKARI")
	if OS.get_environment("ATMO_FOG") != "0":
		env.fog_enabled = true
		env.fog_light_color = Color(0.72, 0.8, 0.92)
		env.fog_density = 0.006
		env.fog_sun_scatter = 0.25
		env.fog_aerial_perspective = 0.7
		env.fog_sky_affect = 0.15
		env.fog_height = 0.0
		env.fog_height_density = 0.12
	ProjectSettings.set_setting("rendering/hikari/effects/sun_rays/enabled", true)
	get_viewport().use_taa = true
	for i in 9:
		var post := MeshInstance3D.new()
		post.mesh = BoxMesh.new()
		post.position = Vector3(-4.0 + i, 2.0, -7.0)
		post.scale = Vector3(0.2, 4.0, 0.2)
		add_child(post)
	# Far boxes for aerial perspective.
	for i in 30:
		var b := MeshInstance3D.new()
		b.mesh = BoxMesh.new()
		b.position = Vector3(sin(i * 2.4) * (20.0 + i * 3.0), 2.0, -cos(i * 2.4) * (20.0 + i * 3.0))
		b.scale = Vector3(3, 4, 3)
		add_child(b)


func _set_mode(mode: String) -> void:
	var v: Array = VIEWS[mode]
	sun.rotation_degrees = Vector3(-v[0], v[1], 0)
	cam.position = Vector3(0.3, 1.0, 6.5)
	if v[2]:
		cam.look_at(Vector3(0, 1.8, 0))
	else:
		cam.look_at(Vector3(0, 1.0, 20.0) if v[1] < 90.0 else Vector3(0, 1.4, 0))
