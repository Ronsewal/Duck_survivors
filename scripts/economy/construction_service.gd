class_name ConstructionService
extends Node
## Authoritative construction commands. W01 will drive the phase/wave setters.

enum Phase { DAY, NIGHT, CLEANUP, ENDED }

signal changed

var wallet: CoinWallet
var economy: EconomyService
var player: PlayerController
var map: LevelMap
var phase: Phase = Phase.DAY
var wave: int = 1
var slots: Array[BuildingSlot] = []
var _busy: bool = false


func configure(level_map: LevelMap, actor: PlayerController) -> void:
	map = level_map
	player = actor
	var starting_coins := map.data.starting_coins
	if starting_coins == -1:
		starting_coins = map.data.economy.starting_coins
	wallet = CoinWallet.new(starting_coins)
	for slot: BuildingSlot in map.find_children("*", "BuildingSlot", true, false):
		slots.append(slot)
	economy = EconomyService.new()
	add_child(economy)
	economy.configure(self)
	player.set_day_building_passage(phase == Phase.DAY)


func set_phase(value: Phase) -> bool:
	if (_busy and value != Phase.ENDED) or phase == Phase.ENDED:
		return false
	if phase == Phase.DAY and value in [Phase.NIGHT, Phase.CLEANUP] and player.life_state == PlayerController.LifeState.ALIVE:
		var point := NightPlacement.nearest_free_position(map, player, slots)
		if not point.is_finite():
			return false
		if not point.is_equal_approx(player.global_position):
			player.global_position = point
			player.camera.reset_smoothing()
	var entering_day: bool = value == Phase.DAY and phase != Phase.DAY
	phase = value
	if value in [Phase.NIGHT, Phase.CLEANUP]:
		economy.begin_night()
	if entering_day:
		restore_buildings()
	player.set_day_building_passage(phase == Phase.DAY)
	changed.emit()
	return true


func set_wave(value: int) -> void:
	if _busy or phase == Phase.ENDED:
		return
	wave = maxi(1, value)
	changed.emit()


func complete_wave(expected_wave: int, reward_override: int = -1) -> bool:
	# The caller validates event/queue/enemy completion. A raw set_phase is an
	# administrative sandbox operation and never counts as Wave Complete.
	if _busy:
		return false
	_busy = true
	var paid := economy.settle_wave(expected_wave, reward_override)
	_busy = false
	if not paid:
		return false
	return set_phase(Phase.DAY)


func restore_buildings() -> void:
	# Complete Wave settles before entering day and repairing ordinary buildings.
	if _busy or phase == Phase.ENDED:
		return
	for slot: BuildingSlot in slots:
		if phase == Phase.ENDED:
			return
		slot.restore()


func interaction_error(slot: BuildingSlot, distance_margin: float = 0.0) -> StringName:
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
	if slot.distance_to(player.global_position) > map.data.building_interaction_distance + distance_margin:
		return &"BUILD_TOO_FAR"
	if wave < slot.unlock_wave:
		return &"BUILD_LOCKED"
	return &""


func build_error(slot: BuildingSlot) -> StringName:
	var error: StringName = interaction_error(slot, map.data.building_interaction_close_margin)
	if not error.is_empty():
		return error
	if slot.runtime_state != BuildingSlot.InitialState.EMPTY:
		return &"BUILD_OCCUPIED"
	if not slot.building.validate().is_empty():
		return &"BUILD_INVALID_SLOT"
	if not wallet.can_afford(slot.building.construction_cost):
		return &"BUILD_NO_COINS"
	if not placement_is_free(slot):
		return &"BUILD_BLOCKED"
	return &""


func sell_error(slot: BuildingSlot) -> StringName:
	var error: StringName = interaction_error(slot, map.data.building_interaction_close_margin)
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
	var committed: bool = wallet.exchange(-cost, slot._construct.bind(cost), &"construction", slot.slot_id)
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
	var committed: bool = wallet.exchange(slot.invested_coins, slot._sell, &"refund", slot.slot_id)
	_busy = false
	changed.emit()
	return &"" if committed else &"BUILD_BUSY"


