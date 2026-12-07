extends RefCounted


static func run(tree: SceneTree, check: Callable) -> void:
	var feedback := tree.root.get_node_or_null("UiFeedback") as AudioStreamPlayer
	check.call(feedback != null and feedback.stream != null and feedback.bus == LocaleSettings.SOUND_BUS, "UI feedback plays an original sound on the Sound bus")
	if feedback == null:
		return
	var settings := LocaleSettings.initialize(tree)
	var sound_enabled := settings.enabled(LocaleSettings.SOUND)
	var was_paused := tree.paused
	settings.set_preference(LocaleSettings.SOUND, true)
	tree.paused = true
	var viewport := SubViewport.new()
	viewport.size = Vector2i(128, 128)
	viewport.process_mode = Node.PROCESS_MODE_ALWAYS
	tree.root.add_child(viewport)
	var button := Button.new()
	button.size = Vector2(128, 128)
	viewport.add_child(button)

	feedback.stop()
	_click(viewport)
	await tree.process_frame
	check.call(feedback.playing and feedback.can_process(), "A dynamically added button plays feedback even while the game is paused")
	feedback.stop()
	button.disabled = true
	_click(viewport)
	await tree.process_frame
	check.call(not feedback.playing, "Disabled buttons give no feedback")
	button.free()

	var sound_toggle := CheckButton.new()
	sound_toggle.size = Vector2(128, 128)
	sound_toggle.set_pressed_no_signal(true)
	sound_toggle.toggled.connect(func(value: bool) -> void: settings.set_preference(LocaleSettings.SOUND, value))
	viewport.add_child(sound_toggle)
	_click(viewport)
	await tree.process_frame
	check.call(not settings.enabled(LocaleSettings.SOUND) and not feedback.playing, "Disabling sound takes effect for the same button press")
	_click(viewport)
	await tree.process_frame
	check.call(settings.enabled(LocaleSettings.SOUND) and feedback.playing, "Enabling sound plays feedback for the same button press")

	feedback.stop()
	viewport.free()
	tree.paused = was_paused
	settings.set_preference(LocaleSettings.SOUND, sound_enabled)


static func _click(viewport: Viewport) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = Vector2(50, 50)
		event.pressed = pressed
		viewport.push_input(event, true)
