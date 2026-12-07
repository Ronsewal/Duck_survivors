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
var _headquarters: BuildingSlot
var _busy: bool = false
var _tutorial_slots: Array[BuildingSlot] = []


func configure(level_map: LevelMap, actor: PlayerController) -> void:
	map = level_map
	player = actor
	var starting_coins := map.data.starting_coins
	if starting_coins == -1:
		starting_coins = map.data.economy.starting_coins
	wallet = CoinWallet.new(starting_coins)
	for slot: BuildingSlot in map.find_children("*", "BuildingSlot", true, false):
		slots.append(slot)
		if slot.building != null and slot.building.is_headquarters():
			_headquarters = slot
	_refresh_slot_visibility()
	economy = EconomyService.new()
	add_child(economy)
	economy.configure(self)
	player.set_day_building_passage(phase == Phase.DAY)


func set_phase(value: Phase) -> bool:
	if (_busy and value != Phase.ENDED) or phase == Phase.ENDED:
		return false
	if phase == Phase.DAY and value in [Phase.NIGHT, Phase.CLEANUP]:
		if tutorial_target() != null:
			return false
		if player.life_state == PlayerController.LifeState.ALIVE:
			var point := NightPlacement.nearest_free_position(map, player, slots)
			if not point.is_finite():
				return false
			if not point.is_equal_approx(player.global_position):
				player.global_position = point
				player.camera.reset_smoothing()
		_tutorial_slots.clear()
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
	_refresh_slot_visibility()
	changed.emit()


func slot_is_unlocked(slot: BuildingSlot) -> bool:
	return (slot == _headquarters or headquarters_to_build() == null) and _meets_unlock_requirements(slot)


func headquarters_to_build() -> BuildingSlot:
	if is_instance_valid(_headquarters) and _headquarters.runtime_state == BuildingSlot.InitialState.EMPTY:
		return _headquarters
	return null


func _meets_unlock_requirements(slot: BuildingSlot) -> bool:
	var upgrades: Array[StringName] = []
	if is_instance_valid(_headquarters) and _headquarters.health != null:
		upgrades = _headquarters.health.state.purchased_upgrades
	return slot.is_unlocked(wave, upgrades)


func _refresh_slot_visibility() -> void:
	for slot: BuildingSlot in slots:
		slot.visible = slot_is_unlocked(slot)


func enable_build_tutorial(farm_id: StringName, turret_id: StringName) -> bool:
	var farm: BuildingSlot
	var turret: BuildingSlot
	for slot: BuildingSlot in slots:
		if slot.slot_id == farm_id:
			farm = slot
		elif slot.slot_id == turret_id:
			turret = slot
	if farm == null or turret == null or not _meets_unlock_requirements(farm) or not _meets_unlock_requirements(turret):
		return false
	_tutorial_slots.assign([farm, turret])
	return true


func build_tutorial_active() -> bool:
	return not _tutorial_slots.is_empty()


func tutorial_target() -> BuildingSlot:
	var headquarters := headquarters_to_build()
	if headquarters != null:
		return headquarters
	for slot: BuildingSlot in _tutorial_slots:
		if not slot.is_built():
			return slot
	return null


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
	if not slot_is_unlocked(slot):
		if slot != _headquarters and headquarters_to_build() != null:
			return &"BUILD_HQ_FIRST"
		return &"BUILD_LOCKED" if slot.required_hq_upgrade.is_empty() else &"BUILD_UNLOCK_HQ"
	if build_tutorial_active():
		var target := tutorial_target()
		if target == null:
			return &"TUTORIAL_BATTLE"
		if slot != target:
			return &"TUTORIAL_BUILD_LOCKED"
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
	if committed and slot == _headquarters:
		_refresh_slot_visibility()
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
	if committed and slot == _headquarters:
		_refresh_slot_visibility()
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
	if slot == _headquarters:
		for other: BuildingSlot in slots:
			if other.runtime_state != BuildingSlot.InitialState.EMPTY and other.required_hq_upgrade in removed:
				return &"UPGRADE_HQ_SLOTS_OCCUPIED"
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
	if committed and slot == _headquarters:
		_refresh_slot_visibility()
	_busy = false
	changed.emit()
	return &"" if committed else &"BUILD_BUSY"
