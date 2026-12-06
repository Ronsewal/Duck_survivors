extends RefCounted


static func event(kind: SpawnEvent.Kind, start: float, end: float, interval: float, count: int, cap: int) -> SpawnEvent:
	var config := SpawnEvent.new()
	config.id = &"scheduler_fixture"
	config.enemy = load("res://data/enemies/walker.tres")
	config.kind = kind
	config.start_time = start
	config.end_time = end
	config.interval = interval
	config.count = count
	config.max_total_count = cap
	return config


static func tick(level: Node2D, delta: float) -> void:
	level.session._physics_process(delta)
	level.scheduler._physics_process(delta)


static func kill_all(level: Node2D) -> void:
	for health: HealthComponent in level.registry.targets(HealthComponent.Category.ENEMY, HealthComponent.Team.ENEMY):
		health.receive(DamageEvent.new(1000000, HealthComponent.Team.ALLY))


static func run(tree: SceneTree, check: Callable) -> void:
	var interval := event(SpawnEvent.Kind.INTERVAL, 0, 0.3, 0.1, 2, 100)
	check.call(interval.planned_count() == 8, "Inclusive floating schedule 0..0.3 at 0.1 produces four batches")
	interval.max_total_count = 7
	check.call(interval.planned_count() == 7, "Max Total Count truncates the final batch")
	var single := event(SpawnEvent.Kind.SINGLE, 1, 2, 0.1, 3, 100)
	check.call(single.planned_count() == 3, "Single ignores repeat interval and produces exactly one group")
	var burst := event(SpawnEvent.Kind.BURST, 0, 1, 0.5, 4, 100)
	check.call(burst.planned_count() == 12, "Burst repeats whole groups at inclusive schedule boundaries")
	var invalid := interval.duplicate() as SpawnEvent
	invalid.interval = NAN
	check.call(not invalid.validate().is_empty(), "Nonfinite event interval is rejected")
	var invalid_wave := WaveData.new()
	invalid_wave.id = &"bad_wave"
	invalid_wave.health_multiplier = INF
	check.call(not invalid_wave.validate().is_empty(), "Nonfinite wave multiplier is rejected")
	invalid_wave.health_multiplier = 1
	invalid_wave.events.assign([interval, interval])
	check.call(not invalid_wave.validate().is_empty(), "Duplicate event IDs in one wave are rejected")

	var level := preload("res://tests/session_suite.gd").make_level(tree, 1)
	await preload("res://tests/session_suite.gd").settle(tree)
	level.scheduler.set_physics_process(false)
	var scheduler: SpawnScheduler = level.scheduler
	var wave: WaveData = level.session.sequence.waves[0]
	wave.spawn_duration = 0.3
	wave.max_alive_enemies = 2
	wave.events.assign([interval])
	# Isolate schedule/queue tests from camera and physics placement.
	scheduler.choose_position = func(_event: SpawnEvent, _enemy: EnemyData, rng: RandomNumberGenerator, _wait: float) -> Vector2:
		return Vector2(1000 + rng.randf_range(-50, 50), 300)
	check.call(level.session.start_wave(), "Configured scheduler accepts a valid wave")
	tick(level, 0)
	check.call(scheduler.records.size() == 2 and scheduler.queue.is_empty(), "Time-zero batch executes once")
	tick(level, 0.3)
	check.call(level.session.phase == SessionController.Phase.CLEANUP and scheduler.queue.size() == 5 and scheduler.records.size() == 2, "Deadline schedules inclusive last batch; alive cap preserves five queued units")
	check.call(scheduler.status().events_complete and not scheduler.status().queue_empty, "Events finish independently from deferred units")
	var clock: float = level.session.elapsed
	tree.paused = true
	tick(level, 100)
	tree.paused = false
	check.call(scheduler.records.size() == 2 and scheduler.queue.size() == 5 and level.session.elapsed == clock, "Pause freezes scheduler, queue and wave clock")
	for batch: int in 3:
		kill_all(level)
		scheduler._physics_process(0.1)
		check.call(level.registry.living_count(HealthComponent.Category.ENEMY, HealthComponent.Team.ENEMY) <= 2, "Cleanup drain batch %d respects live cap" % batch)
	check.call(scheduler.records.size() == 7 and scheduler.queue.is_empty(), "Cleanup drains the exact capped total without loss")
	scheduler._physics_process(10000)
	check.call(scheduler.records.size() == 7, "Long cleanup cannot generate repeated events")
	var sources := scheduler.records.duplicate(true)
	check.call(sources[0].event_id == interval.id and sources[0].wave_id == wave.id and sources[0].group == &"north" and sources[0].xp == 1, "Spawn records retain wave, event, group and XP provenance")
	var actor: EnemyController = level.registry.targets(HealthComponent.Category.ENEMY, HealthComponent.Team.ENEMY)[0].get_parent()
	check.call(actor.spawn_source.event_id == interval.id, "Spawned actor retains source through combat and death")
	kill_all(level)
	# Replay the identical schedule with the same game-time steps and seed.
	scheduler.begin_wave(1, wave)
	level.session.phase = SessionController.Phase.NIGHT
	level.session.elapsed = 0
	tick(level, 0)
	tick(level, 0.3)
	for batch: int in 3:
		kill_all(level)
		scheduler._physics_process(0.1)
	var identical: bool = scheduler.records.size() == sources.size()
	for index: int in scheduler.records.size():
		identical = identical and scheduler.records[index].position == sources[index].position
	check.call(identical, "Same seed and schedule reproduce spawn positions including deferred units")
	kill_all(level)
	# Invalid placement never consumes a pending unit and cannot finish a wave.
	scheduler.choose_position = func(_event: SpawnEvent, _enemy: EnemyData, _rng: RandomNumberGenerator, _wait: float) -> Vector2: return Vector2.INF
	check.call(not scheduler.validate_wave(wave) and not scheduler.last_error.is_empty(), "No off-camera position reports invalid level before wave start")
	scheduler.begin_wave(1, wave)
	level.session.elapsed = 0.3
	scheduler._physics_process(0)
	check.call(scheduler.queue.size() == 7 and scheduler.records.is_empty() and not scheduler.last_error.is_empty(), "Blocked placement preserves all units and exposes a diagnostic")
	scheduler._physics_process(100)
	check.call(scheduler.queue.size() == 7, "Blocked placement performs bounded retries without duplicating units")
	# Multipliers and local absolute overrides must never mutate shared resources.
	wave.health_multiplier = 2
	wave.damage_multiplier = 3
	wave.speed_multiplier = 0.5
	wave.xp_multiplier = 2.9
	var runtime := scheduler.runtime_data(interval)
	check.call(runtime.max_health == interval.enemy.max_health * 2 and runtime.attack.damage == interval.enemy.attack.damage * 3 and runtime.movement_speed == interval.enemy.movement_speed * 0.5 and runtime.loot.experience_amount == 2, "Manual wave multipliers apply to independent HP, attack, speed and floored XP")
	interval.health_override = 123
	interval.damage_override = 12
	interval.speed_override = 99
	interval.xp_override = 7
	runtime = scheduler.runtime_data(interval)
	check.call(runtime.max_health == 123 and runtime.attack.damage == 12 and runtime.contact_damage == 12 and runtime.movement_speed == 99 and runtime.loot.experience_amount == 7, "Event absolute overrides take precedence over wave multipliers")
	check.call(interval.enemy.max_health == 40 and interval.enemy.attack.damage == 5 and interval.enemy.loot.experience_amount == 1 and runtime != interval.enemy and runtime.attack != interval.enemy.attack and runtime.loot != interval.enemy.loot, "Runtime stat overrides leave original enemy, attack and loot templates unchanged")
	# Point/Area/Perimeter use region-local coordinates, including rotation.
	var region := SpawnRegion.new()
	region.position = Vector2(300, 400)
	region.rotation = PI / 3
	region.size = Vector2(200, 100)
	level.map.add_child(region)
	var rng := RandomNumberGenerator.new()
	rng.seed = 15
	region.shape = SpawnRegion.Shape.POINT
	check.call(region.sample_position(rng).is_equal_approx(region.global_position), "Point spawn returns world-space region origin")
	for shape: SpawnRegion.Shape in [SpawnRegion.Shape.AREA, SpawnRegion.Shape.PERIMETER]:
		region.shape = shape
		var valid := true
		for sample: int in 100:
			var point := region.to_local(region.sample_position(rng))
			valid = valid and absf(point.x) <= 100.001 and absf(point.y) <= 50.001
			if shape == SpawnRegion.Shape.PERIMETER:
				valid = valid and (absf(absf(point.x) - 100) < 0.001 or absf(absf(point.y) - 50) < 0.001)
		check.call(valid, "Rotated shape %d samples remain on/in configured rectangle" % shape)
	region.queue_free()
	# Real placement checks radius, map bounds, buildings, rocks and camera.
	var placement: SpawnPlacement = level.spawn_placement
	placement.visible_rect = func() -> Rect2: return Rect2(-100, -100, 3000, 3000)
	check.call(not placement.choose(interval, interval.enemy, rng, 100).is_finite(), "Strict camera policy never falls back to visible spawn after waiting")
	placement.visible_rect = func() -> Rect2: return Rect2(-1000, -1000, 10, 10)
	check.call(placement.choose(interval, interval.enemy, rng, 0).is_finite(), "Off-camera free region yields valid spawn")
	check.call(not placement.valid(Vector2(1, 1), interval.enemy), "Enemy radius must fit within map bounds")
	var hq: BuildingSlot = level.get_node("Map/Objects/Hq")
	check.call(not placement.valid(hq.global_position, interval.enemy), "Placement rejects occupied building footprint")
	level.queue_free()
	await tree.process_frame
	# End-to-end sequence uses actual scheduler completion, including arbitrary counts.
	for count: int in [1, 10, 3]:
		level = preload("res://tests/session_suite.gd").make_level(tree, count)
		await preload("res://tests/session_suite.gd").settle(tree)
		level.scheduler.set_physics_process(false)
		for index: int in count:
			var config: WaveData = level.session.sequence.waves[index]
			config.events.assign([event(SpawnEvent.Kind.SINGLE, 0, 0, 1, 1, 1)])
			check.call(level.session.start_wave(), "Scheduler sequence %d wave %d starts manually" % [count, index + 1])
			tick(level, 0)
			check.call(level.scheduler.records.size() == 1, "Scheduler sequence produces exactly one configured enemy")
			kill_all(level)
			tick(level, 0)
			await preload("res://tests/session_suite.gd").settle(tree)
		check.call(level.session.phase == SessionController.Phase.VICTORY and level.construction.economy.settlements().size() == count, "Actual scheduler completes %d-wave sequence with one payment each" % count)
		level.queue_free()
		await tree.process_frame
	# Real engine time scale changes both event execution and the session clock.
	var elapsed_samples: Array[float] = []
	for scale: float in [0.5, 2.0]:
		level = preload("res://tests/session_suite.gd").make_level(tree, 1)
		await preload("res://tests/session_suite.gd").settle(tree)
		var config: WaveData = level.session.sequence.waves[0]
		config.spawn_duration = 100
		config.events.assign([event(SpawnEvent.Kind.SINGLE, 50, 50, 1, 1, 1)])
		level.session.start_wave()
		level.session.set_physics_process(true)
		Engine.time_scale = scale
		await tree.create_timer(0.2, true, false, true).timeout
		elapsed_samples.append(level.session.elapsed)
		check.call(is_equal_approx(level.scheduler._clock, level.session.elapsed) and level.scheduler.records.is_empty(), "Time scale %s advances scheduler and session by identical game time" % scale)
		tree.paused = true
		var before: float = level.scheduler._clock
		await tree.create_timer(0.05, true, false, true).timeout
		check.call(level.scheduler._clock == before, "Real SceneTree pause freezes scheduler under time scale %s" % scale)
		tree.paused = false
		Engine.time_scale = 1
		level.queue_free()
		await tree.process_frame
	check.call(elapsed_samples[1] > elapsed_samples[0] * 2, "Higher engine time scale accelerates the spawn clock")
