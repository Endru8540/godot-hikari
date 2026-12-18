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
	{"id": "fx_gi_vertex", "title": "FX-7. (эффекты) GI по вершинам (дешевле)", "diagnostic": true},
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

# W-1: a big streamed world (HikariWorld + BenchWorld), with --world instead of the arena stages.
const WORLD_STAGES := [
	{"id": "world_load", "title": "W-1. Мир: загрузка старта (персонаж стоит)", "diagnostic": false},
	{"id": "world_walk", "title": "W-1. Мир: персонаж бежит (управление, анимации, трава), бег и спринт", "diagnostic": false},
	{"id": "world_ride", "title": "W-1. Мир: езда, 22 м/с", "diagnostic": false},
	{"id": "world_fly", "title": "W-1. Мир: полёт над лесами и горами, 70 м/с, 120 м", "diagnostic": false},
	{"id": "world_far", "title": "W-1. Мир: телепорт на 12 км (сдвиг начала координат), персонаж бежит", "diagnostic": false},
	# W-2 breakdown: one fixed view, one thing switched off per stage; the difference to the first is its cost.
	{"id": "world_diag_base", "title": "W-2 разбор. Луг у леса, всё включено", "diagnostic": true},
	{"id": "world_diag_no_grass", "title": "W-2 разбор. …без травы и цветов", "diagnostic": true},
	{"id": "world_diag_no_plants", "title": "W-2 разбор. …без деревьев, кустов и камней", "diagnostic": true},
	{"id": "world_diag_no_shadows", "title": "W-2 разбор. …без теней солнца", "diagnostic": true},
	{"id": "world_diag_plain_ground", "title": "W-2 разбор. …земля без текстур (цвет вершин)", "diagnostic": true},
	{"id": "world_diag_pt_hybrid", "title": "W-2 разбор. …path tracing: гибрид (1/4 разрешения)", "diagnostic": true},
	{"id": "world_diag_pt_pure", "title": "W-2 разбор. …path tracing: чистый (1/4 разрешения)", "diagnostic": true},
	{"id": "world_diag_fly", "title": "W-2 разбор. Вид сверху (120 м), всё включено", "diagnostic": true},
	{"id": "world_diag_fly_no_plants", "title": "W-2 разбор. Вид сверху без деревьев", "diagnostic": true},
	{"id": "world_diag_fly_plain_ground", "title": "W-2 разбор. Вид сверху, земля без текстур", "diagnostic": true},
]
const WORLD_DIAG_SPOT := Vector3(150.0, 0.0, 430.0) # A meadow at the edge of a forest, path and rocks in view.
const WORLD_START := Vector3(40.0, 0.0, 40.0) # Absolute start of the paths.
var world_mode := false
var world_node: HikariWorld
var world_source: BenchWorld
var world_path_origin := Vector3.ZERO # Absolute start of the current stage's path.
var world_speed := 0.0
var world_height := 1.7
var world_pitch := -0.08
var world_wait_settled := false
var world_wait_time := 0.0
var world_built_at_start := 0
var world_cam_height := 0.0 # Smoothed ground height under the camera.
# The playable character (BenchPlayer), its camera, input and the grass around it.
var player: BenchPlayer
var player_rig: BenchCameraRig
var player_input: BenchInput
var grass_node: BenchGrass
var player_active := false # The player and its camera run (bot stages, play mode).
var play_mode := false # After the run: the user plays.
var play_button: Button
var play_exit_button: Button
var bot_jump_tick := 0
var terrain_shader: Shader # The textured terrain shader, while a breakdown stage shows plain ground.
var play_settings_button: Button
var screen_scale := 1.0 # Share of the screen resolution everything (3D, post processing, interface) is drawn at.
var quality_preset := 2
const QUALITY_PRESETS := ["Низкое", "Среднее", "Высокое", "Максимум"]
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
var settings_button: Button
var settings_panel: PanelContainer
var settings_list: VBoxContainer
var settings_touches := {} # Touches that began on the settings panel (they do not move the camera).
var gpu_smoothed := 0.0
var water_node: HikariWater
var gi_node: HikariGI
var grade_node: HikariGrade
const DYNAMIC_RESOLUTION_MIN := 0.5
var dynamic_resolution := true
var dynamic_resolution_max := 0.67
var _dyn_gpu := 0.0
var _dyn_peak := 0.0
var _dyn_time := 0.0
var dof_attributes: CameraAttributesPractical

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
	if world_mode:
		# The world is played, not only measured: frames paced to the display (Swappy on Android picks a steady 30,
		# 40, 60... and the refresh rate), instead of uneven uncapped frames that make movement stutter. The GPU
		# times are measured all the same.
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED)
	viewport_rid = get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(viewport_rid, true)

	_build_hud()
	_build_world()
	_build_characters()
	if world_mode:
		stages = WORLD_STAGES.duplicate()
		_build_streamed_world()
	else:
		_build_lights()
		_build_objects()
	only_stage = mini(only_stage, stages.size())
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
		elif arg == "--world":
			world_mode = true
		elif arg == "--fx-shelved":
			stages.append_array(FX_SHELVED_STAGES)
		elif arg.begins_with("--stage="):
			only_stage = maxi(arg.trim_prefix("--stage=").to_int(), 0) # Clamped to the stages once all options are read.
		elif arg.begins_with("--objects="):
			object_count = maxi(0, arg.trim_prefix("--objects=").to_int())
		elif arg.begins_with("--res="):
			var size := arg.trim_prefix("--res=").split("x")
			if size.size() == 2:
				DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
				DisplayServer.window_set_size(Vector2i(size[0].to_int(), size[1].to_int()))
				get_window().move_to_center()


# --- Scene -------------------------------------------------------------------------------------------------

