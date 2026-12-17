class_name BenchNature
extends RefCounted
## Plants and rocks of the bench world, from the "Azure Meadow" project: card-foliage trees (broadleaf, conifer,
## blossom, autumn), bushes, faceted rocks, their anime shaders and baked impostors. Builds the content of world
## nodes on worker threads: full trees near the camera (with wind, cross-fading into impostors from 80 m), impostors
## farther away, so a tree looks the same whichever world node draws it.

const DIR := "res://nature/"
# Tree kinds: [mesh builder seed or kind, leaves material, impostor texture, impostor size (w, h)].
const TREE_KINDS := ["broadleaf", "conifer", "blossom", "autumn"]
const IMPOSTOR_SIZE := {"broadleaf": Vector2(9.6, 10.2), "conifer": Vector2(7.8, 10.4), "blossom": Vector2(9.6, 10.2), "autumn": Vector2(9.6, 10.2)}
const FOLIAGE_END := 90.0 # Full trees fade out at this distance; impostors fade in from IMPOSTOR_START.
const IMPOSTOR_START := 80.0

var materials := {}
var meshes := {} # kind -> ArrayMesh with its materials (full detail)
var impostor_meshes := {}
var impostor_materials := {}
var shadow_materials := {} # Impostors that only cast shadows (for the full trees, see add_full).
var trunk_shape: CylinderShape3D
var rock_shapes := {}
var pillar_top := 10.0 # Height of the pillar rock's flat top (a tree grows there).


