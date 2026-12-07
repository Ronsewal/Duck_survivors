extends RefCounted

const Profile = preload("res://scripts/progression/campaign_profile.gd")
const SpawnSuite = preload("res://tests/spawn_suite.gd")


static func run(tree: SceneTree, check: Callable) -> void:
	var profile_path := "res://.godot/test_campaign_navigation_%s.json" % Profile.new_battle_id()
	Profile.load_profile(profile_path)
	await _check_campaign(tree, check)
	var legacy_path := profile_path + ".legacy"
	await _check_legacy_construction_tutorial(tree, legacy_path, check)
	tree.unload_current_scene()
	await tree.process_frame
	Profile.load_profile()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(profile_path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(legacy_path))


static func _check_legacy_construction_tutorial(tree: SceneTree, path: String, check: Callable) -> void:
	Profile.load_profile(path)
	Profile.finish_battle("first_line", "legacy_win", 5, true)
	Profile.buy_weapon("starter_uzi")
	Profile.equip_weapon("starter_uzi")
	var saved: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	saved.construction_tutorial_completed = true
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(saved))
	file.close()
	Profile.load_profile(path)
	check.call(not Profile.construction_tutorial_completed() and Profile.map_progress("first_line").best_wave == 5,
		"An older construction tutorial and a previously cleared first map do not skip the current tutorial")
	var campaign: Array[CampaignMap] = [preload("res://data/campaign/first_line.tres")]
	CampaignMap.launch(tree, campaign, 0)
	await tree.scene_changed
	var level := tree.current_scene
	level.pause_controller.reset()
	await _check_construction_tutorial(tree, level, check)
	level.start_button.pressed.emit()
	Profile.load_profile(path)
	check.call(Profile.construction_tutorial_completed() and Profile.balance() == 40 and Profile.equipped_weapon_id() == "starter_uzi"
		and Profile.is_map_unlocked("two_approaches") and Profile.map_progress("first_line").wins == 1,
		"The current tutorial completion survives reload and preserves the existing balance, loadout and campaign progress")


