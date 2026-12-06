@tool
class_name HealingData
extends Resource
## Combat healing range is measured between building centers in world units.

@export var radius: float = 300.0
@export var health_per_second: float = 10.0


func validate() -> PackedStringArray:
	var errors := PackedStringArray()
	if not is_finite(radius) or radius <= 0:
		errors.append("Healing radius must be finite and positive")
	if not is_finite(health_per_second) or health_per_second <= 0:
		errors.append("Healing health_per_second must be finite and positive")
	return errors
