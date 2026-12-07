extends Control
## Project spawn locations into HUD coordinates, including on designer-authored maps.
## Multiple groups can warn on different edges at the same time.

var _sources: Dictionary[StringName, Vector2] = {}
var _remaining: Dictionary[StringName, float] = {}


func warn(source: StringName, world_point: Vector2, seconds: float = 4.0) -> void:
	_sources[source] = world_point
	_remaining[source] = seconds
	queue_redraw()


func clear() -> void:
	_sources.clear()
	_remaining.clear()
	queue_redraw()


func _process(delta: float) -> void:
	if _sources.is_empty() or get_tree().paused:
		return
	for source: StringName in _remaining.keys():
		_remaining[source] -= delta
		if _remaining[source] <= 0:
			_remaining.erase(source)
			_sources.erase(source)
	queue_redraw()


func _draw() -> void:
	var center := size / 2.0
	var half_area := center - Vector2(24, 24)
	if half_area.x <= 0 or half_area.y <= 0:
		return
	var to_hud := get_global_transform_with_canvas().affine_inverse() * get_viewport().get_canvas_transform()
	for point: Vector2 in _sources.values():
		var offset := to_hud * point - center
		if offset.is_zero_approx():
			continue
		var ratios := (offset / half_area).abs()
		var tip := center + offset / maxf(ratios.x, ratios.y)
		var forward := Vector2(signf(offset.x), 0) if ratios.x > ratios.y else Vector2(0, signf(offset.y))
		var base := tip - 24.0 * forward
		var wing := 18.0 * forward.orthogonal()
		var vertices := PackedVector2Array([base - wing, tip, base + wing])
		draw_colored_polygon(vertices, Color("fa6351"))
		draw_polyline(PackedVector2Array([base - wing, tip, base + wing, base - wing]), Color("56251f"), 3.0, true)
