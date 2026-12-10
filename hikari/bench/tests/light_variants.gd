extends Node3D
# Spheres with different light() shaders, to isolate rendering differences between renderers.

const CODES := [
	"std_scissor_tex",
	"std_opaque_tex",
	"res://tests/vI.gdshader",
]

func _ready() -> void:
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.4, 0.5, 0.6)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.3, 0.3, 0.3)
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -35, 0)
	add_child(sun)
	for i in CODES.size():
		var m := MeshInstance3D.new()
		m.mesh = SphereMesh.new()
		m.position = Vector3((i - 2.5) * 1.2, 0, 0)
		if CODES[i].begins_with("std_"):
			var sm := StandardMaterial3D.new()
			sm.albedo_texture = load("res://models/avatar_d_F00_000_00_EyeExtra_01.png") if ResourceLoader.exists("res://models/avatar_d_F00_000_00_EyeExtra_01.png") else PlaceholderTexture2D.new()
			sm.albedo_texture = _white()
			if CODES[i] == "std_scissor_tex":
				sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
			m.material_override = sm
		elif CODES[i] != "":
			var mat := ShaderMaterial.new()
			if CODES[i].begins_with("res://"):
				mat.shader = load(CODES[i])
				mat.set_shader_parameter("albedo_texture", _white())
			else:
				mat.shader = Shader.new()
				mat.shader.code = CODES[i]
			m.material_override = mat
		add_child(m)
	var cam := Camera3D.new()
	cam.position = Vector3(0, 0, 6)
	add_child(cam)
	await get_tree().process_frame
	var frames := int(OS.get_environment("LV_FRAMES")) if OS.get_environment("LV_FRAMES") != "" else 8
	for i in frames:
		await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png("/tmp/lv_%s.png" % RenderingServer.get_current_rendering_method())
	get_tree().quit()


func _white() -> Texture2D:
	var img := Image.create(4, 4, true, Image.FORMAT_RGBA8)
	img.fill(Color(1, 1, 1, 1))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)
