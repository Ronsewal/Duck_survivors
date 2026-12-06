@tool
class_name EconomyData
extends GameData

@export_group("Initial balance")
@export var starting_coins: int = 200
@export_group("Wave completion")
@export var wave_reward: int = 0


func validate() -> PackedStringArray:
	var errors := super.validate()
	if starting_coins < 0:
		errors.append("Starting coins cannot be negative")
	if wave_reward < 0:
		errors.append("Wave reward cannot be negative")
	return errors
