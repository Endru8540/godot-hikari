class_name HikariOutlineNormals
extends RefCounted
## Bakes smoothed normals for the Hikari outline into CUSTOM0, so the inverted hull does not break apart where a
## mesh has hard edges (split normals at seams, creases, UV borders).
##
## For each vertex, the normals of all vertices at the same position (across every surface of the mesh) are
## averaged. The result is stored relative to the vertex's own tangent frame (tangent, binormal, normal), because
## skinning and blend shapes move NORMAL and TANGENT but not CUSTOM0: the outline shader rebuilds the smoothed
## normal from the deformed frame. Meshes without tangents get them generated first.
##
## Use bake_importer_mesh() at import (see HikariOutlineImportPlugin; LODs are kept) or bake_mesh() at runtime
## (returns a new ArrayMesh; LODs of the source are not carried over). Skin weights and blend shapes are kept.

## Vertices closer than this (in mesh units) count as the same position.
const WELD_DISTANCE := 1e-4


## Returns a copy of p_mesh with the smoothed outline normals in CUSTOM0.
static func bake_mesh(p_mesh: Mesh) -> ArrayMesh:
	var surfaces: Array[Dictionary] = []
	for i in p_mesh.get_surface_count():
		var arrays := p_mesh.surface_get_arrays(i)
		var blend_shapes: Array = []
		if p_mesh is ArrayMesh:
			blend_shapes = (p_mesh as ArrayMesh).surface_get_blend_shape_arrays(i)
		surfaces.push_back({
			"arrays": arrays,
			"blend_shapes": blend_shapes,
			"primitive": Mesh.PRIMITIVE_TRIANGLES if not (p_mesh is ArrayMesh) else (p_mesh as ArrayMesh).surface_get_primitive_type(i),
			"material": p_mesh.surface_get_material(i),
			"name": (p_mesh as ArrayMesh).surface_get_name(i) if p_mesh is ArrayMesh else "",
			"format": (p_mesh as ArrayMesh).surface_get_format(i) if p_mesh is ArrayMesh else 0,
		})
	_bake(surfaces)

	var result := ArrayMesh.new()
	if p_mesh is ArrayMesh:
		var source := p_mesh as ArrayMesh
		result.blend_shape_mode = source.blend_shape_mode
		for b in source.get_blend_shape_count():
			result.add_blend_shape(source.get_blend_shape_name(b))
		result.custom_aabb = source.custom_aabb
		result.shadow_mesh = source.shadow_mesh
	for s in surfaces:
		result.add_surface_from_arrays(s["primitive"], s["arrays"], s["blend_shapes"], {}, _flags(s["format"]))
		var index := result.get_surface_count() - 1
		result.surface_set_material(index, s["material"])
		if not String(s["name"]).is_empty():
			result.surface_set_name(index, s["name"])
	return result


## Adds the smoothed outline normals to p_mesh in place (for import, before LODs and shadow meshes are generated).
static func bake_importer_mesh(p_mesh: ImporterMesh) -> void:
	var surfaces: Array[Dictionary] = []
	for i in p_mesh.get_surface_count():
		var blend_shapes: Array = []
		for b in p_mesh.get_blend_shape_count():
			blend_shapes.push_back(p_mesh.get_surface_blend_shape_arrays(i, b))
		var lods := {}
		for l in p_mesh.get_surface_lod_count(i):
			lods[p_mesh.get_surface_lod_size(i, l)] = p_mesh.get_surface_lod_indices(i, l)
		surfaces.push_back({
			"arrays": p_mesh.get_surface_arrays(i),
			"blend_shapes": blend_shapes,
			"lods": lods,
			"primitive": p_mesh.get_surface_primitive_type(i),
			"material": p_mesh.get_surface_material(i),
			"name": p_mesh.get_surface_name(i),
			"format": p_mesh.get_surface_format(i),
		})
	_bake(surfaces)

	var blend_shape_names: Array[String] = []
	for b in p_mesh.get_blend_shape_count():
		blend_shape_names.push_back(p_mesh.get_blend_shape_name(b))
	var blend_shape_mode := p_mesh.get_blend_shape_mode()
	p_mesh.clear()
	for name in blend_shape_names:
		p_mesh.add_blend_shape(name)
	p_mesh.set_blend_shape_mode(blend_shape_mode)
	for s in surfaces:
		p_mesh.add_surface(s["primitive"], s["arrays"], s["blend_shapes"], s["lods"], s["material"], s["name"], _flags(s["format"]))


