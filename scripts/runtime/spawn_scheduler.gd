class_name SpawnScheduler
extends Node
## Uses the session clock; scheduled units survive both the deadline and alive cap.

signal spawned(enemy: EnemyController, source: Dictionary)
signal blocked(reason: String)
signal event_resolved(details: Dictionary)
## UI can subscribe without making boss death a session completion condition.
signal warning(kind: StringName, details: Dictionary)

var session: SessionController
var spawn_actor: Callable
## (event, runtime enemy data, RNG, wait seconds) -> world position or Vector2.INF.
var choose_position: Callable
var choose_formation: Callable
var rng := RandomNumberGenerator.new()
var schedule_rng := RandomNumberGenerator.new()
var seed_override: Variant = null
var wave_data: WaveData
var queue: Array[Dictionary] = []
var records: Array[Dictionary] = []
var last_error: String = ""
var event_records: Array[Dictionary] = []
var _states: Array[Dictionary] = []
var _clock: float = 0.0


func configure(controller: SessionController, factory: Callable, positions: Callable) -> void:
	session = controller
	spawn_actor = factory
	choose_position = positions
	process_physics_priority = 101
	session.wave_started.connect(begin_wave)
	session.scheduler_status = status
	session.wave_validation = validate_wave


func validate_wave(config: WaveData) -> bool:
	var errors := DataCatalog.validate([config])
	for event: SpawnEvent in config.events:
		if event != null and event.kind not in [SpawnEvent.Kind.INTERVAL, SpawnEvent.Kind.BURST, SpawnEvent.Kind.SINGLE, SpawnEvent.Kind.PROGRESSIVE, SpawnEvent.Kind.CONDITIONAL]:
			errors.append("Event %s requires the W03 scheduler" % event.id)
	if not errors.is_empty():
		_report("; ".join(errors))
		return false
	var probe := RandomNumberGenerator.new()
	probe.seed = wave_seed(config)
	for event: SpawnEvent in config.events:
		for template: EnemyData in event.templates():
			var point: Vector2 = choose_position.call(event, template, probe, 0.0)
			if event.formation != SpawnEvent.Formation.RANDOM:
				if not choose_formation.is_valid():
					_report("Formation placement callback is required")
					return false
				var amount := mini(maxi(event.count, event.final_count) if event.kind == SpawnEvent.Kind.PROGRESSIVE else event.count, event.max_total_count)
				var offsets := event.formation_offsets(amount)
				var templates: Array[EnemyData] = []
				for index: int in amount:
					templates.append(template)
				var group := {"anchor": Vector2.INF, "offsets": offsets, "data": templates}
				point = choose_formation.call(event, template, probe, 0.0, {"formation_group": group, "formation_index": 0})
			if not point.is_finite():
				_report("Invalid level: no admissible spawn position for event %s (%s)" % [event.id, template.id])
				return false
	last_error = ""
	return true


func begin_wave(_number: int, config: WaveData) -> void:
	wave_data = config
	queue.clear()
	records.clear()
	event_records.clear()
	_states.clear()
	_clock = 0
	last_error = ""
	rng.seed = wave_seed(config)
	schedule_rng.seed = wave_seed(config)
	for event: SpawnEvent in config.events:
		_states.append({"event": event, "tick": 0, "scheduled": 0, "total": event.planned_count(), "batches": event.batches(), "cancelled": false, "triggered": false, "warned": false, "spawned": 0, "killed": 0, "health": null})
		warning.emit(&"direction", {"event_id": event.id, "group": event.spawn_group, "boss": event.warning_lead_time == 0 and event.has_boss()})


func wave_seed(config: WaveData) -> int:
	return config.seed if seed_override == null else int(seed_override) ^ int(String(config.id).hash())


func skip_remaining_spawns() -> void:
	if not OS.is_debug_build() or wave_data == null:
		return
	queue.clear()
	for state: Dictionary in _states:
		state.cancelled = true
		state.scheduled = state.total


func status() -> Dictionary:
	var complete: bool = wave_data != null
	for state: Dictionary in _states:
		var event: SpawnEvent = state.event
		if not state.cancelled and state.scheduled < int(state.total):
			complete = false
	return {"events_complete": complete, "queue_empty": queue.is_empty()}


