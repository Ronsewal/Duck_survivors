extends RefCounted

const TEST_LEVEL := preload("res://scenes/test_level.tscn")
const TANK := preload("res://data/enemies/tank.tres")
const PLAYER_POINT := Vector2(1280, 1600)
const TARGET_OFFSET := Vector2(180, 0)
const FLANK_OFFSET := Vector2(0, 64)


static func run(tree: SceneTree, check: Callable) -> void:
	var level := TEST_LEVEL.instantiate()
	level.combat_enabled = false
	level.progression_ui_enabled = false
	tree.root.add_child(level)
	var player: PlayerController = level.player
	var weapon: AutoWeapon = level.weapon
	player.set_physics_process(false)
	player.global_position = PLAYER_POINT
	weapon.set_physics_process(false)
	weapon.enabled = true
	var front: EnemyController = level.spawn_enemy(TANK, PLAYER_POINT + TARGET_OFFSET)
	var flank: EnemyController = level.spawn_enemy(TANK, PLAYER_POINT + TARGET_OFFSET + FLANK_OFFSET)
	check.call(front != null and flank != null, "Delivery fixtures spawn in the combat sandbox")
	if front != null and flank != null:
		front.simulation_enabled = false
		flank.simulation_enabled = false
		_test_area(weapon, front, flank, check)
		_test_trap(weapon, front, check)
		_test_mine(weapon, front, check)
		await _test_turret(tree, weapon, front, check)
		_test_beam_and_ghost(weapon, player, front, flank, check)
		await _test_day_transition(tree, level, weapon, player, flank, check)
	level.queue_free()
	await tree.process_frame


static func _test_area(weapon: AutoWeapon, front: EnemyController, flank: EnemyController, check: Callable) -> void:
	var ability := _ability(AbilityData.Delivery.AREA)
	var front_health := front.health.state.health
	var flank_health := flank.health.state.health
	var field := _cast(weapon, ability, check)
	if field == null:
		return
	check.call(front.health.state.health == front_health - 10 and flank.health.state.health == flank_health,
		"Area hits immediately inside its radius")
	field._physics_process(0.125)
	check.call(front.health.state.health == front_health - 10, "Area waits for its hit interval")
	field._physics_process(0.125)
	check.call(front.health.state.health == front_health - 20, "Area pulses when the hit interval elapses")
	field._physics_process(1.0)
	check.call(front.health.state.health == front_health - 30 and field.is_queued_for_deletion(),
		"Area catches up only on pulses before its configured duration ends")
	ability.levels[0].repeat_hits = false
	var once := _cast(weapon, ability, check)
	if once == null:
		return
	once._physics_process(1.0)
	check.call(front.health.state.health == front_health - 40 and once.is_queued_for_deletion(),
		"Area with repeat hits disabled damages a target once per cast")


static func _test_trap(weapon: AutoWeapon, front: EnemyController, check: Callable) -> void:
	var ability := _ability(AbilityData.Delivery.DEPLOYABLE)
	ability.levels[0].deployable_kind = AbilityLevelData.DeployableKind.TRAP
	var health := front.health.state.health
	var trap := _cast(weapon, ability, check)
	if trap == null:
		return
	trap._physics_process(0.125)
	check.call(front.health.state.health == health - 10 and not trap.is_queued_for_deletion(),
		"Trap stays deployed between damage pulses")
	trap._physics_process(0.125)
	check.call(front.health.state.health == health - 20, "Trap can hit the same target on the next interval")
	trap._physics_process(1.0)
	check.call(front.health.state.health == health - 30 and trap.is_queued_for_deletion(),
		"Trap stops pulsing when its lifetime expires")


