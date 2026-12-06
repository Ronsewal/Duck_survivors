@tool
extends "res://addons/designer_toolkit/combat_resource_editor.gd"

const Assignments = preload("res://addons/designer_toolkit/perk_assignments.gd")
var plugin: EditorPlugin
var source: BuildingData
var base_value := 10.0
var result: Label
var distance := 0.0


func resource_types() -> PackedStringArray:
	return ["PerkData"]


func save_directory() -> String:
	return "res://data/perks"


func build_tabs() -> void:
	var perk := selected as PerkData
	var general := tab("Modifier")
	add_fields(general, perk, ["id", "display_name", "description", "icon", "target"], ["target"])
	var stats := PerkData.ABILITY_STATS.duplicate()
	if perk.target == PerkData.Target.PLAYER:
		stats = PerkData.PLAYER_STATS.duplicate()
	elif perk.target == PerkData.Target.DEFENSE:
		stats.append_array(PerkData.DEFENSE_STATS)
	var select_stat := OptionButton.new()
	for stat: String in stats:
		select_stat.add_item(stat)
	select_stat.select(stats.find(perk.stat))
	select_stat.item_selected.connect(func(index: int) -> void:
		perk.stat = stats[index]
		update_preview())
	caption(general, "Stat")
	general.add_child(select_stat)
	add_fields(general, perk, ["operation", "value", "local_radius", "required_upgrades"])
	match perk.target:
		PerkData.Target.ABILITY: add_fields(general, perk, ["ability_id"])
		PerkData.Target.TAG: add_fields(general, perk, ["ability_tag"])
		PerkData.Target.DEFENSE: add_fields(general, perk, ["defense_building_ids"])
	var assignments := tab("Assignments")
	var links := Assignments.new()
	links.fixed_perk = perk
	links.building = source
	links.history = plugin.get_undo_redo()
	caption(assignments, "Building providing this perk")
	resource_picker(assignments, "BuildingData", source, func(value: Resource) -> void:
		source = value as BuildingData
		links.set_building(source)
		update_preview())
	assignments.add_child(links)
	var preview_tab := tab("Preview")
	caption(preview_tab, "Base stat before this source")
	var base := spin_box(0, 1000000, base_value, 0.01)
	base.value_changed.connect(func(value: float) -> void:
		base_value = value
		update_preview())
	preview_tab.add_child(base)
	caption(preview_tab, "Distance to source (world units)")
	var range_input := spin_box(0, 100000, distance, 1)
	range_input.value_changed.connect(func(value: float) -> void:
		distance = value
		update_preview())
	preview_tab.add_child(range_input)
	result = caption(preview_tab, "")


func update_preview() -> void:
	if not is_instance_valid(result) or selected == null:
		return
	var perk := selected as PerkData
	var active := perk.local_radius <= 0 or distance <= perk.local_radius
	var stats := StatBlock.new()
	var values := PackedStringArray()
	var modifiers: Array[StatModifier] = []
	if source == null:
		values.append("Default %s · %s" % [perk.id, perk.value])
		modifiers.append(StatModifier.new(StringName(perk.stat), perk.value, perk.operation as StatModifier.Operation))
	elif BuildingData.Module.PERK in source.modules:
		for entry in source.perks:
			if entry == perk:
				values.append("%s · %s" % [source.id, perk.value])
				modifiers.append(StatModifier.new(StringName(perk.stat), perk.value, perk.operation as StatModifier.Operation))
		for entry in source.perk_assignments:
			if entry != null and entry.perk == perk:
				values.append("%s · %s" % [source.id, entry.value])
				modifiers.append(StatModifier.new(StringName(perk.stat), entry.value, perk.operation as StatModifier.Operation))
	if active:
		stats.set_source(&"preview", modifiers)
	result.text = "%s: %.3f → %.3f\n%s\n%s" % [perk.stat, base_value, stats.resolve(StringName(perk.stat), base_value), "\n".join(values), "Within range" if active else "Outside local radius"]
	result.text += "\nAssumes a built source, matching recipient and fulfilled upgrade conditions."


func _save_to(path: String) -> Error:
	if _validate():
		return super._save_to(path)
	return ERR_INVALID_DATA


func launch_sandbox() -> String:
	if source == null:
		return "Choose the source building in Assignments to test this perk."
	return load("res://addons/designer_toolkit/sandbox_launcher.gd").play({"building": source})
