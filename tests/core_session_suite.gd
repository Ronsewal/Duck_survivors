extends RefCounted
## Exercise the authored session through the real scheduler, payment and UI.


static func settle(tree: SceneTree) -> void:
	await tree.process_frame
	await tree.physics_frame
	await tree.process_frame


static func run(tree: SceneTree, check: Callable) -> void:
	var scene := load("res://scenes/core_level.tscn") as PackedScene
	var level := scene.instantiate()
	level.progression_ui_enabled = false
	tree.root.add_child(level)
	level.pause_controller.pause_on_focus_loss = false
	level.pause_controller.reset()
	level.player.set_physics_process(false)
	level.session.set_physics_process(false)
	level.scheduler.set_physics_process(false)
	await settle(tree)
	check.call(level.map.validate_layout().is_empty() and level.session.sequence.waves.size() == 10, "Core map validates with ten authored waves")
	check.call(level.session.phase == SessionController.Phase.DAY and level.start_button.visible and not level.weapon.enabled, "Core enters preparation with a visible start action and dormant weapons")
	var coins: Button = level.coins_button
	var hq_slot: BuildingSlot = level.get_node("Map/Objects/Hq")
	check.call(coins.disabled and not level.forecast_status.visible and level.start_button.icon == null and level.start_button.tr(level.start_button.text) == "В бой!", "Preparation shows the balance and battle action without an income forecast")
	var summary := preload("res://scripts/runtime/wave_preview.gd").summarize(level.session.sequence.waves[0])
	check.call(level.preview_status.get_child_count() == summary.rows.size() + 1, "Preparation shows one icon per enemy type")
	for index: int in summary.rows.size():
		var row: Dictionary = summary.rows[index]
		var entry: Control = level.preview_status.get_child(index + 1)
		var count: Vector2i = row.count
		var expected := "×%d" % count.x if count.x == count.y else "×%d–%d" % [count.x, count.y]
		check.call(row.enemy.preview_icon != null and entry.get_node("Icon").texture == row.enemy.preview_icon and entry.get_node("Count").text == expected, "Wave preview pairs the configured icon with its scheduled count")
	hq_slot.health.receive(DamageEvent.new(10.0, HealthComponent.Team.ENEMY))
	check.call(level.integrity.value == hq_slot.health.state.health and level.integrity.modulate.g < 0.5, "U01 HQ bar reflects the actual hit and flashes immediately")
	hq_slot.health.restore_full()
	check.call(level.integrity.value == level.integrity.max_value, "U01 HQ bar reflects repair")
	level._request_pause()
	check.call(level.start_button.disabled and not level.session.start_wave(), "U01 battle cannot start under a modal")
	level.pause_controller.resume_manual()
	check.call(not level.start_button.disabled, "U01 battle action becomes available after resuming preparation")
	var inset: Rect2 = tree.root.get_visible_rect().grow_individual(-16, -90, -24, -64)
	level._layout_hud(inset, Vector2(144, 144))
	await settle(tree)
	var pause_button: Button = level.get_node("HUD/Layout/Header/Row/Pause")
	for button: Button in [pause_button, coins, level.start_button, level.get_node("HUD/Layout/Slots").buttons[0]]:
		check.call(inset.encloses(button.get_global_rect()) and button.size.x >= 144 and button.size.y >= 144, "U01 respects simulated cutouts and density for " + button.name)
	level._apply_safe_area()
	var initial: int = level.construction.wallet.balance
	level.session._physics_process(99999)
	check.call(level.construction.wallet.balance == initial, "Authored day never generates coins")
	for name: String in ["Farm", "Turret", "Barricade", "Armory"]:
		var slot := level.get_node("Map/Objects/" + name) as BuildingSlot
		level.player.global_position = slot.global_position
		check.call(level.construction.build(slot, slot.transaction_revision).is_empty(), "Initial capital permits purchase: " + name)
	check.call(level.loadout.find(&"blade_orbit") != null and level.loadout.find(&"fireball") != null, "Core offers both additional attack mechanics through Level Up")
	var planned := 0
	for wave: WaveData in level.session.sequence.waves:
		check.call(wave.spawn_duration == 60 and not wave.events.is_empty(), "Authored wave has a full 60-second spawn schedule: %s" % wave.id)
		for event: SpawnEvent in wave.events:
			planned += event.planned_count()
	var spawned := 0
	for number: int in range(1, 11):
		level.start_button.pressed.emit()
		check.call(level.session.phase == SessionController.Phase.NIGHT and level.session.wave == number and not level.start_button.visible, "Start button begins authored wave %d" % number)
		if level.session.phase != SessionController.Phase.NIGHT:
			break
		check.call(not level.session.start_wave(), "Repeated start cannot advance wave %d" % number)
		check.call(not level.threats._sources.is_empty(), "Wave %d warns at the authored spawn edges" % number)
		level.session.elapsed = 60
		level.scheduler._physics_process(60)
		if number == 10:
			check.call(level.warning_status.text == level.tr("SESSION_BOSS_WARNING"), "Actual boss arrival displays the boss warning")
		for batch: int in 30:
			for enemy: EnemyController in level.get_node("Map/Objects").find_children("*", "EnemyController", true, false):
				enemy.simulation_enabled = false
				enemy.health.receive(DamageEvent.new(1000000, HealthComponent.Team.ALLY))
			await settle(tree)
			level.scheduler._physics_process(0)
			if level.scheduler.queue.is_empty():
				# The final dispatched batch must also die before completion.
				for enemy: EnemyController in level.get_node("Map/Objects").find_children("*", "EnemyController", true, false):
					enemy.health.receive(DamageEvent.new(1000000, HealthComponent.Team.ALLY))
				await settle(tree)
				break
		spawned += level.scheduler.records.size()
		level.session._physics_process(0)
		await settle(tree)
		check.call(level.construction.economy.settlements().size() == number, "Authored wave settles exactly once: %d" % number)
	check.call(spawned == planned and level.session.phase == SessionController.Phase.VICTORY and level.result_panel.visible, "All authored enemies including boss finish before visible victory")
	check.call(level.result_panel.get_node("%Waves").text == "10 / 10" and level.result_panel.get_node("%Kills").text == str(planned) and not level.result_panel.get_node("%Next").visible, "The final authored result displays ten clears, actual kills and no next map")
	check.call(not level.player.input_enabled and not level.start_button.visible, "Victory disables movement and further starts")
	level.queue_free()
	await settle(tree)
	level = scene.instantiate()
	tree.root.add_child(level)
	level.pause_controller.pause_on_focus_loss = false
	level.pause_controller.reset()
	await settle(tree)
	check.call(level.session.wave == 1 and level.construction.wallet.balance == initial and level.experience.level == 1 and level.loadout.levels.size() == 1, "New core session resets wave, wallet, XP and ability loadout")
	var hq := level.get_node("Map/Objects/Hq") as BuildingSlot
	level._debug_ghost()
	hq.health.receive(DamageEvent.new(1000000, HealthComponent.Team.ENEMY))
	await settle(tree)
	check.call(level.session.phase == SessionController.Phase.DEFEAT and level.result_panel.visible and not level.start_button.visible, "Core shows defeat immediately when HQ falls during Ghost")
	level.queue_free()
	await settle(tree)
	await _run_custom_map(tree, check)


