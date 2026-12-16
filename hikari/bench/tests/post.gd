extends "res://tests/fx_buffers.gd"
# Hikari post: grade (HikariGrade), vignette, grain; golden hour grade; upscalers (FSR 1 two passes vs single
# pass) at 0.67 scale. Saves /tmp/fx_<TAG>_post_*.png.

var atmosphere: HikariAtmosphere
var grade_node: HikariGrade
var we: WorldEnvironment


func _ready() -> void:
	MODES = ["post_off", "post_on", "post_golden", "up_fsr", "up_fast"]
	FRAMES_PER_MODE = 8
	super()
	we = find_children("*", "WorldEnvironment", false, false)[0]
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
	grade_node = HikariGrade.new()
	add_child(grade_node)
	get_viewport().use_taa = true
	var cam := get_viewport().get_camera_3d()
	cam.position = Vector3(2.5, 1.5, 4.5)
	cam.look_at(Vector3(0, 1.3, 0))


func _set_mode(mode: String) -> void:
	var on := mode != "post_off"
	grade_node.world_environment = we if on else null
	we.environment.adjustment_enabled = on
	ProjectSettings.set_setting("rendering/hikari/post/vignette", 0.15 if on else 0.0)
	ProjectSettings.set_setting("rendering/hikari/post/grain", 0.25 if on else 0.0)
	atmosphere.grade = grade_node if mode == "post_golden" else null
	atmosphere.time_of_day = 17.3 if mode == "post_golden" else 14.0
	if mode != "post_golden":
		grade_node.golden_hour = 0.0
	var vp := get_viewport()
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR if mode.begins_with("up_") else Viewport.SCALING_3D_MODE_BILINEAR
	vp.scaling_3d_scale = 0.67 if mode.begins_with("up_") else 1.0
	ProjectSettings.set_setting("rendering/hikari/post/single_pass_upscale", mode != "up_fsr")
