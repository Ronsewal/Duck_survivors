extends SceneTree

const RUNTIME_INPUT := "res://.godot/toolkit_runtime_probe.json"


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if not FileAccess.file_exists(RUNTIME_INPUT):
		_fail("The editor did not provide the saved map for the toolkit runtime probe")
		return
	var authored: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(RUNTIME_INPUT))
	var level := preload("res://scenes/core_level.tscn").instantiate()
	level.map_scene = load(authored["map"]) as PackedScene
	if level.map_scene == null:
		level.free()
		_fail("The new game process cannot open the authored map")
		return
	root.add_child(level)
	current_scene = level
	var slot := level.map.get_node_or_null(NodePath(authored["slot"])) as BuildingSlot
	if level.player == null or slot == null or not slot.is_built():
		_fail("The new game process did not load the authored building slot")
		return
	var upgrade := slot.building.upgrades.get_node_data(StringName(authored["upgrade"]))
	if upgrade == null or upgrade.perk_assignments.size() != 1 or upgrade.perk_assignments[0].value != 6:
		_fail("The saved upgrade and its perk strength did not persist into the new game process")
		return
	level.pause_controller.pause_on_focus_loss = false
	level.pause_controller.reset()
	level.player.set_physics_process(false)
	level.player.global_position = slot.global_position
	var panel: ConstructionPanel = level.construction_ui
	for locale: String in ["ru", "en"]:
		TranslationServer.set_locale(locale)
		# Proximity and recalc run through the same frames as gameplay.
		for frame: int in 3:
			await process_frame
		if not panel.is_open() or panel.selected != slot:
			_fail("The authored building did not open its construction panel in %s" % locale)
			return
		panel.more.pressed.emit()
		var perk_visible := _has_label(panel, authored["perk"])
		if panel.upgrade_list.visible:
			panel.upgrade_list.pressed.emit()
		if not _has_label(panel, authored["upgrade"]) or not perk_visible:
			_fail("The construction panel did not show the editor-authored upgrade and perk in %s" % locale)
			return
		var expanded_button := panel.upgrade_list if panel.upgrade_list.visible else panel.more
		expanded_button.pressed.emit()
		print("TOOLKIT RUNTIME PASS Authored upgrade and perk shown in ", locale)
	level.queue_free()
	await process_frame
	print("TOOLKIT RUNTIME RESULT: 2 checks, 0 failures")
	quit(0)


func _has_label(panel: ConstructionPanel, fragment: String) -> bool:
	for label: Label in panel.find_children("*", "Label", true, false):
		if label.is_visible_in_tree() and fragment in label.text:
			return true
	return false


func _fail(message: String) -> void:
	push_error(message)
	quit(1)
