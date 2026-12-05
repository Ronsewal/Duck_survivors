extends RefCounted


static func signature(manager: LootManager) -> Array[String]:
	var result: Array[String] = []
	for pickup: Pickup in manager.get_children():
		result.append("%d:%s:%s" % [pickup.kind, pickup.amount, pickup.position])
	return result


static func run(tree: SceneTree, check: Callable) -> void:
	var data := ExperienceData.new()
	data.id = &"xp_fixture"
	data.thresholds = [5, 8]
	var progress := ExperienceProgress.new(data)
	check.call(progress.add_experience(4) == 0 and progress.current_xp == 4 and progress.level == 1, "XP below the threshold does not grant a level")
	check.call(progress.add_experience(21.5) == 3 and progress.level == 4 and progress.current_xp == 4.5 and progress.pending_levelups == 3, "Large pickup queues every earned level and preserves fractional overflow")
	check.call(progress.consume_levelup() and progress.consume_levelup() and progress.consume_levelup() and not progress.consume_levelup(), "Each pending level can be consumed exactly once")
	check.call(progress.add_experience(3.5) == 1 and progress.level == 5 and progress.current_xp == 0, "XP beyond the finite table repeats its last positive threshold")
	check.call(progress.add_experience(800000000) == 100000000 and progress.current_xp == 0, "Repeating XP tail handles a large amount without an unbounded per-level loop")
	var pending: int = progress.pending_levelups
	check.call(progress.add_experience(0) == 0 and progress.add_experience(-1) == 0 and progress.add_experience(NAN) == 0 and progress.pending_levelups == pending, "No new XP creates no new pending reward")
	check.call(data.thresholds == [5, 8], "Runtime progression does not mutate the XP table")
	var level := (load("res://scenes/test_level.tscn") as PackedScene).instantiate()
	level.combat_enabled = false
	level.progression_ui_enabled = false
	tree.root.add_child(level)
	await tree.physics_frame
	await tree.process_frame
	var player: PlayerController = level.player
	var loot: LootManager = level.loot
	var table := LootTable.new()
	table.id = &"loot_fixture"
	table.experience_amount = 3
	table.health_chance = 0.4
	table.magnet_chance = 0.2
	var twin := LootManager.new()
	twin.player = player
	twin.experience = level.experience
	level.add_child(twin)
	loot.rng.seed = 42
	twin.rng.seed = 42
	for index: int in 12:
		loot.drop(table, Vector2(2200 + index, 800))
		twin.drop(table, Vector2(2200 + index, 800))
	check.call(signature(loot) == signature(twin), "Seeded loot produces the same bonus kinds, quantities and positions")
	check.call(loot.available_xp == 36 and level.experience.total_collected_xp == 0, "Available XP and collected XP are tracked separately")
	var local_pickup: Pickup = loot.spawn(Pickup.Kind.EXPERIENCE, 7, player.global_position + Vector2(40, 0))
	for frame: int in 20:
		await tree.physics_frame
	check.call(not is_instance_valid(local_pickup) and level.experience.level == 2 and level.experience.current_xp == 2, "Nearby XP attracts, collects and updates the player's real level")
	check.call(player.state.level == level.experience.level, "XP progression synchronizes player runtime level")
	var once: Pickup = loot.spawn(Pickup.Kind.EXPERIENCE, 2, player.global_position)
	once.collect()
	once.collect()
	check.call(level.experience.total_collected_xp == 9, "A collectible cannot award XP twice")
	var ghost_pickup: Pickup = loot.spawn(Pickup.Kind.EXPERIENCE, 5, player.global_position + Vector2(400, 0))
	player.health.receive(DamageEvent.new(1000, HealthComponent.Team.ENEMY))
	var original: Vector2 = ghost_pickup.position
	ghost_pickup.attracted = true
	ghost_pickup._physics_process(1)
	ghost_pickup.collect()
	check.call(not ghost_pickup.collected and ghost_pickup.position == original and level.experience.total_collected_xp == 9, "Ghost cannot collect even magnetized XP")
	var medical: Pickup = loot.spawn(Pickup.Kind.HEALTH, 20, player.global_position)
	medical.collect()
	check.call(not medical.collected and player.state.health == 0, "Health pickup cannot revive a Ghost")
	for attempt: int in 10:
		if player.try_revive():
			break
	player.health.invulnerability_remaining = 0
	player.health.receive(DamageEvent.new(30, HealthComponent.Team.ENEMY))
	medical.collect()
	check.call(player.state.health == 90, "Health pickup restores its configured amount to an Alive player")
	var big_heal: Pickup = loot.spawn(Pickup.Kind.HEALTH, 500, player.global_position)
	big_heal.collect()
	check.call(player.state.health == 100, "Health pickup does not exceed max HP")
	var remote: Pickup = loot.spawn(Pickup.Kind.EXPERIENCE, 1, player.global_position + Vector2(-400, 0))
	var magnet: Pickup = loot.spawn(Pickup.Kind.MAGNET, 1, player.global_position)
	magnet.collect()
	check.call(remote.attracted and ghost_pickup.attracted, "Magnet attracts all outstanding XP without altering its amount")
	for pickup: Pickup in loot.get_children():
		pickup.set_physics_process(false)
	var enemy: EnemyController = level.spawn_enemy(load("res://data/enemies/walker.tres"), player.position + Vector2(180, 0))
	enemy.simulation_enabled = false
	var available_before: float = loot.available_xp
	enemy.health.receive(DamageEvent.new(1000, HealthComponent.Team.ALLY, &"turret_fixture"))
	enemy.health.receive(DamageEvent.new(1000, HealthComponent.Team.ALLY, &"turret_fixture"))
	check.call(loot.available_xp == available_before + 1, "Any allied kill source drops enemy XP exactly once")
	check.call(level.map.data.economy.starting_coins == 200, "Loot and XP never alter economic templates")
	level.queue_free()
	await tree.process_frame
