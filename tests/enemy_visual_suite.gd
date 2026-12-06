extends RefCounted


static func controlled(level: Node, data: EnemyData, point: Vector2) -> EnemyController:
	var enemy: EnemyController = level.spawn_enemy(data, point)
	enemy.set_physics_process(false)
	enemy.attack_controller.set_physics_process(false)
	enemy.visual.set_physics_process(false)
	return enemy


static func dummy(level: Node, point: Vector2) -> HealthComponent:
	var result := HealthComponent.new()
	result.configure(EntityState.new(), StatBlock.new({&"max_health": 1000.0}), HealthComponent.Team.ALLY, HealthComponent.Category.BUILDING)
	result.restore_full()
	result.position = point
	level.add_child(result)
	return result


static func run(tree: SceneTree, check: Callable) -> void:
	var shared := (load("res://data/enemies/walker.tres") as EnemyData).duplicate(true) as EnemyData
	for value: float in [-1.0, 0.0, INF, NAN]:
		shared.look_turn_speed = value
		check.call(not shared.validate().is_empty(), "Invalid look turn speed is rejected: %s" % value)
	shared.look_turn_speed = 18.0
	for value: float in [-1.0, INF, NAN]:
		shared.face_offset = value
		check.call(not shared.validate().is_empty(), "Invalid face offset is rejected: %s" % value)
	shared.face_offset = 0.0
	check.call(shared.validate().is_empty(), "Zero face offset is a valid presentation setting")
	shared.face_offset = 7.5
	ResourceSaver.save(shared, "user://c08_enemy.tres")
	var restored := ResourceLoader.load("user://c08_enemy.tres", "", ResourceLoader.CACHE_MODE_IGNORE) as EnemyData
	check.call(restored.look_turn_speed == 18.0 and restored.face_offset == 7.5, "Enemy look settings survive Resource serialization")
	var level := (load("res://scenes/test_level.tscn") as PackedScene).instantiate()
	level.combat_enabled = false
	tree.root.add_child(level)
	level.pause_controller.pause_on_focus_loss = false
	await tree.physics_frame
	await tree.process_frame
	level.player.position = Vector2(2200, 2200)
	var target := dummy(level, Vector2(600, 543))
	for kind: String in ["walker", "runner", "tank", "shooter"]:
		var data := load("res://data/enemies/%s.tres" % kind) as EnemyData
		var enemy := controlled(level, data, Vector2(500, 500))
		enemy.target = target
		enemy.visual._physics_process(0.01)
		check.call(enemy.look_direction != Vector2.UP and not enemy.look_direction.is_equal_approx(enemy.desired_look_direction()), "Look starts with a smooth partial turn: %s" % kind)
		enemy.visual._physics_process(0.3)
		check.call(enemy.look_direction.is_equal_approx(Vector2(100, 43).normalized()), "Arbitrary target angle is readable for %s" % kind)
		var geometry_unchanged: bool = enemy.rotation == 0 and enemy.health.rotation == 0
		for child: Node in enemy.get_children():
			if child is CollisionShape2D or child is HitboxComponent:
				geometry_unchanged = geometry_unchanged and child.rotation == 0
		check.call(geometry_unchanged and enemy.visual.rotation == 0, "Look leaves body, hitbox and HP overlay transforms unchanged: %s" % kind)
		enemy.free()
	var first := controlled(level, shared, Vector2(500, 500))
	var second := controlled(level, shared, Vector2(650, 500))
	first.target = target
	second.target = target
	first.visual._physics_process(0.3)
	check.call(second.look_direction == Vector2.UP and shared.look_turn_speed == 18.0 and shared.face_offset == 7.5, "Shared EnemyData keeps per-instance look state independent")
	first.look_direction = Vector2.from_angle(deg_to_rad(179))
	target.position = first.position + Vector2.from_angle(deg_to_rad(-179)) * 100
	first.visual._physics_process(deg_to_rad(1) / shared.look_turn_speed)
	check.call(absf(angle_difference(first.look_direction.angle(), PI)) < 0.0001, "Look crosses the full-turn boundary by the shortest smooth arc")
	var last: Vector2 = first.look_direction
	target.position = first.position
	first.visual._physics_process(1)
	check.call(first.look_direction.is_equal_approx(last), "Coincident target preserves the last valid look direction")
	first.target = null
	first.visual._physics_process(1)
	check.call(first.look_direction.is_equal_approx(last), "No target preserves the last valid look direction")
	first.free()
	second.free()
	target.free()
	await _movement(level, tree, check)
	await _attacks(level, tree, check)
	await _game_time(level, tree, check)
	level.queue_free()
	await tree.process_frame


