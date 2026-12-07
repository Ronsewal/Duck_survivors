class_name AbilityField
extends Node2D
## One activation of an area, beam, or temporary installation in simulation time.

var delivery: AbilityData.Delivery
var kind: AbilityLevelData.DeployableKind
var registry: TargetRegistry
var effects_system: EffectSystem
var event: DamageEvent
var effects: Array[EffectSnapshot]
var radius: float
var beam_length: float
var beam_width: float
var direction: Vector2
var color: Color
var interval: float
var remaining: float
var repeat_hits: bool
var projectile_speed: float
var bullet_lifetime: float
var knockback: float
var require_sight: bool
var exclude: Array[RID]
var swing_angle: float
var knockback_collisions: int
var area_texture: Texture2D
var _beam_source: AutoWeapon
var _next_pulse: float
var _struck: Dictionary = {}
var _finished: bool = false


func configure(weapon: AutoWeapon, values: AbilityLevelData, aim: Vector2) -> void:
	delivery = weapon.ability.delivery
	kind = values.deployable_kind
	registry = weapon.registry
	effects_system = weapon.effects_system
	event = weapon.damage_snapshot(values)
	effects = weapon.effect_snapshots(values)
	radius = weapon.owner_stats.resolve(&"area", values.area_radius)
	beam_length = weapon.owner_stats.resolve(&"range", values.beam_length)
	beam_width = weapon.owner_stats.resolve(&"area", values.beam_width)
	direction = aim
	color = weapon.ability.projectile_color
	interval = maxf(0.01, weapon.owner_stats.resolve(&"hit_interval", values.hit_interval))
	repeat_hits = values.repeat_hits
	knockback = weapon.owner_stats.resolve(&"knockback", values.knockback)
	require_sight = weapon.needs_sight()
	exclude = weapon.sight_exclusions()
	if delivery == AbilityData.Delivery.MELEE:
		radius = weapon.search_range(values)
		swing_angle = deg_to_rad(values.swing_degrees)
		knockback_collisions = values.knockback_collisions
	if delivery == AbilityData.Delivery.DEPLOYABLE:
		remaining = weapon.owner_stats.resolve(&"duration", values.lifetime)
		projectile_speed = weapon.owner_stats.resolve(&"projectile_speed", values.projectile_speed)
		bullet_lifetime = weapon.owner_stats.resolve(&"duration", values.lifetime)
	else:
		remaining = weapon.owner_stats.resolve(&"duration", values.duration) if values.duration > 0 else 0.0
	if delivery == AbilityData.Delivery.BEAM and remaining > 0:
		_beam_source = weapon
		weapon.owner_health.died.connect(_source_died, CONNECT_ONE_SHOT)


func configure_impact(shot: Projectile, area: Vector4) -> void:
	delivery = AbilityData.Delivery.AREA
	registry = shot.registry
	effects_system = shot.effects_system
	event = shot.event.snapshot()
	event.damage = area.z
	event.critical_chance = 0.0
	color = shot.color
	area_texture = shot.impact_area_texture
	radius = area.x
	remaining = area.y
	interval = area.w
	repeat_hits = true


func _source_died(_cause: DamageEvent) -> void:
	retire()


func start() -> void:
	queue_redraw()
	_pulse()
	_next_pulse = interval
	if remaining <= 0 and not _finished:
		# Keep an instant hit visible for a few rendered frames.
		_finished = true
		var tween := create_tween()
		tween.tween_property(self, "modulate:a", 0.0, 0.1)
		tween.tween_callback(queue_free)


func retire() -> void:
	_finished = true
	hide()
	queue_free()


func _physics_process(delta: float) -> void:
	if _finished or is_queued_for_deletion():
		return
	if delivery == AbilityData.Delivery.BEAM:
		if not is_instance_valid(_beam_source) or not _beam_source.active():
			retire()
			return
		global_position = _beam_source.muzzle.global_position
	# Mines sense entry each frame. Trap and turret use their authored interval.
	if delivery == AbilityData.Delivery.DEPLOYABLE and kind == AbilityLevelData.DeployableKind.MINE:
		_pulse()
	else:
		var available := minf(delta, remaining)
		while _next_pulse <= available + 0.000001 and _next_pulse < remaining - 0.000001:
			_pulse()
			_next_pulse += interval
		_next_pulse -= available
	remaining -= delta
	if remaining <= 0.000001:
		retire()


