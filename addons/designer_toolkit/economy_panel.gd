@tool
extends VBoxContainer

const UI = preload("res://addons/designer_toolkit/designer_controls.gd")
const Simulation = preload("res://addons/designer_toolkit/economy_simulation.gd")
const Chart = preload("res://addons/designer_toolkit/designer_chart.gd")

var plugin: EditorPlugin
var map: LevelMap
var economy: EconomyData
var _picker: EditorResourcePicker
var _coins: SpinBox
var _reward: SpinBox
var _override: SpinBox
var _wave: SpinBox
var _operation := OptionButton.new()
var _slots := OptionButton.new()
var _upgrades := OptionButton.new()
var _scenario := OptionButton.new()
var _actions := ItemList.new()
var _label: Label
var _result: Label
var _payback: Label
var _balance := Chart.new()
var _data: Array[Array] = [[], []]
var _refresh_pending := false


func _ready() -> void:
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_label = UI.label(self)
	_picker = UI.picker(self, "EconomyData")
	_picker.resource_changed.connect(_set_economy)
	var settings := HFlowContainer.new()
	add_child(settings)
	UI.button(settings, "Assign to Level", _assign)
	UI.button(settings, "Economy Settings", func() -> void:
		if economy != null:
			EditorInterface.edit_resource(economy))
	UI.button(settings, "Save Economy", _save)
	_coins = UI.number(settings, "Default coins", 0, 100000000, 1, 200)
	_reward = UI.number(settings, "Default reward", 0, 100000000, 1, 0)
	_override = UI.number(settings, "Level coins override", -1, 100000000, 1, -1)
	_coins.value_changed.connect(func(value: float) -> void: _edit_economy(&"starting_coins", int(value)))
	_reward.value_changed.connect(func(value: float) -> void: _edit_economy(&"wave_reward", int(value)))
	_override.value_changed.connect(func(value: float) -> void:
		if is_instance_valid(map) and map.data != null:
			UI.edit(plugin, map.data, "Set Starting Coins Override", {&"starting_coins": int(value)}))
	UI.label(self, "Sales refund all paid coins. Production pays once per completed night, before repairs.")
	var row := HFlowContainer.new()
	add_child(row)
	_wave = UI.number(row, "Wave", 1, 1000, 1, 1)
	for name_text: String in ["Build", "Upgrade", "Sell", "Destroy before payout"]:
		_operation.add_item(name_text)
	row.add_child(_operation)
	row.add_child(_slots)
	row.add_child(_upgrades)
	_slots.item_selected.connect(func(_index: int) -> void: _update_upgrades())
	_upgrades.item_selected.connect(func(_index: int) -> void: _update_payback())
	_operation.item_selected.connect(func(_index: int) -> void: _update_upgrades())
	_payback = UI.label(self)
	var actions := HFlowContainer.new()
	add_child(actions)
	_scenario.add_item("Scenario A")
	_scenario.add_item("Scenario B")
	_scenario.item_selected.connect(func(_index: int) -> void: schedule_refresh())
	actions.add_child(_scenario)
	UI.button(actions, "Add Operation", _add_operation)
	UI.button(actions, "Remove Selected", _remove_operation)
	UI.button(actions, "Copy to Other Scenario", _copy)
	_actions.custom_minimum_size.y = 90
	add_child(_actions)
	add_child(_balance)
	_result = UI.label(self)
	plugin.scene_changed.connect(_scene_changed)
	plugin.get_undo_redo().version_changed.connect(schedule_refresh)
	plugin.get_undo_redo().history_changed.connect(schedule_refresh)
	EditorInterface.get_inspector().property_edited.connect(func(_property: String) -> void: schedule_refresh())
	visibility_changed.connect(schedule_refresh)
	_scene_changed(EditorInterface.get_edited_scene_root())


func _scene_changed(root: Node) -> void:
	var next_map := UI.current_map(root)
	if next_map != map:
		_data = [[], []]
	map = next_map
	_set_economy(map.data.economy if map != null and map.data != null else null)


func _set_economy(value: Resource) -> void:
	economy = value as EconomyData
	_picker.edited_resource = economy
	schedule_refresh()


func schedule_refresh() -> void:
	if _refresh_pending or not is_inside_tree() or not is_visible_in_tree():
		return
	_refresh_pending = true
	_refresh.call_deferred()


