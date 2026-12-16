extends Node3D
## Hikari Bench: a rendering benchmark for anime-style scenes.
##
## Stages are cumulative, like a game scene that gets busier: characters, then many lights, then shadows,
## then thousands of objects, then 4x MSAA, then the 0.67 render scale with FSR that mobile games use.
## Each stage runs WARMUP_SEC to settle (pipelines compile, streaming settles) and is then measured for
## MEASURE_SEC with V-Sync off and no FPS cap.
## Only stock Godot APIs are used, so the same project runs on stock Godot 4.8 and on the Hikari fork.
## Score = 10 x geometric mean of 1000 / frame cost, where the cost is the busier of GPU time and CPU time
## (rendering + scripts): V-Sync and display limits cannot hide differences. Higher is better.

const WARMUP_SEC := 3.0
const MEASURE_SEC := 10.0
const CHARACTER_COUNT := 8
## Anime (toon) shading with outlines; set to false to compare with the imported unlit materials.
const TOON_SHADING := true
const LIGHT_COUNT := 192
const SHADOW_LIGHT_COUNT := 8
const OBJECT_COUNT := 4000
const SEED := 20261210

const STAGES := [
	{"id": "characters", "title": "1. Персонажи: 8 моделей VRoid, аниме-шейдинг, лица и кости"},
	{"id": "lights", "title": "2. + 192 точечных и прожекторных источника"},
	{"id": "shadows", "title": "3. + тени: солнце (4 каскада) и 8 источников"},
	{"id": "objects", "title": "4. + 4000 объектов"},
	{"id": "msaa", "title": "5. + MSAA 4x"},
	{"id": "upscale", "title": "6. Как в мобильных играх: 3D в 0.67 разрешения + FSR"},
]
# Blend shapes of the VRoid sample face (its shapes are unnamed; found with tests/morph_sheet): eyes closed, and the
# mouth shapes for A, I, U, E, O.
const FACE_BLINK := 12
const FACE_VOWELS := [26, 30, 31, 29, 28]

# Extra stages with --diag, after the six: each turns one more thing off, to show what it costs. Not in the score.
const DIAG_STAGES := [
	{"id": "no_outline", "title": "7. (диагностика) без обводки", "diagnostic": true},
	{"id": "merged", "title": "8. (диагностика) + поверхности с одним материалом объединены", "diagnostic": true},
	{"id": "no_face", "title": "9. (диагностика) + без блендшейпов лица", "diagnostic": true},
	{"id": "no_bones", "title": "10. (диагностика) + без анимации костей", "diagnostic": true},
]

# Extra stages with --fx, after the six (and --diag): the Hikari world effects, each on top of the one before. Not in
# the score. On other renderers the Hikari settings do nothing.
const FX_STAGES := [
	{"id": "fx_buffers", "title": "FX-0. (эффекты) буферы эффектов: разрез кадра, нормали, Hi-Z, скорость", "diagnostic": true},
	{"id": "fx_taa", "title": "FX-1. (эффекты) TAA вместо MSAA 4x", "diagnostic": true},
	{"id": "fx_lake_ground", "title": "FX-3. (эффекты) рельеф озера, пока без воды (для сравнения)", "diagnostic": true},
	{"id": "fx_water", "title": "FX-3. (эффекты) вода: кольцо озера вокруг персонажей", "diagnostic": true},
	{"id": "fx_atmosphere", "title": "FX-4. (эффекты) атмосфера: небо по физике, дымка с солнцем, низкое солнце", "diagnostic": true},
	{"id": "fx_sun_rays", "title": "FX-4. (эффекты) лучи солнца", "diagnostic": true},
	{"id": "fx_post", "title": "FX-6. (эффекты) цветокоррекция, виньетка, зерно", "diagnostic": true},
	{"id": "fx_gi", "title": "FX-7. (эффекты) GI: пробы света, тень неба и отражённый свет солнца", "diagnostic": true},
	{"id": "fx_motion_blur", "title": "FX-6. (эффекты) размытие в движении", "diagnostic": true},
	{"id": "fx_dof", "title": "FX-6. (эффекты) глубина резкости: фон за персонажами размыт", "diagnostic": true},
]
# Shelved effects, only with --fx-shelved: AO did not suit the anime look on the phone (flicker, hard edges) and cost
# 2.3 ms there. The engine keeps it behind Environment.ssao_enabled, off unless a scene enables it.
const FX_SHELVED_STAGES := [
	{"id": "fx_ao", "title": "FX-2. (эффекты, отложено) AO: контактные тени в половинном разрешении", "diagnostic": true},
]
# Hikari debug views of the effect buffers, cycled by a button in the free camera (rendering/hikari/effects/debug_view).
const FX_DEBUG_VIEWS := ["Обычный вид", "Глубина", "Нормали", "Шероховатость", "Hi-Z", "Скорость", "AO"]

var stages: Array = STAGES.duplicate()
var animate_face := true
var animate_bones := true
var warmup_sec := WARMUP_SEC
var measure_sec := MEASURE_SEC
var stage_index := -1
var stage_time := 0.0
var stage_hold := false # The stage waits (no time, no samples), such as while GI bakes.
var total_time := 0.0
var samples := {}
# GPU time per render pass (from the engine's timestamps, only with --gpu-profile on the command line): name -> ns.
var gpu_passes := {}
var gpu_pass_frames := 0
var last_timestamp_frame := -1
var results: Array[Dictionary] = []
var finished := false
# Free camera after the run: orbit around a target, zoom, pan (mouse, touch, keys).
var free_camera := false
var orbit_target := Vector3(0, 0.75, 0)
var orbit_yaw := 0.0
var orbit_pitch := -0.25
var orbit_distance := 7.0
var touches := {} # Touch index -> position, for pinch and two-finger pan.
var results_text := ""
var results_panel: PanelContainer
var results_scroll: ScrollContainer
var buttons: HBoxContainer
var results_button: Button
var resolution_button: Button
var fx_view_button: Button

