extends RefCounted


static func card_summary(slot: BuildingSlot) -> String:
	var config := slot.effective_building
	if slot.runtime_destroyed:
		return _text("BUILD_STATE_DESTROYED")
	if BuildingData.Module.PRODUCTION in config.modules:
		return _text("BUILD_VALUE_PRODUCTION") % ("+%d" % config.production_per_night)
	if BuildingData.Module.GARRISON in config.modules and config.garrison != null:
		return _text("BUILD_VALUE_GARRISON_SIZE") % str(config.garrison.soldier_limit)
	if BuildingData.Module.DEFENSE in config.modules:
		return _text("BUILD_CARD_DEFENSE")
	if BuildingData.Module.HEALING in config.modules and config.healing != null:
		return _text("BUILD_VALUE_HEALING") % _number(config.healing.health_per_second)
	if BuildingData.Module.RESEARCH in config.modules:
		return _text("BUILD_CARD_RESEARCH")
	if BuildingData.Module.PERK in config.modules:
		return _text("BUILD_VALUE_MODULE_3")
	var hp := _number(config.max_health)
	if slot.is_built():
		var state := slot.health.state
		hp = _number(state.max_health)
		if state.health < state.max_health:
			hp = "%s/%s" % [_number(state.health), hp]
	return _text("BUILD_CARD_HP") % hp


static func summary(slot: BuildingSlot) -> String:
	var config := slot.effective_building
	var parameters := _parameters(config)
	if slot.is_built():
		parameters["BUILD_VALUE_ARMOR"] = _percent(slot.health.stats.value(&"armor"))
	parameters.erase("BUILD_VALUE_HEALTH")
	var lines := PackedStringArray()
	for key: String in parameters:
		lines.append(_text(key) % parameters[key])
	lines.append_array(_defenses(config, slot))
	lines.append_array(_perks(config, slot.building.upgrades, slot.health.state.purchased_upgrades, slot.runtime_destroyed))
	return "\n".join(lines)


static func changes(slot: BuildingSlot, node: UpgradeNodeData) -> String:
	var current := slot.effective_building
	var bought := slot.health.state.purchased_upgrades
	var proposed := bought.duplicate()
	proposed.append(node.id)
	var next := slot.upgrade_configuration(proposed)
	var lines := PackedStringArray()
	var before := _parameters(current)
	var after := _parameters(next)
	# Include the slot's live modifiers and caps when previewing a base stat increase.
	for stat: StringName in [&"max_health", &"armor"]:
		var key := "BUILD_VALUE_HEALTH" if stat == &"max_health" else "BUILD_VALUE_ARMOR"
		var base := float(slot.building.get(stat))
		var increase := float(next.get(stat)) - float(current.get(stat))
		var previous := slot.health.stats.resolve(stat, base)
		var projected := slot.health.stats.resolve(stat, base + increase)
		before[key] = _percent(previous) if stat == &"armor" else _number(previous)
		after[key] = _percent(projected) if stat == &"armor" else _number(projected)
	var keys := before.keys()
	for key: String in after:
		if key not in before:
			keys.append(key)
	for key: String in keys:
		var old_value: String = before.get(key, "")
		var new_value: String = after.get(key, "")
		if old_value == new_value:
			continue
		if old_value.is_empty() or new_value.is_empty():
			_append_changes(lines, _parameter_lines(key, old_value), _parameter_lines(key, new_value))
		else:
			lines.append(_text(key) % (old_value + " → " + new_value))
	var graph := slot.building.upgrades
	_append_changes(lines, _modules(current), _modules(next))
	_append_changes(lines, _defenses(current), _defenses(next))
	_append_changes(lines, _perks(current, graph, bought), _perks(next, graph, proposed))
	return "\n".join(lines)


static func _text(key: String) -> String:
	return TranslationServer.translate(key)


static func _name(resource: GameData) -> String:
	return _text(resource.display_name) if not resource.display_name.is_empty() else String(resource.id)


static func _number(value: float) -> String:
	if is_equal_approx(value, roundf(value)):
		return str(roundi(value))
	var digits := String.num(value, 3)
	return digits.replace(".", ",") if TranslationServer.get_locale().begins_with("ru") else digits


static func _percent(value: float) -> String:
	return "%s%%" % _number(value * 100.0)


static func _parameters(config: BuildingData) -> Dictionary[String, String]:
	var values: Dictionary[String, String] = {
		"BUILD_VALUE_HEALTH": _number(config.max_health),
		"BUILD_VALUE_ARMOR": _percent(config.armor),
	}
	if BuildingData.Module.PRODUCTION in config.modules:
		values["BUILD_VALUE_PRODUCTION"] = str(config.production_per_night)
	if BuildingData.Module.HEALING in config.modules and config.healing != null:
		values["BUILD_VALUE_HEALING"] = _number(config.healing.health_per_second)
		values["BUILD_VALUE_HEAL_RADIUS"] = _number(config.healing.radius)
	if BuildingData.Module.GARRISON in config.modules and config.garrison != null:
		values["BUILD_VALUE_GARRISON_SIZE"] = str(config.garrison.soldier_limit)
		values["BUILD_VALUE_GARRISON_REPLACEMENT"] = _number(config.garrison.replacement_interval)
	return values


