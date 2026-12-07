extends Node
## Observe simulation signals. The report never changes health, loot or balances.

const SCHEMA := "1"
const REPORT_DIR := "user://sandbox_reports"
const COLUMNS := ["schema", "scope", "outcome", "map_id", "sequence_id", "wave", "wave_id", "session_seed", "wave_seed", "config_revision", "game_seconds", "planned", "spawned", "killed", "xp_available", "xp_collected", "player_damage", "building_damage", "player_dps", "building_dps", "damage_by_source", "theoretical_player_dps", "hq_hp_before_repair", "player_deaths", "buildings_destroyed", "peak_enemies", "start_balance", "end_balance", "construction_spent", "upgrades_spent", "refunds", "income", "lost_income", "wave_rewards", "production_uptime_seconds", "base_value", "average_fps", "peak_frame_ms", "peak_projectiles"]

var level: Node2D
var path: String
var last_error: Error = OK
var totals: Dictionary
var wave_totals: Dictionary
var live_damage: Dictionary = {}
var ability_samples: Dictionary[String, Vector2i] = {}
var _damage_start: float = 0.0
var _elapsed: float = 0.0
var _source_kinds: Dictionary[int, String] = {}
var _headquarters: BuildingSlot
var _written_session: bool = false
var _revision: String
var _overrides: Dictionary[StringName, String] = {}


func configure(session_level: Node2D, options: Dictionary) -> void:
	level = session_level
	var timestamp := Time.get_datetime_string_from_system(true).replace(":", "-")
	path = REPORT_DIR.path_join("%s_%s.csv" % [timestamp, Time.get_ticks_usec()])
	totals = _new_stats()
	capture_configuration(options)
	_source_kinds[level.player.health.get_instance_id()] = "player"
	level.player.life_state_changed.connect(_player_life_changed)
	for slot: BuildingSlot in level.construction.slots:
		_source_kinds[slot.health.get_instance_id()] = "building/" + String(slot.slot_id)
		slot.destroyed.connect(_building_destroyed)
		if slot.building.is_headquarters():
			_headquarters = slot
	level.enemy_created.connect(_watch_enemy)
	level.effects.ability_sampled.connect(_measure_ability)
	level.session.wave_started.connect(_start_wave)
	level.session.phase_changed.connect(_phase_changed)
	level.session.wave_completed.connect(_complete_wave)
	level.session.ended.connect(_end_session)


func capture_configuration(options: Dictionary) -> void:
	var map: LevelMap = level.map
	var source_hash := FileAccess.get_sha256(map.scene_file_path) if FileAccess.file_exists(map.scene_file_path) else ""
	var layout: Array = []
	for slot: BuildingSlot in level.construction.slots:
		layout.append([slot.slot_id, map.get_path_to(slot), slot.global_transform, slot.building, slot.unlock_wave, slot.required_hq_upgrade, slot.runtime_state, slot.health.state.purchased_upgrades, slot.invested_coins])
	for node: Node2D in map.find_children("*", "SpawnRegion", true, false):
		var region := node as SpawnRegion
		layout.append([region.region_id, region.spawn_group, region.global_transform, region.shape, region.size])
	for node: Node2D in map.find_children("*", "MapObstacle", true, false):
		var obstacle := node as MapObstacle
		layout.append([obstacle.global_transform, obstacle.size])
	var starter: Marker2D = map.get_node("PlayerSpawn")
	var build: Array = []
	for ability: AbilityData in level.loadout.library:
		build.append([ability, level.loadout.levels.get(ability.id, 0)])
	var configuration: Array = [map.data, source_hash, layout, starter.global_transform, level.session.wave, level.session.last_wave,
		level.session_seed, level.scheduler.seed_override, level.construction.wallet.balance, level.experience.level,
		build, level.perks.debug_perks, options]
	_revision = var_to_str(_fingerprint(configuration, {})).sha256_text()


func record_override(template: GameData) -> void:
	_overrides[template.id] = var_to_str(_fingerprint(template, {})).sha256_text()


func _new_stats() -> Dictionary:
	return {"seconds": _elapsed, "spawned": 0, "killed": 0, "player_deaths": 0, "buildings_destroyed": 0,
		"planned": 0, "peak": 0, "projectiles": 0, "fps_sum": 0.0, "fps_samples": 0, "frame_ms": 0.0,
		"xp_available": level.loot.available_xp, "xp_collected": level.loot.collected_xp,
		"economy": level.construction.economy.report(), "hq_hp": -1.0, "damage": {}}


