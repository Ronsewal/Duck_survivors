extends RefCounted


static func run(tree: SceneTree, check: Callable) -> void:
	var template := load("res://data/enemies/boss.tres") as BossData
	var final_wave := load("res://data/waves/boss_final_wave.tres") as WaveData
	check.call(DataCatalog.validate([final_wave]).is_empty(), "Final boss scenario and nested resources validate")
	check.call(final_wave.events[0].kind == SpawnEvent.Kind.SINGLE and final_wave.events[1].planned_count() == 18, "Boss scenario contains one boss and eighteen independent reinforcements")
	for threshold: float in [0.0, 1.0, NAN, INF]:
		var invalid := template.duplicate() as BossData
		invalid.phase_health_ratio = threshold
		check.call(not invalid.validate().is_empty(), "Invalid boss phase threshold %s rejected" % threshold)
	var invalid := template.duplicate() as BossData
	invalid.second_attack = null
	check.call(not invalid.validate().is_empty(), "Boss requires second attack")
	invalid.second_attack = invalid.attack
	check.call(not invalid.validate().is_empty(), "Boss attacks must be distinct resources")
	var level := preload("res://tests/session_suite.gd").make_level(tree, 1)
	await preload("res://tests/session_suite.gd").settle(tree)
	level.scheduler.set_physics_process(false)
	level.player.position = Vector2(2200, 2200)
	var hq: BuildingSlot = level.get_node("Map/Objects/Hq")
	var boss: EnemyController = level.spawn_enemy(template, hq.position + Vector2(0, 130))
	var other: EnemyController = level.spawn_enemy(template, Vector2(200, 200))
	for actor: EnemyController in [boss, other]:
		actor.set_physics_process(false)
		actor.attack_controller.set_physics_process(false)
	boss.target = hq.health
	var attack := boss.attack_controller
	var phases: Array[int] = []
	boss.boss_phase_changed.connect(func(phase: int) -> void: phases.append(phase))
	check.call(boss.boss_phase == 1 and attack.attack_data() == template.attack, "Boss begins with melee phase")
	attack._physics_process(0)
	check.call(attack.phase() == EnemyAttack.Phase.WINDUP, "Boss melee starts with configured windup")
	boss.health.receive(DamageEvent.new(1249, HealthComponent.Team.ALLY))
	check.call(boss.boss_phase == 1, "Boss stays in first phase above threshold")
	boss.health.receive(DamageEvent.new(1, HealthComponent.Team.ALLY))
	check.call(boss.boss_phase == 2 and phases == [2], "Exact HP threshold triggers one phase event immediately")
	check.call(attack.attack_data() == template.attack, "Phase change retains started melee attack")
	tree.paused = true
	attack._physics_process(100)
	tree.paused = false
	check.call(attack.windup_remaining == template.attack.windup, "Pause freezes boss windup")
	attack._physics_process(0.61)
	check.call(hq.health.state.health == 1460 and level.projectiles.get_child_count() == 0, "Attack crossing threshold executes original melee damage once")
	check.call(attack.attack_data() == template.attack and attack.phase() == EnemyAttack.Phase.RECOVERY, "Phase change preserves original recovery")
	attack._physics_process(1.4)
	check.call(attack.attack_data() == template.second_attack and attack.phase() == EnemyAttack.Phase.WINDUP, "Next attack uses ranged phase configuration")
	attack._physics_process(0.41)
	check.call(level.projectiles.get_child_count() == 1 and hq.health.state.health == 1460, "Second phase launches projectile instead of immediate melee hit")
	var projectile: Projectile = level.projectiles.get_child(0)
	check.call(projectile.event.damage == 30 and projectile.speed == 220, "Boss ranged projectile uses second attack parameters")
	boss.health.heal(1000)
	check.call(boss.boss_phase == 2 and phases == [2], "Healing does not reverse or repeat phase transition")
	check.call(other.boss_phase == 1 and other.health.state.health == 2500 and template.attack.damage == 40 and template.second_attack.damage == 30, "Boss instances share templates without sharing phase or HP")
	projectile.queue_free()
	preload("res://tests/spawn_suite.gd").kill_all(level)
	await tree.process_frame
	# Queue and victory use the real session authority, never a boss-death shortcut.
	var wave: WaveData = level.session.sequence.waves[0]
	wave.events.assign(final_wave.events)
	wave.spawn_duration = 60
	wave.max_alive_enemies = 1
	var warnings: Array[StringName] = []
	level.scheduler.warning.connect(func(kind: StringName, _details: Dictionary) -> void: warnings.append(kind))
	level.scheduler.choose_position = func(_event: SpawnEvent, _enemy: EnemyData, _rng: RandomNumberGenerator, _wait: float) -> Vector2: return Vector2(300, 300)
	check.call(level.session.start_wave(), "Final scenario starts through scheduler validation")
	preload("res://tests/spawn_suite.gd").tick(level, 0)
	var spawned: EnemyController = level.registry.targets(HealthComponent.Category.ENEMY, HealthComponent.Team.ENEMY)[0].get_parent()
	spawned.simulation_enabled = false
	check.call(spawned.data is BossData and warnings == [&"direction", &"direction", &"boss_arrived"], "Scheduler creates boss and emits direction/boss UI events")
	spawned.health.receive(DamageEvent.new(100000, HealthComponent.Team.ALLY))
	preload("res://tests/spawn_suite.gd").tick(level, 0)
	await tree.process_frame
	check.call(level.session.phase == SessionController.Phase.NIGHT and not level.scheduler.status().events_complete, "Boss death cannot cancel future reinforcement events or finish wave")
	preload("res://tests/spawn_suite.gd").tick(level, 60)
	check.call(level.session.phase == SessionController.Phase.CLEANUP and level.scheduler.records.size() == 2 and level.scheduler.queue.size() == 17, "Final wave queues every reinforcement behind alive cap")
	for index: int in 18:
		preload("res://tests/spawn_suite.gd").kill_all(level)
		level.scheduler._physics_process(0)
	preload("res://tests/spawn_suite.gd").tick(level, 0)
	await preload("res://tests/session_suite.gd").settle(tree)
	check.call(level.session.phase == SessionController.Phase.VICTORY and level.scheduler.records.size() == 19, "Victory follows boss, all eighteen reinforcements and queue cleanup")
	wave.damage_multiplier = 2
	var runtime := level.scheduler.runtime_data(final_wave.events[0]) as BossData
	check.call(runtime.attack.damage == 80 and runtime.second_attack.damage == 60, "Wave damage multiplier applies to both boss attacks")
	final_wave.events[0].damage_override = 17
	runtime = level.scheduler.runtime_data(final_wave.events[0]) as BossData
	check.call(runtime.attack.damage == 17 and runtime.second_attack.damage == 17, "Event damage override applies to both boss phases")
	final_wave.events[0].damage_override = -1
	check.call(runtime.second_attack != template.second_attack and template.second_attack.damage == 30, "Runtime boss attack copies never mutate source resources")
	_additional_phases(level, template, final_wave.events[0], check)
	level.queue_free()
	await tree.process_frame


