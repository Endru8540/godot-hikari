extends Node3D
## Tree look check and impostor baker.
##   TREE_MODE=view (default): a lineup of the bench trees in a plain sunny scene; shots in TREE_SHOTS
##     (near, row, back, top) saved as /tmp/tv_<shot>.png.
##   TREE_MODE=bake: renders every tree kind unlit (capture_mode), orthographic, on a transparent background into
##     res://nature/impostor_<kind>.png at the impostor quad's size.

const NatureScript := preload("res://nature/bench_nature.gd")

var nature: RefCounted
var cam: Camera3D
var sun: DirectionalLight3D
var frames := 0
var shots: PackedStringArray
var shot_i := 0
var mode := "view"
var trees := {}


func _ready() -> void:
	mode = OS.get_environment("TREE_MODE") if OS.get_environment("TREE_MODE") != "" else "view"
	nature = NatureScript.new()
	var env := Environment.new()
	if mode == "bake":
		get_viewport().transparent_bg = true
		env.background_mode = Environment.BG_CLEAR_COLOR
		env.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED
		env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
		for key: String in nature.materials:
			var m: ShaderMaterial = nature.materials[key]
			if key.begins_with("leaves_") or key.begins_with("bark"):
				m.set_shader_parameter("capture_mode", true)
	else:
		env.background_mode = Environment.BG_COLOR
		env.background_color = Color(0.36, 0.62, 0.95)
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color(0.62, 0.74, 0.92)
		env.ambient_light_energy = 0.6
		env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
		env.tonemap_exposure = 1.18
		env.glow_enabled = true
		env.glow_intensity = 1.2
		env.glow_bloom = 0.12
		env.glow_hdr_threshold = 0.85
		sun = DirectionalLight3D.new()
		sun.rotation_degrees = Vector3(-40, -35, 0)
		sun.light_color = Color(1.0, 0.96, 0.88)
		sun.light_energy = 1.25
		sun.shadow_enabled = true
		sun.directional_shadow_max_distance = 80.0
		add_child(sun)
		var ground := MeshInstance3D.new()
		var pm := PlaneMesh.new()
		pm.size = Vector2(400, 400)
		ground.mesh = pm
		var gm := StandardMaterial3D.new()
		gm.albedo_color = Color(0.32, 0.6, 0.22)
		gm.roughness = 1.0
		ground.material_override = gm
		add_child(ground)
	if OS.get_environment("TREE_NORMALS") == "0":
		for key: String in nature.materials:
			var m: ShaderMaterial = nature.materials[key]
			for prm in ["leaf_normal_strength", "normal_strength", "rock_normal_strength", "dirt_normal_strength", "sand_normal_strength"]:
				m.set_shader_parameter(prm, 0.0)
	if sun and OS.get_environment("TREE_SUN") != "":
		var f := OS.get_environment("TREE_SUN").split_floats(",")
		sun.rotation_degrees = Vector3(f[0], f[1], 0)
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var kinds := ["conifer", "broadleaf", "autumn", "blossom", "bush"]
	var x := -18.0
	for kind: String in kinds:
		var mi := MeshInstance3D.new()
		mi.mesh = nature.meshes[kind]
		mi.position = Vector3(x, 0, 0) if mode == "view" else Vector3(0, -1000, 0)
		add_child(mi)
		trees[kind] = mi
		x += 9.0 if kind != "bush" else 0.0
	if mode == "view":
		var rx := -10.0
		for kind: String in ["pebble", "boulder", "cliff", "pebble", "boulder"]:
			var ri := MeshInstance3D.new()
			ri.mesh = nature.meshes[kind]
			ri.position = Vector3(rx, 0, 9)
			ri.rotation.y = rx * 0.7
			ri.scale = Vector3.ONE * (2.0 if kind == "cliff" else 1.0)
			add_child(ri)
			rx += 5.0
	if mode == "view":
		var items := [["ruin_column", Vector3(-12, 0, 16), 0.3], ["ruin_arch", Vector3(-6, 0, 18), 0.2], ["ruin_wall", Vector3(1, 0, 17), -0.3],
			["fence", Vector3(5, 0, 21), 0.0], ["fence", Vector3(8.1, 0, 21), 0.0], ["log", Vector3(-3, 0, 22.5), 0.4],
			["mushroom", Vector3(-0.5, 0, 23.5), 0.0], ["reeds", Vector3(-8, 0, 22.5), 0.0], ["reeds", Vector3(-9, 0, 23.2), 1.0],
			["fern", Vector3(1.5, 0, 23), 0.0], ["fern", Vector3(-5.5, 0, 23.8), 1.3]]
		for it: Array in items:
			var pi := MeshInstance3D.new()
			pi.mesh = nature.meshes[it[0]]
			pi.position = it[1]
			pi.rotation.y = it[2]
			add_child(pi)
	cam = Camera3D.new()
	add_child(cam)
	if mode == "bake":
		shots = PackedStringArray(NatureScript.TREE_KINDS)
	else:
		var s := OS.get_environment("TREE_SHOTS")
		shots = PackedStringArray((s if s != "" else "near,row,back,top").split(","))
	_setup_shot()


