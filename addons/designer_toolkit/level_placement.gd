@tool
extends RefCounted

enum Tool { SLOT, HEADQUARTERS, PLAYER, POINT, AREA, PERIMETER, OBSTACLE, DECORATION, GROUND }
const LABELS := ["Building Slot", "HQ", "Player Spawn", "Spawn Point", "Spawn Area", "Spawn Perimeter", "Obstacle", "Decoration", "Ground layer"]


static func place(map: LevelMap, history: EditorUndoRedoManager, tool: Tool, point: Vector2, rotation_degrees: float, building: BuildingData, group: StringName) -> Node2D:
	var parent: Node2D = map
	var node: Node2D
	var existing: Node2D
	match tool:
		Tool.PLAYER:
			existing = map.get_node_or_null("PlayerSpawn")
			if existing == null:
				node = Marker2D.new()
				node.name = "PlayerSpawn"
		Tool.HEADQUARTERS, Tool.SLOT:
			parent = map.get_node_or_null("Objects") as Node2D
			if parent == null or building == null:
				return null
			if tool == Tool.HEADQUARTERS:
				for slot: BuildingSlot in map.find_children("*", "BuildingSlot", true, false):
					if slot.building != null and slot.building.is_headquarters():
						existing = slot
						break
			if existing == null:
				var slot := BuildingSlot.new()
				slot.name = "HQ" if tool == Tool.HEADQUARTERS else "BuildingSlot"
				slot.slot_id = _next_id(map, "slot_%s" % building.id)
				slot.building = building
				if tool == Tool.HEADQUARTERS:
					slot.initial_state = BuildingSlot.InitialState.BUILT
				node = slot
		Tool.POINT, Tool.AREA, Tool.PERIMETER:
			var region := SpawnRegion.new()
			region.name = "EnemySpawn"
			region.region_id = _next_id(map, "spawn")
			region.spawn_group = group
			region.shape = [SpawnRegion.Shape.POINT, SpawnRegion.Shape.AREA, SpawnRegion.Shape.PERIMETER][tool - Tool.POINT]
			node = region
		Tool.OBSTACLE:
			parent = map.get_node_or_null("Objects") as Node2D
			var rock := MapObstacle.new()
			rock.name = "Obstacle"
			rock.collision_mask = 0
			var collider := CollisionShape2D.new()
			collider.name = "Collision"
			var shape := RectangleShape2D.new()
			shape.size = rock.size
			collider.shape = shape
			rock.add_child(collider)
			node = rock
		Tool.DECORATION:
			parent = map.get_node_or_null("Objects") as Node2D
			node = Sprite2D.new()
			node.name = "Decoration"
		Tool.GROUND:
			var ground := TileMapLayer.new()
			ground.name = "Ground"
			ground.tile_set = preload("res://data/levels/test_ground.tres")
			ground.z_index = -1
			node = ground
	if existing != null:
		history.create_action("Move %s" % LABELS[tool], UndoRedo.MERGE_DISABLE, map)
		history.add_do_property(existing, "global_position", map.to_global(point))
		history.add_undo_property(existing, "global_position", existing.global_position)
		history.add_do_property(existing, "rotation_degrees", rotation_degrees)
		history.add_undo_property(existing, "rotation_degrees", existing.rotation_degrees)
		history.commit_action()
		return existing
	if parent == null or node == null:
		if node != null:
			node.free()
		return null
	node.position = parent.to_local(map.to_global(point))
	node.rotation_degrees = rotation_degrees
	history.create_action("Place %s" % LABELS[tool], UndoRedo.MERGE_DISABLE, map)
	history.add_do_method(parent, "add_child", node, true)
	history.add_do_property(node, "owner", map)
	for child in node.get_children():
		history.add_do_property(child, "owner", map)
	history.add_do_reference(node)
	history.force_fixed_history()
	history.add_undo_method(EditorInterface.get_selection(), "clear")
	history.force_fixed_history()
	history.add_undo_method(EditorInterface, "edit_node", map)
	history.add_undo_method(parent, "remove_child", node)
	history.commit_action()
	return node


static func _next_id(map: LevelMap, base: String) -> StringName:
	var used := {}
	for node in map.find_children("*", "Node2D", true, false):
		if node is SpawnRegion:
			used[node.region_id] = true
		elif node is BuildingSlot:
			used[node.slot_id] = true
	var id := base
	var index := 2
	while used.has(StringName(id)):
		id = "%s_%d" % [base, index]
		index += 1
	return StringName(id)
