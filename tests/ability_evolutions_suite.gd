extends RefCounted

const TEST_LEVEL := preload("res://scenes/test_level.tscn")
const WALKER := preload("res://data/enemies/walker.tres")
const BOSS := preload("res://data/enemies/boss.tres")
const CENTER := Vector2(1280, 1600)
const BASES := [&"chain_lightning", &"blade_orbit", &"laser_beam", &"landmine", &"dragon_breath"]
const EVOLUTIONS := [&"storm_net", &"steel_tide", &"scanning_beam", &"gravity_mine", &"ancient_dragon_breath"]


static func run(tree: SceneTree, check: Callable) -> void:
	for effects_enabled: bool in [true, false]:
		var settings := LocaleSettings.initialize(tree)
		var saved := settings.enabled(LocaleSettings.EFFECTS)
		settings.set_preference(LocaleSettings.EFFECTS, effects_enabled)
		var level := TEST_LEVEL.instantiate()
		level.combat_enabled = false
		level.progression_ui_enabled = false
		tree.root.add_child(level)
		level.pause_controller.pause_on_focus_loss = false
		level.player.set_physics_process(false)
		level.player.global_position = CENTER
		if effects_enabled:
			_test_progression(level, check)
		await _test_chain(tree, level, check)
		await _test_orbit(tree, level, check)
		await _test_beam(tree, level, check)
		await _test_mines(tree, level, check)
		await _test_breath(tree, level, check)
		_test_lifecycle(level, check)
		level.queue_free()
		await tree.process_frame
		settings.set_preference(LocaleSettings.EFFECTS, saved)


static func _test_progression(level: Node2D, check: Callable) -> void:
	var loadout: AbilityLoadout = level.loadout
	for index: int in BASES.size():
		var base := loadout.find(BASES[index])
		var evolution := loadout.find(EVOLUTIONS[index])
		check.call(base in loadout.available(1) and base.level_cap() == 5 and base.selection_weight == 1.0, "%s enters the normal rank-one pool" % BASES[index])
		check.call(evolution.evolution_from == base and evolution.level_cap() == 1 and evolution.icon != null and base.icon != null, "%s has its rank table, source and icon" % EVOLUTIONS[index])
	var armory: BuildingSlot
	for slot: BuildingSlot in level.construction.slots:
		if slot.building.id == &"armory":
			armory = slot
	for id: StringName in BASES.slice(0, 4):
		check.call(loadout.grant(id), "An additional slot accepts %s" % id)
	check.call(not loadout.grant(BASES[4]) and loadout.levels.size() == 5, "The four additional slots are enforced")
	var chain := loadout.find(BASES[0])
	var storm := loadout.find(EVOLUTIONS[0])
	for rank: int in range(2, 6):
		var card := AbilityDescriptions.offer_details(chain, rank - 1, StatBlock.new())
		check.call("→" in card and loadout.grant(chain.id) and loadout.levels[chain.id] == rank, "Rank %d advances in sequence and shows the actual change" % rank)
	check.call(storm not in loadout.available(1), "Rank five alone does not unlock evolution")
	armory._construct(0)
	check.call(storm not in loadout.available(1), "Building the untrained Armory does not unlock evolution")
	armory._purchase_upgrade(&"armory_training_1", 0)
	check.call(storm in loadout.available(1) and not loadout.levels.has(storm.id), "Training unlocks a normal card without granting it")
	armory._sell()
	check.call(storm not in loadout.available(1), "Selling the Armory removes the unchosen card")
	armory._construct(0)
	armory._purchase_upgrade(&"armory_training_1", 0)
	armory.health.receive(DamageEvent.new(100000.0, HealthComponent.Team.ENEMY, &"test"))
	check.call(storm not in loadout.available(1), "A destroyed Armory removes the unchosen card")
	armory._construct(0)
	armory._purchase_upgrade(&"armory_training_1", 0)
	var old_index := loadout.levels.keys().find(chain.id)
	check.call(loadout.grant(storm.id) and loadout.levels.keys().find(storm.id) == old_index and loadout.levels.size() == 5, "Evolution replaces rank five in the same occupied slot")
	armory._sell()
	check.call(loadout.levels.has(storm.id) and not loadout.grant(chain.id), "The evolved ability survives the sale and its retired base stays out of the pool")
	armory._construct(0)
	armory._purchase_upgrade(&"armory_training_1", 0)
	armory.health.receive(DamageEvent.new(100000.0, HealthComponent.Team.ENEMY, &"test"))
	check.call(loadout.levels.has(storm.id), "The evolved ability also survives Armory destruction")


