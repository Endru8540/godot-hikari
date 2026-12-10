extends SceneTree
# Tonemapper comparison: rows of emissive swatches of six hues at brightness 0.1 .. 4.0 (linear), and a lit sphere.
# Usage: godot --path . --script tonemap_test.gd -- <out.png> <filmic|agx|hikari>

var frames := 0
var out_path := "/tmp/tonemap.png"

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_path = args[0]
	var mode := args[1] if args.size() > 1 else "hikari"
	var root := Node3D.new()
	get_root().add_child(root)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.2, 0.2, 0.2)
	env.environment.tonemap_mode = {"filmic": Environment.TONE_MAPPER_FILMIC, "agx": Environment.TONE_MAPPER_AGX, "hikari": ClassDB.class_get_integer_constant("Environment", "TONE_MAPPER_HIKARI")}[mode]
	root.add_child(env)
	var hues := [Color(1, 0.25, 0.2), Color(1, 0.75, 0.2), Color(0.35, 0.9, 0.3), Color(0.2, 0.6, 1), Color(0.75, 0.35, 1), Color(0.95, 0.8, 0.75)]
	var levels := [0.1, 0.25, 0.5, 0.75, 1.0, 1.5, 2.0, 3.0, 4.0]
	for h in hues.size():
		for l in levels.size():
			var q := MeshInstance3D.new()
			var quad := QuadMesh.new()
			quad.size = Vector2(0.95, 0.95)
			q.mesh = quad
			var m := StandardMaterial3D.new()
			m.albedo_color = Color.BLACK
			m.emission_enabled = true
			m.emission = hues[h]
			m.emission_energy_multiplier = levels[l]
			q.material_override = m
			q.position = Vector3(l - 4.0, 2.5 - h, 0)
			root.add_child(q)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 6.5
	cam.position = Vector3(0, 0, 5)
	root.add_child(cam)

func _process(_delta: float) -> bool:
	frames += 1
	if frames == 10:
		get_root().get_texture().get_image().save_png(out_path)
		return true
	return false
