extends RefCounted
## C01/C02 regression tests use real resource serialization and a physics world.


static func run(tree: SceneTree, check: Callable) -> void:
	var level: LevelData = load("res://data/levels/test_level.tres") as LevelData
	check.call(level != null, "LevelData deserializes with typed references")
	if level == null:
		return
	check.call(level.player.resource_path == "res://data/player/default_player.tres" and level.player.starting_ability.resource_path == "res://data/abilities/pistol.tres", "Shared authoring references remain external editable .tres files")
	var errors := DataCatalog.validate([level])
	check.call(errors.is_empty(), "Default authoring graph validates: %s" % "; ".join(errors))
	var first := EntityState.new(level.player)
	var second := EntityState.new(level.player)
	first.health = 5
	first.level = 4
	first.ability_levels[level.player.starting_ability.id] = 3
	first.purchased_upgrades.append(&"test_upgrade")
	check.call(second.health == 100 and second.level == 1, "Shared player template has independent HP and level")
	check.call(second.ability_levels[level.player.starting_ability.id] == 1 and second.purchased_upgrades.is_empty(), "Nested runtime collections are independent")
	check.call(level.player.max_health == 100 and level.player.starting_ability.levels[0].damage == 10, "Runtime changes leave source resources unchanged")
	for path: String in ["res://data/enemies/walker.tres", "res://data/buildings/hq.tres"]:
		var template := load(path) as GameData
		var state_a := EntityState.new(template)
		var state_b := EntityState.new(template)
		state_a.health = 0
		check.call(state_b.health > 0, "Independent instances: %s" % template.id)
	var snapshot := level.duplicate(true) as LevelData
	snapshot.id = &"serialized_copy"
	DirAccess.make_dir_recursive_absolute("res://.tools/test_fixtures")
	var fixture_path := "res://.tools/test_fixtures/level_roundtrip.tres"
	check.call(ResourceSaver.save(snapshot, fixture_path) == OK, "Typed authoring graph saves to .tres")
	var restored := ResourceLoader.load(fixture_path, "", ResourceLoader.CACHE_MODE_IGNORE_DEEP) as LevelData
	check.call(restored != null and restored.player.starting_ability.levels.size() == 5 and restored.bounds == level.bounds, "Round-trip preserves nested types, values and references")
	var duplicate_id := level.player.duplicate(true) as PlayerData
	check.call(not DataCatalog.validate([level.player, duplicate_id]).is_empty(), "Distinct resources cannot share a stable ID")
	check.call(DataCatalog.validate([level.player, level.player]).is_empty(), "Repeated reference to one template is valid")
	duplicate_id.id = &""
	duplicate_id.starting_ability = null
	check.call(duplicate_id.validate().size() >= 2, "Missing ID and required references are reported")
	var invalid_attack := AttackData.new()
	invalid_attack.id = &"invalid_attack"
	invalid_attack.cooldown = 0
	check.call(not invalid_attack.validate().is_empty(), "Nonpositive attack cooldown is rejected")
	invalid_attack.cooldown = NAN
	check.call(not invalid_attack.validate().is_empty(), "NaN values are rejected")
	var invalid_xp := ExperienceData.new()
	invalid_xp.id = &"invalid_xp"
	invalid_xp.thresholds = [1, 0]
	check.call(not invalid_xp.validate().is_empty(), "Nonpositive XP thresholds are rejected")
	var invalid_perk := PerkData.new()
	invalid_perk.id = &"economic_perk"
	invalid_perk.stat = "production_per_night"
	check.call(not invalid_perk.validate().is_empty(), "Perk schema rejects economic stats")
	var invalid_spawn := SpawnEvent.new()
	invalid_spawn.id = &"invalid_spawn"
	invalid_spawn.end_time = -1
	check.call(invalid_spawn.validate().size() >= 2, "Spawn schema reports missing enemy and invalid timing")
	var packed := load("res://scenes/test_level.tscn") as PackedScene
	check.call(packed != null, "Exploration scene loads")
	if packed == null:
		return
	var scene := packed.instantiate() as Node2D
	scene.combat_enabled = false
	scene.progression_ui_enabled = false
	tree.root.add_child(scene)
	await tree.physics_frame
	await tree.process_frame
	var map := scene.get_node("Map") as LevelMap
	var player := map.get_node("Objects/Player") as PlayerController
	var joystick := scene.get_node("HUD/Layout/Joystick") as FloatingJoystick
	check.call(map.validate_layout().is_empty(), "Map has one HQ, one spawn, valid slots and spawn groups")
	check.call(map.data == level, "Map uses the shared LevelData asset rather than an embedded copy")
	check.call((map.get_node("Ground") as TileMapLayer).get_used_cells().size() == 1600, "Map stores its editable TileMapLayer cells")
	check.call(player != null and player.state != null, "Player spawns with independent runtime state")
	if player == null:
		scene.queue_free()
		return
	var original_spawn: Vector2 = player.position
	var original_weapon: Vector2 = player.weapon_direction
	Input.action_press("move_right")
	for frame: int in 8:
		await tree.physics_frame
	Input.action_release("move_right")
	check.call(player.position.x > original_spawn.x, "InputMap drives real player movement")
	check.call(player.weapon_direction == original_weapon, "Moving does not redirect the weapon")
	player.reset_input()
	player.step_movement(Vector2.RIGHT, 1.0)
	var cardinal_speed: float = player.velocity.length()
	player.reset_input()
	player.step_movement(Vector2.ONE, 1.0)
	check.call(is_equal_approx(cardinal_speed, player.velocity.length()), "Diagonal movement has the same maximum speed")
	player.reset_input()
	player.step_movement(Vector2(0.5, 0), 1.0)
	check.call(is_equal_approx(player.velocity.length(), cardinal_speed / 2), "Half analog input produces half speed")
	player.reset_input()
	player.step_movement(Vector2.RIGHT, 0.01)
	check.call(player.velocity.x > 0 and player.velocity.x < cardinal_speed, "Acceleration is applied over time")
	player.step_movement(Vector2.ZERO, 0.1)
	check.call(player.velocity.is_zero_approx(), "Deceleration stops the player")
	var hq := map.get_node("Objects/Hq") as BuildingSlot
	var hq_test := Transform2D(0, hq.position + Vector2(0, hq.building.footprint.y / 2 + 40))
	check.call(player.test_move(hq_test, Vector2(0, -80)), "Built HQ blocks movement")
	var farm := map.get_node("Objects/Farm") as BuildingSlot
	check.call(not player.test_move(Transform2D(0, farm.position + Vector2(0, 70)), Vector2(0, -70)), "Empty building slot remains walkable")
	var rock := map.get_node("Objects/Rock0") as MapObstacle
	check.call(player.test_move(Transform2D(0, rock.position + Vector2(0, rock.size.y / 2 + 40)), Vector2(0, -80)), "Static obstacle blocks movement")
	check.call(player.test_move(Transform2D(0, Vector2(40, 400)), Vector2(-80, 0)), "World boundary blocks movement")
	check.call(FloatingJoystick.sample_direction(Vector2(5, 0), 100, 0.15).is_zero_approx(), "Joystick dead zone filters small motion")
	check.call(FloatingJoystick.sample_direction(Vector2(50, 0), 100, 0.15).is_equal_approx(Vector2(0.5, 0)), "Joystick preserves analog magnitude")
	check.call(FloatingJoystick.sample_direction(Vector2(100, 100), 100, 0.15).length() <= 1.0, "Joystick clamps diagonal drag")
	joystick.begin(0, Vector2(300, 900))
	joystick.update_pointer(Vector2(360, 900))
	var ignored_touch := InputEventScreenTouch.new()
	ignored_touch.index = 1
	ignored_touch.pressed = false
	joystick._unhandled_input(ignored_touch)
	check.call(joystick.active_pointer == 0 and joystick.direction.x > 0, "Second finger does not cancel an active gesture")
	Input.action_press("move_up")
	player._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	check.call(joystick.active_pointer == -1 and player.velocity.is_zero_approx() and not Input.is_action_pressed("move_up"), "Focus loss clears touch, keyboard and velocity")
	var header := scene.get_node("HUD/Layout/Header") as Control
	var header_position: Vector2 = header.global_position
	player.position += Vector2(300, 300)
	await tree.process_frame
	check.call(header.global_position == header_position, "HUD stays fixed while the player and camera move")
	var saved_id: StringName = farm.slot_id
	farm.slot_id = hq.slot_id
	check.call(not map.validate_layout().is_empty(), "Map validation rejects duplicate slot IDs")
	farm.slot_id = saved_id
	var region := map.get_node("North") as SpawnRegion
	var original_group: StringName = region.spawn_group
	region.spawn_group = &"unreferenced"
	check.call(not map.validate_layout().is_empty(), "Map validation detects missing wave spawn groups")
	region.spawn_group = original_group
	var random := RandomNumberGenerator.new()
	random.seed = 42
	var sample: Vector2 = region.sample_position(random)
	check.call(Rect2(region.position - region.size / 2, region.size).has_point(sample), "Area spawn point lies inside its configured region")
	region = map.get_node("East") as SpawnRegion
	check.call(region.sample_position(random) == region.global_position, "Point spawn uses its marker position")
	region = map.get_node("West") as SpawnRegion
	var local_sample: Vector2 = region.to_local(region.sample_position(random)).abs()
	check.call(is_equal_approx(local_sample.x, region.size.x / 2) or is_equal_approx(local_sample.y, region.size.y / 2), "Perimeter spawn lies on an edge")
	for target: Vector2 in [Vector2(40, 40), Vector2(2520, 2520)]:
		player.position = target
		player.camera.reset_smoothing()
		player.camera.force_update_scroll()
		await tree.process_frame
		var half_view: Vector2 = tree.root.get_visible_rect().size / player.camera.zoom / 2
		var center: Vector2 = player.camera.get_screen_center_position()
		check.call(center.x - half_view.x >= -1 and center.y - half_view.y >= -1 and center.x + half_view.x <= 2561 and center.y + half_view.y <= 2561, "Camera view stays inside world bounds at %s" % target)
	player.reset_input()
	scene.queue_free()
	await tree.process_frame