# Keeps the surface flags that are not about which arrays exist, and sets CUSTOM0 to RGBA8 SNORM.
static func _flags(p_format: int) -> int:
	var keep := Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS | Mesh.ARRAY_FLAG_USE_DYNAMIC_UPDATE | Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES
	for shift in [Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT, Mesh.ARRAY_FORMAT_CUSTOM2_SHIFT, Mesh.ARRAY_FORMAT_CUSTOM3_SHIFT]:
		keep |= Mesh.ARRAY_FORMAT_CUSTOM_MASK << shift
	return (p_format & keep) | (Mesh.ARRAY_CUSTOM_RGBA8_SNORM << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)


static func _bake(p_surfaces: Array[Dictionary]) -> void:
	# Only triangle surfaces with normals get an outline normal; the others are left as they are.
	var baked: Array[bool] = []
	for s in p_surfaces:
		var arrays: Array = s["arrays"]
		var ok: bool = s["primitive"] == Mesh.PRIMITIVE_TRIANGLES and arrays[Mesh.ARRAY_VERTEX] != null and arrays[Mesh.ARRAY_NORMAL] != null
		if ok and arrays[Mesh.ARRAY_TANGENT] == null:
			_generate_tangents(s)
			arrays = s["arrays"]
			ok = arrays[Mesh.ARRAY_TANGENT] != null
		baked.push_back(ok)

	# Sum the normals per welded position, over all surfaces of the mesh.
	var sums := {}
	for i in p_surfaces.size():
		if not baked[i]:
			continue
		var arrays: Array = p_surfaces[i]["arrays"]
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		for v in vertices.size():
			var key := _key(vertices[v])
			sums[key] = sums.get(key, Vector3.ZERO) + normals[v]

	for i in p_surfaces.size():
		if not baked[i]:
			continue
		var arrays: Array = p_surfaces[i]["arrays"]
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var tangents: PackedFloat32Array = arrays[Mesh.ARRAY_TANGENT]
		var custom := PackedByteArray()
		custom.resize(vertices.size() * 4)
		for v in vertices.size():
			var n := normals[v].normalized()
			var smooth: Vector3 = sums[_key(vertices[v])]
			smooth = smooth.normalized() if smooth.length_squared() > 1e-12 else n
			var t := Vector3(tangents[v * 4], tangents[v * 4 + 1], tangents[v * 4 + 2])
			t = (t - n * n.dot(t)).normalized() # Gram-Schmidt, as the shader's frame is orthonormal too.
			var b := n.cross(t) * (1.0 if tangents[v * 4 + 3] >= 0.0 else -1.0)
			var local := Vector3(t.dot(smooth), b.dot(smooth), n.dot(smooth))
			custom[v * 4] = _snorm8(local.x)
			custom[v * 4 + 1] = _snorm8(local.y)
			custom[v * 4 + 2] = _snorm8(local.z)
			custom[v * 4 + 3] = 127 # w = 1 marks a baked vertex (an unbaked mesh reads 0).
		arrays[Mesh.ARRAY_CUSTOM0] = custom


static func _key(p_position: Vector3) -> Vector3i:
	return Vector3i((p_position / WELD_DISTANCE).round())


static func _snorm8(p_value: float) -> int:
	return int(roundf(clampf(p_value, -1.0, 1.0) * 127.0)) & 0xFF


static func _generate_tangents(p_surface: Dictionary) -> void:
	var arrays: Array = p_surface["arrays"]
	if arrays[Mesh.ARRAY_TEX_UV] == null:
		return
	var tool := SurfaceTool.new()
	tool.create_from_arrays(arrays, Mesh.PRIMITIVE_TRIANGLES)
	tool.generate_tangents()
	var with_tangents := tool.commit_to_arrays()
	if with_tangents[Mesh.ARRAY_TANGENT] == null or (with_tangents[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() != (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size():
		return # The vertex layout changed; leave this surface without an outline normal.
	arrays[Mesh.ARRAY_TANGENT] = with_tangents[Mesh.ARRAY_TANGENT]