# The streamed world (W-1), set up like a game would: physical sky and time of day, cascaded sun shadows, TAA, 3D at
# 0.67 with FSR, colour grade. One character runs ahead of the camera on the ground stages.
func _build_streamed_world() -> void:
	ground.visible = false
	camera.far = 5000.0
	camera.near = 0.1
	var sky_material := ShaderMaterial.new()
	sky_material.shader = load("res://hikari_toon/hikari_sky.gdshader")
	env.sky.sky_material = sky_material
	env.ambient_light_energy = 1.0
	atmosphere_node = HikariAtmosphere.new()
	atmosphere_node.sun = sun
	atmosphere_node.world_environment = world_env_node
	atmosphere_node.time_of_day = 10.5
	atmosphere_node.haze = 1.0
	atmosphere_node.haze_distance = 3500.0 # Kilometres of view: the horizon softens, the land keeps its colour.
	atmosphere_node.haze_floor = -80.0 # Under the lowest valley (they filled with fog at 0).
	add_child(atmosphere_node)
	grade_node = HikariGrade.new()
	grade_node.world_environment = world_env_node
	atmosphere_node.grade = grade_node
	add_child(grade_node)
	var para := HikariPara.new()
	para.sun = sun
	add_child(para)
	ProjectSettings.set_setting("rendering/hikari/post/vignette", 0.15)
	# High-key anime exposure with a soft wide bloom (G-7: Genshin-like airy light; shadows stay lifted).
	env.tonemap_exposure = 1.18
	env.glow_intensity = 1.2
	env.glow_bloom = 0.12
	env.glow_hdr_threshold = 0.85
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 120.0
	var vp := get_viewport()
	vp.use_taa = true
	vp.msaa_3d = Viewport.MSAA_DISABLED
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR
	vp.scaling_3d_scale = 0.67
	for i in characters.size():
		characters[i].visible = i == 0
	time_button.text = "Время %02d:%02d" % [int(atmosphere_node.time_of_day), int(fmod(atmosphere_node.time_of_day, 1.0) * 60.0)]
	world_source = BenchWorld.new()
	world_node = HikariWorld.new()
	world_node.source = world_source
	world_node.focus = camera
	world_node.origin_shifted.connect(func(offset: Vector3): orbit_target -= offset)
	add_child(world_node)
	var ambient := BenchAmbient.new()
	ambient.name = "Ambient"
	ambient.world = world_source
	ambient.world_node = world_node
	ambient.camera = camera
	ambient.atmosphere = atmosphere_node
	add_child(ambient)
	var lakes := BenchWater.new()
	lakes.name = "Lakes"
	lakes.world = world_node
	lakes.level = BenchWorld.WATER_LEVEL
	add_child(lakes)
	water_node = lakes # The water settings work on it.
	grass_node = BenchGrass.new()
	grass_node.world = world_node
	grass_node.source = world_source
	grass_node.focus = camera
	add_child(grass_node)
	for character in characters:
		character.visible = false
	# Physics interpolation: the player moves on the 60 Hz physics tick, frames come at another rate; interpolated,
	# its motion is even in every frame (uninterpolated, it advanced 0, 1 or 2 ticks per frame: a stutter that felt
	# like the speed dropping). Everything else here moves per frame, so it is not interpolated.
	get_tree().physics_interpolation = true
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	player = BenchPlayer.new()
	player.world = world_node
	player.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_ON
	add_child(player)
	player.visual.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	player.teleport(world_node.to_global_position(Vector3(WORLD_START.x, world_source.height_at(WORLD_START.x, WORLD_START.z) + 0.05, WORLD_START.z)))
	player_rig = BenchCameraRig.new()
	player_rig.target = player
	player_rig.world = world_node
	player_rig.camera = camera
	player.camera_rig = player_rig
	add_child(player_rig)
	player_input = BenchInput.new()
	buttons.get_parent().add_child(player_input) # The HUD's canvas layer.
	_set_player_active(false)


# The player and its camera on (bot stages, play mode) or off (camera paths); the world and grass follow whichever
# moves the view.
func _set_player_active(p_active: bool) -> void:
	player_active = p_active
	player.visible = p_active
	player.visual.visible = p_active
	player.process_mode = Node.PROCESS_MODE_INHERIT if p_active else Node.PROCESS_MODE_DISABLED
	player_rig.process_mode = player.process_mode
	world_node.focus = player if p_active else camera
	grass_node.focus = player if p_active else camera
	player_input.visible = p_active and play_mode
	BenchInput.bot = not play_mode
	BenchInput.bot_move = Vector2.ZERO
	BenchInput.bot_sprint = false
	BenchInput.reset()


# Puts the player on the ground at an absolute point, the camera behind it, the bot in charge.
func _player_stage(p_start: Vector3) -> void:
	_set_player_active(true)
	player.teleport(world_node.to_global_position(Vector3(p_start.x, world_source.height_at(p_start.x, p_start.z) + 0.05, p_start.z)))
	player_rig.snap()
	bot_jump_tick = 0


# The bot: runs along a slowly winding line, sprints now and then, jumps every few seconds (the real controller,
# physics, animations and grass, as a player would drive them).
func _drive_bot() -> void:
	if world_wait_settled or stage_index < 0 or stages[stage_index]["id"] == "world_load" or stages[stage_index]["id"].begins_with("world_diag"):
		BenchInput.bot_move = Vector2.ZERO
		BenchInput.bot_sprint = false
		return
	var t := stage_time
	BenchInput.bot_move = Vector2(0.25 * sin(t * 0.13), -1.0)
	if OS.get_environment("BENCH_DEBUG_BOT") != "" and int(t * 2.0) != int((t - get_process_delta_time()) * 2.0):
		var to_cam := camera.global_position - player.global_position
		print("BOT t %.1f pos %s v %s hs %.2f facing %.2f cam_dir %s anim %s x%.2f floor %s" % [t, world_node.to_absolute(player.global_position).snapped(Vector3.ONE * 0.1), player.velocity.snapped(Vector3.ONE * 0.1), player.horizontal_speed, player._facing, Vector2(to_cam.x, to_cam.z).normalized().snapped(Vector2.ONE * 0.01), player._current, player._animation.speed_scale, player.is_on_floor()])
	BenchInput.bot_sprint = fmod(t, 12.0) > 7.0
	var tick := int(t / 5.0)
	if tick != bot_jump_tick:
		bot_jump_tick = tick
		BenchInput.press_jump()
	elif BenchInput.jump_held and fmod(t, 5.0) > 0.3:
		BenchInput.release_jump()


