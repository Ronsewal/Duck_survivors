extends RefCounted


static func run(tree: SceneTree, check: Callable) -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(640, 660)
	tree.root.add_child(viewport)
	var hud := CanvasLayer.new()
	hud.offset = Vector2(24, 28)
	viewport.add_child(hud)
	var joystick := FloatingJoystick.new()
	joystick.position = Vector2(56, 72)
	joystick.size = Vector2(480, 460)
	hud.add_child(joystick)
	var button := Button.new()
	button.position = Vector2(190, 190)
	button.size = Vector2(200, 80)
	button.focus_mode = Control.FOCUS_NONE
	hud.add_child(button)
	button.pressed.connect(func() -> void: button.set_meta("presses", int(button.get_meta("presses", 0)) + 1))

	var world_point := Vector2(150, 250)
	var button_point := Vector2(240, 250)
	viewport.push_input(_touch(Vector2(60, 160), 0, true), true)
	check.call(joystick.active_pointer == -1, "Touch outside the joystick safe rect does not start a gesture")
	viewport.push_input(_touch(Vector2(60, 160), 0, false), true)

	var emulated_mouse := _mouse_button(world_point, true)
	emulated_mouse.device = InputEvent.DEVICE_ID_EMULATION
	viewport.push_input(emulated_mouse, true)
	check.call(joystick.active_pointer == -1, "Mouse emulation cannot take ownership before the real touch")
	emulated_mouse = _mouse_button(world_point, false)
	emulated_mouse.device = InputEvent.DEVICE_ID_EMULATION
	viewport.push_input(emulated_mouse, true)

	viewport.push_input(_touch(world_point, 0, true), true)
	check.call(joystick.active_pointer == 0 and joystick.origin == Vector2(70, 150), "World touch starts at the local safe-area position")
	var drag := InputEventScreenDrag.new()
	drag.position = button_point
	viewport.push_input(drag, true)
	check.call(joystick.direction.x > 0.7, "A captured finger keeps moving the joystick over a HUD button")
	viewport.push_input(_touch(button_point, 1, true), true)
	viewport.push_input(_touch(button_point, 1, false), true)
	check.call(joystick.active_pointer == 0 and joystick.direction.x > 0.7 and button.get_meta("presses", 0) == 1, "A second finger can tap the HUD while the first keeps moving")
	viewport.push_input(_touch(button_point, 0, false), true)
	check.call(joystick.active_pointer == -1 and joystick.direction == Vector2.ZERO and button.get_meta("presses", 0) == 1, "Releasing the captured finger over the HUD resets movement without a click")

	viewport.push_input(_mouse_button(world_point, true), true)
	check.call(joystick.active_pointer == -2 and joystick.origin == Vector2(70, 150), "Physical mouse starts a world gesture")
	var motion := InputEventMouseMotion.new()
	motion.position = button_point
	motion.global_position = button_point
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	viewport.push_input(motion, true)
	check.call(joystick.direction.x > 0.7, "Captured mouse keeps moving the joystick over a HUD button")
	viewport.push_input(_mouse_button(button_point, false), true)
	check.call(joystick.active_pointer == -1 and joystick.direction == Vector2.ZERO and button.get_meta("presses", 0) == 1, "Physical mouse release over the HUD resets movement without a click")
	viewport.free()


static func _touch(point: Vector2, index: int, pressed: bool) -> InputEventScreenTouch:
	var event := InputEventScreenTouch.new()
	event.position = point
	event.index = index
	event.pressed = pressed
	return event


static func _mouse_button(point: Vector2, pressed: bool) -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.position = point
	event.global_position = point
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	return event
