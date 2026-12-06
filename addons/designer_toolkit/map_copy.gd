@tool
extends RefCounted
## Copies a saved map and its local settings through Godot's scene/resource serializers.

const ResourceLibrary = preload("res://addons/designer_toolkit/resource_library.gd")


static func data_path_for(destination_path: String) -> String:
	return destination_path.get_basename() + "_data.tres"


static func duplicate_map(source_path: String, destination_path: String) -> Error:
	if not _project_path(source_path, ["tscn", "scn"]) or not _project_path(destination_path, ["tscn"]):
		return ERR_INVALID_PARAMETER
	var data_path := data_path_for(destination_path)
	if _exists(destination_path) or _exists(data_path):
		return ERR_ALREADY_EXISTS
	if not DirAccess.dir_exists_absolute(destination_path.get_base_dir()):
		return ERR_FILE_BAD_PATH
	if not FileAccess.file_exists(source_path):
		return ERR_FILE_NOT_FOUND

	var source := ResourceLoader.load(source_path, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE_DEEP) as PackedScene
	if source == null or not source.can_instantiate():
		return ERR_INVALID_DATA
	var edit_state := PackedScene.GEN_EDIT_STATE_MAIN if Engine.is_editor_hint() else PackedScene.GEN_EDIT_STATE_DISABLED
	var instance := source.instantiate(edit_state)
	if instance == null:
		return ERR_INVALID_DATA
	var map := instance as LevelMap
	if map == null or map.data == null:
		instance.free()
		return ERR_INVALID_DATA
	var library := ResourceLibrary.new()
	library.refresh()
	var data_id := library.suggest_id(StringName("%s_copy" % map.data.id))
	var settings := library.duplicate_resource(map.data, data_id) as LevelData
	if settings == null:
		map.free()
		return ERR_CANT_CREATE

	# Pack with the new resource, then assign its path before serializing the scene.
	map.data = settings
	var copy := PackedScene.new()
	var result := copy.pack(map)
	map.free()
	if result != OK:
		return result
	if _exists(destination_path) or _exists(data_path):
		return ERR_ALREADY_EXISTS
	result = ResourceSaver.save(settings, data_path, ResourceSaver.FLAG_CHANGE_PATH)
	if result != OK:
		return result
	if settings.resource_path != data_path:
		settings.take_over_path(data_path)
	result = ResourceSaver.save(copy, destination_path)
	if result != OK:
		DirAccess.remove_absolute(data_path)
	return result


static func _project_path(path: String, extensions: PackedStringArray) -> bool:
	return path.begins_with("res://") and path == path.simplify_path() and not "\\" in path and not "::" in path and path.get_extension() in extensions


static func _exists(path: String) -> bool:
	return FileAccess.file_exists(path) or DirAccess.dir_exists_absolute(path)