func _init() -> void:
	var noise: Texture2D = load(DIR + "noise_rgba.png")
	var foliage: Shader = load(DIR + "foliage.gdshader")
	var bark: Shader = load(DIR + "bark.gdshader")
	var rock: Shader = load(DIR + "rock.gdshader")
	var impostor: Shader = load(DIR + "impostor.gdshader")
	var leaves := {
		"broadleaf": {"leaf_texture": "leaf_spray_broad.png", "leaf_dark": Color(0.07, 0.3, 0.22), "leaf_mid": Color(0.2, 0.52, 0.24), "leaf_light": Color(0.56, 0.8, 0.28)},
		"conifer": {"leaf_texture": "leaf_spray_fir.png", "twig_color": Color(0.1, 0.24, 0.2), "leaf_dark": Color(0.03, 0.2, 0.21), "leaf_mid": Color(0.08, 0.33, 0.3), "leaf_light": Color(0.27, 0.54, 0.4), "tree_height": 9.0, "subsurface_strength": 0.9, "rim_strength": 0.2},
		"blossom": {"leaf_texture": "leaf_spray_blossom.png", "leaf_dark": Color(0.76, 0.44, 0.6), "leaf_mid": Color(0.93, 0.63, 0.76), "leaf_light": Color(0.97, 0.78, 0.85), "twig_color": Color(0.36, 0.22, 0.24), "shadow_tint": Color(0.7, 0.62, 0.76), "subsurface_color": Color(1.0, 0.78, 0.86), "subsurface_strength": 0.5, "leaf_normal_strength": 0.35, "rim_strength": 0.06},
		"autumn": {"leaf_texture": "leaf_spray_ginkgo.png", "leaf_dark": Color(0.78, 0.46, 0.05), "leaf_mid": Color(0.98, 0.74, 0.08), "leaf_light": Color(0.99, 0.88, 0.3), "shadow_tint": Color(0.6, 0.5, 0.7), "subsurface_color": Color(1.0, 0.85, 0.35), "subsurface_strength": 1.8},
		"bush": {"leaf_texture": "leaf_spray_round.png", "leaf_dark": Color(0.16, 0.42, 0.2), "leaf_mid": Color(0.34, 0.64, 0.26), "leaf_light": Color(0.66, 0.86, 0.34), "sway_strength": 0.05, "tree_height": 1.6},
	}
	for kind: String in leaves:
		var m := ShaderMaterial.new()
		m.shader = foliage
		m.set_shader_parameter("noise_map", noise)
		m.set_shader_parameter("tree_height", 8.0)
		m.set_shader_parameter("lod_end", FOLIAGE_END)
		for key: String in leaves[kind]:
			var value: Variant = leaves[kind][key]
			m.set_shader_parameter(key, load(DIR + value) if value is String else value)
		m.set_shader_parameter("leaf_normal", load(DIR + (leaves[kind].leaf_texture as String).replace(".png", "_n.png")))
		materials["leaves_" + kind] = m
	for kind in ["bark", "bark_conifer", "bark_bush"]:
		var m := ShaderMaterial.new()
		m.shader = bark
		m.set_shader_parameter("bark_albedo", load(DIR + "bark_albedo.png"))
		m.set_shader_parameter("bark_normal", load(DIR + "bark_normal.png"))
		m.set_shader_parameter("noise_map", noise)
		m.set_shader_parameter("tree_height", 9.0 if kind == "bark_conifer" else 8.0)
		m.set_shader_parameter("lod_end", FOLIAGE_END)
		materials[kind] = m
	for kind in ["rock", "cliff", "pebble"]:
		var m := ShaderMaterial.new()
		m.shader = rock
		m.set_shader_parameter("stone_albedo", load(DIR + "stone_albedo.png"))
		m.set_shader_parameter("stone_normal", load(DIR + "stone_normal.png"))
		m.set_shader_parameter("noise_map", noise)
		m.set_shader_parameter("tiling", {"rock": 0.14, "cliff": 0.08, "pebble": 0.35}[kind])
		m.set_shader_parameter("rock_light", Color(0.66, 0.62, 0.55) if kind == "cliff" else Color(0.62, 0.58, 0.51))
		m.set_shader_parameter("texture_contrast", 1.1)
		m.set_shader_parameter("crack_color", Color(0.28, 0.26, 0.27))
		m.set_shader_parameter("rock_dark", Color(0.36, 0.35, 0.36) if kind == "cliff" else Color(0.33, 0.32, 0.33))
		m.set_shader_parameter("moss_amount", {"rock": 0.4, "cliff": 0.3, "pebble": 0.2}[kind])
		m.set_shader_parameter("moss_color", Color(0.3, 0.5, 0.22))
		m.set_shader_parameter("moss_light", Color(0.46, 0.62, 0.27))
		m.set_shader_parameter("use_variants", kind == "cliff") # the big stacked cliffs mix the three rocks
		m.set_shader_parameter("moss_min_height", 4.4) # BenchWorld.WATER_LEVEL + a little: wet rock at the waterline, none under water
		materials[kind] = m
	# Props: wood (fences, logs), mushrooms, reeds; ferns; ruins of old stone.
	var prop: Shader = load(DIR + "prop.gdshader")
	for kind in ["prop", "prop_wood", "prop_reeds"]:
		var m := ShaderMaterial.new()
		m.shader = prop
		m.set_shader_parameter("noise_map", noise)
		materials[kind] = m
	materials.prop_wood.set_shader_parameter("detail_texture", load(DIR + "bark_albedo.png"))
	materials.prop_wood.set_shader_parameter("detail_strength", 0.55)
	materials.prop_wood.set_shader_parameter("detail_normal", load(DIR + "bark_normal.png"))
	materials.prop_wood.set_shader_parameter("normal_strength", 0.8)
	materials.prop_wood.set_shader_parameter("detail_tiling", Vector2(0.6, 1.2))
	materials.prop_wood.set_shader_parameter("fade_end", 120.0)
	materials.prop.set_shader_parameter("fade_end", 60.0)
	materials.prop_reeds.set_shader_parameter("sway_strength", 0.12)
	materials.prop_reeds.set_shader_parameter("fade_end", 80.0)
	var fern := ShaderMaterial.new()
	fern.shader = foliage
	fern.set_shader_parameter("noise_map", noise)
	fern.set_shader_parameter("leaf_texture", load(DIR + "leaf_spray_fir.png"))
	fern.set_shader_parameter("leaf_normal", load(DIR + "leaf_spray_fir_n.png"))
	fern.set_shader_parameter("leaf_dark", Color(0.1, 0.32, 0.18))
	fern.set_shader_parameter("leaf_mid", Color(0.26, 0.52, 0.24))
	fern.set_shader_parameter("leaf_light", Color(0.55, 0.76, 0.3))
	fern.set_shader_parameter("twig_color", Color(0.24, 0.4, 0.16))
	fern.set_shader_parameter("tree_height", 1.0)
	fern.set_shader_parameter("sway_strength", 0.03)
	fern.set_shader_parameter("lod_end", 55.0)
	fern.set_shader_parameter("subsurface_strength", 0.8)
	materials["leaves_fern"] = fern
	var ruin := ShaderMaterial.new()
	ruin.shader = rock
	ruin.set_shader_parameter("stone_albedo", load(DIR + "stone_albedo.png"))
	ruin.set_shader_parameter("stone_normal", load(DIR + "stone_normal.png"))
	ruin.set_shader_parameter("noise_map", noise)
	ruin.set_shader_parameter("tiling", 0.45)
	ruin.set_shader_parameter("rock_light", Color(0.84, 0.8, 0.72))
	ruin.set_shader_parameter("rock_dark", Color(0.56, 0.57, 0.62))
	ruin.set_shader_parameter("texture_contrast", 0.75)
	ruin.set_shader_parameter("moss_amount", 0.42)
	ruin.set_shader_parameter("moss_color", Color(0.3, 0.5, 0.22))
	ruin.set_shader_parameter("moss_light", Color(0.46, 0.62, 0.27))
	materials["ruin"] = ruin
	var terrain := ShaderMaterial.new()
	terrain.shader = load(DIR + "terrain.gdshader")
	for key in ["grass_strokes", "dirt_albedo", "ground_normal", "sand_albedo", "stone_albedo", "stone_normal"]:
		terrain.set_shader_parameter(key, load(DIR + key + ".png"))
	terrain.set_shader_parameter("noise_map", noise)
	terrain.set_shader_parameter("rock_tiling", 0.08)
	terrain.set_shader_parameter("rock_color", Color(0.68, 0.64, 0.56))
	terrain.set_shader_parameter("rock_dark", Color(0.38, 0.37, 0.38))
	materials["terrain"] = terrain

	meshes["broadleaf"] = _with(MeshFactory.broadleaf(0), ["bark", "leaves_broadleaf"])
	meshes["conifer"] = _with(MeshFactory.conifer(0), ["bark_conifer", "leaves_conifer"])
	meshes["blossom"] = _with(MeshFactory.broadleaf(0, 17), ["bark", "leaves_blossom"])
	meshes["autumn"] = _with(MeshFactory.broadleaf(0, 23), ["bark", "leaves_autumn"])
	meshes["bush"] = _with(MeshFactory.bush(0), ["bark_bush", "leaves_bush"])
	meshes["boulder"] = _with(MeshFactory.rock(2, 5, "boulder"), ["rock"])
	meshes["cliff"] = _with(MeshFactory.rock(2, 17, "cliff"), ["cliff"])
	meshes["pebble"] = _with(MeshFactory.rock(0, 9, "pebble"), ["pebble"])
	meshes["pillar"] = _with(MeshFactory.rock(0, 29, "pillar"), ["cliff"])
	pillar_top = (meshes["pillar"] as ArrayMesh).get_aabb().end.y
	meshes["fence"] = _with(MeshFactory.fence(), ["prop_wood"])
	meshes["log"] = _with(MeshFactory.fallen_log(), ["prop_wood"])
	meshes["mushroom"] = _with(MeshFactory.mushrooms(), ["prop"])
	meshes["reeds"] = _with(MeshFactory.reeds(), ["prop_reeds"])
	meshes["fern"] = _with(MeshFactory.fern(), ["leaves_fern"])
	for kind in ["column", "arch", "wall"]:
		meshes["ruin_" + kind] = _with(MeshFactory.ruin(kind, 101 + kind.length()), ["ruin"])
		rock_shapes["ruin_" + kind] = (meshes["ruin_" + kind] as ArrayMesh).create_trimesh_shape()
	rock_shapes["log"] = (meshes["log"] as ArrayMesh).create_convex_shape(true, true)
	for kind: String in TREE_KINDS:
		var size: Vector2 = IMPOSTOR_SIZE[kind]
		impostor_meshes[kind] = MeshFactory.impostor_quad(size.x, size.y)
		var m := ShaderMaterial.new()
		m.shader = impostor
		m.set_shader_parameter("impostor_texture", load(DIR + "impostor_%s.png" % kind))
		m.set_shader_parameter("lod_start", IMPOSTOR_START)
		m.set_shader_parameter("max_distance", 6000.0)
		impostor_materials[kind] = m
		var sm := m.duplicate() as ShaderMaterial
		sm.set_shader_parameter("lod_start", 0.0)
		sm.set_shader_parameter("lod_fade", 0.1)
		sm.set_shader_parameter("max_distance", 1.0e6)
		shadow_materials[kind] = sm
	trunk_shape = CylinderShape3D.new()
	trunk_shape.radius = 0.3
	trunk_shape.height = 4.0
	for kind in ["boulder", "cliff", "pillar"]:
		rock_shapes[kind] = (meshes[kind] as ArrayMesh).create_convex_shape(true, true)


