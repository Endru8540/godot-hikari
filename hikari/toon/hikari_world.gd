class_name HikariWorld
extends Node3D
## A large seamless world, streamed around a focus (the player or the camera).
##
## The world is a quadtree of square nodes (see HikariWorldSource): full-detail chunks of chunk_size metres near the
## focus, one simplified mesh per bigger node farther away. Each node is shown until the camera comes within
## split_factor x its size of it and its four children are loaded; then the engine hides it and shows them
## (GeometryInstance3D visibility ranges and visibility parents, the same mechanism as Godot's HLOD), so there is
## never a hole or an overlap, and switching costs nothing on the CPU.
##
## Nodes are built on worker threads (at most max_tasks at a time, nearest first) and put into the scene on the main
## thread within attach_budget_ms per frame, so moving through the world does not stutter. Nodes the focus left
## are freed after a moment.
##
## Floating origin: when the focus gets farther than rebase_distance from the scene origin, the world, the focus and
## the nodes in the "hikari_world_shift" group are moved back by a multiple of the chunk size; `origin` keeps the
## absolute position of the scene origin (in GDScript's 64-bit floats). Positions far from the origin lose precision
## in 32-bit floats (shadows and animation start to shimmer at a few kilometres); this keeps everything close to it.

signal origin_shifted(offset: Vector3)

const _SHIFT_GROUP := "hikari_world_shift"

## Where the world comes from.
@export var source: HikariWorldSource
## The node the world streams around; the current camera when empty.
@export var focus: Node3D
## Size of a full-detail chunk (level 0), in metres.
@export var chunk_size := 64.0
## Quadtree levels: chunk_size x 2^(levels - 1) is the size of the coarsest nodes (64 m and 5 levels: 1024 m).
@export_range(1, 8) var levels := 5
## A node is replaced by its four children when the camera is closer than this many times its size to its centre.
## Full-detail chunks appear within about split_factor x 2 x chunk_size.
@export_range(1.0, 4.0, 0.05) var split_factor := 1.6
## Farthest nodes drawn (metres).
@export var view_distance := 4000.0
## Recentre the world when the focus is this far from the scene origin (metres). 0: never.
@export var rebase_distance := 2048.0
## Nodes built at the same time on worker threads.
@export_range(1, 16) var max_tasks := 3
## Main-thread time per frame for putting built nodes into the scene (milliseconds). At least one node per frame.
@export var attach_budget_ms := 2.0

## Absolute position of the scene origin (metres). Absolute position = global position + origin.
var origin := Vector3.ZERO

# Statistics, for tools and benchmarks.
var stats := {"nodes": 0, "chunks": 0, "building": 0, "queued": 0, "built": 0, "attach_ms_max": 0.0, "shifts": 0}

enum { _QUEUED, _BUILDING, _READY, _EMPTY }

class _WorldNode:
	var key: Vector3i # (level, x index, z index)
	var state := 0
	var root: Node3D
	var lod: GeometryInstance3D # The node's single mesh (levels above 0).
	var center := Vector3.ZERO # Absolute.
	var split := false
	var desired_tick := 0

var _nodes := {} # Vector3i -> _WorldNode
var _queue: Array[_WorldNode] = []
var _results := {} # Vector3i -> Node3D (null when empty), written by workers.
var _results_mutex := Mutex.new()
var _tasks := {} # Vector3i -> WorkerThreadPool task id
var _tick := 0
var _refresh_clock := 0.0
var _last_refresh_position := Vector3(INF, INF, INF)
var _attach_ms_max := 0.0


func _exit_tree() -> void:
	for key: Vector3i in _tasks:
		WorkerThreadPool.wait_for_task_completion(_tasks[key])
	_tasks.clear()
	_results_mutex.lock()
	for key: Vector3i in _results:
		var built: Node3D = _results[key]
		if built:
			built.free()
	_results.clear()
	_results_mutex.unlock()


