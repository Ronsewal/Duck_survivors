extends SceneTree
## B06: select a researched evolution through the actual portrait Level Up UI.


func _initialize() -> void:
	_run.call_deferred()
	_watchdog.call_deferred()


func _watchdog() -> void:
	await create_timer(40).timeout
	push_error("Evolution capture timed out")
	quit(1)


func require(condition: bool, message: String) -> bool:
	if not condition:
		push_error(message)
		quit(1)
	return condition


func frames(count: int = 3) -> void:
	for frame: int in count:
		await process_frame


func capture(suffix: String) -> void:
	await frames()
	await RenderingServer.frame_post_draw
	var path := "res://.tools/b06_%dx%d_%s.png" % [root.size.x, root.size.y, suffix]
	if require(root.get_texture().get_image().save_png(path) == OK, "Cannot save evolution portrait"):
		print("Screenshot: ", path)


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
	root.add_child(level)
	current_scene = level
	level.pause_controller.pause_on_focus_loss = false
	level.pause_controller.reset()
	level.player.set_physics_process(false)
	var armory: BuildingSlot
	for slot: BuildingSlot in level.construction.slots:
		if slot.building.id == &"armory":
			armory = slot
	armory._construct(0)
	armory._purchase_upgrade(&"armory_training_1", 0)
	var source_id: StringName = level.loadout.starting_id
	var source: AbilityData = level.loadout.find(source_id)
	for index: int in source.level_cap() - 1:
		level.loadout.grant(source_id)
	level.experience.add_experience(level.experience.next_threshold())
	var selected: int = -1
	for index: int in level.choices.offers.size():
		if level.choices.offers[index].id == &"TwinPistol":
			selected = index
	if not require(selected >= 0 and paused, "Research evolution must be offered in a paused Level Up"):
		return
	for locale: String in ["ru", "en"]:
		TranslationServer.set_locale(locale)
		level._update_level_up()
		await capture("offer_" + locale)
	var card: Button = level.get_node("HUD/Layout/LevelUp/Center/Panel/Content/Card%d" % selected)
	await click(card.get_global_rect().get_center())
	if not require(not paused and level.loadout.starting_id == &"TwinPistol" and not level.weapons.has(source_id), "Actual card click must replace the starting weapon and resume"):
		return
	armory._sell()
	if not require(level.loadout.levels.has(&"TwinPistol") and not level.research.allows(level.loadout.find(&"TwinPistol")), "Selling armory must retain evolution and remove research"):
		return
	for locale: String in ["ru", "en"]:
		TranslationServer.set_locale(locale)
		var button: Button = level.get_node("HUD/Layout/Slots").buttons[0]
		var motion := InputEventMouseMotion.new()
		motion.position = button.get_global_rect().get_center()
		motion.global_position = motion.position
		root.push_input(motion, true)
		await create_timer(0.8).timeout
		await capture("retained_" + locale)
	level.queue_free()
	await frames()
	print("B06 portrait acceptance: real card click, same starting slot, retained after sale")
	quit(0)
