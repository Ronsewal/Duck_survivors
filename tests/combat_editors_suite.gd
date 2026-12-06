extends RefCounted

const AbilityEditor = preload("res://addons/designer_toolkit/ability_editor.gd")
const EnemyEditor = preload("res://addons/designer_toolkit/enemy_editor.gd")
const Library = preload("res://addons/designer_toolkit/resource_library.gd")
const SandboxLauncher = preload("res://addons/designer_toolkit/sandbox_launcher.gd")


static func run(tree: SceneTree, check: Callable) -> void:
	_enemy(check)
	_ability(check)
	if OS.is_debug_build():
		await _sandbox(tree, check)


static func _enemy(check: Callable) -> void:
	check.call("projectile_count" in EnemyEditor.attack_fields(AttackData.Kind.RANGED) and "area_radius" not in EnemyEditor.attack_fields(AttackData.Kind.RANGED), "Enemy form shows ranged fields only for ranged attacks")
	check.call("charge_duration" in EnemyEditor.attack_fields(AttackData.Kind.CHARGE) and "projectile_speed" not in EnemyEditor.attack_fields(AttackData.Kind.CHARGE), "Enemy form shows charge-specific movement parameters")
	var library := Library.new()
	library.refresh()
	var source := library.load_resource("res://data/enemies/walker.tres") as EnemyData
	var variant := library.duplicate_resource(source, &"toolkit_enemy_variant") as EnemyData
	var attack := library.duplicate_resource(source.attack, &"toolkit_enemy_variant_attack") as AttackData
	var loot := library.duplicate_resource(source.loot, &"toolkit_enemy_variant_loot") as LootTable
	variant.attack = attack
	variant.loot = loot
	variant.sprite = preload("res://assets/ui/bootstrap_icon.svg")
	variant.sprite_scale = 0.5
	variant.sprite_offset = Vector2(1, -4)
	variant.health_bar = EnemyData.HealthBar.ALWAYS
	variant.max_health = 125.0
	variant.detection_radius = 120.0
	variant.leash_radius = 200.0
	variant.loot.experience_amount = 4
	variant.attack.kind = AttackData.Kind.RANGED
	variant.attack.cooldown = 0.0
	check.call(not library.validate(variant).is_empty(), "Enemy editor surfaces invalid attack timing in the selected resource graph")
	variant.attack.cooldown = 0.8
	check.call(library.validate(variant).is_empty(), "A valid enemy with sprite, loot and a single active attack passes validation")
	var path := "res://.local/toolkit_enemy_variant_%d.tres" % Time.get_ticks_usec()
	var saved := ResourceSaver.save(variant, path)
	var restored := ResourceLoader.load(path, "Resource", ResourceLoader.CACHE_MODE_IGNORE) as EnemyData if saved == OK else null
	check.call(restored != null and restored.sprite == variant.sprite and restored.sprite_offset == Vector2(1, -4) and restored.health_bar == EnemyData.HealthBar.ALWAYS, "Enemy sprite presentation persists with the editable resource")
	check.call(variant.attack != source.attack and variant.loot != source.loot and variant.max_health != source.max_health, "Localized enemy changes leave shared original combat data intact")
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)


