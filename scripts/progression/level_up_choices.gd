class_name LevelUpChoices
extends RefCounted

signal updated

var loadout: AbilityLoadout
var progress: ExperienceProgress
var rng := RandomNumberGenerator.new()
var offers: Array[AbilityData] = []
var rerolls_remaining: int
var fallback_available: bool = false


func _init(inventory: AbilityLoadout, experience: ExperienceProgress, seed_value: int = 1) -> void:
	loadout = inventory
	progress = experience
	rerolls_remaining = loadout.data.rerolls_per_session
	rng.seed = seed_value


func roll() -> void:
	offers.clear()
	fallback_available = false
	if progress.pending_levelups > 0:
		var candidates: Array[AbilityData] = loadout.available(progress.level)
		for index: int in mini(loadout.data.levelup_choices, candidates.size()):
			var total: float = 0.0
			for ability: AbilityData in candidates:
				total += ability.selection_weight
			var ticket: float = rng.randf() * total
			var selected: int = candidates.size() - 1
			for candidate: int in candidates.size():
				ticket -= candidates[candidate].selection_weight
				if ticket < 0:
					selected = candidate
					break
			offers.append(candidates[selected])
			candidates.remove_at(selected)
		fallback_available = offers.is_empty()
	updated.emit()


func choose(ability_id: StringName) -> bool:
	if progress.pending_levelups <= 0:
		return false
	var offered: bool = false
	var still_available: bool = false
	for ability: AbilityData in offers:
		offered = offered or ability.id == ability_id
	for ability: AbilityData in loadout.available(progress.level):
		still_available = still_available or ability.id == ability_id
	if not offered or not still_available or not loadout.grant(ability_id):
		return false
	progress.consume_levelup()
	roll()
	return true


func choose_fallback() -> bool:
	if progress.pending_levelups <= 0 or not fallback_available or not loadout.available(progress.level).is_empty():
		return false
	loadout.fallback_bonus += loadout.data.fallback_damage_bonus
	loadout.changed.emit()
	progress.consume_levelup()
	roll()
	return true


func reroll() -> bool:
	if progress.pending_levelups <= 0 or rerolls_remaining <= 0 or fallback_available:
		return false
	rerolls_remaining -= 1
	roll()
	return true


func skip() -> bool:
	if not progress.consume_levelup():
		return false
	roll()
	return true
