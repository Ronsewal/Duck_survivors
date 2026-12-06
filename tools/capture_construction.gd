extends SceneTree
## Real mouse/touch routing and visual acceptance of B01 at portrait sizes.


func _initialize() -> void:
	_run.call_deferred()
	_watchdog.call_deferred()


func _watchdog() -> void:
	await create_timer(40).timeout
	push_error("Construction capture timed out")
	quit(1)


func frames(count: int = 3) -> void:
	for frame: int in count:
		await process_frame


func click(point: Vector2) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = point
	motion.global_position = point
	root.push_input(motion, true)
	for pressed: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.position = point
		event.global_position = point
		root.push_input(event, true)
		await process_frame


func capture(suffix: String) -> void:
	await frames()
	await RenderingServer.frame_post_draw
	var path := "res://.tools/b01_%dx%d_%s.png" % [root.size.x, root.size.y, suffix]
	if root.get_texture().get_image().save_png(path) != OK:
		push_error("Cannot save construction screenshot")
	print("Screenshot: ", path)


func require(condition: bool, message: String) -> bool:
	if not condition:
		push_error(message)
		quit(1)
	return condition


func _run() -> void:
	LocaleSettings.initialize(self)
	var level := (load("res://scenes/test_level.tscn") as PackedScene).instantiate()
	root.add_child(level)
	current_scene = level
	level.pause_controller.pause_on_focus_loss = false
	level.pause_controller.reset()
	level.player.set_physics_process(false)
	level.player.camera.position_smoothing_enabled = false
	var farm := level.get_node("Map/Objects/Farm") as BuildingSlot
	level.player.position = farm.position + Vector2(0, 100)
	level.player.camera.reset_smoothing()
	level.player.camera.force_update_scroll()
	await frames(8)
	var ui: ConstructionPanel = level.construction_ui
	var phase_toggle := ui.get_node("Status/Content/Row/PhaseToggle") as Button
	await capture("initial")
	await click(phase_toggle.get_global_rect().get_center())
	if not require(level.construction.phase == ConstructionService.Phase.DAY and not level.weapon.enabled, "Prepare base must disable new combat activations"):
		return
	await capture("preparation")
	var point: Vector2 = level.map.get_canvas_transform() * farm.global_position
	# Touch follows the same GUI-first path as mouse input.
	for pressed: bool in [true, false]:
		var event := InputEventScreenTouch.new()
		event.index = 0
		event.pressed = pressed
		event.position = point
		root.push_input(event, true)
		await process_frame
	if not require(ui.is_open() and level.joystick.active_pointer == -1 and not level.player.input_enabled, "Touching the slot must open construction without activating the joystick"):
		return
	await capture("buy_ru")
	TranslationServer.set_locale("en")
	await capture("buy_en")
	TranslationServer.set_locale("ru")
	await frames()
	var action_point: Vector2 = ui.action.get_global_rect().get_center()
	await click(action_point)
	await click(action_point)
	if not require(farm.is_built() and level.construction.wallet.balance == 120, "GUI build must debit once despite rapid duplicate taps"):
		return
	await capture("built")
	await create_timer(0.65).timeout
	await click(action_point)
	if not require(not farm.is_built() and level.construction.wallet.balance == 200, "GUI sale must refund exactly the purchase price"):
		return
	await capture("sold")
	level.construction.wallet.exchange(-200)
	await frames()
	if not require(ui.action.disabled, "Insufficient coins must disable the build button"):
		return
	await capture("no_coins")
	# Closing via outside press must not pass that press on to the joystick.
	await click(Vector2(300, 700))
	if not require(not ui.is_open() and level.joystick.active_pointer == -1 and level.player.input_enabled, "Outside dismissal must consume its pointer gesture"):
		return
	level.construction.wallet.exchange(200)
	farm.unlock_wave = 3
	await click(point)
	if not require(ui.is_open() and ui.action.disabled, "Locked slot must explain its wave requirement"):
		return
	await capture("locked")
	ui.close()
	await click(phase_toggle.get_global_rect().get_center())
	if not require(level.construction.phase == ConstructionService.Phase.NIGHT and level.weapon.enabled, "Combat sandbox switch must close preparation and restore abilities"):
		return
	level.queue_free()
	await frames()
	print("B01 rendered construction and real input checks passed")
	quit(0)
