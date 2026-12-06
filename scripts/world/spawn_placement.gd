class_name SpawnPlacement
extends RefCounted
## Bounded sampling. A failed placement leaves the unit in the scheduler queue.

var map: LevelMap
var navigation: WorldNavigation
var visible_rect: Callable
var last_error: String = ""
var samples_per_region: int = 32


func choose_formation(event: SpawnEvent, enemy: EnemyData, rng: RandomNumberGenerator, wait: float, entry: Dictionary) -> Vector2:
	var group: Dictionary = entry.formation_group
	if not group.anchor.is_finite():
		for attempt: int in samples_per_region:
			var anchor := choose(event, enemy, rng, wait)
			if not anchor.is_finite():
				return Vector2.INF
			var fits := true
			for index: int in group.offsets.size():
				if not admissible(anchor + group.offsets[index], group.data[index]):
					fits = false
					break
			if fits:
				group.anchor = anchor
				break
		if not group.anchor.is_finite():
			return Vector2.INF
	var point: Vector2 = group.anchor + group.offsets[entry.formation_index]
	return point if admissible(point, enemy) else Vector2.INF


func admissible(point: Vector2, enemy: EnemyData) -> bool:
	var camera: Rect2 = visible_rect.call()
	return valid(point, enemy) and not camera.grow(enemy.collision_radius).has_point(point)


func choose(event: SpawnEvent, enemy: EnemyData, rng: RandomNumberGenerator, _wait: float) -> Vector2:
	var regions: Array[SpawnRegion] = []
	for region: SpawnRegion in map.find_children("*", "SpawnRegion", true, false):
		if region.spawn_group == event.spawn_group:
			regions.append(region)
	if regions.is_empty():
		last_error = "Missing spawn group: %s" % event.spawn_group
		return Vector2.INF
	var camera: Rect2 = visible_rect.call()
	var first := rng.randi_range(0, regions.size() - 1)
	for index: int in regions.size():
		var region := regions[(first + index) % regions.size()]
		for attempt: int in (1 if region.shape == SpawnRegion.Shape.POINT else samples_per_region):
			var point := region.sample_position(rng)
			if valid(point, enemy) and not camera.grow(enemy.collision_radius).has_point(point):
				last_error = ""
				return point
		# Deterministic coverage prevents a camera-edge sliver from being missed
		# merely because the bounded random sample happened to stay on screen.
		if region.shape != SpawnRegion.Shape.POINT:
			for x: int in 9:
				for y: int in 9:
					if region.shape == SpawnRegion.Shape.PERIMETER and x not in [0, 8] and y not in [0, 8]:
						continue
					var point := region.to_global(region.size * (Vector2(x, y) / 8.0 - Vector2.ONE / 2))
					if valid(point, enemy) and not camera.grow(enemy.collision_radius).has_point(point):
						last_error = ""
						return point
	last_error = "No admissible off-camera spawn position for event %s" % event.id
	return Vector2.INF


func valid(point: Vector2, enemy: EnemyData) -> bool:
	var local := map.to_local(point)
	if not map.data.bounds.grow(-enemy.collision_radius).has_point(local):
		return false
	if not enemy.flying and not navigation.walkable(local):
		return false
	for slot: BuildingSlot in map.find_children("*", "BuildingSlot", true, false):
		if slot.is_built() and slot.distance_to(point) < enemy.collision_radius:
			return false
	var query := PhysicsShapeQueryParameters2D.new()
	var circle := CircleShape2D.new()
	circle.radius = enemy.collision_radius
	query.shape = circle
	query.transform = Transform2D(0, point)
	query.collision_mask = 68 if enemy.flying else 71
	return map.get_world_2d().direct_space_state.intersect_shape(query, 1).is_empty()
