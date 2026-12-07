extends RefCounted
## B03 graph, transactional purchases, effective resources and historical refunds.


static func node(id: StringName, cost: int = 10) -> UpgradeNodeData:
	var result := UpgradeNodeData.new()
	result.id = id
	result.cost = cost
	return result


static func settle(tree: SceneTree) -> void:
	await tree.physics_frame
	await tree.process_frame


static func run(tree: SceneTree, check: Callable) -> void:
	graph_checks(check)
	var graph := UpgradeTree.new()
	graph.id = &"acceptance_tree"
	var root := node(&"root", 20)
	root.max_purchases = 2
	root.stat_changes = {&"max_health": 25.0, &"armor": 0.05, &"production_per_night": 3.0}
	var child := node(&"child", 30)
	child.prerequisites = [&"root"]
	var leaf := node(&"leaf", 40)
	leaf.prerequisites = [&"child"]
	var independent := node(&"independent", 15)
	independent.stat_changes = {&"max_health": 10.0}
	independent.add_modules = [BuildingData.Module.RESEARCH]
	var perk := PerkData.new()
	perk.id = &"upgrade_damage"
	perk.value = 2.0
	independent.perks = [perk]
	var left := node(&"left")
	left.exclusive_group = &"choice"
	var right := node(&"right")
	right.exclusive_group = &"choice"
	var gated := node(&"gated")
	gated.required_wave = 3
	gated.required_buildings = [&"armory"]
	graph.nodes = [root, child, leaf, independent, left, right, gated]
	check.call(graph.validate().is_empty() and graph.get_node_data(&"child") == child and graph.get_node_data(&"missing") == null, "Upgrade graph resolves stable IDs and accepts a valid branching tree")
	var level := (load("res://scenes/test_level.tscn") as PackedScene).instantiate()
	level.combat_enabled = false
	level.progression_ui_enabled = false
	var farm := level.get_node("Map/Objects/Farm") as BuildingSlot
	var data := farm.building.duplicate() as BuildingData
	data.upgrades = graph
	farm.building = data
	farm.initial_state = BuildingSlot.InitialState.BUILT
	farm.initial_paid_coins = 17
	var peer := BuildingSlot.new()
	peer.slot_id = &"upgrade_peer"
	peer.building = data
	peer.initial_state = BuildingSlot.InitialState.BUILT
	peer.initial_upgrades = [&"independent"]
	peer.position = Vector2(1900, 400)
	level.get_node("Map/Objects").add_child(peer)
	tree.root.add_child(level)
	level.pause_controller.pause_on_focus_loss = false
	level.pause_controller.reset()
	level.player.set_physics_process(false)
	await settle(tree)
	var service: ConstructionService = level.construction
	service.set_phase(ConstructionService.Phase.DAY)
	level.player.global_position = farm.global_position
	await settle(tree)
	var starting: int = service.wallet.balance
	check.call(peer.health.state.max_health == data.max_health + 10 and service.wallet.balance == starting, "Initial upgrades apply effective stats without charging the wallet")
	check.call(BuildingData.Module.RESEARCH in peer.effective_building.modules and peer.effective_building.perks.size() == 1 and BuildingData.Module.RESEARCH not in data.modules and data.perks.is_empty(), "Initial module and perk upgrades affect only the effective building")
	check.call(not service.upgrade_error(farm, &"missing").is_empty() and not service.upgrade_error(farm, &"child").is_empty(), "Unknown upgrades and unmet prerequisites are rejected")
	check.call(not service.upgrade_error(farm, &"gated").is_empty(), "Upgrade wave requirement is enforced")
	service.set_wave(3)
	check.call(not service.upgrade_error(farm, &"gated").is_empty(), "An unbuilt required building cannot unlock an upgrade")
	var armory := level.get_node("Map/Objects/Armory") as BuildingSlot
	armory._construct(0)
	check.call(service.upgrade_error(farm, &"gated").is_empty(), "A built required building and sufficient wave unlock the upgrade")
	armory._sell()
	service.set_phase(ConstructionService.Phase.NIGHT)
	check.call(not service.purchase_upgrade(farm, &"root", farm.transaction_revision).is_empty() and service.wallet.balance == starting, "Nighttime upgrade commands cannot spend coins")
	service.set_phase(ConstructionService.Phase.DAY)
	level.player.global_position = farm.global_position
	var revision: int = farm.transaction_revision
	check.call(not service.purchase_upgrade(farm, &"root", revision + 1).is_empty() and service.wallet.balance == starting, "A stale upgrade command leaves coins and purchases unchanged")
	service.wallet.exchange(-starting)
	check.call(not service.purchase_upgrade(farm, &"root", revision).is_empty() and farm.health.state.purchased_upgrades.is_empty(), "Insufficient coins cannot partially purchase an upgrade")
	service.wallet.exchange(starting)
	farm.health.receive(DamageEvent.new(20, HealthComponent.Team.ENEMY))
	var damaged_health: float = farm.health.state.health
	var reentry: Array[StringName] = []
	var observed: Array[bool] = []
	service.wallet.changed.connect(func() -> void:
		observed.append(farm.health.state.purchased_upgrades == [&"root"] and service.wallet.balance == starting - 20)
		reentry.append(service.purchase_upgrade(farm, &"independent", farm.transaction_revision)), CONNECT_ONE_SHOT)
	check.call(service.purchase_upgrade(farm, &"root", farm.transaction_revision).is_empty(), "A valid upgrade purchase succeeds")
	check.call(observed == [true] and reentry == [&"BUILD_BUSY"], "Wallet observers see committed upgrades and cannot reenter an upgrade purchase")
	check.call(farm.health.state.health == damaged_health, "Increasing maximum health through an upgrade does not heal existing damage")
	check.call(farm.transaction_revision > revision and service.wallet.balance == starting - 20 and farm.upgrade_payments.size() == 1, "Upgrade purchase advances revision and records its actual payment")
	check.call(not service.purchase_upgrade(farm, &"independent", revision).is_empty(), "A delayed second purchase cannot reuse the previous revision")
	check.call(service.purchase_upgrade(farm, &"root", farm.transaction_revision).is_empty(), "Repeatable upgrades allow their configured second purchase")
	check.call(not service.purchase_upgrade(farm, &"root", farm.transaction_revision).is_empty() and farm.health.state.purchased_upgrades.count(&"root") == 2, "Repeat purchase limit prevents a third charge")
	check.call(farm.health.state.max_health == data.max_health + 50 and is_equal_approx(farm.effective_building.armor, data.armor + 0.1) and farm.module_host.production_amount() == data.production_per_night + 6, "Repeated upgrades add building health, armor and production")
	check.call(data.max_health == 150 and peer.health.state.max_health == data.max_health + 10 and peer.effective_building != farm.effective_building, "Effective resources and stats remain independent across slots sharing a template")
	for upgrade_id: StringName in [&"child", &"leaf", &"independent", &"left"]:
		check.call(service.purchase_upgrade(farm, upgrade_id, farm.transaction_revision).is_empty(), "Eligible branch purchase %s succeeds" % upgrade_id)
	var before_choice: int = service.wallet.balance
	check.call(not service.purchase_upgrade(farm, &"right", farm.transaction_revision).is_empty() and service.wallet.balance == before_choice, "Exclusive branch selection prevents buying its sibling")
	farm.health.receive(DamageEvent.new(10000, HealthComponent.Team.ENEMY))
	check.call(farm.restore() and farm.health.state.max_health == data.max_health + 60 and farm.health.state.purchased_upgrades.count(&"root") == 2, "Destruction and restoration preserve repeated upgrades and their effective stats")
	var before_reset: int = service.wallet.balance
	root.cost = 900
	child.cost = 901
	leaf.cost = 902
	check.call(service.reset_upgrade(farm, &"root", farm.transaction_revision).is_empty(), "A selected upgrade and its transitive dependents can be reset")
	check.call(service.wallet.balance == before_reset + 110 and farm.health.state.purchased_upgrades == [&"independent", &"left"], "Cascade reset refunds both root payments and descendants at historical prices while retaining independent nodes")
	check.call(farm.health.state.max_health == data.max_health + 10 and farm.module_host.production_amount() == data.production_per_night, "Cascade reset recomputes stats and production from remaining purchases")
	check.call(farm.health.state.health == farm.health.state.max_health, "Removing maximum health clamps current health to the lower maximum")
	check.call(not service.reset_upgrade(farm, &"root", farm.transaction_revision).is_empty() and service.wallet.balance == before_reset + 110, "Repeated reset cannot refund the same purchase twice")
	var before_sale: int = service.wallet.balance
	check.call(service.sell(farm, farm.transaction_revision).is_empty() and service.wallet.balance == before_sale + 42, "Sale refunds base investment plus retained upgrades without refunding reset nodes twice")
	check.call(farm.upgrade_payments.is_empty() and farm.health.state.purchased_upgrades.is_empty(), "Sale clears all upgrade runtime ledgers")
	level.player.global_position = peer.global_position
	var before_free: int = service.wallet.balance
	check.call(service.reset_upgrade(peer, &"independent", peer.transaction_revision).is_empty() and service.wallet.balance == before_free, "Resetting a free initial upgrade never creates currency")
	check.call(peer.health.state.max_health == data.max_health and peer.initial_upgrades == [&"independent"], "Reset removes initial runtime effects without mutating authoring presets")
	check.call(BuildingData.Module.RESEARCH not in peer.effective_building.modules and peer.effective_building.perks.is_empty(), "Reset removes upgrade-added modules and perks")
	level.queue_free()
	await settle(tree)
	await effect_checks(tree, check)
	await gatling_checks(tree, check)
	await preload("res://tests/fixtures/x03/example_suite.gd").run(tree, check)


