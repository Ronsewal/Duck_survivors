extends RefCounted


static func run(tree: SceneTree, check: Callable) -> void:
	var demo := load("res://data/waves/progressive_demo.tres") as WaveData
	check.call(demo != null and DataCatalog.validate([demo]).is_empty() and demo.events[0].planned_count() == 15, "Editable progressive demo and nested variation templates validate")
	var fixture := preload("res://tests/spawn_suite.gd")
	var progressive := fixture.event(SpawnEvent.Kind.PROGRESSIVE, 0, 10, 4, 1, 100)
	progressive.progressive_batches = 3
	progressive.final_interval = 2
	progressive.final_count = 5
	var batches := progressive.batches()
	check.call(batches.size() == 3 and batches[0].due == 0 and batches[1].due == 4 and batches[2].due == 6, "Progressive interpolates batch intervals in game seconds")
	check.call(batches[0].count == 1 and batches[1].count == 3 and batches[2].count == 5 and progressive.planned_count() == 9, "Progressive interpolates batch size with exact planned total")
	progressive.max_total_count = 6
	check.call(progressive.planned_count() == 6 and progressive.batches()[2].count == 2, "Progressive truncates final batch at total cap")
	progressive.end_time = 4
	check.call(progressive.planned_count() == 4, "Progressive includes exact end and excludes later batches")
	progressive.progressive_batches = 1
	check.call(progressive.planned_count() == 1, "Single progressive batch uses initial intensity")
	for invalid_value: float in [-1, NAN, INF]:
		progressive.random_delay = invalid_value
		check.call(not progressive.validate().is_empty(), "Invalid random delay rejected: %s" % invalid_value)
	progressive.random_delay = 0
	progressive.elite_chance = 1
	check.call(not progressive.validate().is_empty(), "Elite chance requires a template or modifier")
	progressive.elite_enemy = load("res://data/enemies/tank.tres")
	check.call(progressive.validate().is_empty(), "Elite template can configure a valid progressive event without code")
	progressive.elite_chance = 1.1
	check.call(not progressive.validate().is_empty(), "Out of range elite chance rejected")
	progressive.elite_chance = 0
	progressive.final_interval = 0
	check.call(not progressive.validate().is_empty(), "Zero progressive interval rejected")

	for shape: SpawnEvent.Formation in [SpawnEvent.Formation.RANDOM, SpawnEvent.Formation.LINE, SpawnEvent.Formation.COLUMN, SpawnEvent.Formation.CLUSTER, SpawnEvent.Formation.ARC, SpawnEvent.Formation.CIRCLE]:
		var formation := fixture.event(SpawnEvent.Kind.BURST, 0, 0, 1, 5, 5)
		formation.formation = shape
		formation.spacing = 64
		var offsets := formation.formation_offsets(5)
		var separated := true
		for a: int in offsets.size():
			for b: int in a:
				separated = separated and offsets[a].distance_to(offsets[b]) >= 63.999
		check.call(offsets.size() == 5 and (shape == SpawnEvent.Formation.RANDOM or separated), "Formation %d has correct size and nonoverlapping spacing" % shape)
		formation.rotation_degrees = 90
		check.call(formation.formation_offsets(5)[0].is_equal_approx(offsets[0].rotated(PI / 2)), "Formation rotation applies to every offset")
		check.call(formation.formation_offsets(1)[0] == Vector2.ZERO, "Single-member formation stays at anchor")
	var crowded := fixture.event(SpawnEvent.Kind.SINGLE, 0, 0, 1, 2, 2)
	crowded.formation = SpawnEvent.Formation.LINE
	crowded.spacing = 1
	check.call(not crowded.validate().is_empty(), "Formation rejects overlapping enemy diameters")

	var level := preload("res://tests/session_suite.gd").make_level(tree, 1)
	await preload("res://tests/session_suite.gd").settle(tree)
	level.scheduler.set_physics_process(false)
	var scheduler: SpawnScheduler = level.scheduler
	var wave: WaveData = level.session.sequence.waves[0]
	wave.spawn_duration = 1
	wave.max_alive_enemies = 1
	var event := fixture.event(SpawnEvent.Kind.SINGLE, 0, 0, 1, 8, 8)
	event.enemy_variants.assign([load("res://data/enemies/runner.tres"), load("res://data/enemies/shooter.tres")])
	event.elite_enemy = load("res://data/enemies/tank.tres")
	event.elite_chance = 0.5
	event.random_delay = 3
	wave.events.assign([event])
	scheduler.choose_position = func(_e: SpawnEvent, _d: EnemyData, _r: RandomNumberGenerator, _w: float) -> Vector2: return Vector2(1100, 300)
	check.call(level.session.start_wave(), "Seeded variation wave validates before starting")
	fixture.tick(level, 0)
	check.call(scheduler.queue.size() == 8 and scheduler.records.is_empty() and scheduler.status().events_complete, "Random delay retains every scheduled unit and blocks early completion")
	var snapshot: Array = []
	for entry: Dictionary in scheduler.queue:
		snapshot.append([entry.due, entry.data.id, entry.elite, entry.data.max_health])
		check.call(entry.due >= 0 and entry.due <= 3 and entry.data != event.enemy, "Unit delay is bounded and selected template is copied")
	var before := scheduler.queue.duplicate(true)
	tree.paused = true
	scheduler._physics_process(100)
	tree.paused = false
	check.call(scheduler._clock == 0 and scheduler.queue.size() == before.size(), "Pause freezes delayed units")
	# Block positions after scheduling; the RNG must not reroll composition or delay.
	scheduler.choose_position = func(_e: SpawnEvent, _d: EnemyData, _r: RandomNumberGenerator, _w: float) -> Vector2: return Vector2.INF
	fixture.tick(level, 3)
	scheduler._physics_process(10)
	var unchanged := scheduler.queue.size() == 8
	for index: int in scheduler.queue.size():
		var entry: Dictionary = scheduler.queue[index]
		unchanged = unchanged and entry.due == snapshot[index][0] and entry.data.id == snapshot[index][1] and entry.elite == snapshot[index][2]
	check.call(unchanged, "Failed placement preserves chosen delay, elite and composition across retries")
	# Mutating authoring values cannot alter queued snapshots.
	event.health_override = 999
	scheduler.choose_position = func(_e: SpawnEvent, _d: EnemyData, _r: RandomNumberGenerator, _w: float) -> Vector2: return Vector2(1100, 300)
	for index: int in 8:
		scheduler._physics_process(0)
		check.call(level.registry.living_count(HealthComponent.Category.ENEMY, HealthComponent.Team.ENEMY) == 1, "Delayed cleanup drain respects live cap")
		var queued_actor: EnemyController = level.registry.targets(HealthComponent.Category.ENEMY, HealthComponent.Team.ENEMY)[0].get_parent()
		check.call(queued_actor.data.max_health != 999, "Queued stat snapshot ignores later authoring changes")
		fixture.kill_all(level)
	check.call(scheduler.records.size() == 8 and scheduler.queue.is_empty(), "Random delay drains after spawn deadline without losing units")
	check.call(scheduler.records[0].enemy_id == snapshot[0][1] and scheduler.records[0].elite == snapshot[0][2] and scheduler.records[0].scheduled_time == snapshot[0][0], "Records report actual selected template, elite flag and delayed due time")
	event.health_override = -1
	scheduler.begin_wave(1, wave)
	level.session.phase = SessionController.Phase.NIGHT
	level.session.elapsed = 0
	fixture.tick(level, 0)
	var replay := scheduler.queue.size() == snapshot.size()
	for index: int in scheduler.queue.size():
		var entry: Dictionary = scheduler.queue[index]
		replay = replay and entry.due == snapshot[index][0] and entry.data.id == snapshot[index][1] and entry.elite == snapshot[index][2]
	check.call(replay, "Same seed reproduces composition, elite rolls and random delays")
	# Exact elite chance endpoints, including boss copying and local overrides.
	event.elite_chance = 1
	event.elite_enemy = load("res://data/enemies/boss.tres")
	event.random_delay = 0
	event.damage_override = 12
	scheduler.begin_wave(1, wave)
	fixture.tick(level, 0)
	var elite: EnemyData = level.registry.targets(HealthComponent.Category.ENEMY, HealthComponent.Team.ENEMY)[0].get_parent().data
	check.call(elite is BossData and elite.attack.damage == 12 and (elite as BossData).second_attack.damage == 12 and scheduler.records[0].elite, "Elite boss template retains both independent attacks and overrides")
	fixture.kill_all(level)
	event.elite_chance = 0
	scheduler.begin_wave(1, wave)
	fixture.tick(level, 0)
	check.call(not scheduler.records[0].elite and scheduler.records[0].enemy_id in [&"runner", &"shooter"], "Zero elite chance uses configured composition exclusively")
	fixture.kill_all(level)
	_check_elite_modifier(level, wave, check)
	progressive.progressive_batches = 3
	progressive.final_interval = 2
	progressive.max_total_count = 100
	progressive.end_time = 10
	wave.spawn_duration = 10
	wave.max_alive_enemies = 20
	wave.events.assign([progressive])
	scheduler.begin_wave(1, wave)
	level.session.elapsed = 0
	scheduler._clock = 0
	fixture.tick(level, 10)
	check.call(scheduler.records.size() == 9 and scheduler.status().events_complete, "Large game-time step executes every progressive batch exactly once")
	scheduler._physics_process(100)
	check.call(scheduler.records.size() == 9, "Long cleanup never repeats progressive batches")
	fixture.kill_all(level)
	await preload("res://tests/session_suite.gd").settle(tree)
	var placement: SpawnPlacement = level.spawn_placement
	var region := SpawnRegion.new()
	region.spawn_group = &"formation_fixture"
	region.shape = SpawnRegion.Shape.POINT
	region.position = Vector2(1100, 300)
	level.map.add_child(region)
	var formed := fixture.event(SpawnEvent.Kind.SINGLE, 0, 0, 1, 3, 3)
	formed.spawn_group = region.spawn_group
	formed.formation = SpawnEvent.Formation.LINE
	formed.spacing = 64
	wave.events.assign([formed])
	wave.max_alive_enemies = 1
	scheduler.choose_position = placement.choose
	check.call(scheduler.validate_wave(wave), "Whole formation validates against actual map")
	scheduler.begin_wave(1, wave)
	level.session.phase = SessionController.Phase.NIGHT
	level.session.elapsed = 0
	fixture.tick(level, 0)
	fixture.kill_all(level)
	scheduler._physics_process(0)
	fixture.kill_all(level)
	scheduler._physics_process(0)
	check.call(scheduler.records.size() == 3 and scheduler.records[0].position == Vector2(1036, 300) and scheduler.records[2].position == Vector2(1164, 300), "Formation keeps shared anchor and spacing while draining through alive cap")
	fixture.kill_all(level)
	var player: PlayerController = level.player
	var original_position := player.global_position
	player.global_position = Vector2(1164, 300)
	await preload("res://tests/session_suite.gd").settle(tree)
	check.call(not scheduler.validate_wave(wave), "Formation cannot put an outer member on the player even when the anchor is free")
	scheduler.begin_wave(1, wave)
	fixture.tick(level, 0)
	check.call(scheduler.queue.size() == 3 and scheduler.records.is_empty(), "Blocked formation retains every unit without scattering")
	player.global_position = original_position
	await preload("res://tests/session_suite.gd").settle(tree)
	scheduler._physics_process(0)
	check.call(scheduler.records.size() == 1 and scheduler.queue.size() == 2, "Formation resumes when its full footprint is clear")
	level.queue_free()
	await tree.process_frame


