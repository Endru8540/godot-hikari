class_name BenchWorld
extends HikariWorldSource
## A procedural test world for HikariWorld: rolling meadows and mountains, broadleaf and conifer forests with
## blossom and autumn groves, bushes, boulders and cliff rocks, endless in every direction. Textured terrain and the
## plants of BenchNature (from the "Azure Meadow" project); grass comes from BenchGrass around the player.
##
## Everything is a function of the absolute position, so any node can be built on any thread in any order, and
## neighbouring nodes of different detail meet (skirts hide the small height steps between them).

const LEAF_CELLS := 32 # Full-detail terrain: 64 m / 32 = 2 m cells.
const NODE_CELLS := 16 # Simplified terrain of bigger nodes.
const TREE_CANDIDATES := 44
const SNOW_HEIGHT := 150.0
const WATER_LEVEL := 4.0 # Lakes fill the low ground (BenchWater); clean sand on their shores.

var nature: BenchNature
var _continent := FastNoiseLite.new()
var _hills := FastNoiseLite.new()
var _detail := FastNoiseLite.new()
var _forest := FastNoiseLite.new()
var _grove := FastNoiseLite.new()
var _meadow := FastNoiseLite.new()
var _paths := FastNoiseLite.new()
var _macro := FastNoiseLite.new()
var _river := FastNoiseLite.new()
var _terrace := FastNoiseLite.new()
var _karst := FastNoiseLite.new()
var _ruins := FastNoiseLite.new()


func _init() -> void:
	HikariWorld.ensure_shader_globals() # The nature shaders use hikari_world_origin.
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
	_grove.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_grove.frequency = 1.0 / 260.0
	_grove.fractal_type = FastNoiseLite.FRACTAL_NONE
	_grove.seed = 53
	_meadow.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_meadow.frequency = 1.0 / 340.0
	_meadow.fractal_type = FastNoiseLite.FRACTAL_NONE
	_meadow.seed = 61
	# Footpaths: where this noise crosses zero (long winding lines a few hundred metres apart).
	_paths.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_paths.frequency = 1.0 / 420.0
	_paths.fractal_octaves = 2
	_paths.seed = 71
	# Large soft light and dark patches on the grass (were two texture reads per pixel in the shaders).
	_macro.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_macro.frequency = 1.0 / 90.0
	_macro.fractal_octaves = 2
	_macro.seed = 83
	# Rivers: winding valleys where this noise crosses zero, cut down below the lake level (the lakes' water fills
	# them), so lakes are joined by rivers; they fade out up in the mountains.
	_river.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_river.frequency = 1.0 / 1100.0
	_river.fractal_octaves = 2
	_river.seed = 97
	# Highlands with terraces: flat shelves and steep rock steps (mesas), in their own zones.
	_terrace.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_terrace.frequency = 1.0 / 1500.0
	_terrace.fractal_type = FastNoiseLite.FRACTAL_NONE
	_terrace.seed = 101
	# Karst: tall stone pillars rising from the low ground and the water.
	_karst.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_karst.frequency = 1.0 / 1300.0
	_karst.fractal_type = FastNoiseLite.FRACTAL_NONE
	_karst.seed = 113
	# Ruins: old stone sites here and there (columns in a ring, an arch, broken walls).
	_ruins.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_ruins.frequency = 1.0 / 700.0
	_ruins.fractal_type = FastNoiseLite.FRACTAL_NONE
	_ruins.seed = 127
	nature = BenchNature.new()


# --- Ground ---------------------------------------------------------------------------------------------------

