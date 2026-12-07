extends SceneTree


func _initialize() -> void:
	_verify.call_deferred()


func _verify() -> void:
	LocaleSettings.initialize(self, OS.get_cmdline_user_args()[0])
	var main := preload("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	if TranslationServer.get_locale() == "en" and main.tr("SETTINGS_TITLE") == "Settings":
		print("SETTINGS RESTORED")
		quit(0)
	else:
		quit(1)
