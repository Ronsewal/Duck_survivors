@tool
class_name UpgradeTree
extends GameData

@export_group("Graph")
@export var nodes: Array[UpgradeNodeData] = []


func get_node_data(node_id: StringName) -> UpgradeNodeData:
	for node: UpgradeNodeData in nodes:
		if node != null and node.id == node_id:
			return node
	return null


func validate() -> PackedStringArray:
	var errors := super.validate()
	var ids: Array[StringName] = []
	for node: UpgradeNodeData in nodes:
		if node == null:
			errors.append("Missing upgrade node")
			continue
		errors.append_array(node.validate())
		if node.id in ids:
			errors.append("Duplicate upgrade ID: %s" % node.id)
		ids.append(node.id)
	for node: UpgradeNodeData in nodes:
		if node == null:
			continue
		var closure: Array[StringName] = []
		_collect(node.id, [], closure, errors)
		var groups: Dictionary = {}
		for ancestor_id: StringName in closure:
			var ancestor := get_node_data(ancestor_id)
			if ancestor == null or ancestor.exclusive_group.is_empty():
				continue
			if groups.has(ancestor.exclusive_group) and groups[ancestor.exclusive_group] != ancestor_id:
				errors.append("Unreachable exclusive prerequisites on %s" % node.id)
			groups[ancestor.exclusive_group] = ancestor_id
	return errors


func _collect(node_id: StringName, visiting: Array[StringName], closure: Array[StringName], errors: PackedStringArray) -> void:
	if node_id in visiting:
		errors.append("Upgrade cycle at %s" % node_id)
		return
	if node_id in closure:
		return
	var node := get_node_data(node_id)
	if node == null:
		errors.append("Unknown upgrade prerequisite: %s" % node_id)
		return
	visiting.append(node_id)
	for required: StringName in node.prerequisites:
		_collect(required, visiting, closure, errors)
	visiting.pop_back()
	closure.append(node_id)


func selection_errors(selected: Array[StringName]) -> PackedStringArray:
	var errors := PackedStringArray()
	var groups: Dictionary = {}
	for node_id: StringName in selected:
		var node := get_node_data(node_id)
		if node == null:
			errors.append("Unknown initial upgrade: %s" % node_id)
			continue
		if selected.count(node_id) > node.max_purchases:
			errors.append("Initial purchase limit exceeded: %s" % node_id)
		for required: StringName in node.prerequisites:
			if required not in selected:
				errors.append("Missing initial prerequisite: %s" % required)
		if not node.exclusive_group.is_empty():
			if groups.has(node.exclusive_group) and groups[node.exclusive_group] != node_id:
				errors.append("Exclusive initial upgrades: %s" % node.exclusive_group)
			groups[node.exclusive_group] = node_id
	return errors
