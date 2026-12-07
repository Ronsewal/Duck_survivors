extends RefCounted
## B01 acceptance: real physics, command admission, paid ledger and automatic proximity UI.


static func settle(tree: SceneTree) -> void:
	await tree.physics_frame
	await tree.process_frame


static func run(tree: SceneTree, check: Callable) -> void:
	var wallet := CoinWallet.new(200)
	check.call(not wallet.exchange(-201) and wallet.balance == 200, "Wallet rejects overspending without a partial debit")
	check.call(not wallet.can_afford(-1), "A negative price cannot credit the wallet")
	var recursive_results: Array[bool] = []
	var wallet_listener := func() -> void: recursive_results.append(wallet.exchange(100))
	wallet.changed.connect(wallet_listener)
	check.call(wallet.exchange(-80) and wallet.balance == 120 and recursive_results == [false], "Wallet notifications cannot reenter an atomic exchange")
	wallet.changed.disconnect(wallet_listener)
	var full_wallet := CoinWallet.new(9223372036854775807)
	check.call(not full_wallet.exchange(1) and full_wallet.balance == 9223372036854775807, "Wallet rejects integer overflow")

	var level := (load("res://scenes/test_level.tscn") as PackedScene).instantiate()
	level.combat_enabled = false
	level.progression_ui_enabled = false
	var map := level.get_node("Map") as LevelMap
	var farm := map.get_node("Objects/Farm") as BuildingSlot
	var free := preset(map, farm.building, &"free_farm", Vector2(300, 400), BuildingSlot.InitialState.BUILT)
	var paid := preset(map, farm.building, &"paid_farm", Vector2(700, 400), BuildingSlot.InitialState.BUILT)
	paid.initial_paid_coins = 37
	var ruins := preset(map, farm.building, &"ruined_farm", Vector2(1100, 400), BuildingSlot.InitialState.DESTROYED)
	ruins.initial_paid_coins = 23
	var armory := map.get_node("Objects/Armory") as BuildingSlot
	var upgraded := preset(map, armory.building, &"upgraded_armory", Vector2(1500, 400), BuildingSlot.InitialState.BUILT)
	upgraded.initial_upgrades = [&"armory_training_1"]
	var passthrough_data := farm.building.duplicate() as BuildingData
	passthrough_data.id = &"passthrough_building"
	passthrough_data.blocks_movement = false
	passthrough_data.hitbox_size = Vector2(40, 30)
	var passthrough := preset(map, passthrough_data, &"passthrough_slot", Vector2(1900, 400), BuildingSlot.InitialState.EMPTY)
	tree.root.add_child(level)
	level.pause_controller.pause_on_focus_loss = false
	level.pause_controller.reset()
	level.player.set_physics_process(false)
	await settle(tree)
	var service: ConstructionService = level.construction
	var player: PlayerController = level.player
	var ui: ConstructionPanel = level.construction_ui
	var hq := map.get_node("Objects/Hq") as BuildingSlot
	check.call(map.validate_layout().is_empty(), "B01 map accepts free, paid, destroyed and upgraded presets")
	check.call(service.wallet.balance == 200, "Construction wallet starts from the level EconomyData")
	check.call(farm.health != free.health and farm.health.state != free.health.state and farm.health.stats != free.health.stats, "Slots sharing BuildingData have independent health and stats")
	check.call(upgraded.health.state.purchased_upgrades == [&"armory_training_1"], "Initial upgrades are copied into per-slot runtime state")
	upgraded.health.state.purchased_upgrades.clear()
	check.call(upgraded.initial_upgrades == [&"armory_training_1"], "Runtime upgrade collections cannot change scene presets")
	check.call(ruins.runtime_destroyed and not TargetRegistry.eligible(ruins.health) and ruins.physics_body.collision_layer == 0, "Initially destroyed buildings start without collision or aggro")
	check.call(farm.health.state.level == 0 and free.health.state.level == 1, "Empty building slots start at level zero; built presets start at level one")
	player.global_position = farm.global_position
	await settle(tree)
	check.call(service.build(farm, 0) == &"BUILD_DAY_ONLY", "Night rejects construction")
	service.set_phase(ConstructionService.Phase.CLEANUP)
	check.call(service.build(farm, 0) == &"BUILD_DAY_ONLY", "Cleanup rejects construction")
	service.set_phase(ConstructionService.Phase.DAY)
	farm.unlock_wave = 2
	check.call(service.build(farm, 0) == &"BUILD_LOCKED" and service.wallet.balance == 200, "Locked slots cannot spend coins")
	service.set_wave(2)
	check.call(service.build_error(farm).is_empty(), "A slot becomes available at its configured wave")
	farm.unlock_wave = 1
	player.position = Vector2(1280, 1800)
	check.call(service.build(farm, 0) == &"BUILD_TOO_FAR", "Construction commands enforce interaction distance")
	player.global_position = farm.global_position
	player.health.receive(DamageEvent.new(10000, HealthComponent.Team.ENEMY))
	check.call(service.build(farm, 0) == &"BUILD_ALIVE_ONLY", "Ghost cannot construct or sell")
	check.call(player.try_revive(), "Construction fixture revives safely outside the footprint")
	level.pause_controller.set_reason(&"pause", true)
	check.call(service.build(farm, 0) == &"BUILD_PAUSED", "Always UI cannot bypass the paused command guard")
	level.pause_controller.reset()
	player.position = farm.position
	await settle(tree)
	check.call(service.build_error(farm).is_empty(), "Daytime construction allows the living player inside the footprint")
	var foreign := BuildingSlot.new()
	foreign.building = farm.building
	check.call(service.build(foreign, 0) == &"BUILD_INVALID_SLOT", "Commands cannot purchase a foreign slot or choose a different building type")
	foreign.free()
	var revision: int = level.navigation.revision
	check.call(level.navigation.walkable(farm.position), "Empty slot is walkable in navigation")
	var observed: Array[bool] = []
	var reentry: Array[StringName] = []
	var observe := func() -> void:
		observed.append(farm.is_built() and farm.invested_coins == 80 and service.wallet.balance == 120)
		reentry.append(service.sell(farm, farm.transaction_revision))
	service.wallet.changed.connect(observe, CONNECT_ONE_SHOT)
	check.call(service.build(farm, 0).is_empty(), "A valid daytime build succeeds")
	check.call(farm.health.state.level == 1, "Construction advances the empty slot to its base building level")
	check.call(observed == [true] and reentry == [&"BUILD_BUSY"], "Transaction observers see both the final balance and building; reentrant sale is rejected")
	check.call(farm.is_built() and farm.initial_state == BuildingSlot.InitialState.EMPTY and farm.invested_coins == 80, "Building changes runtime state without changing the scene template")
	check.call(service.build(farm, 0) == &"BUILD_OCCUPIED" and service.wallet.balance == 120, "Repeated build command cannot charge twice")
	check.call(level.navigation.revision == revision + 1 and not level.navigation.walkable(farm.position), "Construction rebuilds navigation and invalidates its path cache")
	await settle(tree)
	check.call(not player.test_move(Transform2D(0, farm.position + Vector2(0, 100)), Vector2(0, -100)), "Daytime buildings allow the real player body through")
	service.set_phase(ConstructionService.Phase.NIGHT)
	check.call(player.test_move(Transform2D(0, farm.position + Vector2(0, 100)), Vector2(0, -100)), "Night restores building collision for the player")
	service.set_phase(ConstructionService.Phase.DAY)
	player.global_position = farm.global_position
	check.call(TargetRegistry.eligible(farm.health) and farm.get_node("Hitbox").collision_layer == 32, "New construction becomes a registered damage target")
	farm.health.receive(DamageEvent.new(10, HealthComponent.Team.ENEMY))
	check.call(farm.health.state.health == 140 and free.health.state.health == 150, "Damage to a built slot does not affect another slot of the same type")
	var enemy: EnemyController = level.spawn_enemy(load("res://data/enemies/walker.tres"), farm.position + Vector2(180, 0))
	enemy.simulation_enabled = false
	enemy.data = enemy.data.duplicate() as EnemyData
	enemy.data.can_distract = false
	enemy.refresh_target()
	check.call(enemy.anchor == farm.health, "Enemy AI can acquire a newly purchased building")
	service.set_phase(ConstructionService.Phase.NIGHT)
	check.call(service.sell(farm, farm.transaction_revision) == &"BUILD_DAY_ONLY", "Night also rejects selling an existing building")
	service.set_phase(ConstructionService.Phase.DAY)
	player.global_position = farm.global_position
	var old_price: int = farm.building.construction_cost
	farm.building.construction_cost = 999
	check.call(service.sell(farm, farm.transaction_revision).is_empty() and service.wallet.balance == 200, "Sale refunds the recorded paid amount rather than the current template price")
	farm.building.construction_cost = old_price
	check.call(service.sell(farm, farm.transaction_revision) == &"BUILD_EMPTY" and service.wallet.balance == 200, "Repeated sale cannot create a second refund")
	check.call(farm.health.state.level == 0, "Sale resets the slot level to zero")
	enemy.refresh_target()
	check.call(enemy.anchor != farm.health and not TargetRegistry.eligible(farm.health), "Selling immediately excludes the building from enemy targeting")
	await settle(tree)
	check.call(level.navigation.walkable(farm.position) and not player.test_move(Transform2D(0, farm.position + Vector2(0, 100)), Vector2(0, -100)), "Sale removes physical collision and restores navigation")
	enemy.queue_free()
	await settle(tree)
	check.call(service.build(farm, 0) == &"BUILD_STALE" and service.wallet.balance == 200, "A delayed build command from before the sale is rejected by revision")
	check.call(service.build(farm, farm.transaction_revision).is_empty(), "A fresh command can rebuild a sold slot")
	await settle(tree)
	farm.health.receive(DamageEvent.new(10000, HealthComponent.Team.ENEMY))
	check.call(farm.runtime_destroyed and farm.invested_coins == 80 and not level.navigation.walkable(hq.position), "Destruction preserves paid investments without changing HQ navigation")
	check.call(not TargetRegistry.eligible(farm.health) and level.navigation.walkable(farm.position), "Destroyed construction loses aggro and navigation blocking")
	check.call(service.sell(farm, farm.transaction_revision).is_empty() and service.wallet.balance == 200, "Destroyed ordinary building can be sold for its actual investment")
	for item: BuildingSlot in [free, paid, ruins]:
		player.global_position = item.global_position
		await settle(tree)
		var before: int = service.wallet.balance
		var investment: int = item.invested_coins
		check.call(service.sell(item, item.transaction_revision).is_empty() and service.wallet.balance == before + investment, "Preset %s refunds exactly %d historical coins" % [item.slot_id, investment])
	check.call(service.wallet.balance == 260, "Free presets create no currency; explicit paid presets refund once")
	player.global_position = hq.global_position
	check.call(service.sell(hq, hq.transaction_revision) == &"BUILD_HQ_NO_SELL", "Headquarters is protected from sale")
	service.wallet.exchange(-service.wallet.balance)
	player.global_position = farm.global_position
	await settle(tree)
	check.call(service.build(farm, farm.transaction_revision) == &"BUILD_NO_COINS" and not farm.is_built(), "Insufficient funds leave both slot and balance unchanged")
	service.wallet.exchange(200)
	player.global_position = passthrough.global_position
	await settle(tree)
	check.call(service.build(passthrough, 0).is_empty(), "Data can configure a walkable building")
	await settle(tree)
	check.call(passthrough.physics_body.collision_layer == 0 and level.navigation.walkable(passthrough.position) and TargetRegistry.eligible(passthrough.health), "Walkable buildings remain damageable without blocking navigation")
	var damage_shape := passthrough.get_node("Hitbox").get_child(0) as CollisionShape2D
	check.call((damage_shape.shape as RectangleShape2D).size == Vector2(40, 30), "Building hitbox is independent of movement footprint and graphics")
	await ui_checks(tree, level, farm, check)
	player.global_position = farm.global_position
	service.set_phase(ConstructionService.Phase.DAY)
	hq.health.receive(DamageEvent.new(10000, HealthComponent.Team.ENEMY))
	check.call(level.defeated and service.phase == ConstructionService.Phase.ENDED and not ui.is_open(), "HQ defeat closes construction and ends its command authority immediately")
	check.call(service.build(farm, farm.transaction_revision) == &"BUILD_DAY_ONLY", "Defeat cannot be bypassed by a delayed construction command")
	service.set_phase(ConstructionService.Phase.DAY)
	check.call(service.phase == ConstructionService.Phase.ENDED, "An ended session cannot reopen construction through a late phase callback")
	level.queue_free()
	await settle(tree)
	await validation_checks(tree, check)


