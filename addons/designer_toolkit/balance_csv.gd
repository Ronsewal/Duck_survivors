@tool
extends RefCounted

const Library = preload("res://addons/designer_toolkit/resource_library.gd")
const Exchange = preload("res://scripts/runtime/designer_patch.gd")
const REFERENCES := {"enemy": "EnemyData", "elite_enemy": "EnemyData", "starting_ability": "AbilityData", "attack": "AttackData", "loot": "LootTable"}
var roots: Array[GameData] = []
var ids := {}
var fields := {}
var index_errors := PackedStringArray()
var backup_root := "user://designer_backups"
var backup_dir := ""
var indexed_library: Library


func index(library: Library) -> void:
	indexed_library = library
	roots = library.list_resources()
	fields.clear()
	ids.clear()
	index_errors.clear()
	for entry: Dictionary in library._graph(roots).values():
		var data := entry.resource as GameData
		if data == null:
			continue
		if data.id.is_empty() or ids.has(data.id):
			index_errors.append("Missing or duplicate resource ID '%s' in %s" % [data.id, entry.path])
			continue
		ids[data.id] = data
		var type: String = data.get_script().get_global_name()
		if not (data is EnemyData or data is AttackData or data is LootTable or data is AbilityData or data is WaveData or data is SpawnEvent or data is BuildingData or data is PlayerData or data is ExperienceData or data is EconomyData or data is PerkData):
			continue
		var columns := {}
		fields[data.id] = columns
		_collect(columns, data, type, entry.path, "")
		if data is AbilityData:
			for i in data.levels.size():
				var level: AbilityLevelData = data.levels[i]
				if level != null and level.is_built_in():
					_collect(columns, level, type, entry.path, "level.%d." % (i + 1))


func _collect(columns: Dictionary, resource: Resource, type: String, path: String, prefix: String) -> void:
	for prop in resource.get_property_list():
		if not (int(prop.usage) & PROPERTY_USAGE_SCRIPT_VARIABLE and int(prop.usage) & PROPERTY_USAGE_STORAGE):
			continue
		var name := String(prop.name)
		if name == "id" or name == "description":
			continue
		if prop.type in [TYPE_INT, TYPE_FLOAT, TYPE_BOOL, TYPE_STRING, TYPE_STRING_NAME] or (name in REFERENCES and prop.type == TYPE_OBJECT) or (name == "thresholds" and resource is ExperienceData):
			columns[prefix + name] = {"resource": resource, "prop": name, "kind": prop.type, "owner": path, "type": type}


func _text(value: Variant) -> String:
	if value is Array:
		return JSON.stringify(value)
	return Exchange.format_value(value)


func export_to(path: String) -> Error:
	if not index_errors.is_empty() or path.get_extension().to_lower() != "csv":
		return ERR_INVALID_DATA
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_csv_line(PackedStringArray(Exchange.HEADER))
	var sorted := fields.keys()
	sorted.sort()
	for id: StringName in sorted:
		for key: String in fields[id]:
			var field: Dictionary = fields[id][key]
			file.store_csv_line(PackedStringArray(["1", field.type, id, key, _text(field.resource.get(field.prop))]))
	file.flush()
	return file.get_error()


func preview(path: String) -> Dictionary:
	var changes: Array[Dictionary] = []
	var errors := index_errors.duplicate()
	var plan := {"errors": errors, "changes": changes, "hashes": {}, "source": path, "digest": ""}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_csv_line() != PackedStringArray(Exchange.HEADER):
		errors.append("Expected a UTF-8 CSV with schema,type,id,field,value.")
		return plan
	plan.digest = FileAccess.get_sha256(path)
	var seen := {}
	var row_number := 1
	while file.get_position() < file.get_length():
		var row := file.get_csv_line()
		row_number += 1
		if row.size() != 5 or row[0] != "1":
			errors.append("Row %d: unsupported version or column count." % row_number)
			continue
		var id := StringName(row[2])
		var field: Dictionary = fields.get(id, {}).get(row[3], {})
		var address := [id, row[3]]
		if field.is_empty() or field.type != row[1] or seen.has(address):
			errors.append("Row %d: unknown or repeated type/ID/field %s %s %s." % [row_number, row[1], id, row[3]])
			continue
		seen[address] = true
		var decoded := _decode(field, row[4])
		if decoded.is_empty():
			errors.append("Row %d: invalid value for %s.%s." % [row_number, id, row[3]])
			continue
		var before: Variant = field.resource.get(field.prop)
		if before != decoded[0]:
			changes.append({"id": id, "key": row[3], "field": field, "before": before, "after": decoded[0]})
			if not plan.hashes.has(field.owner):
				plan.hashes[field.owner] = FileAccess.get_sha256(field.owner)
	if errors.is_empty() and not changes.is_empty():
		errors.append_array(_validate_drafts(changes))
	return plan