func _refresh() -> void:
	_refresh_pending = false
	_label.text = "Map: %s" % map.name if is_instance_valid(map) else "Open a map to simulate its economy."
	_coins.editable = economy != null
	_reward.editable = economy != null
	if economy != null:
		_coins.set_value_no_signal(economy.starting_coins)
		_reward.set_value_no_signal(economy.wave_reward)
	_override.editable = is_instance_valid(map) and map.data != null
	if _override.editable:
		_override.set_value_no_signal(map.data.starting_coins)
	var previous := _slot()
	_slots.clear()
	if is_instance_valid(map):
		for slot: BuildingSlot in map.find_children("*", "BuildingSlot", true, false):
			if slot.building == null:
				continue
			_slots.add_item(String(slot.slot_id))
			_slots.set_item_metadata(_slots.item_count - 1, slot)
			if previous == slot:
				_slots.select(_slots.item_count - 1)
	_update_upgrades()
	var active := _scenario.selected
	_actions.clear()
	for action: Dictionary in _data[active]:
		var subtitle := " %s" % action.upgrade if not String(action.upgrade).is_empty() else ""
		_actions.add_item("Wave %d · %s %s%s" % [action.wave, _operation.get_item_text(action.operation), action.slot, subtitle])
	var scenario: Array[Dictionary] = []
	scenario.assign(_data[active])
	var a := Simulation.simulate(map, economy, scenario)
	scenario.assign(_data[1 - active])
	var b := Simulation.simulate(map, economy, scenario)
	var values: Array[Vector3] = []
	var lines := PackedStringArray(["Scenario %s ends with %d, scenario %s with %d." % ["A" if active == 0 else "B", a.ending_balance, "B" if active == 0 else "A", b.ending_balance]])
	for payment: Dictionary in a.rows:
		values.append(Vector3.ONE * float(payment.end))
		lines.append("Wave %d  %d → %d coins\nBuild %d · Upgrade %d · Refund %d · Production %d/%d (lost %d) · Reward %d · Base value %d" % [payment.wave, payment.start, payment.end, payment.build, payment.upgrade, payment.refund, payment.actual, payment.potential, payment.lost, payment.reward, payment.base_value])
		if int(payment.wave) <= b.rows.size():
			var other: Dictionary = b.rows[int(payment.wave) - 1]
			lines.append("Other scenario: %d coins (%+d difference)" % [other.end, other.end - payment.end])
	lines.append_array(a.issues)
	_result.text = "\n".join(lines)
	_balance.show_values("Ending balance by wave", "coins", values)


func _slot() -> BuildingSlot:
	if _slots.selected < 0:
		return null
	return _slots.get_item_metadata(_slots.selected) as BuildingSlot


func _update_upgrades() -> void:
	var slot := _slot()
	var existing: Variant = _upgrades.get_item_metadata(_upgrades.selected) if _upgrades.selected >= 0 else null
	_upgrades.clear()
	if slot != null and slot.building != null and slot.building.upgrades != null:
		for upgrade: UpgradeNodeData in slot.building.upgrades.nodes:
			if upgrade == null:
				continue
			_upgrades.add_item(String(upgrade.id))
			_upgrades.set_item_metadata(_upgrades.item_count - 1, upgrade)
			if existing == upgrade:
				_upgrades.select(_upgrades.item_count - 1)
	_upgrades.visible = _operation.selected == Simulation.Operation.UPGRADE
	_update_payback()


func _update_payback() -> void:
	var slot := _slot()
	_payback.text = ""
	if slot == null or slot.building == null:
		return
	var cost := slot.building.construction_cost
	var empty: Array[StringName] = []
	var production := Simulation.production_change(slot, empty)
	var label_text := "Building"
	if _upgrades.visible and _upgrades.selected >= 0:
		var upgrade := _upgrades.get_item_metadata(_upgrades.selected) as UpgradeNodeData
		var selection: Array[StringName] = []
		var issues := PackedStringArray()
		slot.building.upgrades._collect(upgrade.id, [], selection, issues)
		if not issues.is_empty():
			_payback.text = "Invalid upgrade prerequisites."
			return
		var after := Simulation.production_change(slot, selection)
		selection.erase(upgrade.id)
		production = after - Simulation.production_change(slot, selection)
		cost = upgrade.cost
		label_text = "Marginal upgrade"
	var nights := Simulation.payback(cost, production)
	_payback.text = "%s: %d coins, %d coins/night. Payback without sale: %s." % [label_text, cost, production, "%d nights" % nights if nights >= 0 else "no payback"]


func _add_operation() -> void:
	var slot := _slot()
	if slot == null:
		return
	var upgrade_id := &""
	if _operation.selected == Simulation.Operation.UPGRADE:
		if _upgrades.selected < 0:
			return
		upgrade_id = (_upgrades.get_item_metadata(_upgrades.selected) as UpgradeNodeData).id
	_data[_scenario.selected].append({"wave": int(_wave.value), "operation": _operation.selected, "slot": slot.slot_id, "upgrade": upgrade_id})
	schedule_refresh()


func _remove_operation() -> void:
	var selected := _actions.get_selected_items()
	if not selected.is_empty():
		_data[_scenario.selected].remove_at(selected[0])
		schedule_refresh()


func _copy() -> void:
	_data[1 - _scenario.selected] = _data[_scenario.selected].duplicate(true)
	schedule_refresh()


func _edit_economy(field: StringName, value: int) -> void:
	if economy != null:
		UI.edit(plugin, economy, "Edit Economy", {field: value})


func _assign() -> void:
	if is_instance_valid(map) and map.data != null and economy != null:
		UI.edit(plugin, map.data, "Assign Level Economy", {&"economy": economy})


func _save() -> void:
	if economy == null:
		return
	var path := economy.resource_path.get_slice("::", 0)
	if path.ends_with(".tscn") or path.is_empty():
		EditorInterface.edit_resource(economy)
		_label.text = "Save this resource through the Inspector, or save its containing scene."
		return
	var top := load(path) as Resource
	if top != null:
		_label.text = "Save %s: %s" % [path, error_string(ResourceSaver.save(top, path))]
