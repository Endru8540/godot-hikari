class_name BenchGrass
extends Node3D
## Grass, flowers and dandelions around the player, as in the "Azure Meadow" project (GrassField): tiles of clumps
## that follow the player, placed on the ground on the GPU from small height, mask and colour maps. With an endless
## streamed world those maps cannot cover the whole world, so they cover a window around the player instead
## (WINDOW metres at STEP-metre resolution), rebuilt on a worker thread when the player has moved away from its
## centre, and swapped in at once. Grass grows where the world source says (grass_density), takes the terrain's
## grass colour at its root, sways in the wind, and bends away from the player.

const DIR := "res://nature/"
const STEP := 2.0 # Metres between map samples.
const WINDOW := 192.0 # Metres covered by the maps.
const RES := int(WINDOW / STEP) + 1
const REBUILD_DISTANCE := 24.0 # Rebuild the maps when the focus is this far from their centre.

## The world (positions, floating origin) and its source (heights and where grass grows).
var world: HikariWorld
var source: BenchWorld
## What the grass follows (and bends away from); the current camera when empty.
var focus: Node3D
var tile_size := 12.0
var radius_near := 2
var radius_far := 3
var density := 1.0

var materials := {}
var _mm := {}
var _tiles := [] # [MultiMeshInstance3D, Vector2i offset, kind]
var _center := Vector2i(999999, 999999)
var _map_center := Vector3(INF, 0.0, INF) # Absolute.
var _map_origin := Vector2.ZERO # Absolute (x, z) of sample (0, 0).
var _map_heights := PackedFloat32Array()
var _height_texture: ImageTexture
var _mask_texture: ImageTexture
var _color_texture: ImageTexture
var _task := -1
var _pending: Dictionary
var _pending_mutex := Mutex.new()
var _moved := false # New maps: place the tiles again (their bounds).


func _init() -> void:
	HikariWorld.ensure_shader_globals()
	var noise: Texture2D = load(DIR + "noise_rgba.png")
	var grass: Shader = load(DIR + "grass.gdshader")
	var flowers: Shader = load(DIR + "flowers.gdshader")
	for kind in ["grass", "grass_far", "flowers", "spikes", "dandelions"]:
		var m := ShaderMaterial.new()
		m.shader = grass if kind.begins_with("grass") else flowers
		m.set_shader_parameter("noise_map", noise)
		m.set_shader_parameter("map_resolution", float(RES))
		m.set_shader_parameter("map_world_size", WINDOW)
		m.set_shader_parameter("density", 0.0) # Until the first maps are in.
		if kind.begins_with("grass"):
			m.set_shader_parameter("clump_map", load(DIR + "grass_clumps.png"))
		materials[kind] = m
	# Colours: a deep meadow green with warm tips (the defaults read lime under the warm sun).
	for kind in ["grass", "grass_far"]:
		materials[kind].set_shader_parameter("root_color", Color(0.13, 0.3, 0.13))
		materials[kind].set_shader_parameter("tip_color", Color(0.54, 0.78, 0.25))
		materials[kind].set_shader_parameter("tip_color_alt", Color(0.76, 0.8, 0.3))
	materials.flowers.set_shader_parameter("size", 0.7) # Smaller than in the source project: big ones read as toys.
	materials.spikes.set_shader_parameter("mask_channel", 3)
	materials.spikes.set_shader_parameter("mask_threshold", 0.5)
	materials.spikes.set_shader_parameter("mask_gain", 1.0)
	materials.dandelions.set_shader_parameter("mask_channel", 1)
	materials.dandelions.set_shader_parameter("mask_threshold", 0.05)
	materials.dandelions.set_shader_parameter("mask_gain", 2.5)
	materials.dandelions.set_shader_parameter("size", 0.75)
	materials.dandelions.set_shader_parameter("petal_brightness", 1.1)
	materials.dandelions.set_shader_parameter("glow", 2.4)
	materials.dandelions.set_shader_parameter("near_fade_end", 3.5)
	_mm.grass = _make_multimesh(MeshFactory.grass_clump(8, 2, 0.22, 0.5, 7), 3.0, 101)
	_mm.grass_far = _make_multimesh(MeshFactory.grass_clump(7, 1, 0.3, 0.5, 9), 1.1, 202)
	_mm.flowers = _make_multimesh(MeshFactory.flower(), 0.6, 303, "flowers")
	_mm.spikes = _make_multimesh(MeshFactory.spike(), 0.08, 404, "spikes")
	_mm.dandelions = _make_multimesh(MeshFactory.dandelion(), 0.4, 505, "spikes", Color(1.0, 0.98, 0.86))


