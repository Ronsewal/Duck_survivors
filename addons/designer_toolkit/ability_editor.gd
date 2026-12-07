@tool
extends "res://addons/designer_toolkit/combat_resource_editor.gd"

const CombatPreview = preload("res://addons/designer_toolkit/combat_preview.gd")
const SandboxLauncher = preload("res://addons/designer_toolkit/sandbox_launcher.gd")
const IDENTITY := ["id", "display_name", "description", "tags"]
const SELECTION := ["enabled", "selection_weight", "max_level", "min_player_level", "prerequisites", "exclusive_group", "evolution_from"]
const TARGETING := ["targeting", "requires_line_of_sight", "targets_ground", "targets_flying", "delivery"]
const COMMON_LEVEL := ["damage", "knockback", "critical_chance", "critical_multiplier"]
const INTEGERS := ["amount", "pierce", "bounce", "knockback_collisions", "breath_ticks", "breath_core_ticks"]
const TOGGLES := ["repeat_hits", "aura_periodic", "global_ricochet"]

var _rank := 1
var _grant_at_launch := true
var _preview: CombatPreview
var _preview_text: Label
var _table: Tree
var _column_fields := PackedStringArray()


static func level_fields(ability: AbilityData) -> PackedStringArray:
	var result := PackedStringArray(COMMON_LEVEL)
	var persistent := ability.delivery in [AbilityData.Delivery.AURA, AbilityData.Delivery.ORBIT]
	if not persistent:
		result.append_array(["cooldown", "attack_range"])
	match ability.delivery:
		AbilityData.Delivery.PROJECTILE:
			result.append_array(["amount", "projectile_speed", "lifetime", "pierce", "bounce", "homing_strength", "spread_degrees"])
			result.append_array(["muzzle_spacing", "bounce_range", "global_ricochet", "impact_area_radius", "impact_area_duration", "impact_area_damage", "impact_area_interval"])
		AbilityData.Delivery.MELEE:
			result.append_array(["swing_degrees", "knockback_collisions"])
			result.append_array(["duration", "breath_ticks", "breath_core_duration", "breath_core_ticks", "breath_core_range", "breath_core_degrees", "breath_finish_damage"])
		AbilityData.Delivery.AREA:
			result.append_array(["area_radius", "duration", "hit_interval", "repeat_hits"])
		AbilityData.Delivery.AURA:
			result.append_array(["area_radius", "hit_interval", "repeat_hits", "aura_periodic"])
		AbilityData.Delivery.ORBIT:
			result.append_array(["amount", "orbit_radius", "orbit_outer_radius", "orbit_speed", "blade_radius", "hit_interval", "repeat_hits"])
		AbilityData.Delivery.CHAIN:
			result.append_array(["amount", "chain_jump_range", "chain_damage_multiplier", "chain_flash_duration", "chain_link_duration", "chain_link_width", "chain_link_damage"])
		AbilityData.Delivery.BEAM:
			result.append_array(["beam_length", "beam_width", "duration", "hit_interval", "repeat_hits", "beam_flash_duration", "beam_scan_duration", "beam_scan_min_degrees", "beam_scan_max_degrees"])
		AbilityData.Delivery.DEPLOYABLE:
			result.append_array(["deployable_kind", "area_radius", "lifetime", "hit_interval", "repeat_hits"])
			for level: AbilityLevelData in ability.levels:
				if level != null and level.deployable_kind == AbilityLevelData.DeployableKind.MINE:
					result.append_array(["mine_trigger_radius", "mine_arm_time", "mine_pull_duration", "mine_pull_radius", "mine_pull_speed"])
					break
			for level: AbilityLevelData in ability.levels:
				if level != null and level.deployable_kind == AbilityLevelData.DeployableKind.TURRET:
					result.append("projectile_speed")
					break
	if "area_radius" not in result and _uses_level_area(ability):
		result.append("area_radius")
	return result


