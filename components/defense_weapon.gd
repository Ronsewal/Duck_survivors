class_name DefenseWeapon
extends AutoWeapon
## The mount first limits acquisition, then turns and admits aligned aims.

var config: DefenseData
var slot: BuildingSlot
var pivot: Node2D
var tracked_targets: Array[HealthComponent] = []
var _pending: Array[Dictionary] = []


func search_range(values: AbilityLevelData) -> float:
	var radius := super.search_range(values)
	return minf(radius, config.maximum_range) if config.maximum_range > 0 else radius


func heading() -> Vector2:
	return pivot.global_transform.x.normalized()


func sight_exclusions() -> Array[RID]:
	return [slot.physics_body.get_rid()]


func needs_sight() -> bool:
	return config.requires_line_of_sight or super.needs_sight()


func target_filter() -> Callable:
	return AbilityTargeting.accepts_type.bind(config.targets_ground and ability.targets_ground, config.targets_flying and ability.targets_flying)


func within_sector(point: Vector2) -> bool:
	var offset := point - owner_health.global_position
	if offset.length() < config.minimum_range:
		return false
	var angle := offset.angle() - slot.global_rotation
	return absf(angle_difference(deg_to_rad(config.facing_degrees), angle)) <= deg_to_rad(config.sector_degrees * 0.5)


func accepts(target: HealthComponent) -> bool:
	return within_sector(target.global_position) and super.accepts(target)


func select_aims(delta: float, values: AbilityLevelData) -> Array[Dictionary]:
	var mode := ability.targeting
	if ability.delivery in [AbilityData.Delivery.AURA, AbilityData.Delivery.ORBIT]:
		mode = AbilityData.Targeting.NEAREST
	# Hold a random aim while turning so a slow mount can finish acquiring it.
	var random_aim := mode in [AbilityData.Targeting.RANDOM, AbilityData.Targeting.RANDOM_DIRECTION, AbilityData.Targeting.RANDOM_POSITION]
	if not random_aim or _pending.is_empty():
		_pending = find_aims(mode, values, config.maximum_targets)
	tracked_targets.clear()
	var valid: Array[Dictionary] = []
	var origin := owner_health.global_position
	var range_squared := search_range(values) ** 2
	for aim: Dictionary in _pending:
		if aim.target != null:
			if not TargetRegistry.eligible(aim.target) or not accepts(aim.target):
				continue
			if origin.distance_squared_to(aim.target.global_position) > range_squared:
				continue
			aim.position = aim.target.global_position
			tracked_targets.append(aim.target)
		elif mode != AbilityData.Targeting.SELF:
			var distance_squared := origin.distance_squared_to(aim.position)
			if not within_sector(aim.position) or (distance_squared > range_squared and not is_equal_approx(distance_squared, range_squared)):
				continue
			if needs_sight() and not AbilityTargeting.has_sight(muzzle, aim.position, sight_exclusions()):
				continue
		valid.append(aim)
	if valid.is_empty():
		_pending.clear()
		return []
	if mode == AbilityData.Targeting.SELF:
		return valid
	var desired := origin.direction_to(valid[0].position).angle() - slot.global_rotation
	pivot.rotation = rotate_toward(pivot.rotation, desired, config.turn_speed * delta)
	slot.queue_redraw()
	var ready: Array[Dictionary] = []
	for aim: Dictionary in valid:
		var angle := origin.direction_to(aim.position).angle()
		if absf(angle_difference(pivot.global_rotation, angle)) <= deg_to_rad(config.aim_tolerance_degrees):
			ready.append(aim)
	if not ready.is_empty() and cooldown_remaining <= 0:
		_pending.clear()
	return ready
