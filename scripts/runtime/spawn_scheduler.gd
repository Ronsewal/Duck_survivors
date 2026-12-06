class_name SpawnScheduler
extends Node
## Uses the session clock; scheduled units survive both the deadline and alive cap.

signal spawned(enemy: EnemyController, source: Dictionary)
signal blocked(reason: String)
## UI can subscribe without making boss death a session completion condition.
signal warning(kind: StringName, details: Dictionary)

var session: SessionController
var spawn_actor: Callable
## (event, runtime enemy data, RNG, wait seconds) -> world position or Vector2.INF.
var choose_position: Callable
var rng := RandomNumberGenerator.new()
var wave_data: WaveData
var queue: Array[Dictionary] = []
var records: Array[Dictionary] = []
var last_error: String = ""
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
		if event != null and event.kind not in [SpawnEvent.Kind.INTERVAL, SpawnEvent.Kind.BURST, SpawnEvent.Kind.SINGLE]:
			errors.append("Event %s requires the W03 scheduler" % event.id)
	if not errors.is_empty():
		_report("; ".join(errors))
		return false
	var probe := RandomNumberGenerator.new()
	probe.seed = config.seed
	for event: SpawnEvent in config.events:
		var point: Vector2 = choose_position.call(event, event.enemy, probe, 0.0)
		if not point.is_finite():
			_report("Invalid level: no admissible off-camera position for event %s" % event.id)
			return false
	last_error = ""
	return true


func begin_wave(_number: int, config: WaveData) -> void:
	wave_data = config
	queue.clear()
	records.clear()
	_states.clear()
	_clock = 0
	last_error = ""
	rng.seed = config.seed
	for event: SpawnEvent in config.events:
		_states.append({"event": event, "tick": 0, "scheduled": 0})
		warning.emit(&"direction", {"event_id": event.id, "group": event.spawn_group, "boss": event.enemy is BossData})


func status() -> Dictionary:
	var complete: bool = wave_data != null
	for state: Dictionary in _states:
		var event: SpawnEvent = state.event
		if event.kind not in [SpawnEvent.Kind.INTERVAL, SpawnEvent.Kind.BURST, SpawnEvent.Kind.SINGLE] or state.scheduled < event.planned_count():
			complete = false
	return {"events_complete": complete, "queue_empty": queue.is_empty()}


func _physics_process(delta: float) -> void:
	if session == null or get_tree().paused or session.phase not in [SessionController.Phase.NIGHT, SessionController.Phase.CLEANUP] or wave_data == null or not is_finite(delta) or delta < 0:
		return
	_clock += delta
	# Session updates first, including the final deadline, so no boundary tick is lost.
	for state: Dictionary in _states:
		var event: SpawnEvent = state.event
		if event.kind not in [SpawnEvent.Kind.INTERVAL, SpawnEvent.Kind.BURST, SpawnEvent.Kind.SINGLE]:
			_report("Unsupported event kind: %s" % event.id)
			continue
		while state.scheduled < event.planned_count():
			var due: float = event.start_time + state.tick * event.interval
			if due > session.elapsed + 0.000000001:
				break
			var amount := mini(event.count, event.planned_count() - int(state.scheduled))
			for unit: int in amount:
				queue.append({"event": event, "due": due, "queued_at": _clock, "ordinal": state.scheduled + unit})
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
		var event: SpawnEvent = entry.event
		var data := runtime_data(event)
		var point: Vector2 = choose_position.call(event, data, rng, _clock - float(entry.queued_at))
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
		var source := {"wave_id": wave_data.id, "event_id": event.id, "group": event.spawn_group, "enemy_id": event.enemy.id, "ordinal": entry.ordinal, "scheduled_time": entry.due, "spawn_time": _clock, "position": point, "xp": data.loot.experience_amount}
		enemy.spawn_source = source.duplicate()
		records.append(source)
		if data is BossData:
			warning.emit(&"boss_arrived", source.duplicate())
		spawned.emit(enemy, source.duplicate())
	if queue.is_empty() and status().events_complete:
		last_error = ""


func runtime_data(event: SpawnEvent) -> EnemyData:
	var data := event.enemy.duplicate(false) as EnemyData
	# External .tres references remain shared under ordinary Resource duplication.
	data.attack = event.enemy.attack.duplicate(true) as AttackData
	data.loot = event.enemy.loot.duplicate(true) as LootTable
	data.max_health = event.health_override if event.health_override >= 0 else data.max_health * wave_data.health_multiplier
	data.movement_speed = event.speed_override if event.speed_override >= 0 else data.movement_speed * wave_data.speed_multiplier
	data.attack.damage = event.damage_override if event.damage_override >= 0 else data.attack.damage * wave_data.damage_multiplier
	if data is BossData:
		var boss := data as BossData
		boss.second_attack = (event.enemy as BossData).second_attack.duplicate(true) as AttackData
		boss.second_attack.damage = event.damage_override if event.damage_override >= 0 else boss.second_attack.damage * wave_data.damage_multiplier
	data.contact_damage = event.damage_override if event.damage_override >= 0 else data.contact_damage * wave_data.damage_multiplier
	data.loot.experience_amount = int(floor(event.xp_override if event.xp_override >= 0 else data.loot.experience_amount * wave_data.xp_multiplier))
	return data


func _report(reason: String) -> void:
	if last_error != reason:
		last_error = reason
		blocked.emit(reason)
