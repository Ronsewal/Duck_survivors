extends RefCounted

const LevelValidation = preload("res://addons/designer_toolkit/level_validation.gd")


static func run(tree: SceneTree, check: Callable) -> void:
	var map := (load("res://scenes/maps/test_map.tscn") as PackedScene).instantiate() as LevelMap
	var result := LevelValidation.inspect(map)
	check.call(result.errors.is_empty(), "E02 validates the authored map off-tree: %s" % "; ".join(result.errors))
	check.call(result.routes.size() == 5, "E02 previews paths for the player and point, area, and perimeter spawns")
	for path: NodePath in result.routes:
		check.call(not result.routes[path].is_empty(), "E02 reaches HQ from %s" % path)
	var north := map.get_node("North") as SpawnRegion
	var rock := map.get_node("Objects/Rock0") as MapObstacle
	var hq := map.get_node("Objects/Hq") as BuildingSlot
	var farm := map.get_node("Objects/Farm") as BuildingSlot
	var player := map.get_node("PlayerSpawn") as Marker2D
	var rock_position := rock.position
	rock.position = hq.position
	check.call(_has_error(LevelValidation.inspect(map).errors, "Obstacle Objects/Rock0 overlaps slot Objects/Hq"), "E02 reports an obstacle intersecting a named slot")
	rock.position = rock_position
	var farm_id := farm.slot_id
	farm.slot_id = north.region_id
	check.call(_has_error(LevelValidation.inspect(map).errors, "Objects/Farm and North"), "E02 rejects duplicate IDs across slots and spawn regions")
	farm.slot_id = farm_id
	var farm_data := farm.building
	farm.building = hq.building
	check.call(_has_error(LevelValidation.inspect(map).errors, "Exactly one headquarters"), "E02 rejects a second HQ")
	farm.building = farm_data
	player.name = "MissingSpawn"
	check.call(_has_error(LevelValidation.inspect(map).errors, "Exactly one PlayerSpawn"), "E02 rejects a missing player start")
	player.name = "PlayerSpawn"
	var original_group := north.spawn_group
	north.spawn_group = &"unused_test_group"
	check.call(_has_error(LevelValidation.inspect(map).errors, "missing spawn group north"), "E02 reports a wave event whose spawn group is missing")
	north.spawn_group = original_group
	north.position.y = 5
	check.call(_has_error(LevelValidation.inspect(map).errors, "Spawn North lies outside world bounds"), "E02 validates the perimeter of a spawn region")
	north.position.y = 150
	var wall := MapObstacle.new()
	wall.name = "NavigationWall"
	wall.position = Vector2(1280, 500)
	wall.size = Vector2(2560, 100)
	map.add_child(wall)
	result = LevelValidation.inspect(map)
	check.call(result.routes[NodePath("North")].is_empty() and _has_error(result.errors, "Spawn North has no walkable path"), "E02 detects an isolated walkable spawn behind a wall")
	wall.free()
	var cell := Vector2i((farm.position / map.data.navigation_cell_size).floor())
	check.call(not LevelValidation.inspect(map, false).grid.is_point_solid(cell), "E02 leaves an empty authored slot walkable")
	farm.rotation = PI / 4
	farm.initial_state = BuildingSlot.InitialState.BUILT
	check.call(LevelValidation.inspect(map, false).grid.is_point_solid(cell), "E02 previews the obstacle at a rotated slot built at startup")
	tree.root.add_child(map)
	var navigation := WorldNavigation.new()
	map.add_child(navigation)
	navigation.configure(map)
	check.call(navigation.grid.is_point_solid(cell) == LevelValidation.inspect(map, false).grid.is_point_solid(cell), "E02 preview and runtime share the blocking grid")
	farm._sell()
	check.call(not navigation.grid.is_point_solid(cell) and not LevelValidation.inspect(map, false).grid.is_point_solid(cell), "E02 preview reflects removal of a built slot in a running map")
	map.free()


static func _has_error(errors: PackedStringArray, fragment: String) -> bool:
	for error: String in errors:
		if fragment in error:
			return true
	return false
