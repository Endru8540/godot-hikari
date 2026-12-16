extends "res://tests/fx_buffers.gd"
# Forward+ reference: the motion vector debug view with TAA on, to compare skinned motion vectors.
func _set_mode(mode: String) -> void:
	get_viewport().use_taa = true
	get_viewport().debug_draw = Viewport.DEBUG_DRAW_MOTION_VECTORS
