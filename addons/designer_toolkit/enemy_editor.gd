@tool
extends "res://addons/designer_toolkit/combat_resource_editor.gd"

const CombatPreview = preload("res://addons/designer_toolkit/combat_preview.gd")
const SandboxLauncher = preload("res://addons/designer_toolkit/sandbox_launcher.gd")
const GENERAL := ["id", "display_name", "description", "elite", "sprite", "sprite_scale", "sprite_offset",
	"sprite_frames", "mirror_facing", "bob_height", "shadow_offset", "shadow_radii", "preview_icon", "preview_color",
	"collision_radius", "hitbox_radius", "look_turn_speed", "face_offset", "show_damage_numbers", "health_bar"]
const STATS := ["max_health", "movement_speed", "armor"]
const AI := ["flying", "can_attack_player", "can_attack_buildings", "target_update_interval", "path_update_interval",
	"target_switch_margin", "separation_radius", "separation_strength", "can_distract", "detection_radius", "leash_radius",
	"distraction_chance", "distraction_decay_multiplier"]
const ATTACK := ["id", "display_name", "description", "kind", "damage", "cooldown", "attack_range",
	"requires_line_of_sight", "windup", "recovery", "interruptible_by_knockback", "knockback"]
const PRESENTATION := ["show_telegraph", "telegraph_color", "attack_sound", "attack_visual"]
const LOOT := ["id", "display_name", "description", "experience_amount", "experience_chance", "health_chance", "magnet_chance", "healing_amount"]

var _preview: CombatPreview
var _enemy_count := 1
var _phase := 0


static func attack_fields(kind: AttackData.Kind) -> PackedStringArray:
	var result := PackedStringArray(ATTACK)
	match kind:
		AttackData.Kind.RANGED:
			result.append_array(["projectile_speed", "projectile_lifetime", "projectile_count", "spread_degrees", "projectile_texture"])
		AttackData.Kind.AREA, AttackData.Kind.SUICIDE:
			result.append("area_radius")
		AttackData.Kind.CHARGE:
			result.append_array(["charge_speed", "charge_duration", "charge_distance"])
	result.append_array(PRESENTATION)
	return result


func resource_types() -> PackedStringArray:
	return ["EnemyData", "BossData"]


func save_directory() -> String:
	return "res://data/enemies"


func author_new(resource: GameData) -> void:
	var enemy := resource as EnemyData
	enemy.display_name = String(enemy.id).capitalize()
	enemy.attack = _new_attack(enemy, "attack")
	enemy.loot = LootTable.new()
	enemy.loot.id = library.suggest_id(StringName("%s_loot" % enemy.id))
	if enemy is BossData:
		enemy.second_attack = _new_attack(enemy, "phase_2")
		enemy.second_attack.kind = AttackData.Kind.RANGED


func build_tabs() -> void:
	var enemy := selected as EnemyData
	add_fields(tab("General"), enemy, GENERAL)
	var stats := tab("Stats")
	add_fields(stats, enemy, STATS)
	caption(stats, "Effect resistance (0 to 1)")
	for kind: int in EffectData.Kind.values():
		var row := HBoxContainer.new()
		stats.add_child(row)
		var label := caption(row, EffectData.Kind.keys()[kind].capitalize())
		label.size_flags_horizontal = SIZE_EXPAND_FILL
		var input := spin_box(0, 1, enemy.effect_resistances.get(kind, 0.0), 0.01)
		input.value_changed.connect(func(value: float) -> void:
			if is_zero_approx(value):
				enemy.effect_resistances.erase(kind)
			else:
				enemy.effect_resistances[kind] = value
		)
		row.add_child(input)
	add_fields(tab("AI"), enemy, AI)
	_attack_tab(enemy)
	var loot := tab("Loot")
	_linked_resource(loot, enemy, &"loot", "LootTable", "loot", LOOT)
	_preview_tab(enemy)


func _attack_tab(enemy: EnemyData) -> void:
	var content := tab("Attack")
	_attack_form(content, enemy, &"attack", "attack")
	add_fields(content, enemy, ["contact_damage_enabled"], ["contact_damage_enabled"])
	if enemy.contact_damage_enabled:
		add_fields(content, enemy, ["contact_damage", "contact_interval"])
	if enemy is BossData:
		caption(content, "Phase 2")
		add_fields(content, enemy, ["phase_health_ratio"])
		_attack_form(content, enemy, &"second_attack", "phase_2")
		for index: int in enemy.additional_phases.size():
			var phase := enemy.additional_phases[index] as BossPhaseData
			var row := HBoxContainer.new()
			content.add_child(row)
			var label := caption(row, "Phase %d" % (index + 3))
			label.size_flags_horizontal = SIZE_EXPAND_FILL
			add_button(row, "Remove", func() -> void:
				enemy.additional_phases.remove_at(index)
				rebuild_tabs.call_deferred()
			)
			if phase == null:
				add_button(content, "Repair Missing Phase", func() -> void:
					enemy.additional_phases[index] = BossPhaseData.new()
					rebuild_tabs.call_deferred()
				)
			else:
				add_fields(content, phase, ["health_ratio"])
				_attack_form(content, phase, &"attack", "phase_%d" % (index + 3))
		add_button(content, "Add Phase", func() -> void:
			var previous: float = enemy.phase_health_ratio
			if not enemy.additional_phases.is_empty() and enemy.additional_phases.back() != null:
				previous = enemy.additional_phases.back().health_ratio
			var phase := BossPhaseData.new()
			phase.health_ratio = previous * 0.5
			enemy.additional_phases.append(phase)
			rebuild_tabs.call_deferred()
		)