static func _movement(level: Node, tree: SceneTree, check: Callable) -> void:
	var data := (load("res://data/enemies/walker.tres") as EnemyData).duplicate(true) as EnemyData
	data.can_distract = false
	var target := dummy(level, Vector2(1170, 1080))
	level.registry.register(target)
	var enemy := controlled(level, data, Vector2(770, 1080))
	enemy.anchor = target
	enemy.target = target
	await tree.physics_frame
	enemy._physics_process(0.016)
	enemy.visual._physics_process(0.3)
	check.call(enemy._path.size() > 2 and absf(enemy.velocity.y) > 1 and enemy.look_direction.is_equal_approx(enemy.position.direction_to(target.position)), "Ground enemy looks at its target while its path diverts around a rock")
	enemy.free()
	target.free()
	target = dummy(level, Vector2(500, 600))
	level.registry.register(target)
	enemy = controlled(level, data, Vector2(500, 500))
	var neighbor := controlled(level, data, Vector2(515, 500))
	enemy.target = target
	enemy.anchor = target
	var impulse := DamageEvent.new(0, HealthComponent.Team.ALLY)
	impulse.knockback = Vector2(600, 0)
	enemy.health.receive(impulse)
	await tree.physics_frame
	enemy._physics_process(0.016)
	enemy.visual._physics_process(0.3)
	check.call(enemy.velocity.x > 0 and enemy.look_direction.is_equal_approx(enemy.position.direction_to(target.position)), "Separation and damage knockback do not turn attention away from the target")
	enemy.free()
	neighbor.free()
	target.free()


