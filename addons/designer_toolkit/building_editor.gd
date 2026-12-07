@tool
extends "res://addons/designer_toolkit/combat_resource_editor.gd"

const Graph = preload("res://addons/designer_toolkit/upgrade_graph.gd")
const Assignments = preload("res://addons/designer_toolkit/perk_assignments.gd")
var plugin: EditorPlugin
var preview_canvas: Control
var metrics: Label
var modified := {}


func _ready() -> void:
	super._ready()
	EditorInterface.get_inspector().property_edited.connect(_inspector_changed)


func _inspector_changed(_property: String) -> void:
	var item := EditorInterface.get_inspector().get_edited_object()
	if item is UpgradeTree or item is UpgradeNodeData:
		_mark_modified(item.resource_path.get_slice("::", 0))


func _mark_modified(path: String) -> void:
	if path.begins_with("res://"):
		modified[path] = true
	elif selected is BuildingData and selected.upgrades != null and not selected.upgrades.is_built_in():
		modified[selected.upgrades.resource_path] = true


func _watch(item: Resource) -> void:
	var callback := _mark_modified.bind(item.resource_path.get_slice("::", 0))
	if not item.changed.is_connected(callback):
		item.changed.connect(callback)


func resource_types() -> PackedStringArray:
	return ["BuildingData"]


func save_directory() -> String:
	return "res://data/buildings"


func build_tabs() -> void:
	var building := selected as BuildingData
	add_fields(tab("General"), building, ["id", "display_name", "description"])
	add_fields(tab("Geometry"), building, ["footprint", "hitbox_size", "blocks_movement"])
	add_fields(tab("Stats"), building, ["max_health", "armor", "targetable", "construction_cost", "production_per_night"])
	var modules := tab("Modules")
	for key: String in BuildingData.Module.keys():
		var value: BuildingData.Module = BuildingData.Module[key]
		var check := CheckBox.new()
		check.text = key.capitalize()
		check.button_pressed = value in building.modules
		check.toggled.connect(func(on: bool) -> void:
			var next := building.modules.duplicate()
			if on:
				next.append(value)
			else:
				next.erase(value)
			_change(building, "modules", next))
		modules.add_child(check)
	caption(modules, "Healing configuration")
	resource_picker(modules, "HealingData", building.healing, func(value: Resource) -> void: _change(building, "healing", value))
	add_button(modules, "Edit weapon mounts in Inspector", func() -> void: EditorInterface.inspect_object(building, "defenses"))
	caption(modules, "Garrison configuration")
	resource_picker(modules, "GarrisonData", building.garrison, func(value: Resource) -> void:
		_change(building, "garrison", value)
		rebuild_tabs.call_deferred())
	if building.garrison != null:
		if not building.garrison.is_built_in():
			_watch(building.garrison)
		add_fields(modules, building.garrison, ["soldier_limit", "replacement_interval", "soldier"])
	var graph_tab := tab("Upgrades")
	resource_picker(graph_tab, "UpgradeTree", building.upgrades, func(value: Resource) -> void:
		_change(building, "upgrades", value)
		rebuild_tabs.call_deferred())
	if building.upgrades == null:
		add_button(graph_tab, "Create tree", func() -> void:
			var data := UpgradeTree.new()
			data.id = library.suggest_id("%s_tree" % building.id)
			_change(building, "upgrades", data)
			rebuild_tabs.call_deferred())
	else:
		_watch(building.upgrades)
		for node in building.upgrades.nodes:
			if node != null:
				_watch(node)
		if not building.upgrades.is_built_in():
			caption(graph_tab, "Shared tree · %s" % building.upgrades.resource_path)
			add_button(graph_tab, "Make local copy", func() -> void:
				var copy := library.duplicate_resource(building.upgrades, library.suggest_id("%s_tree" % building.id))
				_change(building, "upgrades", copy)
				rebuild_tabs.call_deferred())
		var graph := Graph.new()
		graph.tree_data = building.upgrades
		graph.history = plugin.get_undo_redo()
		graph.library = library
		graph_tab.add_child(graph)
	var links := Assignments.new()
	links.building = building
	links.history = plugin.get_undo_redo()
	tab("Perks").add_child(links)
	add_fields(tab("Visuals"), building, ["texture", "destroyed_texture", "sprite_frames", "visual_scale", "visual_offset", "shadow_offset", "shadow_radii", "preview_color"])
	var test := tab("Test")
	preview_canvas = Control.new()
	preview_canvas.custom_minimum_size.y = 200
	test.add_child(preview_canvas)
	preview_canvas.draw.connect(_draw_preview)
	metrics = caption(test, "")
	add_button(test, "Test building", _play)