func _ready() -> void:
	_rebuild_tiles()


func _exit_tree() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1


## Grass radius (tiles of tile_size metres) near (full clumps, flowers) and far (light clumps), and the share of
## clumps drawn (0 hides the grass).
func configure(p_near: int, p_far: int, p_density: float) -> void:
	density = clampf(p_density, 0.0, 1.0)
	for kind in ["grass", "grass_far"]:
		var mm: MultiMesh = _mm[kind]
		mm.visible_instance_count = int(mm.instance_count * density)
	_mm.flowers.visible_instance_count = int(_mm.flowers.instance_count * minf(density * 1.2, 1.0))
	if p_near != radius_near or p_far != radius_far:
		radius_near = p_near
		radius_far = p_far
		if is_inside_tree():
			_rebuild_tiles()
	visible = density > 0.0


func stats() -> Dictionary:
	var instances := 0
	for t: Array in _tiles:
		instances += (t[0] as MultiMeshInstance3D).multimesh.visible_instance_count if (t[0] as MultiMeshInstance3D).multimesh.visible_instance_count >= 0 else (t[0] as MultiMeshInstance3D).multimesh.instance_count
	return {"tiles": _tiles.size(), "instances": instances}


func _make_multimesh(p_mesh: Mesh, p_per_m2: float, p_seed: int, p_kind := "grass", p_tint := Color(0.86, 0.7, 0.38)) -> MultiMesh:
	# Instances spread evenly over a tile (jittered grid), in random order, so drawing only the first N of them
	# (density) thins the grass out evenly.
	var rng := RandomNumberGenerator.new()
	rng.seed = p_seed
	var count := int(tile_size * tile_size * p_per_m2)
	var side := int(ceil(sqrt(float(count))))
	var cell := tile_size / side
	var palette := [Color(0.95, 0.36, 0.66), Color(0.98, 0.5, 0.76), Color(0.97, 0.96, 1.0), Color(0.86, 0.42, 0.84), Color(0.95, 0.36, 0.66)]
	var items := []
	for i in count:
		var x := ((i % side) + rng.randf()) * cell
		var z := ((i / side) + rng.randf()) * cell
		var s := rng.randf_range(0.8, 1.2) if p_kind == "flowers" else rng.randf_range(0.75, 1.3)
		var b := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * s)
		var c := Color(rng.randf(), rng.randf(), rng.randf(), rng.randf())
		if p_kind == "flowers":
			var pc: Color = palette[rng.randi() % palette.size()]
			c = Color(pc.r, pc.g, pc.b, rng.randf())
		elif p_kind == "spikes":
			c = Color(p_tint.r, p_tint.g, p_tint.b, rng.randf())
		items.push_back([b, x, z, c])
	var shuffle := RandomNumberGenerator.new()
	shuffle.seed = p_seed * 7 + 1
	for i in range(count - 1, 0, -1):
		var j := shuffle.randi_range(0, i)
		var tmp: Variant = items[i]
		items[i] = items[j]
		items[j] = tmp
	var buf := PackedFloat32Array()
	for item: Array in items:
		var b: Basis = item[0]
		var c: Color = item[3]
		buf.append_array([b.x.x, b.y.x, b.z.x, item[1], b.x.y, b.y.y, b.z.y, 0.0, b.x.z, b.y.z, b.z.z, item[2], c.r, c.g, c.b, c.a])
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = p_mesh
	mm.instance_count = count
	mm.buffer = buf
	return mm


