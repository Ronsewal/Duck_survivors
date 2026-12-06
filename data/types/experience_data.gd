@tool
class_name ExperienceData
extends GameData

@export_group("Progression")
@export var thresholds: Array[int] = [5, 8, 12, 16, 20]


func validate() -> PackedStringArray:
	var errors := super.validate()
	if thresholds.is_empty():
		errors.append("At least one XP threshold is required")
	for value: int in thresholds:
		if value <= 0:
			errors.append("XP thresholds must be positive")
	return errors
