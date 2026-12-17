@tool
class_name HikariAtmosphere
extends Node
## Time of day for a Hikari scene: moves the sun, gives it the color it has through the air (white at noon, gold in
## the afternoon, red at sunset), dims it below the horizon, keeps the kit sky (hikari_sky.gdshader) glowing after
## sunset, and sets the haze so its color comes from the sky (it follows the time of day by itself), with a little
## morning mist.
##
## Point [member sun] at the DirectionalLight3D and [member world_environment] at the WorldEnvironment whose sky uses
## hikari_sky.gdshader. Set [member hours_per_second] above 0 to let time run.

## Hour of the day, 0-24. 6: sunrise in the east, 12: highest sun, 18: sunset in the west.
@export_range(0.0, 24.0, 0.01) var time_of_day := 15.0:
	set(value):
		time_of_day = fposmod(value, 24.0)
		apply()
## In-game hours per real second (0: time stands still). 0.05 makes a day last 8 minutes.
@export var hours_per_second := 0.0
## How high the sun climbs at noon, in degrees.
@export_range(5.0, 90.0) var noon_elevation := 62.0:
	set(value):
		noon_elevation = value
		apply()
## Where the sun rises, in degrees around the vertical axis.
@export_range(-180.0, 180.0) var sunrise_direction := 90.0:
	set(value):
		sunrise_direction = value
		apply()
## Sun strength at noon.
@export var sun_energy := 1.2:
	set(value):
		sun_energy = value
		apply()
## Haze density multiplier (0: no haze).
@export_range(0.0, 4.0) var haze := 1.0:
	set(value):
		haze = value
		apply()
@export var sun: DirectionalLight3D:
	set(value):
		sun = value
		apply()
@export var world_environment: WorldEnvironment:
	set(value):
		world_environment = value
		apply()
## Optional: warmed toward its evening look around sunrise and sunset.
@export var grade: HikariGrade:
	set(value):
		grade = value
		apply()
## How far the haze lets you see at haze 1 (metres; there it is nearly opaque). About 1 km suits a small scene;
## an open world wants a few kilometres, so the horizon softens instead of greying out the land.
@export var haze_distance := 1000.0:
	set(value):
		haze_distance = value
		apply()
## Height (metres) below which the haze thickens (low mist in hollows). Put it under the lowest ground of a world,
## or valleys fill with fog.
@export var haze_floor := 0.0:
	set(value):
		haze_floor = value
		apply()

# Same atmosphere as hikari_sky.gdshader (sea level): extinction per meter of air, and scale heights.
const RAYLEIGH_BETA := Vector3(5.802e-6, 13.558e-6, 33.1e-6)
const RAYLEIGH_HEIGHT := 8000.0
const MIE_EXTINCTION := 4.44e-6 * 0.75
const MIE_HEIGHT := 1200.0


## Moonlight at night (the sun's light takes the moon's place, opposite the sun): strength and colour.
@export var moon_energy := 0.4
@export var moon_color := Color(0.62, 0.72, 1.0)
## Painted anime sky (HikariSkyKeys by the hour) instead of the physical atmosphere.
@export var painted_sky := true:
	set(value):
		painted_sky = value
		apply()
## Brightness of the painted sky (its keys are linear colours for an anime tonemapper).
@export_range(0.0, 4.0) var painted_exposure := 1.0
## Clouds of the kit sky: how fast they drift (1 = default), and coverage (0: clear, 1: overcast).
@export_range(0.0, 10.0) var cloud_speed := 1.0
@export_range(0.0, 1.0) var cloud_coverage := 0.6:
	set(value):
		cloud_coverage = value
		apply()

const SKY_TIME_UNIFORM := &"hikari_sky_time"
const CLOUD_TEXTURE := "res://hikari_toon/hikari_clouds.png"
const CLOUD_ATLAS := "res://hikari_toon/hikari_cloud_atlas.png"
## Painted cumulus standing around the horizon (sprite clouds from hikari_cloud_atlas.png); 0 turns them off.
@export_range(0, 24) var cloud_sprites := 24
@export var cloud_seed := 7

var _clock := -1.0
## The painted sky's keys for the current hour (HikariSkyKeys.at), for HikariClouds.
var painted_keys := {}
## 0 by day .. 1 at night (read by effects that only show at night, e.g. fireflies).
var night_amount := 0.0
signal painted_sky_changed
var _sky_time := 0.0
static var _globals_ready := false


## Registers the global shader uniform hikari_sky_time used by hikari_sky.gdshader (the cloud drift). Projects should
## declare it in Project Settings > Shader Globals (the kit's bench does) so the sky compiles before this runs.
static func ensure_shader_globals() -> void:
	if _globals_ready:
		return
	_globals_ready = true
	if not ProjectSettings.has_setting("shader_globals/" + SKY_TIME_UNIFORM):
		RenderingServer.global_shader_parameter_add(SKY_TIME_UNIFORM, RenderingServer.GLOBAL_VAR_TYPE_FLOAT, 0.0)


func _enter_tree() -> void:
	ensure_shader_globals()


