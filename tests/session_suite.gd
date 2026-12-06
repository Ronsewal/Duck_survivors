extends RefCounted


static func make_level(tree: SceneTree, count: int = 2) -> Node2D:
	var level := (load("res://scenes/test_level.tscn") as PackedScene).instantiate()
	level.session_enabled = true
	level.progression_ui_enabled = false
	var map := level.get_node("Map") as LevelMap
	map.data = map.data.duplicate()
	map.data.wave_sequence = map.data.wave_sequence.duplicate()
	map.data.wave_sequence.waves = []
	for index: int in count:
		var config := WaveData.new()
		config.id = StringName("session_wave_%d" % index)
		config.spawn_duration = 2.0
		map.data.wave_sequence.waves.append(config)
	tree.root.add_child(level)
	level.pause_controller.pause_on_focus_loss = false
	level.pause_controller.reset()
	level.player.set_physics_process(false)
	level.session.set_physics_process(false)
	return level


static func settle(tree: SceneTree) -> void:
	await tree.process_frame
	await tree.physics_frame
	await tree.process_frame


static func run(tree: SceneTree, check: Callable) -> void:
	var level := make_level(tree)
	await settle(tree)
	var session: SessionController = level.session
	var service: ConstructionService = level.construction
	var status := {"events_complete": false, "queue_empty": false}
	session.scheduler_status = func() -> Dictionary: return status
	var started: Array[int] = []
	var completed: Array[int] = []
	session.wave_started.connect(func(number: int, _data: WaveData) -> void: started.append(number))
	session.wave_completed.connect(func(number: int) -> void: completed.append(number))
	var initial: int = service.wallet.balance
	session._physics_process(99999)
	check.call(session.phase == SessionController.Phase.DAY and service.wallet.balance == initial and not level.weapon.enabled, "Session starts in unlimited preparation without combat or income")
	tree.paused = true
	check.call(not session.start_wave(), "Paused preparation rejects wave start")
	tree.paused = false
	check.call(session.start_wave() and not session.start_wave() and started == [1], "One accepted start emits one wave event; duplicate start is rejected")
	check.call(level.weapon.enabled and not level.construction_ui.is_open() and service.phase == ConstructionService.Phase.NIGHT, "Wave start closes construction and activates night combat")
	tree.paused = true
	session._physics_process(100)
	tree.paused = false
	check.call(session.elapsed == 0 and session.phase == SessionController.Phase.NIGHT, "Pause freezes the wave clock even under an explicit simulation call")
	session._physics_process(0.5)
	check.call(is_equal_approx(session.elapsed, 0.5), "Wave timer advances by supplied game time")
	session._physics_process(2)
	await settle(tree)
	check.call(session.phase == SessionController.Phase.CLEANUP and service.phase == ConstructionService.Phase.CLEANUP and level.weapon.enabled, "Spawn deadline enters cleanup while combat continues")
	status.events_complete = true
	session._physics_process(10000)
	await settle(tree)
	check.call(session.phase == SessionController.Phase.CLEANUP and service.wallet.balance == initial, "Outstanding queue blocks payment throughout long cleanup")
	var enemy: EnemyController = level.spawn_enemy(load("res://data/enemies/walker.tres"), level.player.position + Vector2(300, 0))
	enemy.simulation_enabled = false
	status.queue_empty = true
	session._physics_process(0)
	await settle(tree)
	check.call(session.phase == SessionController.Phase.CLEANUP, "Living enemy prevents completion even after all events and queue finish")
	enemy.health.targetable = false
	session._physics_process(0)
	await settle(tree)
	check.call(session.phase == SessionController.Phase.CLEANUP, "Untargetable living enemy still blocks wave completion")
	enemy.health.receive(DamageEvent.new(100000, HealthComponent.Team.ALLY))
	var farm := level.get_node("Map/Objects/Farm") as BuildingSlot
	farm._construct(0)
	farm.health.receive(DamageEvent.new(100000, HealthComponent.Team.ENEMY))
	level.player.health.receive(DamageEvent.new(100000, HealthComponent.Team.ENEMY))
	level.player.global_position = farm.global_position
	check.call(level.player.life_state == PlayerController.LifeState.GHOST, "Wave completion fixture places Ghost inside ruined building")
	session._physics_process(0)
	await settle(tree)
	check.call(session.phase == SessionController.Phase.DAY and session.wave == 2 and service.wave == 2 and completed == [1], "Completion advances the independent session and construction wave counters once")
	check.call(farm.is_built() and level.player.life_state == PlayerController.LifeState.ALIVE and level.player.state.health == level.player.state.max_health and farm.distance_to(level.player.global_position) >= level.player.data.collision_radius, "Completion repairs base and safely revives Ghost outside restored footprints at full HP")
	check.call(service.economy.settlements().size() == 1 and service.economy.settlements()[0].lost_production == farm.effective_building.production_per_night, "Settlement snapshots ruined producer before repair exactly once")
	var balance: int = service.wallet.balance
	session._commit_completion()
	session._physics_process(10000)
	check.call(service.wallet.balance == balance and completed == [1] and not level.weapon.enabled, "Repeated completion and unlimited next day cannot pay again or attack")
	check.call(session.start_wave(), "Next night starts manually")
	status.events_complete = false
	status.queue_empty = true
	session._physics_process(0)
	await settle(tree)
	check.call(session.phase == SessionController.Phase.NIGHT, "Unexecuted scheduled event prevents early victory")
	status.events_complete = true
	session._physics_process(0.25)
	await settle(tree)
	check.call(session.phase == SessionController.Phase.VICTORY and completed == [1, 2] and session.elapsed < 2, "Last wave completes early only when events, queue and enemies are finished")
	check.call(not session.start_wave() and service.phase == ConstructionService.Phase.ENDED and not level.weapon.enabled and not level.player.input_enabled and not level.loot.enabled, "Victory freezes combat and input and rejects further starts")
	# Dirty every progression axis before re-instantiating the same scene below.
	service.wallet.exchange(123)
	level.experience.add_experience(100)
	level.loadout.grant(level.loadout.starting_id)
	farm._purchase_upgrade(&"farm_output", 17)
	level.queue_free()
	await settle(tree)
	await defeat_checks(tree, check)
	await fresh_session(tree, check)


