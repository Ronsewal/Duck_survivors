@tool
extends VBoxContainer

var building: BuildingData
var fixed_perk: PerkData
var history: EditorUndoRedoManager
var target: GameData
var owner_choice := OptionButton.new()
var perk_picker := EditorResourcePicker.new()
var amount := SpinBox.new()
var entries := ItemList.new()
var status := Label.new()


func _ready() -> void:
	add_child(owner_choice)
	owner_choice.item_selected.connect(_choose_target)
	perk_picker.base_type = "PerkData"
	perk_picker.edited_resource = fixed_perk
	perk_picker.editable = fixed_perk == null
	add_child(perk_picker)
	amount.prefix = "Value"
	amount.min_value = -1000000
	amount.max_value = 1000000
	amount.step = 0.001
	amount.value = fixed_perk.value if fixed_perk != null else 1.0
	add_child(amount)
	entries.custom_minimum_size.y = 100
	entries.item_selected.connect(_pick)
	add_child(entries)
	var row := HFlowContainer.new()
	add_child(row)
	for action: String in ["Add", "Replace", "Remove", "Save source"]:
		var button := Button.new()
		button.text = action
		row.add_child(button)
		button.pressed.connect(_action.bind(action))
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(status)
	history.version_changed.connect(_refresh, CONNECT_DEFERRED)
	set_building(building)


func set_building(value: BuildingData) -> void:
	building = value
	owner_choice.clear()
	target = building
	if building != null:
		owner_choice.add_item("Building · %s" % building.id)
		owner_choice.set_item_metadata(0, building)
		if building.upgrades != null:
			for node in building.upgrades.nodes:
				if node != null:
					owner_choice.add_item("Upgrade · %s" % node.id)
					owner_choice.set_item_metadata(owner_choice.item_count - 1, node)
	_refresh()


func _choose_target(index: int) -> void:
	target = owner_choice.get_item_metadata(index)
	_refresh()


func _refresh() -> void:
	entries.clear()
	if target == null:
		return
	for assignment: PerkAssignment in target.get("perk_assignments"):
		if assignment == null or assignment.perk == null:
			entries.add_item("Missing perk")
		else:
			entries.add_item("%s · %s" % [assignment.perk.id, assignment.value])
	for legacy: PerkData in target.get("perks"):
		entries.add_item("%s · default" % (String(legacy.id) if legacy != null else "Missing perk"))


func _pick(index: int) -> void:
	var assignments: Array = target.get("perk_assignments")
	var perk: PerkData
	if index < assignments.size():
		var assignment := assignments[index] as PerkAssignment
		if assignment != null:
			perk = assignment.perk
			amount.value = assignment.value
	else:
		perk = target.get("perks")[index - assignments.size()]
		if perk != null:
			amount.value = perk.value
	if fixed_perk == null:
		perk_picker.edited_resource = perk


func _action(action: String) -> void:
	if target == null:
		status.text = "Select a building or upgrade."
		return
	if action == "Save source":
		var path := target.resource_path.get_slice("::", 0)
		if path.is_empty():
			path = building.resource_path if target == building or building.upgrades.is_built_in() else building.upgrades.resource_path
		if path.is_empty():
			status.text = "Save the new building first."
			return
		var root := ResourceLoader.load(path) as GameData
		var problems := DataCatalog.validate([building])
		if not problems.is_empty():
			status.text = "\n".join(problems)
			return
		status.text = error_string(ResourceSaver.save(root, path))
		return
	var assigned: Array = target.get("perk_assignments").duplicate()
	var legacy: Array = target.get("perks").duplicate()
	var next := PerkAssignment.new()
	next.perk = perk_picker.edited_resource as PerkData
	next.value = amount.value
	if action != "Remove" and not next.validate().is_empty():
		status.text = "\n".join(next.validate())
		return
	if action != "Add":
		if entries.get_selected_items().is_empty():
			status.text = "Select the assignment to change."
			return
		var index := entries.get_selected_items()[0]
		if index < assigned.size():
			if action == "Replace":
				assigned[index] = next
			else:
				assigned.remove_at(index)
		else:
			legacy.remove_at(index - assigned.size())
			if action == "Replace":
				assigned.append(next)
	else:
		assigned.append(next)
	history.create_action("%s perk assignment" % action, UndoRedo.MERGE_DISABLE, target)
	for field: String in ["perk_assignments", "perks"]:
		history.add_undo_property(target, field, target.get(field))
	history.add_do_property(target, "perk_assignments", assigned)
	history.add_do_property(target, "perks", legacy)
	history.add_do_method(target, "emit_changed")
	history.add_undo_method(target, "emit_changed")
	history.commit_action()
	status.text = "Perks activate on a built source with the Perk module."
	_refresh()
