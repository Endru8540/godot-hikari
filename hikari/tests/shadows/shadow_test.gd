extends SceneTree
# Directional shadow cascade cache test: a field of boxes under a sun with 4 cascades, seen by a camera that moves
# by frame number (deterministic). Saves frames 80..83 as <prefix>_<frame>.png and prints draw calls per frame.
# Usage: godot --path . --script shadow_test.gd -- <prefix> [orbit|static]
# Compare a run with rendering/hikari/shadows/directional_cascade_update_interval = 1 (override.cfg) to one with 4:
# only far shadows may differ slightly (a kept cascade has a 15% larger area), none may go missing.

var frames := 0
var prefix := "/tmp/shadow"
var orbit := true
var cam: Camera3D

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		prefix = args[0]
	if args.size() > 1:
		orbit = args[1] == "orbit"
	var root := Node3D.new()
	get_root().add_child(root)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.5, 0.6, 0.7)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.25, 0.25, 0.25)
	root.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, -30, 0)
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_max_distance = 120.0
	root.add_child(sun)
	var floor_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(300, 300)
	floor_mesh.mesh = plane
	root.add_child(floor_mesh)
	var box := BoxMesh.new()
	box.size = Vector3(1, 3, 1)
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	for i in 1500:
		var mi := MeshInstance3D.new()
		mi.mesh = box
		var p := Vector2(rng.randf_range(-110, 110), rng.randf_range(-110, 110))
		mi.position = Vector3(p.x, 1.5, p.y)
		mi.rotation.y = rng.randf() * TAU
		root.add_child(mi)
	cam = Camera3D.new()
	cam.far = 400.0
	root.add_child(cam)
	_place_camera()

func _place_camera() -> void:
	var t := frames * 0.02 if orbit else 0.0
	cam.position = Vector3(cos(t) * 6.0 + t * 2.0, 3.0, sin(t) * 6.0)
	cam.rotation = Vector3(-0.15, -t * 1.5, 0.0)

func _process(_delta: float) -> bool:
	frames += 1
	_place_camera()
	if frames >= 80:
		var vp := get_root().get_viewport_rid()
		print("SHADOW_DRAWS frame ", frames, " ", RenderingServer.viewport_get_render_info(vp, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_SHADOW, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME))
		get_root().get_texture().get_image().save_png("%s_%d.png" % [prefix, frames])
	return frames >= 83
