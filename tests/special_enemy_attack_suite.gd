extends RefCounted

const BASIC_ATTACK_TEST := preload("res://tests/enemy_attack_suite.gd")


static func run(tree: SceneTree, check: Callable) -> void:
	var level := (load("res://scenes/test_level.tscn") as PackedScene).instantiate()
	level.combat_enabled = false
	level.progression_ui_enabled = false
	tree.root.add_child(level)
	level.player.position = Vector2(2200, 2200)
	await _area(tree, level, check)
	await _suicide(tree, level, check)
	await _charge(tree, level, check)
	await _ranged_parameters(tree, level, check)
	await _charge_distance(tree, level, check)
	_validate_parameters(check)
	var menu := level.get_node("HUD/Layout/Footer/Content/Debug/Enemies/More") as MenuButton
	var popup := menu.get_popup()
	check.call(popup.item_count == 3, "Sandbox offers the three new enemy archetypes")
	for item: int in popup.item_count:
		var before: int = level.spawn_count
		popup.id_pressed.emit(popup.get_item_id(item))
		check.call(level.spawn_count == before + 1, "Sandbox spawns the selected enemy: %s" % popup.get_item_text(item))
	level.queue_free()
	await tree.process_frame


static func _target(level: Node, point: Vector2, team: HealthComponent.Team = HealthComponent.Team.ALLY) -> HealthComponent:
	var target := HealthComponent.new()
	var data := load("res://data/enemies/walker.tres") as EnemyData
	var state := EntityState.new(data)
	state.health = 100
	target.configure(state, StatBlock.new({&"max_health": 100.0}), team, HealthComponent.Category.BUILDING)
	target.position = point
	target.target_radius = 12
	level.get_node("Map/Objects").add_child(target)
	level.registry.register(target)
	return target


static func _wall(level: Node, point: Vector2, size: Vector2) -> void:
	var wall := StaticBody2D.new()
	wall.position = point
	wall.collision_layer = 1
	wall.collision_mask = 0
	var collider := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = size
	collider.shape = shape
	wall.add_child(collider)
	level.get_node("Map/Objects").add_child(wall)


static func _area(tree: SceneTree, level: Node, check: Callable) -> void:
	var origin := Vector2(500, 500)
	_wall(level, origin + Vector2(53, 0), Vector2(16, 50))
	var building := _target(level, origin + Vector2(-60, 0))
	var edge := _target(level, origin + Vector2(0, 110))
	var outside := _target(level, origin + Vector2(0, 113))
	var occluded := _target(level, origin + Vector2(90, 0))
	var friendly := _target(level, origin + Vector2(-25, 30), HealthComponent.Team.ENEMY)
	var guard := BASIC_ATTACK_TEST.controlled_enemy(level, "res://data/enemies/area_guard.tres", origin)
	guard.data.can_attack_player = false
	var player: PlayerController = level.player
	var player_position := player.position
	player.position = origin + Vector2(-25, -30)
	await tree.physics_frame
	await tree.physics_frame
	var attack := guard.attack_controller
	var config := guard.data.attack
	guard.target = outside
	attack._physics_process(0.01)
	check.call(attack.phase() == EnemyAttack.Phase.IDLE, "Area does not wind up for a target outside the actual hit radius")
	guard.target = building
	attack._physics_process(0.01)
	attack._physics_process(config.windup / 2)
	check.call(attack.phase() == EnemyAttack.Phase.WINDUP and building.state.health == 100 and edge.state.health == 100, "Area telegraphs without damaging buildings during windup")
	tree.paused = true
	attack._physics_process(config.windup)
	tree.paused = false
	check.call(attack.phase() == EnemyAttack.Phase.WINDUP and guard.attack_controller.cooldown_remaining > config.windup and building.state.health == 100, "Area windup and cooldown stop while paused")
	attack._physics_process(config.windup / 2 + 0.01)
	check.call(building.state.health == 100 - config.damage and edge.state.health == building.state.health and attack.phase() == EnemyAttack.Phase.RECOVERY, "Area hits multiple buildings once and includes the target radius")
	check.call(outside.state.health == 100 and occluded.state.health == 100 and friendly.state.health == 100 and player.state.health == 100, "Area respects radius, terrain line of sight, team and category")
	attack._physics_process(config.recovery + 0.01)
	check.call(attack.phase() == EnemyAttack.Phase.IDLE and attack.cooldown_remaining > 0 and building.state.health == 100 - config.damage, "Area recovery ends before cooldown allows a repeat attack")
	attack._physics_process(attack.cooldown_remaining + 0.01)
	attack._physics_process(config.windup + 0.01)
	check.call(building.state.health == 100 - 2 * config.damage and edge.state.health == building.state.health, "Area can hit the same buildings again after cooldown")
	player.position = player_position


