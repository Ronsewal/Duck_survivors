@tool
extends VBoxContainer

signal node_selected(node: UpgradeNodeData)
const Library = preload("res://addons/designer_toolkit/resource_library.gd")
var tree_data: UpgradeTree
var history: EditorUndoRedoManager
var library: Library
var selected: UpgradeNodeData
var graph := GraphEdit.new()
var status := Label.new()
var layout := {}


func _ready() -> void:
	var row := HFlowContainer.new()
	add_child(row)
	for text: String in ["Add node", "Remove selected", "Inspect node"]:
		var button := Button.new()
		button.text = text
		button.pressed.connect(_action.bind(text))
		row.add_child(button)
	graph.custom_minimum_size = Vector2(0, 320)
	graph.size_flags_vertical = SIZE_EXPAND_FILL
	graph.right_disconnects = true
	graph.minimap_enabled = false
	graph.connection_request.connect(_edge.bind(true))
	graph.disconnection_request.connect(_edge.bind(false))
	graph.node_selected.connect(func(node: Node) -> void:
		selected = node.get_meta("upgrade")
		node_selected.emit(selected))
	add_child(graph)
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(status)
	history.version_changed.connect(refresh, CONNECT_DEFERRED)
	refresh()


func refresh() -> void:
	if not is_inside_tree():
		return
	graph.clear_connections()
	for child in graph.get_children():
		if child is GraphNode:
			layout[child.get_meta("upgrade")] = child.position_offset
			graph.remove_child(child)
			child.queue_free()
	if selected not in tree_data.nodes:
		selected = null
	var widgets := {}
	var columns := {}
	for index in tree_data.nodes.size():
		var node := tree_data.nodes[index]
		if node == null:
			continue
		var box := GraphNode.new()
		box.name = "Upgrade%d" % index
		box.title = String(node.id)
		box.set_meta("upgrade", node)
		var details := Label.new()
		details.text = "%d coins · wave %d" % [node.cost, node.required_wave]
		if not node.exclusive_group.is_empty():
			details.text += "\nGroup: %s" % node.exclusive_group
		box.add_child(details)
		box.set_slot(0, true, 0, Color.LIGHT_BLUE, true, 0, Color.LIGHT_GREEN)
		var depth := _depth(node, {})
		box.position_offset = layout.get(node, Vector2(40 + depth * 245, 40 + int(columns.get(depth, 0)) * 125))
		columns[depth] = 1 + int(columns.get(depth, 0))
		graph.add_child(box)
		box.selected = node == selected
		widgets[node.id] = box.name
	for node in tree_data.nodes:
		if node != null:
			for required in node.prerequisites:
				if widgets.has(required):
					graph.connect_node(widgets[required], 0, widgets[node.id], 0)


func _depth(node: UpgradeNodeData, seen: Dictionary) -> int:
	if seen.has(node):
		return 0
	seen[node] = true
	var depth := 0
	for id in node.prerequisites:
		var parent := tree_data.get_node_data(id)
		if parent != null:
			depth = maxi(depth, 1 + _depth(parent, seen))
	seen.erase(node)
	return depth


func _action(command: String) -> void:
	var next := tree_data.nodes.duplicate()
	if command == "Add node":
		var node := UpgradeNodeData.new()
		var index := 1
		node.id = library.suggest_id("%s_step_%d" % [tree_data.id, index])
		while tree_data.get_node_data(node.id) != null:
			index += 1
			node.id = library.suggest_id("%s_step_%d" % [tree_data.id, index])
		next.append(node)
		history.create_action(command, UndoRedo.MERGE_DISABLE, tree_data)
	elif selected == null:
		status.text = "Select an upgrade node."
		return
	elif command == "Inspect node":
		EditorInterface.edit_resource(selected)
		return
	else:
		next.erase(selected)
		history.create_action(command, UndoRedo.MERGE_DISABLE, tree_data)
		for child: UpgradeNodeData in next:
			if child != null and selected.id in child.prerequisites:
				var prerequisites := child.prerequisites.duplicate()
				prerequisites.erase(selected.id)
				_modify(child, "prerequisites", prerequisites)
	_modify(tree_data, "nodes", next)
	history.commit_action()
	refresh()


func _edge(from: StringName, _out: int, to: StringName, _in: int, connect_edge: bool) -> void:
	var parent: UpgradeNodeData = graph.get_node(NodePath(from)).get_meta("upgrade")
	var child: UpgradeNodeData = graph.get_node(NodePath(to)).get_meta("upgrade")
	var proposed := child.prerequisites.duplicate()
	if connect_edge:
		if parent.id in proposed:
			return
		proposed.append(parent.id)
		var shadow := tree_data.duplicate_deep(Resource.DEEP_DUPLICATE_ALL) as UpgradeTree
		shadow.get_node_data(child.id).prerequisites = proposed
		var errors := shadow.validate()
		if not errors.is_empty():
			status.text = "\n".join(errors)
			return
	else:
		proposed.erase(parent.id)
	history.create_action("Edit upgrade prerequisites", UndoRedo.MERGE_DISABLE, tree_data)
	_modify(child, "prerequisites", proposed)
	history.commit_action()
	status.text = ""
	refresh()


func _modify(resource: Resource, property: String, next: Variant) -> void:
	history.force_fixed_history()
	history.add_do_property(resource, property, next)
	history.force_fixed_history()
	history.add_undo_property(resource, property, resource.get(property))
	history.force_fixed_history()
	history.add_do_method(resource, "emit_changed")
	history.force_fixed_history()
	history.add_undo_method(resource, "emit_changed")
	if resource != tree_data:
		history.add_do_method(tree_data, "emit_changed")
		history.add_undo_method(tree_data, "emit_changed")
