class_name HikariToonRig
extends Node
## Turns an imported VRoid / VRM character into a Hikari toon character.
##
## Add it as a child of the character's root. On ready it replaces the imported materials with
## Hikari toon materials (face, hair, skin, clothes, eyes), adds outlines and see-through eyes,
## and every frame gives the face shader the head position, so the face shading follows the head.
## Converted materials are shared between all characters that use the same source material,
## so ten copies of a character cost the same pipelines and uniform sets as one.

const SHADER_DIR := "res://hikari_toon/"

## Head bone name (VRoid: J_Bip_C_Head).
@export var head_bone := "J_Bip_C_Head"
## Head centre relative to the head bone, in metres.
@export var head_center_offset := Vector3(0.0, 0.08, 0.01)
## Set to -1 if the face shading looks mirrored front to back (model faces -Z).
@export var forward_sign := 1.0
@export var outlines := true
@export var outline_width_pixels := 1.6
@export var see_through_eyes := true
## For VRM materials with MToon parameters (VRM add-on): use their shade colour, rim colour and outline colour
## instead of the Hikari defaults.
@export var use_mtoon_parameters := true
## Put the character's meshes on Hikari's character shadow layer (project setting
## rendering/hikari/shadows/character_shadow_layer), so it gets its own sharp sun shadow. Does nothing when the
## setting is 0 or missing (stock Godot).
@export var character_shadow := true
## Join the surfaces of each mesh that end up with the same material (HikariSurfaceMerge). VRoid hair has dozens of
## surfaces with one material; joined, the character takes far fewer draw calls and skinning dispatches. Meshes
## shared by several characters are merged once.
@export var merge_surfaces := true
## Hair, skirt and bust move with the body (Godot's SpringBoneSimulator3D on the VRoid secondary bones: hair joints,
## J_Sec_*Skirt*, J_Sec_*Bust*), colliding with the head, chest and legs.
@export var spring_bones := true

static var _converted: Dictionary = {}
static var _merged: Dictionary = {} # Source mesh and materials -> merged mesh.
static var _shaders: Dictionary = {}

var _skeleton: Skeleton3D
var _head_index := -1
var _faces: Array[GeometryInstance3D] = []
var _springs: SpringBoneSimulator3D
var _last_head := Vector3.INF


func _ready() -> void:
	var root := get_parent()
	_convert(root)
	if character_shadow:
		var setting := "rendering/hikari/shadows/character_shadow_layer"
		var layer: int = ProjectSettings.get_setting(setting, 0) if ProjectSettings.has_setting(setting) else 0
		if layer > 0:
			_add_layer(root, 1 << (layer - 1))
	if _skeleton:
		_head_index = _skeleton.find_bone(head_bone)
		if spring_bones:
			_add_spring_bones()
	set_process(_head_index >= 0 and (not _faces.is_empty() or _springs != null))


func _process(_delta: float) -> void:
	var head := _skeleton.global_transform * _skeleton.get_bone_global_pose(_head_index)
	var basis := head.basis.orthonormalized()
	var center := head * head_center_offset
	var forward := basis.z * forward_sign
	var right := basis.x * forward_sign
	if _springs:
		# A teleport or a shift of the world origin: start the hair and skirt over where the body is now, instead of
		# letting them swing in from kilometres away.
		if _last_head != Vector3.INF and _last_head.distance_to(center) > 1.5:
			_springs.reset()
		_last_head = center
	for face in _faces:
		face.set_instance_shader_parameter(&"head_center", center)
		face.set_instance_shader_parameter(&"head_forward", forward)
		face.set_instance_shader_parameter(&"head_right", right)


# Spring settings per kind of chain: [stiffness, drag, gravity, joint radius]. Hair springs back fast and floats
# (anime hair keeps its shape), the skirt swings more and falls a little, the bust only follows.
const SPRING_KINDS := {
	"hair": [1.6, 0.45, 0.05, 0.02],
	"skirt": [1.2, 0.35, 0.25, 0.05],
	"bust": [3.0, 0.6, 0.0, 0.03],
}