func _physics_process(delta: float) -> void:
	if session == null or get_tree().paused or session.phase not in [SessionController.Phase.NIGHT, SessionController.Phase.CLEANUP] or wave_data == null or not is_finite(delta) or delta < 0:
		return
	_clock += delta
	# Session updates first, including the final deadline, so no boundary tick is lost.
	for state: Dictionary in _states:
		var event: SpawnEvent = state.event
		if not state.cancelled and not state.warned and event.warning_lead_time > 0 and session.elapsed + 0.000000001 >= event.start_time - event.warning_lead_time:
			state.warned = true
			warning.emit(&"incoming", {"event_id": event.id, "group": event.spawn_group, "boss": event.has_boss(), "seconds": event.warning_lead_time})
		if event.kind not in [SpawnEvent.Kind.INTERVAL, SpawnEvent.Kind.BURST, SpawnEvent.Kind.SINGLE, SpawnEvent.Kind.PROGRESSIVE, SpawnEvent.Kind.CONDITIONAL]:
			_report("Unsupported event kind: %s" % event.id)
			continue
		if event.kind == SpawnEvent.Kind.CONDITIONAL:
			_update_condition(state)
			if state.cancelled or not state.triggered:
				continue
		while state.scheduled < int(state.total):
			var batches: Array = state.batches
			var due: float = batches[state.tick].due if event.kind == SpawnEvent.Kind.PROGRESSIVE else event.start_time + state.tick * event.interval
			if event.kind == SpawnEvent.Kind.CONDITIONAL:
				due = float(state.trigger_time)
			if due > session.elapsed + 0.000000001:
				break
			var batch_count: int = batches[state.tick].count if event.kind == SpawnEvent.Kind.PROGRESSIVE else event.count
			var amount := mini(batch_count, int(state.total) - int(state.scheduled))
			var group := {"anchor": Vector2.INF, "offsets": event.formation_offsets(amount), "data": []}
			for unit: int in amount:
				var template := event.enemy
				if not event.enemy_variants.is_empty():
					template = event.enemy_variants[schedule_rng.randi_range(0, event.enemy_variants.size() - 1)]
				var elite := event.elite_chance > 0 and (schedule_rng.randf() < event.elite_chance or event.elite_chance == 1.0)
				if elite and event.elite_enemy != null:
					template = event.elite_enemy
				var delay := schedule_rng.randf_range(0, event.random_delay) if event.random_delay > 0 else 0.0
				var data := runtime_data(event, template, elite)
				group.data.append(data)
				queue.append({"formation_group": group, "formation_index": unit, "event": event, "due": due + delay, "base_due": due, "queued_at": _clock, "ordinal": state.scheduled + unit, "data": data, "elite": data.elite})
			state.scheduled += amount
			state.tick += 1
	queue.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.due < b.due)
	var living := session.registry.living_count(HealthComponent.Category.ENEMY, HealthComponent.Team.ENEMY)
	# Each queued unit gets at most one placement attempt per physics tick.
	var attempts := queue.size()
	for index: int in attempts:
		if living >= wave_data.max_alive_enemies:
			break
		var entry: Dictionary = queue.pop_front()
		if float(entry.due) > _clock + 0.000000001:
			queue.append(entry)
			continue
		var event: SpawnEvent = entry.event
		var data: EnemyData = entry.data
		var point: Vector2
		if event.formation == SpawnEvent.Formation.RANDOM:
			point = choose_position.call(event, data, rng, _clock - float(entry.queued_at))
		else:
			point = choose_formation.call(event, data, rng, _clock - float(entry.queued_at), entry)
		if not point.is_finite():
			queue.append(entry)
			_report("No admissible spawn position for event %s; unit remains queued" % event.id)
			continue
		var enemy: EnemyController = spawn_actor.call(data, point)
		if enemy == null:
			queue.append(entry)
			_report("Spawn factory rejected event %s" % event.id)
			continue
		living += 1
		var origin := _state(event.id)
		origin.spawned += 1
		origin.health = enemy.health
		enemy.health.died.connect(func(_damage: DamageEvent) -> void: origin.killed += 1)
		if data is BossData:
			enemy.health.health_changed.connect(func(current: float, maximum: float) -> void:
				if get_tree().paused or current <= 0 or maximum <= 0:
					return
				for dependent: Dictionary in _states:
					var trigger: SpawnEvent = dependent.event
					if trigger.kind == SpawnEvent.Kind.CONDITIONAL and trigger.condition == SpawnEvent.Condition.BOSS_HEALTH and trigger.condition_event_id == event.id and _clock >= trigger.start_time and _clock <= trigger.end_time and current / maximum <= trigger.boss_health_ratio:
						_trigger(dependent)
			)
		var source := {"wave_id": wave_data.id, "event_id": event.id, "group": event.spawn_group, "enemy_id": data.id, "elite": entry.elite, "base_time": entry.base_due, "ordinal": entry.ordinal, "scheduled_time": entry.due, "spawn_time": _clock, "position": point, "xp": data.loot.experience_amount}
		enemy.spawn_source = source.duplicate()
		records.append(source)
		if data is BossData and event.warning_lead_time == 0:
			warning.emit(&"boss_arrived", source.duplicate())
		spawned.emit(enemy, source.duplicate())
	if queue.is_empty() and status().events_complete:
		last_error = ""


