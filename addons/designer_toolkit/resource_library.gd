@tool
extends RefCounted
## Editor-side index of saved GameData resources and their validation targets.

var _directory: String
var _types: Dictionary[String, String] = {}
var _resources: Array[GameData] = []


func _init(directory: String = "res://") -> void:
	_directory = directory
	_register_types()


func refresh() -> void:
	_register_types()
	_resources.clear()
	_scan_directory(_directory)
	_resources.sort_custom(func(a: GameData, b: GameData) -> bool:
		if a.id == b.id:
			return a.resource_path < b.resource_path
		return String(a.id).naturalnocasecmp_to(String(b.id)) < 0
	)


func type_names() -> PackedStringArray:
	var names := PackedStringArray(_types.keys())
	names.sort()
	return names


func preview(resource: GameData) -> Dictionary:
	var texture: Texture2D
	for field: StringName in [&"icon", &"texture"]:
		if field in resource and resource.get(field) is Texture2D:
			texture = resource.get(field)
			break
	return {"type": _type_name(resource), "id": resource.id, "name": resource.display_name,
		"description": resource.description, "texture": texture, "path": resource.resource_path}


func list_resources(type_name: String = "", query: String = "") -> Array[GameData]:
	var results: Array[GameData] = []
	var needle := query.strip_edges().to_lower()
	for resource: GameData in _resources:
		if not type_name.is_empty() and _type_name(resource) != type_name:
			continue
		if needle.is_empty() or needle in String(resource.id).to_lower() or needle in resource.display_name.to_lower():
			results.append(resource)
	return results


func create(type_name: String, id: StringName) -> GameData:
	if not _types.has(type_name) or not _valid_id(id) or _known_ids().has(id):
		return null
	var script := load(_types[type_name]) as GDScript
	if script == null or not script.can_instantiate():
		return null
	var resource: GameData = script.new() as GameData
	if resource != null:
		resource.id = id
	return resource



func suggest_id(base_id: StringName) -> StringName:
	var taken := _known_ids()
	var base := base_id if _valid_id(base_id) else &"new_resource"
	return _unique_id(base, taken)


func duplicate_resource(source: GameData, id: StringName) -> GameData:
	var taken := _known_ids()
	if source == null or source.id == id or not _valid_id(id) or taken.has(id):
		return null
	var copy := source.duplicate_deep(Resource.DEEP_DUPLICATE_INTERNAL) as GameData
	if copy == null:
		return null
	var mapping: Dictionary[StringName, StringName] = {copy.id: id}
	var graph := _graph([copy], true)
	taken[id] = true
	for item: Dictionary in graph.values():
		var data := item.resource as GameData
		if data == null:
			continue
		var previous_id := data.id
		if data == copy:
			data.id = id
		else:
			var local_id := previous_id if _valid_id(previous_id) else &"resource"
			data.id = _unique_id(StringName("%s_%s" % [id, local_id]), taken)
			taken[data.id] = true
			if not mapping.has(previous_id):
				mapping[previous_id] = data.id
	for item: Dictionary in graph.values():
		_rewrite_id_references(item.resource, mapping)
	return copy


func load_resource(path: String) -> GameData:
	if not _is_resource_file(path) or not ResourceLoader.exists(path):
		return null
	return ResourceLoader.load(path) as GameData



func save(resource: GameData, path: String = "") -> Error:
	if resource == null:
		return ERR_INVALID_PARAMETER
	if path.is_empty():
		path = resource.resource_path
	var directory_prefix := _directory if _directory.ends_with("/") else _directory + "/"
	if not _is_resource_file(path) or not path.begins_with(directory_prefix):
		return ERR_INVALID_PARAMETER
	if path != path.simplify_path() or "::" in path or "\\" in path:
		return ERR_INVALID_PARAMETER
	if FileAccess.file_exists(path) and resource.resource_path != path:
		return ERR_ALREADY_EXISTS
	if not resource.resource_path.is_empty() and resource.resource_path != path:
		return ERR_INVALID_PARAMETER
	refresh()
	if not _id_issues(_graph([resource])).is_empty():
		return ERR_INVALID_DATA
	var result := ResourceSaver.save(resource, path, ResourceSaver.FLAG_CHANGE_PATH)
	if result == OK:
		if resource.resource_path != path:
			resource.take_over_path(path)
		if not resource in _resources:
			refresh()
	return result