func placement_is_free(slot: BuildingSlot) -> bool:
	for other: BuildingSlot in slots:
		if other != slot and other.is_built() and not Geometry2D.intersect_polygons(slot.footprint_polygon(), other.footprint_polygon()).is_empty():
			return false
	var query := PhysicsShapeQueryParameters2D.new()
	var shape := RectangleShape2D.new()
	shape.size = slot.building.footprint
	query.shape = shape
	query.transform = slot.global_transform
	query.collision_mask = 1 | 2 | 64
	query.exclude = [slot.physics_body.get_rid()]
	return map.get_world_2d().direct_space_state.intersect_shape(query, 1).is_empty()


func upgrade_error(slot: BuildingSlot, node_id: StringName) -> StringName:
	var error := interaction_error(slot, map.data.building_interaction_close_margin)
	if not error.is_empty():
		return error
	if not slot.is_built():
		return &"UPGRADE_DESTROYED"
	var tree: UpgradeTree = slot.building.upgrades
	if tree == null or not tree.validate().is_empty():
		return &"UPGRADE_INVALID"
	var node := tree.get_node_data(node_id)
	if node == null:
		return &"UPGRADE_INVALID"
	var selected := slot.health.state.purchased_upgrades
	if selected.count(node_id) >= node.max_purchases:
		return &"UPGRADE_MAX"
	if wave < node.required_wave:
		return &"UPGRADE_REQUIREMENTS"
	for prerequisite: StringName in node.prerequisites:
		if prerequisite not in selected:
			return &"UPGRADE_REQUIREMENTS"
	for required: StringName in node.required_buildings:
		var found: bool = false
		for other: BuildingSlot in slots:
			if other.is_built() and other.building.id == required:
				found = true
		if not found:
			return &"UPGRADE_REQUIREMENTS"
	for bought: StringName in selected:
		var previous := tree.get_node_data(bought)
		if previous == null:
			return &"UPGRADE_INVALID"
		if bought != node_id and not node.exclusive_group.is_empty() and node.exclusive_group == previous.exclusive_group:
			return &"UPGRADE_EXCLUSIVE"
	var proposed: Array[StringName] = selected.duplicate()
	proposed.append(node_id)
	if not slot.upgrade_configuration(proposed).validate().is_empty():
		return &"UPGRADE_INVALID"
	if not wallet.can_afford(node.cost):
		return &"BUILD_NO_COINS"
	return &""


func purchase_upgrade(slot: BuildingSlot, node_id: StringName, expected_revision: int) -> StringName:
	if is_instance_valid(slot) and slot in slots and slot.transaction_revision != expected_revision:
		return &"BUILD_STALE"
	var error := upgrade_error(slot, node_id)
	if not error.is_empty():
		return error
	if slot.transaction_revision != expected_revision:
		return &"BUILD_STALE"
	_busy = true
	var paid: int = slot.building.upgrades.get_node_data(node_id).cost
	var committed := wallet.exchange(-paid, slot._purchase_upgrade.bind(node_id, paid), &"upgrade", slot.slot_id)
	_busy = false
	changed.emit()
	return &"" if committed else &"BUILD_BUSY"


func reset_error(slot: BuildingSlot, node_id: StringName) -> StringName:
	var error := interaction_error(slot, map.data.building_interaction_close_margin)
	if not error.is_empty():
		return error
	if slot.building.upgrades == null or not slot.building.upgrades.validate().is_empty():
		return &"UPGRADE_INVALID"
	if node_id not in slot.health.state.purchased_upgrades:
		return &"UPGRADE_NOT_BOUGHT"
	var remaining: Array[StringName] = []
	var removed := slot.reset_ids(node_id)
	for purchased: StringName in slot.health.state.purchased_upgrades:
		if purchased not in removed:
			remaining.append(purchased)
	if not slot.upgrade_configuration(remaining).validate().is_empty():
		return &"UPGRADE_INVALID"
	return &""


func reset_upgrade(slot: BuildingSlot, node_id: StringName, expected_revision: int) -> StringName:
	var error := reset_error(slot, node_id)
	if not error.is_empty():
		return error
	if slot.transaction_revision != expected_revision:
		return &"BUILD_STALE"
	var removed := slot.reset_ids(node_id)
	var refund := slot.reset_refund(removed)
	_busy = true
	var committed := wallet.exchange(refund, slot._reset_upgrade.bind(removed, refund), &"refund", slot.slot_id)
	_busy = false
	changed.emit()
	return &"" if committed else &"BUILD_BUSY"
