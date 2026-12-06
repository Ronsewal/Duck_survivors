class_name DefenseWeapon
extends AutoWeapon
## Target filtering and turning for a building mount; delivery stays shared.

var config: DefenseData
var slot: BuildingSlot
var pivot: Node2D
var tracked_targets: Array[HealthComponent] = []


func select_targets(delta: float, values: AbilityLevelData) -> Array[HealthComponent]:
	tracked_targets.clear()
	var radius := owner_stats.resolve(&"range", values.attack_range)
	if config.maximum_range > 0:
		radius = minf(radius, config.maximum_range)
	var candidates := registry.nearby(owner_health.global_position, radius, HealthComponent.Category.ENEMY, HealthComponent.Team.ENEMY)
	candidates.sort_custom(func(a: HealthComponent, b: HealthComponent) -> bool:
		return owner_health.global_position.distance_squared_to(a.global_position) < owner_health.global_position.distance_squared_to(b.global_position))
	for target: HealthComponent in candidates:
		if accepts(target):
			tracked_targets.append(target)
			if tracked_targets.size() >= config.maximum_targets:
				break
	if tracked_targets.is_empty():
		return []
	var direction := owner_health.global_position.direction_to(tracked_targets[0].global_position)
	var desired := direction.angle() - slot.global_rotation
	pivot.rotation = rotate_toward(pivot.rotation, desired, config.turn_speed * delta)
	slot.queue_redraw()
	var ready_targets: Array[HealthComponent] = []
	for target: HealthComponent in tracked_targets:
		var angle := owner_health.global_position.direction_to(target.global_position).angle()
		if absf(angle_difference(pivot.global_rotation, angle)) <= deg_to_rad(config.aim_tolerance_degrees) and has_sight(target):
			ready_targets.append(target)
	return ready_targets


func accepts(target: HealthComponent) -> bool:
	var enemy := target.get_parent() as EnemyController
	if enemy != null:
		if (enemy.data.flying and not config.targets_flying) or (not enemy.data.flying and not config.targets_ground):
			return false
	var offset := target.global_position - owner_health.global_position
	if offset.length() < config.minimum_range:
		return false
	var local_angle := offset.angle() - slot.global_rotation
	if absf(angle_difference(deg_to_rad(config.facing_degrees), local_angle)) > deg_to_rad(config.sector_degrees / 2):
		return false
	return has_sight(target)


func has_sight(target: HealthComponent) -> bool:
	if not config.requires_line_of_sight:
		return true
	var query := PhysicsRayQueryParameters2D.create(muzzle.global_position, target.global_position, 1 | 2)
	query.exclude = [slot.physics_body.get_rid()]
	return slot.get_world_2d().direct_space_state.intersect_ray(query).is_empty()
