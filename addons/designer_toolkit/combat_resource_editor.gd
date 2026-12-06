@tool
extends VBoxContainer

const ResourceLibrary = preload("res://addons/designer_toolkit/resource_library.gd")

var library := ResourceLibrary.new()
var selected: GameData
var search := LineEdit.new()
var entries := OptionButton.new()
var fields := TabContainer.new()
var status := Label.new()
var save_dialog := EditorFileDialog.new()
var actions := HFlowContainer.new()
var _selection_actions: Array[Button] = []


func _ready() -> void:
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	search.placeholder_text = "Filter by ID or name"
	search.clear_button_enabled = true
	search.text_changed.connect(func(_text: String) -> void: _filter())
	add_child(search)
	entries.size_flags_horizontal = SIZE_EXPAND_FILL
	entries.clip_text = true
	entries.item_selected.connect(_select_entry)
	add_child(entries)
	add_child(actions)
	for type_name: String in resource_types():
		add_button(actions, "New " + type_name.trim_suffix("Data"), _new_resource.bind(type_name))
	_selection_actions.append(add_button(actions, "Duplicate", _duplicate))
	_selection_actions.append(add_button(actions, "Save", _save))
	_selection_actions.append(add_button(actions, "Validate", _validate))
	_selection_actions.append(add_button(actions, "Sandbox", _play))
	add_button(actions, "Refresh", refresh)
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(status)
	fields.size_flags_vertical = SIZE_EXPAND_FILL
	fields.custom_minimum_size.y = 230
	add_child(fields)
	save_dialog.file_mode = EditorFileDialog.FILE_MODE_SAVE_FILE
	save_dialog.access = EditorFileDialog.ACCESS_RESOURCES
	save_dialog.add_filter("*.tres", "Game Resource")
	save_dialog.file_selected.connect(_save_to)
	add_child(save_dialog)
	var filesystem := EditorInterface.get_resource_filesystem()
	filesystem.filesystem_changed.connect(refresh, CONNECT_DEFERRED)
	refresh.call_deferred()


func resource_types() -> PackedStringArray:
	return []


func author_new(_resource: GameData) -> void:
	pass


func save_directory() -> String:
	return "res://data"


func launch_sandbox() -> String:
	return ""


func build_tabs() -> void:
	pass


func update_preview() -> void:
	pass


func refresh() -> void:
	library.refresh()
	_filter()


func _filter() -> void:
	entries.clear()
	entries.add_item("Choose a resource")
	for type_name: String in resource_types():
		for data: GameData in library.list_resources(type_name, search.text):
			var index := entries.item_count
			entries.add_item("%s  %s" % [data.id, data.display_name])
			entries.set_item_metadata(index, data)
			entries.set_item_tooltip(index, data.resource_path)
			if data == selected:
				entries.select(index)
	for button: Button in _selection_actions:
		button.disabled = selected == null


func _select_entry(index: int) -> void:
	_select(entries.get_item_metadata(index) as GameData)


func _select(data: GameData) -> void:
	selected = data
	_filter()
	rebuild_tabs()
	status.text = "" if selected == null else selected.resource_path


func rebuild_tabs() -> void:
	var active := fields.current_tab
	for child: Node in fields.get_children():
		fields.remove_child(child)
		child.queue_free()
	if selected != null:
		build_tabs()
		fields.current_tab = clampi(active, 0, fields.get_tab_count() - 1)
		update_preview()


func _new_resource(type_name: String) -> void:
	var resource := library.create(type_name, library.suggest_id(StringName(type_name.to_snake_case().trim_suffix("_data"))))
	if resource != null:
		author_new(resource)
		_select(resource)
		status.text = "Unsaved resource"


func _duplicate() -> void:
	var resource := library.duplicate_resource(selected, library.suggest_id(StringName("%s_copy" % selected.id)))
	if resource != null:
		_select(resource)
		status.text = "Unsaved copy"
	else:
		status.text = "The current resource has no valid unique ID."


func _save() -> void:
	if selected.resource_path.begins_with("res://") and not "::" in selected.resource_path:
		_save_to(selected.resource_path)
		return
	save_dialog.current_dir = save_directory()
	save_dialog.current_file = "%s.tres" % selected.id
	save_dialog.popup_file_dialog()


func _save_to(path: String) -> Error:
	var result := library.save(selected, path)
	status.text = "Saved %s" % path if result == OK else "Save failed: %s" % error_string(result)
	if result == OK:
		EditorInterface.get_resource_filesystem().update_file(path)
		_filter()
	return result


func _validate() -> bool:
	library.refresh()
	var problems := PackedStringArray()
	for issue: Dictionary in library.validate(selected):
		problems.append("%s · %s: %s" % [issue.id, issue.field, issue.message])
	status.text = "Validation passed" if problems.is_empty() else "\n".join(problems)
	return problems.is_empty()


func _play() -> void:
	if not _validate():
		return
	if selected.resource_path.is_empty():
		status.text = "Save the resource before opening Sandbox."
		return
	var error := library.save(selected)
	if error != OK:
		status.text = "Save failed: %s" % error_string(error)
		return
	var message := launch_sandbox()
	status.text = "Launching Sandbox" if message.is_empty() else message


func tab(title: String) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.name = title
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	fields.add_child(scroll)
	var content := VBoxContainer.new()
	content.size_flags_horizontal = SIZE_EXPAND_FILL
	scroll.add_child(content)
	return content