func height_at(x: float, z: float) -> float:
	var c := _continent.get_noise_2d(x, z)
	var mountains := smoothstep(0.05, 0.6, c)
	var detail := _detail.get_noise_2d(x, z)
	var h := 22.0 + c * 30.0 + _hills.get_noise_2d(x, z) * (22.0 + 120.0 * mountains)
	# Plateaus (mesas): raised flat tops in one or two tiers with steep rock walls (the walls become rock and get
	# cliff stones), in their highland zones.
	var tz := terrace_at(x, z) * (1.0 - mountains * 0.7)
	if tz > 0.0:
		var m := _terrace.get_noise_2d(x * 3.3 + 200.0, z * 3.3) + detail * 0.03
		var lift := 18.0 * smoothstep(0.05, 0.085, m) + 14.0 * smoothstep(0.32, 0.355, m)
		h += lift * tz * smoothstep(WATER_LEVEL + 2.0, WATER_LEVEL + 8.0, h)
	h += detail * 2.2
	# Rivers: a sandy bed below the water, sloping banks, a wider valley around them.
	var rv := river_at(x, z)
	if rv > 0.0:
		var bed := WATER_LEVEL - 4.2 + detail * 0.5   # deep enough to read as water, not a sandy flat under a film
		h = lerpf(h, minf(h, bed), rv)
	return h


## Which tree grows here: conifers up high, blossom and autumn groves where the grove field says, broadleaf elsewhere.
func tree_kind_at(x: float, z: float, h: float) -> String:
	var grove := _grove.get_noise_2d(x, z)
	if h > 80.0 or _continent.get_noise_2d(x, z) > 0.3:
		return "conifer"
	if grove > 0.42:
		return "blossom"
	if grove < -0.48:
		return "autumn"
	return "broadleaf"


## Terraced highland zone (0..1).
func terrace_at(x: float, z: float) -> float:
	return smoothstep(0.1, 0.3, _terrace.get_noise_2d(x - 1517.0, z + 811.0))


## River valley (0..1): 1 in the river bed, falling over the banks and the valley sides.
func river_at(x: float, z: float) -> float:
	var n := absf(_river.get_noise_2d(x + 3721.0, z - 1913.0) + _detail.get_noise_2d(x * 0.5, z * 0.5) * 0.015)
	var on := 1.0 - smoothstep(0.35, 0.6, _continent.get_noise_2d(x, z)) # Not up in the high mountains.
	return (1.0 - smoothstep(0.016, 0.075, n)) * on


## Karst zone (0..1): stone pillars on the low ground.
func karst_at(x: float, z: float) -> float:
	return smoothstep(0.32, 0.6, _karst.get_noise_2d(x + 917.0, z + 2311.0))


func forest_at(x: float, z: float, h: float) -> float:
	return smoothstep(0.02, 0.3, _forest.get_noise_2d(x, z)) * (1.0 - smoothstep(SNOW_HEIGHT - 40.0, SNOW_HEIGHT, h))


## Footpath at a point (0..1): winding earth paths across the meadows, fading out on steep and high ground.
## p_cell: spacing of the samples (metres); coarse terrain widens the path so it stays continuous, and fainter.
func path_at(x: float, z: float, h: float, p_cell := 2.0) -> float:
	var n := absf(_paths.get_noise_2d(x, z) + _detail.get_noise_2d(x * 4.0, z * 4.0) * 0.012)
	var widen := maxf(p_cell - 2.0, 0.0) * 0.0011
	var faint := clampf(6.0 / p_cell, 0.3, 1.0)
	return (1.0 - smoothstep(0.012 + widen, 0.024 + widen, n)) * faint * (1.0 - smoothstep(SNOW_HEIGHT - 50.0, SNOW_HEIGHT - 20.0, h))


## Normal of the ground at a point (from heights one metre apart).
func normal_at(x: float, z: float) -> Vector3:
	return Vector3(height_at(x - 1.0, z) - height_at(x + 1.0, z), 2.0, height_at(x, z - 1.0) - height_at(x, z + 1.0)).normalized()


## Grass colour of the ground (sRGB): lush green meadows, warmer yellow-green patches, deeper green in forests.
func grass_color(x: float, z: float, h: float) -> Color:
	var m := _meadow.get_noise_2d(x, z) * 0.5 + 0.5
	var c := Color(0.36, 0.58, 0.27).lerp(Color(0.54, 0.64, 0.3), smoothstep(0.5, 0.9, m))
	c = c.lerp(Color(0.26, 0.45, 0.24), forest_at(x, z, h) * 0.75)
	c = c.lerp(Color(0.5, 0.6, 0.42), smoothstep(SNOW_HEIGHT - 50.0, SNOW_HEIGHT, h)) # Alpine.
	var v := 0.93 + _macro.get_noise_2d(x, z) * 0.16
	return Color(c.r * v, c.g * v, c.b * v)


