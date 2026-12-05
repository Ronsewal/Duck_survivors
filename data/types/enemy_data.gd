class_name EnemyData
extends GameData

@export_group("Stats")
@export var max_health: float = 40.0
@export var movement_speed: float = 85.0
@export var collision_radius: float = 18.0
@export_group("AI")
@export var can_distract: bool = true
@export var detection_radius: float = 180.0
@export var leash_radius: float = 260.0
@export var flying: bool = false
@export_group("References")
@export var attack: AttackData
@export var loot: LootTable


func validate() -> PackedStringArray:
	var errors := super.validate()
	if max_health <= 0 or movement_speed <= 0 or collision_radius <= 0:
		errors.append("Enemy health, speed and collision radius must be positive")
	if attack == null or loot == null:
		errors.append("Enemy attack and loot table are required")
	if detection_radius < 0 or leash_radius < 0:
		errors.append("AI radii cannot be negative")
	return errors
