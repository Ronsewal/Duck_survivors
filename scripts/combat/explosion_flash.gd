class_name ExplosionFlash
extends Node2D

var radius: float = 72.0
var remaining: float = 0.25


func _ready() -> void:
	add_to_group(LocaleSettings.OPTIONAL_EFFECTS_GROUP)
	ArtFeedback.sparks(self, Vector2.ZERO, 0, 180, Color("ffbb68"))


func _physics_process(delta: float) -> void:
	remaining -= delta
	queue_redraw()
	if remaining <= 0:
		queue_free()


func _draw() -> void:
	var progress: float = clampf(remaining / 0.25, 0, 1)
	var reach := radius * (1.0 - progress * 0.4)
	var size := Vector2.ONE * 2.0 * reach
	draw_texture_rect(preload("res://assets/effects/explosion.png"), Rect2(-size / 2, size), false, Color(1, 1, 1, progress))