func _physics_process(delta: float) -> void:
	if level == null or _written_session:
		return
	_elapsed += delta
	var enemies: int = level.registry.living_count(HealthComponent.Category.ENEMY, HealthComponent.Team.ENEMY)
	var projectiles: int = level.projectiles.get_child_count()
	var fps := float(Engine.get_frames_per_second())
	var frame_ms := 1000.0 * Performance.get_monitor(Performance.TIME_PROCESS)
	for stats: Dictionary in [totals, wave_totals]:
		if stats.is_empty():
			continue
		stats.peak = maxi(stats.peak, enemies)
		stats.projectiles = maxi(stats.projectiles, projectiles)
		stats.frame_ms = maxf(stats.frame_ms, frame_ms)
		stats.fps_sum += fps
		stats.fps_samples += 1


func _watch_enemy(enemy: EnemyController) -> void:
	_increment("spawned")
	var living: int = level.registry.living_count(HealthComponent.Category.ENEMY, HealthComponent.Team.ENEMY)
	totals.peak = maxi(totals.peak, living)
	if not wave_totals.is_empty():
		wave_totals.peak = maxi(wave_totals.peak, living)
	enemy.health.damaged.connect(_measure_damage)
	enemy.health.died.connect(func(_event: DamageEvent) -> void: _increment("killed"))


func _measure_damage(event: DamageEvent, amount: float, _critical: bool) -> void:
	if amount <= 0.0 or event.source_team != HealthComponent.Team.ALLY:
		return
	var kind: String = _source_kinds.get(event.source_instance_id, "other")
	var source := "%s/%s" % [kind, event.source_id]
	for output: Dictionary in [totals.damage, live_damage]:
		output[source] = float(output.get(source, 0.0)) + amount
	if not wave_totals.is_empty():
		wave_totals.damage[source] = float(wave_totals.damage.get(source, 0.0)) + amount


func _measure_ability(id: StringName, metric: StringName, value: int) -> void:
	var key := "%s · %s" % [id, metric]
	ability_samples[key] = ability_samples.get(key, Vector2i.ZERO) + Vector2i(value, 1)


func _increment(name: String, amount: int = 1) -> void:
	totals[name] = int(totals[name]) + amount
	if not wave_totals.is_empty():
		wave_totals[name] = int(wave_totals[name]) + amount


func _player_life_changed(ghost: bool) -> void:
	if ghost:
		_increment("player_deaths")


func _building_destroyed(slot: BuildingSlot, _event: DamageEvent) -> void:
	if slot != _headquarters:
		_increment("buildings_destroyed")


func _start_wave(_number: int, wave: WaveData) -> void:
	wave_totals = _new_stats()
	for event: SpawnEvent in wave.events:
		_increment("planned", event.planned_count())


func _phase_changed(phase: SessionController.Phase) -> void:
	if phase == SessionController.Phase.WAVE_COMPLETE and not wave_totals.is_empty():
		wave_totals.hq_hp = _headquarters.health.state.health
		totals.hq_hp = wave_totals.hq_hp


func _complete_wave(number: int) -> void:
	if not wave_totals.is_empty() and _append(snapshot("wave", "complete", wave_totals, number)) == OK:
		wave_totals = {}


func _end_session(victory: bool) -> void:
	write_session("victory" if victory else "defeat")


func write_session(outcome: String = "snapshot") -> Error:
	if _written_session:
		return last_error
	if outcome in ["defeat", "exit"] and not wave_totals.is_empty():
		var result := _append(snapshot("wave", outcome, wave_totals, level.session.wave))
		if result != OK:
			return result
		wave_totals = {}
	last_error = _append(snapshot("session", outcome, totals, level.session.wave))
	_written_session = outcome != "snapshot" and last_error == OK
	return last_error


func reset_damage() -> void:
	live_damage.clear()
	ability_samples.clear()
	_damage_start = _elapsed


func damage_elapsed() -> float:
	return maxf(0.0, _elapsed - _damage_start)


func theoretical_dps() -> float:
	var sum := 0.0
	for id: StringName in level.loadout.levels:
		var weapon: AutoWeapon = level.weapons.get(id)
		if weapon != null:
			sum += AbilityDescriptions.theoretical_direct_dps(weapon.ability, weapon.ability_level, weapon.owner_stats)
	return sum


