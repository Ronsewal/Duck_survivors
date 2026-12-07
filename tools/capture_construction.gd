extends SceneTree
## Real mouse/touch routing and visual acceptance of B01a at portrait sizes.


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
	var path := "res://.tools/construction_card_%dx%d_%s.png" % [root.size.x, root.size.y, suffix]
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
	level.player.global_position = farm.global_position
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
	if not require(ui.is_open() and ui.selected == farm and level.player.input_enabled and level.joystick.enabled, "Entering a day zone must open the panel without disabling movement"):
		return
	var compact_rect := ui.panel.get_global_rect()
	var viewport := root.get_visible_rect()
	if not require(viewport.encloses(compact_rect) and compact_rect.size.x < viewport.size.x and is_equal_approx(compact_rect.get_center().x, viewport.get_center().x), "The construction card must fit and be centered in the portrait viewport"):
		return
	# A world gesture outside the compact panel continues to move the player.
	var origin := Vector2(240, 650)
	var press := InputEventScreenTouch.new()
	press.index = 0
	press.position = origin
	press.pressed = true
	root.push_input(press, true)
	await frames()
	var drag := InputEventScreenDrag.new()
	drag.index = 0
	drag.position = origin + Vector2(70, 0)
	drag.relative = Vector2(70, 0)
	root.push_input(drag, true)
	await frames()
	if not require(ui.is_open() and level.joystick.active_pointer == 0 and level.joystick.direction.x > 0, "Outside gestures must reach movement without dismissing construction"):
		return
	var before: Vector2 = level.player.position
	level.player.set_physics_process(true)
	for step: int in 4:
		await physics_frame
	level.player.set_physics_process(false)
	if not require(level.player.position.x > before.x, "The active joystick must actually move the player while construction is open"):
		return
	press.pressed = false
	root.push_input(press, true)
	level.player.global_position = farm.global_position
	await frames()
	await capture("buy_ru")
	TranslationServer.set_locale("en")
	await capture("buy_en")
	TranslationServer.set_locale("ru")
	await frames()
	var starting_balance: int = level.construction.wallet.balance
	var construction_cost := farm.building.construction_cost
	var action_point: Vector2 = ui.action.get_global_rect().get_center()
	await click(action_point)
	await click(action_point)
	if not require(farm.is_built() and level.construction.wallet.balance == starting_balance - construction_cost and ui.selected == farm and level.joystick.active_pointer == -1, "GUI build must debit once despite rapid duplicate taps"):
		return
	await capture("built")
	var scroll := ui.get_node("Panel/Content/Scroll") as ScrollContainer
	if not require(ui.upgrade_list.visible and not ui.sell.visible and not scroll.visible, "The farm must start with a collapsed card and separate access to its multiple upgrades"):
		return
	await create_timer(0.45).timeout
	await click(ui.upgrade_list.get_global_rect().get_center())
	if not require(scroll.visible and ui.panel.size.y > compact_rect.size.y and not ui.sell.visible, "Upgrades must expand the card and keep the sale out of the upgrade list"):
		return
	await capture("upgrades")
	await click(ui.more.get_global_rect().get_center())
	if not require(ui.sell.visible and ui.sell.text == ui.tr("BUILD_SELL") % construction_cost, "Details must show the exact sale refund"):
		return
	await capture("details")
	await create_timer(0.65).timeout
	await click(ui.sell.get_global_rect().get_center())
	if not require(not farm.is_built() and level.construction.wallet.balance == starting_balance, "GUI sale must refund exactly the purchase price"):
		return
	await capture("sold")
	level.construction.wallet.exchange(-starting_balance)
	await frames()
	if not require(ui.action.disabled and ui.reason.text == ui.tr("BUILD_CARD_MISSING_COINS") % construction_cost, "Insufficient coins must disable building and display the exact shortfall"):
		return
	await capture("no_coins")
	level.construction.wallet.exchange(starting_balance)
	# Hysteresis retains selection until the shared closing margin is exceeded.
	var edge: float = farm.building.footprint.y * 0.5
	var distance: float = level.map.data.building_interaction_distance
	var margin: float = level.map.data.building_interaction_close_margin
	level.player.position = farm.position + Vector2(0, edge + distance + margin * 0.5)
	await frames()
	if not require(ui.selected == farm, "Closing margin must retain the selected slot"):
		return
	level.player.position = farm.position + Vector2(0, edge + distance + margin + 2)
	await frames()
	if not require(ui.selected != farm, "Leaving the closing margin must hide the slot panel"):
		return
	level.player.global_position = farm.global_position
	farm.unlock_wave = 3
	await frames(12)
	if not require(not farm.visible and ui.selected != farm and not farm.preview_selected, "Locked slots and their previews must remain hidden"):
		return
	await capture("locked")
	farm.unlock_wave = 1
	await frames(12)
	if not require(ui.selected == farm, "Unlocking inside a zone must restore construction automatically"):
		return
	level.pause_controller.set_reason(&"capture", true)
	await frames()
	if not require(not ui.is_open(), "Pausing must hide construction"):
		return
	level.pause_controller.set_reason(&"capture", false)
	await frames()
	if not require(ui.selected == farm, "Resuming inside a zone must reopen construction"):
		return
	var hq := level.get_node("Map/Objects/Hq") as BuildingSlot
	level.player.global_position = hq.global_position
	await frames()
	if not require(ui.selected == hq and ui.quick_upgrade.visible and not ui.upgrade_list.visible and not scroll.visible, "A single available headquarters upgrade must be actionable from the collapsed card"):
		return
	await capture("quick_upgrade")
	var wallet_before_upgrade: int = level.construction.wallet.balance
	var first_upgrade := hq.building.upgrades.nodes[0]
	var quick_point := ui.quick_upgrade.get_global_rect().get_center()
	await click(quick_point)
	await click(quick_point)
	if not require(hq.health.state.purchased_upgrades == [first_upgrade.id] and level.construction.wallet.balance == wallet_before_upgrade - first_upgrade.cost, "Rapid quick-upgrade taps must buy just the displayed upgrade"):
		return
	await click(phase_toggle.get_global_rect().get_center())
	if not require(level.construction.phase == ConstructionService.Phase.NIGHT and level.weapon.enabled, "Combat sandbox switch must close preparation and restore abilities"):
		return
	level.queue_free()
	await frames()
	print("B01a rendered construction and real input checks passed")
	quit(0)
