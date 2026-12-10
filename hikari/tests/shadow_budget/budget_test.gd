extends SceneTree
# Positional shadow budget test: 8 shadowed omni and spot lights, each with a box moving under it until frame 60.
# Saves frames 50 (moving) and 75 (settled) as <prefix>_<frame>.png.
# Usage: godot --path . --script budget_test.gd -- <prefix>
# With rendering/hikari/shadows/positional_shadow_updates_per_frame = 2 (override.cfg) frame 75 must match a run
# with 0 (no limit) exactly: deferred shadows catch up. Frame 50 may lag by a frame or two.

var frames := 0
var prefix := "/tmp/budget"
var movers: Array[Node3D] = []

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		prefix = args[0]
	var root := Node3D.new()
	get_root().add_child(root)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.1, 0.1, 0.12)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.05, 0.05, 0.05)
	root.add_child(env)
	var floor_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(40, 20)
	floor_mesh.mesh = plane
	root.add_child(floor_mesh)
	for i in 8:
		var x := (i - 3.5) * 4.0
		var light: Light3D
		if i % 2 == 0:
			light = OmniLight3D.new()
			(light as OmniLight3D).omni_range = 5.0
		else:
			light = SpotLight3D.new()
			(light as SpotLight3D).spot_range = 6.0
			(light as SpotLight3D).spot_angle = 50.0
			light.rotation_degrees = Vector3(-90, 0, 0)
		light.position = Vector3(x, 3.0, 0)
		light.shadow_enabled = true
		light.light_energy = 3.0
		root.add_child(light)
		var box := MeshInstance3D.new()
		box.mesh = BoxMesh.new()
		box.position = Vector3(x, 1.0, 0)
		root.add_child(box)
		movers.push_back(box)
	var cam := Camera3D.new()
	cam.position = Vector3(0, 12, 10)
	cam.rotation_degrees = Vector3(-50, 0, 0)
	root.add_child(cam)

func _process(_delta: float) -> bool:
	frames += 1
	if frames <= 60:
		for i in movers.size():
			movers[i].position.z = sin(frames * 0.15 + i) * 1.5
			movers[i].rotation.y = frames * 0.1
	if frames == 50 or frames == 75:
		get_root().get_texture().get_image().save_png("%s_%d.png" % [prefix, frames])
	return frames >= 75
