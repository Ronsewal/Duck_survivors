class_name SoldierController
extends CharacterBody2D

signal fallen

const ROUTE_INTERVAL: float = 0.25
const HOLD_DISTANCE: float = 10.0

var data: SoldierData
var garrison: BuildingGarrison
var formation_angle: float
var retreat_point: Vector2
var health: HealthComponent
var target: HealthComponent
var _sprite: ActorSprite
var _facing_flipped := false
var _swing_direction := Vector2.RIGHT
var _cooldown := 0.0
var _windup := -1.0
var _recovery := 0.0
var _knockback := Vector2.ZERO
var _path := PackedVector2Array()
var _path_index := 0
var _route_remaining := 0.0


func _ready() -> void:
	collision_layer = 0
	collision_mask = 3
	var shape := CircleShape2D.new()
	shape.radius = data.body_radius
	var body := CollisionShape2D.new()
	body.shape = shape
	add_child(body)
	health = HealthComponent.new()
	health.configure(EntityState.new(data), StatBlock.new({&"max_health": data.max_health, &"movement_speed": data.movement_speed}), HealthComponent.Team.ALLY, HealthComponent.Category.SOLDIER)
	health.target_radius = data.body_radius
	health.died.connect(_die)
	health.knocked_back.connect(_on_knocked_back)
	add_child(health)
	# Soldiers share the hero's projectile-hit layer and have their own target category.
	add_child(HitboxComponent.create(health, shape, 8))
	garrison.registry.register(health)
	garrison.player.life_state_changed.connect(_on_hero_life_changed)

	_sprite = ActorSprite.new()
	add_child(_sprite)
	_sprite.modulate = data.tint
	_sprite.configure(data.texture, data.sprite_frames, data.visual_offset, data.visual_scale)
	health.damaged.connect(func(_event: DamageEvent, _amount: float, _critical: bool) -> void: _sprite.hit_flash())
	var bar := WorldHealthBar.new()
	bar.health = health
	bar.width = 26
	bar.position.y = minf(-28, _sprite.top_at_rest() - 8)
	add_child(bar)


func _physics_process(delta: float) -> void:
	if not health.is_alive():
		return
	_route_remaining -= delta
	_cooldown = maxf(0, _cooldown - delta)
	_recovery = maxf(0, _recovery - delta)
	var direction := Vector2.ZERO
	if health.stunned:
		_windup = -1
	elif garrison.player.life_state == PlayerController.LifeState.GHOST:
		direction = _navigate(retreat_point)
	elif _choose_target():
		direction = _engage(delta)
	else:
		direction = _navigate(_formation_point())
	if not is_zero_approx(direction.x):
		_facing_flipped = direction.x < 0
	velocity = direction * health.stats.value(&"movement_speed") + _knockback
	move_and_slide()
	_knockback = _knockback.move_toward(Vector2.ZERO, 1200 * delta)
	_sprite.flip_h = _facing_flipped
	var moving := get_real_velocity().length_squared() > 1
	_sprite.pose(&"walk" if moving else &"idle", &"idle", moving, delta, 1.5)
	queue_redraw()


func _formation_point() -> Vector2:
	var hero := garrison.player
	return hero.global_position + Vector2.from_angle(formation_angle) * data.follow_radius


func _choose_target() -> bool:
	var hero_position := garrison.player.global_position
	var leash_squared := data.pursuit_radius * data.pursuit_radius
	if not garrison.host.combat_enabled or global_position.distance_squared_to(hero_position) > leash_squared:
		_set_target(null)
		return false
	if TargetRegistry.eligible(target) and target.global_position.distance_squared_to(hero_position) <= leash_squared:
		return true
	var nearest: HealthComponent
	var best := INF
	for enemy: HealthComponent in garrison.registry.nearby(global_position, data.detection_radius, HealthComponent.Category.ENEMY, HealthComponent.Team.ENEMY):
		var distance := global_position.distance_squared_to(enemy.global_position)
		if distance < best and enemy.global_position.distance_squared_to(hero_position) <= leash_squared:
			nearest = enemy
			best = distance
	_set_target(nearest)
	return target != null


