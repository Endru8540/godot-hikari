extends Node3D
# HikariGI check: a courtyard (green grass, a red wall, a blue wall, a roof over one corner), white boxes, a sphere
# and a character, baked and rendered with the GI off and on at several hours. Saves /tmp/fx_<TAG>_gi_*.png.
# Run: godot --path hikari/bench res://tests/gi.tscn

var MODES := ["off_1230", "on_1230", "off_1700", "on_1700", "on_0800", "on_1810"]
var mode_index := -1
var frame := 0
var atmosphere: HikariAtmosphere
var gi: HikariGI
var cam: Camera3D
var baking := true


func _box(p_size: Vector3, p_pos: Vector3, p_color: Color) -> MeshInstance3D:
	var b := MeshInstance3D.new()
	b.mesh = BoxMesh.new()
	(b.mesh as BoxMesh).size = p_size
	b.position = p_pos
	var m := StandardMaterial3D.new()
	m.albedo_color = p_color
	m.roughness = 0.9
	b.material_override = m
	add_child(b)
	return b


func _ready() -> void:
	if OS.get_environment("GI_MODES") != "":
		MODES = Array(OS.get_environment("GI_MODES").split(","))
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = Sky.new()
	var sky_material := ShaderMaterial.new()
	sky_material.shader = load("res://hikari_toon/hikari_sky.gdshader")
	env.sky.sky_material = sky_material
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	if ClassDB.class_has_integer_constant("Environment", "TONE_MAPPER_HIKARI"):
		env.tonemap_mode = ClassDB.class_get_integer_constant("Environment", "TONE_MAPPER_HIKARI")
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	var sun := DirectionalLight3D.new()
	sun.shadow_enabled = true
	add_child(sun)
	atmosphere = HikariAtmosphere.new()
	atmosphere.sun = sun
	atmosphere.world_environment = we
	add_child(atmosphere)

	_box(Vector3(30, 0.2, 30), Vector3(0, -0.1, 0), Color(0.35, 0.6, 0.25)) # grass
	_box(Vector3(10, 4, 0.4), Vector3(0, 2, -4), Color(0.85, 0.2, 0.15)) # red wall, north
	_box(Vector3(0.4, 4, 8), Vector3(-5, 2, 0), Color(0.2, 0.35, 0.85)) # blue wall, west
	_box(Vector3(4, 0.3, 4), Vector3(-3, 4.1, -2), Color(0.8, 0.8, 0.78)) # roof over the corner
	_box(Vector3(1, 1, 1), Vector3(-3.6, 0.5, -2.6), Color(0.9, 0.9, 0.9)) # under the roof
	_box(Vector3(1, 1, 1), Vector3(1.5, 0.5, -3.0), Color(0.9, 0.9, 0.9)) # by the red wall
	var sphere := MeshInstance3D.new()
	sphere.mesh = SphereMesh.new()
	sphere.position = Vector3(3, 0.5, 0)
	var sm := StandardMaterial3D.new()
	sm.albedo_color = Color(0.92, 0.92, 0.92)
	sphere.material_override = sm
	add_child(sphere)
	var character: Node3D = (load("res://models/avatar_d.glb") as PackedScene).instantiate()
	character.position = Vector3(-1.5, 0, -1.5)
	character.add_child(HikariToonRig.new())
	add_child(character)

	cam = Camera3D.new()
	cam.position = Vector3(3.5, 2.2, 5.5)
	add_child(cam)
	cam.look_at(Vector3(-1.5, 1.0, -1.5))
	get_viewport().use_taa = true

	gi = HikariGI.new()
	gi.size = Vector3(16, 8, 16)
	gi.position = Vector3(0, 3.8, 0)
	gi.probe_spacing = float(OS.get_environment("GI_SPACING")) if OS.get_environment("GI_SPACING") != "" else 0.75
	gi.atmosphere = atmosphere
	gi.bake_root = self
	add_child(gi)
	var seconds := await gi.bake()
	print("HIKARI_GI baked ", gi.data.grid, " probes in ", seconds, " s")
	ResourceSaver.save(gi.data, "/tmp/gi_test.res")
	baking = false


func _process(_delta: float) -> void:
	if baking:
		return
	frame += 1
	if mode_index < 0 or frame >= 10:
		if mode_index >= 0:
			var image := get_viewport().get_texture().get_image()
			image.save_png("/tmp/fx_%s_gi_%s.png" % [OS.get_environment("TAG"), MODES[mode_index]])
		mode_index += 1
		frame = 0
		if mode_index >= MODES.size():
			get_tree().quit()
			return
		var mode: String = MODES[mode_index]
		var parts := mode.split("_")
		gi.visible = parts[0] == "on"
		atmosphere.time_of_day = float(parts[1].substr(0, 2)) + float(parts[1].substr(2, 2)) / 60.0
