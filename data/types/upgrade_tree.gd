class_name UpgradeTree
extends GameData

@export_group("Graph")
@export var nodes: Array[UpgradeNodeData] = []


func validate() -> PackedStringArray:
	var errors := super.validate()
	var ids: Array[StringName] = []
	for node: UpgradeNodeData in nodes:
		if node == null:
			errors.append("Missing upgrade node")
		elif node.id in ids:
			errors.append("Duplicate upgrade ID: %s" % node.id)
		else:
			ids.append(node.id)
	for node: UpgradeNodeData in nodes:
		if node != null:
			for required: StringName in node.prerequisites:
				if required not in ids or required == node.id:
					errors.append("Invalid prerequisite %s on %s" % [required, node.id])
	return errors
