class_name PerkSystem
extends Node
## Reconcile a single atomic source per recipient; never remove/readd HP bonuses.

signal changed

var player: PlayerController
var slots: Array[BuildingSlot] = []
var weapons: Dictionary[StringName, AutoWeapon] = {}
var starting_id: StringName
var additional_damage_bonus: float
var sources: Array[Dictionary] = []
var debug_perks: Array[PerkData] = []
var _signatures: Dictionary[int, String] = {}


func configure(hero: PlayerController, buildings: Array[BuildingSlot], arsenal: Dictionary[StringName, AutoWeapon], initial_id: StringName) -> void:
	player = hero
	slots = buildings
	weapons = arsenal
	starting_id = initial_id
	# Before movement and attacks, including local-range transitions.
	process_physics_priority = -10
	for slot: BuildingSlot in slots:
		slot.changed.connect(_slot_changed)
		slot.modifiers_changed.connect(_slot_changed)
	refresh()
	for slot: BuildingSlot in slots:
		if slot.is_built():
			slot.health.restore_full()


func _slot_changed(_slot: BuildingSlot) -> void:
	refresh()


func _physics_process(_delta: float) -> void:
	refresh()


func refresh() -> void:
	if player == null:
		return
	var previous: String = str(sources)
	sources.clear()
	for slot: BuildingSlot in slots:
		var config: BuildingData = slot.effective_building
		if config == null:
			continue
		for perk: PerkData in config.perks:
			_record(slot, perk, perk.value)
		for assignment: PerkAssignment in config.perk_assignments:
			_record(slot, assignment.perk, assignment.value)
	if OS.is_debug_build():
		for perk: PerkData in debug_perks:
			sources.append({"slot": null, "perk": perk, "value": perk.value, "active": true, "reason": "PERK_ACTIVE", "in_range": true})
	var updated: bool = _apply(player.stats, player.global_position, null, null)
	for weapon: AutoWeapon in weapons.values():
		if weapon.owner_stats == player.stats:
			weapon.owner_stats = player.stats.scoped()
		updated = _apply(weapon.owner_stats, player.global_position, weapon.ability, null) or updated
	for slot: BuildingSlot in slots:
		if slot.module_host == null:
			continue
		updated = _apply(slot.health.stats, slot.global_position, null, slot) or updated
		for weapon: DefenseWeapon in slot.module_host.weapons:
			updated = _apply(weapon.owner_stats, slot.global_position, weapon.ability, slot) or updated
	if updated or previous != str(sources):
		changed.emit()


func _record(slot: BuildingSlot, perk: PerkData, value: float) -> void:
	if perk == null:
		return
	var active: bool = slot.is_built() and slot.health.is_alive() and BuildingData.Module.PERK in slot.effective_building.modules
	var reason: String = "PERK_ACTIVE"
	if not active:
		reason = "PERK_SOURCE_OFF"
	for required: StringName in perk.required_upgrades:
		if required not in slot.health.state.purchased_upgrades:
			active = false
			reason = "PERK_REQUIREMENT"
	if not perk.validate().is_empty() or not is_finite(value) or (perk.operation == PerkData.Operation.MULTIPLIER and value < 0):
		active = false
		reason = "PERK_INVALID"
	var in_range := _has_recipient_in_range(slot, perk)
	sources.append({"slot": slot, "perk": perk, "value": value, "active": active, "reason": reason, "in_range": in_range})


func _has_recipient_in_range(source: BuildingSlot, perk: PerkData) -> bool:
	if perk.local_radius <= 0:
		return true
	if perk.target != PerkData.Target.DEFENSE:
		return source.global_position.distance_to(player.global_position) <= perk.local_radius
	for recipient: BuildingSlot in slots:
		if recipient.is_built() and _matches_defense(recipient, perk) and source.global_position.distance_to(recipient.global_position) <= perk.local_radius:
			return true
	return false


func _matches_defense(defense: BuildingSlot, perk: PerkData) -> bool:
	return (perk.target == PerkData.Target.DEFENSE and defense.building.id in perk.defense_building_ids
		and BuildingData.Module.DEFENSE in defense.effective_building.modules)


func _modifiers(point: Vector2, ability: AbilityData, defense: BuildingSlot, replaces_starting: bool = false) -> Array[StatModifier]:
	var result: Array[StatModifier] = []
	for source: Dictionary in sources:
		var perk: PerkData = source.perk
		if not source.active or (source.slot != null and perk.local_radius > 0 and source.slot.global_position.distance_to(point) > perk.local_radius):
			continue
		var applies: bool = false
		if defense != null:
			applies = _matches_defense(defense, perk)
			applies = applies and ((ability == null and perk.stat in PerkData.DEFENSE_STATS) or (ability != null and perk.stat in PerkData.ABILITY_STATS))
		elif ability == null:
			applies = perk.target == PerkData.Target.PLAYER
		else:
			match perk.target:
				PerkData.Target.ALL_ABILITIES:
					applies = true
				PerkData.Target.STARTING_ABILITY:
					applies = ability.id == starting_id or replaces_starting
				PerkData.Target.ABILITY:
					applies = ability.id == perk.ability_id
				PerkData.Target.TAG:
					applies = String(perk.ability_tag) in ability.tags
		if applies:
			result.append(StatModifier.new(StringName(perk.stat), source.value, perk.operation as StatModifier.Operation))
	if defense == null and ability != null and ability.id != starting_id and not replaces_starting and additional_damage_bonus > 0:
		result.append(StatModifier.new(&"damage", additional_damage_bonus))
	return result


func _apply(stats: StatBlock, point: Vector2, ability: AbilityData, defense: BuildingSlot) -> bool:
	var modifiers := _modifiers(point, ability, defense)
	var signature: String = ""
	for modifier: StatModifier in modifiers:
		signature += var_to_str([modifier.stat, modifier.operation, modifier.amount])
	var key: int = stats.get_instance_id()
	if _signatures.get(key, "<unset>") == signature:
		return false
	_signatures[key] = signature
	stats.set_source(&"building_perks", modifiers)
	return true


func ability_stats(ability: AbilityData, replaces_starting: bool = false) -> StatBlock:
	var result := player.stats.scoped()
	result.set_source(&"building_perks", _modifiers(player.global_position, ability, null, replaces_starting))
	return result


func source_text() -> String:
	var lines := PackedStringArray()
	for source: Dictionary in sources:
		var perk: PerkData = source.perk
		var reason: String = source.reason
		if source.active and not source.in_range:
			reason = "PERK_OUT_OF_RANGE"
		var target: String = TranslationServer.translate("PERK_TARGET_%d" % perk.target)
		if perk.target == PerkData.Target.DEFENSE:
			target += " (" + ", ".join(perk.defense_building_ids) + ")"
		var source_name := "Sandbox" if source.slot == null else "%s [%s]" % [TranslationServer.translate(source.slot.building.display_name), source.slot.slot_id]
		lines.append("%s · %s: %+.2f · %s · %s" % [source_name, TranslationServer.translate(perk.display_name), source.value, target, TranslationServer.translate(reason)])
	return "\n".join(lines) if not lines.is_empty() else TranslationServer.translate("PERK_NONE")
