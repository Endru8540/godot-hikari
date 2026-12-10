extends SceneTree
# Renders a scene lit only by positional lights and saves a screenshot.
# Usage: godot --path . --script lights_test.gd -- <out.png> <light_count> <layout>
#   layout "spread": a large floor under many lights (more than 8 lights per object).
#   layout "few":    small objects, each reached by at most a few lights (Mobile and Hikari must match).

var frames := 0
var out_path := "user://lights.png"

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_path = args[0]
	var light_count := int(args[1]) if args.size() > 1 else 64
	var layout := args[2] if args.size() > 2 else "spread"

	var root_3d := Node3D.new()
	root.add_child(root_3d)

	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0, 0, 0)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(1, 1, 1) * float(OS.get_environment("HK_AMBIENT") if OS.get_environment("HK_AMBIENT") != "" else "0.02")
	root_3d.add_child(env)

	var camera := Camera3D.new()
	camera.position = Vector3(0, 14, 18)
	camera.rotation_degrees = Vector3(-38, 0, 0)
	camera.far = 200.0
	root_3d.add_child(camera)

	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.8, 0.8, 0.8)
	mat.roughness = 0.6

	if layout == "spread":
		var floor_mesh := MeshInstance3D.new()
		var plane := PlaneMesh.new()
		plane.size = Vector2(40, 40)
		plane.subdivide_width = 40
		plane.subdivide_depth = 40
		floor_mesh.mesh = plane
		floor_mesh.material_override = mat
		root_3d.add_child(floor_mesh)
	else:
		for x in range(-6, 7):
			for z in range(-6, 7):
				var m := MeshInstance3D.new()
				var box := BoxMesh.new()
				box.size = Vector3(1.2, 0.3, 1.2)
				m.mesh = box
				m.material_override = mat
				m.position = Vector3(x * 2.5, 0, z * 2.5)
				root_3d.add_child(m)

	var rng := RandomNumberGenerator.new()
	rng.seed = 12345
	for i in light_count:
		var is_spot := (i % 3) == 2
		var light: Light3D = SpotLight3D.new() if is_spot else OmniLight3D.new()
		light.light_color = Color.from_hsv(rng.randf(), 0.7, 1.0)
		light.light_energy = 2.0
		var p := Vector3(rng.randf_range(-16, 16), rng.randf_range(0.6, 2.0), rng.randf_range(-16, 16))
		if layout == "few":
			# Snap lights above box centers with a short range so each box sees at most a few lights.
			p = Vector3(round(p.x / 2.5) * 2.5, 1.0, round(p.z / 2.5) * 2.5)
		light.position = p
		if is_spot:
			(light as SpotLight3D).spot_range = 4.0 if layout == "few" else 7.0
			(light as SpotLight3D).spot_angle = rng.randf_range(20, 70)
			light.rotation_degrees = Vector3(-90 + rng.randf_range(-30, 30), rng.randf_range(0, 360), 0)
		else:
			(light as OmniLight3D).omni_range = 1.6 if layout == "few" else rng.randf_range(2.5, 6.0)
		root_3d.add_child(light)

	process_frame.connect(_on_frame)

func _on_frame() -> void:
	frames += 1
	if frames == int(OS.get_environment("HK_FRAMES") if OS.get_environment("HK_FRAMES") != "" else "8"):
		var img := root.get_texture().get_image()
		img.save_png(out_path)
		print("HIKARI_TEST saved ", out_path, " method=", RenderingServer.get_current_rendering_method())
		quit()
