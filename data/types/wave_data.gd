@tool
class_name WaveData
extends GameData

@export_group("Wave")
@export var spawn_duration: float = 60.0
@export var max_alive_enemies: int = 200
@export var events: Array[SpawnEvent] = []
## -1 inherits EconomyData; zero explicitly disables the optional reward.
@export var reward_override: int = -1
@export var seed: int = 1
## The campaign ends here unless a Sandbox range explicitly overrides it.
@export var final_wave: bool = false
@export var music: AudioStream
@export var health_multiplier: float = 1.0
@export var damage_multiplier: float = 1.0
@export var speed_multiplier: float = 1.0
@export var xp_multiplier: float = 1.0


func validate() -> PackedStringArray:
	var errors := super.validate()
	if reward_override < -1:
		errors.append("Wave reward override must be -1 or nonnegative")
	if not is_finite(spawn_duration) or spawn_duration <= 0 or max_alive_enemies <= 0:
		errors.append("Wave duration and alive limit must be positive")
	for value: float in [health_multiplier, damage_multiplier, speed_multiplier, xp_multiplier]:
		if not is_finite(value) or value < 0:
			errors.append("Wave multipliers must be finite and nonnegative")
	if health_multiplier == 0 or speed_multiplier == 0:
		errors.append("Health and speed multipliers must be positive")
	var ids: Array[StringName] = []
	for event: SpawnEvent in events:
		if event == null:
			errors.append("Missing spawn event")
		elif event.end_time > spawn_duration:
			errors.append("Event %s ends beyond the spawn duration" % event.id)
		if event != null:
			if event.id in ids:
				errors.append("Duplicate spawn event ID: %s" % event.id)
			ids.append(event.id)
	for event: SpawnEvent in events:
		if event == null or event.kind != SpawnEvent.Kind.CONDITIONAL:
			continue
		var dependency := find_event(event.condition_event_id)
		if dependency == null:
			errors.append("Missing dependency for event %s" % event.id)
			continue
		if dependency.start_time > event.end_time:
			errors.append("Dependency starts after conditional deadline: %s" % event.id)
		if event.condition == SpawnEvent.Condition.BOSS_HEALTH:
			if dependency.kind != SpawnEvent.Kind.SINGLE or dependency.planned_count() != 1:
				errors.append("Boss condition requires a single boss event: %s" % event.id)
			for template: EnemyData in dependency.templates():
				if not template is BossData:
					errors.append("Boss dependency must always spawn a boss: %s" % event.id)
		var visited: Array[StringName] = [event.id]
		while dependency != null and dependency.kind == SpawnEvent.Kind.CONDITIONAL:
			if dependency.id in visited:
				errors.append("Conditional dependency cycle: %s" % event.id)
				break
			visited.append(dependency.id)
			dependency = find_event(dependency.condition_event_id)
	return errors


func find_event(event_id: StringName) -> SpawnEvent:
	for event: SpawnEvent in events:
		if event != null and event.id == event_id:
			return event
	return null
