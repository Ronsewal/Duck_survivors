class_name ConstructionPanel
extends Control

enum Section { COLLAPSED, DETAILS, UPGRADES }

const Values = preload("res://ui/construction_values.gd")
const CARD_WIDTH := 620.0
const CARD_GAP := 16.0
const MAX_SCROLL_HEIGHT := 360.0

var minimum_touch_size := Vector2.ZERO
var service: ConstructionService
var can_prepare: Callable
var selected: BuildingSlot
var _displayed_revision: int = 0
var _action_ready_at: int = 0
var _hint_ready_at: int = 0
var _last_upgrade_slot: BuildingSlot
var _last_upgrade_id: StringName
var _upgrade_ready_at := 0
var _upgrade_signature: String = ""
var _upgrade_message: StringName
var _upgrade_message_until: int = 0
var _section := Section.COLLAPSED
var _quick_upgrade: UpgradeNodeData
@onready var panel: PanelContainer = $Panel
@onready var title: Label = $Panel/Content/Header/Heading/Title
@onready var details: Label = $Panel/Content/Header/Heading/Details
@onready var icon: Control = $Panel/Content/Header/Icon
@onready var _scroll: ScrollContainer = $Panel/Content/Scroll
@onready var _scroll_body: VBoxContainer = $Panel/Content/Scroll/Body
@onready var _health: Label = $Panel/Content/Scroll/Body/Health
@onready var description: Label = $Panel/Content/Scroll/Body/Description
@onready var values: Label = $Panel/Content/Scroll/Body/Values
@onready var _upgrade_rows: VBoxContainer = $Panel/Content/Scroll/Body/Upgrades
@onready var _upgrade_preview: Label = $Panel/Content/UpgradePreview
@onready var reason: Label = $Panel/Content/Reason
@onready var action: Button = $Panel/Content/Actions/Action
@onready var _construction_cost_icon: Texture2D = action.icon
@onready var sell: Button = $Panel/Content/Sell
@onready var quick_upgrade: Button = $Panel/Content/Actions/QuickUpgrade
@onready var upgrade_list: Button = $Panel/Content/Actions/UpgradeList
@onready var more: Button = $Panel/Content/Actions/More
@onready var hint: Label = $Status/Content/Hint


func setup(construction: ConstructionService, _joystick: FloatingJoystick, preparation_check: Callable) -> void:
	icon.draw.connect(_draw_icon)
	resized.connect(_layout_card, CONNECT_DEFERRED)
	panel.minimum_size_changed.connect(_layout_card, CONNECT_DEFERRED)
	_scroll_body.minimum_size_changed.connect(_fit_scroll, CONNECT_DEFERRED)
	service = construction
	can_prepare = preparation_check
	service.changed.connect(_service_changed)
	service.wallet.changed.connect(refresh)
	for slot: BuildingSlot in service.slots:
		slot.changed.connect(_slot_changed)
	action.pressed.connect(_act.bind(false))
	sell.pressed.connect(_act.bind(true))
	quick_upgrade.pressed.connect(_buy_quick_upgrade)
	upgrade_list.pressed.connect(_toggle_section.bind(Section.UPGRADES))
	more.pressed.connect(_toggle_section.bind(Section.DETAILS))
	$Status/Content/Row/PhaseToggle.pressed.connect(_toggle_phase)
	$Status/Content/Row/PhaseToggle.visible = OS.is_debug_build()
	refresh()


func is_open() -> bool:
	return is_instance_valid(selected)


func close() -> void:
	selected = null
	_section = Section.COLLAPSED
	_upgrade_signature = ""
	_upgrade_message = &""
	panel.hide()
	if service != null:
		for slot: BuildingSlot in service.slots:
			slot.geometry_preview = false
			if slot.preview_selected:
				slot.preview_selected = false
				slot.queue_redraw()


