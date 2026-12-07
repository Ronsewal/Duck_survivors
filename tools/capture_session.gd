extends SceneTree
## Actual menu, HUD, movement, build, pause and repeat inputs at portrait resolutions.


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


func pointer_button(point: Vector2, pressed: bool, touch: bool = false) -> void:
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


func click(button: Control, touch: bool = false) -> void:
	var point := button.get_global_rect().get_center()
	for pressed: bool in [true, false]:
		pointer_button(point, pressed, touch)
		await process_frame
	await frames()


func capture(suffix: String, prefix: String = "w04") -> void:
	await RenderingServer.frame_post_draw
	var path := "res://.tools/%s_%dx%d_%s.png" % [prefix, root.size.x, root.size.y, suffix]
	if require(root.get_texture().get_image().save_png(path) == OK, "Cannot save session screenshot"):
		print("Screenshot: ", path)


func _check_day_hud(level: Node, locale: String) -> bool:
	var preview_prefix := "Состав волны: " if locale == "ru" else "Incoming: "
	var enemy_name := "Ходок" if locale == "ru" else "Walker"
	var battle_text := "В бой!" if locale == "ru" else "Battle!"
	if not require(level.preview_status.is_visible_in_tree() and level.preview_status.text.begins_with(preview_prefix) and level.preview_status.text.contains(enemy_name + " ×"), "Day HUD shows localized enemy types and counts in " + locale):
		return false
	if not require(level.start_button.is_visible_in_tree() and level.start_button.icon == null and level.tr(level.start_button.text) == battle_text, "Day start shows its localized label without an icon in " + locale):
		return false
	if not require(not level.forecast_status.visible, "Income forecast starts closed"):
		return false
	var coins_point: Vector2 = level.coins_button.get_global_rect().get_center()
	pointer_button(coins_point, true)
	var pointer_ignored: bool = level.joystick.active_pointer == -1
	pointer_button(coins_point, false)
	await frames()
	if not require(pointer_ignored, "Pressing the coins button never activates the world joystick"):
		return false
	var economy := level.construction.economy as EconomyService
	var expected_forecast: String = level.tr("ECONOMY_FORECAST") % [economy.forecast(), economy.forecast_reward()]
	if not require(level.forecast_status.is_visible_in_tree() and level.forecast_status.text == expected_forecast, "Coins open the localized forecast with current production and reward"):
		return false
	await capture("day_" + locale, "u01")
	level.debug_wave.value = level.session.last_wave
	level._debug_select_wave()
	await frames()
	var info: Control = level.get_node("HUD/Layout/Info")
	var slots: Control = level.get_node("HUD/Layout/Slots")
	if not require(level.warning_status.text == level.tr("SESSION_BOSS_WARNING") and level.preview_status.is_visible_in_tree(), "Final wave shows localized boss and enemy composition"):
		return false
	if not require(info.get_global_rect().end.y <= slots.get_global_rect().position.y and info.get_global_rect().end.y <= level.threats.get_global_rect().position.y, "Expanded forecast and boss preview leave the slots and edge markers clear"):
		return false
	await capture("boss_" + locale, "u01")
	level.debug_wave.value = 1
	level._debug_select_wave()
	await click(level.coins_button)
	return require(not level.forecast_status.visible and level.joystick.active_pointer == -1, "Second coins click closes the forecast without moving the player")


func _check_world_movement(level: Node) -> bool:
	var player: PlayerController = level.player
	for key: Key in [KEY_W, KEY_A, KEY_S, KEY_D]:
		var direction: Vector2 = {KEY_W: Vector2.UP, KEY_A: Vector2.LEFT, KEY_S: Vector2.DOWN, KEY_D: Vector2.RIGHT}[key]
		var before: Vector2 = player.position
		var press := InputEventKey.new()
		press.keycode = key
		press.physical_keycode = key
		press.pressed = true
		Input.parse_input_event(press)
		Input.flush_buffered_events()
		for frame: int in 8:
			await physics_frame
		var release := press.duplicate() as InputEventKey
		release.pressed = false
		Input.parse_input_event(release)
		Input.flush_buffered_events()
		if not require((player.position - before).dot(direction) > 0, "Physical %s key moves the player" % OS.get_keycode_string(key)):
			return false
		player.reset_input()
	var origin := root.get_visible_rect().size * Vector2(0.28, 0.65)
	pointer_button(origin, true, true)
	var drag := InputEventScreenDrag.new()
	drag.index = 0
	drag.relative = Vector2(level.joystick.radius, 0)
	drag.position = origin + drag.relative
	root.push_input(drag, true)
	var before := player.position
	for frame: int in 8:
		await physics_frame
	if not require(level.joystick.active_pointer == 0 and level.joystick.direction.x > 0 and player.position.x > before.x, "A touch drag in the free world activates the joystick and moves the player"):
		return false
	await capture("touch_ru", "u01")
	pointer_button(drag.position, false, true)
	var touch_released: bool = level.joystick.active_pointer == -1 and level.joystick.direction.is_zero_approx()
	player.reset_input()
	return require(touch_released, "Touch release resets the world joystick")


func _run() -> void:
	LocaleSettings.initialize(self)
	TranslationServer.set_locale("ru")
	var menu := (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(menu)
	current_scene = menu
	await frames()
	await capture("menu_ru")
	await click(menu.get_node("Margin/Content/Language"))
	if not require(TranslationServer.get_locale() == "en", "Main menu language click changes Russian to English"):
		return
	await click(menu.get_node("Margin/Content/Language"))
	if not require(TranslationServer.get_locale() == "ru", "Main menu language click changes English back to Russian"):
		return
	await click(menu.get_node("Margin/Content/Play"))
	var level := current_scene
	level.pause_controller.pause_on_focus_loss = false
	level.pause_controller.reset()
	level.player.camera.position_smoothing_enabled = false
	await frames()
	await capture("day_ru")
	if not await _check_day_hud(level, "ru") or not await _check_world_movement(level):
		return
	level.player.set_physics_process(false)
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
	var started_waves: Array[int] = []
	level.session.wave_started.connect(func(wave: int, _data: WaveData) -> void: started_waves.append(wave))
	var start_point: Vector2 = level.start_button.get_global_rect().get_center()
	pointer_button(start_point, true)
	var start_ignored_by_joystick: bool = level.joystick.active_pointer == -1
	pointer_button(start_point, false)
	pointer_button(start_point, true)
	pointer_button(start_point, false)
	await frames()
	if not require(started_waves == [1] and level.session.phase == SessionController.Phase.NIGHT and start_ignored_by_joystick and level.joystick.active_pointer == -1 and not level.construction_ui.is_open(), "Rapid clicks start the first wave exactly once and close construction without grabbing the joystick"):
		return
	if not require(not level.start_button.visible and not level.preview_status.visible, "Night hides the start button and upcoming enemy composition"):
		return
	await capture("night_ru")
	await capture("night_ru", "u01")
	await click(level.get_node("HUD/Layout/Header/Row/Pause"))
	if not require(paused and level.get_node("HUD/Layout/Pause").visible, "Real pause click stops simulation"):
		return
	await capture("pause_ru")
	var pause_content := level.get_node("HUD/Layout/Pause/Center/Panel/Content")
	for button: Button in pause_content.find_children("*", "Button", false, false):
		if button.text == "LANGUAGE_BUTTON":
			await click(button)
			break
	if not require(TranslationServer.get_locale() == "en", "Clicking the pause language control switches the session to English"):
		return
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
	if not await _check_day_hud(level, "en"):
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
	print("W04 and U01 real inputs and portrait session UI passed")
	quit(0)
