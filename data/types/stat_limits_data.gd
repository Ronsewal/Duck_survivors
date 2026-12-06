@tool
class_name StatLimitsData
extends GameData
## Prototype limits approved by the owner; all can be tuned in the Inspector.

@export_range(0.01, 1.0) var minimum_cooldown: float = 0.05
@export_range(0.0, 1.0) var maximum_armor: float = 0.9
@export_range(0.0, 1.0) var maximum_dodge: float = 0.75
@export_range(0.0, 1.0) var maximum_critical_chance: float = 1.0
## Minimum fraction of the unimpeded movement speed left by Slow.
@export_range(0.01, 1.0) var minimum_slowed_speed_fraction: float = 0.1


func validate() -> PackedStringArray:
	var errors := super.validate()
	if minimum_cooldown <= 0:
		errors.append("Minimum cooldown must be positive")
	if minimum_slowed_speed_fraction <= 0 or minimum_slowed_speed_fraction > 1:
		errors.append("Minimum slowed speed fraction must be greater than zero and at most one")
	for probability: float in [maximum_armor, maximum_dodge, maximum_critical_chance]:
		if probability < 0 or probability > 1:
			errors.append("Probability caps must be between 0 and 1")
	return errors
