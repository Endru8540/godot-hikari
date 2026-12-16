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
## Global shader uniform with the absolute position of the scene origin, for world-space patterns in shaders
## (`global uniform vec3 hikari_world_origin;`), so they stay put when the origin moves.
const ORIGIN_UNIFORM := &"hikari_world_origin"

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
@export var attach_budget_ms := 1.0
## Full-detail chunks get their collision within this distance of the focus (metres).
@export var collision_distance := 160.0
## Nodes are also loaded around where the focus will be this many seconds ahead, so fast travel (riding, flying)
## finds the world ready.
@export var prefetch_seconds := 2.0

## Absolute position of the scene origin (metres). Absolute position = global position + origin.
var origin := Vector3.ZERO

# Statistics, for tools and benchmarks.
var stats := {"nodes": 0, "chunks": 0, "building": 0, "queued": 0, "built": 0, "attach_ms_max": 0.0, "shifts": 0}

enum { _QUEUED, _BUILDING, _READY, _EMPTY }

class _WorldNode:
	var key: Vector3i # (level, x index, z index)
	var state := 0
	var root: Node3D
	var lod: GeometryInstance3D # The node's first mesh (levels above 0): its visibility is what children follow.
	var geometries: Array[GeometryInstance3D] = [] # All of the node's geometry; switches together with lod.
	var center := Vector3.ZERO # Absolute.
	var priority := 0.0 # Lower is built first (distance to the nearest edge, updated on every refresh).
	var split := false
	var desired_tick := 0
	var desired_msec := 0

var _nodes := {} # Vector3i -> _WorldNode
var _queue: Array[_WorldNode] = []
var _results := {} # Vector3i -> Node3D (null when empty), written by workers.
var _results_mutex := Mutex.new()
var _tasks := {} # Vector3i -> WorkerThreadPool task id
var _split_checks := {} # Vector3i -> true: nodes whose children changed since the last check
var _collision_pending: Array[_WorldNode] = []
var _stats_clock := 0.0
var _tick := 0
var _refresh_clock := 0.0
var _last_refresh_position := Vector3(INF, INF, INF)
var _attach_ms_max := 0.0
var _velocity := Vector3.ZERO
var _free_queue: Array[Node3D] = [] # Roots of unloaded nodes, freed a few per frame (freeing is main-thread work).
var _previous_focus := Vector3(INF, INF, INF)
static var _globals_ready := false


## Registers the global shader uniform hikari_world_origin (once). Shaders that use it compile only after this, so
## call it before loading them; HikariWorld calls it when created.
static func ensure_shader_globals() -> void:
	if _globals_ready:
		return
	_globals_ready = true
	# Declared in the project settings (shader_globals/) already, or added here at run time.
	if not ProjectSettings.has_setting("shader_globals/" + ORIGIN_UNIFORM):
		RenderingServer.global_shader_parameter_add(ORIGIN_UNIFORM, RenderingServer.GLOBAL_VAR_TYPE_VEC3, Vector3.ZERO)


func _init() -> void:
	ensure_shader_globals()


func _enter_tree() -> void:
	RenderingServer.global_shader_parameter_set(ORIGIN_UNIFORM, origin)


func _exit_tree() -> void:
	for root in _free_queue:
		root.queue_free()
	_free_queue.clear()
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
	# Smoothed velocity of the focus (teleports ignored), for loading ahead of it.
	if _previous_focus.x != INF and delta > 0.0:
		var v := (p - _previous_focus) / delta
		_velocity = _velocity.lerp(v, clampf(delta * 3.0, 0.0, 1.0)) if v.length() < 400.0 else Vector3.ZERO
	_previous_focus = p
	_refresh_clock += delta
	if _refresh_clock > 0.5 or p.distance_to(_last_refresh_position) > chunk_size * 0.125:
		_refresh_clock = 0.0
		_last_refresh_position = p
		_refresh(p)
	_collect_results()
	_start_tasks()
	_make_collisions(p)
	for i in mini(_free_queue.size(), 2):
		_free_queue.pop_front().queue_free() # In order: children (unloaded first) before their parents.
	_stats_clock += delta
	if _stats_clock > 0.5:
		_stats_clock = 0.0
		_update_stats()


# --- Desired nodes --------------------------------------------------------------------------------------------

func _size(p_level: int) -> float:
	return chunk_size * float(1 << p_level)


func _split_distance(p_level: int) -> float:
	return split_factor * _size(p_level)


