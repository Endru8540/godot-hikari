class_name BenchAmbient
extends Node3D
## Life in the air around the camera: pollen motes over the meadows by day, leaves falling near the woods, petals
## near the blossom groves, fireflies at night. GPU particles in world space, emitted in a box around the camera;
## how many of each depends on the place (the world's forest and grove fields) and the time of day.

const DIR := "res://nature/"

var world: BenchWorld
var world_node: HikariWorld   # for the floating origin
var camera: Camera3D
var atmosphere: HikariAtmosphere
var _systems := {}
var _timer := 0.0
var _first := true


func _ready() -> void:
	_systems.motes = _make("amb_mote.png", 260, 9.0, Vector3(11, 4, 11), Vector2(0.05, 0.09), Color(1.0, 0.97, 0.82, 0.75),
		0.0, 0.25, false)
	_systems.leaves = _make("amb_leaf.png", 110, 8.0, Vector3(9, 5, 9), Vector2(0.18, 0.24), Color(0.52, 0.72, 0.3),
		0.55, 0.6, true)
	_systems.petals = _make("amb_petal.png", 220, 8.0, Vector3(9, 5, 9), Vector2(0.12, 0.15), Color(1.0, 0.8, 0.88),
		0.45, 0.55, true)
	_systems.fireflies = _make("amb_mote.png", 90, 6.0, Vector3(12, 2.0, 12), Vector2(0.08, 0.1), Color(0.75, 1.0, 0.45),
		0.0, 0.35, false, 6.0)
	for k: String in _systems:
		_systems[k].amount_ratio = 0.0


## One particle system: textured billboards drifting with the wind, turbulent, fading in and out.
func _make(tex: String, amount: int, life: float, box: Vector3, size: Vector2, color: Color, gravity: float,
		turbulence: float, spin: bool, glow: = 0.0) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = amount
	p.lifetime = life
	p.preprocess = life
	p.local_coords = false
	p.visibility_aabb = AABB(-box * 1.5, box * 3.0)
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = box
	pm.direction = Vector3(1.0, 0.0, 0.3)
	pm.spread = 40.0
	pm.initial_velocity_min = 0.3
	pm.initial_velocity_max = 0.9
	pm.gravity = Vector3(0.6, -gravity, 0.18)   # the wind pushes along (1, 0.3), leaves and petals sink
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = turbulence * 2.0
	pm.turbulence_noise_scale = 3.0
	pm.turbulence_influence_min = 0.05
	pm.turbulence_influence_max = 0.15
	pm.scale_min = 0.7
	pm.scale_max = 1.3
	if spin:
		pm.angle_min = 0.0
		pm.angle_max = 360.0
		pm.angular_velocity_min = -160.0
		pm.angular_velocity_max = 160.0
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 0))
	fade.set_color(1, Color(1, 1, 1, 0))
	fade.add_point(0.15, Color(1, 1, 1, 1))
	fade.add_point(0.85, Color(1, 1, 1, 1))
	var ft := GradientTexture1D.new()
	ft.gradient = fade
	pm.color_ramp = ft
	pm.color = color
	p.process_material = pm
	var quad := QuadMesh.new()
	quad.size = Vector2(size.x, size.x) * (1.0 if not spin else 1.0)
	var mat := StandardMaterial3D.new()
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.billboard_keep_scale = true
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = load(DIR + tex)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR if spin else BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.alpha_scissor_threshold = 0.4
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	if glow > 0.0:
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.emission_enabled = true
		mat.emission = Color(color.r, color.g, color.b)
		mat.emission_energy_multiplier = glow
	elif not spin:
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED   # motes: specks of light
	quad.material = mat
	p.draw_pass_1 = quad
	add_child(p)
	return p


func _process(delta: float) -> void:
	if not camera or not world:
		return
	var cam := camera.global_position
	for k: String in _systems:
		var box: Vector3 = (_systems[k].process_material as ParticleProcessMaterial).emission_box_extents
		_systems[k].global_position = cam + Vector3(0, box.y * 0.35 - 1.0, 0) if k != "fireflies" else cam + Vector3(0, 0.5, 0)
	_timer -= delta
	if _timer > 0.0:
		return
	_timer = 0.5
	# Where are we: sample the world's fields around the camera (absolute position: the world may shift its origin).
	var abs_cam := cam + (world_node.origin if world_node else Vector3.ZERO)
	var night := atmosphere.night_amount if atmosphere else 0.0
	var forest := 0.0
	var blossom := 0.0
	var meadow := 0.0
	for o: Vector2 in [Vector2.ZERO, Vector2(14, 0), Vector2(-14, 0), Vector2(0, 14), Vector2(0, -14)]:
		var x := abs_cam.x + o.x
		var z := abs_cam.z + o.y
		var h := world.height_at(x, z)
		var f := world.forest_at(x, z, h) if h > BenchWorld.WATER_LEVEL + 1.0 else 0.0
		forest += f / 5.0
		blossom += f * float(world.tree_kind_at(x, z, h) == "blossom") / 5.0
		meadow += (1.0 - f) * float(h > BenchWorld.WATER_LEVEL + 0.5) / 5.0
	var high := clampf(1.0 - (abs_cam.y - world.height_at(abs_cam.x, abs_cam.z)) / 60.0, 0.0, 1.0)   # not up in the sky
	_target("motes", meadow * (1.0 - night) * high * 0.9 + 0.1 * high)
	_target("leaves", clampf(forest * 2.0, 0.0, 1.0) * (1.0 - blossom) * high)
	_target("petals", clampf(blossom * 3.0, 0.0, 1.0) * high)
	_target("fireflies", night * clampf(meadow + forest, 0.0, 1.0) * high)
	_first = false
	if OS.get_environment("AMB_DEBUG") != "":
		print("AMB forest %.2f blossom %.2f meadow %.2f night %.2f high %.2f -> " % [forest, blossom, meadow, night, high],
			[_systems.motes.amount_ratio, _systems.leaves.amount_ratio, _systems.petals.amount_ratio, _systems.fireflies.amount_ratio])


func _target(k: String, v: float) -> void:
	var p: GPUParticles3D = _systems[k]
	p.amount_ratio = clampf(v, 0.0, 1.0) if _first else lerpf(p.amount_ratio, clampf(v, 0.0, 1.0), 0.35)
	p.emitting = p.amount_ratio > 0.02
