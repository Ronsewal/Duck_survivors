class_name SessionController
extends Node
## Session authority. The scheduler supplies completion status for the current wave.

enum Phase { DAY, NIGHT, CLEANUP, WAVE_COMPLETE, VICTORY, DEFEAT }

signal phase_changed(phase: Phase)
signal wave_started(wave: int, data: WaveData)
signal wave_completed(wave: int)
signal ended(victory: bool)

var phase: Phase = Phase.DAY
var wave: int = 1
var elapsed: float = 0.0
var construction: ConstructionService
var registry: TargetRegistry
var sequence: WaveSequenceData
var last_wave: int = 0
## Returns {events_complete: bool, queue_empty: bool}. Missing data blocks completion.
var scheduler_status: Callable
## Optional scheduler/map validation. An invalid wave must remain in preparation.
var wave_validation: Callable
var _transitioning: bool = false
var _completion_queued: bool = false
var _paid: bool = false


func configure(service: ConstructionService, targets: TargetRegistry, first: int = 1, last: int = 0) -> void:
	construction = service
	registry = targets
	sequence = service.map.data.wave_sequence
	if sequence != null and not sequence.waves.is_empty():
		wave = clampi(first, 1, sequence.waves.size())
		last_wave = sequence.final_wave_from(wave) if last == 0 else clampi(last, wave, sequence.waves.size())
	# Run after combat so a lethal HQ hit in the final tick wins over completion.
	process_physics_priority = 100
	for slot: BuildingSlot in service.slots:
		if slot.building.is_headquarters():
			slot.destroyed.connect(_hq_destroyed)
	construction.set_wave(wave)
	construction.set_phase(ConstructionService.Phase.DAY)
	phase_changed.emit(phase)


func start_wave() -> bool:
	if construction == null or phase != Phase.DAY or _transitioning or get_tree().paused:
		return false
	if sequence == null or wave > last_wave or not _hq_alive():
		return false
	if construction.player.life_state != PlayerController.LifeState.ALIVE:
		return false
	if wave_validation.is_valid() and not wave_validation.call(sequence.waves[wave - 1]):
		return false
	_transitioning = true
	var started := construction.set_phase(ConstructionService.Phase.NIGHT)
	if not started or phase == Phase.DEFEAT:
		_transitioning = false
		return false
	elapsed = 0.0
	_paid = false
	_set_phase(Phase.NIGHT)
	if phase == Phase.NIGHT:
		wave_started.emit(wave, sequence.waves[wave - 1])
	_transitioning = false
	return phase == Phase.NIGHT


func _physics_process(delta: float) -> void:
	if construction == null or get_tree().paused or not is_finite(delta) or delta < 0:
		return
	if phase in [Phase.VICTORY, Phase.DEFEAT]:
		return
	if phase == Phase.DAY and construction.headquarters_to_build() != null:
		return
	if not _hq_alive():
		defeat()
		return
	if phase == Phase.WAVE_COMPLETE:
		_finish_completion()
		return
	if phase not in [Phase.NIGHT, Phase.CLEANUP]:
		return
	if phase == Phase.NIGHT:
		elapsed = minf(elapsed + delta, sequence.waves[wave - 1].spawn_duration)
		if elapsed >= sequence.waves[wave - 1].spawn_duration:
			construction.set_phase(ConstructionService.Phase.CLEANUP)
			if phase == Phase.DEFEAT:
				return
			_set_phase(Phase.CLEANUP)
	if _can_complete() and not _completion_queued:
		_completion_queued = true
		_commit_completion.call_deferred()


func _can_complete() -> bool:
	if not scheduler_status.is_valid():
		return false
	var status: Dictionary = scheduler_status.call()
	return status.get("events_complete", false) and status.get("queue_empty", false) and registry.living_count(HealthComponent.Category.ENEMY, HealthComponent.Team.ENEMY) == 0


func _commit_completion() -> void:
	_completion_queued = false
	if get_tree().paused or phase not in [Phase.NIGHT, Phase.CLEANUP] or not _can_complete():
		return
	if not _hq_alive():
		defeat()
		return
	_set_phase(Phase.WAVE_COMPLETE)
	if phase == Phase.WAVE_COMPLETE:
		_finish_completion()


func _finish_completion() -> void:
	if _transitioning or get_tree().paused:
		return
	if not _hq_alive():
		defeat()
		return
	_transitioning = true
	if not _paid:
		_paid = construction.complete_wave(wave, sequence.waves[wave - 1].reward_override)
	if not _paid or phase == Phase.DEFEAT:
		_transitioning = false
		return
	# Ordinary buildings have now been repaired. Never revive into their footprint.
	var player := construction.player
	if player.life_state == PlayerController.LifeState.GHOST:
		var point := NightPlacement.nearest_free_position(construction.map, player, construction.slots)
		if not point.is_finite():
			_transitioning = false
			return
		player.global_position = point
		if not player.try_revive():
			_transitioning = false
			return
	if phase == Phase.DEFEAT or not _hq_alive():
		_transitioning = false
		return
	player.health.restore_full()
	if phase == Phase.DEFEAT or not _hq_alive():
		_transitioning = false
		return
	wave_completed.emit(wave)
	if phase != Phase.DEFEAT and _hq_alive():
		if wave == last_wave:
			construction.set_phase(ConstructionService.Phase.ENDED)
			_set_phase(Phase.VICTORY)
			if phase == Phase.VICTORY:
				ended.emit(true)
		else:
			wave += 1
			construction.set_wave(wave)
			if phase != Phase.DEFEAT:
				_set_phase(Phase.DAY)
	_transitioning = false


func _hq_alive() -> bool:
	for slot: BuildingSlot in construction.slots:
		if slot.building.is_headquarters():
			return slot.is_built() and slot.health.is_alive()
	return false


func _hq_destroyed(_slot: BuildingSlot, _event: DamageEvent) -> void:
	defeat()


func defeat() -> void:
	if phase in [Phase.DEFEAT, Phase.VICTORY]:
		return
	construction.set_phase(ConstructionService.Phase.ENDED)
	_set_phase(Phase.DEFEAT)
	ended.emit(false)


func _set_phase(value: Phase) -> void:
	phase = value
	phase_changed.emit(phase)
