extends SceneTree
## One-time authoring utility. Generated .tres/.tscn files are editable source assets.
## Refuses to overwrite content unless explicitly passed --replace-generated.

var failed: bool = false


func _initialize() -> void:
	_create.call_deferred()


func save_resource(resource: Resource, path: String) -> void:
	if FileAccess.file_exists(path) and "--replace-generated" not in OS.get_cmdline_user_args():
		push_error("Refusing to overwrite existing source: %s" % path)
		failed = true
		return
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	if ResourceSaver.save(resource, path, ResourceSaver.FLAG_CHANGE_PATH) != OK:
		failed = true
	else:
		# Unsaved objects need a registered path before subsequent resources refer to them.
		resource.take_over_path(path)


func _create() -> void:
	if FileAccess.file_exists("res://data/levels/test_level.tres") and "--replace-generated" not in OS.get_cmdline_user_args():
		print("Test content already exists. Edit the existing resources in Godot.")
		quit(1)
		return
	var experience := ExperienceData.new()
	experience.id = &"xp_default"
	experience.display_name = "Default XP"
	save_resource(experience, "res://data/player/default_experience.tres")
	var pistol := AbilityData.new()
	pistol.id = &"pistol"
	pistol.display_name = "Pistol"
	for index: int in 5:
		var values := AbilityLevelData.new()
		values.damage = [10.0, 15.0, 15.0, 20.0, 20.0][index]
		values.cooldown = 1.0 if index < 3 else 0.9
		values.amount = 1 if index < 2 else 2
		values.pierce = 1 if index == 4 else 0
		pistol.levels.append(values)
	save_resource(pistol, "res://data/abilities/pistol.tres")
	var player := PlayerData.new()
	player.id = &"duck_default"
	player.display_name = "Battle Duck"
	player.experience = experience
	player.starting_ability = pistol
	player.texture = load("res://assets/characters/duck/placeholder_duck.svg") as Texture2D
	player.visual_scale = Vector2(0.85, 0.85)
	save_resource(player, "res://data/player/default_player.tres")
	var attack := AttackData.new()
	attack.id = &"walker_melee"
	save_resource(attack, "res://data/enemies/walker_melee.tres")
	var loot := LootTable.new()
	loot.id = &"walker_loot"
	save_resource(loot, "res://data/enemies/walker_loot.tres")
	var enemy := EnemyData.new()
	enemy.id = &"walker"
	enemy.display_name = "Walker"
	enemy.attack = attack
	enemy.loot = loot
	save_resource(enemy, "res://data/enemies/walker.tres")
	var event := SpawnEvent.new()
	event.id = &"test_north_interval"
	event.enemy = enemy
	save_resource(event, "res://data/waves/test_spawn.tres")
	var wave := WaveData.new()
	wave.id = &"test_wave"
	wave.events.append(event)
	save_resource(wave, "res://data/waves/test_wave.tres")
	var sequence := WaveSequenceData.new()
	sequence.id = &"test_sequence"
	sequence.waves.append(wave)
	save_resource(sequence, "res://data/waves/test_sequence.tres")
	var economy := EconomyData.new()
	economy.id = &"economy_default"
	save_resource(economy, "res://data/economy/default_economy.tres")
	var perk := PerkData.new()
	perk.id = &"damage_training"
	perk.display_name = "Damage Training"
	save_resource(perk, "res://data/perks/damage_training.tres")
	var upgrade := UpgradeNodeData.new()
	upgrade.id = &"armory_training_1"
	upgrade.cost = 50
	upgrade.perks.append(perk)
	var tree := UpgradeTree.new()
	tree.id = &"armory_tree"
	tree.nodes.append(upgrade)
	save_resource(tree, "res://data/buildings/armory_tree.tres")
	var buildings: Array[BuildingData] = []
	for index: int in 5:
		var building := BuildingData.new()
		building.id = [&"hq", &"farm", &"turret", &"barricade", &"armory"][index]
		building.display_name = ["HQ", "FARM", "TURRET", "BARRICADE", "ARMORY"][index]
		building.max_health = [1500.0, 150.0, 300.0, 600.0, 200.0][index]
		building.construction_cost = [0, 80, 100, 50, 120][index]
		if index == 0:
			building.footprint = Vector2(144, 112)
			building.modules.assign([BuildingData.Module.HEADQUARTERS, BuildingData.Module.PRODUCTION])
			building.production_per_night = 30
			building.preview_color = Color("9b9773")
		elif index == 1:
			building.modules.append(BuildingData.Module.PRODUCTION)
			building.production_per_night = 40
		elif index == 2:
			building.modules.append(BuildingData.Module.DEFENSE)
		elif index == 3:
			building.modules.append(BuildingData.Module.FORTIFICATION)
		else:
			building.modules.append(BuildingData.Module.PERK)
			building.upgrades = tree
			building.perks.append(perk)
		save_resource(building, "res://data/buildings/%s.tres" % building.id)
		buildings.append(building)
	var level := LevelData.new()
	level.id = &"test_outpost"
	level.display_name = "Test Outpost"
	level.player = player
	level.economy = economy
	level.wave_sequence = sequence
	save_resource(level, "res://data/levels/test_level.tres")
	var tile_set := TileSet.new()
	tile_set.tile_size = Vector2i(64, 64)
	var atlas := TileSetAtlasSource.new()
	atlas.texture = load("res://assets/environment/placeholder_ground.svg") as Texture2D
	atlas.texture_region_size = Vector2i(64, 64)
	for x: int in 4:
		atlas.create_tile(Vector2i(x, 0))
	tile_set.add_source(atlas, 0)
	save_resource(tile_set, "res://data/levels/test_ground.tres")
	_create_map(level, buildings, tile_set)
	print("Created editable C01/C02 resources and test map")
	quit(1 if failed else 0)