static func _check_campaign(tree: SceneTree, check: Callable) -> void:
	var menu := preload("res://scenes/main.tscn").instantiate()
	check.call(menu.campaign.size() == 5 and menu.campaign[0].title_key == "CAMPAIGN_FIRST_LINE", "The campaign starts with First Line and offers five maps")
	var campaign: Array[CampaignMap] = menu.campaign
	for entry: CampaignMap in campaign:
		var map := entry.scene.instantiate() as LevelMap
		check.call(map.data.player_bounds.has_area() and map.data.player_bounds != map.data.bounds and map.validate_layout().is_empty(), "%s has a valid perimeter around its base" % entry.id)
		check.call(map.data.building_interaction_distance == 24.0 and map.data.building_interaction_close_margin == 6.0, "%s uses the smaller construction zone" % entry.id)
		var hq := map.get_node("Objects/Headquarters") as BuildingSlot
		check.call(hq.initial_state == BuildingSlot.InitialState.EMPTY and hq.building.construction_cost == 0, "%s starts with a free HQ site" % entry.id)
		map.free()
	tree.root.add_child(menu)
	tree.current_scene = menu
	TranslationServer.set_locale("ru")
	if not menu.get_node("%Prepare").is_visible_in_tree():
		menu.get_node("Margin/Content/Play").pressed.emit()
	check.call(_shows_map(menu, campaign[0]) and menu.get_node("%Prepare").is_visible_in_tree() and tree.current_scene == menu, "The new profile opens the route at First Line without starting a battle")
	menu.get_node("%Following").pressed.emit()
	check.call(_shows_map(menu, campaign[1]) and menu.get_node("%Prepare").disabled, "The next map can be previewed before its battle is unlocked")
	CampaignMap.launch(tree, campaign, 1)
	await tree.process_frame
	check.call(tree.current_scene == menu, "A direct launch also rejects the locked map")
	menu.get_node("%Previous").pressed.emit()
	menu.get_node("%MenuButton").pressed.emit()
	var play: Button = menu.get_node("Margin/Content/Play")
	check.call(play.is_visible_in_tree(), "The route menu action opens the main menu")
	play.pressed.emit()
	menu.get_node("%RouteShop").pressed.emit()
	var arsenal = menu.get_node("%Arsenal")
	check.call(arsenal.is_visible_in_tree() and not arsenal.start.visible and arsenal.buy_targets.is_empty() and arsenal.equip_targets.is_empty(), "A new profile can browse the supply shop with no eligible purchases")
	tree.root.go_back_requested.emit()
	check.call(menu.get_node("%Prepare").is_visible_in_tree() and _shows_map(menu, campaign[0]), "System Back from the shop returns to the route")
	menu.get_node("%Prepare").pressed.emit()
	check.call(arsenal.start.is_visible_in_tree() and arsenal.cards.get_child_count() == 1 and tree.current_scene == menu, "Preparing offers only the owned pistol and waits for the Start action")
	arsenal.start.pressed.emit()
	await tree.scene_changed
	var level = tree.current_scene
	level.pause_controller.reset()
	check.call(level.map.data.id == &"first_line" and level.session.phase == SessionController.Phase.DAY and level.has_node("HUD/Layout/TutorialHints"), "First Line opens in preparation with its tutorial")
	check.call(level.weapon.ability.id == &"starter_pistol", "The starting slot uses the new profile's pistol")
	await _check_construction_tutorial(tree, level, check)
	var north := level.map.get_node("North") as SpawnRegion
	var player: PlayerController = level.player
	await tree.physics_frame
	var edge := Vector2(north.global_position.x, player.world_bounds.position.y)
	var start := edge + Vector2.DOWN * (player.data.collision_radius + 8.0)
	var outward := Vector2.UP * 20.0
	var transform := Transform2D(0, start)
	check.call(player.test_move(transform, outward), "The player collides with the perimeter on the northern road during preparation")
	var enemy_mask := PhysicsRayQueryParameters2D.create(start, start + Vector2.UP * 60.0, 7, [player.get_rid()])
	check.call(player.get_world_2d().direct_space_state.intersect_ray(enemy_mask).is_empty(), "The player perimeter leaves the enemy approach open")
	var reward: Pickup = level.loot.spawn(Pickup.Kind.HEALTH, 1.0, edge + Vector2.UP * 50.0)
	check.call(player.world_bounds.has_point(reward.global_position) and reward.global_position.y >= edge.y + player.data.collision_radius, "Drops from beyond the perimeter land within pickup reach")
	reward.free()
	player.global_position = north.global_position + Vector2(0, 200)
	player.camera.reset_smoothing()
	player.camera.force_update_scroll()
	var view := tree.root.get_canvas_transform().affine_inverse() * tree.root.get_visible_rect()
	check.call(view.encloses(Rect2(north.global_position - north.size / 2, north.size)), "First Line regression covers the entire north spawn region with the camera")
	level.start_button.pressed.emit()
	check.call(level.session.phase == SessionController.Phase.NIGHT and not level.get_node("HUD/Layout/TutorialHints").visible, "Battle starts the first wave with its only spawn region in view and clears the tutorial")
	check.call(Profile.construction_tutorial_completed(), "Starting the first wave records completion of the construction tutorial")
	level.session._physics_process(5.0)
	level.scheduler._physics_process(5.0)
	check.call(level.scheduler.records.size() == 1 and level.scheduler.queue.is_empty() and view.has_point(level.scheduler.records[0].position), "First Line spawns its first enemy in view at the scheduled time")
	level.session.defeat()
	var report: ColorRect = level.result_panel
	check.call(report.visible and report.get_node("%Waves").text == "0 / 5" and report.get_node("%Income").text == "0" and not report.get_node("%Next").visible, "Defeat before clearing a wave reports zero clears and earnings and hides Next")
	check.call(Profile.balance() == 0 and not Profile.is_map_unlocked("two_approaches"), "The early defeat awards no supply tokens and leaves the second map locked")
	check.call(report.get_node("%Sources").text == "Урона по врагам не было", "Empty damage report is localized in Russian")
	TranslationServer.set_locale("en")
	check.call(report.get_node("%Sources").text == "No damage dealt", "Open result updates its dynamic report in English")
	TranslationServer.set_locale("ru")
	report.get_node("%Restart").pressed.emit()
	await tree.scene_changed
	level = tree.current_scene
	level.pause_controller.reset()
	check.call(level.map.data.id == &"first_line" and not level.result_panel.visible and level.session_report.summary().waves_completed == 0, "Repeat opens the same map with a fresh report")
	check.call(level.weapon.ability.id == &"starter_pistol", "Repeat preserves the weapon choice")
	await _check_headquarters_construction(tree, level, check)
	check.call(level.construction.tutorial_target() == null and not level.start_button.disabled, "Repeat allows the player to choose what to build after HQ")
	await _finish_waves(tree, level, check)
	report = level.result_panel
	check.call(report.visible and report.get_node("%Waves").text == "5 / 5" and not report.get_node("%Next").visible, "Victory reports all five waves and offers campaign navigation")
	check.call(Profile.balance() == 100 and Profile.is_map_unlocked("two_approaches") and "100" in report.get_node("%SupplyTokens").text, "Clearing First Line awards both milestones and its first victory and unlocks the second map")
	report.get_node("%Menu").pressed.emit()
	await tree.scene_changed
	menu = tree.current_scene
	var route_shop: Button = menu.get_node("%RouteShop")
	check.call(_shows_map(menu, campaign[1]) and Profile.tutorial_step() == "open_shop" and route_shop in menu.get_node("Spotlight").targets, "The first victory returns to the unlocked second map and highlights the supply shop")
	route_shop.pressed.emit()
	arsenal = menu.get_node("%Arsenal")
	var buy_names: Array[StringName] = []
	for target: Button in arsenal.buy_targets:
		buy_names.append(target.name)
	check.call(buy_names == [&"starter_bat", &"starter_uzi"] and Profile.tutorial_step() == "buy" and menu.get_node("Spotlight").targets.size() == 2, "Both affordable starter weapons are highlighted when the supply shop opens")
	for target: Button in arsenal.buy_targets:
		if target.name == &"starter_uzi":
			target.pressed.emit()
			break
	check.call(Profile.balance() == 40 and Profile.owns_weapon("starter_uzi") and not Profile.owns_weapon("starter_bat") and Profile.equipped_weapon_id() == Profile.PISTOL and Profile.tutorial_step() == "equip", "Buying the Uzi spends 60 tokens and proceeds to equipping it")
	check.call(arsenal.buy_targets.is_empty() and arsenal.equip_targets.size() == 1 and arsenal.equip_targets[0] in menu.get_node("Spotlight").targets, "The purchase leaves the bat unaffordable and highlights the Uzi's Equip action")
	arsenal.equip_targets[0].pressed.emit()
	check.call(Profile.equipped_weapon_id() == "starter_uzi" and Profile.tutorial_step() == "done" and menu.get_node("Spotlight").targets.is_empty(), "Equipping the purchased weapon completes the shop tutorial")
	arsenal.back.pressed.emit()
	menu.get_node("%Prepare").pressed.emit()
	check.call(arsenal.cards.get_child_count() == 2 and arsenal.start.is_visible_in_tree(), "The second map's loadout offers the two owned weapons")
	arsenal.start.pressed.emit()
	await tree.scene_changed
	level = tree.current_scene
	check.call(level.map.data.id == &"two_approaches" and level.campaign_index == 1 and level.session.phase == SessionController.Phase.DAY and not level.has_node("HUD/Layout/TutorialHints"), "Starting the unlocked second map opens preparation without first-map hints")
	check.call(level.weapon.ability.id == &"starter_uzi", "The second map equips the purchased Uzi")
	await _check_headquarters_construction(tree, level, check)
	await _check_hq_gates(tree, level, check)
	level.session.defeat()
	level.result_panel.get_node("%Restart").pressed.emit()
	await tree.scene_changed
	level = tree.current_scene
	check.call(level.map.data.id == &"two_approaches" and level.campaign_index == 1 and level.weapon.ability.id == &"starter_uzi", "Repeating the second map preserves the selection and equipped weapon")
	level.session.defeat()
	level.result_panel.get_node("%Shop").pressed.emit()
	await tree.scene_changed
	menu = tree.current_scene
	check.call(menu.get_node("%Arsenal").is_visible_in_tree() and not tree.paused, "The result opens the supply shop directly and unpauses the tree")
	tree.root.go_back_requested.emit()
	check.call(menu.get_node("%Prepare").is_visible_in_tree() and _shows_map(menu, campaign[1]), "Back from the result's shop restores the battled map in the route")
	menu.get_node("%Previous").pressed.emit()
	menu.get_node("%Prepare").pressed.emit()
	menu.get_node("%Arsenal").start.pressed.emit()
	await tree.scene_changed
	level = tree.current_scene
	level.pause_controller.reset()
	await _check_headquarters_construction(tree, level, check)
	await _finish_waves(tree, level, check)
	check.call(Profile.balance() == 50 and Profile.map_progress("first_line").wins == 2 and "10" in level.result_panel.get_node("%SupplyTokens").text, "Replaying and winning First Line grants only the 10-token repeat reward")
	tree.root.go_back_requested.emit()
	await tree.scene_changed
	check.call(_shows_map(tree.current_scene, campaign[0]) and not tree.paused, "System Back on a result returns to its map in the route")
	# Unlock the last map for the independent barricade regression.
	for index in range(1, 4):
		Profile.finish_battle(campaign[index].id, Profile.new_battle_id(), campaign[index].wave_count, true)
	for index in range(2, campaign.size()):
		CampaignMap.launch(tree, campaign, index)
		await tree.scene_changed
		tree.current_scene.pause_controller.reset()
		await _check_headquarters_construction(tree, tree.current_scene, check)
	await _check_barricade_approach(tree, tree.current_scene, check)


