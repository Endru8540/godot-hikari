extends Node3D
# Isolates toon shading problems: the same shaders on a skinned character and on a plain sphere.

func _ready() -> void:
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.4, 0.5, 0.6)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.4, 0.4, 0.4)
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -35, 0)
	add_child(sun)
	var shaders := ["hikari_toon", "simple"]
	for i in shaders.size():
		var mat := ShaderMaterial.new()
		if shaders[i] == "simple":
			mat.shader = Shader.new()
			mat.shader.code = "shader_type spatial;\nvoid fragment(){ALBEDO=vec3(0.8);}\nvoid light(){DIFFUSE_LIGHT += LIGHT_COLOR*ATTENUATION*max(dot(NORMAL,LIGHT),0.0)/PI;}"
		else:
			mat.shader = load("res://hikari_toon/%s.gdshader" % shaders[i])
		var character: Node3D = load("res://models/avatar_d.glb").instantiate()
		character.position = Vector3(i * 1.0 - 1.5, 0, 0)
		_override(character, mat)
		add_child(character)
		var sphere := MeshInstance3D.new()
		sphere.mesh = SphereMesh.new()
		sphere.mesh.radius = 0.3
		sphere.mesh.height = 0.6
		sphere.position = Vector3(i * 1.0 + 0.5, 1.0, 0)
		sphere.material_override = mat
		add_child(sphere)
	var cam := Camera3D.new()
	cam.position = Vector3(0, 1.0, 3.5)
	add_child(cam)
	for f in 10:
		await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png("/tmp/iso_%s.png" % RenderingServer.get_current_rendering_method())
	get_tree().quit()

func _override(node: Node, mat: Material) -> void:
	if node is MeshInstance3D:
		node.material_override = mat
	for c in node.get_children():
		_override(c, mat)
