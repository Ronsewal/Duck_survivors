class_name EnemyController
extends CharacterBody2D

signal defeated(enemy: EnemyController, event: DamageEvent)
signal boss_phase_changed(phase: int)

@export var data: EnemyData
var registry: TargetRegistry
var navigation: WorldNavigation
var projectile_parent: Node2D
var attack_controller: EnemyAttack
var visual: EnemyVisual
var look_direction := Vector2.UP
var health: HealthComponent
var stats: StatBlock
var anchor: HealthComponent
var target: HealthComponent
var simulation_enabled: bool = true
var debug_view: bool = false
var random_seed: int = 1
var spawn_source: Dictionary = {}
var boss_phase: int = 1
var current_distraction_chance: float = 1.0
var _target_rng := RandomNumberGenerator.new()
var _player_in_detection_radius: bool = false
var _target_timer: float = 0.0
var _path_timer: float = 0.0
var _path := PackedVector2Array()
var _path_index: int = 0
var _knockback := Vector2.ZERO


func _ready() -> void:
	_target_rng.seed = random_seed
	current_distraction_chance = data.distraction_chance
	collision_layer = 64
	collision_mask = 4 if data.flying else 7
	var body_shape := CircleShape2D.new()
	body_shape.radius = data.collision_radius
	var collider := CollisionShape2D.new()
	collider.shape = body_shape
	add_child(collider)
	stats = StatBlock.new({&"max_health": data.max_health, &"movement_speed": data.movement_speed, &"armor": data.armor})
	health = HealthComponent.new()
	health.configure(EntityState.new(data), stats, HealthComponent.Team.ENEMY, HealthComponent.Category.ENEMY, random_seed)
	health.target_radius = data.collision_radius
	health.effect_resistances = data.effect_resistances.duplicate()
	health.knocked_back.connect(_apply_knockback)
	health.stun_changed.connect(func(stunned: bool) -> void:
		if stunned and attack_controller != null:
			attack_controller.interrupt()
	)
	health.died.connect(_on_died)
	health.health_changed.connect(_health_changed)
	add_child(health)
	var hit_shape := CircleShape2D.new()
	hit_shape.radius = data.hitbox_radius
	add_child(HitboxComponent.create(health, hit_shape, 16))
	registry.register(health)
	if projectile_parent == null:
		projectile_parent = get_parent() as Node2D
	attack_controller = EnemyAttack.new()
	attack_controller.actor = self
	add_child(attack_controller)
	visual = EnemyVisual.new()
	visual.actor = self
	add_child(visual)
	queue_redraw()


func refresh_target(reconsider_anchor: bool = true) -> void:
	var alive_anchor: bool = TargetRegistry.eligible(anchor)
	if not alive_anchor or (reconsider_anchor and target != registry.player):
		var nearest: HealthComponent
		var best_distance: float = INF
		for candidate: HealthComponent in registry.targets(HealthComponent.Category.BUILDING, HealthComponent.Team.ALLY):
			var distance: float = global_position.distance_to(candidate.global_position)
			if distance < best_distance:
				nearest = candidate
				best_distance = distance
		if not alive_anchor or (nearest != null and best_distance + data.target_switch_margin < global_position.distance_to(anchor.global_position)):
			anchor = nearest
	var previous: HealthComponent = target if is_instance_valid(target) else null
	target = anchor if data.can_attack_buildings else null
	var player: HealthComponent = registry.player
	# Track physical entry even while Ghost or outside the building leash.
	# Eligibility changes inside the radius must not grant another roll.
	var inside_detection: bool = is_instance_valid(player) and global_position.distance_to(player.global_position) <= data.detection_radius
	var entered_detection: bool = inside_detection and not _player_in_detection_radius
	_player_in_detection_radius = inside_detection
	if data.can_attack_player and data.can_distract and TargetRegistry.eligible(player) and TargetRegistry.eligible(anchor):
		if inside_detection and anchor.global_position.distance_to(player.global_position) <= data.leash_radius:
			if previous == player:
				target = player
			elif entered_detection and _target_rng.randf() < current_distraction_chance:
				target = player
				current_distraction_chance *= data.distraction_decay_multiplier
	if target != previous:
		_path_timer = 0


