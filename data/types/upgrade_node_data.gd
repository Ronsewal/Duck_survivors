class_name UpgradeNodeData
extends GameData

@export_group("Upgrade")
@export var cost: int = 0
@export var prerequisites: Array[StringName] = []
@export var exclusive_group: StringName
@export var perks: Array[PerkData] = []


func validate() -> PackedStringArray:
	var errors := super.validate()
	if cost < 0:
		errors.append("Upgrade cost cannot be negative")
	return errors