func _ready() -> void:
	_clock = time_of_day
	apply()


func _process(delta: float) -> void:
	# Cloud drift through a global uniform: changing it does not redraw the sky's reflection cubemap.
	_sky_time += delta * cloud_speed
	RenderingServer.global_shader_parameter_set(SKY_TIME_UNIFORM, _sky_time)
	if hours_per_second > 0.0 and not Engine.is_editor_hint():
		# Applied every ~36 in-game seconds, not every frame: each change makes the sky update its reflections.
		_clock = fposmod(_clock + delta * hours_per_second, 24.0)
		if absf(_clock - time_of_day) > 0.01:
			time_of_day = _clock


## Direction toward the sun (world space) for the current time.
func sun_direction() -> Vector3:
	return sun_direction_at(time_of_day)


## Direction toward the sun (world space) at a time of day, with this sun path (used by HikariGI to bake).
func sun_direction_at(p_time: float) -> Vector3:
	var hour_angle := (p_time - 12.0) / 24.0 * TAU
	var max_elevation := deg_to_rad(noon_elevation)
	# A tilted circle: up to noon_elevation at noon, as far below at midnight; rises at 6 and sets at 18.
	var east := Vector3(sin(deg_to_rad(sunrise_direction)), 0.0, cos(deg_to_rad(sunrise_direction)))
	var up := Vector3.UP
	var south := up.cross(east).normalized()
	var dir := -east * sin(hour_angle) + (up * sin(max_elevation) + south * cos(max_elevation)) * cos(hour_angle)
	return dir.normalized()


## The painted sky's keyed colours for the current hour, to the sky material (and HikariClouds through the
## "hikari_painted_sky" group's materials).
## Lays the sprite clouds around the horizon: big towers here and there, medium ones between, long flat ones low
## down; from the horizon up (the shader draws later ones over earlier ones), so higher, nearer clouds cover lower ones.
func _layout_sprites(p_material: ShaderMaterial) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = cloud_seed
	var list := []
	for i in cloud_sprites:
		var flat := i % 4 == 3
		var cell := (6 + rng.randi() % 2) if flat else rng.randi() % 6
		var base := rng.randf_range(-0.03, 0.0) if flat else rng.randf_range(-0.02, 0.1)
		var size := rng.randf_range(0.9, 1.6) * (1.0 + base * 6.0) # Higher ones are nearer: bigger.
		# Width (turns) and height (sine of elevation) keep the atlas cell's 2:1 shape (wider stretched them flat).
		var half_width := 0.038 * size * (1.6 if flat else 1.0)
		var height := 0.22 * size * (0.55 if flat else 1.0)
		list.push_back([Vector4(rng.randf(), base, half_width, height),
				Vector4(cell, rng.randf_range(0.02, 0.05), 1.0 if rng.randf() < 0.5 else -1.0, rng.randf_range(0.6, 1.4) * 0.00004)])
	list.sort_custom(func(a, b): return a[0].y < b[0].y)
	var place := PackedVector4Array()
	var info := PackedVector4Array()
	for entry in list:
		place.push_back(entry[0])
		info.push_back(entry[1])
	p_material.set_shader_parameter("sprite_place", place)
	p_material.set_shader_parameter("sprite_info", info)


func _apply_painted_sky(p_material: ShaderMaterial) -> void:
	var keys := HikariSkyKeys.at(time_of_day)
	painted_keys = keys
	var map := {
		"up_sun_color": "upPartSunColor", "up_sky_color": "upPartSkyColor",
		"down_sun_color": "downPartSunColor", "down_sky_color": "downPartSkyColor",
		"sun_gather": "mainColorSunGatherFactor", "horizon_range": "IrradianceMapR_maxAngleRange",
		"sun_glow_color": "SunAdditionColor", "sun_glow_intensity": "SunAdditionIntensity",
		"sun_glow_range": "IrradianceMapG_maxAngleRange", "sun_disk_power": "sun_disk_power",
		"sun_disk_color": "sun_color", "sun_disk_intensity": "sun_color_intensity",
	}
	for uniform in map:
		var v = keys[map[uniform]]
		p_material.set_shader_parameter(uniform, Vector3(v.r, v.g, v.b) if v is Color else v)
	var cloud_map := {
		"cloud_bright_center": "CloudColor_Bright_Center", "cloud_bright_around": "CloudColor_Bright_Around",
		"cloud_dark_center": "CloudColor_Dark_Center", "cloud_dark_around": "CloudColor_Dark_Around",
		"cloud_sun_damping": "LDotV_damping_factor_cloud", "cloud_transmission": "SunTransmission",
		"cloud_transmission_start": "TransmissionLDotVStartAt", "cloud_transmission_color": "sun_color",
		"cloud_shine_color": "sun_shine_color", "cloud_shine_intensity": "sun_color_intensity",
		"cloud_more_bright": "CloudMoreBright",
	}
	for uniform in cloud_map:
		var v = keys[cloud_map[uniform]]
		p_material.set_shader_parameter(uniform, Vector3(v.r, v.g, v.b) if v is Color else v)
	var shine: Color = keys["sun_shine_color"]
	p_material.set_shader_parameter("painted_sun_light", Vector3(shine.r, shine.g, shine.b))
	p_material.set_shader_parameter("painted_exposure", painted_exposure)
	painted_sky_changed.emit()


