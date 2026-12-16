class_name BenchWorld
extends HikariWorldSource
## A procedural test world for HikariWorld (W-1): rolling hills and mountains, forests, villages and rocks, endless
## in every direction. Placeholder looks; what it measures is streaming, the quadtree LOD and the frame cost.
##
## Everything is a function of the absolute position, so any node can be built on any thread in any order, and
## neighbouring nodes of different detail meet (skirts hide the small height steps between them).

const LEAF_CELLS := 32 # Full-detail terrain: 64 m / 32 = 2 m cells.
const NODE_CELLS := 16 # Simplified terrain of bigger nodes.
const TREE_CANDIDATES := 40
const SNOW_HEIGHT := 150.0

var _continent := FastNoiseLite.new()
var _hills := FastNoiseLite.new()
var _detail := FastNoiseLite.new()
var _forest := FastNoiseLite.new()
var _village := FastNoiseLite.new()
var _terrain_material := StandardMaterial3D.new()
var _object_material := StandardMaterial3D.new()
var _tree_mesh: ArrayMesh
var _house_mesh: ArrayMesh
var _rock_mesh: ArrayMesh
var _tree_lod: Dictionary # Arrays for merging into node meshes.
var _house_lod: Dictionary


func _init() -> void:
	_continent.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_continent.frequency = 1.0 / 2600.0
	_continent.fractal_type = FastNoiseLite.FRACTAL_NONE
	_continent.seed = 11
	_hills.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_hills.frequency = 1.0 / 700.0
	_hills.fractal_octaves = 4
	_hills.seed = 23
	_detail.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_detail.frequency = 1.0 / 110.0
	_detail.fractal_octaves = 2
	_detail.seed = 37
	_forest.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_forest.frequency = 1.0 / 480.0
	_forest.fractal_octaves = 2
	_forest.seed = 41
	_village.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_village.frequency = 1.0 / 1300.0
	_village.fractal_type = FastNoiseLite.FRACTAL_NONE
	_village.seed = 53
	for material in [_terrain_material, _object_material]:
		material.vertex_color_use_as_albedo = true
		material.vertex_color_is_srgb = true
		material.roughness = 0.95
	# Skirts hang under the edges of the terrain; they must show from outside.
	_terrain_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_tree_mesh = _make_tree(false)
	_tree_lod = _tree_arrays(true)
	_house_mesh = _make_house()
	_house_lod = _house_arrays(true)
	_rock_mesh = _make_rock()


# --- Terrain --------------------------------------------------------------------------------------------------

func height_at(x: float, z: float) -> float:
	var c := _continent.get_noise_2d(x, z)
	var mountains := smoothstep(0.05, 0.6, c)
	return 22.0 + c * 30.0 + _hills.get_noise_2d(x, z) * (22.0 + 120.0 * mountains) + _detail.get_noise_2d(x, z) * 2.2


func forest_at(x: float, z: float, h: float) -> float:
	return smoothstep(0.02, 0.3, _forest.get_noise_2d(x, z)) * (1.0 - smoothstep(SNOW_HEIGHT - 40.0, SNOW_HEIGHT, h))


func _ground_color(x: float, z: float, h: float, n: Vector3) -> Color:
	var v := _detail.get_noise_2d(x * 3.1, z * 3.1)
	var grass := Color(0.36, 0.57, 0.24).lerp(Color(0.46, 0.6, 0.27), v * 0.5 + 0.5)
	var c := grass.lerp(Color(0.2, 0.36, 0.16), forest_at(x, z, h) * 0.8)
	c = c.lerp(Color(0.5, 0.48, 0.45), smoothstep(0.86, 0.68, n.y)) # Rock on steep slopes.
	c = c.lerp(Color(0.92, 0.94, 0.98), smoothstep(SNOW_HEIGHT - 10.0, SNOW_HEIGHT + 15.0, h) * smoothstep(0.6, 0.8, n.y))
	return c