func _add_spring_bones() -> void:
	var chains: Array = [] # [root bone, end bone, kind]
	for i in _skeleton.get_bone_count():
		var bone := _skeleton.get_bone_name(i)
		var parent := _skeleton.get_bone_parent(i)
		var parent_name := _skeleton.get_bone_name(parent) if parent >= 0 else ""
		var kind := ""
		if bone.begins_with("HairJoint") or bone.begins_with("J_Sec_Hair"):
			kind = "hair"
		elif bone.contains("Skirt"):
			kind = "skirt"
		elif bone.contains("Bust"):
			kind = "bust"
		if kind.is_empty() or (kind == "hair" and (parent_name.begins_with("HairJoint") or parent_name.begins_with("J_Sec_Hair"))) \
				or (kind != "hair" and parent_name.contains(kind.capitalize())) or bone.ends_with("_end"):
			continue # Not a chain, or not its first bone.
		# Down the chain to its last bone.
		var end := i
		while true:
			var next := -1
			for child in _skeleton.get_bone_children(end):
				next = child
				break
			if next < 0:
				break
			end = next
		chains.push_back([bone, _skeleton.get_bone_name(end), kind, end == i or not _skeleton.get_bone_name(end).ends_with("_end")])
	if chains.is_empty():
		return
	_springs = SpringBoneSimulator3D.new()
	_springs.name = "HikariSpringBones"
	_springs.setting_count = chains.size()
	for c in chains.size():
		var chain: Array = chains[c]
		var params: Array = SPRING_KINDS[chain[2]]
		_springs.set_root_bone_name(c, chain[0])
		_springs.set_end_bone_name(c, chain[1])
		if chain[3]:
			# The last joint has no tail bone: give it one, so it swings too.
			_springs.set_extend_end_bone(c, true)
			_springs.set_end_bone_length(c, 0.06 if chain[2] == "hair" else 0.08)
		_springs.set_stiffness(c, params[0])
		_springs.set_drag(c, params[1])
		_springs.set_gravity(c, params[2])
		_springs.set_radius(c, params[3])
		_springs.set_enable_all_child_collisions(c, true)
	_skeleton.add_child(_springs)
	# Colliders: head (hair), chest (hair, bust) and thighs (skirt).
	var colliders := [
		["J_Bip_C_Head", Vector3(0.0, 0.075, 0.01), 0.095, 0.0],
		["J_Bip_C_UpperChest", Vector3(0.0, 0.02, 0.0), 0.1, 0.0],
		["J_Bip_L_UpperLeg", Vector3(0.0, -0.18, 0.0), 0.075, 0.42],
		["J_Bip_R_UpperLeg", Vector3(0.0, -0.18, 0.0), 0.075, 0.42],
	]
	for entry in colliders:
		if _skeleton.find_bone(entry[0]) < 0:
			continue
		var collider: SpringBoneCollision3D
		if float(entry[3]) > 0.0:
			var capsule := SpringBoneCollisionCapsule3D.new()
			capsule.radius = entry[2]
			capsule.height = entry[3]
			collider = capsule
		else:
			var sphere := SpringBoneCollisionSphere3D.new()
			sphere.radius = entry[2]
			collider = sphere
		collider.bone_name = entry[0]
		collider.position_offset = entry[1]
		_springs.add_child(collider)


func _merge(p_instance: MeshInstance3D) -> void:
	var key := str(p_instance.mesh.get_instance_id())
	for surface in p_instance.mesh.get_surface_count():
		var material := p_instance.get_active_material(surface)
		key += ":%d" % (material.get_instance_id() if material else 0)
	if not _merged.has(key):
		var before := p_instance.mesh
		HikariSurfaceMerge.merge_mesh_instance(p_instance)
		_merged[key] = p_instance.mesh if p_instance.mesh != before else null
		return
	var merged: Mesh = _merged[key]
	if merged == null:
		return # Nothing to merge in this mesh.
	p_instance.mesh = merged
	for surface in merged.get_surface_count():
		p_instance.set_surface_override_material(surface, null)


func _add_layer(node: Node, mask: int) -> void:
	if node is VisualInstance3D:
		(node as VisualInstance3D).layers |= mask
	for child in node.get_children():
		_add_layer(child, mask)


func _convert(node: Node) -> void:
	if node is Skeleton3D and _skeleton == null:
		_skeleton = node
	if node is MeshInstance3D:
		var mesh_instance := node as MeshInstance3D
		var has_face := false
		if mesh_instance.mesh:
			for surface in mesh_instance.mesh.get_surface_count():
				var source := mesh_instance.get_active_material(surface)
				if source == null:
					continue
				var kind := _classify(source.resource_name)
				if kind == "face":
					has_face = true
				var converted := _convert_material(source, kind)
				if converted:
					mesh_instance.set_surface_override_material(surface, converted)
			if merge_surfaces:
				_merge(mesh_instance)
		if has_face:
			_faces.push_back(mesh_instance)
	for child in node.get_children():
		_convert(child)


## VRoid names its materials like F00_000_Hair_00_HAIR_01 or F00_001_01_Tops_01_CLOTH.
static func _classify(material_name: String) -> String:
	var name := material_name.to_lower()
	if name.contains("_hair"):
		return "hair"
	if name.contains("face_00_skin") or name.contains("facemouth"):
		return "face"
	if name.contains("eyeiris") or name.contains("facebrow") or name.contains("faceeyeline") or name.contains("faceeyelash"):
		return "eye_see_through"
	if name.contains("_eye") or name.contains("_face"):
		return "eye"
	if name.contains("_skin") or name.contains("_cloth"):
		return "surface"
	return ""


