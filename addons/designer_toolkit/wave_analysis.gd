@tool
extends RefCounted

const METRICS: Array[StringName] = [&"count", &"hp", &"xp", &"dps"]


static func analyze(wave: WaveData, bucket_count: int = 24) -> Dictionary:
	var totals := _empty_metrics()
	var output := {"totals": totals, "rows": [], "groups": {}, "composition": {}, "buckets": []}
	if wave == null or not is_finite(wave.spawn_duration) or wave.spawn_duration <= 0:
		return output
	var bucket_width := wave.spawn_duration / maxi(1, bucket_count)
	for index: int in maxi(1, bucket_count):
		output.buckets.append({"time": index * bucket_width, "count": Vector3.ZERO, "hp": Vector3.ZERO})
	for event: SpawnEvent in wave.events:
		if event == null or not event.validate().is_empty():
			continue
		var planned := event.planned_count()
		if planned <= 0:
			continue
		var row := _empty_metrics()
		var variants := _variants(wave, event)
		if variants.is_empty():
			continue
		row[&"count"] = Vector3.ONE * planned
		for metric: StringName in [&"hp", &"xp", &"dps"]:
			row[metric] = _range(variants, metric) * planned
		if event.kind == SpawnEvent.Kind.CONDITIONAL:
			for metric: StringName in METRICS:
				row[metric] = Vector3(0, row[metric].y, row[metric].z)
		for metric: StringName in METRICS:
			totals[metric] += row[metric]
		row["event"] = event
		output.rows.append(row)
		output.groups[event.spawn_group] = output.groups.get(event.spawn_group, Vector3.ZERO) + row[&"count"]
		for variant: Dictionary in variants:
			var enemy_id: StringName = variant.id
			output.composition[enemy_id] = output.composition.get(enemy_id, 0.0) + planned * variant.weight
		_fill_buckets(output.buckets, event, row, bucket_width, planned)
	output["hp_per_second"] = totals[&"hp"] / wave.spawn_duration
	return output


static func forecast(player: PlayerData, accumulated_xp: Vector3, collection: float) -> Vector3i:
	if player == null or player.experience == null or not player.experience.validate().is_empty():
		return Vector3i.ZERO
	var levels := Vector3i.ZERO
	for index: int in 3:
		var progress := ExperienceProgress.new(player.experience)
		progress.add_experience(accumulated_xp[index] * clampf(collection, 0, 1) * player.experience_multiplier)
		levels[index] = progress.level
	return levels


static func validate_in_map(wave: WaveData, map: LevelMap) -> PackedStringArray:
	var errors := PackedStringArray()
	if wave == null:
		return errors
	errors = DataCatalog.validate([wave])
	if map == null:
		return errors
	var groups: Dictionary[StringName, bool] = {}
	for region: SpawnRegion in map.find_children("*", "SpawnRegion", true, false):
		groups[region.spawn_group] = true
	for event: SpawnEvent in wave.events:
		if event != null and not groups.has(event.spawn_group):
			errors.append("%s: no spawn group %s on %s" % [event.id, event.spawn_group, map.name])
	return errors


static func _empty_metrics() -> Dictionary:
	return {&"count": Vector3.ZERO, &"hp": Vector3.ZERO, &"xp": Vector3.ZERO, &"dps": Vector3.ZERO}


static func _variants(wave: WaveData, event: SpawnEvent) -> Array[Dictionary]:
	var candidates: Array[EnemyData] = event.enemy_variants.duplicate()
	if candidates.is_empty():
		candidates.append(event.enemy)
	var variants: Array[Dictionary] = []
	for template: EnemyData in candidates:
		if event.elite_chance < 1.0:
			var normal := _variant(wave, event, template, false, (1.0 - event.elite_chance) / candidates.size())
			if not normal.is_empty():
				variants.append(normal)
		if event.elite_chance > 0:
			var elite := _variant(wave, event, event.elite_enemy if event.elite_enemy != null else template, true, event.elite_chance / candidates.size())
			if not elite.is_empty():
				variants.append(elite)
	return variants


