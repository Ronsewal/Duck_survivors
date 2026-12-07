extends RefCounted


## Counts scheduled enemies by template ID across possible random and conditional outcomes.
## Each row is {enemy: EnemyData, count: Vector2i(minimum, maximum)}.
static func summarize(wave: WaveData) -> Dictionary:
	var total := Vector2i.ZERO
	var rows: Array[Dictionary] = []
	if wave == null or not is_finite(wave.spawn_duration) or wave.spawn_duration <= 0:
		return {"total": total, "rows": rows}
	var events: Dictionary[StringName, SpawnEvent] = {}
	var counts: Dictionary[StringName, int] = {}
	for event: SpawnEvent in wave.events:
		if event == null or event.end_time > wave.spawn_duration or not event.validate().is_empty():
			continue
		events[event.id] = event
		counts[event.id] = event.planned_count()
	var earliest_completion: Dictionary[StringName, float] = {}
	var rows_by_id: Dictionary[StringName, Dictionary] = {}
	for event: SpawnEvent in events.values():
		var planned := counts[event.id]
		if not is_finite(_earliest_completion(event, events, counts, earliest_completion)):
			continue
		var candidates := _possible_enemies(event)
		var minimum := 0 if event.kind == SpawnEvent.Kind.CONDITIONAL else planned
		total += Vector2i(minimum, planned)
		for enemy: EnemyData in candidates.values():
			if not rows_by_id.has(enemy.id):
				var row := {"enemy": enemy, "count": Vector2i.ZERO}
				rows_by_id[enemy.id] = row
				rows.append(row)
			rows_by_id[enemy.id].count += Vector2i(minimum if candidates.size() == 1 else 0, planned)
	return {"total": total, "rows": rows}


static func _possible_enemies(event: SpawnEvent) -> Dictionary[StringName, EnemyData]:
	var candidates: Dictionary[StringName, EnemyData] = {}
	# A modifier alone keeps the chosen template ID. A replacement can change it.
	if event.elite_chance < 1.0 or event.elite_enemy == null:
		if event.enemy_variants.is_empty():
			candidates[event.enemy.id] = event.enemy
		else:
			for enemy: EnemyData in event.enemy_variants:
				candidates[enemy.id] = enemy
	if event.elite_chance > 0 and event.elite_enemy != null:
		candidates[event.elite_enemy.id] = event.elite_enemy
	return candidates


## This optimistic time only rules out triggers whose dependency cannot finish scheduling
## by the deadline. Combat, placement, and random delays can postpone it further.
static func _earliest_completion(event: SpawnEvent, events: Dictionary[StringName, SpawnEvent], counts: Dictionary[StringName, int], timings: Dictionary[StringName, float]) -> float:
	if timings.has(event.id):
		return timings[event.id]
	timings[event.id] = INF
	if counts[event.id] <= 0:
		return INF
	var completion := event.start_time
	match event.kind:
		SpawnEvent.Kind.PROGRESSIVE:
			completion = event.batches().back().due
		SpawnEvent.Kind.INTERVAL, SpawnEvent.Kind.BURST:
			@warning_ignore("integer_division")
			var last_tick := (counts[event.id] - 1) / event.count
			completion += last_tick * event.interval
		SpawnEvent.Kind.CONDITIONAL:
			var dependency := events.get(event.condition_event_id) as SpawnEvent
			if dependency == null:
				return INF
			completion = maxf(completion, _earliest_completion(dependency, events, counts, timings))
			if completion > event.end_time + 0.000000001:
				return INF
	timings[event.id] = completion
	return completion
