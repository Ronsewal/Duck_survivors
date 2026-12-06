extends RefCounted
## B02 module lifecycle acceptance on the integrated level.


static func settle(tree: SceneTree) -> void:
	await tree.physics_frame
	await tree.process_frame


static func run(tree: SceneTree, check: Callable) -> void:
	var level := (load("res://scenes/test_level.tscn") as PackedScene).instantiate()
	level.combat_enabled = false
	level.progression_ui_enabled = false
	var turret := level.get_node("Map/Objects/Turret") as BuildingSlot
	var farm := level.get_node("Map/Objects/Farm") as BuildingSlot
	var hq := level.get_node("Map/Objects/Hq") as BuildingSlot
	turret.initial_state = BuildingSlot.InitialState.BUILT
	turret.initial_paid_coins = 137
	farm.initial_state = BuildingSlot.InitialState.BUILT
	farm.building = farm.building.duplicate() as BuildingData
	farm.building.modules = [BuildingData.Module.PRODUCTION, BuildingData.Module.PERK, BuildingData.Module.RESEARCH, BuildingData.Module.FORTIFICATION]
	tree.root.add_child(level)
	level.pause_controller.pause_on_focus_loss = false
	level.pause_controller.reset()
	level.player.set_physics_process(false)
	await settle(tree)
	check.call(turret.module_host != null and not turret.module_host.weapons.is_empty(), "Built defense config creates building-owned weapons")
	var host := turret.module_host
	host.set_combat_enabled(true)
	check.call(host.is_active(BuildingData.Module.DEFENSE), "Defense can activate independently of the player loadout")
	for weapon: DefenseWeapon in host.weapons:
		check.call(weapon.enabled and weapon.owner_health == turret.health and weapon.owner_stats != level.player.stats, "Defense owns its building health and independent stats")
	var production: int = farm.module_host.production_amount()
	var toggles: Array[bool] = []
	farm.module_host.activation_changed.connect(func(_kind: BuildingData.Module, active: bool) -> void: toggles.append(active))
	farm.health.receive(DamageEvent.new(1, HealthComponent.Team.ENEMY))
	check.call(production > 0 and farm.module_host.production_amount() == production, "Partial farm damage does not reduce production")
	check.call(toggles.is_empty(), "Partial damage leaves all module interfaces active without lifecycle changes")
	farm.health.receive(DamageEvent.new(10000, HealthComponent.Team.ENEMY))
	check.call(farm.module_host.production_amount() == 0, "Destroyed farm disables production")
	check.call(toggles == [false, false, false, false], "Destruction disables Production, Perk, Research and Fortification exactly once")
	check.call(farm.restore() and farm.module_host.production_amount() == production, "Restored farm restores production at full health")
	check.call(toggles == [false, false, false, false, true, true, true, true], "Restoration reactivates each assigned module interface once")
	# B03 applies upgrade effects; B02 must preserve its runtime purchase ledger.
	turret.health.state.purchased_upgrades.append(&"lifecycle_purchase")
	var weapons_before: Array[DefenseWeapon] = host.weapons.duplicate()
	var children_before: int = host.get_child_count()
	turret.health.receive(DamageEvent.new(10000, HealthComponent.Team.ENEMY))
	check.call(turret.runtime_destroyed and not host.is_active(BuildingData.Module.DEFENSE) and not TargetRegistry.eligible(turret.health), "Destroyed turret disables defense and aggro immediately")
	for weapon: DefenseWeapon in host.weapons:
		check.call(not weapon.enabled and weapon.tracked_targets.is_empty(), "Destruction disables new attacks and clears tracked targets")
	await settle(tree)
	check.call(turret.physics_body.collision_layer == 0 and turret._hitbox.collision_layer == 0, "Destroyed turret removes movement and damage collision")
	check.call(turret.restore(), "Destroyed ordinary building restores successfully")
	await settle(tree)
	check.call(turret.health.state.health == turret.health.state.max_health and TargetRegistry.eligible(turret.health), "Restoration returns full HP and target eligibility")
	check.call(turret.invested_coins == 137 and turret.health.state.purchased_upgrades == [&"lifecycle_purchase"], "Restoration preserves paid investment and purchased upgrades")
	check.call(host.is_active(BuildingData.Module.DEFENSE) and turret.physics_body.collision_layer == 2 and turret._hitbox.collision_layer == 32, "Restoration returns modules and both collision layers")
	check.call(not turret.restore() and host.weapons == weapons_before and host.get_child_count() == children_before, "Repeated full restoration does not duplicate weapons or module children")
	for weapon: DefenseWeapon in host.weapons:
		check.call(weapon.enabled, "Restored turret re-enables its existing weapons")
	farm._sell()
	check.call(not farm.restore() and farm.runtime_state == BuildingSlot.InitialState.EMPTY and farm.module_host.production_amount() == 0, "Sold slot cannot be restored or produce resources")
	hq.health.receive(DamageEvent.new(10000, HealthComponent.Team.ENEMY))
	check.call(level.defeated and not hq.restore(), "HQ destruction causes defeat and cannot be restored")
	for slot: BuildingSlot in level.construction.slots:
		if slot.module_host != null:
			for weapon: DefenseWeapon in slot.module_host.weapons:
				check.call(not weapon.enabled, "HQ defeat disables every building defense weapon")
	level.queue_free()
	await tree.process_frame
	await healing_checks(tree, check)
	await production_research_checks(tree, check)