var camera: Camera3D
var sun: DirectionalLight3D
var env: Environment
var world_env_node: WorldEnvironment
var ground: MeshInstance3D
var characters: Array[Node3D] = []
var face_meshes: Array[MeshInstance3D] = []
var skeleton_bones: Array[Dictionary] = []
var lights: Array[Light3D] = []
var objects_root: Node3D
var hud: Label
var live_label: Label
var time_button: Button
var atmosphere_node: HikariAtmosphere
const TIMES := [16.5, 18.0, 18.35, 7.0, 12.0]
var viewport_rid: RID
var object_count := OBJECT_COUNT # --objects=N on the command line, for CPU tests.
var stage_started := false
var only_stage := 0 # --stage=N: set up stages 1..N at once and measure only stage N.


func _ready() -> void:
	# Post effects stay off until the FX-6 stages (the project default has a light vignette).
	ProjectSettings.set_setting("rendering/hikari/post/vignette", 0.0)
	ProjectSettings.set_setting("rendering/hikari/post/motion_blur", 0.0)
	if OS.get_environment("HIKARI_BENCH_QUICK") == "1" or _bench_args().has("--quick"):
		warmup_sec = 1.0
		measure_sec = 2.0
	Engine.max_fps = 0
	_apply_window_args()
	# Uncapped. Android has no "disabled" present mode, so it asks for mailbox (uncapped, no tearing); the project
	# also turns off Android frame pacing (Swappy), which would otherwise hold the frame rate to 60, 30, 20 FPS.
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_MAILBOX if OS.get_name() == "Android" else DisplayServer.VSYNC_DISABLED)
	viewport_rid = get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(viewport_rid, true)

	_build_hud()
	_build_world()
	_build_characters()
	_build_lights()
	_build_objects()
	if only_stage > 0:
		for i in only_stage - 1:
			_apply_stage(stages[i]["id"])
		stage_index = only_stage - 2 # _next_stage() moves to stage only_stage - 1 (zero-based).
	_next_stage()


# The benchmark's own options. Usually after "--"; Android's export arguments may drop the "--", so the engine's
# list is read too (the engine ignores options it does not know).
func _bench_args() -> PackedStringArray:
	return OS.get_cmdline_args() + OS.get_cmdline_user_args()


# Options after "--" on the command line: --res=1920x1080 (window size), --fullscreen, --objects=N (stage 4), --diag,
# --fx (Hikari effect stages), --fx-shelved (effects set aside, after --fx), --stage=N (measure only stage N, with everything the stages before it added).
func _apply_window_args() -> void:
	for arg in _bench_args():
		if arg == "--fullscreen":
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN)
		elif arg == "--diag":
			stages.append_array(DIAG_STAGES)
		elif arg == "--fx":
			stages.append_array(FX_STAGES)
		elif arg == "--fx-shelved":
			stages.append_array(FX_SHELVED_STAGES)
		elif arg.begins_with("--stage="):
			only_stage = clampi(arg.trim_prefix("--stage=").to_int(), 0, STAGES.size())
		elif arg.begins_with("--objects="):
			object_count = maxi(0, arg.trim_prefix("--objects=").to_int())
		elif arg.begins_with("--res="):
			var size := arg.trim_prefix("--res=").split("x")
			if size.size() == 2:
				DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
				DisplayServer.window_set_size(Vector2i(size[0].to_int(), size[1].to_int()))
				get_window().move_to_center()


# --- Scene -------------------------------------------------------------------------------------------------

func _build_world() -> void:
	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color(0.32, 0.5, 0.82)
	sky_material.sky_horizon_color = Color(0.75, 0.82, 0.9)
	var sky := Sky.new()
	sky.sky_material = sky_material
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.6
	# The Hikari fork has an anime tonemapper (vivid, hue-preserving); stock Godot falls back to Filmic.
	if ClassDB.class_has_integer_constant("Environment", "TONE_MAPPER_HIKARI"):
		env.tonemap_mode = ClassDB.class_get_integer_constant("Environment", "TONE_MAPPER_HIKARI")
	else:
		env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.glow_enabled = true
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)
	world_env_node = world_env

	sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -35, 0)
	sun.light_energy = 1.2
	sun.shadow_enabled = false
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_max_distance = 60.0
	add_child(sun)

	ground = MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(160, 160)
	plane.subdivide_width = 32
	plane.subdivide_depth = 32
	ground.mesh = plane
	var ground_material := StandardMaterial3D.new()
	ground_material.albedo_color = Color(0.55, 0.6, 0.5)
	ground_material.roughness = 0.85
	ground.material_override = ground_material
	add_child(ground)

	camera = Camera3D.new()
	camera.fov = 60.0
	camera.far = 300.0
	add_child(camera)


