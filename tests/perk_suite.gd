extends RefCounted
## B04: authored assignments, independent recipients, atomic HP and source lifecycle.


static func assignment(perk: PerkData, amount: float) -> PerkAssignment:
	var result := PerkAssignment.new()
	result.perk = perk
	result.value = amount
	return result


static func definition(id: StringName, stat: String = "damage", target: PerkData.Target = PerkData.Target.ALL_ABILITIES) -> PerkData:
	var result := PerkData.new()
	result.id = id
	result.display_name = String(id)
	result.stat = stat
	result.target = target
	return result


static func settle(tree: SceneTree) -> void:
	await tree.physics_frame
	await tree.process_frame


static func tab_text(tab: Control) -> String:
	var lines := PackedStringArray()
	for child: Node in tab.find_children("*", "Label", true, false):
		lines.append((child as Label).text)
	return "\n".join(lines)


static func run(tree: SceneTree, check: Callable) -> void:
	var damage := definition(&"shared_training")
	var percent := definition(&"percent_training")
	percent.operation = PerkData.Operation.PERCENT
	var multiplier := definition(&"multiply_training")
	multiplier.operation = PerkData.Operation.MULTIPLIER
	var hp := definition(&"local_health", "max_health", PerkData.Target.PLAYER)
	hp.local_radius = 250
	var tag := definition(&"fire_training", "damage", PerkData.Target.TAG)
	tag.ability_tag = &"Fire"
	var specific := definition(&"pistol_training", "amount", PerkData.Target.ABILITY)
	var initial := definition(&"starting_training", "critical_chance", PerkData.Target.STARTING_ABILITY)
	var defense := definition(&"turret_training", "damage", PerkData.Target.DEFENSE)
	defense.defense_building_ids = [&"turret"]
	var level := (load("res://scenes/test_level.tscn") as PackedScene).instantiate()
	level.combat_enabled = false
	level.progression_ui_enabled = false
	var armory := level.get_node("Map/Objects/Armory") as BuildingSlot
	var farm := level.get_node("Map/Objects/Farm") as BuildingSlot
	var turret := level.get_node("Map/Objects/Turret") as BuildingSlot
	var config := armory.building.duplicate() as BuildingData
	config.perks = []
	config.perk_assignments = [assignment(damage, 2), assignment(percent, 0.2), assignment(multiplier, 1.5), assignment(hp, 100), assignment(tag, 7), assignment(specific, 1.9), assignment(initial, 5), assignment(defense, 4)]
	specific.ability_id = level.get_node("Map").data.player.starting_ability.id
	armory.building = config
	armory.initial_state = BuildingSlot.InitialState.BUILT
	var farm_config := farm.building.duplicate() as BuildingData
	farm_config.modules = farm_config.modules.duplicate()
	farm_config.modules.append(BuildingData.Module.PERK)
	farm_config.perk_assignments = [assignment(damage, 3)]
	farm.building = farm_config
	farm.initial_state = BuildingSlot.InitialState.BUILT
	turret.initial_state = BuildingSlot.InitialState.BUILT
	check.call(config.validate().is_empty(), "Perk definitions accept separate assignment values and explicit defense targeting")
	tree.root.add_child(level)
	level.pause_controller.pause_on_focus_loss = false
	level.pause_controller.reset()
	level.player.set_physics_process(false)
	level.player.position = armory.position + Vector2(0, 180)
	await settle(tree)
	var hero: PlayerController = level.player
	var perks: PerkSystem = level.perks
	var pistol: AutoWeapon = level.weapon
	var base: float = pistol.current_values().damage
	check.call(is_equal_approx(pistol.damage_snapshot(pistol.current_values()).damage, (base + 5) * 1.2 * 1.5), "Different values of the same perk stack with additive percentages and multipliers")
	check.call(hero.stats.resolve(&"damage", base) == base, "Ability perks do not pollute the player's recipient stats")
	check.call(hero.state.max_health == hero.data.max_health + 100 and hero.state.health == hero.data.max_health, "Local max HP increase does not heal current HP")
	check.call(pistol.owner_stats.resolve(&"amount", 1) == 2 and pistol.owner_stats.resolve(&"critical_chance", 0) == 1, "Ability-targeted integer modifiers round down and probabilities respect caps")
	var fire: AbilityData = level.loadout.find(&"fireball")
	check.call(fire != null, "Perk integration fixture contains Fireball")
	if fire != null:
		var fire_stats := perks.ability_stats(fire)
		var extra: float = 7 if "Fire" in fire.tags else 0
		check.call(is_equal_approx(fire_stats.resolve(&"damage", base), (base + 5 + extra) * 1.2 * 1.5), "Tag filter applies only to abilities with the authored tag")
		check.call(fire_stats.resolve(&"amount", 1) == 1 and fire_stats.resolve(&"critical_chance", 0) == 0, "Specific and starting ability perks do not leak into other abilities")
	var mount: DefenseWeapon = turret.module_host.weapons[0]
	check.call(mount.owner_stats.resolve(&"damage", 10) == 14, "Turret receives only the explicitly assigned defense perk")
	var old_snapshot := pistol.damage_snapshot(pistol.current_values())
	hero.state.health = hero.state.max_health - 5
	perks.refresh()
	perks.refresh()
	check.call(hero.state.health == hero.state.max_health - 5, "Repeated reconciliation never temporarily removes HP bonuses or clamps current HP")
	hero.position += Vector2(600, 0)
	await settle(tree)
	check.call(hero.state.max_health == hero.data.max_health and hero.state.health == hero.data.max_health, "Leaving the local radius removes max HP and clamps health")
	check.call(perks.source_text().contains(TranslationServer.translate("PERK_OUT_OF_RANGE")), "Inactive local sources remain visible with the out-of-radius reason")
	hero.position = armory.position + Vector2(0, 180)
	await settle(tree)
	check.call(hero.state.max_health == hero.data.max_health + 100 and hero.state.health == hero.data.max_health, "Reentering the radius restores bonus without free healing")
	var production: int = farm.module_host.production_amount()
	var price: int = farm.effective_building.construction_cost
	armory.health.receive(DamageEvent.new(1, HealthComponent.Team.ENEMY))
	check.call(is_equal_approx(pistol.damage_snapshot(pistol.current_values()).damage, old_snapshot.damage), "Partial source damage does not disable its perks")
	armory.health.receive(DamageEvent.new(100000, HealthComponent.Team.ENEMY))
	check.call(pistol.owner_stats.resolve(&"damage", base) == base + 3 and hero.state.max_health == hero.data.max_health, "Destruction removes all source bonuses immediately")
	check.call(old_snapshot.damage > pistol.owner_stats.resolve(&"damage", base), "Already-created attack snapshots retain pre-destruction damage")
	check.call(mount.owner_stats.resolve(&"damage", 10) == 10, "Destruction also disables the explicit turret bonus immediately")
	check.call(perks.sources.size() == 9 and perks.source_text().contains(TranslationServer.translate("PERK_SOURCE_OFF")), "Destroyed sources remain enumerated in pause and Sandbox")
	var details := level.get_node("HUD/Layout/Pause/Center/Panel/Content/Details") as TabContainer
	level.pause_controller.set_reason(&"pause", true)
	await settle(tree)
	check.call(details.get_tab_count() == 3 and details.is_visible_in_tree(), "Pause displays Stats, Abilities and Perks tabs")
	check.call(tab_text(details.get_node("Stats")).contains(TranslationServer.translate("PAUSE_STAT_HEALTH")), "Stats tab shows the player's health")
	details.current_tab = 1
	var damage_text: String = TranslationServer.translate("DAMAGE_VALUE") % pistol.owner_stats.resolve(&"damage", base)
	check.call(tab_text(details.get_current_tab_control()).contains(damage_text), "Abilities tab shows the current damage without the destroyed source's bonus")
	details.current_tab = 2
	var destroyed_text: String = TranslationServer.translate("BUILD_STATE_DESTROYED")
	var perk_list := tab_text(details.get_current_tab_control())
	check.call(perk_list.contains(String(armory.slot_id)) and perk_list.contains(destroyed_text), "Perks tab lists the destroyed building and its status")
	armory.restore()
	await settle(tree)
	check.call(not tab_text(details.get_current_tab_control()).contains(destroyed_text), "Perks tab updates after the source is restored while paused")
	level.pause_controller.reset()
	check.call(is_equal_approx(pistol.owner_stats.resolve(&"damage", base), old_snapshot.damage), "Restoration returns exact stats without duplicate bonuses")
	armory._sell()
	check.call(pistol.owner_stats.resolve(&"damage", base) == base + 3, "Sale immediately removes perks")
	armory._construct(0)
	check.call(is_equal_approx(pistol.owner_stats.resolve(&"damage", base), old_snapshot.damage), "Reconstruction restores authored perks exactly once")
	check.call(farm.module_host.production_amount() == production and farm.effective_building.construction_cost == price, "Combat perks leave production and construction cost unchanged")
	# Real delivery uses scoped stats and retains the shot after its source is sold.
	var enemy: EnemyController = level.spawn_enemy(level.sandbox_enemies[0], hero.position + Vector2(120, 0))
	check.call(enemy != null, "Perk delivery fixture spawns a real enemy")
	if enemy != null:
		enemy.simulation_enabled = false
		pistol.cooldown_remaining = 0
		var delivered: Array[Projectile] = []
		pistol.fired.connect(func(shot: Projectile) -> void: delivered.append(shot))
		pistol.fire_at(enemy.health, pistol.current_values())
		check.call(delivered.size() == 2 and is_equal_approx(delivered[0].event.damage, old_snapshot.damage), "Real projectile delivery consumes scoped amount and damage perks")
		armory._sell()
		check.call(is_equal_approx(delivered[0].event.damage, old_snapshot.damage) and pistol.owner_stats.resolve(&"damage", base) == base + 3, "Source sale changes future attacks while the real flying projectile keeps its snapshot")
		armory._construct(0)
		enemy.queue_free()
	# Upgrade assignment replacement/removal and repeated purchase occurrences.
	var upgrade := UpgradeNodeData.new()
	upgrade.id = &"perk_replacement"
	upgrade.max_purchases = 2
	upgrade.remove_perks = [damage.id]
	upgrade.perk_assignments = [assignment(damage, 8)]
	var graph := UpgradeTree.new()
	graph.id = &"perk_test_tree"
	graph.nodes = [upgrade]
	config.upgrades = graph
	armory._purchase_upgrade(upgrade.id, 0)
	check.call(is_equal_approx(pistol.owner_stats.resolve(&"damage", base), (base + 11) * 1.2 * 1.5), "Upgrade can replace a perk value by removing its definition and adding an assignment")
	armory._purchase_upgrade(upgrade.id, 0)
	check.call(armory.effective_building.perk_assignments.size() == 8, "Repeated replacement upgrades do not duplicate the removed assignment")
	armory._reset_upgrade([upgrade.id], 0)
	check.call(is_equal_approx(pistol.owner_stats.resolve(&"damage", base), old_snapshot.damage), "Reset restores the original assignment value")
	upgrade.remove_perks.clear()
	armory._purchase_upgrade(upgrade.id, 0)
	armory._purchase_upgrade(upgrade.id, 0)
	check.call(is_equal_approx(pistol.owner_stats.resolve(&"damage", base), (base + 21) * 1.2 * 1.5), "Repeated additive perk purchases stack once per purchase")
	armory._reset_upgrade([upgrade.id], 0)
	var conditional := definition(&"conditional", "range")
	conditional.required_upgrades = [upgrade.id]
	config.perk_assignments.append(assignment(conditional, 10))
	armory._recalculate_upgrades()
	perks.refresh()
	check.call(pistol.owner_stats.resolve(&"range", 100) == 100, "Perk requiring a missing source upgrade stays inactive")
	armory._purchase_upgrade(upgrade.id, 0)
	check.call(pistol.owner_stats.resolve(&"range", 100) == 110, "Purchasing the required source upgrade activates its conditional perk")
	armory._reset_upgrade([upgrade.id], 0)
	check.call(pistol.owner_stats.resolve(&"range", 100) == 100, "Resetting the source upgrade immediately disables the conditional perk")
	# Defense health targets and mount recreation share the explicit recipient rule.
	var defense_hp := definition(&"turret_hp", "max_health", PerkData.Target.DEFENSE)
	defense_hp.defense_building_ids = [&"turret"]
	config.perk_assignments.append(assignment(defense_hp, 80))
	armory._recalculate_upgrades()
	perks.refresh()
	check.call(turret.health.state.max_health == turret.building.max_health + 80 and farm.health.state.max_health == farm.building.max_health, "Explicit defense HP perk changes only the named defensive building")
	turret.module_host.rebuild()
	perks.refresh()
	check.call(turret.module_host.weapons[0].owner_stats.resolve(&"damage", 10) == 14, "Defense mount rebuild restores its explicit perk source")
	var local_defense := definition(&"local_turret_training", "damage", PerkData.Target.DEFENSE)
	local_defense.defense_building_ids = [&"turret"]
	local_defense.local_radius = armory.global_position.distance_to(turret.global_position) + 20
	config.perk_assignments.append(assignment(local_defense, 6))
	armory._recalculate_upgrades()
	mount = turret.module_host.weapons[0]
	var recipient_origin := turret.global_position
	var hero_origin := hero.global_position
	hero.global_position = armory.global_position + Vector2(2 * local_defense.local_radius, 0)
	perks.refresh()
	var local_source := perks.sources.filter(func(source: Dictionary) -> bool: return source.perk == local_defense)
	check.call(mount.owner_stats.resolve(&"damage", 10) == 20 and local_source[0].in_range, "Local defense perk uses distance to the turret while the player is outside")
	hero.global_position = armory.global_position
	turret.global_position = armory.global_position + Vector2(2 * local_defense.local_radius, 0)
	perks.refresh()
	local_source = perks.sources.filter(func(source: Dictionary) -> bool: return source.perk == local_defense)
	check.call(mount.owner_stats.resolve(&"damage", 10) == 14 and not local_source[0].in_range, "Moving the turret outside removes only its local perk and marks its source out of range")
	turret.global_position = recipient_origin
	hero.global_position = hero_origin
	# Current XP and pickup modifiers flow through real collection.
	var xp := definition(&"xp", "experience_multiplier", PerkData.Target.PLAYER)
	var pickup := definition(&"pickup", "pickup_radius", PerkData.Target.PLAYER)
	config.perk_assignments.append(assignment(xp, 1))
	config.perk_assignments.append(assignment(pickup, 50))
	armory._recalculate_upgrades()
	perks.refresh()
	var total_xp: float = level.experience.current_xp
	var orb: Pickup = level.loot.spawn(Pickup.Kind.EXPERIENCE, 1, hero.global_position)
	orb.collect()
	check.call(level.experience.current_xp == total_xp + 2 and hero.stats.value(&"pickup_radius") == hero.data.pickup_radius + 50, "XP collection and pickup radius consume live player perks")
	# Regeneration and Ghost use live player stats; pause freezes simulation.
	var regen := definition(&"regen", "health_regeneration", PerkData.Target.PLAYER)
	var ghost := definition(&"ghost", "ghost_duration", PerkData.Target.PLAYER)
	config.perk_assignments.append(assignment(regen, 10))
	config.perk_assignments.append(assignment(ghost, 2))
	armory._recalculate_upgrades()
	perks.refresh()
	hero.state.health = 20
	hero._physics_process(0.5)
	check.call(is_equal_approx(hero.state.health, 25), "Regeneration consumes live perk stats in game time")
	hero.health.receive(DamageEvent.new(100000, HealthComponent.Team.ENEMY))
	check.call(hero.life_state == PlayerController.LifeState.GHOST and hero.ghost_remaining == hero.data.ghost_duration + 2, "Ghost duration snapshots the live player perk at death")
	var remaining: float = hero.ghost_remaining
	level.pause_controller.set_reason(&"pause", true)
	await settle(tree)
	check.call(hero.ghost_remaining == remaining, "Pause freezes perk-driven Ghost timing")
	details.current_tab = 2
	check.call(details.is_visible_in_tree() and not tab_text(details.get_current_tab_control()).is_empty(), "Pause displays the perk sources during Ghost")
	level.pause_controller.reset()
	# Resource roundtrip preserves definition sharing and assignment values.
	var path: String = "user://b04_assignment_test.tres"
	check.call(ResourceSaver.save(config, path) == OK, "Perk assignments serialize without custom editor code")
	var reloaded := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as BuildingData
	check.call(reloaded != null and reloaded.perk_assignments[0].value == 2 and reloaded.perk_assignments[1].perk.operation == PerkData.Operation.PERCENT, "Perk assignment roundtrip preserves values and shared definitions")
	DirAccess.remove_absolute(path)
	check.call(damage.value == 1 and damage.stat == "damage" and farm_config.perk_assignments[0].value == 3, "Runtime leaves the shared perk and other building assignments immutable")
	level.queue_free()
	await settle(tree)
	validation_checks(check)
	await self_health_checks(tree, check)
	await bounce_checks(tree, check)
	await attack_stat_checks(tree, check)


