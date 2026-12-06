@tool
extends RefCounted

const SandboxLauncher = preload("res://addons/designer_toolkit/sandbox_launcher.gd")


static func button(parent: Control, title: String, callback: Callable) -> Button:
	var control := Button.new()
	control.text = title
	control.pressed.connect(callback)
	parent.add_child(control)
	return control


static func number(parent: Control, title: String, low: float, high: float, step: float, value: float) -> SpinBox:
	var label := Label.new()
	label.text = title
	parent.add_child(label)
	var box := SpinBox.new()
	box.min_value = low
	box.max_value = high
	box.step = step
	box.value = value
	parent.add_child(box)
	return box


static func label(parent: Control, value: String = "") -> Label:
	var node := Label.new()
	node.text = value
	node.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(node)
	return node


static func picker(parent: Control, resource_type: String) -> EditorResourcePicker:
	var control := EditorResourcePicker.new()
	control.base_type = resource_type
	parent.add_child(control)
	return control


static func current_map(root: Node) -> LevelMap:
	if root is LevelMap:
		return root
	if root != null:
		for map: LevelMap in root.find_children("*", "LevelMap", true, false):
			return map
	return null


static func edit(plugin: EditorPlugin, target: Object, title: String, fields: Dictionary) -> void:
	var undo := plugin.get_undo_redo()
	undo.create_action(title, UndoRedo.MERGE_DISABLE, target)
	for field: StringName in fields:
		undo.add_do_property(target, field, fields[field])
		undo.add_undo_property(target, field, target.get(field))
	if target is Resource:
		undo.add_do_method(target, &"emit_changed")
		undo.add_undo_method(target, &"emit_changed")
	undo.commit_action()


static func play(map: LevelMap, options: Dictionary) -> String:
	if map != null:
		var snapshot := PackedScene.new()
		var error := snapshot.pack(map)
		if error != OK:
			return error_string(error)
		options["map"] = snapshot
	return SandboxLauncher.play(options)