static func _uses_level_area(ability: AbilityData) -> bool:
	if ability.targeting == AbilityData.Targeting.ENEMY_CLUSTER:
		return true
	var all_effects: Array[EffectData] = ability.effects.duplicate()
	for level: AbilityLevelData in ability.levels:
		if level != null:
			all_effects.append_array(level.effects)
	for effect: EffectData in all_effects:
		if effect != null and effect.kind == EffectData.Kind.EXPLOSION and is_zero_approx(effect.area_radius):
			return true
	return false


func resource_types() -> PackedStringArray:
	return ["AbilityData"]


func save_directory() -> String:
	return "res://data/abilities"


func author_new(resource: GameData) -> void:
	var ability := resource as AbilityData
	ability.display_name = String(ability.id).capitalize()
	initialize_levels(ability)


static func initialize_levels(ability: AbilityData) -> void:
	for index: int in 5:
		ability.levels.append(AbilityLevelData.new())


static func update_level_number(level: AbilityLevelData, field: String, value: String) -> bool:
	if field in INTEGERS:
		if not value.is_valid_int():
			return false
		level.set(field, int(value))
	else:
		if not value.is_valid_float() or not is_finite(float(value)):
			return false
		level.set(field, float(value))
	return true


func build_tabs() -> void:
	var ability := selected as AbilityData
	var general := tab("General")
	add_fields(general, ability, IDENTITY + SELECTION, ["max_level"])
	add_fields(general, ability, ["armory_affix", "armory_affix_description"])
	_research(general, ability)
	var mechanics := tab("Mechanics")
	add_fields(mechanics, ability, TARGETING, ["delivery", "targeting"])
	if ability.delivery == AbilityData.Delivery.ORBIT:
		add_fields(mechanics, ability, ["sweep_orbit"])
	caption(mechanics, "Aura and Orbit use Self. Chain needs an enemy target.")
	var presentation := tab("Presentation")
	add_fields(presentation, ability, ["icon", "projectile_color"])
	if ability.delivery == AbilityData.Delivery.PROJECTILE:
		add_fields(presentation, ability, ["projectile_radius", "projectile_texture"])
	if ability.delivery in [AbilityData.Delivery.CHAIN, AbilityData.Delivery.BEAM]:
		add_fields(presentation, ability, ["attack_origin_offset", "emitter_texture", "emitter_pivot", "emitter_exit", "emitter_scale", "phase_texture"])
	elif ability.delivery == AbilityData.Delivery.ORBIT:
		add_fields(presentation, ability, ["weapon_art", "detail_texture"])
	elif ability.delivery == AbilityData.Delivery.DEPLOYABLE:
		add_fields(presentation, ability, ["phase_texture", "phase_pivot", "detail_texture"])
	elif ability.delivery == AbilityData.Delivery.MELEE:
		add_fields(presentation, ability, ["attack_origin_offset", "phase_texture", "secondary_phase_texture", "phase_pivot", "phase_frames", "phase_fps", "detail_texture"])
	_levels_tab(ability)
	_effects_tab(ability)
	_preview_tab(ability)


func _research(parent: VBoxContainer, ability: AbilityData) -> void:
	for index: int in ability.research_requirements.size():
		var requirement := ability.research_requirements[index]
		var row := HFlowContainer.new()
		parent.add_child(row)
		caption(row, "Research condition %d" % (index + 1))
		add_button(row, "Remove", func() -> void:
			ability.research_requirements.remove_at(index)
			rebuild_tabs.call_deferred()
		)
		if requirement != null:
			add_fields(parent, requirement, ["building_id", "upgrade_id", "minimum_upgrade_level"])
	add_button(parent, "Add Research Condition", func() -> void:
		ability.research_requirements.append(ResearchRequirement.new())
		rebuild_tabs.call_deferred()
	)


