@tool
extends RefCounted

const CORE_SESSION: PackedScene = preload("res://scenes/core_level.tscn")
const PLAY_SCENE := "res://.godot/designer_toolkit_level_play.tscn"


static func play(map: LevelMap) -> String:
	if not is_instance_valid(map) or EditorInterface.get_edited_scene_root() != map:
		return "Open the map scene before playing it"
	if map.scene_file_path.is_empty():
		return "Save the map scene before playing it"
	if not map.get_node_or_null("Objects") is Node2D:
		return "A playable map requires a Node2D named Objects"
	var result := OK
	if map.data != null and not map.data.is_built_in():
		result = ResourceSaver.save(map.data)
	if result == OK:
		result = EditorInterface.save_scene()
	if result != OK:
		return "Could not save the map: %s" % error_string(result)
	result = save_play_scene(map.scene_file_path, PLAY_SCENE)
	if result != OK:
		return "Could not prepare the playable scene: %s" % error_string(result)
	if EditorInterface.is_playing_scene():
		EditorInterface.stop_playing_scene()
	EditorInterface.play_custom_scene(PLAY_SCENE)
	return ""


static func save_play_scene(map_path: String, output_path: String) -> Error:
	var selected_map := ResourceLoader.load(map_path, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
	if selected_map == null:
		return ERR_CANT_OPEN
	var session := CORE_SESSION.instantiate()
	session.map_scene = selected_map
	var scene := PackedScene.new()
	var result := scene.pack(session)
	session.free()
	if result == OK:
		result = ResourceSaver.save(scene, output_path)
	return result