static func _attacks(level: Node, tree: SceneTree, check: Callable) -> void:
	var hq := level.get_node("Map/Objects/Hq") as BuildingSlot
	var player: PlayerController = level.player
	var data := (load("res://data/enemies/walker.tres") as EnemyData).duplicate(true) as EnemyData
	data.attack.windup = 0.4
	data.attack.recovery = 0.3
	var enemy := controlled(level, data, hq.position + Vector2(0, 110))
	enemy.refresh_target()
	enemy.attack_controller._physics_process(0.01)
	check.call(enemy.attack_controller.phase() == EnemyAttack.Phase.WINDUP and enemy.attack_controller.saved_target() == hq.health, "Attack exposes its windup phase and saved building target")
	player.position = enemy.position + Vector2(90, 0)
	enemy.refresh_target()
	enemy.visual._physics_process(0.3)
	check.call(enemy.target == player.health and enemy.current_distraction_chance == 0.5 and enemy.look_direction.is_equal_approx(Vector2.UP), "Distraction changes AI immediately while windup keeps looking at the building")
	var rng_state: int = enemy._target_rng.state
	var hp_before: float = hq.health.state.health
	var hit := DamageEvent.new(1, HealthComponent.Team.ALLY)
	hit.knockback = Vector2(50, 0)
	enemy.health.receive(hit)
	check.call(enemy.attack_controller.phase() == EnemyAttack.Phase.WINDUP and enemy.attack_controller.saved_target() == hq.health, "Damage and knockback preserve the started windup and its target")
	enemy.attack_controller._physics_process(0.4)
	check.call(hq.health.state.health == hp_before - data.attack.damage and player.state.health == 100, "Started melee hits its saved building after distraction")
	player.position += Vector2(0, 40)
	enemy.visual._physics_process(0.1)
	check.call(enemy.attack_controller.phase() == EnemyAttack.Phase.RECOVERY and enemy.look_direction.is_equal_approx(Vector2.UP), "Recovery holds the executed attack direction")
	enemy.attack_controller._physics_process(0.31)
	enemy.visual._physics_process(0.3)
	enemy.refresh_target()
	check.call(enemy.look_direction.is_equal_approx(enemy.position.direction_to(player.position)) and enemy._target_rng.state == rng_state, "After recovery look follows the AI target without another distraction roll")
	enemy.free()
	player.position = Vector2(2200, 2200)
	var shooter_data := (load("res://data/enemies/shooter.tres") as EnemyData).duplicate(true) as EnemyData
	shooter_data.attack.windup = 0.4
	shooter_data.attack.recovery = 0.3
	var target := dummy(level, Vector2(600, 500))
	var shooter := controlled(level, shooter_data, Vector2(500, 500))
	shooter.target = target
	shooter.attack_controller._physics_process(0.01)
	target.position = Vector2(560, 580)
	shooter.attack_controller._physics_process(0.2)
	shooter.visual._physics_process(0.3)
	check.call(shooter.look_direction.is_equal_approx(Vector2(60, 80).normalized()), "Stationary shooter tracks a moving saved target through windup")
	shooter.attack_controller._physics_process(0.21)
	var bullet := level.projectiles.get_child(-1) as Projectile
	check.call(bullet.direction.is_equal_approx(shooter.desired_look_direction()) and bullet.direction.is_equal_approx(Vector2(60, 80).normalized()), "Projectile execution and desired look use the same attack direction")
	target.position = Vector2(500, 400)
	shooter.visual._physics_process(0.3)
	check.call(shooter.look_direction.is_equal_approx(bullet.direction), "Recovery keeps the shot direction even when the target moves")
	target.free()
	check.call(is_instance_valid(bullet) and shooter.attack_controller.saved_target() == null, "Deleting a target after execution keeps the independent projectile")
	bullet.free()
	shooter.free()
	# Every lost target finishes windup and recovery, with no hit or projectile.
	for kind: String in ["walker", "shooter"]:
		for loss: String in ["death", "free", "range", "ghost", "los"]:
			var fixture := (load("res://data/enemies/%s.tres" % kind) as EnemyData).duplicate(true) as EnemyData
			fixture.attack.windup = 0.4
			fixture.attack.recovery = 0.3
			fixture.attack.requires_line_of_sight = true
			var actor := controlled(level, fixture, Vector2(1070, 900))
			var victim := dummy(level, Vector2(1070, 950))
			actor.target = victim
			actor.attack_controller._physics_process(0.01)
			actor.visual._physics_process(0.3)
			var saved_direction: Vector2 = actor.look_direction
			if loss == "death":
				victim.receive(DamageEvent.new(10000, HealthComponent.Team.ENEMY))
			elif loss == "free":
				victim.free()
			elif loss == "range":
				victim.position = Vector2(2200, 2200)
			elif loss == "ghost":
				victim.targetable = false
			else:
				actor.position = Vector2(850, 1080)
				victim.position = Vector2(1070, 1080)
				actor.data.attack.attack_range = 300
			actor.attack_controller._physics_process(0.1)
			if loss == "range":
				victim.position = actor.position + Vector2(0, 50)
			actor.attack_controller._physics_process(0.31)
			actor.visual._physics_process(0.3)
			check.call(actor.attack_controller.phase() == EnemyAttack.Phase.RECOVERY and level.projectiles.get_child_count() == 0 and (not is_instance_valid(victim) or victim.state.health in [0.0, 1000.0]), "Lost %s target completes %s without damage or a projectile" % [loss, kind])
			if loss == "free":
				check.call(actor.look_direction.is_equal_approx(saved_direction), "Freed saved target preserves the last attack direction safely")
			actor.attack_controller._physics_process(0.31)
			check.call(not actor.attack_controller.busy(), "Cancelled %s/%s exits recovery" % [kind, loss])
			actor.refresh_target()
			actor.free()
			if is_instance_valid(victim):
				victim.free()
	# A real Ghost transition invalidates an already started player attack.
	player.position = Vector2(600, 500)
	enemy = controlled(level, data, Vector2(550, 500))
	enemy.target = player.health
	enemy.attack_controller._physics_process(0.01)
	player.health.receive(DamageEvent.new(1000, HealthComponent.Team.ENEMY))
	enemy.attack_controller._physics_process(0.41)
	check.call(player.life_state == PlayerController.LifeState.GHOST and enemy.attack_controller.phase() == EnemyAttack.Phase.RECOVERY and player.state.health == 0, "Real Ghost transition cancels the saved player hit and retains recovery")
	enemy.free()
	await tree.physics_frame


