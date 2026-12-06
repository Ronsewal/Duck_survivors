@tool
extends EditorPlugin

const Placement = preload("res://addons/designer_toolkit/level_placement.gd")
const Graph = preload("res://addons/designer_toolkit/upgrade_graph.gd")
const Assignments = preload("res://addons/designer_toolkit/perk_assignments.gd")
const SOURCE := "res://scenes/maps/core_map.tscn"
var failures := 0
var checks := 0


func _enter_tree() -> void:
	if "--probe-toolkit" in OS.get_cmdline_user_args():
		_run.call_deferred()


func check(ok: bool, message: String) -> void:
	checks += 1
	print("TOOLKIT ", "PASS " if ok else "FAIL ", message)
	if not ok:
		failures += 1


func _run() -> void:
	for i in 1000:
		await get_tree().process_frame
		var root := EditorInterface.get_edited_scene_root()
		if root != null and root.scene_file_path == SOURCE and not EditorInterface.get_resource_filesystem().is_scanning():
			break
	var dock := EditorInterface.get_base_control().find_child("DesignerToolkit", true, false)
	check(dock != null, "Designer Toolkit dock loaded")
	if dock == null:
		_finish()
		return
	# Use the actual dock selector and editor plugin so history and ownership are real.
	var panel = _panel(dock, "Level Editor")
	if panel == null:
		_finish()
		return
	var destination := "res://scenes/maps/probe_%d.tscn" % Time.get_ticks_usec()
	panel.duplicate_source = SOURCE
	panel._file_selected(destination)
	check(FileAccess.file_exists(destination), "Duplicate the Outpost map")
	for i in 300:
		await get_tree().process_frame
		var root := EditorInterface.get_edited_scene_root()
		if root != null and root.scene_file_path == destination:
			break
	var map := EditorInterface.get_edited_scene_root() as LevelMap
	check(map != null and map.scene_file_path == destination, "Open the independently editable map in 2D")
	if map == null:
		_finish()
		return
	await _canvas_click(panel, map)
	panel.snap.value = 32
	panel.angle.value = 35
	panel.tools.select(Placement.Tool.SLOT)
	panel.picker.edited_resource = preload("res://data/buildings/barricade.tres")
	panel.place_at(Vector2(449, 1661))
	var slot := EditorInterface.get_selection().get_selected_nodes()[0] as BuildingSlot
	check(slot != null and slot.position == Vector2(448, 1664) and is_equal_approx(slot.rotation_degrees, 35), "Place a snapped rotated barricade with the dock")
	if slot == null:
		_finish()
		return
	var manager := get_undo_redo()
	var history := manager.get_history_undo_redo(manager.get_object_history_id(map))
	check(history.undo() and not slot.is_inside_tree(), "Undo removes the slot")
	check(history.redo() and slot.owner == map and slot.is_inside_tree(), "Redo restores scene ownership")
	panel.tools.select(Placement.Tool.POINT)
	panel._tool_changed(Placement.Tool.POINT)
	panel.group.text = "probe_attack"
	panel.place_at(Vector2(448, 1960))
	check(panel._validate(), "Validate the new base and spawn region")
	panel.preview.button_pressed = true
	panel._refresh()
	check(not panel.overlay.routes.is_empty() and not panel.overlay.blocked_rows.is_empty(), "Preview uses the edited scene's navigation grid and routes")
	check(panel._save(), "Save edited map")
	var packed := ResourceLoader.load(destination, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
	var reopened := packed.instantiate() as LevelMap
	var saved_slot := reopened.get_node(map.get_path_to(slot)) as BuildingSlot
	check(saved_slot.building.id == &"barricade" and is_equal_approx(saved_slot.rotation_degrees, 35), "Saved map reopens with the assigned type and rotation")
	reopened.free()
	panel._play()
	for frame in 120:
		if EditorInterface.is_playing_scene():
			break
		await get_tree().process_frame
	check(EditorInterface.is_playing_scene() and FileAccess.file_exists("res://.godot/designer_toolkit_level_play.tscn"), "Play Level starts the selected map from the editor")
	if EditorInterface.is_playing_scene():
		EditorInterface.stop_playing_scene()
	var variants := {}
	for pair: Array in [["Enemy Editor", "res://data/enemies/walker.tres"], ["Ability Editor", "res://data/abilities/pistol.tres"], ["Building Editor", "res://data/buildings/armory.tres"], ["Perk Editor", "res://data/perks/damage_training.tres"]]:
		var page = _panel(dock, pair[0])
		if page != null:
			page._select(load(pair[1]))
			check(page.fields.get_tab_count() > 1 and page._validate(), "%s loads and validates real data" % pair[0])
			page._duplicate()
			var variant: GameData = page.selected
			variant.display_name = "Probe " + String(variant.id)
			if pair[0] == "Building Editor":
				var source_tree: UpgradeTree = variant.upgrades
				for button: Button in page.find_children("*", "Button", true, false):
					if button.text == "Make local copy":
						button.pressed.emit()
						break
				await get_tree().process_frame
				check(variant.upgrades != source_tree and variant.upgrades.is_built_in(), "Copied building can edit its own upgrade tree")
				_graph(page, manager)
				_assignments(page, manager)
			var path := "res://data/%s.tres" % variant.id
			page._save_to(path)
			variants[pair[0]] = variant
			check(FileAccess.file_exists(path), "Persist a new configuration from %s" % pair[0])
			if pair[0] == "Building Editor":
				var saved := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as BuildingData
				check(saved.upgrades.nodes.size() == 4 and saved.upgrades.nodes.back().prerequisites.size() == 1, "New graph node and its link persist in the copied building")
	var wave = _panel(dock, "Wave Editor")
	wave._new_sequence()
	wave._add_wave()
	wave._add_event()
	var event: SpawnEvent = wave._event()
	event.enemy = variants["Enemy Editor"]
	event.spawn_group = &"probe_attack"
	event.count = 3
	event.max_total_count = 20
	wave._edit_window(event, 0, 10)
	var sequence: WaveSequenceData = wave.sequence
	wave._save_to("res://data/%s.tres" % sequence.id)
	wave._assign()
	map.data.starting_ability = variants["Ability Editor"]
	slot.building = variants["Building Editor"]
	check(panel._validate() and panel._save(), "Save copied map with the new enemy, ability, building and sequence")
	var refreshed: LevelMap = ResourceLoader.load(destination, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE_DEEP).instantiate()
	var reopened_event := refreshed.data.wave_sequence.waves[0].events[0]
	check(reopened_event.enemy.id == event.enemy.id and reopened_event.planned_count() == 18 and refreshed.data.starting_ability.id == map.data.starting_ability.id, "Reopen the authored map and inclusive interval with the new ability and enemy")
	refreshed.free()
	for title: String in ["Player Editor", "Economy Editor"]:
		_panel(dock, title)
	var csv = _panel(dock, "Balance CSV")
	var patch := "res://.godot/probe_balance.csv"
	var file := FileAccess.open(patch, FileAccess.WRITE)
	file.store_csv_line(PackedStringArray(["schema","type","id","field","value"]))
	file.store_csv_line(PackedStringArray(["1","EnemyData",event.enemy.id,"max_health","73.5"]))
	file.close()
	csv._preview(patch)
	check(not csv.apply_changes.disabled and event.enemy.max_health != 73.5, "Preview a balance edit to the newly authored enemy")
	csv.apply_changes.pressed.emit()
	check(event.enemy.max_health == 73.5 and ResourceLoader.load(event.enemy.resource_path, "", ResourceLoader.CACHE_MODE_IGNORE).max_health == 73.5, "Confirm CSV and reopen the enemy with the new balance")
	_finish()


func _panel(dock: Node, title: String) -> Control:
	(dock as EditorDock).make_visible()
	var column := dock.find_child("ToolkitPages", true, false)
	var selector := column.get_child(0) as OptionButton
	var pages := column.get_child(1) as TabContainer
	for index in selector.item_count:
		if selector.get_item_text(index) == title:
			selector.select(index)
			selector.item_selected.emit(index)
			check(pages.current_tab == index, "Open %s" % title)
			return pages.get_child(index).get_child(0)
	check(false, "Find %s" % title)
	return null


func _canvas_click(panel: Control, map: LevelMap) -> void:
	panel.tools.select(Placement.Tool.DECORATION)
	panel._tool_changed(Placement.Tool.DECORATION)
	panel.place_button.button_pressed = true
	EditorInterface.edit_node(map)
	await get_tree().process_frame
	var viewport := EditorInterface.get_editor_viewport_2d()
	var container := viewport.get_parent() as Control
	var window := container.get_window()
	var local := container.size / 2
	var expected: Vector2 = map.get_global_transform_with_canvas().affine_inverse() * local
	var position := container.get_global_transform_with_canvas() * local
	for pressed: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = position
		event.global_position = position
		event.pressed = pressed
		event.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
		window.push_input(event, true)
		await get_tree().process_frame
	var decorations := map.find_children("Decoration*", "Sprite2D", true, false)
	check(decorations.size() == 1 and map.to_local(decorations[0].global_position).distance_to(expected) < 3, "A click in the 2D viewport places the decoration under the pointer")
	if decorations.size() == 1:
		get_undo_redo().get_history_undo_redo(get_undo_redo().get_object_history_id(map)).undo()
		await get_tree().process_frame
	panel.place_button.button_pressed = false


func _graph(page: Control, manager: EditorUndoRedoManager) -> void:
	var graph: Graph
	for child in page.find_children("*", "VBoxContainer", true, false):
		if child is Graph and not child.is_queued_for_deletion():
			graph = child
	if graph == null:
		check(false, "Open upgrade graph")
		return
	var tree := graph.tree_data
	var before := tree.nodes.size()
	graph._action("Add node")
	check(tree.nodes.size() == before + 1, "Create independent upgrade")
	graph._edge(&"Upgrade0", 0, StringName("Upgrade%d" % before), 0, true)
	var added := tree.nodes.back() as UpgradeNodeData
	check(tree.nodes[0].id in added.prerequisites, "Connect a prerequisite")
	graph._edge(StringName("Upgrade%d" % before), 0, &"Upgrade0", 0, true)
	check(added.id not in tree.nodes[0].prerequisites, "Reject a cycle before committing")
	graph.selected = added
	graph._action("Remove selected")
	check(tree.nodes.size() == before, "Remove selected graph node")
	var history := manager.get_history_undo_redo(manager.get_object_history_id(tree))
	check(history.undo() and tree.get_node_data(added.id) == added, "Undo restores deleted upgrade and prerequisites")


func _assignments(page: Control, manager: EditorUndoRedoManager) -> void:
	var form: Assignments
	for child in page.find_children("*", "VBoxContainer", true, false):
		if child is Assignments and not child.is_queued_for_deletion():
			form = child
	if form == null:
		check(false, "Open perk assignments")
		return
	var data := form.building
	var before := data.perk_assignments.size()
	form.perk_picker.edited_resource = preload("res://data/perks/damage_training.tres")
	form.amount.value = 6
	form._action("Add")
	check(data.perk_assignments.size() == before + 1 and data.perk_assignments.back().value == 6, "Assign independent perk strength")
	var history := manager.get_history_undo_redo(manager.get_object_history_id(data))
	check(history.undo() and data.perk_assignments.size() == before, "Undo perk assignment")


func _finish() -> void:
	print("TOOLKIT RESULT: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)
