extends RefCounted


static func stationary_enemy(level: Node, path: String, point: Vector2) -> EnemyController:
	var enemy: EnemyController = level.spawn_enemy(load(path), point)
	enemy.simulation_enabled = false
	return enemy


static func run(tree: SceneTree, check: Callable) -> void:
	var level := (load("res://scenes/test_level.tscn") as PackedScene).instantiate()
	level.combat_enabled = false
	level.progression_ui_enabled = false
	tree.root.add_child(level)
	await tree.physics_frame
	await tree.process_frame
	var player: PlayerController = level.player
	var weapon: AutoWeapon = level.weapon
	weapon.set_physics_process(false)
	weapon.enabled = true
	weapon._physics_process(10)
	check.call(weapon.shot_count == 0 and weapon.cooldown_remaining == 0, "No target consumes neither a shot nor cooldown")
	var near_enemy := stationary_enemy(level, "res://data/enemies/tank.tres", player.position + Vector2(180, 0))
	var far_enemy := stationary_enemy(level, "res://data/enemies/tank.tres", player.position + Vector2(300, 0))
	level.registry._reindex()
	var shots: Array[Projectile] = []
	weapon.fired.connect(func(projectile: Projectile) -> void: shots.append(projectile))
	player.step_movement(Vector2.LEFT, 0.1)
	weapon._physics_process(0)
	check.call(weapon.shot_count == 1 and player.weapon_direction.x > 0, "Pistol selects the nearest enemy independently of player movement")
	check.call(shots[0].global_position == player.get_node("WeaponPivot/Muzzle").global_position, "Projectile starts at the configured weapon muzzle")
	weapon._physics_process(0.1)
	check.call(weapon.shot_count == 1, "Pistol observes cooldown between activations")
	weapon._physics_process(20)
	check.call(weapon.shot_count == 2, "A long elapsed interval produces one ready activation rather than queued volleys")
	player.stats.set_source(&"test_damage", [StatModifier.new(&"damage", 100)])
	weapon._physics_process(1.0)
	check.call(shots[0].event.damage == 10 and shots[2].event.damage == 110, "Existing projectile keeps its snapshot; a new projectile uses updated stats")
	player.reset_input()
	player.health.receive(DamageEvent.new(1000, HealthComponent.Team.ENEMY))
	var count: int = weapon.shot_count
	weapon._physics_process(2)
	check.call(weapon.shot_count == count and weapon.cooldown_remaining == 0, "Ghost stops new shots while cooldown continues")
	check.call(is_instance_valid(shots[0]) and not shots[0].is_queued_for_deletion(), "Ghost does not remove independent projectiles already fired")
	for frame: int in 35:
		await tree.physics_frame
	check.call(near_enemy.health.state.health < 300 and far_enemy.health.state.health == 300, "Real projectile collision damages the nearest enemy")
	for projectile: Node in level.projectiles.get_children():
		projectile.queue_free()
	await tree.process_frame
	# Sweep through two targets and stop before a third with Pierce = 1.
	var targets: Array[EnemyController] = []
	for x: float in [720.0, 800.0, 880.0]:
		targets.append(stationary_enemy(level, "res://data/enemies/walker.tres", Vector2(x, 600)))
	await tree.physics_frame
	var piercing := Projectile.new()
	piercing.position = Vector2(600, 600)
	piercing.speed = 2000
	piercing.event = DamageEvent.new(7, HealthComponent.Team.ALLY)
	piercing.remaining_pierce = 1
	level.projectiles.add_child(piercing)
	for frame: int in 20:
		await tree.physics_frame
	check.call(targets[0].health.state.health == 33 and targets[1].health.state.health == 33 and targets[2].health.state.health == 40, "Pierce counts additional targets and prevents duplicate hits")
	var expires := Projectile.new()
	expires.position = Vector2(300, 1900)
	expires.direction = Vector2.UP
	expires.speed = 50
	expires.remaining_lifetime = 0.02
	expires.event = DamageEvent.new(1, HealthComponent.Team.ALLY)
	level.projectiles.add_child(expires)
	expires.set_physics_process(false)
	expires._physics_process(0.1)
	check.call(expires.is_queued_for_deletion() and is_equal_approx(expires.position.y, 1899), "Projectile lifetime bounds travel and disposes expired objects")
	var hq := level.get_node("Map/Objects/Hq") as BuildingSlot
	var behind_hq := stationary_enemy(level, "res://data/enemies/tank.tres", Vector2(1280, 1040))
	await tree.physics_frame
	var friendly := Projectile.new()
	friendly.position = Vector2(1280, 1350)
	friendly.direction = Vector2.UP
	friendly.speed = 2000
	friendly.event = DamageEvent.new(10, HealthComponent.Team.ALLY)
	level.projectiles.add_child(friendly)
	for frame: int in 20:
		await tree.physics_frame
	check.call(hq.health.state.health == 1500 and behind_hq.health.state.health == 290, "Allied projectile passes through friendly buildings without damaging them (HQ %s / enemy %s)" % [hq.health.state.health, behind_hq.health.state.health])
	var behind_rock := stationary_enemy(level, "res://data/enemies/tank.tres", Vector2(1100, 1080))
	await tree.physics_frame
	var blocked := Projectile.new()
	blocked.position = Vector2(800, 1080)
	blocked.speed = 2000
	blocked.event = DamageEvent.new(10, HealthComponent.Team.ALLY)
	level.projectiles.add_child(blocked)
	for frame: int in 20:
		await tree.physics_frame
	check.call(behind_rock.health.state.health == 300, "Physical terrain stops allied projectiles")
	check.call(level.get_node("HUD/Layout/Footer/Content/Debug").visible == OS.is_debug_build(), "Sandbox controls are available only in a debug build")
	player.try_revive()
	player.stats.remove_source(&"test_damage")
	var diagonal := stationary_enemy(level, "res://data/enemies/tank.tres", player.position + Vector2(-100, -100))
	level.registry._reindex()
	weapon.cooldown_remaining = 0
	weapon._physics_process(0)
	for frame: int in 25:
		await tree.physics_frame
	check.call(diagonal.health.state.health == 290, "A diagonal shot aims from the muzzle and still hits a small target")
	level.queue_free()
	await tree.process_frame
	await _projectile_target_checks(tree, check)


