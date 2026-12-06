@tool
extends Control

var values: Array[Vector3] = []
var title := ""
var units := ""
var selected := -1


func show_values(caption: String, unit: String, series: Array[Vector3], selected_index: int = -1) -> void:
	title = caption
	units = unit
	values = series
	selected = selected_index
	custom_minimum_size.y = 96
	queue_redraw()


func _draw() -> void:
	var font := get_theme_default_font()
	draw_string(font, Vector2(5, 15), title, HORIZONTAL_ALIGNMENT_LEFT, size.x - 10, 12)
	if values.is_empty():
		return
	var maximum := 0.0
	for value: Vector3 in values:
		maximum = maxf(maximum, value.z)
	var caption := "%.1f %s" % [maximum, units]
	draw_string(font, Vector2(5, 33), caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 10)
	if maximum <= 0:
		return
	var plot := Rect2(Vector2(5, 36), size - Vector2(10, 43))
	var step := plot.size.x / values.size()
	for index: int in values.size():
		var value := values[index] / maximum * plot.size.y
		var x := plot.position.x + step * index + 1
		var width := maxf(1.0, step - 2)
		var color := Color("f3c97f") if index == selected else Color("69afd1")
		draw_rect(Rect2(x, plot.end.y - value.z, width, value.z), Color(color, 0.25))
		draw_rect(Rect2(x, plot.end.y - value.y, width, value.y), Color(color, 0.7))
		if value.x > 0:
			draw_line(Vector2(x, plot.end.y - value.x), Vector2(x + width, plot.end.y - value.x), color)
