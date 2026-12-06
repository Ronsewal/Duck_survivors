@tool
extends VBoxContainer

const Placement = preload("res://addons/designer_toolkit/level_placement.gd")
const Validation = preload("res://addons/designer_toolkit/level_validation.gd")
const Overlay = preload("res://addons/designer_toolkit/level_overlay.gd")
const MapCopy = preload("res://addons/designer_toolkit/map_copy.gd")
const LevelPlay = preload("res://addons/designer_toolkit/level_play.gd")
const TEMPLATE := "res://scenes/maps/core_map.tscn"

var plugin: EditorPlugin
var map: LevelMap
var overlay := Overlay.new()
var preview := CheckButton.new()
var tools := OptionButton.new()
var picker := EditorResourcePicker.new()
var group := LineEdit.new()
var snap := SpinBox.new()
var angle := SpinBox.new()
var status := Label.new()
var place_button := Button.new()
var map_controls := VBoxContainer.new()
var dialog := EditorFileDialog.new()
var duplicate_source := ""
var refresh_pending := false


func _ready() -> void:
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	var files := HFlowContainer.new()
	add_child(files)
	_button(files, "Open Template", func() -> void: EditorInterface.open_scene_from_path(TEMPLATE))
	_button(files, "Open Map", _open_dialog)
	add_child(map_controls)
	var commands := HFlowContainer.new()
	map_controls.add_child(commands)
	_button(commands, "Duplicate Map", _copy_dialog)
	_button(commands, "Level Settings", func() -> void: EditorInterface.edit_resource(map.data))
	_button(commands, "Select Ground", _select_ground)
	for label: String in Placement.LABELS:
		tools.add_item(label)
	map_controls.add_child(tools)
	tools.item_selected.connect(_tool_changed)
	picker.base_type = "BuildingData"
	picker.edited_resource = preload("res://data/buildings/turret.tres")
	map_controls.add_child(picker)
	group.placeholder_text = "Spawn group"
	group.text = "north"
	map_controls.add_child(group)
	var placement_options := HFlowContainer.new()
	map_controls.add_child(placement_options)
	_number(placement_options, snap, "Snap", " px", 0, 1024)
	_number(placement_options, angle, "Angle", "°", -360, 360)
	place_button.text = "Place in 2D"
	place_button.toggle_mode = true
	place_button.toggled.connect(func(active: bool) -> void:
		if active:
			EditorInterface.set_main_screen_editor("2D")
			status.text = "Click the map to place. Esc or right-click cancels.")
	map_controls.add_child(place_button)
	preview.text = "Navigation and ranges"
	map_controls.add_child(preview)
	preview.toggled.connect(func(_active: bool) -> void: schedule_refresh())
	var actions := HFlowContainer.new()
	map_controls.add_child(actions)
	_button(actions, "Validate Level", _validate)
	_button(actions, "Save Map", _save)
	_button(actions, "Play Level", _play)
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(status)
	dialog.access = EditorFileDialog.ACCESS_RESOURCES
	dialog.add_filter("*.tscn", "Map scene")
	dialog.file_selected.connect(_file_selected)
	add_child(dialog)
	plugin.scene_changed.connect(_scene_changed)
	plugin.get_undo_redo().version_changed.connect(schedule_refresh)
	plugin.get_undo_redo().history_changed.connect(schedule_refresh)
	visibility_changed.connect(_visibility_changed)
	_tool_changed(tools.selected)
	_scene_changed(EditorInterface.get_edited_scene_root())


func _number(row: Control, box: SpinBox, title: String, suffix: String, low: float, high: float) -> void:
	var label := Label.new()
	label.text = title
	row.add_child(label)
	box.min_value = low
	box.max_value = high
	box.suffix = suffix
	row.add_child(box)


func _button(row: Control, title: String, callback: Callable) -> void:
	var button := Button.new()
	button.text = title
	button.pressed.connect(callback)
	row.add_child(button)


func _scene_changed(root: Node) -> void:
	map = root as LevelMap
	place_button.button_pressed = false
	map_controls.visible = map != null
	status.text = map.scene_file_path if map != null else "Open a map scene or start with the Outpost template."
	schedule_refresh()


func _visibility_changed() -> void:
	if not is_visible_in_tree():
		place_button.button_pressed = false
	schedule_refresh()