func add_button(parent: Control, caption: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = caption
	button.pressed.connect(callback)
	parent.add_child(button)
	return button


func caption(parent: Control, title: String) -> Label:
	var label := Label.new()
	label.text = title
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(label)
	return label


func add_fields(parent: VBoxContainer, resource: Resource, names: PackedStringArray, rebuild_on: PackedStringArray = []) -> void:
	for field: String in names:
		for property: Dictionary in resource.get_property_list():
			if property.name == field:
				_add_field(parent, resource, property, field in rebuild_on)
				break


func resource_picker(parent: Control, resource_type: String, value: Resource, changed: Callable) -> EditorResourcePicker:
	var picker := EditorResourcePicker.new()
	picker.base_type = resource_type
	picker.edited_resource = value
	picker.size_flags_horizontal = SIZE_EXPAND_FILL
	picker.resource_changed.connect(changed)
	picker.resource_selected.connect(func(item: Resource, _inspect: bool) -> void: EditorInterface.edit_resource(item))
	parent.add_child(picker)
	return picker


func spin_box(minimum: float, maximum: float, value: float, step: float) -> SpinBox:
	var input := SpinBox.new()
	input.min_value = minimum
	input.max_value = maximum
	input.step = step
	input.value = value
	return input


func is_shared(resource: Resource) -> bool:
	return resource != null and not resource.is_built_in()


func _add_field(parent: VBoxContainer, resource: Resource, property: Dictionary, rebuild: bool) -> void:
	var field := String(property.name)
	var field_value: Variant = resource.get(field)
	var write := func(value: Variant) -> void:
		resource.set(field, value)
		if rebuild:
			rebuild_tabs.call_deferred()
		else:
			update_preview()
	caption(parent, field.capitalize())
	match int(property.type):
		TYPE_BOOL:
			var toggle := CheckButton.new()
			toggle.text = "Enabled"
			toggle.button_pressed = field_value
			toggle.toggled.connect(write)
			parent.add_child(toggle)
		TYPE_INT, TYPE_FLOAT:
			if property.hint == PROPERTY_HINT_ENUM:
				var choices := OptionButton.new()
				for option: String in String(property.hint_string).split(","):
					var id := int(option.get_slice(":", 1)) if ":" in option else choices.item_count
					choices.add_item(option.get_slice(":", 0).capitalize(), id)
				choices.select(choices.get_item_index(field_value))
				choices.item_selected.connect(func(index: int) -> void: write.call(choices.get_item_id(index)))
				parent.add_child(choices)
			else:
				var integer: bool = property.type == TYPE_INT
				var bounds := String(property.hint_string).split(",")
				var ranged: bool = property.hint == PROPERTY_HINT_RANGE and bounds.size() >= 2
				var lower: float = float(bounds[0]) if ranged else -1000000.0
				var upper: float = float(bounds[1]) if ranged else 1000000.0
				var step := 1.0 if integer else 0.001
				if ranged and bounds.size() >= 3 and bounds[2].is_valid_float():
					step = float(bounds[2])
				var input := spin_box(minf(lower, field_value), maxf(upper, field_value), field_value, step)
				input.allow_greater = "or_greater" in bounds
				input.allow_lesser = "or_less" in bounds
				input.value_changed.connect(func(value: float) -> void: write.call(int(value) if integer else value))
				parent.add_child(input)
		TYPE_STRING, TYPE_STRING_NAME:
			if property.hint == PROPERTY_HINT_MULTILINE_TEXT:
				var input := TextEdit.new()
				input.custom_minimum_size.y = 80
				input.text = field_value
				input.text_changed.connect(func() -> void: write.call(input.text))
				parent.add_child(input)
			else:
				var input := LineEdit.new()
				input.text = String(field_value)
				input.text_changed.connect(func(value: String) -> void:
					write.call(StringName(value) if property.type == TYPE_STRING_NAME else value)
				)
				parent.add_child(input)
		TYPE_ARRAY, TYPE_PACKED_STRING_ARRAY:
			var input := LineEdit.new()
			input.placeholder_text = "Comma-separated values"
			input.text = ", ".join(PackedStringArray(field_value))
			input.text_changed.connect(func(value: String) -> void:
				var items := PackedStringArray()
				for item: String in value.split(",", false):
					if not item.strip_edges().is_empty():
						items.append(item.strip_edges())
				if property.type == TYPE_ARRAY:
					var names: Array[StringName] = []
					for item: String in items:
						names.append(StringName(item))
					write.call(names)
				else:
					write.call(items)
			)
			parent.add_child(input)
		TYPE_VECTOR2:
			var row := HBoxContainer.new()
			var x := spin_box(-10000, 10000, field_value.x, 0.1)
			var y := spin_box(-10000, 10000, field_value.y, 0.1)
			row.add_child(x)
			row.add_child(y)
			x.value_changed.connect(func(value: float) -> void: write.call(Vector2(value, y.value)))
			y.value_changed.connect(func(value: float) -> void: write.call(Vector2(x.value, value)))
			parent.add_child(row)
		TYPE_OBJECT:
			resource_picker(parent, property.hint_string, field_value, write)
		TYPE_COLOR:
			var color := ColorPickerButton.new()
			color.color = field_value
			color.color_changed.connect(write)
			parent.add_child(color)