# A grid of (cells + 1)^2 vertices over [ox, ox + size] x [oz, oz + size] (absolute), in local coordinates, with
# skirts around it. Heights come from a grid one cell wider, so normals at shared edges match the neighbours.
func _terrain_arrays(ox: float, oz: float, size: float, cells: int) -> Dictionary:
	var cell := size / cells
	var w := cells + 3 # One extra cell on every side for normals.
	var heights := PackedFloat32Array()
	heights.resize(w * w)
	for j in w:
		for i in w:
			heights[j * w + i] = height_at(ox + (i - 1) * cell, oz + (j - 1) * cell)
	var n := cells + 1
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	vertices.resize(n * n)
	normals.resize(n * n)
	colors.resize(n * n)
	for j in n:
		for i in n:
			var h := heights[(j + 1) * w + i + 1]
			var nx := heights[(j + 1) * w + i] - heights[(j + 1) * w + i + 2]
			var nz := heights[j * w + i + 1] - heights[(j + 2) * w + i + 1]
			var normal := Vector3(nx, 2.0 * cell, nz).normalized()
			var k := j * n + i
			vertices[k] = Vector3(i * cell, h, j * cell)
			normals[k] = normal
			colors[k] = _ground_color(ox + i * cell, oz + j * cell, h, normal)
	for j in cells:
		for i in cells:
			var k := j * n + i
			indices.append_array([k, k + 1, k + n, k + 1, k + n + 1, k + n])
	# Skirts: a strip from each edge down and a little outward, under the neighbour, so a neighbour drawn at another
	# detail never shows a gap, not even a pinhole seen from above.
	var depth := cell * 0.75 + 1.5
	var edges := [[], [], [], []]
	var outward := [Vector3(0, 0, -1), Vector3(0, 0, 1), Vector3(-1, 0, 0), Vector3(1, 0, 0)]
	for t in n:
		edges[0].push_back(t) # z = 0
		edges[1].push_back((n - 1) * n + t) # z = size
		edges[2].push_back(t * n) # x = 0
		edges[3].push_back(t * n + n - 1) # x = size
	for e in 4:
		var edge: Array = edges[e]
		var base := vertices.size()
		for k: int in edge:
			vertices.push_back(vertices[k] + (outward[e] as Vector3) * (cell * 0.3) - Vector3(0.0, depth, 0.0))
			normals.push_back(normals[k])
			colors.push_back(colors[k])
		for t in n - 1:
			var a: int = edge[t]
			var b: int = edge[t + 1]
			indices.append_array([a, b, base + t, b, base + t + 1, base + t])
	return {"vertices": vertices, "normals": normals, "colors": colors, "indices": indices, "heights": heights, "w": w}


func _commit(p_arrays: Dictionary) -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = p_arrays.vertices
	arrays[Mesh.ARRAY_NORMAL] = p_arrays.normals
	arrays[Mesh.ARRAY_COLOR] = p_arrays.colors
	arrays[Mesh.ARRAY_INDEX] = p_arrays.indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


# --- Objects --------------------------------------------------------------------------------------------------

