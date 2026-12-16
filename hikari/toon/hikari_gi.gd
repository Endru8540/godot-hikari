@tool
class_name HikariGI
extends Node3D
## Baked global illumination for Hikari: a grid of light probes over a box centered on this node.
##
## Each probe stores how much sky it sees from each direction (sky occlusion: dark under overhangs, between
## buildings, under trees) and the sunlight bounced to it off nearby surfaces (green light from grass under a
## character, a red wall tinting the floor beside it). Sun bounce is baked for several times of day and blended with
## HikariAtmosphere, so it follows the sun. Every material in the box gets it in place of the flat sky ambient, at
## the cost of three small texture reads per pixel; baking runs once (bake()) and the result is saved in `data`.
##
## Only static geometry bakes: meshes with gi_mode Disabled, or under a Skeleton3D (characters), are skipped; they
## still receive the light. With Jolt physics, turn on physics/jolt_physics_3d/queries/enable_ray_cast_face_index for
## per-face colors (vertex colors of terrain); otherwise each mesh bounces its average color.

const _PARAMS := {
	"hikari_gi_volume": RenderingServer.GLOBAL_VAR_TYPE_VEC4,
	"hikari_gi_volume_size": RenderingServer.GLOBAL_VAR_TYPE_VEC4,
	"hikari_gi_bounce_color": RenderingServer.GLOBAL_VAR_TYPE_VEC4,
		"hikari_gi_grid": RenderingServer.GLOBAL_VAR_TYPE_VEC4,
	"hikari_gi_sky": RenderingServer.GLOBAL_VAR_TYPE_SAMPLER3D,
	"hikari_gi_bounce_a": RenderingServer.GLOBAL_VAR_TYPE_SAMPLER3D,
	"hikari_gi_bounce_b": RenderingServer.GLOBAL_VAR_TYPE_SAMPLER3D,
}
const _BAKE_LAYER := 1 << 19 # Physics layer 20, used only by the temporary bake colliders.

## Size of the box (meters), centered on this node.
@export var size := Vector3(32.0, 10.0, 32.0)
## Distance between probes (meters). Smaller is more detailed and slower to bake; memory is tiny either way.
@export_range(0.25, 8.0, 0.25) var probe_spacing := 1.0
## Rays per probe when baking.
@export_range(16, 512) var rays := 96
## How far rays look for geometry (meters); farther surfaces count as open sky.
@export var ray_length := 40.0
## Times of day (hours) the sun bounce is baked for. Without an atmosphere, the sun's current direction is used.
@export var bake_times := PackedFloat32Array([6.5, 8.0, 10.0, 12.5, 15.0, 17.0, 18.3])
## Brightness of bounced sunlight (1 is physically based for one bounce; a little more stands in for further bounces).
@export_range(0.0, 4.0) var bounce_strength := 1.3
## How much the sky occlusion darkens the ambient light (0 leaves the sky ambient as it is).
@export_range(0.0, 1.0) var sky_occlusion := 1.0
## Width of the fade to the plain sky ambient at the sides of the box, as a fraction of its size.
@export_range(0.01, 0.5) var edge_fade := 0.08
@export var atmosphere: HikariAtmosphere
## Sun used when there is no atmosphere (otherwise the atmosphere's sun).
@export var sun: DirectionalLight3D
## Geometry to bake (all of it under this node); the parent when empty.
@export var bake_root: Node
## Geometry this far outside the box still bakes (it shades and bounces light into the box).
@export var bake_margin := 8.0
@export var data: HikariGIData:
	set(value):
		data = value
		_textures_dirty = true

static var _params_added := false
var _textures_dirty := true
var _sky_texture: ImageTexture3D
var _bounce_a_texture: ImageTexture3D
var _bounce_b_texture: ImageTexture3D
var _bounce_key := Vector3(-1, -1, -1)
var _blend_task := -1
var _blend_a_images: Array[Image] = []
var _blend_b_images: Array[Image] = []


func _ready() -> void:
	_add_params()


func _exit_tree() -> void:
	if _blend_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_blend_task)
		_blend_task = -1
	if _params_added:
		RenderingServer.global_shader_parameter_set("hikari_gi_volume", Vector4())