static func _enemy(level: Node2D, offset: Vector2, boss: bool = false, flying: bool = false) -> EnemyController:
	var data := (BOSS if boss else WALKER).duplicate() as EnemyData
	data.max_health = 500.0
	data.armor = 0.0
	data.hitbox_radius = 8.0
	data.flying = flying
	var enemy := EnemyController.new()
	enemy.data = data
	enemy.registry = level.registry
	enemy.navigation = level.navigation
	enemy.projectile_parent = level.projectiles
	var objects := level.get_node("Map/Objects") as Node2D
	enemy.position = objects.to_local(CENTER + offset)
	enemy.simulation_enabled = false
	objects.add_child(enemy)
	return enemy


static func _weapon(level: Node2D, id: StringName, rank: int = 1) -> AutoWeapon:
	var weapon := AutoWeapon.new()
	weapon.ability = level.loadout.find(id)
	weapon.ability_level = rank
	weapon.owner_health = level.player.health
	weapon.owner_stats = StatBlock.new()
	weapon.registry = level.registry
	weapon.effects_system = level.effects
	weapon.projectile_parent = level.projectiles
	weapon.muzzle = level.player.get_node("WeaponPivot/Muzzle")
	level.add_child(weapon)
	weapon.set_physics_process(false)
	return weapon


static func _cast(weapon: AutoWeapon) -> Node:
	weapon.registry._physics_process(0.01)
	weapon.cooldown_remaining = 0.0
	weapon._physics_process(0.01)
	return weapon.projectile_parent.get_child(-1)


static func _damage(enemy: EnemyController) -> float:
	return 500.0 - enemy.health.state.health


static func _clear(level: Node2D, enemies: Array[EnemyController]) -> void:
	for enemy: EnemyController in enemies:
		enemy.free()
	for attack: Node in level.projectiles.get_children():
		attack.free()


static func _pause_for_steps(tree: SceneTree) -> void:
	tree.paused = true
	for frame: int in 3:
		await tree.physics_frame
	tree.paused = false


static func _test_chain(tree: SceneTree, level: Node2D, check: Callable) -> void:
	var enemies: Array[EnemyController] = []
	for index: int in 4:
		enemies.append(_enemy(level, Vector2(60 + index * 100, 0)))
	var base := _weapon(level, BASES[0], 2)
	for rank: int in range(2, 5):
		base.ability_level = rank
		var expected := [1, 3, 4][rank - 2] as int
		var before := enemies.map(_damage)
		_cast(base)
		for index: int in enemies.size():
			var hit := 22.0 * pow(0.85, index) if index < expected else 0.0
			check.call(is_equal_approx(_damage(enemies[index]) - before[index], hit), "Chain U%d hits enemy %d for %.2f" % [rank, index + 1, hit])
	var storm := _weapon(level, EVOLUTIONS[0])
	var outsider := _enemy(level, Vector2(110, 120))
	var field := _cast(storm) as StormLinks
	check.call(field.endpoints.size() == 4 and _damage(outsider) == 0.0, "Storm Net links the four actual victims")
	for point: Vector2 in [Vector2(110, -120), Vector2(210, 120)]:
		outsider.global_position = CENTER + point
		level.registry._physics_process(0.1)
		field._physics_process(0.1)
	check.call(_damage(outsider) == 11.0, "Crossing two arcs between physics samples deals one additional hit")
	var elapsed := field._elapsed
	await _pause_for_steps(tree)
	check.call(field._elapsed == elapsed, "Pause freezes the lifetime of conductive links")
	enemies.append(outsider)
	_clear(level, enemies)


