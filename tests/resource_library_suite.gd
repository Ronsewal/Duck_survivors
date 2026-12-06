extends RefCounted

const Library = preload("res://addons/designer_toolkit/resource_library.gd")


static func run(_tree: SceneTree, check: Callable) -> void:
	var library := Library.new()
	library.refresh()
	check.call("EnemyData" in library.type_names() and "BossData" in library.type_names(), "Toolkit discovers direct and inherited GameData types")
	var pistol := library.load_resource("res://data/abilities/pistol.tres") as AbilityData
	check.call(pistol != null and pistol in library.list_resources() and pistol in library.list_resources("AbilityData", "   "), "An empty search lists the full library or the selected resource type")
	check.call(pistol != null and pistol in library.list_resources("AbilityData", "  PISTOL  "), "Toolkit filters by exact type and case-insensitive ID")
	check.call(library.list_resources("EnemyData", "pistol").is_empty(), "Toolkit excludes other resource types from filtered results")
	var wave := library.load_resource("res://data/waves/progressive_demo.tres") as WaveData
	var copy := library.duplicate_resource(wave, &"library_wave_copy") as WaveData
	check.call(copy != null and copy.id == &"library_wave_copy", "Toolkit duplicates with the requested identity")
	if copy != null and wave != null:
		check.call(copy.events[0] != wave.events[0] and copy.events[0].id != wave.events[0].id, "Toolkit assigns fresh IDs to isolated embedded resources")
		check.call(copy.events[0].enemy == wave.events[0].enemy, "Toolkit retains external resource references")
		check.call(copy.events[1].condition_event_id == copy.events[0].id, "Toolkit remaps an internal dependency ID in the copy")
		var count := wave.events[0].count
		copy.events[0].count += 1
		check.call(wave.events[0].count == count and wave.id != copy.id, "Toolkit edits to a copy leave the original unchanged")
	var armory_tree := library.load_resource("res://data/buildings/armory_tree.tres") as UpgradeTree
	var tree_copy := library.duplicate_resource(armory_tree, &"library_tree_copy") as UpgradeTree
	check.call(tree_copy != null and tree_copy.nodes[1].prerequisites[0] == tree_copy.nodes[0].id, "Toolkit preserves copied upgrade prerequisites")
	var ability := library.create("AbilityData", &"library_new_ability") as AbilityData
	check.call(ability != null and ability.resource_path.is_empty(), "Toolkit creates a draft for Inspector editing")
	if ability != null:
		ability.selection_weight = -2.0
		var issue_found := false
		for issue: Dictionary in library.validate(ability):
			if issue.resource == ability and issue.id == ability.id and issue.field == "selection_weight":
				issue_found = true
		check.call(issue_found, "Toolkit field diagnostics carry the navigation target and stable ID")
		ability.id = &"pistol"
		issue_found = false
		for issue: Dictionary in library.validate(ability):
			if issue.field == "id" and "res://data/abilities/pistol.tres" in issue.message:
				issue_found = true
		check.call(issue_found, "Toolkit duplicate diagnostics identify the conflicting file")
	check.call(library.create("AbilityData", &"bad id") == null, "Toolkit rejects whitespace in IDs")
	check.call(library.create("AbilityData", &"fireball_burning_1") == null, "Toolkit reserves embedded IDs in the resource graph")
	check.call(library.suggest_id(&"pistol") != &"pistol", "Toolkit suggests an unused ID")
	_test_save(check)


static func _test_save(check: Callable) -> void:
	var directory := "res://.local/resource_library_%d" % Time.get_ticks_usec()
	var created := DirAccess.make_dir_recursive_absolute(directory)
	check.call(created == OK, "Toolkit save fixture directory is writable")
	if created != OK:
		return
	var library := Library.new(directory)
	var resource := library.create("EconomyData", &"library_new_economy") as EconomyData
	if resource != null:
		resource.display_name = "Evening budget"
		resource.starting_coins = 347
	var path := directory.path_join("test_economy.tres")
	check.call(library.save(resource, path) == OK, "Toolkit saves a new resource")
	var reopened := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as EconomyData
	check.call(reopened != null and reopened.starting_coins == 347, "Toolkit saved values survive a fresh disk load")
	check.call(library.list_resources("EconomyData", "evening").size() == 1, "Toolkit indexes saved resources by display name")
	var duplicate := library.duplicate_resource(resource, &"library_other_economy")
	check.call(library.save(duplicate, path) == ERR_ALREADY_EXISTS, "Toolkit does not overwrite another resource")
	if resource != null:
		resource.starting_coins = 405
		check.call(library.save(resource) == OK, "Toolkit saves edits to an existing resource")
		reopened = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as EconomyData
		check.call(reopened != null and reopened.starting_coins == 405, "Toolkit edits persist after reopening")
	_test_nested_validation(library, directory, check)
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(directory)


static func _test_nested_validation(library: Library, directory: String, check: Callable) -> void:
	var ability := library.create("AbilityData", &"library_ability_with_levels") as AbilityData
	var level := AbilityLevelData.new()
	level.damage = -1.0
	ability.levels = [level]
	var path := directory.path_join("test_ability.tres")
	check.call(library.save(ability, path) == OK, "Toolkit can save an incomplete draft with a valid ID")
	var issues := library.validate()
	check.call(issues.size() == 1, "Toolkit lists the nested validator error once despite the aggregate validator")
	if issues.size() == 1:
		var issue: Dictionary = issues[0]
		check.call(issue.resource == level and issue.id == ability.id and issue.path == path and issue.field == "levels[0]", "Toolkit locates the exact embedded resource and its owner ID, file and field")
	DirAccess.remove_absolute(path)
