extends RefCounted

const Balance = preload("res://addons/designer_toolkit/balance_csv.gd")
const Library = preload("res://addons/designer_toolkit/resource_library.gd")
const Patch = preload("res://scripts/runtime/designer_patch.gd")


static func run(_tree: SceneTree, check: Callable) -> void:
	var directory := "res://.local/designer_patch_%d" % Time.get_ticks_usec()
	var created := DirAccess.make_dir_recursive_absolute(directory)
	check.call(created == OK, "Designer CSV fixture directory is writable")
	if created != OK:
		return
	_full_catalog(directory, check)
	if OS.is_debug_build():
		_patch(directory, check)
	for name: String in DirAccess.get_files_at(directory):
		DirAccess.remove_absolute(directory.path_join(name))
	DirAccess.remove_absolute(directory)


static func _full_catalog(directory: String, check: Callable) -> void:
	var library := Library.new()
	library.refresh()
	var balance := Balance.new()
	balance.index(library)
	check.call(balance.index_errors.is_empty() and not balance.fields.is_empty(), "Full project catalog is indexed for CSV exchange")
	var path := directory.path_join("project_balance.csv")
	var exported := balance.export_to(path)
	check.call(exported == OK, "The complete project catalog exports to CSV")
	if exported == OK:
		var plan := balance.preview(path)
		check.call(plan.errors.is_empty() and plan.changes.is_empty(), "Full export previews without changes or errors")


static func _patch(directory: String, check: Callable) -> void:
	var library := Library.new(directory)
	var first := EconomyData.new()
	var second := EconomyData.new()
	first.id = &"patch_first_economy"
	second.id = &"patch_second_economy"
	var first_path := directory.path_join("first_economy.tres")
	var second_path := directory.path_join("second_economy.tres")
	var first_saved := library.save(first, first_path)
	var second_saved := library.save(second, second_path)
	check.call(first_saved == OK and second_saved == OK, "The patch fixture saves two isolated resources")
	if first_saved != OK or second_saved != OK:
		return
	var path := directory.path_join("runtime_patch.csv")
	var initial := Patch.write_value(first, "starting_coins", 310, path)
	var appended := Patch.write_value(second, "starting_coins", 420, path)
	var replaced := Patch.write_value(first, "starting_coins", 515, path)
	check.call(initial == OK and appended == OK and replaced == OK, "Sandbox appends independent patch entries and replaces an existing entry")
	var balance := Balance.new()
	balance.backup_root = directory.path_join("backups")
	balance.index(library)
	var plan := balance.preview(path)
	var values := {}
	for change: Dictionary in plan.changes:
		values[change.id] = change.after
	check.call(plan.errors.is_empty() and plan.changes.size() == 2 and values.get(first.id) == 515 and values.get(second.id) == 420, "Preview keeps both resource IDs with the last value for the replaced field")
	check.call(first.starting_coins == 200 and second.starting_coins == 200, "Recording and previewing a patch leave the source resources intact")
	var applied := balance.apply(plan)
	check.call(applied == OK, "Confirm import applies the runtime patch")
	var first_reopened := ResourceLoader.load(first_path, "Resource", ResourceLoader.CACHE_MODE_IGNORE) as EconomyData
	var second_reopened := ResourceLoader.load(second_path, "Resource", ResourceLoader.CACHE_MODE_IGNORE) as EconomyData
	check.call(first_reopened != null and second_reopened != null and first_reopened.starting_coins == 515 and second_reopened.starting_coins == 420, "The patched values survive reopening the two resource files")
	if not balance.backup_dir.is_empty():
		var first_backup := balance.backup_dir.path_join(first_path.trim_prefix("res://"))
		var second_backup := balance.backup_dir.path_join(second_path.trim_prefix("res://"))
		DirAccess.remove_absolute(first_backup)
		DirAccess.remove_absolute(second_backup)
		DirAccess.remove_absolute(first_backup.get_base_dir())
		DirAccess.remove_absolute(first_backup.get_base_dir().get_base_dir())
		DirAccess.remove_absolute(balance.backup_dir)
	DirAccess.remove_absolute(balance.backup_root)