static func _shows_map(menu: Node, map: CampaignMap) -> bool:
	var title: Label = menu.get_node("%MapTitle")
	return title.text == map.title_key or title.text == menu.tr(map.title_key)


static func _finish_waves(tree: SceneTree, level: Node, check: Callable) -> void:
	var session: SessionController = level.session
	session.set_physics_process(false)
	level.scheduler.set_physics_process(false)
	check.call(session.start_wave(), "Preparation starts the first authored wave")
	check.call(level.session_status.text == level.tr("HUD_WAVE") % [1, session.last_wave, level.tr("SESSION_NIGHT")], "Night HUD shows the wave and phase without a countdown")
	SpawnSuite.tick(level, 5.0)
	SpawnSuite.kill_all(level)
	SpawnSuite.tick(level, 0.0)
	await tree.process_frame
	check.call(session.phase == SessionController.Phase.NIGHT and level.scheduler.records.size() == 1, "Clearing the first group leaves the wave active while more enemies are scheduled")
	for _step: int in range(7):
		SpawnSuite.tick(level, 5.0)
		SpawnSuite.kill_all(level)
	SpawnSuite.tick(level, 0.0)
	await tree.process_frame
	check.call(
		session.phase == SessionController.Phase.DAY and session.elapsed == 40.0
			and level.scheduler.records.size() == 16 and level.session_report.summary().waves_completed == 1,
		"Clearing all 16 enemies in the first wave starts preparation at 40 seconds"
	)
	# Exercise campaign rewards and navigation with the remaining spawn schedules resolved.
	session.scheduler_status = func() -> Dictionary: return {"events_complete": true, "queue_empty": true}
	for wave: int in range(2, session.last_wave + 1):
		check.call(session.wave == wave and session.start_wave(), "Preparation starts wave %d" % wave)
		session._physics_process(0.25)
		await tree.process_frame
		check.call(level.session_report.summary().waves_completed == wave, "The session clears wave %d" % wave)


