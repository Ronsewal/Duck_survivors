class_name FloatingJoystick
extends Control
## World gestures begin only after the GUI declines the press.

const MOUSE_POINTER := -2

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
	if not enabled or active_pointer != -1 or event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	var pointer: int
	if event is InputEventScreenTouch and event.pressed:
		pointer = event.index
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		pointer = MOUSE_POINTER
	else:
		return
	var point: Vector2 = make_input_local(event).position
	if not Rect2(Vector2.ZERO, size).has_point(point):
		return
	if not world_press_handler.is_valid() or not world_press_handler.call(event.position):
		begin(pointer, point)
	get_viewport().set_input_as_handled()


func _input(event: InputEvent) -> void:
	# Keep the captured gesture when the pointer moves over a GUI control.
	if active_pointer == -1 or event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if event is InputEventScreenDrag and event.index == active_pointer:
		update_pointer(make_input_local(event).position)
	elif event is InputEventMouseMotion and active_pointer == MOUSE_POINTER:
		update_pointer(make_input_local(event).position)
	elif event is InputEventScreenTouch and not event.pressed and event.index == active_pointer:
		reset()
	elif event is InputEventMouseButton and not event.pressed and active_pointer == MOUSE_POINTER and event.button_index == MOUSE_BUTTON_LEFT:
		reset()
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


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		reset()


func _draw() -> void:
	if active_pointer == -1:
		return
	var base_size := Vector2.ONE * radius * 2
	var knob_size := base_size * 0.35
	draw_texture_rect(preload("res://assets/ui/controls/joystick_base.png"), Rect2(origin - base_size / 2, base_size), false)
	draw_texture_rect(preload("res://assets/ui/controls/joystick_knob.png"), Rect2(knob - knob_size / 2, knob_size), false)
