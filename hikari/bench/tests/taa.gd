extends "res://tests/fx_buffers.gd"
# TAA on Hikari: the same frame without anti-aliasing, with TAA on a still camera, with TAA while the camera pans,
# and with FXAA for comparison. Saves /tmp/fx_<TAG>_taa_*.png.

var cam: Camera3D
var moving := false


func _ready() -> void:
	MODES = ["taa_none", "taa_still", "taa_moving", "taa_none_moving", "taa_fxaa"]
	FRAMES_PER_MODE = 40
	super()
	cam = get_viewport().get_camera_3d()


func _set_mode(mode: String) -> void:
	var vp := get_viewport()
	vp.msaa_3d = Viewport.MSAA_DISABLED
	vp.use_taa = mode == "taa_still" or mode == "taa_moving"
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if mode == "taa_fxaa" else Viewport.SCREEN_SPACE_AA_DISABLED
	moving = mode == "taa_moving" or mode == "taa_none_moving"
	cam.position = Vector3(0, 2.2, 6.5)
	cam.look_at(Vector3(0, 1.0, 0))


func _process(delta: float) -> void:
	if moving and cam:
		cam.position.x += 0.03
		cam.look_at(Vector3(0, 1.0, 0))
	super(delta)
