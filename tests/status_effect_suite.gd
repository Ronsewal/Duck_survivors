extends RefCounted

const MAX_HEALTH := 500.0
const BASE_SPEED := 100.0


static func run(tree: SceneTree, check: Callable) -> void:
	var fixture := Node2D.new()
	tree.root.add_child(fixture)
	var registry := TargetRegistry.new()
	fixture.add_child(registry)
	var effects := EffectSystem.new()
	effects.registry = registry
	effects.rng.seed = 16
	fixture.add_child(effects)
	effects.set_physics_process(false)
	_poison(fixture, effects, check)
	_stun(fixture, effects, check)
	_slow(fixture, effects, check)
	_armor(fixture, effects, check)
	_probability_and_resistance(fixture, effects, check)
	_blast_and_knockback(fixture, effects, check)
	_pause_and_cleanup(tree, fixture, effects, check)
	fixture.queue_free()
	await tree.process_frame


static func _target(fixture: Node2D, armor: float = 0) -> HealthComponent:
	var target := HealthComponent.new()
	var state := EntityState.new()
	state.health = MAX_HEALTH
	var stats := StatBlock.new({&"max_health": MAX_HEALTH, &"movement_speed": BASE_SPEED, &"armor": armor})
	target.configure(state, stats, HealthComponent.Team.ENEMY, HealthComponent.Category.ENEMY)
	fixture.add_child(target)
	return target


static func _effect(kind: EffectData.Kind, amount: float, duration: float = 0, interval: float = 1, chance: float = 1) -> EffectSnapshot:
	var data := EffectData.new()
	data.kind = kind
	data.amount = amount
	data.duration = duration
	data.interval = interval
	data.chance = chance
	return EffectSnapshot.new(data)


static func _hit(effects: EffectSystem, target: HealthComponent, snapshots: Array[EffectSnapshot], source: int = 1, direct_damage: float = 0) -> void:
	var event := DamageEvent.new(direct_damage, HealthComponent.Team.ALLY, &"status_test")
	event.source_instance_id = source
	event.allowed_categories = HealthComponent.Category.ENEMY
	effects.impact(target.global_position, event, snapshots, target)


static func _poison(fixture: Node2D, effects: EffectSystem, check: Callable) -> void:
	var target := _target(fixture)
	_hit(effects, target, [_effect(EffectData.Kind.POISON, 2, 1.1, 0.2)])
	effects._physics_process(0.21)
	check.call(target.state.health == MAX_HEALTH - 2, "Poison waits for its configured interval before damaging its target")
	_hit(effects, target, [_effect(EffectData.Kind.POISON, 3, 1.1, 0.2)])
	effects._physics_process(0.19)
	check.call(target.state.health == MAX_HEALTH - 2, "Poison reapplied by the same source resets the next tick")
	_hit(effects, target, [_effect(EffectData.Kind.POISON, 7, 1.35, 0.5)], 2)
	effects._physics_process(0.49)
	check.call(target.state.health == MAX_HEALTH - 2, "Poison from several sources uses the longest interval for the shared tick")
	effects._physics_process(0.02)
	check.call(target.state.health == MAX_HEALTH - 14, "One shared Poison tick applies all the matching and distinct source damage")
	effects._physics_process(0.5)
	check.call(target.state.health == MAX_HEALTH - 26, "Applying Poison refreshes older stacks past their original expiry")
	effects._physics_process(1)
	check.call(target.state.health == MAX_HEALTH - 26, "Expired Poison does not deal extra ticks during a long frame")

	var mixed_intervals := _target(fixture)
	_hit(effects, mixed_intervals, [_effect(EffectData.Kind.POISON, 6, 1, 0.6)])
	_hit(effects, mixed_intervals, [_effect(EffectData.Kind.POISON, 4, 1, 0.2)], 2)
	effects._physics_process(0.59)
	check.call(mixed_intervals.state.health == MAX_HEALTH, "A faster Poison application cannot shorten the longest active tick interval")
	effects._physics_process(0.02)
	check.call(mixed_intervals.state.health == MAX_HEALTH - 10, "The original longer interval governs both Poison stacks")

	var stacked := _target(fixture)
	var poison := _effect(EffectData.Kind.POISON, 1, 2, 0.25)
	for application: int in 80:
		_hit(effects, stacked, [poison])
	effects._physics_process(0.25)
	check.call(stacked.state.health == MAX_HEALTH - 80, "Poison retains all damage from 80 applications by one source")
	effects._physics_process(2)


static func _stun(fixture: Node2D, effects: EffectSystem, check: Callable) -> void:
	var target := _target(fixture)
	var transitions: Array[bool] = []
	target.stun_changed.connect(func(stunned: bool) -> void: transitions.append(stunned))
	_hit(effects, target, [_effect(EffectData.Kind.STUN, 0, 2)])
	effects._physics_process(0.25)
	_hit(effects, target, [_effect(EffectData.Kind.STUN, 0, 0.4)], 2)
	effects._physics_process(0.39)
	check.call(target.stunned and transitions == [true], "Replacing Stun keeps the target stunned continuously during the new duration")
	effects._physics_process(0.02)
	check.call(not target.stunned and transitions == [true, false], "A shorter Stun from a different source replaces the original duration")
	_hit(effects, target, [_effect(EffectData.Kind.STUN, 0, 0.4)])
	effects._physics_process(0.3)
	_hit(effects, target, [_effect(EffectData.Kind.STUN, 0, 0.6)])
	effects._physics_process(0.45)
	check.call(target.stunned, "A longer Stun from the same source starts a fresh duration")
	effects._physics_process(0.16)
	check.call(not target.stunned, "The refreshed Stun ends when its duration expires")