## Ground layers (earth, rock, sand, snow) at a point with ground normal p_n.
func ground_weights(x: float, z: float, h: float, p_n: Vector3, p_cell := 2.0) -> Color:
	# Earth: footpaths, and a little on the forest floor (still mostly grass, as in the references).
	var patches := smoothstep(0.55, 0.8, _grove.get_noise_2d(x * 3.1 + 500.0, z * 3.1)) * forest_at(x, z, h)
	var earth := maxf(path_at(x, z, h, p_cell), forest_at(x, z, h) * 0.3 + patches * 0.6) * smoothstep(WATER_LEVEL + 0.5, WATER_LEVEL + 2.0, h)
	var rock := smoothstep(0.82, 0.66, p_n.y)
	# Clean sand on gentle shores and lake beds (not on steep banks, which stay grass or rock).
	var sand := smoothstep(WATER_LEVEL + 1.7, WATER_LEVEL + 0.5, h) * smoothstep(0.8, 0.92, p_n.y)
	sand = maxf(sand, smoothstep(WATER_LEVEL - 0.2, WATER_LEVEL - 1.5, h))
	var snow := smoothstep(SNOW_HEIGHT - 10.0, SNOW_HEIGHT + 15.0, h)
	return Color(clampf(earth, 0.0, 1.0), rock, sand, snow)


## Where grass grows (0..1): not on rock, sand, snow or bare earth.
func grass_density(x: float, z: float, h: float, p_n: Vector3) -> float:
	var w := ground_weights(x, z, h, p_n)
	return clampf(1.0 - maxf(maxf(w.r * 1.3, w.g * 1.8), maxf(w.b * 1.8, w.a * 2.0)), 0.0, 1.0) * smoothstep(WATER_LEVEL + 0.3, WATER_LEVEL + 0.9, h)


## Where flowers grow among the grass (0..1): in drifts across the meadows, fewer in forests.
func flower_density(x: float, z: float) -> float:
	var drift := smoothstep(-0.15, 0.3, _meadow.get_noise_2d(x * 2.3 + 900.0, z * 2.3))
	return (0.3 + 0.7 * drift) * (1.0 - forest_at(x, z, height_at(x, z)) * 0.7) # A sprinkle everywhere, drifts here and there.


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
	var weights := PackedByteArray()
	var indices := PackedInt32Array()
	vertices.resize(n * n)
	normals.resize(n * n)
	colors.resize(n * n)
	weights.resize(n * n * 4)
	for j in n:
		for i in n:
			var h := heights[(j + 1) * w + i + 1]
			var nx := heights[(j + 1) * w + i] - heights[(j + 1) * w + i + 2]
			var nz := heights[j * w + i + 1] - heights[(j + 2) * w + i + 1]
			var normal := Vector3(nx, 2.0 * cell, nz).normalized()
			var k := j * n + i
			var x := ox + i * cell
			var z := oz + j * cell
			vertices[k] = Vector3(i * cell, h, j * cell)
			normals[k] = normal
			colors[k] = grass_color(x, z, h)
			var g := ground_weights(x, z, h, normal, cell)
			weights[k * 4] = int(g.r * 255.0)
			weights[k * 4 + 1] = int(g.g * 255.0)
			weights[k * 4 + 2] = int(g.b * 255.0)
			weights[k * 4 + 3] = int(g.a * 255.0)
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
			weights.append_array([weights[k * 4], weights[k * 4 + 1], weights[k * 4 + 2], weights[k * 4 + 3]])
		for t in n - 1:
			var a: int = edge[t]
			var b: int = edge[t + 1]
			indices.append_array([a, b, base + t, b, base + t + 1, base + t])
	return {"vertices": vertices, "normals": normals, "colors": colors, "weights": weights, "indices": indices, "heights": heights, "w": w}


