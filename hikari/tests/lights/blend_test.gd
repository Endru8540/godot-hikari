extends SceneTree
# Checks sparse blend shapes: exact readback of the blend shape arrays, and the rendered result.
# Usage: godot --path . --script blend_test.gd -- <out.png> <sparse:0|1> <mode:normalized|relative>

var frames := 0
var out_path := "user://blend.png"
var instance: MeshInstance3D

const GRID := 64
const SHAPES := 60

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_path = args[0]
	var sparse := (args[1] == "1") if args.size() > 1 else true
	var normalized := (args[2] == "normalized") if args.size() > 2 else true
	ProjectSettings.set_setting("rendering/hikari/memory/sparse_blend_shapes", sparse)

	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	for z in GRID:
		for x in GRID:
			verts.push_back(Vector3(x - GRID / 2.0, 0, z - GRID / 2.0) * 0.25)
			normals.push_back(Vector3.UP)
			uvs.push_back(Vector2(x, z) / float(GRID - 1))
	for z in GRID - 1:
		for x in GRID - 1:
			var i := z * GRID + x
			indices.append_array([i, i + 1, i + GRID, i + 1, i + GRID + 1, i + GRID])

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices

	# Each shape lifts a small disc of vertices, like a facial expression moving part of a face.
	var rng := RandomNumberGenerator.new()
	rng.seed = 777
	var shapes := []
	var mesh := ArrayMesh.new()
	for s in SHAPES:
		mesh.add_blend_shape("shape_%d" % s)
		var center := Vector2(rng.randf_range(4, GRID - 4), rng.randf_range(4, GRID - 4))
		var sv := verts.duplicate()
		var sn := normals.duplicate()
		for z in GRID:
			for x in GRID:
				var d := Vector2(x, z).distance_to(center)
				var i := z * GRID + x
				if d < 3.5:
					var lift := (3.5 - d) * 0.12
					if normalized:
						sv[i] = verts[i] + Vector3(0, lift, 0)
						sn[i] = Vector3(0.2, 1, 0).normalized()
					else:
						sv[i] = Vector3(0, lift, 0)
						sn[i] = Vector3(0.2, 1, 0).normalized()
				elif not normalized:
					sv[i] = Vector3.ZERO
		var shape_arrays := []
		shape_arrays.resize(Mesh.ARRAY_MAX)
		shape_arrays[Mesh.ARRAY_VERTEX] = sv
		shape_arrays[Mesh.ARRAY_NORMAL] = sn
		shapes.push_back(shape_arrays)
	mesh.blend_shape_mode = Mesh.BLEND_SHAPE_MODE_NORMALIZED if normalized else Mesh.BLEND_SHAPE_MODE_RELATIVE
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, shapes)

	# Exact readback: the renderer rebuilds the dense data from the sparse layout.
	var back: Array = mesh.surface_get_blend_shape_arrays(0)
	var mismatches := 0
	for s in SHAPES:
		var a: PackedVector3Array = back[s][Mesh.ARRAY_VERTEX]
		var b: PackedVector3Array = shapes[s][Mesh.ARRAY_VERTEX]
		for i in a.size():
			if not a[i].is_equal_approx(b[i]):
				mismatches += 1
	print("HIKARI_TEST blend readback mismatches=", mismatches, " sparse=", sparse, " normalized=", normalized)

	var root_3d := Node3D.new()
	root.add_child(root_3d)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-20, 60, 0)
	root_3d.add_child(light)
	var camera := Camera3D.new()
	camera.position = Vector3(0, 9, 9)
	camera.rotation_degrees = Vector3(-45, 0, 0)
	root_3d.add_child(camera)
	instance = MeshInstance3D.new()
	instance.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.9, 0.6, 0.5)
	instance.material_override = mat
	root_3d.add_child(instance)
	for s in SHAPES:
		var wv := rng.randf_range(-0.3, 1.0) if (s % 4) != 0 else 0.0
		instance.set_blend_shape_value(s, 0.0 if OS.get_environment("HK_ZERO") == "1" else wv * 3.0)

	process_frame.connect(_on_frame)

func _on_frame() -> void:
	frames += 1
	if frames == 8:
		root.get_texture().get_image().save_png(out_path)
		print("HIKARI_TEST saved ", out_path)
		quit()