func _decode(field: Dictionary, text: String) -> Array:
	match int(field.kind):
		TYPE_STRING: return [text]
		TYPE_STRING_NAME: return [StringName(text)]
		TYPE_BOOL:
			if text in ["true", "false"]:
				return [text == "true"]
		TYPE_INT:
			if text.is_valid_int() and str(text.to_int()) == text:
				return [text.to_int()]
		TYPE_FLOAT:
			if text.is_valid_float() and is_finite(text.to_float()):
				return [text.to_float()]
		TYPE_OBJECT:
			if text.is_empty():
				return [null]
			var target: GameData = ids.get(StringName(text))
			if target != null and not target.is_built_in() and is_instance_of(target, _reference_script(field.prop)):
				return [target]
			var current: GameData = field.resource.get(field.prop)
			if current != null and String(current.id) == text:
				return [current]
		TYPE_ARRAY:
			var parser := JSON.new()
			if parser.parse(text) != OK or not parser.data is Array:
				return []
			var values: Array[int] = []
			for value: Variant in parser.data:
				if not (value is float or value is int) or value != floor(value) or value <= 0 or value > 2147483647:
					return []
				values.append(int(value))
			return [values]
	return []


func _reference_script(property: String) -> Script:
	match REFERENCES[property]:
		"EnemyData": return EnemyData
		"AbilityData": return AbilityData
		"AttackData": return AttackData
	return LootTable


func _validate_drafts(changes: Array[Dictionary]) -> PackedStringArray:
	# Clone shared references once, including external files, so parent validators
	# see the whole proposed transaction while inspectors keep their current data.
	var copies := {}
	var drafts: Array[GameData] = []
	for root in roots:
		drafts.append(_clone(root, copies))
	for change in changes:
		var field: Dictionary = change.field
		var draft: Resource = copies[field.resource]
		var after: Variant = change.after
		draft.set(field.prop, copies.get(after, after) if after is Resource else after)
	var existing := DataCatalog.validate(roots)
	var errors := PackedStringArray()
	for message in DataCatalog.validate(drafts):
		if message not in existing:
			errors.append(message)
	for change in changes:
		var resource: Resource = copies[change.field.resource]
		if resource.has_method("validate"):
			for message: String in resource.validate():
				var detail := "%s: %s" % [change.id, message]
				if detail not in errors:
					errors.append(detail)
	return errors


func _clone(source: Resource, copies: Dictionary) -> Resource:
	if source == null or source.get_script() == null:
		return source
	if copies.has(source):
		return copies[source]
	var copy := source.duplicate(false)
	copies[source] = copy
	for prop in source.get_property_list():
		if not (int(prop.usage) & PROPERTY_USAGE_SCRIPT_VARIABLE and int(prop.usage) & PROPERTY_USAGE_STORAGE):
			continue
		var value: Variant = source.get(prop.name)
		if value is Resource:
			copy.set(prop.name, _clone(value, copies))
		elif value is Array:
			var list: Array = value.duplicate()
			for i in list.size():
				if list[i] is Resource:
					list[i] = _clone(list[i], copies)
			copy.set(prop.name, list)
	return copy


func apply(plan: Dictionary) -> Error:
	if not plan.errors.is_empty() or plan.changes.is_empty():
		return ERR_INVALID_DATA
	if FileAccess.get_sha256(plan.source) != plan.digest:
		return ERR_BUSY
	for path: String in plan.hashes:
		if not FileAccess.file_exists(path) or FileAccess.get_sha256(path) != plan.hashes[path]:
			return ERR_BUSY
	indexed_library.refresh()
	index(indexed_library)
	var current := preview(plan.source)
	if not current.errors.is_empty() or current.changes.size() != plan.changes.size():
		return ERR_BUSY
	for i in plan.changes.size():
		var checked: Dictionary = current.changes[i]
		var previous: Dictionary = plan.changes[i]
		if previous.id != checked.id or previous.key != checked.key or previous.field.resource != checked.field.resource or previous.before != checked.before or previous.after != checked.after:
			return ERR_BUSY
	var owners := {}
	for root in roots:
		if plan.hashes.has(root.resource_path):
			owners[root.resource_path] = root
	if owners.size() != plan.hashes.size():
		return ERR_FILE_NOT_FOUND
	var backup := backup_root.path_join("%d_%d_%d" % [Time.get_unix_time_from_system(), OS.get_process_id(), Time.get_ticks_usec()])
	var err := DirAccess.make_dir_recursive_absolute(backup)
	if err != OK:
		return err
	for path: String in owners:
		var dest := backup.path_join(path.trim_prefix("res://"))
		err = DirAccess.make_dir_recursive_absolute(dest.get_base_dir())
		if err == OK:
			err = DirAccess.copy_absolute(path, dest)
		if err != OK:
			return err
	backup_dir = ProjectSettings.globalize_path(backup)
	for change: Dictionary in plan.changes:
		change.field.resource.set(change.field.prop, change.after)
	var attempted: Array[String] = []
	for path: String in owners:
		attempted.append(path)
		err = _save_owner(owners[path], path)
		if err != OK:
			for change: Dictionary in plan.changes:
				change.field.resource.set(change.field.prop, change.before)
			for dest in attempted:
				if DirAccess.copy_absolute(backup.path_join(dest.trim_prefix("res://")), dest) != OK:
					err = ERR_FILE_CANT_WRITE
			return err
	for change: Dictionary in plan.changes:
		change.field.resource.emit_changed()
	return OK


func _save_owner(owner: GameData, path: String) -> Error:
	return ResourceSaver.save(owner, path)
