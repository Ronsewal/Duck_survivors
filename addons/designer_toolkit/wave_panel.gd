@tool
extends VBoxContainer

const UI = preload("res://addons/designer_toolkit/designer_controls.gd")
const Library = preload("res://addons/designer_toolkit/resource_library.gd")
const Timeline = preload("res://addons/designer_toolkit/wave_timeline.gd")
const Chart = preload("res://addons/designer_toolkit/designer_chart.gd")
const Analysis = preload("res://addons/designer_toolkit/wave_analysis.gd")
const Directions = preload("res://addons/designer_toolkit/wave_direction_preview.gd")
const Copies = preload("res://addons/designer_toolkit/wave_copy.gd")

var plugin: EditorPlugin
var map: LevelMap
var sequence: WaveSequenceData
var wave_index := 0
var event_index := -1
var _library := Library.new()
var _sequence_picker: EditorResourcePicker
var _waves := OptionButton.new()
var _groups := OptionButton.new()
var _timeline := Timeline.new()
var _directions := Directions.new()
var _events := OptionButton.new()
var _event_controls := VBoxContainer.new()
var _schedule: Array[SpinBox] = []
var _status: Label
var _details: Label
var _source: Label
var _issues: Label
var _collection: SpinBox
var _spawn_chart := Chart.new()
var _hp_chart := Chart.new()
var _sequence_chart := Chart.new()
var _first: SpinBox
var _last: SpinBox
var _seed: SpinBox
var _coins: SpinBox
var _level: SpinBox
var _time_scale: SpinBox
var _abilities := LineEdit.new()
var _base := LineEdit.new()
var _save_dialog := EditorFileDialog.new()
var _refresh_pending := false


