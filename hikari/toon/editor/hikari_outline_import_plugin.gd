@tool
class_name HikariOutlineImportPlugin
extends EditorScenePostImportPlugin
## Adds Hikari options to 3D scene import, applied before LODs and shadow meshes are generated:
## - "Smooth Outline Normals": smoothed outline normals of HikariOutlineNormals in CUSTOM0;
## - "Merge Surfaces": surfaces with the same material joined (HikariSurfaceMerge), which HikariToonRig otherwise
##   does when the scene loads.

const OPTION := "hikari/smooth_outline_normals"
const OPTION_MERGE := "hikari/merge_surfaces"


func _get_import_options(_path: String) -> void:
	add_import_option_advanced(TYPE_BOOL, OPTION, false)
	add_import_option_advanced(TYPE_BOOL, OPTION_MERGE, false)


func _pre_process(p_scene: Node) -> void:
	var merge: bool = get_option_value(OPTION_MERGE)
	var smooth: bool = get_option_value(OPTION)
	if not merge and not smooth:
		return
	for node in p_scene.find_children("*", "ImporterMeshInstance3D", true, false):
		var mesh := (node as ImporterMeshInstance3D).mesh
		if mesh == null:
			continue
		if merge:
			HikariSurfaceMerge.merge_importer_mesh(mesh) # First, so the outline normals are welded over joined surfaces.
		if smooth:
			HikariOutlineNormals.bake_importer_mesh(mesh)