func validate(resource: GameData = null) -> Array[Dictionary]:
	var roots: Array[GameData] = _resources
	if resource != null:
		roots = [resource]
	var graph := _graph(roots)
	var issues := _id_issues(graph)
	var messages: Dictionary[Resource, PackedStringArray] = {}
	for item: Dictionary in graph.values():
		var target: Resource = item.resource
		if target.has_method(&"validate"):
			messages[target] = target.validate()
	for target: Resource in messages:
		var item: Dictionary = graph[target]
		for message: String in messages[target]:
			if target is GameData and message == "ID must be nonempty and contain no spaces":
				continue
			if _child_reports(message, target, graph, messages):
				continue
			issues.append(_issue(item, _matching_fields(target, message), message))
	return issues


func _register_types() -> void:
	_types.clear()
	var classes: Dictionary[String, Dictionary] = {}
	for entry: Dictionary in ProjectSettings.get_global_class_list():
		classes[String(entry["class"])] = entry
	for type_name: String in classes:
		var entry := classes[type_name]
		var parent := String(entry.base)
		while classes.has(parent) and parent != "GameData":
			parent = String(classes[parent].base)
		if parent == "GameData" and not entry.get("is_abstract", false):
			_types[type_name] = entry.path


func _scan_directory(directory: String) -> void:
	for name: String in DirAccess.get_files_at(directory):
		var path := directory.path_join(name)
		var resource := load_resource(path)
		if resource != null:
			_resources.append(resource)
	for name: String in DirAccess.get_directories_at(directory):
		if not name.begins_with(".") and not FileAccess.file_exists(directory.path_join(name).path_join(".gdignore")):
			_scan_directory(directory.path_join(name))


func _type_name(resource: GameData) -> String:
	var script := resource.get_script() as Script
	return String(script.get_global_name()) if script != null else ""


func _known_ids() -> Dictionary:
	var ids: Dictionary = {}
	for item: Dictionary in _graph(_resources).values():
		if item.resource is GameData:
			ids[item.resource.id] = item.resource
	return ids


func _id_issues(graph: Dictionary) -> Array[Dictionary]:
	var issues: Array[Dictionary] = []
	var by_id: Dictionary[StringName, Array] = {}
	var catalog := _graph(_resources)
	catalog.merge(graph)
	for item: Dictionary in catalog.values():
		var resource := item.resource as GameData
		if resource == null or not _valid_id(resource.id):
			continue
		if not by_id.has(resource.id):
			by_id[resource.id] = []
		by_id[resource.id].append(item)
	for item: Dictionary in graph.values():
		var resource := item.resource as GameData
		if resource == null:
			continue
		if not _valid_id(resource.id):
			issues.append(_issue(item, "id", "ID must be nonempty and contain no whitespace"))
			continue
		for conflict: Dictionary in by_id[resource.id]:
			if conflict.resource != resource:
				var location: String = conflict.path if not String(conflict.path).is_empty() else "an unsaved resource"
				issues.append(_issue(item, "id", "Duplicate ID %s also used in %s" % [resource.id, location]))
	return issues


func _graph(roots: Array[GameData], internal_only: bool = false) -> Dictionary:
	var visited := {}
	for root: GameData in roots:
		_walk(root, root.resource_path.split("::", true, 1)[0], "", root, null, internal_only, visited)
	return visited