func _with(p_mesh: ArrayMesh, p_materials: Array) -> ArrayMesh:
	for i in mini(p_mesh.get_surface_count(), p_materials.size()):
		p_mesh.surface_set_material(i, materials[p_materials[i]])
	return p_mesh


# Instances [position (absolute), yaw, scale, hue] of one kind as a MultiMesh buffer, relative to p_origin.
static func _buffer(p_list: Array, p_origin: Vector3, p_scale := 1.0, p_every := 1) -> PackedFloat32Array:
	var buf := PackedFloat32Array()
	for i in range(0, p_list.size(), p_every):
		var o: Array = p_list[i]
		var b := Basis(Vector3.UP, o[1]).scaled(Vector3.ONE * float(o[2]) * p_scale)
		var p: Vector3 = (o[0] as Vector3) - p_origin
		var hue: float = o[3]
		buf.append_array([b.x.x, b.y.x, b.z.x, p.x, b.x.y, b.y.y, b.z.y, p.y, b.x.z, b.y.z, b.z.z, p.z, hue, fposmod(hue * 7.0, 1.0), fposmod(hue * 13.0, 1.0), fposmod(hue * 29.0, 1.0)])
	return buf


static func _multimesh(p_mesh: Mesh, p_buffer: PackedFloat32Array, p_material: Material = null) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = p_mesh
	mm.instance_count = p_buffer.size() / 16
	mm.buffer = p_buffer
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	if p_material:
		mmi.material_override = p_material
	return mmi


