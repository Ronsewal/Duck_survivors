@tool
class_name UpgradeNodeData
extends GameData

@export_group("Upgrade")
@export var cost: int = 0
@export var prerequisites: Array[StringName] = []
@export var exclusive_group: StringName
@export var required_wave: int = 1
@export var required_buildings: Array[StringName] = []
@export var max_purchases: int = 1
@export_group("Effects per purchase")
@export var stat_changes: Dictionary[StringName, float] = {}
## Zero leaves the starting weapon unchanged. Rank one is its base configuration.
@export_range(0, 100) var starting_weapon_rank: int = 0
@export var add_modules: Array[BuildingData.Module] = []
@export var remove_modules: Array[BuildingData.Module] = []
@export var remove_defenses: Array[StringName] = []
@export var add_defenses: Array[DefenseData] = []
## Assign when enabling Healing, or to replace an existing module's parameters.
@export var healing: HealingData
@export var perks: Array[PerkData] = []
@export var perk_assignments: Array[PerkAssignment] = []
@export var remove_perks: Array[StringName] = []
@export var texture: Texture2D
@export var preview_color: Color = Color.TRANSPARENT


func validate() -> PackedStringArray:
	var errors := super.validate()
	if cost < 0 or required_wave < 1 or max_purchases < 1 or starting_weapon_rank < 0:
		errors.append("Upgrade cost must be nonnegative; wave and purchase limit positive")
	for stat: StringName in stat_changes:
		if stat not in [&"max_health", &"armor", &"production_per_night"] or not is_finite(stat_changes[stat]):
			errors.append("Invalid building stat change: %s" % stat)
	if BuildingData.Module.HEADQUARTERS in add_modules or BuildingData.Module.HEADQUARTERS in remove_modules:
		errors.append("Upgrades cannot change headquarters identity")
	for kind: BuildingData.Module in add_modules:
		if kind in remove_modules:
			errors.append("Cannot both add and remove a module")
	if healing != null:
		errors.append_array(healing.validate())
		if BuildingData.Module.HEALING in remove_modules:
			errors.append("Cannot configure and remove Healing in the same upgrade")
	for defense: DefenseData in add_defenses:
		if defense == null:
			errors.append("Missing upgrade defense")
		else:
			errors.append_array(defense.validate())
	for perk: PerkData in perks:
		if perk == null:
			errors.append("Missing upgrade perk")
		else:
			errors.append_array(perk.validate())
	for required: StringName in required_buildings:
		if required.is_empty():
			errors.append("Empty building requirement")
	for assignment: PerkAssignment in perk_assignments:
		if assignment == null:
			errors.append("Missing upgrade perk assignment")
		else:
			errors.append_array(assignment.validate())
	return errors
