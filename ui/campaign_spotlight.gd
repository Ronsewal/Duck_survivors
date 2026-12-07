extends Control
## A modal shade with pointer-transparent openings over the real controls.

signal skipped

var targets: Array[Button] = []
var skip := Button.new()
var _focus_modes: Dictionary = {}
var _holes: Array[Rect2] = []


func _ready() -> void:
	skip.text = "×"
	skip.accessibility_name = tr("SUPPLY_SKIP")
	skip.custom_minimum_size = Vector2(100, 100)
	skip.add_theme_font_size_override("font_size", 56)
	skip.focus_mode = Control.FOCUS_ALL
	skip.pressed.connect(skipped.emit)
	add_child(skip)
	hide()
	set_process(false)


func present(buttons: Array[Button], content: Control, safe_rect: Rect2) -> void:
	clear()
	if buttons.is_empty():
		return
	targets.assign(buttons)
	for node: BaseButton in content.find_children("*", "BaseButton", true, false):
		if node.is_visible_in_tree() and node not in targets:
			_focus_modes[node] = node.focus_mode
			node.focus_mode = Control.FOCUS_NONE
	skip.accessibility_name = tr("SUPPLY_SKIP")
	skip.position = Vector2(safe_rect.end.x - skip.size.x - 22, safe_rect.position.y + 126)
	show()
	set_process(true)
	targets.front().grab_focus()
	_refresh_openings()
	queue_redraw()


func clear() -> void:
	hide()
	set_process(false)
	for node in _focus_modes:
		if is_instance_valid(node):
			node.focus_mode = _focus_modes[node]
	_focus_modes.clear()
	targets.clear()
	_holes.clear()


# Containers, scrolling and safe-area changes can move a target after it is shown.
func _process(_delta: float) -> void:
	_refresh_openings()


func _refresh_openings() -> void:
	var current: Array[Rect2] = []
	for target: Button in targets:
		var hole := _opening(target)
		if hole.has_area():
			current.append(hole)
	if current != _holes:
		_holes = current
		queue_redraw()


func _opening(button: Button) -> Rect2:
	var rect := button.get_global_rect()
	var parent := button.get_parent_control()
	while parent:
		if parent.clip_contents:
			rect = rect.intersection(parent.get_global_rect())
		parent = parent.get_parent_control()
	return Rect2(rect.position - global_position, rect.size)


func _has_point(point: Vector2) -> bool:
	for target: Button in targets:
		if _opening(target).has_point(point):
			return false
	return Rect2(Vector2.ZERO, size).has_point(point)


func _draw() -> void:
	var mask: Array[Rect2] = [Rect2(Vector2.ZERO, size)]
	for hole: Rect2 in _holes:
		var pieces: Array[Rect2] = []
		for rect: Rect2 in mask:
			var cut := rect.intersection(hole)
			if not cut.has_area():
				pieces.append(rect)
				continue
			pieces.append(Rect2(rect.position, Vector2(rect.size.x, cut.position.y - rect.position.y)))
			pieces.append(Rect2(rect.position.x, cut.end.y, rect.size.x, rect.end.y - cut.end.y))
			pieces.append(Rect2(rect.position.x, cut.position.y, cut.position.x - rect.position.x, cut.size.y))
			pieces.append(Rect2(cut.end.x, cut.position.y, rect.end.x - cut.end.x, cut.size.y))
		mask = pieces
	for rect: Rect2 in mask:
		if rect.has_area():
			draw_rect(rect, Color("050e0ddd"))
	for hole: Rect2 in _holes:
		draw_rect(hole.grow(3), Color("ffe0a0"), false, 5)
