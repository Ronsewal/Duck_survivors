extends RefCounted


static func controlled_enemy(level: Node, path: String, point: Vector2) -> EnemyController:
	var enemy: EnemyController = level.spawn_enemy((load(path) as EnemyData).duplicate(true), point)
	enemy.set_physics_process(false)
	enemy.attack_controller.set_physics_process(false)
	return enemy


static func run(tree: SceneTree, check: Callable) -> void:
	var level := (load("res://scenes/test_level.tscn") as PackedScene).instantiate()
	level.combat_enabled = false
	level.progression_ui_enabled = false
	tree.root.add_child(level)
	await tree.physics_frame
	await tree.process_frame
	var player: PlayerController = level.player
	var hq := level.get_node("Map/Objects/Hq") as BuildingSlot
	player.position = Vector2(2200, 2200)
	for kind: String in ["walker", "runner", "tank", "shooter"]:
		var data := load("res://data/enemies/%s.tres" % kind) as EnemyData
		check.call(DataCatalog.validate([data]).is_empty(), "Enemy archetype validates: %s" % kind)
	var walker := controlled_enemy(level, "res://data/enemies/walker.tres", hq.position + Vector2(0, 110))
	walker.refresh_target()
	walker.attack_controller._physics_process(0.05)
	check.call(hq.health.state.health == 1500 and walker.attack_controller.busy(), "Melee attack waits through windup")
	for step: int in 5:
		walker.attack_controller._physics_process(0.05)
	check.call(hq.health.state.health == 1495, "Melee attack damages the selected building")
	for step: int in 4:
		walker.attack_controller._physics_process(0.05)
	check.call(hq.health.state.health == 1495, "Cooldown prevents repeated per-frame melee damage")
	var dummy := HealthComponent.new()
	dummy.configure(EntityState.new(hq.building), StatBlock.new({&"max_health": 1500.0}), HealthComponent.Team.ALLY, HealthComponent.Category.BUILDING)
	dummy.position = Vector2(1070, 1080)
	level.get_node("Map/Objects").add_child(dummy)
	var dummy_shape := CircleShape2D.new()
	dummy_shape.radius = 25
	dummy.add_child(HitboxComponent.create(dummy, dummy_shape, 32))
	level.registry.register(dummy)
	var shooter := controlled_enemy(level, "res://data/enemies/shooter.tres", Vector2(850, 1080))
	shooter.target = dummy
	await tree.physics_frame
	check.call(not shooter.attack_controller.can_reach(dummy), "Shooter line of sight is blocked by a rock")
	for step: int in 20:
		shooter.attack_controller._physics_process(0.1)
	check.call(level.projectiles.get_child_count() == 0, "Blocked shooter does not fire through an obstacle")
	shooter.position = Vector2(1070, 900)
	check.call(shooter.attack_controller.can_reach(dummy), "Shooter can attack a target with clear line of sight")
	shooter.attack_controller._physics_process(0.05)
	shooter.attack_controller._physics_process(0.5)
	check.call(level.projectiles.get_child_count() == 1, "Ranged attack creates an independent projectile")
	for step: int in 65:
		await tree.physics_frame
	check.call(dummy.state.health == 1492, "Swept enemy projectile damages an allied building hitbox")
	player.position = Vector2(1280, 1500)
	var contact := controlled_enemy(level, "res://data/enemies/walker.tres", Vector2(1280, 1539))
	contact.attack_controller._physics_process(0.01)
	check.call(player.state.health == 100, "Contact damage is disabled by default")
	contact.data.contact_damage_enabled = true
	contact.attack_controller._physics_process(0.01)
	check.call(player.state.health == 97, "Enabled contact damage affects the player")
	for step: int in 5:
		contact.attack_controller._physics_process(0.01)
	check.call(player.state.health == 97, "Continuous contact observes its own per-target interval")
	contact.attack_controller._physics_process(0.81)
	check.call(player.state.health == 94 and hq.health.state.health == 1495, "Contact damage repeats after the interval and never damages buildings")
	var flying_data := (load("res://data/enemies/walker.tres") as EnemyData).duplicate(true) as EnemyData
	flying_data.flying = true
	flying_data.can_distract = false
	var flying := EnemyController.new()
	flying.data = flying_data
	flying.registry = level.registry
	flying.navigation = level.navigation
	flying.projectile_parent = level.projectiles
	flying.position = Vector2(970, 1080)
	level.get_node("Map/Objects").add_child(flying)
	var before: Vector2 = flying.position
	for step: int in 10:
		await tree.physics_frame
	check.call((flying.collision_mask & 3) == 0 and flying.position.distance_to(before) > 1, "Flying enemy moves through static terrain while ground navigation routes around it")
	var deaths: Array[DamageEvent] = []
	walker.defeated.connect(func(_enemy: EnemyController, event: DamageEvent) -> void: deaths.append(event))
	walker.health.receive(DamageEvent.new(1000, HealthComponent.Team.ALLY))
	walker.health.receive(DamageEvent.new(1000, HealthComponent.Team.ALLY))
	check.call(deaths.size() == 1 and walker.is_queued_for_deletion(), "Enemy death publishes one event and removes the actor")
	level.queue_free()
	await tree.process_frame