# The game's own settings (world mode): quality, screen, controls.
func _fill_game_settings() -> void:
	_settings_section("Игра: качество и экран")
	_settings_choice("Пресет качества", "Набор настроек ниже разом. Низкое — для слабых телефонов, Максимум — для ПК.", QUALITY_PRESETS,
			func(): return quality_preset, _choose_quality_preset)
	_settings_choice("Разрешение экрана", "В каком разрешении рисуется весь кадр: 3D, постобработка и интерфейс (на телефоне 85% почти не заметно, а постобработка дешевле на треть).", ["100%", "90%", "85%", "75%"],
			func(): return [1.0, 0.9, 0.85, 0.75].find(screen_scale), func(v): _set_screen_scale([1.0, 0.9, 0.85, 0.75][v]))
	_settings_choice("Ограничение FPS", "Ровные 30 бережнее к батарее и нагреву; 60 — плавнее, если телефон тянет.", ["30", "40", "60", "Без ограничения"],
			func(): return [30, 40, 60, 0].find(Engine.max_fps) if [30, 40, 60, 0].has(Engine.max_fps) else 3,
			func(v): Engine.max_fps = [30, 40, 60, 0][v])
	_settings_toggle("Плавные кадры (V-Sync)", "Кадры в такт экрану (на Android — Swappy: ровные 30/40/60/120). Без него FPS выше, но кадры неровные и движение дёргается.",
			func(): return DisplayServer.window_get_vsync_mode() == DisplayServer.VSYNC_ENABLED,
			func(v): DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if v else (DisplayServer.VSYNC_MAILBOX if OS.get_name() == "Android" else DisplayServer.VSYNC_DISABLED)))
	_settings_toggle("Динамическое разрешение", "Когда видеокарта не успевает в кадр, 3D-картинка чуть снижает разрешение (TAA и FSR это прячут) и возвращает его, когда запас появился. Убирает провалы FPS в тяжёлых местах.",
			func(): return dynamic_resolution, _set_dynamic_resolution)
	_settings_toggle("Показывать FPS", "Строка с FPS, временем GPU и состоянием мира вверху экрана.",
			func(): return live_label.modulate.a > 0.5, func(v): live_label.modulate.a = 1.0 if v else 0.0)
	_settings_section("Управление")
	_settings_slider("Чувствительность камеры", "Скорость поворота камеры пальцем и мышью.", 0.3, 2.5, 0.05,
			func(): return BenchInput.sensitivity, func(v): BenchInput.sensitivity = v, func(v): return "%.2f" % v)
	_settings_toggle("Инверсия по вертикали", "Палец вверх — камера вниз.",
			func(): return BenchInput.invert_y, func(v): BenchInput.invert_y = v)
	_settings_slider("Расстояние камеры", "Как далеко камера за персонажем.", 2.5, 7.0, 0.1,
			func(): return player_rig.distance, func(v): player_rig.distance = v, func(v): return "%.1f м" % v)
	_settings_toggle("Вибрация", "Отклик кнопок прыжка и бега.",
			func(): return BenchInput.vibration, func(v): BenchInput.vibration = v)


# Quality presets of the world (settings): resolution, shadows, grass, view distance, effects.
func _apply_quality_preset(p_preset: int) -> void:
	quality_preset = p_preset
	var vp := get_viewport()
	#                  screen  3D    shadows grass  radius view   detail glow  rays
	var table := [
		[0.75, 0.75, 60.0, 0.5, 0, 2500.0, 1.4, false, false],
		[0.85, 0.75, 90.0, 0.75, 0, 3500.0, 1.5, true, false],
		[1.0, 0.67, 120.0, 1.0, 0, 4000.0, 1.6, true, true],
		[1.0, 1.0, 160.0, 1.0, 2, 6000.0, 2.0, true, true],
	]
	var row: Array = table[p_preset]
	_set_screen_scale(row[0])
	vp.scaling_3d_scale = row[1]
	dynamic_resolution_max = row[1]
	sun.directional_shadow_max_distance = row[2]
	grass_node.configure([2, 2, 3][row[4]], [3, 4, 5][row[4]], row[3])
	world_node.view_distance = row[5]
	camera.far = row[5] + 1000.0
	world_node.split_factor = row[6]
	env.glow_enabled = row[7]
	ProjectSettings.set_setting("rendering/hikari/effects/sun_rays/enabled", row[8])
	_update_resolution_button()


# Dynamic resolution (play and scene viewing; the measured stages keep fixed settings): when the GPU nears the frame
# budget, the 3D resolution steps down a little (TAA and FSR hide it), and back up when there is room. A frame over
# budget under V-Sync waits for the next refresh (33 -> 67 ms at 30 FPS), which is the stutter; this keeps the GPU
# under the budget instead.
func _update_dynamic_resolution(p_delta: float) -> void:
	if not dynamic_resolution or not world_mode:
		return
	var gpu := RenderingServer.viewport_get_measured_render_time_gpu(viewport_rid)
	if gpu <= 0.0:
		return
	_dyn_gpu = lerpf(_dyn_gpu, gpu, clampf(p_delta * 4.0, 0.0, 1.0))
	_dyn_peak = maxf(_dyn_peak * exp(-p_delta * 2.0), gpu)
	_dyn_time += p_delta
	if _dyn_time < 0.35:
		return
	_dyn_time = 0.0
	var budget := 1000.0 / float(Engine.max_fps if Engine.max_fps > 0 else 30)
	var target := budget * 0.82
	var vp := get_viewport()
	var new_scale := vp.scaling_3d_scale
	var gpu_load := maxf(_dyn_gpu, _dyn_peak * 0.92)
	if gpu_load > target:
		new_scale -= clampf((gpu_load / target - 1.0) * 0.6, 0.02, 0.08)
	elif gpu_load < target * 0.78:
		new_scale += 0.02
	new_scale = clampf(new_scale, DYNAMIC_RESOLUTION_MIN, dynamic_resolution_max)
	if absf(new_scale - vp.scaling_3d_scale) > 0.001:
		vp.scaling_3d_scale = new_scale


func _set_dynamic_resolution(p_on: bool) -> void:
	dynamic_resolution = p_on
	if not p_on:
		get_viewport().scaling_3d_scale = dynamic_resolution_max


func _choose_quality_preset(p_preset: int) -> void:
	_apply_quality_preset(p_preset)
	_fill_settings() # The other settings show the preset's values.


# Draws the whole frame (3D, post processing, interface) at a share of the screen resolution, stretched to the screen
# at the end: the tonemap and TAA work per pixel at the output size, so this is where they get cheaper.
func _set_screen_scale(p_scale: float) -> void:
	screen_scale = p_scale
	var window := get_window()
	if p_scale >= 0.999:
		window.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	else:
		window.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
		window.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
		window.content_scale_size = Vector2i(Vector2(window.size) * p_scale)
	# The settings panel was laid out for the old size.
	if settings_panel:
		var was_visible := settings_panel.visible
		settings_panel.queue_free()
		settings_panel = null
		if was_visible:
			_build_settings_panel()
			settings_panel.visible = true
			_fill_settings()


# Breakdown stages: everything back on before switching off the next thing.
func _diag_reset() -> void:
	grass_node.visible = grass_node.density > 0.0
	_set_plants_visible(true)
	sun.shadow_enabled = true
	_set_plain_ground(false)
	ProjectSettings.set_setting("rendering/hikari/effects/path_tracing/mode", 0)


func _set_plants_visible(p_visible: bool) -> void:
	for node in world_node.find_children("*", "MultiMeshInstance3D", true, false):
		(node as Node3D).visible = p_visible


func _set_plain_ground(p_plain: bool) -> void:
	var material: ShaderMaterial = world_source.nature.materials.terrain
	if terrain_shader == null:
		terrain_shader = material.shader
	if p_plain:
		var plain := Shader.new()
		plain.code = "shader_type spatial;\nrender_mode cull_disabled, specular_disabled;\nvoid fragment() { ALBEDO = pow(COLOR.rgb, vec3(2.2)); ROUGHNESS = 1.0; }\n"
		material.shader = plain
	else:
		material.shader = terrain_shader