# Trees, houses and rocks of a full-detail chunk, the same wherever it is asked from. Each entry:
# [absolute position, yaw, scale, colour tint].
func chunk_objects(p_chunk: Vector2i, p_size: float, p_small := true) -> Dictionary:
	# One random sequence per kind, so leaving out trees and rocks (coarse nodes) keeps the houses where they are.
	var seed_base := hash(Vector2i(p_chunk.x * 7919, p_chunk.y * 104729))
	var ox := p_chunk.x * p_size
	var oz := p_chunk.y * p_size
	var trees := []
	var houses := []
	var rocks := []
	if p_small:
		var rng := RandomNumberGenerator.new()
		rng.seed = seed_base
		for t in TREE_CANDIDATES:
			var x := ox + rng.randf() * p_size
			var z := oz + rng.randf() * p_size
			var keep_roll := rng.randf()
			var tint := Color(1, 1, 1).lerp(Color(0.85, 1.05, 0.8), rng.randf())
			var yaw := rng.randf() * TAU
			var scale := rng.randf_range(0.8, 1.45)
			var h := height_at(x, z)
			if keep_roll < forest_at(x, z, h) * 0.95 + 0.025 and h < SNOW_HEIGHT:
				var slope := absf(height_at(x + 1.0, z) - h) + absf(height_at(x, z + 1.0) - h)
				if slope < 0.7:
					trees.push_back([Vector3(x, h - 0.2, z), yaw, scale, tint])
		rng.seed = seed_base + 2
		for t in rng.randi_range(0, 5):
			var x := ox + rng.randf() * p_size
			var z := oz + rng.randf() * p_size
			rocks.push_back([Vector3(x, height_at(x, z) - 0.3, z), rng.randf() * TAU, rng.randf_range(0.5, 2.2), Color(1, 1, 1)])
	var village := _village.get_noise_2d(ox + p_size * 0.5, oz + p_size * 0.5)
	if village > 0.32:
		var rng := RandomNumberGenerator.new()
		rng.seed = seed_base + 1
		for t in rng.randi_range(1, 3):
			var x := ox + rng.randf_range(8.0, p_size - 8.0)
			var z := oz + rng.randf_range(8.0, p_size - 8.0)
			var yaw := floorf(rng.randf() * 4.0) * PI * 0.5 + rng.randf_range(-0.2, 0.2)
			var scale := rng.randf_range(0.85, 1.3)
			# A light tint per house (it colours walls and roof alike).
			var tint := Color(1, 1, 1).lerp([Color(1.0, 0.92, 0.88), Color(0.9, 0.95, 1.05), Color(0.95, 1.02, 0.92)][rng.randi_range(0, 2)], rng.randf())
			var h := height_at(x, z)
			var slope := absf(height_at(x + 4.0, z) - h) + absf(height_at(x, z + 4.0) - h)
			if slope < 1.6 and h < SNOW_HEIGHT - 30.0:
				houses.push_back([Vector3(x, h - 0.5, z), yaw, scale, tint])
	return {"trees": trees, "houses": houses, "rocks": rocks}


# --- Nodes ----------------------------------------------------------------------------------------------------

func build_node(p_level: int, p_index: Vector2i, p_size: float) -> Node3D:
	var ox := p_index.x * p_size
	var oz := p_index.y * p_size
	var root := Node3D.new()
	if p_level == 0:
		var t := _terrain_arrays(ox, oz, p_size, LEAF_CELLS)
		var terrain := MeshInstance3D.new()
		terrain.mesh = _commit(t)
		terrain.material_override = _terrain_material
		root.add_child(terrain)
		# Collision heights (row-major, z then x) for HikariWorld.
		var w: int = t.w
		var heights := PackedFloat32Array()
		heights.resize((LEAF_CELLS + 1) * (LEAF_CELLS + 1))
		var src: PackedFloat32Array = t.heights
		for j in LEAF_CELLS + 1:
			for i in LEAF_CELLS + 1:
				heights[j * (LEAF_CELLS + 1) + i] = src[(j + 1) * w + i + 1]
		root.set_meta("hikari_collision", {"resolution": LEAF_CELLS, "cell": p_size / LEAF_CELLS, "heights": heights})
		var objects := chunk_objects(p_index, p_size)
		var origin := Vector3(ox, 0.0, oz)
		for kind in [["trees", _tree_mesh], ["houses", _house_mesh], ["rocks", _rock_mesh]]:
			var list: Array = objects[kind[0]]
			if list.is_empty():
				continue
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_colors = true
			mm.mesh = kind[1]
			mm.instance_count = list.size()
			for i in list.size():
				var o: Array = list[i]
				var basis := Basis(Vector3.UP, o[1]).scaled(Vector3.ONE * float(o[2]))
				mm.set_instance_transform(i, Transform3D(basis, (o[0] as Vector3) - origin))
				mm.set_instance_color(i, o[3])
			var instance := MultiMeshInstance3D.new()
			instance.multimesh = mm
			instance.material_override = _object_material
			root.add_child(instance)
		return root

	# A bigger node: one mesh with simplified terrain and the objects that still read at its distance.
	var arrays := _terrain_arrays(ox, oz, p_size, NODE_CELLS)
	var chunks := int(p_size / 64.0)
	var origin := Vector3(ox, 0.0, oz)
	for cz in chunks:
		for cx in chunks:
			var objects := chunk_objects(Vector2i(p_index.x * chunks + cx, p_index.y * chunks + cz), 64.0, p_level <= 2)
			if p_level <= 2:
				var trees: Array = objects.trees
				for i in trees.size():
					# Level 2 keeps every third tree, a bit bigger.
					if p_level == 2 and i % 3 != 0:
						continue
					var o: Array = trees[i]
					var s: float = o[2] * (1.35 if p_level == 2 else 1.0)
					_merge(arrays, _tree_lod, Transform3D(Basis(Vector3.UP, o[1]).scaled(Vector3.ONE * s), (o[0] as Vector3) - origin), o[3])
			if p_level <= 3:
				for o: Array in objects.houses:
					_merge(arrays, _house_lod, Transform3D(Basis(Vector3.UP, o[1]).scaled(Vector3.ONE * float(o[2])), (o[0] as Vector3) - origin), o[3])
	var mesh := MeshInstance3D.new()
	mesh.mesh = _commit(arrays)
	mesh.material_override = _terrain_material
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF # Beyond the shadow distance.
	root.add_child(mesh)
	return root