static func _game_time(level: Node, tree: SceneTree, check: Callable) -> void:
	var data := (load("res://data/enemies/shooter.tres") as EnemyData).duplicate(true) as EnemyData
	data.look_turn_speed = 1.0
	data.attack.windup = 10
	var enemy := controlled(level, data, Vector2(500, 500))
	var target := dummy(level, Vector2(600, 500))
	enemy.target = target
	enemy.attack_controller._physics_process(0.01)
	enemy.attack_controller.set_physics_process(true)
	enemy.visual.set_physics_process(true)
	for reason: StringName in [&"pause", &"level_up"]:
		var direction: Vector2 = enemy.look_direction
		var windup: float = enemy.attack_controller.windup_remaining
		level.pause_controller.set_reason(reason, true)
		await tree.create_timer(0.08, true).timeout
		check.call(enemy.look_direction == direction and enemy.attack_controller.windup_remaining == windup, "Look and attack freeze together for %s" % reason)
		level.pause_controller.set_reason(reason, false)
	# Same physics frames at two time scales: angular advance and windup agree.
	var angles: Array[float] = []
	var times: Array[float] = []
	for scale: float in [0.5, 2.0]:
		Engine.time_scale = scale
		# Begin at a tick already calculated with the new time scale.
		await tree.physics_frame
		enemy.look_direction = Vector2.UP
		enemy.attack_controller.windup_remaining = 10
		for frame: int in 6:
			await tree.physics_frame
		angles.append(angle_difference(-PI / 2, enemy.look_direction.angle()))
		times.append(10 - enemy.attack_controller.windup_remaining)
	Engine.time_scale = 1
	check.call(is_equal_approx(angles[0], times[0]) and is_equal_approx(angles[1], times[1]) and absf(angles[1] / angles[0] - 4) < 0.01, "Look and attack share scaled physics time at 0.5x and 2x")
	enemy.simulation_enabled = false
	var frozen_direction: Vector2 = enemy.look_direction
	var frozen_windup: float = enemy.attack_controller.windup_remaining
	for frame: int in 4:
		await tree.physics_frame
	check.call(enemy.look_direction == frozen_direction and enemy.attack_controller.windup_remaining == frozen_windup, "Stopping simulation freezes both look and attack")
	enemy.simulation_enabled = true
	level.progression_ui_enabled = true
	level.experience.add_experience(10)
	await tree.create_timer(0.08, true).timeout
	check.call(tree.paused and enemy.look_direction == frozen_direction and enemy.attack_controller.windup_remaining == frozen_windup, "Actual Level Up modal freezes look and attack")
	level.get_node("HUD/Layout/LevelUp/Center/Panel/Content/Actions/Skip").pressed.emit()
	check.call(not tree.paused, "Resolving Level Up resumes the world")
	var hq := level.get_node("Map/Objects/Hq") as BuildingSlot
	hq.health.receive(DamageEvent.new(10000, HealthComponent.Team.ENEMY))
	for frame: int in 4:
		await tree.physics_frame
	check.call(level.defeated and enemy.look_direction == frozen_direction and enemy.attack_controller.windup_remaining == frozen_windup, "HQ defeat stops look and combat together")
	target.free()
