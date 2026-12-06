class_name ConstructionService
extends Node
## Authoritative construction commands. W01 will drive the phase/wave setters.

enum Phase { DAY, NIGHT, CLEANUP, ENDED }

signal changed

var wallet: CoinWallet
var player: PlayerController
var map: LevelMap
var phase: Phase = Phase.DAY
var wave: int = 1
var slots: Array[BuildingSlot] = []
var _busy: bool = false


func configure(level_map: LevelMap, actor: PlayerController) -> void:
	map = level_map
	player = actor
	wallet = CoinWallet.new(map.data.economy.starting_coins)
	for slot: BuildingSlot in map.find_children("*", "BuildingSlot", true, false):
		slots.append(slot)


func set_phase(value: Phase) -> void:
	if phase == Phase.ENDED:
		return
	phase = value
	changed.emit()


func set_wave(value: int) -> void:
	wave = maxi(1, value)
	changed.emit()


func interaction_error(slot: BuildingSlot) -> StringName:
	if _busy:
		return &"BUILD_BUSY"
	if not is_instance_valid(slot) or slot not in slots or not slot.is_inside_tree() or slot.building == null or slot.health == null:
		return &"BUILD_INVALID_SLOT"
	if phase != Phase.DAY:
		return &"BUILD_DAY_ONLY"
	if get_tree().paused:
		return &"BUILD_PAUSED"
	if not is_instance_valid(player) or player.life_state != PlayerController.LifeState.ALIVE or not player.health.is_alive():
		return &"BUILD_ALIVE_ONLY"
	if slot.distance_to(player.global_position) > map.data.building_interaction_distance:
		return &"BUILD_TOO_FAR"
	if wave < slot.unlock_wave:
		return &"BUILD_LOCKED"
	return &""


func build_error(slot: BuildingSlot) -> StringName:
	var error: StringName = interaction_error(slot)
	if not error.is_empty():
		return error
	if slot.runtime_state != BuildingSlot.InitialState.EMPTY:
		return &"BUILD_OCCUPIED"
	if not slot.building.validate().is_empty():
		return &"BUILD_INVALID_SLOT"
	if not wallet.can_afford(slot.building.construction_cost):
		return &"BUILD_NO_COINS"
	if slot.building.blocks_movement and not placement_is_free(slot):
		return &"BUILD_BLOCKED"
	return &""


func sell_error(slot: BuildingSlot) -> StringName:
	var error: StringName = interaction_error(slot)
	if not error.is_empty():
		return error
	if slot.building.is_headquarters():
		return &"BUILD_HQ_NO_SELL"
	if slot.runtime_state == BuildingSlot.InitialState.EMPTY:
		return &"BUILD_EMPTY"
	return &""


func build(slot: BuildingSlot, expected_revision: int) -> StringName:
	var error: StringName = build_error(slot)
	if not error.is_empty():
		return error
	if expected_revision != slot.transaction_revision:
		return &"BUILD_STALE"
	_busy = true
	var cost: int = slot.building.construction_cost
	var committed: bool = wallet.exchange(-cost, slot._construct.bind(cost))
	_busy = false
	changed.emit()
	return &"" if committed else &"BUILD_BUSY"


func sell(slot: BuildingSlot, expected_revision: int) -> StringName:
	var error: StringName = sell_error(slot)
	if not error.is_empty():
		return error
	if expected_revision != slot.transaction_revision:
		return &"BUILD_STALE"
	_busy = true
	var committed: bool = wallet.exchange(slot.invested_coins, slot._sell)
	_busy = false
	changed.emit()
	return &"" if committed else &"BUILD_BUSY"


func placement_is_free(slot: BuildingSlot) -> bool:
	var query := PhysicsShapeQueryParameters2D.new()
	var shape := RectangleShape2D.new()
	shape.size = slot.building.footprint
	query.shape = shape
	query.transform = slot.global_transform
	query.collision_mask = 1 | 2 | 4 | 64
	query.exclude = [slot.physics_body.get_rid()]
	return map.get_world_2d().direct_space_state.intersect_shape(query, 1).is_empty()
