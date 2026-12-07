class_name PauseController
extends Node

signal changed(paused: bool)
signal back_requested

var reasons: Dictionary[StringName, bool] = {}
var pause_on_focus_loss: bool = true
var session_finished: bool = false


func _init() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func set_reason(reason: StringName, enabled: bool) -> void:
	if session_finished or enabled == reasons.has(reason):
		return
	if enabled:
		reasons[reason] = true
	else:
		reasons.erase(reason)
	get_tree().paused = not reasons.is_empty()
	changed.emit(get_tree().paused)


func resume_manual() -> void:
	reasons.erase(&"pause")
	reasons.erase(&"background")
	get_tree().paused = not reasons.is_empty()
	changed.emit(get_tree().paused)


func reset() -> void:
	reasons.clear()
	get_tree().paused = false
	changed.emit(false)


func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED] and pause_on_focus_loss and is_inside_tree():
		set_reason(&"background", true)


func _ready() -> void:
	get_tree().root.go_back_requested.connect(back_requested.emit)


func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		back_requested.emit()


func _exit_tree() -> void:
	get_tree().paused = false
