@tool
class_name MapObstacle
extends StaticBody2D

@export var size: Vector2 = Vector2(120, 100):
	set(value):
		size = value
		if is_node_ready():
			_sync_shape()
			queue_redraw()
@export var tint: Color = Color("6c7d73")


func _ready() -> void:
	_sync_shape()
	queue_redraw()


func _sync_shape() -> void:
	for collider: Node in get_children():
		if collider is CollisionShape2D and collider.shape is RectangleShape2D:
			if size.x > 0 and size.y > 0 and collider.shape.size != size:
				var rectangle := RectangleShape2D.new()
				rectangle.size = size
				collider.shape = rectangle
			return


func _process(_delta: float) -> void:
	if Engine.is_editor_hint():
		queue_redraw()


func _draw() -> void:
	if has_node("Visual"):
		return
	var half := size / 2
	var outline := PackedVector2Array([
		Vector2(-half.x, -half.y * 0.4), Vector2(-half.x * 0.5, -half.y),
		Vector2(half.x * 0.6, -half.y), Vector2(half.x, -half.y * 0.3),
		Vector2(half.x, half.y * 0.7), Vector2(half.x * 0.35, half.y),
		Vector2(-half.x * 0.8, half.y), Vector2(-half.x, -half.y * 0.4)])
	draw_rect(Rect2(-half + Vector2(8, 12), size), Color(0.07, 0.15, 0.12, 0.3))
	draw_colored_polygon(outline, tint)
	draw_polyline(outline, Color("263f36"), 4, true)
	draw_line(Vector2(-half.x * 0.5, -half.y * 0.6), Vector2(half.x * 0.5, -half.y * 0.6), tint.lightened(0.15), 4)