func _rebuild_tiles() -> void:
	for t: Array in _tiles:
		(t[0] as Node).queue_free()
	_tiles.clear()
	for dz in range(-radius_far, radius_far + 1):
		for dx in range(-radius_far, radius_far + 1):
			var ring := maxi(absi(dx), absi(dz))
			_add_tile("grass_far", Vector2i(dx, dz))
			if ring <= radius_near:
				_add_tile("grass", Vector2i(dx, dz))
				_add_tile("flowers", Vector2i(dx, dz))
			if ring <= 1:
				_add_tile("spikes", Vector2i(dx, dz))
				_add_tile("dandelions", Vector2i(dx, dz))
	_center = Vector2i(999999, 999999)
	var near_end := radius_near * tile_size
	var far_end := radius_far * tile_size
	materials.grass.set_shader_parameter("fade_start", near_end * 0.62)
	materials.grass.set_shader_parameter("fade_end", near_end)
	materials.grass_far.set_shader_parameter("fade_in_start", near_end * 0.55)
	materials.grass_far.set_shader_parameter("fade_in_end", near_end * 0.9)
	materials.grass_far.set_shader_parameter("fade_start", far_end * 0.7)
	materials.grass_far.set_shader_parameter("fade_end", far_end)
	materials.flowers.set_shader_parameter("fade_start", near_end * 0.55)
	materials.flowers.set_shader_parameter("fade_end", near_end * 0.85)
	materials.spikes.set_shader_parameter("fade_start", tile_size * 0.9)
	materials.spikes.set_shader_parameter("fade_end", tile_size * 1.4)
	if source and source.nature:
		source.nature.materials.terrain.set_shader_parameter("grass_end", far_end)


func _add_tile(p_kind: String, p_offset: Vector2i) -> void:
	var t := MultiMeshInstance3D.new()
	t.multimesh = _mm[p_kind]
	t.material_override = materials[p_kind]
	t.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	t.visible = false # Until the maps are in.
	add_child(t)
	_tiles.push_back([t, p_offset, p_kind])


func _process(_delta: float) -> void:
	if not world or not source:
		return
	var target := focus if focus else get_viewport().get_camera_3d()
	if not target:
		return
	var p := target.global_position
	var a := world.to_absolute(p)
	_take_maps()
	# New maps when the focus left the middle of the window (or the window is not made yet).
	if _task < 0 and Vector2(a.x - _map_center.x, a.z - _map_center.z).length() > REBUILD_DISTANCE:
		var center := Vector3(snappedf(a.x, 16.0), a.y, snappedf(a.z, 16.0))
		_task = WorkerThreadPool.add_task(_build_maps.bind(center), false, "BenchGrass maps")
	if _map_heights.is_empty():
		return
	# Scene-space map origin (the world origin may have moved since the maps were made).
	var o := Vector2(_map_origin.x - world.origin.x, _map_origin.y - world.origin.z)
	for kind: String in materials:
		var m: ShaderMaterial = materials[kind]
		m.set_shader_parameter("player_position", p)
		m.set_shader_parameter("map_origin", o)
	# Tiles follow the focus on a grid fixed in the world (absolute), so the grass never slides.
	var c := Vector2i(floori(a.x / tile_size), floori(a.z / tile_size))
	if c == _center and not _moved:
		return
	_center = c
	_moved = false
	for t: Array in _tiles:
		var tile: MultiMeshInstance3D = t[0]
		var offset: Vector2i = t[1]
		var x0 := (c.x + offset.x) * tile_size
		var z0 := (c.y + offset.y) * tile_size
		tile.position = Vector3(x0 - world.origin.x, 0.0, z0 - world.origin.z)
		var hr := _height_range(x0, z0)
		tile.custom_aabb = AABB(Vector3(-1.0, hr.x - 1.0, -1.0), Vector3(tile_size + 2.0, hr.y - hr.x + 3.0, tile_size + 2.0))
		tile.visible = hr.y > hr.x - 0.5 # Outside the maps (never, normally): hidden.