func _pulse() -> void:
	var center := global_position
	var search_radius := radius
	var end := center + direction * beam_length
	if delivery == AbilityData.Delivery.BEAM:
		center = (global_position + end) * 0.5
		search_radius = beam_length * 0.5 + beam_width * 0.5
	var victims: Array[HealthComponent] = []
	for target: HealthComponent in registry.nearby(center, search_radius + registry.maximum_radius, HealthComponent.Category.ENEMY, HealthComponent.Team.ENEMY):
		if (event.target_filter.is_valid() and not event.target_filter.call(target)) or (not repeat_hits and _struck.has(target.get_instance_id())):
			continue
		var distance := global_position.distance_to(target.global_position)
		if delivery == AbilityData.Delivery.BEAM:
			var closest := Geometry2D.get_closest_point_to_segment(target.global_position, global_position, end) if beam_length > 0 else global_position
			if closest.distance_to(target.global_position) > beam_width * 0.5 + target.target_radius:
				continue
		elif distance > radius + target.target_radius:
			continue
		if delivery == AbilityData.Delivery.MELEE and distance > target.target_radius:
			if absf(direction.angle_to(global_position.direction_to(target.global_position))) > swing_angle * 0.5:
				continue
		if require_sight and not AbilityTargeting.has_sight(self, target.global_position, exclude):
			continue
		victims.append(target)
	if victims.is_empty():
		return
	if delivery == AbilityData.Delivery.DEPLOYABLE and kind == AbilityLevelData.DeployableKind.TURRET:
		var nearest := victims[0]
		for target: HealthComponent in victims:
			if global_position.distance_squared_to(target.global_position) < global_position.distance_squared_to(nearest.global_position):
				nearest = target
		_shoot(nearest)
		return
	var struck := {} if repeat_hits else _struck
	var chain: KnockbackChain
	if knockback_collisions > 0 and knockback > 0:
		chain = KnockbackChain.new()
		chain.registry = registry
		chain.event = event
	for target: HealthComponent in victims:
		if not TargetRegistry.eligible(target) or struck.has(target.get_instance_id()):
			continue
		var hit := event.snapshot()
		var outward := global_position.direction_to(target.global_position)
		hit.knockback = (direction if delivery == AbilityData.Delivery.BEAM or outward.is_zero_approx() else outward) * knockback
		effects_system.impact(target.global_position, hit, effects, target, struck)
		if chain != null:
			var force := knockback * (1.0 - target.resistance(EffectData.Kind.KNOCKBACK))
			chain.track(target, force if target.last_hit_accepted and target.is_alive() else 0.0, knockback_collisions)
	if chain != null:
		get_parent().add_child(chain)
	if delivery == AbilityData.Delivery.DEPLOYABLE and kind == AbilityLevelData.DeployableKind.MINE:
		retire()


func _shoot(target: HealthComponent) -> void:
	var shot := Projectile.new()
	direction = global_position.direction_to(target.global_position)
	shot.direction = Vector2.RIGHT if direction.is_zero_approx() else direction
	shot.speed = projectile_speed
	shot.remaining_lifetime = bullet_lifetime
	shot.event = event.snapshot()
	shot.event.knockback = shot.direction * knockback
	shot.target_filter = event.target_filter
	shot.effects_system = effects_system
	shot.effects = effects
	shot.color = color
	shot.position = position
	get_parent().add_child(shot)
	if not repeat_hits:
		_struck[target.get_instance_id()] = true
	queue_redraw()


func _draw() -> void:
	if delivery == AbilityData.Delivery.BEAM:
		draw_line(Vector2.ZERO, direction * beam_length, Color(color, 0.55), maxf(1, beam_width), true)
	elif delivery == AbilityData.Delivery.MELEE:
		var start := direction.angle() - swing_angle * 0.5
		draw_arc(Vector2.ZERO, radius * 0.82, start, start + swing_angle, 32, Color(color, 0.6), 12.0, true)
		draw_arc(Vector2.ZERO, radius * 0.96, start, start + swing_angle, 32, color, 3.0, true)
	elif delivery == AbilityData.Delivery.DEPLOYABLE:
		draw_arc(Vector2.ZERO, radius, 0, TAU, 48, Color(color, 0.4), 2)
		draw_circle(Vector2.ZERO, 10, color)
		if kind == AbilityLevelData.DeployableKind.TURRET:
			draw_line(Vector2.ZERO, direction * 20, color, 5)
	else:
		draw_circle(Vector2.ZERO, radius, Color(color, 0.18))
		if area_texture != null:
			var extent := Vector2.ONE * radius
			draw_texture_rect(area_texture, Rect2(-extent, extent * 2.0), false)
		draw_arc(Vector2.ZERO, radius, 0, TAU, 48, color, 2)