func _ready() -> void:
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_source = UI.label(self)
	_sequence_picker = UI.picker(self, "WaveSequenceData")
	_sequence_picker.resource_changed.connect(_select_sequence)
	var top := HFlowContainer.new()
	add_child(top)
	UI.button(top, "New Sequence", _new_sequence)
	UI.button(top, "Duplicate Sequence", _duplicate_sequence)
	UI.button(top, "Use on Map", _assign)
	UI.button(top, "Save Sequence", _save)
	add_child(_waves)
	_waves.item_selected.connect(_choose_wave)
	var wave_actions := HFlowContainer.new()
	add_child(wave_actions)
	UI.button(wave_actions, "Add Wave", _add_wave)
	UI.button(wave_actions, "Duplicate", _duplicate_wave)
	UI.button(wave_actions, "Up", _move_wave.bind(-1))
	UI.button(wave_actions, "Down", _move_wave.bind(1))
	UI.button(wave_actions, "Remove", _remove_wave)
	UI.button(wave_actions, "Wave Settings", func() -> void: _inspect(_wave()))
	add_child(_timeline)
	_timeline.selected.connect(_choose_event)
	_timeline.edited.connect(_edit_window)
	add_child(_events)
	_events.item_selected.connect(_choose_event)
	var event_actions := HFlowContainer.new()
	add_child(event_actions)
	UI.button(event_actions, "Add Event", _add_event)
	UI.button(event_actions, "Duplicate Event", _duplicate_event)
	UI.button(event_actions, "Remove Event", _remove_event)
	UI.button(event_actions, "Event Settings", func() -> void: _inspect(_event()))
	add_child(_event_controls)
	_event_controls.add_child(_groups)
	_groups.item_selected.connect(_choose_group)
	var schedule := HFlowContainer.new()
	_event_controls.add_child(schedule)
	for index: int in 4:
		var fields: Array[StringName] = [&"start_time", &"end_time", &"interval", &"count"]
		var box := UI.number(schedule, ["Start (s)", "End (s)", "Interval (s)", "Count"][index], 0 if index <= 1 else (0.01 if index == 2 else 1), 36000, 1 if index == 3 else 0.01, 1)
		box.value_changed.connect(_edit_schedule.bind(fields[index]))
		_schedule.append(box)
	var xp := HFlowContainer.new()
	add_child(xp)
	_collection = UI.number(xp, "XP pickup %", 0, 100, 1, 75)
	_collection.value_changed.connect(func(_value: float) -> void: schedule_refresh())
	_details = UI.label(self)
	add_child(_directions)
	add_child(_spawn_chart)
	add_child(_hp_chart)
	add_child(_sequence_chart)
	_issues = UI.label(self)
	var play := HFlowContainer.new()
	add_child(play)
	_first = UI.number(play, "First wave", 1, 1000, 1, 1)
	_last = UI.number(play, "Last wave", 1, 1000, 1, 1)
	_seed = UI.number(play, "Seed", -2147483648, 2147483647, 1, 1)
	_coins = UI.number(play, "Coins (-1 uses level)", -1, 100000000, 1, -1)
	_level = UI.number(play, "Player level", 1, 1000, 1, 1)
	_time_scale = UI.number(play, "Time scale", 0.25, 4, 0.25, 1)
	_abilities.placeholder_text = "Ability IDs and ranks (pistol=2)"
	_base.placeholder_text = "Built slot IDs and upgrades (farm=upgrade+upgrade)"
	add_child(_abilities)
	add_child(_base)
	var play_buttons := HFlowContainer.new()
	add_child(play_buttons)
	UI.button(play_buttons, "Play Selected Wave", _play_selected)
	UI.button(play_buttons, "Play Wave Range", func() -> void: _play(int(_first.value), int(_last.value)))
	_status = UI.label(self)
	_save_dialog.access = EditorFileDialog.ACCESS_RESOURCES
	_save_dialog.file_mode = EditorFileDialog.FILE_MODE_SAVE_FILE
	_save_dialog.add_filter("*.tres", "Wave Sequence")
	_save_dialog.file_selected.connect(_save_to)
	add_child(_save_dialog)
	plugin.scene_changed.connect(_scene_changed)
	plugin.get_undo_redo().version_changed.connect(schedule_refresh)
	plugin.get_undo_redo().history_changed.connect(schedule_refresh)
	EditorInterface.get_inspector().property_edited.connect(func(_property: String) -> void: schedule_refresh())
	visibility_changed.connect(schedule_refresh)
	_scene_changed(EditorInterface.get_edited_scene_root())


func _scene_changed(root: Node) -> void:
	map = UI.current_map(root)
	if map != null and map.data != null:
		_select_sequence(map.data.wave_sequence)
	else:
		schedule_refresh()


func _select_sequence(value: Resource) -> void:
	sequence = value as WaveSequenceData
	_sequence_picker.edited_resource = sequence
	wave_index = 0
	event_index = -1
	schedule_refresh()


func schedule_refresh() -> void:
	if _refresh_pending or not is_inside_tree() or not is_visible_in_tree():
		return
	_refresh_pending = true
	_refresh.call_deferred()


func _refresh() -> void:
	_refresh_pending = false
	_source.text = "Map: %s" % map.name if is_instance_valid(map) else "Open a map to choose and validate its spawn groups."
	_waves.clear()
	if sequence != null:
		wave_index = clampi(wave_index, 0, maxi(0, sequence.waves.size() - 1))
		for index: int in sequence.waves.size():
			var entry := sequence.waves[index]
			_waves.add_item("%d  %s" % [index + 1, _display_name(entry)])
			if index == wave_index:
				_waves.select(index)
	var current := _wave()
	_events.clear()
	if current != null:
		for event: SpawnEvent in current.events:
			_events.add_item(_display_name(event))
		if event_index >= 0 and event_index < _events.item_count:
			_events.select(event_index)
		else:
			_events.select(-1)
	_timeline.display(current, event_index)
	_update_event_controls()
	_update_analytics(current)


