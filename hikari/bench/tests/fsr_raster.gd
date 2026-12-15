extends "res://tests/fx_buffers.gd"
# FSR 1 on Hikari (raster passes): the same frame at half 3D resolution, upscaled bilinear and with FSR 1, plus native
# resolution for reference. Saves /tmp/fx_<TAG>_fsr_*.png.

func _ready() -> void:
	MODES = ["fsr_native", "fsr_bilinear", "fsr_fsr"]
	super()


func _set_mode(mode: String) -> void:
	var vp := get_viewport()
	vp.msaa_3d = Viewport.MSAA_DISABLED
	match mode:
		"fsr_native":
			vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
			vp.scaling_3d_scale = 1.0
		"fsr_bilinear":
			vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
			vp.scaling_3d_scale = 0.5
		"fsr_fsr":
			vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR
			vp.scaling_3d_scale = 0.5