static func _check_elite_modifier(level: Node, wave: WaveData, check: Callable) -> void:
	var fixture := preload("res://tests/spawn_suite.gd")
	var scheduler: SpawnScheduler = level.scheduler
	var event := fixture.event(SpawnEvent.Kind.SINGLE, 0, 0, 1, 1, 1)
	var template := load("res://data/enemies/boss.tres") as BossData
	event.enemy = template
	event.elite_chance = 1.0
	var modifier := EliteModifier.new()
	modifier.id = &"fixture_elite_modifier"
	modifier.health_multiplier = 1.5
	modifier.movement_speed_multiplier = 0.5
	modifier.damage_multiplier = 2.0
	modifier.experience_multiplier = 1.25
	event.elite_modifier = modifier
	wave.events.assign([event])
	wave.health_multiplier = 2.0
	wave.speed_multiplier = 1.5
	wave.damage_multiplier = 1.25
	wave.xp_multiplier = 0.6
	check.call(DataCatalog.validate([wave]).is_empty(), "Modifier-only elite event validates without a replacement template")
	modifier.health_multiplier = 0.0
	check.call(not DataCatalog.validate([wave]).is_empty(), "Catalog rejects modifiers that would zero maximum HP")
	modifier.health_multiplier = 1.5
	modifier.damage_multiplier = NAN
	check.call(not DataCatalog.validate([wave]).is_empty(), "Catalog rejects non-finite elite multipliers")
	modifier.damage_multiplier = 2.0
	level.session.elapsed = 0
	scheduler.begin_wave(1, wave)
	fixture.tick(level, 0)
	var actor: EnemyController = level.registry.targets(HealthComponent.Category.ENEMY, HealthComponent.Team.ENEMY)[0].get_parent()
	var elite := actor.data as BossData
	check.call(elite != null and elite.id == template.id and elite.elite and scheduler.records[0].elite, "Modifier-only elite roll preserves boss type and marks spawn metadata")
	check.call(actor.health.state.max_health == 7500.0 and elite.movement_speed == 37.5, "Elite and wave multipliers compose on the spawned actor")
	check.call(elite.attack.damage == 100.0 and elite.second_attack.damage == 75.0 and elite.contact_damage == template.contact_damage * 2.5, "Elite and wave damage affect both boss attacks and contact damage")
	check.call(elite.loot.experience_amount == int(floor(template.loot.experience_amount * 0.75)), "Elite and wave XP multipliers are applied before rounding")
	check.call(not template.elite and template.max_health == 2500.0 and template.attack.damage == 40.0 and template.second_attack.damage == 30.0, "Elite stat changes leave original enemy and attack resources intact")
	fixture.kill_all(level)
	event.health_override = 40.0
	event.speed_override = 55.0
	event.damage_override = 12.0
	event.xp_override = 7.0
	var overridden := scheduler.runtime_data(event, template, true) as BossData
	check.call(overridden.max_health == 40.0 and overridden.movement_speed == 55.0 and overridden.attack.damage == 12.0 and overridden.second_attack.damage == 12.0 and overridden.contact_damage == 12.0 and overridden.loot.experience_amount == 7, "Absolute event overrides take precedence over both elite and wave multipliers")
	var authored_elite := template.duplicate() as BossData
	authored_elite.elite = true
	event.enemy = authored_elite
	event.elite_chance = 0.0
	scheduler.begin_wave(1, wave)
	fixture.tick(level, 0)
	check.call(scheduler.records[0].elite, "Enemy templates marked elite report their class without an elite roll")
	fixture.kill_all(level)
	wave.health_multiplier = 1.0
	wave.speed_multiplier = 1.0
	wave.damage_multiplier = 1.0
	wave.xp_multiplier = 1.0
