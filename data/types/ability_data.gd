@tool
class_name AbilityData
extends GameData

enum Delivery { PROJECTILE, AREA, AURA, ORBIT, CHAIN, BEAM, DEPLOYABLE, MELEE }
enum Targeting {
	NEAREST, FARTHEST, RANDOM, HIGHEST_HEALTH, LOWEST_HEALTH,
	MOVEMENT_DIRECTION, RANDOM_DIRECTION, SELF, RANDOM_POSITION, ENEMY_CLUSTER,
}

@export_group("Mechanics")
@export var delivery: Delivery = Delivery.PROJECTILE
@export var levels: Array[AbilityLevelData] = []
@export var effects: Array[EffectData] = []
@export var sweep_orbit: bool = false
@export_group("Targeting")
@export var targeting: Targeting = Targeting.NEAREST
@export var requires_line_of_sight: bool = false
@export var targets_ground: bool = true
@export var targets_flying: bool = true
@export_group("Selection")
@export var enabled: bool = true
@export var selection_weight: float = 1.0
@export var tags: PackedStringArray = []
@export_range(0, 100) var max_level: int = 0
@export_range(1, 1000) var min_player_level: int = 1
@export var prerequisites: Array[StringName] = []
@export var exclusive_group: StringName
@export_group("Research and Evolution")
@export var evolution_from: AbilityData
@export var research_requirements: Array[ResearchRequirement] = []
@export_group("Starting Weapon")
## A nonempty name reserves this ability for the starting slot and enables Armory progression.
@export var armory_affix: String = ""
@export_multiline var armory_affix_description: String = ""
@export_group("Presentation")
@export var icon: Texture2D
@export var weapon_art: WeaponArt
@export var projectile_color: Color = Color("f6da82")
@export var projectile_texture: Texture2D
@export var projectile_trail: Texture2D
@export var impact_area_texture: Texture2D
@export_range(1.0, 30.0) var projectile_radius: float = 3.0
@export_group("Attack Presentation")
## In world units, relative to the actor and rotated by the attack axis.
@export var attack_origin_offset: Vector2 = Vector2.ZERO
@export var emitter_texture: Texture2D
@export var emitter_pivot: Vector2
@export var emitter_exit: Vector2
@export var emitter_scale: float = 0.2
@export var phase_texture: Texture2D
@export var secondary_phase_texture: Texture2D
@export var detail_texture: Texture2D
@export_range(1, 16) var phase_frames: int = 1
@export var phase_fps: float = 12.0
@export var phase_pivot: Vector2


func validate() -> PackedStringArray:
	var errors := super.validate()
	if not Delivery.values().has(delivery):
		errors.append("Unknown ability delivery")
	if not Targeting.values().has(targeting):
		errors.append("Unknown ability targeting")
	if not targets_ground and not targets_flying:
		errors.append("Ability must allow at least one movement type")
	if not attack_origin_offset.is_finite() or not emitter_pivot.is_finite() or not emitter_exit.is_finite() or not is_finite(emitter_scale) or emitter_scale <= 0.0:
		errors.append("Invalid attack origin or emitter attachment")
	if not phase_pivot.is_finite() or phase_frames < 1 or not is_finite(phase_fps) or phase_fps <= 0.0:
		errors.append("Invalid attack animation frames or pivot")
	if delivery == Delivery.CHAIN and targeting in [Targeting.MOVEMENT_DIRECTION, Targeting.RANDOM_DIRECTION, Targeting.SELF, Targeting.RANDOM_POSITION]:
		errors.append("Chain requires targeting that selects an enemy")
	# NEAREST is the serialized default for legacy persistent abilities.
	if delivery in [Delivery.AURA, Delivery.ORBIT] and targeting not in [Targeting.SELF, Targeting.NEAREST]:
		errors.append("Aura and Orbit require Self targeting")
	errors.append_array(EffectData.validate_list(effects))
	var base_explosions := _explosion_count(effects)
	if base_explosions > 1:
		errors.append("An ability hit supports at most one Explosion effect")
	if levels.is_empty():
		errors.append("At least one absolute ability level is required")
	for index: int in levels.size():
		if levels[index] == null:
			errors.append("Missing level %d" % (index + 1))
		else:
			for message: String in levels[index].validate():
				errors.append("Level %d: %s" % [index + 1, message])
			if base_explosions <= 1 and base_explosions + _explosion_count(levels[index].effects) > 1:
				errors.append("Level %d: An ability hit supports at most one Explosion effect" % (index + 1))
	if delivery == Delivery.MELEE and phase_frames > 0:
		for texture: Texture2D in [phase_texture, secondary_phase_texture]:
			if texture != null and (phase_pivot.x < 0.0 or phase_pivot.x >= float(texture.get_width()) / phase_frames or phase_pivot.y < 0.0 or phase_pivot.y >= texture.get_height()):
				errors.append("The breath pivot must be inside each animation frame")
				break
	if not is_finite(selection_weight) or selection_weight < 0:
		errors.append("Selection weight cannot be negative")
	if max_level < 0 or max_level > levels.size() or min_player_level < 1:
		errors.append("Invalid maximum level or minimum player level; max_level=0 uses table size")
	for requirement: ResearchRequirement in research_requirements:
		if requirement == null:
			errors.append("Missing research requirement")
		else:
			errors.append_array(requirement.validate())
	if evolution_from != null:
		if research_requirements.is_empty():
			errors.append("Evolution requires a Research building condition")
		var visited: Array[AbilityData] = [self]
		var source: AbilityData = evolution_from
		while source != null:
			if source in visited or source.id == id:
				errors.append("Evolution chain must be acyclic with distinct IDs")
				break
			visited.append(source)
			source = source.evolution_from
	return errors


static func _explosion_count(effect_list: Array[EffectData]) -> int:
	var count := 0
	for effect: EffectData in effect_list:
		if effect != null and effect.kind == EffectData.Kind.EXPLOSION:
			count += 1
	return count


func level_cap() -> int:
	return levels.size() if max_level == 0 else max_level


func attack_offset(axis: Vector2) -> Vector2:
	var offset := attack_origin_offset
	if emitter_texture != null:
		offset += (emitter_exit - emitter_pivot) * emitter_scale
	return offset.rotated(axis.angle())