static func graph_checks(check: Callable) -> void:
	var invalid := node(&"invalid", -1)
	check.call(not invalid.validate().is_empty(), "Upgrade node rejects negative cost")
	invalid.cost = 0
	invalid.max_purchases = 0
	check.call(not invalid.validate().is_empty(), "Upgrade node rejects a zero purchase limit")
	invalid.max_purchases = 1
	invalid.stat_changes = {&"max_health": NAN}
	check.call(not invalid.validate().is_empty(), "Upgrade node rejects nonfinite stat effects")
	var graph := UpgradeTree.new()
	graph.id = &"graph_validation"
	var a := node(&"a")
	var b := node(&"b")
	graph.nodes = [a, b]
	a.prerequisites = [&"b"]
	b.prerequisites = [&"a"]
	check.call(not graph.validate().is_empty(), "Upgrade validation rejects indirect prerequisite cycles")
	b.prerequisites.clear()
	a.prerequisites = [&"missing"]
	check.call(not graph.validate().is_empty(), "Upgrade validation rejects missing prerequisite references")
	a.prerequisites.clear()
	b.id = &"a"
	check.call(not graph.validate().is_empty(), "Upgrade validation rejects duplicate IDs")
	b.id = &"b"
	a.exclusive_group = &"branch"
	b.exclusive_group = &"branch"
	var impossible := node(&"impossible")
	impossible.prerequisites = [&"a", &"b"]
	graph.nodes.append(impossible)
	check.call(not graph.validate().is_empty(), "Upgrade validation rejects a node requiring two exclusive branches")
	impossible.prerequisites = [&"b"]
	b.prerequisites = [&"a"]
	check.call(not graph.validate().is_empty(), "Upgrade validation rejects transitive exclusive prerequisite conflicts")


