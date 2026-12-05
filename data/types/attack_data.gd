class_name AttackData
extends GameData

enum Kind { MELEE, RANGED, AREA, CHARGE, SUICIDE }

@export_group("Attack")
@export var kind: Kind = Kind.MELEE
@export_range(0.0, 10000.0) var damage: float = 5.0
@export_range(0.01, 60.0) var cooldown: float = 1.0
@export_range(1.0, 2000.0) var attack_range: float = 45.0
@export var requires_line_of_sight: bool = true


func validate() -> PackedStringArray:
	var errors := super.validate()
	if not is_finite(damage) or damage < 0 or not is_finite(cooldown) or cooldown <= 0 or attack_range <= 0:
		errors.append("Damage must be nonnegative; cooldown and range must be positive")
	return errors
