extends "res://tests/fx_buffers.gd"
# Hikari AO (Environment.ssao_*): off, the three quality presets, characters receiving AO, AO with MSAA 4x and with TAA.
# Saves /tmp/fx_<TAG>_ao_*.png.

var env: Environment


func _ready() -> void:
	MODES = ["ao_off", "ao_low", "ao_medium", "ao_high", "ao_dynamic", "ao_msaa", "ao_taa", "ao_debug"]
	FRAMES_PER_MODE = 12
	super()
	env = (find_children("*", "WorldEnvironment", false, false)[0] as WorldEnvironment).environment
	# Boxes stacked close together, so there are corners and contact areas to darken.
	for i in 3:
		var b := MeshInstance3D.new()
		b.mesh = BoxMesh.new()
		b.position = Vector3(-1.0 + i * 1.02, 0.5 + (i % 2) * 1.0, -1.2)
		add_child(b)


func _set_mode(mode: String) -> void:
	var vp := get_viewport()
	vp.msaa_3d = Viewport.MSAA_4X if mode == "ao_msaa" else Viewport.MSAA_DISABLED
	vp.use_taa = mode == "ao_taa"
	env.ssao_enabled = mode != "ao_off"
	env.ssao_radius = 1.0
	env.ssao_intensity = 2.0
	var quality := {"ao_low": 0, "ao_high": 2}
	ProjectSettings.set_setting("rendering/hikari/effects/ao/quality", quality.get(mode, 1))
	ProjectSettings.set_setting("rendering/hikari/effects/ao/exclude_dynamic", mode != "ao_dynamic")
	ProjectSettings.set_setting("rendering/hikari/effects/debug_view", 6 if mode == "ao_debug" else 0)
