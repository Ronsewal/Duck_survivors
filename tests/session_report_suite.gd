extends RefCounted

const LEVEL := preload("res://scenes/test_level.tscn")
const MAP := preload("res://scenes/maps/core_map.tscn")
const WALKER := preload("res://data/enemies/walker.tres")


static func run(tree: SceneTree, check: Callable) -> void:
	var level := LEVEL.instantiate()
	level.get_node("Map").free()
	var map := MAP.instantiate()
	map.name = "Map"
	level.add_child(map)
	var first_turret: BuildingSlot = map.get_node("Objects/Turret")
	var turret := BuildingSlot.new()
	turret.slot_id = &"slot_fixture_turret"
	turret.building = first_turret.building
	turret.position = Vector2(2140, 1460)
	map.get_node("Objects").add_child(turret)
	level.session_enabled = true
	level.progression_ui_enabled = false
	level.session_last_wave = 2
	tree.root.add_child(level)
	check.call(level.session_report != null, "U04 starts a session with a report for the fixture map")
	if level.session_report == null:
		level.free()
		return
	level.pause_controller.pause_on_focus_loss = false
	level.pause_controller.reset()
	level.player.set_physics_process(false)
	level.session.set_physics_process(false)
	level.scheduler.set_physics_process(false)
	level.session_report.set_physics_process(false)

	var farm: BuildingSlot = level.map.get_node("Objects/Farm")
	for slot: BuildingSlot in [farm, turret]:
		level.player.global_position = slot.global_position
		check.call(level.construction.build(slot, slot.transaction_revision).is_empty(), "U04 builds a fixture producer and defense")
	level.construction.wallet.exchange(31)
	level.session_report._physics_process(90.0)
	var initial: Dictionary = level.session_report.summary()
	check.call(initial.combat_seconds == 0.0 and initial.coins_earned == 0 and initial.waves_total == 2,
		"U04 preparation and wallet adjustments do not create combat time or earned coins")
	var earned: int = level.construction.economy.forecast() + level.construction.economy.wave_reward(1)

	check.call(level.session.start_wave(), "U04 report follows a started wave")
	level.session_report._physics_process(4.0)
	level.pause_controller.set_reason(&"pause", true)
	level.session_report._physics_process(200.0)
	level.pause_controller.resume_manual()
	var enemy: EnemyController = level.spawn_enemy(WALKER, Vector2(1450, 1240))
	var self_destroyed: EnemyController = level.spawn_enemy(WALKER, Vector2(1470, 1240))
	check.call(enemy != null and self_destroyed != null, "U04 creates two real enemy actors")
	if enemy == null or self_destroyed == null:
		level.free()
		return
	enemy.simulation_enabled = false
	self_destroyed.simulation_enabled = false
	self_destroyed.health.self_destruct(DamageEvent.new(0.0, HealthComponent.Team.ENEMY))

	var player_shot: DamageEvent = level.weapon.damage_snapshot(level.weapon.ability.levels[0])
	player_shot.damage = 8.0
	player_shot.critical_chance = 0.0
	enemy.health.invulnerability_remaining = 1.0
	enemy.health.receive(player_shot.snapshot())
	enemy.health.invulnerability_remaining = 0.0
	var direct := enemy.health.receive(player_shot.snapshot())
	var remainder := enemy.health.state.health
	var defense: DefenseWeapon = turret.module_host.weapons[0]
	var turret_shot: DamageEvent = defense.damage_snapshot(defense.ability.levels[0])
	player_shot.damage = 0.0
	turret_shot.damage = 0.0
	var poison := EffectData.new()
	poison.kind = EffectData.Kind.POISON
	poison.amount = remainder
	poison.chance = 1.0
	poison.duration = 1.0
	poison.interval = 0.25
	var effects: EffectSystem = level.effects
	effects.impact(enemy.global_position, player_shot, [EffectSnapshot.new(poison)], enemy.health)
	poison.amount *= 3.0
	effects.impact(enemy.global_position, turret_shot, [EffectSnapshot.new(poison)], enemy.health)
	effects._physics_process(0.25)

	var combat: Dictionary = level.session_report.summary()
	var sources: Array = combat.damage_sources
	check.call(combat.kills == 1 and sources.size() == 2, "U04 counts an allied kill and excludes enemy self-destruction")
	if sources.size() == 2:
		check.call(sources[0].slot_id == turret.slot_id and sources[0].building_number == 2 and sources[0].ability_name == defense.ability.display_name
			and is_equal_approx(float(sources[0].amount), remainder * 0.75), "U04 assigns the defense its share of a capped shared poison tick")
		check.call(sources[1].slot_id == &"" and sources[1].building_number == 0 and sources[1].ability_name == level.weapon.ability.display_name
			and is_equal_approx(float(sources[1].amount), direct + remainder * 0.25), "U04 assigns actual direct and poison damage to the player ability")

	level.experience.add_experience(level.experience.next_threshold())
	level.player.health.receive(DamageEvent.new(1.0e6, HealthComponent.Team.ENEMY))
	level.session.scheduler_status = func() -> Dictionary: return {"events_complete": true, "queue_empty": true}
	level.session._physics_process(level.session.sequence.waves[0].spawn_duration)
	level.session_report._physics_process(2.5)
	await tree.process_frame
	check.call(level.session.phase == SessionController.Phase.DAY and level.session.wave == 2, "U04 settles the cleared wave before starting another")
	level.session_report._physics_process(50.0)
	check.call(level.session.start_wave(), "U04 starts a subsequent wave after Ghost revives")
	level.session_report._physics_process(1.0)
	var hq: BuildingSlot = level.map.get_node("Objects/Hq")
	hq.health.receive(DamageEvent.new(1.0e6, HealthComponent.Team.ENEMY))
	var final: Dictionary = level.session_report.summary()
	check.call(level.session.phase == SessionController.Phase.DEFEAT and final.waves_completed == 1 and final.waves_total == 2
		and final.combat_seconds == 7.5 and final.player_level == 2 and final.player_deaths == 1 and final.coins_earned == earned,
		"U04 defeat reports completed waves, unpaused Night and Cleanup, final progression, deaths, and settled income")
	final.damage_sources.clear()
	level.kills += 10
	var frozen: Dictionary = level.session_report.summary()
	check.call(frozen.kills == 1 and frozen.damage_sources.size() == 2, "U04 freezes final results and returns a detached snapshot")
	level.queue_free()
	await tree.process_frame
