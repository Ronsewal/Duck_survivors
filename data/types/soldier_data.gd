@tool
class_name SoldierData
extends GameData

@export_group("Stats")
@export var max_health: float = 33.0
@export var movement_speed: float = 185.0
@export var body_radius: float = 14.0
@export_group("Behavior")
@export var follow_radius: float = 80.0
@export var detection_radius: float = 135.0
@export var pursuit_radius: float = 220.0
@export var attack: AttackData
@export_group("Presentation")
@export var texture: Texture2D
@export var sprite_frames: SpriteFrames
@export var visual_scale := Vector2(0.48, 0.48)
@export var visual_offset := Vector2(0, -24)
@export var tint := Color("a9e9ce")


func validate() -> PackedStringArray:
	var errors := super.validate()
	if not is_finite(max_health) or max_health <= 0 or not is_finite(movement_speed) or movement_speed <= 0 or not is_finite(body_radius) or body_radius <= 0:
		errors.append("Soldier health, speed and body radius must be positive")
	if not is_finite(follow_radius) or follow_radius <= 0 or not is_finite(detection_radius) or detection_radius <= 0 or not is_finite(pursuit_radius) or pursuit_radius <= follow_radius:
		errors.append("Soldier detection radius must be positive and pursuit radius must exceed follow radius")
	if attack == null or attack.kind != AttackData.Kind.MELEE:
		errors.append("Soldier requires a melee attack")
	else:
		errors.append_array(attack.validate())
	if not visual_offset.is_finite() or not visual_scale.is_finite() or visual_scale.x <= 0 or visual_scale.y <= 0:
		errors.append("Invalid soldier presentation transform")
	return errors
