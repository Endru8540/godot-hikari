extends "res://tests/fx_buffers.gd"
# Hikari motion blur: the camera turning quickly, with the moving box of the base scene; off, on, on with TAA.
# Saves /tmp/fx_<TAG>_mb_*.png.

var cam: Camera3D
var yaw := 0.0


func _ready() -> void:
	MODES = ["mb_off", "mb_on", "mb_taa"]
	FRAMES_PER_MODE = 8
	super()
	cam = get_viewport().get_camera_3d()


func _process(delta: float) -> void:
	# Fast turn: 3 degrees per frame.
	yaw += 3.0
	cam.position = Vector3(sin(deg_to_rad(yaw)) * 5.0, 1.8, cos(deg_to_rad(yaw)) * 5.0)
	cam.look_at(Vector3(0, 1.2, 0))
	super(delta)


func _set_mode(mode: String) -> void:
	ProjectSettings.set_setting("rendering/hikari/post/motion_blur", 0.0 if mode == "mb_off" else 0.5)
	get_viewport().use_taa = mode == "mb_taa"