func _update_event_controls() -> void:
	var event := _event()
	_event_controls.visible = event != null
	_directions.display(map, _wave(), event.spawn_group if event != null else &"")
	if event == null:
		return
	_groups.clear()
	var groups: Array[StringName] = [event.spawn_group]
	if is_instance_valid(map):
		for region: SpawnRegion in map.find_children("*", "SpawnRegion", true, false):
			if region.spawn_group not in groups:
				groups.append(region.spawn_group)
	for group: StringName in groups:
		_groups.add_item("Group · %s" % group)
		_groups.set_item_metadata(_groups.item_count - 1, group)
	_schedule[0].set_value_no_signal(event.start_time)
	_schedule[1].set_value_no_signal(event.end_time)
	_schedule[2].set_value_no_signal(event.interval)
	_schedule[3].set_value_no_signal(event.count)


func _update_analytics(current: WaveData) -> void:
	var spawn_values: Array[Vector3] = []
	var hp_values: Array[Vector3] = []
	var wave_values: Array[Vector3] = []
	var accumulated_xp := Vector3.ZERO
	if sequence != null:
		for index: int in sequence.waves.size():
			var wave := sequence.waves[index]
			var analysis := Analysis.analyze(wave)
			wave_values.append(analysis.totals[&"hp"])
			if index <= wave_index:
				accumulated_xp += analysis.totals[&"xp"]
			if wave == current and index == wave_index:
				for bucket: Dictionary in analysis.buckets:
					var width: float = wave.spawn_duration / analysis.buckets.size()
					spawn_values.append(bucket.count / width)
					hp_values.append(bucket.hp / width)
				_update_metrics(analysis, accumulated_xp)
	_spawn_chart.show_values("Spawn rate over scheduled window", "units/s", spawn_values)
	_hp_chart.show_values("HP entering over scheduled window", "HP/s", hp_values)
	_sequence_chart.show_values("Total HP by wave", "HP", wave_values, wave_index)
	_issues.text = "\n".join(Analysis.validate_in_map(current, map))
	if current == null:
		_details.text = "Select a wave sequence, or make a new one."


func _update_metrics(analysis: Dictionary, xp: Vector3) -> void:
	var totals: Dictionary = analysis.totals
	var lines := PackedStringArray([
		"Enemies %s  ·  HP %s  ·  HP/s %s" % [_range_label(totals[&"count"]), _range_label(totals[&"hp"]), _range_label(analysis.get("hp_per_second", Vector3.ZERO))],
		"XP %s  ·  Potential DPS %s" % [_range_label(totals[&"xp"]), _range_label(totals[&"dps"])],
	])
	var selected_player := map.data.player if is_instance_valid(map) and map.data != null else null
	if selected_player != null:
		var estimate := Analysis.forecast(selected_player, xp, _collection.value / 100.0)
		lines.append("Level after wave %d: %d–%d (estimate %d)" % [wave_index + 1, estimate.x, estimate.z, estimate.y])
	var groups := PackedStringArray()
	for group: StringName in analysis.groups:
		groups.append("%s %s" % [group, _range_label(analysis.groups[group])])
	if not groups.is_empty():
		lines.append("Directions: %s" % ", ".join(groups))
	var composition := PackedStringArray()
	for enemy: StringName in analysis.composition:
		composition.append("%s %.1f" % [enemy, analysis.composition[enemy]])
	if not composition.is_empty():
		lines.append("Composition if triggered: %s" % ", ".join(composition))
	lines.append("Ranges allow optional triggers and loot. Estimates use nominal trigger and batch times. Alive cap, placement and delay can shift actual spawns.")
	_details.text = "\n".join(lines)


func _range_label(value: Vector3) -> String:
	return "%.1f" % value.y if is_equal_approx(value.x, value.z) else "%.1f–%.1f (%.1f)" % [value.x, value.z, value.y]


func _display_name(value: GameData) -> String:
	if value == null:
		return "Missing resource"
	return value.display_name if not value.display_name.is_empty() else String(value.id)


func _choose_wave(index: int) -> void:
	wave_index = index
	event_index = -1
	schedule_refresh()