func _change(target: Resource, key: String, value: Variant) -> void:
	var history := plugin.get_undo_redo()
	history.create_action("Edit building %s" % key, UndoRedo.MERGE_DISABLE, target)
	history.add_undo_property(target, key, target.get(key))
	history.add_do_property(target, key, value)
	history.commit_action()
	update_preview()


func _save_to(path: String) -> Error:
	if not _validate():
		return ERR_INVALID_DATA
	var err := super._save_to(path)
	if err == OK:
		err = _save_linked_edits()
		if err != OK:
			status.text = "Could not save an edited building resource: %s" % error_string(err)
	return err


func _save_linked_edits() -> Error:
	var building := selected as BuildingData
	var resources: Array[Resource] = [building.garrison]
	var tree := building.upgrades
	if tree != null:
		resources.append(tree)
		resources.append_array(tree.nodes)
	for item: Resource in resources:
		if item != null and not item.is_built_in() and modified.has(item.resource_path):
			var err := ResourceSaver.save(item)
			if err != OK:
				return err
			modified.erase(item.resource_path)
	return OK


func _draw_preview() -> void:
	var data := selected as BuildingData
	if data == null or not is_instance_valid(preview_canvas):
		return
	var rings := {}
	if data.healing != null:
		rings[data.healing.radius] = Color.LIGHT_GREEN
	for perk in data.perks:
		if perk != null:
			rings[perk.local_radius] = Color.PLUM
	for assignment in data.perk_assignments:
		if assignment != null and assignment.perk != null:
			rings[assignment.perk.local_radius] = Color.PLUM
	var sectors: Array[Dictionary] = []
	var extent := maxf(data.footprint.length(), data.damage_size().length()) / 2
	for defense in data.defenses:
		if defense == null or defense.ability == null or defense.ability.levels.is_empty():
			continue
		var level := defense.ability.levels[clampi(defense.ability_level - 1, 0, defense.ability.levels.size() - 1)]
		if level == null:
			continue
		var radius := minf(level.attack_range, defense.maximum_range) if defense.maximum_range > 0 else level.attack_range
		sectors.append({"radius": radius, "start": deg_to_rad(defense.facing_degrees - defense.sector_degrees / 2), "end": deg_to_rad(defense.facing_degrees + defense.sector_degrees / 2)})
		extent = maxf(extent, radius)
	for radius: float in rings:
		extent = maxf(extent, radius)
	var center := preview_canvas.size / 2
	var scale_factor := minf(center.x, center.y) / maxf(1, extent + 5)
	for radius: float in rings:
		if radius > 0:
			preview_canvas.draw_arc(center, radius * scale_factor, 0, TAU, 64, rings[radius], 1, true)
	for sector in sectors:
		preview_canvas.draw_arc(center, maxf(0.1, sector.radius * scale_factor), sector.start, sector.end, 64, Color.SKY_BLUE, 1, true)
	preview_canvas.draw_rect(Rect2(center - data.footprint * scale_factor / 2, data.footprint * scale_factor), data.preview_color)
	var picture := ActorSprite.preview_texture(data.texture, data.sprite_frames, &"built")
	if picture != null:
		var image_size := picture.get_size() * data.visual_scale * scale_factor
		preview_canvas.draw_texture_rect(picture, Rect2(center + data.visual_offset * scale_factor - image_size / 2, image_size), false)
	preview_canvas.draw_rect(Rect2(center - data.damage_size() * scale_factor / 2, data.damage_size() * scale_factor), Color.GOLD, false, 2)


func update_preview() -> void:
	if not is_instance_valid(metrics):
		return
	var building := selected as BuildingData
	var dps := 0.0
	for defense in building.defenses:
		if defense != null and defense.ability != null and defense.ability.validate().is_empty():
			dps += AbilityDescriptions.theoretical_direct_dps(defense.ability, defense.ability_level, StatBlock.new())
	metrics.text = "Direct DPS %.2f (all mounts hit one target, no perks).\nIncome %d per intact night. %s" % [dps, building.production_per_night, "Payback %d nights before sale." % ceili(float(building.construction_cost) / building.production_per_night) if building.production_per_night > 0 else "No production payback."]
	preview_canvas.queue_redraw()


func launch_sandbox() -> String:
	var err := _save_linked_edits()
	if err != OK:
		return error_string(err)
	return load("res://addons/designer_toolkit/sandbox_launcher.gd").play({"building": selected})