func _build_characters() -> void:
	var scene: PackedScene = load("res://models/avatar_d.glb")
	for i in CHARACTER_COUNT:
		var character: Node3D = scene.instantiate()
		var angle := TAU * float(i) / CHARACTER_COUNT
		character.position = Vector3(cos(angle), 0, sin(angle)) * 3.2
		character.rotation.y = -angle + PI * 0.5
		if TOON_SHADING:
			character.add_child(HikariToonRig.new())
		_set_character_layer(character)
		add_child(character)
		characters.push_back(character)
		_collect_animated_parts(character)


## Characters go on render layer 2 as well. With rendering/hikari/shadows/character_shadow_layer = 2, Hikari gives
## them their own high-resolution sun shadow; other renderers ignore the setting.
func _set_character_layer(p_node: Node) -> void:
	if p_node is VisualInstance3D:
		(p_node as VisualInstance3D).layers |= 2
	for child in p_node.get_children():
		_set_character_layer(child)


func _collect_animated_parts(p_node: Node) -> void:
	if p_node is MeshInstance3D:
		var mesh_instance := p_node as MeshInstance3D
		if mesh_instance.mesh and mesh_instance.mesh.get_blend_shape_count() > 0:
			face_meshes.push_back(mesh_instance)
	elif p_node is Skeleton3D:
		var skeleton := p_node as Skeleton3D
		for bone_name in ["J_Bip_C_Spine", "J_Bip_C_Neck", "J_Bip_C_Head", "J_Bip_L_UpperArm", "J_Bip_R_UpperArm", "J_Bip_L_LowerArm", "J_Bip_R_LowerArm"]:
			var bone := skeleton.find_bone(bone_name)
			if bone >= 0:
				# VRoid models rest in a T-pose: lower the upper arms so the characters stand naturally.
				var lower := 0.0
				if bone_name == "J_Bip_L_UpperArm":
					lower = 1.15
				elif bone_name == "J_Bip_R_UpperArm":
					lower = -1.15
				skeleton_bones.push_back({
					"skeleton": skeleton,
					"bone": bone,
					"rest": skeleton.get_bone_rest(bone).basis.get_rotation_quaternion() * Quaternion(Vector3(0, 0, 1), lower),
					"phase": float(skeleton_bones.size()) * 0.7,
				})
	for child in p_node.get_children():
		_collect_animated_parts(child)


func _build_lights() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	for i in LIGHT_COUNT:
		var is_spot := (i % 3) == 2
		var light: Light3D = SpotLight3D.new() if is_spot else OmniLight3D.new()
		light.light_color = Color.from_hsv(rng.randf(), 0.65, 1.0)
		light.light_energy = 1.6
		light.position = Vector3(rng.randf_range(-24, 24), rng.randf_range(0.8, 3.0), rng.randf_range(-24, 24))
		if is_spot:
			var spot := light as SpotLight3D
			spot.spot_range = rng.randf_range(5.0, 9.0)
			spot.spot_angle = rng.randf_range(25, 55)
			spot.rotation_degrees = Vector3(-90 + rng.randf_range(-25, 25), rng.randf_range(0, 360), 0)
		else:
			(light as OmniLight3D).omni_range = rng.randf_range(3.0, 6.5)
		light.visible = false
		add_child(light)
		lights.push_back(light)


func _build_objects() -> void:
	objects_root = Node3D.new()
	objects_root.visible = false
	add_child(objects_root)
	var meshes: Array[Mesh] = [BoxMesh.new(), SphereMesh.new(), CylinderMesh.new(), PrismMesh.new()]
	var materials: Array[StandardMaterial3D] = []
	for i in 8:
		var material := StandardMaterial3D.new()
		material.albedo_color = Color.from_hsv(float(i) / 8.0, 0.5, 0.85)
		material.roughness = 0.4 + 0.07 * i
		materials.push_back(material)
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED + 1
	for i in object_count:
		var instance := MeshInstance3D.new()
		instance.mesh = meshes[i % meshes.size()]
		instance.material_override = materials[(i / meshes.size()) % materials.size()]
		var p := Vector2(rng.randf_range(-70, 70), rng.randf_range(-70, 70))
		if p.length() < 9.5:
			p = p.normalized() * 9.5
		instance.position = Vector3(p.x, 0.5, p.y)
		instance.rotation.y = rng.randf() * TAU
		instance.scale = Vector3.ONE * rng.randf_range(0.4, 1.2)
		objects_root.add_child(instance)


# --- Stages ------------------------------------------------------------------------------------------------

func _next_stage() -> void:
	if stage_started:
		results.push_back(_summarize(stages[stage_index], samples))
	stage_started = true
	stage_index += 1
	stage_time = 0.0
	samples = {"frame_ms": [], "cpu_ms": [], "gpu_ms": [], "process_ms": [], "draw_calls": [], "objects": [], "primitives": [], "video_mem": [], "texture_mem": [], "buffer_mem": [], "shadow_draw_calls": [], "shadow_primitives": []}
	gpu_passes = {}
	gpu_pass_frames = 0
	if stage_index >= stages.size() or (only_stage > 0 and stage_index >= only_stage):
		_finish()
		return

	print("HIKARI_BENCH_STAGE ", stages[stage_index]["id"]) # Marks the stage in logs, such as --gpu-profile output.
	_apply_stage(stages[stage_index]["id"])