func _convert_material(source: Material, kind: String) -> Material:
	var key := "%d:%s:%s:%s:%s:%s" % [source.get_instance_id(), kind, outlines, see_through_eyes, outline_width_pixels, use_mtoon_parameters]
	if _converted.has(key):
		return _converted[key]
	var info := _read_source(source)
	if info.is_empty() or kind.is_empty():
		_converted[key] = null
		return null

	var albedo_texture: Texture2D = info["albedo_texture"]
	var albedo_color: Color = info["albedo_color"]
	var cutout: bool = info["cutout"]
	var blended: bool = info["blended"]
	var double_sided: bool = info["double_sided"]
	var mtoon: Dictionary = info["mtoon"] if use_mtoon_parameters else {}
	var result: Material

	match kind:
		"face":
			result = _make("hikari_toon_face", albedo_texture, albedo_color)
		"hair":
			# Blended hair sorts badly and costs overdraw: hair is always drawn as a cut-out.
			result = _make("hikari_toon_hair", albedo_texture, albedo_color)
		"surface":
			var shader := "hikari_toon_cutout" if (cutout or blended) else ("hikari_toon_double_sided" if double_sided else "hikari_toon")
			result = _make(shader, albedo_texture, albedo_color)
			if info["emission_texture"] != null or info["emission_color"] != Color.BLACK:
				result.set_shader_parameter(&"emission_texture", info["emission_texture"])
				result.set_shader_parameter(&"emission_color", info["emission_color"])
		"eye", "eye_see_through":
			# Eyes keep their unlit look; the see-through pass draws them over hair.
			var eye: BaseMaterial3D
			if source is BaseMaterial3D:
				eye = source.duplicate() as BaseMaterial3D
			else:
				eye = StandardMaterial3D.new()
				eye.albedo_texture = albedo_texture
				eye.albedo_color = albedo_color
				if cutout or blended:
					eye.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR if cutout else BaseMaterial3D.TRANSPARENCY_ALPHA
			eye.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			if see_through_eyes and kind == "eye_see_through":
				var pass_material := ShaderMaterial.new()
				pass_material.shader = _shader("hikari_see_through")
				pass_material.set_shader_parameter(&"albedo_texture", albedo_texture)
				pass_material.set_shader_parameter(&"albedo_color", albedo_color)
				pass_material.render_priority = 10
				eye.next_pass = pass_material
			result = eye

	if outlines and kind in ["face", "hair", "surface"] and not source.resource_name.to_lower().contains("mouth"):
		var outline := ShaderMaterial.new()
		var outline_cutout := kind == "hair" or cutout or blended
		outline.shader = _shader("hikari_outline_cutout" if outline_cutout else "hikari_outline")
		outline.set_shader_parameter(&"albedo_texture", albedo_texture)
		outline.set_shader_parameter(&"width_pixels", outline_width_pixels * (0.6 if kind == "face" else 1.0))
		if mtoon.has("outline_color"):
			outline.set_shader_parameter(&"outline_color", mtoon["outline_color"])
		result.next_pass = outline

	if result is ShaderMaterial and kind in ["face", "hair", "surface"]:
		_apply_shade_preset(result as ShaderMaterial, kind, source.resource_name.to_lower())
		_apply_mtoon(result as ShaderMaterial, mtoon, albedo_color)
	if cutout and result is ShaderMaterial and info.has("alpha_scissor"):
		(result as ShaderMaterial).set_shader_parameter(&"alpha_scissor", info["alpha_scissor"])

	result.resource_name = "Hikari " + source.resource_name
	_converted[key] = result
	return result