func _process(_delta: float) -> void:
	_update_params()


# --- Runtime ------------------------------------------------------------------------------------------------

static func _add_params() -> void:
	if _params_added:
		return
	_params_added = true
	for param_name: String in _PARAMS:
		var type: int = _PARAMS[param_name]
		var value: Variant = Vector4() if type == RenderingServer.GLOBAL_VAR_TYPE_VEC4 else null
		RenderingServer.global_shader_parameter_add(param_name, type, value)


func _update_params() -> void:
	if not data or data.sky.is_empty() or not is_visible_in_tree():
		RenderingServer.global_shader_parameter_set("hikari_gi_volume", Vector4())
		return
	if _textures_dirty:
		_textures_dirty = false
		_sky_texture = _make_texture(data.sky, data.grid.x, data.grid.y, data.grid.z)
		RenderingServer.global_shader_parameter_set("hikari_gi_sky", _sky_texture)
		if _blend_task >= 0:
			WorkerThreadPool.wait_for_task_completion(_blend_task)
			_blend_task = -1
		_blend_a_images = []
		_blend_b_images = []
		_bounce_a_texture = null
		_bounce_b_texture = null
		_bounce_key = Vector3(-1, -1, -1)
	_update_bounce()
	if not _bounce_a_texture:
		return
	# The box follows the node (it was baked centred on it), so a floating origin shift (HikariWorld) moves it along.
	var origin := global_position - data.size * 0.5
	RenderingServer.global_shader_parameter_set("hikari_gi_volume", Vector4(origin.x, origin.y, origin.z, 1.0))
	RenderingServer.global_shader_parameter_set("hikari_gi_volume_size", Vector4(data.size.x, data.size.y, data.size.z, 1.0 / maxf(edge_fade, 0.001)))
	RenderingServer.global_shader_parameter_set("hikari_gi_grid", Vector4(data.grid.x, data.grid.y, data.grid.z, 0.0))

	var light := atmosphere.sun if atmosphere and atmosphere.sun else sun
	var color := Color.BLACK
	if light and light.is_visible_in_tree():
		color = light.light_color.srgb_to_linear() * light.light_energy * bounce_strength
	RenderingServer.global_shader_parameter_set("hikari_gi_bounce_color", Vector4(color.r, color.g, color.b, sky_occlusion))


# The sun bounce for the current time: the bakes of the two times around it, blended on a worker thread in 1/32
# steps (a few in-game minutes apart), so the GPU reads one set of textures and the main thread does no math.
func _update_bounce() -> void:
	if _blend_task >= 0:
		if not WorkerThreadPool.is_task_completed(_blend_task):
			return
		_wait_blend()
	var count := data.times.size()
	var key := Vector3.ZERO
	if count > 1 and atmosphere:
		var t := atmosphere.time_of_day
		var next := 0
		while next < count and data.times[next] <= t:
			next += 1
		var previous := (next - 1 + count) % count
		next = next % count
		var span := fposmod(data.times[next] - data.times[previous], 24.0)
		var weight := fposmod(t - data.times[previous], 24.0) / span if span > 0.0 else 0.0
		key = Vector3(previous, next, roundf(clampf(weight, 0.0, 1.0) * 32.0) / 32.0)
	if key == _bounce_key:
		return
	_bounce_key = key
	if not _bounce_a_texture:
		# The first blend right away, so the light is there from the first frame.
		_blend(key)
		_apply_blend()
	else:
		_blend_task = WorkerThreadPool.add_task(_blend.bind(key), false, "HikariGI blend")


func _wait_blend() -> void:
	if _blend_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_blend_task)
		_blend_task = -1
		_apply_blend()


func _blend(p_key: Vector3) -> void:
	var probes := data.grid.x * data.grid.y * data.grid.z * 4
	var previous := int(p_key.x)
	var next := int(p_key.y)
	var w := p_key.z
	var a := data.bounce_a.slice(previous * probes, (previous + 1) * probes)
	var b := data.bounce_b.slice(previous * probes, (previous + 1) * probes)
	if w > 0.0 and next != previous:
		var a1 := data.bounce_a.slice(next * probes, (next + 1) * probes)
		var b1 := data.bounce_b.slice(next * probes, (next + 1) * probes)
		for i in probes:
			a[i] += (a1[i] - a[i]) * w
		for i in range(0, probes, 4):
			b[i] += (b1[i] - b[i]) * w
			b[i + 1] += (b1[i + 1] - b[i + 1]) * w
	_blend_a_images = _make_images(a, data.grid.x, data.grid.y, data.grid.z)
	_blend_b_images = _make_images(b, data.grid.x, data.grid.y, data.grid.z)