# Turns on what a stage adds; stages build on each other.
func _apply_stage(p_id: String) -> void:
	match p_id:
		"no_outline":
			for mesh_instance in find_children("*", "MeshInstance3D", true, false):
				for surface in (mesh_instance as MeshInstance3D).get_surface_override_material_count():
					var material := (mesh_instance as MeshInstance3D).get_surface_override_material(surface)
					if material is ShaderMaterial:
						material.next_pass = null
		"merged":
			var removed := 0
			for character in characters:
				for mesh_instance in character.find_children("*", "MeshInstance3D", true, false):
					removed += HikariSurfaceMerge.merge_mesh_instance(mesh_instance)
			print("HIKARI_BENCH merged surfaces: ", removed, " fewer")
		"no_face":
			animate_face = false
			for mesh_instance in face_meshes:
				for shape in mesh_instance.mesh.get_blend_shape_count():
					mesh_instance.set_blend_shape_value(shape, 0.0)
		"no_bones":
			animate_bones = false
		"fx_buffers":
			ProjectSettings.set_setting("rendering/hikari/effects/force_buffers", true)
		"fx_taa":
			# As a mobile game would: TAA replaces MSAA (TAA is Forward+ and Hikari only).
			get_viewport().msaa_3d = Viewport.MSAA_DISABLED
			get_viewport().use_taa = true
		"fx_lake_ground":
			# The island of characters gets a lake bed ring 4.6-9.2 m from the center, which the camera orbits over;
			# measured alone first, so the next stage shows what the water itself costs.
			ground.visible = false
			BenchLake.build_terrain(self, (ground.material_override as StandardMaterial3D).albedo_color)
		"fx_water":
			BenchLake.build_water(self)
		"fx_atmosphere":
			# Physical sky of the kit driven by HikariAtmosphere at 16:30: the sun low in the west, its light gold,
			# haze colored by the sky; the camera faces the sun during part of the orbit.
			var sky_material := ShaderMaterial.new()
			sky_material.shader = load("res://hikari_toon/hikari_sky.gdshader")
			env.sky.sky_material = sky_material
			var atmosphere := HikariAtmosphere.new()
			atmosphere.sun = sun
			atmosphere.world_environment = world_env_node
			atmosphere.time_of_day = 16.5
			add_child(atmosphere)
			atmosphere_node = atmosphere
		"fx_sun_rays":
			ProjectSettings.set_setting("rendering/hikari/effects/sun_rays/enabled", true)
		"fx_post":
			# Anime grade (warmer toward evening, driven by the time of day), light vignette and grain.
			var grade := HikariGrade.new()
			add_child(grade)
			grade.world_environment = world_env_node
			if atmosphere_node:
				atmosphere_node.grade = grade
			ProjectSettings.set_setting("rendering/hikari/post/vignette", 0.18)
			ProjectSettings.set_setting("rendering/hikari/post/grain", 0.12)
		"fx_gi":
			_bake_gi()
		"fx_motion_blur":
			ProjectSettings.set_setting("rendering/hikari/post/motion_blur", 0.5)
		"fx_dof":
			# As in a character close-up: the characters sharp, the field behind them soft.
			var attributes := CameraAttributesPractical.new()
			attributes.dof_blur_far_enabled = true
			attributes.dof_blur_far_distance = 10.0
			attributes.dof_blur_far_transition = 8.0
			attributes.dof_blur_amount = 0.08
			camera.attributes = attributes
		"fx_ao":
			# Defaults of Environment (radius 1 m, intensity 2); quality from rendering/hikari/effects/ao/quality.
			env.ssao_enabled = true
		"lights":
			for light in lights:
				light.visible = true
		"shadows":
			sun.shadow_enabled = true
			var shadowed := 0
			for light in lights:
				if light is OmniLight3D and shadowed < SHADOW_LIGHT_COUNT:
					light.shadow_enabled = true
					shadowed += 1
		"objects":
			objects_root.visible = true
		"msaa":
			get_viewport().msaa_3d = Viewport.MSAA_4X
		"upscale":
			get_viewport().scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR
			get_viewport().scaling_3d_scale = 0.67


# Bakes HikariGI over the island and the lake (characters are skipped: they receive it), with the stage on hold.
func _bake_gi() -> void:
	stage_hold = true
	var gi := HikariGI.new()
	gi.size = Vector3(26.0, 10.0, 26.0)
	gi.position = Vector3(0.0, 3.0, 0.0)
	gi.probe_spacing = 1.0
	gi.rays = 64
	gi.atmosphere = atmosphere_node
	gi.sun = sun
	gi.bake_root = self
	add_child(gi)
	var seconds := await gi.bake()
	print("HIKARI_BENCH gi baked ", gi.data.grid, " in ", seconds, " s")
	var entry: Dictionary = stages[stage_index].duplicate()
	entry["title"] += " (запекание %.1f с)" % seconds
	stages[stage_index] = entry
	stage_hold = false


