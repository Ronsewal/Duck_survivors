extends Node2D
## All positions use HUD coordinates, including the available field and blockers.

const GOLD := Color("ffd477")
const OUTLINE := Color("2b2015")
const BADGE_RADIUS := 33.0
const EDGE_INSET := 96.0
const ARROW := [Vector2(30, 0), Vector2(3, -21), Vector2(3, -9), Vector2(-16, -9),
	Vector2(-16, 9), Vector2(3, 9), Vector2(3, 21)]

var offscreen := false
var _badge_center := Vector2.ZERO
var _direction := Vector2.RIGHT
var _site := Rect2()
var _icon: Texture2D
var _show_direction := false


func point_to(target: BuildingSlot, player: PlayerController, field: Rect2, blockers: Array[Rect2], show_direction: bool) -> void:
	var inset := field.grow(-EDGE_INSET)
	if inset.size.x < 1.0 or inset.size.y < 1.0:
		hide()
		return
	var to_hud := get_global_transform_with_canvas().affine_inverse()
	var to_site := to_hud * target.get_global_transform_with_canvas()
	var footprint := target.building.footprint
	_site = to_site * Rect2(-footprint * 0.5, footprint)
	_show_direction = show_direction
	offscreen = not field.encloses(_site.grow(8.0))
	for blocker: Rect2 in blockers:
		if blocker.intersects(_site):
			offscreen = true
	if offscreen:
		var player_point := to_hud * player.get_global_transform_with_canvas().origin
		var target_point := to_site.origin
		var origin := player_point.clamp(inset.position, inset.end)
		var ray := origin.direction_to(target_point)
		if ray.is_zero_approx():
			ray = Vector2.UP
		_direction = player_point.direction_to(target_point)
		if _direction.is_zero_approx():
			_direction = ray
		_badge_center = _edge_point(origin, ray, inset)
		for blocker: Rect2 in blockers:
			_badge_center = _avoid_blocker(_badge_center, blocker.grow(EDGE_INSET), inset)
		_icon = ActorSprite.preview_texture(target.building.texture, target.building.sprite_frames, &"built")
	show()
	queue_redraw()


func _edge_point(origin: Vector2, ray: Vector2, inset: Rect2) -> Vector2:
	var edge_x := inset.end.x if ray.x > 0.0 else inset.position.x
	var edge_y := inset.end.y if ray.y > 0.0 else inset.position.y
	var dx := INF if is_zero_approx(ray.x) else (edge_x - origin.x) / ray.x
	var dy := INF if is_zero_approx(ray.y) else (edge_y - origin.y) / ray.y
	return origin + ray * minf(dx, dy)


func _avoid_blocker(point: Vector2, blocker: Rect2, inset: Rect2) -> Vector2:
	if not blocker.has_point(point):
		return point
	var best := point
	var distance := INF
	for candidate: Vector2 in [Vector2(point.x, blocker.position.y), Vector2(point.x, blocker.end.y),
			Vector2(blocker.position.x, point.y), Vector2(blocker.end.x, point.y)]:
		if candidate != candidate.clamp(inset.position, inset.end):
			continue
		var length := point.distance_squared_to(candidate)
		if length < distance:
			best = candidate
			distance = length
	return best


func _draw() -> void:
	if not offscreen:
		var border := _site.grow(8.0)
		draw_rect(border, Color(GOLD, 0.12))
		draw_rect(border, OUTLINE, false, 7.0, true)
		draw_rect(border, GOLD, false, 3.5, true)
		if _show_direction:
			_draw_arrow(Vector2(border.get_center().x, border.position.y - 32.0), Vector2.DOWN)
		return
	if not _show_direction:
		return
	_draw_arrow(_badge_center + _direction * 41.0, _direction)
	draw_circle(_badge_center + Vector2(0, 4), BADGE_RADIUS + 1.0, Color(OUTLINE, 0.65), true, -1.0, true)
	draw_circle(_badge_center, BADGE_RADIUS, Color("17291f"), true, -1.0, true)
	draw_circle(_badge_center, BADGE_RADIUS, GOLD, false, 3.0, true)
	if _icon != null:
		var icon_size := _icon.get_size()
		icon_size *= 60.0 / maxf(icon_size.x, icon_size.y)
		draw_texture_rect(_icon, Rect2(_badge_center - icon_size * 0.5, icon_size), false)


func _draw_arrow(center: Vector2, direction: Vector2) -> void:
	var vertices := PackedVector2Array()
	for point: Vector2 in ARROW:
		vertices.append(center + point.rotated(direction.angle()))
	draw_colored_polygon(vertices, GOLD)
	vertices.append(vertices[0])
	draw_polyline(vertices, OUTLINE, 4.0, true)
