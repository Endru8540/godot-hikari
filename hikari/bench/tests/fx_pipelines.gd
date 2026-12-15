extends "res://tests/fx_buffers.gd"
# Pipeline compilations when the effect buffers are first enabled: draw-time compilations mean a stall that the
# background precompilation should have avoided. Prints HIKARI_FX_PIPELINES lines, then quits.

var step := 0
var base := {}


func _snapshot() -> Dictionary:
	return {
		"mesh": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_MESH),
		"surface": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_SURFACE),
		"draw": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_DRAW),
		"specialization": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_SPECIALIZATION),
	}


func _process(_delta: float) -> void:
	step += 1
	if step == 1:
		# MSAA from the start, as a game sets it; only the buffers are enabled later.
		get_viewport().msaa_3d = Viewport.MSAA_4X if OS.get_environment("FX_MSAA") == "1" else Viewport.MSAA_DISABLED
	elif step == 120:
		base = _snapshot()
		print("HIKARI_FX_PIPELINES before ", base)
		ProjectSettings.set_setting("rendering/hikari/effects/force_buffers", true)
	elif step == 400:
		var now := _snapshot()
		var delta := {}
		for k in now:
			delta[k] = now[k] - base[k]
		print("HIKARI_FX_PIPELINES after enabling buffers ", delta)
		get_tree().quit()
