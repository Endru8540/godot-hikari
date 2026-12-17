extends Node3D
# G-0 "beauty corner": the game's own world, sky, light and post (as in world mode), a character idling by the
# lake, and fixed shots to compare against the reference board after every graphics stage.
# Shots: hero (full figure, landscape behind), face (portrait), vista (over the shoulder: lake, sky, mountains),
# low (grass at eye level of a child). Times from LOOK_TIMES (default 10.5,17.3), shots from LOOK_SHOTS.
# Saves /tmp/look_<TAG>_<shot>_<time>.png. Run: godot --path hikari/bench res://tests/lookdev.tscn

# Where the character stands (world x, z), on the grass above the lake shore, and where it looks (toward the camera of
# the hero shot). LOOK_SPOT="x,z,fx,fz" puts it elsewhere.
var SPOT := Vector2(-322.0, 318.0)
var FACING := Vector3(-0.45, 0.0, -1.0)
# name: [camera offset from the character (in the character's frame: x right, y up, z forward), look-at height, fov]
const SHOTS := {
	"hero": [Vector3(0.9, 1.25, 3.4), 1.0, 45.0],
	"face": [Vector3(0.25, 1.45, 0.95), 1.4, 35.0],
	"vista": [Vector3(0.7, 1.75, -2.4), -1.0, 60.0],
	"low": [Vector3(-2.6, 0.35, 2.2), 0.6, 60.0],
}

var world: HikariWorld
var source: BenchWorld
var cam: Camera3D
var atmosphere: HikariAtmosphere
var character: Node3D
var queue: Array = []
var current: Array = []
var wait := 0.0
var settled := 0
var pack_trees: Array[Node3D] = []


func _ready() -> void:
	ProjectSettings.set_setting("rendering/hikari/post/vignette", 0.15)
	ProjectSettings.set_setting("rendering/hikari/post/motion_blur", 0.0)
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = Sky.new()
	var sky_material := ShaderMaterial.new()
	sky_material.shader = load("res://hikari_toon/hikari_sky.gdshader")
	env.sky.sky_material = sky_material
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 1.0
	if ClassDB.class_has_integer_constant("Environment", "TONE_MAPPER_HIKARI"):
		env.tonemap_mode = ClassDB.class_get_integer_constant("Environment", "TONE_MAPPER_HIKARI")
	env.glow_enabled = true
	env.tonemap_exposure = 1.18 # As in bench.gd world mode.
	env.glow_intensity = 1.2
	env.glow_bloom = 0.12
	env.glow_hdr_threshold = 0.85
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_max_distance = 120.0
	add_child(sun)
	atmosphere = HikariAtmosphere.new()
	atmosphere.sun = sun
	atmosphere.world_environment = we
	atmosphere.haze_distance = 3500.0
	atmosphere.haze_floor = -80.0
	add_child(atmosphere)
	var para := HikariPara.new()
	para.sun = sun
	add_child(para)
	var grade := HikariGrade.new()
	grade.world_environment = we
	atmosphere.grade = grade
	add_child(grade)
	# Overrides to compare looks: LOOK_ENV="tonemap_exposure=1.1,glow_intensity=1.2", LOOK_GRADE="contrast=0.15".
	for pair in OS.get_environment("LOOK_ENV").split(",", false):
		var kv := pair.split("=")
		env.set(kv[0], float(kv[1]))
	for pair in OS.get_environment("LOOK_GRADE").split(",", false):
		var kv := pair.split("=")
		grade.set(kv[0], float(kv[1]))
	var vp := get_viewport()
	vp.use_taa = true
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR
	vp.scaling_3d_scale = float(OS.get_environment("LOOK_SCALE")) if OS.get_environment("LOOK_SCALE") != "" else 0.67
	cam = Camera3D.new()
	cam.far = 5000.0
	cam.near = 0.05
	add_child(cam)
	source = BenchWorld.new()
	world = HikariWorld.new()
	world.source = source
	world.focus = cam
	add_child(world)
	var ambient := BenchAmbient.new()
	ambient.world = source
	ambient.world_node = world
	ambient.camera = cam
	ambient.atmosphere = atmosphere
	add_child(ambient)
	var lakes := BenchWater.new()
	lakes.world = world
	lakes.level = BenchWorld.WATER_LEVEL
	add_child(lakes)
	var grass := BenchGrass.new()
	grass.world = world
	grass.source = source
	grass.focus = cam
	add_child(grass)
	character = BenchCharacter.make()
	add_child(character)
	var player: AnimationPlayer = character.get_meta("animation_player")
	player.play("ual/Idle")

	if OS.get_environment("LOOK_SPOT") != "":
		var v := OS.get_environment("LOOK_SPOT").split(",")
		SPOT = Vector2(float(v[0]), float(v[1]))
		FACING = Vector3(float(v[2]), 0.0, float(v[3]))
	# LOOK_PACK="broadleaf,fir,...": trees of the stylized_trees pack behind the character (compare with ours).
	for i in OS.get_environment("LOOK_PACK").split(",", false):
		pack_trees.push_back(load("res://stylized_trees/trees/%s.tscn" % i).instantiate())
		add_child(pack_trees.back())
	var times := (OS.get_environment("LOOK_TIMES") if OS.get_environment("LOOK_TIMES") != "" else "10.5,17.3").split(",")
	var shots := (OS.get_environment("LOOK_SHOTS") if OS.get_environment("LOOK_SHOTS") != "" else "hero,face,vista,low").split(",")
	for t in times:
		for s in shots:
			queue.push_back([s, float(t)])
	_next()


func _place() -> void:
	var ground := Vector3(SPOT.x, source.height_at(SPOT.x, SPOT.y), SPOT.y)
	var forward := FACING.normalized()
	# The avatar faces -Z of its basis (see BenchPlayer).
	character.global_transform = Transform3D(Basis.looking_at(forward, Vector3.UP), world.to_global_position(ground))
	var side := forward.cross(Vector3.UP).normalized()
	for i in pack_trees.size():
		var a := (float(i) / maxf(pack_trees.size() - 1, 1.0) - 0.5) * 1.6
		var p := Vector2(SPOT.x, SPOT.y) + Vector2(-forward.x, -forward.z) * (9.0 + absf(a) * 4.0) + Vector2(side.x, side.z) * a * 12.0
		pack_trees[i].global_position = world.to_global_position(Vector3(p.x, source.height_at(p.x, p.y), p.y))
	var shot: Array = SHOTS[current[0]]
	var right := forward.cross(Vector3.UP).normalized()
	var offset: Vector3 = shot[0]
	var eye := ground + right * offset.x + Vector3.UP * offset.y + forward * offset.z
	var target := ground + Vector3.UP * float(shot[1])
	if float(shot[1]) < 0.0:
		target = ground + forward * -60.0 + Vector3.UP * 4.0 # Vista: past the character, over the lake.
	cam.fov = shot[2]
	cam.global_position = world.to_global_position(eye)
	cam.look_at(world.to_global_position(target), Vector3.UP)


func _next() -> void:
	if queue.is_empty():
		get_tree().quit()
		return
	current = queue.pop_front()
	atmosphere.time_of_day = current[1]
	wait = 0.0
	settled = 0


func _process(delta: float) -> void:
	_place()
	wait += delta
	if world.is_settled() and wait > 0.5:
		settled += 1
	if settled == 20 or wait > 120.0:
		var path := "/tmp/look_%s_%s_%s.png" % [OS.get_environment("TAG"), current[0], str(current[1])]
		get_viewport().get_texture().get_image().save_png(path)
		print("LOOK saved ", path)
		_next()
