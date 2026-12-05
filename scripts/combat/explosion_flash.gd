class_name ExplosionFlash
extends Node2D

var radius: float = 72.0
var remaining: float = 0.25


func _physics_process(delta: float) -> void:
	remaining -= delta
	queue_redraw()
	if remaining <= 0:
		queue_free()


func _draw() -> void:
	var progress: float = clampf(remaining / 0.25, 0, 1)
	draw_circle(Vector2.ZERO, radius * (1.0 - progress * 0.4), Color(1, 0.55, 0.2, progress * 0.15))
	draw_arc(Vector2.ZERO, radius * (1.0 - progress * 0.4), 0, TAU, 48, Color(1, 0.73, 0.35, progress), 3, true)
