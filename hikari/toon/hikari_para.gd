@tool
class_name HikariPara
extends CanvasLayer
## Anime "para" (パラ): the soft wash of light laid over a shot from the side the sun is on, and a faint cool shade on
## the opposite side, as compositors add in anime. A full-screen 2D overlay under the interface (canvas layer -1):
## one cheap pass, no engine change. Strength follows how much the camera faces the sun and how high the sun is.

## The sun (DirectionalLight3D): its direction and colour drive the wash.
@export var sun: DirectionalLight3D
@export_range(0.0, 1.0) var strength := 0.16
@export_range(0.0, 1.0) var shade_strength := 0.06
@export var shade_color := Color(0.55, 0.65, 0.95)

var _rect: ColorRect
var _material: ShaderMaterial


func _ready() -> void:
	layer = -1
	_rect = ColorRect.new()
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_material = ShaderMaterial.new()
	_material.shader = preload("hikari_para.gdshader")
	_rect.material = _material
	add_child(_rect)


func _process(_delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null or sun == null or not sun.visible:
		_rect.visible = false
		return
	var to_sun := sun.global_basis.z.normalized() # The light shines along -Z: the sun is toward +Z.
	var facing := camera.global_basis.z.dot(-to_sun) # 1 when looking straight at the sun.
	var sun_height := clampf(to_sun.y, 0.0, 1.0)
	# Where the sun is on (or off) the screen: project a far point, mirrored when it is behind the camera.
	var size := get_viewport().get_visible_rect().size
	var far_point := camera.global_position + to_sun * 1000.0
	var local := camera.global_transform.affine_inverse() * far_point
	var behind := local.z > 0.0
	if behind:
		local.z = -local.z
	var screen := camera.unproject_position(camera.global_transform * local) / size
	if behind:
		screen = Vector2(0.5, 0.5) + (screen - Vector2(0.5, 0.5)).normalized() * 1.5
	var amount := strength * smoothstep(-0.3, 0.8, facing) * smoothstep(0.0, 0.15, sun_height) * minf(sun.light_energy, 1.5)
	_rect.visible = amount > 0.002
	_material.set_shader_parameter("sun_screen", screen)
	_material.set_shader_parameter("aspect", size.x / maxf(size.y, 1.0))
	_material.set_shader_parameter("wash_color", sun.light_color)
	_material.set_shader_parameter("wash", amount)
	_material.set_shader_parameter("shade_color", shade_color)
	_material.set_shader_parameter("shade", shade_strength * smoothstep(-0.2, 0.6, facing) * smoothstep(0.0, 0.15, sun_height))
