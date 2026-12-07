class_name PlayerController
extends CharacterBody2D

signal life_state_changed(ghost: bool)

enum LifeState { ALIVE, GHOST }

const SHAKE_DURATION := 0.16
const PERIMETER_LAYER := 1 << 7

@export var data: PlayerData
var state: EntityState
var movement_input: Vector2 = Vector2.ZERO
var last_movement_direction: Vector2 = Vector2.RIGHT
var weapon_direction: Vector2 = Vector2.RIGHT
var joystick: FloatingJoystick
var input_enabled: bool = true
var health: HealthComponent
var stats: StatBlock
var knockback_velocity: Vector2 = Vector2.ZERO
var life_state: LifeState = LifeState.ALIVE
var ghost_remaining: float = 0.0
var world_bounds: Rect2
var has_perimeter: bool = false
var debug_view: bool = false
var day_building_passage: bool = false
var _health_bar: WorldHealthBar
var _animated_visual: AnimatedSprite2D
var _weapon_sprite: Sprite2D
var _weapon_art: WeaponArt
var _weapon_swing: Tween
var _search_origin := Vector2.INF
var _search_ring: int = 1
var _search_index: int = 0
var _settings: LocaleSettings
var _shake_remaining := 0.0
var _resting_camera_offset := Vector2.ZERO

@onready var visual: ActorSprite = $Visual
@onready var weapon_pivot: Node2D = $WeaponPivot
@onready var camera: Camera2D = $Camera2D
@onready var _status_indicator: Node2D = $StatusIndicator
@onready var _ghost_label: Label = $StatusIndicator/GhostTimer


func _ready() -> void:
	assert(data != null, "PlayerData is required")
	_settings = LocaleSettings.initialize(get_tree())
	_settings.changed.connect(_settings_changed)
	state = EntityState.new(data)
	stats = StatBlock.new({&"max_health": data.max_health, &"movement_speed": data.movement_speed, &"armor": data.armor, &"dodge_chance": data.dodge_chance, &"health_regeneration": data.health_regeneration, &"ghost_duration": data.ghost_duration, &"pickup_radius": data.pickup_radius, &"experience_multiplier": data.experience_multiplier, &"luck": data.luck})
	stats.set_source(&"player_baseline", [
		StatModifier.new(&"damage", data.flat_damage_bonus),
		StatModifier.new(&"damage", data.damage_bonus, StatModifier.Operation.PERCENT),
		StatModifier.new(&"cooldown", 1.0 - data.cooldown_reduction, StatModifier.Operation.MULTIPLIER),
		StatModifier.new(&"critical_chance", data.critical_chance_bonus),
	])
	health = HealthComponent.new()
	health.name = "Health"
	health.configure(state, stats, HealthComponent.Team.ALLY, HealthComponent.Category.PLAYER)
	health.target_radius = data.collision_radius
	health.knocked_back.connect(_apply_knockback)
	health.damaged.connect(_show_hit_feedback)
	health.died.connect(_enter_ghost)
	add_child(health)
	var hit_shape := CircleShape2D.new()
	hit_shape.radius = data.hitbox_radius
	add_child(HitboxComponent.create(health, hit_shape, 8))
	var circle := CircleShape2D.new()
	circle.radius = data.collision_radius
	$CollisionShape2D.shape = circle
	update_building_collision()
	visual.configure(data.texture, data.sprite_frames, data.visual_offset, data.visual_scale)
	_animated_visual = visual.frames_visual
	_sync_animation()
	weapon_pivot.position = data.weapon_offset
	$WeaponPivot/Muzzle.position = data.muzzle_offset
	set_weapon_art(data.weapon_art)
	_setup_status_indicator()


func set_weapon_art(art: WeaponArt) -> void:
	if art == _weapon_art:
		return
	_weapon_art = art
	if _weapon_sprite != null:
		weapon_pivot.remove_child(_weapon_sprite)
		_weapon_sprite.queue_free()
		_weapon_sprite = null
	if art != null:
		_weapon_sprite = art.attach(weapon_pivot)
	$WeaponPivot/Barrel.visible = _weapon_sprite == null