static func _suicide(tree: SceneTree, level: Node, check: Callable) -> void:
	var origin := Vector2(500, 850)
	var building := _target(level, origin + Vector2(60, 0))
	var second := _target(level, origin + Vector2(0, 80))
	var outside := _target(level, origin + Vector2(0, -115))
	var bomber := BASIC_ATTACK_TEST.controlled_enemy(level, "res://data/enemies/bomber.tres", origin)
	bomber.data.loot = bomber.data.loot.duplicate() as LootTable
	bomber.data.loot.experience_chance = 1
	var loot: LootManager = level.loot
	var starting_xp := loot.available_xp
	var starting_kills: int = level.kills
	var experience_drop := bomber.data.loot.experience_amount
	var deaths: Array[DamageEvent] = []
	bomber.defeated.connect(func(_enemy: EnemyController, event: DamageEvent) -> void: deaths.append(event))
	bomber.target = building
	var attack := bomber.attack_controller
	var config := bomber.data.attack
	attack._physics_process(0.01)
	# Send a normal combat hit through HealthComponent and the enemy knockback signal.
	var interrupt_hit := DamageEvent.new(0, HealthComponent.Team.ALLY)
	interrupt_hit.knockback = Vector2.LEFT * 100
	bomber.health.receive(interrupt_hit)
	attack._physics_process(config.windup + 0.01)
	check.call(attack.phase() == EnemyAttack.Phase.IDLE and bomber.health.is_alive() and deaths.is_empty() and building.state.health == 100 and second.state.health == 100, "Knockback interrupts Suicide without explosion or self-destruction")
	attack._physics_process(attack.cooldown_remaining + 0.01)
	attack._physics_process(config.windup / 2)
	check.call(attack.phase() == EnemyAttack.Phase.WINDUP and bomber.health.is_alive() and building.state.health == 100, "Suicide remains harmless halfway through a fresh windup")
	attack._physics_process(config.windup / 2 + 0.01)
	attack._physics_process(config.cooldown)
	check.call(building.state.health == 100 - config.damage and second.state.health == building.state.health and outside.state.health == 100, "Suicide blast damages all in-range allied targets once")
	check.call(deaths.size() == 1 and deaths[0].source_instance_id == bomber.health.get_instance_id() and not bomber.health.is_alive() and not bomber.health.targetable, "Suicide emits one death with its attack source and becomes untargetable")
	check.call(level.kills == starting_kills and loot.available_xp == starting_xp + experience_drop, "Suicide drops normal loot without crediting the player with a kill")
	await tree.process_frame
	check.call(not is_instance_valid(bomber), "Suicide removes the enemy through normal death cleanup")
	var killed_bomber := BASIC_ATTACK_TEST.controlled_enemy(level, "res://data/enemies/bomber.tres", origin)
	killed_bomber.data.loot = killed_bomber.data.loot.duplicate() as LootTable
	killed_bomber.data.loot.experience_chance = 1
	killed_bomber.target = building
	killed_bomber.attack_controller._physics_process(0.01)
	check.call(killed_bomber.attack_controller.phase() == EnemyAttack.Phase.WINDUP, "The second bomber begins its windup before taking a lethal hit")
	killed_bomber.health.receive(DamageEvent.new(1000, HealthComponent.Team.ALLY))
	killed_bomber.attack_controller._physics_process(config.windup + 0.01)
	check.call(level.kills == starting_kills + 1 and loot.available_xp == starting_xp + 2 * experience_drop and building.state.health == 100 - config.damage and second.state.health == building.state.health, "Killing a bomber during windup credits one kill and drops loot without a blast")


