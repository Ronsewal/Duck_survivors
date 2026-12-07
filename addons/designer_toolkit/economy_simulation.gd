@tool
extends RefCounted

enum Operation { BUILD, UPGRADE, SELL, DESTROY }


static func simulate(map: LevelMap, economy: EconomyData, actions: Array[Dictionary]) -> Dictionary:
	var report := {"rows": [], "issues": PackedStringArray(), "starting_balance": 0, "ending_balance": 0}
	if map == null or map.data == null or map.data.wave_sequence == null or economy == null:
		report.issues.append("Open a map with a wave sequence and choose an economy resource.")
		return report
	var balance := map.data.starting_coins if map.data.starting_coins >= 0 else economy.starting_coins
	var slots: Dictionary[StringName, Dictionary] = {}
	var headquarters_id: StringName
	for slot: BuildingSlot in map.find_children("*", "BuildingSlot", true, false):
		if slot.building == null or slot.slot_id.is_empty() or slots.has(slot.slot_id):
			report.issues.append("Invalid or duplicate building slot %s" % slot.name)
			continue
		var owned := slot.initial_state != BuildingSlot.InitialState.EMPTY
		slots[slot.slot_id] = {"slot": slot, "state": slot.initial_state,
			"cost": slot.initial_paid_coins if owned else 0, "upgrades": slot.initial_upgrades.duplicate()}
		if slot.building.is_headquarters():
			headquarters_id = slot.slot_id
	var headquarters: Dictionary = slots.get(headquarters_id, {})
	var waves := map.data.wave_sequence.waves
	var last_wave: int = map.data.wave_sequence.final_wave_from()
	for action: Dictionary in actions:
		if int(action.get("wave", 0)) < 1 or int(action.get("wave", 0)) > last_wave:
			report.issues.append("Operation for %s lies outside the sequence" % action.get("slot", "unknown slot"))
	report.starting_balance = balance
	report.ending_balance = balance
	for index: int in last_wave:
		var number := index + 1
		var reward := waves[index].reward_override if waves[index] != null and waves[index].reward_override >= 0 else economy.wave_reward
		var row := {"wave": number, "start": balance, "build": 0, "upgrade": 0,
			"refund": 0, "potential": 0, "actual": 0, "lost": 0, "reward": reward, "base_value": 0}
		for action: Dictionary in actions:
			if int(action.get("wave", 0)) != number or int(action.get("operation", -1)) == Operation.DESTROY:
				continue
			if headquarters.get("state", BuildingSlot.InitialState.BUILT) == BuildingSlot.InitialState.EMPTY and StringName(action.get("slot", "")) != headquarters_id:
				report.issues.append("Wave %d, %s: build HQ first" % [number, action.get("slot", "unknown slot")])
				continue
			var hq_upgrades: Array[StringName] = headquarters.upgrades if not headquarters.is_empty() else []
			_apply_transaction(action, slots, hq_upgrades, row, report.issues)
		if headquarters.get("state", BuildingSlot.InitialState.BUILT) == BuildingSlot.InitialState.EMPTY:
			report.issues.append("Wave %d cannot start until HQ is built" % number)
			break
		for action: Dictionary in actions:
			if int(action.get("wave", 0)) != number or int(action.get("operation", -1)) != Operation.DESTROY:
				continue
			var id := StringName(action.get("slot", ""))
			if not slots.has(id) or slots[id].state != BuildingSlot.InitialState.BUILT:
				report.issues.append("Wave %d, %s: only a built slot can be destroyed" % [number, id])
			else:
				slots[id].state = BuildingSlot.InitialState.DESTROYED
		var hq_lost := false
		for state: Dictionary in slots.values():
			var slot: BuildingSlot = state.slot
			if slot.building.is_headquarters() and state.state != BuildingSlot.InitialState.BUILT:
				hq_lost = true
			if state.state == BuildingSlot.InitialState.EMPTY:
				continue
			var production := _production(slot.upgrade_configuration(state.upgrades))
			row.potential += production
			row.base_value += state.cost
			if state.state == BuildingSlot.InitialState.BUILT:
				row.actual += production
			elif not slot.building.is_headquarters():
				state.state = BuildingSlot.InitialState.BUILT
		if hq_lost:
			row.reward = 0
			row.actual = 0
			report.issues.append("Wave %d: destroyed HQ ends the session before payment" % number)
		row.lost = row.potential - row.actual
		balance = row.start - row.build - row.upgrade + row.refund + row.actual + row.reward
		row.end = balance
		report.rows.append(row)
		report.ending_balance = balance
		if hq_lost:
			break
	return report


