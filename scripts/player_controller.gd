class_name PlayerController
extends CharacterBody2D

@export var data: PlayerData
var state: EntityState
var movement_input: Vector2 = Vector2.ZERO
var weapon_direction: Vector2 = Vector2.RIGHT
var joystick: FloatingJoystick
var input_enabled: bool = true

@onready var visual: Sprite2D = $Visual
@onready var weapon_pivot: Node2D = $WeaponPivot
@onready var camera: Camera2D = $Camera2D


func _ready() -> void:
	assert(data != null, "PlayerData is required")
	state = EntityState.new(data)
	var circle := CircleShape2D.new()
	circle.radius = data.collision_radius
	$CollisionShape2D.shape = circle
	visual.texture = data.texture
	visual.scale = data.visual_scale
	visual.position = data.visual_offset
	weapon_pivot.position = data.weapon_offset


func _physics_process(delta: float) -> void:
	var direction := Vector2.ZERO
	if input_enabled:
		direction = Input.get_vector("move_left", "move_right", "move_up", "move_down")
		if joystick != null and joystick.direction.length_squared() > direction.length_squared():
			direction = joystick.direction
	step_movement(direction, delta)
	move_and_slide()
	# Movement changes body facing only. A targeting system controls weapon_direction.
	if absf(velocity.x) > 1:
		visual.flip_h = velocity.x < 0
	weapon_pivot.rotation = weapon_direction.angle()


func step_movement(direction: Vector2, delta: float) -> void:
	movement_input = direction.limit_length(1.0)
	var target_velocity := movement_input * data.movement_speed
	var rate: float = data.deceleration if movement_input.is_zero_approx() else data.acceleration
	velocity = velocity.move_toward(target_velocity, rate * delta)


func reset_input() -> void:
	velocity = Vector2.ZERO
	movement_input = Vector2.ZERO
	for action: StringName in [&"move_left", &"move_right", &"move_up", &"move_down"]:
		Input.action_release(action)
	if joystick != null:
		joystick.reset()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		reset_input()