func _commit(p_arrays: Dictionary) -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = p_arrays.vertices
	arrays[Mesh.ARRAY_NORMAL] = p_arrays.normals
	arrays[Mesh.ARRAY_COLOR] = p_arrays.colors
	arrays[Mesh.ARRAY_CUSTOM0] = p_arrays.weights
	arrays[Mesh.ARRAY_INDEX] = p_arrays.indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, Mesh.ARRAY_CUSTOM_RGBA8_UNORM << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
	return mesh


# --- Plants and rocks -----------------------------------------------------------------------------------------

# Plants and rocks of a 64 m chunk, the same wherever it is asked from: kind -> [[absolute position, yaw, scale,
# random 0..1], ...]. One random sequence per group, so leaving the small things out (coarse nodes) keeps the trees
# exactly where they are.
func chunk_objects(p_chunk: Vector2i, p_size: float, p_small := true) -> Dictionary:
	var seed_base := hash(Vector2i(p_chunk.x * 7919, p_chunk.y * 104729))
	var ox := p_chunk.x * p_size
	var oz := p_chunk.y * p_size
	var result := {"broadleaf": [], "conifer": [], "blossom": [], "autumn": [], "bush": [], "boulder": [], "cliff": [], "pebble": [], "pillar": [], "fence": [], "log": [],
		"mushroom": [], "reeds": [], "fern": [], "ruin_column": [], "ruin_arch": [], "ruin_wall": []}
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_base
	for t in TREE_CANDIDATES:
		var x := ox + rng.randf() * p_size
		var z := oz + rng.randf() * p_size
		var keep_roll := rng.randf()
		var yaw := rng.randf() * TAU
		var scale := rng.randf_range(0.8, 1.3)
		var random := rng.randf()
		var h := height_at(x, z)
		if keep_roll < forest_at(x, z, h) * 0.9 + 0.015 and h < SNOW_HEIGHT - 10.0 and h > WATER_LEVEL + 2.5:
			var slope := absf(height_at(x + 1.0, z) - h) + absf(height_at(x, z + 1.0) - h)
			if slope < 0.75 and path_at(x, z, h) < 0.1:
				var kind := tree_kind_at(x, z, h)
				result[kind].push_back([Vector3(x, h - 0.15, z), yaw, scale, random])
	# Karst pillars: one or two per chunk in their zone, on low ground and in the shallows.
	rng.seed = seed_base + 5
	for t in 2:
		var x := ox + rng.randf() * p_size
		var z := oz + rng.randf() * p_size
		var roll := rng.randf()
		var yaw := rng.randf() * TAU
		var scale := rng.randf_range(0.9, 1.8)
		var random := rng.randf()
		var h := height_at(x, z)
		if roll < karst_at(x, z) * 0.35 and h < 40.0 and path_at(x, z, h) < 0.1:
			result.pillar.push_back([Vector3(x, h - 1.0, z), yaw, scale, random])
			var top_y: float = h - 1.0 + nature.pillar_top * scale
			result["conifer" if random < 0.5 else "broadleaf"].push_back([Vector3(x, top_y - 0.3, z), yaw, scale * 0.7, random])
	if not p_small:
		return result
	rng.seed = seed_base + 2
	for t in 16:
		var x := ox + rng.randf() * p_size
		var z := oz + rng.randf() * p_size
		var roll := rng.randf()
		var yaw := rng.randf() * TAU
		var scale := rng.randf_range(0.7, 1.3)
		var random := rng.randf()
		var h := height_at(x, z)
		var f := forest_at(x, z, h)
		# Bushes along forest edges, a few on open meadows.
		if roll < 0.06 + f * (1.0 - f) * 1.8 and h < SNOW_HEIGHT - 20.0 and h > WATER_LEVEL + 2.0 and path_at(x, z, h) < 0.1:
			result.bush.push_back([Vector3(x, h - 0.05, z), yaw, scale, random])
	rng.seed = seed_base + 3
	for t in 22:
		var x := ox + rng.randf() * p_size
		var z := oz + rng.randf() * p_size
		var roll := rng.randf()
		var yaw := rng.randf() * TAU
		var scale := rng.randf_range(0.6, 1.6)
		var random := rng.randf()
		var h := height_at(x, z)
		var slope := absf(height_at(x + 2.0, z) - h) + absf(height_at(x, z + 2.0) - h)
		if slope > 1.7:
			# rock walls (plateau edges, river banks): stacked stones along them
			if roll < 0.75:
				result.cliff.push_back([Vector3(x, h - 0.8, z), yaw, scale * 2.2, random])
		elif roll < 0.05:
			result.boulder.push_back([Vector3(x, h - 0.25, z), yaw, scale, random])
		elif roll < 0.17:
			result.pebble.push_back([Vector3(x, h - 0.05, z), yaw, scale * 0.5, random])
	_scatter_props(result, rng, seed_base, ox, oz, p_size)
	return result