static func _ability(check: Callable) -> void:
	var ability := AbilityData.new()
	ability.id = &"toolkit_ability_variant"
	ability.display_name = "Toolkit ability"
	AbilityEditor.initialize_levels(ability)
	check.call(ability.level_cap() == 5 and ability.levels[0] != ability.levels[1], "Ability editor initializes five independent absolute ranks")
	var projectile := AbilityEditor.level_fields(ability)
	ability.delivery = AbilityData.Delivery.ORBIT
	ability.targeting = AbilityData.Targeting.SELF
	var orbit := AbilityEditor.level_fields(ability)
	check.call("projectile_speed" in projectile and "orbit_speed" not in projectile and "orbit_speed" in orbit and "cooldown" not in orbit, "Ability table adapts to the selected delivery")
	ability.delivery = AbilityData.Delivery.CHAIN
	check.call(not ability.validate().is_empty(), "Ability editor detects incompatible delivery and targeting")
	ability.delivery = AbilityData.Delivery.PROJECTILE
	ability.targeting = AbilityData.Targeting.NEAREST
	var row := ability.levels[0]
	var typed := AbilityEditor.update_level_number(row, "amount", "3") and not AbilityEditor.update_level_number(row, "amount", "1.5")
	check.call(typed and row.amount == 3 and ability.levels[1].amount == 1, "Ability table keeps count fields integral and other ranks independent")
	AbilityEditor.update_level_number(row, "cooldown", "0")
	check.call(not ability.validate().is_empty(), "Ability editor detects zero cooldown")
	AbilityEditor.update_level_number(row, "cooldown", "1")
	AbilityEditor.update_level_number(row, "damage", "20")
	var effect := EffectData.new()
	effect.id = &"toolkit_impact"
	effect.kind = EffectData.Kind.BURNING
	ability.effects.append(effect)
	check.call(not ability.validate().is_empty(), "Ability editor detects an invalid timed effect")
	effect.duration = 1.0
	ability.max_level = 3
	var path := "res://.local/toolkit_ability_variant_%d.tres" % Time.get_ticks_usec()
	var saved := ResourceSaver.save(ability, path)
	var restored := ResourceLoader.load(path, "Resource", ResourceLoader.CACHE_MODE_IGNORE) as AbilityData if saved == OK else null
	check.call(restored != null and restored.level_cap() == 3 and restored.validate().is_empty(), "Ability editor round-trips a capped variant with a configured effect")
	if restored != null:
		var stats := StatBlock.new()
		check.call(is_equal_approx(AbilityDescriptions.theoretical_direct_dps(restored, 1, stats), 60), "Ability preview uses the runtime theoretical direct DPS for the edited rank")
		var player := preload("res://data/player/default_player.tres") as PlayerData
		var loadout := AbilityLoadout.new(player, [restored])
		check.call(restored in loadout.available(1) and "20" in AbilityDescriptions.preview(restored, 0, stats), "The new ability is available for Level Up with its saved value in the card description")
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)


static func _sandbox(tree: SceneTree, check: Callable) -> void:
	var base := "res://.local/combat_editors_%d" % Time.get_ticks_usec()
	var scene_path := base + ".tscn"
	var ability_path := base + ".tres"
	var variant := AbilityData.new()
	variant.id = &"toolkit_sandbox_ability"
	variant.display_name = "Sandbox ability"
	AbilityEditor.initialize_levels(variant)
	var saved := ResourceSaver.save(variant, ability_path)
	check.call(saved == OK, "The Sandbox fixture saves a new ability for the editor launch")
	if saved != OK:
		return
	var ability := ResourceLoader.load(ability_path, "Resource") as AbilityData
	var enemy := preload("res://data/enemies/walker.tres") as EnemyData
	var options := {"enemy": enemy, "enemy_count": 3, "ability": ability, "ability_rank": 0}
	var prepared := SandboxLauncher.save_scene(options, scene_path)
	check.call(prepared == OK, "Sandbox accepts the combat editors' resource and preview settings")
	if prepared == OK and tree.change_scene_to_file(scene_path) == OK:
		await tree.scene_changed
		await tree.process_frame
		var level = tree.current_scene
		var offered: Array[AbilityData] = level.loadout.available(1)
		check.call(not level.loadout.levels.has(variant.id) and ability in offered, "Sandbox can offer the editor's ability as new loot without granting a starting rank")
		var enemies: Array[HealthComponent] = level.registry.targets(HealthComponent.Category.ENEMY, HealthComponent.Team.ENEMY)
		check.call(enemies.size() == 3 and (enemies.front().get_parent() as EnemyController).data == enemy, "Sandbox spawns the enemy type and group count from the Enemy editor")
		tree.unload_current_scene()
		await tree.process_frame
	else:
		check.call(false, "Sandbox opens the combat editors' generated scene")
	for path: String in [scene_path, ability_path]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
