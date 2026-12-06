extends RefCounted


static func stationary_enemy(level: Node, point: Vector2) -> EnemyController:
	var enemy: EnemyController = level.spawn_enemy(load("res://data/enemies/tank.tres"), point)
	enemy.simulation_enabled = false
	return enemy


static func run(tree: SceneTree, check: Callable) -> void:
	var blades := load("res://data/abilities/blade_orbit.tres") as AbilityData
	var fireball := load("res://data/abilities/fireball.tres") as AbilityData
	check.call(DataCatalog.validate([blades, fireball]).is_empty(), "Blade Orbit and Fireball authoring graphs validate")
	check.call(blades.levels.size() == 5 and fireball.levels.size() == 5, "Both abilities have five absolute level records")
	var level := (load("res://scenes/test_level.tscn") as PackedScene).instantiate()
	level.combat_enabled = false
	level.progression_ui_enabled = false
	tree.root.add_child(level)
	await tree.physics_frame
	await tree.process_frame
	level.effects.set_physics_process(false)
	var first := stationary_enemy(level, Vector2(1400, 1420))
	var second := stationary_enemy(level, Vector2(1400, 1460))
	var outside := stationary_enemy(level, Vector2(1850, 1420))
	level.registry._reindex()
	var source := DamageEvent.new(20, HealthComponent.Team.ALLY, &"fireball")
	source.source_instance_id = 101
	source.allowed_categories = HealthComponent.Category.ENEMY
	var effects: Array[EffectSnapshot] = []
	for data: EffectData in fireball.levels[0].effects:
		effects.append(EffectSnapshot.new(data, fireball.levels[0].area_radius))
	level.effects.impact(first.position, source, effects, first.health)
	check.call(first.health.state.health == 280 and second.health.state.health == 280 and outside.health.state.health == 300, "Explosion damages a cluster once and leaves out-of-range enemies alone")
	check.call(level.effects.active_burns_for(first.health) == 1, "Fireball applies a burning status to its victims")
	level.effects._physics_process(0.5)
	check.call(first.health.state.health == 280, "Burning waits for its first tick interval")
	level.effects.impact(first.position, source.snapshot(), effects, first.health)
	check.call(level.effects.active_burns_for(first.health) == 1, "Repeated burning from the same source refreshes one status")
	level.effects._physics_process(0.5)
	check.call(first.health.state.health == 257, "Refreshing duration preserves the next scheduled burn tick")
	var another_source := source.snapshot()
	another_source.source_instance_id = 202
	level.effects.impact(first.position, another_source, effects, first.health)
	check.call(level.effects.active_burns_for(first.health) == 2, "Different sources maintain independent burning instances")
	var before: float = first.health.state.health
	level.effects._physics_process(1.0)
	check.call(first.health.state.health == before - 6, "Independent burns both tick at their configured damage")
	var isolated := stationary_enemy(level, Vector2(350, 350))
	var isolated_effects := EffectSystem.new()
	isolated_effects.registry = level.registry
	level.add_child(isolated_effects)
	isolated_effects.set_physics_process(false)
	var burn_data := EffectData.new()
	burn_data.id = &"burn_fixture"
	burn_data.kind = EffectData.Kind.BURNING
	burn_data.amount = 2
	burn_data.duration = 2
	burn_data.interval = 0.5
	var burn_snapshot := EffectSnapshot.new(burn_data, 10)
	burn_data.amount = 999
	var zero_damage := DamageEvent.new(0, HealthComponent.Team.ALLY, &"burn_fixture")
	isolated_effects.impact(isolated.position, zero_damage, [burn_snapshot], isolated.health)
	isolated_effects._physics_process(0.5)
	check.call(isolated.health.state.health == 298, "Status damage uses its creation snapshot rather than a changed template")
	isolated_effects._physics_process(10.0)
	check.call(isolated.health.state.health == 292 and isolated_effects.active_burns_for(isolated.health) == 0, "A long frame applies only the ticks inside the status duration")
	var orbit_weapon: AutoWeapon = level.weapons[&"blade_orbit"]
	orbit_weapon.ability = blades.duplicate(true) as AbilityData
	orbit_weapon.ability.levels[0].orbit_speed = 0
	orbit_weapon.enabled = true
	orbit_weapon.set_physics_process(false)
	orbit_weapon._physics_process(0)
	orbit_weapon.orbit.set_physics_process(false)
	var orbit_target := stationary_enemy(level, level.player.position + Vector2(72, 0))
	level.registry._reindex()
	orbit_weapon.orbit._physics_process(0)
	check.call(orbit_target.health.state.health == 290, "Orbit blade deals real damage on overlap")
	orbit_weapon.orbit._physics_process(0.1)
	check.call(orbit_target.health.state.health == 290, "Orbit hit interval prevents per-frame repeated hits")
	orbit_weapon.orbit._physics_process(0.4)
	check.call(orbit_target.health.state.health == 280, "Orbit can hit again after the per-target interval")
	var aura := AutoWeapon.new()
	aura.ability = blades.duplicate(true) as AbilityData
	aura.ability.delivery = AbilityData.Delivery.AURA
	aura.current_values().aura_periodic = true
	aura.current_values().area_radius = 90
	aura.owner_stats = StatBlock.new()
	aura.owner_health = level.player.health
	aura.registry = level.registry
	aura.effects_system = level.effects
	level.add_child(aura)
	aura.set_physics_process(false)
	aura._physics_process(0)
	aura.orbit.set_physics_process(false)
	aura.orbit._physics_process(0)
	var entered := stationary_enemy(level, level.player.position + Vector2(-85, 0))
	level.registry._reindex()
	aura.orbit._physics_process(0.25)
	check.call(entered.health.state.health == 300, "A new occupant of a periodic aura waits for the shared pulse")
	aura.orbit._physics_process(0.25)
	check.call(entered.health.state.health == 290, "The next periodic aura pulse reaches the occupant")
	aura.enabled = false
	aura.orbit._physics_process(0)
	aura.current_values().aura_periodic = false
	aura.enabled = true
	aura.orbit._physics_process(0.01)
	check.call(entered.health.state.health == 280, "Contact aura hits on entry after activation")
	var boosted := stationary_enemy(level, level.player.position + Vector2(200, 0))
	var orbit_modifiers: Array[StatModifier] = [StatModifier.new(&"damage", 5), StatModifier.new(&"area", 128)]
	level.player.stats.set_source(&"orbit_fixture", orbit_modifiers)
	level.registry._reindex()
	orbit_weapon.orbit._physics_process(0.5)
	check.call(boosted.health.state.health == 285 and blades.levels[0].orbit_radius == 72, "Persistent orbit updates radius and damage from modifiers without changing its source asset")
	level.player.health.receive(DamageEvent.new(1000, HealthComponent.Team.ENEMY))
	before = boosted.health.state.health
	orbit_weapon.orbit._physics_process(0.5)
	check.call(not orbit_weapon.orbit.visible and boosted.health.state.health == before, "Ghost disables persistent orbit visuals and damage")
	aura.orbit._physics_process(1)
	check.call(not aura.orbit.visible and entered.health.state.health == 280, "Ghost deactivates the owner's aura")
	before = first.health.state.health
	level.effects._physics_process(1.0)
	check.call(first.health.state.health < before, "Burning already placed on enemies continues while its owner is Ghost")
	# A new configuration of existing behavior needs no new gameplay script.
	var variant := (load("res://data/abilities/pistol.tres") as AbilityData).duplicate(true) as AbilityData
	variant.id = &"pistol_variant_fixture"
	variant.levels[0].damage = 17
	var variant_path := "res://.tools/test_fixtures/ability_variant.tres"
	check.call(ResourceSaver.save(variant, variant_path) == OK, "A new projectile variant saves as an editable .tres")
	var hq := level.get_node("Map/Objects/Hq") as BuildingSlot
	var muzzle := Node2D.new()
	hq.add_child(muzzle)
	var building_weapon := AutoWeapon.new()
	building_weapon.ability = ResourceLoader.load(variant_path, "", ResourceLoader.CACHE_MODE_IGNORE_DEEP) as AbilityData
	building_weapon.owner_health = hq.health
	building_weapon.owner_stats = hq.health.stats
	building_weapon.registry = level.registry
	building_weapon.projectile_parent = level.projectiles
	building_weapon.effects_system = level.effects
	building_weapon.muzzle = muzzle
	level.add_child(building_weapon)
	building_weapon.set_physics_process(false)
	var shots: Array[Projectile] = []
	building_weapon.fired.connect(func(projectile: Projectile) -> void: shots.append(projectile))
	building_weapon._physics_process(0)
	check.call(shots.size() == 1 and shots[0].event.damage == 17, "Shared source contract supports a building and a new resource variant")
	building_weapon.ability.levels[0].amount = 3
	building_weapon.ability.levels[0].spread_degrees = 60
	building_weapon.ability.levels[0].critical_chance = 1
	building_weapon.cooldown_remaining = 0
	building_weapon._physics_process(0)
	check.call(shots.size() == 4 and is_equal_approx(absf(shots[1].direction.angle_to(shots[3].direction)), deg_to_rad(60)), "Projectile count and total spread angle come from the level record")
	check.call(shots[1].event.critical_chance == 1, "Ability level critical probability is captured in the projectile snapshot")
	level.queue_free()
	await tree.process_frame
