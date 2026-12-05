class_name StatLimitsData
extends GameData
## Prototype limits approved by the owner; all can be tuned in the Inspector.

@export_range(0.01, 1.0) var minimum_cooldown: float = 0.05
@export_range(0.0, 1.0) var maximum_armor: float = 0.9
@export_range(0.0, 1.0) var maximum_dodge: float = 0.75
@export_range(0.0, 1.0) var maximum_critical_chance: float = 1.0


func validate() -> PackedStringArray:
	var errors := super.validate()
	if minimum_cooldown <= 0:
		errors.append("Minimum cooldown must be positive")
	for probability: float in [maximum_armor, maximum_dodge, maximum_critical_chance]:
		if probability < 0 or probability > 1:
			errors.append("Probability caps must be between 0 and 1")
	return errors
