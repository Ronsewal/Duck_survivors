@tool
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
	build_grid(map, grid, false)
	revision += 1
	_paths.clear()


static func build_grid(level_map: LevelMap, target: AStarGrid2D, use_initial_state: bool) -> void:
	var data := level_map.data
	var bounds: Rect2 = data.bounds
	var step: int = data.navigation_cell_size
	var margin: float = data.navigation_clearance
	target.region = Rect2i(Vector2i.ZERO, Vector2i((bounds.size / step).ceil()))
	target.cell_size = Vector2.ONE * step
	target.offset = bounds.position + Vector2.ONE * step / 2.0
	target.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	target.update()
	var world_to_map := level_map.global_transform.affine_inverse()
	var obstacles: Array[Rect2] = []
	var perimeter := level_map.get_node_or_null("Perimeter") as BasePerimeter
	if perimeter != null:
		var transform := world_to_map * perimeter.global_transform
		for wall: Rect2 in perimeter.walls(data.player_bounds):
			obstacles.append((transform * wall).grow(margin))
	for rock: MapObstacle in level_map.find_children("*", "MapObstacle", true, false):
		if not rock.size.is_finite() or rock.size.x <= 0 or rock.size.y <= 0:
			continue
		var transform := world_to_map * rock.global_transform
		obstacles.append((transform * Rect2(-rock.size / 2, rock.size)).grow(margin))
	for slot: BuildingSlot in level_map.find_children("*", "BuildingSlot", true, false):
		var built := slot.initial_state == BuildingSlot.InitialState.BUILT if use_initial_state else slot.is_built()
		if not built or slot.building == null or not slot.building.blocks_movement:
			continue
		var size := slot.building.footprint
		if not size.is_finite() or size.x <= 0 or size.y <= 0:
			continue
		var transform := world_to_map * slot.global_transform
		obstacles.append((transform * Rect2(-size / 2, size)).grow(margin))
	var walkable_bounds := bounds.grow(-margin)
	for x: int in target.region.size.x:
		for y: int in target.region.size.y:
			var cell := Vector2i(x, y)
			var point := target.get_point_position(cell)
			var solid := not walkable_bounds.has_point(point)
			if not solid:
				for obstacle: Rect2 in obstacles:
					if obstacle.has_point(point):
						solid = true
						break
			target.set_point_solid(cell, solid)


func cell_at(point: Vector2) -> Vector2i:
	return Vector2i(((point - map.data.bounds.position) / cell_size).floor())


func walkable(point: Vector2) -> bool:
	var cell := cell_at(point)
	return grid.is_in_boundsv(cell) and not grid.is_point_solid(cell)


func closest_walkable(point: Vector2) -> Vector2:
	if walkable(point):
		return point
	var cell := _nearest_free(cell_at(point))
	return grid.get_point_position(cell) if grid.is_in_boundsv(cell) else Vector2.INF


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
	var distances: Array[float] = [stand_off]
	# The target radius can be smaller than the rectangular footprint, and
	# navigation cells can round an otherwise valid point into its clearance.
	if target.get_parent() is BuildingSlot:
		distances.append(stand_off + cell_size)
	for distance: float in distances:
		for angle: float in [0.0, PI / 4, -PI / 4, PI / 2, -PI / 2, PI, 3 * PI / 4, -3 * PI / 4]:
			var destination := target.global_position + direction.rotated(angle) * distance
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
	return has_clear_path(from, target.global_position, exclude)


func has_clear_path(from: Vector2, to: Vector2, exclude: Array[RID] = []) -> bool:
	var query := PhysicsRayQueryParameters2D.create(from, to, 3, exclude)
	return map.get_world_2d().direct_space_state.intersect_ray(query).is_empty()
