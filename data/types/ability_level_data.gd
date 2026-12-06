class_name AbilityLevelData
extends Resource
## Absolute values, never a mutable cooldown or a formula tied to player level.

@export var damage: float = 10.0
@export var cooldown: float = 1.0
@export var amount: int = 1
@export var attack_range: float = 350.0
@export var projectile_speed: float = 500.0
@export var lifetime: float = 2.0
@export var pierce: int = 0
@export_range(0.0, 10000.0) var knockback: float = 0.0
@export_range(0.0, 360.0) var spread_degrees: float = 0.0
@export_range(0.0, 1.0) var critical_chance: float = 0.0
@export var critical_multiplier: float = 2.0
@export_group("Area and orbit")
@export var area_radius: float = 72.0
@export var hit_interval: float = 0.5
@export var orbit_radius: float = 72.0
@export var orbit_speed: float = 3.2
@export var blade_radius: float = 14.0
@export_group("Effects")
@export var effects: Array[EffectData] = []


func validate() -> PackedStringArray:
	var errors := PackedStringArray()
	for property: Dictionary in get_property_list():
		if (int(property.usage) & PROPERTY_USAGE_SCRIPT_VARIABLE) != 0:
			var value: Variant = get(property.name)
			if value is float and not is_finite(value):
				errors.append("%s must be finite" % property.name)
	if not is_finite(damage) or not is_finite(cooldown) or damage < 0 or cooldown <= 0 or amount < 1 or attack_range <= 0 or projectile_speed <= 0 or lifetime <= 0 or pierce < 0:
		errors.append("Invalid absolute ability level values")
	if area_radius <= 0 or hit_interval <= 0 or orbit_radius <= 0 or blade_radius <= 0 or not is_finite(orbit_speed):
		errors.append("Invalid area or orbit geometry/timing")
	if spread_degrees < 0 or spread_degrees > 360 or critical_chance < 0 or critical_chance > 1 or critical_multiplier < 1:
		errors.append("Invalid total spread angle or critical parameters")
	return errors
