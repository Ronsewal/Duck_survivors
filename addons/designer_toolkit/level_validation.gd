@tool
extends RefCounted


class Result extends RefCounted:
	var errors := PackedStringArray()
	var grid: AStarGrid2D
	var routes: Dictionary[NodePath, PackedVector2Array] = {}


static func inspect(map: LevelMap, validate: bool = true) -> Result:
	var result := Result.new()
	if map == null:
		result.errors.append("Select a LevelMap")
		return result
	if validate:
		result.errors = map.validate_layout()
	var data := map.data
	if data == null or not data.bounds.is_finite() or not data.bounds.has_area():
		return result
	if data.navigation_cell_size <= 0 or not is_finite(data.navigation_clearance) or data.navigation_clearance <= 0:
		return result
	result.grid = AStarGrid2D.new()
	WorldNavigation.build_grid(map, result.grid, Engine.is_editor_hint() or not map.is_inside_tree())
	var hq: BuildingSlot
	for slot: BuildingSlot in map.find_children("*", "BuildingSlot", true, false):
		if slot.building == null or not slot.building.is_headquarters():
			continue
		if hq != null:
			return result
		hq = slot
	if hq == null or not hq.building.footprint.is_finite() or hq.building.footprint.x <= 0 or hq.building.footprint.y <= 0:
		return result
	var world_to_map := map.global_transform.affine_inverse()
	var size := hq.building.footprint
	var footprint: Rect2 = world_to_map * hq.global_transform * Rect2(-size / 2, size)
	var clearance := data.navigation_clearance if hq.building.blocks_movement else 0.0
	var approaches := footprint.grow(clearance + data.navigation_cell_size)
	var links := _find_routes(result.grid, approaches)
	var player := map.get_node_or_null("PlayerSpawn") as Marker2D
	if player != null:
		var player_cell := _cell_at(result.grid, world_to_map * player.global_position)
		result.routes[map.get_path_to(player)] = _route(result.grid, links, player_cell)
		if validate and not links.has(player_cell):
			result.errors.append("PlayerSpawn has no walkable path to HQ %s" % map.get_path_to(hq))
	for spawn: SpawnRegion in map.find_children("*", "SpawnRegion", true, false):
		var path := map.get_path_to(spawn)
		var transform := world_to_map * spawn.global_transform
		var start := _cell_at(result.grid, transform.origin)
		var reachable := false
		var disconnected := false
		var best_distance := INF
		for cell: Vector2i in _spawn_cells(result.grid, spawn, transform):
			if not _walkable(result.grid, cell):
				continue
			if not links.has(cell):
				disconnected = true
				continue
			var distance := result.grid.get_point_position(cell).distance_squared_to(transform.origin)
			if distance < best_distance:
				start = cell
				best_distance = distance
			reachable = true
		result.routes[path] = _route(result.grid, links, start) if reachable else PackedVector2Array()
		if validate and not reachable:
			result.errors.append("Spawn %s has no walkable path to HQ %s" % [path, map.get_path_to(hq)])
		elif validate and disconnected:
			result.errors.append("Spawn %s contains walkable cells disconnected from HQ %s" % [path, map.get_path_to(hq)])
	return result


static func _walkable(grid: AStarGrid2D, cell: Vector2i) -> bool:
	return grid.is_in_boundsv(cell) and not grid.is_point_solid(cell)


static func _cell_at(grid: AStarGrid2D, point: Vector2) -> Vector2i:
	return Vector2i(((point - grid.offset) / grid.cell_size + Vector2.ONE / 2).floor())


static func _cells_in_rect(grid: AStarGrid2D, rect: Rect2) -> Rect2i:
	var first := _cell_at(grid, rect.position)
	var last := _cell_at(grid, rect.end)
	return Rect2i(first, last - first + Vector2i.ONE).intersection(grid.region)


static func _find_routes(grid: AStarGrid2D, approaches: Rect2) -> Dictionary[Vector2i, Vector2i]:
	# Trace routes from all free approaches in one flood fill. The corner rule
	# matches WorldNavigation's DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES.
	var links: Dictionary[Vector2i, Vector2i] = {}
	var frontier: Array[Vector2i] = []
	var cells := _cells_in_rect(grid, approaches)
	for y: int in range(cells.position.y, cells.end.y):
		for x: int in range(cells.position.x, cells.end.x):
			var cell := Vector2i(x, y)
			if _walkable(grid, cell) and approaches.has_point(grid.get_point_position(cell)):
				links[cell] = cell
				frontier.append(cell)
	var cursor := 0
	while cursor < frontier.size():
		var current := frontier[cursor]
		cursor += 1
		for x: int in range(-1, 2):
			for y: int in range(-1, 2):
				var cell := current + Vector2i(x, y)
				if links.has(cell) or not _walkable(grid, cell):
					continue
				if x != 0 and y != 0 and (not _walkable(grid, current + Vector2i(x, 0)) or not _walkable(grid, current + Vector2i(0, y))):
					continue
				links[cell] = current
				frontier.append(cell)
	return links


static func _route(grid: AStarGrid2D, links: Dictionary[Vector2i, Vector2i], start: Vector2i) -> PackedVector2Array:
	var path := PackedVector2Array()
	if not links.has(start):
		return path
	var destination := start
	while links[destination] != destination:
		destination = links[destination]
	return grid.get_point_path(start, destination)


static func _spawn_cells(grid: AStarGrid2D, spawn: SpawnRegion, transform: Transform2D) -> Array[Vector2i]:
	if spawn.shape == SpawnRegion.Shape.POINT:
		return [_cell_at(grid, transform.origin)]
	var size := spawn.size
	if not size.is_finite() or size.x <= 0 or size.y <= 0:
		return []
	var footprint := NightPlacement.rectangle_polygon(transform, size)
	var cells := _cells_in_rect(grid, transform * Rect2(-size / 2, size))
	var output: Array[Vector2i] = []
	for y: int in range(cells.position.y, cells.end.y):
		for x: int in range(cells.position.x, cells.end.x):
			var cell := Vector2i(x, y)
			var center := grid.get_point_position(cell)
			if spawn.shape == SpawnRegion.Shape.AREA and Geometry2D.is_point_in_polygon(center, footprint):
				output.append(cell)
				continue
			var rect := Rect2(center - grid.cell_size / 2, grid.cell_size)
			if _touches_perimeter(rect, footprint):
				output.append(cell)
	return output


static func _touches_perimeter(rect: Rect2, footprint: PackedVector2Array) -> bool:
	var corners := NightPlacement.rectangle_polygon(Transform2D(0, rect.get_center()), rect.size)
	for index: int in footprint.size():
		var first := footprint[index]
		if rect.has_point(first):
			return true
		var last := footprint[(index + 1) % footprint.size()]
		for edge: int in corners.size():
			if Geometry2D.segment_intersects_segment(first, last, corners[edge], corners[(edge + 1) % corners.size()]) != null:
				return true
	return false
