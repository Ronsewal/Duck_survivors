class_name EconomyService
extends Node
## Session-local, atomic Wave Complete payments. No periodic production.
## W01 supplies Wave Complete only after all events, queues and enemies finish.

signal settled(wave: int)

const MAX_COINS: int = 9223372036854775807

var construction: ConstructionService
var _payments: Dictionary[int, Dictionary] = {}
var _uptime: Dictionary[StringName, float] = {}
var _duration: float = 0.0
var _tracking_wave: int = 0
var _busy: bool = false


func configure(service: ConstructionService) -> void:
	construction = service


func begin_night() -> void:
	if _tracking_wave == construction.wave:
		return
	_tracking_wave = construction.wave
	_duration = 0.0
	_uptime.clear()


func _physics_process(delta: float) -> void:
	if construction == null or get_tree().paused or not is_finite(delta) or delta <= 0:
		return
	if construction.phase not in [ConstructionService.Phase.NIGHT, ConstructionService.Phase.CLEANUP] or _payments.has(construction.wave):
		return
	begin_night()
	_duration += delta
	for slot: BuildingSlot in construction.slots:
		if slot.module_host != null and slot.module_host.is_active(BuildingData.Module.PRODUCTION):
			_uptime[slot.slot_id] = _uptime.get(slot.slot_id, 0.0) + delta


func _potential(slot: BuildingSlot) -> int:
	if slot.runtime_state == BuildingSlot.InitialState.EMPTY or slot.effective_building == null:
		return 0
	if BuildingData.Module.PRODUCTION not in slot.effective_building.modules:
		return 0
	return slot.effective_building.production_per_night


func forecast() -> int:
	# Owned ruins will be repaired for the next night. Empty/sold slots stay empty.
	var total: int = 0
	for slot: BuildingSlot in construction.slots:
		total += mini(_potential(slot), MAX_COINS - total)
	return total


func forecast_reward() -> int:
	var next_wave: int = construction.wave if construction.phase == ConstructionService.Phase.DAY else construction.wave + 1
	return wave_reward(next_wave)


func wave_reward(wave_number: int = 0) -> int:
	if wave_number == 0:
		wave_number = construction.wave
	var sequence := construction.map.data.wave_sequence
	if sequence != null and wave_number > 0 and wave_number <= sequence.waves.size():
		var config: WaveData = sequence.waves[wave_number - 1]
		if config != null and config.reward_override >= 0:
			return config.reward_override
	return construction.map.data.economy.wave_reward


func settle_wave(wave: int, reward_override: int = -1) -> bool:
	if _busy or wave != construction.wave or wave <= 0 or _payments.has(wave) or get_tree().paused:
		return false
	if construction.phase not in [ConstructionService.Phase.NIGHT, ConstructionService.Phase.CLEANUP] or reward_override < -1:
		return false
	for slot: BuildingSlot in construction.slots:
		if slot.building.is_headquarters() and not slot.is_built():
			return false
	var reward: int = wave_reward() if reward_override == -1 else reward_override
	if reward < 0:
		return false
	begin_night()
	var actual: int = 0
	var potential: int = 0
	var sources: Array[Dictionary] = []
	for slot: BuildingSlot in construction.slots:
		var amount: int = _potential(slot)
		if amount > MAX_COINS - potential:
			return false
		potential += amount
		var paid: int = amount if slot.is_built() and slot.health.is_alive() else 0
		actual += paid
		if amount > 0:
			sources.append({"slot_id": slot.slot_id, "building_id": slot.building.id,
				"state": slot.runtime_state, "potential": amount, "actual": paid,
				"uptime": _uptime.get(slot.slot_id, 0.0)})
	if reward > MAX_COINS - actual:
		return false
	var snapshot: Dictionary = {"wave": wave, "actual_production": actual,
		"potential_production": potential, "lost_production": potential - actual,
		"reward": reward, "sources": sources, "duration": _duration}
	_busy = true
	# Mark the wave inside the wallet commit, before any balance listener runs.
	var committed := construction.wallet.exchange(actual + reward,
		func() -> void: _payments[wave] = snapshot,
		&"wave_income", StringName(str(wave)))
	if committed:
		settled.emit(wave)
	_busy = false
	return committed


func settlements() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for payment: Dictionary in _payments.values():
		result.append(payment.duplicate(true))
	return result


func report() -> Dictionary:
	var result: Dictionary = {"starting_balance": construction.wallet.starting_balance,
		"ending_balance": construction.wallet.balance, "construction_expenses": 0,
		"upgrade_expenses": 0, "refunds": 0, "actual_production": 0,
		"potential_production": 0, "lost_production": 0, "wave_rewards": 0,
		"adjustments": 0, "total_base_value": 0}
	for transaction: Dictionary in construction.wallet.transactions():
		match transaction.category:
			&"construction": result.construction_expenses -= transaction.delta
			&"upgrade": result.upgrade_expenses -= transaction.delta
			&"refund": result.refunds += transaction.delta
			&"wave_income": pass
			_: result.adjustments += transaction.delta
	for payment: Dictionary in _payments.values():
		result.actual_production += payment.actual_production
		result.potential_production += payment.potential_production
		result.lost_production += payment.lost_production
		result.wave_rewards += payment.reward
	for slot: BuildingSlot in construction.slots:
		result.total_base_value += slot.invested_coins
	return result
