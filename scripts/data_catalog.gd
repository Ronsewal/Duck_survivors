class_name DataCatalog
extends RefCounted
## Validate the entire referenced authoring graph without mutating it.


static func validate(roots: Array[GameData]) -> PackedStringArray:
	var errors := PackedStringArray()
	var pending: Array[Resource] = []
	var visited: Dictionary = {}
	var ids: Dictionary = {}
	for resource: GameData in roots:
		if resource == null:
			errors.append("Catalog has a missing root resource")
		else:
			pending.append(resource)
	while not pending.is_empty():
		var resource: Resource = pending.pop_back()
		if visited.has(resource.get_instance_id()):
			continue
		visited[resource.get_instance_id()] = true
		if resource is GameData:
			var data: GameData = resource as GameData
			if ids.has(data.id):
				errors.append("Duplicate data ID: %s" % data.id)
			ids[data.id] = data
			for message: String in data.validate():
				errors.append("%s: %s" % [data.id, message])
		elif resource is PerkAssignment:
			errors.append_array(resource.validate())
		for property: Dictionary in resource.get_property_list():
			if (int(property.usage) & PROPERTY_USAGE_SCRIPT_VARIABLE) == 0:
				continue
			var value: Variant = resource.get(property.name)
			if value is Resource:
				pending.append(value)
			elif value is Array:
				for entry: Variant in value:
					if entry is Resource:
						pending.append(entry)
					elif entry == null:
						errors.append("%s: null entry in %s" % [resource.resource_path, property.name])
	return errors