func _eligible(slot: BuildingSlot) -> bool:
	if slot.building == null:
		return false
	if not slot.building.is_headquarters() or slot.runtime_state == BuildingSlot.InitialState.EMPTY:
		return true
	return slot.building.upgrades != null and not slot.building.upgrades.nodes.is_empty()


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
		_section = Section.COLLAPSED
		_scroll.scroll_vertical = 0
		_upgrade_signature = ""
		_upgrade_message = &""
		refresh()


func _act(selling: bool) -> void:
	var button := sell if selling else action
	if not is_open() or not button.is_visible_in_tree() or button.disabled or Time.get_ticks_msec() < _action_ready_at:
		return
	var error := service.sell(selected, _displayed_revision) if selling else service.build(selected, _displayed_revision)
	if error.is_empty():
		_action_ready_at = Time.get_ticks_msec() + 400
		_section = Section.COLLAPSED
		_upgrade_signature = ""
	_upgrade_message = error
	_upgrade_message_until = Time.get_ticks_msec() + 2000
	refresh()


func _toggle_section(section: Section) -> void:
	if not is_open() or service.build_tutorial_active() or (section == Section.UPGRADES and upgrade_list.disabled):
		return
	_section = Section.COLLAPSED if _section == section else section
	_scroll.scroll_vertical = 0
	_refresh_card()
	_fit_scroll.call_deferred()


func _layout_card() -> void:
	var half_width := clampf(size.x - 2.0 * CARD_GAP, 0.0, CARD_WIDTH) * 0.5
	panel.offset_left = -half_width
	panel.offset_right = half_width
	panel.offset_top = panel.offset_bottom - panel.get_combined_minimum_size().y


func _fit_scroll() -> void:
	if _scroll.visible:
		_scroll.custom_minimum_size.y = minf(MAX_SCROLL_HEIGHT, _scroll_body.get_combined_minimum_size().y)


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
	_upgrade_signature = ""
	if service.phase != ConstructionService.Phase.DAY:
		close()
	elif service.build_tutorial_active():
		_update_proximity()
	refresh()


func _slot_changed(_slot: BuildingSlot) -> void:
	_upgrade_signature = ""
	refresh()


func invalidate_values() -> void:
	_upgrade_signature = ""


func refresh() -> void:
	if service == null:
		return
	$Status/Content/Row/Coins.text = tr("COINS_BALANCE") % service.wallet.balance
	var day: bool = service.phase == ConstructionService.Phase.DAY
	$Status/Content/Forecast.visible = not day
	if not day:
		$Status/Content/Forecast.text = tr("ECONOMY_FORECAST") % [service.economy.forecast(), service.economy.forecast_reward()]
	$Status/Content/Row/Phase.text = tr("BUILD_PREPARATION" if day else "BUILD_COMBAT_TEST")
	$Status/Content/Row/PhaseToggle.text = tr("BUILD_TO_COMBAT" if day else "BUILD_TO_DAY")
	$Status/Content/Row/PhaseToggle.disabled = service.phase == ConstructionService.Phase.ENDED
	if Time.get_ticks_msec() >= _hint_ready_at:
		hint.text = tr("BUILD_HELP_DAY" if day else "BUILD_HELP_NIGHT")
	for slot: BuildingSlot in service.slots:
		var unlocked := service.slot_is_unlocked(slot)
		slot.visible = unlocked
		slot.geometry_preview = day and panel.visible and unlocked and slot == selected
		var preview: bool = slot.geometry_preview and slot.runtime_state == BuildingSlot.InitialState.EMPTY
		if slot.preview_selected != preview:
			slot.preview_selected = preview
			slot.queue_redraw()
	if not is_open():
		return
	_refresh_card()


