extends RefCounted

const Analysis = preload("res://addons/designer_toolkit/wave_analysis.gd")
const Copies = preload("res://addons/designer_toolkit/wave_copy.gd")
const Preview = preload("res://scripts/runtime/wave_preview.gd")


static func run(_tree: SceneTree, check: Callable) -> void:
	var enemy := (load("res://data/enemies/walker.tres") as EnemyData).duplicate(true) as EnemyData
	enemy.loot = enemy.loot.duplicate() as LootTable
	enemy.max_health = 20
	enemy.loot.experience_amount = 4
	enemy.loot.experience_chance = 1.0
	var event := SpawnEvent.new()
	event.id = &"analysis_interval"
	event.enemy = enemy
	event.end_time = 10
	event.interval = 2
	event.count = 3
	var wave := WaveData.new()
	wave.id = &"analysis_wave"
	wave.spawn_duration = 10
	wave.health_multiplier = 1.5
	wave.xp_multiplier = 0.8
	wave.events = [event]
	var data := Analysis.analyze(wave, 5)
	check.call(data.totals[&"count"] == Vector3.ONE * 18 and data.buckets[4].count == Vector3.ONE * 6, "E04 includes both interval endpoints and plots the final tick")
	check.call(data.totals[&"hp"] == Vector3.ONE * 540 and data.totals[&"xp"] == Vector3.ONE * 54, "E04 uses runtime health scaling and per-enemy XP rounding")
	event.max_total_count = 4
	data = Analysis.analyze(wave, 5)
	check.call(data.totals[&"count"] == Vector3.ONE * 4 and data.buckets[0].count.x == 3 and data.buckets[1].count.x == 1, "E04 caps partial interval batches")
	event.kind = SpawnEvent.Kind.CONDITIONAL
	event.condition_event_id = &"other_event"
	event.random_delay = 2
	data = Analysis.analyze(wave, 5)
	check.call(data.totals[&"count"] == Vector3(0, 3, 3) and data.totals[&"hp"].x == 0 and data.totals[&"hp"].z == 90, "E04 keeps unmet conditional outcomes in the forecast range")
	event.kind = SpawnEvent.Kind.INTERVAL
	event.enemy.loot.experience_chance = 0.5
	data = Analysis.analyze(wave, 5)
	check.call(data.totals[&"xp"] == Vector3(0, 6, 12), "E04 reports optional loot separately from expected XP")
	var map := (load("res://scenes/maps/core_map.tscn") as PackedScene).instantiate() as LevelMap
	event.spawn_group = &"unmapped_side"
	var errors := Analysis.validate_in_map(wave, map)
	check.call("no spawn group unmapped_side" in "\n".join(errors), "E04 validation uses the currently selected map groups")
	var player := map.data.player.duplicate() as PlayerData
	player.experience = map.data.player.experience.duplicate() as ExperienceData
	player.experience.thresholds = [2, 3]
	var forecast := Analysis.forecast(player, Vector3(2, 10, 16), 0.5)
	check.call(forecast == Vector3i(1, 3, 4), "E04 forecasts level using the editable XP table and runtime tail rule")
	check.call(enemy.max_health == 20 and enemy.loot.experience_amount == 4, "E04 analysis leaves enemy data unchanged")
	var dependency := event.duplicate(false) as SpawnEvent
	dependency.id = &"depended_event"
	dependency.kind = SpawnEvent.Kind.SINGLE
	dependency.enemy_variants = [enemy]
	event.kind = SpawnEvent.Kind.CONDITIONAL
	event.condition_event_id = dependency.id
	wave.events = [dependency, event]
	var sequence := WaveSequenceData.new()
	sequence.id = &"analysis_sequence"
	wave.final_wave = true
	sequence.waves = [wave, WaveData.new()]
	var copy := Copies.duplicate_sequence(sequence, &"analysis_copy")
	copy.waves[0].events[0].enemy_variants.clear()
	check.call(copy.waves[0] != wave and copy.waves[0].events[1].condition_event_id == copy.waves[0].events[0].id, "E04 copies a schedule with independent waves, events and conditional references")
	check.call(copy.waves[0].events[0].enemy == enemy and dependency.enemy_variants.size() == 1, "E04 wave copies share enemy resources but isolate variation arrays")
	check.call(sequence.final_wave_from() == 1 and sequence.final_wave_from(2) == 2, "E04 resolves a campaign final flag relative to the session start")
	map.free()
	_check_preview(check)


static func _check_preview(check: Callable) -> void:
	var walker := load("res://data/enemies/walker.tres") as EnemyData
	var runner := load("res://data/enemies/runner.tres") as EnemyData
	var tank := load("res://data/enemies/tank.tres") as EnemyData
	var interval := SpawnEvent.new()
	interval.id = &"preview_interval"
	interval.enemy = walker
	interval.end_time = 10.0
	interval.count = 3
	interval.max_total_count = 4
	var progressive := SpawnEvent.new()
	progressive.id = &"preview_progressive"
	progressive.enemy = walker
	progressive.kind = SpawnEvent.Kind.PROGRESSIVE
	progressive.end_time = 10.0
	progressive.progressive_batches = 3
	progressive.max_total_count = 4
	progressive.enemy_variants = [runner, runner]
	progressive.elite_chance = 0.5
	progressive.elite_enemy = tank
	progressive.random_delay = 20.0
	var conditional := SpawnEvent.new()
	conditional.id = &"preview_conditional"
	conditional.kind = SpawnEvent.Kind.CONDITIONAL
	conditional.condition = SpawnEvent.Condition.GROUP_DESTROYED
	conditional.condition_event_id = interval.id
	conditional.enemy = runner
	conditional.end_time = 10.0
	conditional.count = 2
	var too_early := conditional.duplicate() as SpawnEvent
	too_early.id = &"preview_expired"
	too_early.condition_event_id = progressive.id
	too_early.end_time = 1.0
	var wave := WaveData.new()
	wave.id = &"preview_wave"
	wave.spawn_duration = 10.0
	wave.max_alive_enemies = 1
	wave.events = [interval, progressive, conditional, too_early]
	var preview := Preview.summarize(wave)
	var counts: Dictionary = {}
	for row: Dictionary in preview.rows:
		counts[row.enemy.id] = row.count
	check.call(preview.total == Vector2i(8, 10), "U01 preview counts capped batches and possible triggers independently of delay and the alive limit")
	check.call(counts == {walker.id: Vector2i(4, 4), runner.id: Vector2i(0, 6), tank.id: Vector2i(0, 4)}, "U01 preview merges enemy types and bounds mutually exclusive variants")
	progressive.elite_chance = 1.0
	preview = Preview.summarize(wave)
	counts.clear()
	for row: Dictionary in preview.rows:
		counts[row.enemy.id] = row.count
	check.call(counts == {walker.id: Vector2i(4, 4), tank.id: Vector2i(4, 4), runner.id: Vector2i(0, 2)}, "U01 preview treats guaranteed elite replacements as the only template for their slots")
