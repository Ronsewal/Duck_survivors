class_name AttackData
extends GameData

enum Kind { MELEE, RANGED, AREA, CHARGE, SUICIDE }

@export_group("Attack")
@export var kind: Kind = Kind.MELEE
@export_range(0.0, 10000.0) var damage: float = 5.0
@export_range(0.01, 60.0) var cooldown: float = 1.0
@export_range(1.0, 2000.0) var attack_range: float = 45.0
@export var requires_line_of_sight: bool = true
@export_range(0.0, 10.0) var windup: float = 0.15
@export_range(0.0, 10.0) var recovery: float = 0.1
@export var projectile_speed: float = 260.0
@export var projectile_lifetime: float = 4.0


func validate() -> PackedStringArray:
	var errors := super.validate()
	if not is_finite(damage) or damage < 0 or not is_finite(cooldown) or cooldown <= 0 or attack_range <= 0:
		errors.append("Damage must be nonnegative; cooldown and range must be positive")
	if windup < 0 or recovery < 0 or projectile_speed <= 0 or projectile_lifetime <= 0:
		errors.append("Invalid attack timing or projectile parameters")
	return errors