static func _check_headquarters_construction(tree: SceneTree, level: Node, check: Callable) -> void:
	var service: ConstructionService = level.construction
	var hq := level.map.get_node("Objects/Headquarters") as BuildingSlot
	var farm := level.map.get_node("Objects/Farm") as BuildingSlot
	var balance := service.wallet.balance
	check.call(hq.visible and service.tutorial_target() == hq and level.start_button.disabled and not level.session.start_wave(), "HQ is the first construction target and blocks the first wave")
	check.call(not level.integrity.visible and level.health_status.text == level.tr("BUILD_HQ_FIRST"), "The HUD directs the player to build HQ")
	for slot: BuildingSlot in service.slots:
		if slot != hq:
			check.call(not slot.visible, "The %s site stays hidden before HQ" % slot.slot_id)
	service.player.global_position = farm.global_position
	check.call(service.build(farm, farm.transaction_revision) == &"BUILD_HQ_FIRST", "Construction rejects building a farm before HQ")
	service.player.global_position = hq.global_position + Vector2.DOWN * 76
	await tree.process_frame
	await tree.process_frame
	check.call(level.construction_ui.selected == hq and level.construction_ui.action.text == level.tr("BUILD_HQ_BUY") and not level.construction_ui.action.disabled,
		"The construction panel offers HQ construction (%s, %s)" % [level.construction_ui.action.text, service.build_error(hq)])
	level.construction_ui.action.pressed.emit()
	check.call(hq.is_built() and farm.visible and service.wallet.balance == balance and level.integrity.visible, "Building HQ is free and immediately reveals the basic sites and HQ health")
	for slot: BuildingSlot in service.slots:
		if not slot.required_hq_upgrade.is_empty():
			check.call(not slot.visible, "The %s site still requires an HQ upgrade" % slot.slot_id)


