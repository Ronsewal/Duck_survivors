@tool
class_name PlayerData
extends GameData

@export_group("Movement")
@export_range(1.0, 2000.0) var movement_speed: float = 150.0
@export_range(1.0, 10000.0) var acceleration: float = 1500.0
@export_range(1.0, 10000.0) var deceleration: float = 1500.0
@export_group("Geometry")
@export_range(1.0, 100.0) var collision_radius: float = 20.0
@export_range(1.0, 100.0) var hitbox_radius: float = 18.0
@export_group("Health")
@export_range(1.0, 100000.0) var max_health: float = 100.0
@export_range(0.0, 1.0) var armor: float = 0.0
@export_range(0.0, 1.0) var dodge_chance: float = 0.0
@export_range(0.0, 10000.0) var health_regeneration: float = 0.0
@export_range(0.1, 60.0) var ghost_duration: float = 5.0
@export_range(0.0, 10.0) var revive_invulnerability: float = 1.0
@export_range(4.0, 64.0) var revive_search_step: float = 16.0
@export_range(8, 1024) var revive_queries_per_frame: int = 128
@export_group("Combat")
@export_range(0.0, 10.0, 0.01) var damage_bonus: float = 0.0
@export_range(0.0, 10000.0) var flat_damage_bonus: float = 0.0
@export_range(0.0, 0.99, 0.01) var cooldown_reduction: float = 0.0
@export_range(0.0, 1.0, 0.01) var critical_chance_bonus: float = 0.0
@export var luck: float = 0.0
@export_group("Input")
@export_range(20.0, 300.0) var joystick_radius: float = 120.0
@export_range(0.0, 0.9) var joystick_dead_zone: float = 0.15
@export_group("Progression")
@export var experience: ExperienceData
@export var starting_ability: AbilityData
@export_range(0, 4) var additional_ability_slots: int = 4
@export_range(1, 3) var levelup_choices: int = 3
@export_range(0, 20) var rerolls_per_session: int = 3
@export_range(0.0, 100.0) var fallback_damage_bonus: float = 1.0
@export_range(1.0, 500.0) var pickup_radius: float = 50.0
@export_range(1.0, 2000.0) var pickup_speed: float = 300.0
@export_range(0.0, 10.0) var experience_multiplier: float = 1.0
@export_group("Presentation")
@export var texture: Texture2D
## Optional idle, walk and ghost animations. Missing states use the PNG or idle frames.
@export var sprite_frames: SpriteFrames
@export var visual_scale: Vector2 = Vector2.ONE
@export var visual_offset: Vector2 = Vector2(0, -16)
@export var weapon_offset: Vector2 = Vector2(24, -12)
@export var weapon_art: WeaponArt
@export var muzzle_offset := Vector2(28, 0)
@export var mirror_facing := true
@export_range(0, 12, 0.1) var bob_height := 2.0
## World-space half-width and half-height. Zero disables the shadow for baked art.
@export var shadow_radii := Vector2.ZERO
@export var shadow_offset := Vector2.ZERO


func validate() -> PackedStringArray:
	var errors := super.validate()
	if not is_finite(movement_speed) or movement_speed <= 0 or acceleration <= 0 or deceleration <= 0:
		errors.append("Movement speed, acceleration and deceleration must be positive")
	if not is_finite(max_health) or max_health <= 0 or collision_radius <= 0 or hitbox_radius <= 0:
		errors.append("Health and geometry must be positive")
	if joystick_radius <= 0 or joystick_dead_zone < 0 or joystick_dead_zone >= 1:
		errors.append("Invalid joystick radius or dead zone")
	if ghost_duration <= 0 or revive_invulnerability < 0 or revive_search_step <= 0 or revive_queries_per_frame <= 0:
		errors.append("Invalid Ghost timing or safe-position search budget")
	if pickup_radius <= 0 or pickup_speed <= 0 or experience_multiplier < 0:
		errors.append("Invalid pickup or XP multiplier")
	if additional_ability_slots < 0 or additional_ability_slots > 4 or levelup_choices < 1 or levelup_choices > 3 or rerolls_per_session < 0 or fallback_damage_bonus < 0:
		errors.append("Invalid slot count or Level Up configuration")
	if experience == null or starting_ability == null:
		errors.append("Experience and starting ability are required")
	if not is_finite(damage_bonus) or damage_bonus < 0 or not is_finite(flat_damage_bonus) or flat_damage_bonus < 0:
		errors.append("Damage bonuses must be finite and nonnegative")
	if not is_finite(cooldown_reduction) or cooldown_reduction < 0 or cooldown_reduction >= 1 or not is_finite(critical_chance_bonus) or critical_chance_bonus < 0 or critical_chance_bonus > 1 or not is_finite(luck):
		errors.append("Invalid cooldown reduction, critical chance bonus, or luck")
	if not visual_scale.is_finite() or visual_scale.x <= 0 or visual_scale.y <= 0 or not visual_offset.is_finite() or not weapon_offset.is_finite() or not muzzle_offset.is_finite():
		errors.append("Invalid player sprite transform or muzzle offset")
	return errors
