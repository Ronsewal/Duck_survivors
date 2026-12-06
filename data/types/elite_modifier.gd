@tool
class_name EliteModifier
extends GameData

## Applied to the selected enemy template before wave multipliers and event overrides.
@export var health_multiplier: float = 1.0
@export var movement_speed_multiplier: float = 1.0
@export var damage_multiplier: float = 1.0
@export var experience_multiplier: float = 1.0


func validate() -> PackedStringArray:
	var errors := super.validate()
	if health_multiplier <= 0 or movement_speed_multiplier <= 0:
		errors.append("Elite health and movement speed multipliers must be positive")
	if damage_multiplier < 0 or experience_multiplier < 0:
		errors.append("Elite damage and experience multipliers must be nonnegative")
	return errors
