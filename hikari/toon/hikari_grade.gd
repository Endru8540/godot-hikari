@tool
class_name HikariGrade
extends Node
## Color grade for a Hikari scene, in the spirit of anime open-world games: clean blacks that never crush, a gentle
## S-curve, vivid but not garish colors (vibrance lifts dull colors more than strong ones), cool shadows and warm
## highlights. Built as a small 3D color table and applied by the environment's adjustment (one texture read in the
## tonemap pass, almost free on phones).
##
## Point [member world_environment] at the WorldEnvironment. [member golden_hour] (0-1) warms the grade toward an
## evening look; HikariAtmosphere can drive it from the time of day.

@export var world_environment: WorldEnvironment:
	set(value):
		world_environment = value
		_rebuild()
## Raises the blacks (0: pure black). Anime images keep detail in the shadows.
@export_range(0.0, 0.1, 0.001) var lift := 0.025:
	set(value):
		lift = value
		_rebuild()
## Strength of the S-curve.
@export_range(0.0, 1.0, 0.01) var contrast := 0.22:
	set(value):
		contrast = value
		_rebuild()
## Saturation of all colors (1: unchanged).
@export_range(0.0, 2.0, 0.01) var saturation := 1.04:
	set(value):
		saturation = value
		_rebuild()
## Extra saturation for dull colors, so skin and pastels stay natural while grass and sky get lively.
@export_range(0.0, 1.0, 0.01) var vibrance := 0.3:
	set(value):
		vibrance = value
		_rebuild()
## Color multiplied into the shadows.
@export var shadow_tint := Color(0.93, 0.98, 1.07):
	set(value):
		shadow_tint = value
		_rebuild()
## Color multiplied into the highlights.
@export var highlight_tint := Color(1.015, 1.005, 0.985):
	set(value):
		highlight_tint = value
		_rebuild()
## 0: day grade, 1: evening (warmer highlights, golden mid tones, softer blue shadows).
@export_range(0.0, 1.0, 0.01) var golden_hour := 0.0:
	set(value):
		if absf(value - golden_hour) < 0.02 and value != 0.0 and value != 1.0:
			return # Rebuilding costs a few milliseconds; small changes wait.
		golden_hour = value
		_rebuild()

const SIZE := 24

var _texture: ImageTexture3D


func _ready() -> void:
	_rebuild()


func grade(c: Color) -> Color:
	var g := golden_hour
	# Lift and S-curve (on sRGB-encoded values, which is how the table is read).
	var v := Vector3(c.r, c.g, c.b)
	v = Vector3.ONE * lift + v * (1.0 - lift)
	var s := Vector3(smoothstep(0.0, 1.0, v.x), smoothstep(0.0, 1.0, v.y), smoothstep(0.0, 1.0, v.z))
	v = v.lerp(s, contrast)
	# Split toning by luminance.
	var luma := v.dot(Vector3(0.2126, 0.7152, 0.0722))
	var shadow := Vector3(shadow_tint.r, shadow_tint.g, shadow_tint.b).lerp(Vector3(0.98, 0.96, 1.03), g)
	var highlight := Vector3(highlight_tint.r, highlight_tint.g, highlight_tint.b).lerp(Vector3(1.08, 1.0, 0.88), g)
	var w_shadow := pow(1.0 - luma, 2.0)
	var w_highlight := luma * luma
	v = v * (Vector3.ONE.lerp(shadow, w_shadow)) * (Vector3.ONE.lerp(highlight, w_highlight))
	# Golden mid tones in the evening.
	v *= Vector3.ONE.lerp(Vector3(1.04, 1.0, 0.93), g * 4.0 * luma * (1.0 - luma))
	# Saturation and vibrance.
	luma = v.dot(Vector3(0.2126, 0.7152, 0.0722))
	var sat := maxf(v.x, maxf(v.y, v.z)) - minf(v.x, minf(v.y, v.z))
	var amount := saturation * (1.0 + vibrance * (1.0 - clampf(sat * 2.0, 0.0, 1.0)))
	v = Vector3.ONE * luma + (v - Vector3.ONE * luma) * amount
	return Color(clampf(v.x, 0.0, 1.0), clampf(v.y, 0.0, 1.0), clampf(v.z, 0.0, 1.0))


func _rebuild() -> void:
	if not is_inside_tree():
		return
	var images: Array[Image] = []
	for z in SIZE:
		var data := PackedByteArray()
		data.resize(SIZE * SIZE * 3)
		var i := 0
		for y in SIZE:
			for x in SIZE:
				# Texel i holds the grade of the color that samples its center exactly.
				var c := grade(Color((x + 0.5) / SIZE, (y + 0.5) / SIZE, (z + 0.5) / SIZE))
				data[i] = int(c.r * 255.0 + 0.5)
				data[i + 1] = int(c.g * 255.0 + 0.5)
				data[i + 2] = int(c.b * 255.0 + 0.5)
				i += 3
		images.push_back(Image.create_from_data(SIZE, SIZE, false, Image.FORMAT_RGB8, data))
	if _texture == null:
		_texture = ImageTexture3D.new()
		_texture.create(Image.FORMAT_RGB8, SIZE, SIZE, SIZE, false, images)
	else:
		_texture.update(images)
	if world_environment and world_environment.environment:
		var env := world_environment.environment
		env.adjustment_enabled = true
		env.adjustment_brightness = 1.0
		env.adjustment_contrast = 1.0
		env.adjustment_saturation = 1.0
		env.adjustment_color_correction = _texture
