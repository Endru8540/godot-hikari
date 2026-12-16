extends Node3D
# Far cascade cache check: a field of pillars under a low sun, the camera drifting slowly sideways and a box moving
# far away. Renders the same frames with rendering/hikari/shadows/far_cascade_update_interval = 1 and = 3 and saves
# /tmp/fx_<TAG>_cascade_<interval>_<frame>.png.

const SHOTS := [40, 70, 100]
var frame := 0
var pass_index := 0
var intervals := [1, 3]
var cam: Camera3D
var mover: MeshInstance3D
var shadow_prims := [0, 0]


func _ready() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.55, 0.7, 0.9)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.5, 0.55, 0.65)
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_max_distance = 120.0
	sun.rotation_degrees = Vector3(-28, 35, 0)
	add_child(sun)
	var ground := MeshInstance3D.new()
	ground.mesh = PlaneMesh.new()
	(ground.mesh as PlaneMesh).size = Vector2(300, 300)
	add_child(ground)
	var box := BoxMesh.new()
	box.size = Vector3(0.8, 4.0, 0.8)
	for x in range(-60, 61, 6):
		for z in range(-120, 10, 6):
			var p := MeshInstance3D.new()
			p.mesh = box
			p.position = Vector3(x + (z % 4), 2.0, z)
			add_child(p)
	mover = MeshInstance3D.new()
	mover.mesh = BoxMesh.new()
	(mover.mesh as BoxMesh).size = Vector3(3, 3, 3)
	add_child(mover)
	cam = Camera3D.new()
	cam.far = 300.0
	add_child(cam)
	_reset()


func _reset() -> void:
	frame = 0
	ProjectSettings.set_setting("rendering/hikari/shadows/far_cascade_update_interval", intervals[pass_index])


func _process(_delta: float) -> void:
	# The viewport holds the last drawn frame (frame - 1).
	if frame > 20:
		shadow_prims[pass_index] += RenderingServer.viewport_get_render_info(get_viewport().get_viewport_rid(), RenderingServer.VIEWPORT_RENDER_INFO_TYPE_SHADOW, RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME)
	if SHOTS.has(frame - 1):
		get_viewport().get_texture().get_image().save_png("/tmp/fx_%s_cascade_%d_%d.png" % [OS.get_environment("TAG"), intervals[pass_index], frame - 1])
	if frame > SHOTS[-1]:
		pass_index += 1
		if pass_index >= intervals.size():
			print("CASCADE shadow primitives (frames 21..100): interval 1 = ", shadow_prims[0], ", interval 3 = ", shadow_prims[1])
			get_tree().quit()
			return
		_reset()
	# Deterministic motion by frame number.
	cam.position = Vector3(-6.0 + frame * 0.04, 3.0, 12.0)
	cam.rotation_degrees = Vector3(-8.0, frame * 0.05, 0.0)
	mover.position = Vector3(20.0 + sin(frame * 0.05) * 6.0, 1.5, -70.0)
	frame += 1
