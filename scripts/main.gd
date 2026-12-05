extends Control
## Bootstrap screen only. Gameplay is introduced in the following milestones.

@onready var language_button: Button = $Margin/Content/Language
@onready var quit_button: Button = $Margin/Content/Quit


func _ready() -> void:
	TranslationServer.set_locale("ru")
	language_button.pressed.connect(_toggle_language)
	quit_button.pressed.connect(_quit)
	quit_button.visible = not OS.has_feature("mobile")


func _toggle_language() -> void:
	var next_locale: String = "en" if TranslationServer.get_locale().begins_with("ru") else "ru"
	TranslationServer.set_locale(next_locale)


func _quit() -> void:
	get_tree().quit()
