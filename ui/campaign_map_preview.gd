extends Control

const ART_SIZE := Vector2(640, 450)
const SURFACE := [
	Vector2(7, 0), Vector2(92, 0), Vector2(100, 9), Vector2(100, 90),
	Vector2(95, 100), Vector2(5, 100), Vector2(0, 90), Vector2(0, 9),
]
const TERRAIN_COLORS := [
	[Color("5d7b54"), Color("a7b678")], [Color("4e795a"), Color("91ac80")],
	[Color("788564"), Color("c1bb7b")], [Color("436950"), Color("819b6c")],
	[Color("4c6672"), Color("8b9ea3")],
]
const APPROACHES := [["north"], ["north", "west"], ["west", "south"],
	["north", "west", "east"], ["north", "west", "east"]]
const ROADS := {
	"north": [Vector2(46, -3), Vector2(46, 22), Vector2(53, 39), Vector2(53, 62)],
	"west": [Vector2(-3, 60), Vector2(25, 57), Vector2(40, 64), Vector2(53, 62)],
	"east": [Vector2(103, 59), Vector2(79, 60), Vector2(66, 55), Vector2(53, 62)],
	"south": [Vector2(36, 104), Vector2(36, 82), Vector2(47, 71), Vector2(53, 62)],
}
const ROAD_STYLES := [[17.0, Color("6d6948")], [14.0, Color("c5aa72")],
	[2.5, Color("e4ca915c")]]
const ROCK := preload("res://assets/environment/rock_large.png")
const STONES := preload("res://assets/environment/rock_small.png")
const GRASS := preload("res://assets/environment/grass_tuft.png")
const PROPS := [
	[ROCK, Vector2(11, 17), 70.0],
	[ROCK, Vector2(79, 20), 80.0],
	[GRASS, Vector2(34, 22), 25.0],
	[STONES, Vector2(22, 26), 36.0],
	[GRASS, Vector2(65, 29), 27.0],
	[GRASS, Vector2(14, 39), 30.0],
	[preload("res://assets/buildings/barricade.png"), Vector2(61, 40), 52.0],
	[preload("res://assets/environment/lantern.png"), Vector2(40, 53), 36.0],
	[preload("res://assets/buildings/hq.png"), Vector2(53, 62), 126.0],
	[preload("res://assets/buildings/kasarm.png"), Vector2(31, 75), 76.0, 3],
	[preload("res://assets/buildings/farm.png"), Vector2(70, 77), 82.0],
	[STONES, Vector2(16, 79), 39.0],
	[preload("res://assets/buildings/armory.png"), Vector2(52, 86), 66.0],
	[ROCK, Vector2(84, 88), 65.0],
	[GRASS, Vector2(28, 90), 27.0],
	[GRASS, Vector2(64, 94), 24.0],
]

@export var map_index: int = 0:
	set(value):
		map_index = clampi(value, 0, TERRAIN_COLORS.size() - 1)
		queue_redraw()


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	resized.connect(queue_redraw)


func _draw() -> void:
	var art_scale := minf(size.x / ART_SIZE.x, size.y / ART_SIZE.y)
	if art_scale <= 0.0:
		return
	draw_set_transform((size - ART_SIZE * art_scale) * 0.5, 0.0, Vector2.ONE * art_scale)
	_draw_ellipse(Vector2(322, 407), Vector2(268, 24), Color("13221970"))
	var surface := _project_points(SURFACE)
	var bottom := _project_points(SURFACE, 41.0)
	draw_colored_polygon(bottom, Color("313832"))
	_draw_outline(bottom, Color("263027"), 5.0)
	for edge in range(2, SURFACE.size() - 1):
		var near_corner := surface[edge]
		var far_corner := surface[edge + 1]
		var face := PackedVector2Array([
			near_corner, far_corner, far_corner + Vector2(0, 39), near_corner + Vector2(0, 39),
		])
		var face_color := Color("697050") if edge > 4 else Color("8b7a53")
		_draw_gradient(face, face_color, Color("4b4638"), 230.0, 401.0)
		_draw_outline(face, Color("263027"), 5.0)
	var terrain: Array = TERRAIN_COLORS[map_index]
	_draw_gradient(surface, terrain[0], terrain[1], 92.0, 370.0)
	_draw_outline(surface, Color("3b523b"), 5.0)
	_draw_outline(surface, Color("dbdabb70"), 4.0)
	_draw_grass_pattern()
	_draw_roads(surface)
	for prop in PROPS:
		if prop.size() == 3 or map_index >= prop[3]:
			_draw_prop(prop[0], prop[1], prop[2])


func _project(position_on_map: Vector2, depth: float = 0.0) -> Vector2:
	var y := position_on_map.y
	return Vector2(320 + (position_on_map.x - 50) * (4.2 + y * 0.014) + (50 - y) * 0.34,
		93 + y * 2.72 + depth)


func _project_points(points: Array, depth: float = 0.0) -> PackedVector2Array:
	var projected := PackedVector2Array()
	for point in points:
		projected.append(_project(point, depth))
	return projected


func _draw_outline(points: PackedVector2Array, color: Color, width: float) -> void:
	var closed := points.duplicate()
	closed.append(closed[0])
	draw_polyline(closed, color, width, true)


func _draw_gradient(points: PackedVector2Array, top: Color, bottom: Color,
		start_y: float, end_y: float) -> void:
	var colors := PackedColorArray()
	for point in points:
		colors.append(top.lerp(bottom, clampf(inverse_lerp(start_y, end_y, point.y), 0.0, 1.0)))
	draw_polygon(points, colors)


func _draw_grass_pattern() -> void:
	for y in range(10, 96, 7):
		for x in range(5, 96, 5):
			var offset := (x * 37 + y * 13) % 9
			if offset < 3:
				continue
			var point := _project(Vector2(x + offset / 3.0, y + offset / 2.0))
			var color := Color("34573738") if offset % 2 else Color("eee8a547")
			draw_rect(Rect2(point, Vector2(offset % 4 + 2, 2)), color)


func _draw_roads(surface: PackedVector2Array) -> void:
	for style in ROAD_STYLES:
		for direction in APPROACHES[map_index]:
			var centerline := _project_points(ROADS[direction])
			var outlines := Geometry2D.offset_polyline(centerline, style[0],
				Geometry2D.JOIN_ROUND, Geometry2D.END_ROUND)
			for outline in outlines:
				for portion in Geometry2D.intersect_polygons(outline, surface):
					draw_colored_polygon(portion, style[1])


func _draw_ellipse(center: Vector2, radii: Vector2, color: Color) -> void:
	var points := PackedVector2Array()
	const SIDES := 32
	for side in range(SIDES):
		points.append(center + Vector2.from_angle(side * TAU / SIDES) * radii)
	draw_colored_polygon(points, color)


func _draw_prop(texture: Texture2D, map_position: Vector2, width: float) -> void:
	var point := _project(map_position)
	var height := width * texture.get_height() / texture.get_width()
	_draw_ellipse(point - Vector2(0, 3), width * Vector2(0.39, 0.12), Color("253d2e55"))
	var top_left := point + Vector2(-width / 2.0, -height + width * 0.08)
	draw_texture_rect(texture, Rect2(top_left, Vector2(width, height)), false)
