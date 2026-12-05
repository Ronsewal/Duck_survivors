class_name DamageEvent
extends RefCounted
## One event per hit. Its instance ID deduplicates delivery to a receiver.

var damage: float
var source_team: int
var source_id: StringName
var critical_chance: float = 0.0
var critical_multiplier: float = 2.0
var knockback: Vector2 = Vector2.ZERO
var allowed_categories: int = 7


func _init(amount: float = 0.0, team: int = 0, source: StringName = &"unknown") -> void:
	damage = amount
	source_team = team
	source_id = source
