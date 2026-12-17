@tool
class_name HikariWater
extends MeshInstance3D
## A water surface with the Hikari water shader (hikari_water.gdshader), with quality set for the platform.
##
## The node is a flat plane of [member size] meters at its own height; place it so the ground under it is lower
## (the shader reads the depth below the surface for color, caustics and foam). Tune the look on [member material]
## (uniforms of the shader); this node only picks the cost of the reflections and fine detail per quality level.

enum Quality { AUTO = -1, LOW, MEDIUM, HIGH }

const SHADER := preload("res://hikari_toon/hikari_water.gdshader")
const WAVES_ANIM := preload("res://hikari_toon/water/waves_anim.png")
const WAVES_DETAIL := preload("res://hikari_toon/water/waves_detail.png")

## Size of the plane, in meters.
@export var size := Vector2(20, 20):
	set(value):
		size = value
		_update_mesh()

## LOW: phones (shorter reflection rays, one wave scale, no colored caustic fringe or glitter stars).
## MEDIUM: phones and laptops. HIGH: desktop.
## AUTO picks LOW on mobile and HIGH elsewhere.
@export var quality := Quality.AUTO:
	set(value):
		quality = value
		_update_quality()

## The water material, created on first use; change its shader uniforms to tune the look.
@export var material: ShaderMaterial:
	set(value):
		material = value
		material_override = value
		_update_quality()


func _ready() -> void:
	if material == null:
		var new_material := ShaderMaterial.new()
		new_material.shader = SHADER
		new_material.set_shader_parameter("waves_anim", WAVES_ANIM)
		new_material.set_shader_parameter("waves_anim_plain", WAVES_ANIM)
		new_material.set_shader_parameter("waves_detail", WAVES_DETAIL)
		material = new_material
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_update_mesh()


func _update_mesh() -> void:
	if not is_inside_tree():
		return
	var plane := mesh as PlaneMesh
	if plane == null:
		plane = PlaneMesh.new()
		mesh = plane
	plane.size = size
	# A few subdivisions keep the per-vertex view vector accurate on large planes.
	plane.subdivide_width = clampi(int(size.x / 8.0), 0, 32)
	plane.subdivide_depth = clampi(int(size.y / 8.0), 0, 32)


func _update_quality() -> void:
	if material == null:
		return
	var level := quality
	if level == Quality.AUTO:
		# Phones get MEDIUM: LOW (one glitter level, one caustic layer) shows the patterns repeat; LOW stays for weak GPUs.
		level = Quality.MEDIUM if OS.has_feature("mobile") else Quality.HIGH
	match level:
		Quality.LOW:
			material.set_shader_parameter("ssr_steps", 9)
			material.set_shader_parameter("ssr_refine_steps", 4)
			material.set_shader_parameter("fine_detail", false)
			material.set_shader_parameter("ssr_min_fresnel", 0.045)
		Quality.MEDIUM:
			material.set_shader_parameter("ssr_steps", 18)
			material.set_shader_parameter("ssr_refine_steps", 6)
			material.set_shader_parameter("fine_detail", true)
			material.set_shader_parameter("ssr_min_fresnel", 0.035)
		_:
			material.set_shader_parameter("ssr_steps", 28)
			material.set_shader_parameter("ssr_refine_steps", 7)
			material.set_shader_parameter("ssr_min_fresnel", 0.025)
			material.set_shader_parameter("fine_detail", true)
