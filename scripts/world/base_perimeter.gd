@tool
class_name BasePerimeter
extends StaticBody2D

const SANDBAGS := preload("res://assets/environment/perimeter_sandbags.png")
const SANDBAGS_REGION := Rect2(92, 163, 1988, 400)
const DAY_LANTERN := preload("res://assets/environment/lantern.png")
const NIGHT_LANTERN := preload("res://assets/environment/night/lantern.png")
const LANTERN_REGION := Rect2(10, 56, 108, 184)
const LANTERN_GLOW := preload("res://assets/lighting/amber_glow.png")
const WALL_DEPTH := 24.0
const BAG_SECTION_LENGTH := 100.0

## Each pair is the center along that side in map coordinates and the width of the opening.
@export var north_gate: Vector2
@export var south_gate: Vector2
@export var west_gate: Vector2
@export var east_gate: Vector2

var _night := false
var _glow: Node2D


func _ready() -> void:
	if Engine.is_editor_hint():
		return
	var bounds := _bounds()
	for wall: Rect2 in walls(bounds):
		var rectangle := RectangleShape2D.new()
		rectangle.size = wall.size
		var collider := CollisionShape2D.new()
		collider.position = wall.get_center()
		collider.shape = rectangle
		add_child(collider)
	_glow = Node2D.new()
	_glow.name = "GateLights"
	_glow.hide()
	var additive := CanvasItemMaterial.new()
	additive.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_glow.material = additive
	_glow.z_index = 1
	_glow.draw.connect(_draw_glow)
	add_child(_glow)


func set_night_presentation(night: bool) -> void:
	_night = night
	if _glow != null:
		_glow.visible = night
	queue_redraw()


func _bounds() -> Rect2:
	var map := get_parent() as LevelMap
	return map.data.player_bounds if map != null and map.data != null else Rect2()


func _edges(bounds: Rect2) -> Array[Rect2]:
	var wide := Vector2(bounds.size.x + 2.0 * WALL_DEPTH, WALL_DEPTH)
	var tall := Vector2(WALL_DEPTH, bounds.size.y)
	return [
		Rect2(bounds.position - Vector2.ONE * WALL_DEPTH, wide),
		Rect2(Vector2(bounds.position.x - WALL_DEPTH, bounds.end.y), wide),
		Rect2(bounds.position - Vector2(WALL_DEPTH, 0), tall),
		Rect2(Vector2(bounds.end.x, bounds.position.y), tall),
	]


func _openings(edges: Array[Rect2]) -> Array[Rect2]:
	var settings: Array[Vector2] = [north_gate, south_gate, west_gate, east_gate]
	var openings: Array[Rect2] = []
	for index: int in settings.size():
		var gate := settings[index]
		var edge := edges[index]
		if gate.y <= 0.0:
			openings.append(Rect2())
		elif index < 2:
			openings.append(edge.intersection(Rect2(Vector2(gate.x - gate.y / 2.0, edge.position.y), Vector2(gate.y, WALL_DEPTH))))
		else:
			openings.append(edge.intersection(Rect2(Vector2(edge.position.x, gate.x - gate.y / 2.0), Vector2(WALL_DEPTH, gate.y))))
	return openings


func gates(bounds: Rect2) -> Array[Rect2]:
	if not bounds.has_area():
		return []
	return _openings(_edges(bounds)).filter(func(rect: Rect2) -> bool: return rect.has_area())


func walls(bounds: Rect2) -> Array[Rect2]:
	var walls: Array[Rect2] = []
	if not bounds.has_area():
		return walls
	var edges := _edges(bounds)
	var openings := _openings(edges)
	for index: int in edges.size():
		var edge := edges[index]
		var gate := openings[index]
		if not gate.has_area():
			walls.append(edge)
			continue
		var first := edge
		var last := edge
		if index < 2:
			first.end = Vector2(gate.position.x, edge.end.y)
			last = Rect2(Vector2(gate.end.x, edge.position.y), Vector2(edge.end.x - gate.end.x, WALL_DEPTH))
		else:
			first.end = Vector2(edge.end.x, gate.position.y)
			last = Rect2(Vector2(edge.position.x, gate.end.y), Vector2(WALL_DEPTH, edge.end.y - gate.end.y))
		if first.has_area():
			walls.append(first)
		if last.has_area():
			walls.append(last)
	return walls


