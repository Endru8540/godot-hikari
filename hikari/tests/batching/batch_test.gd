extends SceneTree
# Renders a static scene with many copies of a few meshes and materials, mixed with unique objects, a mirrored
# copy and a skinned-like exception, then saves a screenshot and prints the draw call count.
# Usage: godot --path . --rendering-method hikari --script batch_test.gd -- <out.png>
# Hikari must match Mobile pixel for pixel with far fewer draw calls.

var frames := 0
var out_path := "/tmp/batch.png"

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_path = args[0]
	var root := Node3D.new()
	get_root().add_child(root)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.3, 0.35, 0.4)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.3, 0.3, 0.3)
	root.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -35, 0)
	sun.shadow_enabled = true
	root.add_child(sun)
	var omni := OmniLight3D.new()
	omni.position = Vector3(0, 2, 0)
	omni.omni_range = 8.0
	omni.light_color = Color(1, 0.4, 0.2)
	root.add_child(omni)

	var meshes: Array[Mesh] = [BoxMesh.new(), SphereMesh.new(), CylinderMesh.new()]
	var materials: Array[StandardMaterial3D] = []
	for i in 4:
		var m := StandardMaterial3D.new()
		m.albedo_color = Color.from_hsv(i / 4.0, 0.6, 0.9)
		materials.push_back(m)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in 600:
		var mi := MeshInstance3D.new()
		mi.mesh = meshes[i % 3]
		mi.material_override = materials[(i / 3) % 4]
		mi.position = Vector3(rng.randf_range(-12, 12), rng.randf_range(0, 3), rng.randf_range(-20, 2))
		mi.rotation = Vector3(rng.randf() * TAU, rng.randf() * TAU, 0)
		mi.scale = Vector3.ONE * rng.randf_range(0.2, 0.6)
		if i % 50 == 0:
			mi.scale.x = -mi.scale.x # Mirrored: reversed cull mode, must not batch with the others.
		if i % 37 == 0:
			mi.set_instance_shader_parameter(&"unused", 1.0) # Still batchable: instance data is per object.
		root.add_child(mi)
	var floor_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(40, 40)
	floor_mesh.mesh = plane
	root.add_child(floor_mesh)
	var cam := Camera3D.new()
	cam.position = Vector3(0, 4, 8)
	cam.rotation_degrees = Vector3(-20, 0, 0)
	root.add_child(cam)
	RenderingServer.viewport_set_measure_render_time(get_root().get_viewport_rid(), true)

func _process(_delta: float) -> bool:
	frames += 1
	if frames == 40:
		var vp := get_root().get_viewport_rid()
		print("BATCH_DRAW_CALLS visible ", RenderingServer.viewport_get_render_info(vp, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME),
				" shadow ", RenderingServer.viewport_get_render_info(vp, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_SHADOW, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME),
				" objects ", RenderingServer.viewport_get_render_info(vp, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_OBJECTS_IN_FRAME))
		get_root().get_texture().get_image().save_png(out_path)
		return true
	return false
