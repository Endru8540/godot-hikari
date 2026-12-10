extends Node3D
# Adds many mesh instances in one frame (6 meshes x 8 materials, as the benchmark's stage 4) and quits a few
# frames later; for profiling the pipeline work that new instances cause.
var frame := 0
func _ready() -> void:
	var cam := Camera3D.new()
	cam.position = Vector3(0, 30, 60)
	add_child(cam)
	cam.look_at(Vector3.ZERO)
	add_child(DirectionalLight3D.new())
func _process(_d: float) -> void:
	frame += 1
	if frame == 3:
		var meshes := [BoxMesh.new(), SphereMesh.new(), CylinderMesh.new(), PrismMesh.new(), CapsuleMesh.new(), TorusMesh.new()]
		var materials := []
		for i in 8:
			var m := StandardMaterial3D.new()
			m.albedo_color = Color.from_hsv(i / 8.0, 0.5, 0.8)
			materials.push_back(m)
		var count := int(OS.get_environment("SPAWN_COUNT")) if OS.get_environment("SPAWN_COUNT") != "" else 16000
		var usec := Time.get_ticks_usec()
		for i in count:
			var mi := MeshInstance3D.new()
			mi.mesh = meshes[i % 6]
			mi.material_override = materials[(i / 6) % 8]
			mi.position = Vector3((i % 128) - 64, 0, (i / 128) - 64)
			add_child(mi)
		print("SPAWN added ", count, " in ", (Time.get_ticks_usec() - usec) / 1000.0, " ms")
	if frame >= 3 and frame <= 6:
		print("SPAWN frame ", frame, " cpu ", RenderingServer.viewport_get_measured_render_time_cpu(get_viewport().get_viewport_rid()))
	if frame == 6:
		print("SPAWN compilations draw=", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_DRAW), " surface=", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_SURFACE), " specialization=", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_SPECIALIZATION))
	if frame == 7:
		get_tree().quit()
