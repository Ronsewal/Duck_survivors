extends SceneTree
## B05 real debug transition and RU/EN income forecast portrait verification.


func _initialize() -> void:
	_run.call_deferred()
	_watchdog.call_deferred()


func _watchdog() -> void:
	await create_timer(40).timeout
	push_error("Economy capture timed out")
	quit(1)


func frames(count: int = 3) -> void:
	for frame: int in count:
		await process_frame


func require(condition: bool, message: String) -> bool:
	if not condition:
		push_error(message)
		quit(1)
	return condition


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


func _run() -> void:
	LocaleSettings.initialize(self)
	var level := (load("res://scenes/test_level.tscn") as PackedScene).instantiate()
	level.combat_enabled = false
	level.progression_ui_enabled = false
	var farm := level.get_node("Map/Objects/Farm") as BuildingSlot
	farm.initial_state = BuildingSlot.InitialState.BUILT
	root.add_child(level)
	current_scene = level
	level.pause_controller.pause_on_focus_loss = false
	level.pause_controller.reset()
	level.player.set_physics_process(false)
	level.player.position = farm.position + Vector2(0, 100)
	level.player.camera.position_smoothing_enabled = false
	level.player.camera.reset_smoothing()
	level.player.camera.force_update_scroll()
	var service: ConstructionService = level.construction
	var hq := level.get_node("Map/Objects/Hq") as BuildingSlot
	var before: int = service.wallet.balance
	farm.health.receive(DamageEvent.new(10000, HealthComponent.Team.ENEMY))
	await frames(8)
	var toggle := level.get_node("HUD/Layout/Construction/Status/Content/Row/PhaseToggle") as Button
	await click(toggle.get_global_rect().get_center())
	if not require(service.phase == ConstructionService.Phase.DAY and service.wallet.balance == before + hq.effective_building.production_per_night and farm.is_built(), "Real preparation click must settle only HQ before repairing the ruined farm"):
		return
	for locale: String in ["ru", "en"]:
		TranslationServer.set_locale(locale)
		await frames(5)
		var forecast := level.get_node("HUD/Layout/Construction/Status/Content/Forecast") as Label
		if not require(forecast.text == tr("ECONOMY_FORECAST") % [service.economy.forecast(), service.economy.forecast_reward()], "Forecast must match current production and wave reward configuration"):
			return
		await RenderingServer.frame_post_draw
		var path := "res://.tools/b05_%dx%d_%s.png" % [root.size.x, root.size.y, locale]
		if not require(root.get_texture().get_image().save_png(path) == OK, "Cannot save economy screenshot"):
			return
		print("Screenshot: ", path)
	level.queue_free()
	await frames()
	print("B05 settlement, restoration and forecast portraits verified")
	quit(0)