# After the run: walk around the world yourself (joystick and buttons on a phone; WASD, Space, Shift, mouse on a PC).
func _toggle_play() -> void:
	play_mode = not play_mode
	if play_mode:
		# Start where the free camera looks, or a few metres ahead of the camera.
		var at := world_node.to_absolute(orbit_target if free_camera else camera.position - camera.global_basis.z * 6.0)
		if free_camera:
			_toggle_free_camera()
		_set_player_active(true)
		player.teleport(world_node.to_global_position(Vector3(at.x, world_source.height_at(at.x, at.z) + 0.3, at.z)))
		player_rig.snap()
		results_panel.visible = false
		buttons.visible = false
		play_exit_button.visible = true
		play_settings_button.visible = true
	else:
		orbit_target = player.global_position + Vector3(0, 1.0, 0)
		_set_player_active(false)
		buttons.visible = true
		play_exit_button.visible = false
		play_settings_button.visible = false
		if settings_panel and settings_panel.visible:
			_toggle_settings()
		_toggle_free_camera()


func _world_path(p_start: Vector3, p_speed: float, p_height: float, p_pitch: float) -> void:
	world_path_origin = p_start
	world_speed = p_speed
	world_height = p_height
	world_pitch = p_pitch
	world_wait_time = 0.0
	world_cam_height = -INF
	_animate_world_camera()


# Absolute position along the stage's path: mostly straight, slowly winding, the same on every run.
func _world_path_at(p_time: float) -> Vector3:
	var distance := p_time * world_speed
	return world_path_origin + Vector3(distance * 0.3 + 120.0 * sin(distance / 600.0), 0.0, distance)


func _animate_world_camera() -> void:
	var t := maxf(stage_time, 0.0)
	var a := _world_path_at(t)
	var ahead := _world_path_at(t + 2.0) if world_speed > 0.0 else a + Vector3(0, 0, 10)
	var ground_h := world_source.height_at(a.x, a.z)
	if world_speed > 30.0:
		# Flying: follow the terrain loosely (the highest ground a little ahead), not every bump.
		ground_h = maxf(ground_h, world_source.height_at(ahead.x, ahead.z))
	world_cam_height = ground_h if world_cam_height == -INF else lerpf(world_cam_height, ground_h, clampf(get_process_delta_time() * (1.5 if world_speed > 30.0 else 8.0), 0.0, 1.0))
	var cam_abs := Vector3(a.x, world_cam_height + world_height, a.z)
	camera.position = world_node.to_global_position(cam_abs)
	var forward := Vector3(ahead.x - a.x, 0.0, ahead.z - a.z).normalized()
	camera.basis = Basis.looking_at(forward.rotated(forward.cross(Vector3.UP).normalized(), world_pitch) if forward != Vector3.ZERO else Vector3.FORWARD, Vector3.UP)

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
	if stage_started and world_mode and stage_index >= 0 and stage_index < stages.size():
		# Streaming over the stage: nodes built, the longest main-thread attach, the world's node count.
		var entry: Dictionary = stages[stage_index].duplicate()
		entry["title"] += " [узлов %d, чанков %d, построено %d, вставка до %.1f мс, сдвигов %d]" % [world_node.stats.nodes, world_node.stats.chunks, world_node.stats.built - world_built_at_start, world_node.stats.attach_ms_max, world_node.stats.shifts]
		stages[stage_index] = entry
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
	if world_mode:
		world_built_at_start = world_node.stats.built
		world_node.stats.attach_ms_max = 0.0
		world_node.set("_attach_ms_max", 0.0)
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
			water_node = BenchLake.build_water(self)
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
			var para := HikariPara.new()
			para.sun = sun
			add_child(para)
			var grade := HikariGrade.new()
			add_child(grade)
			grade_node = grade
			grade.world_environment = world_env_node
			if atmosphere_node:
				atmosphere_node.grade = grade
			ProjectSettings.set_setting("rendering/hikari/post/vignette", 0.18)
			ProjectSettings.set_setting("rendering/hikari/post/grain", 0.12)
		"world_load":
			_player_stage(WORLD_START)
			world_wait_time = 0.0
			world_wait_settled = true
		"world_walk":
			pass # The player stands where the load left it; the bot starts running.
		"world_ride":
			_set_player_active(false)
			_world_path(WORLD_START + Vector3(0, 0, 600), 22.0, 3.0, -0.1)
		"world_fly":
			_world_path(WORLD_START + Vector3(0, 0, -900), 70.0, 120.0, -0.28)
		"world_far":
			_player_stage(WORLD_START + Vector3(12000.0, 0.0, 3000.0))
			world_wait_time = 0.0
			world_wait_settled = true
		"world_diag_base":
			_diag_reset()
			_player_stage(WORLD_DIAG_SPOT)
			player_rig.yaw_target = -150.0 # Towards the forest and the path.
			player_rig.snap()
			world_wait_time = 0.0
			world_wait_settled = true
		"world_diag_no_grass":
			_diag_reset()
			grass_node.visible = false
		"world_diag_no_plants":
			_diag_reset()
			_set_plants_visible(false)
		"world_diag_no_shadows":
			_diag_reset()
			sun.shadow_enabled = false
		"world_diag_plain_ground":
			_diag_reset()
			_set_plain_ground(true)
		"world_diag_pt_hybrid":
			_diag_reset()
			ProjectSettings.set_setting("rendering/hikari/effects/path_tracing/resolution_divisor", 4)
			ProjectSettings.set_setting("rendering/hikari/effects/path_tracing/mode", 1)
		"world_diag_pt_pure":
			_diag_reset()
			ProjectSettings.set_setting("rendering/hikari/effects/path_tracing/resolution_divisor", 4)
			ProjectSettings.set_setting("rendering/hikari/effects/path_tracing/mode", 2)
		"world_diag_fly":
			_diag_reset()
			_set_player_active(false)
			_world_path(WORLD_START + Vector3(0, 0, -900), 0.0, 120.0, -0.28)
			world_wait_time = 0.0
			world_wait_settled = true
		"world_diag_fly_no_plants":
			_diag_reset()
			_set_plants_visible(false)
		"world_diag_fly_plain_ground":
			_diag_reset()
			_set_plain_ground(true)
		"fx_gi":
			ProjectSettings.set_setting("rendering/hikari/gi/per_vertex", false) # Per pixel here, whatever the platform default.
			_bake_gi()
		"fx_gi_vertex":
			ProjectSettings.set_setting("rendering/hikari/gi/per_vertex", true)
		"fx_motion_blur":
			ProjectSettings.set_setting("rendering/hikari/gi/per_vertex", false)
			ProjectSettings.set_setting("rendering/hikari/post/motion_blur", 0.5)
		"fx_dof":
			# As in a character close-up: the characters sharp, the field behind them soft.
			var attributes := CameraAttributesPractical.new()
			attributes.dof_blur_far_enabled = true
			attributes.dof_blur_far_distance = 10.0
			attributes.dof_blur_far_transition = 8.0
			attributes.dof_blur_amount = 0.08
			camera.attributes = attributes
			dof_attributes = attributes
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
	gi_node = gi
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
		_update_dynamic_resolution(p_delta)
		live_label.visible = not results_panel.visible
		if live_label.visible:
			# GPU time smoothed over about half a second, so a change of a setting reads as a steady number.
			gpu_smoothed = lerpf(gpu_smoothed, RenderingServer.viewport_get_measured_render_time_gpu(viewport_rid), clampf(p_delta * 4.0, 0.0, 1.0))
			live_label.text = "FPS %.0f · GPU %.2f мс · 3D %d%% · полигонов %s (тени %s) · вызовов %d" % [
				Engine.get_frames_per_second(), gpu_smoothed, roundi(get_viewport().scaling_3d_scale * 100.0),
				_format_count(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)),
				_format_count(RenderingServer.viewport_get_render_info(viewport_rid, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_SHADOW, RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME)),
				Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)]
			if world_mode:
				live_label.text += "\nМир: узлов %d · чанков %d · строится %d · очередь %d · начало координат %.0f, %.0f км" % [world_node.stats.nodes, world_node.stats.chunks, world_node.stats.building, world_node.stats.queued, world_node.origin.x / 1000.0, world_node.origin.z / 1000.0]
		return

	if world_wait_settled:
		# The stage waits until everything around the camera is loaded, and records how long that took.
		world_wait_time += p_delta
		if world_node.is_settled() and world_wait_time > 0.3:
			world_wait_settled = false
			var entry: Dictionary = stages[stage_index].duplicate()
			entry["title"] += " (загрузка %.1f с)" % world_wait_time
			stages[stage_index] = entry
		hud.text = "%s\nзагрузка мира %.1f с · узлов %d · строится %d · в очереди %d" % [stages[stage_index]["title"], world_wait_time, world_node.stats.nodes, world_node.stats.building, world_node.stats.queued]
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
	elif world_mode and player_active:
		if not play_mode:
			_drive_bot()
	elif world_mode:
		_animate_world_camera()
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
	if world_mode:
		_diag_reset() # The last breakdown stage turns ground textures off: back to the full look for play.
		_set_player_active(false)
		play_button.visible = true
		play_exit_button = Button.new()
		play_exit_button.text = "Выйти из игры"
		play_exit_button.custom_minimum_size = Vector2(180, 56)
		play_exit_button.add_theme_font_size_override("font_size", 20)
		play_exit_button.focus_mode = Control.FOCUS_NONE
		play_exit_button.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP, Control.PRESET_MODE_MINSIZE, 12)
		play_exit_button.visible = false
		play_exit_button.pressed.connect(_toggle_play)
		buttons.get_parent().add_child(play_exit_button)
		play_settings_button = Button.new()
		play_settings_button.text = "Настройки"
		play_settings_button.custom_minimum_size = Vector2(160, 56)
		play_settings_button.add_theme_font_size_override("font_size", 20)
		play_settings_button.focus_mode = Control.FOCUS_NONE
		play_settings_button.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 12)
		play_settings_button.visible = false
		play_settings_button.pressed.connect(_toggle_settings)
		buttons.get_parent().add_child(play_settings_button)
		BenchInput.blockers.clear()
		BenchInput.blockers.append(play_exit_button)
		BenchInput.blockers.append(play_settings_button)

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
	if OS.get_environment("BENCH_SETTINGS_SHOT") != "":
		# Test hook: opens the free camera and the settings panel and saves a screenshot.
		_toggle_free_camera()
		_toggle_settings()
		for i in 8:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(OS.get_environment("BENCH_SETTINGS_SHOT"))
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
	settings_button = _add_button("Настройки")
	settings_button.visible = false
	settings_button.pressed.connect(_toggle_settings)
	time_button = _add_button("Время 16:30")
	time_button.visible = false
	time_button.pressed.connect(_cycle_time)
	play_button = _add_button("Играть")
	play_button.visible = false
	play_button.pressed.connect(_toggle_play)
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
	settings_button.visible = free_camera
	if not free_camera and settings_panel:
		settings_panel.visible = false
	_update_resolution_button()
	if free_camera:
		# Start from where the scripted camera is.
		if world_mode:
			# Orbit a point on the ground a few metres ahead.
			var ahead := camera.position - camera.global_basis.z * 8.0
			orbit_target = Vector3(ahead.x, world_node.height_at_global(ahead) + 1.0, ahead.z)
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
	if world_mode:
		lowest = world_node.height_at_global(camera.position) + 0.6
		orbit_target.y = maxf(orbit_target.y, world_node.height_at_global(orbit_target) + 0.3)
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
	# Touches that start on the settings panel scroll it or move its sliders, not the camera.
	if p_event is InputEventScreenTouch or p_event is InputEventScreenDrag:
		var on_panel: bool = settings_panel != null and settings_panel.visible and settings_panel.get_global_rect().has_point(p_event.position)
		if p_event is InputEventScreenTouch:
			if p_event.pressed and on_panel:
				settings_touches[p_event.index] = true
				return
			if not p_event.pressed and settings_touches.has(p_event.index):
				settings_touches.erase(p_event.index)
				return
		elif settings_touches.has(p_event.index):
			return
	if p_event is InputEventMouse and settings_panel != null and settings_panel.visible and settings_panel.get_global_rect().has_point(p_event.position):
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