## Full-detail chunk: trees, bushes and rocks (with shadows), impostors for its trees seen from afar, and trunk and
## rock colliders for HikariWorld (appended to p_colliders as [shape, transform]).
func add_full(p_root: Node3D, p_objects: Dictionary, p_origin: Vector3, r_colliders: Array) -> void:
	for kind: String in p_objects:
		var list: Array = p_objects[kind]
		if list.is_empty() or not meshes.has(kind):
			continue
		var near := _multimesh(meshes[kind], _buffer(list, p_origin))
		# Full trees only where they are not yet impostors.
		if kind in TREE_KINDS:
			# Culled per chunk (from its centre): the full trees' own fade (per tree, in the shader) must finish first.
			near.visibility_range_end = FOLIAGE_END + 60.0
			p_root.add_child(_impostors(kind, list, p_origin, 1.0, 1))
			# Shadows: one quad per tree turned to the sun (its silhouette) instead of hundreds of leaf cards in
			# every cascade; the leaf cards were most of the shadow cost.
			near.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var shadow := _multimesh(impostor_meshes[kind], _buffer(list, p_origin), shadow_materials[kind])
			shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
			shadow.visibility_range_end = 200.0
			p_root.add_child(shadow)
		elif kind == "bush":
			near.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF # Small, and all leaf cards.
		elif kind in ["fern", "reeds", "mushroom"]:
			near.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF # Small ground cover.
			near.visibility_range_end = 90.0
		elif kind in ["fence", "log"]:
			near.visibility_range_end = 140.0
		p_root.add_child(near)
		for o: Array in list:
			var at: Vector3 = (o[0] as Vector3) - p_origin
			if kind in TREE_KINDS:
				r_colliders.push_back([trunk_shape, Transform3D(Basis(), at + Vector3(0, 2.0, 0))])
			elif rock_shapes.has(kind):
				r_colliders.push_back([rock_shapes[kind], Transform3D(Basis(Vector3.UP, o[1]).scaled(Vector3.ONE * float(o[2])), at)])


## Impostors of the trees of a coarser node: every p_every-th tree, p_scale times bigger (far nodes thin out).
func add_far(p_root: Node3D, p_objects: Dictionary, p_origin: Vector3, p_scale: float, p_every: int) -> void:
	# Karst pillars are landmarks: the real (low-poly) rock in every far node, never thinned out.
	var pillars: Array = p_objects.get("pillar", [])
	if not pillars.is_empty():
		var mmi := _multimesh(meshes["pillar"], _buffer(pillars, p_origin))
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		p_root.add_child(mmi)
	for kind: String in TREE_KINDS:
		var list: Array = p_objects.get(kind, [])
		if list.size() >= p_every:
			p_root.add_child(_impostors(kind, list, p_origin, p_scale, p_every))


func _impostors(p_kind: String, p_list: Array, p_origin: Vector3, p_scale: float, p_every: int) -> MultiMeshInstance3D:
	var mmi := _multimesh(impostor_meshes[p_kind], _buffer(p_list, p_origin, p_scale, p_every), impostor_materials[p_kind])
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mmi