func _levels_tab(ability: AbilityData) -> void:
	var content := tab("Levels")
	var row := HFlowContainer.new()
	content.add_child(row)
	add_button(row, "Add Rank", func() -> void:
		var previous: AbilityLevelData = ability.levels.back() if not ability.levels.is_empty() else null
		var next := previous.duplicate() as AbilityLevelData if previous != null else AbilityLevelData.new()
		next.effects = []
		ability.levels.append(next)
		rebuild_tabs.call_deferred()
	)
	add_button(row, "Remove Selected Rank", func() -> void:
		var item := _table.get_selected()
		if item != null:
			ability.levels.remove_at(item.get_metadata(0))
			rebuild_tabs.call_deferred()
	)
	_table = Tree.new()
	_table.hide_root = true
	_table.column_titles_visible = true
	_table.custom_minimum_size.y = 190
	_table.select_mode = Tree.SELECT_SINGLE
	_column_fields = level_fields(ability)
	_table.columns = _column_fields.size() + 1
	_table.set_column_title(0, "Rank")
	_table.set_column_custom_minimum_width(0, 52)
	_table.set_column_expand(0, false)
	_table.set_column_clip_content(0, true)
	for column: int in range(1, _table.columns):
		_table.set_column_title(column, _column_fields[column - 1].capitalize())
		_table.set_column_custom_minimum_width(column, 120)
		_table.set_column_expand(column, false)
		_table.set_column_clip_content(column, true)
	content.add_child(_table)
	var root_item := _table.create_item()
	for index: int in ability.levels.size():
		var item := _table.create_item(root_item)
		item.set_text(0, str(index + 1))
		item.set_metadata(0, index)
		if ability.levels[index] != null:
			_fill_rank(item, ability.levels[index])
		else:
			item.set_text(0, "%d: Missing" % (index + 1))
	_table.item_edited.connect(_edit_level_cell)


func _fill_rank(item: TreeItem, level: AbilityLevelData) -> void:
	for column: int in range(1, _table.columns):
		var field := _column_fields[column - 1]
		var value: Variant = level.get(field)
		if field in TOGGLES:
			item.set_cell_mode(column, TreeItem.CELL_MODE_CHECK)
			item.set_checked(column, value)
		elif field == "deployable_kind":
			item.set_cell_mode(column, TreeItem.CELL_MODE_RANGE)
			item.set_text(column, "Mine,Trap,Turret")
			item.set_range(column, value)
		else:
			item.set_text(column, str(value))
		item.set_editable(column, true)


func _edit_level_cell() -> void:
	var item := _table.get_edited()
	var column := _table.get_edited_column()
	if item == null or column < 1:
		return
	var ability := selected as AbilityData
	var level := ability.levels[int(item.get_metadata(0))]
	var field := _column_fields[column - 1]
	if field in TOGGLES:
		level.set(field, item.is_checked(column))
	elif field == "deployable_kind":
		level.set(field, int(item.get_range(column)))
		rebuild_tabs.call_deferred()
	elif not update_level_number(level, field, item.get_text(column)):
		status.text = "Enter a valid numeric value for %s." % field.capitalize()
		item.set_text(column, str(level.get(field)))
	update_preview()


func _effects_tab(ability: AbilityData) -> void:
	var content := tab("Effects")
	_effect_list(content, ability, ability, "All Ranks", "effect")
	for index: int in ability.levels.size():
		var level := ability.levels[index]
		if level != null:
			_effect_list(content, ability, level, "Rank %d" % (index + 1), "rank_%d_effect" % (index + 1))