func runtime_data(event: SpawnEvent, template: EnemyData = null, elite: bool = false) -> EnemyData:
	return resolve_runtime_data(wave_data, event, template, elite)


static func resolve_runtime_data(wave: WaveData, event: SpawnEvent, template: EnemyData = null, elite: bool = false) -> EnemyData:
	if template == null:
		template = event.enemy
	var data := template.duplicate(false) as EnemyData
	data.elite = data.elite or elite
	var modifier := event.elite_modifier if elite else null
	var health_multiplier := wave.health_multiplier
	var speed_multiplier := wave.speed_multiplier
	var damage_multiplier := wave.damage_multiplier
	var xp_multiplier := wave.xp_multiplier
	if modifier != null:
		health_multiplier *= modifier.health_multiplier
		speed_multiplier *= modifier.movement_speed_multiplier
		damage_multiplier *= modifier.damage_multiplier
		xp_multiplier *= modifier.experience_multiplier
	# External .tres references remain shared under ordinary Resource duplication.
	data.attack = _scaled_attack(template.attack, damage_multiplier, event.damage_override)
	data.loot = template.loot.duplicate(true) as LootTable
	data.max_health = event.health_override if event.health_override >= 0 else data.max_health * health_multiplier
	data.movement_speed = event.speed_override if event.speed_override >= 0 else data.movement_speed * speed_multiplier
	if data is BossData:
		var boss := data as BossData
		var original := template as BossData
		boss.second_attack = _scaled_attack(original.second_attack, damage_multiplier, event.damage_override)
		var phases: Array[BossPhaseData] = []
		for phase: BossPhaseData in original.additional_phases:
			var copy := phase.duplicate(false) as BossPhaseData
			copy.attack = _scaled_attack(phase.attack, damage_multiplier, event.damage_override)
			phases.append(copy)
		boss.additional_phases = phases
	data.contact_damage = event.damage_override if event.damage_override >= 0 else data.contact_damage * damage_multiplier
	data.loot.experience_amount = int(floor(event.xp_override if event.xp_override >= 0 else data.loot.experience_amount * xp_multiplier))
	return data


static func _scaled_attack(template: AttackData, multiplier: float, damage_override: float) -> AttackData:
	var copy := template.duplicate(true) as AttackData
	copy.damage = damage_override if damage_override >= 0 else template.damage * multiplier
	return copy


func _report(reason: String) -> void:
	if last_error != reason:
		last_error = reason
		blocked.emit(reason)


func _state(event_id: StringName) -> Dictionary:
	for state: Dictionary in _states:
		if state.event.id == event_id:
			return state
	return {}


func _pending(event_id: StringName) -> bool:
	for entry: Dictionary in queue:
		if entry.event.id == event_id:
			return true
	return false


func _update_condition(state: Dictionary) -> void:
	if state.cancelled or state.triggered:
		return
	var event: SpawnEvent = state.event
	var dependency := _state(event.condition_event_id)
	if dependency.is_empty() or dependency.cancelled:
		_cancel(state, "dependency_cancelled_or_missing")
		return
	var finished: bool = dependency.scheduled >= dependency.total and not _pending(event.condition_event_id)
	if event.condition == SpawnEvent.Condition.BOSS_HEALTH and finished and dependency.spawned > 0 and dependency.killed >= dependency.spawned:
		_cancel(state, "boss_died_before_threshold")
		return
	if _clock >= event.start_time and _clock <= event.end_time + 0.000000001:
		if event.condition == SpawnEvent.Condition.GROUP_DESTROYED:
			if finished and dependency.spawned > 0 and dependency.killed == dependency.spawned:
				_trigger(state)
		else:
			var health: HealthComponent = dependency.health if is_instance_valid(dependency.health) else null
			if health != null and health.is_alive() and health.state.health / health.state.max_health <= event.boss_health_ratio:
				_trigger(state)
	if not state.triggered and _clock >= event.end_time:
		_cancel(state, "deadline_expired")


func _trigger(state: Dictionary) -> void:
	if state.cancelled or state.triggered:
		return
	state.triggered = true
	state.trigger_time = _clock
	_resolve(state, "triggered", "condition_met")


func _cancel(state: Dictionary, reason: String) -> void:
	state.cancelled = true
	_resolve(state, "cancelled", reason)


func _resolve(state: Dictionary, outcome: String, reason: String) -> void:
	var record := {"wave_id": wave_data.id, "event_id": state.event.id, "outcome": outcome, "reason": reason, "time": _clock}
	event_records.append(record)
	event_resolved.emit(record.duplicate())