func _refresh_card() -> void:
	_displayed_revision = selected.transaction_revision
	var data: BuildingData = selected.building
	var empty := selected.runtime_state == BuildingSlot.InitialState.EMPTY
	var tree := data.upgrades if selected.is_built() else null
	var has_upgrades := tree != null and not tree.nodes.is_empty()
	if _section == Section.UPGRADES and not has_upgrades:
		_section = Section.COLLAPSED
	var show_details := _section == Section.DETAILS
	var sellable := not empty and not data.is_headquarters()
	_refresh_upgrades(tree if has_upgrades else null)
	title.text = _data_name(data)
	details.text = Values.card_summary(selected)
	_health.visible = show_details
	if show_details:
		var state_key := "BUILD_STATE_BUILT" if selected.is_built() else "BUILD_STATE_DESTROYED"
		_health.text = tr("BUILD_PLANNED_HP") % data.max_health if empty else tr("BUILD_CURRENT_HP") % [tr(state_key), selected.health.state.health, selected.health.state.max_health]
	description.visible = show_details and not data.description.is_empty()
	values.visible = show_details and not values.text.is_empty()
	_scroll.visible = _section != Section.COLLAPSED
	var show_upgrade_list := has_upgrades and (_quick_upgrade == null or _section == Section.UPGRADES)
	_upgrade_rows.visible = _section == Section.UPGRADES or (show_details and has_upgrades and not show_upgrade_list)
	action.visible = empty
	sell.visible = sellable and show_details
	quick_upgrade.visible = _quick_upgrade != null and not show_upgrade_list
	upgrade_list.visible = show_upgrade_list
	_upgrade_preview.visible = quick_upgrade.visible and _section == Section.COLLAPSED
	upgrade_list.text = tr("BUILD_CARD_COLLAPSE" if _section == Section.UPGRADES else "BUILD_CARD_UPGRADES")
	more.visible = not service.build_tutorial_active()
	more.text = tr("BUILD_CARD_COLLAPSE" if show_details else "BUILD_CARD_DETAILS")
	var error: StringName
	var cost := 0
	var cooling_down := Time.get_ticks_msec() < _action_ready_at
	# The primary button can change as soon as a building is placed.
	upgrade_list.disabled = cooling_down
	if empty:
		cost = data.construction_cost
		var free_headquarters := data.is_headquarters() and cost == 0
		action.text = tr("BUILD_HQ_BUY") if free_headquarters else tr("BUILD_CARD_BUY") % cost
		action.icon = null if free_headquarters else _construction_cost_icon
		error = service.build_error(selected)
		action.disabled = not error.is_empty() or cooling_down
	if sell.visible:
		sell.text = tr("BUILD_SELL") % selected.invested_coins
		error = service.sell_error(selected)
		sell.disabled = not error.is_empty() or cooling_down
	if quick_upgrade.visible:
		cost = _quick_upgrade.cost
		quick_upgrade.text = tr("BUILD_CARD_UPGRADE") % cost
		var affordable := service.wallet.can_afford(cost)
		quick_upgrade.disabled = not affordable or cooling_down or _quick_upgrade_cooling_down()
		if not affordable:
			error = &"BUILD_NO_COINS"
	reason.text = _error_text(error, cost)
	if not _upgrade_message.is_empty() and Time.get_ticks_msec() < _upgrade_message_until:
		reason.text = tr(_upgrade_message)
	reason.visible = not reason.text.is_empty()


func _error_text(error: StringName, cost: int) -> String:
	match error:
		&"BUILD_NO_COINS":
			return tr("BUILD_CARD_MISSING_COINS") % (cost - service.wallet.balance)
		&"BUILD_LOCKED":
			return tr("BUILD_UNLOCK_WAVE") % selected.unlock_wave
	return tr(error) if not error.is_empty() else ""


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


func _draw_icon() -> void:
	if not is_open():
		return
	var data := selected.effective_building
	var texture := data.destroyed_texture if selected.runtime_destroyed and data.destroyed_texture != null else data.texture
	if texture != null:
		var image_size := texture.get_size()
		var bounds := icon.size - Vector2(12, 12)
		var fit := image_size * minf(bounds.x / image_size.x, bounds.y / image_size.y)
		icon.draw_texture_rect(texture, Rect2((icon.size - fit) * 0.5, fit), false)
	else:
		# Mirror the footprint and two-tone placeholder used on the map.
		var fit := data.footprint * (56.0 / maxf(data.footprint.x, data.footprint.y))
		var rect := Rect2((icon.size - fit) * 0.5, fit)
		icon.draw_rect(rect, data.preview_color)
		icon.draw_rect(Rect2(rect.position, rect.size * Vector2(1, 0.55)), data.preview_color.lightened(0.13))