func _setup_shot() -> void:
	frames = 0
	var shot := shots[shot_i]
	if mode == "bake":
		for kind: String in trees:
			trees[kind].position = Vector3(0, -1000, 0)
		trees[shot].position = Vector3.ZERO
		var size: Vector2 = NatureScript.IMPOSTOR_SIZE[shot]
		cam.projection = Camera3D.PROJECTION_ORTHOGONAL
		cam.keep_aspect = Camera3D.KEEP_HEIGHT
		cam.size = size.y
		cam.position = Vector3(0, size.y * 0.5, 30)
		cam.rotation = Vector3.ZERO
		var px := Vector2i(512, int(round(512.0 * size.y / size.x)))
		get_window().size = px
		get_viewport().size = px
		return
	match shot:
		"near":
			cam.position = Vector3(-9 + 4.5, 4.2, 8.5)
			cam.look_at(Vector3(-9, 5.6, 0))
		"row":
			cam.position = Vector3(0, 5, 30)
			cam.look_at(Vector3(-2, 4.5, 0))
		"back":   # against the sun: backlit leaf edges
			cam.position = Vector3(-9 - 6, 2.5, -9)
			cam.look_at(Vector3(-9, 6.5, 0))
		"top":
			cam.position = Vector3(10, 16, 22)
			cam.look_at(Vector3(-2, 4, 0))
		"props":
			cam.position = Vector3(-2, 2.3, 29.5)
			cam.look_at(Vector3(-3, 1.0, 19))
		"leaves":
			cam.position = Vector3(-9 + 2.2, 4.6, 4.2)
			cam.look_at(Vector3(-9, 5.6, 0))
		"rockc":
			cam.position = Vector3(-5, 1.6, 13.5)
			cam.look_at(Vector3(-5, 1.2, 9))
		"rocks":
			cam.position = Vector3(-1, 3.2, 20)
			cam.look_at(Vector3(-1, 2.0, 9))
		"autumn":
			cam.position = Vector3(0 + 4, 4.0, 9)
			cam.look_at(Vector3(0, 5.8, 0))
		"conifer":
			cam.position = Vector3(-18 + 5, 4.0, 10)
			cam.look_at(Vector3(-18, 5.5, 0))
	cam.fov = 60.0


func _process(_d: float) -> void:
	frames += 1
	if frames < 10:
		return
	var img := get_viewport().get_texture().get_image()
	var shot := shots[shot_i]
	if mode == "bake":
		var size: Vector2 = NatureScript.IMPOSTOR_SIZE[shot]
		img.convert(Image.FORMAT_RGBA8)
		img.resize(256, int(round(256.0 * size.y / size.x)), Image.INTERPOLATE_CUBIC)
		img.save_png("res://nature/impostor_%s.png" % shot)
		print("TREE baked ", shot)
	else:
		img.save_png("/tmp/tv_%s.png" % shot)
		print("TREE shot ", shot)
	shot_i += 1
	if shot_i >= shots.size():
		get_tree().quit()
	else:
		_setup_shot()
