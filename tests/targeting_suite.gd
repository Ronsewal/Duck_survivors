extends RefCounted


static func run(tree: SceneTree, check: Callable) -> void:
	var fixture := Node2D.new()
	tree.root.add_child(fixture)
	var origin := fixture.global_position
	var near := _enemy(fixture, Vector2(10, 0), 20)
	var left := _enemy(fixture, Vector2(80, 0), 15)
	var center := _enemy(fixture, Vector2(90, 0), 100)
	var far := _enemy(fixture, Vector2(100, 0), 35)
	var outside := _enemy(fixture, Vector2(200, 0), 1000)
	var dead := _enemy(fixture, Vector2(1, 0), 0)
	var untargetable := _enemy(fixture, Vector2(2, 0), 10)
	untargetable.targetable = false
	var candidates: Array[HealthComponent] = [outside, far, center, near, left, dead, untargetable, center, null]
	for item: Array in [
		[AbilityData.Targeting.NEAREST, near],
		[AbilityData.Targeting.FARTHEST, far],
		[AbilityData.Targeting.HIGHEST_HEALTH, center],
		[AbilityData.Targeting.LOWEST_HEALTH, left],
		[AbilityData.Targeting.ENEMY_CLUSTER, center],
	]:
		var aims := AbilityTargeting.aims(item[0], origin, candidates, Vector2.ZERO, 100, 12)
		var expected: HealthComponent = item[1]
		check.call(aims.size() == 1 and aims[0].target == expected and aims[0].position == expected.global_position,
			"%s selects an eligible enemy anchor and its position" % AbilityData.Targeting.keys()[item[0]])
	var random := AbilityTargeting.aims(AbilityData.Targeting.RANDOM, origin, candidates, Vector2.ZERO, 100, 12, 8)
	var distinct: Dictionary = {}
	for aim: Dictionary in random:
		distinct[aim.target] = true
	check.call(random.size() == 4 and distinct.size() == 4 and distinct.has(near) and distinct.has(far) and distinct.has(left) and distinct.has(center),
		"Random targeting samples distinct eligible enemies within range")
	var ordered := AbilityTargeting.aims(AbilityData.Targeting.FARTHEST, origin, candidates, Vector2.ZERO, 100, 12, 2)
	check.call(ordered.size() == 2 and ordered[0].target == far and ordered[1].target == center, "Targeting limits preserve rank order")
	check.call(AbilityTargeting.aims(AbilityData.Targeting.NEAREST, origin, candidates, Vector2.RIGHT, 5, 12).is_empty(),
		"An enemy-targeting ability cannot aim without an eligible target in range")

	var moved := AbilityTargeting.aims(AbilityData.Targeting.MOVEMENT_DIRECTION, origin, [], Vector2.DOWN * 2, 60, 0)
	check.call(moved.size() == 1 and moved[0].target == null and moved[0].position == origin + Vector2.DOWN * 60,
		"Movement Direction aims along normalized movement without an enemy")
	var idle := AbilityTargeting.aims(AbilityData.Targeting.MOVEMENT_DIRECTION, origin, [], Vector2.ZERO, 60, 0)
	check.call(idle.size() == 1 and idle[0].position == origin + Vector2.RIGHT * 60, "Movement Direction has a fallback heading at rest")
	var random_direction := AbilityTargeting.aims(AbilityData.Targeting.RANDOM_DIRECTION, origin, [], Vector2.ZERO, 60, 0)
	check.call(random_direction.size() == 1 and random_direction[0].target == null and is_equal_approx(origin.distance_to(random_direction[0].position), 60),
		"Random Direction picks a point at attack range")
	var own := AbilityTargeting.aims(AbilityData.Targeting.SELF, origin, [], Vector2.ZERO, 60, 0)
	check.call(own.size() == 1 and own[0].target == null and own[0].position == origin, "Self aims at the caster position")
	var random_position := AbilityTargeting.aims(AbilityData.Targeting.RANDOM_POSITION, origin, [], Vector2.ZERO, 60, 0)
	check.call(random_position.size() == 1 and random_position[0].target == null and origin.distance_to(random_position[0].position) <= 60.001,
		"Random Position aims within attack range")

	var flyer := EnemyController.new()
	flyer.data = EnemyData.new()
	flyer.data.flying = true
	var air_target := HealthComponent.new()
	flyer.add_child(air_target)
	check.call(AbilityTargeting.accepts_type(air_target, false, true) and not AbilityTargeting.accepts_type(air_target, true, false)
		and AbilityTargeting.accepts_type(near, true, false) and not AbilityTargeting.accepts_type(near, false, true),
		"Allowed movement types distinguish ground and flying targets")
	flyer.free()

	var wall := StaticBody2D.new()
	wall.position = Vector2(40, 0)
	wall.collision_layer = 1
	var collider := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = Vector2(8, 30)
	collider.shape = shape
	wall.add_child(collider)
	fixture.add_child(wall)
	await tree.physics_frame
	check.call(not AbilityTargeting.has_sight(fixture, far.global_position, []) and AbilityTargeting.has_sight(fixture, near.global_position, [])
		and AbilityTargeting.has_sight(fixture, far.global_position, [wall.get_rid()]),
		"Line of sight sees walls, unobstructed points and excluded caster bodies")
	check.call(AbilityTargeting.has_sight_from(fixture, left.global_position, far.global_position, []),
		"Chain line of sight starts at the previous target instead of the caster")
	_validate_resources(check)
	fixture.queue_free()
	await tree.process_frame


static func _enemy(parent: Node2D, position: Vector2, health_points: float) -> HealthComponent:
	var target := HealthComponent.new()
	target.state = EntityState.new()
	target.state.health = health_points
	target.position = position
	parent.add_child(target)
	return target


static func _validate_resources(check: Callable) -> void:
	var ability := AbilityData.new()
	ability.id = &"targeting_fixture"
	var level := AbilityLevelData.new()
	ability.levels = [level]
	ability.delivery = AbilityData.Delivery.CHAIN
	ability.targeting = AbilityData.Targeting.SELF
	check.call(not ability.validate().is_empty(), "Chain validation requires an enemy selector")
	ability.delivery = AbilityData.Delivery.AURA
	ability.targeting = AbilityData.Targeting.FARTHEST
	check.call(not ability.validate().is_empty(), "Aura validation requires caster-centered targeting")
	ability.targeting = AbilityData.Targeting.NEAREST
	check.call(ability.validate().is_empty(), "Legacy caster-centered resources can omit the targeting property")
	level.effects = [EffectData.new()]
	ability.effects = [null]
	check.call(not level.validate().is_empty() and ability.validate().size() >= 2, "Validation reports invalid level effects and missing ability effects")
	var explosion := EffectData.new()
	explosion.id = &"targeting_explosion"
	explosion.kind = EffectData.Kind.EXPLOSION
	ability.effects = [explosion]
	level.effects = [explosion]
	check.call(not ability.validate().is_empty(), "Ability validation catches duplicate explosions across both effect lists")