func _process(p_delta: float) -> void:
	total_time += p_delta
	# Script time is measured here: Performance.TIME_PROCESS also includes waiting for the GPU on some platforms
	# (on Android it was close to the whole frame time), which would count the GPU twice.
	var script_begin := Time.get_ticks_usec()
	_animate(total_time)
	var script_ms := (Time.get_ticks_usec() - script_begin) / 1000.0
	if finished:
		live_label.visible = not results_panel.visible
		if live_label.visible:
			live_label.text = "FPS %.0f · GPU %.2f мс · полигонов %s (тени %s) · вызовов %d" % [
				Engine.get_frames_per_second(), RenderingServer.viewport_get_measured_render_time_gpu(viewport_rid),
				_format_count(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)),
				_format_count(RenderingServer.viewport_get_render_info(viewport_rid, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_SHADOW, RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME)),
				Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)]
		return

	if stage_hold:
		return
	stage_time += p_delta
	if stage_time > warmup_sec:
		samples["frame_ms"].push_back(p_delta * 1000.0)
		samples["cpu_ms"].push_back(RenderingServer.viewport_get_measured_render_time_cpu(viewport_rid))
		samples["gpu_ms"].push_back(RenderingServer.viewport_get_measured_render_time_gpu(viewport_rid))
		samples["process_ms"].push_back(script_ms)
		samples["draw_calls"].push_back(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		_sample_gpu_passes()
		samples["shadow_draw_calls"].push_back(RenderingServer.viewport_get_render_info(viewport_rid, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_SHADOW, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME))
		samples["shadow_primitives"].push_back(RenderingServer.viewport_get_render_info(viewport_rid, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_SHADOW, RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME))
		samples["objects"].push_back(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME))
		samples["primitives"].push_back(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
		samples["video_mem"].push_back(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED))
		samples["texture_mem"].push_back(Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED))
		samples["buffer_mem"].push_back(Performance.get_monitor(Performance.RENDER_BUFFER_MEM_USED))

	var phase := "прогрев" if stage_time <= warmup_sec else "замер"
	hud.text = "%s\n%s %.0f / %.0f с\nFPS %.0f · кадр %.2f мс · CPU %.2f мс · GPU %.2f мс\nВызовов отрисовки %d · полигонов %s · VRAM %.0f МиБ" % [
		stages[stage_index]["title"], phase, stage_time, warmup_sec + measure_sec,
		Engine.get_frames_per_second(), p_delta * 1000.0,
		RenderingServer.viewport_get_measured_render_time_cpu(viewport_rid),
		RenderingServer.viewport_get_measured_render_time_gpu(viewport_rid),
		Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		_format_count(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)),
		Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0,
	]

	var shot_dir := OS.get_environment("HIKARI_BENCH_SHOTS")
	if not shot_dir.is_empty() and stage_time - p_delta < warmup_sec and stage_time >= warmup_sec:
		get_viewport().get_texture().get_image().save_png(shot_dir.path_join("stage_%d_%s.png" % [stage_index + 1, stages[stage_index]["id"]]))

	if stage_time >= warmup_sec + measure_sec:
		_next_stage()


func _animate(p_time: float) -> void:
	if free_camera:
		_update_free_camera()
	else:
		# The camera path depends only on time, so every run sees the same views.
		var angle := p_time * 0.25
		camera.position = Vector3(cos(angle) * 7.0, 2.1 + sin(p_time * 0.4) * 0.5, sin(angle) * 7.0)
		camera.look_at(Vector3(0, 0.75, 0))

	# Faces blink and talk, as in a game: a few shapes at a time. (Up to bench version 4 all 41 shapes moved at once,
	# which made odd faces and cost more.)
	for mesh_index in face_meshes.size() if animate_face else 0:
		var mesh_instance := face_meshes[mesh_index]
		if mesh_instance.mesh.get_blend_shape_count() <= FACE_BLINK:
			continue
		var phase := mesh_index * 0.77
		var blink := fmod(p_time + phase, 3.2)
		mesh_instance.set_blend_shape_value(FACE_BLINK, clampf(1.0 - absf(blink - 0.08) / 0.08, 0.0, 1.0))
		var syllable := (p_time + phase) / 0.18
		var vowel: int = FACE_VOWELS[int(syllable) % FACE_VOWELS.size()]
		var open := 0.6 * sin(fmod(syllable, 1.0) * PI)
		for shape in FACE_VOWELS:
			mesh_instance.set_blend_shape_value(shape, open if shape == vowel else 0.0)

	for entry in skeleton_bones if animate_bones else []:
		var swing: float = sin(p_time * 1.6 + float(entry["phase"])) * 0.12
		var skeleton: Skeleton3D = entry["skeleton"]
		var rest: Quaternion = entry["rest"]
		skeleton.set_bone_pose_rotation(int(entry["bone"]), rest * Quaternion(Vector3(0, 0, 1), swing))


# --- Results -----------------------------------------------------------------------------------------------

static func _average(p_values: Array) -> float:
	if p_values.is_empty():
		return 0.0
	var sum := 0.0
	for v in p_values:
		sum += v
	return sum / p_values.size()


static func _percentile(p_values: Array, p_fraction: float) -> float:
	if p_values.is_empty():
		return 0.0
	var sorted := p_values.duplicate()
	sorted.sort()
	return sorted[clampi(int(p_fraction * (sorted.size() - 1)), 0, sorted.size() - 1)]


static func _maximum(p_values: Array) -> float:
	var result := 0.0
	for v in p_values:
		result = maxf(result, v)
	return result


# Adds the passes of the last frame whose timestamps the engine captured (it captures them with --gpu-profile).
func _sample_gpu_passes() -> void:
	var rd := RenderingServer.get_rendering_device()
	if rd == null or rd.get_captured_timestamps_count() < 2 or rd.get_captured_timestamps_frame() == last_timestamp_frame:
		return
	last_timestamp_frame = rd.get_captured_timestamps_frame()
	for i in rd.get_captured_timestamps_count() - 1:
		var pass_name := rd.get_captured_timestamp_name(i)
		if pass_name.begins_with("<") or pass_name.begins_with(">") or pass_name.begins_with("vp_"):
			continue # Section markers and the viewport's own render time markers, not passes.
		var ns := rd.get_captured_timestamp_gpu_time(i + 1) - rd.get_captured_timestamp_gpu_time(i)
		gpu_passes[pass_name] = gpu_passes.get(pass_name, 0) + ns
	gpu_pass_frames += 1


