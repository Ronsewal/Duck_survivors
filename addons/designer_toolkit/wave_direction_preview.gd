@tool
extends Control

var map: LevelMap
var wave: WaveData
var group: StringName


func display(level_map: LevelMap, current: WaveData, active_group: StringName) -> void:
	map = level_map
	wave = current
	group = active_group
	visible = is_instance_valid(map) and map.data != null and wave != null
	custom_minimum_size.y = 128
	queue_redraw()


func _draw() -> void:
	if not is_instance_valid(map) or map.data == null or wave == null or not map.data.bounds.has_area():
		return
	var bounds := map.data.bounds
	var available := size - Vector2(16, 10)
	var factor := minf(available.x / bounds.size.x, available.y / bounds.size.y)
	var rendered := bounds.size * factor
	var offset := (size - rendered) / 2 - bounds.position * factor
	var projection := Transform2D(Vector2.RIGHT * factor, Vector2.DOWN * factor, offset) * map.global_transform.affine_inverse()
	draw_rect(Rect2(offset + bounds.position * factor, rendered), Color(0.31, 0.39, 0.43, 0.9), false, 1.0)
	var headquarters := Vector2.INF
	for slot: BuildingSlot in map.find_children("*", "BuildingSlot", true, false):
		if slot.building != null and slot.building.is_headquarters():
			headquarters = projection * slot.global_position
			break
	var groups: Dictionary[StringName, bool] = {}
	for event: SpawnEvent in wave.events:
		if event != null:
			groups[event.spawn_group] = true
	for region: SpawnRegion in map.find_children("*", "SpawnRegion", true, false):
		if not groups.has(region.spawn_group):
			continue
		var color := Color.from_hsv(float(abs(hash(region.spawn_group)) % 100) / 100.0, 0.55, 0.87)
		if not group.is_empty() and region.spawn_group != group:
			color.a = 0.4
		var origin := projection * region.global_position
		if region.shape == SpawnRegion.Shape.POINT:
			draw_circle(origin, 3, color)
		else:
			var footprint := NightPlacement.rectangle_polygon(projection * region.global_transform, region.size)
			footprint.append(footprint[0])
			draw_polyline(footprint, color, 1.5, true)
		if headquarters.is_finite() and origin.distance_squared_to(headquarters) > 64:
			var direction := origin.direction_to(headquarters)
			var arrow := origin.lerp(headquarters, 0.55)
			draw_line(origin, headquarters, color, 1.0, true)
			draw_line(arrow, arrow - direction.rotated(0.5) * 5, color, 1.5, true)
			draw_line(arrow, arrow - direction.rotated(-0.5) * 5, color, 1.5, true)
	if headquarters.is_finite():
		draw_circle(headquarters, 4, Color("f3c97f"))
