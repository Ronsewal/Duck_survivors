@tool
extends RefCounted

var blocked_rows: Array[Rect2] = []
var routes: Dictionary = {}
var sectors: Array[Dictionary] = []


func rebuild(map: LevelMap, result: RefCounted) -> void:
	routes = result.routes
	blocked_rows.clear()
	sectors.clear()
	var grid: AStarGrid2D = result.grid
	if grid != null:
		for y in range(grid.region.position.y, grid.region.end.y):
			var start := -1
			for x in range(grid.region.position.x, grid.region.end.x + 1):
				var blocked := x < grid.region.end.x and grid.is_point_solid(Vector2i(x, y))
				if blocked and start == -1:
					start = x
				elif not blocked and start >= 0:
					var origin := grid.get_point_position(Vector2i(start, y)) - grid.cell_size / 2
					blocked_rows.append(Rect2(origin, Vector2(grid.cell_size.x * (x - start), grid.cell_size.y)))
					start = -1
	for slot: BuildingSlot in map.find_children("*", "BuildingSlot", true, false):
		if slot.building == null:
			continue
		var config := slot.building
		if not slot.initial_upgrades.is_empty() and slot.validate_configuration().is_empty():
			config = slot.upgrade_configuration(slot.initial_upgrades)
		for defense in config.defenses:
			if defense == null or defense.ability == null or defense.ability_level < 1 or defense.ability_level > defense.ability.levels.size():
				continue
			var values := defense.ability.levels[defense.ability_level - 1]
			if values == null:
				continue
			var radius := values.attack_range
			if defense.maximum_range > 0:
				radius = minf(radius, defense.maximum_range)
			_add_sector(slot, radius, defense.facing_degrees, defense.sector_degrees, Color.SKY_BLUE)
			_add_sector(slot, defense.minimum_range, defense.facing_degrees, defense.sector_degrees, Color.SKY_BLUE)
		for perk in config.perks:
			if perk != null:
				_add_sector(slot, perk.local_radius, 0, 360, Color.PLUM)
		for assignment in config.perk_assignments:
			if assignment != null and assignment.perk != null:
				_add_sector(slot, assignment.perk.local_radius, 0, 360, Color.PLUM)


func _add_sector(slot: BuildingSlot, radius: float, facing: float, span: float, color: Color) -> void:
	if is_finite(radius) and radius > 0:
		sectors.append({"slot": slot, "radius": radius, "start": deg_to_rad(facing - span / 2), "end": deg_to_rad(facing + span / 2), "color": color})


func draw(canvas: Control, map: LevelMap) -> void:
	var matrix := map.get_global_transform_with_canvas()
	canvas.draw_set_transform_matrix(matrix)
	for rect in blocked_rows:
		canvas.draw_rect(rect, Color(0.95, 0.25, 0.18, 0.16))
	for path: PackedVector2Array in routes.values():
		if path.size() > 1:
			canvas.draw_polyline(path, Color.AQUAMARINE, 3)
	canvas.draw_rect(map.data.bounds, Color.LIGHT_GREEN, false, 5)
	canvas.draw_rect(map.data.effective_camera_bounds().grow(-2), Color.GOLD, false, 2)
	for region: SpawnRegion in map.find_children("*", "SpawnRegion", true, false):
		canvas.draw_string(ThemeDB.fallback_font, map.to_local(region.global_position) + Vector2(8, -8), "%s · %s" % [region.region_id, region.spawn_group], HORIZONTAL_ALIGNMENT_LEFT, -1, 20)
	for sector in sectors:
		if not is_instance_valid(sector.slot):
			continue
		canvas.draw_set_transform_matrix(sector.slot.get_global_transform_with_canvas())
		canvas.draw_arc(Vector2.ZERO, sector.radius, sector.start, sector.end, 72, sector.color, 2)
		if sector.end - sector.start < TAU - 0.001:
			for angle: float in [sector.start, sector.end]:
				canvas.draw_line(Vector2.ZERO, Vector2.from_angle(angle) * float(sector.radius), sector.color, 2)
	canvas.draw_set_transform_matrix(Transform2D.IDENTITY)