# --- Graphics settings (free camera) -----------------------------------------------------------------------
# Every effect and graphics setting of the scene, live, each with what it does, to look at them one by one. The
# FPS and GPU time at the top left show what each costs.

func _toggle_settings() -> void:
	if settings_panel == null:
		_build_settings_panel()
	settings_panel.visible = not settings_panel.visible
	if settings_panel.visible:
		_fill_settings()
		results_panel.visible = false
		results_button.text = "Результаты"
	settings_button.text = "Скрыть настройки" if settings_panel.visible else "Настройки"
	if play_settings_button:
		play_settings_button.text = "Закрыть" if settings_panel.visible else "Настройки"
	# While the settings are open, touches go to them, not to the joystick and the camera.
	BenchInput.enabled = not settings_panel.visible


func _build_settings_panel() -> void:
	var screen := get_viewport().get_visible_rect().size
	settings_panel = PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.05, 0.06, 0.09, 0.82)
	style.set_corner_radius_all(10)
	style.set_content_margin_all(14)
	settings_panel.add_theme_stylebox_override("panel", style)
	var width := minf(660.0, screen.x * 0.42)
	settings_panel.position = Vector2(screen.x - width - 12.0, 80.0 if play_mode else 12.0)
	settings_panel.size = Vector2(width, screen.y - (100.0 if play_mode else 110.0))
	settings_panel.visible = false
	(buttons.get_parent() as CanvasLayer).add_child(settings_panel)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.scroll_deadzone = 12
	settings_panel.add_child(scroll)
	settings_list = VBoxContainer.new()
	settings_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	settings_list.add_theme_constant_override("separation", 10)
	scroll.add_child(settings_list)


