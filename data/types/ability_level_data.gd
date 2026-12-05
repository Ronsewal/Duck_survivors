class_name AbilityLevelData
extends Resource
## Absolute values, never a mutable cooldown or a formula tied to player level.

@export var damage: float = 10.0
@export var cooldown: float = 1.0
@export var amount: int = 1
@export var attack_range: float = 350.0
@export var projectile_speed: float = 500.0
@export var lifetime: float = 2.0
@export var pierce: int = 0


func validate() -> PackedStringArray:
	var errors := PackedStringArray()
	if not is_finite(damage) or not is_finite(cooldown) or damage < 0 or cooldown <= 0 or amount < 1 or attack_range <= 0 or projectile_speed <= 0 or lifetime <= 0 or pierce < 0:
		errors.append("Invalid absolute ability level values")
	return errors
