extends PanelContainer

const MOVEMENT_DISTANCE := 24.0
const BUILD_HINT_SECONDS := 7.0
const XP_HINT_SECONDS := 6.0
const HQ_HINT_SECONDS := 16.0
const GAP := 16.0
const BuildMarker := preload("res://ui/build_tutorial_marker.gd")

var _session: SessionController
var _player: PlayerController
var _construction: ConstructionPanel
var _start_wave: Button
var _level_up: LevelUpPanel
var _experience: ExperienceProgress
var _layout: Control
var _label: Label
var _level_hint: Label
var _build_marker: BuildMarker
var _highlight_style := StyleBoxFlat.new()
var _action_highlight := Rect2()
var _last_position: Vector2
var _movement_distance := 0.0
var _build_hint_time := 0.0
var _built := false
var _battle_started := false
var _hq_hint_time := 0.0
var _experience_drop: Pickup
var _xp_hint_time := 0.0
var _pending_choices := 0
var _level_up_complete := false


func setup(session: SessionController, construction: ConstructionPanel, loot: LootManager, start_wave: Button, level_up: LevelUpPanel) -> void:
	_session = session
	_player = session.construction.player
	_construction = construction
	_start_wave = start_wave
	_level_up = level_up
	_experience = loot.experience
	_last_position = _player.global_position
	for slot: BuildingSlot in session.construction.slots:
		if slot.runtime_state == BuildingSlot.InitialState.EMPTY and not slot.building.is_headquarters():
			slot.changed.connect(_on_slot_changed)
	session.wave_started.connect(_on_wave_started)
	session.wave_completed.connect(_on_wave_completed)
	session.ended.connect(hide.unbind(1))
	loot.child_entered_tree.connect(_on_pickup_spawned)
	_experience.changed.connect(_on_experience_changed)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var background := StyleBoxFlat.new()
	background.bg_color = Color(0.06, 0.12, 0.105, 0.94)
	background.set_corner_radius_all(14)
	background.set_border_width_all(2)
	background.border_color = Color(0.72, 0.64, 0.4, 0.8)
	background.content_margin_left = 20
	background.content_margin_right = 20
	background.content_margin_top = 12
	background.content_margin_bottom = 12
	add_theme_stylebox_override("panel", background)
	_highlight_style.draw_center = false
	_highlight_style.set_corner_radius_all(16)
	_highlight_style.set_border_width_all(5)
	_highlight_style.border_color = Color("ffe0a0")
	_layout = get_parent() as Control
	_label = _make_label("Hint")
	add_child(_label)
	_build_marker = BuildMarker.new()
	_build_marker.name = "BuildMarker"
	_build_marker.hide()
	add_child(_build_marker)
	var content: VBoxContainer = _level_up.get_node("Center/Panel/Content")
	_level_hint = _make_label("TutorialHint")
	_level_hint.text = "TUTORIAL_LEVEL_UP"
	_level_hint.hide()
	content.add_child(_level_hint)
	content.move_child(_level_hint, content.get_node("Pending").get_index() + 1)
	_level_up.visibility_changed.connect(_update_level_hint)
	_update_level_hint()
	_update_hint(0.0)


func _make_label(node_name: String) -> Label:
	var label := Label.new()
	label.name = node_name
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 30)
	label.add_theme_color_override("font_color", Color(0.96, 0.91, 0.75))
	return label


func _process(delta: float) -> void:
	_update_hint(delta)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PAUSED:
		hide()
	elif what == NOTIFICATION_UNPAUSED and is_node_ready():
		_last_position = _player.global_position
		_update_hint(0.0)