static func _variant(wave: WaveData, event: SpawnEvent, template: EnemyData, elite: bool, weight: float) -> Dictionary:
	if template == null or not template.validate().is_empty():
		return {}
	var data := SpawnScheduler.resolve_runtime_data(wave, event, template, elite)
	var attacks: Array[AttackData] = [data.attack]
	if data is BossData:
		attacks.append(data.second_attack)
		for phase: BossPhaseData in data.additional_phases:
			attacks.append(phase.attack)
	var attack_dps := 0.0
	for attack: AttackData in attacks:
		var hits := attack.projectile_count if attack.kind == AttackData.Kind.RANGED else 1
		var cycle := attack.windup + attack.recovery
		if attack.kind == AttackData.Kind.CHARGE:
			cycle += attack.dash_duration()
		cycle = maxf(attack.cooldown, cycle)
		if cycle > 0:
			attack_dps = maxf(attack_dps, attack.damage * hits / cycle)
	if data.contact_damage_enabled and data.contact_interval > 0:
		attack_dps += data.contact_damage / data.contact_interval
	var xp := float(data.loot.experience_amount)
	var chance := data.loot.experience_chance
	return {"id": data.id, "weight": weight, &"hp": Vector3.ONE * data.max_health,
		&"xp": Vector3(xp if chance >= 1 else 0.0, xp * chance, xp if chance > 0 else 0.0),
		&"dps": Vector3.ONE * attack_dps}


static func _range(variants: Array[Dictionary], metric: StringName) -> Vector3:
	var values := Vector3(INF, 0.0, 0.0)
	for variant: Dictionary in variants:
		var range_value: Vector3 = variant[metric]
		values.x = minf(values.x, range_value.x)
		values.y += range_value.y * float(variant.weight)
		values.z = maxf(values.z, range_value.z)
	return values


static func _fill_buckets(buckets: Array, event: SpawnEvent, row: Dictionary, width: float, planned: int) -> void:
	var nominal := _schedule_buckets(event, width, buckets.size(), planned)
	var uncertain := event.kind == SpawnEvent.Kind.CONDITIONAL or event.random_delay > 0
	var hp_per_unit: Vector3 = row[&"hp"] / planned
	for index: int in buckets.size():
		var count := float(nominal[index])
		var bounds := Vector3.ONE * count
		if uncertain:
			var first := clampi(floori((buckets[index].time - event.random_delay) / width), 0, buckets.size() - 1)
			var possible := 0
			for source: int in range(first, index + 1):
				possible += nominal[source]
			if event.kind == SpawnEvent.Kind.CONDITIONAL and buckets[index].time <= event.end_time + event.random_delay and buckets[index].time + width > event.start_time:
				possible = planned
			bounds = Vector3(0.0, count, possible)
		buckets[index].count += bounds
		buckets[index].hp += bounds * hp_per_unit


static func _schedule_buckets(event: SpawnEvent, width: float, count: int, planned: int) -> PackedInt64Array:
	var buckets := PackedInt64Array()
	buckets.resize(count)
	match event.kind:
		SpawnEvent.Kind.PROGRESSIVE:
			for batch: Dictionary in event.batches():
				buckets[clampi(floori(batch.due / width), 0, count - 1)] += int(batch.count)
		SpawnEvent.Kind.SINGLE, SpawnEvent.Kind.CONDITIONAL:
			buckets[clampi(floori(event.start_time / width), 0, count - 1)] = planned
		_:
			var previous := 0
			for index: int in count:
				var elapsed := (index + 1) * width - event.start_time
				var cumulative := mini(planned, maxi(0, ceili(elapsed / event.interval - 0.000000001)) * event.count)
				if index == count - 1:
					cumulative = planned
				buckets[index] = cumulative - previous
				previous = cumulative
	return buckets