func swing_weapon(arc: float) -> void:
	if _weapon_sprite == null:
		return
	if _weapon_swing != null:
		_weapon_swing.kill()
	var sprite := _weapon_sprite
	var offset := _weapon_art.offset
	var turn := func(angle: float) -> void:
		sprite.position = offset.rotated(angle)
		sprite.rotation = angle
	var half_arc := arc * 0.5
	turn.call(-half_arc)
	_weapon_swing = sprite.create_tween()
	_weapon_swing.tween_method(turn, -half_arc, half_arc, 0.09)
	_weapon_swing.tween_method(turn, half_arc, 0.0, 0.08)


func _setup_status_indicator() -> void:
	var top := minf(-data.hitbox_radius, visual.top_at_rest())
	_status_indicator.position = Vector2(visual.position.x, top - 18)
	_health_bar = WorldHealthBar.new()
	_health_bar.name = "HealthBar"
	_health_bar.health = health
	_health_bar.width = 64
	_health_bar.position.y = -2
	_status_indicator.add_child(_health_bar)


func _physics_process(delta: float) -> void:
	if _shake_remaining > 0:
		_shake_remaining = maxf(0.0, _shake_remaining - delta)
		var strength := _shake_remaining / SHAKE_DURATION * 7.0
		camera.offset = _resting_camera_offset + Vector2(cos(_shake_remaining * 90.0), sin(_shake_remaining * 120.0)) * strength
	if life_state == LifeState.ALIVE:
		health.heal(stats.value(&"health_regeneration") * delta)
	if life_state == LifeState.GHOST:
		ghost_remaining = maxf(0, ghost_remaining - delta)
		_ghost_label.text = "%.1f" % ghost_remaining
		if ghost_remaining <= 0:
			try_revive()
	var direction := Vector2.ZERO
	if input_enabled and not health.stunned:
		direction = Input.get_vector("move_left", "move_right", "move_up", "move_down")
		if joystick != null and joystick.direction.length_squared() > direction.length_squared():
			direction = joystick.direction
	step_movement(direction, delta)
	if health.stunned:
		velocity = Vector2.ZERO
	var controlled_velocity: Vector2 = velocity
	velocity += knockback_velocity
	move_and_slide()
	velocity = controlled_velocity
	knockback_velocity = knockback_velocity.move_toward(Vector2.ZERO, data.deceleration * delta)
	# Movement changes body facing only. A targeting system controls weapon_direction.
	if data.mirror_facing and absf(velocity.x) > 1:
		visual.flip_h = velocity.x < 0
	_sync_animation(delta)
	weapon_pivot.rotation = weapon_direction.angle()
	if debug_view:
		queue_redraw()


func step_movement(direction: Vector2, delta: float) -> void:
	movement_input = direction.limit_length(1.0)
	if not movement_input.is_zero_approx():
		last_movement_direction = movement_input.normalized()
	var target_velocity := movement_input * stats.value(&"movement_speed")
	var rate: float = data.deceleration if movement_input.is_zero_approx() else data.acceleration
	velocity = velocity.move_toward(target_velocity, rate * delta)


func _sync_animation(delta: float = 0.0) -> void:
	var animation := &"idle"
	if life_state == LifeState.GHOST:
		animation = &"ghost"
	elif velocity.length_squared() > 1.0:
		animation = &"walk"
	visual.pose(animation, &"idle", velocity.length_squared() > 1.0, delta, data.bob_height)


func reset_input() -> void:
	velocity = Vector2.ZERO
	knockback_velocity = Vector2.ZERO
	movement_input = Vector2.ZERO
	for action: StringName in [&"move_left", &"move_right", &"move_up", &"move_down"]:
		Input.action_release(action)
	if joystick != null:
		joystick.reset()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		reset_input()
	if what == NOTIFICATION_PAUSED:
		_stop_shake()


func _show_hit_feedback(_event: DamageEvent, damage: float, _critical: bool) -> void:
	if damage <= 0 or get_tree().paused:
		return
	visual.hit_flash()
	_settings.vibrate()
	if _settings.enabled(LocaleSettings.CAMERA_SHAKE):
		if _shake_remaining <= 0:
			_resting_camera_offset = camera.offset
		_shake_remaining = SHAKE_DURATION