static func production_research_checks(tree: SceneTree, check: Callable) -> void:
	var level := (load("res://scenes/test_level.tscn") as PackedScene).instantiate()
	var farm := level.get_node("Map/Objects/Farm") as BuildingSlot
	farm.initial_state = BuildingSlot.InitialState.BUILT
	farm.building = farm.building.duplicate() as BuildingData
	var switch_role := UpgradeNodeData.new()
	switch_role.id = &"research_conversion"
	switch_role.remove_modules = [BuildingData.Module.PRODUCTION]
	switch_role.add_modules = [BuildingData.Module.RESEARCH]
	farm.building.upgrades = UpgradeTree.new()
	farm.building.upgrades.id = &"conversion_tree"
	farm.building.upgrades.nodes = [switch_role]
	var requirement := ResearchRequirement.new()
	requirement.building_id = farm.building.id
	var ability := AbilityData.new()
	ability.research_requirements = [requirement]
	tree.root.add_child(level)
	level.pause_controller.pause_on_focus_loss = false
	level.pause_controller.reset()
	var service: ConstructionService = level.construction
	service.set_phase(ConstructionService.Phase.DAY)
	level.player.position = farm.position + Vector2(0, 100)
	check.call(service.purchase_upgrade(farm, switch_role.id, farm.transaction_revision).is_empty(), "Graph can replace an income-producing module with Research in a day transaction")
	check.call(farm.module_host.production_amount() == 0 and level.research.allows(ability), "Conversion switches both income and the live research requirement")
	var revision: int = level.navigation.revision
	farm.health.receive(DamageEvent.new(10000, HealthComponent.Team.ENEMY))
	check.call(not level.research.allows(ability) and level.navigation.revision > revision, "Destroying a research source refreshes research eligibility and navigation")
	farm.restore()
	check.call(level.research.allows(ability) and farm.module_host.production_amount() == 0, "Restoring a converted building retains its purchased modules")
	check.call(service.reset_upgrade(farm, switch_role.id, farm.transaction_revision).is_empty() and not level.research.allows(ability) and farm.module_host.production_amount() == farm.building.production_per_night, "Reset restores the authored income and closes new research offers")
	level.queue_free()
	await tree.process_frame


static func healing_checks(tree: SceneTree, check: Callable) -> void:
	var level := (load("res://scenes/test_level.tscn") as PackedScene).instantiate()
	var farm := level.get_node("Map/Objects/Farm") as BuildingSlot
	var turret := level.get_node("Map/Objects/Turret") as BuildingSlot
	var hq := level.get_node("Map/Objects/Hq") as BuildingSlot
	farm.building = farm.building.duplicate() as BuildingData
	farm.building.modules = [BuildingData.Module.PRODUCTION, BuildingData.Module.HEALING]
	check.call(not farm.building.validate().is_empty(), "Healing requires a configured rate and radius")
	var config := HealingData.new()
	config.health_per_second = INF
	config.radius = -1
	check.call(config.validate().size() == 2, "Healing rejects invalid rate and radius")
	config.health_per_second = 8
	# One target sits exactly on the outer edge.
	config.radius = maxf(farm.position.distance_to(hq.position), farm.position.distance_to(turret.position))
	farm.building.healing = config
	farm.initial_state = BuildingSlot.InitialState.BUILT
	turret.initial_state = BuildingSlot.InitialState.BUILT
	tree.root.add_child(level)
	level.pause_controller.pause_on_focus_loss = false
	level.pause_controller.reset()
	var host := farm.module_host
	host.set_physics_process(false)
	var phase: ConstructionService = level.construction
	phase.set_phase(ConstructionService.Phase.DAY)
	var player: HealthComponent = level.player.health
	for health: HealthComponent in [farm.health, turret.health, hq.health, player]:
		health.state.health -= 20
	host._physics_process(1)
	check.call(not host.is_active(BuildingData.Module.HEALING) and hq.health.state.health == hq.health.state.max_health - 20, "Day suspends combat healing")
	phase.set_phase(ConstructionService.Phase.NIGHT)
	host._physics_process(0.5)
	check.call(hq.health.state.health == hq.health.state.max_health - 16 and turret.health.state.health == turret.health.state.max_health - 16, "Every damaged building in range receives the full rate per game second, including HQ and the radius boundary")
	check.call(farm.health.state.health == farm.health.state.max_health - 20 and player.state.health == player.state.max_health - 20, "Building Healing excludes its source and the hero")
	var turret_position := turret.position
	turret.position = farm.position + Vector2(config.radius + 1, 0)
	phase.set_phase(ConstructionService.Phase.CLEANUP)
	host._physics_process(4)
	check.call(hq.health.state.health == hq.health.state.max_health and turret.health.state.health == turret.health.state.max_health - 16, "Cleanup continues healing, respects range and caps HP")
	turret.position = turret_position
	turret.health.receive(DamageEvent.new(10000, HealthComponent.Team.ENEMY))
	host._physics_process(1)
	check.call(turret.runtime_destroyed and turret.health.state.health == 0, "Combat healing cannot resurrect destroyed buildings")
	hq.health.state.health -= 20
	farm.health.receive(DamageEvent.new(10000, HealthComponent.Team.ENEMY))
	host._physics_process(1)
	check.call(not host.is_active(BuildingData.Module.HEALING) and hq.health.state.health == hq.health.state.max_health - 20, "Destroying the healer stops its whole module immediately")
	phase.set_phase(ConstructionService.Phase.DAY)
	phase.set_phase(ConstructionService.Phase.NIGHT)
	host._physics_process(1)
	check.call(host == farm.module_host and hq.health.state.health == hq.health.state.max_health - 12, "Day repair restores a single healing source on the next night")
	host.set_physics_process(true)
	tree.paused = true
	await tree.physics_frame
	await tree.physics_frame
	check.call(hq.health.state.health == hq.health.state.max_health - 12, "Paused physics produces no healing")
	tree.paused = false
	level.queue_free()
	await tree.process_frame
