class_name HikariSurfaceMerge
extends RefCounted
## Merges the surfaces of a mesh that use the same material into one surface.
##
## VRoid exports split hair into dozens of surfaces with the same material (46 surfaces, 2 materials on the
## sample avatar). Every surface costs a draw call in each pass (colour, outline, shadows) and, for skinned meshes,
## one skinning dispatch per frame; on mobile GPUs those many small dispatches cost more than the vertices.
## Merging keeps the look: vertices, skin weights and blend shapes are carried over; only surfaces with the same
## material and the same vertex format are joined, in their original order. LODs are generated again for the merged
## surfaces, as the scene importer does.

## Normal merge angle for LOD generation, the scene importer's default.
const LOD_NORMAL_MERGE_ANGLE := 20.0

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
	var merged := merge_mesh(source, materials, _skin_pose_transforms(p_instance))
	if merged == null:
		return 0
	var removed := source.get_surface_count() - merged.get_surface_count()
	p_instance.mesh = merged
	for i in merged.get_surface_count():
		p_instance.set_surface_override_material(i, null)
	return removed


## Returns a new mesh with the surfaces of p_mesh that share a material (p_materials[i] for surface i, or the
## surface's own material) and a vertex format joined, or null when nothing can be merged.
## p_skin_pose_transforms: for skinned meshes, the bind pose of each skin bind in the rest pose (as the importer
## passes them to LOD generation), so LODs are simplified in the posed shape.
static func merge_mesh(p_mesh: ArrayMesh, p_materials: Array[Material] = [], p_skin_pose_transforms: Array = []) -> ArrayMesh:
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

	var importer := ImporterMesh.new()
	importer.set_blend_shape_mode(p_mesh.blend_shape_mode)
	for b in p_mesh.get_blend_shape_count():
		importer.add_blend_shape(p_mesh.get_blend_shape_name(b))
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
		var material: Material = p_materials[first] if first < p_materials.size() and p_materials[first] != null else p_mesh.surface_get_material(first)
		importer.add_surface(p_mesh.surface_get_primitive_type(first), arrays, blend_shapes, {}, material, p_mesh.surface_get_name(first), _flags(p_mesh.surface_get_format(first)))
	importer.generate_lods(LOD_NORMAL_MERGE_ANGLE, 0.0, p_skin_pose_transforms)
	var result := importer.get_mesh()
	result.custom_aabb = p_mesh.custom_aabb
	return result


# The bind poses in the skeleton's rest pose, as ResourceImporterScene builds them for LOD generation.
static func _skin_pose_transforms(p_instance: MeshInstance3D) -> Array:
	var result := []
	var skin := p_instance.skin
	var skeleton := p_instance.get_node_or_null(p_instance.skeleton) as Skeleton3D
	if skin == null or skeleton == null:
		return result
	for i in skin.get_bind_count():
		var bind_name := skin.get_bind_name(i)
		var bone := skeleton.find_bone(bind_name) if not String(bind_name).is_empty() else skin.get_bind_bone(i)
		if bone < 0 or bone >= skeleton.get_bone_count():
			return []
		result.push_back(skeleton.get_bone_global_rest(bone) * skin.get_bind_pose(i))
	return result


## Merges the surfaces of p_mesh in place, for import (before LODs are generated). Returns how many were removed.
static func merge_importer_mesh(p_mesh: ImporterMesh) -> int:
	var groups := {}
	var order: Array = []
	for i in p_mesh.get_surface_count():
		var material := p_mesh.get_surface_material(i)
		var key := "%d:%d:%d" % [material.get_instance_id() if material else 0, p_mesh.get_surface_format(i), p_mesh.get_surface_primitive_type(i)]
		if p_mesh.get_surface_primitive_type(i) != Mesh.PRIMITIVE_TRIANGLES or p_mesh.get_surface_lod_count(i) > 0:
			key += ":%d" % i # Only triangle lists without LODs yet are joined.
		if not groups.has(key):
			groups[key] = []
			order.push_back(key)
		groups[key].push_back(i)
	var removed := p_mesh.get_surface_count() - order.size()
	if removed == 0:
		return 0
	var surfaces := []
	for key in order:
		var indices: Array = groups[key]
		var first: int = indices[0]
		var arrays := p_mesh.get_surface_arrays(first)
		var blend_shapes := []
		for b in p_mesh.get_blend_shape_count():
			blend_shapes.push_back(p_mesh.get_surface_blend_shape_arrays(first, b))
		for n in range(1, indices.size()):
			var other: int = indices[n]
			_append(arrays, p_mesh.get_surface_arrays(other))
			for b in blend_shapes.size():
				_append(blend_shapes[b], p_mesh.get_surface_blend_shape_arrays(other, b))
		surfaces.push_back([p_mesh.get_surface_primitive_type(first), arrays, blend_shapes, p_mesh.get_surface_material(first), p_mesh.get_surface_name(first), _flags(p_mesh.get_surface_format(first))])
	var names: Array[String] = []
	for b in p_mesh.get_blend_shape_count():
		names.push_back(p_mesh.get_blend_shape_name(b))
	var mode := p_mesh.get_blend_shape_mode()
	p_mesh.clear()
	for blend_name in names:
		p_mesh.add_blend_shape(blend_name)
	p_mesh.set_blend_shape_mode(mode)
	for surface in surfaces:
		p_mesh.add_surface(surface[0], surface[1], surface[2], {}, surface[3], surface[4], surface[5])
	return removed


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