static func payback(cost: int, production: int) -> int:
	if production <= 0:
		return -1
	return ceili(float(cost) / production)


static func production_change(slot: BuildingSlot, upgrades: Array[StringName]) -> int:
	return _production(slot.upgrade_configuration(upgrades))


static func _production(data: BuildingData) -> int:
	return data.production_per_night if BuildingData.Module.PRODUCTION in data.modules else 0


static func _apply_transaction(action: Dictionary, slots: Dictionary[StringName, Dictionary], hq_upgrades: Array[StringName], row: Dictionary, issues: PackedStringArray) -> void:
	var id := StringName(action.get("slot", ""))
	var prefix := "Wave %d, %s: " % [row.wave, id]
	if not slots.has(id):
		issues.append(prefix + "unknown slot")
		return
	var state := slots[id]
	var slot: BuildingSlot = state.slot
	if not slot.is_unlocked(int(row.wave), hq_upgrades):
		issues.append(prefix + "slot is locked")
		return
	var balance: int = row.start - row.build - row.upgrade + row.refund
	match int(action.get("operation", -1)):
		Operation.BUILD:
			var cost := slot.building.construction_cost
			if state.state != BuildingSlot.InitialState.EMPTY:
				issues.append(prefix + "slot is already owned")
			elif cost > balance:
				issues.append(prefix + "insufficient coins (%d of %d)" % [balance, cost])
			elif not slot.building.validate().is_empty():
				issues.append(prefix + "invalid building data")
			else:
				row.build += cost
				state.cost = cost
				state.state = BuildingSlot.InitialState.BUILT
				state.upgrades.clear()
		Operation.SELL:
			if state.state == BuildingSlot.InitialState.EMPTY or slot.building.is_headquarters():
				issues.append(prefix + "selling is unavailable")
			else:
				row.refund += state.cost
				state.cost = 0
				state.state = BuildingSlot.InitialState.EMPTY
				state.upgrades.clear()
		Operation.UPGRADE:
			var tree := slot.building.upgrades
			var upgrade_id := StringName(action.get("upgrade", ""))
			var node := tree.get_node_data(upgrade_id) if tree != null else null
			if state.state != BuildingSlot.InitialState.BUILT or node == null or not tree.validate().is_empty():
				issues.append(prefix + "upgrade is unavailable")
				return
			var proposed: Array[StringName] = state.upgrades.duplicate()
			proposed.append(upgrade_id)
			var built: Array[StringName] = []
			for other: Dictionary in slots.values():
				if other.state == BuildingSlot.InitialState.BUILT:
					built.append(other.slot.building.id)
			if row.wave < node.required_wave or not node.required_buildings.all(func(required: StringName) -> bool: return required in built):
				issues.append(prefix + "required wave or building is unavailable")
			elif not tree.selection_errors(proposed).is_empty() or not slot.upgrade_configuration(proposed).validate().is_empty():
				issues.append(prefix + "invalid upgrade selection %s" % upgrade_id)
			elif node.cost > balance:
				issues.append(prefix + "insufficient coins (%d of %d)" % [balance, node.cost])
			else:
				row.upgrade += node.cost
				state.cost += node.cost
				state.upgrades = proposed
		_:
			issues.append(prefix + "unknown operation")
