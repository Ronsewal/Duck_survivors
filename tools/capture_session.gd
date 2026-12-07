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
	var heading := "Состав волны:" if locale == "ru" else "Incoming:"
	var battle_text := "В бой!" if locale == "ru" else "Battle!"
	var title := level.preview_status.get_node("Heading") as Label
	if not require(level.preview_status.is_visible_in_tree() and title.tr(title.text) == heading and level.preview_status.get_child_count() > 1, "Day HUD shows the localized wave heading and enemies in " + locale):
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
	if not require(not level.forecast_status.is_visible_in_tree(), "Tapping the balance leaves preparation free of the forecast"):
		return false
	await capture("day_" + locale, "u01")
	level.debug_wave.value = level.session.last_wave
	level._debug_select_wave()
	await frames()
	var info: Control = level.get_node("HUD/Layout/Info")
	var slots: Control = level.get_node("HUD/Layout/Slots")
	if not require(level.warning_status.text == level.tr("SESSION_BOSS_WARNING") and level.preview_status.is_visible_in_tree(), "Final wave shows localized boss and enemy composition"):
		return false
	if not require(info.get_global_rect().end.y <= slots.get_global_rect().position.y and info.get_global_rect().end.y <= level.threats.get_global_rect().position.y, "Boss preview leaves the slots and edge markers clear"):
		return false
	await capture("boss_" + locale, "u01")
	level.debug_wave.value = 1
	level._debug_select_wave()
	return true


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
	var settings_path := "user://capture_settings_%d.json" % OS.get_process_id()
	LocaleSettings.initialize(self, settings_path)
	CampaignProfile.load_profile("user://capture_campaign_%s.json" % CampaignProfile.new_battle_id())
	var menu := (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(menu)
	current_scene = menu
	await frames()
	await capture("menu_ru")
	await click(menu.get_node("%MenuButton"))
	await click(menu.get_node("Margin/Content/SettingsButton"))
	var menu_settings := menu.get_node("Settings")
	await capture("settings_ru", "u03")
	await click(menu_settings.get_node("%English"))
	if not require(TranslationServer.get_locale() == "en", "Main menu language click changes Russian to English"):
		return
	await click(menu_settings.get_node("%Russian"))
	if not require(TranslationServer.get_locale() == "ru", "Main menu language click changes English back to Russian"):
		return
	await click(menu_settings.get_node("%Back"))
	await click(menu.get_node("Margin/Content/Play"))
	await capture("map_select_ru", "u04")
	await click(menu.get_node("%Prepare"), true)
	await click(menu.get_node("%Arsenal/Start"), true)
	if not require(current_scene.get("campaign_index") == 0, "Campaign launches First Line from preparation"):
		return
	# The HUD captures below use the ten-wave outpost and its 400-coin starting budget.
	change_scene_to_file("res://scenes/core_level.tscn")
	await scene_changed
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
	level.player.global_position = farm.global_position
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
	var details := pause_content.get_node("Details") as TabContainer
	var tabs := details.get_tab_bar()
	for index: int in [1, 2, 0]:
		var tab_center := tabs.get_global_transform_with_canvas() * tabs.get_tab_rect(index).get_center()
		pointer_button(tab_center, true, true)
		await process_frame
		pointer_button(tab_center, false, true)
		await frames()
		if not require(details.current_tab == index and paused, "Tap on tab %d at %s selected tab %d" % [index, tab_center, details.current_tab]):
			return
		if index == 1:
			await capture("abilities_ru", "u03")
	await click(pause_content.get_node("SettingsButton"), true)
	var pause_settings := level.get_node("HUD/Layout/Pause/Settings")
	await click(pause_settings.get_node("%English"))
	if not require(TranslationServer.get_locale() == "en", "Clicking the pause language control switches the session to English"):
		return
	await click(pause_settings.get_node("%Back"))
	await capture("pause_en")
	await click(pause_content.get_node("Menu"))
	var confirm := level.get_node("HUD/Layout/Pause/Confirm")
	if not require(paused and confirm.is_visible_in_tree(), "Leaving shows confirmation over the paused wave"):
		return
	await capture("confirm_en", "u03")
	await click(confirm.get_node("Panel/Content/Cancel"))
	await click(level.get_node("HUD/Layout/Pause/Center/Panel/Content/Resume"))
	await capture("night_en")
	var target: EnemyController = level.spawn_enemy(preload("res://data/enemies/walker.tres"), Vector2(1450, 1240))
	if not require(target != null, "Results fixture spawns a target for the player's weapon"):
		return
	var shot: DamageEvent = level.weapon.damage_snapshot(level.weapon.ability.levels[0])
	shot.damage = 1.0e6
	target.health.receive(shot)
	var hq := level.get_node("Map/Objects/Hq") as BuildingSlot
	hq.health.receive(DamageEvent.new(1000000, HealthComponent.Team.ENEMY))
	await frames()
	await capture("defeat_en")
	if not require(level.result_panel.visible, "Defeat opens report"):
		return
	if not require("Pistol" in level.result_panel.get_node("%Sources").text and int(level.result_panel.get_node("%Kills").text) >= 1, "English defeat report shows the weapon that dealt the damage and its kill"):
		return
	await click(level.result_panel.get_node("%Restart"))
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
	var cards := level.get_node("HUD/Layout/LevelUp/Center/Panel/Content")
	level.experience.add_experience(level.experience.next_threshold())
	var remaining: int = level.experience.pending_levelups
	var rerolls: int = level.choices.rerolls_remaining
	await click(cards.get_node("Actions/Reroll"), true)
	if not require(paused and level.choices.rerolls_remaining == rerolls - 1 and level.experience.pending_levelups == remaining, "Touch reroll spends one charge while preserving pending levels"):
		return
	await click(cards.get_node("Actions/Skip"))
	if not require(paused and level.experience.pending_levelups == remaining - 1, "Skip moves to the next pending level"):
		return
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
	await click(level.result_panel.get_node("%Restart"))
	level = current_scene
	level.pause_controller.pause_on_focus_loss = false
	level.pause_controller.reset()
	await click(level.get_node("HUD/Layout/Header/Row/Pause"))
	await click(level.get_node("HUD/Layout/Pause/Center/Panel/Content/Menu"))
	await click(level.get_node("HUD/Layout/Pause/Confirm/Panel/Content/Leave"), true)
	if not require(current_scene.scene_file_path == "res://scenes/main.tscn" and not paused, "Confirmed exit returns to the main menu"):
		return
	DirAccess.remove_absolute(settings_path)
	print("W04 and U01–U04 real inputs and portrait session UI passed")
	quit(0)