func _refresh(p_focus: Vector3) -> void:
	_tick += 1
	_desire_around(p_focus)
	# And where the focus is heading: its nodes load before it arrives (built in order of distance from either).
	var ahead := _velocity * prefetch_seconds
	ahead.y = 0.0
	if ahead.length() > chunk_size * 0.5:
		_desire_around(p_focus + ahead)
	_unload_stale()


func _desire_around(p_focus: Vector3) -> void:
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
	var size := _size(p_key.x)
	var distance := node.center.distance_to(p_focus)
	# Distance to the node's nearest edge: what is closest (and big nodes around the focus) is built first.
	var priority := maxf(distance - size * 0.71, 0.0)
	node.priority = minf(node.priority, priority) if node.desired_tick == _tick else priority
	node.desired_tick = _tick
	node.desired_msec = Time.get_ticks_msec()
	if p_key.x > 0 and distance < _split_distance(p_key.x) + size * 0.25 + chunk_size * 0.5:
		var l := p_key.x - 1
		var x := p_key.y * 2
		var z := p_key.z * 2
		_desire(Vector3i(l, x, z), p_focus)
		_desire(Vector3i(l, x + 1, z), p_focus)
		_desire(Vector3i(l, x, z + 1), p_focus)
		_desire(Vector3i(l, x + 1, z + 1), p_focus)


func _parent(p_key: Vector3i) -> Vector3i:
	return Vector3i(p_key.x + 1, p_key.y >> 1, p_key.z >> 1)


# --- Building -------------------------------------------------------------------------------------------------

func _parent_ready(p_key: Vector3i) -> bool:
	if p_key.x >= levels - 1:
		return true
	var parent: _WorldNode = _nodes.get(_parent(p_key))
	return parent != null and (parent.state == _READY or parent.state == _EMPTY)


func _start_tasks() -> void:
	# The nearest buildable nodes first: a scan per free slot (a few per frame), no sorting of the whole queue.
	while _tasks.size() < max_tasks:
		var best := -1
		var best_priority := INF
		for i in _queue.size():
			var node := _queue[i]
			# A node is shown through its parent: build it once the parent is in the scene. (And never twice at once: a
			# node dropped while building and wanted again waits for that build.)
			if node.priority < best_priority and _parent_ready(node.key) and not _tasks.has(node.key):
				best = i
				best_priority = node.priority
		if best < 0:
			return
		var picked := _queue[best]
		_queue.remove_at(best)
		picked.state = _BUILDING
		_tasks[picked.key] = WorkerThreadPool.add_task(_build.bind(picked.key), false, "HikariWorld node")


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
	_check_splits()


func _attach(p_node: _WorldNode, p_built: Node3D) -> void:
	if p_node.key.x < levels - 1:
		_split_checks[_parent(p_node.key)] = true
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
	p_node.geometries = geometries
	if p_node.key.x > 0 and not geometries.is_empty():
		p_node.lod = geometries[0]
	# One bounding box for all of the node's geometry: visibility ranges are measured from its centre, so the terrain,
	# trees and everything else of a node switch at exactly the same distance, never one before the other.
	var bounds := AABB()
	var first := true
	for geometry in geometries:
		var local := p_node.root.global_transform.affine_inverse() * geometry.global_transform * geometry.get_aabb()
		bounds = local if first else bounds.merge(local)
		first = false
	# Every node stays in the engine's visibility system (a far end), so its children always know whether it hides.
	var parent: _WorldNode = _nodes.get(_parent(p_node.key)) if p_node.key.x < levels - 1 else null
	for geometry in geometries:
		if geometry.get_parent() == p_node.root and geometry.transform == Transform3D.IDENTITY:
			geometry.custom_aabb = bounds
		# A nearer end the source set itself (detail that fades out early, such as full trees) is kept.
		if geometry.visibility_range_end <= 0.0 or geometry.visibility_range_end > view_distance + size:
			geometry.visibility_range_end = view_distance + size
			geometry.visibility_range_end_margin = size * 0.1
		if parent and parent.lod:
			geometry.visibility_parent = geometry.get_path_to(parent.lod)
	# Collision for full-detail chunks, made later and only near the focus (see _make_collisions).
	if p_node.root.has_meta("hikari_collision"):
		_collision_pending.push_back(p_node)
	p_node.state = _READY


