extends CheckButton

var settings_path: String = "user://combat_display.cfg"


func _ready() -> void:
	var settings := ConfigFile.new()
	var enabled: Variant = true
	if settings.load(settings_path) == OK:
		enabled = settings.get_value("combat", "damage_numbers", true)
	set_pressed_no_signal(enabled if enabled is bool else true)
	toggled.connect(_save)


func _save(enabled: bool) -> void:
	var settings := ConfigFile.new()
	settings.set_value("combat", "damage_numbers", enabled)
	settings.save(settings_path)