func apply() -> void:
	if not is_inside_tree():
		return
	var dir := sun_direction()
	var elevation := asin(clampf(dir.y, -1.0, 1.0))

	# Light through the air: relative air mass (Kasten and Young), then the extinction of the sea-level path.
	var elevation_deg := rad_to_deg(maxf(elevation, -0.05))
	var air_mass := 1.0 / (sin(maxf(elevation, 0.0)) + 0.50572 * pow(elevation_deg + 6.07995, -1.6364))
	var optical := (RAYLEIGH_BETA * RAYLEIGH_HEIGHT + Vector3.ONE * MIE_EXTINCTION * MIE_HEIGHT) * air_mass
	var transmittance := Vector3(exp(-optical.x), exp(-optical.y), exp(-optical.z))
	# The color is normalized (energy carries the brightness); fades out just below the horizon.
	var brightest := maxf(transmittance.x, maxf(transmittance.y, transmittance.z))
	var color := Color(transmittance.x / brightest, transmittance.y / brightest, transmittance.z / brightest)
	var above := smoothstep(-0.03, 0.04, dir.y)
	var noon_transmittance := exp(-(RAYLEIGH_BETA.y * RAYLEIGH_HEIGHT + MIE_EXTINCTION * MIE_HEIGHT))
	var brightness := clampf(brightest / maxf(noon_transmittance, 1e-4), 0.0, 1.2)

	# Night: the moon rises opposite the sun and lights the world with a cool, dim light (anime nights stay readable).
	var night := smoothstep(0.02, -0.14, dir.y)
	night_amount = night
	var moon_dir := -dir
	if sun:
		# The light shines from the sun (or moon) toward the scene (-Z of its basis points along the light).
		var light_dir := dir if above > 0.0 else moon_dir
		sun.global_basis = Basis.looking_at(-light_dir, Vector3.UP if absf(light_dir.y) < 0.999 else Vector3.FORWARD)
		if above > 0.0:
			sun.light_color = color
			sun.light_energy = sun_energy * brightness * above
		else:
			sun.light_color = moon_color
			sun.light_energy = moon_energy * night
		sun.visible = sun.light_energy > 0.001

	if grade:
		# Golden hour: the sun between about 0 and 15 degrees above the horizon (and the dusk just after).
		grade.golden_hour = clampf(1.0 - absf(dir.y - 0.05) / 0.22, 0.0, 1.0)

	if world_environment and world_environment.environment:
		var env := world_environment.environment
		var daylight := smoothstep(-0.12, 0.25, dir.y)
		env.ambient_light_energy = lerpf(0.24, 0.6, daylight)
		env.fog_enabled = haze > 0.0
		# Haze color from the sky in that direction: blue at noon, golden at sunset, deep blue at dusk.
		env.fog_aerial_perspective = 1.0
		env.fog_light_color = Color(0.72, 0.8, 0.92) * lerpf(0.15, 1.0, daylight)
		env.fog_sun_scatter = 0.25 * above
		# A little morning mist around sunrise.
		var mist := exp(-pow((time_of_day - 6.5) / 1.5, 2.0))
		env.fog_density = 4.0 / maxf(haze_distance, 1.0) * haze * (1.0 + 1.0 * mist)
		env.fog_height_density = 0.08
		env.fog_height = haze_floor
		# The sky itself is only lightly fogged (it would turn into a white glare around the sun).
		env.fog_sky_affect = 0.12
		var sky_material := env.sky.sky_material as ShaderMaterial if env.sky else null
		if sky_material and sky_material.shader and sky_material.shader.resource_path.ends_with("hikari_sky.gdshader"):
			sky_material.set_shader_parameter("use_custom_sun", true)
			sky_material.set_shader_parameter("custom_sun_direction", dir)
			sky_material.set_shader_parameter("custom_sun_radiance", Vector3.ONE * sun_energy)
			sky_material.set_shader_parameter("night_amount", night)
			sky_material.set_shader_parameter("moon_direction", moon_dir)
			if sky_material.get_shader_parameter("cloud_noise") == null and ResourceLoader.exists(CLOUD_TEXTURE):
				sky_material.set_shader_parameter("cloud_noise", load(CLOUD_TEXTURE))
			sky_material.set_shader_parameter("cloud_coverage", cloud_coverage)
			if cloud_sprites > 0 and sky_material.get_shader_parameter("cloud_atlas") == null and ResourceLoader.exists(CLOUD_ATLAS):
				sky_material.set_shader_parameter("cloud_atlas", load(CLOUD_ATLAS))
				_layout_sprites(sky_material)
			sky_material.set_shader_parameter("sprite_count", cloud_sprites)
			sky_material.set_shader_parameter("clouds_enabled", cloud_sprites == 0)
			if painted_sky:
				_apply_painted_sky(sky_material)
			sky_material.set_shader_parameter("painted_sky", painted_sky)
