@tool
class_name ResearchRequirement
extends Resource
## One living Research source must satisfy both the type and its own upgrade.

@export var building_id: StringName
@export var upgrade_id: StringName
@export_range(1, 100) var minimum_upgrade_level: int = 1


func validate() -> PackedStringArray:
	var errors := PackedStringArray()
	if building_id.is_empty():
		errors.append("Research building ID is required")
	if minimum_upgrade_level < 1:
		errors.append("Research minimum upgrade level must be positive")
	return errors
