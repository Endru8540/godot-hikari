class_name HikariSurfaceMerge
extends RefCounted
## Merges the surfaces of a mesh that use the same material into one surface.
##
## VRoid exports split hair into dozens of surfaces with the same material (46 surfaces, 2 materials on the
## sample avatar). Every surface costs a draw call in each pass (colour, outline, shadows) and, for skinned meshes,
## one skinning dispatch per frame; on mobile GPUs those many small dispatches cost more than the vertices.
## Merging keeps the look: vertices, skin weights and blend shapes are carried over; only surfaces with the same
## material and the same vertex format are joined, in their original order.

## Merges the surfaces of p_instance's mesh in place. Surface override materials (as HikariToonRig sets them)
## count as the surface's material. Returns how many surfaces were removed.
static func merge_mesh_instance(p_instance: MeshInstance3D) -> int:
	var source := p_instance.mesh as ArrayMesh
	if source == null or source.get_surface_count() < 2:
		return 0
	var materials: Array[Material] = []
	for i in source.get_surface_count():
		var material := p_instance.get_surface_override_material(i)
		materials.push_back(material if material != null else source.surface_get_material(i))
	var merged := merge_mesh(source, materials)
	if merged == null:
		return 0
	var removed := source.get_surface_count() - merged.get_surface_count()
	p_instance.mesh = merged
	for i in merged.get_surface_count():
		p_instance.set_surface_override_material(i, null)
	return removed


## Returns a new mesh with the surfaces of p_mesh that share a material (p_materials[i] for surface i, or the
## surface's own material) and a vertex format joined, or null when nothing can be merged.
static func merge_mesh(p_mesh: ArrayMesh, p_materials: Array[Material] = []) -> ArrayMesh:
	var groups := {} # Key -> surface indices, in order.
	var order: Array = []
	for i in p_mesh.get_surface_count():
		var material: Material = p_materials[i] if i < p_materials.size() and p_materials[i] != null else p_mesh.surface_get_material(i)
		var key := "%d:%d:%d" % [material.get_instance_id() if material else 0, p_mesh.surface_get_format(i), p_mesh.surface_get_primitive_type(i)]
		if p_mesh.surface_get_primitive_type(i) != Mesh.PRIMITIVE_TRIANGLES:
			key += ":%d" % i # Only triangle lists are joined.
		if not groups.has(key):
			groups[key] = []
			order.push_back(key)
		groups[key].push_back(i)
	if order.size() == p_mesh.get_surface_count():
		return null

	var result := ArrayMesh.new()
	result.blend_shape_mode = p_mesh.blend_shape_mode
	for b in p_mesh.get_blend_shape_count():
		result.add_blend_shape(p_mesh.get_blend_shape_name(b))
	result.custom_aabb = p_mesh.custom_aabb
	for key in order:
		var indices: Array = groups[key]
		var first: int = indices[0]
		var arrays := p_mesh.surface_get_arrays(first)
		var blend_shapes := p_mesh.surface_get_blend_shape_arrays(first)
		for n in range(1, indices.size()):
			var other: int = indices[n]
			_append(arrays, p_mesh.surface_get_arrays(other))
			var other_blend := p_mesh.surface_get_blend_shape_arrays(other)
			for b in blend_shapes.size():
				_append(blend_shapes[b], other_blend[b])
		var format := p_mesh.surface_get_format(first)
		result.add_surface_from_arrays(p_mesh.surface_get_primitive_type(first), arrays, blend_shapes, {}, _flags(format))
		var surface := result.get_surface_count() - 1
		var material: Material = p_materials[first] if first < p_materials.size() and p_materials[first] != null else p_mesh.surface_get_material(first)
		result.surface_set_material(surface, material)
		result.surface_set_name(surface, p_mesh.surface_get_name(first))
	return result


# Appends the arrays of another surface (same format) to p_arrays; indices are offset by the vertex count.
static func _append(p_arrays: Array, p_other: Array) -> void:
	var offset := (p_arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() if p_arrays[Mesh.ARRAY_VERTEX] != null else 0
	for a in Mesh.ARRAY_MAX:
		if p_arrays[a] == null or p_other[a] == null:
			continue
		if a == Mesh.ARRAY_INDEX:
			var shifted: PackedInt32Array = p_other[a].duplicate()
			for i in shifted.size():
				shifted[i] += offset
			p_arrays[a] = (p_arrays[a] as PackedInt32Array) + shifted
		else:
			p_arrays[a] = p_arrays[a] + p_other[a]


static func _flags(p_format: int) -> int:
	var keep := Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS | Mesh.ARRAY_FLAG_USE_DYNAMIC_UPDATE | Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES
	for shift in [Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT, Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT, Mesh.ARRAY_FORMAT_CUSTOM2_SHIFT, Mesh.ARRAY_FORMAT_CUSTOM3_SHIFT]:
		keep |= Mesh.ARRAY_FORMAT_CUSTOM_MASK << shift
	return p_format & keep
