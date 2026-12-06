@tool
extends VBoxContainer

const Library = preload("res://addons/designer_toolkit/resource_library.gd")
const TEST_SCENE := "res://scenes/test_level.tscn"

var library := Library.new()
var types := OptionButton.new()
var search := LineEdit.new()
var entries := ItemList.new()
var preview_icon := TextureRect.new()
var preview_text := Label.new()
var issues := ItemList.new()
var status := Label.new()
var save_dialog := EditorFileDialog.new()
var selected: GameData
var duplicate_button: Button
var save_button: Button


func _ready() -> void:
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(types)
	types.item_selected.connect(func(_index: int) -> void: _filter())
	search.placeholder_text = "Search by ID or name"
	search.clear_button_enabled = true
	search.text_changed.connect(func(_text: String) -> void: _filter())
	add_child(search)
	entries.custom_minimum_size.y = 120
	entries.size_flags_vertical = Control.SIZE_EXPAND_FILL
	entries.item_selected.connect(_select_entry)
	add_child(entries)
	var preview_row := HBoxContainer.new()
	add_child(preview_row)
	preview_icon.custom_minimum_size = Vector2(48, 48)
	preview_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	preview_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	preview_row.add_child(preview_icon)
	preview_icon.hide()
	preview_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	preview_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	preview_row.add_child(preview_text)
	var actions := HFlowContainer.new()
	add_child(actions)
	_button(actions, "New", _new_resource)
	duplicate_button = _button(actions, "Duplicate", _duplicate_resource)
	save_button = _button(actions, "Save", _save_selected)
	_button(actions, "Refresh", _refresh)
	_button(actions, "Validate", _validate)
	_button(actions, "Play Test Scene", func() -> void: EditorInterface.play_custom_scene(TEST_SCENE))
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(status)
	issues.custom_minimum_size.y = 100
	issues.item_selected.connect(_open_issue)
	add_child(issues)
	issues.hide()
	save_dialog.file_mode = EditorFileDialog.FILE_MODE_SAVE_FILE
	save_dialog.access = EditorFileDialog.ACCESS_RESOURCES
	save_dialog.add_filter("*.tres", "Game Resource")
	save_dialog.file_selected.connect(_save_to)
	add_child(save_dialog)
	EditorInterface.get_inspector().property_edited.connect(_inspector_edited)
	types.add_item("All types")
	var filesystem := EditorInterface.get_resource_filesystem()
	filesystem.filesystem_changed.connect(_refresh, CONNECT_DEFERRED)
	_refresh.call_deferred()


func _button(parent: Control, caption: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = caption
	button.pressed.connect(callback)
	parent.add_child(button)
	return button


func _refresh() -> void:
	var filesystem := EditorInterface.get_resource_filesystem()
	if filesystem.is_scanning() or filesystem.get_filesystem().get_subdir_count() == 0:
		return
	var previous_type := types.get_item_text(types.selected) if types.selected > 0 else ""
	library.refresh()
	types.clear()
	types.add_item("All types")
	for type_name: String in library.type_names():
		types.add_item(type_name)
		if type_name == previous_type:
			types.select(types.item_count - 1)
	_filter()


func _filter() -> void:
	var type_name := "" if types.selected <= 0 else types.get_item_text(types.selected)
	entries.clear()
	for data: GameData in library.list_resources(type_name, search.text):
		var index := entries.add_item("%s  %s" % [data.id, data.display_name])
		entries.set_item_metadata(index, data)
		entries.set_item_tooltip(index, data.resource_path)
		if data == selected:
			entries.select(index)
	duplicate_button.disabled = selected == null
	save_button.disabled = selected == null


func _inspect(data: GameData) -> void:
	selected = data
	EditorInterface.edit_resource(data)
	duplicate_button.disabled = false
	save_button.disabled = false
	issues.hide()
	status.text = data.resource_path if not data.resource_path.is_empty() else "Unsaved %s" % data.id
	_update_preview()


func _inspector_edited(_property: String) -> void:
	if selected != null and EditorInterface.get_inspector().get_edited_object() == selected:
		_update_preview()


func _update_preview() -> void:
	var details := library.preview(selected)
	preview_icon.texture = details.texture
	preview_icon.visible = details.texture != null
	var lines := PackedStringArray(["%s · %s" % [details.type, details.id]])
	for value: String in [details.name, details.description]:
		if not value.is_empty():
			lines.append(value)
	preview_text.text = "\n".join(lines)


func _select_entry(index: int) -> void:
	_inspect(entries.get_item_metadata(index) as GameData)


func _new_resource() -> void:
	if types.selected <= 0:
		status.text = "Choose a resource type to create."
		return
	var type_name := types.get_item_text(types.selected)
	var data := library.create(type_name, library.suggest_id(type_name.to_snake_case()))
	if data != null:
		entries.deselect_all()
		_inspect(data)


func _duplicate_resource() -> void:
	var copy := library.duplicate_resource(selected, library.suggest_id("%s_copy" % selected.id))
	if copy != null:
		entries.deselect_all()
		_inspect(copy)


func _save_selected() -> void:
	if selected.resource_path.begins_with("res://") and not selected.resource_path.contains("::"):
		_save_to(selected.resource_path)
		return
	save_dialog.current_dir = "res://data"
	save_dialog.current_file = "%s.tres" % selected.id
	save_dialog.popup_file_dialog()


func _save_to(path: String) -> void:
	var result := library.save(selected, path)
	if result != OK:
		status.text = "Could not save %s (%s)." % [path, error_string(result)]
		return
	EditorInterface.get_resource_filesystem().update_file(path)
	_refresh()
	status.text = "Saved %s" % path


func _validate() -> void:
	issues.clear()
	for issue: Dictionary in library.validate(selected):
		var index := issues.add_item("%s · %s · %s" % [issue.id, issue.field, issue.message])
		issues.set_item_metadata(index, issue)
		issues.set_item_tooltip(index, "%s\n%s" % [issue.path, issue.message])
	issues.visible = issues.item_count > 0
	var subject := String(selected.id) if selected != null else "Library"
	status.text = "%s — %d validation issues" % [subject, issues.item_count]


func _open_issue(index: int) -> void:
	var issue: Dictionary = issues.get_item_metadata(index)
	if issue.resource is Resource:
		EditorInterface.edit_resource(issue.resource)
	status.text = "%s · %s" % [issue.path, issue.message]
