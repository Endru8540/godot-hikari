extends "res://tests/fx_buffers.gd"
# Hikari sun rays: the sun low in front of the camera, behind the boxes and the character; off, on, with TAA and
# with MSAA 4x. Saves /tmp/fx_<TAG>_rays_*.png.


func _ready() -> void:
	MODES = ["rays_off", "rays_on", "rays_taa", "rays_msaa"]
	FRAMES_PER_MODE = 10
	super()
	var sun := find_children("*", "DirectionalLight3D", false, false)[0] as DirectionalLight3D
	sun.rotation_degrees = Vector3(-7, 178, 0)
	var cam := get_viewport().get_camera_3d()
	cam.position = Vector3(0.3, 0.7, 6.5)
	cam.look_at(Vector3(0, 1.5, 0))
	# Posts against the sun, to cut the light into shafts.
	for i in 7:
		var post := MeshInstance3D.new()
		post.mesh = BoxMesh.new()
		post.position = Vector3(-3.0 + i, 2.0, -6.0)
		post.scale = Vector3(0.15, 4.0, 0.15)
		add_child(post)


func _set_mode(mode: String) -> void:
	var vp := get_viewport()
	vp.msaa_3d = Viewport.MSAA_4X if mode == "rays_msaa" else Viewport.MSAA_DISABLED
	vp.use_taa = mode == "rays_taa"
	ProjectSettings.set_setting("rendering/hikari/effects/sun_rays/enabled", mode != "rays_off")