# The passes that took the most GPU time in the stage, in ms per frame.
func _top_gpu_passes(p_count: int) -> Array:
	var list := []
	if gpu_pass_frames == 0:
		return list
	for pass_name in gpu_passes:
		list.push_back({"name": pass_name, "ms": gpu_passes[pass_name] / 1000000.0 / gpu_pass_frames})
	list.sort_custom(func(a, b): return a["ms"] > b["ms"])
	return list.slice(0, p_count)


func _summarize(p_stage: Dictionary, p_samples: Dictionary) -> Dictionary:
	var frame_avg := _average(p_samples["frame_ms"])
	var frame_p99 := _percentile(p_samples["frame_ms"], 0.99)
	return {
		"id": p_stage["id"],
		"diagnostic": p_stage.get("diagnostic", false),
		"title": p_stage["title"],
		"frames": p_samples["frame_ms"].size(),
		"fps_avg": 1000.0 / frame_avg if frame_avg > 0.0 else 0.0,
		"fps_1pct_low": 1000.0 / frame_p99 if frame_p99 > 0.0 else 0.0,
		"frame_ms_avg": frame_avg,
		# What the frame costs the busier of the two processors: the frame rate the hardware could reach,
		# independent of V-Sync and of the display's refresh rate.
		"cost_ms_avg": maxf(_average(p_samples["gpu_ms"]), _average(p_samples["cpu_ms"]) + _average(p_samples["process_ms"])),
		"frame_ms_p99": frame_p99,
		"render_cpu_ms_avg": _average(p_samples["cpu_ms"]),
		"render_gpu_ms_avg": _average(p_samples["gpu_ms"]),
		"process_ms_avg": _average(p_samples["process_ms"]),
		"draw_calls_avg": _average(p_samples["draw_calls"]),
		"shadow_draw_calls_avg": _average(p_samples["shadow_draw_calls"]),
		"shadow_primitives_avg": _average(p_samples["shadow_primitives"]),
		"gpu_passes": _top_gpu_passes(12),
		"objects_avg": _average(p_samples["objects"]),
		"primitives_avg": _average(p_samples["primitives"]),
		"video_mem_mib_max": _maximum(p_samples["video_mem"]) / 1048576.0,
		"texture_mem_mib_max": _maximum(p_samples["texture_mem"]) / 1048576.0,
		"buffer_mem_mib_max": _maximum(p_samples["buffer_mem"]) / 1048576.0,
	}


func _finish() -> void:
	finished = true
	# Main score: from the cost of a frame on the CPU and GPU, so V-Sync or a display limit cannot hide a difference.
	# The FPS score is what the screen actually showed.
	var log_cost := 0.0
	var log_fps := 0.0
	var scored := results.filter(func(r): return not r["diagnostic"])
	for r in scored:
		log_cost += log(1000.0 / maxf(r["cost_ms_avg"], 0.001))
		log_fps += log(maxf(r["fps_avg"], 0.001))
	var score := int(round(10.0 * exp(log_cost / maxi(scored.size(), 1))))
	var fps_score := int(round(10.0 * exp(log_fps / maxi(scored.size(), 1))))

	var info := {
		"engine": Engine.get_version_info()["string"],
		"engine_hash": str(Engine.get_version_info().get("hash", "")).left(7),
		"rendering_method": RenderingServer.get_current_rendering_method(),
		"rendering_driver": RenderingServer.get_current_rendering_driver_name(),
		"gpu": "%s (%s)" % [RenderingServer.get_video_adapter_name(), RenderingServer.get_video_adapter_vendor()],
		"os": "%s %s" % [OS.get_name(), OS.get_version()],
		"device": OS.get_model_name(),
		"resolution": "%dx%d" % [get_viewport().get_visible_rect().size.x, get_viewport().get_visible_rect().size.y],
		"score": score,
		"score_fps": fps_score,
		"bench_version": 6,
		"object_count": object_count,
		"worker_max_threads_setting": ProjectSettings.get_setting("threading/worker_pool/max_threads", -1),
		"cpu_threads": OS.get_processor_count(),
		"stages": results,
		"date": Time.get_datetime_string_from_system(),
	}

	var lines := PackedStringArray()
	lines.append("ИТОГ: %d баллов по времени CPU/GPU · %d по FPS на экране   (%s, %s)" % [score, fps_score, info["rendering_method"], info["engine"]])
	lines.append("%s · %s · %s · сборка %s" % [info["gpu"], info["device"], info["resolution"], info["engine_hash"]])
	lines.append("")
	lines.append("Стадия | FPS ср. | 1% low | кадр мс | CPU мс | скрипты мс | GPU мс | вызовов | полигонов (из них тени) | VRAM МиБ")
	for r in results:
		lines.append("%s\n    %.1f | %.1f | %.2f | %.2f | %.2f | %.2f | %.0f | %s | %.0f" % [
			r["title"], r["fps_avg"], r["fps_1pct_low"], r["frame_ms_avg"], r["render_cpu_ms_avg"], r["process_ms_avg"], r["render_gpu_ms_avg"], r["draw_calls_avg"], "%s (%s)" % [_format_count(r["primitives_avg"]), _format_count(r.get("shadow_primitives_avg", 0.0))], r["video_mem_mib_max"]])
	lines.append("")
	if not results.is_empty() and not results[0]["gpu_passes"].is_empty():
		lines.append("")
		lines.append("GPU по проходам, мс (--gpu-profile):")
		for r in results:
			var parts := []
			for p in r["gpu_passes"].slice(0, 7):
				parts.push_back("%s %.2f" % [p["name"], p["ms"]])
			lines.append("%s: %s" % [r["id"], " · ".join(parts)])
	results_text = "\n".join(lines)
	hud.text = results_text
	# Fit the scroll area to the screen, leaving room for the buttons.
	var screen := get_viewport().get_visible_rect().size
	results_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	results_scroll.custom_minimum_size = Vector2(min(hud.get_minimum_size().x + 24.0, screen.x - 40.0), min(hud.get_minimum_size().y, screen.y - 110.0))
	buttons.visible = true

	var stamp := Time.get_datetime_string_from_system().replace(":", "-")
	var path := "user://hikari_bench_%s_%s.json" % [info["rendering_method"], stamp]
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file:
		file.store_string(JSON.stringify(info, "\t"))
	if OS.has_feature("pc") and not OS.has_feature("editor"):
		# On a PC, also keep a copy next to the executable, where it is easy to find and send.
		var local_path := OS.get_executable_path().get_base_dir().path_join(path.get_file())
		var local_file := FileAccess.open(local_path, FileAccess.WRITE)
		if local_file:
			local_file.store_string(JSON.stringify(info, "\t"))
	print("HIKARI_BENCH_RESULT ", JSON.stringify(info))
	print("HIKARI_BENCH saved to ", ProjectSettings.globalize_path(path))
	if _bench_args().has("--exit"):
		get_tree().quit()


