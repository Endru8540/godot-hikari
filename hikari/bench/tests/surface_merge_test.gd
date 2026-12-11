extends Node3D
# Renders a toon character, merges its surfaces by material (HikariSurfaceMerge) and renders it again from the
# same view; saves /tmp/merge_before.png and /tmp/merge_after.png and prints the surface counts.

var frame := 0
var character: Node3D

func _ready() -> void:
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.8, 0.85, 0.9)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.5, 0.5, 0.55)
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, 150, 0)
	sun.shadow_enabled = true
	add_child(sun)
	character = load("res://models/avatar_d.glb").instantiate()
	var rig := HikariToonRig.new()
	rig.merge_surfaces = false # The test merges by itself, after a first render.
	character.add_child(rig)
	add_child(character)
	var camera := Camera3D.new()
	camera.fov = 35.0
	camera.position = Vector3(0.6, 1.3, -1.9) * (float(OS.get_environment("MERGE_DISTANCE")) if OS.get_environment("MERGE_DISTANCE") != "" else 1.0)
	add_child(camera)
	camera.look_at(Vector3(0, 1.0, 0))

func _surface_count() -> int:
	var count := 0
	for mi in character.find_children("*", "MeshInstance3D", true, false):
		count += (mi as MeshInstance3D).mesh.get_surface_count()
	return count

func _process(_d: float) -> void:
	frame += 1
	if frame == 7 or frame == 15:
		print("MERGE primitives ", Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME), " draws ", Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	if frame == 8:
		get_viewport().get_texture().get_image().save_png("/tmp/merge_before.png")
		var before := _surface_count()
		for mi in character.find_children("*", "MeshInstance3D", true, false):
			HikariSurfaceMerge.merge_mesh_instance(mi)
		print("MERGE surfaces ", before, " -> ", _surface_count())
	if frame == 16:
		get_viewport().get_texture().get_image().save_png("/tmp/merge_after.png")
		get_tree().quit()
