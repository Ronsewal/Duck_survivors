extends RefCounted
## Exchange format shared by the debug sandbox and the editor.

const PATH := "user://designer_patch.csv"
const HEADER := ["schema", "type", "id", "field", "value"]


static func format_value(value: Variant) -> String:
	if value is float:
		return JSON.stringify(value, "", true, true)
	if value is bool:
		return "true" if value else "false"
	if value is GameData:
		return String(value.id)
	return str(value) if value != null else ""


static func write_value(source: GameData, field: String, value: Variant, path: String = PATH) -> Error:
	if not OS.is_debug_build() or source == null or source.id.is_empty() or field.is_empty() or path.is_empty():
		return ERR_INVALID_PARAMETER
	var type: String = source.get_script().get_global_name()
	var records: Array[PackedStringArray] = []
	if FileAccess.file_exists(path):
		var previous := FileAccess.open(path, FileAccess.READ)
		if previous == null:
			return FileAccess.get_open_error()
		if previous.get_csv_line() != PackedStringArray(HEADER):
			return ERR_INVALID_DATA
		while previous.get_position() < previous.get_length():
			var row := previous.get_csv_line()
			if row.size() != HEADER.size() or row[0] != "1":
				return ERR_INVALID_DATA
			if row[1] != type or row[2] != String(source.id) or row[3] != field:
				records.append(row)
		previous.close()
	records.append(PackedStringArray(["1", type, String(source.id), field, format_value(value)]))
	var temp := "%s.%d.%d.tmp" % [path, OS.get_process_id(), Time.get_ticks_usec()]
	var file := FileAccess.open(temp, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_csv_line(PackedStringArray(HEADER))
	for row in records:
		file.store_csv_line(row)
	file.flush()
	var err := file.get_error()
	file.close()
	if err == OK:
		err = DirAccess.rename_absolute(temp, path)
	if err != OK and FileAccess.file_exists(temp):
		DirAccess.remove_absolute(temp)
	return err