static func defeat_checks(tree: SceneTree, check: Callable) -> void:
	for trigger: int in 3:
		var level := make_level(tree, 1)
		await settle(tree)
		var session: SessionController = level.session
		var hq := level.get_node("Map/Objects/Hq") as BuildingSlot
		var farm := level.get_node("Map/Objects/Farm") as BuildingSlot
		farm._construct(0)
		var results: Array[bool] = []
		session.ended.connect(func(victory: bool) -> void: results.append(victory))
		session.scheduler_status = func() -> Dictionary: return {"events_complete": true, "queue_empty": true}
		session.start_wave()
		farm.health.receive(DamageEvent.new(100000, HealthComponent.Team.ENEMY))
		level.player.health.receive(DamageEvent.new(100000, HealthComponent.Team.ENEMY))
		if trigger == 1:
			session.phase_changed.connect(func(value: SessionController.Phase) -> void:
				if value == SessionController.Phase.WAVE_COMPLETE:
					hq.health.receive(DamageEvent.new(100000, HealthComponent.Team.ENEMY)))
		elif trigger == 2:
			session._physics_process(2)
		# 0: during Ghost; 1: Wave Complete signal; 2: same tick after queued completion.
		if trigger != 1:
			hq.health.receive(DamageEvent.new(100000, HealthComponent.Team.ENEMY))
		session._physics_process(2)
		await settle(tree)
		session.defeat()
		check.call(session.phase == SessionController.Phase.DEFEAT and results == [false] and level.defeated, "HQ defeat has single terminal outcome for competing trigger %d" % trigger)
		check.call(level.construction.economy.settlements().is_empty() and not farm.is_built() and level.player.life_state == PlayerController.LifeState.GHOST, "HQ defeat before commit blocks payout, repair and Ghost revival for trigger %d" % trigger)
		level.queue_free()
		await settle(tree)


static func fresh_session(tree: SceneTree, check: Callable) -> void:
	for count: int in [1, 10, 3]:
		var level := make_level(tree, count)
		await settle(tree)
		var session: SessionController = level.session
		check.call(level.construction.wallet.balance == 200 and level.experience.level == 1 and level.experience.current_xp == 0 and level.experience.pending_levelups == 0 and level.loadout.levels.size() == 1 and level.loadout.levels[level.loadout.starting_id] == 1 and level.construction.economy.settlements().is_empty(), "Reload creates fresh coins, XP, abilities and settlement state for %d waves" % count)
		var farm := level.get_node("Map/Objects/Farm") as BuildingSlot
		check.call(farm.runtime_state == BuildingSlot.InitialState.EMPTY and farm.invested_coins == 0 and farm.upgrade_payments.is_empty(), "Reload resets building state and purchased upgrades")
		session.scheduler_status = func() -> Dictionary: return {"events_complete": true, "queue_empty": true}
		for index: int in count:
			check.call(session.start_wave(), "Manual wave %d/%d starts" % [index + 1, count])
			session._physics_process(0)
			await settle(tree)
		check.call(session.phase == SessionController.Phase.VICTORY and level.construction.economy.settlements().size() == count, "Arbitrary %d-wave sequence reaches victory with one payment per wave" % count)
		level.queue_free()
		await settle(tree)