func _apply_blend() -> void:
	if _blend_a_images.is_empty():
		return
	if not _bounce_a_texture:
		_bounce_a_texture = ImageTexture3D.new()
		_bounce_a_texture.create(Image.FORMAT_RGBAH, data.grid.x, data.grid.y, data.grid.z, false, _blend_a_images)
		_bounce_b_texture = ImageTexture3D.new()
		_bounce_b_texture.create(Image.FORMAT_RGBAH, data.grid.x, data.grid.y, data.grid.z, false, _blend_b_images)
		RenderingServer.global_shader_parameter_set("hikari_gi_bounce_a", _bounce_a_texture)
		RenderingServer.global_shader_parameter_set("hikari_gi_bounce_b", _bounce_b_texture)
	else:
		_bounce_a_texture.update(_blend_a_images)
		_bounce_b_texture.update(_blend_b_images)
	_blend_a_images = []
	_blend_b_images = []


# Half floats (filterable on every GPU); one image per z slice.
static func _make_texture(p_values: PackedFloat32Array, p_w: int, p_h: int, p_d: int) -> ImageTexture3D:
	var texture := ImageTexture3D.new()
	texture.create(Image.FORMAT_RGBAH, p_w, p_h, p_d, false, _make_images(p_values, p_w, p_h, p_d))
	return texture


static func _make_images(p_values: PackedFloat32Array, p_w: int, p_h: int, p_d: int) -> Array[Image]:
	var bytes := p_values.to_byte_array()
	var slice := p_w * p_h * 16
	var images: Array[Image] = []
	for z in p_d:
		var image := Image.create_from_data(p_w, p_h, false, Image.FORMAT_RGBAF, bytes.slice(z * slice, (z + 1) * slice))
		image.convert(Image.FORMAT_RGBAH)
		images.push_back(image)
	return images


# --- Baking -------------------------------------------------------------------------------------------------

