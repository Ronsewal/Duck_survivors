class_name SpawnEvent
extends GameData

enum Kind { INTERVAL, BURST, PROGRESSIVE, SINGLE, CONDITIONAL }

@export_group("Schedule")
@export var kind: Kind = Kind.INTERVAL
@export var enemy: EnemyData
@export var spawn_group: StringName = &"north"
@export var start_time: float = 0.0
@export var end_time: float = 60.0
@export var interval: float = 2.0
@export var count: int = 1
@export var max_total_count: int = 30
@export_group("Local stat overrides")
## Absolute values applied after wave multipliers; -1 inherits the wave value.
@export var health_override: float = -1.0
@export var damage_override: float = -1.0
@export var speed_override: float = -1.0
@export var xp_override: float = -1.0


func validate() -> PackedStringArray:
	var errors := super.validate()
	if enemy == null or spawn_group.is_empty():
		errors.append("Enemy reference and spawn group are required")
	if not is_finite(start_time) or not is_finite(end_time) or not is_finite(interval) or start_time < 0 or end_time < start_time or interval <= 0 or count <= 0 or max_total_count <= 0:
		errors.append("Invalid spawn schedule or count")
	for value: float in [health_override, damage_override, speed_override, xp_override]:
		if not is_finite(value) or (value < 0 and value != -1):
			errors.append("Stat overrides must be -1 or finite nonnegative values")
	if health_override == 0 or speed_override == 0:
		errors.append("Health and speed overrides must be positive")
	return errors


func planned_count() -> int:
	if kind == Kind.SINGLE:
		return mini(count, max_total_count)
	if kind not in [Kind.INTERVAL, Kind.BURST] or interval <= 0:
		return 0
	return mini(count * (int(floor((end_time - start_time) / interval + 0.000000001)) + 1), max_total_count)