static func _additional_phases(level: Node, template: BossData, event: SpawnEvent, check: Callable) -> void:
	var authored := template.duplicate(false) as BossData
	var phase := BossPhaseData.new()
	phase.health_ratio = 0.25
	phase.attack = preload("res://data/attacks/area_slam.tres")
	authored.additional_phases = [phase]
	check.call(authored.validate().is_empty(), "Boss authoring accepts Area in an additional HP phase")
	phase.health_ratio = authored.phase_health_ratio
	check.call(not authored.validate().is_empty(), "Boss rejects non-descending phase thresholds")
	phase.health_ratio = 0.25
	var scheduler: SpawnScheduler = level.scheduler
	var runtime := scheduler.runtime_data(event, authored) as BossData
	check.call(runtime.additional_phases[0] != phase and runtime.attack_for_phase(3) != phase.attack and runtime.attack_for_phase(3).damage == 2 * phase.attack.damage, "Third boss attack scales independently without mutating its authored phase")
	var override := event.duplicate(false) as SpawnEvent
	override.damage_override = 11
	check.call((scheduler.runtime_data(override, authored) as BossData).attack_for_phase(3).damage == 11, "Absolute event damage overrides the additional phase attack")
	var boss: EnemyController = level.spawn_enemy(runtime, Vector2(300, 300))
	boss.health.receive(DamageEvent.new(boss.health.state.max_health * 0.75, HealthComponent.Team.ALLY))
	check.call(boss.boss_phase == 3 and boss.attack_controller.attack_data() == runtime.attack_for_phase(3), "A single hit crossing two thresholds selects only the third phase attack")
	boss.health.heal(boss.health.state.max_health)
	check.call(boss.boss_phase == 3 and template.additional_phases.is_empty(), "Healing keeps the last phase and the demo template retains its original two phases")
