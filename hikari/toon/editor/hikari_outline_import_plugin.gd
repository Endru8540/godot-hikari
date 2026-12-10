@tool
class_name HikariOutlineImportPlugin
extends EditorScenePostImportPlugin
## Adds the "Hikari > Smooth Outline Normals" option to 3D scene import. When on, every mesh of the scene gets the
## smoothed outline normals of HikariOutlineNormals in CUSTOM0, before LODs and shadow meshes are generated.

const OPTION := "hikari/smooth_outline_normals"


func _get_import_options(_path: String) -> void:
	add_import_option_advanced(TYPE_BOOL, OPTION, false)


func _pre_process(p_scene: Node) -> void:
	if not get_option_value(OPTION):
		return
	for node in p_scene.find_children("*", "ImporterMeshInstance3D", true, false):
		var mesh := (node as ImporterMeshInstance3D).mesh
		if mesh != null:
			HikariOutlineNormals.bake_importer_mesh(mesh)