func _create_map(level: LevelData, buildings: Array[BuildingData], tile_set: TileSet) -> void:
	var map := LevelMap.new()
	map.name = "TestMap"
	map.data = level
	var ground := TileMapLayer.new()
	ground.name = "Ground"
	ground.tile_set = tile_set
	map.add_child(ground)
	var rng := RandomNumberGenerator.new()
	rng.seed = 72026
	for x: int in 40:
		for y: int in 40:
			var variant: int = rng.randi_range(0, 2)
			if (x >= 18 and x <= 21) or (y >= 18 and y <= 21):
				variant = 3
			ground.set_cell(Vector2i(x, y), 0, Vector2i(variant, 0))
	var objects := Node2D.new()
	objects.name = "Objects"
	objects.y_sort_enabled = true
	map.add_child(objects)
	var positions: Array[Vector2] = [Vector2(1280, 1200), Vector2(1050, 1400), Vector2(1500, 1400), Vector2(1280, 990), Vector2(1500, 1130)]
	for index: int in buildings.size():
		var slot := BuildingSlot.new()
		slot.name = String(buildings[index].id).capitalize()
		slot.slot_id = StringName("slot_%s" % buildings[index].id)
		slot.building = buildings[index]
		slot.position = positions[index]
		if index == 0:
			slot.initial_state = BuildingSlot.InitialState.BUILT
		objects.add_child(slot)
		var label := Label.new()
		label.name = "Name"
		label.text = buildings[index].display_name
		label.position = Vector2(-100, -buildings[index].footprint.y / 2 - 42)
		label.size = Vector2(200, 40)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.add_theme_font_size_override("font_size", 24)
		label.add_theme_color_override("font_color", Color("d2d8b9"))
		slot.add_child(label)
	var player_spawn := Marker2D.new()
	player_spawn.name = "PlayerSpawn"
	player_spawn.position = Vector2(1280, 1420)
	map.add_child(player_spawn)
	var obstacle_positions: Array[Vector2] = [Vector2(970, 1080), Vector2(1570, 890), Vector2(1000, 1660), Vector2(1600, 1650), Vector2(780, 780), Vector2(1800, 1900)]
	for index: int in obstacle_positions.size():
		var obstacle := MapObstacle.new()
		obstacle.name = "Rock%d" % index
		obstacle.position = obstacle_positions[index]
		obstacle.size = Vector2(125 + index * 7, 90 + index * 9)
		obstacle.collision_layer = 1
		obstacle.collision_mask = 0
		var collider := CollisionShape2D.new()
		var shape := RectangleShape2D.new()
		shape.size = obstacle.size
		collider.shape = shape
		obstacle.add_child(collider)
		objects.add_child(obstacle)
	var directions: Array[StringName] = [&"north", &"south", &"east", &"west"]
	var region_positions: Array[Vector2] = [Vector2(1280, 150), Vector2(1280, 2410), Vector2(2410, 1280), Vector2(150, 1280)]
	for index: int in 4:
		var region := SpawnRegion.new()
		region.name = String(directions[index]).capitalize()
		region.region_id = StringName("spawn_%s" % directions[index])
		region.spawn_group = directions[index]
		region.position = region_positions[index]
		region.shape = [SpawnRegion.Shape.AREA, SpawnRegion.Shape.AREA, SpawnRegion.Shape.POINT, SpawnRegion.Shape.PERIMETER][index]
		region.size = Vector2(400, 160) if index < 2 else Vector2(160, 400)
		map.add_child(region)
	var edges: Array[Vector2] = [Vector2(1280, -64), Vector2(1280, 2624), Vector2(-64, 1280), Vector2(2624, 1280)]
	for index: int in 4:
		var wall := StaticBody2D.new()
		wall.name = "Boundary%d" % index
		wall.position = edges[index]
		wall.collision_layer = 1
		wall.collision_mask = 0
		var collider := CollisionShape2D.new()
		var shape := RectangleShape2D.new()
		shape.size = Vector2(2816, 128) if index < 2 else Vector2(128, 2816)
		collider.shape = shape
		wall.add_child(collider)
		map.add_child(wall)
	_set_owners(map, map)
	var packed := PackedScene.new()
	if packed.pack(map) != OK:
		failed = true
	save_resource(packed, "res://scenes/maps/test_map.tscn")
	map.free()


func _set_owners(node: Node, scene_root: Node) -> void:
	for child: Node in node.get_children():
		child.owner = scene_root
		_set_owners(child, scene_root)