static func _run_custom_map(tree: SceneTree, check: Callable) -> void:
	var play_tool := preload("res://addons/designer_toolkit/level_play.gd")
	var source_scene: PackedScene = preload("res://scenes/maps/core_map.tscn")
	var source_map := source_scene.instantiate() as LevelMap
	var original_data := source_map.data
	var authored := original_data.duplicate() as LevelData
	authored.id = &"play_level_fixture"
	authored.display_name = "Play Level Fixture"
	authored.bounds = Rect2(-128, -128, 2816, 2816)
	authored.camera_bounds = Rect2(64, 96, 2240, 2320)
	authored.camera_zoom = 1.8
	authored.starting_coins = 123
	authored.starting_ability = preload("res://data/abilities/blade_orbit.tres")
	authored.music = AudioStreamGenerator.new()
	source_map.data = authored
	source_map.name = "RenamedMap"
	var test_map := PackedScene.new()
	var fixture := "res://.godot/e02_test_%s" % Time.get_ticks_usec()
	var map_path := fixture + "_map.tscn"
	var session_path := fixture + "_session.tscn"
	var saved := test_map.pack(source_map) == OK and ResourceSaver.save(test_map, map_path) == OK
	source_map.free()
	check.call(saved and play_tool.save_play_scene(map_path, session_path) == OK, "Play Level packs the chosen map into the core session")
	if ResourceLoader.exists(session_path):
		var loaded := tree.change_scene_to_file(session_path)
		check.call(loaded == OK, "Play Level scene loads through SceneTree")
		if loaded == OK:
			await tree.scene_changed
			var level = tree.current_scene
			check.call(level.session != null and level.map.data.id == authored.id, "Play Level starts the chosen map as a full session")
			if level.session != null:
				level.pause_controller.pause_on_focus_loss = false
				level.pause_controller.reset()
				check.call(level.construction.wallet.balance == 123 and level.construction.wallet.balance != original_data.economy.starting_coins, "Play Level uses the level's starting coin override")
				check.call(level.weapon == level.weapons[&"blade_orbit"] and level.loadout.starting_id == &"blade_orbit" and original_data.player.starting_ability.id != &"blade_orbit", "Play Level equips the selected library ability once without changing PlayerData")
				var camera: Camera2D = level.player.camera
				check.call(camera.zoom.is_equal_approx(Vector2(1.8, 1.8)) and camera.limit_left == 64 and camera.limit_bottom == 2416, "Play Level uses independent camera bounds and zoom")
				var top_wall := level.map.get_node("WorldBoundary").get_child(0) as CollisionShape2D
				check.call(top_wall.position.y + top_wall.shape.size.y / 2.0 == authored.bounds.position.y and not level.map.has_node("Boundary0"), "Play Level places wall collision at resized world bounds")
				check.call(level.get_node("%Title").text == authored.display_name and level.get_node("LevelMusic").playing, "Play Level presents the chosen title and music")
				level.construction.wallet.exchange(1)
				level._restart()
				await tree.scene_changed
				level = tree.current_scene
				check.call(level.session != null and level.map.data.id == authored.id and level.construction.wallet.balance == 123, "Restart keeps the chosen map and rebuilds its session")
			tree.unload_current_scene()
			await tree.process_frame
		DirAccess.remove_absolute(session_path)
	if saved:
		DirAccess.remove_absolute(map_path)
