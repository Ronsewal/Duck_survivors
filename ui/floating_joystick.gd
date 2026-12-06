class_name FloatingJoystick
extends Control
## World gestures begin only after the GUI declines the press.

var radius: float = 120.0
var dead_zone: float = 0.15
var direction: Vector2 = Vector2.ZERO
var active_pointer: int = -1
var origin: Vector2 = Vector2.ZERO
var knob: Vector2 = Vector2.ZERO
var enabled: bool = true
var world_press_handler: Callable


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _unhandled_input(event: InputEvent) -> void:
	if not enabled:
		return
	var pressed: bool = (event is InputEventScreenTouch and event.pressed) or (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed)
	if pressed and active_pointer == -1 and world_press_handler.is_valid() and world_press_handler.call(event.position):
		get_viewport().set_input_as_handled()
		return
	if event is InputEventScreenTouch:
		if event.pressed and active_pointer == -1:
			begin(event.index, event.position)
		elif not event.pressed and event.index == active_pointer:
			reset()
		else:
			return
	elif event is InputEventScreenDrag and event.index == active_pointer:
		update_pointer(event.position)
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed and active_pointer == -1:
			begin(-2, event.position)
		elif not event.pressed and active_pointer == -2:
			reset()
		else:
			return
	elif event is InputEventMouseMotion and active_pointer == -2:
		update_pointer(event.position)
	else:
		return
	get_viewport().set_input_as_handled()


func begin(pointer: int, point: Vector2) -> void:
	active_pointer = pointer
	origin = point
	knob = point
	direction = Vector2.ZERO
	queue_redraw()


func update_pointer(point: Vector2) -> void:
	var offset := (point - origin).limit_length(radius)
	knob = origin + offset
	direction = sample_direction(offset, radius, dead_zone)
	queue_redraw()


static func sample_direction(offset: Vector2, stick_radius: float, threshold: float) -> Vector2:
	if stick_radius <= 0:
		return Vector2.ZERO
	var normalized := offset / stick_radius
	if normalized.length() <= threshold:
		return Vector2.ZERO
	return normalized.limit_length(1.0)


func reset() -> void:
	active_pointer = -1
	direction = Vector2.ZERO
	queue_redraw()


func _input(event: InputEvent) -> void:
	# Release must also work when a drag ends over a GUI button.
	if event is InputEventScreenTouch and not event.pressed and event.index == active_pointer:
		reset()
	elif event is InputEventMouseButton and not event.pressed and active_pointer == -2 and event.button_index == MOUSE_BUTTON_LEFT:
		reset()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		reset()


func _draw() -> void:
	if active_pointer == -1:
		return
	draw_circle(origin, radius, Color(0.07, 0.15, 0.13, 0.4))
	draw_arc(origin, radius, 0, TAU, 64, Color(0.94, 0.84, 0.58, 0.5), 3, true)
	draw_circle(knob, radius * 0.35, Color(0.94, 0.84, 0.58, 0.7))