static func self_health_checks(tree: SceneTree, check: Callable) -> void:
	var level := (load("res://scenes/test_level.tscn") as PackedScene).instantiate()
	level.combat_enabled = false
	level.progression_ui_enabled = false
	var turret := level.get_node("Map/Objects/Turret") as BuildingSlot
	var data := turret.building.duplicate() as BuildingData
	data.modules = data.modules.duplicate()
	data.modules.append(BuildingData.Module.PERK)
	var perk := definition(&"self_hp", "max_health", PerkData.Target.DEFENSE)
	perk.defense_building_ids = [data.id]
	data.perk_assignments = [assignment(perk, 80)]
	var upgrade := UpgradeNodeData.new()
	upgrade.id = &"replace_self_hp"
	upgrade.stat_changes = {&"max_health": 80.0}
	upgrade.remove_perks = [perk.id]
	var graph := UpgradeTree.new()
	graph.id = &"self_hp_tree"
	graph.nodes = [upgrade]
	data.upgrades = graph
	turret.building = data
	turret.initial_state = BuildingSlot.InitialState.BUILT
	tree.root.add_child(level)
	level.pause_controller.pause_on_focus_loss = false
	level.pause_controller.reset()
	var maximum: float = data.max_health + 80
	check.call(turret.health.state.health == maximum and turret.health.state.max_health == maximum, "Initially built self-buffing defense starts at full effective HP")
	turret.health.receive(DamageEvent.new(100000, HealthComponent.Team.ENEMY))
	turret.restore()
	check.call(turret.health.state.health == maximum and turret.health.state.max_health == maximum, "Self-buffing defense restores to full effective HP after destruction")
	turret._sell()
	turret._construct(0)
	check.call(turret.health.state.health == maximum, "Constructing self-buffing defense fills its final effective HP")
	turret._purchase_upgrade(upgrade.id, 0)
	check.call(turret.health.state.health == maximum and turret.health.state.max_health == maximum, "Replacing a self HP perk with direct upgrade HP preserves current health")
	turret._reset_upgrade([upgrade.id], 0)
	check.call(turret.health.state.health == maximum and turret.health.state.max_health == maximum, "Reset batches direct HP and restored self perk without transient health loss")
	level.queue_free()
	await settle(tree)


