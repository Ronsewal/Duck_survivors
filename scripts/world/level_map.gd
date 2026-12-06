@tool
class_name LevelMap
extends Node2D

@export var data: LevelData


func validate_layout() -> PackedStringArray:
	var errors := PackedStringArray()
	if data == null:
		errors.append("LevelData is required")
		return errors
	var referenced_data: Array[GameData] = [data]
	var player_spawns := find_children("PlayerSpawn*", "Marker2D", true, false)
	var player_spawn := get_node_or_null("PlayerSpawn") as Marker2D
	if player_spawns.size() != 1 or player_spawn == null:
		errors.append("Exactly one PlayerSpawn marker is required")
	var headquarters: Array[NodePath] = []
	var ids: Dictionary[StringName, NodePath] = {}
	var groups: Array[StringName] = []
	var occupied: Dictionary[NodePath, PackedVector2Array] = {}
	var zone_slots: Array[BuildingSlot] = []
	var slots := find_children("*", "BuildingSlot", true, false)
	var world_to_map := global_transform.affine_inverse()
	for slot: BuildingSlot in slots:
		slot.zone_conflict = false
	for slot: BuildingSlot in slots:
		var path := get_path_to(slot)
		for issue: String in slot.validate_configuration():
			errors.append("Slot %s (%s): %s" % [path, slot.slot_id, issue])
		_check_unique_id(slot.slot_id, path, ids, errors)
		if slot.building == null:
			continue
		referenced_data.append(slot.building)
		if slot.building.is_headquarters():
			headquarters.append(path)
		var size := slot.building.footprint
		if not size.is_finite() or size.x <= 0 or size.y <= 0:
			errors.append("Slot %s has an invalid footprint" % path)
			continue
		var separation: float = 2 * (data.building_interaction_distance + data.building_interaction_close_margin)
		for other: BuildingSlot in zone_slots:
			if slot.footprint_distance(other) <= separation:
				errors.append("Interaction zones overlap: %s and %s (including close margin)" % [get_path_to(other), path])
				slot.zone_conflict = true
				other.zone_conflict = true
		zone_slots.append(slot)
		var transform := world_to_map * slot.global_transform
		var footprint := NightPlacement.rectangle_polygon(transform, size)
		var rect: Rect2 = transform * Rect2(-size / 2, size)
		if not data.bounds.encloses(rect):
			errors.append("Slot %s lies outside world bounds" % path)
		for other: NodePath in occupied:
			if not Geometry2D.intersect_polygons(occupied[other], footprint).is_empty():
				errors.append("Slot %s overlaps slot %s" % [path, other])
		occupied[path] = footprint
	for obstacle: MapObstacle in find_children("*", "MapObstacle", true, false):
		var path := get_path_to(obstacle)
		var size := obstacle.size
		if not size.is_finite() or size.x <= 0 or size.y <= 0:
			errors.append("Obstacle %s must have finite positive dimensions" % path)
			continue
		var transform := world_to_map * obstacle.global_transform
		if not data.bounds.encloses(transform * Rect2(-size / 2, size)):
			errors.append("Obstacle %s lies outside world bounds" % path)
		var footprint := NightPlacement.rectangle_polygon(transform, size)
		for other: NodePath in occupied:
			if not Geometry2D.intersect_polygons(occupied[other], footprint).is_empty():
				errors.append("Obstacle %s overlaps slot %s" % [path, other])
	var building_ids: Array[StringName] = []
	for slot: BuildingSlot in zone_slots:
		building_ids.append(slot.building.id)
	for slot: BuildingSlot in zone_slots:
		if slot.building.upgrades == null:
			continue
		for node: UpgradeNodeData in slot.building.upgrades.nodes:
			if node == null:
				continue
			for required: StringName in node.required_buildings:
				if required not in building_ids:
					errors.append("Slot %s upgrade %s requires missing building %s" % [slot.slot_id, node.id, required])
	if headquarters.size() != 1:
		errors.append("Exactly one headquarters is required (found %s)" % str(headquarters))
	for region: SpawnRegion in find_children("*", "SpawnRegion", true, false):
		var path := get_path_to(region)
		for issue: String in region.validate():
			errors.append("Spawn %s (%s): %s" % [path, region.region_id, issue])
		_check_unique_id(region.region_id, path, ids, errors)
		groups.append(region.spawn_group)
		var transform := world_to_map * region.global_transform
		var in_bounds := data.bounds.has_point(transform.origin) if region.shape == SpawnRegion.Shape.POINT else data.bounds.encloses(transform * Rect2(-region.size / 2, region.size))
		if not in_bounds:
			errors.append("Spawn %s lies outside world bounds" % path)
	if data.wave_sequence != null:
		for wave: WaveData in data.wave_sequence.waves:
			if wave != null:
				for event: SpawnEvent in wave.events:
					if event != null and event.spawn_group not in groups:
						errors.append("Wave %s event %s: missing spawn group %s" % [wave.id, event.id, event.spawn_group])
	if player_spawn != null and not data.bounds.has_point(world_to_map * player_spawn.global_position):
		errors.append("PlayerSpawn lies outside world bounds")
	errors.append_array(DataCatalog.validate(referenced_data))
	return errors


static func _check_unique_id(id: StringName, path: NodePath, ids: Dictionary[StringName, NodePath], errors: PackedStringArray) -> void:
	if id.is_empty():
		return
	if ids.has(id):
		errors.append("Duplicate ID %s: %s and %s" % [id, ids[id], path])
	else:
		ids[id] = path


func _get_configuration_warnings() -> PackedStringArray:
	return validate_layout()
