extends RefCounted


static func run(tree: SceneTree, check: Callable) -> void:
	var level := (load("res://scenes/test_level.tscn") as PackedScene).instantiate()
	level.combat_enabled = false
	tree.root.add_child(level)
	level.pause_controller.pause_on_focus_loss = false
	level.pause_controller.reset()
	var evolution: AbilityData = load("res://data/abilities/twin_pistol.tres")
	check.call(DataCatalog.validate([evolution]).is_empty(), "Authored demonstration evolution and source graph validate")
	var armory: BuildingSlot
	for slot: BuildingSlot in level.construction.slots:
		if slot.building.id == &"armory":
			armory = slot
	armory._construct(0)
	armory._purchase_upgrade(&"armory_training_1", 0)
	var source: AbilityData = level.loadout.find(level.loadout.starting_id)
	for index: int in source.level_cap() - 1:
		level.loadout.grant(source.id)
	var original: AutoWeapon = level.weapon
	var original_values: Array[AbilityLevelData] = source.levels.duplicate()
	# A starting-only perk must follow the reserved slot through replacement.
	var perk := PerkData.new()
	perk.id = &"evolution_starting_damage"
	perk.stat = &"damage"
	perk.target = PerkData.Target.STARTING_ABILITY
	perk.value = 7
	armory.effective_building.perks.append(perk)
	level.perks.refresh()
	level.experience.add_experience(level.experience.next_threshold())
	check.call(tree.paused and evolution in level.choices.offers, "Real Level Up pauses and includes the researched evolution")
	check.call(level.perks.ability_stats(evolution, true).resolve(&"damage", 28) == 38, "Evolution preview includes starting-only perks inherited by the reserved slot")
	check.call(level.choices.choose(evolution.id), "Selecting the offered evolution consumes the pending level")
	check.call(not tree.paused and not level.weapons.has(source.id) and not original.enabled, "Evolution removes and immediately disables the original runtime weapon")
	check.call(level.weapon == level.weapons[evolution.id] and level.perks.starting_id == evolution.id, "Runtime weapon and starting-only perks follow the evolved starting slot")
	check.call(level.weapon.owner_stats.resolve(&"damage", 28) == 38, "Evolved attack receives the existing global and starting-only perk sources")
	check.call(not level.loadout.available(100).has(source) and not level.loadout.grant(source.id), "Retired source cannot return to the ordinary level-up pool")
	var expected: Array[StringName] = [evolution.id]
	check.call(level.player.state.ability_levels.keys() == expected and source.levels == original_values, "Player state reflects replacement while shared source resources remain unchanged")
	armory._sell()
	check.call(level.loadout.levels.has(evolution.id) and level.weapon.owner_stats.resolve(&"damage", 28) == 28, "Selling armory removes perks immediately and preserves the evolved attack")
	level.combat_enabled = true
	level._construction_phase_changed()
	var enemy: EnemyController = level.spawn_enemy(load("res://data/enemies/tank.tres"), level.player.position + Vector2(200, 0))
	level.weapon.cooldown_remaining = 0
	level.weapon.fire_at(enemy.health, level.weapon.current_values())
	check.call(level.weapon.shot_count == 3 and level.projectiles.get_child_count() == 3, "The acquired demonstration fires its configured triple volley after research loss")
	for projectile: Projectile in level.projectiles.get_children():
		check.call(projectile.event.damage == 28 and projectile.remaining_pierce == 2, "Evolved volley uses its own absolute damage and pierce")
	var starting_toggle: BaseButton = level.get_node("HUD/Layout/Footer/Content/Debug/Abilities/Pistol")
	starting_toggle.toggled.emit(false)
	check.call(not level.weapon.enabled, "Starting debug toggle disables the evolved weapon in the reserved slot")
	starting_toggle.toggled.emit(true)
	check.call(level.weapon.enabled and not level.loadout.levels.has(source.id), "Starting debug toggle re-enables evolution without restoring its retired source")
	level.queue_free()
	await tree.process_frame
