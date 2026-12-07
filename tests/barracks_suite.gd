extends RefCounted

const Enemies = preload("res://tests/distraction_suite.gd")


static func run(tree: SceneTree, check: Callable) -> void:
	var level := preload("res://scenes/core_level.tscn").instantiate()
	level.progression_ui_enabled = false
	tree.root.add_child(level)
	await tree.physics_frame
	var barracks := level.get_node("Map/Objects/Barracks") as BuildingSlot
	var player: PlayerController = level.player
	var garrison := barracks.module_host.garrison
	player.set_physics_process(false)
	player.global_position = barracks.global_position
	check.call(level.construction.build(barracks, barracks.transaction_revision).is_empty(), "The Outpost has a purchasable Barracks")
	check.call(garrison.soldiers.is_empty(), "A newly built Barracks waits for battle")
	check.call(level.session.start_wave(), "A built Barracks enters combat through the normal wave flow")
	player.global_position = barracks.global_position + Vector2(130, 0)
	level.scheduler.set_physics_process(false)
	level.session.set_physics_process(false)
	level.weapon.enabled = false
	await tree.physics_frame
	await tree.physics_frame
	check.call(garrison.soldiers.size() == 2, "Two soldiers leave the Barracks at nightfall")
	if garrison.soldiers.size() != 2:
		level.queue_free()
		await tree.process_frame
		return
	garrison.set_physics_process(false)
	var first := garrison.soldiers[0]
	var second := garrison.soldiers[1]
	first.set_physics_process(false)
	second.set_physics_process(false)
	check.call(first.health.state.max_health == 33 and level.registry.player == player.health, "Soldiers have their own health and preserve the registry's hero reference")
	first.global_position = player.global_position + Vector2(45, 0)
	second.global_position = player.global_position - Vector2(45, 0)
	var enemy_data := (load("res://data/enemies/walker.tres") as EnemyData).duplicate(true) as EnemyData
	enemy_data.contact_damage_enabled = true
	var enemy := Enemies.controlled_enemy(level, enemy_data, first.global_position + Vector2(28, 0))
	level.registry._reindex()
	enemy.refresh_target()
	check.call(enemy.target == first.health, "An enemy distracted from a building chooses the nearest mobile ally")
	var initial_health := enemy.health.state.health
	first._physics_process(0.2)
	check.call(is_equal_approx(enemy.health.state.health, initial_health - 10), "A soldier lands a single 10-damage melee strike")
	var soldier_health := first.health.state.health
	enemy.attack_controller._physics_process(0.01)
	check.call(first.health.state.health < soldier_health, "Enemy contact damage reaches soldiers")

	player.health.receive(DamageEvent.new(10000, HealthComponent.Team.ENEMY))
	check.call(player.life_state == PlayerController.LifeState.GHOST and first.target == null, "Soldiers abandon their targets when the hero becomes a ghost")
	var distance := first.global_position.distance_to(first.retreat_point)
	first._physics_process(0.1)
	check.call(first.global_position.distance_to(first.retreat_point) < distance, "A frightened soldier moves toward its Barracks")
	player.global_position += Vector2(235, 200)
	check.call(player.try_revive(), "The hero revives in a free position")
	check.call(first.global_position.distance_to(player.global_position) <= first.data.follow_radius + 16 and second.global_position.distance_to(player.global_position) <= second.data.follow_radius + 16, "Both living soldiers teleport to formation positions when the hero revives")

	first.health.receive(DamageEvent.new(10000, HealthComponent.Team.ENEMY))
	var interval := barracks.effective_building.garrison.replacement_interval
	garrison._physics_process(interval - 0.1)
	check.call(garrison.soldiers.size() == 1, "A casualty leaves an open slot until the replacement interval elapses")
	garrison._physics_process(0.2)
	check.call(garrison.soldiers.size() == 2 and garrison.soldiers[0] != first, "The Barracks replaces the casualty once")
	barracks.health.receive(DamageEvent.new(10000, HealthComponent.Team.ENEMY))
	check.call(second.health.is_alive() and garrison.soldiers.size() == 2, "Destroying the Barracks leaves its soldiers alive")
	second.health.receive(DamageEvent.new(10000, HealthComponent.Team.ENEMY))
	garrison._physics_process(interval + 1)
	check.call(garrison.soldiers.size() == 1, "A destroyed Barracks cannot replace a fallen soldier")
	level.queue_free()
	await tree.process_frame
