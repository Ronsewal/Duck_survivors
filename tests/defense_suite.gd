extends RefCounted
## B02: mount constraints, real projectile kills, phases and game time.


static func settle(tree: SceneTree) -> void:
	await tree.physics_frame
	await tree.process_frame


static func run(tree: SceneTree, check: Callable) -> void:
	var config := load("res://data/buildings/turret_defense.tres").duplicate(true) as DefenseData
	check.call(config.validate().is_empty(), "Defense authoring config validates")
	config.turn_speed = NAN
	check.call(not config.validate().is_empty(), "Defense rejects nonfinite turn speed")
	config.turn_speed = 12
	config.maximum_range = 20
	config.minimum_range = 30
	check.call(not config.validate().is_empty(), "Defense rejects inverted ranges")
	config.minimum_range = 0
	config.maximum_range = 0
	check.call(ResourceSaver.save(config, "user://b02_defense.tres") == OK, "Defense mount saves as a typed resource")
	var reloaded := ResourceLoader.load("user://b02_defense.tres", "", ResourceLoader.CACHE_MODE_IGNORE) as DefenseData
	check.call(reloaded != null and reloaded.ability.id == config.ability.id and reloaded.turn_speed == 12, "Defense mount round trip preserves ability and parameters")
	var level := (load("res://scenes/test_level.tscn") as PackedScene).instantiate()
	level.progression_ui_enabled = false
	var turret := level.get_node("Map/Objects/Turret") as BuildingSlot
	turret.initial_state = BuildingSlot.InitialState.BUILT
	turret.building = turret.building.duplicate() as BuildingData
	var second := config.duplicate() as DefenseData
	second.id = &"second_mount"
	second.ability = load("res://data/abilities/fireball.tres")
	turret.building.defenses = [config, second]
	tree.root.add_child(level)
	level.pause_controller.pause_on_focus_loss = false
	level.pause_controller.reset()
	level.player.set_physics_process(false)
	for weapon: AutoWeapon in level.weapons.values():
		weapon.enabled = false
	var gun: DefenseWeapon = turret.module_host.weapons[0]
	var extra: DefenseWeapon = turret.module_host.weapons[1]
	gun.set_physics_process(false)
	extra.set_physics_process(false)
	var point := turret.global_position + Vector2(200, 0)
	var enemy: EnemyController = level.spawn_enemy(load("res://data/enemies/walker.tres"), point)
	check.call(enemy != null, "Defense test enemy spawns on a walkable tile")
	if enemy == null:
		level.queue_free()
		await tree.process_frame
		return
	enemy.set_physics_process(false)
	enemy.attack_controller.set_physics_process(false)
	await settle(tree)
	check.call(gun.owner_stats != extra.owner_stats and gun.ability != extra.ability, "Multiple defense mounts have independent ability data and stat blocks")
	gun.owner_stats.set_source(&"test", [StatModifier.new(&"damage", 5)])
	check.call(gun.damage_snapshot(gun.current_values()).damage == 20 and extra.damage_snapshot(extra.current_values()).damage == extra.current_values().damage, "Mount bonuses do not leak to another mount or template")
	check.call(gun.accepts(enemy.health), "Defense admits an unobstructed ground target")
	config.minimum_range = 210
	check.call(not gun.accepts(enemy.health), "Defense excludes targets inside its minimum range")
	config.minimum_range = 0
	config.targets_ground = false
	check.call(not gun.accepts(enemy.health), "Ground movement filter rejects a ground enemy")
	enemy.data = enemy.data.duplicate() as EnemyData
	enemy.data.flying = true
	check.call(gun.accepts(enemy.health), "Flying movement filter admits a flying enemy")
	config.targets_flying = false
	check.call(not gun.accepts(enemy.health), "Flying movement filter can reject flying enemies")
	config.targets_ground = true
	config.targets_flying = true
	config.facing_degrees = 180
	config.sector_degrees = 90
	check.call(not gun.accepts(enemy.health), "Defense sector excludes targets behind the mount")
	config.facing_degrees = 0
	check.call(gun.accepts(enemy.health), "Defense sector admits targets in front")
	config.maximum_range = 150
	check.call(gun.select_targets(1, gun.current_values()).is_empty(), "Defense maximum range restricts acquisition")
	config.maximum_range = 0
	var obstacle := MapObstacle.new()
	obstacle.size = Vector2(20, 100)
	obstacle.position = turret.position + Vector2(100, 0)
	var collider := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = obstacle.size
	collider.shape = shape
	obstacle.add_child(collider)
	level.map.get_node("Objects").add_child(obstacle)
	await settle(tree)
	check.call(not gun.accepts(enemy.health), "Defense LOS rejects an environmental blocker")
	gun.ability = gun.ability.duplicate() as AbilityData
	var targeting := gun.ability.targeting
	gun.ability.targeting = AbilityData.Targeting.RANDOM_POSITION
	gun._pending = [{"position": point, "target": null}]
	check.call(gun.select_aims(1, gun.current_values()).is_empty() and gun._pending.is_empty(), "A stored random aim is discarded when its sight line becomes blocked")
	config.requires_line_of_sight = false
	check.call(gun.accepts(enemy.health), "Defense LOS can be explicitly disabled")
	gun._pending = [{"position": point, "target": null}]
	config.maximum_range = 150
	check.call(gun.select_aims(1, gun.current_values()).is_empty() and gun._pending.is_empty(), "A stored random aim is discarded when its range shrinks")
	config.maximum_range = 0
	gun.ability.targeting = targeting
	config.requires_line_of_sight = true
	obstacle.queue_free()
	await settle(tree)
	gun.pivot.rotation = PI / 2
	config.turn_speed = 1
	var before: float = gun.pivot.rotation
	check.call(gun.select_targets(0.1, gun.current_values()).is_empty() and is_equal_approx(absf(angle_difference(before, gun.pivot.rotation)), 0.1), "Mount turns at configured game-time speed and waits for aim")
	config.turn_speed = 12
	gun.pivot.rotation = 0
	gun._physics_process(0.01)
	check.call(gun.shot_count == 1 and extra.shot_count == 0, "Ready mount fires from its own cooldown without triggering its sibling")
	var projectile: Projectile = level.projectiles.get_child(0)
	check.call(projectile.global_position.is_equal_approx(gun.muzzle.global_position) and projectile.event.source_instance_id == turret.health.get_instance_id(), "Defense projectile starts at muzzle and records the building source")
	var enemy2: EnemyController = level.spawn_enemy(load("res://data/enemies/walker.tres"), point + Vector2(50, 0))
	enemy2.set_physics_process(false)
	enemy2.attack_controller.set_physics_process(false)
	await settle(tree)
	check.call(gun.select_targets(1, gun.current_values()).size() == 1, "One-target mount caps tracked enemies")
	config.maximum_targets = 2
	gun.cooldown_remaining = 0
	var shots: int = gun.shot_count
	gun._physics_process(0.01)
	check.call(gun.shot_count == shots + 2 and gun.tracked_targets.size() == 2, "Two-target mount fires once at each target in a single cooldown")
	# Remove in-flight shots so phase admission is independent from debug UI guards.
	for child: Node in level.projectiles.get_children():
		child.queue_free()
	await settle(tree)
	level.construction.set_phase(ConstructionService.Phase.DAY)
	shots = gun.shot_count
	gun.cooldown_remaining = 0
	gun._physics_process(0.1)
	check.call(not gun.enabled and gun.shot_count == shots, "Day prevents all new defense activations")
	level.construction.set_phase(ConstructionService.Phase.CLEANUP)
	check.call(gun.enabled, "Cleanup activates defense")
	level._debug_ghost()
	gun.cooldown_remaining = 0
	gun._physics_process(0.01)
	check.call(level.player.life_state == PlayerController.LifeState.GHOST and gun.shot_count > shots, "Defense continues firing while the hero is Ghost")
	# A real swept projectile kill must feed the common loot path once.
	gun.owner_stats.set_source(&"test", [StatModifier.new(&"damage", 1000)])
	enemy2.health.receive(DamageEvent.new(10000, HealthComponent.Team.ALLY))
	await settle(tree)
	var kills: int = level.kills
	var xp_before: int = level.loot.get_child_count()
	gun.cooldown_remaining = 0
	gun._physics_process(0.01)
	for frame: int in 35:
		await settle(tree)
		if level.kills > kills:
			break
	check.call(level.kills == kills + 1 and level.loot.get_child_count() > xp_before, "Turret projectile kill produces XP through the shared enemy loot path")
	gun.set_physics_process(true)
	level.pause_controller.set_reason(&"pause", true)
	var cooldown: float = gun.cooldown_remaining
	shots = gun.shot_count
	await settle(tree)
	await settle(tree)
	check.call(gun.cooldown_remaining == cooldown and gun.shot_count == shots, "Pause freezes building weapon cooldown and attacks")
	level.pause_controller.reset()
	turret.health.receive(DamageEvent.new(10000, HealthComponent.Team.ENEMY))
	var coins: int = level.construction.wallet.balance
	level.construction.set_phase(ConstructionService.Phase.DAY)
	check.call(turret.is_built() and turret.health.is_alive() and level.construction.wallet.balance == coins, "Entering the next day restores ordinary buildings for free")
	level.queue_free()
	await tree.process_frame
	await _chain_mount(tree, check)


