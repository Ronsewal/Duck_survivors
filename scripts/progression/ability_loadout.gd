class_name AbilityLoadout
extends RefCounted

signal changed

var data: PlayerData
var library: Array[AbilityData] = []
var levels: Dictionary[StringName, int] = {}
var starting_id: StringName
var uses_armory: bool
var fallback_bonus: float = 0.0
var research: ResearchSystem
var retired_ids: Array[StringName] = []


func _init(player_data: PlayerData, ability_library: Array[AbilityData]) -> void:
	data = player_data
	for ability: AbilityData in ability_library:
		if ability != null and find(ability.id) == null:
			library.append(ability)
	starting_id = data.starting_ability.id
	uses_armory = not data.starting_ability.armory_affix.is_empty()
	if find(starting_id) == null:
		library.append(data.starting_ability)
	levels[starting_id] = 1


func find(ability_id: StringName) -> AbilityData:
	for ability: AbilityData in library:
		if ability.id == ability_id:
			return ability
	return null


func available(player_level: int) -> Array[AbilityData]:
	var result: Array[AbilityData] = []
	for ability: AbilityData in library:
		if ability.id in retired_ids or not _can_gain_from_experience(ability):
			continue
		if not ability.enabled or not is_finite(ability.selection_weight) or ability.selection_weight <= 0 or ability.min_player_level > player_level:
			continue
		var owned_level: int = levels.get(ability.id, 0)
		if owned_level >= ability.level_cap():
			continue
		var evolving: bool = owned_level == 0 and ability.evolution_from != null
		if evolving and not _can_evolve(ability):
			continue
		if owned_level == 0 and not _research_allows(ability):
			continue
		if owned_level == 0 and not evolving and levels.size() >= 1 + mini(4, data.additional_ability_slots):
			continue
		var allowed: bool = true
		for required: StringName in ability.prerequisites:
			allowed = allowed and levels.has(required)
		if not ability.exclusive_group.is_empty():
			for owned_id: StringName in levels:
				var owned: AbilityData = find(owned_id)
				if owned_id != ability.id and (not evolving or owned_id != ability.evolution_from.id) and owned != null and owned.exclusive_group == ability.exclusive_group:
					allowed = false
		if allowed:
			result.append(ability)
	return result


func grant(ability_id: StringName) -> bool:
	var ability := find(ability_id)
	if ability == null or ability_id in retired_ids or not _can_gain_from_experience(ability) or levels.get(ability_id, 0) >= ability.level_cap():
		return false
	if not levels.has(ability_id) and not _research_allows(ability):
		return false
	if not levels.has(ability_id) and ability.evolution_from != null:
		if not _can_evolve(ability):
			return false
		var source_id: StringName = ability.evolution_from.id
		var replaced: Dictionary[StringName, int] = {}
		for owned_id: StringName in levels:
			replaced[ability_id if owned_id == source_id else owned_id] = 1 if owned_id == source_id else levels[owned_id]
		levels = replaced
		retired_ids.append(source_id)
		if starting_id == source_id:
			starting_id = ability_id
		changed.emit()
		return true
	if not levels.has(ability_id) and levels.size() >= 1 + mini(4, data.additional_ability_slots):
		return false
	levels[ability_id] = levels.get(ability_id, 0) + 1
	changed.emit()
	return true


func set_armory_rank(rank: int) -> void:
	if not uses_armory:
		return
	var next := clampi(rank, 1, find(starting_id).level_cap())
	if levels[starting_id] != next:
		levels[starting_id] = next
		changed.emit()


func _can_gain_from_experience(ability: AbilityData) -> bool:
	return ability.armory_affix.is_empty() and not (uses_armory and ability.evolution_from != null and ability.evolution_from.id == starting_id)


func _research_allows(ability: AbilityData) -> bool:
	return ability.research_requirements.is_empty() or (research != null and research.allows(ability))


func _can_evolve(ability: AbilityData) -> bool:
	var source: AbilityData = ability.evolution_from
	return source != null and source.id != ability.id and source.level_cap() > 0 and not ability.research_requirements.is_empty() and levels.get(source.id, 0) >= source.level_cap() and levels.has(source.id)
