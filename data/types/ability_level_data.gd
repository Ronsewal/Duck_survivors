@tool
class_name AbilityLevelData
extends Resource
## Absolute values, never a mutable cooldown or a formula tied to player level.

enum DeployableKind { MINE, TRAP, TURRET }

@export var damage: float = 10.0
@export var cooldown: float = 1.0
@export var amount: int = 1
@export var attack_range: float = 350.0
@export var projectile_speed: float = 500.0
@export var lifetime: float = 2.0
@export var pierce: int = 0
@export var bounce: int = 0
## Zero uses the normal attack range.
@export var bounce_range: float = 0.0
@export var global_ricochet: bool = false
## Separation between the origins of the first and last projectiles.
@export var muzzle_spacing: float = 0.0
## Maximum steering speed in radians per second. Zero keeps the initial heading.
@export var homing_strength: float = 0.0
@export_range(0.0, 10000.0) var knockback: float = 0.0
@export_range(0.0, 360.0) var spread_degrees: float = 0.0
@export_range(0.0, 1.0) var critical_chance: float = 0.0
@export var critical_multiplier: float = 2.0
@export_group("Area and orbit")
@export var area_radius: float = 72.0
@export var hit_interval: float = 0.5
@export var orbit_radius: float = 72.0
@export var orbit_speed: float = 3.2
@export var blade_radius: float = 14.0
## Zero keeps the orbit circular.
@export var orbit_outer_radius: float = 0.0
@export_group("Area, beam and persistent hits")
## Area and beam apply once at zero, or pulse for this many seconds.
@export var duration: float = 0.0
@export var repeat_hits: bool = true
## Periodic auras test all occupants on a shared pulse. Contact auras test entry every frame.
@export var aura_periodic: bool = false
@export var beam_length: float = 350.0
@export var beam_width: float = 20.0
## A visual-only flash for an instant beam.
@export var beam_flash_duration: float = 0.0
@export var beam_scan_duration: float = 0.0
@export_range(0.0, 180.0) var beam_scan_min_degrees: float = 15.0
@export_range(0.0, 180.0) var beam_scan_max_degrees: float = 75.0
@export_group("Chain")
@export var chain_jump_range: float = 120.0
@export var chain_damage_multiplier: float = 0.8
@export var chain_flash_duration: float = 0.0
@export var chain_link_duration: float = 0.0
@export var chain_link_width: float = 12.0
@export var chain_link_damage: float = 11.0
@export_group("Deployable")
@export var deployable_kind: DeployableKind = DeployableKind.MINE
## Positive fuse radius enables staged mines. Legacy mines use the blast radius.
@export var mine_trigger_radius: float = 0.0
@export var mine_arm_time: float = 0.0
@export var mine_pull_duration: float = 0.0
@export var mine_pull_radius: float = 100.0
@export var mine_pull_speed: float = 100.0
@export_group("Melee")
@export_range(1.0, 360.0) var swing_degrees: float = 100.0
@export_range(0, 10) var knockback_collisions: int = 0
## A positive tick count enables a sustained sector over duration.
@export var breath_ticks: int = 0
@export var breath_core_duration: float = 0.0
@export var breath_core_ticks: int = 2
@export var breath_core_range: float = 180.0
@export_range(1.0, 360.0) var breath_core_degrees: float = 24.0
@export var breath_finish_damage: float = 24.0
@export_group("Projectile Impact Area")
@export var impact_area_duration: float = 0.0
@export var impact_area_radius: float = 60.0
@export var impact_area_damage: float = 3.0
@export var impact_area_interval: float = 0.5
@export_group("Effects")
@export var effects: Array[EffectData] = []
@export_group("Presentation")
## Overrides the held sprite for this rank of the primary weapon.
@export var weapon_art: WeaponArt


func validate() -> PackedStringArray:
	var errors := PackedStringArray()
	for property: Dictionary in get_property_list():
		if (int(property.usage) & PROPERTY_USAGE_SCRIPT_VARIABLE) != 0:
			var value: Variant = get(property.name)
			if value is float and not is_finite(value):
				errors.append("%s must be finite" % property.name)
	if not is_finite(damage) or not is_finite(cooldown) or damage < 0 or cooldown <= 0 or amount < 1 or attack_range <= 0 or projectile_speed <= 0 or lifetime <= 0 or pierce < 0:
		errors.append("Invalid absolute ability level values")
	if area_radius <= 0 or hit_interval <= 0 or orbit_radius <= 0 or blade_radius <= 0 or not is_finite(orbit_speed):
		errors.append("Invalid area or orbit geometry/timing")
	if spread_degrees < 0 or spread_degrees > 360 or critical_chance < 0 or critical_chance > 1 or critical_multiplier < 1:
		errors.append("Invalid total spread angle or critical parameters")
	if bounce < 0 or homing_strength < 0 or knockback < 0 or duration < 0:
		errors.append("Bounce, homing strength, knockback and duration must be nonnegative")
	if bounce_range < 0 or muzzle_spacing < 0 or swing_degrees <= 0 or swing_degrees > 360 or knockback_collisions < 0 or knockback_collisions > 10:
		errors.append("Invalid ricochet or melee geometry")
	if impact_area_duration < 0 or impact_area_radius <= 0 or impact_area_damage < 0 or impact_area_interval <= 0:
		errors.append("Invalid projectile impact area")
	if beam_length <= 0 or beam_width <= 0 or chain_jump_range <= 0 or chain_damage_multiplier < 0:
		errors.append("Invalid beam dimensions or chain parameters")
	if deployable_kind not in DeployableKind.values():
		errors.append("Unknown deployable kind")
	if orbit_outer_radius < 0.0 or (orbit_outer_radius > 0.0 and orbit_outer_radius < orbit_radius):
		errors.append("Outer orbit cannot be smaller than the base orbit")
	if beam_flash_duration < 0.0 or beam_scan_duration < 0.0 or beam_scan_min_degrees < 0.0 or beam_scan_max_degrees > 180.0 or beam_scan_min_degrees > beam_scan_max_degrees:
		errors.append("Invalid beam flash or scan")
	if chain_flash_duration < 0.0 or chain_link_duration < 0.0 or chain_link_width <= 0.0 or chain_link_damage < 0.0:
		errors.append("Invalid conductive link")
	if mine_arm_time < 0.0 or mine_trigger_radius < 0.0 or mine_pull_duration < 0.0 or mine_pull_radius <= 0.0 or mine_pull_speed <= 0.0:
		errors.append("Invalid mine fuse or gravity pull")
	if breath_ticks < 0 or (breath_ticks > 0 and duration <= 0.0) or breath_core_duration < 0.0 or breath_core_ticks < 1 or breath_core_range <= 0.0 or breath_core_degrees <= 0.0 or breath_core_degrees > 360.0 or breath_finish_damage < 0.0:
		errors.append("Invalid breath phases")
	errors.append_array(EffectData.validate_list(effects))
	return errors
