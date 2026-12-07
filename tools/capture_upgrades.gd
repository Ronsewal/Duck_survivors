extends SceneTree
## U02 portrait acceptance using the generated construction and upgrade controls.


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
	var path := "res://.tools/u02_%dx%d_%s.png" % [root.size.x, root.size.y, suffix]
	if not require(root.get_texture().get_image().save_png(path) == OK, "Cannot save upgrade screenshot"):
		return
	print("Screenshot: ", path)


func upgrade_row(ui: ConstructionPanel, name_key: StringName) -> Control:
	var name := String(TranslationServer.translate(name_key))
	var rows := ui.get_node("Panel/Content/Scroll/Body/Upgrades")
	for row: Control in rows.get_children():
		if has_text(row, name + " |"):
			return row
	return null


func has_text(control: Control, fragment: String) -> bool:
	for label: Label in control.find_children("*", "Label", true, false):
		if fragment in label.text:
			return true
	return false


func upgrade_button(ui: ConstructionPanel, name_key: StringName, caption: String) -> Button:
	var row := upgrade_row(ui, name_key)
	if not require(row != null, "Generated upgrade row must exist for %s" % name_key):
		return null
	for button: Button in row.find_children("*", "Button", true, false):
		if button.text == caption:
			return button
	require(false, "Upgrade %s must offer %s" % [name_key, caption])
	return null


func show_control(ui: ConstructionPanel, control: Control) -> void:
	var scroll := ui.get_node("Panel/Content/Scroll") as ScrollContainer
	scroll.ensure_control_visible(control)
	await frames(2)


func clickable(ui: ConstructionPanel, button: Button) -> bool:
	var scroll := ui.get_node("Panel/Content/Scroll") as ScrollContainer
	return button != null and not button.disabled and scroll.get_global_rect().grow(1.0).encloses(button.get_global_rect())


func approach(level: Node, slot: BuildingSlot) -> void:
	level.player.position = slot.position + Vector2(0, 100)
	level.player.camera.reset_smoothing()
	level.player.camera.force_update_scroll()
	await frames(8)


func check_armory_text(ui: ConstructionPanel, starting_hp: float, training: UpgradeNodeData) -> bool:
	var training_row := upgrade_row(ui, &"UPGRADE_TRAINING")
	var heavy_row := upgrade_row(ui, &"UPGRADE_HEAVY")
	if not require(training_row != null and heavy_row != null, "Armory must show training and its specialization branch"):
		return false
	var hp_change := "%d → %d" % [starting_hp, starting_hp + training.stat_changes[&"max_health"]]
	var perk: PerkAssignment = training.perk_assignments[0]
	var perk_name := String(ui.tr(perk.perk.display_name))
	var current_perk := ui.tr("BUILD_VALUE_PERK") % [perk_name, ui.tr("BUILD_VALUE_STAT_DAMAGE"), "+1", ui.tr("PERK_TARGET_1")]
	var preview_perk := ui.tr("BUILD_VALUE_PERK") % [perk_name, ui.tr("BUILD_VALUE_STAT_DAMAGE"), "+2", ui.tr("PERK_TARGET_1")]
	if not require(current_perk in ui.values.text and has_text(training_row, preview_perk) and has_text(training_row, ui.tr("BUILD_VALUE_HEALTH") % hp_change), "Current perk value and upgrade HP and perk previews must be localized"):
		return false
	var prerequisite := ui.tr("UPGRADE_AFTER") % ui.tr("UPGRADE_TRAINING")
	var excludes := ui.tr("UPGRADE_EXCLUDES") % ui.tr("UPGRADE_LIGHT")
	var heavy_buy := upgrade_button(ui, &"UPGRADE_HEAVY", ui.tr("UPGRADE_BUY"))
	return require(heavy_buy != null and heavy_buy.disabled and has_text(heavy_row, prerequisite) and has_text(heavy_row, excludes), "Locked specialization must show its prerequisite and mutually exclusive branch")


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
	var armory := level.get_node_or_null("Map/Objects/Armory") as BuildingSlot
	var farm := level.get_node_or_null("Map/Objects/Farm") as BuildingSlot
	if not require(armory != null and farm != null, "Demo map must contain the armory and farm"):
		return
	await approach(level, armory)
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
	var training := armory.building.upgrades.get_node_data(&"armory_training_1")
	var heavy := armory.building.upgrades.get_node_data(&"armory_heavy")
	var production := farm.building.upgrades.get_node_data(&"farm_output")
	if not require(training != null and heavy != null and production != null and production.max_purchases >= 2, "Demo upgrades must provide a prerequisite, a specialization and a repeatable farm improvement"):
		return
	var scroll := ui.get_node("Panel/Content/Scroll") as ScrollContainer
	for locale: String in ["ru", "en"]:
		TranslationServer.set_locale(locale)
		scroll.scroll_vertical = 0
		await frames()
		if not require(root.get_visible_rect().encloses(ui.panel.get_global_rect()), "Upgrade panel must fit the portrait viewport in %s" % locale):
			return
		if not check_armory_text(ui, armory.building.max_health, training):
			return
		await capture("available_" + locale)
		await show_control(ui, upgrade_row(ui, &"UPGRADE_HEAVY"))
		if not require(scroll.scroll_vertical > 0, "The specialization must be reachable by scrolling in %s" % locale):
			return
		await capture("conditions_" + locale)
	if not require(level.player.input_enabled and level.joystick.enabled, "Upgrades must preserve world movement"):
		return
	var buy := upgrade_button(ui, &"UPGRADE_TRAINING", ui.tr("UPGRADE_BUY"))
	if buy == null:
		return
	await show_control(ui, buy)
	if not require(clickable(ui, buy), "Training must be affordable and visible after scrolling"):
		return
	var stale_action: Callable = buy.get_signal_connection_list(&"pressed")[0]["callable"]
	var balance_before: int = service.wallet.balance
	await click(buy.get_global_rect().get_center())
	await frames()
	if not require(armory.health.state.purchased_upgrades.count(training.id) == 1 and service.wallet.balance == balance_before - training.cost, "Actual upgrade button must purchase exactly once"):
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
	var specialize := upgrade_button(ui, &"UPGRADE_HEAVY", ui.tr("UPGRADE_BUY"))
	if specialize == null:
		return
	await show_control(ui, specialize)
	if not require(clickable(ui, specialize), "Buying training must unlock its specialization"):
		return
	await click(specialize.get_global_rect().get_center())
	await frames()
	var alternative := upgrade_button(ui, &"UPGRADE_LIGHT", ui.tr("UPGRADE_BUY"))
	if not require(alternative != null and alternative.disabled and has_text(upgrade_row(ui, &"UPGRADE_LIGHT"), ui.tr("UPGRADE_EXCLUSIVE")), "Buying heavy specialization must disable its exclusive sibling"):
		return
	if not require(ui.action.text == ui.tr("BUILD_SELL") % (armory.building.construction_cost + training.cost + heavy.cost), "Sale must show construction and both upgrade payments"):
		return
	var reset := upgrade_button(ui, &"UPGRADE_TRAINING", ui.tr("UPGRADE_REFUND") % (training.cost + heavy.cost))
	if reset == null:
		return
	await show_control(ui, reset)
	if not require(clickable(ui, reset), "Purchased training must offer its exact cascade refund"):
		return
	await click(reset.get_global_rect().get_center())
	await frames()
	if not require(armory.health.state.purchased_upgrades.is_empty() and service.wallet.balance == balance_before, "Actual reset must remove both purchases and return their exact prices"):
		return
	TranslationServer.set_locale("ru")
	await capture("reset_ru")
	if not await check_repeatable_upgrade(level, farm, production):
		return
	level.queue_free()
	await frames()
	print("U02 upgrade portraits, real GUI purchases and refunds, stale bindings and repeat-tap protection passed")
	quit(0)