func _attack_form(parent: VBoxContainer, owner: Resource, property: StringName, suffix: String) -> void:
	var attack := owner.get(property) as AttackData
	_linked_resource(parent, owner, property, "AttackData", suffix, attack_fields(attack.kind) if attack != null else [])


func _linked_resource(parent: VBoxContainer, owner: Resource, property: StringName, type_name: String, suffix: String, visible_fields: PackedStringArray) -> void:
	var resource := owner.get(property) as GameData
	caption(parent, String(property).capitalize())
	resource_picker(parent, type_name, resource, func(next: Resource) -> void:
		if next is GameData and next.is_built_in() and next.id.is_empty():
			next.id = _child_id(suffix)
		owner.set(property, next)
		rebuild_tabs.call_deferred()
	)
	if resource == null:
		add_button(parent, "Create " + type_name.trim_suffix("Data"), func() -> void:
			var item := library.create(type_name, _child_id(suffix))
			owner.set(property, item)
			rebuild_tabs.call_deferred()
		)
	elif is_shared(resource):
		caption(parent, "Shared resource")
		add_button(parent, "Make Local Copy", func() -> void:
			owner.set(property, library.duplicate_resource(resource, _child_id(suffix)))
			rebuild_tabs.call_deferred()
		)
	else:
		add_fields(parent, resource, visible_fields, ["kind"])


func _new_attack(enemy: EnemyData, suffix: String) -> AttackData:
	var attack := AttackData.new()
	attack.id = library.suggest_id(StringName("%s_%s" % [enemy.id, suffix]))
	return attack


func _child_id(suffix: String) -> StringName:
	var enemy := selected as EnemyData
	var sibling_ids: Array[StringName] = []
	for resource: GameData in [enemy.attack, enemy.loot]:
		if resource != null:
			sibling_ids.append(resource.id)
	if enemy is BossData:
		if enemy.second_attack != null:
			sibling_ids.append(enemy.second_attack.id)
		for phase: BossPhaseData in enemy.additional_phases:
			if phase != null and phase.attack != null:
				sibling_ids.append(phase.attack.id)
	var base := "%s_%s" % [enemy.id, suffix]
	var result := library.suggest_id(StringName(base))
	var index := 2
	while result in sibling_ids:
		result = library.suggest_id(StringName("%s_%d" % [base, index]))
		index += 1
	return result


func _preview_tab(enemy: EnemyData) -> void:
	var content := tab("Preview")
	if enemy is BossData:
		var phase := OptionButton.new()
		for index: int in 2 + enemy.additional_phases.size():
			phase.add_item("Phase %d" % (index + 1))
		_phase = clampi(_phase, 0, phase.item_count - 1)
		phase.select(_phase)
		phase.item_selected.connect(func(index: int) -> void:
			_phase = index
			update_preview()
		)
		content.add_child(phase)
	_preview = CombatPreview.new()
	content.add_child(_preview)
	caption(content, "Green: collision   Pink: hitbox\nYellow: attack   Blue: detection   Violet: leash\nMove the pointer to change the aim. The leash is centered on the building during play.")
	caption(content, "Sandbox enemy count")
	var count := spin_box(1, 100, _enemy_count, 1)
	count.value_changed.connect(func(value: float) -> void: _enemy_count = int(value))
	content.add_child(count)


func update_preview() -> void:
	if not is_instance_valid(_preview) or selected == null:
		return
	var enemy := selected as EnemyData
	_preview.enemy = enemy
	_preview.enemy_attack = enemy.attack
	if enemy is BossData:
		if _phase == 1:
			_preview.enemy_attack = enemy.second_attack
		elif _phase >= 2 and enemy.additional_phases[_phase - 2] != null:
			_preview.enemy_attack = enemy.additional_phases[_phase - 2].attack
	_preview.queue_redraw()


func launch_sandbox() -> String:
	return SandboxLauncher.play({"enemy": selected, "enemy_count": _enemy_count})
