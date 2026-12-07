@tool
class_name LevelMap
extends Node2D

@export var data: LevelData
@export var night_ground: TileSet
@onready var _ground: TileMapLayer = get_node_or_null("Ground")
@onready var _day_ground: TileSet = _ground.tile_set if _ground != null else null
@onready var _night_lights: Node2D = get_node_or_null("NightLights")


func _ready() -> void:
	if not Engine.is_editor_hint() and _ground != null:
		_ground.z_index = mini(_ground.z_index, BuildingSlot.EMPTY_PLOT_Z_INDEX - 1)


func set_night_presentation(night: bool) -> void:
	if _ground != null and night_ground != null:
		_ground.tile_set = night_ground if night else _day_ground
	if _night_lights != null:
		_night_lights.visible = night
	var perimeter := get_node_or_null("Perimeter") as BasePerimeter
	if perimeter != null:
		perimeter.set_night_presentation(night)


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
	var headquarters_slot: BuildingSlot
	var ids: Dictionary[StringName, NodePath] = {}
	var groups: Array[StringName] = []
	var occupied: Dictionary[NodePath, PackedVector2Array] = {}
	var zone_slots: Array[BuildingSlot] = []
	var slots := find_children("*", "BuildingSlot", true, false)
	var world_to_map := global_transform.affine_inverse()
	if data.player_bounds.has_area() and data.player != null:
		var walkable := data.player_bounds.grow(-data.player.collision_radius)
		if player_spawn != null and not walkable.has_point(world_to_map * player_spawn.global_position):
			errors.append("PlayerSpawn must leave enough room inside the player bounds")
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
			headquarters_slot = slot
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
		elif data.player_bounds.has_area() and data.player != null and not data.player_bounds.grow(-2.0 * data.player.collision_radius).encloses(rect):
			errors.append("Slot %s must leave room for the player inside the perimeter" % path)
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
	else:
		var upgrades := headquarters_slot.building.upgrades
		var needs_headquarters := headquarters_slot.initial_state == BuildingSlot.InitialState.EMPTY
		if needs_headquarters and data.economy != null:
			var starting_coins := data.starting_coins if data.starting_coins >= 0 else data.economy.starting_coins
			if headquarters_slot.building.construction_cost > starting_coins:
				errors.append("The starting balance must cover HQ construction")
		for slot: BuildingSlot in slots:
			if needs_headquarters and slot != headquarters_slot and slot.initial_state != BuildingSlot.InitialState.EMPTY:
				errors.append("Slot %s starts owned before HQ construction" % slot.slot_id)
			if slot.required_hq_upgrade.is_empty():
				continue
			if slot == headquarters_slot or upgrades == null or upgrades.get_node_data(slot.required_hq_upgrade) == null:
				errors.append("Slot %s has invalid HQ upgrade requirement %s" % [slot.slot_id, slot.required_hq_upgrade])
			elif slot.initial_state != BuildingSlot.InitialState.EMPTY and slot.required_hq_upgrade not in headquarters_slot.initial_upgrades:
				errors.append("Slot %s starts owned before its HQ upgrade" % slot.slot_id)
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