## Bakes the probes for the geometry under bake_root and stores them in `data` (a new HikariGIData). Returns the
## time it took, in seconds. Collision shapes are made for the bake and removed after it.
func bake() -> float:
	var begin := Time.get_ticks_msec()
	var root := bake_root if bake_root else get_parent()
	var body := StaticBody3D.new()
	body.collision_layer = _BAKE_LAYER
	body.collision_mask = 0
	var albedos: Array[PackedColorArray] = []
	add_child(body)
	body.global_transform = Transform3D.IDENTITY
	var bounds := AABB(global_position - size * 0.5, size).grow(bake_margin)
	_collect(root, body, albedos, bounds)
	# Shapes join the physics space at the next physics step.
	await get_tree().physics_frame
	await get_tree().physics_frame
	var space := get_world_3d().direct_space_state

	var grid := Vector3i(maxi(2, ceili(size.x / probe_spacing)), maxi(2, ceili(size.y / probe_spacing)), maxi(2, ceili(size.z / probe_spacing)))
	var origin := global_position - size * 0.5
	var cell := size / Vector3(grid)
	var directions := _sphere_directions(rays)
	var sun_dirs: Array[Vector3] = []
	var times := PackedFloat32Array()
	if atmosphere:
		for t in bake_times:
			times.push_back(t)
			sun_dirs.push_back(atmosphere.sun_direction_at(t))
	else:
		times.push_back(12.0)
		var light := sun
		sun_dirs.push_back(light.global_basis.z.normalized() if light else Vector3.UP)
	var keys := sun_dirs.size()
	var probe_count := grid.x * grid.y * grid.z

	var sky := PackedFloat32Array()
	sky.resize(probe_count * 4)
	var bounce_a := PackedFloat32Array()
	bounce_a.resize(probe_count * 4 * keys)
	var bounce_b := PackedFloat32Array()
	bounce_b.resize(probe_count * 4 * keys)
	var valid := PackedByteArray()
	valid.resize(probe_count)

	var query := PhysicsRayQueryParameters3D.new()
	query.collision_mask = _BAKE_LAYER
	query.hit_back_faces = true
	var shadow := PhysicsRayQueryParameters3D.new()
	shadow.collision_mask = _BAKE_LAYER
	shadow.hit_back_faces = true
	# Sun visibility of hit points, cached on a 10 cm grid per time of day (neighboring probes hit the same spots).
	var shadow_cache: Array[Dictionary] = []
	for k in keys:
		shadow_cache.push_back({})
	var inv_rays := 1.0 / directions.size()

	for z in grid.z:
		for y in grid.y:
			for x in grid.x:
				var index := (z * grid.y + y) * grid.x + x
				var p := origin + (Vector3(x, y, z) + Vector3(0.5, 0.5, 0.5)) * cell
				var sky_sum := 0.0
				var sky_dir := Vector3.ZERO
				var back_faces := 0
				var bounce_rgb: Array[Vector3] = []
				var bounce_dir: Array[Vector3] = []
				for k in keys:
					bounce_rgb.push_back(Vector3.ZERO)
					bounce_dir.push_back(Vector3.ZERO)
				for dir in directions:
					query.from = p
					query.to = p + dir * ray_length
					var hit := space.intersect_ray(query)
					if hit.is_empty():
						sky_sum += 1.0
						sky_dir += dir
						continue
					var normal: Vector3 = hit.normal
					if normal.dot(dir) > 0.0:
						back_faces += 1
						continue
					var albedo := _albedo_of(hit, albedos)
					var albedo_v := Vector3(albedo.r, albedo.g, albedo.b)
					# Sky light reflected by the surface (lit by about the upper half of the sky it faces).
					var reflected := albedo.get_luminance() * (0.25 + 0.35 * normal.y)
					sky_sum += reflected
					sky_dir += dir * reflected
					var point: Vector3 = hit.position + normal * 0.03
					for k in keys:
						var l := sun_dirs[k]
						var n_dot_l := normal.dot(l)
						if n_dot_l <= 0.0 or l.y <= -0.02:
							continue
						var cache_key := Vector3i((point * 10.0).round())
						var lit: bool
						if shadow_cache[k].has(cache_key):
							lit = shadow_cache[k][cache_key]
						else:
							shadow.from = point
							shadow.to = point + l * 300.0
							lit = space.intersect_ray(shadow).is_empty()
							shadow_cache[k][cache_key] = lit
						if lit:
							var radiance := albedo_v * n_dot_l
							bounce_rgb[k] += radiance
							bounce_dir[k] += dir * (radiance.x * 0.2126 + radiance.y * 0.7152 + radiance.z * 0.0722)
				# Probes inside geometry see its back faces; they get their neighbors' values below.
				valid[index] = 1 if back_faces < directions.size() / 5 else 0
				# Irradiance in L1: mean value a, direction b = 2 * mean(value * direction) (cosine-convolved).
				var sky_a := sky_sum * inv_rays
				var sky_b := sky_dir * 2.0 * inv_rays
				sky[index * 4] = sky_a
				sky[index * 4 + 1] = sky_b.x
				sky[index * 4 + 2] = sky_b.y
				sky[index * 4 + 3] = sky_b.z
				for k in keys:
					var rgb := bounce_rgb[k] * inv_rays
					var luminance := rgb.x * 0.2126 + rgb.y * 0.7152 + rgb.z * 0.0722
					var d := bounce_dir[k] * 2.0 * inv_rays / luminance if luminance > 1e-5 else Vector3.ZERO
					var o := ((k * grid.z + z) * grid.y + y) * grid.x + x
					bounce_a[o * 4] = rgb.x
					bounce_a[o * 4 + 1] = rgb.y
					bounce_a[o * 4 + 2] = rgb.z
					bounce_a[o * 4 + 3] = d.x
					bounce_b[o * 4] = d.y
					bounce_b[o * 4 + 1] = d.z

	_fill_invalid(sky, bounce_a, bounce_b, valid, grid, keys)
	body.queue_free()

	var result := HikariGIData.new()
	result.origin = origin
	result.size = size
	result.grid = grid
	result.times = times
	result.sky = sky
	result.bounce_a = bounce_a
	result.bounce_b = bounce_b
	data = result
	return (Time.get_ticks_msec() - begin) / 1000.0