static func _parameter_lines(key: String, value: String) -> PackedStringArray:
	if value.is_empty():
		return PackedStringArray()
	return PackedStringArray([_text(key) % value])


static func _modules(config: BuildingData) -> PackedStringArray:
	var lines := PackedStringArray()
	for module: BuildingData.Module in config.modules:
		lines.append(_text("BUILD_VALUE_MODULE_%d" % module))
	return lines


static func _defenses(config: BuildingData, slot: BuildingSlot = null) -> PackedStringArray:
	var lines := PackedStringArray()
	if BuildingData.Module.DEFENSE not in config.modules:
		return lines
	for mount: int in config.defenses.size():
		var defense := config.defenses[mount]
		if defense == null or defense.ability == null:
			continue
		var index := defense.ability_level - 1
		if index < 0 or index >= defense.ability.levels.size():
			continue
		var values := defense.ability.levels[index]
		if values == null:
			continue
		var range_end := values.attack_range
		var damage := values.damage
		var cooldown := values.cooldown
		if slot != null and slot.is_built() and slot.module_host != null and mount < slot.module_host.weapons.size():
			var weapon := slot.module_host.weapons[mount]
			damage = weapon.owner_stats.resolve(&"damage", damage)
			cooldown = weapon.owner_stats.resolve(&"cooldown", cooldown)
			range_end = weapon.search_range(values)
		elif defense.maximum_range > 0.0:
			range_end = minf(range_end, defense.maximum_range)
		var range_text := _number(range_end)
		if defense.minimum_range > 0.0:
			range_text = "%s–%s" % [_number(defense.minimum_range), range_text]
		lines.append(_text("BUILD_VALUE_DEFENSE") % [
			_name(defense.ability), _number(damage), _number(cooldown), range_text,
		])
	return lines


static func _perks(config: BuildingData, graph: UpgradeTree, bought: Array[StringName], destroyed: bool = false) -> PackedStringArray:
	var lines := PackedStringArray()
	var source_active := BuildingData.Module.PERK in config.modules and not destroyed
	for perk: PerkData in config.perks:
		if perk != null:
			lines.append(_perk(perk, perk.value, graph, bought, source_active))
	for assignment: PerkAssignment in config.perk_assignments:
		if assignment != null and assignment.perk != null:
			lines.append(_perk(assignment.perk, assignment.value, graph, bought, source_active))
	return lines


static func _perk(perk: PerkData, value: float, graph: UpgradeTree, bought: Array[StringName], source_active: bool) -> String:
	var line := perk_description(perk, value)
	var missing := PackedStringArray()
	for required: StringName in perk.required_upgrades:
		if required not in bought:
			var node := graph.get_node_data(required) if graph != null else null
			missing.append(_name(node) if node != null else String(required))
	if not missing.is_empty():
		line += " · " + _text("BUILD_VALUE_PERK_REQUIRES") % ", ".join(missing)
	elif not source_active:
		line += " · " + _text("PERK_SOURCE_OFF")
	return line


static func perk_description(perk: PerkData, value: float) -> String:
	var adjustment := _number(value)
	match perk.operation:
		PerkData.Operation.FLAT:
			if perk.stat in ["armor", "dodge_chance", "critical_chance"]:
				adjustment = _text("BUILD_VALUE_PERCENT_POINTS") % _number(value * 100.0)
			if value > 0.0:
				adjustment = "+" + adjustment
		PerkData.Operation.PERCENT:
			adjustment = ("+" if value > 0.0 else "") + _percent(value)
		PerkData.Operation.MULTIPLIER:
			adjustment = "×" + adjustment
	var line := _text("BUILD_VALUE_PERK") % [
		_name(perk), _text("BUILD_VALUE_STAT_" + perk.stat.to_upper()), adjustment, _perk_target(perk),
	]
	if perk.local_radius > 0.0:
		line += " · " + _text("BUILD_VALUE_PERK_RADIUS") % _number(perk.local_radius)
	return line


static func _perk_target(perk: PerkData) -> String:
	var target := _text("PERK_TARGET_%d" % perk.target)
	match perk.target:
		PerkData.Target.ABILITY:
			return "%s (%s)" % [target, perk.ability_id]
		PerkData.Target.TAG:
			return "%s (%s)" % [target, perk.ability_tag]
		PerkData.Target.DEFENSE:
			return "%s (%s)" % [target, ", ".join(perk.defense_building_ids)]
	return target


static func _append_changes(lines: PackedStringArray, before: PackedStringArray, after: PackedStringArray) -> void:
	var remaining := after.duplicate()
	for item: String in before:
		var index := remaining.find(item)
		if index >= 0:
			remaining.remove_at(index)
		else:
			lines.append("− " + item)
	for item: String in remaining:
		lines.append("+ " + item)
