extends SceneTree
## Actual menu, build, start, pause and repeat inputs at portrait resolutions.


func _initialize() -> void:
	_run.call_deferred()
	_watchdog.call_deferred()


func _watchdog() -> void:
	await create_timer(55).timeout
	push_error("Session capture timed out")
	quit(1)


func frames(count: int = 4) -> void:
	for frame: int in count:
		await process_frame


func require(condition: bool, message: String) -> bool:
	if not condition:
		push_error(message)
		quit(1)
	return condition


func click(button: Control, touch: bool = false) -> void:
	var point := button.get_global_rect().get_center()
	for pressed: bool in [true, false]:
		if touch:
			var event := InputEventScreenTouch.new()
			event.index = 0
			event.pressed = pressed
			event.position = point
			root.push_input(event, true)
		else:
			var event := InputEventMouseButton.new()
			event.button_index = MOUSE_BUTTON_LEFT
			event.pressed = pressed
			event.position = point
			event.global_position = point
			root.push_input(event, true)
		await process_frame
	await frames()


func capture(suffix: String) -> void:
	await RenderingServer.frame_post_draw
	var path := "res://.tools/w04_%dx%d_%s.png" % [root.size.x, root.size.y, suffix]
	if require(root.get_texture().get_image().save_png(path) == OK, "Cannot save session screenshot"):
		print("Screenshot: ", path)


func _run() -> void:
	LocaleSettings.initialize(self)
	TranslationServer.set_locale("ru")
	var menu := (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(menu)
	current_scene = menu
	await frames()
	await capture("menu_ru")
	await click(menu.get_node("Margin/Content/Play"))
	var level := current_scene
	level.pause_controller.pause_on_focus_loss = false
	level.pause_controller.reset()
	level.player.set_physics_process(false)
	level.player.camera.position_smoothing_enabled = false
	await frames()
	await capture("day_ru")
	var farm := level.get_node("Map/Objects/Farm") as BuildingSlot
	level.player.position = farm.position + Vector2(0, 100)
	level.player.camera.reset_smoothing()
	level.player.camera.force_update_scroll()
	await frames(10)
	await capture("build_ru")
	await click(level.construction_ui.action, true)
	if not require(farm.is_built(), "Touch purchase must construct farm"):
		return
	await capture("upgrades_ru")
	await click(level.start_button)
	if not require(level.session.phase == SessionController.Phase.NIGHT and level.joystick.active_pointer == -1 and not level.construction_ui.is_open(), "Start click begins battle and closes construction without activating joystick"):
		return
	await capture("night_ru")
	await click(level.get_node("HUD/Layout/Header/Row/Pause"))
	if not require(paused and level.get_node("HUD/Layout/Pause").visible, "Real pause click stops simulation"):
		return
	await capture("pause_ru")
	TranslationServer.set_locale("en")
	await frames()
	await capture("pause_en")
	await click(level.get_node("HUD/Layout/Pause/Center/Panel/Content/Resume"))
	await capture("night_en")
	var hq := level.get_node("Map/Objects/Hq") as BuildingSlot
	hq.health.receive(DamageEvent.new(1000000, HealthComponent.Team.ENEMY))
	await frames()
	await capture("defeat_en")
	if not require(level.result_panel.visible, "Defeat opens report"):
		return
	await click(level.result_title.get_parent().get_child(2))
	level = current_scene
	level.pause_controller.pause_on_focus_loss = false
	level.pause_controller.reset()
	if not require(level.session.wave == 1 and level.experience.level == 1 and level.construction.wallet.balance == 400, "Real repeat click loads a fresh session"):
		return
	level.experience.add_experience(10)
	await frames()
	if not require(paused and level.get_node("HUD/Layout/LevelUp").visible, "Core Level Up pauses the session"):
		return
	await capture("level_up_en")
	await click(level.get_node("HUD/Layout/LevelUp/Center/Panel/Content/Card0"))
	if not require(not paused, "Actual ability card resumes the session"):
		return
	level.session.wave = 10
	level.construction.set_wave(10)
	level.session.wave_validation = func(_wave: WaveData) -> bool: return true
	level.session.scheduler_status = func() -> Dictionary: return {"events_complete": true, "queue_empty": true}
	level.scheduler.set_physics_process(false)
	level.session.start_wave()
	# Fixture completes the final wave; full authored scheduler coverage is in tests.
	level.session._physics_process(0)
	await frames()
	if not require(level.result_panel.visible and level.session.phase == SessionController.Phase.VICTORY, "Final completion opens victory report"):
		return
	await capture("victory_en")
	print("W04 real inputs and portrait session UI passed")
	quit(0)
