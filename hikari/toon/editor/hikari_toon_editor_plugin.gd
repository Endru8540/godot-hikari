@tool
extends EditorPlugin
## Editor side of the Hikari toon kit: registers the outline normal import option.

var import_plugin: HikariOutlineImportPlugin


func _enter_tree() -> void:
	import_plugin = HikariOutlineImportPlugin.new()
	add_scene_post_import_plugin(import_plugin)


func _exit_tree() -> void:
	remove_scene_post_import_plugin(import_plugin)
	import_plugin = null
