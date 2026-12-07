@tool
class_name EnemyData
extends GameData

enum HealthBar { AUTO, ALWAYS, HIDDEN }

@export_group("Stats")
@export var max_health: float = 40.0
@export var movement_speed: float = 85.0
@export var collision_radius: float = 18.0
@export var hitbox_radius: float = 16.0
@export var armor: float = 0.0
## EffectData.Kind -> fraction resisted. 1 grants immunity to that effect.
@export var effect_resistances: Dictionary[int, float] = {}
@export_group("AI")
@export var can_distract: bool = true
@export_range(0.0, 1.0, 0.01) var distraction_chance: float = 1.0
@export_range(0.0, 1.0, 0.01) var distraction_decay_multiplier: float = 0.5
@export var detection_radius: float = 180.0
@export var leash_radius: float = 260.0
@export var flying: bool = false
@export var target_update_interval: float = 0.35
@export var path_update_interval: float = 0.4
@export var target_switch_margin: float = 64.0
@export var separation_radius: float = 42.0
@export var separation_strength: float = 0.7
@export var can_attack_player: bool = true
@export var can_attack_buildings: bool = true
@export_group("Contact damage (hero and soldiers)")
@export var contact_damage_enabled: bool = false
@export var contact_damage: float = 3.0
@export var contact_interval: float = 0.8
@export_group("Presentation")
## Icon beside this enemy's count in the wave preparation HUD.
@export var preview_icon: Texture2D
@export var sprite: Texture2D
@export var sprite_frames: SpriteFrames
@export var mirror_facing := true
@export_range(0, 12, 0.1) var bob_height := 2.0
@export var shadow_radii := Vector2(18, 9)
@export var shadow_offset := Vector2(2, 5)
@export_range(0.01, 10.0, 0.01, "or_greater") var sprite_scale: float = 1.0
@export var sprite_offset: Vector2
@export var preview_color: Color = Color("a0ac77")
@export var elite: bool = false
@export var show_damage_numbers: bool = true
@export var health_bar: HealthBar = HealthBar.AUTO
## Maximum angular speed in radians per game second.
@export_range(0.1, 60.0, 0.1) var look_turn_speed: float = 18.0
## Distance from the body center to the eye line, in world units.
@export_range(0.0, 64.0, 0.5) var face_offset: float = 7.0
@export_group("References")
@export var attack: AttackData
@export var loot: LootTable


func validate() -> PackedStringArray:
	var errors := super.validate()
	if max_health <= 0 or movement_speed <= 0 or collision_radius <= 0 or hitbox_radius <= 0:
		errors.append("Enemy health, speed, collision radius and hitbox radius must be positive")
	if attack == null or loot == null:
		errors.append("Enemy attack and loot table are required")
	if detection_radius < 0 or leash_radius < 0:
		errors.append("AI radii cannot be negative")
	if not is_finite(distraction_chance) or distraction_chance < 0 or distraction_chance > 1:
		errors.append("Distraction chance must be finite and between 0 and 1")
	if not is_finite(distraction_decay_multiplier) or distraction_decay_multiplier < 0 or distraction_decay_multiplier > 1:
		errors.append("Distraction decay multiplier must be finite and between 0 and 1")
	if target_update_interval <= 0 or path_update_interval <= 0 or target_switch_margin < 0:
		errors.append("AI update intervals must be positive and switch margin nonnegative")
	if contact_damage < 0 or contact_interval <= 0:
		errors.append("Invalid contact damage or interval")
	if not is_finite(look_turn_speed) or look_turn_speed <= 0:
		errors.append("Look turn speed must be finite and positive (radians/second)")
	if not is_finite(face_offset) or face_offset < 0:
		errors.append("Face offset must be finite and nonnegative")
	if sprite_scale <= 0 or not sprite_offset.is_finite():
		errors.append("Sprite scale must be positive and offset must be finite")
	if health_bar not in HealthBar.values():
		errors.append("Unknown health bar setting")
	for kind: int in effect_resistances:
		var value: float = effect_resistances[kind]
		if kind < EffectData.Kind.DAMAGE or kind > EffectData.Kind.ARMOR_REDUCTION or not is_finite(value) or value < 0 or value > 1:
			errors.append("Effect resistance requires a known kind and a finite fraction 0..1")
	return errors
