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


func _physics_process(delta: float) -> void:
	cooldown_remaining = maxf(0, cooldown_remaining - delta)
	if not enabled or not owner_health.is_alive() or not owner_health.damage_enabled or owner_health.stunned:
		return
	var values: AbilityLevelData = current_values()
	if ability.delivery == AbilityData.Delivery.ORBIT:
		if orbit == null:
			orbit = OrbitDelivery.new()
			orbit.weapon = self
			owner_health.add_child(orbit)
		return
	var targets := select_targets(delta, values)
	if targets.is_empty():
		return
	for target: HealthComponent in targets:
		fire_at(target, values)
	if cooldown_remaining <= 0:
		cooldown_remaining = owner_stats.resolve(&"cooldown", values.cooldown)


func select_targets(_delta: float, values: AbilityLevelData) -> Array[HealthComponent]:
	var target := registry.nearest(owner_health.global_position, owner_stats.resolve(&"range", values.attack_range), HealthComponent.Category.ENEMY, HealthComponent.Team.ENEMY)
	var result: Array[HealthComponent] = []
	if target != null:
		result.append(target)
	return result


func fire_at(target: HealthComponent, values: AbilityLevelData) -> void:
	var direction := owner_health.global_position.direction_to(target.global_position)
	aim_changed.emit(direction)
	if cooldown_remaining > 0:
		return
	var amount: int = int(owner_stats.resolve(&"amount", values.amount))
	var spread: float = deg_to_rad(owner_stats.resolve(&"spread", values.spread_degrees))
	var shot_direction := muzzle.global_position.direction_to(target.global_position)
	if shot_direction.is_zero_approx():
		shot_direction = direction
	for index: int in amount:
		var event := damage_snapshot(values)
		event.knockback = shot_direction * owner_stats.resolve(&"knockback", values.knockback)
		var projectile := Projectile.new()
		projectile.event = event
		projectile.effects_system = effects_system
		projectile.effects = effect_snapshots(values)
		var angle: float = 0 if amount == 1 else spread * (float(index) / (amount - 1) - 0.5)
		projectile.direction = shot_direction.rotated(angle)
		projectile.speed = owner_stats.resolve(&"projectile_speed", values.projectile_speed)
		projectile.remaining_lifetime = owner_stats.resolve(&"duration", values.lifetime)
		projectile.remaining_pierce = int(owner_stats.resolve(&"pierce", values.pierce))
		projectile.remaining_bounces = int(owner_stats.resolve(&"bounce", 0))
		projectile.bounce_range = owner_stats.resolve(&"range", values.attack_range)
		projectile.registry = registry
		projectile.color = ability.projectile_color
		projectile.visual_radius = ability.projectile_radius
		projectile.position = projectile_parent.to_local(muzzle.global_position)
		projectile_parent.add_child(projectile)
		shot_count += 1
		fired.emit(projectile)


func current_values() -> AbilityLevelData:
	return ability.levels[clampi(ability_level - 1, 0, ability.levels.size() - 1)]


func damage_snapshot(values: AbilityLevelData) -> DamageEvent:
	var event := DamageEvent.new(owner_stats.resolve(&"damage", values.damage), owner_health.team, ability.id)
	event.source_instance_id = owner_health.get_instance_id()
	event.critical_chance = owner_stats.resolve(&"critical_chance", values.critical_chance)
	event.critical_multiplier = owner_stats.resolve(&"critical_multiplier", values.critical_multiplier)
	event.allowed_categories = HealthComponent.Category.ENEMY
	return event


func effect_snapshots(values: AbilityLevelData) -> Array[EffectSnapshot]:
	var result: Array[EffectSnapshot] = []
	for effect: EffectData in ability.effects + values.effects:
		var snapshot := EffectSnapshot.new(effect, values.area_radius)
		snapshot.radius = owner_stats.resolve(&"area", snapshot.radius)
		snapshot.duration = owner_stats.resolve(&"duration", snapshot.duration)
		snapshot.interval = maxf(0.01, owner_stats.resolve(&"hit_interval", snapshot.interval))
		if effect.kind in [EffectData.Kind.DAMAGE, EffectData.Kind.BURNING, EffectData.Kind.POISON]:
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