## Absolute position of a point given in global (scene) coordinates.
func to_absolute(p_global: Vector3) -> Vector3:
	return p_global + origin


## Global (scene) position of an absolute point.
func to_global_position(p_absolute: Vector3) -> Vector3:
	return p_absolute - origin


## Ground height under a global position.
func height_at_global(p_global: Vector3) -> float:
	if not source:
		return 0.0
	var a := to_absolute(p_global)
	return source.height_at(a.x, a.z)


## True when every node the focus needs is in the scene (nothing queued or building).
func is_settled() -> bool:
	return _queue.is_empty() and _tasks.is_empty()


func _process(delta: float) -> void:
	if not source:
		return
	var target := focus if focus else get_viewport().get_camera_3d()
	if not target:
		return
	_rebase(target)
	var p := to_absolute(target.global_position)
	_refresh_clock += delta
	if _refresh_clock > 0.15 or p.distance_to(_last_refresh_position) > chunk_size * 0.125:
		_refresh_clock = 0.0
		_last_refresh_position = p
		_refresh(p)
	_collect_results()
	_start_tasks()
	_update_stats()


# --- Desired nodes --------------------------------------------------------------------------------------------

func _size(p_level: int) -> float:
	return chunk_size * float(1 << p_level)


func _split_distance(p_level: int) -> float:
	return split_factor * _size(p_level)


func _refresh(p_focus: Vector3) -> void:
	_tick += 1
	var top := levels - 1
	var size := _size(top)
	var reach := view_distance + size
	var x0 := floori((p_focus.x - reach) / size)
	var x1 := floori((p_focus.x + reach) / size)
	var z0 := floori((p_focus.z - reach) / size)
	var z1 := floori((p_focus.z + reach) / size)
	for z in range(z0, z1 + 1):
		for x in range(x0, x1 + 1):
			var center := Vector2((x + 0.5) * size, (z + 0.5) * size)
			if center.distance_to(Vector2(p_focus.x, p_focus.z)) - size * 0.71 < view_distance:
				_desire(Vector3i(top, x, z), p_focus)
	_unload_stale()
	_update_splits()
	_queue.sort_custom(func(a: _WorldNode, b: _WorldNode) -> bool:
		return _priority(a, p_focus) < _priority(b, p_focus))


func _desire(p_key: Vector3i, p_focus: Vector3) -> void:
	var node: _WorldNode = _nodes.get(p_key)
	if node == null:
		node = _WorldNode.new()
		node.key = p_key
		var size := _size(p_key.x)
		var cx := (p_key.y + 0.5) * size
		var cz := (p_key.z + 0.5) * size
		node.center = Vector3(cx, source.height_at(cx, cz), cz)
		_nodes[p_key] = node
		_queue.push_back(node)
	node.desired_tick = _tick
	if p_key.x > 0 and node.center.distance_to(p_focus) < _split_distance(p_key.x) + _size(p_key.x) * 0.25 + chunk_size * 0.5:
		for child in _children(p_key):
			_desire(child, p_focus)


func _children(p_key: Vector3i) -> Array[Vector3i]:
	var l := p_key.x - 1
	var x := p_key.y * 2
	var z := p_key.z * 2
	return [Vector3i(l, x, z), Vector3i(l, x + 1, z), Vector3i(l, x, z + 1), Vector3i(l, x + 1, z + 1)]


func _parent(p_key: Vector3i) -> Vector3i:
	return Vector3i(p_key.x + 1, p_key.y >> 1, p_key.z >> 1)


func _priority(p_node: _WorldNode, p_focus: Vector3) -> float:
	# Distance to the node's nearest edge: what is closest (and big nodes around the focus) comes first.
	return maxf(p_node.center.distance_to(p_focus) - _size(p_node.key.x) * 0.71, 0.0)


# --- Building -------------------------------------------------------------------------------------------------

