extends RefCounted

const SandboxLauncher = preload("res://addons/designer_toolkit/sandbox_launcher.gd")
const SandboxReport = preload("res://scripts/runtime/sandbox_report.gd")
const FIREBALL: AbilityData = preload("res://data/abilities/fireball.tres")
const WALKER: EnemyData = preload("res://data/enemies/walker.tres")


static func run(tree: SceneTree, check: Callable) -> void:
	if not OS.is_debug_build():
		return
	var prefix := "res://.godot/sandbox_test_%d" % Time.get_ticks_usec()
	var scene_path := prefix + ".tscn"
	var options := {"wave_first": 2, "wave_last": 3, "seed": 91, "starting_coins": 615,
		"player_level": 5, "build": {FIREBALL: 3}, "base": {&"slot_farm": []}}
	var saved := SandboxLauncher.save_scene(options, scene_path)
	check.call(saved == OK, "Sandbox launch serializes a configured wave range and build")
	if saved != OK:
		return
	var loaded := tree.change_scene_to_file(scene_path)
	check.call(loaded == OK, "Configured Sandbox loads as a runnable game scene")
	if loaded != OK:
		DirAccess.remove_absolute(scene_path)
		return
	await tree.scene_changed
	var level = tree.current_scene
	check.call(level.sandbox != null and level.session != null, "Configured Sandbox starts the regular gameplay simulation")
	if level.sandbox != null and level.session != null:
		await _verify_session(tree, check, level, prefix + ".csv")
	tree.unload_current_scene()
	await tree.process_frame
	DirAccess.remove_absolute(scene_path)


static func _verify_session(tree: SceneTree, check: Callable, level: Node2D, path: String) -> void:
	level.pause_controller.pause_on_focus_loss = false
	level.pause_controller.reset()
	level.player.set_physics_process(false)
	level.session.set_physics_process(false)
	level.scheduler.set_physics_process(false)
	level.sandbox.report.path = path
	check.call(level.session.wave == 2 and level.session.last_wave == 3 and level.session_seed == 91, "Sandbox starts on the requested wave with a bounded range and seed")
	check.call(level.construction.wallet.balance == 615 and level.experience.level == 5 and level.loadout.levels.get(FIREBALL.id) == 3 and level.map.get_node("Objects/Farm").is_built(), "Sandbox applies the initial level, ability rank, coins and base")
	var wave: WaveData = level.session.sequence.waves[1]
	var authored_seed := wave.seed
	check.call(level.scheduler.wave_seed(wave) == (91 ^ int(String(wave.id).hash())), "Sandbox seed is repeatable and leaves authored wave seeds intact")
	check.call(level.session.start_wave(), "Sandbox starts the selected authored wave")
	var enemy: EnemyController = level.spawn_enemy(WALKER, Vector2(1450, 1240))
	check.call(enemy != null, "Sandbox fixture creates a real damageable actor")
	if enemy == null:
		return
	var health := enemy.health.state.health
	var event := DamageEvent.new(health * 10.0, HealthComponent.Team.ALLY, FIREBALL.id)
	event.source_instance_id = level.player.health.get_instance_id()
	enemy.health.receive(event)
	var report: SandboxReport = level.sandbox.report
	check.call(report.totals.damage.get("player/fireball") == health and report.totals.killed == 1 and report.totals.spawned >= 1, "Damage meter records capped actual damage and attributes it to the real player source")
	var balance: int = level.construction.wallet.balance
	check.call(report.write_session() == OK, "Sandbox exports a readable session CSV snapshot")
	var row := SandboxReport.read_session(path)
	check.call(not row.is_empty() and float(row.get("player_damage", 0)) == health and int(row.get("session_seed", 0)) == 91 and level.construction.wallet.balance == balance, "Report agrees with the controlled fixture without changing the wallet")
	var revision: String = row.get("config_revision", "")
	check.call(level.sandbox.edit_enemy_health(WALKER, WALKER.max_health + 1.0) and report.write_session() == OK, "Sandbox records a local enemy configuration change")
	row = SandboxReport.read_session(path)
	check.call(not revision.is_empty() and row.get("config_revision") != revision and level.sandbox.runtime_enemy.max_health != WALKER.max_health, "Configuration revision tracks runtime changes without editing the authored enemy")
	level.sandbox.finish_wave()
	await _settle_wave(tree, level, SessionController.Phase.DAY)
	check.call(level.session.wave == 3 and level.session.phase == SessionController.Phase.DAY and wave.seed == authored_seed, "The first selected wave settles and advances to the next selected wave")
	check.call(level.session.start_wave(), "Sandbox starts the last selected wave")
	level.sandbox.finish_wave()
	await _settle_wave(tree, level, SessionController.Phase.VICTORY)
	row = SandboxReport.read_session(path)
	check.call(level.session.phase == SessionController.Phase.VICTORY and row.get("outcome") == "victory" and int(row.get("wave", 0)) == 3, "The selected range ends with victory and writes the final session automatically")
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)


static func _settle_wave(tree: SceneTree, level: Node2D, expected: SessionController.Phase) -> void:
	for frame: int in 4:
		if level.session.phase == expected:
			return
		level.session._physics_process(1.0 / 60.0)
		await tree.process_frame