static func validation_checks(check: Callable) -> void:
	for stat: String in ["production_per_night", "construction_cost", "coins", "refund"]:
		check.call(not definition(&"forbidden", stat).validate().is_empty(), "Perk validation forbids economic stat: " + stat)
	var perk := definition(&"invalid")
	perk.local_radius = NAN
	check.call(not perk.validate().is_empty(), "Perk validation rejects nonfinite radius")
	perk.local_radius = -1
	check.call(not perk.validate().is_empty(), "Perk validation rejects negative radius")
	perk.local_radius = 0
	perk.target = PerkData.Target.PLAYER
	check.call(not perk.validate().is_empty(), "Player target rejects incompatible ability stats")
	perk.target = PerkData.Target.DEFENSE
	check.call(not perk.validate().is_empty(), "Defense perks require explicit building targets")
	perk.target = PerkData.Target.TAG
	check.call(not perk.validate().is_empty(), "Tag filter requires an authored tag")
	perk.target = PerkData.Target.ABILITY
	check.call(not perk.validate().is_empty(), "Specific ability filter requires an authored ID")
	perk.target = PerkData.Target.ALL_ABILITIES
	perk.operation = PerkData.Operation.MULTIPLIER
	check.call(not assignment(perk, -1).validate().is_empty(), "Assignment validation rejects negative multipliers")
	check.call(not assignment(perk, INF).validate().is_empty(), "Assignment validation rejects nonfinite values")
	for stat: String in PerkData.PLAYER_STATS:
		check.call(definition(&"valid", stat, PerkData.Target.PLAYER).validate().is_empty(), "Supported player perk stat: " + stat)
	for stat: String in PerkData.ABILITY_STATS:
		check.call(definition(&"valid", stat).validate().is_empty(), "Supported ability perk stat: " + stat)