static func _test_orbit(tree: SceneTree, level: Node2D, check: Callable) -> void:
	var tide := _weapon(level, EVOLUTIONS[1])
	tide._physics_process(0.01)
	var orbit := tide.orbit
	orbit.set_physics_process(false)
	var phases := [0.0, TAU, TAU + PI, 2.0 * TAU]
	var radii := [88.0, 88.0, 144.0, 88.0]
	for index: int in phases.size():
		check.call(is_equal_approx(AbilityGeometry.orbit_radius(88.0, 144.0, phases[index]), radii[index]), "Steel Tide checkpoint radius %.0f" % radii[index])
	var inner := _enemy(level, Vector2(-88, 0))
	var outer := _enemy(level, Vector2(-136, 0))
	orbit._angle = TAU + PI - 0.35
	orbit._physics_process(0.22)
	check.call(_damage(inner) == 0.0 and _damage(outer) == 20.0, "A swept blade strikes the outer target and leaves the inner gap safe")
	inner.global_position = CENTER + Vector2(88, -10)
	level.registry._physics_process(0.25)
	orbit._angle = TAU * 2.0 - 0.55
	orbit._physics_process(0.22)
	check.call(_damage(inner) == 20.0, "A blade makes contact on the return at a coarse step")
	orbit.set_physics_process(true)
	var phase := orbit._angle
	await _pause_for_steps(tree)
	check.call(orbit._angle == phase, "Pause freezes the orbit's angular phase")
	tide.free()
	_clear(level, [inner, outer])


static func _test_beam(tree: SceneTree, level: Node2D, check: Callable) -> void:
	var center := _enemy(level, Vector2(100, 0))
	var behind := _enemy(level, Vector2(240, 0))
	var side := _enemy(level, Vector2(135, 135))
	var side_behind := _enemy(level, Vector2(200, 200))
	var outside := _enemy(level, Vector2(0, 200))
	var beam := _weapon(level, BASES[2], 5)
	var flash := _cast(beam) as PhasedAbilityField
	check.call(_damage(center) == 27.0 and _damage(behind) == 27.0 and _damage(side) == 0.0, "Laser instantly hits each member of the first column")
	flash._physics_process(0.12)
	var scan := _weapon(level, EVOLUTIONS[2])
	var sweep := _cast(scan) as PhasedAbilityField
	sweep._physics_process(0.12)
	await _pause_for_steps(tree)
	check.call(sweep._elapsed == 0.12, "Pause freezes the scanning beam's sweep")
	side.global_position = CENTER + Vector2(-240, 100)
	level.registry._physics_process(0.45)
	sweep._physics_process(0.33)
	check.call(_damage(center) == 54.0 and _damage(behind) == 54.0 and _damage(side_behind) == 27.0 and _damage(outside) == 0.0, "Scanning Beam reaches both columns once and ignores the outside sector after its aim target moves")
	_clear(level, [center, behind, side, side_behind, outside])
	var lone := _enemy(level, Vector2(100, 0))
	var steady := _cast(scan) as PhasedAbilityField
	steady._physics_process(0.45)
	check.call(_damage(lone) == 27.0, "An unswept scanning beam hits a stationary target once")
	_clear(level, [lone])


