@tool
extends Control

signal selected(index: int)
signal edited(event: SpawnEvent, start: float, end: float)

const HEADER := 25.0
const ROW := 25.0
const NAME_WIDTH := 92.0
const EDGE := 7.0

var wave: WaveData
var selection := -1
var _drag: SpawnEvent
var _drag_mode := 0
var _press_time := 0.0
var _start := 0.0
var _end := 0.0


func display(value: WaveData, index: int) -> void:
	wave = value
	selection = index
	custom_minimum_size = Vector2(220, HEADER + ROW * maxi(1, wave.events.size() if wave != null else 0))
	queue_redraw()


func _duration() -> float:
	return maxf(0.1, wave.spawn_duration) if wave != null and is_finite(wave.spawn_duration) else 1.0


func _pixels_per_second() -> float:
	return maxf(1.0, size.x - NAME_WIDTH - EDGE) / _duration()


func _draw() -> void:
	var font := get_theme_default_font()
	if wave == null:
		draw_string(font, Vector2(5, 17), "No wave selected", HORIZONTAL_ALIGNMENT_LEFT, -1, 12)
		return
	var px := _pixels_per_second()
	for mark: int in 5:
		var time := _duration() * mark / 4
		var x := NAME_WIDTH + time * px
		draw_line(Vector2(x, HEADER - 5), Vector2(x, size.y), Color(1, 1, 1, 0.15))
		var caption := "%.1fs" % time
		var caption_x := minf(x, size.x - font.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x)
		draw_string(font, Vector2(caption_x, 16), caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 11)
	for index: int in wave.events.size():
		var event := wave.events[index]
		if event == null:
			continue
		var y := HEADER + index * ROW
		var color := Color.from_hsv(float(abs(hash(event.spawn_group)) % 100) / 100.0, 0.55, 0.87)
		draw_rect(Rect2(0, y, size.x, ROW), Color(1, 1, 1, 0.10 if index == selection else 0.035))
		draw_string(font, Vector2(5, y + 17), String(event.spawn_group), HORIZONTAL_ALIGNMENT_LEFT, NAME_WIDTH - 8, 12)
		var start := _start if event == _drag else event.start_time
		var end := _end if event == _drag else event.end_time
		if not is_finite(start) or not is_finite(end):
			continue
		var width := maxf(5, (end - start) * px)
		var bar := Rect2(NAME_WIDTH + start * px, y + 4, width, ROW - 8)
		draw_rect(bar, color)
		if width > EDGE * 2:
			draw_rect(Rect2(bar.position, Vector2(EDGE, bar.size.y)), color.lightened(0.3))
			draw_rect(Rect2(bar.end.x - EDGE, bar.position.y, EDGE, bar.size.y), color.lightened(0.3))


func _gui_input(event: InputEvent) -> void:
	if wave == null:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_begin(event.position)
		elif _drag != null:
			var target := _drag
			_drag = null
			if not is_equal_approx(target.start_time, _start) or not is_equal_approx(target.end_time, _end):
				edited.emit(target, _start, _end)
			queue_redraw()
		accept_event()
	elif event is InputEventMouseMotion and _drag != null:
		var delta := snappedf((event.position.x - NAME_WIDTH) / _pixels_per_second() - _press_time, 0.1)
		match _drag_mode:
			-1:
				_start = clampf(_drag.start_time + delta, 0, _drag.end_time)
			1:
				_end = clampf(_drag.end_time + delta, _drag.start_time, _duration())
			_:
				var span := _drag.end_time - _drag.start_time
				_start = clampf(_drag.start_time + delta, 0, _duration() - span)
				_end = _start + span
		queue_redraw()
		accept_event()


func _begin(point: Vector2) -> void:
	var index := floori((point.y - HEADER) / ROW)
	if index < 0 or index >= wave.events.size():
		return
	var event := wave.events[index]
	selected.emit(index)
	if event == null or point.x < NAME_WIDTH:
		return
	var px := _pixels_per_second()
	var cursor := point.x - NAME_WIDTH
	var left := event.start_time * px
	var right := event.end_time * px
	if not is_finite(left) or not is_finite(right) or event.start_time < 0 or event.end_time > _duration() or event.end_time < event.start_time:
		return
	if cursor < left - EDGE or cursor > right + EDGE:
		return
	_drag = event
	_press_time = cursor / px
	_start = event.start_time
	_end = event.end_time
	_drag_mode = 0
	if right - left > EDGE * 2:
		if absf(cursor - left) <= EDGE:
			_drag_mode = -1
		elif absf(cursor - right) <= EDGE:
			_drag_mode = 1
