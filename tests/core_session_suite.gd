extends RefCounted
## Exercise the authored session through the real scheduler, payment and UI.


static func settle(tree: SceneTree) -> void:
	await tree.process_frame
	await tree.physics_frame
	await tree.process_frame


static func run(tree: SceneTree, check: Callable) -> void:
	var scene := load("res://scenes/core_level.tscn") as PackedScene
	var level := scene.instantiate()
	level.progression_ui_enabled = false
	tree.root.add_child(level)
	level.pause_controller.pause_on_focus_loss = false
	level.pause_controller.reset()
	level.player.set_physics_process(false)
	level.session.set_physics_process(false)
	level.scheduler.set_physics_process(false)
	await settle(tree)
	check.call(level.map.validate_layout().is_empty() and level.session.sequence.waves.size() == 10, "Core map validates with ten authored waves")
	check.call(level.session.phase == SessionController.Phase.DAY and level.start_button.visible and not level.weapon.enabled, "Core enters preparation with a visible start action and dormant weapons")
	var initial: int = level.construction.wallet.balance
	level.session._physics_process(99999)
	check.call(level.construction.wallet.balance == initial, "Authored day never generates coins")
	for name: String in ["Farm", "Turret", "Barricade", "Armory"]:
		var slot := level.get_node("Map/Objects/" + name) as BuildingSlot
		level.player.global_position = slot.global_position
		check.call(level.construction.build(slot, slot.transaction_revision).is_empty(), "Initial capital permits purchase: " + name)
	check.call(level.loadout.find(&"blade_orbit") != null and level.loadout.find(&"fireball") != null, "Core offers both additional attack mechanics through Level Up")
	var planned := 0
	for wave: WaveData in level.session.sequence.waves:
		check.call(wave.spawn_duration == 60 and not wave.events.is_empty(), "Authored wave has a full 60-second spawn schedule: %s" % wave.id)
		for event: SpawnEvent in wave.events:
			planned += event.planned_count()
	var spawned := 0
	for number: int in range(1, 11):
		level.start_button.pressed.emit()
		check.call(level.session.phase == SessionController.Phase.NIGHT and level.session.wave == number and not level.start_button.visible, "Start button begins authored wave %d" % number)
		if level.session.phase != SessionController.Phase.NIGHT:
			break
		level.session.elapsed = 60
		level.scheduler._physics_process(60)
		if number == 10:
			check.call(level.warning_status.text == level.tr("SESSION_BOSS_WARNING"), "Actual boss arrival displays the boss warning")
		for batch: int in 30:
			for enemy: EnemyController in level.get_node("Map/Objects").find_children("*", "EnemyController", true, false):
				enemy.simulation_enabled = false
				enemy.health.receive(DamageEvent.new(1000000, HealthComponent.Team.ALLY))
			await settle(tree)
			level.scheduler._physics_process(0)
			if level.scheduler.queue.is_empty():
				# The final dispatched batch must also die before completion.
				for enemy: EnemyController in level.get_node("Map/Objects").find_children("*", "EnemyController", true, false):
					enemy.health.receive(DamageEvent.new(1000000, HealthComponent.Team.ALLY))
				await settle(tree)
				break
		spawned += level.scheduler.records.size()
		level.session._physics_process(0)
		await settle(tree)
		check.call(level.construction.economy.settlements().size() == number, "Authored wave settles exactly once: %d" % number)
	check.call(spawned == planned and level.session.phase == SessionController.Phase.VICTORY and level.result_panel.visible, "All authored enemies including boss finish before visible victory")
	check.call(not level.player.input_enabled and not level.start_button.visible, "Victory disables movement and further starts")
	level.queue_free()
	await settle(tree)
	level = scene.instantiate()
	tree.root.add_child(level)
	level.pause_controller.pause_on_focus_loss = false
	level.pause_controller.reset()
	await settle(tree)
	check.call(level.session.wave == 1 and level.construction.wallet.balance == initial and level.experience.level == 1 and level.loadout.levels.size() == 1, "New core session resets wave, wallet, XP and ability loadout")
	var hq := level.get_node("Map/Objects/Hq") as BuildingSlot
	level._debug_ghost()
	hq.health.receive(DamageEvent.new(1000000, HealthComponent.Team.ENEMY))
	await settle(tree)
	check.call(level.session.phase == SessionController.Phase.DEFEAT and level.result_panel.visible and not level.start_button.visible, "Core shows defeat immediately when HQ falls during Ghost")
	level.queue_free()
	await settle(tree)