static func bounce_checks(tree: SceneTree, check: Callable) -> void:
	var level := (load("res://scenes/test_level.tscn") as PackedScene).instantiate()
	level.combat_enabled = false
	level.progression_ui_enabled = false
	var armory := level.get_node("Map/Objects/Armory") as BuildingSlot
	var data := armory.building.duplicate() as BuildingData
	data.perks = []
	data.perk_assignments = [assignment(definition(&"ricochet", "bounce"), 1)]
	armory.building = data
	armory.initial_state = BuildingSlot.InitialState.BUILT
	tree.root.add_child(level)
	level.pause_controller.pause_on_focus_loss = false
	level.pause_controller.reset()
	level.player.set_physics_process(false)
	level.player.position = Vector2(600, 500)
	var targets: Array[EnemyController] = []
	for point: Vector2 in [Vector2(720, 500), Vector2(720, 400), Vector2(880, 400)]:
		var enemy: EnemyController = level.spawn_enemy(load("res://data/enemies/walker.tres"), point)
		check.call(enemy != null, "Ricochet test point is walkable")
		if enemy == null:
			level.queue_free()
			await settle(tree)
			return
		enemy.simulation_enabled = false
		targets.append(enemy)
	await settle(tree)
	level.registry._reindex()
	var shots: Array[Projectile] = []
	level.weapon.fired.connect(func(shot: Projectile) -> void: shots.append(shot))
	level.weapon.cooldown_remaining = 0
	level.weapon.fire_at(targets[0].health, level.weapon.current_values())
	check.call(shots.size() == 1 and shots[0].remaining_bounces == 1, "Ricochet perk is captured by real projectile delivery")
	armory._sell()
	check.call(shots[0].remaining_bounces == 1 and level.weapon.owner_stats.resolve(&"bounce", 0) == 0, "Flying ricochet retains its snapshot when the perk source is sold")
	for frame: int in 60:
		await tree.physics_frame
	check.call(targets[0].health.state.health == 30 and targets[1].health.state.health == 30 and targets[2].health.state.health == 40, "One ricochet turns toward the nearest unhit enemy and hits exactly two targets")
	level.queue_free()
	await settle(tree)