func _update_hint(delta: float) -> void:
	if get_tree().paused or not _player.can_pickup() or _session.phase in [SessionController.Phase.VICTORY, SessionController.Phase.DEFEAT]:
		hide()
		return
	var key := ""
	var bottom := _layout.size.y * 0.79
	var target: BuildingSlot
	var action: Button
	var approaching := false
	if not _battle_started and _session.phase == SessionController.Phase.DAY:
		var anchor := _start_wave as Control
		target = _session.construction.tutorial_target()
		if _movement_distance < MOVEMENT_DISTANCE:
			if not _player.movement_input.is_zero_approx():
				_movement_distance += _last_position.distance_to(_player.global_position)
			_last_position = _player.global_position
		if target != null:
			approaching = _construction.selected != target or not _construction.panel.visible
			if approaching:
				key = _approach_hint(target)
			else:
				key = "TUTORIAL_BUILD_HQ" if target.building.is_headquarters() else "TUTORIAL_BUILD"
				action = _construction.action
		elif _session.construction.build_tutorial_active():
			key = "TUTORIAL_BATTLE"
			action = _start_wave
		else:
			key = _preparation_hint(delta)
		if _construction.panel.visible:
			anchor = _construction.panel
		bottom = anchor.global_position.y - _layout.global_position.y - GAP
	elif _session.phase == SessionController.Phase.DAY and _hq_hint_time > 0:
		_hq_hint_time -= delta
		key = "TUTORIAL_INCOME_HQ"
		var anchor: Control = _construction.panel if _construction.panel.visible else _start_wave
		bottom = anchor.global_position.y - _layout.global_position.y - GAP
	elif is_instance_valid(_experience_drop) and not _experience_drop.collected and _experience.total_collected_xp == 0 and _xp_hint_time < XP_HINT_SECONDS:
		_xp_hint_time += delta
		key = "TUTORIAL_XP"
		if _construction.panel.visible:
			bottom = _construction.panel.global_position.y - _layout.global_position.y - GAP
	visible = not key.is_empty()
	if visible:
		var instruction := key
		if approaching and _movement_distance < MOVEMENT_DISTANCE:
			instruction = "%s %s" % [tr(key), tr(_movement_hint())]
		_label.text = instruction
		var width := minf(840, maxf(0, _layout.size.x - 2 * GAP))
		size = Vector2(width, get_combined_minimum_size().y)
		position = Vector2((_layout.size.x - size.x) / 2.0, maxf(GAP, bottom - size.y))
	if target != null:
		_position_build_marker(target, approaching)
	else:
		_build_marker.hide()
	_update_action_highlight(action)


func _movement_hint() -> String:
	return "TUTORIAL_MOVE_TOUCH" if OS.has_feature("mobile") else "TUTORIAL_MOVE_DESKTOP"


func _approach_hint(target: BuildingSlot) -> String:
	match target.building.id:
		&"hq":
			return "TUTORIAL_APPROACH_HQ"
		&"farm":
			return "TUTORIAL_APPROACH_FARM"
		&"turret":
			return "TUTORIAL_APPROACH_TURRET"
	return "TUTORIAL_BUILD_TARGET"


func _preparation_hint(delta: float) -> String:
	if _movement_distance < MOVEMENT_DISTANCE:
		return _movement_hint()
	_build_hint_time += delta
	var slot := _construction.selected
	if not _built and is_instance_valid(slot) and slot.runtime_state == BuildingSlot.InitialState.EMPTY and not _construction.action.disabled:
		return "TUTORIAL_BUILD"
	if not _built and _build_hint_time < BUILD_HINT_SECONDS:
		return "TUTORIAL_BUILD_APPROACH"
	return "TUTORIAL_BATTLE" if not _start_wave.disabled else ""


func _update_action_highlight(action: Button) -> void:
	var rect := Rect2()
	if action != null and action.is_visible_in_tree() and not action.disabled:
		var button_rect := action.get_global_rect()
		rect = Rect2(button_rect.position - global_position, button_rect.size).grow(5.0)
	if rect != _action_highlight:
		_action_highlight = rect
		queue_redraw()


func _draw() -> void:
	if _action_highlight.has_area():
		draw_style_box(_highlight_style, _action_highlight)


func _position_build_marker(target: BuildingSlot, show_direction: bool) -> void:
	_build_marker.position = -position
	var info: Control = _layout.get_node("Info")
	var top := info.position.y + info.size.y + GAP
	var field := Rect2(0, top, _layout.size.x, position.y - GAP - top)
	var slots: Control = _layout.get_node("Slots")
	var blockers: Array[Rect2] = [Rect2(slots.position, slots.size)]
	var joystick: FloatingJoystick = _layout.get_node("Joystick")
	if joystick.active_pointer >= 0:
		var radius := Vector2.ONE * joystick.radius
		blockers.append(Rect2(joystick.position + joystick.origin - radius, radius * 2.0))
	_build_marker.point_to(target, _player, field, blockers, show_direction)


func _on_slot_changed(slot: BuildingSlot) -> void:
	_built = _built or slot.runtime_state == BuildingSlot.InitialState.BUILT


func _on_wave_started(_wave: int, _data: WaveData) -> void:
	_battle_started = true
	_hq_hint_time = 0
	hide()


func _on_wave_completed(wave: int) -> void:
	if wave == 1 and _session.construction.slots.any(func(slot: BuildingSlot) -> bool: return not slot.required_hq_upgrade.is_empty()):
		_hq_hint_time = HQ_HINT_SECONDS


func _on_pickup_spawned(node: Node) -> void:
	if node is Pickup and node.kind == Pickup.Kind.EXPERIENCE and not is_instance_valid(_experience_drop):
		_experience_drop = node


func _on_experience_changed() -> void:
	if _experience.pending_levelups < _pending_choices:
		_level_up_complete = true
	_pending_choices = _experience.pending_levelups
	_update_level_hint()


func _update_level_hint() -> void:
	if is_instance_valid(_level_hint):
		_level_hint.visible = _level_up.visible and not _level_up_complete