func _tool_changed(tool: int) -> void:
	picker.visible = tool == Placement.Tool.SLOT
	group.visible = tool >= Placement.Tool.POINT and tool <= Placement.Tool.PERIMETER
	place_button.button_pressed = false


func _select_ground() -> void:
	var ground := map.find_children("*", "TileMapLayer", true, false)
	if not ground.is_empty():
		_select(ground[0])
	else:
		tools.select(Placement.Tool.GROUND)
		_tool_changed(tools.selected)
		place_button.button_pressed = true


func _select(node: Node) -> void:
	EditorInterface.get_selection().clear()
	EditorInterface.get_selection().add_node(node)
	EditorInterface.edit_node(node)


func input(event: InputEvent) -> bool:
	if not is_instance_valid(map) or not is_visible_in_tree() or not place_button.button_pressed:
		return false
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		place_button.button_pressed = false
		return true
	if not event is InputEventMouseButton or event.button_index not in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
		return false
	if event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT:
			var point: Vector2 = map.get_global_transform_with_canvas().affine_inverse() * event.position
			place_at(point)
		place_button.button_pressed = false
	return true


func place_at(point: Vector2) -> void:
	var tool := tools.selected
	var building := picker.edited_resource as BuildingData
	if tool == Placement.Tool.HEADQUARTERS:
		building = preload("res://data/buildings/hq.tres")
	if tool == Placement.Tool.SLOT and (building == null or building.is_headquarters()):
		status.text = "Choose a BuildingData for this slot. Use HQ for headquarters."
		return
	if group.visible and group.text.strip_edges().is_empty():
		status.text = "Enter the spawn group."
		return
	if snap.value > 0:
		point = point.snapped(Vector2.ONE * snap.value)
	var node := Placement.place(map, plugin.get_undo_redo(), tool, point, angle.value, building, group.text.strip_edges())
	if node != null:
		_select(node)
		status.text = "Placed %s. Edit its properties in the Inspector." % node.name
	else:
		status.text = "Placement requires an Objects layer in the map."


func schedule_refresh() -> void:
	if not refresh_pending:
		refresh_pending = true
		_refresh.call_deferred()


func _refresh() -> void:
	refresh_pending = false
	if not is_inside_tree():
		return
	if is_visible_in_tree() and preview.button_pressed and is_instance_valid(map) and map.data != null:
		overlay.rebuild(map, Validation.inspect(map, false))
	plugin.update_overlays()


func draw_map_preview(canvas: Control) -> void:
	if is_visible_in_tree() and preview.button_pressed and is_instance_valid(map) and map.data != null:
		overlay.draw(canvas, map)


func _validate() -> bool:
	var errors: PackedStringArray = Validation.inspect(map).errors
	status.text = "Level valid." if errors.is_empty() else "\n".join(errors)
	return errors.is_empty()


func _save() -> bool:
	var error := OK
	if map.data != null and not map.data.is_built_in():
		error = ResourceSaver.save(map.data)
	if error == OK:
		error = EditorInterface.save_scene()
	status.text = "Saved %s" % map.scene_file_path if error == OK else error_string(error)
	return error == OK


func _play() -> void:
	if _validate():
		var message := LevelPlay.play(map)
		status.text = message if not message.is_empty() else "Playing %s" % map.data.display_name


func _open_dialog() -> void:
	duplicate_source = ""
	dialog.file_mode = EditorFileDialog.FILE_MODE_OPEN_FILE
	dialog.current_dir = TEMPLATE.get_base_dir()
	dialog.popup_file_dialog()


func _copy_dialog() -> void:
	if not _save():
		return
	duplicate_source = map.scene_file_path
	dialog.file_mode = EditorFileDialog.FILE_MODE_SAVE_FILE
	dialog.current_path = duplicate_source.get_basename() + "_copy.tscn"
	dialog.popup_file_dialog()


func _file_selected(path: String) -> void:
	if not duplicate_source.is_empty():
		var err := MapCopy.duplicate_map(duplicate_source, path)
		if err != OK:
			status.text = "Copy failed for %s (%s)." % [path, error_string(err)]
			return
		var fs := EditorInterface.get_resource_filesystem()
		fs.update_file(MapCopy.data_path_for(path))
		fs.update_file(path)
	EditorInterface.open_scene_from_path(path)
