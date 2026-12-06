extends RefCounted

const MapCopy = preload("res://addons/designer_toolkit/map_copy.gd")
const SOURCE := "res://scenes/maps/core_map.tscn"


static func run(_tree: SceneTree, check: Callable) -> void:
	var directory := "res://.local/map_copy_%d" % Time.get_ticks_usec()
	var created := DirAccess.make_dir_recursive_absolute(directory)
	check.call(created == OK, "Map copy fixture directory is writable")
	if created != OK:
		return
	var destination := directory.path_join("copied_map.tscn")
	var settings := MapCopy.data_path_for(destination)
	var original_text := FileAccess.get_file_as_string(SOURCE)
	var original_settings := FileAccess.get_file_as_string("res://data/levels/core_level.tres")
	var original := _load_map(SOURCE)
	var result := MapCopy.duplicate_map(SOURCE, destination)
	check.call(result == OK, "Toolkit writes a new map and its settings")
	if result == OK:
		var copied_text := FileAccess.get_file_as_string(destination)
		var copied_settings := FileAccess.get_file_as_string(settings)
		check.call(MapCopy.duplicate_map(SOURCE, destination) == ERR_ALREADY_EXISTS, "Map copy rejects an existing destination")
		check.call(FileAccess.get_file_as_string(destination) == copied_text and FileAccess.get_file_as_string(settings) == copied_settings, "An existing copy and its settings survive a conflicting request")
		var copy := _load_map(destination)
		check.call(copy != null and original != null, "Copied map opens as a LevelMap")
		if copy != null and original != null:
			_check_copy(original, copy, settings, check)
		if copy != null:
			copy.free()
		DirAccess.remove_absolute(destination)
		check.call(MapCopy.duplicate_map(SOURCE, destination) == ERR_ALREADY_EXISTS and not FileAccess.file_exists(destination), "Map copy detects a conflicting settings file before writing the scene")
		DirAccess.remove_absolute(settings)
	check.call(MapCopy.duplicate_map("res://scenes/player.tscn", destination) == ERR_INVALID_DATA, "Toolkit rejects a scene with a different root type")
	check.call(FileAccess.get_file_as_string(SOURCE) == original_text and FileAccess.get_file_as_string("res://data/levels/core_level.tres") == original_settings, "Copying leaves the original scene and LevelData files intact")
	if original != null:
		original.free()
	for path: String in [destination, settings]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(directory)


static func _check_copy(original: LevelMap, copy: LevelMap, settings: String, check: Callable) -> void:
	check.call(copy.data != null and copy.data != original.data and copy.data.resource_path == settings and copy.data.id != original.data.id, "Copied LevelData has its own file and ID")
	if copy.data == null:
		return
	check.call(copy.data.bounds == original.data.bounds and copy.data.camera_zoom == original.data.camera_zoom, "Level bounds and camera settings survive duplication")
	check.call(copy.data.economy != original.data.economy and copy.data.economy.id != original.data.economy.id and copy.data.economy.starting_coins == original.data.economy.starting_coins, "The embedded economy is independently editable")
	check.call(copy.data.player == original.data.player and copy.data.wave_sequence == original.data.wave_sequence, "Copy keeps references to the shared player and wave sequence")
	var original_ground := original.get_node_or_null("Ground") as TileMapLayer
	var copy_ground := copy.get_node_or_null("Ground") as TileMapLayer
	check.call(copy_ground != null and original_ground != null and copy_ground.tile_set == original_ground.tile_set and copy_ground.tile_map_data == original_ground.tile_map_data, "Copied ground keeps the original tile set and cell layout")
	var original_hq := original.get_node_or_null("Objects/Hq") as BuildingSlot
	var copy_hq := copy.get_node_or_null("Objects/Hq") as BuildingSlot
	check.call(copy_hq != null and original_hq != null and copy_hq.building == original_hq.building and copy_hq.position == original_hq.position, "Copy preserves the slot placement and external building reference")
	check.call(copy.validate_layout().is_empty(), "Copied map passes layout and content validation")
	var original_bounds := original.data.bounds
	copy.data.bounds.size += Vector2(64, 64)
	check.call(ResourceSaver.save(copy.data) == OK, "The copied LevelData can be edited and saved")
	var reopened := ResourceLoader.load(settings, "", ResourceLoader.CACHE_MODE_IGNORE) as LevelData
	check.call(reopened != null and reopened.bounds == copy.data.bounds and original.data.bounds == original_bounds, "Saved map settings edits leave the source configuration unchanged")


static func _load_map(path: String) -> LevelMap:
	var scene := ResourceLoader.load(path, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
	return scene.instantiate() as LevelMap if scene != null else null