# What the conversion needs from the imported material: a BaseMaterial3D (glTF import of VRoid), or a
# ShaderMaterial with MToon parameters (VRM add-on). Empty for anything else.
static func _read_source(p_source: Material) -> Dictionary:
	if p_source is BaseMaterial3D:
		var standard := p_source as BaseMaterial3D
		return {
			"albedo_texture": standard.albedo_texture,
			"albedo_color": standard.albedo_color,
			"cutout": standard.transparency in [BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR, BaseMaterial3D.TRANSPARENCY_ALPHA_HASH],
			"blended": standard.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA,
			"double_sided": standard.cull_mode == BaseMaterial3D.CULL_DISABLED,
			"alpha_scissor": standard.alpha_scissor_threshold,
			"emission_texture": standard.emission_texture if standard.emission_enabled else null,
			"emission_color": standard.emission * standard.emission_energy_multiplier if standard.emission_enabled else Color.BLACK,
			"mtoon": {},
		}
	var shader_material := p_source as ShaderMaterial
	if shader_material == null or shader_material.get_shader_parameter(&"_ShadeColor") == null:
		return {}
	# MToon (VRM 0.x names, as in the godot-vrm add-on). _BlendMode: 0 opaque, 1 cut-out, 2+ transparent.
	# _CullMode: 0 off, 1 front, 2 back.
	var blend_mode := int(_param(shader_material, &"_BlendMode", 0))
	var mtoon := {"shade_color": _param(shader_material, &"_ShadeColor", Color(0.97, 0.81, 0.86))}
	var rim: Variant = shader_material.get_shader_parameter(&"_RimColor")
	if rim != null:
		mtoon["rim_color"] = rim
	var outline: Variant = shader_material.get_shader_parameter(&"_OutlineColor")
	if outline != null:
		mtoon["outline_color"] = outline
	return {
		"albedo_texture": _param(shader_material, &"_MainTex", null),
		"albedo_color": _param(shader_material, &"_Color", Color.WHITE),
		"cutout": blend_mode == 1,
		"blended": blend_mode >= 2,
		"double_sided": int(_param(shader_material, &"_CullMode", 2)) == 0,
		"alpha_scissor": float(_param(shader_material, &"_Cutoff", 0.5)),
		"emission_texture": _param(shader_material, &"_EmissionMap", null),
		"emission_color": _param(shader_material, &"_EmissionColor", Color.BLACK),
		"mtoon": mtoon,
	}


static func _param(p_material: ShaderMaterial, p_name: StringName, p_default: Variant) -> Variant:
	var value: Variant = p_material.get_shader_parameter(p_name)
	return p_default if value == null else value


# Anime shade colours per kind of surface (MToon parameters, when the model has them, replace these):
# skin shades warm and pink with a warm band at the shadow edge; hair and clothes shade cool (lavender-blue).
static func _apply_shade_preset(p_material: ShaderMaterial, p_kind: String, p_name: String) -> void:
	if p_kind == "face" or p_name.contains("_skin"):
		p_material.set_shader_parameter(&"shadow_tint", Color(0.98, 0.78, 0.76))
		p_material.set_shader_parameter(&"shadow_saturation", 0.35)
		p_material.set_shader_parameter(&"terminator_strength", 0.28)
		p_material.set_shader_parameter(&"terminator_color", Color(1.0, 0.66, 0.56))
	elif p_kind == "hair":
		p_material.set_shader_parameter(&"shadow_tint", Color(0.7, 0.68, 0.84))
		p_material.set_shader_parameter(&"shadow_saturation", 0.5)
		p_material.set_shader_parameter(&"terminator_strength", 0.06)
	else:
		p_material.set_shader_parameter(&"shadow_tint", Color(0.74, 0.72, 0.88))
		p_material.set_shader_parameter(&"shadow_saturation", 0.5)
		p_material.set_shader_parameter(&"terminator_strength", 0.12)


# MToon gives the shadow colour directly (shade colour x texture); Hikari multiplies the lit albedo by a tint,
# so the tint is the shade colour divided by the lit colour. A black MToon rim means "no rim".
static func _apply_mtoon(p_material: ShaderMaterial, p_mtoon: Dictionary, p_albedo_color: Color) -> void:
	if p_mtoon.has("shade_color"):
		var shade: Color = p_mtoon["shade_color"]
		var tint := Vector3(
				shade.r / maxf(p_albedo_color.r, 0.01),
				shade.g / maxf(p_albedo_color.g, 0.01),
				shade.b / maxf(p_albedo_color.b, 0.01))
		p_material.set_shader_parameter(&"shadow_tint", Color(minf(tint.x, 1.0), minf(tint.y, 1.0), minf(tint.z, 1.0)))
	if p_mtoon.has("rim_color"):
		var rim: Color = p_mtoon["rim_color"]
		var strength := maxf(rim.r, maxf(rim.g, rim.b))
		p_material.set_shader_parameter(&"rim_strength", strength)
		if strength > 0.0:
			p_material.set_shader_parameter(&"rim_color", Color(rim.r / strength, rim.g / strength, rim.b / strength))


func _make(shader_name: String, albedo_texture: Texture2D, albedo_color: Color) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = _shader(shader_name)
	material.set_shader_parameter(&"albedo_texture", albedo_texture)
	material.set_shader_parameter(&"albedo_color", albedo_color)
	return material


static func _shader(shader_name: String) -> Shader:
	if not _shaders.has(shader_name):
		_shaders[shader_name] = load(SHADER_DIR + shader_name + ".gdshader")
	return _shaders[shader_name]
