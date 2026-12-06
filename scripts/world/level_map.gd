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
	if player_spawns.size() != 1 or get_node_or_null("PlayerSpawn") == null:
		errors.append("Exactly one PlayerSpawn marker is required")
	var headquarters_count: int = 0
	var ids: Array[StringName] = []
	var groups: Array[StringName] = []
	var occupied: Array[Rect2] = []
	var zone_slots: Array[BuildingSlot] = []
	for slot: BuildingSlot in find_children("*", "BuildingSlot", true, false):
		slot.zone_conflict = false
	for slot: BuildingSlot in find_children("*", "BuildingSlot", true, false):
		for issue: String in slot.validate_configuration():
			errors.append("Slot %s: %s" % [slot.slot_id, issue])
		if slot.slot_id.is_empty() or slot.slot_id in ids:
			errors.append("Missing or duplicate slot ID: %s" % slot.slot_id)
		ids.append(slot.slot_id)
		if slot.building == null:
			errors.append("Slot %s has no building type" % slot.slot_id)
			continue
		referenced_data.append(slot.building)
		var separation: float = 2 * (data.building_interaction_distance + data.building_interaction_close_margin)
		for other: BuildingSlot in zone_slots:
			if slot.footprint_distance(other) <= separation:
				errors.append("Interaction zones overlap: %s and %s (including close margin)" % [other.slot_id, slot.slot_id])
				slot.zone_conflict = true
				other.zone_conflict = true
		zone_slots.append(slot)
		if slot.building.is_headquarters():
			headquarters_count += 1
			if slot.initial_state != BuildingSlot.InitialState.BUILT:
				errors.append("HQ must start built")
		var rect: Rect2 = global_transform.affine_inverse() * slot.global_transform * Rect2(-slot.building.footprint / 2, slot.building.footprint)
		if not data.bounds.encloses(rect):
			errors.append("Slot %s lies outside world bounds" % slot.slot_id)
		for other: Rect2 in occupied:
			if other.intersects(rect):
				errors.append("Slot %s overlaps another slot" % slot.slot_id)
		occupied.append(rect)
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
	if headquarters_count != 1:
		errors.append("Exactly one headquarters is required")
	for region: SpawnRegion in find_children("*", "SpawnRegion", true, false):
		for issue: String in region.validate():
			errors.append("Spawn %s: %s" % [region.region_id, issue])
		if region.region_id.is_empty() or region.region_id in ids or region.spawn_group.is_empty():
			errors.append("Invalid spawn region ID or group")
		ids.append(region.region_id)
		groups.append(region.spawn_group)
		if not data.bounds.has_point(region.position):
			errors.append("Spawn region lies outside world bounds")
	if data.wave_sequence != null:
		for wave: WaveData in data.wave_sequence.waves:
			if wave != null:
				for event: SpawnEvent in wave.events:
					if event != null and event.spawn_group not in groups:
						errors.append("Missing spawn group: %s" % event.spawn_group)
	if get_node_or_null("PlayerSpawn") != null and not data.bounds.has_point($PlayerSpawn.position):
		errors.append("Player spawn lies outside world bounds")
	errors.append_array(DataCatalog.validate(referenced_data))
	return errors


func _get_configuration_warnings() -> PackedStringArray:
	return validate_layout()


func _process(_delta: float) -> void:
	if Engine.is_editor_hint():
		validate_layout()