static func _charge(tree: SceneTree, level: Node, check: Callable) -> void:
	var origin := Vector2(500, 1200)
	_wall(level, origin + Vector2(185, 0), Vector2(16, 130))
	var aim := _target(level, origin + Vector2(240, 0))
	var first := _target(level, origin + Vector2(55, 0))
	var second := _target(level, origin + Vector2(147, 0))
	var outside := _target(level, origin + Vector2(65, 38))
	var beyond_wall := _target(level, origin + Vector2(215, 0))
	var friendly := _target(level, origin + Vector2(95, 0), HealthComponent.Team.ENEMY)
	var charger := BASIC_ATTACK_TEST.controlled_enemy(level, "res://data/enemies/charger.tres", origin)
	charger.data.attack = charger.data.attack.duplicate() as AttackData
	charger.data.attack.requires_line_of_sight = false
	charger.target = aim
	var attack := charger.attack_controller
	var config := charger.data.attack
	attack._physics_process(0.01)
	aim.position.y += 110
	attack._physics_process(config.windup / 2)
	check.call(attack.phase() == EnemyAttack.Phase.WINDUP and attack.attack_direction.is_equal_approx(Vector2.RIGHT) and charger.position == origin and first.state.health == 100, "Charge locks its aim when telegraphing, before movement or damage")
	attack._physics_process(config.windup / 2 + 0.01)
	check.call(attack.phase() == EnemyAttack.Phase.CHARGE and charger.position == origin, "Charge enters its dash phase after preparation")
	charger.set_physics_process(true)
	attack.set_physics_process(true)
	for step: int in 11:
		await tree.physics_frame
	var paused_position := charger.position
	var paused_duration := attack.charge_remaining
	tree.paused = true
	for step: int in 8:
		await tree.physics_frame
	check.call(attack.phase() == EnemyAttack.Phase.CHARGE and charger.position == paused_position and attack.charge_remaining == paused_duration and second.state.health == 100, "Pausing during Charge freezes movement, hits and remaining dash time")
	tree.paused = false
	for step: int in 35:
		await tree.physics_frame
		if attack.phase() != EnemyAttack.Phase.CHARGE:
			break
	charger.set_physics_process(false)
	attack.set_physics_process(false)
	check.call(first.state.health == 100 - config.damage and second.state.health == first.state.health, "Charge hits multiple targets along its physical path once each")
	check.call(outside.state.health == 100 and friendly.state.health == 100 and beyond_wall.state.health == 100, "Charge leaves off-path targets, its own team and targets beyond terrain unharmed")
	check.call(charger.position.x > origin.x + 145 and charger.position.x < origin.x + 185 and attack.phase() == EnemyAttack.Phase.RECOVERY and attack.cooldown_remaining > 0, "Charge stops at a wall and enters recovery with cooldown remaining")
	attack._physics_process(attack.cooldown_remaining + 0.01)
	attack._physics_process(config.windup + 0.01)
	check.call(attack.phase() == EnemyAttack.Phase.CHARGE, "Charge can start a new dash once recovery and cooldown finish")
	var hit := DamageEvent.new(0, HealthComponent.Team.ALLY)
	hit.knockback = Vector2.LEFT * 100
	charger.health.receive(hit)
	check.call(attack.phase() == EnemyAttack.Phase.RECOVERY and attack.charge_velocity(0.01) == Vector2.ZERO, "Knockback interrupts an active dash immediately")