## The world is untouched nature: nothing made by people (the fences and ruins below stay off).
const MAN_MADE := false


## Small things: ferns, logs and mushrooms in forests, reeds at the water's edge (fences along paths and ruin sites
## only with MAN_MADE).
func _scatter_props(result: Dictionary, rng: RandomNumberGenerator, seed_base: int, ox: float, oz: float, p_size: float) -> void:
	rng.seed = seed_base + 7
	for t in 26:
		var x := ox + rng.randf() * p_size
		var z := oz + rng.randf() * p_size
		var roll := rng.randf()
		var yaw := rng.randf() * TAU
		var scale := rng.randf_range(0.75, 1.3)
		var random := rng.randf()
		var h := height_at(x, z)
		if h < WATER_LEVEL - 0.7 or h > SNOW_HEIGHT - 20.0:
			continue
		var slope := absf(height_at(x + 1.0, z) - h) + absf(height_at(x, z + 1.0) - h)
		if slope > 0.8 or path_at(x, z, h) > 0.15:
			continue
		if h < WATER_LEVEL + 0.7:
			if roll < 0.75:
				result.reeds.push_back([Vector3(x, h - 0.1, z), yaw, scale, random])
			continue
		var f := forest_at(x, z, h)
		if roll < f * 0.55:
			result.fern.push_back([Vector3(x, h - 0.05, z), yaw, scale, random])
		elif roll < f * 0.62:
			result.mushroom.push_back([Vector3(x, h - 0.02, z), yaw, scale, random])
		elif roll < f * 0.66 and slope < 0.4:
			result.log.push_back([Vector3(x, h - 0.12, z), yaw, scale, random])
	if not MAN_MADE:
		return
	# Fences: along stretches of the paths (where this patch noise allows), on the path's edge, along it.
	rng.seed = seed_base + 9
	for t in 14:
		var x := ox + rng.randf() * p_size
		var z := oz + rng.randf() * p_size
		var random := rng.randf()
		var h := height_at(x, z)
		var p := path_at(x, z, h)
		if p < 0.12 or p > 0.6 or _grove.get_noise_2d(x * 0.7 - 300.0, z * 0.7) < 0.1 or h < WATER_LEVEL + 1.0:
			continue
		var gx := _paths.get_noise_2d(x + 1.0, z) - _paths.get_noise_2d(x - 1.0, z)
		var gz := _paths.get_noise_2d(x, z + 1.0) - _paths.get_noise_2d(x, z - 1.0)
		var g := Vector2(gx, gz).normalized()
		# step out to the side of the path the point is on, a little beyond the edge
		var sgn := signf(_paths.get_noise_2d(x, z))
		var px := x + g.x * sgn * 1.2
		var pz := z + g.y * sgn * 1.2
		var tangent := Vector2(-g.y, g.x)
		result.fence.push_back([Vector3(px, height_at(px, pz) - 0.05, pz), atan2(-tangent.y, tangent.x), 1.0, random])
	# Ruins: one site in the chunk where the ruin noise is high and the ground is flat and dry.
	var cx := ox + p_size * 0.5
	var cz := oz + p_size * 0.5
	if _ruins.get_noise_2d(cx, cz) > 0.45:
		rng.seed = seed_base + 11
		var sx := cx + rng.randf_range(-12.0, 12.0)
		var sz := cz + rng.randf_range(-12.0, 12.0)
		var radius := rng.randf_range(5.0, 8.0)
		var n := rng.randi_range(5, 8)
		var rot := rng.randf() * TAU
		for k in n:
			if rng.randf() < 0.3:
				continue   # a column long gone
			var a := rot + TAU * k / n
			_ruin_piece(result, "ruin_column", sx + cos(a) * radius, sz + sin(a) * radius, rng.randf() * TAU, rng)
		_ruin_piece(result, "ruin_arch", sx, sz, rot + PI * 0.5, rng)
		for k in rng.randi_range(1, 2):
			var a := rot + rng.randf_range(0.5, 2.5) * (1.0 if k == 0 else -1.0)
			_ruin_piece(result, "ruin_wall", sx + cos(a) * (radius + 3.0), sz + sin(a) * (radius + 3.0), a + PI * 0.5, rng)