func _refresh_upgrades(tree: UpgradeTree) -> void:
	var signature := "%s:%s:%s:%s:%s:%s" % [selected.get_instance_id(), selected.transaction_revision, service.wallet.balance, service.wave, TranslationServer.get_locale(), minimum_touch_size]
	if signature == _upgrade_signature:
		return
	_upgrade_signature = signature
	icon.queue_redraw()
	description.text = tr(selected.building.description)
	values.text = Values.summary(selected)
	_quick_upgrade = null
	for row: Node in _upgrade_rows.get_children():
		_upgrade_rows.remove_child(row)
		row.queue_free()
	if tree == null:
		return
	# Tiers keep every parent before its children, even for unordered designer data.
	var depths := {}
	for node: UpgradeNodeData in tree.nodes:
		if node != null:
			_node_depth(node, tree, depths)
	var tiers := {}
	for node: UpgradeNodeData in tree.nodes:
		if node != null:
			var tier: int = depths[node.id]
			if not tiers.has(tier):
				tiers[tier] = []
			tiers[tier].append(node)
	var levels := tiers.keys()
	levels.sort()
	var offers: Array[UpgradeNodeData] = []
	for tier: int in levels:
		for node: UpgradeNodeData in tiers[tier]:
			var error := service.upgrade_error(selected, node.id)
			_add_upgrade_row(tree, node, tier, error)
			if error.is_empty() or error == &"BUILD_NO_COINS":
				offers.append(node)
	if offers.size() == 1:
		_quick_upgrade = offers[0]
		_upgrade_preview.text = _quick_preview(_quick_upgrade)


func _quick_preview(node: UpgradeNodeData) -> String:
	for line: String in Values.changes(selected, node).split("\n", false):
		if not line.begins_with("− "):
			return line
	return _data_name(node)


func _quick_upgrade_cooling_down() -> bool:
	return selected == _last_upgrade_slot and Time.get_ticks_msec() < _upgrade_ready_at


func _buy_quick_upgrade() -> void:
	if is_open() and quick_upgrade.is_visible_in_tree() and not quick_upgrade.disabled and not _quick_upgrade_cooling_down():
		_upgrade_action(selected, _quick_upgrade.id, _displayed_revision, false)


func _node_depth(node: UpgradeNodeData, tree: UpgradeTree, depths: Dictionary) -> int:
	if depths.has(node.id):
		return depths[node.id]
	depths[node.id] = 0
	var depth := 0
	for id: StringName in node.prerequisites:
		var parent := tree.get_node_data(id)
		if parent != null:
			depth = maxi(depth, 1 + _node_depth(parent, tree, depths))
	depths[node.id] = depth
	return depth


func _add_label(parent: Control, content: String, font_size: int) -> void:
	if content.is_empty():
		return
	var label := Label.new()
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", font_size)
	label.text = content
	parent.add_child(label)


func _data_name(data: GameData) -> String:
	if data is UpgradeNodeData and _is_armory_affix(data):
		return tr(service.player.data.starting_ability.armory_affix)
	return String(data.id) if data.display_name.is_empty() else tr(data.display_name)


func _is_armory_affix(node: UpgradeNodeData) -> bool:
	var starter := service.player.data.starting_ability
	return node.starting_weapon_rank >= starter.level_cap() and not starter.armory_affix.is_empty()


