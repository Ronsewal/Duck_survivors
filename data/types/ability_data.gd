class_name AbilityData
extends GameData

enum Delivery { PROJECTILE, AREA, AURA, ORBIT, CHAIN, BEAM, DEPLOYABLE }

@export_group("Mechanics")
@export var delivery: Delivery = Delivery.PROJECTILE
@export var levels: Array[AbilityLevelData] = []
@export var effects: Array[EffectData] = []
@export_group("Selection")
@export var enabled: bool = true
@export var selection_weight: float = 1.0
@export var tags: PackedStringArray = []
@export_range(0, 100) var max_level: int = 0
@export_range(1, 1000) var min_player_level: int = 1
@export var prerequisites: Array[StringName] = []
@export var exclusive_group: StringName
@export_group("Presentation")
@export var icon: Texture2D
@export var projectile_color: Color = Color("f6da82")
@export_range(1.0, 30.0) var projectile_radius: float = 3.0


func validate() -> PackedStringArray:
	var errors := super.validate()
	if levels.is_empty():
		errors.append("At least one absolute ability level is required")
	for index: int in levels.size():
		if levels[index] == null:
			errors.append("Missing level %d" % (index + 1))
		else:
			for message: String in levels[index].validate():
				errors.append("Level %d: %s" % [index + 1, message])
	if selection_weight < 0:
		errors.append("Selection weight cannot be negative")
	if max_level < 0 or max_level > levels.size() or min_player_level < 1:
		errors.append("Invalid maximum level or minimum player level; max_level=0 uses table size")
	return errors


func level_cap() -> int:
	return levels.size() if max_level == 0 else max_level
