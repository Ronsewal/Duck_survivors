@tool
class_name ExperienceProgress
extends RefCounted

signal changed
signal levels_earned(count: int)

var data: ExperienceData
var level: int = 1
var current_xp: float = 0.0
var total_collected_xp: float = 0.0
var pending_levelups: int = 0


func _init(source: ExperienceData) -> void:
	data = source


func next_threshold() -> int:
	return data.thresholds[mini(level - 1, data.thresholds.size() - 1)]


func add_experience(amount: float) -> int:
	if not is_finite(amount) or amount <= 0:
		return 0
	total_collected_xp += amount
	current_xp += amount
	var earned: int = 0
	while level < data.thresholds.size() and current_xp >= next_threshold():
		current_xp -= next_threshold()
		level += 1
		earned += 1
	if current_xp >= next_threshold():
		var tail_count: int = floori(current_xp / next_threshold())
		current_xp -= tail_count * next_threshold()
		level += tail_count
		earned += tail_count
	pending_levelups += earned
	changed.emit()
	if earned > 0:
		levels_earned.emit(earned)
	return earned


func consume_levelup() -> bool:
	if pending_levelups <= 0:
		return false
	pending_levelups -= 1
	changed.emit()
	return true