func snapshot(scope: String, outcome: String, stats: Dictionary, number: int) -> Dictionary:
	var economy: Dictionary = level.construction.economy.report()
	var start: Dictionary = stats.economy
	var uptime := 0.0
	for payment: Dictionary in level.construction.economy.settlements():
		if scope == "wave" and payment.wave != number:
			continue
		for producer: Dictionary in payment.sources:
			uptime += producer.uptime
	var duration := maxf(0.0, _elapsed - float(stats.seconds))
	var player_damage := _damage_for(stats.damage, "player/")
	var building_damage := _damage_for(stats.damage, "building/")
	var wave: WaveData = level.session.sequence.waves[number - 1]
	var hq_hp := float(stats.hq_hp) if stats.hq_hp >= 0 else _headquarters.health.state.health
	return {"schema": SCHEMA, "scope": scope, "outcome": outcome, "map_id": level.map.data.id,
		"sequence_id": level.session.sequence.id, "wave": number, "wave_id": wave.id, "session_seed": level.session_seed,
		"wave_seed": level.scheduler.wave_seed(wave), "config_revision": _effective_revision(), "game_seconds": duration,
		"planned": stats.planned, "spawned": stats.spawned, "killed": stats.killed,
		"xp_available": level.loot.available_xp - stats.xp_available, "xp_collected": level.loot.collected_xp - stats.xp_collected,
		"player_damage": player_damage, "building_damage": building_damage, "player_dps": player_damage / duration if duration > 0 else 0.0,
		"building_dps": building_damage / duration if duration > 0 else 0.0, "damage_by_source": JSON.stringify(stats.damage),
		"theoretical_player_dps": theoretical_dps(), "hq_hp_before_repair": hq_hp, "player_deaths": stats.player_deaths,
		"buildings_destroyed": stats.buildings_destroyed, "peak_enemies": stats.peak, "start_balance": start.ending_balance,
		"end_balance": economy.ending_balance, "construction_spent": economy.construction_expenses - start.construction_expenses,
		"upgrades_spent": economy.upgrade_expenses - start.upgrade_expenses, "refunds": economy.refunds - start.refunds,
		"income": economy.actual_production - start.actual_production, "lost_income": economy.lost_production - start.lost_production,
		"wave_rewards": economy.wave_rewards - start.wave_rewards, "production_uptime_seconds": uptime,
		"base_value": economy.total_base_value, "average_fps": stats.fps_sum / maxi(1, stats.fps_samples),
		"peak_frame_ms": stats.frame_ms, "peak_projectiles": stats.projectiles}


func _damage_for(sources: Dictionary, prefix: String) -> float:
	var sum := 0.0
	for key: String in sources:
		if key.begins_with(prefix):
			sum += float(sources[key])
	return sum


func _effective_revision() -> String:
	if _overrides.is_empty():
		return _revision
	return var_to_str([_revision, _fingerprint(_overrides, {})]).sha256_text()


static func _fingerprint(value: Variant, seen: Dictionary) -> Variant:
	if value is Resource:
		if seen.has(value):
			return ["reference", seen[value]]
		seen[value] = seen.size()
		var script: Script = value.get_script()
		if script == null:
			var digest := FileAccess.get_sha256(value.resource_path) if FileAccess.file_exists(value.resource_path) else ""
			return [value.get_class(), value.resource_path, digest]
		var exported: Array = [script.resource_path]
		for property: Dictionary in value.get_property_list():
			var usage: int = property.usage
			if (usage & PROPERTY_USAGE_SCRIPT_VARIABLE) != 0 and (usage & PROPERTY_USAGE_STORAGE) != 0:
				exported.append([property.name, _fingerprint(value.get(property.name), seen)])
		return exported
	if value is Array:
		var elements: Array = []
		for entry: Variant in value:
			elements.append(_fingerprint(entry, seen))
		return elements
	if value is Dictionary:
		var keys: Array = value.keys()
		keys.sort_custom(func(a: Variant, b: Variant) -> bool: return _key(a) < _key(b))
		var entries: Array = []
		for key: Variant in keys:
			entries.append([_fingerprint(key, seen), _fingerprint(value[key], seen)])
		return entries
	return value


static func _key(value: Variant) -> String:
	if value is GameData:
		return String(value.id) + ":" + value.resource_path
	return str(value)


func _append(row: Dictionary) -> Error:
	if not OS.is_debug_build():
		return ERR_UNAVAILABLE
	var result := DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	if result != OK:
		last_error = result
		return result
	var exists := FileAccess.file_exists(path)
	var file := FileAccess.open(path, FileAccess.READ_WRITE if exists else FileAccess.WRITE)
	if file == null:
		last_error = FileAccess.get_open_error()
		return last_error
	if exists:
		file.seek_end()
	else:
		file.store_csv_line(PackedStringArray(COLUMNS))
	var fields := PackedStringArray()
	for column: String in COLUMNS:
		fields.append(str(row[column]))
	file.store_csv_line(fields)
	file.flush()
	last_error = file.get_error()
	return last_error


static func read_session(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_csv_line() != PackedStringArray(COLUMNS):
		return {}
	var result := {}
	while file.get_position() < file.get_length():
		var values := file.get_csv_line()
		if values.size() != COLUMNS.size() or values[0] != SCHEMA or values[1] != "session":
			continue
		for index: int in COLUMNS.size():
			result[COLUMNS[index]] = values[index]
	return result
