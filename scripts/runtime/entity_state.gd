class_name EntityState
extends RefCounted
## Per-instance data. Never hold writable state in a shared .tres resource.

var template_id: StringName
var max_health: float
var health: float
var level: int = 1
var ability_levels: Dictionary[StringName, int] = {}
var purchased_upgrades: Array[StringName] = []


func _init(source: GameData = null) -> void:
	if source == null:
		return
	template_id = source.id
	if source is PlayerData:
		max_health = source.max_health
		if source.starting_ability != null:
			ability_levels[source.starting_ability.id] = 1
	elif source is EnemyData:
		max_health = source.max_health
	elif source is BuildingData:
		max_health = source.max_health
	elif source is SoldierData:
		max_health = source.max_health
	health = max_health
