class_name ConstructionPanel
extends Control

var minimum_touch_size := Vector2.ZERO
var service: ConstructionService
var can_prepare: Callable
var selected: BuildingSlot
var _displayed_revision: int = 0
var _action_ready_at: int = 0
var _hint_ready_at: int = 0
var _upgrade_scroll: ScrollContainer
var _upgrade_rows: VBoxContainer
var _upgrade_signature: String = ""
var _upgrade_message: StringName
var _upgrade_message_until: int = 0
@onready var panel: PanelContainer = $Panel
@onready var title: Label = $Panel/Content/Title
@onready var description: Label = $Panel/Content/Description
@onready var details: Label = $Panel/Content/Details
@onready var reason: Label = $Panel/Content/Reason
@onready var action: Button = $Panel/Content/Actions/Action
@onready var hint: Label = $Status/Content/Hint


func setup(construction: ConstructionService, _joystick: FloatingJoystick, preparation_check: Callable) -> void:
	_create_upgrade_controls()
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
	_upgrade_signature = ""
	_upgrade_message = &""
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
		_upgrade_message = &""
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
		if service.complete_wave(service.wave):
			service.set_wave(service.wave + 1)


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
	$Status/Content/Forecast.text = tr("ECONOMY_FORECAST") % [service.economy.forecast(), service.economy.forecast_reward()]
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
	_refresh_upgrades()
	if not _upgrade_message.is_empty() and Time.get_ticks_msec() < _upgrade_message_until:
		reason.text = tr(_upgrade_message)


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


func _create_upgrade_controls() -> void:
	_upgrade_scroll = ScrollContainer.new()
	_upgrade_scroll.name = "Upgrades"
	_upgrade_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_upgrade_scroll.custom_minimum_size.y = 190
	_upgrade_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_upgrade_scroll.mouse_filter = Control.MOUSE_FILTER_STOP
	$Panel/Content.add_child(_upgrade_scroll)
	$Panel/Content.move_child(_upgrade_scroll, reason.get_index())
	_upgrade_rows = VBoxContainer.new()
	_upgrade_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_upgrade_rows.add_theme_constant_override("separation", 10)
	_upgrade_scroll.add_child(_upgrade_rows)
	_upgrade_scroll.hide()


func _refresh_upgrades() -> void:
	var show_upgrades: bool = selected.runtime_state == BuildingSlot.InitialState.BUILT and selected.building.upgrades != null and not selected.building.upgrades.nodes.is_empty()
	_upgrade_scroll.visible = show_upgrades
	panel.offset_top = -600.0 if show_upgrades else -370.0
	if not show_upgrades:
		_upgrade_signature = ""
		return
	var signature: String = "%s:%s:%s:%s:%s:%s:%s" % [selected.get_instance_id(), selected.transaction_revision, service.wallet.balance, service.wave, service.phase, TranslationServer.get_locale(), get_tree().paused]
	# Admission can change as the player moves or revives without a transaction.
	for node: UpgradeNodeData in selected.building.upgrades.nodes:
		if node != null:
			signature += ":%s:%s:%s" % [service.upgrade_error(selected, node.id), service.reset_error(selected, node.id), selected.health.state.purchased_upgrades.count(node.id)]
	if signature == _upgrade_signature:
		return
	_upgrade_signature = signature
	for child: Node in _upgrade_rows.get_children():
		_upgrade_rows.remove_child(child)
		child.queue_free()
	for node: UpgradeNodeData in selected.building.upgrades.nodes:
		if node == null:
			continue
		var row := VBoxContainer.new()
		row.add_theme_constant_override("separation", 3)
		_upgrade_rows.add_child(row)
		var label := Label.new()
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.add_theme_font_size_override("font_size", 24)
		var node_name: String = tr(node.display_name) if not node.display_name.is_empty() else String(node.id)
		label.text = tr("UPGRADE_ROW") % [node_name, selected.health.state.purchased_upgrades.count(node.id), node.max_purchases, node.cost]
		row.add_child(label)
		var purchase_error: StringName = service.upgrade_error(selected, node.id)
		if not purchase_error.is_empty():
			var locked := Label.new()
			locked.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			locked.add_theme_font_size_override("font_size", 21)
			locked.text = tr("BUILD_UNLOCK_WAVE") % node.required_wave if purchase_error == &"BUILD_LOCKED" else tr(purchase_error)
			row.add_child(locked)
		var buttons := HBoxContainer.new()
		row.add_child(buttons)
		var buy := Button.new()
		buy.text = tr("UPGRADE_BUY")
		buy.add_theme_font_size_override("font_size", 24)
		buy.custom_minimum_size = Vector2(0, 52).max(minimum_touch_size)
		buy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		buy.disabled = not purchase_error.is_empty()
		buy.pressed.connect(_upgrade_action.bind(selected, node.id, selected.transaction_revision, false))
		buttons.add_child(buy)
		var reset := Button.new()
		reset.text = tr("UPGRADE_RESET")
		if node.id in selected.health.state.purchased_upgrades:
			reset.text += " +%d" % selected.reset_refund(selected.reset_ids(node.id))
		reset.tooltip_text = tr("UPGRADE_RESET_CASCADE")
		reset.add_theme_font_size_override("font_size", 24)
		reset.custom_minimum_size = Vector2(0, 52).max(minimum_touch_size)
		reset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		reset.disabled = not service.reset_error(selected, node.id).is_empty()
		reset.pressed.connect(_upgrade_action.bind(selected, node.id, selected.transaction_revision, true))
		buttons.add_child(reset)


func _upgrade_action(slot: BuildingSlot, node_id: StringName, revision: int, reset: bool) -> void:
	if not is_instance_valid(slot) or slot != selected:
		return
	var error: StringName = service.reset_upgrade(slot, node_id, revision) if reset else service.purchase_upgrade(slot, node_id, revision)
	_upgrade_message = error
	_upgrade_message_until = Time.get_ticks_msec() + 2000
	_upgrade_signature = ""
	refresh()