static func _test_mine(weapon: AutoWeapon, front: EnemyController, check: Callable) -> void:
	var ability := _ability(AbilityData.Delivery.DEPLOYABLE, AbilityData.Targeting.SELF)
	var health := front.health.state.health
	var mine := _cast(weapon, ability, check)
	if mine == null:
		return
	mine._physics_process(0.125)
	check.call(front.health.state.health == health and not mine.is_queued_for_deletion(), "Mine arms with an empty trigger radius")
	front.global_position = PLAYER_POINT + Vector2(45, 0)
	weapon.registry._reindex()
	mine._physics_process(0.01)
	check.call(front.health.state.health == health - 10 and mine.is_queued_for_deletion(),
		"Mine detonates on entry before the regular hit interval")
	mine._physics_process(0.25)
	check.call(front.health.state.health == health - 10, "Mine cannot detonate twice")
	front.global_position = PLAYER_POINT + TARGET_OFFSET
	weapon.registry._reindex()
	var empty_mine := _cast(weapon, ability, check)
	if empty_mine == null:
		return
	empty_mine._physics_process(1.0)
	check.call(empty_mine.is_queued_for_deletion() and front.health.state.health == health - 10,
		"An untriggered mine expires without damaging enemies outside its radius")


static func _test_turret(tree: SceneTree, weapon: AutoWeapon, front: EnemyController, check: Callable) -> void:
	var ability := _ability(AbilityData.Delivery.DEPLOYABLE, AbilityData.Targeting.SELF)
	ability.levels[0].deployable_kind = AbilityLevelData.DeployableKind.TURRET
	ability.levels[0].area_radius = 100
	front.global_position = PLAYER_POINT + Vector2(80, 0)
	weapon.registry._reindex()
	# Let the PhysicsServer synchronize the moved hitbox before exercising a projectile ray.
	await tree.physics_frame
	var health := front.health.state.health
	var turret := _cast(weapon, ability, check)
	if turret != null:
		check.call(_step_projectiles(weapon) == 1 and front.health.state.health == health - 10,
			"Temporary turret fires a real projectile that damages its target")
		turret._physics_process(0.125)
		check.call(_step_projectiles(weapon) == 0, "Temporary turret waits for the next shot interval")
		turret._physics_process(0.125)
		check.call(_step_projectiles(weapon) == 1 and front.health.state.health == health - 20,
			"Temporary turret can shoot the same target again")
		turret._physics_process(1.0)
		check.call(_step_projectiles(weapon) == 1 and front.health.state.health == health - 30 and turret.is_queued_for_deletion(),
			"Temporary turret stops firing when its lifetime expires")
	front.global_position = PLAYER_POINT + TARGET_OFFSET
	weapon.registry._reindex()


static func _test_beam_and_ghost(weapon: AutoWeapon, player: PlayerController, front: EnemyController, flank: EnemyController, check: Callable) -> void:
	var ability := _ability(AbilityData.Delivery.BEAM)
	var front_health := front.health.state.health
	var flank_health := flank.health.state.health
	var expired := _cast(weapon, ability, check)
	if expired == null:
		return
	expired._physics_process(1.0)
	check.call(front.health.state.health == front_health - 30 and expired.is_queued_for_deletion(),
		"Timed beam applies its pulses only until the configured duration ends")
	front_health = front.health.state.health
	var beam := _cast(weapon, ability, check)
	if beam == null:
		return
	check.call(beam.global_position.is_equal_approx(weapon.muzzle.global_position)
		and front.health.state.health == front_health - 10 and flank.health.state.health == flank_health,
		"Beam starts at the muzzle and hits along its width and length")
	player.global_position += FLANK_OFFSET
	beam._physics_process(0.125)
	check.call(beam.global_position.is_equal_approx(weapon.muzzle.global_position) and flank.health.state.health == flank_health,
		"Beam follows the moving muzzle between damage pulses")
	beam._physics_process(0.125)
	check.call(front.health.state.health == front_health - 10 and flank.health.state.health == flank_health - 10,
		"The next beam pulse uses its updated world position")
	var trap_ability := _ability(AbilityData.Delivery.DEPLOYABLE)
	trap_ability.levels[0].deployable_kind = AbilityLevelData.DeployableKind.TRAP
	var trap := _cast(weapon, trap_ability, check)
	if trap == null:
		return
	var area := _cast(weapon, _ability(AbilityData.Delivery.AREA), check)
	if area == null:
		return
	flank_health = flank.health.state.health
	var attacks := weapon.shot_count
	player.health.self_destruct(DamageEvent.new(0, HealthComponent.Team.ENEMY))
	beam._physics_process(0.25)
	trap._physics_process(0.25)
	area._physics_process(0.25)
	weapon._physics_process(1.0)
	check.call(player.life_state == PlayerController.LifeState.GHOST and beam.is_queued_for_deletion() and not beam.visible,
		"Entering Ghost immediately cuts the beam and hides its visual")
	check.call(front.health.state.health == front_health - 10 and flank.health.state.health == flank_health - 20
		and not trap.is_queued_for_deletion() and not area.is_queued_for_deletion() and weapon.shot_count == attacks,
		"Ghost allows existing traps and areas to pulse while preventing beam damage and new attacks")