static func _test_mines(tree: SceneTree, level: Node2D, check: Callable) -> void:
	var walker := _enemy(level, Vector2(15, 0))
	var base := _weapon(level, BASES[3])
	var mine := _cast(base) as PhasedAbilityField
	mine._physics_process(0.15)
	check.call(_damage(walker) == 0.0, "A fresh mine does not explode on its first contact")
	await _pause_for_steps(tree)
	check.call(mine._elapsed == 0.15, "Pause freezes the mine fuse before arming")
	walker.global_position = CENTER + Vector2(110, 0)
	level.registry._physics_process(0.35)
	mine._physics_process(0.35)
	check.call(_damage(walker) == 0.0 and not mine.is_queued_for_deletion(), "Walking off the fuse before arming leaves the mine intact")
	walker.global_position = CENTER + Vector2(15, 0)
	level.registry._physics_process(0.1)
	mine._physics_process(0.1)
	check.call(_damage(walker) == 32.0 and mine.is_queued_for_deletion(), "An armed mine explodes once when the ground enemy returns")
	var gravity := _weapon(level, EVOLUTIONS[3])
	var outer := _enemy(level, Vector2(90, 0))
	var boss := _enemy(level, Vector2(0, 55), true)
	var flyer := _enemy(level, Vector2(0, 15), false, true)
	var well := _cast(gravity) as PhasedAbilityField
	well._physics_process(0.31)
	check.call(well._pull_remaining > 0 and _damage(walker) == 32.0, "Gravity Mine starts a pull before applying damage")
	var position := outer.global_position
	await _pause_for_steps(tree)
	check.call(outer.global_position == position and _damage(boss) == 0.0, "Pause freezes both gravity movement and the pending blast")
	for frame: int in 43:
		await tree.physics_frame
	check.call(outer.global_position.distance_to(CENTER) < 66.0 and _damage(outer) == 40.0, "The gravity well pulls a target from 90 units into the blast")
	check.call(boss.global_position == CENTER + Vector2(0, 55) and _damage(boss) == 40.0 and _damage(flyer) == 0.0, "The boss takes the blast in place and the flying enemy takes no damage")
	_clear(level, [walker, outer, boss, flyer])


static func _test_breath(tree: SceneTree, level: Node2D, check: Callable) -> void:
	var close := _enemy(level, Vector2(100, 0))
	var far := _enemy(level, Vector2(160, 0))
	var side := _enemy(level, Vector2.from_angle(deg_to_rad(30)) * 116.0)
	var ancient := _weapon(level, EVOLUTIONS[4])
	var field := _cast(ancient) as PhasedAbilityField
	field._physics_process(0.31)
	await _pause_for_steps(tree)
	check.call(_damage(close) == 16.0 and field._elapsed == 0.31, "Pause freezes the wide breath phase")
	field._physics_process(0.5)
	await _pause_for_steps(tree)
	check.call(_damage(close) == 32.0 and is_equal_approx(field._elapsed, 0.81), "Pause freezes the narrow breath phase")
	field._physics_process(0.44)
	check.call(_damage(close) == 64.0 and _damage(far) == 16.0 and _damage(side) == 24.0, "Ancient Dragon Breath deals 64 on axis, 16 in the distant core and 24 in the broad sector")
	field = _cast(ancient) as PhasedAbilityField
	level.player.global_position = CENTER + Vector2(0, 145)
	field._physics_process(0.25)
	level.player.global_position = CENTER
	field._physics_process(0.25)
	field._physics_process(0.75)
	check.call(_damage(close) == 96.0, "Missing one wide tick forfeits the 24-damage finishing hit")
	field = _cast(ancient) as PhasedAbilityField
	ancient.cancel_attached_attacks()
	field._physics_process(1.25)
	check.call(_damage(close) == 104.0 and field.is_queued_for_deletion(), "Cancelling the active source ends its breath immediately")
	_clear(level, [close, far, side])


static func _test_lifecycle(level: Node2D, check: Callable) -> void:
	var enemy := _enemy(level, Vector2(100, 0))
	var scan := _weapon(level, EVOLUTIONS[2])
	var beam := _cast(scan) as PhasedAbilityField
	var mine_weapon := _weapon(level, BASES[3])
	var mine := _cast(mine_weapon) as PhasedAbilityField
	level._debug_ghost()
	check.call(beam.is_queued_for_deletion() and not mine.is_queued_for_deletion(), "Ghost cancels the live sweep and leaves the planted mine")
	mine_weapon._physics_process(10.0)
	check.call(mine_weapon.shot_count == 1, "Ghost cannot plant additional mines")
	enemy.global_position = CENTER + Vector2(20, 0)
	level.registry._physics_process(0.5)
	mine._physics_process(0.5)
	check.call(_damage(enemy) == 59.0 and mine.is_queued_for_deletion(), "The planted mine still explodes in Ghost")
	level._stop_simulation(false)
	for attack: Node in level.projectiles.get_children():
		check.call(attack.is_queued_for_deletion(), "The session clears all remaining attack fields")
	_clear(level, [enemy])