static func _ranged_parameters(tree: SceneTree, level: Node, check: Callable) -> void:
	var origin := Vector2(500, 1550)
	var victim := _target(level, origin + Vector2(110, 0))
	var hitbox_shape := CircleShape2D.new()
	hitbox_shape.radius = victim.target_radius
	victim.add_child(HitboxComponent.create(victim, hitbox_shape, 32))
	var impulses: Array[Vector2] = []
	victim.knocked_back.connect(func(impulse: Vector2) -> void: impulses.append(impulse))
	var shooter := BASIC_ATTACK_TEST.controlled_enemy(level, "res://data/enemies/shooter.tres", origin)
	shooter.data.attack = shooter.data.attack.duplicate() as AttackData
	var config := shooter.data.attack
	config.projectile_count = 3
	config.spread_degrees = 60
	config.knockback = 75
	config.interruptible_by_knockback = false
	shooter.target = victim
	await tree.physics_frame
	var attack := shooter.attack_controller
	attack._physics_process(0.01)
	var hit := DamageEvent.new(0, HealthComponent.Team.ALLY)
	hit.knockback = Vector2.LEFT * 100
	shooter.health.receive(hit)
	check.call(attack.phase() == EnemyAttack.Phase.WINDUP, "An attack with knockback interruption disabled keeps its windup")
	attack._physics_process(config.windup + 0.01)
	var angles: Array[float] = []
	for projectile: Node in level.projectiles.get_children():
		if projectile is Projectile:
			angles.append(rad_to_deg(projectile.direction.angle()))
	angles.sort()
	check.call(angles.size() == 3 and is_equal_approx(angles[0], -30) and is_zero_approx(angles[1]) and is_equal_approx(angles[2], 30), "Ranged projectile count and spread produce a centered three-shot volley")
	for step: int in 40:
		await tree.physics_frame
	check.call(victim.state.health == 100 - config.damage and impulses.size() == 1 and impulses[0].is_equal_approx(Vector2.RIGHT * config.knockback), "A projectile applies its configured knockback in flight direction on impact")


static func _charge_distance(tree: SceneTree, level: Node, check: Callable) -> void:
	var origin := Vector2(500, 1850)
	var aim := _target(level, origin + Vector2(190, 0))
	var passed := _target(level, origin + Vector2(40, 0))
	var too_far := _target(level, origin + Vector2(105, 0))
	var charger := BASIC_ATTACK_TEST.controlled_enemy(level, "res://data/enemies/charger.tres", origin)
	charger.data.attack = charger.data.attack.duplicate() as AttackData
	var config := charger.data.attack
	config.charge_distance = 55
	charger.target = aim
	var attack := charger.attack_controller
	attack._physics_process(0.01)
	attack._physics_process(config.windup + 0.01)
	charger.set_physics_process(true)
	attack.set_physics_process(true)
	for step: int in 20:
		await tree.physics_frame
		if attack.phase() != EnemyAttack.Phase.CHARGE:
			break
	charger.set_physics_process(false)
	attack.set_physics_process(false)
	check.call(attack.phase() == EnemyAttack.Phase.RECOVERY and is_equal_approx(charger.position.x, origin.x + config.charge_distance), "An explicit charge distance caps actual dash travel between physics ticks")
	check.call(passed.state.health == 100 - config.damage and too_far.state.health == 100, "The configured dash distance limits the damage path")


static func _validate_parameters(check: Callable) -> void:
	var source := load("res://data/attacks/charge_dash.tres") as AttackData
	var invalid_values := {
		&"projectile_count": 0,
		&"spread_degrees": 361.0,
		&"knockback": -1.0,
		&"charge_distance": -1.0,
		&"windup": NAN,
		&"recovery": NAN,
		&"projectile_speed": NAN,
		&"projectile_lifetime": NAN,
		&"area_radius": NAN,
		&"charge_speed": NAN,
		&"charge_duration": NAN,
	}
	check.call(source.validate().is_empty(), "The authored Charge attack passes Inspector validation")
	for property: StringName in invalid_values:
		var config := source.duplicate() as AttackData
		config.set(property, invalid_values[property])
		check.call(not config.validate().is_empty(), "Attack validation rejects an invalid %s" % property)
	for property: StringName in [&"spread_degrees", &"knockback", &"charge_distance"]:
		var config := source.duplicate() as AttackData
		config.set(property, NAN)
		check.call(not config.validate().is_empty(), "Attack validation rejects a non-finite %s" % property)
