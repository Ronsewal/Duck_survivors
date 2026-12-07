@tool
class_name NightPlacement
extends RefCounted
## Find the nearest admissible center on the boundaries of expanded footprints.
## Intersections cover exits constrained by several buildings, rocks or map edges.


static func rectangle_polygon(transform: Transform2D, size: Vector2) -> PackedVector2Array:
	var half := size / 2
	return transform * PackedVector2Array([Vector2(-half.x, -half.y), Vector2(half.x, -half.y), half, Vector2(-half.x, half.y)])


static func nearest_free_position(map: LevelMap, player: PlayerController, slots: Array[BuildingSlot]) -> Vector2:
	var origin := player.global_position
	var radius: float = player.data.collision_radius
	var bounds := map.data.effective_player_bounds()
	var bounds_polygon := rectangle_polygon(map.global_transform * Transform2D(0, bounds.get_center()), bounds.size)
	var inset_bounds := Geometry2D.offset_polygon(bounds_polygon, -radius - 0.5)
	if inset_bounds.is_empty():
		return Vector2.INF
	if admissible(origin, player, slots, map):
		return origin
	var blockers: Array[PackedVector2Array] = []
	for slot: BuildingSlot in slots:
		if slot.is_built():
			blockers.append_array(Geometry2D.offset_polygon(rectangle_polygon(slot.global_transform, slot.building.footprint), radius + 0.5, Geometry2D.JOIN_ROUND))
	for shape: CollisionShape2D in map.find_children("*", "CollisionShape2D", true, false):
		if shape.disabled or not shape.shape is RectangleShape2D or not shape.get_parent() is StaticBody2D:
			continue
		var body := shape.get_parent() as StaticBody2D
		if body.collision_layer & 1:
			blockers.append_array(Geometry2D.offset_polygon(rectangle_polygon(shape.global_transform, (shape.shape as RectangleShape2D).size), radius + 0.5, Geometry2D.JOIN_ROUND))
	var borders: Array[PackedVector2Array] = blockers.duplicate()
	borders.append(inset_bounds[0])
	var candidates := PackedVector2Array()
	for polygon: PackedVector2Array in borders:
		for index: int in polygon.size():
			var a := polygon[index]
			var b := polygon[(index + 1) % polygon.size()]
			candidates.append(a)
			candidates.append(Geometry2D.get_closest_point_to_segment(origin, a, b))
	for first: int in borders.size():
		for second: int in range(first + 1, borders.size()):
			for i: int in borders[first].size():
				for j: int in borders[second].size():
					var intersection: Variant = Geometry2D.segment_intersects_segment(borders[first][i], borders[first][(i + 1) % borders[first].size()], borders[second][j], borders[second][(j + 1) % borders[second].size()])
					if intersection != null:
						candidates.append(intersection)
	var best := Vector2.INF
	var distance := INF
	for point: Vector2 in candidates:
		var squared := origin.distance_squared_to(point)
		if squared < distance and admissible(point, player, slots, map):
			best = point
			distance = squared
	return best


static func admissible(point: Vector2, player: PlayerController, slots: Array[BuildingSlot], map: LevelMap) -> bool:
	var rect := map.data.effective_player_bounds()
	var bounds := rectangle_polygon(map.global_transform * Transform2D(0, rect.get_center()), rect.size)
	if not Geometry2D.is_point_in_polygon(point, bounds):
		return false
	for index: int in bounds.size():
		if point.distance_to(Geometry2D.get_closest_point_to_segment(point, bounds[index], bounds[(index + 1) % bounds.size()])) < player.data.collision_radius:
			return false
	# Check runtime geometry too: a just-built body's deferred physics layer may
	# not yet have synchronized, and walkable buildings must also be exited.
	for slot: BuildingSlot in slots:
		if slot.is_built() and slot.distance_to(point) < player.data.collision_radius + 0.05:
			return false
	var query := PhysicsShapeQueryParameters2D.new()
	query.shape = player.get_node("CollisionShape2D").shape
	query.transform = Transform2D(0, point)
	query.collision_mask = 67
	query.exclude = [player.get_rid()]
	return player.get_world_2d().direct_space_state.intersect_shape(query, 1).is_empty()