static func _chain_mount(tree: SceneTree, check: Callable) -> void:
	var level := (load("res://scenes/test_level.tscn") as PackedScene).instantiate()
	level.progression_ui_enabled = false
	var turret := level.get_node("Map/Objects/Turret") as BuildingSlot
	turret.initial_state = BuildingSlot.InitialState.BUILT
	turret.building = turret.building.duplicate()
	var config := turret.building.defenses[0].duplicate() as DefenseData
	turret.building.defenses = [config]
	config.requires_line_of_sight = false
	config.ability = config.ability.duplicate(true)
	config.ability.effects.clear()
	config.ability.delivery = AbilityData.Delivery.CHAIN
	config.ability.targeting = AbilityData.Targeting.FARTHEST
	config.ability.targets_flying = false
	var values := config.ability.levels[0]
	values.effects.clear()
	values.amount = 2
	values.damage = 20
	values.chain_jump_range = 120
	values.chain_damage_multiplier = 0.5
	check.call(config.validate().is_empty() and config.ability.validate().is_empty(), "Building resources admit a chain mount with farthest targeting")
	tree.root.add_child(level)
	level.pause_controller.pause_on_focus_loss = false
	level.pause_controller.reset()
	var gun := turret.module_host.weapons[0]
	gun.set_physics_process(false)
	var enemies: Array[EnemyController] = []
	for x: int in [100, 175, 235]:
		var enemy: EnemyController = level.spawn_enemy(load("res://data/enemies/tank.tres"), turret.position + Vector2(x, 0))
		enemy.simulation_enabled = false
		enemies.append(enemy)
	enemies[2].data = enemies[2].data.duplicate()
	enemies[2].data.flying = true
	level.registry._reindex()
	level._debug_ghost()
	gun._physics_process(1)
	check.call(enemies[0].health.state.health == 290 and enemies[1].health.state.health == 280 and enemies[2].health.state.health == 300,
		"Turret in Ghost starts at the farthest ground target and halves damage on its single ground-only jump")
	level.construction.set_phase(ConstructionService.Phase.DAY)
	gun._physics_process(10)
	check.call(gun.shot_count == 1 and enemies[1].health.state.health == 280, "Day stops the same non-projectile turret")
	level.queue_free()
	await tree.process_frame
