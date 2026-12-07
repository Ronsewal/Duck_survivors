class_name SettingsPanel
extends ColorRect

signal close_requested

@onready var _russian: Button = %Russian
@onready var _english: Button = %English
@onready var _options: Dictionary[StringName, CheckButton] = {
	LocaleSettings.MUSIC: %Music,
	LocaleSettings.SOUND: %Sound,
	LocaleSettings.EFFECTS: %Effects,
	LocaleSettings.DAMAGE_NUMBERS: %DamageNumbers,
	LocaleSettings.CAMERA_SHAKE: %CameraShake,
	LocaleSettings.VIBRATION: %Vibration,
}
var _settings: LocaleSettings


func _ready() -> void:
	_settings = LocaleSettings.initialize(get_tree())
	_russian.pressed.connect(_set_language.bind("ru"))
	_english.pressed.connect(_set_language.bind("en"))
	%Back.pressed.connect(close_requested.emit)
	%Vibration.visible = OS.has_feature("android")
	for key: StringName in _options:
		_options[key].toggled.connect(_set_toggle.bind(key))
		_refresh(key)
	_settings.changed.connect(_refresh)
	visibility_changed.connect(_focus_language)
	_refresh(LocaleSettings.LANGUAGE)


func _set_language(language: String) -> void:
	_settings.set_preference(LocaleSettings.LANGUAGE, language)
	_refresh(LocaleSettings.LANGUAGE)


func _set_toggle(value: bool, key: StringName) -> void:
	if _settings.set_preference(key, value) != OK:
		_refresh(key)


func _focus_language() -> void:
	if is_visible_in_tree():
		var selected := _russian if _settings.language() == "ru" else _english
		selected.grab_focus()


func _refresh(key: StringName) -> void:
	if key == LocaleSettings.LANGUAGE:
		_russian.set_pressed_no_signal(_settings.language() == "ru")
		_english.set_pressed_no_signal(_settings.language() == "en")
	elif _options.has(key):
		_options[key].set_pressed_no_signal(_settings.enabled(key))
