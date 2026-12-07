extends Node
## Session statistics collected from the same events that drive gameplay.

var _level: Node2D
var _combat_seconds: float = 0.0
var _first_wave: int = 0
var _waves_completed: int = 0
var _player_deaths: int = 0
var _buildings: Dictionary[int, Dictionary] = {}
var _damage_sources: Dictionary[String, Dictionary] = {}
var _final_summary: Dictionary = {}


func configure(level: Node2D) -> void:
	_level = level
	# Count the combat tick before weapons can end the session by destroying HQ.
	process_physics_priority = -101
	var slots: Array[BuildingSlot] = level.construction.slots
	var building_totals: Dictionary[StringName, int] = {}
	for slot: BuildingSlot in slots:
		var building_id := slot.building.id
		building_totals[building_id] = building_totals.get(building_id, 0) + 1
	var building_numbers: Dictionary[StringName, int] = {}
	for slot: BuildingSlot in slots:
		var building_id := slot.building.id
		var number: int = building_numbers.get(building_id, 0) + 1
		building_numbers[building_id] = number
		_buildings[slot.health.get_instance_id()] = {"slot_id": slot.slot_id, "name": slot.building.display_name,
			"number": number if building_totals[building_id] > 1 else 0}
	level.enemy_created.connect(_watch_enemy)
	level.player.life_state_changed.connect(_record_player_death)
	level.session.wave_started.connect(_record_started_wave)
	level.session.wave_completed.connect(_record_completed_wave)
	level.session.ended.connect(_finish)


func _physics_process(delta: float) -> void:
	if not get_tree().paused and _level.session.phase in [SessionController.Phase.NIGHT, SessionController.Phase.CLEANUP]:
		_combat_seconds += delta


func _watch_enemy(enemy: EnemyController) -> void:
	enemy.health.damaged.connect(_record_damage)


func _record_damage(event: DamageEvent, amount: float, _critical: bool) -> void:
	if amount <= 0.0 or event.source_team != HealthComponent.Team.ALLY or not _final_summary.is_empty():
		return
	if event.source_contributions.is_empty():
		_add_damage(event, amount)
	else:
		for source: DamageEvent in event.source_contributions:
			_add_damage(source, amount * (source.damage / event.damage))


func _add_damage(event: DamageEvent, amount: float) -> void:
	var key := event.source_key()
	if not _damage_sources.has(key):
		var building: Dictionary = _buildings.get(event.source_instance_id, {})
		var ability_name := event.source_display_name
		if ability_name.is_empty() and event.source_id != &"unknown":
			ability_name = String(event.source_id)
		_damage_sources[key] = {"ability_id": event.source_id, "ability_name": ability_name,
			"slot_id": building.get("slot_id", &""), "building_name": building.get("name", ""),
			"building_number": building.get("number", 0), "amount": 0.0}
	_damage_sources[key].amount += amount


func _record_player_death(ghost: bool) -> void:
	if ghost:
		_player_deaths += 1


func _record_started_wave(wave: int, _data: WaveData) -> void:
	if _first_wave == 0:
		_first_wave = wave


func _record_completed_wave(_wave: int) -> void:
	_waves_completed += 1


func _finish(_victory: bool) -> void:
	_final_summary = _collect()


func summary() -> Dictionary:
	if not _final_summary.is_empty():
		return _final_summary.duplicate(true)
	return _collect()


func _collect() -> Dictionary:
	var coins_earned := 0
	for payment: Dictionary in _level.construction.economy.settlements():
		coins_earned += int(payment.actual_production) + int(payment.reward)
	var sources := _damage_sources.values().duplicate(true)
	sources.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.amount > b.amount)
	var session: SessionController = _level.session
	var first_wave := _first_wave if _first_wave != 0 else session.wave
	return {"waves_completed": _waves_completed, "waves_total": session.last_wave - first_wave + 1,
		"combat_seconds": _combat_seconds, "kills": _level.kills, "player_level": _level.experience.level,
		"coins_earned": coins_earned, "player_deaths": _player_deaths, "damage_sources": sources}