func _collect(p_node: Node, p_body: StaticBody3D, r_albedos: Array[PackedColorArray], p_bounds: AABB) -> void:
	if p_node is Skeleton3D or p_node == self:
		return
	if p_node is GeometryInstance3D:
		var geometry := p_node as GeometryInstance3D
		if geometry.is_visible_in_tree() and geometry.gi_mode != GeometryInstance3D.GI_MODE_DISABLED and not geometry is HikariWater:
			if geometry is MeshInstance3D and (geometry as MeshInstance3D).mesh and p_bounds.intersects(geometry.global_transform * (geometry as MeshInstance3D).mesh.get_aabb()):
				_add_mesh(p_body, (geometry as MeshInstance3D).mesh, geometry.global_transform, geometry, r_albedos)
			elif geometry is MultiMeshInstance3D and (geometry as MultiMeshInstance3D).multimesh:
				var multimesh := (geometry as MultiMeshInstance3D).multimesh
				if multimesh.mesh and multimesh.transform_format == MultiMesh.TRANSFORM_3D:
					for i in multimesh.visible_instance_count if multimesh.visible_instance_count >= 0 else multimesh.instance_count:
						var instance_transform := geometry.global_transform * multimesh.get_instance_transform(i)
						if p_bounds.intersects(instance_transform * multimesh.mesh.get_aabb()):
							_add_mesh(p_body, multimesh.mesh, instance_transform, geometry, r_albedos)
	for child in p_node.get_children():
		_collect(child, p_body, r_albedos, p_bounds)


# One concave shape per mesh, with the albedo of each face (material color, times the average of its texture and
# of the vertex colors of the face), so a hit's face_index gives the color the bounce takes.
func _add_mesh(p_body: StaticBody3D, p_mesh: Mesh, p_transform: Transform3D, p_geometry: GeometryInstance3D, r_albedos: Array[PackedColorArray]) -> void:
	var faces := PackedVector3Array()
	var colors := PackedColorArray()
	for surface in p_mesh.get_surface_count():
		if p_mesh is ArrayMesh and (p_mesh as ArrayMesh).surface_get_primitive_type(surface) != Mesh.PRIMITIVE_TRIANGLES:
			continue
		var arrays := p_mesh.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
		var vertex_colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR] if arrays[Mesh.ARRAY_COLOR] != null else PackedColorArray()
		var material := p_geometry.material_override
		if not material and p_geometry is MeshInstance3D:
			material = (p_geometry as MeshInstance3D).get_active_material(surface)
		if not material:
			material = p_mesh.surface_get_material(surface)
		var base := _material_albedo(material)
		var use_vertex_colors := not vertex_colors.is_empty() and material is BaseMaterial3D and (material as BaseMaterial3D).vertex_color_use_as_albedo
		var srgb_vertex_colors := use_vertex_colors and (material as BaseMaterial3D).vertex_color_is_srgb
		var count := indices.size() if not indices.is_empty() else vertices.size()
		for i in range(0, count - 2, 3):
			var i0 := indices[i] if not indices.is_empty() else i
			var i1 := indices[i + 1] if not indices.is_empty() else i + 1
			var i2 := indices[i + 2] if not indices.is_empty() else i + 2
			faces.push_back(p_transform * vertices[i0])
			faces.push_back(p_transform * vertices[i1])
			faces.push_back(p_transform * vertices[i2])
			var color := base
			if use_vertex_colors:
				var c := (vertex_colors[i0] + vertex_colors[i1] + vertex_colors[i2]) / 3.0
				color *= c.srgb_to_linear() if srgb_vertex_colors else c
			colors.push_back(color)
	if faces.is_empty():
		return
	# The average color last: used when the physics engine gives no face index (Jolt, unless
	# physics/jolt_physics_3d/queries/enable_ray_cast_face_index is on).
	var average := Color(0, 0, 0, 0)
	for c in colors:
		average += c
	colors.push_back(average / colors.size())
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(faces)
	var collision := CollisionShape3D.new()
	collision.shape = shape
	p_body.add_child(collision)
	r_albedos.push_back(colors)


