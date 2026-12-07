class_name AutoWeapon
extends Node
## Shared weapon source contract for player and building defense mounts.

signal aim_changed(direction: Vector2)
signal fired(projectile: Projectile)

var ability: AbilityData
var ability_level: int = 1
var owner_health: HealthComponent
var owner_stats: StatBlock
var registry: TargetRegistry
var projectile_parent: Node2D
var muzzle: Node2D
var enabled: bool = true
var cooldown_remaining: float = 0.0
var shot_count: int = 0
var effects_system: EffectSystem
var orbit: OrbitDelivery


func active() -> bool:
	return enabled and not is_queued_for_deletion() and owner_health.is_alive() and owner_health.damage_enabled and not owner_health.stunned


func _physics_process(delta: float) -> void:
	cooldown_remaining = maxf(0, cooldown_remaining - delta)
	if not active():
		return
	var values := current_values()
	if ability.delivery in [AbilityData.Delivery.ORBIT, AbilityData.Delivery.AURA]:
		if orbit == null:
			orbit = OrbitDelivery.new()
			orbit.weapon = self
			add_child(orbit)
		return
	var aims := select_aims(delta, values)
	if aims.is_empty():
		return
	var ready := cooldown_remaining <= 0
	for aim: Dictionary in aims:
		if aim.target != null and not TargetRegistry.eligible(aim.target):
			continue
		activate(aim.position, aim.target, values)
	if ready:
		cooldown_remaining = owner_stats.resolve(&"cooldown", values.cooldown)


func search_range(values: AbilityLevelData) -> float:
	return owner_stats.resolve(&"range", values.attack_range)


func heading() -> Vector2:
	var player := owner_health.get_parent() as PlayerController
	return player.last_movement_direction if player != null else muzzle.global_transform.x.normalized()


func target_filter() -> Callable:
	return AbilityTargeting.accepts_type.bind(ability.targets_ground, ability.targets_flying)


func sight_exclusions() -> Array[RID]:
	return []


func needs_sight() -> bool:
	return ability.requires_line_of_sight


func accepts(target: HealthComponent) -> bool:
	return target_filter().call(target) and has_sight(target)


func has_sight(target: HealthComponent) -> bool:
	return not needs_sight() or AbilityTargeting.has_sight(muzzle, target.global_position, sight_exclusions())


func select_aims(_delta: float, values: AbilityLevelData) -> Array[Dictionary]:
	return find_aims(ability.targeting, values, 1)


func select_targets(delta: float, values: AbilityLevelData) -> Array[HealthComponent]:
	var result: Array[HealthComponent] = []
	for aim: Dictionary in select_aims(delta, values):
		if aim.target != null:
			result.append(aim.target)
	return result


func find_aims(mode: int, values: AbilityLevelData, limit: int) -> Array[Dictionary]:
	var origin := owner_health.global_position
	var radius := search_range(values)
	var candidates: Array[HealthComponent] = []
	if mode not in [AbilityData.Targeting.MOVEMENT_DIRECTION, AbilityData.Targeting.RANDOM_DIRECTION, AbilityData.Targeting.SELF, AbilityData.Targeting.RANDOM_POSITION]:
		for target: HealthComponent in registry.nearby(origin, radius, HealthComponent.Category.ENEMY, HealthComponent.Team.ENEMY):
			if accepts(target):
				candidates.append(target)
	var aims := AbilityTargeting.aims(mode, origin, candidates, heading(), radius, owner_stats.resolve(&"area", values.area_radius), limit)
	if needs_sight() and not aims.is_empty() and aims[0].target == null and mode != AbilityData.Targeting.SELF:
		if not AbilityTargeting.has_sight(muzzle, aims[0].position, sight_exclusions()):
			aims.clear()
	return aims


func fire_at(target: HealthComponent, values: AbilityLevelData) -> void:
	if TargetRegistry.eligible(target):
		activate(target.global_position, target, values)


func activate(point: Vector2, target: HealthComponent, values: AbilityLevelData) -> void:
	var direction := owner_health.global_position.direction_to(point)
	if direction.is_zero_approx():
		direction = heading()
	aim_changed.emit(direction)
	if cooldown_remaining > 0:
		return
	var shot_direction := muzzle.global_position.direction_to(point)
	if shot_direction.is_zero_approx() or ability.targeting in [AbilityData.Targeting.SELF, AbilityData.Targeting.MOVEMENT_DIRECTION, AbilityData.Targeting.RANDOM_DIRECTION]:
		shot_direction = direction
	match ability.delivery:
		AbilityData.Delivery.PROJECTILE:
			_fire_projectiles(shot_direction, target, values)
		AbilityData.Delivery.CHAIN:
			if target != null:
				_chain(target, values)
				shot_count += 1
		AbilityData.Delivery.AREA, AbilityData.Delivery.BEAM, AbilityData.Delivery.DEPLOYABLE, AbilityData.Delivery.MELEE:
			var field := AbilityField.new()
			field.configure(self, values, direction if ability.delivery == AbilityData.Delivery.MELEE else shot_direction)
			var origin := muzzle.global_position if ability.delivery == AbilityData.Delivery.BEAM else point
			if ability.delivery == AbilityData.Delivery.MELEE:
				origin = owner_health.global_position
			field.position = projectile_parent.to_local(origin)
			projectile_parent.add_child(field)
			field.start()
			shot_count += 1


