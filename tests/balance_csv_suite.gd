extends RefCounted

const Balance = preload("res://addons/designer_toolkit/balance_csv.gd")
const Library = preload("res://addons/designer_toolkit/resource_library.gd")
const Exchange = preload("res://scripts/runtime/designer_patch.gd")

class FailingWriter extends Balance:
	var attempts := 0

	func _save_owner(owner: GameData, path: String) -> Error:
		attempts += 1
		return ERR_FILE_CANT_WRITE if attempts == 2 else super._save_owner(owner, path)


static func run(_tree: SceneTree, check: Callable) -> void:
	var dir := "res://.local/csv_%d" % Time.get_ticks_usec()
	DirAccess.make_dir_recursive_absolute(dir)
	var lib := Library.new(dir)
	var ability := AbilityData.new()
	ability.id = &"csv_spell"
	ability.display_name = "Утка, \"Duck\""
	ability.levels = [AbilityLevelData.new()]
	ability.levels[0].damage = 0.123456789012345
	var economy := EconomyData.new()
	economy.id = &"csv_economy"
	var curve := ExperienceData.new()
	curve.id = &"csv_xp"
	for resource: GameData in [ability, economy, curve]:
		check.call(lib.save(resource, dir.path_join(String(resource.id) + ".tres")) == OK, "CSV fixture persists %s" % resource.id)
	var csv := Balance.new()
	csv.backup_root = dir.path_join(".backups")
	csv.index(lib)
	var path := dir.path_join("balance.csv")
	check.call(csv.export_to(path) == OK, "Balance table exports as UTF-8 CSV")
	var plan := csv.preview(path)
	check.call(plan.errors.is_empty() and plan.changes.is_empty(), "Quoted Russian/English text, exact decimal ability level, and XP table round-trip")
	var rows := [
		["1", "AbilityData", "csv_spell", "level.1.damage", "17.75"],
		["1", "EconomyData", "csv_economy", "starting_coins", "222"],
		["1", "ExperienceData", "csv_xp", "thresholds", "[2,8,15]"],
	]
	_write(path, rows)
	plan = csv.preview(path)
	check.call(plan.errors.is_empty() and plan.changes.size() == 3 and economy.starting_coins == 200, "Preview holds three proposed edits without touching live resources")
	var rollback := FailingWriter.new()
	rollback.backup_root = csv.backup_root
	rollback.index(lib)
	var original_hash := FileAccess.get_sha256(ability.resource_path)
	check.call(rollback.apply(rollback.preview(path)) == ERR_FILE_CANT_WRITE and rollback.attempts == 2, "Second file write failure triggers rollback")
	check.call(FileAccess.get_sha256(ability.resource_path) == original_hash and ability.levels[0].damage < 1 and economy.starting_coins == 200, "Rollback restores exact original bytes and live resources")
	check.call(csv.apply(plan) == OK and economy.starting_coins == 222 and curve.thresholds == [2,8,15], "Confirmed import applies full group and creates backup")
	var disk := ResourceLoader.load(ability.resource_path, "", ResourceLoader.CACHE_MODE_IGNORE) as AbilityData
	check.call(disk.levels[0].damage == 17.75 and disk.display_name == ability.display_name, "Imported values match reloaded runtime resources")
	for invalid: Array in [
		["2", "EconomyData", "csv_economy", "starting_coins", "3"],
		["1", "EconomyData", "csv_economy", "starting_coins", "3.5"],
		["1", "AbilityData", "csv_spell", "level.1.cooldown", "0"],
		["1", "ExperienceData", "csv_xp", "thresholds", "[2,-1]"],
		["1", "EconomyData", "missing_id", "starting_coins", "4"],
		["1", "AbilityData", "csv_spell", "script", "x"],
	]:
		_write(path, [rows[0], invalid])
		var bad := csv.preview(path)
		check.call(not bad.errors.is_empty() and csv.apply(bad) != OK and economy.starting_coins == 222, "Invalid CSV row rejected without a write: %s.%s" % [invalid[2], invalid[3]])
	_write(path, [rows[0], rows[0]])
	check.call(not csv.preview(path).errors.is_empty(), "Duplicate CSV address rejected")
	_write(path, [["1", "EconomyData", "csv_economy", "starting_coins", "25"]])
	plan = csv.preview(path)
	economy.starting_coins = 111
	check.call(csv.apply(plan) == ERR_BUSY and economy.starting_coins == 111, "Concurrent Inspector edit invalidates pending confirmation")
	for backup: String in [rollback.backup_dir, csv.backup_dir]:
		if not backup.is_empty():
			var saved_dir := backup.path_join(dir.trim_prefix("res://"))
			for name in DirAccess.get_files_at(saved_dir):
				DirAccess.remove_absolute(saved_dir.path_join(name))
			DirAccess.remove_absolute(saved_dir)
			DirAccess.remove_absolute(saved_dir.get_base_dir())
			DirAccess.remove_absolute(backup)
	DirAccess.remove_absolute(csv.backup_root)
	for filename: String in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(filename))
	DirAccess.remove_absolute(dir)


static func _write(path: String, rows: Array) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_csv_line(PackedStringArray(Exchange.HEADER))
	for row: Array in rows:
		file.store_csv_line(PackedStringArray(row))