static func preset(map: LevelMap, data: BuildingData, id: StringName, point: Vector2, state: BuildingSlot.InitialState) -> BuildingSlot:
	var slot := BuildingSlot.new()
	slot.slot_id = id
	slot.building = data
	slot.position = point
	slot.initial_state = state
	map.get_node("Objects").add_child(slot)
	return slot


static func ui_checks(tree: SceneTree, level: Node2D, farm: BuildingSlot, check: Callable) -> void:
	var ui: ConstructionPanel = level.construction_ui
	var player: PlayerController = level.player
	var service: ConstructionService = level.construction
	var edge: float = farm.building.footprint.y / 2
	player.global_position = farm.to_global(Vector2(0, edge + 1))
	await settle(tree)
	check.call(not ui.is_open(), "Standing just outside the footprint does not open construction")
	player.global_position = farm.to_global(Vector2(0, edge - 1))
	Input.action_press("move_right")
	level.joystick.begin(0, Vector2(200, 900))
	level.joystick.update_pointer(Vector2(260, 900))
	await settle(tree)
	check.call(ui.is_open() and ui.selected == farm, "Stepping inside the footprint automatically opens construction")
	check.call(player.input_enabled and level.joystick.enabled and level.joystick.active_pointer == 0 and Input.is_action_pressed("move_right"), "Automatic opening preserves keyboard and continuous joystick input")
	check.call(ui.get_node_or_null("Backdrop") == null and ui.get_node_or_null("Panel/Content/Actions/Close") == null, "Construction has neither a closing backdrop nor a close button")
	player.reset_input()
	check.call(ui.action.text.contains("80") and not ui.action.disabled, "Purchase panel uses the fixed slot type and real price")
	ui.action.pressed.emit()
	var balance: int = service.wallet.balance
	ui.action.pressed.emit()
	check.call(farm.is_built() and service.wallet.balance == balance and ui.is_open(), "Rapid second UI tap cannot sell a purchase, and the menu stays open")
	player.global_position = farm.to_global(Vector2(0, edge + 1))
	await settle(tree)
	check.call(ui.is_open() and service.sell_error(farm).is_empty(), "Close margin retains the menu and command admission just outside the footprint")
	player.position.y += service.map.data.building_interaction_close_margin
	await settle(tree)
	check.call(not ui.is_open(), "Leaving the close margin automatically hides construction")
	player.position.y -= service.map.data.building_interaction_close_margin
	await settle(tree)
	check.call(not ui.is_open(), "The hysteresis band does not reopen a dismissed menu")
	service.set_phase(ConstructionService.Phase.NIGHT)
	check.call(not ui.is_open(), "Changing to night immediately closes construction")
	service.set_phase(ConstructionService.Phase.DAY)
	player.global_position = farm.global_position
	await settle(tree)
	check.call(ui.is_open(), "Beginning day inside a zone automatically restores construction")
	level.pause_controller.set_reason(&"pause", true)
	check.call(not ui.is_open() and not player.input_enabled, "Manual pause closes construction and disables movement")
	level.pause_controller.reset()
	await settle(tree)
	check.call(ui.is_open() and player.input_enabled, "Resuming inside a zone automatically restores construction and movement")
	level.progression_ui_enabled = true
	level.experience.add_experience(10)
	await settle(tree)
	check.call(tree.paused and not ui.is_open(), "Level Up hides construction")
	while level.experience.pending_levelups > 0:
		level.choices.skip()
	await settle(tree)
	check.call(ui.is_open(), "Completing Level Up restores the menu inside its zone")
	player.health.invulnerability_remaining = 0
	player.health.receive(DamageEvent.new(10000, HealthComponent.Team.ENEMY))
	check.call(not ui.is_open() and player.input_enabled, "Entering Ghost hides construction and permits ghost movement")
	player.try_revive()
	await settle(tree)
	check.call(ui.is_open(), "Reviving inside the zone automatically restores construction")
	farm.unlock_wave = service.wave + 1
	await settle(tree)
	check.call(not farm.visible and not ui.is_open(), "Future slots hide the platform and menu")
	service.set_wave(farm.unlock_wave)
	await settle(tree)
	check.call(farm.visible and ui.is_open(), "Unlocking the current zone automatically reveals its menu")
	var hq := level.get_node("Map/Objects/Hq") as BuildingSlot
	var old_data := hq.building
	hq.building = old_data.duplicate() as BuildingData
	hq.building.upgrades = load("res://data/buildings/armory_tree.tres") as UpgradeTree
	player.position = hq.position
	await settle(tree)
	check.call(ui.is_open() and ui.selected == hq, "HQ with configured upgrades is eligible for proximity UI")
	hq.building = old_data



