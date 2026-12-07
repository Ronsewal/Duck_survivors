class_name LocaleSettings
extends RefCounted

signal changed(key: StringName)

const LANGUAGE := &"language"
const MUSIC := &"music"
const SOUND := &"sound"
const EFFECTS := &"effects"
const DAMAGE_NUMBERS := &"damage_numbers"
const CAMERA_SHAKE := &"camera_shake"
const VIBRATION := &"vibration"
const MUSIC_BUS := &"Music"
const SOUND_BUS := &"Sound"
const OPTIONAL_EFFECTS_GROUP := &"optional_combat_effects"

const PATH := "user://settings.json"
const LEGACY_PATH := "user://combat_display.cfg"
const DEFAULTS := {
	LANGUAGE: "ru",
	MUSIC: true,
	SOUND: true,
	EFFECTS: true,
	DAMAGE_NUMBERS: true,
	CAMERA_SHAKE: true,
	VIBRATION: true,
}
const TREE_KEY := &"game_settings"

var _path: String
var _values: Dictionary = DEFAULTS.duplicate()
var _tree: SceneTree


func _init(path: String = PATH, legacy_path: String = LEGACY_PATH) -> void:
	_path = path
	if not FileAccess.file_exists(path):
		if not legacy_path.is_empty() and FileAccess.file_exists(legacy_path):
			var legacy := ConfigFile.new()
			if legacy.load(legacy_path) == OK:
				var numbers: Variant = legacy.get_value("combat", "damage_numbers", true)
				if numbers is bool:
					_values[DAMAGE_NUMBERS] = numbers
		return
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(path)) != OK or not json.data is Dictionary:
		return
	for key: StringName in DEFAULTS:
		var value: Variant = json.data.get(String(key))
		if _valid(key, value):
			_values[key] = value


static func initialize(tree: SceneTree, path: String = PATH) -> LocaleSettings:
	if tree.has_meta(TREE_KEY):
		return tree.get_meta(TREE_KEY) as LocaleSettings
	var settings := LocaleSettings.new(path, LEGACY_PATH if path == PATH else "")
	settings._tree = tree
	tree.set_meta(TREE_KEY, settings)
	settings.changed.connect(settings._apply)
	for key: StringName in DEFAULTS:
		settings._apply(key)
	return settings


func language() -> String:
	return _values[LANGUAGE]


func enabled(key: StringName) -> bool:
	return _values.get(key, false) == true


func set_preference(key: StringName, value: Variant) -> Error:
	if not _valid(key, value):
		return ERR_INVALID_PARAMETER
	if _values[key] == value:
		return OK
	var previous: Variant = _values[key]
	_values[key] = value
	var save_error := _save()
	if save_error != OK:
		_values[key] = previous
		return save_error
	changed.emit(key)
	return OK


func vibrate(duration_ms: int = 40) -> void:
	if enabled(VIBRATION) and OS.has_feature("android"):
		Input.vibrate_handheld(duration_ms)


func _save() -> Error:
	var temporary := _path + ".tmp"
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(JSON.stringify(_values, "\t") + "\n")
	file.flush()
	var write_error := file.get_error()
	file.close()
	if write_error != OK:
		return write_error
	return DirAccess.rename_absolute(temporary, _path)


func _apply(key: StringName) -> void:
	match key:
		LANGUAGE:
			TranslationServer.set_locale(language())
		MUSIC:
			_set_bus_muted(MUSIC_BUS, not enabled(MUSIC))
		SOUND:
			_set_bus_muted(SOUND_BUS, not enabled(SOUND))
		EFFECTS:
			if not enabled(EFFECTS):
				_tree.call_group(OPTIONAL_EFFECTS_GROUP, &"hide")


static func _valid(key: StringName, value: Variant) -> bool:
	if key == LANGUAGE:
		return value is String and value in ["ru", "en"]
	return DEFAULTS.has(key) and value is bool


static func _set_bus_muted(bus: StringName, muted: bool) -> void:
	var index := AudioServer.get_bus_index(bus)
	if index >= 0:
		AudioServer.set_bus_mute(index, muted)
