extends Control
## Entry point for the current playable development scene.

@onready var language_button: Button = $Margin/Content/Language
@onready var quit_button: Button = $Margin/Content/Quit
var _weapon_picker: StartingWeaponPicker


func _ready() -> void:
	LocaleSettings.initialize(get_tree())
	language_button.pressed.connect(_toggle_language)
	quit_button.pressed.connect(_quit)
	$Margin/Content/Play.pressed.connect(_play)
	quit_button.visible = not OS.has_feature("mobile")
	$Margin/Content/MapSelect.add_item(tr("CORE_MAP"))
	if OS.is_debug_build():
		var sandbox := Button.new()
		sandbox.text = "Sandbox"
		sandbox.custom_minimum_size = Vector2(0, 104)
		sandbox.pressed.connect(func() -> void: get_tree().change_scene_to_file("res://scenes/sandbox/sandbox.tscn"))
		$Margin/Content.add_child(sandbox)
		$Margin/Content.move_child(sandbox, quit_button.get_index())


func _toggle_language() -> void:
	var next_locale: String = "en" if TranslationServer.get_locale().begins_with("ru") else "ru"
	TranslationServer.set_locale(next_locale)
	$Margin/Content/MapSelect.set_item_text(0, tr("CORE_MAP"))


func _quit() -> void:
	get_tree().quit()


func _play() -> void:
	$Margin/Content.hide()
	_weapon_picker = StartingWeaponPicker.new()
	_weapon_picker.name = "StartingWeaponPicker"
	_weapon_picker.picked.connect(_launch_level, CONNECT_ONE_SHOT)
	_weapon_picker.cancelled.connect(_close_picker)
	$Margin.add_child(_weapon_picker)


func _launch_level(starter: AbilityData) -> void:
	var level = (load("res://scenes/core_level.tscn") as PackedScene).instantiate()
	level.starting_weapon_override = starter
	get_tree().change_scene_to_node(level)


func _close_picker() -> void:
	_weapon_picker.hide()
	_weapon_picker.queue_free()
	_weapon_picker = null
	$Margin/Content.show()
	$Margin/Content/Play.grab_focus()


func _unhandled_key_input(event: InputEvent) -> void:
	if is_instance_valid(_weapon_picker) and event.is_action_pressed("ui_cancel"):
		_close_picker()
		get_viewport().set_input_as_handled()