func _conditions(tree: UpgradeTree, node: UpgradeNodeData) -> String:
	var conditions := PackedStringArray()
	var parents := PackedStringArray()
	for id: StringName in node.prerequisites:
		var parent := tree.get_node_data(id)
		parents.append(_data_name(parent) if parent != null else String(id))
	if not parents.is_empty():
		conditions.append(tr("UPGRADE_AFTER") % ", ".join(parents))
	if node.required_wave > 1:
		conditions.append(tr("BUILD_UNLOCK_WAVE") % node.required_wave)
	for id: StringName in node.required_buildings:
		var building_name := String(id)
		for slot: BuildingSlot in service.slots:
			if slot.building != null and slot.building.id == id:
				building_name = _data_name(slot.building)
				break
		conditions.append(tr("UPGRADE_NEEDS_BUILDING") % building_name)
	if not node.exclusive_group.is_empty():
		var alternatives := PackedStringArray()
		for other: UpgradeNodeData in tree.nodes:
			if other != null and other != node and other.exclusive_group == node.exclusive_group:
				alternatives.append(_data_name(other))
		if not alternatives.is_empty():
			conditions.append(tr("UPGRADE_EXCLUDES") % ", ".join(alternatives))
	return " · ".join(conditions)


func _add_upgrade_row(tree: UpgradeTree, node: UpgradeNodeData, depth: int, error: StringName) -> void:
	var inset := MarginContainer.new()
	inset.add_theme_constant_override("margin_left", mini(depth, 4) * 24)
	_upgrade_rows.add_child(inset)
	var row := VBoxContainer.new()
	inset.add_child(row)
	row.add_child(HSeparator.new())
	var count := selected.health.state.purchased_upgrades.count(node.id)
	_add_label(row, tr("UPGRADE_ROW") % [_data_name(node), count, node.max_purchases, node.cost], 26)
	var starter := service.player.data.starting_ability
	_add_label(row, tr(starter.armory_affix_description if _is_armory_affix(node) else node.description), 22)
	_add_label(row, _conditions(tree, node), 22)
	if count < node.max_purchases:
		_add_label(row, Values.changes(selected, node), 24)
		if node.starting_weapon_rank > 1 and not starter.armory_affix.is_empty():
			var previous_rank := mini(node.starting_weapon_rank, starter.level_cap()) - 1
			_add_label(row, AbilityDescriptions.offer_details(starter, previous_rank, service.player.stats), 22)
	if not error.is_empty():
		_add_label(row, tr(error), 22)
	var buttons := HBoxContainer.new()
	row.add_child(buttons)
	_add_upgrade_button(buttons, node, tr("UPGRADE_BUY"), error, false)
	if count > 0:
		var refund := selected.reset_refund(selected.reset_ids(node.id))
		var reset_error := service.reset_error(selected, node.id)
		_add_upgrade_button(buttons, node, tr("UPGRADE_REFUND") % refund, reset_error, true)
		if not reset_error.is_empty() and reset_error != error:
			_add_label(row, tr(reset_error), 22)


func _add_upgrade_button(parent: Control, node: UpgradeNodeData, caption: String, error: StringName, reset: bool) -> void:
	var button := Button.new()
	button.text = caption
	button.custom_minimum_size = Vector2(0, 64).max(minimum_touch_size)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.add_theme_font_size_override("font_size", 24)
	button.disabled = not error.is_empty()
	if reset:
		button.tooltip_text = tr("UPGRADE_RESET_CASCADE")
	button.pressed.connect(_upgrade_action.bind(selected, node.id, selected.transaction_revision, reset))
	parent.add_child(button)


func _upgrade_action(slot: BuildingSlot, node_id: StringName, revision: int, reset: bool) -> void:
	if not is_instance_valid(slot) or slot != selected:
		return
	if revision == slot.transaction_revision and slot == _last_upgrade_slot and node_id == _last_upgrade_id and Time.get_ticks_msec() < _upgrade_ready_at:
		return
	var error: StringName = service.reset_upgrade(slot, node_id, revision) if reset else service.purchase_upgrade(slot, node_id, revision)
	if error.is_empty():
		_last_upgrade_slot = slot
		_last_upgrade_id = node_id
		_upgrade_ready_at = Time.get_ticks_msec() + 400
	_upgrade_message = error
	_upgrade_message_until = Time.get_ticks_msec() + 2000
	_upgrade_signature = ""
	refresh()