static func effect_checks(tree: SceneTree, check: Callable) -> void:
	var graph := UpgradeTree.new()
	graph.id = &"effect_acceptance"
	var armed := node(&"armed", 0)
	armed.max_purchases = 2
	armed.add_modules = [BuildingData.Module.DEFENSE]
	armed.add_defenses = [load("res://data/buildings/turret_defense.tres") as DefenseData]
	var texture := GradientTexture2D.new()
	texture.gradient = Gradient.new()
	armed.texture = texture
	armed.preview_color = Color("be723d")
	var peaceful := node(&"peaceful", 0)
	peaceful.prerequisites = [&"armed"]
	peaceful.remove_modules = [BuildingData.Module.DEFENSE]
	graph.nodes = [armed, peaceful]
	var data := (load("res://data/buildings/farm.tres") as BuildingData).duplicate() as BuildingData
	data.upgrades = graph
	var preset := BuildingSlot.new()
	preset.slot_id = &"repeat_preset_validation"
	preset.building = data
	preset.initial_state = BuildingSlot.InitialState.BUILT
	preset.initial_upgrades = [&"armed", &"armed"]
	check.call(preset.validate_configuration().is_empty(), "Repeated initial upgrades are valid within the configured purchase limit")
	preset.initial_upgrades.append(&"armed")
	check.call(not preset.validate_configuration().is_empty(), "Initial upgrades cannot exceed their repeat purchase limit")
	preset.free()
	check.call(ResourceSaver.save(graph, "res://.tools/test_fixtures/upgrade_effects_roundtrip.tres") == OK, "Upgrade effects serialize as authored resources")
	var restored := ResourceLoader.load("res://.tools/test_fixtures/upgrade_effects_roundtrip.tres", "", ResourceLoader.CACHE_MODE_IGNORE) as UpgradeTree
	var restored_armed := restored.get_node_data(&"armed")
	check.call(restored_armed.max_purchases == 2 and restored_armed.add_modules == armed.add_modules and restored_armed.add_defenses.size() == 1 and restored_armed.texture != null and restored_armed.preview_color == armed.preview_color and restored.get_node_data(&"peaceful").remove_modules == peaceful.remove_modules, "Resource round-trip preserves repeat limits, defenses, module changes and presentation effects")
	var level := (load("res://scenes/test_level.tscn") as PackedScene).instantiate()
	level.combat_enabled = false
	level.progression_ui_enabled = false
	var farm := level.get_node("Map/Objects/Farm") as BuildingSlot
	farm.building = data
	farm.initial_state = BuildingSlot.InitialState.BUILT
	tree.root.add_child(level)
	level.pause_controller.pause_on_focus_loss = false
	level.pause_controller.reset()
	level.player.set_physics_process(false)
	await settle(tree)
	var service: ConstructionService = level.construction
	service.set_phase(ConstructionService.Phase.DAY)
	level.player.global_position = farm.global_position
	check.call(service.purchase_upgrade(farm, &"armed", farm.transaction_revision).is_empty() and farm.module_host.weapons.size() == 1, "Adding a defense module creates its configured weapon")
	var weapon: DefenseWeapon = farm.module_host.weapons[0]
	check.call(not weapon.enabled and weapon.owner_health == farm.health and farm._sprite.texture == texture and farm.effective_building.preview_color == armed.preview_color, "Upgrade replaces runtime presentation and creates a building-owned defense inactive during day")
	level.combat_enabled = true
	service.set_phase(ConstructionService.Phase.NIGHT)
	check.call(weapon.enabled, "Upgrade-added defense activates when the level enters night combat")
	farm.health.receive(DamageEvent.new(10000, HealthComponent.Team.ENEMY))
	check.call(not weapon.enabled and farm.restore() and weapon.enabled and farm.module_host.weapons.size() == 1, "Destruction and restoration disable and restore the upgrade-added defense without duplication")
	check.call(not service.purchase_upgrade(farm, &"peaceful", farm.transaction_revision).is_empty() and weapon.enabled, "Night rejects module changes while retaining the active restored defense")
	service.set_phase(ConstructionService.Phase.DAY)
	level.player.global_position = farm.global_position
	check.call(not weapon.enabled, "Returning to day deactivates the restored defense before transactions")
	check.call(service.purchase_upgrade(farm, &"peaceful", farm.transaction_revision).is_empty() and farm.module_host.weapons.is_empty() and not weapon.enabled, "Removing the defense module clears and disables its existing weapons")
	await settle(tree)
	check.call(not is_instance_valid(weapon), "Rebuilt module host releases removed weapon instances")
	check.call(service.reset_upgrade(farm, &"peaceful", farm.transaction_revision).is_empty() and farm.module_host.weapons.size() == 1 and not farm.module_host.weapons[0].enabled, "Resetting a module removal rebuilds the retained defense upgrade inactive during day")
	service.set_phase(ConstructionService.Phase.NIGHT)
	check.call(farm.module_host.weapons[0].enabled and not service.reset_upgrade(farm, &"armed", farm.transaction_revision).is_empty(), "Rebuilt defense activates at night while night rejects upgrade resets")
	service.set_phase(ConstructionService.Phase.DAY)
	level.player.global_position = farm.global_position
	check.call(service.reset_upgrade(farm, &"armed", farm.transaction_revision).is_empty() and farm.module_host.weapons.is_empty() and farm._sprite.texture == data.texture and farm.effective_building.preview_color == data.preview_color, "Resetting the defense upgrade restores base weapons, texture and color")
	check.call(data.defenses.is_empty() and BuildingData.Module.DEFENSE not in data.modules and data.texture != texture, "Defense and presentation effects leave the authoring resource unchanged")
	level.queue_free()
	await settle(tree)


