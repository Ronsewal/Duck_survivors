@tool
class_name PerkAssignment
extends Resource
## Independent value per building/upgrade; the shared definition stays immutable.

@export var perk: PerkData
@export var value: float = 1.0


func validate() -> PackedStringArray:
	var errors := PackedStringArray()
	if perk == null:
		errors.append("Missing assigned perk")
	else:
		errors.append_array(perk.validate())
		if perk.operation == PerkData.Operation.MULTIPLIER and value < 0:
			errors.append("Perk multiplier cannot be negative")
	if not is_finite(value):
		errors.append("Assigned perk value must be finite")
	return errors