func _physics_process(delta: float) -> void:
	if get_tree().paused or not simulation_enabled or not health.is_alive():
		return
	if health.stunned or attack_controller.charge_remaining > 0:
		velocity = _knockback if health.stunned else attack_controller.charge_velocity(delta) + _knockback
		if health.stunned:
			move_and_slide()
		else:
			attack_controller.charge_blocked = move_and_collide(velocity * delta) != null
		_knockback = _knockback.move_toward(Vector2.ZERO, 1200 * delta)
		_clamp_to_map()
		queue_redraw()
		return
	_target_timer -= delta
	_path_timer -= delta
	refresh_target(_target_timer <= 0)
	if _target_timer <= 0:
		_target_timer = data.target_update_interval
	if not TargetRegistry.eligible(target):
		velocity = Vector2.ZERO
		return
	var direction := Vector2.ZERO
	var distance: float = global_position.distance_to(target.global_position)
	var attack := attack_controller.attack_data()
	var reach := attack.reach_from_center(data.collision_radius) + target.target_radius
	var clear_line: bool = not attack.requires_line_of_sight or navigation.has_line_of_sight(global_position, target)
	if (distance > reach or not clear_line) and not attack_controller.busy():
		if data.flying:
			direction = global_position.direction_to(target.global_position)
		else:
			if _path_timer <= 0:
				var approach_range: float = attack.attack_range if clear_line else minf(40, attack.attack_range)
				_path = navigation.path_to_target(global_position, target, approach_range)
				_path_index = 1 if _path.size() > 1 else 0
				_path_timer = data.path_update_interval
			while _path_index < _path.size() and global_position.distance_to(_path[_path_index]) < 12:
				_path_index += 1
			if _path_index < _path.size():
				direction = global_position.direction_to(_path[_path_index])
			elif not _path.is_empty() and clear_line:
				direction = global_position.direction_to(target.global_position)
	var separation := Vector2.ZERO
	for other: HealthComponent in registry.nearby(global_position, data.separation_radius, HealthComponent.Category.ENEMY, HealthComponent.Team.ENEMY):
		if other == health:
			continue
		var offset := global_position - other.global_position
		if offset.length_squared() < 0.01:
			offset = Vector2.RIGHT if get_instance_id() > other.get_parent().get_instance_id() else Vector2.LEFT
		separation += offset.normalized() * (1.0 - minf(1, offset.length() / data.separation_radius))
	velocity = (direction + separation * data.separation_strength).limit_length() * stats.value(&"movement_speed") + _knockback
	move_and_slide()
	_knockback = _knockback.move_toward(Vector2.ZERO, 1200 * delta)
	_clamp_to_map()
	queue_redraw()


func _clamp_to_map() -> void:
	var bounds: Rect2 = navigation.map.data.bounds.grow(-data.collision_radius)
	global_position = global_position.clamp(bounds.position, bounds.end)


func _apply_knockback(impulse: Vector2) -> void:
	_knockback += impulse
	if attack_controller != null and attack_controller.attack_data().interruptible_by_knockback:
		attack_controller.interrupt()


func desired_look_direction() -> Vector2:
	if attack_controller.busy():
		return attack_controller.attack_direction
	if TargetRegistry.eligible(target):
		var offset := target.global_position - global_position
		if not offset.is_zero_approx():
			return offset.normalized()
	return look_direction


func _on_died(event: DamageEvent) -> void:
	defeated.emit(self, event)
	queue_free()


func _health_changed(current: float, maximum: float) -> void:
	if data is BossData and current > 0 and maximum > 0:
		var next_phase := (data as BossData).phase_for_health(current / maximum)
		if next_phase > boss_phase:
			boss_phase = next_phase
			boss_phase_changed.emit(boss_phase)
	queue_redraw()


func shows_health_bar() -> bool:
	if health == null or not health.is_alive():
		return false
	if debug_view or data.health_bar == EnemyData.HealthBar.ALWAYS:
		return true
	return data.health_bar == EnemyData.HealthBar.AUTO and (data.elite or data is BossData)


func _draw() -> void:
	if data == null:
		return
	var radius: float = data.collision_radius
	if shows_health_bar():
		var width := maxf(44, radius * 2)
		var remaining := clampf(health.state.health / health.state.max_health, 0, 1)
		draw_rect(Rect2(-width * 0.5 - 1, -radius - 16, width + 2, 7), Color("243b32"))
		draw_rect(Rect2(-width * 0.5, -radius - 15, width * remaining, 5), Color("d8a67e"))
	if debug_view and TargetRegistry.eligible(target):
		draw_line(Vector2.ZERO, to_local(target.global_position), Color("dd8e70"), 1)
		var points := PackedVector2Array()
		for point: Vector2 in _path:
			points.append(to_local(point))
		if points.size() > 1:
			draw_polyline(points, Color("82c4ca"), 1)
	if attack_controller != null and attack_controller.phase() in [EnemyAttack.Phase.WINDUP, EnemyAttack.Phase.CHARGE]:
		var attack := attack_controller.attack_data()
		if not attack.show_telegraph:
			return
		if attack.kind == AttackData.Kind.CHARGE:
			var remaining := attack.dash_duration() if attack_controller.phase() == EnemyAttack.Phase.WINDUP else attack_controller.charge_remaining
			var end := attack_controller.attack_direction * attack.charge_speed * remaining
			draw_line(Vector2.ZERO, end, Color(attack.telegraph_color, 0.35), data.collision_radius * 2)
			draw_line(Vector2.ZERO, end, attack.telegraph_color, 2)
		elif attack.kind in [AttackData.Kind.AREA, AttackData.Kind.SUICIDE]:
			draw_circle(Vector2.ZERO, attack.area_radius, Color(attack.telegraph_color, 0.14))
			draw_arc(Vector2.ZERO, attack.area_radius, 0, TAU, 48, attack.telegraph_color, 2)
		else:
			var aim := attack_controller.attack_direction.angle()
			draw_arc(Vector2.ZERO, radius + 4, aim - 0.7, aim + 0.7, 12, attack.telegraph_color, 3)