func _fill_settings() -> void:
	for child in settings_list.get_children():
		child.queue_free()
	var vp := get_viewport()
	if world_mode:
		_fill_game_settings()

	if atmosphere_node:
		_settings_section("Время и небо")
		_settings_slider("Время суток", "Где солнце: цвет света и неба, длина теней. Отражённый свет GI идёт за солнцем.", 0.0, 24.0, 0.05,
				func(): return atmosphere_node.time_of_day, func(v): atmosphere_node.time_of_day = v,
				func(v): return "%02d:%02d" % [int(v), int(fmod(v, 1.0) * 60.0)])
		_settings_slider("Ход времени", "Сколько игровых часов проходит за секунду; 0 — время стоит.", 0.0, 1.0, 0.01,
				func(): return atmosphere_node.hours_per_second, func(v): atmosphere_node.hours_per_second = v)
		_settings_slider("Дымка", "Воздушная перспектива: даль светлеет и окрашивается в цвет неба, утром гуще.", 0.0, 3.0, 0.05,
				func(): return atmosphere_node.haze, func(v): atmosphere_node.haze = v)
		_settings_slider("Яркость солнца", "Сила солнечного света в полдень (к закату слабеет сама).", 0.0, 3.0, 0.05,
				func(): return atmosphere_node.sun_energy, func(v): atmosphere_node.sun_energy = v)

	if world_mode:
		_settings_section("Мир (W-1)")
		_settings_slider("Дальность прорисовки", "Дальше этого мира нет (за ним небо и дымка).", 1000.0, 8000.0, 100.0,
				func(): return world_node.view_distance, func(v): world_node.view_distance = v, func(v): return "%.1f км" % (v / 1000.0))
		_settings_slider("Детализация", "Во сколько размеров узла от камеры он делится на 4 более подробных. Больше — подробнее вдали, больше узлов и памяти.", 1.2, 3.0, 0.05,
				func(): return world_node.split_factor, func(v): world_node.split_factor = v)
		_settings_slider("Потоки генерации", "Сколько узлов мира строится одновременно в фоне.", 1.0, 6.0, 1.0,
				func(): return world_node.max_tasks, func(v): world_node.max_tasks = int(v), func(v): return "%d" % v)
		_settings_section("Трава и цветы")
		_settings_slider("Плотность травы", "Доля пучков травы и цветов (0 — без травы). Трава — одна из главных нагрузок на вершины.", 0.0, 1.0, 0.05,
				func(): return grass_node.density, func(v): grass_node.configure(grass_node.radius_near, grass_node.radius_far, v), func(v): return "%d%%" % roundi(v * 100.0))
		_settings_choice("Радиус травы", "Густая трава с цветами рядом, редкая дальше (плитки по 12 м).", ["24 / 36 м", "24 / 48 м", "36 / 60 м"],
				func(): return 0 if grass_node.radius_far <= 3 else (1 if grass_node.radius_near <= 2 else 2),
				func(v): grass_node.configure([2, 2, 3][v], [3, 4, 5][v], grass_node.density))
	_settings_section("Свет и тени")
	_settings_toggle("Тени солнца", "Каскадные тени (4 каскада). Одна из главных нагрузок; на закате тени длиннее и дороже.",
			func(): return sun.shadow_enabled, func(v): sun.shadow_enabled = v)
	_settings_slider("Дальность теней", "Дальше этого теней нет: меньше — дешевле и чётче вблизи.", 20.0, 200.0, 5.0,
			func(): return sun.directional_shadow_max_distance, func(v): sun.directional_shadow_max_distance = v, func(v): return "%d м" % v)
	_settings_choice("Кэш дальних теней", "Два дальних каскада солнца перерисовываются раз в N кадров и переиспользуются, пока покрывают вид. Статичные тени те же; движущееся вдали обновляет тень реже.", ["Выкл", "Каждые 2 кадра", "Каждые 3 кадра", "Каждые 4 кадра"],
			func(): return clampi(int(ProjectSettings.get_setting("rendering/hikari/shadows/far_cascade_update_interval", 1)) - 1, 0, 3),
			func(v): ProjectSettings.set_setting("rendering/hikari/shadows/far_cascade_update_interval", v + 1))
	_settings_toggle("192 источника света", "Точечные и прожекторные источники сцены (8 из них с тенями).",
			func(): return lights[0].visible if not lights.is_empty() else false, _set_lights)
	_settings_toggle("Свечение (Glow)", "Ореол вокруг ярких мест: солнце, блики воды, яркое небо.",
			func(): return env.glow_enabled, func(v): env.glow_enabled = v)

	if gi_node:
		_settings_section("GI: непрямой свет")
		_settings_toggle("Пробы света", "Темнее в углах, под навесами и между объектами; цветной свет, отражённый от земли и стен (низ персонажей зеленее от травы).",
				func(): return gi_node.visible, func(v): gi_node.visible = v)
		_settings_toggle("По вершинам", "Считать GI в вершинах, а не в каждом пикселе: дешевле, мягче на крупных плоских гранях.",
				func(): return ProjectSettings.get_setting("rendering/hikari/gi/per_vertex"), func(v): ProjectSettings.set_setting("rendering/hikari/gi/per_vertex", v))
		_settings_slider("Отражённый свет", "Сила света солнца, отражённого от поверхностей.", 0.0, 3.0, 0.05,
				func(): return gi_node.bounce_strength, func(v): gi_node.bounce_strength = v)
		_settings_slider("Тень неба", "Насколько закрытые места темнее открытых.", 0.0, 1.0, 0.05,
				func(): return gi_node.sky_occlusion, func(v): gi_node.sky_occlusion = v)

	_settings_section("Лучи солнца")
	_settings_toggle("Лучи", "Лучи от солнца сквозь объекты и персонажей, когда смотришь в сторону солнца.",
			func(): return ProjectSettings.get_setting("rendering/hikari/effects/sun_rays/enabled"), func(v): ProjectSettings.set_setting("rendering/hikari/effects/sun_rays/enabled", v))
	_settings_slider("Яркость лучей", "", 0.0, 2.0, 0.05,
			func(): return ProjectSettings.get_setting("rendering/hikari/effects/sun_rays/intensity"), func(v): ProjectSettings.set_setting("rendering/hikari/effects/sun_rays/intensity", v))
	_settings_slider("Длина лучей", "Как далеко лучи тянутся по экрану от солнца.", 0.1, 1.0, 0.05,
			func(): return ProjectSettings.get_setting("rendering/hikari/effects/sun_rays/length"), func(v): ProjectSettings.set_setting("rendering/hikari/effects/sun_rays/length", v))

	_settings_section("Path tracing (трассировка путей)")
	_settings_choice("Режим", "Программные лучи на GPU по экрану, в пониженном разрешении, 1 луч на пиксель за кадр с накоплением. Гибрид: аниме-освещение остаётся, добавляется отражённый свет и затенение неба. Чистый: весь свет от трассировки, солнце по карте теней (реалистичнее, не аниме). Вода не трассируется.", ["Выкл", "Гибрид", "Чистый"],
			func(): return int(ProjectSettings.get_setting("rendering/hikari/effects/path_tracing/mode", 0)),
			func(v): ProjectSettings.set_setting("rendering/hikari/effects/path_tracing/mode", v))
	_settings_choice("Разрешение лучей", "Доля разрешения экрана по каждой стороне. Меньше — быстрее и мягче.", ["1/2", "1/3", "1/4"],
			func(): return clampi(int(ProjectSettings.get_setting("rendering/hikari/effects/path_tracing/resolution_divisor", 4)) - 2, 0, 2),
			func(v): ProjectSettings.set_setting("rendering/hikari/effects/path_tracing/resolution_divisor", v + 2))
	_settings_choice("Шаги луча", "Сколько раз луч сверяется с глубиной сцены. Больше — точнее попадания, дороже.", ["8", "16", "24", "32"],
			func(): return clampi(int(ProjectSettings.get_setting("rendering/hikari/effects/path_tracing/steps", 16)) / 8 - 1, 0, 3),
			func(v): ProjectSettings.set_setting("rendering/hikari/effects/path_tracing/steps", (v + 1) * 8))
	_settings_slider("Отражённый свет (гибрид)", "Сила света, отражённого от соседних поверхностей.", 0.0, 3.0, 0.05,
			func(): return ProjectSettings.get_setting("rendering/hikari/effects/path_tracing/bounce_strength", 1.0), func(v): ProjectSettings.set_setting("rendering/hikari/effects/path_tracing/bounce_strength", v))
	_settings_slider("Затенение неба (гибрид)", "Насколько места, откуда мало видно неба, темнее.", 0.0, 1.0, 0.05,
			func(): return ProjectSettings.get_setting("rendering/hikari/effects/path_tracing/occlusion_strength", 0.6), func(v): ProjectSettings.set_setting("rendering/hikari/effects/path_tracing/occlusion_strength", v))

	if water_node and water_node.material:
		var water := water_node.material
		_settings_section("Вода")
		_settings_choice("Качество воды", "Точность отражений (шаги SSR) и мелкая рябь. На телефоне по умолчанию низкое.", ["Низкое", "Среднее", "Высокое"],
				_water_quality,
				func(v): water_node.quality = v)
		for param in [["Сила волн", "wave_strength", 0.0, 1.0, "Высота и крутизна волн."],
				["Блики", "glitter_strength", 0.0, 200.0, "Искры солнца на гребнях: слепящие точки и звёздочки."],
				["Каустика", "caustic_strength", 0.0, 3.0, "Световая сетка на дне от преломления волн."],
				["Пена", "foam_strength", 0.0, 2.0, "Линия пены у берега и полосы, бегущие к нему."],
				["Преломление", "refraction", 0.0, 0.1, "Как сильно волны искажают дно."]]:
			var key: String = param[1]
			_settings_slider(param[0], param[4], param[2], param[3], (param[3] - param[2]) / 100.0,
					func(): return _shader_param(water, key), func(v): water.set_shader_parameter(key, v))

	_settings_section("Цвет и постобработка")
	_settings_toggle("Цветокоррекция", "Аниме-грейд: мягкие тени, контраст, насыщенность, тёплый свет к вечеру.",
			func(): return env.adjustment_enabled, func(v): env.adjustment_enabled = v)
	if grade_node:
		_settings_slider("Контраст", "", 0.0, 1.0, 0.01, func(): return grade_node.contrast, func(v): grade_node.contrast = v)
		_settings_slider("Насыщенность", "", 0.0, 2.0, 0.01, func(): return grade_node.saturation, func(v): grade_node.saturation = v)
		_settings_slider("Сочность (вибранс)", "Насыщает бледные цвета сильнее ярких, не пережигая кожу.", 0.0, 1.0, 0.01,
				func(): return grade_node.vibrance, func(v): grade_node.vibrance = v)
		_settings_slider("Подъём теней", "Высветляет самые тёмные места: мягче, «аниме-воздух».", 0.0, 0.1, 0.001,
				func(): return grade_node.lift, func(v): grade_node.lift = v)
	for param in [["Виньетка", "vignette", "Затемнение к краям кадра."], ["Зерно", "grain", "Плёночный шум, прячет полосы на градиентах неба."],
			["Хроматическая аберрация", "chromatic_aberration", "Цветные края к краям кадра, как у объектива."],
			["Размытие в движении", "motion_blur", "Смаз при движении камеры и объектов (~2 мс на телефоне)."]]:
		var path: String = "rendering/hikari/post/" + param[1]
		_settings_slider(param[0], param[2], 0.0, 1.0, 0.01, func(): return ProjectSettings.get_setting(path), func(v): ProjectSettings.set_setting(path, v))
	_settings_choice("Выборки размытия", "Больше — плавнее смаз, дороже.", ["4", "8", "12", "16"],
			func(): return clampi(int(ProjectSettings.get_setting("rendering/hikari/post/motion_blur_samples")) / 4 - 1, 0, 3),
			func(v): ProjectSettings.set_setting("rendering/hikari/post/motion_blur_samples", (v + 1) * 4))
	_settings_toggle("Глубина резкости", "Размытие дальнего плана, как в катсценах (~5 мс на телефоне).",
			func(): return camera.attributes != null, _set_dof)
	_settings_slider("DOF: расстояние", "С какого расстояния начинается размытие.", 2.0, 60.0, 0.5,
			func(): return dof_attributes.dof_blur_far_distance if dof_attributes else 10.0, _set_dof_distance, func(v): return "%.1f м" % v)
	_settings_slider("DOF: сила", "", 0.0, 0.3, 0.005,
			func(): return dof_attributes.dof_blur_amount if dof_attributes else 0.08, _set_dof_amount)

	_settings_section("Сглаживание и разрешение")
	_settings_slider("Масштаб 3D", "Доля разрешения экрана для 3D; остальное достраивает апскейл. Сильнее всего влияет на FPS.", 0.5, 1.0, 0.01,
			func(): return vp.scaling_3d_scale, _set_scale, func(v): return "%d%%" % roundi(v * 100.0))
	_settings_choice("Апскейл", "Как картинка растягивается до экрана: FSR 1 — чётче с шарпенингом.", ["Билинейный", "FSR 1"],
			func(): return 1 if vp.scaling_3d_mode == Viewport.SCALING_3D_MODE_FSR else 0,
			func(v): vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR if v == 1 else Viewport.SCALING_3D_MODE_BILINEAR)
	_settings_slider("Резкость апскейла", "0 — максимальная резкость, 2 — мягко.", 0.0, 2.0, 0.05,
			func(): return vp.fsr_sharpness, func(v): vp.fsr_sharpness = v)
	_settings_toggle("Апскейл в одном проходе", "FSR вместе с тонмаппингом: на ~1 мс дешевле на телефоне.",
			func(): return ProjectSettings.get_setting("rendering/hikari/post/single_pass_upscale"), func(v): ProjectSettings.set_setting("rendering/hikari/post/single_pass_upscale", v))
	_settings_toggle("TAA", "Временное сглаживание: убирает лесенки и мерцание за счёт прошлых кадров.",
			func(): return vp.use_taa, func(v): vp.use_taa = v)
	_settings_choice("MSAA", "Классическое сглаживание краёв: дорого на телефоне, с TAA не нужно.", ["Выкл", "2x", "4x"],
			func(): return [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X].find(vp.msaa_3d),
			func(v): vp.msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X][v])

	_settings_section("Сцена и отладка")
	if objects_root:
		_settings_toggle("4000 объектов", "Фигуры вокруг: нагрузка на отсечение, вызовы и тени.",
				func(): return objects_root.visible, func(v): objects_root.visible = v)
	if RenderingServer.get_current_rendering_method() == "hikari":
		_settings_choice("Вид буферов", "Что видят эффекты: глубина, нормали, шероховатость, Hi-Z, скорость, AO.", FX_DEBUG_VIEWS,
				func(): return int(ProjectSettings.get_setting("rendering/hikari/effects/debug_view")), _set_debug_view)
		_settings_toggle("AO (отложено)", "Затенение углов из экрана; отключено — мерцало и не в аниме-стиле. Для сравнения.",
				func(): return env.ssao_enabled, func(v): env.ssao_enabled = v)


