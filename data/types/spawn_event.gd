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


func validate() -> PackedStringArray:
	var errors := super.validate()
	if enemy == null or spawn_group.is_empty():
		errors.append("Enemy reference and spawn group are required")
	if start_time < 0 or end_time < start_time or interval <= 0 or count <= 0 or max_total_count <= 0:
		errors.append("Invalid spawn schedule or count")
	return errors