func _fire_projectiles(direction: Vector2, target: HealthComponent, values: AbilityLevelData) -> void:
	var amount := int(owner_stats.resolve(&"amount", values.amount))
	var spread := deg_to_rad(owner_stats.resolve(&"spread", values.spread_degrees))
	for index: int in amount:
		var offset := 0.0 if amount == 1 else float(index) / (amount - 1) - 0.5
		var projectile := Projectile.new()
		projectile.direction = direction.rotated(spread * offset)
		projectile.event = damage_snapshot(values)
		projectile.event.knockback = projectile.direction * owner_stats.resolve(&"knockback", values.knockback)
		projectile.effects_system = effects_system
		projectile.effects = effect_snapshots(values)
		projectile.speed = owner_stats.resolve(&"projectile_speed", values.projectile_speed)
		projectile.remaining_lifetime = owner_stats.resolve(&"duration", values.lifetime)
		projectile.remaining_pierce = int(owner_stats.resolve(&"pierce", values.pierce))
		projectile.remaining_bounces = int(owner_stats.resolve(&"bounce", values.bounce))
		projectile.bounce_range = values.bounce_range if values.bounce_range > 0 else search_range(values)
		projectile.global_ricochet = values.global_ricochet
		if values.impact_area_duration > 0:
			projectile.impact_area = Vector4(values.impact_area_radius, values.impact_area_duration, values.impact_area_damage, values.impact_area_interval)
		projectile.homing_strength = values.homing_strength
		projectile.homing_target = target
		projectile.target_filter = projectile.event.target_filter
		projectile.registry = registry
		projectile.color = ability.projectile_color
		projectile.visual_radius = ability.projectile_radius
		projectile.position = projectile_parent.to_local(muzzle.global_position + direction.orthogonal() * values.muzzle_spacing * offset)
		projectile_parent.add_child(projectile)
		shot_count += 1
		fired.emit(projectile)


func _chain(first: HealthComponent, values: AbilityLevelData) -> void:
	var victim := first
	var origin := muzzle.global_position
	var struck := {}
	var event := damage_snapshot(values)
	var effects := effect_snapshots(values)
	var distance := owner_stats.resolve(&"range", values.chain_jump_range)
	var line := Line2D.new()
	line.width = 3
	line.default_color = ability.projectile_color
	projectile_parent.add_child(line)
	line.add_point(line.to_local(origin))
	for index: int in int(owner_stats.resolve(&"amount", values.amount)):
		if victim == null:
			break
		var point := victim.global_position
		line.add_point(line.to_local(point))
		var hit := event.snapshot()
		hit.knockback = origin.direction_to(point) * owner_stats.resolve(&"knockback", values.knockback)
		effects_system.impact(point, hit, effects, victim, struck)
		struck[victim.get_instance_id()] = true
		origin = point
		event.damage *= values.chain_damage_multiplier
		for effect: EffectSnapshot in effects:
			if effect.kind in [EffectData.Kind.DAMAGE, EffectData.Kind.EXPLOSION]:
				effect.amount *= values.chain_damage_multiplier
		victim = null
		var best_distance := INF
		for candidate: HealthComponent in registry.nearby(point, distance, HealthComponent.Category.ENEMY, HealthComponent.Team.ENEMY):
			var d := point.distance_squared_to(candidate.global_position)
			if struck.has(candidate.get_instance_id()) or d >= best_distance or not event.target_filter.call(candidate):
				continue
			if needs_sight() and not AbilityTargeting.has_sight_from(muzzle, point, candidate.global_position, sight_exclusions()):
				continue
			victim = candidate
			best_distance = d
	var tween := line.create_tween()
	tween.tween_property(line, "modulate:a", 0.0, 0.12)
	tween.tween_callback(line.queue_free)


func current_values() -> AbilityLevelData:
	return ability.levels[clampi(ability_level - 1, 0, ability.levels.size() - 1)]


func damage_snapshot(values: AbilityLevelData) -> DamageEvent:
	var event := DamageEvent.new(owner_stats.resolve(&"damage", values.damage), owner_health.team, ability.id)
	event.source_instance_id = owner_health.get_instance_id()
	event.critical_chance = owner_stats.resolve(&"critical_chance", values.critical_chance)
	event.critical_multiplier = owner_stats.resolve(&"critical_multiplier", values.critical_multiplier)
	event.target_filter = target_filter()
	event.allowed_categories = HealthComponent.Category.ENEMY
	return event


func effect_snapshots(values: AbilityLevelData) -> Array[EffectSnapshot]:
	var result: Array[EffectSnapshot] = []
	for effect: EffectData in ability.effects + values.effects:
		var snapshot := EffectSnapshot.new(effect, values.area_radius)
		snapshot.radius = owner_stats.resolve(&"area", snapshot.radius)
		snapshot.duration = owner_stats.resolve(&"duration", snapshot.duration)
		snapshot.interval = maxf(0.01, owner_stats.resolve(&"hit_interval", snapshot.interval))
		if effect.kind in [EffectData.Kind.DAMAGE, EffectData.Kind.BURNING, EffectData.Kind.POISON] or snapshot.overrides_attack_damage:
			snapshot.amount = owner_stats.resolve(&"damage", snapshot.amount)
		if effect.kind in [EffectData.Kind.BURNING, EffectData.Kind.POISON, EffectData.Kind.SLOW, EffectData.Kind.ARMOR_REDUCTION, EffectData.Kind.KNOCKBACK]:
			snapshot.amount *= owner_stats.resolve(&"status_efficiency", 1.0)
		if effect.kind == EffectData.Kind.KNOCKBACK:
			snapshot.amount = owner_stats.resolve(&"knockback", snapshot.amount)
		if effect.kind == EffectData.Kind.STUN:
			snapshot.duration *= owner_stats.resolve(&"status_efficiency", 1.0)
		snapshot.chance = clampf(snapshot.chance, 0.0, 1.0)
		result.append(snapshot)
	return result
