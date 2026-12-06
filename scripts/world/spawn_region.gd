@tool
class_name SpawnRegion
extends Node2D

enum Shape { POINT, AREA, PERIMETER }

@export var region_id: StringName
@export var spawn_group: StringName = &"north"
@export var shape: Shape = Shape.AREA
@export var size: Vector2 = Vector2(400, 100)


func _ready() -> void:
	queue_redraw()


func _process(_delta: float) -> void:
	if Engine.is_editor_hint():
		queue_redraw()


func sample_position(rng: RandomNumberGenerator) -> Vector2:
	var point := Vector2.ZERO
	if shape == Shape.AREA:
		point = Vector2(rng.randf_range(-size.x / 2, size.x / 2), rng.randf_range(-size.y / 2, size.y / 2))
	elif shape == Shape.PERIMETER:
		var distance := rng.randf() * 2 * (size.x + size.y)
		if distance < size.x:
			point = Vector2(distance - size.x / 2, -size.y / 2)
		elif distance < size.x + size.y:
			point = Vector2(size.x / 2, distance - size.x - size.y / 2)
		elif distance < 2 * size.x + size.y:
			point = Vector2(size.x / 2 - (distance - size.x - size.y), size.y / 2)
		else:
			point = Vector2(-size.x / 2, size.y / 2 - (distance - 2 * size.x - size.y))
	return to_global(point)


func validate() -> PackedStringArray:
	var errors := PackedStringArray()
	if region_id.is_empty() or spawn_group.is_empty():
		errors.append("Spawn region ID and group are required")
	if not size.is_finite() or size.x <= 0 or size.y <= 0:
		errors.append("Spawn region size must be finite and positive")
	return errors


func _draw() -> void:
	if not Engine.is_editor_hint():
		return
	var color := Color(0.9, 0.35, 0.3, 0.6)
	if shape == Shape.POINT:
		draw_circle(Vector2.ZERO, 12, color)
	else:
		draw_rect(Rect2(-size / 2, size), color, false, 3)