func _parent_ready(p_key: Vector3i) -> bool:
	if p_key.x >= levels - 1:
		return true
	var parent: _WorldNode = _nodes.get(_parent(p_key))
	return parent != null and (parent.state == _READY or parent.state == _EMPTY)


func _start_tasks() -> void:
	var i := 0
	while _tasks.size() < max_tasks and i < _queue.size():
		var node := _queue[i]
		# A node is shown through its parent: build it once the parent is in the scene. (And never twice at once: a
		# node dropped while building and wanted again waits for that build.)
		if not _parent_ready(node.key) or _tasks.has(node.key):
			i += 1
			continue
		_queue.remove_at(i)
		node.state = _BUILDING
		_tasks[node.key] = WorkerThreadPool.add_task(_build.bind(node.key), false, "HikariWorld node")


func _build(p_key: Vector3i) -> void:
	var built := source.build_node(p_key.x, Vector2i(p_key.y, p_key.z), _size(p_key.x))
	_results_mutex.lock()
	_results[p_key] = built
	_results_mutex.unlock()


func _collect_results() -> void:
	var begin := Time.get_ticks_usec()
	var attached := 0
	while true:
		var key: Variant = null
		var built: Node3D = null
		_results_mutex.lock()
		if not _results.is_empty():
			key = _results.keys()[0]
			built = _results[key]
			_results.erase(key)
		_results_mutex.unlock()
		if key == null:
			break
		WorkerThreadPool.wait_for_task_completion(_tasks[key])
		_tasks.erase(key)
		var node: _WorldNode = _nodes.get(key)
		if node == null:
			if built:
				built.free()
			continue
		if node.state == _QUEUED:
			# Dropped while building, then wanted again: the build is still good.
			_queue.erase(node)
		var start := Time.get_ticks_usec()
		_attach(node, built)
		_attach_ms_max = maxf(_attach_ms_max, (Time.get_ticks_usec() - start) / 1000.0)
		stats.built += 1
		attached += 1
		if attached >= 1 and (Time.get_ticks_usec() - begin) / 1000.0 > attach_budget_ms:
			break
	if attached > 0:
		_update_splits()


func _attach(p_node: _WorldNode, p_built: Node3D) -> void:
	if p_built == null:
		p_node.state = _EMPTY
		return
	var size := _size(p_node.key.x)
	p_node.root = p_built
	p_node.root.name = "N%d_%d_%d" % [p_node.key.x, p_node.key.y, p_node.key.z]
	add_child(p_node.root)
	_place(p_node)
	var geometries: Array[GeometryInstance3D] = []
	_find_geometry(p_node.root, geometries)
	if p_node.key.x > 0 and not geometries.is_empty():
		p_node.lod = geometries[0]
	# Every node stays in the engine's visibility system (a far end), so its children always know whether it hides.
	var parent: _WorldNode = _nodes.get(_parent(p_node.key)) if p_node.key.x < levels - 1 else null
	for geometry in geometries:
		geometry.visibility_range_end = view_distance + size
		geometry.visibility_range_end_margin = size * 0.1
		if parent and parent.lod:
			geometry.visibility_parent = geometry.get_path_to(parent.lod)
	# Collision for full-detail chunks: a height field the source described (made here, on the main thread).
	if p_node.root.has_meta("hikari_collision"):
		var c: Dictionary = p_node.root.get_meta("hikari_collision")
		var shape := HeightMapShape3D.new()
		var resolution: int = c.resolution
		var cell: float = c.cell
		var heights: PackedFloat32Array = c.heights
		for i in heights.size():
			heights[i] /= cell # The shape is scaled by the cell size, heights included.
		shape.map_width = resolution + 1
		shape.map_depth = resolution + 1
		shape.map_data = heights
		var body := StaticBody3D.new()
		var collision := CollisionShape3D.new()
		collision.shape = shape
		collision.scale = Vector3.ONE * cell
		collision.position = Vector3(size * 0.5, 0.0, size * 0.5)
		body.add_child(collision)
		p_node.root.add_child(body)
	p_node.state = _READY


