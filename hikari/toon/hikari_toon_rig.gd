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
## Put the character's meshes on Hikari's character shadow layer (project setting
## rendering/hikari/shadows/character_shadow_layer), so it gets its own sharp sun shadow. Does nothing when the
## setting is 0 or missing (stock Godot).
@export var character_shadow := true

static var _converted: Dictionary = {}
static var _shaders: Dictionary = {}

var _skeleton: Skeleton3D
var _head_index := -1
var _faces: Array[GeometryInstance3D] = []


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
	set_process(_head_index >= 0 and not _faces.is_empty())


func _process(_delta: float) -> void:
	var head := _skeleton.global_transform * _skeleton.get_bone_global_pose(_head_index)
	var basis := head.basis.orthonormalized()
	var center := head * head_center_offset
	var forward := basis.z * forward_sign
	var right := basis.x * forward_sign
	for face in _faces:
		face.set_instance_shader_parameter(&"head_center", center)
		face.set_instance_shader_parameter(&"head_forward", forward)
		face.set_instance_shader_parameter(&"head_right", right)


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
	var key := "%d:%s:%s:%s:%s" % [source.get_instance_id(), kind, outlines, see_through_eyes, outline_width_pixels]
	if _converted.has(key):
		return _converted[key]
	var standard := source as BaseMaterial3D
	if standard == null or kind.is_empty():
		_converted[key] = null
		return null

	var albedo_texture := standard.albedo_texture
	var cutout := standard.transparency in [BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR, BaseMaterial3D.TRANSPARENCY_ALPHA_HASH]
	var blended := standard.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA
	var double_sided := standard.cull_mode == BaseMaterial3D.CULL_DISABLED
	var result: Material

	match kind:
		"face":
			result = _make("hikari_toon_face", albedo_texture, standard.albedo_color)
		"hair":
			# Blended hair sorts badly and costs overdraw: hair is always drawn as a cut-out.
			result = _make("hikari_toon_hair", albedo_texture, standard.albedo_color)
		"surface":
			var shader := "hikari_toon_cutout" if (cutout or blended) else ("hikari_toon_double_sided" if double_sided else "hikari_toon")
			result = _make(shader, albedo_texture, standard.albedo_color)
			if standard.emission_enabled:
				result.set_shader_parameter(&"emission_texture", standard.emission_texture)
				result.set_shader_parameter(&"emission_color", standard.emission * standard.emission_energy_multiplier)
		"eye", "eye_see_through":
			# Eyes keep their unlit look; the see-through pass draws them over hair.
			var eye := standard.duplicate() as BaseMaterial3D
			eye.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			if see_through_eyes and kind == "eye_see_through":
				var pass_material := ShaderMaterial.new()
				pass_material.shader = _shader("hikari_see_through")
				pass_material.set_shader_parameter(&"albedo_texture", albedo_texture)
				pass_material.set_shader_parameter(&"albedo_color", standard.albedo_color)
				pass_material.render_priority = 10
				eye.next_pass = pass_material
			result = eye

	if outlines and kind in ["face", "hair", "surface"] and not source.resource_name.to_lower().contains("mouth"):
		var outline := ShaderMaterial.new()
		var outline_cutout := kind == "hair" or cutout or blended
		outline.shader = _shader("hikari_outline_cutout" if outline_cutout else "hikari_outline")
		outline.set_shader_parameter(&"albedo_texture", albedo_texture)
		outline.set_shader_parameter(&"width_pixels", outline_width_pixels * (0.6 if kind == "face" else 1.0))
		result.next_pass = outline

	result.resource_name = "Hikari " + source.resource_name
	_converted[key] = result
	return result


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