func _walk(value: Variant, path: String, field: String, identity: GameData, parent: Resource, internal_only: bool, visited: Dictionary) -> void:
	if value is Resource:
		if internal_only and parent != null and not value.is_built_in():
			return
		if parent != null:
			visited[parent].children.append(value)
		if visited.has(value):
			return
		if not value.is_built_in():
			path = value.resource_path
			field = ""
		if value is GameData:
			identity = value
		var children: Array[Resource] = []
		visited[value] = {"resource": value, "path": path, "field": field, "identity": identity, "children": children}
		for property: Dictionary in value.get_property_list():
			if int(property.usage) & PROPERTY_USAGE_SCRIPT_VARIABLE and int(property.usage) & PROPERTY_USAGE_STORAGE:
				var next_field := String(property.name) if field.is_empty() else field + "." + String(property.name)
				_walk(value.get(property.name), path, next_field, identity, value, internal_only, visited)
	elif value is Array:
		for index: int in value.size():
			_walk(value[index], path, "%s[%d]" % [field, index], identity, parent, internal_only, visited)
	elif value is Dictionary:
		for key: Variant in value:
			_walk(key, path, field, identity, parent, internal_only, visited)
			_walk(value[key], path, "%s[%s]" % [field, key], identity, parent, internal_only, visited)


func _child_reports(message: String, target: Resource, graph: Dictionary, messages: Dictionary[Resource, PackedStringArray]) -> bool:
	# Some runtime validators repeat child messages, optionally prefixed with a row number.
	var detail := message
	while detail.begins_with("Level ") or detail.begins_with("Effect "):
		var prefix := detail.get_slice(": ", 0)
		if not prefix.get_slice(" ", 1).is_valid_int() or detail == prefix:
			break
		detail = detail.substr(prefix.length() + 2)
	var pending: Array[Resource] = graph[target].children.duplicate()
	var examined := {target: true}
	while not pending.is_empty():
		var child: Resource = pending.pop_back()
		if examined.has(child):
			continue
		examined[child] = true
		if messages.has(child) and (message in messages[child] or detail in messages[child]):
			return true
		pending.append_array(graph[child].children)
	return false


func _issue(item: Dictionary, field: String, message: String) -> Dictionary:
	var data: GameData = item.identity
	if field.is_empty():
		field = item.field if not String(item.field).is_empty() else "Resource"
	return {
		"resource": item.resource,
		"path": item.path,
		"id": data.id if not data.id.is_empty() else StringName("(empty ID)"),
		"field": field,
		"message": message,
	}


func _matching_fields(resource: Resource, message: String) -> String:
	var fields := PackedStringArray()
	var words := " " + message.replace("_", " ").replace("-", " ").replace(":", " ").to_lower() + " "
	for property: Dictionary in resource.get_property_list():
		if int(property.usage) & PROPERTY_USAGE_SCRIPT_VARIABLE and int(property.usage) & PROPERTY_USAGE_STORAGE:
			var field := String(property.name)
			var label := field.replace("_", " ")
			if " " + label + " " in words:
				fields.append(field)
			elif property.type == TYPE_ARRAY and label.ends_with("s") and " " + label.trim_suffix("s") + " " in words:
				fields.append(field)
	return ", ".join(fields)


func _rewrite_id_references(resource: Resource, mapping: Dictionary[StringName, StringName]) -> void:
	# Only rewrite properties that store references, leaving tags and group names intact.
	var fields: PackedStringArray
	if resource is SpawnEvent:
		fields = ["condition_event_id"]
	elif resource is UpgradeNodeData:
		fields = ["prerequisites", "required_buildings", "remove_perks"]
	elif resource is PerkData:
		fields = ["ability_id", "defense_building_ids", "required_upgrades"]
	elif resource is ResearchRequirement:
		fields = ["building_id", "upgrade_id"]
	elif resource is AbilityData:
		fields = ["prerequisites"]
	for field: String in fields:
		var value: Variant = resource.get(field)
		if value is Array:
			for index: int in value.size():
				value[index] = mapping.get(value[index], value[index])
		elif not value.is_empty():
			resource.set(field, mapping.get(value, value))


func _unique_id(base: StringName, taken: Dictionary) -> StringName:
	var candidate := base
	var suffix := 2
	while taken.has(candidate):
		candidate = StringName("%s_%d" % [base, suffix])
		suffix += 1
	return candidate


func _valid_id(id: StringName) -> bool:
	var value := String(id)
	return not value.is_empty() and not " " in value and not "\t" in value and not "\r" in value and not "\n" in value


func _is_resource_file(path: String) -> bool:
	return path.get_extension().to_lower() in ["tres", "res"]
