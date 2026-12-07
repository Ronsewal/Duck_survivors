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
var _detected_mobile_allies: Dictionary[int, bool] = {}
var _following_mobile_ally: bool = false
var _target_timer: float = 0.0
var _path_timer: float = 0.0
var _path := PackedVector2Array()
var _path_index: int = 0
var _path_target_id: int = 0
var _path_grid_revision: int = -1
var _path_sample_position := Vector2.ZERO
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
	if not alive_anchor or (reconsider_anchor and not _following_mobile_ally):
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
	var mobile := _mobile_target(previous)
	_following_mobile_ally = mobile != null
	if _following_mobile_ally:
		target = mobile
	if target != previous:
		_path_timer = 0


func _mobile_target(previous: HealthComponent) -> HealthComponent:
	if not data.can_attack_player or not data.can_distract:
		_detected_mobile_allies.clear()
		return null
	var candidates := registry.nearby(global_position, data.detection_radius, HealthComponent.Category.SOLDIER, HealthComponent.Team.ALLY)
	var player: HealthComponent = registry.player
	# Track the hero's physical entry even while Ghost.
	if is_instance_valid(player) and global_position.distance_to(player.global_position) <= data.detection_radius:
		candidates.append(player)
	var detected: Dictionary[int, bool] = {}
	var retained: HealthComponent
	var best: HealthComponent
	var best_distance := INF
	var entered := false
	var has_anchor := TargetRegistry.eligible(anchor)
	for candidate: HealthComponent in candidates:
		var id := candidate.get_instance_id()
		detected[id] = true
		if not has_anchor or not TargetRegistry.eligible(candidate) or anchor.global_position.distance_to(candidate.global_position) > data.leash_radius:
			continue
		if candidate == previous:
			retained = candidate
		var distance := global_position.distance_squared_to(candidate.global_position)
		if distance < best_distance:
			best_distance = distance
			best = candidate
		entered = entered or not _detected_mobile_allies.has(id)
	_detected_mobile_allies = detected
	if retained != null:
		return retained
	if best != null and _following_mobile_ally:
		return best
	if best != null and entered and _target_rng.randf() < current_distraction_chance:
		current_distraction_chance *= data.distraction_decay_multiplier
		return best
	return null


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
				_update_path(attack, clear_line)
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


func _update_path(attack: AttackData, clear_line: bool) -> void:
	var target_id := target.get_instance_id()
	# Replanning can pick another side of the same building and reverse a
	# moving enemy. Keep the approach until it stalls or the layout changes.
	var progressing := (
		target.category == HealthComponent.Category.BUILDING
		and target_id == _path_target_id
		and navigation.revision == _path_grid_revision
		and not _path.is_empty()
		and global_position.distance_to(_path_sample_position) >= 4.0
	)
	_path_sample_position = global_position
	if progressing:
		return
	var approach_range: float = attack.attack_range if clear_line else minf(40, attack.attack_range)
	_path = navigation.path_to_target(global_position, target, approach_range)
	_path_index = 1 if _path.size() > 1 else 0
	_path_target_id = target_id
	_path_grid_revision = navigation.revision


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
		var top := minf(-radius, visual.art_top) if visual != null else -radius
		draw_rect(Rect2(-width * 0.5 - 1, top - 16, width + 2, 7), Color("243b32"))
		draw_rect(Rect2(-width * 0.5, top - 15, width * remaining, 5), Color("d8a67e"))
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
			var length := attack.charge_speed * remaining
			draw_set_transform(Vector2.ZERO, attack_controller.attack_direction.angle())
			draw_texture_rect_region(preload("res://assets/telegraphs/charge_strip.png"),
				Rect2(0, -radius, length, radius * 2), Rect2(8, 2, 245, 60), attack.telegraph_color)
		elif attack.kind in [AttackData.Kind.AREA, AttackData.Kind.SUICIDE]:
			draw_circle(Vector2.ZERO, attack.area_radius, Color(attack.telegraph_color, 0.14))
			draw_set_transform(Vector2.ZERO, 0, Vector2.ONE * (attack.area_radius / 108.0))
			var ring: Texture2D = preload("res://assets/telegraphs/danger_ring.png")
			if attack.kind == AttackData.Kind.SUICIDE:
				ring = preload("res://assets/telegraphs/danger_ring_solid.png")
			draw_texture(ring, -ring.get_size() / 2, attack.telegraph_color)
		else:
			var aim := attack_controller.attack_direction.angle()
			draw_set_transform(Vector2.ZERO, aim, Vector2.ONE * ((radius + 4) / 108.0))
			var arc := preload("res://assets/telegraphs/melee_arc.png")
			draw_texture(arc, -arc.get_size() / 2, attack.telegraph_color)
