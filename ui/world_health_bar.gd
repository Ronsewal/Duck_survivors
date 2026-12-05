class_name WorldHealthBar
extends Node2D

var health: HealthComponent
var width: float = 52.0
var fill_color: Color = Color("b9da8e")


func _ready() -> void:
	health.health_changed.connect(_changed)
	queue_redraw()


func _changed(_current: float, _maximum: float) -> void:
	queue_redraw()


func _draw() -> void:
	if health == null or health.state == null:
		return
	draw_rect(Rect2(-width / 2 - 2, -2, width + 4, 9), Color("1b3029"))
	draw_rect(Rect2(-width / 2, 0, width * health.state.health / health.state.max_health, 5), fill_color)