# Linear albedo of a material: its color times the average color of its albedo texture.
static func _material_albedo(p_material: Material) -> Color:
	var color := Color(0.6, 0.6, 0.6)
	var texture: Texture2D
	if p_material is BaseMaterial3D:
		var base := p_material as BaseMaterial3D
		color = base.albedo_color.srgb_to_linear()
		texture = base.albedo_texture
	elif p_material is ShaderMaterial:
		var shader_material := p_material as ShaderMaterial
		for param_name in ["albedo", "base_color", "albedo_color", "color"]:
			var value: Variant = shader_material.get_shader_parameter(param_name)
			if value is Color:
				color = (value as Color).srgb_to_linear()
				break
		for param_name in ["albedo_texture", "base_texture", "texture_albedo", "main_texture"]:
			var value: Variant = shader_material.get_shader_parameter(param_name)
			if value is Texture2D:
				texture = value
				break
	if texture:
		var image := texture.get_image()
		if image:
			image = image.duplicate()
			if image.is_compressed():
				image.decompress()
			image.resize(1, 1, Image.INTERPOLATE_BILINEAR)
			color *= image.get_pixel(0, 0).srgb_to_linear()
	color.a = 1.0
	return color


static func _albedo_of(p_hit: Dictionary, p_albedos: Array[PackedColorArray]) -> Color:
	var shape: int = p_hit.get("shape", -1)
	var face: int = p_hit.get("face_index", -1)
	if shape < 0 or shape >= p_albedos.size():
		return Color(0.5, 0.5, 0.5)
	var colors := p_albedos[shape]
	return colors[face] if face >= 0 and face < colors.size() - 1 else colors[colors.size() - 1]


# Evenly spread directions (Fibonacci sphere).
static func _sphere_directions(p_count: int) -> PackedVector3Array:
	var directions := PackedVector3Array()
	var golden := PI * (3.0 - sqrt(5.0))
	for i in p_count:
		var y := 1.0 - (i + 0.5) / p_count * 2.0
		var r := sqrt(1.0 - y * y)
		directions.push_back(Vector3(cos(golden * i) * r, y, sin(golden * i) * r))
	return directions


# Probes inside geometry take the average of their valid neighbors, a few rings out, so filtering between probes
# does not pull darkness out of walls and the ground.
static func _fill_invalid(r_sky: PackedFloat32Array, r_bounce_a: PackedFloat32Array, r_bounce_b: PackedFloat32Array, r_valid: PackedByteArray, p_grid: Vector3i, p_keys: int) -> void:
	var slab := p_grid.x * p_grid.y * p_grid.z
	for _pass in 4:
		var filled := PackedInt32Array()
		for z in p_grid.z:
			for y in p_grid.y:
				for x in p_grid.x:
					var index := (z * p_grid.y + y) * p_grid.x + x
					if r_valid[index]:
						continue
					var neighbors := PackedInt32Array()
					for offset in [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 1, 0), Vector3i(0, -1, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]:
						var q: Vector3i = Vector3i(x, y, z) + offset
						if q.x < 0 or q.y < 0 or q.z < 0 or q.x >= p_grid.x or q.y >= p_grid.y or q.z >= p_grid.z:
							continue
						var n := (q.z * p_grid.y + q.y) * p_grid.x + q.x
						if r_valid[n]:
							neighbors.push_back(n)
					if neighbors.is_empty():
						continue
					for c in 4:
						var s := 0.0
						for n in neighbors:
							s += r_sky[n * 4 + c]
						r_sky[index * 4 + c] = s / neighbors.size()
					for k in p_keys:
						for c in 4:
							var sa := 0.0
							var sb := 0.0
							for n in neighbors:
								sa += r_bounce_a[(k * slab + n) * 4 + c]
								sb += r_bounce_b[(k * slab + n) * 4 + c]
							r_bounce_a[(k * slab + index) * 4 + c] = sa / neighbors.size()
							r_bounce_b[(k * slab + index) * 4 + c] = sb / neighbors.size()
					filled.push_back(index)
		for index in filled:
			r_valid[index] = 1
		if filled.is_empty():
			break