func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var panel := PanelContainer.new()
	panel.position = Vector2(12, 12)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0, 0, 0, 0.55)
	style.set_content_margin_all(10)
	panel.add_theme_stylebox_override("panel", style)
	layer.add_child(panel)
	# The results can be taller than the screen (profiles): they scroll, by dragging on phones.
	results_scroll = ScrollContainer.new()
	# Disabled modes make it grow with the text (during the run); the final results switch to scrolling.
	results_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	results_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(results_scroll)
	hud = Label.new()
	hud.add_theme_font_size_override("font_size", 18)
	results_scroll.add_child(hud)
	results_panel = panel

	# Live numbers while looking around the scene after the run (FPS, GPU time, triangles, draw calls).
	live_label = Label.new()
	live_label.add_theme_font_size_override("font_size", 18)
	live_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	live_label.add_theme_constant_override("shadow_offset_x", 1)
	live_label.add_theme_constant_override("shadow_offset_y", 1)
	live_label.position = Vector2(16, 12)
	live_label.visible = false
	layer.add_child(live_label)

	# Shown when the run is over.
	buttons = HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 12)
	buttons.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT, Control.PRESET_MODE_MINSIZE, 16)
	buttons.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	buttons.grow_vertical = Control.GROW_DIRECTION_BEGIN
	buttons.visible = false
	layer.add_child(buttons)
	var look := _add_button("Осмотреть сцену")
	look.pressed.connect(_toggle_free_camera)
	results_button = _add_button("Скрыть результаты")
	results_button.visible = false
	results_button.pressed.connect(func():
		results_panel.visible = not results_panel.visible
		results_button.text = "Скрыть результаты" if results_panel.visible else "Результаты")
	resolution_button = _add_button("3D: 100%")
	resolution_button.visible = false
	resolution_button.pressed.connect(_toggle_resolution)
	fx_view_button = _add_button(FX_DEBUG_VIEWS[0])
	fx_view_button.visible = false
	fx_view_button.pressed.connect(_cycle_fx_view)
	time_button = _add_button("Время 16:30")
	time_button.visible = false
	time_button.pressed.connect(_cycle_time)
	var again := _add_button("Заново")
	again.pressed.connect(func(): get_tree().reload_current_scene())


# Cycles the time of day of the atmosphere stage (free camera, after the run): afternoon, sunset, dusk, morning, noon.
func _cycle_time() -> void:
	if atmosphere_node == null:
		return
	var index := (TIMES.find(atmosphere_node.time_of_day) + 1) % TIMES.size()
	atmosphere_node.time_of_day = TIMES[index]
	var hours := int(TIMES[index])
	time_button.text = "Время %02d:%02d" % [hours, int(round((TIMES[index] - hours) * 60.0))]


func _add_button(p_text: String) -> Button:
	var button := Button.new()
	button.text = p_text
	button.custom_minimum_size = Vector2(200, 64)
	button.add_theme_font_size_override("font_size", 22)
	button.focus_mode = Control.FOCUS_NONE
	buttons.add_child(button)
	return button


# --- Free camera ------------------------------------------------------------------------------------------

func _toggle_free_camera() -> void:
	free_camera = not free_camera
	results_button.visible = free_camera
	resolution_button.visible = free_camera
	fx_view_button.visible = free_camera and RenderingServer.get_current_rendering_method() == "hikari"
	time_button.visible = free_camera and atmosphere_node != null
	_update_resolution_button()
	if free_camera:
		# Start from where the scripted camera is.
		var offset := camera.position - orbit_target
		orbit_distance = offset.length()
		orbit_yaw = atan2(offset.x, offset.z)
		orbit_pitch = -asin(clampf(offset.y / orbit_distance, -1.0, 1.0))
		results_panel.visible = false
		results_button.text = "Результаты"
	else:
		results_panel.visible = true
		hud.text = results_text
	(buttons.get_child(0) as Button).text = "Камера по кругу" if free_camera else "Осмотреть сцену"