func _choose_event(index: int) -> void:
	event_index = index
	_timeline.selection = index
	_timeline.queue_redraw()
	_events.select(index)
	_update_event_controls()


func _choose_group(index: int) -> void:
	var event := _event()
	if event != null:
		UI.edit(plugin, event, "Set Spawn Group", {&"spawn_group": _groups.get_item_metadata(index)})


func _edit_window(event: SpawnEvent, start: float, end: float) -> void:
	UI.edit(plugin, event, "Move Spawn Window", {&"start_time": start, &"end_time": end})


func _edit_schedule(value: float, field: StringName) -> void:
	var event := _event()
	if event != null:
		UI.edit(plugin, event, "Edit Spawn Schedule", {field: int(value) if field == &"count" else value})


func _wave() -> WaveData:
	return sequence.waves[wave_index] if sequence != null and wave_index >= 0 and wave_index < sequence.waves.size() else null


func _event() -> SpawnEvent:
	var wave := _wave()
	return wave.events[event_index] if wave != null and event_index >= 0 and event_index < wave.events.size() else null


func _inspect(value: Resource) -> void:
	if value != null:
		EditorInterface.edit_resource(value)


func _new_sequence() -> void:
	_library.refresh()
	var value := WaveSequenceData.new()
	value.id = _library.suggest_id(&"wave_sequence")
	_select_sequence(value)
	_inspect(value)


func _duplicate_sequence() -> void:
	if sequence == null:
		return
	_library.refresh()
	var value := Copies.duplicate_sequence(sequence, _library.suggest_id(StringName("%s_copy" % sequence.id)))
	_select_sequence(value)
	_inspect(value)


func _assign() -> void:
	if not is_instance_valid(map) or map.data == null or sequence == null:
		_status.text = "Open a LevelMap with LevelData and choose a sequence."
		return
	UI.edit(plugin, map.data, "Assign Wave Sequence", {&"wave_sequence": sequence})
	_status.text = "Assigned %s. Save Level Settings and the map to retain this assignment." % sequence.id


func _add_wave() -> void:
	if sequence == null:
		return
	var wave := WaveData.new()
	wave.id = _id(&"wave", sequence.waves)
	_append_wave(wave)


func _duplicate_wave() -> void:
	var wave := _wave()
	if wave == null:
		return
	var id := _id(StringName("%s_copy" % wave.id), sequence.waves)
	var copy := Copies.duplicate_wave(wave, id, _library.suggest_id)
	_append_wave(copy)


func _append_wave(wave: WaveData) -> void:
	var entries := sequence.waves.duplicate()
	entries.append(wave)
	wave_index = entries.size() - 1
	event_index = -1
	UI.edit(plugin, sequence, "Add Wave", {&"waves": entries})
	_inspect(wave)


func _move_wave(direction: int) -> void:
	if _wave() == null or wave_index + direction < 0 or wave_index + direction >= sequence.waves.size():
		return
	var entries := sequence.waves.duplicate()
	var wave := entries.pop_at(wave_index) as WaveData
	wave_index += direction
	entries.insert(wave_index, wave)
	UI.edit(plugin, sequence, "Reorder Waves", {&"waves": entries})


func _remove_wave() -> void:
	if _wave() == null:
		return
	var entries := sequence.waves.duplicate()
	entries.remove_at(wave_index)
	event_index = -1
	UI.edit(plugin, sequence, "Remove Wave", {&"waves": entries})


func _add_event() -> void:
	var wave := _wave()
	if wave == null:
		return
	var event := SpawnEvent.new()
	event.id = _id(StringName("%s_spawn" % wave.id), wave.events)
	event.end_time = wave.spawn_duration
	if is_instance_valid(map):
		for region: SpawnRegion in map.find_children("*", "SpawnRegion", true, false):
			event.spawn_group = region.spawn_group
			break
	_append_event(wave, event)