static func _slow(fixture: Node2D, effects: EffectSystem, check: Callable) -> void:
	var target := _target(fixture)
	var short_slow := _effect(EffectData.Kind.SLOW, 0.3, 1)
	_hit(effects, target, [short_slow])
	effects._physics_process(0.25)
	_hit(effects, target, [short_slow])
	check.call(is_equal_approx(target.stats.value(&"movement_speed"), 70), "Repeated Slow from one source keeps one active strength")
	_hit(effects, target, [_effect(EffectData.Kind.SLOW, 0.3, 2)], 2)
	check.call(is_equal_approx(target.stats.value(&"movement_speed"), 49), "Two independent 30 percent Slows leave 49 percent movement speed")
	effects._physics_process(0.8)
	check.call(is_equal_approx(target.stats.value(&"movement_speed"), 49), "Reapplying Slow extends it beyond its original expiry")
	effects._physics_process(0.21)
	check.call(is_equal_approx(target.stats.value(&"movement_speed"), 70), "An unexpired Slow keeps its own strength when another source expires")
	effects._physics_process(1.01)
	check.call(target.stats.value(&"movement_speed") == BASE_SPEED, "Movement speed returns to normal when the last Slow expires")
	_hit(effects, target, [_effect(EffectData.Kind.SLOW, 0.6, 1)])
	effects._physics_process(0.5)
	_hit(effects, target, [_effect(EffectData.Kind.SLOW, 0.2, 0.25)])
	check.call(is_equal_approx(target.stats.value(&"movement_speed"), 40), "A same-source Slow with an earlier end leaves the existing strength in place")
	_hit(effects, target, [_effect(EffectData.Kind.SLOW, 0.3, 0.5)])
	check.call(is_equal_approx(target.stats.value(&"movement_speed"), 70), "A same-source Slow with the same end time uses the latest strength")
	_hit(effects, target, [_effect(EffectData.Kind.SLOW, 0.4, 0.75)])
	effects._physics_process(0.51)
	check.call(is_equal_approx(target.stats.value(&"movement_speed"), 60), "A same-source Slow with a later end supplies its own strength and duration")

	var floor_target := _target(fixture)
	var strong_slow := _effect(EffectData.Kind.SLOW, 0.8, 1)
	_hit(effects, floor_target, [strong_slow])
	_hit(effects, floor_target, [strong_slow], 2)
	check.call(is_equal_approx(floor_target.stats.value(&"movement_speed"), 10), "Stacked Slows leave at least ten percent movement speed")


static func _armor(fixture: Node2D, effects: EffectSystem, check: Callable) -> void:
	var target := _target(fixture, 0.6)
	_hit(effects, target, [_effect(EffectData.Kind.ARMOR_REDUCTION, 0.2, 1)])
	_hit(effects, target, [_effect(EffectData.Kind.ARMOR_REDUCTION, 0.25, 2)], 2)
	_hit(effects, target, [], 1, 100)
	check.call(is_equal_approx(target.stats.value(&"armor"), 0.15) and is_equal_approx(target.state.health, MAX_HEALTH - 85), "Armor Reduction from independent sources adds percentage points and changes damage received")
	_hit(effects, target, [_effect(EffectData.Kind.ARMOR_REDUCTION, 0.3, 0.5)], 3)
	_hit(effects, target, [], 1, 100)
	check.call(target.stats.value(&"armor") == 0 and is_equal_approx(target.state.health, MAX_HEALTH - 185), "Armor Reduction floors armor at zero when the total exceeds base armor")
	effects._physics_process(1.01)
	check.call(is_equal_approx(target.stats.value(&"armor"), 0.35), "Only the unexpired Armor Reduction applies after other sources expire")
	effects._physics_process(1.01)
	check.call(is_equal_approx(target.stats.value(&"armor"), 0.6), "Base armor returns after the last Armor Reduction expires")
	_hit(effects, target, [_effect(EffectData.Kind.ARMOR_REDUCTION, 0.35, 0.5)])
	_hit(effects, target, [_effect(EffectData.Kind.ARMOR_REDUCTION, 0.15, 2)])
	effects._physics_process(0.75)
	check.call(is_equal_approx(target.stats.value(&"armor"), 0.25), "A weaker same-source Armor Reduction can extend the stronger reduction")
	_hit(effects, target, [_effect(EffectData.Kind.ARMOR_REDUCTION, 0.45, 0.25)])
	effects._physics_process(0.75)
	check.call(is_equal_approx(target.stats.value(&"armor"), 0.15), "A stronger same-source Armor Reduction preserves the longer remaining duration")
	effects._physics_process(0.51)
	check.call(is_equal_approx(target.stats.value(&"armor"), 0.6), "A refreshed Armor Reduction expires at the longest applied end time")


