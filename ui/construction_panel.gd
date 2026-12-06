class_name ConstructionPanel
extends Control

var service: ConstructionService
var can_prepare: Callable
var selected: BuildingSlot
var _displayed_revision: int = 0
var _action_ready_at: int = 0
var _hint_ready_at: int = 0
@onready var panel: PanelContainer = $Panel
@onready var title: Label = $Panel/Content/Title
@onready var description: Label = $Panel/Content/Description
@onready var details: Label = $Panel/Content/Details
@onready var reason: Label = $Panel/Content/Reason
@onready var action: Button = $Panel/Content/Actions/Action
@onready var hint: Label = $Status/Content/Hint


func setup(construction: ConstructionService, _joystick: FloatingJoystick, preparation_check: Callable) -> void:
	service = construction
	can_prepare = preparation_check
	service.changed.connect(_service_changed)
	service.wallet.changed.connect(refresh)
	for slot: BuildingSlot in service.slots:
		slot.changed.connect(_slot_changed)
	action.pressed.connect(_act)
	$Status/Content/Row/PhaseToggle.pressed.connect(_toggle_phase)
	$Status/Content/Row/PhaseToggle.visible = OS.is_debug_build()
	refresh()


func is_open() -> bool:
	return is_instance_valid(selected)


func close() -> void:
	selected = null
	panel.hide()
	if service != null:
		for slot: BuildingSlot in service.slots:
			if slot.preview_selected:
				slot.preview_selected = false
				slot.queue_redraw()


func _eligible(slot: BuildingSlot) -> bool:
	return slot.building != null and (not slot.building.is_headquarters() or slot.building.upgrades != null)


func _update_proximity() -> void:
	if service == null:
		return
	# Retain the current object through the closing margin, without consuming input.
	if is_open() and _eligible(selected) and service.interaction_error(selected, service.map.data.building_interaction_close_margin).is_empty():
		return
	var previous: BuildingSlot = selected
	selected = null
	for slot: BuildingSlot in service.slots:
		if _eligible(slot) and service.interaction_error(slot).is_empty():
			selected = slot
			break
	panel.visible = is_open()
	if selected != previous:
		refresh()


func _act() -> void:
	if not is_open() or Time.get_ticks_msec() < _action_ready_at:
		return
	var error: StringName
	if selected.runtime_state == BuildingSlot.InitialState.EMPTY:
		error = service.build(selected, _displayed_revision)
	else:
		error = service.sell(selected, _displayed_revision)
	if error.is_empty():
		# A second tap must not turn a purchase into an immediate sale.
		_action_ready_at = Time.get_ticks_msec() + 400
	refresh()
	if not error.is_empty():
		reason.text = tr(error)


func _toggle_phase() -> void:
	if not OS.is_debug_build() or service.phase == ConstructionService.Phase.ENDED or get_tree().paused:
		return
	if service.phase == ConstructionService.Phase.DAY:
		service.set_phase(ConstructionService.Phase.NIGHT)
	else:
		# A sandbox transition is available only after every live enemy is cleared.
		if not can_prepare.call():
			_show_hint(&"BUILD_CLEAR_ENEMIES")
			return
		service.set_phase(ConstructionService.Phase.DAY)


func _service_changed() -> void:
	if service.phase != ConstructionService.Phase.DAY:
		close()
	refresh()


func _slot_changed(_slot: BuildingSlot) -> void:
	refresh()


func refresh() -> void:
	if service == null:
		return
	$Status/Content/Row/Coins.text = tr("COINS_BALANCE") % service.wallet.balance
	var day: bool = service.phase == ConstructionService.Phase.DAY
	$Status/Content/Row/Phase.text = tr("BUILD_PREPARATION" if day else "BUILD_COMBAT_TEST")
	$Status/Content/Row/PhaseToggle.text = tr("BUILD_TO_COMBAT" if day else "BUILD_TO_DAY")
	$Status/Content/Row/PhaseToggle.disabled = service.phase == ConstructionService.Phase.ENDED
	if Time.get_ticks_msec() >= _hint_ready_at:
		hint.text = tr("BUILD_HELP_DAY" if day else "BUILD_HELP_NIGHT")
	for slot: BuildingSlot in service.slots:
		slot.visible = service.wave >= slot.unlock_wave
		var radius: float = service.map.data.building_interaction_distance if day and slot.visible and _eligible(slot) else 0.0
		var preview: bool = day and slot == selected and slot.runtime_state == BuildingSlot.InitialState.EMPTY
		var color := Color.TRANSPARENT
		if radius > 0:
			color = Color("f2d38a")
			if slot.runtime_state == BuildingSlot.InitialState.EMPTY and not service.wallet.can_afford(slot.building.construction_cost):
				color = Color("718375")
		if slot.highlight != color or slot.interaction_radius != radius or slot.preview_selected != preview:
			slot.highlight = color
			slot.interaction_radius = radius
			slot.preview_selected = preview
			slot.queue_redraw()
	if not is_open():
		return
	_displayed_revision = selected.transaction_revision
	var data: BuildingData = selected.building
	title.text = tr(data.display_name) if not data.display_name.is_empty() else String(data.id)
	description.text = tr(data.description)
	description.visible = not data.description.is_empty()
	var state_key: String = ["BUILD_STATE_EMPTY", "BUILD_STATE_BUILT", "BUILD_STATE_DESTROYED"][selected.runtime_state]
	details.text = tr("BUILD_DETAILS") % [tr(state_key), selected.health.state.health, selected.health.state.max_health, selected.unlock_wave]
	var empty: bool = selected.runtime_state == BuildingSlot.InitialState.EMPTY
	action.text = tr("BUILD_BUY" if empty else "BUILD_SELL") % (data.construction_cost if empty else selected.invested_coins)
	var error: StringName = service.build_error(selected) if empty else service.sell_error(selected)
	action.disabled = not error.is_empty() or Time.get_ticks_msec() < _action_ready_at
	reason.text = tr(error) if not error.is_empty() else tr("BUILD_FIXED_TYPE")
	if error == &"BUILD_LOCKED":
		reason.text = tr("BUILD_UNLOCK_WAVE") % selected.unlock_wave


func _process(_delta: float) -> void:
	_update_proximity()
	# Availability, unlocks and previews follow admission in the same frame.
	refresh()


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		refresh()


func _show_hint(key: StringName) -> void:
	hint.text = tr(key)
	_hint_ready_at = Time.get_ticks_msec() + 2000