# Lowest and highest ground under a tile, from the map heights; (1, 0) outside the maps.
func _height_range(p_x: float, p_z: float) -> Vector2:
	var i0 := floori((p_x - _map_origin.x) / STEP)
	var j0 := floori((p_z - _map_origin.y) / STEP)
	var i1 := ceili((p_x + tile_size - _map_origin.x) / STEP)
	var j1 := ceili((p_z + tile_size - _map_origin.y) / STEP)
	if i0 < 0 or j0 < 0 or i1 >= RES or j1 >= RES:
		return Vector2(1.0, 0.0)
	var lo := INF
	var hi := -INF
	for j in range(j0, j1 + 1):
		for i in range(i0, i1 + 1):
			var h := _map_heights[j * RES + i]
			lo = minf(lo, h)
			hi = maxf(hi, h)
	return Vector2(lo, hi)


# Worker thread: heights (half floats relative to the centre height), mask (G flowers, A grass) and grass colour.
func _build_maps(p_center: Vector3) -> void:
	var origin := Vector2(p_center.x - WINDOW * 0.5, p_center.z - WINDOW * 0.5)
	var heights := PackedFloat32Array()
	heights.resize(RES * RES)
	for j in RES:
		for i in RES:
			heights[j * RES + i] = source.height_at(origin.x + i * STEP, origin.y + j * STEP)
	var base := snappedf(heights[(RES / 2) * RES + RES / 2], 1.0)
	var height_data := PackedByteArray()
	height_data.resize(RES * RES * 2)
	var mask := Image.create(RES, RES, false, Image.FORMAT_RGBA8)
	var color := Image.create(RES, RES, false, Image.FORMAT_RGBA8)
	for j in RES:
		for i in RES:
			var k := j * RES + i
			var h := heights[k]
			height_data.encode_half(k * 2, h - base)
			var x := origin.x + i * STEP
			var z := origin.y + j * STEP
			var hl := heights[k - 1] if i > 0 else h
			var hr := heights[k + 1] if i < RES - 1 else h
			var hd := heights[k - RES] if j > 0 else h
			var hu := heights[k + RES] if j < RES - 1 else h
			var n := Vector3((hl - hr) / (STEP * (2.0 if i > 0 and i < RES - 1 else 1.0)), 1.0, (hd - hu) / (STEP * (2.0 if j > 0 and j < RES - 1 else 1.0))).normalized()
			var g := source.grass_density(x, z, h, n)
			mask.set_pixel(i, j, Color(0.0, source.flower_density(x, z) * g, 0.0, g))
			color.set_pixel(i, j, source.grass_color(x, z, h))
	color.generate_mipmaps()
	var result := {"center": p_center, "origin": origin, "base": base, "heights": heights,
		"height": Image.create_from_data(RES, RES, false, Image.FORMAT_RH, height_data), "mask": mask, "color": color}
	_pending_mutex.lock()
	_pending = result
	_pending_mutex.unlock()


func _take_maps() -> void:
	if _task < 0:
		return
	_pending_mutex.lock()
	var result := _pending
	_pending = {}
	_pending_mutex.unlock()
	if result.is_empty():
		return
	WorkerThreadPool.wait_for_task_completion(_task)
	_task = -1
	if _height_texture == null:
		_height_texture = ImageTexture.create_from_image(result.height)
		_mask_texture = ImageTexture.create_from_image(result.mask)
		_color_texture = ImageTexture.create_from_image(result.color)
		for kind: String in materials:
			var m: ShaderMaterial = materials[kind]
			m.set_shader_parameter("height_map", _height_texture)
			m.set_shader_parameter("mask_map", _mask_texture)
			m.set_shader_parameter("color_map", _color_texture)
			m.set_shader_parameter("density", 1.0)
	else:
		_height_texture.update(result.height)
		_mask_texture.update(result.mask)
		_color_texture.update(result.color)
	_map_center = result.center
	_map_origin = result.origin
	_map_heights = result.heights
	for kind: String in materials:
		(materials[kind] as ShaderMaterial).set_shader_parameter("height_base", result.base)
	_moved = true