func _duplicate_event() -> void:
	var event := _event()
	if event == null:
		return
	var wave := _wave()
	var copy := Copies.duplicate_event(event, _id(StringName("%s_copy" % event.id), wave.events))
	_append_event(wave, copy)


func _append_event(wave: WaveData, event: SpawnEvent) -> void:
	var entries := wave.events.duplicate()
	entries.append(event)
	event_index = entries.size() - 1
	UI.edit(plugin, wave, "Add Spawn Event", {&"events": entries})
	_inspect(event)


func _remove_event() -> void:
	if _event() == null:
		return
	var wave := _wave()
	var entries := wave.events.duplicate()
	entries.remove_at(event_index)
	event_index = -1
	UI.edit(plugin, wave, "Remove Spawn Event", {&"events": entries})


func _id(base: StringName, entries: Array) -> StringName:
	_library.refresh()
	var candidate := _library.suggest_id(base)
	var used: Array[StringName] = []
	for entry: GameData in entries:
		if entry != null:
			used.append(entry.id)
	var suffix := 2
	while candidate in used:
		candidate = _library.suggest_id(StringName("%s_%d" % [base, suffix]))
		suffix += 1
	return candidate


func _save() -> void:
	if sequence == null:
		return
	if sequence.resource_path.contains("::"):
		EditorInterface.save_scene()
		_status.text = "Saved the scene containing %s." % sequence.id
	elif not sequence.resource_path.is_empty():
		_save_to(sequence.resource_path)
	else:
		_save_dialog.current_dir = "res://data/waves"
		_save_dialog.current_file = "%s.tres" % sequence.id
		_save_dialog.popup_file_dialog()


func _save_to(path: String) -> void:
	if sequence == null:
		return
	var result := _library.save(sequence, path)
	if result == OK:
		for wave: WaveData in sequence.waves:
			if wave == null:
				continue
			for event: SpawnEvent in wave.events:
				if event != null and _standalone(event):
					result = ResourceSaver.save(event)
					if result != OK:
						break
			if result == OK and _standalone(wave):
				result = ResourceSaver.save(wave)
			if result != OK:
				break
	_status.text = "Saved %s" % path if result == OK else error_string(result)


func _standalone(resource: Resource) -> bool:
	return resource.resource_path.begins_with("res://") and not resource.resource_path.contains("::")


func _play_selected() -> void:
	_play(wave_index + 1, wave_index + 1)


func _play(first_wave: int, last_wave: int) -> void:
	if sequence == null:
		return
	if first_wave > last_wave or last_wave > sequence.waves.size():
		_status.text = "Choose a wave range within this sequence."
		return
	_library.refresh()
	var build := {}
	var base := {}
	for assignment: String in _abilities.text.split(",", false):
		var pair := assignment.strip_edges().split("=", true, 1)
		var ability: AbilityData
		for entry: AbilityData in _library.list_resources("AbilityData", pair[0].strip_edges()):
			if entry.id == StringName(pair[0].strip_edges()):
				ability = entry
				break
		if ability == null or pair.size() != 2 or not pair[1].strip_edges().is_valid_int():
			_status.text = "Invalid ability rank: %s" % assignment
			return
		build[ability] = pair[1].to_int()
	for assignment: String in _base.text.split(",", false):
		var pair := assignment.strip_edges().split("=", true, 1)
		var upgrades: Array[StringName] = []
		if pair.size() == 2:
			for upgrade: String in pair[1].split("+", false):
				upgrades.append(StringName(upgrade.strip_edges()))
		base[StringName(pair[0].strip_edges())] = upgrades
	var options := {"sequence": sequence, "wave_first": first_wave, "wave_last": last_wave,
		"seed": int(_seed.value), "player_level": int(_level.value), "time_scale": _time_scale.value,
		"build": build, "base": base}
	if _coins.value >= 0:
		options["starting_coins"] = int(_coins.value)
	var error := UI.play(map, options)
	_status.text = "Running waves %d–%d" % [first_wave, last_wave] if error.is_empty() else error
