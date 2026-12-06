extends SceneTree
## B03 portrait acceptance using the actual generated upgrade buttons.


func _initialize() -> void:
	_run.call_deferred()
	_watchdog.call_deferred()


func _watchdog() -> void:
	await create_timer(40).timeout
	push_error("Upgrade capture timed out")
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


func capture(suffix: String) -> void:
	await frames()
	await RenderingServer.frame_post_draw
	var path := "res://.tools/b03_%dx%d_%s.png" % [root.size.x, root.size.y, suffix]
	if not require(root.get_texture().get_image().save_png(path) == OK, "Cannot save upgrade screenshot"):
		return
	print("Screenshot: ", path)


func first_button(ui: ConstructionPanel, reset: bool = false) -> Button:
	var row: Node = ui.get_node("Panel/Content/Upgrades").get_child(0).get_child(0)
	var buttons: HBoxContainer = row.get_child(row.get_child_count() - 1) as HBoxContainer
	return buttons.get_child(1 if reset else 0) as Button


func _run() -> void:
	LocaleSettings.initialize(self)
	var level := (load("res://scenes/test_level.tscn") as PackedScene).instantiate()
	root.add_child(level)
	current_scene = level
	level.pause_controller.pause_on_focus_loss = false
	level.pause_controller.reset()
	level.player.set_physics_process(false)
	level.player.camera.position_smoothing_enabled = false
	var service: ConstructionService = level.construction
	var ui: ConstructionPanel = level.construction_ui
	service.wallet.exchange(500)
	var armory: BuildingSlot
	for slot: BuildingSlot in service.slots:
		if slot.building != null and slot.building.id == &"armory":
			armory = slot
			break
	if not require(armory != null, "Demo map must contain the armory"):
		return
	level.player.position = armory.position + Vector2(0, 100)
	level.player.camera.reset_smoothing()
	level.player.camera.force_update_scroll()
	await frames(8)
	if service.phase != ConstructionService.Phase.DAY:
		var toggle := ui.get_node("Status/Content/Row/PhaseToggle") as Button
		await click(toggle.get_global_rect().get_center())
	await frames()
	if not require(service.phase == ConstructionService.Phase.DAY and ui.selected == armory, "Armory must open in preparation"):
		return
	if not armory.is_built():
		await click(ui.action.get_global_rect().get_center())
	await frames()
	if not require(armory.is_built() and armory.building.upgrades != null and not armory.building.upgrades.nodes.is_empty(), "Armory must have the real demo upgrade tree"):
		return
	TranslationServer.set_locale("ru")
	await capture("available_ru")
	TranslationServer.set_locale("en")
	await capture("available_en")
	var panel_rect: Rect2 = ui.panel.get_global_rect()
	if not require(root.get_visible_rect().encloses(panel_rect), "Upgrade panel must fit the portrait viewport"):
		return
	if not require(level.player.input_enabled and level.joystick.enabled, "Upgrades must preserve world movement"):
		return
	var buy: Button = first_button(ui)
	if not require(not buy.disabled and buy.get_global_rect().intersects(panel_rect), "First demo upgrade must be affordable and visible"):
		return
	var stale_action: Callable = buy.get_signal_connection_list(&"pressed")[0]["callable"]
	var first_node: UpgradeNodeData = armory.building.upgrades.nodes[0]
	var balance_before: int = service.wallet.balance
	await click(buy.get_global_rect().get_center())
	await frames()
	if not require(armory.health.state.purchased_upgrades.count(first_node.id) == 1 and service.wallet.balance == balance_before - first_node.cost, "Actual upgrade button must purchase exactly once"):
		return
	await capture("purchased_en")
	var purchased_revision: int = armory.transaction_revision
	var purchased_balance: int = service.wallet.balance
	stale_action.call()
	await frames()
	if not require(armory.transaction_revision == purchased_revision and service.wallet.balance == purchased_balance, "Stale button binding must not mutate or charge"):
		return
	if not require(ui.reason.text == ui.tr("BUILD_STALE"), "Stale button must report the revision error"):
		return
	var reset: Button = first_button(ui, true)
	if not require(not reset.disabled, "Purchased first node must offer reset"):
		return
	await click(reset.get_global_rect().get_center())
	await frames()
	if not require(armory.health.state.purchased_upgrades.count(first_node.id) == 0, "Actual reset button must remove the purchase"):
		return
	TranslationServer.set_locale("ru")
	await capture("reset_ru")
	level.queue_free()
	await frames()
	print("B03 upgrade portraits, real GUI purchase/reset, and stale bindings passed")
	quit(0)