func _merge(r_arrays: Dictionary, p_src: Dictionary, p_xform: Transform3D, p_tint: Color) -> void:
	var base: int = r_arrays.vertices.size()
	var src_v: PackedVector3Array = p_src.vertices
	var src_n: PackedVector3Array = p_src.normals
	var src_c: PackedColorArray = p_src.colors
	for i in src_v.size():
		r_arrays.vertices.push_back(p_xform * src_v[i])
		r_arrays.normals.push_back((p_xform.basis * src_n[i]).normalized())
		r_arrays.colors.push_back(src_c[i] * p_tint)
	for index: int in p_src.indices:
		r_arrays.indices.push_back(base + index)


# --- Object meshes --------------------------------------------------------------------------------------------

func _add_prism(r: Dictionary, p_sides: int, p_r0: float, p_r1: float, p_y0: float, p_y1: float, p_c0: Color, p_c1: Color, p_offset := Vector3.ZERO) -> void:
	# A tapered prism (cone when p_r1 = 0), flat shaded per side.
	for s in p_sides:
		var a0 := TAU * s / p_sides
		var a1 := TAU * (s + 1) / p_sides
		var d0 := Vector3(cos(a0), 0, sin(a0))
		var d1 := Vector3(cos(a1), 0, sin(a1))
		var p0 := p_offset + d0 * p_r0 + Vector3(0, p_y0, 0)
		var p1 := p_offset + d1 * p_r0 + Vector3(0, p_y0, 0)
		var p2 := p_offset + d1 * p_r1 + Vector3(0, p_y1, 0)
		var p3 := p_offset + d0 * p_r1 + Vector3(0, p_y1, 0)
		var normal := (p1 - p0).cross(p3 - p0).normalized()
		if normal.dot(d0 + d1) < 0.0:
			normal = -normal
		var base: int = r.vertices.size()
		r.vertices.append_array([p0, p1, p2, p3])
		r.normals.append_array([normal, normal, normal, normal])
		r.colors.append_array([p_c0, p_c0, p_c1, p_c1])
		r.indices.append_array([base, base + 2, base + 1, base, base + 3, base + 2])