static func _test_day_transition(tree: SceneTree, level: Node, weapon: AutoWeapon, player: PlayerController, flank: EnemyController, check: Callable) -> void:
	check.call(player.try_revive(), "Player revives before the day transition check")
	var mine := _cast(weapon, _ability(AbilityData.Delivery.DEPLOYABLE, AbilityData.Targeting.SELF), check)
	if mine == null:
		return
	var pending_fields: Array[AbilityField] = []
	for node: Node in weapon.projectile_parent.get_children():
		if node is AbilityField and not node.is_queued_for_deletion():
			pending_fields.append(node)
	check.call(pending_fields.size() == 3, "Area, trap and mine are still active before Day")
	level.combat_enabled = true
	var entered_day: bool = level.construction.set_phase(ConstructionService.Phase.DAY)
	var health := flank.health.state.health
	for field: AbilityField in pending_fields:
		check.call(field.is_queued_for_deletion() and not field.visible, "Day immediately retires and hides an existing ability field")
		field._physics_process(0.25)
	var attacks := weapon.shot_count
	weapon._physics_process(1.0)
	check.call(entered_day and not weapon.enabled and weapon.shot_count == attacks and flank.health.state.health == health,
		"Entering Day stops existing field damage and prevents new attacks by a living player")
	await tree.process_frame
	check.call(weapon.projectile_parent.get_children().all(func(node: Node) -> bool: return not node is AbilityField),
		"Day removes the ability fields from the scene tree")


static func _ability(delivery: AbilityData.Delivery, targeting: AbilityData.Targeting = AbilityData.Targeting.NEAREST) -> AbilityData:
	var ability := AbilityData.new()
	ability.id = &"delivery_fixture"
	ability.delivery = delivery
	ability.targeting = targeting
	var values := AbilityLevelData.new()
	values.area_radius = 24
	values.duration = 0.75
	values.lifetime = 0.75
	values.hit_interval = 0.25
	ability.levels = [values]
	return ability


static func _cast(weapon: AutoWeapon, ability: AbilityData, check: Callable) -> AbilityField:
	var index := weapon.projectile_parent.get_child_count()
	weapon.ability = ability
	weapon.cooldown_remaining = 0.0
	weapon._physics_process(0.0)
	if weapon.projectile_parent.get_child_count() <= index:
		check.call(false, "Weapon creates an ability field through its attack cycle")
		return null
	var field := weapon.projectile_parent.get_child(index) as AbilityField
	check.call(field != null, "Weapon creates an ability field through its attack cycle")
	if field != null:
		field.set_physics_process(false)
	return field


static func _step_projectiles(weapon: AutoWeapon) -> int:
	var count := 0
	for node: Node in weapon.projectile_parent.get_children():
		if node is Projectile and not node.is_queued_for_deletion():
			node.set_physics_process(false)
			node._physics_process(0.25)
			count += 1
	return count
