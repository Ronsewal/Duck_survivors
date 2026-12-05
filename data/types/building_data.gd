class_name BuildingData
extends GameData

enum Module { HEADQUARTERS, DEFENSE, PRODUCTION, PERK, FORTIFICATION, RESEARCH, HEALING }

@export_group("Geometry")
@export var footprint: Vector2 = Vector2(100, 80)
@export var blocks_movement: bool = true
@export var preview_color: Color = Color("647d96")
@export_group("Stats")
@export var max_health: float = 150.0
@export var armor: float = 0.0
@export var targetable: bool = true
@export_group("Modules and economy")
@export var modules: Array[Module] = []
@export var construction_cost: int = 0
@export var production_per_night: int = 0
@export var upgrades: UpgradeTree
@export var perks: Array[PerkData] = []


func is_headquarters() -> bool:
	return Module.HEADQUARTERS in modules


func validate() -> PackedStringArray:
	var errors := super.validate()
	if max_health <= 0 or footprint.x <= 0 or footprint.y <= 0:
		errors.append("Building health and footprint must be positive")
	if construction_cost < 0 or production_per_night < 0:
		errors.append("Building costs and production cannot be negative")
	if production_per_night > 0 and Module.PRODUCTION not in modules:
		errors.append("Production requires the production module")
	return errors