static func _probability_and_resistance(fixture: Node2D, effects: EffectSystem, check: Callable) -> void:
	var target := _target(fixture)
	_hit(effects, target, [
		_effect(EffectData.Kind.DAMAGE, 90, 0, 1, 0),
		_effect(EffectData.Kind.DAMAGE, 7),
		_effect(EffectData.Kind.POISON, 40, 1, 0.25, 0),
		_effect(EffectData.Kind.STUN, 0, 1, 1, 0),
	])
	effects._physics_process(0.5)
	check.call(target.state.health == MAX_HEALTH - 7 and not target.stunned, "A zero chance skips effects and a full chance applies configured damage")

	var immune := _target(fixture, 0.5)
	for kind: EffectData.Kind in [EffectData.Kind.POISON, EffectData.Kind.STUN, EffectData.Kind.SLOW, EffectData.Kind.ARMOR_REDUCTION]:
		immune.effect_resistances[kind] = 1.0
	_hit(effects, immune, [
		_effect(EffectData.Kind.POISON, 25, 2, 0.25),
		_effect(EffectData.Kind.STUN, 0, 2),
		_effect(EffectData.Kind.SLOW, 0.5, 2),
		_effect(EffectData.Kind.ARMOR_REDUCTION, 0.3, 2),
	], 1, 10)
	effects._physics_process(0.5)
	check.call(immune.state.health == MAX_HEALTH - 5 and not immune.stunned and immune.stats.value(&"movement_speed") == BASE_SPEED and immune.stats.value(&"armor") == 0.5, "Status immunity blocks the effects while the direct hit still applies normally")


static func _blast_and_knockback(fixture: Node2D, effects: EffectSystem, check: Callable) -> void:
	var target := _target(fixture)
	effects.registry.register(target)
	target.effect_resistances[EffectData.Kind.EXPLOSION] = 0.5
	target.effect_resistances[EffectData.Kind.KNOCKBACK] = 0.25
	target.effect_resistances[EffectData.Kind.BURNING] = 0.5
	var impulses: Array[Vector2] = []
	target.knocked_back.connect(func(impulse: Vector2) -> void: impulses.append(impulse))
	var blast := _effect(EffectData.Kind.EXPLOSION, 40)
	blast.radius = 64
	var knock := _effect(EffectData.Kind.KNOCKBACK, 20)
	_hit(effects, target, [blast, knock, _effect(EffectData.Kind.BURNING, 8, 1, 0.5)])
	check.call(target.state.health == MAX_HEALTH - 20 and impulses == [Vector2.UP * 15], "Explosion and knockback scale independently with the victim's resistances")
	effects._physics_process(1)
	check.call(target.state.health == MAX_HEALTH - 28, "Burn resistance scales both burn ticks from the same blast")
	target.effect_resistances[EffectData.Kind.EXPLOSION] = 1.0
	target.effect_resistances[EffectData.Kind.KNOCKBACK] = 1.0
	_hit(effects, target, [blast, knock])
	check.call(target.state.health == MAX_HEALTH - 28 and impulses.size() == 1, "Full blast and knockback immunity block damage and displacement")


static func _pause_and_cleanup(tree: SceneTree, fixture: Node2D, effects: EffectSystem, check: Callable) -> void:
	var target := _target(fixture, 0.5)
	var snapshots: Array[EffectSnapshot] = [
		_effect(EffectData.Kind.POISON, 10, 1, 0.5),
		_effect(EffectData.Kind.STUN, 0, 1),
		_effect(EffectData.Kind.SLOW, 0.4, 1),
		_effect(EffectData.Kind.ARMOR_REDUCTION, 0.25, 1),
	]
	_hit(effects, target, snapshots)
	effects._physics_process(0.25)
	tree.paused = true
	effects._physics_process(2)
	tree.paused = false
	check.call(target.state.health == MAX_HEALTH and target.stunned and is_equal_approx(target.stats.value(&"movement_speed"), 60) and is_equal_approx(target.stats.value(&"armor"), 0.25), "Gameplay pause freezes timed damage, modifiers and Stun")
	effects._physics_process(0.26)
	check.call(is_equal_approx(target.state.health, MAX_HEALTH - 7.5), "Poison resumes from its remaining tick time after gameplay pause")

	_hit(effects, target, [], 1, 1000)
	effects._physics_process(0)
	target.restore_full()
	effects._physics_process(0.75)
	check.call(target.state.health == MAX_HEALTH and not target.stunned and target.stats.value(&"movement_speed") == BASE_SPEED and target.stats.value(&"armor") == 0.5, "Dead targets lose their statuses before their health is restored")
	_hit(effects, target, snapshots)
	fixture.remove_child(effects)
	check.call(not target.stunned and target.stats.value(&"movement_speed") == BASE_SPEED and target.stats.value(&"armor") == 0.5, "Removing the effect system clears its active combat modifiers")
	effects.free()