func _add_blob(r: Dictionary, p_center: Vector3, p_radius: Vector3, p_subdiv: int, p_bottom: Color, p_top: Color) -> void:
	# A smooth-shaded subdivided octahedron: round canopies and rocks.
	var verts := [Vector3(1, 0, 0), Vector3(-1, 0, 0), Vector3(0, 1, 0), Vector3(0, -1, 0), Vector3(0, 0, 1), Vector3(0, 0, -1)]
	var faces := [[2, 4, 0], [2, 0, 5], [2, 5, 1], [2, 1, 4], [3, 0, 4], [3, 5, 0], [3, 1, 5], [3, 4, 1]]
	for _s in p_subdiv:
		var next := []
		var mid := {}
		for f: Array in faces:
			var m := []
			for e in 3:
				var a: int = f[e]
				var b: int = f[(e + 1) % 3]
				var key := Vector2i(mini(a, b), maxi(a, b))
				if not mid.has(key):
					mid[key] = verts.size()
					verts.push_back(((verts[a] as Vector3) + (verts[b] as Vector3)).normalized())
				m.push_back(mid[key])
			next.append_array([[f[0], m[0], m[2]], [m[0], f[1], m[1]], [m[2], m[1], f[2]], [m[0], m[1], m[2]]])
		faces = next
	var base: int = r.vertices.size()
	for v: Vector3 in verts:
		r.vertices.push_back(p_center + v * p_radius)
		r.normals.push_back((v / p_radius).normalized())
		r.colors.push_back(p_bottom.lerp(p_top, v.y * 0.5 + 0.5))
	for f: Array in faces:
		r.indices.append_array([base + f[0], base + f[1], base + f[2]])


func _empty() -> Dictionary:
	return {"vertices": PackedVector3Array(), "normals": PackedVector3Array(), "colors": PackedColorArray(), "indices": PackedInt32Array()}


func _tree_arrays(p_lod: bool) -> Dictionary:
	var r := _empty()
	var dark := Color(0.16, 0.33, 0.14)
	var light := Color(0.36, 0.6, 0.26)
	if p_lod:
		_add_blob(r, Vector3(0, 4.0, 0), Vector3(2.4, 2.6, 2.4), 0, dark, light)
	else:
		_add_prism(r, 6, 0.28, 0.2, 0.0, 2.6, Color(0.36, 0.25, 0.17), Color(0.42, 0.3, 0.2))
		_add_blob(r, Vector3(0, 3.9, 0), Vector3(2.3, 2.0, 2.3), 2, dark, light)
		_add_blob(r, Vector3(0.5, 5.3, 0.3), Vector3(1.5, 1.4, 1.5), 1, dark.lerp(light, 0.4), light)
	return r


func _make_tree(p_lod: bool) -> ArrayMesh:
	return _commit(_tree_arrays(p_lod))


func _house_arrays(p_lod: bool) -> Dictionary:
	var r := _empty()
	var wall := Color(0.9, 0.85, 0.74)
	var roof := Color(0.62, 0.25, 0.2)
	# Walls: a 4-sided prism rotated so its sides face the axes.
	var walls := _empty()
	_add_prism(walls, 4, 3.6, 3.6, 0.0, 3.6, wall.darkened(0.15), wall)
	var xf := Transform3D(Basis(Vector3.UP, PI * 0.25), Vector3.ZERO)
	_merge(r, walls, xf, Color(1, 1, 1))
	# Roof: a pyramid with an overhang.
	var top := _empty()
	_add_prism(top, 4, 4.3, 0.0, 3.6, 6.0, roof.darkened(0.2), roof)
	_merge(r, top, xf, Color(1, 1, 1))
	if not p_lod:
		# A door.
		var door := _empty()
		_add_prism(door, 4, 0.75, 0.75, 0.0, 2.0, Color(0.35, 0.24, 0.16), Color(0.35, 0.24, 0.16), Vector3(0, 0, 0))
		_merge(r, door, Transform3D(Basis(Vector3.UP, PI * 0.25).scaled(Vector3(1, 1, 0.2)), Vector3(0, 0, 2.55)), Color(1, 1, 1))
	return r


func _make_house() -> ArrayMesh:
	return _commit(_house_arrays(false))


func _make_rock() -> ArrayMesh:
	var r := _empty()
	_add_blob(r, Vector3(0, 0.35, 0), Vector3(1.0, 0.7, 0.85), 1, Color(0.42, 0.41, 0.4), Color(0.6, 0.59, 0.57))
	return _commit(r)
