extends SceneTree
# Times BenchWorld node builds: godot --headless --path hikari/bench -s res://tests/build_prof.gd
func _init() -> void:
	var t := Time.get_ticks_usec()
	var src := BenchWorld.new()
	print("init ms ", (Time.get_ticks_usec() - t) / 1000.0)
	for i in 4:
		t = Time.get_ticks_usec()
		var objects := src.chunk_objects(Vector2i(i, 3), 64.0)
		var t1 := Time.get_ticks_usec()
		var terrain := src._terrain_arrays(i * 64.0, 192.0, 64.0, 32)
		var t2 := Time.get_ticks_usec()
		var n := src.build_node(0, Vector2i(i, 3), 64.0)
		var t3 := Time.get_ticks_usec()
		var count := 0
		for k in objects:
			count += objects[k].size()
		print("leaf objects ms %.1f (%d) terrain ms %.1f build ms %.1f" % [(t1 - t) / 1000.0, count, (t2 - t1) / 1000.0, (t3 - t2) / 1000.0])
		n.free()
	for l in [1, 2, 3, 4]:
		t = Time.get_ticks_usec()
		src.build_node(l, Vector2i(1, 1), 64.0 * (1 << l)).free()
		print("level ", l, " ms ", (Time.get_ticks_usec() - t) / 1000.0)
	quit()
