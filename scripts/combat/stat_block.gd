@tool
class_name StatBlock
extends RefCounted
## Sources replace atomically. Compute in stable source order and never mutate templates.

signal changed

var limits: StatLimitsData
var _base: Dictionary = {}
var _sources: Dictionary[StringName, Array] = {}
var parent: StatBlock
var _batch_depth: int = 0
var _dirty: bool = false


func _init(base_values: Dictionary = {}, stat_limits: StatLimitsData = null) -> void:
	_base = base_values.duplicate(true)
	limits = stat_limits if stat_limits != null else load("res://data/combat/default_limits.tres") as StatLimitsData


func set_source(source_id: StringName, modifiers: Array[StatModifier]) -> bool:
	if source_id.is_empty():
		return false
	var copied: Array[StatModifier] = []
	for modifier: StatModifier in modifiers:
		if modifier == null or modifier.stat.is_empty() or not is_finite(modifier.amount):
			return false
		if modifier.operation == StatModifier.Operation.MULTIPLIER and modifier.amount < 0:
			return false
		copied.append(StatModifier.new(modifier.stat, modifier.amount, modifier.operation))
	_sources[source_id] = copied
	_notify_changed()
	return true


func remove_source(source_id: StringName) -> void:
	if _sources.erase(source_id):
		_notify_changed()


func begin_update() -> void:
	_batch_depth += 1


func end_update() -> void:
	_batch_depth = maxi(0, _batch_depth - 1)
	if _batch_depth == 0 and _dirty:
		_dirty = false
		changed.emit()


func _notify_changed() -> void:
	if _batch_depth > 0:
		_dirty = true
	else:
		changed.emit()


func value(stat: StringName, default_value: float = 0.0) -> float:
	return resolve(stat, float(_base.get(stat, default_value)))


func resolve(stat: StringName, base_value: float) -> float:
	# Ability levels and individual effects supply their own immutable base values.
	var flat: float = 0.0
	var percent: float = 0.0
	var multiplier: float = 1.0
	var all_sources: Dictionary = {}
	_collect_sources(all_sources)
	var keys: Array = all_sources.keys()
	keys.sort()
	for source: StringName in keys:
		for modifier: StatModifier in all_sources[source]:
			if modifier.stat != stat:
				continue
			match modifier.operation:
				StatModifier.Operation.FLAT:
					flat += modifier.amount
				StatModifier.Operation.PERCENT:
					percent += modifier.amount
				StatModifier.Operation.MULTIPLIER:
					multiplier *= modifier.amount
	var result: float = (base_value + flat) * (1.0 + percent) * multiplier
	if not is_finite(result):
		result = base_value if is_finite(base_value) else 0.0
	match stat:
		&"max_health":
			return maxf(1.0, result)
		&"cooldown":
			return maxf(limits.minimum_cooldown, result)
		&"armor":
			return maxf(0, clampf(result, 0.0, limits.maximum_armor) - value(&"armor_reduction"))
		&"dodge_chance":
			return clampf(result, 0.0, limits.maximum_dodge)
		&"critical_chance":
			return clampf(result, 0.0, limits.maximum_critical_chance)
		&"amount":
			return maxf(1, floorf(result))
		&"pierce", &"bounce":
			return maxf(0, floorf(result))
		&"critical_multiplier":
			return maxf(1.0, result)
	return maxf(0.0, result)


func _collect_sources(result: Dictionary) -> void:
	if parent != null:
		parent._collect_sources(result)
	result.merge(_sources, true)


func scoped() -> StatBlock:
	var result := StatBlock.new({}, limits)
	result.parent = self
	return result
