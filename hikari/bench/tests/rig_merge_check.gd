extends Node3D
# Loads 8 characters with HikariToonRig (merge_surfaces on by default) and prints the load time and the
# surface count of a character.
func _ready() -> void:
	var scene := load("res://models/avatar_d.glb") as PackedScene
	var t := Time.get_ticks_usec()
	var last: Node
	for i in 8:
		var c := scene.instantiate()
		c.add_child(HikariToonRig.new())
		add_child(c)
		last = c
	var surfaces := 0
	for mi in last.find_children("*", "MeshInstance3D", true, false):
		surfaces += (mi as MeshInstance3D).mesh.get_surface_count()
	print("RIGMERGE 8 characters ", (Time.get_ticks_usec() - t) / 1000.0, " ms, surfaces ", surfaces)
	get_tree().quit()