static func attack_stat_checks(tree: SceneTree, check: Callable) -> void:
	var level := (load("res://scenes/test_level.tscn") as PackedScene).instantiate()
	level.combat_enabled = false
	level.progression_ui_enabled = false
	var armory := level.get_node("Map/Objects/Armory") as BuildingSlot
	var config := armory.building.duplicate() as BuildingData
	config.perks = []
	config.perk_assignments = []
	var modifiers := {
		"cooldown": -10.0, "critical_multiplier": 1.5, "projectile_speed": 50.0,
		"pierce": 2.9, "area": 25.0, "duration": 1.0, "range": 50.0,
		"status_efficiency": 0.5, "knockback": 40.0, "damage": -12.0,
	}
	for stat: String in modifiers:
		config.perk_assignments.append(assignment(definition(StringName(stat), stat), modifiers[stat]))
	armory.building = config
	armory.initial_state = BuildingSlot.InitialState.BUILT
	tree.root.add_child(level)
	level.pause_controller.pause_on_focus_loss = false
	level.pause_controller.reset()
	var weapon: AutoWeapon = level.weapon
	weapon.set_physics_process(false)
	weapon.enabled = true
	weapon.ability = weapon.ability.duplicate() as AbilityData
	var values := AbilityLevelData.new()
	values.damage = 100
	var blast := EffectData.new()
	blast.kind = EffectData.Kind.EXPLOSION
	blast.amount = 12
	var burn := EffectData.new()
	burn.kind = EffectData.Kind.BURNING
	burn.amount = 20
	burn.duration = 2
	values.effects = [blast, burn]
	weapon.ability.levels = [values]
	var target: EnemyController = level.spawn_enemy(load("res://data/enemies/tank.tres"), level.player.position + Vector2(160, 0))
	check.call(target != null, "Attack stats fixture spawns an enemy")
	if target != null:
		target.simulation_enabled = false
		level.registry._reindex()
		weapon._physics_process(0)
		check.call(level.projectiles.get_child_count() == 1, "Perk-modified attack fires through its normal physics entry point")
		if level.projectiles.get_child_count() == 1:
			var shot := level.projectiles.get_child(0) as Projectile
			check.call(is_equal_approx(weapon.cooldown_remaining, weapon.owner_stats.limits.minimum_cooldown) and is_equal_approx(shot.event.critical_multiplier, 3.5), "Cooldown and critical multiplier perks apply to a real shot")
			check.call(shot.speed == 550 and shot.remaining_pierce == 2 and shot.bounce_range == 400 and shot.remaining_lifetime == 3, "Projectile speed, pierce, range and duration perks are captured at launch")
			check.call(shot.effects[0].radius == 97 and shot.effects[1].duration == 3 and shot.effects[1].amount == 12 and is_equal_approx(shot.event.knockback.length(), 40), "Area, status efficiency and knockback perks enter real attack snapshots")
			var previous_health: float = target.health.state.health
			level.effects.impact(target.global_position, shot.event, shot.effects, target.health)
			check.call(shot.effects[0].overrides_attack_damage and shot.effects[0].amount == 0 and target.health.state.health == previous_health, "A fixed blast reduced to zero never substitutes the primary attack damage")
			armory._sell()
			check.call(weapon.effect_snapshots(values)[0].amount == 12 and shot.effects[0].amount == 0, "New blasts use the restored damage while an in-flight shot keeps its original blast")
			var disabled: Array[StatModifier] = [StatModifier.new(&"status_efficiency", -1)]
			weapon.owner_stats.set_source(&"disabled_status_fixture", disabled)
			var stun := EffectData.new()
			stun.kind = EffectData.Kind.STUN
			stun.duration = 2
			values.effects = [stun]
			level.effects.impact(target.global_position, weapon.damage_snapshot(values), weapon.effect_snapshots(values), target.health)
			check.call(not target.health.stunned and level.effects.active_statuses_for(target.health, EffectData.Kind.STUN) == 0, "A zero-efficiency stun never activates, even for one frame")
	level.queue_free()
	await settle(tree)