# A material's parameter, or the shader's default when the material does not set it.
static func _shader_param(p_material: ShaderMaterial, p_name: String) -> Variant:
	var value: Variant = p_material.get_shader_parameter(p_name)
	if value == null and p_material.shader:
		value = RenderingServer.shader_get_parameter_default(p_material.shader.get_rid(), p_name)
	return value


func _set_lights(p_on: bool) -> void:
	for light in lights:
		light.visible = p_on


func _water_quality() -> int:
	var quality := int(water_node.quality)
	return quality if quality >= 0 else (0 if OS.has_feature("mobile") else 2)


func _set_dof(p_on: bool) -> void:
	if p_on and dof_attributes == null:
		dof_attributes = CameraAttributesPractical.new()
		dof_attributes.dof_blur_far_enabled = true
		dof_attributes.dof_blur_far_distance = 10.0
		dof_attributes.dof_blur_far_transition = 8.0
		dof_attributes.dof_blur_amount = 0.08
	camera.attributes = dof_attributes if p_on else null


func _set_dof_distance(p_value: float) -> void:
	if dof_attributes:
		dof_attributes.dof_blur_far_distance = p_value


func _set_dof_amount(p_value: float) -> void:
	if dof_attributes:
		dof_attributes.dof_blur_amount = p_value


