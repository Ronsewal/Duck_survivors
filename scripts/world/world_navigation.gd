class_name WorldNavigation
extends Node

var cell_size: int = 32
var clearance: float = 32.0
var map: LevelMap
var grid := AStarGrid2D.new()
var revision: int = 0
var cache_hits: int = 0
var _paths: Dictionary[Vector4i, PackedVector2Array] = {}


func configure(level_map: LevelMap) -> void:
	map = level_map
	cell_size = map.data.navigation_cell_size
	clearance = map.data.navigation_clearance
	for slot: BuildingSlot in map.find_children("*", "BuildingSlot", true, false):
		slot.changed.connect(_on_building_changed)
	rebuild()


func _on_building_changed(_slot: BuildingSlot) -> void:
	rebuild()


func rebuild() -> void:
	var bounds: Rect2 = map.data.bounds
	grid.region = Rect2i(Vector2i.ZERO, Vector2i((bounds.size / cell_size).ceil()))
	grid.cell_size = Vector2.ONE * cell_size
	grid.offset = bounds.position + Vector2.ONE * cell_size / 2.0
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	grid.update()
	var obstacles: Array[Rect2] = []
	for rock: MapObstacle in map.find_children("*", "MapObstacle", true, false):
		obstacles.append(Rect2(rock.position - rock.size / 2, rock.size).grow(clearance))
	for slot: BuildingSlot in map.find_children("*", "BuildingSlot", true, false):
		if slot.building != null and slot.building.blocks_movement and slot.is_built():
			var local_rect := Rect2(-slot.building.footprint / 2, slot.building.footprint)
			var world_rect: Rect2 = map.global_transform.affine_inverse() * slot.global_transform * local_rect
			obstacles.append(world_rect.grow(clearance))
	for x: int in grid.region.size.x:
		for y: int in grid.region.size.y:
			var cell := Vector2i(x, y)
			var point: Vector2 = grid.get_point_position(cell)
			var solid: bool = not bounds.grow(-clearance).has_point(point)
			for obstacle: Rect2 in obstacles:
				if obstacle.has_point(point):
					solid = true
					break
			grid.set_point_solid(cell, solid)
	revision += 1
	_paths.clear()


func cell_at(point: Vector2) -> Vector2i:
	return Vector2i(((point - map.data.bounds.position) / cell_size).floor())


func walkable(point: Vector2) -> bool:
	var cell := cell_at(point)
	return grid.is_in_boundsv(cell) and not grid.is_point_solid(cell)


func _nearest_free(cell: Vector2i) -> Vector2i:
	if grid.is_in_boundsv(cell) and not grid.is_point_solid(cell):
		return cell
	for radius: int in range(1, 9):
		for x: int in range(-radius, radius + 1):
			for y: int in range(-radius, radius + 1):
				if maxi(absi(x), absi(y)) != radius:
					continue
				var candidate := cell + Vector2i(x, y)
				if grid.is_in_boundsv(candidate) and not grid.is_point_solid(candidate):
					return candidate
	return Vector2i(-1, -1)


func path(start: Vector2, finish: Vector2) -> PackedVector2Array:
	var from := _nearest_free(cell_at(start))
	var to := _nearest_free(cell_at(finish))
	if from == Vector2i(-1, -1) or to == Vector2i(-1, -1):
		return PackedVector2Array()
	var key := Vector4i(from.x, from.y, to.x, to.y)
	if _paths.has(key):
		cache_hits += 1
		return _paths[key].duplicate()
	var result: PackedVector2Array = grid.get_point_path(from, to)
	if _paths.size() >= 256:
		_paths.clear()
	_paths[key] = result
	return result.duplicate()


func path_to_target(start: Vector2, target: HealthComponent, attack_range: float) -> PackedVector2Array:
	var direction := (start - target.global_position).normalized()
	if direction.is_zero_approx():
		direction = Vector2.DOWN
	var stand_off: float = target.target_radius + attack_range * 0.1 + clearance
	# Check alternative approaches if the direct approach is blocked or disconnected.
	for angle: float in [0.0, PI / 4, -PI / 4, PI / 2, -PI / 2, PI]:
		var destination := target.global_position + direction.rotated(angle) * stand_off
		if not walkable(destination):
			continue
		var result := path(start, destination)
		if not result.is_empty():
			return result
	return PackedVector2Array()


func has_line_of_sight(from: Vector2, target: HealthComponent) -> bool:
	if not TargetRegistry.eligible(target):
		return false
	var exclude: Array[RID] = []
	var actor: Node = target.get_parent()
	if actor is BuildingSlot and actor.physics_body != null:
		exclude.append(actor.physics_body.get_rid())
	var query := PhysicsRayQueryParameters2D.create(from, target.global_position, 3, exclude)
	return map.get_world_2d().direct_space_state.intersect_ray(query).is_empty()
