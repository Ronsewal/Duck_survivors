extends RefCounted


static func run(tree: SceneTree, check: Callable) -> void:
	var level := (load("res://scenes/test_level.tscn") as PackedScene).instantiate()
	level.combat_enabled = false
	level.progression_ui_enabled = false
	tree.root.add_child(level)
	await tree.physics_frame
	await tree.process_frame
	var slots := level.get_node("HUD/Layout/Slots") as AbilitySlots
	check.call(slots.buttons.size() == 5 and slots.buttons[0].icon != null and slots.buttons[0].text == "1/5" and slots.buttons[1].text == "—", "Five HUD slots show the reserved starting icon and four empty positions")
	var target: EnemyController = level.spawn_enemy(load("res://data/enemies/tank.tres"), level.player.position + Vector2(160, 0))
	target.simulation_enabled = false
	level.registry._reindex()
	var weapon: AutoWeapon = level.weapon
	weapon.set_physics_process(false)
	weapon.enabled = true
	var shots: Array[Projectile] = []
	weapon.fired.connect(func(projectile: Projectile) -> void: shots.append(projectile))
	weapon._physics_process(0)
	level.loadout.grant(level.loadout.starting_id)
	weapon.enabled = true
	weapon._physics_process(10)
	check.call(shots.size() == 2 and shots[0].event.damage == 10 and shots[1].event.damage == 15 and weapon.ability_level == 2, "Upgrading the real loadout changes the next attack while preserving earlier snapshots")
	check.call(slots.buttons[0].text == "2/5", "HUD rank follows the same ability runtime level")
	level.loadout.fallback_bonus = 2
	level.loadout.changed.emit()
	level.loadout.changed.emit()
	weapon.enabled = true
	weapon._physics_process(10)
	check.call(shots[2].event.damage == 17, "Fallback source is applied once even after repeated inventory refreshes")
	var pistol: AbilityData = weapon.ability
	check.call(is_equal_approx(AbilityDescriptions.theoretical_direct_dps(pistol, 2, level.player.stats), 17), "Theoretical projectile DPS uses the same resolved damage and cooldown as real attacks")
	check.call("17.0" in slots.buttons[0].tooltip_text, "HUD tooltip agrees with the live modified damage")
	var preview: String = AbilityDescriptions.preview(pistol, 2, level.player.stats)
	check.call("1 → 2" in preview, "Level comparison exposes a projectile-count upgrade even when base damage stays equal")
	level.loadout.grant(&"blade_orbit")
	check.call(slots.buttons[1].icon != null and slots.buttons[1].text == "1/5", "Learning a second ability fills an additional icon slot")
	var blades := level.loadout.find(&"blade_orbit") as AbilityData
	check.call(is_equal_approx(AbilityDescriptions.theoretical_direct_dps(blades, 1, level.player.stats), 24), "Orbit theoretical DPS uses its per-target interval rather than multiplying repeated blade hits")
	var critical: Array[StatModifier] = [StatModifier.new(&"critical_chance", 1)]
	level.player.stats.set_source(&"crit_fixture", critical)
	check.call(is_equal_approx(AbilityDescriptions.theoretical_direct_dps(pistol, 2, level.player.stats), 34), "Theoretical direct DPS includes expected critical damage")
	var bullet := Projectile.new()
	bullet.position = Vector2(300, 2000)
	bullet.event = DamageEvent.new(1, HealthComponent.Team.ALLY)
	bullet.remaining_lifetime = 2
	level.projectiles.add_child(bullet)
	level.player.health.receive(DamageEvent.new(1000, HealthComponent.Team.ENEMY))
	level.player.health.invulnerability_remaining = 0.8
	weapon.cooldown_remaining = 1
	weapon.set_physics_process(true)
	var previous_scale: float = Engine.time_scale
	Engine.time_scale = 2
	for frame: int in 5:
		await tree.physics_frame
	Engine.time_scale = previous_scale
	var ghost_elapsed: float = 5 - level.player.ghost_remaining
	var projectile_elapsed: float = 2 - bullet.remaining_lifetime
	var cooldown_elapsed: float = 1 - weapon.cooldown_remaining
	check.call(ghost_elapsed > 0 and is_equal_approx(ghost_elapsed, projectile_elapsed) and is_equal_approx(ghost_elapsed, cooldown_elapsed), "Ghost, projectiles and cooldown all use the same scaled physics time")
	level.queue_free()
	await tree.process_frame
	_delivery_descriptions(check)


