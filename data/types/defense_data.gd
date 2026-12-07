@tool
class_name DefenseData
extends GameData
## One independent weapon mount. Angles are degrees in the slot's local space.

@export var ability: AbilityData
@export_range(1, 100) var ability_level: int = 1
@export var muzzle_offset: Vector2 = Vector2(45, 0)
@export var weapon_art: WeaponArt
@export var minimum_range: float = 0.0
## Zero uses the ability's resolved range.
@export var maximum_range: float = 0.0
@export_range(0.1, 360.0) var sector_degrees: float = 360.0
@export var facing_degrees: float = 0.0
## Radians per game second.
@export var turn_speed: float = 12.0
@export_range(0.1, 180.0) var aim_tolerance_degrees: float = 5.0
@export var requires_line_of_sight: bool = true
@export var targets_ground: bool = true
@export var targets_flying: bool = true
@export_range(1, 32) var maximum_targets: int = 1


func validate() -> PackedStringArray:
	var errors := super.validate()
	if ability == null:
		errors.append("Defense ability is required")
	elif ability_level < 1 or ability_level > ability.level_cap():
		errors.append("Defense ability level is outside the table")
	elif not ((targets_ground and ability.targets_ground) or (targets_flying and ability.targets_flying)):
		errors.append("Mount and ability must share an allowed target type")
	if not muzzle_offset.is_finite() or not is_finite(facing_degrees):
		errors.append("Defense transform must be finite")
	if not is_finite(minimum_range) or not is_finite(maximum_range) or minimum_range < 0 or maximum_range < 0 or (maximum_range > 0 and maximum_range < minimum_range):
		errors.append("Invalid defense range")
	if not is_finite(turn_speed) or turn_speed <= 0 or not is_finite(sector_degrees) or sector_degrees <= 0 or sector_degrees > 360:
		errors.append("Invalid defense turn speed or sector")
	if not is_finite(aim_tolerance_degrees) or aim_tolerance_degrees <= 0 or aim_tolerance_degrees > 180 or maximum_targets < 1 or maximum_targets > 32:
		errors.append("Invalid defense aim tolerance or target limit")
	if not targets_ground and not targets_flying:
		errors.append("Defense must allow at least one movement type")
	return errors