func _set_target(value: HealthComponent) -> void:
	if is_instance_valid(target) and target == value:
		return
	if target == null and value == null:
		return
	target = value
	_windup = -1
	_route_remaining = 0


func _engage(delta: float) -> Vector2:
	var attack := data.attack
	var reach := attack.reach_from_center(data.body_radius) + target.target_radius
	var in_reach := global_position.distance_squared_to(target.global_position) <= reach * reach
	in_reach = in_reach and (not attack.requires_line_of_sight or garrison.navigation.has_line_of_sight(global_position, target))
	if not in_reach:
		_windup = -1
		return _navigate(target.global_position, true)
	_swing_direction = global_position.direction_to(target.global_position)
	if not is_zero_approx(_swing_direction.x):
		_facing_flipped = _swing_direction.x < 0
	if _windup < 0 and _cooldown <= 0 and _recovery <= 0:
		_windup = attack.windup
		_cooldown = attack.cooldown
	if _windup >= 0:
		_windup -= delta
		if _windup <= 0:
			_windup = -1
			_recovery = attack.recovery
			var hit := DamageEvent.new(attack.damage, HealthComponent.Team.ALLY, data.id)
			hit.source_instance_id = health.get_instance_id()
			hit.source_display_name = data.display_name
			hit.allowed_categories = HealthComponent.Category.ENEMY
			hit.knockback = _swing_direction * attack.knockback
			target.receive(hit)
			ArtFeedback.sparks(self, _swing_direction * (data.body_radius + 6), _swing_direction.angle(), 24, data.tint)
	return Vector2.ZERO


func _navigate(destination: Vector2, approaching_enemy: bool = false) -> Vector2:
	var navigation := garrison.navigation
	if (approaching_enemy or navigation.walkable(destination)) and not test_move(global_transform, destination - global_position):
		if approaching_enemy or global_position.distance_squared_to(destination) > HOLD_DISTANCE * HOLD_DISTANCE:
			return global_position.direction_to(destination)
		return Vector2.ZERO
	if _route_remaining <= 0:
		_path = navigation.path(global_position, destination)
		_path_index = 0
		_route_remaining = ROUTE_INTERVAL
	while _path_index < _path.size() and global_position.distance_squared_to(_path[_path_index]) <= HOLD_DISTANCE * HOLD_DISTANCE:
		_path_index += 1
	return global_position.direction_to(_path[_path_index]) if _path_index < _path.size() else Vector2.ZERO


func _on_hero_life_changed(ghost: bool) -> void:
	if not health.is_alive():
		return
	_set_target(null)
	_route_remaining = 0
	_knockback = Vector2.ZERO
	if not ghost:
		var point := garrison.navigation.closest_walkable(_formation_point())
		if not point.is_finite():
			point = garrison.navigation.closest_walkable(garrison.player.global_position)
		if point.is_finite():
			global_position = point
			reset_physics_interpolation()


func _on_knocked_back(impulse: Vector2) -> void:
	_knockback += impulse
	if data.attack.interruptible_by_knockback:
		_windup = -1


func _die(_event: DamageEvent) -> void:
	fallen.emit()
	queue_free()


func _draw() -> void:
	ArtFeedback.draw_shadow(self, Vector2(2, 3), Vector2(13, 7))
	if data.texture == null and data.sprite_frames == null:
		draw_circle(Vector2.ZERO, data.body_radius, data.tint)
	if _windup >= 0 and data.attack.show_telegraph:
		var angle := _swing_direction.angle()
		draw_arc(Vector2.ZERO, data.attack.reach_from_center(data.body_radius), angle - 0.5, angle + 0.5, 12, data.attack.telegraph_color, 2, true)