func _set_scale(p_value: float) -> void:
	get_viewport().scaling_3d_scale = p_value
	_update_resolution_button()


func _set_debug_view(p_view: int) -> void:
	ProjectSettings.set_setting("rendering/hikari/effects/debug_view", p_view)
	ProjectSettings.set_setting("rendering/hikari/effects/debug_hiz_level", 1)
	fx_view_button.text = FX_DEBUG_VIEWS[p_view]


func _settings_section(p_title: String) -> void:
	var label := Label.new()
	label.text = p_title
	label.add_theme_font_size_override("font_size", 24)
	label.add_theme_color_override("font_color", Color(1.0, 0.82, 0.5))
	settings_list.add_child(label)


# A row: name and value on top, the control, then what the setting does in small grey text.
func _settings_row(p_title: String, p_description: String, p_control: Control, r_value: Label = null) -> void:
	var row := VBoxContainer.new()
	row.add_theme_constant_override("separation", 2)
	var top := HBoxContainer.new()
	var name_label := Label.new()
	name_label.text = p_title
	name_label.add_theme_font_size_override("font_size", 20)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(name_label)
	if r_value:
		r_value.add_theme_font_size_override("font_size", 20)
		top.add_child(r_value)
	if not p_control is HSlider:
		top.add_child(p_control)
	row.add_child(top)
	if p_control is HSlider:
		row.add_child(p_control)
	if p_description != "":
		var description := Label.new()
		description.text = p_description
		description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		description.add_theme_font_size_override("font_size", 16)
		description.add_theme_color_override("font_color", Color(0.72, 0.75, 0.8))
		row.add_child(description)
	settings_list.add_child(row)


func _settings_toggle(p_title: String, p_description: String, p_get: Callable, p_set: Callable) -> void:
	var check := CheckButton.new()
	check.button_pressed = bool(p_get.call())
	check.focus_mode = Control.FOCUS_NONE
	check.custom_minimum_size = Vector2(90, 48)
	check.toggled.connect(func(v): p_set.call(v))
	_settings_row(p_title, p_description, check)


func _settings_slider(p_title: String, p_description: String, p_min: float, p_max: float, p_step: float, p_get: Callable, p_set: Callable, p_format: Callable = Callable()) -> void:
	var slider := HSlider.new()
	slider.min_value = p_min
	slider.max_value = p_max
	slider.step = p_step
	var current: Variant = p_get.call()
	slider.value = float(current) if current != null else p_min
	slider.focus_mode = Control.FOCUS_NONE
	slider.custom_minimum_size = Vector2(0, 48)
	slider.scrollable = false # The mouse wheel scrolls the list, not the value.
	var value := Label.new()
	var show := func(v: float):
		value.text = p_format.call(v) if p_format.is_valid() else ("%.3f" % v if p_step < 0.01 else "%.2f" % v)
	show.call(slider.value)
	slider.value_changed.connect(func(v):
		p_set.call(v)
		show.call(v))
	_settings_row(p_title, p_description, slider, value)


func _settings_choice(p_title: String, p_description: String, p_options: Array, p_get: Callable, p_set: Callable) -> void:
	var button := Button.new()
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size = Vector2(170, 48)
	button.add_theme_font_size_override("font_size", 20)
	var index := [clampi(int(p_get.call()), 0, p_options.size() - 1)]
	button.text = p_options[index[0]]
	button.pressed.connect(func():
		index[0] = (index[0] + 1) % p_options.size()
		button.text = p_options[index[0]]
		p_set.call(index[0]))
	_settings_row(p_title, p_description, button)


# Triangles drawn in a frame (all passes, shadows included), as "850 тыс" or "3.4 млн".
func _format_count(p_value: float) -> String:
	if p_value >= 1000000.0:
		return "%.1f млн" % (p_value / 1000000.0)
	if p_value >= 1000.0:
		return "%.0f тыс" % (p_value / 1000.0)
	return "%.0f" % p_value
