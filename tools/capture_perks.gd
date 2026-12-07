extends SceneTree
## B04 portrait acceptance using the actual pause button and source list.


func _initialize() -> void:
	_run.call_deferred()
	_watchdog.call_deferred()


func _watchdog() -> void:
	await create_timer(40).timeout
	push_error("Perk capture timed out")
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
	var path := "res://.tools/b04_%dx%d_%s.png" % [root.size.x, root.size.y, suffix]
	if not require(root.get_texture().get_image().save_png(path) == OK, "Cannot save perk screenshot"):
		return
	print("Screenshot: ", path)


func _run() -> void:
	LocaleSettings.initialize(self)
	var level := (load("res://scenes/test_level.tscn") as PackedScene).instantiate()
	level.combat_enabled = false
	level.progression_ui_enabled = false
	root.add_child(level)
	current_scene = level
	level.pause_controller.pause_on_focus_loss = false
	level.pause_controller.reset()
	level.player.set_physics_process(false)
	level.player.camera.position_smoothing_enabled = false
	var armory: BuildingSlot
	for slot: BuildingSlot in level.construction.slots:
		if slot.building != null and slot.building.id == &"armory":
			armory = slot
			break
	if not require(armory != null, "Demo map must contain the armory"):
		return
	if not armory.is_built():
		armory._construct(0)
	# Keep the authored global source active; add a runtime-only local fixture
	# to demonstrate the inactive, out-of-range entry without changing assets.
	armory.effective_building = armory.effective_building.duplicate() as BuildingData
	armory.effective_building.perk_assignments = armory.effective_building.perk_assignments.duplicate()
	var local := PerkAssignment.new()
	local.perk = (load("res://data/perks/damage_training.tres") as PerkData).duplicate() as PerkData
	local.perk.local_radius = 20
	local.value = 2
	armory.effective_building.perk_assignments.append(local)
	level.player.position = armory.position + Vector2(0, 100)
	level.player.camera.reset_smoothing()
	level.player.camera.force_update_scroll()
	await frames(8)
	level.perks.refresh()
	var active: bool = false
	var inactive: bool = false
	for source: Dictionary in level.perks.sources:
		active = active or (source.active and source.in_range)
		inactive = inactive or not source.active or not source.in_range
	if not require(active and inactive and not level.perks.source_text().is_empty(), "Pause capture needs active and inactive perk sources"):
		return
	var pause_button := level.get_node("HUD/Layout/Header/Row/Pause") as Button
	await click(pause_button.get_global_rect().get_center())
	if not require(paused and level.get_node("HUD/Layout/Pause").visible, "Actual Pause button must open the pause panel"):
		return
	var details := level.get_node("HUD/Layout/Pause/Center/Panel/Content/Details") as TabContainer
	var tabs := details.get_tab_bar()
	await click(tabs.get_global_transform_with_canvas() * tabs.get_tab_rect(2).get_center())
	if not require(details.current_tab == 2, "Clicking Perks must open its source list"):
		return
	for locale: String in ["ru", "en"]:
		TranslationServer.set_locale(locale)
		await capture("pause_" + locale)
	level.pause_controller.reset()
	level.queue_free()
	await frames()
	print("B04 pause portraits show active and inactive perk sources")
	quit(0)