func _settings_changed(key: StringName) -> void:
	if key == LocaleSettings.CAMERA_SHAKE and not _settings.enabled(key):
		_stop_shake()


func _stop_shake() -> void:
	if _shake_remaining > 0:
		_shake_remaining = 0.0
		camera.offset = _resting_camera_offset


func _apply_knockback(impulse: Vector2) -> void:
	knockback_velocity += impulse


func can_pickup() -> bool:
	return life_state == LifeState.ALIVE


func aim(direction: Vector2) -> void:
	weapon_direction = direction
	weapon_pivot.rotation = direction.angle()


func _draw() -> void:
	if data != null:
		ArtFeedback.draw_shadow(self, data.shadow_offset, data.shadow_radii)
	if not debug_view or data == null:
		return
	draw_arc(Vector2.ZERO, data.collision_radius, 0, TAU, 32, Color("f0b46b"), 1)
	draw_arc(Vector2.ZERO, data.hitbox_radius, 0, TAU, 32, Color("80d4be"), 1)


func _enter_ghost(_event: DamageEvent) -> void:
	life_state = LifeState.GHOST
	ghost_remaining = stats.value(&"ghost_duration", data.ghost_duration)
	health.damage_enabled = false
	health.targetable = false
	health.invulnerability_remaining = 0
	collision_layer = 0
	update_building_collision()
	$Hitbox.collision_layer = 0
	knockback_velocity = Vector2.ZERO
	visual.modulate = Color(0.6, 0.85, 1.0, 0.45)
	if _animated_visual != null:
		_sync_animation()
	weapon_pivot.visible = false
	_health_bar.visible = false
	_ghost_label.visible = true
	_ghost_label.text = "%.1f" % ghost_remaining
	_search_origin = Vector2.INF
	life_state_changed.emit(true)


func position_is_free(point: Vector2) -> bool:
	if world_bounds.has_area() and not world_bounds.grow(-data.collision_radius).has_point(point):
		return false
	var query := PhysicsShapeQueryParameters2D.new()
	query.shape = $CollisionShape2D.shape
	query.transform = Transform2D(0, point)
	query.collision_mask = 65 if day_building_passage else 67
	query.exclude = [get_rid()]
	return get_world_2d().direct_space_state.intersect_shape(query, 1).is_empty()


func try_revive() -> bool:
	if life_state != LifeState.GHOST:
		return true
	var free_position: Vector2 = global_position
	var found: bool = position_is_free(free_position)
	if not found:
		if not _search_origin.is_finite() or _search_origin.distance_to(global_position) > data.revive_search_step:
			_search_origin = global_position
			_search_ring = 1
			_search_index = 0
		for attempt: int in data.revive_queries_per_frame:
			var radius: float = _search_ring * data.revive_search_step
			var samples: int = maxi(8, ceili(TAU * radius / data.revive_search_step))
			var angle: float = TAU * _search_index / samples
			free_position = _search_origin + Vector2.from_angle(angle) * radius
			_search_index += 1
			if _search_index >= samples:
				_search_index = 0
				_search_ring += 1
			if position_is_free(free_position):
				found = true
				break
			if world_bounds.has_area() and radius > world_bounds.size.length():
				_search_ring = 1
				break
	if not found:
		return false
	global_position = free_position
	life_state = LifeState.ALIVE
	ghost_remaining = 0
	health.restore_full()
	health.damage_enabled = true
	health.invulnerability_remaining = data.revive_invulnerability
	collision_layer = 4
	update_building_collision()
	$Hitbox.collision_layer = 8
	visual.modulate = Color.WHITE
	if _animated_visual != null:
		_sync_animation()
	weapon_pivot.visible = true
	_health_bar.visible = true
	_ghost_label.visible = false
	life_state_changed.emit(false)
	return true


func set_day_building_passage(value: bool) -> void:
	day_building_passage = value
	update_building_collision()


func update_building_collision() -> void:
	collision_mask = 1 if life_state == LifeState.GHOST else (65 if day_building_passage else 67)
	if has_perimeter:
		collision_mask |= PERIMETER_LAYER
