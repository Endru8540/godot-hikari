extends Node3D
# Fixed scene with a 4-split sun shadow and a 2-split second sun, rendered for a few frames, then saved to
# /tmp/shadow_clear_<method>.png. Frame 10 moves the casters, so stale cascade content would show.
var frame := 0
var boxes: Array[MeshInstance3D] = []
func _ready() -> void:
	var cam := Camera3D.new()
	cam.position = Vector3(0, 6, 14)
	add_child(cam)
	cam.look_at(Vector3(0, 0, -6))
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 30, 0)
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	add_child(sun)
	var sun2 := DirectionalLight3D.new()
	sun2.rotation_degrees = Vector3(-70, -60, 0)
	sun2.light_energy = 0.4
	sun2.shadow_enabled = true
	sun2.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	add_child(sun2)
	var ground := MeshInstance3D.new()
	ground.mesh = PlaneMesh.new()
	(ground.mesh as PlaneMesh).size = Vector2(80, 80)
	add_child(ground)
	for i in 30:
		var b := MeshInstance3D.new()
		b.mesh = BoxMesh.new()
		b.position = Vector3((i % 6) * 3.0 - 7.5, 0.5, -(i / 6) * 6.0 + 4.0)
		add_child(b)
		boxes.push_back(b)
func _process(_d: float) -> void:
	frame += 1
	if frame == 10:
		for b in boxes:
			b.position.x += 1.3
	if frame == 20:
		get_viewport().get_texture().get_image().save_png("/tmp/shadow_clear_%s.png" % OS.get_environment("TAG"))
		get_tree().quit()
