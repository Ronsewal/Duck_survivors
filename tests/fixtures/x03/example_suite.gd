extends RefCounted
## Exercise the authored upgrade graphs and module combinations on a test map.


static func check_graphs(hq: BuildingData, farm: BuildingData, armory: BuildingData, check: Callable) -> void:
	var linear := hq.upgrades
	var second_wall := linear.get_node_data(&"hq_walls_2")
	check.call(hq.validate().is_empty() and second_wall != null and second_wall.prerequisites == [&"hq_walls_1"], "Authored HQ graph contains a linear wall upgrade sequence")
	var independent := farm.upgrades
	var farm_output := independent.get_node_data(&"farm_output")
	var farm_walls := independent.get_node_data(&"farm_walls")
	check.call(farm.validate().is_empty() and farm_output != null and farm_walls != null and farm_output.prerequisites.is_empty() and farm_walls.prerequisites.is_empty() and farm_output.max_purchases > 1 and farm_walls.max_purchases > 1, "Authored farm graph supports independent repeatable improvements")
	var weapon_tree := armory.upgrades
	var tuning := weapon_tree.get_node_data(&"armory_heavy")
	var enhancement := weapon_tree.get_node_data(&"armory_light")
	check.call(armory.validate().is_empty() and tuning != null and enhancement != null and tuning.prerequisites == [&"armory_training_1"] and enhancement.prerequisites == [&"armory_heavy"] and tuning.starting_weapon_rank == 3 and enhancement.starting_weapon_rank == 4, "Authored Armory graph progresses from training through tuning to the weapon enhancement")


static func run(tree: SceneTree, check: Callable) -> void:
	var config := load("res://tests/fixtures/x03/field_turret.tres") as BuildingData
	var valid := config != null and config.validate().is_empty()
	check.call(valid, "Authored field turret, local perk and repair graph load and validate")
	if not valid:
		return
	var level := (load("res://scenes/test_level.tscn") as PackedScene).instantiate()
	level.combat_enabled = false
	level.progression_ui_enabled = false
	var hq := level.get_node("Map/Objects/Hq") as BuildingSlot
	var farm := level.get_node("Map/Objects/Farm") as BuildingSlot
	var armory := level.get_node("Map/Objects/Armory") as BuildingSlot
	check_graphs(hq.building, farm.building, armory.building, check)
	armory.initial_state = BuildingSlot.InitialState.BUILT
	var near_turret := level.get_node("Map/Objects/Turret") as BuildingSlot
	near_turret.initial_state = BuildingSlot.InitialState.BUILT
	var far_turret := BuildingSlot.new()
	far_turret.slot_id = &"far_turret"
	far_turret.building = near_turret.building
	far_turret.initial_state = BuildingSlot.InitialState.BUILT
	far_turret.position = near_turret.position + Vector2(0, 620)
	var field_turret := BuildingSlot.new()
	field_turret.slot_id = &"field_turret"
	field_turret.building = config
	field_turret.initial_state = BuildingSlot.InitialState.BUILT
	field_turret.position = near_turret.position + Vector2(340, 0)
	level.get_node("Map/Objects").add_child(far_turret)
	level.get_node("Map/Objects").add_child(field_turret)
	tree.root.add_child(level)
	level.pause_controller.pause_on_focus_loss = false
	level.pause_controller.reset()
	level.player.set_physics_process(false)
	level.player.global_position = field_turret.global_position
	await tree.physics_frame
	await tree.process_frame
	check.call(hq.building.is_headquarters() and hq.module_host.production_amount() == hq.building.production_per_night and hq.module_host.production_amount() > 0, "Authored HQ combines defeat conditions with production")
	var global_training: PerkAssignment = armory.building.perk_assignments[0]
	check.call(global_training.perk.local_radius == 0 and level.weapon.owner_stats.resolve(&"damage", 10) == 10 + global_training.value, "Authored global training reaches the player away from the armory")
	var local_training: PerkAssignment = config.perk_assignments[0]
	var near_weapon: DefenseWeapon = near_turret.module_host.weapons[0]
	var far_weapon: DefenseWeapon = far_turret.module_host.weapons[0]
	check.call(field_turret.module_host.weapons[0].owner_stats.resolve(&"damage", 10) == 10 + local_training.value, "Authored Defense + Perk equips and modifies the field turret")
	check.call(near_weapon.owner_stats.resolve(&"damage", 10) == 10 + local_training.value and far_weapon.owner_stats.resolve(&"damage", 10) == 10, "Authored local training only reaches matching defenses inside its radius")
	var service: ConstructionService = level.construction
	service.set_phase(ConstructionService.Phase.DAY)
	check.call(service.purchase_upgrade(field_turret, &"field_repair", field_turret.transaction_revision).is_empty(), "Authored field repairs can be purchased through the graph")
	var healing := field_turret.effective_building.healing
	check.call(healing != null and healing.radius == 360.0 and healing.health_per_second == 12.0, "Authored field repairs preserve configured range and healing rate")
	level.combat_enabled = true
	service.set_phase(ConstructionService.Phase.NIGHT)
	check.call(field_turret.module_host.is_active(BuildingData.Module.HEALING) and field_turret.module_host.weapons.size() == 1 and field_turret.module_host.weapons[0].enabled, "Authored field repairs activate alongside the retained Defense mount in combat")
	service.set_phase(ConstructionService.Phase.DAY)
	level.player.global_position = field_turret.global_position
	check.call(service.purchase_upgrade(field_turret, &"defense_specialization", field_turret.transaction_revision).is_empty(), "Authored specialization can be purchased after field repairs")
	check.call(field_turret.effective_building.healing == null and BuildingData.Module.HEALING not in field_turret.effective_building.modules and field_turret.module_host.weapons.size() == 1, "Authored specialization removes Healing and retains Defense")
	check.call(near_weapon.owner_stats.resolve(&"damage", 10) == 10, "Authored specialization removes the local defense bonus immediately")
	check.call(service.reset_upgrade(field_turret, &"defense_specialization", field_turret.transaction_revision).is_empty(), "Resetting the authored specialization retains field repairs")
	check.call(field_turret.effective_building.healing != null and near_weapon.owner_stats.resolve(&"damage", 10) == 10 + local_training.value, "Reset restores the configured Healing and local defense bonus")
	level.queue_free()
	await tree.process_frame