static func gatling_checks(tree: SceneTree, check: Callable) -> void:
	var level := (load("res://scenes/test_level.tscn") as PackedScene).instantiate()
	level.combat_enabled = false
	level.progression_ui_enabled = false
	var turret := level.get_node("Map/Objects/Turret") as BuildingSlot
	turret.initial_state = BuildingSlot.InitialState.BUILT
	tree.root.add_child(level)
	level.pause_controller.pause_on_focus_loss = false
	level.pause_controller.reset()
	level.player.set_physics_process(false)
	var service: ConstructionService = level.construction
	service.set_phase(ConstructionService.Phase.DAY)
	level.player.global_position = turret.global_position
	await settle(tree)
	var upgrade_id := &"gatling_turret"
	var upgrades := turret.building.upgrades.nodes
	check.call(upgrades.size() == 1 and upgrades[0].id == upgrade_id, "The turret offers only the Gatling upgrade")
	var base := turret.module_host.weapons[0]
	var base_defense := base.config
	var bought := service.purchase_upgrade(turret, upgrade_id, turret.transaction_revision).is_empty()
	var mounts := turret.module_host.weapons
	var replaced := bought and mounts.size() == 1 and mounts[0] != base and base.is_queued_for_deletion() and not base.enabled
	check.call(replaced, "Purchasing Gatling replaces the only base mount")
	if replaced:
		var gun := mounts[0]
		gun.set_physics_process(false)
		var uzi := (load("res://data/abilities/starting/uzi.tres") as AbilityData).levels[0]
		check.call(is_equal_approx(gun.current_values().cooldown, uzi.cooldown) and gun.current_values().damage > uzi.damage,
			"Gatling matches the base Uzi cooldown and deals more damage per bullet")
		level.combat_enabled = true
		service.set_phase(ConstructionService.Phase.NIGHT)
		for weapon: AutoWeapon in level.weapons.values():
			weapon.enabled = false
		var enemy: EnemyController = level.spawn_enemy(load("res://data/enemies/walker.tres"), turret.global_position + Vector2(200, 0))
		check.call(enemy != null, "Gatling has a test target in range")
		if enemy != null:
			enemy.set_physics_process(false)
			enemy.attack_controller.set_physics_process(false)
			await settle(tree)
			var damage: Array[float] = []
			gun.fired.connect(func(shot: Projectile) -> void: damage.append(shot.event.damage))
			gun._physics_process(0.01)
			gun._physics_process(uzi.cooldown - 0.01)
			check.call(damage.size() == 1, "Gatling waits for its cooldown before the next shot")
			gun._physics_process(0.02)
			check.call(damage == [15.0, 15.0], "Gatling fires rapid projectiles with the upgraded damage")
		service.set_phase(ConstructionService.Phase.DAY)
		level.player.global_position = turret.global_position
		check.call(service.reset_upgrade(turret, upgrade_id, turret.transaction_revision).is_empty()
			and mounts.size() == 1 and mounts[0].config == base_defense, "Resetting Gatling restores the original turret mount")
	level.queue_free()
	await settle(tree)