# Next Hikari debug view of the effect buffers (depth, normals, roughness, Hi-Z, velocity), then back to the image.
func _cycle_fx_view() -> void:
	var view := (int(ProjectSettings.get_setting("rendering/hikari/effects/debug_view", 0)) + 1) % FX_DEBUG_VIEWS.size()
	ProjectSettings.set_setting("rendering/hikari/effects/debug_view", view)
	ProjectSettings.set_setting("rendering/hikari/effects/debug_hiz_level", 1)
	fx_view_button.text = FX_DEBUG_VIEWS[view]


func _toggle_resolution() -> void:
	get_viewport().scaling_3d_scale = 0.67 if get_viewport().scaling_3d_scale >= 0.99 else 1.0
	_update_resolution_button()


# Shows the current 3D render scale.
func _update_resolution_button() -> void:
	resolution_button.text = "3D: %d%%" % roundi(get_viewport().scaling_3d_scale * 100.0)


func _update_free_camera() -> void:
	# Keys: WASD move the target in the view plane, Q/E down/up, +/- zoom.
	var dt := get_process_delta_time()
	var move := Vector3.ZERO
	if Input.is_key_pressed(KEY_W): move.z -= 1.0
	if Input.is_key_pressed(KEY_S): move.z += 1.0
	if Input.is_key_pressed(KEY_A): move.x -= 1.0
	if Input.is_key_pressed(KEY_D): move.x += 1.0
	if Input.is_key_pressed(KEY_Q): move.y -= 1.0
	if Input.is_key_pressed(KEY_E): move.y += 1.0
	if move != Vector3.ZERO:
		var flat := Basis(Vector3.UP, orbit_yaw)
		orbit_target += flat * move * maxf(orbit_distance, 1.0) * dt
	if Input.is_key_pressed(KEY_EQUAL) or Input.is_key_pressed(KEY_KP_ADD): _zoom(1.0 - dt * 1.5)
	if Input.is_key_pressed(KEY_MINUS) or Input.is_key_pressed(KEY_KP_SUBTRACT): _zoom(1.0 + dt * 1.5)

	orbit_pitch = clampf(orbit_pitch, -1.5, 1.5)
	# Keep the camera above the ground.
	var lowest := 0.15
	if orbit_target.y - sin(orbit_pitch) * orbit_distance < lowest:
		orbit_pitch = asin(clampf((orbit_target.y - lowest) / orbit_distance, -1.0, 1.0))
	var direction := Basis(Vector3.UP, orbit_yaw) * Basis(Vector3.RIGHT, orbit_pitch) * Vector3(0, 0, 1)
	camera.position = orbit_target + direction * orbit_distance
	camera.look_at(orbit_target)


func _zoom(p_factor: float) -> void:
	orbit_distance = clampf(orbit_distance * p_factor, 0.3, 80.0)


func _rotate(p_relative: Vector2) -> void:
	orbit_yaw -= p_relative.x * 0.006
	orbit_pitch -= p_relative.y * 0.006


func _pan(p_relative: Vector2) -> void:
	var scale := orbit_distance * 0.0015
	orbit_target += camera.global_basis * Vector3(-p_relative.x * scale, p_relative.y * scale, 0.0)


func _unhandled_input(p_event: InputEvent) -> void:
	if not free_camera:
		return
	# Touch: one finger rotates; two fingers pinch to zoom and move together to pan.
	if p_event is InputEventScreenTouch:
		if p_event.pressed:
			touches[p_event.index] = p_event.position
		else:
			touches.erase(p_event.index)
		return
	if p_event is InputEventScreenDrag:
		if touches.size() >= 2 and touches.has(p_event.index):
			var other_index: int = touches.keys()[0] if touches.keys()[0] != p_event.index else touches.keys()[1]
			var other: Vector2 = touches[other_index]
			var before: float = (touches[p_event.index] as Vector2).distance_to(other)
			var after: float = p_event.position.distance_to(other)
			if before > 1.0 and after > 1.0:
				_zoom(before / after)
			_pan(p_event.relative * 0.5)
		else:
			_rotate(p_event.relative)
		touches[p_event.index] = p_event.position
		return
	# Mouse events made from touches were handled above.
	if p_event is InputEventMouse and p_event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if p_event is InputEventMouseMotion:
		if p_event.button_mask & MOUSE_BUTTON_MASK_LEFT:
			_rotate(p_event.relative)
		elif p_event.button_mask & (MOUSE_BUTTON_MASK_RIGHT | MOUSE_BUTTON_MASK_MIDDLE):
			_pan(p_event.relative)
	elif p_event is InputEventMouseButton and p_event.pressed:
		if p_event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_zoom(0.9)
		elif p_event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_zoom(1.1)
	elif p_event is InputEventMagnifyGesture:
		_zoom(1.0 / maxf(p_event.factor, 0.01))
	elif p_event is InputEventPanGesture:
		_rotate(p_event.delta * 8.0)


# Triangles drawn in a frame (all passes, shadows included), as "850 тыс" or "3.4 млн".
func _format_count(p_value: float) -> String:
	if p_value >= 1000000.0:
		return "%.1f млн" % (p_value / 1000000.0)
	if p_value >= 1000.0:
		return "%.0f тыс" % (p_value / 1000.0)
	return "%.0f" % p_value