func _draw() -> void:
	var bounds := _bounds()
	var entrances := gates(bounds)
	for gate: Rect2 in entrances:
		_draw_gate_markings(gate)
	for wall: Rect2 in walls(bounds):
		_draw_wall(wall)
	var lantern := NIGHT_LANTERN if _night else DAY_LANTERN
	for gate: Rect2 in entrances:
		for post: Vector3 in _lantern_posts(gate, bounds):
			draw_set_transform(Vector2(post.x, post.y), 0.0, Vector2(post.z, 1.0))
			draw_texture_rect_region(lantern, Rect2(-7, -58, 34, 58), LANTERN_REGION)
	draw_set_transform(Vector2.ZERO)


func _draw_wall(wall: Rect2) -> void:
	var vertical := wall.size.y > wall.size.x
	var length := wall.size.y if vertical else wall.size.x
	var count := maxi(1, roundi(length / BAG_SECTION_LENGTH))
	var step := length / count
	var axis := Vector2.DOWN if vertical else Vector2.RIGHT
	var angle := PI / 2.0 if vertical else 0.0
	for index: int in count:
		var offset := (index + 0.5) * step - length / 2.0
		var facing := -1.0 if index % 2 else 1.0
		var center := wall.get_center() + axis * offset
		var width := step + (4.0 if count > 1 else 0.0)
		var sprite_rect := Rect2(-width / 2.0, -WALL_DEPTH / 2.0 - 2.0, width, WALL_DEPTH + 4.0)
		draw_set_transform(center + Vector2(2, 4), angle, Vector2(facing, 1))
		draw_texture_rect_region(SANDBAGS, sprite_rect, SANDBAGS_REGION, Color(0.10, 0.09, 0.06, 0.28))
		draw_set_transform(center, angle, Vector2(facing, 1))
		draw_texture_rect_region(SANDBAGS, sprite_rect, SANDBAGS_REGION)
	draw_set_transform(Vector2.ZERO)


func _draw_gate_markings(gate: Rect2) -> void:
	var vertical := gate.size.y > gate.size.x
	var width := gate.size.y if vertical else gate.size.x
	draw_set_transform(gate.get_center(), PI / 2.0 if vertical else 0.0)
	var left := -width / 2.0 + 7.0
	var right := -left
	draw_rect(Rect2(left, -10.0, right - left, 20.0), Color("4f4739"))
	for index: int in floori((right - left - 8.0) / 21.0):
		var x := left + 5.0 + 21.0 * index
		draw_colored_polygon(PackedVector2Array([
			Vector2(x + 8.0, -8.0), Vector2(x + 17.0, -8.0),
			Vector2(x + 9.0, 8.0), Vector2(x, 8.0),
		]), Color("d5aa5f"))
	draw_set_transform(Vector2.ZERO)


func _lantern_posts(gate: Rect2, bounds: Rect2) -> Array[Vector3]:
	var center := gate.get_center()
	if gate.size.y > gate.size.x:
		var facing := 1.0 if center.x < bounds.get_center().x else -1.0
		return [Vector3(center.x, gate.position.y - 13.0, facing), Vector3(center.x, gate.end.y + 13.0, facing)]
	return [Vector3(gate.position.x - 13.0, center.y, 1.0), Vector3(gate.end.x + 13.0, center.y, -1.0)]


func _draw_glow() -> void:
	var bounds := _bounds()
	for gate: Rect2 in gates(bounds):
		for post: Vector3 in _lantern_posts(gate, bounds):
			var flame := Vector2(post.x + 19.0 * post.z, post.y - 30.0)
			_glow.draw_texture_rect(LANTERN_GLOW, Rect2(flame - Vector2(72, 72), Vector2(144, 144)), false, Color(1, 1, 1, 0.66))
