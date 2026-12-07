@tool
class_name AttackData
extends GameData

enum Kind { MELEE, RANGED, AREA, CHARGE, SUICIDE }

@export_group("Attack")
@export var kind: Kind = Kind.MELEE
@export_range(0.0, 10000.0) var damage: float = 5.0
@export_range(0.01, 60.0) var cooldown: float = 1.0
@export_range(1.0, 2000.0) var attack_range: float = 45.0
@export var requires_line_of_sight: bool = true
@export_range(0.0, 10.0) var windup: float = 0.15
@export_range(0.0, 10.0) var recovery: float = 0.1
@export var interruptible_by_knockback: bool = false
@export var knockback: float = 0.0
@export_group("Ranged")
@export var projectile_speed: float = 260.0
@export var projectile_lifetime: float = 4.0
@export_range(1, 64) var projectile_count: int = 1
@export_range(0.0, 360.0) var spread_degrees: float = 0.0
@export_group("Area / Suicide")
@export var area_radius: float = 80.0
@export_group("Charge")
@export var charge_speed: float = 420.0
@export var charge_duration: float = 0.55
## Optional explicit distance in world units. Zero uses speed times duration.
@export var charge_distance: float = 0.0
@export_group("Presentation")
@export var show_telegraph: bool = true
@export var telegraph_color := Color("f3c67a")
@export var attack_sound: AudioStream
@export var projectile_texture: Texture2D
@export_range(1.0, 30.0) var projectile_radius: float = 3.0
## Optional self-finishing Node2D scene played at the attacker on execution.
@export var attack_visual: PackedScene


func dash_duration() -> float:
	return charge_distance / charge_speed if charge_distance > 0 else charge_duration


func reach_from_center(body_radius: float) -> float:
	var reach := attack_range + body_radius
	if kind in [Kind.AREA, Kind.SUICIDE]:
		return minf(reach, area_radius)
	return reach


func validate() -> PackedStringArray:
	var errors := super.validate()
	if not is_finite(damage) or damage < 0 or not is_finite(cooldown) or cooldown <= 0 or not is_finite(attack_range) or attack_range <= 0:
		errors.append("Damage must be nonnegative; cooldown and range must be positive")
	if windup < 0 or recovery < 0 or projectile_speed <= 0 or projectile_lifetime <= 0:
		errors.append("Invalid attack timing or projectile parameters")
	if knockback < 0 or charge_distance < 0 or projectile_count < 1 or projectile_count > 64 or spread_degrees < 0 or spread_degrees > 360:
		errors.append("Invalid knockback, charge distance, projectile count or spread")
	if kind < Kind.MELEE or kind > Kind.SUICIDE:
		errors.append("Unknown attack kind")
	if area_radius <= 0 or charge_speed <= 0 or charge_duration <= 0:
		errors.append("Area radius, charge speed and duration must be positive")
	return errors
