class_name AutoWeapon
extends Node
## Shared weapon source contract for player and future defense modules.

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


func _physics_process(delta: float) -> void:
	cooldown_remaining = maxf(0, cooldown_remaining - delta)
	if not enabled or not owner_health.is_alive() or not owner_health.damage_enabled:
		return
	var values: AbilityLevelData = ability.levels[clampi(ability_level - 1, 0, ability.levels.size() - 1)]
	var target := registry.nearest(owner_health.global_position, owner_stats.value(&"range", values.attack_range), HealthComponent.Category.ENEMY, HealthComponent.Team.ENEMY)
	if target == null:
		return
	var direction := owner_health.global_position.direction_to(target.global_position)
	aim_changed.emit(direction)
	if cooldown_remaining > 0:
		return
	for index: int in int(owner_stats.value(&"amount", values.amount)):
		var event := DamageEvent.new(owner_stats.value(&"damage", values.damage), owner_health.team, ability.id)
		event.critical_chance = owner_stats.value(&"critical_chance")
		event.critical_multiplier = owner_stats.value(&"critical_multiplier", 2.0)
		event.allowed_categories = HealthComponent.Category.ENEMY
		var projectile := Projectile.new()
		projectile.event = event
		projectile.direction = direction
		projectile.speed = owner_stats.value(&"projectile_speed", values.projectile_speed)
		projectile.remaining_lifetime = owner_stats.value(&"duration", values.lifetime)
		projectile.remaining_pierce = int(owner_stats.value(&"pierce", values.pierce))
		projectile.position = projectile_parent.to_local(muzzle.global_position)
		projectile_parent.add_child(projectile)
		shot_count += 1
		fired.emit(projectile)
	cooldown_remaining = owner_stats.value(&"cooldown", values.cooldown)
