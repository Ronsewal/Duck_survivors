@tool
class_name LootTable
extends GameData

@export_group("Loot")
@export_range(0, 10000) var experience_amount: int = 1
@export_range(0.0, 1.0) var experience_chance: float = 1.0
@export_range(0.0, 1.0) var health_chance: float = 0.0
@export_range(0.0, 1.0) var magnet_chance: float = 0.0
@export_range(1.0, 1000.0) var healing_amount: float = 20.0


func validate() -> PackedStringArray:
	var errors := super.validate()
	for chance: float in [experience_chance, health_chance, magnet_chance]:
		if not is_finite(chance) or chance < 0 or chance > 1:
			errors.append("Loot probability must be between 0 and 1")
	if experience_amount < 0:
		errors.append("XP amount cannot be negative")
	if healing_amount <= 0:
		errors.append("Healing amount must be positive")
	return errors