static func _check_construction_tutorial(tree: SceneTree, level: Node, check: Callable) -> void:
	var previous_size := tree.root.size
	tree.root.size = Vector2i(540, 960)
	level.pause_controller.pause_on_focus_loss = false
	var service: ConstructionService = level.construction
	var player: PlayerController = level.player
	var hints := level.get_node("HUD/Layout/TutorialHints")
	var marker := hints.get_node("BuildMarker")
	var hq := level.map.get_node("Objects/Headquarters") as BuildingSlot
	var farm := level.map.get_node("Objects/Farm") as BuildingSlot
	var turret := level.map.get_node("Objects/NorthTurret") as BuildingSlot
	await tree.process_frame
	await tree.physics_frame
	check.call(service.build_tutorial_active() and service.tutorial_target() == hq and not level.start_button.visible and marker.is_visible_in_tree() and marker._show_direction,
		"The first map points the player to HQ from the spawn before showing Battle")
	await _check_headquarters_construction(tree, level, check)
	check.call(service.tutorial_target() == farm and not level.construction_ui.is_open() and not level.start_button.visible and not level.session.start_wave(),
		"HQ closes its panel and opens the farm step while Battle stays hidden")
	check.call(service.purchase_upgrade(hq, &"hq_walls_1", hq.transaction_revision) == &"TUTORIAL_BUILD_LOCKED", "The tutorial blocks HQ upgrades during the farm step")
	player.global_position = turret.global_position
	player.camera.reset_smoothing()
	player.camera.force_update_scroll()
	await tree.process_frame
	await tree.process_frame
	await tree.process_frame
	check.call(marker.is_visible_in_tree() and marker.offscreen and marker.get_child_count() == 0, "The offscreen farm gets an icon and arrow without a text control")
	check.call(not level.construction_ui.is_open(), "Walking onto the turret site during the farm step opens no panel")
	check.call(service.build(turret, turret.transaction_revision) == &"TUTORIAL_BUILD_LOCKED", "The construction service rejects buying the turret first")
	level._request_pause()
	check.call(not marker.is_visible_in_tree(), "The construction marker hides during pause")
	level.pause_controller.resume_manual()
	player.global_position = farm.global_position
	player.camera.reset_smoothing()
	player.camera.force_update_scroll()
	await tree.process_frame
	await tree.process_frame
	await tree.process_frame
	await tree.create_timer(0.45).timeout
	check.call(marker.is_visible_in_tree() and not marker.offscreen and not marker._show_direction and hints._action_highlight.has_area() and not level.construction_ui.more.visible,
		"In range of the farm, the site and Build button are highlighted and the panel offers only Build")
	player.global_position = farm.global_position + Vector2.DOWN * 110
	await tree.process_frame
	await tree.process_frame
	check.call(not level.construction_ui.is_open() and marker._show_direction and not hints._action_highlight.has_area(), "Leaving the farm restores the arrow and closes the panel")
	player.global_position = farm.global_position
	await tree.process_frame
	await tree.process_frame
	level.construction_ui.action.pressed.emit()
	check.call(farm.is_built() and service.tutorial_target() == turret and not level.construction_ui.is_open() and not level.start_button.visible, "Buying the farm closes its panel and changes the target to the turret")
	check.call(service.sell(farm, farm.transaction_revision) == &"TUTORIAL_BUILD_LOCKED", "The finished farm cannot be sold during the turret step")
	player.global_position = turret.global_position
	await tree.create_timer(0.45).timeout
	check.call(level.construction_ui.selected == turret and hints._action_highlight.has_area(), "Approaching the turret highlights its Build button")
	level.construction_ui.action.pressed.emit()
	check.call(turret.is_built() and service.wallet.balance == 20 and level.start_button.visible and not level.start_button.disabled and not level.construction_ui.is_open(),
		"Building the turret closes the panel and reveals the enabled Battle button")
	await tree.process_frame
	await tree.process_frame
	check.call(hints.get_node("Hint").text == "TUTORIAL_BATTLE" and hints._action_highlight.has_area() and not marker.visible and not Profile.construction_tutorial_completed(),
		"The final step highlights Battle and leaves tutorial completion pending until the wave starts")
	player.global_position = farm.global_position
	check.call(service.sell(farm, farm.transaction_revision) == &"TUTORIAL_BATTLE" and farm.is_built(), "The Battle step keeps construction locked until the player starts the wave")
	tree.root.size = previous_size


