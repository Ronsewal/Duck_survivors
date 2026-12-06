extends RefCounted


static func run(tree: SceneTree, check: Callable) -> void:
	var fixture := preload("res://tests/spawn_suite.gd")
	var boss_event := fixture.event(SpawnEvent.Kind.SINGLE, 0, 0, 1, 1, 1)
	boss_event.id = &"boss_dependency"
	boss_event.enemy = load("res://data/enemies/boss.tres")
	var conditional := fixture.event(SpawnEvent.Kind.CONDITIONAL, 0, 2, 1, 2, 2)
	conditional.id = &"conditional_fixture"
	conditional.condition_event_id = boss_event.id
	var level := preload("res://tests/session_suite.gd").make_level(tree, 1)
	await preload("res://tests/session_suite.gd").settle(tree)
	level.scheduler.set_physics_process(false)
	var scheduler: SpawnScheduler = level.scheduler
	var wave: WaveData = level.session.sequence.waves[0]
	wave.events.assign([boss_event, conditional])
	wave.max_alive_enemies = 1
	scheduler.choose_position = func(_e: SpawnEvent, _d: EnemyData, _r: RandomNumberGenerator, _w: float) -> Vector2: return Vector2(1100, 300)
	check.call(level.session.start_wave(), "Conditional boss dependency validates and starts")
	fixture.tick(level, 0)
	var boss: EnemyController = level.registry.targets(HealthComponent.Category.ENEMY, HealthComponent.Team.ENEMY)[0].get_parent()
	boss.simulation_enabled = false
	boss.health.receive(DamageEvent.new(1250, HealthComponent.Team.ALLY))
	boss.health.heal(1000)
	fixture.tick(level, 0)
	check.call(scheduler.queue.size() == 2 and scheduler.event_records.size() == 1 and scheduler.event_records[0].outcome == "triggered", "Boss threshold latches once even if healed before next scheduler tick")
	fixture.kill_all(level)
	scheduler._physics_process(0)
	check.call(scheduler.records.size() == 2 and scheduler.queue.size() == 1, "Triggered conditional units respect live cap after boss death")
	fixture.kill_all(level)
	scheduler._physics_process(3)
	check.call(scheduler.records.size() == 3 and scheduler.queue.is_empty() and scheduler.event_records.size() == 1, "Triggered conditional queue survives deadline and never duplicates")
	fixture.kill_all(level)

	# Lethal damage from above threshold is cancellation, never a reinforcement trigger.
	scheduler.begin_wave(1, wave)
	level.session.elapsed = 0
	fixture.tick(level, 0)
	fixture.kill_all(level)
	scheduler._physics_process(0)
	check.call(scheduler.records.size() == 1 and scheduler.event_records[0].reason == "boss_died_before_threshold" and scheduler.status().events_complete, "Boss killed before nonlethal threshold cancels event with a reason")
	scheduler._physics_process(100)
	check.call(scheduler.event_records.size() == 1, "Cancellation is recorded exactly once")

	# Group death requires the whole dependency schedule and queue, not a temporary gap.
	conditional.condition = SpawnEvent.Condition.GROUP_DESTROYED
	boss_event.kind = SpawnEvent.Kind.INTERVAL
	boss_event.end_time = 1
	boss_event.interval = 1
	boss_event.max_total_count = 2
	boss_event.enemy = load("res://data/enemies/walker.tres")
	scheduler.begin_wave(1, wave)
	level.session.elapsed = 0
	fixture.tick(level, 0)
	fixture.kill_all(level)
	scheduler._physics_process(0)
	check.call(scheduler.event_records.is_empty() and not scheduler.status().events_complete, "Temporary empty dependency group cannot trigger before future batches")
	fixture.tick(level, 1)
	fixture.kill_all(level)
	scheduler._physics_process(0)
	check.call(scheduler.event_records.size() == 1 and scheduler.event_records[0].outcome == "triggered", "Whole specified event group destroyed triggers reinforcements")
	fixture.kill_all(level)
	scheduler._physics_process(0)
	fixture.kill_all(level)

	# Unmet deadline has explicit cancellation and no pending spawns.
	scheduler.begin_wave(1, wave)
	level.session.elapsed = 0
	fixture.tick(level, 0)
	fixture.tick(level, 2)
	check.call(scheduler.event_records.size() == 1 and scheduler.event_records[0].reason == "deadline_expired", "Unmet group condition cancels at mandatory deadline")
	fixture.kill_all(level)
	scheduler._physics_process(0)
	fixture.kill_all(level)
	scheduler._physics_process(0)
	check.call(scheduler.queue.is_empty() and scheduler.status().events_complete, "Cancelled conditional cannot keep cleared wave alive")

	conditional.condition_event_id = &"missing"
	check.call(not wave.validate().is_empty(), "Missing conditional dependency rejected")
	conditional.condition_event_id = conditional.id
	check.call(not conditional.validate().is_empty(), "Self dependency rejected")
	conditional.condition_event_id = boss_event.id
	boss_event.kind = SpawnEvent.Kind.CONDITIONAL
	boss_event.condition = SpawnEvent.Condition.GROUP_DESTROYED
	boss_event.condition_event_id = conditional.id
	check.call(not wave.validate().is_empty(), "Conditional dependency cycle rejected")
	boss_event.kind = SpawnEvent.Kind.SINGLE
	boss_event.start_time = 3
	boss_event.end_time = 3
	check.call(not wave.validate().is_empty(), "Dependency beyond trigger deadline rejected")
	boss_event.start_time = 0
	boss_event.end_time = 0
	conditional.condition = SpawnEvent.Condition.BOSS_HEALTH
	check.call(not wave.validate().is_empty(), "Non-boss dependency rejected for boss threshold trigger")
	level.queue_free()
	await tree.process_frame