static func _projectile_target(fixture: Node2D, registry: TargetRegistry, point: Vector2, shape: CircleShape2D) -> HealthComponent:
	var target := HealthComponent.new()
	var state := EntityState.new()
	state.health = 40
	target.configure(state, StatBlock.new({&"max_health": 40}), HealthComponent.Team.ENEMY, HealthComponent.Category.ENEMY)
	target.position = point
	target.add_child(HitboxComponent.create(target, shape, 16))
	fixture.add_child(target)
	registry.register(target)
	return target


static func _projectile_target_checks(tree: SceneTree, check: Callable) -> void:
	var fixture := Node2D.new()
	tree.root.add_child(fixture)
	var registry := TargetRegistry.new()
	fixture.add_child(registry)
	var shape := CircleShape2D.new()
	shape.radius = 8
	var ignored := _projectile_target(fixture, registry, Vector2(60, 0), shape)
	var first := _projectile_target(fixture, registry, Vector2(100, 0), shape)
	var second := _projectile_target(fixture, registry, Vector2(220, 0), shape)
	var ignored_bounce := _projectile_target(fixture, registry, Vector2(205, -20), shape)
	var ricochet := _projectile_target(fixture, registry, Vector2(220, -100), shape)
	var duplicate := HitboxComponent.create(first, shape, 16)
	duplicate.position = Vector2(30, 0)
	first.add_child(duplicate)
	var filter := func(target: HealthComponent) -> bool: return target != ignored and target != ignored_bounce
	await tree.physics_frame

	var homing := Projectile.new()
	homing.event = DamageEvent.new(7, HealthComponent.Team.ALLY)
	homing.registry = registry
	homing.bounce_range = 300
	homing.homing_strength = 1
	homing.homing_target = ricochet
	homing.target_filter = filter
	homing.speed = 20
	fixture.add_child(homing)
	homing.set_physics_process(false)
	homing._physics_process(0.1)
	check.call(is_equal_approx(homing.direction.angle(), -0.1), "Homing rotates toward the original target at the configured rate")
	ricochet.targetable = false
	homing._physics_process(0.1)
	check.call(homing.homing_target == first and homing.direction.angle() > -0.1, "Homing replaces an unavailable target with the nearest allowed enemy")
	homing.queue_free()
	ricochet.targetable = true
	registry._reindex()

	var piercing := Projectile.new()
	piercing.event = DamageEvent.new(7, HealthComponent.Team.ALLY)
	piercing.registry = registry
	piercing.bounce_range = 300
	piercing.remaining_pierce = 1
	piercing.remaining_bounces = 1
	piercing.target_filter = filter
	piercing.speed = 1200
	fixture.add_child(piercing)
	piercing.set_physics_process(false)
	piercing._physics_process(0.35)
	check.call(first.state.health == 33 and second.state.health == 33 and ricochet.state.health == 33, "Piercing and ricochet damage three distinct receivers even when one has two hitboxes")
	check.call(ignored.state.health == 40 and ignored_bounce.state.health == 40, "The projectile filter excludes targets from direct hits and ricochet selection")
	check.call(piercing.homing_target == ricochet and piercing.direction.y < -0.9 and piercing.remaining_bounces == 0, "Ricochet updates the projectile heading and homing target")
	fixture.queue_free()
	await tree.process_frame
