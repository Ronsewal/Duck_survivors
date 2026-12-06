extends RefCounted


static func controlled_enemy(level: Node, data: EnemyData, point: Vector2, seed_value: int = 71) -> EnemyController:
	var enemy := EnemyController.new()
	enemy.data = data
	enemy.registry = level.registry
	enemy.navigation = level.navigation
	enemy.projectile_parent = level.projectiles
	enemy.random_seed = seed_value
	enemy.position = point
	level.get_node("Map/Objects").add_child(enemy)
	enemy.set_physics_process(false)
	enemy.attack_controller.set_physics_process(false)
	return enemy


static func run(tree: SceneTree, check: Callable) -> void:
	var template := load("res://data/enemies/walker.tres") as EnemyData
	var invalid := template.duplicate(true) as EnemyData
	for field: String in ["distraction_chance", "distraction_decay_multiplier"]:
		for value: float in [-0.1, 1.1, INF, NAN]:
			invalid.set(field, value)
			check.call(not invalid.validate().is_empty(), "%s rejects invalid probability %s" % [field, value])
		invalid.set(field, template.get(field))
	check.call(template.distraction_chance == 1.0 and template.distraction_decay_multiplier == 0.5, "Default distraction starts at 100 percent and halves after success")
	var level := (load("res://scenes/test_level.tscn") as PackedScene).instantiate()
	level.combat_enabled = false
	level.progression_ui_enabled = false
	tree.root.add_child(level)
	await tree.physics_frame
	await tree.process_frame
	var player: PlayerController = level.player
	player.set_physics_process(false)
	var hq := level.get_node("Map/Objects/Hq") as BuildingSlot
	var point := hq.position + Vector2(0, 110)
	var outside := hq.position + Vector2(0, 1000)
	var inside := hq.position + Vector2(0, 140)
	var shared := template.duplicate(true) as EnemyData
	shared.distraction_decay_multiplier = 0.25
	var enemy := controlled_enemy(level, shared, point)
	var sibling := controlled_enemy(level, shared, point)
	player.position = outside
	enemy.refresh_target()
	enemy.attack_controller._physics_process(0.01)
	check.call(enemy.attack_controller.busy() and enemy.target == hq.health, "Enemy begins a building attack before the player enters")
	player.position = inside
	enemy.refresh_target()
	check.call(enemy.target == player.health and enemy.current_distraction_chance == 0.25, "Even an attacking enemy can be distracted, with configurable decay on chase start")
	check.call(sibling.current_distraction_chance == 1.0 and shared.distraction_chance == 1.0, "Distraction history belongs to each enemy, never the shared resource")
	var after_success: int = enemy._target_rng.state
	for step: int in 100:
		enemy.refresh_target()
	check.call(enemy.target == player.health and enemy.current_distraction_chance == 0.25 and enemy._target_rng.state == after_success, "Ongoing pursuit neither rerolls nor decays the chance again")
	# Leave the building leash while staying inside enemy detection range.
	player.position = hq.position + Vector2(0, 270)
	enemy.refresh_target(false)
	check.call(enemy.target == hq.health and enemy.current_distraction_chance == 0.25, "Leash exit returns to the building without restoring distraction chance")
	player.position = inside
	enemy.refresh_target()
	check.call(enemy.target == hq.health and enemy._target_rng.state == after_success, "Returning inside the leash alone grants no new attempt")
	player.position = outside
	enemy.refresh_target()
	var oracle := RandomNumberGenerator.new()
	oracle.state = after_success
	var succeeds: bool = oracle.randf() < 0.25
	player.position = inside
	enemy.refresh_target()
	check.call((enemy.target == player.health) == succeeds and enemy._target_rng.state == oracle.state, "Reentry makes exactly one seeded roll at the reduced chance")
	check.call(enemy.current_distraction_chance == (0.0625 if succeeds else 0.25), "Only a successful repeated distraction further reduces probability")
	var reduced_chance: float = enemy.current_distraction_chance
	var alternative := HealthComponent.new()
	alternative.configure(EntityState.new(hq.building), StatBlock.new({&"max_health": 1500.0}), HealthComponent.Team.ALLY, HealthComponent.Category.BUILDING)
	alternative.position = point
	level.get_node("Map/Objects").add_child(alternative)
	level.registry.register(alternative)
	player.position = outside
	enemy.refresh_target()
	check.call(enemy.anchor == alternative and enemy.current_distraction_chance == reduced_chance, "Changing buildings preserves the enemy's reduced chance")
	alternative.receive(DamageEvent.new(10000, HealthComponent.Team.ENEMY))
	enemy.refresh_target(false)
	check.call(enemy.anchor == hq.health and enemy.current_distraction_chance == reduced_chance, "Destroyed building is replaced without resetting distraction history")
	# A zero multiplier guarantees the first chase, then forbids future ones.
	var once_data := template.duplicate(true) as EnemyData
	once_data.distraction_decay_multiplier = 0.0
	var once := controlled_enemy(level, once_data, point)
	player.position = inside
	once.refresh_target()
	check.call(once.target == player.health and once.current_distraction_chance == 0.0, "Spawn inside detection counts as the first entry; zero multiplier allows one chase")
	player.health.targetable = false
	once.refresh_target()
	check.call(once.target == hq.health, "Ghost or unavailable player immediately ends pursuit")
	var before_revival: int = once._target_rng.state
	player.health.targetable = true
	once.refresh_target()
	check.call(once.target == hq.health and once._target_rng.state == before_revival, "Reviving inside detection does not grant another roll")
	player.position = outside
	once.refresh_target()
	player.position = inside
	once.refresh_target()
	check.call(once.target == hq.health and once.current_distraction_chance == 0.0, "Zero current probability prevents a second chase after reentry")
	# Seeded partial probability must produce both acceptances and refusals.
	var partial := template.duplicate(true) as EnemyData
	partial.distraction_chance = 0.5
	partial.distraction_decay_multiplier = 0.5
	var successes: int = 0
	var refusals: int = 0
	for seed_value: int in range(1, 17):
		var candidate := controlled_enemy(level, partial, point, seed_value)
		oracle.seed = seed_value
		var accepted: bool = oracle.randf() < 0.5
		candidate.refresh_target()
		check.call((candidate.target == player.health) == accepted and candidate.current_distraction_chance == (0.25 if accepted else 0.5), "Partial probability uses the per-enemy seed: %d" % seed_value)
		var rolled_state: int = candidate._target_rng.state
		for step: int in 30:
			candidate.refresh_target()
		check.call(candidate._target_rng.state == rolled_state and (candidate.target == player.health) == accepted, "Staying inside detection preserves the initial decision: %d" % seed_value)
		if accepted:
			successes += 1
		else:
			refusals += 1
	check.call(successes > 0 and refusals > 0, "Seeded fractional chance exercises both successful and failed entries")
	# Eligibility at entry gates rolls, including the per-type disable switch.
	var gated := controlled_enemy(level, template, point)
	player.position = hq.position + Vector2(0, 270)
	var before_gated: int = gated._target_rng.state
	gated.refresh_target()
	check.call(gated.target == hq.health and gated._target_rng.state == before_gated, "Entry outside building leash consumes no probability roll")
	player.position = outside
	gated.refresh_target()
	player.position = inside
	player.health.targetable = false
	gated.refresh_target()
	check.call(gated.target == hq.health and gated._target_rng.state == before_gated, "Entering Ghost cannot distract or consume a roll")
	player.health.targetable = true
	gated.refresh_target()
	check.call(gated.target == hq.health and gated._target_rng.state == before_gated, "Eligibility restored inside detection still requires a new physical entry")
	var disabled_data := template.duplicate(true) as EnemyData
	disabled_data.can_distract = false
	var disabled := controlled_enemy(level, disabled_data, point)
	disabled.refresh_target()
	check.call(disabled.target == hq.health and disabled.current_distraction_chance == 1.0, "Disabled distraction overrides even a guaranteed initial chance")
	var repeatable_data := template.duplicate(true) as EnemyData
	repeatable_data.distraction_decay_multiplier = 1.0
	var repeatable := controlled_enemy(level, repeatable_data, point)
	repeatable.refresh_target()
	player.position = outside
	repeatable.refresh_target()
	player.position = inside
	repeatable.refresh_target()
	check.call(repeatable.target == player.health and repeatable.current_distraction_chance == 1.0, "Multiplier one preserves the initial chance across successful reentries")
	level.queue_free()
	await tree.process_frame