func check_repeatable_upgrade(level: Node, farm: BuildingSlot, production: UpgradeNodeData) -> bool:
	var ui: ConstructionPanel = level.construction_ui
	var service: ConstructionService = level.construction
	await approach(level, farm)
	if not require(ui.selected == farm and ui.is_open(), "Farm must open automatically when its zone is entered"):
		return false
	await click(ui.action.get_global_rect().get_center())
	await frames()
	if not require(farm.is_built(), "The farm construction button must build the farm"):
		return false
	var base_output := farm.building.production_per_night
	var added_output := int(production.stat_changes[&"production_per_night"])
	var balance_before := service.wallet.balance
	var buy := upgrade_button(ui, &"UPGRADE_OUTPUT", ui.tr("UPGRADE_BUY"))
	if buy == null:
		return false
	await show_control(ui, buy)
	if not require(clickable(ui, buy), "Repeatable production upgrade must be visible"):
		return false
	var old_button_id := buy.get_instance_id()
	await click(buy.get_global_rect().get_center())
	var rebuilt_buy := upgrade_button(ui, &"UPGRADE_OUTPUT", ui.tr("UPGRADE_BUY"))
	if not require(rebuilt_buy != null and rebuilt_buy.get_instance_id() != old_button_id, "First purchase must rebuild the production upgrade button"):
		return false
	await show_control(ui, rebuilt_buy)
	if not require(clickable(ui, rebuilt_buy), "The fresh button must remain usable for a later repeat purchase"):
		return false
	await click(rebuilt_buy.get_global_rect().get_center())
	if not require(farm.health.state.purchased_upgrades.count(production.id) == 1 and service.wallet.balance == balance_before - production.cost and level.joystick.active_pointer == -1, "Rapid taps on freshly bound controls must charge once without activating the world joystick"):
		return false
	var current_output := ui.tr("BUILD_VALUE_PRODUCTION") % str(base_output + added_output)
	var next_output := ui.tr("BUILD_VALUE_PRODUCTION") % ("%d → %d" % [base_output + added_output, base_output + 2 * added_output])
	if not require(current_output in ui.values.text and has_text(upgrade_row(ui, &"UPGRADE_OUTPUT"), next_output), "After one purchase, production must show its new value and preview the next rank"):
		return false
	await capture("farm_once_ru")
	await create_timer(0.45).timeout
	await click(rebuilt_buy.get_global_rect().get_center())
	return require(farm.health.state.purchased_upgrades.count(production.id) == 2 and service.wallet.balance == balance_before - 2 * production.cost, "A deliberate later tap must purchase the second rank at its actual cost")