static func _check_hq_gates(tree: SceneTree, level: Node, check: Callable) -> void:
	var service: ConstructionService = level.construction
	var hq := level.get_node("Map/Objects/Headquarters") as BuildingSlot
	var west := level.get_node("Map/Objects/WestTurret") as BuildingSlot
	var armory := level.get_node("Map/Objects/Armory") as BuildingSlot
	service.player.global_position = west.global_position + Vector2.DOWN * 58
	service.set_wave(9)
	check.call(not west.visible and not armory.visible and service.build_error(west) == &"BUILD_UNLOCK_HQ", "Advancing waves does not reveal HQ-gated construction")
	service.player.global_position = hq.global_position + Vector2.DOWN * 86
	check.call(service.purchase_upgrade(hq, &"hq_walls_1", hq.transaction_revision).is_empty() and west.visible and not armory.visible, "HQ level two reveals its sites immediately")
	check.call(service.purchase_upgrade(hq, &"hq_walls_2", hq.transaction_revision).is_empty() and armory.visible, "HQ level three reveals its own sites immediately")
	service.player.global_position = armory.global_position + Vector2.DOWN * 58
	await tree.physics_frame
	check.call(service.build(armory, armory.transaction_revision).is_empty(), "A newly unlocked site can be built in preparation")
	service.player.global_position = hq.global_position + Vector2.DOWN * 86
	check.call(service.reset_upgrade(hq, &"hq_walls_1", hq.transaction_revision) == &"UPGRADE_HQ_SLOTS_OCCUPIED", "An occupied site blocks a reset that would remove its prerequisite")
	armory.health.receive(DamageEvent.new(10000, HealthComponent.Team.ENEMY))
	check.call(armory.runtime_destroyed and service.reset_error(hq, &"hq_walls_1") == &"UPGRADE_HQ_SLOTS_OCCUPIED", "A destroyed but owned site still blocks the cascade")
	service.player.global_position = armory.global_position + Vector2.DOWN * 58
	check.call(service.sell(armory, armory.transaction_revision).is_empty(), "Selling a destroyed building clears its ownership")
	service.player.global_position = hq.global_position + Vector2.DOWN * 86
	check.call(service.reset_upgrade(hq, &"hq_walls_1", hq.transaction_revision).is_empty() and not west.visible and not armory.visible and service.wallet.balance == 250, "A cascade with empty sites hides both tiers and refunds their historical costs")


static func _check_barricade_approach(tree: SceneTree, level: Node, check: Callable) -> void:
	level.pause_controller.reset()
	var service: ConstructionService = level.construction
	var hq := level.get_node("Map/Objects/Headquarters") as BuildingSlot
	var barricade := level.get_node("Map/Objects/NorthBarricade") as BuildingSlot
	service.player.global_position = hq.global_position
	var upgrade := service.purchase_upgrade(hq, &"hq_walls_1", hq.transaction_revision)
	service.player.global_position = barricade.global_position
	var build := service.build(barricade, barricade.transaction_revision)
	check.call(upgrade.is_empty() and build.is_empty(), "Last Bastion allows a northern barricade as part of first-wave preparation")
	service.player.global_position = level.map.get_node("PlayerSpawn").global_position
	await tree.physics_frame
	var health := barricade.health.state.health
	var start := barricade.global_position + Vector2(-101, 100)
	level.spawn_enemy(preload("res://data/enemies/walker.tres"), start)
	for frame: int in 180:
		await tree.physics_frame
		if barricade.health.state.health < health:
			break
	check.call(barricade.health.state.health < health, "A walker approaching the northern barricade from the west reaches striking distance")