func _ruin_piece(result: Dictionary, kind: String, x: float, z: float, yaw: float, rng: RandomNumberGenerator) -> void:
	var h := height_at(x, z)
	if h < WATER_LEVEL + 1.0 or path_at(x, z, h) > 0.2:
		return
	var slope := absf(height_at(x + 2.0, z) - h) + absf(height_at(x, z + 2.0) - h)
	if slope > 1.2:
		return
	result[kind].push_back([Vector3(x, h - 0.25 - slope * 0.3, z), yaw, rng.randf_range(0.9, 1.15), rng.randf()])


# --- Nodes ----------------------------------------------------------------------------------------------------

func build_node(p_level: int, p_index: Vector2i, p_size: float) -> Node3D:
	var ox := p_index.x * p_size
	var oz := p_index.y * p_size
	var origin := Vector3(ox, 0.0, oz)
	var root := Node3D.new()
	var t := _terrain_arrays(ox, oz, p_size, LEAF_CELLS if p_level == 0 else NODE_CELLS)
	var terrain := MeshInstance3D.new()
	terrain.mesh = _commit(t)
	terrain.material_override = nature.materials.terrain
	if p_level > 0:
		terrain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF # Beyond the shadow distance.
	root.add_child(terrain) # First: the node's own mesh, the one HikariWorld switches by.
	if p_level == 0:
		var colliders := []
		nature.add_full(root, chunk_objects(p_index, p_size), origin, colliders)
		# Collision heights (row-major, z then x) and trunk and rock colliders for HikariWorld.
		var w: int = t.w
		var heights := PackedFloat32Array()
		heights.resize((LEAF_CELLS + 1) * (LEAF_CELLS + 1))
		var src: PackedFloat32Array = t.heights
		for j in LEAF_CELLS + 1:
			for i in LEAF_CELLS + 1:
				heights[j * (LEAF_CELLS + 1) + i] = src[(j + 1) * w + i + 1]
		root.set_meta("hikari_collision", {"resolution": LEAF_CELLS, "cell": p_size / LEAF_CELLS, "heights": heights, "extra": colliders})
		return root
	# Bigger nodes: impostors of the same trees (every tree up to 128 m nodes; then fewer and bigger, as a forest
	# seen from kilometres away still reads as the same forest).
	var chunks := int(p_size / 64.0)
	var every: int = [1, 1, 2, 3, 5][mini(p_level, 4)]
	var scale: float = [1.0, 1.0, 1.2, 1.4, 1.65][mini(p_level, 4)]
	var trees := {"broadleaf": [], "conifer": [], "blossom": [], "autumn": []}
	for cz in chunks:
		for cx in chunks:
			var objects := chunk_objects(Vector2i(p_index.x * chunks + cx, p_index.y * chunks + cz), 64.0, false)
			for kind: String in trees:
				trees[kind].append_array(objects[kind])
	nature.add_far(root, trees, origin, scale, every)
	return root
