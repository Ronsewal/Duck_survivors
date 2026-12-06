@tool
class_name PerkData
extends GameData

enum Operation { FLAT, PERCENT, MULTIPLIER }
enum Target { PLAYER, ALL_ABILITIES, STARTING_ABILITY, ABILITY, TAG, DEFENSE }

const PLAYER_STATS: PackedStringArray = ["max_health", "armor", "health_regeneration", "dodge_chance", "movement_speed", "experience_multiplier", "pickup_radius", "luck", "ghost_duration"]
const DEFENSE_STATS: PackedStringArray = ["max_health", "armor", "health_regeneration", "dodge_chance"]
const ABILITY_STATS: PackedStringArray = ["damage", "cooldown", "critical_chance", "critical_multiplier", "amount", "projectile_speed", "pierce", "bounce", "area", "duration", "range", "hit_interval", "orbit_speed", "spread", "status_efficiency", "knockback"]

@export_group("Combat modifier")
@export_enum("damage", "cooldown", "critical_chance", "critical_multiplier", "amount", "projectile_speed", "pierce", "bounce", "area", "duration", "range", "hit_interval", "orbit_speed", "spread", "status_efficiency", "knockback", "max_health", "armor", "health_regeneration", "dodge_chance", "movement_speed", "experience_multiplier", "pickup_radius", "luck", "ghost_duration") var stat: String = "damage"
@export var operation: Operation = Operation.FLAT
@export var target: Target = Target.ALL_ABILITIES
@export var ability_id: StringName
@export var ability_tag: StringName
@export var defense_building_ids: Array[StringName] = []
@export var icon: Texture2D
# Legacy configurations retain a default value; new content uses PerkAssignment.
@export var value: float = 1.0
@export var local_radius: float = 0.0
@export var required_upgrades: Array[StringName] = []


func validate() -> PackedStringArray:
	var errors := super.validate()
	if stat not in PLAYER_STATS and stat not in ABILITY_STATS:
		errors.append("Only supported combat stats may be modified; economic stats are forbidden")
	if target < Target.PLAYER or target > Target.DEFENSE or operation < Operation.FLAT or operation > Operation.MULTIPLIER:
		errors.append("Invalid perk operation or target")
	if (target == Target.PLAYER and stat not in PLAYER_STATS) or (target == Target.DEFENSE and stat not in ABILITY_STATS and stat not in DEFENSE_STATS) or (target not in [Target.PLAYER, Target.DEFENSE] and stat not in ABILITY_STATS):
		errors.append("Perk stat is incompatible with its target")
	if target == Target.ABILITY and ability_id.is_empty():
		errors.append("Specific ability target requires an ID")
	if target == Target.TAG and ability_tag.is_empty():
		errors.append("Tag target requires a tag")
	if target == Target.DEFENSE and defense_building_ids.is_empty():
		errors.append("Defense bonuses require explicit building IDs")
	for building_id: StringName in defense_building_ids:
		if building_id.is_empty():
			errors.append("Empty defense building ID")
	for upgrade_id: StringName in required_upgrades:
		if upgrade_id.is_empty():
			errors.append("Empty perk upgrade condition")
	if not is_finite(value) or not is_finite(local_radius) or local_radius < 0 or (operation == Operation.MULTIPLIER and value < 0):
		errors.append("Invalid perk value or radius")
	return errors