# A height field for one chunk per frame, for chunks within collision_distance of the focus: the player can only
# stand there, and a far prefetched chunk does not need one yet.
func _make_collisions(p_focus: Vector3) -> void:
	var i := 0
	while i < _collision_pending.size():
		var node := _collision_pending[i]
		if node.root == null:
			_collision_pending.remove_at(i)
			continue
		if Vector2(node.center.x - p_focus.x, node.center.z - p_focus.z).length() > collision_distance:
			i += 1
			continue
		_collision_pending.remove_at(i)
		var c: Dictionary = node.root.get_meta("hikari_collision")
		var size := _size(node.key.x)
		var shape := HeightMapShape3D.new()
		var resolution: int = c.resolution
		var cell: float = c.cell
		var heights: PackedFloat32Array = c.heights
		for h in heights.size():
			heights[h] /= cell # The shape is scaled by the cell size, heights included.
		shape.map_width = resolution + 1
		shape.map_depth = resolution + 1
		shape.map_data = heights
		var body := StaticBody3D.new()
		var collision := CollisionShape3D.new()
		collision.shape = shape
		collision.scale = Vector3.ONE * cell
		collision.position = Vector3(size * 0.5, 0.0, size * 0.5)
		body.add_child(collision)
		# Extra colliders the source asked for (tree trunks, rocks): [shape, transform] pairs, local to the node.
		for extra: Array in c.get("extra", []):
			var other := CollisionShape3D.new()
			other.shape = extra[0]
			other.transform = extra[1]
			body.add_child(other)
		node.root.add_child(body)
		return


func _find_geometry(p_node: Node, r_list: Array[GeometryInstance3D]) -> void:
	if p_node is GeometryInstance3D:
		r_list.push_back(p_node)
	for child in p_node.get_children():
		_find_geometry(child, r_list)


func _place(p_node: _WorldNode) -> void:
	var size := _size(p_node.key.x)
	p_node.root.position = Vector3(p_node.key.y * size, 0.0, p_node.key.z * size) - origin


# --- Splitting and unloading ----------------------------------------------------------------------------------

# Nodes whose children changed are checked: split once all four children are in the scene.
func _check_splits() -> void:
	if _split_checks.is_empty():
		return
	for key: Vector3i in _split_checks:
		var node: _WorldNode = _nodes.get(key)
		if node == null or node.state != _READY or node.lod == null:
			continue
		var all_ready := true
		var l := key.x - 1
		for child in [Vector3i(l, key.y * 2, key.z * 2), Vector3i(l, key.y * 2 + 1, key.z * 2), Vector3i(l, key.y * 2, key.z * 2 + 1), Vector3i(l, key.y * 2 + 1, key.z * 2 + 1)]:
			var c: _WorldNode = _nodes.get(child)
			if c == null or not (c.state == _READY or c.state == _EMPTY):
				all_ready = false
				break
		if all_ready != node.split:
			_set_split(node, all_ready)
	_split_checks.clear()


func _set_split(p_node: _WorldNode, p_split: bool) -> void:
	p_node.split = p_split
	var size := _size(p_node.key.x)
	# Hidden within the split distance (with a hysteresis margin), so its children show there. All of its geometry
	# at once (one bounding box, see _attach).
	for geometry in p_node.geometries:
		geometry.visibility_range_begin = _split_distance(p_node.key.x) if p_split else 0.0
		geometry.visibility_range_begin_margin = size * 0.05 + 2.0


func _unload_stale() -> void:
	var stale: Array[_WorldNode] = []
	var now := Time.get_ticks_msec()
	for key: Vector3i in _nodes:
		var node: _WorldNode = _nodes[key]
		# Kept for a few seconds after it stops being needed, so moving back and forth does not reload it.
		if _tick - node.desired_tick > 6 and now - node.desired_msec > 4000:
			stale.push_back(node)
	if stale.is_empty():
		return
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
		# Hidden now and out of the visibility hierarchy (its own visibility parent dropped first), freed over the next
		# frames.
		for geometry in p_node.geometries:
			geometry.visibility_parent = NodePath()
		p_node.root.visible = false
		# Renamed: a node built again for the same key takes the name, and its children's visibility parents
		# (node paths) must find the new one, not this.
		p_node.root.name = "Unloaded_%d" % p_node.root.get_instance_id()
		_free_queue.push_back(p_node.root)
		p_node.root = null
		p_node.lod = null
		p_node.geometries.clear()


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
	p_target.reset_physics_interpolation() # A jump, not a movement to smooth over.
	_previous_focus = Vector3(INF, INF, INF)
	RenderingServer.global_shader_parameter_set(ORIGIN_UNIFORM, origin)
	for item in get_tree().get_nodes_in_group(_SHIFT_GROUP):
		if item is Node3D and item != p_target and not is_ancestor_of(item):
			(item as Node3D).global_position -= shift
			item.reset_physics_interpolation()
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
