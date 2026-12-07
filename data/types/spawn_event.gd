@tool
class_name SpawnEvent
extends GameData

enum Kind { INTERVAL, BURST, PROGRESSIVE, SINGLE, CONDITIONAL }
enum Condition { BOSS_HEALTH, GROUP_DESTROYED }
enum Formation { RANDOM, LINE, COLUMN, CLUSTER, ARC, CIRCLE }

@export_group("Schedule")
@export var kind: Kind = Kind.INTERVAL
@export var enemy: EnemyData
@export var spawn_group: StringName = &"north"
@export var start_time: float = 0.0
@export var end_time: float = 60.0
@export var interval: float = 2.0
@export var count: int = 1
@export var max_total_count: int = 30
## For a single boss or guaranteed elite, warn this many seconds before the scheduled spawn.
@export var warning_lead_time: float = 0.0
@export_group("Progressive intensity")
## Linear interpolation by batch index, including both endpoints.
@export var progressive_batches: int = 5
@export var final_interval: float = 1.0
@export var final_count: int = 3
@export_group("Seeded variation")
## Empty uses enemy; otherwise choose uniformly once per scheduled unit.
@export var enemy_variants: Array[EnemyData] = []
@export var random_delay: float = 0.0
## On success, optionally replace the chosen template and apply an elite modifier.
@export_range(0.0, 1.0, 0.01) var elite_chance: float = 0.0
@export var elite_enemy: EnemyData
@export var elite_modifier: EliteModifier
@export_group("Conditional trigger")
## end_time is the mandatory deadline; an unmet condition is cancelled (DEC05).
@export var condition: Condition = Condition.BOSS_HEALTH
## The event whose entire spawned group must die, or whose single boss is watched.
@export var condition_event_id: StringName
@export_range(0.0, 1.0, 0.01) var boss_health_ratio: float = 0.5
@export_group("Formation")
@export var formation: Formation = Formation.RANDOM
@export var spacing: float = 48.0
@export var rotation_degrees: float = 0.0
@export_group("Local stat overrides")
## Absolute values applied after wave multipliers; -1 inherits the wave value.
@export var health_override: float = -1.0
@export var damage_override: float = -1.0
@export var speed_override: float = -1.0
@export var xp_override: float = -1.0


func validate() -> PackedStringArray:
	var errors := super.validate()
	if kind < Kind.INTERVAL or kind > Kind.CONDITIONAL:
		errors.append("Unsupported spawn event kind")
	if enemy == null or spawn_group.is_empty():
		errors.append("Enemy reference and spawn group are required")
	if not is_finite(start_time) or not is_finite(end_time) or not is_finite(interval) or start_time < 0 or end_time < start_time or interval <= 0 or count <= 0 or max_total_count <= 0:
		errors.append("Invalid spawn schedule or count")
	if not is_finite(warning_lead_time) or warning_lead_time < 0 or warning_lead_time > start_time:
		errors.append("Warning lead time must fit before the scheduled start")
	elif warning_lead_time > 0 and (kind != Kind.SINGLE or planned_count() != 1 or (not has_boss() and elite_chance != 1.0)):
		errors.append("Advance warnings require a single boss or guaranteed elite")
	for value: float in [health_override, damage_override, speed_override, xp_override]:
		if not is_finite(value) or (value < 0 and value != -1):
			errors.append("Stat overrides must be -1 or finite nonnegative values")
	if health_override == 0 or speed_override == 0:
		errors.append("Health and speed overrides must be positive")
	if kind == Kind.PROGRESSIVE and (progressive_batches <= 0 or final_count <= 0 or not is_finite(final_interval) or final_interval <= 0):
		errors.append("Progressive batches, final count and interval must be positive and finite")
	if not is_finite(random_delay) or random_delay < 0:
		errors.append("Random delay must be finite and nonnegative")
	if not is_finite(elite_chance) or elite_chance < 0 or elite_chance > 1:
		errors.append("Elite chance must be 0..1")
	if elite_chance > 0 and elite_enemy == null and elite_modifier == null:
		errors.append("Positive elite chance requires an elite template or modifier")
	if enemy_variants.has(null):
		errors.append("Enemy variants cannot contain missing templates")
	if kind == Kind.CONDITIONAL:
		if condition not in [Condition.BOSS_HEALTH, Condition.GROUP_DESTROYED]:
			errors.append("Unsupported conditional trigger")
		if condition_event_id.is_empty() or condition_event_id == id:
			errors.append("Conditional event requires a different dependency event ID")
		if not is_finite(boss_health_ratio) or boss_health_ratio <= 0 or boss_health_ratio >= 1:
			errors.append("Boss health ratio must be finite and strictly between 0 and 1")
	if formation < Formation.RANDOM or formation > Formation.CIRCLE or not is_finite(spacing) or spacing <= 0 or not is_finite(rotation_degrees):
		errors.append("Formation requires a supported shape, positive finite spacing and finite rotation")
	if formation != Formation.RANDOM:
		for template: EnemyData in templates():
			if template != null and spacing < template.collision_radius * 2:
				errors.append("Formation spacing must fit the largest enemy diameter")
	return errors


func planned_count() -> int:
	if kind == Kind.PROGRESSIVE:
		var total := 0
		for batch: Dictionary in batches():
			total += int(batch.count)
		return total
	if kind in [Kind.SINGLE, Kind.CONDITIONAL]:
		return mini(count, max_total_count)
	if kind not in [Kind.INTERVAL, Kind.BURST] or interval <= 0:
		return 0
	return mini(count * (int(floor((end_time - start_time) / interval + 0.000000001)) + 1), max_total_count)


func batches() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if kind != Kind.PROGRESSIVE or progressive_batches <= 0 or interval <= 0 or final_interval <= 0:
		return result
	var due := start_time
	var total := 0
	for index: int in progressive_batches:
		if due > end_time + 0.000000001 or total >= max_total_count:
			break
		var weight := float(index) / maxi(1, progressive_batches - 1)
		var amount := mini(maxi(1, int(round(lerpf(count, final_count, weight)))), max_total_count - total)
		result.append({"due": due, "count": amount})
		total += amount
		due += lerpf(interval, final_interval, minf(1.0, float(index) / maxi(1, progressive_batches - 2)))
	return result


func templates() -> Array[EnemyData]:
	var result: Array[EnemyData] = [enemy]
	result.append_array(enemy_variants)
	if elite_chance > 0 and elite_enemy != null:
		result.append(elite_enemy)
	return result


func has_boss() -> bool:
	return templates().any(func(template: EnemyData) -> bool: return template is BossData)


func formation_offsets(amount: int) -> Array[Vector2]:
	var result: Array[Vector2] = []
	var columns := maxi(1, int(ceil(sqrt(amount))))
	for index: int in amount:
		var point := Vector2.ZERO
		var centered := index - (amount - 1) / 2.0
		match formation:
			Formation.LINE:
				point.x = centered * spacing
			Formation.COLUMN:
				point.y = centered * spacing
			Formation.CLUSTER:
				point = Vector2(index % columns - (columns - 1) / 2.0, int(index / columns) - (ceil(float(amount) / columns) - 1) / 2.0) * spacing
			Formation.ARC, Formation.CIRCLE:
				if amount > 1:
					var step := PI / (amount - 1) if formation == Formation.ARC else TAU / amount
					var radius := spacing / (2.0 * sin(step / 2.0))
					var angle := -PI / 2.0 + step * index
					point = Vector2.from_angle(angle) * radius
		result.append(point.rotated(deg_to_rad(rotation_degrees)))
	return result