func _effect_list(parent: VBoxContainer, ability: AbilityData, owner: Resource, title: String, prefix: String) -> void:
	var group := HBoxContainer.new()
	parent.add_child(group)
	var heading := caption(group, title)
	heading.size_flags_horizontal = SIZE_EXPAND_FILL
	var effects: Array[EffectData] = owner.get("effects")
	add_button(group, "Add Effect", func() -> void:
		var effect := EffectData.new()
		effect.id = _effect_id(ability, prefix)
		effects.append(effect)
		rebuild_tabs.call_deferred()
	)
	for index: int in effects.size():
		var current := effects[index]
		var row := HBoxContainer.new()
		parent.add_child(row)
		resource_picker(row, "EffectData", current, func(next: Resource) -> void:
			if next is EffectData and next.is_built_in() and next.id.is_empty():
				next.id = _effect_id(ability, prefix)
			effects[index] = next as EffectData
			rebuild_tabs.call_deferred()
		)
		add_button(row, "Remove", func() -> void:
			effects.remove_at(index)
			rebuild_tabs.call_deferred()
		)
		if current == null:
			continue
		if is_shared(current):
			add_button(parent, "Make Local Copy", func() -> void:
				effects[index] = library.duplicate_resource(current, _effect_id(ability, prefix)) as EffectData
				rebuild_tabs.call_deferred()
			)
			continue
		var effect_fields := PackedStringArray(["id", "display_name", "description", "kind", "amount", "chance"])
		if current.kind in [EffectData.Kind.BURNING, EffectData.Kind.POISON, EffectData.Kind.SLOW, EffectData.Kind.STUN, EffectData.Kind.ARMOR_REDUCTION]:
			effect_fields.append("duration")
		if current.kind in [EffectData.Kind.BURNING, EffectData.Kind.POISON]:
			effect_fields.append("interval")
		if current.kind == EffectData.Kind.EXPLOSION:
			effect_fields.append("area_radius")
		add_fields(parent, current, effect_fields, ["kind", "area_radius"])


func _effect_id(ability: AbilityData, prefix: String) -> StringName:
	var taken: Array[StringName] = []
	var effects: Array[EffectData] = ability.effects.duplicate()
	for level: AbilityLevelData in ability.levels:
		if level != null:
			effects.append_array(level.effects)
	for effect: EffectData in effects:
		if effect != null:
			taken.append(effect.id)
	var index := 1
	while true:
		var id := library.suggest_id(StringName("%s_%s_%d" % [ability.id, prefix, index]))
		if id not in taken:
			return id
		index += 1
	return &""


func _preview_tab(ability: AbilityData) -> void:
	var content := tab("Preview")
	caption(content, "Preview rank")
	var maximum := maxi(1, mini(ability.level_cap(), ability.levels.size()))
	_rank = clampi(_rank, 1, maximum)
	var rank_input := spin_box(1, maximum, _rank, 1)
	rank_input.value_changed.connect(func(value: float) -> void:
		_rank = int(value)
		update_preview()
	)
	content.add_child(rank_input)
	var grant := CheckButton.new()
	grant.text = "Start Sandbox with this rank"
	grant.button_pressed = _grant_at_launch
	grant.toggled.connect(func(enabled: bool) -> void: _grant_at_launch = enabled)
	content.add_child(grant)
	_preview = CombatPreview.new()
	content.add_child(_preview)
	_preview_text = caption(content, "")
	caption(content, "DPS assumes one target stays in reach and takes all direct hits. It excludes effects, armor and perks. Move the pointer to aim the preview.")


func update_preview() -> void:
	if selected == null or not is_instance_valid(_preview):
		return
	var ability := selected as AbilityData
	_preview.ability = ability
	_preview.rank = _rank
	_preview.queue_redraw()
	if _rank > ability.levels.size() or ability.levels[_rank - 1] == null or not ability.levels[_rank - 1].validate().is_empty():
		_preview_text.text = "Complete the selected level before comparing DPS."
		return
	var stats := StatBlock.new()
	var current := AbilityDescriptions.theoretical_direct_dps(ability, _rank, stats)
	_preview_text.text = AbilityDescriptions.current_details(ability, _rank, stats)
	if _rank > 1 and ability.levels[_rank - 2] != null and ability.levels[_rank - 2].validate().is_empty():
		var previous := AbilityDescriptions.theoretical_direct_dps(ability, _rank - 1, stats)
		_preview_text.text += "\nRank %d to %d: %.2f → %.2f DPS" % [_rank - 1, _rank, previous, current]


func launch_sandbox() -> String:
	return SandboxLauncher.play({"ability": selected, "ability_rank": _rank if _grant_at_launch else 0})
