extends RefCounted


static func run(tree: SceneTree, check: Callable) -> void:
	var scene := load("res://scenes/core_level.tscn") as PackedScene
	var level := scene.instantiate()
	level.combat_enabled = false
	tree.root.add_child(level)
	level.pause_controller.pause_on_focus_loss = false
	level._layout_hud(tree.root.get_visible_rect(), Vector2(96, 96))
	await _settle(tree)
	var hints := level.get_node_or_null("HUD/Layout/TutorialHints") as PanelContainer
	check.call(hints != null, "Tutorial is attached to the first playable map")
	if hints == null:
		level.queue_free()
		await _settle(tree)
		return
	var label := hints.get_node("Hint") as Label
	var move_key := "TUTORIAL_MOVE_TOUCH" if OS.has_feature("mobile") else "TUTORIAL_MOVE_DESKTOP"
	check.call(hints.visible and label.text == move_key, "First preparation opens with a movement hint")
	var previous_locale := TranslationServer.get_locale()
	for key: String in [move_key, "TUTORIAL_BUILD_APPROACH", "TUTORIAL_BUILD_TARGET", "TUTORIAL_BUILD_LOCKED",
			"TUTORIAL_APPROACH_HQ", "TUTORIAL_APPROACH_FARM", "TUTORIAL_APPROACH_TURRET", "TUTORIAL_BUILD_HQ",
			"TUTORIAL_BUILD", "TUTORIAL_BATTLE", "TUTORIAL_XP", "TUTORIAL_LEVEL_UP"]:
		TranslationServer.set_locale("ru")
		var russian := label.tr(key)
		TranslationServer.set_locale("en")
		var english := label.tr(key)
		check.call(russian != key and english != key and russian != english, "Tutorial hint translates to Russian and English: " + key)
	TranslationServer.set_locale(previous_locale)
	var hint_point := hints.get_global_rect().get_center()
	var touch := InputEventScreenTouch.new()
	touch.index = 2
	touch.position = hint_point
	touch.pressed = true
	tree.root.push_input(touch, true)
	check.call(level.joystick.active_pointer == 2, "A touch directly on the hint still reaches the world joystick")
	var release := InputEventScreenTouch.new()
	release.index = touch.index
	release.position = hint_point
	tree.root.push_input(release, true)

	level._request_pause()
	check.call(tree.paused and not hints.visible, "Pause immediately hides the tutorial overlay")
	level.pause_controller.resume_manual()
	await _settle(tree)
	check.call(hints.visible and label.text == move_key, "Resuming preserves the current hint")
	Input.action_press("move_left")
	for index: int in 24:
		await tree.physics_frame
	Input.action_release("move_left")
	await _settle(tree)
	check.call(hints.visible and label.text == "TUTORIAL_BUILD_APPROACH", "Actual movement reveals the building hint")

	var farm := level.get_node("Map/Objects/Farm") as BuildingSlot
	level.player.global_position = farm.global_position
	await _settle(tree)
	check.call(level.construction_ui.selected == farm and label.text == "TUTORIAL_BUILD", "Entering the empty farm zone shows the purchase hint above the construction panel")
	level.construction_ui.action.pressed.emit()
	await _settle(tree)
	check.call(farm.is_built() and label.text == "TUTORIAL_BATTLE", "An actual purchase advances the tutorial to Battle")
	level.start_button.pressed.emit()
	check.call(level.session.phase == SessionController.Phase.NIGHT and not hints.visible, "Battle starts normally and dismisses preparation hints")

	var point: Vector2 = level.player.global_position + Vector2(500, 0)
	var health_drop: Pickup = level.loot.spawn(Pickup.Kind.HEALTH, 1, point)
	await _settle(tree)
	check.call(not hints.visible, "Health pickups do not trigger the XP hint")
	health_drop.queue_free()
	var experience: ExperienceProgress = level.experience
	var amount: float = experience.next_threshold() + experience.data.thresholds[1]
	var xp_drop: Pickup = level.loot.spawn(Pickup.Kind.EXPERIENCE, amount, point)
	await _settle(tree)
	check.call(hints.visible and label.text == "TUTORIAL_XP", "A real XP pickup triggers the XP hint")
	xp_drop.global_position = level.player.global_position
	await _settle(tree)
	var level_hint := level.get_node("HUD/Layout/LevelUp/Center/Panel/Content/TutorialHint") as Label
	check.call(experience.pending_levelups >= 2 and level_hint.is_visible_in_tree() and not hints.visible, "The first real Level Up shows its hint inside the modal")
	level.get_node("HUD/Layout/LevelUp/Center/Panel/Content/Card0").pressed.emit()
	check.call(experience.pending_levelups > 0 and tree.paused and not level_hint.visible, "Choosing a card dismisses the hint before the next pending choice")
	level.get_node("HUD/Layout/LevelUp/Center/Panel/Content/Actions/Skip").pressed.emit()
	await _settle(tree)
	check.call(not tree.paused and not hints.visible, "The pickup lesson disappears after XP is collected")
	level.session.defeat()
	check.call(not hints.visible and not level_hint.is_visible_in_tree(), "Defeat hides the tutorial")
	level.queue_free()
	await _settle(tree)

	var retry := scene.instantiate()
	tree.root.add_child(retry)
	retry.pause_controller.pause_on_focus_loss = false
	await _settle(tree)
	var retry_hint := retry.get_node("HUD/Layout/TutorialHints") as PanelContainer
	check.call(retry_hint.visible and retry_hint.get_node("Hint").text == move_key, "A new run shows first-map movement training again")
	retry.queue_free()
	await _settle(tree)


static func _settle(tree: SceneTree) -> void:
	await tree.process_frame
	await tree.physics_frame
	await tree.process_frame
