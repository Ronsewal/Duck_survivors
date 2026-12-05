class_name EconomyData
extends GameData

@export_group("Initial balance")
@export var starting_coins: int = 200


func validate() -> PackedStringArray:
	var errors := super.validate()
	if starting_coins < 0:
		errors.append("Starting coins cannot be negative")
	return errors