static func _delivery_descriptions(check: Callable) -> void:
	var ability := AbilityData.new()
	var values := AbilityLevelData.new()
	values.damage = 10
	values.cooldown = 0.5
	values.amount = 4
	values.hit_interval = 0.5
	values.duration = 1.5
	values.lifetime = 1.5
	ability.levels = [values]
	var stats := StatBlock.new()

	ability.delivery = AbilityData.Delivery.AREA
	check.call(is_equal_approx(AbilityDescriptions.theoretical_direct_dps(ability, 1, stats), 60), "Independent overlapping areas each contribute the initial hit and two pulses before expiry")
	values.repeat_hits = false
	check.call(is_equal_approx(AbilityDescriptions.theoretical_direct_dps(ability, 1, stats), 20), "A non-repeating area hits the same target once per activation")
	values.repeat_hits = true

	ability.delivery = AbilityData.Delivery.BEAM
	var upgraded := values.duplicate() as AbilityLevelData
	upgraded.beam_width = 30
	ability.levels.append(upgraded)
	var preview := AbilityDescriptions.preview(ability, 1, stats)
	var width_change: String = TranslationServer.translate("ABILITY_BEAM_WIDTH_CHANGE") % [20, 30]
	var pierce: String = TranslationServer.translate("PIERCE_VALUE") % 0
	var amount: String = TranslationServer.translate("COUNT_VALUE") % values.amount
	check.call(width_change in preview and pierce not in preview and amount not in preview, "Beam upgrade preview compares beam width and omits projectile-specific stats")
	check.call(is_equal_approx(AbilityDescriptions.theoretical_direct_dps(ability, 1, stats), 60), "A lasting beam applies direct pulse damage strictly before expiry")
	values.duration = 0
	stats.set_source(&"duration_fixture", [StatModifier.new(&"duration", 3)])
	check.call(is_equal_approx(AbilityDescriptions.theoretical_direct_dps(ability, 1, stats), 20), "The duration modifier leaves an instant beam at one hit")
	stats.remove_source(&"duration_fixture")

	ability.delivery = AbilityData.Delivery.AURA
	check.call(is_equal_approx(AbilityDescriptions.theoretical_direct_dps(ability, 1, stats), 20), "Aura DPS uses its per-target interval")
	values.repeat_hits = false
	check.call(is_zero_approx(AbilityDescriptions.theoretical_direct_dps(ability, 1, stats)), "A single-hit aura has zero sustained DPS against a stationary target")
	values.repeat_hits = true

	ability.delivery = AbilityData.Delivery.CHAIN
	values.chain_damage_multiplier = 0.5
	check.call(is_equal_approx(AbilityDescriptions.theoretical_direct_dps(ability, 1, stats), 20), "Chain DPS counts only the first hit against one target")
	preview = AbilityDescriptions.preview(ability, 0, stats)
	var targets: String = TranslationServer.translate("ABILITY_CHAIN_TARGETS_VALUE") % values.amount
	check.call(targets in preview and pierce not in preview, "Chain preview shows target count and hides pierce")

	ability.delivery = AbilityData.Delivery.DEPLOYABLE
	var tooltip := AbilityDescriptions.current(ability, 1, stats)
	check.call(TranslationServer.translate("ABILITY_MINE") in tooltip and amount not in tooltip, "Deployable tooltip shows the device kind and omits projectile count")
	check.call(is_equal_approx(AbilityDescriptions.theoretical_direct_dps(ability, 1, stats), 20), "A mine contributes one hit even with a repeating level and a long lifetime")
	values.deployable_kind = AbilityLevelData.DeployableKind.TRAP
	check.call(is_equal_approx(AbilityDescriptions.theoretical_direct_dps(ability, 1, stats), 60), "A trap contributes all pulses within its lifetime")
	values.deployable_kind = AbilityLevelData.DeployableKind.TURRET
	check.call(is_equal_approx(AbilityDescriptions.theoretical_direct_dps(ability, 1, stats), 60), "A temporary turret contributes its independent lifetime shots")
