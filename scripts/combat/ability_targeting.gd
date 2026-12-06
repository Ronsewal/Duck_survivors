class_name AbilityTargeting
extends RefCounted

const SIGHT_OBSTACLES: int = 1 | 2


## Enemy aims point at eligible targets. Other modes return one world-space point.
static func aims(mode: int, origin: Vector2, candidates: Array[HealthComponent], heading: Vector2, radius: float, cluster_radius: float, limit: int = 1) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if limit <= 0 or not origin.is_finite() or not is_finite(radius) or radius < 0:
		return result
	match mode:
		AbilityData.Targeting.SELF:
			result.append(_aim(origin))
		AbilityData.Targeting.MOVEMENT_DIRECTION:
			var direction := heading.normalized() if heading.is_finite() and not heading.is_zero_approx() else Vector2.RIGHT
			result.append(_aim(origin + direction * radius))
		AbilityData.Targeting.RANDOM_DIRECTION:
			result.append(_aim(origin + Vector2.from_angle(randf() * TAU) * radius))
		AbilityData.Targeting.RANDOM_POSITION:
			var distance := sqrt(randf()) * radius
			result.append(_aim(origin + Vector2.from_angle(randf() * TAU) * distance))
	if not result.is_empty() or mode < AbilityData.Targeting.NEAREST or mode > AbilityData.Targeting.ENEMY_CLUSTER:
		return result

	var reachable: Array[HealthComponent] = []
	var seen: Dictionary[int, bool] = {}
	var radius_squared := radius * radius
	for candidate: Variant in candidates:
		if not TargetRegistry.eligible(candidate):
			continue
		var target: HealthComponent = candidate
		var target_id := target.get_instance_id()
		if not seen.has(target_id) and origin.distance_squared_to(target.global_position) <= radius_squared:
			seen[target_id] = true
			reachable.append(target)
	if mode == AbilityData.Targeting.RANDOM:
		reachable.shuffle()
	else:
		_rank(reachable, mode, origin, cluster_radius)
	for index: int in mini(limit, reachable.size()):
		var target := reachable[index]
		result.append(_aim(target.global_position, target))
	return result


static func accepts_type(target: HealthComponent, ground: bool, flying: bool) -> bool:
	if not is_instance_valid(target):
		return false
	var enemy := target.get_parent() as EnemyController
	if enemy != null and enemy.data != null and enemy.data.flying:
		return flying
	return ground


static func has_sight(source: Node2D, point: Vector2, exclude: Array[RID]) -> bool:
	return is_instance_valid(source) and has_sight_from(source, source.global_position, point, exclude)


static func has_sight_from(source: Node2D, from: Vector2, point: Vector2, exclude: Array[RID]) -> bool:
	if not is_instance_valid(source) or not source.is_inside_tree() or not from.is_finite() or not point.is_finite():
		return false
	if from.is_equal_approx(point):
		return true
	var query := PhysicsRayQueryParameters2D.create(from, point, SIGHT_OBSTACLES, exclude)
	return source.get_world_2d().direct_space_state.intersect_ray(query).is_empty()


static func _aim(point: Vector2, target: HealthComponent = null) -> Dictionary:
	return {"position": point, "target": target}


static func _rank(targets: Array[HealthComponent], mode: int, origin: Vector2, cluster_radius: float) -> void:
	var scores: Dictionary[int, float] = {}
	var distances: Dictionary[int, float] = {}
	for target: HealthComponent in targets:
		var target_id := target.get_instance_id()
		var distance := origin.distance_squared_to(target.global_position)
		distances[target_id] = distance
		match mode:
			AbilityData.Targeting.FARTHEST:
				scores[target_id] = -distance
			AbilityData.Targeting.HIGHEST_HEALTH:
				scores[target_id] = -target.state.health
			AbilityData.Targeting.LOWEST_HEALTH:
				scores[target_id] = target.state.health
			AbilityData.Targeting.ENEMY_CLUSTER:
				scores[target_id] = -_cluster_size(target.global_position, targets, maxf(0.0, cluster_radius))
			_:
				scores[target_id] = distance
	targets.sort_custom(func(a: HealthComponent, b: HealthComponent) -> bool:
		var a_id := a.get_instance_id()
		var b_id := b.get_instance_id()
		if scores[a_id] != scores[b_id]:
			return scores[a_id] < scores[b_id]
		if distances[a_id] != distances[b_id]:
			return distances[a_id] < distances[b_id]
		return a_id < b_id
	)


static func _cluster_size(center: Vector2, targets: Array[HealthComponent], radius: float) -> int:
	var size := 0
	var radius_squared := radius * radius
	for target: HealthComponent in targets:
		if center.distance_squared_to(target.global_position) <= radius_squared:
			size += 1
	return size