func _find_geometry(p_node: Node, r_list: Array[GeometryInstance3D]) -> void:
	if p_node is GeometryInstance3D:
		r_list.push_back(p_node)
	for child in p_node.get_children():
		_find_geometry(child, r_list)


func _place(p_node: _WorldNode) -> void:
	var size := _size(p_node.key.x)
	p_node.root.position = Vector3(p_node.key.y * size, 0.0, p_node.key.z * size) - origin


# --- Splitting and unloading ----------------------------------------------------------------------------------

func _update_splits() -> void:
	for key: Vector3i in _nodes:
		var node: _WorldNode = _nodes[key]
		if node.key.x == 0 or node.state != _READY or node.lod == null:
			continue
		var all_ready := true
		for child in _children(key):
			var c: _WorldNode = _nodes.get(child)
			if c == null or not (c.state == _READY or c.state == _EMPTY):
				all_ready = false
				break
		if all_ready != node.split:
			_set_split(node, all_ready)


func _set_split(p_node: _WorldNode, p_split: bool) -> void:
	p_node.split = p_split
	var size := _size(p_node.key.x)
	# Hidden within the split distance (with a hysteresis margin), so its children show there.
	p_node.lod.visibility_range_begin = _split_distance(p_node.key.x) if p_split else 0.0
	p_node.lod.visibility_range_begin_margin = size * 0.05 + 2.0


func _unload_stale() -> void:
	var stale: Array[_WorldNode] = []
	for key: Vector3i in _nodes:
		var node: _WorldNode = _nodes[key]
		# Kept for a few refreshes after it stops being needed, so moving back and forth does not reload it.
		if _tick - node.desired_tick > 6:
			stale.push_back(node)
	# Finest first, and the parent shows again before its children go.
	stale.sort_custom(func(a: _WorldNode, b: _WorldNode) -> bool: return a.key.x < b.key.x)
	for node in stale:
		if node.key.x < levels - 1:
			var parent: _WorldNode = _nodes.get(_parent(node.key))
			if parent and parent.split:
				_set_split(parent, false)
		_free_node(node)


func _free_node(p_node: _WorldNode) -> void:
	_nodes.erase(p_node.key)
	var index := _queue.find(p_node)
	if index >= 0:
		_queue.remove_at(index)
	if p_node.root:
		p_node.root.queue_free()
		p_node.root = null
		p_node.lod = null


# --- Floating origin ------------------------------------------------------------------------------------------

func _rebase(p_target: Node3D) -> void:
	if rebase_distance <= 0.0:
		return
	var g := p_target.global_position
	if Vector2(g.x, g.z).length() < rebase_distance:
		return
	var shift := Vector3(roundf(g.x / chunk_size) * chunk_size, 0.0, roundf(g.z / chunk_size) * chunk_size)
	origin += shift
	for key: Vector3i in _nodes:
		var node: _WorldNode = _nodes[key]
		if node.root:
			_place(node)
	p_target.global_position -= shift
	for item in get_tree().get_nodes_in_group(_SHIFT_GROUP):
		if item is Node3D and item != p_target and not is_ancestor_of(item):
			(item as Node3D).global_position -= shift
	# Hikari: temporal effects reproject across the jump (stock Godot has no such call).
	if RenderingServer.has_method("hikari_shift_origin"):
		RenderingServer.call("hikari_shift_origin", shift)
	_last_refresh_position = Vector3(INF, INF, INF)
	stats.shifts += 1
	origin_shifted.emit(shift)


func _update_stats() -> void:
	var chunks := 0
	var ready := 0
	for key: Vector3i in _nodes:
		var node: _WorldNode = _nodes[key]
		if node.state == _READY:
			ready += 1
			if key.x == 0:
				chunks += 1
	stats.nodes = ready
	stats.chunks = chunks
	stats.building = _tasks.size()
	stats.queued = _queue.size()
	stats.attach_ms_max = _attach_ms_max
