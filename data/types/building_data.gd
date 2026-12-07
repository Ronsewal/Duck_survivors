@tool
class_name BuildingData
extends GameData

enum Module { HEADQUARTERS, DEFENSE, PRODUCTION, PERK, FORTIFICATION, RESEARCH, HEALING, GARRISON }

@export_group("Geometry")
@export var footprint: Vector2 = Vector2(100, 80)
@export var square_foundation: bool = false
@export var hitbox_size: Vector2 = Vector2.ZERO
@export var blocks_movement: bool = true
@export_group("Presentation")
@export var texture: Texture2D
@export var destroyed_texture: Texture2D
@export var destroyed_visual_shift: Vector2 = Vector2.ZERO
@export var night_overlay: Texture2D
## Optional built and destroyed animations.
@export var sprite_frames: SpriteFrames
@export var shadow_radii := Vector2(44, 18)
@export var shadow_offset := Vector2(4, 8)
@export var visual_scale: Vector2 = Vector2.ONE
@export var visual_offset: Vector2 = Vector2.ZERO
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
@export var perk_assignments: Array[PerkAssignment] = []
@export var defenses: Array[DefenseData] = []
@export var healing: HealingData
@export var garrison: GarrisonData


func is_headquarters() -> bool:
	return Module.HEADQUARTERS in modules


func damage_size() -> Vector2:
	return footprint if hitbox_size == Vector2.ZERO else hitbox_size


func validate() -> PackedStringArray:
	var errors := super.validate()
	if max_health <= 0 or not footprint.is_finite() or footprint.x <= 0 or footprint.y <= 0:
		errors.append("Building health and footprint must be positive")
	if not hitbox_size.is_finite() or (hitbox_size != Vector2.ZERO and (hitbox_size.x <= 0 or hitbox_size.y <= 0)):
		errors.append("Hitbox size must be zero (use footprint) or positive")
	if not visual_scale.is_finite() or visual_scale.x <= 0 or visual_scale.y <= 0 or not visual_offset.is_finite():
		errors.append("Invalid building presentation transform")
	if armor < 0 or armor > 1:
		errors.append("Building armor must be a fraction between zero and one")
	if construction_cost < 0 or production_per_night < 0:
		errors.append("Building costs and production cannot be negative")
	if production_per_night > 0 and Module.PRODUCTION not in modules:
		errors.append("Production requires the production module")
	for kind: Module in modules:
		if modules.count(kind) > 1:
			errors.append("Duplicate entry in modules: %s" % kind)
			break
	if (Module.HEALING in modules) != (healing != null):
		errors.append("Healing module requires a healing configuration and vice versa")
	if healing != null:
		errors.append_array(healing.validate())
	if (Module.GARRISON in modules) != (garrison != null):
		errors.append("Garrison module requires a garrison configuration and vice versa")
	if garrison != null:
		errors.append_array(garrison.validate())
	if Module.DEFENSE in modules and defenses.is_empty():
		errors.append("Defense module requires at least one weapon mount")
	if not defenses.is_empty() and Module.DEFENSE not in modules:
		errors.append("Weapon mounts require the defense module")
	for defense: DefenseData in defenses:
		if defense == null:
			errors.append("Missing defense mount")
		else:
			errors.append_array(defense.validate())
	if upgrades != null:
		errors.append_array(upgrades.validate())
	for perk: PerkData in perks:
		if perk == null:
			errors.append("Missing building perk")
		else:
			errors.append_array(perk.validate())
	for assignment: PerkAssignment in perk_assignments:
		if assignment == null:
			errors.append("Missing perk assignment")
		else:
			errors.append_array(assignment.validate())
	return errors
