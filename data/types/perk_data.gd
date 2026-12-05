class_name PerkData
extends GameData

enum Operation { FLAT, PERCENT, MULTIPLIER }

@export_group("Combat modifier")
@export_enum("damage", "max_health", "movement_speed", "cooldown", "critical_chance", "pickup_radius", "experience_multiplier") var stat: String = "damage"
@export var operation: Operation = Operation.FLAT
@export var value: float = 1.0
@export var local_radius: float = 0.0


func validate() -> PackedStringArray:
	var errors := super.validate()
	if stat not in ["damage", "max_health", "movement_speed", "cooldown", "critical_chance", "pickup_radius", "experience_multiplier"]:
		errors.append("Only supported combat stats may be modified; economic stats are forbidden")
	if not is_finite(value) or local_radius < 0:
		errors.append("Invalid perk value or radius")
	return errors
