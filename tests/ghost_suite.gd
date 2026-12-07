extends RefCounted


static func run(tree: SceneTree, check: Callable) -> void:
	var level := (load("res://scenes/test_level.tscn") as PackedScene).instantiate()
	level.combat_enabled = false
	level.progression_ui_enabled = false
	tree.root.add_child(level)
	await tree.physics_frame
	await tree.process_frame
	var player: PlayerController = level.player
	var hq := level.get_node("Map/Objects/Hq") as BuildingSlot
	var indicator := player.get_node("StatusIndicator") as Node2D
	var hp_bar := indicator.get_node("HealthBar") as WorldHealthBar
	var timer := indicator.get_node("GhostTimer") as Label
	check.call(hp_bar.is_visible_in_tree() and hp_bar.health == player.health and not timer.visible, "The living duck shows its own health bar above the character")
	check.call(indicator.position.y < player.visual.position.y and indicator.z_index > player.visual.z_index and timer.mouse_filter == Control.MOUSE_FILTER_IGNORE, "The world status indicator stays above sprites and allows input through")
	player.set_physics_process(false)
	player.state.level = 8
	player.health.receive(DamageEvent.new(1000, HealthComponent.Team.ENEMY))
	check.call(player.life_state == PlayerController.LifeState.GHOST and player.ghost_remaining == 5, "Player death enters a five-second Ghost without ending the level")
	check.call(not hp_bar.visible and timer.is_visible_in_tree() and timer.text == "5.0", "Ghost immediately replaces the health bar with the configured countdown at the same anchor")
	check.call(not level.defeated and player.state.level == 8, "Ghost preserves progression and does not cause defeat")
	check.call(player.collision_layer == 0 and player.collision_mask == 1 and not player.health.targetable and not player.health.damage_enabled and not player.can_pickup(), "Ghost keeps world collision but disables building/enemy collision, damage, targeting and pickup")
	check.call(player.get_node("Hitbox").collision_layer == 0, "Ghost does not intercept independent enemy projectiles")
	# Exercise both movement directions through PhysicsServer2D, not just mask values.
	player.position = Vector2(1280, 1600)
	var crossing_enemy: EnemyController = level.spawn_enemy(load("res://data/enemies/walker.tres"), player.position + Vector2(-120, 0))
	crossing_enemy.simulation_enabled = false
	await tree.physics_frame
	await tree.process_frame
	var enemy_collision := crossing_enemy.move_and_collide(Vector2(240, 0))
	check.call(enemy_collision == null and crossing_enemy.position.is_equal_approx(player.position + Vector2(120, 0)), "Moving enemy passes completely through a stationary Ghost")
	crossing_enemy.position = Vector2(1280, 1600)
	player.position = crossing_enemy.position + Vector2(-120, 0)
	await tree.physics_frame
	await tree.process_frame
	var player_collision := player.move_and_collide(Vector2(240, 0))
	check.call(player_collision == null and player.position.is_equal_approx(crossing_enemy.position + Vector2(120, 0)), "Moving Ghost passes completely through a stationary enemy")
	player.step_movement(Vector2.RIGHT, 1)
	check.call(player.velocity.length() == player.data.movement_speed, "Ghost retains full movement speed")
	player.reset_input()
	player.set_physics_process(true)
	for frame: int in 12:
		await tree.physics_frame
	check.call(timer.text != "5.0" and timer.text == "%.1f" % player.ghost_remaining, "The visible Ghost countdown follows gameplay time")
	var before: float = player.ghost_remaining
	var before_text := timer.text
	tree.paused = true
	for frame: int in 8:
		await tree.process_frame
	check.call(player.ghost_remaining == before and timer.text == before_text, "Scene pause freezes the Ghost timer and its display")
	tree.paused = false
	player.set_physics_process(false)
	# End a Ghost inside HQ; restoration must happen outside all colliders.
	player.position = hq.position
	await tree.physics_frame
	check.call(not player.position_is_free(player.position), "Safe-position probe detects a building overlap")
	var revived: bool = false
	for attempt: int in 20:
		if player.try_revive():
			revived = true
			break
	check.call(revived and player.position_is_free(player.position), "Revival finds a safe position before re-enabling collision")
	check.call(player.state.health == player.state.max_health and player.collision_layer == 4 and player.collision_mask == 67 and player.can_pickup(), "Revival restores full HP, normal collision and pickup eligibility")
	check.call(hp_bar.is_visible_in_tree() and not timer.visible, "Revival replaces the countdown with the restored health bar")
	check.call(player.health.invulnerability_remaining == 1 and player.health.receive(DamageEvent.new(1000, HealthComponent.Team.ENEMY)) == 0, "Revival grants the configured one-second invulnerability")
	player.position = Vector2(1280, 1600)
	crossing_enemy.position = player.position + Vector2(-120, 0)
	await tree.physics_frame
	await tree.process_frame
	enemy_collision = crossing_enemy.move_and_collide(Vector2(240, 0))
	check.call(enemy_collision != null and enemy_collision.get_collider() == player and crossing_enemy.position.x < player.position.x, "Revived player blocks moving enemies again, including during invulnerability")
	crossing_enemy.queue_free()
	await tree.process_frame
	player.health.invulnerability_remaining = 0
	player.health.receive(DamageEvent.new(1000, HealthComponent.Team.ENEMY))
	# A living enemy must also be excluded from the revival position.
	var enemy: EnemyController = level.spawn_enemy(load("res://data/enemies/walker.tres"), Vector2(1280, 1480))
	enemy.simulation_enabled = false
	player.position = enemy.position
	await tree.physics_frame
	await tree.process_frame
	check.call(not player.position_is_free(player.position), "Safe-position probe detects an enemy crowd")
	for attempt: int in 20:
		if player.try_revive():
			break
	check.call(player.life_state == PlayerController.LifeState.ALIVE and player.position_is_free(player.position), "Revival avoids live enemies as well as buildings")
	player.health.invulnerability_remaining = 0
	player.health.receive(DamageEvent.new(1000, HealthComponent.Team.ENEMY))
	check.call(not level.defeated, "Repeated player deaths still do not end the session")
	player.ghost_remaining = 0.02
	player.position = Vector2(1280, 1600)
	player.set_physics_process(true)
	for frame: int in 5:
		await tree.physics_frame
	check.call(player.life_state == PlayerController.LifeState.ALIVE, "Ghost automatically expires using physics game time")
	player.health.invulnerability_remaining = 0
	player.health.receive(DamageEvent.new(1000, HealthComponent.Team.ENEMY))
	hq.health.receive(DamageEvent.new(5000, HealthComponent.Team.ENEMY))
	check.call(level.defeated and not player.is_physics_processing() and not enemy.simulation_enabled, "HQ destruction immediately ends the test session even while player is Ghost")
	level.queue_free()
	await tree.process_frame
