@tool
class_name GarrisonData
extends Resource

@export_range(1, 32) var soldier_limit: int = 2:
	set(value):
		soldier_limit = value
		emit_changed()
@export_range(0.1, 120.0) var replacement_interval: float = 12.0:
	set(value):
		replacement_interval = value
		emit_changed()
@export var soldier: SoldierData:
	set(value):
		soldier = value
		emit_changed()


func validate() -> PackedStringArray:
	var errors := PackedStringArray()
	if soldier_limit < 1 or soldier_limit > 32 or not is_finite(replacement_interval) or replacement_interval <= 0:
		errors.append("Garrison requires 1–32 soldiers and a positive replacement interval")
	if soldier == null:
		errors.append("Garrison requires a soldier template")
	else:
		errors.append_array(soldier.validate())
	return errors
