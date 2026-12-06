class_name WaveData
extends GameData

@export_group("Wave")
@export var spawn_duration: float = 60.0
@export var max_alive_enemies: int = 200
@export var events: Array[SpawnEvent] = []
## -1 inherits EconomyData; zero explicitly disables the optional reward.
@export var reward_override: int = -1


func validate() -> PackedStringArray:
	var errors := super.validate()
	if reward_override < -1:
		errors.append("Wave reward override must be -1 or nonnegative")
	if spawn_duration <= 0 or max_alive_enemies <= 0:
		errors.append("Wave duration and alive limit must be positive")
	for event: SpawnEvent in events:
		if event == null:
			errors.append("Missing spawn event")
		elif event.end_time > spawn_duration:
			errors.append("Event %s ends beyond the spawn duration" % event.id)
	return errors
