@tool
extends RefCounted

const SANDBOX: PackedScene = preload("res://scenes/sandbox/sandbox.tscn")
const PLAY_PATH := "res://.godot/designer_toolkit_sandbox.tscn"


static func play(options: Dictionary) -> String:
	var result := save_scene(options, PLAY_PATH)
	if result != OK:
		return "Could not prepare the Sandbox: %s" % error_string(result)
	if EditorInterface.is_playing_scene():
		EditorInterface.stop_playing_scene()
	EditorInterface.play_custom_scene(PLAY_PATH)
	return ""


static func save_scene(options: Dictionary, path: String) -> Error:
	var session := SANDBOX.instantiate()
	session.map_scene = options.get("map") as PackedScene
	session.sandbox_options = options.duplicate()
	session.sandbox_options.erase("map")
	var packed := PackedScene.new()
	var result := packed.pack(session)
	session.free()
	if result == OK:
		result = ResourceSaver.save(packed, path)
	return result
