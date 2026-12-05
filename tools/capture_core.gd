extends SceneTree
## Rendered integration smoke: real GUI routing, menu transitions and screenshots.


func _initialize() -> void:
	_run.call_deferred()
	_watchdog.call_deferred()


func _watchdog() -> void:
	await create_timer(25.0).timeout
	push_error("Rendered smoke timed out")
	quit(1)


func trace(message: String) -> void:
	var file := FileAccess.open("res://.tools/capture_trace.txt", FileAccess.READ_WRITE)
	if file == null:
		file = FileAccess.open("res://.tools/capture_trace.txt", FileAccess.WRITE)
	file.seek_end()
	file.store_line(message)
	file.close()
	print(message)


func frames(count: int = 3) -> void:
	for frame: int in count:
		await process_frame


func screenshot(suffix: String) -> void:
	await RenderingServer.frame_post_draw
	var path := "res://.tools/outpost_%dx%d_%s.png" % [root.size.x, root.size.y, suffix]
	var result: Error = root.get_texture().get_image().save_png(path)
	if result != OK:
		push_error("Cannot save screenshot")
	print("Screenshot: ", path)


func mouse_button(position: Vector2, pressed: bool) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = position
	motion.global_position = position
	root.push_input(motion, true)
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	event.position = position
	event.global_position = position
	root.push_input(event, true)


func _run() -> void:
	var menu := (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(menu)
	current_scene = menu
	await frames()
	await screenshot("menu")
	trace("Menu saved, launching level")
	menu.get_node("Margin/Content/Play").pressed.emit()
	await frames(8)
	trace("Level transition finished")
	var level := current_scene
	if level == null or level.name != "TestLevel":
		push_error("Play button did not open test level")
		quit(1)
		return
	level.pause_controller.pause_on_focus_loss = false
	level.pause_controller.reset()
	var stick := level.get_node("HUD/Layout/Joystick") as FloatingJoystick
	var footer := level.get_node("HUD/Layout/Footer/Content/Help") as Control
	var button := level.get_node("HUD/Layout/Header/Row/Restart") as Button
	mouse_button(button.get_global_rect().get_center(), true)
	trace("HUD press injected")
	await frames()
	if stick.active_pointer != -1:
		push_error("HUD button started world joystick")
		quit(1)
		return
	mouse_button(footer.get_global_rect().get_center(), false)
	trace("HUD release injected")
	mouse_button(footer.get_global_rect().get_center(), true)
	await frames()
	if stick.active_pointer != -1:
		push_error("HUD footer started world joystick")
		quit(1)
		return
	mouse_button(footer.get_global_rect().get_center(), false)
	await screenshot("ru")
	trace("Russian scene saved")
	TranslationServer.set_locale("en")
	for frame: int in 12:
		await physics_frame
	await screenshot("en")
	TranslationServer.set_locale("ru")
	var point := root.get_visible_rect().size * Vector2(0.3, 0.65)
	mouse_button(point, true)
	var motion := InputEventMouseMotion.new()
	motion.position = point + Vector2(80, 0)
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	root.push_input(motion, true)
	await frames(8)
	if stick.active_pointer != -2 or stick.direction.x <= 0:
		push_error("World mouse drag did not activate analog joystick")
		quit(1)
		return
	await screenshot("joystick")
	mouse_button(button.get_global_rect().get_center(), false)
	if stick.active_pointer != -1:
		push_error("Release over HUD did not reset joystick")
		quit(1)
		return
	level.get_node("HUD/Layout/Footer/Content/Debug/Tools/XP").pressed.emit()
	for frame: int in 10:
		await physics_frame
	if level.experience.total_collected_xp != 10 or level.experience.pending_levelups != 1:
		push_error("XP pickup did not update progression and pending levels")
		quit(1)
		return
	await screenshot("xp")
	await screenshot("level_up")
	TranslationServer.set_locale("en")
	await frames()
	await screenshot("level_up_en")
	TranslationServer.set_locale("ru")
	var card := level.get_node("HUD/Layout/LevelUp/Center/Panel/Content/Card0") as Button
	mouse_button(card.get_global_rect().get_center(), true)
	mouse_button(card.get_global_rect().get_center(), false)
	await frames()
	if paused or level.experience.pending_levelups != 0:
		push_error("Real GUI selection did not resolve Level Up and resume")
		quit(1)
		return
	level.get_node("HUD/Layout/Header/Row/Pause").pressed.emit()
	await frames()
	await screenshot("pause")
	var resume := level.get_node("HUD/Layout/Pause/Center/Panel/Content/Resume") as Button
	mouse_button(resume.get_global_rect().get_center(), true)
	mouse_button(resume.get_global_rect().get_center(), false)
	await frames()
	if paused:
		push_error("Real GUI resume did not release manual pause")
		quit(1)
		return
	level.get_node("HUD/Layout/Footer/Content/Debug/Abilities/blade_orbit").button_pressed = true
	level.get_node("HUD/Layout/Footer/Content/Debug/Abilities/fireball").button_pressed = true
	for index: int in 4:
		level.get_node("HUD/Layout/Footer/Content/Debug/Enemies/Spawn%d" % index).pressed.emit()
	level.get_node("HUD/Layout/Footer/Content/Debug/Tools/Geometry").button_pressed = true
	for frame: int in 150:
		await physics_frame
	if level.weapon.shot_count == 0 or level.spawn_count < 4:
		push_error("Sandbox did not spawn enemies and fire")
		quit(1)
		return
	await screenshot("combat")
	level.get_node("HUD/Layout/Footer/Content/Debug/Tools/Ghost").pressed.emit()
	var shots_before: int = level.weapon.shot_count
	var fireballs_before: int = level.weapons[&"fireball"].shot_count
	for frame: int in 40:
		await physics_frame
	if level.player.life_state != PlayerController.LifeState.GHOST or level.weapon.shot_count != shots_before or level.weapons[&"fireball"].shot_count != fireballs_before:
		push_error("Ghost did not suppress new shots")
		quit(1)
		return
	await screenshot("ghost")
	var hq := level.get_node("Map/Objects/Hq") as BuildingSlot
	level.get_node("HUD/Layout/Footer/Content/Debug/Tools/GodMode").button_pressed = false
	hq.health.invulnerability_remaining = 0
	hq.health.receive(DamageEvent.new(10000, HealthComponent.Team.ENEMY))
	await frames()
	if not level.defeated:
		push_error("HQ destruction did not end the sandbox")
		quit(1)
		return
	await screenshot("defeat")
	level.get_node("HUD/Layout/Header/Row/Menu").pressed.emit()
	await frames()
	if current_scene == null or current_scene.name != "Main":
		push_error("Menu button did not return to main")
		quit(1)
		return
	print("Rendered smoke passed: menu, HUD isolation, mouse drag, RU/EN, combat, Ghost and defeat")
	quit(0)
