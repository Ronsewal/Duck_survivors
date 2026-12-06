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
