class_name DamageEvent
extends RefCounted
## One event per hit. Its instance ID deduplicates delivery to a receiver.

var damage: float
var source_team: int
var source_id: StringName
var source_instance_id: int = 0
var source_display_name: String = ""
## A shared hit can preserve the original damage weights of several sources.
var source_contributions: Array[DamageEvent] = []
var critical_chance: float = 0.0
var critical_multiplier: float = 2.0
var knockback: Vector2 = Vector2.ZERO
var allowed_categories: int = HealthComponent.MOBILE_ALLIES | HealthComponent.Category.ENEMY | HealthComponent.Category.BUILDING
var target_filter: Callable


func _init(amount: float = 0.0, team: int = 0, source: StringName = &"unknown") -> void:
	damage = amount
	source_team = team
	source_id = source


func snapshot() -> DamageEvent:
	var result := DamageEvent.new(damage, source_team, source_id)
	result.source_instance_id = source_instance_id
	result.source_display_name = source_display_name
	result.source_contributions.assign(source_contributions)
	result.critical_chance = critical_chance
	result.critical_multiplier = critical_multiplier
	result.knockback = knockback
	result.allowed_categories = allowed_categories
	result.target_filter = target_filter
	return result


func source_key() -> String:
	return "%d/%s" % [source_instance_id, source_id]