static func validation_checks(tree: SceneTree, check: Callable) -> void:
	var slot := BuildingSlot.new()
	slot.slot_id = &"validation_slot"
	slot.building = load("res://data/buildings/armory.tres") as BuildingData
	slot.initial_upgrades = [&"missing"]
	check.call(not slot.validate_configuration().is_empty(), "Empty slot rejects impossible initial upgrades")
	slot.initial_state = BuildingSlot.InitialState.BUILT
	check.call(not slot.validate_configuration().is_empty(), "Unknown initial upgrade IDs are rejected")
	slot.initial_upgrades = [&"armory_training_1", &"armory_training_1"]
	check.call(not slot.validate_configuration().is_empty(), "Duplicate preset upgrades are rejected")
	slot.initial_upgrades = [&"armory_training_1"]
	check.call(slot.validate_configuration().is_empty(), "A valid built preset accepts its configured upgrade IDs")
	slot.initial_paid_coins = -1
	check.call(not slot.validate_configuration().is_empty(), "Negative preset investments are rejected")
	slot.initial_paid_coins = 19
	slot.rotation = PI / 4
	var packed := PackedScene.new()
	check.call(packed.pack(slot) == OK and ResourceSaver.save(packed, "res://.tools/test_fixtures/slot_roundtrip.tscn") == OK, "Construction slot authoring data serializes to a scene")
	var restored := (load("res://.tools/test_fixtures/slot_roundtrip.tscn") as PackedScene).instantiate() as BuildingSlot
	check.call(restored.initial_paid_coins == 19 and restored.initial_upgrades == [&"armory_training_1"] and is_equal_approx(restored.rotation, PI / 4), "Scene round-trip preserves investments, upgrade IDs and rotation")
	restored.free()
	slot.free()
	var bad := (load("res://data/buildings/farm.tres") as BuildingData).duplicate() as BuildingData
	bad.hitbox_size = Vector2(NAN, 30)
	check.call(not bad.validate().is_empty(), "Nonfinite building hitbox geometry is rejected")
	bad.hitbox_size = Vector2.ZERO
	bad.visual_scale = Vector2(-1, 1)
	check.call(not bad.validate().is_empty(), "Invalid building visual transform is rejected")
	await tree.process_frame
